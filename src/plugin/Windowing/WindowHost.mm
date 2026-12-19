// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The window host: see WindowHost.h. Its parts: the two host classes (this file's own: callers hold the window makeHost returns, an
// NSWindow that is an ADIFWindowHost, and ask for a panel or a floating one by its kind), what both are (ADIF_WINDOW_HOST), and
// makeHost.
#import "Windowing/WindowHost.h"

#import "UI/Theme.h"
#import "Windowing/Panels.h"
#import "Windowing/WindowFrames.h"

// The NSPanel a host of kind Panel or FloatingPanel is: the Static Map's, QSO Details' and “Elmer” Operating Aids' windows, and the
// Record Panel's own window on a Nextpad++ whose docking manager can't hold it (before 1.0.3).
@interface ADIFHostPanel : NSPanel <ADIFWindowHost>
@property(nonatomic, copy) BOOL (^keyEquivalent)(NSEvent *event);
@end

// The normal window a host of kind Window is: every task window, and the other panels' windows (New QSO, the Log Table, Activations &
// Spots, the Map, Sync Activity, Clocks and Settings' section panels), as anything typed into is (HIG: no typing in floating panels).
@interface ADIFHostWindow : NSWindow <ADIFWindowHost>
@property(nonatomic, copy) BOOL (^keyEquivalent)(NSEvent *event);
@end

// What both host classes are: declare <ADIFWindowHost> on an NSWindow or NSPanel subclass and put this in its @implementation.
// - orderWindow:relativeTo: themes it as it shows, and puts it where it was left as it opens (WindowFrames.h).
// - setCollectionBehavior: keeps one full-screen behaviour (NSWindow.h: "You may specify at most one of
//   NSWindowCollectionBehaviorFullScreenPrimary, NSWindowCollectionBehaviorFullScreenAuxiliary, or
//   NSWindowCollectionBehaviorFullScreenNone"; AppKit keeps both if asked, macOS 27.2), so a maker that asks for its window to go full
//   screen itself, or never, replaces the auxiliary one makeHost gives every host.
// - performKeyEquivalent: asks its keyEquivalent block first (the Map's shortcuts), before the app's menus see the key.
#define ADIF_WINDOW_HOST                                                                                        \
    @synthesize panelId = _panelId;                                                                            \
    -(void)orderWindow : (NSWindowOrderingMode)place relativeTo : (NSInteger)other {                           \
        if (place != NSWindowOut) theme::host(self); /* themed by being shown, with no call of its own */      \
        else windowing::frameWillHide(self);                                                                   \
        const bool opens = place != NSWindowOut && windowing::frameWillShow(self);                             \
        [super orderWindow:place relativeTo:other];                                                            \
        if (opens) windowing::frameDidShow(self);                                                              \
    }                                                                                                          \
    -(void)setCollectionBehavior : (NSWindowCollectionBehavior)behavior {                                      \
        if (behavior & (NSWindowCollectionBehaviorFullScreenPrimary | NSWindowCollectionBehaviorFullScreenNone)) \
            behavior &= ~NSWindowCollectionBehaviorFullScreenAuxiliary;                                        \
        [super setCollectionBehavior:behavior];                                                                \
    }                                                                                                          \
    -(BOOL)performKeyEquivalent : (NSEvent *)event {                                                           \
        if (self.keyEquivalent && self.keyEquivalent(event)) return YES;                                       \
        return [super performKeyEquivalent:event];                                                             \
    }

@implementation ADIFHostPanel
ADIF_WINDOW_HOST
@end

@implementation ADIFHostWindow
ADIF_WINDOW_HOST
@end

namespace windowing {

__kindof NSWindow<ADIFWindowHost> *makeHost(const char *panelId, HostKind kind, NSRect contentRect, NSWindowStyleMask styleMask, NSString *title,
                                            NSString *identifier, BOOL defer) {
    Class made = kind == HostKind::Window ? ADIFHostWindow.class : ADIFHostPanel.class;
    NSWindow<ADIFWindowHost> *host = [[made alloc] initWithContentRect:contentRect styleMask:styleMask backing:NSBackingStoreBuffered defer:defer];
    if (panelId) host.panelId = @(panelId);
    if (title) host.title = title;
    if (identifier) host.identifier = identifier;
    host.releasedWhenClosed = NO;
    if (kind == HostKind::FloatingPanel) ((ADIFHostPanel *)host).floatingPanel = YES;
    // Shown beside a full-screen window (Nextpad++'s, the console's or the Map's), on that window's space: "Windows with this
    // collection behavior can be shown with the fullscreen window" (NSWindow.h, FullScreenAuxiliary, macOS 10.7). Every kind, so
    // operating panels' windows and task windows behave alike in full screen; the Map's own window asks to go full screen itself after.
    host.collectionBehavior |= NSWindowCollectionBehaviorFullScreenAuxiliary;
    // HIG Windows: a panel becomes "the key window only when people click the window's title bar or a component that requires keyboard
    // input", so a click on an operating panel leaves the keyboard where it was (the editor's). AppKit makes it key then only for a
    // view whose needsPanelToBecomeKey is YES (a text field's). A panel that is no operating panel's (the Record Panel's own window,
    // whose table is typed into) stays as it is.
    if (panelId && kind != HostKind::Window) ((ADIFHostPanel *)host).becomesKeyOnlyIfNeeded = YES;
    // A panel's window no smaller than its content needs, from its entry (Panels.h), before its keeper fits the frame it was left at.
    if (const panels::Spec *spec = panelId ? panels::find(panelId) : nullptr; spec && spec->windowLeast.width > 0)
        host.contentMinSize = spec->windowLeast;
    keepFrame(host, panelId);
    return host;
}

}  // namespace windowing
