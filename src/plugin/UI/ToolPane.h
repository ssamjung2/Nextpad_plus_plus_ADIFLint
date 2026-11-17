// The tool pane: a "Log:" line, rows of options, an optional headline, a status
// line, a records table or a read-only text report, and a row of buttons, as the
// view of a task window (Tools/TaskWindow.h) or of an operating panel's window.
// AppKit only; the log tools and panels build on it and do the ADIF work.
#pragma once

#import <Cocoa/Cocoa.h>

#import "UI/RecordsTable.h"

@interface ADIFToolPane : NSViewController

@property(nonatomic, readonly) ADIFRecordsTable *table;
// What Close (and Esc) does. Unset, it closes the window the pane is in, or ends it as a sheet. A panel's window sets it to close
// itself: docked in the Operating Console the pane is in the console's window, and the panel's window closes its frame.
@property(nonatomic, copy) void (^onClosePressed)(void);

// `size`: the view's, as the content of a window of that size. `headline`: reserve a line of large text above the status.
- (instancetype)initWithSize:(NSSize)size headline:(BOOL)headline;

- (void)setTarget:(NSString *)text;  // e.g. "Log: US-7929.adi"
- (NSView *)addOptionRow:(NSArray<NSView *> *)views;  // hide the returned row to remove it from the layout
- (NSButton *)addButton:(NSString *)title trailing:(BOOL)trailing action:(void (^)(void))action;
- (void)setDefaultButton:(NSButton *)button;  // Return presses it

- (void)setHeadline:(NSString *)text severity:(int)severity;
- (void)setStatus:(NSString *)text severity:(int)severity;

// Show a monospaced, read-only report instead of the table.
- (void)setText:(NSString *)text;
// Show a view of your own instead (flipped; as wide as the window, its own height): charts.
- (void)setDocumentView:(NSView *)view;
- (NSString *)text;

@end
