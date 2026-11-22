// Settings' Profiles page: a card for each station profile.
#import "Settings/Pages/ProfilesPage.h"
#import "Settings/StatusSnapshot.h"
#import "Settings/SettingsInternal.h"
#import "Settings/SettingsWindowInternal.h"

#import "UI/Theme.h"
#import "Foundation/L10n.h"
#import "Foundation/Observe.h"

#import "Services/Lookup.h"
#import "Services/Station.h"
#import "Services/TqslCertificates.h"

#include "Foundation/PluginHost.h"
#include "adif_profiles.h"

#import "Foundation/Strings.h"
#import "Foundation/Signposts.h"

using namespace settingsinternal;

namespace {

// What the page shows, in its order: each group's heading, then what is in it (Search.h, searchEntries); the page labels its rows
// from it, so each label is written once.
const settingssearch::Entries &entries() {
    static const settingssearch::Entries table = {
        {@"settings.profiles", nil, N(@"Station Profiles")},
        {@"settings.profiles", @"settings.profiles.add", N(@"Add...")},
    };
    return table;
}
NSString *label(NSString *group, NSString *control) { return settingssearch::label(entries(), group, control); }
NSString *groupTitle(NSString *group) { return settingssearch::title(entries(), group, nil); }  // English: sectionGroup translates

}  // namespace

@implementation ADIFProfilesPage {
    // Profiles: a card for each station profile.
    NSStackView *_profileList;
    NSMutableArray<ADIFProfileCard *> *_profileCards;
    NSTextField *_profilesEmpty, *_profilesStatus;
    id _accountsObserver;
}

- (NSArray<NSView *> *)sections {
    _profileCards = [NSMutableArray array];
    NSStackView *profilesGroup = [self profilesSection];
    [self registerGroup:profilesGroup];
    // The profiles' logbook accounts follow the accounts, wherever they change.
    __weak ADIFProfilesPage *weakPanel = self;
    _accountsObserver = ui::observe(ADIFAccountsChangedNotification, nil, self, ^(NSNotification *) {
        ADIFProfilesPage *panel = weakPanel;
        if (!panel) return;
        for (ADIFProfileCard *card in panel->_profileCards) [card refreshAccounts];
    });
    return @[ profilesGroup ];
}

// ── Profiles ──

// The Profiles section: a card for each station profile, and Add beside its heading.
- (NSStackView *)profilesSection {
    _profileList = cardList(@"settings.profiles.list");
    _profilesEmpty = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _profilesEmpty.identifier = @"settings.profiles.none";
    _profilesStatus = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _profilesStatus.identifier = @"settings.profiles.status";
    NSButton *add = [NSButton buttonWithTitle:label(@"settings.profiles", @"settings.profiles.add") target:self action:@selector(addProfile:)];
    add.identifier = @"settings.profiles.add";
    std::string file = station::profilesFile();
    NSView *help = explained(@"Your station's fields for different places, rigs or callsigns: home, portable, a club station. New QSO's Station popup "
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

- (void)profileCardRemove:(ADIFProfileCard *)card {
    std::vector<adif::StationProfile> list = station::profiles();
    NSUInteger index = [self profileIndex:card in:list];
    if (index == NSNotFound) return;
    NSString *name = card.profileName;
    list.erase(list.begin() + (long)index);
    if (!station::saveProfiles(list)) {
        [card setStatus:T(@"The profiles file could not be written.") failed:YES];
        return;
    }
    if (station::defaultProfile() == ADIFStd(name)) station::setDefaultProfile("");
    [self rebuildProfiles];
    [self summarize];
    [self setProfilesStatus:TF(@"Removed {name}.", @{@"name" : name}) failed:NO];
}

// The certificate chosen in a card's popup, kept at once: one whose key has a passphrase that none saved unlocks asks
// for it first (a sheet over Settings), and Cancel there leaves the profile's certificate as it was. `ask`: Enter
// Passphrase..., to give another.
- (void)profileCard:(ADIFProfileCard *)card choseCertificate:(const adif::TqslCertificate *)chosen ask:(BOOL)ask {
    std::vector<adif::StationProfile> list = station::profiles();
    NSUInteger index = [self profileIndex:card in:list];
    if (index == NSNotFound) return;
    std::string name = list[index].name;
    __weak ADIFProfilesPage *weakSelf = self;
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
        [weakCard setStatus:ADIFString(call.empty() ? trf("Saved {name}: its uploads sign with the Station Location's own certificate.", {{"name", name}})
                                       : kept       ? trf("Saved {name}: its uploads sign with the {call} certificate, its passphrase in your Keychain.",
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

// Settings at its Profiles: the profile named opened (or the list), at its Station Facts.
- (void)showProfile:(NSString *)name facts:(BOOL)facts {
    [self rebuildProfiles];
    [self selectCategory:@"profiles"];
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

// What its group's heading says (Settings' summarize).
- (void)summarizeGroups {
    auto say = ^(NSString *ident, NSString *text) { [self say:text ofGroup:ident]; };
    // The profiles.
    NSUInteger profiles = _profileCards.count;
    say(@"settings.profiles", profiles ? TP(@"{n} profile", @"{n} profiles", (long long)profiles) : T(@"none set up"));
    [self markGroup:@"settings.profiles" positive:profiles > 0];
}

+ (settingssearch::Entries)searchEntries {
    // The table, then each station profile's card by its name (the profiles' file), in the file's order.
    settingssearch::Entries out = entries();
    for (const adif::StationProfile &p : station::profiles())
        out.push_back({@"settings.profiles", [@"settings.profile." stringByAppendingString:ADIFString(p.name)], ADIFString(p.name), nil, nullptr, false});
    return out;
}

@end
