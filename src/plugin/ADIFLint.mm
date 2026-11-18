// ADIF Lint — a Nextpad++ (macOS) plugin for ADIF 3.1.7 .adi log files:
// validation as you type, length repair, syntax colouring, reformatting,
// autocomplete, a record panel, a New QSO window (lookup, spots),
// Enrich (callbooks, country data), Import (LoTW, QRZ.com Logbook, eQSL), log tools (table, summary,
// POTA/WWFF/SOTA tracker and export, worked before, bulk edit, time shift,
// sort, duplicates, merge, CSV, Cabrillo) and uploads.
//
// All ADIF logic lives in src/core (pure C++, tested on its own). This file is
// the shell: the plugin's exports, its menu and commands, and its state, which
// the files split from it share through PluginState.h (the editor glue in
// Editor/, New QSO in Panels/Qso/, Operating Aids in Panels/Aids/, the Settings
// window in Settings/, Enrich Log in Tools/, the host helpers and PluginHost.h
// in Foundation/PluginHost.mm). RecordPanel.mm, QsoPanel.mm, EnrichPanel.mm
// and SettingsPanel.mm are the AppKit views, Lookup.mm does the network and
// Keychain work, and LogTools.mm runs the log tools through PluginHost.h.
//
// Host facts this relies on (Nextpad++ 1.1.2, NppPluginInterfaceMac.h, the
// plugin porting playbook in nextpad-plus-plus/nppPluginList, and host source):
//   - Plugins cannot supply a lexer, so colours are INDIC_TEXTFORE indicators,
//     painted for the visible lines only.
//   - NPPM_SETSTATUSBAR is a no-op on macOS, so summaries go in a call tip.
//   - Plugin default shortcuts are ignored, so none are declared.
//   - NPPN_FILEOPENED never fires; NPPN_BUFFERACTIVATED covers newly opened files.
//   - SCN_DWELLSTART/END are forwarded only once a plugin sets SCI_SETMOUSEDWELLTIME.
//   - NPPM_ALLOCATEINDICATOR hands out ids from 9; the host itself uses 8, 17-19, 28 and 31.
//   - Plugins see SCN_CHARADDED before the host, and the host's word completion
//     then cancels any list on a non-word character and may replace it on a
//     word character, so this plugin opens and re-opens its lists from
//     dispatch_async, after the host has handled the keystroke.
//   - In SCN_AUTOCSELECTION, SCI_AUTOCCANCEL stops Scintilla inserting the
//     choice (Scintilla 5.6 ScintillaBase::AutoCompleteCompleted); a new list or
//     edit must wait until the handler returns.
//   - NPPM_DMM_REGISTERPANEL docks an NSView (host 1.0.3 and later).
#include "NppPluginInterfaceMac.h"
#include "Scintilla.h"

#import <Cocoa/Cocoa.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#import "Panels/Spots/ActivationsSpots.h"
#import "Services/AidScripts.h"
#import "Tools/Awards.h"
#import "Services/Capture.h"
#import "Tools/CheckLog.h"
#import "Tools/Contest.h"
#import "Services/CurrentQso.h"
#import "Tools/EnrichPanel.h"
#import "Tools/Families.h"
#import "Tools/Imports.h"
#import "Services/IotaGroups.h"
#import "Foundation/L10n.h"
#import "Tools/Labels.h"
#import "Services/LocalDB.h"
#import "Services/LogsFolder.h"
#import "Panels/LogTable/LogTable.h"
#import "Tools/LogTools.h"
#import "Services/Lookup.h"
#import "Panels/Map/Map.h"
#import "Services/MapDetail.h"
#import "Foundation/Network.h"
#import "Services/Opportunities.h"
#import "Panels/Qso/QsoPanel.h"
#import "UI/Night.h"
#import "Windowing/Panels.h"
#import "Foundation/PluginHost.h"
#import "Foundation/PluginHostInternal.h"
#import "PluginState.h"
#import "Services/PotaParks.h"
#import "Services/Radio.h"
#import "Tools/Scripts.h"
#import "Settings/SettingsPanel.h"
#import "Services/Shortcuts.h"
#import "Services/SpecUpdate.h"
#import "Tools/StartActivation.h"
#import "Services/Station.h"
#import "Services/Sync.h"
#import "Panels/SyncActivity/SyncActivity.h"
#import "Foundation/Strings.h"
#import "Tools/Uploads.h"
#import "Windowing/Console.h"
#import "Foundation/Observe.h"
#include "adif_spec.h"

#include <array>
#include <cstdlib>
#include <cstring>
#include <functional>
#include <initializer_list>
#include <string>
#include <vector>


#ifndef ADIFLINT_VERSION
#define ADIFLINT_VERSION "1.10.0"
#endif

static const char kPluginName[] = "ADIF Lint";
static const char kProjectUrl[] = "https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint";

using namespace pluginstate;

namespace pluginstate {

static FuncItem funcItem[kCmdCount];
static std::string gMenuNames[kCmdCount];    // as the host shows them
static const char *gMenuEnglish[kCmdCount];  // the same in English, the tables' keys

// A menu name in the language in use, cut on a character boundary to fit the host's buffer.
// AppKit shows a no-break space (U+00A0, before French colons) in a menu title as a plain
// space, so the name is kept the same way: our items are found in the menu by their names.
static std::string menuNameText(std::string name) {
    for (size_t at; (at = name.find("\xC2\xA0")) != std::string::npos;) name.replace(at, 2, " ");
    if (name.size() > NPP_MENU_ITEM_SIZE - 1) {
        size_t n = NPP_MENU_ITEM_SIZE - 1;
        while (n > 0 && ((unsigned char)name[n] & 0xC0) == 0x80) --n;  // not inside a UTF-8 character
        name.resize(n);
    }
    return name;
}
static std::string menuName(const char *english) { return menuNameText(adif::i18n::tr(english)); }

static const int kDwellMs = 500;

PluginState g;
static std::string gPendingOpen;  // a file asked to open; New QSO opens on it when it becomes active

void setCheck(int item, bool on) { adifhost::app(NPPM_SETMENUITEMCHECK, (uintptr_t)funcItem[item]._cmdID, on); }

static void cmdSettings() { openSettings(-1); }

// ── Commands: settings and about ────────────────────────────────────────────

void setCheckAdx(bool on) {
    adifhost::options().checkAdx = on;
    adifhost::saveSettings();
    schedule(0.05);
    refreshSettingsOptions();
}

void setCheckLogOnOpen(bool on) {
    adifhost::options().checkLogOnOpen = on;
    adifhost::saveSettings();
    refreshSettingsOptions();
}

void setAutoValidate(bool on) {
    adifhost::options().autoValidate = on;
    setCheck(kCmdAutoValidate, on);
    adifhost::saveSettings();
    schedule(0.05);
    refreshSettingsOptions();
}

static void cmdToggleAutoValidate() { setAutoValidate(!adifhost::options().autoValidate); }

static std::string menuSectionName(NSString *identifier) {
    if ([identifier isEqualToString:@"org.nextpad.adiflint.section.operating"]) return menuNameText(tr("Logging & Operating"));
    if ([identifier isEqualToString:@"org.nextpad.adiflint.section.map"]) return menuNameText(tr("Map & Spots"));
    if ([identifier isEqualToString:@"org.nextpad.adiflint.section.validate"]) return menuNameText(tr("Validate & Repair"));
    if ([identifier isEqualToString:@"org.nextpad.adiflint.section.edit"]) return menuNameText(tr("Edit & Transform"));
    if ([identifier isEqualToString:@"org.nextpad.adiflint.section.organize"]) return menuNameText(tr("Organize & Manage Logs"));
    if ([identifier isEqualToString:@"org.nextpad.adiflint.section.explore"]) return menuNameText(tr("Explore & Analyze"));
    if ([identifier isEqualToString:@"org.nextpad.adiflint.section.integrations"]) return menuNameText(tr("QSL & Integrations"));
    if ([identifier isEqualToString:@"org.nextpad.adiflint.section.preferences"]) return menuNameText(tr("Preferences & Appearance"));
    if ([identifier isEqualToString:@"org.nextpad.adiflint.section.help"]) return menuNameText(tr("Help & About"));
    return {};
}

// The language changed: our items in the Plugins menu take their new names. The host builds
// the menu from the names it was given at start and has no message to rename one, so they are
// found in the app's menus: in the ADIF Lint menu and its submenus, by the names they have now.
static void retitleMenus() {
    console::retitleMenu();
    std::function<void(NSMenu *, bool)> walk = [&](NSMenu *menu, bool ours) {
        for (NSMenuItem *item in menu.itemArray) {
            if (ours)
                for (int i = 0; i < kCmdCount; ++i)
                    if (gMenuEnglish[i] && *gMenuEnglish[i] && [item.title isEqualToString:@(gMenuNames[i].c_str())]) {
                        gMenuNames[i] = menuName(gMenuEnglish[i]);
                        item.title = @(gMenuNames[i].c_str());
                        break;
                    }
            if (ours && item.identifier) {
                std::string title = menuSectionName(item.identifier);
                if (!title.empty()) {
                    item.title = @(title.c_str());
                    if (item.submenu) item.submenu.title = item.title;
                }
                if ([item.identifier isEqualToString:@"org.nextpad.adiflint.menu.reformat"]) {
                    item.title = @(menuNameText(tr("Reformat Log")).c_str());
                    item.submenu.title = item.title;
                }
            }
            if (item.submenu) walk(item.submenu, ours || [item.title isEqualToString:@(kPluginName)]);
        }
    };
    if (NSApp.mainMenu) walk(NSApp.mainMenu, false);
}

static NSMenu *findPluginMenu(NSMenu *root) {
    for (NSMenuItem *item in root.itemArray) {
        if ([item.title isEqualToString:@(kPluginName)] && item.submenu) return item.submenu;
        if (item.submenu)
            if (NSMenu *found = findPluginMenu(item.submenu)) return found;
    }
    return nil;
}

static void installPluginMenuStructure() {
    NSMenu *pluginMenu = NSApp.mainMenu ? findPluginMenu(NSApp.mainMenu) : nil;
    if (!pluginMenu) {
        NSLog(@"ADIF Lint could not find its host menu to install the menu sections.");
        return;
    }

    std::array<NSMenuItem *, kCmdCount> commands{};
    NSMutableArray<NSMenuItem *> *otherItems = [NSMutableArray array];
    std::function<void(NSMenu *)> collect = [&](NSMenu *menu) {
        for (NSMenuItem *item in menu.itemArray) {
            bool found = false;
            for (int i = 0; i < kCmdCount; ++i) {
                if (gMenuEnglish[i] && *gMenuEnglish[i] && [item.title isEqualToString:@(gMenuNames[i].c_str())]) {
                    commands[i] = item;
                    found = true;
                    break;
                }
            }
            if (!found && item.submenu)
                collect(item.submenu);
            else if (!found && !item.isSeparatorItem && item.title.length && !item.identifier)
                [otherItems addObject:item];
        }
    };
    collect(pluginMenu);
    for (int i = 0; i < kCmdCount; ++i) {
        if (gMenuEnglish[i] && *gMenuEnglish[i] && !commands[i]) {
            NSLog(@"ADIF Lint could not find menu command %@.", @(gMenuNames[i].c_str()));
            return;
        }
    }

    [pluginMenu removeAllItems];
    auto addSection = [&](NSString *identifier, bool first = false) {
        if (!first) [pluginMenu addItem:NSMenuItem.separatorItem];
        NSMenuItem *heading = [[NSMenuItem alloc] initWithTitle:@(menuSectionName(identifier).c_str()) action:nil keyEquivalent:@""];
        heading.identifier = identifier;
        heading.enabled = NO;
        [pluginMenu addItem:heading];
    };
    auto add = [&](int command) { [pluginMenu addItem:commands[command]]; };
    auto addSubmenuSection = [&](NSString *identifier, std::initializer_list<int> items) {
        NSMenuItem *section = [[NSMenuItem alloc] initWithTitle:@(menuSectionName(identifier).c_str()) action:nil keyEquivalent:@""];
        section.identifier = identifier;
        section.submenu = [[NSMenu alloc] initWithTitle:section.title];
        for (int command : items) [section.submenu addItem:commands[command]];
        [pluginMenu addItem:section];
        return section;
    };

    // Operating: a way of logging (the layout, an activation, a contest), and the layout's options.
    addSection(@"org.nextpad.adiflint.section.operating", true);
    add(kCmdStartLogging);
    add(kCmdStartActivation);
    add(kCmdStartContest);
    // New QSO opens with Start Logging and from its toolbar button, so the menu doesn't list it. It stays in the menu,
    // hidden, so the toolbar button and any shortcut set for it in Nextpad++ keep reaching it.
    commands[kCmdNewQso].hidden = YES;
    if (@available(macOS 13.0, *)) commands[kCmdNewQso].allowsKeyEquivalentWhenHidden = YES;
    add(kCmdNewQso);
    [pluginMenu addItem:console::optionsMenuItem()];
    [pluginMenu addItem:panels::menuItem()];  // Show or Hide each panel

    // Seeing what is out there: the log on the Map, who is on the air now, and the spots to hunt.
    addSection(@"org.nextpad.adiflint.section.map");
    add(kCmdMap);
    add(kCmdLiveMap);
    add(kCmdSpots);

    addSection(@"org.nextpad.adiflint.section.validate");
    add(kCmdCheckLog);
    add(kCmdNextProblem);
    add(kCmdPreviousProblem);
    add(kCmdFixLengths);

    // Changes to the log's data or layout, apart from checking and repairing it.
    [pluginMenu addItem:NSMenuItem.separatorItem];
    NSMenuItem *edit = addSubmenuSection(@"org.nextpad.adiflint.section.edit", {kCmdBulkEdit, kCmdTimeShift});
    [edit.submenu addItem:NSMenuItem.separatorItem];
    NSMenuItem *reformat = [[NSMenuItem alloc] initWithTitle:@(menuNameText(tr("Reformat Log")).c_str()) action:nil keyEquivalent:@""];
    reformat.identifier = @"org.nextpad.adiflint.menu.reformat";
    reformat.submenu = [[NSMenu alloc] initWithTitle:reformat.title];
    [reformat.submenu addItem:commands[kCmdReformatRecords]];
    [reformat.submenu addItem:commands[kCmdReformatFields]];
    [edit.submenu addItem:reformat];

    addSubmenuSection(@"org.nextpad.adiflint.section.organize", {kCmdOpenLog, kCmdSaveLogAs, kCmdOrganize, kCmdDupes, kCmdMerge, kCmdImport, kCmdExport});

    addSubmenuSection(@"org.nextpad.adiflint.section.explore",
                      {kCmdLogTable, kCmdSummary, kCmdWorkedBefore, kCmdTracker});

    addSubmenuSection(@"org.nextpad.adiflint.section.integrations", {kCmdUpload, kCmdAwards, kCmdEnrich, kCmdMonitor});

    // Record Panel, Check ADI Files While Typing, Offline Mode and Night Mode are switches in Settings (Editor, Preferences):
    // their commands stay (Nextpad++'s Shortcut Mapper can bind them) but have no place in the menu.

    addSection(@"org.nextpad.adiflint.section.help");
    add(kCmdSettings);  // above About, as in a Mac app's own menu
    add(kCmdAbout);
    for (NSMenuItem *item in otherItems) [pluginMenu addItem:item];

    // The commands in the menu, in its order, for Keyboard Shortcuts: the ones kept there go on those without one.
    std::vector<shortcuts::Command> placed;
    std::function<void(NSMenu *)> walk = [&](NSMenu *menu) {
        for (NSMenuItem *item in menu.itemArray) {
            if (item.submenu) walk(item.submenu);
            for (int i = 0; i < kCmdCount; ++i)
                if (commands[i] == item && gMenuEnglish[i] && *gMenuEnglish[i]) placed.push_back({gMenuEnglish[i], item});
        }
    };
    walk(pluginMenu);
    shortcuts::setCommands(std::move(placed));
}

// Open Log... and Save Log As...: Nextpad++'s own Open and Save dialogs can't be told about log files (its plugin interface,
// NppPluginInterfaceMac.h, has no message for their file types or default extension), so ADIF Lint has its own. Open
// lists the formats hams' loggers use (ADIF .adi and .adif, ADX, Cabrillo .cbr and .log, EDI, CSV); Save writes ADIF,
// .adi unless another of ADIF's is chosen. The files open, and save, in Nextpad++ as any other (NPPM_DOOPEN,
// NPPM_SAVECURRENTFILEAS).
static NSArray<UTType *> *logTypes(NSArray<NSString *> *extensions) {
    NSMutableArray<UTType *> *types = [NSMutableArray array];
    for (NSString *ext in extensions)
        if (UTType *t = [UTType typeWithFilenameExtension:ext]) [types addObject:t];
    return types;
}

static void cmdOpenLog() {
    std::vector<std::string> files;
    if (const char *test = getenv("ADIFLINT_TEST_OPEN_LOG")) files.push_back(test);
    else {
        NSOpenPanel *p = [NSOpenPanel openPanel];
        p.message = T(@"Open a log: ADIF (.adi, .adif), ADX, Cabrillo (.cbr, .log), EDI or CSV");
        p.allowedContentTypes = logTypes(@[ @"adi", @"adif", @"adx", @"cbr", @"log", @"edi", @"csv" ]);
        p.allowsMultipleSelection = YES;
        p.canChooseDirectories = NO;
        if ([p runModal] != NSModalResponseOK) return;
        for (NSURL *u in p.URLs) files.push_back(ADIFStd(u.path));
    }
    for (const std::string &f : files) adifhost::openFile(f, false);
}

static void cmdSaveLogAs() {
    std::string file;
    std::string now = adifhost::path();
    if (const char *test = getenv("ADIFLINT_TEST_SAVE_LOG")) file = test;
    else {
        NSSavePanel *p = [NSSavePanel savePanel];
        p.message = T(@"Save the log as ADIF");
        p.allowedContentTypes = logTypes(@[ @"adi", @"adif", @"adx" ]);  // the first is the one a new name takes
        NSString *name = now.empty() ? T(@"Log") : ADIFString(now).lastPathComponent.stringByDeletingPathExtension;
        p.nameFieldStringValue = [name stringByAppendingPathExtension:@"adi"];
        if (!now.empty()) p.directoryURL = [NSURL fileURLWithPath:ADIFString(now).stringByDeletingLastPathComponent];
        if ([p runModal] != NSModalResponseOK || !p.URL) return;
        file = ADIFStd(p.URL.path);
    }
    if (!file.empty() && !adifhost::app(NPPM_SAVECURRENTFILEAS, 0, (intptr_t)file.c_str()) && !getenv("ADIFLINT_TEST_SAVE_LOG")) {
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = T(@"Nextpad++ didn't save the log there.");
        alert.informativeText = T(@"Use File, Save As in Nextpad++ instead.");
        [alert runModal];
    }
}

// Offline Mode (the menu item and Settings): the tick and the Settings box follow the setting.
static void cmdToggleOffline() { ADIFSetOffline(!ADIFOffline()); }

// Settings → Map Detail: the regions to choose from, and the ones downloaded.
void refreshMapDetail() {
    if (!g.settings) return;
    std::array<double, 4> box{};
    NSMutableArray *choices = [NSMutableArray array], *levels = [NSMutableArray array], *have = [NSMutableArray array];
    for (const mapdetail::Choice &c : mapdetail::choices(map::shownArea(&box))) [choices addObject:@[ @(c.id.c_str()), @(c.name.c_str()) ]];
    for (const mapdetail::Level &l : mapdetail::levels())
        [levels addObject:@[ @(l.zoom), @(tr(l.title).c_str()), @(tr(l.word).c_str()), @(tr(l.what).c_str()) ]];
    for (const mapdetail::Region &r : mapdetail::regions()) {
        const mapdetail::Level *level = mapdetail::levelAt(r.maxZoom);
        NSString *summary = level ? TF(@"{level}: {name}", @{@"level" : @(tr(level->word).c_str()), @"name" : @(tr(level->name).c_str())}) : @"";
        NSString *size = [NSByteCountFormatter stringFromByteCount:(long long)r.bytes countStyle:NSByteCountFormatterCountStyleFile];
        NSBezierPath *outline = mapdetail::outlinePath(r);
        [have addObject:@[ @(r.path.c_str()), @(r.name.c_str()), summary, size, outline ?: [NSNull null] ]];
    }
    [g.settings setMapDetailChoices:choices levels:levels installed:have];
}
static void cmdStartLogging() {
    if (console::openLogging()) map::showForLogging();
}

// Start Contest...: as Start Activation, the logging layout first, then the contest's setup.
static void cmdStartContest() {
    console::openContest();
    contest::cmdContest();
}

static void cmdToggleNight() { ADIFSetNightMode(!ADIFNightMode()); }

static void offlineChanged() {
    setCheck(kCmdOffline, ADIFOffline());
    [g.settings setOffline:ADIFOffline()];
}

void setColour(bool on) {
    adifhost::options().colour = on;
    adifhost::saveSettings();
    try {
        NppHandle h = adifhost::scintilla();
        if (!adifhost::options().colour) clearColours(h);
        else if (isAdifBuffer(adifhost::buffer())) {
            freshLint(h);
            styleIndicators(h);
            paintColours(h);
        }
    } catch (...) {
    }
}

void setAutocomplete(bool on) {
    adifhost::options().autocomplete = on;
    adifhost::saveSettings();
    endList();
    g.pending.active = false;
}

void setCountCharacters(bool on) {
    adifhost::options().countCharacters = on;
    adifhost::saveSettings();
    if (isAdifBuffer(adifhost::buffer())) {
        try {
            validateNow(adifhost::scintilla(), true);
        } catch (...) {
        }
    }
}

static void cmdAbout() {
    if (getenv("ADIFLINT_TEST_LANG_REPORT")) return;  // the language report opens every command; About is a modal alert nothing would close
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = [NSString stringWithFormat:T(@"ADIF Lint %s"), ADIFLINT_VERSION];
    alert.informativeText = [NSString
        stringWithFormat:
            T(@"Checks and edits ADIF %s (%s) .adi amateur-radio logs: problems marked as you type (red error, "
            @"orange warning, blue note; hover to read), Check Log with repairs, Fix Lengths, syntax colouring, Reformat, "
            @"autocomplete and "
            @"the Record Panel.\n\n"
            @"Logging and log tools: New QSO with callsign lookup and POTA/WWFF spots; a Log Table that edits like "
            @"a spreadsheet; Summary, Activation Tracker and export for POTA, WWFF and SOTA; Worked Before; Bulk Edit "
            @"and Time Shift; sorting, duplicates, merge, CSV and Cabrillo. Every change is one undo step.\n\n"
            @"Online services: import your QSOs and confirmations from LoTW, QRZ.com Logbook and eQSL; enrich from "
            @"QRZ.com, HamQTH or offline country data; upload to QRZ.com Logbook, LoTW (TQSL), Club Log and eQSL, sent "
            @"only when you press Upload. Accounts stay in your macOS Keychain.\n\n"
            @"Free software under the GNU GPL v3. Country data by Jim Reisert AD1C (MIT licence)."),
            adif::specVersion(), adif::specDate()];
    [alert addButtonWithTitle:@"OK"];
    [alert addButtonWithTitle:T(@"Project Page")];
    [alert addButtonWithTitle:T(@"ADIF Specification")];
    NSModalResponse r = [alert runModal];
    NSString *url = r == NSAlertSecondButtonReturn  ? @(kProjectUrl)
                    : r == NSAlertThirdButtonReturn ? @"https://www.adif.org/317/ADIF_317.htm"
                                                    : nil;
    if (url) ADIFOpenURL(url);
}

// ── Content reaching other content ──────────────────────────────────────────

// The Log Table, the log tools' windows and Activations & Spots follow the active document a quarter of a second after it last
// changed or another became active, in one pass, in the order they always have (from logtools::documentChanged).
static void followDocumentSoon() {
    static int64_t token = 0;
    int64_t mine = ++token;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (mine != token) return;
        logtable::documentChanged();
        logtools::documentChanged();
        activationsspots::documentChanged();
        logtools::documentChangedLast();
    });
}

// How one module reaches another (content doesn't import content): what it posts, and the handlers a lower layer calls,
// each turned into the calls it means, at once and in this order. Set up first in setInfo, before anything can open,
// arrange or post.
static void routeContentEvents() {
    static bool routed = false;
    if (routed) return;
    routed = true;
    // The Map's calls the console makes (it names no panel).
    console::setApplyPanesHandler(^{ map::applyPanes(); });
    console::setListSuppressedHandler(^(bool on) { map::setListSuppressed(on); });
    // Bulk Edit's "Records selected in the Log Table".
    logtools::setTableSelectionHandler(^bool(std::vector<int> *groups) { return logtable::selection(groups); });
    // The active document was checked again, or another became active.
    ui::observe(ADIFDocumentChangedNotification, nil, nil, ^(NSNotification *note) {
        followDocumentSoon();
        uploads::documentChanged();
        imports::documentChanged();
        checklog::documentChanged();
        awards::documentChanged();
        if (![note.userInfo[ADIFDocumentIsAdiKey] boolValue]) return;  // an ADX buffer, or not a log: none of the ADI tools look at it
        contest::documentChanged();
        labels::documentChanged();
        map::documentChanged();
    });
    // Settings downloaded POTA's park list or IOTA's groups: the Map follows, open or not.
    ui::observe(ADIFPotaParksChangedNotification, nil, nil, ^(NSNotification *) { map::parkListChanged(); });
    ui::observe(ADIFIotaGroupsChangedNotification, nil, nil, ^(NSNotification *) { map::iotaGroupsChanged(); });
    mapdetail::setShownAreaHandler(^(std::array<double, 4> *box) { return map::shownArea(box); });
    // What the other panels ask of the Map's spots (Operating Aids, New QSO, the Static Map).
    opportunities::setCalls({map::chaseLines, map::nextOpportunity, map::spotInfoFor, map::spotPlaceFor, map::stationHome});
    // New QSO logged a QSO.
    ui::observe(ADIFQsoLoggedNotification, nil, nil, ^(NSNotification *note) {
        for (NSString *call in note.userInfo[ADIFQsoLoggedCallsKey])  // Chasing: on to the next opportunity
            map::qsoLogged(ADIFStd(call));
        if (console::active()) {  // the new QSO chosen on the Map and in the Log Table
            map::showRecord([note.userInfo[ADIFQsoLoggedRecordKey] intValue]);
            logtable::showRecord([note.userInfo[ADIFQsoLoggedStartKey] unsignedLongValue]);
        }
    });
    // A script shown or hidden from Operating Aids: Edit Scripts' list follows.
    aidscripts::setShownChangedHandler(^{ scriptsui::shownChanged(); });
}

}  // namespace pluginstate

namespace adifhost {

void openUploads() { uploads::cmdQslSync(); }
void openContest() { contest::cmdContest(); }
void openEditScripts() { scriptsui::cmdEditScripts(); }
void openBulkEdit(bool shift, bool fromTable) { logtools::openBulkEdit(shift, fromTable); }
void openOrganize(bool seeded, const std::vector<adif::SortKey> &seedKeys, const std::vector<std::string> &seedFields) {
    logtools::openOrganize(seeded, seedKeys, seedFields);
}

// What PluginHost.h's calls reach in the editor, Settings and New QSO: their owners' own functions.
const adif::LintResult &lint(NppHandle h) { return freshLint(h); }
const adif::LintResult &lintNow(NppHandle h) { return pluginstate::lintNow(h); }
void chooseAdifVersion(const std::string &choice) {
    if (choice == setting("adifVersion")) return;
    setSetting("adifVersion", choice);
    applySpecVersion();
    g.lastLength = -1;  // checked against another version: check again
    [g.settings setAdifVersion:ADIFString(choice)];
    if (isAdifBuffer(buffer()) || isAdxBuffer(buffer())) {
        try {
            validateNow(scintilla(), true);
        } catch (...) {
        }
    }
}
void specTablesChanged() {
    applySpecVersion();
    g.lastLength = -1;  // checked against the tables as they are now
    [g.settings refreshAdifVersions];
    if (isAdifBuffer(buffer()) || isAdxBuffer(buffer())) {
        try {
            validateNow(scintilla(), true);
        } catch (...) {
        }
    }
}
void validate(NppHandle h) {
    g.manualBuffers.insert(buffer());
    validateNow(h, options().autoValidate);
}
void treatAsAdif() { g.manualBuffers.insert(buffer()); }
const adif::LintResult &apply(NppHandle h, const std::vector<adif::TextEdit> &edits) {
    pluginstate::applyEdits(h, edits);
    g.manualBuffers.insert(buffer());
    return validateNow(h, options().autoValidate);
}
void applyEdits(NppHandle h, const std::vector<adif::TextEdit> &edits) { pluginstate::applyEdits(h, edits); }
void recheck(NppHandle h) { validateNow(h, options().autoValidate); }
void fixLengths() { cmdFixLengths(); }
void openSettings(long source) { ::openSettings((NSInteger)source); }
void openAccount(const std::string &integration) {
    [settingsWindow() makeKeyAndOrderFront:nil];
    [g.settings showIntegration:ADIFString(integration)];
}
void openProfiles(const std::string &profile, bool facts) {
    [settingsWindow() makeKeyAndOrderFront:nil];
    [g.settings showProfile:ADIFString(profile) facts:facts];
}

bool openFile(const std::string &file, bool newQso) {
    if (newQso) gPendingOpen = file;
    if (app(NPPM_DOOPEN, 0, (intptr_t)file.c_str())) return true;
    gPendingOpen.clear();
    return false;
}

void openNewQso() { cmdNewQso(); }
bool newQsoShown() { return qsoVisible(); }
void toggleNewQso() { pluginstate::toggleNewQso(); }
void stationChanged() { pluginstate::stationChanged(); }

}  // namespace adifhost

// ── Plugin exports ──────────────────────────────────────────────────────────

static void setItem(int i, const char *name, PFUNCPLUGINCMD fn, bool checked = false) {
    gMenuEnglish[i] = name;
    gMenuNames[i] = *name ? menuName(name) : "";
    std::strncpy(funcItem[i]._itemName, gMenuNames[i].c_str(), NPP_MENU_ITEM_SIZE - 1);
    funcItem[i]._pFunc = fn;
    funcItem[i]._init2Check = checked;
    funcItem[i]._pShKey = nullptr;  // the host ignores plugin default shortcuts
}

extern "C" NPP_EXPORT void setInfo(NppData data) {
    nppData = data;
    routeContentEvents();
    std::memset(funcItem, 0, sizeof funcItem);
    adifhost::loadSettings();
    ADIFLoadLanguage();
    setItem(kCmdNewQso, "New QSO...", cmdNewQso);
    setItem(kCmdSpots, "Spots & Hunting...", activationsspots::open);
    setItem(kCmdStartActivation, "Start Activation...", startactivation::cmdStartActivation);
    setItem(kCmdStartLogging, "Start Logging", cmdStartLogging, false);
    setItem(kSepValidate, "", nullptr);
    setItem(kCmdCheckLog, "Check Log...", checklog::cmdCheckLog);
    setItem(kCmdNextProblem, "Next Problem", cmdNextProblem);
    setItem(kCmdPreviousProblem, "Previous Problem", cmdPreviousProblem);
    setItem(kCmdFixLengths, "Fix Field Lengths", cmdFixLengths);
    setItem(kCmdBulkEdit, "Bulk Edit...", logtools::cmdBulkEdit);
    setItem(kCmdTimeShift, "Shift QSO Times...", logtools::cmdTimeShift);
    setItem(kSepManage, "", nullptr);
    setItem(kCmdOrganize, "Sort & Organize...", logtools::cmdOrganize);
    setItem(kCmdDupes, "Remove Duplicates...", logtools::cmdRemoveDuplicates);
    setItem(kCmdMerge, "Compare and Merge Logs...", logtools::cmdCompareLogs);
    setItem(kCmdImport, "Import...", families::cmdImport);
    setItem(kCmdExport, "Export...", families::cmdExport);
    setItem(kCmdReformatRecords, "Reformat: One Record per Line", cmdReformatRecords);
    setItem(kCmdReformatFields, "Reformat: One Field per Line", cmdReformatFields);
    setItem(kSepExplore, "", nullptr);
    setItem(kCmdLogTable, "Log Table...", logtable::open);
    setItem(kCmdSummary, "Log Summary...", logtools::cmdSummary);
    setItem(kCmdWorkedBefore, "Worked Before...", logtools::cmdWorkedBefore);
    setItem(kCmdMap, "Map & Explorer...", map::cmdMap);
    setItem(kCmdTracker, "Activation Tracker...", logtools::cmdActivationTracker);
    setItem(kSepIntegrations, "", nullptr);
    setItem(kCmdUpload, "Uploads & Confirmations...", uploads::cmdQslSync);
    setItem(kCmdEnrich, "Enrich Log...", cmdEnrich);
    setItem(kCmdMonitor, "Sync Activity...", syncactivity::cmdMonitor);
    setItem(kSepPreferences, "", nullptr);
    setItem(kCmdSettings, "Settings...", cmdSettings);
    setItem(kCmdRecordPanel, "Record Panel", cmdRecordPanel, adifhost::options().panelWanted);
    setItem(kCmdAutoValidate, "Check ADI Files While Typing", cmdToggleAutoValidate, adifhost::options().autoValidate);
    setItem(kCmdOffline, "Offline Mode", cmdToggleOffline, ADIFOffline());
    setItem(kCmdNight, "Night Mode", cmdToggleNight, ADIFNightMode());
    setItem(kSepHelp, "", nullptr);
    setItem(kCmdAbout, "About ADIF Lint...", cmdAbout);
    setItem(kCmdLiveMap, "Live Map...", map::cmdLiveMap);
    setItem(kCmdStartContest, "Start Contest...", cmdStartContest);
    setItem(kCmdAwards, "Awards...", awards::cmdAwards);
    setItem(kCmdOpenLog, "Open Log...", cmdOpenLog);
    setItem(kCmdSaveLogAs, "Save Log As...", cmdSaveLogAs);
}

extern "C" NPP_EXPORT const char *getName() { return kPluginName; }

extern "C" NPP_EXPORT FuncItem *getFuncsArray(int *nbF) {
    *nbF = kCmdCount;
    return funcItem;
}

extern "C" NPP_EXPORT void beNotified(SCNotification *n) {
    if (!n) return;
    try {
        switch (n->nmhdr.code) {
            case NPPN_READY: {
                int start = 0;
                if (adifhost::app(NPPM_ALLOCATEINDICATOR, kIndCount, (intptr_t)&start)) g.indicatorBase = start;
                adifhost::loadSettings();  // in case the config dir was not ready during setInfo
                setCheck(kCmdAutoValidate, adifhost::options().autoValidate);
                setCheck(kCmdRecordPanel, adifhost::options().panelWanted);
                setCheck(kCmdOffline, ADIFOffline());
                setCheck(kCmdNight, ADIFNightMode());
                installPluginMenuStructure();
                static id languageObservers[2];
                if (!languageObservers[0]) {
                    // Nextpad++ posts this when its language changes (Settings → Preferences).
                    languageObservers[0] = ui::observe(@"NPPLocalizationChanged", nil, nil, ^(NSNotification *) {
                        ADIFLoadLanguage();
                        [g.settings setLanguage:ADIFString(adifhost::setting("uiLanguage"))];
                        shortcuts::restore();  // the menus may be new
                    });
                    languageObservers[1] = ui::observe(ADIFLanguageChangedNotification, nil, nil, ^(NSNotification *) {
                        retitleMenus();
                        // The problems are worded in the language
                        // they were found in: find them again.
                        g.lastLength = -1;
                        runScheduled();
                    });
                }
                static id detailObserver;
                if (!detailObserver)
                    detailObserver = ui::observe(ADIFMapDetailChangedNotification, nil, nil, ^(NSNotification *) {
                        map::detailChanged();
                        refreshMapDetail();
                    });
                static id offlineObserver;
                if (!offlineObserver)
                    offlineObserver = ui::observe(ADIFOfflineChangedNotification, nil, nil, ^(NSNotification *) { offlineChanged(); });
                static id nightObserver;
                if (!nightObserver)
                    nightObserver = ui::observe(ADIFNightModeChangedNotification, nil, nil,
                                                ^(NSNotification *) { setCheck(kCmdNight, ADIFNightMode()); });
                for (NppHandle h : {nppData._scintillaMainHandle, nppData._scintillaSecondHandle}) {
                    adifhost::sci(h, SCI_SETMOUSEDWELLTIME, kDwellMs);
                    styleIndicators(h);
                }
                adifhost::setReady(true);
                logsfolder::setIndexListener(^{
                    if (qsoVisible()) scheduleQsoCheck();
                });
                activationsspots::setSpotHandler(^(const std::vector<std::pair<std::string, std::string>> &fields) { useSpot(fields); });
                map::setSpotHandler(^(const std::vector<std::pair<std::string, std::string>> &fields) { useSpot(fields); });
                if (adifhost::options().panelWanted) showPanel(true);
                schedule(0.1);
                dispatch_async(dispatch_get_main_queue(), ^{ capture::startIfWanted(); });
                ui::observeOnMain(ADIFRadioChangedNotification, nil, nil, ^(NSNotification *) { followRadio(); });
                dispatch_async(dispatch_get_main_queue(), ^{ radio::startIfWanted(); });
                dispatch_async(dispatch_get_main_queue(), ^{ localdb::startIfWanted(); });
                dispatch_async(dispatch_get_main_queue(), ^{ syncengine::startIfWanted(); });  // after the database
                dispatch_async(dispatch_get_main_queue(), ^{ adifupdates::startIfWanted(); });  // a newer ADIF version, kept or looked for
                station::applyDefaultProfile();  // the default profile is the one in use at first
                ADIFNightStart();
                // First run: a welcome in Settings, asking for the station (never during the tests'
                // offline runs unless they ask for it).
                if (adifhost::options().firstRun && (!ADIFLookupFakeMode() || getenv("ADIFLINT_TEST_WELCOME"))) {
                    adifhost::options().firstRun = false;
                    adifhost::setSetting("firstRunDone", "1");
                    dispatch_async(dispatch_get_main_queue(), ^{
                        openSettings(-1);
                        [g.settings showWelcome];
                    });
                }
                break;
            }
            case NPPN_TBMODIFICATION:
                // Toolbar buttons: <hint>.png and <hint>_dark.png in the plugin folder.
                adifhost::app(NPPM_ADDTOOLBARICON_FORDARKMODE, (uintptr_t)funcItem[kCmdNewQso]._cmdID, (intptr_t) "toolbar-newqso.png");
                adifhost::app(NPPM_ADDTOOLBARICON_FORDARKMODE, (uintptr_t)funcItem[kCmdLogTable]._cmdID, (intptr_t) "toolbar-table.png");
                adifhost::app(NPPM_ADDTOOLBARICON_FORDARKMODE, (uintptr_t)funcItem[kCmdCheckLog]._cmdID, (intptr_t) "toolbar-check.png");
                adifhost::app(NPPM_ADDTOOLBARICON_FORDARKMODE, (uintptr_t)funcItem[kCmdSpots]._cmdID, (intptr_t) "toolbar-spots.png");
                break;
            case NPPN_SHUTDOWN:
                adifhost::setReady(false);
                capture::shutdown();
                syncengine::shutdown();
                radio::shutdown();
                localdb::shutdown();
                if (g.panelHandle) adifhost::app(NPPM_DMM_UNREGISTERPANEL, (uintptr_t)g.panelHandle);
                g.panelHandle = 0;
                break;
            case NPPN_BUFFERACTIVATED:
            case NPPN_FILESAVED:  // a document saved as .adi starts being checked
                endList();
                g.pending.active = false;
                schedule(0.05);
                if (qsoVisible()) {
                    refreshQsoTarget();
                    scheduleQsoCheck();
                }
                // A file opened for an activation: New QSO opens on it.
                if (!gPendingOpen.empty() && adifhost::path() == gPendingOpen) {
                    gPendingOpen.clear();
                    cmdNewQso();
                }
                if (enrichVisible() && !g.enrich.running) [g.enrich.panel setTarget:adifhost::documentName()];
                followDocumentSoon();
                uploads::documentChanged();
                imports::documentChanged();
                checklog::documentChanged();
                awards::documentChanged();
                capture::documentActivated();
                // A file's first activation is its opening: Check Log opens for an ADI file, when Settings asks for it.
                if (n->nmhdr.code == NPPN_BUFFERACTIVATED && g.openedBuffers.insert(adifhost::buffer()).second && adifhost::ready() &&
                    adifhost::options().checkLogOnOpen && adifhost::isAdiPath(adifhost::path()))
                    checklog::cmdCheckLog();
                break;
            case NPPN_FILECLOSED:  // the buffer's id may be reused by a later file, which must count as opened again
                g.openedBuffers.erase((intptr_t)n->nmhdr.idFrom);
                break;
            case NPPN_DARKMODECHANGED:
                for (NppHandle h : {nppData._scintillaMainHandle, nppData._scintillaSecondHandle}) styleIndicators(h);
                break;
            case SCN_MODIFIED:
                if (adifhost::ready() && (n->modificationType & (SC_MOD_INSERTTEXT | SC_MOD_DELETETEXT))) {
                    adifhost::countEdit();
                    noteEdit(n);
                    schedule(0.4);
                }
                break;
            case SCN_UPDATEUI:
                if (!adifhost::ready()) break;
                if (n->updated & SC_UPDATE_V_SCROLL) schedulePaint();
                if (n->updated & SC_UPDATE_SELECTION) {
                    schedulePanelRefresh();
                    checkPendingLeft();
                }
                break;
            case SCN_CHARADDED:
                if (adifhost::ready()) onCharAdded(n->ch);
                break;
            case SCN_AUTOCSELECTION:
                onListSelection(n->text, n->position);
                break;
            case SCN_AUTOCCANCELLED:
                onListCancelled();
                break;
            case SCN_DWELLSTART:
                onDwellStart(n->position);
                break;
            case SCN_DWELLEND:
                onDwellEnd();
                break;
            default:
                break;
        }
    } catch (...) {
    }
}

extern "C" NPP_EXPORT intptr_t messageProc(uint32_t, uintptr_t, intptr_t) { return TRUE; }
