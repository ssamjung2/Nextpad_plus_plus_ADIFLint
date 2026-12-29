// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The core's tests (ctest's adif_tests): the validator and its repairs, the document model and the log tools, imports,
// uploads and the services' replies, the Map's data and projections, spots, Operating Aids, the console's layouts and the
// settings registry, a test function each, which main() runs in turn.
//
// Expected results come from the ADIF specification's text (its section in each case) and from each service's documents
// (named, with the date read), not from the implementation; the official ADIF test-QSO file must lint clean.
// Run:  adif_tests [official.adi [cty.csv [map-detail.bin]]]: the country, place and detail tests need their files.
//       adif_tests --settings-table prints the registry as docs/SETTINGS_KEYS.md's table.
// See:  CONTRIBUTING.md, "Test".
#include "adif_edit.h"
#include "adif_enrich.h"
#include "adif_lint.h"
#include "adif_spec.h"
#include "adif_profiles.h"
#include "adif_integrations.h"
#include "adif_services.h"
#include "adif_applications.h"
#include "adif_db.h"
#include "adif_sync.h"
#include "adif_spec_update.h"

#include <sqlite3.h>
#include "adif_capture.h"
#include "adif_apps.h"
#include "adif_compare.h"
#include "adif_qsl.h"
#include "adif_contest.h"
#include "adif_labels.h"
#include "adif_world.h"
#include "adif_projection.h"
#include "adif_viewport.h"
#include "adif_palette.h"
#include "adif_detail.h"
#include "adif_parks.h"
#include "adif_place.h"
#include "adif_needs.h"
#include "adif_qsoform.h"
#include "adif_worked.h"
#include "adif_regions.h"
#include "adif_reference.h"
#include "adif_sun.h"
#include "adif_pmtiles.h"
#include "adif_mvt.h"
#include "adif_i18n.h"
#include "adif_spots.h"
#include "adif_tools.h"
#include "adif_upload.h"
#include "adif_geo.h"
#include "adif_logcounts.h"
#include "adif_logfilter.h"
#include "adif_country.h"
#include "adif_programs.h"
#include "adif_formats.h"
#include "adif_import.h"
#include "adif_json.h"
#include "adif_outlines.h"
#include "adif_flags.h"
#include "adif_beacons.h"
#include "adif_solar.h"
#include "adif_facts.h"
#include "adif_stats.h"
#include "adif_aids.h"
#include "adif_scripts.h"
#include "adif_layout.h"
#include "adif_chase.h"
#include "adif_hunt.h"
#include "adif_settings.h"
#include "adif_satcoach.h"
#include "adif_satellites.h"

#include <algorithm>
#include <chrono>
#include <cmath>
#include <map>
#include <set>

#include <cstdio>
#include <cstring>
#include <fstream>
#include <unistd.h>
#include <random>
#include <sstream>
#include <string>
#include <tuple>
#include <vector>

using namespace adif;

static int gFailures = 0, gChecks = 0;

#define CHECK(cond, ...)                                    \
    do {                                                    \
        ++gChecks;                                          \
        if (!(cond)) {                                      \
            ++gFailures;                                    \
            std::printf("FAIL %s:%d: ", __FILE__, __LINE__); \
            std::printf(__VA_ARGS__);                       \
            std::printf("\n");                              \
        }                                                   \
    } while (0)

// MARK: - The validator

static const char kHeader[] = "test\n<ADIF_VER:5>3.1.7\n<EOH>\n";

static std::string dump(const LintResult &r) {
    std::string s;
    for (const Diagnostic &d : r.diagnostics)
        s += std::string("    ") + severityName(d.severity) + " [" + std::to_string(d.start) + "," +
             std::to_string(d.end) + "): " + d.message + "\n";
    return s;
}

static size_t count(const LintResult &r, Severity sev, const char *needle) {
    size_t n = 0;
    for (const Diagnostic &d : r.diagnostics)
        if (d.severity == sev && d.message.find(needle) != std::string::npos) ++n;
    return n;
}

// A complete record with the guideline-minimum fields, plus `extra`.
static std::string record(const std::string &extra) {
    return "<QSO_DATE:8>20240115 <TIME_ON:4>1830 <CALL:4>WF1B <BAND:3>20m <MODE:2>CW " + extra + "<EOR>\n";
}

static LintResult lintRecord(const std::string &extra, LintOptions opt = {}) {
    return lint(std::string(kHeader) + record(extra), opt);
}

// `r` has exactly `n` diagnostics of `sev` whose message contains `needle`.
static void expect(const char *name, const LintResult &r, Severity sev, const char *needle, size_t n = 1) {
    size_t got = count(r, sev, needle);
    CHECK(got == n, "%s: expected %zu %s containing \"%s\", got %zu\n%s", name, n, severityName(sev), needle, got,
          dump(r).c_str());
}

static void expectClean(const char *name, const LintResult &r) {
    CHECK(r.errors == 0 && r.warnings == 0, "%s: expected no errors or warnings\n%s", name, dump(r).c_str());
}

static std::string fixed(const std::string &text, LintOptions opt = {}) {
    LintResult r = lint(text, opt);
    return applyFixes(text, r.fixes);
}

static void testStructure() {
    expectClean("minimal record", lintRecord(""));

    // §IV.A.1 / §IV.A.6: wrong lengths.
    {
        std::string t = std::string(kHeader) + "<CALL:4>VE3AAA <BAND:3>20m<EOR>\n";
        LintResult r = lint(t);
        expect("short length", r, Severity::Error, "Length 4 does not match the data 'VE3AAA' (6 bytes)");
        expect("short length reads", r, Severity::Error, "Importers read only 'VE3A'");
        CHECK(fixed(t) == std::string(kHeader) + "<CALL:6>VE3AAA <BAND:3>20m<EOR>\n", "short fix: %s", fixed(t).c_str());
    }
    {
        std::string t = std::string(kHeader) + "<CALL:9>VE3AAA\n<BAND:3>20m<EOR>\n";
        LintResult r = lint(t);
        expect("long length", r, Severity::Error, "swallowing what follows");
        CHECK(fixed(t) == std::string(kHeader) + "<CALL:6>VE3AAA\n<BAND:3>20m<EOR>\n", "long fix: %s", fixed(t).c_str());
    }
    {
        std::string t = std::string(kHeader) + "<CALL:99>VE3AAA";
        expect("past EOF", lint(t), Severity::Error, "runs past the end of the file");
        expect("past EOF no EOR", lint(t), Severity::Error, "not ended by <EOR>");
    }
    {
        std::string t = std::string(kHeader) + "<CALL:99999999999999999999>WF1B<EOR>\n";
        expect("length overflow", lint(t), Severity::Error, "does not match");
    }
    {   // Resources §III.B
        std::string t = std::string(kHeader) + "<CALL:04>WF1B<EOR>\n";
        expect("leading zeros", lint(t), Severity::Warning, "Leading zeros");
        CHECK(fixed(t) == std::string(kHeader) + "<CALL:4>WF1B<EOR>\n", "leading zero fix: %s", fixed(t).c_str());
    }
    {   // The length includes the line break that separates fields.
        std::string t = std::string(kHeader) + "<CALL:5>WF1B\n<BAND:3>20m<EOR>\n";
        expect("trailing break", lint(t), Severity::Error, "ends with a line break");
        CHECK(fixed(t) == std::string(kHeader) + "<CALL:4>WF1B\n<BAND:3>20m<EOR>\n", "trailing break fix: %s", fixed(t).c_str());
    }
    {   // Data may legitimately contain '<...>' when the length is right (§IV.A.1).
        std::string t = std::string(kHeader) + "<COMMENT:10>x<CALL:1>y <EOR>\n";
        LintResult r = lint(t);
        expect("tag-like data", r, Severity::Warning, "looks like a data specifier");
        CHECK(r.fixes.empty(), "tag-like data must not be 'fixed'");
        CHECK(count(r, Severity::Error, "does not match") == 0, "tag-like data is not a length error\n%s", dump(r).c_str());
    }
    {   // Zero length followed by text.
        std::string t = std::string(kHeader) + "<COMMENT:0>hello\n<EOR>\n";
        CHECK(fixed(t) == std::string(kHeader) + "<COMMENT:5>hello\n<EOR>\n", "zero-length fix: %s", fixed(t).c_str());
    }

    // Malformed specifiers.
    expect("no length", lint(std::string(kHeader) + "<CALL>WF1B<EOR>\n"), Severity::Error, "has no data length");
    expect("plus length", lint(std::string(kHeader) + "<CALL:+4>WF1B<EOR>\n"), Severity::Error, "unsigned whole number");
    expect("two-letter type", lint(std::string(kHeader) + "<CALL:4:SS>WF1B<EOR>\n"), Severity::Error, "single letter");
    expect("unclosed", lint(std::string(kHeader) + "<CALL:4 WF1B\n<EOR>\n"), Severity::Error, "not closed");
    expect("stray tag-like text", lint(std::string(kHeader) + record("") + "<grin>\n"), Severity::Warning, "not a valid data specifier");
    expect("missing '<'", lint(std::string(kHeader) + record("") + "CALL:4>WF1B\n"), Severity::Warning, "without its '<'");

    // Records.
    expect("empty record", lint(std::string(kHeader) + record("") + "<EOR>\n"), Severity::Warning, "Empty record");
    expect("duplicate field", lintRecord("<CALL:4>K1ABC "), Severity::Error, "appears more than once in this record");
    expect("minimum fields", lint(std::string(kHeader) + "<CALL:4>WF1B<EOR>\n"), Severity::Info, "QSO_DATE, TIME_ON, BAND or FREQ, MODE");
    expectClean("comments between records are allowed",
                lint(std::string(kHeader) + record("") + "==== a comment ====\n" + record("")));
}

static void testHeader() {
    expect("starts with '<'", lint("<ADIF_VER:5>3.1.7<EOH>" + record("")), Severity::Warning, "starts with '<'");
    expect("text but no EOH", lint("hello\n" + record("")), Severity::Warning, "no <EOH> ends it");
    expect("duplicate header field", lint("x <ADIF_VER:5>3.1.7 <ADIF_VER:5>3.1.6 <EOH>" + record("")), Severity::Error,
           "more than once in this header");
    expect("QSO field in header", lint("x <CALL:4>WF1B <EOH>" + record("")), Severity::Warning, "not a header field");
    expect("bad ADIF_VER", lint("x <ADIF_VER:3>3.1 <EOH>" + record("")), Severity::Warning, "ADIF_VER should be X.Y.Z");
    expect("bad timestamp", lint("x <CREATED_TIMESTAMP:13>20240115 1830 <EOH>" + record("")), Severity::Error,
           "CREATED_TIMESTAMP must be");
    expectClean("good timestamp", lint("x <CREATED_TIMESTAMP:15>20240115 183000 <EOH>" + record("")));
    expect("second EOH", lint(std::string(kHeader) + "<EOH>" + record("")), Severity::Error, "Second <EOH>");
    expect("EOH after records", lint(record("") + "<EOH>"), Severity::Error, "after records");
    expect("header field in record", lintRecord("<PROGRAMID:3>abc "), Severity::Warning, "is a header field");
    expect("header without EOH", lint("x <ADIF_VER:5>3.1.7"), Severity::Error, "header is not ended by <EOH>");
    {
        std::string bom = "\xEF\xBB\xBF" + std::string(kHeader) + record("");
        expect("BOM", lint(bom), Severity::Warning, "byte-order mark");
    }
}

static void testTypes() {
    // Date §III.A
    expectClean("leap day", lintRecord("<QSO_DATE_OFF:8>20240229 "));
    expect("not leap", lintRecord("<QSO_DATE_OFF:8>21000229 "), Severity::Error, "day is not in that month");
    expect("Feb 30", lintRecord("<QSO_DATE_OFF:8>20230230 "), Severity::Error, "day is not in that month");
    expect("year 1929", lintRecord("<QSO_DATE_OFF:8>19291231 "), Severity::Error, "1930 or later");
    // Time
    expect("hour 24", lintRecord("<TIME_OFF:4>2400 "), Severity::Error, "hour must be 00-23");
    expect("time length", lintRecord("<TIME_OFF:3>123 "), Severity::Error, "HHMM or HHMMSS");
    expectClean("HHMMSS", lintRecord("<TIME_OFF:6>235959 "));
    // Number, Resources §III.A
    expect("plus sign", lintRecord("<FREQ:7>+14.074 "), Severity::Error, "not a valid Number");
    expect("comma", lintRecord("<FREQ:6>14,074 "), Severity::Error, "not a valid Number");
    expectClean("leading point", lintRecord("<TX_PWR:2>.5 "));
    expectClean("trailing point", lintRecord("<TX_PWR:2>5. "));
    expect("bare minus", lintRecord("<ALTITUDE:1>- "), Severity::Warning, "says there is no value");  // a placeholder
    expect("minus dot", lintRecord("<ALTITUDE:2>-. "), Severity::Error, "not a valid Number");
    // Ranges from the field table
    expect("CQZ 41", lintRecord("<CQZ:2>41 "), Severity::Error, "CQZ must be 1 to 40");
    expect("AGE 121", lintRecord("<AGE:3>121 "), Severity::Error, "AGE must be 0 to 120");
    expectClean("K_INDEX 9", lintRecord("<K_INDEX:1>9 "));
    expect("PositiveInteger 0", lintRecord("<FISTS:1>0 "), Severity::Error, "greater than 0");
    expect("Integer letters", lintRecord("<SRX:2>1a "), Severity::Error, "not a valid Integer");
    expect("PositiveInteger letters", lintRecord("<FISTS:2>1a "), Severity::Error, "not a valid PositiveInteger");
    // Boolean
    expect("boolean", lintRecord("<FORCE_INIT:1>X "), Severity::Error, "expected Y or N");
    expectClean("boolean lower", lintRecord("<FORCE_INIT:1>y "));
    // Locators and references
    expectClean("grid", lintRecord("<GRIDSQUARE:6>FN31pr "));
    expect("grid odd", lintRecord("<GRIDSQUARE:3>FN3 "), Severity::Error, "Maidenhead");
    expect("grid letters", lintRecord("<GRIDSQUARE:4>SS00 "), Severity::Error, "Maidenhead");
    expectClean("grid ext", lintRecord("<GRIDSQUARE:8>FN01MH42 <GRIDSQUARE_EXT:4>AB12 "));
    expectClean("vucc", lintRecord("<VUCC_GRIDS:9>FN31,FN32 "));
    expectClean("location", lintRecord("<LAT:11>N040 06.150 "));
    expect("latitude 91", lintRecord("<LAT:11>N091 00.000 "), Severity::Error, "cannot exceed 90");
    expect("location letter", lintRecord("<LON:11>X040 06.150 "), Severity::Error, "N, S, E or W");
    expectClean("iota", lintRecord("<IOTA:6>NA-001 "));
    expect("iota short", lintRecord("<IOTA:4>NA-1 "), Severity::Error, "CC-XXX");
    expect("iota continent", lintRecord("<IOTA:6>XX-001 "), Severity::Error, "CC-XXX");
    expectClean("pota", lintRecord("<POTA_REF:6>K-5033 "));
    expectClean("pota list", lintRecord("<POTA_REF:19>K-5033,K-4562@US-CA "));
    expect("pota bad", lintRecord("<POTA_REF:4>K-50 "), Severity::Error, "park reference");
    expectClean("wwff", lintRecord("<WWFF_REF:8>KFF-4655 "));
    expect("wwff bad", lintRecord("<WWFF_REF:6>KFF-46 "), Severity::Error, "WWFF reference");
    expectClean("sota", lintRecord("<SOTA_REF:9>W2/WE-003 "));
    expect("sota bad", lintRecord("<SOTA_REF:7>W2WE003 "), Severity::Warning, "SOTA reference");
    expectClean("credit list", lintRecord("<CREDIT_SUBMITTED:28>IOTA,WAS:LOTW&CARD,DXCC:CARD "));
    expect("credit bad", lintRecord("<CREDIT_SUBMITTED:5>BOGUS "), Severity::Error, "not a Credit value");
    expect("credit medium", lintRecord("<CREDIT_SUBMITTED:7>WAS:FAX "), Severity::Error, "QSL_Medium");
    // Characters
    expect("tab in String", lintRecord("<NAME:4>B\tob "), Severity::Error, "Control character 0x09");
    expectClean("CRLF in MultilineString", lintRecord("<NOTES:9>line\r\nTwo "));
    expect("LF in MultilineString", lintRecord("<NOTES:8>line\nTwo "), Severity::Warning, "must be CR LF");
    expect("Intl field in ADI", lintRecord("<NAME_INTL:3>Bob "), Severity::Error, "ADI files cannot carry");
    // Type indicators
    expect("indicator mismatch", lintRecord("<QSO_DATE_OFF:8:N>20240101 "), Severity::Warning, "does not match QSO_DATE_OFF");
    expect("unknown indicator", lintRecord("<COMMENT:2:Z>hi "), Severity::Error, "Unknown data type indicator 'Z'");
}

static void testEnumerations() {
    expectClean("band case-insensitive", lintRecord("<BAND_RX:3>20M "));
    expect("band unknown", lintRecord("<BAND_RX:3>21m "), Severity::Error, "not a valid BAND_RX");
    expect("mode unknown", lint(std::string(kHeader) + "<QSO_DATE:8>20240115 <TIME_ON:4>1830 <CALL:4>WF1B <BAND:3>20m <MODE:3>XYZ <EOR>"),
           Severity::Error, "not a valid MODE");
    {   // Mode C4FM is import-only; the spec says to export DIGITALVOICE + SUBMODE C4FM.
        LintResult r = lint(std::string(kHeader) + "<QSO_DATE:8>20240115 <TIME_ON:4>1830 <CALL:4>WF1B <BAND:2>2m <MODE:4>C4FM <EOR>");
        expect("import-only mode", r, Severity::Warning, "import-only (deprecated) MODE value");
        expect("import-only note", r, Severity::Warning, "DIGITALVOICE");
    }
    expect("QSL_RCVD V import-only", lintRecord("<QSL_RCVD:1>V "), Severity::Warning, "import-only");
    expect("ANT_PATH", lintRecord("<ANT_PATH:1>Q "), Severity::Error, "not a valid ANT_PATH");
    expect("import-only field", lintRecord("<GUEST_OP:4>K1AB "), Severity::Warning, "GUEST_OP is import-only");

    // Submode[MODE]
    auto withMode = [](const char *mode, const char *submode) {
        std::string m = mode, s = submode;
        std::string t = std::string(kHeader) + "<QSO_DATE:8>20240115 <TIME_ON:4>1830 <CALL:4>WF1B <BAND:3>20m ";
        if (!m.empty()) t += "<MODE:" + std::to_string(m.size()) + ">" + m + " ";
        if (!s.empty()) t += "<SUBMODE:" + std::to_string(s.size()) + ">" + s + " ";
        return lint(t + "<EOR>\n");
    };
    expect("submode wrong mode", withMode("FT8", "FT4"), Severity::Error, "belongs to MODE MFSK, not FT8");
    expectClean("submode right mode", withMode("MFSK", "FT4"));
    expectClean("submode case", withMode("ssb", "usb"));
    expect("submode unknown", withMode("MFSK", "FT99"), Severity::Info, "not a registered ADIF submode of MODE MFSK");
    expect("submode without mode", withMode("", "FT4"), Severity::Warning, "MODE is missing");

    // Band edges are inclusive (Band enumeration table).
    expect("freq outside band", lintRecord("<FREQ:4>14.5 "), Severity::Warning, "outside BAND 20m");
    expectClean("freq at upper edge", lintRecord("<FREQ:5>14.35 "));
    expectClean("freq at lower edge", lintRecord("<FREQ:2>14 "));

    // Primary_Administrative_Subdivision[DXCC]
    expectClean("state ok", lintRecord("<DXCC:3>291 <STATE:2>MA "));
    expectClean("dxcc leading zero", lintRecord("<DXCC:4>0291 <STATE:2>ma "));
    expect("state wrong", lintRecord("<DXCC:3>291 <STATE:2>XX "), Severity::Warning,
           "not one of ADIF's STATE codes for United States of America (DXCC 291), which are");
    // Another entity's own list (Hungary: counties), not US states; a callbook's 'H' isn't on it.
    expectClean("hungary county", lintRecord("<DXCC:3>239 <STATE:2>BP "));
    expect("hungary callbook state", lintRecord("<DXCC:3>239 <STATE:1>H "), Severity::Warning,
           "'H' is not one of ADIF's STATE codes for Hungary (DXCC 239), which are BA, BE, BN, BO, BP, CS, FE, GY, HB, HE and 10 more");
    expectClean("an entity without a list", lintRecord("<DXCC:3>202 <STATE:2>PR "));
    // A placeholder in free text is just text; CONT NA (North America) is a value, not "n/a".
    expectClean("free text none", lintRecord("<COMMENT:4>none "));
    expectClean("continent NA", lintRecord("<CONT:2>NA "));
    expectClean("CLASS kept", lintRecord("<CLASS:2>1D <ARRL_SECT:3>EMA "));
    expectClean("state without dxcc", lintRecord("<STATE:2>XX "));
    expect("dxcc unknown", lintRecord("<DXCC:3>999 "), Severity::Error, "not a valid DXCC");
    expect("contest id", lintRecord("<CONTEST_ID:9>MY-SPRINT "), Severity::Info, "not in ADIF's Contest_ID list");
}

static void testUserAndAppFields() {
    std::string hdr = "x\n<USERDEF1:19:E>SweaterSize,{S,M,L}\n<USERDEF2:15:N>ShoeSize,{5:20}\n<EOH>\n";
    expectClean("userdef enum ok", lint(hdr + record("<sweatersize:1>m <SHOESIZE:2>10 ")));
    expect("userdef enum bad", lint(hdr + record("<SWEATERSIZE:2>XL ")), Severity::Error, "not one of the values defined");
    expect("userdef range", lint(hdr + record("<SHOESIZE:2>21 ")), Severity::Error, "SHOESIZE must be 5 to 20");
    expect("userdef ADIF name", lint("x <USERDEF1:4:S>CALL <EOH>" + record("")), Severity::Error, "is an ADIF field name");
    expect("userdef in record", lintRecord("<USERDEF1:3:S>FOO "), Severity::Warning, "belongs in the header");
    expect("userdef bad range", lint("x <USERDEF1:11:N>Size,{20:5} <EOH>" + record("")), Severity::Error, "low < high");
    expect("unknown field", lintRecord("<FOO:3>bar "), Severity::Warning, "Unknown field FOO");
    expectClean("app field", lintRecord("<APP_LOGGER_RIG:3:S>abc "));
    expect("app name", lintRecord("<APP_LOGGER:3>abc "), Severity::Warning, "APP_PROGRAMID_FIELDNAME");
    expect("app type change", lint(std::string(kHeader) + record("<APP_X_WPM:2:N>18 ") + record("<APP_X_WPM:2:S>18 ")),
           Severity::Error, "must not change the type");
    expect("app typed value", lintRecord("<APP_X_DATE:8:D>20241301 "), Severity::Error, "month must be 01-12");
}

// <NAME:length>value, with the length counted.
static std::string F(const std::string &name, const std::string &value) {
    return "<" + name + ":" + std::to_string(value.size()) + ">" + value + " ";
}

// Rules the generated tables don't carry: the dates deleted codes are valid for (§II.C),
// regions' entities (§III.B.21), locator rules (§III.A.1) and field definitions.
static void testDefinitionRules() {
    auto onDate = [](const char *date, const std::string &extra) {
        return lint(std::string(kHeader) + F("QSO_DATE", date) + "<TIME_ON:4>1830 <CALL:4>WF1B <BAND:3>20m <MODE:2>CW " + extra + "<EOR>\n");
    };
    auto fixOf = [](const LintResult &r, const char *code) -> std::string {
        for (const Diagnostic &d : r.diagnostics)
            if (d.code == code) return d.fixes.empty() ? std::string("(none)") : d.fixes[0].value;
        return "(no diagnostic)";
    };
    // §II.C: ARRL_Section From and Deleted dates (ON until 2012-09-01, GH from 2023-01-01).
    expect("ARRL ON late", onDate("20200627", F("ARRL_SECT", "ON")), Severity::Warning,
           "ARRL_SECT ON is valid only for QSOs before 2012-09-01 (§II.C); this QSO is on 2020-06-27");
    expectClean("ARRL ON early", onDate("20100627", F("ARRL_SECT", "ON")));
    expect("ARRL GH early", onDate("20200627", F("ARRL_SECT", "GH")), Severity::Warning, "valid only for QSOs from 2023-01-01");
    expectClean("ARRL GH", onDate("20240627", F("ARRL_SECT", "gh")));
    CHECK(fixOf(onDate("20240627", F("ARRL_SECT", "GTA")), "deleted-code") == "GH", "GTA is replaced by GH");
    CHECK(fixOf(onDate("20240627", F("ARRL_SECT", "NWT")), "deleted-code") == "(none)", "NWT's successor NT is gone by 2024");
    CHECK(fixOf(onDate("20100627", F("ARRL_SECT", "NWT")), "deleted-code") == "NT", "NWT is NT in 2010");
    // Subdivisions "for contacts made before" a date; PM is one oblast before 2005-12-01 and another since.
    expect("RU AB late", onDate("20200101", F("DXCC", "15") + F("STATE", "AB")), Severity::Warning,
           "STATE AB is valid only for QSOs before 2008-03-01");
    expectClean("RU AB early", onDate("20050101", F("DXCC", "15") + F("STATE", "AB")));
    expectClean("RU PM early", onDate("20040101", F("DXCC", "15") + F("STATE", "PM")));
    expectClean("RU PM late", onDate("20200101", F("DXCC", "15") + F("STATE", "PM")));
    // §III.B.21: KO is within DXCC 296 until 2012-09-11, 0 until 2018-01-20, 522 since; NONE anywhere.
    expect("KO 296 late", onDate("20200101", F("DXCC", "296") + F("REGION", "KO")), Severity::Warning,
           "REGION KO is valid only for QSOs before 2012-09-12");
    expectClean("KO 522", onDate("20200101", F("DXCC", "522") + F("REGION", "KO")));
    expectClean("KO 0", onDate("20150101", F("DXCC", "0") + F("REGION", "KO")));
    expect("region elsewhere", lintRecord(F("DXCC", "291") + F("REGION", "SY")), Severity::Warning,
           "REGION SY is within DXCC 248 (Italy), not DXCC 291");
    expectClean("region NONE", lintRecord(F("DXCC", "248") + F("REGION", "NONE")));
    // ANT_AZ and ANT_EL outside their ranges are import-only and exported normalized (370 -> 10, 100 -> 80).
    {
        LintResult r = lintRecord(F("ANT_AZ", "370") + F("ANT_EL", "100"));
        expect("ANT_AZ 370", r, Severity::Warning, "ANT_AZ outside 0 to 360 is import-only; exporters write it normalized, 370 as 10");
        expect("ANT_EL 100", r, Severity::Warning, "100 as 80");
        CHECK(r.errors == 0 && fixOf(r, "normalize") == "10", "normalized, not refused\n%s", dump(r).c_str());
    }
    expect("ANT_AZ -10", lintRecord(F("ANT_AZ", "-10")), Severity::Warning, "-10 as 350");
    // GRIDSQUARE_EXT: 2 or 4 characters after an 8-character GRIDSQUARE; importers ignore more.
    expect("grid ext short grid", lintRecord(F("GRIDSQUARE", "FN01") + F("GRIDSQUARE_EXT", "BQ")), Severity::Warning,
           "GRIDSQUARE should hold the first 8; it has 4");
    expect("grid ext no grid", lintRecord(F("MY_GRIDSQUARE_EXT", "BQ")), Severity::Warning, "MY_GRIDSQUARE should hold the first 8; it is missing");
    {
        LintResult r = lintRecord(F("GRIDSQUARE", "FN01MH42") + F("GRIDSQUARE_EXT", "BQ12XY"));
        expect("grid ext long", r, Severity::Warning, "importers ignore the rest");
        CHECK(r.errors == 0 && fixOf(r, "grid-ext-length") == "BQ12", "long GRIDSQUARE_EXT is cut to 4\n%s", dump(r).c_str());
    }
    // VUCC_GRIDS: two or four adjacent locators of 4 or 6 characters, agreeing with GRIDSQUARE (§III.A.1).
    expectClean("vucc four", lintRecord(F("VUCC_GRIDS", "EM98,FM08,EM97,FM07")));
    expectClean("vucc six", lintRecord(F("MY_VUCC_GRIDS", "IO83UG,IO83UF")));
    expectClean("vucc agrees", lintRecord(F("GRIDSQUARE", "EM97AB") + F("VUCC_GRIDS", "EM98,FM08,EM97,FM07")));
    expectClean("vucc across 180", lintRecord(F("VUCC_GRIDS", "RL99,AL09")));
    expect("vucc one", lintRecord(F("VUCC_GRIDS", "EM98")), Severity::Warning, "two or four adjacent locators; this has 1");
    expect("vucc 2 chars", lintRecord(F("VUCC_GRIDS", "EM,FM")), Severity::Error, "locators have 4 or 6");
    expect("vucc apart", lintRecord(F("VUCC_GRIDS", "EM98,EM96")), Severity::Warning, "not adjacent");
    expect("vucc four apart", lintRecord(F("VUCC_GRIDS", "EM98,FM08,EM97,FM06")), Severity::Warning, "not adjacent");
    expect("vucc disagrees", lintRecord(F("GRIDSQUARE", "FN31") + F("VUCC_GRIDS", "EM98,FM08")), Severity::Warning, "should agree");
    // LAT and MY_LAT are latitudes, LON and MY_LON longitudes; 90 and 180 degrees are the most.
    expect("LAT east", lintRecord(F("LAT", "E045 30.000")), Severity::Error, "LAT is a latitude");
    expect("MY_LON north", lintRecord(F("MY_LON", "N045 30.000")), Severity::Error, "MY_LON is a longitude");
    expect("lat 90 and a bit", lintRecord(F("LAT", "N090 00.001")), Severity::Error, "cannot exceed 90");
    expectClean("lat 90", lintRecord(F("LAT", "S090 00.000")));
    expect("lon 180 and more", lintRecord(F("LON", "W180 30.000")), Severity::Error, "cannot exceed 180");
    // USACA_COUNTIES: "a colon-delimited list of two or more" counties, state,county (§III.A, §III.B.22).
    expectClean("usaca", lintRecord(F("USACA_COUNTIES", "MA,Franklin:MA,Hampshire")));
    expect("usaca one", lintRecord(F("USACA_COUNTIES", "MA,Franklin")), Severity::Error, "two or more counties");
    expect("usaca form", lintRecord(F("MY_USACA_COUNTIES", "Franklin:Hampshire")), Severity::Warning, "state,county");
    // CNTY_ALT: enumeration-name:code items separated by ';', each name once (§III.A, §III.B.23).
    expectClean("cnty alt", lintRecord(F("DXCC", "170") + F("CNTY_ALT", "NZ_Regions:Hawkes Bay/Wairoa")));
    expectClean("cnty alt case", lintRecord(F("DXCC", "170") + F("CNTY_ALT", "nz_regions:hawkes bay/wairoa")));
    expect("cnty alt form", lintRecord(F("CNTY_ALT", "Hawkes Bay")), Severity::Error, "not enumeration-name:code");
    expect("cnty alt twice", lintRecord(F("CNTY_ALT", "NZ_Regions:Northland/Far North;NZ_Regions:Auckland/Rodney")),
           Severity::Error, "more than once");
    expect("cnty alt code", lintRecord(F("DXCC", "170") + F("CNTY_ALT", "NZ_Regions:Nowhere/None")), Severity::Warning,
           "not one of ADIF's NZ_Regions codes");
    expect("cnty alt entity", lintRecord(F("DXCC", "291") + F("CNTY_ALT", "NZ_Regions:Hawkes Bay/Wairoa")), Severity::Warning,
           "NZ_Regions codes are for DXCC 170 (New Zealand)");
    expect("cnty alt unlisted", lintRecord(F("DXCC", "170") + F("MY_CNTY_ALT", "NZ_Islands:North Island")), Severity::Info,
           "lists no NZ_Islands codes");
    // QSL dates: "only valid if" their status says so; each status defaults to N.
    expectClean("qslrdate Y", lintRecord(F("QSL_RCVD", "Y") + F("QSLRDATE", "20240201")));
    expect("qslrdate N", lintRecord(F("QSL_RCVD", "N") + F("QSLRDATE", "20240201")), Severity::Warning,
           "QSLRDATE is only valid when QSL_RCVD is Y, I or V; here it is N.");
    expect("lotw date alone", lintRecord(F("LOTW_QSLSDATE", "20240201")), Severity::Warning, "N (the default: LOTW_QSL_SENT is missing)");
    expectClean("eqsl sent q", lintRecord(F("EQSL_QSL_SENT", "q") + F("EQSL_QSLSDATE", "20240201")));
    // §I.E: STATE without DXCC can't be checked; one note per file, counted.
    expect("state depends", lint(std::string(kHeader) + record(F("STATE", "MA")) + record(F("STATE", "CT")) +
                                     record(F("DXCC", "291") + F("STATE", "RI"))),
           Severity::Info, "STATE depends on DXCC, which 2 records lack, this one first");
    // §IV.A.2 one or more records; §IV.A.5 n is a positive integer (leading zeros allowed, 0 is not).
    expect("no records", lint(std::string(kHeader)), Severity::Info, "header but no records");
    expectClean("userdef01", lint("x <USERDEF01:3:N>EPC <EOH>" + record(F("EPC", "12"))));
    expect("userdef0", lint("x <USERDEF0:3:N>EPC <EOH>" + record("")), Severity::Warning, "positive integer");
    // §IV.A.4: an untyped APP_ field is a MultilineString, and later occurrences keep that type.
    expect("app untyped, then N", lint(std::string(kHeader) + record(F("APP_X_V", "abc")) + record("<APP_X_V:1:N>1 ")),
           Severity::Error, "first appeared without a type");
    expectClean("app untyped, then M", lint(std::string(kHeader) + record(F("APP_X_V", "abc")) + record("<APP_X_V:1:M>1 ")));
}

static void testNonAscii() {
    // "Jürg" is 4 characters and 5 UTF-8 bytes. No separator after the value,
    // so a wrong length runs into <EOR> instead of absorbing a space.
    const std::string pre = std::string(kHeader) + "<QSO_DATE:8>20240115 <TIME_ON:4>1830 <CALL:4>WF1B <BAND:3>20m <MODE:2>CW ";
    const std::string bytes5 = pre + "<NAME:5>J\xC3\xBCrg<EOR>\n";
    const std::string chars4 = pre + "<NAME:4>J\xC3\xBCrg<EOR>\n";

    LintResult r = lint(bytes5);
    expect("non-ASCII warning", r, Severity::Warning, "Non-ASCII text");
    CHECK(count(r, Severity::Error, "does not match") == 0, "5 bytes is right in Bytes mode\n%s", dump(r).c_str());

    r = lint(chars4);
    expect("bytes mode mismatch", r, Severity::Error, "would match if lengths counted characters");
    CHECK(fixed(chars4) == bytes5, "bytes-mode fix uses 5: %s", fixed(chars4).c_str());

    LintOptions chars;
    chars.lengthUnit = LengthUnit::Characters;
    r = lint(chars4, chars);
    CHECK(count(r, Severity::Error, "does not match") == 0, "4 characters is right in Characters mode\n%s", dump(r).c_str());
    r = lint(bytes5, chars);
    expect("chars mode mismatch", r, Severity::Error, "would match if lengths counted bytes");
    CHECK(fixed(bytes5, chars) == chars4, "characters-mode fix uses 4: %s", fixed(bytes5, chars).c_str());

    // Malformed UTF-8 must not break Characters mode.
    r = lint(pre + "<NAME:3>\x80\x80\xC3<EOR>\n", chars);
    CHECK(r.diagnostics.size() > 0, "malformed UTF-8 still produces diagnostics");
}

// MARK: - Editing: the model, reformatting, field edits and choices

static LintResult lintModel(const std::string &t, LintOptions opt = {}) {
    opt.buildModel = true;
    return lint(t, opt);
}

// Every field as NAME=VALUE, and each record's and the header's marker, in order: what an importer would see.
static std::vector<std::string> fieldList(const std::string &t, const DocModel &m) {
    std::vector<std::string> v;
    for (const ModelGroup &g : m.groups) {
        for (size_t i = 0; i < g.fieldCount; ++i) {
            const ModelField &f = m.fields[g.firstField + i];
            v.push_back(std::string(fieldName(t, f)) + "=" + std::string(fieldValue(t, f)));
        }
        v.push_back(g.markerB == kNoPos ? "(no marker)" : t.substr(g.markerB, g.markerE - g.markerB));
    }
    return v;
}

static std::string applyEdit(const std::string &t, const TextEdit &e) {
    return t.substr(0, e.start) + e.text + t.substr(e.end);
}

static void testModel() {
    std::string t = "hdr text\n<ADIF_VER:5>3.1.7\n<EOH>\n<CALL:4>WF1B <BAND:3>20m <EOR>\n== note ==\n<CALL:5>K1ABC\n<MODE:2>CW\n<EOR>\n";
    LintResult r = lintModel(t);
    const DocModel &m = r.model;
    CHECK(m.groups.size() == 3, "3 groups, got %zu", m.groups.size());
    CHECK(m.groups[0].header && !m.groups[1].header && !m.groups[2].header, "header flags");
    CHECK(m.groups[1].fieldCount == 2 && m.groups[2].fieldCount == 2, "field counts");
    CHECK(t.substr(m.headerTextB, m.headerTextE - m.headerTextB) == "hdr text", "header text");
    CHECK(m.otherText.size() == 1 && t.substr(m.otherText[0].first, m.otherText[0].second - m.otherText[0].first) == "== note ==",
          "comment between records recorded");
    CHECK(t.substr(m.groups[2].markerB, m.groups[2].markerE - m.groups[2].markerB) == "<EOR>", "marker range");
    size_t k1 = t.find("K1ABC");
    CHECK(groupAt(m, k1) == 2 && recordNumber(m, 2) == 2 && recordCount(m) == 2, "groupAt/recordNumber");
    CHECK(fieldAt(m, k1) == (int)m.groups[2].firstField, "fieldAt on data");
    CHECK(fieldAt(m, t.find("<MODE")) == (int)m.groups[2].firstField + 1, "fieldAt on tag");
    CHECK(groupAt(m, t.find("== note")) == 1, "between records: the previous record");
    CHECK(groupValue(t, m, m.groups[2], "mode") == "CW", "groupValue case-insensitive");

    // USERDEF and APP_ fields reach the model.
    std::string u = "x <USERDEF1:19:E>SweaterSize,{S,M,L} <EOH>" + record("<APP_LOG_RIG:3:S>abc ");
    LintResult ru = lintModel(u);
    CHECK(ru.model.userFields.size() == 1 && ru.model.userFields[0].name == "SweaterSize" &&
              ru.model.userFields[0].indicator == 'E' && ru.model.userFields[0].values.size() == 3,
          "user field in model");
    CHECK(ru.model.appFields.size() == 1 && ru.model.appFields[0].first == "APP_LOG_RIG" && ru.model.appFields[0].second == 'S',
          "app field in model");

    // A stray tag after the data is reported on its own, not as part of the length.
    LintResult rs = lint(std::string(kHeader) + "<CALL:4>WF1B <grin> <EOR>\n");
    CHECK(count(rs, Severity::Error, "does not match") == 0 && rs.fixes.empty(), "stray tag is not a length error\n%s", dump(rs).c_str());
    expect("stray tag warning", rs, Severity::Warning, "not a valid data specifier");
}

static void testReformat() {
    std::string messy = "hdr text\n<ADIF_VER:5>3.1.7 <PROGRAMID:3>abc <EOH>\n"
                        "<CALL:4>WF1B\n\n<BAND:3>20m\t<EOR>== note ==\n<CALL:5>K1ABC <MODE:2>CW<EOR>";
    LintResult r = lintModel(messy);
    CHECK(canReformat(r), "messy file can be reformatted\n%s", dump(r).c_str());
    std::string rec = reformat(messy, r.model, Layout::RecordPerLine, "\n");
    std::string wantRec = "hdr text\n<ADIF_VER:5>3.1.7\n<PROGRAMID:3>abc\n<EOH>\n\n"
                          "<CALL:4>WF1B <BAND:3>20m <EOR>\n== note ==\n<CALL:5>K1ABC <MODE:2>CW <EOR>\n";
    CHECK(rec == wantRec, "record-per-line:\n%s", rec.c_str());
    std::string fld = reformat(messy, r.model, Layout::FieldPerLine, "\r\n");
    std::string wantFld = "hdr text\r\n<ADIF_VER:5>3.1.7\r\n<PROGRAMID:3>abc\r\n<EOH>\r\n\r\n"
                          "<CALL:4>WF1B\r\n<BAND:3>20m\r\n<EOR>\r\n\r\n== note ==\r\n<CALL:5>K1ABC\r\n<MODE:2>CW\r\n<EOR>\r\n";
    CHECK(fld == wantFld, "field-per-line:\n%s", fld.c_str());
    CHECK(fieldList(rec, lintModel(rec).model) == fieldList(messy, r.model), "record layout keeps every field");
    CHECK(fieldList(fld, lintModel(fld).model) == fieldList(messy, r.model), "field layout keeps every field");

    // Data containing spaces, line breaks and '<' survives untouched.
    std::string tricky = std::string(kHeader) + "<NOTES:16>a <b> c\r\nline 2 <COMMENT:3>   <EOR>";
    LintResult rt = lintModel(tricky);
    CHECK(canReformat(rt), "tricky can be reformatted\n%s", dump(rt).c_str());
    std::string out = reformat(tricky, rt.model, Layout::FieldPerLine, "\n");
    CHECK(fieldList(out, lintModel(out).model) == fieldList(tricky, rt.model), "tricky data kept: %s", out.c_str());

    CHECK(!canReformat(lintModel(std::string(kHeader) + "<CALL:3>WF1B <EOR>")), "wrong length blocks reformat");
    CHECK(!canReformat(lintModel(std::string(kHeader) + "<CALL:4 WF1B <EOR>")), "malformed tag blocks reformat");
}

static void testFieldEdits() {
    std::string t = std::string(kHeader) + "<CALL:4>W1AW <BAND:3>20m <MODE:2>CW <EOR>\n";
    LintResult r = lintModel(t);
    const ModelGroup &g = r.model.groups[1];
    const ModelField &call = r.model.fields[g.firstField];

    std::string a = applyEdit(t, setFieldValue(t, call, "W1AW/P", LengthUnit::Bytes, true));
    CHECK(a.find("<CALL:6>W1AW/P <BAND") != std::string::npos, "set value: %s", a.c_str());
    expectClean("edited value lints clean", lint(a));

    std::string typed = std::string(kHeader) + "<APP_X_WPM:2:N>18 <EOR>\n";
    LintResult rt = lintModel(typed);
    std::string b = applyEdit(typed, setFieldValue(typed, rt.model.fields[rt.model.groups[1].firstField], "120",
                                                   LengthUnit::Bytes, true));
    CHECK(b.find("<APP_X_WPM:3:N>120") != std::string::npos, "keeps type indicator: %s", b.c_str());

    std::string c = applyEdit(t, insertField(t, r.model, g, "RST_SENT", "599", LengthUnit::Bytes, true));
    CHECK(c.find("<MODE:2>CW <RST_SENT:3>599 <EOR>") != std::string::npos, "insert with space: %s", c.c_str());

    std::string lines = std::string(kHeader) + "<CALL:4>W1AW\r\n<MODE:2>CW\r\n<EOR>\r\n";
    LintResult rl = lintModel(lines);
    std::string d = applyEdit(lines, insertField(lines, rl.model, rl.model.groups[1], "NAME", "J\xC3\xBCrg", LengthUnit::Characters, true));
    CHECK(d.find("<MODE:2>CW\r\n<NAME:4>J\xC3\xBCrg\r\n<EOR>") != std::string::npos, "insert with CRLF, chars: %s", d.c_str());

    std::string open = std::string(kHeader) + "<CALL:4>W1AW <MODE:2>CW";
    LintResult ro = lintModel(open);
    std::string e2 = applyEdit(open, insertField(open, ro.model, ro.model.groups[1], "BAND", "20m", LengthUnit::Bytes, true));
    const std::string tail = "<MODE:2>CW <BAND:3>20m";
    CHECK(e2.size() > tail.size() && e2.compare(e2.size() - tail.size(), tail.size(), tail) == 0,
          "insert into unterminated record: %s", e2.c_str());

    std::string f = applyEdit(t, removeField(t, r.model, g, 1));
    CHECK(f.find("<CALL:4>W1AW <MODE:2>CW <EOR>") != std::string::npos, "remove middle: %s", f.c_str());
    std::string h = applyEdit(t, removeField(t, r.model, g, 2));
    CHECK(h.find("<BAND:3>20m <EOR>") != std::string::npos, "remove last: %s", h.c_str());
    std::string i = applyEdit(lines, removeField(lines, rl.model, rl.model.groups[1], 0));
    CHECK(i == std::string(kHeader) + "<MODE:2>CW\r\n<EOR>\r\n", "remove a line: %s", i.c_str());
}

static void testChoices() {
    std::string t = "x <USERDEF1:19:E>SweaterSize,{S,M,L} <EOH>" + record("<APP_LOG_RIG:3:S>abc ") +
                    "<QSO_DATE:8>20240115 <MODE:4>MFSK <DXCC:3>291 <EOR>\n";
    LintResult r = lintModel(t);
    const DocModel &m = r.model;
    auto has = [](const std::vector<std::string> &v, const char *x) { return std::find(v.begin(), v.end(), x) != v.end(); };

    auto rec = fieldNameChoices(m, false);
    CHECK(has(rec, "CALL") && has(rec, "EOR") && has(rec, "SWEATERSIZE") && has(rec, "APP_LOG_RIG"), "record names");
    CHECK(!has(rec, "GUEST_OP") && !has(rec, "NAME_INTL") && !has(rec, "ADIF_VER"), "no import-only, _INTL or header names");
    CHECK(std::is_sorted(rec.begin(), rec.end()), "names sorted");
    auto hdr = fieldNameChoices(m, true);
    CHECK(has(hdr, "ADIF_VER") && has(hdr, "USERDEF2") && has(hdr, "EOH") && !has(hdr, "CALL"), "header names");

    const ModelGroup &g1 = m.groups[1], &g2 = m.groups[2];
    auto band = valueChoices(t, m, &g1, "BAND");
    CHECK(!band.empty() && band.front() == "2190m", "bands in frequency order");
    auto mode = valueChoices(t, m, &g1, "MODE");
    CHECK(has(mode, "FT8") && !has(mode, "C4FM"), "modes without import-only values");
    auto sub = valueChoices(t, m, &g2, "SUBMODE");
    CHECK(has(sub, "FT4") && !has(sub, "USB"), "submodes of MFSK only");
    auto cw = valueChoices(t, m, &g1, "SUBMODE");
    CHECK(has(cw, "PCW") && !has(cw, "USB"), "submodes of CW only");
    std::string ft8 = std::string(kHeader) + "<MODE:3>FT8 <EOR>\n";
    LintResult rf = lintModel(ft8);
    CHECK(has(valueChoices(ft8, rf.model, &rf.model.groups[1], "SUBMODE"), "USB"), "FT8 has no submodes: all are offered");
    auto state = valueChoices(t, m, &g2, "STATE");
    CHECK(has(state, "MA") && !has(state, "ON"), "STATE for DXCC 291");
    CHECK(valueChoices(t, m, &g1, "STATE").empty(), "no DXCC: no STATE list");
    CHECK(valueChoices(t, m, &g1, "QSL_RCVD").size() == 4, "QSL_RCVD without import-only V");
    CHECK(valueChoices(t, m, &g1, "FORCE_INIT") == std::vector<std::string>({"N", "Y"}), "Boolean");
    CHECK(valueChoices(t, m, &g1, "sweatersize").size() == 3, "USERDEF list");
    CHECK(valueChoices(t, m, &g1, "CALL").empty() && valueChoices(t, m, &g1, "DXCC").empty(), "no list for free text or bare codes");

    CHECK(describeField(m, "call") == "CALL (String): The contacted station's callsign", "describe: %s", describeField(m, "call").c_str());
    FieldInfo fi = fieldInfo(m, "comment");
    CHECK(fi.name == "COMMENT" && fi.type == "String" && fi.brief == "Comment field for QSO" &&
              fi.details.find("QSLMSG") != std::string::npos && !fi.hasValues,
          "COMMENT: brief from the spec's first paragraph, details keep the notes: %s", fi.brief.c_str());
    CHECK(fieldInfo(m, "BAND").hasValues && fieldInfo(m, "SUBMODE").hasValues && fieldInfo(m, "SUBMODE").type == "String",
          "value lists flagged");
    CHECK(fieldInfo(m, "GUEST_OP").brief.find("(import-only)") != std::string::npos, "import-only flagged");
    CHECK(fieldInfo(m, "SweaterSize").brief == "User-defined field, from this log's header" && fieldInfo(m, "SweaterSize").hasValues,
          "user field info");
    CHECK(describeField(m, "SweaterSize") == "SWEATERSIZE (user-defined, Enumeration)", "describe user: %s",
          describeField(m, "SweaterSize").c_str());
}

// MARK: - New QSO and Enrich Log

static void testNewQso() {
    // A log laid out like a POTA activation export (one record per line).
    std::string t = "Generated by X\n<ADIF_VER:5>3.1.7\n<EOH>\n\n"
                    "<CALL:6>WA8IHW <QSO_DATE:8>20261006 <TIME_ON:6>222800 <BAND:3>20m <MODE:3>SSB "
                    "<STATION_CALLSIGN:4>KW9D <FREQ:6>14.310 <MY_SIG_INFO:7>US-7929 <MY_STATE:2>KS <SIG:4>POTA <EOR>\n";
    LintResult r = lintModel(t);
    auto tpl = newQsoTemplate(t, r.model, "20261007", "013005");
    std::vector<std::string> names;
    for (const QsoField &q : tpl) names.push_back(q.name);
    std::vector<std::string> want = {"CALL", "QSO_DATE", "TIME_ON", "BAND", "MODE", "STATION_CALLSIGN", "FREQ", "MY_SIG_INFO",
                                     "MY_STATE", "SIG", "SUBMODE", "RST_SENT", "RST_RCVD"};
    CHECK(names == want, "template keeps the log's field order, then the core fields");
    auto value = [&](const char *n) {
        for (const QsoField &q : tpl)
            if (q.name == n) return q.value;
        return std::string("?");
    };
    CHECK(value("CALL").empty() && value("SIG").empty(), "per-contact fields start empty");
    CHECK(value("STATION_CALLSIGN") == "KW9D" && value("MY_SIG_INFO") == "US-7929" && value("FREQ") == "14.310" &&
              value("MODE") == "SSB",
          "station fields, band, frequency and mode carry over");
    CHECK(value("QSO_DATE") == "20261007" && value("TIME_ON") == "013005", "UTC date and time");
    CHECK(value("RST_SENT") == "59" && value("RST_RCVD") == "59", "default report for SSB");
    std::string hhmm = std::string(kHeader) + "<CALL:4>W1AW <TIME_ON:4>1830 <MODE:2>CW <EOR>\n";
    LintResult rh = lintModel(hhmm);
    auto tpl2 = newQsoTemplate(hhmm, rh.model, "20261007", "013005");
    for (const QsoField &q : tpl2) {
        if (q.name == "TIME_ON") CHECK(q.value == "0130", "time shortened to the log's HHMM");
        if (q.name == "RST_SENT") CHECK(q.value == "599", "default report for CW");
    }
    CHECK(newQsoTemplate("", lintModel("").model, "20261007", "013005").size() == 9, "empty log: the core fields");
    {
        const std::string modes = "<CALL:4>W1AW<MODE:3>SSB<SUBMODE:3>USB<EOR>\n<CALL:4>K1AB<MODE:4>MFSK<SUBMODE:3>FT4<EOR>\n"
                                  "<CALL:4>N0CW<MODE:2>CW<EOR>\n<CALL:4>K9FM<MODE:2>fm<EOR>\n";
        const DocModel mm = lintModel(modes).model;
        CHECK(lastModeIn(modes, mm, 1) == std::make_pair(std::string("FM"), std::string()), "last phone mode: the latest, upper case");
        CHECK(modeGroup("usb") == 1 && modeGroup("LSB") == 1 && modeGroup("DSTAR") == 1 && modeGroup("C4FM") == 1 &&
                  modeGroup("PHONE") == 1 && modeGroup(" SSB ") == 1,
              "mode groups: a submode goes with its mode (USB and LSB phone, digital voice phone), as spots name them");
        CHECK(modeGroup("FT4") == 2 && modeGroup("FT8") == 2 && modeGroup("PSK31") == 2 && modeGroup("RTTY") == 2 && modeGroup("CW") == 0 &&
                  modeGroup("CWR") == 0,
              "mode groups: data only data (FT4, FT8, PSK31, RTTY), CW alone");
        CHECK(lastModeIn(modes, mm, 2) == std::make_pair(std::string("MFSK"), std::string("FT4")), "last data mode, with its submode");
        CHECK(lastModeIn(modes, mm, 0).first == "CW" && lastModeIn("", lintModel("").model, 2).first.empty(),
              "last CW; none in an empty log");
    }

    CHECK(bandForFrequency("14.310") == "20m" && bandForFrequency("14.35") == "20m" && bandForFrequency("7.074") == "40m" &&
              bandForFrequency("146.52") == "2m" && bandForFrequency("15.0").empty() && bandForFrequency("abc").empty(),
          "band for frequency");
    CHECK(defaultReport("FT8").empty(), "no default report for FT8");

    // Build and append a record in the log's layout.
    std::vector<std::pair<std::string, std::string>> fields = {
        {"CALL", "K1ABC"}, {"QSO_DATE", "20261007"}, {"TIME_ON", "013005"}, {"BAND", "20m"}, {"MODE", "SSB"},
        {"NAME", ""},      {"MY_SIG_INFO", "US-7929"}};
    CHECK(recordLayout(t, r.model) == Layout::RecordPerLine, "one-record-per-line log");
    BuiltRecord br = buildRecord(fields, Layout::RecordPerLine, "\n", LengthUnit::Bytes, true);
    CHECK(br.text == "<CALL:5>K1ABC <QSO_DATE:8>20261007 <TIME_ON:6>013005 <BAND:3>20m <MODE:3>SSB <MY_SIG_INFO:7>US-7929 <EOR>\n",
          "built record: %s", br.text.c_str());
    CHECK(br.ranges[5].first == kNoPos && br.text.substr(br.ranges[1].first, br.ranges[1].second - br.ranges[1].first) ==
                                              "<QSO_DATE:8>20261007",
          "field ranges");
    size_t at = 0;
    std::string appended = applyEdit(t, appendRecord(t, r.model, br.text, "\n", &at));
    CHECK(appended == t + br.text && at == t.size(), "appended after the last record");
    LintResult ra = lintModel(appended);
    CHECK(ra.errors == 0 && ra.records == 2, "appended log lints clean\n%s", dump(ra).c_str());

    std::string noBreak = t.substr(0, t.size() - 1);  // no line break at the end
    std::string a2 = applyEdit(noBreak, appendRecord(noBreak, lintModel(noBreak).model, br.text, "\n", &at));
    CHECK(a2 == noBreak + "\n" + br.text && at == noBreak.size() + 1, "line break added before the record");

    std::string lines = std::string(kHeader) + "<CALL:4>W1AW\n<MODE:2>CW\n<EOR>\n";
    LintResult rl = lintModel(lines);
    CHECK(recordLayout(lines, rl.model) == Layout::FieldPerLine, "one-field-per-line log");
    BuiltRecord bl = buildRecord({{"CALL", "K1ABC"}, {"MODE", "CW"}}, Layout::FieldPerLine, "\n", LengthUnit::Bytes, true);
    std::string a3 = applyEdit(lines, appendRecord(lines, rl.model, bl.text, "\n", &at));
    CHECK(a3 == lines + "\n<CALL:5>K1ABC\n<MODE:2>CW\n<EOR>\n", "field-per-line record after a blank line:\n%s", a3.c_str());

    std::string h = newLogHeader("0.3.0", "20261007 013005", "\n");
    std::string fresh = h + br.text;
    LintResult rf = lint(fresh);
    CHECK(rf.errors == 0 && rf.warnings == 0 && rf.hasHeader && rf.records == 1, "new log header lints clean\n%s",
          dump(rf).c_str());

    // A chosen field list: its order, required fields added, carried values kept.
    auto custom = newQsoTemplateFor(t, r.model, "20261007", "013005", {"call", "freq", "rst_sent", "SIG_INFO", "STATE"});
    std::vector<std::string> cn;
    for (const QsoField &q : custom) cn.push_back(q.name);
    CHECK(cn == std::vector<std::string>({"QSO_DATE", "TIME_ON", "MODE", "CALL", "FREQ", "RST_SENT", "SIG_INFO", "STATE"}),
          "custom list: required fields first, then the chosen order");
    for (const QsoField &q : custom) {
        if (q.name == "FREQ") CHECK(q.value == "14.310" && q.carry, "FREQ carried");
        if (q.name == "STATE") CHECK(q.value.empty() && !q.carry, "STATE (the contact's) not carried");
        if (q.name == "RST_SENT") CHECK(q.value == "59", "report default for the carried mode");
    }
    auto withBand = newQsoTemplateFor(t, r.model, "20261007", "013005", {"CALL"});
    CHECK(withBand.size() == 5 && withBand[3].name == "BAND" && withBand[3].value == "20m" && withBand[4].name == "CALL",
          "BAND added when neither BAND nor FREQ is listed");
    auto hidden = hiddenStationFields(t, r.model, cn);
    using Pairs = std::vector<std::pair<std::string, std::string>>;
    const Pairs wantHidden = {{"STATION_CALLSIGN", "KW9D"}, {"MY_SIG_INFO", "US-7929"}, {"MY_STATE", "KS"}};
    CHECK(hidden == wantHidden, "hidden station fields from the last record");
    CHECK(isStationField("MY_GRIDSQUARE") && isStationField("operator") && !isStationField("FREQ") && !isStationField("NAME"),
          "station fields");
    CHECK(isRequiredQsoField("call") && !isRequiredQsoField("BAND"), "required fields");

    // Value lists for a record that is not in the document yet.
    auto sub = valueChoicesWith(r.model, "SUBMODE", [](std::string_view k) { return k == "MODE" ? std::string("MFSK") : std::string(); });
    CHECK(std::find(sub.begin(), sub.end(), "FT4") != sub.end() && std::find(sub.begin(), sub.end(), "USB") == sub.end(),
          "submodes for a typed MODE");
    {  // a satellite's fields are carried on its own band only: the next QSO on HF isn't by satellite
        const std::string sat = "test\n<EOH>\n<CALL:5>W1AAA <BAND:2>2m <MODE:2>FM <PROP_MODE:3>SAT <SAT_NAME:5>SO-50 <SAT_MODE:3>V/U "
                                "<MY_GRIDSQUARE:6>EN52WA <EOR>\n";
        LintOptions withModel;
        withModel.buildModel = true;
        const auto parsed = lint(sat, withModel);
        auto names = [](const std::vector<std::pair<std::string, std::string>> &fields) {
            std::string all;
            for (const auto &f : fields) all += (all.empty() ? "" : " ") + f.first;
            return all;
        };
        CHECK(names(hiddenStationFieldsOn("2M", sat, parsed.model, {})) == "PROP_MODE SAT_NAME SAT_MODE MY_GRIDSQUARE", "a satellite's fields carried on its band only");
        CHECK(names(hiddenStationFieldsOn("20m", sat, parsed.model, {})) == "MY_GRIDSQUARE", "a satellite's fields carried on its band only");
        CHECK(names(hiddenStationFieldsOn("", sat, parsed.model, {})) == "MY_GRIDSQUARE", "a satellite's fields carried on its band only");
        CHECK(names(hiddenStationFieldsOn("20m", sat, parsed.model, {"MY_GRIDSQUARE"})) == "", "a satellite's fields carried on its band only");
    }
}

// Sample responses from the QRZ XML spec 1.34 (AA7BQ) and the HamQTH API docs (OK2CQR).
static std::map<std::string, std::string> qrzSample() {
    return {{"call", "AA7BQ"},     {"dxcc", "291"},       {"fname", "FRED L"},     {"name", "LLOYD"},
            {"addr1", "8711 E PINNACLE PEAK RD 193"},     {"addr2", "SCOTTSDALE"}, {"state", "AZ"},
            {"zip", "85255"},      {"country", "United States"},                   {"lat", "34.23456"},
            {"lon", "-112.34356"}, {"grid", "DM32af"},    {"county", "Maricopa"},  {"land", "USA"},
            {"cqzone", "3"},       {"ituzone", "2"},      {"geoloc", "user"}};
}

static std::map<std::string, std::string> hamqthSample() {
    return {{"callsign", "ok2cqr"}, {"nick", "Petr"},       {"qth", "Neratovice"},   {"country", "Czech Republic"},
            {"adif", "503"},        {"itu", "28"},          {"cq", "15"},            {"grid", "jo70gg"},
            {"adr_name", "Petr Hlozek"},                    {"adr_city", "Neratovice"}, {"latitude", "50.07"},
            {"longitude", "14.42"}, {"continent", "EU"}};
}

static void testEnrich() {
    FieldMap q = mapQrz(qrzSample());
    CHECK(q["NAME"] == "FRED L LLOYD" && q["QTH"] == "SCOTTSDALE" && q["STATE"] == "AZ" && q["CNTY"] == "AZ,Maricopa",
          "QRZ name/QTH/state/county");
    CHECK(q["GRIDSQUARE"] == "DM32af" && q["DXCC"] == "291" && q["COUNTRY"] == "UNITED STATES OF AMERICA" &&
              q["CQZ"] == "3" && q["ITUZ"] == "2",
          "QRZ grid, entity (ADIF name, not QRZ's 'land'), zones");
    CHECK(q["LAT"] == "N034 14.074" && q["LON"] == "W112 20.614", "QRZ position: %s %s", q["LAT"].c_str(), q["LON"].c_str());
    auto coarse = qrzSample();
    coarse["geoloc"] = "dxcc";
    FieldMap qc = mapQrz(coarse);
    CHECK(!qc.count("GRIDSQUARE") && !qc.count("LAT") && qc.count("STATE"), "coarse QRZ coordinates are not used");
    auto foreign = qrzSample();
    foreign["dxcc"] = "1";  // Canada: AZ is not a Canadian province
    FieldMap qf = mapQrz(foreign);
    CHECK(!qf.count("STATE") && !qf.count("CNTY") && qf["COUNTRY"] == "CANADA", "STATE checked against the entity");
    auto accent = qrzSample();
    accent["fname"] = "J\xC3\xBCRG";
    CHECK(!mapQrz(accent).count("NAME"), "non-ASCII values are dropped (ADI is ASCII)");

    FieldMap h = mapHamQth(hamqthSample());
    CHECK(h["NAME"] == "Petr Hlozek" && h["QTH"] == "Neratovice" && h["GRIDSQUARE"] == "jo70gg" && h["DXCC"] == "503" &&
              h["COUNTRY"] == "CZECH REPUBLIC" && h["CQZ"] == "15" && h["ITUZ"] == "28" && h["CONT"] == "EU",
          "HamQTH fields");
    CHECK(h["LAT"] == "N050 04.200" && h["LON"] == "E014 25.200", "HamQTH position: %s %s", h["LAT"].c_str(), h["LON"].c_str());
    CHECK(!h.count("STATE"), "no US state for a Czech station");

    CHECK(lookupCall("VE3/K1ABC/P") == "K1ABC" && lookupCall("k1abc/7") == "K1ABC" && lookupCall("K1ABC/QRP") == "K1ABC" &&
              lookupCall("W1AW") == "W1AW" && lookupCall("KH6/K1ABC") == "K1ABC",
          "base call for lookup");
    CHECK(isPortableCall("K1ABC/P") && !isPortableCall("K1ABC"), "portable calls");
    CHECK(adifLocation(-0.0001, true) == "S000 00.006" && adifLocation(12.99999999, false) == "E013 00.000",
          "location rounding: %s %s", adifLocation(-0.0001, true).c_str(), adifLocation(12.99999999, false).c_str());

    // Proposals: fill missing only; skip location away from home.
    std::string t = std::string(kHeader) +
                    "<CALL:5>AA7BQ <QSO_DATE:8>20261006 <TIME_ON:4>2300 <BAND:3>20m <MODE:3>SSB <NAME:4>Fred <EOR>\n"
                    "<CALL:7>AA7BQ/P <QSO_DATE:8>20261006 <TIME_ON:4>2310 <BAND:3>20m <MODE:3>SSB <EOR>\n"
                    "<CALL:5>AA7BQ <QSO_DATE:8>20261006 <TIME_ON:4>2320 <BAND:3>20m <MODE:3>SSB <SIG_INFO:6>K-1234 <EOR>\n";
    LintResult r = lintModel(t);
    EnrichOptions opt;
    opt.fields = {"NAME", "QTH", "STATE", "CNTY", "GRIDSQUARE", "DXCC", "COUNTRY", "CQZ", "ITUZ"};
    std::vector<EnrichChange> ch;
    for (int gi = 1; gi <= 3; ++gi) proposeChanges(t, r.model, gi, q, opt, "QRZ.com", ch);
    auto changesFor = [&](int group) {
        std::vector<std::string> v;
        for (const EnrichChange &c : ch)
            if (c.group == group) v.push_back(c.field);
        return v;
    };
    std::vector<std::string> first = changesFor(1);
    CHECK(first.size() == 8 && std::find(first.begin(), first.end(), "NAME") == first.end(),
          "record 1: missing fields only (NAME already set), got %zu", first.size());
    CHECK(changesFor(2) == std::vector<std::string>({"NAME"}), "portable call: name only");
    CHECK(changesFor(3) == std::vector<std::string>({"NAME"}), "park-to-park: name only");
    opt.proposeReplacements = true;
    std::vector<EnrichChange> ch2;
    proposeChanges(t, r.model, 1, q, opt, "QRZ.com", ch2);
    bool sawName = false;
    for (const EnrichChange &c : ch2)
        if (c.field == "NAME") sawName = c.replace && !c.accepted && c.current == "Fred";
    CHECK(sawName, "replacement offered unticked when asked for");

    // Apply: one insertion per record, lengths right, lint clean.
    std::vector<TextEdit> edits = enrichmentEdits(t, r.model, ch, LengthUnit::Bytes, true);
    CHECK(edits.size() == 3, "one edit per record, got %zu", edits.size());
    std::string out = t;
    for (auto it = edits.rbegin(); it != edits.rend(); ++it) out = applyEdit(out, *it);
    LintResult ro = lintModel(out);
    CHECK(ro.errors == 0 && ro.warnings == 0, "enriched log lints clean\n%s", dump(ro).c_str());
    CHECK(out.find("<NAME:4>Fred <QTH:10>SCOTTSDALE <STATE:2>AZ <CNTY:11>AZ,Maricopa ") != std::string::npos,
          "fields added before <EOR>:\n%s", out.c_str());
    CHECK(out.find("<CALL:7>AA7BQ/P <QSO_DATE:8>20261006 <TIME_ON:4>2310 <BAND:3>20m <MODE:3>SSB <NAME:12>FRED L LLOYD <EOR>") !=
              std::string::npos,
          "portable record got only the name");

    // Callbook codes ADIF retired become the current ones; counties take ADIF's spelling.
    auto with = [](std::map<std::string, std::string> raw, const char *dxcc, const char *state, const char *county) {
        raw["dxcc"] = dxcc, raw["state"] = state, raw["county"] = county;
        return mapQrz(raw);
    };
    CHECK(with(qrzSample(), "50", "NL", "")["STATE"] == "NLE" && with(qrzSample(), "50", "bc", "")["STATE"] == "BCN" &&
              with(qrzSample(), "263", "ZL", "")["STATE"] == "ZE" && with(qrzSample(), "50", "DF", "")["STATE"] == "CMX",
          "retired subdivision codes are replaced (NL -> NLE, BC -> BCN, ZL -> ZE, DF -> CMX)");
    CHECK(with(qrzSample(), "6", "AK", "Matanuska Susitna")["CNTY"] == "AK,Matanuska-Susitna" &&
              with(qrzSample(), "6", "AK", "valdez cordova")["CNTY"] == "AK,Valdez-Cordova",
          "Alaska counties in ADIF's spelling");
    CHECK(!with(qrzSample(), "6", "AK", "Nowhere").count("CNTY") && with(qrzSample(), "291", "TX", "Travis")["CNTY"] == "TX,Travis",
          "an Alaska county ADIF doesn't list is left out; US counties (not listed by ADIF) are kept");

    // An empty field is filled, not added a second time.
    {
        std::string e = std::string(kHeader) + "<CALL:5>XE2NK <QSO_DATE:8>20261006 <TIME_ON:4>2300 <BAND:3>20m <MODE:3>SSB "
                                               "<STATE:0> <DXCC:2>50 <EOR>\n";
        LintResult er = lintModel(e);
        EnrichOptions eo;
        eo.fields = {"STATE"};
        std::vector<EnrichChange> ec;
        proposeChanges(e, er.model, 1, with(qrzSample(), "50", "NL", ""), eo, "QRZ.com", ec);
        std::string filled = applyTextEdits(e, enrichmentEdits(e, er.model, ec, LengthUnit::Bytes, true));
        LintResult fr = lintModel(filled);
        CHECK(ec.size() == 1 && filled.find("<STATE:3>NLE <DXCC:2>50") != std::string::npos && fr.errors == 0 && fr.warnings == 0,
              "empty STATE filled in place with the current code:\n%s\n%s", filled.c_str(), dump(fr).c_str());
    }
    // A value ADIF Lint would report is never offered; judged with the record's other new values.
    {
        std::string e = std::string(kHeader) + "<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:4>2300 <BAND:3>20m <MODE:3>SSB <EOR>\n";
        LintResult er = lintModel(e);
        EnrichOptions eo;
        eo.fields = {"DXCC", "STATE", "REGION"};
        std::vector<EnrichChange> ec, rejected;
        proposeChanges(e, er.model, 1, FieldMap{{"DXCC", "291"}, {"STATE", "ZZ"}, {"REGION", "SY"}}, eo, "test", ec, &rejected);
        CHECK(ec.size() == 1 && ec[0].field == "DXCC" && rejected.size() == 2 && rejected[0].field == "STATE" &&
                  rejected[0].note.find("not one of ADIF's STATE codes for United States") != std::string::npos &&
                  rejected[1].note.find("REGION SY is within DXCC 248") != std::string::npos,
              "rejected values: %zu offered, %zu rejected (%s)", ec.size(), rejected.size(),
              rejected.empty() ? "" : rejected[0].note.c_str());
    }
}

// MARK: - Log tools

static int errorsIn(const std::string &t) {
    LintResult r = lint(t);
    return (int)r.errors;
}

static std::string valueOf(const std::string &t, int recordNo, const char *field) {
    LintResult r = lintModel(t);
    for (const Record &rec : records(t, r.model))
        if (rec.number == recordNo) return rec.get(field);
    return "?";
}

static void testToolsBasics() {
    // Dates: ADIF Date is YYYYMMDD of a real calendar date (§III.A); Time is HHMM or HHMMSS.
    long d = 0;
    CHECK(parseAdifDate("20240229", &d) && formatAdifDate(d) == "20240229", "leap day round-trips");
    CHECK(!parseAdifDate("20230229", nullptr) && !parseAdifDate("20241301", nullptr) && !parseAdifDate("2024011", nullptr),
          "impossible dates rejected");
    CHECK(parseAdifDate("19700101", &d) && d == 0, "epoch is day 0");
    int s = 0;
    CHECK(parseAdifTime("2359", &s) && s == 86340 && parseAdifTime("235959", &s) && s == 86399, "times parse");
    CHECK(!parseAdifTime("2400", nullptr) && !parseAdifTime("1260", nullptr) && !parseAdifTime("12345", nullptr),
          "bad times rejected");
    CHECK(formatAdifTime(3661, true) == "010101" && formatAdifTime(3661, false) == "0101", "time formats");
    CHECK(displayDate("20261007") == "2026-10-07" && displayTime("1405") == "14:05" && displayTime("140530") == "14:05:30",
          "display forms");

    std::string t = std::string(kHeader) +
                    "<call:4>K1AB <QSO_DATE:8>20240115 <TIME_ON:4>1830 <BAND:3>20m <MODE:3>SSB <STATION_CALLSIGN:4>W1AW "
                    "<NAME:3>Bob <EOR>\n"
                    "<CALL:4>N0CX <QSO_DATE:8>20240115 <TIME_ON:4>1840 <FREQ:5>7.074 <MODE:3>MFSK <SUBMODE:3>FT4 "
                    "<STATION_CALLSIGN:4>W1AW <EOR>\n";
    LintResult r = lintModel(t);
    std::vector<Record> recs = records(t, r.model);
    CHECK(recs.size() == 2 && recs[0].number == 1 && recs[1].number == 2, "two records");
    CHECK(recs[0].get("CALL") == "K1AB" && recs[0].get("call") == "K1AB" && recs[0].fields[0].first == "CALL",
          "names upper-cased, lookups case-insensitive");
    CHECK(effectiveMode(recs[1]) == "FT4" && effectiveBand(recs[1]) == "40m", "SUBMODE supersedes MODE; band from FREQ");
    CHECK(qsoStart(recs[1]) - qsoStart(recs[0]) == 600, "start times 10 minutes apart");

    std::vector<std::string> cols = tableColumns(recs);
    std::vector<std::string> want = {"QSO_DATE", "TIME_ON", "CALL", "BAND", "FREQ", "MODE", "SUBMODE", "NAME", "STATION_CALLSIGN"};
    CHECK(cols == want, "table columns: usual fields first, station fields last");

    std::string rep = summaryReport(t, r.model, "test.adi");
    CHECK(rep.find("Summary of test.adi") == 0, "report title");
    CHECK(rep.find("QSOs (with a CALL)    2") != std::string::npos && rep.find("Callsigns worked      2") != std::string::npos,
          "report counts:\n%s", rep.c_str());
    CHECK(rep.find("20m") != std::string::npos && rep.find("40m") != std::string::npos && rep.find("FT4") != std::string::npos,
          "report bands and modes");
    CHECK(rep.find("2024-01-15 18:30 UTC") != std::string::npos && rep.find("Station callsigns     W1AW") != std::string::npos,
          "report first QSO and station");
}

static void testBulkEdit() {
    // "Only where": every operator, and NOT.
    {
        std::string t = std::string(kHeader) +
                        "<CALL:4>K1AB <COMMENT:10>73 DE KW9D <QSO_DATE:8>20261001 <TIME_ON:4>1230 <FREQ:6>14.074 <EOR>\n"
                        "<CALL:6>K2CD/P <COMMENT:19>Thanks for the park <QSO_DATE:8>20261005 <TIME_ON:6>123045 <FREQ:5>7.074 <EOR>\n"
                        "<CALL:4>W3EF <QSO_DATE:8>20261010 <TIME_ON:4>0001 <FREQ:4>21.3 <EOR>\n";
        std::vector<Record> recs = records(t, lintModel(t).model);
        auto which = [&](RecordFilter::Kind kind, const char *field, const char *value, bool invert = false) {
            RecordFilter f;
            f.kind = kind, f.field = field, f.value = value, f.invert = invert;
            std::string out;
            for (size_t i = 0; i < recs.size(); ++i)
                if (matchesFilter(recs[i], f)) out += std::to_string(i + 1);
            return out;
        };
        CHECK(which(RecordFilter::Equals, "COMMENT", " 73 de kw9d ") == "1" && which(RecordFilter::Equals, "COMMENT", "73 DE KW9D", true) == "23",
              "is, and not is (a record without the field is 'not')");
        CHECK(which(RecordFilter::Contains, "COMMENT", "PARK") == "2" && which(RecordFilter::Contains, "COMMENT", "park", true) == "13",
              "contains, not contains");
        CHECK(which(RecordFilter::StartsWith, "COMMENT", "73") == "1" && which(RecordFilter::EndsWith, "COMMENT", "Park") == "2",
              "starts with, ends with");
        CHECK(which(RecordFilter::OneOf, "CALL", "k1ab, W3EF") == "13", "is one of");
        CHECK(which(RecordFilter::Pattern, "CALL", "*/P") == "2" && which(RecordFilter::Pattern, "CALL", "k?ab") == "1" &&
                  which(RecordFilter::Pattern, "CALL", "K*") == "12" && which(RecordFilter::Pattern, "CALL", "K1A") == "",
              "patterns match the whole value");
        CHECK(which(RecordFilter::Regex, "COMMENT", "^73\\b") == "1" && which(RecordFilter::Regex, "CALL", "/p$", true) == "13",
              "regular expressions, any case");
        CHECK(which(RecordFilter::Less, "FREQ", "10") == "2" && which(RecordFilter::Greater, "FREQ", "10") == "13",
              "numbers by value (7.074 < 10 < 14.074)");
        CHECK(which(RecordFilter::Between, "QSO_DATE", "20261002, 20261010") == "23" &&
                  which(RecordFilter::Between, "QSO_DATE", "20261010,20261002") == "23",
              "between, inclusive, either order");
        CHECK(which(RecordFilter::Less, "TIME_ON", "123030") == "13", "HHMM times compare as HHMM00");
        CHECK(which(RecordFilter::Missing, "COMMENT", "") == "3" && which(RecordFilter::Missing, "COMMENT", "", true) == "12",
              "missing, not missing");
        CHECK(which(RecordFilter::Less, "COMMENT", "z") == "12" && which(RecordFilter::Less, "COMMENT", "z", true) == "3",
              "no value never compares, so NOT includes it");
        RecordFilter bad;
        bad.kind = RecordFilter::Regex, bad.field = "COMMENT", bad.value = "(";
        CHECK(!filterProblem(bad).empty(), "a bad regular expression is reported");
        bad.kind = RecordFilter::Between, bad.value = "2026";
        CHECK(filterProblem(bad).find("two values") != std::string::npos, "between needs two values");
        bad.kind = RecordFilter::Equals, bad.value = "";
        CHECK(filterProblem(bad).empty(), "is \"\" is fine (an empty value)");
    }
    // Change case: ASCII only; Title Case for names and places.
    CHECK(changeCase("o'brien-SMITH", TextCase::Title) == "O'Brien-Smith" && changeCase("MCDONALD", TextCase::Title) == "McDonald" &&
              changeCase("JOHN SMITH III", TextCase::Title) == "John Smith III" && changeCase("DON'T  STOP", TextCase::Title) == "Don't  Stop" &&
              changeCase("123 MAIN ST", TextCase::Title) == "123 Main St" && changeCase("NEAR W1AW", TextCase::Title) == "Near W1AW" &&
              changeCase("st. louis", TextCase::Title) == "St. Louis" && changeCase("J\xC3\x9CRG", TextCase::Title) == "J\xC3\x9Crg",
          "Title Case: %s / %s / %s", changeCase("o'brien-SMITH", TextCase::Title).c_str(), changeCase("MCDONALD", TextCase::Title).c_str(),
          changeCase("st. louis", TextCase::Title).c_str());
    CHECK(changeCase("Fred Lloyd", TextCase::Upper) == "FRED LLOYD" && changeCase("FRED", TextCase::Lower) == "fred", "upper and lower");
    CHECK(fieldNameList("name, qth MY_CITY;name") == std::vector<std::string>({"NAME", "QTH", "MY_CITY"}), "field lists");
    {
        std::string t = std::string(kHeader) + "<CALL:4>K1AB <NAME:10>FRED LLOYD <QTH:10>SCOTTSDALE <EOR>\n"
                                               "<CALL:4>K2CD <NAME:4>Mary <QTH:7>boulder <EOR>\n";
        LintResult r = lintModel(t);
        BulkEdit op;
        op.action = BulkAction::Case;
        op.textCase = TextCase::Title;
        op.field = "NAME, QTH";
        ChangePlan p = planBulkEdit(t, r.model, {1, 2}, op);
        CHECK(p.changes.size() == 3 && p.records == 2 && p.changes[0].after == "Fred Lloyd" && p.changes[1].after == "Scottsdale" &&
                  p.changes[2].after == "Boulder",
              "Change case over two fields: %zu changes in %zu records", p.changes.size(), p.records);
        op.action = BulkAction::Rename;
        op.newName = "X_NAME";
        CHECK(planBulkEdit(t, r.model, {1, 2}, op).skipReason == "Rename one field at a time.", "Rename takes one field");
        op.action = BulkAction::Remove;
        CHECK(planBulkEdit(t, r.model, {1, 2}, op).changes.size() == 4, "Remove takes a list too");
    }
    std::string t = std::string(kHeader) +
                    "<CALL:4>K1AB <QSO_DATE:8>20240115 <TIME_ON:4>1830 <BAND:3>20m <MODE:3>SSB <MY_GRIDSQUARE:6>EM28ab <EOR>\n"
                    "<CALL:4>N0CX <QSO_DATE:8>20240115 <TIME_ON:4>1840 <BAND:3>20m <MODE:2>CW <EOR>\n"
                    "<CALL:4>W2XY <QSO_DATE:8>20240115 <TIME_ON:4>1850 <BAND:3>40m <MODE:2>CW <MY_GRIDSQUARE:6>EM28AB <EOR>\n";
    LintResult r = lintModel(t);
    std::vector<int> all;
    for (const Record &rec : records(t, r.model)) all.push_back(rec.group);

    // Set: change one, add one, leave the one already right alone.
    BulkEdit op;
    op.field = "my_gridsquare";
    op.value = "EM28AB";
    ChangePlan p = planBulkEdit(t, r.model, all, op);
    CHECK(p.changes.size() == 2 && p.records == 2, "set: 2 changes (%zu)", p.changes.size());
    std::string t2 = applyTextEdits(t, planEdits(t, r.model, p.changes, LengthUnit::Bytes, true));
    CHECK(errorsIn(t2) == 0, "set: result is valid");
    CHECK(valueOf(t2, 1, "MY_GRIDSQUARE") == "EM28AB" && valueOf(t2, 2, "MY_GRIDSQUARE") == "EM28AB" &&
              valueOf(t2, 3, "MY_GRIDSQUARE") == "EM28AB",
          "set: every record has the value");

    op.onlyMissing = true;
    p = planBulkEdit(t, r.model, all, op);
    CHECK(p.changes.size() == 1 && p.changes[0].kind == PlannedChange::Add && p.skipped == 2, "set only where missing");

    // Filter: only CW records.
    RecordFilter cw;
    cw.kind = RecordFilter::Equals;
    cw.field = "MODE";
    cw.value = "cw";
    std::vector<int> cwGroups;
    for (const Record &rec : records(t, r.model))
        if (matchesFilter(rec, cw)) cwGroups.push_back(rec.group);
    CHECK(cwGroups.size() == 2, "filter MODE equals cw (case-insensitive)");

    // Replace text inside values, case-insensitively.
    BulkEdit rep;
    rep.action = BulkAction::Replace;
    rep.field = "MY_GRIDSQUARE";
    rep.find = "ab";
    rep.value = "XY";
    p = planBulkEdit(t, r.model, all, rep);
    CHECK(p.changes.size() == 2 && p.changes[0].after == "EM28XY" && p.changes[1].after == "EM28XY", "replace text");

    // Remove a field everywhere.
    BulkEdit rm;
    rm.action = BulkAction::Remove;
    rm.field = "MY_GRIDSQUARE";
    p = planBulkEdit(t, r.model, all, rm);
    t2 = applyTextEdits(t, planEdits(t, r.model, p.changes, LengthUnit::Bytes, true));
    CHECK(p.changes.size() == 2 && t2.find("MY_GRIDSQUARE") == std::string::npos && errorsIn(t2) == 0, "remove field");
    CHECK(t2.find("<MODE:3>SSB <EOR>") != std::string::npos, "remove keeps one separator");

    // Rename, but not where it would duplicate a field (§IV.A.3: a field appears once per record).
    std::string t3 = std::string(kHeader) + "<CALL:4>K1AB <QSO_DATE:8>20240115 <TIME_ON:4>1830 <BAND:3>20m <MODE:2>CW "
                                            "<APP_X_GRID:4>EM28 <EOR>\n"
                                            "<CALL:4>N0CX <QSO_DATE:8>20240115 <TIME_ON:4>1840 <BAND:3>20m <MODE:2>CW "
                                            "<APP_X_GRID:4>EM29 <GRIDSQUARE:4>EM29 <EOR>\n";
    r = lintModel(t3);
    all.clear();
    for (const Record &rec : records(t3, r.model)) all.push_back(rec.group);
    BulkEdit rn;
    rn.action = BulkAction::Rename;
    rn.field = "APP_X_GRID";
    rn.newName = "gridsquare";
    p = planBulkEdit(t3, r.model, all, rn);
    CHECK(p.changes.size() == 1 && p.skipped == 1, "rename skips a record that already has the name");
    t2 = applyTextEdits(t3, planEdits(t3, r.model, p.changes, LengthUnit::Bytes, true));
    CHECK(t2.find("<GRIDSQUARE:4>EM28") != std::string::npos && errorsIn(t2) == 0, "rename keeps the length");

    BulkEdit bad;
    bad.field = "NAME";
    CHECK(planBulkEdit(t3, r.model, all, bad).changes.empty(), "set with no value does nothing");
}

static void testTimeShift() {
    std::string t = std::string(kHeader) +
                    "<CALL:4>K1AB <QSO_DATE:8>20240115 <TIME_ON:4>2330 <TIME_OFF:4>2350 <BAND:3>20m <MODE:2>CW <EOR>\n"
                    "<CALL:4>N0CX <QSO_DATE:8>20240101 <TIME_ON:6>001000 <QSO_DATE_OFF:8>20240101 <TIME_OFF:6>001500 "
                    "<BAND:3>20m <MODE:2>CW <EOR>\n"
                    "<CALL:4>W2XY <QSO_DATE:7>2024011 <TIME_ON:4>1850 <BAND:3>40m <MODE:2>CW <EOR>\n";
    LintResult r = lintModel(t);
    std::vector<int> all;
    for (const Record &rec : records(t, r.model)) all.push_back(rec.group);

    ChangePlan p = planTimeShift(t, r.model, all, 20);
    std::string t2 = applyTextEdits(t, planEdits(t, r.model, p.changes, LengthUnit::Bytes, true));
    CHECK(p.records == 2 && p.skipped == 1, "malformed date skipped (%zu, %zu)", p.records, p.skipped);
    CHECK(valueOf(t2, 1, "QSO_DATE") == "20240115" && valueOf(t2, 1, "TIME_ON") == "2350" &&
              valueOf(t2, 1, "TIME_OFF") == "0010",
          "TIME_OFF without QSO_DATE_OFF wraps past midnight (implicitly the next day)");
    CHECK(valueOf(t2, 2, "TIME_ON") == "003000" && valueOf(t2, 2, "TIME_OFF") == "003500", "HHMMSS kept");

    p = planTimeShift(t, r.model, all, -20);
    t2 = applyTextEdits(t, planEdits(t, r.model, p.changes, LengthUnit::Bytes, true));
    CHECK(valueOf(t2, 2, "QSO_DATE") == "20231231" && valueOf(t2, 2, "TIME_ON") == "235000" &&
              valueOf(t2, 2, "QSO_DATE_OFF") == "20231231" && valueOf(t2, 2, "TIME_OFF") == "235500",
          "back across New Year");
    p = planTimeShift(t, r.model, all, 5 * 60);
    t2 = applyTextEdits(t, planEdits(t, r.model, p.changes, LengthUnit::Bytes, true));
    CHECK(valueOf(t2, 1, "QSO_DATE") == "20240116" && valueOf(t2, 1, "TIME_ON") == "0430", "forward 5 hours");
    CHECK(errorsIn(t2) == errorsIn(t), "no new errors");
    CHECK(planTimeShift(t, r.model, all, 0).changes.empty(), "zero shift does nothing");
}

// US Central time in 2026 (US rule: daylight time from the second Sunday in
// March, 02:00 local, to the first Sunday in November, 02:00 local): UTC-6, and
// UTC-5 from 2026-03-08 08:00 UTC to 2026-11-01 07:00 UTC.
static long long centralOffset(long long utc) {
    long spring = 0, fall = 0;
    parseAdifDate("20260308", &spring);
    parseAdifDate("20261101", &fall);
    long long from = (long long)spring * 86400 + 8 * 3600, to = (long long)fall * 86400 + 7 * 3600;
    return utc >= from && utc < to ? -5 * 3600 : -6 * 3600;
}

static long long at(const char *date, const char *time) {
    long d = 0;
    int t = 0;
    parseAdifDate(date, &d);
    parseAdifTime(time, &t);
    return (long long)d * 86400 + t;
}

static void testTimeZones() {
    long long u = 0;
    CHECK(localToUtc(at("20261006", "1730"), centralOffset, &u) == LocalTime::Unique && u == at("20261006", "2230"),
          "CDT 17:30 is 22:30 UTC");
    CHECK(localToUtc(at("20260115", "1200"), centralOffset, &u) == LocalTime::Unique && u == at("20260115", "1800"),
          "CST 12:00 is 18:00 UTC");
    CHECK(localToUtc(at("20260308", "0230"), centralOffset, &u) == LocalTime::Skipped, "02:30 on 8 March never happened");
    CHECK(localToUtc(at("20260308", "0330"), centralOffset, &u) == LocalTime::Unique && u == at("20260308", "0830"),
          "03:30 CDT after the jump");
    CHECK(localToUtc(at("20261101", "0130"), centralOffset, &u) == LocalTime::Repeated && u == at("20261101", "0630"),
          "01:30 on 1 November happened twice; the first is CDT");
    CHECK(localToUtc(at("20261101", "0230"), centralOffset, &u) == LocalTime::Unique && u == at("20261101", "0830"),
          "02:30 CST after the fall back");
    auto india = [](long long) { return 5 * 3600 + 1800LL; };
    CHECK(localToUtc(at("20260101", "0010"), india, &u) == LocalTime::Unique && u == at("20251231", "1840"),
          "UTC+5:30 back across New Year");

    // A log written in Central time, converted to UTC; the impossible and doubled times are left alone.
    std::string t = std::string(kHeader) +
                    "<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:6>173015 <TIME_OFF:4>1745 <BAND:3>20m <MODE:2>CW <EOR>\n"
                    "<CALL:4>N0CX <QSO_DATE:8>20260308 <TIME_ON:4>0230 <BAND:3>20m <MODE:2>CW <EOR>\n"
                    "<CALL:4>W2XY <QSO_DATE:8>20261101 <TIME_ON:4>0130 <BAND:3>20m <MODE:2>CW <EOR>\n"
                    "<CALL:4>K9ZZ <QSO_DATE:8>20261231 <TIME_ON:4>2000 <BAND:3>20m <MODE:2>CW <EOR>\n";
    LintResult r = lintModel(t);
    std::vector<int> all;
    for (const Record &rec : records(t, r.model)) all.push_back(rec.group);
    ChangePlan p = planTimeShiftWith(t, r.model, all, [](long long start, long long *sec, std::string *why) {
        long long utc = 0;
        LocalTime k = localToUtc(start, centralOffset, &utc);
        if (k != LocalTime::Unique) {
            *why = k == LocalTime::Skipped ? "skipped" : "repeated";
            return false;
        }
        *sec = utc - start;
        return true;
    });
    std::string t2 = applyTextEdits(t, planEdits(t, r.model, p.changes, LengthUnit::Bytes, true));
    CHECK(p.records == 2 && p.skipped == 2, "two converted, two left alone (%zu, %zu)", p.records, p.skipped);
    CHECK(p.skipReason == "record 2 (N0CX): skipped; record 3 (W2XY): repeated", "reasons name the records: %s",
          p.skipReason.c_str());
    CHECK(valueOf(t2, 1, "TIME_ON") == "223015" && valueOf(t2, 1, "TIME_OFF") == "2245" && valueOf(t2, 4, "QSO_DATE") == "20270101" &&
              valueOf(t2, 4, "TIME_ON") == "0200",
          "CDT +5 h with seconds kept; CST +6 h into the new year");
    CHECK(valueOf(t2, 2, "TIME_ON") == "0230" && valueOf(t2, 3, "TIME_ON") == "0130", "skipped records unchanged");

    // And back: UTC to Central time.
    r = lintModel(t2);
    p = planTimeShiftWith(t2, r.model, std::vector<int>{r.model.groups[1].header ? 2 : 1}, [](long long start, long long *sec, std::string *) {
        *sec = centralOffset(start);
        return true;
    });
    std::string t3 = applyTextEdits(t2, planEdits(t2, r.model, p.changes, LengthUnit::Bytes, true));
    CHECK(valueOf(t3, 1, "TIME_ON") == "173015" && valueOf(t3, 1, "QSO_DATE") == "20261006", "UTC back to CDT: %s",
          valueOf(t3, 1, "TIME_ON").c_str());
}

static void testSortDupesMerge() {
    std::string t = std::string(kHeader) + "\n" +
                    "<CALL:4>K1AB <QSO_DATE:8>20240115 <TIME_ON:4>1850 <BAND:3>20m <MODE:2>CW <EOR>\n"
                    "<CALL:4>N0CX <QSO_DATE:8>20240115 <TIME_ON:4>1830 <BAND:3>20m <MODE:2>CW <EOR>\n"
                    "// worked twice\n"
                    "<CALL:4>W2XY <QSO_DATE:8>20240114 <TIME_ON:4>1840 <BAND:3>40m <MODE:2>CW <EOR>\n"
                    "<CALL:4>Z9ZZ <BAND:3>40m <MODE:2>CW <EOR>\n";
    LintResult r = lintModel(t);
    bool changed = false;
    std::string s = sortedByTime(t, r.model, "\n", &changed);
    CHECK(changed, "order changed");
    size_t w2 = s.find("W2XY"), n0 = s.find("N0CX"), k1 = s.find("K1AB"), z9 = s.find("Z9ZZ"), c = s.find("// worked twice");
    CHECK(w2 < n0 && n0 < k1 && k1 < z9, "by date and time, undated last:\n%s", s.c_str());
    CHECK(c != std::string::npos && c < w2 && s.find("<EOH>\n\n// worked twice\n<CALL:4>W2XY") != std::string::npos,
          "comment moves with its record:\n%s", s.c_str());
    LintResult rs = lintModel(s);
    CHECK(rs.records == 4 && rs.errors == r.errors, "same records, no new errors");
    sortedByTime(s, rs.model, "\n", &changed);
    CHECK(!changed, "already sorted");

    // Duplicates: same call, band, mode within the window; park-to-park lines for different parks are not.
    std::string d = std::string(kHeader) +
                    "<CALL:4>K1AB <QSO_DATE:8>20240115 <TIME_ON:4>1830 <BAND:3>20m <MODE:2>CW <EOR>\n"
                    "<CALL:4>k1ab <QSO_DATE:8>20240115 <TIME_ON:6>183045 <BAND:3>20M <MODE:2>CW <NAME:3>Bob <EOR>\n"
                    "<CALL:4>K1AB <QSO_DATE:8>20240115 <TIME_ON:4>1900 <BAND:3>20m <MODE:2>CW <EOR>\n"
                    "<CALL:4>N0CX <QSO_DATE:8>20240115 <TIME_ON:4>1830 <BAND:3>20m <MODE:3>SSB <SIG:4>POTA <SIG_INFO:6>K-0001 <EOR>\n"
                    "<CALL:4>N0CX <QSO_DATE:8>20240115 <TIME_ON:4>1830 <BAND:3>20m <MODE:3>SSB <SIG:4>POTA <SIG_INFO:6>K-0002 <EOR>\n"
                    "<CALL:4>W2XY <QSO_DATE:8>20240115 <TIME_ON:4>1830 <BAND:3>20m <MODE:2>CW <EOR>\n"
                    "<CALL:4>W2XY <QSO_DATE:8>20240115 <TIME_ON:4>1831 <BAND:3>20m <MODE:2>CW <QTH:3>Rye <EOR>\n";
    r = lintModel(d);
    std::vector<DupeSet> sets = findDuplicates(d, r.model, DupeOptions());
    CHECK(sets.size() == 2, "two duplicate sets (%zu)", sets.size());
    if (sets.size() == 2) {
        CHECK(recordNumber(r.model, sets[0].keep) == 2 && sets[0].remove.size() == 1 &&
                  recordNumber(r.model, sets[0].remove[0]) == 1,
              "keeps the record with more fields");
        CHECK(recordNumber(r.model, sets[1].keep) == 7 && sets[1].fill.empty(), "W2XY keeps record 7");
    }
    std::string dd = applyTextEdits(d, duplicateEdits(d, r.model, sets, true, LengthUnit::Bytes, true));
    LintResult rd = lintModel(dd);
    CHECK(rd.records == 5 && rd.errors == 0, "two records removed, still valid:\n%s", dd.c_str());
    CHECK(dd.find("<EOR>\n<EOR>") == std::string::npos && dd.find("\n\n") == std::string::npos, "no gaps left behind");

    // Fill: the kept record gains what only the removed one had.
    std::string f = std::string(kHeader) +
                    "<CALL:4>K1AB <QSO_DATE:8>20240115 <TIME_ON:4>1830 <BAND:3>20m <MODE:2>CW <NAME:3>Bob <QTH:3>Rye <EOR>\n"
                    "<CALL:4>K1AB <QSO_DATE:8>20240115 <TIME_ON:4>1831 <BAND:3>20m <MODE:2>CW <GRIDSQUARE:4>FN31 <EOR>\n";
    r = lintModel(f);
    sets = findDuplicates(f, r.model, DupeOptions());
    std::string ff = applyTextEdits(f, duplicateEdits(f, r.model, sets, true, LengthUnit::Bytes, true));
    CHECK(sets.size() == 1 && sets[0].fill.size() == 1 && valueOf(ff, 1, "GRIDSQUARE") == "FN31" &&
              lintModel(ff).records == 1 && errorsIn(ff) == 0,
          "fill missing fields:\n%s", ff.c_str());

    // Merged records: the other log's QSOs in this log's layout.
    std::string target = std::string(kHeader) +
                         "<CALL:4>K1AB\n<QSO_DATE:8>20240115\n<TIME_ON:4>1830\n<BAND:3>20m\n<MODE:2>CW\n<EOR>\n";
    std::string source = "other log\n<ADIF_VER:5>3.1.7 <USERDEF1:8:N>EPC_RANK <EOH>\n"
                         "<CALL:4>K1AB <QSO_DATE:8>20240115 <TIME_ON:4>1831 <BAND:3>20m <MODE:2>CW <EOR>\n"
                         "<CALL:4>N0CX <QSO_DATE:8>20240116 <TIME_ON:4>0100 <BAND:3>40m <MODE:3>SSB <NAME:5>José <EOR>\n"
                         "<CALL:4>N0CX <QSO_DATE:8>20240116 <TIME_ON:4>0100 <BAND:3>40m <MODE:3>SSB <EOR>\n"
                         "<EOR>\n";
    LintResult rt = lintModel(target), rsrc = lintModel(source);
    const std::vector<int> newGroups = {2};  // the first N0CX
    std::string add = mergedRecords(source, rsrc.model, newGroups, recordLayout(target, rt.model), "\n", LengthUnit::Bytes, true);
    size_t at = 0;
    std::string merged = applyTextEdits(target, {appendRecord(target, rt.model, add, "\n", &at)});
    LintResult rm = lintModel(merged);
    CHECK(rm.records == 2 && rm.fixes.empty() && add.find("<CALL:4>N0CX\n") == 0, "merged in field-per-line layout:\n%s",
          merged.c_str());
    CHECK(add.find("<NAME:5>José") != std::string::npos, "lengths in bytes");
    std::string addChars = mergedRecords(source, rsrc.model, newGroups, Layout::RecordPerLine, "\n", LengthUnit::Characters, true);
    CHECK(addChars.find("<NAME:4>José <EOR>\n") != std::string::npos, "lengths recounted in characters:\n%s", addChars.c_str());
}

static void testCsv() {
    std::vector<Record> recs(1);
    recs[0].fields = {{"CALL", "K1AB"}, {"COMMENT", "Hi, \"Bob\"\nbye"}, {"RST_SENT", "-10"}, {"NAME", "=HYPERLINK(\"x\")"},
                      {"QTH", "@home"}};
    std::string csv = toCsv(recs, {"CALL", "COMMENT", "RST_SENT", "NAME", "QTH", "GRIDSQUARE"});
    CHECK(csv == "CALL,COMMENT,RST_SENT,NAME,QTH,GRIDSQUARE\r\n"
                 "K1AB,\"Hi, \"\"Bob\"\"\nbye\",-10,\"'=HYPERLINK(\"\"x\"\")\",'@home,\r\n",
          "RFC 4180 quoting and formula guard:\n%s", csv.c_str());
}

static void testPota() {
    // ADIF 3.1.7 POTARef: xxxx-nnnnn[@yyyyyy], 1-4 character program, 4 or 5 digits, ISO 3166-2 location.
    for (const char *ok : {"K-5033", "K-10000", "VE-5082@CA-AB", "K-4562@US-CA", "US-7929", "8P-0012"})
        CHECK(isPotaRef(ok), "%s is a park", ok);
    for (const char *bad : {"US-79", "K-123456", "K5033", "-1234", "TOOLONG-1234", "K-5033@US", "K-5033@USCA12"})
        CHECK(!isPotaRef(bad), "%s is not a park", bad);

    Record r;
    r.fields = {{"MY_POTA_REF", "k-0817, K-4566@US-WY"}};
    CHECK(myParks(r) == std::vector<std::string>({"K-0817", "K-4566@US-WY"}), "MY_POTA_REF list");
    r.fields = {{"MY_SIG", "POTA"}, {"MY_SIG_INFO", "US-7929"}};
    CHECK(myParks(r) == std::vector<std::string>({"US-7929"}), "MY_SIG POTA + MY_SIG_INFO");
    r.fields = {{"MY_SIG", "SOTA"}, {"MY_SIG_INFO", "W7A/AE-001"}};
    CHECK(myParks(r).empty(), "other programs are not parks");
    r.fields = {{"MY_SIG_INFO", "US-7929"}};
    CHECK(myParks(r).size() == 1, "MY_SIG_INFO alone when it is a park reference");
    r.fields = {{"SIG", "POTA"}, {"SIG_INFO", "US-1234"}};
    CHECK(theirParks(r) == std::vector<std::string>({"US-1234"}), "park-to-park");

    // Rules: 10 QSOs in one UTC day; repeats of CALL/BAND/MODE/SIG_INFO do not count; working yourself is invalid.
    std::string t = std::string(kHeader);
    auto rec = [](const std::string &call, const char *date, const char *time, const char *band, const char *mode,
                  const std::string &extra) {
        return "<CALL:" + std::to_string(call.size()) + ">" + call + " <QSO_DATE:8>" + date + " <TIME_ON:4>" + time +
               " <BAND:3>" + band + " <MODE:" + std::to_string(std::strlen(mode)) + ">" + mode +
               " <STATION_CALLSIGN:4>KW9D <MY_SIG:4>POTA <MY_SIG_INFO:7>US-7929 " + extra + "<EOR>\n";
    };
    for (int i = 0; i < 9; ++i) t += rec("K1A" + std::string(1, (char)('A' + i)), "20261006", "2200", "20m", "SSB", "");
    t += rec("K1AA", "20261006", "2210", "20m", "SSB", "");                                   // duplicate
    t += rec("K1AA", "20261006", "2211", "40m", "SSB", "");                                   // new band: counts
    t += rec("N0CX", "20261006", "2212", "20m", "SSB", "<SIG:4>POTA <SIG_INFO:7>US-0001 ");  // park-to-park
    t += rec("N0CX", "20261006", "2213", "20m", "SSB", "<SIG:4>POTA <SIG_INFO:7>US-0002 ");  // other park: counts
    t += rec("KW9D", "20261006", "2214", "20m", "SSB", "");                                   // own call: invalid
    t += rec("W2XY", "20261007", "0005", "20m", "CW", "");                                    // next UTC day
    LintResult m = lintModel(t);
    CHECK(m.errors == 0, "fixture is valid:\n%s", dump(m).c_str());
    std::vector<Activation> acts = activations(t, m.model);
    CHECK(acts.size() == 2, "two park-days (%zu)", acts.size());
    if (acts.size() == 2) {
        const Activation &a = acts[0];
        CHECK(a.park == "US-7929" && a.date == "20261006" && a.station == "KW9D", "first activation");
        CHECK(a.qsos == 12 && a.duplicates == 1 && a.invalid == 1 && a.p2p == 2 && a.activated(),
              "counts: %zu qsos, %zu dupes, %zu invalid, %zu p2p", a.qsos, a.duplicates, a.invalid, a.p2p);
        CHECK(a.first == "220000" && a.last == "221400" && a.bands.at("40m") == 1, "times and bands");
        CHECK(acts[1].date == "20261007" && acts[1].qsos == 1 && !acts[1].activated(), "second day separate");
    }

    // Export: one file per park and day, named callsign@park-date; a two-fer gives one file per park.
    std::string two = std::string(kHeader) +
                      "<CALL:4>K1AB <QSO_DATE:8>20240115 <TIME_ON:4>1830 <BAND:3>20m <MODE:2>CW "
                      "<MY_POTA_REF:20>US-1234,K-4562@US-CA <EOR>\n";
    m = lintModel(two);
    std::vector<PotaFile> files = potaExport(two, m.model, "k0nr/p", "0.7.0", "20261007 120000", "\n", LengthUnit::Bytes,
                                             true, "20261007");
    CHECK(files.size() == 2, "two files for a two-fer (%zu)", files.size());
    if (files.size() == 2) {
        CHECK(files[0].name == "K0NR_P@K-4562-20240115-US-CA.adi" && files[1].name == "K0NR_P@US-1234-20240115.adi",
              "names: %s, %s", files[0].name.c_str(), files[1].name.c_str());
        LintResult fr = lintModel(files[1].text);
        std::vector<Record> fx = records(files[1].text, fr.model);
        CHECK(fr.errors == 0 && fx.size() == 1, "exported file is valid:\n%s%s", files[1].text.c_str(), dump(fr).c_str());
        if (fx.size() == 1) {
            CHECK(fx[0].get("MY_SIG") == "POTA" && fx[0].get("MY_SIG_INFO") == "US-1234" &&
                      fx[0].get("MY_POTA_REF") == "US-1234" && fx[0].get("STATION_CALLSIGN") == "K0NR/P",
                  "park fields and station call");
        }
        CHECK(files[0].text.find("<MY_SIG_INFO:6>K-4562") != std::string::npos &&
                  files[0].text.find("<MY_POTA_REF:12>K-4562@US-CA") != std::string::npos,
              "location stays in MY_POTA_REF");
        CHECK(!files[0].notes.empty() && files[0].notes[0].find("short of the 10") != std::string::npos, "short activation noted");
    }
}

static void testSpots() {
    CHECK(khzToMHz("14059.1") == "14.0591" && khzToMHz("14282") == "14.282" && khzToMHz("7074.0") == "7.074" &&
              khzToMHz("146520") == "146.520" && khzToMHz("x").empty() && khzToMHz("14.").empty() && khzToMHz("").empty(),
          "kHz to MHz");
    auto get = [](const std::vector<std::pair<std::string, std::string>> &v, const char *k) {
        for (const auto &p : v)
            if (p.first == k) return p.second;
        return std::string("-");
    };
    auto f = spotFields("wg0y", "14059.1", "CW", "US-12593");
    CHECK(get(f, "CALL") == "WG0Y" && get(f, "FREQ") == "14.0591" && get(f, "BAND") == "20m" && get(f, "MODE") == "CW" &&
              get(f, "SUBMODE") == "-" && get(f, "SIG") == "POTA" && get(f, "SIG_INFO") == "US-12593" &&
              get(f, "POTA_REF") == "US-12593",
          "CW spot");
    CHECK(get(spotFields("K1AB", "7185", "SSB", "US-0001"), "SUBMODE") == "LSB" &&
              get(spotFields("K1AB", "5357", "SSB", "US-0001"), "SUBMODE") == "USB" &&
              get(spotFields("K1AB", "14282", "SSB", "US-0001"), "SUBMODE") == "USB",
          "SSB sideband: LSB below 10 MHz except 60 m");
    auto ft4 = spotFields("K1AB", "14080.0", "FT4", "US-0001");
    CHECK(get(ft4, "MODE") == "MFSK" && get(ft4, "SUBMODE") == "FT4", "FT4 is MFSK/FT4");
    CHECK(get(spotFields("K1AB", "14074.0", "FT8", "US-0001"), "MODE") == "FT8", "FT8");
    auto unknown = spotFields("K1AB<x>", "abc", "", "not a park");
    CHECK(get(unknown, "CALL") == "-" && get(unknown, "FREQ") == "-" && get(unknown, "MODE") == "-" && get(unknown, "SIG") == "-",
          "bad values left out");
}

static void testWorkedBefore() {
    std::string t = std::string(kHeader) +
                    "<CALL:10>VE3/K1AB/P <QSO_DATE:8>20240115 <TIME_ON:4>1830 <BAND:3>20m <MODE:2>CW <EOR>\n";
    LintResult r = lintModel(t);
    std::vector<Contact> cs = contacts(t, r.model);
    CHECK(cs.size() == 1 && cs[0].baseCall == "K1AB" && cs[0].band == "20m", "contact with base call");
    std::vector<WorkedHit> hits = {{"a.adi", cs[0]}, {"b.adi", cs[0]}};
    hits[1].contact.date = "20240301";
    hits[1].contact.band = "40m";
    std::string s = workedSummary("k1ab", hits);
    CHECK(s.find("K1AB: 2 QSOs in 2 other logs; last 2024-03-01 18:30 on 40m CW (b.adi).") == 0 &&
              s.find("Bands: 40m, 20m.") != std::string::npos,
          "summary: %s", s.c_str());
    CHECK(workedSummary("K1AB", {}).empty(), "nothing worked");
}

// MARK: - Frequencies

static void testFrequencies() {
    CHECK(hzToMHz("14074000") == "14.074" && hzToMHz("7000000") == "7.000" && hzToMHz("144390000") == "144.390" &&
              hzToMHz("14285500") == "14.2855" && hzToMHz("1840123") == "1.840123" && hzToMHz(" 5332000\n") == "5.332",
          "Hz to MHz: %s %s", hzToMHz("14285500").c_str(), hzToMHz("1840123").c_str());
    CHECK(hzToMHz("14074000.000000") == "14.074" && hzToMHz("7074000.6") == "7.074001", "decimal Hz rounded");
    CHECK(hzToMHz("").empty() && hzToMHz("14.07x").empty() && hzToMHz("-5").empty() && hzToMHz("abc").empty() &&
              hzToMHz(".5").empty(),
          "non-numbers");
    CHECK(bandForFrequency(hzToMHz("14074000")) == "20m" && bandForFrequency(hzToMHz("50313000")) == "6m", "band from Hz");
}

// MARK: - Uploads

static void testUpload() {
    // The status fields exist in ADIF 3.1.7 with the enumerations used.
    for (UploadService s : {UploadService::QRZ, UploadService::LoTW, UploadService::ClubLog, UploadService::EQSL}) {
        UploadFields f = uploadFields(s);
        const FieldDef *st = findField(f.status), *dt = findField(f.date);
        CHECK(st && dt && st->type == DataType::Enumeration && dt->type == DataType::Date, "%s fields", f.status);
        if (st) CHECK(findEnumValue(*findEnum(st->enumeration), "Y") != nullptr, "%s has Y", f.status);
    }

    std::string t = std::string(kHeader) +
                    "<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:4>2200 <BAND:3>20m <MODE:3>SSB <STATION_CALLSIGN:4>KW9D "
                    "<QRZCOM_QSO_UPLOAD_STATUS:1>Y <QRZCOM_QSO_UPLOAD_DATE:8>20261006 <EOR>\n"
                    "<CALL:4>N0CX <QSO_DATE:8>20261006 <TIME_ON:4>2205 <BAND:3>20m <MODE:3>SSB <QRZCOM_QSO_UPLOAD_STATUS:1>N "
                    "<LOTW_QSL_SENT:1>I <EOR>\n"
                    "<CALL:4>W2XY <QSO_DATE:8>20261006 <TIME_ON:4>2210 <BAND:3>20m <MODE:3>SSB <QRZCOM_QSO_UPLOAD_STATUS:1>M "
                    "<LOTW_QSL_SENT:1>R <EOR>\n"
                    "<CALL:4>K9ZZ <QSO_DATE:8>20261006 <TIME_ON:4>2215 <FREQ:6>14.285 <EOR>\n"
                    "<CALL:4>WA1A <QSO_DATE:8>20261006 <TIME_ON:4>2220 <BAND:3>40m <MODE:2>CW <EOR>\n";
    LintResult r = lintModel(t);
    std::vector<UploadItem> q = uploadItems(t, r.model, UploadService::QRZ);
    CHECK(q.size() == 5, "5 items");
    if (q.size() == 5) {
        CHECK(q[0].done && !uploadWanted(q[0]), "Y: already uploaded");
        CHECK(q[1].skip && !uploadWanted(q[1]), "N: do not upload (ADIF QSO_Upload_Status)");
        CHECK(q[2].replace && uploadWanted(q[2]), "M: modified, sent again with REPLACE");
        CHECK(q[3].problem == "no MODE" && !uploadWanted(q[3]), "missing MODE: %s", q[3].problem.c_str());
        CHECK(uploadWanted(q[4]) && q[4].band == "40m" && q[4].mode == "CW", "new record wanted");
    }
    std::vector<UploadItem> l = uploadItems(t, r.model, UploadService::LoTW);
    CHECK(l.size() == 5 && uploadWanted(l[0]) && l[1].skip && uploadWanted(l[2]), "LoTW: I skipped, R and empty wanted");

    std::string adi = recordAdi(t, r.model, q[0].group);
    CHECK(adi == "<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:4>2200 <BAND:3>20m <MODE:3>SSB <STATION_CALLSIGN:4>KW9D <EOR>",
          "record ADI without status fields: %s", adi.c_str());
    std::string file = uploadFile(t, r.model, {q[0].group, q[4].group}, "0.7.0", "20261007 120000");
    LintResult fr = lintModel(file);
    CHECK(fr.records == 2 && fr.errors == 0 && fr.hasHeader, "upload file is valid ADIF:\n%s", file.c_str());

    CHECK(formEncode("a b&c=<d>") == "a%20b%26c%3D%3Cd%3E" && formDecode("a+b%26c%3d") == "a b&c=", "form encoding");
    std::string body = qrzInsertBody("ABCD-1234", "<CALL:4>K1AB <EOR>", true);
    CHECK(body == "KEY=ABCD-1234&ACTION=INSERT&ADIF=%3CCALL%3A4%3EK1AB%20%3CEOR%3E&OPTION=REPLACE", "QRZ body: %s", body.c_str());
    CHECK(qrzStatusBody("K") == "KEY=K&ACTION=STATUS", "QRZ status body");
    QrzReply qr = parseQrzReply("RESULT=OK&LOGID=130877&COUNT=1\n");
    CHECK(qr.ok() && qr.logid == "130877" && qr.count == "1", "QRZ OK");
    qr = parseQrzReply("RESULT=FAIL&REASON=Unable to add QSO to database: duplicate&EXTENDED=");
    CHECK(!qr.ok() && qr.duplicate() && qr.reason == "Unable to add QSO to database: duplicate", "QRZ duplicate");
    qr = parseQrzReply("RESULT=AUTH&REASON=invalid api key");
    CHECK(!qr.ok() && !qr.duplicate() && qr.result == "AUTH", "QRZ auth");
    CHECK(parseQrzReply("<html>oops</html>").result.empty(), "QRZ unreadable");

    EqslReply e = parseEqslReply("<HTML><!-- Reply form eQSL.cc ADIF Real-time Interface -->\r\n<BODY>Information: Received 120 bytes<BR>"
                                 "Result: 1 out of 1 records added<BR></BODY></HTML>");
    CHECK(e.added == 1 && e.total == 1 && e.errors.empty() && !e.duplicate && e.info.size() == 1, "eQSL added");
    e = parseEqslReply("Result: 0 out of 1 records added<BR>Warning: Y=2026 M=10 D=06 K1AB Bad record: Duplicate<BR>");
    CHECK(e.added == 0 && e.duplicate && e.warnings.size() == 1, "eQSL duplicate");
    e = parseEqslReply("Error: No match on eQSL_User/eQSL_Pswd<BR>");
    CHECK(e.added == -1 && e.errors.size() == 1 && e.errors[0] == "No match on eQSL_User/eQSL_Pswd", "eQSL error");

    CHECK(tqslExitMeaning(0).find("uploaded") != std::string::npos && tqslExitMeaning(11).find("LoTW") != std::string::npos &&
              tqslExitMeaning(42) == "TQSL exit code 42",
          "TQSL exit codes");

    // Marking: change an existing status, add the missing ones, one edit per record.
    std::vector<TextEdit> edits = markUploaded(t, r.model, {q[0].group, q[2].group, q[4].group}, UploadService::QRZ, "20261007",
                                               LengthUnit::Bytes, true);
    std::string marked = applyTextEdits(t, edits);
    LintResult mr = lintModel(marked);
    std::vector<Record> recs = records(marked, mr.model);
    CHECK(mr.errors == r.errors && recs.size() == 5, "marking keeps the log valid");
    if (recs.size() == 5) {
        CHECK(recs[0].get("QRZCOM_QSO_UPLOAD_STATUS") == "Y" && recs[0].get("QRZCOM_QSO_UPLOAD_DATE") == "20261007" &&
                  recs[2].get("QRZCOM_QSO_UPLOAD_STATUS") == "Y" && recs[4].get("QRZCOM_QSO_UPLOAD_STATUS") == "Y" &&
                  recs[4].get("QRZCOM_QSO_UPLOAD_DATE") == "20261007" && recs[1].get("QRZCOM_QSO_UPLOAD_STATUS") == "N",
              "status and date set:\n%s", marked.c_str());
    }
    // A record named twice (two QSOs sent that follow to it) is marked once: a status written twice makes the record invalid.
    std::string twice = applyTextEdits(t, markUploaded(t, r.model, {q[1].group, q[1].group}, UploadService::ClubLog, "20261007",
                                                       LengthUnit::Bytes, true));
    LintResult twr = lintModel(twice);
    size_t statuses = 0;
    for (size_t at = twice.find("CLUBLOG_QSO_UPLOAD_STATUS"); at != std::string::npos; at = twice.find("CLUBLOG_QSO_UPLOAD_STATUS", at + 1))
        ++statuses;
    CHECK(twr.errors == r.errors && statuses == 1, "a record named twice is marked once (%zu statuses, %zu errors, %zu before):\n%s", statuses,
          twr.errors, r.errors, twice.c_str());
    std::string mp = multipartBody({{"email", "a@b.c", ""}, {"file", "<EOR>", "log.adi"}}, "XyZ");
    CHECK(mp == "--XyZ\r\nContent-Disposition: form-data; name=\"email\"\r\n\r\na@b.c\r\n"
                "--XyZ\r\nContent-Disposition: form-data; name=\"file\"; filename=\"log.adi\"\r\nContent-Type: application/octet-stream"
                "\r\n\r\n<EOR>\r\n--XyZ--\r\n",
          "multipart:\n%s", mp.c_str());
}

// MARK: - Repeats, activations, upload statuses and record keys

static void testReviewFixes() {
    // New QSO's repeat rule follows POTA: another park is another contact.
    std::string d = std::string(kHeader) +
                    "<CALL:4>N0CX <QSO_DATE:8>20261006 <TIME_ON:4>2200 <BAND:3>20m <MODE:3>SSB <SUBMODE:3>USB <SIG:4>POTA "
                    "<SIG_INFO:7>US-0001 <EOR>\n"
                    "<CALL:6>K1AB/P <QSO_DATE:8>20261006 <TIME_ON:4>2205 <BAND:3>40m <MODE:2>CW <EOR>\n";
    LintResult r = lintModel(d);
    Record q;
    q.fields = {{"CALL", "N0CX"}, {"QSO_DATE", "20261006"}, {"BAND", "20m"}, {"MODE", "SSB"}, {"SIG_INFO", "US-0002"}};
    CHECK(sameContactAs(d, r.model, q).empty(), "a different park is not a repeat");
    q.fields[4].second = "US-0001";
    CHECK(sameContactAs(d, r.model, q) == std::vector<int>({1}), "the same park is");
    q.fields.pop_back();
    CHECK(sameContactAs(d, r.model, q).size() == 1, "no park given: still a repeat (MODE matches; SUBMODE only one side)");
    q.fields[3].second = "CW";
    CHECK(sameContactAs(d, r.model, q).empty(), "another mode is not");
    CHECK(timesWorkedAs(d, r.model, "K1AB") == 1 && timesWorkedAs(d, r.model, "VE3/K1AB") == 1 && timesWorkedAs(d, r.model, "W2XY") == 0,
          "portable forms count as the same station");

    // A record without a station callsign belongs to the log's usual station.
    std::string b = std::string(kHeader) +
                    "<CALL:4>K1AA <QSO_DATE:8>20261006 <TIME_ON:4>2200 <BAND:3>20m <MODE:3>SSB <STATION_CALLSIGN:4>KW9D "
                    "<MY_SIG:4>POTA <MY_SIG_INFO:7>US-7929 <EOR>\n"
                    "<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:4>2201 <BAND:3>20m <MODE:3>SSB <MY_SIG:4>POTA <MY_SIG_INFO:7>US-7929 <EOR>\n";
    r = lintModel(b);
    std::vector<Activation> acts = activations(b, r.model);
    CHECK(acts.size() == 1 && acts[0].qsos == 2 && acts[0].station == "KW9D" && acts[0].noStation == 1,
          "one activation of 2 QSOs (%zu)", acts.size());
    std::vector<PotaFile> files = potaExport(b, r.model, "", "0", "x", "\n", LengthUnit::Bytes, true, "20261007");
    CHECK(files.size() == 1 && files[0].records == 2 && files[0].text.find("<CALL:4>K1AB <QSO_DATE:8>20261006") != std::string::npos &&
              files[0].notes.size() == 2 && files[0].notes[1] == "STATION_CALLSIGN KW9D added to 1 record",
          "one file, the record given KW9D");
    // Names never clash, even when two stations map to one file name.
    std::string clash = std::string(kHeader) +
                        "<CALL:4>K1AA <QSO_DATE:8>20261006 <TIME_ON:4>2200 <BAND:3>20m <MODE:3>SSB <STATION_CALLSIGN:6>KW9D/P "
                        "<MY_SIG_INFO:7>US-7929 <EOR>\n"
                        "<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:4>2201 <BAND:3>20m <MODE:3>SSB <STATION_CALLSIGN:6>KW9D_P "
                        "<MY_SIG_INFO:7>US-7929 <EOR>\n";
    r = lintModel(clash);
    files = potaExport(clash, r.model, "", "0", "x", "\n", LengthUnit::Bytes, true, "20261007");
    CHECK(files.size() == 2 && files[0].name != files[1].name && files[1].name == "KW9D_P@US-7929-20261006-2.adi",
          "unique names: %s", files.size() == 2 ? files[1].name.c_str() : "");
    // A park listed twice is one park.
    std::string c = std::string(kHeader) + "<CALL:4>K1AA <QSO_DATE:8>20261006 <TIME_ON:4>2200 <BAND:3>20m <MODE:3>SSB "
                                           "<STATION_CALLSIGN:4>KW9D <MY_POTA_REF:15>US-1234,us-1234 <EOR>\n";
    r = lintModel(c);
    acts = activations(c, r.model);
    CHECK(acts.size() == 1 && acts[0].groups.size() == 1, "repeated park counted once");

    // Upload status: an edited QSO that was uploaded becomes M (ADIF QSO_Upload_Status).
    CHECK(isTrackingField("QSL_RCVD") && isTrackingField("lotw_qsl_sent") && isTrackingField("APP_X") &&
              isTrackingField("QRZCOM_QSO_UPLOAD_STATUS") && !isTrackingField("NAME") && !isTrackingField("QSL_VIA") &&
              !isTrackingField("GRIDSQUARE"),
          "tracking fields");
    std::string u = std::string(kHeader) +
                    "<CALL:4>K1AA <QSO_DATE:8>20261006 <TIME_ON:4>2200 <BAND:3>20m <MODE:3>SSB <QRZCOM_QSO_UPLOAD_STATUS:1>Y "
                    "<CLUBLOG_QSO_UPLOAD_STATUS:1>N <LOTW_QSL_SENT:1>Y <EOR>\n"
                    "<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:4>2201 <BAND:3>20m <MODE:3>SSB <CLUBLOG_QSO_UPLOAD_STATUS:1>Y <EOR>\n";
    r = lintModel(u);
    std::string u2 = applyTextEdits(u, markModified(u, r.model, {1, 1, 2}, LengthUnit::Bytes, true));
    CHECK(u2.find("<QRZCOM_QSO_UPLOAD_STATUS:1>M <CLUBLOG_QSO_UPLOAD_STATUS:1>N <LOTW_QSL_SENT:1>Y") != std::string::npos &&
              u2.find("<CLUBLOG_QSO_UPLOAD_STATUS:1>M <EOR>") != std::string::npos && u2.size() == u.size(),
          "Y becomes M for QRZ.com and Club Log only; N and LoTW untouched:\n%s", u2.c_str());
    // Merging: an edit overlapping one already planned is dropped.
    std::vector<TextEdit> merged = mergeEdits({{10, 20, "a"}, {30, 30, "b"}}, {{15, 16, "x"}, {20, 25, "y"}, {30, 30, "z"}, {31, 31, "w"}});
    CHECK(merged.size() == 4 && merged[1].text == "y" && merged[3].text == "w", "merge keeps only non-overlapping extras");

    // Record keys survive edits elsewhere.
    std::string k = std::string(kHeader) + "<CALL:4>K1AA <QSO_DATE:8>20261006 <TIME_ON:4>2200 <BAND:3>20m <MODE:3>SSB <EOR>\n"
                                           "<CALL:4>K1AA <QSO_DATE:8>20261006 <TIME_ON:4>2200 <BAND:3>20m <MODE:3>SSB <EOR>\n";
    r = lintModel(k);
    std::vector<std::string> keys = recordKeys(records(k, r.model));
    CHECK(keys.size() == 2 && keys[0] == "K1AA|20261006|2200|20m|SSB" && keys[1] == "K1AA|20261006|2200|20m|SSB#2", "keys");
}

// Following records by their keys from one set of rows to another (rowFollowed; rowsFollowed for many rows at once, which the Log
// Table uses for its rows shown while rows wait for an edit): the batch gives exactly the one-row answers, on keys by hand and on
// generated sets (short words that are equal to, begin or are the beginning of one another; recordKeys's own repeats; rows
// added, removed, reordered and repeated; none at all). And it stays quick: every row of 30,000 followed well within the time
// the one row at a time way takes for them (about 6 s), a generous bound.
static void testRowFollowing() {
    {
        std::vector<std::string> then = {"A|1", "A|1#2", "B|2", "B|2X", "C|3", "D|4"}, now = {"D|4", "C|3", "A|1", "A|1#2", "E|5"};
        std::vector<long> rows = {0, 1, 2, 3, 4, 5, 6, -1}, want = {-1, -1, -1, -1, 1, 0, -1, -1};
        std::vector<long> one;
        for (long r : rows) one.push_back(rowFollowed(then, r, now));
        CHECK(one == want && rowsFollowed(then, rows, now) == want, "followed by hand: repeats and a key beginning another refused");
        CHECK(rowFollowed({"C|3"}, 0, {"C|3", "C|3"}) == -1 && rowsFollowed({"C|3"}, {0}, {"C|3", "C|3"}) == std::vector<long>{-1} &&
                  rowFollowed({"C|3"}, 0, {"C|3#2", "C|3"}) == -1 && rowsFollowed({"C|3"}, {0}, {"C|3#2", "C|3"}) == std::vector<long>{-1} &&
                  rowsFollowed({}, {0}, {"A"}) == std::vector<long>{-1} && rowsFollowed({"A"}, {0}, {}) == std::vector<long>{-1} &&
                  rowsFollowed({"", "A"}, {0, 1}, {"", "A"}) == (std::vector<long>{-1, -1}) &&
                  rowsFollowed({""}, {0}, {""}) == std::vector<long>{0} && rowFollowed({""}, 0, {""}) == 0,
              "followed by hand: twice now, a repeat now, no rows, an empty key");
    }
    std::mt19937 rng(73);
    auto pick = [&](int n) { return n > 0 ? (int)(rng() % (unsigned)n) : 0; };
    size_t compared = 0, followed = 0, refused = 0, differ = 0;
    auto compare = [&](const std::vector<std::string> &then, const std::vector<std::string> &now) {
        std::vector<long> rows;
        for (long r = -1; r <= (long)then.size(); ++r) rows.push_back(r);
        for (int k = pick(4); k-- > 0;) rows.push_back(pick((int)then.size() + 1));  // some asked twice
        std::shuffle(rows.begin(), rows.end(), rng);
        std::vector<long> batch = rowsFollowed(then, rows, now);
        for (size_t i = 0; i < rows.size(); ++i) {
            long one = rowFollowed(then, rows[i], now);
            ++compared;
            ++(one >= 0 ? followed : refused);
            if (i < batch.size() && batch[i] == one) continue;
            if (++differ <= 3) {
                std::string a, b;
                for (const std::string &k : then) a += "[" + k + "]";
                for (const std::string &k : now) b += "[" + k + "]";
                std::printf("  row %ld of %s in %s: one %ld, batch %ld\n", rows[i], a.c_str(), b.c_str(), one, i < batch.size() ? batch[i] : -9);
            }
        }
        if (batch.size() != rows.size()) ++differ;
    };
    // The rows given later: those, with rows removed, added (new or a repeat of one there), reordered, or none at all.
    auto change = [&](auto now, auto made) {
        for (int c = pick(4); c-- > 0;) {
            switch (pick(4)) {
                case 0:
                    if (!now.empty()) now.erase(now.begin() + pick((int)now.size()));
                    break;
                case 1: now.insert(now.begin() + pick((int)now.size() + 1), made()); break;
                case 2: std::shuffle(now.begin(), now.end(), rng); break;
                default:
                    if (!now.empty()) {
                        auto twin = now[(size_t)pick((int)now.size())];
                        now.insert(now.begin() + pick((int)now.size() + 1), twin);
                    }
            }
        }
        if (pick(12) == 0) now.clear();
        return now;
    };
    for (int t = 0; t < 4000; ++t) {  // short words over a, b, | and #: many equal, empty, or the beginning of another
        auto word = [&]() {
            std::string w;
            for (int n = pick(5); n-- > 0;) w += "ab|#"[pick(4)];
            return w;
        };
        std::vector<std::string> then((size_t)pick(12));
        for (std::string &k : then) k = word();
        compare(then, change(then, word));
    }
    for (int t = 0; t < 600; ++t) {  // recordKeys's, from records with few calls, dates, times, bands and modes: repeats come
        auto record = [&]() {
            Record r;
            r.fields = {{"CALL", std::string("K1A") + "BC"[pick(2)]}, {"QSO_DATE", "2026100" + std::to_string(1 + pick(2))},
                        {"TIME_ON", "220" + std::to_string(pick(3))}, {"BAND", pick(2) ? "20m" : "40m"}, {"MODE", pick(2) ? "CW" : "SSB"}};
            return r;
        };
        std::vector<Record> then((size_t)pick(40));
        for (Record &r : then) r = record();
        compare(recordKeys(then), recordKeys(change(then, record)));
    }
    CHECK(differ == 0 && followed > 2000 && refused > 2000,
          "rowsFollowed answers as rowFollowed: %zu rows compared, %zu followed, %zu refused, %zu differ", compared, followed, refused, differ);

    std::vector<std::string> then;
    for (int i = 0; i < 30000; ++i) {
        char key[64];
        std::snprintf(key, sizeof key, "%c%c%d%c%c|2026%02d%02d|%04d|20m|CW", 'A' + i % 26, 'A' + i / 26 % 26, i / 676 % 10, 'A' + i / 6760 % 26,
                      'A' + i / 175760 % 26, 1 + i / 2600 % 12, 1 + i / 90 % 28, i % 1440);
        then.push_back(key);
    }
    std::vector<std::string> now = then;
    now.insert(now.begin(), "K9NEW|20261119|0000|20m|CW");
    std::vector<long> rows(then.size());
    for (size_t i = 0; i < rows.size(); ++i) rows[i] = (long)i;
    auto t0 = std::chrono::steady_clock::now();
    std::vector<long> at = rowsFollowed(then, rows, now);
    double ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count();
    bool all = at.size() == rows.size();
    for (size_t i = 0; all && i < at.size(); ++i) all = at[i] == (long)i + 1;
    CHECK(all && ms < 2000, "30,000 rows followed past a record arriving above, each to its place, in %.0f ms (bound 2,000)", ms);

    // recordsFollowed: records by place while nothing that names one changed (twins included), else by key.
    {
        auto rec = [](const char *call, const char *time, const char *name = "") {
            Record r;
            r.fields = {{"CALL", call}, {"QSO_DATE", "20261006"}, {"TIME_ON", time}, {"BAND", "20m"}, {"MODE", "CW"}};
            if (*name) r.fields.push_back({"NAME", name});
            return r;
        };
        std::vector<Record> then = {rec("K7TDX", "1000"), rec("K7AFS", "1010"), rec("K7AFS", "1010", "BOB"), rec("K7BKV", "1020")};
        std::vector<long> rows = {0, 1, 2, 3, 4, -1};
        std::vector<Record> above = then, gone = then, twin = then;
        above.insert(above.begin(), rec("K9NEW", "0900"));
        gone.erase(gone.begin());
        twin.insert(twin.begin(), rec("K7AFS", "1010", "SUE"));
        CHECK(recordsFollowed(then, rows, then) == (std::vector<long>{0, 1, 2, 3, -1, -1}) &&
                  recordsFollowed(then, rows, above) == (std::vector<long>{1, -1, -1, 4, -1, -1}) &&
                  recordsFollowed(then, rows, gone) == (std::vector<long>{-1, -1, -1, 2, -1, -1}) &&
                  recordsFollowed(then, rows, twin) == (std::vector<long>{1, -1, -1, 4, -1, -1}) &&
                  recordsFollowed({}, {0}, {}) == std::vector<long>{-1},
              "recordsFollowed: by place when nothing changed, twins too; by key once it did, twins and the gone refused");
        // sameData: a record found again after a reply is what was sent only if its data is; marks and APP_ fields aside, order aside.
        Record sent = rec("K7AFS", "1010", "BOB"), marked = sent, reordered = sent, corrected = sent, added = sent;
        marked.fields.push_back({"QRZCOM_QSO_UPLOAD_STATUS", "Y"});
        marked.fields.push_back({"APP_ADIFLINT_WRL_QSO_UPLOAD_STATUS", "Y"});
        std::reverse(reordered.fields.begin(), reordered.fields.end());
        corrected.fields.back().second = "ROBERT";
        added.fields.push_back({"COMMENT", "QRP"});
        CHECK(sameData(sent, sent) && sameData(sent, marked) && sameData(sent, reordered) && !sameData(sent, corrected) &&
                  !sameData(sent, added) && !sameData(added, sent),
              "sameData: the same with marks added or the fields in another order; not with a value corrected, or a field added or gone");
    }
}

// MARK: - Distance, country data, places, programs, file formats and imports

static std::string gCtyPath;

static void testGeo() {
    double lat = 0, lon = 0;
    CHECK(gridToLatLon("FN31", &lat, &lon) && lat == 41.5 && lon == -73.0, "FN31 centre: %f %f", lat, lon);
    CHECK(gridToLatLon("fn31pr", &lat, &lon) && std::fabs(lat - 41.729167) < 1e-5 && std::fabs(lon + 72.708333) < 1e-5,
          "FN31pr centre");
    CHECK(!gridToLatLon("ZZ99", &lat, &lon) && !gridToLatLon("FN3", &lat, &lon), "not locators");
    {
        double w, so, e, n;
        CHECK(gridBounds("FN31", &w, &so, &e, &n) && w == -74 && e == -72 && so == 41 && n == 42, "FN31 box");
        CHECK(gridBounds("FN31pr61", &w, &so, &e, &n) && std::fabs((e - w) - 2.0 / 240) < 1e-9 && std::fabs((n - so) - 1.0 / 240) < 1e-9 &&
                  gridToLatLon("FN31pr61", &lat, &lon) && std::fabs((w + e) / 2 - lon) < 1e-9 && !gridBounds("FN3", &w, &so, &e, &n),
              "an 8-character locator's box is 30\" by 15\" round its centre");
    }
    // Expected values from an independent haversine on the same centres.
    CHECK(gridDistanceKm("FN31pr", "IO91wm") == "5415" && gridDistanceKm("EM28", "DM32") == "1757" &&
              gridDistanceKm("FN31", "FN31") == "0",
          "distances: %s %s", gridDistanceKm("FN31pr", "IO91wm").c_str(), gridDistanceKm("EM28", "DM32").c_str());
    CHECK(gridDistanceText("FN31pr", "IO91wm") == "5,415 km at 52\xC2\xB0" && gridDistanceText("EM28", "DM32") == "1,757 km at 253\xC2\xB0",
          "text: %s", gridDistanceText("FN31pr", "IO91wm").c_str());
    CHECK(gridDistanceKm("", "FN31").empty(), "needs both");
}

static void testCountry() {
    std::ifstream in(gCtyPath, std::ios::binary);
    std::stringstream ss;
    ss << in.rdbuf();
    CountryTable t;
    std::string error;
    CHECK(t.load(ss.str(), &error) && t.entities() > 300, "cty.csv loads (%zu entities) %s", t.entities(), error.c_str());
    CountryInfo c;
    CHECK(t.lookup("K1AB", &c) && c.dxcc == 291 && c.cq == 5 && c.itu == 8 && c.continent == "NA", "K1AB: USA, CQ 5, ITU 8");
    CHECK(t.lookup("W0ABC", &c) && c.dxcc == 291 && c.cq == 4 && c.itu == 7, "W0: zone overrides (4)[7]");
    CHECK(t.lookup("VE3ABC", &c) && c.dxcc == 1, "VE3: Canada");
    CHECK(t.lookup("VE3/K1AB", &c) && c.dxcc == 1 && t.lookup("K1AB/VE3", &c) && c.dxcc == 1, "portable in Canada");
    CHECK(t.lookup("K1AB/P", &c) && c.dxcc == 291 && t.lookup("K1AB/4", &c) && c.dxcc == 291, "suffixes ignored");
    CHECK(t.lookup("KH6ABC", &c) && c.dxcc == 110 && t.lookup("KH6/K1AB", &c) && c.dxcc == 110, "Hawaii");
    CHECK(!t.lookup("K1AB/MM", &c) && !t.lookup("", &c), "maritime mobile and empty: no entity");
    CHECK(t.lookup("G4ABC", &c) && c.dxcc == 223 && t.lookup("EA8ABC", &c) && c.dxcc == 29, "England, Canary Islands");
    CHECK(t.lookup("IG9ABC", &c) && c.dxcc == 248 && c.cq == 33 && c.continent == "AF", "IG9: Italy for DXCC, CQ 33, Africa");
    FieldMap f = countryFields(t, "k1ab");
    CHECK(f["DXCC"] == "291" && f["COUNTRY"] == "UNITED STATES OF AMERICA" && f["CQZ"] == "5" && f["ITUZ"] == "8" && f["CONT"] == "NA",
          "fields with ADIF's entity name");
    CountryTable bad;
    CHECK(!bad.load("not,a,country,file\n", &error) && !error.empty(), "a wrong file is refused");
    // Standard time from the file's offset (hours west, as its longitudes): Japan +9, India +5:30, the US -5.
    CountryInfo ja, vu, us;
    CHECK(t.lookup("JA1XYZ", &ja) && ja.hasUtcOffset && ja.utcOffset == 9 && t.lookup("VU2ABC", &vu) && vu.utcOffset == 5.5 &&
              t.lookup("K1AB", &us) && us.utcOffset == -5,
          "UTC offsets: Japan %+.1f, India %+.1f, the US %+.1f", ja.utcOffset, vu.utcOffset, us.utcOffset);
    // The ITU Region, from where the file puts each: the three Regions' lines run between these.
    const std::pair<const char *, int> kRegions[] = {
        // KH3AB is Johnston, east of 170 W.
        {"K1AB", 2},   {"VE3ABC", 2}, {"KH6ABC", 2}, {"KL7AB", 2},  {"OX3XX", 2},  {"PY2AA", 2},  {"CE0YAA", 2}, {"KH3AB", 2},
        {"TF3AB", 1},  {"CU2AB", 1},  {"EA8ABC", 1}, {"ZS6AB", 1},  {"4X1AB", 1},  {"UA9AB", 1},  {"JT1AB", 1},  {"FR4AB", 1},
        {"EP2AB", 3},  {"JA1XYZ", 3}, {"VU2ABC", 3}, {"VK2AB", 3},  {"ZL1AB", 3},  {"KH2ZZ", 3},  {"KH8ZZ", 3},  {"FO5AB", 3},
    };
    std::string regions;
    for (const auto &[call, region] : kRegions) {
        CountryInfo e;
        const int got = t.lookup(call, &e) ? reference::ituRegion(e) : -1;
        if (got != region) regions += std::string(call) + " " + std::to_string(got) + " ";
    }
    CHECK(regions.empty(), "ITU Regions: %s", regions.c_str());
    const long long noon = 1792929600;  // 2026-10-25 12:00:00 UTC
    CHECK(localTimeText(noon, 9) == "21:00 (UTC+9)" && localTimeText(noon, 5.5) == "17:30 (UTC+5:30)" &&
              localTimeText(noon, -5) == "07:00 (UTC-5)" && localTimeText(noon, 0) == "12:00 (UTC)" &&
              localTimeText(noon - 13 * 3600, -5) == "18:00 (UTC-5)" && localTimeText(0, 9).empty(),
          "local times: %s, %s, %s", localTimeText(noon, 9).c_str(), localTimeText(noon, 5.5).c_str(), localTimeText(noon, -5).c_str());
    LookupSubject s;
    s.call = "JA1XYZ", s.name = "Taro", s.qth = "Tokyo", s.grid = "PM95", s.gridFromCallbook = true;
    s.country = "JAPAN", s.entity = &ja, s.myGrid = "EN52wa", s.now = noon;
    std::vector<LookupFact> facts = lookupFacts(s);
    std::string all;
    for (const LookupFact &fact : facts) all += fact.label + ": " + fact.value + "\n";
    CHECK(facts.size() == 5 && facts[0].value == "Taro \u00B7 Tokyo" &&
              facts[1].value == "JAPAN \u00B7 AS \u00B7 CQ 25 \u00B7 ITU 45 \u00B7 DXCC 339" &&
              facts[2].value == "PM95 (from the callbook)" && facts[3].label == "Distance" && facts[3].value.find(" at 3") != std::string::npos &&
              facts[3].value.find("(long path 1") != std::string::npos && facts[4].value == "21:00 (UTC+9)",
          "lookup facts:\n%s", all.c_str());
    s.myGrid.clear(), s.name.clear(), s.qth.clear(), s.entity = nullptr, s.country.clear(), s.grid.clear();
    CHECK(lookupFacts(s).empty(), "no facts without their data");
}

// Where the contact in New QSO is (adif_place.h): each step alone, against the next, and what makes one be passed over.
static void testContactPlace() {
    std::ifstream in(gCtyPath, std::ios::binary);
    std::stringstream ss;
    ss << in.rdbuf();
    CountryTable countries;
    countries.load(ss.str());
    PotaParks parks;
    parks.load("\"reference\",\"name\",\"active\",\"entityId\",\"locationDesc\",\"latitude\",\"longitude\",\"grid\"\n"
               "\"US-1234\",\"Test Park\",\"1\",\"291\",\"US-NJ\",\"40.7\",\"-74.4\",\"FN20tq\"\n"
               "\"US-2001\",\"Other Park\",\"1\",\"291\",\"US-NJ\",\"41.05\",\"-74.6\",\"FN21ab\"\n"
               "\"US-2005\",\"Unplaced Park\",\"1\",\"291\",\"US-NJ\",\"0\",\"0\",\"\"\n");
    CHECK(parks.size() == 3, "the park list for the places: %zu", parks.size());
    auto near = [](double a, double b) { return std::fabs(a - b) < 1e-6; };
    auto said = [](const ContactPlace &p) {
        return std::to_string((int)p.from) + " " + std::to_string(p.lat) + "," + std::to_string(p.lon) + " " + p.name +
               (p.approximate ? " about" : "");
    };

    // What each step knows, the best first: taken away one by one, the next answers.
    ContactKnown k;
    k.parks = &parks, k.countries = &countries;
    k.fields = {{"CALL", "AA7BQ"},    {"LAT", "N034 14.074"}, {"LON", "W112 20.614"}, {"GRIDSQUARE", "JO62"},
                {"SIG", "POTA"},      {"SIG_INFO", "US-2001"}, {"POTA_REF", "US-1234"}, {"WWFF_REF", ""},
                {"SOTA_REF", ""}};
    k.lookup.call = "AA7BQ", k.lookup.grid = "DM32af";
    k.spot.placed = true, k.spot.lat = 38.5, k.spot.lon = -109.5, k.spot.grid = "DM58gm";
    auto set = [&](const char *name, const char *value) {
        for (auto &f : k.fields)
            if (f.first == name) f.second = value;
    };
    ContactPlace p = contactPlace(k);
    CHECK(p.from == PlaceFrom::LatLon && near(p.lat, 34 + 14.074 / 60) && near(p.lon, -(112 + 20.614 / 60)) && !p.approximate && p.name.empty(),
          "LAT and LON first: %s", said(p).c_str());
    set("LAT", "");
    p = contactPlace(k);
    CHECK(p.from == PlaceFrom::Grid && p.lat == 52.5 && p.lon == 13 && !p.approximate && p.name == "JO62",
          "then GRIDSQUARE (LON alone says nothing): %s", said(p).c_str());
    set("GRIDSQUARE", "");
    p = contactPlace(k);
    CHECK(p.from == PlaceFrom::Reference && p.lat == 40.7 && p.lon == -74.4 && !p.approximate && p.name == "US-1234", "then the park: %s",
          said(p).c_str());
    set("POTA_REF", ""), set("SIG_INFO", "");
    p = contactPlace(k);
    CHECK(p.from == PlaceFrom::Lookup && near(p.lat, 32 + 5.5 / 24) && near(p.lon, -114 + 1.0 / 24) && !p.approximate && p.name == "DM32af",
          "then the callbook's grid: %s", said(p).c_str());
    k.lookup.grid.clear();
    p = contactPlace(k);
    CHECK(p.from == PlaceFrom::Spot && p.lat == 38.5 && p.lon == -109.5 && !p.approximate && p.name == "DM58gm", "then its spot: %s",
          said(p).c_str());
    k.spot.placed = false;
    p = contactPlace(k);
    CHECK(p.from == PlaceFrom::Country && p.approximate && p.name == "United States" && p.lat != 0 && p.lon != 0, "then its country, roughly: %s",
          said(p).c_str());
    k.countries = nullptr;
    CHECK(!contactPlace(k) && contactPlace(k).from == PlaceFrom::None, "then nowhere");
    k.countries = &countries;
    set("CALL", "QQ0QQ");
    CHECK(!contactPlace(k), "a call of no country is nowhere: %s", said(contactPlace(k)).c_str());

    // Without a call the form's own grid still places the contact; a lookup's, a spot's or a country's place is nobody's.
    k.spot.placed = true, k.lookup.grid = "DM32af", k.lookup.call.clear(), set("CALL", "  ");
    CHECK(!contactPlace(k), "no call: nowhere: %s", said(contactPlace(k)).c_str());
    set("GRIDSQUARE", "JO62");
    CHECK(contactPlace(k).from == PlaceFrom::Grid, "no call, a grid: the grid");

    // A callbook's GRIDSQUARE, LAT and LON, in their fields, are the callbook's: a park typed outranks them; so does a grid typed over them.
    ContactKnown home;
    home.parks = &parks, home.countries = &countries;
    home.fields = {{"CALL", "aa7bq"}, {"GRIDSQUARE", "DM32af"}, {"LAT", "N034 14.074"}, {"LON", "W112 20.614"}, {"SIG_INFO", ""}};
    home.lookup.call = "AA7BQ", home.lookup.filled = {{"GRIDSQUARE", "DM32af"}, {"LAT", "N034 14.074"}, {"LON", "W112 20.614"}};
    p = contactPlace(home);
    CHECK(p.from == PlaceFrom::Lookup && near(p.lat, 34 + 14.074 / 60) && p.name.empty(), "a callbook's LAT and LON are the lookup's: %s",
          said(p).c_str());
    home.fields[4].second = "US-1234";
    p = contactPlace(home);
    CHECK(p.from == PlaceFrom::Reference && p.name == "US-1234", "an activator is at the park, not at home: %s", said(p).c_str());
    home.fields[1].second = "FN31pr";
    p = contactPlace(home);
    CHECK(p.from == PlaceFrom::Grid && p.name == "FN31pr", "a grid typed over the callbook's is the operator's: %s", said(p).c_str());
    home.fields[1].second = "DM32af", home.fields[2].second = "N034 15.000";
    p = contactPlace(home);
    CHECK(p.from == PlaceFrom::LatLon && near(p.lat, 34.25), "so is a LAT typed over it: %s", said(p).c_str());
    home.fields[2].second = "N034 14.074", home.fields[4].second = "", home.fields[0].second = "DL2XYZ", home.lookup.grid = "DM32af";
    p = contactPlace(home);
    CHECK(p.from == PlaceFrom::Country && p.name == "Fed. Rep. of Germany", "another call typed over it isn't at the last one's home: %s",
          said(p).c_str());

    // References: a list's first that has a place, how logs write them, and those with none.
    ContactKnown r;
    r.parks = &parks, r.countries = &countries;
    r.fields = {{"CALL", "K3MTO"}, {"POTA_REF", "US-9999,US-2005, us-2001@US-NJ ,US-1234"}, {"SIG", ""}, {"SIG_INFO", ""}, {"WWFF_REF", "KFF-1234"},
                {"SOTA_REF", "W4G/NG-001"}};
    auto field = [&](size_t i, const char *value) { r.fields[i].second = value; };
    CHECK(contactPlace(r).name == "US-2001", "the first of several with a place: %s", said(contactPlace(r)).c_str());
    field(1, "K-1234");
    CHECK(contactPlace(r).name == "US-1234", "a number from before POTA's renaming: %s", said(contactPlace(r)).c_str());
    field(1, "US-2005");
    CHECK(contactPlace(r).from == PlaceFrom::Country, "a park the list doesn't place, a WWFF and a SOTA reference: the country: %s",
          said(contactPlace(r)).c_str());
    field(1, ""), field(3, "US-1234"), field(2, "WWFF");
    CHECK(contactPlace(r).from == PlaceFrom::Country, "SIG_INFO is another program's when SIG says so");
    field(2, "pota");
    CHECK(contactPlace(r).from == PlaceFrom::Reference, "SIG_INFO with POTA's SIG");
    field(2, "");
    CHECK(contactPlace(r).from == PlaceFrom::Reference, "SIG_INFO without a SIG");
    PotaParks none;
    r.parks = &none;
    CHECK(contactPlace(r).from == PlaceFrom::Country, "no list downloaded: the country");
    r.parks = nullptr;
    CHECK(contactPlace(r).from == PlaceFrom::Country, "no list at all: the country");

    // What LAT, LON and GRIDSQUARE hold that isn't a place: while they are typed, out of range, a placeholder.
    ContactKnown g;
    g.countries = &countries;
    g.fields = {{"CALL", "DL2XYZ"}, {"LAT", ""}, {"LON", "E013 00.000"}, {"GRIDSQUARE", "JO62"}};
    for (const char *lat : {"", "52.5", "N052 3", "N091 00.000", "N052 60.000", "E052 30.000"}) {
        g.fields[1].second = lat;
        CHECK(contactPlace(g).from == PlaceFrom::Grid, "LAT \"%s\" isn't one: the grid: %s", lat, said(contactPlace(g)).c_str());
    }
    g.fields[1].second = "N000 00.000", g.fields[2].second = "E000 00.000";
    CHECK(contactPlace(g).from == PlaceFrom::Grid, "0, 0 is a program's placeholder");
    g.fields[1].second = g.fields[2].second = "";
    for (const auto &[grid, name] : std::vector<std::pair<const char *, const char *>>{
             {"JO62q", "JO62"}, {"jo62QM", "JO62qm"}, {" JO62qm1 ", "JO62qm"}, {"JO62qm15", "JO62qm15"}, {"J", ""}, {"JO", ""}, {"JO6", ""},
             {"ZZ62", ""}, {"JJ00aa", ""}}) {
        g.fields[3].second = grid;
        p = contactPlace(g);
        CHECK(*name ? p.from == PlaceFrom::Grid && p.name == name : p.from == PlaceFrom::Country, "GRIDSQUARE \"%s\": %s", grid, said(p).c_str());
    }

    // The date line and the poles are places as any other.
    for (const auto &[lat, lon, la, lo] : std::vector<std::tuple<const char *, const char *, double, double>>{
             {"S018 00.000", "W180 00.000", -18, -180}, {"S018 00.000", "E180 00.000", -18, 180}, {"N090 00.000", "E000 00.000", 90, 0},
             {"S090 00.000", "W045 00.000", -90, -45}}) {
        g.fields[1].second = lat, g.fields[2].second = lon;
        p = contactPlace(g);
        CHECK(p.from == PlaceFrom::LatLon && p.lat == la && p.lon == lo, "LAT %s, LON %s: %s", lat, lon, said(p).c_str());
    }
}

// The least move that brings a place into the map's view (adif_viewport.h), at the same scale: nothing while it is in view; else no
// nearer place would do, by trying them all; the world's edge, the poles and the date line; the globe turned toward it.
static void testViewport() {
    const double radius = 14, margin = 48;
    auto flat = [](Projection p, double lat, double lon, double scale) {
        Viewport v;
        v.pr = Projector(p), v.scale = scale, v.width = 800, v.height = 500;
        v.pr.forward(lon, lat, &v.cx, &v.cy);
        return v;
    };
    auto at = [](const Viewport &v, double lat, double lon) {
        double x = -1, y = -1;
        return placeInView(v, lat, lon, &x, &y) ? std::pair{x, y} : std::pair{-1.0, -1.0};
    };
    auto near = [](double a, double b) { return std::fabs(a - b) < 1e-6; };
    Viewport v = flat(Projection::Equirectangular, 40, -90, 20);  // 40 by 25 degrees of the middle US
    Viewport w = broughtIn(v, 39.75, -104.96, radius, margin);
    CHECK(w.cx == v.cx && w.cy == v.cy && w.scale == v.scale, "viewport: a place in view moves nothing");
    w = broughtIn(v, 45, -70.8, radius, margin);  // 16 points past the edge's inside: not wholly in
    CHECK(near(at(v, 45, -70.8).first, 784) && w.cx == v.cx && w.cy == v.cy, "viewport: a ring 16 points from the edge is in view still");
    w = broughtIn(v, 45, -70, radius, margin);
    CHECK(near(at(w, 45, -70).first, 800 - margin) && w.cy == v.cy && w.scale == v.scale,
          "viewport: past the east edge: the map slides west by as much as brings it the margin in (to %.3f), and not up or down",
          at(w, 45, -70).first);
    w = broughtIn(v, 20, -120, radius, margin);
    CHECK(near(at(w, 20, -120).first, margin) && near(at(w, 20, -120).second, margin) && w.scale == v.scale,
          "viewport: past a corner: the margin in from both edges");

    // Under the legend (top left), or the zoom bar beside it: out from under them by the least that clears them both.
    v.covered = {{8, 300, 208, 492}, {8, 180, 48, 290}};
    double lon = -90 + (100 - 400) / 20.0, lat = 40 + (400 - 250) / 20.0;
    CHECK(!inView(v, lat, lon, radius), "viewport: under the legend isn't in view");
    auto leastBy = [&](const Viewport &from, double la, double lo, const Viewport &to) {  // no nearer place in reach would do
        const double room = margin / 2 + radius;
        const auto start = at(from, la, lo), end = at(to, la, lo);
        const double moved = std::hypot(end.first - start.first, end.second - start.second);
        double least = HUGE_VAL;
        for (double x = margin; x <= from.width - margin; x += 1)
            for (double y = margin; y <= from.height - margin; y += 1) {
                bool clear = true;
                for (const ViewRect &c : from.covered)
                    clear = clear && !(x > c.left - room && x < c.right + room && y > c.bottom - room && y < c.top + room);
                if (clear) least = std::min(least, std::hypot(x - start.first, y - start.second));
            }
        return inView(to, la, lo, radius) && moved <= least + 1e-6 && moved >= least - 1.5;
    };
    size_t tried = 0, least = 0;
    for (double x : {-900.0, -60.0, 20.0, 100.0, 190.0, 420.0, 790.0, 1500.0})
        for (double y : {-700.0, 10.0, 200.0, 280.0, 400.0, 495.0, 900.0}) {
            const double lo = -90 + (x - 400) / 20, la = 40 + (y - 250) / 20;
            if (std::fabs(la) > 70 || inView(v, la, lo, radius)) continue;
            ++tried, least += leastBy(v, la, lo, broughtIn(v, la, lo, radius, margin));
        }
    CHECK(tried > 30 && least == tried, "viewport: the least move that clears the edges and what covers them, of every one tried (%zu of %zu)", least,
          tried);

    // The world's edge: no further than a drag goes, so a place by the date line or a pole comes as near as it can, in view.
    v.covered.clear();
    for (const auto &[la, lo] : std::vector<std::pair<double, double>>{{52, 179.9}, {52, -179.9}, {89.9, 10}, {-89.9, -60}, {-77.85, 166.67}})
        for (Projection p : {Projection::Equirectangular, Projection::Mercator, Projection::EqualEarth}) {
            v = flat(p, 40, -90, 20);
            w = broughtIn(v, la, lo, radius, margin);
            double minX, minY, maxX, maxY, x = 0, y = 0;
            w.pr.bounds(&minX, &minY, &maxX, &maxY);
            const bool placed = placeInView(w, la, lo, &x, &y);
            CHECK(placed && x >= 0 && x <= 800.001 && y >= -0.001 && y <= 500.001 && w.cx - 20 >= minX - 1e-9 && w.cx + 20 <= maxX + 1e-9 &&
                      w.cy - 12.5 >= minY - 1e-9 && w.cy + 12.5 <= maxY + 1e-9 && w.scale == v.scale,
                  "viewport: %.1f, %.1f on projection %d: in view (%.1f, %.1f), the world's edge no further in than the view's", la, lo, (int)p, x,
                  y);
        }
    Viewport world;  // the whole world, with room over: it stays where it is
    world.scale = 2, world.width = 800, world.height = 500;
    w = broughtIn(world, 10, -179.9, radius, margin);
    CHECK(w.cx == world.cx && w.cy == world.cy, "viewport: a map smaller than the view doesn't slide");
    world.width = 0;
    w = broughtIn(world, 80, 300, radius, margin);
    CHECK(w.cx == world.cx && w.cy == world.cy, "viewport: no room yet (a window just made): nothing to move");

    // The globe turns the short way toward it, no further than shows it clear of the rim, the edges and the covers; the scale stays.
    auto globe = [](double lat0, double lon0, double scale) {
        Viewport g;
        g.pr = Projector(Projection::Globe, lat0, lon0), g.scale = scale, g.width = 800, g.height = 500;
        return g;
    };
    auto apart = [](double la1, double lo1, double la2, double lo2) {
        const double k = 3.14159265358979323846 / 180;
        return std::acos(std::clamp(std::sin(la1 * k) * std::sin(la2 * k) +
                                        std::cos(la1 * k) * std::cos(la2 * k) * std::cos((lo1 - lo2) * k), -1.0, 1.0)) / k;
    };
    Viewport g = globe(42, -88, 4);
    w = broughtIn(g, 51, 10, radius, margin);
    CHECK(inView(g, 51, 10, radius) && w.pr.centerLat() == 42 && w.pr.centerLon() == -88, "viewport: a place on the globe's near side turns nothing");
    for (const auto &[la, lo] : std::vector<std::pair<double, double>>{{-33.9, 151.2}, {35.7, 139.7}, {-42, 92}, {-90, 0}, {-17.8, 179.9},
                                                                       {-17.8, -179.9}}) {
        w = broughtIn(g, la, lo, radius, margin);
        const double before = apart(42, -88, la, lo), after = apart(w.pr.centerLat(), w.pr.centerLon(), la, lo),
                     turn = apart(42, -88, w.pr.centerLat(), w.pr.centerLon());
        const auto p = at(w, la, lo);
        // byEdge: the south pole, which stops low in the view, at the margin
        const bool byRim = std::fabs(after - 78) < 0.01, byEdge = after < 78 && std::fabs(p.second - margin) < 0.01;
        CHECK(inView(w, la, lo, radius) && (byRim || byEdge) && std::fabs(turn + after - before) < 0.01 && w.scale == g.scale,
              "viewport: the globe turns toward %.1f, %.1f the short way (%.2f of %.2f degrees), until it is clear of the rim (%.2f from the middle) or "
              "the view's edge (%.1f)",
              la, lo, turn, before, after, p.second);
    }
    g = globe(42, -88, 40);  // close in: the view is 20 by 12 degrees of it
    g.covered = {{8, 300, 208, 492}};
    w = broughtIn(g, 60, -130, radius, margin);
    const auto p = at(w, 60, -130);
    CHECK(inView(w, 60, -130, radius) && p.first >= margin - 1e-3 && p.second <= 500 - margin + 1e-3 &&
              (std::fabs(p.first - margin) < 0.1 || std::fabs(p.second - (500 - margin)) < 0.1 || std::fabs(p.first - 208 - 38) < 0.1 ||
               std::fabs(p.second - 300 + 38) < 0.1),
          "viewport: the globe close in: turned until it is just clear of an edge or the legend (%.1f, %.1f)", p.first, p.second);
}

static void testPrograms() {
    auto rec = [](const std::string &call, const char *date, const char *band, const char *extra) {
        return "<CALL:" + std::to_string(call.size()) + ">" + call + " <QSO_DATE:8>" + date + " <TIME_ON:4>1200 <BAND:" +
               std::to_string(std::strlen(band)) + ">" + band + " <MODE:2>CW <STATION_CALLSIGN:4>KW9D " + extra + "<EOR>\n";
    };
    // WWFF: 44 over two days; the same call again the next day counts.
    std::string w = std::string(kHeader);
    for (int i = 0; i < 30; ++i) w += rec("K1A" + std::to_string(i), "20261006", "20m", "<MY_WWFF_REF:8>KFF-1234 ");
    for (int i = 0; i < 14; ++i) w += rec("K1A" + std::to_string(i), "20261007", "20m", "<MY_SIG:4>WWFF <MY_SIG_INFO:8>KFF-1234 ");
    w += rec("K1A0", "20261007", "20m", "<MY_WWFF_REF:8>KFF-1234 ");  // a repeat the same day
    LintResult r = lintModel(w);
    std::vector<Activation> a = programActivations(w, r.model, Program::WWFF);
    CHECK(a.size() == 1 && a[0].qsos == 44 && a[0].duplicates == 1 && a[0].activated() && a[0].date == "20261006" &&
              a[0].lastDate == "20261007",
          "WWFF: 44 QSOs over two days (%zu, %zu)", a.size(), a.empty() ? 0 : a[0].qsos);
    std::vector<PotaFile> files =
        programExport(Program::WWFF, w, r.model, "", "0", "20261008 000000", "\n", LengthUnit::Bytes, true, "20261008");
    // One log per activation, its consecutive days joined and named for the first (wwff.co FAQ).
    CHECK(files.size() == 1 && files[0].name == "KW9D @ KFF-1234 20261006.adi" && files[0].records == 45 &&
              files[0].qsos == 44 && files[0].text.find("on 2026-10-06 to 2026-10-07 UTC") != std::string::npos,
          "WWFF: one file for the two-day activation: %s (%zu records)", files.empty() ? "" : files[0].name.c_str(),
          files.empty() ? 0 : files[0].records);
    if (files.size() == 1) {
        LintResult fr = lintModel(files[0].text);
        CHECK(fr.errors == 0 && files[0].text.find("<MY_WWFF_REF:8>KFF-1234 <EOR>") != std::string::npos,
              "MY_WWFF_REF added where only MY_SIG_INFO had it:\n%s%s", files[0].text.substr(0, 400).c_str(), dump(fr).c_str());
    }
    // Days with a gap are separate activations; '/' in the call becomes '-'.
    std::string w2 = std::string(kHeader) + rec("K1AA", "20261006", "20m", "<MY_WWFF_REF:8>KFF-1234 ") +
                     rec("K1AB", "20261009", "20m", "<MY_WWFF_REF:8>KFF-1234 ");
    for (size_t at; (at = w2.find("<STATION_CALLSIGN:4>KW9D ")) != std::string::npos;)
        w2.replace(at, 25, "<STATION_CALLSIGN:6>KW9D/P ");
    r = lintModel(w2);
    files = programExport(Program::WWFF, w2, r.model, "", "0", "20261010 000000", "\n", LengthUnit::Bytes, true, "20261010");
    CHECK(files.size() == 2 && files[0].name == "KW9D-P @ KFF-1234 20261006.adi" && files[1].name == "KW9D-P @ KFF-1234 20261009.adi",
          "WWFF: separate days apart, '/' as '-': %s", files.empty() ? "" : files[0].name.c_str());
    // SOTA: different stations; 4 for the points.
    std::string s = std::string(kHeader) + rec("K1AA", "20261006", "20m", "<MY_SOTA_REF:9>W7A/AE-001 ") +
                    rec("K1AA", "20261006", "40m", "<MY_SOTA_REF:9>W7A/AE-001 ") + rec("K1AB", "20261006", "20m", "<MY_SOTA_REF:9>W7A/AE-001 ") +
                    rec("K1AC", "20261006", "20m", "<MY_SOTA_REF:9>W7A/AE-001 ") + rec("KW9D", "20261006", "20m", "<MY_SOTA_REF:9>W7A/AE-001 ");
    r = lintModel(s);
    a = programActivations(s, r.model, Program::SOTA);
    CHECK(a.size() == 1 && a[0].qsos == 3 && a[0].duplicates == 1 && a[0].invalid == 1 && !a[0].activated() && a[0].needed == 4,
          "SOTA: 3 stations (another band is the same station), own call invalid");
    files = programExport(Program::SOTA, s, r.model, "", "0", "x", "\n", LengthUnit::Bytes, true, "20261008");
    CHECK(files.size() == 1 && files[0].name == "KW9D_W7A-AE-001_20261006.adi" && !files[0].notes.empty() &&
              files[0].notes[0] == "3 stations: 1 more for the summit's points",
          "SOTA file: %s", files.empty() ? "" : files[0].name.c_str());

    auto get = [](const std::vector<std::pair<std::string, std::string>> &v, const char *k) {
        for (const auto &p : v)
            if (p.first == k) return p.second;
        return std::string("-");
    };
    auto wf = programSpotFields(Program::WWFF, "K3MTO", "144025", "CW", "kff-5255");
    CHECK(get(wf, "SIG") == "WWFF" && get(wf, "WWFF_REF") == "KFF-5255" && get(wf, "POTA_REF") == "-" && get(wf, "BAND") == "2m",
          "WWFF spot fields");

    // Hunting history across logs.
    std::string h = std::string(kHeader) + rec("N0CX", "20261001", "20m", "<SIG:4>POTA <SIG_INFO:7>US-1234 ") +
                    rec("N0CY", "20261003", "20m", "<POTA_REF:13>US-1234@US-KS ") + rec("K3MTO", "20261004", "2m", "<WWFF_REF:8>KFF-5255 ");
    r = lintModel(h);
    std::vector<WorkedHit> hits;
    for (const Contact &c : contacts(h, r.model)) hits.push_back({"a.adi", c});
    CHECK(hits.size() == 3 && hits[1].contact.theirRefs == std::vector<std::string>({"US-1234@US-KS"}), "contacts keep references");
    ReferenceHistory rh = referenceHistory("us-1234", hits);
    CHECK(rh.qsos == 2 && rh.lastDate == "20261003", "US-1234 worked twice (location ignored)");
    CHECK(referenceSummary("US-1234", rh) == "US-1234: worked 2 times before, last 2026-10-03 (a.adi)" &&
              referenceSummary("US-9999", referenceHistory("US-9999", hits)) == "US-9999: a new park!" &&
              referenceSummary("KFF-5255", referenceHistory("KFF-5255", hits)).find("worked 1 time") != std::string::npos,
          "summaries");
    // A WWFF reference also has the shape of a POTA park: it is called a reference.
    CHECK(referenceSummary("KFF-9999", referenceHistory("KFF-9999", hits)) == "KFF-9999: a new reference!" &&
              referenceSummary("W7A/AE-001", referenceHistory("W7A/AE-001", hits)) == "W7A/AE-001: a new summit!",
          "WWFF and SOTA kinds");
}

static void testFormats() {
    std::string csv = "\xEF\xBB\xBF" "Callsign,Date,UTC,Freq (kHz),Mode,RST Sent,RST Rcvd,Park,Notes,Weird\r\n"
                      "k1ab,2026-10-06,22:30,14285,ssb,59,57,us-1234,\"Hi, there\",x\r\n"
                      "N0CX,10/06/26,2231,7074,FT8,-10,'-05,,'=SUM(A1),\r\n"
                      "\r\n";
    CsvImport ci = importCsv(csv);
    CHECK(ci.records.size() == 2, "two data rows (%zu)", ci.records.size());
    std::vector<std::pair<std::string, std::string>> wantCols = {
        {"Callsign", "CALL"}, {"Date", "QSO_DATE"}, {"UTC", "TIME_ON"},   {"Freq (kHz)", "FREQ"},  {"Mode", "MODE"},
        {"RST Sent", "RST_SENT"}, {"RST Rcvd", "RST_RCVD"}, {"Park", "POTA_REF"}, {"Notes", "COMMENT"}, {"Weird", ""}};
    CHECK(ci.columns == wantCols, "column mapping");
    if (ci.records.size() == 2) {
        Record a;
        a.fields = ci.records[0];
        CHECK(a.get("CALL") == "K1AB" && a.get("QSO_DATE") == "20261006" && a.get("TIME_ON") == "2230" && a.get("FREQ") == "14.285" &&
                  a.get("MODE") == "SSB" && a.get("POTA_REF") == "US-1234" && a.get("COMMENT") == "Hi, there",
              "row 2 converted");
        Record b;
        b.fields = ci.records[1];
        CHECK(b.get("QSO_DATE") == "10/06/26" && b.get("FREQ") == "7.074" && b.get("RST_SENT") == "-10" && b.get("RST_RCVD") == "-05" &&
                  b.get("COMMENT") == "=SUM(A1)",
              "row 3: ambiguous date kept as written; formula guard undone");
    }
    CHECK(ci.notes.size() == 1 && ci.notes[0] == "row 3: date \"10/06/26\" not understood (use YYYY-MM-DD)", "note: %s",
          ci.notes.empty() ? "" : ci.notes[0].c_str());
    // Our own CSV export comes back unchanged.
    std::vector<Record> recs(1);
    recs[0].fields = {{"CALL", "K1AB"}, {"QSO_DATE", "20261006"}, {"TIME_ON", "223000"}, {"RST_SENT", "-10"}, {"NAME", "=X"}};
    CsvImport back = importCsv(toCsv(recs, {"CALL", "QSO_DATE", "TIME_ON", "RST_SENT", "NAME"}));
    CHECK(back.records.size() == 1 && back.records[0] == recs[0].fields, "CSV round trip");

    // Cabrillo.
    std::vector<Record> c(4);
    c[0].fields = {{"CALL", "W1AW"}, {"QSO_DATE", "20261006"}, {"TIME_ON", "223015"}, {"FREQ", "14.0255"}, {"MODE", "CW"},
                   {"RST_SENT", "599"}, {"RST_RCVD", "599"}, {"STX", "1"}, {"SRX_STRING", "CT"}, {"STATION_CALLSIGN", "KW9D"}};
    c[1].fields = {{"CALL", "K1AB"}, {"QSO_DATE", "20261006"}, {"TIME_ON", "2231"}, {"BAND", "2m"}, {"MODE", "SSB"}, {"SUBMODE", "USB"}};
    c[2].fields = {{"CALL", "N0CX"}, {"QSO_DATE", "20261006"}, {"TIME_ON", "2232"}, {"BAND", "40m"}, {"MODE", "FT8"}};
    c[3].fields = {{"CALL", "BAD"}};
    CabrilloOptions o;
    o.contest = "arrl-ss cw!";
    o.callsign = "kw9d";
    o.createdBy = "ADIF Lint 0.8.0";
    CabrilloLog cl = toCabrillo(c, o);
    CHECK(cl.text.find("START-OF-LOG: 3.0\nCONTEST: ARRL-SSCW\nCALLSIGN: KW9D\nCREATED-BY: ADIF Lint 0.8.0\n") == 0,
          "header:\n%s", cl.text.c_str());
    CHECK(cl.text.find("QSO: 14026 CW 2026-10-06 2230 KW9D          599 1      W1AW          599 CT\n") != std::string::npos,
          "HF line in kHz:\n%s", cl.text.c_str());
    CHECK(cl.text.find("QSO:   144 PH 2026-10-06 2231 KW9D            - -      K1AB            - -\n") != std::string::npos &&
              cl.text.find("QSO:  7000 DG 2026-10-06 2232") != std::string::npos,
          "VHF band, PH, DG, missing parts as -:\n%s", cl.text.c_str());
    CHECK(cl.qsos == 3 && cl.incomplete == 2 && cl.skipped == 1 && cl.text.substr(cl.text.size() - 12) == "END-OF-LOG:\n",
          "counts and end");

    // Reading Cabrillo: the sponsors' own example lines (cqww.com, cqwpx.com, arrl.org's tutorial, ncjweb.com's NAQP template).
    auto readOne = [](const std::string &contest, const std::string &line) {
        CabrilloImport ci = fromCabrillo("START-OF-LOG: 3.0\r\nCONTEST: " + contest + "\r\n" + line + "\r\nEND-OF-LOG:\r\n");
        std::string got;
        for (const Record &r : ci.records)
            for (const auto &[k, v] : r.fields) got += (got.empty() ? "" : " ") + k + "=" + v;
        for (const std::string &n : ci.notes) got += " NOTE " + n;
        return got;
    };
    std::string got = readOne("CQ-WW-SSB", "QSO:  3799 PH 2000-11-26 0711 N6TW          59  03     JT1Z          59  23     0");
    CHECK(got == "CALL=JT1Z QSO_DATE=20001126 TIME_ON=0711 BAND=80m FREQ=3.799 MODE=SSB STATION_CALLSIGN=N6TW CONTEST_ID=CQ-WW-SSB "
                 "RST_SENT=59 STX_STRING=03 RST_RCVD=59 SRX_STRING=23",
          "CQ WW: report and zone, the transmitter left out: %s", got.c_str());
    got = readOne("CQ-WPX-CW", "QSO: 7005 CW 2009-05-30 0002 AA1ZZZ 599 1 S50A 599 4");
    CHECK(got == "CALL=S50A QSO_DATE=20090530 TIME_ON=0002 BAND=40m FREQ=7.005 MODE=CW STATION_CALLSIGN=AA1ZZZ CONTEST_ID=CQ-WPX-CW "
                 "RST_SENT=599 STX=1 RST_RCVD=599 SRX=4",
          "CQ WPX: report and serial, unaligned: %s", got.c_str());
    got = readOne("ARRL-SS-CW", "QSO: 14000 CW 2009-11-07 2100 W1AW          1 M 38 CT K8MM        1 Q 92 MI");
    CHECK(got == "CALL=K8MM QSO_DATE=20091107 TIME_ON=2100 BAND=20m MODE=CW STATION_CALLSIGN=W1AW CONTEST_ID=ARRL-SS-CW "
                 "STX=1 STX_STRING=M 38 CT SRX=1 SRX_STRING=Q 92 MI",
          "Sweepstakes: the band, not a frequency; serial, then precedence, check and section: %s", got.c_str());
    got = readOne("NAQP-CW", "QSO: 28048 CW 2014-01-11 1800 N5KO            TREY       CA  N4PN            PAUL       GA");
    CHECK(got == "CALL=N4PN QSO_DATE=20140111 TIME_ON=1800 BAND=10m FREQ=28.048 MODE=CW STATION_CALLSIGN=N5KO CONTEST_ID=NAQP-CW "
                 "STX_STRING=TREY CA SRX_STRING=PAUL GA",
          "NAQP: name and location, no report: %s", got.c_str());
    got = readOne("MY-VHF", "QSO:   144 FM 2026-10-06 2230 KW9D 59 12 K1AB 59 7");
    CHECK(got == "CALL=K1AB QSO_DATE=20261006 TIME_ON=2230 BAND=2m MODE=FM STATION_CALLSIGN=KW9D CONTEST_ID=MY-VHF RST_SENT=59 STX=12 "
                 "RST_RCVD=59 SRX=7",
          "a contest not known: a report where it looks like one, then a number: %s", got.c_str());
    got = readOne("", "QSO: 14025 CW 2026-10-06 2232 KW9D 599 1 2 K1AB 599");
    CHECK(got == " NOTE line 3: 2 isn't a call sign where the call worked should be", "exchanges of different lengths: %s", got.c_str());
    CabrilloImport mixed = fromCabrillo("\xEF\xBB\xBF\nSTART-OF-LOG: 2.0\nCALLSIGN: KW9D\nQSO: 1.2G DG 2026-10-06 2231 KW9D - K1AB -\n"
                                        "X-QSO: 14025 CW 2026-10-06 2233 KW9D 599 1 W2XY 599 3\n"
                                        "QSO: 14025 XX 2026-10-06 2234 KW9D 599 K1AB 599\n"
                                        "QSO: 14025 CW 26-10-06 2234 KW9D 599 K1AB 599\nQSO: 5 CW 2026-10-06 2234 KW9D 599 K1AB 599\n"
                                        "END-OF-LOG:\nQSO: 14025 CW 2026-10-06 2235 KW9D 599 K9ZZ 599\n");
    CHECK(isCabrillo("\xEF\xBB\xBF\n  start-of-log: 3.0\n") && !isCabrillo("<ADIF_VER:5>3.1.8 START-OF-LOG:") && mixed.callsign == "KW9D" &&
              mixed.records.size() == 1 && mixed.digital == 1 && mixed.ignored == 1 && mixed.records[0].get("BAND") == "23cm" &&
              mixed.records[0].get("MODE").empty() && !mixed.records[0].has("RST_SENT") && mixed.notes.size() == 3,
          "version 2, DG without a MODE, X-QSO left out, a bad mode, date and band noted, nothing after END-OF-LOG (%zu records, %zu "
          "notes: %s)",
          mixed.records.size(), mixed.notes.size(), mixed.notes.empty() ? "" : mixed.notes.back().c_str());
    // What toCabrillo writes reads back.
    CabrilloImport back2 = fromCabrillo(cl.text);
    CHECK(back2.records.size() == 3 && back2.records[0].get("CALL") == "W1AW" && back2.records[0].get("FREQ") == "14.026" &&
              back2.records[0].get("RST_SENT") == "599" && back2.records[0].get("STX") == "1" &&
              back2.records[0].get("SRX_STRING") == "CT" &&
              back2.records[1].get("BAND") == "2m" && back2.records[1].get("MODE") == "SSB" && back2.records[2].get("MODE").empty(),
          "toCabrillo's log reads back (%zu records)", back2.records.size());

    // KML 2.2: a Point's coordinates are longitude, latitude; a colour is aabbggrr; Feature's elements in the schema's order.
    Record k1, k2;
    k1.fields = {{"CALL", "K1AB&CO"}, {"QSO_DATE", "20261006"}, {"TIME_ON", "223015"}, {"BAND", "20m"},
                 {"MODE", "SSB"},          {"SUBMODE", "USB"}};
    k2.fields = {{"CALL", "DL1ABC"}, {"QSO_DATE", "20261007"}, {"MODE", "FT8"}};
    KmlPlacemark m1 = kmlPlacemark(k1, 42.25, -71.5, false, true), m2 = kmlPlacemark(k2, 51.0, 10.0, true, false);
    CHECK(m1.when == "2026-10-06T22:30:15Z" && m1.description == "2026-10-06 22:30 UTC \u00b7 20m USB \u00b7 Confirmed",
          "placemark 1: %s | %s", m1.when.c_str(), m1.description.c_str());
    CHECK(m2.when == "2026-10-07" && m2.description == "2026-10-07 \u00b7 FT8 \u00b7 Not confirmed \u00b7 Placed by its country only",
          "placemark 2: %s | %s", m2.when.c_str(), m2.description.c_str());
    std::string kml = toKml({m1, m2}, "Field <Day>");
    CHECK(kml.rfind("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<kml xmlns=\"http://www.opengis.net/kml/2.2\">\n  <Document>\n"
                    "    <name>Field &lt;Day&gt;</name>\n",
                    0) == 0 &&
              kml.find("<Style id=\"confirmed\"><IconStyle><color>ff00b400</color></IconStyle></Style>") != std::string::npos,
          "KML head:\n%s", kml.c_str());
    CHECK(kml.find("    <Placemark>\n      <name>K1AB&amp;CO</name>\n      <description>2026-10-06 22:30 UTC \u00b7 20m USB \u00b7 "
                   "Confirmed</description>\n      <TimeStamp><when>2026-10-06T22:30:15Z</when></TimeStamp>\n"
                   "      <styleUrl>#confirmed</styleUrl>\n      <Point><coordinates>-71.500000,42.250000</coordinates></Point>\n") !=
                  std::string::npos &&
              kml.find("<styleUrl>#worked</styleUrl>\n      <Point><coordinates>10.000000,51.000000</coordinates>") != std::string::npos &&
              kml.substr(kml.size() - 21) == "  </Document>\n</kml>\n",
          "KML placemarks:\n%s", kml.c_str());
    KmlPlacemark html;
    html.name = "K1AB";
    html.description = "<b>R&D</b>";
    CHECK(toKml({html}, "x").find("<description>&amp;lt;b&amp;gt;R&amp;amp;D&amp;lt;/b&amp;gt;</description>") != std::string::npos,
          "a description shows as written in Google Earth, which reads it as HTML");
}

static void testGridEdits() {
    CHECK(cellValue("QSO_DATE", "2026-10-06") == "20261006" && cellValue("QSO_DATE", "2026/10/06") == "20261006" &&
              cellValue("TIME_ON", "22:30") == "2230" && cellValue("TIME_ON", " 22:30:15 ") == "223015" &&
              cellValue("QSO_DATE", "6 Oct") == "6 Oct" && cellValue("CALL", " K1AB ") == "K1AB" && cellValue("NAME", "a-b") == "a-b",
          "cell values");
    std::string t = std::string(kHeader) +
                    "<CALL:4>K1AA <QSO_DATE:8>20261006 <TIME_ON:4>2230 <BAND:3>20m <MODE:2>CW <EOR>\n"
                    "<CALL:4>K1BB\n<QSO_DATE:8>20261006\n<TIME_ON:4>2231\n<BAND:3>40m\n<MODE:3>SSB\n<EOR>\n"
                    "<CALL:4>K1CC <QSO_DATE:8>20261006 <TIME_ON:4>2232 <BAND:3>20m <MODE:2>CW <EOR>\n";
    LintResult r = lintModel(t);
    auto group = [&](int record) {
        int n = 0;
        for (size_t i = 0; i < r.model.groups.size(); ++i)
            if (!r.model.groups[i].header && ++n == record) return (int)i;
        return -1;
    };
    std::vector<CellChange> ch = {{group(1), "MODE", "SSB"},     {group(1), "RST_SENT", "59"}, {group(1), "RST_RCVD", "57"},
                                  {group(1), "MODE", "FT8"},     {group(2), "BAND", ""},       {group(2), "FREQ", "7.074"},
                                  {group(3), "CALL", "K1CC/P"},  {group(3), "COMMENT", ""}};
    std::string out = applyTextEdits(t, cellEdits(t, r.model, ch, LengthUnit::Bytes, true));
    CHECK(out.find("<CALL:4>K1AA <QSO_DATE:8>20261006 <TIME_ON:4>2230 <BAND:3>20m <MODE:3>FT8 <RST_SENT:2>59 <RST_RCVD:2>57 <EOR>") !=
                  std::string::npos &&
              out.find("<CALL:4>K1BB\n<QSO_DATE:8>20261006\n<TIME_ON:4>2231\n<MODE:3>SSB\n<FREQ:5>7.074\n<EOR>") != std::string::npos &&
              out.find("<CALL:6>K1CC/P <QSO_DATE:8>20261006") != std::string::npos && lint(out).errors == 0,
          "set, last change wins, remove, add in the record's layout, nothing for an absent empty field:\n%s", out.c_str());
    CHECK(cellEdits(t, r.model, {{group(1), "CALL", "K1AA"}}, LengthUnit::Bytes, true).empty(), "an unchanged value makes no edit");
    std::string del = applyTextEdits(t, removeRecordsEdits(t, r.model, {group(2), group(3)}));
    CHECK(del == std::string(kHeader) + "<CALL:4>K1AA <QSO_DATE:8>20261006 <TIME_ON:4>2230 <BAND:3>20m <MODE:2>CW <EOR>\n",
          "records 2 and 3 removed with their blank runs:\n[%s]", del.c_str());
    std::string mid = applyTextEdits(t, removeRecordsEdits(t, r.model, {group(2)}));
    CHECK(mid.find("<EOR>\n<CALL:4>K1CC") != std::string::npos && mid.find("K1BB") == std::string::npos, "a middle record removed");
    std::string tsv = toTsv({{"CALL", "NAME", "COMMENT"}, {"K1AA", "Bob \"Rob\" Smith", "line1\r\nline2"}, {"K1BB", "a\tb", ""}});
    CHECK(tsv == "CALL\tNAME\tCOMMENT\r\nK1AA\t\"Bob \"\"Rob\"\" Smith\"\t\"line1\r\nline2\"\r\nK1BB\t\"a\tb\"\t\r\n", "TSV:\n%s", tsv.c_str());
    std::vector<std::vector<std::string>> back = parseCsv(tsv);
    CHECK(back.size() == 3 && back[1][1] == "Bob \"Rob\" Smith" && back[1][2] == "line1\r\nline2" && back[2][1] == "a\tb",
          "TSV reads back with the CSV parser");
}

static void testOrganize() {
    // Comparisons: bands by frequency, times with or without seconds or colons, numbers by value, calls naturally.
    CHECK(compareFieldValues("BAND", "160m", "20m") < 0 && compareFieldValues("BAND", "2m", "70cm") < 0 &&
              compareFieldValues("band", "20M", "20m") == 0 && compareFieldValues("BAND", "20m", "xyz") < 0,
          "bands by frequency");
    CHECK(compareFieldValues("TIME_ON", "2230", "223015") < 0 && compareFieldValues("TIME_ON", "22:30", "2230") == 0 &&
              compareFieldValues("QSO_DATE", "2026-10-06", "20261005") > 0,
          "times and dates");
    CHECK(compareFieldValues("FREQ", "7.074", "14.074") < 0 && compareFieldValues("DISTANCE", "900", "1200") < 0 &&
              compareFieldValues("CALL", "K2AB", "K10AB") < 0 && compareFieldValues("CALL", "k1ab", "K1AB") == 0,
          "numbers and calls");
    CHECK(naturalCompare("-10", "2") < 0 && naturalCompare("A9", "A10") < 0 && naturalCompare("abc", "ABD") < 0, "natural order");
    CHECK(shortened("talked about his yagi", 21) == "talked about his yagi" && shortened("talked about his yagi", 20) == "talked about his …" &&
              shortened("", 0).empty(),
          "a text whole when it fits, else its start and an ellipsis, in as many bytes");
    CHECK(shortened("Zoë, München", 7) == "Zoë…" && shortened("Zoë, München", 6) == "Zo…" &&
              shortened("三エレ八木", 14) == "三エレ…" &&
              shortened("QSL 📮 📮", 10) == "QSL …" && shortened("\xB0\xB0\xB0\xB0\xB0\xB0\xB0\xB0", 7) == "\xB0\xB0\xB0\xB0…",
          "cut between letters: accented, Japanese, an emoji; Latin-1 where the bytes end");
    CHECK(shortenedTail("talked about his yagi", 21) == "talked about his yagi" &&
              shortenedTail("talked about his yagi", 20) == "…ed about his yagi" && shortenedTail("", 0).empty(),
          "a text whole when it fits, else an ellipsis and its end, in as many bytes");
    CHECK(shortenedTail("München, Zoë", 7) == "…Zoë" && shortenedTail("Zoë, München", 9) == "…nchen" &&
              shortenedTail("三エレ八木", 12) == "…レ八木" && shortenedTail("三エレ八木", 11) == "…八木" &&
              shortenedTail("📮 📮 QSL", 10) == "… QSL" && shortenedTail("\xB0\xB0\xB0\xB0\xB0\xB0\xB0\xB0", 7) == "…\xB0\xB0\xB0\xB0",
          "its end cut between letters: accented, Japanese, an emoji; Latin-1 where the bytes start");

    // Records by BAND, then CALL descending; a record without BAND goes last; a comment moves with its record.
    std::string t = std::string(kHeader) +
                    "<CALL:4>K1AA <BAND:3>20m <MODE:2>CW <EOR>\n"
                    "<CALL:4>K1BB <BAND:3>40m <MODE:2>CW <EOR>\n"
                    "note about K1CC\n"
                    "<CALL:4>K1CC <BAND:3>20m <MODE:2>CW <EOR>\n"
                    "<CALL:4>K1DD <MODE:2>CW <EOR>\n"
                    "<CALL:4>K1EE <BAND:4>160m <MODE:2>CW <EOR>\n";
    LintResult r = lintModel(t);
    bool changed = false;
    std::string s = sortedBy(t, r.model, {{"BAND", false}, {"CALL", true}}, "\n", &changed);
    std::vector<std::string> calls;
    for (size_t p = s.find("<CALL:4>"); p != std::string::npos; p = s.find("<CALL:4>", p + 1)) calls.push_back(s.substr(p + 8, 4));
    CHECK(changed && calls == std::vector<std::string>({"K1EE", "K1BB", "K1CC", "K1AA", "K1DD"}),
          "160m, 40m, then 20m by CALL descending, no BAND last:\n%s", s.c_str());
    CHECK(s.find("note about K1CC\n<CALL:4>K1CC") != std::string::npos && lint(s).errors == 0, "the comment moved with K1CC");
    LintResult rs = lintModel(s);
    sortedBy(s, rs.model, {{"BAND", false}, {"CALL", true}}, "\n", &changed);
    CHECK(!changed, "sorting again changes nothing");
    s = sortedBy(t, r.model, {{"BAND", true}}, "\n", &changed);
    calls.clear();
    for (size_t p = s.find("<CALL:4>"); p != std::string::npos; p = s.find("<CALL:4>", p + 1)) calls.push_back(s.substr(p + 8, 4));
    CHECK(calls == std::vector<std::string>({"K1AA", "K1CC", "K1BB", "K1EE", "K1DD"}),
          "descending: ties keep their order, no BAND still last");

    // Field order: listed fields first, the rest in their order; gaps stay where they were; data byte for byte.
    std::string f = std::string(kHeader) +
                    "<QSO_DATE:8>20261006 <TIME_ON:4>2230 <CALL:4>K1AA <BAND:3>20m <MODE:2>CW <EOR>\n"
                    "<MODE:3>SSB\n<BAND:3>40m\n<CALL:4>K1BB\n<QSO_DATE:8>20261006\n<TIME_ON:4>2231\n<EOR>\n"
                    "<CALL:4>K1CC <QSO_DATE:8>20261006 <TIME_ON:4>2232 <BAND:3>20m <MODE:2>CW <EOR>\n"
                    "<MODE:2>CW <CALL:4>K1DDX <BAND:3>20m <EOR>\n";  // a wrong length: left alone
    LintResult fr = lintModel(f);
    size_t edited = 0, skipped = 0;
    std::vector<TextEdit> e = fieldOrderEdits(f, fr.model, {"CALL", "QSO_DATE", "TIME_ON"}, &edited, &skipped);
    std::string fo = applyTextEdits(f, e);
    CHECK(edited == 2 && skipped == 1, "2 records reordered, K1CC already in order, K1DD skipped (%zu, %zu)", edited, skipped);
    CHECK(fo.find("<CALL:4>K1AA <QSO_DATE:8>20261006 <TIME_ON:4>2230 <BAND:3>20m <MODE:2>CW <EOR>") != std::string::npos &&
              fo.find("<CALL:4>K1BB\n<QSO_DATE:8>20261006\n<TIME_ON:4>2231\n<MODE:3>SSB\n<BAND:3>40m\n<EOR>") != std::string::npos &&
              fo.find("<MODE:2>CW <CALL:4>K1DDX <BAND:3>20m <EOR>") != std::string::npos && fo.substr(0, sizeof kHeader - 1) == kHeader,
          "fields reordered, layout kept, comment record untouched:\n%s", fo.c_str());
    CHECK(lint(fo).errors == lint(f).errors && fo.size() == f.size(), "same size, no new errors");
    LintResult fr2 = lintModel(fo);
    CHECK(fieldOrderEdits(fo, fr2.model, {"CALL", "QSO_DATE", "TIME_ON"}, &edited, &skipped).empty(), "a second run changes nothing");
}

static void testImport() {
    auto applied = [](const std::string &log, const LintResult &lr, const std::vector<ImportItem> &items,
                      const std::vector<SiteQso> &qsos) {
        std::vector<EnrichChange> changes;
        std::vector<size_t> adds;
        for (const ImportItem &i : items) {
            if (i.kind == ImportItem::Kind::Update) changes.insert(changes.end(), i.changes.begin(), i.changes.end());
            if (i.kind == ImportItem::Kind::Add && qsos[i.qso].problem.empty()) adds.push_back(i.qso);
        }
        std::string out = applyTextEdits(log, enrichmentEdits(log, lr.model, changes, LengthUnit::Bytes, true));
        LintResult mr = lintModel(out);
        size_t start = 0;
        std::string records = importedRecords(qsos, adds, recordLayout(out, mr.model), "\n", LengthUnit::Bytes, true);
        return applyTextEdits(out, {appendRecord(out, mr.model, records, "\n", &start)});
    };
    auto kind = [](const std::vector<ImportItem> &items, size_t q) { return items[q].kind; };

    // LoTW (qso_qsl=no): your uploaded QSOs, confirmed or not.
    std::string log = std::string(kHeader) +
                      "<CALL:5>K1ABC <QSO_DATE:8>20261006 <TIME_ON:6>230000 <BAND:3>20m <MODE:3>SSB <LOTW_QSL_RCVD:1>N <EOR>\n"
                      "<CALL:4>W1AW <QSO_DATE:8>20261006 <TIME_ON:4>2310 <BAND:3>40m <MODE:2>CW <EOR>\n"
                      "<CALL:5>N0CAL <QSO_DATE:8>20261006 <TIME_ON:4>2320 <BAND:3>20m <MODE:3>FT8 <EOR>\n";
    std::string report =
        "ARRL Logbook of the World Status Report\n<PROGRAMID:4>LoTW\n<APP_LoTW_LASTQSORX:19>2026-10-07 01:02:03\n<eoh>\n"
        "<STATION_CALLSIGN:4>KW9D <CALL:5>K1ABC <BAND:3>20M <FREQ:8>14.25000 <MODE:3>SSB <QSO_DATE:8>20261006 <TIME_ON:6>232500 "
        "<APP_LoTW_RXQSO:19>2026-10-07 01:02:03 <QSL_RCVD:1>Y <QSLRDATE:8>20261010 <DXCC:3>291 <COUNTRY:24>UNITED STATES OF AMERICA "
        "<GRIDSQUARE:4>FN42 <STATE:2>MA <CNTY:11>MA,Franklin <CQZ:1>5 <ITUZ:1>8 <MY_GRIDSQUARE:4>EN52 <eor>\n"
        "<STATION_CALLSIGN:4>KW9D <CALL:4>W1AW <BAND:3>20M <MODE:2>CW <QSO_DATE:8>20261006 <TIME_ON:6>231000 "
        "<APP_LoTW_RXQSO:19>2026-10-07 01:02:03 <QSL_RCVD:1>N <MY_GRIDSQUARE:4>EN52 <eor>\n"
        "<STATION_CALLSIGN:4>KW9D <CALL:5>N0CAL <BAND:3>20M <APP_LoTW_MODE:3>FT4 <QSO_DATE:8>20261006 <TIME_ON:6>232000 "
        "<QSL_RCVD:1>Y <QSLRDATE:8>20261011 <GRIDSQUARE:4>EN34 <eor>\n"
        "<STATION_CALLSIGN:4>KW9D <CALL:5>N0CAL <BAND:3>20M <MODE:3>FT8 <QSO_DATE:8>20261006 <TIME_ON:6>232100 <QSL_RCVD:1>N <eor>\n"
        "<CALL:4>NOTM <BAND:3>20M <QSO_DATE:8>20261006 <TIME_ON:6>232200 <eor>\n"
        "<APP_LoTW_EOF>\n";
    LintResult rl = lintModel(log), rr = lintModel(report);
    std::vector<SiteQso> lq = siteQsos(ImportSite::LoTW, report, rr.model, "20261012");
    CHECK(lq.size() == 5, "5 LoTW records (%zu)", lq.size());
    if (lq.size() == 5) {
        CHECK(lq[0].confirmed && lq[0].update["LOTW_QSL_RCVD"] == "Y" && lq[0].update["LOTW_QSLRDATE"] == "20261010" &&
                  lq[0].update["LOTW_QSL_SENT"] == "Y" && lq[0].update["LOTW_QSLSDATE"] == "20261007" &&
                  lq[0].update["GRIDSQUARE"] == "FN42" && !lq[0].update.count("MY_GRIDSQUARE"),
              "LoTW confirmation and the confirming station's details");
        CHECK(!lq[1].confirmed && !lq[1].update.count("LOTW_QSL_RCVD") && !lq[1].update.count("GRIDSQUARE"), "unconfirmed: no QSL fields");
        CHECK(lq[2].mode == "MFSK" && lq[2].problem.empty(), "APP_LoTW_MODE FT4 -> MFSK/FT4 (%s)", lq[2].mode.c_str());
        CHECK(lq[4].problem == "no MODE", "a record without a mode can't be added: %s", lq[4].problem.c_str());
        std::vector<ImportItem> items = planImport(log, rl.model, lq, ImportSite::LoTW);
        CHECK(kind(items, 0) == ImportItem::Kind::Update && items[0].record == 1, "K1ABC matched record 1 (25 minutes apart)");
        bool upgraded = false;
        for (const EnrichChange &c : items[0].changes)
            if (c.field == "LOTW_QSL_RCVD") upgraded = c.replace && c.accepted && c.current == "N" && c.value == "Y";
        CHECK(upgraded, "LOTW_QSL_RCVD N -> Y offered and ticked");
        CHECK(kind(items, 1) == ImportItem::Kind::Add, "W1AW on 20m is not the log's 40m QSO: added");
        std::string out = applied(log, rl, items, lq);
        LintResult ro = lint(out);
        CHECK(ro.errors == 0 && out.find("<LOTW_QSL_RCVD:1>Y") != std::string::npos &&
                  out.find("<CALL:4>W1AW <QSO_DATE:8>20261006 <TIME_ON:6>231000 <BAND:3>20M <MODE:2>CW <STATION_CALLSIGN:4>KW9D "
                           "<MY_GRIDSQUARE:4>EN52 <LOTW_QSL_SENT:1>Y <LOTW_QSLSDATE:8>20261007 <EOR>") != std::string::npos,
              "LoTW import applied:\n%s", out.c_str());
    }

    // The same mode beats the same mode group: N0CAL FT8 in LoTW matches the log's FT8, and the FT4 one is new.
    {
        std::vector<ImportItem> items = planImport(log, rl.model, lq, ImportSite::LoTW);
        CHECK(lq.size() == 5 && items[3].kind == ImportItem::Kind::Update && items[2].kind == ImportItem::Kind::Add,
              "exact mode wins: FT8 updates record 3, FT4 is added (%d %d)", lq.size() == 5 ? (int)items[3].kind : -1,
              lq.size() == 5 ? (int)items[2].kind : -1);
    }

    // eQSL InBox: the sender's record; their RST_SENT is your RST_RCVD; offered to add, not ticked.
    std::string elog = std::string(kHeader) +
                       "<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:4>2230 <BAND:3>20m <MODE:3>SSB <EQSL_QSL_RCVD:1>N <EOR>\n";
    LintResult el = lintModel(elog);
    std::string inbox = "ADIF 3 Export from eQSL.cc\n<PROGRAMID:21>eQSL.cc DownloadInBox\n<ADIF_Ver:5>3.1.6\n<EOH>\n"
                        "<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:4>2245 <BAND:3>20M <MODE:3>SSB <RST_SENT:2>59 <QSL_SENT:1>Y "
                        "<QSL_SENT_VIA:1>E <GRIDSQUARE:6>FN31pr <EQSL_QSL_RCVD:1>Y <EQSL_QSLRDATE:8>20261007 <EOR>\n"
                        "<CALL:4>W9NO <QSO_DATE:8>20261006 <TIME_ON:4>2250 <BAND:3>40M <MODE:2>CW <RST_SENT:3>579 "
                        "<EQSL_QSL_RCVD:1>Y <EQSL_QSLRDATE:8>20261007 <EOR>\n";
    LintResult ir = lintModel(inbox);
    std::vector<SiteQso> eq = siteQsos(ImportSite::EQSL, inbox, ir.model, "20261012");
    std::vector<ImportItem> ei = planImport(elog, el.model, eq, ImportSite::EQSL);
    CHECK(eq.size() == 2 && ei[0].kind == ImportItem::Kind::Update && ei[1].kind == ImportItem::Kind::Add && !eq[1].addByDefault,
          "eQSL: K1AB updated (15 minutes apart), W9NO offered unticked");
    bool eqUp = false;
    for (const EnrichChange &c : ei[0].changes) eqUp |= c.field == "EQSL_QSL_RCVD" && c.replace && c.current == "N";
    CHECK(eqUp, "EQSL_QSL_RCVD N -> Y");
    std::string eout = applied(elog, el, ei, eq);
    CHECK(lint(eout).errors == 0 &&
              eout.find("<CALL:4>W9NO <QSO_DATE:8>20261006 <TIME_ON:4>2250 <BAND:3>40M <MODE:2>CW <RST_RCVD:3>579 "
                        "<EQSL_QSL_RCVD:1>Y <EQSL_QSLRDATE:8>20261007 <EOR>") != std::string::npos &&
              eout.find("<RST_SENT") == std::string::npos,
          "eQSL import applied:\n%s", eout.c_str());

    // QRZ.com Logbook FETCH: entities decoded; '_' in calls is '/'; APP_QRZLOG_STATUS C is confirmed.
    std::string qlog = std::string(kHeader) +
                       "<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:4>2230 <BAND:3>20m <MODE:3>SSB <EOR>\n"
                       "<CALL:6>N0CX/P <QSO_DATE:8>20261006 <TIME_ON:4>2240 <BAND:3>40m <MODE:2>CW <EOR>\n";
    LintResult ql = lintModel(qlog);
    std::string body = "RESULT=OK&COUNT=3&ADIF=&lt;call:6&gt;N0CX_P &lt;qso_date:8&gt;20261006 &lt;time_on:4&gt;2241 "
                       "&lt;band:3&gt;40m &lt;mode:2&gt;CW &lt;app_qrzlog_status:1&gt;C &lt;app_qrzlog_qsldate:8&gt;20261008 "
                       "&lt;app_qrzlog_logid:9&gt;123456789 &lt;eor&gt;\n&lt;call:4&gt;K1AB &lt;qso_date:8&gt;20261006 "
                       "&lt;time_on:4&gt;2230 &lt;band:3&gt;20m &lt;mode:3&gt;SSB &lt;app_qrzlog_status:1&gt;N &lt;eor&gt;\n"
                       "&lt;call:4&gt;W2XY &lt;qso_date:8&gt;20261006 &lt;time_on:4&gt;2300 &lt;band:3&gt;20m &lt;mode:3&gt;FT4 "
                       "&lt;station_callsign:4&gt;KW9D &lt;comment:5&gt;hello &lt;app_qrzlog_status:1&gt;N &lt;eor&gt;\n";
    QrzReply q;
    std::string adif;
    CHECK(parseQrzFetch(body, &q, &adif) && q.result == "OK" && q.count == "3" && adif.find("<call:6>N0CX_P") == 0,
          "FETCH parsed: %s", adif.substr(0, 40).c_str());
    LintResult fr = lintModel(adif);
    std::vector<SiteQso> qq = siteQsos(ImportSite::QRZLogbook, adif, fr.model, "20261009");
    std::vector<ImportItem> qi = planImport(qlog, ql.model, qq, ImportSite::QRZLogbook);
    CHECK(qq.size() == 3 && qq[0].call == "N0CX/P" && qq[0].confirmed && qq[0].update["APP_QRZLOG_QSLDATE"] == "20261008" &&
              qq[0].update["QRZCOM_QSO_DOWNLOAD_DATE"] == "20261009" && !qq[1].confirmed,
          "QRZ records read");
    CHECK(qi[0].kind == ImportItem::Kind::Update && qi[0].record == 2 && qi[1].kind == ImportItem::Kind::Update &&
              qi[1].changes.size() == 1 && qi[1].changes[0].field == "QRZCOM_QSO_UPLOAD_STATUS" && qi[2].kind == ImportItem::Kind::Add,
          "QRZ: N0CX/P confirmed, K1AB marked uploaded, W2XY added");
    std::string qout = applied(qlog, ql, qi, qq);
    CHECK(lint(qout).errors == 0 &&
              qout.find("<CALL:4>W2XY <QSO_DATE:8>20261006 <TIME_ON:4>2300 <BAND:3>20m <MODE:4>MFSK <STATION_CALLSIGN:4>KW9D "
                        "<COMMENT:5>hello <SUBMODE:3>FT4 <QRZCOM_QSO_UPLOAD_STATUS:1>Y <EOR>") != std::string::npos &&
              qout.find("APP_QRZLOG_LOGID") == std::string::npos,
          "QRZ import applied:\n%s", qout.c_str());
    CHECK(qrzFetchBody("AB-12", 7, 250) == "KEY=AB-12&ACTION=FETCH&OPTION=MAX%3A250%2CAFTERLOGID%3A7" &&
              qrzFetchBody("AB-12", 0, 250, "2026-10-06+2026-10-07") ==
                  "KEY=AB-12&ACTION=FETCH&OPTION=BETWEEN%3A2026-10-06%2B2026-10-07%2CMAX%3A250%2CAFTERLOGID%3A0",
          "FETCH body: %s", qrzFetchBody("AB-12", 0, 250, "2026-10-06+2026-10-07").c_str());
    CHECK(htmlDecode("&lt;a&gt; &amp;&#65;&#x42; &bogus; &") == "<a> &AB &bogus; &", "entities");
    std::string err;
    CHECK(eqslInboxLink("<HTML>Your ADIF log file has been built<BR><A HREF=\"../downloadedfiles/x123.adi\">.ADI file</A>"
                        "<A HREF=\"../downloadedfiles/x123.txt\">.TXT</A></HTML>",
                        &err) == "../downloadedfiles/x123.adi",
          "eQSL link");
    CHECK(eqslInboxLink("<html>Error: No such Username/Password found<br></html>", &err).empty() &&
              err == "No such Username/Password found",
          "eQSL error: %s", err.c_str());
}

// MARK: - The official test file and the quick fixes

// Reformatting the official file keeps its header and every field and marker in order, lints clean, and gives the same text when
// done again.
static void testOfficialReformat(const std::string &text) {
    LintResult r = lintModel(text);
    CHECK(canReformat(r), "official file can be reformatted");
    std::vector<std::string> before = fieldList(text, r.model);
    for (Layout layout : {Layout::RecordPerLine, Layout::FieldPerLine}) {
        std::string out = reformat(text, r.model, layout, "\r\n");
        LintResult ro = lintModel(out);
        CHECK(ro.errors == 0 && ro.warnings == 0 && ro.records == r.records,
              "reformatted official file lints clean (%zu errors, %zu warnings, %zu records)\n%s", ro.errors, ro.warnings,
              ro.records, dump(ro).substr(0, 2000).c_str());
        CHECK(!out.empty() && out[0] != '<', "reformatted official file keeps its header");
        CHECK(fieldList(out, ro.model) == before, "reformatted official file keeps every field");
        CHECK(reformat(out, ro.model, layout, "\r\n") == out, "reformat is idempotent");
    }
}

static std::string readFile(const char *path) {
    std::ifstream in(path, std::ios::binary);
    std::ostringstream ss;
    ss << in.rdbuf();
    return ss.str();
}

// The official ADIF 3.1.8 test-QSO file must lint without errors or warnings,
// and breaking lengths in it must be repaired back to exactly the original.
static void testOfficialFile(const char *path) {
    std::string text = readFile(path);
    CHECK(text.size() > 100000, "official test file missing or short: %s", path);
    LintResult r = lint(text);
    CHECK(r.errors == 0 && r.warnings == 0, "official file: %zu errors, %zu warnings\n%s", r.errors, r.warnings,
          dump(r).substr(0, 4000).c_str());
    CHECK(r.records == 6202, "official file records: %zu", r.records);
    CHECK(r.fixes.empty(), "official file needs no fixes: %zu", r.fixes.size());
    testOfficialReformat(text);

    // Property: rewrite the length of N random fields to a wrong value; Fix
    // Lengths must restore the original byte-for-byte.
    std::mt19937 rng(20260322);
    std::vector<size_t> lengthStarts;
    for (size_t i = 0; i + 1 < text.size(); ++i) {
        if (text[i] != '<') continue;
        size_t colon = text.find(':', i), gt = text.find('>', i);
        if (colon == std::string::npos || gt == std::string::npos || colon > gt) continue;
        if (text[i + 1] == '/' || text.compare(i, 5, "<EOR>") == 0) continue;
        lengthStarts.push_back(colon + 1);
    }
    for (int round = 0; round < 25; ++round) {
        std::string broken = text;
        std::vector<size_t> picks;
        for (int k = 0; k < 40; ++k) picks.push_back(lengthStarts[rng() % lengthStarts.size()]);
        std::sort(picks.begin(), picks.end());
        picks.erase(std::unique(picks.begin(), picks.end()), picks.end());
        // Edit from the end so earlier offsets stay valid.
        for (auto it = picks.rbegin(); it != picks.rend(); ++it) {
            size_t b = *it, e = b;
            while (e < broken.size() && isdigit((unsigned char)broken[e])) ++e;
            unsigned long len = std::stoul(broken.substr(b, e - b));
            unsigned long wrong = (rng() % 2 && len > 1) ? len - 1 - rng() % (len - 1) : len + 1 + rng() % 5;
            broken.replace(b, e - b, std::to_string(wrong));
        }
        LintResult br = lint(broken);
        CHECK(br.errors > 0, "round %d: broken lengths not detected", round);
        std::string repaired = applyFixes(broken, br.fixes);
        if (repaired != text) {
            size_t d = 0;
            while (d < repaired.size() && d < text.size() && repaired[d] == text[d]) ++d;
            CHECK(false, "round %d: repair differs at byte %zu: got '%s' want '%s'", round, d,
                  repaired.substr(d > 40 ? d - 40 : 0, 80).c_str(), text.substr(d > 40 ? d - 40 : 0, 80).c_str());
            break;
        }
    }
}

// Diagnostic codes and their repairs: each repair, applied alone, removes its
// problem and leaves the record otherwise valid.
static void testQuickFixes() {
    struct Case {
        const char *code, *rec, *after;
    };
    const Case cases[] = {
        {"mode-is-submode", "<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:4>1200 <BAND:3>20m <MODE:3>USB <EOR>\n",
         "<MODE:3>SSB <SUBMODE:3>USB <EOR>"},
        {"mode-is-submode", "<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:4>1200 <BAND:3>20m <MODE:5>PSK31 <EOR>\n",
         "<MODE:3>PSK <SUBMODE:5>PSK31 <EOR>"},
        {"submode-mode", "<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:4>1200 <BAND:3>20m <MODE:3>FT8 <SUBMODE:3>FT4 <EOR>\n",
         "<MODE:4>MFSK <SUBMODE:3>FT4"},
        {"mode-missing", "<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:4>1200 <BAND:3>20m <SUBMODE:3>JS8 <EOR>\n",
         "<SUBMODE:3>JS8 <MODE:4>MFSK <EOR>"},
        {"date-format", "<CALL:4>K1AB <QSO_DATE:10>2026-10-06 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <EOR>\n",
         "<QSO_DATE:8>20261006 "},
        {"time-format", "<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:8>12:00:30 <BAND:3>20m <MODE:2>CW <EOR>\n",
         "<TIME_ON:6>120030 "},
        {"freq-band", "<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:4>1200 <FREQ:5>14074 <BAND:3>20m <MODE:2>CW <EOR>\n",
         "<FREQ:6>14.074 <BAND:3>20m"},
        {"freq-band", "<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:4>1200 <FREQ:5>7.074 <BAND:3>20m <MODE:2>CW <EOR>\n",
         "<FREQ:5>7.074 <BAND:3>40m"},
        {"band-missing", "<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:4>1200 <FREQ:6>14.074 <MODE:2>CW <EOR>\n",
         "<MODE:2>CW <BAND:3>20m <EOR>"},
        {"case", "<CALL:4>k1ab <QSO_DATE:8>20261006 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <STATE:2>ma <EOR>\n", "<CALL:4>K1AB "},
        {"sat-prop", "<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:4>1200 <BAND:4>70cm <MODE:3>SSB <SAT_NAME:4>AO-7 <EOR>\n",
         "<SAT_NAME:4>AO-7 <PROP_MODE:3>SAT <EOR>"},
        {"dup-field", "<CALL:4>K1AB <CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <EOR>\n",
         "\n<CALL:4>K1AB <QSO_DATE:8>"},
        {"no-eor", "<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW\n", "<MODE:2>CW <EOR>"},
        {"placeholder", "<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <IOTA:4>none <EOR>\n",
         "<MODE:2>CW <EOR>"},
        {"placeholder", "<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:4>1200 <GRIDSQUARE:3>N/A <BAND:3>20m <MODE:2>CW <EOR>\n",
         "<TIME_ON:4>1200 <BAND:3>20m"},
        {"field-day-class", "<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <ARRL_SECT:2>1D <EOR>\n",
         "<MODE:2>CW <CLASS:2>1D <EOR>"},
        {"field-day-class", "<CALL:4>K1AB <ARRL_SECT:3>12f <QSO_DATE:8>20261006 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <EOR>\n",
         "<CALL:4>K1AB <QSO_DATE:8>"},
        {"import-only", "<CALL:5>XE1AA <QSO_DATE:8>20261006 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <DXCC:2>50 <STATE:2>DF <EOR>\n",
         "<STATE:3>CMX <EOR>"},
        {"subdivision", "<CALL:4>KL7A <QSO_DATE:8>20261006 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <DXCC:1>6 <STATE:2>AK "
                        "<CNTY:20>AK,Matanuska Susitna <EOR>\n",
         "<CNTY:20>AK,Matanuska-Susitna <EOR>"},
        {"dup-field", "<CALL:5>XE2NK <QSO_DATE:8>20261006 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <STATE:0> <DXCC:2>50 <STATE:3>NLE <EOR>\n",
         "<STATE:3>NLE <DXCC:2>50 <EOR>"},
        {"deleted-code", "<CALL:4>VE3A <QSO_DATE:8>20261006 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <ARRL_SECT:3>GTA <EOR>\n",
         "<ARRL_SECT:2>GH <EOR>"},
        {"normalize", "<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <ANT_AZ:3>370 <EOR>\n",
         "<ANT_AZ:2>10 <EOR>"},
        {"normalize", "<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <ANT_EL:4>-100 <EOR>\n",
         "<ANT_EL:3>-80 <EOR>"},
        {"grid-ext-length", "<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <GRIDSQUARE:8>FN01MH42 "
                            "<GRIDSQUARE_EXT:6>BQ12XY <EOR>\n",
         "<GRIDSQUARE_EXT:4>BQ12 <EOR>"},
    };
    for (const Case &c : cases) {
        std::string text = std::string(kHeader) + c.rec;
        LintResult r = lintModel(text);
        std::vector<Diagnostic> mine;
        for (const Diagnostic &d : r.diagnostics)
            if (d.code == c.code) mine.push_back(d);
        CHECK(!mine.empty() && !mine[0].fixes.empty() && !mine[0].fixLabel.empty(), "%s: a repair is offered\n%s", c.code,
              dump(r).c_str());
        size_t applied = 0;
        std::string fixed = applyTextEdits(text, quickFixEdits(text, r.model, mine, LengthUnit::Bytes, true, &applied));
        LintResult after = lintModel(fixed);
        size_t left = 0;
        for (const Diagnostic &d : after.diagnostics) left += d.code == c.code;
        CHECK(applied == mine.size() && left == 0 && after.errors == 0 && fixed.find(c.after) != std::string::npos,
              "%s: repaired to '%s':\n%s%s", c.code, c.after, fixed.c_str(), dump(after).c_str());
    }

    // A subdivision not on the entity's list: removal is offered but marked as dropping data.
    {
        std::string hu = std::string(kHeader) + "<CALL:5>HA5XX <QSO_DATE:8>20261006 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW "
                                               "<DXCC:3>239 <STATE:1>H <EOR>\n";
        LintResult hr = lintModel(hu);
        std::vector<Diagnostic> sub;
        for (const Diagnostic &d : hr.diagnostics)
            if (d.code == "subdivision") sub.push_back(d);
        CHECK(sub.size() == 1 && sub[0].dropsData && sub[0].fixLabel == "remove STATE H", "subdivision: removal offered, flagged");
        std::string removed = applyTextEdits(hu, quickFixEdits(hu, hr.model, sub, LengthUnit::Bytes, true));
        CHECK(removed.find("<STATE") == std::string::npos && removed.find("<DXCC:3>239 <EOR>") != std::string::npos,
              "STATE removed:\n%s", removed.c_str());
    }
    // TX_PWR with its unit (WSJT-X writes what you type).
    for (const auto &[typed, want] : std::vector<std::pair<std::string, std::string>>{
             {"30W", "<TX_PWR:2>30 "}, {"5 w", "<TX_PWR:1>5 "}, {"1.5kW", "<TX_PWR:4>1500 "}, {"100 Watts", "<TX_PWR:3>100 "}}) {
        std::string pw = std::string(kHeader) + "<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <TX_PWR:" +
                         std::to_string(typed.size()) + ">" + typed + " <EOR>\n";
        LintResult pr = lintModel(pw);
        std::string fixedPw = applyTextEdits(pw, quickFixEdits(pw, pr.model, pr.diagnostics, LengthUnit::Bytes, true));
        CHECK(fixedPw.find(want) != std::string::npos && lintModel(fixedPw).errors == 0, "TX_PWR %s repaired:\n%s", typed.c_str(),
              fixedPw.c_str());
    }

    // No repair where the right value is unknown; the BOM; a future date (with today given).
    LintResult r = lintModel(std::string(kHeader) + "<CALL:4>K1AB <CALL:4>K1AC <QSO_DATE:8>20261006 <TIME_ON:4>1200 "
                                                   "<BAND:3>20m <MODE:2>CW <EOR>\n");
    bool noFix = false;
    for (const Diagnostic &d : r.diagnostics) noFix |= d.code == "dup-field" && d.fixes.empty();
    CHECK(noFix, "two different CALLs: no repair offered\n%s", dump(r).c_str());
    std::string bom = "\xEF\xBB\xBF" + std::string(kHeader) + record("");
    r = lintModel(bom);
    std::string unbommed = applyTextEdits(bom, quickFixEdits(bom, r.model, r.diagnostics, LengthUnit::Bytes, true));
    CHECK(unbommed == std::string(kHeader) + record(""), "the BOM removed");
    LintOptions opt;
    opt.today = "20261009";
    r = lint(std::string(kHeader) + "<CALL:4>K1AB <QSO_DATE:8>20261010 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <EOR>\n", opt);
    expect("future date", r, Severity::Warning, "is after today");
    r = lint(std::string(kHeader) + record(""), opt);
    expectClean("a past date", r);

    // POTA: the log's usual STATION_CALLSIGN fills a record without one.
    std::string pota = std::string(kHeader) +
                       "<CALL:4>K1AA <QSO_DATE:8>20261006 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <STATION_CALLSIGN:4>KW9D "
                       "<MY_POTA_REF:7>US-7929 <EOR>\n"
                       "<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:4>1201 <BAND:3>20m <MODE:2>CW <MY_POTA_REF:7>US-7929 <EOR>\n";
    r = lintModel(pota);
    std::vector<Diagnostic> ps;
    for (const Diagnostic &d : r.diagnostics)
        if (d.code == "pota-station") ps.push_back(d);
    CHECK(ps.size() == 1 && ps[0].fixLabel == "STATION_CALLSIGN KW9D", "pota-station repair: %s",
          ps.empty() ? "none" : ps[0].fixLabel.c_str());
    std::string potaFixed = applyTextEdits(pota, quickFixEdits(pota, r.model, ps, LengthUnit::Bytes, true));
    CHECK(potaFixed.find("<MY_POTA_REF:7>US-7929 <STATION_CALLSIGN:4>KW9D <EOR>") != std::string::npos, "pota-station:\n%s",
          potaFixed.c_str());

    // A record with a wrong length is left for Fix Field Lengths.
    std::string broken = std::string(kHeader) + "<CALL:3>K1AB <QSO_DATE:10>2026-10-06 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <EOR>\n";
    r = lintModel(broken);
    CHECK(quickFixEdits(broken, r.model, r.diagnostics, LengthUnit::Bytes, true).empty(), "no repairs in a record with a wrong length");

    // Several repairs in one record, applied together.
    std::string many = std::string(kHeader) + "<CALL:4>k1ab <QSO_DATE:10>2026-10-06 <TIME_ON:5>12:00 <FREQ:5>14074 <BAND:3>20m "
                                             "<MODE:3>LSB <EOR>\n";
    r = lintModel(many);
    size_t applied = 0;
    std::string all = applyTextEdits(many, quickFixEdits(many, r.model, r.diagnostics, LengthUnit::Bytes, true, &applied));
    LintResult after = lintModel(all);
    CHECK(applied == 5 && after.errors == 0 && after.warnings == 0 &&
              all.find("<CALL:4>K1AB <QSO_DATE:8>20261006 <TIME_ON:4>1200 <FREQ:6>14.074 <BAND:3>20m <MODE:3>SSB <SUBMODE:3>LSB <EOR>") !=
                  std::string::npos,
          "five repairs at once (%zu):\n%s%s", applied, all.c_str(), dump(after).c_str());
}

// MARK: - Profiles, online services, sync and captured QSOs

// Station profiles and activations.
static void testProfiles() {
    StationProfile home, portable;
    home.name = "Home";
    home.set("station_callsign", "KW9D");
    home.set("MY_GRIDSQUARE", "EN52");
    portable.name = "Portable, T1";
    portable.set("STATION_CALLSIGN", "KW9D/P");
    portable.set("MY_RIG", "Elecraft T1");
    portable.set("TX_PWR", "5");
    portable.tqslLocation = "KW9D portable";
    std::string text = profilesText({home, portable}, "0.10", "20261009 120000");
    std::vector<StationProfile> back = parseProfiles(text);
    CHECK(lint(text).errors == 0 && back.size() == 2 && back[0].name == "Home" && back[0].get("STATION_CALLSIGN") == "KW9D" &&
              back[1].name == "Portable, T1" && back[1].get("MY_RIG") == "Elecraft T1" && back[1].tqslLocation == "KW9D portable",
          "profiles round trip:\n%s", text.c_str());
    home.set("MY_GRIDSQUARE", "");
    CHECK(home.get("MY_GRIDSQUARE").empty() && home.fields.size() == 1, "an empty value removes the field");

    std::vector<std::string> bad;
    std::string why;
    std::vector<std::string> refs = parseReferences(Program::POTA, "us-7929, US-1234 us-7929", &bad, &why);
    CHECK(refs == std::vector<std::string>({"US-7929", "US-1234"}) && bad.empty() && why.empty(), "POTA two-fer parsed");
    refs = parseReferences(Program::POTA, "US-7929, 7929", &bad, &why);
    CHECK(refs.size() == 1 && bad == std::vector<std::string>({"7929"}) && why.find("Not a POTA reference: 7929") == 0, "bad ref: %s",
          why.c_str());
    bad.clear();
    refs = parseReferences(Program::WWFF, "KFF-1234, KFF-5678", &bad, &why);
    CHECK(refs.size() == 2 && why.find("one reference per log") != std::string::npos, "WWFF takes one: %s", why.c_str());
    refs = parseReferences(Program::SOTA, "w7a/ae-001", &bad, &why);
    CHECK(refs == std::vector<std::string>({"W7A/AE-001"}) && why.empty(), "SOTA summit");

    FieldList pota = activationFields(Program::POTA, {"US-7929", "US-1234"});
    CHECK(pota == FieldList({{"MY_SIG", "POTA"}, {"MY_SIG_INFO", "US-7929,US-1234"}, {"MY_POTA_REF", "US-7929,US-1234"}}),
          "POTA activation fields");
    CHECK(activationFields(Program::WWFF, {"KFF-1234"}) ==
              FieldList({{"MY_SIG", "WWFF"}, {"MY_SIG_INFO", "KFF-1234"}, {"MY_WWFF_REF", "KFF-1234"}}),
          "WWFF activation fields");
    CHECK(activationFields(Program::SOTA, {"W7A/AE-001"}) == FieldList({{"MY_SOTA_REF", "W7A/AE-001"}}), "SOTA activation fields");
    // A record written with them is counted as that activation.
    std::string rec = std::string(kHeader) + "<CALL:4>K1AB <QSO_DATE:8>20261009 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW "
                                            "<STATION_CALLSIGN:4>KW9D <MY_SIG:4>POTA <MY_SIG_INFO:15>US-7929,US-1234 "
                                            "<MY_POTA_REF:15>US-7929,US-1234 <EOR>\n";
    LintResult r = lintModel(rec);
    std::vector<Activation> acts = programActivations(rec, r.model, Program::POTA);
    CHECK(r.errors == 0 && acts.size() == 2 && acts[0].qsos == 1 && acts[1].qsos == 1, "a two-fer QSO counts for both parks (%zu)",
          acts.size());

    CHECK(activationFileName(Program::POTA, "kw9d", {"US-7929", "US-1234"}, "20261009") == "KW9D@US-7929+US-1234-20261009.adi",
          "POTA log name");
    CHECK(activationFileName(Program::WWFF, "KW9D/P", {"KFF-1234"}, "20261009") == "KW9D-P @ KFF-1234 20261009.adi", "WWFF log name");
    CHECK(activationFileName(Program::SOTA, "KW9D", {"W7A/AE-001"}, "20261009") == "KW9D_W7A-AE-001_20261009.adi", "SOTA log name");
    CHECK(overlay({{"STATION_CALLSIGN", "KW9D"}, {"MY_GRIDSQUARE", "EN52"}}, {{"my_gridsquare", "EN52wa"}, {"MY_SIG", "POTA"}}) ==
              FieldList({{"STATION_CALLSIGN", "KW9D"}, {"MY_GRIDSQUARE", "EN52wa"}, {"MY_SIG", "POTA"}}),
          "overlay: the profile wins, new fields follow");

    // A profile's logbook accounts: kept as APP_ADIFLINT_LINK_<ID>, never written with a QSO.
    portable.setLink("qrz-logbook", "W1AW");
    portable.setLink("lotw", "*");
    text = profilesText({portable}, "0.10", "20261009 120000");
    back = parseProfiles(text);
    CHECK(text.find("<APP_ADIFLINT_LINK_QRZ_LOGBOOK:4>W1AW") != std::string::npos && lint(text).errors == 0 && back.size() == 1 &&
              back[0].link("qrz-logbook") == "W1AW" && back[0].link("lotw") == "*" && back[0].get("APP_ADIFLINT_LINK_LOTW").empty(),
          "profile links round trip:\n%s", text.c_str());
    portable.setLink("lotw", "");
    CHECK(portable.link("lotw").empty() && portable.links.size() == 1, "an empty link is chosen by the callsign again");

    // Fields as typed in Settings.
    std::string problem;
    CHECK(normalizeProfileField("MY_GRIDSQUARE", " en52WA ", &problem) == "EN52wa" && problem.empty(), "grid case");
    CHECK(normalizeProfileField("STATION_CALLSIGN", "kw9d/p", &problem) == "KW9D/P" && problem.empty(), "callsign upper case");
    normalizeProfileField("MY_GRIDSQUARE", "EN5", &problem);
    CHECK(problem.find("Maidenhead") != std::string::npos, "a bad grid: %s", problem.c_str());
    normalizeProfileField("TX_PWR", "five", &problem);
    CHECK(problem.find("number of watts") != std::string::npos, "power not a number: %s", problem.c_str());
    CHECK(normalizeProfileField("MY_RIG", " QMX ", &problem) == "QMX" && problem.empty(), "rig kept as typed, trimmed");
    std::vector<StationProfile> two{home, portable};
    CHECK(profileNameProblem(two, 0, "Portable, T1").find("Another profile") == 0 && profileNameProblem(two, 1, "Portable, T1").empty() &&
              profileNameProblem(two, 0, "  ").find("needs a name") != std::string::npos,
          "profile names: unique, not empty");
    CHECK(newProfileName(two) == "Profile 3", "new profile name: %s", newProfileName(two).c_str());
}

static void testServices() {
    using namespace adif::services;
    // ClubsOTA: the envelope its docs give (clubsota.app/api/docs, 2026-11-07).
    ClubsotaReply c = parseClubsotaReply(R"({"ok":true,"data":{"callsign":"KW9D"},"meta":{}})");
    CHECK(c.ok && c.callsign == "KW9D" && c.error.empty(), "ClubsOTA success");
    c = parseClubsotaReply(R"({"ok":false,"error":"Token lacks scope","code":"FORBIDDEN","details":{}})");
    CHECK(!c.ok && c.error == "Token lacks scope" && c.code == "FORBIDDEN", "ClubsOTA error: %s", c.error.c_str());
    CHECK(!parseClubsotaReply("<html>").ok, "ClubsOTA: not JSON");
    CHECK(clubsotaSpotJson("KW9D", "US-0016", "14.062", "CW", "") ==
              R"({"activator_callsign":"KW9D","park_reference":"US-0016","frequency":"14.062","mode":"CW"})",
          "ClubsOTA spot as its docs' example: %s", clubsotaSpotJson("KW9D", "US-0016", "14.062", "CW", "").c_str());
    CHECK(clubsotaSpotJson("KW9D", "US-0016", "7.040", "CW", "also US-1234").find(R"("comments":"also US-1234")") != std::string::npos,
          "ClubsOTA spot comments");
    // eQSL.info: its envelope and fields (www.eqsl.info, eQSL Public API, 2026-11-07).
    EqslInfoReply e =
            parseEqslInfoReply(R"({"data":{"id":"u1","callsign":"KW9D","display_name":"Andy"},"error":null,"meta":{"request_id":"req_1"}})");
    CHECK(e.ok && e.callsign == "KW9D", "eQSL.info /me");
    e = parseEqslInfoReply(R"({"data":{"parsed":3,"imported":2,"skipped_duplicates":1,"invalid":0},"error":null,"meta":{}})");
    CHECK(e.ok && e.parsed == 3 && e.imported == 2 && e.skippedDuplicates == 1 && e.invalid == 0, "eQSL.info import counts");
    e = parseEqslInfoReply(R"({"data":null,"error":{"code":"unauthorized","message":"Invalid API key"},"meta":{}})");
    CHECK(!e.ok && e.code == "unauthorized" && e.message == "Invalid API key", "eQSL.info error: %s", e.message.c_str());
    // DxQSO: the upload reply its demo shows (demo.dxqso.net, 2026-11-07).
    DxqsoReply d = parseDxqsoReply(R"({"message":"QSOs processed","inserted":1,"updated":0,"rejected":0,"results":[{"action":"inserted"}]})", 200);
    CHECK(d.ok && d.inserted == 1 && d.updated == 0 && d.rejected == 0 && d.message == "QSOs processed", "DxQSO upload reply");
    d = parseDxqsoReply("", 403);
    CHECK(!d.ok && d.message == "HTTP 403", "DxQSO refusal without a body");
    // HRDLog.net On Air: the specification's request and reply (revision 4, 2012-03-13).
    CHECK(hrdlogOnAirBody("KW9D", "0000000000", "ADIF Lint", 7100000, "USB", "QMX") ==
              "Callsign=KW9D&Code=0000000000&App=ADIF%20Lint&Frequency=7100000&Mode=USB&Radio=QMX",
          "On Air body: %s", hrdlogOnAirBody("KW9D", "0000000000", "ADIF Lint", 7100000, "USB", "QMX").c_str());
    CHECK(hrdlogOnAirBody("KW9D", "c", "a", 14074000, "FT8", "", "KW9D/P").find("&Station=KW9D%2FP") != std::string::npos,
          "On Air: another station callsign goes as Station");
    HrdlogReply on =
            parseHrdlogOnAirReply(R"(<?xml version="1.0" ?><HrdLog xmlns="http://xml.hrdlog.com"><OnAir><insert>OK</insert></OnAir></HrdLog>)");
    CHECK(on.ok && !on.duplicate, "On Air accepted");
    on = parseHrdlogOnAirReply(R"(<HrdLog xmlns="http://xml.hrdlog.com"><OnAir><error>Unknown user</error></OnAir></HrdLog>)");
    CHECK(!on.ok && on.unknownUser, "On Air: a wrong callsign or code");
    // OpenHamClock's QSO layer (docs/API.md, 2026-11-07).
    std::string q = openHamClockQsoJson("JA1ABC", "PM95", "14.074", "20m", "FT8", "20261107", "1234");
    CHECK(q == R"({"call":"JA1ABC","grid":"PM95","freq":14.074,"band":"20m","mode":"FT8","timestamp":"2026-11-07T12:34:00Z"})",
          "OpenHamClock QSO: %s", q.c_str());
    CHECK(openHamClockQsoJson("JA1ABC", "", "14.074", "20m", "FT8", "20261107", "1234").empty(), "no grid, no QSO for the map");
    OpenHamClockReply o = parseOpenHamClockReply(R"({ "ok": true, "accepted": 2, "rejected": 0, "stored": 2 })", 200);
    CHECK(o.ok && o.accepted == 2 && o.stored == 2, "OpenHamClock accepted");
    o = parseOpenHamClockReply("", 401);
    CHECK(!o.ok && o.message == "it needs its write key", "OpenHamClock without its key: %s", o.message.c_str());

    // ClubsOTA's activation logs: one per park, a two-fer in each of its parks, the @location dropped.
    std::string parks = "h\n<EOH>\n"
                        "<CALL:4>K1AB <QSO_DATE:8>20261107 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <MY_POTA_REF:7>US-1234 <EOR>\n"
                        "<CALL:4>K1AC <QSO_DATE:8>20261107 <TIME_ON:4>1201 <BAND:3>20m <MODE:2>CW <MY_POTA_REF:27>US-1234@US-ME,US-5678@US-ME <EOR>\n"
                        "<CALL:4>K1AD <QSO_DATE:8>20261107 <TIME_ON:4>1202 <BAND:3>20m <MODE:2>CW <EOR>\n"
                        "<CALL:4>K1AE <QSO_DATE:8>20261107 <TIME_ON:4>1203 <BAND:3>20m <MODE:2>CW <MY_SIG:4>POTA <MY_SIG_INFO:7>US-5678 <EOR>\n";
    adif::LintResult pr = lintModel(parks);
    std::vector<int> all;
    for (size_t gi = 0; gi < pr.model.groups.size(); ++gi)
        if (!pr.model.groups[gi].header) all.push_back((int)gi);
    std::vector<ParkLog> logs = clubsotaParkLogs(parks, pr.model, all);
    CHECK(logs.size() == 2 && logs[0].park == "US-1234" && logs[0].groups.size() == 2 && logs[1].park == "US-5678" && logs[1].groups.size() == 2,
          "ClubsOTA park logs: %zu", logs.size());
    std::vector<adif::UploadItem> cotaItems = adif::uploadItems(parks, pr.model, adif::UploadService::ClubsOTA);
    CHECK(cotaItems.size() == 3, "ClubsOTA lists only the QSOs from parks you activated: %zu", cotaItems.size());
    CHECK(clubsotaLogJson("<EOH>\n", "US-1234") == R"({"adif":"<EOH>\n","park_reference":"US-1234"})", "ClubsOTA log JSON");
    c = parseClubsotaReply(R"({"ok":true,"data":{"id":42,"mutable_until":"2026-12-07T12:00:00Z","parse_errors":[{"line":3}]},"meta":{}})");
    CHECK(c.ok && c.logId == "42" && c.mutableUntil == "2026-12-07T12:00:00Z" && c.parseErrors == 1, "ClubsOTA log reply");
    CHECK(std::string(adif::uploadFields(adif::UploadService::EqslInfo).status) == "APP_ADIFLINT_EQSLINFO_QSO_UPLOAD_STATUS" &&
              std::string(adif::uploadFields(adif::UploadService::Wavelog).date) == "APP_ADIFLINT_WAVELOG_QSO_UPLOAD_DATE" &&
              std::string(adif::uploadServiceName(adif::UploadService::ClubsOTA)) == "ClubsOTA",
          "the new services' status fields and names");
    // The status fields aren't sent to the services.
    std::string withStatus = "h\n<EOH>\n<CALL:4>K1AB <QSO_DATE:8>20261107 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW "
                             "<APP_ADIFLINT_EQSLINFO_QSO_UPLOAD_STATUS:1>Y <EOR>\n";
    adif::LintResult wr = lintModel(withStatus);
    CHECK(adif::recordAdi(withStatus, wr.model, 1).find("EQSLINFO") == std::string::npos, "status fields stay out of uploads");

    // Wavelog: the v1 API's requests and replies (docs.wavelog.org and its Api.php, 2026-11-07).
    CHECK(wavelogQsoJson("wl0123456789abc", "1", "<call:4>K1AB <eor>") ==
              R"({"key":"wl0123456789abc","station_profile_id":"1","type":"adif","string":"<call:4>K1AB <eor>"})",
          "Wavelog QSO JSON");
    WavelogReply w = parseWavelogReply(R"({"status":"created","type":"adif","string":"","adif_count":1,"adif_errors":0,"messages":[]})");
    CHECK(w.created && !w.duplicate && w.count == 1, "Wavelog created");
    w = parseWavelogReply(R"({"status":"abort","type":"adif","string":"","adif_count":1,"adif_errors":1,"messages":["Date/Time: 2026-10-06 22:50 Callsign: K1AB Band: 20m Duplicate for K1AB<br>"]})");
    CHECK(!w.created && w.duplicate && w.message.find("Duplicate for K1AB") != std::string::npos, "Wavelog duplicate: %s", w.message.c_str());
    w = parseWavelogReply(R"({"status":"failed","reason":"missing or wrong api key"})");
    CHECK(!w.created && !w.duplicate && w.message == "missing or wrong api key", "Wavelog key refused: %s", w.message.c_str());
    bool valid = false;
    std::string rights, why;
    CHECK(parseWavelogAuth("<auth><status>Valid</status><rights>rw</rights></auth>", &valid, &rights, &why) && valid && rights == "rw",
          "Wavelog auth valid");
    CHECK(parseWavelogAuth("<auth><message>Key Invalid - either not found or disabled</message></auth>", &valid, &rights, &why) && !valid &&
              why == "Key Invalid - either not found or disabled",
          "Wavelog auth invalid");
    CHECK(!parseWavelogAuth("<html></html>", &valid, &rights, &why), "Wavelog auth: not Wavelog");

    // eQSL.info's export: your QSOs; one the log has is marked as on eQSL.info.
    std::string exportAdi = "eQSL.info export\n<EOH>\n<CALL:4>K1AB <QSO_DATE:8>20261107 <TIME_ON:4>1200 <BAND:3>20m <MODE:3>FT8 <EOR>\n";
    adif::LintResult er = lintModel(exportAdi);
    std::vector<adif::SiteQso> eq = adif::siteQsos(adif::ImportSite::EqslInfo, exportAdi, er.model, "20261107");
    CHECK(eq.size() == 1 && eq[0].call == "K1AB" && !eq[0].confirmed && eq[0].update["APP_ADIFLINT_EQSLINFO_QSO_UPLOAD_STATUS"] == "Y" &&
              eq[0].mode == "FT8",
          "eQSL.info export QSO (mode %s)", eq.empty() ? "" : eq[0].mode.c_str());

    // DxQSO's download: pages joined (a later page's header dropped); a QSO is marked as in DxQSO, its own APP_ fields left out.
    std::string page1 = "DxQSO\n<ADIF_VER:5>3.1.4 <EOH>\n<CALL:5>K1DXQ <QSO_DATE:8>20261006 <TIME_ON:4>2205 <BAND:3>20m <MODE:3>SSB "
                        "<APP_DXQSO_ID:4>9001 <EOR>\n";
    std::string page2 = "DxQSO\n<ADIF_VER:5>3.1.4 <EOH>\n<CALL:5>W2DXQ <QSO_DATE:8>20261006 <TIME_ON:4>2230 <BAND:3>40m <MODE:2>CW <EOR>\n";
    std::string joined = dxqsoPageRecords(page1, true) + dxqsoPageRecords(page2, false);
    CHECK(joined.find("<EOH>") == joined.rfind("<EOH>") && joined.find("W2DXQ") != std::string::npos, "DxQSO pages joined: %s", joined.c_str());
    std::string bare = "<CALL:4>K1AB <EOR>\n";
    CHECK(dxqsoPageRecords(bare, false) == bare, "a page of records only is kept whole");
    adif::LintResult dr = lintModel(joined);
    std::vector<adif::SiteQso> dq = adif::siteQsos(adif::ImportSite::DxQSO, joined, dr.model, "20261107");
    bool noApp = true;
    for (const adif::SiteQso &q : dq)
        for (const auto &kv : q.fields) noApp &= kv.first.rfind("APP_DXQSO", 0) != 0;
    CHECK(dq.size() == 2 && dq[1].call == "W2DXQ" && dq[0].update["APP_ADIFLINT_DXQSO_QSO_UPLOAD_STATUS"] == "Y" && noApp && !dq[0].confirmed,
          "DxQSO download QSOs (%zu)", dq.size());
    CHECK(std::string(adif::importSiteName(adif::ImportSite::DxQSO)) == "DxQSO" && adif::kImportSites == 5, "DxQSO import site");
}

// Sync's engine: limits, the token bucket, failures, backoff, the planner, and the pipelines kept in ADIFLint.ini.
static void testSyncEngine() {
    namespace sy = adif::sync;
    CHECK(sy::limitsFor("wrl").perMinute == 60 && sy::limitsFor("wrl").perDay == 5000 && sy::limitsFor("qrzcq-log").minSeconds == 60 &&
              sy::limitsFor("clublog").perMinute == 60 && sy::limitsFor("clublog").perDay == 1000 && sy::limitsFor("clublog").batchAt == 2 &&
              sy::limitsFor("nobody").minSeconds == 1,
          "each service's documented limits; one a second for one nobody documented");
    sy::TokenBucket qrzcq = sy::bucketFor(sy::limitsFor("qrzcq-log"));
    CHECK(qrzcq.take(0) && !qrzcq.take(10) && std::fabs(qrzcq.waitFor(10) - 50) < 0.01 && qrzcq.take(60), "QRZCQ: once a minute");
    sy::TokenBucket eqi = sy::bucketFor(sy::limitsFor("eqsl-info"));
    CHECK(eqi.take(0) && !eqi.take(0.2) && eqi.take(0.5), "eQSL.info: two a second (120 a minute)");
    CHECK(sy::classify(200, false, false) == sy::Outcome::Sent && sy::classify(409, false, true) == sy::Outcome::Sent &&
              sy::classify(403, false, false) == sy::Outcome::Stop && sy::classify(401, false, false) == sy::Outcome::Stop &&
              sy::classify(429, false, false) == sy::Outcome::Retry && sy::classify(503, false, false) == sy::Outcome::Retry &&
              sy::classify(0, true, false) == sy::Outcome::Retry && sy::classify(400, false, false) == sy::Outcome::Drop,
          "failures: sent, stop (a refused credential), retry, drop");
    CHECK(sy::backoffSeconds(1, 0) == 30 && sy::backoffSeconds(1, 1) == 60 && sy::backoffSeconds(2, 0.5) == 90 &&
              sy::backoffSeconds(9, 1) == 3600 && sy::backoffSeconds(3, 0.2, 120) == 120,
          "backoff: a minute doubling to an hour, half of it random; Retry-After wins");
    // The planner.
    sy::Schedule asLogged;
    sy::DestinationState d;
    d.waiting = 1, d.oldestWaiting = 1000, d.newestWaiting = 1000;
    const sy::Limits &qrz = sy::limitsFor("qrz-logbook"), &clublog = sy::limitsFor("clublog");
    sy::Plan pl = sy::plan(asLogged, qrz, d, 1000, 600);
    CHECK(pl.due && !pl.batch && pl.why == "as logged", "as logged: due at once");
    d.lastSent = 999.5;
    pl = sy::plan(asLogged, qrz, d, 1000, 600);
    CHECK(!pl.due && pl.at == 1000.5, "the service's rate first (%g)", pl.at);
    d.lastSent = 0;
    sy::Schedule held = asLogged;
    held.holdMinutes = 2;
    pl = sy::plan(held, qrz, d, 1060, 600);
    CHECK(!pl.due && pl.at == 1120 && pl.why == "waiting for the 2-minute hold", "a hold: %s at %g", pl.why.c_str(), pl.at);
    sy::Schedule session;
    session.timing = sy::Timing::EndOfSession;
    d.waiting = 3, d.newestWaiting = 1300;
    pl = sy::plan(session, clublog, d, 1500, 600);
    CHECK(!pl.due && pl.at == 1300 + 20 * 60 && pl.batch, "end of session: after a quiet 20 minutes, as one batch");
    d.sessionEnded = true;
    CHECK(sy::plan(session, clublog, d, 1500, 600).due, "end of session: Sync stopped");
    d.sessionEnded = false;
    sy::Schedule every;
    every.timing = sy::Timing::EveryMinutes, every.everyMinutes = 5;  // 15 at least
    d.lastSent = 2000;
    pl = sy::plan(every, clublog, d, 2100, 600);
    CHECK(!pl.due && pl.at == 2000 + 15 * 60 && pl.why == "every 15 minutes", "every N minutes, 15 at least");
    sy::Schedule daily;
    daily.timing = sy::Timing::Daily, daily.dailyAt = "23:00";
    d.lastSent = 0;
    pl = sy::plan(daily, clublog, d, 100000, 22 * 60);
    CHECK(!pl.due && pl.at == 100000 + 3600, "daily: later today");
    CHECK(sy::plan(daily, clublog, d, 100000, 23 * 60 + 10).due, "daily: its time came");
    d.lastSent = 100000 - 600;
    pl = sy::plan(daily, clublog, d, 100000, 23 * 60 + 10);
    CHECK(!pl.due && pl.at == 100000 + (1440 - (23 * 60 + 10) + 23 * 60) * 60, "daily: done today, so tomorrow");
    d.lastSent = 0, d.retryAt = 5000;
    pl = sy::plan(asLogged, qrz, d, 3000, 600);
    CHECK(!pl.due && pl.at == 5000 && pl.why == "retrying after a failure", "after a failure, not before its retry");
    d.retryAt = 0, d.stopped = true;
    CHECK(!sy::plan(asLogged, qrz, d, 3000, 600).due, "a refused credential: stopped");
    d.stopped = false, d.waiting = 30;
    CHECK(sy::plan(asLogged, clublog, d, 3000, 600).batch, "a backlog goes as one batch where the service takes them (Club Log: two or more)");
    d.waiting = 1;
    CHECK(!sy::plan(asLogged, clublog, d, 3000, 600).batch, "one QSO just made: one request");
    sy::Schedule ask;
    ask.timing = sy::Timing::OnRequest;
    CHECK(!sy::plan(ask, qrz, d, 3000, 600).due, "only when asked");
    // The pipelines, kept and read back (their summary is the plugin's, in sentences to translate: Services/Sync.mm).
    std::map<std::string, std::string> ini;
    sy::Pipeline p;
    p.id = sy::newId({});
    p.name = "FT8 log";
    p.sources = {"a1", "a3"};
    p.steps = {"station", "country"};
    sy::Destination log, club, qrzDest, book;
    log.kind = "log", log.target = "/logs/FT8.adi";
    book.kind = "logbook", book.target = "1";
    qrzDest.kind = "account", qrzDest.target = "qrz-logbook";
    club.kind = "account", club.target = "clublog", club.schedule.timing = sy::Timing::EndOfSession;
    p.destinations = {log, book, qrzDest, club};
    sy::save({p}, [&](const std::string &k, const std::string &v) { ini[k] = v; });
    std::vector<sy::Pipeline> back = sy::load([&](const std::string &k) { return ini.count(k) ? ini[k] : std::string(); });
    CHECK(back.size() == 1 && back[0].id == "p1" && back[0].sources.size() == 2 && back[0].destinations.size() == 4 &&
              back[0].destinations[3].schedule.timing == sy::Timing::EndOfSession && back[0].destinations[0].target == "/logs/FT8.adi",
          "a pipeline kept and read back");

    // Sources and steps kept one key each: a file's path and a field's value may hold commas; the comma lists an earlier version kept still read.
    sy::Pipeline q;
    q.id = "p2";
    q.sources = {"a1", "file:/Users/me/Logs/Home, portable.adi"};
    q.steps = {"station", "add:COMMENT=FT8, via Sync", "remove:APP_N1MM_ID", "set:MY_RIG=IC-705", "park", "program"};
    std::map<std::string, std::string> ini2;
    sy::save({q}, [&](const std::string &k, const std::string &v) { ini2[k] = v; });
    std::vector<sy::Pipeline> back2 = sy::load([&](const std::string &k) { return ini2.count(k) ? ini2[k] : std::string(); });
    CHECK(back2.size() == 1 && back2[0].sources == q.sources && back2[0].steps == q.steps && ini2["sync.p2.sourceCount"] == "2" &&
              sy::isFileSource(back2[0].sources[1]) && sy::fileOf(back2[0].sources[1]) == "/Users/me/Logs/Home, portable.adi" &&
              !sy::isFileSource("a1"),
          "sources and steps kept one key each, commas and all");
    std::map<std::string, std::string> legacy = {{"syncPipelines", "p3"}, {"sync.p3.sources", "a1,a2"}, {"sync.p3.steps", "station,country"}};
    std::vector<sy::Pipeline> old = sy::load([&](const std::string &k) { return legacy.count(k) ? legacy[k] : std::string(); });
    CHECK(old.size() == 1 && old[0].sources.size() == 2 && old[0].steps.size() == 2, "the older comma lists still read");

    // Steps: parsed and written back; adding (unless a value is there, or replacing), removing.
    sy::Step add = sy::parseStep("add: my_rig =IC-705"), set = sy::parseStep("set:COMMENT=a=b"), rem = sy::parseStep("remove:app_x");
    CHECK(add.kind == "add" && add.field == "MY_RIG" && add.value == "IC-705" && !add.replace && set.replace && set.value == "a=b" &&
              rem.kind == "remove" && rem.field == "APP_X" && sy::parseStep("add:bad name=1").kind.empty() &&
              sy::parseStep("nonsense").kind.empty() && sy::parseStep("add:=").kind == "add" && sy::parseStep("remove:").kind == "remove" &&
              sy::stepText(add) == "add:MY_RIG=IC-705" && sy::stepText(set) == "set:COMMENT=a=b",
          "steps parsed and written back");
    adif::FieldList qso = {{"CALL", "K1AB"}, {"MY_RIG", "FT-891"}, {"APP_X", "1"}};
    sy::applyFieldStep(add, qso);
    sy::applyFieldStep(set, qso);
    sy::applyFieldStep(rem, qso);
    auto val = [&](const char *n) {
        for (const auto &f : qso)
            if (f.first == n) return f.second;
        return std::string("(none)");
    };
    CHECK(val("MY_RIG") == "FT-891" && val("COMMENT") == "a=b" && val("APP_X") == "(none)", "add keeps a value there; set replaces; remove removes");

    // Park and program data from the spots: the station's newest spot on its band, from an hour before the QSO.
    auto spot = [](adif::SpotSource src, const char *call, const char *band, long long epoch, const char *program, const char *ref) {
        adif::Spot sp;
        sp.source = src, sp.activator = call, sp.band = band, sp.epoch = epoch, sp.program = program, sp.khz = "14062", sp.mode = "CW";
        sp.reference = ref, sp.refs = {ref};
        return sp;
    };
    long long at = 1793275200;  // 2026-10-29 12:00:00 UTC
    std::vector<adif::Spot> spots = {spot(adif::SpotSource::Pota, "N0POT", "20m", at - 600, "POTA", "US-1234"),
                                     spot(adif::SpotSource::Pota, "N0POT", "40m", at - 300, "POTA", "US-9999"),  // another band
                                     spot(adif::SpotSource::Spothole, "G4SOT", "20m", at - 120, "SOTA", "G/LD-001"),
                                     spot(adif::SpotSource::Pota, "W1OLD", "20m", at - 7200, "POTA", "US-0001")};  // two hours before
    adif::FieldList hunted = {{"CALL", "N0POT/P"}, {"QSO_DATE", "20261029"}, {"TIME_ON", "1200"}, {"BAND", "20m"}};
    sy::activationFromSpots(hunted, spots, true);
    adif::FieldList summit = {{"CALL", "G4SOT"}, {"QSO_DATE", "20261029"}, {"TIME_ON", "1201"}, {"BAND", "20M"}};
    sy::activationFromSpots(summit, spots, false);
    adif::FieldList late = {{"CALL", "W1OLD"}, {"QSO_DATE", "20261029"}, {"TIME_ON", "1200"}, {"BAND", "20m"}};
    sy::activationFromSpots(late, spots, true);
    auto in = [](const adif::FieldList &f, const char *n) {
        for (const auto &x : f)
            if (x.first == n) return x.second;
        return std::string();
    };
    CHECK(in(hunted, "POTA_REF") == "US-1234" && in(hunted, "SIG") == "POTA" && in(summit, "SOTA_REF") == "G/LD-001" &&
              in(summit, "POTA_REF").empty() && in(late, "POTA_REF").empty(),
          "park and program data from the spots: %s / %s", in(hunted, "POTA_REF").c_str(), in(summit, "SOTA_REF").c_str());
    adif::FieldList sigOnly = {{"CALL", "K1AB"}, {"SIG", "wwff"}, {"SIG_INFO", "kff-1234"}};
    sy::programRefs(sigOnly, true);
    CHECK(in(sigOnly, "WWFF_REF") == "KFF-1234", "SIG and SIG_INFO into the program's own field");
    // A POTA park's place: its grid and its state.
    adif::PotaParks parks;
    parks.load("reference,name,active,entityId,locationDesc,latitude,longitude,grid\nUS-1234,Test Park,1,291,US-IL,41.8781,-87.6298,EN61\n");
    adif::FieldList inPark = {{"CALL", "N0POT"}, {"POTA_REF", "US-1234"}};
    sy::parkPlace(inPark, parks);
    CHECK(in(inPark, "GRIDSQUARE") == "EN61ev" && in(inPark, "STATE") == "IL" && sy::gridOf(41.8781, -87.6298) == "EN61ev",
          "the park's place: %s %s", in(inPark, "GRIDSQUARE").c_str(), in(inPark, "STATE").c_str());
}

// The local database: logbooks, QSOs kept once, spots kept for a while, backup and restore.
static void testDatabase() {
    namespace dbn = adif::db;
    char tmpl[] = "/tmp/adiflint-db-XXXXXX";
    std::string dir = mkdtemp(tmpl) ? tmpl : "/tmp";
    std::string path = dir + "/ADIFLint.sqlite", backup = dir + "/backup.sqlite", error;
    dbn::Database d;
    CHECK(d.open(path, &error) && d.schemaVersion() == dbn::kSchemaVersion && d.logbooks().empty(), "a new database (%s)", error.c_str());
    long long home = d.createLogbook("Home", "kw9d", "2026-11-08T12:00:00Z", &error);
    CHECK(home > 0 && d.createLogbook("HOME", "", "2026-11-08T12:00:00Z", &error) < 0 && error.find("already") != std::string::npos,
          "a logbook; the same name twice refused (%s)", error.c_str());
    long long pota = d.createLogbook("POTA", "KW9D", "2026-11-08T12:00:00Z", &error);
    std::vector<adif::FieldList> recs = {
        {{"CALL", "K1AB"}, {"QSO_DATE", "20261108"}, {"TIME_ON", "140215"}, {"BAND", "20m"}, {"MODE", "FT8"}, {"FREQ", "14.074"}},
        {{"CALL", "k1ab"}, {"QSO_DATE", "20261108"}, {"TIME_ON", "1402"}, {"BAND", "20M"}, {"MODE", "ft8"}},  // the same QSO again
        {{"CALL", "DL1XY"}, {"QSO_DATE", "20261107"}, {"TIME_ON", "0900"}, {"BAND", "40m"}, {"MODE", "CW"}, {"STATION_CALLSIGN", "KW9D"}},
        {{"QSO_DATE", "20261107"}, {"BAND", "40m"}},  // no call: not a QSO
    };
    dbn::AddResult r = d.addQsos(home, recs, "WSJT-X", "2026-11-08T14:03:00Z", &error);
    CHECK(r.added == 2 && r.duplicates == 1 && d.qsoCount(home) == 2 && d.qsoCount(pota) == 0, "QSOs kept once by identity (%zu added, %zu again)",
          r.added, r.duplicates);
    CHECK(dbn::qsoKey(recs[0]) == "K1AB|20261108|1402|20M|FT8" && dbn::qsoKey(recs[3]).empty(), "a QSO's identity");
    std::vector<adif::FieldList> back = d.qsos(home);
    auto get = [](const adif::FieldList &f, const char *name) {
        for (const auto &p : f)
            if (p.first == name) return p.second;
        return std::string();
    };
    CHECK(back.size() == 2 && get(back[0], "CALL") == "DL1XY" && get(back[1], "FREQ") == "14.074", "read back, oldest first");
    std::string out = d.exportAdif(home, "1.0", "20261108 140500");
    CHECK(out.find("<PROGRAMID:9>ADIF Lint") != std::string::npos && out.find("<EOH>") != std::string::npos &&
              out.find("<CALL:4>K1AB") != std::string::npos && out.find("<CALL:5>DL1XY") != std::string::npos,
          "exported as ADIF:\n%s", out.c_str());
    CHECK(out.find("\n\n") == std::string::npos && out.size() > 6 && out.compare(out.size() - 6, 6, "<EOR>\n") == 0 &&
              std::count(out.begin(), out.end(), '\n') == 8,
          "a line each: the heading, the header's five and the two QSOs, no blank line between:\n%s", out.c_str());
    std::vector<dbn::Logbook> books = d.logbooks();
    CHECK(books.size() == 2 && books[0].name == "Home" && books[0].callsign == "KW9D" && books[0].qsos == 2 && books[0].lastQso == "20261108",
          "the logbooks, with counts");
    CHECK(d.renameLogbook(pota, "Parks", &error) && !d.renameLogbook(pota, "home", &error), "renamed; not to another's name");
    // Spots: kept once (source, key, time), the older ones removed.
    adif::Spot a, b;
    a.source = adif::SpotSource::Cluster, a.key = "c1", a.epoch = 1000, a.activator = "VK9XX", a.khz = "14025.0", a.band = "20m", a.mode = "CW";
    b.source = adif::SpotSource::PskReporter, b.key = "p1", b.epoch = 5000, b.activator = "JA1ABC", b.hasSnr = true, b.snr = -12;
    CHECK(d.addSpots({a, b}, 6000, &error) == 2 && d.addSpots({a}, 6100, &error) == 0 && d.spotCount() == 2 && d.oldestSpot() == 6000,
          "spots kept once");
    a.key = "c2";
    d.addSpots({a}, 1000, &error);
    CHECK(d.pruneSpots(5000) == 1 && d.spotCount() == 2, "the older spots removed");
    std::string problem;
    CHECK(d.integrityOk(&problem), "integrity: %s", problem.c_str());
    // Backup, then restore after a change.
    CHECK(d.backupTo(backup, "2026-11-08T15:00:00Z", nullptr, &error), "backed up (%s)", error.c_str());
    dbn::BackupInfo info;
    CHECK(dbn::Database::readBackup(backup, &info, &error) && info.version == dbn::kSchemaVersion && info.logbooks == 2 && info.qsos == 2 &&
              info.spots == 2 && info.created == "2026-11-08T15:00:00Z",
          "a backup read without changing it (%s)", error.c_str());
    CHECK(d.deleteLogbook(home, &error) && d.logbooks().size() == 1 && d.qsoCount(home) == 0, "a logbook deleted, with its QSOs");
    CHECK(d.restoreFrom(backup, &error) && d.logbooks().size() == 2 && d.qsoCount(home) == 2, "restored from the backup (%s)", error.c_str());
    CHECK(!dbn::Database::readBackup(dir + "/missing.sqlite", &info, &error), "not a backup: refused");
    d.close();
    dbn::Database again;
    CHECK(again.open(path, &error) && again.logbooks().size() == 2 && again.spotCount() == 2, "kept on disk, opened again");
    again.close();
    // A database from a newer ADIF Lint isn't touched.
    {
        dbn::Database newer;
        std::string newerPath = dir + "/newer.sqlite";
        newer.open(newerPath, &error);
        newer.close();
        sqlite3 *raw = nullptr;
        sqlite3_open(newerPath.c_str(), &raw);
        sqlite3_exec(raw, "PRAGMA user_version = 99;", nullptr, nullptr, nullptr);
        sqlite3_close(raw);
        CHECK(!newer.open(newerPath, &error) && error.find("newer") != std::string::npos, "a newer schema refused: %s", error.c_str());
    }
    // A version 1 database (before Sync's outbox) is brought up to date, its logbooks kept.
    {
        std::string oldPath = dir + "/old.sqlite";
        dbn::Database old;
        old.open(oldPath, &error);
        old.createLogbook("Old", "", "2026-11-08T12:00:00Z", &error);
        old.close();
        sqlite3 *raw = nullptr;
        sqlite3_open(oldPath.c_str(), &raw);
        sqlite3_exec(raw, "DROP TABLE seen; DROP TABLE deliveries; DROP TABLE outbox; PRAGMA user_version = 1;", nullptr, nullptr, nullptr);
        sqlite3_close(raw);
        CHECK(old.open(oldPath, &error) && old.schemaVersion() == dbn::kSchemaVersion && old.logbooks().size() == 1 &&
                  old.outboxAdd("p1", "/l.adi", {recs[0]}, {"account:clublog"}, 100, &error) == 1,
              "version 1 migrated to %d (%s)", dbn::kSchemaVersion, error.c_str());
    }

    // Sync's outbox: each QSO once per pipeline, a state per destination.
    {
        dbn::Database o;
        CHECK(o.open(dir + "/outbox.sqlite", &error), "outbox database (%s)", error.c_str());
        const std::string qrz = "account:qrz-logbook", club = "account:clublog";
        size_t n = o.outboxAdd("p1", "/logs/FT8.adi", {recs[0], recs[2]}, {qrz, club}, 1000, &error);
        size_t again = o.outboxAdd("p1", "/logs/FT8.adi", {recs[1]}, {qrz, club}, 1100, &error);  // recs[1] is recs[0] again
        size_t other = o.outboxAdd("p2", "/logs/Other.adi", {recs[1]}, {qrz}, 1200, &error);      // another pipeline's own
        CHECK(n == 2 && again == 0 && other == 1, "kept once per pipeline (%zu, %zu, %zu)", n, again, other);
        std::vector<dbn::OutboxQso> w = o.outboxWaiting("p1", qrz, 10);
        dbn::OutboxCounts c = o.outboxCounts("p1", qrz);
        CHECK(w.size() == 2 && w[0].qkey == "K1AB|20261108|1402|20M|FT8" && get(w[0].fields, "FREQ") == "14.074" && w[0].arrived == 1000 &&
                  w[0].log == "/logs/FT8.adi" && c.waiting == 2 && c.sent == 0 && c.oldestWaiting == 1000 && c.newestWaiting == 1000,
              "waiting for QRZ.com: %zu, counts %lld", w.size(), c.waiting);
        CHECK(o.outboxWaiting("p1", qrz, 1).size() == 1, "at most the limit");
        // Sent, a retry, dropped.
        CHECK(o.outboxSet({w[0].id}, qrz, dbn::Delivery::Sent, "", 1500, 0, &error) &&
                  o.outboxSet({w[1].id}, qrz, dbn::Delivery::Waiting, "HTTP 503", 1500, 1560, &error),
              "states set (%s)", error.c_str());
        c = o.outboxCounts("p1", qrz);
        std::vector<dbn::OutboxQso> left = o.outboxWaiting("p1", qrz, 10);
        CHECK(c.waiting == 1 && c.sent == 1 && c.lastSent == 1500 && c.retryAt == 1560 && left.size() == 1 && left[0].tries == 1 &&
                  left[0].note == "HTTP 503" && o.outboxCounts("p1", club).waiting == 2,
              "one sent, one to retry at 1560 (%lld); Club Log's own still waiting", c.retryAt);
        o.outboxSet({w[1].id}, qrz, dbn::Delivery::Dropped, "Outside the logbook's dates", 1600, 0, &error);
        CHECK(o.outboxCounts("p1", qrz).dropped == 1 && o.outboxCounts("p1", qrz).waiting == 0, "dropped");
        // Marked in the log once the log can be changed.
        std::vector<dbn::OutboxQso> unmarked = o.outboxUnmarked("/logs/FT8.adi");
        CHECK(unmarked.size() == 1 && unmarked[0].destination == qrz && o.outboxLogs() == std::vector<std::string>{"/logs/FT8.adi"},
              "sent, to be marked in its log");
        CHECK(o.outboxMarked({{unmarked[0].id, qrz}}, &error) && o.outboxUnmarked("/logs/FT8.adi").empty() && o.outboxLogs().empty(), "marked");
        // Pruned only when nothing waits: Club Log still waits for both of p1's.
        CHECK(o.outboxPrune(5000) == 0, "nothing pruned while a destination waits");
        o.outboxSet({w[0].id, w[1].id}, club, dbn::Delivery::Sent, "", 1700, 0, &error);
        std::vector<std::pair<long long, std::string>> marks = {{w[0].id, club}, {w[1].id, club}};
        o.outboxMarked(marks, &error);
        CHECK(o.outboxPrune(500) == 0 && o.outboxPrune(5000) == 2 && o.outboxCounts("p2", qrz).waiting == 1,
              "p1's two pruned once done and old enough; p2's QSO waits on");
        CHECK(o.outboxForget("p2") == 1 && o.outboxCounts("p2", qrz).waiting == 0, "a removed pipeline's outbox forgotten");
        // A local log source: what it has shown, so only what comes later is new.
        const std::string file = "file:/logs/Home.adi";
        std::vector<std::string> first = o.seenNew("p1", file, {"A|1", "B|2"}, &error);
        std::vector<std::string> later = o.seenNew("p1", file, {"A|1", "B|2", "C|3"}, &error);
        CHECK(first.size() == 2 && later == std::vector<std::string>{"C|3"} && o.seenCount("p1", file) == 3 && o.seenCount("p2", file) == 0,
              "a local log's QSOs: only those not seen before are new");
        o.outboxForget("p1");
        CHECK(o.seenCount("p1", file) == 0, "forgotten with its pipeline");
    }
}

// Settings → Applications: the catalog, the instances in ADIFLint.ini, earlier versions' settings for Monitor (Sync Activity then)
// moved, listeners and owners.
static void testApplications() {
    namespace ap = adif::apps;
    CHECK(ap::find("wsjtx") && ap::find("rigctld") && !ap::find("nope") && ap::catalog().size() >= 12, "the catalog");
    for (const ap::App &a : ap::catalog())
        CHECK(*a.name && *a.setup && *a.summary && *a.symbol && (a.port > 0) == ap::usesPort(a.protocol), "%s: complete", a.id);
    std::map<std::string, std::string> ini;
    auto get = [&](const std::string &k) { return ini.count(k) ? ini[k] : std::string(); };
    auto set = [&](const std::string &k, const std::string &v) { ini[k] = v; };
    const std::string wsjtxLog = "/Users/me/Library/Application Support/WSJT-X/wsjtx_log.adi";

    // Nothing set up, in this version or an earlier one: no applications.
    CHECK(ap::load(get, wsjtxLog).empty(), "nothing set up: no applications");
    // An earlier version's settings for Monitor and the radio: WSJT-X and ADIF by default, N1MM switched on, two files, rigctld the radio.
    ini = {{"monitorTarget", "/logs/a.adi"}, {"monitorN1mm", "1"}, {"monitorN1mmPort", "12061"}, {"monitorMulticast", "239.255.0.1"},
           {"monitorAdif", "0"}, {"monitorFiles", wsjtxLog + "|/logs/other.adi"}, {"radioSource", "rigctld"}, {"radioRigctld", "pi.local:4532"}};
    std::vector<ap::Instance> moved = ap::load(get, wsjtxLog);
    CHECK(moved.size() == 5 && moved[0].app == "wsjtx" && moved[0].multicast == "239.255.0.1" && moved[1].app == "n1mm" && moved[1].port == 12061 &&
              !moved[1].radio && moved[2].app == "wsjtx-log" && moved[3].app == "adif-file" && moved[3].path == "/logs/other.adi" &&
              moved[4].app == "rigctld" && moved[4].address == "pi.local:4532",
          "Monitor's settings become applications (%zu)", moved.size());
    CHECK(moved[0].id == "a1" && moved[4].id == "a5" && ap::newId(moved) == "a6", "their ids");
    ap::save(moved, set);
    ini["monitorN1mm"] = "0";  // once the applications are kept, the earlier version's keys aren't read again
    std::vector<ap::Instance> again = ap::load(get, wsjtxLog);
    CHECK(again.size() == 5 && again[1].app == "n1mm" && again[1].on && again[4].address == "pi.local:4532" &&
              ini["applications"] == "a1,a2,a3,a4,a5",
          "kept and read back (%s)", ini["applications"].c_str());
    again.clear();
    ap::save(again, set);
    CHECK(ap::load(get, wsjtxLog).empty(), "every application removed stays removed");
    // MacLoggerDX as the radio.
    ini = {{"monitorMaclogger", "1"}, {"monitorWsjtx", "0"}, {"monitorAdif", "0"}, {"radioSource", "maclogger"}};
    moved = ap::load(get, wsjtxLog);
    CHECK(moved.size() == 1 && moved[0].app == "maclogger" && moved[0].radio, "MacLoggerDX, New QSO's radio");

    // Listeners: WSJT-X and JTDX share 2237; ADIF over UDP and POTACAT 2333; one switched off doesn't open one.
    std::vector<ap::Instance> mine;
    for (const char *id : {"wsjtx", "jtdx", "adif-udp", "potacat", "n1mm", "rigctld", "wsjtx-log"}) {
        ap::Instance i = ap::make(*ap::find(id), mine);
        if (std::string(id) == "wsjtx-log") i.path = wsjtxLog;
        mine.push_back(i);
    }
    mine[4].on = false;
    std::vector<ap::Listener> ls = ap::listeners(mine);
    CHECK(ls.size() == 2 && ls[0].port == 2237 && ls[0].instances.size() == 2 && ls[1].protocol == ap::Protocol::AdifUdp && ls[1].port == 2333 &&
              ls[1].instances.size() == 2,
          "one listener a port (%zu)", ls.size());
    ls = ap::listeners(mine, 47000);
    CHECK(ls[0].port == 47000 && ls[1].port == 47001, "the tests' ports");
    mine[0].multicast = "239.255.0.1";
    CHECK(ap::listeners(mine)[0].multicast == "239.255.0.1", "WSJT-X's multicast group");
    // Owners: by the sender's Id on the WSJT-X port.
    ls = ap::listeners(mine);
    const ap::Instance *o = ap::owner(mine, ls[0], "WSJT-X - IC7300");
    CHECK(o && o->app == "wsjtx", "WSJT-X with a rig name is WSJT-X's");
    o = ap::owner(mine, ls[0], "JTDX");
    CHECK(o && o->app == "jtdx", "JTDX's");
    mine[1].on = false;
    o = ap::owner(mine, ap::listeners(mine)[0], "JTDX");
    CHECK(o && o->app == "jtdx" && !o->on, "JTDX switched off: found, so its messages are dropped");
    o = ap::owner(mine, ap::listeners(mine)[0], "MSHV");
    CHECK(o && o->app == "wsjtx", "another program: the first on");
    o = ap::owner(mine, ls[1], "");
    CHECK(o && o->app == "adif-udp", "ADIF over UDP: the first on");
    // Problems; ports.
    ap::Instance bad = ap::make(*ap::find("wsjtx"), {});
    bad.multicast = "10.0.0.1";
    CHECK(!ap::problem(bad).empty() && ap::listeners({bad}).empty(), "not a multicast group: no listener");
    CHECK(!ap::problem(ap::make(*ap::find("adif-file"), {})).empty(), "a file to watch needs its file");
    CHECK(ap::portOf(mine[5]) == 4532 && ap::make(*ap::find("rigctld"), {}).address == "127.0.0.1:4532", "rigctld's port from its address");
    // WSJT-X's header Id.
    std::string msg = std::string("\xad\xbc\xcb\xda", 4) + std::string("\0\0\0\x02", 4) + std::string("\0\0\0\x05", 4) +
                      std::string("\0\0\0\x04", 4) + "JTDX";
    CHECK(ap::wsjtxClientId(msg) == "JTDX" && ap::wsjtxClientId("{\"type\":\"LOG.QSO\"}").empty(), "the sender's Id");
}

static void testServiceAwards() {
    {  // ClubsOTA's spots (GET /spots/board, observed 2026-11-07): MHz to kHz, UTC times, the park's place, QRT left out.
        std::vector<adif::Spot> cs;
        std::string why;
        bool ok = adif::parseClubsotaSpots(
            R"({"ok":true,"data":{"spots":[)"
            R"({"id":-60302078,"activator_callsign":"aa4ss","park_reference":"us-0682","park_name":"Cape Hatteras National Seashore","location_desc":"US-NC","latitude":35.584,"longitude":-75.4595,"frequency":"14.074","mode":"FT8","comments":"RBN 12 dB","spotter_callsign":"KC2DAC-#","source_label":"POTA","is_qrt":false,"first_spotted_at":"2026-11-07 16:40:01","last_spotted_at":"2026-11-07 16:48:23","club_name":null},)"
            R"({"id":5123,"activator_callsign":"K9COT","park_reference":"US-1234","park_name":"Kettle Moraine","location_desc":"US-WI","frequency":"7.0385","mode":"CW","comments":"QRV","spotter_callsign":"K9COT","source_label":"ClubsOTA","is_qrt":false,"last_spotted_at":"2026-11-07 16:45:00","club_name":"Badger Parks Club"},)"
            R"({"id":5124,"activator_callsign":"N0QRT","park_reference":"US-0001","frequency":"14.285","mode":"SSB","is_qrt":true,"last_spotted_at":"2026-11-07 16:10:00"}]}})",
            &cs, &why);
        CHECK(ok && cs.size() == 2 && cs[0].activator == "AA4SS" && cs[0].khz == "14074" && cs[0].band == "20m" && cs[0].time == "16:48" &&
                  cs[0].reference == "US-0682" && cs[0].placeGiven && std::fabs(cs[0].lat - 35.584) < 1e-9 && cs[0].location == "US-NC \u00B7 POTA" &&
                  cs[0].source == adif::SpotSource::ClubsOTA && cs[0].program == "POTA" && cs[1].khz == "7038.5" &&
                  cs[1].comments == "QRV \u00B7 club: Badger Parks Club" && !cs[1].placeGiven,
              "ClubsOTA spots (%zu; %s)", cs.size(), why.c_str());
        cs.clear();
        CHECK(!adif::parseClubsotaSpots(R"({"ok":false,"error":"Not found"})", &cs, &why) && why == "Not found" &&
                  !adif::parseClubsotaSpots("<html>", &cs, &why),
              "ClubsOTA spots: a refusal, not JSON");
    }
    using namespace adif::services;
    // DxQSO's per-QSO results (demo.dxqso.net, 2026-11-07), found by call, date, time to the minute and band.
    DxqsoReply d = parseDxqsoReply(R"({"message":"QSOs processed","inserted":1,"updated":1,"rejected":1,"results":[)"
                                   R"({"action":"inserted","qso_id":5001,"call":"VK2ABC","qso_date":"20240802","time_on":"015115","band":"40m"},)"
                                   R"({"action":"updated","qso_id":"5002","call":"K1AB","qso_date":"2024-08-02","time_on":"0200","band":"20M"},)"
                                   R"({"action":"rejected","call":"N0BAD","qso_date":"20240802","time_on":"0300","band":"20m"}]})",
                                   200);
    const DxqsoResult *x = findDxqsoResult(d, "vk2abc", "20240802", "0151", "40m");
    CHECK(d.ok && d.results.size() == 3 && x && x->action == "inserted" && x->qsoId == "5001", "DxQSO result by call, date, time, band");
    x = findDxqsoResult(d, "K1AB", "20240802", "020000", "20m");
    CHECK(x && x->action == "updated" && x->qsoId == "5002", "DxQSO result: dashes in the date, seconds and case ignored");
    CHECK(!findDxqsoResult(d, "K1AB", "20240802", "0201", "20m") && !findDxqsoResult(d, "K1AB", "20240802", "0200", "40m"),
          "DxQSO result: another minute or band is another QSO");
    CHECK(findDxqsoResult(d, "N0BAD", "20240802", "0300", "20m")->action == "rejected", "DxQSO rejected");
    CHECK(parseDxqsoReply(R"({"error":"Invalid station token"})", 401).message == "Invalid station token", "DxQSO error text");

    // QRZCQ's log upload (www.qrzcq.com/page/developers, 2026-11-07): auth and data, the ADIF as one string.
    CHECK(qrzcqLogUploadJson(" KW9D ", "BBB", "<CALL:4>K1AB <EOR>\n") ==
              R"({"auth":{"call":"KW9D","key":"BBB"},"data":{"adif":"<CALL:4>K1AB <EOR>\n"}})",
          "QRZCQ upload JSON: %s", qrzcqLogUploadJson(" KW9D ", "BBB", "<CALL:4>K1AB <EOR>\n").c_str());
    QrzcqReply q =
            parseQrzcqReply(R"({"status":"OK","message":"DATA_QUEUED","method":"logupload","postdata":{"auth":{"key":"********"}},"cpu":"0.01"})");
    CHECK(q.ok && q.queued, "QRZCQ queued");
    q = parseQrzcqReply(R"({"status":"ERROR","message":"AUTH_REQUIRED","request":{"method":"logupload"}})");
    CHECK(!q.ok && !q.queued && q.message == "AUTH_REQUIRED", "QRZCQ refusal");
    CHECK(!parseQrzcqReply("<html>").ok, "QRZCQ: not JSON");

    // Club Log's REST API (knowledge base, 2026-10-30): a batch of {"call", "adif"} objects; per-QSO results; errors in
    // an envelope. The pages describe replies in prose only, so these replies are built from that prose.
    CHECK(clublogBatchJson({{"KW9D", "<CALL:4>K1AB <EOR>"}, {"KW9D/P", "<CALL:4>N0\"Q <EOR>"}}) ==
              R"({"qsos":[{"call":"KW9D","adif":"<CALL:4>K1AB <EOR>"},{"call":"KW9D/P","adif":"<CALL:4>N0\"Q <EOR>"}]})",
          "Club Log batch JSON: %s", clublogBatchJson({{"KW9D", "<CALL:4>K1AB <EOR>"}, {"KW9D/P", "<CALL:4>N0\"Q <EOR>"}}).c_str());
    ClubLogReply cl = parseClubLogReply(200, R"({"results":[{"status":"created","qsoid":81723},{"status":"Duplicate","qsoid":81001},
        {"status":"updated","qsoid":"81002"},{"status":"rejected","qsoid":null,"message":"Unknown band"}]})");
    CHECK(cl.ok() && cl.results.size() == 4 && cl.results[0].stored() && cl.results[0].qsoid == "81723" && cl.results[1].status == "duplicate" &&
              cl.results[1].stored() && cl.results[2].stored() && cl.results[2].qsoid == "81002" && !cl.results[3].stored() &&
              cl.results[3].message == "Unknown band",
          "Club Log batch results: %zu", cl.results.size());
    cl = parseClubLogReply(201, R"({"status":"created","qsoid":null,"test_mode":true,"message":"Test mode: parameters ok, nothing stored."})");
    CHECK(cl.ok() && cl.results.size() == 1 && cl.results[0].testMode && !cl.results[0].stored() && cl.results[0].qsoid.empty(),
          "a test-mode token's answer is not stored");
    cl = parseClubLogReply(201, R"({"status":"created","qsoid":5,"warning":"Logged outside the licence dates"})");
    CHECK(cl.results.size() == 1 && cl.results[0].stored() && cl.results[0].message == "Logged outside the licence dates", "Club Log warning kept");
    cl = parseClubLogReply(429, R"({"error":{"code":"rate_limited","message":"Too many requests","details":{"retry_after":57}}})");
    CHECK(!cl.ok() && cl.code == "rate_limited" && cl.retryAfter == 57 && cl.message == "Too many requests", "Club Log 429");
    cl = parseClubLogReply(401, R"({"error":{"code":"unauthorized","message":"Token not valid","details":null}})");
    CHECK(!cl.ok() && cl.code == "unauthorized" && cl.message == "Token not valid" && cl.retryAfter == 0, "Club Log 401");
    cl = parseClubLogReply(422, R"({"message":"Between one and a hundred contacts"})");
    CHECK(!cl.ok() && cl.code == "unprocessable" && cl.message == "Between one and a hundred contacts", "Club Log 422 without an envelope");
    cl = parseClubLogReply(502, "<html>Bad gateway</html>");
    CHECK(!cl.ok() && cl.code == "http_502" && cl.message == "HTTP 502", "Club Log: an HTML error page");
    cl = parseClubLogReply(200, "<html>");
    CHECK(!cl.ok() && cl.code == "unreadable" && cl.results.empty(), "Club Log: a 200 that isn't JSON is not a success");
    cl = parseClubLogReply(200, R"({"results":[{"qsoid":7}]})");
    CHECK(cl.ok() && cl.results.size() == 1 && !cl.results[0].stored(), "Club Log: a result without a status is not taken as stored");

    // ClubsOTA's definitions (GET /awards/definitions, observed 2026-11-07): flat, unsorted, a colour each.
    std::string why;
    std::vector<Award> a = parseClubsotaAwardDefinitions(
        R"({"ok":true,"data":{"definitions":[)"
        R"({"id":22,"code":"activator_locations_5","name":"Activator Explorer","description":"5 locations","category":"activator","metric":"locations","threshold":5,"tier_rank":1,"badge_color":"#4A90D9"},)"
        R"({"id":2,"code":"activator_silver25","name":"Activator Silver","category":"activator","metric":"unique_parks","threshold":25,"tier_rank":2,"badge_color":"#C0C0C0"},)"
        R"({"id":30,"code":"hunter_bronze10","name":"Hunter Bronze","category":"hunter","metric":"unique_parks","threshold":10,"tier_rank":1,"badge_color":"red"},)"
        R"({"id":1,"code":"activator_bronze10","name":"Activator Bronze","category":"activator","metric":"unique_parks","threshold":10,"tier_rank":1,"badge_color":"#CD7F32"}]}})",
        &why);
    CHECK(a.size() == 4 && a[0].id == "22" && a[0].threshold == 5 && a[0].tier == 1 && a[0].colour == "#4A90D9" && a[2].colour.empty() &&
              a[3].metric == "unique_parks",
          "ClubsOTA definitions (%zu; %s)", a.size(), why.c_str());
    sortAwards(&a);
    CHECK(a[0].code == "activator_locations_5" && a[1].code == "activator_bronze10" && a[2].code == "activator_silver25" && a[3].category == "hunter",
          "awards sorted by category, series, tier: %s %s %s", a[0].code.c_str(), a[1].code.c_str(), a[2].code.c_str());
    // /me/awards isn't documented: its awards found by award_id, a nested award's code, or a bare id.
    long long n = applyClubsotaEarned(R"({"ok":true,"data":{"awards":[{"id":901,"award_id":1,"earned_at":"2026-10-01T15:04:00Z"},)"
                                      R"({"id":902,"award":{"code":"hunter_bronze10"}},{"id":903,"name":"Club Founder"}]}})",
                                      &a, &why);
    auto find = [&](const std::string &code) -> const Award * {
        for (const Award &x : a)
            if (x.code == code) return &x;
        return nullptr;
    };
    CHECK(n == 3 && find("activator_bronze10")->earned && find("activator_bronze10")->earnedOn == "2026-10-01T15:04:00Z" &&
              find("hunter_bronze10")->earned && !find("activator_silver25")->earned && a.size() == 5 && a.back().name == "Club Founder",
          "ClubsOTA earned awards (%lld)", n);
    std::vector<Award> b = a;
    CHECK(applyClubsotaEarned(R"({"ok":true,"data":[22]})", &b, &why) == 1 && b[0].earned, "ClubsOTA: a bare id");
    CHECK(applyClubsotaEarned(R"({"ok":false,"error":"Missing scope","code":"FORBIDDEN"})", &b, &why) < 0 && why == "Missing scope",
          "ClubsOTA: a refusal");
    CHECK(parseClubsotaAwardDefinitions("<html>", &why).empty() && why == "not a ClubsOTA reply", "ClubsOTA: not JSON");

    // eQSL.info: the catalogue, progress (awards[] with progress, percent, status, eligible) and certificates.
    std::vector<Award> e = parseEqslInfoAwards(R"({"data":[{"id":"dxcc-100","name":"DXCC 100","category":"DXCC","required_count":100,"rules":"100 entities"},)"
                                               R"({"id":"was","name":"Worked All States","category":"States","required_count":50}],"error":null,"meta":{}})",
                                               &why);
    CHECK(e.size() == 2 && e[0].threshold == 100 && e[0].description == "100 entities" && e[1].id == "was", "eQSL.info catalogue");
    n = applyEqslInfoProgress(R"({"data":{"earned":1,"in_progress":1,"awards":[{"award_id":"dxcc-100","progress":42,"percent":42,"status":"IN_PROGRESS","eligible":false},)"
                              R"({"name":"Worked All States","progress":50,"percent":100,"status":"COMPLETE","eligible":true},)"
                              R"({"award_id":"iota-25","name":"IOTA 25","progress":3,"percent":12}]},"error":null})",
                              &e, &why);
    CHECK(n == 3 && !e[0].earned && e[0].progress == 42 && e[0].percent == 42 && e[1].earned && e[1].status == "COMPLETE" && e.size() == 3 &&
              e[2].name == "IOTA 25" && e[2].percent == 12,
          "eQSL.info progress (%lld)", n);
    n = applyEqslInfoCertificates(R"({"data":[{"id":7,"serial":"EQI-1","award_id":"was","award_name":"Worked All States","issued_at":"2026-10-30T10:00:00Z","revoked":false},)"
                                  R"({"id":8,"serial":"EQI-2","award_id":"dxcc-100","revoked":true}]})",
                                  &e, &why);
    CHECK(n == 1 && e[1].certificate == "EQI-1" && e[1].earnedOn == "2026-10-30T10:00:00Z" && e[0].certificate.empty() && !e[0].earned,
          "eQSL.info certificates: a revoked one left out");
    CHECK(applyEqslInfoProgress(R"({"data":null,"error":{"code":"forbidden","message":"Missing scope awards:read"}})", &e, &why) < 0 &&
              why == "Missing scope awards:read",
          "eQSL.info refusal: %s", why.c_str());

    // POTA: a profile (GET api.pota.app/profile/{call}, as observed 2026-11-07): the awards earned, then the next tiers.
    PotaStats ps;
    std::vector<Award> p = parsePotaProfile(R"({"id":1,"callsign":"K1AB","name":"Ann","qth":"Here","grid":"FN31",)"
                                            R"("stats":{"activator":{"activations":12,"parks":9,"qsos":410},"hunter":{"parks":23,"qsos":40},)"
                                            R"("awards":2,"endorsements":3},"recent_activity":{},)"
                                            R"("awards":[{"name":"Hunter Bronze","granted":"2026-03-01T00:00:00","endorsements":["CW","SSB"],)"
                                            R"("lastEndorsed":"2026-05-01"},{"name":"Hunter Silver","granted":"2026-09-14T00:00:00","endorsements":[]},)"
                                            R"({"name":"  ","granted":"x"}]})",
                                            &ps, &why);
    CHECK(p.size() == 4 && p[0].earned && p[0].name == "Hunter Bronze" && p[0].earnedOn == "2026-03-01T00:00:00" &&
              p[0].description == "Endorsements: CW, SSB" && p[1].description.empty() && p[1].category.empty() && p[2].category == "Next",
          "POTA: the awards earned (%zu)", p.size());
    CHECK(p[2].name == "Activator Bronze" && p[2].threshold == 10 && p[2].progress == 9 && !p[2].earned && p[3].name == "Hunter Gold" &&
              p[3].threshold == 30 && p[3].progress == 23,
          "POTA: the next tiers (%s, %s)", p[2].name.c_str(), p[3].name.c_str());
    CHECK(ps.callsign == "K1AB" && ps.activations == 12 && ps.activatedParks == 9 && ps.huntedParks == 23 && ps.awards == 2, "POTA: the stats");
    std::string tier;
    long long need = 0;
    CHECK(potaNextTier(0, &tier, &need) && tier == "Bronze" && need == 10 && potaNextTier(50, &tier, &need) && tier == "Sapphire" &&
              need == 75 && !potaNextTier(75, &tier, &need),
          "POTA tiers: Bronze at 10 ... Sapphire at 75, then the advanced ones");
    CHECK(parsePotaProfile(R"({"message":"not found"})", &ps, &why).empty() && why == "not a POTA profile" &&
              parsePotaProfile("<html>", nullptr, &why).empty(),
          "POTA: not a profile");

    // QRZ.com's awards, counted from the QSOs QRZ.com confirmed: CONT and DXCC from the country data when missing, DC as MD.
    CountryTable qct;
    qct.load("DL,Fed. Rep. of Germany,230,EU,14,28,51.00,-10.00,-1.0,DA DB DC DD DE DF DG DH DI DJ DK DL;\n"
             "JA,Japan,339,AS,25,45,36.40,-138.38,-9.0,JA JE JF;\n"
             "K,United States,291,NA,5,8,37.60,91.87,5.0,AA K N W;\n");
    std::string qlog = "<ADIF_VER:5>3.1.7\n<EOH>\n"
                       "<CALL:5>DL1AB <APP_QRZLOG_STATUS:1>C <GRIDSQUARE:6>JO62qm <EOR>\n"
                       "<CALL:5>JA1XY <APP_QRZLOG_STATUS:1>c <CONT:2>AS <DXCC:3>339 <GRIDSQUARE:4>PM95 <EOR>\n"
                       "<CALL:4>K1AB <APP_QRZLOG_STATUS:1>C <STATE:2>DC <GRIDSQUARE:4>FM18 <EOR>\n"
                       "<CALL:4>W1CD <APP_QRZLOG_STATUS:1>C <STATE:2>MD <GRIDSQUARE:4>fm19 <EOR>\n"
                       "<CALL:4>N1EF <APP_QRZLOG_STATUS:1>N <STATE:2>CA <GRIDSQUARE:4>CM87 <EOR>\n"
                       "<CALL:5>VK2GH <APP_QRZLOG_STATUS:1>C <CONT:2>OC <DXCC:3>150 <STATE:3>NSW <EOR>\n";
    LintResult qr = lintModel(qlog);
    size_t qn = 0;
    std::vector<Award> qa = qrzLogAwards(qlog, qr.model, &qct, &qn);
    CHECK(qn == 5 && qa.size() == 4, "QRZ.com: five QSOs confirmed there (%zu)", qn);
    CHECK(qa[0].code == "WCA" && qa[0].progress == 4 && qa[0].threshold == 6 && !qa[0].earned, "QRZ.com WCA: EU, AS, NA, OC (%g)", qa[0].progress);
    CHECK(qa[1].code == "USA" && qa[1].progress == 1 && qa[1].threshold == 50, "QRZ.com USA: DC is Maryland, NSW isn't a state (%g)", qa[1].progress);
    CHECK(qa[2].code == "GSA" && qa[2].progress == 4, "QRZ.com GSA: JO62, PM95, FM18, FM19 (%g)", qa[2].progress);
    CHECK(qa[3].code == "DXWA" && qa[3].progress == 4 && qa[3].threshold == 100, "QRZ.com DXWA: 230, 339, 291, 150 (%g)", qa[3].progress);
    qa = qrzLogAwards(qlog, qr.model, nullptr, &qn);
    CHECK(qa[0].progress == 2 && qa[1].progress == 0 && qa[3].progress == 2,
          "QRZ.com without the country data: only what the QSOs say (AS, OC; no DXCC for the US calls)");

    // LoTW: qslcards.php's DXCC credits (its developer page's fields, read 2026-11-07), LoTW's codes and ADIF's.
    std::string lotw = "<ADIFVER:5>3.1.4 <PROGRAMID:17>LoTW qslcards.php <APP_LoTW_DXCCRecord_Call:4>K1AB "
                       "<APP_LoTW_DXCCRecord_Entity:3>291 <APP_LoTW_DXCCRecord_Country:24>UNITED STATES OF AMERICA "
                       "<APP_LoTW_DXCCRecord_Updated:10>2026-10-01 <APP_LoTW_NUMREC:1>5\n<eoh>\n"
                       "<CALL:3>DL1 <DXCC:3>230 <BAND:3>20M <APP_LoTW_MODEGROUP:2>CW <APP_LOTW_DELETED_ENTITY:2>No "
                       "<APP_LoTW_CREDIT_GRANTED:22>DXCC-M,DXCC-CW,DXCC-20 <eor>\n"
                       "<CALL:2>JA <DXCC:3>339 <BAND:3>20M <APP_LoTW_MODEGROUP:5>PHONE <APP_LOTW_DELETED_ENTITY:2>No "
                       "<APP_LoTW_CREDIT_GRANTED:22>DXCC-M,DXCC-PH,DXCC-20 <eor>\n"
                       "<CALL:2>JA <DXCC:3>339 <BAND:3>40M <APP_LoTW_MODEGROUP:5>PHONE <APP_LOTW_DELETED_ENTITY:2>No "
                       "<CREDIT_GRANTED:14>DXCC_BAND:lotw <eor>\n"
                       "<CALL:3>VK9 <DXCC:3>303 <BAND:3>15M <APP_LoTW_MODEGROUP:4>DATA <APP_LOTW_DELETED_ENTITY:3>Yes "
                       "<CREDIT_GRANTED:39>DXCC:lotw,DXCC_MODE:lotw,DXCC_BAND:card <eor>\n"
                       "<CALL:1>F <DXCC:3>227 <APP_LoTW_CREDIT_GRANTED:8>DXCC-SAT <eor>\n"
                       "<APP_LoTW_EOF>\n";
    LotwDxccRecord lrec;
    std::vector<Award> la = parseLotwDxccCredits(lotw, &lrec, &why);
    auto lotwAward = [&](const char *code) -> const Award * {
        for (const Award &a : la)
            if (a.code == code) return &a;
        return nullptr;
    };
    CHECK(lrec.call == "K1AB" && lrec.entity == 291 && lrec.credits == 5 && lrec.records == 5 && lrec.complete && lrec.updated == "2026-10-01",
          "LoTW: the DXCC record's header (%s, %d, %lld credits, %zu read)", lrec.call.c_str(), lrec.entity, lrec.credits, lrec.records);
    CHECK(la.size() == 18 && lotwAward("DXCC-M") && lotwAward("DXCC-M")->progress == 3 && lotwAward("DXCC-M")->threshold == 100 &&
              !lotwAward("DXCC-M")->earned,
          "LoTW Mixed: 230, 339 and the deleted 303 (%zu awards)", la.size());
    CHECK(lotwAward("DXCC-CW")->progress == 1 && lotwAward("DXCC-PH")->progress == 1 && lotwAward("DXCC-RTTY")->progress == 1 &&
              lotwAward("DXCC-SAT")->progress == 1,
          "LoTW modes: LoTW's codes, and DXCC_MODE by APP_LoTW_MODEGROUP");
    CHECK(lotwAward("DXCC-20")->progress == 2 && lotwAward("DXCC-40")->progress == 1 && lotwAward("DXCC-15")->progress == 1,
          "LoTW bands: LoTW's codes and DXCC_BAND with BAND");
    CHECK(lotwAward("DXCC-CHAL")->progress == 3 && lotwAward("DXCC-CHAL")->threshold == 1000,
          "LoTW Challenge: current band-entities only (the deleted 303 left out): %g", lotwAward("DXCC-CHAL")->progress);
    CHECK(lotwAward("DXCC-5B")->progress == 0 && lotwAward("DXCC-5B")->description.find("on 80 m") != std::string::npos,
          "LoTW 5-Band: the fewest of the five bands");
    std::string cut = lotw.substr(0, lotw.find("<APP_LoTW_EOF>"));
    parseLotwDxccCredits(cut, &lrec, &why);
    CHECK(!lrec.complete, "LoTW: a reply without APP_LoTW_EOF was cut short");
    {  // The badges' look: shape, metal, emblem, title and ribbon from each site's awards
        auto look = [](const char *name, const char *code, const char *metric, long long threshold) {
            Award a;
            a.name = name, a.code = code, a.metric = metric, a.threshold = threshold;
            return badgeLook(a);
        };
        BadgeLook b = look("DXCC Mixed", "DXCC-M", "entities", 100);
        CHECK(b.shape == BadgeShape::Shield && b.emblem == BadgeEmblem::Globe && b.title == "DXCC" && b.ribbon == "MIXED", "DXCC Mixed: %s / %s",
              b.title.c_str(), b.ribbon.c_str());
        b = look("DXCC 20 m", "DXCC-20", "entities", 100);
        CHECK(b.title == "DXCC" && b.ribbon == "20 M", "DXCC 20 m: %s", b.ribbon.c_str());
        b = look("5-Band DXCC", "DXCC-5B", "current entities on each of 80, 40, 20, 15 and 10 m", 100);
        CHECK(b.emblem == BadgeEmblem::Bands && b.title == "DXCC" && b.ribbon == "5 BANDS", "5-Band DXCC: %s", b.ribbon.c_str());
        b = look("DXCC Satellite", "DXCC-SAT", "entities", 100);
        CHECK(b.emblem == BadgeEmblem::Satellite && b.ribbon == "SATELLITE", "DXCC Satellite");
        b = look("World Continents Award", "WCA", "continents", 6);
        CHECK(b.emblem == BadgeEmblem::Continents && b.title == "WCA" && b.ribbon == "6 CONTINENTS", "QRZ.com WCA: %s / %s", b.title.c_str(),
              b.ribbon.c_str());
        b = look("DX World Award", "DXWA", "DXCC entities", 100);
        CHECK(b.title == "DXWA" && b.emblem == BadgeEmblem::Globe && b.ribbon == "100 DXCC ENTITIES", "QRZ.com DXWA: %s / %s", b.title.c_str(),
              b.ribbon.c_str());
        b = look("United States Award", "USA", "states", 50);
        CHECK(b.emblem == BadgeEmblem::States && b.ribbon == "50 STATES", "QRZ.com USA");
        b = look("Worked All States", "was", "", 50);
        CHECK(b.title == "WAS" && b.emblem == BadgeEmblem::States && b.ribbon == "50 STATES", "eQSL.info WAS: %s", b.ribbon.c_str());
        b = look("Hunter Gold", "", "", -1);
        CHECK(b.shape == BadgeShape::Medal && b.metal == BadgeMetal::Gold && b.emblem == BadgeEmblem::Hunter && b.title == "HUNTER" &&
                  b.ribbon == "GOLD",
              "POTA Hunter Gold");
        b = look("Activator Silver", "", "parks activated", 20);
        CHECK(b.shape == BadgeShape::Medal && b.metal == BadgeMetal::Silver && b.emblem == BadgeEmblem::Activator && b.ribbon == "SILVER",
              "POTA Activator Silver");
        b = look("Activator Bronze", "activator-bronze", "unique_parks", 10);
        CHECK(b.metal == BadgeMetal::Bronze && b.title == "ACTIVATOR" && b.ribbon == "BRONZE", "ClubsOTA Activator Bronze: %s", b.title.c_str());
        b = look("Club Activations", "club-activations", "activations", 10);
        CHECK(b.shape == BadgeShape::Arch && b.emblem == BadgeEmblem::Club && b.title == "CLUB" && b.ribbon == "ACTIVATIONS",
              "ClubsOTA Club Activations: %s", b.ribbon.c_str());
        b = look("VUCC 6m", "vucc-6m", "", 100);
        CHECK(b.emblem == BadgeEmblem::Grid && b.title == "VUCC" && b.ribbon == "6M", "eQSL.info VUCC 6m: %s", b.ribbon.c_str());
        b = look("Washington Parks", "", "", -1);
        CHECK(b.emblem == BadgeEmblem::Parks && b.title != "WAS", "WAS isn't found inside Washington");
    }
    CHECK(parseLotwDxccCredits("<html><head><title>x</title></head><body><p>Why the query failed</p></body></html>", &lrec, &why).empty() &&
              why == "Why the query failed",
          "LoTW: a failed query's page, in its words (%s)", why.c_str());
    {  // A long page cut between letters: an accented letter across the cut leaves valid UTF-8.
        std::string words(240, 'a');
        words += "\xC3\xA9 and more words after it";  // é at bytes 240 and 241, across the 241st
        parseLotwDxccCredits("<html><body><p>" + words + "</p></body></html>", &lrec, &why);
        CHECK(why == std::string(240, 'a') + "…" && why.size() <= 244, "LoTW: a long page's words cut between letters (%zu bytes, ending %s)",
              why.size(), why.substr(why.size() > 8 ? why.size() - 8 : 0).c_str());
    }
}

static void testApps() {
    using namespace adif;
    // MacLoggerDX: its help page's examples (dogparksoftware.com, 2026-11-07), with and without brackets.
    MacLoggerReport r;
    CHECK(parseMacLoggerReport("[Radio Report:RxMHz:18.15400, TxMHz:18.15400, Band:17M, Mode:USB, Power:5]", &r) && r.kind == "Radio Report" &&
              r.get("RxMHz") == "18.15400" && r.get("power") == "5",
          "MacLoggerDX Radio Report");
    RadioState rs;
    CHECK(macLoggerRadio(r, &rs) && rs.hz == 18154000 && rs.mode == "SSB" && rs.submode == "USB", "its radio: %lld %s", rs.hz, rs.mode.c_str());
    CHECK(parseMacLoggerReport("Spot Report:RxMHz:3.50300, TxMHz:3.50300, Band:80M, Mode:CW, Call:EP6T, dxcc_string:Iran, Comment:UP , TNX CARLO , GL", &r) &&
              r.get("Comment") == "UP , TNX CARLO , GL" && r.get("Call") == "EP6T",
          "a comment keeps its commas: [%s]", r.get("Comment").c_str());
    CHECK(parseMacLoggerReport("[Lookup Report:Call:YC8RBI, RxMHz:21.32500, state:(null), first_name:RICHARD]", &r) && r.get("state").empty(),
          "(null) is empty");
    CHECK(!parseMacLoggerReport("<call:4>K1AB <eor>", &r), "ADIF isn't a report");
    std::vector<CapturedQso> got = parseCapture(
        "[Log Report:Call:N2BJ, RxMHz:21.08580, TxMHz:21.08580, Band:15M, Mode:FSK, Power:5, dxcc_num:291, "
        "logged_time:2014-12-30 17:33:57 +0000, dxcc_string:United States, city:NEW LENOX, state:IL, first_name:Barry, last_name:COHEN]",
        "MacLoggerDX");
    auto field = [](const CapturedQso &q, const char *n) {
        for (const auto &f : q.fields)
            if (f.first == n) return f.second;
        return std::string();
    };
    CHECK(got.size() == 1 && got[0].source == "MacLoggerDX" && got[0].problem.empty() && field(got[0], "CALL") == "N2BJ" &&
              field(got[0], "FREQ") == "21.085800" && field(got[0], "BAND") == "15m" && field(got[0], "MODE") == "RTTY" &&
              field(got[0], "QSO_DATE") == "20141230" && field(got[0], "TIME_ON") == "173357" && field(got[0], "DXCC") == "291" &&
              field(got[0], "STATE") == "IL" && field(got[0], "NAME") == "Barry COHEN" && field(got[0], "TX_PWR") == "5" &&
              field(got[0], "FREQ_RX").empty(),
          "MacLoggerDX Log Report as a QSO: %s", got.empty() ? "none" : got[0].problem.c_str());
    got = parseCapture("Log Report:Call:K1AB, RxMHz:14.07600, TxMHz:14.07400, Band:20M, Mode:FT8, logged_time:2026-11-07 00:30:00 +0100",
                       "MacLoggerDX");
    CHECK(got.size() == 1 && field(got[0], "QSO_DATE") == "20261106" && field(got[0], "TIME_ON") == "233000" && field(got[0], "MODE") == "FT8" &&
              field(got[0], "FREQ_RX") == "14.076000",
          "a local logged_time becomes UTC; split gives FREQ_RX: %s %s", got.empty() ? "" : field(got[0], "QSO_DATE").c_str(),
          got.empty() ? "" : field(got[0], "TIME_ON").c_str());
    CHECK(parseCapture("[Radio Report:RxMHz:24.96400, TxMHz:24.96400, Band:12M, Mode:USB, Power:5]", "MacLoggerDX").empty() &&
              parseCapture("Rotor Report:Bearing:304.7, LongPath:0, Distance:0.0", "MacLoggerDX").empty(),
          "other reports aren't QSOs");

    // Modes as ADIF.
    CHECK(radioMode("LSB") == std::make_pair(std::string("SSB"), std::string("LSB")) && radioMode("CWR").first == "CW" &&
              radioMode("RTTYR").first == "RTTY" && radioMode("PKTUSB").first.empty() && radioMode("FT8").first == "FT8" &&
              radioMode("JS8") == std::make_pair(std::string("MFSK"), std::string("JS8")) && radioMode("WFM").first == "FM",
          "radio modes");
    CHECK(mhzText(14074000) == "14.074000" && mhzText(7000) == "0.007000", "MHz text");

    // N1MM Logger+'s RadioInfo (n1mmwp.hamdocs.com): Freq in 10 Hz.
    CHECK(parseN1mmRadioInfo("<?xml version=\"1.0\" encoding=\"utf-8\"?><RadioInfo><app>N1MM</app><StationName>CW-80m</StationName><RadioNr>1</RadioNr>"
                             "<Freq>352211</Freq><TXFreq>352211</TXFreq><Mode>CW</Mode><IsTransmitting>False</IsTransmitting><RadioName>K3</RadioName></RadioInfo>",
                             &rs) &&
              rs.hz == 3522110 && rs.mode == "CW" && rs.ptt == 0 && rs.radio == "K3",
          "N1MM RadioInfo: %lld", rs.hz);
    CHECK(!parseN1mmRadioInfo("<contactinfo></contactinfo>", &rs), "contactinfo isn't RadioInfo");

    // rigctld's Extended Response Protocol (Hamlib 4.7.2 rigctld(1)).
    CHECK(rigctldRequest() == "+\\get_freq\n+\\get_mode\n+\\get_ptt\n", "rigctld asks only get commands");
    RadioState rig;
    CHECK(parseRigctldReply("get_freq:\nFrequency: 14250000\nRPRT 0\nget_mode:\nMode: USB\nPassband: 2400\nRPRT 0\nget_ptt:\nPTT: 0\nRPRT 0\n",
                            &rig) == 3 &&
              rig.hz == 14250000 && rig.mode == "SSB" && rig.submode == "USB" && rig.ptt == 0,
          "rigctld reply: %lld %s", rig.hz, rig.mode.c_str());
    RadioState partial;
    CHECK(parseRigctldReply("get_freq:\nFrequency: 7030000\nRPRT 0\nget_mode:\nMode: CW\nPass", &partial) == 1 && partial.hz == 7030000 &&
              partial.mode.empty(),
          "a block still arriving isn't read");
    RadioState noPtt;
    CHECK(parseRigctldReply("get_freq:\nFrequency: 7030000\nRPRT 0\nget_mode:\nMode: CW\nPassband: 500\nRPRT 0\nget_ptt:\nRPRT -11\n", &noPtt) == 3 &&
              noPtt.ptt == -1 && noPtt.mode == "CW",
          "a get the backend can't do is skipped");
}

static void testIntegrations() {
    using namespace adif::integrations;
    // The shipped catalog follows its schema: no entry left out.
    Catalog cat;
    std::vector<std::string> problems;
    CHECK(parseCatalog(builtinCatalogJson(), &cat, &problems) && problems.empty() && cat.integrations.size() == 17 &&
              builtinCatalog().integrations.size() == cat.integrations.size(),
          "built-in catalog: %zu integrations, problems: %s", cat.integrations.size(), problems.empty() ? "none" : problems[0].c_str());
    const Integration *qrz = cat.find("qrz-xml"), *log = cat.find("qrz-logbook"), *tqsl = cat.find("tqsl");
    CHECK(qrz && qrz->has(kCallbookLookup) && qrz->credential == CredentialKind::Password && qrz->userLabel == "Username" && qrz->canTest &&
              qrz->keychainService == "ADIF Lint: QRZ.com" && qrz->hosts == std::vector<std::string>{"xmldata.qrz.com"},
          "QRZ.com XML in the catalog");
    CHECK(log && log->manyAccounts() && log->credential == CredentialKind::ApiKey && log->userLabel.empty() && log->has(kLogbookUpload) &&
              log->has(kLogbookImport) && cat.findLegacy(3) == log,
          "QRZ.com Logbook: one API key per logbook");
    CHECK(tqsl && tqsl->scope == Scope::Internal && tqsl->has(kQslSigning), "TQSL's old password is never offered in Settings");
    // What each does in ADIF Lint: Uploads & Confirmations downloads QRZ.com Logbook's, LoTW's and eQSL's confirmations; LoTW's upload is TQSL's.
    const Integration *lotw = cat.find("lotw"), *eqsl = cat.find("eqsl");
    CHECK(log->has(kQslConfirmations) && lotw && lotw->has(kQslConfirmations) && eqsl && eqsl->has(kQslConfirmations) && eqsl->has(kLogbookImport) &&
              !cat.find("clublog")->has(kQslConfirmations) && lotw->use(kLogbookUpload).find("TQSL") != std::string::npos &&
              lotw->use(kLogbookImport).empty(),
          "capabilities as ADIF Lint uses them");
    for (Capability c : kCapabilities) CHECK(capabilityBit(capabilityName(c)) == c, "capability %s named both ways", capabilityName(c));
    // The Keychain name of each source as earlier versions numbered them (findLegacy). Club Log's token has a name of its own, so the
    // password an earlier version kept for Club Log's upload is never sent as a token; source 5, Club Log's program key, has no entry.
    const char *services[] = {"QRZ.com", "HamQTH", "LoTW", "QRZ.com Logbook", "Club Log token", nullptr,
                              "eQSL", "TQSL certificate", "World Radio League", "HRDLog.net"};
    for (int s = 0; s < 10; ++s) {
        const Integration *in = cat.findLegacy(s);
        if (!services[s]) CHECK(!in, "legacy source %d is no longer used", s);
        else CHECK(in && in->keychainService == std::string("ADIF Lint: ") + services[s], "legacy source %d's Keychain name", s);
    }
    const Integration *clublog = cat.find("clublog");
    CHECK(clublog && clublog->credential == CredentialKind::ApiKey && clublog->canTest && !cat.find("clublog-apikey"),
          "Club Log: one account, a token it can test");

    // The schema's rules: an entry that breaks one is left out, with the reason.
    const char *bad = R"({"catalogVersion": 1, "integrations": [
        {"id": "Bad_Id", "provider": "x", "name": "X", "category": "callbook", "scope": "account", "capabilities": ["callbook.lookup"],
         "accounts": "single", "credential": {"kind": "password", "secret": "Password"}, "test": false, "protocol": "https-xml",
         "hosts": ["x.example"], "website": "http://x.example", "keychainService": "X", "checked": "2026-11-06", "symbol": "key",
         "purpose": "p", "help": "h", "colour": "red"},
        {"id": "good", "provider": "good", "name": "Good", "category": "logbook", "scope": "account", "capabilities": ["logbook.upload"],
         "accounts": "perLogbook", "credential": {"kind": "apiKey", "secret": "API key"}, "test": true, "protocol": "https-rest-json",
         "hosts": ["api.good.example"], "website": "https://good.example", "keychainService": "ADIF Lint: Good", "checked": "2026-11-06",
         "symbol": "globe", "purpose": "Uploads.", "help": "A key.", "companionOf": "nowhere", "uses": {"logbook.upload": "Upload to Good."}},
        {"id": "good", "provider": "good", "name": "Again", "category": "logbook", "scope": "account", "capabilities": ["sync.everything"],
         "accounts": "single", "credential": {"kind": "apiKey", "secret": "API key"}, "test": true, "protocol": "https-rest-json",
         "hosts": [], "website": "https://good.example", "keychainService": "ADIF Lint: Good 2", "checked": "2026-11-06",
         "symbol": "globe", "purpose": "Uploads.", "help": "A key."},
        {"id": "noted", "provider": "noted", "name": "Noted", "category": "logbook", "scope": "account", "capabilities": ["logbook.upload"],
         "uses": {"spots.post": "Posts spots."}, "accounts": "single", "credential": {"kind": "apiKey", "secret": "API key"}, "test": false,
         "protocol": "https-rest-json", "hosts": [], "website": "https://noted.example", "keychainService": "ADIF Lint: Noted", "checked": "2026-11-06",
         "symbol": "globe", "purpose": "Uploads.", "help": "A key."}]})";
    problems.clear();
    CHECK(parseCatalog(bad, &cat, &problems) && cat.integrations.size() == 1 && cat.integrations[0].id == "good" &&
              cat.integrations[0].use(kLogbookUpload) == "Upload to Good.",
          "only the good entry is kept, with its note");
    auto said = [&](const char *what) {
        return std::any_of(problems.begin(), problems.end(), [&](const std::string &p) { return p.find(what) != std::string::npos; });
    };
    CHECK(said("Bad_Id") && said("unknown member \"colour\"") && said("needs credential.user") && said("https://") && said("ADIF Lint: ") &&
              said("sync.everything") && said("companionOf names \"nowhere\"") && said("\"spots.post\" is not one of its capabilities"),
          "each broken rule named (%zu problems)", problems.size());
    CHECK(!parseCatalog("[1, 2]", &cat, &problems) && !parseCatalog(R"({"catalogVersion": 2, "integrations": []})", &cat, &problems),
          "not a catalog, or a newer one");

    // The accounts file: written, read back, in order.
    Config c;
    c.accounts = {{"qrz-xml", "", true}, {"qrz-logbook", "", true}, {"qrz-logbook", "W1AW", false}, {"future-service", "", true}};
    std::string text = configJson(c);
    Config back;
    problems.clear();
    CHECK(parseConfig(text, &back, &problems) && problems.empty() && back.accounts.size() == 4 && back.accounts[2].label == "W1AW" &&
              !back.accounts[2].enabled && back.accounts[3].integration == "future-service",
          "accounts file round trip:\n%s", text.c_str());
    CHECK(text.find("\"schemaVersion\": 1") != std::string::npos && text.find("accounts.schema.json") != std::string::npos &&
              text.find("password") == std::string::npos && text.back() == '\n',
          "the file names its schema and holds no credential");
    Config empty;
    CHECK(parseConfig(configJson(empty), &back, &problems) && back.accounts.empty(), "no accounts: an empty list");
    problems.clear();
    CHECK(parseConfig(R"({"schemaVersion": 1, "accounts": [{"integration": "qrz-xml"}, {"integration": "qrz-xml"},
                          {"integration": "lotw", "label": "kw9d"}, {"label": "W1AW"}, {"integration": "eqsl", "enabled": "yes"},
                          {"integration": "hamqth", "enabled": false, "colour": "red"}], "theme": 1})",
                      &back, &problems) &&
              back.accounts.size() == 2 && back.accounts[0].enabled && !back.accounts[1].enabled && problems.size() == 6,
          "a broken account is left out, the others kept (%zu accounts, %zu problems)", back.accounts.size(), problems.size());
    CHECK(!parseConfig(R"({"schemaVersion": 2, "accounts": []})", &back, &problems) && !parseConfig("{oops", &back, &problems),
          "a newer file or a broken one is not read (so never overwritten)");

    // From ADIFLint.ini: the order, the switches, and the lookup default ahead of the other callbooks.
    const Catalog &builtin = builtinCatalog();
    std::map<std::string, std::string> ini = {{"accounts", "1,2,3:W1AW,0,99,x"}, {"accountOn2", "0"}, {"accountOn3:W1AW", "0"},
                                              {"lookupDefault", "0"}};
    std::set<std::string> saved = {"hamqth", "lotw", "qrz-logbook:W1AW", "qrz-xml", "eqsl"};
    Config moved = migrate(
        builtin, [&](const std::string &k) { return ini.count(k) ? ini[k] : std::string(); },
        [&](const Integration &in, const std::string &label) { return saved.count(label.empty() ? in.id : in.id + ":" + label) > 0; });
    std::string order;
    for (const Account &a : moved.accounts) order += a.integration + (a.label.empty() ? "" : ":" + a.label) + (a.enabled ? "" : "(off)") + " ";
    CHECK(order == "qrz-xml hamqth lotw(off) qrz-logbook:W1AW(off) eqsl ", "migrated: %s", order.c_str());
    CHECK(isLegacyKey("accounts") && isLegacyKey("accountOn3:W1AW") && isLegacyKey("lookupDefault") && !isLegacyKey("stationCall"),
          "the ini keys that move");

    // Look up: the first callbook account that is on; the order decides.
    Usable all = [](const Account &a) { return a.enabled; };
    const Account *lookup = lookupAccount(moved, builtin, all);
    CHECK(lookup && lookup->integration == "qrz-xml", "Look up uses the first callbook");
    moved.accounts[0].enabled = false;
    lookup = lookupAccount(moved, builtin, all);
    CHECK(lookup && lookup->integration == "hamqth", "switched off: the next callbook");
    moved.accounts[1].enabled = false;
    CHECK(!lookupAccount(moved, builtin, all), "no callbook on: none");

    // A logbook's account: the profile's choice, else the one labelled with the log's callsign, else the first.
    Config logs;
    logs.accounts = {{"qrz-logbook", "", true}, {"qrz-logbook", "W1AW", true}, {"qrz-logbook", "K9XX", false}, {"lotw", "KW9D", true}};
    auto label = [&](std::string_view integration, std::string_view call, std::string_view link) {
        const Account *a = logbookAccount(logs, integration, call, link, all);
        return a ? (a->label.empty() ? std::string("*") : a->label) : std::string("none");
    };
    CHECK(label("qrz-logbook", "w1aw", "") == "W1AW" && label("qrz-logbook", "KW9D", "") == "*" && label("qrz-logbook", "KW9D", "W1AW") == "W1AW" &&
              label("qrz-logbook", "W1AW", "*") == "*" && label("qrz-logbook", "K9XX", "K9XX") == "*" && label("lotw", "W1AW", "") == "KW9D" &&
              label("wrl", "KW9D", "") == "none",
          "logbook accounts: %s %s %s %s %s %s", label("qrz-logbook", "w1aw", "").c_str(), label("qrz-logbook", "KW9D", "").c_str(),
          label("qrz-logbook", "KW9D", "W1AW").c_str(), label("qrz-logbook", "W1AW", "*").c_str(), label("qrz-logbook", "K9XX", "K9XX").c_str(),
          label("lotw", "W1AW", "").c_str());
    CHECK(validLabel("KW9D/P") && !validLabel("kw9d") && !validLabel("") && !validLabel("ABCDEFGHIJKLMNOPQ"), "labels are callsigns");
}

static std::string capturedGet(const CapturedQso &q, const char *name) {
    for (const auto &f : q.fields)
        if (f.first == name) return f.second;
    return {};
}

static void testCapture() {
    // WSJT-X QSO Logged (type 5), built as WSJT-X writes it.
    FieldList qso = {{"CALL", "k1ab"},          {"GRIDSQUARE", "FN42"},     {"FREQ", "14.07415"},       {"MODE", "FT4"},
                     {"RST_SENT", "-10"},       {"RST_RCVD", "-05"},        {"TX_PWR", "30"},           {"COMMENT", "tnx"},
                     {"NAME", "Ann"},           {"QSO_DATE", "20261009"},   {"TIME_ON", "235930"},      {"QSO_DATE_OFF", "20261010"},
                     {"TIME_OFF", "000115"},    {"OPERATOR", "KW9D"},       {"STATION_CALLSIGN", "KW9D"}, {"MY_GRIDSQUARE", "EN52"}};
    std::string msg = wsjtxQsoLogged("WSJT-X", qso);
    bool isWsjtx = false;
    std::vector<CapturedQso> got = parseWsjtxMessage(msg, &isWsjtx);
    CHECK(isWsjtx && got.size() == 1 && got[0].wsjtxType == 5 && got[0].client == "WSJT-X" && got[0].problem.empty(),
          "type 5 parsed (%zu)", got.size());
    if (got.size() == 1) {
        const CapturedQso &q = got[0];
        CHECK(capturedGet(q, "CALL") == "K1AB" && capturedGet(q, "QSO_DATE") == "20261009" && capturedGet(q, "TIME_ON") == "235930" &&
                  capturedGet(q, "QSO_DATE_OFF") == "20261010" && capturedGet(q, "TIME_OFF") == "000115",
              "type 5 dates across midnight: %s %s", capturedGet(q, "QSO_DATE").c_str(), capturedGet(q, "TIME_ON").c_str());
        CHECK(capturedGet(q, "FREQ") == "14.07415" && capturedGet(q, "BAND") == "20m", "type 5 FREQ in MHz and BAND: %s",
              capturedGet(q, "FREQ").c_str());
        CHECK(capturedGet(q, "MODE") == "MFSK" && capturedGet(q, "SUBMODE") == "FT4", "FT4 written as MFSK + FT4");
        CHECK(capturedGet(q, "STATION_CALLSIGN") == "KW9D" && capturedGet(q, "MY_GRIDSQUARE") == "EN52" &&
                  capturedGet(q, "RST_SENT") == "-10" && capturedGet(q, "NAME") == "Ann" && capturedGet(q, "STX_STRING").empty(),
              "type 5 other fields");
    }
    // QDateTime: Julian day 2451545 is 2000-01-01 (Qt's QDate::toJulianDay).
    std::string y2k = wsjtxQsoLogged("x", {{"CALL", "K1AB"}, {"QSO_DATE", "20000101"}, {"TIME_ON", "000000"}});
    size_t at = 16 + 1;  // magic, schema, type, Id length + "x"
    long long jd = 0;
    for (size_t i = 0; i < 8; ++i) jd = (jd << 8) | (unsigned char)y2k[at + i];
    CHECK(jd == 2451545, "Julian day of 2000-01-01: %lld", jd);
    // A time with an offset from UTC (timespec 2): 01:30 at UTC+2 is 23:30 UTC the day before.
    std::string off = wsjtxQsoLogged("x", {{"CALL", "K1AB"}, {"QSO_DATE", "20261009"}, {"TIME_ON", "013000"}, {"FREQ", "7.074"}, {"MODE", "FT8"}});
    size_t spec = at + 8 + 4;
    off[spec] = 2;
    off.insert(spec + 1, std::string("\x00\x00\x1c\x20", 4));  // +7200 s
    got = parseWsjtxMessage(off);
    CHECK(got.size() == 1 && capturedGet(got[0], "QSO_DATE_OFF") == "20261008" && capturedGet(got[0], "TIME_OFF") == "233000",
          "offset from UTC applied: %s", got.empty() ? "" : capturedGet(got[0], "TIME_OFF").c_str());
    // Logged ADIF (type 12), as WSJT-X sends it: a header, then one record.
    std::string adif = "\n<adif_ver:5>3.1.0\n<programid:6>WSJT-X\n<EOH>\n<call:4>W1AW <gridsquare:4>FN31 <mode:3>FT8 "
                       "<rst_sent:3>-12 <rst_rcvd:3>-09 <qso_date:8>20261009 <time_on:6>120015 <qso_date_off:8>20261009 "
                       "<time_off:6>120130 <band:3>20m <freq:9>14.075123 <station_callsign:4>KW9D <my_gridsquare:4>EN52 <eor>";
    got = parseWsjtxMessage(wsjtxLoggedAdif("JTDX", adif), &isWsjtx);
    CHECK(isWsjtx && got.size() == 1 && got[0].wsjtxType == 12 && got[0].client == "JTDX" && capturedGet(got[0], "CALL") == "W1AW" &&
              capturedGet(got[0], "TIME_ON") == "120015" && capturedGet(got[0], "BAND") == "20m" && got[0].problem.empty(),
          "type 12 parsed (%zu)", got.size());
    // Other types are WSJT-X but carry no QSO; short or foreign bytes are neither.
    std::string heartbeat("\xad\xbc\xcb\xda\x00\x00\x00\x03\x00\x00\x00\x00", 12);
    heartbeat += wsjtxString("WSJT-X");
    got = parseWsjtxMessage(heartbeat, &isWsjtx);
    CHECK(isWsjtx && got.empty(), "heartbeat ignored");
    for (size_t n = 0; n < msg.size(); n += 7) parseWsjtxMessage(msg.substr(0, n));  // truncations must not crash
    got = parseWsjtxMessage("<call:4>K1AB <eor>", &isWsjtx);
    CHECK(!isWsjtx && got.empty(), "ADIF isn't a WSJT-X message");

    // Plain ADIF payloads.
    got = parseAdifPayload("ADD <call:4>K1AB <qso_date:8>20261009 <time_on:4>1200 <freq:5>7.074 <mode:3>FT8 <eor>", "Log4OM");
    CHECK(got.size() == 1 && capturedGet(got[0], "BAND") == "40m" && got[0].source == "Log4OM" && got[0].problem.empty(),
          "Log4OM ADD record");
    got = parseAdifPayload("<call:4>K1AB <qso_date:8>20261009 <time_on:4>1200 <band:3>20m <mode:2>CW <EOR><call:4>K2CD "
                           "<qso_date:8>20261009 <time_on:4>1201 <band:3>20m <mode:2>CW",
                           "ADIF over UDP");
    CHECK(got.size() == 2 && capturedGet(got[1], "CALL") == "K2CD", "two records, the last without <EOR> (%zu)", got.size());
    got = parseAdifPayload("<call:4>K1AB <band:3>20m <eor>", "ADIF over UDP");
    CHECK(got.size() == 1 && got[0].problem == "no QSO_DATE, TIME_ON, MODE", "missing fields named: %s",
          got.empty() ? "" : got[0].problem.c_str());
    got = parseAdifPayload("<call:4>K1AB <qso_date:10>2026-10-09 <time_on:5>12:00 <band:3>20m <mode:3>USB <eor>", "x");
    CHECK(got.size() == 1 && capturedGet(got[0], "QSO_DATE") == "20261009" && capturedGet(got[0], "TIME_ON") == "1200" &&
              capturedGet(got[0], "MODE") == "SSB" && capturedGet(got[0], "SUBMODE") == "USB",
          "dates, times and USB normalised");
    CHECK(parseAdifPayload("no tags at all", "x").empty() && parseAdifPayload("", "x").empty(), "no ADIF, no QSOs");

    // N1MM Logger+ contact broadcasts.
    std::string n1mm = "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n<contactinfo>\n<app>N1MM</app>\n<contestname>DXPEDITION</contestname>\n"
                       "<timestamp>2026-10-09 16:43:38</timestamp>\n<mycall>KW9D</mycall>\n<band>3.5</band>\n<rxfreq>352519</rxfreq>\n"
                       "<txfreq>352519</txfreq>\n<operator></operator>\n<mode>CW</mode>\n<call>W1AW</call>\n<snt>599</snt>\n"
                       "<sntnr>5</sntnr>\n<rcv>579</rcv>\n<rcvnr>0</rcvnr>\n<name>Hiram &amp; co</name>\n<power>KW</power>\n"
                       "<ID>f9ffac4fcd3e479ca86e137df1338531</ID>\n</contactinfo>";
    got = parseCapture(n1mm, "UDP");
    CHECK(got.size() == 1 && got[0].kind == CapturedQso::Kind::Add && got[0].id == "f9ffac4fcd3e479ca86e137df1338531", "N1MM contactinfo");
    if (got.size() == 1) {
        const CapturedQso &q = got[0];
        CHECK(capturedGet(q, "CALL") == "W1AW" && capturedGet(q, "QSO_DATE") == "20261009" && capturedGet(q, "TIME_ON") == "164338" &&
                  capturedGet(q, "FREQ") == "3.52519" && capturedGet(q, "BAND") == "80m" && capturedGet(q, "RST_RCVD") == "579" &&
                  capturedGet(q, "STX") == "5" && capturedGet(q, "SRX").empty() && capturedGet(q, "NAME") == "Hiram & co" &&
                  capturedGet(q, "RX_PWR").empty() && capturedGet(q, "STATION_CALLSIGN") == "KW9D" &&
                  capturedGet(q, "APP_N1MM_ID") == "f9ffac4fcd3e479ca86e137df1338531" && q.problem.empty(),
              "N1MM fields: FREQ %s", capturedGet(q, "FREQ").c_str());
        CHECK(capturedGet(q, "CONTEST_ID").empty() && capturedGet(q, "APP_N1MM_CONTESTNAME") == "DXPEDITION",
              "N1MM's own contest name kept apart");
    }
    std::string replace = n1mm;
    replace.replace(replace.find("<contactinfo>"), 13, "<contactreplace>");
    replace.replace(replace.find("</contactinfo>"), 14, "</contactreplace>");
    replace.replace(replace.find("DXPEDITION"), 10, "CQ-WW-CW");
    got = parseCapture(replace, "UDP");
    CHECK(got.size() == 1 && got[0].kind == CapturedQso::Kind::Replace && capturedGet(got[0], "CONTEST_ID") == "CQ-WW-CW",
          "N1MM contactreplace, an ADIF contest id");
    got = parseCapture("<?xml version=\"1.0\"?><contactdelete><app>N1MM</app><timestamp>2026-10-09 16:43:38</timestamp>"
                       "<call>W1AW</call><ID>f9ffac4fcd3e479ca86e137df1338531</ID></contactdelete>",
                       "UDP");
    CHECK(got.size() == 1 && got[0].kind == CapturedQso::Kind::Delete && got[0].id == "f9ffac4fcd3e479ca86e137df1338531",
          "N1MM contactdelete");
    CHECK(parseCapture("<?xml version=\"1.0\"?><RadioInfo><Freq>1407400</Freq></RadioInfo>", "UDP").empty(),
          "N1MM radio info is not a QSO");

    // Commands to loggers, as GridTracker sends them.
    std::string rec = "<CALL:4>K1AB <QSO_DATE:8>20261009 <TIME_ON:6>120000 <FREQ:9>14.074000 <MODE:3>FT8 <EOR>";
    std::string dxk = "<command:3>log<parameters:" + std::to_string(rec.size()) + ">" + rec + "\r\n";
    got = parseCapture(dxk, "TCP");
    CHECK(got.size() == 1 && capturedGet(got[0], "CALL") == "K1AB" && capturedGet(got[0], "BAND") == "20m", "DXKeeper log command");
    got = parseCapture("ver\rdb add {CALL=\"K1AB\" QSO_DATE=\"20261009\" TIME_ON=\"120000\" FREQ=\"14074000\" MODE=\"FT8\" }\rexit\r", "TCP");
    CHECK(got.size() == 1 && capturedGet(got[0], "FREQ") == "14.074" && capturedGet(got[0], "BAND") == "20m" && got[0].problem.empty(),
          "HRD db add, FREQ without its point: %s", got.empty() ? "" : capturedGet(got[0], "FREQ").c_str());
    got = parseCapture(" " + rec, "ADIF over UDP");
    CHECK(got.size() == 1 && got[0].source == "ADIF over UDP", "plain ADIF by default");
    // JS8Call's API: LOG.QSO carries the record as a JSON string; other messages carry none.
    got = parseCapture("{\"params\":{\"CALL\":\"K1AB\",\"_ID\":-1},\"type\":\"LOG.QSO\",\"value\":\"<call:4>K1AB <gridsquare:4>FN42 "
                       "<mode:3>MFSK <submode:3>JS8 <qso_date:8>20261009 <time_on:6>120000 <band:3>40m <freq:8>7.078000 "
                       "<name:7>Ren\\u00e9 \\\"R\\\" <comment:5>a\\/b\\n\"}",
                       "UDP");
    CHECK(got.size() == 1 && got[0].source == "JS8Call" && capturedGet(got[0], "SUBMODE") == "JS8" &&
              capturedGet(got[0], "NAME") == "Ren\xC3\xA9 \"R\"" && got[0].problem.empty(),
          "JS8Call LOG.QSO: %s", got.empty() ? "" : capturedGet(got[0], "NAME").c_str());
    CHECK(parseCapture("{\"type\":\"RX.ACTIVITY\",\"value\":\"<call:4>K1AB <eor>\",\"params\":{}}", "UDP").empty() &&
              parseCapture("{\"params\":{\"type\":\"LOG.QSO\"},\"type\":\"STATION.STATUS\",\"value\":\"\"}", "UDP").empty() &&
              parseCapture("{\"type\":\"LOG.QSO\",\"value\":\"\\ud83d\\ude00<call:4>K1AB", "UDP").empty(),
          "other JS8Call messages, a nested type and broken JSON give nothing");

    // Into a log: adds, duplicates, N1MM replace and delete.
    CaptureFormat fmt;
    fmt.programVersion = "0.10";
    fmt.timestamp = "20261009 120000";
    std::string log;
    std::vector<CaptureOutcome> outs;
    std::string why;
    std::vector<CapturedQso> first = parseCapture(n1mm, "UDP");
    std::vector<CapturedQso> batch = parseAdifPayload(
        "<call:4>K1AB <qso_date:8>20261009 <time_on:4>1200 <band:3>20m <mode:2>CW <eor>"
        "<call:4>K1AB <qso_date:8>20261009 <time_on:4>1201 <band:3>20m <mode:2>CW <eor>",  // the same QSO again
        "x");
    batch.insert(batch.begin(), first.begin(), first.end());
    CHECK(applyCaptured(log, batch, fmt, &outs, &why) && outs.size() == 3 && outs[0].result == CaptureResult::Added &&
              outs[1].result == CaptureResult::Added && outs[2].result == CaptureResult::Duplicate && outs[2].record == 2,
          "a blank log gets a header, two QSOs and a duplicate skipped: %s", why.c_str());
    LintResult lr = lintModel(log);
    CHECK(lr.errors == 0 && recordCount(lr.model) == 2 && log.find("<EOH>") != std::string::npos, "the new log lints clean:\n%s",
          log.c_str());
    std::string before = log;
    got = parseCapture(replace, "UDP");  // the same N1MM ID, now with a contest
    CHECK(applyCaptured(log, got, fmt, &outs, &why) && outs.size() == 1 && outs[0].result == CaptureResult::Replaced &&
              outs[0].record == 1 && log.find("<CONTEST_ID:8>CQ-WW-CW") != std::string::npos && recordCount(lintModel(log).model) == 2,
          "N1MM replace in place:\n%s", log.c_str());
    TextEdit edit = minimalEdit(before, log);
    std::string redone = before;
    redone.replace(edit.start, edit.end - edit.start, edit.text);
    CHECK(redone == log && edit.start > before.find("<EOH>") && edit.end < before.size(), "one small edit does it");
    got = parseCapture("<?xml version=\"1.0\"?><contactdelete><call>W1AW</call><ID>F9FFAC4FCD3E479CA86E137DF1338531</ID></contactdelete>",
                       "UDP");
    CHECK(applyCaptured(log, got, fmt, &outs, &why) && outs[0].result == CaptureResult::Deleted && recordCount(lintModel(log).model) == 1 &&
              log.find("W1AW") == std::string::npos && lintModel(log).errors == 0,
          "N1MM delete:\n%s", log.c_str());
    CHECK(applyCaptured(log, got, fmt, &outs, &why) && outs[0].result == CaptureResult::NotFound, "deleting it again finds nothing");
    std::string broken = log + "<call:4>K9XX <band:3>20m";
    std::string kept = broken;
    CHECK(!applyCaptured(broken, batch, fmt, &outs, &why) && why.find("no <EOR>") != std::string::npos && broken == kept,
          "a last record without <EOR> refuses: %s", why.c_str());
    std::string notes = "Shopping list: milk";
    CHECK(!applyCaptured(notes, batch, fmt, &outs, &why) && why == "It isn't an ADIF log.", "plain text refuses: %s", why.c_str());
    std::string crlf = "x\r\n<EOH>\r\n";
    fmt.eol = "\r\n";
    CHECK(applyCaptured(crlf, {batch[1]}, fmt, &outs, &why) && crlf.find("<EOR>\r\n") != std::string::npos &&
              lintModel(crlf).errors == 0,
          "the log's line ends");
    fmt.eol = "\n";
    TextEdit utf = minimalEdit("a\xC3\xA9z", "a\xC3\xA8z");  // é -> è share a lead byte
    CHECK(utf.start == 1 && utf.end == 3 && utf.text == "\xC3\xA8", "edits keep whole UTF-8 characters");

    // The queue file round trip keeps actions and sources.
    std::vector<CapturedQso> queue = batch;
    queue.push_back(parseCapture("<contactdelete><ID>abc</ID><call>W1AW</call></contactdelete>", "UDP")[0]);
    queue[1].app = "wsjtx-1", queue[1].pipeline = "p2", queue[1].log = "/Users/me/Logs/FT8 log.adi";  // a pipeline's
    std::string qt = queueText(queue, "0.10", "20261009 120000");
    std::vector<CapturedQso> back = parseQueue(qt);
    CHECK(lint(qt).errors == 0 && back.size() == 4 && back[0].source == "N1MM Logger+" && back[0].id == "f9ffac4fcd3e479ca86e137df1338531" &&
              back[3].kind == CapturedQso::Kind::Delete && back[3].id == "abc" && capturedGet(back[1], "CALL") == "K1AB" &&
              capturedGet(back[1], "APP_ADIFLINT_SOURCE").empty() && back[1].app == "wsjtx-1" && back[1].pipeline == "p2" &&
              back[1].log == "/Users/me/Logs/FT8 log.adi" && capturedGet(back[1], "APP_ADIFLINT_LOG").empty() && back[0].pipeline.empty(),
          "queue round trip, with each QSO's application, pipeline and log:\n%s", qt.c_str());
}

// MARK: - Comparing logs, contests, Spothole and labels

static void testCompareAndQsl() {
    std::string here = std::string(kHeader) +
                       "<CALL:4>K1AB <QSO_DATE:8>20261009 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <QSL_RCVD:1>N <EOR>\n"
                       "<CALL:4>K2CD <QSO_DATE:8>20261009 <TIME_ON:4>1210 <BAND:3>20m <MODE:2>CW <FREQ:6>14.030 <EOR>\n"
                       "<CALL:4>K3EF <QSO_DATE:8>20261009 <TIME_ON:4>1220 <BAND:3>40m <MODE:2>CW <EOR>\n";
    std::string there = std::string(kHeader) +
                        "<CALL:4>k2cd <QSO_DATE:8>20261009 <TIME_ON:6>121000 <BAND:3>20M <MODE:2>CW <FREQ:9>14.030000 <EOR>\n"
                        "<CALL:4>K1AB <QSO_DATE:8>20261009 <TIME_ON:4>1201 <BAND:3>20m <MODE:2>CW <QSL_RCVD:1>Y "
                        "<GRIDSQUARE:4>FN42 <EOR>\n"
                        "<CALL:4>K4GH <QSO_DATE:8>20261009 <TIME_ON:4>1230 <BAND:3>20m <MODE:3>SSB <EOR>\n";
    LintResult hr = lintModel(here), tr = lintModel(there);
    std::vector<CompareRow> rows = compareLogs(here, hr.model, there, tr.model, DupeOptions());
    CHECK(rows.size() == 4 && rows[0].kind == CompareKind::Differ && rows[1].kind == CompareKind::Same &&
              rows[2].kind == CompareKind::OnlyHere && rows[3].kind == CompareKind::OnlyThere,
          "compare: differ, same (case, seconds and FREQ digits ignored), only here, only there (%zu)", rows.size());
    if (rows.size() == 4) {
        std::string diffs;
        for (const FieldDiff &d : rows[0].diffs) diffs += d.field + "=" + d.here + "/" + d.there + " ";
        CHECK(diffs == "TIME_ON=1200/1201 QSL_RCVD=N/Y GRIDSQUARE=/FN42 ", "the differences: %s", diffs.c_str());
        std::vector<CellChange> fill = copyChanges(rows[0], false), all = copyChanges(rows[0], true);
        CHECK(fill.size() == 1 && fill[0].field == "GRIDSQUARE" && fill[0].value == "FN42" && all.size() == 3,
              "copy: missing fields only, or the differing ones too");
        std::string copied = applyTextEdits(here, cellEdits(here, hr.model, all, LengthUnit::Bytes, false));
        CHECK(copied.find("<QSL_RCVD:1>Y") != std::string::npos && copied.find("<GRIDSQUARE:4>FN42") != std::string::npos &&
                  lintModel(copied).errors == 0,
              "copied into the record:\n%s", copied.c_str());
        CHECK(copyChanges(rows[1], true).empty() && copyChanges(rows[3], true).empty(), "nothing to copy for the others");
    }
    // A QSO of the other log without a MODE (a Cabrillo log's DG line) pairs with one here like it in every other way, not with one
    // on another band; a QSO here without a MODE pairs with nothing by it.
    std::string ft8 = std::string(kHeader) +
                      "<CALL:4>K5IJ <QSO_DATE:8>20261009 <TIME_ON:6>123015 <BAND:3>20m <MODE:4>MFSK <SUBMODE:3>FT4 <EOR>\n"
                      "<CALL:4>K6KL <QSO_DATE:8>20261009 <TIME_ON:4>1240 <BAND:3>20m <EOR>\n";
    std::string dg = std::string(kHeader) + "<CALL:4>K5IJ <QSO_DATE:8>20261009 <TIME_ON:4>1231 <BAND:3>20m <EOR>\n"
                     "<CALL:4>K5IJ <QSO_DATE:8>20261009 <TIME_ON:4>1230 <BAND:3>40m <EOR>\n"
                     "<CALL:4>K6KL <QSO_DATE:8>20261009 <TIME_ON:4>1240 <BAND:3>20m <MODE:2>CW <EOR>\n";
    LintResult fr = lintModel(ft8), dr = lintModel(dg);
    std::vector<CompareRow> paired = compareLogs(ft8, fr.model, dg, dr.model, DupeOptions());
    std::string kinds;
    for (const CompareRow &c : paired)
        kinds += std::to_string((int)c.kind) + ":" + std::to_string(c.here) + "/" + std::to_string(c.there) + " ";
    CHECK(paired.size() == 4 && paired[0].kind == CompareKind::Differ && paired[0].there == (int)dr.model.groups.size() - 3 &&
              paired[1].kind == CompareKind::OnlyHere && paired[2].kind == CompareKind::OnlyThere &&
              paired[3].kind == CompareKind::OnlyThere &&
              copyChanges(paired[0], false).empty(),
          "compare: a QSO without a MODE pairs by the rest, nothing to copy: %s", kinds.c_str());

    // TQSL's station_data, as tqsl_location_to_xml writes it.
    std::string xml = "<StationDataFile>\n  <StationData name=\"Home &amp; QTH\">\n    <CALL>KW9D</CALL>\n    <DXCC>291</DXCC>\n"
                      "    <GRIDSQUARE>EN52wa</GRIDSQUARE>\n    <ITUZ>8</ITUZ>\n    <CQZ>4</CQZ>\n    <IOTA></IOTA>\n"
                      "    <US_STATE>IL</US_STATE>\n    <US_COUNTY>Cook</US_COUNTY>\n  </StationData>\n"
                      "  <StationData name='Portable'><CALL>KW9D</CALL><DXCC>291</DXCC><GRIDSQUARE/><US_STATE>WI</US_STATE>"
                      "</StationData>\n</StationDataFile>\n";
    std::vector<TqslLocation> locs = parseStationData(xml);
    CHECK(locs.size() == 2 && locs[0].name == "Home & QTH" && locs[0].get("US_COUNTY") == "Cook" && locs[0].get("CQZ") == "4" &&
              locs[1].name == "Portable" && locs[1].get("GRIDSQUARE").empty() && locs[1].get("US_STATE") == "WI",
          "station_data parsed (%zu)", locs.size());
    CHECK(parseStationData("").empty() && parseStationData("<StationDataFile><StationData name=\"x\"><CALL>K").size() == 1,
          "an empty or cut-off station_data");
    if (locs.size() == 2) {
        auto rec = [](std::vector<std::pair<std::string, std::string>> f) {
            Record r;
            r.fields = std::move(f);
            return r;
        };
        CHECK(lotwLocationProblem(rec({{"STATION_CALLSIGN", "kw9d"}, {"MY_GRIDSQUARE", "EN52"}, {"MY_STATE", "il"}, {"MY_CNTY", "IL,COOK"},
                                       {"MY_CQ_ZONE", "04"}}),
                                  locs[0]) == "",
              "a 4-character grid, case and a zero-padded zone are fine");
        CHECK(lotwLocationProblem(rec({{"STATION_CALLSIGN", "KW9D"}, {"MY_GRIDSQUARE", "EN52xa"}}), locs[0]) ==
                  "MY_GRIDSQUARE EN52xa (the location: EN52wa)",
              "a different 6-character grid");
        CHECK(lotwLocationProblem(rec({{"STATION_CALLSIGN", "KW9D/P"}}), locs[0]) == "STATION_CALLSIGN KW9D/P (the location: KW9D)",
              "the call must be the certificate's");
        CHECK(lotwLocationProblem(rec({{"OPERATOR", "KW9D"}, {"MY_STATE", "WI"}}), locs[0]) == "MY_STATE WI (the location: IL)",
              "a different state");
        CHECK(lotwLocationProblem(rec({{"MY_STATE", "WI"}, {"MY_GRIDSQUARE", "EN44"}}), locs[1]) == "",
              "a location without a grid takes any");
        CHECK(lotwLocationProblem(rec({{"MY_CNTY", "IL,Lake"}}), locs[0]) == "MY_CNTY IL,Lake (the location: Cook)", "a different county");
        TqslLocation ca;
        ca.fields = {{"DXCC", "1"}, {"CA_PROVINCE", "PQ"}};
        CHECK(lotwLocationProblem(rec({{"MY_STATE", "QC"}}), ca) == "", "QC is TQSL's PQ");
    }

    // Uploads & Confirmations' summary.
    std::string log = std::string(kHeader) +
                      "<CALL:4>K1AB <QSO_DATE:8>20261009 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <LOTW_QSL_SENT:1>Y "
                      "<LOTW_QSLSDATE:8>20261009 <LOTW_QSL_RCVD:1>Y <QRZCOM_QSO_UPLOAD_STATUS:1>M <EOR>\n"
                      "<CALL:4>K2CD <QSO_DATE:8>20261009 <TIME_ON:4>1210 <BAND:3>20m <MODE:2>CW <APP_QRZLOG_STATUS:1>C <EOR>\n"
                      "<CALL:4>K3EF <QSO_DATE:8>20261009 <BAND:3>20m <MODE:2>CW <EOR>\n";
    LintResult lr = lintModel(log);
    ServiceSummary lotw = serviceSummary(log, lr.model, UploadService::LoTW), qrz = serviceSummary(log, lr.model, UploadService::QRZ);
    CHECK(lotw.uploaded == 1 && lotw.toUpload == 1 && lotw.problems == 1 && lotw.confirmed == 1 && lotw.lastUpload == "20261009",
          "LoTW summary: %zu to upload, %zu sent, %zu problems, %zu confirmed", lotw.toUpload, lotw.uploaded, lotw.problems,
          lotw.confirmed);
    CHECK(qrz.toUpload == 2 && qrz.modified == 1 && qrz.confirmed == 1, "QRZ summary: %zu to upload, %zu modified", qrz.toUpload,
          qrz.modified);
}

static void testContestAndSpothole() {
    ContestSetup fd;
    fd.preset = ContestPreset::FieldDay;
    fd.sent = "1d il";
    CHECK(sentProblem(fd).empty() && contestIdFor(fd) == "ARRL-FIELD-DAY", "Field Day: 1D IL");
    fd.sent = "1D";
    CHECK(sentProblem(fd).find("class and section") != std::string::npos, "Field Day: the section is needed");
    fd.sent = "1D IL";
    CHECK(classProblem(ContestPreset::FieldDay, "3A").empty() && classProblem(ContestPreset::FieldDay, "12F").empty() &&
              !classProblem(ContestPreset::FieldDay, "3H").empty() && !classProblem(ContestPreset::FieldDay, "A").empty(),
          "Field Day classes");
    CHECK(classProblem(ContestPreset::WinterFieldDay, "2O").empty() && !classProblem(ContestPreset::WinterFieldDay, "2A").empty(),
          "Winter Field Day classes");
    CHECK(sectionProblem(ContestPreset::FieldDay, "wi").empty() && sectionProblem(ContestPreset::FieldDay, "DX").empty() &&
              !sectionProblem(ContestPreset::FieldDay, "MX").empty() && sectionProblem(ContestPreset::WinterFieldDay, "MX").empty() &&
              !sectionProblem(ContestPreset::FieldDay, "ZZ").empty(),
          "sections: ARRL/RAC, DX, MX for WFD");
    FieldList f = contestFields(fd, {{"CALL", "K1AB"}, {"CLASS", "3a"}, {"ARRL_SECT", "ct"}}, 0);
    CHECK(f == FieldList({{"CONTEST_ID", "ARRL-FIELD-DAY"}, {"STX_STRING", "1D IL"}, {"MY_ARRL_SECT", "IL"}, {"SRX_STRING", "3A CT"}}),
          "Field Day fields");
    ContestSetup serial;
    serial.preset = ContestPreset::Serial;
    serial.contestId = "cq-wpx-ssb";
    CHECK(contestFields(serial, {}, 7) == FieldList({{"CONTEST_ID", "CQ-WPX-SSB"}, {"STX", "7"}}), "serial fields");
    std::string log = std::string(kHeader) +
                      "<CALL:4>K1AB <QSO_DATE:8>20260627 <TIME_ON:4>1800 <BAND:3>20m <MODE:3>SSB <CONTEST_ID:14>ARRL-FIELD-DAY <STX:1>4 <EOR>\n"
                      "<CALL:6>K1AB/P <QSO_DATE:8>20260627 <TIME_ON:4>1810 <BAND:3>40m <MODE:2>CW <CONTEST_ID:14>ARRL-FIELD-DAY <STX:2>12 <EOR>\n"
                      "<CALL:4>K2CD <QSO_DATE:8>20260101 <TIME_ON:4>1800 <BAND:3>20m <MODE:3>SSB <STX:2>99 <EOR>\n";
    LintResult r = lintModel(log);
    CHECK(nextSerial(log, r.model, "ARRL-FIELD-DAY") == 13 && nextSerial(log, r.model, "") == 100, "next serial per contest");
    {  // Renumber Serials: each contest from 1 in time order, the same time in their order, only the STX that change.
        auto qso = [](const char *contest, const char *date, const char *time, const char *stx) {
            Record q;
            q.fields = {{"QSO_DATE", date}, {"TIME_ON", time}};
            if (*contest) q.fields.emplace_back("CONTEST_ID", contest);
            if (*stx) q.fields.emplace_back("STX", stx);
            return q;
        };
        std::vector<Record> qsos = {qso("CQ-WPX-CW", "20260328", "0010", "5"), qso("cq-wpx-cw", "20260328", "000500", "001"),
                                    qso("ARRL-SS-CW", "20261107", "2100", "1"), qso("CQ-WPX-CW", "20260328", "0010", ""),
                                    qso("", "20260101", "1200", "3")};
        size_t contests = 0;
        std::vector<Renumbered> got = renumberSerials(qsos, &contests);
        std::string said;
        for (const Renumbered &n : got) said += " " + std::to_string(n.index) + "=" + std::to_string(n.serial);
        CHECK(said == " 0=2 3=3 4=1" && contests == 3,
              "Renumber Serials: WPX 0005 (001 is 1) then the two at 0010 in order, SS kept at 1, none's own 1; 3 contests:%s",
              said.c_str());
        CHECK(renumberSerials({}).empty(), "Renumber Serials: no QSOs, nothing");
    }
    Record q;
    q.fields = {{"CALL", "K1AB"}, {"BAND", "20m"}, {"MODE", "FM"}};
    CHECK(contestDupes(log, r.model, "ARRL-FIELD-DAY", q) == std::vector<int>({1}), "FM is Phone like SSB: a dupe");
    q.fields = {{"CALL", "K1AB"}, {"BAND", "40m"}, {"MODE", "CW"}};
    CHECK(contestDupes(log, r.model, "ARRL-FIELD-DAY", q) == std::vector<int>({2}), "K1AB/P is K1AB");
    q.fields = {{"CALL", "K1AB"}, {"BAND", "20m"}, {"MODE", "FT8"}};
    CHECK(contestDupes(log, r.model, "ARRL-FIELD-DAY", q).empty() && modeCategory("RTTY") == "DG", "Digital is its own mode");
    auto rule = [](ContestPreset p, FieldList f) {
        Record rec;
        rec.fields = std::move(f);
        return contestRuleProblem(p, rec);
    };
    CHECK(rule(ContestPreset::FieldDay, {{"BAND", "20m"}, {"MODE", "FT8"}}).empty() &&
              rule(ContestPreset::FieldDay, {{"BAND", "2m"}, {"MODE", "FM"}}).empty() &&
              rule(ContestPreset::FieldDay, {{"FREQ", "10.136"}, {"MODE", "FT8"}}).find("not 30m") != std::string::npos &&
              !rule(ContestPreset::FieldDay, {{"BAND", "60m"}}).empty() && !rule(ContestPreset::FieldDay, {{"BAND", "8m"}}).empty() &&
              !rule(ContestPreset::FieldDay, {{"BAND", "2m"}, {"PROP_MODE", "rpt"}}).empty() &&
              rule(ContestPreset::FieldDay, {{"BAND", "70cm"}, {"PROP_MODE", "SAT"}}).empty(),
          "ARRL Field Day: bands 160-10 m and 6 m up, no repeaters, satellites count");
    CHECK(rule(ContestPreset::WinterFieldDay, {{"BAND", "40m"}, {"MODE", "RTTY"}}).empty() &&
              rule(ContestPreset::WinterFieldDay, {{"BAND", "630m"}, {"MODE", "CW"}}).empty() &&
              !rule(ContestPreset::WinterFieldDay, {{"BAND", "17m"}, {"MODE", "SSB"}}).empty() &&
              rule(ContestPreset::WinterFieldDay, {{"BAND", "20m"}, {"MODE", "MFSK"}, {"SUBMODE", "FT4"}}).find("FT4") != std::string::npos &&
              !rule(ContestPreset::WinterFieldDay, {{"BAND", "6m"}, {"MODE", "JT65"}, {"SUBMODE", "JT65A"}}).empty() &&
              !rule(ContestPreset::WinterFieldDay, {{"BAND", "20m"}, {"MODE", "MFSK"}, {"SUBMODE", "Q65"}}).empty() &&
              rule(ContestPreset::WinterFieldDay, {{"BAND", "20m"}, {"MODE", "MFSK"}, {"SUBMODE", "JS8"}}).empty() &&
              !rule(ContestPreset::WinterFieldDay, {{"BAND", "70cm"}, {"PROP_MODE", "SAT"}}).empty() &&
              rule(ContestPreset::Serial, {{"BAND", "30m"}, {"MODE", "FT8"}}).empty(),
          "Winter Field Day 2027: no 12/17/30/60 m, no WSJT modes, direct contacts only");

    {
        std::string fdLog = std::string(kHeader) + "<CALL:5>K1ABC <QSO_DATE:8>20260627 <TIME_ON:4>1800 <FREQ:6>14.250 <MODE:3>SSB "
                                                   "<STATION_CALLSIGN:4>W1AW <CONTEST_ID:14>ARRL-FIELD-DAY <STX_STRING:5>2A CT "
                                                   "<CLASS:2>3A <ARRL_SECT:3>EMA <RST_SENT:2>59 <EOR>\n";
        LintResult fr = lintModel(fdLog);
        CabrilloOptions co;
        co.contest = "ARRL-FD";
        co.callsign = "W1AW";
        CabrilloLog cr = toCabrillo(records(fdLog, fr.model), co);
        CHECK(cr.text.find("QSO: 14250 PH 2026-06-27 1800 W1AW 2A CT K1ABC 3A EMA\n") != std::string::npos && cr.incomplete == 0,
              "Field Day Cabrillo line:\n%s", cr.text.c_str());
    }
    CHECK(spotholeProgramWanted("GMA", "ADVENTURE", true) && spotholeProgramWanted("ZLOTA", "REGIONAL", true) &&
              spotholeProgramWanted("MOTA", "EVENT", true) && !spotholeProgramWanted("SOTA", "ADVENTURE", true) &&
              !spotholeProgramWanted("POTA", "ADVENTURE", true) && !spotholeProgramWanted("WWFF", "ADVENTURE", true) &&
              !spotholeProgramWanted("Contest", "TRADITIONAL", false) && !spotholeProgramWanted("JOTA", "EVENT", false),
          "Spothole programs: outdoor ones with references, never SOTA, not POTA or WWFF twice");
    FieldList gma = spotholeSpotFields("GMA", "dl1abc/p", "7032.5", "CW", {"DA/NI-001"}, "JO42aa");
    auto has = [](const FieldList &f, const char *n, const char *v) {
        for (const auto &kv : f)
            if (kv.first == n) return kv.second == v;
        return false;
    };
    CHECK(has(gma, "CALL", "DL1ABC/P") && has(gma, "FREQ", "7.0325") && has(gma, "BAND", "40m") && has(gma, "MODE", "CW") &&
              has(gma, "SIG", "GMA") && has(gma, "SIG_INFO", "DA/NI-001") && has(gma, "GRIDSQUARE", "JO42aa"),
          "a GMA spot as New QSO fields");
    FieldList two = spotholeSpotFields("WWBOTA", "M1DDD", "7067.5", "DV", {"B/G-0106", "b/g-0107"}, "");
    bool noGrid = true, noMode = true;
    for (const auto &kv : two) noGrid &= kv.first != "GRIDSQUARE";
    for (const auto &kv : spotholeSpotFields("COTA", "OE1X", "14250", "PHONE", {"OEFF-1"}, "")) noMode &= kv.first != "MODE";
    CHECK(has(two, "SIG_INFO", "B/G-0106,B/G-0107") && has(two, "MODE", "DIGITALVOICE") && noGrid && noMode,
          "a two-bunker spot, DV, and PHONE left for you");
    CHECK(has(spotholeSpotFields("IOTA", "EA8X", "14260", "SSB", {"af-004"}, ""), "IOTA", "AF-004"), "an IOTA spot fills IOTA");
    std::string glog = std::string(kHeader) + "<CALL:6>DL1ABC <QSO_DATE:8>20261009 <TIME_ON:4>0100 <BAND:3>40m <MODE:2>CW "
                                              "<SIG:3>GMA <SIG_INFO:19>DA/NI-001,da/ni-002 <IOTA:6>EU-005 <EOR>\n";
    std::vector<Contact> gc = contacts(glog, lintModel(glog).model);
    CHECK(gc.size() == 1 && gc[0].theirRefs.size() == 3 && gc[0].theirRefs[1] == "DA/NI-002" && gc[0].theirRefs[2] == "EU-005",
          "any program's SIG_INFO list and IOTA count as worked (%zu)", gc.empty() ? 0 : gc[0].theirRefs.size());
    std::string zlog = std::string(kHeader) + "<CALL:6>ZL2ABC <QSO_DATE:8>20261009 <TIME_ON:4>0100 <BAND:3>40m <MODE:3>SSB "
                                              "<SIG:5>ZLOTA <SIG_INFO:10>zlh/hb-072 <EOR>\n";
    std::vector<Contact> cs = contacts(zlog, lintModel(zlog).model);
    CHECK(cs.size() == 1 && std::find(cs[0].theirRefs.begin(), cs[0].theirRefs.end(), "ZLH/HB-072") != cs[0].theirRefs.end(),
          "a ZLOTA hunt counts as worked");
}

static void testLabels() {
    std::string log = std::string(kHeader) +
                      "<CALL:4>K1AB <QSO_DATE:8>20261009 <TIME_ON:4>1230 <BAND:3>20m <MODE:3>SSB <RST_SENT:2>59 <QSL_SENT:1>R <EOR>\n"
                      "<CALL:4>W2CD <QSO_DATE:8>20261009 <TIME_ON:4>1240 <BAND:3>20m <MODE:2>CW <QSL_SENT:1>Y <EOR>\n"
                      "<CALL:4>k1ab <QSO_DATE:8>20261008 <TIME_ON:6>090000 <BAND:3>40m <MODE:4>MFSK <SUBMODE:3>FT4 <QSL_SENT:1>q <EOR>\n"
                      "<CALL:4>K3EF <QSO_DATE:8>20261009 <TIME_ON:4>1300 <BAND:3>20m <MODE:3>SSB <QSL_SENT:1>R <QSL_VIA:4>W3XX <EOR>\n";
    LintResult r = lintModel(log);
    std::vector<int> want = qslWanted(log, r.model);
    CHECK(want.size() == 3, "QSL_SENT R or Q: %zu", want.size());
    std::vector<QslLabel> labels = qslLabels(log, r.model, want, 3);
    CHECK(labels.size() == 2 && labels[0].call == "K1AB" && labels[0].qsos.size() == 2 && labels[0].qsos[0].date == "2026-10-08" &&
              labels[0].qsos[0].mode == "FT4" && labels[1].via == "W3XX",
          "one label per station, its QSOs in date order (%zu)", labels.size());
    if (labels.size() == 2) {
        std::vector<std::string> lines = labelLines(labels[0], "kw9d", "TNX QSO 73");
        CHECK(lines.size() == 4 && lines[0] == "To: K1AB" && lines[2] == "2026-10-09 1230Z 20m SSB 59" &&
                  lines[3] == "TNX QSO 73 de KW9D" && labelLines(labels[1], "", "")[0] == "To: K3EF via W3XX",
              "label lines: %s", lines.empty() ? "" : lines[2].c_str());
    }
    CHECK(qslLabels(log, r.model, want, 1).size() == 3, "one QSO per label makes three");
    const LabelSheet &avery = labelSheets()[0];
    double x = 0, y = 0;
    labelPosition(avery, 4, &x, &y);  // row 2, column 2
    CHECK(std::abs(x - (0.1875 + 2.75) * 72) < 0.01 && std::abs(y - (0.5 + 1) * 72) < 0.01, "5160 label 5 at %.2f, %.2f", x, y);
    labelPosition(avery, 30, &x, &y);  // the next page's first
    CHECK(std::abs(x - 0.1875 * 72) < 0.01 && std::abs(y - 0.5 * 72) < 0.01, "a new page starts at the top");
    for (const LabelSheet &s : labelSheets())
        CHECK(s.left + (s.columns - 1) * s.across + s.width <= s.pageWidth + 0.5 && s.top + (s.rows - 1) * s.down + s.height <= s.pageHeight + 0.5,
              "%s fits its page", s.name.c_str());
    LotwUsers users;
    CHECK(users.load("1A0C,2026-07-27,15:21:03\r\nK1ABC,2019-01-02,00:00:00\nK1ABC,2025-03-04,01:02:03\nbad line\nW2X,not-a-date,1\n") == 2 &&
              users.lastUpload("k1abc") == "2025-03-04" && users.lastUpload("VE3/K1ABC/P") == "2025-03-04" && users.lastUpload("W9ZZZ").empty() &&
              users.lastUpload("1A0C") == "2026-07-27",
          "LoTW users: latest upload, base call, unknown");
    std::string marked = applyTextEdits(log, cellEdits(log, r.model, qslSentChanges(want, "20261010"), LengthUnit::Bytes, false));
    LintResult mr = lintModel(marked);
    CHECK(mr.errors == 0 && qslWanted(marked, mr.model).empty() && marked.find("<QSLSDATE:8>20261010") != std::string::npos,
          "marked sent:\n%s", marked.c_str());
}

// MARK: - The Map's data

// Projections: known values, round trips, the globe's bearings and arcs checked against
// adif_geo (an independent calculation), and shapes cut at the globe's horizon.
static void testProjections() {
    const double kDeg = 180.0 / M_PI;
    double x = 0, y = 0, lon = 0, lat = 0;
    Projector merc(Projection::Mercator);
    merc.forward(10, 45, &x, &y);
    CHECK(std::fabs(x - 10) < 1e-12 && std::fabs(y - std::log(std::tan(M_PI / 4 + M_PI / 8)) * kDeg) < 1e-9, "Mercator y(45) = %f", y);
    merc.forward(0, 89, &x, &y);
    CHECK(std::fabs(y - 180) < 1e-6, "Mercator is cut where the map is square: %f", y);
    // Equal Earth: x at (180, 0) is pi / (M * A1); y at the pole is l(A1 + A2 l^2 + l^6 (A3 + A4 l^2)), l = pi/3.
    Projector ee(Projection::EqualEarth);
    const double M = std::sqrt(3.0) / 2, A1 = 1.340264, A2 = -0.081106, A3 = 0.000893, A4 = 0.003796, l = M_PI / 3;
    ee.forward(180, 0, &x, &y);
    CHECK(std::fabs(x - M_PI / (M * A1) * kDeg) < 1e-9 && std::fabs(y) < 1e-12, "Equal Earth equator edge: %f", x);
    ee.forward(0, 90, &x, &y);
    double pole = l * (A1 + A2 * l * l + std::pow(l, 6) * (A3 + A4 * l * l)) * kDeg;
    CHECK(std::fabs(y - pole) < 1e-9, "Equal Earth pole: %f vs %f", y, pole);
    for (Projection p : {Projection::Equirectangular, Projection::Mercator, Projection::EqualEarth, Projection::Globe}) {
        Projector pr(p, 39.0, -98.0);
        bool ok = true;
        for (double la : {-60.0, -12.5, 0.0, 33.3, 71.0})
            for (double lo : {-179.0, -98.0, -40.5, 0.0, 77.7, 179.0}) {
                if (!pr.visible(lo, la)) continue;  // the globe's far side
                if (!pr.forward(lo, la, &x, &y) || !pr.inverse(x, y, &lon, &lat)) {
                    ok = false;
                    continue;
                }
                ok &= std::fabs(lat - la) < 1e-6 && std::fabs(std::remainder(lon - lo, 360.0)) < 1e-6;
            }
        CHECK(ok, "projection %d: forward then inverse returns the point", (int)p);
    }
    // The globe from Kansas (39 N, 98 W): a point an arc c away is R sin c from the centre
    // (R = 57.3, a degree of arc at the centre), on its bearing; past 90 degrees it is hidden.
    Projector globe(Projection::Globe, 39.0, -98.0);
    struct { double lat, lon; } targets[] = {{51.5, -0.1}, {-34.6, -58.4}, {61.2, -149.9}, {64.1, -21.9}, {19.4, -99.1}};
    for (auto t : targets) {
        bool shown = globe.forward(t.lon, t.lat, &x, &y);
        double arc = greatCircleKm(39.0, -98.0, t.lat, t.lon) / 6371.0;
        double bearing = std::fmod(std::atan2(x, y) * kDeg + 360.0, 360.0);
        CHECK(shown && std::fabs(std::hypot(x, y) - kDeg * std::sin(arc)) < 1e-6 &&
                  std::fabs(std::remainder(bearing - initialBearing(39.0, -98.0, t.lat, t.lon), 360.0)) < 1e-6,
              "globe: %f at %f (geo: %f at %f)", std::hypot(x, y), bearing, kDeg * std::sin(arc), initialBearing(39.0, -98.0, t.lat, t.lon));
    }
    globe.forward(-98.0, 39.0, &x, &y);
    CHECK(std::hypot(x, y) < 1e-9 && !globe.forward(151.2, -33.9, &x, &y) && !globe.visible(151.2, -33.9) && !globe.inverse(58, 0, &lon, &lat) &&
              globe.inverse(57, 0, &lon, &lat),
          "globe centre, Sydney behind, outside the disc");
    auto onDisc = [&](const std::vector<ShapePiece> &pieces) {
        for (const ShapePiece &p : pieces)
            for (const auto &q : p.pts)
                if (std::hypot(q.first, q.second) > kDeg + 1e-6) return false;
        return true;
    };
    auto onRim = [&](std::pair<double, double> q) { return std::fabs(std::hypot(q.first, q.second) - kDeg) < 1e-6; };
    // A line from Kansas to Sydney goes behind at the horizon, 90 degrees out.
    std::vector<ShapePiece> line = projectShape(globe, greatCirclePath(39.0, -98.0, -33.9, 151.2, 2), false, false);
    CHECK(line.size() == 1 && std::hypot(line[0].pts.front().first, line[0].pts.front().second) < 1e-9 && onRim(line[0].pts.back()) &&
              !line[0].closed,
          "a line going behind ends on the rim (%zu pieces)", line.size());
    // Sydney to Perth is all behind; a line in and out of view is cut twice.
    CHECK(projectShape(globe, greatCirclePath(-33.9, 151.2, -31.9, 115.9, 2), false, false).empty(), "a line all behind is dropped");
    Projector fromPole(Projection::Globe, 90, 0);
    std::vector<std::pair<double, double>> equatorish;
    for (double lo = -180; lo <= 180; lo += 5) equatorish.emplace_back(lo, 10 * std::sin(lo * M_PI / 45));
    std::vector<ShapePiece> wave = projectShape(fromPole, equatorish, false, false);
    CHECK(wave.size() == 4 && onDisc(wave) && onRim(wave[0].pts.back()) && onRim(wave[1].pts.front()), "a line dipping behind four times: %zu pieces",
          wave.size());
    // Polygons: one in front stays as it is; one behind is dropped; one across the horizon
    // follows the rim behind.
    std::vector<std::pair<double, double>> kansas = {{-100, 37}, {-95, 37}, {-95, 40}, {-100, 40}},
                                           australia = {{115, -35}, {150, -35}, {150, -12}, {115, -12}};
    std::vector<ShapePiece> front = projectShape(globe, kansas, true, false);
    CHECK(front.size() == 1 && front[0].closed && front[0].pts.size() == 4 && projectShape(globe, australia, true, false).empty(),
          "polygons in front and behind");
    std::vector<std::pair<double, double>> band = {{-120, -20}, {-40, -20}, {-40, -60}, {-120, -60}};  // reaches past the horizon south of Kansas
    std::vector<ShapePiece> cut = projectShape(globe, band, true, false);
    size_t rimPts = 0;
    for (const auto &q : cut.empty() ? std::vector<std::pair<double, double>>() : cut[0].pts) rimPts += onRim(q);
    CHECK(cut.size() == 1 && cut[0].closed && onDisc(cut) && rimPts >= 3, "a polygon across the horizon keeps to the rim (%zu rim points)", rimPts);
    // A continent round the antipode, seen from the far side: the disc outside it is added
    // the other way round. From (-40, 174), the antipode (40, -6) is in this box, and so is
    // the box's west edge at 40 E... behind; its east edge at 150 E shows.
    Projector nz(Projection::Globe, -40, 174);
    std::vector<std::pair<double, double>> eurasia = {{-10, 35}, {150, 35}, {150, 70}, {-10, 70}};
    std::vector<ShapePiece> inv = projectShape(nz, eurasia, true, false);
    double a0 = 0, a1 = 0;
    if (inv.size() == 2)
        for (int k = 0; k < 2; ++k)
            for (size_t i = 0, j = inv[k].pts.size() - 1; i < inv[k].pts.size(); j = i++)
                (k ? a1 : a0) += inv[k].pts[j].first * inv[k].pts[i].second - inv[k].pts[i].first * inv[k].pts[j].second;
    CHECK(inv.size() == 2 && onDisc(inv) && a0 * a1 < 0 && std::fabs(a1 / 2) > 10000, "round the antipode: the rim added the other way (%zu pieces)",
          inv.size());
    // Without the antipode inside, no rim is added.
    CHECK(projectShape(globe, band, true, false).size() == 1, "no added rim when the antipode is outside");
    // The flat maps: a polygon is one closed piece; a path over the 180th meridian splits.
    Projector flat(Projection::Equirectangular);
    CHECK(projectShape(flat, kansas, true, false).size() == 1 && projectShape(flat, kansas, true, false)[0].closed &&
              projectShape(flat, greatCirclePath(35.7, 139.7, 21.3, -157.9, 2), false, true).size() == 2 &&
              projectShape(flat, greatCirclePath(35.7, 139.7, 21.3, -157.9, 2), false, false).size() == 1,
          "flat maps: closed polygon, path split at the 180th meridian only when it wraps");
    // Lines arched over the globe, Kansas to London: both ends on the surface, the middle
    // `rise` above it. Seen from above the start, an arch that only rises is still a straight
    // line (a great circle through the centre is one); the lean is what bends it.
    {
        auto radius = [](const SpacePoint &q) { return std::sqrt(q.x * q.x + q.y * q.y + q.z * q.z); };
        std::vector<SpacePoint> up = archedPath(39.0, -98.0, 51.5, -0.1, 0.2, 0), lean = archedPath(39.0, -98.0, 51.5, -0.1, 0.2, 35);
        const SpacePoint &mid = up[up.size() / 2], &leanMid = lean[lean.size() / 2];  // the samples nearest half-way
        CHECK(up.size() > 20 && std::fabs(radius(up.front()) - 1) < 1e-12 && std::fabs(radius(up.back()) - 1) < 1e-12 &&
                  std::fabs(radius(mid) - 1.2) < 1e-3 && radius(leanMid) < 1.2 && radius(leanMid) > 1.15,
              "an arch: ends on the surface, the middle %.3f radii out (leaning: %.3f)", radius(mid), radius(leanMid));
        std::vector<ShapePiece> flat = projectSpace(globe, up), bent = projectSpace(globe, lean);
        auto offLine = [&](const ShapePiece &piece) {  // the furthest a point is from the straight line between the ends
            double ex = piece.pts.back().first - piece.pts.front().first, ey = piece.pts.back().second - piece.pts.front().second, most = 0;
            for (const auto &q : piece.pts)
                most = std::max(most, std::fabs(ex * (q.second - piece.pts.front().second) - ey * (q.first - piece.pts.front().first)) /
                                    std::hypot(ex, ey));
            return most;
        };
        double x2 = 0, y2 = 0;
        globe.forward(-0.1, 51.5, &x2, &y2);
        CHECK(flat.size() == 1 && bent.size() == 1 && offLine(flat[0]) < 1e-9 &&
                  std::fabs(offLine(bent[0]) - 0.2 * std::sin(35 * M_PI / 180) * kDeg) < 0.02 &&
                  std::hypot(bent[0].pts.front().first, bent[0].pts.front().second) < 1e-9 &&
                  std::hypot(bent[0].pts.back().first - x2, bent[0].pts.back().second - y2) < 1e-9,
              "from above its start: rising only stays straight (%.2g off), leaning bows %.2f; it ends at London's place",
              offLine(flat[0]), offLine(bent[0]));
        // To Sydney, behind the globe: the arch shows over the horizon, past the globe's edge,
        // then goes behind it, ending on the edge.
        std::vector<ShapePiece> far = projectSpace(globe, archedPath(39.0, -98.0, -33.9, 151.2, 0.4, 35));
        double furthest = 0;
        for (const auto &q : far.empty() ? std::vector<std::pair<double, double>>() : far[0].pts)
            furthest = std::max(furthest, std::hypot(q.first, q.second));
        CHECK(far.size() == 1 && furthest > kDeg * 1.1 && std::fabs(std::hypot(far[0].pts.back().first, far[0].pts.back().second) - kDeg) < 1e-3 &&
                  projectSpace(globe, {{-0.5, 0.9, -0.7}, {-0.6, 0.8, -0.75}}).empty() && projectSpace(merc, up).empty(),
              "an arch to the far side shows %.0f past the edge and ends on it; behind the globe, and on flat maps, nothing", furthest - kDeg);
    }
    // Great circles and destinations.
    std::vector<std::pair<double, double>> path = greatCirclePath(39.0, -98.0, 51.5, -0.1, 2);
    double mid = greatCircleKm(39.0, -98.0, path[path.size() / 2].second, path[path.size() / 2].first);
    CHECK(path.size() > 30 && path.front().first == -98.0 && std::fabs(path.back().first + 0.1) < 1e-9 &&
              std::fabs(mid - greatCircleKm(39.0, -98.0, 51.5, -0.1) / 2) < 120,
          "great-circle path: %zu points, midpoint %f km", path.size(), mid);
    double la2 = 0, lo2 = 0;
    destinationPoint(39.0, -98.0, 45, 2500, &la2, &lo2);
    CHECK(std::fabs(greatCircleKm(39.0, -98.0, la2, lo2) - 2500) < 1e-6 && std::fabs(initialBearing(39.0, -98.0, la2, lo2) - 45) < 1e-6,
          "destination 2500 km at 45 degrees");
}

// The Map's colours. CIEDE2000 against Sharma, Wu and Dalal's (2005) published test data
// (hajim.rochester.edu/ece/sites/gsharma/ciede2000/dataNprograms/ciede2000testdata.txt, read
// 2026-10-10); the colour-blind safe palette under simulated colour-vision deficiency, on the
// dark map it is drawn on. The thresholds hold what the palette reaches, so a change that
// makes it worse fails; there is no agreed minimum (Tol and Petroff use their own measures).
static void testPalettes() {
    static const double sharma[][7] = {
        {50, 2.6772, -79.7751, 50, 0, -82.7485, 2.0425},        {50, 3.1571, -77.2803, 50, 0, -82.7485, 2.8615},
        {50, 2.8361, -74.0200, 50, 0, -82.7485, 3.4412},        {50, -1.3802, -84.2814, 50, 0, -82.7485, 1.0000},
        {50, -1.1848, -84.8006, 50, 0, -82.7485, 1.0000},       {50, -0.9009, -85.5211, 50, 0, -82.7485, 1.0000},
        {50, 0, 0, 50, -1, 2, 2.3669},                          {50, -1, 2, 50, 0, 0, 2.3669},
        {50, 2.49, -0.001, 50, -2.49, 0.0009, 7.1792},          {50, 2.49, -0.001, 50, -2.49, 0.0010, 7.1792},
        {50, 2.49, -0.001, 50, -2.49, 0.0011, 7.2195},          {50, 2.49, -0.001, 50, -2.49, 0.0012, 7.2195},
        {50, -0.001, 2.49, 50, 0.0009, -2.49, 4.8045},          {50, -0.001, 2.49, 50, 0.0010, -2.49, 4.8045},
        {50, -0.001, 2.49, 50, 0.0011, -2.49, 4.7461},          {50, 2.5, 0, 50, 0, -2.5, 4.3065},
        {50, 2.5, 0, 73, 25, -18, 27.1492},                     {50, 2.5, 0, 61, -5, 29, 22.8977},
        {50, 2.5, 0, 56, -27, -3, 31.9030},                     {50, 2.5, 0, 58, 24, 15, 19.4535},
        {50, 2.5, 0, 50, 3.1736, 0.5854, 1.0000},               {50, 2.5, 0, 50, 3.2972, 0, 1.0000},
        {50, 2.5, 0, 50, 1.8634, 0.5757, 1.0000},               {50, 2.5, 0, 50, 3.2592, 0.3350, 1.0000},
        {60.2574, -34.0099, 36.2677, 60.4626, -34.1751, 39.4387, 1.2644},
        {63.0109, -31.0961, -5.8663, 62.8187, -29.7946, -4.0864, 1.2630},
        {61.2901, 3.7196, -5.3901, 61.4292, 2.2480, -4.9620, 1.8731},
        {35.0831, -44.1164, 3.7933, 35.0232, -40.0716, 1.5901, 1.8645},
        {22.7233, 20.0904, -46.6940, 23.0331, 14.9730, -42.5619, 2.0373},
        {36.4612, 47.8580, 18.3852, 36.2715, 50.5065, 21.2231, 1.4146},
        {90.8027, -2.0831, 1.4410, 91.1528, -1.6435, 0.0447, 1.4441},
        {90.9257, -0.5406, -0.9208, 88.6381, -0.8985, -0.7239, 1.5381},
        {6.7747, -0.2908, -2.4247, 5.8714, -0.0985, -2.2286, 0.6377},
        {2.0776, 0.0795, -1.1350, 0.9033, -0.0636, -0.5514, 0.9082}};
    double worst = 0;
    for (const auto &r : sharma) worst = std::max(worst, std::fabs(deltaE2000Lab(r[0], r[1], r[2], r[3], r[4], r[5]) - r[6]));
    CHECK(worst < 1e-4, "CIEDE2000 matches Sharma's 34 test pairs (worst %.6f)", worst);
    const Vision visions[] = {Vision::Normal, Vision::Protan, Vision::Deutan, Vision::Tritan};
    bool neutral = true;
    for (Vision v : visions) neutral &= simulateVision(0xFFFFFF, v) == 0xFFFFFF && simulateVision(0x000000, v) == 0;
    CHECK(neutral && simulateVision(0xFF0000, Vision::Protan) != 0xFF0000 && simulateVision(0x00FF00, Vision::Deutan) != 0x00FF00,
          "simulated vision keeps white and black, changes red and green");
    // The smallest difference between two colours, or a colour and the map, in any vision.
    auto apart = [&](unsigned a, unsigned b) {
        double d = 1e9;
        for (Vision v : visions) d = std::min(d, deltaE2000(simulateVision(a, v), simulateVision(b, v)));
        return d;
    };
    const MapPalette &safe = mapPalette(1);
    const unsigned map[] = {safe.ocean, safe.land, safe.background};
    auto fromMap = [&](unsigned c) {
        double d = 1e9;
        for (unsigned m : map) d = std::min(d, apart(c, m));
        return d;
    };
    std::vector<unsigned> bands = colourBlindBandSet();
    bands.push_back(kUnknownBandColour);  // the other bands' grey
    double pairs = 1e9, edge = 1e9;
    for (size_t i = 0; i < bands.size(); ++i) {
        for (size_t j = i + 1; j < bands.size(); ++j) pairs = std::min(pairs, apart(bands[i], bands[j]));
        if (bands[i] != kUnknownBandColour) edge = std::min(edge, fromMap(bands[i]));
    }
    CHECK(std::string(safe.name) == "Colour-blind safe" && safe.safeBands && pairs >= 14.5 && edge >= 22,
          "colour-blind safe bands: every two %.1f apart, %.1f from the map, in normal, protan, deutan and tritan vision", pairs, edge);
    double viridisPairs = 1e9;
    for (int i = 0; i < 7; ++i) viridisPairs = std::min(viridisPairs, apart(viridisColour(i / 7.0), viridisColour((i + 1) / 7.0)));
    CHECK(viridisPairs < 10, "viridis's neighbouring steps, used for bands before, are only %.1f apart", viridisPairs);
    double three = std::min({apart(safe.qualitative[0], safe.qualitative[1]), apart(safe.qualitative[0], safe.qualitative[2]),
                             apart(safe.qualitative[1], safe.qualitative[2])});
    double marks = 1e9;
    for (unsigned c : {safe.confirmed, safe.worked, safe.dxccConfirmed, safe.dxccWorked, safe.park, safe.me}) marks = std::min(marks, fromMap(c));
    CHECK(three >= 19.5 && marks >= 20 && apart(safe.confirmed, safe.worked) >= 30 && apart(safe.dxccConfirmed, safe.dxccWorked) >= 30 &&
              fromMap(viridisColour(safe.rampFrom)) >= 14,
          "colour-blind safe modes %.1f apart; markers %.1f from the map; counts start %.1f from it", three, marks,
          fromMap(viridisColour(safe.rampFrom)));
    // Modes and the 13 other programs each get their own colour, on every palette.
    bool unique = true;
    for (size_t i = 0; i < mapPaletteCount(); ++i) {
        std::set<unsigned> seen(mapPalette((int)i).qualitative.begin(), mapPalette((int)i).qualitative.end());
        unique &= mapPalette((int)i).qualitative.size() >= 13 && seen.size() == mapPalette((int)i).qualitative.size();
    }
    double wide = 1e9, firstSeven = 1e9;
    for (size_t i = 0; i < safe.qualitative.size(); ++i)
        for (size_t j = i + 1; j < safe.qualitative.size(); ++j) {
            double d = apart(safe.qualitative[i], safe.qualitative[j]);
            wide = std::min(wide, d);
            if (j < 7) firstSeven = std::min(firstSeven, d);
        }
    CHECK(unique && firstSeven >= 14.5 && wide >= 10,
          "every palette has a colour for each mode and program (colour-blind safe: first seven %.1f apart, all %.1f)", firstSeven, wide);
    // Given out to the most used bands, in frequency order; the rest grey.
    std::map<std::string, size_t> counts = {{"40m", 500}, {"20m", 900}, {"80m", 30}, {"15m", 200}, {"10m", 150}, {"17m", 90},
                                            {"30m", 120}, {"6m", 60},   {"2m", 5}};
    std::map<std::string, unsigned> given = colourBlindBandColours(counts);
    const std::vector<unsigned> &set = colourBlindBandSet();
    CHECK(given.size() == 7 && !given.count("80m") && !given.count("2m") && given["40m"] == set[0] && given["30m"] == set[1] &&
              given["20m"] == set[2] && given["6m"] == set[6] && pskReporterBandColour("20m") == 0xF2C40C && bandOrder("160m") < bandOrder("2m"),
          "the seven most used bands get the set in frequency order (%zu given)", given.size());
}

// The 1:10m detail file, as built (data/map-detail.bin): every layer there, cities with
// names, a damaged copy refused.
static void testDetail(const char *path) {
    std::ifstream in(path, std::ios::binary);
    std::stringstream ss;
    ss << in.rdbuf();
    std::string bytes = ss.str();
    MapDetail detail;
    std::string why;
    CHECK(detail.load(bytes, &why), "map-detail.bin loads: %s", why.c_str());
    size_t landPoints = 0;
    for (const DetailShape &s : detail.shapes(DetailLayer::Land)) landPoints += s.count;
    CHECK(landPoints > 200000 && detail.shapes(DetailLayer::Lakes).size() > 1000 && detail.shapes(DetailLayer::Rivers).size() > 1000 &&
              detail.shapes(DetailLayer::Borders).size() > 1000 && detail.shapes(DetailLayer::States).size() > 10000 &&
              detail.shapes(DetailLayer::Urban).size() > 5000 && detail.cities().size() > 7000,
          "detail layers: %zu land points, %zu cities", landPoints, detail.cities().size());
    const DetailCity *chicago = nullptr;
    for (const DetailCity &c : detail.cities())
        if (c.name == "Chicago") chicago = &c;
    CHECK(chicago && std::fabs(chicago->lat - 41.88) < 0.2 && std::fabs(chicago->lon + 87.63) < 0.2 && chicago->population > 1000000 &&
              detail.cities()[0].population >= detail.cities()[1].population,
          "cities: Chicago where it is, the most populous first");
    // Lake Michigan near Chicago: a lake shape there, and Lake Michigan's points in its box.
    std::vector<size_t> lakes = detail.within(DetailLayer::Lakes, -87.8, 41.8, -87.5, 42.0);
    bool ok = !lakes.empty();
    for (size_t i : lakes) {
        const DetailShape &s = detail.shapes(DetailLayer::Lakes)[i];
        for (const auto &p : detail.points(DetailLayer::Lakes, s))
            ok &= p.first >= s.west - 0.011 && p.first <= s.east + 0.011 && p.second >= s.south - 0.011 && p.second <= s.north + 0.011;
    }
    CHECK(ok && detail.within(DetailLayer::Urban, -87.8, 41.8, -87.5, 42.0).size() > 0, "shapes in a box: Lake Michigan and Chicago's urban area");
    MapDetail broken;
    CHECK(!broken.load(bytes.substr(0, bytes.size() / 2)) && broken.empty() && !broken.load("ADIFMAP1") && !broken.load(bytes + "x") &&
              !broken.load("not a map at all"),
          "a cut, padded or wrong file is refused");
}

// The Logbook's filter bar: each record's facts, and the filters applied together.
static void testLogFilter() {
    namespace lf = adif::logfilter;
    const std::string log =
        "log\n<ADIF_VER:5>3.1.7\n<EOH>\n"
        "<CALL:4>K1AB<QSO_DATE:8>20260105<BAND:3>20M<MODE:2>CW<GRIDSQUARE:6>FN42aa<MY_GRIDSQUARE:6>EN52wa<LOTW_QSL_RCVD:1>Y"
        "<NAME:3>Bob<QTH:6>Boston<TX_PWR:1>5<POTA_REF:7>US-0001<EOR>\n"
        "<CALL:5>DL1XX<QSO_DATE:8>20260610<BAND:3>40m<MODE:3>SSB<SUBMODE:3>USB<LOTW_QSL_SENT:1>Y<TX_PWR:3>400<CQZ:2>14<ITUZ:2>28"
        "<DXCC:3>230<EOR>\n"
        "<CALL:5>W7XYZ<QSO_DATE:8>20261201<BAND:3>20m<MODE:3>FT8<DISTANCE:4>2500<SOTA_REF:9>W7A/AW-01<QSL_RCVD:1>V"
        "<NAME:3>Amy<QTH:7>Phoenix<GRIDSQUARE:4>DM33<EOR>\n";
    adif::LintResult r = lintModel(log);
    std::vector<lf::Facts> f = lf::facts(log, r, {}, "");
    CHECK(f.size() == 3 && f[0].band == "20m" && f[0].modeGroup == 0 && f[1].submode == "USB" && f[1].modeGroup == 1 &&
              f[2].modeGroup == 2 && f[0].byLotw && !f[0].uploaded && f[1].uploaded && f[2].byCard,
          "logfilter: the bands, modes, groups and confirmations");
    CHECK(f.size() == 3 && f[0].programs.count("POTA") && f[2].programs.count("SOTA") && f[1].dxcc == 230 && f[1].cq == 14 &&
              f[1].itu == 28 && f[0].watts == 5 && f[1].watts == 400 && f[2].watts < 0 && !f[0].incomplete && f[1].incomplete,
          "logfilter: programs, entity, zones, power, incomplete");
    // Distance: DISTANCE as written; else from MY_GRIDSQUARE (EN52wa) to FN42aa, about 1,300 km; else from the home grid.
    CHECK(f.size() == 3 && f[2].km == 2500 && f[0].km > 1200 && f[0].km < 1450 && f[1].km < 0, "logfilter: distances %.0f %.0f %.0f",
          f.size() == 3 ? f[0].km : 0, f.size() == 3 ? f[1].km : 0, f.size() == 3 ? f[2].km : 0);
    auto shown = [&](const lf::Filter &flt) {
        std::string calls;
        for (size_t i = 0; i < f.size(); ++i)
            if (lf::matches(flt, f[i])) calls += std::to_string(i);
        return calls;
    };
    lf::Filter any;
    CHECK(shown(any) == "012" && any.count() == 0, "logfilter: no filter shows every QSO");
    lf::Filter band;
    band.band = "20M";
    lf::Filter phone;
    phone.modeGroup = 1;
    lf::Filter usb;
    usb.mode = "usb";
    lf::Filter dates;
    dates.from = "20260601";
    lf::Filter until;
    until.to = "20260610";
    CHECK(shown(band) == "02" && shown(phone) == "1" && shown(usb) == "1" && shown(dates) == "12" && shown(until) == "01",
          "logfilter: band, mode group, a mode by its submode, from and to");
    lf::Filter conf, notConf, card, notUp;
    conf.confirmation = lf::Confirmation::confirmed;
    notConf.confirmation = lf::Confirmation::notConfirmed;
    card.confirmation = lf::Confirmation::card;
    notUp.confirmation = lf::Confirmation::notUploaded;
    CHECK(shown(conf) == "02" && shown(notConf) == "1" && shown(card) == "2" && shown(notUp) == "02",
          "logfilter: confirmed, not, by card, not uploaded");
    lf::Filter pota, grid, zone, near, unknown, qrp, over, noPower, incomplete;
    pota.program = "pota";
    grid.grid = "fn";
    zone.cq = 14;
    near.kmTo = 2000;
    unknown.distanceUnknown = true;
    qrp.power = lf::Power::qrp;
    over.power = lf::Power::over100;
    noPower.power = lf::Power::notRecorded;
    incomplete.problems = lf::Problems::incomplete;
    CHECK(shown(pota) == "0" && shown(grid) == "0" && shown(zone) == "1" && shown(near) == "0" && shown(unknown) == "1" &&
              shown(qrp) == "0" && shown(over) == "1" && shown(noPower) == "2" && shown(incomplete) == "1",
          "logfilter: program, grid, zone, distance, unknown distance, power, incomplete");
    lf::Filter both;
    both.band = "20m";
    both.confirmation = lf::Confirmation::card;
    both.kmFrom = 2000;
    CHECK(shown(both) == "2" && both.count() == 3, "logfilter: filters apply together, and are counted (%d)", both.count());
    // A bar of the Summary clicked: the QSOs counting under it in its block. 2026-01-05 was a Monday.
    lf::Filter month, park;
    month.pickWhat = "months", month.pick = "202606";
    park.pickWhat = "activations", park.pick = "US-0001";
    lf::Facts monday = f.empty() ? lf::Facts() : f[0];
    monday.time = "1405";
    monday.myParks = {"US-0001", "US-0002"};
    CHECK(shown(month) == "1" && month.count() == 1 && shown(park).empty() && lf::matches(park, monday) &&
              lf::keysOf("hours", monday) == std::vector<std::string>{"0-14"} && lf::keysOf("hours", f[1]).empty() &&
              lf::keysOf("confirmed", f[2]) == std::vector<std::string>{"card"},
          "logfilter: a Summary bar's QSOs; the weekday and hour a QSO counts under");
}

// The awards sites' last answers, kept and read back.
static void testAwardsAnswers() {
    namespace sv = adif::services;
    sv::AwardsAnswer a;
    a.at = 1798416000.5, a.who = "K1AB", a.message = "10 \"parks\"", a.severity = 0;
    sv::Award won, next;
    won.name = "Hunter Bronze", won.earned = true, won.earnedOn = "2026-03-14";
    next.name = "Hunter Silver", next.threshold = 20, next.progress = 16;
    a.awards = {won, next};
    const auto back = sv::parseAwardsAnswers(sv::awardsAnswersJson({{"pota", a}}));
    const auto it = back.find("pota");
    CHECK(back.size() == 1 && it != back.end() && it->second.at == a.at && it->second.who == "K1AB" && it->second.message == a.message &&
              it->second.severity == 0 && it->second.awards.size() == 2 && it->second.awards[0].earned &&
              it->second.awards[0].earnedOn == "2026-03-14" && it->second.awards[1].threshold == 20 && it->second.awards[1].progress == 16 &&
              it->second.awards[1].percent == -1,
          "services: the awards sites' answers kept and read back");
    CHECK(sv::parseAwardsAnswers("nonsense").empty() && sv::parseAwardsAnswers("{\"pota\": 3}").empty(),
          "services: an unreadable file of answers gives none");
}

static void testLogCounts() {
    namespace lf = adif::logfilter;
    namespace lc = adif::logcounts;
    auto qso = [](const char *call, const char *band, const char *mode, const char *date, int dxcc, int cq, const char *state,
                  const char *grid, bool lotw, bool eqsl, bool card) {
        lf::Facts f;
        f.call = call, f.band = band, f.mode = mode, f.date = date, f.dxcc = dxcc, f.cq = cq, f.state = state, f.grid = grid;
        f.byLotw = lotw, f.byEqsl = eqsl, f.byCard = card;
        return f;
    };
    std::vector<lf::Facts> q = {
        qso("K1AB", "20m", "CW", "20260105", 291, 5, "MA", "FN42", true, false, false),
        qso("K1CD", "20m", "FT8", "20250105", 291, 5, "MA", "FN42", false, true, false),   // eQSL only
        qso("W7XY", "6m", "FT8", "20260301", 291, 3, "AZ", "DM33aa", false, false, true),
        qso("W7ZZ", "6m", "FT8", "20260302", 291, 3, "AZ", "DM43", false, false, false),
        qso("DL1XX", "40m", "SSB", "20261010", 230, 14, "", "JO62", false, false, false),
        qso("KH6AA", "2m", "FM", "20261111", 110, 31, "HI", "", true, false, false),     // no grid: no VUCC square
    };
    q[0].parks = {"US-0001"};
    q[1].parks = {"US-0001", "US-0002"};
    q.push_back(qso("W3DC", "20m", "SSB", "20261212", 291, 5, "DC", "", false, false, true));        // DC: Maryland for WAS
    q.push_back(qso("AO7X", "2m", "FM", "20261213", 291, 5, "VA", "FM18", true, false, false));       // a satellite QSO
    q.back().satellite = true;
    q.push_back(qso("JA1AG", "15m", "FT8", "20261214", 339, 25, "", "", false, true, false));        // eQSL AG: WAZ only
    q.back().eqslAg = true;
    lc::Summary s = lc::summarize(q, {});
    auto keys = [](const std::vector<lc::Count> &c) {
        std::string out;
        for (const lc::Count &x : c) out += (out.empty() ? "" : " ") + x.key + "=" + std::to_string(x.qsos);
        return out;
    };
    CHECK(s.qsos == 9 && s.confirmed == 7 && s.lotw == 3 && s.eqsl == 2 && s.card == 2, "logcounts: QSOs %zu, confirmed %zu", s.qsos,
          s.confirmed);
    CHECK(keys(s.bands) == "40m=1 20m=3 15m=1 6m=2 2m=2" && keys(s.modes) == "FT8=4 FM=2 SSB=2 CW=1" &&
              keys(s.years) == "2026=8 2025=1" && keys(s.entities) == "291=6 110=1 230=1 339=1",
          "logcounts: bands %s, modes %s, years %s, entities %s", keys(s.bands).c_str(), keys(s.modes).c_str(), keys(s.years).c_str(),
          keys(s.entities).c_str());
    q[0].km = 1000, q[2].km = 3000;
    const std::vector<lc::NewOnes> fresh = lc::newOnes(q, {});
    const lc::Distances far = lc::distances(q, {});
    const std::string zones = keys(lc::countBy("cqzones", q, {}));
    CHECK(keys(lc::countBy("bands", q, {})) == keys(s.bands) && zones == "3=2 5=4 14=1 25=1 31=1" &&
              keys(lc::countBy("confirmed", q, {})) == "card=2 eqsl=2 lotw=3",
          "logcounts: a block's counts, bands and zones in their own order (%s)", zones.c_str());
    CHECK(fresh.size() == 2 && fresh[0].year == "2025" && fresh[0].entities == 1 && fresh[0].states == 1 && fresh[1].entities == 3 &&
              far.longest == 3000 && far.call == "W7XY" && far.average == 2000 && far.unknown == 7,
          "logcounts: what was new each year; the longest and average distance");
    lc::Awards a = lc::awards(q, {});
    // DXCC: 4 entities; confirmed 291 (LoTW, card) and 110 (LoTW), not 339 (eQSL, which DXCC doesn't take). WAS: MA, AZ, HI, MD
    // (DC), VA: all confirmed by LoTW or card. WAZ: 5, 3, 14, 31, 25; confirmed 5, 3, 31 and 25 (eQSL AG). VUCC: 6m DM33, DM43
    // (DM33 by card); 2m none (no grid); SAT FM18 (LoTW). POTA: 2 parks.
    CHECK(a.dxcc.worked == 4 && a.dxcc.confirmed == 2 && a.was.worked == 5 && a.was.confirmed == 5 && a.was.of == 50 &&
              a.waz.worked == 5 && a.waz.confirmed == 4 && a.waz.of == 40 && a.pota.worked == 2 && a.pota.confirmed == 0,
          "logcounts: DXCC %zu/%zu, WAS %zu/%zu, WAZ %zu/%zu, POTA %zu", a.dxcc.worked, a.dxcc.confirmed, a.was.worked, a.was.confirmed,
          a.waz.worked, a.waz.confirmed, a.pota.worked);
    CHECK(a.vucc.size() == 2 && a.vucc[0].first == "6m" && a.vucc[0].second.worked == 2 && a.vucc[0].second.confirmed == 1 &&
              a.vucc[1].first == "SAT" && a.vucc[1].second.worked == 1 && a.vucc[1].second.confirmed == 1,
          "logcounts: VUCC per band of 50 MHz and up, by 4-character square, satellites apart (%zu)", a.vucc.size());
    // The Awards panel's lines: DXCC and its bands, WAS with what is missing, VUCC with what each band takes.
    const std::vector<lc::AwardLine> lines = lc::awardLines(q, {}, {"dxcc", "was", "waz", "vucc", "pota"}, {"dxcc"});
    std::string said;
    for (const lc::AwardLine &l : lines)
        said += (said.empty() ? "" : " ") + l.id + "=" + std::to_string(l.tally.confirmed) + "/" + std::to_string(l.tally.worked) + "/" +
                std::to_string(l.tally.of) + (l.missing.empty() ? "" : "-" + std::to_string(l.missing.size()));
    CHECK(said == "dxcc=2/4/100 dxcc.40m=0/1/100 dxcc.20m=1/1/100 dxcc.15m=0/1/100 dxcc.6m=1/1/100 dxcc.2m=2/2/100 was=5/5/50-45 "
                  "waz=4/5/40-35 vucc.6m=1/2/100 vucc.sat=1/1/100 pota=0/2/0" &&
              lc::vuccNeeds("70cm") == 50 && lc::vuccNeeds("23cm") == 25 && lc::vuccNeeds("20m") == 0,
          "logcounts: the award lines %s", said.c_str());
    lf::Filter line;
    line.pickWhat = "awards", line.pick = "vucc.sat";
    CHECK(lf::matches(line, q[7]) && !lf::matches(line, q[2]), "logfilter: the QSOs an award line counts");
    // Only the QSOs counted: the first two (MA twice, one square).
    lc::Awards two = lc::awards(q, {true, true, false, false, false, false});
    lc::Summary twoS = lc::summarize(q, {true, true});
    CHECK(two.dxcc.worked == 1 && two.was.worked == 1 && two.vucc.empty() && twoS.qsos == 2, "logcounts: only the QSOs counted");
}

// The amateur satellites: CelesTrak's OMM read, SGP4 against Vallado's published case, the frames against Kelso's worked examples,
// footprints, passes, short names and SatNOGS's transmitters.
// The satellites' shapes on the Map: a point in space on the globe's plane, the cap a footprint covers.
static void testSatelliteShapes() {
    const adif::Projector globe(adif::Projection::Globe, 0, 0);
    double x = 0, y = 0;
    CHECK(adif::projectSpacePoint(globe, {1.5, 0, 0}, &x, &y) && std::fabs(x) < 1e-9 && std::fabs(y) < 1e-9, "space: over the middle, in front");
    CHECK(!adif::projectSpacePoint(globe, {-1.5, 0.2, 0}, &x, &y) && std::fabs(x - 0.2 * 180 / M_PI) < 1e-9, "space: behind the globe, hidden");
    CHECK(adif::projectSpacePoint(globe, {-1.5, 0, 1.2}, &x, &y) && std::fabs(y - 1.2 * 180 / M_PI) < 1e-9, "space: behind, past its edge, seen");
    {  // A satellite's height as drawn: over the same place, every one's the same number of times its own.
        const double up = 1 + 420 / 6371.0;
        const adif::SpacePoint iss = adif::liftedPoint({0, 0.6 * up, 0.8 * up});
        auto times = [](double km) { return (adif::liftedPoint({1 + km / 6371, 0, 0}).x - 1) / (km / 6371); };
        CHECK(iss.x == 0 && std::fabs(iss.y / iss.z - 0.75) < 1e-9 && std::fabs(std::hypot(iss.y, iss.z) - 1.198) < 0.001 && std::fabs(times(420) - 3) < 1e-9 &&
                  std::fabs(times(1400) - 3) < 1e-9 && std::fabs(times(35786) - 3) < 1e-9 && adif::liftedPoint({1, 0, 0}).x == 1,
              "a satellite's height as drawn: the ISS %.3f radii out, QO-100 %.1f times its height", std::hypot(iss.y, iss.z), times(35786));
    }
    // Whether a place is in the shapes (an odd number of edges crossed going east), against its distance from the middle.
    auto inside = [](const std::vector<std::vector<std::pair<double, double>>> &shapes, double lon, double lat) {
        bool in = false;
        for (const auto &s : shapes)
            for (size_t i = 0, j = s.size() - 1; i < s.size(); j = i++)
                if ((s[i].second > lat) != (s[j].second > lat) &&
                    lon < (s[j].first - s[i].first) * (lat - s[i].second) / (s[j].second - s[i].second) + s[i].first)
                    in = !in;
        return in;
    };
    struct Cap {
        double lat, lon, radius;
        const char *what;
    };
    for (const Cap &c : {Cap{10, 20, 20, "in the open"}, Cap{-5, 172, 20, "over the 180th meridian"}, Cap{80, -60, 20, "over the north pole"},
                         Cap{-75, 170, 25, "over the south pole and the 180th meridian"}, Cap{0, 26, 81.3, "a geostationary one"}}) {
        const auto shapes = adif::capShapes(c.lat, c.lon, c.radius);
        int wrong = 0, tried = 0;
        bool bounded = !shapes.empty();
        for (const auto &s : shapes)
            for (const auto &[lon, lat] : s) bounded = bounded && std::fabs(lon) <= 180 && std::fabs(lat) <= 90;
        for (double lat = -88.5; lat < 90; lat += 3)
            for (double lon = -178.5; lon < 180; lon += 3) {
                const double from = adif::greatCircleKm(c.lat, c.lon, lat, lon) / 6371 * 180 / M_PI;
                if (std::fabs(from - c.radius) < 0.75) continue;  // at its edge, which is drawn in steps
                ++tried, wrong += inside(shapes, lon, lat) != (from < c.radius);
            }
        CHECK(bounded && tried > 5000 && wrong == 0, "a footprint's cap %s: %d of %d places wrong", c.what, wrong, tried);
        double worst = 0;
        const auto edge = adif::capCircle(c.lat, c.lon, c.radius);
        for (const auto &[lon, lat] : edge)
            worst = std::max(worst, std::fabs(adif::greatCircleKm(c.lat, c.lon, lat, lon) / 6371 * 180 / M_PI - c.radius));
        CHECK(edge.front() == edge.back() && worst < 0.02, "its edge %s (%.4f degrees off at most)", c.what, worst);
    }
    // The Earth-fixed place agrees with the point under it.
    const double r[3] = {5000, -3000, 3500}, jd = 2461401.25;
    double f[3];
    adif::sat::earthFixed(r, jd, f);
    const adif::sat::Geo g = adif::sat::subPoint(r, jd);
    CHECK(std::fabs(std::remainder(std::atan2(f[1], f[0]) * 180 / M_PI - g.lon, 360)) < 1e-9 && f[2] == r[2] &&
              std::fabs(std::hypot(f[0], f[1]) - std::hypot(r[0], r[1])) < 1e-9,
          "satellites: turned with the Earth, its longitude is the point's under it");
}

static void testSatellites() {
    namespace sat = adif::sat;
    const char *kCsv =
        "OBJECT_NAME,OBJECT_ID,EPOCH,MEAN_MOTION,ECCENTRICITY,INCLINATION,RA_OF_ASC_NODE,ARG_OF_PERICENTER,MEAN_ANOMALY,"
        "EPHEMERIS_TYPE,CLASSIFICATION_TYPE,NORAD_CAT_ID,ELEMENT_SET_NO,REV_AT_EPOCH,BSTAR,MEAN_MOTION_DOT,MEAN_MOTION_DDOT\r\n"
        // Vallado's verification case 00005 (SGP4-VER.TLE, its TLE turned to OMM: day 179.78495062 of 2000)
        "VANGUARD 1 (TEST),1958-002B,2000-06-27T18:50:19.733568,10.82419157,.1859667,34.2682,348.7242,331.7664,19.3264,0,U,5,475,"
        "41366,.28098E-4,.23E-6,0\r\n"
        "ISS (ZARYA),1998-067A,2026-12-26T16:04:20.616384,15.50007816,.00065658,51.6322,67.3895,170.3643,189.7473,0,U,25544,999,"
        "60159,.10663696E-3,.5637E-4,0\r\n"
        "ES'HAIL 2,2018-090A,2026-12-26T21:20:14.379648,1.00271185,.00012206,0.0224,26.6401,251.6576,162.9079,0,U,43700,999,"
        "2960,0,0,0\r\n"
        "BROKEN,2000-001A,yesterday,15,0,0,0,0,0,0,U,99999,1,1,0,0,0\r\n"
        "ERMINAZ-2U (AO-129),2025-001A,2026-12-26T00:00:00,15.2,.001,97.5,10,20,30,0,U,101098,1,1,.0001,0,0\r\n";
    std::vector<std::string> problems;
    std::vector<sat::Elements> els = sat::parseOmmCsv(kCsv, &problems);
    CHECK(els.size() == 4 && problems.size() == 1 && els[0].catalog == 5 && els[3].catalog == 101098 && els[1].name == "ISS (ZARYA)" &&
              std::fabs(els[1].inclination - 51.6322) < 1e-9 && els[2].objectId == "2018-090A",
          "satellites: OMM CSV read, a six-digit catalog number kept, a row with no epoch said (%zu rows, %zu problems)", els.size(),
          problems.size());

    // The catalog's launch dates and states (celestrak.org/satcat, read 2026-12-27); one released from the ISS has the station's date.
    const std::map<long long, sat::CatalogEntry> catalog = sat::parseCatalog(
        "OBJECT_NAME,OBJECT_ID,NORAD_CAT_ID,OBJECT_TYPE,OPS_STATUS_CODE,OWNER,LAUNCH_DATE,LAUNCH_SITE\r\nOSCAR 7 (AO-7),1974-089B,7530,PAY,P,US,1974-11-15,AFWTR"
        "\r\nKNACKSAT-2,1998-067YA,67683,PAY,+,THAI,1998-11-20,TYMSC\r\nNO DATE,2000-001A,99999,PAY,,US,,AFWTR\r\nBAD,2000-001B,x,PAY,+,US,2000-01-01\r\n");
    CHECK(catalog.size() == 3 && catalog.at(7530).launched == "1974-11-15" && catalog.at(7530).status == 'P' && catalog.at(67683).status == '+' &&
              catalog.at(99999).launched.empty() && catalog.at(99999).status == '?' && sat::releasedFromIss("1998-067YA") &&
              !sat::releasedFromIss("1998-067A") && !sat::releasedFromIss("1974-089B") && sat::launchYear("1974-089B") == "1974" &&
              sat::launchYear("").empty() && sat::launchYear("UNKNOWN-1").empty() && sat::parseCatalog("<html>no</html>").empty(),
          "satellites: launch dates and states from the catalog (%zu), and the ones released from the ISS told apart", catalog.size());
    using sat::State;
    CHECK(sat::stateOf('+', true, true) == State::Active && sat::stateOf('?', true, true) == State::Active && sat::stateOf('P', true, true) == State::Partial &&
              sat::stateOf('+', true, false) == State::Inactive && sat::stateOf('P', true, false) == State::Inactive &&
              sat::stateOf('-', true, true) == State::Inactive && sat::stateOf('D', false, false) == State::Inactive &&
              sat::stateOf('+', false, false) == State::Unknown,
          "satellites: a state from the catalog's code and whether a transmitter works, unknown until that is known");
    // What operators report to AMSAT (status.amsat.org/api/v1, 1.5, read 2026-12-28) comes before the lists.
    const std::vector<sat::Heard> heard = sat::parseAmsat(
        R"({"data":[{"name":"AO-7_[U/v]","report":"Not Heard","report_count":14,"latest_observation_time":"2026-12-28T03:00:00Z"},
            {"name":"AO-7_[V/a]","report":"Heard","report_count":22,"latest_observation_time":"2026-12-28T01:06:00Z"},
            {"name":"AO-7_[V/a]","report":"Not Heard","report_count":3,"latest_observation_time":"2026-12-28T02:00:00Z"},
            {"name":"KNACKSAT-2_[VHF_Digi]","report":"Telemetry Only","report_count":2,"latest_observation_time":"bad"},
            {"name":"X","report":"Heard","report_count":"many"},{"report":"Heard","report_count":1},7],"meta":{}})",
        R"({"data":[{"name":"AO-7_[U/v]","norad_cat_id":7530},{"name":"AO-7_[V/a]","norad_cat_id":7530},{"name":"KNACKSAT-2_[VHF_Digi]","norad_cat_id":null}]})");
    CHECK(heard.size() == 3 && heard[0].catalog == 7530 && heard[0].mode == "U/v" && heard[0].notHeard == 14 && heard[0].last.empty() &&
              heard[1].heard == 22 && heard[1].notHeard == 3 && heard[1].last == "2026-12-28T01:06:00Z" && heard[2].catalog == 0 &&
              heard[2].name == "KNACKSAT-2" && heard[2].mode == "VHF Digi" && heard[2].telemetry == 2 && heard[2].last.empty() &&
              sat::parseAmsat("<html>", "").empty() && sat::parseAmsat(R"({"data":{}})", "").empty(),
          "satellites: AMSAT's reports, a row a mode (%zu)", heard.size());
    const std::map<long long, std::string> listed = sat::parseAmsatSatellites(
        R"({"data":[{"name":"SO-131_[V/u_FM]","norad_cat_id":101101},{"name":"AO-7_[U/v]","norad_cat_id":7530},{"name":"AO-7_[V/a]","norad_cat_id":7530},
            {"name":"HC1PX_[SSTV]","norad_cat_id":null},3]})");
    CHECK(listed.size() == 2 && listed.at(101101) == "SO-131" && listed.at(7530) == "AO-7" && sat::parseAmsatSatellites("no").empty() &&
              sat::askAgainAt(sat::Source::More, 200, 1000) == 1000 + 86400 && sat::askAgainAt(sat::Source::More, 403, 1000) == 1000 + 7200,
          "satellites: AMSAT's own list, by catalog number (%zu)", listed.size());
    auto one = [](int yes, int telemetry, int no) { return sat::Heard{1, "A", "FM", yes, telemetry, no, ""}; };
    CHECK(sat::stateOf('P', true, true, {one(35, 0, 3)}) == State::Active && sat::stateOf('+', true, true, {heard[0], heard[1]}) == State::Partial &&
              sat::stateOf('+', true, true, {one(1, 0, 8)}) == State::Partial && sat::stateOf('+', true, true, {one(0, 2, 5)}) == State::Telemetry &&
              sat::stateOf('+', true, true, {one(0, 0, 23)}) == State::NotHeard && sat::stateOf('+', true, true, {one(0, 0, 1)}) == State::Active &&
              sat::stateOf('+', true, false, {one(0, 0, 5)}) == State::Inactive && sat::stateOf('-', true, false, {one(3, 0, 0)}) == State::Active &&
              sat::stateOf('D', true, true, {one(3, 0, 0)}) == State::Inactive,
          "satellites: what operators hear comes before the lists; one report of not hearing it changes nothing");

    // SGP4 (Vallado's code) against its published ephemeris for 00005 (TestSGP4/00005.e: TEME km, km/s, at 0 and 360 minutes).
    sat::Orbit vanguard(els[0]);
    double r[3], v[3], r6[3], v6[3];
    const bool ran = vanguard.ok() && vanguard.teme(els[0].epochJd, r, v) && vanguard.teme(els[0].epochJd + 0.25, r6, v6);
    auto off = [](const double a[3], double x, double y, double z) { return std::max({std::fabs(a[0] - x), std::fabs(a[1] - y), std::fabs(a[2] - z)}); };
    const double atEpoch = off(r, 7022.46529266, -1400.08296755, 0.03995155), vAtEpoch = off(v, 1.893841015, 6.405893759, 4.534807250);
    const double at360 = off(r6, -7154.03120202, -3783.17682504, -3536.19412294), vAt360 = off(v6, 4.741887409, -4.151817765, -2.093935425);
    CHECK(ran && atEpoch < 1e-3 && at360 < 1e-3 && vAtEpoch < 1e-6 && vAt360 < 1e-6 && std::fabs(vanguard.periodMinutes() - 133.04) < 0.01,
          "satellites: SGP4 as Vallado's 00005 case, %.2g km and %.2g km/s off at its epoch, %.2g and %.2g at 360 minutes", atEpoch, vAtEpoch,
          at360, vAt360);

    // The frames against Kelso's worked examples (Orbital Coordinate Systems, Parts II and III).
    const double jdKelso = 2449991.875;  // 1995-10-01 09:00 UTC
    double station[3];
    sat::stationTeme({40, -75, 0}, jdKelso, station);
    const double jdMir = sat::julianDate(1995, 11, 18, 12, 46, 0);
    const double mir[3] = {-4400.594, 1932.870, 4760.712}, still[3] = {0, 0, 0};
    sat::Look look = sat::lookFrom({45, -93, 0}, mir, still, jdMir);
    sat::Geo under = sat::subPoint(mir, jdMir);
    CHECK(std::fabs(sat::gmst(jdKelso) - 2.524218) < 1e-5 && off(station, 1703.295, 4586.650, 4077.984) < 0.01,
          "satellites: sidereal time %.6f rad and the station at 40°N 75°W in ECI (%.3f %.3f %.3f km), as Kelso's", sat::gmst(jdKelso),
          station[0], station[1], station[2]);
    CHECK(std::fabs(look.azimuth - 100.36) < 0.01 && std::fabs(look.elevation - 81.52) < 0.01 && std::fabs(under.lat - 44.91) < 0.005 &&
              std::fabs(under.lon + 92.31) < 0.005 && std::fabs(under.heightKm - 397.507) < 0.01,
          "satellites: Mir over Minneapolis as Kelso's: azimuth %.2f, elevation %.2f; under it %.3f %.3f, %.3f km up", look.azimuth,
          look.elevation, under.lat, under.lon, under.heightKm);
    CHECK(std::fabs(sat::footprintKm(420) - 2250) < 10 && sat::footprintKm(420, 10) < sat::footprintKm(420) && sat::footprintKm(0) == 0,
          "satellites: the ISS's footprint %.0f km (about 2,250), %.0f km above 10°", sat::footprintKm(420), sat::footprintKm(420, 10));

    // Passes: the ISS over Madison in the day after its epoch, each rising, highest and setting in order, at the horizon at its ends;
    // QO-100 from London, always up.
    sat::Orbit iss(els[1]), qo100(els[2]);
    const sat::Geo madison{43.07, -89.40, 0.27}, london{51.5, -0.1, 0};
    std::vector<sat::Pass> issPasses = sat::passes(iss, madison, els[1].epochJd, 24, 20);
    const double kEnds = 0.07;  // the ends are found to a second, and the ISS climbs up to 0.062° a second at the horizon
    std::string wrong;
    for (const sat::Pass &p : issPasses) {
        sat::Look atRise, atTop, atSet;
        iss.look(p.rise, madison, &atRise), iss.look(p.highest, madison, &atTop), iss.look(p.set, madison, &atSet);
        const double minutes = (p.set - p.rise) * 1440;
        if (!(p.rise < p.highest && p.highest < p.set) || minutes < 0.5 || minutes > 12 || (!p.upAtStart && std::fabs(atRise.elevation) > kEnds) ||
            std::fabs(atSet.elevation) > kEnds || std::fabs(atTop.elevation - p.maxElevation) > 1e-6 || p.maxElevation > 90)
            wrong += " " + std::to_string(minutes);
    }
    std::vector<sat::Pass> high = sat::passes(iss, madison, els[1].epochJd, 24, 20, 30);
    std::vector<sat::Pass> geo = sat::passes(qo100, london, els[2].epochJd, 24);
    sat::Geo qoUnder;
    qo100.where(els[2].epochJd, &qoUnder);
    CHECK(issPasses.size() >= 3 && issPasses.size() <= 8 && wrong.empty() && high.size() < issPasses.size() && geo.size() == 1 &&
              geo[0].upAtStart && geo[0].set == 0 && std::fabs(qoUnder.lat) < 0.5 && std::fabs(qoUnder.lon - 25.9) < 1 &&
              std::fabs(qoUnder.heightKm - 35786) < 100,
          "satellites: %zu ISS passes over Madison in a day, each in order and at the horizon at its ends%s; %zu above 30°; QO-100 "
          "always up from London, over %.1f %.1f, %.0f km up",
          issPasses.size(), wrong.empty() ? "" : (" (not:" + wrong + ")").c_str(), high.size(), qoUnder.lat, qoUnder.lon, qoUnder.heightKm);

    sat::Elements notSgp4 = els[1];
    notSgp4.ephemerisType = 2;
    CHECK(!sat::Orbit(notSgp4).ok() && !sat::Orbit(notSgp4).where(els[1].epochJd, &qoUnder), "satellites: elements not SGP4's aren't placed");

    CHECK(sat::shortName("OSCAR 7 (AO-7)") == "AO-7" && sat::shortName("SAUDISAT 1C (SO-50)") == "SO-50" &&
              sat::shortName("MOZHAETS 4 (RS22)") == "RS22" && sat::shortName("INNOSAT 16 (RS92S7)") == "RS92S7" &&
              sat::shortName("ISS (ZARYA)") == "ISS" && sat::shortName("KKS-1 (KISEKI)") == "KKS-1" &&
              sat::shortName("O/OREOS (USA 219)") == "O/OREOS" && sat::shortName("ES'HAIL 2") == "QO-100" &&
              sat::shortName("RS-44 & BREEZE-KM R/B") == "RS-44" && sat::shortName("TEVEL2-4") == "TEVEL2-4" &&
              sat::shortName("2026-195A") == "2026-195A",
          "satellites: the names amateurs know them by, from CelesTrak's");

    const char *kTransmitters =
        R"([{"uuid":"Y9P","description":"Mode V/U FM Voice CTCSS 67.0 Hz","alive":true,"type":"Transceiver","uplink_low":145850000,)"
        R"("uplink_high":null,"downlink_low":436795000,"downlink_high":null,"mode":"FM","uplink_mode":"FM","invert":false,"baud":0.0,)"
        R"("norad_cat_id":27607,"status":"active"},{"description":"no number"},)"
        R"({"description":"Mode V TLM","alive":false,"type":"Transmitter","uplink_low":null,"downlink_low":149025000,)"
        R"("downlink_high":149025000,"mode":"FM","uplink_mode":null,"invert":false,"baud":44000.0,"norad_cat_id":27607,"status":"inactive"}])";
    problems.clear();
    {  // the kinds, as SatNOGS lists such transmitters
        auto made = [](const char *type, const char *mode, long long up, long long low, long long high) {
            sat::Transmitter t;
            t.type = type, t.mode = mode, t.uplinkLow = up, t.downlinkLow = low, t.downlinkHigh = high;
            return t;
        };
        const sat::Transmitter beacon = made("Transmitter", "CW", 0, 435605000, 0), fm = made("Transceiver", "FM", 145850000, 436795000, 0),
                               linear = made("Transponder", "USB", 145935000, 435610000, 435670000),
                               packet = made("Transceiver", "AFSK", 145825000, 145825000, 0), data = made("Transceiver", "GFSK", 436785000, 436785000, 0);
        sat::Transmitter named = made("Transceiver", "AFSK", 437825000, 437825000, 0);
        named.description = "Mode U APRS test";
        CHECK(sat::kindOf(beacon) == 0 && sat::kindOf(fm) == sat::kFm && sat::kindOf(linear) == sat::kLinear && sat::kindOf(packet) == sat::kAprs && sat::kindOf(named) == sat::kAprs && sat::kindOf(data) == sat::kDigital &&
                  sat::mainTransmitter({data, packet})->mode == "AFSK" &&
                  sat::kindOf(made("Transceiver", "USB", 1, 2, 0)) == 0 && sat::kindsOf({beacon, fm, packet, data}) == (sat::kFm | sat::kAprs | sat::kDigital) &&
                  sat::mainTransmitter({beacon, packet, fm})->mode == "FM" && sat::mainTransmitter({beacon})->mode == "CW" &&
                  !sat::mainTransmitter({}) && sat::mhzText(436795000) == "436.795" && sat::mhzText(435610000, 435670000) == "435.610\u2013435.670" &&
                  sat::mhzText(437812500) == "437.8125" && sat::mhzText(0).empty() && sat::nameKey("ao-7") == "AO7" && sat::nameKey("ARISS") == "ISS",
              "a satellite's kinds: FM, linear, APRS, other digital, a beacon none; the one to name first; its frequencies; names compared");
    }
    std::vector<sat::Transmitter> tx = sat::parseSatnogsTransmitters(kTransmitters, &problems);
    CHECK(tx.size() == 2 && problems.size() == 1 && tx[0].alive && tx[0].uplinkLow == 145850000 && tx[0].uplinkHigh == 0 &&
              tx[0].downlinkLow == 436795000 && tx[0].uplinkMode == "FM" && tx[0].type == "Transceiver" && !tx[1].alive &&
              tx[1].baud == 44000 && tx[1].uplinkMode.empty() && sat::parseSatnogsTransmitters("{}").empty(),
          "satellites: SatNOGS's transmitters read (%zu, %zu problems)", tx.size(), problems.size());

    using sat::Source;
    CHECK(sat::askAgainAt(Source::Elements, 200, 1000) == 1000 + 7200 && sat::askAgainAt(Source::Transmitters, 200, 1000) == 1000 + 86400 &&
              sat::askAgainAt(Source::Reports, 200, 1000) == 1000 + 3600 && sat::askAgainAt(Source::Reports, 429, 1000) == 1000 + 7200 &&
              sat::askAgainAt(Source::ReportNames, 200, 1000) == 1000 + 86400 && sat::askAgainAt(Source::Catalog, 200, 1000) == 1000 + 86400 && sat::askAgainAt(Source::Catalog, 403, 1000) == 1000 + 7200 &&
              sat::askAgainAt(Source::Elements, 403, 1000) == 1000 + 7200 && sat::askAgainAt(Source::Transmitters, 429, 1000) == 1000 + 7200 &&
              sat::askAgainAt(Source::Elements, 503, 1000) == 1000 + 900 && sat::askAgainAt(Source::Elements, 0, 1000) == 1000 + 600,
          "satellites: CelesTrak asked every 2 hours at most, SatNOGS once a day; 2 hours after a refusal, 15 minutes after a server's "
          "error, 10 with no answer");
}

// Working a satellite: Doppler against the published size, the fields of a QSO, and the coaching before, during and without a pass.
static void testSatelliteCoach() {
    namespace sat = adif::sat;
    CHECK(std::fabs(sat::dopplerHz(145.9e6, -7) - 3407) < 5 && std::fabs(sat::dopplerHz(435e6, 7) + 10157) < 5,
          "Doppler: %.0f Hz coming at 7 km/s on 145.9 MHz, %.0f going on 435", sat::dopplerHz(145.9e6, -7), sat::dopplerHz(435e6, 7));

    sat::Transmitter fm, linear, packet, beacon;
    fm.type = "Transceiver", fm.mode = fm.uplinkMode = "FM", fm.uplinkLow = 145850000, fm.downlinkLow = 436795000;
    fm.description = "Mode V/U FM Voice CTCSS 67.0 Hz";
    linear.type = "Transponder", linear.mode = "USB", linear.uplinkMode = "LSB", linear.invert = true;
    linear.uplinkLow = 145935000, linear.uplinkHigh = 145995000, linear.downlinkLow = 435610000, linear.downlinkHigh = 435670000;
    packet.type = "Transceiver", packet.mode = packet.uplinkMode = "AFSK", packet.uplinkLow = packet.downlinkLow = 145825000;
    beacon.type = "Transmitter", beacon.mode = "CW", beacon.downlinkLow = 435605000;
    sat::Transmitter high = fm;  // up on 70 cm, down on 2 m
    std::swap(high.uplinkLow, high.downlinkLow);
    sat::Transmitter ten = fm;
    ten.downlinkLow = 29400000;
    CHECK(sat::satMode(fm) == "V/U" && sat::satMode(high) == "U/V" && sat::satMode(packet) == "V/V" && sat::satMode(ten).empty() &&
              sat::satMode(beacon).empty() && sat::bandLetter(2400050000) == "S" && sat::bandLetter(10489500000) == "X" &&
              sat::bandLetter(1267000000) == "L" && sat::toneOf(fm) == "67.0" && sat::toneOf(linear).empty(),
          "SAT_MODE: %s, %s; none with 10 m or no uplink; the tone %s", sat::satMode(fm).c_str(), sat::satMode(high).c_str(), sat::toneOf(fm).c_str());

    auto said = [](const std::vector<std::pair<std::string, std::string>> &fields) {
        std::string out;
        for (const auto &f : fields) out += (out.empty() ? "" : " ") + f.first + "=" + f.second;
        return out;
    };
    const std::string byFm = said(sat::qsoFields("SO-50", &fm, "SSB")), byLinear = said(sat::qsoFields("RS-44", &linear, "FM")),
                      byCw = said(sat::qsoFields("RS-44", &linear, "CW")), unknown = said(sat::qsoFields("ISS", &beacon, "CW"));
    CHECK(byFm == "PROP_MODE=SAT SAT_NAME=SO-50 SAT_MODE=V/U BAND=2m FREQ=145.850 BAND_RX=70cm FREQ_RX=436.795 MODE=FM", "an FM satellite's QSO: %s",
          byFm.c_str());
    CHECK(byLinear == "PROP_MODE=SAT SAT_NAME=RS-44 SAT_MODE=V/U BAND=2m FREQ= BAND_RX=70cm FREQ_RX= MODE=SSB" &&
              byCw.find("MODE=CW") == std::string::npos && byCw.find(" MODE=") == std::string::npos,
          "a transponder's: its frequencies left to you, CW kept: %s; %s", byLinear.c_str(), byCw.c_str());
    CHECK(unknown == "PROP_MODE=SAT SAT_NAME=ARISS" && said(sat::qsoFields("AO-7", nullptr, "")) == "PROP_MODE=SAT SAT_NAME=AO-7",
          "nothing to work it by: its name alone, the ISS as LoTW has it: %s", unknown.c_str());
    CHECK(sat::transmitterFor({fm, linear}, "FM")->mode == "FM" && sat::transmitterFor({fm, linear}, "CW")->invert &&
              sat::transmitterFor({fm, linear}, "")->invert && sat::transmitterFor({fm}, "SSB")->mode == "FM",
          "the transmitter for New QSO's mode, else the main one");

    // The ISS's orbit as CelesTrak could give it, its drag 0, with SO-50's kind of repeater.
    std::vector<sat::Elements> els = sat::parseOmmCsv(
        "OBJECT_NAME,OBJECT_ID,EPOCH,MEAN_MOTION,ECCENTRICITY,INCLINATION,RA_OF_ASC_NODE,ARG_OF_PERICENTER,MEAN_ANOMALY,EPHEMERIS_TYPE,NORAD_CAT_ID,BSTAR\n"
        "ISS (ZARYA),1998-067A,2026-12-26T12:00:00,15.5,0.0005,51.6,120,60,300,0,25544,0\n");
    const sat::Orbit orbit(els.at(0));
    const sat::Heights heights = sat::heightsOf(els[0]);
    CHECK(heights.lowest > 400 && heights.highest < 430 && heights.highest - heights.lowest > 5 && heights.highest - heights.lowest < 9,
          "its heights from its elements: %.0f to %.0f km", heights.lowest, heights.highest);
    const sat::Geo home{43.07, -89.4, 0};
    const double start = els[0].epochJd;
    sat::Pass pass, high30;
    bool found = false;
    for (const sat::Pass &p : sat::passes(orbit, home, start, 72, 40))
        if (!found && p.maxElevation > 30) high30 = p, found = true;
    CHECK(found, "a pass over 30 degrees within three days");
    if (!found) return;
    const std::vector<sat::Transmitter> fmOnly{fm}, linearOnly{linear}, highOnly{high}, beaconOnly{beacon}, packetOnly{packet};
    sat::InHand in;
    in.name = "SO-50", in.orbit = &orbit, in.transmitters = &fmOnly, in.home = true, in.station = home;
    auto at = [&](double jd, const std::vector<sat::Transmitter> &tx) {
        in.now = jd, in.transmitters = &tx;
        return sat::coach(in, sat::passAt(orbit, home, jd, &pass) ? &pass : nullptr);
    };
    const double minute = 1.0 / 1440;
    sat::Coaching before = at(high30.rise - 4 * minute, fmOnly);
    CHECK(before.facts.size() == 2 && before.facts[0].rfind("SO-50 rises in 4 min, in the ", 0) == 0 && before.steps.size() == 4 && before.next == 0 &&
              before.steps[0].find("uplink 145.850 FM, tone 67.0 Hz; downlink 436.80") != std::string::npos && before.steps[2].find("\u2192 436.795 \u2192") != std::string::npos,
          "4 minutes before a pass: %s | %s | %s", before.facts[0].c_str(), before.steps[0].c_str(), before.steps[2].c_str());
    sat::Coaching during = at(high30.rise + minute, fmOnly);
    CHECK(during.next == 2 && during.facts[0].rfind("SO-50 is up: ", 0) == 0 && during.facts[0].find("rising to") != std::string::npos &&
              during.steps[2].rfind("Downlink 436.80", 0) == 0 && std::fabs(pass.rise - high30.rise) < minute / 30,
          "a minute into it: %s | %s", during.facts[0].c_str(), during.steps[2].c_str());
    sat::Coaching late = at(high30.set - minute, fmOnly);
    CHECK(late.facts[0].find("going down; 1 min left") != std::string::npos && late.steps[2].rfind("Downlink 436.78", 0) == 0, "a minute from its end: %s | %s",
          late.facts[0].c_str(), late.steps[2].c_str());
    sat::Coaching other = at(high30.rise + minute, highOnly);
    CHECK(other.steps[2].rfind("Uplink 436.78", 0) == 0 && other.steps[2].find("Step the uplink up") != std::string::npos,
          "up on 70 cm: the uplink stepped, low at first: %s", other.steps[2].c_str());
    sat::Coaching transponder = at(high30.rise + minute, linearOnly);
    CHECK(transponder.steps.size() == 4 && transponder.next == 3 && transponder.steps[0].rfind("Inverting transponder: LSB up on 2m, USB down on 70cm", 0) == 0 &&
              transponder.steps[2].find("the 70cm downlink") != std::string::npos && transponder.steps[3].rfind("Doppler now: downlink +", 0) == 0 &&
              transponder.steps[3].find("and falling") != std::string::npos,
          "a transponder during a pass: %s | %s", transponder.steps[0].c_str(), transponder.steps[3].c_str());
    CHECK(at(high30.rise + minute, packetOnly).steps[2].find("Doppler stays under 5 kHz") != std::string::npos &&
              at(high30.rise + minute, beaconOnly).steps.size() == 1 && at(high30.rise + minute, beaconOnly).next == 0,
          "both on 2 m: no steps; a beacon alone: nothing to work it by");
    sat::InHand nowhere = in;
    nowhere.home = false;
    sat::InHand none;
    none.name = "XX-1";
    CHECK(sat::coach(nowhere, nullptr).facts.at(0).find("grid") != std::string::npos && sat::coach(none, nullptr).facts.at(0).find("isn't known") != std::string::npos &&
              sat::coach(none, nullptr).steps.size() == 1 && sat::direction(359) == "N" && sat::direction(-45) == "NW" && sat::direction(200) == "S",
          "no grid, no orbit: said so; the directions");
}

static void testWorld() {
    size_t rings = layerShapeCount(MapLayer::Land110), points = 0;
    double minLat = 90, maxLat = -90;
    for (size_t i = 0; i < rings; ++i)
        for (const auto &p : layerShape(MapLayer::Land110, i)) {
            ++points;
            minLat = std::min(minLat, p.second), maxLat = std::max(maxLat, p.second);
            if (p.first < -180.01 || p.first > 180.01) CHECK(false, "longitude out of range: %f", p.first);
        }
    CHECK(rings > 100 && points > 4000 && minLat < -80 && maxLat > 80, "the land outline: %zu rings, %zu points", rings, points);
    size_t fine = 0;
    for (size_t i = 0; i < layerShapeCount(MapLayer::Land50); ++i) fine += layerShape(MapLayer::Land50, i).size();
    CHECK(fine > 50000 && layerShapeCount(MapLayer::Borders50) > 300 && layerShape(MapLayer::Borders50, 0).size() >= 2,
          "1:50m land (%zu points) and borders", fine);
    // The Great Lakes are there: Lake Superior's shape holds a point near 48 N, 88 W.
    bool superior = false;
    for (size_t i = 0; i < layerShapeCount(MapLayer::Lakes110); ++i) {
        double w = 999, e = -999, so = 999, n = -999;
        for (const auto &p : layerShape(MapLayer::Lakes110, i))
            w = std::min(w, p.first), e = std::max(e, p.first), so = std::min(so, p.second), n = std::max(n, p.second);
        superior |= w < -88 && e > -88 && so < 48 && n > 48;
    }
    size_t majorRivers = 0;
    for (size_t i = 0; i < layerShapeCount(MapLayer::Rivers50); ++i) majorRivers += layerShapeRank(MapLayer::Rivers50, i) <= 2;
    CHECK(superior && layerShapeCount(MapLayer::Lakes50) > 400 && majorRivers > 20 && layerShapeCount(MapLayer::States50) > 500,
          "lakes, rivers (%zu major) and state lines", majorRivers);
    double w, s, e, n;
    CHECK(squareBounds("fn31pr", &w, &s, &e, &n) && w == -74 && s == 41 && e == -72 && n == 42 && !squareBounds("ZZ99", &w, &s, &e, &n),
          "FN31 spans 74-72 W, 41-42 N");
    CHECK(squareAt(-72.5, 41.5) == "FN31" && squareAt(-89.5, 42.5) == "EN52" && squareAt(-87.9, 42.9) == "EN62" && squareAt(200, 0).empty(),
          "the square at a point");
    std::string log = std::string(kHeader) +
                      "<CALL:4>K1AB <QSO_DATE:8>20261009 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <GRIDSQUARE:6>FN31pr <MY_GRIDSQUARE:6>EN52wa "
                      "<LOTW_QSL_RCVD:1>Y <NAME:3>Ann <EOR>\n"
                      "<CALL:4>W2CD <QSO_DATE:8>20261009 <TIME_ON:4>1210 <BAND:3>20m <MODE:3>SSB <GRIDSQUARE:4>FN31 <POTA_REF:7>US-1234 "
                      "<MY_GRIDSQUARE:4>EN52 <NAME:4>Jose <EOR>\n"
                      "<CALL:4>W3EF <QSO_DATE:8>20261009 <TIME_ON:4>1220 <BAND:2>6m <MODE:3>FT8 <VUCC_GRIDS:9>FN20,FN21 <EOR>\n"
                      "<CALL:4>W4GH <QSO_DATE:8>20261009 <TIME_ON:4>1230 <BAND:3>20m <MODE:2>CW <EOR>\n";
    LintResult r = lintModel(log);
    MapData all = mapData(log, r.model, "", ""), twenty = mapData(log, r.model, "20m", "CW");
    CHECK(all.squares.size() == 3 && all.squares[2].grid == "FN31" && all.squares[2].qsos == 2 && all.squares[2].confirmed &&
              all.parks.size() == 1 && all.parks[0].reference == "US-1234" && all.mine.size() == 2 && all.withoutGrid == 1 &&
              all.calls.size() == 4,
          "map data: %zu squares, %zu parks", all.squares.size(), all.parks.size());
    CHECK(twenty.records == 2 && twenty.squares.size() == 1 && twenty.squares[0].qsos == 1, "band and mode filters");
    CHECK(all.qsos.size() == 4 && all.qsos[0].name == "Ann" && all.qsos[1].name == "Jose" && all.qsos[2].name.empty(),
          "each QSO's operator, from NAME");
    {
        std::string dated = std::string(kHeader) +
                            "<CALL:4>K1AB <QSO_DATE:8>20241231 <TIME_ON:4>1200 <BAND:3>20m <MODE:3>SSB <GRIDSQUARE:4>FN31 <QSL_RCVD:1>Y <EOR>\n"
                            "<CALL:4>K2CD <QSO_DATE:8>20250601 <TIME_ON:4>1200 <BAND:3>40m <MODE:2>CW <GRIDSQUARE:4>FN20 <MY_GRIDSQUARE:4>EN52 <EOR>\n"
                            "<CALL:4>K3EF <TIME_ON:4>1200 <BAND:3>20m <MODE:3>FT8 <GRIDSQUARE:4>FM19 <EOR>\n";
        LintResult dr = lintModel(dated);
        MapFilter f;
        f.from = "20250101", f.to = "20251231";
        MapData y2025 = mapData(dated, dr.model, f);
        f = MapFilter();
        f.from = "20250101";
        MapData since = mapData(dated, dr.model, f);
        f = MapFilter();
        f.confirmed = 1;
        MapData confirmedOnly = mapData(dated, dr.model, f);
        f.confirmed = 2;
        MapData unconfirmed = mapData(dated, dr.model, f);
        CHECK(y2025.records == 1 && y2025.qsos[0].call == "K2CD" && y2025.qsos[0].myGrid == "EN52" && y2025.qsos[0].modeGroup == 0 &&
                  y2025.qsos[0].date8 == "20250601" && since.records == 1,
              "date range: %zu in 2025, %zu since (a record without QSO_DATE is in no range)", y2025.records, since.records);
        CHECK(confirmedOnly.records == 1 && confirmedOnly.qsos[0].call == "K1AB" && confirmedOnly.qsos[0].modeGroup == 1 &&
                  unconfirmed.records == 2,
              "confirmed and not confirmed");
        // The World Map's Mode: a group, from MODE as the Logbook's filter bar counts it (SSB phone, CW, FT8 data); -1 every mode
        auto calls = [&](int group) {
            f = MapFilter();
            f.modeGroup = group;
            std::string out;
            for (const MapQso &q : mapData(dated, dr.model, f).qsos) out += (out.empty() ? "" : " ") + q.call;
            return out;
        };
        CHECK(calls(0) == "K2CD" && calls(1) == "K1AB" && calls(2) == "K3EF" && calls(-1) == "K1AB K2CD K3EF",
              "by mode group: CW %s, phone %s, data %s, every mode %s", calls(0).c_str(), calls(1).c_str(), calls(2).c_str(),
              calls(-1).c_str());
    }
    {
        std::string islands = std::string(kHeader) +
                              "<CALL:5>G4ABC <QSO_DATE:8>20261009 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <GRIDSQUARE:4>IO91 <IOTA:6>EU-005 <EOR>\n"
                              "<CALL:4>K1PK <QSO_DATE:8>20261009 <TIME_ON:4>1210 <BAND:3>20m <MODE:2>CW <GRIDSQUARE:4>FN31 <SIG:4>POTA "
                              "<SIG_INFO:7>US-0070 <EOR>\n";
        MapData md = mapData(islands, lintModel(islands).model, "", "");
        CHECK(md.parks.size() == 2 && md.parks[0].program == "IOTA" && !md.parks[0].park() && md.parks[1].program == "POTA" &&
                  md.parks[1].park(),
              "an IOTA island is another program's reference, not a park");
    }
    CHECK(all.qsos.size() == 4 && all.qsos[1].record == 2 && all.qsos[1].date == "2026-10-09" && all.parks[0].qso == 1 &&
              all.squares[2].qsoIndex == std::vector<size_t>({0, 1}) && all.qsos[0].confirmed && all.qsos[2].mode == "FT8",
          "map QSOs, and the squares' and parks' links to them");
    // Exact locations: LAT and LON first, then a 6 or 8 character grid; a 4-character square is not one.
    {
        std::string placed = std::string(kHeader) +
                             "<CALL:4>K1AB <QSO_DATE:8>20261009 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <GRIDSQUARE:4>FN31 "
                             "<LAT:11>N041 42.840 <LON:11>W072 43.620 <EOR>\n"
                             "<CALL:4>K2CD <QSO_DATE:8>20261009 <TIME_ON:4>1210 <BAND:3>20m <MODE:2>CW <GRIDSQUARE:6>FN20xr <EOR>\n"
                             "<CALL:4>K3EF <QSO_DATE:8>20261009 <TIME_ON:4>1220 <BAND:3>20m <MODE:2>CW <GRIDSQUARE:4>FM19 <EOR>\n"
                             "<CALL:4>K4GH <QSO_DATE:8>20261009 <TIME_ON:4>1230 <BAND:3>20m <MODE:2>CW <LAT:11>E041 42.840 <LON:11>W072 43.620 "
                             "<GRIDSQUARE:8>FN31pr45 <EOR>\n";
        MapData md = mapData(placed, lintModel(placed).model, "", "");
        double glat = 0, glon = 0;
        gridToLatLon("FN20xr", &glat, &glon);
        CHECK(md.qsos.size() == 4 && md.qsos[0].located && md.qsos[0].locatedBy == "LAT/LON" && std::fabs(md.qsos[0].lat - 41.714) < 1e-9 &&
                  std::fabs(md.qsos[0].lon + 72.727) < 1e-9 && md.qsos[1].located && md.qsos[1].locatedBy == "FN20xr" && md.qsos[1].lat == glat &&
                  md.qsos[1].lon == glon && !md.qsos[2].located && md.qsos[3].located && md.qsos[3].locatedBy == "FN31pr45",
              "exact locations: LAT/LON, a 6 or 8 character grid, not a 4-character one (a bad LAT falls back to the grid)");
        double d = 0;
        CHECK(locationToDegrees("S033 52.000", true, &d) && std::fabs(d + 33 + 52.0 / 60) < 1e-9 && locationToDegrees("E180 00.000", false, &d) &&
                  d == 180 && !locationToDegrees("E180 00.001", false, &d) && !locationToDegrees("N091 00.000", true, &d) &&
                  !locationToDegrees("W072 60.000", false, &d) && !locationToDegrees("N41 42.840", true, &d) &&
                  !locationToDegrees("W072 43.620", true, &d),
              "ADIF Locations: hemispheres, limits and form");
    }
    // Placeholders and disagreements, as a QRZ.com Logbook export has them: LAT/LON at 0, 0
    // or at JJ00aa's centre place nothing; a placeholder grid draws no square but its real
    // LAT/LON counts; LAT/LON far from the grid gives way to a 6-character grid, or to nothing
    // beside a 4-character one; just over a square's edge still counts.
    {
        std::string qrz = std::string(kHeader) +
                          "<CALL:4>K1AA <QSO_DATE:8>20261009 <TIME_ON:4>1200 <BAND:3>40m <MODE:3>FT8 <GRIDSQUARE:4>EL82 "
                          "<LAT:11>S000 00.000 <LON:11>W000 00.000 <EOR>\n"
                          "<CALL:4>K1BB <QSO_DATE:8>20261009 <TIME_ON:4>1201 <BAND:3>40m <MODE:3>FT8 <GRIDSQUARE:6>EM74ms "
                          "<LAT:11>N000 01.250 <LON:11>E000 02.500 <EOR>\n"
                          "<CALL:4>K1CC <QSO_DATE:8>20261009 <TIME_ON:4>1202 <BAND:3>40m <MODE:3>FT8 <GRIDSQUARE:6>AA00AA "
                          "<LAT:11>N050 53.700 <LON:11>W001 22.600 <EOR>\n"
                          "<CALL:4>K1DD <QSO_DATE:8>20261009 <TIME_ON:4>1203 <BAND:3>40m <MODE:3>FT8 <GRIDSQUARE:4>EM99 "
                          "<LAT:11>N039 00.000 <LON:11>E080 00.000 <EOR>\n"
                          "<CALL:4>K1EE <QSO_DATE:8>20261009 <TIME_ON:4>1204 <BAND:3>40m <MODE:3>FT8 <GRIDSQUARE:4>FN31 "
                          "<LAT:11>N042 20.000 <LON:11>W071 40.000 <EOR>\n"
                          "<CALL:4>K1FF <QSO_DATE:8>20261009 <TIME_ON:4>1205 <BAND:3>40m <MODE:3>FT8 <GRIDSQUARE:4>JJ00 <EOR>\n"
                          "<CALL:4>K1GG <QSO_DATE:8>20261009 <TIME_ON:4>1206 <BAND:3>40m <MODE:3>FT8 "
                          "<LAT:11>S089 58.750 <LON:11>W179 57.500 <EOR>\n";
        MapData md = mapData(qrz, lintModel(qrz).model, "", "");
        double glat = 0, glon = 0;
        gridToLatLon("EM74ms", &glat, &glon);
        bool noPlaceholderSquare = true;
        for (const MapSquare &sq : md.squares) noPlaceholderSquare &= sq.grid != "AA00" && sq.grid != "JJ00";
        CHECK(md.qsos.size() == 7 && !md.qsos[0].located && md.qsos[1].located && md.qsos[1].locatedBy == "EM74ms" && md.qsos[1].lat == glat &&
                  md.qsos[2].located && md.qsos[2].locatedBy == "LAT/LON" && std::fabs(md.qsos[2].lat - 50.895) < 1e-9 && !md.qsos[3].located &&
                  md.qsos[4].located && md.qsos[4].locatedBy == "LAT/LON" && !md.qsos[5].located && !md.qsos[6].located,
              "placeholders and disagreeing LAT/LON: %d %d %d %d %d %d %d", md.qsos[0].located, md.qsos[1].located, md.qsos[2].located,
              md.qsos[3].located, md.qsos[4].located, md.qsos[5].located, md.qsos[6].located);
        CHECK(md.unusedLatLon == 4 && noPlaceholderSquare && md.squares.size() == 4 && md.withoutGrid == 3,
              "no square for AA00 or JJ00; %zu LAT/LON not used, %zu squares, %zu without a grid", md.unusedLatLon, md.squares.size(),
              md.withoutGrid);
    // Overlays: every zone and state, inside the map; a city falls in exactly one zone, the one
    // AD1C's country file (data/cty.csv, an independent source) gives its country.
    {
        auto zoneAt = [](Overlay o, double lon, double lat) {
            std::string out;
            for (size_t i = 0; i < overlayCount(o); ++i) {
                OverlayArea a = overlayArea(o, i);
                for (const auto &r : a.rings) {
                    bool in = false;
                    for (size_t k = 0, j = r.size() - 1; k < r.size(); j = k++)
                        if ((r[k].second > lat) != (r[j].second > lat) &&
                            lon < (r[j].first - r[k].first) * (lat - r[k].second) / (r[j].second - r[k].second) + r[k].first)
                            in = !in;
                    if (in) out += (out.empty() ? "" : "+") + a.name;
                }
            }
            return out;
        };
        bool inWorld = true;
        for (Overlay o : {Overlay::UsStates, Overlay::CqZones, Overlay::ItuZones})
            for (size_t i = 0; i < overlayCount(o); ++i)
                for (const auto &r : overlayArea(o, i).rings)
                    for (const auto &q : r) inWorld &= q.first >= -180 && q.first <= 180 && q.second >= -90 && q.second <= 90;
        CHECK(overlayCount(Overlay::UsStates) == 51 && overlayCount(Overlay::CqZones) == 40 && overlayCount(Overlay::ItuZones) == 90 &&
                  overlayArea(Overlay::CqZones, 0).name == "1" && overlayArea(Overlay::ItuZones, 89).name == "90" && inWorld,
              "overlays: 51 states, 40 CQ and 90 ITU zones, all within -180..180");
        struct { const char *city; double lat, lon; const char *cq, *itu; } cities[] = {
            {"London", 51.5, -0.13, "14", "27"},  {"Tokyo", 35.7, 139.7, "25", "45"},      {"Sydney", -33.87, 151.2, "30", "59"},
            {"Buenos Aires", -34.6, -58.4, "13", "14"}, {"Moscow", 55.75, 37.6, "16", "29"}, {"Sao Paulo", -23.5, -46.6, "11", "15"},
            {"Auckland", -36.85, 174.76, "32", "60"}, {"Johannesburg", -26.2, 28.0, "38", "57"}};
        for (const auto &c : cities)
            CHECK(zoneAt(Overlay::CqZones, c.lon, c.lat) == c.cq && zoneAt(Overlay::ItuZones, c.lon, c.lat) == c.itu, "%s: CQ %s, ITU %s", c.city,
                  zoneAt(Overlay::CqZones, c.lon, c.lat).c_str(), zoneAt(Overlay::ItuZones, c.lon, c.lat).c_str());
        // Chicago a little inland: at 1:50m the lake shore is coarse, and the lakefront itself can fall in the lake.
        CHECK(zoneAt(Overlay::UsStates, -87.7, 41.85) == "IL" && zoneAt(Overlay::UsStates, -149.9, 61.2) == "AK" &&
                  zoneAt(Overlay::UsStates, -0.13, 51.5).empty(),
              "US states: Chicago is in IL, Anchorage in AK, London in none");
        // A state is its land (Natural Earth's "_lakes" file): Lake Michigan off Chicago, and Lake Erie off Cleveland, are no state's.
        CHECK(zoneAt(Overlay::UsStates, -87.3, 42.0).empty() && zoneAt(Overlay::UsStates, -81.7, 41.8).empty() &&
                  zoneAt(Overlay::UsStates, -87.65, 41.85) == "IL" && zoneAt(Overlay::UsStates, -81.69, 41.48) == "OH",
              "states end at the Great Lakes' shores: in the lake '%s' and '%s'", zoneAt(Overlay::UsStates, -87.3, 42.0).c_str(),
              zoneAt(Overlay::UsStates, -81.7, 41.8).c_str());
        CHECK(overlayCount(Overlay::Countries) > 230 && zoneAt(Overlay::Countries, -0.13, 51.5) == "United Kingdom" &&
                  zoneAt(Overlay::Countries, -87.6, 41.9) == "United States of America" &&
                  zoneAt(Overlay::Countries, 174.76, -36.85) == "New Zealand" && zoneAt(Overlay::Countries, -30, 30).empty(),
              "countries: %zu; London %s, Chicago, Auckland; none in the mid-Atlantic", overlayCount(Overlay::Countries),
              zoneAt(Overlay::Countries, -0.13, 51.5).c_str());
    }
    // Each DXCC entity's land, from the country file's names and places (as AD1C's file gives
    // them; its longitudes are west-positive).
    {
        std::vector<EntityPlace> places = {
            {291, 37.60, -91.87, "United States"}, {6, 61.40, -148.87, "Alaska"},     {110, 21.12, -157.48, "Hawaii"},
            {289, 40.75, -73.97, "United Nations HQ"}, {248, 42.82, 12.58, "Italy"}, {248, 37.50, 14.00, "Sicily"},
            {225, 40.15, 9.27, "Sardinia"},        {246, 41.90, 12.43, "Sov Mil Order of Malta"}, {214, 42.00, 9.00, "Corsica"},
            {70, 21.50, -80.00, "Cuba"},           {105, 20.00, -75.00, "Guantanamo Bay"}, {223, 52.77, -1.47, "England"},
            {279, 56.82, -4.18, "Scotland"},       {294, 52.28, -3.73, "Wales"},      {265, 54.73, -6.68, "Northern Ireland"},
            {54, 53.65, 41.37, "European Russia"}, {15, 55.88, 84.08, "Asiatic Russia"}, {281, 40.32, -3.43, "Spain"},
            {29, 28.32, -15.85, "Canary Islands"}, {339, 36.40, 138.38, "Japan"},     {462, -29.07, 22.63, "South Africa"},
            {432, -29.22, 27.88, "Lesotho"}};
        std::map<int, std::vector<RingRef>> land = dxccRings(places);
        // Whether an entity's land holds a place (inside an odd number of its rings).
        auto holds = [&](int dxcc, double lat, double lon) {
            bool in = false;
            for (const RingRef &ref : land[dxcc]) {
                std::vector<std::pair<double, double>> r = overlayArea(Overlay::Subunits, ref.area).rings[ref.ring];
                for (size_t k = 0, j = r.size() - 1; k < r.size(); j = k++)
                    if ((r[k].second > lat) != (r[j].second > lat) &&
                        lon < (r[j].first - r[k].first) * (lat - r[k].second) / (r[j].second - r[k].second) + r[k].first)
                        in = !in;
            }
            return in;
        };
        // Chicago, Long Island, Fairbanks, Kodiak, Maui and Kauai (inland points).
        CHECK(holds(291, 41.9, -87.9) && holds(291, 40.85, -73.0) && !holds(291, 64.84, -147.72) && !holds(291, 20.75, -156.25) &&
                  holds(6, 64.84, -147.72) && holds(6, 57.4, -153.4) && holds(110, 20.75, -156.25) && holds(110, 22.05, -159.5) && !land.count(289),
              "United States without Alaska and Hawaii; Alaska has the Aleutians, Hawaii has Maui and Kauai; UN HQ has no land (%zu rings for the US)",
              land[291].size());
        CHECK(holds(248, 45.5, 9.2) && holds(248, 37.6, 14.2) && !holds(248, 40.1, 9.1) && holds(225, 40.1, 9.1) && holds(214, 42.2, 9.1) &&
                  !land.count(246) && holds(70, 22.0, -79.5) && !land.count(105),
              "Italy has Sicily, not Sardinia or Corsica; the Order of Malta and Guantanamo Bay are spots; Cuba is Cuba's");
        // Birmingham, Edinburgh, Cardiff, Belfast, Shetland, Moscow, Novosibirsk.
        CHECK(holds(223, 52.5, -1.9) && !holds(279, 52.5, -1.9) && holds(279, 55.95, -3.2) && !holds(223, 55.95, -3.2) && holds(294, 51.5, -3.2) &&
                  !holds(223, 51.5, -3.2) && holds(265, 54.6, -6.0) && !holds(223, 54.6, -6.0) && holds(279, 60.3, -1.3) && holds(54, 55.75, 37.6) &&
                  !holds(15, 55.75, 37.6) && holds(15, 55.0, 83.0) && !holds(54, 55.0, 83.0),
              "England, Scotland, Wales and Northern Ireland each their own; European and Asiatic Russia each theirs");
        CHECK(holds(281, 40.4, -3.7) && !holds(281, 28.1, -15.4) && holds(29, 28.0, -15.6) && holds(339, 43.2, 142.8) && holds(462, -26.2, 28.0) &&
                  !holds(462, -29.5, 28.2) && holds(432, -29.5, 28.2),
              "Spain without the Canaries; Japan has Hokkaido; Lesotho is a hole in South Africa");
        // The entity at a place, as Only DX finds yours: EN52's middle, Fairbanks, Maui, Edinburgh,
        // Lesotho's middle (inside South Africa), Johannesburg; none in the mid-Atlantic.
        double glat = 0, glon = 0;
        CHECK(gridToLatLon("EN52", &glat, &glon) && dxccAt(land, glat, glon) == 291 && dxccAt(land, 64.84, -147.72) == 6 &&
                  dxccAt(land, 20.75, -156.25) == 110 && dxccAt(land, 55.95, -3.2) == 279 && dxccAt(land, -29.5, 28.2) == 432 &&
                  dxccAt(land, -26.2, 28.0) == 462 && dxccAt(land, 30, -30) == 0,
              "the entity at a place: EN52 the United States, Fairbanks Alaska, Maui Hawaii, Edinburgh Scotland, Lesotho, Johannesburg South "
              "Africa, none at sea (Lesotho's middle: %d)",
              dxccAt(land, -29.5, 28.2));
    }
        CHECK(isPlaceholderGrid("jj00aa") && isPlaceholderGrid("AA00") && !isPlaceholderGrid("JJ00ab") && !isPlaceholderGrid("AA01") &&
                  isPlaceholderPlace(0, 0) && !isPlaceholderPlace(0, 0.001),
              "placeholder grids and places");
    }
    {  // IOTA: references as logs write them, and group boxes as IOTA's list writes them
        CHECK(iotaRef("EU-005") == "EU-005" && iotaRef(" eu-5 ") == "EU-005" && iotaRef("OC001") == "OC-001" && iotaRef("na-18") == "NA-018" &&
                  iotaRef("XX-001").empty() && iotaRef("EU-").empty() && iotaRef("EU-0005").empty() && iotaRef("EU-00A").empty() &&
                  iotaRef("").empty(),
              "IOTA references as the list writes them");
        IotaGroup g;
        CHECK(iotaGroup("AF-001", "Test Islands", "4", "-10.00", "-10.75", "56.5", "56.75", &g) && g.ref == "AF-001" && g.dxcc == 4 &&
                  g.south == -10.75 && g.north == -10.0 && g.west == 56.5 && g.east == 56.75 && iotaBoxes(g).size() == 1,
              "an IOTA box with its latitudes the other way round is sorted");
        CHECK(iotaGroup("AS-027", "Test", "15", "70.5", "71.5", "178.25", "-175.25", &g) && g.west == 178.25 && g.east == 184.75 &&
                  iotaBoxes(g).size() == 2 && iotaBoxes(g)[0][2] == 180 && iotaBoxes(g)[1][0] == -180 &&
                  std::fabs(iotaBoxes(g)[1][2] + 175.25) < 1e-9,
              "an IOTA box across the 180th meridian (%g to %g)", g.west, g.east);
        CHECK(iotaGroup("OC-016", "Test", "176", "-17", "-16", "-179.65", "177.17", &g) && g.west == 177.17 && std::fabs(g.east - 180.35) < 1e-9,
              "the same, written the other way round");
        CHECK(iotaGroup("AN-016", "Test", "", "-90", "-60", "-180", "180", &g) && g.west == -180 && g.east == 180 && g.dxcc == 0 &&
                  iotaGroup("AN-020", "Test", "", "-70", "-60", "-179.92", "179.92", &g) && g.west == -180 && g.east == 180,
              "an IOTA box all the way round");
        CHECK(!iotaGroup("eu-5", "x", "1", "1", "2", "3", "4", nullptr) && !iotaGroup("EU-005", "x", "1", "91", "2", "3", "4", nullptr) &&
                  !iotaGroup("EU-005", "x", "1", "1", "2", "3", "181", nullptr) && !iotaGroup("EU-005", "x", "1", "1", "", "3", "4", nullptr) &&
                  !iotaGroup("EU-005", "x", "1", "1", "2", "3e1", "4", nullptr),
              "bad IOTA groups are skipped");
        std::string log = "<CALL:4>G3AB<QSO_DATE:8>20260101<TIME_ON:4>1200<BAND:3>20m<MODE:3>SSB<IOTA:5>eu-5<EOR>\n"
                          "<CALL:4>G3AC<QSO_DATE:8>20260101<TIME_ON:4>1300<BAND:3>20m<MODE:3>SSB<IOTA:3>bad<EOR>\n";
        LintResult lr = lintModel(log);
        MapData d = mapData(log, lr.model, "", "");
        CHECK(d.qsos.size() == 2 && d.qsos[0].iota == "EU-005" && d.qsos[1].iota.empty(), "the map reads a QSO's IOTA reference");
    }
    {  // POTA's park list (all_parks_ext.csv's layout, made-up parks), and the parks a QSO names
        std::string csv = "\"reference\",\"name\",\"active\",\"entityId\",\"locationDesc\",\"latitude\",\"longitude\",\"grid\"\r\n"
                          "\"US-0002\",\"Second Park, \"\"North\"\"\",\"1\",\"291\",\"US-WI\",\"43.1\",\"-89.4\",\"EN53\"\r\n"
                          "\"US-0001\",\"First Park\",\"0\",\"291\",\"US-DC,US-MD\",\"38.9\",\"-77.0\",\"FM18\"\r\n"
                          "\"FR-0001\",\"Parc Ã\x89tude\",\"1\",\"227\",\"FR-ARA\",\"0\",\"0\",\"\"\r\n"
                          "\"K-TEST\",\"Not a park\",\"1\",\"291\",\"US-WI\",\"1\",\"1\",\"\"\r\n"
                          "\"US-0003\",\"No place\",\"1\",\"291\",\"US-WI\",\"\",\"\",\"\"\r\n"
                          "\"US-0004\",\"Short row\"\r\n";
        PotaParks pp;
        CHECK(pp.load(csv) == 4 && pp.active() == 3 && pp.parks()[0].ref == "FR-0001" && pp.parks()[3].ref == "US-0003",
              "the park list loads its parks, sorted, skipping what isn't a park (%zu)", pp.size());
        const PotaPark *second = pp.find("us-0002@US-WI");
        CHECK(second && second->name == "Second Park, \"North\"" && second->entity == 291 && second->location == "US-WI" && second->placed &&
                  std::fabs(second->lat - 43.1) < 1e-9 && std::fabs(second->lon + 89.4) < 1e-9,
              "a park found by its reference with a location");
        CHECK(pp.find("K-0001") && pp.find("K-0001")->ref == "US-0001" && !pp.find("US-0001")->active &&
                  pp.find("US-0001")->location == "US-DC,US-MD",
              "an old K- reference finds the US- park");
        CHECK(!pp.find("G-0001") && !pp.find("VE-0002"), "a renamed program's park not in the list isn't found");
        CHECK(!pp.find("FR-0001")->placed && !pp.find("US-0003")->placed && !pp.find("US-9999") && !pp.find("junk") && !pp.find(""),
              "parks without a place, and references not listed");
        {  // what a few typed letters could mean
            auto refs = [&](std::string_view q, size_t limit = 10, const double *lat = nullptr, const double *lon = nullptr) {
                std::string out;
                for (size_t i : pp.search(q, limit, lat, lon)) out += (out.empty() ? "" : " ") + pp.parks()[i].ref;
                return out;
            };
            CHECK(refs("us-000") == "US-0002 US-0003 US-0001" && refs("US-0002") == "US-0002" && refs("us-0003", 1) == "US-0003",
                  "by reference: the active parks first (%s)", refs("us-000").c_str());
            PotaParks accented;
            accented.load("\"reference\",\"name\",\"active\",\"entityId\",\"locationDesc\",\"latitude\",\"longitude\",\"grid\"\r\n"
                          "\"FR-0002\",\"\xC3\x89tang de Berre\",\"1\",\"227\",\"FR-PAC\",\"43.5\",\"5.1\",\"JN23\"\r\n");
            std::vector<size_t> etang = accented.search("etang", 5), berre = accented.search("BERRE \xC3\xA9tang", 5);
            CHECK(refs("second") == "US-0002" && refs("north park") == "US-0002" && refs("parc") == "FR-0001" && etang.size() == 1 &&
                      berre.size() == 1,
                  "by the words of a name, in any order, case and accents ignored (%s)", refs("north park").c_str());
            CHECK(refs("us-wi") == "US-0002 US-0003" && refs("US-MD") == "US-0001", "by location (%s)", refs("us-wi").c_str());
            double wiLat = 43.0, wiLon = -89.0;
            CHECK(refs("park", 10, &wiLat, &wiLon) == "US-0002 US-0001" && refs("").empty() && refs("zzz").empty() && refs("us", 0).empty(),
                  "nearest first among equals, inactive last; nothing for nothing (%s)", refs("park", 10, &wiLat, &wiLon).c_str());
        }
        CHECK(potaListRef(" us-1234@us-wi ") == "US-1234" && potaListRef("VE-12345") == "VE-12345" && potaListRef("US-123").empty() &&
                  potaListRef("US-1234@").empty(),
              "park references as the list writes them");
        {  // the parks nearest a place: nearest first, ties by reference, parks without a place left out, at most the limit
            std::vector<PotaPark> near(5);
            const double at[][2] = {{43.10, -89.40}, {43.00, -89.40}, {0, 0}, {43.20, -89.40}, {43.00, -89.40}};
            const char *refs[] = {"US-0010", "US-0012", "US-0013", "US-0014", "US-0011"};
            for (size_t i = 0; i < near.size(); ++i) near[i].ref = refs[i], near[i].lat = at[i][0], near[i].lon = at[i][1], near[i].placed = i != 2;
            std::vector<ParkDistance> d = nearestParks(near, {0, 1, 2, 3, 4, 99}, 43.0, -89.4, 3);
            CHECK(d.size() == 3 && d[0].park == 4 && d[1].park == 1 && d[2].park == 0 && d[0].km < 1e-6 && std::fabs(d[2].km - 11.12) < 0.05 &&
                      std::fabs(d[2].bearing) < 0.01,
                  "the 3 parks nearest Madison: the two there (by reference), then 11 km north (%zu)", d.size());
            CHECK(nearestParks(near, {3, 0}, 43.0, -89.4, 50).size() == 2 && nearestParks(near, {}, 0, 0, 50).empty() &&
                      nearestParks(near, {0, 1}, 43.0, -89.4, 0).empty(),
                  "fewer parks than the limit; none; a limit of 0");
            CHECK(distanceText(7.5644, true) == "4.7 mi" && distanceText(19.3, true) == "12 mi" && distanceText(0.8, false) == "0.8 km" &&
                      distanceText(9.94, false) == "9.9 km" && distanceText(9.96, false) == "10 km" && distanceText(1234.4, false) == "1234 km",
                  "distances in miles or kilometres, a decimal under 10 (%s)", distanceText(7.5644, true).c_str());
        }
        PotaParks none;
        CHECK(none.load("reference,name\r\nUS-0001,x\r\n") == 0 && none.load("") == 0 && none.load("<html>") == 0, "not the park list");
        std::string log = "<CALL:4>W9AB<QSO_DATE:8>20260101<TIME_ON:4>1200<BAND:3>20m<MODE:3>SSB<POTA_REF:23>us-0002@US-WI,K-0001<EOR>\n"
                          "<CALL:4>W9AC<QSO_DATE:8>20260101<TIME_ON:4>1300<BAND:3>20m<MODE:3>SSB<SIG:4>POTA<SIG_INFO:7>US-0003"
                          "<MY_SIG:4>POTA<MY_SIG_INFO:7>US-0002<EOR>\n";
        LintResult lr = lintModel(log);
        MapData d = mapData(log, lr.model, "", "");
        CHECK(d.qsos.size() == 2 && d.qsos[0].potaHunted == std::vector<std::string>({"US-0002", "K-0001"}) && d.qsos[0].potaActivated.empty() &&
                  d.qsos[1].potaHunted == std::vector<std::string>({"US-0003"}) && d.qsos[1].potaActivated == std::vector<std::string>({"US-0002"}),
              "the map reads the parks each QSO hunted and activated");
    }
}

static void testWorked() {
    // Even-odd: a square with a square hole.
    std::vector<std::vector<std::pair<double, double>>> rings = {{{0, 0}, {10, 0}, {10, 10}, {0, 10}}, {{4, 4}, {6, 4}, {6, 6}, {4, 6}}};
    CHECK(pointInRings(rings, 2, 2) && !pointInRings(rings, 5, 5) && !pointInRings(rings, 12, 5) && !pointInRings({}, 1, 1),
          "inside a ring, not in its hole");
    CHECK(countyKey("MO,St. Louis") == countyKey("MO,Saint Louis") && countyKey("IL,LaSalle") == countyKey("IL,La Salle") &&
              countyKey("il,de witt") == countyKey("IL,DeWitt") && countyKey(" WI,Dane County ") == "WI,DANE" &&
              countyKey("NM,Do\xc3\xb1""a Ana") == "NM,DONAANA" && countyKey("LA,Orleans Parish") == countyKey("LA,Orleans") &&
              countyKey("Dane").empty() && countyKey("W,Dane").empty() && countyKey("WI,").empty(),
          "county names reduce to one key");
    const AreaIndex &counties = areaIndex(Overlay::UsCounties), &states = areaIndex(Overlay::UsStates);
    CHECK(counties.byCounty("mo,st. louis") != AreaIndex::npos && counties.area(counties.byCounty("mo,st. louis")).name == "MO,Saint Louis" &&
              counties.byCounty("WI,Nowhere") == AreaIndex::npos,
          "a county found by how a log writes it");
    CHECK(states.at(-89.40, 43.07) != AreaIndex::npos && states.area(states.at(-89.40, 43.07)).name == "WI" &&
              states.at(-30, 40) == AreaIndex::npos &&
              counties.area(counties.at(-89.40, 43.07, "WI,")).name == "WI,Dane" && counties.at(-89.40, 43.07, "IL,") == AreaIndex::npos,
          "the state and county at a place (Madison: Wisconsin, Dane)");

    {  // POTA parks by place: a park's county, the park filter, the location a place is in
        std::string csv = "\"reference\",\"name\",\"active\",\"entityId\",\"locationDesc\",\"latitude\",\"longitude\",\"grid\"\r\n"
                          "\"US-0001\",\"Madison Park\",\"1\",\"291\",\"US-WI\",\"43.07\",\"-89.40\",\"\"\r\n"
                          "\"US-0002\",\"Milwaukee Park\",\"1\",\"291\",\"US-WI\",\"43.04\",\"-87.91\",\"\"\r\n"
                          "\"US-0003\",\"Chicago Park\",\"1\",\"291\",\"US-IL\",\"41.88\",\"-87.63\",\"\"\r\n"
                          "\"US-0004\",\"Border Trail\",\"1\",\"291\",\"US-IL,US-WI\",\"42.49\",\"-89.04\",\"\"\r\n"
                          "\"VK-0001\",\"Sydney Park\",\"1\",\"150\",\"VK-NSW\",\"-33.87\",\"151.21\",\"\"\r\n";
        PotaParks pp;
        CHECK(pp.load(csv) == 5, "a park list for places");
        const PotaPark &madison = *pp.find("US-0001"), &milwaukee = *pp.find("US-0002"), &chicago = *pp.find("US-0003"),
                       &border = *pp.find("US-0004"),
                       &sydney = *pp.find("VK-0001");
        CHECK(parkCounty(madison) == "WI,Dane" && parkCounty(milwaukee) == "WI,Milwaukee" && parkCounty(chicago) == "IL,Cook" &&
                  parkCounty(sydney).empty(),
              "a park's US county (%s, %s)", parkCounty(madison).c_str(), parkCounty(chicago).c_str());
        ParkPlaces wi;
        wi.locations = {"US-WI"};
        CHECK(parkInPlaces(madison, wi, "WI,Dane") && !parkInPlaces(chicago, wi, "IL,Cook") && parkInPlaces(border, wi, parkCounty(border)) &&
                  !parkInPlaces(sydney, wi, "") && parkInPlaces(sydney, ParkPlaces(), ""),
              "parks in a location (one across two counts in either); no places: every park");
        ParkPlaces dane = wi;
        dane.counties = {countyKey("WI,Dane")};
        CHECK(parkInPlaces(madison, dane, "WI,Dane") && !parkInPlaces(milwaukee, dane, "WI,Milwaukee"), "a county narrows its state's parks");
        ParkPlaces both;
        both.locations = {"US-WI", "US-IL"}, both.counties = {countyKey("WI,Dane")};
        CHECK(parkInPlaces(chicago, both, "IL,Cook") && !parkInPlaces(milwaukee, both, "WI,Milwaukee"),
              "a state without counties chosen keeps all its parks");
        ParkPlaces onlyCounty;
        onlyCounty.counties = {countyKey("IL,Cook")};
        CHECK(parkInPlaces(chicago, onlyCounty, "IL,Cook") && parkInPlaces(madison, onlyCounty, "WI,Dane") &&
                  !parkInPlaces(*pp.find("US-0003"), onlyCounty, "IL,DuPage") && parkInPlaces(border, onlyCounty, "WI,Rock"),
              "counties without locations: every location, those states narrowed (a park in two states passes by the other)");
        CHECK(parkLocationAt(pp, 43.07, -89.40) == "US-WI" && parkLocationAt(pp, 41.9, -87.7) == "US-IL" &&
                  parkLocationAt(pp, -33.8, 151.0) == "VK-NSW" && parkLocationAt(pp, -33.8, 160.0).empty() && parkLocationAt(pp, 0, -30).empty(),
              "the location a place is in: its US state, else the nearest park's within 300 km (%s)", parkLocationAt(pp, -33.8, 151.0).c_str());
        std::vector<PointDistance> near = nearestPoints({{43.2, -89.4}, {43.0, -89.4}, {43.0, -89.4}, {50, 0}}, 43.0, -89.4, 3);
        CHECK(near.size() == 3 && near[0].index == 1 && near[1].index == 2 && near[2].index == 0 && std::fabs(near[2].km - 22.24) < 0.05 &&
                  nearestPoints({}, 0, 0, 5).empty(),
              "points nearest first, ties in order, at most the limit");
    }
    QsoPlaceFacts f;  // Madison, by LAT/LON, logged with STATE IL and no zones
    f.dxcc = 291, f.state = "IL", f.exact = true, f.lat = 43.07, f.lon = -89.40;
    QsoAreas a = resolveAreas(f);
    CHECK(a.state == "IL" && a.stateFrom == AreaFrom::Field, "STATE beats the location (%s)", a.state.c_str());
    f.state.clear();
    a = resolveAreas(f);
    CHECK(a.state == "WI" && a.stateFrom == AreaFrom::Location && a.county == "WI,Dane" && a.countyFrom == AreaFrom::Location,
          "no STATE: the state and county where it was");
    f.cnty = "WI,Milwaukee";
    a = resolveAreas(f);
    CHECK(a.county == "WI,Milwaukee" && a.countyFrom == AreaFrom::Field && !a.countyUnmatched, "CNTY beats the location");
    f.cnty = "WI,Atlantis";
    a = resolveAreas(f);
    CHECK(a.county == "WI,Dane" && a.countyUnmatched, "a CNTY the map lacks is counted, and the location is used");
    QsoPlaceFacts dx;  // a German station logged with STATE NY (a callbook's US address?)
    dx.dxcc = 230, dx.state = "NY", dx.exact = true, dx.lat = 52.5, dx.lon = 13.4, dx.ctyCq = 14, dx.ctyItu = 28;
    a = resolveAreas(dx);
    CHECK(a.state.empty() && a.county.empty() && a.cq == 14 && a.cqFrom == AreaFrom::Location && a.itu == 28,
          "a non-US entity gets no state; its zones by location (CQ %d, ITU %d)", a.cq, a.itu);
    QsoPlaceFacts z;
    z.dxcc = 291, z.cqz = 3, z.exact = true, z.lat = 43.07, z.lon = -89.40, z.ctyCq = 5;
    a = resolveAreas(z);
    CHECK(a.cq == 3 && a.cqFrom == AreaFrom::Field, "CQZ beats the location");
    z.cqz = 0;
    a = resolveAreas(z);
    CHECK(a.cq == 4 && a.cqFrom == AreaFrom::Location, "the CQ zone where it was (Madison: zone 4, not the country file's 5): %d", a.cq);
    z.exact = false;
    a = resolveAreas(z);
    CHECK(a.cq == 5 && a.cqFrom == AreaFrom::CountryFile, "no place: the country file's zone");
    QsoPlaceFacts g;  // squares: EN53 lies wholly in Wisconsin, EN52 straddles Wisconsin and Illinois
    g.dxcc = 291, g.grid4 = "EN53";
    a = resolveAreas(g);
    CHECK(a.state == "WI" && a.stateFrom == AreaFrom::Location && a.county.empty() && a.cq == 4, "a square wholly in a state");
    g.grid4 = "EN52";
    a = resolveAreas(g);
    CHECK(a.state.empty(), "a square across a state line gives no state");
    CHECK(isUsEntity(291) && isUsEntity(6) && isUsEntity(110) && !isUsEntity(1), "US entities");

    std::string log = "<CALL:4>W9AB<QSO_DATE:8>20260101<TIME_ON:4>1200<BAND:3>20m<MODE:2>CW<GRIDSQUARE:6>EN53dc<STATE:2>wi<CNTY:7>WI,dane"
                      "<DXCC:3>291<CQZ:1>4<ARRL_SECT:3>wwi<EOR>\n"
                      "<CALL:4>K1AB<QSO_DATE:8>20260101<TIME_ON:4>1300<BAND:3>20m<MODE:2>CW<GRIDSQUARE:4>EM12<EOR>\n"
                      "<CALL:5>DL1AB<QSO_DATE:8>20260101<TIME_ON:4>1400<BAND:3>20m<MODE:2>CW<GRIDSQUARE:4>JO62<DXCC:3>230<CONT:2>EU<EOR>\n"
                      "<CALL:4>N2AB<QSO_DATE:8>20260101<TIME_ON:4>1500<BAND:3>20m<MODE:2>CW<STATE:2>NY<ARRL_SECT:3>ENY<DXCC:3>291"
                      "<POTA_REF:13>US-1234@US-NY<EOR>\n";
    LintResult lr = lintModel(log);
    MapData d = mapData(log, lr.model, "", "");
    CHECK(d.qsos.size() == 4 && d.qsos[0].state == "WI" && d.qsos[0].cnty == "WI,dane" && d.qsos[0].dxcc == 291 && d.qsos[0].cqz == 4 &&
              d.qsos[0].arrlSect == "WWI" && d.qsos[0].areas.state == "WI" && d.qsos[0].areas.county == "WI,Dane" &&
              d.qsos[0].areas.countyFrom == AreaFrom::Field && d.qsos[0].areas.cq == 4 && d.qsos[1].areas.state == "TX" && d.qsos[1].areas.cq == 4 &&
              d.qsos[2].areas.state.empty() && d.qsos[2].areas.cont == "EU" && d.qsos[3].areas.state == "NY",
          "the map's QSOs with their areas (%s, %s)", d.qsos.size() > 1 ? d.qsos[1].areas.state.c_str() : "",
          d.qsos.size() ? d.qsos[0].areas.county.c_str() : "");
    auto count = [&](MapFilter f) { return mapData(log, lr.model, f).qsos.size(); };
    MapFilter mf;
    {
        const std::string sats = "<EOH>\n<CALL:4>K1AB<PROP_MODE:3>SAT<SAT_NAME:4>AO-7<EOR>\n<CALL:4>K2AB<PROP_MODE:3>SAT<SAT_NAME:5>ARISS<EOR>\n"
                                 "<CALL:4>K3AB<PROP_MODE:3>SAT<EOR>\n<CALL:4>K4AB<BAND:3>20m<EOR>\n<CALL:4>K5AB<SAT_NAME:4>ao-7<EOR>\n";
        const LintResult sl = lintModel(sats);
        auto by = [&](const char *satellite) {
            MapFilter f;
            f.satellite = satellite;
            return mapData(sats, sl.model, f);
        };
        CHECK(by("").qsos.size() == 5 && by("*").qsos.size() == 4 && by("AO-7").qsos.size() == 2 && by("ISS").qsos.size() == 1 &&
                  by("SO-50").qsos.empty() && by("SO-50").satellites == std::set<std::string>({"AO-7", "ARISS"}),
              "the satellite filter: any %zu, AO-7 %zu, the ISS (LoTW's ARISS) %zu; the log's satellites whatever it keeps", by("*").qsos.size(),
              by("AO-7").qsos.size(), by("ISS").qsos.size());
    }
    mf.continents = {"EU"};
    CHECK(count(mf) == 1, "filter by continent");
    mf = {}, mf.states = {"WI", "TX"};
    CHECK(count(mf) == 2 && mapData(log, lr.model, mf).records == 2, "filter by states");
    mf = {}, mf.regions = {"W9"};
    CHECK(count(mf) == 1, "filter by call area: W9 is IL, IN, WI");
    mf = {}, mf.regions = {"ARRL-Hudson"};
    CHECK(count(mf) == 1, "an ARRL division by the QSO's section (ENY is Hudson's; New York is split)");
    mf = {}, mf.regions = {"ARRL-Atlantic"};
    CHECK(count(mf) == 0, "New York's ENY isn't the Atlantic Division");
    mf = {}, mf.regions = {"Census-South"};
    CHECK(count(mf) == 1, "a census region (TX is South)");
    mf = {}, mf.cq = {4}, mf.counties = {"WI,Dane"};
    CHECK(count(mf) == 1, "filters of different kinds all apply");
    mf = {}, mf.dxcc = {230, 291};
    CHECK(count(mf) == 3, "the K1AB QSO has no DXCC without country data");
    mf = {}, mf.potaLocations = {"US-NY"};
    CHECK(count(mf) == 0, "a POTA location needs the park list");
    mf = {}, mf.withinKm = 500, mf.homeLat = 43.07, mf.homeLon = -89.4;  // Madison, Wisconsin
    size_t near = count(mf);
    mf.withinKm = 2000;
    CHECK(near == 1 && count(mf) == 2 && d.qsos[1].areas.placed && !d.qsos[3].areas.placed,
          "within 500 km of home: W9AB; 2,000 km: K1AB's square too; N2AB, placed nowhere, never (%zu)", near);

    std::string kinds = "<CALL:5>K1ABC<QSO_DATE:8>20240101<TIME_ON:4>1200<BAND:3>20m<MODE:2>CW<GRIDSQUARE:4>FN31<LOTW_QSL_RCVD:1>Y<EOR>\n"
                        "<CALL:5>K1ABC<QSO_DATE:8>20240101<TIME_ON:4>1201<BAND:3>20m<MODE:2>CW<GRIDSQUARE:4>FN31<EQSL_QSL_RCVD:1>Y<EOR>\n"
                        "<CALL:6>DL1ABC<QSO_DATE:8>20240102<TIME_ON:4>1300<BAND:3>40m<MODE:3>SSB<QSL_RCVD:1>Y<EOR>\n"
                        "<CALL:6>JA1XYZ<QSO_DATE:8>20240103<TIME_ON:4>1400<BAND:3>20m<FREQ:6>21.074<MODE:3>FT8<GRIDSQUARE:4>PM95<EOR>\n"
                        "<CALL:4>W9AB<QSO_DATE:8>20240104<TIME_ON:4>1500<BAND:3>15m<MODE:3>FT8<VUCC_GRIDS:9>EN52,EN53<EOR>\n";
    LintResult kr = lintModel(kinds);
    auto calls = [&](MapFilter f) {
        std::string out;
        for (const MapQso &q : mapData(kinds, kr.model, f).qsos) out += (out.empty() ? "" : " ") + q.call;
        return out;
    };
    MapFilter kf;
    std::string byService[7];
    for (int c = 0; c < 7; ++c) kf.confirmed = c, byService[c] = calls(kf);
    {
        std::vector<MapQso> qs = mapData(kinds, kr.model, MapFilter()).qsos;
        CHECK(qs.size() == 5 && qs[0].byLotw && !qs[0].byCard && qs[1].byEqsl && !qs[1].byLotw && qs[2].byCard && !qs[3].confirmed,
              "each QSO says which services confirmed it");
    }
    CHECK(byService[1] == "K1ABC K1ABC DL1ABC" && byService[2] == "JA1XYZ W9AB" && byService[3] == "K1ABC" && byService[4] == "K1ABC" &&
              byService[5] == "DL1ABC" && byService[6] == "K1ABC DL1ABC JA1XYZ W9AB",
          "confirmed by any, none, LoTW, eQSL, card; not on LoTW (%s | %s)", byService[3].c_str(), byService[6].c_str());
    kf = {}, kf.records = 1;
    std::string noGrid = calls(kf);
    kf.records = 2;
    std::string dupes = calls(kf);
    kf.records = 3, kf.problemGroups = problemGroups(kr);
    std::string problems = calls(kf);
    CHECK(noGrid == "DL1ABC" && dupes == "K1ABC K1ABC" && problems.find("JA1XYZ") != std::string::npos && problems.find("W9AB") == std::string::npos,
          "records without a square (VUCC_GRIDS counts), possible duplicates, with problems (%s | %s | %s)", noGrid.c_str(), dupes.c_str(),
          problems.c_str());
    // The Logbook's QSOs alone (World Map of These QSOs): only those records, with the other filters still applying.
    kf = {};
    {
        std::vector<Record> all = records(kinds, kr.model);
        kf.onlyGroups = std::set<int>{all[2].group, all[4].group};
    }
    std::string only = calls(kf);
    kf.confirmed = 1;
    std::string onlyConfirmed = calls(kf);
    kf = {}, kf.onlyGroups = std::set<int>();
    std::string none = calls(kf);
    CHECK(only == "DL1ABC W9AB" && onlyConfirmed == "DL1ABC" && none.empty(),
          "only the records given, the other filters as well; an empty set shows none (%s | %s | %s)", only.c_str(), onlyConfirmed.c_str(),
          none.c_str());
}

static void testRegionsAndSun() {
    CHECK(usRegions().size() == 12 + 13 + 15 && usRegion("W0") && usRegion("W0")->states.size() == 8 && !usRegion("W10"),
          "US regions: 12 call areas, 4 census regions and 9 divisions, 15 ARRL divisions (%zu)", usRegions().size());
    const UsRegion &w9 = *usRegion("W9"), &pacific = *usRegion("ARRL-Pacific"), &sw = *usRegion("ARRL-Southwestern");
    CHECK(inUsRegion(w9, "wi", "") && !inUsRegion(w9, "MI", "") && !inUsRegion(w9, "", ""), "a call area by state");
    CHECK(inUsRegion(pacific, "CA", "SCV") && !inUsRegion(sw, "CA", "SCV") && inUsRegion(sw, "CA", "lax") && !inUsRegion(pacific, "CA", "") &&
              inUsRegion(pacific, "NV", ""),
          "California counts for a division by its section only");
    // JPL Horizons (DE441), read 2026-10-17: geocentric declination and the equation of time.
    // 2026-06-21 12:00 UTC is 1782043200; 2026-12-21 12:00 UTC is 1797854400.
    SunPosition june = sunAt(1782043200), dec = sunAt(1797854400);
    CHECK(std::fabs(june.declination - 23.4379) < 0.02 && std::fabs(june.eqTime + 1.8175) < 0.1 && std::fabs(dec.declination + 23.4369) < 0.02 &&
              std::fabs(dec.eqTime - 1.9333) < 0.1,
          "the sun's declination and equation of time (%.4f, %.3f; %.4f, %.3f)", june.declination, june.eqTime, dec.declination, dec.eqTime);
    CHECK(std::fabs(june.subLat - june.declination) < 1e-9 && std::fabs(june.subLon - 0.4544) < 0.05,
          "where the sun is overhead (noon by the sun 1.8 minutes after 12:00 UTC: %.3f E)", june.subLon);
    CHECK(std::fabs(solarElevation(june, june.subLat, june.subLon) - 90) < 1e-6 &&
              std::fabs(solarElevation(june, -june.subLat, june.subLon + 180) + 90) < 1e-6,
          "the sun overhead, and straight below on the far side");
    std::vector<std::pair<double, double>> edge = sunCircle(june, 0, 10);
    bool onEdge = edge.size() == 36;
    for (const auto &p : edge) onEdge = onEdge && std::fabs(solarElevation(june, p.second, p.first)) < 0.01;
    std::vector<std::pair<double, double>> civil = sunCircle(june, -6, 30);
    for (const auto &p : civil) onEdge = onEdge && std::fabs(solarElevation(june, p.second, p.first) + 6) < 0.01;
    CHECK(onEdge, "the terminator and civil twilight circles");
    double at = 0;
    bool rising = true;
    bool set = nextSunCrossing(1782043200, 43.07, -89.40, 0, &at, &rising);
    CHECK(set && !rising && at > 1782043200 + 13 * 3600 && at < 1782043200 + 14 * 3600 && std::fabs(solarElevation(sunAt(at), 43.07, -89.40)) < 0.02,
          "Madison on 21 June 2026: the sun next sets (without refraction) about 01:3x UTC (%.0f s after noon UTC)", at - 1782043200);
    CHECK(nextSunCrossing(at + 60, 43.07, -89.40, 0, &at, &rising) && rising, "then it rises");
    CHECK(!nextSunCrossing(1782043200, 85, 0, 0, &at, &rising), "near the pole in June it doesn't set");
}

// PMTiles v3 (protomaps/PMTiles spec/v3/spec.md, read 2026-10-18) and the Map's extracts.
static void testPmtiles() {
    using namespace adif::pmtiles;
    CHECK(tileId(0, 0, 0) == 0 && tileId(1, 0, 0) == 1 && tileId(1, 0, 1) == 2 && tileId(1, 1, 1) == 3 && tileId(1, 1, 0) == 4 &&
              tileId(2, 0, 0) == 5 && tileId(12, 3423, 1763) == 19078479,
          "tile ids: the spec's examples (12/3423/1763 is %llu)", (unsigned long long)tileId(12, 3423, 1763));
    bool back = true;
    for (int z : {0, 1, 5, 15, 20})
        for (uint32_t k = 0; k < 50; ++k) {
            uint32_t n = 1u << z, x = (k * 2654435761u) % n, y = (k * 40503u + 7) % n;
            int z2 = -1;
            uint32_t x2 = 0, y2 = 0;
            back = back && tileZxy(tileId(z, x, y), &z2, &x2, &y2) && z2 == z && x2 == x && y2 == y;
        }
    CHECK(back, "tile ids back to zoom, x and y");
    CHECK(std::lround(std::floor(tileX(-89.384, 15))) == 8248 && std::lround(std::floor(tileY(43.0747, 15))) == 12031 &&
              std::fabs(tileLat(tileY(43.0747, 15), 15) - 43.0747) < 1e-9 && std::fabs(tileLon(tileX(-89.384, 15), 15) + 89.384) < 1e-9,
          "Web Mercator tiles: downtown Madison is 15/8248/12031 (as in Protomaps' build)");

    Header h;
    h.rootOffset = 127, h.rootLength = 50, h.metadataOffset = 177, h.metadataLength = 9, h.dataOffset = 300, h.dataLength = 12345678901;
    h.addressedTiles = 5, h.tileEntries = 4, h.tileContents = 3, h.clustered = true, h.internalCompression = kGzip, h.tileCompression = kGzip;
    h.tileType = kMvt, h.minZoom = 2, h.maxZoom = 15, h.minLonE7 = -1800000000, h.minLatE7 = -850511287, h.maxLonE7 = 1800000000;
    h.maxLatE7 = 850511287, h.centerZoom = 7, h.centerLonE7 = -893840000, h.centerLatE7 = 430747000;
    std::string hb = headerBytes(h), why;
    Header r;
    CHECK(hb.size() == kHeaderBytes && parseHeader(hb, &r, &why) && r.dataLength == h.dataLength && r.minLonE7 == h.minLonE7 &&
              r.centerLatE7 == h.centerLatE7 && r.maxZoom == 15 && r.clustered && r.tileType == kMvt && hb[96] == 1 && (uint8_t)hb[101] == 15,
          "a header written and read back (127 bytes)");
    std::string v2 = hb;
    v2[7] = 2;
    CHECK(!parseHeader(v2, &r, &why) && why.find("version 2") != std::string::npos && !parseHeader(hb.substr(0, 100), &r, &why) &&
              !parseHeader("PMTilez" + hb.substr(7), &r, &why),
          "not a version 3 header: refused");

    std::vector<Entry> dir = {{5, 0, 10, 1}, {6, 10, 20, 3}, {9, 30, 5, 1}, {20, 0, 99, 0}, {40, 100, 7, 2}};
    std::vector<Entry> got;
    std::string raw = directoryBytes(dir);
    bool same = parseDirectory(raw, &got, &why) && got.size() == dir.size();
    for (size_t i = 0; same && i < dir.size(); ++i)
        same = got[i].tileId == dir[i].tileId && got[i].offset == dir[i].offset && got[i].length == dir[i].length &&
               got[i].runLength == dir[i].runLength;
    CHECK(same && raw.find('\0') != std::string::npos, "a directory written and read back (an offset following on stored as 0)");
    CHECK(findEntry(dir, 7) == &dir[1] && findEntry(dir, 8) == &dir[1] && !findEntry(dir, 4) && !findEntry(dir, 10) &&
              findEntry(dir, 25) == &dir[3] && findEntry(dir, 41) == &dir[4] && !findEntry(dir, 42),
          "finding a tile: in a run, in a leaf, or nowhere");
    CHECK(!parseDirectory(raw.substr(0, raw.size() - 1), &got, &why) && !parseDirectory(std::string(1, '\0'), &got, &why) &&
              !parseDirectory(std::string("\x05\x01", 2), &got, &why),
          "damaged directories are refused");
    std::string text(5000, 'x'), back2;
    for (size_t i = 0; i < text.size(); ++i) text[i] = (char)('a' + i * 7 % 26);
    std::string gz = gzip(text);
    CHECK(gunzip(gz, &back2, 1 << 20, &why) && back2 == text && !gunzip(gz, &back2, 100, &why) &&
              !gunzip(gz.substr(0, gz.size() / 2), &back2, 1 << 20, &why) && !gunzip("not gzip", &back2, 1 << 20, &why),
          "gzip, with a size limit, and damaged data refused");

    std::vector<uint64_t> box = coveringTiles({{{-179, 67}, {-91, 67}, {-91, 84}, {-179, 84}}}, 0, 4);
    std::vector<uint64_t> tri = coveringTiles({{{-179, 67}, {-91, 67}, {-179, 84}}}, 4, 4);
    CHECK(box.size() == 16 + 4 + 1 + 1 + 1 && std::is_sorted(box.begin(), box.end()) && tri.size() < 16 && tri.size() >= 10 &&
              coveringTiles({}, 0, 4).empty(),
          "the tiles an area touches: a box (%zu), a triangle (%zu)", box.size(), tri.size());

    // An archive of zooms 0-4 with leaf directories and shared tiles (z4's south-east quarter is
    // all one "ocean" tile), cut down to the box above as Map detail in Settings → Reference Data does.
    std::string data, leafBytes;
    std::vector<Entry> entries;
    std::map<std::string, uint64_t> stored;
    auto content = [](int z, uint32_t x, uint32_t y) {
        return z == 4 && x >= 8 && y >= 8 ? std::string("ocean") : "tile " + std::to_string(z) + "/" + std::to_string(x) + "/" + std::to_string(y);
    };
    std::vector<std::pair<uint64_t, std::string>> all;
    for (int z = 0; z <= 4; ++z)
        for (uint32_t x = 0; x < (1u << z); ++x)
            for (uint32_t y = 0; y < (1u << z); ++y) all.push_back({tileId(z, x, y), content(z, x, y)});
    std::sort(all.begin(), all.end());
    for (const auto &[id, c] : all) {
        std::string g = gzip(c);
        auto it = stored.find(c);
        uint64_t off = it != stored.end() ? it->second : data.size();
        if (it == stored.end()) stored[c] = off, data += g;
        if (!entries.empty() && entries.back().offset == off && entries.back().tileId + entries.back().runLength == id) ++entries.back().runLength;
        else entries.push_back({id, off, (uint32_t)g.size(), 1});
    }
    std::vector<Entry> rootEntries;
    for (size_t i = 0; i < entries.size(); i += 50) {
        std::string leaf = gzip(directoryBytes(std::vector<Entry>(entries.begin() + (long)i,
                                                                  entries.begin() + (long)std::min(entries.size(), i + 50))));
        rootEntries.push_back({entries[i].tileId, leafBytes.size(), (uint32_t)leaf.size(), 0});
        leafBytes += leaf;
    }
    std::string rootBytes = gzip(directoryBytes(rootEntries)), meta = gzip("{\"name\":\"test\"}");
    Header sh = h;
    sh.rootOffset = 127, sh.rootLength = rootBytes.size(), sh.metadataOffset = 127 + rootBytes.size(), sh.metadataLength = meta.size();
    sh.leafOffset = sh.metadataOffset + meta.size(), sh.leafLength = leafBytes.size(), sh.dataOffset = sh.leafOffset + leafBytes.size();
    sh.dataLength = data.size(), sh.minZoom = 0, sh.maxZoom = 4;
    std::string archive = headerBytes(sh) + rootBytes + meta + leafBytes + data;
    Extract x(box, {-179, 67, -91, 84});
    bool ok = x.start(archive.substr(0, std::min(archive.size(), kFirstBytes)), &why) &&
              x.metadata(archive.substr(x.metadataRange().offset, x.metadataRange().length), &why);
    int rounds = 0;
    for (; ok && !x.planned() && rounds < 4; ++rounds)
        for (const Range &rg : x.directoryRanges()) ok = ok && x.addDirectories(rg, archive.substr(rg.offset, rg.length), &why);
    CHECK(ok && x.planned() && rounds == 1 && x.tileCount() == box.size(), "an extract reads the leaves it needs, then plans (%s, %zu tiles)",
          why.c_str(), x.tileCount());
    std::string out = x.head();
    std::vector<Range> ranges = x.dataRanges(0.05);
    for (size_t i = 0; i < ranges.size(); ++i) out += x.copyFrom(i, archive.substr(ranges[i].offset, ranges[i].length));
    char path[] = "/tmp/adif_pmtiles_testXXXXXX";
    int fd = mkstemp(path);
    if (fd >= 0) close(fd);
    {
        std::ofstream f(path, std::ios::binary | std::ios::trunc);
        f << out;
    }
    Archive a;
    bool tilesOk = a.open(path, &why) && a.header().addressedTiles == box.size() && a.header().maxZoom == 4 && a.header().clustered;
    for (uint64_t id : box) {
        int z = 0;
        uint32_t tx = 0, ty = 0;
        std::string t;
        tilesOk = tilesOk && tileZxy(id, &z, &tx, &ty) && a.tile(z, tx, ty, &t) && t == content(z, tx, ty);
    }
    std::string none;
    CHECK(tilesOk && !a.tile(4, 10, 10, &none) && !a.tile(5, 0, 0, &none), "the extract opens, with each tile of the box and no others (%s)",
          why.c_str());
    {
        std::ofstream f(path, std::ios::binary | std::ios::trunc);
        f << out.substr(0, out.size() - 3);
    }
    CHECK(!Archive().open(path, &why), "a file cut short is refused: %s", why.c_str());
    unlink(path);
}

// Mapbox Vector Tile 2.1 (vector-tile-spec 2.1, read 2026-10-18), on a tile written by hand.
static void testMvt() {
    using namespace adif::mvt;
    auto pv = [](std::string &s, uint64_t v) {
        while (v >= 0x80) s += (char)((v & 0x7f) | 0x80), v >>= 7;
        s += (char)v;
    };
    auto len = [&](std::string &s, int n, const std::string &body) { pv(s, (uint64_t)(n << 3 | 2)), pv(s, body.size()), s += body; };
    auto var = [&](std::string &s, int n, uint64_t v) { pv(s, (uint64_t)(n << 3)), pv(s, v); };
    auto packed = [&](std::vector<uint32_t> v) {
        std::string b;
        for (uint32_t x : v) pv(b, x);
        return b;
    };
    auto zz = [](int32_t v) { return (uint32_t)((uint32_t)v << 1) ^ (uint32_t)(v >> 31); };
    auto cmd = [](uint32_t id, uint32_t count) { return (id & 7) | (count << 3); };
    std::string line, poly, pts, kindValue, nameValue, num, layer, tile;
    var(line, 1, 7), len(line, 2, packed({0, 0})), var(line, 3, 2),
        len(line, 4, packed({cmd(1, 1), zz(2), zz(2), cmd(2, 2), zz(3), zz(0), zz(0), zz(3)}));
    var(poly, 3, 3), len(poly, 2, packed({1, 1}));
    len(poly, 4, packed({cmd(1, 1), zz(0), zz(0), cmd(2, 3), zz(10), zz(0), zz(0), zz(10), zz(-10), zz(0), cmd(7, 1), cmd(1, 1), zz(2), zz(-8),
                         cmd(2, 3), zz(0), zz(6), zz(6), zz(0), zz(0), zz(-6), cmd(7, 1)}));
    var(pts, 3, 1), len(pts, 2, packed({0, 2})), len(pts, 4, packed({cmd(1, 2), zz(1), zz(1), zz(2), zz(2)}));
    len(kindValue, 1, "major_road"), len(nameValue, 1, "Lake"), var(num, 6, zz(-7));
    len(layer, 1, "roads"), len(layer, 2, line), len(layer, 2, poly), len(layer, 2, pts), len(layer, 3, "kind"), len(layer, 3, "name");
    len(layer, 4, kindValue), len(layer, 4, nameValue), len(layer, 4, num), var(layer, 15, 2);
    len(tile, 3, layer);
    std::vector<Layer> layers;
    std::string why;
    bool ok = decode(tile, &layers, &why) && layers.size() == 1 && layers[0].name == "roads" && layers[0].extent == 4096 && layers[0].version == 2 &&
              layers[0].features.size() == 3;
    CHECK(ok, "a vector tile decoded: one layer, its default extent (%s)", why.c_str());
    if (!ok) return;
    const Layer &l = layers[0];
    std::vector<Path> g;
    const std::vector<std::pair<int32_t, int32_t>> wantLine = {{2, 2}, {5, 2}, {5, 5}};
    CHECK(l.features[0].id == 7 && l.features[0].type == GeomType::Line && l.text(l.features[0], "kind") == "major_road" &&
              geometry(l.features[0], &g) && g.size() == 1 && g[0].points == wantLine,
          "a line: its kind and its points (deltas from a cursor)");
    CHECK(geometry(l.features[1], &g) && g.size() == 2 && g[0].exterior && !g[1].exterior && g[1].points.front() == std::make_pair(2, 2) &&
              g[1].points.back() == std::make_pair(8, 2) && l.text(l.features[1], "name") == "Lake",
          "a polygon: the outer ring (positive area, y down) and its hole, the cursor carried across rings");
    CHECK(geometry(l.features[2], &g) && g.size() == 1 && g[0].points.size() == 2 && g[0].points[1] == std::make_pair(3, 3) &&
              l.number(l.features[2], "kind", 0) == -7 && l.text(l.features[2], "kind").empty() && !l.get(l.features[2], "name"),
          "points, and a signed (zigzag) number value");
    Feature bad;
    bad.type = GeomType::Line;
    bad.geometry = {cmd(2, 1), zz(1), zz(1)};
    std::vector<Layer> none;
    CHECK(!geometry(bad, &g) && !decode(tile.substr(0, tile.size() - 5), &none, &why) && !decode("\xff\xff", &none, &why),
          "a LineTo with no MoveTo, and a cut-off tile, are refused");
}

// MARK: - Translations

// Translations: the tables, English as the key and the fallback, placeholders, plurals.
static void testI18n() {
    using namespace adif::i18n;
    Table t;
    std::string why;
    const char *json = "{\"meta\": {\"language\": \"fr\", \"name\": \"Fran\\u00e7ais\", \"note\": \"draft\"},\n"
                       " \"strings\": {\"Check Log...\": \"V\\u00e9rifier le journal...\",\n"
                       "   \"Downloaded {name}: {size}.\": \"{size} t\\u00e9l\\u00e9charg\\u00e9s : {name}.\",\n"
                       "   \"Upload %zu QSOs\": \"Envoyer %zu QSO\", \"Map\": \"\\ud83d\\uddfa Carte\", \"Empty\": \"\",\n"
                       "   \"{n} record|{n} records\": {\"one\": \"{n} enregistrement\", \"other\": \"{n} enregistrements\"}}}";
    bool ok = parseTable(json, &t, &why);
    CHECK(ok && t.language == "fr" && t.name == "Français" && t.strings.size() == 5 && t.plurals.size() == 1 &&
              t.strings["Map"] == "\xF0\x9F\x97\xBA Carte",
          "a table: meta, strings, a plural, \\u escapes and a surrogate pair (%s)", why.c_str());
    CHECK(!parseTable("{\"strings\": {}}", &t, &why) && !parseTable("{\"meta\": {\"language\": \"fr\"}, \"strings\": {\"a\": 1}}", &t, &why) &&
              !parseTable("{\"meta\": {\"language\": \"fr\"}, \"strings\": {\"a\": \"b\"}} x", &t, &why) &&
              !parseTable("{\"meta\": {\"language\": \"fr\"}, \"strings\": {\"a\": \"\\ud83d\"}}", &t, &why) && !parseTable("", &t, &why),
          "malformed tables are refused");
    use(nullptr);
    CHECK(language() == "en" && tr("Check Log...") == "Check Log..." && trp("{n} record", "{n} records", 1) == "1 record" &&
              trp("{n} record", "{n} records", 0) == "0 records",
          "English with no table");
    parseTable(json, &t, &why);
    use(std::make_shared<const Table>(t));
    CHECK(tr("Check Log...") == "Vérifier le journal..." && tr("Not translated") == "Not translated" && tr("Empty") == "Empty" &&
              trf("Downloaded {name}: {size}.", {{"name", "Madison"}, {"size", "12 MB"}}) == "12 MB téléchargés : Madison." &&
              tr("Upload %zu QSOs") == "Envoyer %zu QSO",
          "French: a translation, the English where there is none, placeholders moved");
    CHECK(trp("{n} record", "{n} records", 0) == "0 enregistrement" && trp("{n} record", "{n} records", 1) == "1 enregistrement" &&
              trp("{n} record", "{n} records", 2) == "2 enregistrements" && trp("{n} file", "{n} files", 2) == "2 files",
          "French plurals: 0 and 1 are singular; a count with no translation in English");
    use(nullptr);
    CHECK(std::string(pluralCategory("ko", 1)) == "other" && std::string(pluralCategory("ja", 5)) == "other" &&
              std::string(pluralCategory("de", 1)) == "one" && std::string(pluralCategory("de", 0)) == "other" &&
              std::string(pluralCategory("es", 1000000)) == "many" && std::string(pluralCategory("fr", 1)) == "one" &&
              std::string(pluralCategory("en", 1)) == "one",
          "CLDR plural categories");
    std::vector<std::string> ph = placeholders("%1$@ of %zu, {name} at 100%% (%.1f) {not a name}");
    CHECK(ph.size() == 4 && ph[0] == "%1$@" && ph[1] == "%zu" && ph[2] == "{name}" && ph[3] == "%.1f", "placeholders: printf and {name}, not %%");
    CHECK(fill("{a} and {b}, {c}", {{"a", "1"}, {"b", "{a}"}}) == "1 and {a}, {c}", "filling doesn't refill what it put in");
    std::vector<std::pair<std::string, std::string>> kv = {{"a", "{b}"}, {"b", "2"}};
    CHECK(fill("{a} {b}", kv) == "{b} 2", "a list of values fills in one pass too");

    // The validator and the tools speak the table's language; what a table lacks stays English.
    Table de;
    de.language = "de";
    de.strings["Unknown field {field}: not an ADIF {spec} field, not APP_..., and not defined by a USERDEFn header field."] =
        "Unbekanntes Feld {field}: kein ADIF-{spec}-Feld.";
    de.strings["Records"] = "Datensätze";
    de.strings["Callsigns worked"] = "Gearbeitete Rufzeichen";
    de.plurals["{n} other log|{n} other logs"] = {{"one", "{n} anderen Log"}, {"other", "{n} anderen Logs"}};
    Table ko;
    ko.language = "ko";
    ko.strings["Records"] = "레코드";
    use(std::make_shared<const Table>(de));
    LintResult r = lintRecord("<FOO:1>x ");
    expect("translated message", r, Severity::Warning, "Unbekanntes Feld FOO: kein ADIF-3.1.8-Feld.");
    expect("untranslated message", r, Severity::Info, "is usually written", 0);
    std::string log = std::string(kHeader) + record("");
    LintOptions mo;
    mo.buildModel = true;
    LintResult m = lint(log, mo);
    std::string rep = summaryReport(log, m.model, "x.adi");
    CHECK(rep.find("Datensätze              1") != std::string::npos && rep.find("Gearbeitete Rufzeichen  1") != std::string::npos,
          "German summary: labels translated, the column widened to the longest\n%s", rep.c_str());
    use(std::make_shared<const Table>(ko));
    rep = summaryReport(log, m.model, "x.adi");
    CHECK(rep.find("레코드                1") != std::string::npos, "Korean summary: a Hangul syllable takes two columns\n%s", rep.c_str());
    use(nullptr);
    rep = summaryReport(log, m.model, "x.adi");
    CHECK(rep.find("Records               1") != std::string::npos, "English again with no table");
}

// MARK: - Spots and DX clusters

// Spots: times, places, filters, the running list.
// The hunt (adif_hunt.h): its stored ticks and Needed, each spot's mark and ticks, what it keeps, its order, the sources made one.
static void testHunt() {
    using namespace adif::hunt;
    CHECK(readTicks("dx, POTA,wwff,Grids,p2p,WATCH,SOTA,") == (kDx | kPota | kWwff | kGrids | kParkToPark | kWatch) &&
              readTicks("") == 0 && ticksText(kWatch | kDx | kPota) == "DX,POTA,WATCH" && ticksText(0).empty() &&
              readTicks(ticksText(kGrids | kWwff)) == (kGrids | kWwff),
          "the ticks as stored, in their order; an unknown word (SOTA) skipped");
    CHECK(readNeeded("first") == Needed::First && readNeeded("ONLY") == Needed::Only && readNeeded("") == Needed::All &&
              readNeeded("x") == Needed::All && std::string(neededText(Needed::First)) == "first" &&
              std::string(tickName(kParkToPark)) == "Park-to-Park",
          "Needed as stored; a tick's name");
    CountryTable ct;
    ct.load("DL,Fed. Rep. of Germany,230,EU,14,28,51.00,-10.00,-1.0,DA DB DC DD DE DF DG DH DI DJ DK DL DM DN DO DP DQ DR;\n"
            "JA,Japan,339,AS,25,45,36.40,-138.38,-9.0,JA JE JF JG JH JI JJ JK JL JM JN JO JP JQ JR JS;\n"
            "K,United States,291,NA,5,8,37.60,91.87,5.0,AA AB AC AD AE AF AG AI AJ AK K N W;\n");
    auto qso = [](const char *call, const char *band, const char *mode, const char *grid = "") {
        MapQso q;
        q.call = call, q.band = band, q.mode = mode, q.modeGroup = modeGroup(mode), q.date8 = "20240101", q.grid = grid;
        return q;
    };
    std::vector<MapQso> log = {qso("DL1ABC", "20m", "CW", "JO62"), qso("K1AAA", "20m", "SSB", "FN42"), qso("K2BBB", "40m", "FT8")};
    log[1].potaHunted = {"US-0001"};
    WorkedIndex w = workedIndex(log, &ct);
    std::set<std::string> refs = {"DLFF-0001"};
    Context c;
    c.worked = &w, c.refsWorked = &refs, c.countries = &ct, c.home = 291;
    c.workedToday = {chase::todayKey("K2BBB", "40m", "FT8")};
    auto spot = [](const char *call, const char *band, const char *mode, long long epoch, const char *program = "", const char *ref = "") {
        Spot s;
        s.activator = call, s.band = band, s.mode = mode, s.epoch = epoch, s.program = program, s.reference = ref;
        if (*ref) s.refs = {ref};
        return s;
    };
    Spot ja = spot("JA1XYZ", "20m", "CW", 100), dlBand = spot("DL9AAA", "17m", "CW", 110), dlMode = spot("DL9AAA", "20m", "SSB", 120),
         dlWorked = spot("DL1ABC", "20m", "CW", 130), potaNew = spot("K9ABC", "40m", "SSB", 140, "POTA", "US-1234"),
         potaHunted = spot("K8ABC", "20m", "SSB", 150, "POTA", "US-0001"), wwffNew = spot("DL2FF", "40m", "CW", 160, "WWFF", "DLFF-0002"),
         wwffWorked = spot("DL3FF", "20m", "CW", 170, "WWFF", "DLFF-0001"), today = spot("K2BBB", "40m", "FT4", 180),
         usPlain = spot("K5ZZZ", "20m", "SSB", 190), gridNew = spot("K6GGG", "20m", "SSB", 200), mine = spot("K1ME", "20m", "CW", 210);
    gridNew.grid = "DM79", usPlain.grid = "FN42aa", mine.heardMe = true;
    auto markOf = [&](const Spot &s) { return mark(s, spotStatus(w, s, &ct), c); };
    CHECK(markOf(ja).kind == Mark::NewDxcc && markOf(potaNew).kind == Mark::NewPark && markOf(wwffNew).kind == Mark::NewPark &&
              markOf(gridNew).kind == Mark::NewGrid && markOf(dlBand).kind == Mark::NewBand && markOf(dlMode).kind == Mark::NewMode &&
              markOf(today).kind == Mark::Today && markOf(dlWorked).kind == Mark::Worked && markOf(potaHunted).kind == Mark::Worked &&
              markOf(wwffWorked).kind == Mark::Worked && markOf(usPlain).kind == Mark::Worked,
          "the marks: a new DXCC, park (POTA's by the index, WWFF's by the references worked), grid, band, mode; today (FT4 is FT8's "
          "group); worked");
    CHECK(markOf(ja).rank == 0 && markOf(dlBand).rank == 1 && markOf(dlMode).rank == 2 && markOf(dlWorked).rank == 3 &&
              markOf(today).rank == 4 &&
              markOf(ja).needed() && !markOf(dlWorked).needed() && markText(markOf(ja), ja) == "NEW DXCC" &&
              markText(markOf(potaNew), potaNew) == "NEW park" && markText(markOf(dlBand), dlBand) == "new band",
          "the ranks, what is needed, and the marks said");
    Spot gma = spot("DL4GG", "20m", "CW", 220, "GMA", "DL/AL-001");
    CHECK(markText(markOf(gma), gma) == "NEW reference", "another program's reference: NEW reference");
    auto ticks = [&](const Spot &s, bool watched = false) { return ticksOf(s, spotStatus(w, s, &ct), c, watched); };
    CHECK(ticks(ja) == kDx && ticks(usPlain) == 0 && ticks(potaNew) == kPota && ticks(wwffNew) == kWwff && ticks(gridNew) == kGrids &&
              ticks(dlWorked, true) == (kDx | kWatch) && ticks(mine, true) == 0,
          "the ticks a spot answers: DX outside your entity, POTA, WWFF, a grid not worked (theirs inside it), watched; never your signal");
    Hunt h;
    std::vector<Spot> all = {ja, dlBand, dlMode, dlWorked, potaNew, potaHunted, wwffNew, wwffWorked, today, usPlain, gridNew, mine};
    auto kept = [&](const Hunt &hunt) {
        std::string out;
        for (const Spot &s : all)
            if (keeps(hunt, s, spotStatus(w, s, &ct), c, s.activator == "DL1ABC")) out += s.activator + " ";
        return out;
    };
    CHECK(kept(h) == "JA1XYZ DL9AAA DL9AAA DL1ABC K9ABC K8ABC DL2FF DL3FF K2BBB K5ZZZ K6GGG K1ME ",
          "no tick: every spot, your own signal's report too (who heard you, on the Map) (%s)", kept(h).c_str());
    h.needed = Needed::Only;
    CHECK(kept(h).find("K1ME") == std::string::npos, "Needed only: not your own signal's report (%s)", kept(h).c_str());
    h.needed = Needed::All;
    h.ticks = kPota | kParkToPark;
    CHECK(kept(h) == "K9ABC K8ABC ", "POTA ticked; Park-to-Park not in force without an activation (%s)", kept(h).c_str());
    c.activating = true;
    CHECK(kept(h) == "K9ABC K8ABC DL2FF DL3FF " && ticksInForce(h, c) == (kPota | kParkToPark), "while activating, every park (%s)",
          kept(h).c_str());
    h.needed = Needed::Only;
    CHECK(kept(h) == "K9ABC DL2FF ", "Needed only: the parks not hunted (%s)", kept(h).c_str());
    c.activating = false;
    h.ticks = kParkToPark;
    h.needed = Needed::All;
    CHECK(kept(h) == kept(Hunt()), "only Park-to-Park ticked, no activation: no tick in force, every spot");
    h.ticks = kWatch | kGrids;
    CHECK(kept(h) == "DL1ABC K6GGG ", "the watch list and the grids (%s)", kept(h).c_str());
    {
        std::vector<Spot> some = {dlWorked, dlMode, ja, dlBand, potaNew, potaHunted};
        std::vector<Mark> marks;
        for (const Spot &s : some) marks.push_back(markOf(s));
        auto said = [&](const Hunt &hunt) {
            std::string out;
            for (size_t i : order(hunt, c, some, marks)) out += std::to_string(i);
            return out;
        };
        Hunt first;
        first.needed = Needed::First;
        CHECK(said(Hunt()) == "540132" && said(first) == "423150", "newest first; Needed first by rank, then the newest (%s, %s)",
              said(Hunt()).c_str(), said(first).c_str());
        Hunt p2p;
        p2p.ticks = kParkToPark;
        c.activating = true;
        CHECK(said(p2p) == "450132", "Park-to-Park while activating: the parks not hunted first (%s)", said(p2p).c_str());
        c.activating = false;
        CHECK(said(p2p) == "540132", "and without an activation, as without it (%s)", said(p2p).c_str());
    }
    {
        Spot a = spot("K9ABC/P", "40m", "SSB", 300), b = spot("K9ABC", "40m", "SSB", 200, "POTA", "US-1234"),
             d = spot("K9ABC", "20m", "SSB", 100), e = spot("JA1XYZ", "20m", "CW", 50), f = spot("JA1XYZ", "20m", "CW", 60);
        e.source = SpotSource::Cluster, f.source = SpotSource::PskReporter;
        std::vector<Spot> one = merged({a, b, d, e, f});
        CHECK(one.size() == 3 && one[0].program == "POTA" && one[1].band == "20m" && one[2].source == SpotSource::PskReporter,
              "one spot each station and band: the one with a program first, else the newest (%zu)", one.size());
        std::vector<std::pair<std::string, size_t>> bands = bandCounts({a, d, e, spot("X1", "160m", "CW", 1)});
        CHECK(bands.size() == 3 && bands[0].first == "160m" && bands[1] == std::make_pair(std::string("40m"), size_t(1)) &&
                  bands[2] == std::make_pair(std::string("20m"), size_t(2)),
              "the band strip: each band's spots, in band order");
    }
    {  // The zones (bv-16): a spot's from its grid, else its entity's, a guess where the entity spans several; their ticks and marks.
        CHECK(readTicks("cqzones,ItuZones") == (kCqZones | kItuZones) &&
                  ticksText(kItuZones | kCqZones | kGrids) == "GRIDS,CQZONES,ITUZONES" && std::string(tickName(kCqZones)) == "CQ zones" &&
                  std::string(tickName(kItuZones)) == "ITU zones",
              "the zone ticks as stored and named");
        CountryTable zt;
        zt.load("DL,Fed. Rep. of Germany,230,EU,14,28,51.00,-10.00,-1.0,DA DB DC DD DE DF DG DH DI DJ DK DL DM DN DO DP DQ DR;\n"
                "K,United States,291,NA,5,8,37.60,91.87,5.0,AA K N W W6(3)[6] =K6EXACT(3)[6];\n");
        CountryInfo us, w6, exact, dl;
        CHECK(zt.lookup("K1ABC", &us) && us.cqGuess && us.ituGuess && zt.lookup("W6XYZ", &w6) && w6.cq == 3 && w6.cqGuess &&
                  zt.lookup("K6EXACT", &exact) && exact.cq == 3 && !exact.cqGuess && !exact.ituGuess && zt.lookup("DL1ABC", &dl) &&
                  !dl.cqGuess && !dl.ituGuess,
              "the country data's zone a guess for an entity that spans several (a prefix's too), not an exact call's or a one-zone "
              "entity's");
        auto at = [](const char *call, const char *grid = "") {
            Spot s;
            s.activator = call, s.band = "20m", s.mode = "CW", s.grid = grid, s.epoch = 1;
            return s;
        };
        Spot dlNone = at("DL2XX"), usNone = at("K1ABC"), usGrid = at("K1ABC", "FN42"), colorado = at("K0ABC", "DM79"), w6None = at("W6XYZ"),
             exactNone = at("K6EXACT");
        Zones zd = zonesOf(dlNone, &zt), zu = zonesOf(usNone, &zt), zg = zonesOf(usGrid, &zt), zc = zonesOf(colorado, &zt);
        CHECK(zd.cq == 14 && zd.cqSure && zd.itu == 28 && zd.ituSure && zu.cq == 5 && !zu.cqSure && !zu.ituSure && zg.cq == 5 &&
                  zg.cqSure && zg.itu == 8 && zg.ituSure && zc.cq == 4 && zc.itu == 7 && zc.cqSure && zc.ituSure,
              "zones: Germany's one zone without a grid; the US's a guess without one; FN42 in CQ 5, ITU 8; DM79 in CQ 4, ITU 7 "
              "(%d %d, %d %d)", zc.cq, zc.itu, zg.cq, zg.itu);
        std::vector<MapQso> zlog = {qso("DL1ABC", "20m", "CW", "JO62"), qso("K1AAA", "20m", "CW", "FN42")};
        for (MapQso &q : zlog) q.areas = resolveAreas(placeFacts(q, &zt));
        WorkedIndex zw = workedIndex(zlog, &zt);
        CHECK(zw.cqZones == std::set<int>({5, 14}) && zw.ituZones == std::set<int>({8, 28}), "the zones worked, as the Map counts them");
        Context zc0;
        zc0.worked = &zw, zc0.countries = &zt, zc0.home = 291;
        auto zmark = [&](const Spot &s) { return mark(s, spotStatus(zw, s, &zt), zc0); };
        auto zticks = [&](const Spot &s) { return ticksOf(s, spotStatus(zw, s, &zt), zc0, false); };
        CHECK(zmark(colorado).kind == Mark::NewGrid && !(zticks(colorado) & kCqZones),
              "a new zone not marked, nor answering its tick, while no zone is hunted (Context::hunted)");
        zc0.hunted = kCqZones;
        Mark cm = zmark(colorado);
        CHECK(cm.kind == Mark::NewCqZone && cm.zone == 4 && cm.rank == 0 && markText(cm, colorado) == "NEW CQ 4" &&
                  (zticks(colorado) & kCqZones) && zmark(w6None).kind == Mark::Worked && !(zticks(w6None) & kCqZones) &&
                  zmark(exactNone).kind == Mark::NewCqZone && zmark(exactNone).zone == 3 && zmark(usGrid).kind == Mark::Worked,
              "CQ zones hunted: DM79's zone 4 new (rank 0); W6's guess not counted; an exact call's own zone counted; FN42's zone worked");
        zc0.hunted = kItuZones;
        Mark im = zmark(colorado);
        CHECK(im.kind == Mark::NewItuZone && im.zone == 7 && markText(im, colorado) == "NEW ITU 7", "ITU zones hunted: zone 7 new");
        zc0.hunted = 0;
        Hunt zh;
        zh.ticks = kCqZones;
        auto zkept = [&](const Hunt &hunt) {
            std::string out;
            for (const Spot &s : {dlNone, usNone, usGrid, colorado, w6None, exactNone})
                if (keeps(hunt, s, spotStatus(zw, s, &zt), zc0, false)) out += s.activator + " ";
            return out;
        };
        CHECK(zkept(zh) == "K0ABC K6EXACT ", "the CQ zones tick keeps the stations in a zone not worked, as the hunt says (%s)",
              zkept(zh).c_str());
    }
}

static void testSpotsCore() {
    CHECK(spotEpoch("2026-10-07T21:11:57") == 1791407517 && spotEpoch("2026-10-07 21:11:57") == 1791407517 &&
              spotEpoch("2026-10-07T21:11:57+00:00") == 1791407517 && spotEpoch("2026-10-07T21:11:57Z") == 1791407517 &&
              spotEpoch("2026-10-07T21:11:57.250Z") == 1791407517 && spotEpoch("2026-10-07T21:11") == 1791407460 &&
              spotEpoch("1970-01-01T00:00:00") == 0 && spotEpoch("2026-10-07T21:11:57+02:00") == 0 && spotEpoch("yesterday") == 0 &&
              spotEpoch("2026-13-07T21:11:57") == 0,
          "spot times as Unix seconds, UTC only");
    CHECK(spotTime(1791407517) == "21:11" && spotTime(0).empty(), "spot times shown HH:MM");
    CHECK(spotKhz(14074000) == "14074" && spotKhz(7032500) == "7032.5" && spotKhz(1840150) == "1840.15" && spotKhz(0).empty() && spotKhz(-5).empty(),
          "frequencies in kHz");
    CHECK(spotterCall("w3lpl-#") == "W3LPL" && spotterCall("K1TTT-2") == "K1TTT" && spotterCall(" DL1ABC ") == "DL1ABC",
          "spotters without a node's suffix");
    {
        const long long now = 1791407517;
        Spot s;
        s.mode = "FT8", s.khz = "14074", s.epoch = now - 200, s.hasSnr = true, s.snr = -12;
        CHECK(spotAge(now - 30, now) == "just now" && spotAge(now - 200, now) == "3 min" && spotAge(now + 90, now) == "just now" &&
                  spotAge(0, now).empty(),
              "a spot's age: just now, else whole minutes; none without a time");
        Spot plus;
        plus.hasSnr = true, plus.snr = 1;
        CHECK(spotSnr(s) == "-12 dB" && spotSnr(plus) == "+1 dB" && spotSnr(Spot()).empty(), "signal reports with their sign");
        CHECK(sameStation("k1abc/p", "K1ABC") && sameStation("VE3/K1ABC", "K1ABC-#") && !sameStation("K1ABC", "K1ABD") && !sameStation("", ""),
              "the same station in its portable forms");
        CHECK(clusterSpotCommand("k1abc", 14074.0, "  FT8 tnx QSO  ", "KW9D") == "dx 14074.0 K1ABC FT8 tnx QSO" &&
                  clusterSpotCommand("DL1ABC", 7012.25, "", "KW9D") == "dx 7012.2 DL1ABC" &&
                  clusterSpotCommand("KW9D/P", 14074, "x", "kw9d").empty() && clusterSpotCommand("not a call", 14074, "", "KW9D").empty() &&
                  clusterSpotCommand("K1ABC", 0, "", "KW9D").empty() &&
                  clusterSpotCommand("K1ABC", 14074, "a very long comment that goes on and on", "KW9D") ==
                  "dx 14074.0 K1ABC a very long comment that goes",
              "a cluster spot of the station worked: never your own call, the remarks cut to 30");
        {
            long long now = 1791407517;  // 21:11 UTC
            CHECK(clusterPostAnswer("DX de KW9D:      14074.0  K1ABC        FT8                            2111Z", "KW9D", "K1ABC", now) ==
                          ClusterPostAnswer::Accepted &&
                      clusterPostAnswer("DX de W3LPL-#:   14074.0  K1ABC        FT8 12 dB                      2111Z", "KW9D", "K1ABC", now) ==
                          ClusterPostAnswer::None &&
                      clusterPostAnswer("Sorry, you need to be registered to send spots", "KW9D", "K1ABC", now) == ClusterPostAnswer::Refused &&
                      clusterPostAnswer("KW9D de G1FEF-2 19-Oct-2026 2111Z dxspider >", "KW9D", "K1ABC", now) == ClusterPostAnswer::None,
                  "the node's answer to a spot: its echo, someone else's spot, a refusal, a prompt");
        }
        CHECK(qsoSpotComment({{"CALL", "K1ABC"}, {"MODE", "SSB"}, {"SUBMODE", "USB"}, {"POTA_REF", "US-1234"}}) == "POTA US-1234 USB" &&
                  qsoSpotComment({{"MODE", "FT8"}}) == "FT8" &&
                  qsoSpotComment({{"SIG", "gma"}, {"SIG_INFO", "DL/AM-001"}, {"MODE", "CW"}}) == "GMA DL/AM-001 CW" && qsoSpotComment({}).empty(),
              "a logged QSO's spot comment: program and reference, then the mode");
        SpotFilter only;
        only.onlyCall = "kw9d";
        Spot mine, theirs;
        mine.activator = "KW9D/P", theirs.activator = "K1ABC";
        CHECK(spotMatches(only, mine, 0, nullptr, nullptr) && !spotMatches(only, theirs, 0, nullptr, nullptr), "only the spots of one station");
        int snr = 0;
        CHECK(commentReport("CW 20 dB 25 WPM CQ", &snr) && snr == 20 && commentReport("FT8 +1 dB 1383 Hz", &snr) && snr == 1 &&
                  commentReport("cw 4dB q:5", &snr) && snr == 4 && !commentReport("S9+20 dB up 2", &snr) && !commentReport("tnx 73", &snr) &&
                  !commentReport("", &snr),
              "a signal report in a comment, as skimmers write it");
        CHECK(spotLabelDetails(s, SpotLabel(), now) == "FT8 · 3 min · -12 dB", "the label's details at first: mode, age, report");
        SpotLabel all;
        all.khz = true;
        CHECK(spotLabelDetails(s, all, now) == "FT8 · 14074 kHz · 3 min · -12 dB", "every detail");
        SpotLabel none;
        none.mode = none.age = none.snr = false;
        Spot bare;
        bare.khz = "7012";
        CHECK(spotLabelDetails(s, none, now).empty() && spotLabelDetails(bare, SpotLabel(), now).empty() &&
                  spotLabelDetails(bare, all, now) == "7012 kHz",
              "details left out when not chosen or not known");
    }

    CountryTable ct;
    ct.load("DL,Fed. Rep. of Germany,230,EU,14,28,51.00,-10.00,-1.0,DA DB DC DD DE DF DG DH DI DJ DK DL DM DN DO DP DQ DR;\n"
            "JA,Japan,339,AS,25,45,36.40,-138.38,-9.0,JA JE JF JG JH JI JJ JK JL JM JN JO JP JQ JR JS;\n"
            "K,United States,291,NA,5,8,37.60,91.87,5.0,AA AB AC AD AE AF AG AI AJ AK K N W;\n");
    {  // What a log has worked, and what a spot means for it
        auto qso = [](const char *call, const char *band, const char *mode, bool confirmed, const char *date = "20240101") {
            MapQso q;
            q.call = call, q.band = band, q.mode = mode, q.modeGroup = modeGroup(mode), q.confirmed = confirmed, q.date8 = date;
            return q;
        };
        std::vector<MapQso> log = {qso("DL1ABC", "20m", "CW", true, "20220501"), qso("DL2XYZ", "40M", "FT8", false),
                                   qso("dl1abc/p", "40m", "SSB", false)};
        log[2].potaHunted = {"US-1234"};
        WorkedIndex w = workedIndex(log, &ct);
        CHECK(w.entities.size() == 1 && w.entities[230].bands == std::set<std::string>({"20m", "40m"}) &&
                  w.entities[230].confirmedBands == std::set<std::string>({"20m"}) && w.calls["DL1ABC"].qsos == 2 &&
                  w.calls["DL1ABC"].firstYear == 2022 && w.calls["DL1ABC"].confirmed && w.parks.count("US-1234"),
              "the worked index: Germany on 20m and 40m (20m confirmed), DL1ABC twice (its portable form too), a park hunted");
        auto spot = [](const char *call, const char *band, const char *mode) {
            Spot sp;
            sp.activator = call, sp.band = band, sp.mode = mode;
            return sp;
        };
        {  // Why a contact is worth having (the Operating view's QSO details)
            auto kinds = [](const std::vector<Interest> &v) {
                std::string k;
                for (const Interest &i : v) k += std::to_string((int)i.kind) + " ";
                return k;
            };
            auto has = [](const std::vector<Interest> &v, InterestKind k) {
                return std::any_of(v.begin(), v.end(), [&](const Interest &i) { return i.kind == k; });
            };
            ContactSubject c;
            c.call = "JA1XYZ", c.band = "20m", c.mode = "CW", c.date8 = "20240101";
            std::vector<Interest> v = contactInterest(w, log, c, &ct, {});
            CHECK(has(v, InterestKind::NewDxcc) && has(v, InterestKind::FirstQso) && !has(v, InterestKind::Duplicate) &&
                      v[0].text == "New DXCC entity (Japan)",
                  "a new entity, a first QSO: %s", kinds(v).c_str());
            c.call = "DL2XYZ/P", c.band = "40m", c.mode = "FT4";  // FT8 on 40m that day: the data group
            v = contactInterest(w, log, c, &ct, {"DL2XYZ"});
            CHECK(v.size() >= 3 && v[0].kind == InterestKind::Watched && v[1].kind == InterestKind::Duplicate && has(v, InterestKind::Before) &&
                      !has(v, InterestKind::Worked) && v[1].text == "Duplicate: DL2XYZ worked on 40m FT4 today already",
                  "watched; a duplicate today on this band and mode group, its portable form too: %s", kinds(v).c_str());
            c.date8 = "20240102";
            CHECK(!has(contactInterest(w, log, c, &ct, {}), InterestKind::Duplicate), "another day: not a duplicate");
            c.call = "K9ABC", c.band = "20m", c.mode = "SSB", c.refs = {"US-0001"}, c.program = "POTA", c.activating = true;
            v = contactInterest(w, log, c, &ct, {});
            CHECK(kinds(v) == std::to_string((int)InterestKind::NewForActivation) + " " + std::to_string((int)InterestKind::ParkToPark) + " " +
                                  std::to_string((int)InterestKind::NewPark) + " " + std::to_string((int)InterestKind::FirstQso) + " " &&
                      v[1].text == "Park to park: they are at US-0001",
                  "activating: new for it, park to park, a park not hunted, nothing about the log's needs: %s", kinds(v).c_str());
            CHECK(contactInterest(w, log, ContactSubject(), &ct, {}).empty(), "no call: nothing");
        }
        CHECK(spotStatus(w, spot("JA1XYZ", "20m", "CW"), &ct).need == SpotNeed::NewDxcc, "an entity never worked: a new DXCC");
        CHECK(spotStatus(w, spot("DL9AAA", "17m", "CW"), &ct).need == SpotNeed::NewBand, "Germany on a band not worked: a new band");
        CHECK(spotStatus(w, spot("DL9AAA", "40m", "CW"), &ct).need == SpotNeed::NewMode, "Germany on 40m CW, worked there only in data and phone");
        SpotStatus st = spotStatus(w, spot("DL1ABC", "20M", "CW"), &ct);
        CHECK(st.need == SpotNeed::Confirmed && st.callQsos == 2 && st.callFirstYear == 2022 && st.entity == "Fed. Rep. of Germany" &&
                  spotStatus(w, spot("DL9AAA", "40m", "FT8"), &ct).need == SpotNeed::Worked,
              "worked and confirmed on the band; the call's QSOs (%zu)", st.callQsos);
        CHECK(spotStatus(w, spot("ZZ9ZZ", "20m", "CW"), &ct).need == SpotNeed::Unknown &&
                  spotStatus(w, spot("JA1XYZ", "20m", "CW"), nullptr).need == SpotNeed::Unknown,
              "no entity without the country data or a known prefix");
        Spot park = spot("K9ABC", "40m", "SSB");
        park.program = "POTA", park.refs = {"US-1234"};
        Spot newPark = park;
        newPark.refs = {"US-9999"};
        Spot dlPark = spot("DL1ABC", "20m", "CW");  // a slot confirmed, from a park not hunted
        dlPark.program = "POTA", dlPark.refs = {"US-9999"};
        CHECK(spotPriority(spotStatus(w, spot("JA1XYZ", "20m", "CW"), &ct)) == 0 &&
                  spotPriority(spotStatus(w, spot("DL9AAA", "17m", "CW"), &ct)) == 1 && spotPriority(spotStatus(w, dlPark, &ct)) == 3 &&
                  spotPriority(spotStatus(w, spot("DL1ABC", "20m", "CW"), &ct)) == 4,
              "the most wanted first: a new DXCC, a new band, a new park, then the rest");
        {  // Chasing's opportunities: every need counted, weighed, explained, in a fixed order
            using namespace adif::chase;
            auto at = [&](Spot s, long long epoch, const char *khz = "14025") {
                s.epoch = epoch, s.khz = khz;
                return s;
            };
            Spot iota = spot("DL9AAA", "40m", "FT8");  // worked there: only the island counts
            iota.program = "IOTA", iota.refs = {"EU-005"};
            Spot mine = spot("K1ME", "20m", "CW");
            mine.heardMe = true;
            std::vector<Spot> spots = {at(spot("DL1ABC", "20m", "CW"), 900),       // confirmed: nothing
                                       at(spot("DL9AAA", "17m", "CW"), 950),       // a new band
                                       at(spot("JA1XYZ", "20m", "CW"), 800),       // a new DXCC
                                       at(spot("JA2AAA", "20m", "CW"), 990),       // a new DXCC, newer
                                       at(iota, 990), at(newPark, 990),            // a new IOTA group; a new park (US: a new DXCC too)
                                       at(spot("DL2XYZ", "40m", "FT4"), 995),      // worked today in that mode group: a duplicate
                                       at(spot("DL9AAA", "40m", "FT8"), 980),      // worked, not confirmed: LoTW makes it one
                                       at(mine, 999)};
            Inputs in;
            in.worked = &w, in.countries = &ct, in.now = 1000, in.watch = {"JA1XYZ"};
            in.workedToday = {todayKey("DL2XYZ", "40M", "FT8")};
            in.usesLotw = [](const std::string &call) { return call == "DL9AAA"; };
            std::vector<Opportunity> o = rank(spots, in);
            std::string order;
            for (const Opportunity &x : o) order += std::to_string(x.spot) + ":" + std::to_string(x.score) + " ";
            CHECK(order == "2:160 5:120 3:100 4:40 1:40 7:10 ",
                  "ranked: the watched new DXCC, the new park in a new entity, a new DXCC, the island (unconfirmed too) before the older new band "
                  "of the same score, an unconfirmed entity; the confirmed, the duplicate and my own signal not (%s)", order.c_str());
            CHECK(o.size() == 6 && o[0].reasons == std::vector<Reason>({Reason::NewDxcc, Reason::Watched}) &&
                      o[0].why == "New DXCC entity (Japan); On your watch list (JA1XYZ). Spotted 3 min ago." &&
                      o[1].reasons == std::vector<Reason>({Reason::NewDxcc, Reason::NewPark}) &&
                      o[5].why == "Fed. Rep. of Germany worked on 40m, not confirmed; they use LoTW. Spotted 20 s ago.",
                  "explained, the most valuable reason first, with how fresh: %s | %s", o.empty() ? "" : o[0].why.c_str(),
                  o.size() > 5 ? o[5].why.c_str() : "");
            in.usesLotw = nullptr;
            in.weights.newBand = 200;
            std::vector<Opportunity> again = rank(spots, in);
            CHECK(again.size() == 5 && again[0].spot == 1 && rank(spots, in).front().spot == again[0].spot && again[4].spot == 4,
                  "the weights set the order; unknown LoTW: no unconfirmed opportunity; the same spots, the same order");
            spots[2].epoch = spots[3].epoch = 990;
            spots[3].activator = "JA0AAA";
            in.weights = Weights();
            in.watch.clear();
            std::vector<Opportunity> tie = rank(spots, in);
            CHECK(tie.size() >= 2 && tie[1].spot == 3 && tie[2].spot == 2, "an equal score and time: by the call");
            CHECK(age(42) == "42 s" && age(125) == "2 min" && age(3600) == "1 h" && age(3900) == "1 h 5 min" && age(-1).empty(), "ages");
        }
        std::vector<std::pair<std::string, SlotState>> slots = bandSlots(w, 230);
        auto slot = [&](const char *b) {
            for (const auto &s : slots)
                if (s.first == b) return s.second;
            return SlotState::None;
        };
        CHECK(slots.size() == 11 && slots.front().first == "160m" && slots.back().first == "6m" && slot("20m") == SlotState::Confirmed &&
                  slot("40m") == SlotState::Worked && slot("15m") == SlotState::None && bandSlots(w, 339).size() == 11,
              "Germany's band slots: 20m confirmed, 40m worked, the rest not yet (%zu)", slots.size());
        std::vector<MapQso> day = log;
        day[1].date8 = "20261021", day[1].time = "1405", day[2].date8 = "20261021", day[2].time = "1532";
        day[2].areas.state = "WI";
        LogGlance g = logGlance(day, w, "20261021");
        CHECK(g.qsos == 3 && g.dxcc == 1 && g.dxccConfirmed == 1 && g.states == 1 && g.today == 2 && g.todayModes[1] == 1 && g.todayModes[2] == 1 &&
                  g.todayBands == std::vector<std::string>({"40m"}) && g.lastCall == "dl1abc/p" && g.lastTime == "1532",
              "the log at a glance: today's QSOs by mode and band, the last of them (%zu today)", g.today);
        CHECK(!spotStatus(w, park, &ct).newPark && spotStatus(w, newPark, &ct).newPark && spotWanted(spotStatus(w, newPark, &ct)) &&
                  !spotWanted(spotStatus(w, spot("DL1ABC", "20m", "CW"), &ct)) && spotWanted(spotStatus(w, spot("JA1XYZ", "20m", "CW"), &ct)),
              "a park not hunted is wanted; a slot already worked isn't");
        std::vector<std::string> watch = watchList(" k9abc, us-9999,\nFed. Rep. of Germany ,, K9ABC\r\n");
        CHECK(watch == std::vector<std::string>({"K9ABC", "US-9999", "FED. REP. OF GERMANY"}) &&
                  watchListText(watch) == "K9ABC, US-9999, FED. REP. OF GERMANY" && watchList("").empty() && watchList(" , \n").empty(),
              "a watch list: trimmed, upper case, no repeats or empty ones (%zu)", watch.size());
        Spot portable = spot("VE3/k9abc/P", "20m", "CW");
        CHECK(watchedFor(watch, portable, "Canada") == "K9ABC" && watchedFor(watch, newPark, "") == "K9ABC" &&
                  watchedFor({"US-9999"}, newPark, "") == "US-9999" &&
                  watchedFor(watch, spot("DL9AAA", "17m", "CW"), "Fed. Rep. of Germany") == "FED. REP. OF GERMANY" &&
                  watchedFor(watch, spot("JA1XYZ", "20m", "CW"), "Japan").empty() && watchedFor({}, park, "").empty(),
              "a spot is watched for its call (portable or not), a reference, else its entity");
    }

    SpotPlace p = stationPlace("DL1ABC", "JO62qm", &ct);
    CHECK(p.ok && p.exact && p.from == "grid" && std::fabs(p.lat - 52.52) < 0.05 && std::fabs(p.lon - 13.38) < 0.05,
          "a spot at its 6-character grid");
    p = stationPlace("DL1ABC", "", &ct);
    CHECK(p.ok && !p.exact && p.from == "country data" && p.lat == 51.0 && p.lon == 10.0, "else at its country's place (%f %f)", p.lat, p.lon);
    p = stationPlace("DL1ABC", "JJ00", &ct);
    CHECK(p.from == "country data", "a placeholder grid isn't a place");
    CHECK(!stationPlace("ZZ9ZZ", "", &ct).ok && !stationPlace("DL1ABC", "", nullptr).ok, "no place without the country data or a known prefix");

    auto spot = [](SpotSource src, const char *call, const char *band, const char *mode, long long epoch, const char *grid = "") {
        Spot sp;
        sp.source = src, sp.activator = call, sp.band = band, sp.mode = mode, sp.epoch = epoch, sp.grid = grid;
        sp.key = std::string(call) + band;
        return sp;
    };
    long long now = 1791407517;
    Spot berlin = spot(SpotSource::Cluster, "DL1ABC", "20m", "CW", now - 120);
    Spot tokyo = spot(SpotSource::PskReporter, "JA1XYZ", "20m", "FT8", now - 4000);
    Spot madison = spot(SpotSource::Spothole, "K9ABC", "40m", "SSB", now - 60, "EN53xb");
    madison.program = "POTA", madison.refs = {"US-1234"};
    {  // How each band is doing: stations, spotters, those near home (Madison) and the best report they gave
        Spot a = berlin, b = berlin, c = madison, d = tokyo, mine = madison;
        a.spotter = "W9XYZ-#", a.spotterGrid = "EN53", a.hasSnr = true, a.snr = 12;  // heard in Wisconsin
        b.activator = "DL2BBB", b.spotter = "DL0ABC", b.spotterGrid = "JO62", b.hasSnr = true, b.snr = 30;  // in Germany: not near
        c.spotter = "K9AA", c.spotterGrid = "EN52";
        d.spotter = "JA1AAA", d.spotterGrid = "PM95";
        mine.heardMe = true, mine.spotter = "W9QQQ", mine.spotterGrid = "EN53";
        std::vector<BandActivity> act = bandActivity({a, b, c, d, mine}, true, 43.07, -89.4, 1500, &ct);
        CHECK(act.size() == 2 && act[0].band == "40m" && act[1].band == "20m" && act[1].stations == 3 && act[1].spotters == 3 &&
                  act[1].nearSpotters == 1 &&
                  act[1].nearStations == 1 && act[1].nearSnr && act[1].bestNearSnr == 12 && act[0].nearSpotters == 1 && !act[0].nearSnr &&
                  act[1].continents.size() == 2 && act[1].continents[0].first == "EU" && act[1].continents[0].second == 2 &&
                  act[1].newest == berlin.epoch,
              "band activity: 40m then 20m; on 20m 3 stations, 1 heard near home at +12 dB, EU first (%zu bands)", act.size());
        CHECK(bandActivity({a}, false, 0, 0, 1500, &ct)[0].nearSpotters == 0, "without a home nothing is near");
    }
    SpotFilter f;
    CHECK(spotMatches(f, berlin, now, &ct, nullptr) && spotMatches(f, tokyo, now, &ct, nullptr), "no filter: every spot");
    f.maxAge = 3600;
    CHECK(spotMatches(f, berlin, now, &ct, nullptr) && !spotMatches(f, tokyo, now, &ct, nullptr), "too old");
    f = SpotFilter();
    f.sources = {SpotSource::Cluster};
    CHECK(spotMatches(f, berlin, now, &ct, nullptr) && !spotMatches(f, madison, now, &ct, nullptr), "by source");
    f = SpotFilter();
    f.map.band = "40m";
    CHECK(!spotMatches(f, berlin, now, &ct, nullptr) && spotMatches(f, madison, now, &ct, nullptr), "by band");
    f = SpotFilter();
    f.map.modeGroup = 1;
    {
        Spot unknown = madison;
        unknown.mode.clear();
        const bool phone = spotMatches(f, madison, now, &ct, nullptr) && !spotMatches(f, tokyo, now, &ct, nullptr) &&
                           !spotMatches(f, unknown, now, &ct, nullptr);
        f.map.modeGroup = 2;
        CHECK(phone && spotMatches(f, tokyo, now, &ct, nullptr) && !spotMatches(f, madison, now, &ct, nullptr) &&
                  !spotMatches(f, unknown, now, &ct, nullptr),
              "by mode group, as the Spots panel's: SSB phone, FT8 data, a spot without a mode in none");
    }
    f = SpotFilter();
    f.map.continents = {"EU"};
    CHECK(spotMatches(f, berlin, now, &ct, nullptr) && !spotMatches(f, tokyo, now, &ct, nullptr), "by continent, from the country data");
    f = SpotFilter();
    f.map.states = {"WI"};
    CHECK(spotMatches(f, madison, now, &ct, nullptr) && !spotMatches(f, berlin, now, &ct, nullptr), "by US state, from the spot's grid");
    f = SpotFilter();
    f.programs = {""};
    CHECK(spotMatches(f, berlin, now, &ct, nullptr) && !spotMatches(f, madison, now, &ct, nullptr), "plain DX spots only");
    f = SpotFilter();
    f.notDxcc = {291};  // Only DX from the United States
    CHECK(spotMatches(f, berlin, now, &ct, nullptr) && spotMatches(f, tokyo, now, &ct, nullptr) && !spotMatches(f, madison, now, &ct, nullptr) &&
              spotMatches(f, madison, now, nullptr, nullptr),
          "your own country's stations left out (by the country data: without it, none)");
    {  // The stations spotted, who heard them, and both: a station's portable form and a skimmer's suffix are the same station
        Spot heard = berlin;
        heard.activator = "DL1ABC/P", heard.spotter = "W3LPL-#";
        f = SpotFilter();
        f.stations = {"dl1abc"};
        bool spotted = spotMatches(f, heard, now, &ct, nullptr) && !spotMatches(f, tokyo, now, &ct, nullptr);
        f = SpotFilter();
        f.spotters = {"W3LPL", "KM4IYW"};
        bool by = spotMatches(f, heard, now, &ct, nullptr) && !spotMatches(f, tokyo, now, &ct, nullptr);
        f.stations = {"JA1XYZ"};
        CHECK(spotted && by && !spotMatches(f, heard, now, &ct, nullptr), "spots of chosen stations, heard by chosen spotters, and both at once");
    }
    {  // Who hears K9ABC: the place filters are the listeners' (the reports turned around); Stations spotted is left out
        Spot inEurope = madison, inUsa = madison;
        inEurope.source = inUsa.source = SpotSource::PskReporter;
        inEurope.spotter = "DL0ABC", inEurope.spotterGrid = "JO62";
        inUsa.spotter = "W9XYZ", inUsa.spotterGrid = "EN53";
        f = SpotFilter();
        f.onlyCall = "K9ABC";
        f.map.continents = {"EU"};
        bool listeners = spotMatches(f, inEurope, now, &ct, nullptr) && !spotMatches(f, inUsa, now, &ct, nullptr);
        f.map.continents.clear();
        f.stations = {"W1AW"};
        bool named = spotMatches(f, inEurope, now, &ct, nullptr) && spotMatches(f, inUsa, now, &ct, nullptr);
        Spot back = turnedAround(inEurope);
        CHECK(listeners && named && back.activator == "DL0ABC" && back.spotter == "K9ABC" && back.grid == "JO62" && back.hearer &&
                  !back.heardMe && back.key == inEurope.key + "|rx",
              "Who hears: places are where the listeners are (EU keeps DL0ABC's report, not W9XYZ's); Stations spotted left out");
    }
    MapQso mq = spotQso(madison, &ct);
    CHECK(mq.potaHunted.size() == 1 && mq.potaHunted[0] == "US-1234" && mq.areas.state == "WI" && mq.located, "a POTA spot as a QSO with a park");

    SpotList list(3);
    list.add(berlin);
    list.add(tokyo);
    Spot again = berlin;
    again.epoch = now - 10, again.comments = "again";
    list.add(again);
    CHECK(list.spots().size() == 2 && list.spots()[0].comments == "again" && list.spots()[1].activator == "JA1XYZ",
          "a spot given again replaces the old one");
    list.add(spot(SpotSource::Cluster, "K1A", "20m", "CW", now - 5));
    list.add(spot(SpotSource::Cluster, "K1B", "20m", "CW", now - 6));
    CHECK(list.spots().size() == 3 && list.spots()[0].activator == "K1A" && list.spots()[2].comments == "again", "at most the limit, the newest");
    list.prune(now, 7);
    CHECK(list.spots().size() == 2, "pruned by age");
    list.replace(SpotSource::Spothole, {madison});
    CHECK(list.spots().size() == 3 && list.spots()[0].activator == "K1A", "a whole feed replaced, in time order");
    list.clear(SpotSource::Cluster);
    CHECK(list.spots().size() == 1 && list.spots()[0].source == SpotSource::Spothole, "a feed's spots cleared");

    Spot older = berlin;
    older.epoch = now - 900;
    older.comments = "older";
    std::vector<Spot> latest = latestPerStation({older, berlin, spot(SpotSource::Cluster, "DL1ABC", "40m", "CW", now - 30)});
    CHECK(latest.size() == 2 && latest[0].band == "40m" && latest[1].epoch == now - 120, "one spot per station and band, the newest");
}

// A DX cluster: telnet bytes to lines, spot lines, prompts.
static void testCluster() {
    TelnetLines tl;
    std::vector<std::string> lines;
    std::string reply;
    // Will ECHO, Do terminal type, a subnegotiation, IAC IAC, a bell, CR LF and a prompt.
    std::string in = std::string("Welcome\r\n\xFF\xFB\x01\xFF\xFD\x18\xFF\xFA\x18\x01\xFF\xF0log") + "\xFF\xFF" + "in\a: ";
    tl.feed(in.substr(0, 9), &lines, &reply);  // split mid-command
    tl.feed(in.substr(9), &lines, &reply);
    CHECK(lines.size() == 1 && lines[0] == "Welcome" && tl.pending() == "login: " && reply == std::string("\xFF\xFE\x01\xFF\xFC\x18"),
          "telnet: options refused, subnegotiation skipped, a prompt left pending (%zu, '%s')", lines.size(), tl.pending().c_str());
    reply.clear();
    tl.feed("\xFF\xFB\x01one\rtwo\nthree\r\n\r\n", &lines, &reply);
    CHECK(reply.empty() && lines.size() == 5 && lines[1] == "login: one" && lines[2] == "two" && lines[3] == "three" && lines[4].empty(),
          "telnet: an option refused once only; CR, LF and CR LF end lines");
    TelnetLines shortLines(8);
    lines.clear();
    shortLines.feed("0123456789abc\n", &lines, nullptr);
    CHECK(lines.size() == 1 && lines[0] == "01234567", "telnet: an overlong line cut");

    long long now = 1791407517;  // 2026-10-07 21:11:57 UTC
    Spot sp;
    CHECK(parseClusterSpot("DX de G4XYZ:     14285.0  M0TRT/P      SSB POTA GB-0001 tnx 73         1234Z", now, &sp) && sp.spotter == "G4XYZ" &&
              sp.activator == "M0TRT/P" && sp.khz == "14285" && sp.band == "20m" && sp.mode == "SSB" && sp.comments == "SSB POTA GB-0001 tnx 73" &&
              sp.time == "12:34" && sp.epoch == now - (21 * 3600 + 11 * 60 + 57) + 12 * 3600 + 34 * 60 && sp.source == SpotSource::Cluster &&
              !sp.hasSnr,
          "a DXSpider spot line (DXSpider wiki)");
    CHECK(parseClusterSpot("DX de DJ9IE-#:    14034.9 UN7BBD       CW   4dB Q:5*+              17 1444Z 14", now, &sp) && sp.spotter == "DJ9IE-#" &&
              sp.khz == "14034.9" && sp.mode == "CW" && sp.hasSnr && sp.snr == 4 && sp.comments == "CW 4dB Q:5*+" && sp.grid.empty(),
          "an RBN spot through DXSpider, its zones dropped (%s)", sp.comments.c_str());
    CHECK(parseClusterSpot("DX de WE9V-#:      7074.0 EA7ALL       FT8 -9dB Q:2+ Z:5           14 0641Z  4", now, &sp) && sp.mode == "FT8" &&
              sp.snr == -9 && sp.band == "40m",
          "a negative report");
    // Lines from a live DXSpider node (dxc.hamserve.uk, 2026-10-19): a report with a sign.
    CHECK(parseClusterSpot("DX de K4CUP:     21074.0  P4/WE9V      FT8 +1 dB 1383 Hz              2352Z", now, &sp) && sp.activator == "P4/WE9V" &&
              sp.mode == "FT8" && sp.hasSnr && sp.snr == 1 && sp.band == "15m",
          "cluster: '+1 dB' is a report");
    CHECK(parseClusterSpot("DX de K4CUP:     21074.0  H49A         FT8 -17 dB 513 Hz              2352Z", now, &sp) && sp.hasSnr && sp.snr == -17,
          "cluster: '-17 dB' is a report");
    CHECK(parseClusterSpot("DX de K1WNT:     18083.2  NP4E         IOTA NA-099                    2354Z", now, &sp) && sp.activator == "NP4E" &&
              sp.khz == "18083.2" && sp.band == "17m" && sp.comments == "IOTA NA-099" && sp.mode.empty() && !sp.hasSnr,
          "cluster: a plain spot with a comment");
    CHECK(!parseClusterSpot("KW9D de G1FEF-2 19-Oct-2026 2351Z dxspider >", now, &sp), "cluster: the node's prompt is not a spot");
    CHECK(parseClusterSpot("DX de WE9V-#: 10118.0 N5JCB CW 15 dB 10 WPM CQ 2259Z", now, &sp) && sp.snr == 15 && sp.band == "30m" &&
              sp.time == "22:59" && sp.epoch < now && now - sp.epoch < 86400,
          "an RBN relay line; a time ahead of now is yesterday's");
    CHECK(parseClusterSpot("DX de K1TTT:      7012.0  JA1XYZ       up 1 FN42                       0712Z FN32", now, &sp) && sp.grid == "FN42" &&
              sp.spotterGrid == "FN32" && sp.comments == "up 1",
          "the grids a node adds: the station's and the spotter's");
    CHECK(parseClusterSpot("DX de N0CALL:   1296000.0  W1AW         EME                            0100Z\a\a", now, &sp) && sp.khz == "1296000" &&
              sp.band == "23cm",
          "bells after the line");
    CHECK(!parseClusterSpot("WWV de VE7CC <18>:   SFI=150, A=5, K=1, No Storms -> No Storms", now, nullptr) &&
              !parseClusterSpot("WCY de DK0WCY-1 <17> : K=2 expK=2 A=8 R=95 SFI=150 SA=qui GMF=qui Au=no", now, nullptr) &&
              !parseClusterSpot("To ALL de W1AW: hello", now, nullptr) && !parseClusterSpot("DX de W1AW: 14025.0 JA1XYZ cq", now, nullptr) &&
              !parseClusterSpot("DX de W1AW: 14x25.0 JA1XYZ cq 1234Z", now, nullptr) &&
              !parseClusterSpot("DX de W1AW: 14025.0 ---- cq 1234Z", now, nullptr) &&
              !parseClusterSpot("DX de W1AW: 14025.0 JA1XYZ cq 2575Z", now, nullptr) && !parseClusterSpot("", now, nullptr),
          "other lines aren't spots");
    CHECK(clusterPrompt("Please enter your login: ") == ClusterPrompt::Login && clusterPrompt("login:") == ClusterPrompt::Login &&
              clusterPrompt("Please enter your call: ") == ClusterPrompt::Login && clusterPrompt("password: ") == ClusterPrompt::Password &&
              clusterPrompt("Sorry N0T is an invalid callsign") == ClusterPrompt::Refused && clusterPrompt("Hello, welcome") == ClusterPrompt::None,
          "prompts");

    Spot dx;
    dx.source = SpotSource::Cluster, dx.activator = "JA1XYZ", dx.khz = "14074", dx.mode = "FT8", dx.grid = "pm95vq";
    std::vector<std::pair<std::string, std::string>> fields = spotQsoFields(dx);
    auto has = [&](const char *k, const char *v) {
        for (const auto &f : fields)
            if (f.first == k) return f.second == v;
        return false;
    };
    CHECK(has("CALL", "JA1XYZ") && has("FREQ", "14.074") && has("BAND", "20m") && has("MODE", "FT8") && has("GRIDSQUARE", "PM95vq"),
          "a cluster spot as New QSO fields, with its grid");

    // PSKReporter's MQTT feed: packets, topics and a report.
    {
        std::string conn = mqttConnect("adiflint-1", 60);
        CHECK(conn.size() == 2 + 12 + 10 && (unsigned char)conn[0] == 0x10 && conn.substr(2, 6) == std::string("\0\4MQTT", 6), "MQTT CONNECT");
        std::string sub = mqttSubscribe(1, {"a/#", "b"});
        MqttPackets pk;
        std::vector<MqttPacket> got;
        std::string pub = std::string("\x30", 1) + std::string(1, (char)(2 + 3 + 4)) + std::string("\0\3t/x", 5) + "data";
        pk.feed(pub.substr(0, 4), &got);
        CHECK(got.empty(), "half a packet waits");
        pk.feed(pub.substr(4) + std::string("\xD0\0", 2), &got);
        std::string topic, payload;
        CHECK(got.size() == 2 && mqttPublish(got[0], &topic, &payload) && topic == "t/x" && payload == "data" && got[1].type == 13 && !pk.broken(),
              "PUBLISH and PINGRESP read from a stream");
        CHECK(sub.size() == 2 + 2 + 2 + 3 + 1 + 2 + 1 + 1 && (unsigned char)sub[0] == 0x82, "MQTT SUBSCRIBE");
        auto topics = pskTopicsForCall("w1aw/p");
        CHECK(topics.size() == 2 && topics[0] == "pskr/filter/v2/+/+/W1AW_P/#" && topics[1] == "pskr/filter/v2/+/+/+/W1AW_P/#", "topics for a call");
        CHECK(pskTopicsForGrid("fn42ab")[1] == "pskr/filter/v2/+/+/+/+/+/FN42/#", "topics for a grid");
        PskArea wi = pskAreaForState("wi");
        CHECK(!wi.empty() && wi.states.count("WI") && std::count(wi.squares.begin(), wi.squares.end(), "EN53") == 1 &&
                  std::count(wi.squares.begin(), wi.squares.end(), "FN42") == 0,
              "a state's squares");
        PskArea hudson = pskAreaForSection("NLI");
        CHECK(hudson.states.count("NY") && hudson.states.count("NJ") && !hudson.states.count("PA"), "a split section's division");
        CHECK(pskAreaForSection("", "IL").states == pskAreaForSection("WI").states && pskAreaForSection("ZZZ").empty(),
              "a division by state or section");
        Spot inWi, outWi;
        inWi.grid = "EN53", outWi.grid = "FN42", outWi.spotterGrid = "EN34";
        CHECK(pskStateOfGrid("EN53wc") == "WI" && pskInArea(wi, inWi) && !pskInArea(wi, outWi), "reports kept to the area");
        CHECK(pskTopicsForSquares({"EN53", "EN54"}).size() == 4, "topics for squares");
        Spot live;
        CHECK(parsePskLive("{\"sq\":1,\"f\":21074653,\"md\":\"FT8\",\"rp\":-5,\"t\":1662407712,\"sc\":\"sp2ewq\",\"sl\":\"JO93fn42\","
                           "\"rc\":\"CU3AT\",\"rl\":\"HM68jp36\",\"sa\":269,\"ra\":149,\"b\":\"15m\"}",
                           &live, "SP2EWQ") &&
                  live.activator == "SP2EWQ" && live.spotter == "CU3AT" && live.band == "15m" && live.snr == -5 && live.heardMe &&
                  live.epoch == 1662407712 && live.khz == "21074.653",
              "a live PSKReporter report");
        CHECK(!parsePskLive("{\"f\":1}", &live) && !parsePskLive("nonsense", &live), "an unusable live report");
    }
    // WSJT-X decodes: what the station hears, and who is working whom.
    {
        auto u32 = [](uint32_t v) { return std::string{(char)(v >> 24), (char)(v >> 16), (char)(v >> 8), (char)v}; };
        std::string head = u32(0xadbccbda) + u32(2);
        std::string status = head + u32(1) + wsjtxString("WSJT-X") + u32(0) + u32(14074000) + wsjtxString("FT8") + wsjtxString("") + wsjtxString("") +
                             wsjtxString("FT8") + std::string("\0\0\1", 3) + u32(0) + u32(0) + wsjtxString("N0CALL") + wsjtxString("EN34");
        auto decode = [&](const char *text) {
            return head + u32(2) + wsjtxString("WSJT-X") + std::string("\1", 1) + u32(12 * 3600 * 1000 + 15000) + u32((uint32_t)-7) +
                   std::string(8, '\0') + u32(1500) + wsjtxString("~") + wsjtxString(text) + std::string("\0\0", 2);
        };
        WsjtxHeard heard;
        std::vector<Spot> spots;
        long long now = 1791460800 + 20;  // 12:00:20 UTC on a day boundary of 86400
        now = now - now % 86400 + 12 * 3600 + 20;
        heard.feed(decode("CQ K1ABC FN42"), now, &spots);
        CHECK(spots.empty(), "no decode counts before the rig's Status");
        heard.feed(status, now, &spots);
        heard.feed(decode("CQ POTA K1ABC FN42"), now, &spots);
        heard.feed(decode("W9XYZ K1DEF -10"), now, &spots);
        heard.feed(decode("W9XYZ RR73"), now, &spots);
        CHECK(spots.size() == 2 && spots[0].activator == "K1ABC" && spots[0].grid == "FN42" && spots[0].spotter == "N0CALL" &&
                  spots[0].spotterGrid == "EN34" && spots[0].khz == "14075.5" && spots[0].mode == "FT8" && spots[0].band == "20m" &&
                  spots[0].snr == -7 && spots[0].epoch == now - 5 && spots[0].source == SpotSource::Wsjtx && spots[0].comments.empty() &&
                  spots[1].activator == "K1DEF" && spots[1].comments == "working W9XYZ",
              "WSJT-X decodes as spots heard by this station, with who they are working");
    }
    SpotLabel withTime;
    withTime.mode = withTime.age = withTime.snr = false, withTime.time = true;
    Spot stamped;
    stamped.epoch = 1791407000;
    CHECK(spotLabelDetails(stamped, withTime, stamped.epoch + 60) == spotTime(1791407000) + "Z", "a spot's label can show when it was last heard");

    // PSKReporter: the documentation's sample (unquoted numbers), and a fuller report.
    std::vector<Spot> reports;
    std::string why;
    const char *sample = "<receptionReports> <receptionReport receiverCallsign=\"KB1MBX\" receiverLocator=\"FN42hn\" senderCallsign=\"N1DQ\" "
                         "frequency=14070987 flowStartSeconds=1791407000 /> </receptionReports>";
    CHECK(parsePskReports(sample, &reports, &why) && reports.size() == 1 && reports[0].activator == "N1DQ" && reports[0].spotter == "KB1MBX" &&
              reports[0].spotterGrid == "FN42hn" && reports[0].grid.empty() && !reports[0].heardMe && reports[0].khz == "14070.987" &&
              reports[0].band == "20m" && reports[0].epoch == 1791407000 && reports[0].source == SpotSource::PskReporter,
          "PSKReporter's sample report: N1DQ heard by KB1MBX, as a spot site gives it (%s)", why.c_str());
    CHECK(parsePskReports(sample, &reports, &why, 2000, "n1dq") && reports.size() == 1 && reports[0].activator == "N1DQ" &&
              reports[0].spotter == "KB1MBX" && reports[0].spotterGrid == "FN42hn" && reports[0].heardMe,
          "asked by N1DQ: your own signal, heard by KB1MBX");
    CHECK(parsePskReports("<?xml version=\"1.0\"?><receptionReports currentSeconds=\"1791407517\"><activeReceiver callsign=\"X\"/>"
                          "<receptionReport receiverCallsign='ja1xyz' receiverLocator='PM95vq' senderCallsign='K9ABC' senderLocator='EN53xb' "
                          "frequency='7074123' flowStartSeconds='1791407400' mode='FT8' sNR='-12' />"
                          "<receptionReport receiverCallsign='K9ABC' receiverLocator='EN53xb' senderCallsign='DL1ABC' senderLocator='JO62qm' "
                          "frequency='14074500' flowStartSeconds='1791407460' mode='FT8' sNR='-3' />"
                          "<receptionReport receiverCallsign=\"\" frequency=\"14074000\" flowStartSeconds=\"1791407400\"/>"
                          "<receptionReport receiverCallsign=\"DL1&amp;X\" frequency=\"x\" flowStartSeconds=\"1791407400\"/></receptionReports>",
                          &reports, &why, 2000, "K9ABC") &&
              reports.size() == 2 && reports[0].activator == "K9ABC" && reports[0].grid == "EN53xb" && reports[0].spotter == "JA1XYZ" &&
              reports[0].spotterGrid == "PM95vq" && reports[0].mode == "FT8" && reports[0].hasSnr && reports[0].snr == -12 &&
              reports[0].band == "40m" && reports[0].heardMe && reports[1].activator == "DL1ABC" && reports[1].spotter == "K9ABC" &&
              reports[1].grid == "JO62qm" && !reports[1].heardMe && reports[1].snr == -3,
          "asked by K9ABC: your signal heard by JA1XYZ, and DL1ABC heard by your station; ones without a call or frequency skipped");
    CHECK(!parsePskReports("<html>Too many requests</html>", &reports, &why) && !why.empty() && reports.empty(), "an answer that isn't reports");
    CHECK(pskQueryUrl(" k9abc ", PskQuery::Callsign, 1800, "me@example.org") ==
                  "https://retrieve.pskreporter.info/query?callsign=K9ABC&flowStartSeconds=-1800&rronly=1&rptlimit=1000&appcontact=me%40example.org"
                  &&
              pskQueryUrl("K9ABC/P", PskQuery::Callsign, 999999, "") ==
                  "https://retrieve.pskreporter.info/query?callsign=K9ABC%2FP&flowStartSeconds=-86400&rronly=1&rptlimit=1000" &&
              pskQueryUrl("en52wa", PskQuery::Grid, 1800, "") ==
                  "https://retrieve.pskreporter.info/query?callsign=EN52&modify=grid&flowStartSeconds=-1800&rronly=1&rptlimit=1000",
          "the PSKReporter queries: a callsign on either side, or a grid square");
}

// MARK: - JSON, TQSL certificates, versions and uploads

static void testJson() {
    json::Value v;
    std::string why;
    CHECK(json::parse("{\"a\": [1, 2.5, -3e2], \"b\": \"x\\\"y\\u00e9\\ud83d\\ude00\", \"c\": [true, false, null], \"d\": {}}", &v, &why) &&
              v.get("a")->stride == 1 && v.get("a")->packed == std::vector<double>({1, 2.5, -300}) && v.str("b") == "x\"y\xC3\xA9\xF0\x9F\x98\x80" &&
              v.get("c")->size() == 3 && v.get("c")->items[1].type == json::Value::Type::Bool && !v.get("c")->items[1].boolean &&
              v.get("d")->isObject() && v.get("missing") == nullptr,
          "JSON: numbers, escapes and surrogate pairs, literals (%s)", why.c_str());
    CHECK(json::parse("[[1,2],[3,4],[5,6]]", &v, &why) && v.stride == 2 && v.size() == 3 && v.packed[4] == 5 &&
              json::parse("[{\"lat\":51.5,\"lon\":-0.1},{\"lon\":1,\"lat\":2}]", &v, &why) && v.stride == 2 && v.packed[0] == -0.1 &&
              v.packed[1] == 51.5 && v.packed[2] == 1 && v.packed[3] == 2 && json::parse("[[1,2],[3]]", &v, &why) && v.stride == 0 &&
              v.items.size() == 2,
          "JSON: coordinate pairs and lat/lon objects packed; uneven arrays not");
    CHECK(!json::parse("{\"a\":1,}", &v, &why) && !json::parse("[1 2]", &v, &why) && !json::parse("012", &v, &why) &&
              !json::parse("\"\x01\"", &v, &why) && !json::parse("[1] x", &v, &why) && !json::parse("", &v, &why) &&
              !json::parse(std::string(100, '[') + std::string(100, ']'), &v, &why) && !json::parse("[1,2,3]", &v, &why, 2),
          "JSON: broken text, too deep, too many values refused");
    CHECK(json::parse("1.5e-3", &v, &why) && std::fabs(v.number - 0.0015) < 1e-15 && json::parse(" -0.000123 ", &v, &why) &&
              std::fabs(v.number + 0.000123) < 1e-15 && json::parse("12345678901234567890123", &v, &why) && v.number > 1.2e22 && v.number < 1.3e22,
          "JSON: numbers read without the locale");
}

// TQSL's certificates and locations: the callsigns in certificates, a profile's certificate callsign, serial and Station Facts,
// the QSO's call against -c's certificate, and TQSL's exit codes.
static void testTqslCertificates() {
    // Made-up certificate fragments: a subject attribute OID 1.3.6.1.4.1.12348.1.1 with a callsign each
    // (a PrintableString, a UTF8String; KW9D twice).
    std::string pem = "-----BEGIN CERTIFICATE-----\nMAMCAQEwEQYJKwYBBAHgPAEBEwRLVzlE\n-----END CERTIFICATE-----\n-----BEGIN CERTIFICATE-----\nMAMCAQEwEgYJKwYBBAHgPAEBDAVrOXh5eg==\n-----END CERTIFICATE-----\n-----BEGIN CERTIFICATE-----\nMAMCAQEwEQYJKwYBBAHgPAEBEwRLVzlE\n-----END CERTIFICATE-----\n";
    std::vector<std::string> calls = tqslCertificateCalls(pem);
    CHECK(calls == std::vector<std::string>({"K9XYZ", "KW9D"}) && tqslCertificateCalls("no certificates").empty(),
          "the certificates' callsigns (%zu)", calls.size());
    // A profile's certificate callsign is kept; -c is checked in place of the location's CALL.
    StationProfile prof;
    prof.name = "Club", prof.tqslLocation = "Club station", prof.tqslCall = "W9CLB", prof.tqslSerial = "1234567";
    std::vector<StationProfile> back = parseProfiles(profilesText({prof}, "1.5", "20261025 120000"));
    CHECK(back.size() == 1 && back[0].tqslCall == "W9CLB" && back[0].tqslLocation == "Club station" && back[0].tqslSerial == "1234567",
          "a profile's certificate callsign and serial are kept");
    CHECK(profilesText({prof}, "1.5", "20261025 120000").find("ASS") == std::string::npos, "and no passphrase");
    // Station Facts: kept with the profile, apart from the fields a QSO is written with.
    prof.set("MY_RIG", "KX2");
    prof.setFact("name", "Andy");
    prof.setFact("WEATHER", "  sunny, 15 C ");
    prof.setFact("AGE", "");
    back = parseProfiles(profilesText({prof}, "1.5", "20261025 120000"));
    CHECK(back.size() == 1 && back[0].fact("NAME") == "Andy" && back[0].fact("weather") == "sunny, 15 C" && back[0].fact("AGE").empty() &&
              back[0].facts.size() == 2 && back[0].get("MY_RIG") == "KX2" && back[0].fields.size() == 1,
          "Station Facts kept, never among the fields written with a QSO (%zu facts, %zu fields)", back.empty() ? 0 : back[0].facts.size(),
          back.empty() ? 0 : back[0].fields.size());
    back[0].setFact("NAME", "");
    CHECK(back[0].fact("NAME").empty() && back[0].facts.size() == 1, "a fact emptied is gone");
    TqslLocation loc;
    loc.name = "Home", loc.fields = {{"CALL", "KW9D"}, {"DXCC", "291"}};
    Record q;
    q.fields = {{"STATION_CALLSIGN", "W9CLB"}};
    CHECK(!lotwLocationProblem(q, loc).empty() && lotwLocationProblem(q, loc, "W9CLB").empty() &&
              lotwLocationProblem(q, loc, "k9xyz") == "STATION_CALLSIGN W9CLB (the certificate: K9XYZ)",
          "the QSO's call against -c's certificate, not the location's CALL: %s", lotwLocationProblem(q, loc, "k9xyz").c_str());
    CHECK(tqslExitMeaning(15).find(".p12") != std::string::npos && tqslExitMeaning(13).find("busy") != std::string::npos,
          "TQSL's exit codes 12 to 15");
}

static void testSpecVersions() {
    size_t n = 0;
    const SpecVersion *v = specVersions(&n);
    CHECK(n == 17 && std::string(v[0].name) == "3.0.2" && std::string(specVersion()) == "3.1.8" && std::string(specDate()) == "2026-10-12" &&
              findSpecVersion("3.0.9") == 7 && findSpecVersion("3.0.0") == SIZE_MAX,
          "ADIF versions 3.0.2 to 3.1.8, the newest in use (%zu, %s)", n, specVersion());
    auto rec = [](const std::string &fields) {
        return std::string("h <EOH>\n<CALL:4>K1AB <QSO_DATE:8>20260101 <TIME_ON:4>1200 ") + fields + " <EOR>\n";
    };
    auto says = [](const LintResult &r, const std::string &text) {
        for (const Diagnostic &d : r.diagnostics)
            if (d.message.find(text) != std::string::npos) return true;
        return false;
    };
    auto quiet = [](const LintResult &r) { return r.errors == 0 && r.warnings == 0; };
    // A field from a later version.
    useSpecVersion(findSpecVersion("3.1.3"));
    LintResult r = lint(rec("<BAND:3>20m <MODE:2>CW <POTA_REF:7>US-1234"));
    CHECK(says(r, "POTA_REF is not an ADIF 3.1.3 field. It was added in ADIF 3.1.4.") && r.warnings == 1, "POTA_REF before 3.1.4: %s",
          dump(r).c_str());
    CHECK(std::string(specVersion()) == "3.1.3" && quiet(lint(rec("<BAND:3>20m <MODE:4>MFSK <SUBMODE:3>FT4"))), "FT4 is in 3.1.3");
    // A value from a later version, and values that became import-only.
    useSpecVersion(findSpecVersion("3.0.9"));
    LintResult ft4 = lint(rec("<BAND:3>20m <MODE:4>MFSK <SUBMODE:3>FT4"));
    CHECK(says(ft4, "It was added in ADIF 3.1.0."), "FT4 before 3.1.0: %s", dump(ft4).c_str());
    useSpecVersion(findSpecVersion("3.1.7"));
    CHECK(says(lint(rec("<BAND:3>20m <MODE:2>CW <CONTEST_ID:8>SKCC-SKS")), "It was added in ADIF 3.1.8."), "SKCC-SKS before 3.1.8");
    useSpecVersion(findSpecVersion("3.1.2"));
    CHECK(quiet(lint(rec("<BAND:3>20m <MODE:4>C4FM"))), "C4FM is a mode in 3.1.2");
    useSpecVersion(findSpecVersion("3.0.3"));
    CHECK(quiet(lint(rec("<BAND:3>20m <MODE:5>PSK31"))), "PSK31 is a mode in 3.0.3");
    // A type a field had then: CQZ was a Number until 3.0.5.
    useSpecVersion(findSpecVersion("3.0.5"));
    LintResult cq = lint(rec("<BAND:3>20m <MODE:2>CW <CQZ:3>5.5"));
    // Band edges then: 30m was 10.0 to 10.15 MHz until 3.0.4.
    useSpecVersion(findSpecVersion("3.0.4"));
    LintResult thirty = lint(rec("<BAND:3>30m <FREQ:5>10.05 <MODE:2>CW"));
    useSpecVersion(newestSpecVersion());
    CHECK(cq.errors == 0 && lint(rec("<BAND:3>20m <MODE:2>CW <CQZ:3>5.5")).errors > 0, "CQZ 5.5: a Number in 3.0.5, not a PositiveInteger now");
    CHECK(quiet(thirty) && !quiet(lint(rec("<BAND:3>30m <FREQ:5>10.05 <MODE:2>CW"))), "30m from 10.0 MHz in 3.0.4, from 10.1 now");
    LintResult now = lint(rec("<BAND:3>20m <MODE:5>PSK31"));
    CHECK(says(now, "import-only") && std::string(specVersion()) == "3.1.8", "PSK31 is import-only now");
}

static void testWrl() {
    // The status fields are ADIF Lint's own, kept out of every upload, marked like the others.
    std::string text = "h <EOH>\n<CALL:4>K1AB <QSO_DATE:8>20261025 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <APP_ADIFLINT_WRL_QSO_UPLOAD_STATUS:1>N <EOR>\n"
                       "<CALL:4>K2CD <QSO_DATE:8>20261025 <TIME_ON:4>1210 <BAND:3>20m <MODE:2>CW <EOR>\n";
    LintOptions opt;
    opt.buildModel = true;
    LintResult r = lint(text, opt);
    std::vector<UploadItem> items = uploadItems(text, r.model, UploadService::WRL);
    CHECK(items.size() == 2 && items[0].skip && uploadWanted(items[1]) && std::string(uploadServiceName(UploadService::WRL)) == "World Radio League",
          "WRL upload items: N is not to be sent");
    CHECK(recordAdi(text, r.model, items[0].group).find("APP_ADIFLINT_WRL") == std::string::npos, "the WRL status is never uploaded");
    std::string marked = applyTextEdits(text,
                                        markUploaded(text, r.model, {items[1].group}, UploadService::WRL, "20261026", LengthUnit::Characters, true));
    CHECK(marked.find("<APP_ADIFLINT_WRL_QSO_UPLOAD_STATUS:1>Y") != std::string::npos &&
              marked.find("<APP_ADIFLINT_WRL_QSO_UPLOAD_DATE:8>20261026") != std::string::npos && isTrackingField("APP_ADIFLINT_WRL_QSO_UPLOAD_DATE"),
          "WRL uploads marked:\n%s", marked.c_str());
    // Import statuses, as the API's Import schema gives them.
    WrlImport imp;
    imp.status = "processing", imp.progress = 45;
    CHECK(!wrlImportFinished(imp.status) && wrlImportSummary(imp) == "World Radio League is importing (45% done)…", "processing: %s",
          wrlImportSummary(imp).c_str());
    imp.status = "complete", imp.total = 5, imp.imported = 3, imp.duplicates = 2, imp.failed = 0;
    CHECK(wrlImportFinished(imp.status) && wrlImportAllIn(imp, 5) && !wrlImportAllIn(imp, 6) &&
              wrlImportSummary(imp) == "World Radio League imported 3 of 5 QSOs; 2 were already there.",
          "complete: %s", wrlImportSummary(imp).c_str());
    imp.status = "complete_with_errors", imp.imported = 2, imp.failed = 1;
    CHECK(!wrlImportAllIn(imp, 5) && wrlImportSummary(imp).find("1 could not be imported, and it doesn't say which") != std::string::npos,
          "complete with errors: nothing can be marked");
    imp = WrlImport();
    imp.status = "rejected", imp.errorCode = "IMPORT_QUOTA_EXHAUSTED";
    CHECK(wrlImportFinished(imp.status) && !wrlImportAllIn(imp, 0) && wrlImportSummary(imp).find("after 00:00 UTC") != std::string::npos &&
              wrlImportSummary(imp).find("Nothing was imported or charged") != std::string::npos,
          "rejected: %s", wrlImportSummary(imp).c_str());
    CHECK(wrlErrorText(409, "CONFLICT", "An ADIF import is already running for this account.", "").find("one at a time") != std::string::npos &&
              wrlErrorText(429, "RATE_LIMITED", "", "", 30) == "Too many requests: try again in 30 seconds." &&
              wrlErrorText(401, "INVALID_KEY", "The API key is not valid.", "Check for truncation.") ==
                  "World Radio League did not accept the API key: check it in Settings. It says: The API key is not valid. Check for truncation." &&
              wrlErrorText(502, "", "", "") == "World Radio League answered HTTP 502.",
          "WRL errors in words");
}

static void testHrdlogHamqth() {
    std::string text = "h <EOH>\n<CALL:4>K1AB <QSO_DATE:8>20261025 <TIME_ON:4>1200 <BAND:3>20m <MODE:3>USB <NAME:7>Jo \"Q\" <MY_SIG:4>POTA "
                       "<STATION_CALLSIGN:4>KW9D <HRDLOG_QSO_UPLOAD_STATUS:1>Y <HAMQTH_QSO_UPLOAD_STATUS:1>Y <EOR>\n";
    LintOptions opt;
    opt.buildModel = true;
    LintResult r = lint(text, opt);
    int g = records(text, r.model).front().group;
    // HRDLog: the form, as HRDLOG-net-library's HrdProtocol.cs builds it; its replies.
    CHECK(hrdlogBody("KW9D", "a1b2", "ADIF Lint", "<CALL:4>K1AB <EOR>") ==
              "Callsign=KW9D&Code=a1b2&App=ADIF%20Lint&ADIFData=%3CCALL%3A4%3EK1AB%20%3CEOR%3E" &&
              hrdlogBody("KW9D", "c", "A", "x", "<CALL:4>K1AB <EOR>").find("&Cmd=UPDATE&ADIFKey=%3CCALL") != std::string::npos,
          "HRDLog form: %s", hrdlogBody("KW9D", "a1b2", "ADIF Lint", "<CALL:4>K1AB <EOR>").c_str());
    CHECK(qsoKeyAdi(text, r.model, g) == "<CALL:4>K1AB <QSO_DATE:8>20261025 <TIME_ON:4>1200 <BAND:3>20m <MODE:3>USB <EOR>", "the QSO's key: %s",
          qsoKeyAdi(text, r.model, g).c_str());
    const char *ns = "<?xml version=\"1.0\"?><HRDLOG xmlns=\"http://xml.hrdlog.com\"><NewEntry>";
    HrdlogReply ok = parseHrdlogReply(std::string(ns) + "<insert>1</insert></NewEntry></HRDLOG>"),
                dupe = parseHrdlogReply(std::string(ns) + "<insert>0</insert></NewEntry></HRDLOG>"),
                user = parseHrdlogReply(std::string(ns) + "<error>Unknown user</error></NewEntry></HRDLOG>"),
                gone = parseHrdlogReply("<x:HRDLOG xmlns:x=\"http://xml.hrdlog.com\"><x:NewEntry><x:error>Unable to find QSO</x:error></x:NewEntry></x:HRDLOG>"),
                upd = parseHrdlogReply(std::string(ns) + "<update>1</update></NewEntry></HRDLOG>");
    CHECK(ok.ok && !ok.duplicate && dupe.duplicate && !dupe.ok && user.unknownUser && !user.ok && gone.notFound && upd.ok &&
              !parseHrdlogReply("<html>busy</html>").ok,
          "HRDLog replies");
    // HamQTH: the fields it stores, lower-case, the band in capitals; with replace, the original (USB as SSB).
    std::string post = hamqthQsoJson(text, r.model, g, false), put = hamqthQsoJson(text, r.model, g, true);
    CHECK(post == "{\"callsign\":\"KW9D\",\"qso\":{\"call\":\"K1AB\",\"qso_date\":\"20261025\",\"time_on\":\"1200\",\"band\":\"20M\",\"mode\":\"USB\","
                  "\"name\":\"Jo \\\"Q\\\"\"}}" &&
              put.find(",\"original\":{\"call\":\"K1AB\",\"qso_date\":\"20261025\",\"time_on\":\"1200\",\"band\":\"20M\",\"mode\":\"SSB\"}}") !=
                  std::string::npos,
          "HamQTH JSON: %s / %s", post.c_str(), put.c_str());
    CHECK(jsonQuote("a\tb\x01\xc3\xa9") == "\"a\\tb\\u0001\xc3\xa9\"", "JSON strings: %s", jsonQuote("a\tb\x01").c_str());
    // Both mark M when an uploaded QSO changes, as QRZ.com and Club Log do.
    std::string m = applyTextEdits(text, markModified(text, r.model, {g}, LengthUnit::Characters, true));
    CHECK(m.find("<HRDLOG_QSO_UPLOAD_STATUS:1>M") != std::string::npos && m.find("<HAMQTH_QSO_UPLOAD_STATUS:1>M") != std::string::npos &&
              std::string(uploadServiceName(UploadService::HRDLog)) == "HRDLog.net" &&
              recordAdi(text, r.model, g).find("HRDLOG_") == std::string::npos,
          "HRDLog and HamQTH statuses");
}

// MARK: - Contests and statistics

static void testContestDefs() {
    using F = std::vector<std::pair<std::string, std::string>>;
    auto find = [](const F &f, const char *name) {
        for (const auto &kv : f)
            if (kv.first == name) return kv.second;
        return std::string("(none)");
    };
    auto rows = [](const ContestSetup &s) {
        std::string out;
        for (const std::string &r : contestRows(s)) out += (out.empty() ? "" : " ") + r;
        return out;
    };
    CHECK(contestDefs().size() >= 20 && findContestDef("cq-ww-ssb") && std::string(findContestDef("cq-ww-ssb")->id) == "CQ-WW-SSB" &&
              !findContestDef("NOT-A-CONTEST"),
          "the contests, found by CONTEST_ID in any case (%zu)", contestDefs().size());
    for (const ContestDef &d : contestDefs())  // every CONTEST_ID ADIF knows (the generic QSO party aside)
        if (std::string_view(d.id) != "QSO-PARTY") {
            const EnumDef *e = findEnum("Contest_ID");
            CHECK(e && findEnumValue(*e, d.id), "%s is in ADIF's Contest_ID enumeration", d.id);
        }
    // CQ WW SSB: your zone; theirs in CQZ; once per band; phone on six bands.
    ContestSetup ww{ContestPreset::Defined, "4", "CQ-WW-SSB", ""};
    F wwf = contestFields(ww, {{"CALL", "DL1ABC"}, {"RST_RCVD", "59"}, {"CQZ", "14"}}, 0);
    CHECK(sentProblem(ww).empty() && rows(ww) == "CQZ" && find(wwf, "CONTEST_ID") == "CQ-WW-SSB" && find(wwf, "MY_CQ_ZONE") == "4" &&
              find(wwf, "STX_STRING") == "4" && find(wwf, "SRX_STRING") == "14" && find(wwf, "STX") == "(none)" && !contestSerial(ww),
          "CQ WW: zone 4 sent, 14 received");
    CHECK(!sentProblem({ContestPreset::Defined, "41", "CQ-WW-SSB", ""}).empty() && !contestRowProblem(ww, "CQZ", "41").empty() &&
              contestRowProblem(ww, "CQZ", "14").empty(),
          "a CQ zone is 1 to 40");
    Record wwq;
    wwq.fields = {{"CALL", "DL1ABC"}, {"BAND", "30m"}, {"MODE", "SSB"}};
    CHECK(!contestRuleProblem(ww, wwq).empty(), "CQ WW: no 30 m (%s)", contestRuleProblem(ww, wwq).c_str());
    wwq.fields = {{"CALL", "DL1ABC"}, {"BAND", "20m"}, {"MODE", "CW"}};
    CHECK(!contestRuleProblem(ww, wwq).empty(), "CQ WW SSB: no CW (%s)", contestRuleProblem(ww, wwq).c_str());
    // WPX: serials; the prefix multiplier is the scorer's.
    ContestSetup wpx{ContestPreset::Defined, "", "CQ-WPX-CW", ""};
    F wpxf = contestFields(wpx, {{"CALL", "DL1ABC"}, {"SRX", "123"}}, 7);
    CHECK(sentProblem(wpx).empty() && contestSerial(wpx) && rows(wpx) == "SRX" && find(wpxf, "STX") == "7" && find(wpxf, "SRX_STRING") == "(none)",
          "CQ WPX: STX counts up, SRX received");
    // Sweepstakes: no report; precedence, check and section; once in the contest.
    ContestSetup ss{ContestPreset::Defined, "a 72 il", "ARRL-SS-CW", ""};
    F ssf = contestFields(ss, {{"CALL", "W1AW"}, {"SRX", "34"}, {"PRECEDENCE", "B"}, {"CHECK", "85"}, {"ARRL_SECT", "EMA"}}, 12);
    CHECK(sentProblem(ss).empty() && rows(ss) == "SRX PRECEDENCE CHECK ARRL_SECT" && find(ssf, "STX") == "12" &&
              find(ssf, "STX_STRING") == "A 72 IL" && find(ssf, "MY_ARRL_SECT") == "IL" && find(ssf, "SRX_STRING") == "B 85 EMA",
          "Sweepstakes: STX_STRING %s, SRX_STRING %s", find(ssf, "STX_STRING").c_str(), find(ssf, "SRX_STRING").c_str());
    CHECK(!sentProblem({ContestPreset::Defined, "Z 72 IL", "ARRL-SS-CW", ""}).empty() && !contestRowProblem(ss, "PRECEDENCE", "Z").empty() &&
              !contestRowProblem(ss, "CHECK", "7").empty(),
          "Sweepstakes: precedence Q A B U M S, a two-digit check");
    // ARRL DX: W/VE log the DX station's power; DX log the state.
    ContestSetup dxW{ContestPreset::Defined, "IL", "ARRL-DX-CW", ""}, dxDx{ContestPreset::Defined, "100", "ARRL-DX-CW", ""};
    F dxf = contestFields(dxW, {{"CALL", "DL1ABC"}, {"RX_PWR", "KW"}}, 0);
    CHECK(rows(dxW) == "RX_PWR" && rows(dxDx) == "STATE" && find(dxf, "MY_STATE") == "IL" && find(dxf, "SRX_STRING") == "KW" &&
              contestDrops(dxW, {{"RX_PWR", "KW"}}) == std::vector<std::string>{"RX_PWR"} && contestDrops(dxW, {{"RX_PWR", "100"}}).empty() &&
              find(contestFields(dxDx, {}, 0), "TX_PWR") == "100",
          "ARRL DX: rows by side; KW kept in SRX_STRING, not RX_PWR");
    // ARRL 10 m: DX stations send serials (an empty exchange); a DX station's serial typed in STATE goes to SRX.
    ContestSetup ten{ContestPreset::Defined, "", "ARRL-10", ""};
    F tenf = contestFields(ten, {{"CALL", "DL1ABC"}, {"STATE", "045"}}, 3);
    CHECK(contestSerial(ten) && !contestSerial({ContestPreset::Defined, "IL", "ARRL-10", ""}) && find(tenf, "STX") == "3" &&
              find(tenf, "SRX") == "45" && contestDrops(ten, {{"STATE", "045"}}) == std::vector<std::string>{"STATE"},
          "ARRL 10 m: serials for DX");
    Record tenq;
    tenq.fields = {{"CALL", "K1AB"}, {"FREQ", "28.400"}, {"MODE", "CW"}};
    CHECK(!contestRuleProblem(ten, tenq).empty(), "ARRL 10 m: CW below 28.3 MHz");
    // The party's own CONTEST_ID.
    ContestSetup party{ContestPreset::Defined, "COOK", "QSO-PARTY", "IL QSO Party"};
    CHECK(contestIdFor(party) == "IL QSO Party" && sentProblem(party).empty() &&
              !sentProblem({ContestPreset::Defined, "COOK", "QSO-PARTY", ""}).empty(),
          "a QSO party writes its own CONTEST_ID");
    // Duplicates by each rule.
    std::string log = std::string(kHeader) +
                      "<CALL:4>W1AW <QSO_DATE:8>20261107 <TIME_ON:4>2100 <BAND:3>20m <MODE:2>CW <CONTEST_ID:10>ARRL-SS-CW <EOR>\n"
                      "<CALL:6>DL1ABC <QSO_DATE:8>20261128 <TIME_ON:4>0010 <BAND:3>20m <MODE:2>CW <CONTEST_ID:9>CQ-WW-CW <EOR>\n";
    LintResult lr = lintModel(log);
    Record again;
    again.fields = {{"CALL", "W1AW/7"}, {"BAND", "40m"}, {"MODE", "CW"}};
    CHECK(contestDupes(log, lr.model, ss, again).size() == 1, "Sweepstakes: W1AW/7 on 40 m is W1AW again (once in the contest)");
    again.fields = {{"CALL", "DL1ABC"}, {"BAND", "40m"}, {"MODE", "CW"}};
    ContestSetup wwcw{ContestPreset::Defined, "4", "CQ-WW-CW", ""};
    CHECK(contestDupes(log, lr.model, wwcw, again).empty(), "CQ WW: another band is a new QSO");
    again.fields = {{"CALL", "DL1ABC"}, {"BAND", "20m"}, {"MODE", "CW"}};
    CHECK(contestDupes(log, lr.model, wwcw, again).size() == 1 && dupeRuleText(wwcw) == "a station counts once per band",
          "CQ WW: the same band again");
    // Cabrillo: the words in order, no report for Sweepstakes.
    std::string clog = std::string(kHeader) +
                       "<CALL:4>W1AW <QSO_DATE:8>20261107 <TIME_ON:4>2100 <FREQ:6>14.050 <MODE:2>CW <CONTEST_ID:10>ARRL-SS-CW <STX:2>12 "
                       "<STX_STRING:7>A 72 IL <SRX:2>34 <SRX_STRING:8>B 85 EMA <STATION_CALLSIGN:4>KW9D <EOR>\n"
                       "<CALL:6>DL1ABC <QSO_DATE:8>20261024 <TIME_ON:4>1200 <FREQ:6>14.200 <MODE:3>SSB <CONTEST_ID:9>CQ-WW-SSB <RST_SENT:2>59 "
                       "<RST_RCVD:2>59 <STX_STRING:1>4 <SRX_STRING:2>14 <STATION_CALLSIGN:4>KW9D <EOR>\n";
    LintResult cr = lintModel(clog);
    CabrilloOptions co;
    co.contest = "ARRL-SS-CW";
    co.callsign = "KW9D";
    CabrilloLog cab = toCabrillo(records(clog, cr.model), co);
    CHECK(cab.text.find("QSO: 14050 CW 2026-11-07 2100 KW9D 12 A 72 IL W1AW 34 B 85 EMA\n") != std::string::npos &&
              cab.text.find("QSO: 14200 PH 2026-10-24 1200 KW9D 59 4 DL1ABC 59 14\n") != std::string::npos && cab.incomplete == 0,
          "Cabrillo QSO lines for Sweepstakes and CQ WW:\n%s", cab.text.c_str());
}

static void testStats() {
    // 2026-10-19 was a Monday; 2026-10-25 a Sunday.
    std::string log = std::string(kHeader) +
                      "<CALL:4>K1AB <QSO_DATE:8>20261019 <TIME_ON:4>1405 <BAND:3>20m <MODE:3>SSB <DXCC:3>291 <STATE:2>CT <GRIDSQUARE:6>FN31pr <CONT:2>NA <EOR>\n"
                      "<CALL:4>W2CD <QSO_DATE:8>20261019 <TIME_ON:4>1430 <BAND:3>40m <MODE:2>CW <DXCC:3>291 <STATE:2>NJ <GRIDSQUARE:4>FN20 <CONT:2>NA <EOR>\n"
                      "<CALL:5>G4ABC <QSO_DATE:8>20261025 <TIME_ON:4>2359 <BAND:3>20m <MODE:4>MFSK <SUBMODE:3>FT8 <DXCC:3>223 <CONT:2>EU "
                      "<VUCC_GRIDS:9>IO91,IO92 <EOR>\n"
                      "<CALL:4>K1AB <QSO_DATE:8>20261025 <TIME_ON:4>0010 <BAND:2>6m <MODE:3>SSB <DXCC:3>291 <STATE:2>CT <GRIDSQUARE:4>FN31 <CONT:2>NA <EOR>\n"
                      "<CALL:5>JA1XY <BAND:4>160m <MODE:2>CW <EOR>\n"
                      "<QSO_DATE:8>20261025 <TIME_ON:4>1200 <BAND:3>20m <EOR>\n";  // no CALL: not counted
    LintResult r = lintModel(log);
    SummaryStats s = summaryStats(log, r.model);
    auto list = [](const std::vector<std::pair<std::string, size_t>> &v) {
        std::string out;
        for (const auto &[k, n] : v) out += (out.empty() ? "" : " ") + k + "=" + std::to_string(n);
        return out;
    };
    CHECK(s.qsos == 5 && list(s.bands) == "160m=1 40m=1 20m=2 6m=1" && list(s.modes) == "CW=2 SSB=2 FT8=1",
          "by band (low first) and mode (most first): %s; %s", list(s.bands).c_str(), list(s.modes).c_str());
    CHECK(list(s.days) == "20261019=2 20261025=2" && list(s.continents) == "EU=1 NA=3", "per day and continent: %s; %s", list(s.days).c_str(),
          list(s.continents).c_str());
    CHECK(s.hourWeekday[0][14] == 2 && s.hourWeekday[6][23] == 1 && s.hourWeekday[6][0] == 1 && s.hourWeekday[6][12] == 0,
          "hour and weekday: Monday 14 UTC twice, Sunday 23 and 00 UTC once each");
    CHECK(s.growth.size() == 2 && s.growth[0].day == "20261019" && s.growth[0].dxcc == 1 && s.growth[0].states == 2 && s.growth[0].grids == 2 &&
              s.growth[1].dxcc == 2 && s.growth[1].states == 2 && s.growth[1].grids == 4,
          "what was reached, day by day: %zu days; %zu entities, %zu states, %zu squares at the end", s.growth.size(),
          s.growth.empty() ? 0 : s.growth.back().dxcc, s.growth.empty() ? 0 : s.growth.back().states, s.growth.empty() ? 0 : s.growth.back().grids);
    SummaryStats none = summaryStats(std::string(kHeader), lintModel(std::string(kHeader)).model);
    CHECK(none.qsos == 0 && none.bands.empty() && none.growth.empty(), "an empty log: nothing");
}

// MARK: - Flags, beacons, space weather and park outlines

// Flags: each current entity has one, but for the four without; as emoji.
static void testFlags() {
    size_t n = 0;
    const adif::DxccName *table = adif::dxccTable(&n);
    int missing = 0, bad = 0, deletedWithFlag = 0;
    for (size_t i = 0; i < n; ++i) {
        std::string code = adif::dxccFlagCode(table[i].code);
        if (table[i].deleted) deletedWithFlag += !code.empty();
        else if (code.empty() && table[i].code != 0 && table[i].code != 246 && table[i].code != 247 && table[i].code != 506) ++missing;
        else if (!code.empty() && !(code.size() == 2 && isupper((unsigned char)code[0]) && isupper((unsigned char)code[1])) &&
                 code != "GB-ENG" && code != "GB-SCT" && code != "GB-WLS")
            ++bad;
    }
    CHECK(n > 400 && missing == 0 && bad == 0 && deletedWithFlag == 0, "flags: every current entity has one (missing %d, bad %d, deleted %d)",
          missing, bad, deletedWithFlag);
    CHECK(adif::dxccFlag(291) == "\xF0\x9F\x87\xBA\xF0\x9F\x87\xB8", "flags: the US, two regional indicators");
    CHECK(adif::dxccFlag(6) == adif::dxccFlag(291) && adif::dxccFlagCode(110) == "US" && adif::dxccFlagCode(29) == "IC" &&
              adif::dxccFlagCode(5) == "AX",
          "flags: Alaska and Hawaii the US's; the Canaries and Aland their own");
    CHECK(adif::dxccFlag(223) == "\xF0\x9F\x8F\xB4\xF3\xA0\x81\xA7\xF3\xA0\x81\xA2\xF3\xA0\x81\xA5\xF3\xA0\x81\xAE\xF3\xA0\x81\xA7\xF3\xA0\x81\xBF",
          "flags: England's tag sequence");
    CHECK(adif::dxccFlagCode(265) == "GB" && adif::dxccFlag(246).empty() && adif::dxccFlag(247).empty() && adif::dxccFlag(0).empty() &&
              adif::dxccFlag(-1).empty() && adif::dxccFlag(9999).empty(),
          "flags: Northern Ireland the UK's; none for SMOM, Spratly, none, or codes that aren't entities");
}

// NCDXF beacons: 4U1UN on 14.100 MHz at the top of each 3-minute cycle, VE8AT 10 s later; on
// 18.110 MHz the beacon before (YV5B at 00:00), as ncdxf.org's schedule table has it.
static void testBeacons() {
    double t = 1792800000;  // 2026-10-24 00:00:00 UTC, a multiple of 180 s
    CHECK(std::fmod(t, 180) == 0, "beacons: the test time starts a cycle");
    CHECK(std::string(adif::kBeacons[adif::beaconOn(0, t)].call) == "4U1UN" &&
              std::string(adif::kBeacons[adif::beaconOn(0, t + 10)].call) == "VE8AT" &&
              std::string(adif::kBeacons[adif::beaconOn(0, t + 20)].call) == "W6WX" &&
              std::string(adif::kBeacons[adif::beaconOn(0, t + 179)].call) == "YV5B",
          "beacons: 14.100 MHz, 4U1UN first, YV5B last");
    CHECK(std::string(adif::kBeacons[adif::beaconOn(1, t)].call) == "YV5B" && std::string(adif::kBeacons[adif::beaconOn(4, t)].call) == "CS3B" &&
              std::string(adif::kBeacons[adif::beaconOn(4, t + 40)].call) == "4U1UN",
          "beacons: 18.110 YV5B and 28.200 CS3B at 00:00; 4U1UN on 28.200 at 00:40");
    CHECK(adif::beaconBand(0, t + 25) == 2 && adif::beaconBand(0, t + 55) == adif::kBeaconBands &&
              std::fabs(adif::beaconSlotLeft(t + 3.5) - 6.5) < 1e-9,
          "beacons: 4U1UN on 21.150 at 00:20-00:30, silent at 00:50; 6.5 s left at 00:03.5");
    bool once = true;
    for (size_t band = 0; band < adif::kBeaconBands; ++band)
        for (int slot = 0; slot < 18; ++slot) {
            size_t n = 0;
            for (size_t other = 0; other < adif::kBeaconBands; ++other)
                n += adif::beaconOn(other, t + slot * 10) == adif::beaconOn(band, t + slot * 10);
            once = once && n == 1;
        }
    CHECK(once, "beacons: no beacon on two bands at once");
}

// SWPC's files as served since 31 March 2026.
static void testSolar() {
    adif::SpaceWeather w;
    CHECK(adif::parseSolarFlux(R"([{"flux":101,"time_tag":"2026-10-23T20:00:00"}])", w) && w.sfi == 101 && w.sfiTime == "2026-10-23T20:00:00",
          "solar: the 10.7 cm flux");
    std::string kp = "[";
    for (int i = 0; i < 10; ++i)
        kp += std::string(i ? "," : "") + R"({"time_tag":"2026-10-24T)" + std::to_string(10 + i) + R"(:00:00","Kp":)" + (i == 9 ? "1.67" : "2.00") +
                                    R"(,"a_running":7,"station_count":8})";
    kp += "]";
    CHECK(adif::parsePlanetaryK(kp, w) && std::fabs(w.kp - 1.67) < 1e-9 && w.kpRecent.size() == 8 && w.kpTime == "2026-10-24T19:00:00",
          "solar: the planetary K, the last of the file, and the last 8");
    CHECK(adif::kpText(1.67) == "2-" && adif::kpText(2.0) == "2" && adif::kpText(2.33) == "2+" && adif::kpText(0.33) == "0+" &&
              adif::kpText(9) == "9" && adif::kpText(-1).empty(),
          "solar: Kp in thirds");
    const char *dgd = "#  Date        A     K-indices        A     K-indices        A     K-indices\n"
                      "2026 10 22    15  2 3 3 3 4 3 2 3    45  2 2 5 7 6 5 3 3    20   2.33  3.00  3.00  4.33  4.00  3.67  3.67  3.33\n"
                      "2026 10 23     7  1 1 1 2 3 2 3 1    21  2 1 4 5 5 3 3 2    11   1.67  1.67  1.67  2.33  2.67  2.67  4.33  1.67\n"
                      "2026 10 24    -1  1 1 1 1 2 1-1-1    -1  1 1 1 4 3 3-1-1     9   2.00  1.33  0.67  2.00  1.67  1.67 -1.00 -1.00\n";
    CHECK(adif::parseDailyIndices(dgd, w) && w.ap == 11 && w.apDate == "2026 10 23", "solar: the daily A, the last whole day's (%d, %s)", w.ap,
          w.apDate.c_str());
    std::string xr = R"([{"time_tag":"2026-10-24T18:42:00Z","satellite":18,"flux":3.7374374528553744e-07,"energy":"0.1-0.8nm"},)"
                     R"({"time_tag":"2026-10-24T18:43:00Z","satellite":18,"flux":9.2e-09,"energy":"0.05-0.4nm"}])";
    xr += std::string(2, '\0');
    CHECK(adif::parseXrays(xr, w) && std::fabs(w.xray - 3.7374374528553744e-07) < 1e-15 && w.xrayTime == "2026-10-24T18:42:00Z",
          "solar: the long X-ray band's last value, NULs after the file");
    CHECK(adif::flareClass(3.74e-7) == "B3.7" && adif::flareClass(2.3e-6) == "C2.3" && adif::flareClass(1.2e-3) == "X12.0" &&
              adif::flareClass(5e-9) == "A0.5" && adif::flareClass(0).empty(),
          "solar: flare classes (%s %s)", adif::flareClass(3.74e-7).c_str(), adif::flareClass(5e-9).c_str());
    CHECK(adif::parseNoaaScales(R"({"0":{"R":{"Scale":"0","Text":"none"},"S":{"Scale":"0","Text":"none"},"G":{"Scale":"1","Text":"minor"}},"1":{"R":{"Scale":null}}})", w) &&
              w.r == 0 && w.s == 0 && w.g == 1 && w.gText == "minor",
          "solar: the NOAA scales now");
    adif::SpaceWeather none;
    CHECK(!adif::parseSolarFlux("[]", none) && !adif::parsePlanetaryK("{}", none) && !adif::parseXrays("not json", none) &&
              !adif::parseDailyIndices("", none) && none.sfi < 0 && none.kp < 0 && none.ap < 0,
          "solar: broken files change nothing");
    std::string ov = R"({"Observation Time":"2026-10-24T18:33:00Z","Forecast Time":"2026-10-24T19:46:00Z","coordinates":[)";
    for (int lon = 0; lon < 360; ++lon)
        for (int lat = 60; lat < 64; ++lat)
            ov += (lon || lat > 60 ? "," : "") + std::string("[") + std::to_string(lon) + "," + std::to_string(lat) + ",40]";
    ov += "]}";
    adif::AuroraGrid g;
    CHECK(adif::parseOvation(ov, g) && g.at(-100, 61) == 40 && g.at(10, 50) == 0 && std::fabs(g.at(359.5, 61) - 40) < 1e-9 &&
              g.observed == "2026-10-24T18:33:00Z",
          "solar: the aurora grid, west longitudes and across 0");
}

static void testOutlines() {
    CHECK(potaRefShaped("US-1234") && potaRefShaped("VK-12345") && potaRefShaped("9A-0001") && !potaRefShaped("US-123") &&
              !potaRefShaped("us-1234") && !potaRefShaped("DE--0038") && !potaRefShaped("yes"),
          "POTA reference shapes");
    // Three segments of one square, out of order and one reversed, and a stray open one.
    std::vector<OutlineRing> segs = {{{0, 0}, {1, 0}}, {{1, 1}, {1, 0}}, {{1, 1}, {0, 1}, {0, 0}}, {{5, 5}, {6, 6}}};
    std::vector<OutlineRing> rings = joinRings(segs);
    CHECK(rings.size() == 1 && rings[0].size() == 5 && rings[0].front() == rings[0].back(), "way segments joined into a ring; the open one dropped");
    OutlineRing wiggly = {{0, 0}, {0.5, 0.00001}, {1, 0}, {1, 1}, {0, 1}, {0, 0}};
    OutlineRing simple = simplifyRing(wiggly, 0.001);
    CHECK(simple.size() == 5 && simple.front() == simple.back(), "a ring simplified, still closed (%zu points)", simple.size());

    std::vector<ParkOutline> got;
    std::string why;
    const char *overpass =
        "{\"version\":0.6,\"elements\":["
        "{\"type\":\"way\",\"id\":1,\"geometry\":[{\"lat\":0,\"lon\":0},{\"lat\":0,\"lon\":1},{\"lat\":1,\"lon\":1},{\"lat\":0,\"lon\":0}],"
        "\"tags\":{\"communication:amateur_radio:pota\":\"GB-5341\",\"name\":\"Warwick Wood\"}},"
        "{\"type\":\"way\",\"id\":2,\"geometry\":[{\"lat\":2,\"lon\":2},{\"lat\":2,\"lon\":3},{\"lat\":3,\"lon\":3},{\"lat\":2,\"lon\":2}],"
        "\"tags\":{\"communication:amateur_radio:pota\":\"GB-5341\"}},"
        "{\"type\":\"relation\",\"id\":3,\"members\":["
        "{\"type\":\"way\",\"ref\":10,\"role\":\"outer\",\"geometry\":[{\"lat\":10,\"lon\":10},{\"lat\":10,\"lon\":11}]},"
        "{\"type\":\"way\",\"ref\":11,\"role\":\"outer\",\"geometry\":[{\"lat\":11,\"lon\":11},{\"lat\":10,\"lon\":11}]},"
        "{\"type\":\"way\",\"ref\":12,\"role\":\"outer\",\"geometry\":[{\"lat\":11,\"lon\":11},{\"lat\":11,\"lon\":10},{\"lat\":10,\"lon\":10}]},"
        "{\"type\":\"node\",\"ref\":13,\"role\":\"label\",\"lat\":10.5,\"lon\":10.5}],"
        "\"tags\":{\"communication:amateur_radio:pota\":\"US-7977, CA-0448\",\"name\":\"Border Park\"}},"
        "{\"type\":\"way\",\"id\":4,\"geometry\":[],\"tags\":{\"communication:amateur_radio:pota\":\"yes\"}}]}";
    CHECK(overpassOutlines(overpass, &got, &why) && got.size() == 3 && got[0].ref == "CA-0448" && got[1].ref == "GB-5341" &&
              got[1].rings.size() == 2 && got[1].name == "Warwick Wood" && got[1].source == "OSM" && got[2].ref == "US-7977" &&
              got[2].rings.size() == 1 && inOutline(got[2], 10.5, 10.5) && !inOutline(got[2], 12, 12) && got[2].west == 10 && got[2].north == 11,
          "Overpass: a park's ways as one outline; a relation's members joined; two references; a bad one skipped (%s)", why.c_str());
    CHECK(!overpassOutlines("{\"remark\":\"runtime error\"}", &got, &why) && !why.empty() && !overpassOutlines("<html>busy</html>", &got, &why),
          "Overpass: an answer without elements refused");

    const char *geojson =
        "{\"type\":\"FeatureCollection\",\"features\":["
        "{\"type\":\"Feature\",\"properties\":{\"id\":\"LI-0001\",\"loc\":\"LI-BA\",\"name\":\"Aeulehaeg\"},"
        "\"geometry\":{\"type\":\"Polygon\",\"coordinates\":[[[9,47],[9.1,47],[9.1,47.1],[9,47]],[[9.02,47.01],[9.05,47.01],[9.05,47.04],[9.02,47.01]]]}},"
        "{\"type\":\"Feature\",\"properties\":{\"id\":\"LI-0002\"},\"geometry\":{\"type\":\"MultiPolygon\",\"coordinates\":"
        "[[[[8,46],[8.1,46],[8.1,46.1],[8,46]]],[[[8.2,46],[8.3,46],[8.3,46.1],[8.2,46]]]]}},"
        "{\"type\":\"Feature\",\"properties\":{\"id\":\"LI-0003\"},\"geometry\":{\"type\":\"MultiLineString\",\"coordinates\":[[[8,46],[8.1,46]]]}}]}";
    CHECK(geojsonOutlines(geojson, "pota-map.info", &got, &why) && got.size() == 2 && got[0].ref == "LI-0001" && got[0].rings.size() == 2 &&
              got[0].source == "pota-map.info" && !inOutline(got[0], 9.045, 47.02) && inOutline(got[0], 9.08, 47.01) && got[1].rings.size() == 2,
          "pota-map.info GeoJSON: polygons with holes and multipolygons; a trail skipped (%s)", why.c_str());

    const char *arcgis =
        "{\"geometryType\":\"esriGeometryPolygon\",\"features\":["
        "{\"attributes\":{\"Unit_Nm\":\"Beall Woods Land and Water Reserve\",\"Des_Tp\":\"SCA\"},\"geometry\":{\"rings\":[[[-87.84,38.36],[-87.82,38.36],[-87.82,38.38],[-87.84,38.36]]]}},"
        "{\"attributes\":{\"Unit_Nm\":\"Adeline Jay Geo-Karis Illinois Beach State Park\",\"Des_Tp\":\"SP\"},\"geometry\":{\"rings\":[[[-87.82,42.42],[-87.79,42.42],[-87.79,42.47],[-87.82,42.42]]]}},"
        "{\"attributes\":{\"Unit_Nm\":\"Adeline Jay Geo-Karis Illinois Beach State Park\",\"Des_Tp\":\"SP\"},\"geometry\":{\"rings\":[[[-87.81,42.48],[-87.80,42.48],[-87.80,42.50],[-87.81,42.48]]]}},"
        "{\"attributes\":{\"Unit_Nm\":\"Illinois Beach Nature Preserve\",\"Des_Tp\":\"SNP\"},\"geometry\":{\"rings\":[[[-87.82,42.42],[-87.80,42.42],[-87.80,42.44],[-87.82,42.42]]]}},"
        "{\"attributes\":{\"Unit_Nm\":\"Beall Woods State Park\",\"Des_Tp\":\"SP\"},\"geometry\":{\"rings\":[[[-90.0,40.0],[-89.9,40.0],[-89.9,40.1],[-90.0,40.0]]]}},"
        "{\"attributes\":{\"Unit_Nm\":\"Lincoln Park\",\"Des_Tp\":\"LP\"},\"geometry\":{\"rings\":[[[-89.66,39.82],[-89.64,39.82],[-89.64,39.84],[-89.66,39.82]]]}},"
        "{\"attributes\":{\"Unit_Nm\":\"Disconnected land along river south of Moraine Hills State Park\",\"Des_Tp\":\"SP\"},\"geometry\":{\"rings\":[[[-88.23,42.30],[-88.21,42.30],[-88.21,42.32],[-88.23,42.30]]]}}],"
        "\"exceededTransferLimit\":true}";
    std::vector<PadUnit> units;
    bool more = false;
    CHECK(arcgisUnits(arcgis, &units, &more, &why) && units.size() == 7 && more && units[1].designation == "SP" && units[0].rings.size() == 1,
          "PAD-US: an ArcGIS answer's units, and that more wait (%s)", why.c_str());
    CHECK(!arcgisUnits("{\"error\":{\"code\":400,\"message\":\"Invalid query\"}}", &units, &more, &why) && why == "PAD-US: Invalid query",
          "PAD-US: an error answer");
    arcgisUnits(arcgis, &units, &more, &why);

    CHECK(parkNameWords("Campbell's Island State Park") == std::vector<std::string>({"campbell", "island"}) &&
              parkNameWords("Beall Woods State Park") == std::vector<std::string>({"beall", "wood"}) &&
              parkNameWords("Iroquois County State Wildlife Area") == std::vector<std::string>({"iroquoi"}) &&
              parkNameWords("Fish & Wildlife Area").empty(),
          "a park's name as words to match, its designation dropped");
    CHECK(padUsWhere("il", {{"beall", "wood"}, {"campbell", "island"}, {}}) ==
              "State_Nm='IL' AND (UPPER(Unit_Nm) LIKE '%BEALL%WOOD%' OR UPPER(Unit_Nm) LIKE '%CAMPBE%ISLAND%')" &&
              padUsWhere("IL", {{"o'neil"}}) == "State_Nm='IL' AND (UPPER(Unit_Nm) LIKE '%O''NEIL%')",
          "the PAD-US query: each name's words in order, quotes doubled");

    // Illinois Beach: the state park (SP fits "State Park") beats the nature preserve inside it,
    // whose name is closer. Beall Woods: the reserve near POTA's place, not the namesake 200 km away.
    std::vector<ParkSite> sites = {{"US-0001", "Illinois Beach State Park", 42.43, -87.81},
                                   {"US-0002", "Beall Woods State Park", 38.37, -87.83},
                                   {"US-0003", "Nowhere State Park", 38.0, -88.0},
                                   {"US-8320", "Lincoln Tomb State Historic Site", 39.83, -89.65},
                                   {"US-1012", "Moraine Hills State Park", 42.31, -88.22}};
    std::vector<ParkOutline> matched = matchPadUnits(sites, units);
    CHECK(matched.size() == 2 && matched[0].ref == "US-0001" && matched[0].name == "Adeline Jay Geo-Karis Illinois Beach State Park" &&
              matched[0].rings.size() == 2 && matched[0].matched && matched[0].source == "PAD-US" && matched[1].ref == "US-0002" &&
              matched[1].name == "Beall Woods Land and Water Reserve",
          "PAD-US matched by name and place: the state park's parcels; the near reserve, not the far namesake; not Lincoln Park for "
          "Lincoln Tomb, nor the land south of Moraine Hills");

    std::vector<ParkOutline> all = got;
    all.insert(all.end(), matched.begin(), matched.end());
    std::vector<ParkOutline> back;
    std::string text = writeOutlines(all);
    CHECK(readOutlines(text, &back, &why) && back.size() == all.size() && back[0].ref == "LI-0001" && back[0].rings.size() == 2 &&
              std::fabs(back[0].rings[0][1].first - 9.1) < 1e-9 && back[2].matched && back[2].name == all[2].name &&
              !readOutlines("hello", &back, &why),
          "the outline cache written and read back (%s)", why.c_str());
}

// MARK: - The console's layouts

// The Operating view's layouts (adif_layout.h): the built-in ones, reading and writing, tidying, tabs, frames and regions,
// panels closed and reopened, migration from earlier versions' settings, your layouts, the windows' frames, and the versions.
static void testLayouts() {
    using namespace adif::layout;
    using Ids = std::vector<std::string>;
    // The built-in layouts: each sound, with its panels where its name says.
    const std::vector<const Preset *> four = {preset("map-focus"), preset("log-focus"), preset("spots-focus"), preset("all-in-one")};
    CHECK(presets().size() == 17 && offered() == four,
          "seventeen built-in layouts, four of them offered: Map Focus, Log Focus, Spots Focus and All-in-One (%zu, %zu)", presets().size(),
          offered().size());
    // Each offered one: its panels, and New QSO alone in the right-hand third at its full height, the same in each.
    const std::map<std::string, Ids> offeredShows = {{"map-focus", {kMap, kNewQso}},
                                                     {"log-focus", {kLogTable, kQsoDetails, kNewQso}},
                                                     {"spots-focus", {kMap, kSpots, kAids, kNewQso}},
                                                     {"all-in-one", {kMap, kLogTable, kSpots, kNewQso}}};
    for (const Preset *p : offered()) {
        const Node &c = p->arrangement.console;
        const bool qsoRight = c.kind == Node::Kind::Row && c.children.size() == 2 && c.children[1].kind == Node::Kind::Stack &&
                              c.children[1].panels == Ids{kNewQso} && std::fabs(c.children[1].share - 0.34) < 1e-9;
        CHECK(offeredShows.count(p->id) && shown(p->arrangement) == offeredShows.at(p->id) && qsoRight && *p->name && *p->description,
              "the %s layout: its panels, New QSO alone on the right at its full height, a name and a description", p->id.c_str());
    }
    // Each layout no longer offered, by its id, and the one its console opens in (the nearest panels); one still there is its own.
    const std::map<std::string, std::string> opensIn = {
        {"qso-log-spots", "all-in-one"}, {"qso-left", "all-in-one"}, {"log-qso-top", "all-in-one"}, {"map-details-right", "all-in-one"},
        {"spots-left", "spots-focus"}, {"qso-log", "log-focus"}, {"qso-spots-details", "spots-focus"}, {"activation", "map-focus"},
        {"logging", "map-focus"}, {"social", "map-focus"}, {"chasing", "spots-focus"}, {"contest", "log-focus"}, {"portable", "map-focus"},
        {"map-focus", "map-focus"}, {"log-focus", "log-focus"}, {"spots-focus", "spots-focus"}, {"all-in-one", "all-in-one"}};
    std::string wrong;
    for (const Preset &p : presets()) {
        const bool own = opensIn.count(p.id) && opensIn.at(p.id) == p.id;
        if (!opensIn.count(p.id) || successor(p.id) != opensIn.at(p.id) || own != (bool)*p.name)
            wrong += " " + p.id + ": " + successor(p.id);
    }
    CHECK(wrong.empty() && successor("nope").empty() && successor("").empty() && successor("mine:Evening").empty(),
          "each layout's successor, those no longer offered nameless; none for an id that is no built-in layout's (%s)", wrong.c_str());
    // The one window's views: Operating's layout is chosen, the others' never change; a kept copy of one gives its frames' sizes alone.
    CHECK(kViews.size() == 4 && !fixedIn(View::Operating) && shown(*fixedIn(View::WorldMap)) == Ids{kMap} &&
              shown(*fixedIn(View::Logbook)) == Ids{kLogTable} &&
              *fixedIn(View::Activation) == preset("activation")->arrangement && std::string(idOf(View::Activation)) == "activation",
          "the views: the Map alone, the Log Table alone, Activation its layout, the Operating view any");
    std::string unsound;
    for (View v : kViews) {
        if (!*nameOf(v) || !*idOf(v)) unsound += " nameless";
        const Arrangement *f = fixedIn(v);
        if (f && (!problems(*f).empty() || !inConsole(*f, mainPanel(v)))) unsound += std::string(" ") + idOf(v);
    }
    CHECK(unsound.empty(), "each view: a name, an id, and its panel for the keyboard in it (%s)", unsound.c_str());
    {
        const Arrangement &fixed = *fixedIn(View::Activation);
        Arrangement sized = setPane(showInWindow(fixed, kClocks, {1, 2, 300, 200}), kMap, "list", false);
        sized.console.children[0].share = 0.4, sized.console.children[1].share = 0.6;
        const Arrangement left = asLeft(fixed, &sized), less = closePanel(sized, kSpots);
        CHECK(left.console == sized.console && left.windows.empty() && left.panes.empty() && asLeft(fixed, &less) == fixed &&
                  asLeft(fixed, nullptr) == fixed && sameShape(fixed.console, sized.console) && !sameShape(fixed.console, less.console),
              "a view as it was left: its frames' sizes, and nothing else kept with them; as it comes with none, or with a panel closed");
    }
    CHECK(shown(preset("chasing")->arrangement) == (Ids{kMap, kSpots, kNewQso, kAids}) &&
              shown(preset("social")->arrangement) == (Ids{kMap, kNewQso, kAids, kQsoDetails}) &&
              shown(preset("portable")->arrangement) == (Ids{kNewQso, kAids, kMap, kLogTable}) && !inConsole(preset("contest")->arrangement, kAids),
          "Chasing: the Map over the spots, New QSO over the aids beside; Social: the Map, New QSO, the aids and QSO Details; Portable "
          "the aids under New QSO; Contest, which has none, no aids");
    for (const Preset &p : presets()) CHECK(problems(p.arrangement).empty(), "layout %s is sound", p.id.c_str());
    const Preset *act = preset("activation"), *qsoLog = preset("qso-log");
    CHECK(act && shown(act->arrangement) == (Ids{kNewQso, kQsoDetails, kStaticMap, kLogTable, kSpots}) &&
              act->arrangement.console.kind == Node::Kind::Row && std::fabs(act->arrangement.console.children[0].share - 0.34) < 1e-9,
          "Activation: New QSO a third on the left, then details and its map, the log, the spots");
    CHECK(qsoLog && shown(qsoLog->arrangement) == (Ids{kNewQso, kLogTable}) && qsoLog->arrangement.console.children.size() == 2,
          "QSO and log only: its empty places left out");
    CHECK(preset("logging") && shown(preset("logging")->arrangement) == (Ids{kMap, kLogTable, kNewQso}) && !preset("nope"),
          "Logging: the Map over the log, New QSO beside");

    // Written and read back exactly; another version, or something else, reads as nothing.
    Arrangement a = showInWindow(act->arrangement, kMap, {10, 20, 800, 600});
    a = setPane(a, kMap, "sidebar", false);
    a = showInConsole(a, kClocks, kStaticMap);
    std::string text = write(a), why;
    std::optional<Arrangement> back = read(text, &why);
    CHECK(back && *back == a, "an arrangement written and read back is the same (%s)", text.c_str());
    CHECK(!read("{\"v\":2,\"console\":{\"stack\":[]}}", &why) && why == "another version", "another version reads as nothing (%s)", why.c_str());
    CHECK(!read("not json") && !read("{\"v\":1,\"console\":{\"stack\":[1]}}") && !read("{\"v\":1,\"console\":{\"row\":[],\"stack\":[]}}") &&
              !read("{\"v\":1,\"console\":{\"stack\":[],\"share\":2}}"),
          "broken arrangements read as nothing");
    std::optional<Arrangement> stray =
            read("{\"v\":1,\"console\":{\"row\":[{\"stack\":[\"newqso\",\"gone\"]},{\"stack\":[\"newqso\"]}]},\"windows\":{\"newqso\":{}}}");
    CHECK(stray && shown(*stray) == (Ids{kNewQso}) && stray->console.kind == Node::Kind::Stack,
          "read tidied: an unknown panel and a repeated one dropped");

    // Map Appearance's id (kMapAppearance) is reserved: Map Display is a Settings page, not a panel, so a layout of version 1 that
    // names it reads without it, everything else as it was, and nothing of it is written back.
    {
        const std::vector<std::string> &known = knownPanels();
        CHECK(known.size() == 11 && std::find(known.begin(), known.end(), kMapAppearance) == known.end(),
              "the layouts' %zu panels: mapstyle none of them", known.size());
        // A tab: its stack keeps the others, the one in front kept there, else the first.
        const std::string tabJson = R"({"v":1,"console":{"row":[{"stack":["newqso","mapstyle"],"front":1,"share":0.5},)"
                                    R"({"stack":["mapstyle","logtable","clocks"],"front":2,"share":0.5}]}})";
        std::optional<Arrangement> tabbed = read(tabJson);
        CHECK(tabbed && tabbed->console.children.size() == 2 && tabbed->console.children[0].panels == (Ids{kNewQso}) &&
                  tabbed->console.children[0].front == 0 && tabbed->console.children[1].panels == (Ids{kLogTable, kClocks}) &&
                  tabbed->console.children[1].front == 1 && tabbed->console.children[0].share == 0.5 && problems(*tabbed).empty(),
              "mapstyle as a tab read: the others in its stack, the one in front kept, else the first (%s)",
              tabbed ? write(*tabbed).c_str() : "unread");
        // A frame of its own, in a row and in a column: gone, the column left with one child that child, the shares summing to 1.
        const std::string frameJson = R"({"v":1,"console":{"row":[{"stack":["newqso"],"share":0.25},{"stack":["mapstyle"],"share":0.25},)"
                                      R"({"column":[{"stack":["mapstyle"],"share":0.5},{"stack":["clocks"],"share":0.5}],"share":0.5}]}})";
        std::optional<Arrangement> framed = read(frameJson);
        CHECK(framed && framed->console.kind == Node::Kind::Row && framed->console.children.size() == 2 &&
                  framed->console.children[0].panels == (Ids{kNewQso}) && framed->console.children[1].panels == (Ids{kClocks}) &&
                  std::fabs(framed->console.children[0].share - 1.0 / 3) < 1e-9 && std::fabs(framed->console.children[1].share - 2.0 / 3) < 1e-9 &&
                  problems(*framed).empty(),
              "mapstyle in frames of its own read: a row of New QSO and Clocks, their shares a third and two (%s)",
              framed ? write(*framed).c_str() : "unread");
        // The whole console: an empty one. A window and a closed place of its own: dropped. Another panel's place beside it or next to
        // it: kept, and that panel opens again at the end of the top row.
        std::optional<Arrangement> alone = read(R"({"v":1,"console":{"stack":["mapstyle"]}})");
        CHECK(alone && shown(*alone).empty() && alone->console.kind == Node::Kind::Stack && problems(*alone).empty(),
              "mapstyle as the whole console read: an empty console (%s)", alone ? write(*alone).c_str() : "unread");
        std::optional<Arrangement> placed =
            read(R"({"v":1,"console":{"row":[{"stack":["newqso"]},{"stack":["logtable"]}]},"windows":{"mapstyle":{"x":10,"y":20,"w":340,"h":640}},)"
                 R"("closed":{"mapstyle":{"tab":"newqso","at":1},"clocks":{"tab":"mapstyle","at":1},)"
                 R"("aids":{"next":["mapstyle"],"split":"row","before":false,"share":0.4}}})");
        CHECK(placed && placed->windows.empty() && placed->closed.size() == 2 && !placed->closed.count(kMapAppearance) &&
                  placed->closed.count(kClocks) && placed->closed.count(kAids) && problems(*placed).empty(),
              "mapstyle's window and closed place read: dropped, the places beside it kept (%s)", placed ? write(*placed).c_str() : "unread");
        Arrangement clocksBack = placed ? reopenPanel(*placed, kClocks) : Arrangement();
        Arrangement aidsBack = placed ? reopenPanel(*placed, kAids) : Arrangement();
        CHECK(shown(clocksBack) == (Ids{kNewQso, kLogTable, kClocks}) && clocksBack.console.children.size() == 3 && problems(clocksBack).empty() &&
                  shown(aidsBack) == (Ids{kNewQso, kLogTable, kAids}) && aidsBack.console.children.size() == 3 && problems(aidsBack).empty(),
              "a panel whose place was beside mapstyle, or next to it, opens again at the end of the top row (%s; %s)", write(clocksBack).c_str(),
              write(aidsBack).c_str());
        // Your layouts and the layouts as adjusted read so too. Written again, no layout has it as a panel; another panel's closed place
        // still names it as its neighbour (tidy keeps a place by its own panel), and that panel reopens at the end of the top row, as above.
        std::vector<Named> yours = readNamed(R"({"v":1,"layouts":[{"name":"Old","layout":)" + tabJson + "}]}");
        std::map<std::string, Arrangement> adjustedOld = readAdjusted(R"({"v":1,"adjusted":{"logging":)" + frameJson + "}}");
        CHECK(tabbed && framed && yours.size() == 1 && yours[0].arrangement == *tabbed && adjustedOld.size() == 1 &&
                  adjustedOld["logging"] == *framed,
              "a layout of yours and an adjusted one naming mapstyle read the same way");
        CHECK(placed && writeNamed(yours).find("mapstyle") == std::string::npos && writeAdjusted(adjustedOld).find("mapstyle") == std::string::npos &&
                  read(write(*placed)) == placed,
              "written again, mapstyle no panel of a layout; only as another closed place's neighbour (%s)",
              placed ? write(*placed).c_str() : "unread");
    }

    // Tidy: unknown and repeated panels out, empty stacks and one-child splits gone, a row in a row merged, shares summing to 1.
    Arrangement messy;
    messy.console = row({stack({kNewQso, "bogus"}, 0.5), row({stack({kNewQso}, 0.5), stack({kLogTable}, 0.5)}, 0.5), column({stack({kSpots})}, 0)});
    Arrangement t = tidy(messy);
    CHECK(problems(t).empty() && shown(t) == (Ids{kNewQso, kLogTable, kSpots}) && t.console.kind == Node::Kind::Row &&
              t.console.children.size() == 3 && t.console.children[0].share == 0,
          "tidy: a sound row of three, shares dropped where a sibling had none");
    Arrangement shares;
    shares.console = row({stack({kNewQso}, 0.5), row({stack({kLogTable}, 0.5), stack({kSpots}, 0.5)}, 0.5)});
    shares = tidy(shares);
    CHECK(shares.console.children.size() == 3 && std::fabs(shares.console.children[1].share - 0.25) < 1e-9,
          "a row in a row: its shares scaled into the outer one");

    // Tabs: beside a panel, to the front, to another stack; panels appended; windows; swaps.
    Arrangement b = showInConsole(qsoLog->arrangement, kClocks, kNewQso);
    const Node &first = b.console.children[0];
    CHECK(first.panels == (Ids{kNewQso, kClocks}) && first.front == 1 && problems(b).empty(), "Clocks a tab beside New QSO, in front");
    b = bringToFront(b, kNewQso);
    CHECK(b.console.children[0].front == 0, "New QSO back in front");
    b = moveToTab(b, kClocks, kLogTable);
    CHECK(b.console.children[0].panels == (Ids{kNewQso}) && b.console.children[1].panels == (Ids{kLogTable, kClocks}) &&
              b.console.children[1].front == 1,
          "Clocks moved to the log's stack");
    b = showInConsole(b, kSpots);
    CHECK(shown(b).back() == kSpots && b.console.children.size() == 3, "a panel shown without a neighbour: a stack of its own at the end of the row");
    b = showInWindow(b, kSpots, {});
    CHECK(!inConsole(b, kSpots) && b.windows.count(kSpots) && shows(b, kSpots), "the spots to a window of their own");
    b = showInConsole(b, kSpots, kLogTable);
    CHECK(inConsole(b, kSpots) && b.windows.empty(), "and back, as a tab beside the log");
    b = swap(b, kNewQso, kLogTable);
    CHECK(b.console.children[0].panels == (Ids{kLogTable}) && b.console.children[1].panels[0] == kNewQso, "New QSO and the log trade places");
    Arrangement w = showInWindow(b, kMap, {1, 2, 3, 4});
    w = swap(w, kMap, kLogTable);
    CHECK(w.windows.count(kLogTable) && w.windows[kLogTable] == (Frame{1, 2, 3, 4}) && inConsole(w, kMap),
          "a window and a console tab trade places, the frame staying");
    for (const std::string &p : shown(b)) b = hide(b, p);
    CHECK(shown(b).empty() && problems(b).empty() && b.console.kind == Node::Kind::Stack, "every panel hidden: an empty console");

    // A panel closed goes back to its place: each of Activation's (a frame of its own in a row or
    // a column, with its share; the split it was in made again where that had gone); a tab beside
    // the panel before it; at the end of the top row when its neighbours have gone too.
    for (const std::string &p : shown(act->arrangement)) {
        std::optional<Place> at = placeOf(act->arrangement, p);
        Arrangement back = at ? showAt(hide(act->arrangement, p), p, *at) : Arrangement();
        CHECK(at && !at->tab && back == act->arrangement, "Activation: %s closed and opened again, back in its place (%s)", p.c_str(),
              write(back).c_str());
    }
    {
        Arrangement tabs = showInConsole(act->arrangement, kClocks, kLogTable);
        std::optional<Place> tab = placeOf(tabs, kClocks);
        CHECK(tab && tab->tab && tab->beside == kLogTable && showAt(hide(tabs, kClocks), kClocks, *tab) == tabs,
              "a tab: back beside the log, in front");
        std::optional<Place> details = placeOf(act->arrangement, kQsoDetails);
        Arrangement gone = hide(hide(act->arrangement, kQsoDetails), kStaticMap);
        Arrangement again = details ? showAt(gone, kQsoDetails, *details) : gone;
        CHECK(details && shown(again).back() == kQsoDetails && problems(again).empty(),
              "its neighbour closed too: at the end of the top row (%s)", write(again).c_str());
        Arrangement solo;
        solo.console = stack({kMap});
        CHECK(!placeOf(solo, kMap) && !placeOf(showInWindow(act->arrangement, kMap), kMap) && !placeOf(act->arrangement, kMap),
              "no place for the console's only panel, or one not in it");
    }

    // Closed panels keep their places in the arrangement, written and read back with it.
    {
        Arrangement c = closePanel(closePanel(act->arrangement, kLogTable), kQsoDetails);
        std::optional<Arrangement> r = read(write(c));
        CHECK(r && *r == c && c.closed.size() == 2 && !shows(c, kLogTable) && problems(c).empty(), "closed places kept, written and read back (%s)",
              write(c).c_str());
        CHECK(reopenPanel(reopenPanel(c, kLogTable), kQsoDetails) == act->arrangement, "both opened again: Activation as it was");
        CHECK(reopenPanel(c, kClocks) == showInConsole(c, kClocks) && showInConsole(c, kLogTable).closed.count(kLogTable) == 0,
              "a panel with no place: at the end of the top row; one shown another way: its place forgotten");
        CHECK(read("{\"v\":1,\"console\":{\"stack\":[\"map\"]},\"closed\":{\"logtable\":{\"split\":\"diagonal\"},\"spots\":{\"tab\":\"map\",\"at\":0}}}")
                      ->closed.size() == 1,
              "a closed place that can't be read is left out, not the rest");
    }

    // Regions: a frame's region split in two; frames moved beside another or to the console's edge;
    // a split's frames side by side or one above the other.
    {
        Arrangement r = splitBeside(qsoLog->arrangement, kMap, kLogTable, Side::Top);
        const Node &right = r.console.children[1];
        CHECK(r.console.kind == Node::Kind::Row && right.kind == Node::Kind::Column && right.children.size() == 2 &&
                  right.children[0].panels == (Ids{kMap}) &&
                  right.children[1].panels == (Ids{kLogTable}) && std::fabs(right.children[0].share - 0.5) < 1e-9 && problems(r).empty(),
              "Split Down above the log: its region in two halves, the Map on top (%s)", write(r).c_str());
        r = splitBeside(r, kSpots, kNewQso, Side::Right);
        CHECK(shown(r) == (Ids{kNewQso, kSpots, kMap, kLogTable}) && r.console.children.size() == 3 && problems(r).empty(),
              "Split Right in a row: one more frame in that row");
        r = moveFrame(r, kNewQso, "", Side::Bottom, 0.3);
        CHECK(r.console.kind == Node::Kind::Column && r.console.children.back().panels == (Ids{kNewQso}) &&
                  std::fabs(r.console.children.back().share - 0.3) < 1e-9 && problems(r).empty(),
              "New QSO moved to the bottom edge: the whole width, at 0.3 (%s)", write(r).c_str());
        CHECK(splitOf(r, kMap) == Node::Kind::Column && splitOf(r, kSpots) == Node::Kind::Row && splitOf(r, kNewQso) == Node::Kind::Column,
              "the split each frame is in");
        r = alignSplit(r, kMap, Node::Kind::Row);
        CHECK(r.console.children[0].kind == Node::Kind::Row && r.console.children[0].children.size() == 3 &&
                  shown(r) == (Ids{kSpots, kMap, kLogTable, kNewQso}) && problems(r).empty(),
              "the Map and the log side by side: in the row with the spots (%s)", write(r).c_str());
        r = moveFrame(r, kSpots, kLogTable, Side::Bottom);
        CHECK(splitOf(r, kSpots) == Node::Kind::Column && shown(r) == (Ids{kMap, kLogTable, kSpots, kNewQso}) && problems(r).empty(),
              "the spots' frame moved below the log (%s)", write(r).c_str());
        Arrangement tabbed = moveToTab(r, kSpots, kMap);
        Arrangement out = splitBeside(tabbed, kSpots, kMap, Side::Left);
        CHECK(splitOf(out, kSpots) == Node::Kind::Row && placeOf(tabbed, kSpots)->tab && placeOf(out, kMap) && !placeOf(out, kMap)->tab &&
                  problems(out).empty(),
              "a tab split out to the left of its own frame");
        Arrangement solo;
        solo.console = stack({kMap});
        CHECK(moveFrame(solo, kMap, "", Side::Left) == solo && moveFrame(r, kMap, kMap, Side::Left) == r &&
                  splitBeside(r, kMap, kMap, Side::Top) == r,
              "nothing to move beside itself, or in a console of one frame");
    }

    // The layouts as adjusted: written and read back; what can't be read left out.
    {
        std::map<std::string, Arrangement> adjusted = {{"logging", closePanel(preset("logging")->arrangement, kLogTable)},
                                                       {"mine:Evening on 40m", act->arrangement}};
        CHECK(readAdjusted(writeAdjusted(adjusted)) == adjusted, "adjusted layouts written and read back (%s)", writeAdjusted(adjusted).c_str());
        CHECK(readAdjusted("{\"v\":1,\"adjusted\":{\"x\":{\"v\":2},\"y\":{\"v\":1,\"console\":{\"stack\":[\"map\"]}}}}").size() == 1 &&
                  readAdjusted("nope").empty() && readAdjusted("{\"v\":2,\"adjusted\":{}}").empty(),
              "an adjusted layout that can't be read is left out, not the rest");
    }

    // A row with shares keeps them summing to 1 when a panel joins it.
    Arrangement two;
    two.console = row({stack({kNewQso}, 0.4), stack({kLogTable}, 0.6)});
    two = showInConsole(tidy(two), kSpots);
    double sum = 0;
    for (const Node &c : two.console.children) sum += c.share;
    CHECK(two.console.children.size() == 3 && std::fabs(sum - 1) < 1e-9 && std::fabs(two.console.children[2].share - 1.0 / 3) < 1e-9,
          "a joining panel takes its share");

    // Panes: shown unless hidden.
    CHECK(paneShown(b, kMap, "sidebar") && !paneShown(setPane(b, kMap, "sidebar", false), kMap, "sidebar"), "panes: shown at first, hidden when set");

    // Migration from the console's and the Map's settings.
    std::map<std::string, std::string> ini;
    Getter get = [&](const std::string &k) {
        auto it = ini.find(k);
        return it == ini.end() ? std::string() : it->second;
    };
    CHECK(migrate(get) == presets()[0].arrangement, "nothing saved: the first layout");
    // layoutPreset, the index earlier versions kept before arrangements, names one of the nine standard layouts, the same one for
    // migrate and for the console.
    const size_t indexed = 9;
    CHECK(presets()[indexed - 1].id == "logging" && presets()[indexed].id == "social",
          "the nine layouts an index names, then the rest (%s, %s)", presets()[indexed - 1].id.c_str(), presets()[indexed].id.c_str());
    for (int i : {-3, 0, 5, 8, 9, 10, 12, 99}) {
        ini["layoutPreset"] = std::to_string(i);
        const Preset &p = standardPreset(i);
        CHECK(migrate(get) == p.arrangement && &p < &presets()[indexed] && (i < 0 || i > 8 || &p == &presets()[(size_t)i]),
              "layoutPreset %d: migrate builds the standard layout the console has in force (%s)", i, p.id.c_str());
    }
    ini["layoutPreset"] = "7";
    CHECK(migrate(get) == act->arrangement, "the activation layout");
    ini["layoutItemsV3"] = "3,6,5,2,1";
    CHECK(shows(migrate(get), kMap) && !shows(migrate(get), kSpots), "the places as they were left: the Map where the spots were");
    ini["layoutItemsV3"] = "3,3,5,2,4";
    CHECK(migrate(get) == act->arrangement, "places saved with a panel twice: ignored");
    ini["mapSidebar"] = "0", ini["mapList"] = "1";
    Arrangement m = migrate(get);
    CHECK(!paneShown(m, kMap, "sidebar") && paneShown(m, kMap, "list") && paneShown(m, kMap, "selected"), "the Map's panes as they were left");
    {  // Each of the nine presets, and places naming each panel of layoutItemsV3 (0 none to 6 QSO Details), read exactly as pinned
       // here. Map Appearance's reserved id changes none of them: layoutItemsV3 has its own numbers, none of them Map Appearance.
        struct Legacy {
            const char *preset, *items, *json;
        };
        static const Legacy kLegacy[] = {
            {"0", "", R"({"v":1,"console":{"row":[{"column":[{"stack":["newqso"]},{"stack":["logtable"]}]},{"column":[{"stack":["spots"]},)"
                      R"({"row":[{"stack":["contactmap"]},{"stack":["qsodetails"]}]}]}]},"windows":{},"panes":{}})"},
            {"1", "", R"({"v":1,"console":{"row":[{"stack":["newqso"]},{"column":[{"stack":["logtable"]},{"row":[{"stack":["spots"]},)"
                      R"({"stack":["contactmap"]},{"stack":["qsodetails"]}]}]}]},"windows":{},"panes":{}})"},
            {"2", "", R"({"v":1,"console":{"column":[{"row":[{"stack":["logtable"]},{"stack":["newqso"]}]},{"row":[{"stack":["spots"]},)"
                      R"({"stack":["contactmap"]},{"stack":["qsodetails"]}]}]},"windows":{},"panes":{}})"},
            {"3", "", R"({"v":1,"console":{"row":[{"column":[{"stack":["newqso"]},{"stack":["logtable"]}]},{"column":[{"stack":["spots"]},)"
                      R"({"row":[{"stack":["contactmap"]},{"stack":["qsodetails"]}]}]}]},"windows":{},"panes":{}})"},
            {"4", "", R"({"v":1,"console":{"row":[{"stack":["spots"]},{"column":[{"stack":["newqso"]},{"row":[{"stack":["logtable"]},)"
                      R"({"stack":["contactmap"]},{"stack":["qsodetails"]}]}]}]},"windows":{},"panes":{}})"},
            {"5", "", R"({"v":1,"console":{"row":[{"stack":["newqso"]},{"stack":["logtable"]}]},"windows":{},"panes":{}})"},
            {"6", "", R"({"v":1,"console":{"row":[{"stack":["newqso"]},{"stack":["spots"]},{"stack":["qsodetails"]}]},"windows":{},"panes":{}})"},
            {"7", "", R"({"v":1,"console":{"row":[{"stack":["newqso"],"share":0.34},{"column":[{"row":[{"stack":["qsodetails"],"share":0.6},)"
                      R"({"stack":["contactmap"],"share":0.4}],"share":0.29},{"stack":["logtable"],"share":0.27},{"stack":["spots"],"share":0.44}],)"
                      R"("share":0.66}]},"windows":{},"panes":{}})"},
            {"8", "", R"({"v":1,"console":{"row":[{"column":[{"stack":["map"]},{"stack":["logtable"]}]},{"stack":["newqso"]}]},"windows":{},)"
                      R"("panes":{}})"},
            {"0", "6,5,4,3,2", R"({"v":1,"console":{"row":[{"column":[{"stack":["qsodetails"]},{"stack":["contactmap"]}]},)"
                               R"({"column":[{"stack":["spots"]},{"row":[{"stack":["newqso"]},{"stack":["logtable"]}]}]}]},"windows":{},"panes":{}})"},
            {"0", "1,0,2,0,3", R"({"v":1,"console":{"row":[{"stack":["map"]},{"column":[{"stack":["logtable"]},{"stack":["newqso"]}]}]},)"
                               R"("windows":{},"panes":{}})"},
        };
        std::string bad;
        for (const Legacy &l : kLegacy) {
            std::map<std::string, std::string> old = {{"layoutPreset", l.preset}, {"layoutItemsV3", l.items}};
            std::string got = write(migrate([&](const std::string &k) { return old.count(k) ? old[k] : std::string(); }));
            if (got != l.json) bad += std::string(" ") + l.preset + "/" + l.items + ": " + got;
        }
        CHECK(bad.empty(), "the console's settings from before layouts: each preset and place as before;%s", bad.c_str());
    }

    // Your own layouts: names cleaned, kept in order, one per name (letter case ignored), written and read back.
    CHECK(cleanName("  Evening\non 40m  ") == "Evening on 40m" && cleanName("   ").empty() && cleanName(std::string(70, 'x')).size() == 60 &&
              cleanName(std::string(59, 'x') + "\xC3\xA9\xC3\xA9") == std::string(59, 'x') + "\xC3\xA9",
          "layout names: one line, trimmed, at most 60 whole characters");
    std::vector<Named> mine = saveNamed({}, "Evening", act->arrangement);
    mine = saveNamed(mine, "Contest weekend", preset("qso-log")->arrangement);
    mine = saveNamed(mine, "evening", setPane(preset("logging")->arrangement, kMap, "list", false));
    mine = saveNamed(mine, "  ", act->arrangement);
    CHECK(mine.size() == 2 && mine[0].name == "evening" && mine[0].arrangement == setPane(preset("logging")->arrangement, kMap, "list", false) &&
              mine[1].name == "Contest weekend" && findNamed(mine, "CONTEST WEEKEND") == &mine[1] && !findNamed(mine, "Morning"),
          "your layouts: saved again under the same name in its place, a blank name ignored");
    std::vector<Named> again = readNamed(writeNamed(mine));
    CHECK(again.size() == 2 && again[0].name == mine[0].name && again[0].arrangement == mine[0].arrangement &&
              again[1].arrangement == mine[1].arrangement,
          "your layouts written and read back: the same (%s)", writeNamed(mine).c_str());
    std::vector<Named> partly = readNamed("{\"v\":1,\"layouts\":[{\"name\":\"Bad\",\"layout\":{\"v\":9}},{\"name\":\"Good\",\"layout\":" +
                                          write(preset("qso-log")->arrangement) + "},{\"layout\":{}},{\"name\":\"good\",\"layout\":" +
                                          write(act->arrangement) + "}]}");
    CHECK(partly.size() == 1 && partly[0].name == "Good" && partly[0].arrangement == preset("qso-log")->arrangement && readNamed("[1]").empty() &&
              readNamed("{\"v\":2,\"layouts\":[]}").empty(),
          "your layouts read: an entry not sound left out, a name twice kept once; another version is none");
    // The windows' frames. A panel's own window, kept with the layout wherever the panel is: in the console, closed from it (its place
    // kept), or never there; none of it read as a panel shown.
    {
        Arrangement logging = closePanel(preset("logging")->arrangement, kLogTable);  // the Map and New QSO; the Log Table's place kept
        Arrangement k = keepFrame(keepFrame(keepFrame(logging, kMap, {5, 6, 1200, 800}), kLogTable, {-900, 40.5, 980, 560}), kClocks,
                                  {1, 2, 460, 150});
        Arrangement without = k;
        without.frames.clear();
        CHECK(without == logging && k != logging && shown(k) == shown(logging) && !shows(k, kClocks) && k.closed.count(kLogTable) &&
                  inConsole(k, kMap) && problems(k).empty() && tidy(k) == k,
              "a panel's own window's frame kept: only the frame changes (no panel shown or moved, the Log Table's place in the console kept)");
        CHECK(frameOf(k, kMap) == (Frame{5, 6, 1200, 800}) && frameOf(k, kLogTable) == (Frame{-900, 40.5, 980, 560}) && !frameOf(k, kSpots) &&
                  !frameOf(logging, kMap),
              "each panel's own frame, nothing for one that has none");
        // A layout that shows a panel in a window of its own has its frame there, and it is the one read and kept.
        Arrangement own = keepFrame(showInWindow(logging, kClocks), kClocks, {7, 8, 300, 200});
        CHECK(own.frames.empty() && own.windows[kClocks] == (Frame{7, 8, 300, 200}) && frameOf(own, kClocks) == (Frame{7, 8, 300, 200}) &&
                  !frameOf(showInWindow(logging, kClocks), kClocks),
              "a panel the layout shows in a window of its own: its frame is the window's there; all 0, none");
        CHECK(keepFrame(k, kMap, {1, 2, 0, 5}) == k && keepFrame(k, kMap, {NAN, 2, 3, 5}) == k && keepFrame(k, kMap, {1e9, 2, 3, 5}) == k,
              "what isn't a window's frame isn't kept");
        // Through the panels' changes and back from its text.
        Arrangement moved = moveToTab(closePanel(reopenPanel(k, kLogTable), kMap), kLogTable, kNewQso);
        CHECK(moved.frames == k.frames, "a panel closed, opened again and moved to a tab: every window's frame as it was");
        const std::string text = write(k), plain = write(logging);
        const std::string member = R"(,"frames":{"clocks":{"x":1,"y":2,"w":460,"h":150},"logtable":{"x":-900,"y":40.5,"w":980,"h":560},)"
                                   R"("map":{"x":5,"y":6,"w":1200,"h":800}}})";
        CHECK(text == plain.substr(0, plain.size() - 1) + member && plain.find("frames") == std::string::npos && read(text) == k &&
                  read(plain) == logging,
              "written as a member of version 1 after what earlier builds wrote, byte for byte; none kept, none written; an old file reads (%s)",
              text.c_str());
        // As an earlier build reads it: the member is one it doesn't know, which version 1's reader ignores (as this build one it doesn't).
        std::string later = text;
        later.replace(later.find("\"frames\""), 8, "\"later1\"");
        CHECK(read(later) == logging && savedAs(later) == Saved::readable, "a member a build doesn't know is ignored, the layout read whole");
        // A frame that can't be read left out, not the layout.
        std::optional<Arrangement> bent = read(plain.substr(0, plain.size() - 1) +
                                               R"(,"frames":{"map":{"x":"a","y":6,"w":0,"h":800},"gone":{"x":1,"y":2,"w":3,"h":4},"spots":7,"clocks":{"x":1,"y":2,"w":3,"h":4}}})");
        std::optional<Arrangement> list = read(plain.substr(0, plain.size() - 1) + R"(,"frames":[1,2]})");
        CHECK(bent && bent->frames.size() == 1 && bent->frames.count(kClocks) && list == logging,
              "a frame with no size, of no panel, or not an object left out; a member of another shape read as none");
        // In the layouts' lists.
        std::map<std::string, Arrangement> two = {{"logging", k}, {"contest", keepFrame(preset("contest")->arrangement, kClocks, {9, 9, 9, 9})}};
        CHECK(readAdjusted(writeAdjusted(two)) == two && readNamed(writeNamed({{"Evening", k}}))[0].arrangement == k,
              "each layout's own frames, in the adjusted layouts and in yours");
    }
    // The tool windows' frames: by each window's identifier, once for every layout.
    {
        std::map<std::string, Frame> tools = {{"checklog.window", {100, 200, 960, 580}}, {"upload.clublog.window", {-1200, 40, 860, 560}},
                                              {"upload.qrz.window", {30, 20.5, 700, 420}}};
        const std::string text = writeFrames(tools);
        CHECK(text == R"({"v":1,"frames":{"checklog.window":{"x":100,"y":200,"w":960,"h":580},"upload.clublog.window":{"x":-1200,"y":40,"w":860,"h":560},)"
                      R"("upload.qrz.window":{"x":30,"y":20.5,"w":700,"h":420}}})" &&
                  readFrames(text) == tools,
              "the tool windows' frames written and read: two of a family's apart (%s)", text.c_str());
        CHECK(readFrames("").empty() && readFrames("nonsense").empty() && readFrames(R"({"v":2,"frames":{"a":{"x":1,"y":1,"w":1,"h":1}}})").empty() &&
                  readFrames(R"({"v":1})").empty() &&
                  readFrames(R"({"v":1,"frames":{"a":{"x":1,"y":1,"w":0,"h":1},"later.window":{"x":1,"y":1,"w":2,"h":1}}})").size() == 1,
              "nothing from another version or what isn't JSON; a window this build doesn't know keeps its frame, one with no size is left out");
    }
    // A kept frame on the screens there are: 1512 × 982 with its menu bar (33) and Dock (70), a second to its right, 1920 × 1080, with a menu bar.
    {
        const Frame laptop{0, 70, 1512, 879}, second{1512, 0, 1920, 1050};
        const std::vector<Frame> both = {laptop, second}, alone = {laptop};
        const Frame onSecond{1700, 300, 960, 580}, across{1300, 200, 600, 400};
        CHECK(fitted(onSecond, 520, 320, both) == onSecond && fitted(across, 520, 320, both) == across &&
                  fitted({100, 100, 700, 400}, 520, 320, alone) == (Frame{100, 100, 700, 400}),
              "a window all in sight comes back as it was, on either screen or across the two");
        Frame back = fitted(onSecond, 520, 320, alone);
        CHECK(back == (Frame{552, 300, 960, 580}), "its screen gone: wholly on the main one, its size kept (%g %g %g %g)", back.x, back.y, back.w,
              back.h);
        Frame off = fitted({9000, -4000, 300, 200}, 520, 320, both);
        CHECK(off == (Frame{992, 70, 520, 320}), "off every screen, smaller than its least: on the main one, at least its least size (%g %g %g %g)",
              off.x, off.y, off.w, off.h);
        Frame under = fitted({200, 10, 700, 400}, 520, 320, alone), over = fitted({200, 700, 700, 270}, 520, 250, alone);
        CHECK(under == (Frame{200, 70, 700, 400}) && over == (Frame{200, 679, 700, 270}), "never under the Dock, nor under the menu bar (%g, %g)",
              under.y, over.y + over.h);
        CHECK(fitted({1600, 100, 1900, 1040}, 520, 320, alone) == (Frame{0, 70, 1512, 879}), "larger than the screen left: all of its visible part");
        Frame least = fitted({100, 500, 300, 200}, 520, 320, alone);
        CHECK(least == (Frame{100, 380, 520, 320}), "made its least size, its top where it was (%g %g)", least.y, least.h);
        Frame huge = fitted({50, 60, 1600, 1000}, 1600, 1000, alone);
        CHECK(huge == (Frame{0, -51, 1600, 1000}), "a least size larger than the screen: kept, the title bar and the left edge in sight (%g %g)",
              huge.x, huge.y);
        CHECK(fitted({1400, 100, 900, 400}, 520, 320, both) == (Frame{1400, 100, 900, 400}) &&
                  fitted({1400, 20, 900, 400}, 520, 320, both) == (Frame{1512, 20, 900, 400}),
              "partly under the first screen's Dock: wholly on the screen it is on most");
        CHECK(fitted({1, 2, 3, 4}, 10, 10, {}) == (Frame{1, -4, 10, 10}), "no screen: only its least size");
    }
    CHECK(removeNamed(mine, "EVENING").size() == 1 && removeNamed(mine, "nope").size() == 2, "your layouts: one removed by name");

    // The versions: reading looks at "v" first, brings an earlier version up to the current one by its migrations,
    // and reads nothing of another version, which the plugin keeps as it is (keep) when it saves.
    {
        using adif::json::Value;
        // Version 1's text as this build writes it, pinned here: read and written back byte for byte.
        const std::string v1 = R"({"v":1,"console":{"row":[{"stack":["newqso"],"share":0.34},{"column":[{"row":[{"stack":["qsodetails"],"share":0.6},)"
                               R"({"stack":["contactmap","clocks"],"front":1,"share":0.4}],"share":0.5178571429},{"stack":["logtable"],"share":0.4821428571}],)"
                               R"("share":0.66}]},"windows":{"map":{"x":10,"y":20,"w":800,"h":600}},"panes":{"map":{"sidebar":false}},)"
                               R"("closed":{"spots":{"next":["logtable"],"split":"column","before":false,"share":0.44}}})";
        Arrangement built = closePanel(showInConsole(setPane(showInWindow(act->arrangement, kMap, {10, 20, 800, 600}), kMap, "sidebar", false),
                                                     kClocks, kStaticMap),
                                       kSpots);
        std::optional<Arrangement> one = read(v1);
        CHECK(kVersion == 1 && versions().current == 1 && versions().migrations.empty() && write(built) == v1 && one && *one == built &&
                  write(*one) == v1 && savedAs(v1) == Saved::readable,
              "version 1 still the one written, byte for byte as before, and read back to the same bytes");
        const std::string adjusted = "{\"v\":1,\"adjusted\":{\"logging\":" + write(closePanel(preset("logging")->arrangement, kLogTable)) +
                                     ",\"style:chasing\":" + v1 + "}}";
        const std::string yours = "{\"v\":1,\"layouts\":[{\"name\":\"Evening on 40m\",\"layout\":" + v1 + "},{\"name\":\"Contest\",\"layout\":" +
                                  write(preset("contest")->arrangement) + "}]}";
        CHECK(writeAdjusted(readAdjusted(adjusted)) == adjusted && writeNamed(readNamed(yours)) == yours && savedAs(adjusted) == Saved::readable &&
                  savedAs(yours) == Saved::readable,
              "the adjusted layouts and yours, of version 1, read and written back byte for byte");

        // A version 2 made only here: version 1's shape and a mark of its own, which its migration from version 1 adds.
        int migrations = 0;
        Versions two{2, {[&](Value &v, std::string *) {
                         ++migrations;
                         for (auto &[key, value] : v.members)
                             if (key == "v") value.number = 2;
                         Value mark;
                         mark.type = Value::Type::Bool;
                         mark.boolean = true;
                         v.members.push_back({"free", mark});
                         return true;
                     }}};
        std::string why;
        std::optional<Arrangement> up = read(v1, &why, two);
        CHECK(up && *up == built && migrations == 1 && savedAs(v1, two) == Saved::readable,
              "version 1 migrates to a version 2 made in the test, then reads (%s)", why.c_str());
        const std::string v2 = R"({"v":2,"free":true,"console":{"row":[{"stack":["map","newqso"],"front":1},{"stack":["logtable"]}]}})";
        std::optional<Arrangement> own = read(v2, &why, two);
        CHECK(own && migrations == 1 && shown(*own) == (Ids{kMap, kNewQso, kLogTable}) && own->console.children[0].front == 1 &&
                  savedAs(v2, two) == Saved::readable,
              "that version 2 reads as it is, with no migration (%s)", why.c_str());
        CHECK(readAdjusted(adjusted, two) == readAdjusted(adjusted) && migrations == 3 && readNamed(yours, two).size() == 2 && migrations == 5 &&
                  readAdjusted("{\"v\":2,\"adjusted\":{\"logging\":" + v2 + "}}", two).size() == 1 && migrations == 5,
              "the adjusted layouts and yours of version 1 read through it, each layout migrated; of version 2, none (%d)", migrations);
        Versions failing{2, {[](Value &, std::string *w) { return *w = "can't", false; }}};
        Versions stuck{2, {[](Value &, std::string *) { return true; }}};  // leaves it at version 1
        Versions gap{3, {}};                                                 // no migration from version 1 or 2
        CHECK(!read(v1, &why, failing) && why == "can't" && !read(v1, &why, stuck) && why == "a migration left another version" &&
                  !read(v1, &why, gap) && why == "another version" && savedAs(v1, gap) == Saved::anotherVersion,
              "a migration that fails, or leaves another version, reads as nothing; one missing makes version 1 another version");

        // Another version (a newer build's, 99 here): nothing restored, and kept as it is when this build saves, beside version 1's
        // layouts saved in the same run. This build reads no version 2 either.
        const std::string newer = R"({"v":99,"stencil":"rails","console":{"stack":["map"]}})";
        CHECK(!read(newer, &why) && why == "another version" && savedAs(newer) == Saved::anotherVersion && !read(v2) &&
                  savedAs(v2) == Saved::anotherVersion && readAdjusted(R"({"v":99,"adjusted":{"logging":)" + v1 + "}}").empty() &&
                  readNamed(R"({"v":99,"layouts":[{"name":"Evening","layout":)" + v1 + "}]}").empty(),
              "another version restores nothing (%s)", why.c_str());
        std::map<std::string, std::string> kept = {{"consoleLayout", v1}, {"consoleLayouts", newer}, {"consoleLayoutsAdjusted", adjusted},
                                                   {"consoleStyleLayoutChasing", R"({"v":7})"}};
        const std::string fresh = write(preset("logging")->arrangement);
        kept["consoleLayout"] = keep(kept["consoleLayout"], fresh);
        kept["consoleLayouts"] = keep(kept["consoleLayouts"], writeNamed({{"Morning", preset("logging")->arrangement}}));
        kept["consoleLayoutsAdjusted"] = keep(kept["consoleLayoutsAdjusted"], writeAdjusted({{"logging", preset("logging")->arrangement}}));
        kept["consoleStyleLayoutChasing"] = keep(kept["consoleStyleLayoutChasing"], std::string());
        CHECK(kept["consoleLayout"] == fresh && kept["consoleLayouts"] == newer && kept["consoleStyleLayoutChasing"] == R"({"v":7})" &&
                  readAdjusted(kept["consoleLayoutsAdjusted"]).size() == 1 && readAdjusted(kept["consoleLayoutsAdjusted"]).count("logging"),
              "saving: another version's text written back untouched (and never cleared), version 1's written as this build has it");

        // A version 2 of layouts leaves the tool windows' frames alone: their version is their own.
        CHECK(savedAs(writeFrames({{"checklog.window", {1, 2, 3, 4}}}), framesVersions()) == Saved::readable && framesVersions().current == 1 &&
                  keep(R"({"v":2,"frames":{}})", writeFrames({}), framesVersions()) == R"({"v":2,"frames":{}})",
              "the tool windows' frames have a version of their own; another version's text kept as it is");

        // A malformed text: nothing read, and written over.
        for (const char *bad : {"", "not json", "[1]", R"({"console":{"stack":[]}})", R"({"v":"1"})", R"({"v":0})", R"({"v":1.5})", R"({"v":-2})"})
            CHECK(!read(bad) && savedAs(bad) == Saved::malformed && keep(bad, fresh) == fresh && readAdjusted(bad).empty() && readNamed(bad).empty(),
                  "malformed, read as nothing and written over: '%s'", bad);
        CHECK(!read(R"({"console":{"stack":["map"]}})", &why) && why == "no version", "an arrangement with no version reads as nothing (%s)",
              why.c_str());
    }
}

// MARK: - Operating Aids and operating styles

static void testScripts() {
    using namespace adif::scripts;
    namespace aids = adif::aids;
    CHECK(modeGroupOf("SSB", "USB") == ModeGroup::Phone && modeGroupOf("fm", "") == ModeGroup::Phone && modeGroupOf("CW", "") == ModeGroup::Cw &&
              !modeGroupOf("FT8", "") && !modeGroupOf("MFSK", "FT4") && modeGroupOf("MFSK", "OLIVIA 8/500") == ModeGroup::Psk &&
              modeGroupOf("RTTY", "") == ModeGroup::Rtty && modeGroupOf("PSK", "PSK31") == ModeGroup::Psk &&
              modeGroupOf("JS8", "") == ModeGroup::Js8 && !modeGroupOf(" ", ""),
          "scripts: a QSO's mode as phone, CW, RTTY, PSK or JS8Call (none for WSJT-X's)");
    std::vector<std::string> missing;
    Values v = {{"CALL", "K1ABC"}, {"MYCALL", "KW9D"}, {"MYAGE", ""}};
    std::string filled = adif::scripts::fill("{CALL} DE {MYCALL} {MYAGE} {MYAGE} {call} {NOPE} {CALL", v, &missing);
    CHECK(filled == "K1ABC DE KW9D {MYAGE} {MYAGE} {call} {NOPE} {CALL" && missing == std::vector<std::string>({"MYAGE", "NOPE"}),
          "scripts: variables written out; one without a value (or not one) left, and listed once: %s", filled.c_str());
    CHECK(phonetic("kw9d/p") == "Kilo Whiskey 9 Delta / Papa" && phonetic("J5X") == "Juliett 5 X-ray", "scripts: ITU phonetics: %s",
          phonetic("kw9d/p").c_str());

    // The built-ins: unique ids, only variables there are, words (translated) only on phone.
    std::set<std::string> ids, names;
    for (const Variable &x : variables()) names.insert(x.name);
    for (const Script &s : builtIns()) {
        CHECK(ids.insert(s.id).second, "scripts: %s once", s.id.c_str());
        std::vector<std::string> unknown;
        adif::scripts::fill(s.text, {}, &unknown);
        for (const std::string &u : unknown) CHECK(names.count(u), "scripts: %s's {%s} is a variable", s.id.c_str(), u.c_str());
        CHECK(!s.words || s.modes == modeBit(ModeGroup::Phone), "scripts: %s is translated only if spoken", s.id.c_str());
        CHECK(s.activities && s.modes && s.builtIn && !s.changed, "scripts: %s has activities and modes", s.id.c_str());
    }
    std::vector<Script> all = load("");
    CHECK(all.size() == builtIns().size(), "scripts: with no file, the built-ins");
    auto ids_of = [](const std::vector<const Script *> &list) {
        std::vector<std::string> out;
        for (const Script *s : list) out.push_back(s->id);
        return out;
    };
    std::vector<std::string> socialCw = ids_of(applicable(all, aids::kEveryday, ModeGroup::Cw, false));
    CHECK(socialCw.size() >= 4 && socialCw[0] == "social.cw.answer" && socialCw[1] == "social.cw.report" &&
              std::find(socialCw.begin(), socialCw.end(), "social.cw.cq") == socialCw.end() &&
              std::find(socialCw.begin(), socialCw.end(), "social.cw.age") == socialCw.end(),
          "scripts: Everyday on CW in a contact: answer, report... (not CQ, which comes before; not age, hidden at first)");
    std::vector<std::string> potaPhone = ids_of(applicable(all, aids::kActivation, ModeGroup::Phone, true));
    CHECK(potaPhone == std::vector<std::string>({"social.phone.qrl", "portable.phone.cq"}),
          "scripts: an activation on phone, before: ask, then CQ POTA");
    CHECK(ids_of(applicable(all, aids::kActivation, ModeGroup::Cw, false)) ==
              std::vector<std::string>({"portable.cw.exchange", "portable.cw.p2p", "portable.cw.thanks", "social.cw.station", "social.cw.weather"}),
          "scripts: an activation's contact: the report first, your station and weather after the thanks");
    CHECK(ids_of(applicable(all, aids::kContest, ModeGroup::Rtty, false)) ==
              std::vector<std::string>({"contest.rtty.exchange", "contest.rtty.tu"}),
          "scripts: an RTTY contest: the exchange, then TU");

    {  // one of yours for a contest alone, as an earlier version kept it: Activating's, an activation's too
        Script c;
        c.id = "mine.9", c.title = "Contest only", c.activities = aids::kContest, c.modes = modeBit(ModeGroup::Cw), c.text = "TEST";
        std::vector<Script> one = load(fileText({c}, "1.11", "20261224 120000"));
        auto it = std::find_if(one.begin(), one.end(), [](const Script &x) { return x.id == "mine.9"; });
        CHECK(it != one.end() && it->activities == (aids::kContest | aids::kActivation),
              "scripts: one of yours for a contest alone reads as Activating's, an activation's too");
    }

    // Changed, hidden, removed and yours: kept, and only those in the file.
    all[1].text = "QRL? QRL? DE {MYCALL}";  // a built-in changed
    std::string changedId = all[1].id;
    std::string hiddenId = all[2].id;
    all[2].shown = false;
    std::string removedId = all[3].id;
    all.erase(all.begin() + 3);
    Script mine;
    mine.id = newId(all);
    mine.title = "Rig and key";
    mine.activities = aids::kEveryday;
    mine.modes = modeBit(ModeGroup::Cw);
    mine.text = "RIG {MYRIG} KEY BUG";
    mine.shown = false;
    all.push_back(mine);
    std::string file = fileText(all, "1.11", "20261103 120000");
    std::vector<Script> back = load(file);
    auto find = [&](const std::string &id) -> const Script * {
        for (const Script &s : back)
            if (s.id == id) return &s;
        return nullptr;
    };
    CHECK(mine.id == "mine.1" && back.size() == builtIns().size() && find(changedId) && find(changedId)->changed &&
              find(changedId)->text == "QRL? QRL? DE {MYCALL}" && find(hiddenId) && !find(hiddenId)->shown && !find(hiddenId)->changed &&
              !find(removedId) && find("mine.1") && find("mine.1")->title == "Rig and key" && !find("mine.1")->shown &&
              find("mine.1")->modes == modeBit(ModeGroup::Cw) && back.back().id == "mine.1",
          "scripts: a built-in changed, one hidden, one removed, and yours, all as they were");
    size_t records = 0;
    for (size_t at = file.find("<EOR>"); at != std::string::npos; at = file.find("<EOR>", at + 1)) ++records;
    CHECK(records == 4 && file.find(builtIns()[0].id) == std::string::npos, "scripts: the file has only the four that differ (%zu)", records);
    all = load(fileText(builtIns(), "1.11", ""));
    CHECK(all.size() == builtIns().size() && std::none_of(all.begin(), all.end(), [](const Script &s) { return s.changed; }),
          "scripts: the built-ins restored");
}

static void testOperatingAids() {
    using namespace adif::aids;
    CHECK(activityBit(Activity::Everyday, true) == kEveryday && activityBit(Activity::Hunting, true) == kHunting &&
              activityBit(Activity::Activating, false) == kActivation && activityBit(Activity::Activating, true) == kContest &&
              activityBit(Activity::Satellite, true) == kSatellite && activityId(Activity::Satellite) == "satellite" &&
              std::string(activityKey(Activity::Satellite)) == "Satellite",
          "aids: each activity's bit, Activating's a contest's while one runs");
    CHECK(std::string(activityKey(Activity::Everyday)) == "Social" && std::string(activityKey(Activity::Hunting)) == "Chasing" &&
              std::string(activityKey(Activity::Activating)) == "Portable" && activityId(Activity::Activating) == "activating",
          "aids: each activity's settings under an earlier name (aidsLevelSocial...), and its id");
    Context c;
    c.activity = Activity::Everyday, c.contest = false;
    std::vector<Suggestion> before = suggest(c);
    CHECK(before.size() == 1 && std::string(before[0].prompt->id) == "listen-first" && before[0].why.find("12.5.2") != std::string::npos,
          "aids: without a call, only what comes before a contact: listen first, saying where it comes from (%zu)", before.size());
    c.modes = 0;
    c.call = "K1ABC";
    std::vector<Suggestion> s = suggest(c);
    CHECK(s.size() == 2 && std::string(s[0].prompt->id) == "name-qth" && std::string(s[1].prompt->id) == "report" && !s[0].why.empty(),
          "aids: Standard shows two, in the order of a QSO: name and QTH, the report (%zu)", s.size());
    c.name = c.qth = c.report = true;
    s = suggest(c);
    CHECK(s.size() == 2 && std::string(s[0].prompt->id) == "station" && s[0].why.empty(), "aids: with the name, QTH and reports, the station next");
    c.notes = "Running a 3-element Yagi at 100 watts";
    s = suggest(c);
    CHECK(std::string(s[0].prompt->id) == "conditions", "aids: a topic the notes have (antenna) isn't suggested");
    c.notes.clear();
    c.earlierNotes = "talked about the weather and his club";
    c.earlier = 2;
    s = suggest(c);
    bool weatherOrClub = false;
    for (const Suggestion &x : s) weatherOrClub |= x.prompt->category == Category::Weather || x.prompt->category == Category::Clubs;
    CHECK(!weatherOrClub && s[0].why == "Not in your notes from 2 earlier QSOs with K1ABC",
          "aids: nor one an earlier QSO's notes have, and it says why (%s)", s[0].why.c_str());
    c.earlierNotes.clear(), c.earlier = 0;
    c.notes = "Station: ";  // Note's own words, translated as shown
    c.noteWords.assign(library().size(), "");
    for (size_t i = 0; i < library().size(); ++i) c.noteWords[i] = library()[i].note;
    CHECK(std::string(suggest(c)[0].prompt->id) == "conditions", "aids: Note's words count as noted");
    c.notes.clear();
    c.dismissed.insert("station");
    CHECK(std::string(suggest(c)[0].prompt->id) == "conditions", "aids: a dismissed prompt doesn't come back");
    c.dismissed.clear();
    c.off.insert("station");
    CHECK(std::string(suggest(c)[0].prompt->id) == "conditions", "aids: nor does a topic turned off");
    c.off.clear();
    {  // hunting park to park during an activation: log both parks, first
        Context p2p = c;
        p2p.activity = Activity::Activating;
        std::string first = suggest(p2p).empty() ? "" : suggest(p2p)[0].prompt->id;
        p2p.parkToPark = true;
        std::vector<Suggestion> park = suggest(p2p);
        CHECK(!park.empty() && std::string(park[0].prompt->id) == "pota-p2p" && first != "pota-p2p",
              "aids: hunting park to park, its reminder comes first (%s before)", first.c_str());
        p2p.dismissed.insert("pota-p2p");
        CHECK(suggest(p2p).empty() || std::string(suggest(p2p)[0].prompt->id) != "pota-p2p", "aids: and stays away dismissed");
    }
    bool sensitive = false;
    Suggester turns;
    for (int k = 0; k < 40; ++k) {
        for (const Suggestion &x : turns.update(c, Timing::Manual, Moment::None, true))
            sensitive |= x.prompt->category == Category::Age || x.prompt->category == Category::Career;
        turns.skip(*turns.update(c, Timing::Manual, Moment::None, true)[0].prompt);
    }
    CHECK(!onAtFirst(Category::Age) && !onAtFirst(Category::Career) && onAtFirst(Category::Weather), "aids: age and career off until turned on");
    CHECK(sensitive, "aids: age and career offered once the setting turns them on (the plugin passes them in `off` at first)");
    for (const Prompt &p : library()) {
        if (p.category == Category::Age) CHECK(!*p.note, "aids: nothing about age is written in the notes");
        CHECK(*p.text && std::string(p.text).find("must") == std::string::npos, "aids: %s is a suggestion", p.id);
    }
    c.level = Level::Off;
    CHECK(suggest(c).empty(), "aids: Off shows none");
    c.level = Level::More;
    CHECK(suggest(c).size() == 3, "aids: More shows three");
    c.activity = Activity::Activating, c.contest = false;
    c.name = c.qth = c.report = false;
    s = suggest(c);
    CHECK(s.size() == 3 && std::string(s[0].prompt->id) == "portable-quick", "aids: Portable's are brief: its quick exchange first (%zu)", s.size());
    c.activity = Activity::Hunting, c.contest = false;
    s = suggest(c);
    CHECK(s.size() == 3 && std::string(s[0].prompt->id) == "phonetics" && std::string(s[1].prompt->id) == "dx-listen" &&
              s[1].why == "The DX Code of Conduct, points 1 to 3",
          "aids: Chasing's are good practice: phonetics (no mode known), then the DX Code of Conduct, with its source (%zu)", s.size());
    c.modes = adif::scripts::modeBit(adif::scripts::ModeGroup::Cw);
    CHECK(std::string(suggest(c)[0].prompt->id) == "dx-listen", "aids: phonetics only on phone");
    {  // the number the menu says, in every activity, and Activating while a contest runs
        std::string counts;
        for (int a = 0; a < 4; ++a) {
            c.activity = a == 3 ? Activity::Activating : (Activity)a, c.contest = a == 3;
            for (Level l : {Level::Off, Level::Minimal, Level::Standard, Level::More}) {
                c.level = l;
                counts += std::to_string(suggest(c).size());
            }
        }
        CHECK(counts == "0123012301230123" && shown(Level::Standard) == 2,
              "aids: Off, 1, 2 and 3 show none, one, two and three in each activity (%s)", counts.c_str());
    }
    c.activity = Activity::Activating, c.contest = true;
    c.modes = adif::scripts::modeBit(adif::scripts::ModeGroup::Rtty);
    c.level = Level::Off;
    CHECK(suggest(c).empty(), "aids: Contest's off too");
    c.level = Level::More;
    std::vector<std::string> contestIds;
    Suggester contest;
    for (int k = 0; k < 5; ++k) {
        contestIds.push_back(contest.update(c, Timing::Manual, Moment::None, true)[0].prompt->id);
        contest.skip(*contest.update(c, Timing::Manual, Moment::None, true)[0].prompt);
    }
    CHECK(std::find(contestIds.begin(), contestIds.end(), "contest-exchange") != contestIds.end() &&
              std::find(contestIds.begin(), contestIds.end(), "rtty-serial") != contestIds.end() &&
              std::find(contestIds.begin(), contestIds.end(), "friendly") == contestIds.end(),
          "aids: Contest's: only the exchange asked for, the serial twice on RTTY; no conversation");
    for (const Prompt &x : library())
        if (x.category == Category::Practice) CHECK(*x.source, "aids: %s says where the practice comes from", x.id);
    c.modes = 0;
    CHECK(parseLevel("minimal") == Level::Minimal && parseLevel("") == Level::Standard && levelId(Level::More) == "more" &&
              parseTiming("after") == Timing::AfterQso && parseTiming("x") == Timing::Pauses && timingId(Timing::Manual) == "manual",
          "aids: levels and timings by id");
    CHECK(mentioned(Category::Clubs, "Member of the ARES net") && !mentioned(Category::Clubs, "internet trouble") &&
              !mentioned(Category::Interests, "") && mentioned(Category::Start, "first licensed in 1975"),
          "aids: words matched at their start (net, not internet)");

    ActivatingState p;
    p.activation = {{"US-1234 today: 7 of 10", 7, 10}};
    p.callEntered = true;
    p.missing = {"MODE"};
    p.saved = false;
    p.services = {"QRZ.com", "LoTW"};
    p.waiting = 3;
    std::vector<Cue> cues = activatingCues(p);
    CHECK(cues.size() == 5 && cues[0].kind == Cue::Activation && cues[0].count == 7 && cues[0].needed == 10 &&
              cues[1].text == "Before logging: MODE" && cues[2].kind == Cue::Duplicate &&
              cues[2].severity == 0 && cues[3].kind == Cue::Saved && cues[3].severity == 1 &&
              cues[4].text == "Waiting to sync: 3 QSOs not yet uploaded to QRZ.com, LoTW",
          "aids: Portable's cues: progress, what is missing, the duplicate check, not saved, waiting to sync (%zu)", cues.size());
    p.missing.clear(), p.duplicate = true, p.saved = true, p.offline = true, p.spots = true;
    cues = activatingCues(p);
    CHECK(cues[1].text == "Ready to log" && cues[2].severity == 2 && cues[3].text == "Saved locally" &&
              cues[4].text == "Offline: 3 QSOs wait to upload to QRZ.com, LoTW; you can keep operating" && cues[5].kind == Cue::Offline &&
              cues[6].kind == Cue::Spots,
          "aids: ready, a duplicate warned, saved, offline and waiting, Portable's lighter spots");
    p.waiting = 0, p.offline = false, p.spots = false, p.callEntered = false, p.activation.clear();
    cues = activatingCues(p);
    CHECK(cues.size() == 2 && cues[1].text == "Synced: every QSO is uploaded to QRZ.com, LoTW", "aids: synced");
}

// The Operating Aids panel's blocks: which show, in what order, at what size, for each activity, height and moment.
static void testAidsBlocks() {
    using namespace adif::aids;
    CHECK(heightOf(119.9) == Height::Short && heightOf(120) == Height::Middle && heightOf(320) == Height::Middle && heightOf(320.1) == Height::Tall,
          "under 120 points, 120 to 320, over 320");
    auto said = [](const Plan &p) {  // "send:brief:2 reference:brief:0 (waiting 2)"
        static const char *const kSizes[] = {"line", "brief", "full"};
        std::string out;
        for (const Placed &b : p.blocks) out += std::string(blockId(b.block)) + ":" + kSizes[(int)b.size] + ":" + std::to_string(b.items) + " ";
        return out + "waiting " + std::to_string(p.waiting);
    };
    Known k;
    k.facts = 3, k.steps = 5, k.history = 3, k.earlier = 7, k.suggestions = 2;
    auto at = [&](Activity activity, Height h, bool contact) {
        k.activity = activity, k.height = h, k.contact = contact;
        return said(plan(k));
    };
    for (Activity s : {Activity::Hunting, Activity::Activating}) {  // Now leads
        const char *name = activityTitle(s);
        CHECK(at(s, Height::Short, true) == "now:line:1 send:line:1 waiting 2", "%s under 120: %s", name, said(plan(k)).c_str());
        CHECK(at(s, Height::Middle, true) == "now:brief:3 send:brief:2 before:line:0 waiting 2", "%s, 120 to 320: %s", name, said(plan(k)).c_str());
        CHECK(at(s, Height::Tall, true) == "now:full:3 send:full:5 before:full:3 might:full:2 waiting 0", "%s over 320: %s", name,
              said(plan(k)).c_str());
        CHECK(at(s, Height::Short, false) == "now:line:1 send:line:1 waiting 2", "%s under 120, no contact: %s", name, said(plan(k)).c_str());
        CHECK(at(s, Height::Middle, false) == "now:brief:3 send:brief:2 reference:brief:0 waiting 2", "%s, 120 to 320, no contact: %s", name,
              said(plan(k)).c_str());
        CHECK(at(s, Height::Tall, false) == "now:full:3 send:full:5 might:full:2 reference:full:0 waiting 0", "%s over 320, no contact: %s", name,
              said(plan(k)).c_str());
    }
    k.log = true;  // a satellite in hand: what to log after how to work it, and no HF band plan
    CHECK(at(Activity::Satellite, Height::Short, false) == "now:line:1 send:line:1 waiting 2" &&
              at(Activity::Satellite, Height::Middle, false) == "now:brief:3 send:brief:2 log:brief:1 waiting 2" &&
              at(Activity::Satellite, Height::Tall, true) == "now:full:3 send:full:5 log:full:1 before:full:3 might:full:2 waiting 0",
          "Satellite, tall: %s", said(plan(k)).c_str());
    k.log = false;
    k.facts = 0;  // Everyday has none: Before leads, under 120 too
    CHECK(at(Activity::Everyday, Height::Short, true) == "before:line:0 send:line:1 waiting 2", "Everyday under 120: %s",
          said(plan(k)).c_str());
    CHECK(at(Activity::Everyday, Height::Middle, true) == "before:line:0 send:brief:2 waiting 2", "Everyday, 120 to 320: %s",
          said(plan(k)).c_str());
    CHECK(at(Activity::Everyday, Height::Tall, true) == "before:full:3 send:full:5 might:full:2 waiting 0", "Everyday over 320: %s",
          said(plan(k)).c_str());
    CHECK(at(Activity::Everyday, Height::Middle, false) == "send:brief:2 reference:brief:0 waiting 2", "Everyday, no contact: %s",
          said(plan(k)).c_str());
    k.reference = true;  // asked for: with a contact in hand, over 320 alone
    CHECK(plan(k).has(Block::Reference) && (k.height = Height::Tall, k.contact = true, plan(k).has(Block::Reference)) &&
              (k.height = Height::Middle, !plan(k).has(Block::Reference)) &&
              (k.height = Height::Short, k.contact = false, !plan(k).has(Block::Reference)),
          "Reference asked for: over 320 with a contact; never under 120");
    k.reference = false;
    // Previous QSOs as the menu says: none, the last one, ten; fewer than it allows.
    k.history = 0;
    CHECK(at(Activity::Everyday, Height::Tall, true) == "send:full:5 might:full:2 waiting 0", "Previous QSOs, none: %s",
          said(plan(k)).c_str());
    k.history = 1;
    CHECK(at(Activity::Everyday, Height::Tall, true).find("before:full:1 ") == 0, "Previous QSOs, the last: %s", said(plan(k)).c_str());
    k.history = 10;
    CHECK(at(Activity::Everyday, Height::Tall, true).find("before:full:7 ") == 0, "Previous QSOs, ten, and there are seven: %s",
          said(plan(k)).c_str());
    k.history = 3, k.earlier = 0;
    CHECK(at(Activity::Everyday, Height::Tall, true).find("before:full:0 ") == 0, "a first QSO: Before says so, with none under it");
    // Nothing to send: no block, unless there is a reason to say; nothing to suggest: no block, unless all are dismissed.
    k.steps = 0, k.suggestions = 0;
    CHECK(at(Activity::Activating, Height::Tall, true) == "before:full:0 waiting 0", "no facts, scripts or suggestions: %s",
          said(plan(k)).c_str());
    k.noScripts = k.allDismissed = true;
    CHECK(at(Activity::Activating, Height::Tall, true) == "send:full:0 before:full:0 might:full:0 waiting 0", "why there are none: %s",
          said(plan(k)).c_str());
    CHECK(at(Activity::Activating, Height::Short, true) == "send:line:0 waiting 0", "and under 120: %s", said(plan(k)).c_str());
    // Now's order: what is wrong leads; in Chasing what to note comes next (the form isn't where the spot says).
    const std::vector<int> severities = {0, 1, 2, 0};
    CHECK((factOrder(Activity::Activating, severities) == std::vector<size_t>{2, 0, 1, 3}) &&
              (factOrder(Activity::Hunting, severities) == std::vector<size_t>{2, 1, 0, 3}),
          "the facts' order");
}

// The scripts as steps: the next open, a copy moving on, any opened again.
static void testScriptSteps() {
    adif::scripts::Steps s;
    CHECK(s.count() == 0 && s.open() == 0 && s.shown(2).empty(), "no scripts, no steps");
    const std::vector<std::string> five = {"answer", "report", "station", "over", "close"};
    using Seen = std::vector<size_t>;
    s.set(five, "social cw K1ABC");
    CHECK(s.count() == 5 && s.open() == 0 && !s.copied(0) && s.shown(1) == Seen{0} && (s.shown(2) == Seen{0, 1}) &&
              (s.shown(9) == Seen{0, 1, 2, 3, 4}),
          "the first open, the others after it");
    s.copy(0);
    CHECK(s.open() == 1 && s.copied(0) && !s.copied(1) && (s.shown(2) == Seen{1, 2}), "a copy moves on to the next step");
    s.choose(3);
    CHECK(s.open() == 3 && !s.copied(2), "a click on a step opens it, the one passed over not copied");
    s.copy(3), s.copy(4);
    CHECK(s.open() == 4 && s.copied(4) && (s.shown(2) == Seen{3, 4}) && s.shown(1) == Seen{4}, "the last stays open, with the one before it");
    s.choose(0);
    s.copy(0);
    CHECK(s.open() == 1 && s.copied(0), "a step opened again and copied again moves on again");
    s.choose(2);
    s.set({"answer", "report", "over", "close"}, "social cw K1ABC");  // the open one hidden: the one in its place opens
    CHECK(s.open() == 2 && s.copied(0) && s.count() == 4, "the open script hidden: the next one opens in its place");
    s.set(five, "social cw K1ABC");
    CHECK(s.open() == 3, "shown again: \"over\" stays the open one");
    s.set(five, "social cw W9XY");
    CHECK(s.open() == 0 && !s.copied(0), "another contact: from the first step");
    s.copy(0);
    s.set({"qrl", "cq"}, "social cw ");
    CHECK(s.open() == 0 && s.shown(2).size() == 2 && !s.copied(0), "no contact: the steps before one");
    s.set({}, "social cw ");
    s.copy(0), s.choose(7);
    CHECK(s.count() == 0 && s.open() == 0 && s.shown(3).empty(), "none left: nothing to open or copy");
    using adif::aids::sameContact;
    CHECK(sameContact("W1A", "W1AW") && sameContact("", "") && !sameContact("W1AW", "W1AX") && !sameContact("", "W1AW"),
          "one call typed further is one contact");
}

// The reference tables' shape, and what each row must have. The rows themselves are the sources', not this test's: it says what
// would be wrong in any of them (a band left out, a segment out of order or outside its band, a centre outside the plan).
static void testReference() {
    using namespace adif::reference;
    std::string before;
    bool ordered = !qCodes().empty(), worded = ordered;
    for (const QCode &q : qCodes()) {
        ordered = ordered && before < q.code;
        worded = worded && std::strlen(q.code) == 3 && q.code[0] == 'Q' && *q.text;
        before = q.code;
    }
    CHECK(ordered && worded && qCodes().size() == 20, "twenty Q-codes, in the alphabet's order, each with its words");
    CHECK(*qCodesSource().url && *qCodesSource().dated && *qCodesMeaningSource().url && *qCodesMeaningSource().read,
          "the Q-codes' sources are dated");
    const char *const bands[] = {"160m", "80m", "60m", "40m", "30m", "20m", "17m", "15m", "12m", "10m"};
    std::string wrong;
    for (int region = 1; region <= 3; ++region) {
        CHECK(*bandPlanSource(region).title && *bandPlanSource(region).dated && *bandPlanSource(region).read, "Region %d's plan has its source",
              region);
        for (const char *band : bands) {
            const BandPlan *p = bandPlan(region, band);
            const std::string at = std::to_string(region) + " " + band + "; ";
            if (!p || p->segments.empty()) {
                wrong += "none: " + at;
                continue;
            }
            auto inBand = [&](double khz) { return bandForFrequency(std::to_string(khz / 1000)) == band; };
            double lo = 0;
            for (const Segment &s : p->segments) {
                if (s.lo >= s.hi || s.lo < lo) wrong += "order: " + at;
                if (!inBand(s.lo + 0.1) || !inBand(s.hi - 0.1)) wrong += "outside the band: " + at;
                if (!*useText(s.use)) wrong += "no words: " + at;
                lo = s.lo;
            }
            for (const Centre &c : p->centres)
                if (c.khz < p->segments.front().lo || c.khz > p->segments.back().hi || !*activityText(c.activity)) wrong += "centre: " + at;
            for (bool brief : {false, true}) {  // as lines: in order, none over another, the first and the last frequency kept
                std::vector<Segment> lines = planLines(*p, brief);
                for (size_t i = 1; i < lines.size(); ++i)
                    if (lines[i].lo < lines[i - 1].hi) wrong += "lines: " + at;
                if (lines.empty() || lines.front().lo != p->segments.front().lo || lines.back().hi != p->segments.back().hi) wrong += "ends: " + at;
            }
        }
    }
    CHECK(wrong.empty() && bandPlans().size() == 30, "ten bands in each Region's plan, %zu in all: %s", bandPlans().size(), wrong.c_str());
    CHECK(!bandPlan(2, "6m") && !bandPlan(0, "20m") && !bandPlan(2, "") && bandPlan(2, "20M"), "no plan for a band the tables don't have");
    // Neighbours for one use on one line: 14.000-14.070 CW in Region 1 when brief, 14.060 its own segment in print.
    std::vector<Segment> twenty = planLines(*bandPlan(1, "20m"), true);
    CHECK(twenty.size() == 5 && twenty[0].hi == 14070 && twenty[1].hi == 14099 && twenty[2].use == Use::Beacons && twenty[4].lo == 14112,
          "20 m in brief, Region 1: %zu lines", twenty.size());
    // The second of two that overlap in print starts where the first ends.
    std::vector<Segment> eighty = planLines(*bandPlan(1, "80m"), false);
    bool from3620 = false;
    for (const Segment &s : eighty) from3620 |= s.lo == 3620 && s.use == Use::All;
    CHECK(from3620, "3600-3620 and 3600-3650: the second from 3620");
    // The Regions, where an entity lies plainly on one side; those told by name in the Regulations; none.
    auto region = [](int dxcc, double lat, double lon) {
        CountryInfo c;
        c.dxcc = dxcc, c.lat = lat, c.lon = lon;
        return ituRegion(c);
    };
    CHECK(region(291, 37.6, -91.9) == 2 && region(230, 51, 10) == 1 && region(339, 36.4, 138.4) == 3, "the US 2, Germany 1, Japan 3");
    CHECK(region(330, 32, 53) == 3 && region(15, 55.9, 84) == 1 && region(13, -90, 0) == 0 && region(0, 10, 10) == 0,
          "Iran 3 and Asiatic Russia 1 by name, Antarctica and no entity none");
}

// The suggestions' turns from one call to the next (aids::Suggester): moved on when the timing says so, Skip, what is covered or
// dismissed left out.
static void testSuggesterTurns() {
    using namespace adif::aids;
    auto said = [](const std::vector<Suggestion> &shown) {
        std::string ids;
        for (const Suggestion &s : shown) ids += (ids.empty() ? "" : " ") + std::string(s.prompt->id);
        return ids;
    };
    Context c;
    c.activity = Activity::Hunting, c.contest = false;
    c.level = Level::Standard;
    auto at = [&](Suggester &s, const char *call, Moment m, Timing t = Timing::Pauses, bool seen = true) {
        c.call = call;
        return said(s.update(c, t, m, seen));
    };
    {  // a natural pause moves on to the next ones, round the whole list before any comes again
        Suggester s;
        std::string first = at(s, "W1AW", Moment::Settled), again = at(s, "W1AW", Moment::Settled), other = at(s, "W1AW", Moment::None);
        std::string second = at(s, "K1JT", Moment::Settled), third = at(s, "N0AX", Moment::Settled), fourth = at(s, "JA1XYZ", Moment::Settled);
        CHECK(first == "phonetics dx-listen" && again == first && other == first && second == "dx-wait dx-full-call" &&
                  third == "dx-not-you dx-once" && fourth == "no-overcall phonetics",
              "aids: each new call brings the next suggestions, the same call the same ones, round the list (%s; %s; %s; %s)", first.c_str(),
              second.c_str(), third.c_str(), fourth.c_str());
    }
    {  // a QSO logged is a pause too, and one pause with the call after it: nothing is passed over
        Suggester s;
        std::string first = at(s, "W1AW", Moment::Settled), none = at(s, "", Moment::Logged), next = at(s, "K1JT", Moment::Settled);
        CHECK(first == "phonetics dx-listen" && none.empty() && next == "dx-wait dx-full-call",
              "aids: after a QSO logged, the next call's are the next ones (%s; %s)", first.c_str(), next.c_str());
    }
    {  // a pause in the typing caught half a call: typed further, it is the same contact
        Suggester s;
        std::string half = at(s, "W1A", Moment::Settled), whole = at(s, "W1AW", Moment::Settled);
        std::string cleared = at(s, "", Moment::Settled), next = at(s, "K1JT", Moment::Settled);
        CHECK(half == "phonetics dx-listen" && whole == half && cleared.empty() && next == "dx-wait dx-full-call",
              "aids: W1A then W1AW is one contact (%s; %s); cleared, the next call moves on (%s)", half.c_str(), whole.c_str(), next.c_str());
    }
    {  // Skip: that one to the back, the other as it is; the place kept for the next call
        Suggester s;
        at(s, "W1AW", Moment::Settled);
        s.skip(*s.update(c, Timing::Pauses, Moment::None, true)[1].prompt);
        std::string skipped = at(s, "W1AW", Moment::None), next = at(s, "K1JT", Moment::Settled);
        CHECK(skipped == "phonetics dx-wait" && next == "dx-full-call dx-not-you",
              "aids: Skip puts the next in that one's place, and the next call goes on from there (%s; %s)", skipped.c_str(), next.c_str());
        for (int k = 0; k < 7; ++k) s.skip(*s.update(c, Timing::Pauses, Moment::None, true)[0].prompt);
        CHECK(at(s, "K1JT", Moment::None) == next, "aids: Skip goes round the list");
    }
    {  // only after each QSO; only on Skip
        Suggester s;
        std::string first = at(s, "W1AW", Moment::Settled, Timing::AfterQso), other = at(s, "K1JT", Moment::Settled, Timing::AfterQso);
        at(s, "", Moment::Logged, Timing::AfterQso);
        std::string after = at(s, "N0AX", Moment::Settled, Timing::AfterQso);
        Suggester m;
        std::string one = at(m, "W1AW", Moment::Settled, Timing::Manual);
        at(m, "", Moment::Logged, Timing::Manual);
        std::string two = at(m, "K1JT", Moment::Settled, Timing::Manual);
        CHECK(other == first && first == "phonetics dx-listen" && after == "dx-wait dx-full-call" && one == first && two == first,
              "aids: After each QSO moves on only when one is logged (%s; %s); Only when I press Skip never does (%s)", other.c_str(), after.c_str(),
              two.c_str());
    }
    {  // a topic this contact covers is passed over, and keeps its turn for the next
        Suggester s;
        c.activity = Activity::Everyday, c.contest = false;
        c.name = c.qth = c.report = true;
        std::string named = at(s, "W1AW", Moment::Settled);
        c.name = c.qth = false;
        std::string unnamed = at(s, "K1JT", Moment::Settled);
        CHECK(named == "station conditions" && unnamed == "name-qth weather", "aids: a covered topic keeps its turn (%s; %s)", named.c_str(),
              unnamed.c_str());
    }
    {  // where nobody sees them: the contact in hand's all the same, whatever the moment and the timing, and none used up
        c.name = c.qth = c.report = false;
        std::string wrong;
        for (Timing t : {Timing::Pauses, Timing::AfterQso, Timing::Manual}) {
            Suggester s;
            auto expect = [&](const char *call, Moment m, bool seen, const char *ids) {
                const std::string got = at(s, call, m, t, seen);
                if (got != ids) wrong += std::string("; ") + std::string(timingId(t)) + ", \"" + call + "\": " + got + ", not " + ids;
            };
            for (int k = 0; k < 2; ++k) {
                expect("", Moment::None, false, "listen-first");
                expect("K1ABC", k ? Moment::None : Moment::Settled, false, "name-qth report");
                c.name = c.qth = true;  // filled meanwhile, by hand or by the lookup
                expect("K1ABC", k ? Moment::None : Moment::Settled, false, "report station");
                c.name = c.qth = false;
                expect("", Moment::Logged, false, "listen-first");
            }
            expect("K1ABC", Moment::Settled, false, "name-qth report");
            expect("K1ABC", Moment::None, true, "name-qth report");  // seen now: the same ones
        }
        CHECK(wrong.empty(), "aids: unseen, always for the contact in hand, and none used up%s", wrong.c_str());
    }
    {  // those seen move on at the next call, whether anyone sees it or not; those nobody saw keep their turn
        Suggester s;
        const std::string seen = at(s, "W1AW", Moment::Settled), unseen = at(s, "K1JT", Moment::Settled, Timing::Pauses, false);
        at(s, "", Moment::Logged, Timing::Pauses, false);
        const std::string before = at(s, "", Moment::None), next = at(s, "N0AX", Moment::Settled);
        Suggester never;
        at(never, "W1AW", Moment::Settled, Timing::Pauses, false);
        const std::string first = at(never, "K1JT", Moment::Settled);
        CHECK(seen == "name-qth report" && unseen == "station conditions" && before == "listen-first" && next == unseen && first == seen,
              "aids: the next call moves on from those seen, seen itself or not (%s; then %s); unseen, they keep their turn (%s, after %s); "
              "those nobody saw come first (%s)",
              seen.c_str(), unseen.c_str(), next.c_str(), before.c_str(), first.c_str());
    }
    {  // every one dismissed: said so; not before that, nor where there is none to dismiss, nor when they are off
        c.activity = Activity::Hunting, c.contest = false;
        c.call = "W1AW";
        std::string notYet;
        for (const Prompt &p : library())
            if (p.activities & kHunting) {
                notYet += allDismissed(c) ? "x" : ".";
                c.dismissed.insert(p.id);
            }
        bool all = allDismissed(c) && suggest(c).empty();
        c.level = Level::Off;
        bool off = allDismissed(c);
        c.level = Level::Standard, c.call.clear();
        bool before = allDismissed(c);  // Chasing suggests nothing before a contact
        c.call = "W1AW", c.activity = Activity::Activating, c.contest = true;
        CHECK(notYet == "......." && all && !off && !before && !allDismissed(c) && !suggest(c).empty(),
              "aids: all of Chasing's dismissed, and said so only then (%s)", notYet.c_str());
    }
    {  // your notes cover one topic and the rest are dismissed: nothing left either, and said so; not when the topics are off
        Context n;
        n.call = "W1AW", n.name = n.qth = n.report = true;
        for (const Prompt &p : library())
            if (p.category != Category::Station) n.dismissed.insert(p.id);
        const bool left = !allDismissed(n) && suggest(n).size() == 1;
        n.notes = "Her antenna is a yagi";
        const bool none = allDismissed(n) && suggest(n).empty();
        n.dismissed.clear();
        for (int i = 0; i < kCategoryCount; ++i) n.off.insert(std::string(categoryId((Category)i)));
        CHECK(left && none && !allDismissed(n) && suggest(n).empty(),
              "aids: the topics left dismissed, the others covered: said so (%d%d)", left, none);
    }
}

// MARK: - A newer ADIF version

// A newer ADIF version read at run time (adif_spec_update.h). It changes the tables for the rest of the process, so it runs
// last.
static void testSpecUpdate() {
    namespace su = adif::specupdate;
    CHECK(su::releaseVersion("318") == "3.1.8" && su::releaseVersion("319\n") == "3.1.9" && su::releaseVersion("3.1.8").empty() &&
              su::releaseVersion("<html>").empty() && su::releaseVersion("3189").empty(),
          "adiflatestrelease.txt read");
    CHECK(su::compareVersions("3.1.9", "3.1.8") > 0 && su::compareVersions("3.2.0", "3.1.9") > 0 && su::compareVersions("3.1.8", "3.1.8") == 0 &&
              su::compareVersions("x", "3.1.8") < 0 && su::newestBuiltin() == "3.1.8",
          "versions compared");
    std::string json;
    {
        std::FILE *f = std::fopen(ADIFLINT_SOURCE_DIR "/spec/adif-3.1.8/all.json", "rb");
        char buf[65536];
        size_t n;
        while (f && (n = std::fread(buf, 1, sizeof buf, f)) > 0) json.append(buf, n);
        if (f) std::fclose(f);
    }
    su::Export x;
    std::string why;
    CHECK(su::parseExport(json, &x, &why) && x.version == "3.1.8" && x.status == "Released" && x.fields.size() > 150 && x.enumerations.size() >= 20 &&
              x.bands.size() > 20 && !x.dataTypes.empty(),
          "the 3.1.8 export read: %zu fields, %zu enumerations (%s)", x.fields.size(), x.enumerations.size(), why.c_str());
    su::Delta same = su::compare(x);
    CHECK(same.empty() && same.unsupported.empty(),
          "3.1.8's export against the tables built from it: nothing new (%zu fields, %zu values, %zu bands; %s %s)",
          same.fields.size(), same.values.size(), same.bands.size(), same.values.empty() ? "" : same.values[0].c_str(),
          same.unsupported.empty() ? "" : same.unsupported[0].c_str());
    CHECK(!su::parseExport("{\"Adif\":{\"Version\":\"next\"}}", &x, &why) && !su::parseExport("<html>", &x, &why), "not an export: refused");
    // A 3.1.9 with a new field, mode, band and data type.
    su::Export y;
    su::parseExport(json, &y, &why);
    y.version = "3.1.9", y.date = "2027-03-01T00:00:00Z";
    y.dataTypes.push_back("FancyType");
    y.fields.push_back({"TEST_NEW_FIELD", "String", "", "A field 3.1.9 adds.", "", "", false, false});
    y.fields.push_back({"TEST_FANCY", "FancyType", "", "A field of a type ADIF Lint doesn't know.", "", "", false, false});
    for (su::ExportEnum &e : y.enumerations)
        if (e.name == "Mode") e.values.push_back({"NEWMODE", "", "a new mode", false});
    y.bands.push_back({"TESTBAND", 1000.0, 1001.0});
    su::Delta d = su::compare(y);
    auto has = [](const std::vector<std::string> &v, const std::string &s) { return std::find(v.begin(), v.end(), s) != v.end(); };
    CHECK(has(d.fields, "TEST_NEW_FIELD") && has(d.values, "Mode: NEWMODE") && has(d.bands, "TESTBAND") && has(d.unsupported, "data type FancyType"),
          "what 3.1.9 adds, and what a table can't carry");
    su::Export proposed = y;
    proposed.status = "Proposed";
    CHECK(!su::install(proposed, &why) && why.find("Proposed") != std::string::npos, "a Proposed version isn't used: %s", why.c_str());
    size_t before = 0;
    adif::specVersions(&before);
    CHECK(su::install(y, &why) && su::installed() && su::installed()->version == "3.1.9", "3.1.9 installed (%s)", why.c_str());
    size_t after = 0;
    const adif::SpecVersion *versions = adif::specVersions(&after);
    const adif::EnumDef *mode = adif::findEnum("Mode");
    CHECK(after == before + 1 && std::string(versions[after - 1].name) == "3.1.9" && std::string(adif::specVersion()) == "3.1.9" &&
              adif::findField("TEST_NEW_FIELD") && adif::inSpecVersion(adif::findField("TEST_NEW_FIELD")->versions) &&
              adif::findField("CALL") && adif::inSpecVersion(adif::findField("CALL")->versions) && mode && adif::findEnumValue(*mode, "NEWMODE") &&
              adif::findEnumValue(*mode, "FT8") && adif::findBand("TESTBAND") && adif::findBand("20m"),
          "3.1.9 in the tables: its new field, mode and band, and everything 3.1.8 has");
    const std::string qso = std::string(kHeader) +
                            "<CALL:4>K1AB <QSO_DATE:8>20261108 <TIME_ON:4>1200 <BAND:3>20m <MODE:7>NEWMODE <TEST_NEW_FIELD:3>abc <EOR>\n";
    adif::LintOptions newer, older;
    older.specVersion = adif::findSpecVersion("3.1.8");
    adif::LintResult r9 = adif::lint(qso, newer), r8 = adif::lint(qso, older);
    CHECK(r9.errors == 0 && r8.errors > 0, "checked against 3.1.9 its new mode and field are fine (%zu errors); against 3.1.8 not (%zu)",
          (size_t)r9.errors, (size_t)r8.errors);
    CHECK(!su::install(y, &why), "installed once a run");
}

// MARK: - The settings registry

// The settings registry (adif_settings.h): each declaration's default and range, a family's entries, the editor's options (the
// head) read and written in the form the menu keeps them, unknown keys written back, dropped keys dropped, and every declaration once.
static void testSettings() {
    namespace st = adif::settings;
    int saves = 0;
    st::setSaver([&] { ++saves; });
    st::forgetAll();
    // Absent: each declaration's default.
    CHECK(st::colour.get() && !st::countCharacters.get() && st::radioFollow.get() && st::adifCheckWeekly.get(),
          "settings: flags absent read their defaults");
    CHECK(st::mapMarkerSize.get() == 1 && st::dbKeepSpotDays.get() == 30 && st::mapQuickView.get() == 0 && st::mapSpotsAgeAt.get() == 4,
          "settings: numbers absent read their defaults (%d %d %d %d)", st::mapMarkerSize.get(), st::dbKeepSpotDays.get(), st::mapQuickView.get(),
          st::mapSpotsAgeAt.get());
    CHECK(st::radioRigctld.get() == "127.0.0.1:4532" && st::clockZones.get() == "UTC,local" && st::mapListUnits.get() == "km" &&
              st::radioRigctld.text().empty(),
          "settings: text absent reads its default, its stored text empty");
    // Each flag's reading of a value the plugin never writes.
    st::mapArcs.setText("yes"), st::radioFollow.setText("yes"), st::mapPaths.setText("yes");
    CHECK(!st::mapArcs.get() && st::radioFollow.get() && !st::mapPaths.get(), "settings: \"yes\" is off for On and Off, on for OnUnless0");
    st::radioFollow.set(false);
    CHECK(!st::radioFollow.get() && st::radioFollow.text() == "0", "settings: a flag set off reads off, kept as 0");
    // Ranges applied when read; a reader's own default when empty.
    st::mapPalette.setText("9"), st::mapQuickView.setText("-5"), st::dbKeepSpotDays.setText("-2"), st::mapListHeight.setText("900.4");
    CHECK(st::mapPalette.get() == 4 && st::mapQuickView.get() == -1 && st::dbKeepSpotDays.get() == 0 && st::mapListHeight.get() == 600,
          "settings: ranges applied (%d %d %d %.1f)", st::mapPalette.get(), st::mapQuickView.get(), st::dbKeepSpotDays.get(),
          st::mapListHeight.get());
    st::mapPalette.setText("abc");
    CHECK(st::mapPalette.get() == 0 && st::mapSpotterStyle.get(3) == 3 && st::mapSpotsDxOnly.get(true),
          "settings: not a number reads 0; a reader's own default");
    st::mapSelectedWidth.setRounded(300.6);
    CHECK(st::mapSelectedWidth.text() == "301", "settings: a size kept rounded (%s)", st::mapSelectedWidth.text().c_str());
    // A family's entries.
    CHECK(st::shortcut.key("org.nextpad.adiflint.map") == "shortcut.org.nextpad.adiflint.map" &&
              st::clusterHost.key("c2") == "spotsCluster.c2.host" &&
              st::mapWfSaved.key("2") == "mapWf2Saved" && st::aidsLevel.key("Social") == "aidsLevelSocial",
          "settings: a family's keys are its prefix, what varies and its suffix");
    CHECK(st::clusterOn.get("c9") && !st::clusterNoSkimmer.get("c9") && st::clusterPort.get("c9") == 0,
          "settings: a family's entry absent reads its default");
    st::clusterPort.set("c9", 7300), st::clusterOn.set("c9", false), st::mapListColumns.setItems("3", {"CALL", "BAND"});
    CHECK(st::clusterPort.text("c9") == "7300" && !st::clusterOn.get("c9") && st::mapListColumns.text("3") == "CALL,BAND" &&
              st::mapListColumns.items("3").size() == 2,
          "settings: a family's entries kept");
    CHECK(st::declarationOf("spotsCluster.c9.port") == &st::clusterPort.spec() && st::declarationOf("spotsClusterIds") == &st::spotsClusterIds.spec &&
              st::declarationOf("application.a1.kind") == &st::application.spec && st::declarationOf("mapWf1Saved") == &st::mapWfSaved.spec() &&
              st::declarationOf("mapWf1mapGrid") == &st::mapWf.spec() && !st::declarationOf("noSuchKey"),
          "settings: a key named in stored data finds its declaration");
    st::removeUnder(st::clusterNode.spec, "c9");
    CHECK(st::clusterPort.text("c9").empty() && st::clusterOn.text("c9").empty(), "settings: a node's keys removed");
    // A declaration's place in the store, found once, follows a key added, set, removed and read again.
    bool before = st::mapGrid.get();
    st::mapGrid.set(false);
    bool set = st::mapGrid.get();
    st::remove({&st::mapGrid.spec});
    bool removed = st::mapGrid.get();
    st::read("mapGrid=0\n");
    CHECK(before && !set && removed && !st::mapGrid.get(), "settings: a read follows its key added, set, removed and read again");
    // A write that changes nothing saves nothing; an absent key set empty isn't kept.
    saves = 0;
    st::mapPalette.setText("abc"), st::mapHomeView.clear();
    CHECK(saves == 0, "settings: nothing saved when nothing changed (%d)", saves);
    st::mapPalette.set(2);
    CHECK(saves == 1, "settings: a change saves once (%d)", saves);
    // The head: written first, in order, whatever it holds; "1" on, anything else off; qsoFields' items without spaces.
    st::forgetAll();
    st::read("zzzNewer=5\nautoValidate=0\ncolour=yes\r\nqsoFields=CALL, ,QSO_DATE\nradioKind=icom\nradioFollow=0\n=x\nnoEquals\nmapPalette=1\nmapPalette=3\n");
    CHECK(!st::autoValidate.get() && !st::colour.get() && st::autocomplete.get() &&
              st::qsoFields.items() == std::vector<std::string>({"CALL", "QSO_DATE"}),
          "settings: the editor's options read as the menu read them");
    std::string w = st::written();
    CHECK(w == "autoValidate=0\ncolour=0\nautocomplete=1\ncountCharacters=0\ncheckAdx=1\ncheckLogOnOpen=0\nrecordPanel=0\nqsoCarryHidden=1\n"
               "qsoFields=CALL,QSO_DATE\nmapPalette=3\nradioFollow=0\nzzzNewer=5\n",
          "settings: written as ADIFLint.ini always was: the head, then the rest in byte order, an unknown key kept, a dropped one "
          "dropped, the last of a key's lines:\n%s",
          w.c_str());
    // radioFollow=0 is kept across a reload, though radioKind beside it is dropped.
    st::forgetAll();
    st::read(w);
    CHECK(!st::radioFollow.get() && st::written() == w, "settings: a saved radioFollow=0 is read back after a reload");
    // A value holding a line break isn't written; the parse the harness reads with is read()'s.
    st::mapWatch.setText("a\nb");
    CHECK(st::written() == w && st::parse(w).at("radioFollow") == "0" && st::parse("radioKind=1\n").empty(),
          "settings: a value holding a line break left out; parse as read keeps");
    // Every declaration once; the head's declarations in all().
    std::set<std::pair<std::string, std::string>> keys;
    bool once = true;
    for (const st::Spec *s : st::all()) once &= keys.insert({s->key, s->suffix}).second;
    CHECK(once && st::all().size() > 250 && st::writtenFirst().size() == 9, "settings: %zu declarations, each key once", st::all().size());
    // What a set-up keeps that no workflow does, and only that.
    bool setUp = true;
    for (const st::Spec *s : st::all()) setUp &= !((s->groups & st::kKeptBySetup) && (s->groups & st::kKeptByWorkflow));
    CHECK(setUp, "settings: a key kept by a workflow isn't marked as kept by a set-up too (a set-up keeps every workflow's)");
    st::forgetAll();
    st::setSaver(nullptr);
}

// What follows from the declarations: a change told once (none for a value written as it was), a Batch's changes once, each Reset
// putting back exactly its declarations, the moved keys removed by their owner; and the groups' lists equal to the lists pinned
// here, so that a change to one is made on purpose.
static void testSettingsFollow() {
    namespace st = adif::settings;
    struct Told {
        std::vector<std::vector<std::string>> posts;  // each tell's keys
        std::vector<unsigned> madeBy;
    } told;
    st::setSaver([] {});
    st::setTeller([&](const std::vector<st::Change> &changes, unsigned madeBy) {
        std::vector<std::string> keys;
        for (const st::Change &c : changes) keys.push_back(c.key + (c.setting ? "" : "?"));
        told.posts.push_back(keys);
        told.madeBy.push_back(madeBy);
    });
    auto keysOf = [](const std::vector<const st::Spec *> &specs) {
        std::vector<std::string> out;
        for (const st::Spec *s : specs) out.push_back(s->key);
        return out;
    };
    auto sorted = [](std::vector<std::string> v) {
        std::sort(v.begin(), v.end());
        return v;
    };
    st::forgetAll();
    // One change, one tell, naming its declaration; the same value again, none; a removal, one.
    st::mapPalette.set(2);
    st::mapPalette.set(2);
    st::mapPalette.setText("2");
    CHECK(told.posts.size() == 1 && told.posts[0] == std::vector<std::string>{"mapPalette"} && told.madeBy[0] == 0,
          "settings: a change told once, naming its declaration; written as it was, nothing told (%zu)", told.posts.size());
    told = {};
    st::mapHomeView.clear();  // absent, kept empty: no change
    st::clusterHost.setText("c7", "dx.example.net");
    st::setTextNamed("mapWf1mapGrid", "1");
    st::setTextNamed("zzzNewer", "5");  // a newer version's key: kept, no declaration to tell
    CHECK(told.posts.size() == 2 && told.posts[0] == std::vector<std::string>{"spotsCluster.c7.host"} &&
              told.posts[1] == std::vector<std::string>{"mapWf1mapGrid"},
          "settings: a family's entry and a key named in stored data told by their keys; an unknown key not told (%zu)", told.posts.size());
    told = {};
    // A Batch: told once when the outermost ends, each change once, in the order first made.
    {
        st::Batch outer;
        st::mapPalette.set(3);
        {
            st::Batch inner(st::kKeptBySetup);
            st::mapGrid.set(false);
            st::mapPalette.set(1);
        }
        CHECK(told.posts.empty(), "settings: nothing told while a Batch lives");
    }
    CHECK(told.posts.size() == 1 && told.posts[0] == std::vector<std::string>({"mapPalette", "mapGrid"}) &&
              told.madeBy[0] == st::kKeptBySetup,
          "settings: a Batch's changes told once, in the order made, with what made them (%zu)", told.posts.size());
    told = {};
    { st::Batch none; }
    CHECK(told.posts.empty(), "settings: a Batch with no change tells nothing");
    // A Batch saves the file once, when the outermost ends, before its changes are told; a Reset is one Batch; none changed, no save.
    {
        int saves = 0;
        size_t toldAtSave = SIZE_MAX;
        st::setSaver([&] {
            ++saves;
            toldAtSave = told.posts.size();
        });
        {
            st::Batch outer;
            st::mapPalette.set(4);
            st::mapGrid.set(true);
            {
                st::Batch inner;
                st::mapArcs.set(true);
            }
            CHECK(saves == 0, "settings: nothing saved while a Batch lives (%d saves)", saves);
        }
        CHECK(saves == 1 && toldAtSave == 0 && told.posts.size() == 1, "settings: a Batch saved once, before its changes are told (%d saves)",
              saves);
        saves = 0;
        st::reset(st::kResetByMapDisplay);
        CHECK(saves == 1, "settings: Map Display's Reset saves once (%d saves)", saves);
        saves = 0;
        { st::Batch none; }
        st::mapPalette.setText(st::mapPalette.text());
        CHECK(saves == 0, "settings: a Batch with no change, and a value written as it was, save nothing (%d saves)", saves);
        st::setSaver([] {});
        told = {};
    }
    // Each Reset puts back exactly its declarations, told once as its own; the rest stays.
    st::forgetAll();
    for (const st::Spec *s : st::all())
        if (!*s->varies && s->type != st::Type::record && s->state != st::State::dropped) st::setTextOf(*s, "7");
    told = {};
    st::reset(st::kResetByMapDisplay);
    std::vector<std::string> emptied;
    for (const auto &[key, value] : st::kept())
        if (value.empty()) emptied.push_back(key);
    // Map Display's Reset to Defaults: its keys, pinned (Settings/Pages/MapDisplayPage.mm).
    const std::vector<std::string> kMapDisplayWas = {
        "mapPalette",       "mapMarkerSize",   "mapMarkerShape",   "mapContactMarker", "mapSquareFill",    "mapAreaShade",     "mapLineStyle",
        "mapLineWidth",     "mapLineOpacity",  "mapArcs",          "mapLegend",        "mapLegendLayout",  "mapSpotRate",      "mapTextSize",
        "mapHatch",         "mapRings",        "mapDayNight",      "mapGreyLine",      "mapSunTime",       "mapSpotters",      "mapSpotterStyle",
        "mapSpotLineStyle", "mapSpotLabelMode", "mapSpotLabelFreq", "mapSpotLabelAge", "mapSpotLabelTime", "mapSpotLabelSnr",  "mapSpotFade",
        "mapParkOutlines",  "mapReference",    "mapSpotlight",     "mapFlags",         "mapSpotsKept",    "mapSatelliteHeight",
        "mapSatelliteTrackLength", "mapSatelliteTrackStyle", "mapSatelliteTrackWidth", "mapSatelliteTrackColour"};
    std::vector<std::string> missing, extra, was = sorted(kMapDisplayWas), now = sorted(emptied);
    std::set_difference(was.begin(), was.end(), now.begin(), now.end(), std::back_inserter(missing));
    std::set_difference(now.begin(), now.end(), was.begin(), was.end(), std::back_inserter(extra));
    auto joined = [](const std::vector<std::string> &v) {
        std::string s;
        for (const std::string &k : v) s += " " + k;
        return s.empty() ? std::string(" none") : s;
    };
    CHECK(missing.empty() && extra.empty() && told.posts.size() == 1 && told.posts[0].size() == kMapDisplayWas.size() &&
              told.madeBy[0] == st::kResetByMapDisplay,
          "settings: Map Display's Reset puts back exactly base40's 32 keys and Spots kept (views 2), told once as its Reset, the rest "
          "left (not put back:%s; put back too:%s)",
          joined(missing).c_str(), joined(extra).c_str());
    // The Map's Clear, More Filters' Clear These Filters (PlaceFilters.mm) and Reset Columns (MapList.mm): their keys, pinned.
    const std::vector<std::string> kPlaces = {"mapFilterContinents", "mapFilterDxcc",    "mapFilterCq",   "mapFilterItu",      "mapFilterStates",
                                              "mapFilterCounties",   "mapFilterRegions", "mapFilterPota", "mapFilterWithinKm", "mapFilterRecords"};
    std::vector<std::string> more = kPlaces;
    more.push_back("mapSpotsStations"), more.push_back("mapSpotsSpotters");
    std::vector<std::string> cleared = kPlaces;
    cleared.push_back("mapFilterSatellite"), cleared.push_back("mapFilterSatelliteState");  // views 2's, in the filter bar rather than More Filters
    CHECK(keysOf(st::inGroup(st::kResetByMapClear)) == cleared && sorted(keysOf(st::inGroup(st::kResetByMoreFilters))) == sorted(more) &&
              keysOf(st::inGroup(st::kResetByListColumns)) == std::vector<std::string>({"mapListColumns", "mapListSort"}),
          "settings: the Map's Clear, More Filters' Clear These Filters and Reset Columns put back base40's keys");
    st::mapListColumns.setText("3", "CALL"), st::mapListSort.setText("3", "-CALL"), st::mapListColumns.setText("4", "BAND");
    told = {};
    st::reset(st::kResetByListColumns, "3");
    CHECK(st::mapListColumns.text("3").empty() && st::mapListSort.text("3").empty() && st::mapListColumns.text("4") == "BAND" &&
              told.posts.size() == 1 && told.posts[0].size() == 2,
          "settings: Reset Columns puts back its list kind's columns and sort, told once, and leaves the other kinds'");
    // A migration's moved keys, by their owner.
    st::forgetAll();
    st::read("spotsCluster=1\nspotsClusterHost=h\nspotsClusterPort=7300\nspotsClusterLogin=l\nspotsClusterCommands=c\nspotsClustersMoved=0\n"
             "spotsCluster.c1.host=h\naccounts=a,b\nlookupDefault=qrz\naccountOn1:x=0\nmapPalette=1\n");
    st::removeMoved(st::Owner::spotSources);
    st::removeMoved(st::Owner::accounts);
    std::vector<std::string> left;
    for (const auto &[key, value] : st::kept()) left.push_back(key);
    CHECK(left == std::vector<std::string>({"mapPalette", "spotsCluster.c1.host", "spotsClustersMoved"}),
          "settings: the single node's and the accounts' moved keys removed by their owners, the rest left:%s", joined(left).c_str());
    // The keys a workflow keeps (Workflows.mm's workflowKeys), a set-up's (settings::setupKeys: those, and the keys the operating styles
    // of earlier versions set) and what a Quick View keeps besides its workflow's, each pinned.
    const std::vector<std::string> kWorkflowWas = {
        "mapContacts",      "mapPaths",        "mapMine",         "mapColorBy",    "mapListKind",     "mapQuickView",     "mapGreyLine",
        "mapDayNight",      "mapSpotsDxOnly",  "mapSquares",    "mapGrid",         "mapLabels",        "mapDxcc",
        "mapCountries",     "mapCountryLabels", "mapShowStates",  "mapUsStates",   "mapStateLabels",  "mapShowCounties",  "mapCounties",
        "mapCountyLabels",  "mapShowCq",       "mapCqZones",      "mapCqLabels",   "mapShowItu",      "mapItuZones",      "mapItuLabels",
        "mapShowPota",      "mapPota",         "mapPotaLabels",   "mapShowIota",   "mapIota",         "mapIotaLabels",    "mapCities",
        "mapCityLabels",    "mapShowSpots",    "mapSpotLines",    "mapSpotLabels"};
    std::vector<std::string> workflow = keysOf(st::inGroup(st::kKeptByWorkflow));
    CHECK(sorted(workflow) == sorted(kWorkflowWas),
          "settings: the declarations a workflow keeps are base40's workflowKeys, less mapSpotsProgram (bv-14: the hunt) (%zu)",
          workflow.size());
    std::set<std::string> ownedWas(kWorkflowWas.begin(), kWorkflowWas.end());
    // and the styles' defaults named, as earlier versions had them.
    for (const char *k : {"mapWorkflow", "mapPalette", "mapSolar", "mapAurora", "mapBeacons", "mapTextSize", "mapRings"})
        ownedWas.insert(k);
    CHECK(st::setupKeys() == std::vector<std::string>(ownedWas.begin(), ownedWas.end()),
          "settings: a set-up's keys are base40's styleKeys, in key order (%zu)", st::setupKeys().size());
    const std::vector<std::string> kViewWas = {"mapFilterContinents", "mapFilterDxcc",    "mapFilterCq",   "mapFilterItu",      "mapFilterStates",
                                               "mapFilterCounties",   "mapFilterRegions", "mapFilterPota", "mapFilterWithinKm", "mapFilterRecords",
                                               "mapFilterSatellite", "mapFilterSatelliteState", "mapFilterParks",      "mapDateFrom",      "mapDateTo"};
    CHECK(keysOf(st::inGroup(st::kKeptByView)) == kViewWas,
          "settings: what a Quick View keeps besides its workflow's is base40's kViewFilters, in order");
    // The workflows' first values, pinned.
    auto preset = [](const st::Preset *p, size_t n) {
        std::string s;
        for (size_t i = 0; i < n; ++i) s += std::string(p[i].setting->key) + "=" + p[i].value + ";";
        return s;
    };
    CHECK(preset(st::kOnAirFirst, std::size(st::kOnAirFirst)) ==
              "mapShowSpots=1;mapSpotLines=0;mapSpotLabels=1;mapSquares=0;mapGrid=0;mapLabels=0;mapDxcc=1;mapCountries=0;mapShowPota=1;mapPota=0;"
              "mapShowStates=0;mapUsStates=0;mapShowCounties=0;mapCounties=0;mapShowCq=0;mapCqZones=0;mapShowItu=0;mapItuZones=0;mapShowIota=0;"
              "mapIota=0;mapCities=0;mapContacts=0;mapPaths=0;mapMine=1;mapColorBy=0;mapListKind=3;mapQuickView=0;mapGreyLine=1;mapDayNight=0;",
          "settings: On the Air's first values are base40's, in order");
    std::vector<std::string> monitor;
    for (const st::Spec *s : st::kMonitorSetUp) monitor.push_back(s->key);
    CHECK(monitor == std::vector<std::string>({"monitorTarget", "monitorWsjtx", "monitorAdif", "monitorN1mm", "monitorTcp", "monitorMaclogger",
                                               "monitorFiles", "monitorAutoStart", "radioSource"}),
          "settings: the keys that say Monitor was set up are base40's");
    st::setTeller(nullptr);
    st::setSaver(nullptr);
    st::forgetAll();
}

// A declaration's default and range or values, as the printed table and the pins say them.
static std::string settingsDefault(const adif::settings::Spec &s) {
    namespace st = adif::settings;
    if (s.type == st::Type::flag) return s.flag == st::FlagDefault::off ? "off" : s.flag == st::FlagDefault::on ? "on" : "on unless 0";
    if (s.type == st::Type::number) return std::to_string(s.byNumber);
    return s.type == st::Type::record ? "" : s.byDefault;
}
static std::string settingsRange(const adif::settings::Spec &s) {
    namespace st = adif::settings;
    if (s.type == st::Type::number || s.type == st::Type::decimal)
        return s.low <= s.high ? std::to_string(s.low) + "..." + std::to_string(s.high) : "";
    if (s.type == st::Type::choice) return s.values;
    if (s.type == st::Type::list) return std::string("separator ") + (s.values[0] == ',' ? "\",\"" : s.values[0] == ';' ? "\";\"" : "\"|\"");
    return s.state == st::State::stored || s.state == st::State::dropped ? s.values : "";
}

// The registry as a Markdown table, a row a declaration (adif_tests --settings-table): docs/SETTINGS_KEYS.md is made from it.
static std::string settingsTable() {
    namespace st = adif::settings;
    auto type = [](st::Type t) {
        switch (t) {
            case st::Type::flag: return "flag";
            case st::Type::number: return "number";
            case st::Type::decimal: return "decimal";
            case st::Type::choice: return "choice";
            case st::Type::list: return "list";
            case st::Type::json: return "JSON";
            case st::Type::text: return "text";
            case st::Type::record: return "record";
        }
        return "";
    };
    auto kind = [](st::Kind k) { return k == st::Kind::setting ? "setting" : k == st::Kind::view ? "view state" : "internal"; };
    auto state = [](st::State s) {
        return s == st::State::live ? "" : s == st::State::moved ? "moved" : s == st::State::dropped ? "dropped" : "stored";
    };
    auto cell = [](std::string s) {
        std::string out;
        for (char c : s) out += c == '|' ? std::string("\\|") : std::string(1, c);
        return out;
    };
    std::string out = "| Key or family | Kind | Type | Default | Range or values | Owner | Settings page | Panel or window | Kept by | Reset by | State |\n"
                      "|---|---|---|---|---|---|---|---|---|---|---|\n";
    for (const st::Spec *s : st::all()) {
        std::string key = std::string("`") + s->key + (*s->varies ? std::string("…") + s->suffix : std::string()) + "`";
        if (*s->varies) key += std::string(" (") + s->varies + ")";
        std::string def = settingsDefault(*s), range = settingsRange(*s);
        // Its groups: what else keeps it (a workflow, a set-up, a Quick View) and the Reset that puts it back, each a list.
        auto names = [&](std::initializer_list<std::pair<unsigned, const char *>> groups) {
            std::string out;
            for (const auto &[bit, name] : groups)
                if (s->groups & bit) out += (out.empty() ? "" : ", ") + std::string(name);
            return out;
        };
        std::string keeps = names({{st::kKeptByWorkflow, "workflow"}, {st::kKeptBySetup, "set-up"}, {st::kKeptByView, "Quick View"}});
        std::string resets = names({{st::kResetByMapDisplay, st::resetName(st::kResetByMapDisplay)},
                                    {st::kResetByMapClear, st::resetName(st::kResetByMapClear)},
                                    {st::kResetByMoreFilters, st::resetName(st::kResetByMoreFilters)},
                                    {st::kResetByListColumns, st::resetName(st::kResetByListColumns)},
                                    {st::kResetByToolWindows, st::resetName(st::kResetByToolWindows)}});
        for (const std::string &c : {cell(key), std::string(kind(s->kind)), std::string(type(s->type)), cell(def), cell(range),
                                      std::string(st::ownerName(s->owner)), std::string(s->page), std::string(s->panel), keeps, cell(resets),
                                      std::string(state(s->state))})
            out += "| " + c + " ";
        out += "|\n";
    }
    return out;
}
static int printSettingsTable() {
    std::fputs(settingsTable().c_str(), stdout);
    return 0;
}

// The store's thread check, in every build: each way into the store tells it what was done to which key, so the plugin's Debug
// build can assert the main thread there; with none set, nothing is told.
static std::vector<std::string> gStoreReached;
static void testSettingsThreadCheck() {
    namespace st = adif::settings;
    st::setSaver([] {});
    st::forgetAll();
    st::setThreadCheck([](const char *key, const char *doing) { gStoreReached.push_back(std::string(key) + " " + doing); });
    auto told = [](const std::function<void()> &doIt, const std::string &said) {
        gStoreReached.clear();
        doIt();
        return std::find(gStoreReached.begin(), gStoreReached.end(), said) != gStoreReached.end();
    };
    CHECK(told([] { (void)st::mapPalette.get(); }, "mapPalette read"), "settings' thread check: a declaration's read");
    CHECK(told([] { (void)st::clusterPort.get("c4"); }, "spotsCluster.c4.port read"), "settings' thread check: a family's entry read");
    CHECK(told([] { (void)st::textNamed("mapWf1mapGrid"); }, "mapWf1mapGrid read"), "settings' thread check: a key named in stored data read");
    CHECK(told([] { st::mapPalette.set(2); }, "mapPalette written"), "settings' thread check: a declaration written");
    CHECK(told([] { st::clusterPort.set("c4", 7300); }, "spotsCluster.c4.port written"), "settings' thread check: a family's entry written");
    CHECK(told([] { st::setTextNamed("mapWf1mapGrid", "1"); }, "mapWf1mapGrid written"), "settings' thread check: a named key written");
    CHECK(told([] { st::remove({&st::mapPalette.spec}); }, " removed"), "settings' thread check: declarations removed");
    CHECK(told([] { st::removeUnder(st::clusterNode.spec, "c4"); }, "spotsCluster.c4. removed"), "settings' thread check: a record's entry removed");
    CHECK(told([] { st::Batch batch; }, " a Batch made") && told([] { st::Batch batch; }, " a Batch ended"),
          "settings' thread check: a Batch made and ended");
    CHECK(told([] { st::read("mapGrid=0\n"); }, " the file read"), "settings' thread check: the file read");
    st::setThreadCheck(nullptr);
    gStoreReached.clear();
    (void)st::mapGrid.get();
    st::mapGrid.set(true);
    CHECK(gStoreReached.empty(), "settings' thread check: none set, nothing told (%zu)", gStoreReached.size());
    st::forgetAll();
    st::setSaver(nullptr);
}

// docs/SETTINGS_KEYS.md is what the registry prints: its hand-written header, the marker line and a blank line, then the table
// exactly. A declaration changed without the doc fails here.
static void testSettingsDoc() {
    std::string doc;
    {
        std::FILE *f = std::fopen(ADIFLINT_SOURCE_DIR "/docs/SETTINGS_KEYS.md", "rb");
        char buf[65536];
        size_t n;
        while (f && (n = std::fread(buf, 1, sizeof buf, f)) > 0) doc.append(buf, n);
        if (f) std::fclose(f);
    }
    const std::string marker = "<!-- Printed by adif_tests --settings-table below this line. -->\n\n";
    size_t at = doc.find(marker);
    std::string printed = at == std::string::npos ? std::string() : doc.substr(at + marker.size()), table = settingsTable();
    size_t line = 1, i = 0;
    while (i < printed.size() && i < table.size() && printed[i] == table[i]) line += printed[i++] == '\n';
    std::string why = at == std::string::npos ? ": it has no marker line"
                      : printed == table          ? ""
                                                  : ": the table's line " + std::to_string(line) + " differs; print it again into the doc";
    CHECK(at != std::string::npos && printed == table, "docs/SETTINGS_KEYS.md is the registry as adif_tests --settings-table prints it, below "
          "its marker line%s", why.c_str());
}

// Every declaration's default and range as a user sees them: a change to one fails here, naming its key, so it is made on
// purpose (and this list with it).
static void testSettingsPinned() {
    struct Pin {
        const char *key, *suffix, *byDefault, *range;
    };
    static const Pin kPins[] = {
        {"autoValidate", "", "on", ""},
        {"colour", "", "on", ""},
        {"autocomplete", "", "on", ""},
        {"countCharacters", "", "off", ""},
        {"checkAdx", "", "on", ""},
        {"checkLogOnOpen", "", "off", ""},
        {"recordPanel", "", "off", ""},
        {"qsoCarryHidden", "", "on", ""},
        {"qsoFields", "", "", "separator \",\""},
        {"adifVersion", "", "", "|file|3.1.x"},
        {"adifCheckWeekly", "", "on unless 0", ""},
        {"adifCheckedAt", "", "0", ""},
        {"adifUpdateNote", "", "", ""},
        {"satelliteElementsNextAt", "", "0", ""},
        {"satelliteCatalogNextAt", "", "0", ""},
        {"satelliteReportsNextAt", "", "0", ""},
        {"satelliteReportNamesNextAt", "", "0", ""},
        {"satelliteMoreNextAt", "", "0", ""},
        {"satelliteTransmittersNextAt", "", "0", ""},
        {"panelSort", "", "", ""},
        {"qsoFoldsOpen", "", "", "separator \",\""},
        {"qsoLookup", "", "", "off|country|qrz|hamqth"},
        {"qsoProfile", "", "", ""},
        {"spotClusterOnLog", "", "off", ""},
        {"spotPotaOnLog", "", "off", ""},
        {"spotClubsotaOnLog", "", "off", ""},
        {"spotHrdlogOnLog", "", "off", ""},
        {"spotOpenHamClockOnLog", "", "off", ""},
        {"aidsOpportunities", "", "on unless 0", ""},
        {"aidsScriptsMode", "", "", "|phone|cw|rtty|psk|js8"},
        {"aidsDismissed", "", "", "separator \",\""},
        {"aidsTextSize", "", "small", "small|medium|large"},
        {"aidsLayout", "", "list", "list|cards|display"},
        {"aidsFont", "", "system", "system|rounded|monospaced|serif"},
        {"aidsColour", "", "plain", "plain|style|accent|green|amber|blue"},
        {"aidsLevel", "", "", "off|minimal|standard|more"},
        {"aidsTiming", "", "", "pauses|after|manual"},
        {"aidsTopicsOff", "", "", "separator \",\""},
        {"aidsHistory", "", "", "0|1|3|10"},
        {"contactMapSpotInfo", "", "on unless 0", ""},
        {"staticMapSize", "", "fill", "fill|small|medium|large"},
        {"staticMapShow", "", "contact", "separator \",\""},
        {"staticMapOverlays", "", "", "separator \",\""},
        {"staticMapRegion", "", "", "|world|na|sa|eu|af|as|oc|mine"},
        {"staticMapMyRegion", "", "", ""},
        {"staticMapSpotsColour", "", "", "|red|orange|yellow|green|mint|teal|blue|purple|pink|brown|gray"},
        {"staticMapChosenColour", "", "", "|red|orange|yellow|green|mint|teal|blue|purple|pink|brown|gray"},
        {"staticMapHistoryColour", "", "", "|red|orange|yellow|green|mint|teal|blue|purple|pink|brown|gray"},
        {"tableHidden", "", "", "separator \",\""},
        {"tableLotw", "", "off", ""},
        {"tableSort", "", "", ""},
        {"tableButtonsHidden", "", "off", ""},
        {"tableFiltersHidden", "", "off", ""},
        {"tablePanels", "", "details,map", "separator \",\""},
        {"tableSummary", "", "glance,confirmed,overtime,bands,entities", "separator \",\""},
        {"tableAwards", "", "auto", "separator \",\""},
        {"tableAwardsShown", "", "dxcc,was,waz,vucc,pota", "separator \",\""},
        {"tableAwardsBands", "", "", "separator \",\""},
        {"tableToolbarAdded", "", "", "separator \",\""},
        {"tableSideWidth", "", "300", "200...900"},
        {"tableSidePlace", "", "above", "above|below"},
        {"tableSideShare", "", "40", "15...85"},
        {"tableRecent", "", "", "separator \"|\""},
        {"spotsProgram", "", "", "the program the Spots panel listed"},
        {"spotsSpotholeProgram", "", "", "Spothole's program the Spots panel showed"},
        {"huntTicks", "", "", "separator \",\""},
        {"huntNeeded", "", "all", "all|first|only"},
        {"spotsFiltersHidden", "", "off", ""},
        {"spotsButtonsHidden", "", "off", ""},
        {"spotsColumns", "", "", "separator \",\""},
        {"clockZones", "", "UTC,local", "separator \",\""},
        {"clockLooks", "", "", ""},
        {"consoleLayout", "", "", ""},
        {"consoleLayoutPreset", "", "", ""},
        {"consoleLayouts", "", "", ""},
        {"consoleLayoutsAdjusted", "", "", ""},
        {"consoleStyleLayout", "", "", ""},
        {"consoleStyleLayoutsMoved", "", "off", ""},
        {"stylesArrangePanels", "", "", "whether a style arranged the panels"},
        {"layoutPreset", "", "0", ""},
        {"layoutItemsV3", "", "", "separator \",\""},
        {"mapSidebar", "", "off", ""},
        {"mapList", "", "off", ""},
        {"mapSelected", "", "off", ""},
        {"mapWorkflow", "", "0", "0...1"},
        {"mapQuickView", "", "0", "-1...99"},
        {"mapUserViews", "", "", ""},
        {"mapWf", "", "", ""},
        {"mapWf", "Saved", "off", ""},
        {"mapSetup", "", "", ""},
        {"mapSetup", "Saved", "off", ""},
        {"mapSetupInForce", "", "0", "0...1"},
        {"mapSetupStyle", "", "", "the operating style the Operating set-up was set up for"},
        {"mapOperatingStyle", "", "", "social|chasing|contest|portable"},
        {"mapStyle", "", "", ""},
        {"mapColorBy", "", "0", "0...4"},
        {"mapListKind", "", "0", "0...7"},
        {"mapListFrom", "", "0", "0...2"},
        {"mapListGrid", "", "", ""},
        {"mapListUnits", "", "km", "mi|km"},
        {"mapListPageSize", "", "0", ""},
        {"mapListWithin", "", "0", ""},
        {"mapListColumns", "", "", "separator \",\""},
        {"mapListSort", "", "", ""},
        {"mapListHeight", "", "", "0...600"},
        {"mapSidebarWidth", "", "", "0...380"},
        {"mapSelectedWidth", "", "", "0...480"},
        {"mapSectionsClosed", "", "", "separator \",\""},
        {"mapSectionsOpen", "", "", "separator \",\""},
        {"mapSidebarOrder", "", "", "separator \",\""},
        {"mapPanelOrder", "", "", "separator \",\""},
        {"mapLayerGroupsClosed", "", "", "separator \",\""},
        {"mapDetailsOpen", "", "off", ""},
        {"mapRecentClosed", "", "off", ""},
        {"mapBandsClosed", "", "off", ""},
        {"mapAwardsClosed", "", "off", ""},
        {"mapLegendHidden", "", "", "separator \",\""},
        {"mapFilterBar", "", "on", ""},
        {"mapToolbarAdded", "", "", "separator \",\""},
        {"mapHomeView", "", "", "separator \",\""},
        {"mapWatch", "", "", ""},
        {"mapWatchSatellites", "", "", "separator \",\""},
        {"mapProjection", "", "0", "0...3"},
        {"mapTerrain", "", "0", "0...2"},
        {"mapTerrainStrength", "", "0", "0...1"},
        {"mapHiddenPrograms", "", "", "separator \",\""},
        {"mapHiddenProgramsSet", "", "", ""},
        {"mapHiddenProgramsBefore", "", "", "separator \",\""},
        {"mapSquares", "", "on", ""},
        {"mapGrid", "", "on", ""},
        {"mapLabels", "", "on", ""},
        {"mapDxcc", "", "on", ""},
        {"mapCountries", "", "off", ""},
        {"mapCountryLabels", "", "on", ""},
        {"mapShowStates", "", "off", ""},
        {"mapUsStates", "", "off", ""},
        {"mapStateLabels", "", "on", ""},
        {"mapShowCounties", "", "off", ""},
        {"mapCounties", "", "off", ""},
        {"mapCountyLabels", "", "on", ""},
        {"mapShowCq", "", "off", ""},
        {"mapCqZones", "", "off", ""},
        {"mapCqLabels", "", "on", ""},
        {"mapShowItu", "", "off", ""},
        {"mapItuZones", "", "off", ""},
        {"mapItuLabels", "", "on", ""},
        {"mapShowPota", "", "on", ""},
        {"mapPota", "", "off", ""},
        {"mapPotaLabels", "", "on", ""},
        {"mapParks", "", "on", ""},
        {"mapShowIota", "", "off", ""},
        {"mapIota", "", "off", ""},
        {"mapIotaLabels", "", "on", ""},
        {"mapCities", "", "off", ""},
        {"mapCityLabels", "", "on", ""},
        {"mapShowSpots", "", "off", ""},
        {"mapSpotLines", "", "off", ""},
        {"mapSpotLabels", "", "on", ""},
        {"mapShowNewQso", "", "on", ""},
        {"mapSatellites", "", "off", ""},
        {"mapSatelliteLabels", "", "on", ""},
        {"mapSatelliteTracks", "", "off", ""},
        {"mapSatelliteCoverage", "", "off", ""},
        {"mapSatelliteFootprint", "", "", "whether the chosen satellite's footprint showed"},
        {"mapSatelliteTrack", "", "", "whether the chosen satellite's track showed"},
        {"mapSatellitesInOrbit", "", "", "whether satellites stood at their height"},
        {"mapContacts", "", "off", ""},
        {"mapPaths", "", "off", ""},
        {"mapMine", "", "on", ""},
        {"mapGreyLine", "", "off", ""},
        {"mapDayNight", "", "off", ""},
        {"mapSolar", "", "off", ""},
        {"mapAurora", "", "off", ""},
        {"mapBeacons", "", "off", ""},
        {"mapSpotHeat", "", "off", ""},
        {"mapFilterContinents", "", "", "separator \",\""},
        {"mapFilterDxcc", "", "", "separator \";\""},
        {"mapFilterCq", "", "", "separator \",\""},
        {"mapFilterItu", "", "", "separator \",\""},
        {"mapFilterStates", "", "", "separator \",\""},
        {"mapFilterCounties", "", "", "separator \";\""},
        {"mapFilterRegions", "", "", "separator \",\""},
        {"mapFilterPota", "", "", "separator \",\""},
        {"mapFilterWithinKm", "", "", ""},
        {"mapFilterRecords", "", "0", "0...3"},
        {"mapFilterSatellite", "", "", ""},
        {"mapFilterSatelliteState", "", "", ""},
        {"mapFilterParks", "", "off", ""},
        {"mapDateFrom", "", "", ""},
        {"mapDateTo", "", "", ""},
        {"mapSpotsAgeAt", "", "4", "0...9"},
        {"mapSpotsHidden", "", "", "separator \",\""},
        {"mapSpotsOnly", "", "off", ""},
        {"mapSpotsOnlyCall", "", "", ""},
        {"mapSpotsProgram", "", "", "|-|POTA|a program"},
        {"mapSpotsDxOnly", "", "off", ""},
        {"mapSpotsStations", "", "", "separator \",\""},
        {"mapSpotsSpotters", "", "", "separator \",\""},
        {"mapParkPlaces", "", "", "separator \",\""},
        {"mapParkCounties", "", "", "separator \";\""},
        {"mapPalette", "", "0", "0...4"},
        {"mapMarkerSize", "", "1", "0...3"},
        {"mapMarkerShape", "", "0", "0...2"},
        {"mapContactMarker", "", "0", "0...2"},
        {"mapSquareFill", "", "0", "0...2"},
        {"mapAreaShade", "", "1", "0...2"},
        {"mapHatch", "", "off", ""},
        {"mapLineStyle", "", "0", "0...2"},
        {"mapLineWidth", "", "1", "0...2"},
        {"mapLineOpacity", "", "1", "0...2"},
        {"mapArcs", "", "on", ""},
        {"mapSpotterStyle", "", "2", "0...3"},
        {"mapSpotLineStyle", "", "0", "0...2"},
        {"mapSpotLabelMode", "", "on", ""},
        {"mapSpotLabelFreq", "", "off", ""},
        {"mapSpotLabelAge", "", "on", ""},
        {"mapSpotLabelTime", "", "off", ""},
        {"mapSpotLabelSnr", "", "on", ""},
        {"mapSpotFade", "", "on", ""},
        {"mapSpotRate", "", "off", ""},
        {"mapSpotsKept", "", "0", "0...4"},
        {"mapSpotters", "", "0", "0...2"},
        {"mapParkOutlines", "", "0", "0...1"},
        {"mapSunTime", "", "0", "0...1"},
        {"mapSatelliteHeight", "", "0", "0...2"},
        {"mapSatelliteTrackLength", "", "0", "0...2"},
        {"mapSatelliteTrackStyle", "", "1", "0...2"},
        {"mapSatelliteTrackWidth", "", "1", "0...2"},
        {"mapSatelliteTrackColour", "", "0", "0...11"},
        {"mapReference", "", "1", "0...2"},
        {"mapLegend", "", "1", "0...4"},
        {"mapLegendLayout", "", "0", "0...1"},
        {"mapTextSize", "", "0", "0...1"},
        {"mapFlags", "", "on", ""},
        {"mapSpotlight", "", "off", ""},
        {"mapRings", "", "off", ""},
        {"mapStyleGroupsOpen", "", "", "Map Appearance's cards open"},
        {"monitorAutoStart", "", "off", ""},
        {"monitorRemote", "", "off", ""},
        {"monitorTarget", "", "", ""},
        {"activityButtonsHidden", "", "off", ""},
        {"monitorFileOffsets", "", "", "separator \"|\""},
        {"monitorWsjtx", "", "on", ""},
        {"monitorWsjtxPort", "", "0", ""},
        {"monitorAdif", "", "on", ""},
        {"monitorAdifPort", "", "0", ""},
        {"monitorN1mm", "", "off", ""},
        {"monitorN1mmPort", "", "0", ""},
        {"monitorTcp", "", "off", ""},
        {"monitorTcpPort", "", "0", ""},
        {"monitorMaclogger", "", "off", ""},
        {"monitorMacloggerPort", "", "0", ""},
        {"monitorFiles", "", "", "separator \"|\""},
        {"monitorMulticast", "", "", ""},
        {"applications", "", "", "separator \",\""},
        {"application.", "", "", ""},
        {"applicationsMoved", "", "off", ""},
        {"syncPipelines", "", "", "separator \",\""},
        {"sync.", "", "", ""},
        {"radioSource", "", "", "|rigctld|maclogger|n1mm"},
        {"radioRigctld", "", "127.0.0.1:4532", ""},
        {"radioFollow", "", "on unless 0", ""},
        {"radioKind", "", "", "the removed radio connection"},
        {"radioHost", "", "", "the removed radio connection"},
        {"radioPort", "", "", "the removed radio connection"},
        {"stationCall", "", "", ""},
        {"stationGrid", "", "", ""},
        {"logsFolder", "", "", ""},
        {"profileDefault", "", "", ""},
        {"activationActive", "", "off", ""},
        {"activationProgram", "", "", ""},
        {"activationRefs", "", "", "separator \",\""},
        {"activationLog", "", "", ""},
        {"activationFolder", "", "", ""},
        {"trackerProgram", "", "", ""},
        {"potaFolder", "", "", ""},
        {"potaStation", "", "", ""},
        {"contestActive", "", "off", ""},
        {"contestStopped", "", "off", ""},
        {"contestPreset", "", "", "FD|WFD|SERIAL|DEF"},
        {"contestDef", "", "", ""},
        {"contestId", "", "", ""},
        {"contestParty", "", "", ""},
        {"contestSent", "", "", ""},
        {"tqslPath", "", "", ""},
        {"eqslNickname", "", "", ""},
        {"clublogCall", "", "", ""},
        {"wavelogStation", "", "", ""},
        {"tqslLocation", "", "", ""},
        {"tqslCall", "", "", ""},
        {"tqslLocation.", "", "", ""},
        {"tqslCall.", "", "", ""},
        {"lastDownloadQRZ", "", "", ""},
        {"lastDownloadLoTW", "", "", ""},
        {"lastDownloadEQSL", "", "", ""},
        {"lastDownloadEqslInfo", "", "", ""},
        {"lastDownloadDxqso", "", "", ""},
        {"qrzcqLastUpload", "", "0", ""},
        {"qrzRefusedUntil", "", "0", ""},
        {"accounts", "", "", "separator \",\""},
        {"lookupDefault", "", "", ""},
        {"accountOn", "", "on unless 0", ""},
        {"spotsSpothole", "", "on", ""},
        {"spotsSpotholePrograms", "", "on", ""},
        {"spotsSpotholeDx", "", "on", ""},
        {"spotsClusterIds", "", "", "separator \",\""},
        {"spotsCluster.", ".name", "", ""},
        {"spotsCluster.", ".host", "", ""},
        {"spotsCluster.", ".port", "0", ""},
        {"spotsCluster.", ".login", "", ""},
        {"spotsCluster.", ".commands", "", ""},
        {"spotsCluster.", ".on", "on", ""},
        {"spotsCluster.", ".noSkimmer", "off", ""},
        {"spotsCluster.", ".post", "on", ""},
        {"spotsCluster.", "", "", ""},
        {"spotsCluster", "", "off", ""},
        {"spotsClusterHost", "", "", ""},
        {"spotsClusterPort", "", "", ""},
        {"spotsClusterLogin", "", "", ""},
        {"spotsClusterCommands", "", "", ""},
        {"spotsClustersMoved", "", "off", ""},
        {"spotsPsk", "", "on", ""},
        {"spotsPskQuery", "", "0", "0...3"},
        {"spotsPskCall", "", "", ""},
        {"spotsPskArea", "", "", ""},
        {"spotsPskEmail", "", "", ""},
        {"spotsPskLast", "", "0", ""},
        {"spotsClubsotaAdded", "", "off", ""},
        {"spotsClubsota", "", "on", ""},
        {"spotsClubsotaBoard", "", "off", ""},
        {"spotsHrdlog", "", "on", ""},
        {"spotsOrder", "", "", "separator \",\""},
        {"dbRecordSpots", "", "off", ""},
        {"dbKeepSpotDays", "", "30", "0...2147483647"},
        {"dbAutoBackup", "", "off", ""},
        {"dbLastBackup", "", "", ""},
        {"dbLastBackupEpoch", "", "0", ""},
        {"dbPath", "", "", ""},
        {"countryRelease", "", "", ""},
        {"outlinesLocation", "", "", ""},
        {"parkOutlinesOn", "", "on unless 0", ""},
        {"uiLanguage", "", "", ""},
        {"nightMode", "", "off", ""},
        {"offline", "", "off", ""},
        {"slowNetwork", "", "off", ""},
        {"shortcut.", "", "", ""},
        {"firstRunDone", "", "off", ""},
        {"windowContainment", "", "", "panels' content in their hosts, now always"},
        {"settingsPage", "", "station", ""},
        {"windowFrames", "", "", ""},
        {"checkLogGroup", "", "on unless 0", ""},
        {"awardsSite", "", "", ""},
        {"awardsShow", "", "0", "0...2"},
        {"labelSheet", "", "0", ""},
        {"labelClosing", "", "", ""},
        {"organizeDo", "", "", ""},
        {"organizeSort", "", "", ""},
        {"organizeFields", "", "", "separator \",\""},
        {"summaryView", "", "text", "text|charts"},
        {"enrichLast", "", "0", ""},
        {"importLast", "", "0", ""},
        {"exportLast", "", "0", ""},
        {"uploadLast", "", "0", ""},
        {"timeShiftZone", "", "", ""},
    };
    size_t pinned = 0;
    for (const adif::settings::Spec *s : adif::settings::all()) {
        const Pin *pin = nullptr;
        for (const Pin &p : kPins)
            if (std::string(p.key) == s->key && std::string(p.suffix) == s->suffix) pin = &p;
        pinned += pin != nullptr;
        CHECK(pin && settingsDefault(*s) == pin->byDefault && settingsRange(*s) == pin->range,
              "settings: %s%s's default is \"%s\" (%s), pinned \"%s\" (%s)",
              s->key, s->suffix, settingsDefault(*s).c_str(), settingsRange(*s).c_str(), pin ? pin->byDefault : "nothing", pin ? pin->range : "");
    }
    CHECK(pinned == std::size(kPins), "settings: %zu pins, %zu declarations", std::size(kPins), pinned);
}

// MARK: - Running the tests

// The QSO panel's form: groups, lines, plain names, the folded lines, the line under the call and the line over Log QSO.
static void testQsoForm() {
    using namespace adif::qsoform;
    CHECK(groupOf("call") == Group::Call && groupOf("RST_SENT") == Group::Contact && groupOf("SAT_NAME") == Group::Radio &&
              groupOf("TIME_ON") == Group::Time && groupOf("MY_RIG") == Group::Station && groupOf("CONTEST_ID") == Group::Station &&
              groupOf("CQZ") == Group::Lookup && groupOf("QRZCOM_QSO_UPLOAD_STATUS") == Group::Status && groupOf("ANYTHING_ELSE") == Group::Contact,
          "each field in the group of who fills it");
    CHECK(groupOf("CQZ", {"CQZ"}) == Group::Contact, "a contest's exchange is typed, so it is with the contact");
    const std::vector<std::string> fields = {"QSO_DATE", "TIME_ON", "CALL",     "MODE", "BAND", "NOTES", "STATION_CALLSIGN", "GRIDSQUARE",
                                             "RST_RCVD", "FREQ",    "RST_SENT", "DXCC", "CQZ",  "LOTW_QSL_SENT"};
    auto names = [&](const std::vector<Line> &ls) {
        std::string out;
        for (const Line &l : ls) {
            out += out.empty() ? "" : " | ";
            for (size_t i = 0; i < l.cells.size(); ++i) out += (i ? " " : "") + fields[l.cells[i].row];
        }
        return out;
    };
    std::string plain = names(lines(fields));
    CHECK(plain == "STATION_CALLSIGN | CALL | RST_SENT RST_RCVD GRIDSQUARE | NOTES | BAND FREQ MODE | QSO_DATE TIME_ON | DXCC CQZ | LOTW_QSL_SENT",
          "the form's lines, a note on its own: %s", plain.c_str());
    std::string contest = names(lines(fields, {"CQZ"}));
    CHECK(contest.find("RST_SENT RST_RCVD CQZ GRIDSQUARE") != std::string::npos, "the exchange after the reports: %s", contest.c_str());
    size_t cells = 0;
    std::vector<std::string> every;
    for (const char *f : {"NAME", "QTH", "STATE", "CNTY", "IOTA", "QSL_VIA", "POTA_REF", "SIG", "SIG_INFO", "COMMENT", "NOTES", "CALL"}) every.push_back(f);
    std::set<size_t> seen;
    for (const Line &l : lines(every)) {
        double w = 0;
        for (const Cell &c : l.cells) ++cells, seen.insert(c.row), w += c.weight;
        CHECK(!l.cells.empty() && w <= 4.6, "no empty line, none too full (%.1f)", w);
    }
    CHECK(cells == every.size() && seen.size() == every.size(), "every field once");
    CHECK(lines({}).empty(), "no fields, no lines");
    CHECK(label("rst_sent") == "Report sent" && label("APP_X_Y") == "APP_X_Y", "plain words, or the ADIF name");

    CHECK(foldedText(Group::Lookup, {{"DXCC", "230"}, {"COUNTRY", "GERMANY"}, {"CQZ", "14"}, {"ITUZ", ""}, {"CONT", "EU"}}) ==
              "GERMANY \u00B7 CQ 14 \u00B7 EU",
          "the lookup's line");
    CHECK(foldedText(Group::Lookup, {{"DXCC", "230"}}) == "DXCC 230" && foldedText(Group::Lookup, {}).empty(), "with no country's name; with nothing");
    CHECK(foldedText(Group::Status, {{"LOTW_QSL_SENT", "Y"}, {"QSL_SENT", ""}, {"CALL", "K1ABC"}}) == "LOTW_QSL_SENT Y", "the status fields that are set");

    using K = adif::InterestKind;
    CHECK(!verdict({}), "no reasons, no line");
    CHECK(verdict({{K::NewDxcc, "a"}, {K::Duplicate, "b"}})->text == "b", "a duplicate before everything");
    CHECK(verdict({{K::NewForActivation, "a"}, {K::ParkToPark, "b"}, {K::FirstQso, "c"}})->text == "b", "park to park before new for the activation");
    CHECK(verdict({{K::Worked, "a"}, {K::Before, "b"}})->text == "b", "your QSOs with the call before the entity's");

    CHECK(!ready({"MODE"}, "x", {}).ok && ready({"MODE"}, "x", {}).text == "Still needed: Mode", "what is missing, first");
    CHECK(!ready({}, "Bad grid", {"pota.app"}).ok && ready({}, "Bad grid", {"pota.app"}).text == "Bad grid", "then the problem, and no spot promised");
    CHECK(ready({}, "", {}).ok && ready({}, "", {}).text == "Ready to log", "ready");
    CHECK(ready({}, "", {"pota.app", "DX cluster"}).text == "Ready to log. Will also spot: pota.app, DX cluster", "the spots, before they are sent");
}

int main(int argc, char **argv) {
    if (argc == 2 && std::string(argv[1]) == "--settings-table") return printSettingsTable();
    testStructure();
    testHeader();
    testTypes();
    testEnumerations();
    testUserAndAppFields();
    testDefinitionRules();
    testNonAscii();
    testModel();
    testReformat();
    testFieldEdits();
    testChoices();
    testNewQso();
    testEnrich();
    testToolsBasics();
    testBulkEdit();
    testTimeShift();
    testTimeZones();
    testSortDupesMerge();
    testCsv();
    testPota();
    testWorkedBefore();
    testFrequencies();
    testSpots();
    testUpload();
    testReviewFixes();
    testRowFollowing();
    testGeo();
    if (argc > 2) {
        gCtyPath = argv[2];
        testCountry();
        testContactPlace();
    } else {
        std::printf("note: cty.csv not given; skipping\n");
    }
    testPrograms();
    testFormats();
    testImport();
    testOrganize();
    testGridEdits();
    testQuickFixes();
    testProfiles();
    testIntegrations();
    testServices();
    testServiceAwards();
    testApplications();
    testDatabase();
    testSyncEngine();
    testApps();
    testCapture();
    testCompareAndQsl();
    testContestAndSpothole();
    testLabels();
    testWorld();
    testSatellites();
    testSatelliteCoach();
    testSatelliteShapes();
    testLogFilter();
    testLogCounts();
    testAwardsAnswers();
    testWorked();
    testRegionsAndSun();
    testPmtiles();
    testMvt();
    testI18n();
    testSpotsCore();
    testHunt();
    testQsoForm();
    testCluster();
    testJson();
    testOutlines();
    testFlags();
    testBeacons();
    testStats();
    testContestDefs();
    testTqslCertificates();
    testWrl();
    testSpecVersions();
    testHrdlogHamqth();
    testSolar();
    testProjections();
    testViewport();
    testPalettes();
    testOperatingAids();
    testSuggesterTurns();
    testAidsBlocks();
    testScriptSteps();
    testReference();
    testScripts();
    testLayouts();
    testSettings();
    testSettingsPinned();
    testSettingsFollow();
    testSettingsThreadCheck();
    testSettingsDoc();
    for (int i = 1; i < argc; ++i)
        if (std::string(argv[i]).size() > 4 && std::string(argv[i]).substr(std::string(argv[i]).size() - 4) == ".bin") testDetail(argv[i]);
    if (argc > 1) testOfficialFile(argv[1]);
    else std::printf("note: official test file not given; skipping\n");
    testSpecUpdate();  // last: it adds a version to the tables
    std::printf("%d/%d checks passed\n", gChecks - gFailures, gChecks);
    return gFailures ? 1 : 0;
}
