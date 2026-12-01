// SPDX-License-Identifier: GPL-3.0-or-later

// Finding views, their texts and their layout: tables, buttons, popups, labels, a view by its identifier, the review tables' rows,
// and the overlap check; and the stand-in for a drag in progress.

#import "Harness.h"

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

NSTextField *summaryLabel(NSView *v) {  // the wrapping label under the grid
    for (NSView *s in v.subviews)
        if ([s isKindOfClass:NSTextField.class] && !((NSTextField *)s).editable && ((NSTextField *)s).maximumNumberOfLines == 4)
            return (NSTextField *)s;
    return nil;
}

// The popup offering `item` (a window can have several).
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

// A visible label containing `text`, or nil.
// The switch in the row of the setting named `title` (a toggle row: its name, then its switch).
NSSwitch *toggleBeside(NSView *v, NSString *title) {
    if ([v isKindOfClass:NSTextField.class] && [((NSTextField *)v).stringValue isEqualToString:title])
        for (NSView *sibling in (settingRowName(settingRowOf(v)) == v ? settingRowOf(v) : v.superview).subviews)  // a settingRow's name: its row's
            if ([sibling isKindOfClass:NSSwitch.class]) return (NSSwitch *)sibling;
    for (NSView *child in v.subviews)
        if (NSSwitch *found = toggleBeside(child, title)) return found;
    return nil;
}

// The ? beside a card's explanation (its details are in a popover).
NSButton *infoButtonIn(NSView *v) {
    if ([v isKindOfClass:NSButton.class] && [v.accessibilityLabel isEqualToString:@"More information"]) return (NSButton *)v;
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

NSString *labelWithLines(NSView *v, NSInteger lines) {  // the status label (wrapping, N lines)
    for (NSView *s in v.subviews)
        if ([s isKindOfClass:NSTextField.class] && !((NSTextField *)s).editable && ((NSTextField *)s).maximumNumberOfLines == lines)
            return ((NSTextField *)s).stringValue;
    return @"";
}

// The review table as "record CALL FIELD=value" strings.
std::vector<std::string> reviewRows(NSTableView *t) {
    std::vector<std::string> out;
    NSInteger n = [t.dataSource numberOfRowsInTableView:t];
    for (NSInteger r = 0; r < n; ++r) {
        auto text = [&](NSString *col) {
            NSView *v = [t.delegate tableView:t viewForTableColumn:[t tableColumnWithIdentifier:col] row:r];
            return std::string(((NSTextField *)v).stringValue.UTF8String);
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

// A view's area in window coordinates, clipped by the scroll views it is in:
// table rows scrolled out of sight are hidden, not overlapping.
NSRect visibleInWindow(NSView *v) {
    NSRect r = [v convertRect:v.bounds toView:nil];
    for (NSView *p = v.superview; p; p = p.superview)
        if ([p isKindOfClass:NSClipView.class]) r = NSIntersectionRect(r, [p convertRect:p.bounds toView:nil]);
    return r;
}

// Overlapping controls are the symptom of a broken layout: no two sibling
// controls in a window may intersect.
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
                                ([a isKindOfClass:NSButton.class] ? ((NSButton *)a).title : a.identifier).UTF8String, NSStringFromClass([b class]).UTF8String,
                                NSStringFromRect(rb).UTF8String, ([b isKindOfClass:NSButton.class] ? ((NSButton *)b).title : b.identifier).UTF8String);
            }
        }
    return n;
}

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

