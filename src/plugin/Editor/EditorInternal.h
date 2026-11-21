// What the editor's files share among themselves: the editor's state, and the calls only they make.
#pragma once

#import <Cocoa/Cocoa.h>

#import "Editor/Editor.h"
#import "Editor/RecordPanel.h"
#include "adif_lint.h"

#include <cstdint>
#include <set>
#include <string>
#include <vector>

namespace editor {

// Indicators, offset from the allocated base.
enum { kIndError, kIndWarning, kIndNote, kIndName, kIndPunct, kIndMarker, kIndComment, kIndCount };
static const int kFallbackIndicatorBase = 20;  // 20-26: outside the host's allocator range and its own ids

enum class ListKind { None, Names, Values };  // Editor/Autocomplete.mm

// The editor's state: Editor/*.mm.
struct EditorState {
    // Places you edited by hand: once the log reads cleanly again, an uploaded
    // record's QRZ.com/Club Log status Y there becomes M (ADIF: modified since upload).
    struct {
        intptr_t buffer = 0;
        std::vector<intptr_t> pos;
    } touched;
    bool ownEdit = false;  // the plugin is changing the document itself

    int indicatorBase = kFallbackIndicatorBase;
    std::set<intptr_t> manualBuffers;  // buffers validated on request (any extension)

    // The last lint of the active buffer, with its model. Offsets are valid while
    // the buffer, edit count and length are unchanged.
    adif::LintResult last;
    intptr_t lastBuffer = 0;
    uint64_t lastEdit = ~0ull;
    intptr_t lastLength = -1;
    // The Record Panel's line about the whole log, for (buffer, edit).
    intptr_t healthBuffer = 0, healthLength = -1;
    uint64_t healthEdit = ~0ull;
    std::string health;
    int healthSeverity = -1;

    bool tipFromDwell = false;
    int64_t scheduleToken = 0, paintToken = 0, panelToken = 0;

    // Autocomplete list session.
    struct {
        ListKind kind = ListKind::None;
        intptr_t start = 0;       // where the typed word starts
        std::string list;         // as passed to SCI_AUTOCSHOW
        char separator = ' ';
        bool cancelPending = false;
    } list;

    // A field inserted from autocomplete: its length is set once the caret leaves its data.
    struct {
        bool active = false;
        intptr_t buffer = 0;
        intptr_t tagB = 0, lenB = 0, lenE = 0, valueB = 0;
    } pending;

    // Record panel
    ADIFRecordPanel *panel = nil;
    uint64_t panelHandle = 0;
    NSPanel *panelWindow = nil;  // fallback when the host cannot dock
    intptr_t panelGroupStart = -1;
    intptr_t panelBuffer = 0;             // the document the record is in: edits made in the panel go into it or nowhere
    std::vector<std::string> panelNames;  // field names shown, to check edits still match
};
extern EditorState gEditor;  // Editor/Lint.mm

std::string severityLabel(adif::Severity s);  // Editor/Lint.mm; used by Editor/LintCommands.mm, Editor/RecordPanelGlue.mm
bool refuseAdx(NppHandle h);  // Editor/Lint.mm; used by Editor/LintCommands.mm
void refreshPanel();  // Editor/RecordPanelGlue.mm; used by Editor/Lint.mm
std::string summary(const adif::LintResult &r);  // Editor/Lint.mm; used by Editor/LintCommands.mm

}  // namespace editor
