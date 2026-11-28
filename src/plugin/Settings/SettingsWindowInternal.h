// SPDX-License-Identifier: GPL-3.0-or-later

// What the files of Settings share of its window: ADIFSettingsWindow, which the pages and the section panels reach.
#pragma once

#import <Cocoa/Cocoa.h>

#import "Settings/SettingsWindow.h"

@class ADIFSettingsPage, ADIFStationPage, ADIFEditorPage, ADIFLintingPage, ADIFGeneralPage, ADIFAccountsPage, ADIFApplicationsPage,
    ADIFSyncPage, ADIFMapPage, ADIFMapDisplayPage, ADIFQsoDataPage, ADIFPotaPage, ADIFSpotSourcesPage;

// ADIF Lint Settings: a sidebar of the pages, searchable settings, and a page for each entry of the page table
// (settingspage::all, Settings/Pages/), with the window round them.
@interface ADIFSettingsWindow : NSObject <NSSearchFieldDelegate, NSOutlineViewDataSource, NSOutlineViewDelegate, NSWindowDelegate>
@property(nonatomic, readonly) NSView *view;          // the split view: the sidebar and the page shown
@property(nonatomic, readonly) NSScrollView *scroll;  // the pages', under the heading
// The search field, at the top of the sidebar: it finds settings and navigates to them.
@property(nonatomic, readonly) NSSearchField *searchField;
- (NSWindow *)window;  // the window round it all, made the first time it is asked for
/// The window round it all if it has been made, else nil.
- (NSWindow *)madeWindow;
/// A page of the page table by its key, made the first time it is asked for (filled as a refresh would, and given what was set for
/// it while it wasn't made); nil: no such page.
- (ADIFSettingsPage *)page:(NSString *)key;
/// Sets something on a page (a status, a value, a button for its heading): at once when the page is made, else kept, the latest
/// `what` replacing the one before, and set when it is made.
- (void)forPage:(NSString *)key set:(NSString *)what by:(void (^)(id page))apply;
/// The page chosen made, if it isn't: before the window is shown (Station at first).
- (void)showChosenPage;
/// A setting by its identifier (a group's or a control's), shown as a search result is; NO when no page's search table has it.
- (BOOL)showSetting:(NSString *)ident;
// The pages made, for what the window and the pages ask of each other: nil until a page is made, so a page told of another's change
// tells it only once it is made (and one made later fills itself). `page:` makes one.
@property(nonatomic, readonly) ADIFStationPage *station;
@property(nonatomic, readonly) ADIFEditorPage *editor;
@property(nonatomic, readonly) ADIFLintingPage *linting;
@property(nonatomic, readonly) ADIFGeneralPage *general;
@property(nonatomic, readonly) ADIFAccountsPage *accounts;
@property(nonatomic, readonly) ADIFApplicationsPage *applications;
@property(nonatomic, readonly) ADIFSyncPage *sync;
@property(nonatomic, readonly) ADIFMapPage *map;
@property(nonatomic, readonly) ADIFMapDisplayPage *mapDisplay;
@property(nonatomic, readonly) ADIFQsoDataPage *qsoData;
@property(nonatomic, readonly) ADIFPotaPage *pota;
@property(nonatomic, readonly) ADIFSpotSourcesPage *spotSources;
- (ADIFSettingsPage *)pageWithGroup:(NSString *)ident;  // the page that registers a group, made (nil: none does)
- (void)selectCategory:(NSString *)key;  // the page shown, made if it isn't; an older key's page, at its group (R19)
- (void)summarize;                                                 // what each group's heading says, at a glance
- (void)setSubtitle:(NSString *)subtitle ofPage:(NSString *)key;  // a second line under a page's name in the sidebar
- (void)showWelcome;                   // first run: a welcome, and Your Station open
// Navigates to that setting and focuses its first field (-3: country data, -4: spots, -7: Map Display, the Map's own button, without
// reloading the other pages).
- (void)showSource:(NSInteger)source;
- (void)openGroup:(NSString *)ident;   // navigates to the category containing "settings.station", "settings.accounts"...
- (void)refresh;                       // reload what is saved, into the pages made; the statuses asked for again
@end

namespace settingswindow {

void ensureSettings();  // ADIF Lint Settings: made once, with what they say now
ADIFSettingsWindow *settings();  // nil until ensureSettings first makes it
/// For the tests: Settings dropped, its window closed, as before its first open.
void forget();

}  // namespace settingswindow
