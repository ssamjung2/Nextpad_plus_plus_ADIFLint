// The requests and replies of the online services added with the integration catalog (data/integrations/catalog.json):
// ClubsOTA, eQSL.info, DxQSO, QRZCQ's log upload, Wavelog and OpenHamClock, and the awards ClubsOTA and eQSL.info
// report, as their own documentation describes them. Plain C++17; the plugin's
// Lookup.mm sends them. Every fact below is from the page named beside it, read 2026-11-07.
#pragma once

#include "adif_lint.h"

#include <string>
#include <string_view>
#include <vector>

namespace adif::services {

// ── ClubsOTA (https://clubsota.app/api/docs) ──
// REST API v1 at https://clubsota.app/api/v1, "for third-party logger integrations". Tokens are made at
// https://clubsota.app/settings/api (signed in), start "cota_", carry scopes (spots:read, spots:write, logs:write,
// parks:read, awards:read, profile:read, clubs:read, schedule:write) and are sent as "Authorization: Bearer cota_…".
// Every reply is {"ok": true, "data": {...}, "meta": {...}} or {"ok": false, "error": "message", "code": "ERROR_CODE",
// "details": {...}}; 401 a missing, invalid or expired token, 403 a token without the scope (or not the owner), 422 a
// rejected request, 404 not found, 503 a dependency down. GET /me (profile:read) is the current user's profile, its
// fields not documented. POST /spots (spots:write) takes JSON activator_callsign, park_reference ("US-0016"), frequency
// ("MHz or kHz"; the example "14.062"), mode, and optional comments and club_id. ClubsOTA is "an independent club-focused
// awards program and is not affiliated with Parks on the Air, Inc."; it documents no rate limit or terms of use.
// POST /logs (logs:write) takes an activation log, "multipart `adif` or JSON `adif`; optional `park_reference`,
// `club_id`", with "Strict validation: Call, Date, Time, Band, Mode", and "Returns `parse_errors`, `mutable_until`":
// a log can be withdrawn (DELETE /logs/{id}) or replaced (POST /logs/{id}/replace) for 30 days, then it is locked
// (LOG_LOCKED). Its help page: only activators upload; the park is MY_SIG_INFO (or the form's), SIG_INFO gives
// park-to-park credit. Not documented: the size limit, duplicates, parse_errors' shape, how a two-fer is taken.
struct ClubsotaReply {
    bool ok = false;
    std::string error, code;  // the message and code of a failed request
    std::string callsign;     // data.callsign when the reply has one (GET /me's fields aren't documented)
    // POST /logs: data.id, data.mutable_until, and how many parse errors data.parse_errors lists (-1: none given).
    std::string logId, mutableUntil;
    long long parseErrors = -1;
};
ClubsotaReply parseClubsotaReply(std::string_view json);
// A self-spot: you, activating `park`, on `frequencyMhz` (as ADIF's FREQ has it) in `mode`.
std::string clubsotaSpotJson(std::string_view activator, std::string_view park, std::string_view frequencyMhz, std::string_view mode,
                             std::string_view comments);
// One activation log for POST /logs: {"adif": "...", "park_reference": "US-0016"}.
std::string clubsotaLogJson(std::string_view adif, std::string_view park);
// The logs to send for these records (DocModel group numbers): one per park, in the order the parks first appear. A
// QSO at several parks (a two-fer, MY_POTA_REF "US-0001,US-0002") goes in each park's log, as POTA asks for its own
// (ClubsOTA doesn't say; inference). The park is myParks' (MY_POTA_REF, else MY_SIG_INFO), without its @location.
struct ParkLog {
    std::string park;
    std::vector<int> groups;
};
std::vector<ParkLog> clubsotaParkLogs(std::string_view text, const DocModel &m, const std::vector<int> &groups);

// ── eQSL.info (https://www.eqsl.info/, "eQSL Public API", 31 methods; not eQSL.cc) ──
// Base https://www.eqsl.info/api/v1. Keys are made at Dashboard → API Keys, start "eqsl_live_", are shown once and go
// only in the header "Authorization: Bearer eqsl_live_…", never in a URL. Replies are {"data": ..., "error": null,
// "meta": {...}}; errors carry error.code and error.message: 401 unauthorized, 403 forbidden (a scope missing), 404,
// 422 validation_error, 429 rate_limited ("120 requests per minute per key"). GET /me (profile:read): data.id,
// callsign, display_name, grid, country, bio, created_at. POST /adif/import?mode=skip (qso:write) takes {"adif": "..."}
// or the file as text/plain, skips duplicates ("same call, date, band, mode, and minute") unless mode=merge, and answers
// data.parsed, imported, skipped_duplicates, invalid. Its policies (28 Aug 2026) say its legal entity is not yet established.
// ADIF Lint sends at most this many QSOs per import (the limit isn't documented; 120 requests a minute are allowed).
constexpr size_t kEqslInfoBatch = 100;
struct EqslInfoReply {
    bool ok = false;
    std::string code, message;  // error.code and error.message
    std::string callsign;       // GET /me's data.callsign
    long long parsed = -1, imported = -1, skippedDuplicates = -1, invalid = -1;  // POST /adif/import's
};
EqslInfoReply parseEqslInfoReply(std::string_view json);

// ── DxQSO (https://dxqso.org/developers and https://demo.dxqso.net/) ──
// Base https://api.dxqso.net (v1.14.0). Every request carries two tokens: "Authorization: Bearer <vendor_token>", which
// identifies the program (one per vendor, long-lived, requested from DxQSO support by email), and
// "dxqso-station-token: Bearer <station_token>", the user's (a station token for one station, or an account API key
// for all of them, made at dxqso.net → Stations; DxQSO Members only). GET /logbook/station/station_info/ is the user's
// station details. POST /upload takes up to 2,000 QSOs, as JSON {"qsos": [{"call", "band", "mode", "qso_date"
// (YYYYMMDD), "time_on" (HHMMSS or HHMM)}]} or raw ADIF as text/plain, and answers {"message": "QSOs processed",
// "inserted", "updated", "rejected", "results": [{"action" (inserted, updated or rejected), "qso_id", "call",
// "qso_date", "time_on", "band"}]}; the reply to an ADIF upload isn't shown, and how DxQSO tells a duplicate isn't said.
// GET /logbook/download?format=adif (or json) gives your log, a page at a time: a page's X-Next-Token header goes back
// as the next request's X-Next-Token header, "until it is empty — a page can be short while more remain"; qso_since
// (2025-01-01T00:00:00, its zone not given) keeps it to QSOs changed since. The page size, a page's layout (its own
// ADIF header or not), error bodies and rate limits aren't documented, and the full reference (dxqso.org/api) renders
// only in a browser.
// ADIF Lint sends at most this many QSOs in an upload (DxQSO takes 2,000).
constexpr size_t kDxqsoBatch = 500;
struct DxqsoResult {
    std::string action, qsoId, call, date, time, band;  // date YYYYMMDD and time HHMM[SS], as sent
};
struct DxqsoReply {
    bool ok = false;
    std::string message;
    long long inserted = -1, updated = -1, rejected = -1;
    std::vector<DxqsoResult> results;  // one a QSO, when the reply lists them
};
DxqsoReply parseDxqsoReply(std::string_view json, long status);
// The reply's result for a QSO sent: the same call, date, band and time to the minute (DxQSO echoes the four); nullptr
// when it lists none for it.
const DxqsoResult *findDxqsoResult(const DxqsoReply &r, std::string_view call, std::string_view date, std::string_view time,
                                   std::string_view band);
// A page of GET /logbook/download as ADIF to join to the pages before it: the first as it came, a later one without its
// header (everything to its <EOH>), so the pages read as one file.
std::string dxqsoPageRecords(std::string_view page, bool first);

// ── QRZCQ logbook upload (https://www.qrzcq.com/page/developers, read 2026-11-07) ──
// Part of QRZCQ's "JSON API for account data", which the page marks ALPHA, "PLEASE USE AT YOU OWN RISK"; its XML
// lookup is "THE ONLY OFFICIAL SUPPORTED API". "post a json encoded object" to https://ssl.qrzcq.com/api/logupload:
// auth (call, key) and data (adif: the ADIF file, as a JSON string; the page prints the object PHP-style, so the
// nesting is read from that). It answers status "OK", message "DATA_QUEUED", method "logupload" (with the key masked),
// or status "ERROR" and a message such as "AUTH_REQUIRED". The log is processed later, so nothing is said QSO by QSO,
// nor of duplicates. "You should post no more than 1x per minute." Where an account finds its key isn't documented.
std::string qrzcqLogUploadJson(std::string_view call, std::string_view key, std::string_view adif);
struct QrzcqReply {
    bool ok = false;      // status OK
    bool queued = false;  // message DATA_QUEUED
    std::string status, message;
};
QrzcqReply parseQrzcqReply(std::string_view json);
constexpr long long kQrzcqUploadEvery = 60;  // seconds between uploads, as QRZCQ asks

// ── Awards (the Awards window) ──
// What a site says of one of its awards: what it takes, and whether you have it. Each site's are its own programme's,
// never another's (ClubsOTA's are not POTA's; eQSL.info's not ARRL's or eQSL.cc's).
struct Award {
    std::string id, code, name, description, category, metric;
    long long threshold = -1;  // what it takes (ClubsOTA's threshold, eQSL.info's required count); -1 not given
    int tier = 0;              // ClubsOTA's tier_rank: its place in its series (1 the first); 0 not given
    std::string colour;        // the site's badge colour, "#RRGGBB"; "" none
    bool earned = false;
    std::string earnedOn;      // when, as the site wrote it ("" not given)
    double progress = -1;      // how far you are, as the site counts it; -1 not given
    double percent = -1;       // 0-100; -1 not given
    std::string status;        // the site's own word (eQSL.info: COMPLETE...)
    std::string certificate;   // eQSL.info: the serial of a certificate issued for it
};
// ClubsOTA (https://clubsota.app/api/docs and GET /api/v1/awards/definitions, read 2026-11-07): GET /awards/definitions
// is public and answers {"ok": true, "data": {"definitions": [{"id", "code", "name", "description", "category"
// (activator, club or hunter), "metric" (locations, unique_parks, qsos...), "threshold", "tier_rank", "badge_color"}]}}:
// 52 of them, flat (a series is its tiers by category and metric), with no image. GET /me/awards (profile:read and
// awards:read) is "Earned awards.", its fields not documented: an earned award is read from an array (data, or
// data.awards, data.earned...) of objects naming a definition by its id (award_id, definition_id, or id), or its code,
// or an object "award"/"definition" holding them; its date from earned_at, awarded_at, achieved_at or created_at.
// Progress toward one not earned isn't documented (GET /me/stats/enriched only mentions "award progress").
std::vector<Award> parseClubsotaAwardDefinitions(std::string_view json, std::string *error);
// Marks the definitions /me/awards says you earned; how many it named (an award it named that isn't among the
// definitions is added as it came); -1 with `error` when it isn't a reply.
long long applyClubsotaEarned(std::string_view json, std::vector<Award> *awards, std::string *error);
// eQSL.info (https://www.eqsl.info/ #api-docs, read 2026-11-07; fields listed in prose, with no example): GET /awards
// (awards:read) is "the catalog", each with "name, category, required count, rules"; GET /awards/progress
// (awards:read) "Recalculates progress, then returns how far you are on each award and whether you are eligible
// (status COMPLETE)": earned, in_progress, and awards[] with progress, percent, status, eligible; GET /certificates
// (certificates:read) lists those issued: id, serial, verification_code, award_id, award_name, callsign, issued_at,
// revoked. Which key names an award in progress isn't documented: it is matched by award_id, id or code, else by name.
std::vector<Award> parseEqslInfoAwards(std::string_view json, std::string *error);
long long applyEqslInfoProgress(std::string_view json, std::vector<Award> *awards, std::string *error);
long long applyEqslInfoCertificates(std::string_view json, std::vector<Award> *awards, std::string *error);
// The awards in the order the window shows them: by category (as the site first listed it), then series (metric),
// then what it takes.
void sortAwards(std::vector<Award> *awards);

// ── Wavelog (docs.wavelog.org/developer/api, and its source on github.com/wavelog/wavelog master: Api.php,
// Api_model.php, Logbook_model.php; read 2026-11-07, Wavelog 3.2.5) ──
// A web logbook people run themselves; its v1 API is /index.php/api/<method> ("index.php/" may be left out on some web
// servers). Keys ("wl" and 13 hex digits) are made on Wavelog's API page, read-only (r) or read-write (rw).
// GET /api/auth/{key} answers XML <auth><status>Valid</status><rights>rw</rights></auth>, or <auth><message>Key Invalid
// - either not found or disabled</message></auth>. GET /api/station_info/{key} lists the station locations:
// station_id, station_profile_name, station_callsign, station_gridsquare, station_active ("1" or null)...
// POST /api/qso takes JSON {"key", "station_profile_id", "type": "adif", "string": "<call:5>...<eor>"} (a read-write
// key), skips a QSO it has (same station, call, band, mode and minute) with a "Duplicate for <call>" message, and
// answers 201 {"status": "created", "adif_count", "adif_errors": 0, "messages": [...]}, 400 {"status": "abort", ...}
// when the import had errors, 401 a wrong key or a station not the key owner's, 403 a read-only key. It reports no
// QSO by QSO, so ADIF Lint sends one at a time. Posted QSOs don't start Wavelog's QRZ.com upload or callbook lookup.
std::string wavelogQsoJson(std::string_view key, std::string_view stationId, std::string_view adifRecord);
struct WavelogReply {
    bool created = false;    // status "created" with no ADIF errors
    bool duplicate = false;  // a message says the QSO was a duplicate
    long long count = -1, errors = -1;
    std::string status, reason, message;  // status; reason (401/403); the first message, without its HTML
};
WavelogReply parseWavelogReply(std::string_view json);
// The auth reply's status and rights ("rw", "r"); false when it isn't one.
bool parseWavelogAuth(std::string_view xml, bool *valid, std::string *rights, std::string *message);

// ── OpenHamClock (github.com/accius/openhamclock, docs/API.md and README.md, MIT licence) ──
// A station dashboard people run themselves (http://localhost:3000 by default) or use at openhamclock.com; the docs
// ask integrations to use a copy people run. POST /api/qso-layer takes one QSO, an array, or {"qsos": [...]} (100 at
// most): call (required), grid (2 to 8 characters) or lat and lon (one of them required), freq (MHz), band, mode,
// timestamp (ISO 8601 or epoch ms), label, color; it answers {"ok": true, "accepted", "rejected", "stored"}, 400 when
// no QSO is valid. The same call, timestamp and freq replace the copy stored. It is a live map layer ("Logged QSOs
// (API)"), kept in memory for 24 hours, not a log. Writes need "Authorization: Bearer <API_WRITE_KEY>" when the server
// has one (401 no key, 403 a wrong one); 20 writes a minute from an address. The QSO layer is one of the two contracts
// the docs call stable. GET /api/version and GET /api/health answer without a key.
// One QSO for the layer, from a log's fields; "" when it has no CALL or GRIDSQUARE (OpenHamClock needs a place).
std::string openHamClockQsoJson(std::string_view call, std::string_view grid, std::string_view freqMhz, std::string_view band,
                                std::string_view mode, std::string_view qsoDate, std::string_view timeOn);
struct OpenHamClockReply {
    bool ok = false;
    long long accepted = -1, rejected = -1, stored = -1;
    std::string message;
};
OpenHamClockReply parseOpenHamClockReply(std::string_view json, long status);

}  // namespace adif::services
