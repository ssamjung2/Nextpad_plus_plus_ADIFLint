// The page table (SettingsPage.h's all()): Settings' pages in the sidebar's order, each with its key, group, title, about, symbol and
// page; and the keys pages had before (aliases()), which still lead to them.
#import "Settings/SettingsPage.h"

#import "Settings/Pages/AccountsPage.h"
#import "Settings/Pages/ApplicationsPage.h"
#import "Settings/Pages/DatabasePage.h"
#import "Settings/Pages/EditorPage.h"
#import "Settings/Pages/GeneralPage.h"
#import "Settings/Pages/LintingPage.h"
#import "Settings/Pages/MapDisplayPage.h"
#import "Settings/Pages/MapPage.h"
#import "Settings/Pages/PotaPage.h"
#import "Settings/Pages/QsoDataPage.h"
#import "Settings/Pages/SpotSourcesPage.h"
#import "Settings/Pages/StationPage.h"
#import "Settings/Pages/SyncPage.h"
#import "Foundation/L10n.h"

#include <iterator>

namespace settingspage {

const std::vector<Entry> &all() {
    // The pages, in the sidebar's order, under five headings (You, Logging, Connections, Data & Display, App), each page where the
    // Settings plan's pages will be: each one's key, group, title, description, symbol and page, together so they stay in step. POTA
    // Parks shows on Data too: its card moves to whichever of the two is open (selectCategory).
    static const Entry table[] = {
        {@"station", N(@"You"), N(@"Station & Profiles"),
         N(@"Your station's callsign, grid square and logs folder, and station profiles for the places, rigs and callsigns you operate from."),
         @"antenna.radiowaves.left.and.right", ADIFStationPage.class},
        {@"editor", N(@"Logging"), N(@"Editor"), N(@"Validation, syntax highlighting, autocomplete and the Record Panel."), @"square.and.pencil",
         ADIFEditorPage.class},
        {@"linting", N(@"Logging"), N(@"Linting"),
         N(@"What logs are checked against: the ADIF version, ADX files, a check when a log opens, and the rules ADIF Lint checks."),
         @"checkmark.seal", ADIFLintingPage.class},
        {@"accounts", N(@"Connections"), N(@"Accounts"), N(@"Accounts for the online services ADIF Lint looks up and uploads to."), @"key",
         ADIFAccountsPage.class},
        {@"spot-sources", N(@"Connections"), N(@"Spot Sources"),
         N(@"Where spots come from: SpotHole, PSKReporter, DX cluster nodes and ClubsOTA; and where yours are posted."),
         @"dot.radiowaves.left.and.right", ADIFSpotSourcesPage.class},
        {@"applications", N(@"Connections"), N(@"Applications"),
         N(@"Programs on this Mac that ADIF Lint listens to: WSJT-X, N1MM Logger+, MacLoggerDX, rigctld and others, and the log files they write."),
         @"macwindow.on.rectangle", ADIFApplicationsPage.class},
        {@"sync", N(@"Connections"), N(@"Sync"),
         N(@"What happens to the QSOs your applications log: the log they go into, a local logbook, and the online logbooks that get "
           @"them, each when you choose."),
         @"arrow.triangle.2.circlepath", ADIFSyncPage.class},
        {@"data", N(@"Data & Display"), N(@"QSO Data"), N(@"What QSOs are checked and filled in from: country data, LoTW users, IOTA groups and POTA parks."),
         @"cylinder.split.1x2", ADIFQsoDataPage.class},
        {@"pota", N(@"Data & Display"), N(@"POTA"), N(@"POTA parks and their outlines for the Map."), @"leaf", ADIFPotaPage.class},
        {@"map", N(@"Data & Display"), N(@"Map"),
         N(@"Map detail puts streets, buildings and place names on the Map when you zoom in. Download the regions you log from or "
           @"activate: each is kept on this Mac, so the Map draws it fast and without a network connection. Choose a level of detail; "
           @"more detail means a bigger download."),
         @"map", ADIFMapPage.class},
        {@"database", N(@"Data & Display"), N(@"Database"),
         N(@"ADIF Lint's own database on this Mac: local logbooks, the spots it records, and backups of them."), @"externaldrive",
         ADIFDatabasePage.class},
        {@"map-display", N(@"Data & Display"), N(@"Map Display"),
         N(@"How the Map looks: its colours, markers, worked areas, lines to contacts, spots, parks, the sun and the legend. Each choice shows on "
           @"the Map at once."),
         @"paintpalette", ADIFMapDisplayPage.class},
        {@"general", N(@"App"), N(@"General"), N(@"Night Mode, Offline Mode, a slow connection, language and keyboard shortcuts."),
         @"slider.horizontal.3", ADIFGeneralPage.class},
    };
    static const std::vector<Entry> entries(std::begin(table), std::end(table));
    return entries;
}

const std::vector<Alias> &aliases() {
    // Profiles, merged into Station & Profiles, at its profiles; Preferences, titled General with its key; Online Accounts, titled
    // Accounts. The old titles have no translation (each language showed them in English), so search finds them as they were shown.
    static const std::vector<Alias> table = {
        {@"profiles", @"station", @"settings.profiles", N(@"Profiles")},
        {@"application", @"general", nil, N(@"Preferences")},
        {nil, @"accounts", nil, N(@"Online Accounts")},
    };
    return table;
}

NSString *pageFor(NSString *key) {
    for (const Alias &a : aliases())
        if ([a.key isEqualToString:key]) key = a.page;
    for (const Entry &e : all())
        if ([e.key isEqualToString:key]) return e.key;  // the table's own string, which the sidebar knows its row by
    return nil;
}

NSString *groupFor(NSString *key) {
    for (const Alias &a : aliases())
        if ([a.key isEqualToString:key]) return a.group;
    return nil;
}

}  // namespace settingspage
