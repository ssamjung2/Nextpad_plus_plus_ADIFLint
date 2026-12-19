// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' Reference Data page: see ReferenceDataPage.h. Its parts: its search table and each dataset's details; its three groups,
// each dataset a row made alike (downloadRow); Manage…, a dataset's parts under its row; and each row's state (showRow).
//
// Identifiers:   settings.country.update, settings.lotwusers.update, settings.iota.update, settings.pota.update; settings.outlines
//                (.manage, .status; its parts settings.outlines.parts: .location, .download, .cards, .card, .remove, .none, .summary),
//                settings.outlines.switch; settings.mapregions.manage, settings.mapdetail.stop and .status; Map detail's parts
//                settings.mapdetail.parts: .region, .level, .check, .download, .regions, .none, .region.<path>.
// Notifications: ADIFIotaGroupsChangedNotification and ADIFPotaParksChangedNotification (their services'), after a download here.
#import "Settings/Pages/ReferenceDataPage.h"
#import "Settings/SettingsInternal.h"

#import "UI/Controls.h"
#import "UI/ToolPane.h"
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
        {@"settings.lookups", nil, N(@"Lookups")},
        {@"settings.country", nil, N(@"Country data")},
        {@"settings.country", @"settings.country.update", N(@"Update"), N(@"Download")},
        {@"settings.lotwusers", nil, N(@"LoTW users")},
        {@"settings.lotwusers", @"settings.lotwusers.update", N(@"Download"), N(@"Update")},
        {@"settings.iota", nil, N(@"IOTA groups")},
        {@"settings.iota", @"settings.iota.update", N(@"Download"), N(@"Update")},
        {@"settings.parks", nil, N(@"Parks")},
        {@"settings.pota", nil, N(@"POTA parks")},
        {@"settings.pota", @"settings.pota.update", N(@"Download"), N(@"Update")},
        {@"settings.outlines", nil, N(@"Park outlines")},
        {@"settings.outlines", @"settings.outlines.location", @"", nil, &settings::outlinesLocation.spec, true, N(@"POTA location, such as US-IL")},
        {@"settings.outlines", @"settings.outlines.manage", N(@"Manage…")},
        {@"settings.outlines", @"settings.outlines.download", N(@"Download")},
        {@"settings.mapdetail", nil, N(@"Map detail")},
        {@"settings.mapregions", nil, N(@"Offline map regions")},
        {@"settings.mapregions", @"settings.mapregions.manage", N(@"Manage…")},
        {@"settings.mapregions", @"settings.mapdetail.region", N(@"Region"), nil, nullptr, true},
        {@"settings.mapregions", @"settings.mapdetail.level", N(@"Detail"), nil, nullptr, true},
        {@"settings.mapregions", @"settings.mapdetail.check", N(@"Check Size")},
        {@"settings.mapregions", @"settings.mapdetail.download", N(@"Download")},
        {@"settings.mapregions", @"settings.mapdetail.stop", N(@"Stop")},
        // Parks' switch, a row of its own, last: shown before Map detail, but listed after it, so that a search for "Map" still finds
        // Map detail first.
        {@"settings.parks", @"settings.outlines.switch", N(@"Show park outlines on the Map"), nil, &settings::parkOutlinesOn.spec},
    };
    return table;
}
NSString *label(NSString *group, NSString *control) { return settingssearch::label(entries(), group, control); }
NSString *groupTitle(NSString *group) { return settingssearch::title(entries(), group, nil); }  // English: sectionGroup translates

// Each dataset's details, behind the i beside its name: what it does, then where it comes from (credits, licence, how it is fetched). In
// English: no language table has them.
NSString *const kCountryDetails =
    @"Works out a call's DXCC entity, CQ and ITU zones and continent from its prefix, offline, for Enrich and New QSO.\n\n"
    @"Credits: Jim Reisert, AD1C, Big CTY country files (country-files.com).\n"
    @"Licence: MIT (data/cty-copyright.txt).\n"
    @"Update downloads the newest release, updated every few weeks.";
NSString *const kLotwDetails =
    @"Shows which stations upload to LoTW, and when they last did, in New QSO's lookup and in the Spots window.\n\n"
    @"Credits: ARRL's LoTW user activity list (lotw.arrl.org/lotw-user-activity.csv), about 6 MB; not included with ADIF Lint.\n"
    @"Downloaded when you press Update, and again once a week, into the plugin's settings folder on this Mac.";
NSString *const kIotaDetails = @"Draws IOTA's island groups on the Map, with the groups in your log filled in.\n\n"
                               @"Credits: \u00A9 RSGB and IOTA Ltd. IOTA is a registered trade mark of the RSGB.\n"
                               @"Not included with ADIF Lint: downloaded from iota-world.org (about 290 KB) for your own personal, "
                               @"non-commercial use, into the plugin's settings folder on this Mac.";
NSString *const kPotaDetails = @"Puts POTA parks on the Map: the ones you've activated or hunted, and the ones you haven't worked yet.\n\n"
                               @"Credits: Parks on the Air (pota.app), the park list: about 9.5 MB, every park's name and place.\n"
                               @"Downloaded when you press Download, into the plugin's settings folder on this Mac. ADIF Lint isn't affiliated "
                               @"with Parks on the Air, a registered service mark.";
NSString *const kOutlinesDetails =
    @"Draws each park as its outline on the Map, one POTA location at a time (US-IL, DE-HE, VK-NSW).\n\n"
    @"Downloaded when you press Download: OpenStreetMap's areas tagged with the park's reference (through Overpass, \u00A9 OpenStreetMap "
    @"contributors, ODbL); pota-map.info's for Austria, Czechia, Denmark, Germany, Luxembourg and Switzerland (DK5UR's compilation of "
    @"government park data); and USGS's PAD-US for US parks (public domain), matched by name and by POTA's place (drawn dashed, and "
    @"said so). A state can take a minute; Overpass is sometimes too busy, and then OpenStreetMap's are left for another try.";
NSString *const kRegionsDetails = @"Streets, buildings, land use, water and place names on the Map when you zoom in, for the regions you choose.\n\n"
                                  @"Credits: © OpenStreetMap contributors, ODbL (openstreetmap.org/copyright).\n"
                                  @"Source: Protomaps' daily builds (protomaps.com), kept on this Mac; the Map draws only from what is kept here.\n"
                                  @"Check Size reads the build's index for the region and says what it would take: a city is about 10 MB with "
                                  @"streets and buildings, a state hundreds.";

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
    BOOL _countryFailed, _lotwFailed, _iotaFailed, _potaFailed, _outlinesFailed, _detailFailed;  // its last download failed, the reason shown
    NSTextField *_potaStatus;
    NSButton *_potaUpdate;
    BOOL _potaBusy;  // a download started here, until its result comes back
    NSString *_outlinesBusy;                             // the POTA location whose outlines are downloading
    NSComboBox *_outlinesLocation;
    NSButton *_outlinesDownload;
    NSSwitch *_outlinesOn;
    NSStackView *_outlinesCards;  // a card for each location downloaded
    NSTextField *_outlinesNone, *_outlinesStatus, *_outlinesSummary;
    NSStackView *_outlinesParts;  // under its row: the location to download, a card for each location downloaded, all summed up
    NSButton *_outlinesManage, *_detailManage;  // each shows and hides its dataset's parts (Manage...)
    size_t _outlinesHave;         // the locations downloaded, as the cards show them
    NSTextField *_detailWhat;                            // what the detail level chosen holds
    NSArray<NSString *> *_detailWhats;                   // each level's, from Basic
    NSPopUpButton *_detailRegion;
    NSStackView *_detailRegionCards;  // the region cards
    NSSegmentedControl *_detailLevel;
    NSArray<NSNumber *> *_detailZooms;  // each segment's zoom, Basic first
    NSButton *_detailCheck, *_detailDownload, *_detailStop;
    NSTextField *_detailStatus, *_detailNone;
    NSStackView *_detailParts;  // under its row: the region and detail to download, a card for each region downloaded
    ADIFSettingRow *_detailRegionRow, *_detailLevelRow;
    BOOL _detailBusy;           // as its last state said: a check or a download runs (said before mapdetail::check starts its job)
}

#pragma mark - The groups and the rows of the datasets

// The Settings plan's three groups, each a card of rows: Lookups, Parks (with Park outlines' switch), Map detail. Each dataset's row
// is a group of its own too, its pill the group's summary.
- (NSArray<NSView *> *)sections {
    NSStackView *country = [self countrySection], *lotw = [self lotwSection], *iota = [self iotaSection], *pota = [self potaSection],
                *outlines = [self outlinesSection], *regions = [self mapDetailSection];
    // Park outlines shown on the Map or not: a setting, not a download, so a row of its own under the outlines'.
    NSStackView *shown = settingRow(label(@"settings.parks", @"settings.outlines.switch"), nil, nil, @[ _outlinesOn ]);
    NSStackView *lookups = sectionGroup(groupTitle(@"settings.lookups"), @"magnifyingglass", withRules(@[ country, lotw, iota ]),
                                        @"settings.lookups", YES, nil);
    NSStackView *parks = sectionGroup(groupTitle(@"settings.parks"), @"leaf", withRules(@[ pota, outlines, shown ]), @"settings.parks",
                                      YES, nil);
    NSStackView *maps = sectionGroup(groupTitle(@"settings.mapdetail"), @"map", @[ regions ], @"settings.mapdetail", YES, nil);
    for (NSStackView *group in @[ lookups, country, lotw, iota, parks, pota, outlines, maps, regions ]) [self registerGroup:group];
    return @[ lookups, parks, maps ];
}

- (NSStackView *)countrySection {
    _countryUpdate = [NSButton buttonWithTitle:label(@"settings.country", @"settings.country.update") target:self action:@selector(countryUpdate:)];
    _countryUpdate.identifier = @"settings.country.update";
    _countryStatus = wrapping(@"", theme::small(), theme::faint());
    return downloadRow(@"settings.country", T(groupTitle(@"settings.country")), T(@"Callsign prefixes and DXCC entities, from AD1C."),
                       kCountryDetails, @[ _countryUpdate ], _countryStatus, nil);
}

- (NSStackView *)lotwSection {
    _lotwUpdate = [NSButton buttonWithTitle:label(@"settings.lotwusers", @"settings.lotwusers.update") target:self action:@selector(lotwUpdate:)];
    _lotwUpdate.identifier = @"settings.lotwusers.update";
    _lotwStatus = wrapping(@"", theme::small(), theme::faint());
    return downloadRow(@"settings.lotwusers", T(groupTitle(@"settings.lotwusers")), T(@"Shows who uploads to LoTW, and how recently."),
                       kLotwDetails, @[ _lotwUpdate ], _lotwStatus, nil);
}

- (void)lotwUpdate:(id)sender {
    _lotwBusy = YES;
    _lotwFailed = NO;
    _lotwUpdate.enabled = NO;
    _lotwStatus.stringValue = T(@"Downloading ARRL's LoTW user list…");
    _lotwStatus.textColor = theme::faint();  // not a failure's red, as the others
    [self summarize];
    ADIFUpdateLotwUsers(^(BOOL ok, NSString *message) { [self setLotwUsersStatus:message ok:ok]; });
}

- (void)setLotwUsersStatus:(NSString *)text ok:(BOOL)ok {
    _lotwBusy = NO;
    _lotwFailed = !ok;
    _lotwUpdate.enabled = YES;
    _lotwStatus.stringValue = T(text);
    _lotwStatus.textColor = ok ? theme::faint() : theme::error();
    [self summarize];
}

- (NSStackView *)iotaSection {
    _iotaUpdate = [NSButton buttonWithTitle:label(@"settings.iota", @"settings.iota.update") target:self action:@selector(iotaUpdate:)];
    _iotaUpdate.identifier = @"settings.iota.update";
    _iotaStatus = wrapping(@"", theme::small(), theme::faint());
    return downloadRow(@"settings.iota", T(groupTitle(@"settings.iota")), T(@"Island groups for the Map."), kIotaDetails, @[ _iotaUpdate ],
                       _iotaStatus, nil);
}

- (void)iotaUpdate:(id)sender {
    _iotaBusy = YES;
    _iotaFailed = NO;
    _iotaUpdate.enabled = NO;
    _iotaStatus.stringValue = T(@"Downloading IOTA's group list…");
    _iotaStatus.textColor = theme::faint();
    [self summarize];
    ADIFUpdateIotaGroups(^(BOOL ok, NSString *message) {
        [self setIotaStatus:message ok:ok];
        if (ok) [NSNotificationCenter.defaultCenter postNotificationName:ADIFIotaGroupsChangedNotification object:nil];
    });
}

- (void)setIotaStatus:(NSString *)text ok:(BOOL)ok {
    _iotaBusy = NO;
    _iotaFailed = !ok;
    _iotaUpdate.enabled = YES;
    _iotaStatus.stringValue = T(text);
    _iotaStatus.textColor = ok ? theme::faint() : theme::error();
    [self summarize];
}

- (void)countryUpdate:(id)sender {
    _countryBusy = YES;
    _countryFailed = NO;
    _countryUpdate.enabled = NO;
    _countryStatus.stringValue = T(@"Downloading the newest country file…");
    _countryStatus.textColor = theme::faint();
    [self summarize];
    ADIFUpdateCountryData(^(BOOL ok, NSString *message) { [self setCountryStatus:message ok:ok]; });
}

- (void)setCountryStatus:(NSString *)text ok:(BOOL)ok {
    _countryBusy = NO;
    _countryFailed = !ok;
    _countryUpdate.enabled = YES;
    _countryStatus.stringValue = T(text);
    _countryStatus.textColor = ok ? theme::faint() : theme::error();
    [self summarize];
}

- (NSStackView *)potaSection {
    _potaUpdate = [NSButton buttonWithTitle:label(@"settings.pota", @"settings.pota.update") target:self action:@selector(potaUpdate:)];
    _potaUpdate.identifier = @"settings.pota.update";
    _potaStatus = wrapping(@"", theme::small(), theme::faint());
    return downloadRow(@"settings.pota", T(groupTitle(@"settings.pota")), T(@"Park names and locations for logging and the Map."), kPotaDetails,
                       @[ _potaUpdate ], _potaStatus, nil);
}

// Park outlines: its row, its status under it, then its parts: a POTA location and Download, a card for each location downloaded,
// and all of them summed up.
- (NSStackView *)outlinesSection {
    _outlinesLocation = [[NSComboBox alloc] initWithFrame:NSZeroRect];
    _outlinesLocation.completes = YES;
    _outlinesLocation.numberOfVisibleItems = 15;
    _outlinesLocation.placeholderString = settingssearch::hint(entries(), @"settings.outlines", @"settings.outlines.location");
    _outlinesLocation.identifier = @"settings.outlines.location";
    [_outlinesLocation.widthAnchor constraintEqualToConstant:150].active = YES;  // a location's reference is short
    _outlinesLocation.target = self;
    _outlinesLocation.action = @selector(outlinesLocationChosen:);
    _outlinesDownload = [NSButton buttonWithTitle:label(@"settings.outlines", @"settings.outlines.download") target:self
                                           action:@selector(outlinesDownload:)];
    _outlinesDownload.identifier = @"settings.outlines.download";
    ADIFWrapRow *outlinesRow = trailingButtons(@[ _outlinesLocation, _outlinesDownload ]);  // at the trailing edge, as Settings' button rows
    _outlinesStatus = wrapping(@"", theme::small(), theme::faint());
    _outlinesStatus.identifier = @"settings.outlines.status";
    // What is downloaded: a card for each location, and all of them summed up.
    _outlinesCards = [[NSStackView alloc] initWithFrame:NSZeroRect];
    _outlinesCards.orientation = NSUserInterfaceLayoutOrientationVertical;
    _outlinesCards.alignment = NSLayoutAttributeLeading;
    _outlinesCards.spacing = 12;
    _outlinesCards.detachesHiddenViews = YES;
    _outlinesCards.identifier = @"settings.outlines.cards";
    _outlinesNone = wrapping(@"", theme::small(), theme::faint());
    _outlinesNone.identifier = @"settings.outlines.none";
    _outlinesSummary = wrapping(@"", theme::small(), theme::faint());
    _outlinesSummary.identifier = @"settings.outlines.summary";
    _outlinesOn = [self toggleWithAction:@selector(outlinesToggled:)];  // its own row, under the outlines' (sections)
    _outlinesOn.identifier = @"settings.outlines.switch";
    _outlinesOn.state = parkoutlines::shown() ? NSControlStateValueOn : NSControlStateValueOff;
    _outlinesParts = [NSStackView stackViewWithViews:@[ outlinesRow, _outlinesCards, _outlinesSummary ]];
    _outlinesParts.orientation = NSUserInterfaceLayoutOrientationVertical;
    _outlinesParts.alignment = NSLayoutAttributeLeading;
    _outlinesParts.spacing = 10;
    _outlinesParts.detachesHiddenViews = YES;
    _outlinesParts.identifier = @"settings.outlines.parts";
    _outlinesParts.hidden = YES;  // until Manage... shows them
    for (NSView *v in _outlinesParts.arrangedSubviews) [v.widthAnchor constraintEqualToAnchor:_outlinesParts.widthAnchor].active = YES;
    _outlinesManage = [self manageButton:@"settings.outlines.manage"];
    [self fillOutlines];
    return downloadRow(@"settings.outlines", T(groupTitle(@"settings.outlines")), T(@"Boundaries drawn on the Map, by location."), kOutlinesDetails,
                       @[ _outlinesManage ], _outlinesStatus, _outlinesParts);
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
    _outlinesHave = have.size();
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
    std::string location =
        ADIFStd([[_outlinesLocation.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] uppercaseString]);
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
                                       {{"location", location}, {"have", std::to_string(d.outlines)}, {"from", parkoutlines::sources(d)},
                                        {"date", d.date}});
    }
    _outlinesStatus.stringValue = @(text.c_str());
    _outlinesStatus.textColor = theme::faint();
}

- (void)outlinesLocationChosen:(id)sender {
    if (parkoutlines::busy()) return;
    _outlinesFailed = NO;  // the reason shown goes: what the location chosen has instead
    [self showOutlinesLocation];
    [self summarize];
}

- (void)outlinesDownload:(id)sender {
    std::string location =
        ADIFStd([[_outlinesLocation.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] uppercaseString]);
    settings::outlinesLocation.set(location);
    _outlinesLocation.stringValue = @(location.c_str());  // as POTA writes it
    _outlinesDownload.enabled = NO, _outlinesLocation.enabled = NO;
    _outlinesBusy = location.empty() ? nil : @(location.c_str());
    _outlinesFailed = NO;
    __weak ADIFReferenceDataPage *weakSelf = self;
    __block BOOL answered = NO;  // a download refused at once (offline, no such location) answers before download() returns
    parkoutlines::download(
        location,
        ^(NSString *what) {
            ADIFReferenceDataPage *me = weakSelf;
            if (!me) return;
            me->_outlinesStatus.stringValue = what;
            me->_outlinesStatus.textColor = theme::faint();
        },
        ^(BOOL ok, NSString *message) {
            answered = YES;
            ADIFReferenceDataPage *me = weakSelf;
            if (!me) return;
            me->_outlinesBusy = nil;
            me->_outlinesFailed = !ok;
            [me fillOutlines];
            me->_outlinesStatus.stringValue = message;
            me->_outlinesStatus.textColor = ok ? theme::faint() : theme::error();
            [me summarize];
        });
    // The card of this location now says Downloading (its Download is off until the result); a refusal's reason is left as it is.
    if (!answered) [self fillOutlines];
    [self summarize];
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
        ADIFSettingsCard *card = areaCard(location, busy ? T(@"Downloading") : T(@"Installed"), !busy, @(summary.c_str()), details, footnote,
                                          nil, remove);
        card.identifier = @"settings.outlines.card";
        card.alphaValue = shown ? 1 : 0.4;
        [_outlinesCards addArrangedSubview:card];
        [card.widthAnchor constraintEqualToAnchor:_outlinesCards.widthAnchor].active = YES;
    }
}

- (void)outlinesRemove:(ADIFAreaButton *)sender {
    parkoutlines::remove(ADIFStd(sender.area));
    _outlinesFailed = NO;
    [self fillOutlines];
    [self summarize];
}

- (void)outlinesToggled:(id)sender {
    parkoutlines::setShown(_outlinesOn.state == NSControlStateValueOn);
    [self fillOutlines];
    [self summarize];
}

- (void)potaUpdate:(id)sender {
    _potaBusy = YES;
    _potaFailed = NO;
    _potaUpdate.enabled = NO;
    _potaStatus.stringValue = T(@"Downloading POTA's park list…");
    _potaStatus.textColor = theme::faint();
    [self summarize];
    ADIFUpdatePotaParks(^(BOOL ok, NSString *message) {
        [self setPotaStatus:message ok:ok];
        if (ok) [NSNotificationCenter.defaultCenter postNotificationName:ADIFPotaParksChangedNotification object:nil];
    });
}

- (void)setPotaStatus:(NSString *)text ok:(BOOL)ok {
    _potaBusy = NO;
    _potaFailed = !ok;
    [self fillOutlines];  // the list's locations (it may have just been downloaded)
    _potaUpdate.enabled = YES;
    _potaStatus.stringValue = T(text);
    _potaStatus.textColor = ok ? theme::faint() : theme::error();
    [self summarize];
}

// Map Detail's regions: its row (Stop in it while a check or a download runs), its status under it, then its parts: what the detail
// chosen holds, the region and the detail, Check Size and Download, and a card for each region downloaded.
- (NSStackView *)mapDetailSection {
    _detailWhat = wrapping(@"Streets, buildings, land use, water and place names on the Map when you zoom in, for the regions you choose.",
                           theme::small(), theme::faint());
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
    _detailCheck = [NSButton buttonWithTitle:label(@"settings.mapregions", @"settings.mapdetail.check") target:self action:@selector(detailCheck:)];
    _detailDownload = [NSButton buttonWithTitle:label(@"settings.mapregions", @"settings.mapdetail.download") target:self
                                         action:@selector(detailDownload:)];
    _detailStop = [NSButton buttonWithTitle:label(@"settings.mapregions", @"settings.mapdetail.stop") target:self action:@selector(detailStop:)];
    _detailCheck.identifier = @"settings.mapdetail.check";
    _detailDownload.identifier = @"settings.mapdetail.download";
    _detailStop.identifier = @"settings.mapdetail.stop";
    _detailDownload.enabled = _detailStop.enabled = NO;
    _detailStop.hidden = YES;  // the row's action while a check or a download runs (showRegions)
    ADIFWrapRow *buttons = trailingButtons(@[ _detailCheck, _detailDownload ]);  // Settings' button rows trail
    _detailStatus = wrapping(@"", theme::small(), theme::faint());
    _detailStatus.identifier = @"settings.mapdetail.status";
    // What is downloaded: a card for each region (setMapDetailChoices:), or a line saying there is none.
    _detailNone = wrapping(@"", theme::small(), theme::faint());
    _detailNone.identifier = @"settings.mapdetail.none";
    _detailRegionCards = [NSStackView stackViewWithViews:@[ _detailNone ]];
    _detailRegionCards.orientation = NSUserInterfaceLayoutOrientationVertical;
    _detailRegionCards.alignment = NSLayoutAttributeLeading;
    _detailRegionCards.spacing = 12;
    _detailRegionCards.detachesHiddenViews = YES;
    _detailRegionCards.identifier = @"settings.mapdetail.regions";
    // The region and the detail, each a setting's row (dimmed, saying why, while a check or a download runs: setMapDetailState:).
    _detailRegionRow = settingRow(label(@"settings.mapregions", @"settings.mapdetail.region"), nil, nil, @[ steady(_detailRegion) ]);
    _detailLevelRow = settingRow(label(@"settings.mapregions", @"settings.mapdetail.level"), nil, nil, @[ steady(_detailLevel) ]);
    _detailParts = [NSStackView stackViewWithViews:@[ _detailWhat, withNoteBelow(_detailRegionRow), withNoteBelow(_detailLevelRow), buttons,
                                                      _detailRegionCards ]];
    _detailParts.orientation = NSUserInterfaceLayoutOrientationVertical;
    _detailParts.alignment = NSLayoutAttributeLeading;
    _detailParts.spacing = 10;
    _detailParts.detachesHiddenViews = YES;
    _detailParts.identifier = @"settings.mapdetail.parts";
    _detailParts.hidden = YES;  // until Manage... shows them
    _detailManage = [self manageButton:@"settings.mapregions.manage"];
    for (NSView *v in _detailParts.arrangedSubviews) {
        [v.widthAnchor constraintEqualToAnchor:_detailParts.widthAnchor].active = YES;
        [v setContentCompressionResistancePriority:200 forOrientation:NSLayoutConstraintOrientationHorizontal];
    }
    return downloadRow(@"settings.mapregions", T(groupTitle(@"settings.mapregions")),
                       T(@"Streets and place names when zoomed in, without a connection."), kRegionsDetails,
                       @[ _detailManage, _detailStop ], _detailStatus, _detailParts);
}

#pragma mark - Manage...: the parts of a dataset, under its row

// A dataset in parts (park outlines by location, Map Detail's regions) is managed in place: Manage... shows its parts under its row
// (the location or region to choose and a card for each part) and hides them again; the button stays pressed while they show. In
// place rather than in a sheet: choosing a part, checking it and downloading it, then watching it come, is input given again and again
// with its results watched (HIG, Sheets: "Use a panel instead of a sheet if people need to repeatedly provide input and observe
// results"), and a download that takes minutes would hold a sheet over the whole window; Settings' account cards open in place too.
- (NSButton *)manageButton:(NSString *)ident {
    NSButton *manage = [NSButton buttonWithTitle:T(@"Manage…") target:self action:@selector(manage:)];
    [manage setButtonType:NSButtonTypePushOnPushOff];  // pressed while its parts show
    manage.identifier = ident;
    manage.accessibilityExpanded = NO;
    return manage;
}

- (void)manage:(NSButton *)sender {
    [self showParts:sender == _outlinesManage ? _outlinesParts : _detailParts open:sender.state == NSControlStateValueOn];
}

// A dataset's parts shown or hidden, its Manage... pressed as they are; shown, brought into view.
- (void)showParts:(NSStackView *)parts open:(BOOL)open {
    NSButton *manage = parts == _outlinesParts ? _outlinesManage : _detailManage;
    manage.state = open ? NSControlStateValueOn : NSControlStateValueOff;
    manage.accessibilityExpanded = open;
    if (parts.hidden == !open) return;
    parts.hidden = !open;
    if (!open) return;
    [self.view layoutSubtreeIfNeeded];
    [parts scrollRectToVisible:parts.bounds];
}

// Found by search or a deep link: a control among a dataset's parts, or the dataset's row (or the Map detail group, which holds only
// the regions), shows the parts.
- (void)revealMatch:(NSView *)match {
    if (!match) return;
    NSView *outlines = [self groupNamed:@"settings.outlines"], *regions = [self groupNamed:@"settings.mapregions"];
    if (match == outlines || [match isDescendantOf:_outlinesParts]) [self showParts:_outlinesParts open:YES];
    if (match == regions || match == [self groupNamed:@"settings.mapdetail"] || [match isDescendantOf:_detailParts])
        [self showParts:_detailParts open:YES];
}

#pragma mark - The regions of Map detail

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
    // Basic (the least detail) to Detailed, whatever order the levels come in. Each level: its zoom, its tooltip, its name on its
    // segment, and what it holds (shown when it is chosen).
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
    _detailLevel.selectedSegment = at >= 0 ? at : (NSInteger)zooms.count - 1;  // none chosen yet: the most detail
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
    if (_detailBusy && !busy) ui::announce(T(message));  // a check's or a download's outcome: said, the keyboard away from its line
    _detailStatus.stringValue = T(message);
    _detailStatus.textColor = ok ? theme::faint() : theme::error();
    _detailDownload.enabled = checked && !busy;
    _detailStop.enabled = busy;
    _detailCheck.enabled = !busy;
    NSString *why = [message isEqualToString:@"Checking…"] ? T(@"Checking…") : T(@"Downloading");  // what runs
    [_detailRegionRow setAvailable:!busy reason:why];
    [_detailLevelRow setAvailable:!busy reason:why];
    _detailFailed = !ok;
    _detailBusy = busy;
    [self showRegions];
}

- (void)detailChoiceChanged:(id)sender {
    if (sender == _detailLevel) [self showDetailWhat];
    _detailDownload.enabled = NO;  // check again for the new choice
    _detailStatus.stringValue = @"";
    _detailFailed = NO;
    [self showRegions];
}

- (void)detailCheck:(id)sender {
    NSString *choice = _detailRegion.selectedItem.representedObject;
    NSNumber *zoom = [self selectedDetailZoom];
    if (choice && zoom) {
        [self setMapDetailState:@"Checking…" ok:YES checked:NO busy:YES];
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

#pragma mark - The state of each row

// A dataset's row as things are now (the Settings plan's section 5): its pill says Downloading, in the busy colour, while its download
// runs; Failed, in red, when its last download failed (the reason under the row, in red too); else Installed (in green: for a dataset
// in parts, how many) or Not installed. A dataset of one file has one action: Download when it is absent, Update when it is here, and
// none while it downloads, since its download can't be stopped (its service keeps nothing to cancel). One in parts is managed in place:
// its action is Manage... (park outlines' even while one downloads: it can't be stopped either).
- (void)showRow:(NSString *)ident have:(BOOL)have busy:(BOOL)busy failed:(BOOL)failed parts:(NSString *)parts action:(NSButton *)action {
    [self say:busy ? T(@"Downloading") : failed ? T(@"Failed") : have ? (parts ?: T(@"Installed")) : T(@"Not installed") ofGroup:ident];
    [self markGroup:ident positive:have && !busy && !failed];
    [self markGroup:ident busy:busy];
    [self markGroup:ident failed:failed && !busy];
    if (!action) return;
    action.title = T(have ? @"Update" : @"Download");  // Update once the data is here
    action.hidden = busy;
}

// Map Detail's regions' row: the regions downloaded; its one action Manage..., or Stop while a check or a download runs (Map Detail's
// can be stopped: mapdetail::stop).
- (void)showRegions {
    NSInteger regions = (NSInteger)_detailRegionCards.arrangedSubviews.count - 1;  // less the line that says none
    BOOL busy = _detailBusy || mapdetail::busy();
    [self showRow:@"settings.mapregions" have:regions > 0 busy:busy failed:_detailFailed parts:TP(@"{n} region", @"{n} regions", regions) action:nil];
    _detailStop.hidden = !busy;
    _detailManage.hidden = busy;
}

// What its rows say (Settings' summarize).
- (void)summarizeGroups {
    [self showRow:@"settings.lotwusers" have:ADIFLotwUsersOn() busy:_lotwBusy failed:_lotwFailed parts:nil action:_lotwUpdate];
    [self showRow:@"settings.country" have:!ADIFCountries().empty() busy:_countryBusy failed:_countryFailed parts:nil action:_countryUpdate];
    [self showRow:@"settings.iota" have:!ADIFIotaGroups().empty() busy:_iotaBusy failed:_iotaFailed parts:nil action:_iotaUpdate];
    [self showRow:@"settings.pota" have:ADIFPotaParks().size() > 0 busy:_potaBusy failed:_potaFailed parts:nil action:_potaUpdate];
    // Park outlines: the locations downloaded; Downloading while one downloads, which can't be stopped (parkoutlines::download keeps
    // none of its requests to cancel).
    [self showRow:@"settings.outlines" have:_outlinesHave > 0 busy:parkoutlines::busy() failed:_outlinesFailed
            parts:TP(@"{n} location", @"{n} locations", (long long)_outlinesHave) action:nil];
    [self showRegions];
}

+ (settingssearch::Entries)searchEntries {
    return entries();
}

@end
