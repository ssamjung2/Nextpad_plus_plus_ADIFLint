// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' Station & Profiles page: see StationPage.h. Its parts: its search table; the first run's welcome; Your Station and the
// profile in use; the station profiles, a card each (Settings/Cards/ProfileCard.mm), with their actions; the headings and search.
#import "Settings/Pages/StationPage.h"
#import "Settings/Pages/SpotSourcesPage.h"
#import "Settings/StatusSnapshot.h"
#import "Settings/SettingsInternal.h"
#import "Settings/SettingsWindowInternal.h"

#import "UI/Presenting.h"
#import "UI/Theme.h"
#import "UI/WrapRow.h"
#import "Foundation/L10n.h"

#import "Services/Lookup.h"
#import "Services/Station.h"
#import "Services/TqslCertificates.h"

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
#import "Foundation/Signposts.h"

using namespace settingsinternal;

namespace {

// What the page shows, in its order: each group's heading, then what is in it (Search.h, searchEntries); the page labels its rows
// from it, so each label is written once.
const settingssearch::Entries &entries() {
    static const settingssearch::Entries table = {
        {@"settings.station", nil, N(@"Your Station")},
        {@"settings.station", @"settings.station.call", N(@"Callsign"), nil, &settings::stationCall.spec, true, N(@"e.g. KW9D"),
         ^NSString * { return @(settings::stationCall.get().c_str()); }},
        {@"settings.station", @"settings.station.grid", N(@"Grid"), nil, &settings::stationGrid.spec, true, N(@"e.g. EN52"),
         ^NSString * { return @(settings::stationGrid.get().c_str()); }},
        {@"settings.station", @"settings.station.folder", N(@"Logs folder"), nil, &settings::logsFolder.spec, true, nil,
         ^NSString * {
             NSString *folder = @(settings::logsFolder.get().c_str());
             return folder.length ? folder.stringByAbbreviatingWithTildeInPath : T(@"(none)");
         }},
        {@"settings.station", @"settings.station.folder.choose", N(@"Choose…")},
        {@"settings.station", @"settings.station.profile", N(@"Profile in use"), nil, &settings::qsoProfile.spec},
        {@"settings.profiles", nil, N(@"Station Profiles")},
        {@"settings.profiles", @"settings.profiles.add", N(@"Add…")},
    };
    return table;
}
NSString *label(NSString *group, NSString *control) { return settingssearch::label(entries(), group, control); }
NSString *groupTitle(NSString *group) { return settingssearch::title(entries(), group, nil); }  // English: sectionGroup translates

// What the profile in use chooses: its row's note, and its control's tooltip.
NSString *const kProfileInUseTip = N(@"The station fields New QSO writes: the log's own (its last QSO's), or a profile's. The default profile "
                                     @"(Station Profiles, below) is the one in use when Nextpad++ starts.");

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
    // Profiles: a card for each station profile.
    NSStackView *_profileList;
    NSMutableArray<ADIFProfileCard *> *_profileCards;
    NSTextField *_profilesEmpty, *_profilesStatus;
    id _accountsObserver;
    id _closingObserver;  // a window closing while Your Station's callsign or grid is being typed: kept
}

- (NSArray<NSView *> *)sections {
    _welcome = wrapping(@"Welcome to ADIF Lint. Enter your callsign and grid in Your Station: New QSO and the exports use them for "
                        @"a log that doesn't have them yet. Accounts for QRZ.com, LoTW, eQSL and Club Log are further "
                        @"down, when you want them.",
                        theme::body(), NSColor.labelColor);
    _welcome.hidden = YES;
    _welcome.identifier = @"settings.welcome";
    NSStackView *stationGroup = [self stationSection];
    [self registerGroup:stationGroup];
    _profileCards = [NSMutableArray array];
    NSStackView *profilesGroup = [self profilesSection];
    [self registerGroup:profilesGroup];
    // The profiles' logbook accounts follow the accounts, wherever they change.
    __weak ADIFStationPage *weakPanel = self;
    _accountsObserver = ui::observe(ADIFAccountsChangedNotification, nil, self, ^(NSNotification *) {
        ADIFStationPage *panel = weakPanel;
        if (!panel) return;
        for (ADIFProfileCard *card in panel->_profileCards) [card refreshAccounts];
    });
    return @[ stationGroup, profilesGroup ];
}

// The first run's welcome over Your Station, with no rule of its own: hidden on all but the first run, a rule after it would show as
// a second hairline under the heading's.
- (void)loadView {
    [super loadView];
    NSStackView *page = (NSStackView *)self.view;
    [page insertArrangedSubview:_welcome atIndex:0];
    [_welcome.widthAnchor constraintEqualToAnchor:page.widthAnchor].active = YES;
}

#pragma mark - Your Station

- (NSStackView *)stationSection {
    _stationCall = [NSTextField textFieldWithString:@""];
    _stationCall.placeholderString = settingssearch::hint(entries(), @"settings.station", @"settings.station.call");
    _stationGrid = [NSTextField textFieldWithString:@""];
    _stationGrid.placeholderString = settingssearch::hint(entries(), @"settings.station", @"settings.station.grid");
    _stationCall.identifier = @"settings.station.call";
    _stationGrid.identifier = @"settings.station.grid";
    // Kept as typed, when the field is left (Return, Tab, a click elsewhere, the window closed), as every other setting in Settings is
    // kept when it changes; the grid checked then (HIG, Text fields: "Validate fields when it makes sense … it's best to validate when
    // people switch to another field").
    for (NSTextField *f in @[ _stationCall, _stationGrid ]) {
        f.target = self;
        f.action = @selector(stationEdited:);
        ((NSTextFieldCell *)f.cell).sendsActionOnEndEditing = YES;
    }
    if (!_closingObserver) {
        __weak ADIFStationPage *weakSelf = self;
        _closingObserver = ui::observe(NSWindowWillCloseNotification, nil, self, ^(NSNotification *note) {
            ADIFStationPage *me = weakSelf;
            NSWindow *w = note.object;
            id editing = [w.firstResponder isKindOfClass:NSTextView.class] ? ((NSTextView *)w.firstResponder).delegate : nil;
            if (me && (editing == me->_stationCall || editing == me->_stationGrid)) [w makeFirstResponder:nil];  // what was typed is kept
        });
    }
    _logsFolder = [NSTextField labelWithString:@""];
    _logsFolder.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [_logsFolder setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    _logsFolder.identifier = @"settings.station.folder";
    NSButton *choose = [NSButton buttonWithTitle:label(@"settings.station", @"settings.station.folder.choose")
                                          target:self
                                          action:@selector(chooseFolder:)];
    choose.identifier = @"settings.station.folder.choose";
    NSStackView *folder = [NSStackView stackViewWithViews:@[ _logsFolder, choose ]];
    folder.spacing = 8;
    // The profile in use, as the Map's workflows are chosen: a segment each (a popup when there are many).
    _stationProfileRow = [NSStackView stackViewWithViews:@[]];
    _stationProfileRow.identifier = @"settings.station.profilerow";
    if (!_stationProfileObserver) {
        __weak ADIFStationPage *weakSelf = self;
        _stationProfileObserver = settings::observeOnMain({&settings::qsoProfile.spec, &settings::profileDefault.spec}, self, ^(NSNotification *) {
            [weakSelf fillStationProfiles];
            [weakSelf rebuildProfiles];
        });
    }
    [self fillStationProfiles];
    _stationStatus = wrapping(@"", theme::small(), theme::faint());
    _stationStatus.identifier = @"settings.station.status";
    NSTextField *help = wrapping(@"Used when a log doesn't say: New QSO fills STATION_CALLSIGN and MY_GRIDSQUARE from them "
                                 @"in a new log, and the exports use the callsign. Worked Before searches the logs folder.",
                                 theme::small(), theme::faint());
    // A card of rows (the Settings plan's section 5), each control at Settings' 260 points; the profile in use says what it chooses (its
    // tooltip's words) under its name, the others' names say enough.
    auto row = [&](NSString *control, NSView *view, NSString *note) {
        return withNoteBelow(settingRow(label(@"settings.station", control), note, nil, @[ steady(view) ]));
    };
    NSArray<NSView *> *rows = withRules(@[
        row(@"settings.station.call", _stationCall, nil), row(@"settings.station.grid", _stationGrid, nil),
        row(@"settings.station.folder", folder, nil),
        row(@"settings.station.profile", _stationProfileRow, T(kProfileInUseTip))
    ]);
    return sectionGroup(groupTitle(@"settings.station"), @"person.crop.circle",
                        [[@[ help ] arrayByAddingObjectsFromArray:rows] arrayByAddingObject:_stationStatus], @"settings.station",
                        YES, nil);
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
    NSString *tip = T(kProfileInUseTip);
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
                                     ? TF(@"{name} is active: New QSO writes its station fields.",
                                          @{@"name" : ADIFString(list[(size_t)index - 1].name)})
                                     : T(@"New QSO writes the log's own station fields.");
}

// Station Profiles (Your Station can be a panel of its own): the host shows Settings at its Profiles.
- (void)stationProfiles:(id)sender {
    station::cmdStationProfiles();
}

// The folder chosen in an open panel, a sheet on the window the button is in (Settings', or Your Station's as a panel); the tests'
// ADIFLINT_TEST_FOLDER answers.
- (void)chooseFolder:(id)sender {
    NSWindow *window = ([sender isKindOfClass:NSView.class] ? ((NSView *)sender).window : nil) ?: self.settings.view.window;
    ui::chooseOpen(window, @"Choose the folder of logs that Worked Before searches", true, nil, ^(const std::string &dir) {
        if (dir.empty()) return;
        settings::logsFolder.set(dir);
        [self setStationCall:ADIFString(settings::stationCall.get()) grid:ADIFString(settings::stationGrid.get())
                  logsFolder:ADIFString(dir)];
    });
}

// The callsign or the grid, left after typing: kept upper case (a grid's square, its subsquare as typed), or, a grid that isn't one,
// refused with the reason and left as typed to be put right. Left unchanged, nothing is said.
- (void)stationEdited:(NSTextField *)sender {
    std::string typed = trimmed(sender.stringValue.UTF8String ?: "");
    if (sender == _stationGrid) {
        if (!typed.empty() && !adif::isAdifGridSquare(typed)) {
            [self setStationStatus:@"The grid is a 4, 6 or 8 character Maidenhead locator, such as EN52 or EN52wa." ok:NO];
            return;
        }
        if (typed.size() >= 2) typed = upperAscii(typed.substr(0, 4)) + typed.substr(4);
        if (typed == settings::stationGrid.get()) {
            _stationGrid.stringValue = ADIFString(typed);
            return;
        }
        settings::stationGrid.set(typed);
    } else {
        typed = upperAscii(typed);
        if (typed == settings::stationCall.get()) {
            _stationCall.stringValue = ADIFString(typed);
            return;
        }
        settings::stationCall.set(typed);
    }
    [self setStationCall:ADIFString(settings::stationCall.get()) grid:ADIFString(settings::stationGrid.get())
              logsFolder:ADIFString(settings::logsFolder.get())];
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

#pragma mark - Station Profiles

// The Profiles section: a card for each station profile, and Add beside its heading.
- (NSStackView *)profilesSection {
    _profileList = cardList(@"settings.profiles.list");
    _profilesEmpty = wrapping(@"", theme::small(), theme::faint());
    _profilesEmpty.identifier = @"settings.profiles.none";
    _profilesStatus = wrapping(@"", theme::small(), theme::faint());
    _profilesStatus.identifier = @"settings.profiles.status";
    NSButton *add = [NSButton buttonWithTitle:label(@"settings.profiles", @"settings.profiles.add") target:self action:@selector(addProfile:)];
    add.identifier = @"settings.profiles.add";
    std::string file = station::profilesFile();
    NSView *help = explained(
        @"Your station's fields for different places, rigs or callsigns: home, portable, a club station. New QSO's Station popup "
        @"and Start Activation write them into each QSO. Each profile also chooses the TQSL certificate its LoTW uploads "
        @"sign with (its passphrase asked for when it has one, and kept in your Keychain), and the QRZ.com Logbook and "
        @"LoTW accounts its QSOs use.",
        file.empty() ? @"" : TF(@"Kept in {path}", @{@"path" : ADIFString(file).stringByAbbreviatingWithTildeInPath}));
    return sectionGroup(groupTitle(@"settings.profiles"), @"rectangle.stack.person.crop", @[ help, _profilesStatus, _profilesEmpty, _profileList ],
                        @"settings.profiles", NO, add);
}

// A card for each profile, in the file's order; a card with unsaved changes keeps them.
- (void)rebuildProfiles {
    SIGNPOST_INTERVAL(signposts::settings(), "rebuildProfiles");
    if (!_profileList) return;
    std::vector<adif::StationProfile> list = station::profiles();
    NSInteger chosen = station::chosenProfile();
    NSMutableArray<ADIFProfileCard *> *wanted = [NSMutableArray array];
    for (size_t i = 0; i < list.size(); ++i) {
        NSString *name = ADIFString(list[i].name);
        ADIFProfileCard *card = nil;
        for (ADIFProfileCard *c in _profileCards)
            if ([c.profileName isEqualToString:name] && ![wanted containsObject:c]) card = c;
        if (!card) card = [[ADIFProfileCard alloc] initWithProfile:list[i] owner:self];
        [card loadProfile:list[i] chosen:chosen == (NSInteger)i + 1];
        card.identifier = [@"settings.profile." stringByAppendingString:name];
        [wanted addObject:card];
    }
    for (ADIFProfileCard *card in _profileCards)
        if (![wanted containsObject:card]) [card removeFromSuperview];
    for (NSView *v in [_profileList.arrangedSubviews copy]) [_profileList removeArrangedSubview:v];
    for (ADIFProfileCard *card in wanted) {
        if (card.superview != _profileList) {
            [_profileList addSubview:card];
            [card.widthAnchor constraintEqualToAnchor:_profileList.widthAnchor].active = YES;
        }
        [_profileList addArrangedSubview:card];
    }
    [_profileCards setArray:wanted];
    _profilesEmpty.stringValue = wanted.count ? @"" : T(@"No profiles yet. Choose Add to make one from Your Station's callsign and grid.");
    _profilesEmpty.hidden = wanted.count > 0;
}

- (void)statusArrived {
    for (ADIFProfileCard *card in _profileCards) {
        [card refreshCertificates];
        [card refreshLocations];
        [card refreshAccounts];
    }
}

- (void)setProfilesStatus:(NSString *)text failed:(BOOL)failed {
    _profilesStatus.stringValue = text ?: @"";
    _profilesStatus.textColor = failed ? theme::error() : theme::faint();
}

- (ADIFProfileCard *)profileCardNamed:(NSString *)name {
    for (ADIFProfileCard *card in _profileCards)
        if ([card.profileName isEqualToString:name]) return card;
    return nil;
}

// Add: a profile with Your Station's callsign and grid, open with its name chosen to be typed over.
- (void)addProfile:(id)sender {
    std::vector<adif::StationProfile> list = station::profiles();
    adif::StationProfile p;
    p.name = adif::newProfileName(list);
    p.set("STATION_CALLSIGN", settings::stationCall.get());
    p.set("MY_GRIDSQUARE", settings::stationGrid.get());
    list.push_back(p);
    if (!station::saveProfiles(list)) {
        [self setProfilesStatus:T(@"The profiles file could not be written.") failed:YES];
        return;
    }
    [self rebuildProfiles];
    [self summarize];
    [self setProfilesStatus:T(@"Added a profile with Your Station's callsign and grid: name it, then fill in the rest.") failed:NO];
    ADIFProfileCard *card = [self profileCardNamed:ADIFString(p.name)];
    [card setExpanded:YES];
    [self.settings.scroll layoutSubtreeIfNeeded];
    [card scrollRectToVisible:card.bounds];
    [card focusName];
}

// The saved profiles and the index of the card's, or NSNotFound when it is gone (removed elsewhere).
- (NSUInteger)profileIndex:(ADIFProfileCard *)card in:(const std::vector<adif::StationProfile> &)list {
    std::string name = ADIFStd(card.profileName);
    for (size_t i = 0; i < list.size(); ++i)
        if (list[i].name == name) return i;
    return NSNotFound;
}

- (void)profileCardSave:(ADIFProfileCard *)card {
    std::vector<adif::StationProfile> list = station::profiles();
    NSUInteger index = [self profileIndex:card in:list];
    if (index == NSNotFound) {
        [card setStatus:T(@"This profile is no longer in the profiles file.") failed:YES];
        return;
    }
    adif::StationProfile p = list[index];
    NSString *problem = nil;
    NSView *field = nil;
    if (![card apply:&p problem:&problem field:&field]) {
        [card setStatus:problem failed:YES];
        [self.settings.view.window makeFirstResponder:field];
        return;
    }
    std::string nameProblem = adif::profileNameProblem(list, index, p.name);
    if (!nameProblem.empty()) {
        [card setStatus:ADIFString(nameProblem) failed:YES];
        [card focusName];
        return;
    }
    BOOL chosen = station::chosenProfile() == (NSInteger)index + 1;
    BOOL renamed = p.name != list[index].name;
    std::string old = list[index].name;
    list[index] = p;
    if (!station::saveProfiles(list)) {
        [card setStatus:T(@"The profiles file could not be written.") failed:YES];
        return;
    }
    if (chosen && renamed) station::chooseProfile((NSInteger)index + 1);  // New QSO keeps it under its new name
    if (renamed && station::defaultProfile() == old) station::setDefaultProfile(p.name);  // and the default, too
    card.profileName = ADIFString(p.name);
    [self rebuildProfiles];
    [card setStatus:TF(@"Saved {name}.", @{@"name" : card.profileName}) failed:NO];
    [self summarize];
}

- (void)profileCardRevert:(ADIFProfileCard *)card {
    std::vector<adif::StationProfile> list = station::profiles();
    NSUInteger index = [self profileIndex:card in:list];
    if (index == NSNotFound) return;
    [card loadProfile:list[index] chosen:station::chosenProfile() == (NSInteger)index + 1];
    [card setStatus:@"" failed:NO];
}

// Activate: the profile in use now (New QSO's Station popup chooses it; Operating Aids' scripts and Sync follow).
- (void)profileCardUse:(ADIFProfileCard *)card {
    std::vector<adif::StationProfile> list = station::profiles();
    NSUInteger index = [self profileIndex:card in:list];
    if (index == NSNotFound) return;
    station::chooseProfile((NSInteger)index + 1);
    [self rebuildProfiles];
    [card setStatus:TF(@"{name} is active: New QSO now writes its fields.", @{@"name" : card.profileName}) failed:NO];
}

// Default: the profile made active each time the plugin starts.
- (void)profileCardDefault:(ADIFProfileCard *)card {
    station::setDefaultProfile(ADIFStd(card.profileName));
    [self rebuildProfiles];
    [card setStatus:TF(@"{name} is the default: it is the one in use each time Nextpad++ starts.", @{@"name" : card.profileName}) failed:NO];
}

- (void)profileCardDuplicate:(ADIFProfileCard *)card {
    std::vector<adif::StationProfile> list = station::profiles();
    NSUInteger index = [self profileIndex:card in:list];
    if (index == NSNotFound) return;
    adif::StationProfile copy = list[index];
    std::string base = copy.name + " " + tr("copy");
    copy.name = base;
    for (int n = 2; !adif::profileNameProblem(list, SIZE_MAX, copy.name).empty(); ++n) copy.name = base + " " + std::to_string(n);
    list.insert(list.begin() + (long)index + 1, copy);
    if (!station::saveProfiles(list)) {
        [card setStatus:T(@"The profiles file could not be written.") failed:YES];
        return;
    }
    [self rebuildProfiles];
    [self summarize];
    ADIFProfileCard *made = [self profileCardNamed:ADIFString(copy.name)];
    [made setExpanded:YES];
    [made setStatus:TF(@"A copy of {name}: rename it, then change what differs.", @{@"name" : card.profileName}) failed:NO];
    [self.settings.scroll layoutSubtreeIfNeeded];
    [made scrollRectToVisible:made.bounds];
    [made focusName];
}

// Remove asks first (the base page's question, a sheet on the window the card and its Remove button are in: Settings', as Your
// Station's panel takes only Your Station's rows), naming the profile as its card does and saying what goes with it. Answered Remove,
// the profile it named goes, found again by its name (no two profiles share one) among the profiles as they are then, so a list changed
// while it asked loses no other. The default and the profile in use are cleared with it, told together: New QSO then writes the log's
// own station fields (station::chosenProfile() is 0, Log's Own), and a profile given the name later (Add's "Profile N", a Duplicate)
// isn't in use unasked.
- (void)profileCardRemove:(ADIFProfileCard *)card {
    std::vector<adif::StationProfile> list = station::profiles();
    NSUInteger index = [self profileIndex:card in:list];
    if (index == NSNotFound) return;
    NSString *name = card.profileName;
    std::string key = list[index].name;
    bool inUse = station::chosenProfile() == (NSInteger)index + 1, isDefault = station::defaultProfile() == key;
    NSString *details = T(@"Its station fields, Station Facts, LoTW upload settings and logbook account choices go with it. QSOs already "
                          @"logged keep their station fields.");
    NSString *after = inUse && isDefault ? T(@"It is the profile in use and the default: New QSO then writes the log's own station fields, "
                                             @"also after Nextpad++ starts again.")
                      : inUse            ? T(@"It is the profile in use: New QSO then writes the log's own station fields.")
                      : isDefault        ? T(@"It is the default profile: Nextpad++ then starts with the profile last in use.")
                                         : nil;
    if (after) details = [details stringByAppendingFormat:@" %@", after];
    __weak ADIFStationPage *weakSelf = self;
    [self ask:TF(@"Remove the profile {name}?", @{@"name" : name})
        details:details
         action:T(@"Remove")
           from:card
           then:^{
               ADIFStationPage *me = weakSelf;
               if (!me) return;
               std::vector<adif::StationProfile> now = station::profiles();
               size_t at = 0;
               while (at < now.size() && now[at].name != key) ++at;
               if (at == now.size()) return;  // gone meanwhile
               now.erase(now.begin() + (long)at);
               if (!station::saveProfiles(now)) {
                   [[me profileCardNamed:name] setStatus:T(@"The profiles file could not be written.") failed:YES];
                   return;
               }
               {
                   settings::Batch cleared;
                   if (station::defaultProfile() == key) station::setDefaultProfile("");
                   if (settings::qsoProfile.get() == key) settings::qsoProfile.set("");
               }
               [me rebuildProfiles];
               [me summarize];
               [me setProfilesStatus:TF(@"Removed {name}.", @{@"name" : name}) failed:NO];
           }];
}

// The certificate chosen in a card's popup, kept at once: one whose key has a passphrase that none saved unlocks asks
// for it first (a sheet over Settings), and Cancel there leaves the profile's certificate as it was. `ask`: Enter
// Passphrase..., to give another.
- (void)profileCard:(ADIFProfileCard *)card choseCertificate:(const adif::TqslCertificate *)chosen ask:(BOOL)ask {
    std::vector<adif::StationProfile> list = station::profiles();
    NSUInteger index = [self profileIndex:card in:list];
    if (index == NSNotFound) return;
    std::string name = list[index].name;
    __weak ADIFStationPage *weakSelf = self;
    __weak ADIFProfileCard *weakCard = card;
    void (^keep)(const std::string &, const std::string &) = ^(const std::string &call, const std::string &serial) {
        std::vector<adif::StationProfile> now = station::profiles();
        for (adif::StationProfile &q : now)
            if (q.name == name) q.tqslCall = call, q.tqslSerial = serial;
        if (!station::saveProfiles(now)) {
            [weakCard setStatus:T(@"The profiles file could not be written.") failed:YES];
            return;
        }
        [weakSelf rebuildProfiles];
        settingsstatus::request();  // its certificate's key, as it is now
        bool kept = !call.empty() && ADIFTqslPassphrase(ADIFString(call));
        [weakCard setStatus:ADIFString(call.empty() ? trf("Saved {name}: its uploads sign with the Station Location's own certificate.",
                                                          {{"name", name}})
                                       : kept ? trf("Saved {name}: its uploads sign with the {call} certificate, its passphrase in your Keychain.",
                                                    {{"name", name}, {"call", call}})
                                              : trf("Saved {name}: its uploads sign with the {call} certificate.", {{"name", name}, {"call", call}}))
                     failed:NO];
    };
    if (!chosen) {
        keep("", "");
        return;
    }
    adif::TqslCertificate cert = *chosen;
    adifhost::ensureTqslPassphrase(self.settings.view.window, cert, ask, ^(bool ready) {
        if (ready) keep(cert.call, cert.serial);
        else [weakSelf rebuildProfiles];  // cancelled: the popup shows the profile's certificate again
    });
}

- (void)profileCardForgetPassphrase:(ADIFProfileCard *)card call:(NSString *)call {
    ADIFForgetTqslPassphrase(call);
    [self rebuildProfiles];
    settingsstatus::request();
    [card setStatus:TF(@"The {call} certificate's passphrase was removed from your Keychain.", @{@"call" : call}) failed:NO];
}

// Settings at its profiles: the profile named opened (or the list, in view), at its Station Facts. The keyboard leaves Your Station's
// fields, above them: only a profile's Station Facts take it.
- (void)showProfile:(NSString *)name facts:(BOOL)facts {
    [self rebuildProfiles];
    [self selectCategory:@"station"];
    [self.settings.view.window makeFirstResponder:nil];
    [self.settings.view layoutSubtreeIfNeeded];
    ADIFProfileCard *card = name.length ? [self profileCardNamed:name] : nil;
    if (!card && facts) card = _profileCards.firstObject;
    if (!card) {
        if (facts) [self setProfilesStatus:T(@"Add a profile first: Station Facts belong to a station profile.") failed:NO];
        [self openGroup:@"settings.profiles"];
        return;
    }
    [card setExpanded:YES];
    [self.settings.scroll layoutSubtreeIfNeeded];
    if (facts) [card showFacts];
    else [card scrollRectToVisible:card.bounds];
}

#pragma mark - The headings and search

// What its groups' headings say (Settings' summarize), and the sidebar under Station's name.
- (void)summarizeGroups {
    auto say = ^(NSString *ident, NSString *text) { [self say:text ofGroup:ident]; };
    NSString *stationText = [ADIFStationPage summaryOfCall:_stationCall.stringValue grid:_stationGrid.stringValue];
    say(@"settings.station", stationText);
    [self markGroup:@"settings.station" positive:_stationCall.stringValue.length || _stationGrid.stringValue.length];
    [self.settings setSubtitle:stationText ofPage:@"station"];
    // The profiles.
    NSUInteger profiles = _profileCards.count;
    say(@"settings.profiles", profiles ? TP(@"{n} profile", @"{n} profiles", (long long)profiles) : T(@"none set up"));
    [self markGroup:@"settings.profiles" positive:profiles > 0];
}

+ (NSString *)summaryOfCall:(NSString *)call grid:(NSString *)grid {
    NSMutableArray *station = [NSMutableArray array];
    for (NSString *f in @[ call ?: @"", grid ?: @"" ])
        if (f.length) [station addObject:f.uppercaseString];
    return station.count ? [station componentsJoinedByString:@" \u00B7 "] : T(@"not set");
}

+ (settingssearch::Entries)searchEntries {
    // The table, then each station profile's card by its name (the profiles' file), in the file's order.
    settingssearch::Entries out = entries();
    for (const adif::StationProfile &p : station::profiles())
        out.push_back({@"settings.profiles", [@"settings.profile." stringByAppendingString:ADIFString(p.name)], ADIFString(p.name), nil,
                       nullptr, false});
    return out;
}

@end
