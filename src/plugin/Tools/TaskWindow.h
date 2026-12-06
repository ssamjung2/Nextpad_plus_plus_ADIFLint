// A task window: a tool pane (UI/ToolPane.h) in a window of its own, which is never in the console. The log tools build each tool from it.
#pragma once

#import <Cocoa/Cocoa.h>

#import "UI/ToolPane.h"

@interface ADIFTaskWindow : NSObject <NSWindowDelegate>

/// A normal window (HIG Windows: an auxiliary window "presents a specific task"), never a panel: you type in task windows, and HIG
/// Panels asks panels to avoid "controls that require typing text". It stays on screen while another app is in front, goes behind
/// Nextpad++'s window when that is clicked, minimises to the Dock, shows in Mission Control, the Window menu and the window cycle
/// (⌘`), never as a tab, and can be shown beside a full-screen Nextpad++ window.
@property(nonatomic, readonly) NSWindow *window;
@property(nonatomic, readonly) ADIFToolPane *pane;  // the window's content
@property(nonatomic, copy) void (^onClose)(void);

/// `headline`: reserve a line of large text above the status. The window is made centred, at `size` (its least size that size or
/// 520 × 320, whichever is smaller), and kept by its tool, so it opens again where it was left while Nextpad++ runs.
- (instancetype)initWithTitle:(NSString *)title size:(NSSize)size headline:(BOOL)headline;

- (void)show;

@end
