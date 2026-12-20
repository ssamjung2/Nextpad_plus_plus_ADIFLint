// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The ADI checker: lint() checks an ADI file's text against the ADIF specification (the version in use, adif_spec.h) and
// works out the length repairs. Plain C++17 with no editor or platform dependencies: the plugin, the adiflint command-line
// tool and the tests all call lint() on a byte buffer and get back diagnostics as byte ranges, with the length fixes.
//
// See: docs/RULES.md, the rules each diagnostic's code names (adif_rules.h).
#pragma once

#include <cstddef>
#include <cstdint>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace adif {

/// How serious a diagnostic is; severityName() gives each its word.
enum class Severity : unsigned char { Info, Warning, Error };

/// What a data length L counts. ADIF allows only ASCII in ADI files, where bytes and characters are the same; programs that
/// write UTF-8 anyway disagree, so the unit is the user's choice.
enum class LengthUnit : unsigned char { Bytes, Characters };

/// No position: a byte offset or a version index that isn't set.
constexpr size_t kNoPos = SIZE_MAX;

/// What lint() checks, and how.
struct LintOptions {
    LengthUnit lengthUnit = LengthUnit::Bytes;  ///< What a data length counts.
    bool utf8 = true;               ///< The text is UTF-8 (Characters mode counts code points).
    size_t maxDiagnostics = 10000;  ///< Stop storing diagnostics (but keep counting them) beyond this.
    bool buildModel = false;        ///< Fill LintResult::model.
    std::string today;              ///< UTC YYYYMMDD: QSO dates after it are flagged; empty: not checked.
    /// The ADIF version the rules follow, an index into specVersions() (adif_spec.h): kNoPos for the version in use
    /// (useSpecVersion).
    size_t specVersion = kNoPos;
    /// Follow the version the file declares in ADIF_VER instead, when this build knows it (else specVersion's, with a note
    /// saying so).
    bool fileVersion = false;
};

/// A suggested repair's kind, applied by quickFixEdits() (adif_tools.h).
enum class FixKind : unsigned char {
    SetValue,     ///< Set `field` in the diagnostic's record to `value`, adding the field when missing.
    RemoveField,  ///< Remove the `field` specifier the diagnostic is on.
    InsertText,   ///< Insert `value` at byte offset `at`.
    DeleteText,   ///< Delete the diagnostic's own range.
};

/// One step of a suggested repair.
struct FieldFix {
    FixKind kind = FixKind::SetValue;
    std::string field;   ///< Upper case.
    std::string value;   ///< The value to set, or the text to insert.
    size_t at = kNoPos;  ///< InsertText only.
};

/// One finding. Every diagnostic has a code; adif_rules.h lists them, with where in the specification each rule comes from
/// (docs/RULES.md).
struct Diagnostic {
    size_t start = 0;  ///< Byte offset, inclusive.
    size_t end = 0;    ///< Byte offset, exclusive; always > start.
    Severity severity = Severity::Error;
    bool structural = false;  ///< The file's structure is unclear here (wrong length, malformed tag...).
    std::string message;      ///< Translated.
    std::string code;              ///< The rule it breaks: a code in the catalogue, adif_rules.h.
    std::string field;             ///< The field it is about (upper case), when known.
    std::vector<FieldFix> fixes;   ///< The repair, applied together; empty when there is none.
    std::string fixLabel;          ///< What the repair does, e.g. "MODE SSB, SUBMODE USB".
    bool dropsData = false;        ///< The repair removes a value: offered, never applied unasked.
};

/// One data specifier, <NAME:LENGTH[:T]>DATA, as byte offsets.
struct ModelField {
    size_t tagB = 0;          ///< The '<'; the name starts at tagB + 1.
    size_t nameE = 0;         ///< The end of the name (the ':').
    size_t lenB = 0, lenE = 0;  ///< The length's digits.
    size_t typePos = kNoPos;  ///< The type indicator letter, if any.
    size_t gt = 0;            ///< The '>'; the data starts at gt + 1.
    size_t valueE = 0;        ///< The end of the data (the intended data when lengthOk is false).
    bool lengthOk = true;     ///< The length matches the data.
};

/// The header or one record: consecutive fields, with the <EOH> or <EOR> that ends them.
struct ModelGroup {
    bool header = false;
    size_t firstField = 0, fieldCount = 0;  ///< Into DocModel::fields.
    size_t markerB = kNoPos, markerE = kNoPos;  ///< The <EOH>/<EOR> tag; kNoPos when missing.
};

/// A user-defined field, from a USERDEFn header field.
struct UserFieldInfo {
    std::string name;                 ///< As written in the USERDEFn header field.
    char indicator = 0;               ///< The data type indicator, upper case, or 0.
    std::vector<std::string> values;  ///< The enumeration, if one was given.
};

/// The document's structure, for colouring, reformatting, the Record Panel and autocomplete. Offsets are bytes into the
/// linted text.
struct DocModel {
    bool hasBom = false;
    size_t firstTag = kNoPos;                 ///< The first well-formed tag.
    size_t headerTextB = 0, headerTextE = 0;  ///< The text before the first tag (trimmed).
    std::vector<ModelField> fields;           ///< Every data specifier, in document order.
    std::vector<ModelGroup> groups;           ///< In document order.
    std::vector<std::pair<size_t, size_t>> otherText;  ///< Other non-blank text outside specifiers (trimmed).
    std::vector<UserFieldInfo> userFields;             ///< The header's USERDEFn fields, in order.
    std::vector<std::pair<std::string, char>> appFields;  ///< APP_ names (upper case) and the first indicator each had.
};

/// A length repair: replace the length digits at [start, end) with `digits`.
struct LengthFix {
    size_t start = 0;
    size_t end = 0;
    std::string digits;
};

/// What lint() found.
struct LintResult {
    std::vector<Diagnostic> diagnostics;  ///< Sorted by start.
    std::vector<LengthFix> fixes;         ///< Sorted by start, non-overlapping.
    size_t errors = 0, warnings = 0, infos = 0;  ///< Totals, including any not stored.
    size_t structuralErrors = 0;                 ///< Errors with Diagnostic::structural set.
    size_t records = 0;
    DocModel model;                              ///< When LintOptions::buildModel.
    bool hasHeader = false;
    bool truncated = false;  ///< More diagnostics than maxDiagnostics.
    std::string checkedVersion;   ///< The ADIF version the rules followed: "3.1.8".
    std::string declaredVersion;  ///< The file's ADIF_VER as written, trimmed; empty when it has none.
    /// ADX documents only (lintAdx, adif_adx.h): the ADIF version whose published schemas checked it ("3.1.8"; empty when
    /// the XML could not be read).
    std::string schemaVersion;
    /// ADX documents only: how many of the totals above are the schema check's (codes xml, adx, schema and schema-export)
    /// rather than ADIF Lint's own.
    size_t schemaErrors = 0, schemaWarnings = 0, schemaInfos = 0;
};

/// Checks an ADI file's text: the diagnostics, the length fixes and, when asked, the document's structure.
LintResult lint(std::string_view text, const LintOptions &options = {});

/// The text with the length fixes applied (as lint() returned them for the same text).
std::string applyFixes(std::string_view text, const std::vector<LengthFix> &fixes);

/// The length of `data` in `unit`: bytes, or code points when counting characters in UTF-8 text.
size_t measureLength(std::string_view data, LengthUnit unit, bool utf8);

/// Parses an ADIF Number (§III.A): an optional '-', digits, at most one '.'. Not locale-sensitive.
bool parseAdifNumber(std::string_view v, double *out);
/// A 2, 4, 6 or 8 character Maidenhead locator (§III.A GridSquare), either case.
bool isAdifGridSquare(std::string_view v);
/// A WWFF reference (§III.A WWFFRef: xxFF-nnnn).
bool isAdifWwffRef(std::string_view v);
/// A SOTA reference (§III.A SOTARef: association/region-number).
bool isAdifSotaRef(std::string_view v);
/// A severity's word, as the command-line tool prints it: "error", "warning" or "note".
const char *severityName(Severity s);

}  // namespace adif
