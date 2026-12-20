// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// What the editor's files share among themselves: the editor's state, and the calls only they make. The interface for the rest of
// the plugin is Editor/Editor.h.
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

/// The indicators, each offset from the allocated base (EditorState::indicatorBase): the problems' three, then the colouring's
/// four; kIndCount, how many.
enum { kIndError, kIndWarning, kIndNote, kIndName, kIndPunct, kIndMarker, kIndComment, kIndCount };
/// The indicators' base until the host's allocator gives one: 20 to 26, outside the allocator's range and the host's own ids.
static const int kFallbackIndicatorBase = 20;

/// Which list autocomplete has open: none, field names, or a field's values (Editor/Autocomplete.mm).
enum class ListKind { None, Names, Values };

/// The editor's state, the main thread's, shared by Editor/*.mm.
struct EditorState {
    /// The places edited by hand: once the log reads cleanly again, an uploaded record's QRZ.com/Club Log status Y there becomes M
    /// (ADIF: modified since upload).
    struct {
        intptr_t buffer = 0;        ///< the document they are in
        std::vector<intptr_t> pos;  ///< where, kept in step with every edit (256 at most)
    } touched;
    bool ownEdit = false;  ///< the plugin is changing the document itself (not an edit by hand)

    int indicatorBase = kFallbackIndicatorBase;  ///< the first indicator's id
    std::set<intptr_t> manualBuffers;            ///< buffers treated as ADIF on request (any extension)

    /// The last lint of the active buffer, with its model. Offsets hold while the buffer, edit count and length are unchanged.
    adif::LintResult last;
    intptr_t lastBuffer = 0;    ///< the buffer `last` is of
    uint64_t lastEdit = ~0ull;  ///< adifhost::editCount() at `last`
    intptr_t lastLength = -1;   ///< the document's length at `last`; -1: stale (invalidate)
    /// The Record Panel's line about the whole log, kept for the buffer, edit count and length it was made for.
    intptr_t healthBuffer = 0, healthLength = -1;
    uint64_t healthEdit = ~0ull;  ///< adifhost::editCount() when `health` was made
    std::string health;           ///< the line
    int healthSeverity = -1;      ///< its severity: -1 none, 1 warning, 2 error

    bool tipFromDwell = false;  ///< the call tip showing is hover's (onDwellEnd cancels it)
    /// The latest request of each delayed run (schedule, schedulePaint, schedulePanelRefresh): an earlier one finds it changed and
    /// does nothing.
    int64_t scheduleToken = 0, paintToken = 0, panelToken = 0;

    /// Autocomplete's list, while one is open.
    struct {
        ListKind kind = ListKind::None;  ///< what it lists
        intptr_t start = 0;              ///< where the typed word starts
        std::string list;                ///< as passed to SCI_AUTOCSHOW
        char separator = ' ';            ///< between its items
        bool cancelPending = false;      ///< cancelled, unless shown again in this turn (onListCancelled)
    } list;

    /// A field inserted from autocomplete: its length is set once the caret leaves its data.
    struct {
        bool active = false;                             ///< one is waiting
        intptr_t buffer = 0;                             ///< the document it is in
        intptr_t tagB = 0, lenB = 0, lenE = 0, valueB = 0;  ///< its tag's start, its length's digits, its data's start
    } pending;

    /// The Record Panel.
    ADIFRecordPanel *panel = nil;
    uint64_t panelHandle = 0;    ///< its handle in Nextpad++'s docking manager; 0 with an older host
    NSPanel *panelWindow = nil;  ///< its own window, when the host has no docking manager for plugins (before Nextpad++ 1.0.3)
    intptr_t panelGroupStart = -1;        ///< where the record it shows starts; -1: none
    intptr_t panelBuffer = 0;             ///< the document the record is in: edits made in the panel go into it or nowhere
    std::vector<std::string> panelNames;  ///< field names shown, to check edits still match
};
/// The editor's state (Editor/Lint.mm defines it).
extern EditorState gEditor;

/// "Error: ", "Warning: " or "Note: ", in the language in use (Editor/Lint.mm).
std::string severityLabel(adif::Severity s);
/// Whether the active document is ADX, which the tools that change a log don't change: then a call tip says so (Editor/Lint.mm).
bool refuseAdx(NppHandle h);
/// The Record Panel shown afresh from the active document, while it shows and the host is ready (Editor/RecordPanelGlue.mm).
void refreshPanel();
/// The lint's result in a few lines for a call tip: the counts, what Fix Field Lengths can correct, and how to find the problems
/// (Editor/Lint.mm).
std::string summary(const adif::LintResult &r);

}  // namespace editor
