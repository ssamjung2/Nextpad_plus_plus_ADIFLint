// The editor: lint as you type, its indicators and colouring, its menu commands, autocomplete, hover and the Record Panel.
// The shell calls these, and the adifhost:: calls it defines for content reach them.
#pragma once

#import "Foundation/PluginHost.h"
#include "NppPluginInterfaceMac.h"
#include "adif_edit.h"
#include "adif_lint.h"

#include <cstdint>
#include <vector>

namespace editor {

// Editor/Lint.mm
bool isAdxBuffer(intptr_t buffer);
bool isAdifBuffer(intptr_t buffer);
void treatAsAdif();  // the active buffer is checked as ADIF from now on, whatever its extension
/// Where the log's text is written, the only place (tools/check_layers.py keeps it so): edits worked out from the active document
/// at version `v` (sorted by position, not overlapping), applied as one undo step. False, and nothing written, when the document in
/// `h` is no longer `v`. An ADX buffer is refused as before, with a call tip (its result true). `byUser`: an edit made through the
/// plugin by hand (the Record Panel, autocomplete), which counts as hand editing for the upload status.
[[nodiscard]] bool applyEdits(NppHandle h, const adifhost::Version &v, const std::vector<adif::TextEdit> &edits, bool byUser = false);
void noteEdit(const SCNotification *n);
void setIndicatorBase();  // the indicators' ids from the host's allocator (NPPN_READY); until then the fallback's
const adif::LintResult &lintNow(NppHandle h);
const adif::LintResult &freshLint(NppHandle h);
void invalidate();  // the last lint no longer holds (another ADIF version, the spec tables, the language): lint again
const adif::LintResult &validateNow(NppHandle h, bool showDiagnostics = true);
void styleIndicators(NppHandle h);
void clearColours(NppHandle h);
void paintColours(NppHandle h);
void schedulePaint();
void runScheduled();
void schedule(double seconds);
void onDwellStart(intptr_t pos);
void onDwellEnd();

// Editor/LintCommands.mm: the menu's commands
void cmdFixLengths();
void cmdNextProblem();
void cmdPreviousProblem();
void cmdReformatRecords();
void cmdReformatFields();

// Editor/Autocomplete.mm: the editor's notifications
void endCompletion();  // no list open, and no field waiting for its length (another document, or autocomplete turned off)
void onCharAdded(int ch);
void onListSelection(const char *text, intptr_t position);
void onListCancelled();
void checkPendingLeft();

// Editor/RecordPanelGlue.mm
bool panelVisible();
void schedulePanelRefresh();
void showPanel(bool show);
void unregisterPanel();  // the docked Record Panel given back to the host (NPPN_SHUTDOWN)

}  // namespace editor
