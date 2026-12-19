// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The QSL services at a glance (Uploads & Confirmations), who uploads to LoTW, and LoTW's pre-flight: whether TQSL will
// accept each QSO with the Station Location chosen for the upload, and the callsigns of TQSL's certificates.
//
// Sources: TQSL's source (sourceforge.net/p/trustedqsl/tqsl, master 1babc82, read 2026-10-10) and LoTW's help pages, each
//          named beside what it says.
#pragma once

#include "adif_lint.h"
#include "adif_tools.h"
#include "adif_upload.h"

#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace adif {

/// A Station Location in TQSL's station_data file: its name and its fields.
struct TqslLocation {
    std::string name;
    std::vector<std::pair<std::string, std::string>> fields;  ///< TQSL's names, as saved
    std::string get(std::string_view field) const;            ///< "" when absent
};

/// The Station Locations in TQSL's station_data file. TQSL's folder is $TQSLDIR, else ~/.tqsl on macOS and Linux
/// (src/tqsllib.cpp, tqsl_init); station_data there is plain XML (src/location.cpp, tqsl_dump_station_data): a
/// <StationDataFile> holding a <StationData name="..."> per location, with an element per field named as TQSL names it
/// (CALL, DXCC, GRIDSQUARE, ITUZ, CQZ, US_STATE, US_COUNTY...).
std::vector<TqslLocation> parseStationData(std::string_view xml);

/// Why TQSL would not sign this QSO with this location ("" when it would), naming the first field that disagrees:
/// "MY_GRIDSQUARE EN61 (the location: EN52wa)". By default TQSL reports a log's station fields that disagree with the
/// location and doesn't sign that QSO (apps/tqsl.cpp: LogVerify defaults to TQSL_LOC_REPORT; src/tqslconvert.cpp):
/// STATION_CALLSIGN (else OPERATOR) against the certificate's call, MY_DXCC against its entity, MY_GRIDSQUARE against
/// GRIDSQUARE (only the first 4 when the log has 4 and the location more), MY_STATE against US_STATE (DXCC 291, 6, 110),
/// CA_PROVINCE (1), RU_OBLAST (15, 54, 61, 125, 151), CN_PROVINCE (318), AU_STATE (150), JA_PREFECTURE (339) or FI_KUNTA
/// (224, 5), MY_CNTY (the part after "ST,") against US_COUNTY or JA_CITY_GUN_KU, MY_ITU_ZONE against ITUZ and MY_CQ_ZONE
/// against CQZ, ignoring case. A field the location leaves empty never refuses a QSO, and neither does a log that leaves
/// the field out. With a certificate callsign (TQSL's -c), the QSO's call is checked against it in place of the location's
/// CALL: -c overrides that for the run (TQSL 2.1 and later; lotw.arrl.org/lotw-help/cmdline, read 2026-10-25).
std::string lotwLocationProblem(const Record &qso, const TqslLocation &loc, std::string_view certificateCall = "");

/// The callsigns of the certificates in TQSL's certificate file (certs/user under its folder: PEM X.509 certificates only,
/// the private keys being kept apart in keys/; adif_tqsl.h). Each certificate's callsign is its subject's AROcallsign
/// attribute, OID 1.3.6.1.4.1.12348.1.1 (tqsllib's tqsllib.cpp, read 2026-10-25), sorted, without repeats.
std::vector<std::string> tqslCertificateCalls(std::string_view pem);

/// For Uploads & Confirmations: one service in one log.
struct ServiceSummary {
    size_t toUpload = 0;   ///< would be offered for upload
    size_t modified = 0;   ///< among them, changed since an upload (QRZ, Club Log: M)
    size_t uploaded = 0;   ///< already sent
    size_t notToSend = 0;  ///< marked N (or I)
    size_t problems = 0;   ///< can't be sent as they are
    /// Confirmed by the service: LOTW_QSL_RCVD Y or V, EQSL_QSL_RCVD Y or V, APP_QRZLOG_STATUS C (as QRZ.com Logbook
    /// downloads mark it); the other services have none.
    size_t confirmed = 0;
    std::string lastUpload;  ///< the newest upload date in the log (YYYYMMDD), or ""
};
/// A service's summary for a log (its text and the model lint() built of it).
ServiceSummary serviceSummary(std::string_view text, const DocModel &m, UploadService s);

/// Who uploads to LoTW: ARRL's lotw-user-activity.csv, lines "CALL,YYYY-MM-DD,HH:MM:SS" (read 2026-10-10, about 6 MB;
/// the LoTW team normally update it weekly, WSJT-X User Guide v3.2.0-rc1 p.45).
class LotwUsers {
public:
    /// Reads the file in place of what was loaded; returns how many calls. A call listed twice keeps its latest upload.
    size_t load(std::string_view csv);
    /// The call's last upload ("2026-07-27"), trying the call as given and then its base call (VE3/K1ABC/P -> K1ABC); ""
    /// when not a LoTW user.
    std::string lastUpload(std::string_view call) const;
    /// How many calls are loaded.
    size_t size() const { return calls_.size(); }

private:
    std::vector<std::pair<std::string, std::string>> calls_;  // sorted by call
};

}  // namespace adif
