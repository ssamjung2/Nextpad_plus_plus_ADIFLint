// The panel host: see PanelHost.h.
#import "Windowing/PanelHost.h"

#import "Foundation/L10n.h"
#import "Foundation/Observe.h"
#import "UI/Theme.h"
#import "Windowing/Console.h"
#import "Windowing/Panels.h"
#import "Windowing/WindowHost.h"

NSString *const ADIFPanelClosedInConsoleNotification = @"ADIFPanelClosedInConsoleNotification";

@implementation ADIFPanelHost {
    NSWindow<ADIFWindowHost> *_window;
    BOOL _contained;  // the console has adopted its content
}

- (instancetype)initWithContent:(NSViewController *)content window:(__kindof NSWindow<ADIFWindowHost> *)window {
    if (!(self = [super init])) return nil;
    _content = content;
    _window = window;
    if (!_content.title) _content.title = _window.title;
    [self putInWindow];
    // Its title from its entry, in the language now chosen and in each the user chooses after: its window's, its content's and its
    // frame's (console::retitle) at once. The Map's module titles its own window, with its log's name after the panel's.
    const panels::Spec *spec = _window.panelId ? panels::find(_window.panelId.UTF8String) : nullptr;
    if (spec && !spec->ownTitle) {
        NSString *english = spec->title;
        __weak ADIFPanelHost *me = self;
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
    NSWindow *w = self.contentWindow;
    return w && [w makeFirstResponder:responder];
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
    [self putInWindow];
    theme::retint(_window);  // its own look again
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
