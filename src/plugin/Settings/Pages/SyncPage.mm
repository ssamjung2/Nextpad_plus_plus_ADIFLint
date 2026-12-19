// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' Sync page: see SyncPage.h. Its parts: its search table; the pipelines' group (Start Sync, Start when Nextpad++ starts,
// Sync Activity…); a pipeline's card, with sub-cards for its sources, each step and each place its QSOs go; the cards' state; each
// change, kept at once (each Remove asks first); and the heading and search.
#import "Settings/Pages/SyncPage.h"
#import "Settings/SettingsInternal.h"

#import "UI/Theme.h"
#import "Foundation/L10n.h"
#import "UI/Controls.h"
#import "UI/Presenting.h"
#import "Foundation/Observe.h"
#import "Foundation/Signposts.h"

#import "Services/LocalDB.h"
#import "Services/Applications.h"
#import "Services/Capture.h"
#import "Services/Sync.h"
#import "Windowing/Panels.h"

#include "Foundation/PluginHost.h"
#include "adif_layout.h"

#include <algorithm>
#include <map>
#import "Foundation/Strings.h"
#import "Foundation/SettingChanged.h"

// Start Sync's title while Sync runs.
static NSString *const kStopSync = N(@"Stop Sync");

using namespace settingsinternal;

namespace {

// What the page shows, in its order: each group's heading, then what is in it (Search.h, searchEntries); the page labels its rows
// from it, so each label is written once.
const settingssearch::Entries &entries() {
    static const settingssearch::Entries table = {
        {@"settings.sync", nil, N(@"Pipelines")},
        {@"settings.sync", @"settings.sync.add", N(@"Add…")},
        {@"settings.sync", @"settings.sync.startstop", N(@"Start Sync")},
        {@"settings.sync", @"settings.sync.autostart", N(@"Start when Nextpad++ starts"), nil, &settings::monitorAutoStart.spec},
        {@"settings.sync", @"settings.sync.activity", N(@"Sync Activity…")},
    };
    return table;
}
NSString *label(NSString *group, NSString *control) { return settingssearch::label(entries(), group, control); }
NSString *groupTitle(NSString *group) { return settingssearch::title(entries(), group, nil); }  // English: sectionGroup translates

}  // namespace


@implementation ADIFSyncPage {
    NSStackView *_syncView, *_syncCards;                       // Sync: the pipelines' cards
    NSMutableDictionary<NSString *, ADIFSourceCard *> *_syncCardsByKey;  // "sync.<id>"
    NSMutableDictionary<NSString *, NSString *> *_syncLogs;    // each pipeline's log as chosen, until Save
    NSButton *_syncStart, *_syncAdd;
    NSSwitch *_syncAuto;
    NSTextField *_syncState;
    NSArray *_syncObserver;
}

- (NSArray<NSView *> *)sections {
    NSStackView *pipelines = [self syncSection];
    [self registerGroup:pipelines];
    return @[ pipelines ];
}

#pragma mark - The pipelines

// The Logs pipelines (Services/Sync.h): from the applications, through the steps, into a log, a local logbook and online logbooks,
// each when chosen.

- (NSStackView *)syncSection {
    NSView *help = explained(
        @"Sync takes the QSOs your applications log and puts them where you want them: into a log (always: it keeps the record "
        @"of what was sent), a local logbook, and your online logbooks, each when you choose. It runs while Nextpad++ runs, "
        @"whether or not this window is open; Sync Activity shows what it is doing.",
        @"An online logbook is sent only the QSOs Sync itself put into the log, never the log's older ones, at the rate its "
        @"service allows; a QSO the log says was sent (Y) or must not be (N) isn't sent. A busy service is tried again later, and "
        @"one that refuses your account stops until you fix it. QSOs that went up are marked in the log, as Uploads & "
        @"Confirmations marks them (when the log is open in another tab, when you next switch to it). QRZ.com is only ever sent "
        @"a new QSO, never a replacement. QSOs no pipeline takes go into Sync Activity's own log.");
    help.identifier = @"settings.sync.help";
    _syncStart = [NSButton buttonWithTitle:label(@"settings.sync", @"settings.sync.startstop") target:self action:@selector(syncStartStop:)];
    _syncStart.identifier = @"settings.sync.startstop";
    // Start when Nextpad++ starts: a setting, a row with its switch (the Settings plan's section 5); Start Sync and Sync Activity...:
    // actions, at the trailing edge, as Settings' button rows are.
    _syncAuto = [self toggleWithAction:@selector(syncAutoChanged:)];
    _syncAuto.identifier = @"settings.sync.autostart";
    ADIFSettingRow *autoRow = settingRow(label(@"settings.sync", @"settings.sync.autostart"), nil, nil, @[ _syncAuto ]);
    NSButton *activity = [NSButton buttonWithTitle:label(@"settings.sync", @"settings.sync.activity")
                                            target:self
                                            action:@selector(syncShowActivity:)];
    activity.identifier = @"settings.sync.activity";
    ADIFWrapRow *controls = trailingButtons(@[ _syncStart, activity ]);
    _syncState = wrapping(@"", theme::small(), theme::faint());
    _syncState.identifier = @"settings.sync.state";
    _syncCards = cardList(@"settings.sync.cards");
    _syncCardsByKey = [NSMutableDictionary dictionary];
    _syncLogs = [NSMutableDictionary dictionary];
    _syncAdd = [NSButton buttonWithTitle:label(@"settings.sync", @"settings.sync.add") target:self action:@selector(syncAdd:)];
    _syncAdd.identifier = @"settings.sync.add";
    _syncAdd.toolTip = T(@"A new Logs pipeline: QSOs from your applications into a log, with their station fields and country data");
    if (!_syncObserver) {
        __weak ADIFSyncPage *weakSelf = self;
        void (^update)(NSNotification *) = ^(NSNotification *) {
            ADIFSyncPage *me = weakSelf;
            if (me.offScreen) me.stale = YES;  // filled when Settings is opened again
            else [me fillSyncStatus];
        };
        _syncObserver = @[
            ui::observeOnMain(ADIFSyncChangedNotification, nil, self, update),
            ui::observeOnMain(ADIFApplicationsChangedNotification, nil, self, update),
            ui::observeOnMain(ADIFAccountsChangedNotification, nil, self, update),
            // Sync Activity's Start when Nextpad++ starts is the same setting: shown here at once.
            settings::observe({&settings::monitorAutoStart.spec}, self, ^(NSNotification *) {
                ADIFSyncPage *me = weakSelf;
                if (me) me->_syncAuto.state = settings::monitorAutoStart.get() ? NSControlStateValueOn : NSControlStateValueOff;
            }),
        ];
    }
    _syncView = sectionGroup(groupTitle(@"settings.sync"), @"arrow.triangle.2.circlepath", @[ help, autoRow, controls, _syncState, _syncCards ],
                             @"settings.sync", NO, _syncAdd);
    [self rebuildSyncCards];
    [self fillSyncStatus];
    return _syncView;
}

// The view under `root` (or root itself) with this identifier, or nil.
static NSView *viewWithIdentifier(NSView *root, NSString *identifier) {
    if (!root) return nil;
    if ([root.identifier isEqualToString:identifier]) return root;
    for (NSView *v in root.subviews)
        if (NSView *found = viewWithIdentifier(v, identifier)) return found;
    return nil;
}

// A pipeline's control's id ("settings.sync.p1.save" -> "p1").
static std::string syncIdOf(NSView *v) {
    NSArray<NSString *> *parts = [v.identifier componentsSeparatedByString:@"."];
    return parts.count >= 4 ? ADIFStd(parts[2]) : std::string();
}

static NSString *syncTimingTitle(adif::sync::Timing t) {
    switch (t) {
        case adif::sync::Timing::AsLogged: return T(@"As logged");
        case adif::sync::Timing::EndOfSession: return T(@"At the end of a session");
        case adif::sync::Timing::EveryMinutes: return T(@"Every 30 minutes");
        case adif::sync::Timing::Daily: return T(@"Daily at 23:00");
        case adif::sync::Timing::OnRequest: return T(@"Only when I ask");
    }
    return @"";
}

#pragma mark - The card of a pipeline

// Sub-cards for where its QSOs come from, each step, and each place they go.

namespace {
const char *const kStepKinds[] = {"station", "country", "park", "program", "add", "remove"};
NSString *stepKindTitle(const std::string &kind) {
    return kind == "station" ? T(@"Station fields") : kind == "country" ? T(@"Country data") : kind == "park" ? T(@"Park data")
           : kind == "program" ? T(@"Program data") : kind == "add" ? T(@"Add a field") : kind == "remove" ? T(@"Remove a field") : @"";
}
NSString *stepTitle(const adif::sync::Step &st) {
    if (st.kind == "add")
        return st.field.empty() ? T(@"Add a field") : TF(st.replace ? @"Set {field}" : @"Add {field}", @{@"field" : ADIFString(st.field)});
    if (st.kind == "remove") return st.field.empty() ? T(@"Remove a field") : TF(@"Remove {field}", @{@"field" : ADIFString(st.field)});
    return stepKindTitle(st.kind);
}
NSString *stepAbout(const adif::sync::Step &st) {
    if (st.kind == "station") return T(
        @"The fields a QSO doesn't have (MY_GRIDSQUARE, MY_RIG…) from the station profile for its STATION_CALLSIGN, else the active profile.");
    if (st.kind == "country") return T(
        @"DXCC, COUNTRY, CQZ, ITUZ and CONT from the call's prefix (Country data, in Reference Data), where the QSO has none.");
    if (st.kind == "park")
        return T(@"The POTA or WWFF park the other station is activating: from its newest spot on the band, up to an hour before the QSO "
                 @"(POTA_REF or WWFF_REF, SIG and SIG_INFO), or from SIG and SIG_INFO. A POTA park's grid square and state are added "
                 @"where the QSO has none (POTA parks, in Reference Data).");
    if (st.kind == "program")
        return T(@"SOTA, IOTA, GMA and the other programs: the summit, island or reference the other station is activating, from its "
                 @"newest spot on the band (SOTA_REF, IOTA, SIG and SIG_INFO), or from SIG and SIG_INFO.");
    if (st.kind == "add")
        return st.replace ? T(@"Sets the field to this value, replacing one the QSO has.")
                          : T(@"Adds the field with this value when the QSO has none.");
    if (st.kind == "remove") return T(@"Takes the field out of each QSO (a program's own APP_ field, say).");
    return @"";
}
NSString *stepSymbol(const std::string &kind) {
    return kind == "station" ? @"person.crop.circle" : kind == "country" ? @"globe" : kind == "park" ? @"leaf" : kind == "program" ? @"mountain.2"
           : kind == "add" ? @"plus.rectangle" : @"minus.rectangle";
}
// The n-th part of a control's identifier ("settings.sync.p1.step.3.up": 4 is "3").
std::string idPart(NSView *v, NSUInteger n) {
    NSArray<NSString *> *parts = [v.identifier componentsSeparatedByString:@"."];
    return parts.count > n ? ADIFStd(parts[n]) : std::string();
}
}  // namespace

// Change a pipeline and keep it: Sync follows at once, and the cards are made again (those open stay open).
- (void)syncChange:(const std::string &)pid with:(void (^)(adif::sync::Pipeline &p))change {
    std::vector<adif::sync::Pipeline> list = syncengine::pipelines();
    for (adif::sync::Pipeline &p : list)
        if (p.id == pid) change(p);
    syncengine::setPipelines(list);
    [self rebuildSyncCards];
    [self fillSyncStatus];
}

- (ADIFSourceCard *)syncSubCard:(NSString *)key title:(NSString *)title subtitle:(NSString *)subtitle symbol:(NSString *)symbol
                         toggle:(NSSwitch *)toggle
                          about:(NSString *)about body:(NSArray<NSView *> *)body {
    ADIFSourceCard *card = [[ADIFSourceCard alloc] initWithKey:key title:title subtitle:subtitle symbol:symbol toggle:toggle pills:@[] about:about
                                                       details:nil body:body];
    card.statePill.hidden = YES;  // only the log's and the online logbooks' say something (fillSyncStatus)
    _syncCardsByKey[key] = card;
    return card;
}

// The cards afresh, in the pipelines' order; the cards (and sub-cards) that were open stay open.
- (void)rebuildSyncCards {
    using adif::sync::Timing;
    NSMutableSet<NSString *> *open = [NSMutableSet set];
    for (NSString *k in _syncCardsByKey)
        if (_syncCardsByKey[k].expanded) [open addObject:k];
    for (NSView *v in [_syncCards.arrangedSubviews copy]) [v removeFromSuperview];
    [_syncCardsByKey removeAllObjects];
    std::vector<adif::sync::Pipeline> list = syncengine::pipelines();
    if (list.empty()) {
        NSTextField *none = wrapping(@"No pipelines yet: Add… makes one that takes your applications' QSOs into a log.", theme::small(),
                                     theme::faint());
        none.identifier = @"settings.sync.none";
        [_syncCards addArrangedSubview:none];
        [none.widthAnchor constraintEqualToAnchor:_syncCards.widthAnchor].active = YES;
        return;
    }
    std::vector<std::string> accounts = syncengine::accountsSupported();
    for (const adif::sync::Pipeline &p : list) {
        NSString *pid = ADIFString(p.id), *key = [@"sync." stringByAppendingString:pid], *prefix = [@"settings.sync." stringByAppendingString:pid];
        auto ident = ^(NSString *rest) { return [NSString stringWithFormat:@"%@.%@", prefix, rest]; };
        const adif::sync::Destination *log = nullptr, *book = nullptr;
        for (const adif::sync::Destination &d : p.destinations) {
            if (d.kind == "log" && !log) log = &d;
            if (d.kind == "logbook" && !book) book = &d;
        }
        NSMutableArray<NSView *> *body = [NSMutableArray array];
        NSMutableArray<ADIFSourceCard *> *subs = [NSMutableArray array];
        auto add = ^(NSView *v) {
            [body addObject:v];
            if ([v isKindOfClass:ADIFSourceCard.class]) [subs addObject:(ADIFSourceCard *)v];
        };

        NSTextField *name = [NSTextField textFieldWithString:ADIFString(p.name)];
        name.placeholderString = T(@"Logs");
        name.identifier = ident(@"name");
        name.target = self, name.action = @selector(syncRenamed:);
        ((NSTextFieldCell *)name.cell).sendsActionOnEndEditing = YES;
        add(settingRow(T(@"Name"), nil, nil, @[ steady(name) ]));  // Settings' rows here: each field or popup at 260 points

        // From: the applications and the log files its QSOs come from.
        add(ui::syncHeading(@"From"));
        NSMutableArray<NSView *> *fromBody = [NSMutableArray array];
        NSMutableArray<NSString *> *fromNames = [NSMutableArray array];
        std::map<std::string, int> seen;
        for (const adif::apps::Instance &i : applications::instances()) {
            const adif::apps::App *a = adif::apps::find(i.app);
            if (!a || !(a->gives & adif::apps::kQsos)) continue;
            int nth = ++seen[i.app];
            NSString *title = a->protocol == adif::apps::Protocol::FileWatch && !i.path.empty() ? ADIFString(i.path).lastPathComponent
                              : nth > 1 ? [NSString stringWithFormat:@"%s (%d)", a->name, nth] : @(a->name);
            NSButton *box = [NSButton checkboxWithTitle:title target:self action:@selector(syncSourceToggled:)];
            box.identifier = ident([@"from." stringByAppendingString:ADIFString(i.id)]);
            bool on = std::find(p.sources.begin(), p.sources.end(), i.id) != p.sources.end();
            box.state = on ? NSControlStateValueOn : NSControlStateValueOff;
            if (on) [fromNames addObject:title];
            [fromBody addObject:box];
        }
        if (!fromBody.count)
            [fromBody addObject:wrapping(@"No application that logs QSOs yet: add one under Applications.", theme::small(), theme::faint())];
        size_t fileIndex = 0;
        for (const std::string &src : p.sources) {
            if (!adif::sync::isFileSource(src)) continue;
            NSString *path = ADIFString(adif::sync::fileOf(src));
            NSTextField *where = wrapping(path.stringByAbbreviatingWithTildeInPath, theme::small(), NSColor.labelColor);
            NSButton *remove = [NSButton buttonWithTitle:T(@"Remove") target:self action:@selector(syncRemoveFile:)];
            remove.identifier = ident([NSString stringWithFormat:@"file.%zu.remove", fileIndex++]);
            NSStackView *row = [NSStackView stackViewWithViews:@[
                [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:@"doc.text" accessibilityDescription:nil]], where, remove
            ]];
            row.spacing = 8;
            [fromBody addObject:row];
            [fromNames addObject:path.lastPathComponent];
        }
        NSButton *addFile = [NSButton buttonWithTitle:T(@"Add Log File…") target:self action:@selector(syncAddFile:)];
        addFile.identifier = ident(@"files.add");
        addFile.toolTip = T(@"A log on this Mac: each QSO added to it from now on (by New QSO, or typed) goes through this pipeline. Those in it "
                            @"already are left as they are.");
        [fromBody addObject:addFile];
        add([self syncSubCard:[key stringByAppendingString:@".from"] title:T(@"Sources")
                     subtitle:fromNames.count ? [fromNames componentsJoinedByString:@", "] : T(@"None yet")
                       symbol:@"tray.and.arrow.down" toggle:nil
                        about:T(@"The applications whose QSOs it takes as they log them, and local log files whose new QSOs it takes.")
                         body:fromBody]);

        // Then: each step, in order.
        add(ui::syncHeading(@"Then"));
        for (size_t i = 0; i < p.steps.size(); ++i) {
            adif::sync::Step st = adif::sync::parseStep(p.steps[i]);
            NSString *stepPrefix = [NSString stringWithFormat:@"step.%zu", i];
            NSMutableArray<NSView *> *stepBody = [NSMutableArray array];
            if (st.kind == "add" || st.kind == "remove") {
                NSTextField *fieldName = [NSTextField textFieldWithString:ADIFString(st.field)];
                fieldName.placeholderString = T(@"e.g. MY_RIG");
                fieldName.identifier = ident([stepPrefix stringByAppendingString:@".name"]);
                fieldName.target = self, fieldName.action = @selector(syncStepEdited:);
                ((NSTextFieldCell *)fieldName.cell).sendsActionOnEndEditing = YES;
                [stepBody addObject:settingRow(T(@"Field"), nil, nil, @[ steady(fieldName) ])];
                if (st.kind == "add") {
                    NSTextField *value = [NSTextField textFieldWithString:ADIFString(st.value)];
                    value.identifier = ident([stepPrefix stringByAppendingString:@".value"]);
                    value.target = self, value.action = @selector(syncStepEdited:);
                    ((NSTextFieldCell *)value.cell).sendsActionOnEndEditing = YES;
                    [stepBody addObject:settingRow(T(@"Value"), nil, nil, @[ steady(value) ])];
                    NSButton *replace = [NSButton checkboxWithTitle:T(@"Replace a value the QSO has") target:self action:@selector(syncStepEdited:)];
                    replace.identifier = ident([stepPrefix stringByAppendingString:@".replace"]);
                    replace.state = st.replace ? NSControlStateValueOn : NSControlStateValueOff;
                    [stepBody addObject:replace];
                }
            }
            NSButton *up = [NSButton buttonWithTitle:T(@"Move Up") target:self action:@selector(syncMoveStep:)];
            up.identifier = ident([stepPrefix stringByAppendingString:@".up"]);
            up.enabled = i > 0;
            NSButton *down = [NSButton buttonWithTitle:T(@"Move Down") target:self action:@selector(syncMoveStep:)];
            down.identifier = ident([stepPrefix stringByAppendingString:@".down"]);
            down.enabled = i + 1 < p.steps.size();
            NSButton *remove = [NSButton buttonWithTitle:T(@"Remove Step") target:self action:@selector(syncRemoveStep:)];
            remove.identifier = ident([stepPrefix stringByAppendingString:@".remove"]);
            [stepBody addObject:trailingButtons(@[ up, down, remove ])];
            add([self syncSubCard:[NSString stringWithFormat:@"%@.step.%zu", key, i]
                            title:[NSString stringWithFormat:@"%zu. %@", i + 1, stepTitle(st)]
                         subtitle:st.kind == "add" && !st.value.empty() ? [@"= " stringByAppendingString:ADIFString(st.value)] : nil
                           symbol:stepSymbol(st.kind) toggle:nil about:stepAbout(st) body:stepBody]);
        }
        if (p.steps.empty())
            add(wrapping(@"No steps: the QSOs go in as they came (one the log has already is still skipped).", theme::small(), theme::faint()));
        NSPopUpButton *addStep = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES];
        addStep.identifier = ident(@"steps.add");
        [addStep addItemWithTitle:T(@"Add Step")];
        for (const char *kind : kStepKinds) {
            [addStep addItemWithTitle:stepKindTitle(kind)];
            addStep.lastItem.representedObject = @(kind);
        }
        addStep.target = self, addStep.action = @selector(syncAddStep:);
        addStep.toolTip =
            T(@"Steps run in order on each QSO before it goes into the log. A kind may come more than once (several fields added, say).");
        add(trailingButtons(@[ addStep ]));  // a menu of the steps to add: an action, at the trailing edge

        // To: the log, a local logbook, the online logbooks.
        add(ui::syncHeading(@"To"));
        NSString *logPath = log ? ADIFString(log->target) : @"";
        NSTextField *pathLabel = wrapping(logPath.length ? logPath.stringByAbbreviatingWithTildeInPath : T(@"No log chosen yet"), theme::small(),
                                          NSColor.labelColor);
        pathLabel.identifier = ident(@"log.path");
        NSButton *choose = [NSButton buttonWithTitle:T(@"Choose…") target:self action:@selector(syncChooseLog:)];
        choose.identifier = ident(@"log.choose");
        NSButton *useOpen = [NSButton buttonWithTitle:T(@"Use the Open Log") target:self action:@selector(syncUseOpenLog:)];
        useOpen.identifier = ident(@"log.useopen");
        ADIFWrapRow *logButtons = trailingButtons(@[ choose, useOpen ]);
        add([self syncSubCard:[key stringByAppendingString:@".to.log"] title:T(@"Log")
                     subtitle:logPath.length ? logPath.lastPathComponent : T(@"No log chosen yet")
                       symbol:@"doc.text" toggle:nil
                        about:T(
                            @"The log its QSOs go into, always: it keeps the record of what was sent. A local log file it takes QSOs from can be its "
                            @"log too; they are in it already.")
                         body:@[ pathLabel, logButtons ]]);
        NSPopUpButton *books = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
        books.identifier = ident(@"logbook");
        [books addItemWithTitle:T(@"None")];
        books.lastItem.tag = 0;
        NSString *bookName = T(@"None");
        localdb::with([&](adif::db::Database &d) {
            for (const adif::db::Logbook &l : d.logbooks()) {
                [books addItemWithTitle:ADIFString(l.name)];
                books.lastItem.tag = (NSInteger)l.id;
            }
        });
        [books selectItemWithTag:book ? (NSInteger)std::atoll(book->target.c_str()) : 0];
        if (book) bookName = books.titleOfSelectedItem ?: bookName;
        books.target = self, books.action = @selector(syncLogbookChosen:);
        add([self syncSubCard:[key stringByAppendingString:@".to.logbook"] title:T(@"Local logbook") subtitle:bookName
                       symbol:@"books.vertical" toggle:nil
                        about:T(@"A logbook in ADIF Lint's own database (Settings, Database) that gets each QSO too.")
                         body:@[ settingRow(T(@"Logbook"), nil, nil, @[ steady(books) ]) ]]);
        for (const std::string &acct : accounts) {
            const adif::sync::Destination *dest = nullptr;
            for (const adif::sync::Destination &d : p.destinations)
                if (d.kind == "account" && d.target == acct) dest = &d;
            const integrations::Integration *in = integrations::find(acct);
            NSString *a = ADIFString(acct);
            NSSwitch *toggle = [self toggleWithAction:@selector(syncAccountToggled:)];
            toggle.identifier = ident([@"to." stringByAppendingString:a]);
            toggle.state = dest && dest->on ? NSControlStateValueOn : NSControlStateValueOff;
            NSPopUpButton *timing = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
            timing.identifier = ident([@"timing." stringByAppendingString:a]);
            for (Timing t : {Timing::AsLogged, Timing::EndOfSession, Timing::EveryMinutes, Timing::Daily, Timing::OnRequest}) {
                [timing addItemWithTitle:syncTimingTitle(t)];
                timing.lastItem.tag = (NSInteger)t;
            }
            Timing chosen = dest ? dest->schedule.timing : adif::sync::limitsFor(acct).defaultTiming;
            [timing selectItemWithTag:(NSInteger)chosen];
            timing.target = self, timing.action = @selector(syncTimingChosen:);
            timing.toolTip = T(@"When it is sent the QSOs waiting: as each is logged, when Sync stops or after a quiet spell, every 30 minutes, "
                               @"once a day, or only when you press Send Now (or upload in Uploads & Confirmations)");
            NSTextField *hold = [NSTextField textFieldWithString:[NSString stringWithFormat:@"%d", dest ? dest->schedule.holdMinutes : 0]];
            hold.identifier = ident([@"hold." stringByAppendingString:a]);
            hold.target = self, hold.action = @selector(syncHoldChanged:);
            ((NSTextFieldCell *)hold.cell).sendsActionOnEndEditing = YES;
            hold.toolTip = T(@"Minutes to wait after a QSO before sending it, so that a correction made in the program reaches the log first");
            [hold.widthAnchor constraintEqualToConstant:48].active = YES;
            // "Wait [n] minutes after a QSO before sending it": a row named Wait, the field and its sentence together as its control.
            NSStackView *holdRow = [NSStackView stackViewWithViews:@[ hold, ADIFLabel(@"minutes after a QSO before sending it") ]];
            holdRow.spacing = 6;
            NSTextField *line = wrapping(@"", theme::small(), theme::faint());
            line.identifier = ident([@"status." stringByAppendingString:a]);
            add([self syncSubCard:[NSString stringWithFormat:@"%@.to.%@", key, a] title:ADIFString(in ? in->name : acct)
                         subtitle:dest && dest->on ? syncTimingTitle(chosen) : T(@"Off") symbol:@"icloud.and.arrow.up" toggle:toggle
                            about:ADIFString(adif::sync::limitsFor(acct).source)
                             body:@[ settingRow(T(@"When"), nil, nil, @[ steady(timing) ]), settingRow(T(@"Wait"), nil, nil, @[ holdRow ]), line ]]);
        }

        NSButton *now = [NSButton buttonWithTitle:T(@"Send Now") target:self action:@selector(syncSendNow:)];
        now.identifier = ident(@"sendnow");
        now.toolTip = T(@"Send every online logbook its waiting QSOs now, whatever their timing, within each service's limits");
        NSButton *remove = [NSButton buttonWithTitle:T(@"Remove Pipeline") target:self action:@selector(syncRemove:)];
        remove.identifier = ident(@"remove");
        add(trailingButtons(@[ now, remove ]));

        NSSwitch *toggle = [self toggleWithAction:@selector(syncToggled:)];
        toggle.identifier = ident(@"switch");
        toggle.state = p.on ? NSControlStateValueOn : NSControlStateValueOff;
        NSMutableArray<ADIFCapabilityPill *> *pills = [NSMutableArray array];
        for (const adif::sync::Destination &d : p.destinations) {
            if (d.kind != "account" || !d.on) continue;
            const integrations::Integration *in = integrations::find(d.target);
            [pills addObject:sourcePill(ADIFString(in ? in->name : d.target), @"icloud.and.arrow.up",
                                        ident([@"pill." stringByAppendingString:ADIFString(d.target)]))];
        }
        ADIFSourceCard *card = [[ADIFSourceCard alloc] initWithKey:key title:ADIFString(syncengine::pipelineName(p))
                                                          subtitle:logPath.length ? logPath.lastPathComponent : T(@"No log chosen yet")
                                                            symbol:@"arrow.triangle.2.circlepath" toggle:toggle pills:pills
                                                             about:ADIFString(syncengine::summary(p)) details:nil body:body];
        _syncCardsByKey[key] = card;
        [_syncCards addArrangedSubview:card];
        [card.widthAnchor constraintEqualToAnchor:_syncCards.widthAnchor].active = YES;
        for (ADIFSourceCard *sub in subs)
            if ([open containsObject:sub.key]) [sub setExpanded:YES];
        if ([open containsObject:key]) [card setExpanded:YES];
    }
}

#pragma mark - The state of the cards

// Settings opened again after Sync or the applications changed while it was closed.
- (void)fillIfStale {
    if (!self.stale) return;
    self.stale = NO;
    [self fillSyncStatus];
}

// Start/Stop, each card's state, and each online logbook's sub-card and line.
- (void)fillSyncStatus {
    SIGNPOST_INTERVAL(signposts::settings(), "fillSyncStatus");  // the harness counts it while Settings is closed
    if (!_syncView) return;
    bool running = capture::running();
    _syncStart.title = running ? T(kStopSync) : label(@"settings.sync", @"settings.sync.startstop");
    _syncAuto.state = settings::monitorAutoStart.get() ? NSControlStateValueOn : NSControlStateValueOff;
    _syncState.stringValue =
        running ? T(@"Running: listening to your applications. Stop ends the session: what waits for \"At the end of a session\" is sent.")
                : T(@"Stopped: not listening. QSOs already taken in are still sent as their timing says.");
    std::vector<syncengine::Status> status = syncengine::status();
    for (const adif::sync::Pipeline &p : syncengine::pipelines()) {
        NSString *key = [@"sync." stringByAppendingString:ADIFString(p.id)];
        ADIFSourceCard *card = _syncCardsByKey[key];
        if (!card) continue;
        bool hasLog = std::any_of(p.destinations.begin(), p.destinations.end(),
                                  [](const adif::sync::Destination &d) { return d.kind == "log" && !d.target.empty(); });
        long long waiting = 0;
        bool stopped = false;
        std::string firstStop;
        NSString *prefix = [@"settings.sync." stringByAppendingString:ADIFString(p.id)];
        for (const syncengine::Status &st : status) {
            if (st.pipeline != p.id) continue;
            waiting += st.state == syncengine::State::Off ? 0 : st.waiting;
            if (st.state == syncengine::State::Stopped && !stopped) stopped = true, firstStop = st.line;
            if (NSTextField *line = (NSTextField *)viewWithIdentifier(card, [prefix stringByAppendingFormat:@".status.%s", st.account.c_str()])) {
                line.stringValue = ADIFString(st.line);
                line.textColor = st.state == syncengine::State::Stopped ? theme::warning() : theme::faint();
            }
            if (ADIFCapabilityPill *pill =
                    (ADIFCapabilityPill *)viewWithIdentifier(card, [prefix stringByAppendingFormat:@".pill.%s", st.account.c_str()])) {
                pill.state = st.state == syncengine::State::Off ? ADIFCapabilityOff : st.state == syncengine::State::Stopped ? ADIFCapabilityNeeds
                             : st.sent > 0 ? ADIFCapabilityActive : ADIFCapabilityReady;
                pill.toolTip = ADIFString(st.line);
            }
            if (ADIFSourceCard *sub = _syncCardsByKey[[key stringByAppendingFormat:@".to.%s", st.account.c_str()]]) {
                sub.statePill.hidden = NO;
                sub.statePill.stringValue = syncengine::stateWord(st);  // as Sync Activity's line says it
                sub.statePill.positive = st.state != syncengine::State::Off && st.state != syncengine::State::Stopped && st.sent > 0;
                sub.statePill.failed = st.state == syncengine::State::Stopped;
                sub.statePill.toolTip = ADIFString(st.line);
            }
        }
        NSString *pill = !p.on ? T(@"Off") : !hasLog ? T(@"No log") : stopped ? T(@"Needs attention") : !running ? T(@"Ready")
                         : waiting ? TP(@"{n} waiting", @"{n} waiting", waiting) : T(@"Running");
        card.statePill.stringValue = pill;
        card.statePill.positive = p.on && hasLog && !stopped && running;
        card.statePill.failed = p.on && (!hasLog || stopped);
        card.statePill.toolTip = !hasLog ? T(@"Choose the log its QSOs go into: it keeps the record of what was sent.")
                                 : stopped ? ADIFString(firstStop) : !running ? T(@"Sync is stopped: Start Sync to take QSOs.") : nil;
        if (ADIFSourceCard *logCard = _syncCardsByKey[[key stringByAppendingString:@".to.log"]]) {
            logCard.statePill.hidden = NO;
            logCard.statePill.stringValue = hasLog ? T(@"Always") : T(@"Choose");
            logCard.statePill.failed = !hasLog;
            logCard.statePill.positive = NO;
        }
    }
    [self summarize];
}

#pragma mark - Changes, kept at once

- (void)syncStartStop:(id)sender {
    if (capture::running()) capture::stop();
    else capture::start();
    [self fillSyncStatus];
}

- (void)syncAutoChanged:(NSSwitch *)sender {
    settings::monitorAutoStart.set(sender.state == NSControlStateValueOn);
}

- (void)syncShowActivity:(id)sender {
    if (const panels::Spec *activity = panels::find(adif::layout::kActivity)) activity->open();  // Sync Activity, by the panel table
}

// Add: a Logs pipeline from every application that logs QSOs, with station fields and country data, into Sync Activity's
// log when it has one. No online logbook is on: nothing is sent until you choose one.
- (void)syncAdd:(id)sender {
    std::vector<adif::sync::Pipeline> list = syncengine::pipelines();
    adif::sync::Pipeline p;
    p.id = adif::sync::newId(list);
    p.name = list.empty() ? tr("Logs") : trf("Logs {n}", {{"n", std::to_string(list.size() + 1)}});
    for (const adif::apps::Instance &i : applications::instances())
        if (const adif::apps::App *a = adif::apps::find(i.app); a && (a->gives & adif::apps::kQsos)) p.sources.push_back(i.id);
    p.steps = {"station", "country"};
    std::string log = settings::monitorTarget.get();
    if (!log.empty()) {
        adif::sync::Destination d;
        d.kind = "log", d.target = log;
        p.destinations.push_back(d);
    }
    list.push_back(p);
    syncengine::setPipelines(list);
    [self rebuildSyncCards];
    [_syncCardsByKey[[@"sync." stringByAppendingString:ADIFString(p.id)]] setExpanded:YES];
    [self fillSyncStatus];
}

- (void)syncToggled:(NSSwitch *)sender {
    BOOL on = sender.state == NSControlStateValueOn;
    [self syncChange:syncIdOf(sender) with:^(adif::sync::Pipeline &p) { p.on = on; }];
}

- (void)syncRenamed:(NSTextField *)sender {
    std::string name = ADIFStd([sender.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]);
    std::string pid = syncIdOf(sender);
    for (const adif::sync::Pipeline &p : syncengine::pipelines())
        if (p.id == pid && p.name == name) return;
    [self syncChange:pid with:^(adif::sync::Pipeline &p) { p.name = name; }];
}

- (void)syncSourceToggled:(NSButton *)sender {
    std::string instance = idPart(sender, 4);
    BOOL on = sender.state == NSControlStateValueOn;
    [self syncChange:syncIdOf(sender) with:^(adif::sync::Pipeline &p) {
        auto it = std::find(p.sources.begin(), p.sources.end(), instance);
        if (on && it == p.sources.end()) p.sources.push_back(instance);
        if (!on && it != p.sources.end()) p.sources.erase(it);
    }];
}

// A local log file it takes QSOs from: not one an application writes (its QSOs come through the application already).
// The log chosen in an open panel, a sheet on the window the button is in; the tests' ADIFLINT_TEST_SYNC_SOURCE answers.
- (void)syncAddFile:(NSButton *)sender {
    if (const char *test = getenv("ADIFLINT_TEST_SYNC_SOURCE")) return [self syncAddFile:sender chosen:@(test)];
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.message = T(@"Choose a log: each QSO added to it from now on goes through this pipeline");
    panel.canChooseFiles = YES;
    panel.canChooseDirectories = NO;
    ui::runPanel(panel, sender.window, ^(NSURL *url) {
        if (url) [self syncAddFile:sender chosen:url.path];
    });
}

- (void)syncAddFile:(NSButton *)sender chosen:(NSString *)chosen {
    std::string file = ADIFStd(chosen), src = "file:" + file;
    for (const adif::apps::Instance &i : applications::instances())
        if (i.path == file) {
            _syncState.stringValue = TF(@"{file} is a file Sync Activity watches already (Applications): its QSOs come through that application.",
                                        @{@"file" : chosen.lastPathComponent});
            return;
        }
    [self syncChange:syncIdOf(sender) with:^(adif::sync::Pipeline &p) {
        if (std::find(p.sources.begin(), p.sources.end(), src) == p.sources.end()) p.sources.push_back(src);
    }];
}

// A local log file's Remove asks first (the base page's ask:): the pipeline stops taking what is added to the file; the file and what it
// took stay. The source is found again by its file when the answer comes (a button names it by its place among the files, which a
// change meanwhile may shift).
- (void)syncRemoveFile:(NSButton *)sender {
    size_t n = (size_t)std::atoll(idPart(sender, 4).c_str());
    std::string pid = syncIdOf(sender), source;
    for (const adif::sync::Pipeline &p : syncengine::pipelines()) {
        if (p.id != pid) continue;
        size_t k = 0;
        for (const std::string &src : p.sources)
            if (adif::sync::isFileSource(src) && k++ == n) source = src;
    }
    if (source.empty()) return;
    __weak ADIFSyncPage *weakSelf = self;
    [self ask:TF(@"Remove the source {name}?", @{@"name" : ADIFString(adif::sync::fileOf(source)).lastPathComponent})
        details:T(@"The pipeline no longer takes the QSOs added to it. The file stays as it is, and the QSOs already taken stay in the log.")
         action:T(@"Remove")
           from:sender
           then:^{
               [weakSelf syncChange:pid with:^(adif::sync::Pipeline &p) {
                   auto it = std::find(p.sources.begin(), p.sources.end(), source);
                   if (it != p.sources.end()) p.sources.erase(it);
               }];
           }];
}

- (void)syncAddStep:(NSPopUpButton *)sender {
    NSString *kind = sender.selectedItem.representedObject;
    if (!kind) return;
    std::string k = ADIFStd(kind);
    std::string pid = syncIdOf(sender);
    size_t index = 0;
    [self syncChange:pid with:^(adif::sync::Pipeline &p) {
        p.steps.push_back(k == "add" ? "add:=" : k == "remove" ? "remove:" : k);
    }];
    for (const adif::sync::Pipeline &p : syncengine::pipelines())
        if (p.id == pid) index = p.steps.empty() ? 0 : p.steps.size() - 1;
    [_syncCardsByKey[[NSString stringWithFormat:@"sync.%s.step.%zu", pid.c_str(), index]] setExpanded:YES];
}

- (void)syncMoveStep:(NSButton *)sender {
    size_t i = (size_t)std::atoll(idPart(sender, 4).c_str());
    bool up = [sender.identifier hasSuffix:@".up"];
    [self syncChange:syncIdOf(sender) with:^(adif::sync::Pipeline &p) {
        if (up && i > 0 && i < p.steps.size()) std::swap(p.steps[i], p.steps[i - 1]);
        if (!up && i + 1 < p.steps.size()) std::swap(p.steps[i], p.steps[i + 1]);
    }];
}

// Remove Step asks first (the base page's ask:): the pipeline's QSOs go on without it. A step has no identity but its text and place:
// when the answer comes, the step there if it is still the same, else the same step nearest that place (a move meanwhile), else none.
- (void)syncRemoveStep:(NSButton *)sender {
    size_t i = (size_t)std::atoll(idPart(sender, 4).c_str());
    std::string pid = syncIdOf(sender), step;
    for (const adif::sync::Pipeline &p : syncengine::pipelines())
        if (p.id == pid && i < p.steps.size()) step = p.steps[i];
    if (step.empty()) return;
    __weak ADIFSyncPage *weakSelf = self;
    [self ask:TF(@"Remove step {n}, {name}?", @{@"n" : @(i + 1), @"name" : stepTitle(adif::sync::parseStep(step))})
        details:T(@"The pipeline's QSOs then go into the log without it; those it has changed already stay as they are.")
         action:T(@"Remove")
           from:sender
           then:^{
               [weakSelf syncChange:pid with:^(adif::sync::Pipeline &p) {
                   size_t at = p.steps.size();
                   for (size_t k = 0; k < p.steps.size(); ++k)
                       if (p.steps[k] == step && (at == p.steps.size() || (k > i ? k - i : i - k) < (at > i ? at - i : i - at))) at = k;
                   if (at < p.steps.size()) p.steps.erase(p.steps.begin() + (long)at);
               }];
           }];
}

// An Add or Remove step's field, value or Replace: kept once it reads as a field name ("" until then: still to type).
- (void)syncStepEdited:(NSControl *)sender {
    std::string pid = syncIdOf(sender);
    size_t i = (size_t)std::atoll(idPart(sender, 4).c_str());
    ADIFSourceCard *card = _syncCardsByKey[[NSString stringWithFormat:@"sync.%s.step.%zu", pid.c_str(), i]];
    NSString *prefix = [NSString stringWithFormat:@"settings.sync.%s.step.%zu", pid.c_str(), i];
    NSString *name = ((NSTextField *)viewWithIdentifier(card, [prefix stringByAppendingString:@".name"])).stringValue ?: @"";
    NSString *value = ((NSTextField *)viewWithIdentifier(card, [prefix stringByAppendingString:@".value"])).stringValue ?: @"";
    NSButton *replace = (NSButton *)viewWithIdentifier(card, [prefix stringByAppendingString:@".replace"]);
    std::string field = ADIFStd([name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet].uppercaseString), v = ADIFStd(value);
    bool set = replace.state == NSControlStateValueOn;
    std::string current;
    for (const adif::sync::Pipeline &p : syncengine::pipelines())
        if (p.id == pid && i < p.steps.size()) current = p.steps[i];
    adif::sync::Step st = adif::sync::parseStep(current);
    std::string text = st.kind == "remove" || current.rfind("remove:", 0) == 0 ? "remove:" + field : (set ? "set:" : "add:") + field + "=" + v;
    if (text == current) return;
    if (!field.empty() && adif::sync::parseStep(text).kind.empty()) {
        card.statusLine.stringValue = T(@"A field's name is letters, digits and underscores (MY_RIG, APP_N1MM_ID).");
        return;
    }
    [self syncChange:pid with:^(adif::sync::Pipeline &p) {
        if (i < p.steps.size()) p.steps[i] = text;
    }];
}

- (void)syncSetLog:(NSString *)path for:(NSView *)sender {
    std::string pid = syncIdOf(sender), file = ADIFStd(path);
    // A file an application writes to can't also be where its QSOs go: they would come straight back.
    for (const adif::apps::Instance &i : applications::instances())
        if (i.path == file) {
            _syncState.stringValue = TF(@"{file} is a file Sync Activity watches: QSOs added to it would come straight back. Choose another log.",
                                        @{@"file" : path.lastPathComponent});
            return;
        }
    [self syncChange:pid with:^(adif::sync::Pipeline &p) {
        auto log = std::find_if(p.destinations.begin(), p.destinations.end(), [](const adif::sync::Destination &d) { return d.kind == "log"; });
        if (log != p.destinations.end()) log->target = file;
        else {
            adif::sync::Destination d;
            d.kind = "log", d.target = file;
            p.destinations.insert(p.destinations.begin(), d);
        }
    }];
}

// The log chosen in an open panel, a sheet on the window the button is in; the tests' ADIFLINT_TEST_SYNC_LOG answers.
- (void)syncChooseLog:(NSButton *)sender {
    if (const char *test = getenv("ADIFLINT_TEST_SYNC_LOG")) return [self syncSetLog:@(test) for:sender];
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.message = T(@"Choose the log this pipeline's QSOs go into");
    panel.canChooseFiles = YES;
    panel.canChooseDirectories = NO;
    ui::runPanel(panel, sender.window, ^(NSURL *url) {
        if (url) [self syncSetLog:url.path for:sender];
    });
}

- (void)syncUseOpenLog:(NSButton *)sender {
    std::string open = adifhost::path();
    if (open.empty()) {
        _syncState.stringValue = T(@"Save this document as an .adi file first.");
        return;
    }
    [self syncSetLog:ADIFString(open) for:sender];
}

- (void)syncLogbookChosen:(NSPopUpButton *)sender {
    NSInteger book = sender.selectedTag;
    [self syncChange:syncIdOf(sender) with:^(adif::sync::Pipeline &p) {
        p.destinations.erase(std::remove_if(p.destinations.begin(), p.destinations.end(),
                                            [](const adif::sync::Destination &d) { return d.kind == "logbook"; }),
                             p.destinations.end());
        if (book > 0) {
            adif::sync::Destination d;
            d.kind = "logbook", d.target = std::to_string((long long)book);
            p.destinations.push_back(d);
        }
    }];
}

// An online logbook's destination, made when first needed (off, at its service's own timing), then changed.
- (void)syncAccount:(NSControl *)sender change:(void (^)(adif::sync::Destination &d))change {
    std::string acct = idPart(sender, 4);
    [self syncChange:syncIdOf(sender) with:^(adif::sync::Pipeline &p) {
        auto it = std::find_if(p.destinations.begin(), p.destinations.end(),
                               [&](const adif::sync::Destination &d) { return d.kind == "account" && d.target == acct; });
        if (it == p.destinations.end()) {
            adif::sync::Destination d;
            d.kind = "account", d.target = acct, d.on = false;
            d.schedule.timing = adif::sync::limitsFor(acct).defaultTiming;
            p.destinations.push_back(d);
            it = p.destinations.end() - 1;
        }
        change(*it);
    }];
}

- (void)syncAccountToggled:(NSSwitch *)sender {
    BOOL on = sender.state == NSControlStateValueOn;
    [self syncAccount:sender change:^(adif::sync::Destination &d) { d.on = on; }];
}

- (void)syncTimingChosen:(NSPopUpButton *)sender {
    adif::sync::Timing t = (adif::sync::Timing)sender.selectedTag;
    [self syncAccount:sender change:^(adif::sync::Destination &d) { d.schedule.timing = t; }];
}

- (void)syncHoldChanged:(NSTextField *)sender {
    int minutes = std::max(0, sender.intValue);
    [self syncAccount:sender change:^(adif::sync::Destination &d) { d.schedule.holdMinutes = minutes; }];
}

- (void)syncSendNow:(NSButton *)sender {
    std::string pid = syncIdOf(sender);
    for (const syncengine::Status &st : syncengine::status())
        if (st.pipeline == pid && st.state == syncengine::State::Stopped) syncengine::retry(pid, st.account);
    syncengine::sendNow(pid, "");
    [self fillSyncStatus];
}

// Remove Pipeline asks first, as Database's Delete does: a sheet on the Settings window, Remove marked destructive, Cancel not the default
// (the base page's ask:). Removed by its id when the answer comes, from the pipelines as they are then.
- (void)syncRemove:(NSButton *)sender {
    std::string pid = syncIdOf(sender);
    std::vector<adif::sync::Pipeline> list = syncengine::pipelines();
    auto it = std::find_if(list.begin(), list.end(), [&](const adif::sync::Pipeline &p) { return p.id == pid; });
    if (it == list.end()) return;
    long long waiting = 0;
    for (const syncengine::Status &st : syncengine::status())
        if (st.pipeline == pid) waiting += st.waiting;
    __weak ADIFSyncPage *weakSelf = self;
    [self ask:TF(@"Remove the pipeline {name}?", @{@"name" : ADIFString(syncengine::pipelineName(*it))})
        details:waiting ? TP(@"{n} QSO waits to be sent: it won't be. The QSOs stay in the log.",
                             @"{n} QSOs wait to be sent: they won't be. The QSOs stay in the log.", waiting)
                        : T(@"The QSOs it took in stay in the log.")
         action:T(@"Remove")
           from:sender
           then:^{
               std::vector<adif::sync::Pipeline> now = syncengine::pipelines();
               now.erase(std::remove_if(now.begin(), now.end(), [&](const adif::sync::Pipeline &p) { return p.id == pid; }), now.end());
               syncengine::setPipelines(now);
               [weakSelf rebuildSyncCards];
               [weakSelf fillSyncStatus];
           }];
}

#pragma mark - The heading and search

// What its group's heading says (Settings' summarize).
- (void)summarizeGroups {
    auto say = ^(NSString *ident, NSString *text) { [self say:text ofGroup:ident]; };
    std::vector<adif::sync::Pipeline> pipes = syncengine::pipelines();
    size_t pipesOn = (size_t)std::count_if(pipes.begin(), pipes.end(), [](const adif::sync::Pipeline &p) { return p.on; });
    say(@"settings.sync", pipes.empty() ? T(@"none yet") : TP(@"{n} pipeline", @"{n} pipelines", (long long)pipes.size()));
    [self markGroup:@"settings.sync" positive:pipesOn > 0 && capture::running()];
}

+ (settingssearch::Entries)searchEntries {
    // The table, then each pipeline's card by its name, in their order.
    settingssearch::Entries out = entries();
    for (const adif::sync::Pipeline &p : syncengine::pipelines())
        out.push_back({@"settings.sync", [NSString stringWithFormat:@"settings.sync.%@.switch", ADIFString(p.id)],
                       ADIFString(syncengine::pipelineName(p)), nil, nullptr, false});
    return out;
}

@end
