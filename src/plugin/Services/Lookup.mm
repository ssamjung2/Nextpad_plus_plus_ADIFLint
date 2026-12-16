#import "Services/Lookup.h"
#import "Services/Integrations.h"
#import "Foundation/L10n.h"
#import "Foundation/Strings.h"
#import "Foundation/Network.h"
#import "Foundation/Signposts.h"
#include "Foundation/PluginHost.h"

#import <Security/Security.h>

#import "Services/Tqsl.h"
#include "adif_services.h"
#include "adif_tools.h"
#include "adif_upload.h"

#include <algorithm>
#include <memory>
#include <set>
#include <cstdlib>

using integrations::Scope;

// Endpoints (checked 2026-10-07):
//   QRZ.com XML 1.34: https://xmldata.qrz.com/xml/current/  login with username, password, agent
//     (GET or POST; this client POSTs so the password is not in a URL), then ?s=KEY;callsign=
//     The spec: "requires ... a valid QRZ.COM username and password"; there is no API-key login.
//   HamQTH 2.8:       https://www.hamqth.com/xml.php?u=&p=  then ?id=SESSION&callsign=&prg=
//   LoTW:             https://lotw.arrl.org/lotwuser/lotwreport.adi?login=&password=&qso_query=1&...
static NSString *const kQrzBase = @"https://xmldata.qrz.com/xml/current/";
static NSString *const kHamQthBase = @"https://www.hamqth.com/xml.php";
static NSString *const kLotwBase = @"https://lotw.arrl.org/lotwuser/lotwreport.adi";
// Uploads (see src/core/adif_upload.h for the documents these follow):
static NSString *const kQrzLogbookApi = @"https://logbook.qrz.com/api";
static NSString *const kClubLogApi = @"https://clublog.org/api/v1";  // REST API v1 (adif_services.h)
static NSString *const kEqslImport = @"https://www.eQSL.cc/qslcard/ImportADIF.cfm";
static NSString *const kWrlApi = @"https://api.worldradioleague.com";

// ── What each source is: the integration catalog (data/integrations/catalog.json) ──

// The catalog entry an ADIFSource stands for (its legacySource); nullptr for Country Data, which is no account.
static const integrations::Integration *entry(ADIFSource source) { return integrations::forLegacySource((int)source); }

NSString *ADIFSourceName(ADIFSource source) {
    if (source == ADIFSourceCountryData) return N(@"Country Data");
    const integrations::Integration *in = entry(source);
    return in ? ADIFString(in->name) : @"";
}

ADIFCredentialKind ADIFSourceCredentialKind(ADIFSource source) {
    const integrations::Integration *in = entry(source);
    return in && in->credential == adif::integrations::CredentialKind::ApiKey ? ADIFCredentialAPIKey : ADIFCredentialAccount;
}

NSString *ADIFSourceUserLabel(ADIFSource source) {
    const integrations::Integration *in = entry(source);
    return in && !in->userLabel.empty() ? T(ADIFString(in->userLabel)) : T(@"Username");
}
NSString *ADIFSourceSecretLabel(ADIFSource source) {
    const integrations::Integration *in = entry(source);
    return in ? T(ADIFString(in->secretLabel)) : T(@"Password");
}

BOOL ADIFSourceCanTest(ADIFSource source) {
    const integrations::Integration *in = entry(source);
    return in && in->canTest;
}

NSString *ADIFSourceCredentialHelp(ADIFSource source) {
    const integrations::Integration *in = entry(source);
    return in ? T(ADIFString(in->help)) : @"";
}

static NSString *fakeDir() {
    const char *d = getenv("ADIFLINT_FAKE_LOOKUP_DIR");
    return d && *d ? @(d) : nil;
}

BOOL ADIFLookupFakeMode(void) { return fakeDir() != nil; }
// Test mode answers requests from the fixtures, except in offline mode: then they go the real
// way, to be refused there (httpSend, httpExchange) as they would be outside the tests.
static NSString *fakeNet() { return ADIFOffline() ? nil : fakeDir(); }

// ── Credentials and accounts: Integrations.h keeps them; these are the services' own names for them ──

NSString *ADIFSavedAccount(ADIFSource source, NSString *label) {
    const integrations::Integration *in = entry(source);
    return in ? integrations::savedUser(*in, label) : nil;
}

static NSString *savedSecret(ADIFSource source, NSString *label = nil) {
    const integrations::Integration *in = entry(source);
    return in ? integrations::savedSecret(*in, label) : nil;
}

NSString *ADIFSavedSecret(ADIFSource source, NSString *label) { return savedSecret(source, label); }

BOOL ADIFAllowsManyAccounts(ADIFSource source) {
    const integrations::Integration *in = entry(source);
    return in && in->manyAccounts();
}

BOOL ADIFSourceOn(ADIFSource source, NSString *label) {
    const integrations::Integration *in = entry(source);
    return in && integrations::enabled(in->id, label);
}

BOOL ADIFDeleteCredential(ADIFSource source, NSString *label) {
    const integrations::Integration *in = entry(source);
    return in && integrations::deleteCredential(*in, label);
}

BOOL ADIFSaveCredential(ADIFSource source, NSString *user, NSString *secret, NSString **error, NSString *label) {
    const integrations::Integration *in = entry(source);
    return in && integrations::saveCredential(*in, user, secret, label, error);
}

std::vector<ADIFAccountRef> ADIFAccounts() {
    std::vector<ADIFAccountRef> out;
    for (Scope scope : {Scope::Account, Scope::Internal})
        for (const adif::integrations::Account &a : integrations::listed(scope))
            if (const integrations::Integration *in = integrations::find(a.integration); in && in->legacySource >= 0)
                out.push_back({(ADIFSource)in->legacySource, a.label});
    return out;
}

BOOL ADIFHasSavedSecret(ADIFSource source, NSString *label) {
    if (label.length) return savedSecret(source, label).length > 0;
    if (savedSecret(source).length) return YES;
    for (const ADIFAccountRef &a : ADIFAccounts())
        if (a.source == source && !a.label.empty()) return YES;
    return NO;
}

// A saved credential whose account is on.
static BOOL usable(ADIFSource source, NSString *label) {
    const integrations::Integration *in = entry(source);
    return in && integrations::usable({in->id, ADIFStd(label ?: @""), integrations::enabled(in->id, label)});
}

BOOL ADIFHasSecret(ADIFSource source, NSString *label) {
    if (label.length) return usable(source, label);
    if (usable(source, nil)) return YES;
    for (const ADIFAccountRef &a : ADIFAccounts())
        if (a.source == source && !a.label.empty() && usable(source, @(a.label.c_str()))) return YES;
    return NO;
}

NSString *ADIFAccountLabelFor(ADIFSource source, NSString *call) {
    const integrations::Integration *in = entry(source);
    return in ? integrations::logbookLabel(*in, call.uppercaseString ?: @"") : nil;
}

int ADIFLookupDefault(void) {
    const adif::integrations::Account *a = integrations::lookupAccount();
    const integrations::Integration *in = a ? integrations::find(a->integration) : nullptr;
    const integrations::Provider *p = in ? integrations::provider(in->provider) : nullptr;
    return p ? p->legacySource : -1;
}

// The callsign of the Your Station setting: the log a log-retrieval account is chosen for when nothing else names one.
static NSString *yourCall(void) { return @(settings::stationCall.get().c_str()); }

// The STATION_CALLSIGN of an ADI text's first record (the log the upload or import belongs to), else Your Station's.
static NSString *callOfAdi(NSString *adi) {
    NSRange tag = [adi rangeOfString:@"<STATION_CALLSIGN:" options:NSCaseInsensitiveSearch];
    if (tag.location == NSNotFound) return yourCall();
    NSUInteger from = NSMaxRange(tag);
    NSRange close = [adi rangeOfString:@">" options:0 range:NSMakeRange(from, adi.length - from)];
    if (close.location == NSNotFound) return yourCall();
    NSUInteger lengthEnd = close.location;
    NSRange colon = [adi rangeOfString:@":" options:0 range:NSMakeRange(from, lengthEnd - from)];
    if (colon.location != NSNotFound) lengthEnd = colon.location;
    NSInteger n = [[adi substringWithRange:NSMakeRange(from, lengthEnd - from)] integerValue];
    if (n <= 0 || NSMaxRange(close) + n > adi.length) return yourCall();
    NSString *value = [adi substringWithRange:NSMakeRange(NSMaxRange(close), (NSUInteger)n)];
    return [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].uppercaseString;
}

// ── HTTP and XML helpers ────────────────────────────────────────────────────

static NSURLSession *lookupSession() {
    static NSURLSession *session;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURLSessionConfiguration *c = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        c.timeoutIntervalForRequest = 20;
        c.timeoutIntervalForResource = 120;
        c.URLCache = nil;
        session = [NSURLSession sessionWithConfiguration:c];
    });
    return session;
}

static NSString *encode(NSString *v) {
    static NSCharacterSet *allowed;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        allowed = [NSCharacterSet characterSetWithCharactersInString:
                                      @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"];
    });
    return [v stringByAddingPercentEncodingWithAllowedCharacters:allowed] ?: @"";
}

// Completion on the main queue with the body or an error message.
static void httpSend(NSURLRequest *request, void (^done)(NSData *body, NSString *error)) {
    if (ADIFOffline()) {  // every request ADIF Lint makes comes through here or httpExchange
        NSString *why = ADIFOfflineReason();
        dispatch_async(dispatch_get_main_queue(), ^{ done(nil, why); });
        return;
    }
    NSURLSessionDataTask *task = [lookupSession()
        dataTaskWithRequest:request
          completionHandler:^(NSData *data, NSURLResponse *response, NSError *err) {
              NSString *problem = nil;
              NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
              if (err) problem = err.localizedDescription;
              else if (status != 200) problem = [NSString stringWithFormat:T(@"HTTP %ld from %@"), (long)status, request.URL.host];
              dispatch_async(dispatch_get_main_queue(), ^{ done(problem ? nil : data, problem); });
          }];
    [task resume];
}

static void httpGet(NSURL *url, void (^done)(NSData *body, NSString *error)) {
    httpSend([NSURLRequest requestWithURL:url], done);
}

static void httpPostForm(NSURL *url, NSString *form, void (^done)(NSData *body, NSString *error)) {
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:url];
    r.HTTPMethod = @"POST";
    [r setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];
    r.HTTPBody = [form dataUsingEncoding:NSUTF8StringEncoding];
    httpSend(r, done);
}

static NSXMLElement *child(NSXMLElement *parent, NSString *localName) {
    for (NSXMLNode *n in parent.children)
        if (n.kind == NSXMLElementKind && [n.localName caseInsensitiveCompare:localName] == NSOrderedSame)
            return (NSXMLElement *)n;
    return nil;
}

// ASCII only (ADI §III.A): transliterate accented letters ("Jürg" -> "Jurg").
static std::string asciiValue(NSString *s) {
    NSString *t = [s stringByApplyingTransform:@"Any-Latin; Latin-ASCII" reverse:NO] ?: s;
    return t.UTF8String ?: "";
}

static std::map<std::string, std::string> childrenMap(NSXMLElement *e) {
    std::map<std::string, std::string> out;
    for (NSXMLNode *n in e.children)
        if (n.kind == NSXMLElementKind && n.localName) out[n.localName.UTF8String] = asciiValue(n.stringValue ?: @"");
    return out;
}

static NSXMLElement *parseRoot(NSData *data) {
    if (!data) return nil;
    // Responses come from the network: never fetch external entities or DTDs.
    NSXMLDocument *doc = [[NSXMLDocument alloc] initWithData:data options:NSXMLNodeLoadExternalEntitiesNever error:nil];
    return doc.rootElement;
}

// QRZ.com's "Connection refused" (XML Interface Specification 1.34, "Error Conditions", page last updated 2024-04-01, read
// 2026-11-08): "service is refused for the given user ... successful login will not be possible for at least 24 hours".
// So lookups stop asking for a day (kept in the settings: a restart doesn't ask again). An account check in Settings, which
// the user asks for, still tries; a sign-in that works ends the wait.
static const long long kQrzRefusedWait = 24 * 60 * 60;

static bool qrzRefusal(NSString *error) {
    NSString *e = [error stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return e && [e rangeOfString:@"Connection refused" options:NSCaseInsensitiveSearch | NSAnchoredSearch].location != NSNotFound;
}

static long long qrzRefusedUntil() {  // 0: no wait
    long long until = settings::qrzRefusedUntil.get64();
    return until > (long long)time(nullptr) ? until : 0;
}

static NSString *qrzRefusedMessage(long long until) {
    NSDateFormatter *f = [[NSDateFormatter alloc] init];
    f.dateStyle = NSDateFormatterMediumStyle;
    f.timeStyle = NSDateFormatterShortStyle;
    return TF(@"QRZ.com refused service to this account (\"Connection refused\"). QRZ.com says signing in will not work for at "
              @"least 24 hours, so lookups wait until {time}. Test the account in Settings, Accounts, to try sooner.",
              @{@"time" : [f stringFromDate:[NSDate dateWithTimeIntervalSince1970:(NSTimeInterval)until]]});
}

static NSString *noteQrzRefused() {
    long long until = (long long)time(nullptr) + kQrzRefusedWait;
    settings::qrzRefusedUntil.set(until);
    return qrzRefusedMessage(until);
}

// Sign in to a callbook. Completion: the session key, or an error; `notice`
// carries a message the service wants shown (QRZ <Message>, non-subscriber).
static void callbookLogin(ADIFSource source, NSString *agent, void (^done)(NSString *session, NSString *notice, NSString *error)) {
    NSString *user = ADIFSavedAccount(source), *pass = savedSecret(source);
    if (!user.length || !pass.length) {
        dispatch_async(dispatch_get_main_queue(), ^{
            done(nil, nil, [NSString stringWithFormat:T(@"No %@ account. Add one in Settings."), ADIFSourceName(source)]);
        });
        return;
    }
    void (^handle)(NSData *, NSString *) = ^(NSData *body, NSString *error) {
        if (error) {
            done(nil, nil, error);
            return;
        }
        NSXMLElement *session = child(parseRoot(body), @"Session");
        NSString *key = [child(session, source == ADIFSourceQRZ ? @"Key" : @"session_id") stringValue];
        NSString *err = [child(session, @"Error") stringValue];
        NSString *notice = nil;
        if (source == ADIFSourceQRZ) {
            // The QRZ spec asks clients to show Error and Message to the user.
            NSString *message = [child(session, @"Message") stringValue];
            NSString *sub = [child(session, @"SubExp") stringValue];
            if (message.length) notice = [@"QRZ.com: " stringByAppendingString:message];
            else if ([sub caseInsensitiveCompare:@"non-subscriber"] == NSOrderedSame)
                notice = T(@"QRZ.com returns only a few fields without an XML Logbook Data subscription.");
            else if (sub.length) notice = TF(@"QRZ.com XML subscription until {date}", @{@"date" : sub});
        }
        if (key.length) {
            if (source == ADIFSourceQRZ && !settings::qrzRefusedUntil.empty()) settings::qrzRefusedUntil.clear();
            done(key, notice, nil);
        } else if (source == ADIFSourceQRZ && qrzRefusal(err)) {
            done(nil, nil, noteQrzRefused());
        } else {
            done(nil, nil, [NSString stringWithFormat:T(@"%@ sign-in failed: %@"), ADIFSourceName(source), err.length ? err : T(@"no session")]);
        }
    };
    if (fakeNet()) {
        NSString *xml = source == ADIFSourceQRZ
                            ? @"<QRZDatabase><Session><Key>fake</Key><SubExp>Thu Jan 1 00:00:00 2099</SubExp></Session></QRZDatabase>"
                            : @"<HamQTH><session><session_id>fake</session_id></session></HamQTH>";
        dispatch_async(dispatch_get_main_queue(), ^{ handle([xml dataUsingEncoding:NSUTF8StringEncoding], nil); });
        return;
    }
    if (source == ADIFSourceQRZ) {
        httpPostForm([NSURL URLWithString:kQrzBase],
                     [NSString stringWithFormat:@"username=%@&password=%@&agent=%@", encode(user), encode(pass), encode(agent)],
                     handle);
    } else {
        httpGet([NSURL URLWithString:[NSString stringWithFormat:@"%@?u=%@&p=%@", kHamQthBase, encode(user), encode(pass)]],
                handle);
    }
}

// ── Callbook clients ────────────────────────────────────────────────────────

@implementation ADIFCallbookClient {
    ADIFSource _source;
    NSString *_agent;
    NSString *_session;  // QRZ Key or HamQTH session_id
    NSString *_notice;
    std::map<std::string, std::pair<bool, std::map<std::string, std::string>>> _cache;
    // Lookups run several at a time but share one session: while a sign-in is under
    // way the others wait for it ("clients should expect to perform only one login
    // operation per session", QRZ XML spec 1.34).
    BOOL _signingIn;
    NSMutableArray *_waiting;  // blocks taking (NSString *error)
}

- (instancetype)initWithSource:(ADIFSource)source agent:(NSString *)agent {
    if (!(self = [super init])) return nil;
    _source = source;
    _agent = agent;
    return self;
}

- (NSString *)notice {
    return _notice;
}

- (NSURL *)lookupURL:(NSString *)call {
    if (_source == ADIFSourceQRZ)
        return [NSURL URLWithString:[NSString stringWithFormat:@"%@?s=%@;callsign=%@", kQrzBase, encode(_session), encode(call)]];
    return [NSURL URLWithString:[NSString stringWithFormat:@"%@?id=%@&callsign=%@&prg=%@", kHamQthBase, encode(_session),
                                                           encode(call), encode(_agent)]];
}

- (void)finish:(NSString *)call found:(BOOL)found raw:(const std::map<std::string, std::string> &)raw done:(ADIFCallbookDone)done {
    _cache[call.UTF8String] = {found, raw};
    done(found, raw, nil, NO);
}

- (void)handle:(NSData *)body call:(NSString *)call key:(NSString *)used retried:(BOOL)retried done:(ADIFCallbookDone)done {
    NSXMLElement *root = parseRoot(body);
    if (!root) {
        done(NO, std::map<std::string, std::string>(),
             [NSString stringWithFormat:T(@"%@ sent a response that is not XML."), ADIFSourceName(_source)], YES);
        return;
    }
    NSXMLElement *session = child(root, @"Session");
    // The spec asks for Message to be shown with every response, not only at sign-in.
    if (NSString *message = _source == ADIFSourceQRZ ? [child(session, @"Message") stringValue] : nil; message.length)
        _notice = [@"QRZ.com: " stringByAppendingString:message];
    NSXMLElement *record = child(root, _source == ADIFSourceQRZ ? @"Callsign" : @"search");
    if (record) {
        [self finish:call found:YES raw:childrenMap(record) done:done];
        return;
    }
    NSString *err = [child(session, @"Error") stringValue] ?: @"";
    if (_source == ADIFSourceQRZ && qrzRefusal(err)) {  // not a lost session: signing in again would be refused too
        done(NO, std::map<std::string, std::string>(), noteQrzRefused(), YES);
        return;
    }
    if ([err rangeOfString:@"not found" options:NSCaseInsensitiveSearch].location != NSNotFound) {
        [self finish:call found:NO raw:std::map<std::string, std::string>() done:done];
        return;
    }
    // Expired or invalid session: QRZ drops <Key>; HamQTH says so. Sign in again once.
    BOOL expired = (_source == ADIFSourceQRZ && !child(session, @"Key")) ||
                   [err rangeOfString:@"expired" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                   [err rangeOfString:@"timeout" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                   [err rangeOfString:@"invalid session" options:NSCaseInsensitiveSearch].location != NSNotFound;
    if (expired && !retried) {
        // Another lookup may already have signed in again: drop only the key this one used.
        if (!_session || [_session isEqualToString:used]) _session = nil;
        [self request:call retried:YES done:done];
        return;
    }
    done(NO, std::map<std::string, std::string>(),
         [NSString stringWithFormat:@"%@: %@", ADIFSourceName(_source), err.length ? err : T(@"unexpected response")], expired);
}

- (void)request:(NSString *)call retried:(BOOL)retried done:(ADIFCallbookDone)done {
    if (!_session) {
        if (!_waiting) _waiting = [NSMutableArray array];
        __weak ADIFCallbookClient *weakSelf = self;
        [_waiting addObject:^(NSString *error) {
            ADIFCallbookClient *me = weakSelf;
            if (error || !me) done(NO, std::map<std::string, std::string>(), error ?: T(@"The lookup was cancelled."), YES);
            else [me request:call retried:retried done:done];
        }];
        if (_signingIn) return;
        _signingIn = YES;
        callbookLogin(_source, _agent, ^(NSString *session, NSString *notice, NSString *error) {
            self->_signingIn = NO;
            if (!error) {
                self->_session = session;
                self->_notice = notice;
            }
            NSArray *waiting = [self->_waiting copy];
            [self->_waiting removeAllObjects];
            for (void (^next)(NSString *) in waiting) next(error);
        });
        return;
    }
    NSString *used = _session;
    httpGet([self lookupURL:call], ^(NSData *body, NSString *error) {
        if (error) done(NO, std::map<std::string, std::string>(), error, NO);
        else [self handle:body call:call key:used retried:retried done:done];
    });
}

- (void)lookup:(NSString *)call completion:(ADIFCallbookDone)done {
    auto cached = _cache.find(call.UTF8String);
    if (cached != _cache.end()) {
        bool found = cached->second.first;
        std::map<std::string, std::string> raw = cached->second.second;
        dispatch_async(dispatch_get_main_queue(), ^{ done(found, raw, nil, NO); });
        return;
    }
    if (long long until = _source == ADIFSourceQRZ ? qrzRefusedUntil() : 0) {
        NSString *why = qrzRefusedMessage(until);
        dispatch_async(dispatch_get_main_queue(), ^{ done(NO, std::map<std::string, std::string>(), why, YES); });
        return;
    }
    if (NSString *dir = fakeNet()) {
        if (!ADIFSavedAccount(_source)) {  // tests can remove the account to check the message
            dispatch_async(dispatch_get_main_queue(), ^{
                done(NO, std::map<std::string, std::string>(),
                     [NSString stringWithFormat:T(@"No %@ account. Add one in Settings."), ADIFSourceName(self->_source)], YES);
            });
            return;
        }
        NSString *path = [NSString stringWithFormat:@"%@/%@/%@.xml", dir, _source == ADIFSourceQRZ ? @"qrz" : @"hamqth", call];
        NSData *body = [NSData dataWithContentsOfFile:path];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!body) [self finish:call found:NO raw:std::map<std::string, std::string>() done:done];
            else [self handle:body call:call key:nil retried:YES done:done];
        });
        return;
    }
    [self request:call retried:NO done:done];
}

@end

// ── LoTW ────────────────────────────────────────────────────────────────────

static NSURL *lotwURL(NSString *query, NSString *label) {
    NSString *user = ADIFSavedAccount(ADIFSourceLoTW, label), *pass = savedSecret(ADIFSourceLoTW, label);
    if (!user.length || !pass.length) return nil;
    // The LoTW API takes the login as query parameters (over HTTPS); that is its documented form.
    return [NSURL URLWithString:[NSString stringWithFormat:@"%@?login=%@&password=%@&%@", kLotwBase, encode(user), encode(pass), query]];
}

// A failed query returns an HTML page without <eoh> (LoTW developer docs).
static NSString *lotwText(NSData *body) {
    NSString *text = [[NSString alloc] initWithData:body encoding:NSUTF8StringEncoding]
                         ?: [[NSString alloc] initWithData:body encoding:NSISOLatin1StringEncoding];
    if (!text || [text rangeOfString:@"<eoh>" options:NSCaseInsensitiveSearch].location == NSNotFound) return nil;
    return text;
}

// LoTW lotwreport.adi (lotw.arrl.org/lotw-help/developer-query-qsos-qsls/, read
// 2026-10-08): qso_qsl=no returns your uploaded QSO records, each with QSL_RCVD;
// qso_qsorxsince must be given (left out, LoTW uses the last query's date and
// returns only newer records); qso_withown adds STATION_CALLSIGN, qso_mydetail
// your station's details, qso_qsldetail the confirming station's.
static void lotwDownload(NSString *from, NSString *to, void (^done)(NSString *adif, NSString *error)) {
    NSString *const kBadLogin = T(@"LoTW did not return a report. Check your LoTW username and password in Settings.");
    NSString *label = ADIFAccountLabelFor(ADIFSourceLoTW, yourCall());  // the LoTW account for Your Station's log
    if (NSString *dir = fakeNet()) {
        NSData *body = ADIFSavedAccount(ADIFSourceLoTW, label)
                           ? [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"lotw/lotwreport.adi"]]
                           : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            NSString *text = body ? lotwText(body) : nil;
            done(text, text ? nil : kBadLogin);
        });
        return;
    }
    NSMutableString *query = [NSMutableString
        stringWithString:@"qso_query=1&qso_qsl=no&qso_qsorxsince=1900-01-01&qso_withown=yes&qso_mydetail=yes&qso_qsldetail=yes"];
    if (from.length == 8 && to.length == 8)
        [query appendFormat:@"&qso_startdate=%@-%@-%@&qso_enddate=%@-%@-%@", [from substringToIndex:4],
                            [from substringWithRange:NSMakeRange(4, 2)], [from substringFromIndex:6], [to substringToIndex:4],
                            [to substringWithRange:NSMakeRange(4, 2)], [to substringFromIndex:6]];
    NSURL *url = lotwURL(query, label);
    if (!url) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(nil, T(@"No LoTW account. Add one in Settings.")); });
        return;
    }
    httpGet(url, ^(NSData *body, NSString *error) {
        if (error) done(nil, [@"LoTW: " stringByAppendingString:error]);
        else {
            NSString *text = lotwText(body);
            done(text, text ? nil : kBadLogin);
        }
    });
}

// ── Test a saved credential ─────────────────────────────────────────────────

static void wrlRequest(NSString *agent, NSString *method, NSString *path, NSData *json,
                       void (^done)(NSDictionary *data, long long retryAfter, NSString *error));
static void clublogCheck(NSString *token, void (^done)(BOOL ok, NSString *message));
static NSString *fakeText(NSString *relative);
static NSString *utf8(const std::string &s) { return [[NSString alloc] initWithBytes:s.data() length:s.size() encoding:NSUTF8StringEncoding] ?: @""; }

static void runCredentialTest(ADIFSource source, NSString *label, void (^done)(BOOL ok, NSString *message)) {
    if (!ADIFSavedAccount(source, label) || !ADIFHasSecret(source, label)) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(NO, T(@"Nothing saved yet.")); });
        return;
    }
    if (source == ADIFSourceQRZLogbook) {
        NSString *key = savedSecret(source, label);
        void (^handle)(NSString *) = ^(NSString *body) {
            adif::QrzReply r = adif::parseQrzReply(body.UTF8String ?: "");
            if (r.result == "OK") done(YES, T(@"QRZ.com accepted the key."));
            // AUTH: "API Access lacked sufficient privileges for the operation"; the guide marks STATUS, INSERT and FETCH
            // "subscription required" (QRZ Logbook API Developer Guide, updated 2025-03-07).
            else if (r.result == "AUTH") done(NO, T(@"QRZ.com knows the key, but its API access lacks the privileges (AUTH). QRZ.com's guide says the Logbook API needs a subscription."));
            else done(NO, [NSString stringWithFormat:T(@"QRZ.com: %s"), r.reason.empty() ? tr("the key was not accepted").c_str() : r.reason.c_str()]);
        };
        if (fakeNet()) {
            dispatch_async(dispatch_get_main_queue(), ^{ handle(@"RESULT=OK&COUNT=1"); });
            return;
        }
        NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:kQrzLogbookApi]];
        r.HTTPMethod = @"POST";
        [r setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];
        // "All applications ... *MUST* provide an identifiable user agent header" (ApplicationName/version): as uploads do.
        [r setValue:[NSString stringWithFormat:@"ADIFLint/%s", ADIFLINT_VERSION] forHTTPHeaderField:@"User-Agent"];
        r.HTTPBody = [@(adif::qrzStatusBody(key.UTF8String ?: "").c_str()) dataUsingEncoding:NSUTF8StringEncoding];
        httpSend(r, ^(NSData *body, NSString *error) {
            if (error) done(NO, [@"QRZ.com: " stringByAppendingString:error]);
            else handle([[NSString alloc] initWithData:body encoding:NSUTF8StringEncoding]);
        });
        return;
    }
    if (source == ADIFSourceClubLog) {
        clublogCheck(savedSecret(source, label), done);
        return;
    }
    if (source == ADIFSourceWRL) {
        // GET /v1/me: "Confirms a key works and reports what it may do, without writing anything."
        void (^handle)(NSDictionary *, long long, NSString *) = ^(NSDictionary *data, long long, NSString *error) {
            if (error) {
                done(NO, error);
                return;
            }
            NSDictionary *limits = [data[@"limits"] isKindOfClass:NSDictionary.class] ? data[@"limits"] : nil;
            NSDictionary *logbook = [data[@"defaultLogbook"] isKindOfClass:NSDictionary.class] ? data[@"defaultLogbook"] : nil;
            id tier = data[@"membershipTier"], perDay = limits[@"importContactsPerDay"], resolution = logbook[@"resolution"];
            done(YES, utf8(adif::wrlKeySummary([tier isKindOfClass:NSString.class] ? [tier UTF8String] : "",
                                                     [perDay isKindOfClass:NSNumber.class] ? [perDay longLongValue] : -1,
                                                     [resolution isKindOfClass:NSString.class] ? [resolution UTF8String] : "")));
        };
        if (fakeNet()) {
            NSString *t = fakeText(@"wrl/me.json")
                              ?: @"{\"data\":{\"membershipTier\":\"premium\",\"limits\":{\"importContactsPerDay\":50000},"
                                 @"\"defaultLogbook\":{\"logbookId\":null,\"resolution\":\"sole\"}},\"meta\":null,\"error\":null}";
            id obj = [NSJSONSerialization JSONObjectWithData:[t dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
            NSDictionary *data = [obj isKindOfClass:NSDictionary.class] && [obj[@"data"] isKindOfClass:NSDictionary.class] ? obj[@"data"] : nil;
            dispatch_async(dispatch_get_main_queue(), ^{ handle(data, 0, data ? nil : @"bad test data"); });
            return;
        }
        wrlRequest([NSString stringWithFormat:@"ADIFLint/%s", ADIFLINT_VERSION], @"GET", @"/v1/me", nil, handle);
        return;
    }
    if (!ADIFSourceCanTest(source)) {
        dispatch_async(dispatch_get_main_queue(), ^{
            done(YES, [NSString stringWithFormat:T(@"Saved. %@ has no sign-in test; the first upload checks it."), ADIFSourceName(source)]);
        });
        return;
    }
    if (source == ADIFSourceLoTW) {
        if (fakeNet()) {
            dispatch_async(dispatch_get_main_queue(), ^{ done(YES, T(@"LoTW accepted the login (test data).")); });
            return;
        }
        // A query for confirmations since today: small, and it proves the login.
        NSDateFormatter *f = [[NSDateFormatter alloc] init];
        f.dateFormat = @"yyyy-MM-dd";
        f.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
        f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        NSString *today = [f stringFromDate:[NSDate date]];
        httpGet(lotwURL([@"qso_query=1&qso_qsl=yes&qso_qslsince=" stringByAppendingString:today], label), ^(NSData *body, NSString *error) {
            if (error) done(NO, [@"LoTW: " stringByAppendingString:error]);
            else if (lotwText(body)) done(YES, T(@"LoTW accepted the login."));
            else done(NO, T(@"LoTW did not accept this username and password."));
        });
        return;
    }
    // agent: "the product name and version of the client program" (QRZ XML spec 1.34), as the lookups send it.
    callbookLogin(source, @"ADIFLint-" ADIFLINT_VERSION, ^(NSString *session, NSString *notice, NSString *error) {
        if (error) done(NO, error);
        else done(YES, notice.length ? [T(@"Signed in.") stringByAppendingFormat:@" %@", notice] : T(@"Signed in."));
    });
}

// ── POTA spots ──────────────────────────────────────────────────────────────

static NSArray<NSDictionary *> *spotObjects(NSData *data, NSString **error) {
    id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if (![json isKindOfClass:NSArray.class]) {
        *error = T(@"POTA sent something other than a list of spots");
        return nil;
    }
    NSMutableArray *out = [NSMutableArray array];
    for (id o in (NSArray *)json)
        if ([o isKindOfClass:NSDictionary.class]) [out addObject:o];
    return out;
}

void ADIFTestCredential(ADIFSource source, NSString *label, NSString *user, NSString *secret, void (^done)(BOOL ok, NSString *message)) {
    const integrations::Integration *in = entry(source);
    if (!in) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(NO, T(@"Nothing saved yet.")); });
        return;
    }
    integrations::testCredential(*in, label, user, secret, done);
}

// The services ADIF Lint has always had, as the integration catalog's providers: each one's code is
// reached by its ADIFSource, and implements what its catalog entry says (Integrations.h).
void registerServiceProviders();  // the ones added with the catalog, at the end of this file

void integrations::registerBuiltinProviders() {
    registerServiceProviders();
    using namespace adif::integrations;
    struct Builtin {
        const char *id;
        ADIFSource source;
        uint32_t implements;
    };
    static const Builtin kBuiltin[] = {
        {"qrz-xml", ADIFSourceQRZ, kCallbookLookup},
        {"hamqth", ADIFSourceHamQTH, kCallbookLookup | kLogbookUpload},
        {"lotw", ADIFSourceLoTW, kLogbookUpload | kLogbookImport | kQslConfirmations | kAwardsStatus},
        {"qrz-logbook", ADIFSourceQRZLogbook, kLogbookUpload | kLogbookImport | kQslConfirmations},
        {"clublog", ADIFSourceClubLog, kLogbookUpload},
        {"eqsl", ADIFSourceEQSL, kLogbookUpload | kLogbookImport | kQslConfirmations},
        {"tqsl", ADIFSourceTqsl, kQslSigning},
        {"wrl", ADIFSourceWRL, kLogbookUpload},
        {"hrdlog", ADIFSourceHRDLog, kLogbookUpload | kSpotsPost},
    };
    for (const Builtin &b : kBuiltin) {
        ADIFSource source = b.source;
        integrations::Provider p;
        p.id = b.id;
        p.implements = b.implements;
        p.legacySource = (int)source;
        p.test = ^(const integrations::Integration &, NSString *label, void (^done)(BOOL ok, NSString *message)) {
            runCredentialTest(source, label, done);
        };
        if (source == ADIFSourceLoTW) {
            // Upload to LoTW (TQSL) signs with TQSL and a profile's certificate, not with this account.
            p.withoutAccount = kLogbookUpload;
            p.unmet = ^NSString *(const integrations::Integration &, integrations::Capability c) {
                if (c == kLogbookUpload && tqsl::application().empty())
                    return T(@"TQSL is not installed: Upload to LoTW (TQSL) signs with it. Get it from lotw.arrl.org.");
                return nil;
            };
        }
        integrations::registerProvider(p);
    }
}

void ADIFFetchPotaSpots(NSString *agent, void (^done)(NSArray<NSDictionary *> *spots, NSString *error)) {
    if (NSString *dir = fakeNet()) {
        NSData *d = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"pota/spots.json"]];
        dispatch_async(dispatch_get_main_queue(), ^{
            NSString *error = nil;
            NSArray *spots = spotObjects(d, &error);
            done(spots, error);
        });
        return;
    }
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://api.pota.app/spot/activator"]];
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];
    [r setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    httpSend(r, ^(NSData *body, NSString *error) {
        if (error) {
            done(nil, error);
            return;
        }
        NSString *problem = nil;
        NSArray *spots = spotObjects(body, &problem);
        done(spots, problem);
    });
}

// ── Uploads ─────────────────────────────────────────────────────────────────

// Test mode: note each upload in <fake dir>/uploads.log and answer like the service.
static void fakeUploadLog(NSString *line) {
    NSString *path = [fakeDir() stringByAppendingPathComponent:@"uploads.log"];
    NSFileHandle *h = [NSFileHandle fileHandleForWritingAtPath:path];
    if (!h) {
        [[NSFileManager defaultManager] createFileAtPath:path contents:nil attributes:nil];
        h = [NSFileHandle fileHandleForWritingAtPath:path];
    }
    [h seekToEndOfFile];
    [h writeData:[[line stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding]];
    [h closeFile];
}

// Send and hand back the status, body and headers whatever the status (Club Log explains its 403 and 400 in the body).
static void httpExchangeHeaders(NSURLRequest *request, void (^done)(NSInteger status, NSData *body, NSDictionary *headers, NSString *error)) {
    if (ADIFOffline()) {
        NSString *why = ADIFOfflineReason();
        dispatch_async(dispatch_get_main_queue(), ^{ done(0, nil, nil, why); });
        return;
    }
    NSURLSessionDataTask *task = [lookupSession()
        dataTaskWithRequest:request
          completionHandler:^(NSData *data, NSURLResponse *response, NSError *err) {
              NSHTTPURLResponse *http = [response isKindOfClass:NSHTTPURLResponse.class] ? (NSHTTPURLResponse *)response : nil;
              NSString *problem = err ? err.localizedDescription : nil;
              dispatch_async(dispatch_get_main_queue(), ^{ done(http.statusCode, data, http.allHeaderFields, problem); });
          }];
    [task resume];
}

static void httpExchange(NSURLRequest *request, void (^done)(NSInteger status, NSData *body, NSString *error)) {
    httpExchangeHeaders(request, ^(NSInteger status, NSData *body, NSDictionary *, NSString *error) { done(status, body, error); });
}

static NSString *text(NSData *d) {
    if (!d) return @"";
    return [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] ?: [[NSString alloc] initWithData:d encoding:NSISOLatin1StringEncoding];
}

static NSMutableURLRequest *multipartRequest(NSString *url, NSString *agent, const std::vector<adif::MultipartPart> &parts) {
    std::string boundary = "ADIFLint-" + std::string([NSUUID UUID].UUIDString.UTF8String);
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:url]];
    r.HTTPMethod = @"POST";
    [r setValue:[NSString stringWithFormat:@"multipart/form-data; boundary=%s", boundary.c_str()] forHTTPHeaderField:@"Content-Type"];
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];
    std::string body = adif::multipartBody(parts, boundary);
    r.HTTPBody = [NSData dataWithBytes:body.data() length:body.size()];
    return r;
}

void ADIFQrzLogbookInsert(NSString *agent, NSString *adi, BOOL replace, void (^done)(NSString *reply, NSString *error)) {
    NSString *label = ADIFAccountLabelFor(ADIFSourceQRZLogbook, callOfAdi(adi));
    NSString *key = label ? savedSecret(ADIFSourceQRZLogbook, label) : nil;
    if (!key.length) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(nil, T(@"No QRZ.com Logbook API key yet. Add it in Settings.")); });
        return;
    }
    if (fakeNet()) {
        fakeUploadLog([NSString stringWithFormat:T(@"QRZ%@ %@"), replace ? @" REPLACE" : @"", adi]);
        static int logid = 1000;
        NSString *reply = [adi containsString:@"<CALL:4>DUPE"]
                              ? @"RESULT=FAIL&REASON=Unable to add QSO to database: duplicate&COUNT=0"
                              : [NSString stringWithFormat:@"RESULT=OK&LOGID=%d&COUNT=1", ++logid];
        dispatch_async(dispatch_get_main_queue(), ^{ done(reply, nil); });
        return;
    }
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:kQrzLogbookApi]];
    r.HTTPMethod = @"POST";
    [r setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];  // QRZ requires an identifiable User-Agent
    std::string body = adif::qrzInsertBody(key.UTF8String ?: "", adi.UTF8String ?: "", replace);
    r.HTTPBody = [NSData dataWithBytes:body.data() length:body.size()];
    httpExchange(r, ^(NSInteger status, NSData *data, NSString *error) {
        if (error) done(nil, error);
        else if (status != 200) done(nil, [NSString stringWithFormat:T(@"HTTP %ld from QRZ.com"), (long)status]);
        else done(text(data), nil);
    });
}

// A Club Log REST request with the saved token: "Authorization: Bearer cl_…" and a User-Agent naming ADIF Lint.
static NSMutableURLRequest *clublogRequest(NSString *agent, NSString *method, NSString *path, NSString *token) {
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[kClubLogApi stringByAppendingString:path]]];
    r.HTTPMethod = method;
    [r setValue:[@"Bearer " stringByAppendingString:token] forHTTPHeaderField:@"Authorization"];
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];
    [r setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    return r;
}

// The account check: GET /me/usage?days=1, a read ("One row per UTC day ... plus the minute and daily allowance"), so
// a 200 says the token works. It can't tell a test-mode token, nor which callsigns the account holds: an upload's 403
// says when a callsign isn't on it.
static void clublogCheck(NSString *token, void (^done)(BOOL ok, NSString *message)) {
    if (fakeNet()) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(YES, T(@"Club Log accepted the token (test data).")); });
        return;
    }
    NSString *agent = [NSString stringWithFormat:@"ADIFLint/%s", ADIFLINT_VERSION];
    httpExchange(clublogRequest(agent, @"GET", @"/me/usage?days=1", token ?: @""), ^(NSInteger status, NSData *body, NSString *error) {
        if (error) {
            done(NO, [@"Club Log: " stringByAppendingString:error]);
            return;
        }
        if (status == 200) {
            done(YES, T(@"Club Log accepted the token."));
            return;
        }
        adif::services::ClubLogReply r = adif::services::parseClubLogReply((int)status, ADIFStd(text(body)));
        done(NO, status == 401 ? T(@"Club Log didn't accept the token. Check that it was copied whole; Club Log deletes a token unused for six months.")
                               : [@"Club Log: " stringByAppendingString:ADIFString(r.message)]);
    });
}

void ADIFClubLogBatch(NSString *agent, NSString *json, void (^done)(NSInteger status, NSString *body, long long retryAfter, NSString *error)) {
    NSString *token = savedSecret(ADIFSourceClubLog);
    if (!token.length) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(0, nil, 0, T(@"No Club Log token yet. Add it in Settings.")); });
        return;
    }
    if (fakeNet()) {
        // Club Log's answer as its pages describe it: each QSO created with an id, or a duplicate (a CALL of DUPE).
        fakeUploadLog([@"CLUBLOG " stringByAppendingString:json]);
        NSDictionary *sent = [NSJSONSerialization JSONObjectWithData:[json dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        NSMutableArray *results = [NSMutableArray array];
        static long long qsoid = 80000;
        for (NSDictionary *q in [sent isKindOfClass:NSDictionary.class] ? sent[@"qsos"] : @[])
            [results addObject:[q[@"adif"] containsString:@"<CALL:4>DUPE"] ? @{@"status" : @"duplicate", @"qsoid" : @(1)}
                                                                            : @{@"status" : @"created", @"qsoid" : @(++qsoid)}];
        NSData *reply = [NSJSONSerialization dataWithJSONObject:@{@"results" : results} options:0 error:nil];
        dispatch_async(dispatch_get_main_queue(), ^{ done(200, text(reply), 0, nil); });
        return;
    }
    NSMutableURLRequest *r = clublogRequest(agent, @"POST", @"/qso/batch", token);
    [r setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    r.HTTPBody = [json dataUsingEncoding:NSUTF8StringEncoding];
    httpExchangeHeaders(r, ^(NSInteger status, NSData *body, NSDictionary *headers, NSString *error) {
        long long retry = 0;
        for (NSString *h in headers)
            if ([h caseInsensitiveCompare:@"Retry-After"] == NSOrderedSame) retry = [headers[h] longLongValue];
        done(status, text(body), retry, error);
    });
}

void ADIFEqslUpload(NSString *agent, NSString *adiFile, NSString *fileName, void (^done)(NSString *reply, NSString *error)) {
    NSString *user = ADIFSavedAccount(ADIFSourceEQSL), *password = savedSecret(ADIFSourceEQSL);
    if (!user.length || !password.length) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(nil, T(@"No eQSL account yet. Add it in Settings.")); });
        return;
    }
    if (fakeNet()) {
        fakeUploadLog([@"EQSL " stringByAppendingString:adiFile]);
        NSString *reply = [adiFile containsString:@"<CALL:4>DUPE"]
                              ? @"Result: 0 out of 1 records added<BR>Warning: Y=2026 M=10 D=06 DUPE Bad record: Duplicate<BR>"
                              : @"<!-- Reply form eQSL.cc ADIF Real-time Interface -->Result: 1 out of 1 records added<BR>";
        dispatch_async(dispatch_get_main_queue(), ^{ done(reply, nil); });
        return;
    }
    std::vector<adif::MultipartPart> parts = {{"EQSL_USER", user.UTF8String, ""},
                                              {"EQSL_PSWD", password.UTF8String, ""},
                                              {"Filename", adiFile.UTF8String ?: "", fileName.UTF8String ?: "log.adi"}};
    httpExchange(multipartRequest(kEqslImport, agent, parts), ^(NSInteger status, NSData *data, NSString *error) {
        if (error) done(nil, error);
        else if (status != 200) done(nil, [NSString stringWithFormat:T(@"HTTP %ld from eQSL (the service may be down; try again later)"), (long)status]);
        else done(text(data), nil);
    });
}

NSString *ADIFTqslPassword(void) { return ADIFHasSecret(ADIFSourceTqsl) ? savedSecret(ADIFSourceTqsl) : nil; }

// One Keychain item per certificate callsign: the service names the use, the account the callsign.
static NSString *const kTqslPassphraseService = @"ADIF Lint: TQSL certificate passphrase";

static NSMutableDictionary<NSString *, NSString *> *fakePassphrases() {
    static NSMutableDictionary *store;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ store = [NSMutableDictionary dictionary]; });
    return store;
}

NSString *ADIFTqslPassphrase(NSString *call) {
    SIGNPOST_INTERVAL(signposts::settings(), "tqslPassphrase");
    call = call.uppercaseString;
    if (!call.length) return nil;
    if (ADIFLookupFakeMode()) {
        @synchronized(fakePassphrases()) {  // Settings reads it on a queue of its own too
            return fakePassphrases()[call];
        }
    }
    NSDictionary *query = @{
        (__bridge id)kSecClass : (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService : kTqslPassphraseService,
        (__bridge id)kSecAttrAccount : call,
        (__bridge id)kSecReturnData : @YES,
        (__bridge id)kSecMatchLimit : (__bridge id)kSecMatchLimitOne,
    };
    CFTypeRef result = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)query, &result) != errSecSuccess || !result) return nil;
    NSData *data = CFBridgingRelease(result);
    NSString *s = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    return s.length ? s : nil;
}

BOOL ADIFForgetTqslPassphrase(NSString *call) {
    call = call.uppercaseString;
    if (ADIFLookupFakeMode()) {
        @synchronized(fakePassphrases()) {
            [fakePassphrases() removeObjectForKey:call];
        }
        return YES;
    }
    NSDictionary *match = @{
        (__bridge id)kSecClass : (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService : kTqslPassphraseService,
        (__bridge id)kSecAttrAccount : call,
    };
    OSStatus st = SecItemDelete((__bridge CFDictionaryRef)match);
    return st == errSecSuccess || st == errSecItemNotFound;
}

BOOL ADIFSaveTqslPassphrase(NSString *call, NSString *passphrase, NSString **error) {
    call = call.uppercaseString;
    if (!call.length || !passphrase.length) {
        if (error) *error = T(@"Choose a certificate and enter its passphrase.");
        return NO;
    }
    if (ADIFLookupFakeMode()) {
        @synchronized(fakePassphrases()) {
            fakePassphrases()[call] = passphrase;
        }
        return YES;
    }
    // One passphrase per callsign, replaced in place as an account's credential is (integrations::saveCredential): a refused write
    // keeps the old one.
    NSDictionary *match = @{
        (__bridge id)kSecClass : (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService : kTqslPassphraseService,
        (__bridge id)kSecAttrAccount : call,
    };
    NSDictionary *values = @{
        (__bridge id)kSecAttrLabel : [kTqslPassphraseService stringByAppendingFormat:@" (%@)", call],
        (__bridge id)kSecValueData : [passphrase dataUsingEncoding:NSUTF8StringEncoding],
    };
    OSStatus st = SecItemUpdate((__bridge CFDictionaryRef)match, (__bridge CFDictionaryRef)values);
    if (st == errSecItemNotFound) {
        NSMutableDictionary *item = [match mutableCopy];
        [item addEntriesFromDictionary:values];
        st = SecItemAdd((__bridge CFDictionaryRef)item, NULL);
    }
    if (st != errSecSuccess && error) {
        NSString *msg = CFBridgingRelease(SecCopyErrorMessageString(st, NULL));
        *error = msg ?: [NSString stringWithFormat:T(@"Keychain error %d"), (int)st];
    }
    return st == errSecSuccess;
}

// ── Your QSOs from LoTW, QRZ.com Logbook and eQSL (Import) ──────────────────

static NSString *fakeText(NSString *relative) {
    NSData *d = [NSData dataWithContentsOfFile:[fakeDir() stringByAppendingPathComponent:relative]];
    return d ? text(d) : nil;
}

// ── World Radio League (see adif::WrlImport) ──

static std::string jsonText(id v) { return [v isKindOfClass:NSString.class] ? std::string(((NSString *)v).UTF8String ?: "") : std::string(); }
static long long jsonCount(id v) { return [v isKindOfClass:NSNumber.class] ? ((NSNumber *)v).longLongValue : -1; }

static adif::WrlImport wrlImportFrom(NSDictionary *data) {
    adif::WrlImport imp;
    imp.id = jsonText(data[@"id"]);
    imp.status = jsonText(data[@"status"]);
    imp.errorCode = jsonText(data[@"errorCode"]);
    if ([data[@"progress"] isKindOfClass:NSNumber.class]) imp.progress = [data[@"progress"] doubleValue];
    NSDictionary *counts = [data[@"counts"] isKindOfClass:NSDictionary.class] ? data[@"counts"] : nil;
    imp.total = jsonCount(counts[@"total"]);
    imp.imported = jsonCount(counts[@"imported"]);
    imp.duplicates = jsonCount(counts[@"duplicates"]);
    imp.failed = jsonCount(counts[@"failed"]);
    NSDictionary *upload = [data[@"upload"] isKindOfClass:NSDictionary.class] ? data[@"upload"] : nil;
    imp.uploadUrl = jsonText(upload[@"url"]);
    return imp;
}

// The JSON envelope ({data, meta, error}) unwrapped: `data` for a 2xx answer, else the error in words.
static void wrlReply(NSInteger status, NSData *body, long long retryAfter, NSString *error,
                     void (^done)(NSDictionary *data, long long retryAfter, NSString *error)) {
    if (error) {
        done(nil, 0, [@"World Radio League: " stringByAppendingString:error]);
        return;
    }
    id obj = body.length ? [NSJSONSerialization JSONObjectWithData:body options:0 error:nil] : nil;
    NSDictionary *envelope = [obj isKindOfClass:NSDictionary.class] ? obj : nil;
    if (status >= 200 && status < 300 && [envelope[@"data"] isKindOfClass:NSDictionary.class]) {
        done(envelope[@"data"], retryAfter, nil);
        return;
    }
    NSDictionary *e = [envelope[@"error"] isKindOfClass:NSDictionary.class] ? envelope[@"error"] : nil;
    std::string message = jsonText(e[@"message"]), hint = jsonText(e[@"hint"]);
    if (message.size() > 300) message = message.substr(0, 300) + "…";
    if (hint.size() > 300) hint = hint.substr(0, 300) + "…";
    done(nil, retryAfter, utf8(adif::wrlErrorText((int)status, jsonText(e[@"code"]), message, hint, retryAfter)));
}

// Test mode: "HTTP 409\nRetry-After: 30\n\n{json}", or just the JSON (then 200).
static BOOL fakeWrl(NSString *name, NSInteger *status, NSData **body, long long *retryAfter) {
    NSString *t = fakeText([NSString stringWithFormat:@"wrl/%@.txt", name]);
    if (!t) return NO;
    *status = 200;
    *retryAfter = 0;
    if ([t hasPrefix:@"HTTP "]) {
        NSRange blank = [t rangeOfString:@"\n\n"];
        NSString *head = blank.location == NSNotFound ? t : [t substringToIndex:blank.location];
        t = blank.location == NSNotFound ? @"" : [t substringFromIndex:blank.location + 2];
        for (NSString *line in [head componentsSeparatedByString:@"\n"]) {
            if ([line hasPrefix:@"HTTP "]) *status = [line substringFromIndex:5].integerValue;
            else if ([line.lowercaseString hasPrefix:@"retry-after:"]) *retryAfter = [line substringFromIndex:12].longLongValue;
        }
    }
    *body = [t dataUsingEncoding:NSUTF8StringEncoding];
    return YES;
}

// ── HRDLog.net (adif::hrdlogBody) ──

static NSString *const kHrdlogNewEntry = @"https://robot.hrdlog.net/NewEntry.aspx";

void ADIFHrdlogSend(NSString *agent, NSString *adi, NSString *key, void (^done)(const adif::HrdlogReply &reply, NSString *error)) {
    NSString *call = ADIFSavedAccount(ADIFSourceHRDLog), *code = savedSecret(ADIFSourceHRDLog);
    if (!call.length || !code.length) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(adif::HrdlogReply(), T(@"No HRDLog.net callsign and upload code yet. Add them in Settings.")); });
        return;
    }
    if (fakeNet()) {
        fakeUploadLog(key.length ? [NSString stringWithFormat:@"HRDLOG UPDATE %@ %@", key, adi] : [@"HRDLOG " stringByAppendingString:adi]);
        NSString *xml = [NSString stringWithFormat:@"<?xml version=\"1.0\"?><HRDLOG xmlns=\"http://xml.hrdlog.com\"><NewEntry><%@>%d</%@></NewEntry></HRDLOG>",
                                                   key.length ? @"update" : @"insert", [adi containsString:@"<CALL:4>DUPE"] ? 0 : 1, key.length ? @"update" : @"insert"];
        dispatch_async(dispatch_get_main_queue(), ^{ done(adif::parseHrdlogReply(xml.UTF8String), nil); });
        return;
    }
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:kHrdlogNewEntry]];
    r.HTTPMethod = @"POST";
    [r setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];
    std::string body = adif::hrdlogBody(call.UTF8String, code.UTF8String, "ADIF Lint", adi.UTF8String ?: "", key.UTF8String ?: "");
    r.HTTPBody = [NSData dataWithBytes:body.data() length:body.size()];
    httpExchange(r, ^(NSInteger status, NSData *data, NSString *error) {
        if (error) done(adif::HrdlogReply(), [@"HRDLog.net: " stringByAppendingString:error]);
        else if (status != 200) done(adif::HrdlogReply(), [NSString stringWithFormat:T(@"HTTP %ld from HRDLog.net"), (long)status]);
        else done(adif::parseHrdlogReply(text(data).UTF8String ?: ""), nil);
    });
}

// ── HamQTH API v2 (adif::hamqthQsoJson) ──

static NSString *const kHamqthApi = @"https://www.hamqth.com/api/v2/";
static NSString *hamqthToken;  // kept for its hour, as HamQTH asks
static NSDate *hamqthTokenUntil;

// The problem's detail (RFC 7807 JSON), or "".
static NSString *problemDetail(NSData *body) {
    id obj = body.length ? [NSJSONSerialization JSONObjectWithData:body options:0 error:nil] : nil;
    id detail = [obj isKindOfClass:NSDictionary.class] ? obj[@"detail"] : nil;
    NSString *d = [detail isKindOfClass:NSString.class] ? detail : @"";
    return d.length > 300 ? [[d substringToIndex:300] stringByAppendingString:@"…"] : d;
}

static void hamqthLogin(NSString *agent, void (^done)(NSString *token, NSString *error)) {
    if (hamqthToken && [hamqthTokenUntil timeIntervalSinceNow] > 60) {
        done(hamqthToken, nil);
        return;
    }
    NSString *call = ADIFSavedAccount(ADIFSourceHamQTH), *password = savedSecret(ADIFSourceHamQTH);
    if (!call.length || !password.length) {
        done(nil, T(@"No HamQTH account yet. Add it in Settings."));
        return;
    }
    if (fakeNet()) {
        hamqthToken = @"fake";
        hamqthTokenUntil = [NSDate dateWithTimeIntervalSinceNow:3600];
        done(hamqthToken, nil);
        return;
    }
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[kHamqthApi stringByAppendingString:@"login"]]];
    r.HTTPMethod = @"POST";
    [r setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];
    r.HTTPBody = [NSJSONSerialization dataWithJSONObject:@{@"callsign" : call, @"password" : password} options:0 error:nil];
    httpExchangeHeaders(r, ^(NSInteger status, NSData *body, NSDictionary *headers, NSString *error) {
        if (error) {
            done(nil, [@"HamQTH: " stringByAppendingString:error]);
            return;
        }
        id obj = status == 200 && body ? [NSJSONSerialization JSONObjectWithData:body options:0 error:nil] : nil;
        id token = [obj isKindOfClass:NSDictionary.class] ? obj[@"token"] : nil, expires = token ? obj[@"expiresIn"] : nil;
        if ([token isKindOfClass:NSString.class] && [token length]) {
            hamqthToken = token;
            hamqthTokenUntil = [NSDate dateWithTimeIntervalSinceNow:[expires isKindOfClass:NSNumber.class] ? [expires doubleValue] : 3600];
            done(token, nil);
            return;
        }
        long long retry = 0;
        for (NSString *h in headers)
            if ([h caseInsensitiveCompare:@"Retry-After"] == NSOrderedSame) retry = [headers[h] longLongValue];
        done(nil, status == 401   ? T(@"HamQTH did not accept the callsign and password: check them in Settings.")
                  : status == 429 ? TF(@"HamQTH refuses sign-in for a while after wrong passwords: try again in {seconds} seconds.",
                                      @{@"seconds" : @(retry)})
                                  : [NSString stringWithFormat:T(@"HTTP %ld from HamQTH"), (long)status]);
    });
}

void ADIFHamqthSendQso(NSString *agent, NSString *json, BOOL replace, void (^done)(NSInteger status, NSString *detail, NSString *error)) {
    __block BOOL retried = NO;
    __block void (^attempt)(void);
    attempt = ^{
        hamqthLogin(agent, ^(NSString *token, NSString *error) {
            if (error) {
                done(0, nil, error);
                attempt = nil;
                return;
            }
            if (fakeNet()) {
                fakeUploadLog([NSString stringWithFormat:@"HAMQTH %@ %@", replace ? @"PUT" : @"POST", json]);
                NSInteger status = [json containsString:@"\"call\":\"DUPE\""] && !replace ? 409 : replace ? 200 : 201;
                dispatch_async(dispatch_get_main_queue(), ^{ done(status, status == 409 ? @"The QSO is in the log already." : @"", nil); });
                attempt = nil;
                return;
            }
            NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[kHamqthApi stringByAppendingString:@"log/qso"]]];
            r.HTTPMethod = replace ? @"PUT" : @"POST";
            [r setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
            [r setValue:@"application/json" forHTTPHeaderField:@"Accept"];
            [r setValue:agent forHTTPHeaderField:@"User-Agent"];
            [r setValue:[@"Bearer " stringByAppendingString:token] forHTTPHeaderField:@"Authorization"];
            r.HTTPBody = [json dataUsingEncoding:NSUTF8StringEncoding];
            httpExchange(r, ^(NSInteger status, NSData *body, NSString *err) {
                if (!err && status == 401 && !retried) {  // the token ran out: sign in again, once
                    retried = YES;
                    hamqthToken = nil;
                    // The block holds itself to try again; every way it ends sets attempt to nil, which lets it go.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-retain-cycles"
                    attempt();
#pragma clang diagnostic pop
                    return;
                }
                attempt = nil;
                done(status, problemDetail(body), err ? [@"HamQTH: " stringByAppendingString:err] : nil);
            });
        });
    };
    attempt();
}

static NSString *fakeWrlFile;  // test mode: the last file sent, for the import's counts
static int fakeWrlPolls;

static void wrlRequest(NSString *agent, NSString *method, NSString *path, NSData *json,
                       void (^done)(NSDictionary *data, long long retryAfter, NSString *error)) {
    NSString *key = savedSecret(ADIFSourceWRL);
    if (!key.length) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(nil, 0, T(@"No World Radio League API key yet. Add it in Settings.")); });
        return;
    }
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[kWrlApi stringByAppendingString:path]]];
    r.HTTPMethod = method;
    [r setValue:[@"Bearer " stringByAppendingString:key] forHTTPHeaderField:@"Authorization"];
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];
    [r setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    if (json) {
        [r setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
        r.HTTPBody = json;
    }
    httpExchangeHeaders(r, ^(NSInteger status, NSData *body, NSDictionary *headers, NSString *error) {
        long long retry = 0;
        for (NSString *h in headers)
            if ([h caseInsensitiveCompare:@"Retry-After"] == NSOrderedSame) retry = [headers[h] longLongValue];
        wrlReply(status, body, retry, error, done);
    });
}

void ADIFWrlStartImport(NSString *agent, void (^done)(const adif::WrlImport &imp, NSString *error)) {
    NSData *json = [NSJSONSerialization dataWithJSONObject:@{@"programId" : @"ADIF Lint"} options:0 error:nil];
    void (^handle)(NSDictionary *, long long, NSString *) = ^(NSDictionary *data, long long, NSString *error) {
        adif::WrlImport imp = data ? wrlImportFrom(data) : adif::WrlImport();
        if (!error && (imp.id.empty() || imp.uploadUrl.empty())) error = T(@"World Radio League gave no import or upload address.");
        done(imp, error);
    };
    if (fakeNet() && savedSecret(ADIFSourceWRL).length) {
        fakeUploadLog([@"WRL START " stringByAppendingString:[[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding]]);
        NSInteger status;
        NSData *body;
        long long retry;
        if (!fakeWrl(@"start", &status, &body, &retry)) {
            status = 201;
            body = [@"{\"data\":{\"id\":\"8d2f4b1a-3c5e-4f60-9a7b-1c2d3e4f5a6b\",\"status\":\"awaiting_upload\",\"upload\":{\"url\":"
                    @"\"https://storage.example.test/upload/api.adi?token=t\",\"method\":\"PUT\",\"maxBytes\":10485760}},\"meta\":null,\"error\":null}"
                dataUsingEncoding:NSUTF8StringEncoding];
        }
        fakeWrlPolls = 0;
        dispatch_async(dispatch_get_main_queue(), ^{ wrlReply(status, body, retry, nil, handle); });
        return;
    }
    wrlRequest(agent, @"POST", @"/v1/imports", json, handle);
}

static void wrlPut(NSString *agent, NSURL *url, NSData *file, int tries, void (^done)(NSString *error)) {
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:url];
    r.HTTPMethod = @"PUT";
    [r setValue:@"text/plain" forHTTPHeaderField:@"Content-Type"];  // and no API key: the address carries its own token
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];
    r.HTTPBody = file;
    httpExchange(r, ^(NSInteger status, NSData *, NSString *error) {
        if (!error && status >= 200 && status < 300) {
            done(nil);
            return;
        }
        NSString *why = error ?: [NSString stringWithFormat:T(@"HTTP %ld from %@"), (long)status, url.host];
        // "If a PUT fails part-way, send it again" (the API's createImport); not for a refusal.
        if (tries < 2 && !ADIFOffline() && (error || status >= 500))
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ wrlPut(agent, url, file, tries + 1, done); });
        else done(why);
    });
}

void ADIFWrlUploadFile(NSString *agent, NSString *url, NSString *adiFile, void (^done)(NSString *error)) {
    NSURL *u = [NSURL URLWithString:url];
    if (![u.scheme.lowercaseString isEqualToString:@"https"] || !u.host.length) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(T(@"World Radio League gave an upload address that isn't HTTPS, so nothing was sent.")); });
        return;
    }
    NSData *file = [adiFile dataUsingEncoding:NSUTF8StringEncoding];
    if (fakeNet()) {
        fakeUploadLog([NSString stringWithFormat:@"WRL PUT %@\n%@", url, adiFile]);
        fakeWrlFile = adiFile;
        dispatch_async(dispatch_get_main_queue(), ^{ done(nil); });
        return;
    }
    wrlPut(agent, u, file, 1, done);
}

void ADIFWrlImportStatus(NSString *agent, NSString *importId, void (^done)(const adif::WrlImport &imp, long long retryAfter, NSString *error)) {
    // An id is a UUID: nothing else goes into the path.
    NSCharacterSet *notUuid = [[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF-"] invertedSet];
    if (!importId.length || [importId rangeOfCharacterFromSet:notUuid].location != NSNotFound) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(adif::WrlImport(), 0, T(@"World Radio League gave an import id that isn't one.")); });
        return;
    }
    void (^handle)(NSDictionary *, long long, NSString *) = ^(NSDictionary *data, long long retryAfter, NSString *error) {
        done(data ? wrlImportFrom(data) : adif::WrlImport(), retryAfter, error);
    };
    if (fakeNet() && savedSecret(ADIFSourceWRL).length) {
        NSInteger status;
        NSData *body;
        long long retry;
        if (!fakeWrl(@"import", &status, &body, &retry)) {
            // Processing at first, then complete: the file's records, those with CALL DUPE already there.
            NSUInteger total = [fakeWrlFile componentsSeparatedByString:@"<EOR>"].count - 1;
            NSUInteger dupes = [fakeWrlFile componentsSeparatedByString:@"<CALL:4>DUPE"].count - 1;
            NSString *json = ++fakeWrlPolls < 2
                                 ? @"{\"data\":{\"id\":\"8d2f4b1a-3c5e-4f60-9a7b-1c2d3e4f5a6b\",\"status\":\"processing\",\"progress\":50,\"counts\":null},"
                                   @"\"meta\":null,\"error\":null}"
                                 : [NSString stringWithFormat:@"{\"data\":{\"id\":\"8d2f4b1a-3c5e-4f60-9a7b-1c2d3e4f5a6b\",\"status\":\"complete\","
                                                              @"\"progress\":100,\"recordCount\":%lu,\"counts\":{\"total\":%lu,\"imported\":%lu,"
                                                              @"\"duplicates\":%lu,\"failed\":0}},\"meta\":null,\"error\":null}",
                                                              (unsigned long)total, (unsigned long)total, (unsigned long)(total - dupes), (unsigned long)dupes];
            status = 200;
            retry = 0;
            body = [json dataUsingEncoding:NSUTF8StringEncoding];
        }
        dispatch_async(dispatch_get_main_queue(), ^{ wrlReply(status, body, retry, nil, handle); });
        return;
    }
    wrlRequest(agent, @"GET", [@"/v1/imports/" stringByAppendingString:importId], nil, handle);
}

// One FETCH page; then the next from the highest APP_QRZLOG_LOGID + 1, until a short page.
static void qrzFetchPage(NSString *agent, NSString *key, std::string between, long long after, NSMutableString *all, int pages,
                         void (^done)(NSString *adif, NSString *error)) {
    const int kMax = 250;
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:kQrzLogbookApi]];
    r.HTTPMethod = @"POST";
    [r setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];
    std::string body = adif::qrzFetchBody(key.UTF8String ?: "", after, kMax, between);
    r.HTTPBody = [NSData dataWithBytes:body.data() length:body.size()];
    httpExchange(r, ^(NSInteger status, NSData *data, NSString *error) {
        if (error || status != 200) {
            done(nil, error ?: [NSString stringWithFormat:T(@"HTTP %ld from QRZ.com"), (long)status]);
            return;
        }
        adif::QrzReply reply;
        std::string page;
        std::string raw = text(data).UTF8String ?: "";
        if (!adif::parseQrzFetch(raw, &reply, &page)) {
            done(nil, T(@"QRZ.com sent something unexpected"));
            return;
        }
        if (reply.result != "OK") {
            // No records match is not an error.
            if (reply.reason.find("no log entries") != std::string::npos || reply.count == "0") done(all, nil);
            else done(nil, [NSString stringWithFormat:T(@"QRZ.com: %s"), reply.reason.empty() ? tr("FETCH failed").c_str() : reply.reason.c_str()]);
            return;
        }
        [all appendString:@(page.c_str()) ?: @""];
        [all appendString:@"\n"];
        // The highest logid on this page, and how many records it held.
        adif::LintOptions opt;
        opt.buildModel = true;
        adif::LintResult lr = adif::lint(page, opt);
        long long highest = -1;
        size_t n = 0;
        for (const adif::ModelGroup &g : lr.model.groups) {
            if (g.header) continue;
            ++n;
            std::string id(adif::groupValue(page, lr.model, g, "APP_QRZLOG_LOGID"));
            if (!id.empty()) highest = std::max(highest, std::atoll(id.c_str()));
        }
        if ((int)n < kMax || highest < after || pages >= 200) {
            done(all, nil);
            return;
        }
        qrzFetchPage(agent, key, between, highest + 1, all, pages + 1, done);
    });
}

// QRZ.com Logbook FETCH (www.qrz.com/docs/logbook/QRZLogbookAPI.html, updated
// 2025-03-07): every record (STATUS:ALL is the default), or those BETWEEN two
// QSO dates, 250 at a time.
static void qrzDownload(NSString *agent, NSString *from, NSString *to, void (^done)(NSString *adif, NSString *error)) {
    if (fakeNet()) {
        NSString *body = fakeText(@"qrzlog/fetch.txt");
        dispatch_async(dispatch_get_main_queue(), ^{
            adif::QrzReply reply;
            std::string page;
            if (!body || !adif::parseQrzFetch(body.UTF8String, &reply, &page)) done(nil, T(@"QRZ.com sent something unexpected"));
            else done(@(page.c_str()), nil);
        });
        return;
    }
    NSString *label = ADIFAccountLabelFor(ADIFSourceQRZLogbook, yourCall());  // the logbook of Your Station's log
    NSString *key = label ? savedSecret(ADIFSourceQRZLogbook, label) : nil;
    if (!key.length) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(nil, T(@"No QRZ.com Logbook API key yet. Add it in Settings.")); });
        return;
    }
    std::string between;
    if (from.length == 8 && to.length == 8) {
        std::string f = from.UTF8String, t = to.UTF8String;
        between = f.substr(0, 4) + "-" + f.substr(4, 2) + "-" + f.substr(6) + "+" + t.substr(0, 4) + "-" + t.substr(4, 2) + "-" + t.substr(6);
    }
    qrzFetchPage(agent, key, between, 0, [NSMutableString string], 1, done);
}

// eQSL DownloadInBox (www.eqsl.cc/qslcard/DownloadInBox.txt, revised 2025-10-12):
// the eQSLs other stations sent you, optionally for QSO dates LimitDateLo to
// LimitDateHi (MM/DD/YYYY).
static void eqslDownload(NSString *agent, NSString *from, NSString *to, void (^done)(NSString *adif, NSString *error)) {
    if (fakeNet()) {
        NSString *adif = fakeText(@"eqsl/inbox.adi");
        dispatch_async(dispatch_get_main_queue(), ^{ done(adif, adif ? nil : @"no test InBox"); });
        return;
    }
    NSString *user = ADIFSavedAccount(ADIFSourceEQSL), *password = savedSecret(ADIFSourceEQSL);
    if (!user.length || !password.length) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(nil, T(@"No eQSL account yet. Add it in Settings.")); });
        return;
    }
    // DownloadInBox takes the login in the address (over HTTPS); that is how eQSL documents it.
    NSMutableString *address = [NSMutableString stringWithFormat:@"https://www.eQSL.cc/qslcard/DownloadInBox.cfm?UserName=%@&Password=%@",
                                                                 encode(user), encode(password)];
    if (from.length == 8 && to.length == 8) {
        auto us = ^(NSString *d) {  // YYYYMMDD -> MM/DD/YYYY
            return [NSString stringWithFormat:@"%@/%@/%@", [d substringWithRange:NSMakeRange(4, 2)], [d substringFromIndex:6],
                                              [d substringToIndex:4]];
        };
        [address appendFormat:@"&LimitDateLo=%@&LimitDateHi=%@", encode(us(from)), encode(us(to))];
    }
    NSURL *url = [NSURL URLWithString:address];
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:url];
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];
    httpExchange(r, ^(NSInteger status, NSData *data, NSString *error) {
        if (error || status != 200) {
            done(nil, error ?: [NSString stringWithFormat:T(@"HTTP %ld from eQSL"), (long)status]);
            return;
        }
        std::string problem;
        std::string link = adif::eqslInboxLink(text(data).UTF8String ?: "", &problem);
        if (link.empty()) {
            done(nil, [@"eQSL: " stringByAppendingString:@(problem.c_str())]);
            return;
        }
        NSURL *file = [NSURL URLWithString:@(link.c_str()) relativeToURL:url];
        if (!file || ![file.host.lowercaseString hasSuffix:@"eqsl.cc"]) {
            done(nil, T(@"eQSL linked to an unexpected place"));
            return;
        }
        NSMutableURLRequest *get = [NSMutableURLRequest requestWithURL:file.absoluteURL];
        [get setValue:agent forHTTPHeaderField:@"User-Agent"];
        httpExchange(get, ^(NSInteger st, NSData *adi, NSString *err) {
            if (err || st != 200) done(nil, err ?: [NSString stringWithFormat:T(@"HTTP %ld from eQSL"), (long)st]);
            else done(text(adi), nil);
        });
    });
}

static void eqslInfoDownload(NSString *agent, NSString *from, NSString *to, void (^done)(NSString *adif, NSString *error));
static void dxqsoDownload(NSString *agent, void (^done)(NSString *adif, NSString *error));

void ADIFDownloadSiteQsos(adif::ImportSite site, NSString *from, NSString *to, void (^done)(NSString *adif, NSString *error)) {
    NSString *agent = [NSString stringWithFormat:@"ADIFLint/%s", ADIFLINT_VERSION];
    switch (site) {
        case adif::ImportSite::LoTW: lotwDownload(from, to, done); return;
        case adif::ImportSite::QRZLogbook: qrzDownload(agent, from, to, done); return;
        case adif::ImportSite::EQSL: eqslDownload(agent, from, to, done); return;
        case adif::ImportSite::EqslInfo: eqslInfoDownload(agent, from, to, done); return;
        case adif::ImportSite::DxQSO: dxqsoDownload(agent, done); return;  // every page; Imports keeps the dates asked for
    }
}

void ADIFFetchWwffSpots(NSString *agent, void (^done)(NSArray<NSDictionary *> *spots, NSString *error)) {
    if (NSString *dir = fakeNet()) {
        NSData *d = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"wwff/spots.json"]];
        dispatch_async(dispatch_get_main_queue(), ^{
            NSString *error = nil;
            NSArray *spots = spotObjects(d, &error);
            done(spots, error);
        });
        return;
    }
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://spots.wwff.co/static/spots.json"]];
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];
    httpSend(r, ^(NSData *body, NSString *error) {
        if (error) {
            done(nil, error);
            return;
        }
        NSString *problem = nil;
        NSArray *spots = spotObjects(body, &problem);
        done(spots, problem ? T(@"WWFF sent something other than a list of spots") : nil);
    });
}

void ADIFFetchSpotholePrograms(NSString *agent, void (^done)(NSArray<NSDictionary *> *programs, NSString *error)) {
    auto parse = ^NSArray<NSDictionary *> *(NSData *d) {
        id json = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
        NSArray *list = [json isKindOfClass:NSDictionary.class] ? json[@"activities"] : nil;
        NSMutableArray *out = [NSMutableArray array];
        for (id a in [list isKindOfClass:NSArray.class] ? list : @[])
            if ([a isKindOfClass:NSDictionary.class]) [out addObject:a];
        return out.count ? out : nil;
    };
    if (NSString *dir = fakeNet()) {
        NSData *d = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"spothole/options.json"]];
        dispatch_async(dispatch_get_main_queue(), ^{
            NSArray *list = parse(d);
            done(list, list ? nil : @"no test Spothole options");
        });
        return;
    }
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://spothole.app/api/v3/options"]];
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];
    [r setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    httpSend(r, ^(NSData *body, NSString *error) {
        if (error) {
            done(nil, error);
            return;
        }
        NSArray *list = parse(body);
        done(list, list ? nil : T(@"Spothole sent something other than its list of programs"));
    });
}

void ADIFFetchSpotholeSpots(NSString *agent, NSString *programs, void (^done)(NSArray<NSDictionary *> *spots, NSString *error)) {
    if (NSString *dir = fakeNet()) {
        NSData *d = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"spothole/spots.json"]];
        dispatch_async(dispatch_get_main_queue(), ^{
            NSString *error = nil;
            NSArray *spots = spotObjects(d, &error);
            done(spots, error);
        });
        return;
    }
    NSURLComponents *c = [NSURLComponents componentsWithString:@"https://spothole.app/api/v3/spots"];
    c.queryItems = @[ [NSURLQueryItem queryItemWithName:@"activity" value:programs], [NSURLQueryItem queryItemWithName:@"allow_qrt" value:@"false"],
                      [NSURLQueryItem queryItemWithName:@"max_age" value:@"3600"] ];
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:c.URL];
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];
    [r setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    httpSend(r, ^(NSData *body, NSString *error) {
        if (error) {
            done(nil, error);
            return;
        }
        NSString *problem = nil;
        NSArray *spots = spotObjects(body, &problem);
        done(spots, problem ? T(@"Spothole sent something other than a list of spots") : nil);
    });
}

void ADIFFetchSpotholeMapSpots(NSString *agent, NSString *programs, long long receivedSince, long long maxAge,
                               void (^done)(NSArray<NSDictionary *> *spots, NSString *error)) {
    NSURLComponents *c = [NSURLComponents componentsWithString:@"https://spothole.app/api/v3/spots"];
    NSMutableArray *q = [NSMutableArray arrayWithArray:@[
        [NSURLQueryItem queryItemWithName:@"activity" value:programs], [NSURLQueryItem queryItemWithName:@"allow_qrt" value:@"false"],
        [NSURLQueryItem queryItemWithName:@"limit" value:@"1000"]
    ]];
    if (receivedSince > 0) [q addObject:[NSURLQueryItem queryItemWithName:@"received_since" value:@(receivedSince).stringValue]];
    else [q addObject:[NSURLQueryItem queryItemWithName:@"max_age" value:@(std::max<long long>(60, maxAge)).stringValue]];
    c.queryItems = q;
    if (NSString *dir = fakeNet()) {
        fakeUploadLog([@"SPOTHOLE " stringByAppendingString:c.URL.absoluteString]);
        NSData *d = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"spothole/map-spots.json"]];
        dispatch_async(dispatch_get_main_queue(), ^{
            NSString *error = nil;
            NSArray *spots = spotObjects(d, &error);
            done(spots, spots ? nil : T(@"Spothole sent something other than a list of spots"));
        });
        return;
    }
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:c.URL];
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];
    [r setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    httpSend(r, ^(NSData *body, NSString *error) {
        if (error) {
            done(nil, error);
            return;
        }
        NSString *problem = nil;
        NSArray *spots = spotObjects(body, &problem);
        done(spots, problem ? T(@"Spothole sent something other than a list of spots") : nil);
    });
}

void ADIFFetchPskReports(NSString *agent, NSString *url, void (^done)(NSData *xml, NSString *error)) {
    if (NSString *dir = fakeNet()) {
        fakeUploadLog([@"PSKREPORTER " stringByAppendingString:url]);
        NSData *d = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"pskreporter/query.xml"]];
        dispatch_async(dispatch_get_main_queue(), ^{ done(d, d ? nil : @"no test PSKReporter answer"); });
        return;
    }
    NSURL *u = [NSURL URLWithString:url];
    if (!u) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(nil, T(@"unexpected response")); });
        return;
    }
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:u];
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];
    httpSend(r, done);
}

void ADIFDownloadLotwUsers(NSString *agent, void (^done)(NSData *body, NSString *error)) {
    if (NSString *dir = fakeNet()) {
        NSData *d = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"lotw/lotw-user-activity.csv"]];
        dispatch_async(dispatch_get_main_queue(), ^{ done(d, d ? nil : @"no test LoTW user list"); });
        return;
    }
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://lotw.arrl.org/lotw-user-activity.csv"]];
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];
    httpSend(r, done);
}

void ADIFDownloadIotaGroups(NSString *agent, void (^done)(NSData *body, NSString *error)) {
    if (NSString *dir = fakeNet()) {
        NSData *d = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"iota/groups.json"]];
        dispatch_async(dispatch_get_main_queue(), ^{ done(d, d ? nil : @"no test IOTA group list"); });
        return;
    }
    NSURL *url = [NSURL URLWithString:@"https://www.iota-world.org/islands-on-the-air/downloads/download-file.html?path=groups.json"];
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:url];
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];
    httpSend(r, done);
}

void ADIFDownloadPotaParks(NSString *agent, void (^done)(NSData *body, NSString *error)) {
    if (NSString *dir = fakeNet()) {
        NSData *d = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"pota/all_parks_ext.csv"]];
        dispatch_async(dispatch_get_main_queue(), ^{ done(d, d ? nil : @"no test POTA park list"); });
        return;
    }
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://pota.app/all_parks_ext.csv"]];
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];
    httpSend(r, done);
}

// ── Country data ────────────────────────────────────────────────────────────

void ADIFDownloadCountryData(NSString *agent, void (^done)(NSString *ctyCsv, NSString *release, NSString *error)) {
    if (fakeNet()) {
        NSString *csv = fakeText(@"cty/cty.csv");
        dispatch_async(dispatch_get_main_queue(), ^{ done(csv, @"bigcty-test", csv ? nil : @"no test country file"); });
        return;
    }
    NSURL *list = [NSURL URLWithString:@"https://www.country-files.com/category/big-cty/"];
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:list];
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];
    httpExchange(r, ^(NSInteger status, NSData *data, NSString *error) {
        if (error || status != 200) {
            done(nil, nil, error ?: [NSString stringWithFormat:T(@"HTTP %ld from country-files.com"), (long)status]);
            return;
        }
        NSString *page = text(data);
        NSRegularExpression *re = [NSRegularExpression
            regularExpressionWithPattern:@"https://www\\.country-files\\.com/bigcty/download/[0-9]{4}/(bigcty-[0-9]{8})\\.zip"
                                 options:0
                                   error:nil];
        NSTextCheckingResult *m = [re firstMatchInString:page options:0 range:NSMakeRange(0, page.length)];
        if (!m) {
            done(nil, nil, T(@"no Big CTY release found on country-files.com"));
            return;
        }
        NSString *zipURL = [page substringWithRange:m.range], *release = [page substringWithRange:[m rangeAtIndex:1]];
        NSMutableURLRequest *get = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:zipURL]];
        [get setValue:agent forHTTPHeaderField:@"User-Agent"];
        httpExchange(get, ^(NSInteger st, NSData *zip, NSString *err) {
            if (err || st != 200 || zip.length < 100) {
                done(nil, nil, err ?: [NSString stringWithFormat:T(@"HTTP %ld downloading %@"), (long)st, release]);
                return;
            }
            // unzip -p prints one member to stdout: no files written outside our temporary copy.
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                NSString *tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"adiflint-%@.zip", NSUUID.UUID.UUIDString]];
                [zip writeToFile:tmp atomically:YES];
                NSTask *t = [[NSTask alloc] init];
                t.executableURL = [NSURL fileURLWithPath:@"/usr/bin/unzip"];
                t.arguments = @[ @"-p", tmp, @"cty.csv" ];
                NSPipe *out = [NSPipe pipe];
                t.standardOutput = out;
                t.standardError = [NSFileHandle fileHandleWithNullDevice];
                NSString *csv = nil;
                if ([t launchAndReturnError:nil]) {
                    NSData *d = [out.fileHandleForReading readDataToEndOfFile];
                    [t waitUntilExit];
                    if (t.terminationStatus == 0) csv = text(d);
                }
                [[NSFileManager defaultManager] removeItemAtPath:tmp error:nil];
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (csv.length) done(csv, release, nil);
                    else done(nil, nil, [NSString stringWithFormat:T(@"%@ had no cty.csv"), release]);
                });
            });
        });
    });
}

// ── The services added with the integration catalog: QRZCQ, ClubsOTA, eQSL.info, DxQSO, OpenHamClock, HRDLog.net On Air ──
// What each documents, with the page and the date it was read, is in adif_services.h (and adif_upload.h for HRDLog.net).

static NSString *const kQrzcqXml = @"https://ssl.qrzcq.com/xml";  // QRZCQ XML 1.04 (www.qrzcq.com/docs/api/xml/, read 2026-11-07): GET only
static NSString *const kClubsotaApi = @"https://clubsota.app/api/v1";
static NSString *const kEqslInfoApi = @"https://www.eqsl.info/api/v1";
static NSString *const kDxqsoApi = @"https://api.dxqso.net";
// The specification gives http://robot.hrdlog.net/OnAir.aspx; it is sent over HTTPS, as NewEntry.aspx is, so the upload
// code never travels in the clear.
static NSString *const kHrdlogOnAir = @"https://robot.hrdlog.net/OnAir.aspx";

static NSString *agentName() { return [NSString stringWithFormat:@"ADIFLint/%s", ADIFLINT_VERSION]; }

static const integrations::Integration *catalogEntry(const char *id) { return integrations::find(id); }

// An account's saved secret (the token or key), or nil; during Test Sign-In, the one typed.
static NSString *secretOf(const char *id, NSString *label = nil) {
    const integrations::Integration *in = catalogEntry(id);
    return in ? integrations::savedSecret(*in, label) : nil;
}

// The integration's first usable account's label (@"" for the unlabelled one), or nil.
static NSString *usableLabel(const char *id) {
    for (const adif::integrations::Account &a : integrations::config().accounts)
        if (a.integration == id && integrations::usable(a)) return ADIFString(a.label);
    return nil;
}

static NSMutableURLRequest *jsonRequest(NSString *url, NSString *method, NSString *bearer) {
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:url]];
    r.HTTPMethod = method;
    [r setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    [r setValue:agentName() forHTTPHeaderField:@"User-Agent"];
    if (bearer.length) [r setValue:[@"Bearer " stringByAppendingString:bearer] forHTTPHeaderField:@"Authorization"];
    return r;
}

// Test mode: the fixture's text, else `fallback`, answered as HTTP `status`.
static void fakeReply(NSString *fixture, NSString *fallback, NSInteger status, void (^done)(NSInteger status, NSData *body, NSString *error)) {
    NSString *t = fixture.length ? fakeText(fixture) : nil;
    NSData *body = [(t ?: fallback) dataUsingEncoding:NSUTF8StringEncoding];
    dispatch_async(dispatch_get_main_queue(), ^{ done(status, body, nil); });
}

// QRZCQ: sign in (GET ?username=&password=&agent=); the session key is Session/Key, a refusal Session/Error.
static void testQrzcq(NSString *label, void (^done)(BOOL ok, NSString *message)) {
    const integrations::Integration *in = catalogEntry("qrzcq");
    NSString *user = in ? integrations::savedUser(*in, label) : nil, *pass = secretOf("qrzcq", label);
    void (^handle)(NSData *, NSString *) = ^(NSData *body, NSString *error) {
        if (error) {
            done(NO, [@"QRZCQ: " stringByAppendingString:error]);
            return;
        }
        NSXMLElement *session = child(parseRoot(body), @"Session");
        NSString *key = [child(session, @"Key") stringValue], *err = [child(session, @"Error") stringValue], *sub = [child(session, @"SubExp") stringValue];
        if (key.length) done(YES, sub.length ? TF(@"Signed in. QRZCQ subscription until {date}.", @{@"date" : sub}) : T(@"Signed in."));
        else done(NO, TF(@"QRZCQ: {why}", @{@"why" : err.length ? err : T(@"no session")}));
    };
    if (fakeNet()) {
        NSString *xml = fakeText(@"qrzcq/login.xml")
                            ?: @"<QRZCQDatabase version=\"1.04\" xmlns=\"http://qrzcq.com\"><Session><Key>fake</Key><SubExp>Thu Jan 1 00:00:00 2099</SubExp>"
                               @"</Session></QRZCQDatabase>";
        dispatch_async(dispatch_get_main_queue(), ^{ handle([xml dataUsingEncoding:NSUTF8StringEncoding], nil); });
        return;
    }
    httpGet([NSURL URLWithString:[NSString stringWithFormat:@"%@?username=%@&password=%@&agent=%@", kQrzcqXml, encode(user ?: @""), encode(pass ?: @""),
                                                            encode(agentName())]],
            handle);
}

// ClubsOTA: GET /me, which needs the token's profile:read scope.
static void testClubsota(NSString *label, void (^done)(BOOL ok, NSString *message)) {
    void (^handle)(NSInteger, NSData *, NSString *) = ^(NSInteger status, NSData *body, NSString *error) {
        if (error) {
            done(NO, [@"ClubsOTA: " stringByAppendingString:error]);
            return;
        }
        adif::services::ClubsotaReply r = adif::services::parseClubsotaReply(text(body).UTF8String ?: "");
        if (status == 200 && r.ok)
            done(YES, r.callsign.empty() ? T(@"ClubsOTA accepted the token.") : TF(@"ClubsOTA accepted the token ({call}).", @{@"call" : ADIFString(r.callsign)}));
        else if (status == 401) done(NO, T(@"ClubsOTA didn't accept the token: it is wrong, expired or revoked."));
        else if (status == 403)
            done(NO, T(@"ClubsOTA accepted the token, but it lacks the profile:read scope Test Sign-In uses. Make one with profile:read and spots:write."));
        else done(NO, TF(@"ClubsOTA: {why}", @{@"why" : r.error.empty() ? [NSString stringWithFormat:@"HTTP %ld", (long)status] : ADIFString(r.error)}));
    };
    if (fakeNet()) return fakeReply(@"clubsota/me.json", @"{\"ok\":true,\"data\":{\"callsign\":\"TEST\"},\"meta\":{}}", 200, handle);
    httpExchange(jsonRequest([kClubsotaApi stringByAppendingString:@"/me"], @"GET", secretOf("clubsota", label)), handle);
}

// eQSL.info: GET /me (profile:read).
static void testEqslInfo(NSString *label, void (^done)(BOOL ok, NSString *message)) {
    void (^handle)(NSInteger, NSData *, NSString *) = ^(NSInteger status, NSData *body, NSString *error) {
        if (error) {
            done(NO, [@"eQSL.info: " stringByAppendingString:error]);
            return;
        }
        adif::services::EqslInfoReply r = adif::services::parseEqslInfoReply(text(body).UTF8String ?: "");
        if (status == 200 && r.ok)
            done(YES, r.callsign.empty() ? T(@"eQSL.info accepted the key.") : TF(@"eQSL.info accepted the key ({call}).", @{@"call" : ADIFString(r.callsign)}));
        else if (status == 401) done(NO, T(@"eQSL.info didn't accept the key: it is wrong or revoked."));
        else if (status == 403) done(NO, T(@"eQSL.info accepted the key, but it lacks the profile:read scope Test Sign-In uses."));
        else if (status == 429) done(NO, T(@"eQSL.info: too many requests (it takes 120 a minute). Try again in a minute."));
        else done(NO, TF(@"eQSL.info: {why}", @{@"why" : r.message.empty() ? [NSString stringWithFormat:@"HTTP %ld", (long)status] : ADIFString(r.message)}));
    };
    if (fakeNet()) return fakeReply(@"eqslinfo/me.json", @"{\"data\":{\"callsign\":\"TEST\"},\"error\":null,\"meta\":{}}", 200, handle);
    httpExchange(jsonRequest([kEqslInfoApi stringByAppendingString:@"/me"], @"GET", secretOf("eqsl-info", label)), handle);
}

// DxQSO: GET /logbook/station/station_info/ with the vendor token and the station token.
static void testDxqso(NSString *label, void (^done)(BOOL ok, NSString *message)) {
    NSString *vendorLabel = usableLabel("dxqso-vendor");
    NSString *vendor = vendorLabel ? secretOf("dxqso-vendor", vendorLabel.length ? vendorLabel : nil) : nil;
    if (!vendor.length) {
        dispatch_async(dispatch_get_main_queue(), ^{
            done(NO, T(@"Add the DxQSO vendor token first (Add… > DxQSO vendor token): DxQSO needs it with your station token."));
        });
        return;
    }
    void (^handle)(NSInteger, NSData *, NSString *) = ^(NSInteger status, NSData *body, NSString *error) {
        if (error) done(NO, [@"DxQSO: " stringByAppendingString:error]);
        else if (status == 200) done(YES, T(@"DxQSO accepted the vendor and station tokens."));
        else if (status == 401 || status == 403)
            done(NO, TF(@"DxQSO refused the tokens (HTTP {n}): check your station token, and the vendor token DxQSO gave you.", @{@"n" : @(status)}));
        else done(NO, TF(@"DxQSO: {why}", @{@"why" : ADIFString(adif::services::parseDxqsoReply(text(body).UTF8String ?: "", (long)status).message)}));
    };
    if (fakeNet()) return fakeReply(@"dxqso/station_info.json", @"{}", 200, handle);
    NSMutableURLRequest *r = jsonRequest([kDxqsoApi stringByAppendingString:@"/logbook/station/station_info/"], @"GET", vendor);
    [r setValue:[@"Bearer " stringByAppendingString:secretOf("dxqso", label) ?: @""] forHTTPHeaderField:@"dxqso-station-token"];
    httpExchange(r, handle);
}

// OpenHamClock: the address the account names, without a trailing slash; nil when it isn't an http(s) address.
static NSString *openHamClockBase(NSString *address) {
    NSString *a = [address stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    while ([a hasSuffix:@"/"]) a = [a substringToIndex:a.length - 1];
    NSURL *url = [NSURL URLWithString:a];
    return ([url.scheme isEqualToString:@"http"] || [url.scheme isEqualToString:@"https"]) && url.host.length ? a : nil;
}

// OpenHamClock: GET /api/version, which answers without a key; a write key is checked by the first QSO sent.
static void testOpenHamClock(NSString *label, void (^done)(BOOL ok, NSString *message)) {
    const integrations::Integration *in = catalogEntry("openhamclock");
    NSString *address = in ? integrations::savedUser(*in, label) : nil;
    if (fakeNet()) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(YES, T(@"OpenHamClock answered (test data).")); });
        return;
    }
    NSString *base = openHamClockBase(address);
    if (!base) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(NO, T(@"Enter OpenHamClock's address, such as http://localhost:3000.")); });
        return;
    }
    httpExchange(jsonRequest([base stringByAppendingString:@"/api/version"], @"GET", nil), ^(NSInteger status, NSData *body, NSString *error) {
        if (error) done(NO, TF(@"OpenHamClock didn't answer at {address}: {why}", @{@"address" : base, @"why" : error}));
        else if (status != 200) done(NO, TF(@"OpenHamClock at {address}: HTTP {n}", @{@"address" : base, @"n" : @(status)}));
        else done(YES, TF(@"OpenHamClock answered at {address}. Whether it takes the write key shows when the first QSO goes to it.", @{@"address" : base}));
    });
}

void ADIFHrdlogOnAir(NSString *agent, long long hz, NSString *mode, NSString *radio, NSString *station, void (^done)(BOOL ok, NSString *message)) {
    NSString *call = ADIFSavedAccount(ADIFSourceHRDLog), *code = savedSecret(ADIFSourceHRDLog);
    if (!call.length || !code.length || !ADIFHasSecret(ADIFSourceHRDLog)) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(NO, T(@"No HRDLog.net callsign and upload code yet. Add them in Settings.")); });
        return;
    }
    std::string body = adif::hrdlogOnAirBody(call.UTF8String, code.UTF8String, "ADIF Lint", hz, mode.UTF8String ?: "", radio.UTF8String ?: "",
                                             station.UTF8String ?: "");
    void (^handle)(NSString *) = ^(NSString *xml) {
        adif::HrdlogReply r = adif::parseHrdlogOnAirReply(xml.UTF8String ?: "");
        if (r.ok) done(YES, nil);
        else if (r.unknownUser) done(NO, T(@"HRDLog.net didn't accept the callsign and upload code."));
        else done(NO, ADIFString(r.message));
    };
    if (fakeNet()) {
        // The upload code is never written to the log.
        fakeUploadLog([NSString stringWithFormat:@"HRDLOG ONAIR %@ %lld %@ %@%@", call, hz, mode, radio, station.length ? [@" " stringByAppendingString:station] : @""]);
        dispatch_async(dispatch_get_main_queue(), ^{ handle(@"<HrdLog xmlns=\"http://xml.hrdlog.com\"><OnAir><insert>OK</insert></OnAir></HrdLog>"); });
        return;
    }
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:kHrdlogOnAir]];
    r.HTTPMethod = @"POST";
    [r setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];
    r.HTTPBody = [NSData dataWithBytes:body.data() length:body.size()];
    httpExchange(r, ^(NSInteger status, NSData *data, NSString *error) {
        if (error) done(NO, [@"HRDLog.net: " stringByAppendingString:error]);
        else if (status != 200) done(NO, [NSString stringWithFormat:T(@"HTTP %ld from HRDLog.net"), (long)status]);
        else handle(text(data));
    });
}

void ADIFClubsotaSpot(NSString *agent, NSString *json, void (^done)(BOOL ok, NSString *message)) {
    NSString *label = usableLabel("clubsota");
    NSString *token = label ? secretOf("clubsota", label.length ? label : nil) : nil;
    if (!token.length) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(NO, T(@"No ClubsOTA token yet. Add it in Settings.")); });
        return;
    }
    void (^handle)(NSInteger, NSData *, NSString *) = ^(NSInteger status, NSData *body, NSString *error) {
        adif::services::ClubsotaReply r = adif::services::parseClubsotaReply(text(body).UTF8String ?: "");
        if (error) done(NO, error);
        else if (status >= 200 && status < 300 && r.ok) done(YES, nil);
        else if (status == 401) done(NO, T(@"ClubsOTA didn't accept the token: it is wrong, expired or revoked."));
        else if (status == 403) done(NO, T(@"the token lacks the spots:write scope"));
        else done(NO, r.error.empty() ? [NSString stringWithFormat:@"HTTP %ld", (long)status] : ADIFString(r.error));
    };
    if (fakeNet()) {
        fakeUploadLog([@"CLUBSOTA SPOT " stringByAppendingString:json]);
        return fakeReply(@"clubsota/spot.json", @"{\"ok\":true,\"data\":{},\"meta\":{}}", 201, handle);
    }
    NSMutableURLRequest *r = jsonRequest([kClubsotaApi stringByAppendingString:@"/spots"], @"POST", token);
    [r setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];
    r.HTTPBody = [json dataUsingEncoding:NSUTF8StringEncoding];
    httpExchange(r, handle);
}

void ADIFOpenHamClockQso(NSString *agent, NSString *json, void (^done)(BOOL ok, NSString *message)) {
    const integrations::Integration *in = catalogEntry("openhamclock");
    NSString *label = usableLabel("openhamclock");
    NSString *store = label.length ? label : nil;
    NSString *address = in && label ? integrations::savedUser(*in, store) : nil, *key = label ? secretOf("openhamclock", store) : nil;
    if (!address.length) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(NO, T(@"No OpenHamClock address yet. Add it in Settings.")); });
        return;
    }
    void (^handle)(NSInteger, NSData *, NSString *) = ^(NSInteger status, NSData *body, NSString *error) {
        adif::services::OpenHamClockReply r = adif::services::parseOpenHamClockReply(text(body).UTF8String ?: "", (long)status);
        if (error) done(NO, error);
        else if (r.ok && r.accepted > 0) done(YES, nil);
        else done(NO, ADIFString(r.message.empty() ? std::string("it rejected the QSO") : r.message));
    };
    if (fakeNet()) {
        fakeUploadLog([@"OPENHAMCLOCK QSO " stringByAppendingString:json]);
        return fakeReply(@"openhamclock/qso-layer.json", @"{\"ok\":true,\"accepted\":1,\"rejected\":0,\"stored\":1}", 200, handle);
    }
    NSString *base = openHamClockBase(address);
    if (!base) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(NO, T(@"its address isn't an http or https address")); });
        return;
    }
    NSMutableURLRequest *r = jsonRequest([base stringByAppendingString:@"/api/qso-layer"], @"POST", key);
    [r setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];
    r.HTTPBody = [json dataUsingEncoding:NSUTF8StringEncoding];
    httpExchange(r, handle);
}

// ── Wavelog: a server the user runs (adif_services.h) ──

// The account's address without a trailing slash or /index.php; nil when it isn't an http(s) address.
static NSString *wavelogBase(NSString *address) {
    NSString *a = openHamClockBase(address);
    while ([a.lowercaseString hasSuffix:@"/index.php"]) a = openHamClockBase([a substringToIndex:a.length - 10]);
    return a;
}

static void testWavelog(NSString *label, void (^done)(BOOL ok, NSString *message)) {
    const integrations::Integration *in = catalogEntry("wavelog");
    NSString *address = in ? integrations::savedUser(*in, label) : nil, *key = secretOf("wavelog", label);
    NSString *base = fakeNet() ? @"http://wavelog.test" : wavelogBase(address);  // test mode: the store's TEST stands in
    if (!base) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(NO, T(@"Enter your Wavelog's address, such as https://log.example.org.")); });
        return;
    }
    if (!key.length) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(NO, T(@"Enter an API key from your Wavelog (its API page).")); });
        return;
    }
    void (^handle)(NSInteger, NSData *, NSString *) = ^(NSInteger status, NSData *body, NSString *error) {
        bool valid = false;
        std::string rights, message;
        if (error) done(NO, TF(@"Wavelog didn't answer at {address}: {why}", @{@"address" : base, @"why" : error}));
        else if (!adif::services::parseWavelogAuth(text(body).UTF8String ?: "", &valid, &rights, &message))
            done(NO, TF(@"{address} answered, but not as Wavelog does (HTTP {n}): check the address.", @{@"address" : base, @"n" : @(status)}));
        else if (!valid) done(NO, TF(@"Wavelog didn't accept the key: {why}", @{@"why" : ADIFString(message.empty() ? std::string("not found or disabled") : message)}));
        else if (rights != "rw") done(NO, T(@"Wavelog accepted the key, but it is read-only: uploading needs a read-write key."));
        else done(YES, T(@"Wavelog accepted the key; it can add QSOs."));
    };
    if (fakeNet())
        return fakeReply(@"wavelog/auth.xml", @"<auth><status>Valid</status><rights>rw</rights></auth>", 200, handle);
    NSString *url = [NSString stringWithFormat:@"%@/index.php/api/auth/%@", base, encode(key)];
    NSMutableURLRequest *r = jsonRequest(url, @"GET", nil);
    [r setValue:@"text/xml, application/json" forHTTPHeaderField:@"Accept"];
    httpExchange(r, handle);
}

void ADIFWavelogStations(NSString *agent, void (^done)(NSArray<NSDictionary *> *stations, NSString *error)) {
    NSString *label = usableLabel("wavelog");
    const integrations::Integration *in = catalogEntry("wavelog");
    NSString *store = label.length ? label : nil;
    NSString *base = in && label ? wavelogBase(integrations::savedUser(*in, store)) : nil, *key = label ? secretOf("wavelog", store) : nil;
    auto parse = ^NSArray<NSDictionary *> *(NSData *d) {
        id json = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
        NSMutableArray *out = [NSMutableArray array];
        for (id s in [json isKindOfClass:NSArray.class] ? json : @[])
            if ([s isKindOfClass:NSDictionary.class] && s[@"station_id"]) [out addObject:s];
        return out;
    };
    if (!label || !key.length || (!base && !fakeNet())) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(nil, T(@"No Wavelog server and API key yet. Add them in Settings.")); });
        return;
    }
    if (fakeNet()) {
        NSString *t = fakeText(@"wavelog/station_info.json")
                          ?: @"[{\"station_id\":\"1\",\"station_profile_name\":\"Home\",\"station_callsign\":\"TEST\",\"station_active\":\"1\"},"
                             @"{\"station_id\":\"2\",\"station_profile_name\":\"Portable\",\"station_callsign\":\"TEST/P\",\"station_active\":null}]";
        NSArray *list = parse([t dataUsingEncoding:NSUTF8StringEncoding]);
        dispatch_async(dispatch_get_main_queue(), ^{ done(list, nil); });
        return;
    }
    NSMutableURLRequest *r = jsonRequest([NSString stringWithFormat:@"%@/index.php/api/station_info/%@", base, encode(key)], @"GET", nil);
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];
    httpExchange(r, ^(NSInteger status, NSData *body, NSString *error) {
        if (error) done(nil, TF(@"Wavelog didn't answer at {address}: {why}", @{@"address" : base, @"why" : error}));
        else if (status == 401) done(nil, T(@"Wavelog didn't accept the API key."));
        else if (status != 200) done(nil, TF(@"Wavelog: HTTP {n}", @{@"n" : @(status)}));
        else done(parse(body), nil);
    });
}

void ADIFWavelogQso(NSString *agent, NSString *stationId, NSString *adifRecord, void (^done)(NSInteger status, NSString *reply, NSString *error)) {
    NSString *label = usableLabel("wavelog");
    const integrations::Integration *in = catalogEntry("wavelog");
    NSString *store = label.length ? label : nil;
    NSString *base = in && label ? wavelogBase(integrations::savedUser(*in, store)) : nil, *key = label ? secretOf("wavelog", store) : nil;
    if (!label || !key.length || (!base && !fakeNet())) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(0, nil, T(@"No Wavelog server and API key yet. Add them in Settings.")); });
        return;
    }
    if (fakeNet()) {
        fakeUploadLog([NSString stringWithFormat:@"WAVELOG QSO station=%@ %@", stationId, adifRecord]);  // the key is never logged
        bool dupe = [adifRecord containsString:@"<CALL:4>DUPE"];
        NSString *reply = dupe ? @"{\"status\":\"abort\",\"type\":\"adif\",\"string\":\"\",\"adif_count\":1,\"adif_errors\":1,"
                                 @"\"messages\":[\"Date/Time: 2026-10-06 22:50 Callsign: DUPE Band: 20m Duplicate for DUPE<br>\"]}"
                               : @"{\"status\":\"created\",\"type\":\"adif\",\"string\":\"\",\"adif_count\":1,\"adif_errors\":0,\"messages\":[]}";
        dispatch_async(dispatch_get_main_queue(), ^{ done(dupe ? 400 : 201, reply, nil); });
        return;
    }
    std::string json = adif::services::wavelogQsoJson(key.UTF8String, stationId.UTF8String ?: "", adifRecord.UTF8String ?: "");
    NSMutableURLRequest *r = jsonRequest([base stringByAppendingString:@"/index.php/api/qso"], @"POST", nil);
    [r setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];
    r.HTTPBody = [NSData dataWithBytes:json.data() length:json.size()];
    httpExchange(r, ^(NSInteger status, NSData *body, NSString *error) { done(status, text(body), error); });
}

// ── Uploads and downloads ──

// The saved secret of an integration's first usable account, or nil.
static NSString *usableSecret(const char *id) {
    NSString *label = usableLabel(id);
    return label ? secretOf(id, label.length ? label : nil) : nil;
}

NSString *ADIFIntegrationAccount(const char *integrationId) {
    const integrations::Integration *in = catalogEntry(integrationId);
    NSString *label = usableLabel(integrationId);
    return in && label ? integrations::savedUser(*in, label.length ? label : nil) : nil;
}

static size_t recordsIn(NSString *adif) {
    size_t n = 0;
    for (NSRange r = NSMakeRange(0, adif.length);;) {
        NSRange f = [adif rangeOfString:@"<eor>" options:NSCaseInsensitiveSearch range:r];
        if (f.location == NSNotFound) return n;
        ++n;
        r = NSMakeRange(NSMaxRange(f), adif.length - NSMaxRange(f));
    }
}

void ADIFEqslInfoImport(NSString *agent, NSString *adif, void (^done)(NSInteger status, NSString *reply, NSString *error)) {
    NSString *key = usableSecret("eqsl-info");
    if (!key.length) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(0, nil, T(@"No eQSL.info API key yet. Add it in Settings.")); });
        return;
    }
    if (fakeNet()) {
        fakeUploadLog([@"EQSLINFO IMPORT " stringByAppendingString:adif]);
        size_t n = recordsIn(adif), dupes = [adif containsString:@"<CALL:4>DUPE"] ? 1 : 0;
        NSString *reply = [NSString stringWithFormat:@"{\"data\":{\"parsed\":%zu,\"imported\":%zu,\"skipped_duplicates\":%zu,\"invalid\":0},"
                                                     @"\"error\":null,\"meta\":{}}",
                                                     n, n - dupes, dupes];
        dispatch_async(dispatch_get_main_queue(), ^{ done(200, reply, nil); });
        return;
    }
    NSMutableURLRequest *r = jsonRequest([kEqslInfoApi stringByAppendingString:@"/adif/import?mode=skip"], @"POST", key);
    [r setValue:@"text/plain; charset=utf-8" forHTTPHeaderField:@"Content-Type"];
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];
    r.HTTPBody = [adif dataUsingEncoding:NSUTF8StringEncoding];
    httpExchange(r, ^(NSInteger status, NSData *body, NSString *error) { done(status, text(body), error); });
}

void ADIFClubsotaLog(NSString *agent, NSString *json, void (^done)(NSInteger status, NSString *reply, NSString *error)) {
    NSString *token = usableSecret("clubsota");
    if (!token.length) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(0, nil, T(@"No ClubsOTA token yet. Add it in Settings.")); });
        return;
    }
    if (fakeNet()) {
        fakeUploadLog([@"CLUBSOTA LOG " stringByAppendingString:json]);
        NSString *reply = fakeText(@"clubsota/log.json")
                              ?: @"{\"ok\":true,\"data\":{\"id\":101,\"mutable_until\":\"2026-12-07T00:00:00Z\",\"parse_errors\":[]},\"meta\":{}}";
        dispatch_async(dispatch_get_main_queue(), ^{ done(201, reply, nil); });
        return;
    }
    NSMutableURLRequest *r = jsonRequest([kClubsotaApi stringByAppendingString:@"/logs"], @"POST", token);
    [r setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];
    r.HTTPBody = [json dataUsingEncoding:NSUTF8StringEncoding];
    httpExchange(r, ^(NSInteger status, NSData *body, NSString *error) { done(status, text(body), error); });
}

// eQSL.info: your QSOs as ADIF (GET /adif/export, qso:read), from one QSO date to another (YYYY-MM-DD), or all of them.
static void eqslInfoDownload(NSString *agent, NSString *from, NSString *to, void (^done)(NSString *adif, NSString *error)) {
    NSString *key = usableSecret("eqsl-info");
    if (!key.length) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(nil, T(@"No eQSL.info API key yet. Add it in Settings.")); });
        return;
    }
    auto dashed = ^(NSString *d) {  // YYYYMMDD -> YYYY-MM-DD
        return [NSString stringWithFormat:@"%@-%@-%@", [d substringToIndex:4], [d substringWithRange:NSMakeRange(4, 2)], [d substringFromIndex:6]];
    };
    bool range = from.length == 8 && to.length == 8;
    if (fakeNet()) {
        fakeUploadLog(range ? [NSString stringWithFormat:@"EQSLINFO EXPORT since=%@ until=%@", dashed(from), dashed(to)] : @"EQSLINFO EXPORT all");
        NSString *adif = fakeText(@"eqslinfo/export.adi");
        dispatch_async(dispatch_get_main_queue(), ^{ done(adif, adif ? nil : @"no test export"); });
        return;
    }
    NSString *url = [kEqslInfoApi stringByAppendingString:@"/adif/export"];
    if (range) url = [url stringByAppendingFormat:@"?since=%@&until=%@", dashed(from), dashed(to)];
    NSMutableURLRequest *r = jsonRequest(url, @"GET", key);
    [r setValue:@"text/plain, application/json" forHTTPHeaderField:@"Accept"];  // the file, or a JSON error
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];
    httpExchange(r, ^(NSInteger status, NSData *body, NSString *error) {
        if (error) {
            done(nil, [@"eQSL.info: " stringByAppendingString:error]);
            return;
        }
        if (status == 200) {
            done(text(body), nil);
            return;
        }
        adif::services::EqslInfoReply e = adif::services::parseEqslInfoReply(text(body).UTF8String ?: "");
        NSString *why = status == 401   ? T(@"it didn't accept the key")
                        : status == 403 ? T(@"the key lacks the qso:read scope")
                        : status == 429 ? T(@"too many requests (it takes 120 a minute); try again in a minute")
                        : !e.message.empty() && e.message != "not an eQSL.info reply" ? ADIFString(e.message)
                                                                                       : [NSString stringWithFormat:@"HTTP %ld", (long)status];
        done(nil, TF(@"eQSL.info: {why}", @{@"why" : why}));
    });
}

// ── DxQSO: the vendor token (the program's) and the station token (yours) on every request ──

// A request to DxQSO with both tokens; nil, with `why`, when one is missing.
static NSMutableURLRequest *dxqsoRequest(NSString *path, NSString *method, NSString **why) {
    NSString *vendor = usableSecret("dxqso-vendor"), *station = usableSecret("dxqso");
    if (!station.length) {
        *why = T(@"No DxQSO station token yet. Add it in Settings.");
        return nil;
    }
    if (!vendor.length) {
        *why = T(@"DxQSO needs its vendor token as well: add it in Settings (Add… > DxQSO vendor token).");
        return nil;
    }
    NSMutableURLRequest *r = jsonRequest([kDxqsoApi stringByAppendingString:path], method, vendor);
    [r setValue:[@"Bearer " stringByAppendingString:station] forHTTPHeaderField:@"dxqso-station-token"];
    return r;
}

void ADIFDxqsoUpload(NSString *agent, NSString *adif, void (^done)(NSInteger status, NSString *reply, NSString *error)) {
    NSString *why = nil;
    NSMutableURLRequest *r = fakeNet() ? nil : dxqsoRequest(@"/upload", @"POST", &why);
    if (!fakeNet() && !r) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(0, nil, why); });
        return;
    }
    if (fakeNet()) {
        if (!usableSecret("dxqso").length || !usableSecret("dxqso-vendor").length) {
            dispatch_async(dispatch_get_main_queue(), ^{ done(0, nil, T(@"DxQSO needs its vendor token as well: add it in Settings (Add… > DxQSO vendor token).")); });
            return;
        }
        fakeUploadLog([@"DXQSO UPLOAD " stringByAppendingString:adif]);
        // As the demo's reply: a result for each QSO; CALL DUPE is one DxQSO had (updated).
        std::string text = ADIFStd(adif);
        adif::LintOptions o;
        o.buildModel = true;
        adif::LintResult lr = adif::lint(text, o);
        std::string results;
        size_t inserted = 0, updated = 0;
        for (const adif::Record &rec : adif::records(text, lr.model)) {
            bool dupe = rec.get("CALL") == "DUPE";
            (dupe ? updated : inserted)++;
            results += std::string(results.empty() ? "" : ",") + "{\"action\":\"" + (dupe ? "updated" : "inserted") + "\",\"qso_id\":" +
                       std::to_string(5000 + inserted + updated) + ",\"call\":" + adif::jsonQuote(rec.get("CALL")) + ",\"qso_date\":" +
                       adif::jsonQuote(rec.get("QSO_DATE")) + ",\"time_on\":" + adif::jsonQuote(rec.get("TIME_ON")) + ",\"band\":" +
                       adif::jsonQuote(rec.get("BAND")) + "}";
        }
        NSString *reply = [NSString stringWithFormat:@"{\"message\":\"QSOs processed\",\"inserted\":%zu,\"updated\":%zu,\"rejected\":0,\"results\":[%s]}",
                                                     inserted, updated, results.c_str()];
        dispatch_async(dispatch_get_main_queue(), ^{ done(200, reply, nil); });
        return;
    }
    [r setValue:@"text/plain; charset=utf-8" forHTTPHeaderField:@"Content-Type"];
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];
    r.HTTPBody = [adif dataUsingEncoding:NSUTF8StringEncoding];
    httpExchange(r, ^(NSInteger status, NSData *body, NSString *error) { done(status, text(body), error); });
}

// Your DxQSO log as ADIF: GET /logbook/download?format=adif, a page at a time, each page's X-Next-Token sent back for
// the next until none comes (or it repeats). Test mode: dxqso/download-1.adi, -2.adi... while they exist.
struct DxqsoPaging {
    NSString *agent = nil;
    std::string all;
    std::set<std::string> seen;
    void (^done)(NSString *adif, NSString *error) = nil;
};

static void dxqsoPage(std::shared_ptr<DxqsoPaging> st, NSString *token, int n) {
    constexpr int kMaxPages = 2000;  // far beyond any log: a loop that never ends stops here
    NSString *missing = T(@"DxQSO needs its vendor token as well: add it in Settings (Add… > DxQSO vendor token).");
    if (fakeNet()) {
        if (!usableSecret("dxqso").length || !usableSecret("dxqso-vendor").length) {
            dispatch_async(dispatch_get_main_queue(), ^{ st->done(nil, missing); });
            return;
        }
        fakeUploadLog([NSString stringWithFormat:@"DXQSO DOWNLOAD page %d%@", n + 1, token.length ? [@" token " stringByAppendingString:token] : @""]);
        NSString *t = fakeText([NSString stringWithFormat:@"dxqso/download-%d.adi", n + 1]);
        NSString *next = fakeText([NSString stringWithFormat:@"dxqso/download-%d.adi", n + 2]) ? [NSString stringWithFormat:@"page%d", n + 2] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!t) return st->done(n ? ADIFString(st->all) : nil, n ? nil : @"no test download");
            st->all += adif::services::dxqsoPageRecords(ADIFStd(t), n == 0);
            if (next) dxqsoPage(st, next, n + 1);
            else st->done(ADIFString(st->all), nil);
        });
        return;
    }
    NSString *why = nil;
    NSMutableURLRequest *r = dxqsoRequest(@"/logbook/download?format=adif", @"GET", &why);
    if (!r) {
        dispatch_async(dispatch_get_main_queue(), ^{ st->done(nil, why); });
        return;
    }
    [r setValue:@"text/plain, application/json" forHTTPHeaderField:@"Accept"];
    [r setValue:st->agent forHTTPHeaderField:@"User-Agent"];
    if (token.length) [r setValue:token forHTTPHeaderField:@"X-Next-Token"];
    httpExchangeHeaders(r, ^(NSInteger status, NSData *body, NSDictionary *headers, NSString *error) {
        if (error || status != 200) {
            adif::services::DxqsoReply e = adif::services::parseDxqsoReply(text(body).UTF8String ?: "", (long)status);
            NSString *msg = error                             ? error
                            : status == 401 || status == 403 ? [NSString stringWithFormat:T(@"it refused the tokens (HTTP %ld): check your station token, and the vendor token"),
                                                                                         (long)status]
                                                              : ADIFString(e.message);
            st->done(nil, TF(@"DxQSO: {why}", @{@"why" : msg}));
            return;
        }
        st->all += adif::services::dxqsoPageRecords(ADIFStd(text(body)), n == 0);
        NSString *next = nil;
        for (NSString *k in headers)
            if ([k caseInsensitiveCompare:@"X-Next-Token"] == NSOrderedSame) next = [headers[k] description];
        next = [next stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (next.length && n + 1 < kMaxPages && st->seen.insert(ADIFStd(next)).second) dxqsoPage(st, next, n + 1);
        else st->done(ADIFString(st->all), nil);
    });
}

static void dxqsoDownload(NSString *agent, void (^done)(NSString *adif, NSString *error)) {
    auto st = std::make_shared<DxqsoPaging>();
    st->agent = agent;
    st->done = done;
    dxqsoPage(st, nil, 0);
}

// ── QRZCQ's log upload (alpha) ──

void ADIFQrzcqLogUpload(NSString *agent, NSString *adif, void (^done)(NSInteger status, NSString *reply, NSString *error)) {
    const integrations::Integration *in = catalogEntry("qrzcq-log");
    NSString *label = usableLabel("qrzcq-log");
    NSString *call = in && label ? integrations::savedUser(*in, label.length ? label : nil) : nil;
    NSString *key = label ? secretOf("qrzcq-log", label.length ? label : nil) : nil;
    if (!call.length || !key.length) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(0, nil, T(@"No QRZCQ logbook key yet. Add it in Settings.")); });
        return;
    }
    std::string json = adif::services::qrzcqLogUploadJson(ADIFStd(call), ADIFStd(key), ADIFStd(adif));
    if (fakeNet()) {
        fakeUploadLog([NSString stringWithFormat:@"QRZCQ LOGUPLOAD call=%@ %@", call, adif]);  // never the key
        NSString *reply = @"{\"status\":\"OK\",\"message\":\"DATA_QUEUED\",\"method\":\"logupload\",\"postdata\":{\"auth\":{\"key\":\"********\"}}}";
        dispatch_async(dispatch_get_main_queue(), ^{ done(200, reply, nil); });
        return;
    }
    NSMutableURLRequest *r = jsonRequest(@"https://ssl.qrzcq.com/api/logupload", @"POST", nil);
    [r setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];
    r.HTTPBody = [NSData dataWithBytes:json.data() length:json.size()];
    httpExchange(r, ^(NSInteger status, NSData *body, NSString *error) { done(status, text(body), error); });
}

// ── Awards and spots read from ClubsOTA and eQSL.info (adif_services.h) ──

// Test mode: the fixture named after the path ("/me/awards" -> <service>/me-awards.json).
static NSString *fixtureFor(NSString *service, NSString *path) {
    NSString *p = [path hasPrefix:@"/"] ? [path substringFromIndex:1] : path;
    NSRange q = [p rangeOfString:@"?"];
    if (q.location != NSNotFound) p = [p substringToIndex:q.location];
    return [NSString stringWithFormat:@"%@/%@.json", service, [p stringByReplacingOccurrencesOfString:@"/" withString:@"-"]];
}

void ADIFClubsotaGet(NSString *agent, NSString *path, BOOL signedIn, void (^done)(NSInteger status, NSString *body, NSString *error)) {
    NSString *token = signedIn ? usableSecret("clubsota") : nil;
    if (signedIn && !token.length) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(0, nil, T(@"No ClubsOTA token yet. Add it in Settings.")); });
        return;
    }
    if (fakeNet()) {
        NSString *t = fakeText(fixtureFor(@"clubsota", path));
        dispatch_async(dispatch_get_main_queue(), ^{ done(t ? 200 : 404, t ?: @"{\"ok\":false,\"error\":\"Not found\",\"code\":\"NOT_FOUND\"}", nil); });
        return;
    }
    NSMutableURLRequest *r = jsonRequest([kClubsotaApi stringByAppendingString:path], @"GET", token);
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];
    httpExchange(r, ^(NSInteger status, NSData *body, NSString *error) { done(status, text(body), error); });
}

void ADIFEqslInfoGet(NSString *agent, NSString *path, void (^done)(NSInteger status, NSString *body, NSString *error)) {
    NSString *key = usableSecret("eqsl-info");
    if (!key.length) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(0, nil, T(@"No eQSL.info API key yet. Add it in Settings.")); });
        return;
    }
    if (fakeNet()) {
        NSString *t = fakeText(fixtureFor(@"eqslinfo", path));
        dispatch_async(dispatch_get_main_queue(), ^{
            done(t ? 200 : 403, t ?: @"{\"data\":null,\"error\":{\"code\":\"forbidden\",\"message\":\"Missing scope\"},\"meta\":{}}", nil);
        });
        return;
    }
    NSMutableURLRequest *r = jsonRequest([kEqslInfoApi stringByAppendingString:path], @"GET", key);
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];
    httpExchange(r, ^(NSInteger status, NSData *body, NSString *error) { done(status, text(body), error); });
}

void ADIFPotaProfileGet(NSString *agent, NSString *call, void (^done)(NSInteger status, NSString *body, NSString *error)) {
    NSString *c = [call stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet].uppercaseString;
    if (!c.length) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(0, nil, T(@"No callsign yet: set Your Station in Settings.")); });
        return;
    }
    if (fakeNet()) {
        NSString *t = fakeText(@"pota/profile.json");
        dispatch_async(dispatch_get_main_queue(), ^{ done(t ? 200 : 404, t ?: @"{\"message\":\"Not found\"}", nil); });
        return;
    }
    NSString *path = [c stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLPathAllowedCharacterSet];
    path = [path stringByReplacingOccurrencesOfString:@"/" withString:@"%2F"];
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[@"https://api.pota.app/profile/" stringByAppendingString:path]]];
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];
    [r setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    httpExchange(r, ^(NSInteger status, NSData *body, NSString *error) { done(status, text(body), error); });
}

void ADIFLotwDxccCredits(NSString *agent, void (^done)(NSInteger status, NSString *body, NSString *error)) {
    NSString *label = ADIFAccountLabelFor(ADIFSourceLoTW, yourCall());  // the LoTW account for Your Station's log
    NSString *user = ADIFSavedAccount(ADIFSourceLoTW, label), *pass = savedSecret(ADIFSourceLoTW, label);
    if (!user.length || !pass.length) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(0, nil, T(@"No LoTW account. Add one in Settings.")); });
        return;
    }
    if (fakeNet()) {
        NSString *t = fakeText(@"lotw/qslcards.adi");
        dispatch_async(dispatch_get_main_queue(), ^{ done(200, t ?: @"<html><body>No DXCC record.</body></html>", nil); });
        return;
    }
    // Its documented form: the login as query parameters (over HTTPS), as lotwreport.adi takes it.
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"https://lotw.arrl.org/lotwuser/logbook/qslcards.php?login=%@&password=%@",
                                                                 encode(user), encode(pass)]];
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:url];
    [r setValue:agent forHTTPHeaderField:@"User-Agent"];
    httpExchange(r, ^(NSInteger status, NSData *body, NSString *error) {
        NSString *t = [[NSString alloc] initWithData:body ?: [NSData data] encoding:NSUTF8StringEncoding]
                          ?: [[NSString alloc] initWithData:body ?: [NSData data] encoding:NSISOLatin1StringEncoding];
        done(status, t, error);
    });
}

// Their providers: what each does in this version, and its sign-in test.
void registerServiceProviders() {
    using namespace adif::integrations;
    struct Added {
        const char *id;
        uint32_t implements;
        void (*test)(NSString *label, void (^done)(BOOL ok, NSString *message));
    };
    static const Added kAdded[] = {
        {"qrzcq", 0, testQrzcq},
        {"clubsota", kSpotsPost | kSpotsRead | kLogbookUpload | kAwardsStatus, testClubsota},
        {"eqsl-info", kLogbookUpload | kLogbookImport | kAwardsStatus, testEqslInfo},
        {"dxqso", kLogbookUpload | kLogbookImport, testDxqso},
        {"qrzcq-log", kLogbookUpload, nullptr},
        {"openhamclock", kMapQsos, testOpenHamClock},
        {"wavelog", kLogbookUpload, testWavelog},
    };
    for (const Added &a : kAdded) {
        integrations::Provider p;
        p.id = a.id;
        p.implements = a.implements;
        if (auto test = a.test)
            p.test = ^(const integrations::Integration &, NSString *label, void (^done)(BOOL ok, NSString *message)) { test(label, done); };
        integrations::registerProvider(p);
    }
}
