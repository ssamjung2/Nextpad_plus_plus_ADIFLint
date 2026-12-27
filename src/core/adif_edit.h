// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Editing a log through the model lint() makes of it (DocModel): reformatting, lookups by position, field edits with
// correct data lengths, the field names and values offered by autocomplete and the Record Panel, and New QSO's rows and
// records. Plain C++17, with nothing of the editor's.
#pragma once

#include "adif_lint.h"

#include <functional>
#include <string>
#include <string_view>
#include <vector>

namespace adif {

/// One change to a text: replace [start, end) of the original with `text`.
struct TextEdit {
    size_t start = 0, end = 0;  ///< The bytes replaced, [start, end) of the original text.
    std::string text;           ///< What goes in their place.
};

/// How a log lays out its records: each record on a line, or each field on a line.
enum class Layout { RecordPerLine, FieldPerLine };

// MARK: - Reformat

/// Whether the log can be reformatted: no structural errors and no pending length fixes (otherwise its data boundaries are
/// guesses).
bool canReformat(const LintResult &r);
/// The document rebuilt with one record (or one field) per line. Every data specifier, marker and comment is copied
/// byte for byte; only the whitespace between them changes. The model must come from lint() on `text`, and canReformat()
/// must have said yes.
std::string reformat(std::string_view text, const DocModel &model, Layout layout, std::string_view eol);

// MARK: - Lookups

// Positions are byte offsets into the linted text.

/// Where a group begins: its first field's tag, else its marker; 0 when it has neither.
size_t groupStart(const DocModel &m, const ModelGroup &g);
/// Where a group ends: after its marker, else after its last field's data; 0 when it has neither.
size_t groupEnd(const DocModel &m, const ModelGroup &g);
/// The group containing pos, else the last one before it; -1 if none.
int groupAt(const DocModel &m, size_t pos);
/// The field whose tag or data contains pos (its end included), as an index into m.fields; -1 if none.
int fieldAt(const DocModel &m, size_t pos);
/// A group's record number, counting from 1 among the groups that aren't the header; 0 for the header or no such group.
int recordNumber(const DocModel &m, int group);
/// How many records (groups that aren't the header) the log has.
size_t recordCount(const DocModel &m);

/// A field's name as written (its spelling kept).
std::string_view fieldName(std::string_view text, const ModelField &f);
/// A field's data.
std::string_view fieldValue(std::string_view text, const ModelField &f);
/// The data of the group's first field with that name (case-insensitive); empty if none.
std::string_view groupValue(std::string_view text, const DocModel &m, const ModelGroup &g, std::string_view name);

// MARK: - Edits

/// "<NAME:LENGTH[:T]>VALUE", with LENGTH measured in `unit`; the type indicator only when `indicator` isn't 0.
std::string makeSpecifier(std::string_view name, std::string_view value, LengthUnit unit, bool utf8, char indicator = 0);

/// Replaces a field's data, keeping its name's spelling and its type indicator.
TextEdit setFieldValue(std::string_view text, const ModelField &f, std::string_view value, LengthUnit unit, bool utf8);
/// Adds a field at the end of a group, before its marker, with the separator before the marker (a space or a line break);
/// after the last field when the record has no marker.
TextEdit insertField(std::string_view text, const DocModel &m, const ModelGroup &g, std::string_view name,
                     std::string_view value, LengthUnit unit, bool utf8);
/// Removes the group's index-th field, and the whitespace between it and what follows.
TextEdit removeField(std::string_view text, const DocModel &m, const ModelGroup &g, size_t index);

// MARK: - Choices

/// Field names for autocomplete, upper case, sorted: in the header, the header fields, the next USERDEFn and EOH;
/// elsewhere, the QSO fields of the ADIF version in use that ADI can carry (none import-only), the file's USERDEF and APP_
/// fields, and EOR.
std::vector<std::string> fieldNameChoices(const DocModel &m, bool header);
/// The values offered for a field: its enumeration (SUBMODE's filtered by the record's MODE, STATE's and CNTY's by its
/// DXCC, which they need), Y and N for a Boolean, a USERDEF field's list. Values import-only or not in the ADIF version in
/// use are left out; sorted, bands in the specification's order. Empty when there is no list, and for lists of bare
/// codes a menu wouldn't help with (DXCC entity codes, credits, sponsored awards, CNTY_ALT).
std::vector<std::string> valueChoices(std::string_view text, const DocModel &m, const ModelGroup *g,
                                      std::string_view fieldName);
/// valueChoices with the record's other values given by `lookup` (field name to value, empty if absent), for a record
/// not in the document yet.
std::vector<std::string> valueChoicesWith(const DocModel &m, std::string_view fieldName,
                                          const std::function<std::string(std::string_view)> &lookup);
/// A field in one line: "CALL (String): The contacted station's callsign"; user- and application-defined fields say so.
std::string describeField(const DocModel &m, std::string_view name);

/// What the interface shows about a field.
struct FieldInfo {
    std::string name;     ///< Upper case.
    std::string type;     ///< "String", "Enumeration", … or "" when unknown.
    std::string brief;    ///< The first paragraph of the specification's description.
    std::string details;  ///< The specification's full text; may equal brief.
    bool hasValues = false;  ///< valueChoices has a list for it.
};
/// What the interface shows about a field, from the specification or the log's own USERDEF and APP_ fields.
FieldInfo fieldInfo(const DocModel &m, std::string_view name);

// MARK: - New QSO

/// A row of New QSO's form.
struct QsoField {
    std::string name;    ///< Upper case.
    std::string value;   ///< The value filled in; may be empty.
    bool carry = false;  ///< Keeps its value from one contact to the next.
};

/// Fields that usually stay the same between contacts: the station's own (MY_*, STATION_CALLSIGN, OPERATOR,
/// OWNER_CALLSIGN, TX_PWR, PROP_MODE, SAT_NAME, SAT_MODE, CONTEST_ID) and BAND, BAND_RX, FREQ, FREQ_RX, MODE, SUBMODE.
bool isCarriedField(std::string_view name);
/// The fields to ask for in a new QSO: the last record's fields in its order, then those of CALL, QSO_DATE, TIME_ON, BAND,
/// FREQ, MODE, SUBMODE, RST_SENT and RST_RCVD it lacks. Carried fields take the last record's values; QSO_DATE and
/// TIME_ON the UTC date (YYYYMMDD) and time (HHMMSS, shortened to HHMM when the log uses HHMM) given; RST_SENT and
/// RST_RCVD the mode's default report.
std::vector<QsoField> newQsoTemplate(std::string_view text, const DocModel &m, std::string_view utcDate,
                                     std::string_view utcTime);
/// CALL, QSO_DATE, TIME_ON and MODE: every new QSO has them (and BAND or FREQ).
bool isRequiredQsoField(std::string_view name);
/// The carried fields that describe the station rather than the contact: MY_*, STATION_CALLSIGN, OPERATOR,
/// OWNER_CALLSIGN, TX_PWR, PROP_MODE, SAT_NAME, SAT_MODE, CONTEST_ID.
bool isStationField(std::string_view name);
/// newQsoTemplate's rows for a chosen list of fields, in that order. The required fields the list lacks come first (and
/// BAND when neither BAND nor FREQ is listed).
std::vector<QsoField> newQsoTemplateFor(std::string_view text, const DocModel &m, std::string_view utcDate,
                                        std::string_view utcTime, const std::vector<std::string> &fields);
/// The station fields with a value in the log's last record that aren't among `shown`: written with each new QSO while
/// the user keeps them hidden.
std::vector<std::pair<std::string, std::string>> hiddenStationFields(std::string_view text, const DocModel &m,
                                                                     const std::vector<std::string> &shown);
/// The same for a QSO on `band`: a satellite's PROP_MODE, SAT_NAME and SAT_MODE only when the last record is on that band too. Unseen,
/// they would make a satellite QSO of the next one on HF.
std::vector<std::pair<std::string, std::string>> hiddenStationFieldsOn(std::string_view band, std::string_view text, const DocModel &m,
                                                                       const std::vector<std::string> &shown);
/// The usual report for a mode: "59" for phone (SSB, AM, FM, DIGITALVOICE), "599" for CW and RTTY, else empty.
std::string defaultReport(std::string_view mode);
/// The ADIF band containing a frequency in MHz (its edges included), or empty.
std::string bandForFrequency(std::string_view mhz);
/// How the log lays out its records, from the last record with two or more fields; RecordPerLine when there is none.
Layout recordLayout(std::string_view text, const DocModel &m);
/// A record made by buildRecord, and where each field went in it.
struct BuiltRecord {
    std::string text;  ///< The record, ending with <EOR> and a line end.
    std::vector<std::pair<size_t, size_t>> ranges;  ///< For each field given, [start, end) in text; kNoPos if left out.
};
/// A record from name and value pairs (empty values left out), with correct lengths.
BuiltRecord buildRecord(const std::vector<std::pair<std::string, std::string>> &fields, Layout layout, std::string_view eol,
                        LengthUnit unit, bool utf8);
/// Appends a record at the end of the document, adding line breaks so it starts on its own line (after a blank line in
/// the one-field-per-line layout). `recordStart`, when given, receives where the record begins in the edited document.
TextEdit appendRecord(std::string_view text, const DocModel &m, std::string_view record, std::string_view eol,
                      size_t *recordStart);
/// The header of a new log: a line of text, ADIF_VER, PROGRAMID, PROGRAMVERSION, CREATED_TIMESTAMP and <EOH>.
std::string newLogHeader(std::string_view programVersion, std::string_view utcTimestamp, std::string_view eol);

}  // namespace adif
