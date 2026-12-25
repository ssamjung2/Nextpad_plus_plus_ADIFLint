// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' Database page: see DatabasePage.h. Its parts: the page's table for search; its two groups, filled from the database
// whenever it changes (Local Logbooks, a card each; Spots and Backups); a logbook's actions; the spots' and backups' actions; and
// search's entries, which read the logbooks only when the database has changed.
#import "Settings/Pages/DatabasePage.h"
#import "Settings/SettingsInternal.h"
#import "Settings/SettingsWindowInternal.h"

#import "UI/Presenting.h"
#import "UI/Theme.h"
#import "UI/WrapRow.h"
#import "Foundation/L10n.h"

#import "Services/LocalDB.h"

#include "Foundation/PluginHost.h"

#import "Foundation/Strings.h"
#import "Foundation/Observe.h"
#import "Foundation/Signposts.h"

#include <algorithm>
#include <optional>

using namespace settingsinternal;

namespace {

// Keep them's choices, in days (0: for ever); keepTitle names each.
const int kKeepDays[] = {1, 7, 30, 90, 365, 0};
// The local logbooks as last read, by the page when it fills or by search when it needs them: what search names.
std::vector<adif::db::Logbook> &keptLogbooks() {
    static std::vector<adif::db::Logbook> books;
    return books;
}
// localdb::changes() when they were read; none yet.
std::optional<unsigned long> &keptAt() {
    static std::optional<unsigned long> at;
    return at;
}

// What a logbook's card shows but its count: a card is made again only when this changes, so a name being typed in it stays.
bool sameCard(const adif::db::Logbook &a, const adif::db::Logbook &b) {
    return a.id == b.id && a.name == b.name && a.callsign == b.callsign && a.created == b.created && a.lastQso == b.lastQso;
}

NSString *keepTitle(int d) { return d == 0 ? T(@"For ever") : d == 1 ? T(@"1 day") : d == 365 ? T(@"1 year") : TF(@"{n} days", @{@"n" : @(d)}); }

// What the page shows, in its order: each group's heading, then what is in it (Search.h, searchEntries); the page labels its rows
// from it, so each label is written once.
const settingssearch::Entries &entries() {
    static const settingssearch::Entries table = {
        {@"settings.database", nil, N(@"Local Logbooks")},
        {@"settings.database", @"settings.database.add", N(@"Add…")},
        {@"settings.database.data", nil, N(@"Spots and Backups")},
        {@"settings.database.data", @"settings.db.spots.switch", N(@"Recorded Spots"), nil, &settings::dbRecordSpots.spec},
        {@"settings.database.data", @"settings.db.spots.keep", N(@"Keep them"), nil, &settings::dbKeepSpotDays.spec, true, nil,
         ^NSString * {
             for (int d : kKeepDays)
                 if (d == localdb::keepDays()) return keepTitle(d);
             return keepTitle(30);
         }},
        {@"settings.database.data", @"settings.db.spots.clear", N(@"Clear Recorded Spots")},
        {@"settings.database.data", @"settings.db.backup.switch", N(@"Backup & Restore"), nil, &settings::dbAutoBackup.spec},
        {@"settings.database.data", @"settings.db.backup.now", N(@"Back Up Now…")},
        {@"settings.database.data", @"settings.db.backup.restore", N(@"Restore…")},
        {@"settings.database.data", @"settings.db.backup.show", N(@"Show in Finder")},
        {@"settings.database.data", @"settings.db.backup.check", N(@"Check and Compact")},
    };
    return table;
}
NSString *label(NSString *group, NSString *control) { return settingssearch::label(entries(), group, control); }
NSString *groupTitle(NSString *group) { return settingssearch::title(entries(), group, nil); }  // English: sectionGroup translates

}  // namespace

@implementation ADIFDatabasePage {
    NSStackView *_dbBooks;                                     // Database: the logbooks' cards
    NSMutableDictionary<NSString *, ADIFSourceCard *> *_dbBookCards;
    NSMutableDictionary<NSString *, NSTextField *> *_dbBookNames;
    NSButton *_dbAdd;
    NSStackView *_dbDataGroup;
    NSSwitch *_dbSpotsSwitch, *_dbAutoBackup;
    NSPopUpButton *_dbKeep;
    NSTextField *_dbProblem, *_dbFile;
    ADIFSettingRow *_dbKeepRow;    // its note: how many spots are kept, since when
    NSTextField *_dbBackupStatus;  // under the backups' buttons: the last backup, or what a button did
    id _dbObserver;
    std::vector<adif::db::Logbook> _dbCardsFrom;  // what the cards were made from (sameCard)
    bool _dbCardsMade;
}

- (NSArray<NSView *> *)sections {
    NSStackView *books = [self databaseSection];
    for (NSStackView *group in @[ books, _dbDataGroup ]) [self registerGroup:group];
    return @[ books, _dbDataGroup ];
}

#pragma mark - The groups

// Local Logbooks (a card each), and Spots and Backups.

- (NSStackView *)databaseSection {
    NSView *help = explained(@"ADIF Lint's own database, on this Mac: local logbooks, the spots it records, and backups of them. A local "
                             @"logbook keeps each QSO once, and Sync can send QSOs to it as it does to a log file.",
                             @"One SQLite file, ADIFLint.sqlite in the plugin's settings folder. A QSO is the same one when its call, date, "
                             @"minute, band and mode are: added again, it is left as it was. A logbook can be exported as an ADIF file at "
                             @"any time. A backup is a copy of the whole file; Restore puts one back, saving the database as it was first.");
    help.identifier = @"settings.database.help";
    _dbBookCards = [NSMutableDictionary dictionary];
    _dbBookNames = [NSMutableDictionary dictionary];
    _dbBooks = cardList(@"settings.db.books");
    _dbAdd = [NSButton buttonWithTitle:label(@"settings.database", @"settings.database.add") target:self action:@selector(dbAddLogbook:)];
    _dbAdd.identifier = @"settings.database.add";
    _dbProblem = wrapping(@"", theme::small(), theme::error());
    _dbProblem.identifier = @"settings.database.problem";
    NSStackView *books = sectionGroup(groupTitle(@"settings.database"), @"books.vertical", @[ help, _dbProblem, _dbBooks ], @"settings.database",
                                      NO, _dbAdd);

    // Spots and Backups: a card of rows (the Settings plan's section 5), each switch a row of its own, what it does its note and the
    // details behind the i beside its name: Recorded Spots on or off, how long they are kept (how many there are its note), Clear;
    // Backup & Restore's daily backup on or off, its buttons, what they did.
    _dbSpotsSwitch = [self toggleWithAction:@selector(dbSpotsToggled:)];
    _dbSpotsSwitch.identifier = @"settings.db.spots.switch";
    _dbKeep = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    _dbKeep.identifier = @"settings.db.spots.keep";
    for (int d : kKeepDays) {
        [_dbKeep addItemWithTitle:keepTitle(d)];
        _dbKeep.lastItem.representedObject = @(d);
    }
    _dbKeep.target = self;
    _dbKeep.action = @selector(dbKeepChosen:);
    NSButton *clear = [NSButton buttonWithTitle:label(@"settings.database.data", @"settings.db.spots.clear") target:self
                                         action:@selector(dbClearSpots:)];
    clear.identifier = @"settings.db.spots.clear";
    ADIFSettingRow *spots = settingRow(label(@"settings.database.data", @"settings.db.spots.switch"),
                                       T(@"The spots the spot sources bring (DX cluster nodes, PSKReporter, Spothole, ClubsOTA, WSJT-X's "
                                         @"decodes), kept for your own analysis while this is on."),
                                       @"Recorded while the Map shows spots or the Spots panel shows, at most every 10 seconds, each spot "
                                       @"once; the ones older than the time chosen go each hour.",
                                       @[ _dbSpotsSwitch ]);
    _dbKeepRow = settingRow(label(@"settings.database.data", @"settings.db.spots.keep"), nil, nil, @[ steady(_dbKeep) ]);
    _dbKeepRow.note.identifier = @"settings.db.status.db.spots";

    // Backup & Restore.
    _dbAutoBackup = [self toggleWithAction:@selector(dbAutoBackupToggled:)];
    _dbAutoBackup.identifier = @"settings.db.backup.switch";
    NSButton *backup = [NSButton buttonWithTitle:label(@"settings.database.data", @"settings.db.backup.now") target:self
                                          action:@selector(dbBackUp:)];
    backup.identifier = @"settings.db.backup.now";
    NSButton *restore = [NSButton buttonWithTitle:label(@"settings.database.data", @"settings.db.backup.restore") target:self
                                           action:@selector(dbRestore:)];
    restore.identifier = @"settings.db.backup.restore";
    NSButton *show = [NSButton buttonWithTitle:label(@"settings.database.data", @"settings.db.backup.show") target:self
                                        action:@selector(dbShowInFinder:)];
    show.identifier = @"settings.db.backup.show";
    NSButton *check = [NSButton buttonWithTitle:label(@"settings.database.data", @"settings.db.backup.check") target:self
                                         action:@selector(dbCheck:)];
    check.identifier = @"settings.db.backup.check";
    ADIFSettingRow *backups = settingRow(label(@"settings.database.data", @"settings.db.backup.switch"),
                                         T(@"A backup is a copy of the whole database. Its switch backs it up each day by itself, keeping the newest "
                                           @"seven in the Backups folder beside it."),
                                         @"Back Up Now saves a copy where you choose. Restore puts a backup back, after saving the database as it "
                                         @"is now among the backups, so a restore can itself be undone. Check and Compact checks the file's "
                                         @"integrity and frees unused space.",
                                         @[ _dbAutoBackup ]);
    _dbBackupStatus = wrapping(@"", theme::small(), theme::faint());
    _dbBackupStatus.identifier = @"settings.db.status.db.backup";
    _dbFile = wrapping(@"", theme::small(), theme::faint());
    _dbFile.identifier = @"settings.database.file";
    // The buttons at the trailing edge (Settings' button rows), on as many lines as the card's width needs.
    NSArray<NSView *> *rows = [withRules(@[ spots, withNoteBelow(_dbKeepRow) ]) arrayByAddingObject:trailingButtons(@[ clear ])];
    rows = [[rows arrayByAddingObject:settingsRule()] arrayByAddingObjectsFromArray:@[
        backups, trailingButtons(@[ backup, restore, show, check ]), _dbBackupStatus
    ]];
    _dbDataGroup = sectionGroup(groupTitle(@"settings.database.data"), @"externaldrive", [@[ _dbFile ] arrayByAddingObjectsFromArray:rows],
                                @"settings.database.data", YES, nil);
    if (!_dbObserver) {
        __weak ADIFDatabasePage *weakSelf = self;
        _dbObserver = ui::observe(ADIFDatabaseChangedNotification, nil, self, ^(NSNotification *) {
            ADIFDatabasePage *me = weakSelf;
            if (me.offScreen) me.stale = YES;  // filled when Settings is opened again
            else [me fillDatabase];
        });
    }
    [self fillDatabase];
    return books;
}

static NSString *byteText(long long bytes) {
    return [NSByteCountFormatter stringFromByteCount:bytes countStyle:NSByteCountFormatterCountStyleFile];
}

// Settings opened again after the database changed while it was closed.
- (void)fillIfStale {
    if (!self.stale) return;
    self.stale = NO;
    [self fillDatabase];
}

// The logbooks' cards (fillBooks:), the spots' and backups' lines.
- (void)fillDatabase {
    SIGNPOST_INTERVAL(signposts::settings(), "fillDatabase");  // the harness counts it while Settings is closed
    std::vector<adif::db::Logbook> books;
    long long spots = 0, oldest = 0, bytes = 0;
    bool open = false;
    localdb::with([&](adif::db::Database &d) {
        open = d.isOpen();
        if (!open) return;
        books = d.logbooks();
        keptLogbooks() = books, keptAt() = localdb::changes();
        spots = d.spotCount();
        oldest = d.oldestSpot();
        bytes = d.fileBytes();
    });
    std::string problem = open ? std::string() : localdb::problem();
    _dbProblem.stringValue = problem.empty() ? @"" : TF(@"The database couldn't be opened: {why}", @{@"why" : ADIFString(problem)});
    _dbProblem.hidden = problem.empty();
    _dbAdd.enabled = open;
    [self fillBooks:books];
    // Recorded Spots.
    BOOL record = localdb::recordSpots();
    _dbSpotsSwitch.state = record ? NSControlStateValueOn : NSControlStateValueOff;
    NSInteger keepAt = [_dbKeep indexOfItemWithRepresentedObject:@(localdb::keepDays())];
    [_dbKeep selectItemAtIndex:keepAt < 0 ? 2 : keepAt];
    NSString *spotsLine =
        !spots ? T(@"None recorded yet.")
               : TF(@"{n} since {date}", @{@"n" : ADIFString(adifhost::plural((size_t)spots, "spot")),
                                          @"date" : [NSDateFormatter localizedStringFromDate:[NSDate dateWithTimeIntervalSince1970:(double)oldest]
                                                                                   dateStyle:NSDateFormatterMediumStyle
                                                                                   timeStyle:NSDateFormatterNoStyle]});
    [_dbKeepRow setNoteText:spotsLine];
    // Backup & Restore.
    BOOL autoOn = localdb::autoBackup();
    _dbAutoBackup.state = autoOn ? NSControlStateValueOn : NSControlStateValueOff;
    std::string last = localdb::lastBackup();
    _dbBackupStatus.stringValue = last.empty() ? T(@"Not backed up yet.") : TF(@"Last backed up {when}.", @{@"when" : ADIFString(last)});
    _dbBackupStatus.hidden = NO;
    _dbFile.stringValue = open ? TF(@"{file}, {size}",
                                    @{@"file" : ADIFString(localdb::path()).stringByAbbreviatingWithTildeInPath, @"size" : byteText(bytes)})
                               : @"";
    [self summarize];
}

// The logbooks' cards (an open one stays open): made again only when what a card shows but its count changed (a logbook added, renamed or
// removed, or a newer last QSO), so a name being typed stays through each batch of recorded spots; else each card's count follows.
- (void)fillBooks:(const std::vector<adif::db::Logbook> &)books {
    if (_dbCardsMade && books.size() == _dbCardsFrom.size() && std::equal(books.begin(), books.end(), _dbCardsFrom.begin(), sameCard)) {
        for (const adif::db::Logbook &b : books)
            _dbBookCards[[NSString stringWithFormat:@"db.book.%lld", b.id]].statePill.stringValue =
                ADIFString(adifhost::plural((size_t)b.qsos, "QSO"));
        return;
    }
    _dbCardsFrom = books, _dbCardsMade = true;
    NSMutableSet<NSString *> *wasOpen = [NSMutableSet set];
    for (NSString *k in _dbBookCards)
        if (_dbBookCards[k].expanded) [wasOpen addObject:k];
    for (NSView *v in [_dbBooks.arrangedSubviews copy]) [v removeFromSuperview];
    [_dbBookCards removeAllObjects];
    [_dbBookNames removeAllObjects];
    if (books.empty()) {
        NSTextField *none = wrapping(@"No logbooks yet: Add… makes one.", theme::small(), theme::faint());
        none.identifier = @"settings.database.none";
        [_dbBooks addArrangedSubview:none];
        [none.widthAnchor constraintEqualToAnchor:_dbBooks.widthAnchor].active = YES;
    }
    for (const adif::db::Logbook &b : books) {
        NSString *idStr = [NSString stringWithFormat:@"%lld", b.id], *key = [@"db.book." stringByAppendingString:idStr];
        NSString *prefix = [@"settings.db.book." stringByAppendingString:idStr];
        NSTextField *name = [NSTextField textFieldWithString:ADIFString(b.name)];
        name.identifier = [prefix stringByAppendingString:@".name"];
        _dbBookNames[idStr] = name;
        auto button = ^(NSString *title, SEL action, NSString *suffix) {
            NSButton *btn = [NSButton buttonWithTitle:T(title) target:self action:action];
            btn.identifier = [prefix stringByAppendingString:suffix];
            return btn;
        };
        // Its buttons at the trailing edge (Settings' button rows), Delete... on a row of its own.
        ADIFWrapRow *row = trailingButtons(@[
            button(@"Rename", @selector(dbRename:), @".rename"), button(@"Export as ADIF…", @selector(dbExport:), @".export"),
            button(@"Add the Open Log's QSOs", @selector(dbAddOpenLog:), @".addlog")
        ]);
        ADIFWrapRow *danger = trailingButtons(@[ button(@"Delete…", @selector(dbDelete:), @".delete") ]);
        std::string when = b.lastQso.size() == 8 ? b.lastQso.substr(0, 4) + "-" + b.lastQso.substr(4, 2) + "-" + b.lastQso.substr(6, 2) : "";
        // Its count is in its pill; the line under its name gives its last QSO's date, and whose it is (its callsign).
        NSString *subtitle = [(when.empty() ? T(@"No QSOs yet") : TF(@"Last QSO {date}", @{@"date" : ADIFString(when)}))
            stringByAppendingString:b.callsign.empty() ? @"" : ADIFString(" · " + b.callsign)];
        ADIFSourceCard *card = [[ADIFSourceCard alloc] initWithKey:key title:ADIFString(b.name) subtitle:subtitle symbol:@"book.closed" toggle:nil
            pills:@[] about:TF(@"Made {date}. Sync can keep QSOs here as it does in a log file.", @{@"date" : ADIFString(b.created.substr(0, 10))})
            details:nil body:@[ settingRow(T(@"Name"), nil, nil, @[ steady(name) ]), row, danger ]];
        card.statePill.stringValue = ADIFString(adifhost::plural((size_t)b.qsos, "QSO"));
        _dbBookCards[key] = card;
        [_dbBooks addArrangedSubview:card];
        [card.widthAnchor constraintEqualToAnchor:_dbBooks.widthAnchor].active = YES;
        if ([wasOpen containsObject:key]) [card setExpanded:YES];
    }
}

#pragma mark - The actions of a logbook

// The logbook a card's control belongs to ("settings.db.book.3.export" -> 3).
static long long dbBookOf(NSView *v) {
    NSArray<NSString *> *parts = [v.identifier componentsSeparatedByString:@"."];
    return parts.count >= 5 ? parts[3].longLongValue : 0;
}

- (void)dbAddLogbook:(id)sender {
    // A new logbook, named so it is unique; its card opens with its name to change.
    long long id_ = -1;
    std::string error;
    std::string call = settings::stationCall.get(), now = adifhost::utcNow("%Y-%m-%dT%H:%M:%SZ");
    localdb::with([&](adif::db::Database &d) {
        for (int n = 1; n < 100 && id_ < 0; ++n)
            id_ = d.createLogbook(n == 1 ? tr("New Logbook") : trf("New Logbook {n}", {{"n", std::to_string(n)}}), call, now, &error);
    });
    [self fillDatabase];
    ADIFSourceCard *card = _dbBookCards[[NSString stringWithFormat:@"db.book.%lld", id_]];
    [card setExpanded:YES];
    [card scrollRectToVisible:card.bounds];
    NSTextField *name = _dbBookNames[[NSString stringWithFormat:@"%lld", id_]];
    if (name) [self.settings.view.window makeFirstResponder:name];
}

- (void)dbRename:(NSButton *)sender {
    long long id_ = dbBookOf(sender);
    NSTextField *name = _dbBookNames[[NSString stringWithFormat:@"%lld", id_]];
    std::string error;
    bool ok = false;
    std::string newName = ADIFStd(name.stringValue);
    localdb::with([&](adif::db::Database &d) { ok = d.renameLogbook(id_, newName, &error); });
    if (!ok) _dbBookCards[[NSString stringWithFormat:@"db.book.%lld", id_]].statusLine.stringValue = ADIFString(error);
    else [self fillDatabase];
}

- (void)dbExport:(NSButton *)sender {
    long long id_ = dbBookOf(sender);
    NSString *name = _dbBookNames[[NSString stringWithFormat:@"%lld", id_]].stringValue ?: @"Logbook";
    NSString *suggested = [name stringByAppendingPathExtension:@"adi"];
    // A sheet on the window the button is in (HIG Sheets: "choosing a location to save it"); the tests' ADIFLINT_TEST_SAVE_DIR answers.
    ui::chooseSave(sender.window ?: self.settings.view.window, suggested, nil, ^(const std::string &path) {
        if (path.empty()) return;
        std::string text;
        std::string now = adifhost::utcNow("%Y%m%d %H%M%S");
        localdb::with([&](adif::db::Database &d) { text = d.exportAdif(id_, ADIFLINT_VERSION, now); });
        NSError *error = nil;
        BOOL ok = [[NSData dataWithBytes:text.data() length:text.size()] writeToFile:ADIFString(path) options:NSDataWritingAtomic error:&error];
        self->_dbBookCards[[NSString stringWithFormat:@"db.book.%lld", id_]].statusLine.stringValue =
            ok ? TF(@"Exported to {file}.", @{@"file" : ADIFString(path).lastPathComponent}) : (error.localizedDescription ?: T(@"Not exported."));
    });
}

- (void)dbAddOpenLog:(NSButton *)sender {
    long long id_ = dbBookOf(sender);
    std::vector<adif::FieldList> records;
    try {
        NppHandle h = adifhost::scintilla();
        const adif::LintResult &r = adifhost::lint(h);
        for (const adif::Record &rec : adif::records(adifhost::text(h), r.model)) records.push_back(rec.fields);
    } catch (...) {
    }
    adif::db::AddResult added;
    std::string error;
    std::string source = adifhost::documentName(), now = adifhost::utcNow("%Y-%m-%dT%H:%M:%SZ");
    localdb::with([&](adif::db::Database &d) { added = d.addQsos(id_, records, source, now, &error); });
    [self fillDatabase];
    _dbBookCards[[NSString stringWithFormat:@"db.book.%lld", id_]].statusLine.stringValue =
        !error.empty() ? ADIFString(error)
                       : TF(@"{added} from {log}; {again} it had already.", @{@"added" : ADIFString(adifhost::plural(added.added, "QSO")),
                                                                              @"log" : ADIFString(source), @"again" : @(added.duplicates)});
}

- (void)dbDelete:(NSButton *)sender {
    long long id_ = dbBookOf(sender);
    NSString *name = _dbBookNames[[NSString stringWithFormat:@"%lld", id_]].stringValue ?: @"";
    __weak ADIFDatabasePage *weakSelf = self;
    [self ask:TF(@"Delete the logbook {name}?", @{@"name" : name})
        details:T(@"Its QSOs go with it. Export it as ADIF first if you want to keep them; a backup also has it.")
         action:T(@"Delete")
           from:sender
           then:^{
               std::string error;
               localdb::with([&](adif::db::Database &d) { d.deleteLogbook(id_, &error); });
               [weakSelf fillDatabase];
           }];
}

#pragma mark - Spots and backups

- (void)dbSpotsToggled:(NSSwitch *)sender {
    localdb::setRecordSpots(sender.state == NSControlStateValueOn);
}

- (void)dbKeepChosen:(NSPopUpButton *)sender {
    localdb::setKeepDays(((NSNumber *)sender.selectedItem.representedObject).intValue);
    [self fillDatabase];
}

// The recorded spots come back only from a backup: asked first, with their count, as Delete is.
- (void)dbClearSpots:(id)sender {
    long long spots = 0;
    localdb::with([&](adif::db::Database &d) {
        if (d.isOpen()) spots = d.spotCount();
    });
    if (spots <= 0) return [self fillDatabase];  // none to clear
    __weak ADIFDatabasePage *weakSelf = self;
    [self ask:TF(@"Clear {spots}?", @{@"spots" : ADIFString(adifhost::plural(static_cast<size_t>(spots), "recorded spot"))})
        details:T(@"They come back only from a backup that has them.")
         action:T(@"Clear")
           from:sender
           then:^{
               localdb::with([](adif::db::Database &d) { d.clearSpots(); });
               [weakSelf fillDatabase];
           }];
}

- (void)dbAutoBackupToggled:(NSSwitch *)sender {
    localdb::setAutoBackup(sender.state == NSControlStateValueOn);
}

- (void)dbBackUp:(id)sender {
    NSString *suggested = ADIFString("ADIF Lint " + adifhost::utcNow("%Y-%m-%d %H%M") + ".sqlite");
    NSWindow *window = ([sender isKindOfClass:NSView.class] ? ((NSView *)sender).window : nil) ?: self.settings.view.window;
    ui::chooseSave(window, suggested, nil, ^(const std::string &path) {  // a sheet on its window; the tests' ADIFLINT_TEST_SAVE_DIR answers
        if (path.empty()) return;
        std::string error;
        bool ok = localdb::backupTo(path, &error);
        [self fillDatabase];
        self->_dbBackupStatus.stringValue = ok ? TF(@"Backed up to {file}.", @{@"file" : ADIFString(path).lastPathComponent})
                                                : TF(@"Not backed up: {why}", @{@"why" : ADIFString(error)});
    });
}

- (void)dbRestore:(id)sender {
    // The backup chosen in an open panel, a sheet on the window the button is in; the tests' ADIFLINT_TEST_OPEN_FILE answers.
    if (const char *file = getenv("ADIFLINT_TEST_OPEN_FILE")) return [self restoreFrom:std::string(file) askedBy:sender];
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.canChooseDirectories = NO;
    panel.directoryURL = [NSURL fileURLWithPath:ADIFString(localdb::backupFolder())];
    NSWindow *window = ([sender isKindOfClass:NSView.class] ? ((NSView *)sender).window : nil) ?: self.settings.view.window;
    ui::runPanel(panel, window, ^(NSURL *url) {
        if (url) [self restoreFrom:ADIFStd(url.path) askedBy:sender];
    });
}

// The backup at `path` read, then restored once asked (from `sender`, whose window the question is a sheet on). `path` by value: the
// answer's block keeps its own copy.
- (void)restoreFrom:(std::string)path askedBy:(id)sender {
    adif::db::BackupInfo info;
    std::string error;
    if (!adif::db::Database::readBackup(path, &info, &error)) {
        _dbBackupStatus.stringValue = TF(@"Not restored: {why}", @{@"why" : ADIFString(error)});
        return;
    }
    // Everything in the database replaced (saved among the backups first): asked, as Delete is.
    __weak ADIFDatabasePage *weakSelf = self;
    [self ask:T(@"Restore this backup?")
        details:TF(@"It has {books}, {qsos} and {spots}{when}. Everything in the database now is replaced; it is saved among the "
                   @"backups first.",
                   @{@"books" : ADIFString(adifhost::plural((size_t)info.logbooks, "logbook")),
                     @"qsos" : ADIFString(adifhost::plural((size_t)info.qsos, "QSO")),
                     @"spots" : ADIFString(adifhost::plural((size_t)info.spots, "spot")),
                     @"when" : info.created.empty() ? @"" : TF(@", from {when}", @{@"when" : ADIFString(info.created)})})
         action:T(@"Restore")
           from:sender
           then:^{
               ADIFDatabasePage *me = weakSelf;
               if (!me) return;
               std::string why;
               bool ok = localdb::restoreFrom(path, &why);
               [me fillDatabase];
               me->_dbBackupStatus.stringValue = ok ? TF(@"Restored from {file}.", @{@"file" : ADIFString(path).lastPathComponent})
                                                    : TF(@"Not restored: {why}", @{@"why" : ADIFString(why)});
           }];
}

- (void)dbShowInFinder:(id)sender {
    [[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:@[ [NSURL fileURLWithPath:ADIFString(localdb::path())] ]];
}

- (void)dbCheck:(id)sender {
    std::string problem, error;
    bool ok = false;
    localdb::with([&](adif::db::Database &d) { ok = d.isOpen() && d.integrityOk(&problem) && d.compact(&error); });
    [self fillDatabase];
    _dbBackupStatus.stringValue = ok ? T(@"The database is sound, and compacted.")
                                              : TF(@"A problem: {why}", @{@"why" : ADIFString(problem.empty() ? error : problem)});
}

#pragma mark - Summary and search

// What its group's heading says (Settings' summarize).
- (void)summarizeGroups {
    auto say = ^(NSString *ident, NSString *text) { [self say:text ofGroup:ident]; };
    NSUInteger books = _dbBookCards.count;
    say(@"settings.database", books ? TP(@"{n} logbook", @"{n} logbooks", (long long)books) : T(@"none yet"));
}

+ (settingssearch::Entries)searchEntries {
    // The table, with each local logbook's card (its name) after Local Logbooks' Add. The logbooks are read here when they may have
    // changed since they were read (or never were: the page not shown in this session), from a database that exists: searching never
    // makes one.
    if (keptAt() != localdb::changes() && [NSFileManager.defaultManager fileExistsAtPath:ADIFString(localdb::path())]) {
        localdb::with([](adif::db::Database &d) {
            if (d.isOpen()) keptLogbooks() = d.logbooks();
        });
        keptAt() = localdb::changes();
    }
    settingssearch::Entries out = entries();
    size_t at = 2;
    for (const adif::db::Logbook &b : keptLogbooks())
        out.insert(out.begin() + (long)at++, {@"settings.database", [NSString stringWithFormat:@"settings.db.disclosure.db.book.%lld", b.id],
                                              ADIFString(b.name), nil, nullptr, false});
    return out;
}

@end
