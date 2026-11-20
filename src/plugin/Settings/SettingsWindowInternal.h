// What the files of Settings share of its window: ADIFSettingsWindow, which the pages and the section panels reach.
#pragma once

#import <Cocoa/Cocoa.h>

#import "Settings/SettingsWindow.h"

@class ADIFSettingsPage, ADIFStationPage, ADIFProfilesPage, ADIFEditorPage, ADIFPreferencesPage, ADIFAccountsPage, ADIFApplicationsPage,
    ADIFSyncPage, ADIFMapPage, ADIFMapDisplayPage, ADIFQsoDataPage, ADIFPotaPage, ADIFSpotSourcesPage;

// ADIF Lint Settings: a persistent category sidebar, searchable settings, and a page for each entry of the page table
// (settingspage::all, Settings/Pages/), with the window round them.
@interface ADIFSettingsWindow : NSObject <NSSearchFieldDelegate>
@property(nonatomic, readonly) NSView *view;          // the category sidebar and the selected settings page
@property(nonatomic, readonly) NSScrollView *scroll;  // the pages', under the heading
// The search field: the window's title bar holds it, and it finds settings and navigates to them.
@property(nonatomic, readonly) NSSearchField *searchField;
- (NSWindow *)window;  // the window round it all, made the first time it is asked for
// The pages, for what the window and the pages ask of each other.
@property(nonatomic, readonly) ADIFStationPage *station;
@property(nonatomic, readonly) ADIFProfilesPage *profiles;
@property(nonatomic, readonly) ADIFEditorPage *editor;
@property(nonatomic, readonly) ADIFPreferencesPage *preferences;
@property(nonatomic, readonly) ADIFAccountsPage *accounts;
@property(nonatomic, readonly) ADIFApplicationsPage *applications;
@property(nonatomic, readonly) ADIFSyncPage *sync;
@property(nonatomic, readonly) ADIFMapPage *map;
@property(nonatomic, readonly) ADIFMapDisplayPage *mapDisplay;
@property(nonatomic, readonly) ADIFQsoDataPage *qsoData;
@property(nonatomic, readonly) ADIFPotaPage *pota;
@property(nonatomic, readonly) ADIFSpotSourcesPage *spotSources;
- (ADIFSettingsPage *)pageWithGroup:(NSString *)ident;  // the page that registered a group (nil: none did)
- (void)selectCategory:(NSString *)key;
- (void)summarize;                                                 // what each group's heading says, at a glance
- (void)setSubtitle:(NSString *)subtitle ofPage:(NSString *)key;  // a second line under a page's name in the sidebar
- (void)showWelcome;                   // first run: a welcome, and Your Station open
// Navigates to that setting and focuses its first field (-3: country data, -4: spots, -7: Map Display, the Map's own button, without
// reloading the other pages).
- (void)showSource:(NSInteger)source;
- (void)openGroup:(NSString *)ident;   // navigates to the category containing "settings.station", "settings.accounts"...
- (void)refresh;                       // reload what is saved
@end

namespace settingswindow {

void ensureSettings();  // ADIF Lint Settings: made once, with what they say now
ADIFSettingsWindow *settings();  // nil until ensureSettings first makes it

}  // namespace settingswindow
