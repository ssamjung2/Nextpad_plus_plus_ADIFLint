// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Sync Activity panel: see SyncActivity.h. Its parts: a view that says when the panel is put in a window, the state of the
// panel, its actions (the log chosen, rows copied, a record gone to), the sources above the list, the window filled from Capture
// and Sync (its summary too), the rows' menu, and the calls SyncActivity.h declares, cmdSyncActivity making the panel.
#import "Panels/SyncActivity/SyncActivity.h"
#import "Services/Applications.h"
#import "Services/Capture.h"
#import "Foundation/Clipboard.h"
#import "Foundation/L10n.h"
#import "Foundation/Files.h"

#import "Foundation/PluginHost.h"
#import "Services/Sync.h"
#import "Foundation/Strings.h"
#import "UI/Theme.h"
#import "UI/ToolPane.h"
#import "UI/Controls.h"
#import "UI/Pills.h"
#import "UI/Presenting.h"
#import "Windowing/Panels.h"
#import "Windowing/Console.h"
#import "Windowing/PanelHost.h"
#import "Windowing/WindowHost.h"
#import "Foundation/Observe.h"
#import "Foundation/SettingChanged.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include "adif_capture.h"
#include "adif_layout.h"
#include "adif_tools.h"

#include <algorithm>
#include <deque>

using namespace adifhost;

#pragma mark - The view that says the panel moved

// A view that says when the pane it is in is put into a window: the console moving the panel into a frame, or a tab bringing it forward.
@interface ADIFActivityShownView : NSView
@property(nonatomic, copy) void (^moved)(void);
@end

@implementation ADIFActivityShownView
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    if (self.window && self.moved) self.moved();
}
@end

#pragma mark - The state of the panel

namespace syncactivity {
namespace {

using adif::apps::Protocol;
using capture::Row;


struct State {
    ADIFToolPane *w = nil;      // the panel's content: its option rows, table, buttons, headline and status line
    ADIFPanelHost *host = nil;  // w in a panel host, shown through it (in its own window or a console frame), which has the window
    NSTextField *targetLabel = nil, *appsLabel = nil;
    NSStackView *sources = nil;      // All, then each application: the list's filter
    std::string sourcesKey;          // the applications the strip was built for
    std::string filter;              // the application whose rows show ("" all)
    std::vector<size_t> shown;       // the rows shown, as indexes into rows
    NSButton *autoStart = nil, *startStop = nil, *flush = nil;
    NSTextField *syncLine = nil;  // what Sync's online logbooks are doing
    NSButton *syncSend = nil;
    NSMenu *rowMenu = nil;  // the bottom buttons' commands, and Show or Hide Buttons
} m;

#pragma mark - The actions of the window

// A log chosen in an open panel, a sheet on the window the panel is in (its own, or the one window's in a frame); the tests name
// it in `testVariable`. `chosen` gets "" when cancelled.
void chooseFile(const char *testVariable, NSString *message, void (^chosen)(const std::string &path)) {
    if (const char *test = getenv(testVariable)) return chosen(test);
    NSOpenPanel *p = [NSOpenPanel openPanel];
    p.message = T(message);
    p.canChooseFiles = YES;
    p.canChooseDirectories = NO;
    p.allowsMultipleSelection = NO;
    NSMutableArray<UTType *> *types = [NSMutableArray array];
    for (NSString *ext in @[ @"adi", @"adif" ])
        if (UTType *t = [UTType typeWithFilenameExtension:ext]) [types addObject:t];
    p.allowedContentTypes = types;
    ui::runPanel(p, m.w.view.window, ^(NSURL *url) { chosen(url ? ADIFStd(url.path) : std::string()); });
}

void setTarget(const std::string &p) {
    if (p.empty()) return;
    std::vector<std::string> files = capture::watchedFiles();
    if (std::find(files.begin(), files.end(), p) != files.end()) {
        capture::setNote(trf("{file} is a watched file: QSOs added to it would come straight back. Choose another log.",
                             {{"file", files::fileName(p)}}),
                         2);
        capture::refresh();
        return;
    }
    settings::monitorTarget.set(p);
    capture::setNote(trf("Captured QSOs go into {file}.", {{"file", files::fileName(p)}}), -1);
    capture::flush();
    capture::refresh();
}

void copyRows() {
    std::string out;
    for (NSInteger r : [m.w.table selectedRows])
        if (r >= 0 && (size_t)r < m.shown.size() && capture::rows()[m.shown[(size_t)r]].qso.kind == adif::CapturedQso::Kind::Add)
            out += adif::buildRecord(capture::rows()[m.shown[(size_t)r]].qso.fields, adif::Layout::RecordPerLine, "\n", lengthUnit(), true).text;
    if (out.empty()) {
        capture::setNote(tr("Select the QSOs to copy."), 1);
    } else {
        NSPasteboard *pb = clipboard::pasteboard();
        [pb clearContents];
        [pb setString:ADIFString(out) forType:NSPasteboardTypeString];
        capture::setNote(tr("Copied as ADIF records."), -1);
    }
    capture::refresh();
}

void goToRow(NSInteger row) {
    if (row < 0 || (size_t)row >= m.shown.size()) return;
    const Row &r = capture::rows()[m.shown[(size_t)row]];
    if (!r.record || r.log.empty()) return;
    if (path() != r.log) {
        capture::setNote(trf("Open {file} to see record {n}.", {{"file", files::fileName(r.log)}, {"n", std::to_string(r.record)}}), -1);
        capture::refresh();
        return;
    }
    NppHandle h = scintilla();
    const adif::LintResult &lr = lint(h);
    int n = 0;
    for (const adif::ModelGroup &g : lr.model.groups) {
        if (g.header) continue;
        if (++n == r.record) {
            goTo(h, adif::groupStart(lr.model, g), true);
            return;
        }
    }
}

#pragma mark - The sources above the list

// The sources above the list: All, then each application that sends QSOs, with its state's symbol (a pill's, Pills.h: a filled check
// in green hearing it, an empty circle in blue listening, a triangle in orange needing attention, a minus in grey stopped or off),
// its state said in words to VoiceOver, and how many of the rows are its; one chosen shows only its.
void fillSources() {
    if (!m.sources) return;
    std::vector<const adif::apps::Instance *> apps;
    std::string key;
    for (const adif::apps::Instance &i : applications::instances())
        if (const adif::apps::App *a = adif::apps::find(i.app))
            if (a->gives & adif::apps::kQsos) apps.push_back(&i), key += i.id + "|" + i.app + ",";
    if (std::none_of(apps.begin(), apps.end(), [](const adif::apps::Instance *i) { return i->id == m.filter; })) m.filter.clear();
    auto button = ^NSButton *(NSString *ident, std::string filter) {
        NSButton *b = [NSButton buttonWithTitle:@"" target:nil action:nil];
        [b setButtonType:NSButtonTypePushOnPushOff];
        b.bezelStyle = NSBezelStyleRecessed;
        b.controlSize = NSControlSizeSmall;
        b.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
        b.imagePosition = NSImageLeading;
        b.identifier = ident;
        ADIFOnAction(b, ^{
            m.filter = m.filter == filter ? std::string() : filter;
            capture::refresh();
        });
        return b;
    };
    if (key != m.sourcesKey) {  // the applications changed: the buttons afresh
        m.sourcesKey = key;
        for (NSView *v in [m.sources.arrangedSubviews copy]) {
            [m.sources removeArrangedSubview:v];
            [v removeFromSuperview];
        }
        [m.sources addArrangedSubview:button(@"activity.source.all", "")];
        for (const adif::apps::Instance *i : apps)
            [m.sources addArrangedSubview:button([@"activity.source." stringByAppendingString:ADIFString(i->id)], i->id)];
    }
    NSArray<NSView *> *buttons = m.sources.arrangedSubviews;
    auto rowsOf = [](const std::string &id) {
        return (size_t)std::count_if(capture::rows().begin(), capture::rows().end(), [&](const Row &r) { return id.empty() || r.app == id; });
    };
    NSButton *all = buttons.count ? (NSButton *)buttons[0] : nil;
    all.title = TF(@"All {n}", @{@"n" : @(rowsOf(""))});
    all.state = m.filter.empty() ? NSControlStateValueOn : NSControlStateValueOff;
    all.toolTip = T(@"Every QSO that arrived");
    for (size_t k = 0; k < apps.size() && k + 1 < buttons.count; ++k) {
        const adif::apps::Instance &i = *apps[k];
        const adif::apps::App *a = adif::apps::find(i.app);
        NSButton *b = (NSButton *)buttons[k + 1];
        std::string name = a->protocol == Protocol::FileWatch && !i.path.empty() ? files::fileName(i.path) : a->name;
        b.title = [NSString stringWithFormat:@"%@ %zu", ADIFString(name), rowsOf(i.id)];  // UTF-8: %s would read the bytes as Mac Roman
        applications::Status st = applications::status(i.id);
        ADIFCapabilityState like = !i.on                                  ? ADIFCapabilityOff
                                   : st.state == applications::kHearing   ? ADIFCapabilityActive
                                   : st.state == applications::kListening ? ADIFCapabilityReady
                                   : st.state == applications::kProblem   ? ADIFCapabilityNeeds
                                                                          : ADIFCapabilityOff;
        NSColor *c = like == ADIFCapabilityActive ? theme::fine()
                     : like == ADIFCapabilityReady ? theme::accent()
                     : like == ADIFCapabilityNeeds ? theme::warning()
                                                   : theme::fainter();
        NSString *said = applications::stateWord(i);  // as its card in Settings says it
        b.image = ui::settingsGlyph(ui::stateSymbol(like), c, 9);
        b.accessibilityLabel = TF(@"{source}, {state}", @{@"source" : b.title, @"state" : said});
        b.state = m.filter == i.id ? NSControlStateValueOn : NSControlStateValueOff;
        b.toolTip = ADIFString(!i.on ? tr("Switched off in Settings, Applications.") : st.line.empty() ? std::string(a->summary) : st.line);
    }
}

#pragma mark - The window filled

// The window, from what the engine holds. Capture calls it (capture::onChange) after it has published each
// application's status: after a change here, call capture::refresh(), which does both.
void refresh() {
    if (!m.w) return;
    fillSources();
    std::vector<std::string> names;
    size_t off = 0;
    for (const adif::apps::Instance &i : applications::instances())
        if (const adif::apps::App *a = adif::apps::find(i.app)) {
            if (a->protocol == Protocol::Rigctld) continue;
            if (!i.on) ++off;
            else names.push_back(a->protocol == Protocol::FileWatch && !i.path.empty() ? files::fileName(i.path) : a->name);
        }
    std::string apps = names.empty() ? tr("nothing yet: add the programs in Settings, Applications") : ADIFJoined(names, ", ");
    if (off) apps += " · " + trf("{n} switched off", {{"n", std::to_string(off)}});
    m.appsLabel.stringValue = ADIFString(apps);
    std::string t = capture::target();
    m.targetLabel.stringValue = t.empty() ? T(@"(none chosen)") : ADIFString(t).stringByAbbreviatingWithTildeInPath;
    [m.w setTarget:t.empty() ? T(@"Log: none chosen")
                             : TF(path() == t ? @"Log: {name} (open)" : @"Log: {name}", @{@"name" : ADIFString(files::fileName(t))})];
    m.startStop.title = capture::running() ? T(@"Stop") : T(@"Start");
    {  // Sync: each online logbook's state, in a line; Send Now when one has QSOs waiting.
        std::vector<std::string> parts;
        long long waiting = 0;
        bool stopped = false;
        std::vector<adif::sync::Pipeline> pipes = syncengine::pipelines();
        for (const syncengine::Status &st : syncengine::status()) {
            if (st.state == syncengine::State::Off) continue;
            waiting += st.waiting;
            stopped |= st.state == syncengine::State::Stopped;
            std::string pipeName;
            for (const adif::sync::Pipeline &p : pipes)
                if (p.id == st.pipeline && pipes.size() > 1) pipeName = syncengine::pipelineName(p) + ": ";
            // Its state as the Sync page says it.
            parts.push_back(ADIFStd(TF(@"{source}, {state}", @{@"source" : ADIFString(pipeName + st.name), @"state" : syncengine::stateWord(st)})));
        }
        m.syncLine.stringValue = parts.empty() ? (pipes.empty() ? T(@"no pipelines: QSOs go into the log above") : T(@"no online logbook chosen"))
                                               : ADIFString(ADIFJoined(parts, " · "));
        m.syncLine.textColor = stopped ? theme::warning() : NSColor.labelColor;
        m.syncSend.enabled = waiting > 0 || stopped;
    }
    size_t queued = capture::queuedCount();
    m.flush.enabled = queued > 0;
    m.flush.title = queued ? TP(@"Add {n} Queued QSO", @"Add {n} Queued QSOs", (long long)queued) : T(@"Add Queued QSOs");

    std::vector<std::string> on, problems;
    for (const capture::ListenerStatus &l : capture::listenerStatus())
        if (!l.status.empty()) (l.severity == 2 ? problems : on).push_back(l.status);
    for (const std::string &w : capture::watchStatus()) on.push_back(trf("file {status}", {{"status", w}}));
    if (capture::running() && on.empty() && problems.empty())
        problems.push_back(tr("nothing to listen to: add the programs in Settings, Applications"));
    std::string headline = !capture::running() ? tr("Stopped")
                           : on.empty()        ? tr("Not listening")
                                               : trf("Listening: {list}", {{"list", ADIFJoined(on, " · ")}});
    if (capture::running()) [m.w setHeadline:ADIFString(headline) severity:on.empty() ? 2 : 3];
    else [m.w setHeadline:@"Stopped" severity:-1];
    std::string status = ADIFJoined(problems, "; ");
    int severity = problems.empty() ? capture::noteSeverity() : 2;
    if (!capture::note().empty()) status += (status.empty() ? "" : ". ") + capture::note();
    else if (problems.empty()) severity = -1;
    if (status.empty())
        status = capture::running()
                     ? tr("Waiting for QSOs. Log one in WSJT-X (or the program you set up) and it appears here.")
                     : tr("Choose the log captured QSOs go into, add the programs in Settings, Applications, then Start. It only listens on "
                          "this Mac unless you allow other computers there; it never sends anything.");
    [m.w setStatus:ADIFString(status) severity:severity];
    // Its summary, for the one window's status bar: listening or not, and what waits.
    std::string brief = !capture::running() ? tr("Sync: stopped")
                        : on.empty()        ? tr("Sync: not listening")
                                            : trp("Sync: listening to {n} source", "Sync: listening to {n} sources", (long long)on.size());
    if (queued) brief += " · " + trp("{n} queued", "{n} queued", (long long)queued);
    [m.w setSummary:ADIFString(brief)
               full:ADIFString(headline + (status.empty() ? "" : ". " + status))
           severity:!problems.empty() || (capture::running() && on.empty()) ? 2 : -1];

    std::vector<std::vector<std::string>> rows;
    std::vector<int> severities;
    std::vector<std::string> keys;
    m.shown.clear();
    for (size_t i = 0; i < capture::rows().size(); ++i) {
        const Row &r = capture::rows()[i];
        if (!m.filter.empty() && r.app != m.filter) continue;
        m.shown.push_back(i);
        rows.push_back({r.when, r.source, r.call, r.date, r.time, r.band, r.mode, r.result});
        severities.push_back(r.severity);
        keys.push_back(std::to_string(capture::rows().size() - i) + r.when);
    }
    [m.w.table setRows:rows severities:severities keys:keys ticks:std::vector<bool>() keepTicks:NO];
}

#pragma mark - The rows' menu

// The bottom buttons' commands, as they are as it opens (theirs stay here while the buttons are hidden), and Show or Hide Buttons.
void fillRowMenu() {
    NSMenu *menu = m.rowMenu;
    [menu removeAllItems];
    NSMenuItem *flush = [menu addItemWithTitle:m.flush.title action:nil keyEquivalent:@""];
    flush.identifier = @"activity.row.flush";
    ADIFBlockMenuItem(flush, ^{
        capture::clearNote();
        capture::flush();
        capture::refresh();
    });
    flush.enabled = m.flush.enabled;
    NSMenuItem *copy = [menu addItemWithTitle:T(@"Copy as ADIF") action:nil keyEquivalent:@""];
    ADIFBlockMenuItem(copy, ^{ copyRows(); });
    NSMenuItem *clear = [menu addItemWithTitle:T(@"Clear List") action:nil keyEquivalent:@""];
    ADIFBlockMenuItem(clear, ^{
        capture::clearRows();
        capture::clearNote();
        capture::refresh();
    });
    NSMenuItem *start = [menu addItemWithTitle:m.startStop.title action:nil keyEquivalent:@""];
    start.identifier = @"activity.row.start";
    ADIFBlockMenuItem(start, ^{
        if (capture::running()) capture::stop();
        else capture::start();
    });
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItem:[m.w buttonsMenuItem]];
}

}  // namespace

#pragma mark - The calls SyncActivity.h declares

void cmdSyncActivity() {
    if (!m.w) {
        // A normal window, not a floating panel, as the Log Table's and the Spots panel's are.
        NSWindow<ADIFWindowHost> *window = windowing::makeHost(adif::layout::kActivity, windowing::HostKind::Window, NSMakeRect(0, 0, 900, 560),
                                                                 NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable |
                                                                     NSWindowStyleMaskMiniaturizable,
                                                                 nil, nil);
        window.tabbingMode = NSWindowTabbingModeDisallowed;
        ADIFToolPane *w = [[ADIFToolPane alloc] initWithSize:NSMakeSize(900, 560) headline:YES];
        m.host = windowing::hostContent(window, w);  // titled by its entry
        w.onClosePressed = ^{ [m.host hide]; };  // in the console, its frame closes
        m.host.closeButton = w.closeButton;
        m.w = w;
        // From now on the engine's changes show here, while it shows: hidden, the window is filled again when it shows (below).
        capture::onChange(^{
            if (shown()) refresh();
        });
        ADIFActivityShownView *moved = [[ADIFActivityShownView alloc] initWithFrame:NSZeroRect];
        moved.moved = ^{  // once the console has finished putting it in place
            dispatch_async(dispatch_get_main_queue(), ^{
                if (shown()) capture::refresh();
            });
        };
        [w.view addSubview:moved];
        m.targetLabel = ADIFLabel(@"");
        m.targetLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
        [m.targetLabel.widthAnchor constraintLessThanOrEqualToConstant:380].active = YES;
        NSButton *choose = [NSButton buttonWithTitle:T(@"Choose…") target:nil action:nil];
        ADIFOnAction(choose, ^{
            chooseFile("ADIFLINT_TEST_TARGET", N(@"Choose the log captured QSOs go into"), ^(const std::string &p) { setTarget(p); });
        });
        NSButton *useOpen = [NSButton buttonWithTitle:T(@"Use the Open Log") target:nil action:nil];
        ADIFOnAction(useOpen, ^{
            if (path().empty()) {
                capture::setNote(tr("Save this document as an .adi file first."), 2);
                capture::refresh();
                return;
            }
            setTarget(path());
        });
        [w addOptionRow:@[ ADIFLabel(@"Add QSOs to:"), m.targetLabel, choose, useOpen ]];

        // What it listens to: the applications in Settings.
        m.appsLabel = ADIFLabel(@"");
        m.appsLabel.identifier = @"activity.applications";
        m.appsLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [m.appsLabel.widthAnchor constraintLessThanOrEqualToConstant:520].active = YES;
        NSButton *apps = [NSButton buttonWithTitle:T(@"Applications…") target:nil action:nil];
        apps.identifier = @"activity.applications.open";
        apps.toolTip =
            T(@"Settings, Applications: the programs Sync Activity listens to, their ports, the files it watches and the radio New QSO follows");
        ADIFOnAction(apps, ^{ openSettings(-5); });
        [w addOptionRow:@[ ADIFLabel(@"Listens to:"), m.appsLabel, apps ]];
        m.sources = [NSStackView stackViewWithViews:@[]];
        m.sources.spacing = 6;
        m.sources.identifier = @"activity.sources";
        [w addOptionRow:@[ ADIFLabel(@"Show:"), m.sources ]];
        ui::observeOnMain(ADIFApplicationsChangedNotification, nil, nil, ^(NSNotification *) {
            if (shown()) capture::refresh();  // in the console too: asked through its host
        });
        m.syncLine = ADIFLabel(@"");
        m.syncLine.identifier = @"activity.sync";
        m.syncLine.lineBreakMode = NSLineBreakByTruncatingTail;
        [m.syncLine.widthAnchor constraintLessThanOrEqualToConstant:520].active = YES;
        m.syncSend = [NSButton buttonWithTitle:T(@"Send Now") target:nil action:nil];
        m.syncSend.identifier = @"activity.sync.sendnow";
        m.syncSend.toolTip = T(@"Send every online logbook its waiting QSOs now, whatever their timing, within each service's limits");
        ADIFOnAction(m.syncSend, ^{
            for (const syncengine::Status &st : syncengine::status())
                if (st.state == syncengine::State::Stopped) syncengine::retry(st.pipeline, st.account);
            syncengine::sendNow("", "");
            capture::refresh();
        });
        NSButton *syncSettings = [NSButton buttonWithTitle:T(@"Sync Settings…") target:nil action:nil];
        syncSettings.identifier = @"activity.sync.settings";
        syncSettings.toolTip = T(@"Settings, Sync: the pipelines that take your applications' QSOs into logs, local logbooks and online logbooks");
        ADIFOnAction(syncSettings, ^{ openSettings(-6); });
        [w addOptionRow:@[ ADIFLabel(@"Sync:"), m.syncLine, m.syncSend, syncSettings ]];
        ui::observeOnMain(ADIFSyncChangedNotification, nil, nil, ^(NSNotification *) {
            if (shown()) capture::refresh();
        });
        m.autoStart = ADIFCheckbox(@"Start when Nextpad++ starts", settings::monitorAutoStart.get());
        ADIFOnAction(m.autoStart, ^{ settings::monitorAutoStart.set(m.autoStart.state == NSControlStateValueOn); });
        // Settings → Sync's switch is the same setting: shown here at once.
        settings::observe({&settings::monitorAutoStart.spec}, nil, ^(NSNotification *) {
            m.autoStart.state = settings::monitorAutoStart.get() ? NSControlStateValueOn : NSControlStateValueOff;
        });
        [w addOptionRow:@[ m.autoStart ]];

        [w.table setColumns:std::vector<ADIFRecordsColumn>{{"when", "Arrived", 64}, {"from", "From", 96}, {"call", "Call", 76},
                                                           {"date", "Date", 72}, {"time", "UTC", 44}, {"band", "Band", 44},
                                                           {"mode", "Mode", 52}, {"result", "Result", 380}}
            checkboxes:NO
              sortable:NO];
        w.table.onActivateRow = ^(NSInteger row) { goToRow(row); };
        m.flush = [w addButton:@"Add Queued QSOs" trailing:NO action:^{
            capture::clearNote();
            capture::flush();
            capture::refresh();
        }];
        [w addButton:@"Copy as ADIF" trailing:NO action:^{ copyRows(); }];
        [w addButton:@"Clear List" trailing:NO action:^{
            capture::clearRows();
            capture::clearNote();
            capture::refresh();
        }];
        m.startStop = [w addButton:@"Start" trailing:YES action:^{
            if (capture::running()) capture::stop();
            else capture::start();
        }];
        [w setDefaultButton:m.startStop];
        w.buttonsShown = !settings::activityButtonsHidden.get();
        w.onButtonsShown = ^(BOOL on) { settings::activityButtonsHidden.set(!on); };
        m.rowMenu = [[NSMenu alloc] initWithTitle:T(@"Sync Activity")];
        m.rowMenu.autoenablesItems = NO;
        [w.table setRowMenu:m.rowMenu];
        w.table.onRowMenuOpen = ^(NSInteger) { fillRowMenu(); };
    }
    [m.host show];
    capture::refresh();
    ADIFPanelShownChanged();  // the Plugins menu calls this straight, not through panels::setShown
}

bool shown() { return m.host.shown; }
void closePanel() {
    if (shown()) [m.host hide];  // in the console, its frame closes
}

void addCommands(NSMenu *menu, bool inFrame) {
    if (m.w && inFrame) [menu addItem:[m.w buttonsMenuItem]];
}

}  // namespace syncactivity
