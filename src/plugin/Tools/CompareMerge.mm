// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Compare and Merge Logs: a task window comparing the active log with another log (ADIF, ADX, Cabrillo; WSJT-X's own) QSO by QSO,
// and copying across what is ticked: QSOs only that log has, and the fields this one lacks (or, when asked, has otherwise),
// written as one undo step. Its parts: the other log, the table, the list and Apply, and the commands.
//
// Hosting:     logtools::cmdCompareLogs, cmdCompareWith and cmdImportWsjtxLog (Tools/LogTools.h): the menu, the Logbook's
//              Import, and Import... → WSJT-X log file; what the log tools share is Tools/LogToolsInternal.h.
// Identifiers: compare.window
// See:         docs/reference/log-tools.md, "Tools for the whole log".
#import "Tools/LogTools.h"
#import "Foundation/L10n.h"
#import "Services/Capture.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "Tools/TaskWindow.h"
#import "UI/Controls.h"
#import "Tools/LogToolsInternal.h"
#include "adif_adx.h"
#include "adif_capture.h"
#include "adif_compare.h"
#include "adif_formats.h"
#include "adif_spec.h"
#include "adif_tools.h"
#include "adif_upload.h"

#include <map>
#include <set>
#include <sys/stat.h>

using namespace adifhost;
using namespace logtools::internal;

namespace logtools::internal {

#pragma mark - The other log

enum { kShowDifferences, kShowOnlyThere, kShowOnlyHere, kShowDiffer, kShowSame, kShowAll };

static struct {
    ADIFTaskWindow *w = nil;
    NSTextField *from = nil;
    NSPopUpButton *show = nil;
    NSButton *replace = nil, *sort = nil, *apply = nil;
    std::string path, text;
    adif::LintResult other;
    std::string readPath;  // the file `text` was read from, and when: read again only once it changed (its size, date or file)
    long long readSize = -1, readInode = -1;
    long long readSeconds = 0, readNanoseconds = 0;
    std::vector<adif::CompareRow> rows;  // every QSO of both logs
    std::vector<size_t> shown;           // the table's rows: indexes into rows
    std::string readNote;                // what reading a Cabrillo log found, for the status line ("" for ADIF and ADX)
    bool readWarns = false;              // it left out lines it couldn't read
    std::string counts;                  // "15 only in that log, ..."
    intptr_t buffer = 0;
    adifhost::Version planned;           // the log the list was made from: Apply writes nothing into any other, or into it changed
    bool ready = false;
} cmp;

static bool cmpReplace() { return cmp.replace.state == NSControlStateValueOn; }

// Whether the other log on disk may not be the text read: another file chosen, or the file's size, date or identity changed since.
static bool cmpOtherChanged() {
    struct stat st;
    if (cmp.readPath.empty() || cmp.readPath != cmp.path || stat(cmp.path.c_str(), &st) != 0) return true;
    return (long long)st.st_size != cmp.readSize || (long long)st.st_ino != cmp.readInode ||
           (long long)st.st_mtimespec.tv_sec != cmp.readSeconds || (long long)st.st_mtimespec.tv_nsec != cmp.readNanoseconds;
}

// The other log's text as ADI, so that every kind of log compares alike: an ADX file restated (adxToAdi), a Cabrillo log's QSO
// lines as records (fromCabrillo), and what reading it found kept for the status line.
static bool cmpAsAdi(std::string *error) {
    cmp.readNote.clear();
    cmp.readWarns = false;
    if (adif::isAdx(cmp.text)) {
        std::string adi = adif::adxToAdi(cmp.text);
        if (adi.empty()) {
            *error = tr("it isn't well-formed ADX: Check Log on it says where");
            return false;
        }
        cmp.text = std::move(adi);
        return true;
    }
    if (!adif::isCabrillo(cmp.text)) return true;
    adif::CabrilloImport read = adif::fromCabrillo(cmp.text);
    if (read.records.empty()) {
        *error = read.notes.empty() ? tr("it is a Cabrillo log with no QSO: lines")
                                    : trf("it is a Cabrillo log whose QSO: lines can't be read ({first})", {{"first", read.notes[0]}});
        return false;
    }
    adif::LogExportOptions o;
    o.programVersion = ADIFLINT_VERSION;
    o.created = utcNow("%Y%m%d %H%M%S");
    cmp.text = adif::toAdi(read.records, o, adif::LengthUnit::Bytes, true);
    std::string &note = cmp.readNote;
    note = trf("Read as a Cabrillo log: {qsos}.", {{"qsos", plural(read.records.size(), "QSO")}});
    if (read.digital)
        note += " " + trp("{n} DG QSO has no MODE, since Cabrillo doesn't say which digital mode: it pairs with a QSO here like it in "
                          "every other way.",
                          "{n} DG QSOs have no MODE, since Cabrillo doesn't say which digital mode: each pairs with a QSO here like it in "
                          "every other way.",
                          (long long)read.digital);
    if (read.ignored)
        note += " " + trp("{n} X-QSO line left out, as the log asks.", "{n} X-QSO lines left out, as the log asks.",
                          (long long)read.ignored);
    if (!read.notes.empty()) {
        note += " " + trp("{n} QSO line not read: {first}.", "{n} QSO lines not read; the first, {first}.", (long long)read.notes.size(),
                          {{"first", read.notes[0]}});
        cmp.readWarns = true;
    }
    return true;
}

// The other log read from disk, and when, so that a list made again compares with the same text until the file changes.
static bool cmpRead(std::string *error) {
    cmp.readPath.clear();
    struct stat st;
    bool stamped = stat(cmp.path.c_str(), &st) == 0;
    if (!readFile(cmp.path, kMaxLogBytes, &cmp.text, error)) return false;
    if (!cmpAsAdi(error)) return false;
    cmp.other = lintText(cmp.text);
    if (stamped) {
        cmp.readPath = cmp.path;
        cmp.readSize = (long long)st.st_size, cmp.readInode = (long long)st.st_ino;
        cmp.readSeconds = (long long)st.st_mtimespec.tv_sec, cmp.readNanoseconds = (long long)st.st_mtimespec.tv_nsec;
    }
    return true;
}

#pragma mark - The table

static bool cmpTickable(const adif::CompareRow &r) {
    return r.kind == adif::CompareKind::OnlyThere || !adif::copyChanges(r, cmpReplace()).empty();
}

static std::string cmpWhat(const adif::CompareRow &r) {
    switch (r.kind) {
        case adif::CompareKind::OnlyThere: return tr("only in that log");
        case adif::CompareKind::OnlyHere: return tr("only in this log");
        case adif::CompareKind::Same: return tr("the same");
        case adif::CompareKind::Differ: break;
    }
    std::string out;
    for (const adif::FieldDiff &d : r.diffs)
        out += (out.empty() ? "" : "; ") + d.field + " " + (d.here.empty() ? "—" : d.here) + " | " + (d.there.empty() ? "—" : d.there);
    return out;
}

static void cmpUpdateButton() {
    size_t n = 0;
    std::vector<bool> ticks = [cmp.w.pane.table ticked];
    for (size_t i = 0; i < ticks.size() && i < cmp.shown.size(); ++i) n += ticks[i] && cmpTickable(cmp.rows[cmp.shown[i]]);
    cmp.apply.enabled = cmp.ready && n > 0;
    cmp.apply.title = n ? [NSString stringWithFormat:T(@"Apply %zu"), n] : T(@"Apply");
}

// The table, as the Show popup filters it; ticks kept for rows still shown.
static void cmpShow(bool keepTicks) {
    NSInteger show = cmp.show.indexOfSelectedItem;
    NppHandle h = scintilla();
    const adif::LintResult &r = lint(h);
    std::string_view text = adifhost::text(h);
    std::vector<std::vector<std::string>> rows;
    std::vector<int> sev;
    std::vector<std::string> keys;
    std::vector<bool> ticks, tickable;
    std::map<std::string, int> repeats;
    cmp.shown.clear();
    for (size_t i = 0; i < cmp.rows.size(); ++i) {
        const adif::CompareRow &c = cmp.rows[i];
        bool want = show == kShowAll || (show == kShowDifferences && c.kind != adif::CompareKind::Same) ||
                    (show == kShowOnlyThere && c.kind == adif::CompareKind::OnlyThere) ||
                    (show == kShowOnlyHere && c.kind == adif::CompareKind::OnlyHere) ||
                    (show == kShowDiffer && c.kind == adif::CompareKind::Differ) || (show == kShowSame && c.kind == adif::CompareKind::Same);
        if (!want) continue;
        bool mine = c.here >= 0;
        std::string_view src = mine ? text : std::string_view(cmp.text);
        const adif::DocModel &m = mine ? r.model : cmp.other.model;
        const adif::ModelGroup &g = m.groups[(size_t)(mine ? c.here : c.there)];
        auto get = [&](const char *f) { return std::string(adif::groupValue(src, m, g, f)); };
        std::string band = get("BAND"), mode = get("SUBMODE");
        if (band.empty()) band = adif::bandForFrequency(get("FREQ"));
        if (mode.empty()) mode = get("MODE");
        rows.push_back({c.here >= 0 ? std::to_string(adif::recordNumber(r.model, c.here)) : "",
                        c.there >= 0 ? std::to_string(adif::recordNumber(cmp.other.model, c.there)) : "", get("CALL"),
                        adif::displayDate(get("QSO_DATE")), adif::displayTime(get("TIME_ON")), band, mode, cmpWhat(c)});
        sev.push_back(c.kind == adif::CompareKind::OnlyThere ? 3 : c.kind == adif::CompareKind::Differ ? 1
                      : c.kind == adif::CompareKind::OnlyHere ? 0 : -1);
        // Named by the QSOs themselves, not their places: a record coming or going in either log moves every place after it, and the
        // ticks kept by key would land on other QSOs.
        auto qso = [&](bool inHere, int gi) {
            if (gi < 0) return std::string("-");
            std::string_view s = inHere ? text : std::string_view(cmp.text);
            const adif::DocModel &dm = inHere ? r.model : cmp.other.model;
            const adif::ModelGroup &mg = dm.groups[(size_t)gi];
            std::string k;
            for (const char *f : {"CALL", "QSO_DATE", "TIME_ON", "BAND", "MODE"}) k += std::string(adif::groupValue(s, dm, mg, f)) + "|";
            return k;
        };
        std::string key = qso(true, c.here) + "/" + qso(false, c.there);
        if (int n = ++repeats[key]; n > 1) key += "#" + std::to_string(n);
        keys.push_back(key);
        bool t = cmpTickable(c);
        ticks.push_back(t);
        tickable.push_back(t);
        cmp.shown.push_back(i);
    }
    [cmp.w.pane.table setRows:rows severities:sev keys:keys ticks:ticks keepTicks:keepTicks];
    [cmp.w.pane.table setTickable:tickable];
    cmpUpdateButton();
}

#pragma mark - The list and Apply

static void cmpPlan(bool keepTicks) {
    cmp.ready = false;
    cmp.rows.clear();
    [cmp.w.pane setTarget:logLine()];
    cmp.from.stringValue = cmp.path.empty() ? T(@"(choose a log)") : tilde(cmp.path);
    if (cmp.path.empty()) {
        [cmp.w.pane.table setRows:kNoRows severities:kNoSev];
        cmpUpdateButton();
        [cmp.w.pane setStatus:@"Choose the log to compare this one with. QSOs only that log has can be added, and for QSOs both "
                              @"have, the fields this log lacks (a confirmation, a grid) can be copied over."
                  severity:-1];
        return;
    }
    try {
        NppHandle h = scintilla();
        const adif::LintResult &r = lint(h);
        cmp.buffer = buffer();
        cmp.planned = version(h);
        std::string error;
        auto fail = [&](const std::string &why) {
            [cmp.w.pane.table setRows:kNoRows severities:kNoSev];
            cmpUpdateButton();
            [cmp.w.pane setStatus:ADIFString(why) severity:2];
        };
        if (cmpOtherChanged() && !cmpRead(&error)) return fail(trf("Could not read it: {why}.", {{"why", error}}));
        if (cmp.path == path()) return fail(tr("That is this log. Choose another one."));
        if (!hasRecords(cmp.other)) return fail(tr("That file has no ADIF records."));
        if (!adif::canReformat(cmp.other))
            return fail(tr("That log has structural problems (wrong lengths or broken tags). Open it, run Fix Field Lengths, save it, then "
                           "choose it again."));
        std::string problem = structureProblem(r);
        if (!problem.empty() && hasRecords(r)) return fail(trf("This log: {problem}", {{"problem", problem}}));
        cmp.rows = adif::compareLogs(adifhost::text(h), r.model, cmp.text, cmp.other.model, adif::DupeOptions());
        size_t there = 0, here = 0, differ = 0, same = 0;
        for (const adif::CompareRow &c : cmp.rows)
            (c.kind == adif::CompareKind::OnlyThere ? there : c.kind == adif::CompareKind::OnlyHere ? here
                                                     : c.kind == adif::CompareKind::Differ        ? differ
                                                                                                  : same)++;
        cmp.ready = true;
        cmpShow(keepTicks);
        std::string st = trf("{file}: {there} only there, {here} only here, {differ} in both with differences, {same} the same.",
                             {{"file", fileName(cmp.path)}, {"there", plural(there, "QSO")}, {"here", std::to_string(here)},
                              {"differ", std::to_string(differ)}, {"same", std::to_string(same)}}) +
                         " ";
        st += cmpReplace() ? tr("Ticked QSOs only there are added; for ticked QSOs in both, the fields this log lacks are copied, and the "
                                "ones it has differently replaced.")
                           : tr("Ticked QSOs only there are added; for ticked QSOs in both, the fields this log lacks are copied.");
        int s = -1;
        std::string undefinedFields;
        for (const adif::UserFieldInfo &u : cmp.other.model.userFields) {
            bool known = false;
            for (const adif::UserFieldInfo &t : r.model.userFields) known |= adif::equalsNoCase(t.name, u.name);
            if (!known) undefinedFields += (undefinedFields.empty() ? "" : ", ") + u.name;
        }
        if (!cmp.readNote.empty()) {
            st += " " + cmp.readNote;
            if (cmp.readWarns) s = 1;
        }
        if (!undefinedFields.empty()) {
            st += " " + trf("That log defines user fields this one doesn't ({fields}): add their USERDEF lines to this log's header, or the "
                            "validator will flag them.",
                            {{"fields", undefinedFields}});
            s = 1;
        }
        [cmp.w.pane setStatus:ADIFString(st) severity:s];
    } catch (...) {
        [cmp.w.pane setStatus:@"Something went wrong reading that log." severity:2];
    }
}

static void cmpApply() {
    try {
        if (!cmp.ready) return;
        NppHandle h = scintilla();
        if (cmp.buffer != buffer()) {
            [cmp.w.pane setStatus:@"Switch back to the log you were comparing." severity:2];
            return;
        }
        if (readOnly(h)) {
            [cmp.w.pane setStatus:@"This document is read-only." severity:2];
            return;
        }
        // The list as shown, written only into the log it was made from, with the other log as it was read: either changed, the
        // list is made again and nothing is written.
        if (!current(h, cmp.planned) || cmpOtherChanged()) {
            cmpPlan(true);
            [cmp.w.pane setNotWritten:ADIFString(notWrittenListChanged())];
            return;
        }
        adif::LintResult r = lint(h);  // a copy: the edits below change the document
        std::string text(adifhost::text(h));
        std::vector<bool> ticks = [cmp.w.pane.table ticked];
        std::vector<int> adds, changedData;
        std::vector<adif::CellChange> changes;
        std::set<int> updated;
        for (size_t i = 0; i < ticks.size() && i < cmp.shown.size(); ++i) {
            if (!ticks[i]) continue;
            const adif::CompareRow &c = cmp.rows[cmp.shown[i]];
            if (c.kind == adif::CompareKind::OnlyThere) adds.push_back(c.there);
            for (const adif::CellChange &ch : adif::copyChanges(c, cmpReplace())) {
                changes.push_back(ch);
                updated.insert(ch.group);
                if (!adif::isTrackingField(ch.field)) changedData.push_back(ch.group);
            }
        }
        if (adds.empty() && changes.empty()) {
            [cmp.w.pane setStatus:@"Nothing ticked to apply." severity:1];
            return;
        }
        std::string eolText = eol(h);
        std::string merged = text;
        if (!changes.empty()) {
            std::vector<adif::TextEdit> edits = adif::cellEdits(text, r.model, changes, lengthUnit(), utf8(h));
            edits = adif::mergeEdits(edits, adif::markModified(text, r.model, changedData, lengthUnit(), utf8(h)));
            merged = adif::applyTextEdits(text, edits);
        }
        std::string note;
        if (!adds.empty()) {
            bool blank = merged.find_first_not_of(" \t\r\n") == std::string::npos;
            adif::LintResult mr = lintText(merged);
            std::string records = adif::mergedRecords(cmp.text, cmp.other.model, adds,
                                                      blank ? adif::Layout::RecordPerLine : adif::recordLayout(merged, mr.model), eolText,
                                                      lengthUnit(), utf8(h));
            if (blank) {
                merged = adif::newLogHeader(ADIFLINT_VERSION, utcNow("%Y%m%d %H%M%S"), eolText) + records;
            } else {
                size_t start = 0;
                merged = adif::applyTextEdits(merged, {adif::appendRecord(merged, mr.model, records, eolText, &start)});
            }
            if (cmp.sort.state == NSControlStateValueOn) {
                adif::LintResult sr = lintText(merged);
                if (structureProblem(sr).empty()) {
                    bool changed = false;
                    merged = adif::sortedByTime(merged, sr.model, eolText, &changed);
                    if (changed) note = "sorted";
                }
            }
        }
        if (!adifhost::apply(h, cmp.planned, {adif::minimalEdit(text, merged)})) {
            cmpPlan(true);
            [cmp.w.pane setNotWritten:ADIFString(notWrittenListChanged())];
            return;
        }
        std::string what = adds.empty()      ? trf("updated {records}", {{"records", plural(updated.size(), "record")}})
                           : updated.empty() ? trf("added {qsos}", {{"qsos", plural(adds.size(), "QSO")}})
                                             : trf("added {qsos}, updated {records}",
                                                   {{"qsos", plural(adds.size(), "QSO")}, {"records", plural(updated.size(), "record")}});
        std::string done = trf(note.empty() ? "From {file}: {what} (one undo step)."
                                            : "From {file}: {what}, sorted by date and time (one undo step).",
                               {{"file", fileName(cmp.path)}, {"what", what}});
        cmpPlan(false);
        [cmp.w.pane setStatus:ADIFString(done) severity:3];
    } catch (...) {
        [cmp.w.pane setStatus:@"Something went wrong applying the changes." severity:2];
    }
}

void cmpDocumentChanged() {
    if (cmp.w && cmp.w.window.visible && cmp.ready) cmpPlan(true);
}

}  // namespace logtools::internal

#pragma mark - The commands

namespace logtools {

void cmdCompareLogs() {
    if (!cmp.w) {
        ADIFTaskWindow *w = [[ADIFTaskWindow alloc] initWithTitle:@"Compare and Merge Logs"
                                                       identifier:@"compare.window"
                                                             size:NSMakeSize(940, 560)
                                                         headline:NO];
        cmp.w = w;
        cmp.from = ADIFLabel(@"");
        cmp.from.lineBreakMode = NSLineBreakByTruncatingMiddle;
        [cmp.from.widthAnchor constraintLessThanOrEqualToConstant:520].active = YES;
        NSButton *choose = [NSButton buttonWithTitle:T(@"Choose…") target:nil action:nil];
        ADIFOnAction(choose, ^{
            NSArray<NSString *> *kinds = @[ @"adi", @"adif", @"adx", @"log", @"cbr", @"txt" ];
            void (^chosen)(const std::string &) = ^(const std::string &p) {
                if (p.empty()) return;
                cmp.path = p;
                cmp.readPath.clear();  // chosen again: read again, changed or not
                cmpPlan(false);
            };
            chooseOpen(cmp.w.window, @"Choose the log to compare with: an ADIF, ADX or Cabrillo file", false, kinds, chosen);
        });
        [w.pane addOptionRow:@[ ADIFLabel(@"With:"), cmp.from, choose ]];
        cmp.show = ADIFPopup(@[ @"Differences", @"Only in that log", @"Only in this log", @"In both, different", @"The same", @"Everything" ]);
        ADIFOnAction(cmp.show, ^{
            if (cmp.ready) cmpShow(true);
        });
        cmp.replace = ADIFCheckbox(@"Also replace values that differ", NO);
        ADIFOnAction(cmp.replace, ^{ cmpPlan(true); });
        cmp.sort = ADIFCheckbox(@"Sort by date and time afterwards", YES);
        [w.pane addOptionRow:@[ ADIFLabel(@"Show:"), cmp.show, cmp.replace, cmp.sort ]];
        [w.pane.table setColumns:std::vector<ADIFRecordsColumn>{{"here", "Here", 50}, {"there", "There", 50}, {"call", "Call", 84},
                                                                {"date", "Date", 80}, {"time", "Time", 56}, {"band", "Band", 50},
                                                                {"mode", "Mode", 56}, {"what", "Difference (here | there)", 360}}
            checkboxes:YES
              sortable:NO];
        w.pane.table.onTicksChanged = ^{ cmpUpdateButton(); };
        w.pane.table.onActivateRow = ^(NSInteger row) {  // every difference, and the record in this log
            if (row < 0 || (size_t)row >= cmp.shown.size()) return;
            const adif::CompareRow &c = cmp.rows[cmp.shown[(size_t)row]];
            if (c.here >= 0) {
                NppHandle h = scintilla();
                const adif::LintResult &r = lint(h);
                if ((size_t)c.here < r.model.groups.size()) goTo(h, adif::groupStart(r.model, r.model.groups[(size_t)c.here]), false);
            }
            [cmp.w.pane setStatus:ADIFString(cmpWhat(c)) severity:-1];
        };
        [w.pane addButton:@"Tick All" trailing:NO action:^{
            [cmp.w.pane.table setAllTicked:YES];
            cmpUpdateButton();
        }];
        [w.pane addButton:@"Untick All" trailing:NO action:^{
            [cmp.w.pane.table setAllTicked:NO];
            cmpUpdateButton();
        }];
        cmp.apply = [w.pane addButton:@"Apply" trailing:YES action:^{ cmpApply(); }];
        [w.pane setDefaultButton:cmp.apply];
    }
    cmpPlan(false);
    [cmp.w show];
}

void cmdCompareWith(const std::string &path) {
    cmp.path = path;
    cmp.readPath.clear();  // chosen again: read again, changed or not
    cmdCompareLogs();
}

void cmdImportWsjtxLog() {
    std::string p = capture::wsjtxLogPath();
    bool there = [[NSFileManager defaultManager] fileExistsAtPath:ADIFString(p)];
    if (there) cmp.path = p;
    cmdCompareLogs();
    if (!there)
        [cmp.w.pane
            setStatus:ADIFString(trf("WSJT-X's log isn't at {path} (WSJT-X keeps it there on a Mac). Choose… the wsjtx_log.adi to compare with.",
                                     {{"path", ADIFStd(ADIFString(p).stringByAbbreviatingWithTildeInPath)}}))
             severity:1];
}

}  // namespace logtools
