// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' Reference Data page (ReferenceDataPage.h): its search table; then the lookups (country data, LoTW users, IOTA groups), POTA's
// park list and its parks' outlines, and Map Detail with a card for each region downloaded.
#import "Settings/Pages/ReferenceDataPage.h"
#import "Settings/SettingsInternal.h"

#import "UI/Controls.h"
#import "UI/Theme.h"
#import "UI/WrapRow.h"
#import "Foundation/L10n.h"
#import "Foundation/Strings.h"

#import "Services/Country.h"
#import "Services/IotaGroups.h"
#import "Services/LotwUsers.h"
#import "Services/MapDetail.h"
#import "Services/ParkOutlines.h"
#import "Services/PotaParks.h"
#import "Settings/SettingsWindow.h"

#include "Foundation/PluginHost.h"
#include "adif_geo.h"

#include <string>

using namespace settingsinternal;

namespace {

// What the page shows, in its order: each group's heading, then what is in it (Search.h, searchEntries); the page labels its rows
// from it, so each label is written once.
const settingssearch::Entries &entries() {
    static const settingssearch::Entries table = {
        {@"settings.country", nil, N(@"Country Data")},
        {@"settings.country", @"settings.country.update", N(@"Update"), N(@"Download")},
        {@"settings.lotwusers", nil, N(@"LoTW Users")},
        {@"settings.lotwusers", @"settings.lotwusers.update", N(@"Download"), N(@"Update")},
        {@"settings.iota", nil, N(@"IOTA Groups")},
        {@"settings.iota", @"settings.iota.update", N(@"Download"), N(@"Update")},
        {@"settings.pota", nil, N(@"POTA Parks")},
        {@"settings.pota", @"settings.pota.update", N(@"Download"), N(@"Update")},
        {@"settings.outlines", nil, N(@"Park Outlines")},
        {@"settings.outlines", @"settings.outlines.location", @"", nil, &settings::outlinesLocation.spec, true, N(@"POTA location, such as US-IL")},
        {@"settings.outlines", @"settings.outlines.download", N(@"Download")},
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

@implementation ADIFReferenceDataPage {
    NSTextField *_countryStatus;
    NSButton *_countryUpdate, *_lotwUpdate;
    NSTextField *_lotwStatus, *_iotaStatus;
    NSButton *_iotaUpdate;
    BOOL _countryBusy, _lotwBusy, _iotaBusy;  // a download started here, until its result comes back
    NSTextField *_potaStatus;
    NSButton *_potaUpdate;
    BOOL _potaBusy;  // a download started here, until its result comes back
    NSString *_outlinesBusy;                             // the POTA location whose outlines are downloading
    NSComboBox *_outlinesLocation;
    NSButton *_outlinesDownload;
    NSSwitch *_outlinesOn;
    NSStackView *_outlinesCards;  // a card for each location downloaded
    NSTextField *_outlinesNone, *_outlinesStatus, *_outlinesSummary;
    NSStackView *_outlinesGroup;  // the POTA outlines card
    NSTextField *_detailWhat;                            // what the detail level chosen holds
    NSArray<NSString *> *_detailWhats;                   // each level's, from Basic
    NSPopUpButton *_detailRegion;
    NSStackView *_detailRegionCards;  // the region cards
    NSSegmentedControl *_detailLevel;
    NSArray<NSNumber *> *_detailZooms;  // each segment's zoom, Basic first
    NSButton *_detailCheck, *_detailDownload, *_detailStop;
    NSTextField *_detailStatus, *_detailNone;
}

// The lookups, then the parks (POTA's park list makes Park Outlines' card too), then Map Detail and its regions' cards.
- (NSArray<NSView *> *)sections {
    NSStackView *parks = [self potaSection], *detail = [self mapDetailSection];
    NSArray<NSStackView *> *groups = @[ [self countrySection], [self lotwSection], [self iotaSection], parks, _outlinesGroup, detail ];
    for (NSStackView *group in groups) [self registerGroup:group];
    return [groups arrayByAddingObject:_detailRegionCards];
}

- (NSStackView *)countrySection {
    NSView *help = explained(@"Works out a call's DXCC entity, CQ and ITU zones and continent from its prefix, offline, for Enrich and New QSO.",
                             @"Credits: Jim Reisert, AD1C, Big CTY country files (country-files.com).\n"
                             @"Licence: MIT (data/cty-copyright.txt).\n"
                             @"Update downloads the newest release, updated every few weeks.");
    _countryUpdate = [NSButton buttonWithTitle:label(@"settings.country", @"settings.country.update") target:self action:@selector(countryUpdate:)];
    _countryUpdate.identifier = @"settings.country.update";
    _countryStatus = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    return sectionGroup(groupTitle(@"settings.country"), @"flag", @[ help, _countryUpdate, _countryStatus ], @"settings.country", YES, nil);
}

- (NSStackView *)lotwSection {
    NSView *help = explained(@"Shows which stations upload to LoTW, and when they last did, in New QSO's lookup and in the Spots window.",
                             @"Credits: ARRL's LoTW user activity list (lotw.arrl.org/lotw-user-activity.csv), about 6 MB; not included with ADIF Lint.\n"
                             @"Downloaded when you press Update, and again once a week, into the plugin's settings folder on this Mac.");
    // Update takes the switch's place in the heading: the list is in use whenever it is downloaded.
    _lotwUpdate = [NSButton buttonWithTitle:label(@"settings.lotwusers", @"settings.lotwusers.update") target:self action:@selector(lotwUpdate:)];
    _lotwUpdate.identifier = @"settings.lotwusers.update";
    _lotwStatus = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    return sectionGroup(groupTitle(@"settings.lotwusers"), @"checkmark.seal", @[ help, _lotwStatus ], @"settings.lotwusers", YES, _lotwUpdate);
}

- (void)lotwUpdate:(id)sender {
    _lotwBusy = YES;
    _lotwUpdate.enabled = NO;
    _lotwStatus.stringValue = T(@"Downloading ARRL's LoTW user list...");
    [self summarize];
    ADIFUpdateLotwUsers(^(BOOL ok, NSString *message) { [self setLotwUsersStatus:message ok:ok]; });
}

- (void)setLotwUsersStatus:(NSString *)text ok:(BOOL)ok {
    _lotwBusy = NO;
    _lotwUpdate.enabled = YES;
    _lotwStatus.stringValue = T(text);
    _lotwStatus.textColor = ok ? theme::faint() : theme::error();
    [self summarize];
}

- (NSStackView *)iotaSection {
    NSView *help = explained(@"Draws IOTA's island groups on the Map, with the groups in your log filled in.",
                             @"Credits: \u00A9 RSGB and IOTA Ltd. IOTA is a registered trade mark of the RSGB.\n"
                             @"Not included with ADIF Lint: downloaded from iota-world.org (about 290 KB) for your own personal, "
                             @"non-commercial use, into the plugin's settings folder on this Mac.");
    _iotaUpdate = [NSButton buttonWithTitle:label(@"settings.iota", @"settings.iota.update") target:self action:@selector(iotaUpdate:)];
    _iotaUpdate.identifier = @"settings.iota.update";
    _iotaStatus = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    return sectionGroup(groupTitle(@"settings.iota"), @"drop", @[ help, _iotaUpdate, _iotaStatus ], @"settings.iota", YES, nil);
}

- (void)iotaUpdate:(id)sender {
    _iotaBusy = YES;
    _iotaUpdate.enabled = NO;
    _iotaStatus.stringValue = T(@"Downloading IOTA's group list...");
    _iotaStatus.textColor = theme::faint();
    [self summarize];
    ADIFUpdateIotaGroups(^(BOOL ok, NSString *message) {
        [self setIotaStatus:message ok:ok];
        if (ok) [NSNotificationCenter.defaultCenter postNotificationName:ADIFIotaGroupsChangedNotification object:nil];
    });
}

- (void)setIotaStatus:(NSString *)text ok:(BOOL)ok {
    _iotaBusy = NO;
    _iotaUpdate.enabled = YES;
    _iotaStatus.stringValue = T(text);
    _iotaStatus.textColor = ok ? theme::faint() : theme::error();
    [self summarize];
}

- (void)countryUpdate:(id)sender {
    _countryBusy = YES;
    _countryUpdate.enabled = NO;
    _countryStatus.stringValue = T(@"Downloading the newest country file...");
    _countryStatus.textColor = theme::faint();
    [self summarize];
    ADIFUpdateCountryData(^(BOOL ok, NSString *message) { [self setCountryStatus:message ok:ok]; });
}

- (void)setCountryStatus:(NSString *)text ok:(BOOL)ok {
    _countryBusy = NO;
    _countryUpdate.enabled = YES;
    _countryStatus.stringValue = T(text);
    _countryStatus.textColor = ok ? theme::faint() : theme::error();
    [self summarize];
}

- (NSStackView *)potaSection {
    NSView *help = explained(@"Puts POTA parks on the Map: the ones you've activated or hunted, and the ones you haven't worked yet.",
                             @"Credits: Parks on the Air (pota.app), the park list: about 9.5 MB, every park's name and place.\n"
                             @"Downloaded when you press Download, into the plugin's settings folder on this Mac. ADIF Lint isn't affiliated "
                             @"with Parks on the Air, a registered service mark.");
    _potaUpdate = [NSButton buttonWithTitle:label(@"settings.pota", @"settings.pota.update") target:self action:@selector(potaUpdate:)];
    _potaUpdate.identifier = @"settings.pota.update";
    _potaStatus = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    // Park Outlines has a card of its own, below the POTA parks card.
    NSView *outlinesHelp = explained(
        @"Draws each park as its outline on the Map, one POTA location at a time (US-IL, DE-HE, VK-NSW).",
        @"Downloaded when you press Download: OpenStreetMap's areas tagged with the park's reference (through Overpass, \u00A9 OpenStreetMap "
        @"contributors, ODbL); pota-map.info's for Austria, Czechia, Denmark, Germany, Luxembourg and Switzerland (DK5UR's compilation of "
        @"government park data); and USGS's PAD-US for US parks (public domain), matched by name and by POTA's place (drawn dashed, and "
        @"said so). A state can take a minute; Overpass is sometimes too busy, and then OpenStreetMap's are left for another try.");
    _outlinesLocation = [[NSComboBox alloc] initWithFrame:NSZeroRect];
    _outlinesLocation.completes = YES;
    _outlinesLocation.numberOfVisibleItems = 15;
    _outlinesLocation.placeholderString = settingssearch::hint(entries(), @"settings.outlines", @"settings.outlines.location");
    _outlinesLocation.identifier = @"settings.outlines.location";
    [_outlinesLocation.widthAnchor constraintEqualToConstant:150].active = YES;  // a location's reference is short
    _outlinesLocation.target = self;
    _outlinesLocation.action = @selector(outlinesLocationChosen:);
    _outlinesDownload = [NSButton buttonWithTitle:label(@"settings.outlines", @"settings.outlines.download") target:self action:@selector(outlinesDownload:)];
    _outlinesDownload.identifier = @"settings.outlines.download";
    ADIFWrapRow *outlinesRow = [ADIFWrapRow rowWithViews:@[ _outlinesLocation, _outlinesDownload ]];
    _outlinesStatus = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _outlinesStatus.identifier = @"settings.outlines.status";
    // What is downloaded: a card for each location, and all of them summed up.
    _outlinesCards = [[NSStackView alloc] initWithFrame:NSZeroRect];
    _outlinesCards.orientation = NSUserInterfaceLayoutOrientationVertical;
    _outlinesCards.alignment = NSLayoutAttributeLeading;
    _outlinesCards.spacing = 12;
    _outlinesCards.detachesHiddenViews = YES;
    _outlinesCards.identifier = @"settings.outlines.cards";
    _outlinesNone = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _outlinesNone.identifier = @"settings.outlines.none";
    _outlinesSummary = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _outlinesSummary.identifier = @"settings.outlines.summary";
    _outlinesOn = [self toggleWithAction:@selector(outlinesToggled:)];  // in the card's heading
    _outlinesOn.identifier = @"settings.outlines.switch";
    _outlinesOn.accessibilityLabel = T(@"Show park outlines on the Map");
    _outlinesOn.state = parkoutlines::shown() ? NSControlStateValueOn : NSControlStateValueOff;
    [self fillOutlines];
    _outlinesGroup = sectionGroup(groupTitle(@"settings.outlines"), @"mappin.and.ellipse",
                                  @[ outlinesHelp, outlinesRow, _outlinesStatus, _outlinesCards, _outlinesSummary ],
                                  @"settings.outlines", YES, _outlinesOn);
    return sectionGroup(groupTitle(@"settings.pota"), @"leaf", @[ help, _potaUpdate, _potaStatus ], @"settings.pota", YES, nil);
}

// The locations to choose from (the park list's), the one to offer (the last chosen, else your
// grid's nearest park's), and what is downloaded.
- (void)fillOutlines {
    if (!_outlinesLocation) return;
    std::vector<std::string> locations = parkoutlines::locations();
    [_outlinesLocation removeAllItems];
    for (const std::string &l : locations) [_outlinesLocation addItemWithObjectValue:@(l.c_str())];
    if (!_outlinesLocation.stringValue.length) {
        std::string chosen = settings::outlinesLocation.get();
        double lat, lon;
        if (chosen.empty() && adif::gridToLatLon(settings::stationGrid.get(), &lat, &lon)) {
            double best = 1e9;
            for (const adif::PotaPark &p : ADIFPotaParks().parks()) {
                if (!p.active || !p.placed) continue;
                double d = std::hypot(p.lat - lat, (p.lon - lon) * std::cos(lat * M_PI / 180));
                if (d < best) best = d, chosen = p.location.substr(0, p.location.find(','));
            }
        }
        _outlinesLocation.stringValue = @(chosen.c_str());
    }
    bool none = locations.empty();
    _outlinesLocation.enabled = !none && !parkoutlines::busy();
    _outlinesDownload.enabled = !none && !parkoutlines::busy();
    std::vector<parkoutlines::Downloaded> have = parkoutlines::downloaded();
    [self showOutlineCards:have];
    _outlinesSummary.stringValue = @(parkoutlines::summary(have).c_str());
    if (parkoutlines::busy()) return;
    if (none) {
        _outlinesStatus.stringValue = T(@"Download POTA's park list first.");
        _outlinesStatus.textColor = theme::faint();
    } else {
        [self showOutlinesLocation];
    }
}

// What the location chosen has: its parks, and what was downloaded for it, and when.
- (void)showOutlinesLocation {
    std::string location = ADIFStd([[_outlinesLocation.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] uppercaseString]);
    size_t parks = parkoutlines::parksIn(location);
    std::string text;
    if (location.empty() || !parks) {
        text = location.empty() ? "" : adif::i18n::trf("{location}: no parks there in POTA's list.", {{"location", location}});
    } else {
        text = adif::i18n::trp("{location}: {n} park; not downloaded.", "{location}: {n} parks; not downloaded.", (long long)parks,
                               {{"location", location}});
        for (const parkoutlines::Downloaded &d : parkoutlines::downloaded())
            if (d.location == location)
                text = adif::i18n::trp("{location}: {have} of {n} park has an outline ({from}), downloaded {date}. Download again to update.",
                                       "{location}: {have} of {n} parks have an outline ({from}), downloaded {date}. Download again to update.",
                                       (long long)d.parks,
                                       {{"location", location}, {"have", std::to_string(d.outlines)}, {"from", parkoutlines::sources(d)}, {"date", d.date}});
    }
    _outlinesStatus.stringValue = @(text.c_str());
    _outlinesStatus.textColor = theme::faint();
}

- (void)outlinesLocationChosen:(id)sender {
    if (!parkoutlines::busy()) [self showOutlinesLocation];
}

- (void)outlinesDownload:(id)sender {
    std::string location = ADIFStd([[_outlinesLocation.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] uppercaseString]);
    settings::outlinesLocation.set(location);
    _outlinesLocation.stringValue = @(location.c_str());  // as POTA writes it
    _outlinesDownload.enabled = NO, _outlinesLocation.enabled = NO;
    _outlinesBusy = location.empty() ? nil : @(location.c_str());
    __weak ADIFReferenceDataPage *weakSelf = self;
    parkoutlines::download(
        location,
        ^(NSString *what) {
            ADIFReferenceDataPage *me = weakSelf;
            if (!me) return;
            me->_outlinesStatus.stringValue = what;
            me->_outlinesStatus.textColor = theme::faint();
        },
        ^(BOOL ok, NSString *message) {
            ADIFReferenceDataPage *me = weakSelf;
            if (!me) return;
            me->_outlinesBusy = nil;
            [me fillOutlines];
            me->_outlinesStatus.stringValue = message;
            me->_outlinesStatus.textColor = ok ? theme::faint() : theme::error();
        });
    [self fillOutlines];  // the card of this location now says Downloading (its Download is off until the result)
}

// A card for each location downloaded (or a line saying there are none). Each card is greyed out while the Map doesn't
// draw park outlines, and its Remove is off while a download runs.
- (void)showOutlineCards:(const std::vector<parkoutlines::Downloaded> &)have {
    for (NSView *old in [_outlinesCards.arrangedSubviews copy]) {
        [_outlinesCards removeArrangedSubview:old];
        [old removeFromSuperview];
    }
    if (have.empty()) {
        _outlinesNone.stringValue = T(@"No park outlines downloaded yet. Choose a POTA location and press Download.");
        [_outlinesCards addArrangedSubview:_outlinesNone];
        return;
    }
    BOOL shown = parkoutlines::shown(), idle = !parkoutlines::busy();
    for (const parkoutlines::Downloaded &d : have) {
        NSString *location = @(d.location.c_str());
        BOOL busy = [_outlinesBusy isEqualToString:location];
        NSString *size = [NSByteCountFormatter stringFromByteCount:d.bytes countStyle:NSByteCountFormatterCountStyleFile];
        std::string summary = adif::i18n::trp("{have} of {n} park has an outline ({from}).", "{have} of {n} parks have an outline ({from}).",
                                              (long long)d.parks, {{"have", std::to_string(d.outlines)}, {"from", parkoutlines::sources(d)}});
        NSString *footnote = TF(@"{size}, downloaded {date}", @{@"size" : size, @"date" : @(d.date.c_str())});
        NSString *details = [NSString stringWithFormat:@"Sources: %s.\nOpenStreetMap contributors (ODbL), pota-map.info (DK5UR) and USGS PAD-US "
                                                       @"(public domain). Their licences are in data/SOURCE.md.", parkoutlines::sources(d).c_str()];
        ADIFAreaButton *remove = [ADIFAreaButton buttonWithTitle:T(@"Remove") target:self action:@selector(outlinesRemove:)];
        remove.area = location;
        remove.identifier = @"settings.outlines.remove";
        remove.enabled = idle;
        ADIFSettingsCard *card = areaCard(location, busy ? T(@"Downloading") : T(@"Installed"), !busy, @(summary.c_str()), details, footnote, nil, remove);
        card.identifier = @"settings.outlines.card";
        card.alphaValue = shown ? 1 : 0.4;
        [_outlinesCards addArrangedSubview:card];
        [card.widthAnchor constraintEqualToAnchor:_outlinesCards.widthAnchor].active = YES;
    }
}

- (void)outlinesRemove:(ADIFAreaButton *)sender {
    parkoutlines::remove(ADIFStd(sender.area));
    [self fillOutlines];
}

- (void)outlinesToggled:(id)sender {
    parkoutlines::setShown(_outlinesOn.state == NSControlStateValueOn);
    [self fillOutlines];
    [self summarize];
}

- (void)potaUpdate:(id)sender {
    _potaBusy = YES;
    _potaUpdate.enabled = NO;
    _potaStatus.stringValue = T(@"Downloading POTA's park list...");
    _potaStatus.textColor = theme::faint();
    [self summarize];
    ADIFUpdatePotaParks(^(BOOL ok, NSString *message) {
        [self setPotaStatus:message ok:ok];
        if (ok) [NSNotificationCenter.defaultCenter postNotificationName:ADIFPotaParksChangedNotification object:nil];
    });
}

- (void)setPotaStatus:(NSString *)text ok:(BOOL)ok {
    _potaBusy = NO;
    [self fillOutlines];  // the list's locations (it may have just been downloaded)
    _potaUpdate.enabled = YES;
    _potaStatus.stringValue = T(text);
    _potaStatus.textColor = ok ? theme::faint() : theme::error();
    [self summarize];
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
    __weak ADIFReferenceDataPage *me = self;
    for (NSArray *region in installed) {  // @[ path, name, summary, size, outline or NSNull ]
        NSString *path = region[0];
        ADIFAreaButton *remove = [ADIFAreaButton buttonWithTitle:T(@"Remove") target:nil action:nil];
        ADIFOnAction(remove, ^{
            ADIFReferenceDataPage *panel = me;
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

// What its groups' headings say (Settings' summarize).
- (void)summarizeGroups {
    auto say = ^(NSString *ident, NSString *text) { [self say:text ofGroup:ident]; };
    // Each reference set's heading: Downloading while its download runs (in the busy colour), else Installed once it is here.
    auto reference = ^(NSString *ident, BOOL busy, BOOL have) {
        say(ident, busy ? T(@"Downloading") : have ? T(@"Installed") : T(@"Not installed"));
        [self markGroup:ident positive:have && !busy];
        [self markGroup:ident busy:busy];
    };
    BOOL lotwHave = ADIFLotwUsersOn();
    reference(@"settings.lotwusers", _lotwBusy, lotwHave);
    _lotwUpdate.title = T(lotwHave ? @"Update" : @"Download");
    BOOL installed = !ADIFCountries().empty();
    reference(@"settings.country", _countryBusy, installed);
    _countryUpdate.title = T(installed ? @"Update" : @"Download");  // Update once the data is here
    BOOL iotaDownloaded = !ADIFIotaGroups().empty();
    reference(@"settings.iota", _iotaBusy, iotaDownloaded);
    _iotaUpdate.title = T(iotaDownloaded ? @"Update" : @"Download");
    BOOL outlinesShown = parkoutlines::shown();
    say(@"settings.outlines", outlinesShown ? T(@"On") : T(@"Off"));
    [self markGroup:@"settings.outlines" positive:outlinesShown && !parkoutlines::all().empty()];
    BOOL potaDownloaded = ADIFPotaParks().size() > 0;
    reference(@"settings.pota", _potaBusy, potaDownloaded);
    _potaUpdate.title = T(potaDownloaded ? @"Update" : @"Download");
    NSInteger regions = (NSInteger)_detailRegionCards.arrangedSubviews.count - 1;  // less the line that says none
    say(@"settings.mapdetail", regions ? TP(@"{n} region", @"{n} regions", regions) : T(@"none downloaded"));
    [self markGroup:@"settings.mapdetail" positive:regions > 0];
}

+ (settingssearch::Entries)searchEntries {
    return entries();
}

@end
