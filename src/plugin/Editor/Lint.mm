// The editor's lint: the editor's state, the buffers it checks, the one place a log's text is written (applyEdits, after its
// version check), indicators, the lint cache, colouring, validation and hover.
#import "Editor/EditorInternal.h"

#import <Cocoa/Cocoa.h>

#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"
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

namespace editor {

EditorState gEditor;

static const intptr_t kAutoValidateMaxBytes = 64 << 20;  // larger files: Validate Now only

// ── The buffers checked, and edits ──────────────────────────────────────────

// ADIF §IV.B: ADX files use .adx. One checked on request is ADX when it reads as XML.
// ADIF Lint checks ADX files (adif_adx.h); its tools that read and change records
// work on ADI files, so an ADX buffer is never an ADIF buffer to them.
bool isAdxBuffer(intptr_t buffer) {
    std::string path = adifhost::path();
    size_t dot = path.find_last_of('.');
    if (dot != std::string::npos && path.find('/', dot) == std::string::npos && adif::equalsNoCase(path.substr(dot + 1), "adx")) return true;
    return gEditor.manualBuffers.count(buffer) && adif::isAdx(adifhost::text(adifhost::scintilla()));
}

bool isAdifBuffer(intptr_t buffer) { return (gEditor.manualBuffers.count(buffer) || adifhost::isAdiPath(adifhost::path())) && !isAdxBuffer(buffer); }

void treatAsAdif() { gEditor.manualBuffers.insert(adifhost::buffer()); }

std::string severityLabel(adif::Severity s) {
    switch (s) {
        case adif::Severity::Error: return tr("Error: ");
        case adif::Severity::Warning: return tr("Warning: ");
        case adif::Severity::Info: return tr("Note: ");
    }
    return "";
}

// ADX files are checked, not changed: the tools that change a log work on ADI records.
bool refuseAdx(NppHandle h) {
    if (!isAdxBuffer(adifhost::buffer())) return false;
    adifhost::showTip(h, adifhost::sci(h, SCI_GETCURRENTPOS),
            adifhost::wrap(tr("ADIF Lint: this is an ADX file. ADIF Lint checks it, but the tools that change a log work on ADI (.adi) files.")));
    return true;
}

// Edits (sorted by position, non-overlapping) applied as one undo step, unchecked: only applyEdits calls it, once it has checked the
// version (tools/check_layers.py fails on a Scintilla write message, or a call of this, anywhere else). Other plugin edits than
// `byUser` ones mark the upload status themselves.
static void writeEdits(NppHandle h, const std::vector<adif::TextEdit> &edits, bool byUser) {
    gEditor.ownEdit = !byUser;
    adifhost::sci(h, SCI_BEGINUNDOACTION);
    for (auto it = edits.rbegin(); it != edits.rend(); ++it) {  // from the end: earlier offsets stay valid
        adifhost::sci(h, SCI_SETTARGETRANGE, (uintptr_t)it->start, (intptr_t)it->end);
        adifhost::sci(h, SCI_REPLACETARGET, (uintptr_t)it->text.size(), (intptr_t)it->text.data());
    }
    adifhost::sci(h, SCI_ENDUNDOACTION);
    gEditor.ownEdit = false;
}

bool applyEdits(NppHandle h, const adifhost::Version &v, const std::vector<adif::TextEdit> &edits, bool byUser) {
    if (!adifhost::current(h, v)) return false;  // worked out from another document, or this one as it was
    if (refuseAdx(h)) return true;  // the edits come from ADI records
    writeEdits(h, edits, byUser);
    return true;
}

// Keep the hand-edit places in step with every change; note the ones you made.
void noteEdit(const SCNotification *n) {
    intptr_t p = n->position, len = n->length;
    bool insert = (n->modificationType & SC_MOD_INSERTTEXT) != 0;
    for (intptr_t &q : gEditor.touched.pos) {
        if (insert) {
            if (q >= p) q += len;
        } else if (q >= p + len) {
            q -= len;
        } else if (q > p) {
            q = p;
        }
    }
    int mod = n->modificationType;
    if (gEditor.ownEdit || !(mod & SC_PERFORMED_USER) || (mod & (SC_PERFORMED_UNDO | SC_PERFORMED_REDO))) return;
    intptr_t b = adifhost::buffer();
    if (gEditor.touched.buffer != b) {
        gEditor.touched.pos.clear();
        gEditor.touched.buffer = b;
    }
    if (gEditor.touched.pos.size() < 256) gEditor.touched.pos.push_back(p);
}

// ── Indicators ──────────────────────────────────────────────────────────────

static int ind(int which) { return gEditor.indicatorBase + which; }

void setIndicatorBase() {
    int start = 0;
    if (adifhost::app(NPPM_ALLOCATEINDICATOR, kIndCount, (intptr_t)&start)) gEditor.indicatorBase = start;
}

void styleIndicators(NppHandle h) {
    bool dark = adifhost::app(NPPM_ISDARKMODEENABLED) != 0;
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
        adifhost::sci(h, SCI_INDICSETSTYLE, (uintptr_t)ind(i), spec[i].style);
        adifhost::sci(h, SCI_INDICSETFORE, (uintptr_t)ind(i), dark ? spec[i].dark : spec[i].light);
        adifhost::sci(h, SCI_INDICSETUNDER, (uintptr_t)ind(i), 0);
    }
}

static void clearIndicatorRange(NppHandle h, int first, int last, intptr_t from, intptr_t to) {
    if (to <= from) return;
    intptr_t old = adifhost::sci(h, SCI_GETINDICATORCURRENT);
    for (int i = first; i <= last; ++i) {
        adifhost::sci(h, SCI_SETINDICATORCURRENT, (uintptr_t)ind(i));
        adifhost::sci(h, SCI_INDICATORCLEARRANGE, (uintptr_t)from, to - from);
    }
    adifhost::sci(h, SCI_SETINDICATORCURRENT, (uintptr_t)old);
}

static void clearDiagnosticMarks(NppHandle h) { clearIndicatorRange(h, kIndError, kIndNote, 0, adifhost::sci(h, SCI_GETLENGTH)); }
void clearColours(NppHandle h) { clearIndicatorRange(h, kIndName, kIndComment, 0, adifhost::sci(h, SCI_GETLENGTH)); }

static void paintDiagnostics(NppHandle h, const adif::LintResult &r) {
    clearDiagnosticMarks(h);
    intptr_t old = adifhost::sci(h, SCI_GETINDICATORCURRENT);
    int current = -1;
    for (const adif::Diagnostic &d : r.diagnostics) {
        int i = ind(d.severity == adif::Severity::Error ? kIndError : d.severity == adif::Severity::Warning ? kIndWarning : kIndNote);
        if (i != current) {
            adifhost::sci(h, SCI_SETINDICATORCURRENT, (uintptr_t)i);
            current = i;
        }
        adifhost::sci(h, SCI_INDICATORFILLRANGE, (uintptr_t)d.start, (intptr_t)(d.end - d.start));
    }
    adifhost::sci(h, SCI_SETINDICATORCURRENT, (uintptr_t)old);
}

// ── Lint cache ──────────────────────────────────────────────────────────────

static bool lastIsFresh(NppHandle h) {
    return gEditor.lastBuffer == adifhost::buffer() && gEditor.lastEdit == adifhost::editCount() &&
           gEditor.lastLength == adifhost::sci(h, SCI_GETLENGTH);
}

const adif::LintResult &lintNow(NppHandle h) {
    adif::LintOptions opt;
    opt.lengthUnit = adifhost::lengthUnit();
    opt.utf8 = adifhost::utf8(h);
    opt.buildModel = true;
    opt.today = adifhost::utcNow("%Y%m%d");
    opt.fileVersion = adifhost::fileVersion();
    if (!isAdxBuffer(adifhost::buffer())) gEditor.last = adif::lint(adifhost::text(h), opt);
    else if (adifhost::options().checkAdx) gEditor.last = adif::lintAdx(adifhost::text(h), opt);
    else gEditor.last = adif::LintResult();
    gEditor.lastBuffer = adifhost::buffer();
    gEditor.lastEdit = adifhost::editCount();
    gEditor.lastLength = adifhost::sci(h, SCI_GETLENGTH);
    return gEditor.last;
}

const adif::LintResult &freshLint(NppHandle h) { return lastIsFresh(h) ? gEditor.last : lintNow(h); }

void invalidate() { gEditor.lastLength = -1; }

// ── Colouring (visible lines only) ──────────────────────────────────────────

void paintColours(NppHandle h) {
    if (!adifhost::options().colour || !lastIsFresh(h)) return;
    const adif::DocModel &m = gEditor.last.model;
    intptr_t len = adifhost::sci(h, SCI_GETLENGTH);
    intptr_t firstVisible = adifhost::sci(h, SCI_GETFIRSTVISIBLELINE);
    intptr_t onScreen = adifhost::sci(h, SCI_LINESONSCREEN);
    intptr_t firstDoc = adifhost::sci(h, SCI_DOCLINEFROMVISIBLE, (uintptr_t)std::max<intptr_t>(0, firstVisible - onScreen));
    intptr_t lastDoc = adifhost::sci(h, SCI_DOCLINEFROMVISIBLE, (uintptr_t)(firstVisible + 2 * onScreen + 1));
    intptr_t from = adifhost::sci(h, SCI_POSITIONFROMLINE, (uintptr_t)firstDoc);
    intptr_t to = adifhost::sci(h, SCI_GETLINEENDPOSITION, (uintptr_t)lastDoc);
    if (from < 0) from = 0;
    if (to > len || to < from) to = len;

    clearIndicatorRange(h, kIndName, kIndComment, from, to);
    intptr_t old = adifhost::sci(h, SCI_GETINDICATORCURRENT);
    auto fill = [&](int which, size_t b, size_t e) {
        size_t lo = std::max<size_t>(b, (size_t)from), hi = std::min<size_t>(e, (size_t)to);
        if (hi <= lo) return;
        adifhost::sci(h, SCI_SETINDICATORCURRENT, (uintptr_t)ind(which));
        adifhost::sci(h, SCI_INDICATORFILLRANGE, (uintptr_t)lo, (intptr_t)(hi - lo));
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
    adifhost::sci(h, SCI_SETINDICATORCURRENT, (uintptr_t)old);
}

void schedulePaint() {
    int64_t mine = ++gEditor.paintToken;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (mine != gEditor.paintToken || !adifhost::ready()) return;
        try {
            NppHandle h = adifhost::scintilla();
            if (isAdifBuffer(adifhost::buffer())) paintColours(h);
        } catch (...) {
        }
    });
}

// ── Validation ──────────────────────────────────────────────────────────────

// The modules that follow the active document are the shell's to tell (ADIFDocumentChangedNotification); adi: an ADI log,
// checked as one.
static void postDocumentChanged(bool adi) {
    [NSNotificationCenter.defaultCenter postNotificationName:ADIFDocumentChangedNotification object:nil userInfo:@{ADIFDocumentIsAdiKey : @(adi)}];
}

// An ADX buffer: its problems marked and the panel and Check Log told; none of the
// ADI tools (colours, log tools, uploads, maps) look at it.
static const adif::LintResult &validateAdx(NppHandle h, bool showDiagnostics) {
    const adif::LintResult &r = lintNow(h);
    styleIndicators(h);
    if (showDiagnostics) paintDiagnostics(h, r);
    else clearDiagnosticMarks(h);
    clearColours(h);
    refreshPanel();
    postDocumentChanged(false);
    return r;
}

// Lint the active buffer, mark its problems and colour it.
const adif::LintResult &validateNow(NppHandle h, bool showDiagnostics) {
    if (isAdxBuffer(adifhost::buffer())) return validateAdx(h, showDiagnostics);
    const adif::LintResult &r = lintNow(h);
    styleIndicators(h);
    if (showDiagnostics) paintDiagnostics(h, r);
    else clearDiagnosticMarks(h);
    paintColours(h);
    refreshPanel();
    postDocumentChanged(true);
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
    if (gEditor.touched.pos.empty()) return;
    if (gEditor.touched.buffer != adifhost::buffer()) {
        gEditor.touched.pos.clear();
        return;
    }
    const adif::LintResult &r = gEditor.last;
    if (!lastIsFresh(h) || r.structuralErrors || !r.fixes.empty() || gEditor.pending.active) return;  // wait for a clean read
    std::string_view text = adifhost::text(h);
    adifhost::Version v = adifhost::version(h);
    std::vector<int> groups;
    for (intptr_t p : gEditor.touched.pos) {
        int gi = adif::groupAt(r.model, (size_t)p);
        if (gi < 0) continue;
        const adif::ModelGroup &grp = r.model.groups[(size_t)gi];
        if (grp.header || (size_t)p >= adif::groupEnd(r.model, grp)) continue;
        int fi = adif::fieldAt(r.model, (size_t)p);
        if (fi >= 0 && adif::isTrackingField(adif::fieldName(text, r.model.fields[(size_t)fi]))) continue;
        groups.push_back(gi);
    }
    gEditor.touched.pos.clear();
    std::vector<adif::TextEdit> edits = adif::markModified(text, r.model, groups, adifhost::lengthUnit(), adifhost::utf8(h));
    if (edits.empty() || adifhost::sci(h, SCI_GETREADONLY)) return;
    if (!editor::applyEdits(h, v, edits)) return;  // worked out in this turn: never stale
    validateNow(h, adifhost::options().autoValidate);
}

void runScheduled() {
    if (!adifhost::ready()) return;
    try {
        NppHandle h = adifhost::scintilla();
        if (isAdxBuffer(adifhost::buffer())) {
            if (adifhost::sci(h, SCI_GETLENGTH) <= kAutoValidateMaxBytes || gEditor.manualBuffers.count(adifhost::buffer()))
                validateAdx(h, adifhost::options().autoValidate);
            return;
        }
        if (!isAdifBuffer(adifhost::buffer())) {
            refreshPanel();
            postDocumentChanged(false);
            return;
        }
        if (adifhost::sci(h, SCI_GETLENGTH) > kAutoValidateMaxBytes && !gEditor.manualBuffers.count(adifhost::buffer())) return;
        validateNow(h, adifhost::options().autoValidate);
        markHandEdits(h);
    } catch (...) {
        // Never let a C++ exception unwind into the host.
    }
}

// Debounce: re-check once typing pauses.
void schedule(double seconds) {
    int64_t mine = ++gEditor.scheduleToken;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (mine == gEditor.scheduleToken) runScheduled();
    });
}

// ── Hover ───────────────────────────────────────────────────────────────────

void onDwellStart(intptr_t pos) {
    if (pos < 0 || gEditor.lastBuffer != adifhost::buffer() || gEditor.last.diagnostics.empty()) return;
    NppHandle h = adifhost::scintilla();
    if (!lastIsFresh(h) || adifhost::sci(h, SCI_AUTOCACTIVE)) return;
    std::string text;
    int shown = 0;
    for (const adif::Diagnostic &d : gEditor.last.diagnostics) {
        if ((intptr_t)d.start > pos) break;  // sorted by start
        if (pos >= (intptr_t)d.end) continue;
        if (shown == 3) {
            text += "\n" + tr("(more problems here)");
            break;
        }
        text += (text.empty() ? "" : "\n") + adifhost::wrap(severityLabel(d.severity) + d.message);
        ++shown;
    }
    if (text.empty()) return;
    adifhost::showTip(h, pos, text);
    gEditor.tipFromDwell = true;
}

void onDwellEnd() {
    if (!gEditor.tipFromDwell) return;
    gEditor.tipFromDwell = false;
    adifhost::sci(adifhost::scintilla(), SCI_CALLTIPCANCEL);
}

}  // namespace editor
