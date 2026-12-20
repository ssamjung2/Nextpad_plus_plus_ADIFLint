// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// A newer ADIF version than ADIF Lint's tables were built from, read at run time from what adif.org.uk publishes with
// each release, and turned into rules: its new fields, enumerations, enumeration values and bands join the tables as one
// more version, the newest, so the checks, autocomplete and the version menu know them without a new build. What a table
// can't say waits for a new build: a data type ADIF Lint doesn't know and a field whose type changed are reported (Delta's
// unsupported), and an enumeration value the newer version removed stays. ADX files keep the newest built-in schemas.
//
// Threading: install may run while other threads look things up: the tables are swapped in at once and never freed.
// See:       CONTRIBUTING.md, "Updating the ADIF specification".
#pragma once

#include <string>
#include <string_view>
#include <vector>

namespace adif::specupdate {

/// The release adif.org.uk names in adiflatestrelease.txt, "the version number of the most recent release as a 3-digit number,
/// e.g. 318 represents ADIF Version 3.1.8" (the home page's Applications section, read 2026-11-08; it reads "318", no line
/// end): "318" -> "3.1.8"; "" when the text isn't a 3-digit release number.
std::string releaseVersion(std::string_view latestReleaseText);
/// "3.1.9" > "3.1.8": >0, 0 or <0; a name that isn't X.Y.Z is older than any that is.
int compareVersions(std::string_view a, std::string_view b);
/// The newest version the tables were built from ("3.1.8").
std::string newestBuiltin();

/// A field as an export lists it.
struct ExportField {
    std::string name, type, enumeration, description, min, max;  ///< its columns' text (type: the first type listed)
    bool importOnly = false, header = false;                     ///< import-only; a Header Field
};
/// An enumeration value as an export lists it.
struct ExportValue {
    std::string value, scope, meaning;  ///< the value, the column scoping it ("" none), its Meaning
    bool importOnly = false;            ///< import-only or deleted
};
/// An enumeration as an export lists it.
struct ExportEnum {
    std::string name;                 ///< "Mode"
    std::vector<ExportValue> values;  ///< in the export's order
};
/// A band as an export lists it.
struct ExportBand {
    std::string name;                     ///< "20m"
    double lowerMHz = 0, upperMHz = 0;    ///< its edges
};
/// A release's all.json, as parseExport reads it.
struct Export {
    std::string version, status, date, created;  ///< "Version", "Status" (Draft, Proposed or Released), "Date", "Created"
    std::vector<std::string> dataTypes;          ///< the data types' names
    std::vector<ExportField> fields;             ///< every field but the USERDEFn pattern
    std::vector<ExportEnum> enumerations;        ///< every enumeration
    std::vector<ExportBand> bands;  ///< the Band enumeration's, with their edges
};
/// all.json's text; false (with *why) when it isn't one. adif.org.uk publishes, for each release (read 2026-11-08:
/// https://adif.org.uk/ and https://adif.org.uk/318/ADIF_318_Resources.htm), NNN/resources: an archive (a redirect to
/// ADIF_NNN_resources_<date>.zip) holding NNN/exports/json/all.json (from 3.1.6) and the test QSO files
/// NNN/tests/ADIF_NNN_test_QSOs_<date>.adi and .adx. all.json is {"Adif": {"Version", "Status" ("Only files that include an
/// ADIF Status of "Released" should be used for production purposes"), "Date", "Created", "DataTypes", "Enumerations",
/// "Fields"}}, each table a "Header" (column titles) and "Records" (each record an object, column title to value; a column left
/// out is blank). Columns are found by title: "column titles, order and number may change between versions".
bool parseExport(std::string_view json, Export *out, std::string *why);

/// What an export adds to the newest version built in, and what a table can't carry (needs a newer ADIF Lint).
struct Delta {
    std::vector<std::string> fields;        ///< "NEW_FIELD"
    std::vector<std::string> enumerations;  ///< "New_Enum"
    std::vector<std::string> values;        ///< "Mode: NEWMODE", "Submode: X (MFSK)"
    std::vector<std::string> bands;         ///< "4m"
    std::vector<std::string> unsupported;   ///< "data type Foo", "CQZ's data type is now Foo"
    /// Whether it adds nothing (what it can't carry aside).
    bool empty() const { return fields.empty() && enumerations.empty() && values.empty() && bands.empty(); }
};
/// What `e` adds to the newest version built in.
Delta compare(const Export &e);

/// Make it a version of the tables, after the newest built in: of what that version has, each field and data type the export
/// lists, each value of an enumeration the export has, and every band (with the export's edges) stay, and the export's new fields,
/// enumerations, values and bands are added (an import-only mark it gives is taken too). Only a Released export newer than the
/// newest built in, with room in the version masks, and only once a run (a later one is refused).
/// Lookups made on other threads meanwhile stay valid: the tables they were given are never freed.
bool install(const Export &e, std::string *why);
/// The export installed; nullptr: none.
const Export *installed();

}  // namespace adif::specupdate
