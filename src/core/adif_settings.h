// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The settings registry: every key ADIFLint.ini keeps, each declared once with its type, its default, its range or values, its
// owner, its kind and where it is edited, and every read and write of the file going through a declaration; and the file's format.
//
// Settings:  every key the plugin keeps in ADIFLint.ini (stored keys: never renamed), each family of keys built at run time, and
//            the keys only read to move them or only removed.
// Threading: the store isn't locked: read and write it on the main thread (the plugin's Debug build asserts it through ThreadCheck).
// See:       docs/design/WINDOWING_ARCHITECTURE.md, 10.5 "Read or write a setting"; docs/SETTINGS_KEYS.md, every key printed;
//            tools/check_layers.py, which keeps every key here.
#pragma once

#include <climits>
#include <cstddef>
#include <functional>
#include <initializer_list>
#include <map>
#include <string>
#include <string_view>
#include <type_traits>
#include <vector>

namespace adif::settings {

// MARK: - What a declaration says

/// What a key is for (docs/design/ADIF-Lint-Settings-Redesign-Plan.md, 3.1).
enum class Kind {
    setting,  ///< a choice made once and kept as a default
    view,     ///< the state of a view, adjusted while working (a pane's size, a filter, a sort, the last thing used)
    internal  ///< bookkeeping no one sets (offsets, last times)
};

/// How a key's text reads.
enum class Type {
    flag,     ///< "1" or "0"
    number,   ///< a whole number (a time in seconds since 1970 when large)
    decimal,  ///< a fraction
    choice,   ///< one of a few words
    list,     ///< items with a separator
    json,     ///< a JSON document
    text,     ///< anything
    record    ///< several keys under one prefix, which a codec reads and writes together (Record)
};

/// Where a key stands.
enum class State {
    live,     ///< read and written
    moved,    ///< read once to move it elsewhere, then cleared or removed
    dropped,  ///< dropped when the file is read
    stored    ///< kept only for its stored value, which no code reads (written back as it is)
};

/// The groups a key is in: what else keeps it (a workflow, the Map's set-ups, a saved Quick View), and the Reset that puts it back
/// as at first (kept as "").
enum Groups : unsigned {
    /// Kept by nothing but itself.
    kKeptByNone = 0,
    /// Each workflow of the Interactive Map (History, On the Air) keeps its own value (mapWf), in each of the Map's set-ups (mapSetup).
    kKeptByWorkflow = 1u << 0,
    /// Each of the Map's set-ups (the World Map view's, the Operating view's) keeps its own value (mapSetup), though no workflow does.
    kKeptBySetup = 1u << 1,
    /// A Quick View you saved keeps it among its values (mapUserViews).
    kKeptByView = 1u << 2,
    /// Map Display's Reset to Defaults puts it back.
    kResetByMapDisplay = 1u << 8,
    /// The Map's Clear (the place filters) puts it back.
    kResetByMapClear = 1u << 9,
    /// More Filters' Clear These Filters (the place filters, and the spots' stations and spotters named) puts it back.
    kResetByMoreFilters = 1u << 10,
    /// The Map list's Reset Columns puts a list kind's entry back.
    kResetByListColumns = 1u << 11,
    /// Layout Options' Reset Tool Windows puts it back (where the windows were left).
    kResetByToolWindows = 1u << 12,
};
/// The Resets among a declaration's groups.
inline constexpr unsigned kResets = 0xff00u;
/// A Reset's name, as the printed registry shows it ("Map Display"); "" for anything but one kResetBy… bit.
const char *resetName(unsigned reset);

/// The module that means a key, in the interface's words (docs/design/WINDOWING_ARCHITECTURE.md, 10.1).
enum class Owner {
    editor, checks, recordPanel, qso, aids, staticMap, logTable, activationsSpots, clocks, console, map, mapDisplay, syncActivity,
    sync, applications, radio, station, profiles, activations, contest, uploads, lookups, accounts, spotSources, postSpots, database,
    countryData, lotwUsers, parks, parkOutlines, specUpdate, satellites, preferences, shortcuts, logTools, checkLog, awards, labels, summary,
    enrich, imports, settings,
};
/// An owner's name, as the printed registry shows it ("Interactive Map").
const char *ownerName(Owner o);

/// How a flag reads. `on` and `onUnless0` differ only for a value the plugin never writes.
enum class FlagDefault {
    off,       ///< off unless "1"
    on,        ///< on when empty or "1"; anything else off
    onUnless0  ///< on unless "0"; anything else on
};

/// The Settings pages that edit keys (settingspage::all()'s keys, Settings/PageTable.mm); none: "".
namespace page {
/// No page edits it.
inline constexpr const char *none = "";
/// Each page, by its key in the page table.
inline constexpr const char *station = "station", *editor = "editor", *linting = "linting", *general = "general",
                             *accounts = "accounts", *applications = "applications", *sync = "sync", *database = "database",
                             *mapDisplay = "map-display", *referenceData = "data", *spotSources = "spot-sources";
}  // namespace page

/// The panels (adif_layout.h's ids) and the windows (by name) that edit keys, and the menu; none: "".
namespace panel {
/// No panel or window edits it.
inline constexpr const char *none = "";
/// Each panel, by its id.
inline constexpr const char *map = "map", *logTable = "logtable", *newQso = "newqso", *activationsSpots = "spots", *staticMap = "contactmap",
                             *aids = "aids", *clocks = "clocks", *syncActivity = "activity", *spotSources = "spotsources", *station = "station";
/// The menu, the console and each window, by its name.
inline constexpr const char *menu = "Menu", *menuAndAids = "Menu, Operating Aids", *console = "Operating view",
                             *recordPanel = "Record Panel", *qsoFields = "QSO Fields",
                             *checkLog = "Check Log", *awards = "Awards", *labels = "QSL Labels", *organize = "Sort and Organize",
                             *summary = "Log Summary", *contest = "Contest", *uploads = "Uploads & Confirmations", *enrich = "Enrich Log",
                             *cabrillo = "Export Cabrillo", *potaExport = "POTA Export", *startActivation = "Start Activation",
                             *timeShift = "Time Shift", *tracker = "Activation Tracker", *workedBefore = "Worked Before",
                             *families = "Import, Export and Upload", *settings = "Settings";
}  // namespace panel

/// A number's range, both ends kept.
struct Range {
    long long low, high;  ///< the least and the most (low > high: no range)
};
/// No range: a number read as it is.
inline constexpr Range unbounded{1, 0};

/// What every declaration has: the facts the printed registry, tools/check_layers.py and the Resets read.
struct Spec {
    const char *key;     ///< the stored key; a family's prefix
    const char *suffix;  ///< a family's text after the part that varies ("" none)
    const char *varies;  ///< what varies in a family's key ("" a key of its own); a record's fields
    Type type;           ///< how its text reads
    Kind kind;           ///< what it is for
    Owner owner;         ///< the module that means it
    const char *page;       ///< the Settings page that edits it (page::), "" none
    const char *panel;      ///< the panel or window that edits it (panel::), "" none
    const char *byDefault;  ///< what reads when it is absent, as stored text (a number's: byNumber)
    long long byNumber;     ///< a number's default
    long long low, high;    ///< a number's range (low > high: none)
    const char *values;     ///< a choice's values ("|" between), a list's separator; a retired key's reason
    unsigned groups;        ///< Groups: what else keeps it, the Reset that puts it back
    State state;            ///< whether it is read and written, moved, dropped or only stored
    FlagDefault flag;  ///< a flag's reading
    /// Where the store keeps its text, found once while no key is added or removed (the reads that are hot: the Map's look, the
    /// editor's options as each check runs, the spots' sources as New QSO types); nullptr when absent.
    mutable const std::string *cached = nullptr;
    /// store::changes when `cached` was found: it holds while the count is the same.
    mutable unsigned long cachedAt = 0;
    /// Whether `k` is this key; a family's prefix, anything, then its suffix; a record's prefix and more.
    bool owns(std::string_view k) const;
};

// MARK: - The store

/// Told of each read and write of the store, in every build: the key (a family's or a record's entry: the key made; "" for the
/// store as a whole) and what was done ("read", "written", "removed", "a Batch made", "a Batch ended", "the file read"). The
/// plugin's Debug build sets one that asserts the main thread (Foundation/MainThread.h), and the core's tests one that notes what
/// it is told; with none set (the plugin's Release build), each access costs a test of a null pointer. nullptr: none.
using ThreadCheck = void (*)(const char *key, const char *doing);
/// Sets the thread check the store tells of each read and write; nullptr: none.
void setThreadCheck(ThreadCheck check);

/// The store's own, for textOf's inline read.
namespace store {
/// How many keys the store has added and removed: a declaration's cached place holds while it is the same.
extern unsigned long changes;
/// The text of an absent key: "".
extern const std::string none;
/// The thread check set (setThreadCheck); nullptr: none.
extern ThreadCheck threadCheck;
/// A declaration's text found in the store, its place cached in the declaration.
const std::string &find(const Spec &s);
/// Tells the thread check, if one is set, of a read or a write.
inline void reached(const char *key, const char *doing) {
    if (threadCheck) threadCheck(key, doing);
}
}  // namespace store

/// The text kept under a declared key ("" when absent). Main thread.
inline const std::string &textOf(const Spec &s) {
    store::reached(s.key, "read");
    if (s.cachedAt != store::changes) return store::find(s);
    return s.cached ? *s.cached : store::none;
}
/// The text kept under one of a family's keys ("" when absent).
const std::string &textOf(const Spec &s, std::string_view varying);
/// Keeps `value` under the key, saves ADIFLint.ini and tells the change, unless it is kept so already.
void setTextOf(const Spec &s, const std::string &value);
/// Keeps `value` under one of a family's keys, as the other setTextOf does.
void setTextOf(const Spec &s, std::string_view varying, const std::string &value);
/// A family's key for `varying`: its prefix, `varying`, its suffix.
std::string keyOf(const Spec &s, std::string_view varying);

/// The declaration that owns a key named in stored data (a saved Quick View's values, a style's settings, a workflow's keys), the
/// most particular when two do; nullptr when none.
const Spec *declarationOf(std::string_view key);
/// The text of a key named in stored data, read through its declaration; one no declaration owns (a newer version's) reads as any
/// unknown key does.
const std::string &textNamed(std::string_view key);
/// Keeps the text of a key named in stored data, the change told as its declaration's; one no declaration owns (a newer version's)
/// is kept as any unknown key is, and nothing told.
void setTextNamed(std::string_view key, const std::string &value);
/// A getter for a codec's keys (adif_sync's, adif_applications', adif_styles', adif_layout's, adif_integrations'): only keys these
/// declarations own are read; any other reads as absent.
std::function<std::string(const std::string &key)> readerOf(std::initializer_list<const Spec *> owners);
/// A setter for a codec's keys, as readerOf: only keys these declarations own are written; any other isn't.
std::function<void(const std::string &key, const std::string &value)> writerOf(std::initializer_list<const Spec *> owners);
/// Removes the keys these declarations own (a family's or a record's: all of them; never the head's), saves when any went, and
/// tells each that held a value.
void remove(std::initializer_list<const Spec *> declared);
/// Removes a record's entry: the keys starting with its prefix, `varying` and "." (a DX cluster node's, an application's); saves
/// and tells as remove does.
void removeUnder(const Spec &family, std::string_view varying);
/// Removes the keys of an owner's declarations that are read once to move them (State::moved), once they are moved.
void removeMoved(Owner owner);

// MARK: - Changes, told

/// A declared value changed (set to another text, or removed).
struct Change {
    const Spec *setting;  ///< its declaration
    std::string key;      ///< its key (a family's or a record's entry: the key made)
};
/// What is told of each change (the plugin posts ADIFSettingChangedNotification, Foundation/SettingChanged.h): at once, in the turn
/// of the write, after the file is saved; or once for the changes made while a Batch lives. `madeBy`: the groups whose action made
/// them (a Reset's kResetBy… bits), 0 none. A write that leaves a value as it was, and the
/// file read, tell nothing.
void setTeller(std::function<void(const std::vector<Change> &changes, unsigned madeBy)> tell);
/// While one lives, the changes made are kept and told once, in the order they were first made, when the outermost one ends: a Reset,
/// a set-up taken, a setter whose own work comes before its readers' (Night Mode's tint). The file is saved once then too,
/// before they are told. `madeBy`: what makes them, as setTeller tells it. Nothing changed, nothing told or saved. Main thread.
class Batch {
  public:
    /// Begins a Batch (or one inside another): `madeBy` is added to what the outermost tells.
    explicit Batch(unsigned madeBy = 0);
    /// Ends it; the outermost saves the file and tells the changes kept.
    ~Batch();
    Batch(const Batch &) = delete;
    Batch &operator=(const Batch &) = delete;
};
/// Every declaration in one of these groups (Groups' bits), in the order declared: a workflow's keys, a set-up's, a Quick View's, a
/// Reset's.
std::vector<const Spec *> inGroup(unsigned groups);
/// The keys each of the Map's set-ups keeps (Setups.mm), in key order: those a workflow keeps, and those kKeptBySetup marks.
std::vector<std::string> setupKeys();
/// A Reset: each key of its own (not a family's or a record's) in one of these Resets kept as "" (read as at first), as one Batch
/// told as those Resets'.
void reset(unsigned resets);
/// A Reset of each family's entry for `varying` in one of these Resets (a list kind's columns and sort), as one Batch told as those
/// Resets'.
void reset(unsigned resets, std::string_view varying);

/// ADIFLint.ini's text read over what is kept (the plugin reads it at setInfo, and again at NPPN_READY): a line "key=value" for
/// each key, the last of a key's lines kept, the lines without "=" (or starting with it) left out, a "\r" before the line break
/// dropped. The editor's options (the head, writtenFirst()) read as the menu reads them: "1" on, anything else off, absent their
/// default; qsoFields' items without spaces. A dropped key (State::dropped) isn't kept; an unknown key is, and is written back.
void read(std::string_view fileText);
/// What read() would keep of ADIFLint.ini's text, without keeping it: each key and value as the plugin reads them (the harness reads
/// the plugin's file with it).
std::map<std::string, std::string> parse(std::string_view fileText);
/// ADIFLint.ini's text: the head's keys in their order, each written whatever it holds, then every other key in byte order, with
/// "\n" after each line; a value holding "\n" is left out.
std::string written();
/// What saves the file after a change, or once when the outermost Batch ends (the plugin: adifhost::saveSettings).
void setSaver(std::function<void()> save);
/// Every key held, in byte order (the head's included), for the tests.
std::vector<std::pair<std::string, std::string>> kept();
/// Forgets every key (the tests' fresh start).
void forgetAll();

// MARK: - The kinds of declaration

/// A list's text split at `separator`: each item's spaces trimmed from its ends, empty items left out.
std::vector<std::string> splitItems(const std::string &text, char separator);
/// Items joined with `separator`, none before the first.
std::string joinItems(const std::vector<std::string> &items, char separator);
/// A flag's text read as its FlagDefault says: "1", or anything but "0" (empty: `whenEmpty`).
inline bool readFlag(const Spec &s, const std::string &text, bool whenEmpty) {
    if (text.empty()) return whenEmpty;
    bool one = text.size() == 1, zero = one && text[0] == '0';
    return s.flag == FlagDefault::onUnless0 ? !zero : one && text[0] == '1';
}
/// A number's text read: empty, `whenEmpty`; else the number it starts with (0 when none); clamped to the declaration's range, if
/// it has one.
int readNumber(const Spec &s, const std::string &text, long long whenEmpty);
/// A flag's text: "1" or "0".
std::string flagText(bool on);
/// A number's text, in decimal.
std::string numberText(long long n);

/// A key of its own: its text and the common ways to change it.
class Key {
  public:
    /// What it is declared with.
    Spec spec;
    constexpr explicit Key(const Spec &s) : spec(s) {}
    /// The stored key.
    constexpr const char *key() const { return spec.key; }
    /// Its stored text, "" when absent: for a reader with a rule of its own (said where it is used).
    std::string text() const { return textOf(spec); }
    /// Keeps its text as it is given, as setTextOf does.
    void setText(const std::string &value) const { setTextOf(spec, value); }
    /// Kept as "" (the key's line stays, empty), as a writer that means "as at first" does.
    void clear() const { setTextOf(spec, std::string()); }
    /// Whether its stored text is empty (or the key absent).
    bool empty() const { return textOf(spec).empty(); }
};

/// "1" or "0".
class Flag : public Key {
  public:
    constexpr Flag(const char *key, FlagDefault d, Kind kind, Owner owner, const char *page, const char *panel,
                   unsigned groups = kKeptByNone, State state = State::live)
        : Key({key, "", "", Type::flag, kind, owner, page, panel, d == FlagDefault::off ? "0" : "1", 0, 1, 0, "", groups, state, d}) {}
    /// On or off, as its FlagDefault reads its text.
    bool get() const { return readFlag(spec, textOf(spec), spec.flag != FlagDefault::off); }
    /// The same, with a reader's own default when it is empty (said where it is used).
    bool get(bool whenEmpty) const { return readFlag(spec, textOf(spec), whenEmpty); }
    /// Kept as "1" or "0".
    void set(bool on) const;
    /// What it reads when empty.
    constexpr bool byDefault() const { return spec.flag != FlagDefault::off; }
};

/// A whole number, clamped to its range when read.
class Number : public Key {
  public:
    constexpr Number(const char *key, long long byDefault, Range r, Kind kind, Owner owner, const char *page, const char *panel,
                     unsigned groups = kKeptByNone, State state = State::live)
        : Key({key, "", "", Type::number, kind, owner, page, panel, "", byDefault, r.low, r.high, "", groups, state, FlagDefault::off}) {}
    /// Empty: its default; else the number its text starts with (0 when none), clamped to its range.
    int get() const;
    /// The same, with a reader's own default when it is empty (said where it is used).
    int get(int whenEmpty) const;
    /// The same, read as a 64-bit number (a time in seconds), unclamped.
    long long get64() const;
    /// Kept as its decimal text, unclamped.
    void set(long long n) const;
    /// What it reads when empty.
    constexpr long long byDefault() const { return spec.byNumber; }
};

/// A fraction: a pane's size, a distance.
class Decimal : public Key {
  public:
    constexpr Decimal(const char *key, double low, double high, Kind kind, Owner owner, const char *page, const char *panel,
                      unsigned groups = kKeptByNone)
        : Key({key, "", "", Type::decimal, kind, owner, page, panel, "", 0, (long long)low, (long long)high, "", groups, State::live,
               FlagDefault::off}),
          low_(low), high_(high) {}
    /// The number its text starts with (0 when none: empty too), clamped to its range (none when low > high).
    double get() const;
    /// Kept as a whole number, rounded (as each writer kept it).
    void setRounded(double v) const;

  private:
    double low_, high_;
};

/// Text: anything, one of a few words (a choice), items with a separator (a list), or a JSON document.
class Text : public Key {
  public:
    constexpr Text(const char *key, Type type, const char *byDefault, const char *values, Kind kind, Owner owner, const char *page,
                   const char *panel, unsigned groups = kKeptByNone, State state = State::live)
        : Key({key, "", "", type, kind, owner, page, panel, byDefault, 0, 1, 0, values, groups, state, FlagDefault::off}) {}
    /// Its text; its default when empty.
    std::string get() const;
    /// Kept as it is given.
    void set(const std::string &v) const { setText(v); }
    /// A list's items: split at its separator, spaces trimmed from each end, empty items left out.
    std::vector<std::string> items() const;
    /// A list kept: its items joined with its separator.
    void setItems(const std::vector<std::string> &items) const;
};

/// A family: keys built at run time from a prefix, what varies and a suffix ("shortcut." and a command's id; "mapListSort" and a
/// list's kind), each read as `Of` reads (a Flag, a Number or a Text).
template <class Of>
class Family {
  public:
    /// The entry every key of the family is read as, its spec carrying the family's suffix and what varies.
    Of of;
    constexpr Family(const Of &entry, const char *suffix, const char *varies) : of(withFamily(entry, suffix, varies)) {}
    /// The key for `varying`: the prefix, `varying`, the suffix.
    std::string key(std::string_view varying) const { return keyOf(of.spec, varying); }
    /// The stored text of the key for `varying`, "" when absent.
    std::string text(std::string_view varying) const { return textOf(of.spec, varying); }
    /// Keeps the text of the key for `varying` as it is given.
    void setText(std::string_view varying, const std::string &value) const { setTextOf(of.spec, varying, value); }
    /// Keeps the key for `varying` as "" (read as at first).
    void clear(std::string_view varying) const { setTextOf(of.spec, varying, std::string()); }
    /// A list's items, as Text's items are.
    std::vector<std::string> items(std::string_view varying) const { return splitItems(text(varying), of.spec.values[0]); }
    /// A list kept, as Text's setItems keeps it.
    void setItems(std::string_view varying, const std::vector<std::string> &items) const {
        setText(varying, joinItems(items, of.spec.values[0]));
    }
    /// The key for `varying` read as `Of`'s get reads.
    auto get(std::string_view varying) const;
    /// The key for `varying` kept as `Of`'s set keeps it.
    template <class V>
    void set(std::string_view varying, const V &v) const;
    /// What the family is declared with.
    const Spec &spec() const { return of.spec; }

  private:
    static constexpr Of withFamily(Of entry, const char *suffix, const char *varies) {
        entry.spec.suffix = suffix;
        entry.spec.varies = varies;
        return entry;
    }
};

/// Keys a codec builds (adif_sync's pipelines, adif_applications' instances, adif_styles' kept values): the prefix they share, read
/// and written only through readerOf and writerOf.
class Record : public Key {
  public:
    constexpr Record(const char *prefix, const char *fields, Kind kind, Owner owner, const char *page, const char *panel,
                     State state = State::live)
        : Key({prefix, "", fields, Type::record, kind, owner, page, panel, "", 0, 1, 0, "", kKeptByNone, state, FlagDefault::off}) {}
};

/// A key no code reads or writes: dropped when the file is read, or kept for its stored value. `why` names what it kept.
class Retired : public Key {
  public:
    constexpr Retired(const char *key, State state, Owner owner, const char *why)
        : Key({key, "", "", Type::text, Kind::internal, owner, "", "", "", 0, 1, 0, why, kKeptByNone, state, FlagDefault::off}) {}
};


template <class Of>
auto Family<Of>::get(std::string_view varying) const {
    const std::string &t = textOf(of.spec, varying);
    if constexpr (std::is_same_v<Of, Flag>) return readFlag(of.spec, t, of.spec.flag != FlagDefault::off);
    else if constexpr (std::is_same_v<Of, Number>) return readNumber(of.spec, t, of.byDefault());
    else return t.empty() ? std::string(of.spec.byDefault) : t;
}
template <class Of>
template <class V>
void Family<Of>::set(std::string_view varying, const V &v) const {
    if constexpr (std::is_same_v<Of, Flag>) setText(varying, flagText(v));
    else if constexpr (std::is_same_v<Of, Number>) setText(varying, numberText(v));
    else setText(varying, v);
}

// MARK: - Short names for the table

/// FlagDefault's readings, by short names.
inline constexpr FlagDefault kOff = FlagDefault::off, kOn = FlagDefault::on, kOnUnless0 = FlagDefault::onUnless0;
/// Kind's values, by short names.
inline constexpr Kind kSetting = Kind::setting, kView = Kind::view, kInternal = Kind::internal;
/// The Types a Text can be, by short names.
inline constexpr Type kText = Type::text, kChoice = Type::choice, kList = Type::list, kJson = Type::json;

// MARK: - The editor (Settings → Editor and Linting, the menu): the head, written first

/// Check ADI files while typing (the menu's Check ADI Files While Typing).
inline constexpr Flag autoValidate{"autoValidate", kOn, kSetting, Owner::editor, page::editor, panel::menu};
/// Colour the log's fields.
inline constexpr Flag colour{"colour", kOn, kSetting, Owner::editor, page::editor, panel::none};
/// Offer field names and enumeration values while typing.
inline constexpr Flag autocomplete{"autocomplete", kOn, kSetting, Owner::editor, page::editor, panel::none};
/// Count a field's length in characters, not bytes.
inline constexpr Flag countCharacters{"countCharacters", kOff, kSetting, Owner::editor, page::editor, panel::none};
/// Check ADX (XML) files against the ADX schemas.
inline constexpr Flag checkAdx{"checkAdx", kOn, kSetting, Owner::editor, page::linting, panel::none};
/// Open an ADI file's Check Log when the file opens.
inline constexpr Flag checkLogOnOpen{"checkLogOnOpen", kOff, kSetting, Owner::editor, page::linting, panel::none};
/// The Record Panel wanted (the menu's Record Panel, Settings → Editor's switch).
inline constexpr Flag recordPanel{"recordPanel", kOff, kSetting, Owner::recordPanel, page::editor, panel::menu};
/// New QSO copies the station fields it doesn't list (QSO Fields).
inline constexpr Flag qsoCarryHidden{"qsoCarryHidden", kOn, kSetting, Owner::qso, page::none, panel::qsoFields};
/// New QSO's fields, in order; empty: the log's own fields (QSO Fields).
inline constexpr Text qsoFields{"qsoFields", kList, "", ",", kSetting, Owner::qso, page::none, panel::qsoFields};

// MARK: - The checks and the ADIF specification

/// The ADIF version the checks follow: "" the newest, "file" each log's ADIF_VER, or a version ("3.1.4").
inline constexpr Text adifVersion{"adifVersion", kChoice, "", "|file|3.1.x", kSetting, Owner::checks, page::linting, panel::none};
/// Look for a newer ADIF specification each week.
inline constexpr Flag adifCheckWeekly{"adifCheckWeekly", kOnUnless0, kSetting, Owner::specUpdate, page::linting, panel::none};
/// When it last looked (seconds since 1970).
inline constexpr Number adifCheckedAt{"adifCheckedAt", 0, unbounded, kInternal, Owner::specUpdate, page::none, panel::none};
/// What it found, as Settings → Linting says it.
inline constexpr Text adifUpdateNote{"adifUpdateNote", kText, "", "", kInternal, Owner::specUpdate, page::none, panel::none};

// MARK: - The satellites' data

/// When CelesTrak may be asked for the satellites' elements again (seconds since 1970).
inline constexpr Number satelliteElementsNextAt{"satelliteElementsNextAt", 0, unbounded, kInternal, Owner::satellites, page::none, panel::none};
/// When CelesTrak may be asked for its catalog (the satellites' launch dates and states) again (seconds since 1970).
inline constexpr Number satelliteCatalogNextAt{"satelliteCatalogNextAt", 0, unbounded, kInternal, Owner::satellites, page::none, panel::none};
/// When AMSAT may be asked again for what operators hear, and for its list of satellites (seconds since 1970).
inline constexpr Number satelliteReportsNextAt{"satelliteReportsNextAt", 0, unbounded, kInternal, Owner::satellites, page::none, panel::none};
inline constexpr Number satelliteReportNamesNextAt{"satelliteReportNamesNextAt", 0, unbounded, kInternal, Owner::satellites, page::none, panel::none};
/// When CelesTrak may be asked again for the satellites its amateur group lacks (seconds since 1970).
inline constexpr Number satelliteMoreNextAt{"satelliteMoreNextAt", 0, unbounded, kInternal, Owner::satellites, page::none, panel::none};
/// When SatNOGS DB may be asked for their transmitters again (seconds since 1970).
inline constexpr Number satelliteTransmittersNextAt{"satelliteTransmittersNextAt", 0, unbounded, kInternal, Owner::satellites, page::none,
                                                    panel::none};

// MARK: - The Record Panel

/// Its sort: "field:a" or "field:d"; empty the record's own order.
inline constexpr Text panelSort{"panelSort", kText, "", "", kView, Owner::recordPanel, page::none, panel::recordPanel};

// MARK: - QSO (New QSO)

/// Where New QSO looks a call up: off, country (data), qrz, hamqth; anything else the country data.
/// The QSO panel's folded groups left open: station, lookup, status.
inline constexpr Text qsoFoldsOpen{"qsoFoldsOpen", kList, "", ",", kView, Owner::qso, page::none, panel::newQso};
inline constexpr Text qsoLookup{"qsoLookup", kChoice, "", "off|country|qrz|hamqth", kSetting, Owner::qso, page::none, panel::newQso};
/// The station profile New QSO uses (its name); empty none.
inline constexpr Text qsoProfile{"qsoProfile", kText, "", "", kSetting, Owner::station, page::none, panel::newQso};
// Post a spot when logging, one switch for each place it goes (New QSO's menu).
/// Post a spot to the DX cluster when logging.
inline constexpr Flag spotClusterOnLog{"spotClusterOnLog", kOff, kSetting, Owner::postSpots, page::none, panel::newQso};
/// Post a spot to POTA when logging.
inline constexpr Flag spotPotaOnLog{"spotPotaOnLog", kOff, kSetting, Owner::postSpots, page::none, panel::newQso};
/// Post a spot to ClubsOTA when logging.
inline constexpr Flag spotClubsotaOnLog{"spotClubsotaOnLog", kOff, kSetting, Owner::postSpots, page::none, panel::newQso};
/// Post a spot to HRDLog.net when logging.
inline constexpr Flag spotHrdlogOnLog{"spotHrdlogOnLog", kOff, kSetting, Owner::postSpots, page::none, panel::newQso};
/// Post a spot to OpenHamClock when logging.
inline constexpr Flag spotOpenHamClockOnLog{"spotOpenHamClockOnLog", kOff, kSetting, Owner::postSpots, page::none, panel::newQso};

// MARK: - Operating Aids

/// Show the Opportunities.
inline constexpr Flag aidsOpportunities{"aidsOpportunities", kOnUnless0, kSetting, Owner::aids, page::none, panel::aids};
/// The mode group the scripts are for: a group's id, or empty (New QSO's mode).
inline constexpr Text aidsScriptsMode{"aidsScriptsMode", kChoice, "", "|phone|cw|rtty|psk|js8", kSetting, Owner::aids, page::none, panel::aids};
/// The suggestions dismissed, by id.
inline constexpr Text aidsDismissed{"aidsDismissed", kList, "", ",", kView, Owner::aids, page::none, panel::aids};
// The look, each one of its ids (an unknown one reads as the first).
/// The text size: small, medium or large.
inline constexpr Text aidsTextSize{"aidsTextSize", kChoice, "small", "small|medium|large", kSetting, Owner::aids, page::none, panel::aids};
/// The layout: list, cards or display.
inline constexpr Text aidsLayout{"aidsLayout", kChoice, "list", "list|cards|display", kSetting, Owner::aids, page::none, panel::aids};
/// The font: system, rounded, monospaced or serif.
inline constexpr Text aidsFont{"aidsFont", kChoice, "system", "system|rounded|monospaced|serif", kSetting, Owner::aids, page::none,
                               panel::aids};
/// The colour: plain, style (the activity's), accent, green, amber or blue.
inline constexpr Text aidsColour{"aidsColour", kChoice, "plain", "plain|style|accent|green|amber|blue", kSetting, Owner::aids, page::none,
                                 panel::aids};
// Each activity's own (adif_aids.h's Activity), after the key an earlier name for it: Social for Everyday, Chasing for Hunting,
// Portable for Activating; Satellite its own name ("aidsLevelSocial"; stored keys: never renamed). Contest's are no longer read.
/// How much the aids say: off, minimal, standard or more.
inline constexpr Family<Text> aidsLevel{Text{"aidsLevel", kChoice, "", "off|minimal|standard|more", kSetting, Owner::aids, page::none,
                                             panel::aids},
                                        "", "an activity (Social, Chasing, Portable or Satellite)"};
/// When the suggestions move on: at natural pauses, after each QSO, or only when asked (adif_aids.h's Timing).
inline constexpr Family<Text> aidsTiming{Text{"aidsTiming", kChoice, "", "pauses|after|manual", kSetting, Owner::aids, page::none,
                                              panel::aids},
                                         "", "an activity (Social, Chasing, Portable or Satellite)"};
/// The topics turned off, by id ("-" none; empty: those off at first).
inline constexpr Family<Text> aidsTopicsOff{Text{"aidsTopicsOff", kList, "", ",", kSetting, Owner::aids, page::none, panel::aids}, "",
                                            "an activity (Social, Chasing, Portable or Satellite)"};
/// How many earlier QSOs with the station are listed: 0, 1, 3 or 10.
inline constexpr Family<Text> aidsHistory{Text{"aidsHistory", kChoice, "", "0|1|3|10", kSetting, Owner::aids, page::none, panel::aids},
                                          "", "an activity (Social, Chasing, Portable or Satellite)"};

// MARK: - Static Map

/// The spot's line under the contact (its info).
inline constexpr Flag contactMapSpotInfo{"contactMapSpotInfo", kOnUnless0, kSetting, Owner::staticMap, page::none, panel::staticMap};
/// The map's height: the whole frame or window, or about 180, 280 or 420 points.
inline constexpr Text staticMapSize{"staticMapSize", kChoice, "fill", "fill|small|medium|large", kView, Owner::staticMap, page::none,
                                    panel::staticMap};
/// What it shows: the contact (and your station), the hunt's spots, your log's QSOs.
inline constexpr Text staticMapShow{"staticMapShow", kList, "contact", ",", kView, Owner::staticMap, page::none, panel::staticMap};
/// The overlays drawn over it: grids, countries, states, cqzones, ituzones, daynight.
inline constexpr Text staticMapOverlays{"staticMapOverlays", kList, "", ",", kView, Owner::staticMap, page::none, panel::staticMap};
/// What part of the world it shows: "" following the contact, the whole world, a continent, or the region chosen (mine).
inline constexpr Text staticMapRegion{"staticMapRegion", kChoice, "", "|world|na|sa|eu|af|as|oc|mine", kView, Owner::staticMap,
                                      page::none, panel::staticMap};
/// The region chosen by dragging a box: west,south,east,north in degrees (east past 180 when it crosses the date line).
inline constexpr Text staticMapMyRegion{"staticMapMyRegion", kText, "", "", kView, Owner::staticMap, page::none, panel::staticMap};
/// The colours of its dots, "" the standard one: the hunt's spots, the spot chosen in the Spots panel, your log's QSOs.
inline constexpr const char *kDotColours = "|red|orange|yellow|green|mint|teal|blue|purple|pink|brown|gray";
inline constexpr Text staticMapSpotsColour{"staticMapSpotsColour", kChoice, "", kDotColours, kView, Owner::staticMap, page::none,
                                           panel::staticMap};
inline constexpr Text staticMapChosenColour{"staticMapChosenColour", kChoice, "", kDotColours, kView, Owner::staticMap, page::none,
                                            panel::staticMap};
inline constexpr Text staticMapHistoryColour{"staticMapHistoryColour", kChoice, "", kDotColours, kView, Owner::staticMap, page::none,
                                             panel::staticMap};

// MARK: - Log Table

/// The columns hidden, by field.
inline constexpr Text tableHidden{"tableHidden", kList, "", ",", kView, Owner::logTable, page::none, panel::logTable};
/// The LoTW column (LoTW users' last upload) shown.
inline constexpr Flag tableLotw{"tableLotw", kOff, kView, Owner::logTable, page::none, panel::logTable};
/// The sort: "FIELD:a" or "FIELD:d"; empty the log's order.
inline constexpr Text tableSort{"tableSort", kText, "", "", kView, Owner::logTable, page::none, panel::logTable};
/// Its buttons hidden (Hide Buttons, in its frame's ⋯ menu and its right-click menus).
inline constexpr Flag tableButtonsHidden{"tableButtonsHidden", kOff, kView, Owner::logTable, page::none, panel::logTable};
/// The Log Table's filter bar hidden by its Filters button (its choices last the session; the search stays).
inline constexpr Flag tableFiltersHidden{"tableFiltersHidden", kOff, kView, Owner::logTable, page::none, panel::logTable};
/// The Logbook's panels shown at the table's right, by name ("details", "map", "summary", "awards"): details, and the first named of
/// the other three; "none" with every one off (empty reads as its default).
inline constexpr Text tablePanels{"tablePanels", kList, "details,map", ",", kView, Owner::logTable, page::none, panel::logTable};
/// The Summary's blocks, from its top, by name ("bands"), each with its form ("bands:table", "numbers"; bars) and its sort (":most",
/// ":order") when not its own; one arrangement for every log; "none" with none (empty reads as its default).
inline constexpr Text tableSummary{"tableSummary", kList, "glance,confirmed,overtime,bands,entities", ",", kView, Owner::logTable, page::none, panel::logTable};
/// The Awards' sources, from its top: "log", "lotw", "pota", "qrz-logbook", "clubsota", "eqsl-info"; "auto", this log and each site
/// whose account is set up; "none" with none.
inline constexpr Text tableAwards{"tableAwards", kList, "auto", ",", kView, Owner::logTable, page::none, panel::logTable};
/// This log's awards shown ("none" none), and those with a line for each band.
inline constexpr Text tableAwardsShown{"tableAwardsShown", kList, "dxcc,was,waz,vucc,pota", ",", kView, Owner::logTable, page::none, panel::logTable};
inline constexpr Text tableAwardsBands{"tableAwardsBands", kList, "", ",", kView, Owner::logTable, page::none, panel::logTable};
/// The toolbar items added once to an arrangement kept before they were in the default set (LogbookToolbar.mm), by identifier.
inline constexpr Text tableToolbarAdded{"tableToolbarAdded", kList, "", ",", kInternal, Owner::logTable, page::none, panel::logTable};
/// Their column's width, in points.
inline constexpr Number tableSideWidth{"tableSideWidth", 300, {200, 900}, kView, Owner::logTable, page::none, panel::logTable};
/// Where the Map, Summary or Awards is, from the Details: above them or below.
inline constexpr Text tableSidePlace{"tableSidePlace", kChoice, "above", "above|below", kView, Owner::logTable, page::none, panel::logTable};
/// Its share of the column's height, in percent.
inline constexpr Number tableSideShare{"tableSideShare", 40, {15, 85}, kView, Owner::logTable, page::none, panel::logTable};
/// The logs the Logbook showed last, newest first (its Log pop-up's Recent), by path; at most ten.
inline constexpr Text tableRecent{"tableRecent", kList, "", "|", kInternal, Owner::logTable, page::none, panel::none};

// MARK: - Spots

/// Kept by earlier versions, before the hunt: the program the Spots panel listed (POTA, WWFF, SPOTHOLE, CLUBSOTA).
inline constexpr Retired spotsProgram{"spotsProgram", State::stored, Owner::activationsSpots, "the program the Spots panel listed"};
/// Kept by earlier versions, before the hunt: Spothole's program the Spots panel showed.
inline constexpr Retired spotsSpotholeProgram{"spotsSpotholeProgram", State::stored, Owner::activationsSpots,
                                              "Spothole's program the Spots panel showed"};
/// The hunt's ticks (adif_hunt.h): DX, POTA, WWFF, GRIDS, P2P, WATCH; empty, every spot. One hunt everywhere: the Spots panel's
/// and the Map's On the Air.
inline constexpr Text huntTicks{"huntTicks", kList, "", ",", kSetting, Owner::activationsSpots, page::none, panel::activationsSpots};
/// The hunt's Needed: all, first (the needed first) or only (only the needed).
inline constexpr Text huntNeeded{"huntNeeded", kChoice, "all", "all|first|only", kSetting, Owner::activationsSpots, page::none,
                                 panel::activationsSpots};
/// The Spots panel's filters hidden (its Filters button): the hunt's ticks, Needed, the mode and Submode, the band strip.
inline constexpr Flag spotsFiltersHidden{"spotsFiltersHidden", kOff, kView, Owner::activationsSpots, page::none, panel::activationsSpots};
/// The Spots panel's buttons hidden (Hide Buttons).
inline constexpr Flag spotsButtonsHidden{"spotsButtonsHidden", kOff, kView, Owner::activationsSpots, page::none, panel::activationsSpots};
/// The Spots panel's columns shown, in order, by id (age, call, khz, mode, submode, what, needed, dist, brg, country, grid, cq, itu,
/// spotter, source, comments); empty, its first ten as they came (Reset Columns).
inline constexpr Text spotsColumns{"spotsColumns", kList, "", ",", kView, Owner::activationsSpots, page::none, panel::activationsSpots};

// MARK: - Clocks

/// The time zones, in order: "UTC", "local" or IANA names; empty: UTC and local.
inline constexpr Text clockZones{"clockZones", kList, "UTC,local", ",", kSetting, Owner::clocks, page::none, panel::clocks};
/// Each clock's look: "UTC size=large;America/Chicago style=analog face=dial colour=red".
inline constexpr Text clockLooks{"clockLooks", kText, "", "", kSetting, Owner::clocks, page::none, panel::clocks};

// MARK: - Operating view

/// The arrangement (adif_layout's JSON).
inline constexpr Text consoleLayout{"consoleLayout", kJson, "", "", kView, Owner::console, page::none, panel::console};
/// The layout chosen: a built-in's id, or "mine:" and a name (an earlier version's, "style:" and a style's id).
inline constexpr Text consoleLayoutPreset{"consoleLayoutPreset", kText, "", "", kSetting, Owner::console, page::none, panel::console};
/// Your layouts, named (JSON).
inline constexpr Text consoleLayouts{"consoleLayouts", kJson, "", "", kView, Owner::console, page::none, panel::console};
/// The built-in and your layouts as you adjusted them (JSON).
inline constexpr Text consoleLayoutsAdjusted{"consoleLayoutsAdjusted", kJson, "", "", kView, Owner::console, page::none, panel::console};
/// An operating style's own layout, as an earlier version's Save kept it (JSON), the style's id capitalised: read once, to be one of
/// your layouts, and left as it is.
inline constexpr Family<Text> consoleStyleLayout{Text{"consoleStyleLayout", kJson, "", "", kSetting, Owner::console, page::none, panel::map}, "",
                                                 "a style (Social)"};
/// The operating styles' own layouts were made layouts of yours (written once, when there was one).
inline constexpr Flag consoleStyleLayoutsMoved{"consoleStyleLayoutsMoved", kOff, kInternal, Owner::console, page::none, panel::none};
/// Kept by earlier versions: whether an operating style arranged the panels. A style changes only the map.
inline constexpr Retired stylesArrangePanels{"stylesArrangePanels", State::stored, Owner::console, "whether a style arranged the panels"};
/// Kept by 1.7 and earlier, before the console's arrangement: the built-in layout chosen, by its index; read until the
/// console's arrangement is first kept.
inline constexpr Number layoutPreset{"layoutPreset", 0, unbounded, kSetting, Owner::console, page::none, panel::none, kKeptByNone,
                                     State::moved};
/// Kept by 1.7 and earlier, before the console's arrangement: what each place showed (adif_layout's migrate).
inline constexpr Text layoutItemsV3{"layoutItemsV3", kList, "", ",", kInternal, Owner::console, page::none, panel::none, kKeptByNone,
                                    State::moved};
// Kept by 1.8 and earlier, before the Map's panes were in the arrangement: each shown ("1") or hidden ("0"); moved into the
// arrangement, then cleared.
/// The Map's sidebar shown, as 1.8 and earlier kept it.
inline constexpr Flag mapSidebar{"mapSidebar", kOff, kView, Owner::console, page::none, panel::none, kKeptByNone, State::moved};
/// The Map's list shown, as 1.8 and earlier kept it.
inline constexpr Flag mapList{"mapList", kOff, kView, Owner::console, page::none, panel::none, kKeptByNone, State::moved};
/// The Map's selected panel shown, as 1.8 and earlier kept it.
inline constexpr Flag mapSelected{"mapSelected", kOff, kView, Owner::console, page::none, panel::none, kKeptByNone, State::moved};

// MARK: - Interactive Map: its workflows, views and lists

/// The workflow: 0 History, 1 On the Air (an earlier version's 2 DX Chase and 3 POTA read once into On the Air: Workflows.mm,
/// mergeOldWorkflows).
inline constexpr Number mapWorkflow{"mapWorkflow", 0, {0, 1}, kView, Owner::map, page::none, panel::map, kKeptBySetup};
/// The Quick View chosen (its index in the workflow's); -1 when the layers changed after it was chosen.
inline constexpr Number mapQuickView{"mapQuickView", 0, {-1, 99}, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// Your Quick Views (JSON: each its name, workflow, lens and the settings it keeps).
inline constexpr Text mapUserViews{"mapUserViews", kJson, "", "", kView, Owner::map, page::none, panel::map};
/// What each workflow keeps of its own: "mapWf", the workflow's number, then the key ("mapWf1mapShowSpots").
inline constexpr Family<Text> mapWf{Text{"mapWf", kText, "", "", kView, Owner::map, page::none, panel::map}, "", "a workflow's number and a key"};
/// A workflow's own values were kept: "mapWf1Saved".
inline constexpr Family<Flag> mapWfSaved{Flag{"mapWf", kOff, kInternal, Owner::map, page::none, panel::map}, "Saved", "a workflow's number"};
/// The Map's two set-ups (Setups.mm), the World Map view's and the Operating view's, each its own values of the keys a workflow or a
/// style keeps: "mapSetup", the set-up ("WorldMap", "Operating"), then a key, kept while the other is in force; the Operating set-up's
/// workflows keep theirs after "OperatingWf" and the workflow's number (the World Map's in mapWf).
inline constexpr Family<Text> mapSetup{Text{"mapSetup", kText, "", "", kView, Owner::map, page::none, panel::map}, "",
                                       "a set-up and a key, or OperatingWf, a workflow's number and a key"};
/// A set-up's own values were kept: "mapSetupOperatingSaved", "mapSetupOperatingWf1Saved".
inline constexpr Family<Flag> mapSetupSaved{Flag{"mapSetup", kOff, kInternal, Owner::map, page::none, panel::map}, "Saved",
                                            "a set-up, or OperatingWf and a workflow's number"};
/// The set-up the Map's keys hold now: 0 the World Map view's, 1 the Operating view's.
inline constexpr Number mapSetupInForce{"mapSetupInForce", 0, {0, 1}, kInternal, Owner::map, page::none, panel::map};
/// Kept by earlier versions, which had operating styles: the one the Operating set-up was last set up for.
inline constexpr Retired mapSetupStyle{"mapSetupStyle", State::stored, Owner::map,
                                       "the operating style the Operating set-up was set up for"};
/// Kept by earlier versions: the operating style chosen (social, chasing, contest, portable). Read once, when the hunt is first
/// read: Chasing is the hunt DX with Needed first; then removed.
inline constexpr Text mapOperatingStyle{"mapOperatingStyle", kChoice, "", "social|chasing|contest|portable", kInternal, Owner::map,
                                        page::none, panel::none, kKeptByNone, State::moved};
/// Kept by earlier versions: what each operating style kept, "mapStyle" and the style ("Social") then a key, or "Saved"; its own
/// defaults (Save) after "Mine".
inline constexpr Record mapStyle{"mapStyle", "a style (Social), then a key, Saved, Mine, or Mine and a key", kSetting, Owner::map, page::none,
                                 panel::map, State::stored};
/// QSO markers shown (the sidebar's Contacts).
inline constexpr Flag mapContacts{"mapContacts", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// Contact paths shown (the sidebar's Lines).
inline constexpr Flag mapPaths{"mapPaths", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// The home station shown (the sidebar's Mine).
inline constexpr Flag mapMine{"mapMine", kOn, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// Colour by: 0 confirmation, 1 band, 2 mode, 3 QSO count, 4 the year first worked.
inline constexpr Number mapColorBy{"mapColorBy", 0, {0, 4}, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// The list under the map: 0 Selected, 1 Contacts, 2 Parks, 3 Spots, 4 Recent, 5 Issues, 6 DXCC.
inline constexpr Number mapListKind{"mapListKind", 0, {0, 7}, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// The list's rows from: 0 the filters, 1 the view, 2 the log.
inline constexpr Number mapListFrom{"mapListFrom", 0, {0, 2}, kView, Owner::map, page::none, panel::map};
/// The list's grid filter.
inline constexpr Text mapListGrid{"mapListGrid", kText, "", "", kView, Owner::map, page::none, panel::map};
/// Distances in miles ("mi") or kilometres (anything else).
inline constexpr Text mapListUnits{"mapListUnits", kChoice, "km", "mi|km", kSetting, Owner::map, page::none, panel::map};
/// The list's rows a page (its popup's tags; another number the popup's 50).
inline constexpr Number mapListPageSize{"mapListPageSize", 0, unbounded, kView, Owner::map, page::none, panel::map};
/// The list's Within (its popup's tag, kilometres or miles; another number Any).
inline constexpr Number mapListWithin{"mapListWithin", 0, unbounded, kView, Owner::map, page::none, panel::map};
/// Each list kind's columns: "mapListColumns" and the kind's number.
inline constexpr Family<Text> mapListColumns{Text{"mapListColumns", kList, "", ",", kView, Owner::map, page::none, panel::map,
                                                  kResetByListColumns},
                                             "", "a list kind"};
/// Each list kind's sort ("-" first: descending): "mapListSort" and the kind's number.
inline constexpr Family<Text> mapListSort{Text{"mapListSort", kText, "", "", kView, Owner::map, page::none, panel::map, kResetByListColumns},
                                          "", "a list kind"};
// The panes' sizes in points (0: as at first).
/// The list's height.
inline constexpr Decimal mapListHeight{"mapListHeight", 0, 600, kView, Owner::map, page::none, panel::map};
/// The sidebar's width.
inline constexpr Decimal mapSidebarWidth{"mapSidebarWidth", 0, 380, kView, Owner::map, page::none, panel::map};
/// The selected panel's width.
inline constexpr Decimal mapSelectedWidth{"mapSelectedWidth", 0, 480, kView, Owner::map, page::none, panel::map};
// The sidebar's and the selected panel's cards, by name.
/// The cards closed that are open at first.
inline constexpr Text mapSectionsClosed{"mapSectionsClosed", kList, "", ",", kView, Owner::map, page::none, panel::map};
/// The cards opened that are closed at first.
inline constexpr Text mapSectionsOpen{"mapSectionsOpen", kList, "", ",", kView, Owner::map, page::none, panel::map};
/// The sidebar's cards, in order.
inline constexpr Text mapSidebarOrder{"mapSidebarOrder", kList, "", ",", kView, Owner::map, page::none, panel::map};
/// The selected panel's cards, in order.
inline constexpr Text mapPanelOrder{"mapPanelOrder", kList, "", ",", kView, Owner::map, page::none, panel::map};
/// The Layers section's groups closed, by name.
inline constexpr Text mapLayerGroupsClosed{"mapLayerGroupsClosed", kList, "", ",", kView, Owner::map, page::none, panel::map};
/// The selected panel's Details card open (closed at first).
inline constexpr Flag mapDetailsOpen{"mapDetailsOpen", kOff, kView, Owner::map, page::none, panel::map};
/// The selected panel's Recent card closed (open at first).
inline constexpr Flag mapRecentClosed{"mapRecentClosed", kOff, kView, Owner::map, page::none, panel::map};
/// The selected panel's Bands card closed (open at first).
inline constexpr Flag mapBandsClosed{"mapBandsClosed", kOff, kView, Owner::map, page::none, panel::map};
/// The selected panel's Awards card closed (open at first).
inline constexpr Flag mapAwardsClosed{"mapAwardsClosed", kOff, kView, Owner::map, page::none, panel::map};
/// The legend's entries hidden, by id.
inline constexpr Text mapLegendHidden{"mapLegendHidden", kList, "", ",", kView, Owner::map, page::none, panel::map};
/// The filter bar shown under the Map's toolbar, or its row in a frame (Show Filter Bar, the row's Filters button).
inline constexpr Flag mapFilterBar{"mapFilterBar", kOn, kView, Owner::map, page::none, panel::map};
/// The toolbar items added once to an arrangement kept before they were in the default set (MapToolbar.mm), by identifier.
inline constexpr Text mapToolbarAdded{"mapToolbarAdded", kList, "", ",", kInternal, Owner::map, page::none, panel::map};
/// Home: "lon,lat,zoom"; empty your station.
inline constexpr Text mapHomeView{"mapHomeView", kList, "", ",", kSetting, Owner::map, page::none, panel::map};
/// The watch list: calls, prefixes and references (adif_world's watchList).
inline constexpr Text mapWatch{"mapWatch", kText, "", "", kSetting, Owner::map, page::none, panel::map};
/// The satellites watched for their passes, by catalog number.
inline constexpr Text mapWatchSatellites{"mapWatchSatellites", kList, "", ",", kSetting, Owner::map, page::none, panel::map};
/// The projection: 0 Equirectangular ... 3 the globe.
inline constexpr Number mapProjection{"mapProjection", 0, {0, 3}, kSetting, Owner::map, page::none, panel::map};
/// The base map's terrain: 0 none, 1 shaded, 2 strong (Layers → Base map).
inline constexpr Number mapTerrain{"mapTerrain", 0, {0, 2}, kSetting, Owner::map, page::none, panel::map};
/// The terrain's strength chosen, kept while the terrain is off: 0 subtle, 1 strong (never chosen: mapTerrain's).
inline constexpr Number mapTerrainStrength{"mapTerrainStrength", 0, {0, 1}, kSetting, Owner::map, page::none, panel::map};
/// The programs (IOTA, SOTA...) hidden on the map, as kept once you chose (mapHiddenProgramsSet).
inline constexpr Text mapHiddenPrograms{"mapHiddenPrograms", kList, "", ",", kView, Owner::map, page::none, panel::map};
/// "1" once you chose the programs hidden; until then IOTA is hidden.
inline constexpr Text mapHiddenProgramsSet{"mapHiddenProgramsSet", kText, "", "", kInternal, Owner::map, page::none, panel::map};
/// The programs hidden before a Quick View showed them all.
inline constexpr Text mapHiddenProgramsBefore{"mapHiddenProgramsBefore", kList, "", ",", kInternal, Owner::map, page::none, panel::map};

// MARK: - Interactive Map: its layers (Layers' Show, Overlay and Labels boxes)

/// Grid squares' Show: the squares worked.
inline constexpr Flag mapSquares{"mapSquares", kOn, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// Grid squares' Overlay: the grid.
inline constexpr Flag mapGrid{"mapGrid", kOn, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// Grid squares' Labels: the squares' names.
inline constexpr Flag mapLabels{"mapLabels", kOn, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// Countries' Show: the countries worked.
inline constexpr Flag mapDxcc{"mapDxcc", kOn, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// Countries' Overlay: every country outlined.
inline constexpr Flag mapCountries{"mapCountries", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// Countries' Labels: their names.
inline constexpr Flag mapCountryLabels{"mapCountryLabels", kOn, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// US states' Show: the states worked.
inline constexpr Flag mapShowStates{"mapShowStates", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// US states' Overlay: every state.
inline constexpr Flag mapUsStates{"mapUsStates", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// US states' Labels.
inline constexpr Flag mapStateLabels{"mapStateLabels", kOn, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// US counties' Show: the counties worked.
inline constexpr Flag mapShowCounties{"mapShowCounties", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// US counties' Overlay: every county.
inline constexpr Flag mapCounties{"mapCounties", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// US counties' Labels.
inline constexpr Flag mapCountyLabels{"mapCountyLabels", kOn, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// CQ zones' Show: the zones worked.
inline constexpr Flag mapShowCq{"mapShowCq", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// CQ zones' Overlay: every zone.
inline constexpr Flag mapCqZones{"mapCqZones", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// CQ zones' Labels.
inline constexpr Flag mapCqLabels{"mapCqLabels", kOn, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// ITU zones' Show: the zones worked.
inline constexpr Flag mapShowItu{"mapShowItu", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// ITU zones' Overlay: every zone.
inline constexpr Flag mapItuZones{"mapItuZones", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// ITU zones' Labels.
inline constexpr Flag mapItuLabels{"mapItuLabels", kOn, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// POTA's Show: the parks worked (never set: mapParks).
inline constexpr Flag mapShowPota{"mapShowPota", kOn, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// POTA's Overlay: every park.
inline constexpr Flag mapPota{"mapPota", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// POTA's Labels: the parks' references.
inline constexpr Flag mapPotaLabels{"mapPotaLabels", kOn, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// The Parks box of versions before the layers' boxes, which POTA's Show took over: read as mapShowPota's default, never written.
inline constexpr Flag mapParks{"mapParks", kOn, kView, Owner::map, page::none, panel::none, kKeptByNone, State::moved};
/// IOTA's Show: the IOTA groups worked.
inline constexpr Flag mapShowIota{"mapShowIota", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// IOTA's Overlay: every IOTA group.
inline constexpr Flag mapIota{"mapIota", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// IOTA's Labels.
inline constexpr Flag mapIotaLabels{"mapIotaLabels", kOn, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// Cities' Overlay: the cities (they have no Show box).
inline constexpr Flag mapCities{"mapCities", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// Cities' Labels: their names.
inline constexpr Flag mapCityLabels{"mapCityLabels", kOn, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// Spots shown (their All box).
inline constexpr Flag mapShowSpots{"mapShowSpots", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// The lines from the spotters (the Spots card's box).
inline constexpr Flag mapSpotLines{"mapSpotLines", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// Spots' Labels: the calls.
inline constexpr Flag mapSpotLabels{"mapSpotLabels", kOn, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// The contact in New QSO, marked until it is logged. Kept by no workflow, view or style: choosing one leaves it as it is.
inline constexpr Flag mapShowNewQso{"mapShowNewQso", kOn, kView, Owner::map, page::none, panel::map};
/// The amateur satellites where they are now (their All box). Theirs too are kept by no workflow, view or style.
inline constexpr Flag mapSatellites{"mapSatellites", kOff, kView, Owner::map, page::none, panel::map};
/// Satellites' Labels: their names.
inline constexpr Flag mapSatelliteLabels{"mapSatelliteLabels", kOn, kView, Owner::map, page::none, panel::map};
/// The tracks of every satellite shown: its next orbits over the ground. The chosen one's always shows.
inline constexpr Flag mapSatelliteTracks{"mapSatelliteTracks", kOff, kView, Owner::map, page::none, panel::map};
/// The coverage of every satellite shown: each one's footprint, in its type's colour.
inline constexpr Flag mapSatelliteCoverage{"mapSatelliteCoverage", kOff, kView, Owner::map, page::none, panel::map};
/// The boxes under Satellites until the chosen one's footprint, track and height always showed.
inline constexpr Retired mapSatelliteFootprint{"mapSatelliteFootprint", State::stored, Owner::map, "whether the chosen satellite's footprint showed"};
inline constexpr Retired mapSatelliteTrack{"mapSatelliteTrack", State::stored, Owner::map, "whether the chosen satellite's track showed"};
inline constexpr Retired mapSatellitesInOrbit{"mapSatellitesInOrbit", State::stored, Owner::map, "whether satellites stood at their height"};
/// The grey line (Settings → Map Display too).
inline constexpr Flag mapGreyLine{"mapGreyLine", kOff, kView, Owner::mapDisplay, page::mapDisplay, panel::map,
                                  kKeptByWorkflow | kResetByMapDisplay};
/// Day and night shaded (Settings → Map Display too).
inline constexpr Flag mapDayNight{"mapDayNight", kOff, kView, Owner::mapDisplay, page::mapDisplay, panel::map,
                                  kKeptByWorkflow | kResetByMapDisplay};
/// Space weather (NOAA SWPC).
inline constexpr Flag mapSolar{"mapSolar", kOff, kView, Owner::map, page::none, panel::map, kKeptBySetup};
/// The aurora.
inline constexpr Flag mapAurora{"mapAurora", kOff, kView, Owner::map, page::none, panel::map, kKeptBySetup};
/// The NCDXF beacons.
inline constexpr Flag mapBeacons{"mapBeacons", kOff, kView, Owner::map, page::none, panel::map, kKeptBySetup};
/// The spots' heat map.
inline constexpr Flag mapSpotHeat{"mapSpotHeat", kOff, kView, Owner::map, page::none, panel::map};

// MARK: - Interactive Map: More Filters, the dates and the spots' filters

// The places shown (More Filters); each kept by a saved Quick View, and cleared by the Map's Clear and More Filters' Clear.
/// The continents shown.
inline constexpr Text mapFilterContinents{"mapFilterContinents", kList, "", ",", kView, Owner::map, page::none, panel::map,
                                          kKeptByView | kResetByMapClear | kResetByMoreFilters};
/// The DXCC entities shown (";" between).
inline constexpr Text mapFilterDxcc{"mapFilterDxcc", kList, "", ";", kView, Owner::map, page::none, panel::map,
                                    kKeptByView | kResetByMapClear | kResetByMoreFilters};
/// The CQ zones shown.
inline constexpr Text mapFilterCq{"mapFilterCq", kList, "", ",", kView, Owner::map, page::none, panel::map,
                                  kKeptByView | kResetByMapClear | kResetByMoreFilters};
/// The ITU zones shown.
inline constexpr Text mapFilterItu{"mapFilterItu", kList, "", ",", kView, Owner::map, page::none, panel::map,
                                   kKeptByView | kResetByMapClear | kResetByMoreFilters};
/// The US states shown.
inline constexpr Text mapFilterStates{"mapFilterStates", kList, "", ",", kView, Owner::map, page::none, panel::map,
                                      kKeptByView | kResetByMapClear | kResetByMoreFilters};
/// The US counties shown (";" between).
inline constexpr Text mapFilterCounties{"mapFilterCounties", kList, "", ";", kView, Owner::map, page::none, panel::map,
                                        kKeptByView | kResetByMapClear | kResetByMoreFilters};
/// The regions shown.
inline constexpr Text mapFilterRegions{"mapFilterRegions", kList, "", ",", kView, Owner::map, page::none, panel::map,
                                       kKeptByView | kResetByMapClear | kResetByMoreFilters};
/// The POTA locations shown.
inline constexpr Text mapFilterPota{"mapFilterPota", kList, "", ",", kView, Owner::map, page::none, panel::map,
                                    kKeptByView | kResetByMapClear | kResetByMoreFilters};
/// Only what is within so many kilometres of home.
inline constexpr Decimal mapFilterWithinKm{"mapFilterWithinKm", 1, 0, kView, Owner::map, page::none, panel::map,
                                           kKeptByView | kResetByMapClear | kResetByMoreFilters};
/// The records shown: 0 all, 1 confirmed, 2 not confirmed, 3 new.
inline constexpr Number mapFilterRecords{"mapFilterRecords", 0, {0, 3}, kView, Owner::map, page::none, panel::map,
                                         kKeptByView | kResetByMapClear | kResetByMoreFilters};
/// The satellites shown: "" all, "above" those over your horizon, "fm", "linear", "digital", "*" any (the log's satellite QSOs), else
/// one's name.
inline constexpr Text mapFilterSatellite{"mapFilterSatellite", kText, "", "", kView, Owner::map, page::none, panel::map,
                                         kKeptByView | kResetByMapClear};
/// The satellites shown by whether they work: "" all but the inactive, "active", "partial",
/// "telemetry", "notheard", "inactive", "all".
inline constexpr Text mapFilterSatelliteState{"mapFilterSatelliteState", kText, "", "", kView, Owner::map, page::none, panel::map,
                                              kKeptByView | kResetByMapClear};
/// The place filters limit the POTA parks not worked too (POTA's Overlay).
inline constexpr Flag mapFilterParks{"mapFilterParks", kOff, kView, Owner::map, page::none, panel::map, kKeptByView};
/// The dates' own range: from, "YYYY-MM-DD".
inline constexpr Text mapDateFrom{"mapDateFrom", kText, "", "", kView, Owner::map, page::none, panel::map, kKeptByView};
/// The dates' own range: to, "YYYY-MM-DD".
inline constexpr Text mapDateTo{"mapDateTo", kText, "", "", kView, Owner::map, page::none, panel::map, kKeptByView};
/// How old the spots shown may be: an index of the ages (4: 30 minutes).
inline constexpr Number mapSpotsAgeAt{"mapSpotsAgeAt", 4, {0, 9}, kView, Owner::map, page::none, panel::map};
/// The spots' sources unticked.
inline constexpr Text mapSpotsHidden{"mapSpotsHidden", kList, "", ",", kView, Owner::map, page::none, panel::map};
/// Only one station's spots (Who hears).
inline constexpr Flag mapSpotsOnly{"mapSpotsOnly", kOff, kView, Owner::map, page::none, panel::map};
/// The station Who hears shows, by its call.
inline constexpr Text mapSpotsOnlyCall{"mapSpotsOnlyCall", kText, "", "", kView, Owner::map, page::none, panel::map};
/// Kept by earlier versions: the program On the Air's spots were kept to ("-" plain DX). Read once, when the hunt is first read
/// (POTA and WWFF their ticks, plain DX the DX tick, when nothing is ticked yet); then removed.
inline constexpr Text mapSpotsProgram{"mapSpotsProgram", kChoice, "", "|-|POTA|a program", kInternal, Owner::map, page::none, panel::none,
                                      kKeptByNone, State::moved};
/// Only DX spots.
inline constexpr Flag mapSpotsDxOnly{"mapSpotsDxOnly", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// Only spots of the stations named here (More Filters' Spotted).
inline constexpr Text mapSpotsStations{"mapSpotsStations", kList, "", ",", kView, Owner::map, page::none, panel::map,
                                       kResetByMoreFilters};
/// Only spots heard by the spotters named here (More Filters' Heard by).
inline constexpr Text mapSpotsSpotters{"mapSpotsSpotters", kList, "", ",", kView, Owner::map, page::none, panel::map,
                                       kResetByMoreFilters};
/// The parks shown: POTA's locations ("*" all).
inline constexpr Text mapParkPlaces{"mapParkPlaces", kList, "", ",", kView, Owner::map, page::none, panel::map};
/// The parks shown: their counties (";" between).
inline constexpr Text mapParkCounties{"mapParkCounties", kList, "", ";", kView, Owner::map, page::none, panel::map};

// MARK: - Map Display (Settings → Map Display, and some in the Map's sidebar)

/// The palette: 0 Standard ... 4 Night (red).
inline constexpr Number mapPalette{"mapPalette", 0, {0, 4}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::map,
                                   kKeptBySetup | kResetByMapDisplay};
/// Markers' size: 0 small ... 3 extra large.
inline constexpr Number mapMarkerSize{"mapMarkerSize", 1, {0, 3}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none,
                                      kResetByMapDisplay};
/// Markers' shape: 0 by layer, 1 circles, 2 squares.
inline constexpr Number mapMarkerShape{"mapMarkerShape", 0, {0, 2}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none,
                                       kResetByMapDisplay};
/// Contacts' markers: 0 pins, 1 dots, 2 crosshairs.
inline constexpr Number mapContactMarker{"mapContactMarker", 0, {0, 2}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none,
                                         kResetByMapDisplay};
/// Grid squares' fill: 0 solid, 1 see-through, 2 outlines.
inline constexpr Number mapSquareFill{"mapSquareFill", 0, {0, 2}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none,
                                      kResetByMapDisplay};
/// Other areas' shade: 0 light, 1 medium, 2 strong.
inline constexpr Number mapAreaShade{"mapAreaShade", 1, {0, 2}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::map,
                                     kResetByMapDisplay};
/// Hatch what isn't confirmed.
inline constexpr Flag mapHatch{"mapHatch", kOff, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none, kResetByMapDisplay};
/// Lines' style: 0 solid, 1 dashed, 2 dotted.
inline constexpr Number mapLineStyle{"mapLineStyle", 0, {0, 2}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none,
                                     kResetByMapDisplay};
/// Lines' width: 0 thin ... 2 thick.
inline constexpr Number mapLineWidth{"mapLineWidth", 1, {0, 2}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none,
                                     kResetByMapDisplay};
/// Lines' strength: 0 faint ... 2 solid.
inline constexpr Number mapLineOpacity{"mapLineOpacity", 1, {0, 2}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none,
                                       kResetByMapDisplay};
/// Lines arched over the globe.
inline constexpr Flag mapArcs{"mapArcs", kOn, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none, kResetByMapDisplay};
/// The spotters: 0 hidden, 1 faint grey, 2 markers, 3 with calls (never set: as mapSpotters says).
inline constexpr Number mapSpotterStyle{"mapSpotterStyle", 2, {0, 3}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none,
                                        kResetByMapDisplay};
/// The spotters' lines: 0 the spot's colour, 1 faint, 2 faint grey.
inline constexpr Number mapSpotLineStyle{"mapSpotLineStyle", 0, {0, 2}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none,
                                         kResetByMapDisplay};
/// A spot's label shows its mode.
inline constexpr Flag mapSpotLabelMode{"mapSpotLabelMode", kOn, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none,
                                       kResetByMapDisplay};
/// A spot's label shows its frequency.
inline constexpr Flag mapSpotLabelFreq{"mapSpotLabelFreq", kOff, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none,
                                       kResetByMapDisplay};
/// A spot's label shows the time since it was spotted.
inline constexpr Flag mapSpotLabelAge{"mapSpotLabelAge", kOn, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none,
                                      kResetByMapDisplay};
/// A spot's label shows when it was last heard.
inline constexpr Flag mapSpotLabelTime{"mapSpotLabelTime", kOff, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none,
                                       kResetByMapDisplay};
/// A spot's label shows its signal report.
inline constexpr Flag mapSpotLabelSnr{"mapSpotLabelSnr", kOn, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none,
                                      kResetByMapDisplay};
/// Older spots faded.
inline constexpr Flag mapSpotFade{"mapSpotFade", kOn, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none, kResetByMapDisplay};
/// The spot rate shown.
inline constexpr Flag mapSpotRate{"mapSpotRate", kOff, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none, kResetByMapDisplay};
/// The most spots kept for Last heard: 0 no limit, 1 100,000, 2 50,000, 3 20,000, 4 5,000 (adif::kSpotsKept); none older than a day.
inline constexpr Number mapSpotsKept{"mapSpotsKept", 0, {0, 4}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none,
                                     kResetByMapDisplay};
/// The spotters as versions before "Faint grey" kept them: 0 hidden, 1 markers, 2 with calls. Read as mapSpotterStyle's default,
/// never written.
inline constexpr Number mapSpotters{"mapSpotters", 0, {0, 2}, kSetting, Owner::mapDisplay, page::none, panel::none, kResetByMapDisplay,
                                    State::moved};
/// Parks with an outline: 0 badge and outline, 1 outline only.
inline constexpr Number mapParkOutlines{"mapParkOutlines", 0, {0, 1}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none,
                                        kResetByMapDisplay};
/// The sun at: 0 now, 1 the selected QSO's time.
inline constexpr Number mapSunTime{"mapSunTime", 0, {0, 1}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none,
                                   kResetByMapDisplay};
/// The satellites' height over the globe: 0 representative (every one three times its own, adif::liftedPoint), 1 true to scale,
/// 2 none: on the ground.
inline constexpr Number mapSatelliteHeight{"mapSatelliteHeight", 0, {0, 2}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none,
                                           kResetByMapDisplay};
/// A satellite's track: how far ahead (the next orbit, three, a day).
inline constexpr Number mapSatelliteTrackLength{"mapSatelliteTrackLength", 0, {0, 2}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none,
                                           kResetByMapDisplay};
/// Its line: solid, dashed, dotted.
inline constexpr Number mapSatelliteTrackStyle{"mapSatelliteTrackStyle", 1, {0, 2}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none,
                                           kResetByMapDisplay};
/// Its width: thin, medium, thick.
inline constexpr Number mapSatelliteTrackWidth{"mapSatelliteTrackWidth", 1, {0, 2}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none,
                                           kResetByMapDisplay};
/// Its colour: 0 its type's, 1 the highlight's, 2 one of its own for each satellite; 3 to 11 one for all (red, orange, yellow, green,
/// teal, blue, purple, pink, white).
inline constexpr Number mapSatelliteTrackColour{"mapSatelliteTrackColour", 0, {0, 11}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none,
                                           kResetByMapDisplay};
/// The base map's lines: 0 strong, 1 subtle, 2 faint.
inline constexpr Number mapReference{"mapReference", 1, {0, 2}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none,
                                     kResetByMapDisplay};
/// Where the legend is: 0 hidden, 1 bottom left ... 4.
inline constexpr Number mapLegend{"mapLegend", 1, {0, 4}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::map, kResetByMapDisplay};
/// The legend's layout: 0 a column, 1 across the map.
inline constexpr Number mapLegendLayout{"mapLegendLayout", 0, {0, 1}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none,
                                        kResetByMapDisplay};
/// The map's text: 0 standard, 1 large.
inline constexpr Number mapTextSize{"mapTextSize", 0, {0, 1}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none,
                                    kKeptBySetup | kResetByMapDisplay};
/// Country flags shown.
inline constexpr Flag mapFlags{"mapFlags", kOn, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none, kResetByMapDisplay};
/// What is chosen spotlit.
inline constexpr Flag mapSpotlight{"mapSpotlight", kOff, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none, kResetByMapDisplay};
/// Distance rings from your grid.
inline constexpr Flag mapRings{"mapRings", kOff, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none,
                               kKeptBySetup | kResetByMapDisplay};
/// Which of Map Appearance's cards were open, as earlier versions kept it; no code reads it (Map Display's groups are always open).
inline constexpr Retired mapStyleGroupsOpen{"mapStyleGroupsOpen", State::stored, Owner::mapDisplay, "Map Appearance's cards open"};

// MARK: - Sync Activity and capture (Applications, Sync)

/// Capture starts when Nextpad++ does.
inline constexpr Flag monitorAutoStart{"monitorAutoStart", kOff, kSetting, Owner::syncActivity, page::sync, panel::syncActivity};
/// Messages from other computers accepted.
inline constexpr Flag monitorRemote{"monitorRemote", kOff, kSetting, Owner::syncActivity, page::applications, panel::none};
/// The log captured QSOs go to (its path).
inline constexpr Text monitorTarget{"monitorTarget", kText, "", "", kSetting, Owner::syncActivity, page::none, panel::syncActivity};
/// Sync Activity's buttons hidden (Hide Buttons).
inline constexpr Flag activityButtonsHidden{"activityButtonsHidden", kOff, kView, Owner::syncActivity, page::none, panel::syncActivity};
/// How far each watched file was read: its inode and offset, "inode:offset", "|" between.
inline constexpr Text monitorFileOffsets{"monitorFileOffsets", kList, "", "|", kInternal, Owner::syncActivity, page::none, panel::none};
// What Sync Activity listened to in 1.10 and earlier, before Settings → Applications (when it was Monitor): read once by
// adif_applications' load when no applications are kept, never written.
/// WSJT-X's source on, as 1.10 and earlier kept it.
inline constexpr Flag monitorWsjtx{"monitorWsjtx", kOn, kSetting, Owner::applications, page::none, panel::none, kKeptByNone, State::moved};
/// WSJT-X's port, as 1.10 and earlier kept it.
inline constexpr Number monitorWsjtxPort{"monitorWsjtxPort", 0, unbounded, kSetting, Owner::applications, page::none, panel::none,
                                         kKeptByNone, State::moved};
/// The ADIF over UDP source on, as 1.10 and earlier kept it.
inline constexpr Flag monitorAdif{"monitorAdif", kOn, kSetting, Owner::applications, page::none, panel::none, kKeptByNone, State::moved};
/// The ADIF over UDP source's port, as 1.10 and earlier kept it.
inline constexpr Number monitorAdifPort{"monitorAdifPort", 0, unbounded, kSetting, Owner::applications, page::none, panel::none,
                                        kKeptByNone, State::moved};
/// N1MM Logger+'s source on, as 1.10 and earlier kept it.
inline constexpr Flag monitorN1mm{"monitorN1mm", kOff, kSetting, Owner::applications, page::none, panel::none, kKeptByNone, State::moved};
/// N1MM Logger+'s port, as 1.10 and earlier kept it.
inline constexpr Number monitorN1mmPort{"monitorN1mmPort", 0, unbounded, kSetting, Owner::applications, page::none, panel::none,
                                        kKeptByNone, State::moved};
/// The logger commands over TCP source on, as 1.10 and earlier kept it.
inline constexpr Flag monitorTcp{"monitorTcp", kOff, kSetting, Owner::applications, page::none, panel::none, kKeptByNone, State::moved};
/// The TCP source's port, as 1.10 and earlier kept it.
inline constexpr Number monitorTcpPort{"monitorTcpPort", 0, unbounded, kSetting, Owner::applications, page::none, panel::none,
                                       kKeptByNone, State::moved};
/// MacLoggerDX's source on, as 1.10 and earlier kept it.
inline constexpr Flag monitorMaclogger{"monitorMaclogger", kOff, kSetting, Owner::applications, page::none, panel::none, kKeptByNone,
                                       State::moved};
/// MacLoggerDX's port, as 1.10 and earlier kept it.
inline constexpr Number monitorMacloggerPort{"monitorMacloggerPort", 0, unbounded, kSetting, Owner::applications, page::none,
                                             panel::none, kKeptByNone, State::moved};
/// The files watched ("|" between), as 1.10 and earlier kept them.
inline constexpr Text monitorFiles{"monitorFiles", kList, "", "|", kSetting, Owner::applications, page::none, panel::none, kKeptByNone,
                                   State::moved};
/// WSJT-X's multicast group, as 1.10 and earlier kept it.
inline constexpr Text monitorMulticast{"monitorMulticast", kText, "", "", kSetting, Owner::applications, page::none, panel::none,
                                       kKeptByNone, State::moved};
/// The applications set up, by id, in order.
inline constexpr Text applications{"applications", kList, "", ",", kSetting, Owner::applications, page::applications, panel::none};
/// Each application's own: "application.", its id, "." and kind, on, port, multicast, path, address or radio (adif_applications.cpp).
inline constexpr Record application{"application.", "an application's id, then .kind, .on, .port, .multicast, .path, .address or .radio",
                                    kSetting, Owner::applications, page::applications, panel::none};
/// The applications were kept once, so the settings of 1.10 and earlier aren't read again.
inline constexpr Flag applicationsMoved{"applicationsMoved", kOff, kInternal, Owner::applications, page::none, panel::none};
/// The sync pipelines, by id, in order.
inline constexpr Text syncPipelines{"syncPipelines", kList, "", ",", kSetting, Owner::sync, page::sync, panel::none};
/// Each sync pipeline's own: "sync.", its id, "." and its fields (adif_sync.cpp).
inline constexpr Record syncPipeline{"sync.", "a pipeline's id, then .name, .on, .sources, .sourceCount, .source.N, .steps, .stepCount, "
                                              ".step.N, .to, .to.N.kind ... .hold",
                                     kSetting, Owner::sync, page::sync, panel::none};

// MARK: - The radio

/// Where the radio's frequency and mode come from: rigctld, maclogger, n1mm; anything else none.
inline constexpr Text radioSource{"radioSource", kChoice, "", "|rigctld|maclogger|n1mm", kSetting, Owner::radio, page::applications, panel::none};
/// rigctld's address, "host:port".
inline constexpr Text radioRigctld{"radioRigctld", kText, "127.0.0.1:4532", "", kSetting, Owner::radio, page::applications, panel::none};
/// New QSO follows the radio.
inline constexpr Flag radioFollow{"radioFollow", kOnUnless0, kSetting, Owner::radio, page::applications, panel::none};
// The radio connection of an earlier version, which it removed: dropped when the file is read.
/// The removed radio connection's kind.
inline constexpr Retired radioKind{"radioKind", State::dropped, Owner::radio, "the removed radio connection"};
/// The removed radio connection's host.
inline constexpr Retired radioHost{"radioHost", State::dropped, Owner::radio, "the removed radio connection"};
/// The removed radio connection's port.
inline constexpr Retired radioPort{"radioPort", State::dropped, Owner::radio, "the removed radio connection"};
/// The keys whose being set says Sync Activity (then Monitor) was set up in 1.10 or earlier, before Applications:
/// adif_applications' load moves those settings only then.
inline constexpr const Spec *kMonitorSetUp[] = {&monitorTarget.spec,     &monitorWsjtx.spec, &monitorAdif.spec,
                                                &monitorN1mm.spec,       &monitorTcp.spec,   &monitorMaclogger.spec,
                                                &monitorFiles.spec,      &monitorAutoStart.spec, &radioSource.spec};

// MARK: - Your station, profiles and activations

/// Your callsign.
inline constexpr Text stationCall{"stationCall", kText, "", "", kSetting, Owner::station, page::station, panel::station};
/// Your grid square.
inline constexpr Text stationGrid{"stationGrid", kText, "", "", kSetting, Owner::station, page::station, panel::station};
/// The folder of your logs (Worked Before's index, an activation's log).
inline constexpr Text logsFolder{"logsFolder", kText, "", "", kSetting, Owner::station, page::station, panel::workedBefore};
/// The default station profile (its name).
inline constexpr Text profileDefault{"profileDefault", kText, "", "", kSetting, Owner::profiles, page::station, panel::none};
/// An activation is running.
inline constexpr Flag activationActive{"activationActive", kOff, kView, Owner::activations, page::none, panel::startActivation};
/// The activation's program.
inline constexpr Text activationProgram{"activationProgram", kText, "", "", kSetting, Owner::activations, page::none,
                                        panel::startActivation};
/// The activation's references ("," between).
inline constexpr Text activationRefs{"activationRefs", kList, "", ",", kView, Owner::activations, page::none, panel::startActivation};
/// The activation's log (its path).
inline constexpr Text activationLog{"activationLog", kText, "", "", kView, Owner::activations, page::none, panel::startActivation};
/// Where new activations' logs go (empty: logsFolder).
inline constexpr Text activationFolder{"activationFolder", kText, "", "", kSetting, Owner::activations, page::none,
                                       panel::startActivation};
/// The Activation Tracker's program.
inline constexpr Text trackerProgram{"trackerProgram", kText, "", "", kView, Owner::activations, page::none, panel::tracker};
/// POTA Export's folder.
inline constexpr Text potaFolder{"potaFolder", kText, "", "", kSetting, Owner::logTools, page::none, panel::potaExport};
/// POTA Export's station.
inline constexpr Text potaStation{"potaStation", kText, "", "", kSetting, Owner::logTools, page::none, panel::potaExport};

// MARK: - Contest

/// A contest is running.
inline constexpr Flag contestActive{"contestActive", kOff, kView, Owner::contest, page::none, panel::contest};
/// The contest was stopped: New QSO then empties its rows once.
inline constexpr Flag contestStopped{"contestStopped", kOff, kView, Owner::contest, page::none, panel::contest};
/// The contest: FD, WFD, SERIAL or DEF.
inline constexpr Text contestPreset{"contestPreset", kChoice, "", "FD|WFD|SERIAL|DEF", kSetting, Owner::contest, page::none,
                                    panel::contest};
/// The defined contest's CONTEST_ID (DEF).
inline constexpr Text contestDef{"contestDef", kText, "", "", kSetting, Owner::contest, page::none, panel::contest};
/// Serial's CONTEST_ID.
inline constexpr Text contestId{"contestId", kText, "", "", kSetting, Owner::contest, page::none, panel::contest};
/// A QSO party's id, with a defined contest (DEF).
inline constexpr Text contestParty{"contestParty", kText, "", "", kSetting, Owner::contest, page::none, panel::contest};
/// Your exchange, as sent.
inline constexpr Text contestSent{"contestSent", kText, "", "", kSetting, Owner::contest, page::none, panel::contest};

// MARK: - Uploads & Confirmations

/// TQSL's path.
inline constexpr Text tqslPath{"tqslPath", kText, "", "", kSetting, Owner::uploads, page::none, panel::uploads};
/// eQSL's nickname (its QTH).
inline constexpr Text eqslNickname{"eqslNickname", kText, "", "", kSetting, Owner::uploads, page::none, panel::uploads};
/// Club Log's callsign.
inline constexpr Text clublogCall{"clublogCall", kText, "", "", kSetting, Owner::uploads, page::none, panel::uploads};
/// Wavelog's station.
inline constexpr Text wavelogStation{"wavelogStation", kText, "", "", kSetting, Owner::uploads, page::none, panel::uploads};
/// The TQSL Station Location last used with no profile.
inline constexpr Text tqslLocation{"tqslLocation", kText, "", "", kView, Owner::uploads, page::none, panel::uploads};
/// The TQSL certificate (its call) last used with no profile.
inline constexpr Text tqslCall{"tqslCall", kText, "", "", kView, Owner::uploads, page::none, panel::uploads};
/// The TQSL Station Location last used with a profile: "tqslLocation." and the profile's name in hex.
inline constexpr Family<Text> tqslLocationFor{Text{"tqslLocation.", kText, "", "", kView, Owner::uploads, page::none, panel::uploads}, "",
                                              "a profile's name in hex"};
/// The TQSL certificate last used with a profile: "tqslCall." and the profile's name in hex.
inline constexpr Family<Text> tqslCallFor{Text{"tqslCall.", kText, "", "", kView, Owner::uploads, page::none, panel::uploads}, "",
                                          "a profile's name in hex"};
// When confirmations were last downloaded from each service ("YYYY-MM-DD HH:MM UTC").
/// QRZ.com's last download.
inline constexpr Text lastDownloadQRZ{"lastDownloadQRZ", kText, "", "", kInternal, Owner::uploads, page::none, panel::none};
/// LoTW's last download.
inline constexpr Text lastDownloadLoTW{"lastDownloadLoTW", kText, "", "", kInternal, Owner::uploads, page::none, panel::none};
/// eQSL's last download.
inline constexpr Text lastDownloadEQSL{"lastDownloadEQSL", kText, "", "", kInternal, Owner::uploads, page::none, panel::none};
/// eQSL.info's last download.
inline constexpr Text lastDownloadEqslInfo{"lastDownloadEqslInfo", kText, "", "", kInternal, Owner::uploads, page::none, panel::none};
/// DXQSO's last download.
inline constexpr Text lastDownloadDxqso{"lastDownloadDxqso", kText, "", "", kInternal, Owner::uploads, page::none, panel::none};
/// QRZCQ's last upload (seconds since 1970).
inline constexpr Number qrzcqLastUpload{"qrzcqLastUpload", 0, unbounded, kInternal, Owner::uploads, page::none, panel::none};

// MARK: - Lookups and accounts

/// QRZ.com refused a lookup until then (seconds since 1970); empty it doesn't.
inline constexpr Number qrzRefusedUntil{"qrzRefusedUntil", 0, unbounded, kInternal, Owner::lookups, page::none, panel::none};
// Kept by 1.10 and earlier, before ADIFLint-integrations.json: read once to move them there (adif_integrations' migrate), then
// removed.
/// The accounts' order, as 1.10 and earlier kept it.
inline constexpr Text accounts{"accounts", kList, "", ",", kSetting, Owner::accounts, page::none, panel::none, kKeptByNone, State::moved};
/// The lookup's default, as 1.10 and earlier kept it.
inline constexpr Text lookupDefault{"lookupDefault", kText, "", "", kSetting, Owner::accounts, page::none, panel::none, kKeptByNone,
                                    State::moved};
/// Each account on, as 1.10 and earlier kept it: "accountOn", the source's number, ":" and a label.
inline constexpr Family<Flag> accountOn{Flag{"accountOn", kOnUnless0, kSetting, Owner::accounts, page::none, panel::none, kKeptByNone,
                                             State::moved},
                                        "", "a source's number, and \":\" and a label"};

// MARK: - Spot Sources (Settings → Spot Sources, and as a panel)

/// Spothole on.
inline constexpr Flag spotsSpothole{"spotsSpothole", kOn, kSetting, Owner::spotSources, page::spotSources, panel::spotSources};
/// Spothole's programs' spots.
inline constexpr Flag spotsSpotholePrograms{"spotsSpotholePrograms", kOn, kSetting, Owner::spotSources, page::spotSources,
                                            panel::spotSources};
/// Spothole's DX spots.
inline constexpr Flag spotsSpotholeDx{"spotsSpotholeDx", kOn, kSetting, Owner::spotSources, page::spotSources, panel::spotSources};
/// The DX cluster nodes, by id, in order.
inline constexpr Text spotsClusterIds{"spotsClusterIds", kList, "", ",", kSetting, Owner::spotSources, page::spotSources,
                                      panel::spotSources};
// Each DX cluster node's own: "spotsCluster.", its id, then the field.
/// A node's name.
inline constexpr Family<Text> clusterName{Text{"spotsCluster.", kText, "", "", kSetting, Owner::spotSources, page::spotSources,
                                                    panel::spotSources},
                                               ".name", "a node's id"};
/// A node's host.
inline constexpr Family<Text> clusterHost{Text{"spotsCluster.", kText, "", "", kSetting, Owner::spotSources, page::spotSources,
                                                    panel::spotSources},
                                               ".host", "a node's id"};
/// A node's port.
inline constexpr Family<Number> clusterPort{Number{"spotsCluster.", 0, unbounded, kSetting, Owner::spotSources, page::spotSources,
                                                        panel::spotSources},
                                                 ".port", "a node's id"};
/// The login a node is given.
inline constexpr Family<Text> clusterLogin{Text{"spotsCluster.", kText, "", "", kSetting, Owner::spotSources, page::spotSources,
                                                     panel::spotSources},
                                                ".login", "a node's id"};
/// The commands sent to a node after the login.
inline constexpr Family<Text> clusterCommands{Text{"spotsCluster.", kText, "", "", kSetting, Owner::spotSources, page::spotSources,
                                                        panel::spotSources},
                                                   ".commands", "a node's id"};
/// A node on.
inline constexpr Family<Flag> clusterOn{Flag{"spotsCluster.", kOn, kSetting, Owner::spotSources, page::spotSources, panel::spotSources},
                                             ".on", "a node's id"};
/// A node's skimmer spots (a spotter ending "-#") left out.
inline constexpr Family<Flag> clusterNoSkimmer{Flag{"spotsCluster.", kOff, kSetting, Owner::spotSources, page::spotSources,
                                                         panel::spotSources},
                                                    ".noSkimmer", "a node's id"};
/// Spots you post may go to the node (to the first one on with this).
inline constexpr Family<Flag> clusterPost{Flag{"spotsCluster.", kOn, kSetting, Owner::spotSources, page::spotSources, panel::spotSources},
                                               ".post", "a node's id"};
/// A node's keys, all of them: "spotsCluster.", its id and "." (removed with the node).
inline constexpr Record clusterNode{"spotsCluster.", "a node's id, then .name, .host, .port, .login, .commands, .on, .noSkimmer, .post",
                                         kSetting, Owner::spotSources, page::spotSources, panel::spotSources};
// The one node 1.10 and earlier kept: moved to the list once, then removed.
/// The one node's switch, as 1.10 and earlier kept it.
inline constexpr Flag spotsCluster{"spotsCluster", kOff, kSetting, Owner::spotSources, page::none, panel::none, kKeptByNone, State::moved};
/// The one node's host, as 1.10 and earlier kept it.
inline constexpr Text spotsClusterHost{"spotsClusterHost", kText, "", "", kSetting, Owner::spotSources, page::none, panel::none, kKeptByNone,
                                          State::moved};
/// The one node's port, as 1.10 and earlier kept it.
inline constexpr Text spotsClusterPort{"spotsClusterPort", kText, "", "", kSetting, Owner::spotSources, page::none, panel::none, kKeptByNone,
                                          State::moved};
/// The one node's login, as 1.10 and earlier kept it.
inline constexpr Text spotsClusterLogin{"spotsClusterLogin", kText, "", "", kSetting, Owner::spotSources, page::none, panel::none, kKeptByNone,
                                           State::moved};
/// The one node's commands, as 1.10 and earlier kept them.
inline constexpr Text spotsClusterCommands{"spotsClusterCommands", kText, "", "", kSetting, Owner::spotSources, page::none, panel::none,
                                              kKeptByNone, State::moved};
/// The one node was moved to the list.
inline constexpr Flag spotsClustersMoved{"spotsClustersMoved", kOff, kInternal, Owner::spotSources, page::none, panel::none};
/// PSKReporter on.
inline constexpr Flag spotsPsk{"spotsPsk", kOn, kSetting, Owner::spotSources, page::spotSources, panel::spotSources};
/// What PSKReporter is asked for: 0 your call, 1 around your grid square, 2 your ARRL section's region, 3 your state.
inline constexpr Number spotsPskQuery{"spotsPskQuery", 0, {0, 3}, kSetting, Owner::spotSources, page::spotSources, panel::spotSources};
/// The call PSKReporter is asked about.
inline constexpr Text spotsPskCall{"spotsPskCall", kText, "", "", kSetting, Owner::spotSources, page::spotSources, panel::spotSources};
/// The area PSKReporter is asked about.
inline constexpr Text spotsPskArea{"spotsPskArea", kText, "", "", kSetting, Owner::spotSources, page::spotSources, panel::spotSources};
/// The e-mail address PSKReporter is asked with.
inline constexpr Text spotsPskEmail{"spotsPskEmail", kText, "", "", kSetting, Owner::spotSources, page::spotSources, panel::spotSources};
/// When PSKReporter was last asked (seconds since 1970).
inline constexpr Number spotsPskLast{"spotsPskLast", 0, unbounded, kInternal, Owner::spotSources, page::none, panel::none};
/// ClubsOTA added to the sources.
inline constexpr Flag spotsClubsotaAdded{"spotsClubsotaAdded", kOff, kSetting, Owner::spotSources, page::spotSources, panel::spotSources};
/// ClubsOTA on.
inline constexpr Flag spotsClubsota{"spotsClubsota", kOn, kSetting, Owner::spotSources, page::spotSources, panel::spotSources};
/// ClubsOTA's whole board, with POTA's spots (off: its own spots and the RBN's).
inline constexpr Flag spotsClubsotaBoard{"spotsClubsotaBoard", kOff, kSetting, Owner::spotSources, page::spotSources, panel::spotSources};
/// HRDLog.net on.
inline constexpr Flag spotsHrdlog{"spotsHrdlog", kOn, kSetting, Owner::spotSources, page::spotSources, panel::spotSources};
/// The sources' cards in order, by key.
inline constexpr Text spotsOrder{"spotsOrder", kList, "", ",", kView, Owner::spotSources, page::spotSources, panel::spotSources};

// MARK: - Database

/// Record spots in the database.
inline constexpr Flag dbRecordSpots{"dbRecordSpots", kOff, kSetting, Owner::database, page::database, panel::none};
/// Keep the spots recorded so many days (0: for ever).
inline constexpr Number dbKeepSpotDays{"dbKeepSpotDays", 30, {0, INT_MAX}, kSetting, Owner::database, page::database, panel::none};
/// Back the database up daily.
inline constexpr Flag dbAutoBackup{"dbAutoBackup", kOff, kSetting, Owner::database, page::database, panel::none};
/// The last backup: "YYYY-MM-DD HH:MM UTC".
inline constexpr Text dbLastBackup{"dbLastBackup", kText, "", "", kInternal, Owner::database, page::none, panel::none};
/// The last backup, in seconds since 1970.
inline constexpr Number dbLastBackupEpoch{"dbLastBackupEpoch", 0, unbounded, kInternal, Owner::database, page::none, panel::none};
/// The database's file (empty: ADIFLint.sqlite in the config folder); no control sets it.
inline constexpr Text dbPath{"dbPath", kText, "", "", kSetting, Owner::database, page::none, panel::none};

// MARK: - Reference Data (the country data and the park outlines)

/// The country data's release, as its file said it.
inline constexpr Text countryRelease{"countryRelease", kText, "", "", kInternal, Owner::countryData, page::none, panel::none};
/// The location the park outlines were downloaded for (POTA's, "US-CO").
inline constexpr Text outlinesLocation{"outlinesLocation", kText, "", "", kSetting, Owner::parkOutlines, page::referenceData, panel::none};
/// The park outlines shown on the map.
inline constexpr Flag parkOutlinesOn{"parkOutlinesOn", kOnUnless0, kSetting, Owner::parkOutlines, page::referenceData, panel::none};

// MARK: - General (the Settings page)

/// The language: a code ("de"), or empty Nextpad++'s.
inline constexpr Text uiLanguage{"uiLanguage", kText, "", "", kSetting, Owner::preferences, page::general, panel::none};
/// Night Mode.
inline constexpr Flag nightMode{"nightMode", kOff, kSetting, Owner::preferences, page::general, panel::menuAndAids};
/// Offline Mode (written "1" or "").
inline constexpr Flag offline{"offline", kOff, kSetting, Owner::preferences, page::general, panel::menuAndAids};
/// A slow connection (written "1" or "").
inline constexpr Flag slowNetwork{"slowNetwork", kOff, kSetting, Owner::preferences, page::general, panel::none};
/// A menu command's own keyboard shortcut: "shortcut." and the command's id.
inline constexpr Family<Text> shortcut{Text{"shortcut.", kText, "", "", kSetting, Owner::shortcuts, page::general, panel::none}, "",
                                       "a menu command's id"};
/// Written at the welcome (the first run); no code reads it (the file's being there says it isn't the first run).
inline constexpr Flag firstRunDone{"firstRunDone", kOff, kInternal, Owner::preferences, page::none, panel::none, kKeptByNone,
                                   State::stored};
/// The switch earlier versions had for showing panels' content in their hosts, which is always so; no code reads it.
inline constexpr Retired windowContainment{"windowContainment", State::stored, Owner::console, "panels' content in their hosts, now always"};

// MARK: - The Settings window

/// The page Settings showed last (a page table key, Settings/PageTable.mm), shown again when Settings opens; kept as each page is
/// shown, by its row, the keyboard, a search result or a deep link.
inline constexpr Text settingsPage{"settingsPage", kText, "station", "", kView, Owner::settings, page::none, panel::settings};

// MARK: - Where the windows were left

/// Each tool's window and Settings', where it was left, by its identifier ("checklog.window"): adif_layout's writeFrames. One for
/// every layout: a layout switch moves only the panels, whose own windows' frames are in the layouts (consoleLayout's "frames"). A
/// key of its own, not a member of a layout: an earlier version writes it back as any key it doesn't know, and Restore Default
/// Layout leaves it.
inline constexpr Text windowFrames{"windowFrames", kJson, "", "", kView, Owner::logTools, page::none, panel::none, kResetByToolWindows};

// MARK: - The log tools' windows

/// Check Log: one row for a problem repeated in many records.
inline constexpr Flag checkLogGroup{"checkLogGroup", kOnUnless0, kView, Owner::checkLog, page::none, panel::checkLog};
/// Awards: the site's id.
inline constexpr Text awardsSite{"awardsSite", kText, "", "", kView, Owner::awards, page::none, panel::awards};
/// Awards: what it shows (0 ... 2).
inline constexpr Number awardsShow{"awardsShow", 0, {0, 2}, kView, Owner::awards, page::none, panel::awards};
/// QSL Labels: the sheet (its index).
inline constexpr Number labelSheet{"labelSheet", 0, unbounded, kView, Owner::labels, page::none, panel::labels};
/// QSL Labels: the closing line (empty: "TNX QSO 73", translated).
inline constexpr Text labelClosing{"labelClosing", kText, "", "", kSetting, Owner::labels, page::none, panel::labels};
/// Sort and Organize: what it does ("sort", "fields", or both).
inline constexpr Text organizeDo{"organizeDo", kText, "", "", kView, Owner::logTools, page::none, panel::organize};
/// Sort and Organize: its sort.
inline constexpr Text organizeSort{"organizeSort", kText, "", "", kView, Owner::logTools, page::none, panel::organize};
/// Sort and Organize: its field order.
inline constexpr Text organizeFields{"organizeFields", kList, "", ",", kView, Owner::logTools, page::none, panel::organize};
/// Log Summary: "charts" or text.
inline constexpr Text summaryView{"summaryView", kChoice, "text", "text|charts", kView, Owner::summary, page::none, panel::summary};
/// Enrich Log's source last used (an ADIFSource).
inline constexpr Number enrichLast{"enrichLast", 0, unbounded, kView, Owner::enrich, page::none, panel::enrich};
// Import, Export and Upload: each one's choice last used (its index), when it is kept.
/// Import's choice last used.
inline constexpr Number importLast{"importLast", 0, unbounded, kView, Owner::imports, page::none, panel::families};
/// Export's choice last used.
inline constexpr Number exportLast{"exportLast", 0, unbounded, kView, Owner::imports, page::none, panel::families};
/// Upload's choice last used.
inline constexpr Number uploadLast{"uploadLast", 0, unbounded, kView, Owner::imports, page::none, panel::families};
/// Time Shift's time zone (its name).
inline constexpr Text timeShiftZone{"timeShiftZone", kText, "", "", kView, Owner::logTools, page::none, panel::timeShift};

// MARK: - What the workflows start from

/// A value a workflow starts from.
struct Preset {
    const Spec *setting;  ///< the declaration
    const char *value;    ///< its text to start from
};
/// On the Air's first time, the spots, with their calls; the countries and parks you worked shaded; the grey line; the list of spots
/// (Workflows.mm's onAirDefault: a key kept by a workflow that isn't here starts empty).
inline constexpr Preset kOnAirFirst[] = {
    {&mapShowSpots.spec, "1"}, {&mapSpotLines.spec, "0"}, {&mapSpotLabels.spec, "1"}, {&mapSquares.spec, "0"}, {&mapGrid.spec, "0"},
    {&mapLabels.spec, "0"}, {&mapDxcc.spec, "1"}, {&mapCountries.spec, "0"}, {&mapShowPota.spec, "1"}, {&mapPota.spec, "0"},
    {&mapShowStates.spec, "0"}, {&mapUsStates.spec, "0"}, {&mapShowCounties.spec, "0"}, {&mapCounties.spec, "0"}, {&mapShowCq.spec, "0"},
    {&mapCqZones.spec, "0"}, {&mapShowItu.spec, "0"}, {&mapItuZones.spec, "0"}, {&mapShowIota.spec, "0"}, {&mapIota.spec, "0"},
    {&mapCities.spec, "0"}, {&mapContacts.spec, "0"}, {&mapPaths.spec, "0"}, {&mapMine.spec, "1"}, {&mapColorBy.spec, "0"},
    {&mapListKind.spec, "3"}, {&mapQuickView.spec, "0"}, {&mapGreyLine.spec, "1"}, {&mapDayNight.spec, "0"}};
// MARK: - Every declaration

/// Every declaration, in the order they are declared (grouped by owner), for the printed registry, the tests, declarationOf and the
/// Resets.
const std::vector<const Spec *> &all();
/// The head: the editor's options, written first, in this order, whatever they hold.
const std::vector<const Spec *> &writtenFirst();

}  // namespace adif::settings
