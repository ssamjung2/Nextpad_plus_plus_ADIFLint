// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Check Log: see CheckLog.h. Its parts: the rows (a problem, or one repeated in many records), the list made from a check of
// the active log, repairing the ticked rows, and the window.
#import "Tools/CheckLog.h"
#import "Foundation/L10n.h"

#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "Tools/TaskWindow.h"
#import "UI/Controls.h"
#include "adif_edit.h"
#include "adif_tools.h"

#include "Scintilla.h"

#include <cctype>
#include <map>
#include <set>

using namespace adifhost;

#pragma mark - The rows

namespace {

const char *kShow[] = {N_("All problems"), N_("With a repair"), N_("Errors"), N_("Warnings"), N_("Notes")};

// One row: a problem, or with grouping on, every record with the same problem.
struct Row {
    std::string key;
    std::vector<adif::Diagnostic> diags;  // in document order
    std::string field;
};

struct Check {
    ADIFTaskWindow *w = nil;
    NSPopUpButton *show = nil, *version = nil;  // version: the ADIF version the checks follow, as in Settings
    NSTextField *versionNote = nil;             // which one they followed, and the log's own
    NSButton *group = nil, *repair = nil, *fixLengths = nil;
    intptr_t buffer = 0;
    Version planned;        // the log the list was made from: Repair writes nothing into any other, or into it changed
    std::vector<Row> rows;  // in table-row order
};
Check chk;

bool grouping() { return chk.group.state == NSControlStateValueOn; }

bool wanted(const adif::Diagnostic &d, NSInteger show) {
    switch (show) {
        case 1: return !d.fixes.empty();
        case 2: return d.severity == adif::Severity::Error;
        case 3: return d.severity == adif::Severity::Warning;
        case 4: return d.severity == adif::Severity::Info;
        default: return true;
    }
}

// The field a problem is on: as the check said, else the specifier at its start.
std::string fieldOf(const adif::Diagnostic &d, const adif::LintResult &r, std::string_view doc) {
    std::string field = d.field;
    if (field.empty()) {
        int fi = adif::fieldAt(r.model, d.start);
        if (fi >= 0) field = std::string(adif::fieldName(doc, r.model.fields[(size_t)fi]));
        for (char &c : field) c = (char)std::toupper((unsigned char)c);
    }
    return field;
}

// The same problem in several records shares a key when grouping (what it says, not where).
std::string keyOf(const adif::Diagnostic &d, const std::string &field, bool grouped) {
    std::string k = std::to_string((int)d.severity) + "|" + d.code + "|" + field + "|" + d.message;
    return grouped ? k : std::to_string(d.start) + "|" + k;
}

// Problems shown, as rows, from a lint of the active document.
std::vector<Row> rowsFor(const adif::LintResult &r, std::string_view doc, NSInteger show, bool grouped) {
    std::vector<Row> rows;
    std::map<std::string, size_t> at;
    for (const adif::Diagnostic &d : r.diagnostics) {
        if (!wanted(d, show)) continue;
        std::string field = fieldOf(d, r, doc), key = keyOf(d, field, grouped);
        auto it = at.find(key);
        if (it == at.end()) {
            at[key] = rows.size();
            rows.push_back(Row{key, {d}, field});
        } else {
            rows[it->second].diags.push_back(d);
        }
    }
    return rows;
}

#pragma mark - The list

size_t tickedRepairs() {
    std::vector<bool> ticks = [chk.w.pane.table ticked];
    size_t n = 0;
    for (size_t i = 0; i < ticks.size() && i < chk.rows.size(); ++i)
        if (ticks[i] && !chk.rows[i].diags.front().fixes.empty()) n += chk.rows[i].diags.size();
    return n;
}

void updateButtons(const adif::LintResult &r) {
    size_t n = tickedRepairs();
    chk.repair.title = n ? [NSString stringWithFormat:T(@"Repair %zu Ticked"), n] : T(@"Repair Ticked");
    chk.repair.enabled = n > 0;
    chk.fixLengths.enabled = !r.fixes.empty();
}

// List the active log's problems. keepTicks: after an edit, rows you unticked stay unticked.
void plan(bool keepTicks) {
    if (!chk.w) return;
    try {
        NppHandle h = scintilla();
        chk.buffer = buffer();
        const adif::LintResult &r = lint(h);
        chk.planned = version(h);
        std::string_view doc = text(h);
        [chk.w.pane setTarget:TF(@"Log: {name}", @{@"name" : ADIFString(documentName())})];
        NSInteger choice = [chk.version indexOfItemWithRepresentedObject:ADIFString(adifVersionChoice())];
        [chk.version selectItemAtIndex:choice < 0 ? 0 : choice];
        std::string note = r.declaredVersion.empty()
                               ? trf("Checked against ADIF {version}; the log declares no version.", {{"version", r.checkedVersion}})
                               : trf("Checked against ADIF {version}; the log declares ADIF {declared}.",
                                     {{"version", r.checkedVersion}, {"declared", r.declaredVersion}});
        if (!r.schemaVersion.empty() && r.schemaVersion != r.checkedVersion)
            note += " " + trf("ADX schemas: ADIF {version}'s.", {{"version", r.schemaVersion}});
        chk.versionNote.stringValue = ADIFString(note);
        chk.rows = rowsFor(r, doc, chk.show.indexOfSelectedItem, grouping());
        std::vector<std::vector<std::string>> rows;
        std::vector<int> severities;
        std::vector<std::string> keys;
        std::vector<bool> ticks, tickable;
        for (const Row &row : chk.rows) {
            const adif::Diagnostic &d = row.diags.front();
            int gi = adif::groupAt(r.model, d.start);
            int record = gi >= 0 ? adif::recordNumber(r.model, gi) : 0;
            intptr_t line = sci(h, SCI_LINEFROMPOSITION, d.start) + 1;
            const char *sev = d.severity == adif::Severity::Error ? "error" : d.severity == adif::Severity::Warning ? "warning" : "note";
            std::string where = record ? std::to_string(record) : std::string(gi >= 0 ? "header" : "");
            std::string problem = d.message;
            if (row.diags.size() > 1) {
                where += " +" + std::to_string(row.diags.size() - 1);
                problem = "(" + plural(row.diags.size(), "record") + ") " + problem;
            }
            rows.push_back({where, std::to_string(line), sev, row.field, problem, d.fixes.empty() ? std::string() : d.fixLabel});
            severities.push_back(d.severity == adif::Severity::Error ? 2 : d.severity == adif::Severity::Warning ? 1 : 0);
            keys.push_back(row.key);
            ticks.push_back(!d.fixes.empty() && !d.dropsData);  // a removal waits for your tick
            tickable.push_back(!d.fixes.empty());
        }
        [chk.w.pane.table setRows:rows severities:severities keys:keys ticks:ticks keepTicks:keepTicks];
        [chk.w.pane.table setTickable:tickable];  // a tick box only where there is a repair
        size_t repairable = 0;
        for (const adif::Diagnostic &d : r.diagnostics) repairable += !d.fixes.empty();
        if (r.diagnostics.empty()) {
            [chk.w.pane setHeadline:@"No problems found." severity:3];
        } else if (!r.schemaVersion.empty()) {  // ADX: the schemas' findings and ADIF Lint's own, apart
            std::string head = trf("Schemas: {errors}, {warnings}  ·  ADIF Lint: {lintErrors}, {lintWarnings}",
                                   {{"errors", plural(r.schemaErrors, "error")}, {"warnings", plural(r.schemaWarnings, "warning")},
                                    {"lintErrors", plural(r.errors - r.schemaErrors, "error")},
                                    {"lintWarnings", plural(r.warnings - r.schemaWarnings, "warning")}});
            [chk.w.pane setHeadline:ADIFString(head) severity:r.errors ? 2 : r.warnings ? 1 : 0];
        } else {
            std::string head = plural(r.errors, "error") + ", " + plural(r.warnings, "warning") + ", " + plural(r.infos, "note");
            if (repairable) head += "  ·  " + trf("{n} can be repaired", {{"n", std::to_string(repairable)}});
            [chk.w.pane setHeadline:ADIFString(head) severity:r.errors ? 2 : r.warnings ? 1 : 0];
        }
        std::string st;
        if (r.structuralErrors)
            st = tr("Wrong data lengths or broken tags leave some records' boundaries unclear: press Fix Field Lengths first. Their other repairs wait "
                    "until then.");
        else if (repairable)
            st = tr("Ticked rows with a repair are fixed together as one undo step. Click a row to see it in the editor.");
        else
            st = tr("Click a row to see it in the editor. Rows without a repair need your judgement.");
        if (r.truncated) st += " " + trf("Only the first {n} problems are listed.", {{"n", std::to_string(r.diagnostics.size())}});
        [chk.w.pane setStatus:ADIFString(st) severity:r.structuralErrors ? 1 : -1];
        updateButtons(r);
    } catch (...) {
    }
}

#pragma mark - Repairing

void repairTicked() {
    try {
        NppHandle h = scintilla();
        if (buffer() != chk.buffer) {
            [chk.w.pane setStatus:@"Switch back to the log the list shows." severity:2];
            return;
        }
        if (readOnly(h)) {
            [chk.w.pane setStatus:@"This document is read-only." severity:2];
            return;
        }
        adif::LintResult r = lint(h);  // a copy: the edits change the document
        std::vector<bool> ticks = [chk.w.pane.table ticked];
        std::set<std::string> chosen;
        for (size_t i = 0; i < ticks.size() && i < chk.rows.size(); ++i)
            if (ticks[i] && !chk.rows[i].diags.front().fixes.empty()) chosen.insert(chk.rows[i].key);
        // The same rows from the log as it is now, so every record of a ticked group is repaired.
        std::vector<adif::Diagnostic> todo;
        for (const Row &row : rowsFor(r, text(h), chk.show.indexOfSelectedItem, grouping()))
            if (chosen.count(row.key))
                for (const adif::Diagnostic &d : row.diags)
                    if (!d.fixes.empty()) todo.push_back(d);
        size_t applied = 0;
        std::vector<adif::TextEdit> edits = adif::quickFixEdits(text(h), r.model, todo, lengthUnit(), utf8(h), &applied);
        if (edits.empty() && !current(h, chk.planned)) {  // the log changed: said as apply's refusal is
            plan(true);
            [chk.w.pane setNotWritten:ADIFString(notWrittenListChanged())];
            return;
        }
        if (edits.empty()) {  // the list made again first: it sets the status, which then says why
            plan(true);
            [chk.w.pane setStatus:todo.empty() ? N(@"The log changed since the list was made; it has been checked again.")
                                               : N(@"Those repairs wait for Fix Field Lengths (their records have wrong lengths).")
                         severity:1];
            return;
        }
        // The ticked rows' repairs, found again in the log as it is: written only if it is still the log the list was made from.
        if (!adifhost::apply(h, chk.planned, edits)) {
            plan(true);
            [chk.w.pane setNotWritten:ADIFString(notWrittenListChanged())];
            return;
        }
        plan(true);
        [chk.w.pane setStatus:ADIFString(trf("Repaired {problems} (one undo step). A repair can reveal another: the list shows what is left.",
                                             {{"problems", plural(applied, "problem")}}))
                     severity:3];
    } catch (...) {
        [chk.w.pane setStatus:@"Something went wrong repairing the log." severity:2];
    }
}

void goToRow(NSInteger row, bool focus) {
    if (row < 0 || (size_t)row >= chk.rows.size() || buffer() != chk.buffer) return;
    goTo(scintilla(), chk.rows[(size_t)row].diags.front().start, focus);
}

}  // namespace

#pragma mark - The window

namespace checklog {

void cmdCheckLog() {
    if (!chk.w) {
        ADIFTaskWindow *w = [[ADIFTaskWindow alloc] initWithTitle:@"Check Log" identifier:@"checklog.window" size:NSMakeSize(960, 580) headline:YES];
        chk.w = w;
        NSMutableArray *items = [NSMutableArray array];
        for (const char *s : kShow) [items addObject:@(s)];
        chk.show = ADIFPopup(items);
        ADIFOnAction(chk.show, ^{ plan(true); });
        NSSearchField *filter = [[NSSearchField alloc] initWithFrame:NSZeroRect];
        filter.placeholderString = T(@"Filter: field, words…");
        filter.sendsSearchStringImmediately = YES;
        [filter.widthAnchor constraintEqualToConstant:240].active = YES;
        ADIFOnAction(filter, ^{ [chk.w.pane.table setFilter:filter.stringValue]; });
        chk.group = ADIFCheckbox(@"One row for a problem repeated in many records", settings::checkLogGroup.get());
        ADIFOnAction(chk.group, ^{
            settings::checkLogGroup.set(grouping());
            plan(false);
        });
        [w.pane addOptionRow:@[ ADIFLabel(@"Show:"), chk.show, filter, chk.group ]];
        // The specification to check against: the same choice as Settings → Linting, so the marks agree.
        chk.version = ADIFPopup(@[]);
        chk.version.identifier = @"checklog.version";
        for (const auto &[value, title] : adifVersionChoices()) {
            [chk.version addItemWithTitle:ADIFString(title)];
            chk.version.lastItem.representedObject = ADIFString(value);
        }
        ADIFOnAction(chk.version, ^{
            try {
                chooseAdifVersion(ADIFStd(chk.version.selectedItem.representedObject ?: @""));
            } catch (...) {
            }
            plan(true);
        });
        chk.versionNote = ADIFLabel(@"");
        chk.versionNote.textColor = NSColor.secondaryLabelColor;
        [w.pane addOptionRow:@[ ADIFLabel(@"Check against:"), chk.version, chk.versionNote ]];
        [w.pane.table setColumns:std::vector<ADIFRecordsColumn>{{"record", "Record", 76}, {"line", "Line", 48}, {"severity", "Kind", 60},
                                                                {"field", "Field", 120}, {"problem", "Problem", 380}, {"repair", "Repair", 230}}
            checkboxes:YES
              sortable:YES];
        chk.repair = [w.pane addButton:@"Repair Ticked" trailing:NO action:^{ repairTicked(); }];
        chk.fixLengths = [w.pane addButton:@"Fix Field Lengths" trailing:NO action:^{
            fixLengths();
            plan(true);
        }];
        [w.pane addButton:@"Tick All" trailing:NO action:^{
            [chk.w.pane.table setAllTicked:YES];
            try {
                updateButtons(lint(scintilla()));
            } catch (...) {
            }
        }];
        [w.pane addButton:@"Untick All" trailing:NO action:^{
            [chk.w.pane.table setAllTicked:NO];
            try {
                updateButtons(lint(scintilla()));
            } catch (...) {
            }
        }];
        [w.pane setDefaultButton:chk.repair];
        w.pane.table.onTicksChanged = ^{
            try {
                updateButtons(lint(scintilla()));
            } catch (...) {
            }
        };
        w.pane.table.onSelectionChanged = ^{
            std::vector<NSInteger> sel = [chk.w.pane.table selectedRows];
            if (sel.size() == 1) goToRow(sel[0], false);
        };
        w.pane.table.onActivateRow = ^(NSInteger row) { goToRow(row, true); };
    }
    try {
        validate(scintilla());  // treat the active document as ADIF, whatever its extension
    } catch (...) {
    }
    plan(true);
    [chk.w show];
}

void documentChanged() {
    static int64_t token = 0;
    int64_t mine = ++token;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (mine != token || !chk.w || !chk.w.window.visible) return;
        plan(true);
    });
}

}  // namespace checklog
