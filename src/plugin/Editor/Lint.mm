// The editor's lint: indicators, the lint cache, colouring, validation and hover.
#import "Editor/EditorInternal.h"

#import <Cocoa/Cocoa.h>

#import "Tools/Awards.h"
#import "Tools/CheckLog.h"
#import "Tools/Contest.h"
#import "Tools/Imports.h"
#import "Foundation/L10n.h"
#import "Tools/Labels.h"
#import "Tools/LogTools.h"
#import "Panels/Map/Map.h"
#import "Foundation/PluginHost.h"
#import "PluginState.h"
#import "Tools/Uploads.h"
#include "NppPluginInterfaceMac.h"
#include "Scintilla.h"
#include "adif_adx.h"
#include "adif_edit.h"
#include "adif_lint.h"
#include "adif_spec.h"
#include "adif_upload.h"

#include <algorithm>
#include <string>
#include <string_view>
#include <vector>

namespace pluginstate {

static const intptr_t kAutoValidateMaxBytes = 64 << 20;  // larger files: Validate Now only

// ── Indicators ──────────────────────────────────────────────────────────────

static int ind(int which) { return g.indicatorBase + which; }

void styleIndicators(NppHandle h) {
    bool dark = app(NPPM_ISDARKMODEENABLED) != 0;
    // Scintilla colours are 0xBBGGRR.
    struct { int style; int light; int dark; } spec[kIndCount] = {
        {INDIC_SQUIGGLEPIXMAP, 0x241BE0, 0x6B6BFF},  // error: red
        {INDIC_SQUIGGLEPIXMAP, 0x008CF0, 0x40B0FF},  // warning: orange
        {INDIC_DOTS, 0xD8711C, 0xFFB46C},            // note: blue
        {INDIC_TEXTFORE, 0xB45F1A, 0xEDAE78},        // field name: blue
        {INDIC_TEXTFORE, 0x8A8A8A, 0x909090},        // < : length : type >: grey
        {INDIC_TEXTFORE, 0xAC4191, 0xF09BDC},        // <EOH> <EOR>: purple
        {INDIC_TEXTFORE, 0x4E8A26, 0x8FD49A},        // text outside fields: green
    };
    for (int i = 0; i < kIndCount; ++i) {
        sci(h, SCI_INDICSETSTYLE, (uintptr_t)ind(i), spec[i].style);
        sci(h, SCI_INDICSETFORE, (uintptr_t)ind(i), dark ? spec[i].dark : spec[i].light);
        sci(h, SCI_INDICSETUNDER, (uintptr_t)ind(i), 0);
    }
}

static void clearIndicatorRange(NppHandle h, int first, int last, intptr_t from, intptr_t to) {
    if (to <= from) return;
    intptr_t old = sci(h, SCI_GETINDICATORCURRENT);
    for (int i = first; i <= last; ++i) {
        sci(h, SCI_SETINDICATORCURRENT, (uintptr_t)ind(i));
        sci(h, SCI_INDICATORCLEARRANGE, (uintptr_t)from, to - from);
    }
    sci(h, SCI_SETINDICATORCURRENT, (uintptr_t)old);
}

static void clearDiagnosticMarks(NppHandle h) { clearIndicatorRange(h, kIndError, kIndNote, 0, sci(h, SCI_GETLENGTH)); }
void clearColours(NppHandle h) { clearIndicatorRange(h, kIndName, kIndComment, 0, sci(h, SCI_GETLENGTH)); }

static void paintDiagnostics(NppHandle h, const adif::LintResult &r) {
    clearDiagnosticMarks(h);
    intptr_t old = sci(h, SCI_GETINDICATORCURRENT);
    int current = -1;
    for (const adif::Diagnostic &d : r.diagnostics) {
        int i = ind(d.severity == adif::Severity::Error ? kIndError : d.severity == adif::Severity::Warning ? kIndWarning : kIndNote);
        if (i != current) {
            sci(h, SCI_SETINDICATORCURRENT, (uintptr_t)i);
            current = i;
        }
        sci(h, SCI_INDICATORFILLRANGE, (uintptr_t)d.start, (intptr_t)(d.end - d.start));
    }
    sci(h, SCI_SETINDICATORCURRENT, (uintptr_t)old);
}

// ── Lint cache ──────────────────────────────────────────────────────────────

static bool lastIsFresh(NppHandle h) {
    return g.lastBuffer == currentBuffer() && g.lastEdit == g.editCount && g.lastLength == sci(h, SCI_GETLENGTH);
}

const adif::LintResult &lintNow(NppHandle h) {
    adif::LintOptions opt;
    opt.lengthUnit = lengthUnit();
    opt.utf8 = docUtf8(h);
    opt.buildModel = true;
    opt.today = adifhost::utcNow("%Y%m%d");
    opt.fileVersion = g.fileVersion;
    if (!isAdxBuffer(currentBuffer())) g.last = adif::lint(docText(h), opt);
    else if (g.checkAdx) g.last = adif::lintAdx(docText(h), opt);
    else g.last = adif::LintResult();
    g.lastBuffer = currentBuffer();
    g.lastEdit = g.editCount;
    g.lastLength = sci(h, SCI_GETLENGTH);
    return g.last;
}

const adif::LintResult &freshLint(NppHandle h) { return lastIsFresh(h) ? g.last : lintNow(h); }

// ── Colouring (visible lines only) ──────────────────────────────────────────

void paintColours(NppHandle h) {
    if (!g.colour || !lastIsFresh(h)) return;
    const adif::DocModel &m = g.last.model;
    intptr_t len = sci(h, SCI_GETLENGTH);
    intptr_t firstVisible = sci(h, SCI_GETFIRSTVISIBLELINE);
    intptr_t onScreen = sci(h, SCI_LINESONSCREEN);
    intptr_t firstDoc = sci(h, SCI_DOCLINEFROMVISIBLE, (uintptr_t)std::max<intptr_t>(0, firstVisible - onScreen));
    intptr_t lastDoc = sci(h, SCI_DOCLINEFROMVISIBLE, (uintptr_t)(firstVisible + 2 * onScreen + 1));
    intptr_t from = sci(h, SCI_POSITIONFROMLINE, (uintptr_t)firstDoc);
    intptr_t to = sci(h, SCI_GETLINEENDPOSITION, (uintptr_t)lastDoc);
    if (from < 0) from = 0;
    if (to > len || to < from) to = len;

    clearIndicatorRange(h, kIndName, kIndComment, from, to);
    intptr_t old = sci(h, SCI_GETINDICATORCURRENT);
    auto fill = [&](int which, size_t b, size_t e) {
        size_t lo = std::max<size_t>(b, (size_t)from), hi = std::min<size_t>(e, (size_t)to);
        if (hi <= lo) return;
        sci(h, SCI_SETINDICATORCURRENT, (uintptr_t)ind(which));
        sci(h, SCI_INDICATORFILLRANGE, (uintptr_t)lo, (intptr_t)(hi - lo));
    };
    // Fields are in document order; start just before the visible range.
    auto it = std::lower_bound(m.fields.begin(), m.fields.end(), (size_t)from,
                               [](const adif::ModelField &f, size_t pos) { return f.valueE < pos; });
    for (; it != m.fields.end() && (intptr_t)it->tagB < to; ++it) {
        fill(kIndPunct, it->tagB, it->tagB + 1);
        fill(kIndName, it->tagB + 1, it->nameE);
        fill(kIndPunct, it->nameE, it->gt + 1);
    }
    int gi = std::max(0, adif::groupAt(m, (size_t)from));
    for (size_t i = (size_t)gi; i < m.groups.size(); ++i) {
        const adif::ModelGroup &grp = m.groups[i];
        if (grp.markerB == adif::kNoPos) continue;
        if ((intptr_t)grp.markerB >= to) break;
        fill(kIndMarker, grp.markerB, grp.markerE);
    }
    if (m.headerTextE > m.headerTextB) fill(kIndComment, m.headerTextB, m.headerTextE);
    for (const auto &t : m.otherText) {
        if ((intptr_t)t.first >= to) break;
        fill(kIndComment, t.first, t.second);
    }
    sci(h, SCI_SETINDICATORCURRENT, (uintptr_t)old);
}

void schedulePaint() {
    int64_t mine = ++g.paintToken;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (mine != g.paintToken || !g.ready) return;
        try {
            NppHandle h = currentScintilla();
            if (isAdifBuffer(currentBuffer())) paintColours(h);
        } catch (...) {
        }
    });
}

// ── Validation ──────────────────────────────────────────────────────────────

// An ADX buffer: its problems marked and the panel and Check Log told; none of the
// ADI tools (colours, log tools, uploads, maps) look at it.
static const adif::LintResult &validateAdx(NppHandle h, bool showDiagnostics) {
    const adif::LintResult &r = lintNow(h);
    styleIndicators(h);
    if (showDiagnostics) paintDiagnostics(h, r);
    else clearDiagnosticMarks(h);
    clearColours(h);
    refreshPanel();
    logtools::documentChanged();
    uploads::documentChanged();
    imports::documentChanged();
    checklog::documentChanged();
    awards::documentChanged();
    return r;
}

// Lint the active buffer, mark its problems and colour it.
const adif::LintResult &validateNow(NppHandle h, bool showDiagnostics) {
    if (isAdxBuffer(currentBuffer())) return validateAdx(h, showDiagnostics);
    const adif::LintResult &r = lintNow(h);
    styleIndicators(h);
    if (showDiagnostics) paintDiagnostics(h, r);
    else clearDiagnosticMarks(h);
    paintColours(h);
    refreshPanel();
    logtools::documentChanged();
    uploads::documentChanged();
    imports::documentChanged();
    checklog::documentChanged();
    awards::documentChanged();
    contest::documentChanged();
    labels::documentChanged();
    worldmap::documentChanged();
    return r;
}

std::string summary(const adif::LintResult &r) {
    using adifhost::plural;
    std::string s = trf("ADIF {version}: {records}, {errors}, {warnings}, {notes}.",
                        {{"version", adif::specVersion()}, {"records", plural(r.records, "record")}, {"errors", plural(r.errors, "error")},
                         {"warnings", plural(r.warnings, "warning")}, {"notes", plural(r.infos, "note")}});
    if (!r.fixes.empty()) s += "\n" + trf("Fix Lengths can correct {lengths}.", {{"lengths", plural(r.fixes.size(), "data length")}});
    if (r.truncated) s += "\n" + trf("Only the first {n} problems are marked.", {{"n", std::to_string(r.diagnostics.size())}});
    if (r.errors || r.warnings || r.infos) s += "\n" + tr("Hover a squiggle for details, or use Next Problem.");
    return s;
}

// An uploaded record you edited by hand: its QRZ.com/Club Log status Y becomes M,
// once the log reads cleanly (no wrong lengths), as its own undo step.
static void markHandEdits(NppHandle h) {
    if (g.touched.pos.empty()) return;
    if (g.touched.buffer != currentBuffer()) {
        g.touched.pos.clear();
        return;
    }
    const adif::LintResult &r = g.last;
    if (!lastIsFresh(h) || r.structuralErrors || !r.fixes.empty() || g.pending.active) return;  // wait for a clean read
    std::string_view text = docText(h);
    std::vector<int> groups;
    for (intptr_t p : g.touched.pos) {
        int gi = adif::groupAt(r.model, (size_t)p);
        if (gi < 0) continue;
        const adif::ModelGroup &grp = r.model.groups[(size_t)gi];
        if (grp.header || (size_t)p >= adif::groupEnd(r.model, grp)) continue;
        int fi = adif::fieldAt(r.model, (size_t)p);
        if (fi >= 0 && adif::isTrackingField(adif::fieldName(text, r.model.fields[(size_t)fi]))) continue;
        groups.push_back(gi);
    }
    g.touched.pos.clear();
    std::vector<adif::TextEdit> edits = adif::markModified(text, r.model, groups, lengthUnit(), docUtf8(h));
    if (edits.empty() || sci(h, SCI_GETREADONLY)) return;
    applyEdits(h, edits);
    validateNow(h, g.autoValidate);
}

void runScheduled() {
    if (!g.ready) return;
    try {
        NppHandle h = currentScintilla();
        if (isAdxBuffer(currentBuffer())) {
            if (sci(h, SCI_GETLENGTH) <= kAutoValidateMaxBytes || g.manualBuffers.count(currentBuffer())) validateAdx(h, g.autoValidate);
            return;
        }
        if (!isAdifBuffer(currentBuffer())) {
            refreshPanel();
            logtools::documentChanged();
            uploads::documentChanged();
            imports::documentChanged();
            checklog::documentChanged();
            awards::documentChanged();
            return;
        }
        if (sci(h, SCI_GETLENGTH) > kAutoValidateMaxBytes && !g.manualBuffers.count(currentBuffer())) return;
        validateNow(h, g.autoValidate);
        markHandEdits(h);
    } catch (...) {
        // Never let a C++ exception unwind into the host.
    }
}

// Debounce: re-check once typing pauses.
void schedule(double seconds) {
    int64_t mine = ++g.scheduleToken;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (mine == g.scheduleToken) runScheduled();
    });
}

// ── Hover ───────────────────────────────────────────────────────────────────

void onDwellStart(intptr_t pos) {
    if (pos < 0 || g.lastBuffer != currentBuffer() || g.last.diagnostics.empty()) return;
    NppHandle h = currentScintilla();
    if (!lastIsFresh(h) || sci(h, SCI_AUTOCACTIVE)) return;
    std::string text;
    int shown = 0;
    for (const adif::Diagnostic &d : g.last.diagnostics) {
        if ((intptr_t)d.start > pos) break;  // sorted by start
        if (pos >= (intptr_t)d.end) continue;
        if (shown == 3) {
            text += "\n" + tr("(more problems here)");
            break;
        }
        text += (text.empty() ? "" : "\n") + wrap(severityLabel(d.severity) + d.message);
        ++shown;
    }
    if (text.empty()) return;
    showTip(h, pos, text);
    g.tipFromDwell = true;
}

void onDwellEnd() {
    if (!g.tipFromDwell) return;
    g.tipFromDwell = false;
    sci(currentScintilla(), SCI_CALLTIPCANCEL);
}

}  // namespace pluginstate
