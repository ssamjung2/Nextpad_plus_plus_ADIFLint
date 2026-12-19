// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The editor: lint as you type, its indicators and colouring, its menu commands, autocomplete, hover and the Record Panel. The
// shell calls these from its commands and the host's notifications, and the adifhost:: calls it defines for content reach them
// (Foundation/PluginHost.h).
//
// Settings: autoValidate, colour, autocomplete, countCharacters, checkAdx, checkLogOnOpen; the Record Panel's recordPanel and
//           panelSort (stored keys: never renamed).
// See:      ADIFLint.mm's top comment, for the host facts the editor relies on.
#pragma once

#import "Foundation/PluginHost.h"
#include "NppPluginInterfaceMac.h"
#include "adif_edit.h"
#include "adif_lint.h"

#include <cstdint>
#include <vector>

namespace editor {

#pragma mark - Editor/Lint.mm

/// Whether the active document (`buffer`) is an ADX file: named .adx, or treated as ADIF and reading as XML.
bool isAdxBuffer(intptr_t buffer);
/// Whether the active document (`buffer`) is checked as an ADI log: named .adi or .adif, or treated as ADIF, and not ADX.
bool isAdifBuffer(intptr_t buffer);
/// The active buffer is checked as ADIF from now on, whatever its extension.
void treatAsAdif();
/// Where the log's text is written, the only place (tools/check_layers.py keeps it so): edits worked out from the active document
/// at version `v` (sorted by position, not overlapping), applied as one undo step. False, and nothing written, when the document in
/// `h` is not `v`. An ADX buffer is refused with a call tip (its result true). `byUser`: an edit made through the plugin by hand
/// (the Record Panel, autocomplete), which counts as hand editing for the upload status.
[[nodiscard]] bool applyEdits(NppHandle h, const adifhost::Version &v, const std::vector<adif::TextEdit> &edits, bool byUser = false);
/// An insert or delete (SCN_MODIFIED): the places edited by hand kept in step, and the user's own edit noted among them.
void noteEdit(const SCNotification *n);
/// The indicators' ids from the host's allocator (NPPM_ALLOCATEINDICATOR, at NPPN_READY); until then the fallback's, 20 to 26.
void setIndicatorBase();
/// The active document in `h` linted now and kept as the last lint (an ADX file: its checks while ADX files are checked, else an
/// empty result). Good until the next lint.
const adif::LintResult &lintNow(NppHandle h);
/// The last lint while the active document is unchanged since it (its buffer, editCount and length); else lintNow.
const adif::LintResult &freshLint(NppHandle h);
/// The last lint no longer holds (another ADIF version, the spec tables, the language): the next lints again.
void invalidate();
/// The active buffer linted, its problems marked (cleared without `showDiagnostics`), an ADI log coloured, the Record Panel
/// refreshed and ADIFDocumentChangedNotification posted. Returns the lint.
const adif::LintResult &validateNow(NppHandle h, bool showDiagnostics = true);
/// The indicators' styles and colours in `h`, for the host's light or dark mode.
void styleIndicators(NppHandle h);
/// The colouring removed from the whole document in `h`.
void clearColours(NppHandle h);
/// The visible lines in `h` (and a screen above and below) coloured from the last lint, while colouring is on and the lint is fresh.
void paintColours(NppHandle h);
/// paintColours for the active view, in the next turn of the main queue; the latest request wins.
void schedulePaint();
/// The active buffer checked as its kind and the settings say (an ADI log, an ADX file, or anything else: the Record Panel and the
/// shell told), a file over 64 MB only when checked on request; then an uploaded record edited by hand marked as modified.
void runScheduled();
/// runScheduled once typing pauses: `seconds` from now, a later call replacing an earlier one.
void schedule(double seconds);
/// The pointer rests at `pos` (SCN_DWELLSTART): a call tip of the problems there, three at most.
void onDwellStart(intptr_t pos);
/// The pointer moved on (SCN_DWELLEND): onDwellStart's call tip cancelled.
void onDwellEnd();

#pragma mark - Editor/LintCommands.mm: the commands in the menu

/// Fix Field Lengths: every wrong data length in the active document corrected, as one undo step.
void cmdFixLengths();
/// Next Problem: the caret to the next problem after it (round to the first), its message in a call tip.
void cmdNextProblem();
/// Previous Problem: the caret to the problem before it (round to the last), its message in a call tip.
void cmdPreviousProblem();
/// Reformat: One Record per Line, as one undo step, the caret kept on its field.
void cmdReformatRecords();
/// Reformat: One Field per Line, as one undo step, the caret kept on its field.
void cmdReformatFields();

#pragma mark - Editor/Autocomplete.mm: notifications from the editor

/// No list open, and no field waiting for its length (another document, or autocomplete turned off).
void endCompletion();
/// A character typed (SCN_CHARADDED): a list of field names after '<', of values after a field's tag, re-shown or ended, and a
/// field's length set as its data is left; each after the host has handled the keystroke (ADIFLint.mm's host facts).
void onCharAdded(int ch);
/// A choice made in a list (SCN_AUTOCSELECTION): in the plugin's own, Scintilla's insertion stopped and the choice written by the
/// plugin; another list (the host's word completion) is left alone.
void onListSelection(const char *text, intptr_t position);
/// A list cancelled (SCN_AUTOCCANCELLED): the plugin's ended, unless the host's word completion cancelled it and it is shown again.
void onListCancelled();
/// The caret moved: a field inserted from autocomplete has its length set once the caret leaves its data.
void checkPendingLeft();

#pragma mark - Editor/RecordPanelGlue.mm

/// Whether the Record Panel shows (in Nextpad++'s docking manager, or its own window with an older host).
bool panelVisible();
/// The Record Panel refreshed a little after the caret stops moving (0.12 s), while it shows.
void schedulePanelRefresh();
/// The Record Panel shown (made the first time) or hidden.
void showPanel(bool show);
/// The Record Panel unregistered from Nextpad++'s docking manager (NPPN_SHUTDOWN).
void unregisterPanel();

}  // namespace editor
