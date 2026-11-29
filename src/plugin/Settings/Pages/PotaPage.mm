// Settings' POTA page: POTA parks and their outlines.
#import "Settings/Pages/PotaPage.h"
#import "Settings/SettingsInternal.h"

#import "UI/Theme.h"
#import "UI/WrapRow.h"
#import "Foundation/L10n.h"

#import "Services/ParkOutlines.h"
#import "Services/PotaParks.h"

#include "Foundation/PluginHost.h"
#include "adif_geo.h"

#import "Foundation/Strings.h"

using namespace settingsinternal;

namespace {

// What the page shows, in its order: each group's heading, then what is in it (Search.h, searchEntries); the page labels its rows
// from it, so each label is written once.
const settingssearch::Entries &entries() {
    static const settingssearch::Entries table = {
        {@"settings.pota", nil, N(@"POTA Parks")},
        {@"settings.pota", @"settings.pota.update", N(@"Download"), N(@"Update")},
        {@"settings.outlines", nil, N(@"Park Outlines")},
        {@"settings.outlines", @"settings.outlines.location", @"", nil, &settings::outlinesLocation.spec, true, N(@"POTA location, such as US-IL")},
        {@"settings.outlines", @"settings.outlines.download", N(@"Download")},
    };
    return table;
}
NSString *label(NSString *group, NSString *control) { return settingssearch::label(entries(), group, control); }
NSString *groupTitle(NSString *group) { return settingssearch::title(entries(), group, nil); }  // English: sectionGroup translates

}  // namespace

@implementation ADIFPotaPage {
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
}

- (NSArray<NSView *> *)sections {
    NSStackView *parks = [self potaSection];
    for (NSStackView *group in @[ parks, _outlinesGroup ]) [self registerGroup:group];
    return @[ parks, _outlinesGroup ];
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
    __weak ADIFPotaPage *weakSelf = self;
    parkoutlines::download(
        location,
        ^(NSString *what) {
            ADIFPotaPage *me = weakSelf;
            if (!me) return;
            me->_outlinesStatus.stringValue = what;
            me->_outlinesStatus.textColor = theme::faint();
        },
        ^(BOOL ok, NSString *message) {
            ADIFPotaPage *me = weakSelf;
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

// What its groups' headings say (Settings' summarize).
- (void)summarizeGroups {
    auto say = ^(NSString *ident, NSString *text) { [self say:text ofGroup:ident]; };
    // Each reference set's heading: Downloading while its download runs (in the busy colour), else Installed once it is here.
    auto reference = ^(NSString *ident, BOOL busy, BOOL have) {
        say(ident, busy ? T(@"Downloading") : have ? T(@"Installed") : T(@"Not installed"));
        [self markGroup:ident positive:have && !busy];
        [self markGroup:ident busy:busy];
    };
    BOOL outlinesShown = parkoutlines::shown();
    say(@"settings.outlines", outlinesShown ? T(@"On") : T(@"Off"));
    [self markGroup:@"settings.outlines" positive:outlinesShown && !parkoutlines::all().empty()];
    BOOL potaDownloaded = ADIFPotaParks().size() > 0;
    reference(@"settings.pota", _potaBusy, potaDownloaded);
    _potaUpdate.title = T(potaDownloaded ? @"Update" : @"Download");
}

+ (settingssearch::Entries)searchEntries {
    return entries();
}

@end
