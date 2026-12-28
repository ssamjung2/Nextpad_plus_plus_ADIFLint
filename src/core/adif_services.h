// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The requests and replies of the online services in the integration catalog (data/integrations/catalog.json):
// ClubsOTA, eQSL.info, DxQSO, QRZCQ's log upload, Club Log's REST API, Wavelog and OpenHamClock; and the awards ClubsOTA,
// eQSL.info, POTA, QRZ.com and LoTW report, as their own documentation describes them. Plain C++17: it makes the requests'
// bodies and reads the replies.
//
// Network: none here; the plugin sends the requests (Services/Lookup.mm and the services that use it).
// Sources: every fact below is from the page named beside it, read 2026-11-07 unless it says otherwise.
#pragma once

#include "adif_country.h"
#include "adif_lint.h"

#include <map>
#include <string>
#include <string_view>
#include <vector>

namespace adif::services {

// MARK: - ClubsOTA

// ClubsOTA (https://clubsota.app/api/docs): REST API v1 at https://clubsota.app/api/v1, "for third-party logger
// integrations". Tokens are made at https://clubsota.app/settings/api (signed in), start "cota_", carry scopes
// (spots:read, spots:write, logs:write, parks:read, awards:read, profile:read, clubs:read, schedule:write) and are sent as
// "Authorization: Bearer cota_…". Every reply is {"ok": true, "data": {...}, "meta": {...}} or {"ok": false, "error":
// "message", "code": "ERROR_CODE", "details": {...}}; 401 a missing, invalid or expired token, 403 a token without the
// scope (or not the owner), 422 a rejected request, 404 not found, 503 a dependency down. GET /me (profile:read) is the
// current user's profile, its fields not documented. POST /spots (spots:write) takes JSON activator_callsign,
// park_reference ("US-0016"), frequency ("MHz or kHz"; the example "14.062"), mode, and optional comments and club_id.
// ClubsOTA is "an independent club-focused awards program and is not affiliated with Parks on the Air, Inc."; it documents
// no rate limit or terms of use.
// POST /logs (logs:write) takes an activation log, "multipart `adif` or JSON `adif`; optional `park_reference`,
// `club_id`", with "Strict validation: Call, Date, Time, Band, Mode", and "Returns `parse_errors`, `mutable_until`": a log
// can be withdrawn (DELETE /logs/{id}) or replaced (POST /logs/{id}/replace) for 30 days, then it is locked (LOG_LOCKED).
// Its help page: only activators upload; the park is MY_SIG_INFO (or the form's), SIG_INFO gives park-to-park credit. Not
// documented: the size limit, duplicates, parse_errors' shape, how a two-fer is taken.

/// A ClubsOTA reply: whether it succeeded, and what ADIF Lint reads of its data.
struct ClubsotaReply {
    bool ok = false;
    std::string error, code;  ///< the message and code of a failed request
    std::string callsign;     ///< data.callsign when the reply has one (GET /me's fields aren't documented)
    std::string logId, mutableUntil;  ///< POST /logs: data.id and data.mutable_until
    long long parseErrors = -1;       ///< POST /logs: how many parse errors data.parse_errors lists (-1: none given)
};
/// Reads a reply; text that isn't a JSON object is a failure, "not a ClubsOTA reply".
ClubsotaReply parseClubsotaReply(std::string_view json);
/// A self-spot for POST /spots: you, activating `park`, on `frequencyMhz` (as ADIF's FREQ has it) in `mode`; `comments`
/// left out when empty.
std::string clubsotaSpotJson(std::string_view activator, std::string_view park, std::string_view frequencyMhz, std::string_view mode,
                             std::string_view comments);
/// One activation log for POST /logs: {"adif": "...", "park_reference": "US-0016"}.
std::string clubsotaLogJson(std::string_view adif, std::string_view park);
/// One park's activation log: the park, and its records (DocModel group numbers).
struct ParkLog {
    std::string park;
    std::vector<int> groups;
};
/// The logs to send for these records (DocModel group numbers): one per park, in the order the parks first appear. A
/// QSO at several parks (a two-fer, MY_POTA_REF "US-0001,US-0002") goes in each park's log, as POTA asks for its own
/// (ClubsOTA doesn't say; inference). The park is myParks' (MY_POTA_REF, else MY_SIG_INFO), without its @location.
std::vector<ParkLog> clubsotaParkLogs(std::string_view text, const DocModel &m, const std::vector<int> &groups);

// MARK: - eQSL.info

// eQSL.info (https://www.eqsl.info/, "eQSL Public API", 31 methods; not eQSL.cc): base https://www.eqsl.info/api/v1. Keys
// are made at Dashboard → API Keys, start "eqsl_live_", are shown once and go only in the header "Authorization: Bearer
// eqsl_live_…", never in a URL. Replies are {"data": ..., "error": null, "meta": {...}}; errors carry error.code and
// error.message: 401 unauthorized, 403 forbidden (a scope missing), 404, 422 validation_error, 429 rate_limited ("120
// requests per minute per key"). GET /me (profile:read): data.id, callsign, display_name, grid, country, bio, created_at.
// POST /adif/import?mode=skip (qso:write) takes {"adif": "..."} or the file as text/plain, skips duplicates ("same call,
// date, band, mode, and minute") unless mode=merge, and answers data.parsed, imported, skipped_duplicates, invalid. Its
// policies (28 Aug 2026) say its legal entity is not yet established.

/// The most QSOs ADIF Lint sends in one import (the limit isn't documented; 120 requests a minute are allowed).
constexpr size_t kEqslInfoBatch = 100;
/// An eQSL.info reply: its error, or what ADIF Lint reads of its data.
struct EqslInfoReply {
    bool ok = false;
    std::string code, message;  ///< error.code and error.message
    std::string callsign;       ///< GET /me's data.callsign
    long long parsed = -1, imported = -1, skippedDuplicates = -1, invalid = -1;  ///< POST /adif/import's
};
/// Reads a reply: ok when it carries data and no error.
EqslInfoReply parseEqslInfoReply(std::string_view json);

// MARK: - DxQSO

// DxQSO (https://dxqso.org/developers and https://demo.dxqso.net/): base https://api.dxqso.net (v1.14.0). Every request
// carries two tokens: "Authorization: Bearer <vendor_token>", which identifies the program (one per vendor, long-lived,
// requested from DxQSO support by email), and "dxqso-station-token: Bearer <station_token>", the user's (a station token
// for one station, or an account API key for all of them, made at dxqso.net → Stations; DxQSO Members only). GET
// /logbook/station/station_info/ is the user's station details. POST /upload takes up to 2,000 QSOs, as JSON {"qsos":
// [{"call", "band", "mode", "qso_date" (YYYYMMDD), "time_on" (HHMMSS or HHMM)}]} or raw ADIF as text/plain, and answers
// {"message": "QSOs processed", "inserted", "updated", "rejected", "results": [{"action" (inserted, updated or rejected),
// "qso_id", "call", "qso_date", "time_on", "band"}]}; the reply to an ADIF upload isn't shown, and how DxQSO tells a
// duplicate isn't said.
// GET /logbook/download?format=adif (or json) gives your log, a page at a time: a page's X-Next-Token header goes back as
// the next request's X-Next-Token header, "until it is empty — a page can be short while more remain"; qso_since
// (2025-01-01T00:00:00, its zone not given) keeps it to QSOs changed since. The page size, a page's layout (its own ADIF
// header or not), error bodies and rate limits aren't documented, and the full reference (dxqso.org/api) renders only in a
// browser.

/// The most QSOs ADIF Lint sends in an upload (DxQSO takes 2,000).
constexpr size_t kDxqsoBatch = 500;
/// One QSO's line in an upload's results.
struct DxqsoResult {
    std::string action, qsoId, call, date, time, band;  ///< date YYYYMMDD and time HHMM[SS], as sent
};
/// A reply to POST /upload.
struct DxqsoReply {
    bool ok = false;
    std::string message;
    long long inserted = -1, updated = -1, rejected = -1;
    std::vector<DxqsoResult> results;  ///< one a QSO, when the reply lists them
};
/// Reads a reply by its body and HTTP status: ok for a 2xx status.
DxqsoReply parseDxqsoReply(std::string_view json, long status);
/// The reply's result for a QSO sent: the same call, date, band and time to the minute (DxQSO echoes the four); nullptr
/// when it lists none for it.
const DxqsoResult *findDxqsoResult(const DxqsoReply &r, std::string_view call, std::string_view date, std::string_view time,
                                   std::string_view band);
/// A page of GET /logbook/download as ADIF to join to the pages before it: the first as it came, a later one without its
/// header (everything to its <EOH>), so the pages read as one file.
std::string dxqsoPageRecords(std::string_view page, bool first);

// MARK: - QRZCQ

// QRZCQ's logbook upload (https://www.qrzcq.com/page/developers, read 2026-11-07): part of QRZCQ's "JSON API for account
// data", which the page marks ALPHA, "PLEASE USE AT YOU OWN RISK"; its XML lookup is "THE ONLY OFFICIAL SUPPORTED API".
// "post a json encoded object" to https://ssl.qrzcq.com/api/logupload: auth (call, key) and data (adif: the ADIF file, as
// a JSON string; the page prints the object PHP-style, so the nesting is read from that). It answers status "OK", message
// "DATA_QUEUED", method "logupload" (with the key masked), or status "ERROR" and a message such as "AUTH_REQUIRED". The
// log is processed later, so nothing is said QSO by QSO, nor of duplicates. "You should post no more than 1x per minute."
// Where an account finds its key isn't documented.

/// The body of a log upload: auth (call, key) and data (the ADIF file).
std::string qrzcqLogUploadJson(std::string_view call, std::string_view key, std::string_view adif);
/// A reply to a log upload.
struct QrzcqReply {
    bool ok = false;      ///< status OK
    bool queued = false;  ///< message DATA_QUEUED
    std::string status, message;
};
/// Reads a reply; text that isn't a JSON object is a failure, "not a QRZCQ reply".
QrzcqReply parseQrzcqReply(std::string_view json);
constexpr long long kQrzcqUploadEvery = 60;  ///< seconds between uploads, as QRZCQ asks

// MARK: - Club Log

// Club Log's REST API v1 (clublog.org/support/knowledgebase/rest-api/: getting-started, api-keys, excessive-api-usage,
// how-to-upload-qsos-in-real-time and "Club Log API information for LLMs", updated 2026-10-30, read 2026-11-08): base
// https://clublog.org/api/v1. Its PHP endpoints (putlogs.php, realtime.php) are the "Legacy API ... not available for new
// projects". Each user makes a token (Settings, API tab; shown once, starts "cl_"), sent as "Authorization: Bearer cl_…";
// a test-mode token checks writes without storing them. Every request needs "a HTTP agent which can be uniquely mapped to
// the owner of the code by their product name or callsign". Allowance: "60 requests in a minute and 1,000 requests in a
// UTC day, for the account", whatever programs use it; a batch counts as one request.
// POST /qso takes one contact: call (required: "a callsign on the account that owns the token") and either dxcall,
// datetime, band and mode, or adif (one record). POST /qso/batch takes {"qsos": [...]}, "between one and a hundred", each
// as /qso's, and answers 200 with "results", "one entry per item, each with its own status and qsoid"; one refused
// ("rejected") doesn't undo the others. A /qso reply's status is "created" (201, with the qsoid to keep), "duplicate" or
// "updated" (200); a test-mode token answers "created" with qsoid null and test_mode true. Successful replies have no
// envelope; errors are {"error": {"code", "message", "details"}}: 401 unauthorized (don't retry), 403 forbidden (the
// callsign isn't on the account), 404 not_found, 422 unprocessable (fix the request; don't resend it), 429 rate_limited
// (wait Retry-After, also details.retry_after), 500 server_error (it may or may not have been applied; don't repeat a
// write at once). The pages give these replies in prose only, with no JSON shown, so parseClubLogReply reads each key
// where the prose puts it, at the top of a /qso reply and in each of a batch's results, and takes no answer as stored
// that it can't read.

/// The most QSOs in one batch, as Club Log takes ("between one and a hundred").
constexpr size_t kClubLogBatch = 100;
/// A QSO for POST /qso/batch.
struct ClubLogQso {
    std::string call;  ///< the account's callsign the QSO is logged under
    std::string adif;  ///< one record, ending <EOR>
};
/// The body of POST /qso/batch: {"qsos":[{"call":"K1AB","adif":"…"}, …]}.
std::string clublogBatchJson(const std::vector<ClubLogQso> &qsos);
/// One QSO's result: a /qso reply's, or an item of a batch's.
struct ClubLogResult {
    std::string status;   ///< created, updated, duplicate, rejected; "" when the reply doesn't say
    std::string qsoid;    ///< created: Club Log's id for it
    std::string message;  ///< why it was rejected, or what Club Log adds ("warning")
    bool testMode = false;  ///< a test-mode token's answer: nothing was stored
    /// Club Log has it: created, updated, or a duplicate of one it had, and not a test-mode answer.
    bool stored() const { return !testMode && (status == "created" || status == "updated" || status == "duplicate"); }
};
/// A reply to POST /qso or /qso/batch.
struct ClubLogReply {
    int http = 0;                        ///< the HTTP status
    std::string code, message;           ///< error.code and error.message; "" for a success
    long long retryAfter = 0;            ///< error.details.retry_after (seconds), for 429
    std::vector<ClubLogResult> results;  ///< a batch's results, in order; a /qso reply as one
    /// A success: a 2xx status and no error.
    bool ok() const { return http >= 200 && http < 300 && code.empty(); }
};
/// Reads a reply by its HTTP status and body. A failed status without an error body gets a code from the status
/// ("unauthorized", "rate_limited"...); a 2xx body that can't be read is code "unreadable".
ClubLogReply parseClubLogReply(int httpStatus, std::string_view body);

// MARK: - Awards

/// What a site says of one of its awards (the Awards window): what it takes, and whether you have it. Each site's are its
/// own programme's, never another's (ClubsOTA's are not POTA's; eQSL.info's not ARRL's or eQSL.cc's).
struct Award {
    std::string id, code, name, description, category, metric;
    long long threshold = -1;  ///< what it takes (ClubsOTA's threshold, eQSL.info's required count); -1 not given
    int tier = 0;              ///< ClubsOTA's tier_rank: its place in its series (1 the first); 0 not given
    std::string colour;        ///< the site's badge colour, "#RRGGBB"; "" none
    bool earned = false;
    std::string earnedOn;      ///< when, as the site wrote it ("" not given)
    double progress = -1;      ///< how far you are, as the site counts it; -1 not given
    double percent = -1;       ///< 0-100; -1 not given
    std::string status;        ///< the site's own word (eQSL.info: COMPLETE...)
    std::string certificate;   ///< eQSL.info: the serial of a certificate issued for it
};
// ClubsOTA (https://clubsota.app/api/docs and GET /api/v1/awards/definitions, read 2026-11-07): GET /awards/definitions is
// public and answers {"ok": true, "data": {"definitions": [{"id", "code", "name", "description", "category" (activator,
// club or hunter), "metric" (locations, unique_parks, qsos...), "threshold", "tier_rank", "badge_color"}]}}: 52 of them,
// flat (a series is its tiers by category and metric), with no image. GET /me/awards (profile:read and awards:read) is
// "Earned awards.", its fields not documented: an earned award is read from an array (data, or data.awards,
// data.earned...) of objects naming a definition by its id (award_id, definition_id, or id), or its code, or an object
// "award"/"definition" holding them; its date from earned_at, awarded_at, achieved_at or created_at. Progress toward one
// not earned isn't documented (GET /me/stats/enriched only mentions "award progress").
/// The award definitions in a reply to GET /awards/definitions; empty, with `error`, when it isn't one.
std::vector<Award> parseClubsotaAwardDefinitions(std::string_view json, std::string *error);
/// Marks the definitions /me/awards says you earned; how many it named (an award it named that isn't among the
/// definitions is added as it came); -1 with `error` when it isn't a reply.
long long applyClubsotaEarned(std::string_view json, std::vector<Award> *awards, std::string *error);
// eQSL.info (https://www.eqsl.info/ #api-docs, read 2026-11-07; fields listed in prose, with no example): GET /awards
// (awards:read) is "the catalog", each with "name, category, required count, rules"; GET /awards/progress (awards:read)
// "Recalculates progress, then returns how far you are on each award and whether you are eligible (status COMPLETE)":
// earned, in_progress, and awards[] with progress, percent, status, eligible; GET /certificates (certificates:read) lists
// those issued: id, serial, verification_code, award_id, award_name, callsign, issued_at, revoked. Which key names an
// award in progress isn't documented: it is matched by award_id, id or code, else by name.
/// The catalogue in a reply to GET /awards; empty, with `error`, when it isn't one.
std::vector<Award> parseEqslInfoAwards(std::string_view json, std::string *error);
/// Gives each award GET /awards/progress names its progress, percent and status (earned when COMPLETE or eligible); how
/// many it named (one not in the catalogue is added as it came); -1 with `error` when it isn't a reply.
long long applyEqslInfoProgress(std::string_view json, std::vector<Award> *awards, std::string *error);
/// Marks each award GET /certificates names (unless revoked) as earned, with the certificate's serial, and its date when
/// none is known; how many it named; -1 with `error` when it isn't a reply.
long long applyEqslInfoCertificates(std::string_view json, std::vector<Award> *awards, std::string *error);
/// The awards in the order the window shows them: by category (as the site first listed it), then series (metric), then
/// tier and what it takes.
void sortAwards(std::vector<Award> *awards);

/// A badge's shape, for what kind of award it is: a shield for a count of places, an arch for an activity programme, a
/// round medal for a tier.
enum class BadgeShape { Shield, Arch, Medal };
/// A badge's metal: its tier (Bronze, Silver, Gold, Platinum, Diamond, Sapphire when the name says one, else gold).
enum class BadgeMetal { Gold, Bronze, Silver, Platinum, Diamond, Sapphire };
/// A badge's emblem: what the award counts.
enum class BadgeEmblem { Radio, Globe, States, Continents, Zones, Grid, Prefixes, Bands, Satellite, Parks, Hunter, Activator, Rover,
                         Summit, Island, Club };
/// How the Awards window draws an award's badge: no site serves badge images.
struct BadgeLook {
    BadgeShape shape = BadgeShape::Shield;
    BadgeMetal metal = BadgeMetal::Gold;
    BadgeEmblem emblem = BadgeEmblem::Radio;
    std::string title;   ///< upper case, at most 10 characters; "" none
    std::string ribbon;  ///< upper case; "" none
};
/// An award's badge, worked out from its name, code and rules: the shape and metal as their types say, the emblem what
/// is counted, the title the award's short name ("DXCC", "WAS", "HUNTER") and the ribbon what it takes or what sets it
/// apart ("100 ENTITIES", "20 M", "SILVER").
BadgeLook badgeLook(const Award &a);

// POTA (Parks on the Air): a callsign's public profile, GET https://api.pota.app/profile/{call} (no sign-in; observed live
// 2026-11-07: POTA documents no API, and pota.app's own pages read this one, as Spots & Hunting's POTA spots are read):
// awards[] (name, granted, endorsements[], lastEndorsed) and stats (activator: activations, parks, qsos; hunter: parks,
// qsos; awards, endorsements). The tiers are docs.pota.app/docs/achievements.html's (modified 2026-10-04): Bronze 10,
// Silver 20, Gold 30, Platinum 40, Diamond 50 and Sapphire 75 parks, then advanced tiers from 100.
/// A callsign's counts in its POTA profile; -1 for one not given.
struct PotaStats {
    std::string callsign;
    long long activations = -1, activatedParks = -1, huntedParks = -1, awards = -1, endorsements = -1;
};
/// The awards earned (each with its endorsements as its description), then, from the stats, the next Activator and Hunter
/// tiers to earn. Empty, with `error`, when the text isn't the profile.
std::vector<Award> parsePotaProfile(std::string_view json, PotaStats *stats, std::string *error);
/// The next standard tier above `parks`: its name and how many parks it takes; false from Sapphire (75) on, where the
/// advanced tiers' steps aren't listed here.
bool potaNextTier(long long parks, std::string *name, long long *need);

/// QRZ.com's own awards (its award pages, read through search summaries 2026-11-07 as qrz.com refused programs): World
/// Continents (a QSO with each of 6 continents), United States (the 50 states; DC counts as Maryland), Grid Squared (100
/// squares, 2 letters and 2 digits) and DX World (100 DXCC entities), counting only QSOs confirmed in the QRZ Logbook.
/// QRZ.com has no interface for programs to read your awards, so they are counted here from a log's QSOs QRZ.com
/// confirmed (APP_QRZLOG_STATUS C, as Import from QRZ.com Logbook writes it): an estimate, QRZ's own count deciding.
/// `confirmed` gets how many such QSOs there were. CONT and DXCC come from the country data where a QSO lacks them.
std::vector<Award> qrzLogAwards(std::string_view text, const DocModel &m, const CountryTable *countries, size_t *confirmed);

// LoTW: the DXCC credits ARRL granted to your DXCC record, GET https://lotw.arrl.org/lotwuser/logbook/qslcards.php
// ?login=&password= (&entity= for one of several DXCC records): lotw.arrl.org/lotw-help/developer-query-dxcc-credits/,
// read 2026-11-07. ADIF: the record in the header (APP_LoTW_DXCCRecord_Call, _Entity, _Country, _Updated;
// APP_LoTW_NUMREC), then one record per credit: DXCC, BAND, APP_LoTW_MODEGROUP (CW, PHONE, DATA),
// APP_LOTW_DELETED_ENTITY (Yes/No), CREDIT_GRANTED (ADIF's Credit enumeration: DXCC, DXCC_BAND, DXCC_MODE,
// DXCC_SATELLITE) and APP_LoTW_CREDIT_GRANTED (LoTW's: DXCC-M Mixed, DXCC-PH, DXCC-CW, DXCC-RTTY Digital, DXCC-SAT,
// DXCC-160 ... DXCC-2, DXCC-5B, DXCC-CHAL, and -HR Honor Roll); APP_LoTW_EOF ends it. A failed query is an HTML page,
// without <EOH>. What each award takes is ARRL's DXCC rules' (arrl.org/dxcc-rules, Section I, Rule 1, read 2026-11-07):
// 100 entities for each mode and band award; 5BDXCC 100 current entities on each of 80, 40, 20, 15 and 10 m; the
// Challenge 1,000 band-entities on 160 to 6 m but 60 m; deleted entities don't count for those two. Honor Roll (the
// top ten of the current list) isn't counted here: its mark moves with the list.
/// The DXCC record a credit report is for, from its header, and how much of the report was read.
struct LotwDxccRecord {
    std::string call, country, updated;
    int entity = 0;
    long long credits = -1;  ///< APP_LoTW_NUMREC
    size_t records = 0;      ///< the credit records read
    bool complete = false;   ///< APP_LoTW_EOF came: nothing was cut off
};
/// The awards with the entities credited toward each; empty with `error` (LoTW's own explanation from its HTML page,
/// when it gave one) when the text isn't a credit report.
std::vector<Award> parseLotwDxccCredits(std::string_view adif, LotwDxccRecord *record, std::string *error);

/// What a site last answered of its awards, kept so it isn't asked again the same day.
struct AwardsAnswer {
    double at = 0;             ///< when (Unix seconds); 0 never
    std::string who;           ///< whose: the callsign it was asked for
    std::string message;       ///< what the site's section says besides
    int severity = -1;         ///< the message's
    std::vector<Award> awards;
};
/// The answers by site, as the JSON kept; read back, an unreadable text or entry left out.
std::string awardsAnswersJson(const std::map<std::string, AwardsAnswer> &answers);
std::map<std::string, AwardsAnswer> parseAwardsAnswers(std::string_view json);

// MARK: - Wavelog

// Wavelog (docs.wavelog.org/developer/api, and its source on github.com/wavelog/wavelog master: Api.php, Api_model.php,
// Logbook_model.php; read 2026-11-07, Wavelog 3.2.5): a web logbook people run themselves; its v1 API is
// /index.php/api/<method> ("index.php/" may be left out on some web servers). Keys ("wl" and 13 hex digits) are made on
// Wavelog's API page, read-only (r) or read-write (rw).
// GET /api/auth/{key} answers XML <auth><status>Valid</status><rights>rw</rights></auth>, or <auth><message>Key Invalid
// - either not found or disabled</message></auth>. GET /api/station_info/{key} lists the station locations:
// station_id, station_profile_name, station_callsign, station_gridsquare, station_active ("1" or null)...
// POST /api/qso takes JSON {"key", "station_profile_id", "type": "adif", "string": "<call:5>...<eor>"} (a read-write
// key), skips a QSO it has (same station, call, band, mode and minute) with a "Duplicate for <call>" message, and
// answers 201 {"status": "created", "adif_count", "adif_errors": 0, "messages": [...]}, 400 {"status": "abort", ...}
// when the import had errors, 401 a wrong key or a station not the key owner's, 403 a read-only key. It reports no
// QSO by QSO, so ADIF Lint sends one at a time. Posted QSOs don't start Wavelog's QRZ.com upload or callbook lookup.

/// The body of POST /api/qso for one QSO: the key, the station location's id and the record.
std::string wavelogQsoJson(std::string_view key, std::string_view stationId, std::string_view adifRecord);
/// A reply to POST /api/qso.
struct WavelogReply {
    bool created = false;    ///< status "created" with no ADIF errors
    bool duplicate = false;  ///< a message says the QSO was a duplicate
    long long count = -1, errors = -1;  ///< adif_count and adif_errors; -1 not given
    std::string status, reason, message;  ///< status; reason (401/403); the first message, without its HTML
};
/// Reads a reply; text that isn't a JSON object is one with message "not a Wavelog reply".
WavelogReply parseWavelogReply(std::string_view json);
/// The auth reply's status and rights ("rw", "r"); false when it isn't one.
bool parseWavelogAuth(std::string_view xml, bool *valid, std::string *rights, std::string *message);

// MARK: - OpenHamClock

// OpenHamClock (github.com/accius/openhamclock, docs/API.md and README.md, MIT licence): a station dashboard people run
// themselves (http://localhost:3000 by default) or use at openhamclock.com; the docs ask integrations to use a copy people
// run. POST /api/qso-layer takes one QSO, an array, or {"qsos": [...]} (100 at most): call (required), grid (2 to 8
// characters) or lat and lon (one of them required), freq (MHz), band, mode, timestamp (ISO 8601 or epoch ms), label,
// color; it answers {"ok": true, "accepted", "rejected", "stored"}, 400 when no QSO is valid. The same call, timestamp and
// freq replace the copy stored. It is a live map layer ("Logged QSOs (API)"), kept in memory for 24 hours, not a log.
// Writes need "Authorization: Bearer <API_WRITE_KEY>" when the server has one (401 no key, 403 a wrong one); 20 writes a
// minute from an address. The QSO layer is one of the two contracts the docs call stable. GET /api/version and GET
// /api/health answer without a key.

/// One QSO for the layer, from a log's fields; "" when it has no CALL or GRIDSQUARE (OpenHamClock needs a place).
std::string openHamClockQsoJson(std::string_view call, std::string_view grid, std::string_view freqMhz, std::string_view band,
                                std::string_view mode, std::string_view qsoDate, std::string_view timeOn);
/// A reply to POST /api/qso-layer.
struct OpenHamClockReply {
    bool ok = false;
    long long accepted = -1, rejected = -1, stored = -1;
    std::string message;
};
/// Reads a reply by its body and HTTP status: ok for a 2xx status with "ok": true.
OpenHamClockReply parseOpenHamClockReply(std::string_view json, long status);

}  // namespace adif::services
