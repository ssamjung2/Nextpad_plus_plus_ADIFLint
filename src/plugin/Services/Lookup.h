// Network work: QRZ.com XML and HamQTH callbook clients, the LoTW confirmation
// report, POTA spots, uploads to QRZ.com Logbook, Club Log, eQSL, World Radio League, HRDLog.net
// and HamQTH: the code behind the integration catalog's providers (registerBuiltinProviders,
// Integrations.h).
//
// What each service is (its name, credential, help, whether it can be tested) is its catalog entry
// (data/integrations/catalog.json); ADIFSource is how this code names the ones it implements (each
// entry's legacySource). Credentials are kept in the login Keychain and the accounts' order and
// switches in ADIFLint-integrations.json, both by Integrations.h; the functions below are this
// code's names for them. All requests use HTTPS.
//
// Tests set ADIFLINT_FAKE_LOOKUP_DIR: responses are then read from
// <dir>/qrz/<CALL>.xml, <dir>/hamqth/<CALL>.xml and <dir>/lotw/lotwreport.adi
// instead of the network, and credentials live in memory instead of the
// Keychain (every source starts with a "TEST" account).
//
// Threading: called on the main thread; every completion on the main queue. The requests' handlers run on their session's queue
//            and hand the answer on (httpSend, httpExchangeHeaders), and the country file is unzipped on a global queue. The TQSL
//            passphrases may be read on another queue (Settings' status snapshot): test mode's store is locked for it.
#pragma once

#import <Foundation/Foundation.h>

#include "adif_import.h"
#include "adif_upload.h"

#include <map>
#include <string>
#include <vector>

typedef NS_ENUM(NSInteger, ADIFSource) {
    ADIFSourceQRZ = 0,         // callbook (Enrich)
    ADIFSourceHamQTH = 1,      // callbook (Enrich)
    ADIFSourceLoTW = 2,        // your QSOs and confirmations (Import)
    ADIFSourceQRZLogbook = 3,  // upload: the logbook's API key
    ADIFSourceClubLog = 4,     // upload: a Club Log REST API token (5 was its old program key)
    ADIFSourceEQSL = 6,        // upload: eQSL username and password
    ADIFSourceTqsl = 7,        // upload: the TQSL callsign certificate's password, if it has one
    ADIFSourceWRL = 8,          // upload: World Radio League API key
    ADIFSourceHRDLog = 9,       // upload: HRDLog.net callsign and upload code
    ADIFSourceCountryData = 10, // Enrich only: AD1C's country file, offline (no account); 8 before 1.7
};

// What a source signs in with.
typedef NS_ENUM(NSInteger, ADIFCredentialKind) {
    ADIFCredentialAccount,  // username + password
    ADIFCredentialAPIKey,   // a single key
};

// From the integration catalog (Integrations.h).
NSString *ADIFSourceName(ADIFSource source);         // "QRZ.com", "HamQTH", "LoTW"
ADIFCredentialKind ADIFSourceCredentialKind(ADIFSource source);
NSString *ADIFSourceCredentialHelp(ADIFSource source);  // what to enter, for the Settings window
NSString *ADIFSourceUserLabel(ADIFSource source);       // "Username" or "Email"
NSString *ADIFSourceSecretLabel(ADIFSource source);     // "Password" or "API key"
BOOL ADIFSourceCanTest(ADIFSource source);              // a sign-in test exists
BOOL ADIFLookupFakeMode(void);

// Keychain: one credential per account. An integration's first account has no label. QRZ.com Logbook and LoTW keep one
// account for each log as well, labelled by the log's callsign.
struct ADIFAccountRef {
    ADIFSource source;
    std::string label;  // empty: the integration's first account
};
BOOL ADIFAllowsManyAccounts(ADIFSource source);  // QRZ.com Logbook and LoTW: one account for each log
NSString *ADIFSavedAccount(ADIFSource source, NSString *label = nil);  // username (or "API key"); nil if none saved
NSString *ADIFSavedSecret(ADIFSource source, NSString *label = nil);  // the saved password or key; Settings shows only that one is saved
BOOL ADIFHasSavedSecret(ADIFSource source, NSString *label = nil);  // a credential is saved (for the label, or any of the source's when nil)
BOOL ADIFHasSecret(ADIFSource source, NSString *label = nil);  // a saved credential whose account is on: lookups, imports and uploads use it
BOOL ADIFSourceOn(ADIFSource source, NSString *label = nil);  // the account is on (Settings, Accounts); off keeps its credential
BOOL ADIFSaveCredential(ADIFSource source, NSString *user, NSString *secret, NSString **error, NSString *label = nil);
BOOL ADIFDeleteCredential(ADIFSource source, NSString *label = nil);
std::vector<ADIFAccountRef> ADIFAccounts();  // the saved accounts, in the order Settings lists them
// The account a log with this callsign uses (QRZ.com Logbook, LoTW): the one its station profile chose, else the enabled
// one labelled with the callsign, else the integration's first enabled one (integrations::logbookLabel). @"" for the first
// account, otherwise its label; nil when none is on.
NSString *ADIFAccountLabelFor(ADIFSource source, NSString *call);
// The callbook that Look up starts with and Station lookup uses (ADIFSource: QRZ.com or HamQTH): the first callbook account
// that is on, in the order Settings lists them; -1 for none.
int ADIFLookupDefault(void);

// Test a typed credential before it is saved: it stands in for the saved one for the test only. Completion on the main queue.
void ADIFTestCredential(ADIFSource source, NSString *label, NSString *user, NSString *secret, void (^done)(BOOL ok, NSString *message));


typedef void (^ADIFCallbookDone)(BOOL found, const std::map<std::string, std::string> &raw, NSString *error, BOOL fatal);

// One client per Enrich run: keeps the session and a cache of answers.
@interface ADIFCallbookClient : NSObject
- (instancetype)initWithSource:(ADIFSource)source agent:(NSString *)agent;
// Completion runs on the main queue. `fatal` means stop (bad login, service down).
- (void)lookup:(NSString *)call completion:(ADIFCallbookDone)done;
@property(nonatomic, readonly) NSString *notice;  // a message from the service to show the user
@end

// Current POTA activator spots from https://api.pota.app/spot/activator (a JSON
// array of objects). In test mode, <ADIFLINT_FAKE_LOOKUP_DIR>/pota/spots.json.
// Completion on the main queue: the objects (NSDictionary only) or an error.
void ADIFFetchPotaSpots(NSString *agent, void (^done)(NSArray<NSDictionary *> *spots, NSString *error));

// ── Uploads (completion on the main queue) ──────────────────────────────────

// QRZ.com Logbook: one INSERT with the saved API key. `reply` is the body ("RESULT=OK&LOGID=...").
void ADIFQrzLogbookInsert(NSString *agent, NSString *adi, BOOL replace, void (^done)(NSString *reply, NSString *error));
// TQSL's certificate password, or nil (for tqsl -p).
NSString *ADIFTqslPassword(void);
// A callsign certificate's own passphrase (Station Profiles' TQSL Certificate), kept in the
// Keychain by callsign, or nil. Upload to LoTW uses it before the one in Settings.
NSString *ADIFTqslPassphrase(NSString *call);
BOOL ADIFSaveTqslPassphrase(NSString *call, NSString *passphrase, NSString **error);
BOOL ADIFForgetTqslPassphrase(NSString *call);

// Club Log's REST API (adif_services.h): POST /qso/batch with up to 100 QSOs ({"qsos": [...]}, from
// adif::services::clublogBatchJson), with the saved token. `status` is the HTTP code (0 when nothing came back);
// `retryAfter` the Retry-After header's seconds, 0 none.
void ADIFClubLogBatch(NSString *agent, NSString *json, void (^done)(NSInteger status, NSString *body, long long retryAfter, NSString *error));
// eQSL ImportADIF.cfm: the saved username and password; `reply` is the returned page.
void ADIFEqslUpload(NSString *agent, NSString *adiFile, NSString *fileName, void (^done)(NSString *reply, NSString *error));

// World Radio League's ADIF import (adif::WrlImport), with the saved API key: start one (POST
// /v1/imports, programId "ADIF Lint"), send the file to its upload address (PUT, without the key;
// sent once more if the first try fails), and ask how it goes (GET /v1/imports/{id}). Errors in
// words (adif::wrlErrorText); `retryAfter` is a 429's Retry-After in seconds. Test mode: answers
// from <fake dir>/wrl/start.txt and import.txt when present ("HTTP 409\nRetry-After: 30\n\n{json}",
// the status line and headers optional), else a successful import; each request noted in uploads.log.
void ADIFWrlStartImport(NSString *agent, void (^done)(const adif::WrlImport &imp, NSString *error));
void ADIFWrlUploadFile(NSString *agent, NSString *url, NSString *adiFile, void (^done)(NSString *error));
void ADIFWrlImportStatus(NSString *agent, NSString *importId, void (^done)(const adif::WrlImport &imp, long long retryAfter, NSString *error));

// HRDLog.net (adif::hrdlogBody), with the saved callsign and upload code: one QSO inserted, or
// with `key` (adif::qsoKeyAdi) updated. Test mode: noted in uploads.log; <CALL:4>DUPE is a duplicate.
void ADIFHrdlogSend(NSString *agent, NSString *adi, NSString *key, void (^done)(const adif::HrdlogReply &reply, NSString *error));
// HamQTH API v2 (adif::hamqthQsoJson): one QSO, POST or with `replace` PUT, signed in with the saved
// HamQTH account (the token kept for its hour, and signed in again once if it has run out).
// `status` is the HTTP status and `detail` the problem's detail. Test mode: noted in uploads.log;
// a POST of CALL DUPE is 409.
void ADIFHamqthSendQso(NSString *agent, NSString *json, BOOL replace, void (^done)(NSInteger status, NSString *detail, NSString *error));

// ── Spots and the QSO you log, to the services added with the catalog (completion on the main queue) ──
// adif_services.h and adif_upload.h say what each documents. `message` is why it failed (nil on success).

// HRDLog.net On Air (adif::hrdlogOnAirBody): your frequency (Hz), mode and rig, with the saved callsign and upload code;
// `station` when the log's station callsign isn't the account's. Test mode: noted in uploads.log, without the code.
void ADIFHrdlogOnAir(NSString *agent, long long hz, NSString *mode, NSString *radio, NSString *station, void (^done)(BOOL ok, NSString *message));
// ClubsOTA: a spot (adif::services::clubsotaSpotJson) with the saved token. Test mode: noted in uploads.log.
void ADIFClubsotaSpot(NSString *agent, NSString *json, void (^done)(BOOL ok, NSString *message));
// OpenHamClock: one QSO (adif::services::openHamClockQsoJson) to the QSO layer of the server the account names, with
// its write key when it has one. Test mode: noted in uploads.log.
void ADIFOpenHamClockQso(NSString *agent, NSString *json, void (^done)(BOOL ok, NSString *message));

// ── Uploads to the services added with the catalog (completion on the main queue) ──
// An integration's first usable account (its credential saved and on): the name or address it signs in with (an API
// key's "API key"), or nil when it has none.
NSString *ADIFIntegrationAccount(const char *integrationId);
// eQSL.info: an ADIF file to POST /adif/import?mode=skip (duplicates skipped), with the saved key. `reply` is the JSON
// answer (adif::services::parseEqslInfoReply). Test mode: noted in uploads.log; a QSO with CALL DUPE is a duplicate.
void ADIFEqslInfoImport(NSString *agent, NSString *adif, void (^done)(NSInteger status, NSString *reply, NSString *error));
// ClubsOTA: one activation log (adif::services::clubsotaLogJson) to POST /logs, with the saved token. Test mode: noted
// in uploads.log.
void ADIFClubsotaLog(NSString *agent, NSString *json, void (^done)(NSInteger status, NSString *reply, NSString *error));
// Wavelog: the station locations of the saved server and key (GET /index.php/api/station_info/{key}), each a dictionary
// with station_id, station_profile_name, station_callsign, station_active... Test mode: wavelog/station_info.json.
void ADIFWavelogStations(NSString *agent, void (^done)(NSArray<NSDictionary *> *stations, NSString *error));
// Wavelog: one QSO (an ADIF record) to a station location (POST /index.php/api/qso). `reply` is the JSON answer
// (adif::services::parseWavelogReply). Test mode: noted in uploads.log, without the key; CALL DUPE is a duplicate.
void ADIFWavelogQso(NSString *agent, NSString *stationId, NSString *adifRecord, void (^done)(NSInteger status, NSString *reply, NSString *error));
// DxQSO: an ADIF file (at most adif::services::kDxqsoBatch QSOs) to POST /upload as text/plain, with the vendor and
// station tokens. `reply` is the JSON answer (adif::services::parseDxqsoReply). Test mode: noted in uploads.log; a
// result for each QSO, CALL DUPE "updated".
void ADIFDxqsoUpload(NSString *agent, NSString *adif, void (^done)(NSInteger status, NSString *reply, NSString *error));
// QRZCQ's log upload (alpha; adif::services::qrzcqLogUploadJson): an ADIF file, with the saved callsign and logbook key.
// `reply` is the JSON answer (adif::services::parseQrzcqReply). Test mode: noted in uploads.log, without the key.
void ADIFQrzcqLogUpload(NSString *agent, NSString *adif, void (^done)(NSInteger status, NSString *reply, NSString *error));

// ── Awards and spots read from the services added with the catalog (completion on the main queue) ──
// ClubsOTA: GET https://clubsota.app/api/v1<path> ("/awards/definitions", "/me/awards", "/spots/board"); `signedIn`
// sends the saved token (fails at once when there is none). eQSL.info: GET https://www.eqsl.info/api/v1<path>
// ("/awards", "/awards/progress", "/certificates") with the saved key. `body` is the reply as it came.
// Test mode: <fake dir>/clubsota/<path with - for />.json and eqslinfo/..., else 404 (ClubsOTA) or 403 (eQSL.info).
void ADIFClubsotaGet(NSString *agent, NSString *path, BOOL signedIn, void (^done)(NSInteger status, NSString *body, NSString *error));
void ADIFEqslInfoGet(NSString *agent, NSString *path, void (^done)(NSInteger status, NSString *body, NSString *error));
// POTA: a callsign's public profile, GET https://api.pota.app/profile/<call> (no sign-in; adif_services.h). Only the
// callsign is sent. Test mode: <fake dir>/pota/profile.json, else 404.
void ADIFPotaProfileGet(NSString *agent, NSString *call, void (^done)(NSInteger status, NSString *body, NSString *error));
// LoTW: the DXCC credits on your DXCC record, GET https://lotw.arrl.org/lotwuser/logbook/qslcards.php with the LoTW
// account of Your Station's log (its documented form: login and password as query parameters, over HTTPS). `body` is
// the reply as it came (ADIF, or LoTW's HTML page explaining a failure). Test mode: <fake dir>/lotw/qslcards.adi.
void ADIFLotwDxccCredits(NSString *agent, void (^done)(NSInteger status, NSString *body, NSString *error));

// ── Imports, spots and data downloads (completion on the main queue) ────────

// Your QSOs from a site, as one ADIF text, for QSO dates `from` to `to`
// (YYYYMMDD; empty for all): LoTW (uploaded QSOs, confirmed or not), QRZ.com
// Logbook (every record), the eQSL InBox (eQSLs others sent you), eQSL.info
// (GET /adif/export: your QSOs) or DxQSO (GET /logbook/download, every page:
// it has no QSO-date filter, so the caller keeps the dates it wants). Test
// mode: <fake dir>/lotw/lotwreport.adi, qrzlog/fetch.txt, eqsl/inbox.adi,
// eqslinfo/export.adi, dxqso/download-1.adi (-2...).
void ADIFDownloadSiteQsos(adif::ImportSite site, NSString *from, NSString *to, void (^done)(NSString *adif, NSString *error));
// WWFF spots from https://spots.wwff.co/static/spots.json (WWFF asks for no more than
// one fetch every 30 seconds). Test mode: <fake dir>/wwff/spots.json.
void ADIFFetchWwffSpots(NSString *agent, void (^done)(NSArray<NSDictionary *> *spots, NSString *error));
// Spothole (spothole.app, API v3): spots from many programs at once. Its conditions of use
// (spothole.app/help/usage/clients#terms, read 2026-10-10): identify the software, poll at a
// sensible rate (it reads POTA every 2 minutes, so no faster than that), expect downtime,
// check for API changes now and then. No QRZ.com or HamQTH login is ever sent to it.
// The programs it knows (GET /api/v3/options, "activities"). Test mode: <fake dir>/spothole/options.json.
void ADIFFetchSpotholePrograms(NSString *agent, void (^done)(NSArray<NSDictionary *> *programs, NSString *error));
// Spots of these programs (comma-separated names), not QRT, from the last hour (GET /api/v3/spots).
// Test mode: <fake dir>/spothole/spots.json.
void ADIFFetchSpotholeSpots(NSString *agent, NSString *programs, void (^done)(NSArray<NSDictionary *> *spots, NSString *error));
// The Map's spots: these programs' (NO_ACTIVITY for plain DX spots from clusters and the RBN), not
// QRT, at most 1000, received after `receivedSince` (Spothole's received_time, for the next poll)
// or, when it is 0, in the last `maxAge` seconds (spothole.app/static/apidocs/openapi.yml, read
// 2026-10-19). Test mode: <fake dir>/spothole/map-spots.json, the query noted in uploads.log.
void ADIFFetchSpotholeMapSpots(NSString *agent, NSString *programs, long long receivedSince, long long maxAge,
                               void (^done)(NSArray<NSDictionary *> *spots, NSString *error));
// PSKReporter's reception reports for a query (adif::pskQueryUrl), as text. PSKReporter asks for
// no more than one query every five minutes (pskreporter.info/pskdev.html, read 2026-10-19): the
// caller keeps to that. Test mode: <fake dir>/pskreporter/query.xml, the query noted in uploads.log.
void ADIFFetchPskReports(NSString *agent, NSString *url, void (^done)(NSData *xml, NSString *error));
// ARRL's LoTW user activity list, https://lotw.arrl.org/lotw-user-activity.csv (about 6 MB).
// Test mode: <fake dir>/lotw/lotw-user-activity.csv.
void ADIFDownloadLotwUsers(NSString *agent, void (^done)(NSData *body, NSString *error));
// IOTA's island groups, https://www.iota-world.org/islands-on-the-air/downloads/download-file.html?path=groups.json
// (about 290 KB), only when the user asks (Settings). Test mode: <fake dir>/iota/groups.json.
void ADIFDownloadIotaGroups(NSString *agent, void (^done)(NSData *body, NSString *error));
// POTA's park list, https://pota.app/all_parks_ext.csv (about 9.5 MB: every park's name and
// place), only when the user asks (Settings). Test mode: <fake dir>/pota/all_parks_ext.csv.
void ADIFDownloadPotaParks(NSString *agent, void (^done)(NSData *body, NSString *error));
// The newest Big CTY cty.csv from www.country-files.com: the release list's first
// bigcty-*.zip, unzipped. `release` is its name ("bigcty-20260915").
// Test mode: <fake dir>/cty/cty.csv.
void ADIFDownloadCountryData(NSString *agent, void (^done)(NSString *ctyCsv, NSString *release, NSString *error));
