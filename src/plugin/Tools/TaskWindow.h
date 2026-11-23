// A task window: a tool pane (UI/ToolPane.h) in a window of its own, which is never in the console. The log tools build each tool from it.
#pragma once

#import <Cocoa/Cocoa.h>

#import "UI/ToolPane.h"

@interface ADIFTaskWindow : NSObject <NSWindowDelegate>

@property(nonatomic, readonly) NSWindow *window;  // a floating panel, or a normal window (initWithTitle:...normal:)
@property(nonatomic, readonly) ADIFToolPane *pane;  // the window's content
@property(nonatomic, copy) void (^onClose)(void);

// `headline`: reserve a line of large text above the status. A floating panel (a tool beside the
// log); `normal`: a normal window instead, for what you type into and keep open while operating
// (HIG: no typing in floating panels): it stays in sight when you switch apps and minimizes to
// the Dock.
- (instancetype)initWithTitle:(NSString *)title size:(NSSize)size headline:(BOOL)headline;
- (instancetype)initWithTitle:(NSString *)title size:(NSSize)size headline:(BOOL)headline normal:(BOOL)normal;

- (void)show;

@end
