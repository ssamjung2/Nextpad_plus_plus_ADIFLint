// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Other formats: CSV import (spreadsheets, paper logs typed up, other loggers' exports) and Cabrillo export for contests.
//
// CSV:       RFC 4180; the first row names the columns. A column named after an ADIF field is that field; common other
//            names are recognised (Callsign, Date, UTC, Frequency, RST Sent, Grid, Park…). Other columns are left out and listed.
// Cabrillo:  v3 (wwrof.org, header page updated 2025-06-05, QSO data page updated 2021-03-15): START-OF-LOG: 3.0 first,
//            END-OF-LOG: last, and "QSO: freq mo date time call rst exch call rst exch". freq is kHz on HF (or the band's
//            1800, 3500, 7000, 14000, 21000, 28000) and the band (50, 144, 432, 1.2G…) from 50 MHz up; mo is CW, PH, FM, RY
//            or DG; date yyyy-mm-dd; time hhmm. The exchange is each contest's own.
#pragma once

#include "adif_tools.h"

#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace adif {

/// RFC 4180 rows (the delimiter the commonest of comma, semicolon and tab in the first line); a UTF-8 byte order mark is
/// skipped.
std::vector<std::vector<std::string>> parseCsv(std::string_view csv);

/// A CSV file read as records.
struct CsvImport {
    std::vector<std::vector<std::pair<std::string, std::string>>> records;  ///< The ADIF fields of each data row.
    std::vector<std::pair<std::string, std::string>> columns;  ///< Each column's heading and its ADIF field ("" when left out).
    std::vector<std::string> notes;  ///< The values that could not be converted, by row (translated).
};
/// CSV rows as records. CALL, MODE, SUBMODE, STATION_CALLSIGN, OPERATOR, GRIDSQUARE and the park and summit references
/// upper case, BAND and BAND_RX lower case; dates (YYYYMMDD, YYYY-MM-DD, YYYY/MM/DD) as YYYYMMDD, times (HMM, HHMM,
/// HH:MM[:SS]) as HHMM[SS]; frequencies in kHz (a kHz column, or values of 1000 and up) as MHz. A field named by two
/// columns is the first's. ADIF Lint's CSV export's formula guard (an apostrophe before = + - @) is undone.
CsvImport importCsv(std::string_view csv);

/// The header of a Cabrillo log.
struct CabrilloOptions {
    std::string contest;   ///< CONTEST: (A-Z, 0-9 and '-' kept, up to 32).
    std::string callsign;  ///< CALLSIGN:, and the sent call when a record has no STATION_CALLSIGN.
    std::string categoryOperator, categoryPower, categoryStation;  ///< Optional.
    std::string operators, grid, location, createdBy;              ///< Optional.
};
/// A Cabrillo log made by toCabrillo, and how it went.
struct CabrilloLog {
    std::string text;       ///< The log.
    size_t qsos = 0;        ///< QSO lines written.
    size_t incomplete = 0;  ///< QSO lines with "-" for a missing report or exchange.
    size_t skipped = 0;     ///< Records without CALL, a valid QSO_DATE and TIME_ON, a band or frequency, or a mode.
};
/// The records as a Cabrillo 3.0 log: the header's tags that have a value, then a QSO line each. The exchange is ARRL and
/// Winter Field Day's class and section, a contest adif_contest.h knows by its words, or else the report and the serial or
/// exchange.
CabrilloLog toCabrillo(const std::vector<Record> &recs, const CabrilloOptions &o);
/// A record's Cabrillo freq ("14025", "144", "1.2G"…); "" when it has neither band nor frequency.
std::string cabrilloFreq(const Record &r);
/// A record's Cabrillo mo: CW, PH, FM, RY or DG; "" when it has no mode.
std::string cabrilloMode(const Record &r);

/// A Cabrillo log read by fromCabrillo, and how it went.
struct CabrilloImport {
    std::vector<Record> records;     ///< A record for each QSO: line read, in the log's order.
    std::string contest, callsign;   ///< The CONTEST: and CALLSIGN: tags, as written.
    size_t ignored = 0;              ///< X-QSO: lines, which the log marks to be left out, so left out.
    size_t digital = 0;              ///< DG QSOs, read without a MODE: Cabrillo doesn't say which digital mode.
    std::vector<std::string> notes;  ///< The QSO: lines not read, and why: "line 12: …".
};
/// Whether `text` is a Cabrillo log: its first line that isn't blank starts with START-OF-LOG:.
bool isCabrillo(std::string_view text);
/// A Cabrillo log as records: version 3.0, and 2.0, whose QSO lines are the same (wwrof.org/cabrillo, "QSO Data", 2021; "Header",
/// 2025). Items are taken between spaces or tabs, not by column. Each QSO: line gives QSO_DATE and TIME_ON, CALL, the sent call as
/// STATION_CALLSIGN, CONTEST_ID from the CONTEST: tag, and BAND, from a band (1800, 7000…, 50, 144, 1.2G… LIGHT) or with FREQ from a
/// frequency in kHz. CW, PH, FM and RY are MODE CW, SSB, FM and RTTY; DG has no MODE. The sent exchange is as long as the received
/// one, so the received call is the item after the first half of what follows the time; with an odd count, a last 0 or 1 is the
/// transmitter and left out. Each exchange is read as toCabrillo writes it: the Field Days' as STX_STRING and SRX_STRING; a contest
/// adif_contest.h knows by its words (the report, the serial, the rest); else a report where it looks like one, then a number as
/// STX or SRX, or words as STX_STRING or SRX_STRING. A "-" is a value missing.
CabrilloImport fromCabrillo(std::string_view text);

// MARK: - ADI and ADX

/// What an ADI or ADX log written from records says of itself and of the fields of its own (the log's header: DocModel's
/// userFields and appFields).
struct LogExportOptions {
    std::string programVersion;                           ///< PROGRAMVERSION
    std::string created;                                  ///< CREATED_TIMESTAMP: YYYYMMDD HHMMSS, UTC
    std::vector<UserFieldInfo> userFields;                ///< the log's USERDEFn, in order: FIELDID is the place from 1
    std::vector<std::pair<std::string, char>> appFields;  ///< APP_ names, upper case, and the type indicator each had (or 0)
};
/// The records as an ADI log: newLogHeader's header (ADIF_VER, PROGRAMID ADIF Lint, PROGRAMVERSION, CREATED_TIMESTAMP) with
/// the log's USERDEFn fields, then a record per line, each field with its length in `unit`.
std::string toAdi(const std::vector<Record> &recs, const LogExportOptions &o, LengthUnit unit, bool utf8);
/// An ADX log made by toAdx, and how it went.
struct AdxLog {
    std::string text;                  ///< The document.
    size_t records = 0;                ///< RECORD elements written.
    std::vector<std::string> leftOut;  ///< Fields ADX can't carry, each once: not ADIF's, not APP_, not a USERDEF the log declares.
};
/// The records as an ADX document (ADIF 3.1.8 §IV.B): the XML declaration, then ADX with a HEADER (ADIF_VER, CREATED_TIMESTAMP, PROGRAMID,
/// PROGRAMVERSION and a USERDEF for each of the log's user fields, TYPE S when it had none) and RECORDS. An ADIF field is an element of its
/// name; APP_PROGRAM_FIELD an APP element (PROGRAMID up to its first underscore, TYPE when the log gave one); a user field a USERDEF
/// element. User fields' names are written in upper case, as adx318generic.xsd wants them. Text is escaped as XML requires, and control
/// characters XML 1.0 can't hold (all but tab, line feed and carriage return) are left out. Empty values are left out.
AdxLog toAdx(const std::vector<Record> &recs, const LogExportOptions &o);

// MARK: - KML

/// A QSO as a place for Google Earth (toKml).
struct KmlPlacemark {
    std::string name;          ///< The call.
    std::string description;   ///< "2026-10-06 22:30 UTC · 20m SSB · Confirmed"
    std::string when;          ///< TimeStamp's when: "2026-10-06T22:30:00Z", or "2026-10-06" without a time; "" without a date.
    double lat = 0, lon = 0;   ///< WGS84 degrees, north and east positive.
    bool confirmed = false;    ///< Styled as confirmed.
};
/// A record as a placemark at `lat`, `lon`: its CALL, its date and time, band and mode, whether it's `confirmed`, and when the
/// place is only its country's (`approximate`), that said.
KmlPlacemark kmlPlacemark(const Record &r, double lat, double lon, bool approximate, bool confirmed);
/// The placemarks as a KML 2.2 document named `name` (OGC 07-147r2): a style for confirmed QSOs (green) and one for the others
/// (orange), then each placemark a Point at lon,lat, with its name, description, TimeStamp and style, in the schema's order. The
/// description is escaped for HTML as well as XML, since Google Earth shows it as HTML.
std::string toKml(const std::vector<KmlPlacemark> &marks, std::string_view name);

}  // namespace adif
