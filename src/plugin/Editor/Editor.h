// The editor: lint as you type, its indicators and colouring, its menu commands, autocomplete, hover and the Record Panel.
// The shell calls these, and the adifhost:: calls it defines for content reach them.
#pragma once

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
void applyEdits(NppHandle h, const std::vector<adif::TextEdit> &edits, bool byUser = false);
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
