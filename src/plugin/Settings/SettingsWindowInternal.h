// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// What the files of Settings share of its window: ADIFSettingsWindow, which the pages and the section panels reach, and the one
// Settings the session keeps (SettingsWindow.mm).
#pragma once

#import <Cocoa/Cocoa.h>

#import "Settings/SettingsWindow.h"

@class ADIFSettingsPage, ADIFStationPage, ADIFEditorPage, ADIFLintingPage, ADIFGeneralPage, ADIFAccountsPage, ADIFApplicationsPage,
    ADIFSyncPage, ADIFMapDisplayPage, ADIFReferenceDataPage, ADIFSpotSourcesPage;

/// ADIF Lint Settings: a sidebar of the pages, searchable settings, and a page for each entry of the page table
/// (settingspage::all, Settings/Pages/), each made the first time it is needed, with the window round them.
@interface ADIFSettingsWindow : NSObject <NSSearchFieldDelegate, NSOutlineViewDataSource, NSOutlineViewDelegate, NSWindowDelegate>
/// The split view: the sidebar and the page shown.
@property(nonatomic, readonly) NSView *view;
/// The pages' scroll view, under the page's heading.
@property(nonatomic, readonly) NSScrollView *scroll;
/// The search field, at the top of the sidebar: it finds settings and navigates to them.
@property(nonatomic, readonly) NSSearchField *searchField;
/// The window round it all, made the first time it is asked for, with no page made.
- (NSWindow *)window;
/// The window round it all if it has been made, else nil.
- (NSWindow *)madeWindow;
/// A page of the page table by its key, made the first time it is asked for (filled as a refresh would, and given what was set for
/// it while it wasn't made); nil: no such page.
- (ADIFSettingsPage *)page:(NSString *)key;
/// Sets something on a page (a status, a value, a button for its heading): at once when the page is made, else kept, the latest
/// `what` replacing the one before, and set when it is made.
- (void)forPage:(NSString *)key set:(NSString *)what by:(void (^)(id page))apply;
/// The page chosen made, if it isn't: before the window is shown (Station at first). Shown the first time, the window puts the
/// keyboard in that page's first field.
- (void)showChosenPage;
/// A setting by its identifier (a group's or a control's), shown as a search result is; or a page by its key or an older one. NO
/// when no page's search table has it and no page is called so.
- (BOOL)showSetting:(NSString *)ident;
/// Station & Profiles, if made; nil until it is (`page:` makes it). A page told of another's change tells it only once it is made, and
/// one made later fills itself.
@property(nonatomic, readonly) ADIFStationPage *station;
/// The Editor page, if made; nil until it is.
@property(nonatomic, readonly) ADIFEditorPage *editor;
/// The Linting page, if made; nil until it is.
@property(nonatomic, readonly) ADIFLintingPage *linting;
/// The General page, if made; nil until it is.
@property(nonatomic, readonly) ADIFGeneralPage *general;
/// The Accounts page, if made; nil until it is.
@property(nonatomic, readonly) ADIFAccountsPage *accounts;
/// The Applications page, if made; nil until it is.
@property(nonatomic, readonly) ADIFApplicationsPage *applications;
/// The Sync page, if made; nil until it is.
@property(nonatomic, readonly) ADIFSyncPage *sync;
/// The Map Display page, if made; nil until it is.
@property(nonatomic, readonly) ADIFMapDisplayPage *mapDisplay;
/// The Reference Data page, if made; nil until it is.
@property(nonatomic, readonly) ADIFReferenceDataPage *referenceData;
/// The Spot Sources page, if made; nil until it is.
@property(nonatomic, readonly) ADIFSpotSourcesPage *spotSources;
/// The page that registers a group (by the pages' search tables), made; nil: none does.
- (ADIFSettingsPage *)pageWithGroup:(NSString *)ident;
/// A page shown, made if it isn't, and kept as the page shown last (settingsPage); an older key's page, at the group its settings
/// are in (the page table's aliases).
- (void)selectCategory:(NSString *)key;
/// What each group's heading says, at a glance: each page made says its own; Station's line in the sidebar while its page isn't made.
- (void)summarize;
/// A second line under a page's name in the sidebar (Station's callsign and grid); nil or empty: none.
- (void)setSubtitle:(NSString *)subtitle ofPage:(NSString *)key;
/// First run: Station & Profiles shown with its welcome, the keyboard in its callsign field.
- (void)showWelcome;
/// Settings at a source's section, the keyboard on its first control: -7 Map Display (the Map's own button; no other page refreshed),
/// -3 country data, -4 spots, -5 applications, -6 Sync, 0 and up a source's account card (integrations::forLegacySource); every
/// other value (-1) only refreshes.
- (void)showSource:(NSInteger)source;
/// A group shown by its identifier ("settings.station", "settings.accounts"...): its page chosen, the cards round it opened, the group
/// in view.
- (void)openGroup:(NSString *)ident;
/// What is saved read again into the pages made (one made later fills itself), each account card once; the statuses asked for again.
- (void)refresh;
@end

namespace settingswindow {

/// ADIF Lint Settings made once (no page yet), with what they say now: set in each page made, kept for each page not made yet.
void ensureSettings();
/// The session's Settings; nil until ensureSettings first makes it.
ADIFSettingsWindow *settings();
/// For the tests: Settings dropped, its window closed, as before its first open.
void forget();

}  // namespace settingswindow
