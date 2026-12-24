// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The fixture's views: finding views and their texts (tables, buttons, popups, labels, a view by its identifier, the review tables'
// rows), a window's toolbar items (clicked, its overflow menu), the Interactive Map's controls wherever they are and its More menu,
// the overlap check, and the stand-in for a drag in progress. The declarations are in Harness.h.

#import "Harness.h"

#pragma mark - Views and their texts

NSTableView *findTable(NSView *v) {
    if ([v isKindOfClass:NSTableView.class]) return (NSTableView *)v;
    for (NSView *s in v.subviews)
        if (NSTableView *t = findTable(s)) return t;
    return nil;
}

NSString *findTitle(NSView *v) {
    for (NSView *s in v.subviews)
        if ([s isKindOfClass:NSTextField.class] && ((NSTextField *)s).font.pointSize > NSFont.smallSystemFontSize &&
            !((NSTextField *)s).editable)
            return ((NSTextField *)s).stringValue;
    return @"";
}

NSString *cell(NSTableView *t, NSInteger row, NSString *column) {
    NSTableColumn *col = [t tableColumnWithIdentifier:column];
    NSView *v = [t.delegate tableView:t viewForTableColumn:col row:row];
    return [v isKindOfClass:NSTextField.class] ? ((NSTextField *)v).stringValue : @"";
}

NSGridView *findGrid(NSView *v) {
    if ([v isKindOfClass:NSGridView.class]) return (NSGridView *)v;
    for (NSView *s in v.subviews)
        if (NSGridView *g = findGrid(s)) return g;
    return nil;
}

NSButton *findButton(NSView *v, NSString *title) {
    if ([v isKindOfClass:NSButton.class] && [((NSButton *)v).title isEqualToString:title]) return (NSButton *)v;
    for (NSView *s in v.subviews)
        if (NSButton *b = findButton(s, title)) return b;
    return nil;
}

NSTextField *summaryLabel(NSView *v) {
    for (NSView *s in v.subviews)
        if ([s isKindOfClass:NSTextField.class] && !((NSTextField *)s).editable && ((NSTextField *)s).maximumNumberOfLines == 4)
            return (NSTextField *)s;
    return nil;
}

NSPopUpButton *findPopupWith(NSView *v, NSString *item) {
    if ([v isKindOfClass:NSPopUpButton.class] && [(NSPopUpButton *)v itemWithTitle:item]) return (NSPopUpButton *)v;
    for (NSView *s in v.subviews)
        if (NSPopUpButton *p = findPopupWith(s, item)) return p;
    return nil;
}

NSPopUpButton *findPopup(NSView *v) {
    if ([v isKindOfClass:NSPopUpButton.class]) return (NSPopUpButton *)v;
    for (NSView *s in v.subviews)
        if (NSPopUpButton *p = findPopup(s)) return p;
    return nil;
}

NSSwitch *toggleBeside(NSView *v, NSString *title) {
    if ([v isKindOfClass:NSTextField.class] && [((NSTextField *)v).stringValue isEqualToString:title])
        // A settingRow's name: the switch is its row's; else its superview's.
        for (NSView *sibling in (settingRowName(settingRowOf(v)) == v ? settingRowOf(v) : v.superview).subviews)
            if ([sibling isKindOfClass:NSSwitch.class]) return (NSSwitch *)sibling;
    for (NSView *child in v.subviews)
        if (NSSwitch *found = toggleBeside(child, title)) return found;
    return nil;
}

NSButton *infoButtonIn(NSView *v) {
    // VoiceOver's name for it: "More information", with " about {setting}" when it is named.
    if ([v isKindOfClass:NSButton.class] && [v.accessibilityLabel hasPrefix:@"More information"]) return (NSButton *)v;
    for (NSView *child in v.subviews)
        if (NSButton *found = infoButtonIn(child)) return found;
    return nil;
}

NSString *labelContaining(NSView *v, NSString *text) {
    if (v.hidden || [v isKindOfClass:NSTableView.class]) return nil;  // a table's cells aren't labels
    if ([v.identifier isEqualToString:@"map.contact.title"]) return nil;  // the Map's contact title repeats its description's subject
    if ([v isKindOfClass:NSTextField.class] && [((NSTextField *)v).stringValue containsString:text]) return ((NSTextField *)v).stringValue;
    for (NSView *s in v.subviews)
        if (NSString *found = labelContaining(s, text)) return found;
    return nil;
}

NSString *labelWithLines(NSView *v, NSInteger lines) {
    for (NSView *s in v.subviews)
        if ([s isKindOfClass:NSTextField.class] && !((NSTextField *)s).editable && ((NSTextField *)s).maximumNumberOfLines == lines)
            return ((NSTextField *)s).stringValue;
    return @"";
}

std::vector<std::string> reviewRows(NSTableView *t) {
    std::vector<std::string> out;
    NSInteger n = [t.dataSource numberOfRowsInTableView:t];
    for (NSInteger r = 0; r < n; ++r) {
        auto text = [&](NSString *col) {
            NSView *v = [t.delegate tableView:t viewForTableColumn:[t tableColumnWithIdentifier:col] row:r];
            return str(((NSTextField *)v).stringValue);
        };
        out.push_back(text(@"record") + " " + text(@"call") + " " + text(@"field") + "=" + text(@"value"));
    }
    return out;
}

bool hasRow(const std::vector<std::string> &rows, const std::string &row) {
    return std::find(rows.begin(), rows.end(), row) != rows.end();
}

void collect(NSView *v, Class cls, NSMutableArray *out) {
    if ([v isKindOfClass:cls]) [out addObject:v];
    for (NSView *s in v.subviews) collect(s, cls, out);
}

NSView *viewWithIdentifier(NSView *v, NSString *ident) {
    if ([v.identifier isEqualToString:ident]) return v;
    for (NSView *s in v.subviews)
        if (NSView *f = viewWithIdentifier(s, ident)) return f;
    return nil;
}

#pragma mark - Toolbars

NSToolbarItem *toolbarItem(NSWindow *w, NSString *ident, NSToolbarItemGroup **group, NSInteger *index) {
    for (NSToolbarItem *item in w.toolbar.items) {
        if ([item.itemIdentifier isEqualToString:ident]) return item;
        if (![item isKindOfClass:NSToolbarItemGroup.class]) continue;
        NSArray<NSToolbarItem *> *buttons = ((NSToolbarItemGroup *)item).subitems;
        for (NSUInteger i = 0; i < buttons.count; ++i)
            if ([buttons[i].itemIdentifier isEqualToString:ident]) {
                if (group) *group = (NSToolbarItemGroup *)item;
                if (index) *index = (NSInteger)i;
                return buttons[i];
            }
    }
    return nil;
}

bool clickToolbarItem(NSWindow *w, NSString *ident) {
    NSToolbarItemGroup *group = nil;
    NSInteger at = -1;
    NSToolbarItem *item = toolbarItem(w, ident, &group, &at);
    if (!item) return false;
    if (!group) return [NSApp sendAction:item.action to:item.target from:item], true;
    // The segment as VoiceOver and a click reach it: AppKit draws a group's buttons in the title bar (NSToolbarItemGroupPickerView,
    // macOS 27.2), each an accessibility checkbox named by its button's label; pressing it turns it over and sends the group's action
    // (its return says NO all the same).
    id segment = nil;
    std::function<void(id)> seek = [&](id el) {
        if (segment || !el) return;
        if ([el respondsToSelector:@selector(accessibilityRole)] && [[el accessibilityRole] isEqual:NSAccessibilityCheckBoxRole] &&
            [[el accessibilityLabel] isEqual:item.label])
            segment = el;
        if ([el respondsToSelector:@selector(accessibilityChildren)])
            for (id k in [el accessibilityChildren]) seek(k);
    };
    std::function<void(NSView *)> pickers = [&](NSView *v) {
        if ([NSStringFromClass(v.class) hasPrefix:@"NSToolbarItemGroupPicker"]) seek(v);
        for (NSView *k in v.subviews) pickers(k);
    };
    bool drawn = w.visible;
    if (@available(macOS 12.0, *)) drawn = drawn && group.visible;  // in the toolbar, not its overflow menu (12.0)
    if (drawn) pickers(w.contentView.superview);
    if (segment) {
        [segment accessibilityPerformPress];
        return true;
    }
    [group setSelected:![group isSelectedAtIndex:at] atIndex:at];
    [NSApp sendAction:group.action to:group.target from:group];
    return true;
}

std::vector<std::string> toolbarOverflow(NSWindow *w) {
    // The button: an accessibility pop-up button in the title bar (_NSToolbarClippedItemsIndicatorCell, "more toolbar items", in
    // NSToolbarClippedItemsIndicatorViewer: macOS 27.2).
    id button = nil;
    std::function<void(id)> seek = [&](id el) {
        if (button || !el) return;
        if ([el respondsToSelector:@selector(accessibilityRole)] && [[el accessibilityRole] isEqual:NSAccessibilityPopUpButtonRole])
            button = el;
        if ([el respondsToSelector:@selector(accessibilityChildren)])
            for (id k in [el accessibilityChildren]) seek(k);
    };
    std::function<void(NSView *)> viewers = [&](NSView *v) {
        if ([NSStringFromClass(v.class) hasPrefix:@"NSToolbarClippedItemsIndicator"] && !v.hiddenOrHasHiddenAncestor) seek(v);
        for (NSView *k in v.subviews) viewers(k);
    };
    if (w.visible) viewers(w.contentView.superview);
    __block std::vector<std::string> out;
    if (!button) return out;
    __block bool seen = false;
    id observer = [NSNotificationCenter.defaultCenter addObserverForName:NSMenuDidBeginTrackingNotification object:nil queue:nil
                                                              usingBlock:^(NSNotification *note) {
        NSMenu *menu = note.object;
        if (seen) return;
        seen = true;
        for (NSMenuItem *mi in menu.itemArray) {
            if (mi.isSeparatorItem) continue;
            std::string line = mi.title.UTF8String ?: "";
            if (NSMenu *sub = mi.submenu) {
                [sub.delegate menuNeedsUpdate:sub];
                line += " >";
                for (NSUInteger i = 0; i < sub.itemArray.count; ++i)
                    line += std::string(i ? " | " : " ") + (sub.itemArray[i].title.UTF8String ?: "");
            }
            out.push_back(line);
        }
        // Closed once it tracks (a menu's tracking runs the run loop in its own mode).
        NSTimer *close = [NSTimer timerWithTimeInterval:0.1 repeats:NO block:^(NSTimer *) { [menu cancelTrackingWithoutAnimation]; }];
        [NSRunLoop.mainRunLoop addTimer:close forMode:NSRunLoopCommonModes];
    }];
    [button accessibilityPerformPress];
    bool *opened = &seen;  // (a __block variable isn't captured by a lambda)
    waitUntil([opened] { return *opened; }, 2);
    pump(0.2);
    [NSNotificationCenter.defaultCenter removeObserver:observer];
    return out;
}

#pragma mark - The controls and More menu of the Map

NSToolbar *toolbarOfMap() {
    NSWindow *w = windowIdentified(@"map.window");
    if (!w || !panelController(w)) return w.toolbar;
    NSToolbar *t = consoleOf(w).toolbar;
    return [t.identifier isEqualToString:@"map.view.toolbar"] ? t : nil;
}

NSView *consoleControl(NSString *ident) {
    NSToolbar *t = windowIdentified(@"console.window").toolbar;
    if (!t || [t.identifier isEqualToString:@"map.view.toolbar"]) return nil;  // the World Map view's: the Map's own (mapControl)
    for (NSToolbarItem *item in t.items)
        if (NSView *v = item.view ? viewWithIdentifier(item.view, ident) : nil) return v;
    return nil;
}

NSView *mapControl(NSString *ident) {
    NSWindow *w = windowIdentified(@"map.window");
    NSView *root = w ? panelView(w) : nil;  // the Map's content: its own window's, or its frame's in the console
    if (NSView *v = root ? viewWithIdentifier(root, ident) : nil) return v;
    for (NSToolbarItem *item in toolbarOfMap().items) {  // none in a frame, whose row holds the toolbar's controls
        if ([item isKindOfClass:NSSearchToolbarItem.class]) {
            NSSearchField *f = ((NSSearchToolbarItem *)item).searchField;
            if ([f.identifier isEqualToString:ident]) return f;
        } else if (NSView *v = item.view ? viewWithIdentifier(item.view, ident) : nil) return v;
    }
    return consoleControl(ident);  // the operating styles, the Map's, in the Activation view's toolbar
}

NSMenuItem *moreItem(NSString *ident) {
    NSWindow *w = windowIdentified(@"map.window");
    NSMenu *menu = nil;
    if (NSToolbar *t = toolbarOfMap()) {
        for (NSToolbarItem *item in t.items)
            if ([item.itemIdentifier isEqualToString:@"map.more"] && [item isKindOfClass:NSMenuToolbarItem.class])
                menu = ((NSMenuToolbarItem *)item).menu;
    } else if (w) {
        menu = ((NSPopUpButton *)viewWithIdentifier(panelView(w), @"map.more")).menu;  // the frame's row's
    }
    if (!menu) return nil;
    [menu.delegate menuNeedsUpdate:menu];  // as when it opens
    std::function<NSMenuItem *(NSMenu *)> seek = [&](NSMenu *m) -> NSMenuItem * {
        for (NSMenuItem *mi in m.itemArray) {
            if ([mi.identifier isEqualToString:ident]) {
                [mi.submenu.delegate menuNeedsUpdate:mi.submenu];  // its own items too, as when it opens
                return mi;
            }
            if (mi.submenu) {
                [mi.submenu.delegate menuNeedsUpdate:mi.submenu];  // as when it opens (Panels: Show or Hide each)
                if (NSMenuItem *f = seek(mi.submenu)) return f;
            }
        }
        return nil;
    };
    return seek(menu);
}

bool chooseMore(NSString *ident) {
    NSMenuItem *mi = moreItem(ident);
    if (!mi || !mi.menu) return false;
    [mi.menu performActionForItemAtIndex:[mi.menu indexOfItem:mi]];
    pump(0.2);
    return true;
}

#pragma mark - Layout

NSRect visibleInWindow(NSView *v) {
    NSRect r = [v convertRect:v.bounds toView:nil];
    for (NSView *p = v.superview; p; p = p.superview)
        if ([p isKindOfClass:NSClipView.class]) r = NSIntersectionRect(r, [p convertRect:p.bounds toView:nil]);
    return r;
}

int overlaps(NSView *root) {
    NSMutableArray *controls = [NSMutableArray array];
    collect(root, NSControl.class, controls);
    int n = 0;
    for (NSUInteger i = 0; i < controls.count; ++i)
        for (NSUInteger j = i + 1; j < controls.count; ++j) {
            NSView *a = controls[i], *b = controls[j];
            if (a.isHiddenOrHasHiddenAncestor || b.isHiddenOrHasHiddenAncestor || [a isDescendantOf:b] || [b isDescendantOf:a]) continue;
            // Overlay scroll bars are drawn over their content by design.
            if ([a isKindOfClass:NSScroller.class] || [b isKindOfClass:NSScroller.class]) continue;
            if (!a.window || a.superview.hidden || b.superview.hidden) continue;
            NSRect ra = visibleInWindow(a), rb = visibleInWindow(b);
            if (NSIsEmptyRect(ra) || NSIsEmptyRect(rb)) continue;
            if (NSWidth(NSIntersectionRect(ra, rb)) > 1 && NSHeight(NSIntersectionRect(ra, rb)) > 1) {
                ++n;
                if (getenv("ADIFLINT_DEBUG_OVERLAPS"))
                    std::printf("  overlap: %s %s %s / %s %s %s\n", NSStringFromClass([a class]).UTF8String, NSStringFromRect(ra).UTF8String,
                                ([a isKindOfClass:NSButton.class] ? ((NSButton *)a).title : a.identifier).UTF8String,
                                NSStringFromClass([b class]).UTF8String, NSStringFromRect(rb).UTF8String,
                                ([b isKindOfClass:NSButton.class] ? ((NSButton *)b).title : b.identifier).UTF8String);
            }
        }
    return n;
}

#pragma mark - Lists and the stand-in for a drag

NSInteger tableRowNamed(NSTableView *t, NSString *name) {
    NSInteger n = [t.dataSource numberOfRowsInTableView:t];
    for (NSInteger r = 0; r < n; ++r) {
        NSView *v = [t.delegate tableView:t viewForTableColumn:[t tableColumnWithIdentifier:@"name"] row:r];
        if ([((NSTextField *)v).stringValue isEqualToString:name]) return r;
    }
    return -1;
}

bool contains(const std::vector<std::string> &v, const char *x) { return std::find(v.begin(), v.end(), x) != v.end(); }

@implementation FakeDrag
@end

