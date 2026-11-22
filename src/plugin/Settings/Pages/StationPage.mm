// Settings' Station page: the first run's welcome, Your Station, and the profile in use.
#import "Settings/Pages/StationPage.h"
#import "Settings/Pages/ProfilesPage.h"
#import "Settings/Pages/SpotSourcesPage.h"
#import "Settings/SettingsInternal.h"
#import "Settings/SettingsWindowInternal.h"

#import "UI/Theme.h"
#import "UI/WrapRow.h"
#import "Foundation/L10n.h"

#import "Services/Station.h"

#include "Foundation/PluginHost.h"
#include "adif_lint.h"
#include "adif_profiles.h"

#include <cctype>
#include <cstdlib>
#include <string>
#include <string_view>

#import "Foundation/Strings.h"
#import "Foundation/Observe.h"
#import "Foundation/SettingChanged.h"

using namespace settingsinternal;

namespace {

// What the page shows, in its order: each group's heading, then what is in it (Search.h, searchEntries); the page labels its rows
// from it, so each label is written once.
const settingssearch::Entries &entries() {
    static const settingssearch::Entries table = {
        {@"settings.station", nil, N(@"Your Station")},
        {@"settings.station", @"settings.station.call", N(@"Callsign:"), nil, &settings::stationCall.spec, true, N(@"e.g. KW9D"),
         ^NSString * { return @(settings::stationCall.get().c_str()); }},
        {@"settings.station", @"settings.station.grid", N(@"Grid:"), nil, &settings::stationGrid.spec, true, N(@"e.g. EN52"),
         ^NSString * { return @(settings::stationGrid.get().c_str()); }},
        {@"settings.station", @"settings.station.folder", N(@"Logs folder:"), nil, &settings::logsFolder.spec, true, nil,
         ^NSString * {
             NSString *folder = @(settings::logsFolder.get().c_str());
             return folder.length ? folder.stringByAbbreviatingWithTildeInPath : T(@"(none)");
         }},
        {@"settings.station", @"settings.station.folder.choose", N(@"Choose...")},
        {@"settings.station", @"settings.station.profile", N(@"Profile in use:"), nil, &settings::qsoProfile.spec},
        {@"settings.station", @"settings.station.save", N(@"Save")},
    };
    return table;
}
NSString *label(NSString *group, NSString *control) { return settingssearch::label(entries(), group, control); }
NSString *groupTitle(NSString *group) { return settingssearch::title(entries(), group, nil); }  // English: sectionGroup translates

}  // namespace

static std::string upperAscii(std::string s) {
    for (char &c : s) c = (char)std::toupper((unsigned char)c);
    return s;
}

static std::string trimmed(std::string_view s) {
    size_t b = s.find_first_not_of(" \t\r\n"), e = s.find_last_not_of(" \t\r\n");
    return b == std::string_view::npos ? std::string() : std::string(s.substr(b, e - b + 1));
}

@implementation ADIFStationPage {
    NSTextField *_welcome, *_stationCall, *_stationGrid, *_logsFolder, *_stationStatus;
    NSStackView *_stationProfileRow;  // Your Station: the profile in use
    id _stationProfileObserver;
}

- (NSArray<NSView *> *)sections {
    _welcome = wrapping(@"Welcome to ADIF Lint. Enter your callsign and grid in Your Station: New QSO and the exports use them for "
                        @"a log that doesn't have them yet. Accounts for QRZ.com, LoTW, eQSL and Club Log are further "
                        @"down, when you want them.",
                        NSFont.systemFontSize, NSColor.labelColor);
    _welcome.hidden = YES;
    _welcome.identifier = @"settings.welcome";
    NSStackView *stationGroup = [self stationSection];
    [self registerGroup:stationGroup];
    return @[ _welcome, stationGroup ];
}

- (NSStackView *)stationSection {
    _stationCall = [NSTextField textFieldWithString:@""];
    _stationCall.placeholderString = settingssearch::hint(entries(), @"settings.station", @"settings.station.call");
    _stationGrid = [NSTextField textFieldWithString:@""];
    _stationGrid.placeholderString = settingssearch::hint(entries(), @"settings.station", @"settings.station.grid");
    _stationCall.identifier = @"settings.station.call";
    _stationGrid.identifier = @"settings.station.grid";
    _logsFolder = [NSTextField labelWithString:@""];
    _logsFolder.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [_logsFolder setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    _logsFolder.identifier = @"settings.station.folder";
    NSButton *choose = [NSButton buttonWithTitle:label(@"settings.station", @"settings.station.folder.choose") target:self action:@selector(chooseFolder:)];
    choose.identifier = @"settings.station.folder.choose";
    NSStackView *folder = [NSStackView stackViewWithViews:@[ _logsFolder, choose ]];
    folder.spacing = 8;
    NSButton *save = [NSButton buttonWithTitle:label(@"settings.station", @"settings.station.save") target:self action:@selector(saveStation:)];
    save.identifier = @"settings.station.save";
    ADIFWrapRow *buttons = [ADIFWrapRow rowWithViews:@[ save ]];
    // The profile in use, as the Map's workflows are chosen: a segment each (a popup when there are many).
    _stationProfileRow = [NSStackView stackViewWithViews:@[]];
    _stationProfileRow.identifier = @"settings.station.profilerow";
    if (!_stationProfileObserver) {
        __weak ADIFStationPage *weakSelf = self;
        _stationProfileObserver = settings::observeOnMain({&settings::qsoProfile.spec, &settings::profileDefault.spec}, self, ^(NSNotification *) {
            [weakSelf fillStationProfiles];
            [weakSelf.settings.profiles rebuildProfiles];
        });
    }
    [self fillStationProfiles];
    _stationStatus = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _stationStatus.identifier = @"settings.station.status";
    NSTextField *help = wrapping(@"Used when a log doesn't say: New QSO fills STATION_CALLSIGN and MY_GRIDSQUARE from them "
                                 @"in a new log, and the exports use the callsign. Worked Before searches the logs folder.",
                                 NSFont.smallSystemFontSize, theme::faint());
    auto row = [&](NSString *control, NSView *view) { return field(label(@"settings.station", control), view); };
    return sectionStack(groupTitle(@"settings.station"), @"person.crop.circle",
                        @[ help, row(@"settings.station.call", _stationCall), row(@"settings.station.grid", _stationGrid), row(@"settings.station.folder", folder),
                           row(@"settings.station.profile", _stationProfileRow), buttons, _stationStatus ],
                        @"settings.station");
}

// The profile in use: "Log's Own" (the log's own station fields), then each profile; a segment each, as the Map's
// workflows, or a popup when there are more than five. Choosing one makes it active (station::chooseProfile).
- (void)fillStationProfiles {
    if (!_stationProfileRow) return;
    for (NSView *v in [_stationProfileRow.arrangedSubviews copy]) [v removeFromSuperview];
    std::vector<adif::StationProfile> list = station::profiles();
    NSMutableArray<NSString *> *names = [NSMutableArray arrayWithObject:T(@"Log's Own")];
    for (const adif::StationProfile &p : list) [names addObject:ADIFString(p.name)];
    NSInteger chosen = station::chosenProfile();
    std::string fallback = station::defaultProfile();
    NSString *tip = T(@"The station fields New QSO writes: the log's own (its last QSO's), or a profile's. The default profile (Profiles) is the "
                      @"one in use when Nextpad++ starts.");
    if (list.size() <= 5) {
        NSSegmentedControl *seg = [NSSegmentedControl segmentedControlWithLabels:names trackingMode:NSSegmentSwitchTrackingSelectOne target:self
                                                                          action:@selector(stationProfileChosen:)];
        seg.selectedSegment = chosen;
        seg.identifier = @"settings.station.profile";
        seg.toolTip = tip;
        for (NSInteger i = 1; i < seg.segmentCount; ++i)
            if (ADIFStd(names[(NSUInteger)i]) == fallback) [seg setToolTip:T(@"The default profile") forSegment:i];
        [_stationProfileRow addArrangedSubview:seg];
    } else {
        NSPopUpButton *popup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
        [popup addItemsWithTitles:names];
        [popup selectItemAtIndex:chosen];
        popup.target = self;
        popup.action = @selector(stationProfileChosen:);
        popup.identifier = @"settings.station.profile";
        popup.toolTip = tip;
        [_stationProfileRow addArrangedSubview:popup];
    }
}

- (void)stationProfileChosen:(NSControl *)sender {
    NSInteger index = [sender isKindOfClass:NSSegmentedControl.class] ? ((NSSegmentedControl *)sender).selectedSegment
                                                                       : ((NSPopUpButton *)sender).indexOfSelectedItem;
    station::chooseProfile(index);
    std::vector<adif::StationProfile> list = station::profiles();
    _stationStatus.stringValue = index >= 1 && (size_t)index <= list.size()
                                     ? TF(@"{name} is active: New QSO writes its station fields.", @{@"name" : ADIFString(list[(size_t)index - 1].name)})
                                     : T(@"New QSO writes the log's own station fields.");
}

// Station Profiles (Your Station can be a panel of its own): the host shows Settings at its Profiles.
- (void)stationProfiles:(id)sender {
    station::cmdStationProfiles();
}

- (void)chooseFolder:(id)sender {
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.canChooseDirectories = YES;
    panel.canChooseFiles = NO;
    panel.message = T(@"Choose the folder of logs that Worked Before searches");
    std::string dir;
    if (const char *test = getenv("ADIFLINT_TEST_FOLDER")) dir = test;
    else if ([panel runModal] == NSModalResponseOK) dir = panel.URL.path.UTF8String ?: "";
    if (dir.empty()) return;
    settings::logsFolder.set(dir);
    [self setStationCall:ADIFString(settings::stationCall.get()) grid:ADIFString(settings::stationGrid.get())
              logsFolder:ADIFString(dir)];
}

- (void)saveStation:(id)sender {
    NSString *callText = _stationCall.stringValue, *gridText = _stationGrid.stringValue;
    std::string call = upperAscii(trimmed(callText.UTF8String ?: "")), grid = trimmed(gridText.UTF8String ?: "");
    if (!grid.empty() && !adif::isAdifGridSquare(grid)) {
        [self setStationStatus:@"The grid is a 4, 6 or 8 character Maidenhead locator, such as EN52 or EN52wa." ok:NO];
        return;
    }
    if (grid.size() >= 2) grid = upperAscii(grid.substr(0, 4)) + grid.substr(4);
    settings::stationCall.set(call);
    settings::stationGrid.set(grid);
    [self setStationCall:ADIFString(call) grid:ADIFString(grid) logsFolder:ADIFString(settings::logsFolder.get())];
    [self setStationStatus:@"Saved." ok:YES];
}

- (void)setStationCall:(NSString *)call grid:(NSString *)grid logsFolder:(NSString *)folder {
    _stationCall.stringValue = call ?: @"";
    _stationGrid.stringValue = grid ?: @"";
    _logsFolder.stringValue = folder.length ? folder.stringByAbbreviatingWithTildeInPath : T(@"(none)");
    [self summarize];
    [self.settings.spotSources fillSpotsPills];  // the spot sources log in with, or ask around, your callsign and grid
}

- (void)setStationStatus:(NSString *)text ok:(BOOL)ok {
    _stationStatus.stringValue = T(text);
    _stationStatus.textColor = ok ? theme::faint() : theme::error();
}

// What its group's heading says (Settings' summarize), and the sidebar under Station's name.
- (void)summarizeGroups {
    auto say = ^(NSString *ident, NSString *text) { [self say:text ofGroup:ident]; };
    NSString *stationText = [ADIFStationPage summaryOfCall:_stationCall.stringValue grid:_stationGrid.stringValue];
    say(@"settings.station", stationText);
    [self markGroup:@"settings.station" positive:_stationCall.stringValue.length || _stationGrid.stringValue.length];
    [self.settings setSubtitle:stationText ofPage:@"station"];
}

+ (NSString *)summaryOfCall:(NSString *)call grid:(NSString *)grid {
    NSMutableArray *station = [NSMutableArray array];
    for (NSString *f in @[ call ?: @"", grid ?: @"" ])
        if (f.length) [station addObject:f.uppercaseString];
    return station.count ? [station componentsJoinedByString:@" \u00B7 "] : T(@"not set");
}

+ (settingssearch::Entries)searchEntries {
    return entries();
}

@end
