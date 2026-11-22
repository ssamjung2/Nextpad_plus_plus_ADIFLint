// Settings' Map page: Map Detail, a card for each region downloaded.
#import "Settings/Pages/MapPage.h"
#import "Settings/SettingsInternal.h"

#import "UI/Theme.h"
#import "UI/WrapRow.h"
#import "Foundation/L10n.h"

#import "UI/Controls.h"

#import "Services/MapDetail.h"
#import "Settings/SettingsWindow.h"

#include <string>

using namespace settingsinternal;

namespace {

// What the page shows, in its order: each group's heading, then what is in it (Search.h, searchEntries); the page labels its rows
// from it, so each label is written once.
const settingssearch::Entries &entries() {
    static const settingssearch::Entries table = {
        {@"settings.mapdetail", nil, N(@"Map Detail")},
        {@"settings.mapdetail", @"settings.mapdetail.region", N(@"Region"), nil, nullptr, true, nil, nil, true},
        {@"settings.mapdetail", @"settings.mapdetail.level", N(@"Detail"), nil, nullptr, true, nil, nil, true},
        {@"settings.mapdetail", @"settings.mapdetail.check", N(@"Check Size")},
        {@"settings.mapdetail", @"settings.mapdetail.download", N(@"Download")},
        {@"settings.mapdetail", @"settings.mapdetail.stop", N(@"Stop")},
    };
    return table;
}
NSString *label(NSString *group, NSString *control) { return settingssearch::label(entries(), group, control); }
NSString *groupTitle(NSString *group) { return settingssearch::title(entries(), group, nil); }  // English: sectionGroup translates

}  // namespace

// A region's outline, drawn to fit its box with its proportions kept.
@interface ADIFOutlineView : NSView
@property(nonatomic, strong) NSBezierPath *outline;
@end
@implementation ADIFOutlineView
- (void)drawRect:(NSRect)dirtyRect {
    if (!self.outline) return;
    NSRect box = self.outline.bounds;
    if (NSWidth(box) <= 0 || NSHeight(box) <= 0) return;
    NSRect area = NSInsetRect(self.bounds, 2, 2);
    CGFloat scale = MIN(NSWidth(area) / NSWidth(box), NSHeight(area) / NSHeight(box));
    NSAffineTransform *fit = [NSAffineTransform transform];
    [fit translateXBy:NSMinX(area) + (NSWidth(area) - NSWidth(box) * scale) / 2 yBy:NSMinY(area) + (NSHeight(area) - NSHeight(box) * scale) / 2];
    [fit scaleBy:scale];
    [fit translateXBy:-NSMinX(box) yBy:-NSMinY(box)];
    NSBezierPath *shape = [fit transformBezierPath:self.outline];
    NSColor *accent = NSColor.controlAccentColor;
    [[accent colorWithAlphaComponent:0.22] setFill];
    [shape fill];
    shape.lineWidth = 1.5;
    [accent setStroke];
    [shape stroke];
}
@end

@implementation ADIFMapPage {
    NSTextField *_detailWhat;                            // what the detail level chosen holds
    NSArray<NSString *> *_detailWhats;                   // each level's, from Basic
    NSPopUpButton *_detailRegion;
    NSStackView *_detailRegionCards;  // the region cards
    NSSegmentedControl *_detailLevel;
    NSArray<NSNumber *> *_detailZooms;  // each segment's zoom, Basic first
    NSButton *_detailCheck, *_detailDownload, *_detailStop;
    NSTextField *_detailStatus, *_detailNone;
}

- (NSArray<NSView *> *)sections {
    NSStackView *detail = [self mapDetailSection];
    [self registerGroup:detail];
    return @[ detail, _detailRegionCards ];
}

- (NSStackView *)mapDetailSection {
    _detailWhat = wrapping(@"Streets, buildings, land use, water and place names on the Map when you zoom in, for the regions you choose.",
                           NSFont.smallSystemFontSize, theme::faint());
    NSView *help = explainedLabel(_detailWhat,
                                  @"Credits: © OpenStreetMap contributors, ODbL (openstreetmap.org/copyright).\n"
                                  @"Source: Protomaps' daily builds (protomaps.com), kept on this Mac; the Map draws only from what is kept here.\n"
                                  @"Check Size reads the build's index for the region and says what it would take: a city is about 10 MB with "
                                  @"streets and buildings, a state hundreds.");
    _detailRegion = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    _detailRegion.identifier = @"settings.mapdetail.region";
    // The detail is three segments, Basic to Detailed; each says its full name (the level's) when pointed at.
    _detailLevel = [[NSSegmentedControl alloc] initWithFrame:NSZeroRect];
    _detailLevel.identifier = @"settings.mapdetail.level";
    _detailLevel.trackingMode = NSSegmentSwitchTrackingSelectOne;
    for (NSControl *c in @[ _detailRegion, _detailLevel ]) {
        c.target = self;
        c.action = @selector(detailChoiceChanged:);
    }
    _detailCheck = [NSButton buttonWithTitle:label(@"settings.mapdetail", @"settings.mapdetail.check") target:self action:@selector(detailCheck:)];
    _detailDownload = [NSButton buttonWithTitle:label(@"settings.mapdetail", @"settings.mapdetail.download") target:self action:@selector(detailDownload:)];
    _detailStop = [NSButton buttonWithTitle:label(@"settings.mapdetail", @"settings.mapdetail.stop") target:self action:@selector(detailStop:)];
    _detailCheck.identifier = @"settings.mapdetail.check";
    _detailDownload.identifier = @"settings.mapdetail.download";
    _detailStop.identifier = @"settings.mapdetail.stop";
    _detailDownload.enabled = _detailStop.enabled = NO;
    ADIFWrapRow *buttons = [ADIFWrapRow rowWithViews:@[ _detailCheck, _detailDownload, _detailStop ]];
    _detailStatus = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _detailStatus.identifier = @"settings.mapdetail.status";
    // What is downloaded: a card for each region (setMapDetailChoices:), or a line saying there is none.
    _detailNone = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _detailNone.identifier = @"settings.mapdetail.none";
    _detailRegionCards = [NSStackView stackViewWithViews:@[ _detailNone ]];
    _detailRegionCards.orientation = NSUserInterfaceLayoutOrientationVertical;
    _detailRegionCards.alignment = NSLayoutAttributeLeading;
    _detailRegionCards.spacing = 12;
    _detailRegionCards.detachesHiddenViews = YES;
    _detailRegionCards.identifier = @"settings.mapdetail.regions";
    return sectionGroup(groupTitle(@"settings.mapdetail"), @"map",
                        @[ help, field(label(@"settings.mapdetail", @"settings.mapdetail.region"), _detailRegion),
                           field(label(@"settings.mapdetail", @"settings.mapdetail.level"), _detailLevel), buttons, _detailStatus ],
                        @"settings.mapdetail", YES, nil);
}

// The zoom of the detail segment chosen (nil until the levels are known).
- (NSNumber *)selectedDetailZoom {
    NSInteger at = _detailLevel.selectedSegment;
    return at >= 0 && at < (NSInteger)_detailZooms.count ? _detailZooms[(NSUInteger)at] : nil;
}

- (void)setMapDetailChoices:(NSArray<NSArray *> *)choices
                     levels:(NSArray<NSArray *> *)levels
                  installed:(NSArray<NSArray *> *)installed {
    id was = _detailRegion.selectedItem.representedObject, level = [self selectedDetailZoom];
    [_detailRegion removeAllItems];
    NSString *group = nil;
    for (NSArray *c in choices) {
        NSString *ident = c[0], *kind = [ident hasPrefix:@"state:"] ? @"state" : [ident hasPrefix:@"country:"] ? @"country" : @"view";
        if (group && ![group isEqualToString:kind]) [_detailRegion.menu addItem:[NSMenuItem separatorItem]];
        group = kind;
        NSMenuItem *item = [_detailRegion.menu addItemWithTitle:c[1] action:nil keyEquivalent:@""];
        item.representedObject = ident;
    }
    NSInteger at = was ? [_detailRegion indexOfItemWithRepresentedObject:was] : -1;
    if (at >= 0) [_detailRegion selectItemAtIndex:at];
    // Basic (the least detail) to Detailed, whatever order the levels come in. Each level: its zoom, its tooltip, its name on
    // the slider, and what it holds (shown when it is chosen).
    NSArray *ascending = [levels sortedArrayUsingComparator:^NSComparisonResult(NSArray *a, NSArray *b) { return [a[0] compare:b[0]]; }];
    NSMutableArray<NSNumber *> *zooms = [NSMutableArray array];
    NSMutableArray<NSString *> *whats = [NSMutableArray array];
    _detailLevel.segmentCount = (NSInteger)ascending.count;
    for (NSUInteger i = 0; i < ascending.count; ++i) {
        [_detailLevel setLabel:ascending[i][2] forSegment:(NSInteger)i];
        [_detailLevel setToolTip:ascending[i][1] forSegment:(NSInteger)i];
        [zooms addObject:ascending[i][0]];
        [whats addObject:ascending[i][3]];
    }
    _detailZooms = zooms;
    _detailWhats = whats;
    at = level ? (NSInteger)[zooms indexOfObject:level] : -1;
    _detailLevel.selectedSegment = at >= 0 ? at : (NSInteger)zooms.count - 1;  // the most detail, as the popup began
    [self showDetailWhat];
    // A card for each region downloaded, with its Remove; none, the line saying so.
    for (NSView *card in [_detailRegionCards.arrangedSubviews copy])
        if (card != _detailNone) {
            [_detailRegionCards removeArrangedSubview:card];
            [card removeFromSuperview];
        }
    _detailNone.stringValue = installed.count ? @"" : T(@"None downloaded yet.");
    __weak ADIFMapPage *me = self;
    for (NSArray *region in installed) {  // @[ path, name, summary, size, outline or NSNull ]
        NSString *path = region[0];
        ADIFAreaButton *remove = [ADIFAreaButton buttonWithTitle:T(@"Remove") target:nil action:nil];
        ADIFOnAction(remove, ^{
            ADIFMapPage *panel = me;
            if (!panel) return;
            std::string why;
            bool ok = mapdetail::remove(path.UTF8String ?: "", &why);
            [panel setMapDetailState:ok ? @"Removed." : @(why.c_str()) ok:ok checked:NO busy:mapdetail::busy()];
            settingswindow::refreshMapDetail();
        });
        NSBezierPath *outline = [region[4] isKindOfClass:NSBezierPath.class] ? region[4] : nil;
        NSView *graphic = nil;
        if (outline) {
            ADIFOutlineView *shape = [[ADIFOutlineView alloc] initWithFrame:NSZeroRect];
            shape.outline = outline;
            graphic = shape;
        }
        ADIFSettingsCard *card = areaCard(region[1], T(@"Installed"), YES, region[2], nil, region[3], graphic, remove);
        card.identifier = [@"settings.mapdetail.region." stringByAppendingString:path];
        [_detailRegionCards addArrangedSubview:card];
        [card.widthAnchor constraintEqualToAnchor:_detailRegionCards.widthAnchor].active = YES;
    }
    [self summarize];
}

- (void)showDetailWhat {
    NSInteger at = _detailLevel.selectedSegment;
    if (at >= 0 && at < (NSInteger)_detailWhats.count) _detailWhat.stringValue = _detailWhats[(NSUInteger)at];
}

- (void)setMapDetailState:(NSString *)message ok:(BOOL)ok checked:(BOOL)checked busy:(BOOL)busy {
    _detailStatus.stringValue = T(message);
    _detailStatus.textColor = ok ? theme::faint() : theme::error();
    _detailDownload.enabled = checked && !busy;
    _detailStop.enabled = busy;
    _detailCheck.enabled = !busy;
    _detailRegion.enabled = _detailLevel.enabled = !busy;
}

- (void)detailChoiceChanged:(id)sender {
    if (sender == _detailLevel) [self showDetailWhat];
    _detailDownload.enabled = NO;  // check again for the new choice
    _detailStatus.stringValue = @"";
}

- (void)detailCheck:(id)sender {
    NSString *choice = _detailRegion.selectedItem.representedObject;
    NSNumber *zoom = [self selectedDetailZoom];
    if (choice && zoom) {
        [self setMapDetailState:@"Checking..." ok:YES checked:NO busy:YES];
        mapdetail::check(choice.UTF8String ?: "", (int)zoom.integerValue, ^(BOOL ok, NSString *message) {
            [self setMapDetailState:message ok:ok checked:ok busy:NO];
        });
    }
}

- (void)detailDownload:(id)sender {
    mapdetail::download(^(NSString *message) { [self setMapDetailState:message ok:YES checked:NO busy:YES]; },
                        ^(BOOL ok, NSString *message) {
                            [self setMapDetailState:message ok:ok checked:NO busy:NO];
                            settingswindow::refreshMapDetail();
                        });
}

- (void)detailStop:(id)sender {
    mapdetail::stop();
    [self setMapDetailState:@"Stopped. Nothing was kept." ok:YES checked:NO busy:NO];
}

// Map Detail's Remove is on each region's card (setMapDetailChoices:).

// What its group's heading says (Settings' summarize).
- (void)summarizeGroups {
    auto say = ^(NSString *ident, NSString *text) { [self say:text ofGroup:ident]; };
    NSInteger regions = (NSInteger)_detailRegionCards.arrangedSubviews.count - 1;  // less the line that says none
    say(@"settings.mapdetail", regions ? TP(@"{n} region", @"{n} regions", regions) : T(@"none downloaded"));
    [self markGroup:@"settings.mapdetail" positive:regions > 0];
}

+ (settingssearch::Entries)searchEntries {
    return entries();
}

@end
