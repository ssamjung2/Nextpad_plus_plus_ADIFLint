// Settings' QSO Data page: country data, LoTW users and IOTA groups (POTA parks show here too: PotaPage.mm).
#import "Settings/Pages/QsoDataPage.h"
#import "Settings/SettingsInternal.h"

#import "UI/Theme.h"
#import "Foundation/L10n.h"

#import "Services/Country.h"
#import "Services/IotaGroups.h"
#import "Services/LotwUsers.h"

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
    };
    return table;
}
NSString *label(NSString *group, NSString *control) { return settingssearch::label(entries(), group, control); }
NSString *groupTitle(NSString *group) { return settingssearch::title(entries(), group, nil); }  // English: sectionGroup translates

}  // namespace

@implementation ADIFQsoDataPage {
    NSTextField *_countryStatus;
    NSButton *_countryUpdate, *_lotwUpdate;
    NSTextField *_lotwStatus, *_iotaStatus;
    NSButton *_iotaUpdate;
    BOOL _countryBusy, _lotwBusy, _iotaBusy;  // a download started here, until its result comes back
}

- (NSArray<NSView *> *)sections {
    NSArray<NSStackView *> *groups = @[ [self countrySection], [self lotwSection], [self iotaSection] ];
    for (NSStackView *group in groups) [self registerGroup:group];
    return groups;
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
}

+ (settingssearch::Entries)searchEntries {
    return entries();
}

@end
