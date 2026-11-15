// Settings' Station page: Your Station, and the profile in use.
#import "Settings/SettingsInternal.h"

#import "Theme.h"
#import "UI/WrapRow.h"
#import "L10n.h"

#import "Station.h"

#include "adif_profiles.h"

#import "ToolWindow.h"

using namespace settingsinternal;

@implementation ADIFSettingsPanel (StationPage)

- (NSStackView *)stationSection {
    _stationCall = [NSTextField textFieldWithString:@""];
    _stationCall.placeholderString = T(@"e.g. KW9D");
    _stationGrid = [NSTextField textFieldWithString:@""];
    _stationGrid.placeholderString = T(@"e.g. EN52");
    _stationCall.identifier = @"settings.station.call";
    _stationGrid.identifier = @"settings.station.grid";
    _logsFolder = [NSTextField labelWithString:@""];
    _logsFolder.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [_logsFolder setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSButton *choose = [NSButton buttonWithTitle:T(@"Choose...") target:self action:@selector(chooseFolder:)];
    NSStackView *folder = [NSStackView stackViewWithViews:@[ _logsFolder, choose ]];
    folder.spacing = 8;
    NSButton *save = [NSButton buttonWithTitle:T(@"Save") target:self action:@selector(saveStation:)];
    ADIFWrapRow *buttons = [ADIFWrapRow rowWithViews:@[ save ]];
    // The profile in use, as the Map's workflows are chosen: a segment each (a popup when there are many).
    _stationProfileRow = [NSStackView stackViewWithViews:@[]];
    _stationProfileRow.identifier = @"settings.station.profilerow";
    if (!_stationProfileObserver) {
        __weak ADIFSettingsPanel *weakSelf = self;
        _stationProfileObserver = [NSNotificationCenter.defaultCenter addObserverForName:ADIFStationProfileChangedNotification object:nil
                                                                                   queue:NSOperationQueue.mainQueue
                                                                              usingBlock:^(NSNotification *) {
                                                                                  [weakSelf fillStationProfiles];
                                                                                  [weakSelf rebuildProfiles];
                                                                              }];
    }
    [self fillStationProfiles];
    _stationStatus = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _stationStatus.identifier = @"settings.station.status";
    NSTextField *help = wrapping(@"Used when a log doesn't say: New QSO fills STATION_CALLSIGN and MY_GRIDSQUARE from them "
                                 @"in a new log, and the exports use the callsign. Worked Before searches the logs folder.",
                                 NSFont.smallSystemFontSize, theme::faint());
    return sectionStack(N(@"Your Station"), @"person.crop.circle", @[ help, field(T(@"Callsign:"), _stationCall), field(T(@"Grid:"), _stationGrid), field(T(@"Logs folder:"), folder),
                                               field(T(@"Profile in use:"), _stationProfileRow), buttons, _stationStatus ],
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
    if (self.onStationProfiles) self.onStationProfiles();
    else [self showProfile:nil facts:NO];
}

- (void)chooseFolder:(id)sender {
    if (self.onChooseLogsFolder) self.onChooseLogsFolder();
}

- (void)saveStation:(id)sender {
    if (self.onStationSave) self.onStationSave(_stationCall.stringValue, _stationGrid.stringValue);
}

- (void)setStationCall:(NSString *)call grid:(NSString *)grid logsFolder:(NSString *)folder {
    _stationCall.stringValue = call ?: @"";
    _stationGrid.stringValue = grid ?: @"";
    _logsFolder.stringValue = folder.length ? folder.stringByAbbreviatingWithTildeInPath : T(@"(none)");
    [self summarize];
    [self fillSpotsPills];  // the spot sources log in with, or ask around, your callsign and grid
}

- (void)setStationStatus:(NSString *)text ok:(BOOL)ok {
    _stationStatus.stringValue = T(text);
    _stationStatus.textColor = ok ? theme::faint() : theme::error();
}

@end
