// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Enrich Log's window, for one source at a time (QRZ.com, HamQTH or Country Data, chosen in its Enrich from popup): the
// account in use, which fields to fill, progress, and a table of the proposed changes to review. AppKit only: Tools/EnrichLog.mm
// runs the lookups and applies the changes accepted, through the handlers below.
//
// Identifiers: enrich.window
#pragma once

#import <Cocoa/Cocoa.h>

#include <string>
#include <vector>

/// A proposed change, a row of the window's table.
struct ADIFEnrichRow {
    bool accepted = true;  ///< ticked: Apply writes it
    int record = 0;        ///< the record's number in the log, from 1
    std::string call, field, current, value;  ///< the record's CALL, the field, its value now ("" none) and the new one
    bool replace = false;  ///< the new value replaces one the record has
    std::string note;      ///< where the value came from, the row's tooltip
};

/// Enrich Log's window: a task window and its table of proposed changes, whose buttons call the handlers below.
@interface ADIFEnrichLogWindow : NSObject <NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate>

/// The window: a task window, a normal window made through the window host (Tools/TaskWindow.h).
@property(nonatomic, readonly) NSWindow *window;
/// Settings... pressed: the source's account in Settings.
@property(nonatomic, copy) void (^onOpenSettings)(void);
/// A source chosen in the Enrich from popup (an ADIFSource); the popup shows the current one until setSource:title: changes it.
@property(nonatomic, copy) void (^onChooseSource)(NSInteger source);
/// Find Data pressed.
@property(nonatomic, copy) void (^onFind)(void);
/// Stop pressed, or the window closing.
@property(nonatomic, copy) void (^onCancel)(void);
/// Apply pressed.
@property(nonatomic, copy) void (^onApply)(void);

/// The source shown (an ADIFSource).
@property(nonatomic, readonly) NSInteger source;
/// Shows a source, with the window's title: the fields it offers enabled, and the table, status and credit cleared.
- (void)setSource:(NSInteger)source title:(NSString *)title;
/// Whether "Only the records in the selection" is ticked.
@property(nonatomic, readonly) BOOL selectionOnly;
/// Whether "No callbook location for portable calls (K1ABC/P) or park-to-park records" is ticked.
@property(nonatomic, readonly) BOOL skipAwayFromHome;

/// The ADIF fields ticked that the source offers.
- (std::vector<std::string>)selectedFields;
/// The account line, translated here.
- (void)setAccount:(NSString *)text;
/// The log's name, shown as "Log: <name>", with how many QSOs from the Logbook when there are some.
- (void)setTarget:(const std::string &)documentName;
/// How many of the log's QSOs it enriches, those the Logbook chose (0: the log, or the editor's selection): named beside the log,
/// and "Only the records in the selection" off and dimmed while there are some.
- (void)setRecordsFromLogbook:(size_t)count;
/// Busy (looking up): Find Data, Settings and Apply off, Stop on, and the progress bar shown from 0; not busy, the reverse.
- (void)setBusy:(BOOL)busy;
/// The progress bar, 0 to 1.
- (void)setProgress:(double)fraction;
/// The status line, translated here (callers pass the English, or words already put together); severity -1 plain, 0 note,
/// 1 warning, 2 error.
- (void)setStatus:(NSString *)text severity:(int)severity;
/// The credit the source asks for, beside the buttons, translated here ("" none).
- (void)setCredit:(NSString *)text;
/// The proposed changes, in place of the table's; Apply's title follows how many are ticked.
- (void)setRows:(const std::vector<ADIFEnrichRow> &)rows;
/// Each row's tick, in the table's order.
- (std::vector<bool>)accepted;
/// Brings the window to the front, as the key window.
- (void)show;

@end
