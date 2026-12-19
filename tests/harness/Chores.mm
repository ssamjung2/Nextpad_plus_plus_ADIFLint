// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Chores' checks: each chore's scheduler as the system was given it, and its block run once as the scheduler runs it (the plugin's
// ADIFChores entries, by the runtime) rather than waited for: the local database's hourly upkeep, against the run's own database
// and Backups folder (the plugins' config folder is the run's); the weekly ADIF check, and its switch on Settings' Linting page.
//
// Never:    the developer's database (ADIFLint.sqlite in the run's folder); the network (the lookup fixtures' adif.org.uk answers
//           the weekly check: ADIFLINT_FAKE_LOOKUP_DIR).

#import "Harness.h"
#import "Parts.h"

#include "adif_db.h"

#include <ctime>
#include <memory>

namespace chores {
namespace {

#pragma mark - The entries of the plugin

NSDictionary *chore(NSString *name) {
    return ((NSDictionary * (*)(id, SEL, NSString *)) objc_msgSend)(NSClassFromString(@"ADIFChores"), NSSelectorFromString(@"choreForTests:"), name);
}

// A run of a chore's block: whether it began (a chore of that name was scheduled), whether the scheduler would have been told it
// ended, what it would have been told (NSBackgroundActivityResult: 1 finished, 2 deferred), and whether the work began on the main
// thread.
struct Run {
    bool began = false, ended = false, workOnMain = false;
    long result = 0;
};
std::shared_ptr<Run> start(NSString *name, bool deferring) {
    auto run = std::make_shared<Run>();
    void (^done)(NSInteger, BOOL) = ^(NSInteger result, BOOL workOnMain) {
        run->ended = true;
        run->result = (long)result;
        run->workOnMain = workOnMain;
    };
    run->began = ((BOOL (*)(id, SEL, NSString *, BOOL, void (^)(NSInteger, BOOL)))objc_msgSend)(
        NSClassFromString(@"ADIFChores"), NSSelectorFromString(@"runForTests:deferring:done:"), name, deferring, done);
    return run;
}
std::shared_ptr<Run> runOnce(NSString *name, bool deferring) {
    auto run = start(name, deferring);
    if (run->began) waitUntil([&] { return run->ended; });
    return run;
}
// A time the plugin keeps (a chore's last run) set through its declaration, as if the chore had last run then.
bool setTime(NSString *key, long long seconds) {
    return ((BOOL (*)(id, SEL, NSString *, long long))objc_msgSend)(NSClassFromString(@"ADIFChores"), NSSelectorFromString(@"setTimeForTests:to:"),
                                                                    key, seconds);
}
long long iniTime(const char *key) { return std::strtoll(iniValue(key).c_str(), nullptr, 10); }

// What a chore's scheduler says, in a line, and whether it is the one expected.
std::string said(NSDictionary *c) {
    return c ? std::string([NSString stringWithFormat:@"%@, every %.0f s within %.0f s, repeats %@, quality of service 0x%lx, first run "
                                                      @"after %.0f s (pending %@), made %@",
                                                      c[@"identifier"], [c[@"interval"] doubleValue], [c[@"tolerance"] doubleValue],
                                                      c[@"repeats"], [c[@"qualityOfService"] longValue], [c[@"firstAfter"] doubleValue],
                                                      c[@"firstPending"], c[@"made"]]
                               .UTF8String)
             : std::string("none");
}
bool is(NSDictionary *c, NSString *identifier, double interval, double tolerance, double firstAfter) {
    return [c[@"identifier"] isEqualToString:identifier] && [c[@"interval"] doubleValue] == interval && [c[@"tolerance"] doubleValue] == tolerance &&
           [c[@"repeats"] boolValue] && [c[@"qualityOfService"] longValue] == NSQualityOfServiceBackground &&
           [c[@"firstAfter"] doubleValue] == firstAfter;
}

#pragma mark - The database of the run

// ADIFLint.sqlite in the run's folder, the plugins' config folder here: the database the plugin opens, never the developer's.
std::string dbFile() { return std::string(tmp.UTF8String) + "/ADIFLint.sqlite"; }

// A spot recorded `receivedAt` (seconds since 1970), as the plugin records the feeds' spots, through a connection of the run's own
// (the database is in WAL mode, so the plugin's stays open); a key of its own each time.
bool plantSpot(long long receivedAt) {
    static int planted = 0;
    adif::db::Database d;
    std::string error;
    if (!d.open(dbFile(), &error)) return false;
    adif::Spot s;
    s.key = "chores-" + std::to_string(++planted);
    s.epoch = receivedAt;
    s.activator = "K5ABC";
    s.khz = "14062";
    s.band = "20m";
    s.mode = "CW";
    bool added = d.addSpots({s}, receivedAt, &error) == 1;
    d.close();
    return added;
}
// The spots kept, and the oldest one's time (0 none).
std::pair<long long, long long> spotsKept() {
    adif::db::Database d;
    std::string error;
    if (!d.open(dbFile(), &error)) return {-1, -1};
    std::pair<long long, long long> kept{d.spotCount(), d.oldestSpot()};
    d.close();
    return kept;
}
// The automatic backups in the run's Backups folder, as the plugin names them ("ADIF Lint <date> <time>.sqlite"; a restore's
// "before restore" copies aside).
NSArray<NSString *> *autoBackups() {
    NSString *dir = [tmp stringByAppendingPathComponent:@"Backups"];
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *f in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:nil] ?: @[])
        if ([f hasPrefix:@"ADIF Lint "] && [f hasSuffix:@".sqlite"] && ![f containsString:@"before restore"]) [out addObject:f];
    return out;
}

NSSwitch *settingsSwitch(NSString *page, NSString *ident) {
    if (!settingsWindow()) run("Settings...");
    showSettingsPage(page);
    return (NSSwitch *)viewWithIdentifier(settingsWindow().contentView, ident);
}
void turn(NSSwitch *s, bool on) {
    s.state = on ? NSControlStateValueOn : NSControlStateValueOff;
    [s sendAction:s.action to:s.target];
}

}  // namespace

#pragma mark - The chores

void chores() {
    const bool settingsShown = settingsWindow().visible;
    const std::string pageKept = iniValue("settingsPage");  // the page Settings shows next (its pages are shown here)
    const long long backupBefore = iniTime("dbLastBackupEpoch"), lookedBefore = iniTime("adifCheckedAt");
    const bool autoBackupBefore = iniValue("dbAutoBackup") == "1";

    // The local database's upkeep: old spots removed each hour, a backup when a day has passed since the last; once a minute after
    // start too, which has run by this part in the whole run (run alone, the part can begin before it: it waits for it).
    waitUntil([] { return chore(@"database") != nil; });
    waitUntil([] { return ![chore(@"database")[@"firstPending"] boolValue]; }, 150);
    NSDictionary *db = chore(@"database");
    CHECK(is(db, @"org.nextpad.adiflint.chore.database", 3600, 1800, 60) && ![db[@"firstPending"] boolValue],
          "the database's chore: hourly, half an hour either side, repeating, at background quality of service, and a minute after "
          "start, which has run (%s)", said(db).c_str());

    // Backups on, made just now (so turning them on makes none), then the last one two days ago: one is due.
    long long now = (long long)time(nullptr);
    setTime(@"dbLastBackupEpoch", now);
    NSSwitch *backups = settingsSwitch(@"database", @"settings.db.backup.switch");
    turn(backups, true);
    int keepDays = iniValue("dbKeepSpotDays").empty() ? 30 : std::atoi(iniValue("dbKeepSpotDays").c_str());
    auto prunedSince = [&](long long count) {
        return waitUntil([&] {
            auto kept = spotsKept();
            return kept.first == count && kept.second >= (long long)time(nullptr) - (long long)keepDays * 86400;
        });
    };

    // Put off by the system: the old spots go all the same; the backup, the long part, stays due.
    long long spots = spotsKept().first;
    NSUInteger made = autoBackups().count;
    bool planted = plantSpot(now - (long long)(keepDays + 10) * 86400) && plantSpot(now);
    setTime(@"dbLastBackupEpoch", now - 2 * 86400);
    auto deferred = runOnce(@"database", true);
    bool gone = prunedSince(spots + 1);
    CHECK(planted && deferred->ended && deferred->result == NSBackgroundActivityResultDeferred && deferred->workOnMain && gone &&
              autoBackups().count == made && iniTime("dbLastBackupEpoch") == now - 2 * 86400,
          "the database's chore, put off by the system: the old spot removed, the backup left due, its work on the main thread (planted "
          "%d, told %ld, on the main thread %d, spots %lld, backups %lu (%lu before), last backup %lld s ago)",
          planted, deferred->result, deferred->workOnMain, spotsKept().first, (unsigned long)autoBackups().count, (unsigned long)made,
          (long long)time(nullptr) - iniTime("dbLastBackupEpoch"));

    // Run as the scheduler runs it: the old spots removed and a backup made, in the run's own Backups folder.
    spots = spotsKept().first;
    planted = plantSpot(now - (long long)(keepDays + 10) * 86400);
    auto ran = runOnce(@"database", false);
    gone = prunedSince(spots);
    long long last = iniTime("dbLastBackupEpoch");
    CHECK(planted && ran->ended && ran->result == NSBackgroundActivityResultFinished && ran->workOnMain && gone &&
              autoBackups().count == made + 1 && last >= now,
          "the database's chore, run: the old spot removed and a backup made in the run's Backups folder, its work on the main "
          "thread (planted %d, told %ld, on the main thread %d, spots %lld, backups %lu (%lu before), last backup %lld s ago)",
          planted, ran->result, ran->workOnMain, spotsKept().first, (unsigned long)autoBackups().count, (unsigned long)made,
          (long long)time(nullptr) - last);

    // Within a day of the last backup: none made.
    setTime(@"dbLastBackupEpoch", now - 20 * 3600);
    auto early = runOnce(@"database", false);
    CHECK(early->ended && early->result == NSBackgroundActivityResultFinished && autoBackups().count == made + 1 &&
              iniTime("dbLastBackupEpoch") == now - 20 * 3600,
          "the database's chore within a day of the last backup: none made (told %ld, backups %lu, last backup %lld s ago)", early->result,
          (unsigned long)autoBackups().count, (long long)time(nullptr) - iniTime("dbLastBackupEpoch"));

    // The weekly ADIF check: asked each day, it looks when a week has passed since the last look (adifCheckedAt), as at start.
    NSDictionary *adif = chore(@"adifcheck");
    CHECK(is(adif, @"org.nextpad.adiflint.chore.adifcheck", 86400, 43200, -1), "the weekly ADIF check's chore: asked daily, half a day "
          "either side, repeating, at background quality of service, no first run (the start looks itself) (%s)", said(adif).c_str());
    now = (long long)time(nullptr);
    setTime(@"adifCheckedAt", now - 8 * 86400);
    auto looked = runOnce(@"adifcheck", false);
    long long at = iniTime("adifCheckedAt");
    std::string note = iniValue("adifUpdateNote");
    CHECK(looked->ended && looked->result == NSBackgroundActivityResultFinished && looked->workOnMain && at >= now &&
              note.find("ADIF 3.1.8") != std::string::npos,
          "the weekly ADIF check's chore, a week after the last look: looked (the fixture answered), adifCheckedAt written, its work on "
          "the main thread (told %ld, on the main thread %d, looked %lld s ago: %s)",
          looked->result, looked->workOnMain, (long long)time(nullptr) - at, note.c_str());
    setTime(@"adifCheckedAt", now - 6 * 86400);
    auto notYet = runOnce(@"adifcheck", false);
    CHECK(notYet->ended && notYet->result == NSBackgroundActivityResultFinished && iniTime("adifCheckedAt") == now - 6 * 86400,
          "the weekly ADIF check's chore, six days after the last look: no look (told %ld, last look %lld s ago)", notYet->result,
          (long long)time(nullptr) - iniTime("adifCheckedAt"));
    setTime(@"adifCheckedAt", now - 8 * 86400);
    auto putOff = runOnce(@"adifcheck", true);
    CHECK(putOff->ended && putOff->result == NSBackgroundActivityResultDeferred && iniTime("adifCheckedAt") == now - 8 * 86400,
          "the weekly ADIF check's chore, put off by the system: no look, still due (told %ld, last look %lld s ago)", putOff->result,
          (long long)time(nullptr) - iniTime("adifCheckedAt"));

    // Switched off on Settings' Linting page: the chore stopped, and a run already on its way to the main thread does nothing.
    long long scheduledAs = [chore(@"adifcheck")[@"made"] longLongValue];
    NSSwitch *weekly = settingsSwitch(@"linting", @"settings.adifversion.weekly");
    auto onItsWay = start(@"adifcheck", false);
    turn(weekly, false);
    NSDictionary *off = chore(@"adifcheck");
    if (onItsWay->began) waitUntil([&] { return onItsWay->ended; });
    CHECK(iniValue("adifCheckWeekly") == "0" && !off && onItsWay->ended && iniTime("adifCheckedAt") == now - 8 * 86400,
          "the weekly ADIF check switched off: its chore stopped (%s), and a run on its way looked not (ended %d, last look %lld s ago)",
          said(off).c_str(), onItsWay->ended, (long long)time(nullptr) - iniTime("adifCheckedAt"));
    turn(weekly, true);
    NSDictionary *on = chore(@"adifcheck");
    CHECK(iniValue("adifCheckWeekly") != "0" && is(on, @"org.nextpad.adiflint.chore.adifcheck", 86400, 43200, -1) &&
              [on[@"made"] longLongValue] > scheduledAs,
          "the weekly ADIF check switched on again: its chore scheduled again (%s)", said(on).c_str());

    // As the run found them: backups on or off, the last backup's and the last look's times, Settings' page.
    if (!autoBackupBefore) turn(backups, false);
    setTime(@"dbLastBackupEpoch", backupBefore);
    setTime(@"adifCheckedAt", lookedBefore);
    if (!pageKept.empty()) showSettingsPage(@(pageKept.c_str()));
    if (!settingsShown) doneWithSettings();
}

}  // namespace chores
