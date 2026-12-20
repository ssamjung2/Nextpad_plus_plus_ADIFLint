// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The panel host: see PanelHost.h. Its parts: the host (its title from its entry, showing and hiding through the console, the
// keyboard kept while its content has no window, its content moved between its window and the console), and hostContent.
#import "Windowing/PanelHost.h"

#import "Foundation/L10n.h"
#import "Foundation/Observe.h"
#import "UI/Theme.h"
#import "Windowing/Console.h"
#import "Windowing/Panels.h"
#import "Windowing/WindowHost.h"

NSString *const ADIFPanelClosedNotification = @"ADIFPanelClosedNotification";

static NSUInteger gAsked;  // how many responders have been kept: the order they were asked for in

@implementation ADIFPanelHost {
    NSWindow<ADIFWindowHost> *_window;
    BOOL _contained;  // the console has adopted its content
    __weak NSResponder *_awaitingWindow;  // asked for the keyboard while its content had no window (makeFirstResponder:)
    NSUInteger _askedAt;                  // when, in gAsked's order
    __weak NSResponder *_asked;           // the responder last asked for, given or kept (askAgain)
}

- (instancetype)initWithContent:(NSViewController *)content window:(__kindof NSWindow<ADIFWindowHost> *)window {
    if (!(self = [super init])) return nil;
    _content = content;
    _window = window;
    if (!_content.title) _content.title = _window.title;
    [self putInWindow];
    __weak ADIFPanelHost *me = self;
    ui::observe(NSWindowWillCloseNotification, _window, self, ^(NSNotification *) { [me closed]; });  // its own window closed
    // Its title from its entry, in the language now chosen and in each the user chooses after: its window's, its content's and its
    // frame's (console::retitle) at once. The Map's module titles its own window, with its log's name after the panel's.
    const panels::Spec *spec = _window.panelId ? panels::find(_window.panelId.UTF8String) : nullptr;
    if (spec && !spec->ownTitle) {
        NSString *english = spec->title;
        self.title = T(english);
        ui::observe(ADIFLanguageChangedNotification, nil, self, ^(NSNotification *) { me.title = T(english); });
    }
    return self;
}

- (NSWindow<ADIFWindowHost> *)window { return _window; }

- (NSString *)panelId { return _window.panelId; }

- (ADIFPanelPlace)place {
    if (_contained) return ADIFPanelPlaceConsole;
    return _window.visible ? ADIFPanelPlaceWindow : ADIFPanelPlaceNowhere;
}

- (BOOL)shown { return _contained ? console::visible(self) : _window.visible; }

- (NSString *)title { return _window.title; }

- (void)setTitle:(NSString *)title {
    _window.title = title;
    _content.title = title;
    if (_contained) console::retitle(self);
}

- (NSWindow *)contentWindow { return _content.viewLoaded ? _content.view.window : nil; }

- (void)show {
    if (console::adopt(self)) return;  // in its frame, its tab in front
    [_window makeKeyAndOrderFront:nil];
}

- (void)hide {
    if (console::hide(self)) return;  // its frame closed
    [_window performClose:nil];
}

- (BOOL)makeFirstResponder:(NSResponder *)responder {
    _asked = responder;
    NSWindow *w = self.contentWindow;
    _awaitingWindow = !w && _contained ? responder : nil;  // in the console, between its own window and its frame: given in its frame
    _askedAt = _awaitingWindow ? ++gAsked : 0;
    return w && [w makeFirstResponder:responder];
}

+ (void)contentsPlaced:(NSArray<ADIFPanelHost *> *)hosts {
    // Of those now in a window, the one asked for first: the console opens New QSO before the panels beside it, so its call field
    // has the keyboard after Start Logging, not the Map that asks as it opens after it.
    ADIFPanelHost *first = nil;
    for (ADIFPanelHost *h in hosts)
        if (h->_awaitingWindow && h.contentWindow && (!first || h->_askedAt < first->_askedAt)) first = h;
    if (!first) return;  // none asked for, or each still behind a tab: kept until its tab comes to the front
    NSResponder *r = first->_awaitingWindow;
    NSWindow *w = first.contentWindow;
    for (ADIFPanelHost *h in hosts)
        if (h.contentWindow) h->_awaitingWindow = nil;  // the rest asked after it: one first responder in a window
    if (![r isKindOfClass:NSView.class] || ((NSView *)r).window == w) [w makeFirstResponder:r];
}

- (void)askAgain {
    NSResponder *r = _asked;
    if (r && (![r isKindOfClass:NSView.class] || [(NSView *)r isDescendantOf:_content.view])) [self makeFirstResponder:r];
}

- (BOOL)keyEquivalent:(NSEvent *)event { return _window.keyEquivalent && _window.keyEquivalent(event); }

// Its content in its own window, which keeps its size (a content view controller would size the window to the view).
- (void)putInWindow {
    NSRect was = _window.frame;
    NSView *view = _content.view;
    view.translatesAutoresizingMaskIntoConstraints = YES;
    view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    _window.contentViewController = _content;
    [_window setFrame:was display:NO];
}

- (void)movedToConsole {
    [_window orderOut:nil];
    _window.contentViewController = nil;
    _window.contentView = nil;  // no content of its own (AppKit leaves an empty view in a window once shown): none standing in for the frame
    _content.view.contentFilters = @[];  // under the console's night filter only (UI/Night.mm tints a window's content view)
    _contained = YES;
}

- (void)movedToWindow {
    _contained = NO;
    _awaitingWindow = nil;
    [self putInWindow];
    theme::retint(_window);  // its own look again
}

- (void)closedInConsole { [self closed]; }

// Closed, by its own window or by the console: its module told, and what follows the panels shown.
- (void)closed {
    [NSNotificationCenter.defaultCenter postNotificationName:ADIFPanelClosedNotification object:self];
    ADIFPanelShownChanged();
}

@end

namespace windowing {

ADIFPanelHost *hostContent(__kindof NSWindow<ADIFWindowHost> *window, NSViewController *content) {
    return [[ADIFPanelHost alloc] initWithContent:content window:window];
}

ADIFPanelHost *hostContent(__kindof NSWindow<ADIFWindowHost> *window, NSView *content) {
    NSViewController *panel = [[NSViewController alloc] initWithNibName:nil bundle:nil];
    panel.view = content;
    return [[ADIFPanelHost alloc] initWithContent:panel window:window];
}

}  // namespace windowing
