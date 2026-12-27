// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Upload to the online services, and Uploads & Confirmations: see Uploads.h. Its parts: a service window and its run, TQSL,
// the window (the list of QSOs to send), the end of a run (the marks), sending service by service, starting an upload, the
// window of a service, Uploads & Confirmations, and the entries Uploads.h declares.
//
// Network: the ticked QSOs, only when Upload is pressed, to the chosen service with its account's credential: as ADIF (inside
//          JSON for Club Log and ClubsOTA; HamQTH's fields as JSON), through Services/Lookup.h's requests, which go through
//          Foundation/Network.h's sessions and their one User-Agent. Wavelog's window asks it for its station locations, and a
//          World Radio League run asks how its import goes. LoTW's QSOs go as a file TQSL signs and uploads itself.
#import "Tools/Uploads.h"
#import "Foundation/Clipboard.h"
#import "Foundation/L10n.h"

#import "Tools/Families.h"
#import "Foundation/Network.h"
#import "Tools/Imports.h"
#import "Services/Integrations.h"
#import "Services/Lookup.h"
#import "Foundation/PluginHost.h"
#import "Services/Station.h"
#import "Foundation/Strings.h"
#import "Services/TqslInternal.h"
#import "Tools/TaskWindow.h"
#import "UI/Controls.h"
#import "UI/Presenting.h"
#include "Scintilla.h"
#include "adif_spec.h"
#include "adif_tools.h"
#include "adif_qsl.h"
#include "adif_services.h"
#include "adif_upload.h"

#include <sys/stat.h>
#include <unistd.h>

#include <algorithm>
#include <atomic>
#include <cstdlib>
#include <map>
#include <memory>
#include <set>

using namespace adifhost;

namespace {

#pragma mark - A service window and its run

const size_t kServices = adif::kUploadServices;
// How long TQSL may take to sign and upload, in seconds (ADIFLINT_TEST_TQSL_SECONDS overrides it for tests).
double tqslSeconds() {
    const char *t = getenv("ADIFLINT_TEST_TQSL_SECONDS");
    return t ? std::atof(t) : 600;
}
enum { kColRecord, kColCall, kColDate, kColTime, kColBand, kColMode, kColStatus, kColResult };

struct Upload {
    adif::UploadService service = adif::UploadService::QRZ;
    ADIFTaskWindow *w = nil;
    NSTextField *account = nil, *callsign = nil, *nickname = nil, *tqsl = nil;
    NSComboBox *location = nil, *certificate = nil;
    NSPopUpButton *station = nil;  // Wavelog: the station location QSOs go to (its station_id as representedObject)
    NSString *stationId = nil;     // Wavelog: the run's, read at its start (Refresh empties the popup while it asks again)
    bool stationsAsked = false;
    std::string locationFor;  // LoTW: the profile (lastLocationKey) the Station Location and certificate were offered for
    NSButton *includeDone = nil, *selectionOnly = nil, *upload = nil, *stop = nil, *refresh = nil;
    intptr_t buffer = 0;
    Version planned;  // the log the list was made from: Upload sends nothing from any other, or from it changed
    std::vector<adif::UploadItem> items;  // model rows
    bool running = false, cancelled = false, results = false;
    bool unseen = false;  // the run ended with its window closed: opened again, the window shows the result
    // The run: what was sent, and what came back.
    struct Sent {
        size_t row;
        int group;
        long record = -1;  // its index in sentFrom
        std::string call, date, time, adi;
        std::string key;   // HRDLog: the QSO as the log has it, to update it (adif::qsoKeyAdi)
        std::string json;  // HamQTH: the request (adif::hamqthQsoJson)
        bool replace = false;  // HRDLog and HamQTH: update their copy (M, or sent again)
        bool ok = false;
    };
    std::vector<Sent> sent;
    std::vector<adif::Record> sentFrom;  // the log's records as the run started: the marks follow each record sent from there
    // eQSL.info: what its imports counted (imported, skipped as duplicates, invalid), and the QSOs left unmarked.
    long long imported = 0, duplicates = 0, invalid = 0, unmarked = 0;
    std::string lockedUntil;  // ClubsOTA: when the first log sent stops being changeable (mutable_until)
    size_t next = 0, inFlight = 0;
    unsigned run = 0;  // which upload an answer belongs to
    std::string fatal;
    NSTask *task = nil;
    NSString *tqslFile = nil;  // the file TQSL signs, removed when it ends, or when Nextpad++ quits
    std::vector<adif::Record> only;  // the QSOs the Logbook chose (openUploadFor), found in the log at each plan; none: all
    intptr_t onlyBuffer = 0;         // the log they are in
};
Upload ups[kServices];

Upload &up(adif::UploadService s) { return ups[(size_t)s]; }

#pragma mark - TQSL

const adif::StationProfile *chosenProfile(std::vector<adif::StationProfile> &profiles) {
    NSInteger p = station::chosenProfile();
    profiles = station::profiles();
    return p >= 1 && (size_t)p <= profiles.size() ? &profiles[(size_t)p - 1] : nullptr;
}

// What was last used for LoTW with the chosen New QSO profile, or with none: a setting per
// profile (its name in hex, as names may hold any character). `none`: tqslLocation or tqslCall;
// `perProfile`: tqslLocationFor or tqslCallFor. The key, which also says whose they are.
std::string lastKey(const settings::Text &none, const settings::Family<settings::Text> &perProfile) {
    std::vector<adif::StationProfile> profiles;
    const adif::StationProfile *p = chosenProfile(profiles);
    if (!p) return none.key();
    std::string hex;
    for (unsigned char c : p->name) {
        static const char kHex[] = "0123456789abcdef";
        hex += kHex[c >> 4], hex += kHex[c & 15];
    }
    return perProfile.key(hex);
}
std::string lastLocationKey() { return lastKey(settings::tqslLocation, settings::tqslLocationFor); }
std::string lastCallKey() { return lastKey(settings::tqslCall, settings::tqslCallFor); }

// The Station Location and certificate callsign to offer: the chosen profile's own, else the ones last used with it.
std::string offeredLocation() {
    std::vector<adif::StationProfile> profiles;
    const adif::StationProfile *p = chosenProfile(profiles);
    return p && !p->tqslLocation.empty() ? p->tqslLocation : settings::textNamed(lastLocationKey());
}
std::string offeredCertificate() {
    std::vector<adif::StationProfile> profiles;
    const adif::StationProfile *p = chosenProfile(profiles);
    return p && !p->tqslCall.empty() ? p->tqslCall : settings::textNamed(lastCallKey());
}

std::string certificateCall(Upload &u) {
    std::string c = ADIFStd([u.certificate.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]);
    for (char &ch : c) ch = (char)std::toupper((unsigned char)ch);
    return c;
}

NSArray<NSString *> *tqslLocations() {
    NSMutableArray *out = [NSMutableArray array];
    for (const adif::TqslLocation &l : tqsl::tqslStationData()) [out addObject:ADIFString(l.name)];
    return out;
}

// TQSL's run ended by a signal (Stop's SIGTERM, or Nextpad++ quitting), not by an exit of its own: its status is then the signal's
// number, which read as TQSL's exit code would mean something else (15, a wrong passphrase).
constexpr int kTqslSignalled = -2;

void runTqsl(const std::string &path, NSArray<NSString *> *args, Upload *u, void (^done)(int code, NSString *output)) {
    if (ADIFOffline()) {  // TQSL uploads to LoTW itself
        done(-1, ADIFOfflineReason());
        return;
    }
    NSTask *task = [[NSTask alloc] init];
    task.executableURL = [NSURL fileURLWithPath:@(path.c_str())];
    task.arguments = args;
    NSPipe *pipe = [NSPipe pipe];
    task.standardOutput = pipe;
    task.standardError = pipe;
    task.standardInput = [NSFileHandle fileHandleWithNullDevice];
    NSError *err = nil;
    if (![task launchAndReturnError:&err]) {
        done(-1, TF(@"Could not start TQSL: {why}", @{@"why" : err.localizedDescription ?: T(@"unknown error")}));
        return;
    }
    u->task = task;
    // TQSL can stop to ask something (a certificate password, a dialog); don't wait forever.
    auto timedOut = std::make_shared<std::atomic<bool>>(false);
    double limit = tqslSeconds();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(limit * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (task.running) {
            *timedOut = true;
            [task terminate];
        }
    });
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSData *out = [pipe.fileHandleForReading readDataToEndOfFile];
        [task waitUntilExit];
        int code = task.terminationReason == NSTaskTerminationReasonUncaughtSignal ? kTqslSignalled : task.terminationStatus;
        NSString *text = [[NSString alloc] initWithData:out encoding:NSUTF8StringEncoding] ?: @"";
        dispatch_async(dispatch_get_main_queue(), ^{
            u->task = nil;
            if (*timedOut)
                done(-1, [NSString stringWithFormat:T(@"TQSL did not finish within %@, so it was stopped. It may have been "
                                                    @"waiting for a dialog, such as a certificate password: run TQSL once "
                                                    @"by itself to check"),
                                                    limit >= 120 ? [NSString stringWithFormat:T(@"%d minutes"), (int)(limit / 60)]
                                                                 : [NSString stringWithFormat:T(@"%d seconds"), (int)limit]]);
            else done(code, text);
        });
    });
}

#pragma mark - The window

NSString *accountLine(adif::UploadService s) {
    auto saved = [](const char *integration) { return integrations::usableLabel(integration) != nil; };
    // The username of the account the service uses (integrations::usableUser), or nil.
    auto user = [](const char *integration) { return integrations::usableUser(integration); };
    switch (s) {
        case adif::UploadService::QRZ:
            return saved("qrz-logbook") ? T(@"QRZ.com Logbook API key saved in your Keychain")
                                        : T(@"No QRZ.com Logbook API key yet: add it in Settings.");
        case adif::UploadService::ClubLog:
            return saved("clublog") ? T(@"Club Log token saved in your Keychain")
                                    : T(@"No Club Log token yet: add it in Settings.");
        case adif::UploadService::EQSL:
            if (NSString *name = user("eqsl")) return [NSString stringWithFormat:T(@"%@ (saved in your Keychain)"), name];
            return T(@"No eQSL account yet: add it in Settings.");
        case adif::UploadService::HRDLog:
            if (NSString *call = user("hrdlog")) return [NSString stringWithFormat:T(@"%@ (upload code saved in your Keychain)"), call];
            return T(@"No HRDLog.net callsign and upload code yet: add them in Settings.");
        case adif::UploadService::HamQTH:
            if (NSString *name = user("hamqth")) return [NSString stringWithFormat:T(@"%@ (saved in your Keychain)"), name];
            return T(@"No HamQTH account yet: add it in Settings.");
        case adif::UploadService::WRL:
            return saved("wrl") ? T(@"World Radio League API key saved in your Keychain; QSOs go to your default logbook")
                                : T(@"No World Radio League API key yet: add it in Settings.");
        case adif::UploadService::EqslInfo:
            return user("eqsl-info") ? T(@"eQSL.info API key saved in your Keychain (it is not eQSL.cc)")
                                     : T(@"No eQSL.info API key yet: add it in Settings.");
        case adif::UploadService::ClubsOTA:
            return user("clubsota") ? T(@"ClubsOTA token saved in your Keychain")
                                    : T(@"No ClubsOTA token yet: add it in Settings.");
        case adif::UploadService::Wavelog:
            if (NSString *server = user("wavelog"))
                return TF(@"Wavelog at {address} (API key in your Keychain)", @{@"address" : server});
            return T(@"No Wavelog server yet: add it in Settings.");
        case adif::UploadService::DxQSO:
            if (!user("dxqso")) return T(@"No DxQSO station token yet: add it in Settings.");
            if (!user("dxqso-vendor")) return T(@"No DxQSO vendor token yet: DxQSO needs it with your station token (Settings).");
            return T(@"DxQSO station and vendor tokens saved in your Keychain");
        case adif::UploadService::QRZCQ:
            if (NSString *call = user("qrzcq-log")) return TF(@"{call} (QRZCQ logbook key in your Keychain)", @{@"call" : call});
            return T(@"No QRZCQ logbook key yet: add it in Settings.");
        case adif::UploadService::LoTW: return @"";
    }
    return @"";
}

// The Settings card of a service's account.
void openAccountSettings(adif::UploadService s) {
    switch (s) {
        case adif::UploadService::QRZ: openSettings(ADIFSourceQRZLogbook); break;
        case adif::UploadService::LoTW: openSettings(ADIFSourceLoTW); break;
        case adif::UploadService::ClubLog: openSettings(ADIFSourceClubLog); break;
        case adif::UploadService::EQSL: openSettings(ADIFSourceEQSL); break;
        case adif::UploadService::WRL: openSettings(ADIFSourceWRL); break;
        case adif::UploadService::HRDLog: openSettings(ADIFSourceHRDLog); break;
        case adif::UploadService::HamQTH: openSettings(ADIFSourceHamQTH); break;
        case adif::UploadService::EqslInfo: openAccount("eqsl-info"); break;
        case adif::UploadService::ClubsOTA: openAccount("clubsota"); break;
        case adif::UploadService::Wavelog: openAccount("wavelog"); break;
        case adif::UploadService::DxQSO: openAccount(integrations::usableUser("dxqso") ? "dxqso-vendor" : "dxqso"); break;
        case adif::UploadService::QRZCQ: openAccount("qrzcq-log"); break;
    }
}

// "Upload N QSOs" for the ticked rows that can be sent; returns N.
size_t updateUploadButton(Upload &u) {
    std::vector<bool> ticks = [u.w.pane.table ticked];
    size_t n = 0;
    for (size_t i = 0; i < ticks.size() && i < u.items.size(); ++i) n += ticks[i] && u.items[i].problem.empty();
    u.upload.title = TP(@"Upload {n} QSO", @"Upload {n} QSOs", (long long)n);
    u.upload.enabled = n > 0 && !u.running && !u.results;
    return n;
}

void setRunning(Upload &u, bool running) {
    u.running = running;
    u.upload.enabled = !running;
    u.stop.enabled = running;
    u.refresh.enabled = !running;  // it would make the list, and Wavelog's stations, again under the run
    for (NSControl *c in @[ u.includeDone, u.selectionOnly ]) c.enabled = !running;
    if (u.station && u.station.selectedItem.representedObject) u.station.enabled = !running;
}

// Fill the table with what would be sent.
// keepTicks: the list is being refreshed after an edit, so QSOs you unticked stay unticked.
void plan(Upload &u, bool keepTicks = false) {
    if (!u.w || u.running) return;
    try {
        NppHandle h = scintilla();
        const adif::LintResult &r = lint(h);
        std::string_view text = adifhost::text(h);
        u.buffer = buffer();
        u.planned = version(h);
        u.results = false;
        if (!u.only.empty() && u.onlyBuffer != buffer()) u.only.clear();  // they belong to another log
        NSString *name = ADIFString(documentName());
        [u.w.pane setTarget:u.only.empty() ? TF(@"Log: {name}", @{@"name" : name})
                                           : TF(@"Log: {name}, the {qsos} from the Logbook",
                                                @{@"name" : name, @"qsos" : ADIFString(plural(u.only.size(), "QSO"))})];
        u.selectionOnly.enabled = u.only.empty();
        if (u.account) u.account.stringValue = accountLine(u.service);
        if (u.tqsl) {
            std::string p = tqsl::tqslPath();
            u.tqsl.stringValue = p.empty() ? T(@"not found: choose it") : [ADIFString(p) stringByAbbreviatingWithTildeInPath];
        }
        bool includeDone = u.includeDone.state == NSControlStateValueOn;
        std::set<int> sel;
        if (u.selectionOnly.state == NSControlStateValueOn) {
            size_t b = (size_t)sci(h, SCI_GETSELECTIONSTART), e = (size_t)sci(h, SCI_GETSELECTIONEND);
            for (size_t i = 0; i < r.model.groups.size(); ++i) {
                const adif::ModelGroup &g = r.model.groups[i];
                size_t gb = adif::groupStart(r.model, g), ge = adif::groupEnd(r.model, g);
                if (!g.header && (b == e ? (gb <= b && b <= ge) : (gb < e && ge > b))) sel.insert((int)i);
            }
        }
        // The Logbook's QSOs, found in the log as it is now.
        std::set<int> only;
        if (!u.only.empty()) {
            std::vector<adif::Record> now = adif::records(text, r.model);
            std::vector<long> rows(u.only.size());
            for (size_t i = 0; i < rows.size(); ++i) rows[i] = (long)i;
            for (long at : adif::recordsFollowed(u.only, rows, now))
                if (at >= 0) only.insert(now[(size_t)at].group);
        }
        adif::UploadFields f = adif::uploadFields(u.service);
        u.items.clear();
        // LoTW: QSOs TQSL would refuse with the chosen Station Location (adif_qsl.h), and the locations they match.
        std::vector<adif::TqslLocation> locations;
        const adif::TqslLocation *location = nullptr;
        std::map<int, adif::Record> recordOf;
        std::string stationData, certificateFile, certificate;
        std::vector<std::string> certificates;
        if (u.service == adif::UploadService::LoTW) {
            locations = tqsl::tqslStationData(&stationData);
            certificates = tqsl::tqslCertificates(&certificateFile);
            [u.location removeAllItems];
            for (const adif::TqslLocation &l : locations) [u.location addItemWithObjectValue:ADIFString(l.name)];
            // The certificates TQSL holds, and the callsigns its locations name.
            std::set<std::string> calls(certificates.begin(), certificates.end());
            for (const adif::TqslLocation &l : locations)
                if (std::string c = ADIFStd(ADIFString(l.get("CALL")).uppercaseString); !c.empty() && c != "NONE") calls.insert(c);
            [u.certificate removeAllItems];
            for (const std::string &c : calls) [u.certificate addItemWithObjectValue:ADIFString(c)];
            // Offered again when New QSO's profile changes, so each profile signs with its own location and certificate.
            if (u.location.stringValue.length == 0 || u.locationFor != lastLocationKey()) {
                u.location.stringValue = ADIFString(offeredLocation());
                u.certificate.stringValue = ADIFString(offeredCertificate());
                u.locationFor = lastLocationKey();
            }
            certificate = certificateCall(u);
            std::string chosen = ADIFStd(u.location.stringValue);
            for (const adif::TqslLocation &l : locations)
                if (adif::equalsNoCase(l.name, chosen)) location = &l;
            if (location)
                for (adif::Record &rec : adif::records(text, r.model)) recordOf[rec.group] = std::move(rec);
        }
        size_t refused = 0, elsewhere = 0;
        std::string otherName;
        std::vector<std::vector<std::string>> rows;
        std::vector<int> sev;
        std::vector<bool> ticks;
        size_t wanted = 0, problems = 0, done = 0;
        for (adif::UploadItem &i : adif::uploadItems(text, r.model, u.service)) {
            if (!u.only.empty() ? !only.count(i.group) : u.selectionOnly.state == NSControlStateValueOn && !sel.count(i.group)) continue;
            if (location && i.problem.empty() && !i.done && !i.skip) {
                std::string why = adif::lotwLocationProblem(recordOf[i.group], *location, certificate);
                if (!why.empty()) {
                    ++refused;
                    i.problem = trf("TQSL would refuse it: {why}", {{"why", why}});
                    for (const adif::TqslLocation &l : locations)
                        if (&l != location && adif::lotwLocationProblem(recordOf[i.group], l, certificate).empty()) {
                            i.problem += "; " + trf("it matches {location}", {{"location", l.name}});
                            ++elsewhere;
                            otherName = l.name;
                            break;
                        }
                }
            }
            if (i.done) ++done;
            if ((i.done || i.skip) && !includeDone) continue;
            std::string status = !i.problem.empty() ? trf("can't send: {why}", {{"why", i.problem}})
                                 : i.done            ? trf("sent {date}", {{"date", adif::displayDate(std::string(adif::groupValue(
                                                                                  text, r.model, r.model.groups[(size_t)i.group], f.date)))}})
                                 : i.skip            ? trf("{field} {status}: not to be sent", {{"field", f.status}, {"status", i.status}})
                                 : i.replace         ? tr("changed since upload")
                                                     : "";
            rows.push_back({std::to_string(i.record), i.call, adif::displayDate(i.date), adif::displayTime(i.time), i.band, i.mode,
                            status, ""});
            sev.push_back(!i.problem.empty() ? 2 : i.done || i.skip ? 0 : i.replace ? 1 : -1);
            bool want = adif::uploadWanted(i) || (includeDone && i.done && i.problem.empty());
            ticks.push_back(want);
            wanted += want;
            problems += !i.problem.empty();
            u.items.push_back(i);
        }
        std::vector<adif::Record> recs = adif::records(text, r.model);
        std::map<int, std::string> keyOf;
        std::vector<std::string> allKeys = adif::recordKeys(recs);
        for (size_t k = 0; k < recs.size(); ++k) keyOf[recs[k].group] = allKeys[k];
        std::vector<std::string> keys;
        for (const adif::UploadItem &i : u.items) keys.push_back(keyOf[i.group]);
        [u.w.pane.table setRows:rows severities:sev keys:keys ticks:ticks keepTicks:keepTicks];
        wanted = updateUploadButton(u);
        std::string st;
        std::string service = adif::uploadServiceName(u.service);
        if (!adif::recordCount(r.model)) st = tr("This document has no ADIF records.");
        else if (!wanted)
            st = problems ? trf("Nothing to send: {qsos} already sent to {service}, {records} missing what it needs.",
                                {{"qsos", plural(done, "QSO")}, {"service", service}, {"records", plural(problems, "record")}})
                          : trf("Nothing to send: {qsos} already sent to {service}.", {{"qsos", plural(done, "QSO")}, {"service", service}});
        else
            st = trf(done && !includeDone ? "{qsos} ticked to send to {service} ({n} already sent are not listed)."
                                          : "{qsos} ticked to send to {service}.",
                     {{"qsos", plural(wanted, "QSO")}, {"service", service}, {"n", std::to_string(done)}}) +
                 " " +
                 trf("Nothing is sent until you press Upload; afterwards each one sent gets {status} Y and {date}.",
                     {{"status", f.status}, {"date", f.date}});
        int severity = r.structuralErrors ? 1 : -1;
        if (u.service == adif::UploadService::LoTW && !ADIFStd(u.location.stringValue).empty() && !stationData.empty() && !location) {
            st += " " + trf("TQSL has no Station Location named {name} ({locations} in {file}).",
                            {{"name", ADIFStd(u.location.stringValue)}, {"locations", plural(locations.size(), "location")},
                             {"file", ADIFStd(ADIFString(stationData).stringByAbbreviatingWithTildeInPath)}});
            severity = std::max(severity, 1);
        } else if (refused) {
            st += " " + trf(certificate.empty()
                                ? "{qsos} disagree with the Station Location {name} (call, grid, state, county or zones), so TQSL would refuse them"
                                : "{qsos} disagree with the certificate {call} or the Station Location {name} (call, grid, state, county or zones), so TQSL would refuse them",
                            {{"qsos", plural(refused, "QSO")}, {"name", location->name}, {"call", certificate}}) +
                  (elsewhere ? "; " + trf("{n} match {location}: upload those with that location",
                                          {{"n", std::to_string(elsewhere)}, {"location", elsewhere == refused ? otherName : tr("another location")}})
                             : "") +
                  ".";
            severity = std::max(severity, 1);
        }
        if (u.service == adif::UploadService::LoTW && !certificate.empty() && !certificates.empty() &&
            !std::binary_search(certificates.begin(), certificates.end(), certificate)) {
            st += " " + trf("TQSL has no certificate for {call} ({certificates} in {file}).",
                            {{"call", certificate}, {"certificates", plural(certificates.size(), "certificate")},
                             {"file", ADIFStd(ADIFString(certificateFile).stringByAbbreviatingWithTildeInPath)}});
            severity = std::max(severity, 1);
        }
        [u.w.pane setStatus:ADIFString(st) severity:severity];
        if (r.structuralErrors)
            [u.w.pane setStatus:@"The log has structural problems, so records may be read wrongly. Run Fix Field Lengths first." severity:2];
    } catch (...) {
    }
}

#pragma mark - The end of a run

// The run is over: mark the records that the service accepted, in one undo step. The replies came later: each record sent is found
// again in the log as it is now (by place while nothing that names a record changed, else by its key), and a record that went, can't
// be told from another, was edited since it was sent, or is in a log no longer active or read-only, is marked nowhere and named.
// Another log is never marked: the marks say what a service took from the log the user had open, so they wait for no other moment;
// sending again is safe (a service answers that it has the QSO, and Uploads marks it then).
void finish(Upload &u, const std::string &summary, int severity) {
    setRunning(u, false);
    u.results = true;
    u.unseen = !u.w.window.visible;
    u.upload.enabled = NO;  // Refresh lists what is left, so nothing is sent twice by accident
    u.upload.title = T(@"Upload");
    std::vector<int> groups;
    std::vector<std::string> unmarked;  // "K7AFS 2026-10-06 10:10"
    bool locked = false;                // the log, still the active one, is read-only: nothing can be marked
    auto name = [](const Upload::Sent &s) { return s.call + " " + adif::displayDate(s.date) + " " + adif::displayTime(s.time); };
    try {
        std::vector<const Upload::Sent *> taken;
        std::vector<long> records;
        for (const Upload::Sent &s : u.sent) {
            if (!s.ok) continue;
            taken.push_back(&s);
            records.push_back(s.record);
        }
        NppHandle h = scintilla();
        locked = !taken.empty() && buffer() == u.buffer && readOnly(h);
        if (!taken.empty() && buffer() == u.buffer && !locked) {
            adif::LintResult r = lint(h);  // a copy: the edit changes the document
            Version v = version(h);
            std::string_view text = adifhost::text(h);
            std::vector<adif::Record> now = adif::records(text, r.model);
            std::vector<long> at = adif::recordsFollowed(u.sentFrom, records, now);
            for (size_t i = 0; i < taken.size(); ++i) {
                // A record edited while its reply was on the way isn't what the service holds: left unmarked and named, so that the
                // next upload sends it again.
                bool same = at[i] >= 0 && adif::sameData(u.sentFrom[(size_t)records[i]], now[(size_t)at[i]]);
                if (same) groups.push_back(now[(size_t)at[i]].group);
                else unmarked.push_back(name(*taken[i]));
            }
            // Worked out from the log as it is, in this turn: never stale.
            if (!groups.empty() &&
                !adifhost::apply(h, v, adif::markUploaded(text, r.model, groups, u.service, utcNow("%Y%m%d"), lengthUnit(), utf8(h)))) {
                groups.clear();
                unmarked.clear();
                for (const Upload::Sent *s : taken) unmarked.push_back(name(*s));
            }
        } else {
            for (const Upload::Sent *s : taken) unmarked.push_back(name(*s));
        }
    } catch (...) {
    }
    adif::UploadFields f = adif::uploadFields(u.service);
    std::string st = summary;
    if (!groups.empty())
        st += " " + trf("Marked {records} {status} Y (one undo step).", {{"records", plural(groups.size(), "record")}, {"status", f.status}});
    if (unmarked.empty()) {
        [u.w.pane setStatus:ADIFString(st) severity:severity];
        [u.w.pane announce:ADIFString(st)];  // a run can take minutes: its end is heard, the window in front or not
        return;
    }
    std::string notWritten = notWrittenNotFound(unmarked);
    if (locked) {
        std::string list;  // a status line's worth, as notWrittenNotFound names them
        for (size_t i = 0; i < unmarked.size() && i < 10; ++i) list += (i ? ", " : "") + unmarked[i];
        if (unmarked.size() > 10) list += ", …";
        notWritten = trp("Not written: the log is read-only, so {n} QSO the service took isn't marked as sent: {list}. Make the log writable, "
                         "then mark it by hand or send it again.",
                         "Not written: the log is read-only, so {n} QSOs the service took aren't marked as sent: {list}. Make the log "
                         "writable, then mark them by hand or send them again.",
                         (long long)unmarked.size(), {{"list", list}});
    }
    [u.w.pane setStatus:ADIFString(st + " " + notWritten) severity:2];
    [u.w.pane announce:ADIFString(st + " " + notWritten)];
}

#pragma mark - Sending, service by service

void sendNext(Upload &u);

void recordResult(Upload &u, size_t i, bool ok, const std::string &text, int severity);

// Wavelog: its station locations in the popup, the one chosen before (else its active one) selected.
void loadWavelogStations(Upload &u) {
    Upload *pu = &u;
    u.stationsAsked = true;
    [u.station removeAllItems];
    [u.station addItemWithTitle:T(@"Asking Wavelog…")];
    u.station.enabled = NO;
    ADIFWavelogStations(^(NSArray<NSDictionary *> *stations, NSString *error) {
        [pu->station removeAllItems];
        if (error || !stations.count) {
            [pu->station addItemWithTitle:error ? T(@"None: see below") : T(@"None in Wavelog")];
            pu->station.enabled = NO;
            if (error) [pu->w.pane setStatus:error severity:2];
            return;
        }
        std::string saved = settings::wavelogStation.get();
        NSMenuItem *chosen = nil, *active = nil;
        for (NSDictionary *s in stations) {
            NSString *sid = [NSString stringWithFormat:@"%@", s[@"station_id"]];
            NSString *name = [s[@"station_profile_name"] isKindOfClass:NSString.class] ? s[@"station_profile_name"] : sid;
            NSString *call = [s[@"station_callsign"] isKindOfClass:NSString.class] ? s[@"station_callsign"] : @"";
            [pu->station addItemWithTitle:call.length ? [NSString stringWithFormat:@"%@ (%@)", name, call] : name];
            NSMenuItem *mi = pu->station.lastItem;
            mi.representedObject = sid;
            if (ADIFStd(sid) == saved) chosen = mi;
            if (!active && [[NSString stringWithFormat:@"%@", s[@"station_active"]] isEqualToString:@"1"]) active = mi;
        }
        if (chosen ?: active) [pu->station selectItem:chosen ?: active];
        pu->station.enabled = !pu->running;
    });
}

// Wavelog: one QSO. A duplicate (Wavelog skips it) counts as sent: Wavelog has it.
void wavelogSend(Upload &u, size_t i, void (^later)(void)) {
    Upload *pu = &u;
    NSString *station = u.stationId ?: @"";
    ADIFWavelogQso(station, ADIFString(u.sent[i].adi), ^(NSInteger status, NSString *reply, NSString *error) {
        adif::services::WavelogReply r = adif::services::parseWavelogReply(ADIFStd(reply));
        if (error) {
            recordResult(*pu, i, false, trf("not sent: {why}", {{"why", ADIFStd(error)}}), 2);
            pu->fatal = trf("Stopped: {why}.", {{"why", "Wavelog: " + ADIFStd(error)}});
        } else if (status >= 200 && status < 300 && r.created) {
            recordResult(*pu, i, true, tr("uploaded"), 3);
        } else if (r.duplicate) {
            recordResult(*pu, i, true, tr("already in Wavelog"), 3);
        } else if (status == 401 || status == 403) {
            recordResult(*pu, i, false, tr("refused"), 2);
            pu->fatal = status == 403 ? tr("Wavelog: the API key is read-only; uploading needs a read-write key.")
                                      : trf("Wavelog refused the upload: {why}. Check the API key, and that the station location is yours.",
                                            {{"why", r.reason.empty() ? std::string("wrong key") : r.reason}});
        } else {
            recordResult(*pu, i, false, trf("rejected: {why}", {{"why", r.message.empty() ? "HTTP " + std::to_string(status) : r.message}}), 2);
        }
        later();
    });
}

// eQSL.info: the QSOs in imports of up to kEqslInfoBatch, one after another (it takes 120 requests a minute: adif_services.h
// has the source, read 2026-11-07). Its reply counts them (parsed, imported, skipped_duplicates, invalid) without naming them,
// so a batch's QSOs are marked only when none of them was invalid.
void eqslInfoBatch(Upload &u, const std::string &header, size_t from) {
    Upload *pu = &u;
    unsigned run = u.run;
    if (u.cancelled || !u.fatal.empty() || from >= u.sent.size()) {
        size_t ok = 0;
        for (const Upload::Sent &s : u.sent) ok += s.ok;
        std::string summary =
            u.fatal.empty()
                ? (u.cancelled ? tr("Stopped.") + " " : "") +
                      trf("eQSL.info imported {n} and skipped {d} it already had.",
                          {{"n", std::to_string(u.imported)}, {"d", std::to_string(u.duplicates)}})
                : u.fatal + " " + trf("Sent {n} before that.", {{"n", std::to_string(ok)}});
        if (u.invalid)
            summary += " " + trf("It found {n} invalid: the {qsos} sent with them were not marked, since eQSL.info doesn't say which.",
                                 {{"n", std::to_string(u.invalid)}, {"qsos", plural((size_t)u.unmarked, "QSO")}});
        finish(u, summary, !u.fatal.empty() ? 2 : u.invalid || u.cancelled ? 1 : 3);
        return;
    }
    size_t to = std::min(u.sent.size(), from + adif::services::kEqslInfoBatch);
    std::string file = header;
    for (size_t i = from; i < to; ++i) file += u.sent[i].adi + "\n";
    [u.w.pane setStatus:ADIFString(trf("Sending QSOs {from} to {to} of {count} to eQSL.info…",
                                       {{"from", std::to_string(from + 1)}, {"to", std::to_string(to)}, {"count", std::to_string(u.sent.size())}}))
             severity:-1];
    ADIFEqslInfoImport(ADIFString(file), ^(NSInteger status, NSString *reply, NSString *error) {
        if (pu->run != run) return;
        adif::services::EqslInfoReply e = adif::services::parseEqslInfoReply(ADIFStd(reply));
        if (error || status < 200 || status >= 300 || !e.ok) {
            for (size_t i = from; i < to; ++i) recordResult(*pu, i, false, tr("not sent"), 2);
            pu->fatal = error ? "eQSL.info: " + ADIFStd(error) + "."
                        : status == 401 ? tr("eQSL.info didn't accept the API key: check it in Settings.")
                        : status == 403 ? tr("eQSL.info: the API key lacks the qso:write scope uploading needs.")
                        : status == 429 ? tr("eQSL.info: too many requests (it takes 120 a minute). Upload again in a minute.")
                                        : trf("eQSL.info refused the import: {why}.",
                                              {{"why", e.message.empty() || e.message == "not an eQSL.info reply" ? "HTTP " + std::to_string(status)
                                                                                                                   : e.message}});
            eqslInfoBatch(*pu, header, to);
            return;
        }
        bool all = e.invalid <= 0;
        for (size_t i = from; i < to; ++i) recordResult(*pu, i, all, all ? tr("in eQSL.info") : tr("see below"), all ? 3 : 1);
        pu->imported += std::max(0LL, e.imported);
        pu->duplicates += std::max(0LL, e.skippedDuplicates);
        if (!all) {
            pu->invalid += e.invalid;
            pu->unmarked += (long long)(to - from);
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (pu->run == run) eqslInfoBatch(*pu, header, to);
        });
    });
}

// Club Log (its REST API: adif_services.h has the source, read 2026-11-08): up to 100 QSOs a request (POST /qso/batch), each with
// its own result, a second apart (an account may make 60 requests a minute, shared with the user's other programs). A 429 waits
// as long as Club Log says when that is two minutes or less, three times at most; a refused token, callsign or request stops the
// run, as Club Log asks ("Do not retry a 401 in a loop"; after a 500, "Do not immediately repeat a write"). Counts: imported
// (created or updated), duplicates, invalid (rejected), unmarked (checked by a test-mode token, so not stored).
std::string clublogProblem(const adif::services::ClubLogReply &r, const std::string &call, long long wait) {
    const std::string &why = r.message;
    if (r.code == "unauthorized" || r.http == 401)
        return tr("Club Log didn't accept the token. Check it in Settings; Club Log deletes a token unused for six months.");
    if (r.code == "forbidden" || r.http == 403)
        return trf("Club Log refused the upload into {call} ({why}). The callsign must be one on the Club Log account the token belongs to.",
                   {{"call", call}, {"why", why}});
    if (r.code == "not_found" || r.http == 404) return trf("Club Log doesn't know the callsign {call} ({why}).", {{"call", call}, {"why", why}});
    if (r.code == "rate_limited" || r.http == 429) {
        if (wait <= 0) return tr("Club Log asked ADIF Lint to slow down. Upload again later.");
        long long minutes = (wait + 59) / 60;
        std::string when = minutes < 120 ? plural((size_t)minutes, "minute") : plural((size_t)((minutes + 30) / 60), "hour");
        return trf("Club Log's allowance for your account is used up for now (60 requests a minute and 1,000 a day, shared by all "
                   "your programs). Upload again in {when}.",
                   {{"when", when}});
    }
    if (r.http >= 500)
        return tr("Club Log had a server error, and may or may not have stored these QSOs. Upload again later: any it has come back "
                  "as duplicates.");
    if (r.code == "unreadable") return tr("Club Log's reply could not be read, so nothing was marked.");
    return trf("Club Log refused the request: {why}.", {{"why", why}});
}

void clublogBatch(Upload &u, const std::string &call, size_t from, int waits) {
    Upload *pu = &u;
    unsigned run = u.run;
    if (u.cancelled || !u.fatal.empty() || from >= u.sent.size()) {
        size_t ok = 0;
        for (const Upload::Sent &s : u.sent) ok += s.ok;
        std::string summary = u.fatal.empty() ? (u.cancelled ? tr("Stopped.") + " " : "") +
                                                    trf("Club Log took {n} and already had {d}.", {{"n", std::to_string(u.imported)},
                                                                                                  {"d", std::to_string(u.duplicates)}})
                                              : u.fatal + " " + trf("Sent {n} before that.", {{"n", std::to_string(ok)}});
        if (u.invalid) summary += " " + trf("It rejected {n}: each says why.", {{"n", std::to_string(u.invalid)}});
        if (u.unmarked)
            summary += " " + trf("The token is a test-mode token: Club Log checked {qsos} and stored none, so they stay unmarked.",
                                 {{"qsos", plural((size_t)u.unmarked, "QSO")}});
        finish(u, summary, !u.fatal.empty() ? 2 : u.invalid || u.unmarked || u.cancelled ? 1 : 3);
        return;
    }
    size_t to = std::min(u.sent.size(), from + adif::services::kClubLogBatch);
    std::vector<adif::services::ClubLogQso> qsos;
    for (size_t i = from; i < to; ++i) qsos.push_back({call, u.sent[i].adi});
    [u.w.pane setStatus:ADIFString(trf("Sending QSOs {from} to {to} of {count} to Club Log…",
                                       {{"from", std::to_string(from + 1)}, {"to", std::to_string(to)}, {"count", std::to_string(u.sent.size())}}))
             severity:-1];
    ADIFClubLogBatch(ADIFString(adif::services::clublogBatchJson(qsos)), ^(NSInteger status, NSString *body, long long retryAfter, NSString *error) {
        if (pu->run != run) return;
        if (error) {
            for (size_t i = from; i < to; ++i) recordResult(*pu, i, false, tr("not sent"), 2);
            pu->fatal = "Club Log: " + ADIFStd(error) + ".";
            clublogBatch(*pu, call, to, waits);
            return;
        }
        adif::services::ClubLogReply r = adif::services::parseClubLogReply((int)status, ADIFStd(body));
        long long wait = r.retryAfter > 0 ? r.retryAfter : retryAfter;
        if ((r.code == "rate_limited" || r.http == 429) && wait > 0 && wait <= 120 && waits < 3) {
            [pu->w.pane setStatus:ADIFString(trf("Club Log asks ADIF Lint to wait {n} seconds (its allowance is per account)…",
                                                 {{"n", std::to_string(wait)}}))
                         severity:-1];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)wait * (int64_t)NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                if (pu->run == run) clublogBatch(*pu, call, from, waits + 1);
            });
            return;
        }
        if (!r.ok()) {
            for (size_t i = from; i < to; ++i) recordResult(*pu, i, false, tr("not sent"), 2);
            pu->fatal = clublogProblem(r, call, wait);
            clublogBatch(*pu, call, to, waits);
            return;
        }
        if (r.results.size() != to - from) {  // without one answer each, which is which can't be told
            for (size_t i = from; i < to; ++i) recordResult(*pu, i, false, tr("see below"), 1);
            pu->fatal = trf("Club Log answered for {n} of the {count} QSOs sent, so none of them were marked. Check the log at Club Log, "
                            "then upload again: QSOs it has come back as duplicates.",
                            {{"n", std::to_string(r.results.size())}, {"count", std::to_string(to - from)}});
            clublogBatch(*pu, call, to, waits);
            return;
        }
        for (size_t k = 0; k < r.results.size(); ++k) {
            const adif::services::ClubLogResult &q = r.results[k];
            size_t i = from + k;
            if (q.testMode) {
                recordResult(*pu, i, false, tr("checked (test-mode token)"), 1);
                ++pu->unmarked;
            } else if (q.status == "created" || q.status == "updated") {
                std::string done = q.status == "created" ? tr("uploaded") : tr("updated at Club Log");
                recordResult(*pu, i, true, q.message.empty() ? done : done + ": " + q.message, 3);
                ++pu->imported;
            } else if (q.status == "duplicate") {
                recordResult(*pu, i, true, tr("already in Club Log"), 3);
                ++pu->duplicates;
            } else {
                recordResult(*pu, i, false, q.message.empty() ? trf("rejected ({status})",
                                                                    {{"status", q.status.empty() ? "no reason given" : q.status}})
                                                              : trf("rejected: {why}", {{"why", q.message}}),
                             2);
                ++pu->invalid;
            }
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (pu->run == run) clublogBatch(*pu, call, to, 0);
        });
    });
}

// ClubsOTA: one activation log per park (adif::services::clubsotaParkLogs), one after another. A QSO is marked when
// every log it went in was taken without parse errors (ClubsOTA counts them without naming the QSOs).
void clubsotaLogs(Upload &u, std::shared_ptr<std::vector<adif::services::ParkLog>> logs, std::string header, size_t k,
                  std::shared_ptr<std::map<int, int>> taken) {
    Upload *pu = &u;
    unsigned run = u.run;
    if (u.cancelled || !u.fatal.empty() || k >= logs->size()) {
        std::map<int, int> need;
        for (const adif::services::ParkLog &l : *logs)
            for (int g : l.groups) ++need[g];
        size_t ok = 0;
        for (size_t i = 0; i < u.sent.size(); ++i) {
            int g = u.sent[i].group;
            bool all = need[g] > 0 && (*taken)[g] == need[g];
            if (all) ++ok;
            recordResult(u, i, all, all ? tr("in ClubsOTA") : u.sent[i].ok ? tr("see below") : tr("not sent"), all ? 3 : u.fatal.empty() ? 1 : 2);
        }
        std::string summary = u.fatal.empty()
                                  ? (u.cancelled ? tr("Stopped.") + " " : "") +
                                        trf("Sent {logs} to ClubsOTA ({qsos} taken).",
                                            {{"logs", plural(std::min(k, logs->size()), "park log")}, {"qsos", plural(ok, "QSO")}})
                                  : u.fatal + " " + trf("Sent {n} before that.", {{"n", plural(k, "park log")}});
        if (!u.lockedUntil.empty())
            summary += " " + trf("Each can be withdrawn or replaced on clubsota.app until it locks ({date} for the first).",
                                 {{"date", u.lockedUntil}});
        finish(u, summary, !u.fatal.empty() ? 2 : ok == u.sent.size() ? 3 : 1);
        return;
    }
    const adif::services::ParkLog &log = (*logs)[k];
    std::string file = header;
    for (int g : log.groups)
        for (const Upload::Sent &s : u.sent)
            if (s.group == g) file += s.adi + "\n";
    std::string park = log.park;
    std::vector<int> groups = log.groups;
    [u.w.pane setStatus:ADIFString(trf("Sending the log for {park} ({qsos}) to ClubsOTA…", {{"park", park}, {"qsos", plural(groups.size(), "QSO")}}))
             severity:-1];
    ADIFClubsotaLog(ADIFString(adif::services::clubsotaLogJson(file, park)), ^(NSInteger status, NSString *reply, NSString *error) {
        if (pu->run != run) return;
        adif::services::ClubsotaReply r = adif::services::parseClubsotaReply(ADIFStd(reply));
        if (error || status < 200 || status >= 300 || !r.ok) {
            pu->fatal = error ? "ClubsOTA: " + ADIFStd(error) + "."
                        : status == 401 ? tr("ClubsOTA didn't accept the token: it is wrong, expired or revoked.")
                        : status == 403 ? tr("ClubsOTA: the token lacks the logs:write scope uploading needs.")
                                        : trf("ClubsOTA refused the log for {park}: {why}.",
                                              {{"park", park}, {"why", r.error.empty() ? "HTTP " + std::to_string(status) : r.error}});
        } else if (r.parseErrors > 0) {
            for (int g : groups)
                for (Upload::Sent &s : pu->sent)
                    if (s.group == g) s.ok = true;  // sent, not all taken: "see below"
            pu->fatal.clear();
            [pu->w.pane setStatus:ADIFString(trf("ClubsOTA found {n} problems in the log for {park}: see it on clubsota.app.",
                                                 {{"n", std::to_string(r.parseErrors)}, {"park", park}}))
                          severity:1];
        } else {
            for (int g : groups) ++(*taken)[g];
            if (pu->lockedUntil.empty()) pu->lockedUntil = r.mutableUntil;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (pu->run == run) clubsotaLogs(*pu, logs, header, k + 1, taken);
        });
    });
}

// DxQSO: the QSOs in uploads of up to kDxqsoBatch, one after another. Its reply lists a result for each QSO (inserted,
// updated: it had it, or rejected), matched to the QSOs sent by call, date, time and band; when it lists none, a
// batch is marked only when its counts say every QSO was taken.
void dxqsoBatch(Upload &u, const std::string &header, size_t from) {
    Upload *pu = &u;
    unsigned run = u.run;
    if (u.cancelled || !u.fatal.empty() || from >= u.sent.size()) {
        size_t ok = 0, rejected = 0;
        for (const Upload::Sent &s : u.sent) ok += s.ok;
        rejected = (size_t)u.invalid;
        std::string summary =
            u.fatal.empty()
                ? (u.cancelled ? tr("Stopped.") + " " : "") +
                      trf("DxQSO added {n} and updated {d} it already had.", {{"n", std::to_string(u.imported)}, {"d", std::to_string(u.duplicates)}})
                : u.fatal + " " + trf("Sent {n} before that.", {{"n", std::to_string(ok)}});
        if (rejected) summary += " " + trf("It rejected {n}: see the list.", {{"n", std::to_string(rejected)}});
        if (u.unmarked)
            summary += " " + trf("{qsos} were not marked, since DxQSO's reply didn't say what became of them.",
                                 {{"qsos", plural((size_t)u.unmarked, "QSO")}});
        finish(u, summary, !u.fatal.empty() ? 2 : rejected || u.unmarked || u.cancelled ? 1 : 3);
        return;
    }
    size_t to = std::min(u.sent.size(), from + adif::services::kDxqsoBatch);
    std::string file = header;
    for (size_t i = from; i < to; ++i) file += u.sent[i].adi + "\n";
    [u.w.pane setStatus:ADIFString(trf("Sending QSOs {from} to {to} of {count} to DxQSO…",
                                       {{"from", std::to_string(from + 1)}, {"to", std::to_string(to)}, {"count", std::to_string(u.sent.size())}}))
             severity:-1];
    ADIFDxqsoUpload(ADIFString(file), ^(NSInteger status, NSString *reply, NSString *error) {
        if (pu->run != run) return;
        adif::services::DxqsoReply r = adif::services::parseDxqsoReply(ADIFStd(reply), (long)status);
        if (error || !r.ok) {
            for (size_t i = from; i < to; ++i) recordResult(*pu, i, false, tr("not sent"), 2);
            pu->fatal = error ? "DxQSO: " + ADIFStd(error) + "."
                        : status == 401 || status == 403
                            ? trf("DxQSO refused the tokens (HTTP {n}): check your station token, and the vendor token DxQSO gave you.",
                                  {{"n", std::to_string(status)}})
                            : trf("DxQSO refused the upload: {why}.", {{"why", r.message}});
            dxqsoBatch(*pu, header, to);
            return;
        }
        if (!r.results.empty()) {
            for (size_t i = from; i < to; ++i) {
                const Upload::Sent &s = pu->sent[i];
                std::string band = s.row < pu->items.size() ? pu->items[s.row].band : std::string();
                const adif::services::DxqsoResult *x = adif::services::findDxqsoResult(r, s.call, s.date, s.time, band);
                if (!x) {
                    recordResult(*pu, i, false, tr("not in DxQSO's reply"), 1);
                    ++pu->unmarked;
                } else if (adif::equalsNoCase(x->action, "rejected")) {
                    recordResult(*pu, i, false, tr("rejected"), 2);
                    ++pu->invalid;
                } else {
                    bool had = adif::equalsNoCase(x->action, "updated");
                    recordResult(*pu, i, true, had ? tr("already in DxQSO (updated)") : tr("uploaded"), 3);
                    ++(had ? pu->duplicates : pu->imported);
                }
            }
        } else {
            long long n = (long long)(to - from);
            bool all = r.rejected <= 0 && r.inserted >= 0 && r.inserted + std::max(0LL, r.updated) >= n;
            for (size_t i = from; i < to; ++i) recordResult(*pu, i, all, all ? tr("in DxQSO") : tr("see below"), all ? 3 : 1);
            pu->imported += std::max(0LL, r.inserted);
            pu->duplicates += std::max(0LL, r.updated);
            pu->invalid += std::max(0LL, r.rejected);
            if (!all) pu->unmarked += n;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (pu->run == run) dxqsoBatch(*pu, header, to);
        });
    });
}

// QRZCQ (alpha): the ticked QSOs as one file, at most once a minute as it asks (adif_services.h has the source, read 2026-11-07).
// Its reply only says the file was queued (DATA_QUEUED); what QRZCQ then makes of each QSO isn't reported, so the QSOs are marked
// as sent to it.
void qrzcqSend(Upload &u, const std::string &file) {
    Upload *pu = &u;
    unsigned run = u.run;
    long long now = (long long)time(nullptr), last = settings::qrzcqLastUpload.get64();
    if (last > 0 && last <= now && now - last < adif::services::kQrzcqUploadEvery) {
        setRunning(u, false);
        [u.w.pane setStatus:ADIFString(trf("QRZCQ asks for no more than one upload a minute: upload again in {n} seconds.",
                                           {{"n", std::to_string(adif::services::kQrzcqUploadEvery - (now - last))}}))
                 severity:1];
        return;
    }
    settings::qrzcqLastUpload.set(now);
    [u.w.pane setStatus:ADIFString(trf("Sending {qsos} to QRZCQ…", {{"qsos", plural(u.sent.size(), "QSO")}})) severity:-1];
    ADIFQrzcqLogUpload(ADIFString(file), ^(NSInteger status, NSString *reply, NSString *error) {
        if (pu->run != run) return;
        adif::services::QrzcqReply r = adif::services::parseQrzcqReply(ADIFStd(reply));
        bool ok = !error && status >= 200 && status < 300 && r.ok;
        for (size_t i = 0; i < pu->sent.size(); ++i) recordResult(*pu, i, ok, ok ? tr("queued") : tr("not sent"), ok ? 3 : 2);
        std::string summary =
            ok ? trf("QRZCQ queued the {qsos} ({message}); it doesn't say QSO by QSO what it took.",
                     {{"qsos", plural(pu->sent.size(), "QSO")}, {"message", r.message}})
               : error ? "QRZCQ: " + ADIFStd(error) + "."
               : adif::equalsNoCase(r.message, "AUTH_REQUIRED") || adif::equalsNoCase(r.message, "AUTH_FAILED")
                   ? trf("QRZCQ didn't accept the callsign and logbook key ({message}): check them in Settings.", {{"message", r.message}})
                   : trf("QRZCQ refused the upload: {why}.", {{"why", r.message.empty() ? "HTTP " + std::to_string(status) : r.message}});
        finish(*pu, summary, ok ? 3 : 2);
    });
}

// World Radio League: ask how the import goes every few seconds, as its API says (adif_upload.h has the source, read
// 2026-10-25), honouring Retry-After, until it is finished, Stop is pressed, or a quarter of an hour has passed.
void wrlPoll(Upload &u, std::string importId, unsigned run, CFAbsoluteTime started) {
    Upload *pu = &u;
    ADIFWrlImportStatus(ADIFString(importId), ^(const adif::WrlImport &imp, long long retryAfter, NSString *error) {
        if (pu->run != run) return;
        if (!error && adif::wrlImportFinished(imp.status)) {
            bool all = adif::wrlImportAllIn(imp, pu->sent.size());
            bool done = imp.status == "complete" || imp.status == "complete_with_errors";
            for (size_t i = 0; i < pu->sent.size(); ++i)
                recordResult(*pu, i, all, all ? tr("uploaded") : tr("see below"), all ? 3 : done ? 1 : 2);
            std::string summary = adif::wrlImportSummary(imp);
            if (!all && done) summary += " " + tr("Records were not marked, since World Radio League doesn't say which QSOs it took.");
            finish(*pu, summary, all ? 3 : done ? 1 : 2);
            return;
        }
        if (error && retryAfter <= 0) {
            finish(*pu, ADIFStd(error) + " " +
                            tr("The file was sent: World Radio League's Activity Log shows how the import went. Records were not marked."),
                   1);
            return;
        }
        if (!error) [pu->w.pane setStatus:ADIFString(adif::wrlImportSummary(imp)) severity:-1];
        bool late = CFAbsoluteTimeGetCurrent() - started > 15 * 60;
        if (pu->cancelled || late) {
            finish(*pu, (pu->cancelled ? tr("Stopped watching.") : tr("World Radio League is still working on the import.")) + " " +
                            tr("It goes on there, and its Activity Log will show how it went; records were not marked."),
                   1);
            return;
        }
        double wait = std::max<double>(ADIFLookupFakeMode() ? 0.1 : 3, (double)retryAfter);  // "every few seconds is plenty"
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(),
                       ^{ wrlPoll(*pu, importId, run, started); });
    });
}

void recordResult(Upload &u, size_t i, bool ok, const std::string &text, int severity) {
    u.sent[i].ok = ok;
    [u.w.pane.table setCell:text row:(NSInteger)u.sent[i].row column:kColResult];
    [u.w.pane.table setRowSeverity:severity row:(NSInteger)u.sent[i].row];
}

// HRDLog: one QSO; an update of one HRDLog doesn't have ("Unable to find QSO") is sent as new.
void hrdlogSend(Upload &u, size_t i, bool update, void (^later)(void)) {
    Upload *pu = &u;
    unsigned run = u.run;
    ADIFHrdlogSend(ADIFString(u.sent[i].adi), update ? ADIFString(u.sent[i].key) : nil, ^(const adif::HrdlogReply &r, NSString *error) {
        if (pu->run != run) return;
        if (error) {
            recordResult(*pu, i, false, trf("not sent: {why}", {{"why", ADIFStd(error)}}), 2);
            pu->fatal = trf("Stopped: {why}.", {{"why", ADIFStd(error)}});
        } else if (r.notFound && update) {
            hrdlogSend(*pu, i, false, later);
            return;
        } else if (r.ok) {
            recordResult(*pu, i, true, update ? tr("replaced") : tr("uploaded"), 3);
        } else if (r.duplicate) {
            recordResult(*pu, i, true, tr("already in the log"), 3);
        } else if (r.unknownUser) {
            recordResult(*pu, i, false, tr("refused"), 2);
            pu->fatal = tr("HRDLog.net doesn't know this callsign and upload code: check them in Settings.");
        } else {
            recordResult(*pu, i, false, trf("rejected: {why}", {{"why", r.message.empty() ? tr("no result") : r.message}}), 2);
        }
        later();
    });
}

// HamQTH: one QSO; a replacement of one HamQTH doesn't have (404) is sent as new.
void hamqthSend(Upload &u, size_t i, bool replace, void (^later)(void)) {
    Upload *pu = &u;
    unsigned run = u.run;
    std::string json = u.sent[i].json;
    if (!replace) {  // a POST has no "original"
        size_t at = json.rfind(",\"original\":");
        if (at != std::string::npos) json = json.substr(0, at) + "}";
    }
    ADIFHamqthSendQso(ADIFString(json), replace, ^(NSInteger status, NSString *detail, NSString *error) {
        if (pu->run != run) return;
        std::string why = ADIFStd(detail);
        if (error) {
            recordResult(*pu, i, false, trf("not sent: {why}", {{"why", ADIFStd(error)}}), 2);
            pu->fatal = trf("Stopped: {why}.", {{"why", ADIFStd(error)}});
        } else if (status == 404 && replace) {
            hamqthSend(*pu, i, false, later);
            return;
        } else if (status == 201 || status == 200) {
            recordResult(*pu, i, true, replace ? tr("replaced") : tr("uploaded"), 3);
        } else if (status == 409) {
            recordResult(*pu, i, true, tr("already in the log"), 3);
        } else if (status == 403) {
            recordResult(*pu, i, false,
                         trf("refused: {why}", {{"why", why.empty() ? tr("the log of a callsign you don't manage on HamQTH") : why}}), 2);
        } else if (status == 401) {
            recordResult(*pu, i, false, tr("refused"), 2);
            pu->fatal = tr("HamQTH did not accept the sign-in: check the callsign and password in Settings.");
        } else {
            recordResult(*pu, i, false,
                         why.empty() ? trf("rejected (HTTP {status})", {{"status", std::to_string((long)status)}})
                                     : trf("rejected: {why}", {{"why", why}}),
                         2);
        }
        later();
    });
}

// QRZ, eQSL, HRDLog and HamQTH take one QSO per request (the QRZ Logbook API's INSERT "is a single record operation"; it has no
// batch insert, checked 2026-10-10), and Wavelog's QSOs go one a request too. QRZ uploads go three at a time; the others one after
// another, a quarter of a second apart.
void sendNext(Upload &u) {
    if (u.cancelled || !u.fatal.empty() || u.next >= u.sent.size()) {
        if (u.inFlight) return;  // the last answers are still coming
        size_t ok = 0;
        for (const Upload::Sent &s : u.sent) ok += s.ok;
        std::string summary = u.fatal.empty() ? (u.cancelled ? tr("Stopped.") + " " : "") +
                                                    trf("Sent {n} of {count} to {service}.",
                                                        {{"n", std::to_string(ok)}, {"count", std::to_string(u.sent.size())},
                                                         {"service", adif::uploadServiceName(u.service)}})
                                              : u.fatal + " " + trf("Sent {n} before that.", {{"n", std::to_string(ok)}});
        finish(u, summary, !u.fatal.empty() ? 2 : ok == u.sent.size() ? 3 : 1);
        return;
    }
    const bool qrz = u.service == adif::UploadService::QRZ;
    const size_t limit = qrz ? 3 : 1;
    if (u.inFlight >= limit) return;
    size_t i = u.next++;
    ++u.inFlight;
    [u.w.pane setStatus:ADIFString(trf(qrz ? "Sending {n} of {count}: {call} (3 at a time)…" : "Sending {n} of {count}: {call}…",
                                       {{"n", std::to_string(i + 1)}, {"count", std::to_string(u.sent.size())}, {"call", u.sent[i].call}}))
             severity:-1];
    Upload *pu = &u;
    unsigned run = u.run;
    auto later = ^{
        if (pu->run != run) return;
        --pu->inFlight;
        if (qrz) sendNext(*pu);
        else dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ sendNext(*pu); });
    };
    if (qrz) sendNext(u);  // fill the other slots
    if (qrz) {
        // M (changed since upload), or sending again one already uploaded: replace QRZ's copy.
        bool replace = u.items[u.sent[i].row].replace || u.items[u.sent[i].row].done;
        ADIFQrzLogbookInsert(ADIFString(u.sent[i].adi), replace, ^(NSString *reply, NSString *error) {
            if (error) {
                recordResult(*pu, i, false, trf("not sent: {why}", {{"why", ADIFStd(error)}}), 2);
                pu->fatal = trf("Stopped: {why}.", {{"why", ADIFStd(error)}});
            } else {
                adif::QrzReply q = adif::parseQrzReply(ADIFStd(reply));
                if (q.ok())
                    recordResult(*pu, i, true, trf(q.result == "REPLACE" ? "replaced (LOGID {id})" : "uploaded (LOGID {id})", {{"id", q.logid}}), 3);
                else if (q.duplicate()) recordResult(*pu, i, true, tr("already in the logbook"), 3);
                else if (q.result == "AUTH") {
                    // "API Access lacked sufficient privileges"; INSERT is "subscription required" (QRZ's guide, 2025-03-07).
                    recordResult(*pu, i, false, tr("refused"), 2);
                    pu->fatal = tr("QRZ.com refused the upload: the key's API access lacks the privileges (AUTH). QRZ.com's guide says "
                                   "uploads through the Logbook API need a subscription.");
                } else if (q.result.empty()) {
                    recordResult(*pu, i, false, tr("refused"), 2);
                    pu->fatal = (q.reason.empty() ? tr("QRZ.com refused the upload.")
                                                  : trf("QRZ.com refused the upload: {why}.", {{"why", q.reason}})) + " " +
                                tr("Check the API key in Settings.");
                } else {
                    recordResult(*pu, i, false, trf("rejected: {why}", {{"why", q.reason}}), 2);
                }
            }
            later();
        });
    } else if (u.service == adif::UploadService::HRDLog) {
        hrdlogSend(u, i, u.sent[i].replace, later);
    } else if (u.service == adif::UploadService::HamQTH) {
        hamqthSend(u, i, u.sent[i].replace, later);
    } else if (u.service == adif::UploadService::Wavelog) {
        wavelogSend(u, i, later);
    } else {
        std::string file = u.sent[i].adi;
        ADIFEqslUpload(ADIFString(file), @"adiflint.adi", ^(NSString *reply, NSString *error) {
            if (error) {
                recordResult(*pu, i, false, trf("not sent: {why}", {{"why", ADIFStd(error)}}), 2);
                pu->fatal = trf("Stopped: {why}.", {{"why", ADIFStd(error)}});
            } else {
                adif::EqslReply e = adif::parseEqslReply(ADIFStd(reply));
                if (!e.errors.empty()) {
                    recordResult(*pu, i, false, trf("error: {why}", {{"why", e.errors.front()}}), 2);
                    pu->fatal = "eQSL: " + e.errors.front() + ".";  // sign-in or service errors stop the run
                } else if (e.added == 1) {
                    recordResult(*pu, i, true, tr("uploaded"), 3);
                } else if (e.duplicate) {
                    recordResult(*pu, i, true, tr("already on eQSL"), 3);
                } else {
                    recordResult(*pu, i, false, trf("rejected: {why}", {{"why", e.warnings.empty() ? tr("no result") : e.warnings.front()}}), 2);
                }
            }
            later();
        });
    }
}

#pragma mark - Starting an upload

void startUpload(Upload &u) {
    if (u.running) return;
    try {
        NppHandle h = scintilla();
        // Send only what the list showed. Made again, the list keeps the user's ticks, so that a second press sends no QSO unticked.
        if (buffer() != u.buffer || !current(h, u.planned)) {
            plan(u, true);
            [u.w.pane setNotWritten:T(@"The log changed; check the list, then Upload again.")];
            return;
        }
        const adif::LintResult &r = lint(h);
        std::string_view text = adifhost::text(h);
        std::vector<bool> ticks = [u.w.pane.table ticked];
        u.sent.clear();
        u.sentFrom = adif::records(text, r.model);
        std::map<int, long> recordOf;  // group -> its index in sentFrom
        for (size_t k = 0; k < u.sentFrom.size(); ++k) recordOf[u.sentFrom[k].group] = (long)k;
        u.next = u.inFlight = 0;
        ++u.run;
        u.fatal.clear();
        u.cancelled = false;
        if (u.station) u.stationId = u.station.selectedItem.representedObject ?: @"";
        u.imported = u.duplicates = u.invalid = u.unmarked = 0;
        u.lockedUntil.clear();
        std::string nick = u.nickname ? ADIFStd(u.nickname.stringValue) : std::string();
        if (u.nickname) settings::eqslNickname.set(nick);
        std::string header = adif::uploadFile(text, r.model, {}, ADIFLINT_VERSION, utcNow("%Y%m%d %H%M%S"));
        for (size_t row = 0; row < u.items.size() && row < ticks.size(); ++row) {
            const adif::UploadItem &i = u.items[row];
            if (!ticks[row] || !i.problem.empty()) continue;
            if (i.group < 0 || (size_t)i.group >= r.model.groups.size() ||
                !adif::equalsNoCase(adif::groupValue(text, r.model, r.model.groups[(size_t)i.group], "CALL"), i.call)) {
                plan(u, true);
                [u.w.pane setNotWritten:T(@"The log changed; check the list, then Upload again.")];
                return;
            }
            Upload::Sent s;
            s.row = row;
            s.group = i.group;
            s.record = recordOf.count(i.group) ? recordOf[i.group] : -1;
            s.call = i.call;
            s.date = i.date;
            s.time = i.time;
            s.adi = adif::recordAdi(text, r.model, i.group);
            s.replace = i.replace || i.done;  // M (changed since upload), or sending again one already uploaded
            if (u.service == adif::UploadService::HRDLog) s.key = adif::qsoKeyAdi(text, r.model, i.group);
            if (u.service == adif::UploadService::HamQTH) s.json = adif::hamqthQsoJson(text, r.model, i.group, true);
            if (u.service == adif::UploadService::EQSL) {
                if (!nick.empty())
                    s.adi.insert(s.adi.size() - 5, adif::makeSpecifier("APP_EQSL_QTH_NICKNAME", nick, adif::LengthUnit::Bytes, true) + " ");
                s.adi = header + s.adi + "\n";
            }
            u.sent.push_back(s);
            [u.w.pane.table setCell:"" row:(NSInteger)row column:kColResult];
        }
        if (u.sent.empty()) {
            [u.w.pane setStatus:@"Nothing is ticked." severity:1];
            return;
        }
        setRunning(u, true);
        Upload *pu = &u;
        std::vector<int> groups;
        for (const Upload::Sent &s : u.sent) groups.push_back(s.group);
        switch (u.service) {
            case adif::UploadService::QRZ:
            case adif::UploadService::EQSL:
            case adif::UploadService::HRDLog:
            case adif::UploadService::HamQTH: sendNext(u); break;
            case adif::UploadService::Wavelog: {
                NSString *station = u.station.selectedItem.representedObject;
                if (!station.length) {
                    setRunning(u, false);
                    [u.w.pane setStatus:@"Choose the Wavelog station location to add the QSOs to (Refresh asks Wavelog for them)." severity:2];
                    return;
                }
                settings::wavelogStation.set(ADIFStd(station));
                sendNext(u);
                break;
            }
            case adif::UploadService::EqslInfo:
                eqslInfoBatch(u, adif::uploadFile(text, r.model, {}, ADIFLINT_VERSION, utcNow("%Y%m%d %H%M%S")), 0);
                break;
            case adif::UploadService::DxQSO:
                dxqsoBatch(u, adif::uploadFile(text, r.model, {}, ADIFLINT_VERSION, utcNow("%Y%m%d %H%M%S")), 0);
                break;
            case adif::UploadService::QRZCQ:
                qrzcqSend(u, adif::uploadFile(text, r.model, groups, ADIFLINT_VERSION, utcNow("%Y%m%d %H%M%S")));
                break;
            case adif::UploadService::ClubsOTA: {
                auto logs = std::make_shared<std::vector<adif::services::ParkLog>>(adif::services::clubsotaParkLogs(text, r.model, groups));
                clubsotaLogs(u, logs, adif::uploadFile(text, r.model, {}, ADIFLINT_VERSION, utcNow("%Y%m%d %H%M%S")), 0,
                             std::make_shared<std::map<int, int>>());
                break;
            }
            case adif::UploadService::ClubLog: {
                std::string call = ADIFStd(u.callsign.stringValue);
                for (char &c : call) c = (char)std::toupper((unsigned char)c);
                if (call.empty()) {
                    setRunning(u, false);
                    [u.w.pane setStatus:@"Enter the Club Log callsign to upload into." severity:2];
                    return;
                }
                settings::clublogCall.set(call);
                clublogBatch(u, call, 0, 0);
                break;
            }
            case adif::UploadService::WRL: {
                std::string file = adif::uploadFile(text, r.model, groups, ADIFLINT_VERSION, utcNow("%Y%m%d %H%M%S"));
                if ((long long)file.size() > adif::kWrlMaxBytes) {
                    setRunning(u, false);
                    [u.w.pane setStatus:ADIFString(
                        trf("The file would be {size} MB, and World Radio League takes up to 10 MB at a time: tick fewer QSOs.",
                            {{"size", std::to_string((file.size() + 524288) / 1048576)}}))
                             severity:2];
                    return;
                }
                [u.w.pane setStatus:ADIFString(trf("Starting an import of {qsos} at World Radio League…", {{"qsos", plural(groups.size(), "QSO")}}))
                           severity:-1];
                unsigned run = u.run;
                NSString *adi = ADIFString(file);
                ADIFWrlStartImport(^(const adif::WrlImport &imp, NSString *error) {
                    if (pu->run != run) return;
                    if (error || pu->cancelled) {
                        for (size_t i = 0; i < pu->sent.size(); ++i) recordResult(*pu, i, false, tr("not sent"), error ? 2 : 1);
                        finish(*pu, error ? ADIFStd(error) : tr("Stopped before the file was sent; nothing was imported."), error ? 2 : 1);
                        return;
                    }
                    [pu->w.pane setStatus:ADIFString(trf("Sending {qsos} to World Radio League…", {{"qsos", plural(pu->sent.size(), "QSO")}}))
                                 severity:-1];
                    std::string importId = imp.id;
                    ADIFWrlUploadFile(ADIFString(imp.uploadUrl), adi, ^(NSString *err) {
                        if (pu->run != run) return;
                        if (err) {
                            for (size_t i = 0; i < pu->sent.size(); ++i) recordResult(*pu, i, false, tr("not sent"), 2);
                            finish(*pu, trf("The file did not reach World Radio League ({why}), so nothing was imported: Upload again to retry.",
                                            {{"why", ADIFStd(err)}}),
                                   2);
                            return;
                        }
                        for (size_t i = 0; i < pu->sent.size(); ++i) recordResult(*pu, i, false, tr("sent, being imported"), -1);
                        wrlPoll(*pu, importId, run, CFAbsoluteTimeGetCurrent());
                    });
                });
                break;
            }
            case adif::UploadService::LoTW: {
                std::string tq = tqsl::tqslPath();
                std::string loc = ADIFStd(u.location.stringValue);
                if (tq.empty() || access(tq.c_str(), X_OK) != 0) {
                    setRunning(u, false);
                    [u.w.pane setStatus:@"TQSL was not found. Install it from lotw.arrl.org, or choose where it is." severity:2];
                    return;
                }
                if (loc.empty()) {
                    setRunning(u, false);
                    [u.w.pane setStatus:@"Enter the TQSL Station Location to sign with (as named in TQSL)." severity:2];
                    return;
                }
                settings::setTextNamed(lastLocationKey(), loc);
                std::string call = certificateCall(u);
                settings::setTextNamed(lastCallKey(), call);
                std::string file = adif::uploadFile(text, r.model, groups, ADIFLINT_VERSION, utcNow("%Y%m%d %H%M%S"));
                NSString *tmp = [NSTemporaryDirectory()
                    stringByAppendingPathComponent:[NSString stringWithFormat:@"adiflint-lotw-%@.adi", [NSUUID UUID].UUIDString]];
                if (![[NSData dataWithBytes:file.data() length:file.size()] writeToFile:tmp atomically:YES]) {
                    setRunning(u, false);
                    [u.w.pane setStatus:@"Could not write the file for TQSL." severity:2];
                    return;
                }
                chmod(tmp.fileSystemRepresentation, 0600);
                u.tqslFile = tmp;
                [u.w.pane setStatus:ADIFString(trf("TQSL is signing and uploading {qsos}…", {{"qsos", plural(groups.size(), "QSO")}})) severity:-1];
                // TQSL's command line (adif_upload.h has the source): -x batch, -d no date dialog, -u upload, -a compliant: sign valid
                // QSOs, skip duplicates and out-of-range ones.
                NSMutableArray *args = [@[ @"-x", @"-d", @"-u", @"-a", @"compliant", @"-l", ADIFString(loc) ] mutableCopy];
                // -c: sign with this callsign's certificate (and the location's DXCC entity) in place of the location's callsign.
                if (!call.empty()) [args addObjectsFromArray:@[ @"-c", ADIFString(call) ]];
                // TQSL's documented -p: the certificate's own passphrase (asked for when a profile chose it), else, for a certificate
                // with none saved, the one TQSL password 1.10 and earlier kept for every certificate.
                std::string signer = call;
                if (signer.empty())
                    for (const adif::TqslLocation &l : tqsl::tqslStationData())
                        if (l.name == loc) signer = l.get("CALL");
                NSString *pw = ADIFTqslPassphrase(ADIFString(signer)) ?: ADIFTqslPassword();
                if (pw) [args addObjectsFromArray:@[ @"-p", pw ]];
                [args addObject:tmp];
                runTqsl(tq, args, &u,
                        ^(int code, NSString *output) {
                            [[NSFileManager defaultManager] removeItemAtPath:tmp error:nil];
                            pu->tqslFile = nil;
                            if (code == kTqslSignalled || (pu->cancelled && code != 0)) {  // stopped: what TQSL sent is unknown
                                for (size_t i = 0; i < pu->sent.size(); ++i) recordResult(*pu, i, false, tr("stopped"), 1);
                                finish(*pu, tr("Stopped. TQSL may have sent some QSOs before it ended; none is marked, as it doesn't say "
                                               "which."),
                                       1);
                                return;
                            }
                            std::string out = ADIFStd([output stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]);
                            out = adif::shortenedTail(out, 603);  // "…" and its last 600 bytes, cut between letters
                            bool ok = code == 0;
                            for (size_t i = 0; i < pu->sent.size(); ++i)
                                recordResult(*pu, i, ok, ok ? tr("uploaded") : tr("see below"), ok ? 3 : code == 9 || code == 8 ? 1 : 2);
                            std::string meaning = code < 0 ? ADIFStd(output) : adif::tqslExitMeaning(code);
                            std::string summary = "TQSL: " + meaning + "." +
                                                  (!ok && code >= 0 && !out.empty() ? " " + trf("Its report: {report}", {{"report", out}}) : "") +
                                                  (code == 8 || code == 9
                                                       ? " " + tr("Records were not marked, since TQSL does not say which QSOs it skipped.")
                                                       : "");
                            finish(*pu, summary, ok ? 3 : code == 9 ? 1 : 2);
                        });
                break;
            }
        }
    } catch (...) {
        setRunning(u, false);
        [u.w.pane setStatus:@"Something went wrong preparing the upload." severity:2];
    }
}

#pragma mark - The window of a service

// The window for `s`, opened or brought forward, its list planned (unless a run is going or its end not yet seen).
void showUpload(adif::UploadService s) {
    Upload &u = up(s);
    u.service = s;
    if (!u.w) {
        NSString *title = [NSString stringWithFormat:T(@"Upload to %s"), adif::uploadServiceName(s)];
        if (s == adif::UploadService::LoTW) title = N(@"Upload to LoTW (TQSL)");
        // Each service's window by an id of its own, which its frame is kept under (TaskWindow.h): in UploadService's order.
        static const char *const kIds[] = {"qrz", "lotw", "clublog", "eqsl", "wrl", "hrdlog", "hamqth", "eqslinfo", "clubsota", "wavelog",
                                           "dxqso", "qrzcq"};
        static_assert(std::size(kIds) == adif::kUploadServices);
        ADIFTaskWindow *w = [[ADIFTaskWindow alloc] initWithTitle:title identifier:[NSString stringWithFormat:@"upload.%s.window", kIds[(size_t)s]]
                                                             size:NSMakeSize(860, 560) headline:NO];
        u.w = w;
        Upload *pu = &u;
        [w.pane addOptionRow:@[ ADIFLabel(@"Upload to:"), families::popup(families::kUpload, (NSInteger)s) ]];
        if (s != adif::UploadService::LoTW) {
            u.account = ADIFLabel(@"");
            u.account.lineBreakMode = NSLineBreakByTruncatingTail;
            NSButton *settings = [NSButton buttonWithTitle:T(@"Settings…") target:nil action:nil];
            ADIFOnAction(settings, ^{ openAccountSettings(s); });
            [w.pane addOptionRow:@[ ADIFLabel(@"Account:"), u.account, settings ]];
        }
        if (s == adif::UploadService::ClubsOTA) {
            NSTextField *note = ADIFLabel(@"Only QSOs from parks you activated are listed. Each park's QSOs go as one log; "
                                          @"clubsota.app lets you withdraw or replace a log for 30 days, then locks it.");
            note.textColor = NSColor.secondaryLabelColor;
            [w.pane addOptionRow:@[ note ]];
        }
        if (s == adif::UploadService::Wavelog) {
            u.station = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
            u.station.identifier = @"wavelog.station";
            u.station.toolTip = T(@"The station location in your Wavelog the QSOs are added to");
            ADIFOnAction(u.station, ^{ settings::wavelogStation.set(ADIFStd(pu->station.selectedItem.representedObject ?: @"")); });
            [w.pane addOptionRow:@[ ADIFLabel(@"Station location:"), u.station ]];
        }
        if (s == adif::UploadService::QRZCQ) {
            NSTextField *note = ADIFLabel(@"QRZCQ calls this upload alpha (\"use at your own risk\") and asks for no more than one upload "
                                          @"a minute. It queues the file and doesn't say what it took, QSO by QSO.");
            note.textColor = NSColor.secondaryLabelColor;
            [w.pane addOptionRow:@[ note ]];
        }
        if (s == adif::UploadService::DxQSO) {
            NSTextField *note = ADIFLabel(@"DxQSO may pass the QSOs on to LoTW and QRZ.com Logbook, as your DxQSO settings say.");
            note.textColor = NSColor.secondaryLabelColor;
            [w.pane addOptionRow:@[ note ]];
        }
        if (s == adif::UploadService::EqslInfo) {
            NSTextField *note = ADIFLabel(@"eQSL.info is a different service from eQSL.cc: QSOs sent here don't reach eQSL.cc.");
            note.textColor = NSColor.secondaryLabelColor;
            [w.pane addOptionRow:@[ note ]];
        }
        if (s == adif::UploadService::ClubLog) {
            u.callsign = ADIFTextField(@"e.g. K1ABC", 120);
            [w.pane addOptionRow:@[ ADIFLabel(@"Upload into the Club Log log for callsign:"), u.callsign ]];
        }
        if (s == adif::UploadService::EQSL) {
            u.nickname = ADIFTextField(@"optional", 160);
            u.nickname.stringValue = ADIFString(settings::eqslNickname.get());
            u.nickname.toolTip = T(@"Only when you have several eQSL accounts with the same callsign: the QTH Nickname of the "
                                 @"one to upload into (sent as APP_EQSL_QTH_NICKNAME).");
            [w.pane addOptionRow:@[ ADIFLabel(@"QTH Nickname:"), u.nickname ]];
        }
        if (s == adif::UploadService::LoTW) {
            u.tqsl = ADIFLabel(@"");
            u.tqsl.lineBreakMode = NSLineBreakByTruncatingMiddle;
            [u.tqsl.widthAnchor constraintLessThanOrEqualToConstant:460].active = YES;
            NSButton *choose = [NSButton buttonWithTitle:T(@"Choose…") target:nil action:nil];
            ADIFOnAction(choose, ^{
                auto chosen = ^(std::string p) {
                    if (p.empty()) return;
                    if (p.size() > 4 && p.substr(p.size() - 4) == ".app") p += "/Contents/MacOS/tqsl";
                    settings::tqslPath.set(p);
                    plan(*pu);
                };
                if (const char *env = getenv("ADIFLINT_TEST_OPEN_FILE")) return chosen(env);
                NSOpenPanel *op = [NSOpenPanel openPanel];
                op.message = T(@"Choose TQSL (tqsl.app)");
                op.directoryURL = [NSURL fileURLWithPath:@"/Applications"];
                op.treatsFilePackagesAsDirectories = NO;
                ui::runPanel(op, pu->w.window, ^(NSURL *url) { chosen(url ? ADIFStd(url.path) : std::string()); });
            });
            [w.pane addOptionRow:@[ ADIFLabel(@"TQSL:"), u.tqsl, choose ]];
            u.location = ADIFComboBox(tqslLocations(), 220);
            u.location.stringValue = ADIFString(offeredLocation());
            u.locationFor = lastLocationKey();
            u.location.placeholderString = T(@"as named in TQSL");
            u.location.identifier = @"lotw.location";
            ADIFOnAction(u.location, ^{ plan(*pu, true); });
            [w.pane addOptionRow:@[ ADIFLabel(@"Station Location:"), u.location ]];
            u.certificate = ADIFComboBox(@[], 150);
            u.certificate.stringValue = ADIFString(offeredCertificate());
            u.certificate.placeholderString = T(@"the location's call");
            u.certificate.identifier = @"lotw.certificate";
            ADIFOnAction(u.certificate, ^{ plan(*pu, true); });
            [w.pane addOptionRow:@[ ADIFLabel(@"Certificate:"), u.certificate,
                                    ADIFLabel(@"(the callsign certificate TQSL signs with, if not the location's own)") ]];
        }
        u.includeDone = ADIFCheckbox(@"Also list QSOs already sent", NO);
        u.selectionOnly = ADIFCheckbox(@"Only the records in the editor selection", NO);
        ADIFOnAction(u.includeDone, ^{ plan(*pu); });
        ADIFOnAction(u.selectionOnly, ^{ plan(*pu); });
        [w.pane addOptionRow:@[ u.includeDone, u.selectionOnly ]];
        [w.pane.table setColumns:std::vector<ADIFRecordsColumn>{{"record", "Record", 56}, {"call", "Call", 84}, {"date", "Date", 80},
                                                                {"time", "Time", 56}, {"band", "Band", 50}, {"mode", "Mode", 60},
                                                                {"status", "Status", 140}, {"result", "Result", 250}}
            checkboxes:YES
              sortable:NO];
        u.refresh = [w.pane addButton:@"Refresh" trailing:NO action:^{
            if (pu->running) return;
            if (pu->station) loadWavelogStations(*pu);
            plan(*pu);
        }];
        [w.pane addButton:@"Tick All" trailing:NO action:^{ [pu->w.pane.table setAllTicked:YES]; }];
        [w.pane addButton:@"Untick All" trailing:NO action:^{ [pu->w.pane.table setAllTicked:NO]; }];
        [w.pane addButton:@"Copy ADIF" trailing:NO action:^{
            try {
                NppHandle h = scintilla();
                const adif::LintResult &r = lint(h);
                std::vector<bool> ticks = [pu->w.pane.table ticked];
                std::vector<int> groups;
                for (size_t i = 0; i < pu->items.size() && i < ticks.size(); ++i)
                    if (ticks[i] && pu->items[i].problem.empty()) groups.push_back(pu->items[i].group);
                std::string file = adif::uploadFile(adifhost::text(h), r.model, groups, ADIFLINT_VERSION, utcNow("%Y%m%d %H%M%S"));
                NSPasteboard *pb = clipboard::pasteboard();
                [pb clearContents];
                [pb setString:ADIFString(file) forType:NSPasteboardTypeString];
                [pu->w.pane setStatus:ADIFString(trf("Copied the ADIF of the {qsos}, as it would be sent (without passwords or keys).",
                                                     {{"qsos", plural(groups.size(), "ticked QSO")}}))
                              severity:-1];
            } catch (...) {
            }
        }];
        u.stop = [w.pane addButton:@"Stop" trailing:YES action:^{
            pu->cancelled = true;
            if (pu->task.running) [pu->task terminate];
        }];
        u.upload = [w.pane addButton:@"Upload" trailing:YES action:^{ startUpload(*pu); }];
        [w.pane setDefaultButton:u.upload];
        w.pane.table.onTicksChanged = ^{ updateUploadButton(*pu); };
        // Closing the window leaves a run going (Stop stops it): it ends as it would, marks what was taken, and the window opened
        // again shows how it ended.
        setRunning(u, false);
    }
    if (u.callsign && !u.callsign.stringValue.length) {
        std::string call = settings::clublogCall.get();
        if (call.empty()) {
            try {
                NppHandle h = scintilla();
                for (const adif::Record &r : adif::records(adifhost::text(h), lint(h).model))
                    if (!(call = adif::stationCall(r)).empty()) break;
            } catch (...) {
            }
        }
        u.callsign.stringValue = ADIFString(call);
    }
    if (u.station && !u.stationsAsked && !u.running) loadWavelogStations(u);
    if (!u.running && !u.unseen) plan(u);
    u.unseen = false;
    [u.w show];
}

// For the whole log: the Logbook's QSOs let go, unless a run is sending them.
void openUpload(adif::UploadService s) {
    if (!up(s).running) up(s).only.clear();
    showUpload(s);
}

#pragma mark - Uploads & Confirmations: every service at a glance

struct Overview {
    ADIFTaskWindow *w = nil;
    NSButton *upload = nil, *download = nil;
} overview;

// Rows in the families' popup order; the label as the Upload popup names it.
const adif::UploadService kServiceOrder[] = {adif::UploadService::QRZ,      adif::UploadService::LoTW,     adif::UploadService::ClubLog,
                                             adif::UploadService::EQSL,     adif::UploadService::WRL,      adif::UploadService::HRDLog,
                                             adif::UploadService::HamQTH,   adif::UploadService::EqslInfo, adif::UploadService::ClubsOTA,
                                             adif::UploadService::Wavelog,  adif::UploadService::DxQSO,    adif::UploadService::QRZCQ};
const char *serviceLabel(adif::UploadService s) {
    switch (s) {
        case adif::UploadService::QRZ: return "QRZ.com Logbook";
        case adif::UploadService::LoTW: return "LoTW (TQSL)";
        case adif::UploadService::ClubLog: return "Club Log";
        case adif::UploadService::EQSL: return "eQSL";
        case adif::UploadService::WRL: return "World Radio League";
        case adif::UploadService::HRDLog: return "HRDLog.net";
        case adif::UploadService::HamQTH: return "HamQTH";
        case adif::UploadService::EqslInfo: return "eQSL.info";
        case adif::UploadService::ClubsOTA: return "ClubsOTA";
        case adif::UploadService::Wavelog: return "Wavelog";
        case adif::UploadService::DxQSO: return "DxQSO";
        case adif::UploadService::QRZCQ: return "QRZCQ";
    }
    return "";
}
// Services with no confirmations to download.
bool noConfirmations(adif::UploadService s) {
    return s != adif::UploadService::QRZ && s != adif::UploadService::LoTW && s != adif::UploadService::EQSL;
}
// Services ADIF Lint downloads from: the three with confirmations, and eQSL.info's and DxQSO's QSOs.
bool hasDownload(adif::UploadService s) {
    return !noConfirmations(s) || s == adif::UploadService::EqslInfo || s == adif::UploadService::DxQSO;
}
// When a service's confirmations were last downloaded; nullptr for one ADIF Lint doesn't download from.
const settings::Text *lastDownload(adif::UploadService s) {
    switch (s) {
        case adif::UploadService::QRZ: return &settings::lastDownloadQRZ;
        case adif::UploadService::LoTW: return &settings::lastDownloadLoTW;
        case adif::UploadService::EQSL: return &settings::lastDownloadEQSL;
        case adif::UploadService::EqslInfo: return &settings::lastDownloadEqslInfo;
        case adif::UploadService::DxQSO: return &settings::lastDownloadDxqso;
        default: return nullptr;
    }
}

adif::UploadService serviceSelected() {
    std::vector<NSInteger> sel = [overview.w.pane.table selectedRows];
    NSInteger row = sel.empty() ? -1 : sel.front();
    return row >= 0 && row < (NSInteger)std::size(kServiceOrder) ? kServiceOrder[row] : adif::UploadService::QRZ;
}

void overviewButtons() {
    std::vector<NSInteger> sel = [overview.w.pane.table selectedRows];
    bool any = !sel.empty();
    overview.upload.enabled = any;
    overview.download.enabled = any && hasDownload(serviceSelected());
}

void overviewRefresh() {
    if (!overview.w) return;
    try {
        NppHandle h = scintilla();
        const adif::LintResult &r = lint(h);
        std::string_view text = adifhost::text(h);
        [overview.w.pane setTarget:TF(@"Log: {name}", @{@"name" : ADIFString(documentName())})];
        std::vector<std::vector<std::string>> rows;
        std::vector<int> sev;
        std::vector<std::string> keys;
        std::string waiting;
        for (adif::UploadService s : kServiceOrder) {
            adif::ServiceSummary sum = adif::serviceSummary(text, r.model, s);
            bool account = uploads::hasAccount(s);
            std::string last = lastDownload(s) ? lastDownload(s)->get() : "";
            rows.push_back({serviceLabel(s), account ? tr("saved") : tr("none"), std::to_string(sum.toUpload),
                            sum.modified ? std::to_string(sum.modified) : "", std::to_string(sum.uploaded),
                            sum.problems ? std::to_string(sum.problems) : "",
                            noConfirmations(s) ? "—" : std::to_string(sum.confirmed), adif::displayDate(sum.lastUpload),
                            !hasDownload(s) ? "—" : last.empty() ? tr("never") : last});
            sev.push_back(!account ? 0 : sum.toUpload ? 1 : 3);
            keys.push_back(serviceLabel(s));
            if (sum.toUpload)
                waiting += (waiting.empty() ? "" : ", ") +
                           trf("{n} for {service}", {{"n", std::to_string(sum.toUpload)}, {"service", adif::uploadServiceName(s)}});
        }
        [overview.w.pane.table setRows:rows severities:sev keys:keys ticks:std::vector<bool>() keepTicks:NO];
        std::string st = !adif::recordCount(r.model) ? tr("This document has no ADIF records.")
                         : waiting.empty()           ? tr("Everything is uploaded.")
                                                     : trf("QSOs waiting: {list}.", {{"list", waiting}});
        st += " " + tr("Select a service, then Upload… (it lists what would be sent first) or Download… (it lists what would "
                       "change first). LoTW, QRZ.com Logbook and eQSL have confirmations to download; eQSL.info and DxQSO have your QSOs.");
        [overview.w.pane setStatus:ADIFString(st) severity:-1];
        overviewButtons();
    } catch (...) {
    }
}

void overviewOpen(bool download) {
    adif::UploadService s = serviceSelected();
    if (!download) {
        openUpload(s);
        return;
    }
    switch (s) {
        case adif::UploadService::QRZ: imports::cmdImportQrzLogbook(); break;
        case adif::UploadService::LoTW: imports::cmdImportLotw(); break;
        case adif::UploadService::EQSL: imports::cmdImportEqsl(); break;
        case adif::UploadService::EqslInfo: imports::cmdImportEqslInfo(); break;
        case adif::UploadService::DxQSO: imports::cmdImportDxqso(); break;
        default: break;
    }
}

}  // namespace

#pragma mark - The entries

namespace uploads {

void openUploadFor(adif::UploadService s, const std::vector<adif::Record> &records) {
    Upload &u = up(s);
    if (!u.running) {
        u.only = records;
        u.onlyBuffer = buffer();
    }
    showUpload(s);  // planned for them there
}

void cmdUploadQrz() { openUpload(adif::UploadService::QRZ); }
void cmdUploadLotw() { openUpload(adif::UploadService::LoTW); }
void cmdUploadClubLog() { openUpload(adif::UploadService::ClubLog); }
void cmdUploadEqsl() { openUpload(adif::UploadService::EQSL); }
void cmdUploadWrl() { openUpload(adif::UploadService::WRL); }
void cmdUploadHrdlog() { openUpload(adif::UploadService::HRDLog); }
void cmdUploadHamqth() { openUpload(adif::UploadService::HamQTH); }
void cmdUploadEqslInfo() { openUpload(adif::UploadService::EqslInfo); }
void cmdUploadClubsota() { openUpload(adif::UploadService::ClubsOTA); }
void cmdUploadWavelog() { openUpload(adif::UploadService::Wavelog); }
void cmdUploadDxqso() { openUpload(adif::UploadService::DxQSO); }
void cmdUploadQrzcq() { openUpload(adif::UploadService::QRZCQ); }

void cmdUploadsAndConfirmations() {
    if (!overview.w) {
        ADIFTaskWindow *w = [[ADIFTaskWindow alloc] initWithTitle:@"Uploads & Confirmations" identifier:@"uploads.window"
                                                             size:NSMakeSize(900, 330) headline:NO];
        overview.w = w;
        [w.pane.table setColumns:std::vector<ADIFRecordsColumn>{{"service", "Service", 130}, {"account", "Account", 64}, {"waiting", "To upload", 72},
                                                                {"changed", "Changed", 64}, {"sent", "Uploaded", 68}, {"cannot", "Can't send", 72},
                                                                {"confirmed", "Confirmed", 72}, {"last", "Last upload", 90},
                                                                {"download", "Last download", 130}}
            checkboxes:NO
              sortable:NO];
        w.pane.table.onSelectionChanged = ^{ overviewButtons(); };
        w.pane.table.onActivateRow = ^(NSInteger) { overviewOpen(false); };
        overview.download = [w.pane addButton:@"Download…" trailing:NO action:^{ overviewOpen(true); }];
        overview.download.toolTip =
            T(@"LoTW, QRZ.com Logbook and eQSL: your confirmations; eQSL.info and DxQSO: your QSOs. It lists what would change first.");
        [w.pane addButton:@"Settings…" trailing:NO action:^{ openAccountSettings(serviceSelected()); }];
        overview.upload = [w.pane addButton:@"Upload…" trailing:YES action:^{ overviewOpen(false); }];
        [w.pane setDefaultButton:overview.upload];
    }
    overviewRefresh();
    [overview.w show];
}

void downloaded(int site) {
    const settings::Text &kept = site == 0   ? settings::lastDownloadLoTW
                               : site == 1 ? settings::lastDownloadQRZ
                               : site == 3 ? settings::lastDownloadEqslInfo
                               : site == 4 ? settings::lastDownloadDxqso
                                           : settings::lastDownloadEQSL;
    kept.set(utcNow("%Y-%m-%d %H:%M UTC"));
    if (overview.w && overview.w.window.visible) overviewRefresh();
}

void shutdown() {
    for (Upload &u : ups) {
        if (u.task.running) [u.task terminate];
        if (u.tqslFile) [[NSFileManager defaultManager] removeItemAtPath:u.tqslFile error:nil];
        u.tqslFile = nil;
    }
}

bool hasAccount(adif::UploadService s) {
    auto saved = [](const char *integration) { return integrations::usableLabel(integration) != nil; };
    auto user = [](const char *integration) { return integrations::usableUser(integration) != nil; };
    switch (s) {
        case adif::UploadService::QRZ: return saved("qrz-logbook");
        case adif::UploadService::LoTW: return saved("lotw");
        case adif::UploadService::ClubLog: return saved("clublog");
        case adif::UploadService::EQSL: return saved("eqsl");
        case adif::UploadService::WRL: return saved("wrl");
        case adif::UploadService::HRDLog: return saved("hrdlog");
        case adif::UploadService::HamQTH: return saved("hamqth");
        case adif::UploadService::EqslInfo: return user("eqsl-info");
        case adif::UploadService::ClubsOTA: return user("clubsota");
        case adif::UploadService::Wavelog: return user("wavelog");
        case adif::UploadService::DxQSO: return user("dxqso") && user("dxqso-vendor");
        case adif::UploadService::QRZCQ: return user("qrzcq-log");
    }
    return false;
}

void documentChanged() {
    static int64_t token = 0;
    int64_t mine = ++token;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (mine != token) return;
        for (Upload &u : ups)
            if (u.w && u.w.window.visible && !u.running && !u.results) plan(u, true);
        if (overview.w && overview.w.window.visible) overviewRefresh();
    });
}

}  // namespace uploads
