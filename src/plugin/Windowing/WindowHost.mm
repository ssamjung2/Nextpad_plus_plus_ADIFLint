// The window host: see WindowHost.h.
#import "Windowing/WindowHost.h"

#import "UI/Theme.h"
#import "Windowing/Console.h"
#import "Windowing/Panels.h"

// For an NSWindow or NSPanel subclass that docks: declare <ADIFWindowHost> and put this in its
// @implementation. The last is the Map's: its shortcuts before the app's menus see them (keyEquivalent). A hosted
// window (PanelHost.h) never calls the console: its dockHost stays nil, and the others go to NSWindow's own.
#define ADIF_DOCKABLE_WINDOW                                                                                    \
    @synthesize dockItem = _dockItem;                                                                          \
    @synthesize dockHost = _dockHost;                                                                          \
    @synthesize hosted = _hosted;                                                                              \
    -(NSView *)contentView {                                                                                   \
        NSView *docked = _dockHost ? console::content(self) : nil;                                           \
        return docked ?: [super contentView];                                                                  \
    }                                                                                                          \
    -(BOOL)isVisible { return _dockHost ? console::visible(self) : [super isVisible]; }                      \
    -(void)makeKeyAndOrderFront : (id)sender {                                                                 \
        if (_hosted || !console::show(self)) [super makeKeyAndOrderFront:sender];                            \
    }                                                                                                          \
    -(void)orderFront : (id)sender {                                                                           \
        if (_hosted || !console::show(self)) [super orderFront:sender];                                      \
    }                                                                                                          \
    -(void)orderOut : (id)sender {                                                                             \
        if (_hosted || !console::hide(self, false)) [super orderOut:sender];                                 \
    }                                                                                                          \
    -(void)close {                                                                                             \
        if (_hosted || !console::hide(self, true)) [super close];                                            \
    }                                                                                                          \
    -(void)performClose : (id)sender {                                                                         \
        if (_hosted || !console::hide(self, true)) [super performClose:sender];                              \
    }                                                                                                          \
    -(BOOL)makeFirstResponder : (NSResponder *)responder {                                                     \
        return _dockHost ? [_dockHost makeFirstResponder:responder] : [super makeFirstResponder:responder];    \
    }                                                                                                          \
    -(NSScreen *)screen { return _dockHost ? _dockHost.screen : [super screen]; }                              \
    -(void)orderWindow : (NSWindowOrderingMode)place relativeTo : (NSInteger)other {                           \
        if (place != NSWindowOut) theme::host(self); /* themed by being shown, with no call of its own */      \
        [super orderWindow:place relativeTo:other];                                                            \
    }                                                                                                          \
    -(void)setTitle : (NSString *)title {                                                                      \
        [super setTitle:title];                                                                                \
        if (!_hosted) console::retitle(self);                                                                \
    }                                                                                                          \
    -(BOOL)performKeyEquivalent : (NSEvent *)event {                                                           \
        if (self.keyEquivalent && self.keyEquivalent(event)) return YES;                                       \
        return [super performKeyEquivalent:event];                                                             \
    }

@implementation ADIFHostPanel
ADIF_DOCKABLE_WINDOW
@end

@implementation ADIFHostWindow
ADIF_DOCKABLE_WINDOW
@end

namespace windowing {

__kindof NSWindow<ADIFDockable> *makeHost(const char *panelId, HostKind kind, NSRect contentRect, NSWindowStyleMask styleMask, NSString *title,
                                          NSString *identifier, BOOL defer) {
    Class made = kind == HostKind::Panel ? ADIFHostPanel.class : ADIFHostWindow.class;
    NSWindow<ADIFDockable> *host = [[made alloc] initWithContentRect:contentRect styleMask:styleMask backing:NSBackingStoreBuffered defer:defer];
    if (panelId) host.dockItem = panels::find(panelId)->item;
    if (title) host.title = title;
    if (identifier) host.identifier = identifier;
    host.releasedWhenClosed = NO;
    return host;
}

}  // namespace windowing
