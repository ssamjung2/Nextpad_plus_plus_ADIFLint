// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The language report (tools/lang-report.sh and the lang_layout test read it): every command run and every window it opens visited,
// the families' popups, the Map's panels and Operating Aids in each layout and text size too, listing each text the language's table
// didn't change (UNTRANSLATED), controls overlapping (OVERLAP) and text cut short (CLIPPED). A window's toolbar too: its items' names,
// titles, tooltips and menu forms, a menu item's menu (the Map's More), and the controls it draws in the title bar; the Operating
// Console's again at its least size; the Map's at its window's default size, where no item may go into the overflow menu (said as
// CLIPPED); a window's title AppKit shortens there for the toolbar's items is said apart (SHORTENED, not a failure).
//
// Modes:    the language report only (ADIFLINT_TEST_LANG_REPORT; the language ADIFLINT_TEST_HOST_LANGUAGE names, its tables in
//           ADIFLINT_LANG_DIR), after the shell's menu sections; no other check runs, and the run ends, exit 0, with no tear-down.

#import "Harness.h"
#import "Parts.h"

namespace languagereport {

#pragma mark - Every window in a language

void report() {
    H.doc = demoLog();
    H.path = std::string(tmp.UTF8String) + "/sample.adi";
    notify(NPPN_BUFFERACTIVATED);
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.3);
    // Every command runs below. Open Log... and Save Log As... would put up the system's open and save panels,
    // which wait for a click and hold the report for good: given a file, as the checks after give them, they use it.
    setenv("ADIFLINT_TEST_OPEN_LOG", H.path.c_str(), 1);
    setenv("ADIFLINT_TEST_SAVE_LOG", (std::string(tmp.UTF8String) + "/saved-as.adi").c_str(), 1);
    const char *marker = getenv("ADIFLINT_TEST_LANG_MARKER");  // the pseudo-language's: every translated text has it
    std::map<std::string, std::set<std::string>> untranslated;
    std::map<std::string, int> overlapping;
    // Text cut short: a one-line label, button or popup narrower than its text. Table cells
    // truncate by design; wrapping labels grow down.
    std::map<std::string, std::set<std::string>> clipped;
    // A window's title as AppKit draws it in a unified toolbar's bar, which it shortens to make room for the toolbar's items (the
    // whole title in the Window menu and on hover): said apart (SHORTENED), as the title's length is HIG's (Toolbars: "keep the title
    // under 15 characters"), not a layout's.
    std::map<std::string, std::set<std::string>> shortened;
    std::function<void(NSView *, std::set<std::string> &)> clips = [&](NSView *v, std::set<std::string> &out) {
        if (v.hidden) return;
        if ([v isKindOfClass:NSTextField.class] && v.window.title.length && [((NSTextField *)v).stringValue isEqualToString:v.window.title] &&
            v.window.contentView && ![v isDescendantOf:v.window.contentView]) {
            CGFloat need = v.intrinsicContentSize.width;
            if (need != NSViewNoIntrinsicMetric && need > NSWidth(v.frame) + 1)
                shortened[v.window.title.UTF8String].insert(std::string(v.window.title.UTF8String) + " (" + std::to_string((int)need) + " > " +
                                                            std::to_string((int)NSWidth(v.frame)) + ")");
            return;
        }
        // Settings' sidebar is a list, whose cells truncate as any table's do; a page's name cut short there is text cut short all the
        // same: each row's labels have to fit their cell.
        if ([v isKindOfClass:NSOutlineView.class] && [v.identifier isEqualToString:@"settings.sidebar"]) {
            NSOutlineView *list = (NSOutlineView *)v;
            for (NSInteger r = 0; r < list.numberOfRows; ++r) {
                NSMutableArray *labels = [NSMutableArray array];
                collect([list viewAtColumn:0 row:r makeIfNecessary:NO], NSTextField.class, labels);
                for (NSTextField *f in labels) {
                    CGFloat need = f.intrinsicContentSize.width;
                    if (!f.hiddenOrHasHiddenAncestor && f.stringValue.length && need > NSWidth(f.frame) + 1)
                        out.insert(std::string(f.stringValue.UTF8String) + " (" + std::to_string((int)need) + " > " +
                                   std::to_string((int)NSWidth(f.frame)) + ")");
                }
            }
            return;
        }
        if ([v isKindOfClass:NSTableView.class]) return;
        NSString *t = nil;
        if ([v isKindOfClass:NSPopUpButton.class]) t = ((NSPopUpButton *)v).titleOfSelectedItem;
        else if ([v isKindOfClass:NSButton.class]) t = ((NSButton *)v).title;
        else if ([v isKindOfClass:NSSegmentedControl.class] && v.window.contentView && ![v isDescendantOf:v.window.contentView]) {
            // In a toolbar (the title bar's): its segments' labels, each needing its own room (the Map's workflows)
            NSSegmentedControl *seg = (NSSegmentedControl *)v;
            NSMutableArray<NSString *> *labels = [NSMutableArray array];
            for (NSInteger k = 0; k < seg.segmentCount; ++k)
                if ([seg labelForSegment:k].length) [labels addObject:[seg labelForSegment:k]];
            t = [labels componentsJoinedByString:@" | "];
        } else if ([v isKindOfClass:NSTextField.class]) {
            NSTextField *f = (NSTextField *)v;
            if (!f.editable && !f.cell.wraps && f.maximumNumberOfLines <= 1) t = f.stringValue;
            if ([f.toolTip isEqualToString:t]) t = nil;  // cut short by design, all of it in its tooltip
        }
        CGFloat need = v.intrinsicContentSize.width;
        // An icon alone shows no title (it is the accessibility label): it only has to fit its button.
        if ([v isKindOfClass:NSButton.class] && ![v isKindOfClass:NSPopUpButton.class] && ((NSButton *)v).imagePosition == NSImageOnly &&
            ((NSButton *)v).image)
            need = ((NSButton *)v).image.size.width;
        if (t.length && need != NSViewNoIntrinsicMetric && need > NSWidth(v.frame) + 1)
            out.insert(std::string(t.UTF8String) + " (" + std::to_string((int)need) + " > " + std::to_string((int)NSWidth(v.frame)) + ")");
        for (NSView *sub in v.subviews) clips(sub, out);
    };
    std::function<void(NSView *, std::set<std::string> &)> texts = [&](NSView *v, std::set<std::string> &out) {
        auto add = [&](NSString *t) {
            if (!t.length || (marker && [t containsString:@(marker)])) return;
            if (![t rangeOfCharacterFromSet:NSCharacterSet.lowercaseLetterCharacterSet].length) return;  // calls, codes, numbers
            out.insert(t.UTF8String);
        };
        if (v.hidden) return;
        if ([v isKindOfClass:NSPopUpButton.class]) {
            for (NSMenuItem *i in ((NSPopUpButton *)v).itemArray) add(i.title);
        } else if ([v isKindOfClass:NSButton.class]) {
            add(((NSButton *)v).title);
        } else if ([v isKindOfClass:NSTextField.class]) {
            NSTextField *f = (NSTextField *)v;
            if (!f.editable) add(f.stringValue);
            add(f.placeholderString);
        } else if ([v isKindOfClass:NSTableView.class]) {
            for (NSTableColumn *c in ((NSTableView *)v).tableColumns) add(c.title);
        }
        add(v.toolTip);
        for (NSView *sub in v.subviews) texts(sub, out);
    };
    // A window's toolbar: each item's name, title and tooltip, a group's buttons' too, and what its overflow menu would show (each
    // item's menu form and that form's menu); then the controls the toolbar draws (in the title bar, beside the window's content view:
    // the layout menu's pull-down, the window's title).
    auto toolbarTexts = [&](NSWindow *w, std::set<std::string> &out) {
        auto add = [&](NSString *t) {
            if (!t.length || (marker && [t containsString:@(marker)])) return;
            if (![t rangeOfCharacterFromSet:NSCharacterSet.lowercaseLetterCharacterSet].length) return;
            out.insert(std::string("(toolbar) ") + t.UTF8String);
        };
        for (NSToolbarItem *item in w.toolbar.items) {
            NSMutableArray<NSToolbarItem *> *all = [NSMutableArray arrayWithObject:item];
            if ([item isKindOfClass:NSToolbarItemGroup.class]) [all addObjectsFromArray:((NSToolbarItemGroup *)item).subitems];
            for (NSToolbarItem *i in all) {
                add(i.label);
                add(i.toolTip);
                if (![i isKindOfClass:NSToolbarItemGroup.class]) add(i.title);
            }
            NSMenuItem *form = item.menuFormRepresentation;
            add(form.title);
            [form.submenu.delegate menuNeedsUpdate:form.submenu];
            for (NSMenuItem *mi in form.submenu.itemArray) add(mi.title);
            if ([item isKindOfClass:NSMenuToolbarItem.class]) {  // a menu of its own (the Map's More), its submenus' items too
                std::function<void(NSMenu *)> menuTexts = [&](NSMenu *m) {
                    [m.delegate menuNeedsUpdate:m];
                    for (NSMenuItem *mi in m.itemArray) {
                        add(mi.title);
                        if (mi.submenu) menuTexts(mi.submenu);
                    }
                };
                menuTexts(((NSMenuToolbarItem *)item).menu);
            }
        }
    };
    auto toolbarView = [&](NSWindow *w) -> NSView * {
        std::function<NSView *(NSView *)> seek = [&](NSView *v) -> NSView * {
            if ([NSStringFromClass(v.class) isEqualToString:@"NSToolbarView"]) return v;
            for (NSView *k in v.subviews)
                if (NSView *f = seek(k)) return f;
            return nil;
        };
        return w.toolbar && w.contentView.superview ? seek(w.contentView.superview) : nil;
    };
    auto visit = [&]() {
        for (NSWindow *w in NSApp.windows) {
            if (!w.visible || !w.contentView) continue;
            std::string name = w.title.length ? w.title.UTF8String : "(untitled)";
            [w.contentView layoutSubtreeIfNeeded];
            overlapping[name] = std::max(overlapping[name], overlaps(w.contentView));
            texts(w.contentView, untranslated[name]);
            clips(w.contentView, clipped[name]);
            if (NSView *bar = toolbarView(w)) {
                toolbarTexts(w, untranslated[name]);
                clips(bar, clipped[name]);
                // The console at its least size: the toolbar's controls none cut short there either (what doesn't fit goes into the
                // overflow menu, whose texts are above).
                if ([w.identifier isEqualToString:@"console.window"]) {
                    NSRect was = w.frame;
                    [w setContentSize:w.contentMinSize];
                    pump(0.3);
                    [w.contentView.superview layoutSubtreeIfNeeded];
                    clips(bar, clipped[name + " at its least size"]);
                    [w setFrame:was display:NO];
                    pump(0.1);
                }
                // The Map's at its window's default size (1460 × 900, MapWindow.mm): every item in the bar, none in its overflow menu
                // (HIG Toolbars: "avoid layouts that cause toolbar items to overflow by default"), the workflows' names and the
                // styles widest in German and French.
                if ([w.identifier isEqualToString:@"map.window"]) {
                    NSRect was = w.frame;
                    [w setContentSize:NSMakeSize(1460, 900)];
                    pump(0.3);
                    [w.contentView.superview layoutSubtreeIfNeeded];
                    for (const std::string &gone : toolbarOverflow(w))
                        clipped[name + " at its default size"].insert("(toolbar overflow) " + gone.substr(0, gone.find(" >")));
                    clips(bar, clipped[name + " at its default size"]);
                    [w setFrame:was display:NO];
                    pump(0.1);
                }
            }
            if (marker && !w.title.length) continue;
            if (marker && ![w.title containsString:@(marker)]) untranslated[name].insert(std::string("(window title) ") + name);
        }
    };
    auto closeAll = [&]() {
        for (NSWindow *w in NSApp.windows)
            if (w.visible) [w orderOut:nil];
    };
    for (int i = 0; i < n; ++i) {
        std::string item = items[i]._itemName;
        if (!items[i]._pFunc) continue;  // separators (About shows nothing while the report runs: a modal alert)
        closeAll();
        items[i]._pFunc();
        pump(0.3);
        visit();
        // The windows behind the family popups (Import, Export, Upload), and the Map's panels.
        for (NSWindow *w in [NSApp.windows copy]) {
            if (!w.visible) continue;
            NSPopUpButton *fam = (NSPopUpButton *)viewWithIdentifier(w.contentView, @"family.popup");
            for (NSInteger k = 0; fam && k < fam.numberOfItems; ++k) {
                [fam selectItemAtIndex:k];
                [fam sendAction:fam.action to:fam.target];
                pump(0.2);
                visit();
            }
            if (NSButton *b = (NSButton *)viewWithIdentifier(w.contentView, @"map.filter.more")) {
                [b performClick:nil];
                pump(0.2);
                visit();
            }
            if ([w.identifier isEqualToString:@"map.window"] && moreItem(@"map.display.open")) {
                NSString *pageWas = settingsPageShown() ?: @"station";  // Map Display opens Settings at its page: the one before put back
                chooseMore(@"map.display.open");
                pump(0.2);
                visit();
                showSettingsPage(pageWas);
            }
        }
        if (const char *dir = getenv("ADIFLINT_SNAPSHOT_DIR"))
            for (NSWindow *w in NSApp.windows)
                if (w.visible && dir) snapshot(w, ("lang-" + std::to_string(i)).c_str());
    }
    // Operating Aids with lines to show, in each text size and layout, in a window of its own at the size it first opens at: Social
    // chosen on the Map in the console (Start Logging puts it there), a call typed in New QSO, each choice of the aids' menu found by
    // its words in the language's table (as the plugin reads it; English with none), and the aids visited at each, as a window is;
    // then no style again, as the panel table's titles find it.
    {
        NSDictionary *table = [] {
            const char *dir = getenv("ADIFLINT_LANG_DIR"), *code = getenv("ADIFLINT_TEST_HOST_LANGUAGE");
            NSData *d = dir && code ? [NSData dataWithContentsOfFile:[NSString stringWithFormat:@"%s/%s.json", dir, code]] : nil;
            NSDictionary *json = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
            return [json isKindOfClass:NSDictionary.class] && [json[@"strings"] isKindOfClass:NSDictionary.class] ? json[@"strings"] : @{};
        }();
        auto words = [&](NSString *key) -> NSString * {
            NSString *said = [table[key] isKindOfClass:NSString.class] ? table[key] : nil;
            return said ?: [key componentsSeparatedByString:@"##"].firstObject;
        };
        auto shown = [&](NSString *ident) -> NSView * {
            for (NSWindow *w in NSApp.windows)
                if (NSView *v = w.visible ? viewWithIdentifier(w.contentView, ident) : nil) return v;
            NSView *inToolbar = [ident hasPrefix:@"map."] ? mapControl(ident) : nil;  // the Map's own window: its toolbar's
            return inToolbar.window.visible ? inToolbar : nil;
        };
        auto show = [&](NSString *panel, NSString *ident) {  // from the Panels menu, until its view shows (its item may say Hide first)
            for (int tries = 0; tries < 2 && !shown(ident); ++tries) {
                NSMenuItem *found = nil;
                std::function<void(NSMenu *)> seek = [&](NSMenu *m) {
                    for (NSMenuItem *mi in m.itemArray) {
                        if ([mi.identifier isEqualToString:[@"org.nextpad.adiflint.panels." stringByAppendingString:panel]]) found = mi;
                        if (mi.submenu && !found) seek(mi.submenu);
                    }
                };
                seek(NSApp.mainMenu);
                [found.menu.delegate menuNeedsUpdate:found.menu];
                if (found) [found.menu performActionForItemAtIndex:[found.menu indexOfItem:found]];
                pump(0.5);
            }
            return shown(ident);
        };
        closeAll();
        runItemShown("Start Logging");
        pump(0.5);
        if (NSSegmentedControl *styles = (NSSegmentedControl *)show(@"map", @"map.operatingstyle")) {
            [styles setSelected:YES forSegment:0];  // Social
            [styles sendAction:styles.action to:styles.target];
            pump(0.5);
        }
        NSTextField *call = nil;  // New QSO's CALL field, by its row's name (a field's, in any language), in the panel round its facts
        for (NSView *up = show(@"newqso", @"qso.facts"); up && !call; up = up.superview) {
            NSMutableArray<NSGridView *> *grids = [NSMutableArray array];
            collect(up, NSGridView.class, grids);
            for (NSGridView *grid in grids)
                for (NSInteger r = 0; r < grid.numberOfRows && grid.numberOfColumns > 1 && !call; ++r) {
                    NSView *name = [grid cellAtColumnIndex:0 rowIndex:r].contentView, *field = [grid cellAtColumnIndex:1 rowIndex:r].contentView;
                    if ([name isKindOfClass:NSTextField.class] && [((NSTextField *)name).stringValue isEqualToString:@"CALL"] &&
                        [field isKindOfClass:NSTextField.class])
                        call = (NSTextField *)field;
                }
        }
        if (call) {
            call.stringValue = @"K1ABC";
            [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:call];
            pump(0.5);
        }
        NSMenu *menu = show(@"aids", @"aids").menu;
        auto choose = [&](NSString *key) {
            NSString *title = words(key);
            std::function<NSMenuItem *(NSMenu *)> seek = [&](NSMenu *m) -> NSMenuItem * {
                for (NSMenuItem *mi in m.itemArray) {
                    if (!mi.submenu && [mi.title isEqualToString:title]) return mi;
                    if (NSMenuItem *f = mi.submenu ? seek(mi.submenu) : nil) return f;
                }
                return nil;
            };
            NSMenuItem *mi = menu ? seek(menu) : nil;
            if (mi) [mi.menu performActionForItemAtIndex:[mi.menu indexOfItem:mi]];
            pump(0.2);
            menu = shown(@"aids").menu;  // made again with each choice
        };
        for (NSString *layout in @[ @"List", @"Cards", @"Status Display" ])
            for (NSString *size in @[ @"Small", @"Medium##size", @"Large" ]) {
                choose(layout);
                choose(size);
                NSView *aids = shown(@"aids");
                [aids.window.contentView layoutSubtreeIfNeeded];
                std::string name = std::string("Operating Aids, ") + layout.UTF8String + ", " + words(size).UTF8String;
                overlapping[name] = std::max(overlapping[name], overlaps(aids));
                texts(aids, untranslated[name]);
                clips(aids, clipped[name]);
                NSString *layoutName = [layout.lowercaseString stringByReplacingOccurrencesOfString:@" " withString:@""];
                NSString *sizeName = [size componentsSeparatedByString:@"##"].firstObject.lowercaseString;
                if (NSWindow *w = getenv("ADIFLINT_SNAPSHOT_DIR") ? shown(@"aids").window : nil)
                    snapshot(w, [NSString stringWithFormat:@"lang-aids-%@-%@", layoutName, sizeName].UTF8String);
            }
        choose(@"Small");
        choose(@"List");
        if (NSSegmentedControl *styles = (NSSegmentedControl *)shown(@"map.operatingstyle")) {
            [styles setSelected:NO forSegment:0];
            [styles sendAction:styles.action to:styles.target];
            pump(0.5);
        }
    }
    for (const auto &[w, list] : untranslated)
        for (const std::string &t : list) std::printf("UNTRANSLATED [%s] %s\n", w.c_str(), t.c_str());
    for (const auto &[w, k] : overlapping)
        if (k) std::printf("OVERLAP [%s] %d\n", w.c_str(), k);
    for (const auto &[w, list] : clipped)
        for (const std::string &t : list) std::printf("CLIPPED [%s] %s\n", w.c_str(), t.c_str());
    for (const auto &[w, list] : shortened)
        for (const std::string &t : list) std::printf("SHORTENED [%s] %s\n", w.c_str(), t.c_str());
}

}  // namespace languagereport
