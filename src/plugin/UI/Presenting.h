// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Presenting: popovers and sheets (ui::popover, ui::sheet), made and hosted by the theme in one call, so none themes itself; a
// question with its buttons (ui::ask); the open and save panels (ui::runPanel, ui::chooseOpen, ui::chooseSave), as sheets on their
// window; and why a web page didn't open, as a sheet (ui::tellNotOpened).
//
// See: docs/design/WINDOWING_ARCHITECTURE.md, 10.2 (Transient; Sheet, alert).
#pragma once

#import <Cocoa/Cocoa.h>

#include <string>

namespace ui {

/// A popover with `behaviour` showing `content` (in a view controller of its own), hosted (Theme.h's hostPopover). The caller
/// sizes and shows it.
NSPopover *popover(NSPopoverBehavior behaviour, NSView *content);
/// `sheet` hosted as a window is (Theme.h's host) and run on `parent` (beginSheet:completionHandler:); `handler`, if any, runs
/// when it ends. With no parent it is only hosted, and the result is false: the caller shows it as a window of its own.
bool sheet(NSWindow *sheet, NSWindow *parent, void (^handler)(NSModalResponse returnCode) = nil);
/// A question: an alert saying `message`, `detail` under it, with `buttons` (translated; the first the default, the last the one
/// Escape answers), hosted, run as a sheet on `window` so only that window waits (app-modal with none). The alert's window is named
/// `ident` and each button `ident.N` (N from 0), for the harness. `answered` gets the index of the button chosen. `destructive`: the
/// first button is marked as one that deletes (NSButton's hasDestructiveAction; HIG, Alerts: "Use the destructive style to identify
/// a button that performs a destructive action"), which also takes Return away from it.
void ask(NSWindow *window, NSString *ident, NSString *message, NSString *detail, NSArray<NSString *> *buttons,
         void (^answered)(NSInteger index), bool destructive = false);
/// Why a web page didn't open (ADIFOpenURL's `refused`, Offline Mode on), for a window with no status line of its own: an alert with
/// OK, hosted, run as a sheet on `window` so only that window waits (HIG, Sheets; NSAlert's beginSheetModalForWindow:). With no
/// window, app-modal (runModal).
void tellNotOpened(NSWindow *window, NSString *why);

/// A configured open or save panel run as a sheet on `window` (HIG Sheets: a sheet helps with "a scoped task that's closely related to
/// their current context", such as "choosing a location to save it"), so only that window waits; with no window shown, app-modal.
/// `done` gets the URL chosen, nil when cancelled.
void runPanel(NSSavePanel *panel, NSWindow *window, void (^done)(NSURL *url));
/// The path chosen in a save panel suggesting the name `suggested` (as given, not translated), a file of one of `extensions`, run
/// as runPanel runs it; `chosen` gets "" when cancelled. The harness's ADIFLINT_TEST_SAVE_DIR answers at once, with no panel: that
/// folder and the suggested name.
void chooseSave(NSWindow *window, NSString *suggested, NSArray<NSString *> *extensions, void (^chosen)(const std::string &path));
/// The path chosen in an open panel showing `message` (translated): a file with one of `extensions` (nil: .adi or .adif), or a
/// folder; run as runPanel runs it; `chosen` gets "" when cancelled. The harness's ADIFLINT_TEST_OPEN_FILE (a file) or
/// ADIFLINT_TEST_FOLDER (a folder) answers at once, with no panel.
void chooseOpen(NSWindow *window, NSString *message, bool folder, NSArray<NSString *> *extensions, void (^chosen)(const std::string &path));

}  // namespace ui
