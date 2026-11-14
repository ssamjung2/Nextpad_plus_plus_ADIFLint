#import "LocalDB.h"

#import "PluginHost.h"
#import "Spots.h"
#import "Foundation/Strings.h"

#include <ctime>
#include <set>

NSString *const ADIFDatabaseChangedNotification = @"ADIFDatabaseChanged";

namespace localdb {
namespace {

adif::db::Database gDb;
bool gTried = false;
std::string gProblem;
std::set<std::string> gSeen;  // spots recorded in this run (source|key|time); the table's own key catches the rest
bool gRecordQueued = false;
id gSpotsObserver = nil;
dispatch_source_t gTimer = nil;

dispatch_queue_t queue() {
    static dispatch_queue_t q = dispatch_queue_create("org.nextpad.adiflint.database", DISPATCH_QUEUE_SERIAL);
    return q;
}

// On the queue: opened the first time.
adif::db::Database &opened() {
    if (!gTried) {
        gTried = true;
        std::string p = path();
        if (p.empty()) gProblem = "Nextpad++ gave no plugin config folder";
        else if (!gDb.open(p, &gProblem) && gProblem.empty()) gProblem = "it couldn't be opened";
    }
    return gDb;
}

std::string isoNow() { return adifhost::utcNow("%Y-%m-%dT%H:%M:%SZ"); }

// The spot feeds' spots not recorded yet, written on the queue.
void recordNew() {
    gRecordQueued = false;
    if (!recordSpots()) return;
    std::vector<adif::Spot> fresh;
    for (const adif::Spot &s : spotfeeds::spots().spots())
        if (gSeen.insert(std::string(adif::spotSourceName(s.source)) + "|" + s.key + "|" + std::to_string(s.epoch)).second) fresh.push_back(s);
    if (gSeen.size() > 50000) gSeen.clear();
    if (fresh.empty()) return;
    long long now = (long long)time(nullptr);
    dispatch_async(queue(), ^{
        std::string error;
        if (opened().isOpen()) gDb.addSpots(fresh, now, &error);
        dispatch_async(dispatch_get_main_queue(), ^{ changed(); });
    });
}

// The automatic backups in the folder, oldest first.
std::vector<std::string> autoBackups() {
    std::vector<std::string> out;
    NSString *dir = ADIFString(backupFolder());
    for (NSString *name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:nil] ?: @[])
        if ([name hasPrefix:@"ADIF Lint "] && [name hasSuffix:@".sqlite"] && ![name containsString:@"before restore"])
            out.push_back(ADIFStd([dir stringByAppendingPathComponent:name]));
    std::sort(out.begin(), out.end());
    return out;
}

// Each hour: old spots removed; a backup when a day has passed since the last.
void tick() {
    pruneNow();
    if (!autoBackup()) return;
    long long last = std::atoll(adifhost::setting("dbLastBackupEpoch").c_str());
    if (time(nullptr) - last < 24 * 3600) return;
    [[NSFileManager defaultManager] createDirectoryAtPath:ADIFString(backupFolder()) withIntermediateDirectories:YES attributes:nil error:nil];
    std::string file = backupFolder() + "/ADIF Lint " + adifhost::utcNow("%Y-%m-%d %H%M") + ".sqlite", error;
    if (!backupTo(file, &error)) return;
    std::vector<std::string> all = autoBackups();
    for (size_t i = 0; i + kKeepBackups < all.size(); ++i) [[NSFileManager defaultManager] removeItemAtPath:ADIFString(all[i]) error:nil];
}

}  // namespace

void with(const std::function<void(adif::db::Database &)> &f) {
    dispatch_sync(queue(), ^{ f(opened()); });
}

std::string path() {
    std::string p = adifhost::setting("dbPath");
    if (!p.empty()) return p;
    std::string dir = adifhost::configDir();
    return dir.empty() ? std::string() : dir + "/ADIFLint.sqlite";
}

std::string problem() {
    with([](adif::db::Database &) {});
    return gProblem;
}

void changed() { [NSNotificationCenter.defaultCenter postNotificationName:ADIFDatabaseChangedNotification object:nil]; }

bool recordSpots() { return adifhost::setting("dbRecordSpots") == "1"; }
void setRecordSpots(bool on) {
    adifhost::setSetting("dbRecordSpots", on ? "1" : "0");
    if (on) recordNew();
    changed();
}

int keepDays() {
    std::string v = adifhost::setting("dbKeepSpotDays");
    return v.empty() ? 30 : std::max(0, std::atoi(v.c_str()));
}
void setKeepDays(int days) {
    adifhost::setSetting("dbKeepSpotDays", std::to_string(std::max(0, days)));
    pruneNow();
}

void pruneNow() {
    int days = keepDays();
    if (days <= 0) return;
    long long before = (long long)time(nullptr) - (long long)days * 86400;
    dispatch_async(queue(), ^{
        if (opened().isOpen() && gDb.pruneSpots(before) > 0) dispatch_async(dispatch_get_main_queue(), ^{ changed(); });
    });
}

std::string backupFolder() {
    std::string dir = adifhost::configDir();
    return dir.empty() ? std::string() : dir + "/Backups";
}

bool autoBackup() { return adifhost::setting("dbAutoBackup") == "1"; }
void setAutoBackup(bool on) {
    adifhost::setSetting("dbAutoBackup", on ? "1" : "0");
    if (on) tick();
    changed();
}

std::string lastBackup() { return adifhost::setting("dbLastBackup"); }

bool backupTo(const std::string &file, std::string *error) {
    bool ok = false;
    std::string now = isoNow();
    with([&](adif::db::Database &d) { ok = d.isOpen() && d.backupTo(file, now, nullptr, error); });
    if (!ok) return false;
    adifhost::setSetting("dbLastBackup", adifhost::utcNow("%Y-%m-%d %H:%M UTC"));
    adifhost::setSetting("dbLastBackupEpoch", std::to_string((long long)time(nullptr)));
    changed();
    return true;
}

bool restoreFrom(const std::string &file, std::string *error) {
    // The database as it is now, kept beside the backups first: a restore can be undone by restoring that.
    std::string folder = backupFolder();
    if (!folder.empty()) {
        [[NSFileManager defaultManager] createDirectoryAtPath:ADIFString(folder) withIntermediateDirectories:YES attributes:nil error:nil];
        std::string before = folder + "/ADIF Lint " + adifhost::utcNow("%Y-%m-%d %H%M%S") + " before restore.sqlite", e;
        bool saved = false;
        std::string now = isoNow();
        with([&](adif::db::Database &d) { saved = d.isOpen() && d.backupTo(before, now, nullptr, &e); });
        if (!saved) {
            if (error) *error = "the database as it is now couldn't be saved first: " + e;
            return false;
        }
    }
    bool ok = false;
    with([&](adif::db::Database &d) { ok = d.isOpen() && d.restoreFrom(file, error); });
    gSeen.clear();
    changed();
    return ok;
}

void startIfWanted() {
    if (!gSpotsObserver)
        gSpotsObserver = [[NSNotificationCenter defaultCenter] addObserverForName:ADIFSpotsChangedNotification
                                                                           object:nil
                                                                            queue:NSOperationQueue.mainQueue
                                                                       usingBlock:^(NSNotification *) {
                                                                           // At most every 10 seconds: one transaction for many spots.
                                                                           if (gRecordQueued || !recordSpots()) return;
                                                                           gRecordQueued = true;
                                                                           dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC),
                                                                                          dispatch_get_main_queue(), ^{ recordNew(); });
                                                                       }];
    if (!gTimer) {
        gTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
        dispatch_source_set_timer(gTimer, dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_SEC), 3600 * NSEC_PER_SEC, 60 * NSEC_PER_SEC);
        dispatch_source_set_event_handler(gTimer, ^{ tick(); });
        dispatch_resume(gTimer);
    }
}

void shutdown() {
    if (gTimer) dispatch_source_cancel(gTimer), gTimer = nil;
    dispatch_sync(queue(), ^{ gDb.close(); });  // after what was queued
    gTried = false;
}

}  // namespace localdb
