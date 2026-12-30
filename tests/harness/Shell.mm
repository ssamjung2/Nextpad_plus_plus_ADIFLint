// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The shell's checks (ADIFLint.mm): the ADIF Lint menu's sections, headings and submenus; the Panels menu (each panel's Show or
// Hide, no Map Appearance, Spot Configuration and Your Station as panels of their own); the preferences' native ticks; the four
// toolbar buttons and their icons; messageProc; and ADIFLint.ini saved whole or not at all.
//
// Modes:    the full run; sections() also in the language report's (ADIFLINT_TEST_LANG_REPORT).
// See:      docs/design/WINDOWING_ARCHITECTURE.md, 10.3 "Layers".

#import "Harness.h"
#import "Parts.h"

#include <signal.h>
#include <sys/resource.h>

namespace shell {

static NSMenuItem *editMenu, *reformatMenu, *organizeMenu;  // the menu's sections, as sections() found them
static NSInteger menuIndexWithIdentifier(NSString *identifier) {
    for (NSInteger i = 0; i < pluginMenu.numberOfItems; ++i)
        if ([[pluginMenu itemAtIndex:i].identifier isEqualToString:identifier]) return i;
    return (NSInteger)-1;
}

#pragma mark - The sections of the menu

void sections() {
    CHECK(pluginMenu.numberOfItems > 0 && menuIndexWithIdentifier(@"org.nextpad.adiflint.section.views") == 0 &&
              menuIndexWithIdentifier(@"org.nextpad.adiflint.section.operating") > menuIndexWithIdentifier(@"org.nextpad.adiflint.section.views") &&
              menuIndexWithIdentifier(@"org.nextpad.adiflint.section.map") > menuIndexWithIdentifier(@"org.nextpad.adiflint.section.operating") &&
              menuIndexWithIdentifier(@"org.nextpad.adiflint.section.validate") > menuIndexWithIdentifier(@"org.nextpad.adiflint.section.map") &&
              menuIndexWithIdentifier(@"org.nextpad.adiflint.section.edit") > menuIndexWithIdentifier(@"org.nextpad.adiflint.section.validate") &&
              menuIndexWithIdentifier(@"org.nextpad.adiflint.section.organize") > menuIndexWithIdentifier(@"org.nextpad.adiflint.section.edit") &&
              menuIndexWithIdentifier(@"org.nextpad.adiflint.section.explore") > menuIndexWithIdentifier(@"org.nextpad.adiflint.section.organize") &&
              menuIndexWithIdentifier(@"org.nextpad.adiflint.section.integrations") >
                  menuIndexWithIdentifier(@"org.nextpad.adiflint.section.explore") &&
              menuIndexWithIdentifier(@"org.nextpad.adiflint.section.preferences") < 0 &&  // none: its switches are in Settings
              menuIndexWithIdentifier(@"org.nextpad.adiflint.section.help") > menuIndexWithIdentifier(@"org.nextpad.adiflint.section.integrations"),
          "native menu has ordered, non-command section headings");
    editMenu = menuIndexWithIdentifier(@"org.nextpad.adiflint.section.edit") >= 0
                               ? [pluginMenu itemAtIndex:menuIndexWithIdentifier(@"org.nextpad.adiflint.section.edit")]
                               : nil;
    reformatMenu = nil;
    for (NSMenuItem *item in editMenu.submenu.itemArray)
        if ([item.identifier isEqualToString:@"org.nextpad.adiflint.menu.reformat"]) reformatMenu = item;
    CHECK(reformatMenu && reformatMenu.submenu.numberOfItems == 2,
          "Reformat Log contains both reformat commands in a submenu of Edit & Transform");
    organizeMenu = menuIndexWithIdentifier(@"org.nextpad.adiflint.section.organize") >= 0
                                   ? [pluginMenu itemAtIndex:menuIndexWithIdentifier(@"org.nextpad.adiflint.section.organize")]
                                   : nil;
    if (!getenv("ADIFLINT_TEST_LANG_REPORT"))
        CHECK(editMenu.submenu && [editMenu.submenu itemWithTitle:@"Bulk Edit..."] && [editMenu.submenu itemWithTitle:@"Shift QSO Times..."] &&
                  ![pluginMenu itemWithTitle:@"Bulk Edit..."] && ![pluginMenu itemWithTitle:@"Shift QSO Times..."] && organizeMenu.submenu &&
                  ![organizeMenu.submenu itemWithTitle:@"Reformat Log"] && [organizeMenu.submenu itemWithTitle:@"Sort & Organize..."],
              "Edit & Transform holds Bulk Edit, Shift QSO Times and Reformat Log; Organize & Manage Logs no longer does");

    // The menus' headings (HIG, Menus: "use title-style capitalization"): the ADIF Lint menu's sections and Layout Options'
    // groups, each a section header (macOS 14 and later; before, a disabled item), titled in the language shown as its table has the
    // title-case English, with no action and no command's title (Nextpad++ and App Shortcuts bind a shortcut to a command's title).
    {
        // A text as the language's table has it (the language report's ADIFLINT_LANG_DIR), else as given; no-break spaces read as plain
        // ones (the plugin's menu keeps them so, ADIFLint.mm's menuNameText).
        static NSDictionary *table = [] {
            const char *dir = getenv("ADIFLINT_LANG_DIR"), *code = getenv("ADIFLINT_TEST_HOST_LANGUAGE");
            NSData *d = dir && code ? [NSData dataWithContentsOfFile:[NSString stringWithFormat:@"%s/%s.json", dir, code]] : nil;
            NSDictionary *json = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
            return [json isKindOfClass:NSDictionary.class] && [json[@"strings"] isKindOfClass:NSDictionary.class] ? json[@"strings"] : @{};
        }();
        auto plain = [](NSString *t) {
            return std::string([[(t ?: @"") stringByReplacingOccurrencesOfString:@" " withString:@" "]
                                   stringByReplacingOccurrencesOfString:@" " withString:@" "].UTF8String ?: "");
        };
        NSMenu *options = nil;
        std::function<void(NSMenu *)> seek = [&](NSMenu *m) {
            for (NSMenuItem *mi in m.itemArray) {
                if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.layouts.standard"]) options = m;
                if (mi.submenu && !options) seek(mi.submenu);
            }
        };
        seek(pluginMenu);
        std::set<std::string> commands;
        for (int i = 0; i < n; ++i)
            if (items[i]._itemName[0]) commands.insert(plain(@(items[i]._itemName)));
        bool fourteen = false;
        if (@available(macOS 14.0, *)) fourteen = true;
        std::string seen[2], bad;
        const std::pair<NSString *, NSString *> kPlugin[] = {{@"org.nextpad.adiflint.section.views", @"Views"},
                                                             {@"org.nextpad.adiflint.section.operating", @"Logging & Operating"},
                                                             {@"org.nextpad.adiflint.section.map", @"Map & Spots"},
                                                             {@"org.nextpad.adiflint.section.validate", @"Validate & Repair"},
                                                             {@"org.nextpad.adiflint.section.help", @"Help & About"}};
        const std::pair<NSString *, NSString *> kOptions[] = {{@"org.nextpad.adiflint.layouts.standard", @"Standard Layouts"},
                                                              {@"org.nextpad.adiflint.layouts.visible", @"Visible Panels"}};
        for (int k = 0; k < 2; ++k) {
            NSMenu *menu = k ? options : pluginMenu;
            for (const auto &[ident, english] : (k ? std::vector(std::begin(kOptions), std::end(kOptions)) :
                    std::vector(std::begin(kPlugin), std::end(kPlugin)))) {
                NSMenuItem *item = nil;
                for (NSMenuItem *mi in menu.itemArray)
                    if ([mi.identifier isEqualToString:ident]) item = mi;
                NSString *expected = [table[english] isKindOfClass:NSString.class] ? table[english] : english;
                seen[k] += (seen[k].empty() ? "" : " | ") + plain(item.title);
                bool header = false;
                if (@available(macOS 14.0, *)) header = item.isSectionHeader;
                else header = !item.enabled;
                if (!item || !header || item.action || plain(item.title) != plain(expected) || commands.count(plain(item.title)))
                    bad += std::string("; ") + english.UTF8String + ": " + (!item ? "none" : !header ? "not a heading" : item.action ? "an action" :
                                                                        commands.count(plain(item.title)) ? "a command's title" :
                                                                        "titled " + plain(item.title));
            }
        }
        CHECK(options && bad.empty(),
              "the menus' headings: the ADIF Lint menu's (%s) and Layout Options' (%s), each a %s, titled in %s as its table has it, "
              "in title case, with no action and no command's title%s",
              seen[0].c_str(), seen[1].c_str(), fourteen ? "section header (macOS 14 and later)" : "disabled item (before macOS 14)",
              getenv("ADIFLINT_TEST_HOST_LANGUAGE") ?: "en", bad.c_str());
    }
}

#pragma mark - The Panels menu

void panelsMenu() {
    // Views: the one window's; Logging & Operating: the ways of logging, then one QSO; Map & Spots: the Map, On the Air, the spots.
    auto between = [&](NSString *title, NSString *section, NSString *next) {
        NSInteger at = [pluginMenu indexOfItemWithTitle:title];
        return at > menuIndexWithIdentifier(section) && at < menuIndexWithIdentifier(next);
    };
    NSString *views = @"org.nextpad.adiflint.section.views", *operating = @"org.nextpad.adiflint.section.operating", *map = @"org.nextpad.adiflint.section.map",
             *validate = @"org.nextpad.adiflint.section.validate";
    CHECK([pluginMenu indexOfItemWithTitle:@"World Map"] == 1 && [pluginMenu indexOfItemWithTitle:@"Operating"] == 2 &&
              [pluginMenu indexOfItemWithTitle:@"Logbook"] == 3 && [pluginMenu indexOfItemWithTitle:@"Activation"] == 4 &&
              between(@"Activation", views, operating) && [pluginMenu indexOfItemWithTitle:@"Chosen QSOs"] == 5,
          "Views, first in the menu: World Map, Operating, Logbook and Activation, in the switcher's order, then Chosen QSOs");
    CHECK(between(@"Start Logging", operating, map) && between(@"Start Activation...", operating, map) &&
              between(@"Start Contest...", operating, map) && between(@"Map & Explorer...", map, validate) &&
              between(@"On the Air Map...", map, validate) && between(@"Spots & Hunting...", map, validate),
          "Logging & Operating starts each way of logging; Map & Spots opens the Map, On the Air and the spots");
    // New QSO isn't listed (Start Logging and the toolbar open it): hidden, kept for the toolbar and shortcuts.
    NSMenuItem *newQsoItem = [pluginMenu itemWithTitle:@"New QSO..."];
    CHECK(newQsoItem && newQsoItem.hidden, "New QSO is not in the menu (hidden: %d)", newQsoItem ? (int)newQsoItem.hidden : -1);
    // Settings sits right above About; no Preferences & Appearance submenu, its switches being in Settings (Editor, General).
    NSInteger settingsAt = [pluginMenu indexOfItemWithTitle:@"Settings..."], aboutAt = [pluginMenu indexOfItemWithTitle:@"About ADIF Lint..."];
    std::function<bool(NSMenu *, NSString *)> inMenu = [&](NSMenu *menu, NSString *title) {
        for (NSMenuItem *mi in menu.itemArray)
            if ([mi.title isEqualToString:title] || (mi.submenu && inMenu(mi.submenu, title))) return true;
        return false;
    };
    CHECK(settingsAt >= 0 && aboutAt == settingsAt + 1 && settingsAt > menuIndexWithIdentifier(@"org.nextpad.adiflint.section.help") &&
              menuIndexWithIdentifier(@"org.nextpad.adiflint.section.preferences") < 0 && !inMenu(pluginMenu, @"Night Mode") &&
              !inMenu(pluginMenu, @"Offline Mode") && !inMenu(pluginMenu, @"Record Panel") && !inMenu(pluginMenu, @"Check ADI Files While Typing"),
          "Settings is right above About (%ld, %ld); no Preferences & Appearance submenu, nor its four toggles", (long)settingsAt, (long)aboutAt);
    // Integrations & Sync: Uploads & Confirmations, then Awards, Enrich and Sync Activity.
    NSInteger integAt = menuIndexWithIdentifier(@"org.nextpad.adiflint.section.integrations");
    NSMenu *integMenu = integAt >= 0 ? [pluginMenu itemAtIndex:integAt].submenu : nil;
    NSMutableArray *integTitles = [NSMutableArray array];
    for (NSMenuItem *mi in integMenu.itemArray)
        if (!mi.separatorItem && !mi.hidden) [integTitles addObject:mi.title];
    CHECK([[integTitles componentsJoinedByString:@"|"] isEqualToString:@"Uploads & Confirmations...|Awards...|Enrich Log...|Sync Activity..."],
          "Integrations & Sync: %s", [integTitles componentsJoinedByString:@"|"].UTF8String);
    // The Panels menu: Show or Hide each panel, its title saying what it will do (HIG), through one controller.
    NSInteger panelsAt = menuIndexWithIdentifier(@"org.nextpad.adiflint.menu.panels");
    NSMenu *panelsMenu = panelsAt >= 0 ? [pluginMenu itemAtIndex:panelsAt].submenu : nil;
    auto panelsMenuItem = [&](NSString *id) -> NSMenuItem * {
        [panelsMenu.delegate menuNeedsUpdate:panelsMenu];  // as when it opens
        for (NSMenuItem *mi in panelsMenu.itemArray)
            if ([mi.identifier isEqualToString:[@"org.nextpad.adiflint.panels." stringByAppendingString:id]]) return mi;
        return nil;
    };
    NSString *closedTitle = panelsMenuItem(@"logtable").title;
    [panelsMenu performActionForItemAtIndex:[panelsMenu indexOfItem:panelsMenuItem(@"logtable")]];
    pump(0.3);
    NSWindow *table = windowTitled(@"Log Table");
    bool tableNormal = table && ![table isKindOfClass:NSPanel.class] && (table.styleMask & NSWindowStyleMaskMiniaturizable);
    NSString *openTitle = panelsMenuItem(@"logtable").title;
    [panelsMenu performActionForItemAtIndex:[panelsMenu indexOfItem:panelsMenuItem(@"logtable")]];
    pump(0.3);
    CHECK(panelsAt > menuIndexWithIdentifier(operating) && panelsAt < menuIndexWithIdentifier(map) && panelsMenu.numberOfItems == 13 &&
              [closedTitle isEqualToString:@"Show Log Table"] && table.visible == NO && [openTitle isEqualToString:@"Hide Log Table"] &&
              [panelsMenuItem(@"logtable").title isEqualToString:@"Show Log Table"] &&
              [panelsMenuItem(@"map").title isEqualToString:windowIdentified(@"map.window").visible ?
                  @"Hide Interactive Map" : @"Show Interactive Map"],
          "the Panels menu in Logging & Operating: eleven panels, then Place ▸, Show or Hide as each is (%s, then %s), the Log Table "
          "opened and closed",
          closedTitle.UTF8String, openTitle.UTF8String);
    CHECK(tableNormal, "the Log Table: a normal window (its cells are typed in), which minimizes to the Dock");
    {  // No Map Appearance (an earlier version's panel, whose settings are Settings' Map Display page): its item's identifier is
       // reserved, and no menu item anywhere carries it. Settings is a window of its own (the welcome's); neither it nor the Map's
       // look is a card in the Map, which is opened here as that panel's item opened it.
        bool mapWas = windowIdentified(@"map.window").visible;
        openPanel(@"map");
        pump(0.3);
        pump(0.3);
        NSString *const retired = @"org.nextpad.adiflint.panels.mapstyle";
        int carrying = 0;
        std::function<void(NSMenu *)> seek = [&](NSMenu *m) {
            for (NSMenuItem *mi in m.itemArray) {
                if ([mi.identifier isEqualToString:retired]) ++carrying;
                if (mi.submenu) seek(mi.submenu);
            }
        };
        seek(NSApp.mainMenu);
        NSWindow *setW = windowIdentified(@"settings.window"), *mapW = windowIdentified(@"map.window");
        CHECK(carrying == 0 && !panelsMenuItem(@"mapstyle") && !windowIdentified(@"map.style.window"),
              "Map Appearance is no panel: no Panels item, no menu item carrying %s (%d), no window of its own", retired.UTF8String, carrying);
        CHECK(mapW && setW && [setW.title isEqualToString:settingsNavRow(settingsPageChosen()).textField.stringValue] &&
                  viewWithIdentifier(setW.contentView, @"settings") &&
                  !viewWithIdentifier(mapW.contentView, @"map.group.settings") && !viewWithIdentifier(mapW.contentView, @"map.group.style") &&
                  !viewWithIdentifier(mapW.contentView, @"map.style") && !viewWithIdentifier(mapW.contentView, @"settings.mapdisplay.palette"),
              "Settings: a window of its own; no card of it or of the Map's look in the Map");
        if (!mapWas) [mapW performClose:nil];  // as it was
        pump(0.2);
    }
    {  // Spot Configuration: Spot Sources' Spots section in a panel of its own, its place in Settings saying so; back when it closes
        [panelsMenu performActionForItemAtIndex:[panelsMenu indexOfItem:panelsMenuItem(@"spotsources")]];
        pump(0.3);
        NSWindow *sourcesW = windowIdentified(@"settings.panel.spotsources"), *setW = windowIdentified(@"settings.window");
        bool out = sourcesW.visible && viewWithIdentifier(sourcesW.contentView, @"settings.spots.spothole") &&
                   !viewWithIdentifier(setW.contentView, @"settings.spots.spothole") &&
                   viewWithIdentifier(setW.contentView, @"settings.spots.away") &&
                   [panelsMenuItem(@"spotsources").title isEqualToString:@"Hide Spot Configuration"] && ![sourcesW isKindOfClass:NSPanel.class];
        [sourcesW performClose:nil];
        pump(0.3);
        CHECK(out && !sourcesW.visible && viewWithIdentifier(setW.contentView, @"settings.spots.spothole") &&
                  !viewWithIdentifier(setW.contentView, @"settings.spots.away") && viewWithIdentifier(setW.contentView, @"settings.spots.openpanel"),
              "Spot Sources: Settings' Spots section in a window of its own, Settings saying where; closed, back in Settings");
    }
    {  // Your Station: Station & Profiles' Station section in a panel of its own, its place in Settings saying so; back when it closes
        [panelsMenu performActionForItemAtIndex:[panelsMenu indexOfItem:panelsMenuItem(@"station")]];
        pump(0.3);
        NSWindow *stationW = windowIdentified(@"settings.panel.station"), *setW = windowIdentified(@"settings.window");
        bool out = stationW.visible && viewWithIdentifier(stationW.contentView, @"settings.station.call") &&
                   !viewWithIdentifier(setW.contentView, @"settings.station.call") &&
                   viewWithIdentifier(setW.contentView, @"settings.station.away") &&
                   [panelsMenuItem(@"station").title isEqualToString:@"Hide Your Station"] && ![stationW isKindOfClass:NSPanel.class];
        [stationW performClose:nil];
        pump(0.3);
        CHECK(out && !stationW.visible && viewWithIdentifier(setW.contentView, @"settings.station.call") &&
                  !viewWithIdentifier(setW.contentView, @"settings.station.away") &&
                  viewWithIdentifier(setW.contentView, @"settings.station.openpanel"),
              "Your Station: Settings' Station section in a window of its own, Settings saying where; closed, back in Settings");
    }
}

#pragma mark - The native state of the menu

void nativeState() {
    if (!getenv("ADIFLINT_TEST_LANG_REPORT"))
        CHECK(reformatMenu && [reformatMenu.submenu itemWithTitle:@"Reformat: One Record per Line"] &&
                  [reformatMenu.submenu itemWithTitle:@"Reformat: One Field per Line"] &&
                  ![pluginMenu itemWithTitle:@"Reformat: One Record per Line"] &&
                  ![pluginMenu itemWithTitle:@"Reformat: One Field per Line"] && [pluginMenu itemWithTitle:@"Check Log..."] &&
                  [pluginMenu itemWithTitle:@"Check Log..."].enabled &&
                  H.checks[(uintptr_t)byName["Check ADI Files While Typing"]->_cmdID] == 1,
              "submenu commands and checkable preference retain their native state");
}

#pragma mark - Toolbar buttons

// New QSO, Log Table, Check Log and Spots, in that order.
void toolbar() {
    notify(NPPN_TBMODIFICATION);
    std::vector<std::string> hints;
    for (const auto &t : H.toolbar) hints.push_back(t.second);
    CHECK(hints == std::vector<std::string>({"toolbar-newqso.png", "toolbar-table.png", "toolbar-check.png", "toolbar-spots.png"}) &&
              H.toolbar[0].first == (uintptr_t)byName["New QSO..."]->_cmdID &&
              H.toolbar[2].first == (uintptr_t)byName["Check Log..."]->_cmdID,
          "four toolbar buttons (%zu)", H.toolbar.size());
    NSString *fixtures = [NSURL fileURLWithPath:@(argv[2])].URLByStandardizingPath.path;  // <repo>/tests/fixtures/lookup
    NSString *root = [fixtures.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent
        stringByAppendingPathComponent:@"data/toolbar"];
    bool files = true;
    for (const std::string &h : hints) {
        NSString *png = [root stringByAppendingPathComponent:@(h.c_str())];
        NSString *dark = [[png stringByDeletingPathExtension] stringByAppendingString:@"_dark.png"];
        files &= [[NSFileManager defaultManager] fileExistsAtPath:png] && [[NSFileManager defaultManager] fileExistsAtPath:dark];
    }
    CHECK(files, "each icon has a light and a dark PNG in data/toolbar");
}

#pragma mark - messageProc

void exports() {
    PMESSAGEPROC messageProc = gMessageProc;
    CHECK(messageProc(0, 0, 0) == TRUE, "messageProc answers");
}

#pragma mark - ADIFLint.ini saved

// A changed setting saves ADIFLint.ini as a new file put in the old one's place, never by rewriting the file in place: a save that
// can't be written whole (a full disk, here a limit on the size of the files the process may write) leaves the file as it was, and
// the next save writes every value, the one that failed included.
void settingsFile() {
    NSString *path = [tmp stringByAppendingPathComponent:@"ADIFLint.ini"];
    FuncItem *typing = byName["Check ADI Files While Typing"], *night = byName["Night Mode"];
    CHECK(typing && night, "the menu has Check ADI Files While Typing and Night Mode");
    if (!typing || !night) return;
    const std::string typingWas = iniValue("autoValidate");
    struct stat before{}, after{};
    stat(path.fileSystemRepresentation, &before);
    typing->_pFunc();
    stat(path.fileSystemRepresentation, &after);
    const bool replaced = before.st_ino && after.st_ino && before.st_ino != after.st_ino && iniValue("autoValidate") != typingWas;
    CHECK(replaced, "ADIFLint.ini: a change saves it as a new file in the old one's place, not rewritten in place (inode %llu, then %llu; "
          "autoValidate '%s', then '%s')", (unsigned long long)before.st_ino, (unsigned long long)after.st_ino, typingWas.c_str(),
          iniValue("autoValidate").c_str());

    // The next change can't be written whole: no file past 64 bytes (the run's file is far longer). Nothing is printed meanwhile.
    const std::string whole = ini(), typingNow = iniValue("autoValidate");
    std::fflush(stdout);
    std::fflush(stderr);
    void (*wasHandler)(int) = signal(SIGXFSZ, SIG_IGN);  // a write past the limit fails (EFBIG) rather than ending the process
    struct rlimit limit{}, small{};
    getrlimit(RLIMIT_FSIZE, &limit);
    small = limit;
    small.rlim_cur = 64;
    setrlimit(RLIMIT_FSIZE, &small);
    typing->_pFunc();
    setrlimit(RLIMIT_FSIZE, &limit);
    signal(SIGXFSZ, wasHandler);
    const std::string left = ini();
    CHECK(whole.size() > 64 && left == whole, "ADIFLint.ini: a save that can't be written whole leaves the file as it was (%zu bytes, "
          "then %zu)", whole.size(), left.size());

    // The next save writes both: the change that wasn't saved, and its own.
    const std::string nightWas = iniValue("nightMode");
    night->_pFunc();
    pump(0.1);
    const bool both = iniValue("autoValidate") != typingNow && iniValue("nightMode") != nightWas;
    CHECK(both, "ADIFLint.ini: the next save writes the change that failed with its own (autoValidate '%s', was '%s'; nightMode '%s', was "
          "'%s')", iniValue("autoValidate").c_str(), typingNow.c_str(), iniValue("nightMode").c_str(), nightWas.c_str());
    night->_pFunc();  // both as they were: the typing check's second change put it back
    pump(0.1);
    const bool nightOn = iniValue("nightMode") == "1";  // off is written as 0 once changed, and may not have been written at first
    CHECK(iniValue("autoValidate") == typingWas && nightOn == (nightWas == "1"), "ADIFLint.ini: both settings as they were after "
          "(autoValidate '%s', was '%s'; nightMode '%s', was '%s')", iniValue("autoValidate").c_str(), typingWas.c_str(),
          iniValue("nightMode").c_str(), nightWas.c_str());
}

}  // namespace shell
