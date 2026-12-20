// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Record Panel and the document: what it shows (the record under the caret and a line about the log), its edits, and its
// place in Nextpad++'s docking manager. The panel's own view is Editor/RecordPanel.h; the calls are declared in Editor/Editor.h.
//
// Hosting:     Nextpad++'s docking manager (NPPM_DMM_REGISTERPANEL, Nextpad++ 1.0.3 and later), else a floating window host.
// Settings:    panelSort, the table's sort (stored key: never renamed).
// Identifiers: record.window (its own window, with an older host).
#import "Editor/EditorInternal.h"

#import <Cocoa/Cocoa.h>

#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"
#import "Editor/RecordPanel.h"
#import "UI/Theme.h"
#import "Windowing/WindowHost.h"
#include "NppPluginInterfaceMac.h"
#include "Scintilla.h"
#include "adif_edit.h"
#include "adif_lint.h"
#include "adif_spec.h"
#include "adif_tools.h"
#include "adif_upload.h"

#include <algorithm>
#include <string>
#include <string_view>
#include <vector>

namespace editor {

#pragma mark - What the panel shows

bool panelVisible() {
    if (!gEditor.panel) return false;
    if (gEditor.panelWindow) return gEditor.panelWindow.visible;
    return gEditor.panel.view.window != nil;
}

// The whole log in a line: its problems, the QSOs waiting for each upload service it
// uses, and today's POTA activation. Rebuilt only when the document changes.
static void logHealth(NppHandle h, const adif::LintResult &r, std::string *line, int *severity) {
    intptr_t length = adifhost::sci(h, SCI_GETLENGTH);
    if (gEditor.healthBuffer == adifhost::buffer() && gEditor.healthEdit == adifhost::editCount() && gEditor.healthLength == length) {
        *line = gEditor.health;
        *severity = gEditor.healthSeverity;
        return;
    }
    using adifhost::plural;
    std::string out;
    if (r.errors || r.warnings) out = plural(r.errors, "error") + ", " + plural(r.warnings, "warning");
    else out = r.infos ? plural(r.infos, "note") : std::string("No problems");
    int sev = r.errors ? 2 : r.warnings ? 1 : -1;
    std::string_view text = adifhost::text(h);
    if (r.structuralErrors == 0 && r.records) {
        // Uploads: only the services this log has been sent to.
        std::string waiting;
        for (size_t k = 0; k < adif::kUploadServices; ++k) {
            adif::UploadService s = (adif::UploadService)k;
            std::vector<adif::UploadItem> items = adif::uploadItems(text, r.model, s);
            // Used: something was sent (Y, or M after an edit). A downloaded log often says N
            // for services you never use (QRZ.com writes EQSL_QSL_SENT N).
            bool used = std::any_of(items.begin(), items.end(), [](const adif::UploadItem &i) {
                return adif::equalsNoCase(i.status, "Y") || adif::equalsNoCase(i.status, "M");
            });
            size_t n = (size_t)std::count_if(items.begin(), items.end(), [](const adif::UploadItem &i) { return adif::uploadWanted(i); });
            if (used && n)
                waiting += (waiting.empty() ? "" : ", ") + std::string(s == adif::UploadService::QRZ ? "QRZ" : adif::uploadServiceName(s)) +
                           " " + std::to_string(n);
        }
        if (!waiting.empty()) out += "  ·  " + trf("to upload: {services}", {{"services", waiting}});
        // Today's activation.
        std::string today = adifhost::utcNow("%Y%m%d");
        for (const adif::Activation &a : adif::activations(text, r.model, settings::stationCall.get())) {
            if (a.date != today) continue;
            out += "  ·  " + (a.activated() ? trf("{park} today: {n} QSOs, activated", {{"park", a.park}, {"n", std::to_string(a.qsos)}})
                                            : trf("{park} today: {n} of {needed}",
                                                  {{"park", a.park}, {"n", std::to_string(a.qsos)}, {"needed", std::to_string(a.needed)}}));
            break;
        }
    }
    gEditor.healthBuffer = adifhost::buffer();
    gEditor.healthEdit = adifhost::editCount();
    gEditor.healthLength = length;
    gEditor.health = out;
    gEditor.healthSeverity = sev;
    *line = out;
    *severity = sev;
}

static ADIFPanelSnapshot buildSnapshot(NppHandle h) {
    ADIFPanelSnapshot s;
    gEditor.panelGroupStart = -1;
    gEditor.panelNames.clear();
    if (isAdxBuffer(adifhost::buffer())) {
        // No fields to list: the panel's record tools are ADI's. The two checks, apart.
        const adif::LintResult &r = freshLint(h);
        using adifhost::plural;
        s.title = r.schemaVersion.empty()
                      ? tr("ADX file: not well-formed XML, so nothing else is checked yet.")
                      : trf("ADX file, {records}: checked against the ADIF {version} schemas and ADIF Lint's rules. Hover a squiggle for details.",
                            {{"records", plural(r.records, "record")}, {"version", r.schemaVersion}});
        s.health = trf("Schemas: {errors}, {warnings}  ·  ADIF Lint: {lintErrors}, {lintWarnings}",
                       {{"errors", plural(r.schemaErrors, "error")}, {"warnings", plural(r.schemaWarnings, "warning")},
                        {"lintErrors", plural(r.errors - r.schemaErrors, "error")},
                        {"lintWarnings", plural(r.warnings - r.schemaWarnings, "warning")}});
        s.healthSeverity = r.errors ? 2 : r.warnings ? 1 : r.infos ? 0 : -1;
        return s;
    }
    if (!isAdifBuffer(adifhost::buffer())) {
        s.title = tr("Not an ADIF document (.adi or .adx). Use Check Log to treat it as one.");
        return s;
    }
    const adif::LintResult &r = freshLint(h);
    const adif::DocModel &m = r.model;
    std::string_view text = adifhost::text(h);
    logHealth(h, r, &s.health, &s.healthSeverity);
    intptr_t caret = adifhost::sci(h, SCI_GETCURRENTPOS);
    int gi = adif::groupAt(m, (size_t)caret);
    if (gi < 0 && !m.groups.empty()) gi = 0;
    if (gi < 0) {
        s.title = tr("No fields yet. Type '<' to add one.");
        return s;
    }
    const adif::ModelGroup &grp = m.groups[(size_t)gi];
    size_t start = adif::groupStart(m, grp);
    intptr_t line = adifhost::sci(h, SCI_LINEFROMPOSITION, start) + 1;
    s.hasGroup = true;
    s.title = grp.header ? tr("Header")
                         : trf("Record {n} of {count}",
                               {{"n", std::to_string(adif::recordNumber(m, gi))}, {"count", std::to_string(adif::recordCount(m))}});
    s.title += "  ·  " + trf("line {n}", {{"n", std::to_string(line)}});
    s.canPrevious = gi > 0;
    s.canNext = (size_t)gi + 1 < m.groups.size();
    gEditor.panelGroupStart = (intptr_t)start;
    gEditor.panelBuffer = adifhost::buffer();

    auto worst = [](int a, adif::Severity s) { return std::max(a, (int)s); };
    for (size_t i = 0; i < grp.fieldCount; ++i) {
        const adif::ModelField &f = m.fields[grp.firstField + i];
        ADIFPanelRow row;
        row.name = std::string(adif::fieldName(text, f));
        row.value = std::string(adif::fieldValue(text, f));
        row.choices = adif::valueChoices(text, m, &grp, row.name);
        if (!row.choices.empty() && std::find(row.choices.begin(), row.choices.end(), row.value) == row.choices.end() &&
            !row.value.empty())
            row.choices.insert(row.choices.begin(), row.value);
        std::string problems;
        for (const adif::Diagnostic &d : r.diagnostics) {
            if (d.start >= f.valueE || d.end <= f.tagB) continue;
            if (row.severity < (int)d.severity) {
                row.severity = worst(row.severity, d.severity);
                row.note = d.message;
            }
            problems += severityLabel(d.severity) + d.message + "\n";
            if (!d.fixes.empty()) row.repair += (row.repair.empty() ? "" : "; ") + d.fixLabel;
        }
        row.tooltip = problems + adif::describeField(m, row.name);
        if ((intptr_t)f.tagB <= caret && caret <= (intptr_t)f.valueE) s.selectedRow = (int)i;
        gEditor.panelNames.push_back(row.name);
        s.rows.push_back(std::move(row));
    }
    // Problems on the record as a whole sit on its <EOR>/<EOH>.
    if (grp.markerB != adif::kNoPos) {
        for (const adif::Diagnostic &d : r.diagnostics) {
            if (d.start >= grp.markerE || d.end <= grp.markerB) continue;
            if (!s.footer.empty()) s.footer += "\n";
            s.footer += d.message;
            s.footerSeverity = std::max(s.footerSeverity, (int)d.severity);
            if (!d.fixes.empty()) s.footerRepair += (s.footerRepair.empty() ? "" : "; ") + d.fixLabel;
        }
    }
    for (const std::string &n : adif::fieldNameChoices(m, grp.header))
        if (n != "EOR" && n != "EOH") s.addableNames.push_back(n);
    return s;
}

void refreshPanel() {
    if (!adifhost::ready() || !panelVisible()) return;
    try {
        [gEditor.panel update:buildSnapshot(adifhost::scintilla())];
    } catch (...) {
    }
}

void schedulePanelRefresh() {
    if (!panelVisible()) return;
    int64_t mine = ++gEditor.panelToken;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.12 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (mine == gEditor.panelToken) refreshPanel();
    });
}

#pragma mark - Its edits

// The group the panel shows, found again in a fresh lint; nullptr if the document changed so that the panel's rows don't match,
// or another is active.
static const adif::ModelGroup *panelGroup(NppHandle h, const adif::LintResult &r) {
    if (gEditor.panelGroupStart < 0 || gEditor.panelBuffer != adifhost::buffer()) return nullptr;
    int gi = adif::groupAt(r.model, (size_t)gEditor.panelGroupStart);
    if (gi < 0) return nullptr;
    const adif::ModelGroup &grp = r.model.groups[(size_t)gi];
    if ((intptr_t)adif::groupStart(r.model, grp) != gEditor.panelGroupStart || grp.fieldCount != gEditor.panelNames.size()) return nullptr;
    std::string_view text = adifhost::text(h);
    for (size_t i = 0; i < grp.fieldCount; ++i)
        if (adif::fieldName(text, r.model.fields[grp.firstField + i]) != gEditor.panelNames[i]) return nullptr;
    return &grp;
}

static void panelEdit(void (^make)(NppHandle h, const adif::LintResult &r, const adif::ModelGroup &grp,
                                   std::vector<adif::TextEdit> &edits)) {
    // Deferred: never change the table from inside its own delegate callback.
    dispatch_async(dispatch_get_main_queue(), ^{
        try {
            NppHandle h = adifhost::scintilla();
            if (adifhost::sci(h, SCI_GETREADONLY)) {
                NSBeep();
                [gEditor.panel sayRefused:T(@"This document is read-only.")];
                return;
            }
            const adif::LintResult &r = lintNow(h);
            adifhost::Version v = adifhost::version(h);
            const adif::ModelGroup *grp = panelGroup(h, r);
            if (!grp) {
                NSBeep();
                refreshPanel();
                [gEditor.panel sayRefused:T(@"Not changed: the record changed in the log. The panel shows it as it is now.")];
                return;
            }
            std::vector<adif::TextEdit> edits;
            make(h, r, *grp, edits);
            std::string_view text = adifhost::text(h);
            edits.erase(std::remove_if(edits.begin(), edits.end(),
                                       [&](const adif::TextEdit &e) { return text.substr(e.start, e.end - e.start) == e.text; }),
                        edits.end());
            if (!edits.empty() && !editor::applyEdits(h, v, edits, true)) {  // worked out in this turn: never stale
                NSBeep();
                refreshPanel();
                [gEditor.panel sayRefused:T(@"Not changed: the record changed in the log. The panel shows it as it is now.")];
                return;
            }
            validateNow(h, settings::autoValidate.get());
        } catch (...) {
        }
    });
}

#pragma mark - The panel made, shown and given back

static void createPanel() {
    if (gEditor.panel) return;
    gEditor.panel = [[ADIFRecordPanel alloc] init];
    gEditor.panel.onEditValue = ^(NSInteger row, NSString *value) {
        std::string v = [ADIFRecordPanel valueFromDisplay:value];
        panelEdit(^(NppHandle h, const adif::LintResult &r, const adif::ModelGroup &grp, std::vector<adif::TextEdit> &edits) {
            if (row < 0 || (size_t)row >= grp.fieldCount) return;
            edits.push_back(adif::setFieldValue(adifhost::text(h), r.model.fields[grp.firstField + (size_t)row], v, adifhost::lengthUnit(),
                                                adifhost::utf8(h)));
        });
    };
    gEditor.panel.onAddField = ^(NSString *name, NSString *value) {
        std::string n = name.UTF8String ?: "", v = [ADIFRecordPanel valueFromDisplay:value];
        panelEdit(^(NppHandle h, const adif::LintResult &r, const adif::ModelGroup &grp, std::vector<adif::TextEdit> &edits) {
            edits.push_back(adif::insertField(adifhost::text(h), r.model, grp, n, v, adifhost::lengthUnit(), adifhost::utf8(h)));
        });
    };
    gEditor.panel.onRemoveField = ^(NSInteger row) {
        panelEdit(^(NppHandle h, const adif::LintResult &r, const adif::ModelGroup &grp, std::vector<adif::TextEdit> &edits) {
            if (row < 0 || (size_t)row >= grp.fieldCount) return;
            edits.push_back(adif::removeField(adifhost::text(h), r.model, grp, (size_t)row));
        });
    };
    gEditor.panel.onRepairRow = ^(NSInteger row) {
        panelEdit(^(NppHandle h, const adif::LintResult &r, const adif::ModelGroup &grp, std::vector<adif::TextEdit> &edits) {
            // The repairs of the problems on that field (row -1: on the record's <EOR>).
            size_t b, e;
            if (row >= 0 && (size_t)row < grp.fieldCount) {
                const adif::ModelField &f = r.model.fields[grp.firstField + (size_t)row];
                b = f.tagB, e = f.valueE;
            } else if (row < 0 && grp.markerB != adif::kNoPos) {
                b = grp.markerB, e = grp.markerE;
            } else {
                return;
            }
            std::vector<adif::Diagnostic> mine;
            for (const adif::Diagnostic &d : r.diagnostics)
                if (!d.fixes.empty() && d.start < e && d.end > b) mine.push_back(d);
            edits = adif::quickFixEdits(adifhost::text(h), r.model, mine, adifhost::lengthUnit(), adifhost::utf8(h));
        });
    };
    gEditor.panel.onGoToRecord = ^(NSInteger delta) {
        try {
            NppHandle h = adifhost::scintilla();
            const adif::LintResult &r = freshLint(h);
            int gi = adif::groupAt(r.model, (size_t)std::max<intptr_t>(0, gEditor.panelGroupStart));
            int target = gi + (int)delta;
            if (target < 0 || (size_t)target >= r.model.groups.size()) return;
            adifhost::sci(h, SCI_GOTOPOS, adif::groupStart(r.model, r.model.groups[(size_t)target]));
            adifhost::sci(h, SCI_SCROLLCARET);
            refreshPanel();
        } catch (...) {
        }
    };
    gEditor.panel.onRevealRow = ^(NSInteger row) {
        try {
            NppHandle h = adifhost::scintilla();
            const adif::LintResult &r = freshLint(h);
            const adif::ModelGroup *grp = panelGroup(h, r);
            if (!grp || row < 0 || (size_t)row >= grp->fieldCount) return;
            const adif::ModelField &f = r.model.fields[grp->firstField + (size_t)row];
            adifhost::sci(h, SCI_SETSEL, f.gt + 1, (intptr_t)f.valueE);
            adifhost::sci(h, SCI_SCROLLCARET);
        } catch (...) {
        }
    };
    gEditor.panel.valuesForField = ^NSArray<NSString *> *(NSString *name) {
        NSMutableArray *out = [NSMutableArray array];
        try {
            NppHandle h = adifhost::scintilla();
            const adif::LintResult &r = freshLint(h);
            const adif::ModelGroup *grp = panelGroup(h, r);
            for (const std::string &v : adif::valueChoices(adifhost::text(h), r.model, grp, name.UTF8String ?: ""))
                [out addObject:@(v.c_str())];
        } catch (...) {
        }
        return out;
    };
    gEditor.panel.onSortChanged = ^(NSString *column, BOOL ascending) {
        settings::panelSort.set(std::string(column.UTF8String ?: "pos") + (ascending ? ":a" : ":d"));
    };
    {
        std::string sort = settings::panelSort.get();  // "field:a"; empty: the record's own order
        size_t colon = sort.find(':');
        if (colon != std::string::npos)
            [gEditor.panel setSortColumn:@(sort.substr(0, colon).c_str()) ascending:sort.substr(colon + 1) != "d"];
    }
    gEditor.panelHandle = (uint64_t)adifhost::app(NPPM_DMM_REGISTERPANEL, (uintptr_t)(__bridge void *)gEditor.panel.view, (intptr_t)"ADIF Record");
    if (!gEditor.panelHandle) {
        // An older host (before Nextpad++ 1.0.3) has no docking manager for plugins: a floating utility window instead, a window
        // host's, so it opens where it was left (kept by its identifier, as a task window is) and themes itself as it shows.
        gEditor.panelWindow = windowing::makeHost(nullptr, windowing::HostKind::FloatingPanel, NSMakeRect(200, 200, 360, 440),
                                                  NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable |
                                                      NSWindowStyleMaskUtilityWindow,
                                                  T(@"ADIF Record"), @"record.window");
        gEditor.panelWindow.hidesOnDeactivate = YES;
        gEditor.panelWindow.contentView = gEditor.panel.view;
    }
}

void showPanel(bool show) {
    if (show) {
        createPanel();
        if (gEditor.panelHandle) adifhost::app(NPPM_DMM_SHOWPANEL, (uintptr_t)gEditor.panelHandle);
        else [gEditor.panelWindow orderFront:nil];
        refreshPanel();
    } else if (gEditor.panel) {
        if (gEditor.panelHandle) adifhost::app(NPPM_DMM_HIDEPANEL, (uintptr_t)gEditor.panelHandle);
        else [gEditor.panelWindow orderOut:nil];
    }
}

void unregisterPanel() {
    if (gEditor.panelHandle) adifhost::app(NPPM_DMM_UNREGISTERPANEL, (uintptr_t)gEditor.panelHandle);
    gEditor.panelHandle = 0;
}

}  // namespace editor
