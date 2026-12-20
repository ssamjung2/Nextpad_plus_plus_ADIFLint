// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' Applications page: see ApplicationsPage.h. Its parts: the page's table for search, the Applications group (its two
// settings and a card for each application: its pills, fields and buttons), each card's state as Sync Activity and the radio say
// it, a card's actions, Add Application, and search's entries.
#import "Settings/Pages/ApplicationsPage.h"
#import "Settings/SettingsInternal.h"
#import "Settings/SettingsWindowInternal.h"

#import "UI/Theme.h"
#import "UI/Cards.h"
#import "UI/Controls.h"
#import "UI/Presenting.h"
#import "Foundation/Observe.h"
#import "Foundation/L10n.h"
#import "Foundation/Timers.h"

#import "Services/Applications.h"
#import "Services/Capture.h"
#import "Services/Radio.h"

#include "Foundation/PluginHost.h"

#include <algorithm>
#include <map>
#import "Foundation/Strings.h"

using namespace settingsinternal;

namespace {

// What the page shows, in its order: each group's heading, then what is in it (Search.h, searchEntries); the page labels its rows
// from it, so each label is written once.
const settingssearch::Entries &entries() {
    static const settingssearch::Entries table = {
        {@"settings.applications", nil, N(@"Configured Applications")},
        {@"settings.applications", @"settings.applications.add", N(@"Add…")},
        {@"settings.applications", @"settings.applications.remote", N(@"Accept from other computers"), nil, &settings::monitorRemote.spec},
        {@"settings.applications", @"settings.applications.follow", N(@"New QSO follows the radio"), nil, &settings::radioFollow.spec},
    };
    return table;
}
NSString *label(NSString *group, NSString *control) { return settingssearch::label(entries(), group, control); }
NSString *groupTitle(NSString *group) { return settingssearch::title(entries(), group, nil); }  // English: sectionGroup translates

// An application's name as its card shows it: its program's, numbered from the second of the same program ("N1MM Logger+ (2)").
NSString *appTitle(const std::vector<adif::apps::Instance> &list, const std::string &id) {
    std::map<std::string, int> seen;
    for (const adif::apps::Instance &i : list) {
        const adif::apps::App *a = adif::apps::find(i.app);
        if (!a) continue;
        int nth = ++seen[i.app];
        if (i.id == id) return nth > 1 ? [NSString stringWithFormat:@"%s (%d)", a->name, nth] : @(a->name);
    }
    return @"";
}

}  // namespace

@implementation ADIFApplicationsPage {
    NSStackView *_appsView;                                                   // Applications: its group
    ADIFCardColumn *_appsCards;                                               // its cards
    NSMutableDictionary<NSString *, ADIFSourceCard *> *_appCards;              // by key, "app.<id>"
    NSMutableDictionary<NSString *, NSArray<ADIFCapabilityPill *> *> *_appPills;
    NSMutableDictionary<NSString *, NSDictionary<NSString *, NSControl *> *> *_appFields;  // each card's fields, by instance id
    NSButton *_appsAdd;
    NSSwitch *_appsRemote, *_appsFollow;
    NSWindow *_appsAddSheet;                                                  // Add Application
    id _appsObserver, _appsRadioObserver;
    NSTimer *_appsHeardTicker;  // each second while a "Last heard" line shows and Settings is open
}

- (NSArray<NSView *> *)sections {
    NSStackView *applicationsGroup = [self applicationsSection];
    [self registerGroup:applicationsGroup];
    return @[ applicationsGroup ];
}

#pragma mark - Applications

// The programs ADIF Lint hears, a card each, added from the ones it knows.

- (NSStackView *)applicationsSection {
    NSView *help = explained(
        @"Programs on this Mac that ADIF Lint listens to while Sync Activity runs: the QSOs they log go into the log it writes to, their "
        @"radio can be the one New QSO follows, and WSJT-X's decodes show on the Map. Add each program, then set it up as its card says.",
        @"Programs on the same port share it: WSJT-X and JTDX can both send to 2237, each message told apart by its sender. To let another "
        @"program (GridTracker, JTAlert) hear WSJT-X too, give WSJT-X a multicast group and the same group here. ADIF Lint listens only on "
        @"this Mac unless Accept from other computers is ticked, and it never sends anything to these programs; rigctld is only asked for "
        @"the radio's frequency, mode and PTT. A program switched off keeps its settings.");
    help.identifier = @"settings.applications.help";
    _appCards = [NSMutableDictionary dictionary];
    _appPills = [NSMutableDictionary dictionary];
    _appFields = [NSMutableDictionary dictionary];
    _appsCards = reorderableList(@"settings.applications.cards");
    __weak ADIFApplicationsPage *panel = self;
    _appsCards.onDropped = ^(ADIFCard *) { [panel appCardsReordered]; };  // the order is kept when dropped, not while dragging
    _appsAdd = [NSButton buttonWithTitle:label(@"settings.applications", @"settings.applications.add") target:self
                                  action:@selector(showAddApplication:)];
    _appsAdd.identifier = @"settings.applications.add";
    // Two settings for every application, each a row with its switch (on or off: the Settings plan's section 5), what each does under
    // its name, in its tooltip's words: the names alone don't say that another computer's program could log, or whose radio.
    _appsRemote = [self toggleWithAction:@selector(appsOptionChanged:)];
    _appsRemote.identifier = @"settings.applications.remote";
    _appsRemote.toolTip = T(@"Listen on every network address, not only this Mac's: for a program on another computer. Anyone on the network "
                            @"could then send QSOs to the log.");
    _appsFollow = [self toggleWithAction:@selector(appsOptionChanged:)];
    _appsFollow.identifier = @"settings.applications.follow";
    _appsFollow.toolTip = T(@"When the radio's frequency or mode changes, New QSO's FREQ, BAND, MODE and SUBMODE take the new ones. The radio is "
                            @"rigctld's when it is on, else N1MM Logger+'s or MacLoggerDX's with New QSO follows its radio ticked.");
    NSArray<NSView *> *options = withRules(@[
        settingRow(label(@"settings.applications", @"settings.applications.remote"), _appsRemote.toolTip, nil, @[ _appsRemote ]),
        settingRow(label(@"settings.applications", @"settings.applications.follow"), _appsFollow.toolTip, nil, @[ _appsFollow ])
    ]);
    if (!_appsObserver) {
        __weak ADIFApplicationsPage *weakSelf = self;
        _appsObserver = ui::observe(ADIFApplicationsChangedNotification, nil, self, ^(NSNotification *) { [weakSelf fillAppsStatus]; });
        _appsRadioObserver = ui::observe(ADIFRadioChangedNotification, nil, self, ^(NSNotification *) { [weakSelf fillAppsStatus]; });
    }
    _appsView = sectionGroup(groupTitle(@"settings.applications"), @"macwindow.on.rectangle",
                             [[@[ help ] arrayByAddingObjectsFromArray:options] arrayByAddingObject:_appsCards],
                             @"settings.applications", NO, _appsAdd);
    [self fillApps];
    return _appsView;
}

// The card's key for an instance ("app.<id>"; appCardsReordered reads the id back from it).
static NSString *appKey(const std::string &id) { return [@"app." stringByAppendingString:ADIFString(id)]; }

// Where an instance listens or what it reads, for its card's subtitle.
static NSString *appWhere(const adif::apps::Instance &i, const adif::apps::App &a) {
    using adif::apps::Protocol;
    if (a.protocol == Protocol::FileWatch)
        return i.path.empty() ? T(@"No file chosen") : ADIFString(i.path).lastPathComponent;
    if (a.protocol == Protocol::Rigctld)
        return TF(@"rigctld at {address}", @{@"address" : ADIFString(i.address.empty() ? "127.0.0.1:4532" : i.address)});
    int port = adif::apps::portOf(i, applications::testBase());
    NSString *where = i.multicast.empty() ? [NSString stringWithFormat:@"%d", port] : [NSString stringWithFormat:@"%s:%d", i.multicast.c_str(), port];
    return [NSString stringWithFormat:@"%s %@", adif::apps::protocolName(a.protocol), where];
}

- (void)fillApps {
    _appsRemote.state = settings::monitorRemote.get() ? NSControlStateValueOn : NSControlStateValueOff;
    _appsFollow.state = radio::follow() ? NSControlStateValueOn : NSControlStateValueOff;
    [self rebuildAppCards];
    [self fillAppsStatus];
    [self summarize];
}

// The cards afresh, in the instances' order; a card that was open stays open.
- (void)rebuildAppCards {
    using adif::apps::Protocol;
    NSMutableSet<NSString *> *open = [NSMutableSet set];
    for (NSString *k in _appCards)
        if (_appCards[k].expanded) [open addObject:k];
    for (NSView *v in [_appsCards.arrangedSubviews copy]) [v removeFromSuperview];
    [_appCards removeAllObjects];
    [_appPills removeAllObjects];
    [_appFields removeAllObjects];
    const std::vector<adif::apps::Instance> &list = applications::instances();
    if (list.empty()) {
        NSTextField *none = wrapping(@"No applications yet: Add… lists the programs ADIF Lint can hear.", theme::small(), theme::faint());
        none.identifier = @"settings.applications.none";
        [_appsCards addArrangedSubview:none];
        [none.widthAnchor constraintEqualToAnchor:_appsCards.widthAnchor].active = YES;
        return;
    }
    for (const adif::apps::Instance &i : list) {
        const adif::apps::App *a = adif::apps::find(i.app);
        if (!a) continue;
        NSString *idStr = ADIFString(i.id), *key = appKey(i.id), *prefix = [@"settings.apps." stringByAppendingString:idStr];
        NSString *title = appTitle(list, i.id);
        // Its pills: what it gives.
        NSMutableArray<ADIFCapabilityPill *> *pills = [NSMutableArray array];
        if (a->gives & adif::apps::kQsos)
            [pills addObject:sourcePill(N(@"QSOs"), @"tray.and.arrow.down", [prefix stringByAppendingString:@".qsos"])];
        if (a->gives & adif::apps::kRadio)
            [pills addObject:sourcePill(N(@"Radio"), @"slider.horizontal.3", [prefix stringByAppendingString:@".radio"])];
        if (a->gives & adif::apps::kDecodes)
            [pills addObject:sourcePill(N(@"Decodes"), @"waveform", [prefix stringByAppendingString:@".decodes"])];
        if (a->gives & adif::apps::kSpots)
            [pills addObject:sourcePill(N(@"Spots"), @"dot.radiowaves.left.and.right", [prefix stringByAppendingString:@".spots"])];
        _appPills[key] = pills;
        NSSwitch *toggle = [self toggleWithAction:@selector(appToggled:)];
        toggle.identifier = [prefix stringByAppendingString:@".switch"];
        toggle.state = i.on ? NSControlStateValueOn : NSControlStateValueOff;
        // Its fields.
        NSMutableArray<NSView *> *body = [NSMutableArray array];
        NSMutableDictionary<NSString *, NSControl *> *fields = [NSMutableDictionary dictionary];
        auto text = ^(NSString *name, NSString *value, NSString *placeholder, NSString *tip) {
            NSTextField *f = [NSTextField textFieldWithString:value];
            f.placeholderString = placeholder;
            f.toolTip = tip;
            f.identifier = [NSString stringWithFormat:@"%@.%@", prefix, name];
            fields[name] = f;
            return f;
        };
        if (a->protocol != Protocol::FileWatch && a->protocol != Protocol::Rigctld) {
            NSTextField *port = text(@"port", i.port > 0 ? [NSString stringWithFormat:@"%d", i.port] : @"",
                                     [NSString stringWithFormat:@"%d", a->port], T(@"The port it sends to; empty is its usual one"));
            [body addObject:settingRow(T(@"Port"), nil, nil, @[ steady(port) ])];  // Settings' rows: the name, its field at 260 points
        }
        if (a->protocol == Protocol::WsjtxUdp)
            [body addObject:settingRow(T(@"Multicast group"), nil, nil,
                                       @[ steady(text(@"multicast", ADIFString(i.multicast), T(@"none: this Mac only"),
                                           T(@"A multicast group (224.0.0.0 to 239.255.255.255) the program sends to, so that other programs "
                                             @"hear it too; the same group as in its UDP Server setting"))) ])];
        if (a->protocol == Protocol::Rigctld)
            [body addObject:settingRow(T(@"Address"), nil, nil, @[ steady(text(@"address", ADIFString(i.address), @"127.0.0.1:4532",
                                                                           T(@"rigctld's host and port (4532 unless started with -t)"))) ])];
        if (a->protocol == Protocol::FileWatch) {
            // The file's path (~ for the home folder), cut in its middle when long, the whole of it in its tooltip; and Choose…; as
            // Your Station's Logs folder.
            NSString *shown = i.path.empty() ? @"" : ADIFString(i.path).stringByAbbreviatingWithTildeInPath;
            NSTextField *path = [NSTextField labelWithString:shown];
            path.lineBreakMode = NSLineBreakByTruncatingMiddle;
            path.toolTip = shown.length ? shown : nil;
            [path setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
            path.identifier = [prefix stringByAppendingString:@".path"];
            NSButton *choose = [NSButton buttonWithTitle:T(@"Choose…") target:self action:@selector(appChooseFile:)];
            choose.identifier = [prefix stringByAppendingString:@".choose"];
            NSStackView *row = [NSStackView stackViewWithViews:@[ path, choose ]];
            row.spacing = 8;
            [body addObject:settingRow(T(@"File"), nil, nil, @[ steady(row) ])];
        }
        if (a->protocol == Protocol::N1mmUdp || a->protocol == Protocol::MacLoggerUdp) {
            NSButton *radio = [ADIFWrappingCheckbox boxWithTitle:@"New QSO follows its radio" target:nil action:nil];
            radio.identifier = [prefix stringByAppendingString:@".followradio"];
            radio.state = i.radio ? NSControlStateValueOn : NSControlStateValueOff;
            radio.toolTip = T(@"Its radio reports set New QSO's frequency and mode (Hamlib rigctld comes first when it is on)");
            fields[@"radio"] = radio;
            [body addObject:radio];
        }
        NSMutableArray<NSView *> *buttons = [NSMutableArray array];  // at the card's trailing edge (Settings' button rows trail)
        if (a->protocol != Protocol::FileWatch) {
            NSButton *save = [NSButton buttonWithTitle:T(@"Save") target:self action:@selector(appSave:)];
            save.identifier = [prefix stringByAppendingString:@".save"];
            [buttons addObject:save];
        }
        NSButton *remove = [NSButton buttonWithTitle:T(@"Remove") target:self action:@selector(appRemove:)];
        remove.identifier = [prefix stringByAppendingString:@".remove"];
        [buttons addObject:remove];
        [body addObject:trailingButtons(buttons)];
        _appFields[idStr] = fields;
        ADIFSourceCard *card = [[ADIFSourceCard alloc] initWithKey:key title:title subtitle:appWhere(i, *a) symbol:@(a->symbol) toggle:toggle
                                                             pills:pills about:T(@(a->summary)) details:T(@(a->setup)) body:body];
        _appCards[key] = card;
        [_appsCards addArrangedSubview:card];
        [card.widthAnchor constraintEqualToAnchor:_appsCards.widthAnchor].active = YES;
        if ([open containsObject:key]) [card setExpanded:YES];
    }
}

// Each card's state pill and status line, and its pills: Hearing when a message came in the last minute; rigctld as
// the radio says.
- (void)fillAppsStatus {
    using adif::apps::Protocol;
    radio::Source radioFrom = radio::source();
    bool heardShown = false;  // a "Last heard" line: kept current by the ticker below, as heard() tells only of a change of state
    for (const adif::apps::Instance &i : applications::instances()) {
        ADIFSourceCard *card = _appCards[appKey(i.id)];
        const adif::apps::App *a = adif::apps::find(i.app);
        if (!card || !a) continue;
        NSString *pill = nil, *tip = nil;
        BOOL positive = NO, failed = NO;
        std::string line;
        if (a->protocol == Protocol::Rigctld) {
            int sev = radio::statusSeverity();
            bool asked = i.on && radioFrom == radio::kRigctld;
            pill = !i.on ? T(@"Off") : !asked ? T(@"Ready") : sev == 2 ? T(@"Not answering") : sev == 1 ? T(@"Connecting") : T(@"Connected");
            positive = asked && sev < 1, failed = asked && sev == 2;
            line = asked ? radio::status() : i.on ? tr("Not asked: another radio is chosen.") : tr("Switched off.");
        } else {
            applications::Status st = applications::status(i.id);
            pill = applications::stateWord(i);  // as Sync Activity's source says it
            positive = i.on && st.state == applications::kHearing, failed = i.on && st.state == applications::kProblem;
            if (i.on && st.state == applications::kStopped) tip = T(@"Sync Activity is stopped: press Start there to listen.");
            line = st.line;
            if (st.lastHeard > 0) {
                heardShown = true;
                long ago = (long)(CFAbsoluteTimeGetCurrent() - st.lastHeard);
                line += (line.empty() ? "" : " ") + (ago < 60 ? trf("Last heard {n} s ago.", {{"n", std::to_string(std::max(0L, ago))}})
                                                              : trf("Last heard {n} min ago.", {{"n", std::to_string(ago / 60)}}));
            }
        }
        card.statePill.stringValue = pill;
        card.statePill.positive = positive;
        card.statePill.failed = failed;
        card.statePill.toolTip = !i.on ? T(@"Switched off: switch it on to use it.") : tip;
        card.statusLine.stringValue = ADIFString(line);
        // Its pills: off with it; the radio's says Used for the radio when it is New QSO's.
        bool isRadio = i.on && ((a->protocol == Protocol::Rigctld && radioFrom == radio::kRigctld) ||
                                (i.app == "n1mm" && i.radio && radioFrom == radio::kN1mm) ||
                                (i.app == "maclogger" && i.radio && radioFrom == radio::kMacLogger));
        for (ADIFCapabilityPill *p in _appPills[appKey(i.id)]) {
            BOOL radioPill = [p.identifier hasSuffix:@".radio"];
            p.title = radioPill && isRadio ? T(@"Used for the radio") : radioPill ? T(@"Radio") : p.title;
            // A radio not chosen is simply not in use (grey), not something missing: following a program's radio is optional.
            p.state = !i.on ? ADIFCapabilityOff
                      : radioPill && isRadio ? ADIFCapabilityActive
                      : radioPill && !i.radio && a->protocol != Protocol::Rigctld ? ADIFCapabilityOff
                                                                                  : ADIFCapabilityReady;
            p.toolTip = !i.on ? T(@"Off: switch it on to use it.")
                        : radioPill && isRadio ? T(@"New QSO follows this radio (when New QSO follows the radio is ticked above).")
                        : radioPill && a->protocol != Protocol::Rigctld && !i.radio ? T(@"Tick New QSO follows its radio in its card to use it.")
                                                                                   : nil;
        }
    }
    if (heardShown && !_appsHeardTicker) {
        __weak ADIFApplicationsPage *weakSelf = self;
        _appsHeardTicker = ui::every(1, self, ^(NSTimer *t) {
            ADIFApplicationsPage *me = weakSelf;
            if (!me || me.offScreen) {  // Settings closed: stopped, and started again when it opens (fillIfStale)
                [t invalidate];
                if (me) me->_appsHeardTicker = nil, me.stale = YES;
                return;
            }
            if (me->_appsCards.window.visible && !me->_appsCards.hiddenOrHasHiddenAncestor) [me fillAppsStatus];
        });
    }
}

- (void)fillIfStale {
    if (!self.stale) return;
    self.stale = NO;
    [self fillAppsStatus];
}

// The instance a card's control belongs to ("settings.apps.a1.save" -> "a1").
static std::string appIdOf(NSView *v) {
    NSArray<NSString *> *parts = [v.identifier componentsSeparatedByString:@"."];
    return parts.count >= 4 ? ADIFStd(parts[2]) : std::string();
}

- (void)appToggled:(NSSwitch *)sender {
    std::vector<adif::apps::Instance> list = applications::instances();
    for (adif::apps::Instance &i : list)
        if (i.id == appIdOf(sender)) i.on = sender.state == NSControlStateValueOn;
    applications::setInstances(list);
    [self fillAppsStatus];
    [self summarize];
}

// Save in a card: its port, multicast group, address and radio choice, checked first.
- (void)appSave:(NSButton *)sender {
    std::string id = appIdOf(sender);
    NSDictionary<NSString *, NSControl *> *f = _appFields[ADIFString(id)];
    ADIFSourceCard *card = _appCards[appKey(id)];
    std::vector<adif::apps::Instance> list = applications::instances();
    for (adif::apps::Instance &i : list) {
        if (i.id != id) continue;
        adif::apps::Instance next = i;
        auto value = ^(NSString *name) {
            return ADIFStd([f[name].stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] ?: @"");
        };
        if (f[@"port"]) {
            std::string p = value(@"port");
            int n = p.empty() ? 0 : std::atoi(p.c_str());
            if (!p.empty() && (n <= 0 || n > 65535 || p.find_first_not_of("0123456789") != std::string::npos)) {
                card.statusLine.stringValue = T(@"A port is a number from 1 to 65535; empty is the program's usual one.");
                return;
            }
            next.port = n;
        }
        if (f[@"multicast"]) next.multicast = value(@"multicast");
        if (f[@"address"]) next.address = value(@"address");
        if (f[@"radio"]) next.radio = ((NSButton *)f[@"radio"]).state == NSControlStateValueOn;
        std::string problem = adif::apps::problem(next);
        if (!problem.empty()) {
            card.statusLine.stringValue = ADIFString(problem);
            return;
        }
        if (next.radio)  // one program's radio at a time
            for (adif::apps::Instance &o : list)
                if (o.id != id) o.radio = false;
        i = next;
    }
    applications::setInstances(list);
    [self fillApps];
}

// Remove asks first (the base page's ask:): what it sends stops coming in (Sync Activity listens, or watches its file, only for the
// applications listed), its settings go (applications::setInstances), and New QSO stops following its radio where it does (the card's
// "Used for the radio"). Removed by its id when the answer comes, from the applications as they are then.
- (void)appRemove:(NSButton *)sender {
    using adif::apps::Protocol;
    std::string id = appIdOf(sender);
    const std::vector<adif::apps::Instance> &list = applications::instances();
    auto it = std::find_if(list.begin(), list.end(), [&](const adif::apps::Instance &i) { return i.id == id; });
    const adif::apps::App *a = it == list.end() ? nullptr : adif::apps::find(it->app);
    if (!a) return;
    NSString *details;
    if (a->protocol == Protocol::FileWatch)
        details = T(@"Its file is no longer watched, so QSOs added to it stop coming in. The file stays as it is; its settings go with it.");
    else {
        NSMutableArray<NSString *> *gives = [NSMutableArray array];
        if (a->gives & adif::apps::kQsos) [gives addObject:T(@"QSOs")];
        if (a->gives & adif::apps::kRadio) [gives addObject:T(@"Radio")];
        if (a->gives & adif::apps::kDecodes) [gives addObject:T(@"Decodes")];
        if (a->gives & adif::apps::kSpots) [gives addObject:T(@"Spots")];
        details = TF(@"What it sends stops coming in ({gives}), and its settings go with it.", @{@"gives" : [gives componentsJoinedByString:@", "]});
    }
    radio::Source radioFrom = radio::source();
    bool isRadio = it->on && ((a->protocol == Protocol::Rigctld && radioFrom == radio::kRigctld) ||
                              (it->app == "n1mm" && it->radio && radioFrom == radio::kN1mm) ||
                              (it->app == "maclogger" && it->radio && radioFrom == radio::kMacLogger));
    if (isRadio && radio::follow()) details = [details stringByAppendingFormat:@" %@", T(@"New QSO stops following its radio.")];
    __weak ADIFApplicationsPage *weakSelf = self;
    [self ask:TF(@"Remove the application {name}?", @{@"name" : appTitle(list, id)})
        details:details
         action:T(@"Remove")
           from:sender
           then:^{
               std::vector<adif::apps::Instance> now = applications::instances();
               auto gone = std::remove_if(now.begin(), now.end(), [&](const adif::apps::Instance &i) { return i.id == id; });
               if (gone == now.end()) return;  // removed meanwhile
               now.erase(gone, now.end());
               applications::setInstances(now);
               [weakSelf fillApps];
           }];
}

// A file to watch, chosen in an open panel: a sheet on `window`, app-modal with none (ui::runPanel); the tests name it in
// ADIFLINT_TEST_WATCH. `chosen` gets "" when cancelled.
static void chooseWatchedFile(NSWindow *window, void (^chosen)(const std::string &path)) {
    if (const char *test = getenv("ADIFLINT_TEST_WATCH")) return chosen(test);
    NSOpenPanel *p = [NSOpenPanel openPanel];
    p.message = T(@"Choose a log file another program adds QSOs to");
    p.canChooseFiles = YES;
    p.canChooseDirectories = NO;
    p.allowsMultipleSelection = NO;
    ui::runPanel(p, window, ^(NSURL *url) { chosen(url ? ADIFStd(url.path) : std::string()); });
}

- (void)appChooseFile:(NSButton *)sender {
    std::string id = appIdOf(sender);
    // A sheet on the window the card is in (HIG Sheets: "choosing a location"), so only that window waits.
    chooseWatchedFile(sender.window ?: self.settings.view.window, ^(const std::string &path) {
        if (path.empty()) return;
        if (path == settings::monitorTarget.get()) {
            self->_appCards[appKey(id)].statusLine.stringValue =
                T(@"That is the log Sync Activity writes QSOs into; it can't also be watched. Choose another file.");
            return;
        }
        std::vector<adif::apps::Instance> list = applications::instances();
        for (adif::apps::Instance &i : list)
            if (i.id == id) i.path = path;
        applications::setInstances(list);
        [self fillApps];
    });
}

- (void)appsOptionChanged:(id)sender {
    if (sender == _appsRemote) {
        settings::monitorRemote.set(_appsRemote.state == NSControlStateValueOn);
        capture::applicationsChanged();
    }
    if (sender == _appsFollow) radio::setFollow(_appsFollow.state == NSControlStateValueOn);
}

- (void)appCardsReordered {
    std::vector<adif::apps::Instance> list = applications::instances(), ordered;
    for (NSView *v in _appsCards.arrangedSubviews) {
        if (![v isKindOfClass:ADIFSourceCard.class]) continue;
        std::string id = ADIFStd([((ADIFSourceCard *)v).key substringFromIndex:4]);
        for (const adif::apps::Instance &i : list)
            if (i.id == id) ordered.push_back(i);
    }
    if (ordered.size() == list.size()) applications::setInstances(ordered);
}

#pragma mark - Add Application

// The programs ADIF Lint can hear, by kind.

- (void)showAddApplication:(id)sender {
    if (_appsAddSheet) {
        [_appsAddSheet makeKeyAndOrderFront:nil];
        return;
    }
    NSWindow *sheet = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 580, 600)
                                                  styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
    sheet.title = T(@"Add Application");
    sheet.identifier = @"settings.applications.add.window";
    sheet.releasedWhenClosed = NO;
    _appsAddSheet = sheet;
    NSTextField *title = [NSTextField labelWithString:T(@"Add Application")];
    title.font = theme::title2(NSFontWeightBold);
    NSTextField *intro = wrapping(@"Choose a program ADIF Lint should listen to. Its card then says how to set the program up to send here.",
                                  theme::small(), theme::faint());
    NSStackView *choices = [[NSStackView alloc] initWithFrame:NSZeroRect];
    choices.orientation = NSUserInterfaceLayoutOrientationVertical;
    choices.alignment = NSLayoutAttributeLeading;
    choices.spacing = 8;
    choices.identifier = @"settings.applications.add.list";
    __weak ADIFApplicationsPage *weakSelf = self;
    std::string group;
    for (const adif::apps::App &a : adif::apps::catalog()) {
        if (group != a.group) {
            group = a.group;
            NSTextField *heading = [NSTextField labelWithString:T(@(adif::apps::groupTitle(group)))];
            heading.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize weight:NSFontWeightSemibold];
            heading.textColor = theme::faint();
            [choices addArrangedSubview:heading];
        }
        ADIFChoiceCard *card = [[ADIFChoiceCard alloc] initWithFrame:NSZeroRect];
        card.translatesAutoresizingMaskIntoConstraints = NO;
        card.identifier = [@"apps.add." stringByAppendingString:@(a.id)];
        card.accessibilityLabel = @(a.name);
        std::string appId = a.id;
        card.onPress = ^{ [weakSelf addApplication:appId]; };
        NSImageView *icon = [NSImageView imageViewWithImage:settingsGlyph(@(a.symbol), NSColor.labelColor, 20)];
        [icon.widthAnchor constraintEqualToConstant:28].active = YES;
        NSTextField *t = [NSTextField labelWithString:@(a.name)];
        t.font = [NSFont systemFontOfSize:NSFont.systemFontSize weight:NSFontWeightSemibold];
        NSString *how = a.port > 0 ? [NSString stringWithFormat:@"%@ (%s %d)", T(@(a.summary)), adif::apps::protocolName(a.protocol), a.port]
                                   : T(@(a.summary));
        NSTextField *l = wrapping(how, theme::small(), theme::faint());
        NSStackView *text = [NSStackView stackViewWithViews:@[ t, l ]];
        text.orientation = NSUserInterfaceLayoutOrientationVertical;
        text.alignment = NSLayoutAttributeLeading;
        text.spacing = 2;
        NSImageView *chevron = [NSImageView imageViewWithImage:settingsGlyph(@"chevron.right", theme::faint(), 12)];
        NSStackView *row = [NSStackView stackViewWithViews:@[ icon, text, chevron ]];
        row.alignment = NSLayoutAttributeCenterY;
        row.spacing = 12;
        row.translatesAutoresizingMaskIntoConstraints = NO;
        [card addSubview:row];
        [NSLayoutConstraint activateConstraints:@[
            [row.topAnchor constraintEqualToAnchor:card.topAnchor constant:10],
            [row.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-10],
            [row.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
            [row.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14]
        ]];
        [choices addArrangedSubview:card];
        [card.widthAnchor constraintEqualToAnchor:choices.widthAnchor].active = YES;
    }
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    scroll.hasVerticalScroller = YES;
    scroll.autohidesScrollers = YES;
    scroll.drawsBackground = NO;
    ADIFSettingsDocument *document = [[ADIFSettingsDocument alloc] initWithFrame:NSZeroRect];
    document.translatesAutoresizingMaskIntoConstraints = NO;
    choices.translatesAutoresizingMaskIntoConstraints = NO;
    [document addSubview:choices];
    scroll.documentView = document;
    NSClipView *clip = scroll.contentView;
    [NSLayoutConstraint activateConstraints:@[
        [document.leadingAnchor constraintEqualToAnchor:clip.leadingAnchor], [document.topAnchor constraintEqualToAnchor:clip.topAnchor],
        [document.widthAnchor constraintEqualToAnchor:clip.widthAnchor],
        [choices.topAnchor constraintEqualToAnchor:document.topAnchor constant:4],
        [choices.leadingAnchor constraintEqualToAnchor:document.leadingAnchor constant:4],
        [choices.trailingAnchor constraintEqualToAnchor:document.trailingAnchor constant:-4],
        [document.bottomAnchor constraintEqualToAnchor:choices.bottomAnchor constant:4],
    ]];
    NSButton *cancel = [NSButton buttonWithTitle:T(@"Cancel") target:self action:@selector(closeAddApplication:)];
    cancel.keyEquivalent = @"\e";
    cancel.identifier = @"settings.applications.add.cancel";
    NSView *content = sheet.contentView;
    for (NSView *v in @[ title, intro, scroll, cancel ]) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [content addSubview:v];
    }
    [NSLayoutConstraint activateConstraints:@[
        [title.topAnchor constraintEqualToAnchor:content.topAnchor constant:20],
        [title.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:22],
        [intro.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:4], [intro.leadingAnchor constraintEqualToAnchor:title.leadingAnchor],
        [intro.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-22],
        [scroll.topAnchor constraintEqualToAnchor:intro.bottomAnchor constant:12],
        [scroll.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:16],
        [scroll.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-16],
        [cancel.topAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:12],
        [cancel.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-20],
        [cancel.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-16],
    ]];
    if (!ui::sheet(sheet, self.settings.view.window)) {
        [sheet center];
        [sheet makeKeyAndOrderFront:nil];
    }
}

- (void)closeAddApplication:(id)sender {
    NSWindow *sheet = _appsAddSheet;
    _appsAddSheet = nil;
    if (!sheet) return;
    if (sheet.sheetParent) [sheet.sheetParent endSheet:sheet];
    [sheet orderOut:nil];
}

// A program chosen in the sheet: added at the end with its defaults (an ADIF file to watch chosen first), its card opened.
- (void)addApplication:(const std::string &)appId {
    const adif::apps::App *a = adif::apps::find(appId);
    if (!a) return;
    std::vector<adif::apps::Instance> list = applications::instances();
    adif::apps::Instance i = adif::apps::make(*a, list);
    if (appId == "wsjtx-log") i.path = applications::wsjtxLogPath();
    if (appId == "adif-file") {
        // App-modal, answered before this goes on: the Add Application sheet is up on Settings' window, and a sheet there would wait
        // behind it until it ends (NSWindow's beginSheet: queues them), which it does only once a file is chosen.
        __block std::string chosen;
        chooseWatchedFile(nil, ^(const std::string &path) { chosen = path; });
        if (chosen.empty()) return;
        i.path = chosen;
    }
    // A second rigctld or radio-giving program doesn't take the radio from the first.
    list.push_back(i);
    applications::setInstances(list);
    [self closeAddApplication:nil];
    [self fillApps];
    ADIFSourceCard *card = _appCards[appKey(i.id)];
    [card setExpanded:YES];
    [card scrollRectToVisible:card.bounds];
}

// What its group's heading says (Settings' summarize).
- (void)summarizeGroups {
    auto say = ^(NSString *ident, NSString *text) { [self say:text ofGroup:ident]; };
    const std::vector<adif::apps::Instance> &apps = applications::instances();
    size_t appsOn = (size_t)std::count_if(apps.begin(), apps.end(), [](const adif::apps::Instance &i) { return i.on; });
    say(@"settings.applications", apps.empty() ? T(@"none added") : TP(@"{n} application", @"{n} applications", (long long)apps.size()));
    [self markGroup:@"settings.applications" positive:appsOn > 0];
}

+ (settingssearch::Entries)searchEntries {
    // The table, then each application set up, in its order, by its card's name (the program's, numbered when there are two).
    settingssearch::Entries out = entries();
    std::map<std::string, int> seen;
    for (const adif::apps::Instance &i : applications::instances()) {
        const adif::apps::App *a = adif::apps::find(i.app);
        if (!a) continue;
        int nth = ++seen[i.app];
        out.push_back({@"settings.applications", [NSString stringWithFormat:@"settings.apps.%@.switch", ADIFString(i.id)],  // its switch, named as it
                       nth > 1 ? [NSString stringWithFormat:@"%s (%d)", a->name, nth] : @(a->name), nil, nullptr, false});
    }
    return out;
}

@end
