// The lint's commands: Fix Lengths, Next and Previous Problem, Reformat.
#import "Editor/EditorInternal.h"

#import <Cocoa/Cocoa.h>

#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"
#include "Scintilla.h"
#include "adif_edit.h"
#include "adif_lint.h"

#include <algorithm>
#include <string>
#include <string_view>
#include <vector>

namespace editor {

// ── Commands: validation and lengths ────────────────────────────────────────

void cmdFixLengths() {
    try {
        NppHandle h = adifhost::scintilla();
        if (adifhost::sci(h, SCI_GETREADONLY)) {
            adifhost::showTip(h, adifhost::sci(h, SCI_GETCURRENTPOS), tr("ADIF Lint: this document is read-only."));
            return;
        }
        gEditor.manualBuffers.insert(adifhost::buffer());
        if (refuseAdx(h)) return;
        gEditor.pending.active = false;
        adif::LintResult r = lintNow(h);  // a copy: the edits below change the document
        if (r.fixes.empty()) {
            validateNow(h);
            adifhost::showTip(h, adifhost::sci(h, SCI_GETCURRENTPOS), tr("ADIF Lint: no data lengths need fixing."));
            return;
        }
        size_t count = r.fixes.size();
        if (count > 2000) {
            // One replacement is much faster than thousands of small ones.
            std::string fixedText = adif::applyFixes(adifhost::text(h), r.fixes);
            intptr_t caret = adifhost::sci(h, SCI_GETCURRENTPOS), firstLine = adifhost::sci(h, SCI_GETFIRSTVISIBLELINE);
            gEditor.ownEdit = true;
            adifhost::sci(h, SCI_BEGINUNDOACTION);
            adifhost::sci(h, SCI_TARGETWHOLEDOCUMENT);
            adifhost::sci(h, SCI_REPLACETARGET, (uintptr_t)fixedText.size(), (intptr_t)fixedText.data());
            adifhost::sci(h, SCI_ENDUNDOACTION);
            gEditor.ownEdit = false;
            adifhost::sci(h, SCI_GOTOPOS, (uintptr_t)std::min<intptr_t>(caret, (intptr_t)fixedText.size()));
            adifhost::sci(h, SCI_SETFIRSTVISIBLELINE, (uintptr_t)firstLine);
        } else {
            std::vector<adif::TextEdit> edits;
            for (const adif::LengthFix &f : r.fixes) edits.push_back({f.start, f.end, f.digits});
            applyEdits(h, edits);
        }
        const adif::LintResult &after = validateNow(h);
        adifhost::showTip(h, adifhost::sci(h, SCI_GETCURRENTPOS),
                trf("Fixed {lengths} (one undo step).", {{"lengths", adifhost::plural(count, "data length")}}) + "\n" + summary(after));
    } catch (...) {
    }
}

static void gotoProblem(bool forward) {
    try {
        NppHandle h = adifhost::scintilla();
        gEditor.manualBuffers.insert(adifhost::buffer());
        const adif::LintResult &r = validateNow(h);  // fresh positions
        intptr_t caret = adifhost::sci(h, SCI_GETCURRENTPOS);
        if (r.diagnostics.empty()) {
            adifhost::showTip(h, caret, tr("ADIF Lint: no problems found."));
            return;
        }
        const adif::Diagnostic *target = nullptr;
        if (forward) {
            for (const adif::Diagnostic &d : r.diagnostics)
                if ((intptr_t)d.start > caret) {
                    target = &d;
                    break;
                }
            if (!target) target = &r.diagnostics.front();  // wrap around
        } else {
            for (auto it = r.diagnostics.rbegin(); it != r.diagnostics.rend(); ++it)
                if ((intptr_t)it->start < caret) {
                    target = &*it;
                    break;
                }
            if (!target) target = &r.diagnostics.back();
        }
        intptr_t pos = (intptr_t)target->start;
        std::string text = adifhost::wrap(severityLabel(target->severity) + target->message);
        adifhost::sci(h, SCI_GOTOPOS, (uintptr_t)pos);
        adifhost::sci(h, SCI_SCROLLCARET);
        adifhost::showTip(h, pos, text);
    } catch (...) {
    }
}

void cmdNextProblem() { gotoProblem(true); }
void cmdPreviousProblem() { gotoProblem(false); }

// ── Commands: reformat ──────────────────────────────────────────────────────

static void reformatAs(adif::Layout layout) {
    try {
        NppHandle h = adifhost::scintilla();
        if (adifhost::sci(h, SCI_GETREADONLY)) {
            adifhost::showTip(h, adifhost::sci(h, SCI_GETCURRENTPOS), tr("ADIF Lint: this document is read-only."));
            return;
        }
        gEditor.manualBuffers.insert(adifhost::buffer());
        if (refuseAdx(h)) return;
        gEditor.pending.active = false;
        adif::LintResult r = lintNow(h);
        if (!adif::canReformat(r)) {
            validateNow(h);
            std::string why = tr("ADIF Lint: reformatting needs every data length right and every tag well formed, so that no data is moved by "
                                 "mistake.");
            if (!r.fixes.empty()) why += " " + tr("Run Fix Lengths first.");
            if (r.structuralErrors) why += " " + tr("Then fix the remaining errors in red.");
            adifhost::showTip(h, adifhost::sci(h, SCI_GETCURRENTPOS), adifhost::wrap(why));
            return;
        }
        std::string_view text = adifhost::text(h);
        std::string out = adif::reformat(text, r.model, layout, adifhost::eol(h));
        if (out == text) {
            adifhost::showTip(h, adifhost::sci(h, SCI_GETCURRENTPOS), tr("ADIF Lint: already in that layout."));
            return;
        }
        // Keep the caret on the same field.
        intptr_t caret = adifhost::sci(h, SCI_GETCURRENTPOS);
        int field = adif::fieldAt(r.model, (size_t)caret);
        intptr_t offset = field >= 0 ? caret - (intptr_t)r.model.fields[(size_t)field].tagB : 0;
        adifhost::sci(h, SCI_BEGINUNDOACTION);
        adifhost::sci(h, SCI_TARGETWHOLEDOCUMENT);
        gEditor.ownEdit = true;
        adifhost::sci(h, SCI_REPLACETARGET, (uintptr_t)out.size(), (intptr_t)out.data());
        gEditor.ownEdit = false;
        adifhost::sci(h, SCI_ENDUNDOACTION);
        const adif::LintResult &after = validateNow(h);
        if (field >= 0 && (size_t)field < after.model.fields.size()) {
            adifhost::sci(h, SCI_GOTOPOS, (uintptr_t)(after.model.fields[(size_t)field].tagB + offset));
            adifhost::sci(h, SCI_SCROLLCARET);
        }
        adifhost::showTip(h, adifhost::sci(h, SCI_GETCURRENTPOS),
                layout == adif::Layout::RecordPerLine ? tr("Reformatted: one record per line (one undo step).")
                                                      : tr("Reformatted: one field per line (one undo step)."));
    } catch (...) {
    }
}

void cmdReformatRecords() { reformatAs(adif::Layout::RecordPerLine); }
void cmdReformatFields() { reformatAs(adif::Layout::FieldPerLine); }

}  // namespace editor
