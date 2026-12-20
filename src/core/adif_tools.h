// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Log tools built on the DocModel: a table of the log, a summary report, bulk edits, time shifts, sorting, duplicates,
// merging another log, CSV export, POTA activations and per-park export, and worked-before entries. Plain C++17.
//
// The POTA rules they follow are in the POTA section, with their sources.
// See: docs/USER_GUIDE.md, "Log Table, Summary and Worked Before", "Editing the whole log" and "Activations: POTA, WWFF
//      and SOTA".
#pragma once

#include "adif_edit.h"
#include "adif_lint.h"

#include <functional>
#include <map>
#include <string>
#include <string_view>
#include <vector>

namespace adif {

// MARK: - Records as values

/// A record of the log, its fields as values.
struct Record {
    int group = -1;   ///< index into DocModel::groups
    int number = 0;   ///< 1-based record number
    std::vector<std::pair<std::string, std::string>> fields;  ///< upper-case name, value; in order
    /// The first value of a field (case-insensitive name); empty if absent.
    const std::string &get(std::string_view name) const;
    /// Whether the record has the field (empty or not).
    bool has(std::string_view name) const;
};

/// Every record (non-header group) in document order.
std::vector<Record> records(std::string_view text, const DocModel &m);
/// A name for each record that survives edits elsewhere in the log: "CALL|QSO_DATE|TIME_ON|BAND|MODE", with "#2",
/// "#3"... on repeats.
std::vector<std::string> recordKeys(const std::vector<Record> &recs);
/// Row `row` of `keys` (named keys[row]) among `now`, the same rows' names later: the index of the one with its key, or -1
/// when none has it, more than one has, or another key, then or now, begins with it or is its beginning. Such keys name rows
/// told apart only by their order (recordKeys's repeats: "K1AB|…", "K1AB|…#2"), which rows coming and going change.
long rowFollowed(const std::vector<std::string> &keys, long row, const std::vector<std::string> &now);
/// rowFollowed for each of `rows`, the same answers, in O(n log n) for them all (each set of keys sorted once).
std::vector<long> rowsFollowed(const std::vector<std::string> &keys, const std::vector<long> &rows, const std::vector<std::string> &now);
/// The records `rows` of `then` (indices into it) among `now`, the same log's records later: each one's index in `now`, or
/// -1. By place when `now` is `then` field for field (nothing that names a record changed, so twins are told apart by their
/// order); else by key (rowsFollowed), so a record that went, or that can't be told from another, is -1.
std::vector<long> recordsFollowed(const std::vector<Record> &then, const std::vector<long> &rows, const std::vector<Record> &now);
/// Whether `now` holds what `then` held: every field but the tracking ones (isTrackingField: statuses, their dates, APP_
/// fields) with the same value, in any order. A record followed to its place after a service's reply but not the same is not
/// what the service took, so it isn't marked as sent.
bool sameData(const Record &then, const Record &now);

/// Applies sorted, non-overlapping edits to a copy of the text; an edit out of order or overlapping the one before is skipped.
std::string applyTextEdits(std::string_view text, const std::vector<TextEdit> &edits);

// MARK: - Dates and times

// Days count from 1970-01-01; times are seconds of the day.

/// Reads an ADIF date, YYYYMMDD, as days; false when it isn't a real date.
bool parseAdifDate(std::string_view date, long *days);
/// Reads an ADIF time, HHMM or HHMMSS, as seconds of the day; false when it isn't a time.
bool parseAdifTime(std::string_view time, int *seconds);
/// Days as an ADIF date, YYYYMMDD.
std::string formatAdifDate(long days);
/// Seconds of the day as an ADIF time, HHMM or HHMMSS (taken modulo a day).
std::string formatAdifTime(int seconds, bool withSeconds);
/// An ADIF date as "YYYY-MM-DD" for display; the input when malformed.
std::string displayDate(std::string_view date);
/// An ADIF time as "HH:MM[:SS]" for display; the input when malformed.
std::string displayTime(std::string_view time);
/// QSO_DATE + TIME_ON as seconds since 1970, or -1 when either is missing or malformed.
long long qsoStart(const Record &r);

/// The mode POTA stores: SUBMODE when given, else MODE (upper case).
std::string effectiveMode(const Record &r);
/// BAND, or the band containing FREQ when BAND is missing (lower case as in the spec).
std::string effectiveBand(const Record &r);

// MARK: - Log table and summary

/// Columns for a table of the log: the usual QSO fields the log has values for, in a fixed order, then its other fields,
/// the contact's before the station's own (MY_..., STATION_CALLSIGN), each by how many records have them.
std::vector<std::string> tableColumns(const std::vector<Record> &recs);

/// A plain-text summary: counts, date range, bands, modes, days, entities, states, grids, parks, QSL and upload status.
std::string summaryReport(std::string_view text, const DocModel &m, std::string_view title);

// MARK: - Bulk edits

/// What a bulk edit does to its fields.
enum class BulkAction { Set, Replace, Remove, Rename, Case };
/// The case BulkAction::Case puts a value in (changeCase).
enum class TextCase { Upper, Lower, Title };

/// A bulk edit, as Bulk Edit's window sets it.
struct BulkEdit {
    BulkAction action = BulkAction::Set;  ///< what it does
    std::string field;          ///< the field to change; all but Rename take a list ("NAME, QTH")
    std::string value;          ///< Set: the new value; Replace: the replacement text
    std::string find;           ///< Replace: the text to find (ASCII case-insensitive), every occurrence
    std::string newName;        ///< Rename: the new field name
    bool onlyMissing = false;   ///< Set: only records without the field (or with it empty)
    TextCase textCase = TextCase::Upper;  ///< Case: the case
};

/// Text in another case (ASCII letters only; other bytes are kept). Title Case is for names and places: "o'brien-SMITH" ->
/// "O'Brien-Smith", "MCDONALD" -> "McDonald", "JOHN SMITH III" -> "John Smith III"; a word with a digit (an address, a call)
/// is kept.
std::string changeCase(std::string_view s, TextCase c);
/// Field names from "NAME, QTH MY_CITY" (commas, semicolons or spaces), upper case, each once, in order.
std::vector<std::string> fieldNameList(std::string_view s);

/// "Only where FIELD [not] <kind> VALUE". Text compares ignore ASCII case and the spaces around a value. Less, Greater and
/// Between compare numbers (dates too) by value, an HHMM time as HHMM00, and other text alphabetically. A record without the
/// field matches only Missing (and Equals ""): `invert` (NOT) turns that around too.
struct RecordFilter {
    /// How the field's value is compared with `value`.
    enum Kind { All, Equals, Contains, StartsWith, EndsWith, OneOf, Pattern, Regex, Less, Greater, Between, Missing, Present };
    Kind kind = All;      ///< All matches every record
    std::string field;    ///< the field compared; empty matches every record
    /// The value compared with. OneOf: "A, B, C"; Pattern: * any run, ? one character, the whole value; Regex: ECMAScript,
    /// found anywhere (anchor with ^ $); Between: "low, high", inclusive.
    std::string value;
    bool invert = false;  ///< NOT: the records that don't match
};
/// Whether a record matches the filter.
bool matchesFilter(const Record &r, const RecordFilter &f);
/// Why the filter can't be used, or "": a bad regular expression, Between without two values...
std::string filterProblem(const RecordFilter &f);

/// One planned change to one field of one record.
struct PlannedChange {
    /// What happens to the field.
    enum Kind { Add, Change, Remove, Rename };
    Kind kind = Change;       ///< what happens to the field
    int group = -1;           ///< DocModel group
    int record = 0;           ///< 1-based, for display
    size_t fieldIndex = 0;    ///< DocModel::fields index (Change, Remove, Rename)
    std::string call;         ///< the record's CALL, for display
    std::string field;        ///< upper case
    std::string before, after;  ///< values; for Rename, the old and new names
};

/// The changes a tool plans, for its preview and then planEdits.
struct ChangePlan {
    std::vector<PlannedChange> changes;  ///< in record order
    size_t records = 0;      ///< records with at least one change
    size_t skipped = 0;      ///< records left alone
    std::string skipReason;  ///< why, when skipped > 0; why nothing can be planned, when it can't
};

/// Plans a bulk edit over the given groups (DocModel indices).
ChangePlan planBulkEdit(std::string_view text, const DocModel &m, const std::vector<int> &groups, const BulkEdit &op);
/// Plans shifting QSO_DATE/TIME_ON (and QSO_DATE_OFF/TIME_OFF) by `minutes`, keeping each time's HHMM or HHMMSS form.
/// Records without a valid date and time are skipped.
ChangePlan planTimeShift(std::string_view text, const DocModel &m, const std::vector<int> &groups, long long minutes);
/// Sets a record's shift: gets the record's start (QSO_DATE + TIME_ON as written, in seconds since 1970) and sets the
/// seconds to add, or returns false with `why` to leave the record alone.
using ShiftFor = std::function<bool(long long start, long long *seconds, std::string *why)>;
/// planTimeShift with an amount per record, for example a time zone's offset on the QSO's date (ShiftFor). The end moves
/// by the start's amount.
ChangePlan planTimeShiftWith(std::string_view text, const DocModel &m, const std::vector<int> &groups, const ShiftFor &shiftFor);

/// What a local wall-clock time is in UTC: one instant, none (the clocks jumped over it), or two (it happened twice).
enum class LocalTime { Unique, Skipped, Repeated };
/// A local wall-clock time (seconds since 1970, read as if it were UTC) to UTC in a zone whose offset from UTC at a UTC
/// instant is offsetAt(utc) seconds (east positive, daylight saving included). Skipped: the clocks jumped over it (spring
/// forward). Repeated: it happened twice (fall back); `utc` gets the first.
LocalTime localToUtc(long long wall, const std::function<long long(long long utc)> &offsetAt, long long *utc);
/// Plans DISTANCE (km, short path) from MY_GRIDSQUARE and GRIDSQUARE for records that have both locators and no DISTANCE
/// yet. Others are skipped with the reason.
ChangePlan planDistance(std::string_view text, const DocModel &m, const std::vector<int> &groups);
/// The edits for planned changes: values rewritten with correct lengths, new fields inserted at each record's end (one
/// insertion per record), names renamed in place. Sorted and non-overlapping.
std::vector<TextEdit> planEdits(std::string_view text, const DocModel &m, const std::vector<PlannedChange> &changes,
                                LengthUnit unit, bool utf8);

// MARK: - Sorting, duplicates, merging

/// The document with its records in QSO_DATE/TIME_ON order. Records without a valid date and time keep their order, after
/// the others. Comments between records move with the record after them; blank runs between records become the log's usual
/// separator. Needs canReformat() on the lint result and every record ended by <EOR> (else the text comes back as it is).
/// `changed` reports whether the order changed.
std::string sortedByTime(std::string_view text, const DocModel &m, std::string_view eol, bool *changed);

/// Text order with digit runs compared by value ("K2AB" before "K10AB") and case ignored; two plain numbers ("-10",
/// "14.074") compare as numbers. -1, 0 or 1.
int naturalCompare(std::string_view a, std::string_view b);
/// `text` whole when it is at most `most` bytes; else its start and "…", in no more than that, cut between letters (in text
/// that isn't UTF-8, between bytes).
std::string shortened(std::string_view text, size_t most);
/// `text` whole when it is at most `most` bytes; else "…" and its end, in no more than that, cut between letters as
/// shortened() cuts: a program's report, whose last lines say what happened.
std::string shortenedTail(std::string_view text, size_t most);
/// Two values of a field, in the order a log sorts them: bands by frequency (160m before 20m, known bands first), dates and
/// times in time order (with or without - and :), numbers by value, anything else as naturalCompare. -1, 0 or 1.
int compareFieldValues(std::string_view field, std::string_view a, std::string_view b);

/// A field to sort by, and its direction.
struct SortKey {
    std::string field;  ///< an ADIF field name
    bool descending = false;  ///< largest first
};
/// The document with its records ordered by the keys, the first key first. A record without a value for a key goes after
/// those with one, whichever the direction; records that tie keep their order. Comments and separators as sortedByTime(),
/// with the same requirements.
std::string sortedBy(std::string_view text, const DocModel &m, const std::vector<SortKey> &keys, std::string_view eol,
                     bool *changed);

/// Every record's fields put in `order` (the ones it has), the others after them in their own order. Each data specifier is
/// copied byte for byte and the whitespace between fields stays where it was: only the order changes. The header is left
/// alone, and so is a record with a wrong length or anything but whitespace between its fields (counted in `skipped`).
/// `changedRecords` counts the records edited.
std::vector<TextEdit> fieldOrderEdits(std::string_view text, const DocModel &m, const std::vector<std::string> &order,
                                      size_t *changedRecords, size_t *skipped);

/// How Find Duplicates tells the same contact.
struct DupeOptions {
    int windowMinutes = 2;  ///< start times this close are the same contact
};

/// The same contact: same CALL, band and mode (MODE, and SUBMODE when both have one), start times within the window, and no
/// different STATION_CALLSIGN, MY_SIG_INFO, SIG_INFO or program reference (MY_POTA_REF, POTA_REF, MY_SOTA_REF, SOTA_REF,
/// MY_WWFF_REF, WWFF_REF): park-to-park lines repeated for each park of a multi-park activation are not duplicates.
bool sameQso(const Record &a, const Record &b, const DupeOptions &opt);

/// For New QSO: records POTA would count as the same contact as `qso` (record numbers): same CALL, band (BAND or FREQ),
/// mode (MODE, and SUBMODE when both have one) and UTC date, and no different STATION_CALLSIGN, MY_SIG_INFO, SIG_INFO or
/// program reference (as sameQso). A park-to-park contact logged once for each park of a two-fer is not a repeat.
std::vector<int> sameContactAs(std::string_view text, const DocModel &m, const Record &qso);
/// Records logging this station under any of its calls (K1ABC, K1ABC/P, VE3/K1ABC).
size_t timesWorkedAs(std::string_view text, const DocModel &m, std::string_view call);

/// A set of duplicates: the record kept, the ones removed, and what the kept one lacks.
struct DupeSet {
    int keep = -1;                 ///< group kept: the one with the most fields that have a value, else the first
    std::vector<int> remove;       ///< groups removed
    std::vector<std::pair<std::string, std::string>> fill;  ///< fields the kept record lacks, from the removed ones
};
/// The sets of records that are the same contact (sameQso), in log order.
std::vector<DupeSet> findDuplicates(std::string_view text, const DocModel &m, const DupeOptions &opt);
/// The edits removing the duplicate records (each with the blank run after it) and, when `fill` is set, adding the missing
/// fields to the kept records.
std::vector<TextEdit> duplicateEdits(std::string_view text, const DocModel &m, const std::vector<DupeSet> &sets, bool fill,
                                     LengthUnit unit, bool utf8);

/// The source records, rebuilt in the target's layout and length unit, joined for appendRecord().
std::string mergedRecords(std::string_view source, const DocModel &sourceModel, const std::vector<int> &groups,
                          Layout layout, std::string_view eol, LengthUnit unit, bool utf8);

// MARK: - Spreadsheet editing (the Log Table)

/// A value typed or pasted into a cell of the Log Table.
struct CellChange {
    int group = -1;     ///< the record (DocModel group)
    std::string field;  ///< upper case
    std::string value;  ///< empty: remove the field
};
/// What to write for a value typed or pasted into a table cell: a date shown as 2026-10-06 or 2026/10/06 is written
/// 20261006, a time shown as 22:30 or 22:30:15 is written 2230 or 223015; anything else is trimmed.
std::string cellValue(std::string_view field, std::string_view shown);
/// Edits setting each record's fields: a field the record has gets the new value (or is removed when the value is empty), a
/// new one is added before <EOR>, and the last change to a field wins. Sorted and non-overlapping, one record's changes
/// never overlapping another's.
std::vector<TextEdit> cellEdits(std::string_view text, const DocModel &m, const std::vector<CellChange> &changes,
                                LengthUnit unit, bool utf8);
/// Edits removing these records, each with the blank run after it (the last record: the blank run before it). Sorted and
/// non-overlapping.
std::vector<TextEdit> removeRecordsEdits(std::string_view text, const DocModel &m, const std::vector<int> &groups);
/// Tab-separated rows for a spreadsheet (Numbers, Excel): a value with a tab, quote or line break is quoted, quotes doubled;
/// lines end in CR LF.
std::string toTsv(const std::vector<std::vector<std::string>> &rows);

// MARK: - Quick fixes

/// Edits applying the repairs of `diagnostics` (from lint() of `text` with buildModel; see Diagnostic::fixes) as one
/// change. Records with a wrong length are left alone (Fix Field Lengths first); where two repairs touch the same text the first
/// wins. *applied: how many diagnostics' repairs the edits carry.
std::vector<TextEdit> quickFixEdits(std::string_view text, const DocModel &m, const std::vector<Diagnostic> &diagnostics,
                                    LengthUnit unit, bool utf8, size_t *applied = nullptr);

// MARK: - CSV

/// CSV as RFC 4180 has it: a header row of field names, CRLF line ends, values with a comma, quote or line break quoted. A
/// value a spreadsheet would run as a formula (starting with =, +, -, @, tab or CR and not a plain number such as -10) gets
/// a leading apostrophe.
std::string toCsv(const std::vector<Record> &recs, const std::vector<std::string> &columns);

// MARK: - POTA

// POTA rules used here (docs.pota.app/docs/rules.html, modified 2026-10-04):
//   - an activation is 10 or more QSOs from one park in one UTC day;
//   - a QSO is unique by station, CALL, MODE (SUBMODE supersedes MODE),
//     QSO_DATE, BAND, MY_SIG_INFO, SIG_INFO and location; repeats are rejected;
//   - CALL may not be the STATION_CALLSIGN or OPERATOR;
//   - required: STATION_CALLSIGN or OPERATOR, CALL, QSO_DATE, TIME_ON, BAND,
//     MODE or SUBMODE; MY_SIG=POTA with MY_SIG_INFO naming the park;
//   - a separate log for each park of a multi-park activation.
// File names (docs.pota.app/docs/activator_reference/submitting_logs.html,
// modified 2026-07-08): callsign@park-YYYYMMDD.adi, with the state appended
// for a park that spans several (W8MSC@US-4239-20181231-US-MI.adi).
// MY_POTA_REF/POTA_REF are comma lists of xxxx-nnnnn[@yyyyyy] (ADIF 3.1.7 POTARef).

/// Whether a reference is a POTA park: xxxx-nnnn[n][@yyyyyy] (ADIF POTARef).
bool isPotaRef(std::string_view ref);
/// The logging station's parks: MY_POTA_REF's list, else MY_SIG_INFO (a comma list too) when MY_SIG is POTA, or is empty
/// and the value is a park reference.
std::vector<std::string> myParks(const Record &r);
/// The other station's parks: POTA_REF's list, else SIG_INFO when SIG is POTA (or empty and the value is a park
/// reference).
std::vector<std::string> theirParks(const Record &r);
/// STATION_CALLSIGN, else OPERATOR (upper case).
std::string stationCall(const Record &r);

/// Award programs with references: Parks on the Air, World Wide Flora & Fauna, Summits on the Air.
enum class Program { POTA, WWFF, SOTA };
/// A program's short name: "POTA", "WWFF" or "SOTA".
const char *programName(Program p);
struct Record;
/// The logging station's (`mine`) or the other station's references in a program: POTA as myParks()/theirParks(); WWFF
/// from MY_WWFF_REF/WWFF_REF, else SIG WWFF with SIG_INFO; SOTA from MY_SOTA_REF/SOTA_REF, else SIG SOTA with SIG_INFO.
std::vector<std::string> programRefs(const Record &r, Program p, bool mine);

/// An activation: a station's QSOs from one reference on one UTC day (WWFF: over the days it takes), and how they count.
struct Activation {
    Program program = Program::POTA;  ///< the program
    size_t needed = 10;    ///< QSOs (SOTA: different stations) for the activation to count
    std::string station;   ///< STATION_CALLSIGN or OPERATOR; may be empty
    std::string park;      ///< the reference as logged (POTA with any @location)
    std::string date;      ///< YYYYMMDD (UTC); for WWFF the first day
    std::string lastDate;  ///< WWFF: the last day (its 44 QSOs may span several)
    std::vector<int> groups;  ///< the records, in document order
    size_t qsos = 0;          ///< unique QSOs that count
    size_t duplicates = 0;    ///< repeats POTA would reject
    size_t invalid = 0;       ///< missing required fields, or working your own call
    size_t p2p = 0;           ///< counted QSOs with the other station in a park
    size_t noStation = 0;     ///< records without STATION_CALLSIGN or OPERATOR, counted for `station`
    std::string first, last;  ///< TIME_ON (HHMMSS) of the earliest and latest record
    std::map<std::string, size_t> bands, modes;  ///< counted QSOs
    /// Whether it has the QSOs it needs.
    bool activated() const { return qsos >= needed; }
};
/// The POTA activations: one per station, park and UTC date, in date order. Records without STATION_CALLSIGN or OPERATOR
/// count for `defaultStation`, or else for the station most of the log's records name.
std::vector<Activation> activations(std::string_view text, const DocModel &m, std::string_view defaultStation = {});

/// A file for POTA, for one activation.
struct PotaFile {
    std::string name;     ///< callsign@park-YYYYMMDD[-location].adi
    std::string station, park, date;  ///< the activation's station, park and UTC date (YYYYMMDD)
    std::string text;     ///< a complete ADI file
    size_t records = 0, qsos = 0;  ///< its records, and the QSOs that count
    std::vector<std::string> notes;  ///< e.g. "7 QSOs: 3 short of an activation"
};
/// One file per station, park and UTC day. Each record gets MY_SIG=POTA, MY_SIG_INFO=park (without its @location; and
/// MY_POTA_REF=park if it had MY_POTA_REF), and STATION_CALLSIGN (`defaultStation`, else the log's usual station) when it
/// has neither STATION_CALLSIGN nor OPERATOR. '/', '\', ':' and spaces in a callsign become '_' in the file name; names are
/// unique ("-2" is added if two would clash).
std::vector<PotaFile> potaExport(std::string_view text, const DocModel &m, std::string_view defaultStation,
                                 std::string_view programVersion, std::string_view utcTimestamp, std::string_view eol,
                                 LengthUnit unit, bool utf8, std::string_view todayUtc);

/// A POTA spot (api.pota.app/spot/activator, checked 2026-10-07: "frequency" in kHz as text, "mode" SSB, CW, FT8, FT4 or
/// empty, "reference" the park) as New QSO fields: CALL, FREQ (MHz), BAND, MODE and SUBMODE (SSB: LSB below 10 MHz except
/// 60 m, else USB; FT4 is MFSK/FT4; any other ADIF mode or submode by name), SIG=POTA, SIG_INFO and POTA_REF. Unusable
/// values are left out.
std::vector<std::pair<std::string, std::string>> spotFields(std::string_view activator, std::string_view kHz,
                                                            std::string_view mode, std::string_view reference);
/// "14074000" (Hz) -> "14.074" (ADIF FREQ is in MHz); a decimal part is rounded ("14074000.000000"). Empty when not a
/// number.
std::string hzToMHz(std::string_view hz);
/// "14059.1" (kHz) -> "14.0591" (MHz), to the hertz; empty when not a number.
std::string khzToMHz(std::string_view kHz);

// MARK: - Worked before

/// A QSO of a log, as worked before reads it.
struct Contact {
    std::string call;      ///< as logged, upper case
    std::string baseCall;  ///< lookupCall(call): "VE3/K1ABC/P" -> "K1ABC"
    /// QSO_DATE and TIME_ON as logged, the band and mode (effectiveBand, effectiveMode), and the parks (myParks,
    /// theirParks), each a comma list.
    std::string date, time, band, mode, myPark, theirPark;
    std::vector<std::string> theirRefs;  ///< the other station's references: POTA, WWFF, SOTA, IOTA, and SIG_INFO for other programs
    int record = 0;        ///< its record number
};
/// The log's QSOs with a CALL, in order.
std::vector<Contact> contacts(std::string_view text, const DocModel &m);

/// A contact found in another log.
struct WorkedHit {
    std::string log;  ///< file name
    Contact contact;  ///< the QSO
};
/// One line on the contacts found: "K1ABC: 4 QSOs in 2 other logs; last 2026-09-30 14:05 on 20m SSB (US-7929.adi).
/// Bands: 20m, 40m. Modes: SSB."; "" when there are none.
std::string workedSummary(std::string_view call, const std::vector<WorkedHit> &hits);

}  // namespace adif
