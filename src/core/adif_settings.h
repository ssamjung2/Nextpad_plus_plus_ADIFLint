// SPDX-License-Identifier: GPL-3.0-or-later

// The settings registry: every key ADIFLint.ini keeps, each declared once with its type, its default, its range or values, its
// owner, its kind and where it is edited, and every read and write of the file going through a declaration; and the file's format.
//
// Settings:  every key the plugin keeps in ADIFLint.ini (stored keys: never renamed), each family of keys built at run time, and
//            the keys only read to move them or only removed.
// Threading: the store isn't locked: read and write it on the main thread (the plugin's Debug build asserts it through ThreadCheck).
// See:       docs/WINDOWING_ARCHITECTURE.md, 10.5 "Read or write a setting"; tools/check_layers.py, which keeps every key here.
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

/// What a key is for (the Settings plan's section 3.1): a choice made once and kept as a default; the state of a view, adjusted
/// while working (a pane's size, a filter, a sort, the last thing used); or bookkeeping no one sets (offsets, last times).
enum class Kind { setting, view, internal };

/// How a key's text reads. A flag is "1" or "0"; a number, a whole one (a time in seconds since 1970 when large); a decimal, a
/// fraction; a choice, one of a few words; a list, items with a separator; JSON, a document; text, anything.
enum class Type { flag, number, decimal, choice, list, json, text, record };

/// Where a key stands: read and written; read once to move it elsewhere (then cleared or removed); dropped when the file is
/// read; or kept only for its stored value, which no code reads (written back as it is).
enum class State { live, moved, dropped, stored };

/// The groups a key is in: what else keeps it, a workflow of the Interactive Map (History, Live, DX Chase, POTA: its own value
/// each, mapWf), an operating style (Social, Chasing, Contest, Portable: its own value each, mapStyle) or a Quick View you saved (its
/// values, mapUserViews); and the Reset that puts it back as at first (kept as ""): Map Display's Reset to Defaults, the Map's Clear
/// (the place filters), More Filters' Clear These Filters (those and the spots' stations and spotters named), the Map list's Reset
/// Columns (a list kind's entry), Console Layout Options' Reset Tool Windows (where they were left).
enum Groups : unsigned {
    kKeptByNone = 0,
    kKeptByWorkflow = 1u << 0,
    kKeptByStyle = 1u << 1,
    kKeptByView = 1u << 2,
    kResetByMapDisplay = 1u << 8,
    kResetByMapClear = 1u << 9,
    kResetByMoreFilters = 1u << 10,
    kResetByListColumns = 1u << 11,
    kResetByToolWindows = 1u << 12,
};
/// The Resets among a declaration's groups.
inline constexpr unsigned kResets = 0xff00u;
/// A Reset's name, as the printed registry shows it ("Map Display").
const char *resetName(unsigned reset);

/// The module that means a key, in the interface's words (docs/WINDOWING_ARCHITECTURE.md, 10.1).
enum class Owner {
    editor, checks, recordPanel, qso, aids, staticMap, logTable, activationsSpots, clocks, console, map, mapDisplay, syncActivity,
    sync, applications, radio, station, profiles, activations, contest, uploads, lookups, accounts, spotSources, postSpots, database,
    countryData, lotwUsers, parks, parkOutlines, specUpdate, preferences, shortcuts, logTools, checkLog, awards, labels, summary,
    enrich, imports, settings,
};
/// An owner's name, as the printed registry shows it ("Interactive Map").
const char *ownerName(Owner o);

/// How a flag reads: off unless "1"; on when empty or "1" (anything else off); on unless "0" (anything else on). The second and
/// third differ only for a value the plugin never writes.
enum class FlagDefault { off, on, onUnless0 };

/// The Settings pages that edit keys (settingspage::all()'s keys, Settings/PageTable.mm).
namespace page {
inline constexpr const char *none = "";
inline constexpr const char *station = "station", *editor = "editor", *linting = "linting", *general = "general",
                             *accounts = "accounts", *applications = "applications", *sync = "sync", *database = "database",
                             *mapDisplay = "map-display", *referenceData = "data", *spotSources = "spot-sources";
}  // namespace page

/// The panels (adif_layout.h's ids) and the windows (by name) that edit keys, and the menu.
namespace panel {
inline constexpr const char *none = "";
inline constexpr const char *map = "map", *logTable = "logtable", *newQso = "newqso", *activationsSpots = "spots", *staticMap = "contactmap",
                             *aids = "aids", *clocks = "clocks", *syncActivity = "activity", *spotSources = "spotsources", *station = "station";
inline constexpr const char *menu = "Menu", *menuAndAids = "Menu, Operating Aids", *console = "Operating Console", *recordPanel = "Record Panel",
                             *qsoFields = "QSO Fields",
                             *checkLog = "Check Log", *awards = "Awards", *labels = "QSL Labels", *organize = "Sort and Organize",
                             *summary = "Log Summary", *contest = "Contest", *uploads = "Uploads & Confirmations", *enrich = "Enrich Log",
                             *cabrillo = "Export Cabrillo", *potaExport = "POTA Export", *startActivation = "Start Activation",
                             *timeShift = "Time Shift", *tracker = "Activation Tracker", *workedBefore = "Worked Before",
                             *families = "Import, Export and Upload", *settings = "Settings";
}  // namespace panel

/// A number's range, both ends kept; unbounded: none.
struct Range {
    long long low, high;
};
inline constexpr Range unbounded{1, 0};

/// What every declaration has: the facts the printed registry, the keep-it-so check and the plan's Reset and search read.
struct Spec {
    const char *key;     ///< the stored key; a family's prefix
    const char *suffix;  ///< a family's text after the part that varies ("" none)
    const char *varies;  ///< what varies in a family's key ("" a key of its own)
    Type type;
    Kind kind;
    Owner owner;
    const char *page;       ///< the Settings page that edits it (page::), "" none
    const char *panel;      ///< the panel or window that edits it (panel::), "" none
    const char *byDefault;  ///< what reads when it is absent, as stored text (a number's: byNumber)
    long long byNumber;     ///< a number's default
    long long low, high;    ///< a number's range (low > high: none)
    const char *values;     ///< a choice's values ("|" between), a list's separator
    unsigned groups;        ///< Groups: what else keeps it, the Reset that puts it back
    State state;
    FlagDefault flag;  ///< a flag's reading
    /// Where the store keeps its text, found once while no key is added or removed (the reads that are hot: the Map's look, the
    /// editor's options as each check runs, the spots' sources as New QSO types).
    mutable const std::string *cached = nullptr;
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
void setThreadCheck(ThreadCheck check);

/// The store's own: how many keys it has added and removed (a cached place holds while it is the same), the text of an absent
/// key, and the thread check set.
namespace store {
extern unsigned long changes;
extern const std::string none;
extern ThreadCheck threadCheck;
const std::string &find(const Spec &s);  // found, and cached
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
/// The text kept under one of a family's keys.
const std::string &textOf(const Spec &s, std::string_view varying);
/// Keeps `value` under the key and saves ADIFLint.ini, unless it is kept so already.
void setTextOf(const Spec &s, const std::string &value);
void setTextOf(const Spec &s, std::string_view varying, const std::string &value);
/// A family's key for `varying`: its prefix, `varying`, its suffix.
std::string keyOf(const Spec &s, std::string_view varying);

/// The declaration that owns a key named in stored data (a saved Quick View's values, a style's settings, a workflow's keys), the
/// most particular when two do; nullptr when none.
const Spec *declarationOf(std::string_view key);
/// A key named in stored data read and written through its declaration; one no declaration owns (a newer version's) is kept as
/// any unknown key is.
const std::string &textNamed(std::string_view key);
void setTextNamed(std::string_view key, const std::string &value);
/// A getter and a setter for a codec's keys (adif_sync's, adif_applications', adif_styles', adif_layout's, adif_integrations'):
/// only keys these declarations own are read and written; any other reads as absent and isn't written.
std::function<std::string(const std::string &key)> readerOf(std::initializer_list<const Spec *> owners);
std::function<void(const std::string &key, const std::string &value)> writerOf(std::initializer_list<const Spec *> owners);
/// Removes the keys these declarations own (a family's or a record's: all of them), and saves when any went; removeUnder, a
/// record's entry: the keys starting with its prefix, `varying` and "." (a DX cluster node's, an application's).
void remove(std::initializer_list<const Spec *> declared);
void removeUnder(const Spec &family, std::string_view varying);
/// Removes the keys of an owner's declarations that are read once to move them (State::moved), once they are moved.
void removeMoved(Owner owner);

// MARK: - Changes, told

/// A declared value changed (set to another text, or removed): its declaration and its key (a family's or a record's entry: the
/// key made).
struct Change {
    const Spec *setting;
    std::string key;
};
/// What is told of each change (the plugin posts ADIFSettingChangedNotification, Foundation/SettingChanged.h): at once, in the turn
/// of the write, after the file is saved; or once for the changes made while a Batch lives. `madeBy`: the groups whose action made
/// them (a Reset's kResetBy… bits; kKeptByStyle, an operating style chosen), 0 none. A write that leaves a value as it was, and the
/// file read, tell nothing.
void setTeller(std::function<void(const std::vector<Change> &changes, unsigned madeBy)> tell);
/// While one lives, the changes made are kept and told once, in the order they were first made, when the outermost one ends: a Reset,
/// an operating style chosen, a setter whose own work comes before its readers' (Night Mode's tint). The file is saved once then too,
/// before they are told. `madeBy`: what makes them, as setTeller tells it. Nothing changed, nothing told or saved. Main thread.
class Batch {
  public:
    explicit Batch(unsigned madeBy = 0);
    ~Batch();
    Batch(const Batch &) = delete;
    Batch &operator=(const Batch &) = delete;
};
/// Every declaration in one of these groups (Groups' bits), in the order declared: a workflow's keys, a style's, a Quick View's, a
/// Reset's.
std::vector<const Spec *> inGroup(unsigned groups);
/// A Reset: each declaration in one of these Resets kept as "" (read as at first), as one Batch told as those Resets'; with `varying`,
/// each family's entry for it (a list kind's columns and sort).
void reset(unsigned resets);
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
/// Every key kept now, in byte order (the head's included), for the tests.
std::vector<std::pair<std::string, std::string>> kept();
/// Forgets every key (the tests' fresh start).
void forgetAll();

// MARK: - The kinds of declaration

// The readers each kind of declaration shares (adif_settings.cpp).
std::vector<std::string> splitItems(const std::string &text, char separator);
std::string joinItems(const std::vector<std::string> &items, char separator);
/// A flag's text read as its FlagDefault says: "1", or anything but "0" (empty: `whenEmpty`).
inline bool readFlag(const Spec &s, const std::string &text, bool whenEmpty) {
    if (text.empty()) return whenEmpty;
    bool one = text.size() == 1, zero = one && text[0] == '0';
    return s.flag == FlagDefault::onUnless0 ? !zero : one && text[0] == '1';
}
int readNumber(const Spec &s, const std::string &text, long long whenEmpty);
std::string flagText(bool on);
std::string numberText(long long n);

/// A key of its own: its text and the common ways to change it.
class Key {
  public:
    Spec spec;
    constexpr explicit Key(const Spec &s) : spec(s) {}
    constexpr const char *key() const { return spec.key; }
    /// Its stored text, "" when absent: for a reader with a rule of its own (said where it is used).
    std::string text() const { return textOf(spec); }
    void setText(const std::string &value) const { setTextOf(spec, value); }
    /// Kept as "" (the key's line stays, empty), as a writer that means "as at first" does.
    void clear() const { setTextOf(spec, std::string()); }
    bool empty() const { return textOf(spec).empty(); }
};

/// "1" or "0".
class Flag : public Key {
  public:
    constexpr Flag(const char *key, FlagDefault d, Kind kind, Owner owner, const char *page, const char *panel, unsigned groups = kKeptByNone,
                   State state = State::live)
        : Key({key, "", "", Type::flag, kind, owner, page, panel, d == FlagDefault::off ? "0" : "1", 0, 1, 0, "", groups, state, d}) {}
    /// On or off, as its FlagDefault reads its text.
    bool get() const { return readFlag(spec, textOf(spec), spec.flag != FlagDefault::off); }
    /// The same, with a reader's own default when it is empty (said where it is used).
    bool get(bool whenEmpty) const { return readFlag(spec, textOf(spec), whenEmpty); }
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
    void set(long long n) const;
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
    /// The number its text starts with (0 when none: empty too), clamped to its range.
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
    Of of;
    constexpr Family(const Of &entry, const char *suffix, const char *varies) : of(withFamily(entry, suffix, varies)) {}
    std::string key(std::string_view varying) const { return keyOf(of.spec, varying); }
    std::string text(std::string_view varying) const { return textOf(of.spec, varying); }
    void setText(std::string_view varying, const std::string &value) const { setTextOf(of.spec, varying, value); }
    void clear(std::string_view varying) const { setTextOf(of.spec, varying, std::string()); }
    /// A list's items and its items kept, as Text's items and setItems are.
    std::vector<std::string> items(std::string_view varying) const { return splitItems(text(varying), of.spec.values[0]); }
    void setItems(std::string_view varying, const std::vector<std::string> &items) const {
        setText(varying, joinItems(items, of.spec.values[0]));
    }
    /// Each read and kept as `Of`'s get and set are.
    auto get(std::string_view varying) const;
    template <class V>
    void set(std::string_view varying, const V &v) const;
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

/// A key no code reads or writes any more: dropped when the file is read, or kept for its stored value.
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

inline constexpr FlagDefault kOff = FlagDefault::off, kOn = FlagDefault::on, kOnUnless0 = FlagDefault::onUnless0;
inline constexpr Kind kSetting = Kind::setting, kView = Kind::view, kInternal = Kind::internal;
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

// MARK: - The Record Panel

/// Its sort: "field:a" or "field:d"; empty the record's own order.
inline constexpr Text panelSort{"panelSort", kText, "", "", kView, Owner::recordPanel, page::none, panel::recordPanel};

// MARK: - QSO (New QSO)

/// Where New QSO looks a call up: off, country (data), qrz, hamqth; anything else the country data.
inline constexpr Text qsoLookup{"qsoLookup", kChoice, "", "off|country|qrz|hamqth", kSetting, Owner::qso, page::none, panel::newQso};
/// The station profile New QSO uses (its name); empty none.
inline constexpr Text qsoProfile{"qsoProfile", kText, "", "", kSetting, Owner::station, page::none, panel::newQso};
/// Post a spot when logging: to the DX cluster, POTA, ClubsOTA, HRDLog.net, OpenHamClock (New QSO's menu).
inline constexpr Flag spotClusterOnLog{"spotClusterOnLog", kOff, kSetting, Owner::postSpots, page::none, panel::newQso};
inline constexpr Flag spotPotaOnLog{"spotPotaOnLog", kOff, kSetting, Owner::postSpots, page::none, panel::newQso};
inline constexpr Flag spotClubsotaOnLog{"spotClubsotaOnLog", kOff, kSetting, Owner::postSpots, page::none, panel::newQso};
inline constexpr Flag spotHrdlogOnLog{"spotHrdlogOnLog", kOff, kSetting, Owner::postSpots, page::none, panel::newQso};
inline constexpr Flag spotOpenHamClockOnLog{"spotOpenHamClockOnLog", kOff, kSetting, Owner::postSpots, page::none, panel::newQso};

// MARK: - Operating Aids

/// Show the Opportunities.
inline constexpr Flag aidsOpportunities{"aidsOpportunities", kOnUnless0, kSetting, Owner::aids, page::none, panel::aids};
/// The mode group the scripts are for: a group's id, or empty (New QSO's mode).
inline constexpr Text aidsScriptsMode{"aidsScriptsMode", kChoice, "", "|phone|cw|rtty|psk|js8", kSetting, Owner::aids, page::none, panel::aids};
/// The suggestions dismissed, by id.
inline constexpr Text aidsDismissed{"aidsDismissed", kList, "", ",", kView, Owner::aids, page::none, panel::aids};
/// The look: text size, layout, font and colour, each one of its ids (an unknown one the first).
inline constexpr Text aidsTextSize{"aidsTextSize", kChoice, "small", "small|medium|large", kSetting, Owner::aids, page::none, panel::aids};
inline constexpr Text aidsLayout{"aidsLayout", kChoice, "list", "list|cards|display", kSetting, Owner::aids, page::none, panel::aids};
inline constexpr Text aidsFont{"aidsFont", kChoice, "system", "system|rounded|monospaced|serif", kSetting, Owner::aids, page::none, panel::aids};
inline constexpr Text aidsColour{"aidsColour", kChoice, "plain", "plain|style|accent|green|amber|blue", kSetting, Owner::aids, page::none, panel::aids};
/// Each operating style's own (its id capitalised): how much the aids say, when, the topics off ("-" none), the earlier QSOs listed.
inline constexpr Family<Text> aidsLevel{Text{"aidsLevel", kChoice, "", "off|minimal|standard|more", kSetting, Owner::aids, page::none, panel::aids}, "", "a style (Social)"};
inline constexpr Family<Text> aidsTiming{Text{"aidsTiming", kChoice, "", "pauses|after|manual", kSetting, Owner::aids, page::none, panel::aids}, "", "a style (Social)"};
inline constexpr Family<Text> aidsTopicsOff{Text{"aidsTopicsOff", kList, "", ",", kSetting, Owner::aids, page::none, panel::aids}, "", "a style (Social)"};
inline constexpr Family<Text> aidsHistory{Text{"aidsHistory", kChoice, "", "0|1|3|10", kSetting, Owner::aids, page::none, panel::aids}, "", "a style (Social)"};

// MARK: - Static Map

/// The spot's line under the contact (its info).
inline constexpr Flag contactMapSpotInfo{"contactMapSpotInfo", kOnUnless0, kSetting, Owner::staticMap, page::none, panel::staticMap};

// MARK: - Log Table

/// The columns hidden, by field.
inline constexpr Text tableHidden{"tableHidden", kList, "", ",", kView, Owner::logTable, page::none, panel::logTable};
/// The LoTW column (LoTW users' last upload) shown.
inline constexpr Flag tableLotw{"tableLotw", kOff, kView, Owner::logTable, page::none, panel::logTable};
/// The sort: "FIELD:a" or "FIELD:d"; empty the log's order.
inline constexpr Text tableSort{"tableSort", kText, "", "", kView, Owner::logTable, page::none, panel::logTable};

// MARK: - Activations & Spots

/// The program it lists: WWFF, SPOTHOLE, CLUBSOTA; anything else POTA.
inline constexpr Text spotsProgram{"spotsProgram", kChoice, "", "POTA|WWFF|SPOTHOLE|CLUBSOTA", kView, Owner::activationsSpots, page::none,
                                   panel::activationsSpots};
/// Spothole's activity chosen; empty all.
inline constexpr Text spotsSpotholeProgram{"spotsSpotholeProgram", kText, "", "", kView, Owner::activationsSpots, page::none, panel::activationsSpots};

// MARK: - Clocks

/// The time zones, in order: "UTC", "local" or IANA names; empty UTC and local.
inline constexpr Text clockZones{"clockZones", kList, "UTC,local", ",", kSetting, Owner::clocks, page::none, panel::clocks};
/// Each clock's look: "UTC size=large;America/Chicago style=analog face=dial colour=red".
inline constexpr Text clockLooks{"clockLooks", kText, "", "", kSetting, Owner::clocks, page::none, panel::clocks};

// MARK: - Operating Console

/// The arrangement (adif_layout's JSON).
inline constexpr Text consoleLayout{"consoleLayout", kJson, "", "", kView, Owner::console, page::none, panel::console};
/// The layout chosen: a built-in's id, "mine:" and a name, or "style:" and a style's id.
inline constexpr Text consoleLayoutPreset{"consoleLayoutPreset", kText, "", "", kSetting, Owner::console, page::none, panel::console};
/// Your layouts, named (JSON).
inline constexpr Text consoleLayouts{"consoleLayouts", kJson, "", "", kView, Owner::console, page::none, panel::console};
/// The built-in and your layouts as you adjusted them (JSON).
inline constexpr Text consoleLayoutsAdjusted{"consoleLayoutsAdjusted", kJson, "", "", kView, Owner::console, page::none, panel::console};
/// An operating style's own layout, its Save (JSON); the style's id capitalised.
inline constexpr Family<Text> consoleStyleLayout{Text{"consoleStyleLayout", kJson, "", "", kSetting, Owner::console, page::none, panel::map}, "",
                                                 "a style (Social)"};
/// An operating style arranges the panels (the Map's style menu, Arrange Panels).
inline constexpr Flag stylesArrangePanels{"stylesArrangePanels", kOnUnless0, kSetting, Owner::console, page::none, panel::map};
/// Before arrangements: the built-in layout chosen, by its index; read until the console's arrangement is first kept.
inline constexpr Number layoutPreset{"layoutPreset", 0, unbounded, kSetting, Owner::console, page::none, panel::none, kKeptByNone, State::moved};
/// Before arrangements: what each place showed (adif_layout's migrate).
inline constexpr Text layoutItemsV3{"layoutItemsV3", kList, "", ",", kInternal, Owner::console, page::none, panel::none, kKeptByNone, State::moved};
/// Before arrangements: the Map's panes shown ("1") or hidden ("0"); moved into the arrangement, then cleared.
inline constexpr Flag mapSidebar{"mapSidebar", kOff, kView, Owner::console, page::none, panel::none, kKeptByNone, State::moved};
inline constexpr Flag mapList{"mapList", kOff, kView, Owner::console, page::none, panel::none, kKeptByNone, State::moved};
inline constexpr Flag mapSelected{"mapSelected", kOff, kView, Owner::console, page::none, panel::none, kKeptByNone, State::moved};

// MARK: - Interactive Map: its workflows, views and lists

/// The workflow: 0 History, 1 Live, 2 DX Chase, 3 POTA.
inline constexpr Number mapWorkflow{"mapWorkflow", 0, {0, 3}, kView, Owner::map, page::none, panel::map, kKeptByStyle};
/// The Quick View chosen (its index in the workflow's); -1 the layers changed since.
inline constexpr Number mapQuickView{"mapQuickView", 0, {-1, 99}, kView, Owner::map, page::none, panel::map, kKeptByWorkflow | kKeptByStyle};
/// Your Quick Views (JSON: each its name, workflow, lens and the settings it keeps).
inline constexpr Text mapUserViews{"mapUserViews", kJson, "", "", kView, Owner::map, page::none, panel::map};
/// What each workflow keeps of its own: "mapWf", the workflow's number, then the key ("mapWf1mapShowSpots").
inline constexpr Family<Text> mapWf{Text{"mapWf", kText, "", "", kView, Owner::map, page::none, panel::map}, "", "a workflow's number and a key"};
/// A workflow's own values were kept: "mapWf1Saved".
inline constexpr Family<Flag> mapWfSaved{Flag{"mapWf", kOff, kInternal, Owner::map, page::none, panel::map}, "Saved", "a workflow's number"};
/// The operating style chosen: social, chasing, contest, portable; empty none.
inline constexpr Text mapOperatingStyle{"mapOperatingStyle", kChoice, "", "|social|chasing|contest|portable", kSetting, Owner::map, page::none,
                                        panel::map};
/// What each operating style keeps (adif_styles.cpp): "mapStyle" and the style ("Social") then a key, or "Saved"; its own defaults
/// (Save) after "Mine".
inline constexpr Record mapStyle{"mapStyle", "a style (Social), then a key, Saved, Mine, or Mine and a key", kSetting, Owner::map, page::none,
                                 panel::map};
/// QSO markers, contact paths, the home station (the sidebar's Contacts, Lines and Mine).
inline constexpr Flag mapContacts{"mapContacts", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
inline constexpr Flag mapPaths{"mapPaths", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
inline constexpr Flag mapMine{"mapMine", kOn, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// Colour by: 0 confirmation, 1 band, 2 mode, 3 QSO count, 4 the year first worked.
inline constexpr Number mapColorBy{"mapColorBy", 0, {0, 4}, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// The list under the map: 0 Selected, 1 Contacts, 2 Parks, 3 Spots, 4 Recent, 5 Issues, 6 DXCC.
inline constexpr Number mapListKind{"mapListKind", 0, {0, 6}, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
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
/// Each list kind's columns, and its sort ("-" first: descending), after "mapListColumns" or "mapListSort" and the kind's number.
inline constexpr Family<Text> mapListColumns{Text{"mapListColumns", kList, "", ",", kView, Owner::map, page::none, panel::map, kResetByListColumns},
                                             "", "a list kind"};
inline constexpr Family<Text> mapListSort{Text{"mapListSort", kText, "", "", kView, Owner::map, page::none, panel::map, kResetByListColumns}, "",
                                          "a list kind"};
/// The panes' sizes in points: the list's height, the sidebar's and the selected panel's widths (0: as at first).
inline constexpr Decimal mapListHeight{"mapListHeight", 0, 600, kView, Owner::map, page::none, panel::map};
inline constexpr Decimal mapSidebarWidth{"mapSidebarWidth", 0, 380, kView, Owner::map, page::none, panel::map};
inline constexpr Decimal mapSelectedWidth{"mapSelectedWidth", 0, 480, kView, Owner::map, page::none, panel::map};
/// The sidebar's and the selected panel's cards: closed (open at first) and opened (closed at first), by name; their orders.
inline constexpr Text mapSectionsClosed{"mapSectionsClosed", kList, "", ",", kView, Owner::map, page::none, panel::map};
inline constexpr Text mapSectionsOpen{"mapSectionsOpen", kList, "", ",", kView, Owner::map, page::none, panel::map};
inline constexpr Text mapSidebarOrder{"mapSidebarOrder", kList, "", ",", kView, Owner::map, page::none, panel::map};
inline constexpr Text mapPanelOrder{"mapPanelOrder", kList, "", ",", kView, Owner::map, page::none, panel::map};
/// The Layers section's groups closed, by name.
inline constexpr Text mapLayerGroupsClosed{"mapLayerGroupsClosed", kList, "", ",", kView, Owner::map, page::none, panel::map};
/// The selected panel's cards: Details open; Recent, Bands and Awards closed.
inline constexpr Flag mapDetailsOpen{"mapDetailsOpen", kOff, kView, Owner::map, page::none, panel::map};
inline constexpr Flag mapRecentClosed{"mapRecentClosed", kOff, kView, Owner::map, page::none, panel::map};
inline constexpr Flag mapBandsClosed{"mapBandsClosed", kOff, kView, Owner::map, page::none, panel::map};
inline constexpr Flag mapAwardsClosed{"mapAwardsClosed", kOff, kView, Owner::map, page::none, panel::map};
/// The legend's entries hidden, by id.
inline constexpr Text mapLegendHidden{"mapLegendHidden", kList, "", ",", kView, Owner::map, page::none, panel::map};
/// Home: "lon,lat,zoom"; empty your station.
inline constexpr Text mapHomeView{"mapHomeView", kList, "", ",", kSetting, Owner::map, page::none, panel::map};
/// The watch list: calls, prefixes and references (adif_world's watchList).
inline constexpr Text mapWatch{"mapWatch", kText, "", "", kSetting, Owner::map, page::none, panel::map};
/// The projection: 0 Equirectangular ... 3 the globe.
inline constexpr Number mapProjection{"mapProjection", 0, {0, 3}, kSetting, Owner::map, page::none, panel::map};
/// The base map's terrain: 0 none, 1 shaded, 2 strong (Layers → Base map); and its strength chosen (0, 1).
inline constexpr Number mapTerrain{"mapTerrain", 0, {0, 2}, kSetting, Owner::map, page::none, panel::map};
inline constexpr Number mapTerrainStrength{"mapTerrainStrength", 0, {0, 1}, kSetting, Owner::map, page::none, panel::map};
/// The programs (IOTA, SOTA...) hidden on the map; kept once you chose (mapHiddenProgramsSet: IOTA hidden till then); and those
/// hidden before a Quick View showed them all.
inline constexpr Text mapHiddenPrograms{"mapHiddenPrograms", kList, "", ",", kView, Owner::map, page::none, panel::map};
inline constexpr Text mapHiddenProgramsSet{"mapHiddenProgramsSet", kText, "", "", kInternal, Owner::map, page::none, panel::map};
inline constexpr Text mapHiddenProgramsBefore{"mapHiddenProgramsBefore", kList, "", ",", kInternal, Owner::map, page::none, panel::map};

// MARK: - Interactive Map: its layers (Layers' Show, Overlay and Labels boxes)

/// Grid squares: worked, the grid, the names.
inline constexpr Flag mapSquares{"mapSquares", kOn, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
inline constexpr Flag mapGrid{"mapGrid", kOn, kView, Owner::map, page::none, panel::map, kKeptByWorkflow | kKeptByStyle};
inline constexpr Flag mapLabels{"mapLabels", kOn, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// Countries: worked, all outlined, names.
inline constexpr Flag mapDxcc{"mapDxcc", kOn, kView, Owner::map, page::none, panel::map, kKeptByWorkflow | kKeptByStyle};
inline constexpr Flag mapCountries{"mapCountries", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
inline constexpr Flag mapCountryLabels{"mapCountryLabels", kOn, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// US states.
inline constexpr Flag mapShowStates{"mapShowStates", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
inline constexpr Flag mapUsStates{"mapUsStates", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
inline constexpr Flag mapStateLabels{"mapStateLabels", kOn, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// US counties.
inline constexpr Flag mapShowCounties{"mapShowCounties", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
inline constexpr Flag mapCounties{"mapCounties", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
inline constexpr Flag mapCountyLabels{"mapCountyLabels", kOn, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// CQ zones.
inline constexpr Flag mapShowCq{"mapShowCq", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow | kKeptByStyle};
inline constexpr Flag mapCqZones{"mapCqZones", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow | kKeptByStyle};
inline constexpr Flag mapCqLabels{"mapCqLabels", kOn, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// ITU zones.
inline constexpr Flag mapShowItu{"mapShowItu", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
inline constexpr Flag mapItuZones{"mapItuZones", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
inline constexpr Flag mapItuLabels{"mapItuLabels", kOn, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// POTA: the parks worked (on at first, as the Parks box was: mapParks), every park, references.
inline constexpr Flag mapShowPota{"mapShowPota", kOn, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
inline constexpr Flag mapPota{"mapPota", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
inline constexpr Flag mapPotaLabels{"mapPotaLabels", kOn, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// Before the layers' boxes: POTA's Show was the Parks box. Read as mapShowPota's default, never written.
inline constexpr Flag mapParks{"mapParks", kOn, kView, Owner::map, page::none, panel::none, kKeptByNone, State::moved};
/// IOTA.
inline constexpr Flag mapShowIota{"mapShowIota", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
inline constexpr Flag mapIota{"mapIota", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
inline constexpr Flag mapIotaLabels{"mapIotaLabels", kOn, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// Cities (no Show box).
inline constexpr Flag mapCities{"mapCities", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
inline constexpr Flag mapCityLabels{"mapCityLabels", kOn, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
/// Spots: shown, the spotters' lines, the calls.
inline constexpr Flag mapShowSpots{"mapShowSpots", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow | kKeptByStyle};
inline constexpr Flag mapSpotLines{"mapSpotLines", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
inline constexpr Flag mapSpotLabels{"mapSpotLabels", kOn, kView, Owner::map, page::none, panel::map, kKeptByWorkflow | kKeptByStyle};
/// The contact in New QSO, marked until it is logged. Kept by no workflow, view or style: choosing one leaves it as it is.
inline constexpr Flag mapShowNewQso{"mapShowNewQso", kOn, kView, Owner::map, page::none, panel::map};
/// The sun: the grey line, day and night (Settings → Map Display too).
inline constexpr Flag mapGreyLine{"mapGreyLine", kOff, kView, Owner::mapDisplay, page::mapDisplay, panel::map,
                                  kKeptByWorkflow | kKeptByStyle | kResetByMapDisplay};
inline constexpr Flag mapDayNight{"mapDayNight", kOff, kView, Owner::mapDisplay, page::mapDisplay, panel::map,
                                  kKeptByWorkflow | kKeptByStyle | kResetByMapDisplay};
/// Space weather (NOAA SWPC), aurora, the NCDXF beacons, the spots' heat map.
inline constexpr Flag mapSolar{"mapSolar", kOff, kView, Owner::map, page::none, panel::map, kKeptByStyle};
inline constexpr Flag mapAurora{"mapAurora", kOff, kView, Owner::map, page::none, panel::map, kKeptByStyle};
inline constexpr Flag mapBeacons{"mapBeacons", kOff, kView, Owner::map, page::none, panel::map, kKeptByStyle};
inline constexpr Flag mapSpotHeat{"mapSpotHeat", kOff, kView, Owner::map, page::none, panel::map};

// MARK: - Interactive Map: More Filters, the dates and the spots' filters

/// The places shown: continents, DXCC entities (";" between), CQ and ITU zones, US states, counties (";"), regions, POTA locations;
/// within so many kilometres of home; the records (0 all, 1 confirmed, 2 not, 3 new); parks too.
inline constexpr Text mapFilterContinents{"mapFilterContinents", kList, "", ",", kView, Owner::map, page::none, panel::map,
                                          kKeptByView | kResetByMapClear | kResetByMoreFilters};
inline constexpr Text mapFilterDxcc{"mapFilterDxcc", kList, "", ";", kView, Owner::map, page::none, panel::map,
                                    kKeptByView | kResetByMapClear | kResetByMoreFilters};
inline constexpr Text mapFilterCq{"mapFilterCq", kList, "", ",", kView, Owner::map, page::none, panel::map,
                                  kKeptByView | kResetByMapClear | kResetByMoreFilters};
inline constexpr Text mapFilterItu{"mapFilterItu", kList, "", ",", kView, Owner::map, page::none, panel::map,
                                   kKeptByView | kResetByMapClear | kResetByMoreFilters};
inline constexpr Text mapFilterStates{"mapFilterStates", kList, "", ",", kView, Owner::map, page::none, panel::map,
                                      kKeptByView | kResetByMapClear | kResetByMoreFilters};
inline constexpr Text mapFilterCounties{"mapFilterCounties", kList, "", ";", kView, Owner::map, page::none, panel::map,
                                        kKeptByView | kResetByMapClear | kResetByMoreFilters};
inline constexpr Text mapFilterRegions{"mapFilterRegions", kList, "", ",", kView, Owner::map, page::none, panel::map,
                                       kKeptByView | kResetByMapClear | kResetByMoreFilters};
inline constexpr Text mapFilterPota{"mapFilterPota", kList, "", ",", kView, Owner::map, page::none, panel::map,
                                    kKeptByView | kResetByMapClear | kResetByMoreFilters};
inline constexpr Decimal mapFilterWithinKm{"mapFilterWithinKm", 1, 0, kView, Owner::map, page::none, panel::map,
                                           kKeptByView | kResetByMapClear | kResetByMoreFilters};
inline constexpr Number mapFilterRecords{"mapFilterRecords", 0, {0, 3}, kView, Owner::map, page::none, panel::map,
                                         kKeptByView | kResetByMapClear | kResetByMoreFilters};
inline constexpr Flag mapFilterParks{"mapFilterParks", kOff, kView, Owner::map, page::none, panel::map, kKeptByView};
/// The dates' own range, "YYYY-MM-DD" each.
inline constexpr Text mapDateFrom{"mapDateFrom", kText, "", "", kView, Owner::map, page::none, panel::map, kKeptByView};
inline constexpr Text mapDateTo{"mapDateTo", kText, "", "", kView, Owner::map, page::none, panel::map, kKeptByView};
/// The spots: how old (an index of the ages, 4 30 minutes), the sources unticked, one station's (Who hears) and its call, the
/// program ("" any, "-" plain DX, "POTA" or a program), Only DX (DX Chase's at first), the stations spotted and the spotters named.
inline constexpr Number mapSpotsAgeAt{"mapSpotsAgeAt", 4, {0, 9}, kView, Owner::map, page::none, panel::map};
inline constexpr Text mapSpotsHidden{"mapSpotsHidden", kList, "", ",", kView, Owner::map, page::none, panel::map};
inline constexpr Flag mapSpotsOnly{"mapSpotsOnly", kOff, kView, Owner::map, page::none, panel::map};
inline constexpr Text mapSpotsOnlyCall{"mapSpotsOnlyCall", kText, "", "", kView, Owner::map, page::none, panel::map};
inline constexpr Text mapSpotsProgram{"mapSpotsProgram", kChoice, "", "|-|POTA|a program", kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
inline constexpr Flag mapSpotsDxOnly{"mapSpotsDxOnly", kOff, kView, Owner::map, page::none, panel::map, kKeptByWorkflow};
inline constexpr Text mapSpotsStations{"mapSpotsStations", kList, "", ",", kView, Owner::map, page::none, panel::map, kResetByMoreFilters};
inline constexpr Text mapSpotsSpotters{"mapSpotsSpotters", kList, "", ",", kView, Owner::map, page::none, panel::map, kResetByMoreFilters};
/// The parks shown: POTA's locations ("*" all), and counties (";" between).
inline constexpr Text mapParkPlaces{"mapParkPlaces", kList, "", ",", kView, Owner::map, page::none, panel::map};
inline constexpr Text mapParkCounties{"mapParkCounties", kList, "", ";", kView, Owner::map, page::none, panel::map};

// MARK: - Map Display (Settings → Map Display, and some in the Map's sidebar)

/// The palette: 0 Standard ... 4 Night (red).
inline constexpr Number mapPalette{"mapPalette", 0, {0, 4}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::map,
                                   kKeptByStyle | kResetByMapDisplay};
/// Markers: size (0 small ... 3 extra large), shape (0 by layer, 1 circles, 2 squares), contacts' (0 pins, 1 dots, 2 crosshairs);
/// grid squares' fill (0 solid, 1 see-through, 2 outlines); other areas' shade (0 light, 1 medium, 2 strong); hatch what isn't confirmed.
inline constexpr Number mapMarkerSize{"mapMarkerSize", 1, {0, 3}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none, kResetByMapDisplay};
inline constexpr Number mapMarkerShape{"mapMarkerShape", 0, {0, 2}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none, kResetByMapDisplay};
inline constexpr Number mapContactMarker{"mapContactMarker", 0, {0, 2}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none, kResetByMapDisplay};
inline constexpr Number mapSquareFill{"mapSquareFill", 0, {0, 2}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none, kResetByMapDisplay};
inline constexpr Number mapAreaShade{"mapAreaShade", 1, {0, 2}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::map, kResetByMapDisplay};
inline constexpr Flag mapHatch{"mapHatch", kOff, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none, kResetByMapDisplay};
/// Lines: style (0 solid, 1 dashed, 2 dotted), width (0 thin ... 2 thick), strength (0 faint ... 2 solid), arched over the globe.
inline constexpr Number mapLineStyle{"mapLineStyle", 0, {0, 2}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none, kResetByMapDisplay};
inline constexpr Number mapLineWidth{"mapLineWidth", 1, {0, 2}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none, kResetByMapDisplay};
inline constexpr Number mapLineOpacity{"mapLineOpacity", 1, {0, 2}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none, kResetByMapDisplay};
inline constexpr Flag mapArcs{"mapArcs", kOn, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none, kResetByMapDisplay};
/// Spots: the spotters (0 hidden, 1 faint grey, 2 markers, 3 with calls; at first as mapSpotters said), their lines (0 the spot's
/// colour, 1 faint, 2 faint grey), what each call's label says, older spots faded, the spot rate shown.
inline constexpr Number mapSpotterStyle{"mapSpotterStyle", 2, {0, 3}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none, kResetByMapDisplay};
inline constexpr Number mapSpotLineStyle{"mapSpotLineStyle", 0, {0, 2}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none, kResetByMapDisplay};
inline constexpr Flag mapSpotLabelMode{"mapSpotLabelMode", kOn, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none, kResetByMapDisplay};
inline constexpr Flag mapSpotLabelFreq{"mapSpotLabelFreq", kOff, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none, kResetByMapDisplay};
inline constexpr Flag mapSpotLabelAge{"mapSpotLabelAge", kOn, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none, kResetByMapDisplay};
inline constexpr Flag mapSpotLabelTime{"mapSpotLabelTime", kOff, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none, kResetByMapDisplay};
inline constexpr Flag mapSpotLabelSnr{"mapSpotLabelSnr", kOn, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none, kResetByMapDisplay};
inline constexpr Flag mapSpotFade{"mapSpotFade", kOn, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none, kResetByMapDisplay};
inline constexpr Flag mapSpotRate{"mapSpotRate", kOff, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none, kResetByMapDisplay};
/// Before "Faint grey" was a choice: 0 hidden, 1 markers, 2 with calls. Read as mapSpotterStyle's default, never written.
inline constexpr Number mapSpotters{"mapSpotters", 0, {0, 2}, kSetting, Owner::mapDisplay, page::none, panel::none, kResetByMapDisplay, State::moved};
/// Parks with an outline: 0 badge and outline, 1 outline only.
inline constexpr Number mapParkOutlines{"mapParkOutlines", 0, {0, 1}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none, kResetByMapDisplay};
/// The sun at: 0 now, 1 the selected QSO's time.
inline constexpr Number mapSunTime{"mapSunTime", 0, {0, 1}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none, kResetByMapDisplay};
/// The base map's lines: 0 strong, 1 subtle, 2 faint.
inline constexpr Number mapReference{"mapReference", 1, {0, 2}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none, kResetByMapDisplay};
/// The legend: where (0 hidden, 1 bottom left ... 4), its layout (0 a column, 1 across the map).
inline constexpr Number mapLegend{"mapLegend", 1, {0, 4}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::map, kResetByMapDisplay};
inline constexpr Number mapLegendLayout{"mapLegendLayout", 0, {0, 1}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none, kResetByMapDisplay};
/// The map's text: 0 standard, 1 large.
inline constexpr Number mapTextSize{"mapTextSize", 0, {0, 1}, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none,
                                    kKeptByStyle | kResetByMapDisplay};
/// Country flags; what's chosen spotlit; distance rings from your grid.
inline constexpr Flag mapFlags{"mapFlags", kOn, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none, kResetByMapDisplay};
inline constexpr Flag mapSpotlight{"mapSpotlight", kOff, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none, kResetByMapDisplay};
inline constexpr Flag mapRings{"mapRings", kOff, kSetting, Owner::mapDisplay, page::mapDisplay, panel::none, kKeptByStyle | kResetByMapDisplay};
/// Map Appearance's cards open, kept since Map Display's groups are always open; no code reads it.
inline constexpr Retired mapStyleGroupsOpen{"mapStyleGroupsOpen", State::stored, Owner::mapDisplay, "Map Appearance's cards open"};

// MARK: - Sync Activity and capture (Applications, Sync)

/// Capture starts when Nextpad++ does.
inline constexpr Flag monitorAutoStart{"monitorAutoStart", kOff, kSetting, Owner::syncActivity, page::sync, panel::syncActivity};
/// Messages from other computers accepted.
inline constexpr Flag monitorRemote{"monitorRemote", kOff, kSetting, Owner::syncActivity, page::applications, panel::none};
/// The log captured QSOs go to (its path).
inline constexpr Text monitorTarget{"monitorTarget", kText, "", "", kSetting, Owner::syncActivity, page::none, panel::syncActivity};
/// How far each watched file was read: its inode and offset, "inode:offset", "|" between.
inline constexpr Text monitorFileOffsets{"monitorFileOffsets", kList, "", "|", kInternal, Owner::syncActivity, page::none, panel::none};
/// Before Applications: Monitor's sources (each on or off, and its port), watched files ("|" between) and WSJT-X's multicast group;
/// read once by adif_applications' load when no applications are kept, never written.
inline constexpr Flag monitorWsjtx{"monitorWsjtx", kOn, kSetting, Owner::applications, page::none, panel::none, kKeptByNone, State::moved};
inline constexpr Number monitorWsjtxPort{"monitorWsjtxPort", 0, unbounded, kSetting, Owner::applications, page::none, panel::none, kKeptByNone,
                                         State::moved};
inline constexpr Flag monitorAdif{"monitorAdif", kOn, kSetting, Owner::applications, page::none, panel::none, kKeptByNone, State::moved};
inline constexpr Number monitorAdifPort{"monitorAdifPort", 0, unbounded, kSetting, Owner::applications, page::none, panel::none, kKeptByNone,
                                        State::moved};
inline constexpr Flag monitorN1mm{"monitorN1mm", kOff, kSetting, Owner::applications, page::none, panel::none, kKeptByNone, State::moved};
inline constexpr Number monitorN1mmPort{"monitorN1mmPort", 0, unbounded, kSetting, Owner::applications, page::none, panel::none, kKeptByNone,
                                        State::moved};
inline constexpr Flag monitorTcp{"monitorTcp", kOff, kSetting, Owner::applications, page::none, panel::none, kKeptByNone, State::moved};
inline constexpr Number monitorTcpPort{"monitorTcpPort", 0, unbounded, kSetting, Owner::applications, page::none, panel::none, kKeptByNone,
                                       State::moved};
inline constexpr Flag monitorMaclogger{"monitorMaclogger", kOff, kSetting, Owner::applications, page::none, panel::none, kKeptByNone, State::moved};
inline constexpr Number monitorMacloggerPort{"monitorMacloggerPort", 0, unbounded, kSetting, Owner::applications, page::none, panel::none,
                                             kKeptByNone, State::moved};
inline constexpr Text monitorFiles{"monitorFiles", kList, "", "|", kSetting, Owner::applications, page::none, panel::none, kKeptByNone, State::moved};
inline constexpr Text monitorMulticast{"monitorMulticast", kText, "", "", kSetting, Owner::applications, page::none, panel::none, kKeptByNone,
                                       State::moved};
/// The applications set up, by id, in order; and each one's own ("application.", its id, "." and kind, on, port, multicast, path,
/// address, radio: adif_applications.cpp).
inline constexpr Text applications{"applications", kList, "", ",", kSetting, Owner::applications, page::applications, panel::none};
inline constexpr Record application{"application.", "an application's id, then .kind, .on, .port, .multicast, .path, .address or .radio",
                                    kSetting, Owner::applications, page::applications, panel::none};
/// The applications were kept once (Monitor's old settings aren't read again).
inline constexpr Flag applicationsMoved{"applicationsMoved", kOff, kInternal, Owner::applications, page::none, panel::none};
/// The sync pipelines, by id, in order; and each one's own ("sync.", its id, "." and its fields: adif_sync.cpp).
inline constexpr Text syncPipelines{"syncPipelines", kList, "", ",", kSetting, Owner::sync, page::sync, panel::none};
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
/// The radio connection before it was removed: dropped when the file is read.
inline constexpr Retired radioKind{"radioKind", State::dropped, Owner::radio, "the removed radio connection"};
inline constexpr Retired radioHost{"radioHost", State::dropped, Owner::radio, "the removed radio connection"};
inline constexpr Retired radioPort{"radioPort", State::dropped, Owner::radio, "the removed radio connection"};
/// The keys whose being set says Monitor was set up before Applications: adif_applications' load moves Monitor's settings only then.
inline constexpr const Spec *kMonitorSetUp[] = {&monitorTarget.spec,     &monitorWsjtx.spec, &monitorAdif.spec,       &monitorN1mm.spec,  &monitorTcp.spec,
                                                &monitorMaclogger.spec, &monitorFiles.spec, &monitorAutoStart.spec, &radioSource.spec};

// MARK: - Your station, profiles and activations

/// Your callsign and grid square.
inline constexpr Text stationCall{"stationCall", kText, "", "", kSetting, Owner::station, page::station, panel::station};
inline constexpr Text stationGrid{"stationGrid", kText, "", "", kSetting, Owner::station, page::station, panel::station};
/// The folder of your logs (Worked Before's index, an activation's log).
inline constexpr Text logsFolder{"logsFolder", kText, "", "", kSetting, Owner::station, page::station, panel::workedBefore};
/// The default station profile (its name).
inline constexpr Text profileDefault{"profileDefault", kText, "", "", kSetting, Owner::profiles, page::station, panel::none};
/// An activation running: on, its program, its references (",") and its log; where new activations' logs go (else logsFolder).
inline constexpr Flag activationActive{"activationActive", kOff, kView, Owner::activations, page::none, panel::startActivation};
inline constexpr Text activationProgram{"activationProgram", kText, "", "", kSetting, Owner::activations, page::none, panel::startActivation};
inline constexpr Text activationRefs{"activationRefs", kList, "", ",", kView, Owner::activations, page::none, panel::startActivation};
inline constexpr Text activationLog{"activationLog", kText, "", "", kView, Owner::activations, page::none, panel::startActivation};
inline constexpr Text activationFolder{"activationFolder", kText, "", "", kSetting, Owner::activations, page::none, panel::startActivation};
/// The Activation Tracker's program.
inline constexpr Text trackerProgram{"trackerProgram", kText, "", "", kView, Owner::activations, page::none, panel::tracker};
/// POTA Export's folder and station.
inline constexpr Text potaFolder{"potaFolder", kText, "", "", kSetting, Owner::logTools, page::none, panel::potaExport};
inline constexpr Text potaStation{"potaStation", kText, "", "", kSetting, Owner::logTools, page::none, panel::potaExport};

// MARK: - Contest

/// A contest running, and stopped (New QSO then empties its rows once).
inline constexpr Flag contestActive{"contestActive", kOff, kView, Owner::contest, page::none, panel::contest};
inline constexpr Flag contestStopped{"contestStopped", kOff, kView, Owner::contest, page::none, panel::contest};
/// The contest: FD, WFD, SERIAL or DEF; the defined contest's CONTEST_ID; Serial's CONTEST_ID; a QSO party's; your exchange.
inline constexpr Text contestPreset{"contestPreset", kChoice, "", "FD|WFD|SERIAL|DEF", kSetting, Owner::contest, page::none, panel::contest};
inline constexpr Text contestDef{"contestDef", kText, "", "", kSetting, Owner::contest, page::none, panel::contest};
inline constexpr Text contestId{"contestId", kText, "", "", kSetting, Owner::contest, page::none, panel::contest};
inline constexpr Text contestParty{"contestParty", kText, "", "", kSetting, Owner::contest, page::none, panel::contest};
inline constexpr Text contestSent{"contestSent", kText, "", "", kSetting, Owner::contest, page::none, panel::contest};

// MARK: - Uploads & Confirmations

/// TQSL's path; eQSL's nickname (QTH); Club Log's callsign; Wavelog's station.
inline constexpr Text tqslPath{"tqslPath", kText, "", "", kSetting, Owner::uploads, page::none, panel::uploads};
inline constexpr Text eqslNickname{"eqslNickname", kText, "", "", kSetting, Owner::uploads, page::none, panel::uploads};
inline constexpr Text clublogCall{"clublogCall", kText, "", "", kSetting, Owner::uploads, page::none, panel::uploads};
inline constexpr Text wavelogStation{"wavelogStation", kText, "", "", kSetting, Owner::uploads, page::none, panel::uploads};
/// The TQSL Station Location and certificate last used with no profile; and with a profile (its name in hex after ".").
inline constexpr Text tqslLocation{"tqslLocation", kText, "", "", kView, Owner::uploads, page::none, panel::uploads};
inline constexpr Text tqslCall{"tqslCall", kText, "", "", kView, Owner::uploads, page::none, panel::uploads};
inline constexpr Family<Text> tqslLocationFor{Text{"tqslLocation.", kText, "", "", kView, Owner::uploads, page::none, panel::uploads}, "",
                                              "a profile's name in hex"};
inline constexpr Family<Text> tqslCallFor{Text{"tqslCall.", kText, "", "", kView, Owner::uploads, page::none, panel::uploads}, "",
                                          "a profile's name in hex"};
/// When confirmations were last downloaded from each service ("YYYY-MM-DD HH:MM UTC").
inline constexpr Text lastDownloadQRZ{"lastDownloadQRZ", kText, "", "", kInternal, Owner::uploads, page::none, panel::none};
inline constexpr Text lastDownloadLoTW{"lastDownloadLoTW", kText, "", "", kInternal, Owner::uploads, page::none, panel::none};
inline constexpr Text lastDownloadEQSL{"lastDownloadEQSL", kText, "", "", kInternal, Owner::uploads, page::none, panel::none};
inline constexpr Text lastDownloadEqslInfo{"lastDownloadEqslInfo", kText, "", "", kInternal, Owner::uploads, page::none, panel::none};
inline constexpr Text lastDownloadDxqso{"lastDownloadDxqso", kText, "", "", kInternal, Owner::uploads, page::none, panel::none};
/// QRZCQ's last upload (seconds since 1970).
inline constexpr Number qrzcqLastUpload{"qrzcqLastUpload", 0, unbounded, kInternal, Owner::uploads, page::none, panel::none};

// MARK: - Lookups and accounts

/// QRZ.com refused a lookup until then (seconds since 1970); empty it doesn't.
inline constexpr Number qrzRefusedUntil{"qrzRefusedUntil", 0, unbounded, kInternal, Owner::lookups, page::none, panel::none};
/// Before ADIFLint-integrations.json: the accounts' order, the lookup's default, each account on ("accountOn", the source's number,
/// ":" and a label). Read once to move them there (adif_integrations' migrate), then removed.
inline constexpr Text accounts{"accounts", kList, "", ",", kSetting, Owner::accounts, page::none, panel::none, kKeptByNone, State::moved};
inline constexpr Text lookupDefault{"lookupDefault", kText, "", "", kSetting, Owner::accounts, page::none, panel::none, kKeptByNone, State::moved};
inline constexpr Family<Flag> accountOn{Flag{"accountOn", kOnUnless0, kSetting, Owner::accounts, page::none, panel::none, kKeptByNone, State::moved},
                                        "", "a source's number, and \":\" and a label"};

// MARK: - Spot Sources (Settings → Spot Sources, and as a panel)

/// Spothole: on, its programs' spots, its DX spots.
inline constexpr Flag spotsSpothole{"spotsSpothole", kOn, kSetting, Owner::spotSources, page::spotSources, panel::spotSources};
inline constexpr Flag spotsSpotholePrograms{"spotsSpotholePrograms", kOn, kSetting, Owner::spotSources, page::spotSources, panel::spotSources};
inline constexpr Flag spotsSpotholeDx{"spotsSpotholeDx", kOn, kSetting, Owner::spotSources, page::spotSources, panel::spotSources};
/// The DX cluster nodes, by id, in order; each one's own after "spotsCluster.", its id and ".".
inline constexpr Text spotsClusterIds{"spotsClusterIds", kList, "", ",", kSetting, Owner::spotSources, page::spotSources, panel::spotSources};
inline constexpr Family<Text> clusterName{Text{"spotsCluster.", kText, "", "", kSetting, Owner::spotSources, page::spotSources,
                                                    panel::spotSources},
                                               ".name", "a node's id"};
inline constexpr Family<Text> clusterHost{Text{"spotsCluster.", kText, "", "", kSetting, Owner::spotSources, page::spotSources,
                                                    panel::spotSources},
                                               ".host", "a node's id"};
inline constexpr Family<Number> clusterPort{Number{"spotsCluster.", 0, unbounded, kSetting, Owner::spotSources, page::spotSources,
                                                        panel::spotSources},
                                                 ".port", "a node's id"};
inline constexpr Family<Text> clusterLogin{Text{"spotsCluster.", kText, "", "", kSetting, Owner::spotSources, page::spotSources,
                                                     panel::spotSources},
                                                ".login", "a node's id"};
inline constexpr Family<Text> clusterCommands{Text{"spotsCluster.", kText, "", "", kSetting, Owner::spotSources, page::spotSources,
                                                        panel::spotSources},
                                                   ".commands", "a node's id"};
inline constexpr Family<Flag> clusterOn{Flag{"spotsCluster.", kOn, kSetting, Owner::spotSources, page::spotSources, panel::spotSources},
                                             ".on", "a node's id"};
inline constexpr Family<Flag> clusterNoSkimmer{Flag{"spotsCluster.", kOff, kSetting, Owner::spotSources, page::spotSources,
                                                         panel::spotSources},
                                                    ".noSkimmer", "a node's id"};
inline constexpr Family<Flag> clusterPost{Flag{"spotsCluster.", kOn, kSetting, Owner::spotSources, page::spotSources, panel::spotSources},
                                               ".post", "a node's id"};
/// A node's keys, all of them: "spotsCluster.", its id and "." (removed with the node).
inline constexpr Record clusterNode{"spotsCluster.", "a node's id, then .name, .host, .port, .login, .commands, .on, .noSkimmer, .post",
                                         kSetting, Owner::spotSources, page::spotSources, panel::spotSources};
/// Before 1.11, one node: its switch, host, port, login and commands; moved to the list once, then removed.
inline constexpr Flag spotsCluster{"spotsCluster", kOff, kSetting, Owner::spotSources, page::none, panel::none, kKeptByNone, State::moved};
inline constexpr Text spotsClusterHost{"spotsClusterHost", kText, "", "", kSetting, Owner::spotSources, page::none, panel::none, kKeptByNone,
                                          State::moved};
inline constexpr Text spotsClusterPort{"spotsClusterPort", kText, "", "", kSetting, Owner::spotSources, page::none, panel::none, kKeptByNone,
                                          State::moved};
inline constexpr Text spotsClusterLogin{"spotsClusterLogin", kText, "", "", kSetting, Owner::spotSources, page::none, panel::none, kKeptByNone,
                                           State::moved};
inline constexpr Text spotsClusterCommands{"spotsClusterCommands", kText, "", "", kSetting, Owner::spotSources, page::none, panel::none,
                                              kKeptByNone, State::moved};
inline constexpr Flag spotsClustersMoved{"spotsClustersMoved", kOff, kInternal, Owner::spotSources, page::none, panel::none};
/// PSKReporter: on, what it asks for (0 ... 3), the call and area asked about, the e-mail it is asked with, when it was last asked.
inline constexpr Flag spotsPsk{"spotsPsk", kOn, kSetting, Owner::spotSources, page::spotSources, panel::spotSources};
inline constexpr Number spotsPskQuery{"spotsPskQuery", 0, {0, 3}, kSetting, Owner::spotSources, page::spotSources, panel::spotSources};
inline constexpr Text spotsPskCall{"spotsPskCall", kText, "", "", kSetting, Owner::spotSources, page::spotSources, panel::spotSources};
inline constexpr Text spotsPskArea{"spotsPskArea", kText, "", "", kSetting, Owner::spotSources, page::spotSources, panel::spotSources};
inline constexpr Text spotsPskEmail{"spotsPskEmail", kText, "", "", kSetting, Owner::spotSources, page::spotSources, panel::spotSources};
inline constexpr Number spotsPskLast{"spotsPskLast", 0, unbounded, kInternal, Owner::spotSources, page::none, panel::none};
/// ClubsOTA: added, on, its board's spots; HRDLog.net on.
inline constexpr Flag spotsClubsotaAdded{"spotsClubsotaAdded", kOff, kSetting, Owner::spotSources, page::spotSources, panel::spotSources};
inline constexpr Flag spotsClubsota{"spotsClubsota", kOn, kSetting, Owner::spotSources, page::spotSources, panel::spotSources};
inline constexpr Flag spotsClubsotaBoard{"spotsClubsotaBoard", kOff, kSetting, Owner::spotSources, page::spotSources, panel::spotSources};
inline constexpr Flag spotsHrdlog{"spotsHrdlog", kOn, kSetting, Owner::spotSources, page::spotSources, panel::spotSources};
/// The sources' cards in order, by key.
inline constexpr Text spotsOrder{"spotsOrder", kList, "", ",", kView, Owner::spotSources, page::spotSources, panel::spotSources};

// MARK: - Database

/// Record spots; keep them so many days (0 for ever); back up daily; the last backup ("YYYY-MM-DD HH:MM UTC", and in seconds); its
/// file (empty: ADIFLint.sqlite in the config folder; no control sets it).
inline constexpr Flag dbRecordSpots{"dbRecordSpots", kOff, kSetting, Owner::database, page::database, panel::none};
inline constexpr Number dbKeepSpotDays{"dbKeepSpotDays", 30, {0, INT_MAX}, kSetting, Owner::database, page::database, panel::none};
inline constexpr Flag dbAutoBackup{"dbAutoBackup", kOff, kSetting, Owner::database, page::database, panel::none};
inline constexpr Text dbLastBackup{"dbLastBackup", kText, "", "", kInternal, Owner::database, page::none, panel::none};
inline constexpr Number dbLastBackupEpoch{"dbLastBackupEpoch", 0, unbounded, kInternal, Owner::database, page::none, panel::none};
inline constexpr Text dbPath{"dbPath", kText, "", "", kSetting, Owner::database, page::none, panel::none};

// MARK: - QSO Data and POTA

/// The country data's release, as its file said it.
inline constexpr Text countryRelease{"countryRelease", kText, "", "", kInternal, Owner::countryData, page::none, panel::none};
/// The park outlines' location downloaded for (POTA's, "US-CO"); shown on the map.
inline constexpr Text outlinesLocation{"outlinesLocation", kText, "", "", kSetting, Owner::parkOutlines, page::referenceData, panel::none};
inline constexpr Flag parkOutlinesOn{"parkOutlinesOn", kOnUnless0, kSetting, Owner::parkOutlines, page::referenceData, panel::none};

// MARK: - General (the Settings page)

/// The language: a code ("de"), or empty Nextpad++'s.
inline constexpr Text uiLanguage{"uiLanguage", kText, "", "", kSetting, Owner::preferences, page::general, panel::none};
/// Night Mode; Offline Mode (written "1" or ""); a slow connection (the same).
inline constexpr Flag nightMode{"nightMode", kOff, kSetting, Owner::preferences, page::general, panel::menuAndAids};
inline constexpr Flag offline{"offline", kOff, kSetting, Owner::preferences, page::general, panel::menuAndAids};
inline constexpr Flag slowNetwork{"slowNetwork", kOff, kSetting, Owner::preferences, page::general, panel::none};
/// A menu command's own keyboard shortcut: "shortcut." and the command's id.
inline constexpr Family<Text> shortcut{Text{"shortcut.", kText, "", "", kSetting, Owner::shortcuts, page::general, panel::none}, "",
                                       "a menu command's id"};
/// Written at the welcome (the first run); no code reads it (the file's being there says it isn't the first run).
inline constexpr Flag firstRunDone{"firstRunDone", kOff, kInternal, Owner::preferences, page::none, panel::none, kKeptByNone, State::stored};
/// Containment's switch before it was the only way; no code reads it.
inline constexpr Retired windowContainment{"windowContainment", State::stored, Owner::console, "panels' content in their hosts, now always"};

// MARK: - The Settings window

/// The page Settings showed last (a page table key, Settings/PageTable.mm), shown again when Settings opens; kept as each page is
/// shown, by its row, the keyboard, a search result or a deep link.
inline constexpr Text settingsPage{"settingsPage", kText, "station", "", kView, Owner::settings, page::none, panel::settings};

// MARK: - Where the windows were left

/// Each tool's window and Settings', where it was left, by its identifier ("checklog.window"): adif_layout's writeFrames. Once for every
/// layout: a layout switch moves only the panels, whose own windows' frames are in the layouts (consoleLayout's "frames"). A key of its
/// own, not a member of a layout: an earlier build writes it back as any key it doesn't know, and Restore Default Layout leaves it.
inline constexpr Text windowFrames{"windowFrames", kJson, "", "", kView, Owner::logTools, page::none, panel::none, kResetByToolWindows};

// MARK: - The log tools' windows

/// Check Log: one row for a problem repeated in many records.
inline constexpr Flag checkLogGroup{"checkLogGroup", kOnUnless0, kView, Owner::checkLog, page::none, panel::checkLog};
/// Awards: the site's id, and what it shows (0 ... 2).
inline constexpr Text awardsSite{"awardsSite", kText, "", "", kView, Owner::awards, page::none, panel::awards};
inline constexpr Number awardsShow{"awardsShow", 0, {0, 2}, kView, Owner::awards, page::none, panel::awards};
/// QSL Labels: the sheet (its index) and the closing line (empty: "TNX QSO 73", translated).
inline constexpr Number labelSheet{"labelSheet", 0, unbounded, kView, Owner::labels, page::none, panel::labels};
inline constexpr Text labelClosing{"labelClosing", kText, "", "", kSetting, Owner::labels, page::none, panel::labels};
/// Sort and Organize: what it does ("sort", "fields", both), its sort and its field order.
inline constexpr Text organizeDo{"organizeDo", kText, "", "", kView, Owner::logTools, page::none, panel::organize};
inline constexpr Text organizeSort{"organizeSort", kText, "", "", kView, Owner::logTools, page::none, panel::organize};
inline constexpr Text organizeFields{"organizeFields", kList, "", ",", kView, Owner::logTools, page::none, panel::organize};
/// Log Summary: "charts" or text.
inline constexpr Text summaryView{"summaryView", kChoice, "text", "text|charts", kView, Owner::summary, page::none, panel::summary};
/// Enrich Log's source last used (an ADIFSource).
inline constexpr Number enrichLast{"enrichLast", 0, unbounded, kView, Owner::enrich, page::none, panel::enrich};
/// Import, Export and Upload: each one's choice last used (its index), when it is kept.
inline constexpr Number importLast{"importLast", 0, unbounded, kView, Owner::imports, page::none, panel::families};
inline constexpr Number exportLast{"exportLast", 0, unbounded, kView, Owner::imports, page::none, panel::families};
inline constexpr Number uploadLast{"uploadLast", 0, unbounded, kView, Owner::imports, page::none, panel::families};
/// Time Shift's time zone (its name).
inline constexpr Text timeShiftZone{"timeShiftZone", kText, "", "", kView, Owner::logTools, page::none, panel::timeShift};

// MARK: - What the workflows and the operating styles start from

/// A value a workflow or an operating style starts from.
struct Preset {
    const Spec *setting;
    const char *value;
};
/// Live's first time, the spots, with their calls; the countries and parks you worked shaded; the grey line; the list of spots
/// (Workflows.mm's liveDefault: a key kept by a workflow that isn't here starts empty).
inline constexpr Preset kLiveFirst[] = {
    {&mapShowSpots.spec, "1"}, {&mapSpotLines.spec, "0"}, {&mapSpotLabels.spec, "1"}, {&mapSquares.spec, "0"}, {&mapGrid.spec, "0"},
    {&mapLabels.spec, "0"}, {&mapDxcc.spec, "1"}, {&mapCountries.spec, "0"}, {&mapShowPota.spec, "1"}, {&mapPota.spec, "0"},
    {&mapShowStates.spec, "0"}, {&mapUsStates.spec, "0"}, {&mapShowCounties.spec, "0"}, {&mapCounties.spec, "0"}, {&mapShowCq.spec, "0"},
    {&mapCqZones.spec, "0"}, {&mapShowItu.spec, "0"}, {&mapItuZones.spec, "0"}, {&mapShowIota.spec, "0"}, {&mapIota.spec, "0"},
    {&mapCities.spec, "0"}, {&mapContacts.spec, "0"}, {&mapPaths.spec, "0"}, {&mapMine.spec, "1"}, {&mapColorBy.spec, "0"},
    {&mapListKind.spec, "3"}, {&mapQuickView.spec, "0"}, {&mapGreyLine.spec, "1"}, {&mapDayNight.spec, "0"}};
/// DX Chase's, over Live's: Needed on its band, plain DX spots, none of your own country's stations, no parks.
inline constexpr Preset kDxChaseFirst[] = {{&mapQuickView.spec, "1"}, {&mapShowPota.spec, "0"}, {&mapSpotsProgram.spec, "-"}, {&mapSpotsDxOnly.spec, "1"}};
/// POTA's, over Live's: POTA activators, every park, no DXCC shading.
inline constexpr Preset kPotaFirst[] = {{&mapQuickView.spec, "6"}, {&mapShowPota.spec, "1"}, {&mapPota.spec, "1"}, {&mapPotaLabels.spec, "1"},
                                        {&mapDxcc.spec, "0"},      {&mapGreyLine.spec, "0"},  {&mapSpotsProgram.spec, "POTA"}};
/// Each operating style's own defaults (adif_styles' defaults; docs/OPERATING_STYLES_PLAN.md, "Stage 0 definition"): History's Quick
/// View 10 is Contacts; Live's 0 All spots, 1 Needed on its band; palette 0 Standard, 2 High contrast.
inline constexpr Preset kSocialDefaults[] = {{&mapWorkflow.spec, "0"}, {&mapQuickView.spec, "10"}, {&mapShowSpots.spec, "0"}, {&mapPalette.spec, "0"}};
inline constexpr Preset kChasingDefaults[] = {{&mapWorkflow.spec, "2"}, {&mapQuickView.spec, "1"}, {&mapGreyLine.spec, "1"}, {&mapPalette.spec, "0"}};
/// Contest: nothing moves by itself (the beacons, which take turns every 10 seconds, off).
inline constexpr Preset kContestDefaults[] = {{&mapWorkflow.spec, "1"}, {&mapQuickView.spec, "0"}, {&mapShowSpots.spec, "1"},
                                              {&mapSpotLabels.spec, "1"}, {&mapShowCq.spec, "1"},  {&mapCqZones.spec, "1"},
                                              {&mapDxcc.spec, "0"},       {&mapBeacons.spec, "0"}, {&mapPalette.spec, "2"}};
/// Portable: no feed starts by itself (no spots, solar data or aurora), and no grid over the contacts.
inline constexpr Preset kPortableDefaults[] = {{&mapWorkflow.spec, "0"}, {&mapQuickView.spec, "10"}, {&mapShowSpots.spec, "0"}, {&mapGreyLine.spec, "0"},
                                               {&mapDayNight.spec, "0"}, {&mapSolar.spec, "0"},      {&mapAurora.spec, "0"},   {&mapGrid.spec, "0"},
                                               {&mapPalette.spec, "2"},  {&mapTextSize.spec, "1"},   {&mapRings.spec, "1"}};

// MARK: - Every declaration

/// Every declaration, in the order they are declared (grouped by owner), for the printed registry, the tests and the plan's Reset and
/// search.
const std::vector<const Spec *> &all();
/// The head: the editor's options, written first, in this order, whatever they hold (adifhost::Options before).
const std::vector<const Spec *> &writtenFirst();

}  // namespace adif::settings
