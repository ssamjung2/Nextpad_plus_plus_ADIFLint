// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// A task window: see TaskWindow.h. Its parts: the window made through its host, and closing.
#import "Tools/TaskWindow.h"
#import "Foundation/L10n.h"
#import "Windowing/WindowHost.h"

@implementation ADIFTaskWindow {
    NSWindow *_window;
}

- (instancetype)initWithTitle:(NSString *)title identifier:(NSString *)identifier size:(NSSize)size headline:(BOOL)headline {
    if (!(self = [super init])) return nil;
    NSRect rect = NSMakeRect(0, 0, size.width, size.height);
    _window = windowing::makeHost(nullptr, windowing::HostKind::Window, rect,
                                  NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable |
                                      NSWindowStyleMaskMiniaturizable,
                                  nil, identifier);
    _window.tabbingMode = NSWindowTabbingModeDisallowed;  // never a tab of another window, whatever the Mac's "prefer tabs" says
    // At the normal level a window is in Mission Control, Spaces and the window cycle by default (NSWindow.h); its host shows it
    // beside a full-screen window (WindowHost.h).
    _window.title = T(title);
    _window.delegate = self;
    _window.contentMinSize = NSMakeSize(MIN(size.width, 520), MIN(size.height, 320));
    // The pane's view as the content view, framed as the window's own was (a contentViewController sizes the window to its view).
    _pane = [[ADIFToolPane alloc] initWithSize:size headline:headline];
    _pane.alignsOptions = YES;  // the option rows as a form, labels in a column (HIG: align labels and controls)
    _window.contentView = _pane.view;
    return self;
}

- (NSWindow *)window {
    return _window;
}

- (void)show {
    [_window makeKeyAndOrderFront:nil];
}

- (void)windowWillClose:(NSNotification *)notification {
    if (self.onClose) self.onClose();
}

@end
