// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Enrich Log's rules: a log filled in from callbooks (QRZ.com XML, HamQTH) and the country data, and the rules Import
// (adif_import.h) shares, which changes to offer and how to edit. Plain C++17: the plugin fetches and parses the
// responses; this turns them into ADIF fields, decides what to offer and builds the edits.
//
// Sources:  checked 2026-10-07: QRZ.com XML interface 1.34, https://www.qrz.com/XML/current_spec.html;
//           HamQTH XML API 2.8, https://www.hamqth.com/developers.php;
//           LoTW's mode groups (CW, phone, data), https://lotw.arrl.org/lotw-help/key-concepts/
#pragma once

#include "adif_edit.h"
#include "adif_lint.h"
#include "adif_spec.h"

#include <map>
#include <string>
#include <string_view>
#include <vector>

namespace adif {

/// ADIF field name (upper case) to value.
using FieldMap = std::map<std::string, std::string>;

/// A QRZ.com XML response, as element name to text (names as in the XML, any case), as ADIF fields. A value that isn't
/// printable ASCII is left out (ADI is ASCII only); a grid and position only when QRZ.com's geoloc is finer than the
/// entity or state.
FieldMap mapQrz(const std::map<std::string, std::string> &raw);
/// A HamQTH XML response, as element name to text (names as in the XML, any case), as ADIF fields. A value that isn't
/// printable ASCII is left out (ADI is ASCII only).
FieldMap mapHamQth(const std::map<std::string, std::string> &raw);

/// The callsign to look up: "VE3/K1ABC/P" gives "K1ABC".
std::string lookupCall(std::string_view call);
/// A call with a prefix or suffix ("K1ABC/P", "VE3/K1ABC"): the station may not be at home.
bool isPortableCall(std::string_view call);
/// The fields that say where the station is: grid, state, county, QTH, latitude and longitude, DXCC, country, zones, IOTA
/// and continent.
bool isLocationField(std::string_view field);
/// Decimal degrees as an ADIF Location "XDDD MM.MMM" (§III.A): 34.23456 gives "N034 14.074".
std::string adifLocation(double degrees, bool latitude);

/// QSO_DATE and TIME_ON as minutes since 1970, or -1 when either isn't all digits of the right length.
long qsoMinutes(std::string_view date, std::string_view time);
/// LoTW's mode groups: 0 CW, 1 phone (SSB, AM, FM, DIGITALVOICE), 2 everything else (data). A submode goes with its mode (USB and
/// LSB with SSB, DSTAR and C4FM with DIGITALVOICE, FT4 with MFSK), as spots and radios name them; "PHONE" is phone.
int modeGroup(std::string_view mode);
/// The MODE and SUBMODE (empty when it has none) of the log's last record whose MODE is in `group` (modeGroup's); both empty when
/// no record's is. The Activation view's mode toggle: Phone gives the phone mode last logged, Data the data mode.
std::pair<std::string, std::string> lastModeIn(std::string_view text, const DocModel &m, int group);

/// A change offered for one field of one record, for the review.
struct EnrichChange {
    int group = -1;         ///< Index into DocModel::groups.
    int record = 0;         ///< The record's number, from 1, for display.
    std::string call;       ///< The record's CALL.
    std::string field;      ///< Upper case.
    std::string current;    ///< The record's value as it is; empty when the field is missing.
    std::string value;      ///< The value to write.
    bool replace = false;   ///< The field has a value, which would change.
    bool accepted = true;   ///< Ticked in the review.
    std::string note;       ///< Why it is offered, for the review.
};

/// What proposeChanges may offer.
struct EnrichOptions {
    std::vector<std::string> fields;       ///< The ADIF fields that may be filled.
    bool perQsoData = false;               ///< The data describes this QSO (an import, the prefix), not the station's home.
    bool skipLocationAwayFromHome = true;  ///< Callbooks: no location for portable calls or park-to-park records.
    bool proposeReplacements = false;      ///< Also offer (unticked) values that differ from the record's.
};

/// True when the record's station was probably not at home: a portable call, or SIG_INFO, POTA_REF, SOTA_REF or WWFF_REF
/// set (park to park, for example).
bool awayFromHome(std::string_view text, const DocModel &m, const ModelGroup &g);

/// Adds to `out` the changes to offer for one record (a DocModel group) from the data found for it: a missing field,
/// ticked; a confirmation's status that upgrades N, R, Q or I, ticked; any other different value only with
/// proposeReplacements, unticked. No location when the station was away from home (unless the data is the QSO's). A value
/// ADIF Lint would report in that record (an error or warning on the field) is not offered; with `rejected`, it goes there,
/// its note the problem.
void proposeChanges(std::string_view text, const DocModel &m, int group, const FieldMap &data, const EnrichOptions &opt,
                    const std::string &note, std::vector<EnrichChange> &out, std::vector<EnrichChange> *rejected = nullptr);
/// What ADIF Lint would report (an error or warning) on `field` = `value` in this record, with `also` (the other new values)
/// in place; "" when nothing.
std::string valueProblem(std::string_view text, const DocModel &m, int group, const std::string &field, const std::string &value,
                         const FieldMap *also = nullptr);
/// The code to write for a subdivision `code` of DXCC entity `dxcc`: the code, or the one ADIF replaced it by (Mexico's NL
/// by NLE); "" when ADIF doesn't list it there.
std::string currentSubdivision(const EnumDef &e, std::string_view code, std::string_view dxcc);

/// The edits for the accepted changes, against the text the model came from: new fields go in one insertion at each
/// record's end (matching its separator); replacements, and a field there with no data, are rewritten in place. Sorted and
/// not overlapping.
std::vector<TextEdit> enrichmentEdits(std::string_view text, const DocModel &m, const std::vector<EnrichChange> &changes,
                                      LengthUnit unit, bool utf8);

}  // namespace adif
