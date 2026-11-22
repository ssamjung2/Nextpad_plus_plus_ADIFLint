// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' checks: its search (a setting found on its page, Map Display's in their groups, the Tab order), its switches and pages, the
// sidebar's order, Database; the first run's welcome and Your Station; the Accounts list (cards, pills, sign-in tests, Add, reorder,
// Off and On); the country file updated (the run's partial country table from then on); the LoTW users list.
//
// Needs:    Enrich Log's window, for the accounts' effect on Find Data (EnrichLog's ew, findData and choose).

#import "Harness.h"
#import "Parts.h"

namespace settings {

// Settings as the first run's NPPN_READY leaves it: made and shown with its welcome, a moment after READY. In the whole run the
// shell's checks come first, and it is there by then.
static void welcomeMade() { waitUntil([] { return windowIdentified(@"settings.window") != nil; }); }

#pragma mark - Search, switches and pages

void search() {
    welcomeMade();
    NSWindow *setW = windowIdentified(@"settings.window");
    NSSearchField *search = (NSSearchField *)viewWithIdentifier(setW.contentView.superview, @"settings.search");
    NSRect searchRect = [search convertRect:search.bounds toView:nil];
    CHECK(setW.titlebarAccessoryViewControllers.count > 0 && NSWidth(searchRect) > 120 && NSHeight(searchRect) > 10 &&
              NSMinY(searchRect) >= NSMaxY(setW.contentView.frame) - 1,
          "the search field is in the title bar at the top right, with room to type (%s)", NSStringFromRect(searchRect).UTF8String);
    search.stringValue = @"ADIF version";
    [search sendAction:search.action to:search.target];
    NSView *editorPage = viewWithIdentifier(setW.contentView, @"settings.page.editor");
    bool editorFound = !editorPage.hidden && viewWithIdentifier(editorPage, @"settings.adifversion") != nil;
    search.stringValue = @"PSKReporter";
    [search sendAction:search.action to:search.target];
    NSView *spotsPage = viewWithIdentifier(setW.contentView, @"settings.page.spot-sources");
    bool spotsFound = !spotsPage.hidden && viewWithIdentifier(spotsPage, @"settings.spots.psk") != nil;
    {  // Map Display's settings are found where they are, in its groups (always open): Grey line shows its page, its switch in
       // view in the Sun group, and the keyboard can reach it (in the window's Tab order, and it takes the keyboard). The cards'
       // old memory, mapStyleGroupsOpen, is never written (reserved): none in this run's ini. The search put back as it was.
        NSView *displayPage = viewWithIdentifier(setW.contentView, @"settings.page.map-display");
        NSView *sunGroup = viewWithIdentifier(displayPage, @"settings.mapdisplay.sun");
        NSSwitch *greySwitch = (NSSwitch *)viewWithIdentifier(displayPage, @"settings.mapdisplay.greyLine");
        std::string openWas = mapDisplayGroupsOpen(tmp);
        search.stringValue = @"Grey line";
        [search sendAction:search.action to:search.target];
        [setW.contentView layoutSubtreeIfNeeded];
        NSClipView *clip = greySwitch.enclosingScrollView.contentView;
        NSRect seen = [clip convertRect:clip.bounds toView:nil], at = [greySwitch convertRect:greySwitch.bounds toView:nil];
        bool shown = displayPage && !displayPage.hidden && [greySwitch isKindOfClass:NSSwitch.class] && !greySwitch.hiddenOrHasHiddenAncestor &&
                     [greySwitch isDescendantOf:sunGroup] && clip && NSContainsRect(seen, at) &&
                     ((NSButton *)viewWithIdentifier(setW.contentView, @"settings.nav.map-display")).state == NSControlStateValueOn;
        // The Tab order as AppKit makes it (recalculateKeyViewLoop), then the window's own links put back, and the first
        // responder put back (a field being edited, its field editor's field), so that what follows finds Settings as it was: a
        // window shown again starts at the first key view of its loop.
        NSMutableArray<NSView *> *all = [NSMutableArray array];
        collect(setW.contentView.superview, NSView.class, all);
        NSMapTable<NSView *, NSView *> *links = [NSMapTable strongToStrongObjectsMapTable];
        for (NSView *v in all)
            if (v.nextKeyView) [links setObject:v.nextKeyView forKey:v];
        [setW recalculateKeyViewLoop];
        bool inTabOrder = false;
        NSView *k = setW.contentView;
        for (int step = 0; k && step < 5000 && !inTabOrder; ++step) {
            inTabOrder = k == greySwitch;
            k = k.nextKeyView;
            if (k == setW.contentView) break;
        }
        for (NSView *v in all) v.nextKeyView = [links objectForKey:v];
        NSResponder *frWas = setW.firstResponder;
        bool takes = !greySwitch.refusesFirstResponder && [setW makeFirstResponder:greySwitch] && setW.firstResponder == greySwitch;
        bool editing = [frWas isKindOfClass:NSTextView.class] && ((NSTextView *)frWas).fieldEditor;
        [setW makeFirstResponder:editing ? (NSResponder *)((NSTextView *)frWas).delegate : frWas];
        CHECK(shown && inTabOrder && takes && openWas.empty() && mapDisplayGroupsOpen(tmp).empty(),
              "Search: Grey line shows Map Display, its switch in view in the Sun group (%d), the keyboard can reach it (Tab order %d, "
              "takes it %d); mapStyleGroupsOpen never written ('%s', was '%s')",
              shown, inTabOrder, takes, mapDisplayGroupsOpen(tmp).c_str(), openWas.c_str());
        search.stringValue = @"PSKReporter";
        [search sendAction:search.action to:search.target];
    }
    NSArray<NSString *> *categories = @[ @"station", @"profiles", @"editor", @"application", @"accounts", @"applications", @"sync", @"database",
                                         @"map", @"map-display", @"data", @"pota", @"spot-sources" ];
    bool sidebarComplete = true;
    bool sidebarSized = true;
    for (NSString *category in categories) {
        NSButton *button = (NSButton *)viewWithIdentifier(setW.contentView, [@"settings.nav." stringByAppendingString:category]);
        sidebarComplete &= button != nil && viewWithIdentifier(setW.contentView, [@"settings.page." stringByAppendingString:category]) != nil;
        sidebarSized &= button && NSWidth(button.frame) > 0;
    }
    CHECK(sidebarComplete && editorFound && spotsFound,
          "Settings sidebar: six dedicated categories and search navigates to matching editor and spot-source settings (complete %d, editor %d, spots %d; card anywhere %d, editor hidden %d, feedback '%s')",
          sidebarComplete, editorFound, spotsFound, viewWithIdentifier(setW.contentView, @"settings.adifversion") != nil, editorPage.hidden,
          ((NSTextField *)viewWithIdentifier(setW.contentView, @"settings.search.feedback")).stringValue.UTF8String);
    NSView *settingsRoot = viewWithIdentifier(setW.contentView, @"settings");
    NSView *sidebar = viewWithIdentifier(setW.contentView, @"settings.sidebar");
    NSButton *stationNav = (NSButton *)viewWithIdentifier(setW.contentView, @"settings.nav.station");
    NSButton *editorNav = (NSButton *)viewWithIdentifier(setW.contentView, @"settings.nav.editor");
    CHECK(sidebarSized, "Settings sidebar category labels have visible widths (content %.1f, root %.1f, sidebar %.1f, Station %.1f, Editor %.1f)",
          NSWidth(setW.contentView.bounds), NSWidth(settingsRoot.frame), NSWidth(sidebar.frame),
          NSWidth(stationNav.frame), NSWidth(editorNav.frame));
    {  // Every switch in Settings is the one size: the mini one the cards use, rows and cards alike (Map Display's 14 among them,
       // its checkboxes before Settings' own look).
        NSMutableArray *switches = [NSMutableArray array], *display = [NSMutableArray array];
        collect(setW.contentView, NSSwitch.class, switches);
        collect(viewWithIdentifier(setW.contentView, @"settings.page.map-display"), NSSwitch.class, display);
        NSMutableArray *other = [NSMutableArray array];
        for (NSSwitch *s in switches)
            if (s.controlSize != NSControlSizeMini) [other addObject:s.identifier ?: s.accessibilityLabel ?: @"(unnamed)"];
        CHECK(switches.count >= 24 && display.count == 14 && other.count == 0,
              "Settings: all %zu switches are the mini size (Map Display's %zu); not: %s", (size_t)switches.count, (size_t)display.count,
              [other componentsJoinedByString:@", "].UTF8String);
    }
    {  // The switch rows (toggleRow: a setting's name, then its switch), Editor's seven and Map Display's 14: each switch named by
       // its row's name for VoiceOver, and the name read by search however it wraps (the search's own results: one is the row's
       // switch); then two found by searching, each shown in view on its page; and an explanation (it wraps) still not found by its
       // words.
        id finder = search.target;  // Settings' search: its results, settingsResultsFor: (each its page, control, title and place)
        auto finds = [&](NSString *query, NSView *control) {
            SEL results = NSSelectorFromString(@"settingsResultsFor:");
            for (NSArray<NSString *> *r : ((NSArray * (*)(id, SEL, NSString *)) objc_msgSend)(finder, results, query))
                if (control.identifier.length && [r[1] isEqualToString:control.identifier]) return true;
            return false;
        };
        struct Row {
            NSStackView *row;
            NSTextField *name;
            NSSwitch *toggle;
        };
        auto rowsOf = [&](NSString *page) {
            std::vector<Row> out;
            NSMutableArray *found = [NSMutableArray array];
            collect(viewWithIdentifier(setW.contentView, page), NSSwitch.class, found);
            for (NSSwitch *t in found) {
                NSStackView *row = [t.superview isKindOfClass:NSStackView.class] ? (NSStackView *)t.superview : nil;
                NSTextField *name = (NSTextField *)row.arrangedSubviews.firstObject;
                if (row && [name isKindOfClass:NSTextField.class] && !name.editable) out.push_back({row, name, t});
            }
            return out;
        };
        const std::vector<Row> editorRows = rowsOf(@"settings.page.editor"), displayRows = rowsOf(@"settings.page.map-display");
        std::string unnamed, unread;
        int wraps = 0;
        for (const std::vector<Row> *rows : {&editorRows, &displayRows})
            for (const Row &r : *rows) {
                NSString *name = r.name.stringValue;
                if (![r.toggle.accessibilityLabel isEqualToString:name])
                    unnamed += std::string(" ") + name.UTF8String + " (" + (r.toggle.accessibilityLabel.UTF8String ?: "none") + ");";
                if (!finds(name, r.toggle)) unread += std::string(" ") + name.UTF8String + ";";
                wraps += r.name.lineBreakMode == NSLineBreakByWordWrapping;
            }
        CHECK(editorRows.size() == 7 && displayRows.size() == 14 && unnamed.empty(),
              "Settings' switch rows: Editor's %zu and Map Display's %zu switches each named for VoiceOver by its row's name (not:%s)",
              editorRows.size(), displayRows.size(), unnamed.empty() ? " none" : unnamed.c_str());
        CHECK(editorRows.size() == 7 && displayRows.size() == 14 && unread.empty() && wraps == 21,
              "Settings' search reads each switch row's name, which wraps (%d of 21): Editor's and Map Display's found by their names "
              "(not:%s)",
              wraps, unread.empty() ? " none" : unread.c_str());
        auto shownInView = [&](NSString *query, NSString *page) {  // searched for: its page shown, the row with that name in view
            search.stringValue = query;
            [search sendAction:search.action to:search.target];
            [setW.contentView layoutSubtreeIfNeeded];
            NSView *p = viewWithIdentifier(setW.contentView, page);
            for (const std::vector<Row> *rows : {&editorRows, &displayRows})
                for (const Row &r : *rows) {
                    if (![r.name.stringValue isEqualToString:query]) continue;
                    NSClipView *clip = r.name.enclosingScrollView.contentView;
                    NSRect seen = [clip convertRect:clip.bounds toView:nil], at = [r.name convertRect:r.name.bounds toView:nil];
                    return p && !p.hidden && [r.name isDescendantOf:p] && !r.name.hiddenOrHasHiddenAncestor && clip &&
                           NSContainsRect(seen, at);
                }
            return false;
        };
        bool colour = shownInView(@"Colour ADIF syntax", @"settings.page.editor");
        bool hatch = shownInView(@"Hatch what isn't confirmed", @"settings.page.map-display");
        NSTextField *feedback = (NSTextField *)viewWithIdentifier(setW.contentView, @"settings.search.feedback");
        search.stringValue = @"ADIF's XML form";  // Editor's ADX explanation: "ADX is ADIF's XML form. With this on, ..."
        [search sendAction:search.action to:search.target];
        NSString *explanation = [feedback.stringValue copy];
        CHECK(colour && hatch && [explanation isEqualToString:@"No matching settings."],
              "Search: Colour ADIF syntax shows Editor, its row in view (%d); Hatch what isn't confirmed shows Map Display, its row in "
              "view (%d); an explanation's words, ADIF's XML form, find nothing (%s)",
              colour, hatch, explanation.UTF8String);
        search.stringValue = @"PSKReporter";
        [search sendAction:search.action to:search.target];
    }
    {  // The sidebar's order: Preferences after Editor, Map and Map Display after Database, then Data and POTA; Accounts named Online Accounts.
        NSMutableArray<NSString *> *order = [NSMutableArray array];
        std::function<void(NSView *)> navs = [&](NSView *v) {
            if ([v.identifier hasPrefix:@"settings.nav."]) [order addObject:[v.identifier substringFromIndex:13]];
            for (NSView *k in v.subviews) navs(k);
        };
        navs(sidebar);
        NSString *accountsTitle = ((NSButton *)viewWithIdentifier(setW.contentView, @"settings.nav.accounts")).title ?: @"";
        CHECK([[order componentsJoinedByString:@","] isEqualToString:[categories componentsJoinedByString:@","]] &&
                  [accountsTitle isEqualToString:@"Online Accounts"],
              "the sidebar's order: %s; Accounts is %s", [order componentsJoinedByString:@","].UTF8String, accountsTitle.UTF8String);
        // POTA Parks shows on Data and on POTA: its card goes to the page open.
        [(NSButton *)viewWithIdentifier(setW.contentView, @"settings.nav.data") performClick:nil];
        bool parksOnData = viewWithIdentifier(viewWithIdentifier(setW.contentView, @"settings.page.data"), @"settings.pota") != nil;
        [(NSButton *)viewWithIdentifier(setW.contentView, @"settings.nav.pota") performClick:nil];
        bool parksOnPota = viewWithIdentifier(viewWithIdentifier(setW.contentView, @"settings.page.pota"), @"settings.pota") != nil;
        CHECK(parksOnData && parksOnPota, "POTA Parks is on Data (%d) and on POTA (%d)", parksOnData, parksOnPota);
        // Preferences: Night Mode's switch; Editor: the Record Panel's.
        [(NSButton *)viewWithIdentifier(setW.contentView, @"settings.nav.application") performClick:nil];
        NSSwitch *night = (NSSwitch *)viewWithIdentifier(setW.contentView, @"settings.night.switch");
        night.state = NSControlStateValueOn;
        [night sendAction:night.action to:night.target];
        pump(0.1);
        bool nightOn = H.checks[(uintptr_t)byName["Night Mode"]->_cmdID] == 1;
        // Every window of the application, not only ADIF Lint's: one the host opens now (as Nextpad++'s editor) turns red.
        NSWindow *hostWindow = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 120) styleMask:NSWindowStyleMaskTitled
                                                             backing:NSBackingStoreBuffered defer:NO];
        hostWindow.releasedWhenClosed = NO;
        hostWindow.appearance = [NSAppearance appearanceNamed:NSAppearanceNameAqua];  // its own, to be kept
        [hostWindow orderFront:nil];
        pump(1.3);
        bool hostRed = hostWindow.contentView.contentFilters.count > 0 &&
                       [hostWindow.appearance.name isEqualToString:NSAppearanceNameDarkAqua];
        // And ADIF Lint's popovers: an info button's details, shown now, are red too (the sweep skips popovers' windows).
        NSButton *info = nil;
        std::function<void(NSView *)> seekInfo = [&](NSView *v) {
            if (!info && [NSStringFromClass(v.class) isEqualToString:@"ADIFInfoButton"] && !v.hiddenOrHasHiddenAncestor) info = (NSButton *)v;
            for (NSView *k in v.subviews) seekInfo(k);
        };
        seekInfo(setW.contentView);
        [info performClick:nil];
        pump(0.2);
        NSPopover *details = info ? [info valueForKey:@"popover"] : nil;
        bool detailsRed = details.shown && details.contentViewController.view.contentFilters.count > 0 &&
                          [details.appearance.name isEqualToString:NSAppearanceNameDarkAqua];
        night.state = NSControlStateValueOff;
        [night sendAction:night.action to:night.target];
        pump(0.1);
        CHECK(nightOn && H.checks[(uintptr_t)byName["Night Mode"]->_cmdID] == 0, "Night Mode, switched on and off in Preferences");
        CHECK(hostRed && hostWindow.contentView.contentFilters.count == 0 && [hostWindow.appearance.name isEqualToString:NSAppearanceNameAqua],
              "Night Mode: a host window opened while it is on turns red, and gets its own look back after");
        CHECK(detailsRed && details.contentViewController.view.contentFilters.count == 0 && !details.appearance,
              "Night Mode: an info button's popover, shown while it is on, is red, and plain again after (%s)",
              !info ? "no info button on the page" : !details ? "no popover" : "its tint");
        [info performClick:nil];  // its details away again
        pump(0.2);
        [hostWindow orderOut:nil];
        // Slow Network Connection: on, the heavy downloads wait (Map Detail's, here), with the reason; off again after.
        NSSwitch *slow = (NSSwitch *)viewWithIdentifier(setW.contentView, @"settings.slownet.switch");
        slow.state = NSControlStateValueOn;
        [slow sendAction:slow.action to:slow.target];
        NSString *slowIni = @(::ini().c_str());
        bool slowKept = [slowIni containsString:@"slowNetwork=1\n"];
        slow.state = NSControlStateValueOff;
        [slow sendAction:slow.action to:slow.target];
        CHECK(slow && slowKept && ![@(::ini().c_str()) containsString:@"slowNetwork=1"],
              "Slow Network Connection: a switch in Preferences, kept while on");
        [setW.contentView layoutSubtreeIfNeeded];
        snapshot(setW, "settings-preferences");
        NSSwitch *recordPanel = (NSSwitch *)viewWithIdentifier(setW.contentView, @"settings.recordpanel.switch");
        recordPanel.state = NSControlStateValueOn;
        [recordPanel sendAction:recordPanel.action to:recordPanel.target];
        pump(0.1);
        bool panelOn = H.checks[(uintptr_t)byName["Record Panel"]->_cmdID] == 1;
        recordPanel.state = NSControlStateValueOff;
        [recordPanel sendAction:recordPanel.action to:recordPanel.target];
        pump(0.1);
        CHECK(recordPanel && panelOn && H.checks[(uintptr_t)byName["Record Panel"]->_cmdID] == 0, "the Record Panel, shown and hidden from Editor");
        // Keyboard Shortcuts: Add gives Log Table Control-Option-T, keys typed in its sheet; another command can't
        // have it too; Remove takes it off.
        auto shortcutSheet = [&](NSString *command, NSString *keys, NSEventModifierFlags modifiers) {
            [(NSButton *)viewWithIdentifier(setW.contentView, @"settings.keyboard.add") performClick:nil];
            pump(0.2);
            NSWindow *sheet = setW.attachedSheet;
            [(NSPopUpButton *)viewWithIdentifier(sheet.contentView, @"settings.keyboard.command") selectItemWithTitle:command];
            NSEvent *e = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:modifiers timestamp:0
                                      windowNumber:sheet.windowNumber context:nil characters:keys charactersIgnoringModifiers:keys
                                         isARepeat:NO keyCode:0];
            [(NSView *)viewWithIdentifier(sheet.contentView, @"settings.keyboard.recorder") keyDown:e];
            [(NSButton *)viewWithIdentifier(sheet.contentView, @"settings.keyboard.set") performClick:nil];
            pump(0.1);
            return sheet;
        };
        const NSEventModifierFlags ctrlOpt = NSEventModifierFlagControl | NSEventModifierFlagOption;
        shortcutSheet(@"Log Table...", @"t", ctrlOpt);
        NSMenuItem *tableItem = nil;
        std::function<void(NSMenu *)> seek = [&](NSMenu *menu) {
            for (NSMenuItem *mi in menu.itemArray) {
                if ([mi.title isEqualToString:@"Log Table..."]) tableItem = mi;
                if (mi.submenu) seek(mi.submenu);
            }
        };
        seek(pluginMenu);
        NSTableView *kbTable = (NSTableView *)viewWithIdentifier(setW.contentView, @"settings.keyboard.table");
        NSInteger kbRows = [kbTable.dataSource numberOfRowsInTableView:kbTable];
        NSString *kbIni = @(::ini().c_str());
        CHECK(!setW.attachedSheet && [tableItem.keyEquivalent isEqualToString:@"t"] && (tableItem.keyEquivalentModifierMask & ctrlOpt) == ctrlOpt &&
                  kbRows >= 1 && [kbIni containsString:@"shortcut.Log Table...="],
              "Keyboard Shortcuts: Log Table gets Control-Option-T, listed (%ld rows) and kept", (long)kbRows);
        // Kept: restored on the menu item when the plugin starts (or the menus are rebuilt), whatever the item had.
        tableItem.keyEquivalent = @"";
        tableItem.keyEquivalentModifierMask = 0;
        [[NSNotificationCenter defaultCenter] postNotificationName:@"NPPLocalizationChanged" object:nil];
        pump(0.1);
        CHECK([tableItem.keyEquivalent isEqualToString:@"t"] && (tableItem.keyEquivalentModifierMask & ctrlOpt) == ctrlOpt,
              "the kept shortcut is restored on the menu (%s)", tableItem.keyEquivalent.UTF8String);
        NSWindow *again = shortcutSheet(@"Log Summary...", @"t", ctrlOpt);
        NSString *clash = ((NSTextField *)viewWithIdentifier(again.contentView, @"settings.keyboard.problem")).stringValue ?: @"";
        CHECK(setW.attachedSheet && [clash containsString:@"Log Table..."] && [clash containsString:@"uses it already"],
              "the same shortcut for another command is refused: %s", clash.UTF8String);
        [(NSButton *)viewWithIdentifier(again.contentView, @"settings.keyboard.cancel") performClick:nil];
        pump(0.1);
        for (NSInteger r = 0; r < [kbTable.dataSource numberOfRowsInTableView:kbTable]; ++r)
            if ([[(NSTextField *)[kbTable.delegate tableView:kbTable viewForTableColumn:kbTable.tableColumns[0] row:r] stringValue] isEqualToString:@"Log Table..."])
                [kbTable selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)r] byExtendingSelection:NO];
        [(NSButton *)viewWithIdentifier(setW.contentView, @"settings.keyboard.remove") performClick:nil];
        pump(0.1);
        CHECK(tableItem.keyEquivalent.length == 0 && !setW.attachedSheet, "Remove takes Log Table's shortcut off");
        // Database: a local logbook added, named, filled from the open log and exported; spots recorded and kept
        // a week; a backup made, the logbook deleted, and the backup restored.
        [(NSButton *)viewWithIdentifier(setW.contentView, @"settings.nav.database") performClick:nil];
        NSView *dbPage = viewWithIdentifier(setW.contentView, @"settings.page.database");
        CHECK(dbPage && !dbPage.hidden && viewWithIdentifier(dbPage, @"settings.database.none") &&
                  viewWithIdentifier(dbPage, @"settings.db.card.db.spots") && viewWithIdentifier(dbPage, @"settings.db.card.db.backup"),
              "Database: no logbook yet; Recorded Spots and Backup & Restore");
        [(NSButton *)viewWithIdentifier(dbPage, @"settings.database.add") performClick:nil];
        pump(0.1);
        NSTextField *bookName = (NSTextField *)viewWithIdentifier(dbPage, @"settings.db.book.1.name");
        CHECK([bookName.stringValue isEqualToString:@"New Logbook"], "Add makes a logbook, its card open to name it (%s)", bookName.stringValue.UTF8String);
        bookName.stringValue = @"Home";
        [(NSButton *)viewWithIdentifier(dbPage, @"settings.db.book.1.rename") performClick:nil];
        pump(0.1);
        NSView *bookCard = viewWithIdentifier(dbPage, @"settings.db.card.db.book.1");
        CHECK(bookCard && labelContaining(bookCard, @"Home") != nil, "renamed Home");
        [(NSButton *)viewWithIdentifier(dbPage, @"settings.db.book.1.addlog") performClick:nil];
        pump(0.1);
        NSString *added = ((NSTextField *)viewWithIdentifier(dbPage, @"settings.db.status.db.book.1")).stringValue ?: @"";
        CHECK([added containsString:@" from "], "the open log's QSOs added: %s", added.UTF8String);
        NSString *dbOut = [tmp stringByAppendingPathComponent:@"dbout"];
        [[NSFileManager defaultManager] createDirectoryAtPath:dbOut withIntermediateDirectories:YES attributes:nil error:nil];
        setenv("ADIFLINT_TEST_SAVE_DIR", dbOut.UTF8String, 1);
        [(NSButton *)viewWithIdentifier(dbPage, @"settings.db.book.1.export") performClick:nil];
        NSString *exported = [NSString stringWithContentsOfFile:[dbOut stringByAppendingPathComponent:@"Home.adi"] encoding:NSUTF8StringEncoding error:nil];
        CHECK([exported containsString:@"<PROGRAMID:9>ADIF Lint"] && [exported containsString:@"<EOH>"], "exported as Home.adi");
        NSSwitch *recordSw = (NSSwitch *)viewWithIdentifier(dbPage, @"settings.db.spots.switch");
        recordSw.state = NSControlStateValueOn;
        [recordSw sendAction:recordSw.action to:recordSw.target];
        NSPopUpButton *keep = (NSPopUpButton *)viewWithIdentifier(dbPage, @"settings.db.spots.keep");
        [keep selectItemWithTitle:@"7 days"];
        [keep sendAction:keep.action to:keep.target];
        pump(0.1);
        NSString *dbIni = @(::ini().c_str());
        CHECK([dbIni containsString:@"dbRecordSpots=1\n"] && [dbIni containsString:@"dbKeepSpotDays=7\n"], "spots recorded, kept a week");
        recordSw.state = NSControlStateValueOff;
        [recordSw sendAction:recordSw.action to:recordSw.target];
        [(NSButton *)viewWithIdentifier(dbPage, @"settings.db.backup.now") performClick:nil];
        NSString *backupFile = nil;
        for (NSString *f in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dbOut error:nil])
            if ([f hasSuffix:@".sqlite"]) backupFile = [dbOut stringByAppendingPathComponent:f];
        unsetenv("ADIFLINT_TEST_SAVE_DIR");
        setenv("ADIFLINT_TEST_CONFIRM", "1", 1);
        [(NSButton *)viewWithIdentifier(dbPage, @"settings.db.book.1.delete") performClick:nil];
        pump(0.1);
        bool deleted = viewWithIdentifier(dbPage, @"settings.db.card.db.book.1") == nil;
        if (backupFile) setenv("ADIFLINT_TEST_OPEN_FILE", backupFile.UTF8String, 1);
        [(NSButton *)viewWithIdentifier(dbPage, @"settings.db.backup.restore") performClick:nil];
        unsetenv("ADIFLINT_TEST_OPEN_FILE");
        unsetenv("ADIFLINT_TEST_CONFIRM");
        pump(0.1);
        NSString *restored = ((NSTextField *)viewWithIdentifier(dbPage, @"settings.db.status.db.backup")).stringValue ?: @"";
        CHECK(backupFile && deleted && viewWithIdentifier(dbPage, @"settings.db.card.db.book.1") && [restored hasPrefix:@"Restored from"],
              "backed up, deleted, restored: %s", restored.UTF8String);
        [(NSButton *)viewWithIdentifier(dbPage, @"settings.db.backup.check") performClick:nil];
        NSString *checked = ((NSTextField *)viewWithIdentifier(dbPage, @"settings.db.status.db.backup")).stringValue ?: @"";
        CHECK([checked containsString:@"sound"], "checked and compacted: %s", checked.UTF8String);
        [setW.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(setW.contentView) == 0, "Database does not overlap");
        snapshot(setW, "settings-database");
    }
    search.stringValue = @"";
    [search sendAction:search.action to:search.target];
}

#pragma mark - The welcome and Your Station

void welcome() {   // The welcome: Settings, with Your Station at the top.
    pump(0.2);
    NSWindow *sw = settingsWindow();
    NSButton *stationNav = sw ? (NSButton *)viewWithIdentifier(sw.contentView, @"settings.nav.station") : nil;
    [stationNav performClick:nil];
    NSString *welcome = sw ? labelContaining(sw.contentView, @"Welcome to ADIF Lint") : nil;
    NSView *welcomeView = sw ? viewWithIdentifier(sw.contentView, @"settings.welcome") : nil;
    NSView *stationPage = sw ? viewWithIdentifier(sw.contentView, @"settings.page.station") : nil;
    CHECK(sw.visible && welcome != nil && welcomeView && !welcomeView.hidden && stationPage && !stationPage.hidden,
          "first run: Settings opens with a welcome (window=%d, page=%d, welcome=%d)",
          sw.visible, stationPage && !stationPage.hidden, welcomeView && !welcomeView.hidden);
    if (sw) {
        [sw.contentView layoutSubtreeIfNeeded];
        snapshot(sw, "settings-welcome");
        CHECK(overlaps(sw.contentView) == 0, "Settings does not overlap (%d)", overlaps(sw.contentView));
    }
    // Your Station: saved upper case; a bad grid is refused.
    NSMutableArray *fields = [NSMutableArray array];
    collect(sw.contentView, NSTextField.class, fields);
    NSTextField *callField = nil, *gridField = nil;
    for (NSTextField *f in fields) {
        if ([f.placeholderString isEqualToString:@"e.g. KW9D"]) callField = f;
        if ([f.placeholderString isEqualToString:@"e.g. EN52"]) gridField = f;
    }
    NSButton *save = sw ? findButton(sw.contentView, @"Save") : nil;  // the first Save: Your Station's
    callField.stringValue = @"kw9d";
    gridField.stringValue = @"EN5";
    [save performClick:nil];
    NSTextField *stationStatus = (NSTextField *)viewWithIdentifier(sw.contentView, @"settings.station.status");
    CHECK(labelContaining(sw.contentView, @"Maidenhead locator") != nil,
          "a bad grid is refused (status=%s hidden=%d)", stationStatus.stringValue.UTF8String, stationStatus.hidden);
    gridField.stringValue = @"en52";
    [save performClick:nil];
    NSString *ini = @(::ini().c_str());
    CHECK([ini containsString:@"stationCall=KW9D\n"] && [ini containsString:@"stationGrid=EN52\n"] &&
              [ini containsString:@"firstRunDone=1\n"],
          "Your Station saved: %s", ini.UTF8String);
    callField.stringValue = @"";  // later tests log into logs that name their own station
    gridField.stringValue = @"";
    [save performClick:nil];
    closeSettings();
}

#pragma mark - Accounts

// Settings: accounts, one card each in the Accounts list
void accounts() {
    using namespace enrichlog;
    run("Settings...");
    NSWindow *sw = settingsWindow();
    CHECK(sw != nil, "Settings window created");
    if (sw) {
        openSettingsGroup(sw, @"settings.accounts");
        NSString *(^iniText)(void) = ^{
            return @(::ini().c_str());
        };
        NSString *accountsPath = [tmp stringByAppendingPathComponent:@"ADIFLint-integrations.json"];
        // The accounts file, as "id[:LABEL][(off)]" in its order.
        NSString *(^accountsOrder)(void) = ^NSString * {
            NSData *d = [NSData dataWithContentsOfFile:accountsPath];
            id json = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
            NSMutableArray *out = [NSMutableArray array];
            for (NSDictionary *a in [json isKindOfClass:NSDictionary.class] ? json[@"accounts"] : @[])
                [out addObject:[NSString stringWithFormat:@"%@%@%@", a[@"integration"], a[@"label"] ? [@":" stringByAppendingString:a[@"label"]] : @"",
                                                          [a[@"enabled"] boolValue] ? @"" : @"(off)"]];
            return [out componentsJoinedByString:@" "];
        };
        NSString *accountsFile = [NSString stringWithContentsOfFile:accountsPath encoding:NSUTF8StringEncoding error:nil] ?: @"";
        CHECK([accountsOrder() isEqualToString:@"qrz-xml hamqth lotw qrz-logbook clublog eqsl tqsl wrl hrdlog qrzcq clubsota eqsl-info "
                                               @"dxqso dxqso-vendor openhamclock wavelog qrzcq-log"] &&
                  [accountsFile containsString:@"\"schemaVersion\": 1"] && [accountsFile containsString:@"accounts.schema.json"] &&
                  ![accountsFile containsString:@"TEST"] && ![iniText() containsString:@"accounts="],
              "the accounts are kept in ADIFLint-integrations.json, in order, with no credential, not in ADIFLint.ini: %s",
              accountsOrder().UTF8String);
        SettingsRow qrz = settingsRow(sw, 0), lotw = settingsRow(sw, 2);
        CHECK(qrz.user && qrz.secret && qrz.pill && lotw.secret, "a card per account, with username, password and status pill");
        CHECK([qrz.title.stringValue isEqualToString:@"QRZ.com"] && [settingsRow(sw, 1).title.stringValue isEqualToString:@"HamQTH"] &&
                  [lotw.title.stringValue isEqualToString:@"LoTW"],
              "cards titled by account, in the list's order");
        NSStackView *list = (NSStackView *)viewWithIdentifier(sw.contentView, @"settings.accounts.list");
        CHECK(list && !viewWithIdentifier(sw.contentView, @"settings.account.tqsl"),
              "TQSL's old password is not an account: each profile's certificate keeps its passphrase");
        // Each card's pills: what the service does in ADIF Lint, each ready (0), in use (1), needing something (2) or off (3).
        auto capability = [&](NSInteger source, NSString *name) -> NSView * {
            NSView *box = settingsRow(sw, source).box;
            return box ? viewWithIdentifier(box, [@"account.capability." stringByAppendingString:name]) : nil;
        };
        auto stateOf = [&](NSView *pill) { return pill ? [[pill valueForKey:@"state"] integerValue] : -1L; };
        auto titleOf = [&](NSView *pill) { return pill ? (NSString *)[pill valueForKey:@"title"] : @""; };
        auto pillsOf = [&](NSInteger source) {
            NSMutableArray *names = [NSMutableArray array];
            NSView *row = settingsRow(sw, source).box ? viewWithIdentifier(settingsRow(sw, source).box, @"account.capabilities") : nil;
            for (NSView *v in row.subviews) [names addObject:titleOf(v)];
            return [names componentsJoinedByString:@" "];
        };
        // "Used for lookup": the Lookup pill of the first callbook account that is on, in green.
        auto lookupShown = [&](NSInteger source) {
            NSView *pill = capability(source, @"callbook.lookup");
            return pill && stateOf(pill) == 1 && [titleOf(pill) isEqualToString:@"Used for lookup"];
        };
        CHECK(lookupShown(0) && !lookupShown(1) && [titleOf(capability(1, @"callbook.lookup")) isEqualToString:@"Lookup"] &&
                  [capability(1, @"callbook.lookup").toolTip containsString:@"Look up uses QRZ.com, above it"],
              "Used for lookup: QRZ.com, the first callbook account; HamQTH's Lookup says so (%s)",
              capability(1, @"callbook.lookup").toolTip.UTF8String);
        CHECK([pillsOf(0) isEqualToString:@"Used for lookup"] && [pillsOf(1) isEqualToString:@"Lookup Upload"] &&
                  [pillsOf(3) isEqualToString:@"Upload Download Confirmations"] && [pillsOf(6) isEqualToString:@"Upload Download Confirmations"] &&
                  [pillsOf(2) isEqualToString:@"Upload Download Confirmations Awards"] && [pillsOf(4) isEqualToString:@"Upload"],
              "each card's pills say what it does: QRZ.com %s; HamQTH %s; QRZ.com Logbook %s; eQSL %s; LoTW %s; Club Log %s", pillsOf(0).UTF8String,
              pillsOf(1).UTF8String, pillsOf(3).UTF8String, pillsOf(6).UTF8String, pillsOf(2).UTF8String, pillsOf(4).UTF8String);
        CHECK(stateOf(capability(3, @"logbook.upload")) == 0 && [capability(3, @"logbook.import").toolTip hasPrefix:@"Import from QRZ.com Logbook downloads"] &&
                  [capability(2, @"logbook.upload").toolTip containsString:@"TQSL"],
              "ready, each saying where ADIF Lint does it (LoTW's upload is TQSL's: %s)", capability(2, @"logbook.upload").toolTip.UTF8String);
        // The services added with the catalog: what each does in this version, or that it signs in only for now.
        auto pillsOfId = [&](NSString *ident) {
            NSMutableArray *names = [NSMutableArray array];
            NSView *box = accountRow(sw, [@"settings.account." stringByAppendingString:ident]).box;
            NSView *row = box ? viewWithIdentifier(box, @"account.capabilities") : nil;
            for (NSView *v in row.subviews)
                [names addObject:[v respondsToSelector:@selector(title)] && [v valueForKey:@"title"] ? (NSString *)[v valueForKey:@"title"]
                                                                                                     : ((NSTextField *)v).stringValue];
            return [names componentsJoinedByString:@" "];
        };
        CHECK([pillsOfId(@"clubsota") isEqualToString:@"Upload Awards Spots Spotting"] && [pillsOfId(@"hrdlog") isEqualToString:@"Upload Spotting"] &&
                  [pillsOfId(@"openhamclock") isEqualToString:@"Map"] && [pillsOfId(@"wavelog") isEqualToString:@"Upload"] &&
                  [pillsOfId(@"eqsl-info") isEqualToString:@"Upload Download Awards"] && [pillsOfId(@"dxqso") isEqualToString:@"Upload Download"] &&
                  [pillsOfId(@"qrzcq-log") isEqualToString:@"Upload"] &&
                  [pillsOfId(@"qrzcq") isEqualToString:@"Sign-in only in this version of ADIF Lint"],
              "new services' pills: ClubsOTA %s; HRDLog.net %s; OpenHamClock %s; eQSL.info %s; DxQSO %s; QRZCQ Logbook %s; QRZCQ %s",
              pillsOfId(@"clubsota").UTF8String, pillsOfId(@"hrdlog").UTF8String, pillsOfId(@"openhamclock").UTF8String,
              pillsOfId(@"eqsl-info").UTF8String, pillsOfId(@"dxqso").UTF8String, pillsOfId(@"qrzcq-log").UTF8String, pillsOfId(@"qrzcq").UTF8String);
        // Their sign-in tests, from test data: each says what its service answered.
        auto testSignIn = [&](NSString *ident) -> std::string {
            SettingsRow row = accountRow(sw, [@"settings.account." stringByAppendingString:ident]);
            openAccount(row);
            [findButton(row.box, @"Test Sign-In") performClick:nil];
            waitUntil([&] { return ![row.pill.stringValue isEqualToString:@"Signing in..."]; });
            return std::string(row.pill.stringValue.UTF8String ?: "") + ": " + (row.pill.toolTip.UTF8String ?: "");
        };
        std::string club = testSignIn(@"clubsota"), info = testSignIn(@"eqsl-info"), dx = testSignIn(@"dxqso"), cq = testSignIn(@"qrzcq"),
                    ohc = testSignIn(@"openhamclock"), wl = testSignIn(@"wavelog");
        CHECK(club == "Signed in: ClubsOTA accepted the token (TEST)." && info == "Signed in: eQSL.info accepted the key (TEST)." &&
                  dx == "Signed in: DxQSO accepted the vendor and station tokens." && cq.find("Signed in: Signed in. QRZCQ subscription until") == 0 &&
                  ohc == "Signed in: OpenHamClock answered (test data)." && wl == "Signed in: Wavelog accepted the key; it can add QSOs.",
              "Test Sign-In: %s | %s | %s | %s | %s | %s", club.c_str(), info.c_str(), dx.c_str(), cq.c_str(), ohc.c_str(), wl.c_str());
        // DxQSO needs its vendor token: switched off, the station token's test says so.
        NSSwitch *vendorOn = (NSSwitch *)viewWithIdentifier(accountRow(sw, @"settings.account.dxqso-vendor").box, @"account.switch");
        [vendorOn performClick:nil];
        std::string noVendor = testSignIn(@"dxqso");
        [vendorOn performClick:nil];
        CHECK(noVendor.find("Sign-in failed: Add the DxQSO vendor token first") == 0, "DxQSO without its vendor token: %s", noVendor.c_str());
        // Club Log: one token, tested with a read (GET /me/usage), and nothing else needed for its Upload.
        std::string clublogSaid = testSignIn(@"clublog");
        CHECK(clublogSaid == "Signed in: Club Log accepted the token (test data)." && stateOf(capability(4, @"logbook.upload")) == 0,
              "Club Log's token test, and its Upload ready on its own: %s", clublogSaid.c_str());
        // The spot sources say what they do too: Spothole and PSKReporter always there; ClubsOTA and HRDLog.net with their
        // accounts (spotting); Configure only where a source has settings; no DX cluster node until one is added.
        NSView *spotting = viewWithIdentifier(sw.contentView, @"settings.spots.capability.clubsota.spotting");
        CHECK(spotting && [spotting.toolTip containsString:@"Spot when logging"] &&
                  viewWithIdentifier(sw.contentView, @"settings.spots.capability.spothole.spots") &&
                  viewWithIdentifier(sw.contentView, @"settings.spots.capability.psk.reports") &&
                  viewWithIdentifier(sw.contentView, @"settings.spots.capability.clubsota.spots") &&
                  viewWithIdentifier(sw.contentView, @"settings.spots.capability.hrdlog.spotting") &&
                  viewWithIdentifier(sw.contentView, @"settings.spots.chevron.spothole") &&
                  viewWithIdentifier(sw.contentView, @"settings.spots.chevron.psk") &&
                  viewWithIdentifier(sw.contentView, @"settings.spots.account.hrdlog") &&
                  ((NSSwitch *)viewWithIdentifier(sw.contentView, @"settings.spots.spothole")).controlSize == NSControlSizeMini &&
                  !viewWithIdentifier(sw.contentView, @"settings.spots.card.node.c1"),
              "Spot Sources: Spothole's Spots, PSKReporter's Reports, ClubsOTA's Spots and Spotting, HRDLog.net's Spotting (%s)",
              spotting.toolTip.UTF8String);
        snapshot(sw, "settings-accounts");
        [sw.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(sw.contentView) == 0, "Settings controls do not overlap (%d overlaps)", overlaps(sw.contentView));
        // The list scrolls when the screen is short: the last card's Remove can be scrolled into view.
        SettingsRow last = settingsRow(sw, 9);
        openAccount(last);
        NSButton *lastRemove = last.box ? findButton(last.box, @"Remove") : nil;
        [lastRemove scrollRectToVisible:lastRemove.bounds];
        [sw.contentView layoutSubtreeIfNeeded];
        NSRect lastRect = visibleInWindow(lastRemove);
        NSMutableArray *scrolls = [NSMutableArray array];
        collect(sw.contentView, NSScrollView.class, scrolls);
        CHECK(lastRemove && NSHeight(lastRect) > 0 && NSMaxY(lastRect) <= NSHeight(sw.contentView.bounds) && NSMinY(lastRect) >= 0,
              "the last section's Remove scrolls into the window (rect=%.1f,%.1f %.1fx%.1f, content=%.1f, doc=%.1f)",
              lastRect.origin.x, lastRect.origin.y, lastRect.size.width, lastRect.size.height,
              NSHeight(sw.contentView.bounds), NSHeight(((NSScrollView *)scrolls.firstObject).documentView.bounds));
        [((NSScrollView *)scrolls.firstObject).documentView scrollPoint:NSZeroPoint];
        snapshot(sw, "settings");
        CHECK([qrz.user.stringValue isEqualToString:@"TEST"] && qrz.secret.stringValue.length == 0 &&
                  [qrz.secret.placeholderString hasPrefix:@"Saved (type to replace)"],
              "saved username shown, saved password never shown");
        CHECK([qrz.pill.stringValue isEqualToString:@"Saved"], "a saved account's pill says Saved: %s", qrz.pill.stringValue.UTF8String);
        // Off keeps the credential and says so, and Look up moves on to the next callbook; On brings both back.
        NSSwitch *qrzOn = (NSSwitch *)viewWithIdentifier(qrz.box, @"account.switch");
        [qrzOn performClick:nil];
        CHECK([qrz.pill.stringValue isEqualToString:@"Off"] && [accountsOrder() hasPrefix:@"qrz-xml(off) hamqth"] && lookupShown(1) && !lookupShown(0) &&
                  stateOf(capability(0, @"callbook.lookup")) == 3,
              "switched off: the pill says Off, its Lookup is off too, the file keeps it, and Look up uses HamQTH: %s", qrz.pill.stringValue.UTF8String);
        [qrzOn performClick:nil];
        CHECK([qrz.pill.stringValue isEqualToString:@"Saved"] && lookupShown(0), "switched on again: %s", qrz.pill.stringValue.UTF8String);
        openAccount(qrz);
        [findButton(qrz.box, @"Remove") performClick:nil];
        CHECK(!accountRow(sw, @"settings.account.qrz-xml").box && ![accountsOrder() containsString:@"qrz-xml"] && lookupShown(1),
              "removed: its card leaves the list and the file, and Look up moves on to HamQTH");

        // Without an account, Find Data says where to add one.
        choose(0);
        [findData performClick:nil];
        pump(0.05);
        CHECK([labelWithLines(ew.contentView, 3) containsString:@"No QRZ.com account yet. Add one in Settings"],
              "no account: %s", labelWithLines(ew.contentView, 3).UTF8String);

        sw = settingsWindow();
        [sw makeKeyAndOrderFront:nil];
        // Add: a sheet of the services that can be set up, as cards: those with no account, and those with one for each logbook.
        NSButton *add = (NSButton *)viewWithIdentifier(sw.contentView, @"settings.accounts.add");
        [add performClick:nil];
        pump(0.1);
        NSWindow *sheet = sw.attachedSheet;
        auto addRow = [&](NSString *ident) -> NSButton * {
            return sw.attachedSheet ? (NSButton *)viewWithIdentifier(sw.attachedSheet.contentView, [@"accounts.add." stringByAppendingString:ident]) : nil;
        };
        CHECK(sheet && [sheet.identifier isEqualToString:@"settings.accounts.add.window"] && addRow(@"qrz-xml") && addRow(@"lotw") &&
                  addRow(@"qrz-logbook") && !addRow(@"clublog") && !addRow(@"hrdlog") && !addRow(@"tqsl"),
              "Add opens a sheet offering the removed QRZ.com, and the logs of QRZ.com Logbook and LoTW, not the set-up ones");
        if (sheet) {
            [sheet.contentView layoutSubtreeIfNeeded];
            snapshot(sheet, "accounts-add");
            CHECK(overlaps(sheet.contentView) == 0, "Add Account does not overlap (%d)", overlaps(sheet.contentView));
        }
        NSSearchField *search = sheet ? (NSSearchField *)viewWithIdentifier(sheet.contentView, @"settings.accounts.add.search") : nil;
        search.stringValue = @"logbook";
        [search sendAction:search.action to:search.target];
        CHECK(addRow(@"qrz-xml").hidden && !addRow(@"qrz-logbook").hidden &&
                  viewWithIdentifier(sheet.contentView, @"settings.accounts.add.group.callbook").hidden,
              "the search leaves the services that match, and hides a group left empty");
        search.stringValue = @"";
        [search sendAction:search.action to:search.target];
        [addRow(@"qrz-xml") performClick:nil];
        pump(0.1);
        SettingsRow fresh = accountRow(sheet, @"settings.account.qrz-xml.new");
        CHECK(fresh.box && [fresh.pill.stringValue isEqualToString:@"Not signed in"] && [fresh.title.stringValue isEqualToString:@"QRZ.com"],
              "a service chosen: its credentials, in the sheet: %s", fresh.pill.stringValue.UTF8String);
        if (sheet) snapshot(sheet, "accounts-new");
        NSButton *saveNew = fresh.box ? findButton(fresh.box, @"Add Account") : nil;
        CHECK(saveNew && !saveNew.enabled, "Add Account stays off until a sign-in works");
        fresh.user.stringValue = @"KW9D";
        fresh.secret.stringValue = @"not-a-real-password";
        [findButton(fresh.box, @"Test Sign-In") performClick:nil];
        pump(0.1);
        CHECK([fresh.pill.stringValue isEqualToString:@"Signed in"] && [fresh.pill.toolTip hasPrefix:@"Signed in. QRZ.com XML subscription until"] &&
                  saveNew.enabled,
              "test sign-in: the pill follows, its detail in the tooltip, and Add Account is on: %s", fresh.pill.stringValue.UTF8String);
        {
            NSString *ini = iniText();
            NSRange held = [ini rangeOfString:@"qrzRefusedUntil="];
            CHECK(held.location == NSNotFound || NSMaxRange(held) >= ini.length || !isdigit([ini characterAtIndex:NSMaxRange(held)]),
                  "a QRZ.com sign-in that works ends the wait after Connection refused");
        }
        [saveNew performClick:nil];
        pump(0.3);
        SettingsRow qrzAgain = settingsRow(sw, 0);
        CHECK(!sw.attachedSheet && qrzAgain.box && [qrzAgain.pill.stringValue isEqualToString:@"Signed in"] && qrzAgain.secret.stringValue.length == 0 &&
                  [accountsOrder() hasSuffix:@"openhamclock wavelog qrzcq-log qrz-xml"] && list.arrangedSubviews.lastObject == qrzAgain.box,
              "added after the sign-in: the sheet closes, the account at the end of the list, password cleared: %s",
              qrzAgain.pill.stringValue.UTF8String);
        CHECK(lookupShown(1) && !lookupShown(0), "at the end, QRZ.com is not Look up's: HamQTH, above it, still is");

        // Dragged by its heading to the top: lifted, the cards make room, and dropped there it is Look up's. The events go
        // through the window, as a real drag's do (the window sends them on to the view the press was in).
        if (qrzAgain.box) {
            NSRect was = sw.frame;
            [sw setFrame:NSMakeRect(NSMinX(was), NSMinY(was), NSWidth(was), 1700) display:NO];  // every card in view: no scrolling
            [sw makeKeyAndOrderFront:nil];
            [sw.contentView layoutSubtreeIfNeeded];
            auto mouse = [&](NSEventType type, NSPoint p) {
                return [NSEvent mouseEventWithType:type location:p modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime
                                      windowNumber:sw.windowNumber context:nil eventNumber:0 clickCount:1 pressure:type == NSEventTypeLeftMouseUp ? 0 : 1];
            };
            // A press on a card's title, then moves toward the top of `target` until `card` is first (or `steps` run out), and a release.
            auto drag = [&](NSView *card, NSView *target, bool *lifted, bool *gap, bool *followed) {
                NSView *title = viewWithIdentifier(card, @"account.title");
                NSRect t = [title convertRect:title.bounds toView:nil];
                NSPoint p = NSMakePoint(NSMidX(t), NSMidY(t));
                [sw sendEvent:mouse(NSEventTypeLeftMouseDown, p)];
                for (int i = 0; i < 60 && list.arrangedSubviews.firstObject != card; ++i) {
                    NSRect top = [target convertRect:target.bounds toView:nil];
                    p.y = MIN(p.y + 24, NSMaxY(top) + 8);  // up toward the target's top edge (window coordinates rise upward)
                    [sw sendEvent:mouse(NSEventTypeLeftMouseDragged, p)];
                    if (lifted) *lifted |= viewWithIdentifier(list, @"settings.accounts.dragging") != nil;
                    if (gap) *gap |= [[card valueForKey:@"placeholder"] boolValue];
                    pump(0.02);
                }
                if (followed) *followed = lookupShown(0) && !lookupShown(1);
                [sw sendEvent:mouse(NSEventTypeLeftMouseUp, p)];
                pump(0.4);
            };
            bool lifted = false, gap = false, pillFollowed = false;
            drag(qrzAgain.box, list.arrangedSubviews.firstObject, &lifted, &gap, &pillFollowed);
            CHECK(lifted && gap && pillFollowed && list.arrangedSubviews.firstObject == qrzAgain.box &&
                      [accountsOrder() hasPrefix:@"qrz-xml hamqth"] && !viewWithIdentifier(list, @"settings.accounts.dragging") &&
                      ![[qrzAgain.box valueForKey:@"placeholder"] boolValue] && lookupShown(0) && !lookupShown(1) &&
                      ![iniText() containsString:@"lookupDefault"],
                  "dragged to the top: key window (%d), lifted (%d), its place a gap (%d), the pill following (%d), dropped first and Look up's: %s",
                  sw.isKeyWindow, lifted, gap, pillFollowed, accountsOrder().UTF8String);
            // After a drop the list works as before: a click on a heading opens its card, and another card can be dragged.
            NSView *hamqthBox = settingsRow(sw, 1).box;
            [qrzAgain.box scrollRectToVisible:qrzAgain.box.bounds];  // the top of the list, should the drop have left it scrolled down
            [hamqthBox scrollRectToVisible:hamqthBox.bounds];
            [sw.contentView layoutSubtreeIfNeeded];
            pump(0.05);
            NSView *hamqthBody = viewWithIdentifier(hamqthBox, @"account.body");
            NSView *hamqthTitle = viewWithIdentifier(hamqthBox, @"account.title");
            NSRect ht = [hamqthTitle convertRect:hamqthTitle.bounds toView:nil];
            bool wasOpen = !hamqthBody.hidden;
            [sw sendEvent:mouse(NSEventTypeLeftMouseDown, NSMakePoint(NSMidX(ht), NSMidY(ht)))];
            [sw sendEvent:mouse(NSEventTypeLeftMouseUp, NSMakePoint(NSMidX(ht), NSMidY(ht)))];
            pump(0.1);
            bool clicked = !hamqthBody.hidden != wasOpen;  // opened (or closed) by the click
            if (!wasOpen && !hamqthBody.hidden) [(NSButton *)viewWithIdentifier(hamqthBox, @"account.chevron") performClick:nil];
            drag(hamqthBox, qrzAgain.box, nullptr, nullptr, nullptr);
            bool second = list.arrangedSubviews.firstObject == hamqthBox && [accountsOrder() hasPrefix:@"hamqth qrz-xml"];
            drag(qrzAgain.box, hamqthBox, nullptr, nullptr, nullptr);  // and back, as the tests after expect
            CHECK(clicked && second && list.arrangedSubviews.firstObject == qrzAgain.box && [accountsOrder() hasPrefix:@"qrz-xml hamqth"] &&
                      !viewWithIdentifier(list, @"settings.accounts.dragging"),
                  "after a drop, a click opens a card (%d) and cards drag again (%d): %s", clicked, second, accountsOrder().UTF8String);
            [sw setFrame:was display:NO];
            [sw.contentView layoutSubtreeIfNeeded];
        }

        SettingsRow lotwNow = settingsRow(sw, 2);
        openAccount(lotwNow);
        [findButton(lotwNow.box, @"Test Sign-In") performClick:nil];
        pump(0.1);
        CHECK([lotwNow.pill.stringValue isEqualToString:@"Signed in"] && [lotwNow.pill.toolTip hasPrefix:@"LoTW accepted the login"],
              "LoTW test: %s", lotwNow.pill.toolTip.UTF8String);

        // A second QRZ.com Logbook key is for one log: its callsign is asked for, and Add Account waits for it.
        [add performClick:nil];
        pump(0.1);
        [addRow(@"qrz-logbook") performClick:nil];
        pump(0.1);
        sheet = sw.attachedSheet;
        SettingsRow logKey = accountRow(sheet, @"settings.account.qrz-logbook.new");
        NSView *logRow = viewWithIdentifier(logKey.box, @"account.logrow");
        CHECK(logKey.box && logRow && !logRow.hidden, "a second QRZ.com Logbook key asks for its log's callsign");
        logKey.secret.stringValue = @"not-a-real-key";
        [findButton(logKey.box, @"Test Sign-In") performClick:nil];
        pump(0.1);
        [findButton(logKey.box, @"Add Account") performClick:nil];
        pump(0.05);
        SettingsRow logKeyNow = accountRow(sheet, @"settings.account.qrz-logbook.new");
        CHECK([logKeyNow.pill.stringValue isEqualToString:@"Not saved"] && [logKeyNow.pill.toolTip isEqualToString:@"Enter the callsign of the log this key is for."],
              "no callsign, no save: %s", logKeyNow.pill.toolTip.UTF8String);
        ((NSTextField *)viewWithIdentifier(logKeyNow.box, @"account.log")).stringValue = @"w1aw";
        [findButton(logKeyNow.box, @"Add Account") performClick:nil];
        pump(0.3);
        SettingsRow w1aw = accountRow(sw, @"settings.account.qrz-logbook.W1AW");
        CHECK(!sw.attachedSheet && w1aw.box && [w1aw.pill.stringValue isEqualToString:@"Saved"] && [accountsOrder() hasSuffix:@"qrz-logbook:W1AW"],
              "listed as the log W1AW's account: %s", w1aw.pill.stringValue.UTF8String);

        // The heading's menu moves a card a step, and the list keeps the order.
        NSString *firstId = ((NSView *)list.arrangedSubviews[0]).identifier;
        NSString *secondId = ((NSView *)list.arrangedSubviews[1]).identifier;
        NSMutableArray *handles = [NSMutableArray array];
        collect(viewWithIdentifier(list, firstId), NSClassFromString(@"ADIFCardGrip"), handles);
        [handles.firstObject performSelector:@selector(moveDown:) withObject:nil];
        pump(0.3);
        CHECK([((NSView *)list.arrangedSubviews[0]).identifier isEqualToString:secondId] &&
                  [((NSView *)list.arrangedSubviews[1]).identifier isEqualToString:firstId] && [accountsOrder() hasPrefix:@"hamqth qrz-xml"],
              "Move Down: %s steps down below %s", firstId.UTF8String, secondId.UTF8String);
        [handles.firstObject performSelector:@selector(moveUp:) withObject:nil];
        pump(0.3);
        CHECK([((NSView *)list.arrangedSubviews[0]).identifier isEqualToString:firstId] && [accountsOrder() hasPrefix:@"qrz-xml hamqth"],
              "Move Up: %s is first again", firstId.UTF8String);
        closeSettings();

    }
}

#pragma mark - The country file

void countryFile() {
    // Settings: Update the country file (fixture), saved beside ADIFLint.ini.
    run("Settings...");
    NSWindow *setw = settingsWindow();
    NSView *country = setw ? viewWithIdentifier(setw.contentView, @"settings.country") : nil;
    CHECK(country && findButton(country, @"Update"), "Country Data section with Update");
    if (country) {
        auto countryStatus = [&]() {
            NSMutableArray *labels = [NSMutableArray array];
            collect(country, NSTextField.class, labels);
            return std::string(((NSTextField *)labels.lastObject).stringValue.UTF8String);
        };
        CHECK(countryStatus().find("(installed with ADIF Lint)") != std::string::npos, "country status: %s", countryStatus().c_str());
        [findButton(country, @"Update") performClick:nil];
        waitUntil([&] { return countryStatus().find("Updated") != std::string::npos; });
        CHECK(countryStatus().find("Updated to bigcty-test") == 0 &&
                  [[NSFileManager defaultManager] fileExistsAtPath:[tmp stringByAppendingPathComponent:@"ADIFLint-cty.csv"]],
              "country file updated: %s", countryStatus().c_str());
        closeSettings();
    }
}

#pragma mark - LoTW users

// LoTW users: downloaded with Download, then in New QSO's lookup line
void lotwUsers() {
    run("Settings...");
    NSWindow *sw = settingsWindow();
    openSettingsGroup(sw, @"settings.lotwusers");
    NSView *section = sw ? viewWithIdentifier(sw.contentView, @"settings.lotwusers") : nil;
    NSButton *update = section ? (NSButton *)viewWithIdentifier(section, @"settings.lotwusers.update") : nil;
    CHECK(update && [update.title isEqualToString:@"Download"], "LoTW users: not downloaded at first, with Download");
    [update performClick:nil];
    waitUntil([&] { return [labelContaining(section, @"calls") length] > 0; });
    CHECK([labelContaining(section, @"5 calls, downloaded") length] > 0, "the list downloaded: %s",
          labelContaining(section, @"calls").UTF8String);
    closeSettings();
    H.doc = "lotw\n<ADIF_VER:5>3.1.7\n<EOH>\n";
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.2);
    run("New QSO...");
    NSWindow *qwl = qsoWindow();
    std::string previous;
    auto lookupLine = [&](NSString *call) {
        qsoControl(qwl, @"CALL").stringValue = call;
        [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:qsoControl(qwl, @"CALL")];
        pump(0.9);  // the lookup runs 0.6 s after typing; under load, a little later
        waitUntil([&] { return detailsFacts() != previous; });
        return previous = detailsFacts();
    };
    std::string recent = lookupLine(@"K1AB"), old = lookupLine(@"K1PRK"), none = lookupLine(@"W9ZZZ");
    CHECK(recent.find("QSL: LoTW user (last upload 2026-09-30)") != std::string::npos &&
              old.find("LoTW: last upload 2019-01-02") != std::string::npos && none.find("LoTW") == std::string::npos,
          "LoTW in the lookup line: %s | %s | %s", recent.c_str(), old.c_str(), none.c_str());
    [findButton(panelView(qwl), @"Close") performClick:nil];  // docked in the activation layout left open: its frame closed

    // The Log Table's LoTW column, from the headings' menu.
    H.doc = "lotw\n<ADIF_VER:5>3.1.7\n<EOH>\n<CALL:4>K1AB <QSO_DATE:8>20261009 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <EOR>\n"
            "<CALL:5>W9ZZZ <QSO_DATE:8>20261009 <TIME_ON:4>1210 <BAND:3>20m <MODE:2>CW <EOR>\n";
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.3);
    run("Log Table...");
    NSWindow *ltw = windowTitled(@"Log Table");
    NSTableView *ltt = ltw ? findTable(panelView(ltw)) : nil;  // docked: in the activation layout above
    NSMenu *headings = ltt.headerView.menu;
    NSInteger lotwItem = [headings indexOfItemWithTitle:@"LoTW (last upload)"];
    CHECK(lotwItem >= 0, "the headings' menu offers the LoTW column");
    if (lotwItem >= 0) [headings performActionForItemAtIndex:lotwItem];
    NSString *callId = nil, *lotwId = nil;
    for (NSTableColumn *c in ltt.tableColumns) {
        if ([c.title isEqualToString:@"CALL"]) callId = c.identifier;
        if ([c.title isEqualToString:@"LoTW"]) lotwId = c.identifier;
    }
    std::map<std::string, std::string> lotwOf;
    for (NSInteger row = 0; lotwId && row < [ltt.dataSource numberOfRowsInTableView:ltt]; ++row)
        lotwOf[cell(ltt, row, callId).UTF8String] = cell(ltt, row, lotwId).UTF8String;
    CHECK(lotwId && lotwOf["K1AB"] == "2026-09-30" && lotwOf["W9ZZZ"].empty(), "the LoTW column: K1AB %s",
          lotwOf["K1AB"].c_str());
    lotwItem = [headings indexOfItemWithTitle:@"LoTW (last upload)"];
    if (lotwItem >= 0) [headings performActionForItemAtIndex:lotwItem];  // off again
    [findButton(panelView(ltw), @"Close") performClick:nil];  // its frame closed
}

#pragma mark - What follows from the declarations

// The settings registry's one notification as the plugin posts it (ADIFSettingChanged): each post's keys, and what made it.
namespace {
struct Posts {
    std::vector<std::vector<std::string>> keys;
    std::vector<unsigned> madeBy;
    std::vector<bool> darkAtPost;  // Settings' window drawn dark (Night Mode's tint done) when it was posted
    id token = nil;
    void start() {
        stop();
        token = [NSNotificationCenter.defaultCenter addObserverForName:@"ADIFSettingChanged" object:nil queue:nil usingBlock:^(NSNotification *note) {
            std::vector<std::string> k;
            for (NSString *s in note.userInfo[@"keys"]) k.push_back(s.UTF8String);
            keys.push_back(k);
            madeBy.push_back([note.userInfo[@"madeBy"] unsignedIntValue]);
            NSWindow *w = settingsWindow();
            darkAtPost.push_back(w && [w.appearance.name isEqualToString:NSAppearanceNameDarkAqua]);
        }];
    }
    void stop() {
        if (token) [NSNotificationCenter.defaultCenter removeObserver:token];
        token = nil;
        keys.clear(), madeBy.clear(), darkAtPost.clear();
    }
    bool once(const char *key) const { return keys.size() == 1 && keys[0].size() == 1 && keys[0][0] == key; }
};
}  // namespace

// A setting changed: one post naming it (none when it was written as it was), its observers each called (the menu's tick, Settings'
// switch, Map Display's page); a Reset's changes in one post, its own; a panel and Settings in step, both open. Each put back.
void changes() {
    welcomeMade();
    NSWindow *setW = settingsWindow();
    Posts posts;
    FuncItem *offItem = byName["Offline Mode"], *nightItem = byName["Night Mode"];
    auto ticked = [&](FuncItem *f) { return H.checks[(uintptr_t)f->_cmdID] == 1; };
    // Offline Mode from the menu: one post, the menu ticked, Settings' switch on; again from the switch, with its own value: none.
    posts.start();
    runItem("Offline Mode");
    NSSwitch *offSwitch = (NSSwitch *)viewWithIdentifier(setW.contentView, @"settings.offline.switch");
    bool offOnce = posts.once("offline") && ticked(offItem) && offSwitch.state == NSControlStateValueOn;
    posts.start();
    [offSwitch sendAction:offSwitch.action to:offSwitch.target];  // on, as it is: written as it was
    bool offSame = posts.keys.empty();
    posts.start();
    runItem("Offline Mode");
    bool offBack = posts.once("offline") && !ticked(offItem) && offSwitch.state == NSControlStateValueOff;
    CHECK(offOnce && offSame && offBack, "a setting changed: Offline Mode from the menu posts ADIFSettingChanged once, naming offline; the menu's "
          "tick and Settings' switch follow (%d); the switch sent as it is posts nothing (%d); and back (%d)", offOnce, offSame, offBack);
    // Night Mode from the menu: one post, once every window is tinted; Preferences' switch and the menu's tick follow.
    posts.start();
    runItem("Night Mode");
    NSSwitch *nightSwitch = (NSSwitch *)viewWithIdentifier(setW.contentView, @"settings.night.switch");
    bool nightOnce = posts.once("nightMode") && posts.darkAtPost.size() == 1 && posts.darkAtPost[0] && ticked(nightItem) &&
                     nightSwitch.state == NSControlStateValueOn;
    posts.start();
    runItem("Night Mode");
    bool nightBack = posts.once("nightMode") && !ticked(nightItem) && nightSwitch.state == NSControlStateValueOff;
    CHECK(nightOnce && nightBack, "a setting changed: Night Mode posts once, after the windows are tinted, and the menu's tick and Preferences' "
          "switch follow (%d, back %d)", nightOnce, nightBack);
    // Map Display's Reset: one post, made by its Reset, naming what it put back.
    NSView *page = mapDisplayPage();
    NSSwitch *hatch = (NSSwitch *)viewWithIdentifier(page, @"settings.mapdisplay.hatch");
    std::string hatchWas = iniValue("mapHatch");
    hatch.state = NSControlStateValueOn;
    [hatch sendAction:hatch.action to:hatch.target];
    posts.start();
    [(NSButton *)viewWithIdentifier(page, @"settings.mapdisplay.reset") performClick:nil];
    bool resetOnce = posts.keys.size() == 1 && posts.madeBy[0] == (1u << 8) && std::count(posts.keys[0].begin(), posts.keys[0].end(), "mapHatch") == 1;
    bool hatchOff = hatch.state == NSControlStateValueOff && iniValue("mapHatch").empty();
    CHECK(resetOnce && hatchOff, "Map Display's Reset: one post, made by its Reset, naming what it put back (%zu posts, %zu keys); Hatch off "
          "and kept as at first ('%s', was '%s')", posts.keys.size(), posts.keys.empty() ? (size_t)0 : posts.keys[0].size(),
          iniValue("mapHatch").c_str(), hatchWas.c_str());
    closeMapDisplay();
    // A panel and Settings in step: Sync Activity's Start when Nextpad++ starts and Settings → Sync's, both open, each showing the
    // other's change at once.
    run("Sync Activity...");
    NSWindow *activity = windowTitled(@"Sync Activity");
    NSButton *box = nil;
    for (NSButton *b in [&] {
             NSMutableArray *all = [NSMutableArray array];
             collect(panelView(activity), NSButton.class, all);
             return all;
         }())
        if ([b.title isEqualToString:@"Start when Nextpad++ starts"]) box = b;
    showSettingsPage(@"sync");
    NSButton *syncAuto = (NSButton *)viewWithIdentifier(setW.contentView, @"settings.sync.autostart");
    bool autoWas = syncAuto.state == NSControlStateValueOn;
    [box performClick:nil];
    bool pageFollows = (syncAuto.state == NSControlStateValueOn) == !autoWas;
    [syncAuto performClick:nil];
    bool boxFollows = (box.state == NSControlStateValueOn) == autoWas;
    CHECK(box && syncAuto && pageFollows && boxFollows, "a panel and Settings in step: Sync Activity's Start when Nextpad++ starts shows on "
          "Settings → Sync at once (%d), and Settings' on Sync Activity (%d)", pageFollows, boxFollows);
    posts.stop();
    doneWithSettings();
}

// The search's results: typed, a list in the sidebar's place, each row a setting's title with its page and group under it (VoiceOver
// reads both); Down from the field into the list; Return there chooses: the page shown, the control in view with the keyboard on it,
// the sidebar back. An empty query brings the sidebar back; no match, "No matching settings.".
void results() {
    welcomeMade();
    run("Settings...");
    NSWindow *setW = settingsWindow();
    NSSearchField *search = (NSSearchField *)viewWithIdentifier(setW.contentView.superview, @"settings.search");
    id window = search.target;
    NSView *list = viewWithIdentifier(setW.contentView, @"settings.search.list");
    NSTableView *table = (NSTableView *)viewWithIdentifier(setW.contentView, @"settings.search.results");
    NSView *sidebar = viewWithIdentifier(setW.contentView, @"settings.sidebar");
    NSTextField *feedback = (NSTextField *)viewWithIdentifier(setW.contentView, @"settings.search.feedback");
    auto type = [&](NSString *text) {
        [setW makeFirstResponder:search];
        search.stringValue = text;
        [window controlTextDidChange:[NSNotification notificationWithName:NSControlTextDidChangeNotification object:search]];
        [setW.contentView layoutSubtreeIfNeeded];
    };
    type(@"grey line");
    NSTableCellView *first = table.numberOfRows ? [table viewAtColumn:0 row:0 makeIfNecessary:YES] : nil;
    NSMutableArray *labels = [NSMutableArray array];
    collect(first, NSTextField.class, labels);
    NSString *title = labels.count > 0 ? ((NSTextField *)labels[0]).stringValue : @"", *place = labels.count > 1 ? ((NSTextField *)labels[1]).stringValue : @"";
    bool listed = !list.hidden && sidebar.hidden && table.numberOfRows >= 1 && [title isEqualToString:@"Grey line"] &&
                  [place isEqualToString:@"Map Display › Sun"] && [first.accessibilityLabel isEqualToString:@"Grey line, Map Display › Sun"] &&
                  [table.accessibilityLabel isEqualToString:@"Search results"] && NSHeight(list.frame) > 100;
    // Down from the field: the list, its first row chosen.
    NSTextView *editor = (NSTextView *)[setW fieldEditor:YES forObject:search];
    BOOL down = [window control:search textView:editor doCommandBySelector:@selector(moveDown:)];
    bool intoList = down && setW.firstResponder == table && table.selectedRow == 0;
    // Return there: Map Display, its Grey line switch in view with the keyboard on it, the sidebar back.
    NSEvent *ret = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:setW.windowNumber
                                     context:nil characters:@"\r" charactersIgnoringModifiers:@"\r" isARepeat:NO keyCode:36];
    [table keyDown:ret];
    [setW.contentView layoutSubtreeIfNeeded];
    NSView *grey = viewWithIdentifier(setW.contentView, @"settings.mapdisplay.greyLine");
    NSClipView *clip = grey.enclosingScrollView.contentView;
    bool chosen = [settingsPageShown() isEqualToString:@"map-display"] && setW.firstResponder == grey && list.hidden && !sidebar.hidden && clip &&
                  NSContainsRect([clip convertRect:clip.bounds toView:nil], [grey convertRect:grey.bounds toView:nil]);
    // Up from the first row goes back to the field; nothing, the sidebar; no match, the sidebar and "No matching settings.".
    type(@"grey");
    [window control:search textView:editor doCommandBySelector:@selector(moveDown:)];
    NSEvent *up = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:setW.windowNumber
                                    context:nil characters:@"" charactersIgnoringModifiers:@"" isARepeat:NO keyCode:126];
    [table keyDown:up];
    bool backUp = setW.firstResponder == editor || setW.firstResponder == search;
    type(@"");
    bool emptyBack = list.hidden && !sidebar.hidden && feedback.hidden;
    type(@"zzqqxx");
    bool none = list.hidden && !sidebar.hidden && !feedback.hidden && [feedback.stringValue isEqualToString:@"No matching settings."];
    type(@"");
    // Each page's search table and the page agree: every entry names a view the page has, and shows its title (or its placeholder)
    // there, as a label, a heading, a button's title or a field's placeholder.
    std::string strays;
    size_t entries = 0;
    NSArray<NSArray<NSString *> *> *tables = ((NSArray * (*)(id, SEL)) objc_msgSend)(window, NSSelectorFromString(@"settingsSearchTables"));
    for (NSArray<NSString *> *e : tables) {
        ++entries;
        NSView *page = viewWithIdentifier(setW.contentView, [@"settings.page." stringByAppendingString:e[0]]);
        NSArray<NSString *> *parts = [e[1] componentsSeparatedByString:@"/"];
        // POTA Parks: the one card POTA and Data share, on whichever of the two was shown last (selectCategory:).
        if (([parts[0] isEqualToString:@"settings.pota"] || [parts[0] hasPrefix:@"settings.pota."]) && !viewWithIdentifier(page, @"settings.pota"))
            page = viewWithIdentifier(setW.contentView, @"settings.page.data");
        NSView *v = viewWithIdentifier(page, parts[0]);
        if (v && parts.count > 1) v = viewWithIdentifier(v, parts[1]);
        NSMutableSet<NSString *> *shown = [NSMutableSet set];
        NSMutableArray *views = [NSMutableArray array];
        collect(page, NSView.class, views);
        for (NSView *x in views) {
            if ([x isKindOfClass:NSTextField.class]) {
                if (((NSTextField *)x).stringValue.length) [shown addObject:((NSTextField *)x).stringValue];
                if (((NSTextField *)x).placeholderString.length) [shown addObject:((NSTextField *)x).placeholderString];
            } else if ([x isKindOfClass:NSButton.class] && ((NSButton *)x).title.length) {
                [shown addObject:((NSButton *)x).title];
            }
        }
        // its title, its placeholder, or a title it has in another state (Download, or Update once downloaded: its keywords)
        bool titled = [shown containsObject:e[2]] || (e[3].length && [shown containsObject:e[3]]) || (e[4].length && [shown containsObject:e[4]]) ||
                      !e[2].length;
        if (!v || !titled) strays += std::string(" ") + e[0].UTF8String + ":" + e[1].UTF8String + " '" + e[2].UTF8String + "'" + (v ? "" : " (no view)") + ";";
    }
    CHECK(entries > 100 && strays.empty(), "Search's tables and the pages agree: each of %zu entries names a view its page has and shows its "
          "title there (not:%s)", entries, strays.empty() ? " none" : strays.c_str());
    // Each entry found by what it shows, in the language shown: its title, its placeholder, its keywords each list it.
    std::string unfound;
    const char *language = getenv("ADIFLINT_TEST_HOST_LANGUAGE") ?: "en";
    const char *what[] = {"title", "placeholder", "keywords"};
    for (NSArray<NSString *> *e : tables)
        for (NSUInteger i = 2; i <= 4; ++i) {
            if (!e[i].length) continue;
            bool found = false;
            for (NSArray<NSString *> *r : ((NSArray * (*)(id, SEL, NSString *)) objc_msgSend)(window, NSSelectorFromString(@"settingsResultsFor:"), e[i]))
                found = found || ([r[0] isEqualToString:e[0]] && [r[1] isEqualToString:e[1]]);
            if (!found) unfound += std::string(" ") + e[0].UTF8String + ":" + e[1].UTF8String + " '" + e[i].UTF8String + "' (" + what[i - 2] + ");";
        }
    CHECK(unfound.empty(), "Search finds each entry by its title, its placeholder and its keywords, in the language shown (%s) (not:%s)", language,
          unfound.empty() ? " none" : unfound.c_str());
    CHECK(listed && intoList && chosen && backUp && emptyBack && none,
          "Search's results: typed, a list in the sidebar's place, its rows a title with its page and group (%d: '%s', '%s'); Down into it "
          "(%d); Return chooses: Map Display, Grey line in view with the keyboard on it, the sidebar back (%d); Up back to the field (%d); "
          "empty, the sidebar (%d); no match, the sidebar and No matching settings. (%d)",
          listed, title.UTF8String, place.UTF8String, intoList, chosen, backUp, emptyBack, none);
    doneWithSettings();
}

}  // namespace settings
