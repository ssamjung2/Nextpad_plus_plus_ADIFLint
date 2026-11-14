#import "SettingsPanel.h"
#import "Settings/SettingsInternal.h"

#import "Theme.h"
#import "Accordion.h"
#import "L10n.h"

#import "Spots.h"
#import "Applications.h"
#import "Monitor.h"
#import "Sync.h"
#import "ParkOutlines.h"
#import "Country.h"
#import "IotaGroups.h"
#import "LotwUsers.h"
#import "PotaParks.h"

#include "adif_spec.h"

#include <algorithm>
#import "ToolWindow.h"

using namespace settingsinternal;

@implementation ADIFSettingsDocument
- (BOOL)isFlipped {
    return YES;
}
@end

namespace settingsinternal {

// A category's symbol in one colour, as System Settings draws its panes' icons.
NSImage *settingsGlyph(NSString *symbol, NSColor *colour, CGFloat pointSize) {
    NSImage *glyph = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
    if (!glyph) return [NSImage new];
    glyph = [glyph imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:pointSize weight:NSFontWeightRegular]];
    return [NSImage imageWithSize:glyph.size
                          flipped:NO
                   drawingHandler:^BOOL(NSRect rect) {
                       [glyph drawInRect:rect];
                       [colour set];
                       NSRectFillUsingOperation(rect, NSCompositingOperationSourceAtop);  // the symbol's shape, in colour
                       return YES;
                   }];
}

}  // namespace settingsinternal

// A sidebar category: its symbol, its name (Station adds its callsign and grid under it) and a rounded
// highlight when it is the chosen one. It is still a button, so Tab, Space and VoiceOver work as they do for any button.
@interface ADIFSettingsNavButton : NSButton
@property(nonatomic, strong) NSImage *glyph, *chosenGlyph;  // the symbol in the text colour, and in white on the highlight
@property(nonatomic, copy) NSString *subtitle;              // a second line under the name; empty for none
@end
@implementation ADIFSettingsNavButton
- (void)setState:(NSControlStateValue)state {
    [super setState:state];
    [self setNeedsDisplay:YES];
}
- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    [self setNeedsDisplay:YES];
}
- (void)drawRect:(NSRect)dirtyRect {
    BOOL chosen = self.state == NSControlStateValueOn;
    NSRect pillRect = NSInsetRect(self.bounds, 0, 1);
    NSBezierPath *pill = [NSBezierPath bezierPathWithRoundedRect:pillRect xRadius:8 yRadius:8];
    if (chosen) {
        [NSColor.controlAccentColor setFill];
        [pill fill];
    }
    if (self.window.firstResponder == self) {  // the keyboard's focus ring
        [NSGraphicsContext saveGraphicsState];
        NSSetFocusRingStyle(NSFocusRingOnly);
        [pill fill];
        [NSGraphicsContext restoreGraphicsState];
    }
    NSImage *glyph = chosen ? self.chosenGlyph : self.glyph;
    NSRect glyphRect = NSMakeRect(NSMinX(pillRect) + 12, NSMidY(pillRect) - glyph.size.height / 2, glyph.size.width, glyph.size.height);
    [glyph drawInRect:glyphRect];
    NSDictionary *attributes = @{
        NSFontAttributeName : [NSFont systemFontOfSize:13 weight:NSFontWeightRegular],
        NSForegroundColorAttributeName : chosen ? NSColor.alternateSelectedControlTextColor : NSColor.labelColor
    };
    NSSize size = [self.title sizeWithAttributes:attributes];
    CGFloat x = NSMaxX(glyphRect) + 10;
    if (!self.subtitle.length) {
        [self.title drawAtPoint:NSMakePoint(x, NSMidY(pillRect) - size.height / 2) withAttributes:attributes];
        return;
    }
    NSDictionary *small = @{
        NSFontAttributeName : [NSFont systemFontOfSize:11],
        NSForegroundColorAttributeName : chosen ? [NSColor.alternateSelectedControlTextColor colorWithAlphaComponent:0.8] : NSColor.secondaryLabelColor
    };
    // The name's line is on top, the subtitle under it.
    CGFloat lines = size.height + [self.subtitle sizeWithAttributes:small].height;
    [self.title drawAtPoint:NSMakePoint(x, NSMidY(pillRect) + lines / 2 - size.height) withAttributes:attributes];
    [self.subtitle drawAtPoint:NSMakePoint(x, NSMidY(pillRect) - lines / 2) withAttributes:small];
}

// Drawn in the unflipped coordinates the lines above assume, whatever the view it sits in.
- (BOOL)isFlipped {
    return NO;
}
@end

@implementation ADIFAreaButton
@end

@implementation ADIFSettingsPanel

namespace settingsinternal {

// A settings group has a persistent heading and a flat body; a push button goes in a row of its own size.
NSStackView *sectionGroup(NSString *title, NSString *symbol, NSArray<NSView *> *views, NSString *identifier, BOOL card, NSView *control) {
    NSMutableArray<NSView *> *parts = [NSMutableArray array];
    for (NSView *v in views) {
        // A push button sits in a row of its own size, not stretched across the card; checkboxes and popups fill it.
        bool push = [v isKindOfClass:NSButton.class] && ![v isKindOfClass:ADIFWrappingCheckbox.class] && ![v isKindOfClass:NSPopUpButton.class];
        [parts addObject:push ? [ADIFWrapRow rowWithViews:@[ v ]] : v];
    }
    NSStackView *body = [[NSStackView alloc] initWithFrame:NSZeroRect];
    body.detachesHiddenViews = YES;
    body.translatesAutoresizingMaskIntoConstraints = NO;
    for (NSView *part in parts) [body addArrangedSubview:part];
    body.orientation = NSUserInterfaceLayoutOrientationVertical;
    body.alignment = NSLayoutAttributeLeading;
    body.spacing = 10;
    for (NSView *v in parts) {
        [v.widthAnchor constraintEqualToAnchor:body.widthAnchor].active = YES;
        [v setContentCompressionResistancePriority:200 forOrientation:NSLayoutConstraintOrientationHorizontal];  // the panel's width rules
    }
    NSTextField *heading = [NSTextField labelWithString:T(title)];
    heading.font = [NSFont systemFontOfSize:NSFont.systemFontSize + 1 weight:NSFontWeightSemibold];
    NSStackView *header = [[NSStackView alloc] initWithFrame:NSZeroRect];
    header.detachesHiddenViews = YES;
    header.translatesAutoresizingMaskIntoConstraints = NO;
    header.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    header.alignment = NSLayoutAttributeCenterY;
    header.spacing = 7;
    header.edgeInsets = NSEdgeInsetsMake(0, 0, 0, 4);  // keeps the status pill's trailing end inside the heading
    if (symbol.length) {
        NSImageView *icon = [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil] ?: [NSImage new]];
        icon.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:13 weight:NSFontWeightRegular];
        icon.contentTintColor = theme::faint();
        [icon.widthAnchor constraintEqualToConstant:18].active = YES;
        [header addView:icon inGravity:NSStackViewGravityLeading];
    }
    [heading setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    heading.lineBreakMode = NSLineBreakByTruncatingTail;
    [header addView:heading inGravity:NSStackViewGravityLeading];
    ADIFStatusPill *summary = [ADIFStatusPill pill];
    summary.font = theme::small();
    summary.textColor = theme::faint();
    summary.hidden = YES;
    summary.lineBreakMode = NSLineBreakByTruncatingTail;
    [header addView:summary inGravity:NSStackViewGravityTrailing];
    if (control) [header addView:control inGravity:NSStackViewGravityTrailing];  // a toggle, at the heading's trailing end

    // A card's settings sit in a rounded card, inset from its edges; a flat section has none.
    NSView *content = body;
    if (card) {
        ADIFSettingsCard *box = [[ADIFSettingsCard alloc] initWithFrame:NSZeroRect];
        box.translatesAutoresizingMaskIntoConstraints = NO;
        [box addSubview:body];
        [NSLayoutConstraint activateConstraints:@[
            [body.topAnchor constraintEqualToAnchor:box.topAnchor constant:12],
            [body.bottomAnchor constraintEqualToAnchor:box.bottomAnchor constant:-12],
            [body.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:14],
            [body.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-14],
        ]];
        content = box;
    }
    NSStackView *group = [[NSStackView alloc] initWithFrame:NSZeroRect];
    group.translatesAutoresizingMaskIntoConstraints = NO;
    [group addArrangedSubview:header];
    [group addArrangedSubview:content];
    group.detachesHiddenViews = YES;
    group.orientation = NSUserInterfaceLayoutOrientationVertical;
    group.alignment = NSLayoutAttributeLeading;
    group.spacing = 8;
    group.identifier = identifier;
    [header.widthAnchor constraintEqualToAnchor:group.widthAnchor].active = YES;
    [content.widthAnchor constraintEqualToAnchor:group.widthAnchor].active = YES;
    return group;
}

// A flat section: a heading, then its settings.
NSStackView *sectionStack(NSString *title, NSString *symbol, NSArray<NSView *> *views, NSString *identifier) {
    return sectionGroup(title, symbol, views, identifier, NO, nil);
}

// "Callsign:" in the language in use (French puts a space before the colon).
NSString *colon(NSString *label) { return TF(@"{label}:", @{@"label" : label}); }

// A field's name beside its control, as System Settings sets a row: the name leading, the control at the trailing
// edge at a steady width.
NSStackView *field(NSString *label, NSView *control) {
    NSTextField *name = [NSTextField labelWithString:label];
    NSView *spacer = [NSView new];
    [spacer setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    [control.widthAnchor constraintEqualToConstant:260].active = YES;
    NSStackView *row = [NSStackView stackViewWithViews:@[ name, spacer, control ]];
    row.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    row.alignment = NSLayoutAttributeCenterY;
    row.spacing = 12;
    for (NSView *v in @[ name, control ]) [v setContentCompressionResistancePriority:200 forOrientation:NSLayoutConstraintOrientationHorizontal];
    return row;
}

// A setting's name at the leading edge and its switch at the trailing edge, as System Settings sets a toggle row.
NSStackView *toggleRow(NSString *label, NSSwitch *toggle) {
    NSTextField *name = [NSTextField wrappingLabelWithString:label];
    NSView *spacer = [NSView new];
    [spacer setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSStackView *row = [NSStackView stackViewWithViews:@[ name, spacer, toggle ]];
    row.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    row.alignment = NSLayoutAttributeCenterY;
    row.spacing = 12;
    [name setContentCompressionResistancePriority:200 forOrientation:NSLayoutConstraintOrientationHorizontal];
    return row;
}

// A hairline between a page's sections.
static NSBox *settingsRule() {
    NSBox *rule = [NSBox new];
    rule.boxType = NSBoxSeparator;
    rule.translatesAutoresizingMaskIntoConstraints = NO;
    return rule;
}

NSTextField *wrapping(NSString *text, CGFloat size, NSColor *color) {
    NSTextField *t = text.length ? [NSTextField wrappingLabelWithString:T(text)] : [ADIFStatusLine wrappingLabelWithString:@""];
    t.hidden = text.length == 0;
    t.font = [NSFont systemFontOfSize:size];
    t.textColor = color;
    [t setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    return t;
}

// A card's explanation label, with an i beside it for the details (credits, licence, sources, instructions).
NSView *explainedLabel(NSTextField *t, NSString *details) {
    if (!details.length) return t;
    NSStackView *row = [NSStackView stackViewWithViews:@[ t, [ADIFInfoButton infoWithDetails:details] ]];
    row.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    row.alignment = NSLayoutAttributeTop;
    row.spacing = 8;
    return row;
}

// A card's explanation: what its settings are for, and an i beside it for the details.
NSView *explained(NSString *text, NSString *details) {
    return explainedLabel(wrapping(text, NSFont.smallSystemFontSize, theme::faint()), details);
}




// A downloaded area as a card: its name and status pill (the pill at the heading's trailing edge), its summary, and a footnote
// along the bottom with Remove at the lower right. A graphic, when given, sits at the leading edge, centred on the card's height.
ADIFSettingsCard *areaCard(NSString *name, NSString *status, BOOL positive, NSString *summary, NSString *details,
                                  NSString *footnote, NSView *graphic, NSButton *remove) {
    NSTextField *title = [NSTextField labelWithString:name];
    title.font = [NSFont systemFontOfSize:NSFont.systemFontSize weight:NSFontWeightSemibold];
    title.lineBreakMode = NSLineBreakByTruncatingTail;
    ADIFStatusPill *pill = [ADIFStatusPill pill];
    pill.stringValue = status;
    [pill setPositive:positive];
    NSStackView *heading = [[NSStackView alloc] initWithFrame:NSZeroRect];
    heading.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    heading.alignment = NSLayoutAttributeCenterY;
    heading.spacing = 6;
    heading.detachesHiddenViews = YES;
    [heading addView:title inGravity:NSStackViewGravityLeading];
    if (details.length) [heading addView:[ADIFInfoButton infoWithDetails:details] inGravity:NSStackViewGravityLeading];
    [heading addView:pill inGravity:NSStackViewGravityTrailing];

    NSTextField *text = [NSTextField wrappingLabelWithString:summary ?: @""];
    text.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
    text.textColor = theme::faint();
    text.hidden = summary.length == 0;

    NSTextField *foot = [NSTextField labelWithString:footnote ?: @""];
    foot.font = [NSFont systemFontOfSize:10];
    foot.textColor = NSColor.tertiaryLabelColor;
    foot.lineBreakMode = NSLineBreakByTruncatingTail;
    foot.hidden = footnote.length == 0;
    NSStackView *footer = [[NSStackView alloc] initWithFrame:NSZeroRect];
    footer.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    footer.alignment = NSLayoutAttributeCenterY;
    footer.spacing = 8;
    footer.detachesHiddenViews = YES;
    [footer addView:foot inGravity:NSStackViewGravityLeading];
    if (remove) [footer addView:remove inGravity:NSStackViewGravityTrailing];
    footer.hidden = footnote.length == 0 && !remove;

    NSStackView *column = [NSStackView stackViewWithViews:@[ heading, text, footer ]];
    column.orientation = NSUserInterfaceLayoutOrientationVertical;
    column.alignment = NSLayoutAttributeLeading;
    column.spacing = 6;
    column.detachesHiddenViews = YES;
    column.translatesAutoresizingMaskIntoConstraints = NO;

    ADIFSettingsCard *card = [[ADIFSettingsCard alloc] initWithFrame:NSZeroRect];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:column];
    NSMutableArray<NSLayoutConstraint *> *constraints = [NSMutableArray arrayWithArray:@[
        [column.topAnchor constraintEqualToAnchor:card.topAnchor constant:12],
        [column.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-12],
        [column.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
    ]];
    if (graphic) {
        graphic.translatesAutoresizingMaskIntoConstraints = NO;
        [card addSubview:graphic];
        [constraints addObjectsFromArray:@[
            [graphic.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
            [graphic.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
            [graphic.widthAnchor constraintEqualToConstant:104],
            [graphic.heightAnchor constraintEqualToConstant:80],
            [column.leadingAnchor constraintEqualToAnchor:graphic.trailingAnchor constant:14],
            [card.heightAnchor constraintGreaterThanOrEqualToConstant:104],
        ]];
    } else {
        [constraints addObject:[column.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14]];
    }
    [NSLayoutConstraint activateConstraints:constraints];
    for (NSView *v in @[ heading, text, footer ]) [v.widthAnchor constraintEqualToAnchor:column.widthAnchor].active = YES;
    return card;
}

}  // namespace settingsinternal

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _accountCards = [NSMutableDictionary dictionary];
    _profileCards = [NSMutableArray array];
    _groups = [NSMutableDictionary dictionary];
    _groupBodies = [NSMutableDictionary dictionary];
    _groupHeaders = [NSMutableDictionary dictionary];
    _groupSummaries = [NSMutableDictionary dictionary];
    _categoryPages = [NSMutableDictionary dictionary];
    _categoryButtons = [NSMutableDictionary dictionary];
    _categoryDescriptions = [NSMutableDictionary dictionary];

    _welcome = wrapping(@"Welcome to ADIF Lint. Enter your callsign and grid in Your Station: New QSO and the exports use them for "
                        @"a log that doesn't have them yet. Accounts for QRZ.com, LoTW, eQSL and Club Log are further "
                        @"down, when you want them.",
                        NSFont.systemFontSize, NSColor.labelColor);
    _welcome.hidden = YES;
    _welcome.identifier = @"settings.welcome";

    NSArray<NSStackView *> *primaryGroups = @[ [self stationSection], [self editorSection], [self languageSection], [self offlineSection], [self slowNetworkSection], [self nightSection],
                                                [self keyboardSection], [self countrySection], [self lotwSection], [self potaSection],
                                                [self iotaSection], [self mapDetailSection], [self spotsSection], [self applicationsSection],
                                                [self syncSection], [self databaseSection], _dbDataGroup ];
    for (NSStackView *group in primaryGroups) [self registerGroup:group];
    [self registerGroup:_outlinesGroup];
    [self registerGroup:_adifVersionGroup];
    [self registerGroup:_adxGroup];

    NSStackView *accountsGroup = [self accountsSection];
    [self registerGroup:accountsGroup];
    NSStackView *profilesGroup = [self profilesSection];
    [self registerGroup:profilesGroup];

    // The pages, in the sidebar's order: each one's key, title, description, symbol and content, together so they stay in
    // step. POTA Parks shows on Data too: its card moves to whichever of the two is open (selectCategory).
    struct Page {
        NSString *key, *title, *description, *symbol;
        NSArray<NSView *> *content;
    };
    const Page pageTable[] = {
        {@"station", N(@"Station"), N(@"Station identity, callsign, grid square and logs folder."), @"antenna.radiowaves.left.and.right",
         @[ _welcome, _groups[@"settings.station"] ]},
        {@"profiles", N(@"Profiles"),
         N(@"Station profiles for the places, rigs and callsigns you operate from, with each one's LoTW signing and logbook accounts."),
         @"rectangle.stack.person.crop", @[ profilesGroup ]},
        {@"editor", N(@"Editor"), N(@"Validation, syntax highlighting, autocomplete, the Record Panel and ADIF compatibility."), @"square.and.pencil",
         @[ _groups[@"settings.editor"], _adxGroup, _adifVersionGroup ]},
        {@"application", N(@"Preferences"), N(@"Night Mode, Offline Mode, a slow connection, language and keyboard shortcuts."), @"slider.horizontal.3",
         @[ _groups[@"settings.night"], _groups[@"settings.offline"], _groups[@"settings.slownet"], _groups[@"settings.language"], _groups[@"settings.keyboard"] ]},
        {@"accounts", N(@"Online Accounts"), N(@"Accounts for the online services ADIF Lint looks up and uploads to."), @"key", @[ accountsGroup ]},
        {@"applications", N(@"Applications"),
         N(@"Programs on this Mac that ADIF Lint listens to: WSJT-X, N1MM Logger+, MacLoggerDX, rigctld and others, and the log files they write."),
         @"macwindow.on.rectangle", @[ _groups[@"settings.applications"] ]},
        {@"sync", N(@"Sync"),
         N(@"What happens to the QSOs your applications log: the log they go into, a local logbook, and the online logbooks that get "
           @"them, each when you choose."),
         @"arrow.triangle.2.circlepath", @[ _groups[@"settings.sync"] ]},
        {@"database", N(@"Database"), N(@"ADIF Lint's own database on this Mac: local logbooks, the spots it records, and backups of them."),
         @"externaldrive", @[ _groups[@"settings.database"], _groups[@"settings.database.data"] ]},
        {@"map", N(@"Map"),
         N(@"Map detail puts streets, buildings and place names on the Map when you zoom in. Download the regions you log from or "
           @"activate: each is kept on this Mac, so the Map draws it fast and without a network connection. Choose a level of detail; "
           @"more detail means a bigger download."),
         @"map", @[ _groups[@"settings.mapdetail"], _detailRegionCards ]},
        {@"data", N(@"QSO Data"), N(@"What QSOs are checked and filled in from: country data, LoTW users, IOTA groups and POTA parks."), @"cylinder.split.1x2",
         @[ _groups[@"settings.country"], _groups[@"settings.lotwusers"], _groups[@"settings.iota"] ]},
        {@"pota", N(@"POTA"), N(@"POTA parks and their outlines for the Map."), @"leaf", @[ _groups[@"settings.pota"], _outlinesGroup ]},
        {@"spot-sources", N(@"Spot Sources"), N(@"Where spots come from: SpotHole, PSKReporter, DX cluster nodes and ClubsOTA; and where yours are posted."),
         @"dot.radiowaves.left.and.right", @[ _groups[@"settings.spots"] ]},
    };
    NSMutableArray<NSString *> *pageKeys = [NSMutableArray array], *pageTitles = [NSMutableArray array], *descriptions = [NSMutableArray array],
                               *symbols = [NSMutableArray array];
    NSMutableArray<NSArray<NSView *> *> *content = [NSMutableArray array];
    for (const Page &p : pageTable) {
        [pageKeys addObject:p.key];
        [pageTitles addObject:p.title];
        [descriptions addObject:p.description];
        [symbols addObject:p.symbol];
        [content addObject:p.content];
    }
    _categoryKeys = pageKeys;
    _categoryTitles = pageTitles;
    NSMutableArray<NSView *> *pagesInOrder = [NSMutableArray array];

    NSView *root = [[ADIFSettingsDocument alloc] initWithFrame:NSZeroRect];
    root.identifier = @"settings";
    [root.widthAnchor constraintGreaterThanOrEqualToConstant:640].active = YES;
    [root.heightAnchor constraintGreaterThanOrEqualToConstant:420].active = YES;
    NSStackView *sidebar = [NSStackView stackViewWithViews:@[]];
    sidebar.identifier = @"settings.sidebar";
    sidebar.orientation = NSUserInterfaceLayoutOrientationVertical;
    sidebar.detachesHiddenViews = YES;
    sidebar.alignment = NSLayoutAttributeLeading;
    sidebar.spacing = 4;
    sidebar.edgeInsets = NSEdgeInsetsMake(16, 14, 14, 12);
    sidebar.translatesAutoresizingMaskIntoConstraints = NO;
    // The search field is in the window's title bar (ADIFLint.mm), at the top right, as in System Settings.
    _searchField = [[NSSearchField alloc] initWithFrame:NSZeroRect];
    _searchField.translatesAutoresizingMaskIntoConstraints = NO;
    _searchField.placeholderString = T(@"Search Settings");
    _searchField.identifier = @"settings.search";
    _searchField.delegate = self;
    _searchField.target = self;
    _searchField.action = @selector(searchSettings:);
    NSLayoutConstraint *searchWidth = [_searchField.widthAnchor constraintEqualToConstant:220];
    searchWidth.priority = 750;  // the title bar's box gives the field its width; this is its preferred one
    searchWidth.active = YES;
    _searchFeedback = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _searchFeedback.translatesAutoresizingMaskIntoConstraints = NO;
    _searchFeedback.identifier = @"settings.search.feedback";

    // Each category's symbol (the table above), as in System Settings' sidebar; its page heading shows it large in the accent
    // colour.
    NSMutableArray<NSImage *> *icons = [NSMutableArray array];
    for (NSUInteger i = 0; i < symbols.count; ++i) [icons addObject:settingsGlyph(symbols[i], NSColor.controlAccentColor, 30)];
    _categoryIcons = icons;

    for (NSUInteger i = 0; i < _categoryKeys.count; ++i) {
        NSString *key = _categoryKeys[i], *title = _categoryTitles[i];
        ADIFSettingsNavButton *button = [[ADIFSettingsNavButton alloc] initWithFrame:NSZeroRect];
        button.title = T(title);
        button.target = self;
        button.action = @selector(categorySelected:);
        button.buttonType = NSButtonTypeToggle;
        button.bordered = NO;
        button.glyph = settingsGlyph(symbols[i], NSColor.labelColor, 17);
        button.chosenGlyph = settingsGlyph(symbols[i], NSColor.alternateSelectedControlTextColor, 17);
        button.translatesAutoresizingMaskIntoConstraints = NO;
        button.identifier = [@"settings.nav." stringByAppendingString:key];
        button.accessibilityLabel = T(title);
        button.tag = (NSInteger)i;
        [sidebar addArrangedSubview:button];
        [button.widthAnchor constraintEqualToAnchor:sidebar.widthAnchor constant:-26].active = YES;
        [button.heightAnchor constraintEqualToConstant:[key isEqualToString:@"station"] ? 46 : 34].active = YES;
        _categoryButtons[key] = button;

        NSStackView *page = [[NSStackView alloc] initWithFrame:NSZeroRect];
        page.detachesHiddenViews = YES;
        page.translatesAutoresizingMaskIntoConstraints = NO;
        for (NSView *section in content[i]) {
            if (page.arrangedSubviews.count) [page addArrangedSubview:settingsRule()];
            [page addArrangedSubview:section];
        }
        page.orientation = NSUserInterfaceLayoutOrientationVertical;
        page.alignment = NSLayoutAttributeLeading;
        page.spacing = 18;
        page.identifier = [@"settings.page." stringByAppendingString:key];
        for (NSView *section in page.arrangedSubviews)
            [section.widthAnchor constraintEqualToAnchor:page.widthAnchor].active = YES;
        page.hidden = YES;
        _categoryPages[key] = page;
        [pagesInOrder addObject:page];
    }

    [sidebar addArrangedSubview:_searchFeedback];
    [_searchFeedback.widthAnchor constraintEqualToAnchor:sidebar.widthAnchor constant:-26].active = YES;

    NSStackView *main = [NSStackView stackViewWithViews:@[]];
    main.orientation = NSUserInterfaceLayoutOrientationVertical;
    main.detachesHiddenViews = YES;
    main.alignment = NSLayoutAttributeLeading;
    main.spacing = 14;
    main.edgeInsets = NSEdgeInsetsMake(18, 18, 16, 18);
    main.translatesAutoresizingMaskIntoConstraints = NO;
    // The page's heading: its large icon, then its name and a line about it.
    _categoryIcon = [NSImageView imageViewWithImage:_categoryIcons.firstObject];
    [_categoryIcon.widthAnchor constraintEqualToConstant:32].active = YES;
    [_categoryIcon.heightAnchor constraintEqualToConstant:32].active = YES;
    _categoryTitle = [NSTextField labelWithString:@""];
    _categoryTitle.font = [NSFont systemFontOfSize:24 weight:NSFontWeightBold];
    _categoryDescription = wrapping(@"", NSFont.systemFontSize, theme::faint());
    NSStackView *titles = [NSStackView stackViewWithViews:@[ _categoryTitle, _categoryDescription ]];
    titles.orientation = NSUserInterfaceLayoutOrientationVertical;
    titles.alignment = NSLayoutAttributeLeading;
    titles.spacing = 3;
    titles.detachesHiddenViews = YES;
    NSStackView *heading = [NSStackView stackViewWithViews:@[ _categoryIcon, titles ]];
    heading.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    heading.alignment = NSLayoutAttributeTop;
    heading.spacing = 14;
    [main addArrangedSubview:heading];
    _categoryDescription.hidden = NO;
    [_categoryDescription.widthAnchor constraintEqualToAnchor:main.widthAnchor constant:-(36 + 58)].active = YES;
    // A quiet line between the page's heading and its settings: the system separator, as between a page's sections, so it
    // bounds the content without drawing the eye (it follows the appearance, Night Mode's too).
    NSBox *headingRule = settingsRule();
    headingRule.identifier = @"settings.headingRule";
    [main addArrangedSubview:headingRule];
    [headingRule.widthAnchor constraintEqualToAnchor:main.widthAnchor constant:-36].active = YES;

    _settingsScroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    _settingsScroll.hasVerticalScroller = YES;
    _settingsScroll.autohidesScrollers = YES;
    _settingsScroll.drawsBackground = NO;
    _settingsScroll.borderType = NSNoBorder;
    _settingsScroll.translatesAutoresizingMaskIntoConstraints = NO;
    ADIFSettingsDocument *document = [[ADIFSettingsDocument alloc] initWithFrame:NSZeroRect];
    document.translatesAutoresizingMaskIntoConstraints = NO;
    _settingsDocument = document;
    NSStackView *pages = [[NSStackView alloc] initWithFrame:NSZeroRect];
    pages.orientation = NSUserInterfaceLayoutOrientationVertical;
    pages.alignment = NSLayoutAttributeLeading;
    pages.spacing = 0;
    pages.detachesHiddenViews = YES;
    pages.identifier = @"settings.pages";
    pages.translatesAutoresizingMaskIntoConstraints = NO;
    for (NSView *page in pagesInOrder) [pages addArrangedSubview:page];
    [document addSubview:pages];
    for (NSView *page in pages.arrangedSubviews)
        [page.widthAnchor constraintEqualToAnchor:pages.widthAnchor].active = YES;
    _settingsScroll.documentView = document;
    NSClipView *clip = _settingsScroll.contentView;
    [NSLayoutConstraint activateConstraints:@[
        [document.leadingAnchor constraintEqualToAnchor:clip.leadingAnchor],
        [document.topAnchor constraintEqualToAnchor:clip.topAnchor],
        [document.widthAnchor constraintEqualToAnchor:clip.widthAnchor],
        [pages.topAnchor constraintEqualToAnchor:document.topAnchor],
        [pages.leadingAnchor constraintEqualToAnchor:document.leadingAnchor],
        [pages.trailingAnchor constraintEqualToAnchor:document.trailingAnchor],
        [document.bottomAnchor constraintEqualToAnchor:pages.bottomAnchor],
    ]];
    [main addArrangedSubview:_settingsScroll];
    [_settingsScroll.widthAnchor constraintEqualToAnchor:main.widthAnchor constant:-36].active = YES;
    [_settingsScroll.heightAnchor constraintGreaterThanOrEqualToConstant:200].active = YES;

    NSView *divider = [NSView new];
    divider.translatesAutoresizingMaskIntoConstraints = NO;
    divider.wantsLayer = YES;
    divider.layer.backgroundColor = NSColor.separatorColor.CGColor;
    [divider.widthAnchor constraintEqualToConstant:1].active = YES;
    [root addSubview:sidebar];
    [root addSubview:divider];
    [root addSubview:main];
    [NSLayoutConstraint activateConstraints:@[
        [sidebar.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [sidebar.topAnchor constraintEqualToAnchor:root.topAnchor],
        [sidebar.bottomAnchor constraintEqualToAnchor:root.bottomAnchor],
        [sidebar.widthAnchor constraintEqualToConstant:210],
        [divider.leadingAnchor constraintEqualToAnchor:sidebar.trailingAnchor],
        [divider.topAnchor constraintEqualToAnchor:root.topAnchor],
        [divider.bottomAnchor constraintEqualToAnchor:root.bottomAnchor],
        [main.leadingAnchor constraintEqualToAnchor:divider.trailingAnchor],
        [main.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        [main.topAnchor constraintEqualToAnchor:root.topAnchor],
        [main.bottomAnchor constraintEqualToAnchor:root.bottomAnchor],
        [main.widthAnchor constraintGreaterThanOrEqualToConstant:360],
    ]];

    _view = root;
    for (NSUInteger i = 0; i < _categoryKeys.count; ++i) {
        NSStackView *page = _categoryPages[_categoryKeys[i]];
        page.identifier = [@"settings.page." stringByAppendingString:_categoryKeys[i]];
        page.accessibilityLabel = T(_categoryTitles[i]);
        _categoryDescriptions[_categoryKeys[i]] = T(descriptions[i]);
    }
    // The profiles' logbook accounts follow the accounts, wherever they change.
    __weak ADIFSettingsPanel *weakPanel = self;
    _accountsObserver = [[NSNotificationCenter defaultCenter] addObserverForName:ADIFAccountsChangedNotification
                                                                          object:nil
                                                                           queue:nil
                                                                      usingBlock:^(NSNotification *) {
                                                                          ADIFSettingsPanel *panel = weakPanel;
                                                                          if (!panel) return;
                                                                          for (ADIFProfileCard *card in panel->_profileCards) [card refreshAccounts];
                                                                      }];
    [self refresh];
    // The main button of each reference-data group sits in its heading, beside the status pill.
    [self putInHeader:_countryUpdate ofGroup:@"settings.country"];
    [self putInHeader:_potaUpdate ofGroup:@"settings.pota"];
    [self putInHeader:_iotaUpdate ofGroup:@"settings.iota"];
    [self selectCategory:@"station"];
    return self;
}

- (void)registerGroup:(NSStackView *)group {
    NSString *ident = group.identifier;
    _groups[ident] = group;
    _groupHeaders[ident] = group.arrangedSubviews.firstObject;
    NSView *content = group.arrangedSubviews.count > 1 ? group.arrangedSubviews[1] : nil;  // a card's rows are inside it
    _groupBodies[ident] = [content isKindOfClass:ADIFSettingsCard.class] ? (NSStackView *)content.subviews.firstObject : (NSStackView *)content;
    NSStackView *header = _groupHeaders[ident];
    for (NSView *v in header.arrangedSubviews)
        if ([v isKindOfClass:NSTextField.class] && ((NSTextField *)v).stringValue.length == 0) _groupSummaries[ident] = (NSTextField *)v;
}

- (void)selectCategory:(NSString *)key {
    NSUInteger index = [_categoryKeys indexOfObject:key];
    if (index == NSNotFound) return;
    // POTA Parks belongs to both Data and POTA: its one card goes to the page shown (Data's last, POTA's first).
    if ([key isEqualToString:@"data"] || [key isEqualToString:@"pota"]) {
        NSView *parks = _groups[@"settings.pota"];
        NSStackView *page = _categoryPages[key];
        if (parks && page && parks.superview != page) {
            if ([parks.superview isKindOfClass:NSStackView.class]) [(NSStackView *)parks.superview removeArrangedSubview:parks];
            [parks removeFromSuperview];
            if ([key isEqualToString:@"data"]) [page addArrangedSubview:parks];
            else [page insertArrangedSubview:parks atIndex:0];
            [parks.widthAnchor constraintEqualToAnchor:page.widthAnchor].active = YES;
        }
    }
    _selectedCategory = key;
    for (NSString *candidate in _categoryKeys) {
        _categoryPages[candidate].hidden = ![candidate isEqualToString:key];
        _categoryButtons[candidate].state = [candidate isEqualToString:key] ? NSControlStateValueOn : NSControlStateValueOff;
    }
    _categoryTitle.stringValue = T(_categoryTitles[index]);
    _categoryIcon.image = _categoryIcons[index];
    _categoryDescription.stringValue = _categoryDescriptions[key] ?: @"";
    [_settingsScroll layoutSubtreeIfNeeded];
    [_settingsScroll.contentView scrollToPoint:NSZeroPoint];
    [_settingsScroll reflectScrolledClipView:_settingsScroll.contentView];
}

- (void)categorySelected:(NSButton *)sender {
    NSString *prefix = @"settings.nav.";
    if ([sender.identifier hasPrefix:prefix]) [self selectCategory:[sender.identifier substringFromIndex:prefix.length]];
}

- (void)controlTextDidChange:(NSNotification *)notification {
    if (notification.object == _searchField) [self searchSettings:_searchField];
}

- (NSView *)matchingSettingInView:(NSView *)view query:(NSString *)query {
    if (!view) return nil;
    NSMutableString *text = [NSMutableString string];
    if ([view isKindOfClass:NSTextField.class]) {
        NSTextField *field = (NSTextField *)view;
        // A setting's name, field, status and heading are on one line; an explanation wraps over several, and is not searched.
        if (field.editable || field.lineBreakMode != NSLineBreakByWordWrapping)
            [text appendFormat:@"%@ %@", field.stringValue ?: @"", field.placeholderString ?: @""];
    } else if ([view isKindOfClass:NSButton.class]) {
        [text appendString:((NSButton *)view).title ?: @""];
    } else if ([view isKindOfClass:NSPopUpButton.class]) {
        for (NSMenuItem *item in ((NSPopUpButton *)view).itemArray) [text appendFormat:@" %@", item.title];
    } else if ([view isKindOfClass:NSComboBox.class]) {
        NSComboBox *combo = (NSComboBox *)view;
        [text appendFormat:@"%@ %@", combo.stringValue ?: @"", combo.placeholderString ?: @""];
        for (id item in combo.objectValues) [text appendFormat:@" %@", item];
    }
    if ([text rangeOfString:query options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch].location != NSNotFound)
        return view;
    for (NSView *child in view.subviews)
        if (NSView *match = [self matchingSettingInView:child query:query]) return match;
    return nil;
}

- (void)searchSettings:(id)sender {
    NSString *query = [_searchField.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!query.length) {
        _searchFeedback.stringValue = @"";
        _searchFeedback.hidden = YES;
        return;
    }
    // A setting first (its heading, field, button or switch, in any category), then a category's name.
    NSString *matchedCategory = nil;
    NSView *match = nil;
    for (NSString *key in _categoryKeys) {
        match = [self matchingSettingInView:_categoryPages[key] query:query];
        if (match) {
            matchedCategory = key;
            break;
        }
    }
    for (NSUInteger i = 0; !matchedCategory && i < _categoryKeys.count; ++i) {
        NSString *key = _categoryKeys[i];
        NSString *categoryText = [NSString stringWithFormat:@"%@ %@", T(_categoryTitles[i]), _categoryDescriptions[key]];
        if ([categoryText rangeOfString:query options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch].location != NSNotFound)
            matchedCategory = key;
    }
    if (!matchedCategory) {
        _searchFeedback.stringValue = T(@"No matching settings.");
        _searchFeedback.hidden = NO;
        return;
    }
    [self selectCategory:matchedCategory];
    if ([matchedCategory isEqualToString:@"spot-sources"])  // a source's setting opens its card
        for (NSString *key in _spotCards)
            if (match && [match isDescendantOf:_spotCards[key]]) [_spotCards[key] setExpanded:YES];
    _searchFeedback.stringValue = T(@"Showing matching setting.");
    _searchFeedback.hidden = NO;
    if (match) {
        [_settingsScroll layoutSubtreeIfNeeded];
        [match scrollRectToVisible:match.bounds];
    }
}

- (NSString *)categoryForGroup:(NSString *)ident {
    if ([ident hasPrefix:@"settings.station"]) return @"station";
    if ([ident hasPrefix:@"settings.profile"]) return @"profiles";
    if ([ident hasPrefix:@"settings.editor"]) return @"editor";
    if ([ident hasPrefix:@"settings.accounts"] || [ident hasPrefix:@"settings.account."]) return @"accounts";
    if ([ident hasPrefix:@"settings.country"] || [ident hasPrefix:@"settings.lotwusers"] || [ident hasPrefix:@"settings.iota"]) return @"data";
    if ([ident hasPrefix:@"settings.pota"] || [ident hasPrefix:@"settings.outlines"]) return @"pota";
    if ([ident hasPrefix:@"settings.mapdetail"]) return @"map";
    if ([ident hasPrefix:@"settings.spots"]) return @"spot-sources";
    if ([ident hasPrefix:@"settings.applications"] || [ident hasPrefix:@"settings.apps."]) return @"applications";
    if ([ident hasPrefix:@"settings.database"] || [ident hasPrefix:@"settings.db."]) return @"database";
    if ([ident hasPrefix:@"settings.sync"]) return @"sync";
    if ([ident hasPrefix:@"settings.language"] || [ident hasPrefix:@"settings.offline"] || [ident hasPrefix:@"settings.night"] ||
        [ident hasPrefix:@"settings.keyboard"] || [ident hasPrefix:@"settings.slownet"]) return @"application";
    return nil;
}

- (void)showWelcome {
    _welcome.hidden = NO;
    [self selectCategory:@"station"];
    [_view.window makeFirstResponder:_stationCall];
    [_welcome scrollRectToVisible:_welcome.bounds];
}

- (void)openGroup:(NSString *)ident {
    NSString *category = [self categoryForGroup:ident];
    if (category) [self selectCategory:category];
    [_view layoutSubtreeIfNeeded];
    NSView *group = _groups[ident];
    if (group) {
        [_settingsScroll layoutSubtreeIfNeeded];
        [group scrollRectToVisible:group.bounds];
    }
}

// Every switch in Settings: the mini size, in proportion to the cards' headings, so that a row's switch (Editor,
// Preferences, Database) and a card's (accounts, applications, spot sources) are the same size. Its action is called
// when it changes.
- (NSSwitch *)toggleWithAction:(SEL)action {
    NSSwitch *toggle = [[NSSwitch alloc] initWithFrame:NSZeroRect];
    toggle.controlSize = NSControlSizeMini;
    toggle.target = self;
    toggle.action = action;
    return toggle;
}

// A group's status pill: green when what it covers is set up or on.
- (void)markGroup:(NSString *)ident positive:(BOOL)positive {
    ADIFStatusPill *pill = (ADIFStatusPill *)self->_groupSummaries[ident];
    if ([pill isKindOfClass:ADIFStatusPill.class]) pill.positive = positive;
}

// A group's main button goes in its heading, beside its status pill, as a row's action does in System Settings.
- (void)putInHeader:(NSButton *)button ofGroup:(NSString *)ident {
    NSStackView *body = _groupBodies[ident];
    NSView *holder = button.superview;  // the row sectionStack put it in, if it is a push button's
    if ([holder isKindOfClass:ADIFWrapRow.class] && holder.superview == body) [holder removeFromSuperview];
    [button removeFromSuperview];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [_groupHeaders[ident] addView:button inGravity:NSStackViewGravityTrailing];
}

// What each group's heading says is set in it, at a glance.
- (void)summarize {
    if (!_groups) return;
    auto say = ^(NSString *ident, NSString *text) {
        NSTextField *summary = self->_groupSummaries[ident];
        summary.stringValue = text ?: @"";
        summary.hidden = summary.stringValue.length == 0;
    };
    NSMutableArray *station = [NSMutableArray array];
    for (NSTextField *f in @[ _stationCall, _stationGrid ])
        if (f.stringValue.length) [station addObject:f.stringValue.uppercaseString];
    NSString *stationText = station.count ? [station componentsJoinedByString:@" \u00B7 "] : T(@"not set");
    say(@"settings.station", stationText);
    [self markGroup:@"settings.station" positive:station.count > 0];
    ADIFSettingsNavButton *stationNav = (ADIFSettingsNavButton *)_categoryButtons[@"station"];
    stationNav.subtitle = stationText;
    [stationNav setNeedsDisplay:YES];
    NSArray<NSSwitch *> *editing = _checkOnOpen ? [_editorBoxes arrayByAddingObject:_checkOnOpen] : _editorBoxes;
    NSInteger on = 0;
    for (NSSwitch *b in editing) on += b.state == NSControlStateValueOn;
    say(@"settings.editor", [_adifVersion.selectedItem.representedObject isEqual:@"file"]
                                ? TF(@"{on} of {all} on \u00B7 each log's ADIF_VER", @{@"on" : @(on), @"all" : @(editing.count)})
                                : TF(@"{on} of {all} on \u00B7 ADIF {version}", @{@"on" : @(on), @"all" : @(editing.count),
                                                                               @"version" : @(adif::specVersion())}));
    [self markGroup:@"settings.editor" positive:on > 0];
    say(@"settings.language", _language.titleOfSelectedItem);
    NSInteger regions = (NSInteger)_detailRegionCards.arrangedSubviews.count - 1;  // less the line that says none
    say(@"settings.mapdetail", regions ? TP(@"{n} region", @"{n} regions", regions) : T(@"none downloaded"));
    [self markGroup:@"settings.mapdetail" positive:regions > 0];
    NSMutableArray *sources = [NSMutableArray array];
    {
        spotfeeds::Config sc = spotfeeds::config();
        if (sc.spothole) [sources addObject:@"Spothole"];
        if (sc.psk) [sources addObject:@"PSKReporter"];
        size_t nodes = (size_t)std::count_if(sc.clusters.begin(), sc.clusters.end(), [](const spotfeeds::ClusterNode &n) { return n.on; });
        if (nodes == 1) [sources addObject:T(@"DX cluster")];
        else if (nodes > 1) [sources addObject:TP(@"{n} DX cluster", @"{n} DX clusters", (long long)nodes)];
        if (sc.clubsota) [sources addObject:@"ClubsOTA"];
        if (sc.hrdlog) [sources addObject:@"HRDLog.net"];
    }
    // Two by name; more as a count, so the heading keeps room for its title and Add.
    say(@"settings.spots", !sources.count       ? T(@"none")
                           : sources.count <= 2 ? [sources componentsJoinedByString:@", "]
                                                : TP(@"{n} source on", @"{n} sources on", (long long)sources.count));
    [self markGroup:@"settings.spots" positive:sources.count > 0];
    {
        const std::vector<adif::apps::Instance> &apps = applications::instances();
        size_t appsOn = (size_t)std::count_if(apps.begin(), apps.end(), [](const adif::apps::Instance &i) { return i.on; });
        say(@"settings.applications", apps.empty() ? T(@"none added") : TP(@"{n} application", @"{n} applications", (long long)apps.size()));
        NSUInteger books = _dbBookCards.count;
        say(@"settings.database", books ? TP(@"{n} logbook", @"{n} logbooks", (long long)books) : T(@"none yet"));
        std::vector<adif::sync::Pipeline> pipes = syncengine::pipelines();
        size_t pipesOn = (size_t)std::count_if(pipes.begin(), pipes.end(), [](const adif::sync::Pipeline &p) { return p.on; });
        say(@"settings.sync", pipes.empty() ? T(@"none yet") : TP(@"{n} pipeline", @"{n} pipelines", (long long)pipes.size()));
        [self markGroup:@"settings.sync" positive:pipesOn > 0 && monitor::running()];
        [self markGroup:@"settings.applications" positive:appsOn > 0];
    }
    // The accounts: how many are set up; each card's pills follow its store and the order.
    std::vector<ai::Account> accounts = integrations::listed(Scope::Account);
    BOOL anyOn = NO;
    for (const ai::Account &a : accounts) anyOn |= a.enabled;
    say(@"settings.accounts", accounts.empty() ? T(@"none set up") : TP(@"{n} account", @"{n} accounts", (long long)accounts.size()));
    [self markGroup:@"settings.accounts" positive:anyOn];
    for (ADIFAccountCard *card in _accountCards.allValues) [card refreshFromStore];
    [_pendingAccount refreshFromStore];
    // The profiles.
    NSUInteger profiles = _profileCards.count;
    say(@"settings.profiles", profiles ? TP(@"{n} profile", @"{n} profiles", (long long)profiles) : T(@"none set up"));
    [self markGroup:@"settings.profiles" positive:profiles > 0];
    // Each reference set's heading: Downloading while its download runs, else Installed once it is here.
    auto reference = ^(NSString *ident, BOOL busy, BOOL have) {
        say(ident, busy ? T(@"Downloading") : have ? T(@"Installed") : T(@"Not installed"));
        [self markGroup:ident positive:have && !busy];
    };
    BOOL lotwHave = ADIFLotwUsersOn();
    reference(@"settings.lotwusers", _lotwBusy, lotwHave);
    _lotwUpdate.title = T(lotwHave ? @"Update" : @"Download");
    BOOL outlinesShown = parkoutlines::shown();
    say(@"settings.outlines", outlinesShown ? T(@"On") : T(@"Off"));
    [self markGroup:@"settings.outlines" positive:outlinesShown && !parkoutlines::all().empty()];
    BOOL installed = !ADIFCountries().empty();
    reference(@"settings.country", _countryBusy, installed);
    _countryUpdate.title = T(installed ? @"Update" : @"Download");  // Update once the data is here
    BOOL potaDownloaded = ADIFPotaParks().size() > 0;
    reference(@"settings.pota", _potaBusy, potaDownloaded);
    _potaUpdate.title = T(potaDownloaded ? @"Update" : @"Download");
    BOOL iotaDownloaded = !ADIFIotaGroups().empty();
    reference(@"settings.iota", _iotaBusy, iotaDownloaded);
    _iotaUpdate.title = T(iotaDownloaded ? @"Update" : @"Download");
}

- (void)refresh {
    [self fillSpots];
    for (ADIFAccountCard *card in _accountCards.allValues) [card reloadFields];
    [self rebuildAccounts];
    [self rebuildProfiles];
    [self summarize];
}

- (void)showSource:(NSInteger)source {
    [self refresh];
    if (source == -3) {  // country data
        [self openGroup:@"settings.country"];
        [self focusSetting:_countryUpdate];
        return;
    }
    if (source == -4) {  // spots
        [self openGroup:@"settings.spots"];
        [self focusSetting:_spotsView];
        return;
    }
    if (source == -5) {  // applications
        [self openGroup:@"settings.applications"];
        [self focusSetting:_appsView];
        return;
    }
    if (source == -6) {  // Sync
        [self openGroup:@"settings.sync"];
        [self rebuildSyncCards];
        [self fillSyncStatus];
        [self focusSetting:_syncView];
        return;
    }
    const Integration *in = source >= 0 ? integrations::forLegacySource((int)source) : nullptr;
    if (in) [self showIntegration:ADIFString(in->id)];
}

- (void)showIntegration:(NSString *)integration {
    [self refresh];
    // The account's card, opened (an integration's first, else its first logbook's); one with no account yet is set up at once.
    const Integration *in = integrations::find(ADIFStd(integration));
    if (!in || in->scope != Scope::Account || !integrations::supported(*in)) return;
    ADIFAccountCard *card = _accountCards[accountKey(in->id, nil)];
    for (const ai::Account &a : accountsOf(*in))
        if (!card) card = _accountCards[accountKey(a.integration, ADIFString(a.label))];
    if (!card) {
        [self beginAddSheetScope:in->scope direct:in];
        return;
    }
    [card setExpanded:YES];
    [self openGroup:@"settings.accounts"];
    [_settingsScroll layoutSubtreeIfNeeded];
    [card scrollRectToVisible:card.bounds];
    [card focusFirstField];
}

- (void)focusSetting:(NSView *)view {
    if (!view) return;
    [_view.window makeFirstResponder:view];
    [_settingsScroll layoutSubtreeIfNeeded];
    [view scrollRectToVisible:view.bounds];
}

@end
