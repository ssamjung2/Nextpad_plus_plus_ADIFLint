// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The fixture's windows and panels: New QSO's controls and lookup line, QSO Details' facts, a panel shown from the Panels menu, what
// the plugin last said to VoiceOver; a window by its title or identifier, a panel asked of the panel (its view, whether it shows,
// the console holding it, its frame's actions); and the key window and the window asked in front, as the plugin sees them. The
// declarations are in Harness.h.

#import "Harness.h"

#pragma mark - New QSO, QSO Details and the Panels menu

NSTextField *qsoControl(NSWindow *w, NSString *name) {
    NSGridView *grid = findGrid(panelView(w));
    for (NSInteger r = 0; r < grid.numberOfRows; ++r) {
        NSTextField *label = (NSTextField *)[grid cellAtColumnIndex:0 rowIndex:r].contentView;
        if ([label.stringValue isEqualToString:name]) return (NSTextField *)[grid cellAtColumnIndex:1 rowIndex:r].contentView;
    }
    return nil;
}

NSWindow *qsoWindow() {
    for (NSWindow *w in NSApp.windows)
        if ([w.title isEqualToString:@"QSO"]) return w;
    return nil;
}

NSStackView *lookupRow(NSWindow *w) {
    NSMutableArray *stacks = [NSMutableArray array];
    collect(panelView(w), NSStackView.class, stacks);
    for (NSStackView *s in stacks) {
        NSArray *v = s.arrangedSubviews;
        if (v.count >= 2 && [v[0] isKindOfClass:NSTextField.class] && [((NSTextField *)v[0]).stringValue isEqualToString:@"Look up:"])
            return s;
    }
    return nil;
}
std::string lookupInfo(NSWindow *w, NSString *grid) {
    NSGridView *g = (NSGridView *)viewWithIdentifier(panelView(w), grid);
    if (!g) return "(no lookup facts)";
    std::string out;
    for (NSInteger r = 0; r < g.numberOfRows; ++r) {
        NSTextField *name = (NSTextField *)[g cellAtColumnIndex:0 rowIndex:r].contentView,
                    *value = (NSTextField *)[g cellAtColumnIndex:1 rowIndex:r].contentView;
        std::string n = [name isKindOfClass:NSTextField.class] ? name.stringValue.UTF8String : "";
        std::string v = [value isKindOfClass:NSTextField.class] ? value.stringValue.UTF8String : "";
        out += (out.empty() ? "" : " | ") + (n.empty() ? v : n + ": " + v);
    }
    return out;
}

void openPanel(NSString *panel) {
    for (NSWindow *w in NSApp.windows)  // shown already: the menu would hide it
        if ([w respondsToSelector:NSSelectorFromString(@"panelId")] && [[w valueForKey:@"panelId"] isEqual:panel] && panelShown(w)) return;
    NSMenuItem *show = nil;
    std::function<void(NSMenu *)> seek = [&](NSMenu *m) {
        for (NSMenuItem *mi in m.itemArray) {
            if ([mi.identifier isEqualToString:[@"org.nextpad.adiflint.panels." stringByAppendingString:panel]]) show = mi;
            if (mi.submenu) seek(mi.submenu);
        }
    };
    seek(NSApp.mainMenu);
    if (show) [show.menu performActionForItemAtIndex:[show.menu indexOfItem:show]];
}

NSWindow *showPanel(NSString *panel, NSString *title) {
    for (NSWindow *w in NSApp.windows)
        if ([w.title isEqualToString:title] && panelShown(w)) return w;
    openPanel(panel);
    pump(0.3);
    for (NSWindow *w in NSApp.windows)
        if ([w.title isEqualToString:title] && panelShown(w)) return w;
    return nil;
}

std::string lastAnnounced() {
    Class pane = NSClassFromString(@"ADIFToolPane");
    SEL record = NSSelectorFromString(@"lastAnnouncedForTests");
    if (![pane respondsToSelector:record]) return "(no record)";
    NSString *said = ((NSString * (*)(id, SEL))objc_msgSend)(pane, record);
    return said ? said.UTF8String : "";
}

std::string detailsFacts() {
    auto details = []() -> NSWindow * {
        for (NSWindow *w in NSApp.windows)
            if ([w.title isEqualToString:@"QSO Details"] && panelShown(w)) return w;
        return nil;
    };
    NSWindow *dw = details();
    if (!dw) {
        NSMenuItem *show = nil;
        std::function<void(NSMenu *)> seek = [&](NSMenu *m) {
            for (NSMenuItem *mi in m.itemArray) {
                if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.panels.qsodetails"]) show = mi;
                if (mi.submenu) seek(mi.submenu);
            }
        };
        seek(NSApp.mainMenu);
        if (show) [show.menu performActionForItemAtIndex:[show.menu indexOfItem:show]];
        pump(0.3);
        dw = details();
    }
    return dw ? lookupInfo(dw, @"qsodetails.facts") : std::string("(no QSO Details)");
}

#pragma mark - Windows and panels

NSWindow *windowTitled(NSString *title) {
    for (NSWindow *w in NSApp.windows)
        if ([w.title isEqualToString:title]) return w;
    return nil;
}

NSWindow *windowIdentified(NSString *ident) {
    for (NSWindow *w in NSApp.windows)
        if ([w.identifier isEqualToString:ident]) return w;
    return nil;
}

NSViewController *panelController(NSWindow *w) {
    for (NSViewController *vc in windowIdentified(@"console.window").contentViewController.childViewControllers)
        if (w && [vc.title isEqualToString:w.title]) return vc;
    return nil;
}

NSView *panelView(NSWindow *w) {
    NSViewController *vc = panelController(w);
    return vc ? vc.view : w.contentView;
}

bool panelShown(NSWindow *w) {
    return panelController(w) ? windowIdentified(@"console.window").visible : w.visible;
}

NSWindow *consoleOf(NSWindow *w) {
    NSViewController *vc = panelController(w);
    return vc ? vc.parentViewController.view.window : nil;
}

bool frameAction(NSWindow *w, NSString *action) {
    if (!consoleOf(w)) return false;
    NSView *frame = panelView(w);
    while (frame && ![NSStringFromClass(frame.class) isEqualToString:@"ADIFConsoleFrame"]) frame = frame.superview;
    NSPopUpButton *more = frame ? (NSPopUpButton *)viewWithIdentifier(frame, @"frame.actions") : nil;
    [more.menu.delegate menuNeedsUpdate:more.menu];  // as when it opens
    for (NSMenuItem *mi in more.menu.itemArray)
        if ([mi.identifier isEqualToString:action] && mi.enabled) {
            [more.menu performActionForItemAtIndex:[more.menu indexOfItem:mi]];
            pump(0.4);
            return true;
        }
    return false;
}

NSMenuItem *logbookItem(NSView *pane, NSString *menu, NSString *item) {
    NSMenu *m = nil;
    for (NSToolbarItem *t in pane.window.toolbar.items)
        if ([t.itemIdentifier isEqualToString:[@"log.toolbar." stringByAppendingString:menu]])
            m = [t isKindOfClass:NSMenuToolbarItem.class] ? ((NSMenuToolbarItem *)t).menu : t.menuFormRepresentation.submenu;
    if (!m) {
        NSView *frame = pane;
        while (frame && ![NSStringFromClass(frame.class) isEqualToString:@"ADIFConsoleFrame"]) frame = frame.superview;
        NSPopUpButton *more = frame ? (NSPopUpButton *)viewWithIdentifier(frame, @"frame.actions") : nil;
        [more.menu.delegate menuNeedsUpdate:more.menu];  // as when it opens
        for (NSMenuItem *mi in more.menu.itemArray)
            if ([mi.identifier isEqualToString:[@"log.menu." stringByAppendingString:menu]]) m = mi.submenu;
    }
    [m.delegate menuNeedsUpdate:m];
    for (NSMenuItem *mi in m.itemArray)
        if ([mi.identifier isEqualToString:item]) return mi;
    return nil;
}

bool logbookCommand(NSView *pane, NSString *menu, NSString *item) {
    NSMenuItem *mi = logbookItem(pane, menu, item);
    if (!mi.enabled) return false;
    [mi.menu performActionForItemAtIndex:[mi.menu indexOfItem:mi]];
    return true;
}

bool openInNewWindow(NSWindow *w) { return frameAction(w, @"frame.actions.newwindow") && w.visible && !consoleOf(w); }

#pragma mark - The key window and the window asked in front

static NSWindow *gKeyWindow;  // the window keyWindowIs gives, while it gives one
@interface NSApplication (HarnessKey)
@end
@implementation NSApplication (HarnessKey)
- (NSWindow *)harness_keyWindow {
    return gKeyWindow ?: [self harness_keyWindow];  // NSApplication's own: the two are exchanged
}
@end
void keyWindowIs(NSWindow *w) {
    static bool exchanged = false;
    gKeyWindow = w;
    if ((w != nil) == exchanged) return;
    exchanged = w != nil;
    method_exchangeImplementations(class_getInstanceMethod(NSApplication.class, @selector(keyWindow)),
                                   class_getInstanceMethod(NSApplication.class, @selector(harness_keyWindow)));
}

__weak NSWindow *gAskedFront;
@interface NSWindow (HarnessFront)
@end
@implementation NSWindow (HarnessFront)
- (void)harness_makeKeyAndOrderFront:(id)sender {
    gAskedFront = self;
    [self harness_makeKeyAndOrderFront:sender];  // NSWindow's own: the two are exchanged
}
@end
void watchFront() {
    static bool exchanged = false;
    if (!exchanged)
        method_exchangeImplementations(class_getInstanceMethod(NSWindow.class, @selector(makeKeyAndOrderFront:)),
                                       class_getInstanceMethod(NSWindow.class, @selector(harness_makeKeyAndOrderFront:)));
    exchanged = true;
    gAskedFront = nil;
}

std::vector<std::string> qsoRowNames(NSWindow *w) {  // asked of the panel, as qsoControl does
    std::vector<std::string> out;
    NSGridView *grid = findGrid(panelView(w));
    for (NSInteger r = 0; r < grid.numberOfRows; ++r)
        out.push_back(((NSTextField *)[grid cellAtColumnIndex:0 rowIndex:r].contentView).stringValue.UTF8String);
    return out;
}

