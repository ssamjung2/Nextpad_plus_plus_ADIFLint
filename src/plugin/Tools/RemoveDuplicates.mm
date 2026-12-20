// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Remove Duplicates: the QSOs logged more than once (the same CALL, band and mode, starting within the minutes given), the
// record each keeps, and the others removed in one undo step (logtools::cmdRemoveDuplicates: see LogTools.h). The sets are
// found by adif::findDuplicates (src/core/adif_tools.h).
//
// Identifiers: duplicates.window (its frame is kept under it).
#import "Tools/LogTools.h"
#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "Tools/TaskWindow.h"
#import "UI/Controls.h"
#import "Tools/LogToolsInternal.h"
#import "Foundation/Observe.h"
#include "adif_tools.h"
#include "adif_upload.h"

#include <algorithm>
#include <map>

using namespace adifhost;
using namespace logtools::internal;

namespace logtools::internal {

static struct {
    ADIFTaskWindow *w = nil;
    NSTextField *window = nil;
    NSButton *fill = nil, *remove = nil, *find = nil;
    size_t found = 0;
    intptr_t buffer = 0;
    Version planned;  // the log the duplicates were found in: Remove writes nothing into any other, or into it changed
} dupes;

// The options from the minutes typed, 0 to 1440.
static adif::DupeOptions dupeOptions(NSTextField *f) {
    adif::DupeOptions o;
    long v = parseLong(f);
    o.windowMinutes = (int)std::clamp<long>(v, 0, 1440);
    return o;
}

// The list emptied; `why` said only when it had duplicates in it.
static void dupesClear(NSString *why) {
    if (!dupes.w) return;
    bool had = dupes.found > 0;
    dupes.found = 0;
    [dupes.w.pane.table setRows:kNoRows severities:kNoSev];
    dupes.remove.enabled = NO;
    dupes.remove.title = T(@"Remove Duplicates");
    [dupes.w.pane setDefaultButton:dupes.find];
    if (why && had) [dupes.w.pane setStatus:why severity:-1];
}

// The log was checked again, which a check with no edit does too: the list stays while Remove can still write it as shown, on its
// log unchanged, or with another log active (Remove then asks for it back).
void dupesDocumentChanged() {
    if (!dupes.w || !dupes.found || buffer() != dupes.buffer || current(scintilla(), dupes.planned)) return;
    dupesClear(N(@"The log changed. Find Duplicates again."));
}

// The duplicates found in the log as it is, listed with each set's record kept, those removed and the fields the kept one gains.
static void dupesFind() {
    try {
        NppHandle h = scintilla();
        const adif::LintResult &r = lint(h);
        std::string_view text = adifhost::text(h);
        dupesClear(nil);
        dupes.buffer = buffer();
        dupes.planned = version(h);
        [dupes.w.pane setTarget:logLine()];
        std::string problem = structureProblem(r);
        if (!hasRecords(r) || !problem.empty()) {
            [dupes.w.pane setStatus:ADIFString(hasRecords(r) ? problem : "This document has no ADIF records.") severity:2];
            return;
        }
        std::vector<adif::DupeSet> sets = adif::findDuplicates(text, r.model, dupeOptions(dupes.window));
        std::vector<adif::Record> recs = adif::records(text, r.model);
        std::map<int, const adif::Record *> byGroup;
        for (const adif::Record &rec : recs) byGroup[rec.group] = &rec;
        std::vector<std::vector<std::string>> rows;
        size_t records = 0;
        for (const adif::DupeSet &d : sets) {
            const adif::Record &k = *byGroup[d.keep];
            std::string removed, adds;
            for (int gi : d.remove) removed += (removed.empty() ? "" : ", ") + std::to_string(byGroup[gi]->number);
            for (const auto &f : d.fill) adds += (adds.empty() ? "" : ", ") + f.first;
            rows.push_back({std::to_string(k.number), removed, k.get("CALL"), adif::displayDate(k.get("QSO_DATE")),
                            adif::displayTime(k.get("TIME_ON")), adif::effectiveBand(k), adif::effectiveMode(k), adds});
            records += d.remove.size();
        }
        [dupes.w.pane.table setRows:rows severities:kNoSev];
        dupes.found = sets.size();
        if (sets.empty()) {
            [dupes.w.pane setStatus:@"No duplicates found. Lines repeated for each park of a park-to-park contact (different "
                                    @"SIG_INFO), or with a different STATION_CALLSIGN or MY_SIG_INFO, are not duplicates."
                           severity:-1];
            return;
        }
        dupes.remove.enabled = YES;
        dupes.remove.title = TP(T(@"Remove {n} Record"), T(@"Remove {n} Records"), (long long)records);
        [dupes.w.pane setDefaultButton:dupes.remove];
        [dupes.w.pane setStatus:ADIFString(trf("{qsos} logged more than once: {records} to remove. Each keeps the record with the most fields. "
                                               "Untick any to leave alone.",
                                               {{"qsos", plural(sets.size(), "QSO")}, {"records", plural(records, "record")}}))
                       severity:1];
    } catch (...) {
        [dupes.w.pane setStatus:@"Something went wrong looking for duplicates." severity:2];
    }
}

// Remove refused, the log having changed since the duplicates were found: found again in the log as it is, and the refusal said.
static void dupesFindAgain() {
    dupesFind();
    [dupes.w.pane setNotWritten:ADIFString(notWrittenListChanged())];
}

// The ticked sets removed, found again in the log as it is first. With the copy box ticked, each kept record gains the fields
// only its removed ones have, and one that gains QSO data is marked as changed since any upload.
static void dupesRemove() {
    try {
        if (!dupes.found) return;
        NppHandle h = scintilla();
        if (dupes.buffer != buffer()) {
            [dupes.w.pane setStatus:@"Switch back to the log you checked, then try again." severity:2];
            return;
        }
        if (readOnly(h)) {
            [dupes.w.pane setStatus:@"This document is read-only." severity:2];
            return;
        }
        adif::LintResult r = lint(h);
        std::string_view text = adifhost::text(h);
        std::vector<adif::DupeSet> sets = adif::findDuplicates(text, r.model, dupeOptions(dupes.window));
        if (sets.size() != dupes.found || !structureProblem(r).empty()) {
            if (!current(h, dupes.planned)) return dupesFindAgain();  // the log changed: said as apply's refusal is
            dupesClear(nil);
            [dupes.w.pane setStatus:@"The log changed. Find Duplicates again." severity:1];
            return;
        }
        std::vector<bool> ticked = [dupes.w.pane.table ticked];
        std::vector<adif::DupeSet> chosen;
        size_t removed = 0;
        for (size_t i = 0; i < sets.size(); ++i)
            if (i < ticked.size() && ticked[i]) {
                chosen.push_back(sets[i]);
                removed += sets[i].remove.size();
            }
        if (chosen.empty()) {
            [dupes.w.pane setStatus:@"Nothing is ticked." severity:1];
            return;
        }
        bool fill = dupes.fill.state == NSControlStateValueOn;
        std::vector<adif::TextEdit> edits = adif::duplicateEdits(text, r.model, chosen, fill, lengthUnit(), utf8(h));
        if (fill) {  // a kept record that gains fields has changed since any upload
            std::vector<int> changedData;
            for (const adif::DupeSet &d : chosen)
                for (const auto &f : d.fill)
                    if (!adif::isTrackingField(f.first)) changedData.push_back(d.keep);
            edits = adif::mergeEdits(edits, adif::markModified(text, r.model, changedData, lengthUnit(), utf8(h)));
        }
        dupesClear(nil);
        // The sets the list showed, found again in the log as it is: written only if it is still the log they were found in.
        if (!adifhost::apply(h, dupes.planned, edits)) return dupesFindAgain();
        [dupes.w.pane setStatus:ADIFString("Removed " + plural(removed, "duplicate record") + " (one undo step).") severity:-1];
    } catch (...) {
        [dupes.w.pane setStatus:@"Something went wrong removing the duplicates." severity:2];
    }
}

}  // namespace logtools::internal

namespace logtools {

void cmdRemoveDuplicates() {
    if (!dupes.w) {
        ADIFTaskWindow *w = [[ADIFTaskWindow alloc] initWithTitle:@"Remove Duplicates" identifier:@"duplicates.window"
                                                             size:NSMakeSize(860, 480) headline:NO];
        dupes.w = w;
        dupes.window = ADIFTextField(@"2", 44);
        dupes.window.stringValue = @"2";
        [w.pane addOptionRow:@[ ADIFLabel(@"Same CALL, band and mode, starting within"), dupes.window, ADIFLabel(@"minutes") ]];
        dupes.fill = ADIFCheckbox(@"Copy fields only the removed record has (e.g. GRIDSQUARE) to the one kept", YES);
        [w.pane addOptionRow:@[ dupes.fill ]];
        [w.pane.table setColumns:std::vector<ADIFRecordsColumn>{{"keep", "Keep", 50}, {"remove", "Remove", 80}, {"call", "Call", 90},
                                  {"date", "Date", 84}, {"time", "Time", 64}, {"band", "Band", 50}, {"mode", "Mode", 60}, {"adds", "Adds", 200}}
            checkboxes:YES
              sortable:NO];
        dupes.find = [w.pane addButton:@"Find Duplicates" trailing:NO action:^{ dupesFind(); }];
        dupes.remove = [w.pane addButton:@"Remove Duplicates" trailing:YES action:^{ dupesRemove(); }];
        ui::observe(NSControlTextDidChangeNotification, dupes.window, nil, ^(NSNotification *n) { dupesClear(N(@"Settings changed. Find again.")); });
    }
    dupesFind();
    [dupes.w show];
}

}  // namespace logtools
