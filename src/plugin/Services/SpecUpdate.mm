// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Newer ADIF versions: see SpecUpdate.h. Its parts: a release read and used, the look on adif.org.uk and its weekly chore, and
// the interface. The facts about what adif.org.uk publishes are in adif_spec_update.h.
#import "Services/SpecUpdate.h"

#import "Foundation/Chores.h"
#import "Foundation/L10n.h"
#import "Foundation/Network.h"
#import "Foundation/PluginHost.h"
#import "Foundation/SettingChanged.h"
#import "Foundation/Strings.h"
#include "adif_lint.h"
#include "adif_spec.h"
#include "adif_spec_update.h"
#include "adif_tools.h"

#include <ctime>

NSString *const ADIFSpecUpdateChangedNotification = @"ADIFSpecUpdateChanged";

namespace adifupdates {
namespace {

namespace su = adif::specupdate;
constexpr long long kWeek = 7 * 86400;
NSString *const kLatest = @"https://adif.org.uk/adiflatestrelease.txt";  // "318": the newest release, three digits

bool gChecking = false;

// The weekly look's chore asks each day whether a week has passed since the last look, rather than each week: the system runs a
// chore within its tolerance before or after each nominal time, the first an interval after it is scheduled
// (NSBackgroundActivityScheduler.h, tolerance; macOS 27.2 SDK, read 2026-12-02), so a weekly one could come before the week since
// the last look is up (that look skipped, the next a week later), or a week after a start that came days after the last look.
constexpr const char *kChore = "adifcheck";      // org.nextpad.adiflint.chore.adifcheck (Foundation/Chores.h)
constexpr NSTimeInterval kAskEvery = 86400;      // a day
id gWeeklyObserver = nil;                        // adifCheckWeekly: the chore scheduled and stopped with it

std::string joined(const std::vector<std::string> &v, const char *sep) {
    std::string out;
    for (size_t i = 0; i < v.size(); ++i) out += (i ? sep : "") + v[i];
    return out;
}

std::string folder() {
    std::string dir = adifhost::configDir();
    return dir.empty() ? std::string() : dir + "/ADIF";
}

void note(const std::string &text) {
    settings::adifUpdateNote.set(text);
    [NSNotificationCenter.defaultCenter postNotificationName:ADIFSpecUpdateChangedNotification object:nil];
}

std::string today() {
    time_t t = time(nullptr);
    struct tm tm {};
    gmtime_r(&t, &tm);
    char buf[16];
    strftime(buf, sizeof buf, "%Y-%m-%d", &tm);
    return buf;
}

std::string readFile(NSString *path) {
    NSData *d = [NSData dataWithContentsOfFile:path];
    return d ? std::string((const char *)d.bytes, d.length) : std::string();
}

#pragma mark - A release read and used

// A release's folder (NNN, as its archive holds it): its export, and its test QSOs (ADIF_NNN_test_QSOs_<date>.adi).
NSString *exportOf(NSString *release) { return [release stringByAppendingPathComponent:@"exports/json/all.json"]; }
NSString *testFileOf(NSString *release) {
    NSString *tests = [release stringByAppendingPathComponent:@"tests"];
    for (NSString *name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:tests error:nil] ?: @[])
        if ([name hasSuffix:@".adi"] && [name containsString:@"test_QSOs"]) return [tests stringByAppendingPathComponent:name];
    return nil;
}

// Its test QSOs, checked against it: how many, and the errors and warnings, in a sentence.
std::string selfTest(NSString *release, const std::string &version) {
    NSString *file = testFileOf(release);
    std::string text = file ? readFile(file) : std::string();
    if (text.empty()) return tr("Its test QSOs weren't in the download.");
    adif::LintOptions opt;
    opt.specVersion = adif::findSpecVersion(version);
    opt.buildModel = true;
    adif::LintResult r = adif::lint(text, opt);
    size_t qsos = adif::records(text, r.model).size();
    if (r.errors == 0)
        return trf("Its {n} test QSOs check with no errors ({w} warnings).",
                   {{"n", std::to_string(qsos)}, {"w", std::to_string((size_t)r.warnings)}});
    std::string first;
    for (const adif::Diagnostic &d : r.diagnostics)
        if (d.severity == adif::Severity::Error) {
            first = d.message;
            break;
        }
    return trf("Its {n} test QSOs give {e} errors, the first: {first}. ADIF Lint may need a new build for it.",
               {{"n", std::to_string(qsos)}, {"e", std::to_string((size_t)r.errors)}, {"first", first}});
}

// Reads a release folder's export and makes it the tables' version, unless a version read from adif.org.uk is in use already
// (another one takes a restart). Returns what happened, in words.
std::string use(NSString *release, bool fresh) {
    su::Export x;
    std::string why;
    std::string json = readFile(exportOf(release));
    if (json.empty() || !su::parseExport(json, &x, &why))
        return trf("The ADIF export could not be read ({why}).", {{"why", json.empty() ? tr("missing") : why}});
    su::Delta d = su::compare(x);
    if (const su::Export *now = su::installed()) {
        if (now->version == x.version) return trf("ADIF {v} is in use.", {{"v", x.version}});
        return trf("ADIF {v} was published: restart Nextpad++ to use it (ADIF {now} is in use until then).",
                   {{"v", x.version}, {"now", now->version}});
    }
    if (!su::install(x, &why)) return trf("ADIF {v} can't be used: {why}.", {{"v", x.version}, {"why", why}});
    adifhost::specTablesChanged();
    std::string out = trf("ADIF {v} ({date}), read from adif.org.uk, is in use: {f} new fields, {e} new enumerations, {n} new values, {b} new bands.",
                          {{"v", x.version}, {"date", x.date.substr(0, 10)}, {"f", std::to_string(d.fields.size())},
                           {"e", std::to_string(d.enumerations.size())}, {"n", std::to_string(d.values.size())},
                           {"b", std::to_string(d.bands.size())}});
    if (!d.unsupported.empty())
        out += " " + trf("Not yet checked until ADIF Lint is updated: {list}.",
                         {{"list", d.unsupported.size() > 3 ? d.unsupported[0] + ", " + d.unsupported[1] + ", " + d.unsupported[2] + "…"
                                                            : joined(d.unsupported, ", ")}});
    out += " " + selfTest(release, x.version);
    out += " " + tr("ADX files are checked against the newest ADX schemas ADIF Lint has.");
    (void)fresh;
    return out;
}

// The newest release kept from before (ADIF/NNN/ newer than the tables), read at start without the network.
void useKept() {
    std::string dir = folder();
    if (dir.empty()) return;
    NSString *best = nil;
    std::string bestVersion;
    for (NSString *name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:ADIFString(dir) error:nil] ?: @[]) {
        std::string v = su::releaseVersion(ADIFStd(name));
        if (v.empty() || su::compareVersions(v, su::newestBuiltin()) <= 0 || (!bestVersion.empty() && su::compareVersions(v, bestVersion) <= 0))
            continue;
        NSString *release = [ADIFString(dir) stringByAppendingPathComponent:name];
        if (![[NSFileManager defaultManager] fileExistsAtPath:exportOf(release)]) continue;
        best = release, bestVersion = v;
    }
    if (best) note(use(best, false));
}

#pragma mark - The look and its chore

// Unpack a release's archive into the folder (ditto, macOS's own: "ditto -x -k" extracts a zip). Off the main queue.
void unpack(NSData *zip, NSString *dir, void (^done)(NSString *error)) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
        NSString *file = [dir stringByAppendingPathComponent:@"resources.zip"];
        NSString *error = nil;
        if (![zip writeToFile:file atomically:YES]) error = T(@"it could not be saved");
        else {
            NSTask *task = [[NSTask alloc] init];
            task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/ditto"];
            task.arguments = @[ @"-x", @"-k", file, dir ];
            NSError *launch = nil;
            if (![task launchAndReturnError:&launch]) error = launch.localizedDescription ?: T(@"ditto didn't start");
            else {
                [task waitUntilExit];
                if (task.terminationStatus != 0) error = [NSString stringWithFormat:T(@"ditto ended with %d"), task.terminationStatus];
            }
            [[NSFileManager defaultManager] removeItemAtPath:file error:nil];
        }
        dispatch_async(dispatch_get_main_queue(), ^{ done(error); });
    });
}

void finish(void (^done)(BOOL, NSString *), bool ok, const std::string &message) {
    gChecking = false;
    note(message);
    if (done) done(ok, ADIFString(message));
}

// The weekly look is due: switched on, and a week passed since the last.
bool due() { return weekly() && (long long)time(nullptr) - settings::adifCheckedAt.get64() >= kWeek; }

// Look: the newest release number; when it is newer than ADIF Lint knows (and not in use already), its archive, unpacked
// into ADIF/NNN/, read and used.
void look(void (^done)(BOOL ok, NSString *message)) {
    if (gChecking) return;
    if (ADIFOffline() || ADIFSlowNetwork()) {
        if (done) done(NO, ADIFOffline() ? ADIFOfflineReason() : ADIFSlowNetworkReason());
        return;
    }
    gChecking = true;
    [NSNotificationCenter.defaultCenter postNotificationName:ADIFSpecUpdateChangedNotification object:nil];
    ADIFFetchData([NSURL URLWithString:kLatest], @"adif", ^(NSData *body, NSString *error) {
        settings::adifCheckedAt.set((long long)time(nullptr));
        if (error || !body) return finish(done, false, trf("adif.org.uk didn't answer ({why}).", {{"why", ADIFStd(error ?: @"?")}}));
        std::string v = su::releaseVersion(std::string((const char *)body.bytes, body.length));
        if (v.empty()) return finish(done, false, tr("adif.org.uk's latest release number could not be read."));
        if (su::compareVersions(v, su::newestBuiltin()) <= 0)
            return finish(done, true, trf("ADIF {v} is the newest (looked {date}); ADIF Lint has it.", {{"v", v}, {"date", today()}}));
        if (const su::Export *now = su::installed(); now && now->version == v)
            return finish(done, true, trf("ADIF {v} is the newest (looked {date}), and in use.", {{"v", v}, {"date", today()}}));
        std::string code = v.substr(0, 1) + v.substr(2, 1) + v.substr(4, 1), dir = folder();
        if (dir.empty()) return finish(done, false, tr("There is no plugin config folder to keep it in."));
        NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"https://adif.org.uk/%s/resources", code.c_str()]];
        ADIFFetchData(url, @"adif", ^(NSData *zip, NSString *zipError) {
            if (zipError || !zip.length)
                return finish(done, false, trf("ADIF {v} was published, but its files could not be downloaded ({why}).",
                                               {{"v", v}, {"why", ADIFStd(zipError ?: @"?")}}));
            unpack(zip, ADIFString(dir), ^(NSString *unpackError) {
                if (unpackError)
                    return finish(done, false, trf("ADIF {v}'s files could not be unpacked ({why}).", {{"v", v}, {"why", ADIFStd(unpackError)}}));
                finish(done, true, use([ADIFString(dir) stringByAppendingPathComponent:ADIFString(code)], true));
            });
        });
    });
}

// The chore's work: the look, when it is due, as at start; none while Settings' Check Now is looking (that look counts). Put off
// when the system asks only before the look starts: nothing is written until adif.org.uk answers, so it stays due; once asked, the
// look runs to its end, which ends the run.
void lookIfDue(chores::ShouldDefer shouldDefer, chores::Finished finished) {
    if (!due() || gChecking) return finished(chores::Ended::Done);
    if (shouldDefer()) return finished(chores::Ended::Deferred);
    look(^(BOOL, NSString *) { finished(chores::Ended::Done); });
}

// The chore scheduled while the weekly look is on, stopped while it is off.
void scheduleIfWanted() {
    if (!weekly()) chores::stop(kChore);
    else if (!chores::scheduled(kChore))
        chores::schedule(kChore, kAskEvery, kAskEvery / 2,  // half the interval: the system's default tolerance
                         ^(chores::ShouldDefer shouldDefer, chores::Finished finished) { lookIfDue(shouldDefer, finished); });
}

}  // namespace

#pragma mark - The interface

bool weekly() { return settings::adifCheckWeekly.get(); }
void setWeekly(bool on) { settings::adifCheckWeekly.set(on); }
bool checking() { return gChecking; }

std::string status() {
    std::string s = settings::adifUpdateNote.get();
    return s.empty() ? trf("ADIF Lint knows ADIF up to {v}; it hasn't looked for a newer one yet.", {{"v", su::newestBuiltin()}}) : s;
}

void checkNow(void (^done)(BOOL ok, NSString *message)) { look(done); }

void startIfWanted() {
    useKept();
    if (due()) look(nil);
    if (!gWeeklyObserver)
        gWeeklyObserver = settings::observe({&settings::adifCheckWeekly.spec}, nil, ^(NSNotification *) { scheduleIfWanted(); });
    scheduleIfWanted();
}

void shutdown() {
    if (gWeeklyObserver) [NSNotificationCenter.defaultCenter removeObserver:gWeeklyObserver];
    gWeeklyObserver = nil;
    chores::stop(kChore);
}

}  // namespace adifupdates
