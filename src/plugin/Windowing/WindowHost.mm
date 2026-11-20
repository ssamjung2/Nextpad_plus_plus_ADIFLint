// The window host: see WindowHost.h.
#import "Windowing/WindowHost.h"

#import "UI/Theme.h"
#import "Windowing/Panels.h"

// For an NSWindow or NSPanel subclass that is a window host: declare <ADIFWindowHost> and put this in its @implementation.
// It is themed as it shows; the last is the Map's: its shortcuts before the app's menus see them (keyEquivalent).
#define ADIF_WINDOW_HOST                                                                                        \
    @synthesize panelItem = _panelItem;                                                                        \
    -(void)orderWindow : (NSWindowOrderingMode)place relativeTo : (NSInteger)other {                           \
        if (place != NSWindowOut) theme::host(self); /* themed by being shown, with no call of its own */      \
        [super orderWindow:place relativeTo:other];                                                            \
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
    Class made = kind == HostKind::Panel ? ADIFHostPanel.class : ADIFHostWindow.class;
    NSWindow<ADIFWindowHost> *host = [[made alloc] initWithContentRect:contentRect styleMask:styleMask backing:NSBackingStoreBuffered defer:defer];
    if (panelId) host.panelItem = panels::find(panelId)->item;
    if (title) host.title = title;
    if (identifier) host.identifier = identifier;
    host.releasedWhenClosed = NO;
    return host;
}

}  // namespace windowing
