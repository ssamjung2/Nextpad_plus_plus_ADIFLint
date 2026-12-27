// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The network layer: the sessions every HTTP request goes through, the User-Agent they send, the downloads' requests, and the two
// switches over them: Offline Mode, which stops every network request ADIF Lint makes, and Slow Network Connection, which leaves
// out the heavy ones.
//
// Settings:  offline, slowNetwork (stored keys: never renamed).
// Network:   every request's User-Agent, "ADIFLint/<version> (+<ADIFProjectURL>)".
// Threading: called on the main thread (both switches are settings). Each request's completion handler runs on its session's own
//            queue, makes only the answer's status and problem there, and hands them to `done` on the main queue.
// Tests:     ADIFLINT_FAKE_LOOKUP_DIR (answered from the fixtures), ADIFLINT_TEST_URL_LOG (pages opened or refused), and
//            +[ADIFNetwork getForTests:session:done:], by the runtime (no header names it).
#pragma once

#import <Cocoa/Cocoa.h>

/// Whether Offline Mode (Settings → General) is on: no network request at all (callbook lookups, spots, uploads, imports from the
/// online services, downloads, TQSL, and web pages opened in the browser), for off-grid operating or to be sure nothing is sent.
/// Sync Activity's listening for the programs on this Mac goes on: it only receives.
BOOL ADIFOffline(void);
/// Turns Offline Mode on or off, saved (off is kept as no value); a change posts ADIFSettingChangedNotification (offline).
void ADIFSetOffline(BOOL on);

/// Why a request was refused in Offline Mode, for a status line, in the user's language.
NSString *ADIFOfflineReason(void);

/// Whether Slow Network Connection (Settings → General) is on, for a slow or metered link (a phone's hotspot, a satellite link).
/// ADIF Lint then keeps to the small requests operating needs (callbook lookups, uploads and Sync, imports you ask for, the spot
/// list from Spothole and ClubsOTA every five minutes) and leaves out the heavy ones: DX cluster connections and PSKReporter's
/// reports, Map Detail and park-outline downloads, and space weather.
BOOL ADIFSlowNetwork(void);
/// Turns Slow Network Connection on or off, saved (off is kept as no value); a change posts ADIFSettingChangedNotification
/// (slowNetwork).
void ADIFSetSlowNetwork(BOOL on);
/// Why a heavy request waits while Slow Network Connection is on, for a status line, in the user's language.
NSString *ADIFSlowNetworkReason(void);

/// Opens an http or https page in the browser; other URLs (files) open as usual. In Offline Mode a web page isn't opened: NO is
/// returned and `refused` is given why, for its caller to say in its own window (its status line, or a sheet on it:
/// ui::tellNotOpened). Nothing is shown here (HIG Alerts: "Avoid using an alert merely to provide information").
BOOL ADIFOpenURL(NSString *url, void (^refused)(NSString *why));

/// A Map Detail file whole (Settings → Reference Data), from the downloads' session. `done` on the main queue with the body, or
/// nil and why (any status but 200 is a failure); the task can be cancelled. Refused (no task, `done` told why) in Offline Mode
/// and while Slow Network Connection is on. In the tests (ADIFLINT_FAKE_LOOKUP_DIR), answered from the fixtures' mapdetail folder
/// by file name.
NSURLSessionTask *ADIFFetchFile(NSURL *url, void (^done)(NSData *body, NSString *error));
/// As ADIFFetchFile, for other data files (space weather), answered in the tests from the fixtures' folder `fixtures`.
NSURLSessionTask *ADIFFetchData(NSURL *url, NSString *fixtures, void (^done)(NSData *body, NSString *error));
/// As ADIFFetchData, `done` told the HTTP status too (0 when no answer came), so a server that refuses can be left alone longer than
/// one that couldn't be reached.
NSURLSessionTask *ADIFFetchDataStatus(NSURL *url, NSString *fixtures, void (^done)(NSData *body, NSInteger status, NSString *error));

/// A park outlines' request (Overpass and PAD-US: a form POST; pota-map.info: GET when `form` is nil), from its own session, with
/// the HTTP status whatever it is, so a busy server (429, 502, 503, 504) can be told from a missing file (404). `done` on the main
/// queue; the body only with a 200. Refused in Offline Mode and while Slow Network Connection is on. In the tests, answered from
/// the fixtures' outlines folder by the address's last part ("interpreter", "query", "US-IL.geojson"), each request logged in
/// uploads.log as "OUTLINES GET|POST <address> <form>".
NSURLSessionTask *ADIFOutlineRequest(NSURL *url, NSString *form, void (^done)(NSData *body, NSInteger status, NSString *error));
/// `length` bytes of a big Map Detail file from `offset` (HTTP Range, where only a 206 answer counts; a range past the file's end
/// may come back short, as far as the end). With an ETag given, If-Match keeps every range from the same version of the file
/// (412: it changed since). `done` on the main queue with the bytes and the file's ETag, or nil and why; the task can be
/// cancelled ("Stopped."). Refused in Offline Mode and while Slow Network Connection is on; no request for a length of 0.
NSURLSessionTask *ADIFFetchRange(NSURL *url, uint64_t offset, uint64_t length, NSString *etag,
                                 void (^done)(NSData *bytes, NSString *etag, NSString *error));

#pragma mark - Who is asking

/// The project's home page: About's link, the pages of its docs (ADIFProjectPage) and every request's User-Agent.
extern NSString *const ADIFProjectURL;
/// A file of the project as its main branch has it, on the home page: ADIFProjectPage(@"docs/RULES.md").
NSString *ADIFProjectPage(NSString *path);
/// What ADIF Lint tells every server it asks (the User-Agent header): "ADIFLint/<version> (+<ADIFProjectURL>)". Its name and
/// version come first, as QRZ.com's Logbook API asks ("ApplicationName/version"), then where to find out about it.
NSString *ADIFUserAgent(void);

/// The kinds of session every HTTP request goes through. Each sends ADIFUserAgent with every request, from its configuration's
/// HTTPAdditionalHeaders; a request's own User-Agent would take its place (Apple's NSURLSessionConfiguration
/// HTTPAdditionalHeaders), so none sets one. Ephemeral: nothing is kept on disk.
typedef NS_ENUM(NSInteger, ADIFSessionKind) {
    ADIFSessionServices,   ///< the services' requests (Lookup.h): 20 s for an answer, 120 s in all; nothing cached
    ADIFSessionDownloads,  ///< Map Detail's files and other data files: 60 s, 900 s in all; nothing cached; 4 at once to a server
    ADIFSessionOutlines,   ///< park outlines: 240 s (Overpass may say nothing for minutes while busy), 900 s in all; one at a time
};
/// The session of that kind, made once and shared; nil for a kind there isn't.
NSURLSession *ADIFSession(ADIFSessionKind kind);
