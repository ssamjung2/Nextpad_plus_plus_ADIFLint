// A task window: see TaskWindow.h.
#import "Tools/TaskWindow.h"
#import "Foundation/L10n.h"
#import "Windowing/WindowHost.h"

@implementation ADIFTaskWindow {
    NSWindow *_window;
}

- (instancetype)initWithTitle:(NSString *)title size:(NSSize)size headline:(BOOL)headline {
    return [self initWithTitle:title size:size headline:headline normal:NO];
}

- (instancetype)initWithTitle:(NSString *)title size:(NSSize)size headline:(BOOL)headline normal:(BOOL)normal {
    if (!(self = [super init])) return nil;
    NSRect rect = NSMakeRect(0, 0, size.width, size.height);
    if (normal) {
        _window = windowing::makeHost(nullptr, windowing::HostKind::Window, rect,
                                      NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable |
                                          NSWindowStyleMaskMiniaturizable,
                                      nil, nil);
        _window.tabbingMode = NSWindowTabbingModeDisallowed;
    } else {
        NSPanel *panel = windowing::makeHost(nullptr, windowing::HostKind::Panel, rect,
                                             NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable, nil, nil);
        panel.floatingPanel = YES;
        panel.hidesOnDeactivate = YES;
        _window = panel;
    }
    _window.title = T(title);
    _window.delegate = self;
    _window.contentMinSize = NSMakeSize(MIN(size.width, 520), MIN(size.height, 320));
    [_window center];
    // The pane's view as the content view, framed as the window's own was (a contentViewController sizes the window to its view).
    _pane = [[ADIFToolPane alloc] initWithSize:size headline:headline];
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
