// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Bulk Edit and Time Shift: a task window making one change to many records (set, replace text in, change the case of,
// remove or rename a field, shift dates and times, fill DISTANCE), previewed before Apply writes it as one undo step. Its
// parts: the window and its settings, the plan, preview and Apply, and the commands.
//
// Hosting:     logtools::cmdBulkEdit, cmdTimeShift and openBulkEdit (Tools/LogTools.h): the menu, and the Log Table's Bulk
//              Edit Selected...; what the log tools share is Tools/LogToolsInternal.h.
// Settings:    timeShiftZone (stored key: never renamed)
// Identifiers: bulkedit.window
// See:         docs/reference/log-tools.md, "Tools for the whole log".
#import "Tools/LogTools.h"
#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"
#import "UI/Theme.h"
#import "Foundation/Strings.h"
#import "Tools/TaskWindow.h"
#import "UI/Controls.h"
#import "Tools/LogToolsInternal.h"
#import "Foundation/Observe.h"
#include "adif_tools.h"
#include "adif_upload.h"

#include <algorithm>
#include <cstdlib>
#include <map>
#include <set>

using namespace adifhost;
using namespace logtools::internal;

namespace logtools::internal {

#pragma mark - The window and its settings

enum { kActSet, kActReplace, kActCase, kActRemove, kActRename, kActShift, kActDistance };
enum { kScopeAll, kScopeSelection, kScopeTable };
// "Only where" operators, in the popup's order.
const adif::RecordFilter::Kind kFilterKinds[] = {
    adif::RecordFilter::Equals,  adif::RecordFilter::Contains, adif::RecordFilter::StartsWith, adif::RecordFilter::EndsWith,
    adif::RecordFilter::OneOf,   adif::RecordFilter::Pattern,  adif::RecordFilter::Regex,      adif::RecordFilter::Less,
    adif::RecordFilter::Greater, adif::RecordFilter::Between,  adif::RecordFilter::Missing,    adif::RecordFilter::Present};
const size_t kFilterKindCount = sizeof(kFilterKinds) / sizeof(kFilterKinds[0]);
enum { kShiftToUtc, kShiftFromUtc, kShiftFixed };

static struct {
    ADIFTaskWindow *w = nil;
    NSPopUpButton *action = nil, *scope = nil, *filterKind = nil, *shiftMode = nil, *textCase = nil;
    NSComboBox *field = nil, *newName = nil, *filterField = nil, *zone = nil;
    NSTextField *zoneInfo = nil;
    NSView *rowShiftMode = nil, *rowZone = nil;
    NSTextField *value = nil, *find = nil, *replace = nil, *days = nil, *hours = nil, *minutes = nil, *filterValue = nil;
    NSButton *onlyMissing = nil, *useFilter = nil, *filterNot = nil, *apply = nil, *preview = nil;
    NSView *rowField = nil, *rowSet = nil, *rowReplace = nil, *rowRename = nil, *rowShift = nil, *rowCase = nil;
    size_t previewCount = 0;
    intptr_t buffer = 0;
    Version planned;      // the log the preview was made from: Apply writes nothing into any other, or into it changed
    adif::ChangePlan plan;  // the changes previewed, on the records previewed: what Apply writes, the selection then being gone
} bulk;

static void bulkClear(NSString *why) {
    if (!bulk.w) return;
    bool had = bulk.previewCount > 0;
    bulk.previewCount = 0;
    bulk.plan = {};
    [bulk.w.pane.table setRows:kNoRows severities:kNoSev];
    bulk.apply.enabled = NO;
    bulk.apply.title = T(@"Apply Changes");
    [bulk.w.pane setDefaultButton:bulk.preview];
    if (why && had) [bulk.w.pane setStatus:why severity:-1];
}

// The log was checked again, which a check with no edit does too (Check Log opening, a tab switch): the preview stays while Apply
// can still write it as shown, on its log unchanged, or with another log active (Apply then asks for it back).
void bulkDocumentChanged() {
    if (!bulk.w || !bulk.previewCount || buffer() != bulk.buffer || current(scintilla(), bulk.planned)) return;
    bulkClear(N(@"The log changed. Preview again."));
}

// A zone by IANA name ("America/Chicago"), else by abbreviation ("CST"); nil if unknown.
static NSTimeZone *zoneNamed(NSString *text) {
    NSString *n = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (!n.length) return nil;
    return [NSTimeZone timeZoneWithName:n] ?: [NSTimeZone timeZoneWithAbbreviation:n.uppercaseString];
}

// "UTC-5:00 now (CDT)" for the zone typed, or a hint.
static void bulkZoneInfo() {
    NSTimeZone *z = zoneNamed(bulk.zone.stringValue);
    if (!z) {
        bulk.zoneInfo.stringValue = T(@"Unknown zone: type a name like America/Chicago");
        bulk.zoneInfo.textColor = theme::error();
        return;
    }
    NSInteger off = z.secondsFromGMT;
    NSString *abbr = [z abbreviation] ?: @"";
    bulk.zoneInfo.stringValue = [NSString stringWithFormat:T(@"UTC%c%ld:%02ld now%@; each QSO uses the offset on its own date"),
                                                           off < 0 ? '-' : '+', (long)labs(off) / 3600, (long)labs(off) % 3600 / 60,
                                                           abbr.length ? [NSString stringWithFormat:@" (%@)", abbr] : @""];
    bulk.zoneInfo.textColor = theme::faint();
    bulk.zoneInfo.toolTip = bulk.zoneInfo.stringValue;  // in full, when a long language cuts it short
}

static void bulkLayout() {
    NSInteger a = bulk.action.indexOfSelectedItem;
    bool fixed = bulk.shiftMode.indexOfSelectedItem == kShiftFixed;
    bulk.rowField.hidden = a == kActShift || a == kActDistance;
    bulk.rowSet.hidden = a != kActSet;
    bulk.rowReplace.hidden = a != kActReplace;
    bulk.rowCase.hidden = a != kActCase;
    bulk.rowRename.hidden = a != kActRename;
    bulk.rowShiftMode.hidden = a != kActShift;
    bulk.rowZone.hidden = a != kActShift || fixed;
    bulk.rowShift.hidden = a != kActShift || !fixed;
    bulkZoneInfo();
    bool filtering = bulk.useFilter.state == NSControlStateValueOn;
    adif::RecordFilter::Kind kind = kFilterKinds[std::clamp<NSInteger>(bulk.filterKind.indexOfSelectedItem, 0, kFilterKindCount - 1)];
    bulk.filterValue.enabled = filtering && kind != adif::RecordFilter::Missing && kind != adif::RecordFilter::Present;
    bulk.filterField.enabled = bulk.filterKind.enabled = bulk.filterNot.enabled = filtering;
    switch (kind) {
        case adif::RecordFilter::OneOf: bulk.filterValue.placeholderString = @"A, B, C"; break;
        case adif::RecordFilter::Pattern: bulk.filterValue.placeholderString = T(@"e.g. K*/P (* any, ? one)"); break;
        case adif::RecordFilter::Regex: bulk.filterValue.placeholderString = T(@"e.g. ^73\\b"); break;
        case adif::RecordFilter::Between: bulk.filterValue.placeholderString = T(@"low, high"); break;
        case adif::RecordFilter::Less:
        case adif::RecordFilter::Greater: bulk.filterValue.placeholderString = T(@"number, date or text"); break;
        case adif::RecordFilter::Missing:
        case adif::RecordFilter::Present: bulk.filterValue.placeholderString = @""; break;
        default: bulk.filterValue.placeholderString = T(@"value"); break;
    }
    bulk.w.window.title = a == kActShift ? T(@"Time Shift") : T(@"Bulk Edit");
}

#pragma mark - The plan

// The records selected in the Log Table (their groups), when it shows the active log: the shell's handler
// (setTableSelectionHandler), as the Log Table is a panel.
static bool (^tableSelection)(std::vector<int> *groups) = nil;

// The plan for the window's settings against the document now.
static bool bulkPlan(NppHandle h, const adif::LintResult &r, adif::ChangePlan *plan, std::string *error) {
    std::string_view text = adifhost::text(h);
    if (!hasRecords(r)) {
        *error = "This document has no ADIF records.";
        return false;
    }
    if (r.structuralErrors) {
        *error = tr("The log has structural problems. Run Fix Field Lengths and fix the errors marked in red first.");
        return false;
    }
    std::vector<int> groups;
    switch (bulk.scope.indexOfSelectedItem) {
        case kScopeSelection: groups = selectionRecords(h, r.model); break;
        case kScopeTable:
            if (!tableSelection || !tableSelection(&groups)) {
                *error = tr("Select records in the Log Table first (it must show this log).");
                return false;
            }
            if (std::find(groups.begin(), groups.end(), -1) != groups.end()) {  // a row's record went, or can't be told from another
                *error = tr("Not written: the table changed as you chose these rows. Find their records and choose them again.");
                return false;
            }
            break;
        default: groups = allRecords(r.model); break;
    }
    if (bulk.useFilter.state == NSControlStateValueOn) {
        adif::RecordFilter f;
        f.kind = kFilterKinds[std::clamp<NSInteger>(bulk.filterKind.indexOfSelectedItem, 0, kFilterKindCount - 1)];
        f.field = ADIFStd(bulk.filterField.stringValue);
        f.value = ADIFStd(bulk.filterValue.stringValue);
        f.invert = bulk.filterNot.state == NSControlStateValueOn;
        if (f.field.empty()) {
            *error = tr("Choose the field for \"Only where\".");
            return false;
        }
        if (std::string why = adif::filterProblem(f); !why.empty()) {
            *error = why;
            return false;
        }
        std::vector<adif::Record> recs = adif::records(text, r.model);
        std::map<int, const adif::Record *> byGroup;
        for (const adif::Record &rec : recs) byGroup[rec.group] = &rec;
        std::vector<int> kept;
        for (int gi : groups)
            if (byGroup.count(gi) && adif::matchesFilter(*byGroup[gi], f)) kept.push_back(gi);
        groups = kept;
    }
    if (groups.empty()) {
        *error = tr("No records match.");
        return false;
    }
    if (bulk.action.indexOfSelectedItem == kActDistance) {
        *plan = adif::planDistance(text, r.model, groups);
    } else if (bulk.action.indexOfSelectedItem == kActShift && bulk.shiftMode.indexOfSelectedItem == kShiftFixed) {
        if (!isInteger(bulk.days) || !isInteger(bulk.hours) || !isInteger(bulk.minutes)) {
            *error = tr("Days, hours and minutes must be whole numbers (negative moves earlier).");
            return false;
        }
        long long minutes = parseLong(bulk.days) * 1440LL + parseLong(bulk.hours) * 60LL + parseLong(bulk.minutes);
        *plan = adif::planTimeShift(text, r.model, groups, minutes);
    } else if (bulk.action.indexOfSelectedItem == kActShift) {
        // Between UTC and a time zone, with that zone's offset (daylight saving included) on each QSO's date.
        NSTimeZone *tz = zoneNamed(bulk.zone.stringValue);
        if (!tz) {
            *error = tr("Unknown time zone. Type a name such as America/Chicago or Europe/London.");
            return false;
        }
        settings::timeShiftZone.set(ADIFStd(tz.name));
        std::string zname = ADIFStd(tz.name);
        auto offsetAt = [tz](long long utc) -> long long {
            return [tz secondsFromGMTForDate:[NSDate dateWithTimeIntervalSince1970:(double)utc]];
        };
        auto when = [](long long t) {
            long long days = t >= 0 ? t / 86400 : (t - 86399) / 86400;
            return adif::displayDate(adif::formatAdifDate((long)days)) + " " +
                   adif::displayTime(adif::formatAdifTime((int)(t - days * 86400), false));
        };
        adif::ShiftFor shiftFor;
        if (bulk.shiftMode.indexOfSelectedItem == kShiftToUtc) {
            shiftFor = [=](long long start, long long *sec, std::string *why) {
                long long utc = 0;
                adif::LocalTime k = adif::localToUtc(start, offsetAt, &utc);
                if (k == adif::LocalTime::Unique) {
                    *sec = utc - start;
                    return true;
                }
                *why = k == adif::LocalTime::Skipped
                           ? trf("{time} didn't happen in {zone} (the clocks went forward)", {{"time", when(start)}, {"zone", zname}})
                           : trf("{time} happened twice in {zone} (the clocks went back); shift it by a fixed amount",
                                 {{"time", when(start)}, {"zone", zname}});
                return false;
            };
        } else {
            shiftFor = [=](long long start, long long *sec, std::string *) {
                *sec = offsetAt(start);
                return true;
            };
        }
        *plan = adif::planTimeShiftWith(text, r.model, groups, shiftFor);
    } else {
        adif::BulkEdit op;
        switch (bulk.action.indexOfSelectedItem) {
            case kActReplace: op.action = adif::BulkAction::Replace; break;
            case kActCase: op.action = adif::BulkAction::Case; break;
            case kActRemove: op.action = adif::BulkAction::Remove; break;
            case kActRename: op.action = adif::BulkAction::Rename; break;
            default: op.action = adif::BulkAction::Set; break;
        }
        static const adif::TextCase cases[] = {adif::TextCase::Upper, adif::TextCase::Lower, adif::TextCase::Title};
        op.textCase = cases[std::clamp<NSInteger>(bulk.textCase.indexOfSelectedItem, 0, 2)];
        op.field = ADIFStd(bulk.field.stringValue);
        if (op.action == adif::BulkAction::Replace) {
            op.find = ADIFStd(bulk.find.stringValue);
            op.value = ADIFStd(bulk.replace.stringValue);
        } else {
            op.value = ADIFStd(bulk.value.stringValue);
        }
        op.newName = ADIFStd(bulk.newName.stringValue);
        op.onlyMissing = bulk.onlyMissing.state == NSControlStateValueOn;
        *plan = adif::planBulkEdit(text, r.model, groups, op);
    }
    if (plan->changes.empty()) {
        *error = plan->skipReason.empty() || plan->skipped == 0
                     ? (plan->skipReason.empty() ? trf("Nothing to change in {records}.", {{"records", plural(groups.size(), "record")}})
                                                 : plan->skipReason)
                     : trf("Nothing to change: {records} skipped because {why}.",
                           {{"records", plural(plan->skipped, "record")}, {"why", plan->skipReason}});
        return false;
    }
    return true;
}

#pragma mark - Preview and Apply

static void bulkPreview() {
    try {
        NppHandle h = scintilla();
        const adif::LintResult &r = lint(h);
        adif::ChangePlan plan;
        std::string error;
        bulkClear(nil);
        bulk.buffer = buffer();
        bulk.planned = version(h);
        [bulk.w.pane setTarget:logLine()];
        if (!bulkPlan(h, r, &plan, &error)) {
            [bulk.w.pane setStatus:ADIFString(error) severity:2];
            return;
        }
        std::vector<std::vector<std::string>> rows;
        for (const adif::PlannedChange &c : plan.changes) {
            std::string now, next, field = c.field;
            switch (c.kind) {
                case adif::PlannedChange::Add: now = tr("(none)"), next = c.after; break;
                case adif::PlannedChange::Change: now = c.before, next = c.after; break;
                case adif::PlannedChange::Remove: now = c.before, next = tr("(removed)"); break;
                case adif::PlannedChange::Rename: field = c.before, now = c.before, next = c.after; break;
            }
            rows.push_back({std::to_string(c.record), c.call, field, now, next});
        }
        [bulk.w.pane.table setRows:rows severities:kNoSev];
        bulk.previewCount = plan.changes.size();
        bulk.plan = plan;
        // What the validator would say afterwards.
        std::string_view text = adifhost::text(h);
        std::string after = adif::applyTextEdits(text, adif::planEdits(text, r.model, plan.changes, lengthUnit(), utf8(h)));
        adif::LintOptions opt;
        opt.lengthUnit = lengthUnit();
        opt.utf8 = utf8(h);
        adif::LintResult ra = adif::lint(after, opt);
        std::string status = trf("{changes} in {records}.",
                                 {{"changes", plural(plan.changes.size(), "change")}, {"records", plural(plan.records, "record")}});
        if (plan.skipped)
            status += " " + trf("{records} skipped: {why}.", {{"records", plural(plan.skipped, "record")}, {"why", plan.skipReason}});
        int sev = -1;
        if (ra.errors > r.errors || ra.warnings > r.warnings) {
            status += " " + trf("Afterwards the log would have {errors} and {warnings} (now {e} and {w}): check the values.",
                                {{"errors", plural(ra.errors, "error")}, {"warnings", plural(ra.warnings, "warning")},
                                 {"e", std::to_string(r.errors)}, {"w", std::to_string(r.warnings)}});
            sev = 1;
        } else {
            status += " " + tr("No new problems. Untick any you don't want, then Apply.");
        }
        [bulk.w.pane setStatus:ADIFString(status) severity:sev];
        bulk.apply.enabled = YES;
        bulk.apply.title = TP(T(@"Apply {n} Change"), T(@"Apply {n} Changes"), (long long)plan.changes.size());
        [bulk.w.pane setDefaultButton:bulk.apply];
    } catch (...) {
        [bulk.w.pane setStatus:@"Something went wrong preparing the changes." severity:2];
    }
}

// Apply refused, the log having changed since the preview: the preview made again from the log as it is, and the refusal said.
static void bulkPreviewAgain() {
    bulkPreview();
    [bulk.w.pane setNotWritten:ADIFString(notWrittenListChanged())];
}

static void bulkApply() {
    try {
        if (!bulk.previewCount) return;
        NppHandle h = scintilla();
        if (bulk.buffer != buffer()) {
            [bulk.w.pane setStatus:@"Switch back to the log you previewed, then Apply." severity:2];
            return;
        }
        if (readOnly(h)) {
            [bulk.w.pane setStatus:@"This document is read-only." severity:2];
            return;
        }
        // The preview's own changes, not a plan made again: the selection, the Log Table's rows and the window's settings may all
        // have moved since, and none of them changes the log's version.
        if (!current(h, bulk.planned)) return bulkPreviewAgain();
        adif::LintResult r = lint(h);  // a copy: the edit below changes the document
        const adif::ChangePlan plan = bulk.plan;
        std::vector<bool> ticked = [bulk.w.pane.table ticked];
        std::vector<adif::PlannedChange> chosen;
        std::set<int> records;
        for (size_t i = 0; i < plan.changes.size(); ++i)
            if (i < ticked.size() && ticked[i]) {
                chosen.push_back(plan.changes[i]);
                records.insert(plan.changes[i].group);
            }
        if (chosen.empty()) {
            [bulk.w.pane setStatus:@"Nothing is ticked." severity:1];
            return;
        }
        std::string_view text = adifhost::text(h);
        std::vector<adif::TextEdit> edits = adif::planEdits(text, r.model, chosen, lengthUnit(), utf8(h));
        // A changed QSO that was already uploaded must be sent again: its status Y becomes M.
        std::vector<int> changedData;
        for (const adif::PlannedChange &c : chosen) {
            bool data = c.kind == adif::PlannedChange::Rename ? !adif::isTrackingField(c.before) || !adif::isTrackingField(c.after)
                                                              : !adif::isTrackingField(c.field);
            if (data) changedData.push_back(c.group);
        }
        edits = adif::mergeEdits(edits, adif::markModified(text, r.model, changedData, lengthUnit(), utf8(h)));
        bulkClear(nil);
        // The changes the preview showed, worked out again from the log as it is: written only if it is still the log previewed.
        if (!adifhost::apply(h, bulk.planned, edits)) return bulkPreviewAgain();
        [bulk.w.pane setStatus:ADIFString(trf("Applied {changes} to {records} (one undo step).",
                                              {{"changes", plural(chosen.size(), "change")}, {"records", plural(records.size(), "record")}}))
                      severity:-1];
    } catch (...) {
        [bulk.w.pane setStatus:@"Something went wrong applying the changes." severity:2];
    }
}

}  // namespace logtools::internal

#pragma mark - The commands

namespace logtools {

void openBulkEdit(bool shift, bool fromTable) {
    try {
        NppHandle h = scintilla();
        const adif::LintResult &r = lint(h);
        if (!bulk.w) {
            ADIFTaskWindow *w = [[ADIFTaskWindow alloc] initWithTitle:@"Bulk Edit"
                                                           identifier:@"bulkedit.window"
                                                                 size:NSMakeSize(760, 620)
                                                             headline:NO];
            bulk.w = w;
            bulk.action = ADIFPopup(@[ @"Set a field", @"Replace text in a field", @"Change case", @"Remove a field",
                                       @"Rename a field", @"Shift date and time", @"Fill DISTANCE from grid squares" ]);
            [w.pane addOptionRow:@[ ADIFLabel(@"Action:"), bulk.action ]];
            bulk.field = ADIFComboBox(@[], 240);
            bulk.field.placeholderString = T(@"e.g. MY_GRIDSQUARE, or NAME, QTH");
            bulk.field.toolTip = T(@"One field, or several separated by commas (not for Rename).");
            bulk.rowField = [w.pane addOptionRow:@[ ADIFLabel(@"Field:"), bulk.field ]];
            bulk.value = ADIFTextField(@"new value", 220);
            bulk.onlyMissing = ADIFCheckbox(@"Only where it is missing or empty", NO);
            bulk.rowSet = [w.pane addOptionRow:@[ ADIFLabel(@"Value:"), bulk.value, bulk.onlyMissing ]];
            bulk.find = ADIFTextField(@"text to find", 160);
            bulk.replace = ADIFTextField(@"replacement", 160);
            bulk.rowReplace = [w.pane addOptionRow:@[ ADIFLabel(@"Find:"), bulk.find, ADIFLabel(@"Replace with:"), bulk.replace,
                                                       ADIFLabel(@"(any case)") ]];
            bulk.textCase = ADIFPopup(@[ @"UPPER CASE", @"lower case", @"Title Case (names and places)" ]);
            bulk.textCase.toolTip = T(@"Title Case writes O'Brien, McDonald and Smith-Jones, keeps II, III and IV, and leaves words "
                                    @"with digits (3RD, W1AW) alone.");
            bulk.rowCase = [w.pane addOptionRow:@[ ADIFLabel(@"Case:"), bulk.textCase ]];
            bulk.newName = ADIFComboBox(@[], 200);
            bulk.rowRename = [w.pane addOptionRow:@[ ADIFLabel(@"New name:"), bulk.newName ]];
            bulk.shiftMode = ADIFPopup(@[ @"From local time to UTC", @"From UTC to local time", @"By a fixed amount" ]);
            bulk.shiftMode.toolTip = T(@"ADIF times are UTC. Use local time to UTC for a log written in local time; UTC to local "
                                     @"time undoes that.");
            bulk.rowShiftMode = [w.pane addOptionRow:@[ ADIFLabel(@"Convert:"), bulk.shiftMode ]];
            NSMutableArray *zones = [NSTimeZone.knownTimeZoneNames mutableCopy];
            [zones sortUsingSelector:@selector(compare:)];
            bulk.zone = ADIFComboBox(zones, 200);
            bulk.zone.placeholderString = T(@"e.g. America/Chicago");
            bulk.zoneInfo = ADIFLabel(@"");
            bulk.zoneInfo.font = theme::small();
            bulk.zoneInfo.lineBreakMode = NSLineBreakByTruncatingTail;
            [bulk.zoneInfo setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                                    forOrientation:NSLayoutConstraintOrientationHorizontal];
            bulk.rowZone = [w.pane addOptionRow:@[ ADIFLabel(@"Time zone:"), bulk.zone, bulk.zoneInfo ]];
            bulk.days = ADIFTextField(@"0", 50);
            bulk.hours = ADIFTextField(@"0", 50);
            bulk.minutes = ADIFTextField(@"0", 50);
            bulk.rowShift = [w.pane addOptionRow:@[ ADIFLabel(@"Shift by:"), bulk.days, ADIFLabel(@"days"), bulk.hours,
                                                     ADIFLabel(@"hours"), bulk.minutes, ADIFLabel(@"minutes (negative: earlier)") ]];
            bulk.rowShift.toolTip = T(@"Moves QSO_DATE and TIME_ON, and QSO_DATE_OFF and TIME_OFF, across midnight as needed. "
                                    @"Times keep their HHMM or HHMMSS form.");
            bulk.scope = ADIFPopup(@[ @"All records", @"Records in the editor selection", @"Records selected in the Log Table" ]);
            [w.pane addOptionRow:@[ ADIFLabel(@"Records:"), bulk.scope ]];
            bulk.useFilter = ADIFCheckbox(@"Only where", NO);
            bulk.filterField = ADIFComboBox(@[], 140);
            bulk.filterField.placeholderString = T(@"field");
            bulk.filterNot = ADIFCheckbox(@"not", NO);
            bulk.filterNot.toolTip = T(@"The records that don't match: not is, not contains, not between…");
            bulk.filterKind = ADIFPopup(@[ @"is", @"contains", @"starts with", @"ends with", @"is one of", @"matches pattern",
                                           @"matches regular expression", @"is less than", @"is greater than", @"is between",
                                           @"is missing", @"is present" ]);
            bulk.filterKind.toolTip = T(@"Text ignores case. Less, greater and between compare numbers and dates by value. "
                                      @"A pattern matches the whole value (* any run, ? one character); a regular expression "
                                      @"is found anywhere (use ^ and $ to anchor it).");
            bulk.filterValue = ADIFTextField(@"value", 150);
            [w.pane addOptionRow:@[ bulk.useFilter, bulk.filterField, bulk.filterNot, bulk.filterKind, bulk.filterValue ]];
            [w.pane.table setColumns:std::vector<ADIFRecordsColumn>{{"record", "Record", 56}, {"call", "Call", 90}, {"field", "Field", 130},
                                      {"now", "Now", 150}, {"new", "New", 200}}
                checkboxes:YES
                  sortable:NO];
            bulk.preview = [w.pane addButton:@"Preview" trailing:NO action:^{ bulkPreview(); }];
            [w.pane addButton:@"Tick All" trailing:NO action:^{ [bulk.w.pane.table setAllTicked:YES]; }];
            [w.pane addButton:@"Untick All" trailing:NO action:^{ [bulk.w.pane.table setAllTicked:NO]; }];
            bulk.apply = [w.pane addButton:@"Apply Changes" trailing:YES action:^{ bulkApply(); }];
            for (NSControl *c in @[ bulk.action, bulk.scope, bulk.filterKind, bulk.onlyMissing, bulk.useFilter, bulk.shiftMode, bulk.zone,
                                    bulk.textCase, bulk.filterNot ])
                ADIFOnAction(c, ^{
                    bulkLayout();
                    bulkClear(N(@"Settings changed. Preview again."));
                });
            ui::observe(NSControlTextDidChangeNotification, nil, nil, ^(NSNotification *n) {
                NSView *v = n.object;
                if ([v isKindOfClass:NSView.class] && v.window == bulk.w.window) {
                    if (v == bulk.zone) dispatch_async(dispatch_get_main_queue(), ^{ bulkZoneInfo(); });
                    bulkClear(N(@"Settings changed. Preview again."));
                }
            });
            ui::observe(NSComboBoxSelectionDidChangeNotification, nil, nil, ^(NSNotification *n) {
                NSView *v = n.object;
                if ([v isKindOfClass:NSView.class] && v.window == bulk.w.window) {
                    if (v == bulk.zone) dispatch_async(dispatch_get_main_queue(), ^{ bulkZoneInfo(); });
                    bulkClear(N(@"Settings changed. Preview again."));
                }
            });
        }
        NSArray<NSString *> *names = nsList(fieldChoices(adifhost::text(h), r.model));
        for (NSComboBox *c in @[ bulk.field, bulk.newName, bulk.filterField ]) {
            [c removeAllItems];
            [c addItemsWithObjectValues:names];
        }
        if (!bulk.zone.stringValue.length) {
            std::string saved = settings::timeShiftZone.get();
            bulk.zone.stringValue = saved.empty() ? NSTimeZone.localTimeZone.name : ADIFString(saved);
        }
        if (shift) [bulk.action selectItemAtIndex:kActShift];
        else if (bulk.action.indexOfSelectedItem == kActShift) [bulk.action selectItemAtIndex:kActSet];
        if (fromTable) [bulk.scope selectItemAtIndex:kScopeTable];
        bulkLayout();
        bulkClear(nil);
        bulk.buffer = buffer();
        [bulk.w.pane setTarget:logLine()];
        [bulk.w.pane setStatus:shift ? N(@"ADIF dates and times are UTC. Convert a log written in local time to UTC (or back), "
                                         @"with daylight saving taken from each QSO's date, or move times by a fixed amount. "
                                         @"Preview shows each change before anything is written.")
                                     : N(@"Preview shows each change before anything is written. Apply is one undo step.")
                      severity:-1];
        [bulk.w show];
    } catch (...) {
    }
}

void cmdBulkEdit() { openBulkEdit(false, false); }
void cmdTimeShift() { openBulkEdit(true, false); }

void setTableSelectionHandler(bool (^handler)(std::vector<int> *groups)) { tableSelection = handler; }

}  // namespace logtools
