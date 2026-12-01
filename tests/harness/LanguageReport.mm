// SPDX-License-Identifier: GPL-3.0-or-later

// The language report (ADIFLINT_TEST_LANG_REPORT; tools/lang-report.sh and the lang_layout test read it): every command run and every
// window it opens visited, the families' popups and the Map's panels too, listing each text the language's table didn't change
// (UNTRANSLATED), controls overlapping (OVERLAP) and text cut short (CLIPPED). A window's toolbar too: its items' names, titles,
// tooltips and menu forms, and the controls it draws in the title bar; the Operating Console's again at its least size; a window's
// title AppKit shortens there for the toolbar's items is said apart (SHORTENED, not a failure). Its own mode, as one sweep over every
// window.
//
// Modes:    the language report only (after the shell's menu sections); the run then ends, exit 0, with no tear-down.

#import "Harness.h"
#import "Parts.h"

namespace languagereport {

#pragma mark - Every window in a language

// Language report (ADIFLINT_TEST_LANG_REPORT, with ADIFLINT_TEST_HOST_LANGUAGE and
// ADIFLINT_LANG_DIR; tools/lang-report.sh): every window in that language, the texts
// in them a table didn't change, and any overlaps. No other checks run.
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
                        out.insert(std::string(f.stringValue.UTF8String) + " (" + std::to_string((int)need) + " > " + std::to_string((int)NSWidth(f.frame)) + ")");
                }
            }
            return;
        }
        if ([v isKindOfClass:NSTableView.class]) return;
        NSString *t = nil;
        if ([v isKindOfClass:NSPopUpButton.class]) t = ((NSPopUpButton *)v).titleOfSelectedItem;
        else if ([v isKindOfClass:NSButton.class]) t = ((NSButton *)v).title;
        else if ([v isKindOfClass:NSTextField.class]) {
            NSTextField *f = (NSTextField *)v;
            if (!f.editable && !f.cell.wraps && f.maximumNumberOfLines <= 1) t = f.stringValue;
            if ([f.toolTip isEqualToString:t]) t = nil;  // cut short by design, all of it in its tooltip
        }
        CGFloat need = v.intrinsicContentSize.width;
        // An icon alone shows no title (it is the accessibility label): it only has to fit its button.
        if ([v isKindOfClass:NSButton.class] && ![v isKindOfClass:NSPopUpButton.class] && ((NSButton *)v).imagePosition == NSImageOnly && ((NSButton *)v).image)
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
            for (NSString *ident in @[ @"map.display.open", @"map.filter.more" ])
                if (NSButton *b = (NSButton *)viewWithIdentifier(w.contentView, ident)) {
                    NSString *pageWas = settingsPageShown() ?: @"station";  // Map Display opens Settings at its page: the one before put back
                    [b performClick:nil];
                    pump(0.2);
                    visit();
                    if ([ident isEqualToString:@"map.display.open"]) showSettingsPage(pageWas);
                }
        }
        if (const char *dir = getenv("ADIFLINT_SNAPSHOT_DIR"))
            for (NSWindow *w in NSApp.windows)
                if (w.visible && dir) snapshot(w, ("lang-" + std::to_string(i)).c_str());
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
