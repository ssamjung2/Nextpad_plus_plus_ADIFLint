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

}  // namespace adif
