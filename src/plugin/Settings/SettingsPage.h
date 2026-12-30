// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// A Settings page: ADIFSettingsPage, the view controller each page's class extends (its sections, its groups, the sections it lends
// to section panels), and the page table (settingspage::all, PageTable.mm), which the sidebar, the headings and search follow.
//
// See: docs/design/WINDOWING_ARCHITECTURE.md, 10.6 "Adding a surface" (a Settings page).
#pragma once

#import <Cocoa/Cocoa.h>

#import "Settings/Search.h"

#include <vector>

@class ADIFSettingsWindow;

/// A page of Settings: its view is its sections, top to bottom, with a rule between them. Its groups (sectionGroup's) are its
/// own, by identifier, and each group's heading says what is set in it. Settings holds the pages, the sidebar, search and the
/// window.
@interface ADIFSettingsPage : NSViewController
/// The Settings that made it.
@property(nonatomic, weak, readonly) ADIFSettingsWindow *settings;
/// A page of `settings`, its view not made yet (made with its sections when first asked for).
- (instancetype)initWithSettings:(ADIFSettingsWindow *)settings NS_DESIGNATED_INITIALIZER;
/// Unavailable: a page made another way would have no Settings to register its groups with.
- (instancetype)initWithNibName:(NSNibName)nibNameOrNil bundle:(NSBundle *)nibBundleOrNil NS_UNAVAILABLE;
/// Unavailable: a page is made only with its Settings (initWithSettings:).
- (instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;
/// Unavailable: a page is made only with its Settings (initWithSettings:).
- (instancetype)init NS_UNAVAILABLE;
/// Its sections, top to bottom, made once, when its view is: each page's class makes its own (none here).
- (NSArray<NSView *> *)sections;
/// A group of its own (sectionGroup's), registered by its identifier as its sections are made: its heading, its body and its pill
/// found by it.
- (void)registerGroup:(NSStackView *)group;
/// A group it registered, by its identifier; nil: none.
- (NSStackView *)groupNamed:(NSString *)ident;
/// The summary in a group's heading (its pill), hidden when empty.
- (void)say:(NSString *)text ofGroup:(NSString *)ident;
/// A group's pill in green when what it covers is set up or on.
- (void)markGroup:(NSString *)ident positive:(BOOL)positive;
/// A group's pill in the busy colour while its work (a download) runs.
- (void)markGroup:(NSString *)ident busy:(BOOL)busy;
/// A group's pill in red when what it covers failed (a download: its reason is under it).
- (void)markGroup:(NSString *)ident failed:(BOOL)failed;
/// A group's main button moved into its heading, beside its pill, as a row's action is in System Settings.
- (void)putInHeader:(NSButton *)button ofGroup:(NSString *)ident;
/// What its groups' headings say, at a glance (Settings' summarize asks each page made): each page's own, nothing here.
- (void)summarizeGroups;
/// A setting that search or a deep link found on this page (or a group opened), shown: the cards round it opened.
- (void)revealMatch:(NSView *)match;
/// What search finds on the page, in the order it shows it, without the page being made (Search.h): its table's entries, and the
/// names of the items it shows from data. None by default.
+ (settingssearch::Entries)searchEntries;
/// A switch for a row: the mini size every switch in Settings is, so that a row's and a card's are alike; its target the page,
/// `action` called when it changes.
- (NSSwitch *)toggleWithAction:(SEL)action;
/// A question before what can't be taken back (Database's Delete and Restore; each Remove of something you made: an account, a spot
/// source, an application, a pipeline, its source or step, a station profile): an NSAlert as a sheet on the window `control` is in
/// (Settings', or a panel's holding a lent section; nil: Settings'), `message` and `details` its text, `action` the button that does it
/// (first, marked destructive: no Return key), and Cancel (Escape in every language, never the default). `go` runs on the main thread
/// when the action is chosen, nothing on Cancel: it finds what it acts on again, by identity, as things are then. App-modal only with no
/// window.
- (void)ask:(NSString *)message details:(NSString *)details action:(NSString *)action from:(NSView *)control then:(void (^)(void))go;
/// A section lent to its panel (Spot Configuration, Your Station: SectionPanels.mm): its controls moved out into a view of their own,
/// returned (the same view while lent; nil: no such section), and in their place here a line saying where they are, with a button
/// that shows the panel (showSectionPanel:). The page stays the controls' target.
- (NSView *)takeSection:(NSString *)ident;
/// A lent section's controls back in their group here, as its panel closes; the line saying where they were goes.
- (void)returnSection:(NSString *)ident;
/// A button on the section's heading that opens its panel; `tip` is its tooltip and VoiceOver's name for it.
- (void)offerPanel:(NSString *)ident tip:(NSString *)tip;
/// The panel that is this section (the panel table's entry whose section it is), shown.
- (void)showSectionPanel:(NSString *)ident;
/// Set by a page whose observer would have filled it while Settings is off screen (offScreen): Settings keeps its window and pages for
/// the session, and its refresh (each open and deep link) fills a stale page then (fillIfStale).
@property(nonatomic) BOOL stale;
/// Settings' window is closed (not minimised) or not made: a page's observer marks the page stale rather than fill it.
- (BOOL)offScreen;
/// The page filled if it is stale, as Settings' refresh asks of each page made: each page's own (here, only `stale` cleared).
- (void)fillIfStale;
/// Settings' summarize, passed on.
- (void)summarize;
/// Settings' selectCategory:, passed on.
- (void)selectCategory:(NSString *)key;
/// Settings' openGroup:, passed on.
- (void)openGroup:(NSString *)ident;
@end

namespace settingspage {

/// A page of the page table: the sidebar, its heading, the pages' identifiers and labels, and the order search looks in follow from
/// these.
struct Entry {
    NSString *key;     ///< settings.nav.<key>, settings.page.<key>; the settingsPage setting keeps it (stored: never renamed)
    NSString *group;   ///< English, N(): the heading in the sidebar it sits under (the pages of a group are together in the table)
    NSString *title;   ///< English, N(): the sidebar's and the heading's
    NSString *about;   ///< English, N(): the line under the heading; search matches it
    NSString *symbol;  ///< its SF Symbol: 15 pt in the sidebar, 20 pt on the heading's tile
    Class page;        ///< its ADIF…Page, made with initWithSettings:
};
/// The pages, in the sidebar's order (PageTable.mm).
const std::vector<Entry> &all();

/// Another key or name of a page (the Settings plan's R19): a key an earlier build used for a page whose settings another page holds,
/// still reached from a deep link (settingswindow::showSetting), a remembered settingsPage or selectCategory:; and a title the page
/// was shown with, which search finds it by.
struct Alias {
    NSString *key;    ///< the older key ("profiles"); nil when only the title differs
    NSString *page;   ///< the key of the page it leads to ("station")
    NSString *group;  ///< where its settings are on that page, a group's identifier; nil: the page's top
    NSString *title;  ///< English, N(): the title it was shown with, which search finds the page by
};
/// The aliases (PageTable.mm).
const std::vector<Alias> &aliases();
/// The page a key names: a page's own key, or an older one's page (aliases()), as the page table writes it; nil: none.
NSString *pageFor(NSString *key);
/// Where an older key's settings are on its page (its alias's group); nil for a page's own key, or an older one with none.
NSString *groupFor(NSString *key);

}  // namespace settingspage
