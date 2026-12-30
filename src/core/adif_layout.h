// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// What shows where: the arrangement of ADIF Lint's panels as plain data. The one window's console is a split tree of rows and
// columns whose leaves are stacks of panels, shown as tabs (one panel: no tab bar); other panels sit in windows of their
// own; each panel's panes are shown or hidden. Panels are named by id, never by window. An arrangement is written and read
// as versioned JSON (Versions); every change returns a tidied copy. Presets are named arrangements.
//
// Identifiers: the panel ids (kMap…), the presets' ids and the Map's pane ids, kept in settings and layouts: never renamed.
// Settings:    layoutPreset, layoutItemsV3, mapSidebar, mapList and mapSelected, read once by migrate (earlier versions').
// See:         docs/design/WINDOWING_ARCHITECTURE.md.
#pragma once

#include <array>
#include <functional>
#include <map>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace adif::json {
struct Value;
}  // namespace adif::json

namespace adif::layout {

/// The version this build writes: every arrangement, and each list of them, is written with it ("v").
constexpr int kVersion = 1;

// MARK: - Panels

// The panels, by id: kept in settings and layouts, never renamed.
/// The Interactive Map.
inline constexpr const char *kMap = "map";
/// The Log Table.
inline constexpr const char *kLogTable = "logtable";
/// The QSO panel (New QSO).
inline constexpr const char *kNewQso = "newqso";
/// The Spots panel.
inline constexpr const char *kSpots = "spots";
/// The Static Map (its stored id, "contactmap", from its name in earlier versions).
inline constexpr const char *kStaticMap = "contactmap";
/// QSO Details.
inline constexpr const char *kQsoDetails = "qsodetails";
/// Reserved: Map Appearance's id, an operating panel in earlier versions and Settings' Map Display page in this one. A
/// layout naming it reads, and drops it (it is in no knownPanels()); never to be used again.
inline constexpr const char *kMapAppearance = "mapstyle";
/// “Elmer” Operating Aids.
inline constexpr const char *kAids = "aids";
/// Spot Configuration: Settings' Spots section as a panel.
inline constexpr const char *kSpotSources = "spotsources";
/// Your Station: Settings' Your Station section as a panel.
inline constexpr const char *kStation = "station";
/// Clocks: a clock for each time zone you choose.
inline constexpr const char *kClocks = "clocks";
/// Sync Activity: what the applications sent, and where it went.
inline constexpr const char *kActivity = "activity";
/// The panels a layout may hold, in the order the one window opens, arranges and gives them back (its order decides
/// what a refused Start Logging leaves: Console.mm, inOrder()); a new panel goes at the end.
const std::vector<std::string> &knownPanels();

// MARK: - Arrangements

/// A part of the console: a stack of panels shown as tabs, or a split of parts in a row or a column.
struct Node {
    /// A stack of tabs; parts side by side; parts one over another.
    enum class Kind { Stack, Row, Column };
    Kind kind = Kind::Stack;          ///< What it is.
    double share = 0;                 ///< Of its parent split; 0: by what it needs (when any sibling has none).
    std::vector<Node> children;       ///< Row (side by side), Column (one over another).
    std::vector<std::string> panels;  ///< Stack: its tabs, in order.
    size_t front = 0;                 ///< Stack: the tab in front.
};
/// A stack of these panels as tabs.
Node stack(std::vector<std::string> panels, double share = 0, size_t front = 0);
/// These parts side by side.
Node row(std::vector<Node> children, double share = 0);
/// These parts one over another.
Node column(std::vector<Node> children, double share = 0);

/// A window's frame, in AppKit's screen coordinates (y upwards); all 0: where its window opens by itself.
struct Frame {
    double x = 0, y = 0, w = 0, h = 0;  ///< Its origin and size.
};

/// Where a panel is in the console, so that it can go back there once closed: a tab in the stack of `beside` (at
/// `tabAt`); or a frame of its own beside the part of the console holding `next`, with its share of that split.
struct Place {
    bool tab = false;                    ///< A tab, else a frame of its own.
    std::string beside;                  ///< Tab: a panel of its stack.
    size_t tabAt = 0;                    ///< Tab: its place among the stack's tabs.
    std::vector<std::string> next;       ///< Frame: the panels of the part it was beside.
    Node::Kind split = Node::Kind::Row;  ///< Frame: the kind of split it was in.
    bool before = false;                 ///< Frame: before that part (left of it in a row, above it in a column).
    double share = 0;                    ///< Frame: its share of the split; 0 none.
};

/// What shows where.
struct Arrangement {
    Node console;                                              ///< An empty stack: nothing in the console.
    std::map<std::string, Frame> windows;                      ///< The panels in windows of their own.
    std::map<std::string, std::map<std::string, bool>> panes;  ///< Panel to pane to shown ("map" to "sidebar").
    std::map<std::string, Place> closed;                       ///< The panels closed from the console: where they were.
    /// Where each panel's own window was left while this arrangement was in force, whether the panel shows there now, in the
    /// console or nowhere: only a place and a size, never a panel shown (shown() doesn't read it; `windows` is the panels
    /// that show so). Beside `windows` because earlier builds of version 1 take every panel there as shown, and drop its
    /// place in `closed`; a member they don't know they ignore.
    std::map<std::string, Frame> frames;
};

/// The same tree, shares compared to within 1e-9.
bool operator==(const Node &a, const Node &b);
/// The same frame, to within 1e-9.
bool operator==(const Frame &a, const Frame &b);
/// The same place.
bool operator==(const Place &a, const Place &b);
/// The same arrangement: console, windows, panes, closed panels and frames.
bool operator==(const Arrangement &a, const Arrangement &b);
/// Not the same arrangement.
inline bool operator!=(const Arrangement &a, const Arrangement &b) { return !(a == b); }

/// Every panel shown: the console's tabs in order (left to right, top to bottom), then the windows'.
std::vector<std::string> shown(const Arrangement &a);
/// The panel shows, in the console or a window of its own.
bool shows(const Arrangement &a, std::string_view panel);
/// The panel is a tab in the console.
bool inConsole(const Arrangement &a, std::string_view panel);
/// A pane shown or not (unset: shown, as Apple's guidelines advise against hiding a sidebar at first).
bool paneShown(const Arrangement &a, std::string_view panel, std::string_view pane);

// MARK: - Changes

// Each change returns the arrangement tidied.

/// Shows a panel in the console: as a tab beside `beside` when that shows there, else in a stack of its own at the end of
/// the console's top row (the console made a row first if it is a column). Nothing changes when it is in the console.
Arrangement showInConsole(Arrangement a, std::string_view panel, std::string_view beside = {});
/// Shows a panel in a window of its own, with this frame, taking it out of the console.
Arrangement showInWindow(Arrangement a, std::string_view panel, Frame frame = {});
/// Takes a panel out of the console and its window (its place in `closed` not kept: closePanel keeps it).
Arrangement hide(Arrangement a, std::string_view panel);
/// Where a panel is in the console; nothing when it isn't in the console, or is all it holds.
std::optional<Place> placeOf(const Arrangement &a, std::string_view panel);
/// `panel` back at its place: a tab beside `beside`; or a frame beside the smallest part of the console holding the panels
/// of `next` still there, in the split of that kind (made when that part isn't in one), with its share. As showInConsole
/// puts it when none of them is there.
Arrangement showAt(Arrangement a, std::string_view panel, const Place &place);
/// A panel out of the console, its place kept in `closed` (when it has one).
Arrangement closePanel(Arrangement a, std::string_view panel);
/// A panel back in the console: where it was closed from, else as showInConsole puts it.
Arrangement reopenPanel(Arrangement a, std::string_view panel);

// MARK: - Regions

/// A side of a frame, or of the whole console.
enum class Side { Left, Right, Top, Bottom };
/// `panel` (from wherever it is, or not shown yet) in a frame of its own on `side` of the frame holding `target`: that
/// region split in two, the halves sharing what it had.
Arrangement splitBeside(Arrangement a, std::string_view panel, std::string_view target, Side side);
/// The frame holding `panel`, all its tabs, to `side` of the frame holding `target` (that region split in two, as
/// splitBeside); with no target, to that edge of the console, the whole height or width, with `share` of it (0: by what
/// each needs).
Arrangement moveFrame(Arrangement a, std::string_view panel, std::string_view target, Side side, double share = 0);
/// The split holding the frame of `panel`: Row (side by side), Column (one above the other), or Stack when that frame is
/// the whole console (or the panel isn't in it).
Node::Kind splitOf(const Arrangement &a, std::string_view panel);
/// The frames of the split holding `panel`'s frame side by side (Row) or one above the other (Column).
Arrangement alignSplit(Arrangement a, std::string_view panel, Node::Kind kind);
/// `panel` to the stack holding `target`, as its front tab.
Arrangement moveToTab(Arrangement a, std::string_view panel, std::string_view target);
/// Two shown panels trade places (console tabs or windows).
Arrangement swap(Arrangement a, std::string_view first, std::string_view second);
/// A panel's tab in front of its stack.
Arrangement bringToFront(Arrangement a, std::string_view panel);
/// A panel's pane shown or hidden.
Arrangement setPane(Arrangement a, std::string_view panel, std::string_view pane, bool shown);

// MARK: - The tidy form

/// The tidy form: only `known` panels, each once (the console's first, then a window's); empty stacks and splits gone, a
/// one-child split replaced by its child (with the split's share), a split inside one of its own kind merged into it;
/// shares summing to 1 where every sibling has one, else all 0; each stack's front within it; panes, closed places and
/// frames only for known panels (a closed place only for a panel not shown, a frame only when it is one).
Arrangement tidy(Arrangement a, const std::vector<std::string> &known = knownPanels());

// MARK: - Windows' frames

// Each window of the plugin's comes back where it was left: a panel's own window in the layout in force
// (Arrangement::frames), a tool's window and Settings' once for every layout (writeFrames, the windowFrames setting).

/// Whether it is a window's frame: a size, and numbers a screen could have. (All 0, or not read: its window opens by itself.)
bool isFrame(const Frame &f);
/// Where `panel`'s own window goes in this arrangement: its frame in `windows` when the arrangement shows it in a window of its own
/// with one, else in `frames`; nothing when it has none.
std::optional<Frame> frameOf(const Arrangement &a, std::string_view panel);
/// That frame kept, and nothing else changed: where the panel shows, its tab and its place in `closed` stay as they are. One that is
/// no frame (isFrame) changes nothing.
Arrangement keepFrame(Arrangement a, std::string_view panel, const Frame &frame);
/// A kept frame fitted to the screens there are, each given by its visible part (clear of the menu bar and the Dock), the main one
/// first: at least its window's least size; as it was when it is all in sight (across two screens too); else wholly on the screen it
/// is on most, or the main one when its own is gone, moved no further than that needs and no larger than the screen's visible part
/// (but never under its least size: then its title bar is in sight). Coordinates are AppKit's, y upwards; a window made taller or
/// shorter keeps its top.
Frame fitted(Frame frame, double leastW, double leastH, const std::vector<Frame> &screens);

/// What is wrong with an arrangement, in words (empty: nothing): for tests and the log.
std::vector<std::string> problems(const Arrangement &a, const std::vector<std::string> &known = knownPanels());

// MARK: - Versions

// Each saved text (an arrangement, the adjusted layouts, your layouts) says its version ("v"), and reading looks at it
// first: this build's own (kVersion) is read as it is; an earlier one is brought up to it one version at a time, by a
// migration each, and then read; any other is another version (a newer build's), of which nothing is read and which the
// plugin keeps as it is, never writing over it nor dropping it (keep), so a layout saved by a newer build survives a run of
// this one (docs/design/WINDOWING_ARCHITECTURE.md, decision 11). In a list, each layout is read by its own version, and one that
// can't be read is left out. Version 1 is the only one: the first migration, version 1's object made version 2's, goes in
// versions().migrations, written and tested before kVersion becomes 2.

/// One version's JSON object made the next version's, in place, its "v" included; false, saying why, when it can't be.
using Migration = std::function<bool(json::Value &value, std::string *why)>;
/// The versions read: `current`, written and read as it is, and the migrations that bring each earlier version up to it
/// (migrations[i]: version i + 1 to i + 2). This build's is versions(); a test gives its own (a version 2 of its own).
struct Versions {
    int current = kVersion;             ///< The version written, and read as it is.
    std::vector<Migration> migrations;  ///< migrations[i] brings version i + 1 up to i + 2.
};
/// This build's: version 1, and no migration.
const Versions &versions();
/// What a saved text is, by its version: of a version read (readable); of another version, a whole number of at least 1 that
/// isn't one (kept as it is); or not a JSON object with such a "v" (malformed, so written over, as any text that can't be read).
enum class Saved { readable, anotherVersion, malformed };
/// What a saved text is, by its version (Saved).
Saved savedAs(std::string_view json, const Versions &v = versions());
/// What a layout's key is to keep when `fresh` is written there: `fresh`, unless what it keeps now, `stored`, is of another
/// version, which stays as it is.
std::string keep(std::string_view stored, std::string fresh, const Versions &v = versions());

/// An arrangement as JSON of this build's version.
std::string write(const Arrangement &a);
/// The arrangement written: nothing when it isn't JSON of a version read, migrated to the current one, and of its shape
/// (`why` says), else tidied.
std::optional<Arrangement> read(std::string_view json, std::string *why = nullptr, const Versions &v = versions());

// MARK: - Presets

/// A built-in layout.
struct Preset {
    std::string id;           ///< Kept in settings: never renamed, and never another layout's.
    const char *name;         ///< English, for tr(): as Layout Options shows it; empty for one no longer offered.
    const char *description;  ///< English, for tr(): the menu item's tooltip; empty as the name is.
    Arrangement arrangement;  ///< What it shows where.
};
/// Every built-in layout the console may have been left in, offered now or not.
const std::vector<Preset> &presets();
/// The built-in layout with this id; nullptr when none.
const Preset *preset(std::string_view id);
/// The built-in layouts Layout Options offers, each named by the panel with the most room, in its order: Map Focus, Log Focus,
/// Spots Focus and All-in-One.
const std::vector<const Preset *> &offered();
/// The built-in layout a console left in `id` opens in: the same when it is offered, else the offered one with the nearest panels
/// ("activation", now the Activation view's: "map-focus"); empty when `id` is no built-in layout's.
std::string successor(std::string_view id);
/// The layout an index of the layoutPreset setting names (earlier versions' choice of layout, one of nine), clamped to them: the
/// layout migrate builds the console from.
const Preset &standardPreset(int index);

// MARK: - Views

/// What ADIF Lint's one window shows: World Map, the Map; Operating, in the layout chosen; Logbook, the Log Table; or Activation.
/// In the switcher's order, which their shortcuts follow (Command-1 to Command-4).
enum class View { WorldMap, Operating, Logbook, Activation };
/// The views, in that order.
inline constexpr std::array<View, 4> kViews = {View::WorldMap, View::Operating, View::Logbook, View::Activation};
/// A view's id ("map", "console", "log", "activation"): its controls' identifiers end with it.
const char *idOf(View v);
/// A view's name: English, for tr().
const char *nameOf(View v);
/// A view's own arrangement: World Map the Map, Logbook the Log Table, which they always show; Activation its five panels (the
/// preset "activation"), as it starts and as Restore Default Layout gives it back. nullptr for Operating, whose layout is chosen.
const Arrangement *fixedIn(View v);
/// Whether a view keeps its panels (World Map, Logbook): its frames can only be sized. Operating's and Activation's are changed: a
/// frame closed, a panel added, frames moved.
bool keepsPanels(View v);
/// The panel a view is for, which has the keyboard as it is chosen: the Map, the Log Table, New QSO in the other two.
const char *mainPanel(View v);
/// The two consoles hold the same panels in the same places: their splits and stacks, whatever their shares and tabs in front.
bool sameShape(const Node &a, const Node &b);
/// The arrangement of a view that keeps its panels as it was left: its console, with `kept`'s shares when `kept` still has its shape
/// (sameShape); nothing else of `kept`, as such a view keeps only its frames' sizes.
Arrangement asLeft(const Arrangement &fixed, const Arrangement *kept);
/// Activation's arrangement as it was left: `kept`'s console and closed panels when it holds a panel, else `start` (its own, fixedIn).
/// Its panels' own windows and panes are the Operating view's, every view's.
Arrangement asChanged(const Arrangement &start, const Arrangement *kept);

// MARK: - Saved layouts

/// Each layout as you adjusted it, by the console's id for it ("logging", "mine:Evening"), as one JSON value.
std::string writeAdjusted(const std::map<std::string, Arrangement> &layouts);
/// The adjusted layouts read: what can't be read is left out, not the rest; none when it isn't JSON of a version read.
std::map<std::string, Arrangement> readAdjusted(std::string_view json, const Versions &v = versions());

/// The version of the tool windows' frames, their own: a layout's next version leaves them readable by every build.
constexpr int kFramesVersion = 1;
/// The tool windows' frames' versions: kFramesVersion, and no migration.
const Versions &framesVersions();
/// The frames of the windows that belong to no layout (the tools', Settings'), by each window's identifier, as one JSON
/// value (kept with keep(), with framesVersions()).
std::string writeFrames(const std::map<std::string, Frame> &frames);
/// Those frames read: a window this build doesn't know keeps its frame; one that can't be read is left out, not the rest.
std::map<std::string, Frame> readFrames(std::string_view json, const Versions &v = framesVersions());

/// One of your own layouts (Save Layout As…), kept, with the others in the order saved, as one JSON value.
struct Named {
    std::string name;         ///< As cleanName keeps it.
    Arrangement arrangement;  ///< What it shows where.
};
/// A name as kept: on one line, trimmed, at most 60 characters (whole UTF-8 characters); empty: none.
std::string cleanName(std::string_view name);
/// The same name, with letter case ignored (ASCII): "Evening" is "evening".
bool sameName(std::string_view a, std::string_view b);
/// Your layouts as JSON of this build's version.
std::string writeNamed(const std::vector<Named> &list);
/// Your layouts read: an entry that isn't sound (or repeats a name) is left out, not the rest; none when it isn't JSON of
/// a version read.
std::vector<Named> readNamed(std::string_view json, const Versions &v = versions());
/// The layout of that name (case ignored); nullptr when none.
const Named *findNamed(const std::vector<Named> &list, std::string_view name);
/// The list with `name` kept as `a`, tidied: in place of one of that name, else at the end (a name that cleans to nothing
/// changes nothing).
std::vector<Named> saveNamed(std::vector<Named> list, std::string_view name, const Arrangement &a);
/// The list without the layout of that name (case ignored).
std::vector<Named> removeNamed(std::vector<Named> list, std::string_view name);

// MARK: - Settings of earlier versions

/// Reads a setting's stored text by key ("" when unset).
using Getter = std::function<std::string(const std::string &key)>;
/// The arrangement the settings of earlier versions describe: the console's preset (`layoutPreset`, its index) and what
/// each of its five places showed (`layoutItemsV3`, item numbers 0 none, 1 Map, 2 Log Table, 3 New QSO, 4 Spots, 5 Static
/// Map, 6 QSO Details; used when all five are known and none repeats), and the Map's panes (`mapSidebar`, `mapList`,
/// `mapSelected`).
Arrangement migrate(const Getter &get);

}  // namespace adif::layout
