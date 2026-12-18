// The window host: see WindowHost.h.
#import "Windowing/WindowHost.h"

#import "UI/Theme.h"
#import "Windowing/Panels.h"
#import "Windowing/WindowFrames.h"

// The two classes a window host is made of, this file's own: callers hold the window makeHost returns, an NSWindow that is an
// ADIFWindowHost, and ask for a panel or a floating one by its kind.

// The panel the tool windows are.
@interface ADIFHostPanel : NSPanel <ADIFWindowHost>
@property(nonatomic, copy) BOOL (^keyEquivalent)(NSEvent *event);  // its panel's shortcuts before the app's menus see them (the Map's)
@end

// A normal window: New QSO (HIG: no typing in floating panels).
@interface ADIFHostWindow : NSWindow <ADIFWindowHost>
@property(nonatomic, copy) BOOL (^keyEquivalent)(NSEvent *event);
@end

// For an NSWindow or NSPanel subclass that is a window host: declare <ADIFWindowHost> and put this in its @implementation.
// It is themed as it shows, and where it was left as it opens (WindowFrames.h); it keeps one full-screen behaviour (NSWindow.h: "You may specify at most one of
// NSWindowCollectionBehaviorFullScreenPrimary, NSWindowCollectionBehaviorFullScreenAuxiliary, or NSWindowCollectionBehaviorFullScreenNone";
// AppKit keeps both if asked, macOS 27.2), so a maker that asks for its window to go full screen itself, or never, replaces the auxiliary
// one makeHost gives every host; the last is the Map's: its shortcuts before the app's menus see them (keyEquivalent).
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
    // view whose needsPanelToBecomeKey is YES (a text field's). Task windows' panels have fields to type in: they stay as they are.
    if (panelId && kind != HostKind::Window) ((ADIFHostPanel *)host).becomesKeyOnlyIfNeeded = YES;
    // A panel's window no smaller than its content needs, from its entry (Panels.h), before its keeper fits the frame it was left at.
    if (const panels::Spec *spec = panelId ? panels::find(panelId) : nullptr; spec && spec->windowLeast.width > 0)
        host.contentMinSize = spec->windowLeast;
    keepFrame(host, panelId);
    return host;
}

}  // namespace windowing
