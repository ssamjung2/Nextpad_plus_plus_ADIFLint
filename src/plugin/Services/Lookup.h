// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The requests to the online services: the callbook clients (QRZ.com XML, HamQTH), uploads, imports, spots, awards and data
// downloads, the code behind the integration catalog's providers (integrations::registerBuiltinProviders). What each service is
// comes from its catalog entry (data/integrations/catalog.json); its accounts are asked of Integrations.h, by catalog id.
//
// Network:   each service's own API, with an account's credentials where it needs one (beside each function), through
//            Foundation/Network.h's services session and its User-Agent; HTTPS, but for OpenHamClock and Wavelog, which go to the
//            address the account gives. Nothing is sent in Offline Mode, nor in test mode (ADIFLookupFakeMode).
// Threading: called on the main thread; every completion on the main queue. The requests' handlers run on their session's queue
//            and hand the answer on, and the country file is unzipped on a global queue. The TQSL passphrases may be read on
//            another queue (Settings' status snapshot).
#pragma once

#import <Foundation/Foundation.h>

#include "adif_import.h"
#include "adif_upload.h"

#include <map>
#include <string>

/// The services this code knows by number: each one's catalog entry's legacySource, the number earlier versions' account
/// settings kept (and Enrich Log's enrichLast keeps), and Enrich's and Look up's sources, Country Data included. Stored
/// numbers: never changed.
typedef NS_ENUM(NSInteger, ADIFSource) {
    ADIFSourceQRZ = 0,         ///< callbook (Enrich)
    ADIFSourceHamQTH = 1,      ///< callbook (Enrich)
    ADIFSourceLoTW = 2,        ///< your QSOs and confirmations (Import)
    ADIFSourceQRZLogbook = 3,  ///< upload: the logbook's API key
    ADIFSourceClubLog = 4,     ///< upload: a Club Log REST API token (5 stays unused: earlier versions kept its program key there)
    ADIFSourceEQSL = 6,        ///< upload: eQSL username and password
    ADIFSourceTqsl = 7,        ///< upload: the TQSL callsign certificate's password, if it has one
    ADIFSourceWRL = 8,          ///< upload: World Radio League API key
    ADIFSourceHRDLog = 9,       ///< upload: HRDLog.net callsign and upload code
    ADIFSourceCountryData = 10, ///< Enrich only: AD1C's country file, offline (no account); 8 or 9 before 1.7 (Enrich Log reads those)
};

/// The source's name, from its catalog entry (Integrations.h): "QRZ.com", "HamQTH", "LoTW"; "Country Data" for that one.
NSString *ADIFSourceName(ADIFSource source);
/// Test mode: ADIFLINT_FAKE_LOOKUP_DIR is set (the harness sets it). Requests are then answered from the fixtures in that
/// folder (the paths beside each function; <dir>/uploads.log notes what would have been sent), and credentials live in memory,
/// not in the Keychain (every source starts with a "TEST" account, and holds a "TEST2" one's credential for a test to list). An
/// upload's line names the account it went as when that isn't the first (" as TEST2"). In Offline Mode the requests are refused as
/// outside the tests.
BOOL ADIFLookupFakeMode(void);

/// A callbook lookup's answer: whether the call was found, the record's fields as the service names them, an error, and
/// whether the error should stop the run.
typedef void (^ADIFCallbookDone)(BOOL found, const std::map<std::string, std::string> &raw, NSString *error, BOOL fatal);

/// A callbook client (QRZ.com XML or HamQTH), one per Enrich run or panel: keeps the session, signing in once for the lookups
/// running at a time (as the source's first usable account, integrations::usableLabel), and again when that account changes;
/// and a cache of answers. Test mode: answers from <dir>/qrz/<CALL>.xml or <dir>/hamqth/<CALL>.xml.
@interface ADIFCallbookClient : NSObject
/// `agent` is the program's name the callbook is told (QRZ.com XML's agent=, HamQTH's prg=); the User-Agent header is the
/// session's (Foundation/Network.h).
- (instancetype)initWithSource:(ADIFSource)source agent:(NSString *)agent;
/// Looks a call up. Completion on the main queue. `fatal` means stop asking: a missing or refused account, a session that
/// can't be renewed, or an answer that isn't XML; a network error isn't fatal.
- (void)lookup:(NSString *)call completion:(ADIFCallbookDone)done;
/// A message from the service to show the user (QRZ.com's Message, or what its subscription gives), or nil.
@property(nonatomic, readonly) NSString *notice;
@end

/// Current POTA activator spots from https://api.pota.app/spot/activator (a JSON array of objects). Test mode:
/// <dir>/pota/spots.json. Completion on the main queue: the objects (NSDictionary only) or an error.
void ADIFFetchPotaSpots(void (^done)(NSArray<NSDictionary *> *spots, NSString *error));

#pragma mark - Uploads

// Completion on the main queue. The saved credentials below are those of the account the windows and Sync check for: QRZ.com
// Logbook's, the logbook account integrations::logbookLabel chooses; the others', the integration's first usable account
// (integrations::usableLabel). Never an account switched off: with none usable, each fails at once, saying so.

/// QRZ.com Logbook: one INSERT (with `replace`, its REPLACE option), with the API key of the logbook account for the ADI's
/// STATION_CALLSIGN (else Your Station's). `reply` is the body ("RESULT=OK&LOGID=..."). Test mode: noted in uploads.log;
/// <CALL:4>DUPE is a duplicate.
void ADIFQrzLogbookInsert(NSString *adi, BOOL replace, void (^done)(NSString *reply, NSString *error));
/// TQSL's certificate password (the TQSL account's, in Settings → Accounts), or nil (for tqsl -p).
NSString *ADIFTqslPassword(void);
/// A callsign certificate's own passphrase (a station profile's TQSL certificate), kept in the Keychain by callsign, or nil.
/// Upload to LoTW uses it before the one in Settings. Any thread: Settings' status snapshot reads it on its own queue.
NSString *ADIFTqslPassphrase(NSString *call);
/// Saves a certificate's passphrase for `call`, replacing the one kept (a refused write keeps it); NO with `*error` (the
/// Keychain's words) when it couldn't.
BOOL ADIFSaveTqslPassphrase(NSString *call, NSString *passphrase, NSString **error);
/// Forgets the passphrase kept for `call`; YES when it is gone or there was none.
BOOL ADIFForgetTqslPassphrase(NSString *call);

/// Club Log's REST API (adif_services.h): POST /qso/batch with up to 100 QSOs ({"qsos": [...]}, from
/// adif::services::clublogBatchJson), with the saved token. `status` is the HTTP code (0 when nothing came back); `retryAfter`
/// the Retry-After header's seconds, 0 none. Test mode: noted in uploads.log; <CALL:4>DUPE is a duplicate.
void ADIFClubLogBatch(NSString *json, void (^done)(NSInteger status, NSString *body, long long retryAfter, NSString *error));
/// eQSL ImportADIF.cfm: the file, with the saved username and password; `reply` is the returned page (another status than 200
/// is an error). Test mode: noted in uploads.log; <CALL:4>DUPE is a duplicate.
void ADIFEqslUpload(NSString *adiFile, NSString *fileName, void (^done)(NSString *reply, NSString *error));

// World Radio League's ADIF import (adif::WrlImport), in three steps, with the saved API key. Errors in words
// (adif::wrlErrorText). Test mode: answers from <dir>/wrl/start.txt and import.txt when present
// ("HTTP 409\nRetry-After: 30\n\n{json}", the status line and headers optional), else a successful import; each request
// noted in uploads.log.

/// Starts an import: POST /v1/imports, programId "ADIF Lint". The import has its id and its upload address, or `error` says
/// why not.
void ADIFWrlStartImport(void (^done)(const adif::WrlImport &imp, NSString *error));
/// Sends the file to the import's upload address (PUT, without the API key: the address carries its own token), once more
/// after two seconds if the first try fails on the way or with a 5xx; refused unless the address is HTTPS.
void ADIFWrlUploadFile(NSString *url, NSString *adiFile, void (^done)(NSString *error));
/// Asks how an import goes: GET /v1/imports/{id} (`importId` must be a UUID). `retryAfter` is a 429's Retry-After in
/// seconds.
void ADIFWrlImportStatus(NSString *importId, void (^done)(const adif::WrlImport &imp, long long retryAfter, NSString *error));

/// HRDLog.net (adif::hrdlogBody), with the saved callsign and upload code: one QSO inserted, or with `key` (adif::qsoKeyAdi)
/// updated. Test mode: noted in uploads.log; <CALL:4>DUPE is a duplicate.
void ADIFHrdlogSend(NSString *adi, NSString *key, void (^done)(const adif::HrdlogReply &reply, NSString *error));
/// HamQTH API v2 (adif::hamqthQsoJson): one QSO, POST or with `replace` PUT, signed in with the saved HamQTH account (the token
/// kept for its hour, and signed in again once if it has run out). `status` is the HTTP status and `detail` the problem's
/// detail. Test mode: noted in uploads.log; a POST of CALL DUPE is 409.
void ADIFHamqthSendQso(NSString *json, BOOL replace, void (^done)(NSInteger status, NSString *detail, NSString *error));

#pragma mark - Spots and the QSO you log, to other catalog services

// The catalog services without an ADIFSource, and HRDLog.net On Air. Completion on the main queue. adif_services.h and
// adif_upload.h say what each documents. `message` is why it failed (nil on success).

/// HRDLog.net On Air (adif::hrdlogOnAirBody): your frequency (Hz), mode and rig, with the first usable account's callsign and
/// upload code; `station` when the log's station callsign isn't the account's. Test mode: noted in uploads.log, without the code.
void ADIFHrdlogOnAir(long long hz, NSString *mode, NSString *radio, NSString *station, void (^done)(BOOL ok, NSString *message));
/// ClubsOTA: a spot (adif::services::clubsotaSpotJson, POST /spots) with the saved token. Test mode: noted in uploads.log.
void ADIFClubsotaSpot(NSString *json, void (^done)(BOOL ok, NSString *message));
/// OpenHamClock: one QSO (adif::services::openHamClockQsoJson) to the QSO layer of the server the account names, with its
/// write key when it has one. Test mode: noted in uploads.log.
void ADIFOpenHamClockQso(NSString *json, void (^done)(BOOL ok, NSString *message));

#pragma mark - Uploads to other catalog services

// Completion on the main queue. Each signs in with the integration's first usable account (integrations::usableLabel).

/// eQSL.info: an ADIF file to POST /adif/import?mode=skip (duplicates skipped), with the saved key. `reply` is the JSON
/// answer (adif::services::parseEqslInfoReply). Test mode: noted in uploads.log; a QSO with CALL DUPE is a duplicate.
void ADIFEqslInfoImport(NSString *adif, void (^done)(NSInteger status, NSString *reply, NSString *error));
/// ClubsOTA: one activation log (adif::services::clubsotaLogJson) to POST /logs, with the saved token. Test mode: noted in
/// uploads.log.
void ADIFClubsotaLog(NSString *json, void (^done)(NSInteger status, NSString *reply, NSString *error));
/// Wavelog: the station locations of the saved server and key (GET /index.php/api/station_info/{key}), each a dictionary with
/// station_id, station_profile_name, station_callsign, station_active... Test mode: <dir>/wavelog/station_info.json.
void ADIFWavelogStations(void (^done)(NSArray<NSDictionary *> *stations, NSString *error));
/// Wavelog: one QSO (an ADIF record) to a station location (POST /index.php/api/qso). `reply` is the JSON answer
/// (adif::services::parseWavelogReply). Test mode: noted in uploads.log, without the key; CALL DUPE is a duplicate.
void ADIFWavelogQso(NSString *stationId, NSString *adifRecord, void (^done)(NSInteger status, NSString *reply, NSString *error));
/// DxQSO: an ADIF file (at most adif::services::kDxqsoBatch QSOs) to POST /upload as text/plain, with the vendor and station
/// tokens. `reply` is the JSON answer (adif::services::parseDxqsoReply). Test mode: noted in uploads.log; a result for each
/// QSO, CALL DUPE "updated".
void ADIFDxqsoUpload(NSString *adif, void (^done)(NSInteger status, NSString *reply, NSString *error));
/// QRZCQ's log upload (alpha; adif::services::qrzcqLogUploadJson): an ADIF file, with the saved callsign and logbook key.
/// `reply` is the JSON answer (adif::services::parseQrzcqReply). Test mode: noted in uploads.log, without the key.
void ADIFQrzcqLogUpload(NSString *adif, void (^done)(NSInteger status, NSString *reply, NSString *error));

#pragma mark - Awards and spots read from the services

// Completion on the main queue. `body` is the reply as it came.

/// ClubsOTA: GET https://clubsota.app/api/v1<path> ("/awards/definitions", "/me/awards", "/spots/board"); `signedIn` sends the
/// saved token (and fails at once when there is none). Test mode: <dir>/clubsota/<path with - for />.json, else 404.
void ADIFClubsotaGet(NSString *path, BOOL signedIn, void (^done)(NSInteger status, NSString *body, NSString *error));
/// eQSL.info: GET https://www.eqsl.info/api/v1<path> ("/awards", "/awards/progress", "/certificates") with the saved key.
/// Test mode: <dir>/eqslinfo/<path with - for />.json, else 403.
void ADIFEqslInfoGet(NSString *path, void (^done)(NSInteger status, NSString *body, NSString *error));
/// POTA: a callsign's public profile, GET https://api.pota.app/profile/<call> (no sign-in; adif_services.h). Only the callsign
/// is sent. Test mode: <dir>/pota/profile.json, else 404.
void ADIFPotaProfileGet(NSString *call, void (^done)(NSInteger status, NSString *body, NSString *error));
/// LoTW: the DXCC credits on your DXCC record, GET https://lotw.arrl.org/lotwuser/logbook/qslcards.php with the LoTW account of
/// Your Station's log (its documented form: login and password as query parameters, over HTTPS). `body` is the reply as it
/// came (ADIF, or LoTW's HTML page explaining a failure). Test mode: <dir>/lotw/qslcards.adi.
void ADIFLotwDxccCredits(void (^done)(NSInteger status, NSString *body, NSString *error));

#pragma mark - Imports, spots and data downloads

// Completion on the main queue.

/// Your QSOs from a site, as one ADIF text, for QSO dates `from` to `to` (YYYYMMDD; empty for all): LoTW (uploaded QSOs,
/// confirmed or not), QRZ.com Logbook (every record), the eQSL InBox (eQSLs others sent you), eQSL.info (GET /adif/export:
/// your QSOs) or DxQSO (GET /logbook/download, every page: it has no QSO-date filter, so the caller keeps the dates it wants).
/// Test mode: <dir>/lotw/lotwreport.adi, qrzlog/fetch.txt, eqsl/inbox.adi, eqslinfo/export.adi, dxqso/download-1.adi (-2...).
void ADIFDownloadSiteQsos(adif::ImportSite site, NSString *from, NSString *to, void (^done)(NSString *adif, NSString *error));
/// WWFF spots from https://spots.wwff.co/static/spots.json (WWFF asks for no more than one fetch every 30 seconds). Test
/// mode: <dir>/wwff/spots.json.
void ADIFFetchWwffSpots(void (^done)(NSArray<NSDictionary *> *spots, NSString *error));

// Spothole (spothole.app, API v3): spots from many programs at once. Its conditions of use
// (spothole.app/help/usage/clients#terms, read 2026-10-10): identify the software, poll at a sensible rate (it reads POTA every
// 2 minutes, so no faster than that), expect downtime, check for API changes now and then. No QRZ.com or HamQTH login is ever
// sent to it.

/// Spothole: the programs it knows (GET /api/v3/options, "activities"). Test mode: <dir>/spothole/options.json.
void ADIFFetchSpotholePrograms(void (^done)(NSArray<NSDictionary *> *programs, NSString *error));
/// Spothole: spots of these programs (comma-separated names), not QRT, from the last hour (GET /api/v3/spots). Test mode:
/// <dir>/spothole/spots.json.
void ADIFFetchSpotholeSpots(NSString *programs, void (^done)(NSArray<NSDictionary *> *spots, NSString *error));
/// Spothole: the Map's spots, these programs' (NO_ACTIVITY for plain DX spots from clusters and the RBN), not QRT, at most
/// 1000, received after `receivedSince` (Spothole's received_time, for the next poll) or, when it is 0, in the last `maxAge`
/// seconds, 60 at least (spothole.app/static/apidocs/openapi.yml, read 2026-10-19). Test mode: <dir>/spothole/map-spots.json,
/// the query noted in uploads.log.
void ADIFFetchSpotholeMapSpots(NSString *programs, long long receivedSince, long long maxAge,
                               void (^done)(NSArray<NSDictionary *> *spots, NSString *error));
/// PSKReporter's reception reports for a query (adif::pskQueryUrl), as text. PSKReporter asks for no more than one query every
/// five minutes (pskreporter.info/pskdev.html, read 2026-10-19): the caller keeps to that. Test mode:
/// <dir>/pskreporter/query.xml, the query noted in uploads.log.
void ADIFFetchPskReports(NSString *url, void (^done)(NSData *xml, NSString *error));
/// ARRL's LoTW user activity list, https://lotw.arrl.org/lotw-user-activity.csv (about 6 MB). Test mode:
/// <dir>/lotw/lotw-user-activity.csv.
void ADIFDownloadLotwUsers(void (^done)(NSData *body, NSString *error));
/// IOTA's island groups, https://www.iota-world.org/islands-on-the-air/downloads/download-file.html?path=groups.json (about
/// 290 KB), only when the user asks (Settings). Test mode: <dir>/iota/groups.json.
void ADIFDownloadIotaGroups(void (^done)(NSData *body, NSString *error));
/// POTA's park list, https://pota.app/all_parks_ext.csv (about 9.5 MB: every park's name and place), only when the user asks
/// (Settings). Test mode: <dir>/pota/all_parks_ext.csv.
void ADIFDownloadPotaParks(void (^done)(NSData *body, NSString *error));
/// The newest Big CTY cty.csv from www.country-files.com: the release list's first bigcty-*.zip, unzipped. `release` is its
/// name ("bigcty-20260915"). Test mode: <dir>/cty/cty.csv.
void ADIFDownloadCountryData(void (^done)(NSString *ctyCsv, NSString *release, NSString *error));
