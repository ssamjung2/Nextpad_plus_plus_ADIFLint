// What shows where (docs/WINDOWING_ARCHITECTURE.md): the arrangement of ADIF Lint's panels as
// plain data. The Operating Console is a split tree of rows and columns whose leaves are stacks
// of panels, shown as tabs (one panel: no tab bar); other panels sit in windows of their own;
// and each panel's panes (the Map's sidebar, list and selected panel) are shown or hidden.
//
// Panels are named by stable ids, never by window. An arrangement is written and read as
// versioned JSON (Versions, below): one of another version reads as nothing (the defaults show
// instead) and is kept as it is (keep). Every change returns a tidied copy: unknown or repeated
// panels dropped, empty stacks and one-child splits gone, shares summing to 1 where every sibling
// has one. Presets are named arrangements; `migrate` reads the console's and the Map's settings
// from before arrangements, once.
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

// The panels, by id (kept in settings and layouts; never renamed).
inline constexpr const char *kMap = "map";
inline constexpr const char *kLogTable = "logtable";
inline constexpr const char *kNewQso = "newqso";
inline constexpr const char *kSpots = "spots";
inline constexpr const char *kStaticMap = "contactmap";
inline constexpr const char *kQsoDetails = "qsodetails";
// Reserved: Map Appearance's id until it became Settings' Map Display page (decision 8). A layout naming it reads, and drops it
// (it is in no knownPanels()); never to be used again.
inline constexpr const char *kMapAppearance = "mapstyle";
inline constexpr const char *kAids = "aids";
inline constexpr const char *kSpotSources = "spotsources";  // Settings' Spots section as a panel
inline constexpr const char *kStation = "station";          // Settings' Your Station section as a panel
inline constexpr const char *kClocks = "clocks";            // the clocks, of the time zones you choose
inline constexpr const char *kActivity = "activity";        // Sync Activity: what the applications sent, and where it went
/// The panels a layout may hold, in the order the Operating Console opens, arranges and gives them back (its order decides what a
/// refused Start Logging leaves: Console.mm, inOrder()); a new panel goes at the end.
const std::vector<std::string> &knownPanels();

struct Node {
    enum class Kind { Stack, Row, Column };
    Kind kind = Kind::Stack;
    double share = 0;                 // of its parent split; 0: by what it needs (when any sibling has none)
    std::vector<Node> children;       // Row (side by side), Column (one over another)
    std::vector<std::string> panels;  // Stack: its tabs, in order
    size_t front = 0;                 // Stack: the tab in front
};
Node stack(std::vector<std::string> panels, double share = 0, size_t front = 0);
Node row(std::vector<Node> children, double share = 0);
Node column(std::vector<Node> children, double share = 0);

struct Frame {
    double x = 0, y = 0, w = 0, h = 0;  // a window's frame; all 0: where its window opens by itself
};

// Where a panel is in the console, so that it can go back there once closed: a tab in the stack of
// `beside` (at `tabAt`); or a frame of its own beside the part of the console holding `next`
// (before it: left of it in a row, above it in a column), with its share of that split.
struct Place {
    bool tab = false;
    std::string beside;
    size_t tabAt = 0;
    std::vector<std::string> next;
    Node::Kind split = Node::Kind::Row;
    bool before = false;
    double share = 0;
};

struct Arrangement {
    Node console;                                              // an empty stack: nothing in the console
    std::map<std::string, Frame> windows;                      // panels in windows of their own
    std::map<std::string, std::map<std::string, bool>> panes;  // panel → pane → shown ("map" → "sidebar")
    std::map<std::string, Place> closed;                       // panels closed from the console: where they were
    /// Where each panel's own window was left while this arrangement was in force, whether the panel shows there now, in the console
    /// or nowhere: only a place and a size, never a panel shown (shown() doesn't read it; `windows` is the panels that show so).
    /// Beside `windows` because earlier builds of version 1 take every panel there as shown, and drop its place in `closed`; a member
    /// they don't know they ignore.
    std::map<std::string, Frame> frames;
};

bool operator==(const Node &a, const Node &b);
bool operator==(const Frame &a, const Frame &b);
bool operator==(const Place &a, const Place &b);
bool operator==(const Arrangement &a, const Arrangement &b);
inline bool operator!=(const Arrangement &a, const Arrangement &b) { return !(a == b); }

// Every panel shown: the console's tabs in order (left to right, top to bottom), then the windows'.
std::vector<std::string> shown(const Arrangement &a);
bool shows(const Arrangement &a, std::string_view panel);
bool inConsole(const Arrangement &a, std::string_view panel);
// A pane shown or not (unset: shown, as Apple's guidelines advise against hiding a sidebar at first).
bool paneShown(const Arrangement &a, std::string_view panel, std::string_view pane);

// The changes, each returning the arrangement tidied.
// Show a panel in the console: as a tab beside `beside` when that shows there, else in a stack of
// its own at the end of the console's top row (the console made a row first if it is a column).
Arrangement showInConsole(Arrangement a, std::string_view panel, std::string_view beside = {});
Arrangement showInWindow(Arrangement a, std::string_view panel, Frame frame = {});
Arrangement hide(Arrangement a, std::string_view panel);
// Nothing when the panel isn't in the console, or is all it holds.
std::optional<Place> placeOf(const Arrangement &a, std::string_view panel);
// `panel` back at its place: a tab beside `beside`; or a frame beside the smallest part of the
// console holding the panels of `next` still there, in the split of that kind (made when that
// part isn't in one), with its share. As showInConsole puts it when none of them is there.
Arrangement showAt(Arrangement a, std::string_view panel, const Place &place);
// Out of the console, where it was kept in `closed` (when it has a place there).
Arrangement closePanel(Arrangement a, std::string_view panel);
// Back in the console: where it was closed from, else as showInConsole puts it.
Arrangement reopenPanel(Arrangement a, std::string_view panel);

// Regions. A side of a frame, or of the whole console.
enum class Side { Left, Right, Top, Bottom };
// `panel` (from wherever it is, or not shown yet) in a frame of its own on `side` of the frame
// holding `target`: that region split in two, the halves sharing what it had.
Arrangement splitBeside(Arrangement a, std::string_view panel, std::string_view target, Side side);
// The frame holding `panel`, all its tabs, to `side` of the frame holding `target` (that region
// split in two, as splitBeside); with no target, to that edge of the console, the whole height or
// width, with `share` of it (0: by what each needs).
Arrangement moveFrame(Arrangement a, std::string_view panel, std::string_view target, Side side, double share = 0);
// The split holding the frame of `panel`: Row (side by side), Column (one above the other), or
// Stack when that frame is the whole console.
Node::Kind splitOf(const Arrangement &a, std::string_view panel);
// That split's frames side by side (Row) or one above the other (Column).
Arrangement alignSplit(Arrangement a, std::string_view panel, Node::Kind kind);
// `panel` to the stack holding `target`, as its front tab.
Arrangement moveToTab(Arrangement a, std::string_view panel, std::string_view target);
// Two shown panels trade places (console tabs or windows).
Arrangement swap(Arrangement a, std::string_view first, std::string_view second);
Arrangement bringToFront(Arrangement a, std::string_view panel);
Arrangement setPane(Arrangement a, std::string_view panel, std::string_view pane, bool shown);

// The tidy form: only `known` panels, each once (the console's first, then a window's); empty
// stacks and splits gone, a one-child split replaced by its child (with the split's share), a
// split inside one of its own kind merged into it; shares summing to 1 where every sibling has
// one, else all 0; each stack's front within it.
Arrangement tidy(Arrangement a, const std::vector<std::string> &known = knownPanels());
// The windows' frames. Each window of the plugin's comes back where it was left: a panel's own window in the layout in force
// (Arrangement::frames), a tool's window and Settings' once for every layout (writeFrames, the windowFrames setting).

/// Whether it is a window's frame: a size, and numbers a screen could have. (All 0, or not read: its window opens by itself.)
bool isFrame(const Frame &f);
/// Where `panel`'s own window goes in this arrangement: its frame in `windows` when the arrangement shows it in a window of its own
/// with one, else in `frames`; nothing when it has none.
std::optional<Frame> frameOf(const Arrangement &a, std::string_view panel);
/// That frame kept, and nothing else changed: where the panel shows, its tab and its place in `closed` stay as they are. One that is
/// no frame (isFrame) changes nothing.
Arrangement keepFrame(Arrangement a, std::string_view panel, const Frame &frame);
/// A kept frame fitted to the screens there are now, each given by its visible part (clear of the menu bar and the Dock), the main one
/// first: at least its window's least size; as it was when it is all in sight (across two screens too); else wholly on the screen it
/// is on most, or the main one when its own is gone, moved no further than that needs and no larger than the screen's visible part
/// (but never under its least size: then its title bar is in sight). Coordinates are AppKit's, y upwards; a window made taller or
/// shorter keeps its top.
Frame fitted(Frame frame, double leastW, double leastH, const std::vector<Frame> &screens);

// What is wrong with an arrangement, in words (empty: nothing): for tests and the log.
std::vector<std::string> problems(const Arrangement &a, const std::vector<std::string> &known = knownPanels());

// Versions. Each saved text (an arrangement, the adjusted layouts, your layouts) says its version
// ("v"), and reading looks at it first: this build's own (kVersion) is read as it is; an earlier
// one is brought up to it one version at a time, by a migration each, and then read; any other is
// another version (a newer build's), of which nothing is read and which the plugin keeps as it is,
// never writing over it nor dropping it (keep), so a layout saved by a newer build survives a run
// of this one (docs/WINDOWING_ARCHITECTURE.md, decision 11). In a list, each layout is read by its
// own version, and one that can't be read is left out, as before. Version 1 is the only one yet:
// the first migration, version 1's object made version 2's, goes in versions().migrations,
// written and tested before kVersion becomes 2.

/// One version's JSON object made the next version's, in place, its "v" included; false, saying why, when it can't be.
using Migration = std::function<bool(json::Value &value, std::string *why)>;
/// The versions read: `current`, written and read as it is, and the migrations that bring each earlier version up to it
/// (migrations[i]: version i + 1 to i + 2). This build's is versions(); a test gives its own (a version 2 of its own).
struct Versions {
    int current = kVersion;
    std::vector<Migration> migrations;
};
/// This build's: version 1, and no migration.
const Versions &versions();
/// What a saved text is, by its version: of a version read (readable); of another version, a whole number of at least 1 that
/// isn't one (kept as it is); or not a JSON object with such a "v" (malformed, so written over, as any text that can't be read).
enum class Saved { readable, anotherVersion, malformed };
Saved savedAs(std::string_view json, const Versions &v = versions());
/// What a layout's key is to keep when `fresh` is written there: `fresh`, unless what it keeps now, `stored`, is of another
/// version, which stays as it is.
std::string keep(std::string_view stored, std::string fresh, const Versions &v = versions());

std::string write(const Arrangement &a);
// The arrangement written: nothing when it isn't JSON of a version read, migrated to the current
// one, and of its shape (`why` says), else tidied.
std::optional<Arrangement> read(std::string_view json, std::string *why = nullptr, const Versions &v = versions());

struct Preset {
    std::string id;    // kept in settings
    const char *name;  // English, for tr(): as the console's Layouts menu shows it
    const char *description;  // English, for tr(): the menu item's tooltip
    Arrangement arrangement;
};
// The console's built-in layouts: the nine it has had, then the operating styles' (their ids the
// styles' own: "social", "chasing", "contest", "portable").
const std::vector<Preset> &presets();
const Preset *preset(std::string_view id);
/// How many of presets() are the standard layouts, first in the list: the nine the console had before the operating styles' (Console
/// Layout Options' Standard Layouts; the rest are its Operating Layouts).
size_t standardCount();
/// The standard layout an index from the settings before arrangements names (`layoutPreset`), clamped to the standard ones: the layout
/// migrate builds the console from, and the one the console then has in force.
const Preset &standardPreset(int index);

// Each layout as you adjusted it, by the console's id for it ("logging", "mine:Evening",
// "style:chasing"); kept as one JSON value. What can't be read is left out, not the rest;
// nothing when it isn't JSON of a version read.
std::string writeAdjusted(const std::map<std::string, Arrangement> &layouts);
std::map<std::string, Arrangement> readAdjusted(std::string_view json, const Versions &v = versions());

/// The version of the tool windows' frames, their own: a layout's next version leaves them readable by every build.
constexpr int kFramesVersion = 1;
const Versions &framesVersions();
/// The frames of the windows that belong to no layout (the tools', Settings'), by each window's identifier; kept as one JSON value
/// (keep(), with framesVersions()). A window this build doesn't know keeps its frame; one that can't be read is left out, not the rest.
std::string writeFrames(const std::map<std::string, Frame> &frames);
std::map<std::string, Frame> readFrames(std::string_view json, const Versions &v = framesVersions());

// Your own layouts (Save Layout As...), each named, in the order saved; kept as one JSON value.
struct Named {
    std::string name;
    Arrangement arrangement;
};
// A name as kept: on one line, trimmed, at most 60 characters (whole UTF-8 characters); empty: none.
std::string cleanName(std::string_view name);
// The same name, with letter case ignored (ASCII): "Evening" is "evening".
bool sameName(std::string_view a, std::string_view b);
std::string writeNamed(const std::vector<Named> &list);
// What can be read: an entry that isn't sound is left out, not the rest; nothing when it isn't
// JSON of a version read.
std::vector<Named> readNamed(std::string_view json, const Versions &v = versions());
const Named *findNamed(const std::vector<Named> &list, std::string_view name);
// The list with `name` kept as `a`: in place of one of that name, else at the end (a name that
// cleans to nothing changes nothing).
std::vector<Named> saveNamed(std::vector<Named> list, std::string_view name, const Arrangement &a);
std::vector<Named> removeNamed(std::vector<Named> list, std::string_view name);

// The settings before arrangements: the console's preset (`layoutPreset`, its index) and what
// each of its five places showed (`layoutItemsV3`, the dock items 0 none, 1 Map, 2 Log Table,
// 3 New QSO, 4 Spots, 5 Static Map, 6 QSO Details); the Map's panes (`mapSidebar`, `mapList`,
// `mapSelected`).
using Getter = std::function<std::string(const std::string &key)>;
Arrangement migrate(const Getter &get);

}  // namespace adif::layout
