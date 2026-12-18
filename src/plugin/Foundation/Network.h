// Offline mode: one switch that stops every network request ADIF Lint makes (callbook lookups,
// spots, uploads, imports from the online services, downloads, TQSL, and web pages opened in the
// browser), for off-grid operating or to be sure nothing is sent. Sync Activity's listening for the
// programs on this Mac goes on: it only receives. Kept in the settings as "offline".
// AppKit and Foundation only.
//
// Threading: called on the main thread (Offline Mode is a setting). Each request's completion handler runs on its session's own
//            queue, makes only the answer's status and problem there, and hands them to `done` on the main queue.
#pragma once

#import <Cocoa/Cocoa.h>

BOOL ADIFOffline(void);
void ADIFSetOffline(BOOL on);  // saved; a change posts ADIFSettingChangedNotification (offline)

// Why a request was refused, for a status line.
NSString *ADIFOfflineReason(void);

// Slow Network Connection (Settings → General): for a slow or metered link (a phone's hotspot, a satellite link).
// ADIF Lint keeps to the small requests operating needs (callbook lookups, uploads and Sync, imports you ask for, the
// spot list from Spothole and ClubsOTA every five minutes) and leaves out the heavy ones: DX cluster connections and
// PSKReporter's reports, Map Detail and park-outline downloads, and space weather. Kept in the settings as
// "slowNetwork".
BOOL ADIFSlowNetwork(void);
void ADIFSetSlowNetwork(BOOL on);  // saved; a change posts ADIFSettingChangedNotification (slowNetwork)
NSString *ADIFSlowNetworkReason(void);  // why a heavy request waits, for a status line

/// Opens an http or https page in the browser; other URLs (files) open as usual. In Offline Mode a web page isn't opened: NO is
/// returned and `refused` is given why, for its caller to say in its own window (its status line, or a sheet on it:
/// ui::tellNotOpened). Nothing is shown here (HIG Alerts: "Avoid using an alert merely to provide information").
BOOL ADIFOpenURL(NSString *url, void (^refused)(NSString *why));

// Map Detail's downloads (Settings → Map Detail). A small file whole, or a byte range of a big
// one: HTTP Range, where only a 206 answer counts; with an ETag given, If-Match keeps every
// range from the same version of the file (412: it changed since). Completion on the main
// queue; the task can be cancelled. Refused in offline mode. In the tests
// (ADIFLINT_FAKE_LOOKUP_DIR), answered from the fixtures' mapdetail folder by file name.
NSURLSessionTask *ADIFFetchFile(NSURL *url, void (^done)(NSData *body, NSString *error));
// The same for other data files (space weather), answered in the tests from the fixtures' folder
// `fixtures`.
NSURLSessionTask *ADIFFetchData(NSURL *url, NSString *fixtures, void (^done)(NSData *body, NSString *error));

// Park outlines' requests (Overpass and PAD-US: a form POST; pota-map.info: GET when `form` is
// nil), with the HTTP status whatever it is, so a busy server (429, 502, 503, 504) can be told
// from a missing file (404). Refused in offline mode. In the tests, answered from the fixtures'
// outlines folder by the address's last part ("interpreter", "query", "US-IL.geojson"), each
// request logged in uploads.log as "OUTLINES GET|POST <address> <form>".
NSURLSessionTask *ADIFOutlineRequest(NSURL *url, NSString *form, void (^done)(NSData *body, NSInteger status, NSString *error));
NSURLSessionTask *ADIFFetchRange(NSURL *url, uint64_t offset, uint64_t length, NSString *etag,
                                 void (^done)(NSData *bytes, NSString *etag, NSString *error));

// ── Who is asking ──

// The project's home page: About's link, the pages of its docs (ADIFProjectPage) and every request's User-Agent.
extern NSString *const ADIFProjectURL;
// A file of the project as its main branch has it, on the home page: ADIFProjectPage(@"docs/RULES.md").
NSString *ADIFProjectPage(NSString *path);
// What ADIF Lint tells every server it asks (the User-Agent header): "ADIFLint/<version> (+<ADIFProjectURL>)". Its name and
// version come first, as QRZ.com's Logbook API asks ("ApplicationName/version"), then where to find out about it.
NSString *ADIFUserAgent(void);

// The sessions every HTTP request goes through. Each sends ADIFUserAgent with every request, from its configuration's
// HTTPAdditionalHeaders; a request's own User-Agent would take its place (Apple's NSURLSessionConfiguration
// HTTPAdditionalHeaders), so none sets one. Ephemeral: nothing is kept on disk.
typedef NS_ENUM(NSInteger, ADIFSessionKind) {
    ADIFSessionServices,   // the services' requests (Lookup.h): 20 s for an answer, 120 s in all; nothing cached
    ADIFSessionDownloads,  // Map Detail's files and other data files: 60 s, 900 s in all; nothing cached; 4 at once to a server
    ADIFSessionOutlines,   // park outlines: 240 s (Overpass may say nothing for minutes while busy), 900 s in all; one at a time
};
NSURLSession *ADIFSession(ADIFSessionKind kind);
