// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The New QSO Fields window (Fields... in the QSO panel): chooses and orders the fields New QSO asks for, from a searchable list of
// the fields this log can use, each with a brief description. AppKit only; New QSO (NewQso.mm) keeps the choice and makes its
// rows again.
//
// Hosting:      a task window, a normal window (HostKind::Window): its search is typed in.
// Settings:     New QSO keeps what it saves as qsoFields and qsoCarryHidden (stored keys: never renamed).
// Identifiers:  qsofields.window.
// See:          docs/reference/qso-panel.md, "Choosing the fields".
#pragma once

#import <Cocoa/Cocoa.h>

#include <string>
#include <vector>

/// A field the window offers, as the ADIF specification describes it.
struct ADIFFieldChoice {
    std::string name;        ///< The field's name, in upper case.
    std::string type;        ///< The spec's type, such as "String" or "Enumeration".
    std::string brief;       ///< The first paragraph of the spec's description.
    std::string details;     ///< The spec's whole description, for the tooltip.
    bool hasValues = false;  ///< New QSO offers a list of values.
};

/// The window, made once by New QSO and shown again for each Fields...
@interface ADIFQsoFieldsWindow : NSObject <NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate, NSSearchFieldDelegate>

/// Its window, made with it.
@property(nonatomic, readonly) NSWindow *window;
/// Called by Save with the fields chosen, in order, or by Use the Log's Fields with `automatic` (New QSO then asks for the log's
/// own fields, and the list is empty); each with the carry box's state, `carryHidden`. The window closes.
@property(nonatomic, copy) void (^onSave)(const std::vector<std::string> &fields, BOOL automatic, BOOL carryHidden);

/// Shows the window, the keyboard in its search. `fields`: the list to start from (the rows New QSO has). `carryHidden`: the carry
/// box's state. `choices`: every field this log can use, with its description.
- (void)showFields:(const std::vector<std::string> &)fields
       carryHidden:(BOOL)carryHidden
           choices:(const std::vector<ADIFFieldChoice> &)choices;

@end
