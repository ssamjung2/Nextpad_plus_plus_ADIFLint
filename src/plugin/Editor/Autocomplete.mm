// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Autocomplete: field names after '<', values after a field's tag, and the lengths they need. The calls are declared in
// Editor/Editor.h; its parts: the list shown and shown again, a field's pending length, the lists opened and the choices written,
// and the editor's notifications.
#import "Editor/EditorInternal.h"

#import <Cocoa/Cocoa.h>

#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"
#include "Scintilla.h"
#include "adif_edit.h"
#include "adif_lint.h"
#include "adif_spec.h"

#include <algorithm>
#include <string>
#include <string_view>
#include <vector>

namespace editor {

#pragma mark - The list

static bool isNameChar(int c) { return (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_'; }

static void endList() {
    gEditor.list.kind = ListKind::None;
    gEditor.list.cancelPending = false;
}

void endCompletion() {
    endList();
    gEditor.pending.active = false;
}

static void showList(NppHandle h, ListKind kind, intptr_t start, const std::vector<std::string> &items, char sep) {
    if (items.empty()) return;
    std::string list;
    for (const std::string &s : items) {
        if (!list.empty()) list.push_back(sep);
        list += s;
    }
    gEditor.list.kind = kind;
    gEditor.list.start = start;
    gEditor.list.list = std::move(list);
    gEditor.list.separator = sep;
    gEditor.list.cancelPending = false;
    intptr_t caret = adifhost::sci(h, SCI_GETCURRENTPOS);
    adifhost::sci(h, SCI_AUTOCSETSEPARATOR, (uintptr_t)sep);  // the host sets its own before each of its lists
    adifhost::sci(h, SCI_AUTOCSETIGNORECASE, 1);              // the host's default too
    adifhost::sci(h, SCI_AUTOCSHOW, (uintptr_t)std::max<intptr_t>(0, caret - start), (intptr_t)gEditor.list.list.c_str());
}

// Shows the current list again after the host has handled a keystroke (its word completion may have replaced or cancelled ours).
static void reshowList() {
    if (gEditor.list.kind == ListKind::None) return;
    NppHandle h = adifhost::scintilla();
    intptr_t caret = adifhost::sci(h, SCI_GETCURRENTPOS);
    if (caret < gEditor.list.start) {
        endList();
        return;
    }
    adifhost::sci(h, SCI_AUTOCSETSEPARATOR, (uintptr_t)gEditor.list.separator);
    adifhost::sci(h, SCI_AUTOCSETIGNORECASE, 1);
    adifhost::sci(h, SCI_AUTOCSHOW, (uintptr_t)(caret - gEditor.list.start), (intptr_t)gEditor.list.list.c_str());
    gEditor.list.cancelPending = false;
}

#pragma mark - The pending length of a field

// Sets the pending field's length from its data, once the caret has left it. `dataEnd` is where the data stops (a typed '<' or
// line break), or -1 to use the validator's own fix for that field.
static void finishPendingField(intptr_t dataEnd) {
    if (!gEditor.pending.active) return;
    gEditor.pending.active = false;
    NppHandle h = adifhost::scintilla();
    if (gEditor.pending.buffer != adifhost::buffer()) return;
    const adif::LintResult &r = lintNow(h);
    adifhost::Version v = adifhost::version(h);
    for (const adif::ModelField &f : r.model.fields) {
        if ((intptr_t)f.tagB != gEditor.pending.tagB) continue;
        std::string_view text = adifhost::text(h);
        if (dataEnd >= 0) {
            size_t e = std::min<size_t>((size_t)dataEnd, text.size());
            size_t b = f.gt + 1;
            if (e < b) return;
            while (e > b && (text[e - 1] == ' ' || text[e - 1] == '\t' || text[e - 1] == '\r' || text[e - 1] == '\n')) --e;
            std::string digits = std::to_string(adif::measureLength(text.substr(b, e - b), adifhost::lengthUnit(), adifhost::utf8(h)));
            if (text.substr(f.lenB, f.lenE - f.lenB) != digits && !editor::applyEdits(h, v, {{f.lenB, f.lenE, digits}})) return;
        } else {
            for (const adif::LengthFix &fix : r.fixes)
                if (fix.start == f.lenB && !editor::applyEdits(h, v, {{fix.start, fix.end, fix.digits}})) return;
        }
        return;
    }
}

static void startPendingField(intptr_t tagB, intptr_t lenB, intptr_t lenE) {
    gEditor.pending = {true, adifhost::buffer(), tagB, lenB, lenE, lenE + 1};
}

#pragma mark - The lists opened, and the choices written

// The choices for the value of the field whose tag starts at `tagB` (none when it has no list), sorted ignoring case; its name in
// `*nameOut` when given.
static std::vector<std::string> valuesAt(NppHandle h, intptr_t tagB, std::string *nameOut) {
    const adif::LintResult &r = lintNow(h);
    std::string_view text = adifhost::text(h);
    for (const adif::ModelField &f : r.model.fields) {
        if ((intptr_t)f.tagB != tagB) continue;
        int gi = adif::groupAt(r.model, f.tagB);
        const adif::ModelGroup *grp = gi >= 0 ? &r.model.groups[(size_t)gi] : nullptr;
        std::string name(adif::fieldName(text, f));
        if (nameOut) *nameOut = name;
        std::vector<std::string> v = adif::valueChoices(text, r.model, grp, name);
        // Scintilla's default order expects a sorted list (the host relies on that order setting).
        std::sort(v.begin(), v.end(), [](const std::string &a, const std::string &b) { return adif::compareNoCase(a, b) < 0; });
        return v;
    }
    return {};
}

// After '<': offer field names, unless the '<' was typed inside a field's data.
static void openNameList(intptr_t lt) {
    NppHandle h = adifhost::scintilla();
    intptr_t caret = adifhost::sci(h, SCI_GETCURRENTPOS);
    std::string_view text = adifhost::text(h);
    if (lt < 0 || (size_t)lt >= text.size() || text[(size_t)lt] != '<' || caret <= lt) return;
    for (intptr_t i = lt + 1; i < caret; ++i)
        if (!isNameChar((unsigned char)text[(size_t)i])) return;
    const adif::LintResult &r = lintNow(h);
    int fi = adif::fieldAt(r.model, (size_t)lt);
    if (fi >= 0) {
        const adif::ModelField &f = r.model.fields[(size_t)fi];
        if ((intptr_t)f.gt < lt && lt < (intptr_t)f.valueE) return;  // inside data
    }
    bool header = false;
    if (!r.model.groups.empty() && r.model.groups.front().header) {
        const adif::ModelGroup &hg = r.model.groups.front();
        header = hg.markerB == adif::kNoPos || lt <= (intptr_t)hg.markerB;
    } else if (r.model.groups.empty() || (r.model.firstTag != adif::kNoPos && lt <= (intptr_t)r.model.firstTag)) {
        header = !text.empty() && text[0] != '<' && text.find("<EOR>") == std::string_view::npos &&
                 text.find("<eor>") == std::string_view::npos;
    }
    showList(h, ListKind::Names, lt + 1, adif::fieldNameChoices(r.model, header), ' ');
}

// A field name was chosen: write "NAME:0>" (or "EOR>"), then offer values or a hint.
static void insertChosenName(intptr_t start, std::string name) {
    NppHandle h = adifhost::scintilla();
    intptr_t caret = adifhost::sci(h, SCI_GETCURRENTPOS);
    std::string_view text = adifhost::text(h);
    if (start <= 0 || caret < start || text[(size_t)start - 1] != '<') return;
    bool marker = name == "EOR" || name == "EOH";
    bool closed = (size_t)caret < text.size() && text[(size_t)caret] == '>';
    std::string insert = marker ? name + (closed ? "" : ">") : name + ":0>";
    if (!editor::applyEdits(h, adifhost::version(h), {{(size_t)start, (size_t)caret, insert}}, true)) return;  // worked out in this turn
    intptr_t after = start + (intptr_t)insert.size() + (marker && closed ? 1 : 0);
    adifhost::sci(h, SCI_GOTOPOS, (uintptr_t)after);
    if (marker) return;
    intptr_t lenB = start + (intptr_t)name.size() + 1;
    startPendingField(start - 1, lenB, lenB + 1);
    std::vector<std::string> values = valuesAt(h, start - 1, nullptr);
    if (!values.empty()) {
        showList(h, ListKind::Values, after, values, '\n');
    } else {
        adifhost::showTip(h, after,
                          adifhost::wrap(adif::describeField(gEditor.last.model, name) + ". " +
                                         tr("Type the data; its length is filled in when you move on.")));
    }
}

// A value was chosen: write it and set the field's length to match.
static void insertChosenValue(intptr_t start, std::string value) {
    NppHandle h = adifhost::scintilla();
    intptr_t caret = adifhost::sci(h, SCI_GETCURRENTPOS);
    const adif::LintResult &r = lintNow(h);
    adifhost::Version v = adifhost::version(h);
    for (const adif::ModelField &f : r.model.fields) {
        if ((intptr_t)f.gt + 1 != start) continue;
        std::string digits = std::to_string(adif::measureLength(value, adifhost::lengthUnit(), adifhost::utf8(h)));
        if (!editor::applyEdits(h, v, {{f.lenB, f.lenE, digits}, {(size_t)start, (size_t)std::max(caret, start), value}}, true)) return;
        intptr_t shift = (intptr_t)digits.size() - (intptr_t)(f.lenE - f.lenB);
        adifhost::sci(h, SCI_GOTOPOS, (uintptr_t)(start + shift + (intptr_t)value.size()));
        gEditor.pending.active = false;
        return;
    }
}

// After a typed '>': if it closed <NAME:N> of a field with a list, offer values.
static void maybeOpenValueList(intptr_t gtPos) {
    NppHandle h = adifhost::scintilla();
    std::string_view text = adifhost::text(h);
    if (gtPos < 0 || (size_t)gtPos >= text.size() || text[(size_t)gtPos] != '>') return;
    size_t after = (size_t)gtPos + 1;
    if (after < text.size() && !(text[after] == ' ' || text[after] == '\t' || text[after] == '\r' || text[after] == '\n' ||
                                 text[after] == '<'))
        return;  // data already follows
    intptr_t lt = gtPos;
    while (lt > 0 && gtPos - lt < 128 && text[(size_t)lt] != '<' && text[(size_t)lt] != '\n') --lt;
    if (text[(size_t)lt] != '<') return;
    size_t colon = text.find(':', (size_t)lt);
    if (colon == std::string_view::npos || colon > (size_t)gtPos) return;
    size_t lenE = colon + 1;
    while (lenE < (size_t)gtPos && text[lenE] >= '0' && text[lenE] <= '9') ++lenE;
    if (lenE == colon + 1) return;
    std::vector<std::string> values = valuesAt(h, lt, nullptr);
    if (values.empty()) return;
    startPendingField(lt, (intptr_t)colon + 1, (intptr_t)lenE);
    showList(h, ListKind::Values, gtPos + 1, values, '\n');
}

#pragma mark - Notifications from the editor

void onCharAdded(int ch) {
    if (!settings::autocomplete.get() || !isAdifBuffer(adifhost::buffer())) return;
    NppHandle h = adifhost::scintilla();
    intptr_t caret = adifhost::sci(h, SCI_GETCURRENTPOS);
    if (ch == '<') {
        endList();
        intptr_t lt = caret - 1;
        dispatch_async(dispatch_get_main_queue(), ^{
            try {
                bool hadPending = gEditor.pending.active;
                intptr_t before = adifhost::sci(adifhost::scintilla(), SCI_GETCURRENTPOS);
                finishPendingField(lt);
                // Fixing the length may have shifted the '<'.
                intptr_t shift = adifhost::sci(adifhost::scintilla(), SCI_GETCURRENTPOS) - before;
                openNameList(lt + (hadPending ? shift : 0));
            } catch (...) {
            }
        });
        return;
    }
    if (ch == '\r' || ch == '\n') {
        endList();
        intptr_t lineBreak = caret - 1;
        if (ch == '\n' && lineBreak > 0) {
            std::string_view text = adifhost::text(h);
            if ((size_t)lineBreak - 1 < text.size() && text[(size_t)lineBreak - 1] == '\r') --lineBreak;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            try {
                finishPendingField(lineBreak);
            } catch (...) {
            }
        });
        return;
    }
    if (ch == '>' && gEditor.list.kind == ListKind::None) {
        intptr_t gtPos = caret - 1;
        dispatch_async(dispatch_get_main_queue(), ^{
            try {
                maybeOpenValueList(gtPos);
            } catch (...) {
            }
        });
        return;
    }
    if (gEditor.list.kind == ListKind::Names && isNameChar(ch)) {
        dispatch_async(dispatch_get_main_queue(), ^{ reshowList(); });
    } else if (gEditor.list.kind == ListKind::Values && ch >= 32 && ch != '<' && ch != '>') {
        dispatch_async(dispatch_get_main_queue(), ^{ reshowList(); });
    } else if (gEditor.list.kind != ListKind::None) {
        endList();
    }
}

void onListSelection(const char *text, intptr_t position) {
    if (gEditor.list.kind == ListKind::None || position != gEditor.list.start || !text) return;  // not our list
    ListKind kind = gEditor.list.kind;
    std::string chosen = text;
    NppHandle h = adifhost::scintilla();
    adifhost::sci(h, SCI_AUTOCCANCEL);  // stops Scintilla inserting the choice itself
    endList();
    dispatch_async(dispatch_get_main_queue(), ^{
        try {
            if (kind == ListKind::Names) insertChosenName(position, chosen);
            else insertChosenValue(position, chosen);
        } catch (...) {
        }
    });
}

// A cancel can come from the user (Escape, caret moved) or from the host's word completion reacting to a keystroke; in the second
// case reshowList() runs first and clears cancelPending.
void onListCancelled() {
    if (gEditor.list.kind == ListKind::None) return;
    gEditor.list.cancelPending = true;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (gEditor.list.cancelPending) endList();
    });
}

void checkPendingLeft() {
    if (!gEditor.pending.active) return;
    NppHandle h = adifhost::scintilla();
    intptr_t caret = adifhost::sci(h, SCI_GETCURRENTPOS);
    if (gEditor.pending.buffer != adifhost::buffer()) {
        gEditor.pending.active = false;
        return;
    }
    std::string_view text = adifhost::text(h);
    size_t end = (size_t)gEditor.pending.valueB;
    while (end < text.size() && text[end] != '<' && text[end] != '\r' && text[end] != '\n') ++end;
    if (caret < gEditor.pending.valueB || caret > (intptr_t)end) {
        dispatch_async(dispatch_get_main_queue(), ^{
            try {
                finishPendingField(-1);
            } catch (...) {
            }
        });
    }
}

}  // namespace editor
