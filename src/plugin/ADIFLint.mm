// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The shell of ADIF Lint, a Nextpad++ (macOS) plugin for ADIF logs: the plugin's exports (setInfo, getName, getFuncsArray,
// beNotified, messageProc), its menu and commands, the adifhost:: calls that reach content, each forwarding to its owner, and how one
// module reaches another (routeContentEvents). Every other part keeps its own state: the ADIF logic in src/core (C++17, tested on its
// own), the editor in Editor/, the panels in Panels/ (their table in PanelTable.mm), Settings in Settings/, the task windows and log
// tools in Tools/, the network, the Keychain and the other models in Services/.
//
// Identifiers: the commands are Nextpad++'s, each one's shortcut kept under its English title (Services/Shortcuts.h): never renamed;
//              the menu's sections org.nextpad.adiflint.section.*, its submenus org.nextpad.adiflint.menu.reformat, .menu.map
//              and .menu.logbook.
// See:         CONTRIBUTING.md, "Project layout"; docs/design/WINDOWING_ARCHITECTURE.md, 10.3 "Layers".

// What this relies on from Nextpad++ (Nextpad++ 1.1.2, NppPluginInterfaceMac.h, the plugin porting playbook in
// nextpad-plus-plus/nppPluginList, and the host's source):
//   - Plugins cannot supply a lexer, so colours are INDIC_TEXTFORE indicators, painted for the lines on screen (and a screen
//     either side) only.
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
//   - NPPM_DMM_REGISTERPANEL puts an NSView in Nextpad++'s docking manager (host 1.0.3 and later); on an older host the Record
//     Panel is a window of its own.
//   - The host builds its Plugins menu from the names given at setInfo and has no message to rename an item, so a language change
//     renames the plugin's items in the app's menus (retitleMenus).
#include "NppPluginInterfaceMac.h"
#include "Scintilla.h"

#import <Cocoa/Cocoa.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#import "Panels/Spots/ActivationsSpots.h"
#import "Services/AidScripts.h"
#import "Panels/Qso/AidsPanel.h"
#import "Tools/Awards.h"
#import "Services/Capture.h"
#import "Services/ChosenQso.h"
#import "Tools/CheckLog.h"
#import "Tools/Contest.h"
#import "UI/Controls.h"
#import "Services/CurrentQso.h"
#import "Editor/Editor.h"
#import "Tools/EnrichLog.h"
#import "Tools/Families.h"
#import "Tools/Imports.h"
#import "Services/Hunt.h"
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
#import "Panels/Qso/NewQso.h"
#import "Services/Opportunities.h"
#import "Panels/Qso/QsoPanel.h"
#import "UI/Night.h"
#import "Windowing/Panels.h"
#import "Foundation/PluginHost.h"
#import "Foundation/PluginHostInternal.h"
#import "Services/PotaParks.h"
#import "UI/Presenting.h"
#import "Services/Radio.h"
#import "Tools/Scripts.h"
#import "Settings/SettingsWindow.h"
#import "Services/Shortcuts.h"
#import "Services/SpecUpdate.h"
#import "Tools/StartActivation.h"
#import "Services/Station.h"
#import "Services/Sync.h"
#import "Panels/SyncActivity/SyncActivity.h"
#import "Foundation/Strings.h"
#import "Tools/TqslPassphrase.h"
#import "Tools/Uploads.h"
#import "Windowing/Console.h"
#import "Windowing/WindowFrames.h"
#import "Foundation/Observe.h"
#import "Foundation/SettingChanged.h"
#include "adif_layout.h"
#include "adif_spec.h"

#include <array>
#include <cstdlib>
#include <cstring>
#include <functional>
#include <initializer_list>
#include <set>
#include <string>
#include <vector>


#ifndef ADIFLINT_VERSION
#define ADIFLINT_VERSION "2.0.0"
#endif

static const char kPluginName[] = "ADIF Lint";

namespace adiflint {

#pragma mark - The commands

// The menu's commands by place.
enum {
    kCmdNewQso,
    kCmdSpots,
    kCmdStartActivation,
    kCmdStartLogging,
    kSepValidate,
    kCmdCheckLog,
    kCmdNextProblem,
    kCmdPreviousProblem,
    kCmdFixLengths,
    kCmdBulkEdit,
    kCmdTimeShift,
    kSepManage,
    kCmdOrganize,
    kCmdDupes,
    kCmdMerge,
    kCmdImport,
    kCmdExport,
    kCmdReformatRecords,
    kCmdReformatFields,
    kSepExplore,
    kCmdLogTable,
    kCmdSummary,
    kCmdWorkedBefore,
    kCmdMap,
    kCmdTracker,
    kSepIntegrations,
    kCmdUpload,
    kCmdEnrich,
    kCmdSyncActivity,
    kSepPreferences,
    kCmdRecordPanel,
    kCmdAutoValidate,
    kCmdOffline,
    kCmdNight,
    kSepHelp,
    kCmdSettings,
    kCmdAbout,
    kCmdLiveMap,  // from here, out of the menu's order: a new command goes last, so each before it keeps its place
    kCmdStartContest,
    kCmdAwards,
    kCmdOpenLog,
    kCmdSaveLogAs,
    kCmdMapView,  // the one window's views, in their order (adif_layout.h, kViews)
    kCmdConsoleView,
    kCmdLogView,
    kCmdActivationView,
    kCmdCount
};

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

static std::set<intptr_t> gOpenedBuffers;  // the buffers activated so far: a buffer's first activation is its opening
static std::string gPendingOpen;  // a file asked to open; New QSO opens on it when it becomes active

// The menu item's tick.
static void setCheck(int item, bool on) { adifhost::app(NPPM_SETMENUITEMCHECK, (uintptr_t)funcItem[item]._cmdID, on); }

static void cmdSettings() { settingswindow::openSettings(-1); }

#pragma mark - The switches of the editor

static void setCheckAdx(bool on) {
    settings::checkAdx.set(on);
    adifhost::saveSettings();
    editor::schedule(0.05);
    settingswindow::refreshSettingsOptions();
}

static void setCheckLogOnOpen(bool on) {
    settings::checkLogOnOpen.set(on);
    adifhost::saveSettings();
    settingswindow::refreshSettingsOptions();
}

static void setAutoValidate(bool on) {
    settings::autoValidate.set(on);
    setCheck(kCmdAutoValidate, on);
    adifhost::saveSettings();
    editor::schedule(0.05);
    settingswindow::refreshSettingsOptions();
}

static void cmdToggleAutoValidate() { setAutoValidate(!settings::autoValidate.get()); }

#pragma mark - The menu of the plugin

static std::string menuSectionName(NSString *identifier) {
    if ([identifier isEqualToString:@"org.nextpad.adiflint.section.views"]) return menuNameText(tr("Views"));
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
                if ([item.identifier isEqualToString:@"org.nextpad.adiflint.menu.logbook"]) {  // its items as it opens
                    item.title = @(menuNameText(tr("Chosen QSOs")).c_str());
                    item.submenu.title = item.title;
                }
                if ([item.identifier isEqualToString:@"org.nextpad.adiflint.menu.map"]) {  // its items as each opens
                    item.title = @(menuNameText(tr("Interactive Map")).c_str());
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
    // A section's heading (ui::menuHeading: a section header, in title case). It is no command: Nextpad++ binds a shortcut to a
    // command (its FuncItem, kept under its English title: Services/Shortcuts.h), and a heading has no action to bind or run.
    auto addSection = [&](NSString *identifier, bool first = false) {
        if (!first) [pluginMenu addItem:NSMenuItem.separatorItem];
        NSMenuItem *heading = ui::menuHeading(@(menuSectionName(identifier).c_str()));
        heading.identifier = identifier;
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

    // The one window's views, as its switcher has them, first (HIG Menus: what people use most).
    addSection(@"org.nextpad.adiflint.section.views", true);
    NSMutableArray<NSMenuItem *> *views = [NSMutableArray array];
    for (int c : {kCmdMapView, kCmdConsoleView, kCmdLogView, kCmdActivationView}) {
        add(c);
        [views addObject:commands[c]];
    }
    // The Logbook's rows' menu for the rows chosen in it, made as it opens: every item of a context menu in the menu bar too (HIG
    // Context menus: "make sure the commands are also available elsewhere").
    [pluginMenu addItem:logtable::chosenQsosMenuItem()];

    // Operating: a way of logging (the layout, an activation, a contest), and the layout's options.
    addSection(@"org.nextpad.adiflint.section.operating");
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
    // The Map's own commands (the panel table's): what its keys do, its toolbar's items and More's actions, each enabled only while
    // it shows (HIG Toolbars: every toolbar item a command in the menu bar).
    if (const panels::Spec *m = panels::find(adif::layout::kMap); m && m->commands) {
        NSMenuItem *mapItem = [[NSMenuItem alloc] initWithTitle:@(menuNameText(tr("Interactive Map")).c_str()) action:nil keyEquivalent:@""];
        mapItem.identifier = @"org.nextpad.adiflint.menu.map";
        mapItem.submenu = [[NSMenu alloc] initWithTitle:mapItem.title];
        m->commands(mapItem.submenu, false);
        [pluginMenu addItem:mapItem];
    }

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

    addSubmenuSection(@"org.nextpad.adiflint.section.organize",
                      {kCmdOpenLog, kCmdSaveLogAs, kCmdOrganize, kCmdDupes, kCmdMerge, kCmdImport, kCmdExport});

    addSubmenuSection(@"org.nextpad.adiflint.section.explore",
                      {kCmdLogTable, kCmdSummary, kCmdWorkedBefore, kCmdTracker});

    addSubmenuSection(@"org.nextpad.adiflint.section.integrations", {kCmdUpload, kCmdAwards, kCmdEnrich, kCmdSyncActivity});

    // Record Panel, Check ADI Files While Typing, Offline Mode and Night Mode are switches in Settings (Editor, General):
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
    console::setViewItems(views);  // after the shortcuts kept for them
}

#pragma mark - Commands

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
    // Refused: said where the plugin says what a command did, a call tip in the editor (NPPM_SETSTATUSBAR does nothing on macOS), not
    // in an alert (HIG Alerts: "Avoid using an alert merely to provide information").
    if (!file.empty() && !adifhost::app(NPPM_SAVECURRENTFILEAS, 0, (intptr_t)file.c_str()))
        adifhost::showTip(adifhost::scintilla(), "ADIF Lint: " + tr("Nextpad++ didn't save the log there.") + " " +
                                                     tr("Use File, Save As in Nextpad++ instead."));
}

// Offline Mode (the menu item and Settings): the tick and Settings' switch follow the setting.
static void cmdToggleOffline() { ADIFSetOffline(!ADIFOffline()); }

// The one window in a view: Map & Explorer... and Log Table... are the Map's and the Log's too.
static void cmdMapView() { console::showView(adif::layout::View::WorldMap); }
static void cmdConsoleView() { console::showView(adif::layout::View::Operating); }
static void cmdLogView() { console::showView(adif::layout::View::Logbook); }
static void cmdActivationView() { console::showView(adif::layout::View::Activation); }

// On the Air Map...: the World Map view, the Map On the Air.
static void cmdOnAirMap() {
    cmdMapView();
    map::cmdOnAirMap();
}

// Spots & Hunting...: the Operating view in the Spots Focus layout, its spots in front.
static void cmdSpots() {
    console::openSpots();
    activationsspots::open();
}

static void cmdStartLogging() {
    if (console::openLogging()) map::showForLogging();
}

// Start Contest...: as Start Activation, the console in the Log Focus layout first, then the contest's setup; neither when New QSO
// won't open on the document (it says why).
static void cmdStartContest() {
    if (console::openContest()) contest::cmdContest();
}

static void cmdToggleNight() { ADIFSetNightMode(!ADIFNightMode()); }

static void offlineChanged() {
    setCheck(kCmdOffline, ADIFOffline());
    settingswindow::offlineChanged();
}

static void setColour(bool on) {
    settings::colour.set(on);
    adifhost::saveSettings();
    try {
        NppHandle h = adifhost::scintilla();
        if (!settings::colour.get()) editor::clearColours(h);
        else if (editor::isAdifBuffer(adifhost::buffer())) {
            editor::freshLint(h);
            editor::styleIndicators(h);
            editor::paintColours(h);
        }
    } catch (...) {
    }
}

static void setAutocomplete(bool on) {
    settings::autocomplete.set(on);
    adifhost::saveSettings();
    editor::endCompletion();
}

static void setCountCharacters(bool on) {
    settings::countCharacters.set(on);
    adifhost::saveSettings();
    if (editor::isAdifBuffer(adifhost::buffer())) {
        try {
            editor::validateNow(adifhost::scintilla(), true);
        } catch (...) {
        }
    }
}

static void cmdRecordPanel() {
    bool show = !editor::panelVisible();  // the panel may have been closed from its own close button
    settings::recordPanel.set(show);
    editor::showPanel(show);
    setCheck(kCmdRecordPanel, show);
    settingswindow::recordPanelChanged(show);
    adifhost::saveSettings();
}

static void cmdAbout() {
    if (getenv("ADIFLINT_TEST_LANG_REPORT")) return;  // the language report opens every command; About is a modal alert nothing would close
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = [NSString stringWithFormat:T(@"ADIF Lint %s"), ADIFLINT_VERSION];
    alert.informativeText = [NSString
        stringWithFormat:
            T(@"Checks and edits ADIF %s (%s) .adi amateur-radio logs: problems marked as you type (red error, "
            @"orange warning, blue note; hover to read), Check Log with repairs, Fix Field Lengths, syntax colouring, Reformat, "
            @"autocomplete and "
            @"the Record Panel.\n\n"
            @"Logging and log tools: New QSO with callsign lookup and POTA/WWFF spots; a Log Table that edits like "
            @"a spreadsheet; Summary, Activation Tracker and export for POTA, WWFF and SOTA; Worked Before; Bulk Edit "
            @"and Time Shift; sorting, duplicates, merge, CSV and Cabrillo. Every change is one undo step.\n\n"
            @"Online services: import your QSOs and confirmations from LoTW, QRZ.com Logbook and eQSL; enrich from "
            @"QRZ.com, HamQTH or offline country data; upload to QRZ.com Logbook, LoTW (TQSL), Club Log and eQSL, sent "
            @"only when you press Upload. Accounts stay in your macOS Keychain.\n\n"
            @"Free software under the GNU GPL v3 or later. Country data by Jim Reisert AD1C (MIT licence)."),
            adif::specVersion(), adif::specDate()];
    [alert addButtonWithTitle:T(@"OK")];
    [alert addButtonWithTitle:T(@"Project Page")];
    [alert addButtonWithTitle:T(@"ADIF Specification")];
    NSModalResponse r = [alert runModal];
    NSString *url = r == NSAlertSecondButtonReturn  ? ADIFProjectURL
                    : r == NSAlertThirdButtonReturn ? @"https://www.adif.org/317/ADIF_317.htm"
                                                    : nil;
    if (url) ADIFOpenURL(url, ^(NSString *why) { ui::tellNotOpened(NSApp.mainWindow, why); });  // About has ended: on the document's window
}

#pragma mark - Content reaching other content

// The Log Table, the log tools' windows and the Spots panel follow the active document a quarter of a second after it last
// changed or another became active, in one pass.
static void followDocumentSoon() {
    static int64_t token = 0;
    int64_t mine = ++token;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (mine != token) return;
        logtable::documentChanged();
        logtools::documentChanged();
        activationsspots::documentChanged();
    });
}

// What follows the active document, whatever its kind, as it is checked again and as another becomes active: those above, then
// the one window's title, Uploads, Imports, Check Log and Awards.
static void followDocument() {
    followDocumentSoon();
    console::documentChanged();
    uploads::documentChanged();
    imports::documentChanged();
    checklog::documentChanged();
    awards::documentChanged();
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
    // New QSO's calls the Activation view's toolbar makes: the mode toggle (the hunt's mode too: the Spots panel lists it), Spot Myself.
    console::ActivationCalls activation;
    activation.setModeGroup = ^(int group) {
        newqso::setModeGroup(group);
        hunt::setModeGroup(group);
    };
    activation.canSetMode = ^bool { return newqso::canSetMode(); };
    activation.spotMyself = ^(NSWindow *window) { newqso::spotMyself(window); };
    activation.spotMyselfBlocked = ^NSString * {
        std::string why = newqso::spotMyselfBlocked();
        return why.empty() ? nil : ADIFString(why);
    };
    console::setActivationCalls(activation);
    // The Log Table's Edit in QSO Panel: New QSO edits the record.
    chosenqso::setEditHandler(^(const adif::Record &record) { newqso::editLogged(record); });
    chosenqso::setShowOnMapHandler(^(int record) {  // the Log Table's Show on World Map
        console::showView(adif::layout::View::WorldMap);
        map::showLogged(record);
    });
    // Bulk Edit's "Records selected in the Log Table".
    logtools::setTableSelectionHandler(^bool(std::vector<int> *groups) { return logtable::selection(groups); });
    // The active document was checked again, or another became active.
    ui::observe(ADIFDocumentChangedNotification, nil, nil, ^(NSNotification *note) {
        followDocument();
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
        for (NSString *call in note.userInfo[ADIFQsoLoggedCallsKey])  // a station spotted: on to the next opportunity
            map::qsoLogged(ADIFStd(call));
        if (console::active()) {  // the new QSO chosen on the Map and in the Log Table
            map::showRecord([note.userInfo[ADIFQsoLoggedRecordKey] intValue]);
            logtable::showRecord([note.userInfo[ADIFQsoLoggedStartKey] unsignedLongValue]);
        }
    });
    // A script shown or hidden from Operating Aids: Edit Scripts' list follows.
    aidscripts::setShownChangedHandler(^{ scriptsui::shownChanged(); });
}

}  // namespace adiflint

using namespace adiflint;

namespace adifhost {

void openUploads() { uploads::cmdUploadsAndConfirmations(); }
void openContest() { contest::cmdContest(); }
void openEditScripts() { scriptsui::cmdEditScripts(); }
void openBulkEdit(bool shift, bool fromTable) { logtools::openBulkEdit(shift, fromTable); }
void openOrganize(bool seeded, const std::vector<adif::SortKey> &seedKeys, const std::vector<std::string> &seedFields) {
    logtools::openOrganize(seeded, seedKeys, seedFields);
}
void saveCsv(const std::vector<adif::Record> &recs, const std::vector<std::string> &columns, NSWindow *window,
             void (^said)(NSString *text, int severity)) {
    logtools::saveCsv(recs, columns, window, said);
}
void openCheckLog() { checklog::cmdCheckLog(); }
void openRemoveDuplicates() { logtools::cmdRemoveDuplicates(); }
void openCompareLogs() { logtools::cmdCompareLogs(); }
void openCompareLogs(const std::string &path) { logtools::cmdCompareWith(path); }
void openLogSummary() { logtools::cmdSummary(); }
void openAwards() { awards::cmdAwards(); }
void openEnrichFor(long source, const std::vector<adif::Record> &records) { enrichlog::openEnrichFor(source, records); }
void openEnrichLog() { enrichlog::cmdEnrich(); }
void openUploadFor(int service, const std::vector<adif::Record> &records) {
    if (service >= 0 && service < (int)adif::kUploadServices) uploads::openUploadFor((adif::UploadService)service, records);
}
void showWorldMapOf(const std::vector<adif::Record> &records) {
    console::showView(adif::layout::View::WorldMap);
    map::showThese(records);
}
std::vector<NSString *> familyNames(bool exports) {
    std::vector<NSString *> out;
    for (NSString *name in families::names(exports ? families::kExport : families::kImport)) out.push_back(name);
    return out;
}
void openFamily(bool exports, long member) { families::openMember(exports ? families::kExport : families::kImport, member); }

// What PluginHost.h's calls reach in the editor, Settings and New QSO: their owners' own functions.
const adif::LintResult &lint(NppHandle h) { return editor::freshLint(h); }
const adif::LintResult &lintNow(NppHandle h) { return editor::lintNow(h); }
void chooseAdifVersion(const std::string &choice) {
    if (choice == settings::adifVersion.get()) return;
    settings::adifVersion.set(choice);
    applySpecVersion();
    editor::invalidate();  // checked against another version: check again
    settingswindow::adifVersionChosen(choice);
    if (editor::isAdifBuffer(buffer()) || editor::isAdxBuffer(buffer())) {
        try {
            editor::validateNow(scintilla(), true);
        } catch (...) {
        }
    }
}
void specTablesChanged() {
    applySpecVersion();
    editor::invalidate();  // checked against the tables as they are now
    settingswindow::adifVersionsChanged();
    if (editor::isAdifBuffer(buffer()) || editor::isAdxBuffer(buffer())) {
        try {
            editor::validateNow(scintilla(), true);
        } catch (...) {
        }
    }
}
void validate(NppHandle h) {
    editor::treatAsAdif();
    editor::validateNow(h, settings::autoValidate.get());
}
void treatAsAdif() { editor::treatAsAdif(); }
const adif::LintResult *apply(NppHandle h, const Version &v, const std::vector<adif::TextEdit> &edits) {
    if (!editor::applyEdits(h, v, edits)) return nullptr;
    editor::treatAsAdif();
    return &editor::validateNow(h, settings::autoValidate.get());
}
void fixLengths() { editor::cmdFixLengths(); }
void openSettings(long source) { settingswindow::openSettings((NSInteger)source); }
void openAccount(const std::string &integration) { settingswindow::openAccount(integration); }
void openProfiles(const std::string &profile, bool facts) { settingswindow::openProfiles(profile, facts); }

// What Settings' switches and accounts reach in the editor, the Record Panel, New QSO and Enrich Log.
void setEditorOption(long option, bool on) {
    switch (option) {
        case 0: setAutoValidate(on); break;
        case 1: setColour(on); break;
        case 2: setAutocomplete(on); break;
        case 3: setCountCharacters(on); break;
        case 4: setCheckAdx(on); break;
        case 5: setCheckLogOnOpen(on); break;
        case 6:  // the Record Panel: shown or hidden, as its command does
            if (on != editor::panelVisible()) cmdRecordPanel();
            break;
        default: break;
    }
}
bool recordPanelShown() { return editor::panelVisible(); }
void lookupAccountsChanged(bool startWithDefault) { newqso::refreshLookupAccounts(startWithDefault); }
void enrichAccountChanged(long source) { enrichlog::accountChanged(source); }
// The passphrase of the certificate a profile chose: the Tools' sheet.
void ensureTqslPassphrase(NSWindow *parent, const adif::TqslCertificate &c, bool ask, void (^done)(bool ready)) {
    tqslcert::ensurePassphrase(parent, c, ask, done);
}
// Spot Configuration and Your Station as panels of their own: Settings'.
bool spotSourcesShown() { return settingswindow::spotSourcesShown(); }
void openSpotSources() { settingswindow::openSpotSources(); }
void closeSpotSources() { settingswindow::closeSpotSources(); }
bool stationShown() { return settingswindow::stationShown(); }
void openStation() { settingswindow::openStation(); }
void closeStation() { settingswindow::closeStation(); }

bool openFile(const std::string &file, bool newQso) {
    if (newQso) gPendingOpen = file;
    if (app(NPPM_DOOPEN, 0, (intptr_t)file.c_str())) return true;
    gPendingOpen.clear();
    return false;
}

void openNewQso() { newqso::cmdNewQso(); }
bool newQsoShown() { return newqso::qsoVisible(); }
void toggleNewQso() { newqso::toggleNewQso(); }
void stationChanged() { newqso::stationChanged(); }
// Operating Aids as a panel of its own, and the scripts' variables: the Aids'.
bool aidsPanelShown() { return aidspanel::aidsPanelShown(); }
void openAidsPanel() { aidspanel::openAidsPanel(); }
void closeAidsPanel() { aidspanel::closeAidsPanel(); }
adif::scripts::Values scriptValues() { return aidspanel::scriptValues(); }
void scriptsChanged() { aidspanel::scriptsChanged(); }

}  // namespace adifhost

#pragma mark - Plugin exports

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
    map::prepare();  // an earlier version's map workflows read once; its set-up following the one window's view
    setItem(kCmdNewQso, "New QSO...", newqso::cmdNewQso);
    setItem(kCmdSpots, "Spots & Hunting...", cmdSpots);
    setItem(kCmdStartActivation, "Start Activation...", startactivation::cmdStartActivation);
    setItem(kCmdStartLogging, "Start Logging", cmdStartLogging, false);
    setItem(kSepValidate, "", nullptr);
    setItem(kCmdCheckLog, "Check Log...", checklog::cmdCheckLog);
    setItem(kCmdNextProblem, "Next Problem", editor::cmdNextProblem);
    setItem(kCmdPreviousProblem, "Previous Problem", editor::cmdPreviousProblem);
    setItem(kCmdFixLengths, "Fix Field Lengths", editor::cmdFixLengths);
    setItem(kCmdBulkEdit, "Bulk Edit...", logtools::cmdBulkEdit);
    setItem(kCmdTimeShift, "Shift QSO Times...", logtools::cmdTimeShift);
    setItem(kSepManage, "", nullptr);
    setItem(kCmdOrganize, "Sort & Organize...", logtools::cmdOrganize);
    setItem(kCmdDupes, "Remove Duplicates...", logtools::cmdRemoveDuplicates);
    setItem(kCmdMerge, "Compare and Merge Logs...", logtools::cmdCompareLogs);
    setItem(kCmdImport, "Import...", families::cmdImport);
    setItem(kCmdExport, "Export...", families::cmdExport);
    setItem(kCmdReformatRecords, "Reformat: One Record per Line", editor::cmdReformatRecords);
    setItem(kCmdReformatFields, "Reformat: One Field per Line", editor::cmdReformatFields);
    setItem(kSepExplore, "", nullptr);
    setItem(kCmdLogTable, "Log Table...", cmdLogView);
    setItem(kCmdSummary, "Log Summary...", logtools::cmdSummary);
    setItem(kCmdWorkedBefore, "Worked Before...", logtools::cmdWorkedBefore);
    setItem(kCmdMap, "Map & Explorer...", cmdMapView);
    setItem(kCmdTracker, "Activation Tracker...", logtools::cmdActivationTracker);
    setItem(kSepIntegrations, "", nullptr);
    setItem(kCmdUpload, "Uploads & Confirmations...", uploads::cmdUploadsAndConfirmations);
    setItem(kCmdEnrich, "Enrich Log...", enrichlog::cmdEnrich);
    setItem(kCmdSyncActivity, "Sync Activity...", syncactivity::cmdSyncActivity);
    setItem(kSepPreferences, "", nullptr);
    setItem(kCmdSettings, "Settings...", cmdSettings);
    setItem(kCmdRecordPanel, "Record Panel", cmdRecordPanel, settings::recordPanel.get());
    setItem(kCmdAutoValidate, "Check ADI Files While Typing", cmdToggleAutoValidate, settings::autoValidate.get());
    setItem(kCmdOffline, "Offline Mode", cmdToggleOffline, ADIFOffline());
    setItem(kCmdNight, "Night Mode", cmdToggleNight, ADIFNightMode());
    setItem(kSepHelp, "", nullptr);
    setItem(kCmdAbout, "About ADIF Lint...", cmdAbout);
    setItem(kCmdLiveMap, "On the Air Map...", cmdOnAirMap);
    setItem(kCmdStartContest, "Start Contest...", cmdStartContest);
    setItem(kCmdAwards, "Awards...", awards::cmdAwards);
    setItem(kCmdOpenLog, "Open Log...", cmdOpenLog);
    setItem(kCmdSaveLogAs, "Save Log As...", cmdSaveLogAs);
    static_assert(kCmdActivationView - kCmdMapView + 1 == (int)adif::layout::kViews.size());
    setItem(kCmdMapView, "World Map", cmdMapView);
    setItem(kCmdConsoleView, "Operating", cmdConsoleView);
    setItem(kCmdLogView, "Logbook", cmdLogView);
    setItem(kCmdActivationView, "Activation", cmdActivationView);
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
                editor::setIndicatorBase();
                adifhost::loadSettings();  // in case the config dir was not ready during setInfo
                setCheck(kCmdAutoValidate, settings::autoValidate.get());
                setCheck(kCmdRecordPanel, settings::recordPanel.get());
                setCheck(kCmdOffline, ADIFOffline());
                setCheck(kCmdNight, ADIFNightMode());
                installPluginMenuStructure();
                static id languageObservers[2];
                if (!languageObservers[0]) {
                    // Nextpad++ posts this when its language changes (Settings → Preferences).
                    languageObservers[0] = ui::observe(@"NPPLocalizationChanged", nil, nil, ^(NSNotification *) {
                        ADIFLoadLanguage();
                        settingswindow::languageChanged();
                        shortcuts::restore();  // the menus may be new
                    });
                    languageObservers[1] = ui::observe(ADIFLanguageChangedNotification, nil, nil, ^(NSNotification *) {
                        retitleMenus();
                        // The problems are worded in the language
                        // they were found in: find them again.
                        editor::invalidate();
                        editor::runScheduled();
                    });
                }
                static id detailObserver;
                if (!detailObserver)
                    detailObserver = ui::observe(ADIFMapDetailChangedNotification, nil, nil, ^(NSNotification *) {
                        map::detailChanged();
                        settingswindow::refreshMapDetail();
                    });
                static id offlineObserver;
                if (!offlineObserver)
                    offlineObserver = settings::observe({&settings::offline.spec}, nil, ^(NSNotification *) { offlineChanged(); });
                static id nightObserver;
                if (!nightObserver)
                    nightObserver = settings::observe({&settings::nightMode.spec}, nil,
                                                      ^(NSNotification *) { setCheck(kCmdNight, ADIFNightMode()); });
                for (NppHandle h : {nppData._scintillaMainHandle, nppData._scintillaSecondHandle}) {
                    adifhost::sci(h, SCI_SETMOUSEDWELLTIME, kDwellMs);
                    editor::styleIndicators(h);
                }
                adifhost::setReady(true);
                logsfolder::setIndexListener(^{
                    if (newqso::qsoVisible()) newqso::scheduleQsoCheck();
                });
                activationsspots::setSpotHandler(^(const std::vector<std::pair<std::string, std::string>> &fields) { newqso::useSpot(fields); });
                map::setSpotHandler(^(const std::vector<std::pair<std::string, std::string>> &fields) { newqso::useSpot(fields); });
                // A station chosen in the Spots panel is chosen on the Map, and one chosen on the Map in the panel.
                activationsspots::setChooseHandler(^(const std::string &call, const std::string &band) { map::chooseStation(call, band); });
                map::setStationChosenHandler(^(const std::string &call, const std::string &band) {
                    activationsspots::chooseStation(call, band);
                });
                if (settings::recordPanel.get()) editor::showPanel(true);
                editor::schedule(0.1);
                dispatch_async(dispatch_get_main_queue(), ^{ capture::startIfWanted(); });
                ui::observeOnMain(ADIFRadioChangedNotification, nil, nil, ^(NSNotification *) { newqso::followRadio(); });
                dispatch_async(dispatch_get_main_queue(), ^{ radio::startIfWanted(); });
                dispatch_async(dispatch_get_main_queue(), ^{ localdb::startIfWanted(); });
                dispatch_async(dispatch_get_main_queue(), ^{ syncengine::startIfWanted(); });  // after the database
                dispatch_async(dispatch_get_main_queue(), ^{ adifupdates::startIfWanted(); });  // a newer ADIF version, kept or looked for
                station::applyDefaultProfile();  // the default profile is the one in use at first
                ADIFNightStart();
                // First run: a welcome in Settings, asking for the station (never during the tests'
                // offline runs unless they ask for it).
                if (adifhost::firstRun() && (!ADIFLookupFakeMode() || getenv("ADIFLINT_TEST_WELCOME"))) {
                    adifhost::welcomed();
                    settings::firstRunDone.set(true);
                    dispatch_async(dispatch_get_main_queue(), ^{
                        settingswindow::openSettings(-1);
                        settingswindow::showWelcome();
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
                windowing::keepShownFrames();  // while a setting may still be kept
                adifhost::setReady(false);
                capture::shutdown();
                uploads::shutdown();
                syncengine::shutdown();
                radio::shutdown();
                localdb::shutdown();
                adifupdates::shutdown();
                editor::unregisterPanel();
                break;
            case NPPN_BUFFERACTIVATED:
            case NPPN_FILESAVED:  // a document saved as .adi starts being checked
                editor::endCompletion();
                editor::schedule(0.05);
                // Another log: the QSO just logged, held by QSO Details and the Static Map, is let go before New QSO hands on again.
                newqso::documentActivated(editor::isAdifBuffer(adifhost::buffer()) || editor::isAdxBuffer(adifhost::buffer()));
                if (newqso::qsoVisible()) {
                    newqso::refreshQsoTarget();
                    newqso::scheduleQsoCheck();
                }
                // A file opened for an activation: New QSO opens on it.
                if (!gPendingOpen.empty() && adifhost::path() == gPendingOpen) {
                    gPendingOpen.clear();
                    newqso::cmdNewQso();
                }
                enrichlog::documentActivated();
                // A local logbook's copy (the Logbook's Log pop-up) is read-only whenever it is the active document: Nextpad++ may set
                // a document's read-only state afresh as it activates it.
                if (localdb::isCopy(adifhost::path())) adifhost::sci(adifhost::scintilla(), SCI_SETREADONLY, 1);
                followDocument();
                capture::documentActivated();
                // A file's first activation is its opening: Check Log opens for an ADI file, when Settings asks for it.
                if (n->nmhdr.code == NPPN_BUFFERACTIVATED && gOpenedBuffers.insert(adifhost::buffer()).second && adifhost::ready() &&
                    settings::checkLogOnOpen.get() && adifhost::isAdiPath(adifhost::path()))
                    checklog::cmdCheckLog();
                break;
            case NPPN_FILECLOSED:  // the buffer's id may be reused by a later file, which must count as opened again
                gOpenedBuffers.erase((intptr_t)n->nmhdr.idFrom);
                break;
            case NPPN_DARKMODECHANGED:
                for (NppHandle h : {nppData._scintillaMainHandle, nppData._scintillaSecondHandle}) editor::styleIndicators(h);
                break;
            case SCN_MODIFIED:
                if (adifhost::ready() && (n->modificationType & (SC_MOD_INSERTTEXT | SC_MOD_DELETETEXT))) {
                    adifhost::countEdit();
                    editor::noteEdit(n);
                    editor::schedule(0.4);
                }
                break;
            case SCN_UPDATEUI:
                if (!adifhost::ready()) break;
                if (n->updated & SC_UPDATE_V_SCROLL) editor::schedulePaint();
                if (n->updated & SC_UPDATE_SELECTION) {
                    editor::schedulePanelRefresh();
                    editor::checkPendingLeft();
                }
                break;
            case SCN_CHARADDED:
                if (adifhost::ready()) editor::onCharAdded(n->ch);
                break;
            case SCN_AUTOCSELECTION:
                editor::onListSelection(n->text, n->position);
                break;
            case SCN_AUTOCCANCELLED:
                editor::onListCancelled();
                break;
            case SCN_DWELLSTART:
                editor::onDwellStart(n->position);
                break;
            case SCN_DWELLEND:
                editor::onDwellEnd();
                break;
            default:
                break;
        }
    } catch (...) {
    }
}

extern "C" NPP_EXPORT intptr_t messageProc(uint32_t, uintptr_t, intptr_t) { return TRUE; }
