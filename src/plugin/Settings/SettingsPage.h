// A Settings page (ADIFSettingsPage, a view controller each page's class extends) and the page table (settingspage::all).
#pragma once

#import <Cocoa/Cocoa.h>

#import "Settings/Search.h"

#include <vector>

@class ADIFSettingsWindow;

// A page of Settings: its view is its sections, top to bottom, with a rule between them. Its groups (sectionGroup's) are its
// own, by identifier, and each group's heading says what is set in it. Settings holds the pages, the sidebar, search and the
// window.
@interface ADIFSettingsPage : NSViewController
@property(nonatomic, weak, readonly) ADIFSettingsWindow *settings;
- (instancetype)initWithSettings:(ADIFSettingsWindow *)settings NS_DESIGNATED_INITIALIZER;
// Made only with its Settings: a page made another way would have no groups to register its sections in.
- (instancetype)initWithNibName:(NSNibName)nibNameOrNil bundle:(NSBundle *)nibBundleOrNil NS_UNAVAILABLE;
- (instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;
- (instancetype)init NS_UNAVAILABLE;
- (NSArray<NSView *> *)sections;  // made once, when its view is: each page's own
// Its groups: registered as its sections are made.
- (void)registerGroup:(NSStackView *)group;
- (NSStackView *)groupNamed:(NSString *)ident;
- (void)say:(NSString *)text ofGroup:(NSString *)ident;            // the summary in a group's heading (hidden when empty)
- (void)markGroup:(NSString *)ident positive:(BOOL)positive;
/// A group's pill in the busy colour while its work (a download) runs.
- (void)markGroup:(NSString *)ident busy:(BOOL)busy;
/// A group's pill in red when what it covers failed (a download: its reason is under it).
- (void)markGroup:(NSString *)ident failed:(BOOL)failed;
- (void)putInHeader:(NSButton *)button ofGroup:(NSString *)ident;
- (void)summarizeGroups;            // what its groups' headings say, at a glance (Settings' summarize asks each page)
- (void)revealMatch:(NSView *)match;  // a setting search or a deep link found on this page (or a group opened), shown: the cards round it opened
/// What search finds on the page, in the order it shows it, without the page being made (Search.h): its table's entries, and the
/// names of the items it shows from data. None by default.
+ (settingssearch::Entries)searchEntries;
- (NSSwitch *)toggleWithAction:(SEL)action;
/// A question before what can't be taken back (Database's Delete and Restore; each Remove of something you made: an account, a spot
/// source, an application, a pipeline, its source or step, a station profile): an NSAlert as a sheet on the window `control` is in
/// (Settings', or a panel's holding a lent section; nil: Settings'), `message` and `details` its text, `action` the button that does it
/// (first, marked destructive: no Return key), and Cancel (Escape in every language, never the default). `go` runs on the main thread
/// when the action is chosen, nothing on Cancel: it finds what it acts on again, by identity, as things are then. App-modal only with no
/// window.
- (void)ask:(NSString *)message details:(NSString *)details action:(NSString *)action from:(NSView *)control then:(void (^)(void))go;
// A section in a panel of its own (Spot Sources, Your Station: SectionPanels.mm): its controls move
// out, in a view of their own (nil: no such section), and its place here says where they are,
// with a button (showSectionPanel:) to show them; back here when the panel closes. `offerPanel`
// puts a button on the section's header that opens its panel.
- (NSView *)takeSection:(NSString *)ident;
- (void)returnSection:(NSString *)ident;
- (void)offerPanel:(NSString *)ident tip:(NSString *)tip;
- (void)showSectionPanel:(NSString *)ident;  // the panel that is this section (the panel table's), shown
// Settings' window kept for the session, with its pages: off screen (closed, not minimised), a page whose observer would fill it
// leaves it stale instead, and Settings' refresh (each open and deep link) fills it then (fillIfStale, each page's own).
@property(nonatomic) BOOL stale;
- (BOOL)offScreen;
- (void)fillIfStale;
// Settings', passed on, so that the pages' code reads as it did.
- (void)summarize;
- (void)selectCategory:(NSString *)key;
- (void)openGroup:(NSString *)ident;
@end

namespace settingspage {

// A page: the sidebar, its heading, the pages' identifiers and labels, and the order search looks in follow from these.
struct Entry {
    NSString *key;     // settings.nav.<key>, settings.page.<key>
    NSString *group;   // English, N(): the heading in the sidebar it sits under (the pages of a group are together in the table)
    NSString *title;   // English, N(): the sidebar's and the heading's
    NSString *about;   // English, N(): the line under the heading; search matches it
    NSString *symbol;  // its SF Symbol: 15 pt in the sidebar, 20 pt on the heading's tile
    Class page;        // its ADIF…Page, made with initWithSettings:
};
const std::vector<Entry> &all();  // in the sidebar's order (PageTable.mm)

/// A page's older key or name (the Settings plan's R19): a page merged into another, or given a new key, is still reached by its old
/// key, from a deep link (settingswindow::showSetting), a remembered settingsPage or selectCategory:; and search finds a page by the
/// title it had.
struct Alias {
    NSString *key;    ///< the old key ("profiles"); nil when only the title changed
    NSString *page;   ///< the page's key now ("station")
    NSString *group;  ///< where its settings are on that page now, a group's identifier; nil: the page's top
    NSString *title;  ///< English, N(): the title it had, which search finds the page by
};
const std::vector<Alias> &aliases();  // PageTable.mm
/// The page a key names: a page's own key, or an old one's page (aliases()), as the page table writes it; nil: none.
NSString *pageFor(NSString *key);
/// Where an old key's settings are on its page now (its alias's group); nil for a page's own key, or an old one with none.
NSString *groupFor(NSString *key);

}  // namespace settingspage
