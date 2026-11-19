// The panel host: see PanelHost.h.
#import "Windowing/PanelHost.h"

#import "Foundation/PluginHost.h"
#import "UI/Theme.h"
#import "Windowing/Console.h"
#import "Windowing/WindowHost.h"

#include <cstdlib>
#include <string>

namespace windowing {

bool containment() {
    static const bool on = [] {
        if (const char *e = std::getenv("ADIFLINT_CONTAINMENT")) return std::string(e) == "1";
        return adifhost::setting("windowContainment") == "1";
    }();
    return on;
}

}  // namespace windowing

NSString *const ADIFPanelClosedInConsoleNotification = @"ADIFPanelClosedInConsoleNotification";

@implementation ADIFPanelHost {
    NSWindow<ADIFWindowHost> *_window;
    BOOL _contained;  // the console has adopted its content
}

- (instancetype)initWithContent:(NSViewController *)content window:(__kindof NSWindow<ADIFDockable> *)window {
    if (!(self = [super init])) return nil;
    _content = content;
    _window = window;
    _window.hosted = YES;  // never the console's frame: the host places its content
    if (!_content.title) _content.title = _window.title;
    [self putInWindow];
    return self;
}

- (NSWindow<ADIFDockable> *)window { return _window; }

- (int)item { return _window.dockItem; }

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
    theme::rehost(_window);  // its own look again
}

@end

namespace windowing {

ADIFPanelHost *hostContent(__kindof NSWindow<ADIFDockable> *window, NSViewController *content) {
    if (!containment()) {
        window.contentView = content.view;
        return nil;
    }
    return [[ADIFPanelHost alloc] initWithContent:content window:window];
}

ADIFPanelHost *hostContent(__kindof NSWindow<ADIFDockable> *window, NSView *content) {
    if (!containment()) {
        window.contentView = content;
        return nil;
    }
    NSViewController *panel = [[NSViewController alloc] initWithNibName:nil bundle:nil];
    panel.view = content;
    return [[ADIFPanelHost alloc] initWithContent:panel window:window];
}

}  // namespace windowing
