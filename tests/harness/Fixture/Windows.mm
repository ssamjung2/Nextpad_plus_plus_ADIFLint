// SPDX-License-Identifier: GPL-3.0-or-later

// Windows and panels: a window by its title or identifier, a panel asked of the panel (its view, whether it shows, the console
// holding it), a panel shown from the Panels menu, New QSO's controls and lookup line, QSO Details' facts, and the key window and
// the window asked in front, as the plugin sees them.

#import "Harness.h"

// The New QSO window's control for a field (its view asked of the panel: in the console its window has none).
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

// The New QSO "Look up:" row (label and popup) and the line under it.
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
// A lookup's facts, "Name: fact" each, " | " between: QSO Details' (`qsodetails.facts`), or New QSO's
// message (`qso.facts`).
std::string lookupInfo(NSWindow *w, NSString *grid) {
    NSGridView *g = (NSGridView *)viewWithIdentifier(panelView(w), grid);
    if (!g) return "(no lookup facts)";
    std::string out;
    for (NSInteger r = 0; r < g.numberOfRows; ++r) {
        NSTextField *name = (NSTextField *)[g cellAtColumnIndex:0 rowIndex:r].contentView, *value = (NSTextField *)[g cellAtColumnIndex:1 rowIndex:r].contentView;
        std::string n = [name isKindOfClass:NSTextField.class] ? name.stringValue.UTF8String : "";
        std::string v = [value isKindOfClass:NSTextField.class] ? value.stringValue.UTF8String : "";
        out += (out.empty() ? "" : " | ") + (n.empty() ? v : n + ": " + v);
    }
    return out;
}

// A panel shown from the Panels menu ("clocks", "contactmap"...), as a person would; then its window (shown asked of the panel: in
// the console its window is hidden). The same item again hides it.
NSWindow *showPanel(NSString *panel, NSString *title) {
    for (NSWindow *w in NSApp.windows)  // shown already: the menu would hide it
        if ([w.title isEqualToString:title] && panelShown(w)) return w;
    NSMenuItem *show = nil;
    std::function<void(NSMenu *)> seek = [&](NSMenu *m) {
        for (NSMenuItem *mi in m.itemArray) {
            if ([mi.identifier isEqualToString:[@"org.nextpad.adiflint.panels." stringByAppendingString:panel]]) show = mi;
            if (mi.submenu) seek(mi.submenu);
        }
    };
    seek(NSApp.mainMenu);
    if (show) [show.menu performActionForItemAtIndex:[show.menu indexOfItem:show]];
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

// The lookup's facts, where they are now: QSO Details (opened from the Panels menu when it isn't;
// it works them out while it is open).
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

// A panel's view controller while the console holds it (PanelHost.h): a child of the console window's, titled as its panel is.
// Its own window then has no content and says it is hidden (G2), so a check asks the panel, not the window. None while the
// panel is in its own window, or for a window that is no panel's.
NSViewController *panelController(NSWindow *w) {
    for (NSViewController *vc in windowIdentified(@"console.window").contentViewController.childViewControllers)
        if (w && [vc.title isEqualToString:w.title]) return vc;
    return nil;
}

// A panel's view, asked of the panel: its view controller's while the console holds it (behind a tab too), else its window's
// content (in its own window, its view controller's view; a window that is no panel's, its content view).
NSView *panelView(NSWindow *w) {
    NSViewController *vc = panelController(w);
    return vc ? vc.view : w.contentView;
}

// Whether a panel shows, asked of the panel: in the console (its frame, or behind a tab) while the console holds it, else its own
// window's answer.
bool panelShown(NSWindow *w) {
    return panelController(w) ? windowIdentified(@"console.window").visible : w.visible;
}

// The window a panel is docked in, asked of the panel: in the console, its view controller's parent's (its own window then has no
// content, G2); else none.
NSWindow *consoleOf(NSWindow *w) {
    NSViewController *vc = panelController(w);
    return vc ? vc.parentViewController.view.window : nil;
}

// The window the plugin is told is key while keyWindowIs gives one (the harness's application is never active, so it has none): a
// check of the field being typed in, which the console finds in the key window.
static NSWindow *gKeyWindow;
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

// The window last asked to come in front as the key window (makeKeyAndOrderFront:), from when watchFront() is first called. The harness's
// application is never active, so no window becomes key, and how the window server orders its windows can change with what else is on
// the screen: what the plugin asks for is what is checked.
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

std::vector<std::string> qsoRowNames(NSWindow *w) {  // New QSO's, asked of the panel (qsoControl)
    std::vector<std::string> out;
    NSGridView *grid = findGrid(panelView(w));
    for (NSInteger r = 0; r < grid.numberOfRows; ++r)
        out.push_back(((NSTextField *)[grid cellAtColumnIndex:0 rowIndex:r].contentView).stringValue.UTF8String);
    return out;
}

