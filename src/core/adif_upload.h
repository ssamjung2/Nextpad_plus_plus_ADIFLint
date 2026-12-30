// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Uploading a log to online services: which records to send, the request bodies, the replies, and the ADIF upload-status
// fields written afterwards. Plain C++17: the plugin does the HTTPS requests and runs TQSL.
//
// Network:   none here. The bodies and replies are QRZ Logbook's, eQSL's, World Radio League's, HRDLog.net's and HamQTH's,
//            and TQSL's exit codes LoTW's; each section names the document it follows and when it was checked. Club Log's
//            REST API is in adif_services.h (its putlogs.php and the rest of its PHP API are "not available for new
//            projects").
// See:       docs/reference/uploads.md, "Uploads and confirmations".
#pragma once

#include "adif_edit.h"
#include "adif_lint.h"

#include <string>
#include <string_view>
#include <vector>

namespace adif {

// MARK: - Services and their status fields

// ADIF 3.1.7: QSO_Upload_Status Y uploaded, N do not upload, M modified since upload; QSL_Sent Y, N, R requested, Q queued,
// I ignore or invalid.

/// A service a log is uploaded to. New services go at the end: the Upload popup's order and the windows' slots follow these
/// numbers.
enum class UploadService { QRZ, LoTW, ClubLog, EQSL, WRL, HRDLog, HamQTH, EqslInfo, ClubsOTA, Wavelog, DxQSO, QRZCQ };
/// How many services UploadService has.
constexpr size_t kUploadServices = 12;

/// The fields that say a record was uploaded to a service. ADIF has no fields for World Radio League, eQSL.info,
/// ClubsOTA, Wavelog, DxQSO or QRZCQ, so theirs are ADIF Lint's own (APP_ADIFLINT_WRL_..., APP_ADIFLINT_EQSLINFO_...,
/// APP_ADIFLINT_CLUBSOTA_..., APP_ADIFLINT_WAVELOG_..., APP_ADIFLINT_DXQSO_..., APP_ADIFLINT_QRZCQ_...), used as
/// QSO_Upload_Status and its date are.
struct UploadFields {
    /// The status: QRZCOM_QSO_UPLOAD_STATUS, LOTW_QSL_SENT, CLUBLOG_QSO_UPLOAD_STATUS, EQSL_QSL_SENT,
    /// HRDLOG_QSO_UPLOAD_STATUS, HAMQTH_QSO_UPLOAD_STATUS, or ADIF Lint's own APP_ADIFLINT_..._QSO_UPLOAD_STATUS.
    const char *status;
    const char *date;    ///< the date each was sent: QRZCOM_QSO_UPLOAD_DATE, LOTW_QSLSDATE...
};
/// A service's status and date fields.
UploadFields uploadFields(UploadService s);
/// A service's name as the windows show it: "QRZ.com Logbook", "LoTW", "Club Log", "eQSL", "World Radio League"...
const char *uploadServiceName(UploadService s);

/// A record as Upload lists it for a service.
struct UploadItem {
    int group = -1, record = 0;  ///< its DocModel group, and its 1-based record number
    std::string call, date, time, band, mode, station;  ///< CALL, QSO_DATE, TIME_ON, the band and mode, the station's call
    std::string status;   ///< the service's status field now
    bool done = false;    ///< already uploaded (or sent), by its status
    bool skip = false;    ///< marked not to upload (N, or I for QSL services)
    bool replace = false; ///< modified since upload (M): QRZ.com, HRDLog and HamQTH replace their copy
    std::string problem;  ///< why it cannot be sent (missing CALL, QSO_DATE...); empty when fine
};
/// Every record, with its upload state for the service (for ClubsOTA, only the records from a park of yours).
std::vector<UploadItem> uploadItems(std::string_view text, const DocModel &m, UploadService s);
/// True when the item should be offered ticked: not done, not skipped, no problem.
inline bool uploadWanted(const UploadItem &i) { return !i.done && !i.skip && i.problem.empty(); }

// MARK: - Records and files

/// One record as ADI ("<CALL:4>K1AB ... <EOR>"), lengths in bytes, without any service's upload status and date fields
/// (uploadFields).
std::string recordAdi(std::string_view text, const DocModel &m, int group);
/// A complete ADI file of the records, with a header (ADIF_VER, PROGRAMID, PROGRAMVERSION, CREATED_TIMESTAMP, then
/// `extraHeader`).
std::string uploadFile(std::string_view text, const DocModel &m, const std::vector<int> &groups, std::string_view programVersion,
                       std::string_view utcTimestamp, std::string_view extraHeader = {});

// MARK: - Forms

/// Text encoded for application/x-www-form-urlencoded: everything but letters, digits and -._~ as %XX.
std::string formEncode(std::string_view s);
/// Form-encoded text decoded: + as a space, %XX as its byte.
std::string formDecode(std::string_view s);

// MARK: - QRZ Logbook

// QRZ Logbook API (www.qrz.com/docs/logbook/QRZLogbookAPI.html, updated 2025-03-07, checked 2026-10-07): POST
// https://logbook.qrz.com/api, form fields KEY, ACTION=INSERT, ADIF (one QSO per INSERT), OPTION=REPLACE; reply
// RESULT=OK|FAIL|REPLACE|AUTH, LOGID, COUNT, REASON; an identifiable User-Agent is required.

/// The INSERT request for one QSO; `replace` replaces the logbook's copy (OPTION=REPLACE).
std::string qrzInsertBody(std::string_view key, std::string_view adi, bool replace);
/// The STATUS request, which asks about the logbook (and so checks the key).
std::string qrzStatusBody(std::string_view key);
/// QRZ Logbook's reply.
struct QrzReply {
    std::string result;  ///< OK, FAIL, REPLACE, AUTH, or "" when unreadable
    std::string logid, reason, count;  ///< LOGID, REASON and COUNT, as given
    /// Whether the request did what it asked (OK or REPLACE).
    bool ok() const { return result == "OK" || result == "REPLACE"; }
    /// FAIL because the QSO is already in the logbook.
    bool duplicate() const;
};
/// QRZ Logbook's reply, from its form-encoded body.
QrzReply parseQrzReply(std::string_view body);

// MARK: - eQSL

// eQSL ImportADIF (www.eqsl.cc/qslcard/ImportADIF.txt, revised 2026-03-01, checked 2026-10-07): multipart POST to
// https://www.eQSL.cc/qslcard/ImportADIF.cfm with Filename, EQSL_USER, EQSL_PSWD; reply lines "Result: x out of y records
// added", "Error: ...", "Warning: ... Bad record: Duplicate".

/// eQSL's reply to ImportADIF.
struct EqslReply {
    int added = -1, total = -1;  ///< from "Result: x out of y records added"; -1 when absent
    bool duplicate = false;      ///< "Bad record: Duplicate"
    /// The text after "Error:" and "Warning:"; and the "Information:" and "Caution:" lines whole.
    std::vector<std::string> errors, warnings, info;
};
/// eQSL's reply to ImportADIF, from its HTML.
EqslReply parseEqslReply(std::string_view html);

// MARK: - Downloads from QRZ Logbook and eQSL

/// QRZ Logbook FETCH: the reply's RESULT, COUNT and REASON, and its ADIF (after ADIF=, HTML entities decoded; QRZ's docs
/// don't say how it is encoded, and Wavelog decodes it this way). False when there is no RESULT.
bool parseQrzFetch(std::string_view body, QrzReply *reply, std::string *adif);
/// The FETCH request for records from `afterLogid` on, `max` at a time; with `between` ("2026-10-06+2026-10-07"), only
/// QSOs on those dates.
std::string qrzFetchBody(std::string_view key, long long afterLogid, int max, std::string_view between = {});
/// HTML's character references decoded: &lt; &gt; &amp; &quot; &apos;, and &#NN; and &#xNN; for ASCII; any other is kept
/// as it is.
std::string htmlDecode(std::string_view s);

/// eQSL DownloadInBox: the .adi link after "Your ADIF log file has been built", or "" with `error` set from an "Error:"
/// line.
std::string eqslInboxLink(std::string_view html, std::string *error);

// MARK: - LoTW (TQSL)

// TQSL command line (lotw.arrl.org/lotw-help/cmdline/, checked 2026-10-07): -x batch, -d no date dialog, -u upload, -l
// station location, -a action; exit 0 success, 8 none processed (duplicates or out of date range), 9 some ignored.

/// TQSL's exit code in words (0 to 15; another as its number).
std::string tqslExitMeaning(int code);

// MARK: - World Radio League

// World Radio League API (its OpenAPI 3.1 description "World Radio League API" 1.1.0 at
// api.worldradioleague.com/v1/openapi.json, read 2026-10-25).

/// World Radio League's ADIF import, in three steps: POST /v1/imports with {"programId"} (the program's name, written as
/// PROGRAMID on every QSO it imports) reserves an import and gives upload.url; PUT the .adi file there (Content-Type
/// text/plain, no API key, at most 10 MB, within two hours); then GET /v1/imports/{id} every few seconds until it is
/// finished. One import runs at a time per account (409 CONFLICT). QSOs already in the account are skipped as duplicates,
/// and the import reports counts only, never which record failed.
struct WrlImport {
    std::string id, status, errorCode, uploadUrl;  ///< the import's id, status, error code and upload.url
    long long total = -1, imported = -1, duplicates = -1, failed = -1;  ///< -1: not given (yet)
    double progress = -1;                                                ///< 0 to 100 once processing
};
/// The largest file an import takes: 10 MB.
constexpr long long kWrlMaxBytes = 10485760;
/// Whether an import's status means it is over (complete, complete_with_errors, failed, rejected, expired or
/// cancelled): stop polling.
bool wrlImportFinished(std::string_view status);
/// What the import is doing or did, in words.
std::string wrlImportSummary(const WrlImport &imp);
/// True when the import finished with all `sent` records in the account (imported, or already there), so they can be
/// marked uploaded; with any failed, nothing can be marked.
bool wrlImportAllIn(const WrlImport &imp, size_t sent);
/// What GET /v1/me says about a key, for Settings: its membership tier, limits.importContactsPerDay (0: no bulk import,
/// which Upload uses; -1 unknown) and defaultLogbook.resolution (configured, sole, ambiguous or none: where an import
/// without a logbook goes).
std::string wrlKeySummary(std::string_view tier, long long importPerDay, std::string_view resolution);

// MARK: - HRDLog.net

/// HRDLog.net: one QSO per form POST to https://robot.hrdlog.net/NewEntry.aspx of Callsign, Code (the upload code HRDLog
/// emails when you register, not the password), App and ADIFData; an update adds Cmd=UPDATE and ADIFKey, the QSO as the log
/// has it (CALL, QSO_DATE and TIME_ON at least). The reply is XML in the namespace http://xml.hrdlog.com: NewEntry holding
/// insert or update (the records stored, 0 for a duplicate) or error ("Unknown user" for a wrong callsign or code). From
/// HRDLog's operator IW1QLH's HRDLOG-net-library (src/HRDlibrary/HrdProtocol.cs, 2023-06-17, read 2026-10-26); hrdlog.net
/// publishes no other description.
std::string hrdlogBody(std::string_view callsign, std::string_view code, std::string_view app, std::string_view adi,
                       std::string_view key = {});
/// The QSO's key for an update: CALL, QSO_DATE, TIME_ON, BAND and MODE as ADI.
std::string qsoKeyAdi(std::string_view text, const DocModel &m, int group);
/// HRDLog.net's reply.
struct HrdlogReply {
    /// Stored; already there (0 stored); a wrong callsign or code ("Unknown user", "Invalid token"); the QSO to update isn't
    /// there ("Unable to find QSO").
    bool ok = false, duplicate = false, unknownUser = false, notFound = false;
    std::string message;  ///< the error's text
};
/// HRDLog.net's reply to NewEntry, from its XML.
HrdlogReply parseHrdlogReply(std::string_view xml);
/// HRDLog.net On Air (the operator's "HRDLOG.NET Preliminary Specification", revision 4, 12 March 2012, "Send frequency
/// and on-air status", read 2026-11-07): a POST to robot.hrdlog.net/OnAir.aspx of Callsign, Code, App, Frequency (in Hz),
/// Mode and Radio, with Station when the station's callsign differs from Callsign; the reply is
/// <HrdLog xmlns="http://xml.hrdlog.com"><OnAir><insert>OK</insert></OnAir></HrdLog>, or an error as NewEntry's.
std::string hrdlogOnAirBody(std::string_view callsign, std::string_view code, std::string_view app, long long frequencyHz,
                            std::string_view mode, std::string_view radio, std::string_view station = {});
/// HRDLog.net's reply to On Air, from its XML.
HrdlogReply parseHrdlogOnAirReply(std::string_view xml);

// MARK: - HamQTH

// HamQTH API v2 (www.hamqth.com/developers.php and its OpenAPI document "HamQTH API 2", read 2026-10-26): POST
// /api/v2/login {"callsign", "password"} gives a token for an hour (401 a wrong password; 429 with Retry-After after
// several). POST /api/v2/log/qso adds one QSO, as {"callsign": the log when not your own, "qso": {lower-case ADIF names:
// ADIF values}}: 201 stored, 409 already in the log, 422 an invalid field, 403 a callsign you don't manage. PUT with
// "original" (call, qso_date, time_on, band, mode as the log has them) replaces one; 404 when it isn't there. USB and LSB
// are stored as SSB. Errors carry RFC 7807 problem JSON.

/// The request for one record: its fields HamQTH stores, and with `replace` the original as well.
std::string hamqthQsoJson(std::string_view text, const DocModel &m, int group, bool replace);
/// A JSON string literal, quotes included.
std::string jsonQuote(std::string_view s);

// MARK: - World Radio League's errors

/// World Radio League's API error in words: what its code means (Error.code), then WRL's own message and hint.
/// `retryAfter`: seconds from a 429's Retry-After, or 0.
std::string wrlErrorText(int httpStatus, std::string_view code, std::string_view message, std::string_view hint, long long retryAfter = 0);

// MARK: - Status fields written

/// Edits setting the service's status to Y and its date to `today` (YYYYMMDD) on these records; a record named more than
/// once, once.
std::vector<TextEdit> markUploaded(std::string_view text, const DocModel &m, const std::vector<int> &groups, UploadService s,
                                   std::string_view today, LengthUnit unit, bool utf8);

/// Fields that track QSLs and uploads rather than describe the QSO: QSL_RCVD, QSL_SENT, QSLRDATE, QSLSDATE and their _VIA
/// fields, the LOTW_, EQSL_, DCL_, QRZCOM_, CLUBLOG_, HRDLOG_, HAMLOGEU_ and HAMQTH_ fields, and APP_ fields.
bool isTrackingField(std::string_view name);
/// For these records, QRZCOM_, CLUBLOG_, HRDLOG_ and HAMQTH_QSO_UPLOAD_STATUS of Y become M: ADIF's "modified since being
/// uploaded", so the next upload sends the change. (LoTW and eQSL have no such status; WRL skips QSOs it has.)
std::vector<TextEdit> markModified(std::string_view text, const DocModel &m, const std::vector<int> &groups,
                                   LengthUnit unit, bool utf8);
/// `edits` plus those of `extra` that don't overlap any of them; sorted.
std::vector<TextEdit> mergeEdits(std::vector<TextEdit> edits, const std::vector<TextEdit> &extra);

// MARK: - Multipart bodies

/// A part of a multipart/form-data body: a text field, or a file.
struct MultipartPart {
    std::string name, value;  ///< the field's name, and its value (a file's contents)
    std::string filename;  ///< non-empty: a file part
};
/// A multipart/form-data body of the parts; quotes and line breaks are taken out of names and file names.
std::string multipartBody(const std::vector<MultipartPart> &parts, std::string_view boundary);

}  // namespace adif
