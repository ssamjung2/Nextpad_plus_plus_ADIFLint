// The tool pane: a "Log:" line, rows of options, an optional headline, a status
// line, a records table or a read-only text report, and a row of buttons, as the
// view of a task window (Tools/TaskWindow.h) or of an operating panel's window.
// AppKit only; the log tools and panels build on it and do the ADIF work.
#pragma once

#import <Cocoa/Cocoa.h>

#import "UI/RecordsTable.h"

/// An aligned form of option rows (HIG Layout: "Align elements to make them easier to scan"): an NSGridView of two columns, each row's
/// label trailing-aligned in the first, level with its first control, and its controls from the leading edge of the second. A task
/// window's tool pane makes one (alignsOptions); a task window that lays out its own view (Enrich Log) puts its labelled rows in one.
@interface ADIFFormView : NSGridView
+ (instancetype)form;  // empty, its label column hidden until a row has a label
/// A row of options. A row whose first view is a label, or a checkbox whose title ends in a colon, followed by controls puts that view
/// in the label column; a label wider than the column's most goes on with its controls across both, as a sentence; a row of controls
/// alone (checkboxes, a note) starts at the controls' edge. Hide the returned row to remove it (and its label) from the layout.
- (NSView *)addOptionRow:(NSArray<NSView *> *)views;
@end

@interface ADIFToolPane : NSViewController

@property(nonatomic, readonly) ADIFRecordsTable *table;
// What Close (and Esc) does. Unset, it closes the window the pane is in, or ends it as a sheet. A panel sets it to hide through its
// host (Windowing/PanelHost.h): in the Operating Console the pane is in the console's window, and its frame closes.
@property(nonatomic, copy) void (^onClosePressed)(void);

// `size`: the view's, as the content of a window of that size. `headline`: reserve a line of large text above the status.
- (instancetype)initWithSize:(NSSize)size headline:(BOOL)headline;

/// The option rows as an aligned form (ADIFFormView). Set before the first option row (task windows set it). Off, each row is a
/// wrapping row of its own, as an operating panel's are.
@property(nonatomic) BOOL alignsOptions;

- (void)setTarget:(NSString *)text;  // e.g. "Log: US-7929.adi"
/// A row of options: in an aligned form, as ADIFFormView's addOptionRow: places it. Hide the returned row to remove it (and its label)
/// from the layout.
- (NSView *)addOptionRow:(NSArray<NSView *> *)views;
- (NSButton *)addButton:(NSString *)title trailing:(BOOL)trailing action:(void (^)(void))action;
- (void)setDefaultButton:(NSButton *)button;  // Return presses it

- (void)setHeadline:(NSString *)text severity:(int)severity;
- (void)setStatus:(NSString *)text severity:(int)severity;
/// A write refused or left undone ("Not written: …"): the status line, as an error, and VoiceOver told it at once.
- (void)setNotWritten:(NSString *)text;
/// VoiceOver told `text` at once (ui::announce): what the status line says that mustn't be missed.
- (void)announce:(NSString *)text;

// Show a monospaced, read-only report instead of the table.
- (void)setText:(NSString *)text;
// Show a view of your own instead (flipped; as wide as the window, its own height): charts.
- (void)setDocumentView:(NSView *)view;
- (NSString *)text;

@end

namespace ui {

/// VoiceOver told `text` at once, at high priority: a result or a refusal that comes where VoiceOver isn't looking (an
/// announcement, posted for the application).
void announce(NSString *text);

}  // namespace ui
