// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' checks: its search and results list, its rows, switches and pages, the sidebar, Database; the first run's welcome; the
// Accounts list; the country file and LoTW users; a setting's change notice; what is typed and not saved; quiet while closed; pages
// made when first needed and the statuses off the main thread; Reference Data's rows and downloads; each Remove's question.
//
// Needs:    Enrich Log's window, for the accounts' effect on Find Data (EnrichLog's ew, findData and choose).
// Never:    the Keychain (test mode's accounts, in memory; ADIFLINT_TEST_KEYCHAIN_REFUSES for one that refuses), the network (the
//           lookup fixtures; a cluster node at 127.0.0.1:1), the real TQSL (its certificates the run's own, in ADIFLINT_TEST_TQSL_DIR).
// See:      docs/design/ADIF-Lint-Settings-Redesign-Plan.md ("the plan" here, R7 and R19 its requirements), 5 "UI conventions".

#import "Harness.h"
#import "Parts.h"
#include "../tqsl_fixture.h"
#include "adif_db.h"
#include "adif_profiles.h"

#include <mach/mach_time.h>
#include <mutex>

namespace settings {

// Settings as the first run's NPPN_READY leaves it: made and shown with its welcome, a moment after READY. In the whole run the
// shell's checks come first, and it is there by then.
static void welcomeMade() { waitUntil([] { return windowIdentified(@"settings.window") != nil; }); }

#pragma mark - Search, switches and pages

// Settings' rule for a row that can't be used now (ADIFSettingRow's setAvailable:reason:): each row of the page whose control is off is
// dimmed, its name and its note, and says why in its note, or once under its group when other rows of the group are dimmed for the
// same reason, its tooltip saying it too; a row whose controls are on is not. The dimmed rows by their controls' identifiers in
// `dimmed`; what isn't so returned. A note over rows ("Labels show") is dimmed when all of them are.
static std::string dimmedUnlike(NSView *page, std::string *dimmed) {
    std::string off;
    NSMutableArray *stacks = [NSMutableArray array];
    collect(page, NSStackView.class, stacks);
    for (NSStackView *row in stacks) {
        if (settingRowOf(row) != row) continue;
        NSMutableArray *controls = [NSMutableArray array];
        for (NSView *c in (NSArray *)[row valueForKey:@"controls"]) collect(c, NSControl.class, controls);
        bool off_ = false;
        NSString *ident = nil;
        for (NSControl *c in controls) {
            if (c.hidden || ([c isKindOfClass:NSTextField.class] && !((NSTextField *)c).editable)) continue;  // a pill, a label: not a control
            off_ |= !c.enabled;
            ident = ident ?: c.identifier;
        }
        NSTextField *name = settingRowName(row), *note = settingRowNote(row);
        NSString *why = [row valueForKey:@"reason"];
        bool available = [[row valueForKey:@"available"] boolValue];
        std::string what = std::string(" ") + ([ident substringFromIndex:ident.length > 9 ? 9 : 0].UTF8String ?: "?");
        if (off_ != !available) off += what + (off_ ? " (off, not dimmed)" : " (dimmed, not off)");
        if (available) continue;
        *dimmed += what;
        if (![name.textColor isEqual:NSColor.disabledControlTextColor] || ![note.textColor isEqual:NSColor.disabledControlTextColor])
            off += what + " (its name or note bright)";
        // Its reason in its note, or once under its group (other rows of the group dimmed for it: a line of the group's), its own note
        // then; its tooltip too.
        bool byGroup = [[row valueForKey:@"reasonSaidByGroup"] boolValue];
        NSTextField *groupNote = nil;
        for (NSView *v = row.superview; v && !groupNote; v = v.superview)
            if ([v isKindOfClass:NSClassFromString(@"ADIFSettingsGroup")]) groupNote = [v valueForKey:@"reasonNote"];
        bool said = byGroup ? !groupNote.hidden && [[groupNote.stringValue componentsSeparatedByString:@"\n"] containsObject:why] &&
                                  ![note.stringValue isEqualToString:why]
                            : !note.hidden && [note.stringValue isEqualToString:why];
        if (!why.length || !said || ![row.toolTip isEqualToString:why]) off += what + " (no reason shown)";
    }
    if (NSView *labels = viewWithIdentifier(page, @"settings.mapdisplay.spots.note")) {
        bool all = true;
        for (NSString *n in @[ @"spotmode", @"spotfreq", @"spotage", @"spottime", @"spotsnr" ])
            all &= !((NSControl *)viewWithIdentifier(page, [@"settings.mapdisplay." stringByAppendingString:n])).enabled;
        if (all != [((NSTextField *)labels).textColor isEqual:NSColor.disabledControlTextColor])
            off += " spots.note (Labels show not dimmed with its switches)";
    }
    return off;
}

void search() {
    welcomeMade();
    {  // A local logbook is found by its name before the Database page is made in the session (search reads the logbooks itself, as the
       // page would); a search with no database yet makes none.
        id finder = settingsObject();
        auto results = [&](NSString *query) {
            return ((NSArray<NSArray<NSString *> *> * (*)(id, SEL, NSString *)) objc_msgSend)(finder, NSSelectorFromString(@"settingsResultsFor:"),
                                                                                              query);
        };
        NSString *file = [tmp stringByAppendingPathComponent:@"ADIFLint.sqlite"];
        const bool had = [NSFileManager.defaultManager fileExistsAtPath:file];
        if (!had) results(@"Field Day 2026");  // none yet: one is not made (with one, the logbook goes in before a search reads it)
        const bool unmade = had || ![NSFileManager.defaultManager fileExistsAtPath:file];
        adif::db::Database db;
        std::string error;
        long long book = db.open(file.UTF8String, &error) ? db.createLogbook("Field Day 2026", "W9BEN", "2026-12-15T00:00:00Z", &error) : -1;
        db.close();
        NSString *card = [NSString stringWithFormat:@"settings.db.disclosure.db.book.%lld", book];
        bool named = false;
        for (NSArray<NSString *> *r in results(@"Field Day 2026")) named |= [r[0] isEqualToString:@"database"] && [r[1] isEqualToString:card];
        NSArray<NSString *> *made = ((NSArray * (*)(id, SEL)) objc_msgSend)(NSClassFromString(@"ADIFSettingsWindow"),
                                                                            NSSelectorFromString(@"madePagesForTests"));
        const bool pageUnmade = ![made containsObject:@"database"];
        if (db.open(file.UTF8String, &error)) db.deleteLogbook(book, &error);  // as it was: no logbook (the page's checks below)
        db.close();
        [NSNotificationCenter.defaultCenter postNotificationName:@"ADIFDatabaseChanged" object:nil];  // as another writer says it
        CHECK(unmade && book > 0 && named && pageUnmade,
              "Search names a local logbook (Field Day 2026, %lld) before the Database page is made (%d; unmade %d); a search made no "
              "database (%d; one there already %d)",
              book, named, pageUnmade, unmade, had);
    }
    NSWindow *setW = windowIdentified(@"settings.window");
    NSSearchField *search = (NSSearchField *)viewWithIdentifier(setW.contentView.superview, @"settings.search");
    NSRect searchRect = [search convertRect:search.bounds toView:nil];
    NSScrollView *sidebarList = settingsSidebar().enclosingScrollView;
    NSRect listRect = [sidebarList convertRect:sidebarList.bounds toView:nil];
    CHECK(setW.titlebarAccessoryViewControllers.count == 0 && search.superview == sidebarList.superview && NSWidth(searchRect) > 120 &&
              NSHeight(searchRect) > 10 && NSMinY(searchRect) >= NSMaxY(listRect) && NSMaxY(searchRect) <= NSMaxY(setW.contentView.frame) &&
              NSMinX(searchRect) >= NSMinX(listRect) && NSMaxX(searchRect) <= NSMaxX(listRect),
          "the search field is at the top of the sidebar, above its list, with room to type (%s; the list %s)",
          NSStringFromRect(searchRect).UTF8String, NSStringFromRect(listRect).UTF8String);
    search.stringValue = @"ADIF version";
    [search sendAction:search.action to:search.target];
    NSView *lintingPage = viewWithIdentifier(setW.contentView, @"settings.page.linting");
    bool lintingFound = !lintingPage.hidden && viewWithIdentifier(lintingPage, @"settings.adifversion") != nil;
    search.stringValue = @"PSKReporter";
    [search sendAction:search.action to:search.target];
    NSView *spotsPage = viewWithIdentifier(setW.contentView, @"settings.page.spot-sources");
    bool spotsFound = !spotsPage.hidden && viewWithIdentifier(spotsPage, @"settings.spots.psk") != nil;
    {  // Map Display's settings are found where they are, in its groups (always open): Grey line shows its page, its switch in
       // view in the Sun group, and the keyboard can reach it (in the window's Tab order, and it takes the keyboard).
       // mapStyleGroupsOpen, where 1.10.0 and earlier kept which cards of Map Appearance (that version's panel) were open, is
       // reserved and never written: none in this run's ini. The search put back as it was.
        std::string openWas = mapDisplayGroupsOpen(tmp);
        search.stringValue = @"Grey line";
        [search sendAction:search.action to:search.target];
        [setW.contentView layoutSubtreeIfNeeded];
        // The page as the search made it (a page is made when it is first shown).
        NSView *displayPage = viewWithIdentifier(setW.contentView, @"settings.page.map-display");
        NSView *sunGroup = viewWithIdentifier(displayPage, @"settings.mapdisplay.sun");
        NSSwitch *greySwitch = (NSSwitch *)viewWithIdentifier(displayPage, @"settings.mapdisplay.greyline");
        NSClipView *clip = greySwitch.enclosingScrollView.contentView;
        NSRect seen = [clip convertRect:clip.bounds toView:nil], at = [greySwitch convertRect:greySwitch.bounds toView:nil];
        bool shown = displayPage && !displayPage.hidden && [greySwitch isKindOfClass:NSSwitch.class] && !greySwitch.hiddenOrHasHiddenAncestor &&
                     [greySwitch isDescendantOf:sunGroup] && clip && NSContainsRect(seen, at) &&
                     [settingsPageChosen() isEqualToString:@"map-display"];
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
    NSArray<NSString *> *categories = @[ @"station", @"editor", @"linting", @"accounts", @"spot-sources", @"applications", @"sync", @"data",
                                         @"database", @"map-display", @"general" ];
    bool sidebarComplete = true;
    bool sidebarSized = true;
    for (NSString *category in categories) {
        NSTableCellView *row = settingsNavRow(category);
        madeSettingsPage(category);  // each page is made when first needed: made here as Settings makes it, the page shown left
        sidebarComplete &= row != nil && viewWithIdentifier(setW.contentView, [@"settings.page." stringByAppendingString:category]) != nil;
        sidebarSized &= row && NSWidth(row.textField.frame) > 0;
    }
    CHECK(sidebarComplete && lintingFound && spotsFound,
          "Settings sidebar: six dedicated categories and search navigates to matching linting and spot-source settings (complete %d, linting %d, spots %d; card anywhere %d, linting hidden %d, feedback '%s')",
          sidebarComplete, lintingFound, spotsFound, viewWithIdentifier(setW.contentView, @"settings.adifversion") != nil, lintingPage.hidden,
          ((NSTextField *)viewWithIdentifier(setW.contentView, @"settings.search.feedback")).stringValue.UTF8String);
    NSView *settingsRoot = viewWithIdentifier(setW.contentView, @"settings");
    NSView *sidebar = viewWithIdentifier(setW.contentView, @"settings.sidebar");
    NSView *stationNav = settingsNavRow(@"station").textField, *editorNav = settingsNavRow(@"editor").textField;
    CHECK(sidebarSized, "Settings sidebar category labels have visible widths (content %.1f, root %.1f, sidebar %.1f, Station %.1f, Editor %.1f)",
          NSWidth(setW.contentView.bounds), NSWidth(settingsRoot.frame), NSWidth(sidebar.frame),
          NSWidth(stationNav.frame), NSWidth(editorNav.frame));
    {  // No label on any of Settings' pages ends in a colon (the plan's section 5: "no trailing colons on row labels"): every page,
       // made, and each label in it, shown or not (a closed card's rows too).
        std::string colons;
        for (NSString *category in categories) {
            NSMutableArray *labels = [NSMutableArray array];
            collect(madeSettingsPage(category), NSTextField.class, labels);
            for (NSTextField *f in labels) {
                NSString *text = [f.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                if (!f.editable && [text hasSuffix:@":"]) colons += std::string(" ") + category.UTF8String + " '" + text.UTF8String + "';";
            }
        }
        CHECK(colons.empty(), "No label on Settings' %zu pages ends in a colon (not:%s)", (size_t)categories.count,
              colons.empty() ? " none" : colons.c_str());
    }
    {  // Settings' cards open and close by a disclosure triangle at the leading edge of their heading (HIG, Disclosure controls: "A
       // disclosure triangle points inward from the leading edge when its content is hidden and down when its content is visible"),
       // AppKit's own, named for VoiceOver by its card, not a Tab stop (the heading takes the keyboard for it); a click opens the card and
       // another closes it. Every card on every page made, whatever it holds now.
        std::string off;
        std::map<std::string, int> counted;
        for (NSString *category in categories) {
            NSMutableArray *headings = [NSMutableArray array];
            collect(madeSettingsPage(category), NSClassFromString(@"ADIFCardLiftHeader"), headings);
            for (NSView *heading in headings) {
                NSView *card = heading.superview;
                while (card && ![card respondsToSelector:NSSelectorFromString(@"expanded")]) card = card.superview;
                NSMutableArray *buttons = [NSMutableArray array];
                collect(heading, NSButton.class, buttons);
                NSButton *triangle = nil;
                for (NSButton *b in buttons)
                    if (b.bezelStyle == NSBezelStyleDisclosure) triangle = b;
                if (!card || triangle.hidden) continue;  // one being set up (Add Account's) has none
                counted[category.UTF8String]++;
                std::string what = std::string(" ") + (card.identifier.UTF8String ?: "?");
                NSStackView *head = (NSStackView *)triangle.superview;
                bool leading = [head isKindOfClass:NSStackView.class] && [head viewsInGravity:NSStackViewGravityLeading].firstObject == triangle;
                bool was = [[card valueForKey:@"expanded"] boolValue];
                bool state = (triangle.state == NSControlStateValueOn) == was;
                [triangle performClick:nil];
                bool toggled = [[card valueForKey:@"expanded"] boolValue] != was && (triangle.state == NSControlStateValueOn) != was;
                [triangle performClick:nil];
                bool back = [[card valueForKey:@"expanded"] boolValue] == was;
                NSString *named = triangle.accessibilityLabel;
                if (!leading || !state || !toggled || !back || !named.length || ![named isEqualToString:card.accessibilityLabel ?: named] ||
                    !triangle.refusesFirstResponder || ![triangle.accessibilityRole isEqualToString:NSAccessibilityDisclosureTriangleRole])
                    off += what + " (leading " + std::to_string(leading) + ", state " + std::to_string(state) + ", opens " +
                           std::to_string(toggled && back) + ", named '" + (named.UTF8String ?: "") + "' as its card '" +
                           (card.accessibilityLabel.UTF8String ?: "") + "', a Tab stop " +
                           std::to_string(!triangle.refusesFirstResponder) + ", " + (triangle.accessibilityRole.UTF8String ?: "no role") + ")";
            }
        }
        std::string seen;
        for (const auto &[page, n] : counted) seen += std::string(seen.empty() ? "" : ", ") + page + " " + std::to_string(n);
        CHECK(off.empty() && !counted.empty(), "Settings' cards open by a disclosure triangle at the leading edge, closed pointing inward and open "
              "down, AppKit's, named by its card (%s) (not:%s)", seen.c_str(), off.empty() ? " none" : off.c_str());
    }
    {  // Settings' rows alike (the plan's section 5): each setting's control, on every page but Reference Data (referenceData()
       // checks its rows), in a row of settingRow's.
        NSArray<NSString *> *reworked = @[ @"station", @"editor", @"linting", @"general", @"map-display", @"database", @"accounts", @"spot-sources",
                                           @"applications", @"sync" ];
        std::string off;
        NSString *shownWas = settingsPageShown();  // each page shown to be laid out, then the one shown before again
        for (NSString *key in reworked) {
            NSView *page = madeSettingsPage(key);
            showSettingsPage(key);
            [setW.contentView layoutSubtreeIfNeeded];
            std::string unlike = settingRowsUnlike(page);
            if (!unlike.empty()) off += std::string(" ") + key.UTF8String + ":" + unlike + ";";
        }
        showSettingsPage(shownWas);
        {  // Reference Data's dataset rows are its own part's to check; the regions' parts hold two setting rows of their own (Region,
           // Detail), shown by Manage...
            NSView *page = madeSettingsPage(@"data");
            showSettingsPage(@"data");
            NSButton *manage = (NSButton *)viewWithIdentifier(page, @"settings.mapregions.manage");
            [manage performClick:nil];
            [setW.contentView layoutSubtreeIfNeeded];
            std::string unlike = settingRowsUnlike(viewWithIdentifier(page, @"settings.mapdetail.parts"));
            [manage performClick:nil];
            if (!unlike.empty()) off += " data:" + unlike + ";";
            showSettingsPage(shownWas);
        }
        reworked = [reworked arrayByAddingObject:@"data's regions"];
        {  // Add Spot Source's node form: a DX cluster node's rows, as its card has them (closed with Cancel: nothing added).
            showSettingsPage(@"spot-sources");
            [(NSButton *)viewWithIdentifier(madeSettingsPage(@"spot-sources"), @"settings.spots.add") performClick:nil];
            pump(0.2);
            NSWindow *sheet = setW.attachedSheet;
            [(NSButton *)viewWithIdentifier(sheet.contentView, @"spots.add.cluster") performClick:nil];
            [sheet.contentView layoutSubtreeIfNeeded];
            std::string unlike = sheet ? settingRowsUnlike(viewWithIdentifier(sheet.contentView, @"settings.spots.add.form")) : " (no sheet)";
            if (!unlike.empty()) off += " spot-sources' node form:" + unlike + ";";
            [(NSButton *)viewWithIdentifier(sheet.contentView, @"settings.spots.add.cancel") performClick:nil];
            waitUntil([&] { return !setW.attachedSheet; }, 5);
            showSettingsPage(shownWas);
        }
        reworked = [reworked arrayByAddingObject:@"spot-sources' node form"];
        CHECK(off.empty(), "Settings' rows alike on %s: a 13-point medium name, a 12-point secondary note, the control at the trailing edge "
              "(popups, fields and segments 260 points, switches mini) (not:%s)", [reworked componentsJoinedByString:@", "].UTF8String,
              off.empty() ? " none" : off.c_str());
    }
    {  // Settings' rule for a row that can't be used now: Map Display's (the Map not opened yet in the run, its spots and its lines off), each
       // dimmed row's name and note dimmed and the note saying why, the rest not; "Labels show" dimmed with its five switches.
        std::string dimmed, off = dimmedUnlike(madeSettingsPage(@"map-display"), &dimmed);
        CHECK(off.empty() && !dimmed.empty(), "Settings' dimmed rows, each one's name and note dimmed, saying why in its note or once under its "
              "group, its tooltip too: map-display:%s (not:%s)", dimmed.c_str(), off.empty() ? " none" : off.c_str());
    }
    {  // A card holding one row named as the card says its name once, the row's (its heading not shown): General's Night Mode, Offline
       // Mode, Slow Network Connection and Language; every other group's heading shown.
        std::string once, off;
        for (NSString *category in categories) {
            NSMutableArray *groups = [NSMutableArray array];
            collect(madeSettingsPage(category), NSClassFromString(@"ADIFSettingsGroup"), groups);
            for (NSStackView *g in groups) {
                NSView *heading = g.arrangedSubviews.firstObject;
                NSMutableArray *labels = [NSMutableArray array], *rows = [NSMutableArray array];
                collect(heading, NSTextField.class, labels);
                NSTextField *title = nil;
                for (NSTextField *f in labels)
                    if (!title && ![NSStringFromClass(f.class) isEqualToString:@"ADIFStatusPill"]) title = f;
                collect(g.arrangedSubviews.count > 1 ? g.arrangedSubviews[1] : nil, NSClassFromString(@"ADIFSettingRow"), rows);
                bool sole = rows.count == 1 && [settingRowName(rows.firstObject).stringValue isEqualToString:title.stringValue];
                std::string what = std::string(" ") +
                                   ([g.identifier hasPrefix:@"settings."] ? [g.identifier substringFromIndex:9] : g.identifier).UTF8String;
                if (sole) once += what;
                if (sole != heading.hidden) off += what + (sole ? " (its name twice)" : " (its heading hidden)");
            }
        }
        CHECK(off.empty() && once == " night offline slownet language", "A card holding one row named as the card says its name once:%s (not:%s)",
              once.c_str(), off.empty() ? " none" : off.c_str());
    }
    {  // A reason two or more of a group's dimmed rows share is said once, under the group (a line each, in the rows' order), each of
       // those rows' tooltip carrying it and its note not repeating it; a reason one row has, in its note; no note said twice among a
       // group's dimmed rows. Map Display, the Map's spots and lines off: Spots' nine rows, and Lines to contacts' Line, Width and
       // Strength (Arcs saying its own).
        std::string once, off;
        for (NSString *category in categories) {
            NSMutableArray *groups = [NSMutableArray array];
            collect(madeSettingsPage(category), NSClassFromString(@"ADIFSettingsGroup"), groups);
            for (NSView *g in groups) {
                NSMutableArray *rows = [NSMutableArray array];
                collect(g, NSClassFromString(@"ADIFSettingRow"), rows);
                NSCountedSet *reasons = [NSCountedSet set], *notes = [NSCountedSet set];
                for (NSView *r in rows)
                    if (![[r valueForKey:@"available"] boolValue] && [[r valueForKey:@"reason"] length])
                        [reasons addObject:[r valueForKey:@"reason"]];
                NSMutableArray<NSString *> *shared = [NSMutableArray array];
                for (NSStackView *r in rows) {
                    NSString *why = [r valueForKey:@"reason"];
                    if ([[r valueForKey:@"available"] boolValue] || !why.length) continue;
                    NSTextField *note = settingRowNote(r);
                    if (!note.hidden && note.stringValue.length) [notes addObject:note.stringValue];
                    bool many = [reasons countForObject:why] > 1;
                    if (many && ![shared containsObject:why]) [shared addObject:why];
                    if (![r.toolTip isEqualToString:why] || (many ? [note.stringValue isEqualToString:why] : ![note.stringValue isEqualToString:why]))
                        off += std::string(" ") + settingRowName(r).stringValue.UTF8String + " (its note or tooltip)";
                }
                for (NSString *n in notes)
                    if ([notes countForObject:n] > 1)
                        off += std::string(" '") + n.UTF8String + "' (said " + std::to_string([notes countForObject:n]) + " times)";
                NSTextField *line = [g valueForKey:@"reasonNote"];
                NSString *want = [shared componentsJoinedByString:@"\n"];
                std::string what = std::string(" ") + category.UTF8String + " " +
                                   ([g.identifier hasPrefix:@"settings."] ? [g.identifier substringFromIndex:9] : g.identifier).UTF8String;
                if (shared.count) {
                    for (NSString *why in shared)
                        once += what + " '" + why.UTF8String + "' (" + std::to_string([reasons countForObject:why]) + " rows)";
                    if (line.hidden || ![line.stringValue isEqualToString:want]) off += what + " (its line)";
                } else if (!line.hidden) {
                    off += what + " (says a reason)";
                }
            }
        }
        CHECK(off.empty() && [@(once.c_str()) containsString:@"mapdisplay.spots"] && [@(once.c_str()) containsString:@"mapdisplay.lines"],
              "A reason a group's dimmed rows share is said once, under the group, each row's tooltip carrying it:%s (not:%s)", once.c_str(),
              off.empty() ? " none" : off.c_str());
    }
    {  // Search finds each switch of every page by its row's name, which is also its name for VoiceOver (its entry names it; a card's
       // switch by the card's name, which its row has), the result the switch (a card's, as "<card>/<switch>" where its cards share
       // the switch's identifier); and "Map" finds Map detail first.
        id finder = search.target;
        SEL results = NSSelectorFromString(@"settingsResultsFor:");
        std::string unfound;
        size_t switches = 0;
        for (NSString *key in categories) {
            NSMutableArray *found = [NSMutableArray array];
            collect(madeSettingsPage(key), NSSwitch.class, found);
            for (NSSwitch *t in found) {
                ++switches;
                NSString *name = settingRowName(settingRowOf(t)).stringValue;
                NSView *card = t.superview;  // the card it is in, if its identifier is the card's own ("account.switch")
                while (card && ![card.identifier hasPrefix:@"settings.account."]) card = card.superview;
                NSString *path = card ? [NSString stringWithFormat:@"%@/%@", card.identifier, t.identifier] : nil;
                bool listed = false;
                for (NSArray<NSString *> *r : ((NSArray * (*)(id, SEL, NSString *)) objc_msgSend)(finder, results, name ?: @""))
                    listed |= [r[1] isEqualToString:t.identifier ?: @"?"] ||
                              (path && [r[1] isEqualToString:path]);  // a page's own result names no control
                if (!listed || ![t.accessibilityLabel isEqualToString:name]) unfound += std::string(" ") + (t.identifier.UTF8String ?: "?");
            }
        }
        NSArray<NSArray<NSString *> *> *map = ((NSArray * (*)(id, SEL, NSString *)) objc_msgSend)(finder, results, @"Map");
        NSString *first = map.count ? [NSString stringWithFormat:@"%@ %@", map[0][0], map[0][1]] : @"none";
        CHECK(switches > 0 && unfound.empty() && [first isEqualToString:@"data settings.mapdetail"],
              "Search finds each of the %zu switches on Settings' pages by its row's name, its VoiceOver name (not:%s); "
              "\"Map\" first finds %s", switches, unfound.empty() ? " none" : unfound.c_str(), first.UTF8String);
    }
    {  // Station & Profiles under one hairline, the heading's: the page's first section shown (the welcome hidden but on the first run, Your
       // Station) has no rule over it.
        NSStackView *page = (NSStackView *)madeSettingsPage(@"station");
        std::string over;  // what is shown over Your Station
        for (NSView *v in page.arrangedSubviews) {
            if ([v.identifier isEqualToString:@"settings.station"]) break;
            if (!v.hidden) over += std::string(" ") + ([v isKindOfClass:NSBox.class] ? "a rule" : v.identifier.UTF8String ?: "?");
        }
        CHECK(over.find("a rule") == std::string::npos,
              "Station & Profiles: one hairline at its top, the heading's (over Your Station:%s)", over.empty() ? " nothing" : over.c_str());
    }
    {  // A group's or card's own switch is a row of it, never its heading's control (the plan's section 5, one setting a row): each
       // in a settingRow in its group's body, named for VoiceOver by its row's name, its action the page's (what each writes and does:
       // General's Night Mode and Slow Network checks below, OfflineMode, Reference Data's).
        struct Former {
            NSString *page, *group, *control;
        };
        const std::vector<Former> formers = {{@"general", @"settings.night", @"settings.night.switch"},
                                             {@"general", @"settings.offline", @"settings.offline.switch"},
                                             {@"general", @"settings.slownet", @"settings.slownet.switch"},
                                             {@"data", @"settings.parks", @"settings.outlines.switch"},
                                             {@"database", @"settings.database.data", @"settings.db.spots.switch"},
                                             {@"database", @"settings.database.data", @"settings.db.backup.switch"}};
        std::string off, seen;
        for (const Former &f : formers) {
            NSView *page = madeSettingsPage(f.page);
            NSStackView *group = (NSStackView *)viewWithIdentifier(page, f.group);
            NSSwitch *t = (NSSwitch *)viewWithIdentifier(page, f.control);
            NSStackView *row = settingRowOf(t);
            NSView *heading = [group isKindOfClass:NSStackView.class] ? group.arrangedSubviews.firstObject : nil;
            bool ok = [t isKindOfClass:NSSwitch.class] && row && [row isDescendantOf:group] && heading && ![t isDescendantOf:heading] &&
                      [t.accessibilityLabel isEqualToString:settingRowName(row).stringValue] && t.action && [t.target respondsToSelector:t.action];
            seen += std::string(seen.empty() ? "" : ", ") + [f.control substringFromIndex:9].UTF8String + " (" +
                    (settingRowName(row).stringValue.UTF8String ?: "no row") + ")";
            if (!ok) off += std::string(" ") + f.control.UTF8String;
        }
        cardSwitchesUnlike(@[ @"accounts", @"spot-sources" ], &seen, &off);
        CHECK(off.empty(), "The switches that were in a card's heading, each a row of its card: %s (not:%s)", seen.c_str(),
              off.empty() ? " none" : off.c_str());
    }
    {  // Settings' button rows at the trailing edge: each row's last button's right edge on its group's, the others close
       // up to it on its left, whatever its page's width.
        const std::vector<SettingsButtonRow> rows = {
            {@"linting", @[ @"settings.adifversion.check" ]},
            {@"linting", @[ @"settings.rules.link" ]},
            {@"general", @[ @"settings.keyboard.add", @"settings.keyboard.change", @"settings.keyboard.remove" ]},
            {@"database", @[ @"settings.db.spots.clear" ]},
            {@"database", @[ @"settings.db.backup.now", @"settings.db.backup.restore", @"settings.db.backup.show", @"settings.db.backup.check" ]},
            {@"data", @[ @"settings.outlines.location", @"settings.outlines.download" ], @"settings.outlines.manage"},
            {@"data", @[ @"settings.mapdetail.check", @"settings.mapdetail.download" ], @"settings.mapregions.manage"},
            {@"accounts", @[ @"account.save", @"account.test", @"account.remove" ], nil, @"settings.account.qrz-xml"},
            {@"spot-sources", @[ @"settings.spots.save" ], nil, @"settings.spots.card.psk"},
            {@"spot-sources", @[ @"settings.spots.account.hrdlog" ], nil, @"settings.spots.card.hrdlog"},
            {@"spot-sources", @[ @"settings.spots.account.clubsota" ], nil, @"settings.spots.card.clubsota"},
            {@"sync", @[ @"settings.sync.startstop", @"settings.sync.activity" ]},
        };
        std::string seen, off = buttonRowsUnlike(setW, rows, &seen);
        CHECK(off.empty(), "Settings' button rows at the trailing edge: %s (not:%s)", seen.c_str(), off.empty() ? " none" : off.c_str());
    }
    {  // Every switch in Settings is the one size: the mini one the cards use, rows and cards alike (Map Display's 14 among them).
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
    {  // The switch rows (settingRow: a setting's name, then its switch), Editor's five, Linting's three and Map Display's 14: each switch named by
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
                NSTextField *name = settingRowName(row);
                if (row && [name isKindOfClass:NSTextField.class] && !name.editable) out.push_back({row, name, t});
            }
            return out;
        };
        const std::vector<Row> editorRows = rowsOf(@"settings.page.editor"), lintingRows = rowsOf(@"settings.page.linting"),
                               displayRows = rowsOf(@"settings.page.map-display");
        std::string unnamed, unread;
        int wraps = 0;
        for (const std::vector<Row> *rows : {&editorRows, &lintingRows, &displayRows})
            for (const Row &r : *rows) {
                NSString *name = r.name.stringValue;
                if (![r.toggle.accessibilityLabel isEqualToString:name])
                    unnamed += std::string(" ") + name.UTF8String + " (" + (r.toggle.accessibilityLabel.UTF8String ?: "none") + ");";
                if (!finds(name, r.toggle)) unread += std::string(" ") + name.UTF8String + ";";
                wraps += r.name.lineBreakMode == NSLineBreakByWordWrapping;
            }
        CHECK(editorRows.size() == 5 && lintingRows.size() == 3 && displayRows.size() == 14 && unnamed.empty(),
              "Settings' switch rows: Editor's %zu, Linting's %zu and Map Display's %zu switches each named for VoiceOver by its row's name "
              "(not:%s)",
              editorRows.size(), lintingRows.size(), displayRows.size(), unnamed.empty() ? " none" : unnamed.c_str());
        CHECK(editorRows.size() == 5 && lintingRows.size() == 3 && displayRows.size() == 14 && unread.empty(),
              "Settings' search reads each switch row's name, wrapping or not (%d of 22 wrap; one with an i is one line): Editor's, Linting's and "
              "Map Display's found by their "
              "names (not:%s)",
              wraps, unread.empty() ? " none" : unread.c_str());
        auto shownInView = [&](NSString *query, NSString *page) {  // searched for: its page shown, the row with that name in view
            search.stringValue = query;
            [search sendAction:search.action to:search.target];
            [setW.contentView layoutSubtreeIfNeeded];
            NSView *p = viewWithIdentifier(setW.contentView, page);
            for (const std::vector<Row> *rows : {&editorRows, &lintingRows, &displayRows})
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
        search.stringValue = @"ADIF's XML form";  // Linting's ADX explanation: "ADX is ADIF's XML form. With this on, ..."
        [search sendAction:search.action to:search.target];
        NSString *explanation = [feedback.stringValue copy];
        CHECK(colour && hatch && [explanation isEqualToString:@"No matching settings."],
              "Search: Colour ADIF syntax shows Editor, its row in view (%d); Hatch what isn't confirmed shows Map Display, its row in "
              "view (%d); an explanation's words, ADIF's XML form, find nothing (%s)",
              colour, hatch, explanation.UTF8String);
        search.stringValue = @"PSKReporter";
        [search sendAction:search.action to:search.target];
    }
    {  // Linting: the ADIF version's popup, the weekly look a switch (one control for on and off: HIG, Toggles), Check Now, ADX's
       // switch, Check Log when a log opens, and the rules' link, which opens docs/RULES.md on the project's page (logged here, not
       // opened); none of them left on Editor, which keeps its own five switches.
        NSView *linting = madeSettingsPage(@"linting"), *editor = madeSettingsPage(@"editor");
        std::string off;
        for (NSString *c in @[ @"settings.adifversion.popup", @"settings.adifversion.weekly", @"settings.adifversion.check", @"settings.adx.switch",
                               @"settings.checkonopen.switch", @"settings.rules.link" ]) {
            if (!viewWithIdentifier(linting, c)) off += std::string(" ") + c.UTF8String + " (not on Linting)";
            if (viewWithIdentifier(editor, c)) off += std::string(" ") + c.UTF8String + " (on Editor)";
        }
        for (NSString *c in @[ @"settings.editor.validate", @"settings.editor.colour", @"settings.editor.autocomplete", @"settings.editor.characters",
                               @"settings.recordpanel.switch" ])
            if (!viewWithIdentifier(editor, c) || viewWithIdentifier(linting, c)) off += std::string(" ") + c.UTF8String + " (not Editor's)";
        NSSwitch *weekly = (NSSwitch *)viewWithIdentifier(linting, @"settings.adifversion.weekly");
        bool weeklySwitch = [weekly isKindOfClass:NSSwitch.class] &&
                            weekly.state == (iniValue("adifCheckWeekly") == "0" ? NSControlStateValueOff : NSControlStateValueOn) &&
                            [weekly.accessibilityLabel isEqualToString:@"Look for new ADIF versions each week (adif.org.uk)"] &&
                            [weekly.target respondsToSelector:weekly.action];
        NSButton *link = (NSButton *)viewWithIdentifier(linting, @"settings.rules.link");
        NSString *urlLog = [tmp stringByAppendingPathComponent:@"rules-link.log"];
        setenv("ADIFLINT_TEST_URL_LOG", urlLog.UTF8String, 1);
        [link performClick:nil];
        unsetenv("ADIFLINT_TEST_URL_LOG");
        NSString *opened = [[NSString stringWithContentsOfFile:urlLog encoding:NSUTF8StringEncoding error:nil] ?: @""
            stringByTrimmingCharactersInSet:NSCharacterSet.newlineCharacterSet];
        [[NSFileManager defaultManager] removeItemAtPath:urlLog error:nil];
        bool linked = [link isKindOfClass:NSButton.class] && [link.title isEqualToString:@"The rules ADIF Lint checks"] &&
                      [opened isEqualToString:@"opened https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/blob/main/docs/RULES.md"];
        CHECK(off.empty() && weeklySwitch && linked,
              "Linting: the ADIF version, the weekly look, Check Now, ADX, Check Log when a log opens and the rules' link on it, Editor's five "
              "switches on Editor (not:%s); the weekly look a switch (%d); the rules' link %s",
              off.empty() ? " none" : off.c_str(), weeklySwitch, opened.UTF8String);
        {  // The ADIF version popup's choices each whole at its 260 points in every language: each choice as that language's table
           // words it (the plugin's tables, beside it), one choice to a popup, measured as AppKit sizes one.
            NSPopUpButton *ver = (NSPopUpButton *)viewWithIdentifier(linting, @"settings.adifversion.popup");
            NSString *shownWas = settingsPageShown();  // the page laid out, to measure against the popup's width as shown
            showSettingsPage(@"linting");
            [setW.contentView layoutSubtreeIfNeeded];
            NSString *dir = getenv("ADIFLINT_LANG_DIR") ? @(getenv("ADIFLINT_LANG_DIR"))
                                                        : [@(argv[1]).stringByDeletingLastPathComponent stringByAppendingPathComponent:@"lang"];
            std::string cut;
            CGFloat widest = 0;
            NSString *widestSaid = @"";
            for (NSString *code in @[ @"en", @"de", @"es", @"fr", @"ja", @"ko" ]) {
                NSData *json = [NSData dataWithContentsOfFile:[dir stringByAppendingFormat:@"/%@.json", code]];
                NSDictionary *table = json ? [NSJSONSerialization JSONObjectWithData:json options:0 error:nil][@"strings"] : @{};
                if (![code isEqualToString:@"en"] && !table.count) cut += std::string(" ") + code.UTF8String + " (no table)";
                auto tr = [&](NSString *key, NSDictionary *fill) {
                    NSString *t = table[key] ?: key;
                    for (NSString *k in fill) t = [t stringByReplacingOccurrencesOfString:[NSString stringWithFormat:@"{%@}", k] withString:fill[k]];
                    return t;
                };
                for (NSInteger i = 0; i < ver.numberOfItems; ++i) {
                    NSString *value = [ver itemAtIndex:i].representedObject ?: @"", *title = [ver itemAtIndex:i].title;
                    NSRange open = [title rangeOfString:@"("], close = [title rangeOfString:@")" options:NSBackwardsSearch];
                    NSString *inside = open.location != NSNotFound && close.location != NSNotFound
                                           ? [title substringWithRange:NSMakeRange(NSMaxRange(open), close.location - NSMaxRange(open))] : nil;
                    NSString *version = [[title componentsSeparatedByString:@" "] count] > 1 ? [title componentsSeparatedByString:@" "][1] : @"";
                    NSString *shown = [value isEqualToString:@"file"] ? tr(@"Each log's ADIF_VER", @{})
                                      : !value.length ? tr(@"ADIF {version} (the newest)", @{@"version" : version})
                                      : inside ? tr(@"ADIF {version} ({date})", @{@"version" : version, @"date" : inside})
                                               : tr(@"ADIF {version}", @{@"version" : version});
                    if ([code isEqualToString:@"en"]) shown = title;
                    NSPopUpButton *one = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
                    [one addItemWithTitle:shown];
                    one.font = ver.font;
                    CGFloat need = one.intrinsicContentSize.width;
                    if (need > widest) widest = need, widestSaid = [NSString stringWithFormat:@"%@ '%@'", code, shown];
                    if (need > NSWidth(ver.frame) + 0.5)
                        cut += std::string(" ") + code.UTF8String + " '" + shown.UTF8String + "' (" + std::to_string((int)need) + ")";
                }
            }
            showSettingsPage(shownWas);
            CHECK(ver.numberOfItems > 2 && std::fabs(NSWidth(ver.frame) - 260) < 0.5 && cut.empty(),
                  "The ADIF version popup's choices whole at its %.0f points in en, de, es, fr, ja and ko: the widest %s, %.0f (not:%s)",
                  NSWidth(ver.frame), widestSaid.UTF8String, widest, cut.empty() ? " none" : cut.c_str());
        }
    }
    {  // The sidebar's order, under its headings: Station & Profiles; Editor and Linting; Accounts, Spot Sources, Applications and Sync;
       // Reference Data, Database and Map Display; General. Accounts named Accounts.
        NSArray<NSString *> *order = settingsSidebarPages();
        NSString *accountsTitle = settingsNavRow(@"accounts").textField.stringValue ?: @"";
        CHECK([[order componentsJoinedByString:@","] isEqualToString:[categories componentsJoinedByString:@","]] &&
                  [accountsTitle isEqualToString:@"Accounts"],
              "the sidebar's order: %s; Accounts is %s", [order componentsJoinedByString:@","].UTF8String, accountsTitle.UTF8String);
        {  // Its five headings, each over its pages, in that order; a heading is a group row, always open, never chosen.
            NSOutlineView *list = settingsSidebar();
            NSMutableArray<NSString *> *rows = [NSMutableArray array];
            std::string unlike;
            for (NSInteger r = 0; r < list.numberOfRows; ++r) {
                id item = [list itemAtRow:r];
                if (![list.delegate outlineView:list isGroupItem:item]) {
                    [rows addObject:item];
                    continue;
                }
                NSString *heading = ((NSTableCellView *)[list viewAtColumn:0 row:r makeIfNecessary:YES]).textField.stringValue ?: @"?";
                [rows addObject:[heading stringByAppendingString:@":"]];
                if ([list.delegate outlineView:list shouldSelectItem:item] || ![list isItemExpanded:item])
                    unlike += std::string(" ") + heading.UTF8String;
            }
            NSString *want = @"You: station Logging: editor linting Connections: accounts spot-sources applications sync Data & Display: data "
                             @"database map-display App: general";
            CHECK([[rows componentsJoinedByString:@" "] isEqualToString:want] && unlike.empty(),
                  "the sidebar's headings and their pages: %s; each heading a group row, open, never chosen (not:%s)",
                  [rows componentsJoinedByString:@" "].UTF8String, unlike.empty() ? " none" : unlike.c_str());
        }
        {  // The sidebar is a source list: Down and Up choose the next and the previous page, as a click does; typing a page's name
           // chooses it (type-select); VoiceOver reads an outline, a row a page, each named by its page's title.
            NSOutlineView *list = settingsSidebar();
            NSResponder *keyboardWas = setW.firstResponder;
            showSettingsPage(@"station");
            [setW makeFirstResponder:list];
            auto press = [&](NSString *chars, unsigned short code) {
                NSEvent *e = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0
                                             timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:setW.windowNumber context:nil
                                            characters:chars charactersIgnoringModifiers:chars isARepeat:NO keyCode:code];
                [list keyDown:e];
                [setW.contentView layoutSubtreeIfNeeded];
                NSString *shown = settingsPageShown();
                return std::string(shown.UTF8String ?: "none") + ([settingsPageChosen() isEqualToString:shown] ? "" : " (not chosen)");
            };
            NSString *down = [NSString stringWithFormat:@"%C", (unichar)NSDownArrowFunctionKey],
                             *up = [NSString stringWithFormat:@"%C", (unichar)NSUpArrowFunctionKey];
            std::string once = press(down, 125), twice = press(down, 125), back = press(up, 126), typed;
            for (NSString *c in @[ @"M", @"a", @"p", @" ", @"D" ]) typed = press(c, 0);
            NSDictionary<NSString *, NSString *> *titles = @{
                @"station" : @"Station & Profiles", @"editor" : @"Editor", @"linting" : @"Linting", @"general" : @"General",
                @"accounts" : @"Accounts",
                @"applications" : @"Applications", @"sync" : @"Sync", @"database" : @"Database", @"map-display" : @"Map Display",
                @"data" : @"Reference Data", @"spot-sources" : @"Spot Sources"
            };
            std::string unnamed;
            NSMutableSet<NSNumber *> *starts = [NSMutableSet set];  // where each name starts, in the window: one x, whatever the symbol
            for (NSString *key in categories) {
                NSTextField *name = settingsNavRow(key).textField;
                if (![name.stringValue isEqualToString:titles[key]]) unnamed += std::string(" ") + key.UTF8String;
                [starts addObject:@(std::round(NSMinX([name convertRect:name.bounds toView:nil])))];
            }
            bool outline = [list.accessibilityRole isEqualToString:NSAccessibilityOutlineRole] &&
                           list.accessibilityRows.count == (NSUInteger)list.numberOfRows;
            CHECK(once == "editor" && twice == "linting" && back == "editor" && typed == "map-display" && outline && unnamed.empty() &&
                      starts.count == 1,
                  "The sidebar from the keyboard: Down shows %s, Down %s, Up %s, typing Map D %s; VoiceOver: an outline of its %ld rows (%d), "
                  "each page's named by its title (not:%s); the names start at one x (%lu)",
                  once.c_str(), twice.c_str(), back.c_str(), typed.c_str(), (long)list.numberOfRows, outline,
                  unnamed.empty() ? " none" : unnamed.c_str(),
                  (unsigned long)starts.count);
            bool editing = [keyboardWas isKindOfClass:NSTextView.class] && ((NSTextView *)keyboardWas).fieldEditor;
            [setW makeFirstResponder:editing ? (NSResponder *)((NSTextView *)keyboardWas).delegate : keyboardWas];
        }
        {  // One width: Settings can't be narrower than 720 points, and every page fits it there, none widening the window or wider than
           // the page's place; no minimise, zoom dimmed (and no full screen), the window resizable.
            NSRect was = setW.frame;
            std::string wider;
            for (NSString *key in categories) {
                showSettingsPage(key);
                [setW setContentSize:NSMakeSize(300, NSHeight(setW.contentView.frame))];  // as narrow as it goes
                [setW.contentView layoutSubtreeIfNeeded];
                NSView *page = viewWithIdentifier(setW.contentView, [@"settings.page." stringByAppendingString:key]);
                NSClipView *clip = page.enclosingScrollView.contentView;
                if (std::fabs(NSWidth(setW.contentView.frame) - 720) > 0.5 || NSWidth(page.frame) > NSWidth(clip.bounds) + 0.5)
                    wider += std::string(" ") + key.UTF8String + " (" + std::to_string((int)NSWidth(setW.contentView.frame)) + ", the page " +
                             std::to_string((int)NSWidth(page.frame)) + " in " + std::to_string((int)NSWidth(clip.bounds)) + ")";
            }
            bool frame = !(setW.styleMask & NSWindowStyleMaskMiniaturizable) && (setW.styleMask & NSWindowStyleMaskResizable) &&
                         ![setW standardWindowButton:NSWindowZoomButton].enabled && ![setW standardWindowButton:NSWindowMiniaturizeButton].enabled &&
                         (setW.collectionBehavior & NSWindowCollectionBehaviorFullScreenNone) &&
                         ![setW.delegate windowShouldZoom:setW toFrame:setW.screen.visibleFrame];
            [setW setFrame:was display:NO];
            [setW.contentView layoutSubtreeIfNeeded];
            CHECK(wider.empty() && setW.contentMinSize.width == 720 && frame,
                  "One width: every page fits Settings at its least width, %.0f points, none widening it (not:%s); no minimise, zoom dimmed, "
                  "resizable (%d)",
                  setW.contentMinSize.width, wider.empty() ? " none" : wider.c_str(), frame);
        }
        {  // Each page's heading: its symbol on a 36-point tile of the accent colour, its name in Title 1 (22 points, bold); the sidebar's
           // symbols template images the source list draws in the accent colour (no tint of their own).
            std::string off;
            for (NSString *key in categories) {
                showSettingsPage(key);
                [setW.contentView layoutSubtreeIfNeeded];
                [setW displayIfNeeded];  // the tile's colour is set as it is drawn
                NSView *tile = viewWithIdentifier(setW.contentView, @"settings.heading.tile");
                NSTextField *title = (NSTextField *)viewWithIdentifier(setW.contentView, @"settings.heading.title");
                __block bool accent = false;
                [tile.effectiveAppearance performAsCurrentDrawingAppearance:^{
                    accent = tile.layer.backgroundColor && CGColorEqualToColor(tile.layer.backgroundColor, NSColor.controlAccentColor.CGColor);
                }];
                NSFontDescriptor *d = title.font.fontDescriptor;
                bool bold = [[d objectForKey:NSFontTraitsAttribute][NSFontWeightTrait] doubleValue] >= NSFontWeightBold - 0.01;
                NSTableCellView *row = settingsNavRow(key);
                bool tinted = row.imageView.contentTintColor == nil && [row.imageView.image isTemplate];
                if (!tile || NSWidth(tile.frame) != 36 || NSHeight(tile.frame) != 36 || !accent || title.font.pointSize != 22 || !bold ||
                    ![title.stringValue isEqualToString:row.textField.stringValue] || !tinted)
                    off += std::string(" ") + key.UTF8String + " (tile " + NSStringFromSize(tile.frame.size).UTF8String +
                           (accent ? "" : ", not accent") +
                           ", title " + std::to_string((int)title.font.pointSize) + (bold ? "" : " not bold") +
                           (tinted ? "" : ", its sidebar symbol tinted") + ")";
            }
            CHECK(off.empty(), "Each page's heading: a 36-point tile of the accent colour, its name in Title 1, 22 points bold; the sidebar's "
                  "symbols in the sidebar's accent colour (not:%s)", off.empty() ? " none" : off.c_str());
        }
        {  // Reference Data: its six datasets, each once, in the plan's order; nothing of it on another page.
            showSettingsPage(@"data");
            NSView *page = viewWithIdentifier(setW.contentView, @"settings.page.data");
            NSMutableArray<NSString *> *found = [NSMutableArray array];
            NSMutableArray *views = [NSMutableArray array];
            collect(page, NSView.class, views);
            for (NSView *v in views)
                if ([@[ @"settings.country", @"settings.lotwusers", @"settings.iota", @"settings.pota", @"settings.outlines", @"settings.mapdetail" ]
                        containsObject:v.identifier])
                    [found addObject:v.identifier];
            int elsewhere = 0;
            for (NSString *key in categories)
                if (![key isEqualToString:@"data"])
                    for (NSString *ident in @[ @"settings.country", @"settings.pota", @"settings.outlines", @"settings.mapdetail" ])
                        elsewhere += viewWithIdentifier(viewWithIdentifier(setW.contentView, [@"settings.page." stringByAppendingString:key]),
                                                        ident) != nil;
            NSString *order = [found componentsJoinedByString:@" "];
            CHECK([order isEqualToString:@"settings.country settings.lotwusers settings.iota settings.pota settings.outlines settings.mapdetail"] &&
                      elsewhere == 0,
                  "Reference Data holds the six datasets, each once, in order (%s); none on another page (%d)", order.UTF8String, elsewhere);
        }
        // General: Night Mode's switch; Editor: the Record Panel's.
        showSettingsPage(@"general");
        NSSwitch *night = (NSSwitch *)viewWithIdentifier(setW.contentView, @"settings.night.switch");
        night.state = NSControlStateValueOn;
        [night sendAction:night.action to:night.target];
        pump(0.1);
        bool nightOn = H.checks[(uintptr_t)byName["Night Mode"]->_cmdID] == 1;
        // Every window of the application, not only ADIF Lint's: one the host opens once Night Mode is on (as Nextpad++'s editor) turns red.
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
        CHECK(nightOn && H.checks[(uintptr_t)byName["Night Mode"]->_cmdID] == 0, "Night Mode, switched on and off in General");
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
              "Slow Network Connection: a switch in General, kept while on");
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
            if ([[(NSTextField *)[kbTable.delegate tableView:kbTable viewForTableColumn:kbTable.tableColumns[0] row:r] stringValue]
                isEqualToString:@"Log Table..."])
                [kbTable selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)r] byExtendingSelection:NO];
        [(NSButton *)viewWithIdentifier(setW.contentView, @"settings.keyboard.remove") performClick:nil];
        pump(0.1);
        CHECK(tableItem.keyEquivalent.length == 0 && !setW.attachedSheet, "Remove takes Log Table's shortcut off");
        // Database: a local logbook added, named, filled from the open log and exported; spots recorded and kept
        // a week; a backup made, the logbook deleted, and the backup restored.
        showSettingsPage(@"database");
        NSView *dbPage = viewWithIdentifier(setW.contentView, @"settings.page.database");
        CHECK(dbPage && !dbPage.hidden && viewWithIdentifier(dbPage, @"settings.database.none") &&
                  viewWithIdentifier(dbPage, @"settings.db.spots.switch") && viewWithIdentifier(dbPage, @"settings.db.backup.switch"),
              "Database: no logbook yet; Recorded Spots and Backup & Restore");
        [(NSButton *)viewWithIdentifier(dbPage, @"settings.database.add") performClick:nil];
        pump(0.1);
        NSTextField *bookName = (NSTextField *)viewWithIdentifier(dbPage, @"settings.db.book.1.name");
        CHECK([bookName.stringValue isEqualToString:@"New Logbook"], "Add makes a logbook, its card open to name it (%s)",
              bookName.stringValue.UTF8String);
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
        NSString *exported = [NSString stringWithContentsOfFile:[dbOut stringByAppendingPathComponent:@"Home.adi"] encoding:NSUTF8StringEncoding
                                                          error:nil];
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
        // Delete and Restore ask first, each as a sheet on the Settings window, answered there: Cancel leaves things as they were.
        SheetAsked stays = askInSheet(setW, dbPage, @"settings.db.book.1.delete", @"Cancel");
        bool kept = viewWithIdentifier(dbPage, @"settings.db.card.db.book.1") != nil;
        SheetAsked gone = askInSheet(setW, dbPage, @"settings.db.book.1.delete", @"Delete");
        pump(0.1);
        bool deleted = viewWithIdentifier(dbPage, @"settings.db.card.db.book.1") == nil;
        if (backupFile) setenv("ADIFLINT_TEST_OPEN_FILE", backupFile.UTF8String, 1);
        SheetAsked notYet = askInSheet(setW, dbPage, @"settings.db.backup.restore", @"Cancel");
        bool unrestored = viewWithIdentifier(dbPage, @"settings.db.card.db.book.1") == nil;
        SheetAsked back = askInSheet(setW, dbPage, @"settings.db.backup.restore", @"Restore");
        unsetenv("ADIFLINT_TEST_OPEN_FILE");
        pump(0.1);
        CHECK(stays.ok && gone.ok && notYet.ok && back.ok && kept && unrestored,
              "Database's Delete and Restore ask first: Delete %s; its Cancel keeps the logbook (%d); Restore %s; its Cancel restores nothing (%d)",
              gone.said.c_str(), kept, back.said.c_str(), unrestored);
        NSString *restored = ((NSTextField *)viewWithIdentifier(dbPage, @"settings.db.status.db.backup")).stringValue ?: @"";
        CHECK(backupFile && deleted && viewWithIdentifier(dbPage, @"settings.db.card.db.book.1") && [restored hasPrefix:@"Restored from"],
              "backed up, deleted, restored: %s", restored.UTF8String);
        {  // With no backups folder (Nextpad++ giving no config folder), the database as it is can't be saved among the backups first, as
           // Restore's question says it is: nothing is replaced, and the page says why. The logbook renamed through a connection of the
           // harness's own, so a restore would show in its name; named back after.
            NSString *file = [tmp stringByAppendingPathComponent:@"ADIFLint.sqlite"];
            auto rename = [&](const std::string &name) {
                adif::db::Database d;
                std::string error;
                bool ok = d.open(file.UTF8String, &error) && d.renameLogbook(1, name, &error);
                d.close();
                return ok;
            };
            auto nameNow = [&] {
                adif::db::Database d;
                std::string error, name;
                if (d.open(file.UTF8String, &error))
                    for (const adif::db::Logbook &b : d.logbooks())
                        if (b.id == 1) name = b.name;
                d.close();
                return name;
            };
            auto copiesBeforeRestore = [&] {
                size_t n = 0;
                NSDirectoryEnumerator *all = [[NSFileManager defaultManager] enumeratorAtPath:tmp];
                for (NSString *f in all) n += [f hasSuffix:@" before restore.sqlite"];
                return n;
            };
            bool renamed = rename("Home since the backup");
            size_t copiesWere = copiesBeforeRestore();
            const std::string configWas = H.configDir;
            H.configDir = "";
            if (backupFile) setenv("ADIFLINT_TEST_OPEN_FILE", backupFile.UTF8String, 1);
            SheetAsked noFolder = askInSheet(setW, dbPage, @"settings.db.backup.restore", @"Restore");
            unsetenv("ADIFLINT_TEST_OPEN_FILE");
            pump(0.1);
            H.configDir = configWas;
            NSString *said = ((NSTextField *)viewWithIdentifier(dbPage, @"settings.db.status.db.backup")).stringValue ?: @"";
            std::string kept = nameNow();
            CHECK(renamed && noFolder.ok && kept == "Home since the backup" && copiesBeforeRestore() == copiesWere &&
                      [said hasPrefix:@"Not restored: "] && [said containsString:@"backups folder"],
                  "Database, Restore with no backups folder: nothing replaced, the logbook still \"%s\", no copy left anywhere (%zu, were %zu), "
                  "and said: %s",
                  kept.c_str(), copiesBeforeRestore(), copiesWere, said.UTF8String);
            rename("Home");
            [[NSNotificationCenter defaultCenter] postNotificationName:@"ADIFDatabaseChanged" object:nil];  // the page shows it so again
            pump(0.1);
        }
        {  // Clear Recorded Spots asks first, with their count, as Delete does: Cancel keeps them.
            NSString *file = [tmp stringByAppendingPathComponent:@"ADIFLint.sqlite"];
            auto spotsNow = [&] {
                adif::db::Database d;
                std::string error;
                long long n = d.open(file.UTF8String, &error) ? d.spotCount() : -1;
                d.close();
                return n;
            };
            long long was = spotsNow();
            {  // two spots, as the feeds' are recorded, through a connection of the harness's own
                adif::db::Database d;
                std::string error;
                std::vector<adif::Spot> two(2);
                for (size_t i = 0; i < two.size(); ++i)
                    two[i].key = "clear-" + std::to_string(i), two[i].epoch = (long long)time(nullptr), two[i].activator = "K5ABC",
                    two[i].khz = "14062", two[i].band = "20m", two[i].mode = "CW";
                if (d.open(file.UTF8String, &error)) d.addSpots(two, (long long)time(nullptr), &error);
                d.close();
            }
            long long planted = spotsNow();
            SheetQuestion keepThem = askedBy((NSButton *)viewWithIdentifier(dbPage, @"settings.db.spots.clear"), @"Clear", @"Cancel", setW);
            long long afterCancel = spotsNow();
            SheetQuestion clearThem = askedBy((NSButton *)viewWithIdentifier(dbPage, @"settings.db.spots.clear"), @"Clear", @"Clear", setW);
            pump(0.1);
            long long afterClear = spotsNow();
            std::string expected = "Clear " + std::to_string(planted) + " recorded spots?";
            CHECK(planted == was + 2 && keepThem.ok && keepThem.message == expected &&
                      keepThem.details == "They come back only from a backup that has them." && afterCancel == planted && clearThem.ok &&
                      afterClear == 0,
                  "Clear Recorded Spots asks first: %s; \"%s\" \"%s\"; Cancel keeps the %lld spots (%lld), Clear removes them (%lld)",
                  keepThem.said.c_str(), keepThem.message.c_str(), keepThem.details.c_str(), planted, afterCancel, afterClear);
        }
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

void welcome() {
    pump(0.2);
    NSWindow *sw = settingsWindow();
    if (sw) showSettingsPage(@"station");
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
    // Your Station: kept as typed when a field is left (its action, as leaving it sends), upper case; a bad grid is refused.
    NSMutableArray *fields = [NSMutableArray array];
    collect(sw.contentView, NSTextField.class, fields);
    NSTextField *callField = nil, *gridField = nil;
    for (NSTextField *f in fields) {
        if ([f.placeholderString isEqualToString:@"e.g. KW9D"]) callField = f;
        if ([f.placeholderString isEqualToString:@"e.g. EN52"]) gridField = f;
    }
    auto leave = [](NSTextField *f) { [f sendAction:f.action to:f.target]; };  // as leaving the field sends it (sendsActionOnEndEditing)
    callField.stringValue = @"kw9d";
    leave(callField);
    gridField.stringValue = @"EN5";
    leave(gridField);
    NSTextField *stationStatus = (NSTextField *)viewWithIdentifier(sw.contentView, @"settings.station.status");
    CHECK(labelContaining(sw.contentView, @"Maidenhead locator") != nil,
          "a bad grid is refused (status=%s hidden=%d)", stationStatus.stringValue.UTF8String, stationStatus.hidden);
    gridField.stringValue = @"en52";
    leave(gridField);
    NSString *ini = @(::ini().c_str());
    CHECK([ini containsString:@"stationCall=KW9D\n"] && [ini containsString:@"stationGrid=EN52\n"] &&
              [ini containsString:@"firstRunDone=1\n"],
          "Your Station saved: %s", ini.UTF8String);
    callField.stringValue = @"";  // later tests log into logs that name their own station
    leave(callField);
    gridField.stringValue = @"";
    leave(gridField);
    closeSettings();
}

#pragma mark - Accounts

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
                [out addObject:[NSString stringWithFormat:@"%@%@%@", a[@"integration"],
                                                          a[@"label"] ? [@":" stringByAppendingString:a[@"label"]] : @"",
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
        CHECK(stateOf(capability(3, @"logbook.upload")) == 0 &&
              [capability(3, @"logbook.import").toolTip hasPrefix:@"Import from QRZ.com Logbook downloads"] &&
                  [capability(2, @"logbook.upload").toolTip containsString:@"TQSL"],
              "ready, each saying where ADIF Lint does it (LoTW's upload is TQSL's: %s)", capability(2, @"logbook.upload").toolTip.UTF8String);
        {  // Each pill's state tells apart without its colour (Night Mode draws every window red): a symbol of its own after its
           // title, and the state in words to VoiceOver. The four states on a pill made as the page makes one, then every pill here.
            const char *words[] = {"ready", "in use", "needs attention", "off"};
            NSView *made = ((NSView * (*)(id, SEL, NSString *, NSString *)) objc_msgSend)(NSClassFromString(@"ADIFCapabilityPill"),
                                                                                       NSSelectorFromString(@"pillWithTitle:symbol:"), @"Upload",
                                                                                       @"arrow.up.circle");
            std::vector<StateLook> looks;
            for (NSInteger st = 0; st < 4; ++st) {
                [made setValue:@(st) forKey:@"state"];
                looks.push_back({words[st], [made valueForKey:@"stateGlyph"], voiceOverSays(made), words[st]});
            }
            std::string off = statesUnlike(looks);
            NSMutableArray<NSView *> *pills = [NSMutableArray array];
            collect(list, NSClassFromString(@"ADIFCapabilityPill"), pills);
            for (NSView *pill in pills) {
                NSInteger st = std::clamp<NSInteger>(stateOf(pill), 0, 3);
                std::string says = voiceOverSays(pill);
                if (!shapedAlike([pill valueForKey:@"stateGlyph"], looks[(size_t)st].mark) || says.find(words[st]) == std::string::npos)
                    off += " " + std::string(titleOf(pill).UTF8String ?: "") + " (" + words[st] + "): says \"" + says + "\";";
            }
            CHECK(off.empty() && pills.count > 0,
                  "Accounts' capability pills: each state a symbol of its own after the title, and said in words (%s, %s, %s, %s); the "
                  "page's %lu pills each its state's (not:%s)",
                  looks[0].said.c_str(), looks[1].said.c_str(), looks[2].said.c_str(), looks[3].said.c_str(), (unsigned long)pills.count,
                  off.empty() ? " none" : off.c_str());
        }
        // ClubsOTA, HRDLog.net, OpenHamClock, Wavelog, eQSL.info, DxQSO, QRZCQ Logbook and QRZCQ: what each does in this version, or
        // that it only signs in.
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
            waitUntil([&] { return ![row.pill.stringValue isEqualToString:@"Signing in…"]; });
            return std::string(row.pill.stringValue.UTF8String ?: "") + ": " + (row.pill.toolTip.UTF8String ?: "");
        };
        std::string club = testSignIn(@"clubsota"), info = testSignIn(@"eqsl-info"), dx = testSignIn(@"dxqso"), cq = testSignIn(@"qrzcq"),
                    ohc = testSignIn(@"openhamclock"), wl = testSignIn(@"wavelog");
        CHECK(club == "Signed in: ClubsOTA accepted the token (TEST)." && info == "Signed in: eQSL.info accepted the key (TEST)." &&
                  dx == "Signed in: DxQSO accepted the vendor and station tokens." &&
                  cq.find("Signed in: Signed in. QRZCQ subscription until") == 0 &&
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
                  viewWithIdentifier(sw.contentView, @"settings.spots.disclosure.spothole") &&
                  viewWithIdentifier(sw.contentView, @"settings.spots.disclosure.psk") &&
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
        [sw.contentView layoutSubtreeIfNeeded];  // the card just opened laid out first (its button row's height follows its width)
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
        CHECK([qrz.pill.stringValue isEqualToString:@"Off"] && [accountsOrder() hasPrefix:@"qrz-xml(off) hamqth"] && lookupShown(1) &&
              !lookupShown(0) &&
                  stateOf(capability(0, @"callbook.lookup")) == 3,
              "switched off: the pill says Off, its Lookup is off too, the file keeps it, and Look up uses HamQTH: %s",
              qrz.pill.stringValue.UTF8String);
        [qrzOn performClick:nil];
        CHECK([qrz.pill.stringValue isEqualToString:@"Saved"] && lookupShown(0), "switched on again: %s", qrz.pill.stringValue.UTF8String);
        openAccount(qrz);
        {  // Remove asks first, a sheet on Settings' window naming the account, what goes with it and what stops; Cancel leaves the
           // account, its sign-in, the accounts file and ADIFLint.ini as they were.
            NSString *fileWas = [NSString stringWithContentsOfFile:accountsPath encoding:NSUTF8StringEncoding error:nil] ?: @"";
            std::string iniWas = ::ini();
            SheetQuestion kept = askedBy(findButton(qrz.box, @"Remove"), @"Remove", @"Cancel", sw);
            NSString *fileNow = [NSString stringWithContentsOfFile:accountsPath encoding:NSUTF8StringEncoding error:nil] ?: @"";
            bool same = accountRow(sw, @"settings.account.qrz-xml").box == qrz.box && [fileNow isEqualToString:fileWas] && ::ini() == iniWas &&
                        [qrz.pill.stringValue isEqualToString:@"Saved"] && [qrz.user.stringValue isEqualToString:@"TEST"] && lookupShown(0);
            CHECK(kept.ok && same && kept.message == "Remove the account QRZ.com?" &&
                      kept.details == "Its saved sign-in is deleted from this Mac, and what ADIF Lint does with it stops: Lookup. Look up then "
                                      "uses the next callbook account in the list, if there is one.",
                  "An account's Remove asks first: %s; \"%s\" \"%s\"; Cancel keeps the account, its sign-in, the accounts file and the ini (%d)",
                  kept.said.c_str(), kept.message.c_str(), kept.details.c_str(), same);
        }
        askedBy(findButton(qrz.box, @"Remove"), @"Remove", @"Remove", sw);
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
            return sw.attachedSheet ? (NSButton *)viewWithIdentifier(sw.attachedSheet.contentView, [@"accounts.add." stringByAppendingString:ident])
                                    : nil;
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
        CHECK(!sw.attachedSheet && qrzAgain.box && [qrzAgain.pill.stringValue isEqualToString:@"Signed in"] &&
              qrzAgain.secret.stringValue.length == 0 &&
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
                                      windowNumber:sw.windowNumber context:nil eventNumber:0 clickCount:1
                                          pressure:type == NSEventTypeLeftMouseUp ? 0 : 1];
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
            if (!wasOpen && !hamqthBody.hidden) [(NSButton *)viewWithIdentifier(hamqthBox, @"account.disclosure") performClick:nil];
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
        CHECK([logKeyNow.pill.stringValue isEqualToString:@"Not saved"] &&
              [logKeyNow.pill.toolTip isEqualToString:@"Enter the callsign of the log this key is for."],
              "no callsign, no save: %s", logKeyNow.pill.toolTip.UTF8String);
        ((NSTextField *)viewWithIdentifier(logKeyNow.box, @"account.log")).stringValue = @"w1aw";
        [findButton(logKeyNow.box, @"Add Account") performClick:nil];
        pump(0.3);
        waitUntil([&] {  // its pill says Checking... until the statuses come (the status snapshot's queue): waited for
            SettingsRow r = accountRow(sw, @"settings.account.qrz-logbook.W1AW");
            return !sw.attachedSheet && r.box && ![r.pill.stringValue isEqualToString:@"Checking…"];
        });
        SettingsRow w1aw = accountRow(sw, @"settings.account.qrz-logbook.W1AW");
        CHECK(!sw.attachedSheet && w1aw.box && [w1aw.pill.stringValue isEqualToString:@"Saved"] && [accountsOrder() hasSuffix:@"qrz-logbook:W1AW"],
              "listed as the log W1AW's account: %s", w1aw.pill.stringValue.UTF8String);

        // The heading's menu moves a card a step, and the list keeps the order.
        NSString *firstId = ((NSView *)list.arrangedSubviews[0]).identifier;
        NSString *secondId = ((NSView *)list.arrangedSubviews[1]).identifier;
        auto menuMove = [&](NSString *ident, NSString *title) {
            NSMutableArray *heads = [NSMutableArray array];
            collect(viewWithIdentifier(list, ident), NSClassFromString(@"ADIFCardLiftHeader"), heads);
            NSMenu *menu = [(NSView *)heads.firstObject menuForEvent:[NSApp currentEvent]];
            if ([menu indexOfItemWithTitle:title] >= 0) [menu performActionForItemAtIndex:[menu indexOfItemWithTitle:title]];
            pump(0.3);
        };
        menuMove(firstId, @"Move Down");
        CHECK([((NSView *)list.arrangedSubviews[0]).identifier isEqualToString:secondId] &&
                  [((NSView *)list.arrangedSubviews[1]).identifier isEqualToString:firstId] && [accountsOrder() hasPrefix:@"hamqth qrz-xml"],
              "Move Down: %s steps down below %s", firstId.UTF8String, secondId.UTF8String);
        menuMove(firstId, @"Move Up");
        CHECK([((NSView *)list.arrangedSubviews[0]).identifier isEqualToString:firstId] && [accountsOrder() hasPrefix:@"qrz-xml hamqth"],
              "Move Up: %s is first again", firstId.UTF8String);
        {  // Without a pointer (HIG, Accessibility: "Let people use the keyboard alone"): the heading's keys and menu, VoiceOver's actions on the
           // card, each move said; the accounts file's order after a key move the one a drag writes; the order left as it was.
            std::string said, off = cardMovesUnlike(sw, list, @"account.title", [&] { return std::string(accountsOrder().UTF8String); }, &said);
            CHECK(off.empty(), "Accounts' cards moved without a pointer: %s (not:%s)", said.c_str(), off.empty() ? " none" : off.c_str());
        }
        closeSettings();

    }
}

#pragma mark - The country file

void countryFile() {
    run("Settings...");
    NSWindow *setw = settingsWindow();
    madeSettingsPage(@"data");  // a page is made the first time it is shown, or asked for
    NSView *country = setw ? viewWithIdentifier(setw.contentView, @"settings.country") : nil;
    CHECK(country && findButton(country, @"Update"), "Country Data section with Update");
    if (country) {
        auto countryStatus = [&]() {
            NSMutableArray *labels = [NSMutableArray array];
            collect(country, NSTextField.class, labels);
            return str(((NSTextField *)labels.lastObject).stringValue);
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

void lotwUsers() {
    run("Settings...");
    NSWindow *sw = settingsWindow();
    openSettingsGroup(sw, @"settings.lotwusers");
    NSView *section = sw ? viewWithIdentifier(sw.contentView, @"settings.lotwusers") : nil;
    NSButton *update = section ? (NSButton *)viewWithIdentifier(section, @"settings.lotwusers.update") : nil;
    CHECK(update && [update.title isEqualToString:@"Download"], "LoTW users: not downloaded at first, with Download");
    // As a click does, but with no run of the run loop for the click's highlight, in which the fixture's answer can come first.
    [update sendAction:update.action to:update.target];
    {  // While it downloads (the fixture's answer not in yet), its pill says so, in the busy colour.
        NSMutableArray *pills = [NSMutableArray array];
        collect(section, NSClassFromString(@"ADIFStatusPill"), pills);
        NSTextField *pill = nil;
        for (NSTextField *p in pills)
            if (!p.hiddenOrHasHiddenAncestor) pill = p;
        bool busy = pill && [pill.stringValue isEqualToString:@"Downloading"] && [[pill valueForKey:@"busy"] boolValue];
        CHECK(busy, "LoTW users: while the list downloads, its pill says %s, in the busy colour (%d)", pill ? pill.stringValue.UTF8String : "nothing",
              busy);
    }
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
    [findButton(panelView(qwl), @"Close") performClick:nil];  // in a console frame, in the activation layout left open: the frame closed

    // The Log Table's LoTW column, from the headings' menu.
    H.doc = "lotw\n<ADIF_VER:5>3.1.7\n<EOH>\n<CALL:4>K1AB <QSO_DATE:8>20261009 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <EOR>\n"
            "<CALL:5>W9ZZZ <QSO_DATE:8>20261009 <TIME_ON:4>1210 <BAND:3>20m <MODE:2>CW <EOR>\n";
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.3);
    openPanel(@"logtable");
    NSWindow *ltw = windowTitled(@"Log Table");
    NSTableView *ltt = ltw ? findTable(panelView(ltw)) : nil;  // in the console, in the activation layout above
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
    // Offline Mode from the menu: one post, the menu ticked, Settings' switch on; again from the switch, with its own value: none. The
    // Map in Log History for it: On the Air, Offline Mode takes the Map there too, and the settings that keeps are posts of their own.
    NSSegmentedControl *wf = (NSSegmentedControl *)mapControl(@"map.workflow");
    const NSInteger wfWas = wf.selectedSegment;
    auto toWorkflow = [&](NSInteger w) {
        if (!wf || wf.selectedSegment == w) return;
        wf.selectedSegment = w;
        [wf sendAction:wf.action to:wf.target];
        pump(0.3);
    };
    toWorkflow(0);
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
    posts.stop();
    toWorkflow(wfWas);
    // Night Mode from the menu: one post, once every window is tinted; General's switch and the menu's tick follow.
    posts.start();
    runItem("Night Mode");
    NSSwitch *nightSwitch = (NSSwitch *)viewWithIdentifier(setW.contentView, @"settings.night.switch");
    bool nightOnce = posts.once("nightMode") && posts.darkAtPost.size() == 1 && posts.darkAtPost[0] && ticked(nightItem) &&
                     nightSwitch.state == NSControlStateValueOn;
    posts.start();
    runItem("Night Mode");
    bool nightBack = posts.once("nightMode") && !ticked(nightItem) && nightSwitch.state == NSControlStateValueOff;
    CHECK(nightOnce && nightBack, "a setting changed: Night Mode posts once, after the windows are tinted, and the menu's tick and General's "
          "switch follow (%d, back %d)", nightOnce, nightBack);
    // Map Display's Reset: one post, made by its Reset, naming what it put back.
    NSView *page = mapDisplayPage();
    NSSwitch *hatch = (NSSwitch *)viewWithIdentifier(page, @"settings.mapdisplay.hatch");
    std::string hatchWas = iniValue("mapHatch");
    hatch.state = NSControlStateValueOn;
    [hatch sendAction:hatch.action to:hatch.target];
    posts.start();
    [(NSButton *)viewWithIdentifier(page, @"settings.mapdisplay.reset") performClick:nil];
    bool resetOnce = posts.keys.size() == 1 && posts.madeBy[0] == (1u << 8) &&
                     std::count(posts.keys[0].begin(), posts.keys[0].end(), "mapHatch") == 1;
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
    NSString *title = labels.count > 0 ? ((NSTextField *)labels[0]).stringValue : @"",
                      *place = labels.count > 1 ? ((NSTextField *)labels[1]).stringValue : @"";
    bool listed = !list.hidden && sidebar.hiddenOrHasHiddenAncestor && table.numberOfRows >= 1 && [title isEqualToString:@"Grey line"] &&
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
    NSView *grey = viewWithIdentifier(setW.contentView, @"settings.mapdisplay.greyline");
    NSClipView *clip = grey.enclosingScrollView.contentView;
    bool chosen = [settingsPageShown() isEqualToString:@"map-display"] && setW.firstResponder == grey && list.hidden &&
                  !sidebar.hiddenOrHasHiddenAncestor && clip &&
                  NSContainsRect([clip convertRect:clip.bounds toView:nil], [grey convertRect:grey.bounds toView:nil]);
    // Up from the first row goes back to the field; nothing, the sidebar; no match, the sidebar and "No matching settings.".
    type(@"grey");
    [window control:search textView:editor doCommandBySelector:@selector(moveDown:)];
    NSEvent *up = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:setW.windowNumber
                                    context:nil characters:@"" charactersIgnoringModifiers:@"" isARepeat:NO keyCode:126];
    [table keyDown:up];
    bool backUp = setW.firstResponder == editor || setW.firstResponder == search;
    type(@"");
    bool emptyBack = list.hidden && !sidebar.hiddenOrHasHiddenAncestor && feedback.hidden;
    type(@"zzqqxx");
    bool none = list.hidden && !sidebar.hiddenOrHasHiddenAncestor && !feedback.hidden &&
                [feedback.stringValue isEqualToString:@"No matching settings."];
    type(@"");
    // Each page's search table and the page agree: every entry names a view the page has, and shows its title (or its placeholder)
    // there, as a label, a heading, a button's title or a field's placeholder.
    std::string strays;
    size_t entries = 0;
    NSArray<NSArray<NSString *> *> *tables = ((NSArray * (*)(id, SEL)) objc_msgSend)(window, NSSelectorFromString(@"settingsSearchTables"));
    for (NSArray<NSString *> *e : tables) madeSettingsPage(e[0]);  // each page made, as Settings makes it when first needed
    for (NSArray<NSString *> *e : tables) {
        ++entries;
        NSView *page = viewWithIdentifier(setW.contentView, [@"settings.page." stringByAppendingString:e[0]]);
        NSArray<NSString *> *parts = [e[1] componentsSeparatedByString:@"/"];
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
        if (!v || !titled)
            strays += std::string(" ") + e[0].UTF8String + ":" + e[1].UTF8String + " '" + e[2].UTF8String + "'" + (v ? "" : " (no view)") + ";";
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
            for (NSArray<NSString *> *r :
                 ((NSArray * (*)(id, SEL, NSString *)) objc_msgSend)(window, NSSelectorFromString(@"settingsResultsFor:"), e[i]))
                found = found || ([r[0] isEqualToString:e[0]] && [r[1] isEqualToString:e[1]]);
            if (!found) unfound += std::string(" ") + e[0].UTF8String + ":" + e[1].UTF8String + " '" + e[i].UTF8String + "' (" + what[i - 2] + ");";
        }
    CHECK(unfound.empty(), "Search finds each entry by its title, its placeholder and its keywords, in the language shown (%s) (not:%s)", language,
          unfound.empty() ? " none" : unfound.c_str());
    // Each page's older title (Profiles, Preferences, Online Accounts, in English in every language) finds the page that holds its
    // settings, at their group where they have one (the profiles'); Return on each shows that page.
    std::string formerly;
    bool former = true;
    for (NSArray<NSString *> *want in @[ @[ @"Profiles", @"station", @"settings.profiles" ], @[ @"Preferences", @"general", @"" ],
                                         @[ @"Online Accounts", @"accounts", @"" ] ]) {
        bool inList = false;
        for (NSArray<NSString *> *r :
             ((NSArray * (*)(id, SEL, NSString *)) objc_msgSend)(window, NSSelectorFromString(@"settingsResultsFor:"), want[0]))
            inList = inList || ([r[0] isEqualToString:want[1]] && [r[1] isEqualToString:want[2]]);
        search.stringValue = want[0];
        [search sendAction:search.action to:search.target];
        NSString *shown = settingsPageShown();
        former &= inList && [shown isEqualToString:want[1]];
        formerly += std::string(" ") + want[0].UTF8String + ": " + (inList ? "listed" : "not listed") + ", Return shows " +
                    (shown.UTF8String ?: "none") + ";";
    }
    type(@"");
    CHECK(former, "Search finds each page by the title it had:%s", formerly.c_str());
    {  // Reference Data's older titles (QSO Data, POTA, Map) find it, at the group that holds their settings; Return shows it for QSO
       // Data and Map (POTA's first result is Spot Sources' Spothole); Map Display's own results for Map stay, its page among them.
        std::string said;
        bool all = true;
        for (NSArray<NSString *> *want in @[ @[ @"QSO Data", @"settings.lookups" ], @[ @"POTA", @"settings.parks" ],
                                            @[ @"Map", @"settings.mapdetail" ] ]) {
            bool inList = false;
            int display = 0;
            for (NSArray<NSString *> *r :
                 ((NSArray * (*)(id, SEL, NSString *)) objc_msgSend)(window, NSSelectorFromString(@"settingsResultsFor:"), want[0])) {
                inList = inList || ([r[0] isEqualToString:@"data"] && [r[1] isEqualToString:want[1]] && [r[2] isEqualToString:@"Reference Data"]);
                display += [r[0] isEqualToString:@"map-display"];
            }
            search.stringValue = want[0];
            [search sendAction:search.action to:search.target];
            NSString *shown = settingsPageShown();
            bool ok = inList && [shown isEqualToString:[want[0] isEqualToString:@"POTA"] ? @"spot-sources" : @"data"];
            all &= ok;
            said += std::string(" ") + want[0].UTF8String + ": " + (inList ? "listed" : "not listed") + ", Return shows " +
                    (shown.UTF8String ?: "none") +
                    ([want[0] isEqualToString:@"Map"] ? ", Map Display's " + std::to_string(display) + " listed too" : "") + ";";
            all &= ![want[0] isEqualToString:@"Map"] || display > 0;
        }
        type(@"");
        CHECK(all, "Search finds Reference Data by the titles its pages had:%s", said.c_str());
    }
    CHECK(listed && intoList && chosen && backUp && emptyBack && none,
          "Search's results: typed, a list in the sidebar's place, its rows a title with its page and group (%d: '%s', '%s'); Down into it "
          "(%d); Return chooses: Map Display, Grey line in view with the keyboard on it, the sidebar back (%d); Up back to the field (%d); "
          "empty, the sidebar (%d); no match, the sidebar and No matching settings. (%d)",
          listed, title.UTF8String, place.UTF8String, intoList, chosen, backUp, emptyBack, none);
    doneWithSettings();
}

#pragma mark - Pages made when first needed, and the statuses off the main thread

namespace {

// The plugin's signposts as they end (Foundation/Signposts.h's timing hook): Settings' intervals, the Keychain's queries and TQSL's
// reads among them, each with its thread.
struct Signpost {
    std::string name, detail;
    uint64_t start, end;
    bool main;
};
std::mutex gSignpostLock;
std::vector<Signpost> gSignposts;
void signpostHook(const char *name, const char *detail, uint64_t start, uint64_t end, bool main) {
    std::lock_guard<std::mutex> hold(gSignpostLock);
    gSignposts.push_back({name, detail ?: "", start, end, main});
}
using SignpostHook = void (*)(const char *, const char *, uint64_t, uint64_t, bool);
void listenToSignposts(bool on) {
    ((void (*)(id, SEL, SignpostHook))objc_msgSend)(NSClassFromString(@"ADIFSignposts"), NSSelectorFromString(@"setTimingHook:"),
                                                    on ? signpostHook : nullptr);
    std::lock_guard<std::mutex> hold(gSignpostLock);
    gSignposts.clear();
}
std::vector<Signpost> signpostsSoFar() {
    std::lock_guard<std::mutex> hold(gSignpostLock);
    return gSignposts;
}
// A read of the Keychain or of TQSL's certificates.
bool isStoreRead(const Signpost &s) {
    return s.name == "savedSecret" || s.name == "savedUser" || s.name == "savedCredential" || s.name == "tqslPassphrase" || s.name == "certificates";
}
// The Keychain queries and certificate reads made on the main thread from `t0` to `t1`, each named with what it was for and the
// innermost Settings interval it ran in ("savedCredential(qrz-xml) in refreshFromStore"): "" when none.
std::string mainThreadReads(uint64_t t0, uint64_t t1) {
    std::vector<Signpost> all = signpostsSoFar();
    std::map<std::string, int> found;
    for (const Signpost &r : all) {
        if (!r.main || !isStoreRead(r) || r.start < t0 || r.end > t1) continue;
        const Signpost *in = nullptr;
        for (const Signpost &o : all)  // (saved is the Keychain's own wrapper)
            if (o.main && !isStoreRead(o) && o.name != "saved" && &o != &r && o.start <= r.start && r.end <= o.end && (!in || o.start >= in->start))
                in = &o;
        ++found[r.name + "(" + r.detail + ")" + (in ? " in " + in->name + (in->detail.empty() ? "" : "(" + in->detail + ")") : "")];
    }
    std::string out;
    for (const auto &[what, n] : found) out += (out.empty() ? "" : "; ") + what + (n > 1 ? " x" + std::to_string(n) : "");
    return out;
}
int count(const std::string &name, bool main, uint64_t t0, uint64_t t1) {
    int n = 0;
    for (const Signpost &s : signpostsSoFar()) n += s.name == name && s.main == main && s.start >= t0 && s.end <= t1;
    return n;
}
// Settings dropped, as before its first open (its panels closed first); with `statuses`, the session's status snapshot too.
void forgetSettings(bool statuses) {
    ((void (*)(id, SEL, NSString *))objc_msgSend)(NSClassFromString(@"ADIFSettingsWindow"), NSSelectorFromString(@"openForTests:"), @"closePanels");
    pump(0.2);
    ((void (*)(id, SEL, BOOL))objc_msgSend)(NSClassFromString(@"ADIFSettingsWindow"), NSSelectorFromString(@"forgetForTests:"), statuses);
}
// A deep link as its caller makes it (ADIFSettingsWindow's openForTests:: "settings:-3", "account:qrz-xml", "facts:Home"...).
void openLink(NSString *link) {
    ((void (*)(id, SEL, NSString *))objc_msgSend)(NSClassFromString(@"ADIFSettingsWindow"), NSSelectorFromString(@"openForTests:"), link);
}
std::string madePages() {
    NSArray<NSString *> *made = ((NSArray * (*)(id, SEL)) objc_msgSend)(NSClassFromString(@"ADIFSettingsWindow"),
                                                                        NSSelectorFromString(@"madePagesForTests"));
    return [made componentsJoinedByString:@","].UTF8String;
}
// Each account card's pill, and each profile card's certificate, still being checked.
int stillChecking() {
    NSMutableArray *views = [NSMutableArray array];
    collect(settingsWindow().contentView, NSView.class, views);
    int n = 0;
    for (NSView *v in views) {
        n += [v.identifier isEqualToString:@"account.pill"] && [((NSTextField *)v).stringValue isEqualToString:@"Checking…"];
        n += [v.identifier isEqualToString:@"profile.certificate"] && [((NSPopUpButton *)v).titleOfSelectedItem isEqualToString:@"Checking…"];
    }
    return n;
}
NSString *pillOf(NSString *card) {
    NSView *c = viewWithIdentifier(settingsWindow().contentView, card);
    return ((NSTextField *)viewWithIdentifier(c, @"account.pill")).stringValue ?: @"(none)";
}
// The keyboard's view as a path of identifiers, innermost first ("account.user<settings.account.qrz-xml<…"), and its class.
std::string keyboardIn(NSWindow *w) {
    NSResponder *fr = w.firstResponder;
    if ([fr isKindOfClass:NSTextView.class] && ((NSTextView *)fr).isFieldEditor) fr = (NSResponder *)((NSTextView *)fr).delegate;
    std::string path = NSStringFromClass(fr.class).UTF8String;
    for (NSView *a = [fr isKindOfClass:NSView.class] ? (NSView *)fr : nil; a; a = a.superview)
        if (a.identifier.length && ![a.identifier hasPrefix:@"_NS"]) {
            path += std::string(" ") + a.identifier.UTF8String;
            break;
        }
    return path;
}

}  // namespace

// Settings is made with no page; a page is made when first shown, then kept; what is set for a page not made yet is set when it is
// made (R7); a deep link works as the first thing, each landing on its page and control (the table below); search makes no page.
void lazy() {
    // Settings dropped, as before its first open, with Station the page shown last: Settings opens at that page, so each open here
    // starts at Station, as a first open with no page kept does.
    auto forgetAtStation = [] {
        if (settingsWindow()) showSettingsPage(@"station");
        forgetSettings(false);
    };
    forgetAtStation();
    {  // The window made: its sidebar, heading, scroll view and search field, and no page.
        id fresh = [[NSClassFromString(@"ADIFSettingsWindow") alloc] init];
        NSWindow *fw = ((NSWindow * (*)(id, SEL)) objc_msgSend)(fresh, NSSelectorFromString(@"window"));
        NSStackView *pages = (NSStackView *)viewWithIdentifier(fw.contentView, @"settings.pages");
        NSOutlineView *sidebar = (NSOutlineView *)viewWithIdentifier(fw.contentView, @"settings.sidebar");
        NSUInteger nav = 0;
        for (NSInteger r = 0; r < sidebar.numberOfRows; ++r) nav += ![sidebar.delegate outlineView:sidebar isGroupItem:[sidebar itemAtRow:r]];
        CHECK(pages && pages.arrangedSubviews.count == 0 && nav == 11 && viewWithIdentifier(fw.contentView.superview, @"settings.search") &&
                  [[sidebar itemAtRow:sidebar.selectedRow] isEqual:@"station"],
              "Settings made: its sidebar (%lu pages), heading, scroll view and search field, and no page (%lu made)", (unsigned long)nav,
              (unsigned long)pages.arrangedSubviews.count);
        [fw orderOut:nil];
        fw.identifier = nil;
    }
    // From the Settings command: Station alone made and shown; each page made when first shown, and kept.
    runItem("Settings...");
    NSWindow *w = settingsWindow();
    CHECK(madePages() == "station" && [settingsPageShown() isEqualToString:@"station"], "Settings opened: Station alone made, and shown (%s)",
          madePages().c_str());
    CHECK(std::fabs(NSWidth(w.contentView.frame) - 720) < 0.5 && w.contentMinSize.width == 720,
          "Settings opens 720 points wide, its least width (%.0f, least %.0f)", NSWidth(w.contentView.frame), w.contentMinSize.width);
    std::string unmade, unkept;
    NSMutableDictionary<NSString *, NSView *> *views = [NSMutableDictionary dictionary];
    NSArray<NSString *> *keys = @[ @"station", @"editor", @"linting", @"accounts", @"spot-sources", @"applications", @"sync", @"data", @"database",
                                   @"map-display", @"general" ];
    for (NSString *key in keys) {
        showSettingsPage(key);
        NSView *page = viewWithIdentifier(w.contentView, [@"settings.page." stringByAppendingString:key]);
        if (!page || page.hidden) unmade += std::string(" ") + key.UTF8String;
        views[key] = page;
    }
    for (NSString *key in keys) {
        showSettingsPage(key);
        if (viewWithIdentifier(w.contentView, [@"settings.page." stringByAppendingString:key]) != views[key])
            unkept += std::string(" ") + key.UTF8String;
    }
    CHECK(unmade.empty() && unkept.empty() &&
          madePages() == "station,editor,linting,accounts,spot-sources,applications,sync,data,database,map-display,general",
          "Each page made when first shown, and kept (not shown:%s; made again:%s)", unmade.empty() ? " none" : unmade.c_str(),
          unkept.empty() ? " none" : unkept.c_str());
    {  // The window's title names the page shown, each page (HIG, Settings); the Window menu names the window ADIF Lint Settings among
       // the host's windows (a Window menu given to the harness's application while it looks).
        std::string untitled;
        for (NSString *key in keys) {
            showSettingsPage(key);
            NSString *name = settingsNavRow(key).textField.stringValue ?: @"";
            if (!name.length || ![w.title isEqualToString:name])
                untitled += std::string(" ") + key.UTF8String + " (" + (w.title.UTF8String ?: "") + ")";
        }
        NSMenu *menuWas = NSApp.windowsMenu, *windows = [[NSMenu alloc] initWithTitle:@"Window"];
        NSApp.windowsMenu = windows;
        [w orderOut:nil];
        runItem("Settings...");
        showSettingsPage(@"editor");
        NSString *listed = @"(none)";
        for (NSMenuItem *item in windows.itemArray)
            if (item.target == w) listed = item.title;
        NSApp.windowsMenu = menuWas;
        CHECK(untitled.empty() && [w.title isEqualToString:@"Editor"] && [listed isEqualToString:@"ADIF Lint Settings"],
              "The window's title names the page shown, each page's (not:%s; Editor's: %s); the Window menu names the window %s",
              untitled.empty() ? " none" : untitled.c_str(), w.title.UTF8String, listed.UTF8String);
    }
    {  // The page shown last is shown again when Settings opens (HIG, Settings), made alone: kept in settingsPage, read when Settings is
       // made again, as after a relaunch.
        showSettingsPage(@"spot-sources");
        std::string kept = iniValue("settingsPage");
        forgetSettings(false);
        runItem("Settings...");
        w = settingsWindow();
        std::string made = madePages();
        CHECK(kept == "spot-sources" && made == "spot-sources" && [settingsPageShown() isEqualToString:@"spot-sources"] &&
                  [settingsPageChosen() isEqualToString:@"spot-sources"] && [w.title isEqualToString:@"Spot Sources"],
              "The page shown last kept (settingsPage=%s) and shown again when Settings is made and opened again: made alone (%s), chosen in "
              "the sidebar, the title %s",
              kept.c_str(), made.c_str(), w.title.UTF8String);
        showSettingsPage(@"station");
    }

    {  // A page's older key leads to it (R19), from each way in: showSetting (profiles at the profiles' group, in view, the keyboard in
       // no field above it; application at General; a page's own key too), selectCategory:, and a page remembered under its older key
       // (settingsPage): shown, made alone, and kept under its own key.
        std::string said;
        auto at = [&](std::string how, NSString *want) {
            NSString *shown = settingsPageShown();
            bool ok = [shown isEqualToString:want] && [settingsPageChosen() isEqualToString:want] && settingsWindow().visible;
            said += " " + how + " " + (shown.UTF8String ?: "none") + (ok ? "" : std::string(" (not ") + want.UTF8String + ")") + ";";
            return ok;
        };
        forgetAtStation();
        openLink(@"setting:profiles");
        NSWindow *sw = settingsWindow();
        [sw.contentView layoutSubtreeIfNeeded];
        NSStackView *group = (NSStackView *)viewWithIdentifier(sw.contentView, @"settings.profiles");
        NSView *heading = group.arrangedSubviews.firstObject;
        NSClipView *clip = group.enclosingScrollView.contentView;
        bool inView = heading && clip && NSContainsRect([clip convertRect:clip.bounds toView:nil], [heading convertRect:heading.bounds toView:nil]);
        std::string keyboard = sw ? keyboardIn(sw) : "none (no window)";
        bool all = at("setting:profiles", @"station") && inView && keyboard.rfind("NSWindow", 0) == 0;
        said += std::string(" its profiles ") + (inView ? "in view" : "not in view") + ", the keyboard " + keyboard + ";";
        openLink(@"setting:application");
        all &= at("setting:application", @"general");
        openLink(@"setting:station");
        all &= at("setting:station", @"station");
        openLink(@"setting:general");
        all &= at("setting:general", @"general");
        for (NSString *old in @[ @"profiles", @"application" ]) {
            ((void (*)(id, SEL, NSString *))objc_msgSend)(settingsObject(), NSSelectorFromString(@"selectCategory:"), old);
            all &= at(std::string("selectCategory:") + old.UTF8String, [old isEqualToString:@"profiles"] ? @"station" : @"general");
        }
        for (NSArray<NSString *> *r in @[ @[ @"profiles", @"station" ], @[ @"application", @"general" ] ]) {
            forgetSettings(false);
            openLink([@"remember:" stringByAppendingString:r[0]]);
            std::string was = iniValue("settingsPage");
            runItem("Settings...");
            std::string made = madePages(), kept = iniValue("settingsPage");
            all &= at("remembered " + was, r[1]) && made == r[1].UTF8String && kept == r[1].UTF8String;
            said += " made " + made + ", kept " + kept + ";";
        }
        showSettingsPage(@"station");
        CHECK(all, "A page's older key leads to it (R19):%s", said.c_str());
    }
    {  // Reference Data's older keys (R19): pota at its Parks group, map at its Map detail group (the regions' parts shown), each in
       // view, from a deep link and from selectCategory:; and a page remembered under its older key (settingsPage): Reference Data,
       // made alone, and kept under its own key.
        std::string said;
        bool all = true;
        auto at = [&](std::string how, NSString *group) {
            NSWindow *sw = settingsWindow();
            [sw.contentView layoutSubtreeIfNeeded];
            NSStackView *g = (NSStackView *)viewWithIdentifier(sw.contentView, group);
            NSView *heading = g.arrangedSubviews.firstObject;
            NSClipView *clip = g.enclosingScrollView.contentView;
            bool inView = heading && clip &&
                          NSContainsRect([clip convertRect:clip.bounds toView:nil], [heading convertRect:heading.bounds toView:nil]);
            bool parts = !viewWithIdentifier(sw.contentView, @"settings.mapdetail.parts").hidden;
            NSString *shown = settingsPageShown();
            bool ok = [shown isEqualToString:@"data"] && [settingsPageChosen() isEqualToString:@"data"] && sw.visible && inView &&
                      parts == [group isEqualToString:@"settings.mapdetail"];
            said += " " + how + " " + (shown.UTF8String ?: "none") + (inView ? ", in view" : ", not in view") + (parts ? ", the regions shown" : "") +
                    (ok ? "" : " (wrong)") + ";";
            if (parts) [(NSButton *)viewWithIdentifier(sw.contentView, @"settings.mapregions.manage") performClick:nil];  // hidden again
            return ok;
        };
        forgetAtStation();
        openLink(@"setting:pota");
        all &= at("setting:pota", @"settings.parks");
        showSettingsPage(@"station");
        openLink(@"setting:map");
        all &= at("setting:map", @"settings.mapdetail");
        for (NSArray<NSString *> *r in @[ @[ @"pota", @"settings.parks" ], @[ @"map", @"settings.mapdetail" ] ]) {
            showSettingsPage(@"station");
            ((void (*)(id, SEL, NSString *))objc_msgSend)(settingsObject(), NSSelectorFromString(@"selectCategory:"), r[0]);
            all &= at(std::string("selectCategory:") + r[0].UTF8String, r[1]);
        }
        for (NSString *old in @[ @"pota", @"map" ]) {
            forgetSettings(false);
            openLink([@"remember:" stringByAppendingString:old]);
            std::string was = iniValue("settingsPage");
            runItem("Settings...");
            std::string made = madePages(), kept = iniValue("settingsPage");
            bool ok = [settingsPageShown() isEqualToString:@"data"] && made == "data" && kept == "data";
            all &= ok;
            said += " remembered " + was + " " + (settingsPageShown().UTF8String ?: "none") + ", made " + made + ", kept " + kept +
                    (ok ? "" : " (wrong)") + ";";
        }
        showSettingsPage(@"station");
        CHECK(all, "Reference Data's older keys lead to it (R19):%s", said.c_str());
    }

    // What is set for a page not made yet, set when it is made (R7): Data's statuses and its buttons in their headings, set at the
    // open; Offline Mode switched with General not made, shown when it is.
    forgetAtStation();
    runItem("Settings...");
    w = settingsWindow();
    runItem("Offline Mode");
    bool dataUnmade = madePages().find("data") == std::string::npos, prefsUnmade = madePages().find("general") == std::string::npos;
    showSettingsPage(@"data");
    NSView *country = viewWithIdentifier(w.contentView, @"settings.country");
    NSString *countryStatus = @"";
    NSMutableArray *labels = [NSMutableArray array];
    collect(country, NSTextField.class, labels);
    for (NSTextField *f in labels)
        if (!f.editable && f.stringValue.length > 20 && f.hidden == NO && ![f.stringValue hasPrefix:@"Works out"]) countryStatus = f.stringValue;
    NSView *update = viewWithIdentifier(country, @"settings.country.update");
    bool inHeading = update && [update.superview isKindOfClass:NSStackView.class] &&
                     update.superview == ((NSStackView *)country).arrangedSubviews.firstObject;
    showSettingsPage(@"general");
    NSSwitch *offline = (NSSwitch *)viewWithIdentifier(w.contentView, @"settings.offline.switch") ?: toggleBeside(w.contentView, @"Offline Mode");
    bool offlineShown = offline.state == NSControlStateValueOn;
    runItem("Offline Mode");
    CHECK(dataUnmade && prefsUnmade && countryStatus.length && inHeading && offlineShown,
          "A page made after its statuses were set shows them: Data's country status '%s' and Update in its heading (%d); Offline Mode, "
          "switched before General was made, on there (%d)",
          countryStatus.UTF8String, inHeading, offlineShown);

    // Search makes no page: a query listed with Station alone made; the result chosen makes its page.
    NSSearchField *search = (NSSearchField *)viewWithIdentifier(w.contentView.superview, @"settings.search");
    forgetAtStation();
    runItem("Settings...");
    w = settingsWindow();
    search = (NSSearchField *)viewWithIdentifier(w.contentView.superview, @"settings.search");
    search.stringValue = @"Grey line";
    [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:search];
    std::string listed = madePages();
    [search sendAction:search.action to:search.target];
    CHECK(listed == "station" && madePages() == "station,map-display" && [settingsPageShown() isEqualToString:@"map-display"],
          "Search lists its results with no page made (%s); the one chosen makes its page (%s)", listed.c_str(), madePages().c_str());
    search.stringValue = @"";
    [search sendAction:search.action to:search.target];

    // Each deep link as the first thing Settings does: its page made and shown, the keyboard where the table says.
    struct Link {
        NSString *link;
        const char *page, *keyboard;
    };
    const Link links[] = {
        {@"settings:-1", "station", "NSTextField settings.station.call"},
        {@"welcome", "station", "NSTextField settings.station.call"},
        {@"settings:-3", "data", "NSButton settings.country.update"},
        {@"settings:-4", "spot-sources", "ADIFSettingsGroup settings.spots"},  // its group (an NSStackView, sectionGroup's)
        {@"settings:-5", "applications", "ADIFSettingsGroup settings.applications"},
        {@"settings:-6", "sync", "ADIFSettingsGroup settings.sync"},
        {@"settings:-7", "map-display", "NSPopUpButton settings.mapdisplay.palette"},
        {@"settings:3", "accounts", "NSSecureTextField account.secret"},
        {@"account:qrz-xml", "accounts", "NSTextField account.user"},
        {@"profiles:", "station", "NSWindow"},
        {@"facts:Portable", "station", "NSTextField profile.fact.NAME"},
        {@"setting:settings.mapdetail", "data", "NSWindow"},
    };
    std::string wrong;
    for (const Link &l : links) {
        forgetAtStation();
        openLink(l.link);
        w = settingsWindow();
        std::string made = madePages(), shown = settingsPageShown().UTF8String ?: "", keyboard = keyboardIn(w);
        if (shown != l.page || made.find(l.page) == std::string::npos || keyboard.rfind(l.keyboard, 0) != 0 || !w.visible)
            wrong += std::string(" ") + l.link.UTF8String + " (shown " + shown + ", made " + made + ", keyboard " + keyboard + ")";
    }
    CHECK(wrong.empty(), "Each deep link as the first thing Settings does: its page made and shown, the keyboard where base42 put it (wrong:%s)",
          wrong.empty() ? " none" : wrong.c_str());

    // Spot Configuration and Your Station as panels before Settings has opened: their sections made, Settings not shown.
    // (Its own window here; in the console, a frame of it, where only what it holds is compared.)
    auto shownIn = [](NSString *controls) -> NSWindow * {
        for (NSWindow *x in NSApp.windows)
            if (x.visible && viewWithIdentifier(x.contentView, controls)) return x;
        return nil;
    };
    forgetAtStation();
    openLink(@"spotSources");
    NSWindow *spots = shownIn(@"settings.spots.panel");
    bool spotsOk = spots && madePages() == "spot-sources" && !settingsWindow().visible &&
                   (![spots.identifier isEqualToString:@"settings.panel.spotsources"] || keyboardIn(spots).rfind("ADIFHostWindow", 0) == 0);
    std::string spotsMade = madePages();
    forgetAtStation();
    openLink(@"station");
    NSWindow *station = shownIn(@"settings.station.panel");
    bool stationOk = station && madePages() == "station" && !settingsWindow().visible &&
                     (![station.identifier isEqualToString:@"settings.panel.station"] || keyboardIn(station) == "NSTextField settings.station.call");
    CHECK(spotsOk && stationOk, "Spot Configuration and Your Station open as panels before Settings has: their sections there, the keyboard where "
          "base42 put it, their pages alone made (%s; %s), Settings not shown", spotsMade.c_str(), madePages().c_str());
    {  // Settings opened while Your Station's panel holds its section: the page the panel made is the page shown, not left hidden.
        openLink(@"settings:-1");
        NSView *page = viewWithIdentifier(settingsWindow().contentView, @"settings.page.station");
        CHECK(page && !page.hidden && [settingsPageShown() isEqualToString:@"station"] && [settingsPageChosen() isEqualToString:@"station"],
              "Settings opened after Your Station's panel made its page: that page shown (%s), chosen (%s)",
              settingsPageShown().UTF8String ?: "none", settingsPageChosen().UTF8String ?: "none");
    }
    {  // Station & Profiles: one page, Your Station (the default station) above Station Profiles, their Add in its heading; with Your
       // Station in its panel, the page keeps the profiles. The first run's welcome lands there, Your Station's callsign with the
       // keyboard; Station Profiles' link at the profiles' group, its heading in view, the keyboard in no field above it.
        openLink(@"closePanels");
        pump(0.2);
        forgetAtStation();
        openLink(@"settings:-1");
        openLink(@"station");  // Your Station in its panel, Settings showing its page
        w = settingsWindow();
        NSView *page = viewWithIdentifier(w.contentView, @"settings.page.station");
        NSView *kept = viewWithIdentifier(page, @"settings.profiles");
        bool panelKept = viewWithIdentifier(page, @"settings.station.away") && !viewWithIdentifier(page, @"settings.station.call") && kept &&
                         !kept.hiddenOrHasHiddenAncestor;
        openLink(@"closePanels");
        pump(0.2);
        forgetAtStation();
        openLink(@"welcome");
        w = settingsWindow();
        [w.contentView layoutSubtreeIfNeeded];
        page = viewWithIdentifier(w.contentView, @"settings.page.station");
        NSStackView *yours = (NSStackView *)viewWithIdentifier(page, @"settings.station"),
                             *theirs = (NSStackView *)viewWithIdentifier(page, @"settings.profiles");
        NSRect above = [yours convertRect:yours.bounds toView:nil], below = [theirs convertRect:theirs.bounds toView:nil];
        bool onePage = [settingsPageShown() isEqualToString:@"station"] && yours && theirs && NSMinY(above) >= NSMaxY(below) - 0.5 &&
                       viewWithIdentifier(theirs.arrangedSubviews.firstObject, @"settings.profiles.add") != nil;
        std::string welcomed = keyboardIn(w);
        bool welcome = !viewWithIdentifier(page, @"settings.welcome").hidden && welcomed == "NSTextField settings.station.call";
        forgetAtStation();
        openLink(@"profiles:");
        w = settingsWindow();
        [w.contentView layoutSubtreeIfNeeded];
        theirs = (NSStackView *)viewWithIdentifier(viewWithIdentifier(w.contentView, @"settings.page.station"), @"settings.profiles");
        NSView *heading = theirs.arrangedSubviews.firstObject;
        NSClipView *clip = theirs.enclosingScrollView.contentView;
        std::string linked = keyboardIn(w);
        bool inView = [settingsPageShown() isEqualToString:@"station"] && heading && clip &&
                      NSContainsRect([clip convertRect:clip.bounds toView:nil], [heading convertRect:heading.bounds toView:nil]);
        CHECK(onePage && panelKept && welcome && inView && linked.rfind("NSWindow", 0) == 0,
              "Station & Profiles: one page, Your Station above Station Profiles with Add in its heading (%d), the profiles kept while Your "
              "Station is in its panel (%d); the first run's welcome there, the keyboard %s; Station Profiles' link at the profiles, their "
              "heading in view (%d), the keyboard %s",
              onePage, panelKept, welcomed.c_str(), inView, linked.c_str());
    }
    forgetAtStation();
}

// The accounts' and TQSL's statuses off the main thread: no Keychain query and no read of TQSL's certificates on the main thread while
// Settings opens or refreshes; the pills say Checking... until the status snapshot comes, then each account's status; the
// certificates read once an open, however many profiles; a Keychain refusing, TQSL missing and an unreadable accounts file each
// settled, nothing left checking.
void statuses() {
    // Three profiles at least, and TQSL's certificates, for the profile cards.
    {
        NSString *file = [tmp stringByAppendingPathComponent:@"ADIFLint-profiles.adi"];
        std::vector<adif::StationProfile> list = adif::parseProfiles(fileText(file.UTF8String));
        for (const char *name : {"H12 One", "H12 Two", "H12 Three"}) {
            adif::StationProfile p;
            p.name = name;
            p.set("STATION_CALLSIGN", "KW9D");
            p.tqslCall = "W9CLB", p.tqslSerial = "4242";
            if (list.size() < 3) list.push_back(p);
        }
        std::string text = adif::profilesText(list, "harness", "20261122 120000");
        [@(text.c_str()) writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:nil];
        using namespace tqslfixture;
        if (![NSFileManager.defaultManager fileExistsAtPath:[tqslDir stringByAppendingPathComponent:@"certs/user"]]) {
            Key club = makeKey();
            [NSFileManager.defaultManager createDirectoryAtPath:[tqslDir stringByAppendingPathComponent:@"certs"] withIntermediateDirectories:YES
                                                     attributes:nil error:nil];
            std::string user = pem("CERTIFICATE", certificate(club, "W9CLB", 4242, "2015-01-01", "", 291));
            [[NSData dataWithBytes:user.data() length:user.size()] writeToFile:[tqslDir stringByAppendingPathComponent:@"certs/user"] atomically:YES];
        }
    }
    listenToSignposts(true);
    // A first open in the session: the cards drawn at once, their pills Checking...; nothing read on the main thread.
    forgetSettings(true);
    uint64_t t0 = mach_absolute_time();
    openLink(@"account:qrz-xml");
    uint64_t t1 = mach_absolute_time();
    NSWindow *w = settingsWindow();
    NSString *first = pillOf(@"settings.account.qrz-xml");
    std::string reads = mainThreadReads(t0, t1);
    bool in = waitUntil([] { return stillChecking() == 0; });
    uint64_t t2 = mach_absolute_time();
    CHECK([first isEqualToString:@"Checking…"] && in && [pillOf(@"settings.account.qrz-xml") isEqualToString:@"Saved"] && reads.empty(),
          "A first open: QRZ.com's card at once, its pill '%s' until the statuses come, then '%s'; no Keychain query or certificate read on "
          "the main thread (%s)",
          first.UTF8String, pillOf(@"settings.account.qrz-xml").UTF8String, reads.empty() ? "none" : reads.c_str());
    // Profiles: the certificates read once for the open, off the main thread, whatever the number of profiles.
    showSettingsPage(@"station");
    waitUntil([] { return stillChecking() == 0; });
    pump(0.2);
    uint64_t t3 = mach_absolute_time();
    NSUInteger cards = 0;
    NSMutableArray *all = [NSMutableArray array];
    collect(w.contentView, NSView.class, all);
    for (NSView *v in all) cards += [v.identifier hasPrefix:@"settings.profile."];
    int onQueue = count("certificates", false, t0, t3), onMain = count("certificates", true, t0, t3);
    reads = mainThreadReads(t0, t3);
    CHECK(cards >= 3 && onQueue >= 1 && onMain == 0 && reads.empty(), "TQSL's certificates read off the main thread (%d), never on it (%d), for %lu "
          "profiles; nothing read on the main thread while Profiles was made and filled (%s)", onQueue, onMain, (unsigned long)cards,
          reads.empty() ? "none" : reads.c_str());
    // A later open (the snapshot kept): the pills at once as they were, then the new snapshot, once for the open.
    doneWithSettings();
    listenToSignposts(true);
    t0 = mach_absolute_time();
    runItem("Settings...");
    showSettingsPage(@"accounts");
    NSString *again = pillOf(@"settings.account.qrz-xml");
    reads = mainThreadReads(t0, mach_absolute_time());
    waitUntil([] { return stillChecking() == 0; });
    pump(0.3);
    int certs = count("certificates", false, t0, mach_absolute_time());
    CHECK([again isEqualToString:@"Saved"] && reads.empty() && certs == 1,
          "Opened again: the last statuses at once ('%s'), nothing read on the main thread (%s), the certificates read once for the open (%d)",
          again.UTF8String, reads.empty() ? "none" : reads.c_str(), certs);
    // Off: its pill says so once the statuses are in.
    NSView *hamqth = viewWithIdentifier(w.contentView, @"settings.account.hamqth");
    NSSwitch *toggle = (NSSwitch *)viewWithIdentifier(hamqth, @"account.switch");
    [toggle performClick:nil];
    pump(0.1);
    forgetSettings(true);
    openLink(@"account:hamqth");
    waitUntil([] { return stillChecking() == 0; });
    NSString *off = pillOf(@"settings.account.hamqth");
    toggle = (NSSwitch *)viewWithIdentifier(viewWithIdentifier(settingsWindow().contentView, @"settings.account.hamqth"), @"account.switch");
    [toggle performClick:nil];
    pump(0.1);
    CHECK([off isEqualToString:@"Off"], "An account switched off: its pill 'Off' once the statuses are in (%s)", off.UTF8String);
    (void)t2;

    // A Keychain that refuses (locked, its unlock cancelled): no account found, and nothing left checking.
    setenv("ADIFLINT_TEST_KEYCHAIN_REFUSES", "1", 1);
    forgetSettings(true);
    runItem("Settings...");
    showSettingsPage(@"accounts");
    w = settingsWindow();
    bool settled = waitUntil([] { return stillChecking() == 0; });
    NSTextField *none = (NSTextField *)viewWithIdentifier(w.contentView, @"settings.accounts.none");
    NSView *list = viewWithIdentifier(w.contentView, @"settings.accounts.list");
    bool refusedOk = settled && !none.hidden && [none.stringValue isEqualToString:@"No accounts are set up. Choose Add to set one up."] &&
                     ((NSStackView *)list).arrangedSubviews.count == 0;
    unsetenv("ADIFLINT_TEST_KEYCHAIN_REFUSES");
    // TQSL not installed (no certificates): each profile's popup without them, Refresh List in it, nothing left checking.
    NSString *certs1 = [tqslDir stringByAppendingPathComponent:@"certs"], *away = [tqslDir stringByAppendingPathComponent:@"certs-h12"];
    [NSFileManager.defaultManager moveItemAtPath:certs1 toPath:away error:nil];
    forgetSettings(true);
    runItem("Settings...");
    showSettingsPage(@"station");
    w = settingsWindow();
    bool noTqsl = waitUntil([] { return stillChecking() == 0; });
    NSPopUpButton *popup = (NSPopUpButton *)viewWithIdentifier(w.contentView, @"profile.certificate");
    noTqsl &= [popup.itemTitles containsObject:@"Refresh List"] && ![popup.itemTitles containsObject:@"W9CLB (serial 4242)"];
    [NSFileManager.defaultManager moveItemAtPath:away toPath:certs1 error:nil];
    // An accounts file that can't be read: its problem said, the accounts from the Keychain, nothing left checking.
    NSString *accounts = [tmp stringByAppendingPathComponent:@"ADIFLint-integrations.json"];
    NSData *kept = [NSData dataWithContentsOfFile:accounts];
    [@"{ not json" writeToFile:accounts atomically:YES encoding:NSUTF8StringEncoding error:nil];
    forgetSettings(true);
    runItem("Settings...");
    showSettingsPage(@"accounts");
    w = settingsWindow();
    bool unreadable = waitUntil([] { return stillChecking() == 0; });
    NSTextField *problem = (NSTextField *)viewWithIdentifier(w.contentView, @"settings.accounts.problem");
    unreadable &= !problem.hidden && [problem.stringValue hasPrefix:@"ADIFLint-integrations.json could not be read"] &&
                  [pillOf(@"settings.account.qrz-xml") isEqualToString:@"Saved"];
    [kept writeToFile:accounts atomically:YES];
    CHECK(refusedOk && noTqsl && unreadable, "The statuses' errors end as base42's, never checking: a Keychain that refuses, no account (%d); TQSL "
          "missing, its certificates' popup without them (%d); an unreadable accounts file, its problem said and the accounts shown (%d)",
          refusedOk, noTqsl, unreadable);
    listenToSignposts(false);
    forgetSettings(false);
    doneWithSettings();
}

#pragma mark - Reference Data: a row for each dataset

namespace {

// A dataset's row on Reference Data as a person reads it (the plan's section 5): its name and the purpose under it, the i beside
// the name, its pill (its text and colour), the one action shown in it, and its status under it.
struct DataRow {
    NSStackView *row = nil;
    NSTextField *name = nil, *purpose = nil, *pill = nil, *status = nil;
    NSButton *action = nil;  // the action shown (none while a download that can't be stopped runs)
    bool info = false;
    bool flag(NSString *key) const { return pill && [[pill valueForKey:key] boolValue]; }
    // The pill's colour: red (failed), busy (the accent: a download runs), green (installed), plain (not installed).
    std::string tint() const { return flag(@"failed") ? "red" : flag(@"busy") ? "busy" : flag(@"positive") ? "green" : "plain"; }
    bool busy() const { return [pill.stringValue isEqualToString:@"Downloading"]; }
    // "Downloading (busy), no action"; "Installed (green), Update"
    std::string said() const {
        return std::string(pill.stringValue.UTF8String ?: "no pill") + " (" + tint() + "), " +
               (action ? action.title.UTF8String : "no action");
    }
    // Its status under it in red, as its pill when that says Failed.
    bool statusRed() const { return status && !status.hidden && [status.textColor isEqual:NSColor.systemRedColor]; }
};

DataRow dataRow(NSWindow *w, NSString *ident) {
    DataRow r;
    NSStackView *block = (NSStackView *)viewWithIdentifier(w.contentView, ident);
    if (![block isKindOfClass:NSStackView.class] || block.arrangedSubviews.count < 1) return r;
    r.row = (NSStackView *)block.arrangedSubviews.firstObject;
    if (![r.row isKindOfClass:NSStackView.class]) return DataRow();
    NSMutableArray *texts = [NSMutableArray array];
    collect(r.row.arrangedSubviews.firstObject, NSTextField.class, texts);
    r.name = texts.count > 0 ? texts[0] : nil;
    r.purpose = texts.count > 1 ? texts[1] : nil;
    r.info = infoButtonIn(r.row.arrangedSubviews.firstObject) != nil;
    for (NSView *v in r.row.arrangedSubviews) {
        if ([v isKindOfClass:NSClassFromString(@"ADIFStatusPill")]) r.pill = (NSTextField *)v;
        else if ([v isKindOfClass:NSButton.class] && !v.hidden) r.action = (NSButton *)v;
    }
    NSStackView *under = block.arrangedSubviews.count > 1 ? (NSStackView *)block.arrangedSubviews[1] : nil;
    for (NSView *v in [under isKindOfClass:NSStackView.class] ? under.arrangedSubviews : @[])
        if (!r.status && [v isKindOfClass:NSTextField.class]) r.status = (NSTextField *)v;
    return r;
}

// A click as a person makes one, its action sent before any answer can come (no run of the run loop between).
void press(NSButton *b) {
    if (b.enabled && !b.hiddenOrHasHiddenAncestor) [b sendAction:b.action to:b.target];
}

}  // namespace

void referenceData() {
    // Reference Data before any download of the run but the country file's: its three groups and their rows, each row alike.
    run("Settings...");
    NSWindow *w = settingsWindow();
    showSettingsPage(@"data");
    [w.contentView layoutSubtreeIfNeeded];
    NSArray<NSString *> *rows = @[ @"settings.country", @"settings.lotwusers", @"settings.iota", @"settings.pota", @"settings.outlines",
                                  @"settings.mapregions" ];
    std::string groups;
    for (NSString *g in @[ @"settings.lookups", @"settings.parks", @"settings.mapdetail" ]) {
        NSStackView *group = (NSStackView *)viewWithIdentifier(w.contentView, g);
        NSString *heading = @"?";
        for (NSView *v in ((NSStackView *)group.arrangedSubviews.firstObject).arrangedSubviews)
            if ([v isKindOfClass:NSTextField.class] && ((NSTextField *)v).stringValue.length &&
                ![v isKindOfClass:NSClassFromString(@"ADIFStatusPill")])
                heading = ((NSTextField *)v).stringValue;
        groups += std::string(groups.empty() ? "" : "; ") + heading.UTF8String + ":";
        for (NSString *r in rows)
            if (viewWithIdentifier(group, r)) groups += std::string(" ") + [r substringFromIndex:9].UTF8String;
        if (viewWithIdentifier(group, @"settings.outlines.switch")) groups += " (the outlines' switch)";
    }
    CHECK(groups == "Lookups: country lotwusers iota; Parks: pota outlines (the outlines' switch); Map detail: mapregions",
          "Reference Data's three groups, each a card of rows: %s", groups.c_str());
    // Each row as the plan's section 5 has it: a 13-point medium name (no colon) with an i, a 12-point secondary purpose under it, the
    // pill and the action at the trailing edge.
    std::string off, seen;
    for (NSString *ident in rows) {
        DataRow r = dataRow(w, ident);
        NSDictionary *traits = [r.name.font.fontDescriptor objectForKey:NSFontTraitsAttribute];
        bool medium = std::fabs([traits[NSFontWeightTrait] doubleValue] - NSFontWeightMedium) < 0.05;
        bool named = r.name && std::fabs(r.name.font.pointSize - 13) < 0.1 && medium && ![r.name.stringValue hasSuffix:@":"] && r.info;
        bool purposed = r.purpose.stringValue.length && std::fabs(r.purpose.font.pointSize - 12) < 0.1 &&
                        [r.purpose.textColor isEqual:NSColor.secondaryLabelColor];
        NSView *last = r.action ?: r.pill;
        bool trailing = r.pill && std::fabs(NSMaxX(last.frame) - NSWidth(r.row.bounds)) < 1.5 &&
                        NSMinX(r.pill.frame) > NSMaxX([r.name convertRect:r.name.bounds toView:r.row]);
        if (!named || !purposed || !trailing)
            off += std::string(" ") + [ident substringFromIndex:9].UTF8String + (named ? "" : " (its name)") + (purposed ? "" : " (its purpose)") +
                   (trailing ? "" : " (its pill and action)");
        seen += std::string(seen.empty() ? "" : "; ") + (r.name.stringValue.UTF8String ?: "?") + ": " + r.said();
    }
    CHECK(off.empty(), "Reference Data's rows alike: a 13-point medium name with an i, a 12-point secondary purpose, the pill and the action "
          "trailing (not:%s)", off.empty() ? " none" : off.c_str());
    CHECK(seen == "Country data: Installed (green), Update; LoTW users: Not installed (plain), Download; IOTA groups: Not installed (plain), "
                  "Download; POTA parks: Not installed (plain), Download; Park outlines: Not installed (plain), Manage…; Offline map regions: "
                  "Not installed (plain), Manage…",
          "Reference Data's rows before their downloads: %s", seen.c_str());
    DataRow outlines = dataRow(w, @"settings.outlines");
    CHECK([outlines.status.stringValue isEqualToString:@"Download POTA's park list first."] && !outlines.statusRed(),
          "Park outlines, before POTA's park list: its status says to download the list first (%s)", outlines.status.stringValue.UTF8String);
    {  // Manage...: a dataset's parts (the outlines' location and cards, the regions' choices and cards) hidden under its row until it is
       // pressed, then shown, the button pressed and said expanded; pressed again, hidden. A search result and a deep link to a control
       // among them show them too.
        std::string said;
        bool all = true;
        for (NSArray<NSString *> *d in @[ @[ @"settings.outlines", @"settings.outlines.manage", @"settings.outlines.parts",
                                            @"settings.outlines.location" ],
                                          @[ @"settings.mapregions", @"settings.mapregions.manage", @"settings.mapdetail.parts",
                                            @"settings.mapdetail.region" ] ]) {
            NSButton *manage = (NSButton *)viewWithIdentifier(w.contentView, d[1]);
            NSView *parts = viewWithIdentifier(w.contentView, d[2]), *control = viewWithIdentifier(w.contentView, d[3]);
            bool closed = parts.hidden && manage.state == NSControlStateValueOff && !manage.accessibilityExpanded;
            [manage performClick:nil];
            [w.contentView layoutSubtreeIfNeeded];
            bool open = !parts.hidden && !control.hiddenOrHasHiddenAncestor && manage.state == NSControlStateValueOn &&
                        manage.accessibilityExpanded &&
                        [dataRow(w, d[0]).action isEqual:manage];
            [manage performClick:nil];
            bool closedAgain = parts.hidden && manage.state == NSControlStateValueOff;
            all &= closed && open && closedAgain;
            said += std::string(" ") + [d[0] substringFromIndex:9].UTF8String + (closed ? " hidden" : " shown") +
                    (open ? ", Manage... shows them" : ", not shown") +
                    (closedAgain ? ", and hides them" : ", not hidden again") + ";";
        }
        NSSearchField *search = (NSSearchField *)viewWithIdentifier(w.contentView.superview, @"settings.search");
        search.stringValue = @"Check Size";
        [search sendAction:search.action to:search.target];
        [w.contentView layoutSubtreeIfNeeded];
        bool searched = !viewWithIdentifier(w.contentView, @"settings.mapdetail.parts").hidden &&
                        w.firstResponder == viewWithIdentifier(w.contentView, @"settings.mapdetail.check");
        search.stringValue = @"";
        [search sendAction:search.action to:search.target];
        [(NSButton *)viewWithIdentifier(w.contentView, @"settings.mapregions.manage") performClick:nil];
        openLink(@"setting:settings.outlines.location");
        [w.contentView layoutSubtreeIfNeeded];
        // (the location's field is off until POTA's park list is in, as here: so in view, the keyboard not in it)
        NSView *where = viewWithIdentifier(w.contentView, @"settings.outlines.location");
        NSClipView *clip = where.enclosingScrollView.contentView;
        bool linked = !viewWithIdentifier(w.contentView, @"settings.outlines.parts").hidden && clip &&
                      NSContainsRect([clip convertRect:clip.bounds toView:nil], [where convertRect:where.bounds toView:nil]);
        [(NSButton *)viewWithIdentifier(w.contentView, @"settings.outlines.manage") performClick:nil];
        CHECK(all && searched && linked, "Manage...:%s search's Check Size shows the regions' parts, the keyboard on it (%d); the link to the "
              "outlines' location shows theirs, the field in view (%d)", said.c_str(), searched, linked);
    }
    closeSettings();
}

void downloads() {
    // Each dataset in each state the fixtures give, by its row's action as a person uses it (never the network): present, busy, failed
    // (Offline Mode's refusal, the reason under the row) and present again; the parts' downloads, Stop and Remove; and a download under
    // way when the window closes, its result shown when it opens again. The run's activity (setUp) keeps it out of App Nap: napped, the
    // run loop wakes too seldom for Map Detail's check (a dozen answers through it) to end within its wait.
    run("Settings...");
    NSWindow *w = settingsWindow();
    openSettingsGroup(w, @"settings.lookups");
    auto settle = [&](NSString *ident) { waitUntil([&] { return !dataRow(w, ident).busy(); }, 40); };
    std::string said;
    for (NSString *ident in @[ @"settings.country", @"settings.lotwusers", @"settings.iota", @"settings.pota" ]) {
        DataRow r = dataRow(w, ident);
        if ([r.action.title isEqualToString:@"Download"]) {  // alone, the Settings surface downloads none before
            press(r.action);
            settle(ident);
        }
        std::string present = dataRow(w, ident).said();
        press(dataRow(w, ident).action);
        DataRow busy = dataRow(w, ident);
        std::string during = busy.said() + (busy.statusRed() ? ", in red" : "");
        settle(ident);
        std::string updated = dataRow(w, ident).said();
        runItem("Offline Mode");
        press(dataRow(w, ident).action);
        settle(ident);
        DataRow refused = dataRow(w, ident);
        std::string failed = refused.said() + (refused.statusRed() && [refused.status.stringValue containsString:@"Offline mode is on"]
                                               ? ", its reason under it in red"
                                               : ", no reason");
        runItem("Offline Mode");
        press(dataRow(w, ident).action);
        settle(ident);
        said += std::string(said.empty() ? "" : "; ") + [ident substringFromIndex:9].UTF8String + ": " + present + " | " + during + " | " + updated +
                " | " + failed + " | " + dataRow(w, ident).said();
    }
    CHECK(said == "country: Installed (green), Update | Downloading (busy), no action | Installed (green), Update | Failed (red), Update, its reason under it "
                  "in red | Installed (green), Update; lotwusers: Installed (green), Update | Downloading (busy), no action | Installed (green), Update | "
                  "Failed (red), Update, its reason under it in red | Installed (green), Update; iota: Installed (green), Update | Downloading (busy), no "
                  "action | Installed (green), Update | Failed (red), Update, its reason under it in red | Installed (green), Update; pota: Installed "
                  "(green), Update | Downloading (busy), no action | Installed (green), Update | Failed (red), Update, its reason under it in red | "
                  "Installed (green), Update",
          "Each dataset of one file by its row's action: present, then Update (busy at once, no action: it can't be stopped), present, refused "
          "offline (Failed), present again: %s", said.c_str());

    {  // Park outlines: a location downloaded (busy, then a location), refused offline (Failed, the reason kept under the row), removed.
        openSettingsGroup(w, @"settings.outlines");
        NSString *outDir = [tmp stringByAppendingPathComponent:@"outline-fixtures-rows"];
        [[NSFileManager defaultManager] createDirectoryAtPath:[outDir stringByAppendingPathComponent:@"outlines"] withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:nil];
        [@"{\"version\":0.6,\"elements\":[{\"type\":\"way\",\"id\":1,\"geometry\":[{\"lat\":41.03,\"lon\":-74.63},{\"lat\":41.03,\"lon\":-74.57},"
         @"{\"lat\":41.08,\"lon\":-74.57},{\"lat\":41.03,\"lon\":-74.63}],\"tags\":{\"communication:amateur_radio:pota\":\"US-2001\"}}]}"
            writeToFile:[outDir stringByAppendingPathComponent:@"outlines/interpreter"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
        [@"{\"features\":[]}" writeToFile:[outDir stringByAppendingPathComponent:@"outlines/query"] atomically:YES encoding:NSUTF8StringEncoding
                                    error:nil];
        std::string fixtures = getenv("ADIFLINT_FAKE_LOOKUP_DIR") ?: "";
        setenv("ADIFLINT_FAKE_LOOKUP_DIR", outDir.UTF8String, 1);
        NSComboBox *where = (NSComboBox *)viewWithIdentifier(w.contentView, @"settings.outlines.location");
        NSButton *download = (NSButton *)viewWithIdentifier(w.contentView, @"settings.outlines.download");
        where.stringValue = @"US-NJ";
        [where sendAction:where.action to:where.target];
        std::string before = dataRow(w, @"settings.outlines").said();
        press(download);
        std::string during = dataRow(w, @"settings.outlines").said();
        settle(@"settings.outlines");
        std::string after = dataRow(w, @"settings.outlines").said();
        bool card = viewWithIdentifier(w.contentView, @"settings.outlines.card") != nil;
        setenv("ADIFLINT_FAKE_LOOKUP_DIR", fixtures.c_str(), 1);
        runItem("Offline Mode");
        press(download);
        DataRow refused = dataRow(w, @"settings.outlines");
        std::string failed = refused.said() + (refused.statusRed() && [refused.status.stringValue containsString:@"Offline mode is on"]
                                               ? ", its reason under it in red"
                                               : ", no reason");
        runItem("Offline Mode");
        press((NSButton *)viewWithIdentifier(w.contentView, @"settings.outlines.remove"));
        DataRow removed = dataRow(w, @"settings.outlines");
        CHECK(card && ![[NSFileManager defaultManager] fileExistsAtPath:[tmp stringByAppendingPathComponent:@"parks/US-NJ.outlines"]],
              "Park outlines by its row: %s | %s | %s (a card %d) | %s | removed: %s", before.c_str(), during.c_str(), after.c_str(), card,
              failed.c_str(), removed.said().c_str());
    }
    {  // Map Detail's regions: checked (busy, Stop its action), downloaded (busy, then a region), refused offline (Failed), stopped,
       // removed.
        openSettingsGroup(w, @"settings.mapdetail");
        NSPopUpButton *region = (NSPopUpButton *)viewWithIdentifier(w.contentView, @"settings.mapdetail.region");
        NSSegmentedControl *level = (NSSegmentedControl *)viewWithIdentifier(w.contentView, @"settings.mapdetail.level");
        NSTextField *status = (NSTextField *)viewWithIdentifier(w.contentView, @"settings.mapdetail.status");
        NSButton *check = (NSButton *)viewWithIdentifier(w.contentView, @"settings.mapdetail.check");
        NSButton *download = (NSButton *)viewWithIdentifier(w.contentView, @"settings.mapdetail.download");
        auto says = [&](NSString *text) { return waitUntil([&] { return [status.stringValue containsString:text]; }, 40); };
        [region selectItemAtIndex:[region indexOfItemWithRepresentedObject:@"state:WI"]];
        level.selectedSegment = 2;
        [level sendAction:level.action to:level.target];
        std::string before = dataRow(w, @"settings.mapregions").said();
        // The region's and the detail's rows dimmed while a check or a download runs, saying which once, under the card (Settings' rule:
        // a reason two rows share), neither row's note repeating it.
        NSView *parts = viewWithIdentifier(w.contentView, @"settings.mapdetail.parts");
        NSTextField *under = (NSTextField *)viewWithIdentifier(w.contentView, @"settings.mapdetail.reason");
        auto dimming = [&]() {
            std::string dimmed, off = dimmedUnlike(parts, &dimmed);
            NSString *note = settingRowNote(settingRowOf(region)).stringValue;
            if (note.length && [note isEqualToString:settingRowNote(settingRowOf(level)).stringValue]) off += " (both notes say it)";
            return (dimmed.empty() ? std::string(" none")
                                   : dimmed + ", under the card '" + (under.hidden ? "" : under.stringValue.UTF8String ?: "") + "'") +
                   (off.empty() ? "" : " (not:" + off + ")");
        };
        press(check);
        std::string checking = dataRow(w, @"settings.mapregions").said(), dimChecking = dimming();
        bool checked = says(@"Press Download");
        std::string ready = dataRow(w, @"settings.mapregions").said(), dimReady = dimming();
        press(download);
        std::string during = dataRow(w, @"settings.mapregions").said(), dimDuring = dimming();
        bool downloaded = says(@"Downloaded Wisconsin");
        std::string dimAfter = dimming();
        CHECK(dimChecking == " mapdetail.region mapdetail.level, under the card 'Checking…'" &&
                  dimDuring == " mapdetail.region mapdetail.level, under the card 'Downloading'" &&
                  dimReady == " none" && dimAfter == " none",
              "Map Detail's Region and Detail dimmed while its work runs, saying which: checking:%s; checked:%s; downloading:%s; downloaded:%s",
              dimChecking.c_str(), dimReady.c_str(), dimDuring.c_str(), dimAfter.c_str());
        std::string after = dataRow(w, @"settings.mapregions").said();
        runItem("Offline Mode");
        press(check);
        says(@"Offline mode is on");
        DataRow refused = dataRow(w, @"settings.mapregions");
        std::string failed = refused.said() + (refused.statusRed() ? ", its reason under it in red" : ", no reason");
        runItem("Offline Mode");
        press(check);
        press(dataRow(w, @"settings.mapregions").action);  // Stop, while it checks
        std::string stopped = dataRow(w, @"settings.mapregions").said() + " '" + (status.stringValue.UTF8String ?: "") + "'";
        press(findButton(viewWithIdentifier(w.contentView, @"settings.mapdetail.regions"), @"Remove"));
        bool removed = says(@"Removed.");
        CHECK(checked && downloaded && removed,
              "Map Detail's regions by its row: %s | checking: %s | %s | downloading: %s | %s | %s | stopped: %s | removed: %s", before.c_str(),
              checking.c_str(), ready.c_str(), during.c_str(), after.c_str(), failed.c_str(), stopped.c_str(),
              dataRow(w, @"settings.mapregions").said().c_str());
    }
    {  // R7: a download under way when the window closes, its result shown when the window opens again (the page lives on with it);
       // one still under way, shown under way; and a region removed while the window is closed, gone when it opens.
        press(dataRow(w, @"settings.lotwusers").action);
        doneWithSettings();
        std::string closedDuring = dataRow(w, @"settings.lotwusers").said();
        settle(@"settings.lotwusers");
        run("Settings...");
        DataRow lotw = dataRow(w, @"settings.lotwusers");
        std::string reopened = lotw.said() + (lotw.status.hidden || [lotw.status.stringValue hasPrefix:@"Downloading"] ? ", its status not in" : "");
        NSTextField *status = (NSTextField *)viewWithIdentifier(w.contentView, @"settings.mapdetail.status");
        press((NSButton *)viewWithIdentifier(w.contentView, @"settings.mapdetail.check"));
        waitUntil([&] { return [status.stringValue containsString:@"Press Download"]; }, 40);
        press((NSButton *)viewWithIdentifier(w.contentView, @"settings.mapdetail.download"));
        doneWithSettings();
        run("Settings...");
        std::string regionDuring = dataRow(w, @"settings.mapregions").said();
        doneWithSettings();
        waitUntil([&] { return [status.stringValue containsString:@"Downloaded"]; }, 40);
        run("Settings...");
        std::string regionAfter = dataRow(w, @"settings.mapregions").said();
        doneWithSettings();
        for (NSString *f in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:[tmp stringByAppendingPathComponent:@"maps"] error:nil])
            if ([f hasSuffix:@".pmtiles"])
                [[NSFileManager defaultManager] removeItemAtPath:[[tmp stringByAppendingPathComponent:@"maps"] stringByAppendingPathComponent:f]
                                                           error:nil];
        [[NSNotificationCenter defaultCenter] postNotificationName:@"ADIFMapDetailChanged" object:nil];  // as Map Detail posts it
        run("Settings...");
        std::string regionGone = dataRow(w, @"settings.mapregions").said();
        CHECK(reopened == "Installed (green), Update" && regionDuring == "Downloading (busy), Stop" && regionAfter == "1 region (green), Manage…" &&
                  regionGone == "Not installed (plain), Manage…",
              "A download under way as the window closes: LoTW users %s while closed, %s when it opens again; Map Detail's region %s when "
              "opened mid-download, %s once it is in; removed while closed: %s", closedDuring.c_str(), reopened.c_str(), regionDuring.c_str(),
              regionAfter.c_str(), regionGone.c_str());
    }
    closeSettings();
}

#pragma mark - Removes

namespace {

// A section panel's document (ADIFSettingsDocument), where the section's controls go while it is open.
NSView *sectionDocument(NSWindow *pw) {
    NSMutableArray *scrolls = [NSMutableArray array];
    collect(pw.contentView, NSScrollView.class, scrolls);
    for (NSScrollView *s in scrolls)
        if ([s.documentView isKindOfClass:NSClassFromString(@"ADIFSettingsDocument")]) return s.documentView;
    return nil;
}

// The identifiers under `root` that begin with `prefix` ("settings.spots.card.node."), in no order.
NSSet<NSString *> *identifiersFrom(NSView *root, NSString *prefix) {
    NSMutableSet *out = [NSMutableSet set];
    NSMutableArray *views = [NSMutableArray array];
    collect(root, NSView.class, views);
    for (NSView *v in views)
        if ([v.identifier hasPrefix:prefix]) [out addObject:v.identifier];
    return out;
}

// The one identifier `root` has now with `prefix` that it hadn't before (nil: none, or more than one).
NSString *newIdentifier(NSView *root, NSString *prefix, NSSet<NSString *> *before) {
    NSMutableSet *now = [identifiersFrom(root, prefix) mutableCopy];
    [now minusSet:before];
    return now.count == 1 ? now.anyObject : nil;
}

// ADIFLint.ini's lines that begin with `prefix`, joined: one thing's keys, for "removed exactly it".
std::string iniLines(const std::string &prefix) {
    std::string out, all = ::ini();
    size_t at = 0;
    while (at < all.size()) {
        size_t end = all.find('\n', at);
        if (end == std::string::npos) end = all.size();
        std::string line = all.substr(at, end - at);
        if (line.rfind(prefix, 0) == 0) out += line + "\n";
        at = end + 1;
    }
    return out;
}

// The Spot Configuration panel (Spot Sources lent to a window of its own), opened from the Panels menu as a person opens it.
NSWindow *openSpotConfiguration() {
    NSMenuItem *item = nil;
    std::function<void(NSMenu *)> seek = [&](NSMenu *m) {
        for (NSMenuItem *mi in m.itemArray) {
            if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.panels.spotsources"]) item = mi;
            if (mi.submenu) seek(mi.submenu);
        }
    };
    seek(NSApp.mainMenu);
    if (item) [item.menu performActionForItemAtIndex:[item.menu indexOfItem:item]];
    waitUntil([] { return windowIdentified(@"settings.panel.spotsources").visible; }, 5);
    return windowIdentified(@"settings.panel.spotsources");
}

}  // namespace

void removes() {
    // Each Remove of something you made asks first, a sheet on the window its button is in (the base page's ask:): it names the thing and
    // says what goes with it; Cancel leaves the thing and ADIFLint.ini as they were, Remove removes exactly it, found again by what it is
    // when the answer comes. The Accounts list's is in accounts(), Remove Pipeline's in SyncActivity's capture(); here, what this run
    // adds for the purpose: a DX cluster node (and in Spot Configuration, the section lent to its panel), ClubsOTA added without its
    // account, two applications, a pipeline's log files and steps, two station profiles (Your Station's panel open for one question).
    // Nothing connects: the node is 127.0.0.1:1, Sync Activity is as earlier parts left it, and no online logbook is on.
    run("Settings...");
    NSWindow *w = settingsWindow();
    if (!w) return;
    [w makeKeyAndOrderFront:nil];

    // A DX cluster node.
    showSettingsPage(@"spot-sources");
    NSView *page = viewWithIdentifier(w.contentView, @"settings.page.spot-sources");
    NSSet *nodesBefore = identifiersFrom(page, @"settings.spots.card.node.");
    std::string idsBefore = iniValue("spotsClusterIds");
    [(NSButton *)viewWithIdentifier(page, @"settings.spots.add") performClick:nil];
    waitUntil([&] { return w.attachedSheet != nil; }, 5);
    NSWindow *addSheet = w.attachedSheet;
    [(NSButton *)viewWithIdentifier(addSheet.contentView, @"spots.add.cluster") performClick:nil];
    ((NSComboBox *)viewWithIdentifier(addSheet.contentView, @"settings.spots.add.node")).stringValue = @"127.0.0.1:1";
    ((NSTextField *)viewWithIdentifier(addSheet.contentView, @"settings.spots.add.nodename")).stringValue = @"Spare node";
    ((NSTextField *)viewWithIdentifier(addSheet.contentView, @"settings.spots.add.login")).stringValue = @"k9tst";
    ((NSButton *)viewWithIdentifier(addSheet.contentView, @"settings.spots.add.post")).state = NSControlStateValueOn;
    [(NSButton *)viewWithIdentifier(addSheet.contentView, @"settings.spots.add.save") performClick:nil];
    waitUntil([&] { return !w.attachedSheet; }, 5);
    NSString *card = newIdentifier(page, @"settings.spots.card.node.", nodesBefore);
    NSString *node = [card substringFromIndex:@"settings.spots.card.node.".length];  // "c2"
    NSString *removeId = [NSString stringWithFormat:@"settings.spots.%@.remove", node];
    {  // Moved down a place and to the top (each where it can go): the order kept anew, the node first, the one New QSO posts its spots to
       // (Used for spotting), which the question says too. A new node can show at a removed one's place in the cards' kept order
       // (spotsOrder keeps the key) while the nodes' order has it last: the moves set both.
        for (NSString *move in @[ @"Move Down", @"Move to Top" ]) {
            NSMutableArray *heads = [NSMutableArray array];
            collect(viewWithIdentifier(page, card), NSClassFromString(@"ADIFCardLiftHeader"), heads);
            NSMenu *moves = [(NSView *)heads.firstObject menuForEvent:[NSApp currentEvent]];
            NSInteger at = [moves indexOfItemWithTitle:move];
            if (at >= 0 && [moves itemAtIndex:at].enabled) [moves performActionForItemAtIndex:at];
        }
    }
    NSMutableArray *pills = [NSMutableArray array];
    collect(viewWithIdentifier(page, card), NSView.class, pills);
    bool posting = false;
    for (NSView *v in pills)
        posting |= [v.identifier hasSuffix:@"spotting"] && [[v valueForKey:@"title"] isEqual:@"Used for spotting"];
    std::string iniWas = ::ini();
    SheetQuestion kept = askedBy((NSButton *)viewWithIdentifier(page, removeId), @"Remove", @"Cancel", w);
    bool stays = viewWithIdentifier(page, card) != nil && ::ini() == iniWas;
    CHECK(card && posting && kept.ok && stays && kept.message == "Remove the node Spare node?" &&
              kept.details == "Its spots leave the Map, and its login and commands go with it. New QSO then posts your spots to the next node in "
                              "the list that takes them, if there is one.",
          "A cluster node's Remove asks first: %s; \"%s\" \"%s\" (it is Used for spotting: %d); Cancel keeps the node and the ini (%d)",
          kept.said.c_str(), kept.message.c_str(), kept.details.c_str(), posting, stays);
    {  // Lent to Spot Configuration, its controls are in the panel's window: the question is a sheet there, Settings' window untouched.
        NSWindow *pw = openSpotConfiguration();
        NSButton *lentRemove = pw ? (NSButton *)viewWithIdentifier(pw.contentView, removeId) : nil;
        SheetQuestion inPanel = askedBy(lentRemove, @"Remove", nil, pw);
        bool settingsFree = !w.attachedSheet;
        answerSheet(pw, @"Remove", @"Cancel");
        bool keptThere = viewWithIdentifier(pw.contentView, card) != nil && ::ini() == iniWas;
        SheetQuestion goneThere = askedBy((NSButton *)viewWithIdentifier(pw.contentView, removeId), @"Remove", @"Remove", pw);
        std::string ids = iniValue("spotsClusterIds"), keys = iniLines("spotsCluster." + std::string(node.UTF8String) + ".");
        bool goneExactly = !viewWithIdentifier(pw.contentView, card) && ids == idsBefore && keys.empty() &&
                           [identifiersFrom(pw.contentView, @"settings.spots.card.node.") isEqualToSet:nodesBefore];
        [pw performClose:nil];
        waitUntil([&] { return !pw.visible; }, 5);
        CHECK(pw && inPanel.ok && settingsFree && keptThere && goneThere.ok && goneExactly && inPanel.message == kept.message,
              "In Spot Configuration (Spot Sources lent to its panel) a node's Remove asks in a sheet on the panel's window (%s), Settings' "
              "free (%d); Cancel keeps it (%d), Remove removes exactly it: its card and keys gone, spotsClusterIds %s as before (%d)",
              inPanel.said.c_str(), settingsFree, keptThere, ids.c_str(), goneExactly);
    }

    // ClubsOTA, added without its account (its Remove is shown then).
    openSettingsGroup(w, @"settings.accounts");
    SettingsRow club = accountRow(w, @"settings.account.clubsota");
    openAccount(club);
    SheetQuestion account = askedBy(findButton(club.box, @"Remove"), @"Remove", @"Remove", w);
    CHECK(account.ok && account.message == "Remove the account ClubsOTA?" &&
              account.details ==
                  "Its saved sign-in is deleted from this Mac, and what ADIF Lint does with it stops: Upload, Awards, Spots, Spotting." &&
              !accountRow(w, @"settings.account.clubsota").box,
          "ClubsOTA's account removed, its pills' functions named: %s; \"%s\" \"%s\"", account.said.c_str(), account.message.c_str(),
          account.details.c_str());
    showSettingsPage(@"spot-sources");
    page = viewWithIdentifier(w.contentView, @"settings.page.spot-sources");
    // Add Spot Source offers ClubsOTA once Spot Sources knows the account is gone (it asks again after two seconds at most).
    bool offered = waitUntil([&] {
        [(NSButton *)viewWithIdentifier(page, @"settings.spots.add") performClick:nil];
        NSWindow *sheet = w.attachedSheet;
        NSButton *choice = sheet ? (NSButton *)viewWithIdentifier(sheet.contentView, @"spots.add.clubsota") : nil;
        if (choice) [choice performClick:nil];
        else [(NSButton *)viewWithIdentifier(sheet.contentView, @"settings.spots.add.cancel") performClick:nil];
        pump(0.05);
        return choice != nil;
    }, 10);
    waitUntil([&] { return viewWithIdentifier(page, @"settings.spots.clubsota.remove") != nil; }, 5);
    std::string clubWas = ::ini();
    SheetQuestion clubKept = askedBy((NSButton *)viewWithIdentifier(page, @"settings.spots.clubsota.remove"), @"Remove", @"Cancel", w);
    bool clubStays = viewWithIdentifier(page, @"settings.spots.card.clubsota") != nil && ::ini() == clubWas;
    SheetQuestion clubGone = askedBy((NSButton *)viewWithIdentifier(page, @"settings.spots.clubsota.remove"), @"Remove", @"Remove", w);
    bool clubOut = !viewWithIdentifier(page, @"settings.spots.card.clubsota") && iniValue("spotsClubsotaAdded") == "0";
    CHECK(offered && clubKept.ok && clubStays && clubGone.ok && clubOut && clubKept.message == "Remove the spot source ClubsOTA?" &&
              clubKept.details == "It leaves the list until you add it again (Add…).",
          "ClubsOTA added without its account: its Remove asks first (%s; \"%s\" \"%s\"); Cancel keeps it and the ini (%d); Remove takes it out of "
          "the list (%d)", clubKept.said.c_str(), clubKept.message.c_str(), clubKept.details.c_str(), clubStays, clubOut);

    // Applications: N1MM Logger+ followed for the radio, and a file.
    showSettingsPage(@"applications");
    page = viewWithIdentifier(w.contentView, @"settings.page.applications");
    std::string appsBefore = iniValue("applications");
    auto addApp = [&](NSString *appId) {
        NSSet *before = identifiersFrom(page, @"settings.apps.card.app.");
        [(NSButton *)viewWithIdentifier(page, @"settings.applications.add") performClick:nil];
        waitUntil([&] { return w.attachedSheet != nil; }, 5);
        [(NSButton *)viewWithIdentifier(w.attachedSheet.contentView, [@"apps.add." stringByAppendingString:appId]) performClick:nil];
        waitUntil([&] { return !w.attachedSheet; }, 5);
        NSString *made = newIdentifier(page, @"settings.apps.card.app.", before);
        return made ? [made substringFromIndex:@"settings.apps.card.app.".length] : @"";  // "a7"
    };
    auto appControl = [&](NSString *app, NSString *rest) {
        return (NSButton *)viewWithIdentifier(page, [NSString stringWithFormat:@"settings.apps.%@.%@", app, rest]);
    };
    NSString *n1mm = addApp(@"n1mm");
    appControl(n1mm, @"followradio").state = NSControlStateValueOn;
    [appControl(n1mm, @"save") performClick:nil];
    auto appTitle = [&](NSString *app) {  // as its card says it: "N1MM Logger+ (2)" when the run has one already
        NSView *c = viewWithIdentifier(page, [@"settings.apps.card.app." stringByAppendingString:app]);
        return std::string((((NSTextField *)viewWithIdentifier(c, @"source.title")).stringValue ?: @"").UTF8String);
    };
    std::string n1mmTitle = appTitle(n1mm);
    std::string appsWas = ::ini();
    SheetQuestion appKept = askedBy(appControl(n1mm, @"remove"), @"Remove", @"Cancel", w);
    bool appStays = viewWithIdentifier(page, [@"settings.apps.card.app." stringByAppendingString:n1mm]) != nil && ::ini() == appsWas;
    CHECK(n1mm.length && appKept.ok && appStays && appKept.message == "Remove the application " + n1mmTitle + "?" &&
              appKept.details == "What it sends stops coming in (QSOs, Radio), and its settings go with it. New QSO stops following its radio.",
          "An application's Remove asks first: %s; \"%s\" \"%s\"; Cancel keeps it and the ini (%d)", appKept.said.c_str(), appKept.message.c_str(),
          appKept.details.c_str(), appStays);
    {  // Moved to the top while the question is up (as a change from elsewhere would make the list again): Remove still removes it alone.
        askedBy(appControl(n1mm, @"remove"), @"Remove", nil, w);
        NSMutableArray *heads = [NSMutableArray array];
        collect(viewWithIdentifier(page, [@"settings.apps.card.app." stringByAppendingString:n1mm]), NSClassFromString(@"ADIFCardLiftHeader"), heads);
        NSMenu *moves = [(NSView *)heads.firstObject menuForEvent:[NSApp currentEvent]];
        NSInteger top = [moves indexOfItemWithTitle:@"Move to Top"];
        if (top >= 0 && [moves itemAtIndex:top].enabled) [moves performActionForItemAtIndex:top];
        bool moved = iniValue("applications").rfind(std::string(n1mm.UTF8String) + ",", 0) == 0;
        SheetQuestion appGone = answerSheet(w, @"Remove", @"Remove");
        std::string keys = iniLines("application." + std::string(n1mm.UTF8String) + ".");
        bool exactly = !viewWithIdentifier(page, [@"settings.apps.card.app." stringByAppendingString:n1mm]) && keys.empty() &&
                       iniValue("applications") == appsBefore;
        CHECK(moved && appGone.ok && exactly, "moved to the top while it asks (%d), Remove removes exactly it: its card and keys gone, the others "
              "as they were (%s)", moved, iniValue("applications").c_str());
    }
    NSString *watched = [tmp stringByAppendingPathComponent:@"removes-watched.adi"];
    [@"Watched\n<EOH>\n" writeToFile:watched atomically:YES encoding:NSUTF8StringEncoding error:nil];
    setenv("ADIFLINT_TEST_WATCH", watched.UTF8String, 1);  // the file Add Application asks for, chosen (never an open panel)
    NSString *file = addApp(@"adif-file");
    unsetenv("ADIFLINT_TEST_WATCH");
    std::string fileTitle = appTitle(file);
    SheetQuestion fileKept = askedBy(appControl(file, @"remove"), @"Remove", @"Cancel", w);
    SheetQuestion fileGone = askedBy(appControl(file, @"remove"), @"Remove", @"Remove", w);
    CHECK(file.length && fileKept.ok && fileGone.ok && fileKept.message == "Remove the application " + fileTitle + "?" &&
              fileKept.details ==
                  "Its file is no longer watched, so QSOs added to it stop coming in. The file stays as it is; its settings go with it." &&
              iniValue("applications") == appsBefore,
          "a watched file's Remove says so: \"%s\" \"%s\"; removed, the applications as they were (%s)", fileKept.message.c_str(),
          fileKept.details.c_str(), iniValue("applications").c_str());

    // A pipeline's log files and steps.
    showSettingsPage(@"sync");
    page = viewWithIdentifier(w.contentView, @"settings.page.sync");
    NSSet *pipesBefore = identifiersFrom(page, @"settings.sync.card.sync.");
    [(NSButton *)viewWithIdentifier(page, @"settings.sync.add") performClick:nil];
    NSString *pipeCard = nil;
    for (NSString *ident in identifiersFrom(page, @"settings.sync.card.sync."))
        if (![pipesBefore containsObject:ident] && [ident componentsSeparatedByString:@"."].count == 5) pipeCard = ident;
    NSString *pipe = [pipeCard substringFromIndex:@"settings.sync.card.sync.".length];  // "p1"
    auto syncControl = [&](NSString *rest) {
        return (NSControl *)viewWithIdentifier(page, [NSString stringWithFormat:@"settings.sync.%@.%@", pipe, rest]);
    };
    auto act = [&](NSControl *c) {
        [c sendAction:c.action to:c.target];
        pump(0.05);
    };
    std::string pipeKey = "sync." + std::string(pipe.UTF8String) + ".";
    // A pipeline's list as ADIFLint.ini keeps it: its count, then each by its place ("a1 a2 file:…"). The places past the count are left
    // as they were when a list grows shorter (the pipeline's reader goes by the count), so the ini's lines alone would show them.
    auto iniList = [&](const std::string &name) {
        std::string out;
        long count = std::atol(iniValue(pipeKey + name + "Count").c_str());
        for (long i = 0; i < count; ++i) out += (out.empty() ? "" : " ") + iniValue(pipeKey + name + "." + std::to_string(i));
        return out;
    };
    std::vector<NSString *> files;
    for (NSString *name in @[ @"removes-a.adi", @"removes-b.adi" ]) {
        NSString *f = [tmp stringByAppendingPathComponent:name];
        [@"Removes\n<EOH>\n" writeToFile:f atomically:YES encoding:NSUTF8StringEncoding error:nil];
        setenv("ADIFLINT_TEST_SYNC_SOURCE", f.UTF8String, 1);
        act(syncControl(@"files.add"));
        unsetenv("ADIFLINT_TEST_SYNC_SOURCE");
        files.push_back(f);
    }
    std::string sourcesWas = iniList("source"), syncWas = ::ini();
    SheetQuestion sourceKept = askedBy((NSButton *)syncControl(@"file.1.remove"), @"Remove", @"Cancel", w);
    bool sourceStays = syncControl(@"file.1.remove") != nil && ::ini() == syncWas;
    CHECK(pipe.length && sourceKept.ok && sourceStays && sourceKept.message == "Remove the source removes-b.adi?" &&
              sourceKept.details ==
                  "The pipeline no longer takes the QSOs added to it. The file stays as it is, and the QSOs already taken stay in the log.",
          "A pipeline's log file's Remove asks first: %s; \"%s\" \"%s\"; Cancel keeps it and the ini (%d)", sourceKept.said.c_str(),
          sourceKept.message.c_str(), sourceKept.details.c_str(), sourceStays);
    {  // The second file's Remove asked while the first's is up (queued behind it); the first removed meanwhile, so the second is first by
       // the time its answer comes: each Remove removes its own file.
        askedBy((NSButton *)syncControl(@"file.0.remove"), @"Remove", nil, w);
        [(NSButton *)syncControl(@"file.1.remove") performClick:nil];  // queued: the window has a sheet up
        SheetQuestion first = answerSheet(w, @"Remove", @"Remove");
        SheetQuestion second = answerSheet(w, @"Remove", @"Remove");
        std::string sources = iniList("source");
        bool exactly = sources.find("removes-a.adi") == std::string::npos && sources.find("removes-b.adi") == std::string::npos &&
                       sourcesWas.find("removes-a.adi") != std::string::npos && !syncControl(@"file.0.remove");
        CHECK(first.ok && second.ok && first.message == "Remove the source removes-a.adi?" && second.message == "Remove the source removes-b.adi?" &&
                  exactly && [[NSFileManager defaultManager] fileExistsAtPath:files[1]],
              "a second file's Remove asked while the first's is up: each removes its own file, both gone, the files themselves kept (%s)",
              sources.c_str());
    }
    std::string stepsWas = iniList("step"), stepsIni = ::ini();
    SheetQuestion stepKept = askedBy((NSButton *)syncControl(@"step.1.remove"), @"Remove", @"Cancel", w);
    bool stepStays = syncControl(@"step.1.remove") != nil && ::ini() == stepsIni;
    CHECK(stepKept.ok && stepStays && stepKept.message == "Remove step 2, Country data?" &&
              stepKept.details == "The pipeline's QSOs then go into the log without it; those it has changed already stay as they are.",
          "A pipeline's step's Remove Step asks first: %s; \"%s\" \"%s\"; Cancel keeps it and the ini (%d)", stepKept.said.c_str(),
          stepKept.message.c_str(), stepKept.details.c_str(), stepStays);
    {  // Moved down while its question is up (Station fields, first, then second): Remove removes Station fields, not what took its place.
        SheetQuestion asked = askedBy((NSButton *)syncControl(@"step.0.remove"), @"Remove", nil, w);
        act(syncControl(@"step.0.down"));
        std::string moved = iniList("step");
        answerSheet(w, @"Remove", @"Remove");
        std::string steps = iniList("step");
        CHECK(stepsWas == "station country" && asked.message == "Remove step 1, Station fields?" && moved == "country station" && steps == "country",
              "a step moved while its Remove asks: the step asked about removed, the other kept (before: %s; after: %s)", stepsWas.c_str(),
              steps.c_str());
    }
    {  // In another language, Cancel still answers Escape (NSAlert gives Escape only to a button titled "Cancel"): Settings in German, the
       // step's Remove asked in German, Escape pressed: nothing removed; English again after.
        showSettingsPage(@"general");
        NSPopUpButton *language = (NSPopUpButton *)viewWithIdentifier(w.contentView, @"settings.language.popup");
        NSInteger was = language.indexOfSelectedItem;
        [language selectItemAtIndex:[language indexOfItemWithRepresentedObject:@"de"]];
        [language sendAction:language.action to:language.target];
        showSettingsPage(@"sync");
        std::string before = ::ini();
        [(NSButton *)syncControl(@"step.0.remove") performClick:nil];
        waitUntil([&] { return w.attachedSheet != nil; }, 5);
        NSWindow *sheet = w.attachedSheet;
        NSMutableArray *buttons = [NSMutableArray array], *fields = [NSMutableArray array];
        collect(sheet.contentView, NSButton.class, buttons);
        collect(sheet.contentView, NSTextField.class, fields);
        NSButton *go = nil, *cancel = nil;
        for (NSButton *b in buttons) {
            if ([b.title isEqualToString:@"Entfernen"]) go = b;
            if ([b.title isEqualToString:@"Abbrechen"]) cancel = b;
        }
        NSString *message = nil;
        for (NSTextField *f in fields)
            if (!message && f.stringValue.length && !f.editable) message = f.stringValue;
        NSEvent *escape = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
                                       windowNumber:sheet.windowNumber
                                            context:nil characters:@"\e" charactersIgnoringModifiers:@"\e" isARepeat:NO keyCode:53];
        bool taken = sheet && [sheet performKeyEquivalent:escape];
        waitUntil([&] { return !w.attachedSheet; }, 5);
        bool kept = !w.attachedSheet && ::ini() == before && syncControl(@"step.0.remove") != nil;
        showSettingsPage(@"general");
        [language selectItemAtIndex:was];
        [language sendAction:language.action to:language.target];
        showSettingsPage(@"sync");
        CHECK(sheet && go.hasDestructiveAction && [cancel.keyEquivalent isEqualToString:@"\e"] && taken && kept &&
                  [message isEqualToString:@"Schritt 1, Länderdaten, entfernen?"],
              "In German too, the question's Cancel (Abbrechen) answers Escape: \"%s\"; Escape taken (%d), nothing removed (%d)",
              message.UTF8String, taken, kept);
    }
    askInSheet(w, page, [NSString stringWithFormat:@"settings.sync.%@.remove", pipe], @"Remove");  // the pipeline gone again

    // A station profile (Station & Profiles): two added, Removes A and Removes B.
    showSettingsPage(@"station");
    page = viewWithIdentifier(w.contentView, @"settings.page.station");
    std::string inUseWas = iniValue("qsoProfile"), defaultWas = iniValue("profileDefault"), namesWas = profileNames();
    auto profilesFile = [] {
        return std::string(([NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint-profiles.adi"]
                                                      encoding:NSUTF8StringEncoding
                                                         error:nil] ?: @"").UTF8String);
    };
    auto profileCard = [&](NSString *name) { return viewWithIdentifier(page, [@"settings.profile." stringByAppendingString:name]); };
    auto press = [&](NSView *card, NSString *ident) { [(NSButton *)viewWithIdentifier(card, ident) performClick:nil]; };
    auto removeOf = [&](NSView *card) {  // its Remove, the card opened first as a click on its disclosure triangle opens it
        if (card) ((void (*)(id, SEL, BOOL))objc_msgSend)(card, NSSelectorFromString(@"setExpanded:"), YES);
        return card ? findButton(card, @"Remove") : nil;
    };
    auto addProfile = [&](NSString *name) {  // Add (the new card last, open), named, Save
        [(NSButton *)viewWithIdentifier(page, @"settings.profiles.add") performClick:nil];
        NSView *made = ((NSStackView *)viewWithIdentifier(page, @"settings.profiles.list")).arrangedSubviews.lastObject;
        ((NSTextField *)viewWithIdentifier(made, @"profile.name")).stringValue = name;
        [findButton(made, @"Save") performClick:nil];
        return profileCard(name);
    };
    // The ini without one key's line, for "only that key changed".
    auto iniWithout = [](const std::string &key) {
        std::string out, all = ::ini();
        for (size_t at = 0; at < all.size();) {
            size_t end = all.find('\n', at);
            if (end == std::string::npos) end = all.size();
            std::string line = all.substr(at, end - at);
            if (line.rfind(key + "=", 0) != 0) out += line + "\n";
            at = end + 1;
        }
        return out;
    };
    NSView *first = addProfile(@"Removes A"), *second = addProfile(@"Removes B");
    const std::string goes = "Its station fields, Station Facts, LoTW upload settings and logbook account choices go with it. QSOs already "
                             "logged keep their station fields.";
    std::string fileWas = profilesFile(), profilesIni = ::ini();
    SheetQuestion profileKept = askedBy(removeOf(second), @"Remove", @"Cancel", w);
    bool profileStays = profileCard(@"Removes B") != nil && profilesFile() == fileWas && ::ini() == profilesIni;
    CHECK(first && second && profileKept.ok && profileStays && profileKept.message == "Remove the profile Removes B?" && profileKept.details == goes,
          "A station profile's Remove asks first: %s; \"%s\" \"%s\"; Cancel keeps it, the profiles file and the ini (%d)", profileKept.said.c_str(),
          profileKept.message.c_str(), profileKept.details.c_str(), profileStays);
    {  // Your Station in its panel: the panel takes Your Station's rows only, so the profiles stay in Settings and their Remove asks there.
        NSWindow *pw = openSectionPanel(@"station");
        bool lent = pw && viewWithIdentifier(pw.contentView, @"settings.station.call") != nil;
        bool profilesStay = !viewWithIdentifier(pw.contentView, @"settings.profiles.list") && viewWithIdentifier(page, @"settings.profiles.list");
        std::string iniOpen = ::ini();
        SheetQuestion inSettings = askedBy(removeOf(second), @"Remove", nil, w);
        bool panelFree = pw && !pw.attachedSheet;
        answerSheet(w, @"Remove", @"Cancel");
        bool kept = profileCard(@"Removes B") != nil && profilesFile() == fileWas && ::ini() == iniOpen;
        [pw performClose:nil];
        waitUntil([&] { return !pw.visible; }, 5);
        CHECK(lent && profilesStay && inSettings.ok && panelFree && kept && inSettings.message == profileKept.message,
              "With Your Station in its panel (its rows there: %d), the profiles stay in Settings (%d): a profile's Remove asks in a sheet on "
              "Settings' window (%s), the panel's free (%d); Cancel keeps it (%d)",
              lent, profilesStay, inSettings.said.c_str(), panelFree, kept);
    }
    {  // What it says follows what the profile is: in use (Activate), then the default too (Default), then the default alone.
        press(second, @"profile.activate");
        std::string iniUse = ::ini();
        SheetQuestion inUse = askedBy(removeOf(second), @"Remove", @"Cancel", w);
        bool keptUse = ::ini() == iniUse && profilesFile() == fileWas;
        press(second, @"profile.makedefault");
        std::string iniBoth = ::ini();
        SheetQuestion both = askedBy(removeOf(second), @"Remove", @"Cancel", w);
        bool keptBoth = ::ini() == iniBoth && profilesFile() == fileWas;
        press(first, @"profile.activate");
        std::string iniDefault = ::ini();
        SheetQuestion fallback = askedBy(removeOf(second), @"Remove", @"Cancel", w);
        bool keptDefault = ::ini() == iniDefault && profilesFile() == fileWas && profileCard(@"Removes B") != nil;
        CHECK(inUse.ok && both.ok && fallback.ok && keptUse && keptBoth && keptDefault &&
                  inUse.details == goes + " It is the profile in use: New QSO then writes the log's own station fields." &&
                  both.details == goes + " It is the profile in use and the default: New QSO then writes the log's own station fields, also after "
                                         "Nextpad++ starts again." &&
                  fallback.details == goes + " It is the default profile: Nextpad++ then starts with the profile last in use.",
              "What a profile's Remove says follows what it is: in use \"%s\"; in use and the default \"%s\"; the default \"%s\"; Cancel keeps it "
              "and the ini each time (%d %d %d)",
              inUse.details.c_str(), both.details.c_str(), fallback.details.c_str(), keptUse, keptBoth, keptDefault);
    }
    {  // The list changed while it asks: the profile before it duplicated, so a copy is where it was. Remove removes it by its name.
        askedBy(removeOf(second), @"Remove", nil, w);
        [findButton(first, @"Duplicate") performClick:nil];
        std::vector<std::string> during = profileRecords(), expected;
        std::string listed = profileNames(), iniDuring = iniWithout("profileDefault");
        SheetQuestion gone = answerSheet(w, @"Remove", @"Remove");
        for (const std::string &r : during)
            if (profileNameOf(r) != "Removes B") expected.push_back(r);
        bool exactly = profileRecords() == expected && expected.size() + 1 == during.size() && !profileCard(@"Removes B") &&
                       profileCard(@"Removes A copy") != nil;
        bool iniExactly = iniValue("profileDefault").empty() && iniValue("qsoProfile") == "Removes A" && iniWithout("profileDefault") == iniDuring;
        NSString *said = ((NSTextField *)viewWithIdentifier(page, @"settings.profiles.status")).stringValue;
        CHECK(gone.ok && exactly && iniExactly && [said isEqualToString:@"Removed Removes B."],
              "The profile before it duplicated while its Remove asks (%s): Remove removes exactly it, by its name (%s); the default cleared "
              "with it, the ini's other lines as they were (%d); \"%s\"",
              listed.c_str(), profileNames().c_str(), iniExactly, said.UTF8String);
    }
    {  // The profile in use removed: its name cleared from qsoProfile, so the log's own fields are in use (Profile in use says Log's Own;
       // New QSO's Station, when it shows, From the log), and a profile given that name later isn't in use unasked. Then the copy; what
       // was in use and the default put back.
        SheetQuestion active = askedBy(removeOf(first), @"Remove", @"Remove", w);
        auto logsOwn = [&] {  // Profile in use, and New QSO's Station if it shows: the log's own fields
            NSControl *chosen = (NSControl *)viewWithIdentifier(page, @"settings.station.profile");
            NSInteger at = [chosen isKindOfClass:NSSegmentedControl.class] ? ((NSSegmentedControl *)chosen).selectedSegment
                                                                            : ((NSPopUpButton *)chosen).indexOfSelectedItem;
            NSWindow *qw = qsoWindow();
            NSPopUpButton *station = qw.visible ? (NSPopUpButton *)viewWithIdentifier(qw.contentView, @"qso.station") : nil;
            return chosen && at == 0 && (!station || station.indexOfSelectedItem == 0);
        };
        bool activeGone = !profileCard(@"Removes A") && iniValue("qsoProfile").empty() && logsOwn();
        NSView *again = addProfile(@"Removes A");
        bool notInUse = again && iniValue("qsoProfile").empty() && viewWithIdentifier(again, @"profile.newqso").hidden &&
                        !viewWithIdentifier(again, @"profile.activate").hidden;
        SheetQuestion added = askedBy(removeOf(again), @"Remove", @"Remove", w);
        CHECK(active.ok && activeGone && notInUse && added.ok && added.details == goes && !profileCard(@"Removes A"),
              "The profile in use removed: qsoProfile no longer names it (\"%s\"), the log's own fields in use (%d); a profile added with "
              "its name isn't in use (%d), and its Remove says nothing of being in use (\"%s\")",
              iniValue("qsoProfile").c_str(), activeGone, notInUse, added.details.c_str());
        SheetQuestion copy = askedBy(removeOf(profileCard(@"Removes A copy")), @"Remove", @"Remove", w);
        if (!defaultWas.empty()) press(profileCard(@(defaultWas.c_str())), @"profile.makedefault");
        if (NSView *was = inUseWas.empty() ? nil : profileCard(@(inUseWas.c_str()))) press(was, @"profile.activate");
        else if (NSControl *chosen = (NSControl *)viewWithIdentifier(page, @"settings.station.profile")) {  // Log's Own
            if ([chosen isKindOfClass:NSSegmentedControl.class]) ((NSSegmentedControl *)chosen).selectedSegment = 0;
            else [(NSPopUpButton *)chosen selectItemAtIndex:0];
            [chosen sendAction:chosen.action to:chosen.target];
        }
        CHECK(active.ok && copy.ok && activeGone && active.message == "Remove the profile Removes A?" &&
                  active.details == goes + " It is the profile in use: New QSO then writes the log's own station fields." &&
                  copy.message == "Remove the profile Removes A copy?" && copy.details == goes && profileNames() == namesWas &&
                  iniValue("qsoProfile") == inUseWas && iniValue("profileDefault") == defaultWas,
              "The profile in use removed (%d), then the copy: the profiles as before (%s), the profile in use \"%s\" and the default \"%s\" as "
              "they were",
              activeGone, profileNames().c_str(), iniValue("qsoProfile").c_str(), iniValue("profileDefault").c_str());
    }
    doneWithSettings();
}

#pragma mark - What is typed and not saved

// What is typed in Settings and not yet saved stays while its page fills again: a Spot Sources card's and PSKReporter's fields through a
// status snapshot, Settings opened again and a section's panel opened (each fills Spot Sources), a logbook's name through a batch of
// recorded spots. A section's panel opened and closed leaves nothing in its window. A card dragged writes ADIFLint.ini only when dropped.
void kept() {
    run("Settings...");
    NSWindow *w = settingsWindow();
    if (!w) return;
    [w makeKeyAndOrderFront:nil];
    showSettingsPage(@"spot-sources");
    NSView *page = viewWithIdentifier(w.contentView, @"settings.page.spot-sources");
    NSSet *nodesBefore = identifiersFrom(page, @"settings.spots.card.node.");
    [(NSButton *)viewWithIdentifier(page, @"settings.spots.add") performClick:nil];
    waitUntil([&] { return w.attachedSheet != nil; }, 5);
    NSWindow *addSheet = w.attachedSheet;
    [(NSButton *)viewWithIdentifier(addSheet.contentView, @"spots.add.cluster") performClick:nil];
    ((NSComboBox *)viewWithIdentifier(addSheet.contentView, @"settings.spots.add.node")).stringValue = @"127.0.0.1:1";
    ((NSTextField *)viewWithIdentifier(addSheet.contentView, @"settings.spots.add.nodename")).stringValue = @"Kept node";
    [(NSButton *)viewWithIdentifier(addSheet.contentView, @"settings.spots.add.save") performClick:nil];
    waitUntil([&] { return !w.attachedSheet; }, 5);
    NSString *card = newIdentifier(page, @"settings.spots.card.node.", nodesBefore);
    NSString *node = [card substringFromIndex:@"settings.spots.card.node.".length];
    NSString *loginId = [NSString stringWithFormat:@"settings.spots.%@.login", node];
    NSView *cardView = viewWithIdentifier(page, card);
    NSTextField *login = (NSTextField *)viewWithIdentifier(page, loginId),
                         *pskCall = (NSTextField *)viewWithIdentifier(page, @"settings.spots.pskcall");
    NSString *pskWas = pskCall.stringValue ?: @"";
    login.stringValue = @"k9typed";
    pskCall.stringValue = @"K9TYPED";
    std::vector<std::string> through;
    auto still = [&](const char *what) {
        if (viewWithIdentifier(page, card) != cardView || viewWithIdentifier(page, loginId) != login ||
            ![login.stringValue isEqualToString:@"k9typed"])
            through.push_back(std::string(what) + ": the node's login \"" +
                              (((NSTextField *)viewWithIdentifier(page, loginId)).stringValue.UTF8String ?: "") + "\"");
        if (![pskCall.stringValue isEqualToString:@"K9TYPED"])
            through.push_back(std::string(what) + ": PSKReporter's callsign \"" + (pskCall.stringValue.UTF8String ?: "") + "\"");
    };
    ((void (*)(id, SEL))objc_msgSend)(settingsObject(), NSSelectorFromString(@"statusArrived"));
    still("a status snapshot");
    run("Settings...");
    still("Settings opened again");
    // Your Station's panel, opened and closed twice: Spot Sources filled each time; nothing left in the panel's window after.
    NSWindow *pw = openSectionPanel(@"station");
    NSView *doc = pw ? sectionDocument(pw) : nil;
    std::vector<NSUInteger> counts{doc.subviews.count};
    still("Your Station's panel opened");
    for (int i = 0; i < 2 && pw; ++i) {
        [pw performClose:nil];
        waitUntil([&] { return !pw.visible; }, 5);
        counts.push_back(doc.subviews.count);
        if (i == 0) openSectionPanel(@"station"), counts.push_back(doc.subviews.count);
    }
    std::string said, lost;
    for (NSUInteger c : counts) said += (said.empty() ? "" : ", ") + std::to_string(c);
    for (const std::string &t : through) lost += (lost.empty() ? "" : "; ") + t;
    CHECK(card && login && cardView && through.empty(),
          "Spot Sources keeps what is typed and not saved (a node's login, PSKReporter's callsign) through %s",
          through.empty() ? "a status snapshot, Settings opened again and Your Station's panel opened" : lost.c_str());
    CHECK(doc && counts.size() == 4 && counts[0] > 0 && counts[1] == counts[0] - 1 && counts[2] == counts[0] && counts[3] == counts[1],
          "Your Station's panel holds its section while open, and leaves nothing once closed, each time (views in its document, open and closed "
          "twice: %s)", said.c_str());
    // As it was: the node removed, PSKReporter's callsign as saved.
    askedBy((NSButton *)viewWithIdentifier(page, [NSString stringWithFormat:@"settings.spots.%@.remove", node]), @"Remove", @"Remove", w);
    pskCall.stringValue = pskWas;

    {  // A card dragged: the pills follow it, and ADIFLint.ini is written when it is dropped, not at each step.
        NSView *spothole = viewWithIdentifier(page, @"settings.spots.card.spothole"), *psk = viewWithIdentifier(page, @"settings.spots.card.psk");
        NSStackView *column = (NSStackView *)spothole.superview;
        auto index = [&](NSView *v) { return [column.arrangedSubviews indexOfObject:v]; };
        __block int during = 0, dropped = 0;
        __block bool dragging = false;
        NSMutableArray<NSString *> *duringKeys = [NSMutableArray array];
        id token = [NSNotificationCenter.defaultCenter addObserverForName:@"ADIFSettingChanged" object:nil queue:nil usingBlock:^(NSNotification *n) {
            bool spots = false;  // the cards' order, or the nodes' (the window's frame, kept a moment after its resize, is not the drag's)
            for (NSString *k in n.userInfo[@"keys"] ?: @[]) spots |= [k hasPrefix:@"spots"] || [k hasPrefix:@"cluster"];
            if (!spots) return;
            ++(dragging ? during : dropped);
            if (dragging) [duringKeys addObjectsFromArray:n.userInfo[@"keys"]];
        }];
        NSRect frameWas = w.frame;
        [w setFrame:NSMakeRect(NSMinX(frameWas), NSMinY(frameWas), NSWidth(frameWas), 1700) display:NO];  // both cards in view: no scrolling
        [w.contentView layoutSubtreeIfNeeded];
        [spothole scrollRectToVisible:spothole.bounds];
        [w.contentView layoutSubtreeIfNeeded];
        auto mouse = [&](NSEventType type, NSPoint p) {
            return [NSEvent mouseEventWithType:type location:p modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime
                                  windowNumber:w.windowNumber context:nil eventNumber:0 clickCount:1 pressure:type == NSEventTypeLeftMouseUp ? 0 : 1];
        };
        NSView *title = viewWithIdentifier(psk, @"source.title");
        NSRect t = [title convertRect:title.bounds toView:nil];
        NSPoint p = NSMakePoint(NSMidX(t), NSMidY(t));
        const bool below = index(psk) > index(spothole);
        dragging = true;
        [w sendEvent:mouse(NSEventTypeLeftMouseDown, p)];
        for (int i = 0; i < 60 && index(psk) > index(spothole); ++i) {
            NSRect target = [spothole convertRect:spothole.bounds toView:nil];
            p.y = MIN(p.y + 24, NSMaxY(target) + 8);
            [w sendEvent:mouse(NSEventTypeLeftMouseDragged, p)];
            pump(0.02);
        }
        const bool moved = index(psk) < index(spothole);
        dragging = false;
        [w sendEvent:mouse(NSEventTypeLeftMouseUp, p)];
        pump(0.4);
        [NSNotificationCenter.defaultCenter removeObserver:token];
        const std::string order = iniValue("spotsOrder");
        const bool kept = order.find("psk") < order.find("spothole") && order.find("spothole") != std::string::npos;
        // As it was: Spothole first again.
        NSMutableArray *heads = [NSMutableArray array];
        collect(spothole, NSClassFromString(@"ADIFCardLiftHeader"), heads);
        NSMenu *moves = [(NSView *)heads.firstObject menuForEvent:[NSApp currentEvent]];
        NSInteger at = [moves indexOfItemWithTitle:@"Move to Top"];
        if (at >= 0 && [moves itemAtIndex:at].enabled) [moves performActionForItemAtIndex:at];
        [w setFrame:frameWas display:NO];
        CHECK(below && moved && kept && during == 0 && dropped > 0,
              "PSKReporter's card dragged above Spothole's (%d, %d): settings changed (ADIFLint.ini written) %d times during the drag (%s), %d at "
              "the drop, the order kept (%s)",
              below, moved, during, [duringKeys componentsJoinedByString:@","].UTF8String, dropped, order.c_str());
    }

    {  // A logbook's name typed and not renamed stays through a batch of recorded spots (the database's change notice).
        showSettingsPage(@"database");
        NSView *dbPage = viewWithIdentifier(w.contentView, @"settings.page.database");
        NSTextField *name = (NSTextField *)viewWithIdentifier(dbPage, @"settings.db.book.1.name");
        NSString *was = name.stringValue ?: @"";
        name.stringValue = @"Typed, not renamed";
        [NSNotificationCenter.defaultCenter postNotificationName:@"ADIFDatabaseChanged" object:nil];
        NSTextField *now = (NSTextField *)viewWithIdentifier(dbPage, @"settings.db.book.1.name");
        CHECK(name && now == name && [now.stringValue isEqualToString:@"Typed, not renamed"],
              "A logbook's name being typed stays through a batch of recorded spots (\"%s\"; its field kept %d)", now.stringValue.UTF8String,
              now == name);
        name.stringValue = was;
    }
    doneWithSettings();
}

#pragma mark - Rows of each account in search

// Search's rows of the accounts set up: each placed in its card by the name the card shows, so the same row of two accounts reads
// apart (to VoiceOver too, which reads a result's name and place); none for a row its card hides (Log callsign, a new card's; the
// user row of a service signed in with a key alone).
void found() {
    run("Settings...");
    if (!settingsWindow()) return;
    id finder = settingsObject();
    auto results = [&](NSString *query) {
        return ((NSArray<NSArray<NSString *> *> * (*)(id, SEL, NSString *)) objc_msgSend)(finder, NSSelectorFromString(@"settingsResultsFor:"),
                                                                                          query);
    };
    NSMutableArray<NSString *> *places = [NSMutableArray array];
    NSMutableSet<NSString *> *distinct = [NSMutableSet set];
    for (NSArray<NSString *> *r in results(@"Test Sign-In"))
        if ([r[1] hasSuffix:@"/account.test"]) [places addObject:r[3]], [distinct addObject:r[3]];
    std::string hidden;
    NSArray *keyOnly = @[ @"qrz-logbook", @"clublog", @"wrl", @"clubsota", @"eqsl-info", @"dxqso" ];
    for (NSString *query in @[ @"Log callsign", @"Username" ])
        for (NSArray<NSString *> *r in results(query)) {
            NSString *card = [r[1] componentsSeparatedByString:@"/"].firstObject;
            NSString *service = [card hasPrefix:@"settings.account."] ? [card substringFromIndex:@"settings.account.".length] : @"";
            service = [service componentsSeparatedByString:@"."].firstObject;
            if ([r[1] hasSuffix:@"/account.log"] || ([r[1] hasSuffix:@"/account.user"] && [keyOnly containsObject:service]))
                hidden += std::string(hidden.empty() ? "" : ", ") + r[1].UTF8String;
        }
    CHECK(places.count >= 2 && distinct.count == places.count && ![distinct containsObject:@"Accounts › Accounts"] && hidden.empty(),
          "Search's Test Sign-In rows, one an account, each placed in its card (%s); none for a row the card hides (%s)",
          [places componentsJoinedByString:@"; "].UTF8String, hidden.empty() ? "none" : hidden.c_str());
    doneWithSettings();
}

#pragma mark - What VoiceOver is told

// Settings tells VoiceOver what changes away from the keyboard: search's count as the query is typed (or that none match), an account's
// Test Sign-In result, Check Size's outcome; read as said (ui::announce's +[ADIFToolPane lastAnnouncedForTests]: VoiceOver itself isn't
// run). Each i is named by what it explains, its help the details; its tracking area its own, another's left on the button.
void said() {
    run("Settings...");
    NSWindow *w = settingsWindow();
    if (!w) return;
    auto lastSaid = [] {
        Class pane = NSClassFromString(@"ADIFToolPane");
        SEL said = NSSelectorFromString(@"lastAnnouncedForTests");
        NSString *s = [pane respondsToSelector:said] ? ((NSString * (*)(id, SEL)) objc_msgSend)(pane, said) : nil;
        return std::string(s.UTF8String ?: "");
    };
    NSSearchField *search = (NSSearchField *)viewWithIdentifier(w.contentView.superview, @"settings.search");
    // Typed, as the field tells its delegate (Return, its action, takes the first result instead).
    search.stringValue = @"zzqx";
    [NSNotificationCenter.defaultCenter postNotificationName:NSControlTextDidChangeNotification object:search];
    std::string none = lastSaid();
    search.stringValue = @"Test Sign-In";
    [NSNotificationCenter.defaultCenter postNotificationName:NSControlTextDidChangeNotification object:search];
    std::string some = lastSaid();
    NSUInteger found = ((NSArray * (*)(id, SEL, NSString *)) objc_msgSend)(settingsObject(), NSSelectorFromString(@"settingsResultsFor:"),
                                                                           @"Test Sign-In").count;
    search.stringValue = @"";
    [search sendAction:search.action to:search.target];
    // QRZ.com's Test Sign-In (test data): its result said with its name.
    showSettingsPage(@"accounts");
    SettingsRow qrz = accountRow(w, @"settings.account.qrz-xml");
    openAccount(qrz);
    [findButton(qrz.box, @"Test Sign-In") performClick:nil];
    waitUntil([&] { return ![qrz.pill.stringValue isEqualToString:@"Signing in…"]; });
    std::string tested = lastSaid();
    // Check Size (test data): its outcome said.
    openSettingsGroup(w, @"settings.mapdetail");
    NSPopUpButton *region = (NSPopUpButton *)viewWithIdentifier(w.contentView, @"settings.mapdetail.region");
    NSSegmentedControl *level = (NSSegmentedControl *)viewWithIdentifier(w.contentView, @"settings.mapdetail.level");
    NSTextField *status = (NSTextField *)viewWithIdentifier(w.contentView, @"settings.mapdetail.status");
    [region selectItemAtIndex:[region indexOfItemWithRepresentedObject:@"state:WI"]];
    level.selectedSegment = 2;
    [level sendAction:level.action to:level.target];
    press((NSButton *)viewWithIdentifier(w.contentView, @"settings.mapdetail.check"));
    bool checked = waitUntil([&] { return [status.stringValue containsString:@"Press Download"]; }, 40);
    std::string sizeSaid = lastSaid();
    std::string expectSome = std::to_string(found) + " matching settings";
    CHECK(none == "No matching settings." && some == expectSome && tested == "QRZ.com: Signed in" && checked &&
          sizeSaid == (status.stringValue.UTF8String ?: ""),
          "Said to VoiceOver: a search with none '%s', one with %lu '%s'; QRZ.com's Test Sign-In '%s'; Check Size's outcome '%s'", none.c_str(),
          (unsigned long)found, some.c_str(), tested.c_str(), sizeSaid.c_str());
    // Each i in the pages made: named by what it explains, its details its help; one's tracking area its own.
    NSMutableArray *infos = [NSMutableArray array];
    for (NSString *page in @[ @"accounts", @"spot-sources", @"database", @"data" ]) {
        showSettingsPage(page);
        collect(w.contentView, NSClassFromString(@"ADIFInfoButton"), infos);
    }
    std::string unnamed;
    for (NSButton *b in infos)
        if (![b.accessibilityLabel hasPrefix:@"More information about "] || b.accessibilityLabel.length <= @"More information about ".length ||
            ![b.accessibilityHelp isEqualToString:[b valueForKey:@"details"]] || !b.accessibilityHelp.length)
            unnamed += std::string(unnamed.empty() ? "" : "; ") + (b.accessibilityLabel.UTF8String ?: "") + " (help " +
                       (b.accessibilityHelp.length ? "set" : "none") + ")";
    NSButton *one = infos.firstObject;
    NSTrackingArea *another = [[NSTrackingArea alloc] initWithRect:NSZeroRect
                                                           options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect
                                                             owner:w userInfo:nil];
    [one addTrackingArea:another];
    [one updateTrackingAreas];
    const bool kept = [one.trackingAreas containsObject:another];
    [one removeTrackingArea:another];
    CHECK(infos.count >= 3 && unnamed.empty() && kept,
          "%lu i buttons, each named by what it explains, its help the details (not: %s); another's tracking "
          "area left on one as it updates its own (%d); first: '%s'", (unsigned long)infos.count, unnamed.empty() ? "none" : unnamed.c_str(), kept,
          one.accessibilityLabel.UTF8String);
    doneWithSettings();
}

#pragma mark - Quiet while closed

// Settings' pages, once made, are kept for the session with its window. Closed, they do nothing for the database's, Sync's, the
// applications' and the spot feeds' changes, and what changed meanwhile shows when Settings opens again. Measured: 100 of each change
// with the window closed: their time, the whole window's summaries, the Database, Sync and Spot Sources pages' fills, and the
// Keychain's reads on the main thread (the whole app's: in a full run, other panels' observers read it too).
void quiet() {
    run("Settings...");
    if (!settingsWindow()) return;
    for (NSString *page in @[ @"database", @"sync", @"spot-sources", @"applications" ]) showSettingsPage(page);
    pump(0.3);
    doneWithSettings();
    pump(0.3);
    NSString *file = [tmp stringByAppendingPathComponent:@"ADIFLint.sqlite"];
    long long spots = -1;
    {  // a spot recorded while it is closed, through a connection of the harness's own
        adif::db::Database d;
        std::string error;
        adif::Spot one;
        one.key = "quiet-1", one.epoch = (long long)time(nullptr), one.activator = "K5ABC", one.khz = "14062", one.band = "20m", one.mode = "CW";
        if (d.open(file.UTF8String, &error)) d.addSpots({one}, (long long)time(nullptr), &error), spots = d.spotCount();
        d.close();
    }
    listenToSignposts(true);
    uint64_t t0 = mach_absolute_time();
    for (int i = 0; i < 100; ++i)
        for (NSString *name in @[ @"ADIFDatabaseChanged", @"ADIFSyncChangedNotification", @"ADIFApplicationsChanged", @"ADIFSpotsChanged" ])
            [NSNotificationCenter.defaultCenter postNotificationName:name object:nil];
    uint64_t t1 = mach_absolute_time();
    int summaries = count("summarize", true, t0, t1), reads = 0, fills = 0;
    for (const char *fill : {"fillDatabase", "fillSyncStatus", "fillSpotsStatus"}) fills += count(fill, true, t0, t1);
    for (const Signpost &s : signpostsSoFar()) reads += s.main && isStoreRead(s) && s.start >= t0 && s.end <= t1;
    std::string readsIn = mainThreadReads(t0, t1);
    listenToSignposts(false);
    mach_timebase_info_data_t tb;
    mach_timebase_info(&tb);
    double ms = (double)(t1 - t0) * tb.numer / tb.denom / 1e6;
    std::printf("measure: 400 changes with Settings closed: %.2f ms, %d whole-window summaries, %d page fills, %d main-thread Keychain reads (%s)\n",
                ms, summaries, fills, reads, readsIn.empty() ? "none" : readsIn.c_str());
    run("Settings...");
    showSettingsPage(@"database");
    NSString *line = ((NSTextField *)viewWithIdentifier(settingsWindow().contentView, @"settings.db.status.db.spots")).stringValue ?: @"";
    NSString *count_ = [NSString stringWithFormat:@"%lld spot", spots];
    CHECK(summaries == 0 && fills == 0 && spots > 0 && [line hasPrefix:count_],
          "400 changes with Settings closed (100 each of the database's, Sync's, the applications' and the spot feeds'): %.2f ms, %d whole-window "
          "summaries (none), %d fills of the Database, Sync and Spot Sources pages (none); opened again, Database shows the spot recorded "
          "meanwhile ('%s')",
          ms, summaries, fills, line.UTF8String);
    doneWithSettings();
}

}  // namespace settings
