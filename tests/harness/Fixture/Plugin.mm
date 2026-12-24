// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The fixture's plugin and run: the plugin loaded as Nextpad++ loads it (dlopen and its five exports), its menu entries run by name
// (and through the Import, Export, Uploads & Confirmations and Enrich Log windows that took commands over), Check Log's headline,
// the run's folder, and the run set up (a first run: NPPN_READY) and torn down (NPPN_SHUTDOWN, the messages the host doesn't model,
// the general pasteboard untouched). The declarations are in Harness.h.

#import "Harness.h"

NSString *tmp;
NSString *tqslDir;
char **argv;
FuncItem *items;
int n;
std::map<std::string, FuncItem *> byName;
NSMenu *pluginMenu;
PMESSAGEPROC gMessageProc;
intptr_t callTag;
// The run's activity: kept out of App Nap and the display from idle sleep, as an application a person is using is. Napped (the display
// asleep), the run loop wakes too seldom for a wait of many turns to end in its time, and the window server's picture is stale.
static id<NSObject> gRunActivity;
void runItem(const char *name) {
    FuncItem *f = byName.count(name) ? byName[name] : nullptr;
    CHECK(f && f->_pFunc, "menu item %s exists", name);
    if (f && f->_pFunc) f->_pFunc();
}

void runItemShown(const char *english) {
    static NSDictionary *table = [] {  // the table the plugin reads in the language report; none in English
        const char *dir = getenv("ADIFLINT_LANG_DIR"), *code = getenv("ADIFLINT_TEST_HOST_LANGUAGE");
        NSData *d = dir && code ? [NSData dataWithContentsOfFile:[NSString stringWithFormat:@"%s/%s.json", dir, code]] : nil;
        NSDictionary *json = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
        return [json isKindOfClass:NSDictionary.class] && [json[@"strings"] isKindOfClass:NSDictionary.class] ? json[@"strings"] : @{};
    }();
    NSString *said = [table[@(english)] isKindOfClass:NSString.class] ? table[@(english)] : @(english);
    runItem([said stringByReplacingOccurrencesOfString:@"\u00A0" withString:@" "].UTF8String);  // as the plugin names its items
}

// The commands the Import..., Export..., Uploads & Confirmations... and Enrich Log... windows took over: the window's menu item opens
// it, then its popup (or Uploads & Confirmations' row) chooses the command's item, the way a person gets there.
struct Hub {
    const char *old, *menu;  // the command's own menu title; its window's menu item
    NSString *item;          // the item that chooses it in the window
};
// An item only that family's popup has (Import and Upload both offer eQSL; New QSO's lookup popup offers HamQTH).
static NSString *marker(const char *menu) {
    return !std::strcmp(menu, "Import...") ? @"CSV file" : !std::strcmp(menu, "Export...") ? @"Cabrillo"
           : !std::strcmp(menu, "Upload...") ? @"Club Log" : @"Country Data (offline)";
}

static const Hub kHubs[] = {
    {"Import from LoTW...", "Import...", @"LoTW"},
    {"Import from QRZ.com Logbook...", "Import...", @"QRZ.com Logbook"},
    {"Import from eQSL...", "Import...", @"eQSL"},
    {"Import CSV...", "Import...", @"CSV file"},
    {"Import WSJT-X Log...", "Import...", @"WSJT-X log file"},
    {"Export Activation Logs...", "Export...", @"Activation logs (POTA, WWFF, SOTA)"},
    {"Export CSV...", "Export...", @"CSV"},
    {"Export Cabrillo...", "Export...", @"Cabrillo"},
    {"Print QSL Labels...", "Export...", @"QSL labels (PDF)"},
    {"Upload to QRZ.com Logbook...", "Uploads & Confirmations...", @"QRZ.com Logbook"},
    {"Upload to LoTW (TQSL)...", "Uploads & Confirmations...", @"LoTW (TQSL)"},
    {"Upload to Club Log...", "Uploads & Confirmations...", @"Club Log"},
    {"Upload to eQSL...", "Uploads & Confirmations...", @"eQSL"},
    {"Upload to World Radio League...", "Uploads & Confirmations...", @"World Radio League"},
    {"Upload to HRDLog.net...", "Uploads & Confirmations...", @"HRDLog.net"},
    {"Upload to HamQTH...", "Uploads & Confirmations...", @"HamQTH"},
    {"Upload to eQSL.info...", "Uploads & Confirmations...", @"eQSL.info"},
    {"Upload to ClubsOTA...", "Uploads & Confirmations...", @"ClubsOTA"},
    {"Upload to Wavelog...", "Uploads & Confirmations...", @"Wavelog"},
    {"Upload to DxQSO...", "Uploads & Confirmations...", @"DxQSO"},
    {"Upload to QRZCQ...", "Uploads & Confirmations...", @"QRZCQ"},
    {"Import from eQSL.info...", "Import...", @"eQSL.info"},
    {"Import from DxQSO...", "Import...", @"DxQSO"},
    {"Enrich from QRZ.com...", "Enrich Log...", @"QRZ.com"},
    {"Enrich from HamQTH...", "Enrich Log...", @"HamQTH"},
    {"Enrich from Country Data...", "Enrich Log...", @"Country Data (offline)"},
};
void run(const char *name) {
    for (const Hub &hub : kHubs) {
        if (std::strcmp(hub.old, name) != 0) continue;
        if (!std::strcmp(hub.menu, "Uploads & Confirmations...")) {  // the service's row, then Upload...
            runItem(hub.menu);
            pump(0.05);
            NSWindow *qw = windowTitled(@"Uploads & Confirmations");
            NSTableView *qt = qw ? findTable(qw.contentView) : nil;
            NSInteger row = -1;
            for (NSInteger i = 0; qt && i < [qt.dataSource numberOfRowsInTableView:qt]; ++i)
                if ([cell(qt, i, @"0") isEqualToString:hub.item]) row = i;
            CHECK(row >= 0, "%s: Uploads & Confirmations lists %s", name, hub.item.UTF8String);
            if (row >= 0) {
                [qt selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)row] byExtendingSelection:NO];
                NSButton *upload = findButton(qw.contentView, @"Upload…");
                CHECK(upload.enabled, "%s: Upload... is enabled for the selected service", name);
                [upload performClick:nil];
                pump(0.05);
            }
            [qw orderOut:nil];
            return;
        }
        runItem(hub.menu);
        pump(0.05);
        NSPopUpButton *p = nil;
        for (NSWindow *w in NSApp.windows) {  // orderedWindows leaves out panels
            NSPopUpButton *x = w.visible ? findPopupWith(w.contentView, marker(hub.menu)) : nil;
            if (x && [x itemWithTitle:hub.item]) p = x;
            if (p && w.isKeyWindow) break;
        }
        CHECK(p != nil, "%s: the %s window offers %s", name, hub.menu, hub.item.UTF8String);
        if (p && ![p.titleOfSelectedItem isEqualToString:hub.item]) {
            [p selectItemWithTitle:hub.item];
            [p sendAction:p.action to:p.target];
            pump(0.05);
        }
        if (!std::strcmp(name, "Export CSV...")) {  // the window, then its Save button
            NSWindow *cw = nil;
            for (NSWindow *w in NSApp.windows)
                if (w.visible && [w.title isEqualToString:@"Export CSV"]) cw = w;
            [cw.contentView layoutSubtreeIfNeeded];
            snapshot(cw, "export-csv");
            CHECK(cw && overlaps(cw.contentView) == 0, "Export CSV does not overlap");
            [findButton(cw.contentView, @"Save CSV…") performClick:nil];
            [cw orderOut:nil];
        }
        return;
    }
    runItem(name);
}

std::string checkLogHeadline() {
    run("Check Log...");
    NSWindow *w = nil;
    for (NSWindow *x in NSApp.windows)
        if ([x.title isEqualToString:@"Check Log"]) w = x;
    std::string h = w ? std::string(labelWithLines(w.contentView, 2).UTF8String ?: "") : "";
    [w orderOut:nil];
    return h;
}

bool noErrors(std::string *h) {
    *h = checkLogHeadline();
    return *h == "No problems found." || h->rfind("0 errors", 0) == 0;
}

bool noWarnings(std::string *h) {
    *h = checkLogHeadline();
    return *h == "No problems found." || h->rfind("0 errors, 0 warnings", 0) == 0;
}

bool setUp(void (*seedIni)()) {
    [NSApplication sharedApplication];
    gRunActivity = [NSProcessInfo.processInfo beginActivityWithOptions:NSActivityUserInitiated | NSActivityIdleDisplaySleepDisabled |
                                                                       NSActivityLatencyCritical
                                                                reason:@"host_harness: a run"];
    // Keep test windows (New QSO) from taking focus on the desktop.
    [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
    setenv("ADIFLINT_FAKE_LOOKUP_DIR", argv[2], 1);  // lookups read fixtures, never the network
    setenv("ADIFLINT_TEST_REGION", "en_US", 1);       // counts grouped as in the US ("3,000"), whatever the Mac's region (ADIFCount)
    ownClipboard();                                     // copies and pastes on the run's own pasteboard, never the clipboard
    watchDocument();                                    // the plugin's checks of the document, for documentFollowed()
    tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]];
    tqslDir = [tmp stringByAppendingPathComponent:@"tqsl-data"];  // never the developer's own TQSL data
    setenv("ADIFLINT_TEST_TQSL_DIR", tqslDir.UTF8String, 1);
    [[NSFileManager defaultManager] createDirectoryAtPath:tmp withIntermediateDirectories:YES attributes:nil error:nil];
    H.configDir = tmp.UTF8String;
    if (seedIni) seedIni();  // a mode's ini, before the plugin reads its settings

    void *lib = dlopen(argv[1], RTLD_LAZY | RTLD_LOCAL);
    if (!lib) {
        std::printf("FAIL dlopen: %s\n", dlerror());
        return false;
    }
    auto setInfo = (PFUNCSETINFO)dlsym(lib, "setInfo");
    auto getName = (PFUNCGETNAME)dlsym(lib, "getName");
    auto getFuncsArray = (PFUNCGETFUNCSARRAY)dlsym(lib, "getFuncsArray");
    gNotify = (PBENOTIFIED)dlsym(lib, "beNotified");
    auto messageProc = (PMESSAGEPROC)dlsym(lib, "messageProc");
    CHECK(setInfo && getName && getFuncsArray && gNotify && messageProc, "all five exports resolve");
    gMessageProc = messageProc;
    if (gFailures) return false;

    // A header and one record whose CALL length is wrong (4, data is 6 bytes).
    H.doc = "test\n<ADIF_VER:5>3.1.7\n<EOH>\n"
            "<QSO_DATE:8>20240115 <TIME_ON:4>1830 <CALL:4>VE3AAA <BAND:3>20m <MODE:2>CW <EOR>\n";
    callTag = (intptr_t)H.doc.find("<CALL:4>");

    NppData data{kNpp, kSciMain, kSciSecond, sendMessage};
    setInfo(data);
    CHECK(std::strcmp(getName(), "ADIF Lint") == 0, "plugin name: %s", getName());
    n = 0;
    items = getFuncsArray(&n);
    CHECK(n == 46, "46 menu entries (40 commands, 6 separators), got %d", n);
    int nextId = 22000;
    for (int i = 0; i < n; ++i) {
        if (items[i]._pFunc) items[i]._cmdID = nextId++;  // as the host does
        byName[items[i]._itemName] = &items[i];
        CHECK(items[i]._pShKey == nullptr, "no default shortcuts (host ignores them)");
    }
    if (!getenv("ADIFLINT_TEST_LANG_REPORT")) {
        for (const char *name : {"New QSO...", "Spots & Hunting...", "Start Activation...", "Start Logging", "Log Table...", "Check Log...",
                                 "Fix Field Lengths", "Next Problem",
                                 "Previous Problem", "Bulk Edit...", "Shift QSO Times...", "Sort & Organize...", "Remove Duplicates...",
                                 "Compare and Merge Logs...", "Log Summary...", "Activation Tracker...", "Worked Before...", "Map & Explorer...",
                                 "Import...", "Export...", "Uploads & Confirmations...", "Enrich Log...", "Sync Activity...",
                                 "Record Panel", "Reformat: One Record per Line",
                                 "On the Air Map...", "Start Contest...", "Awards...", "Open Log...", "Save Log As...",
                                 "World Map", "Operating", "Logbook", "Activation",
                                 "Reformat: One Field per Line", "Check ADI Files While Typing", "Offline Mode", "Settings...", "About ADIF Lint..."})
            CHECK(byName.count(name), "menu item %s", name);
        CHECK(byName.count("Check ADI Files While Typing") && byName["Check ADI Files While Typing"]->_init2Check &&
                  byName.count("Record Panel") && !byName["Record Panel"]->_init2Check && byName.count("Offline Mode") &&
                  !byName["Offline Mode"]->_init2Check,
              "default settings");
    }

    {   // The layout check itself must catch a real overlap.
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 100) styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered defer:YES];
        NSButton *a = [NSButton buttonWithTitle:@"A" target:nil action:nil], *b = [NSButton buttonWithTitle:@"B" target:nil action:nil];
        a.frame = NSMakeRect(10, 10, 80, 30);
        b.frame = NSMakeRect(50, 20, 80, 30);
        [w.contentView addSubview:a];
        [w.contentView addSubview:b];
        CHECK(overlaps(w.contentView) == 1, "the overlap check detects overlapping controls");
        b.frame = NSMakeRect(100, 10, 80, 30);
        CHECK(overlaps(w.contentView) == 0, "and accepts separate ones");
    }
    NSApp.mainMenu = [[NSMenu alloc] initWithTitle:@"Main"];
    NSMenuItem *pluginMenuItem = [[NSMenuItem alloc] initWithTitle:@"ADIF Lint" action:nil keyEquivalent:@""];
    pluginMenu = [[NSMenu alloc] initWithTitle:@"ADIF Lint"];
    pluginMenuItem.submenu = pluginMenu;
    [NSApp.mainMenu addItem:pluginMenuItem];
    for (int i = 0; i < n; ++i) {
        if (!items[i]._itemName[0]) {
            [pluginMenu addItem:NSMenuItem.separatorItem];
        } else {
            NSMenuItem *menuItem = [[NSMenuItem alloc] initWithTitle:@(items[i]._itemName) action:nil keyEquivalent:@""];
            menuItem.state = items[i]._init2Check ? NSControlStateValueOn : NSControlStateValueOff;
            [pluginMenu addItem:menuItem];
        }
    }
    setenv("ADIFLINT_TEST_WELCOME", "1", 1);  // a first run: no ADIFLint.ini yet
    notify(NPPN_READY);
    unsetenv("ADIFLINT_TEST_WELCOME");
    return true;
}
int tearDown() {
    notify(NPPN_SHUTDOWN);

    for (uint32_t m : H.unknown) CHECK(false, "plugin sent a message the harness does not model: %u", m);
    clipboardUntouched();
    [[NSFileManager defaultManager] removeItemAtPath:tmp error:nil];
    [NSProcessInfo.processInfo endActivity:gRunActivity];
    std::printf("%d/%d host checks passed\n", gChecks - gFailures, gChecks);
    return gFailures ? 1 : 0;
}
