// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Record Panel's view: the header or record under the caret as an editable table.
//
// It is AppKit only and knows nothing about Scintilla or ADIF parsing: Editor/RecordPanelGlue.mm hands it a snapshot to show and
// receives the user's edits through the callback blocks, which it applies to the document.
//
// Hosting: Nextpad++'s docking manager (NPPM_DMM_REGISTERPANEL), or a window of its own with an older host (RecordPanelGlue.mm).
#pragma once

#import <Cocoa/Cocoa.h>

#include <string>
#include <vector>

/// A field of the record shown, as a row of the table.
struct ADIFPanelRow {
    std::string name;                  ///< as written in the file
    std::string value;                 ///< the field's data
    std::string note;                  ///< most severe problem on this field, or empty
    std::string tooltip;               ///< every problem on this field, and the field's description
    int severity = -1;                 ///< -1 none, 0 note, 1 warning, 2 error
    std::string repair;                ///< what the known repair of its problems does ("MODE SSB, SUBMODE USB"), or empty
    std::vector<std::string> choices;  ///< values to offer (empty: free text)
};

/// What the panel shows: the record under the caret and a line about the whole log.
struct ADIFPanelSnapshot {
    bool hasGroup = false;     ///< false: nothing to show (not ADIF, or no record at the caret)
    std::string title;         ///< "Record 3 of 7 · line 13", "Header", or why nothing is shown
    std::string health;        ///< the whole log in a line: problems, QSOs to upload, today's activation
    int healthSeverity = -1;   ///< -1 none, 0 note, 1 warning, 2 error
    std::string footer;        ///< problems that belong to the record as a whole
    int footerSeverity = -1;   ///< the footer's severity, as healthSeverity
    std::string footerRepair;  ///< the repair of the record-wide problems, or empty
    std::vector<ADIFPanelRow> rows;         ///< the record's fields, in its own order
    std::vector<std::string> addableNames;  ///< for the Add Field alert
    int selectedRow = -1;      ///< the field under the caret
    bool canPrevious = false, canNext = false;  ///< whether there is a record (or header) before it, and after it
};

/// The Record Panel's table, its title and log line, its record buttons and its Add Field alert. Main thread.
@interface ADIFRecordPanel : NSObject <NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate, NSComboBoxDelegate,
                                       NSMenuDelegate>

/// The panel's view, for its host.
@property(nonatomic, readonly) NSView *view;

/// A value edited in the table: `row` (a snapshot row) and its new text as shown (valueFromDisplay: gives the data).
@property(nonatomic, copy) void (^onEditValue)(NSInteger row, NSString *value);
/// Add Field's alert answered with Add: the field's name and its value as typed.
@property(nonatomic, copy) void (^onAddField)(NSString *name, NSString *value);
/// The selected field's removal asked for (the minus button): its snapshot row.
@property(nonatomic, copy) void (^onRemoveField)(NSInteger row);
/// Previous or next record asked for: -1 previous, +1 next.
@property(nonatomic, copy) void (^onGoToRecord)(NSInteger delta);
/// A row double-clicked: the field's data to be selected in the editor.
@property(nonatomic, copy) void (^onRevealRow)(NSInteger row);
/// A repair chosen from the table's menu: the row's (-1: the record-wide one).
@property(nonatomic, copy) void (^onRepairRow)(NSInteger row);
/// The values to offer for a field by its name, for Add Field's value box.
@property(nonatomic, copy) NSArray<NSString *> * (^valuesForField)(NSString *name);
/// A heading was clicked: the rows are shown sorted by "pos" (the record's own order), "field", "value" or "note" (problems, errors
/// first). The rows given to the other callbacks are always snapshot rows, whatever the sort.
@property(nonatomic, copy) void (^onSortChanged)(NSString *column, BOOL ascending);

/// Shows `snapshot`: its title, log line and rows (in the sort chosen), the field under the caret selected.
- (void)update:(const ADIFPanelSnapshot &)snapshot;
/// An edit refused (the log read-only, or its record changed under the panel): `why` in the health line, in the warning colour,
/// and said to VoiceOver. The next update puts the log's line back.
- (void)sayRefused:(NSString *)why;
/// The rows sorted by `column` ("pos", "field", "value" or "note"; any other is ignored), without calling onSortChanged.
- (void)setSortColumn:(NSString *)column ascending:(BOOL)ascending;

/// A value as its single-line cell shows it: each line break (CR LF, LF or CR) as ⏎.
+ (NSString *)displayString:(const std::string &)value;
/// A value as shown back to its data: each ⏎ as CR LF, ADIF's line break.
+ (std::string)valueFromDisplay:(NSString *)display;

@end
