// The page table (SettingsPage.h's all()): Settings' pages in the sidebar's order, each with its key, title, about, symbol and page.
#import "Settings/SettingsPage.h"

#import "Settings/Pages/AccountsPage.h"
#import "Settings/Pages/ApplicationsPage.h"
#import "Settings/Pages/DatabasePage.h"
#import "Settings/Pages/EditorPage.h"
#import "Settings/Pages/MapDisplayPage.h"
#import "Settings/Pages/MapPage.h"
#import "Settings/Pages/PotaPage.h"
#import "Settings/Pages/PreferencesPage.h"
#import "Settings/Pages/ProfilesPage.h"
#import "Settings/Pages/QsoDataPage.h"
#import "Settings/Pages/SpotSourcesPage.h"
#import "Settings/Pages/StationPage.h"
#import "Settings/Pages/SyncPage.h"
#import "Foundation/L10n.h"

#include <iterator>

namespace settingspage {

const std::vector<Entry> &all() {
    // The pages, in the sidebar's order: each one's key, title, description, symbol and page, together so they stay in step. POTA
    // Parks shows on Data too: its card moves to whichever of the two is open (selectCategory).
    static const Entry table[] = {
        {@"station", N(@"Station"), N(@"Station identity, callsign, grid square and logs folder."), @"antenna.radiowaves.left.and.right",
         ADIFStationPage.class},
        {@"profiles", N(@"Profiles"),
         N(@"Station profiles for the places, rigs and callsigns you operate from, with each one's LoTW signing and logbook accounts."),
         @"rectangle.stack.person.crop", ADIFProfilesPage.class},
        {@"editor", N(@"Editor"), N(@"Validation, syntax highlighting, autocomplete, the Record Panel and ADIF compatibility."), @"square.and.pencil",
         ADIFEditorPage.class},
        {@"application", N(@"Preferences"), N(@"Night Mode, Offline Mode, a slow connection, language and keyboard shortcuts."), @"slider.horizontal.3",
         ADIFPreferencesPage.class},
        {@"accounts", N(@"Online Accounts"), N(@"Accounts for the online services ADIF Lint looks up and uploads to."), @"key",
         ADIFAccountsPage.class},
        {@"applications", N(@"Applications"),
         N(@"Programs on this Mac that ADIF Lint listens to: WSJT-X, N1MM Logger+, MacLoggerDX, rigctld and others, and the log files they write."),
         @"macwindow.on.rectangle", ADIFApplicationsPage.class},
        {@"sync", N(@"Sync"),
         N(@"What happens to the QSOs your applications log: the log they go into, a local logbook, and the online logbooks that get "
           @"them, each when you choose."),
         @"arrow.triangle.2.circlepath", ADIFSyncPage.class},
        {@"database", N(@"Database"), N(@"ADIF Lint's own database on this Mac: local logbooks, the spots it records, and backups of them."),
         @"externaldrive", ADIFDatabasePage.class},
        {@"map", N(@"Map"),
         N(@"Map detail puts streets, buildings and place names on the Map when you zoom in. Download the regions you log from or "
           @"activate: each is kept on this Mac, so the Map draws it fast and without a network connection. Choose a level of detail; "
           @"more detail means a bigger download."),
         @"map", ADIFMapPage.class},
        {@"map-display", N(@"Map Display"),
         N(@"How the Map looks: its colours, markers, worked areas, lines to contacts, spots, parks, the sun and the legend. Each choice shows on "
           @"the Map at once."),
         @"paintpalette", ADIFMapDisplayPage.class},
        {@"data", N(@"QSO Data"), N(@"What QSOs are checked and filled in from: country data, LoTW users, IOTA groups and POTA parks."), @"cylinder.split.1x2",
         ADIFQsoDataPage.class},
        {@"pota", N(@"POTA"), N(@"POTA parks and their outlines for the Map."), @"leaf", ADIFPotaPage.class},
        {@"spot-sources", N(@"Spot Sources"), N(@"Where spots come from: SpotHole, PSKReporter, DX cluster nodes and ClubsOTA; and where yours are posted."),
         @"dot.radiowaves.left.and.right", ADIFSpotSourcesPage.class},
    };
    static const std::vector<Entry> entries(std::begin(table), std::end(table));
    return entries;
}

}  // namespace settingspage
