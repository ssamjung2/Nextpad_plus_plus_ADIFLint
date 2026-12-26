// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The local database as the plugin uses it: see LocalDB.h. Its parts: the queue and the file opened on it, recorded spots, the
// hourly chore and its backups, and the interface.
#import "Services/LocalDB.h"

#import "Foundation/Chores.h"
#import "Foundation/L10n.h"
#import "Foundation/MainThread.h"
#import "Foundation/PluginHost.h"
#import "Services/Spots.h"
#import "Foundation/Strings.h"
#import "Foundation/Observe.h"

#include <ctime>
#include <set>

NSString *const ADIFDatabaseChangedNotification = @"ADIFDatabaseChanged";

namespace localdb {
namespace {

adif::db::Database gDb;
bool gTried = false;  // on the queue
std::string gProblem;
bool gNamed = false;  // the main thread's: the file to open named (gFile)
std::string gFile;
std::set<std::string> gSeen;  // spots recorded in this run (source|key|time); the table's own key catches the rest
bool gRecordQueued = false;
id gSpotsObserver = nil;
constexpr const char *kChore = "database";    // org.nextpad.adiflint.chore.database (Foundation/Chores.h)
constexpr NSTimeInterval kChoreEvery = 3600;  // an hour

dispatch_queue_t queue() {
    static dispatch_queue_t q = dispatch_queue_create("org.nextpad.adiflint.database", DISPATCH_QUEUE_SERIAL);
    return q;
}

// The file to open, named on the main thread the first time the database is used: path() reads a setting and asks Nextpad++, both
// the main thread's, so each use names it there and passes it to the queue.
const std::string &file() {
    if (!gNamed) gNamed = true, gFile = path();
    return gFile;
}

// On the queue: opened the first time, at `named` (file()'s).
adif::db::Database &opened(const std::string &named) {
    if (!gTried) {
        gTried = true;
        if (named.empty()) gProblem = "Nextpad++ gave no plugin config folder";
        else if (!gDb.open(named, &gProblem) && gProblem.empty()) gProblem = "it couldn't be opened";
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
    std::string named = file();
    dispatch_async(queue(), ^{
        std::string error;
        if (opened(named).isOpen()) gDb.addSpots(fresh, now, &error);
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

void pruneNow();  // the spots older than keepDays() removed, on the database's queue

// The hourly chore: old spots removed; a backup when a day has passed since the last. Only the backup is put off when the system
// asks (`shouldDefer`, nil for none): the spots go first (a quick delete on the database's queue), and the backup, the long part,
// stays due for the next run (the last one's time unchanged).
chores::Ended chore(chores::ShouldDefer shouldDefer) {
    pruneNow();
    if (!autoBackup()) return chores::Ended::Done;
    long long last = settings::dbLastBackupEpoch.get64();
    if (time(nullptr) - last < 24 * 3600) return chores::Ended::Done;
    if (shouldDefer && shouldDefer()) return chores::Ended::Deferred;
    const std::string folder = backupFolder();
    if (folder.empty()) return chores::Ended::Done;  // no config folder from Nextpad++: nowhere to keep a backup
    [[NSFileManager defaultManager] createDirectoryAtPath:ADIFString(folder) withIntermediateDirectories:YES attributes:nil error:nil];
    std::string file = folder + "/ADIF Lint " + adifhost::utcNow("%Y-%m-%d %H%M") + ".sqlite", error;
    if (!backupTo(file, &error)) return chores::Ended::Done;
    std::vector<std::string> all = autoBackups();
    for (size_t i = 0; i + kKeepBackups < all.size(); ++i) [[NSFileManager defaultManager] removeItemAtPath:ADIFString(all[i]) error:nil];
    return chores::Ended::Done;
}

}  // namespace

void with(const std::function<void(adif::db::Database &)> &f) {
    ADIF_ASSERT_MAIN("the local database used (localdb::with)");
    std::string named = file();
    dispatch_sync(queue(), ^{ f(opened(named)); });
}

std::string path() {
    std::string p = settings::dbPath.get();
    if (!p.empty()) return p;
    std::string dir = adifhost::configDir();
    return dir.empty() ? std::string() : dir + "/ADIFLint.sqlite";
}

std::string problem() {
    with([](adif::db::Database &) {});
    return gProblem;
}

namespace {
unsigned long gChanges = 0;  // the main thread's
}  // namespace

void changed() {
    ++gChanges;
    [NSNotificationCenter.defaultCenter postNotificationName:ADIFDatabaseChangedNotification object:nil];
}

unsigned long changes() { return gChanges; }

bool recordSpots() { return settings::dbRecordSpots.get(); }
void setRecordSpots(bool on) {
    settings::dbRecordSpots.set(on);
    if (on) recordNew();
    changed();
}

int keepDays() {
    return settings::dbKeepSpotDays.get();
}
void setKeepDays(int days) {
    settings::dbKeepSpotDays.set(std::max(0, days));
    pruneNow();
}

namespace {

void pruneNow() {
    int days = keepDays();
    if (days <= 0) return;
    long long before = (long long)time(nullptr) - (long long)days * 86400;
    std::string named = file();
    dispatch_async(queue(), ^{
        if (opened(named).isOpen() && gDb.pruneSpots(before) > 0) dispatch_async(dispatch_get_main_queue(), ^{ changed(); });
    });
}

}  // namespace

std::string backupFolder() {
    std::string dir = adifhost::configDir();
    return dir.empty() ? std::string() : dir + "/Backups";
}

std::vector<adif::db::Logbook> logbooks() {
    std::vector<adif::db::Logbook> out;
    const std::string file = path();
    if (file.empty() || ![NSFileManager.defaultManager fileExistsAtPath:ADIFString(file)]) return out;
    with([&](adif::db::Database &d) { out = d.logbooks(); });
    return out;
}

std::string copiesFolder() {
    std::string dir = adifhost::configDir();
    return dir.empty() ? std::string() : dir + "/Local Logbooks";
}

bool isCopy(const std::string &path) {
    const std::string folder = copiesFolder();
    return !folder.empty() && path.size() > folder.size() + 1 && path.compare(0, folder.size() + 1, folder + "/") == 0;
}

std::string copyPath(const adif::db::Logbook &logbook) {
    const std::string folder = copiesFolder();
    if (folder.empty()) return "";
    // Its name as a file's: no folder separator, no colon (Finder shows a slash for it), no leading dot.
    std::string name = logbook.name;
    for (char &c : name)
        if (c == '/' || c == ':') c = '-';
    while (!name.empty() && name[0] == '.') name.erase(0, 1);
    if (name.empty()) name = "Logbook " + std::to_string(logbook.id);
    return folder + "/" + name + ".adi";
}

bool writeCopy(const adif::db::Logbook &logbook, std::string *error) {
    const std::string file = copyPath(logbook);
    if (file.empty()) {
        *error = tr("Nextpad++ gave ADIF Lint no folder to keep a copy in.");
        return false;
    }
    std::string text;
    const std::string now = adifhost::utcNow("%Y%m%d %H%M%S");
    with([&](adif::db::Database &d) { text = d.exportAdif(logbook.id, ADIFLINT_VERSION, now); });
    NSFileManager *fm = NSFileManager.defaultManager;
    NSError *failed = nil;
    [fm createDirectoryAtPath:ADIFString(copiesFolder()) withIntermediateDirectories:YES attributes:nil error:nil];
    // Written as a new file put in the old one's place, which a read-only file doesn't stop (the folder is writable).
    if (![[NSData dataWithBytes:text.data() length:text.size()] writeToFile:ADIFString(file) options:NSDataWritingAtomic error:&failed]) {
        *error = ADIFStd(failed.localizedDescription ?: T(@"The copy could not be written."));
        return false;
    }
    [fm setAttributes:@{NSFilePosixPermissions : @0444} ofItemAtPath:ADIFString(file) error:nil];
    return true;
}

bool autoBackup() { return settings::dbAutoBackup.get(); }
void setAutoBackup(bool on) {
    settings::dbAutoBackup.set(on);
    if (on) chore(nil);
    changed();
}

std::string lastBackup() { return settings::dbLastBackup.get(); }

bool backupTo(const std::string &file, std::string *error) {
    bool ok = false;
    std::string now = isoNow();
    with([&](adif::db::Database &d) { ok = d.isOpen() && d.backupTo(file, now, nullptr, error); });
    if (!ok) return false;
    settings::dbLastBackup.set(adifhost::utcNow("%Y-%m-%d %H:%M UTC"));
    settings::dbLastBackupEpoch.set((long long)time(nullptr));
    changed();
    return true;
}

bool restoreFrom(const std::string &file, std::string *error) {
    // The database as it is now, kept beside the backups first: a restore can be undone by restoring that. With no backups folder
    // (Nextpad++ gave no config folder) it can't be kept where Restore's question says it is, nor where the open panel looks for a
    // backup, so nothing is replaced.
    std::string folder = backupFolder();
    if (folder.empty()) {
        if (error)
            *error = tr("there is no backups folder, so the database as it is now can't be saved first (Nextpad++ gave no plugin "
                        "config folder)");
        return false;
    }
    [[NSFileManager defaultManager] createDirectoryAtPath:ADIFString(folder) withIntermediateDirectories:YES attributes:nil error:nil];
    std::string before = folder + "/ADIF Lint " + adifhost::utcNow("%Y-%m-%d %H%M%S") + " before restore.sqlite", e;
    bool saved = false;
    std::string now = isoNow();
    with([&](adif::db::Database &d) { saved = d.isOpen() && d.backupTo(before, now, nullptr, &e); });
    if (!saved) {
        if (error) *error = trf("the database as it is now couldn't be saved first: {why}", {{"why", e}});
        return false;
    }
    bool ok = false;
    with([&](adif::db::Database &d) { ok = d.isOpen() && d.restoreFrom(file, error); });
    gSeen.clear();
    changed();
    return ok;
}

void startIfWanted() {
    if (!gSpotsObserver)
        gSpotsObserver = ui::observeOnMain(ADIFSpotsChangedNotification, nil, nil, ^(NSNotification *) {
            // At most every 10 seconds: one transaction for many spots.
            if (gRecordQueued || !recordSpots()) return;
            gRecordQueued = true;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ recordNew(); });
        });
    // A tolerance of half the interval: the system's default, which Apple's hourly example keeps (NSBackgroundActivityScheduler.h,
    // macOS 27.2 SDK, read 2026-12-18).
    // And a first run a minute after start: the scheduler's first is an interval away (with its tolerance, 30 to 90 minutes),
    // which a session shorter than that never reaches, so its daily backup would wait for a longer one.
    if (!chores::scheduled(kChore))
        chores::schedule(kChore, kChoreEvery, kChoreEvery / 2, ^(chores::ShouldDefer shouldDefer, chores::Finished finished) {
            finished(chore(shouldDefer));
        }, 60);
}

void shutdown() {
    chores::stop(kChore);
    dispatch_sync(queue(), ^{ gDb.close(); });  // after what was queued
    gTried = false;
    gNamed = false;
}

}  // namespace localdb
