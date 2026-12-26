// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The panel host: see PanelHost.h. Its parts: the host (its title from its entry, a tool pane's summary passed to the status bar,
// showing and hiding through the console, the keyboard kept while its content has no window, its content moved between its window
// and the console), and hostContent.
#import "Windowing/PanelHost.h"

#import "Foundation/L10n.h"
#import "Foundation/Observe.h"
#import "Foundation/Strings.h"
#import "UI/Theme.h"
#import "UI/ToolPane.h"
#import "Windowing/Console.h"
#import "Windowing/Panels.h"
#import "Windowing/WindowHost.h"

#include <algorithm>
#include <cmath>

NSString *const ADIFPanelClosedNotification = @"ADIFPanelClosedNotification";

static NSUInteger gAsked;  // how many responders have been kept: the order they were asked for in

@implementation ADIFPanelHost {
    NSWindow<ADIFWindowHost> *_window;
    BOOL _contained;  // the console has adopted its content
    __weak NSResponder *_awaitingWindow;  // asked for the keyboard while its content had no window (makeFirstResponder:)
    NSUInteger _askedAt;                  // when, in gAsked's order
    __weak NSResponder *_asked;           // the responder last asked for, given or kept (askAgain)
    NSRange _selected;                    // what was selected in it, a field, as it was kept (keepResponder); NSNotFound: none
}

- (instancetype)initWithContent:(NSViewController *)content window:(__kindof NSWindow<ADIFWindowHost> *)window {
    if (!(self = [super init])) return nil;
    _content = content;
    _window = window;
    _closable = YES;
    _selected = NSMakeRange(NSNotFound, 0);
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
    // A tool pane's summary (the Log Table's, the Spots panel's, Sync Activity's) in its section of the one window's status bar,
    // which shows it while its frame does; the pane's own status line then leaves it out (movedToConsole).
    if (ADIFToolPane *pane = [content isKindOfClass:ADIFToolPane.class] ? (ADIFToolPane *)content : nil; pane && _window.panelId) {
        const std::string panel = ADIFStd(_window.panelId);
        __weak ADIFToolPane *weakPane = pane;
        pane.onSummaryChanged = ^{
            ADIFToolPane *p = weakPane;
            console::setSection(panel, ADIFStd(p.summaryBrief), ADIFStd(p.summaryFull), p.summarySeverity);
        };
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
    _putAway = NO;
    if (console::adopt(self)) return;  // in its frame, its tab in front
    [_window makeKeyAndOrderFront:nil];
}

- (void)hide {
    if (console::hide(self)) return;  // its frame closed
    [_window performClose:nil];
}

- (BOOL)growContentBy:(CGFloat)by {
    if (self.place == ADIFPanelPlaceConsole) return console::growFrame(self.panelId.UTF8String, by);
    NSWindow *w = self.window;
    if (self.place != ADIFPanelPlaceWindow || !w.visible || std::abs(by) < 0.5) return NO;
    NSRect frame = w.frame, room = w.screen.visibleFrame;
    const CGFloat least = [w frameRectForContentRect:NSMakeRect(0, 0, 1, w.contentMinSize.height)].size.height;
    const CGFloat height = std::clamp(NSHeight(frame) + by, least, std::max(least, NSMaxY(frame) - NSMinY(room)));
    frame.origin.y = NSMaxY(frame) - height;  // the top edge kept
    frame.size.height = height;
    [w setFrame:frame display:YES];
    return YES;
}

- (BOOL)makeFirstResponder:(NSResponder *)responder {
    _asked = responder;
    _selected = NSMakeRange(NSNotFound, 0);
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

- (BOOL)askAgain {
    NSResponder *r = _asked;
    if (!r || ([r isKindOfClass:NSView.class] && ![(NSView *)r isDescendantOf:_content.view])) r = _initialResponder;
    if (!r) return NO;
    const NSRange selected = r == _asked ? _selected : NSMakeRange(NSNotFound, 0);
    if (![self makeFirstResponder:r]) {  // no window yet: asked once it has one, and the selection kept for the next time
        _selected = selected;
        return YES;
    }
    // A field takes the keyboard with all its text selected, which the next key would replace: selected as it was instead.
    NSText *editor = [r isKindOfClass:NSControl.class] ? ((NSControl *)r).currentEditor : nil;
    if (editor && selected.location != NSNotFound && NSMaxRange(selected) <= editor.string.length) editor.selectedRange = selected;
    _selected = selected;
    return YES;
}

- (void)keepResponder {
    NSResponder *r = self.contentWindow.firstResponder;
    NSText *editor = [r isKindOfClass:NSText.class] && ((NSText *)r).fieldEditor ? (NSText *)r : nil;
    if (editor) r = (NSResponder *)editor.delegate;  // the field being edited
    if (![r isKindOfClass:NSView.class] || ![(NSView *)r isDescendantOf:_content.view]) return;
    _asked = r;
    _selected = editor ? editor.selectedRange : NSMakeRange(NSNotFound, 0);
}

- (void)setClosable:(BOOL)closable {
    _closable = closable;
    _closeButton.hidden = !closable;
}

- (void)setCloseButton:(NSView *)button {
    _closeButton = button;
    button.hidden = !_closable;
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
    if ([_content isKindOfClass:ADIFToolPane.class]) ((ADIFToolPane *)_content).summaryElsewhere = YES;  // in the status bar
}

- (void)movedToWindow {
    _contained = NO;
    if ([_content isKindOfClass:ADIFToolPane.class]) ((ADIFToolPane *)_content).summaryElsewhere = NO;  // its status line again
    _awaitingWindow = nil;
    self.closable = YES;
    [self putInWindow];
    theme::retint(_window);  // its own look again
}

- (void)closedInConsole { [self closed]; }

- (void)putAwayInConsole {
    [self tellClosed];
    _putAway = YES;
}

// Closed, by its own window or by the console.
- (void)closed {
    _putAway = NO;
    [self tellClosed];
}

// Its module told, and what follows the panels shown.
- (void)tellClosed {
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
