// A newer ADIF version than ADIF Lint's tables were built from, read at run time from what adif.org.uk publishes with
// each release, and turned into rules: its new fields, enumerations, enumeration values and bands join the tables as one
// more version, the newest, so the checks, autocomplete and the version menu know them without a new build.
//
// What adif.org.uk publishes (read 2026-11-08: https://adif.org.uk/ and https://adif.org.uk/318/ADIF_318_Resources.htm):
//   - adiflatestrelease.txt: "the version number of the most recent release as a 3-digit number, e.g. 318 represents
//     ADIF Version 3.1.8" (the home page's Applications section; it reads "318", no line end).
//   - NNN/resources: that release's archive (a redirect to ADIF_NNN_resources_<date>.zip), holding
//     NNN/exports/json/all.json (from 3.1.6) and the test QSO files NNN/tests/ADIF_NNN_test_QSOs_<date>.adi and .adx.
//   - all.json: {"Adif": {"Version", "Status" (Draft, Proposed or Released: "Only files that include an ADIF Status of
//     "Released" should be used for production purposes"), "Date", "Created", "DataTypes", "Enumerations", "Fields"}},
//     each table a "Header" (column titles) and "Records" (each record an object, column title to value; a column
//     left out is blank). Columns are found by title: "column titles, order and number may change between versions".
//
// What a table can't say waits for a new build, and is reported instead: a data type ADIF Lint doesn't know, a field
// whose type changed, a value or field a newer version removed. ADX files keep the newest built-in schemas.
#pragma once

#include <string>
#include <string_view>
#include <vector>

namespace adif::specupdate {

// "318" -> "3.1.8"; "" when the text isn't a 3-digit release number.
std::string releaseVersion(std::string_view latestReleaseText);
// "3.1.9" > "3.1.8": >0, 0 or <0; a name that isn't X.Y.Z is older than any that is.
int compareVersions(std::string_view a, std::string_view b);
std::string newestBuiltin();  // the newest version the tables were built from ("3.1.8")

struct ExportField {
    std::string name, type, enumeration, description, min, max;
    bool importOnly = false, header = false;
};
struct ExportValue {
    std::string value, scope, meaning;
    bool importOnly = false;
};
struct ExportEnum {
    std::string name;
    std::vector<ExportValue> values;
};
struct ExportBand {
    std::string name;
    double lowerMHz = 0, upperMHz = 0;
};
struct Export {
    std::string version, status, date, created;
    std::vector<std::string> dataTypes;
    std::vector<ExportField> fields;
    std::vector<ExportEnum> enumerations;
    std::vector<ExportBand> bands;  // the Band enumeration's, with their edges
};
// all.json's text; false (with *why) when it isn't one.
bool parseExport(std::string_view json, Export *out, std::string *why);

// What it adds to the newest version built in, and what a table can't carry (needs a newer ADIF Lint).
struct Delta {
    std::vector<std::string> fields;        // "NEW_FIELD"
    std::vector<std::string> enumerations;  // "New_Enum"
    std::vector<std::string> values;        // "Mode: NEWMODE", "Submode: X (MFSK)"
    std::vector<std::string> bands;         // "4m"
    std::vector<std::string> unsupported;   // "data type Foo", "CQZ's data type is now Foo"
    bool empty() const { return fields.empty() && enumerations.empty() && values.empty() && bands.empty(); }
};
Delta compare(const Export &e);

// Make it a version of the tables, after the newest built in: every item that version has stays, and the export's new
// fields, enumerations, values and bands are added (an import-only mark it gives is taken too). Only a Released export
// newer than the newest built in, and only once a run (a later one is refused). Lookups made on other threads meanwhile
// stay valid: the tables they were given are never freed.
bool install(const Export &e, std::string *why);
const Export *installed();  // nullptr: none

}  // namespace adif::specupdate
