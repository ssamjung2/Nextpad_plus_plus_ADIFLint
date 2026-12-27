// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The network layer: see Network.h. Its parts: the two switches, opening a web page, who is asking (the sessions), the downloads' requests,
// and the tests' entry.
#import "Foundation/Network.h"
#import "Foundation/L10n.h"

#include "Foundation/PluginHost.h"

#include <algorithm>

BOOL ADIFOffline(void) { return settings::offline.get(); }

void ADIFSetOffline(BOOL on) {
    if (ADIFOffline() == on) return;
    on ? settings::offline.set(true) : settings::offline.clear();  // off is kept empty
}

NSString *ADIFOfflineReason(void) {
    return T(@"Offline mode is on, so ADIF Lint makes no network requests (Settings, General: Offline Mode).");
}

BOOL ADIFSlowNetwork(void) { return settings::slowNetwork.get(); }

void ADIFSetSlowNetwork(BOOL on) {
    if (ADIFSlowNetwork() == on) return;
    on ? settings::slowNetwork.set(true) : settings::slowNetwork.clear();
}

NSString *ADIFSlowNetworkReason(void) {
    return T(@"Slow Network Connection is on, so this waits for a faster connection (Settings, General).");
}

BOOL ADIFOpenURL(NSString *url, void (^refused)(NSString *why)) {
    NSURL *u = [NSURL URLWithString:url ?: @""];
    if (!u) return NO;
    bool web = [u.scheme caseInsensitiveCompare:@"http"] == NSOrderedSame || [u.scheme caseInsensitiveCompare:@"https"] == NSOrderedSame;
    if (web && ADIFOffline()) {
        // Offline Mode's switch is in Settings, General (its command has no place in the menu).
        NSString *why = [NSString stringWithFormat:T(@"ADIF Lint didn't open %@. Turn Offline Mode off in Settings, General, to open web "
                                                   @"pages again."),
                                                   u.host ?: url];
        if (const char *log = getenv("ADIFLINT_TEST_URL_LOG"))
            [[NSString stringWithFormat:@"refused %@\n", url] writeToFile:@(log) atomically:YES encoding:NSUTF8StringEncoding error:nil];
        if (refused) refused(why);  // said in the caller's window
        return NO;
    }
    if (const char *log = getenv("ADIFLINT_TEST_URL_LOG")) {
        [[NSString stringWithFormat:@"opened %@\n", url] writeToFile:@(log) atomically:YES encoding:NSUTF8StringEncoding error:nil];
        return YES;
    }
    return [[NSWorkspace sharedWorkspace] openURL:u];
}

#pragma mark - Who is asking

NSString *const ADIFProjectURL = @"https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint";

NSString *ADIFProjectPage(NSString *path) { return [NSString stringWithFormat:@"%@/blob/main/%@", ADIFProjectURL, path]; }

NSString *ADIFUserAgent(void) { return [NSString stringWithFormat:@"ADIFLint/%s (+%@)", ADIFLINT_VERSION, ADIFProjectURL]; }

NSURLSession *ADIFSession(ADIFSessionKind kind) {
    static NSURLSession *sessions[3];
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        for (ADIFSessionKind k : {ADIFSessionServices, ADIFSessionDownloads, ADIFSessionOutlines}) {
            NSURLSessionConfiguration *c = [NSURLSessionConfiguration ephemeralSessionConfiguration];
            c.HTTPAdditionalHeaders = @{@"User-Agent" : ADIFUserAgent()};
            if (k == ADIFSessionServices) {
                c.timeoutIntervalForRequest = 20;
                c.timeoutIntervalForResource = 120;
                c.URLCache = nil;
            } else if (k == ADIFSessionDownloads) {
                c.timeoutIntervalForRequest = 60;
                c.timeoutIntervalForResource = 900;
                c.URLCache = nil;
                c.HTTPMaximumConnectionsPerHost = 4;
            } else {
                c.timeoutIntervalForRequest = 240;
                c.timeoutIntervalForResource = 900;
                c.HTTPMaximumConnectionsPerHost = 1;  // one request at a time to each server
            }
            sessions[k] = [NSURLSession sessionWithConfiguration:c];
        }
    });
    return kind >= ADIFSessionServices && kind <= ADIFSessionOutlines ? sessions[kind] : nil;
}

#pragma mark - Requests for downloads

namespace {

NSString *fixture(NSURL *url, NSString *folder = @"mapdetail") {
    const char *dir = getenv("ADIFLINT_FAKE_LOOKUP_DIR");
    if (!dir || !*dir || !url.lastPathComponent.length) return nil;
    return [[@(dir) stringByAppendingPathComponent:folder] stringByAppendingPathComponent:url.lastPathComponent];
}

void later(void (^block)(void)) { dispatch_async(dispatch_get_main_queue(), block); }

}  // namespace

NSURLSessionTask *ADIFOutlineRequest(NSURL *url, NSString *form, void (^done)(NSData *body, NSInteger status, NSString *error)) {
    if (ADIFOffline() || ADIFSlowNetwork()) {  // park outlines are big: not on a slow connection
        NSString *why = ADIFOffline() ? ADIFOfflineReason() : ADIFSlowNetworkReason();
        later(^{ done(nil, 0, why); });
        return nil;
    }
    if (const char *dir = getenv("ADIFLINT_FAKE_LOOKUP_DIR"); dir && *dir) {
        NSString *base = @(dir);
        NSString *log = [base stringByAppendingPathComponent:@"uploads.log"];
        if (![[NSFileManager defaultManager] fileExistsAtPath:log]) [[NSFileManager defaultManager] createFileAtPath:log contents:nil attributes:nil];
        NSFileHandle *h = [NSFileHandle fileHandleForWritingAtPath:log];
        [h seekToEndOfFile];
        NSString *line = [NSString stringWithFormat:@"OUTLINES %@ %@ %@\n", form ? @"POST" : @"GET", url.absoluteString, form ?: @""];
        [h writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
        [h closeFile];
        NSString *path = [[base stringByAppendingPathComponent:@"outlines"] stringByAppendingPathComponent:url.lastPathComponent];
        NSData *d = [NSData dataWithContentsOfFile:path];
        later(^{ done(d, d ? 200 : 404, d ? nil : @"HTTP 404 (fixture)"); });
        return nil;
    }
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:url];
    if (form) {
        r.HTTPMethod = @"POST";
        [r setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];
        r.HTTPBody = [form dataUsingEncoding:NSUTF8StringEncoding];
    }
    // Their own session: Overpass may say nothing for minutes while it is busy.
    NSURLSessionDataTask *task = [ADIFSession(ADIFSessionOutlines)
        dataTaskWithRequest:r
          completionHandler:^(NSData *data, NSURLResponse *response, NSError *err) {
              NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
              NSString *problem = err ? err.localizedDescription
                                  : status != 200 ? [NSString stringWithFormat:T(@"HTTP %ld from %@"), (long)status, url.host]
                                                  : nil;
              later(^{ done(problem ? nil : data, status, problem); });
          }];
    [task resume];
    return task;
}

NSURLSessionTask *ADIFFetchFile(NSURL *url, void (^done)(NSData *body, NSString *error)) { return ADIFFetchData(url, @"mapdetail", done); }

NSURLSessionTask *ADIFFetchData(NSURL *url, NSString *fixtures, void (^done)(NSData *body, NSString *error)) {
    return ADIFFetchDataStatus(url, fixtures, ^(NSData *body, NSInteger, NSString *error) { done(body, error); });
}

NSURLSessionTask *ADIFFetchDataStatus(NSURL *url, NSString *fixtures, void (^done)(NSData *body, NSInteger status, NSString *error)) {
    if (ADIFOffline() || ADIFSlowNetwork()) {  // Map Detail's files and space weather: not on a slow connection
        NSString *why = ADIFOffline() ? ADIFOfflineReason() : ADIFSlowNetworkReason();
        later(^{ done(nil, 0, why); });
        return nil;
    }
    if (NSString *path = fixture(url, fixtures)) {
        NSData *d = [NSData dataWithContentsOfFile:path];
        later(^{ done(d, d ? 200 : 404, d ? nil : @"HTTP 404 (fixture)"); });
        return nil;
    }
    NSURLSessionDataTask *task = [ADIFSession(ADIFSessionDownloads)
        dataTaskWithRequest:[NSURLRequest requestWithURL:url]
          completionHandler:^(NSData *data, NSURLResponse *response, NSError *err) {
              NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
              NSString *problem = err ? err.localizedDescription
                                  : status != 200 ? [NSString stringWithFormat:T(@"HTTP %ld from %@"), (long)status, url.host]
                                                  : nil;
              later(^{ done(problem ? nil : data, status, problem); });
          }];
    [task resume];
    return task;
}

NSURLSessionTask *ADIFFetchRange(NSURL *url, uint64_t offset, uint64_t length, NSString *etag,
                                 void (^done)(NSData *bytes, NSString *etag, NSString *error)) {
    if (ADIFOffline() || ADIFSlowNetwork()) {
        NSString *why = ADIFOffline() ? ADIFOfflineReason() : ADIFSlowNetworkReason();
        later(^{ done(nil, nil, why); });
        return nil;
    }
    if (length == 0) {
        later(^{ done([NSData data], etag, nil); });
        return nil;
    }
    if (NSString *path = fixture(url)) {
        NSFileHandle *h = [NSFileHandle fileHandleForReadingAtPath:path];
        unsigned long long size = [[[NSFileManager defaultManager] attributesOfItemAtPath:path error:nil] fileSize];
        NSString *tag = [NSString stringWithFormat:@"\"fixture-%llu\"", size];
        NSData *d = nil;
        if (h && offset < size && (!etag.length || [etag isEqualToString:tag])) {  // past the end: what there is, as servers do
            [h seekToFileOffset:offset];
            d = [h readDataOfLength:(NSUInteger)std::min<unsigned long long>(length, size - offset)];
        }
        [h closeFile];
        NSString *why = d ? nil
                        : etag.length && ![etag isEqualToString:tag] ? T(@"The file changed on the server (HTTP 412).")
                                                                    : @"HTTP 416 (fixture)";
        later(^{ done(d, d ? tag : nil, why); });
        return nil;
    }
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:url];
    [r setValue:[NSString stringWithFormat:@"bytes=%llu-%llu", (unsigned long long)offset, (unsigned long long)(offset + length - 1)]
        forHTTPHeaderField:@"Range"];
    if (etag.length) [r setValue:etag forHTTPHeaderField:@"If-Match"];
    NSURLSessionDataTask *task = [ADIFSession(ADIFSessionDownloads)
        dataTaskWithRequest:r
          completionHandler:^(NSData *data, NSURLResponse *response, NSError *err) {
              NSHTTPURLResponse *http = [response isKindOfClass:NSHTTPURLResponse.class] ? (NSHTTPURLResponse *)response : nil;
              NSString *tag = [http valueForHTTPHeaderField:@"ETag"];
              NSString *problem = nil;
              if (err) problem = err.code == NSURLErrorCancelled ? T(@"Stopped.") : err.localizedDescription;
              else if (http.statusCode == 412) problem = T(@"The file changed on the server while it was being read (HTTP 412).");
              else if (http.statusCode != 206)
                  problem = [NSString stringWithFormat:T(@"HTTP %ld from %@ (expected 206 for a range)"), (long)http.statusCode, url.host];
              else if (data.length != length) {
                  // A range past the end of the file comes back short: fine when it reaches the end
                  // (Content-Range: bytes first-last/total).
                  NSString *range = [http valueForHTTPHeaderField:@"Content-Range"];
                  NSRange slash = [range rangeOfString:@"/" options:NSBackwardsSearch];
                  unsigned long long total =
                      slash.location != NSNotFound ? strtoull([range substringFromIndex:slash.location + 1].UTF8String, nullptr, 10) : 0;
                  if (data.length > length || offset + data.length != total) problem = T(@"The server sent a different length than asked for.");
              }
              else if (etag.length && tag.length && ![tag isEqualToString:etag])
                  problem = T(@"The file changed on the server while it was being read (HTTP 412).");
              later(^{ done(problem ? nil : data, problem ? nil : (tag ?: etag), problem); });
          }];
    [task resume];
    return task;
}

#pragma mark - The entry for the tests

// Reached through the runtime: no header names it. One GET through a session to the harness's own server on this Mac
// (http://127.0.0.1), and to nowhere else: what the server was sent is the harness's to check. `done` on the main queue with the
// HTTP status (0 when none came, `error` saying why), or -1 when the address isn't the harness's.
@interface ADIFNetwork : NSObject
@end

@implementation ADIFNetwork
+ (void)getForTests:(NSString *)url session:(NSInteger)kind done:(void (^)(NSInteger status, NSString *error))done {
    NSURL *u = [NSURL URLWithString:url ?: @""];
    NSURLSession *session = ADIFSession((ADIFSessionKind)kind);
    if (![u.scheme isEqualToString:@"http"] || ![u.host isEqualToString:@"127.0.0.1"] || !session) {
        later(^{ done(-1, nil); });
        return;
    }
    [[session dataTaskWithRequest:[NSURLRequest requestWithURL:u]
                completionHandler:^(NSData *, NSURLResponse *response, NSError *err) {
                    NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
                    NSString *why = err.localizedDescription;
                    later(^{ done(status, why); });
                }] resume];
}
@end
