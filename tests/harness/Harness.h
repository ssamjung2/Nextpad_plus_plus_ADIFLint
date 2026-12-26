// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The host harness's fixture: the simulated Nextpad++ and Scintilla document the plugin is loaded into, the plugin's exports and
// menu, the run's folder and pasteboard, and the helpers every surface's checks share (waits, view finders, windows, Settings,
// snapshots). Every surface's file imports this header; the runner (main.mm) sets the fixture up and tears it down (Fixture/).
//
// Verbose:  ADIFLINT_TEST_VERBOSE=1 prints each passing check too; the modes' variables are in main.mm.
// Never:    the real Keychain (with ADIFLINT_FAKE_LOOKUP_DIR set, accounts and passphrases are kept in memory), the network (the
//           lookup fixtures answer, argv[2]), TQSL's own data (a folder in the run's, ADIFLINT_TEST_TQSL_DIR), the general
//           pasteboard's contents (the run's own pasteboard, ADIFLINT_TEST_PASTEBOARD; only its change count is read).
// See:      CONTRIBUTING.md, "Test".
#pragma once

#include <sys/stat.h>
#include <unistd.h>

#include <functional>
#include <tuple>
#include "NppPluginInterfaceMac.h"
#include "Scintilla.h"

#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include "adif_layout.h"

#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>

#include <dlfcn.h>
#include <algorithm>
#include <cstdlib>
#include <cstdio>
#include <cstring>
#include <map>
#include <set>
#include <string>
#include <vector>

#pragma mark - Checks

/// How many checks failed (gFailures) and how many were made (gChecks) so far; quiet ones (gQuiet) are in neither.
extern int gFailures, gChecks;
/// Whether passing checks are printed too ("ok <file>:<line>: <message>"): ADIFLINT_TEST_VERBOSE set, and not "0".
extern bool gVerbose;
/// Whether checks are neither counted nor printed: while the runner brings about, for a surface run alone, the state an earlier
/// part of another surface would have left (main.mm).
extern bool gQuiet;
/// Whether the part "Surface.part" has run in this run (main.mm): a helper that brings about what an earlier part of another surface
/// leaves does nothing when that part ran.
bool partRan(const char *id);
/// A file's path as a check reports it: the part after tests/harness/ ("InteractiveMap/Spots.mm"), else the path as given.
const char *harnessPath(const char *file);

/// Checks `cond`: counts it, and prints "FAIL <file>:<line>: <message>" when it fails (and "ok …" when verbose). The message is a
/// printf format and its arguments, worked out only when it is printed.
#define CHECK(cond, ...)                                                                \
    do {                                                                                \
        if (gQuiet) {                                                                   \
            (void)(cond);                                                               \
            break;                                                                      \
        }                                                                               \
        ++gChecks;                                                                      \
        bool passed_ = (cond);                                                          \
        if (!passed_) ++gFailures;                                                      \
        if (!passed_ || gVerbose) {                                                     \
            std::printf("%s %s:%d: ", passed_ ? "ok" : "FAIL", harnessPath(__FILE__), __LINE__); \
            std::printf(__VA_ARGS__);                                                   \
            std::printf("\n");                                                          \
        }                                                                               \
    } while (0)

/// Checks that what a block of checks needs is there (a window, a table), as CHECK does, and gives whether it is:
/// `if (NEED(w, "Bulk Edit opens")) { … }`, so the block's checks fail when it is missing instead of passing by not running.
#define NEED(found, ...)                \
    [&] {                               \
        bool found_ = (found);          \
        CHECK(found_, __VA_ARGS__);     \
        return found_;                  \
    }()

#pragma mark - The simulated host and its document

/// The handles Nextpad++ gives the plugin: itself, and its two Scintilla views.
enum : uintptr_t {
    kNpp = 1,       ///< Nextpad++ itself
    kSciMain = 2,   ///< the main Scintilla view
    kSciSecond = 3  ///< the second Scintilla view
};

/// What the simulated Nextpad++ and Scintilla hold: the active document and its path, the caret and selection, the indicators the
/// plugin fills, the call tip, undo, autocompletion, the docking panel, the toolbar, the files asked to open, and any message the
/// host doesn't model (each a failure at the end of the run).
struct Host {
    std::string doc;                      ///< the active document's text (SCI_GETCHARACTERPOINTER)
    bool modified = false;                ///< the document has changes not saved (SCI_GETMODIFY)
    bool readOnly = false;                ///< the document can't be edited (SCI_GETREADONLY)
    std::string path = "/tmp/test.adi";   ///< the active document's path (NPPM_GETFULLCURRENTPATH); "" for none
    std::string configDir;                ///< the plugins' config folder (NPPM_GETPLUGINSCONFIGDIR): the run's folder
    intptr_t pos = 0;                     ///< the caret (SCI_GETCURRENTPOS)
    intptr_t selStart = -1, selEnd = -1;  ///< the selection's ends; -1: an empty selection at the caret
    int indicatorCurrent = 0;             ///< the indicator the plugin fills and clears (SCI_SETINDICATORCURRENT)
    std::map<int, std::vector<std::pair<intptr_t, intptr_t>>> fills;  ///< each indicator's ranges filled, [start, end)
    std::string tip;                      ///< the call tip shown, "" none
    int undoDepth = 0, undoActions = 0;   ///< undo actions open now, and begun in all
    intptr_t targetStart = 0, targetEnd = 0;  ///< the target SCI_REPLACETARGET replaces
    std::map<uintptr_t, intptr_t> dwell;  ///< each Scintilla view's dwell time (SCI_SETMOUSEDWELLTIME)
    std::map<uintptr_t, intptr_t> checks;  ///< each command's tick, by its cmdID (NPPM_SETMENUITEMCHECK)
    // Autocompletion (SCI_AUTOC…).
    bool acActive = false;                ///< the list shows
    char acSeparator = ' ';               ///< the separator between its items
    std::string acList;                   ///< its items
    intptr_t acEntered = 0;               ///< the length of the word typed before it showed
    int acShows = 0, acCancels = 0;       ///< how many times it was shown, and cancelled
    // Nextpad++'s docking manager (NPPM_DMM_…).
    /// NPPM_DMM_REGISTERPANEL answered: a host before Nextpad++ 1.0.3 has none (the Record Panel then has a window of its own).
    bool docksPanels = true;
    NSView *panelView = nil;              ///< the view the plugin registered as a docking panel
    NSWindow *panelWindow = nil;          ///< the window that shows it (NPPM_DMM_SHOWPANEL)
    std::vector<std::pair<uintptr_t, std::string>> toolbar;  ///< NPPM_ADDTOOLBARICON_FORDARKMODE: command, icon hint
    std::vector<std::string> opened;      ///< NPPM_DOOPEN requests
    std::vector<std::string> openFiles;   ///< what NPPM_GETOPENFILENAMES lists besides the active document
    intptr_t bufferId = 1;                ///< NPPM_GETCURRENTBUFFERID: the active document's (a test may open another)
    int view = 0;                         ///< NPPM_GETCURRENTSCINTILLA: the view the user is in (1: the second; both show doc)
    std::vector<uint32_t> unknown;        ///< the messages the host doesn't model, each a failure at the end of the run
};
/// The host the plugin is loaded into (one per run).
extern Host H;

/// Nextpad++'s and Scintilla's messages as the plugin sends them, answered from H; a message not modelled is noted in H.unknown.
intptr_t sendMessage(uintptr_t handle, uint32_t msg, uintptr_t w, intptr_t l);
/// The plugin's beNotified export, resolved when it loads.
extern PBENOTIFIED gNotify;
/// A notification (NPPN_… or SCN_…) sent to the plugin as Nextpad++ would, with the fields its code uses.
void notify(unsigned code, int ch = 0, intptr_t position = 0, int modType = 0, int updated = 0, const char *text = nullptr);
/// The whole text replaced, told as Scintilla tells it: all that was there deleted, then `text` inserted, each with its length (as
/// a file put in the editor's text, not the user's typing). Places the plugin keeps in the text move with it, as in Nextpad++, where a
/// bare SCN_MODIFIED at 0 would leave them pointing into the new text.
void replaceDocument(const std::string &text);
/// One character typed at the caret as Scintilla would: inserted, then SCN_MODIFIED and SCN_CHARADDED.
void type(char c);
/// Each character of `s` typed, with a moment between.
void typeString(const char *s);
/// Whether the plugin filled `indicator` at `pos`.
bool filledAt(int indicator, intptr_t pos);
/// How many ranges the plugin filled with `indicator`.
size_t countFills(int indicator);
/// Whether the autocompletion list shown has `item`.
bool listHas(const char *item);

#pragma mark - The plugin, its menu and the folder of the run

/// The run's own folder (a new one under the temporary folder): the plugins' config folder, where ADIFLint.ini is written. Removed at
/// the end of the run.
extern NSString *tmp;
/// The stand-in TQSL's data folder in the run's folder (ADIFLINT_TEST_TQSL_DIR), never the developer's own.
extern NSString *tqslDir;
/// The harness's arguments: argv[1] the plugin, argv[2] the lookup fixtures' folder (ADIFLINT_FAKE_LOOKUP_DIR, which a check that
/// points the stand-in network elsewhere puts back to argv[2]).
extern char **argv;
/// The plugin's menu entries as getFuncsArray gives them (separators included).
extern FuncItem *items;
/// How many menu entries there are in `items`.
extern int n;
/// The plugin's menu entries by name.
extern std::map<std::string, FuncItem *> byName;
/// The ADIF Lint menu as the host shows it (the plugin builds its sections into it at NPPN_READY).
extern NSMenu *pluginMenu;
/// The plugin's messageProc export, resolved when it loads.
extern PMESSAGEPROC gMessageProc;
/// Where the CALL tag is in the document the plugin starts with (its length wrong, the run's first error).
extern intptr_t callTag;

/// Loads the plugin as Nextpad++ does, into a new run folder seeded by `seedIni` (a mode's ini, or none), and sends NPPN_READY as a
/// first run: the fixture's own checks (its exports, name and menu entries; the overlap check catching an overlap). False if it
/// can't go on (the plugin didn't load).
bool setUp(void (*seedIni)());
/// The end of a run: NPPN_SHUTDOWN, a failure for each message the host doesn't model, the general pasteboard untouched, the run's
/// folder removed, and the count printed. The exit status: 1 if any check failed.
int tearDown();

/// Runs the menu command `name` as its menu item does (a check that it exists).
void runItem(const char *name);
/// runItem() by the command's English title, in the language the run shows (the language report's table; the English without one).
void runItemShown(const char *english);
/// Runs the menu command `name` as a person gets there: a command the Import, Export, Upload and Enrich windows took over opens its
/// family's window and switches its popup (Uploads & Confirmations: the service's row, then Upload...); any other, its menu item.
void run(const char *name);
/// Check Log's headline: "No problems found." or the counts (the window opened and closed again).
std::string checkLogHeadline();
/// Whether Check Log finds no errors; its headline in `h`.
bool noErrors(std::string *h);
/// Whether Check Log finds no errors and no warnings; its headline in `h`.
bool noWarnings(std::string *h);

#pragma mark - Waits and timers

/// The run loop run for `seconds`: for what the plugin does after a fixed time of its own.
void pump(double seconds);
/// Runs the run loop until `arrived` holds or `seconds` have passed, and says which: for what comes when it comes (a fixture's answer
/// through the network's stand-ins, a timer, the window server), so a slow run waits longer instead of checking too soon. At the time
/// limit the check after it fails, as it would have after a fixed wait.
bool waitUntil(const std::function<bool()> &arrived, double seconds = 15);
/// Waits until what the plugin queued on the main queue for up to `seconds` from now has run (a marker queued then has).
bool queuedAfter(double seconds, double limit = 15);
/// How many times the plugin has said it checked the document again (ADIFDocumentChanged), counted from watchDocument().
extern int gDocChecks;
/// Starts counting the plugin's checks of the document, for documentFollowed (once, before the plugin loads).
void watchDocument();
/// Waits until the panels and tools that follow the document (the Log Table, the log tools, Spots) have followed a
/// check made after `since` (gDocChecks before the change).
bool documentFollowed(int since, double limit = 15);
/// The timers made while captureTimers is on: gTimersMade, those +[NSTimer timerWithTimeInterval:repeats:block:] makes (ui::every's,
/// in the common modes); gScheduledMade, those +scheduledTimerWithTimeInterval:repeats:block: makes (the Map's sun minute and
/// beacons, the spot feeds', NOAA SWPC's).
extern NSMutableArray<NSTimer *> *gTimersMade, *gScheduledMade;
/// Starts (the lists emptied) or stops capturing the timers the plugin makes, so a check can fire a panel's own timer.
void captureTimers(bool on);
/// Waits for Check Log's status line (three lines) to say `needle`, up to `seconds`.
void waitForStatus(NSWindow *w, NSString *needle, double seconds);

#pragma mark - The clipboard

/// The run's own pasteboard: named in ADIFLINT_TEST_PASTEBOARD before the plugin loads, so every copy and paste the plugin makes goes
/// there (Foundation/Clipboard.h). The harness reads and seeds only this one.
extern NSPasteboard *gClipboard;
/// Makes the run's pasteboard and notes the general pasteboard's change count (never what it holds). Before the plugin loads.
void ownClipboard();
/// The check, at the end of every run, that the general pasteboard's change count is as it was at the start; releases the run's
/// pasteboard. A copy made in another app while the run goes on fails it too.
void clipboardUntouched();

#pragma mark - Views

/// The first table in `v` (v itself, or a descendant).
NSTableView *findTable(NSView *v);
/// The first larger, non-editable label among `v`'s subviews (a panel's title), "" none.
NSString *findTitle(NSView *v);
/// The text of a table's cell, as its delegate makes it ("" if it isn't a label).
NSString *cell(NSTableView *t, NSInteger row, NSString *column);
/// The first grid view in `v`.
NSGridView *findGrid(NSView *v);
/// The first button in `v` titled `title`.
NSButton *findButton(NSView *v, NSString *title);
/// The wrapping label (four lines) among `v`'s subviews: a window's summary under its grid.
NSTextField *summaryLabel(NSView *v);
/// Every view in `v` (v included) of class `cls`, added to `out` in order.
void collect(NSView *v, Class cls, NSMutableArray *out);
/// The view in `v` (v included) with that identifier.
NSView *viewWithIdentifier(NSView *v, NSString *ident);
/// A window's toolbar item with that identifier, as viewWithIdentifier finds a view: an item of its toolbar, or a button of a group
/// of them (a group's subitem); nil when it has none. Its group and its place there in `group` and `index`, when asked.
NSToolbarItem *toolbarItem(NSWindow *w, NSString *ident, NSToolbarItemGroup **group = nullptr, NSInteger *index = nullptr);
/// A window's toolbar button clicked, by its identifier, as a person clicks it: a group's button through the control the toolbar draws
/// (its segment, an accessibility checkbox named by the button's label, pressed), else (the group not drawn: the window hidden, or the
/// group in the overflow menu) as AppKit's click does, the button turned over and the group's action sent; an item of its own, its
/// action sent. Whether the item was there.
bool clickToolbarItem(NSWindow *w, NSString *ident);
/// A window's toolbar overflow menu (AppKit's "more toolbar items" button, drawn while an item doesn't fit) opened as VoiceOver opens it
/// and closed again at once: each of its items' titles, a submenu's items after its item's (" > ", each "|" apart, titled as they
/// would be when it opens). Empty when the window has no such button now, or nothing opened.
std::vector<std::string> toolbarOverflow(NSWindow *w);
/// The toolbar the Map's controls are in: its own window's, or the one window's in the World Map view; nil in a frame, whose row has them.
NSToolbar *toolbarOfMap();
/// The Interactive Map's control with that identifier, wherever it is: in its content (the filter bar, the panes, a frame's row), in
/// the toolbar its controls are in (an item's view, or the search item's field), in sight or in the overflow menu. Nil: none, or the
/// Map not made.
NSView *mapControl(NSString *ident);
/// A control in the one window's toolbar (the Activation view's: activation.toolbar.mode, activation.toolbar.switches…), its item's
/// view or a view in it: nil while the window shows the World Map view (the Map's toolbar), or has no such item.
NSView *consoleControl(NSString *ident);
/// The Map's More menu as it is when it opens (its delegate told): its toolbar's More (toolbarOfMap), or in a console frame the row's;
/// its item with that identifier, in it or a submenu (a submenu's items as they are when it opens too). Nil: none.
NSMenuItem *moreItem(NSString *ident);
/// More's item with that identifier chosen, as a click does; whether it was there.
bool chooseMore(NSString *ident);
/// The popup offering `item` (a window can have several).
NSPopUpButton *findPopupWith(NSView *v, NSString *item);
/// The first popup in `v`.
NSPopUpButton *findPopup(NSView *v);
/// The switch in the row of the setting named `title` (a toggle row: its name, then its switch).
NSSwitch *toggleBeside(NSView *v, NSString *title);
/// The ? beside a card's explanation (its details are in a popover).
NSButton *infoButtonIn(NSView *v);
/// A visible label containing `text` (not a table's cell, nor the Map's contact title), or nil.
NSString *labelContaining(NSView *v, NSString *text);
/// The text of the status label among `v`'s subviews that wraps to `lines` lines, "" none.
NSString *labelWithLines(NSView *v, NSInteger lines);
/// A review table's rows as "record CALL FIELD=value" strings.
std::vector<std::string> reviewRows(NSTableView *t);
/// Whether `rows` has `row`.
bool hasRow(const std::vector<std::string> &rows, const std::string &row);
/// A view's area in window coordinates, clipped by the scroll views it is in (rows scrolled out of sight are hidden, not overlapping).
NSRect visibleInWindow(NSView *v);
/// Overlapping controls are the symptom of a broken layout: how many pairs of controls in `root` intersect (each pair printed under
/// ADIFLINT_DEBUG_OVERLAPS).
int overlaps(NSView *root);
/// The row of a table whose "name" column says `name`, -1 none.
NSInteger tableRowNamed(NSTableView *t, NSString *name);
/// Whether `v` has `x`.
bool contains(const std::vector<std::string> &v, const char *x);
/// A string's text, "" for nil (a view or label a lookup didn't find): a nil NSString's UTF8String made into a std::string would crash
/// the run, not fail a check.
inline std::string str(NSString *s) { return s.UTF8String ?: ""; }

/// What a drag destination is told of a drag in progress: where the pointer is (in the window) and what is on the pasteboard. The
/// real NSDraggingInfo comes only from a mouse drag the window server tracks.
@interface FakeDrag : NSObject
/// Where the pointer is, in the window.
@property NSPoint draggingLocation;
/// What is dragged.
@property(strong) NSPasteboard *draggingPasteboard;
@end

#pragma mark - Windows and panels

/// The window titled `title` (shown or not).
NSWindow *windowTitled(NSString *title);
/// The window with that identifier ("map.window", "console.window"…).
NSWindow *windowIdentified(NSString *ident);
/// A panel's view controller while the console holds it (PanelHost.h): a child of the console window's, titled as its panel is. Its
/// own window then has no content and says it is hidden, so a check asks the panel, not the window. Nil while the panel is in
/// its own window, or for a window that is no panel's.
NSViewController *panelController(NSWindow *w);
/// A panel's view, asked of the panel: its view controller's while the console holds it (behind a tab too), else its window's content.
NSView *panelView(NSWindow *w);
/// Whether a panel shows, asked of the panel: the console's window while the console holds it, else its own window's.
bool panelShown(NSWindow *w);
/// The console's window, while the console holds the panel of `w` (its view controller's parent's window); else nil.
NSWindow *consoleOf(NSWindow *w);
/// An action of the ⋯ menu ("frame.actions.close"…) of the console's frame in which the panel of `w` shows, as a person chooses it:
/// false when it shows in no frame, or the action is off.
bool frameAction(NSWindow *w, NSString *action);
/// A command of the Log Table's menus ("log", "import", "export", "tools"; an item's identifier, "log.tools.bulk"…) for the table in
/// `pane`, as a person chooses it: from its window's toolbar (the Logbook view's, or its own window's), else from its console frame's
/// ⋯ menu. False when the menu or an enabled item isn't there.
bool logbookCommand(NSView *pane, NSString *menu, NSString *item);
/// The same item, filled as its menu opens, to read (its title, whether it is enabled); nil when it isn't there.
NSMenuItem *logbookItem(NSView *pane, NSString *menu, NSString *item);
/// A panel moved from its console frame into a window of its own (its frame's ⋯ ▸ Open in New Window), the console's layout as it
/// was: false when it isn't in one after.
bool openInNewWindow(NSWindow *w);
/// A panel shown from the Panels menu, by its id, as a person would, unless it shows already: in its place in the one window when that
/// is open and has one, else in its own window.
void openPanel(NSString *panel);
/// A panel shown from the Panels menu ("clocks", "contactmap"…) as a person would, unless it shows already; then its window, nil if it
/// doesn't show.
NSWindow *showPanel(NSString *panel, NSString *title);
/// The window the plugin is told is key, while given (nil: AppKit's own answer). The harness's application is never active, so it
/// has no key window; the console finds the field being typed in in the key window.
void keyWindowIs(NSWindow *w);
/// The window last asked to come in front as the key window (makeKeyAndOrderFront:), since watchFront(): the harness's application is
/// never active, so no window becomes key, and the window server's order depends on what else is on the screen.
extern __weak NSWindow *gAskedFront;
/// Starts noting (or notes afresh) the window asked to come in front.
void watchFront();

#pragma mark - New QSO and QSO Details

/// New QSO's window (titled "QSO").
NSWindow *qsoWindow();
/// New QSO's control for a field, by its row's name (asked of the panel: in the console its window has none).
NSTextField *qsoControl(NSWindow *w, NSString *name);
/// New QSO's rows by their names, in order.
std::vector<std::string> qsoRowNames(NSWindow *w);
/// New QSO's "Look up:" row (its label and popup).
NSStackView *lookupRow(NSWindow *w);
/// A lookup's facts, "Name: fact" each, " | " between: New QSO's (`qso.facts`), or QSO Details' (`qsodetails.facts`); "(no lookup
/// facts)" when there is no such grid.
std::string lookupInfo(NSWindow *w, NSString *grid = @"qso.facts");
/// The lookup's facts, where they are now: QSO Details (opened from the Panels menu when it isn't; it works them out while open);
/// "(no QSO Details)" when it doesn't show.
std::string detailsFacts();
/// What the plugin last said to VoiceOver as an announcement (ui::announce, reached through the runtime: +[ADIFToolPane
/// lastAnnouncedForTests]); "(no record)" when it keeps none.
std::string lastAnnounced();

#pragma mark - Settings

/// An account's card in the Accounts list: its username and password fields, its status pill and its title.
struct SettingsRow {
    NSTextField *user = nil;          ///< its username field (account.user)
    NSSecureTextField *secret = nil;  ///< its password field (account.secret)
    NSTextField *pill = nil;          ///< its status pill, in its heading (account.pill)
    NSTextField *title = nil;         ///< its title (account.title)
    NSView *box = nil;                ///< the card itself; nil when there is none
};
/// Settings' window, once made (nil before).
NSWindow *settingsWindow();
/// Settings done with: its window closed.
void doneWithSettings();
/// Settings' window object (its search field's target, ADIFSettingsWindow), nil before it is made.
id settingsObject();
/// A page made as Settings makes one the first time it is needed (none is made before), the page shown left as it was: its view.
NSView *madeSettingsPage(NSString *key);
/// The same as doneWithSettings.
void closeSettings();
/// The page Settings shows ("station", "map-display"…), nil before it is made.
NSString *settingsPageShown();
/// A Settings page shown, as a click on its name in the sidebar does (its row selected).
void showSettingsPage(NSString *key);
/// Settings' sidebar (settings.sidebar: a source list of the pages), nil before Settings is made.
NSOutlineView *settingsSidebar();
/// The page chosen in the sidebar (its selected row's key), nil when none.
NSString *settingsPageChosen();
/// The pages' keys in the sidebar's order, its rows top to bottom (group headings left out).
NSArray<NSString *> *settingsSidebarPages();
/// A page's row in the sidebar (settings.nav.<key>, the row's cell), made if it isn't; nil when the sidebar has none.
NSTableCellView *settingsNavRow(NSString *key);
/// A setting's row (settingRow's ADIFSettingRow) that a view is in: itself, or the nearest view round it that is one; nil: none.
NSStackView *settingRowOf(NSView *view);
/// A setting's row's name; nil when `row` isn't one.
NSTextField *settingRowName(NSStackView *row);
/// A setting's row's note, under its name; nil when `row` isn't one.
NSTextField *settingRowNote(NSStackView *row);
/// Settings as the Map's Map Display... leaves it (watchFront() called before the click): asked in front as the key window, at Map
/// Display alone, chosen in the sidebar and named in the heading, the keyboard on its palette popup. What it shows, in `said`.
bool settingsAtMapDisplay(std::string *said);
/// ADIFLint.ini's text now, in the folder `dir` (nil: the run's own), "" when there is none: the harness's one reader of it.
std::string ini(NSString *dir = nil);
/// A setting as ADIFLint.ini in `dir` (nil: the run's own) has it now, read as the plugin reads the file (adif_settings.h's parse),
/// "" none.
std::string iniValue(const std::string &key, NSString *dir = nil);
/// The ini's mapStyleGroupsOpen (a stored key), where 1.10.0 and earlier kept which of Map Appearance's cards were open: reserved,
/// never written, as Map Display's groups are always open.
std::string mapDisplayGroupsOpen(NSString *dir);
/// The sidebar's page that holds a settings group ("settings.station", "settings.account.qrz-xml"…) chosen; a dataset's in parts on
/// Reference Data (park outlines, Map Detail's regions) with its parts shown, as its Manage... shows them.
void openSettingsGroup(NSWindow *w, NSString *ident);
/// An account's card by its identifier ("settings.account.qrz-xml"; "settings.account.qrz-logbook.W1AW" for a log's), in Settings'
/// list or in Add Account's sheet (".new" for the one being set up).
SettingsRow accountRow(NSWindow *w, NSString *ident);
/// The integration catalog's id for each of the plugin's sources (Lookup.h's ADIFSource; data/integrations/catalog.json).
NSString *integrationId(NSInteger source);
/// A source's account card (accountRow by its catalog id).
SettingsRow settingsRow(NSWindow *w, NSInteger source);
/// An account's card opened, as a click on its disclosure triangle does, if it is closed.
void openAccount(const SettingsRow &r);
/// How askInSheet's question came.
struct SheetAsked {
    bool ok = false;   ///< a sheet on `w`, its action destructive, Cancel there and not the default
    std::string said;  ///< what came: "a sheet, Delete destructive, Cancel not the default", or "app-modal", "nothing asked"
};
/// A question Settings asks before what can't be taken back (Database's Delete and Restore, Sync's Remove Pipeline), asked by its button
/// on `page` and answered by `answer`'s (the action's title, or Cancel): `ok` when it came as a sheet on `w`, its action marked
/// destructive and Cancel not the default (HIG, Alerts); what it was, in `said`. App-modal, it is closed unanswered and said so.
SheetAsked askInSheet(NSWindow *w, NSView *page, NSString *button, NSString *answer);
/// A question one of Settings' Removes asks (the base page's ask:), as it came and as it was answered.
struct SheetQuestion {
    bool shown = false;  ///< a sheet on the window, not an app-modal alert
    bool ok = false;     ///< shown, its action titled as asked and marked destructive, Cancel there, answering Escape, not the default
    std::string message, details;  ///< the alert's message (its bold text) and its informative text
    std::string said;  ///< "a sheet, Remove destructive, Cancel not the default" (askInSheet's words), or what came instead
};
/// `button` pressed (its own window `w`, or the one given: Settings', a panel's), a sheet waited for on `w`, then answered with
/// `answer` (`action`'s title, or Cancel; nil: left up, for a check that changes the list while it is). An app-modal alert instead is
/// closed unanswered (nothing done) and said so, rather than holding the run.
SheetQuestion askedBy(NSButton *button, NSString *action, NSString *answer, NSWindow *w = nil);
/// The sheet up on `w` (asked by an earlier askedBy, or queued behind one) waited for, read and answered with `answer`.
SheetQuestion answerSheet(NSWindow *w, NSString *action, NSString *answer);
/// A Settings section's panel ("spotsources", "station": the section lent to a window of its own), opened from the Panels menu as a
/// person opens it and waited for: its window (settings.panel.<panel>), nil when none came.
NSWindow *openSectionPanel(NSString *panel);
/// The station profiles file's records (ADIFLint-profiles.adi in the run's folder), in its order: a line each after its header.
std::vector<std::string> profileRecords();
/// A profile record's name (its APP_ADIFLINT_PROFILE); "" when it has none.
std::string profileNameOf(const std::string &record);
/// The station profiles' names, in the file's order, joined by ", ".
std::string profileNames();
/// A row of buttons in Settings (its page, its buttons in order; the Manage... that shows them, or the card they are in, opened first).
struct SettingsButtonRow {
    NSString *page;                ///< the page's key
    NSArray<NSString *> *buttons;  ///< the buttons' identifiers, in order
    NSString *manage = nil;        ///< the Manage... button that shows them, clicked first and again after; nil: none
    NSString *card = nil;          ///< the card they are in, opened first and put back after; nil: none
};
/// Each row of buttons at its group's (or card's) trailing edge: its last button's right edge on the body's, the others close up to it
/// on its left, each line of a row that wraps the same. What isn't so ("" none); the rows, in `seen`.
std::string buttonRowsUnlike(NSWindow *w, const std::vector<SettingsButtonRow> &rows, std::string *seen);
/// Each setting's control under `page` in Settings' row (settingRow): a 13-point medium name, a 12-point secondary note, the control
/// trailing, popups, fields and segments 260 points, switches mini; a card's heading's controls left out. What isn't so ("" none).
std::string settingRowsUnlike(NSView *page);
/// The cards' switches on Settings' pages of cards (`pages`: accounts, spot-sources, applications, sync): each a row of its card's body
/// (settingRow), named as its card, VoiceOver's name for it the row's, its action wired; none in a card's heading; the card's heading
/// saying Off (its pill, or the line under its name) while the switch is off, and not while it is on. Each page's count
/// added to `seen` ("; accounts: 17 cards' switches"), what isn't so to `off`.
void cardSwitchesUnlike(NSArray<NSString *> *pages, std::string *seen, std::string *off);
/// A reorderable list of Settings' cards (Accounts', Spot Sources', Applications': an ADIFCardColumn) moved without a pointer, each
/// card's title found by `titleIdent` ("account.title", "source.title"): the heading's menu at each end (Move Up, Move Down, Move to Top,
/// Move to Bottom, each off at its end; no keys shown), VoiceOver's actions on the card only (those it can make; none on its grip or
/// heading), the heading taking the keyboard, Option-Down and Option-Up, each move's position said; the stored order after a key move
/// (`stored()`) the one a drag to the same place writes; then Move to Bottom and VoiceOver's Move to Top. The list and its stored order
/// left as found. What isn't so, returned ("" none); what was done, in `said`.
std::string cardMovesUnlike(NSWindow *w, NSStackView *list, NSString *titleIdent, std::function<std::string()> stored, std::string *said);

/// The page Settings showed before Map Display... showed it, put back by closeMapDisplay; nil when none is kept.
extern NSString *mapDisplayPageWas;
/// Whether Settings was open before Map Display... showed it (closeMapDisplay closes it if not).
extern bool mapDisplaySettingsWasOpen;
/// Settings' window, where Map Display is.
NSWindow *mapDisplayWindow();
/// Map Display's page, shown by the Map's More menu, its Map Display... (map.display.open; the page Settings showed before, and
/// whether it was open, noted first); nil if it doesn't show.
NSView *mapDisplayPage();
/// Settings put back as it was before Map Display... showed it: its page, and closed unless it was open.
void closeMapDisplay();
/// A Map Display control by its name (settings.mapdisplay.<name>: a popup, or a switch), the page shown first.
NSControl *mapDisplayControl(NSString *name);
/// A Map Display popup set to `title`, as a person chooses it; whether it then says so.
bool mapDisplayPick(NSString *name, NSString *title);
/// A Map Display switch turned on or off, as a click turns it; whether it then is.
bool mapDisplaySet(NSString *name, bool on);
/// A Map Display group's summary (its heading's pill), as the page shows it now; nil if the group has none.
NSString *groupSummary(NSView *page, NSString *g);
/// Whether every Map Display group is open with its summary its popups' choices (" · " between), as the page shows them now; what each
/// says, in `said`.
bool groupsSaid(NSView *page, std::string *said);

#pragma mark - Pictures and colours

/// With ADIFLINT_SNAPSHOT_DIR set, a window saved there as `name`.png (dark appearance, like the user's setup), its panel's view (in
/// the console its window has no content), so its layout can be looked at without the real editor.
void snapshot(NSWindow *w, const char *name);
/// A view saved as a PNG under ADIFLINT_SNAPSHOT_DIR, all of it (scrolled out of sight or not), in its window's appearance.
void snapshotView(NSView *v, const char *name);
/// A view as drawn (it and its descendants, displayRectIgnoringOpacity:inContext:) into a bitmap in sRGB, `scale` pixels a point, so
/// its bytes are the colours drawn, unconverted. (bitmapImageRepForCachingDisplayInRect: gives a bitmap in the screen's profile, and
/// colorAtX:y: converts again, so 0C1D12 drawn reads as 132618.)
NSBitmapImageRep *drawnImage(NSView *v, CGFloat scale = 1);
/// The colour drawn at `at` (in `v`'s coordinates, as drawnImage(v) drew it into `rep`), read from its bytes; nil outside it or where
/// nothing opaque is drawn.
NSColor *drawnColour(NSBitmapImageRep *rep, NSView *v, NSPoint at);
/// A pixel of a drawnImage (its rows from the top), read from its bytes; nil outside it or where nothing opaque is drawn.
NSColor *drawnPixel(NSBitmapImageRep *rep, NSInteger x, NSInteger y);
/// A state as it shows (a capability pill's, a Sync Activity source's): the mark drawn for it, and what VoiceOver says of it.
struct StateLook {
    std::string state;  ///< the state, as a check names it: "ready", "hearing"...
    NSImage *mark;      ///< the symbol drawn for it
    std::string said;   ///< what VoiceOver says: the element's label and value
    std::string words;  ///< the words `said` must hold
};
/// What keeps states from telling apart without their colour (as under Night Mode, where every window is red): each pair whose marks
/// have one shape ("ready = in use": the marks' alpha, fitted into 32 by 32 pixels, differing in fewer than 12), and each state whose
/// words VoiceOver lacks ("off: says \"Upload\""). Empty when each state has a shape of its own and says itself.
std::string statesUnlike(const std::vector<StateLook> &looks);
/// Whether two marks have one shape (as statesUnlike compares them).
bool shapedAlike(NSImage *a, NSImage *b);
/// What VoiceOver says of a view: its accessibility label and value, "Upload, in use".
std::string voiceOverSays(NSView *v);

#pragma mark - Logs and dates

/// Today's date in UTC, as ADIF writes it (YYYYMMDD).
std::string utcDate();
/// A sample log for the documentation's screenshots: a few hundred QSOs with stations in cities worldwide (approximate places),
/// generated calls, bands, modes and confirmations from a fixed seed so the pictures don't change from run to run. No real log.
std::string demoLog();
/// Whether the document has `s`.
bool has(const std::string &s);
/// A table's rows, -1 with no table.
long tableRows(NSTableView *t);
/// A window's status line (the label wrapping to four lines).
std::string status(NSWindow *w);
/// A review window's "Apply N Change(s)" pressed (a check that it is there).
void applyAll(NSWindow *ew, size_t n);

#pragma mark - Messages other programs send, and files

/// A UDP datagram sent to a loopback port, as WSJT-X, N1MM or GridTracker would send it.
void sendUdp(int port, const std::string &bytes);
/// A report a program sends over and over (a radio's frequency and mode) sent to a loopback port until `seen` holds, again each half
/// second up to `seconds`: a listener restarting (after a Save) is closed for a turn or more of the run loop, and a datagram sent then is
/// lost. Whether it was seen.
bool sendUdpUntil(int port, const std::string &bytes, const std::function<bool()> &seen, double seconds = 15);
/// A TCP connection to a loopback port, `bytes` sent and closed; whether they were.
bool sendTcp(int port, const std::string &bytes);
/// WSJT-X's NetworkMessage.hpp layout: `v` big endian in `n` bytes, appended to `o`.
void bigEndian(std::string &o, uint64_t v, int n);
/// A QString as WSJT-X sends it: its length, then its UTF-8 bytes.
std::string qString(const std::string &s);
/// A WSJT-X message's header for message `type`, from the id "WSJT-X".
std::string wsjtxMessage(uint32_t type);
/// A QDateTime as WSJT-X sends it: 2026-10-09 (Julian day 2461323) at `ms` after midnight, UTC.
std::string qDateTime(uint32_t ms);
/// WSJT-X's QSO Logged message (5) for `call` in `mode` on `hz`, on at `onMs` and off a minute later.
std::string wsjtxQsoLogged(const std::string &call, const std::string &mode, uint64_t hz, uint32_t onMs);
/// A file's bytes, "" if it can't be read.
std::string fileText(const std::string &path);
