// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Activation Tracker: a task window of each POTA, WWFF or SOTA activation in the active log, counted by its program's rule,
// and what each still needs. Its parts: the table and its headline, made from the log, and the command.
//
// Hosting:     logtools::cmdActivationTracker (Tools/LogTools.h); what the log tools share is Tools/LogToolsInternal.h.
// Settings:    trackerProgram (stored key: never renamed)
// Identifiers: tracker.window
// See:         docs/reference/profiles-and-activations.md, "Activation Tracker".
#import "Tools/LogTools.h"
#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "Tools/TaskWindow.h"
#import "UI/Controls.h"
#import "Tools/LogToolsInternal.h"
#include "adif_programs.h"
#include "adif_tools.h"

#include <map>

using namespace adifhost;
using namespace logtools::internal;

namespace logtools::internal {

static struct {
    ADIFTaskWindow *w = nil;
    NSPopUpButton *program = nil;
    std::vector<adif::Activation> acts;
    std::vector<size_t> starts;
} tracker;

static void trackerRefresh() {
    if (!tracker.w) return;
    try {
        NppHandle h = scintilla();
        const adif::LintResult &r = lint(h);
        std::string_view text = adifhost::text(h);
        [tracker.w.pane setTarget:logLine()];
        adif::Program prog = trackerProgram();
        bool wwff = prog == adif::Program::WWFF, sota = prog == adif::Program::SOTA;
        tracker.acts = adif::programActivations(text, r.model, prog);
        tracker.starts.clear();
        std::string today = utcNow("%Y%m%d");
        std::vector<std::vector<std::string>> rows;
        std::vector<int> sev;
        auto join = [](const std::map<std::string, size_t> &m) {
            std::vector<std::pair<std::string, size_t>> v(m.begin(), m.end());
            std::string s;
            for (const auto &kv : v) s += (s.empty() ? "" : " ") + kv.first + ":" + std::to_string(kv.second);
            return s;
        };
        for (const adif::Activation &a : tracker.acts) {
            std::string need = a.activated() ? tr("done") : trf("{n} more", {{"n", std::to_string(a.needed - a.qsos)}});
            std::string when = a.lastDate != a.date ? trf("{from} to {to}",
                                                          {{"from", adif::displayDate(a.date)}, {"to", adif::displayDate(a.lastDate)}})
                                                    : adif::displayDate(a.date);
            rows.push_back({a.park, when, a.station, std::to_string(a.qsos), need, std::to_string(a.p2p),
                            std::to_string(a.duplicates), std::to_string(a.invalid), join(a.bands), join(a.modes),
                            adif::displayTime(a.first), adif::displayTime(a.last)});
            sev.push_back(a.activated() ? 3 : (a.date == today || a.lastDate == today) ? 1 : -1);
            const adif::ModelGroup &g = r.model.groups[(size_t)a.groups.front()];
            tracker.starts.push_back(adif::groupStart(r.model, g));
        }
        [tracker.w.pane.table setRows:rows severities:sev];
        // Headline: today's activations, else the latest one.
        std::string head;
        int headSev = -1;
        std::vector<const adif::Activation *> focus;
        for (const adif::Activation &a : tracker.acts)
            if (a.date == today || a.lastDate == today) focus.push_back(&a);
        bool isToday = !focus.empty();
        if (!isToday && !tracker.acts.empty()) focus.push_back(&tracker.acts.back());
        bool allDone = true;
        for (const adif::Activation *a : focus) {
            std::string when = wwff ? tr("(all days)") : isToday ? tr("today") : trf("on {date}", {{"date", adif::displayDate(a->date)}});
            std::string more = std::to_string(a->needed - a->qsos), count = sota ? plural(a->qsos, "station") : plural(a->qsos, "QSO");
            adif::i18n::Args args = {{"park", a->park}, {"when", when}, {"count", count}, {"more", more}};
            std::string line = a->activated() ? trf(sota ? "{park} {when}: {count}, points scored" : "{park} {when}: {count}, activated", args)
                                              : trf(sota ? "{park} {when}: {count}, {more} more for the summit's points"
                                                         : "{park} {when}: {count}, {more} more to activate",
                                                    args);
            head += (head.empty() ? "" : "\n") + line;
            allDone &= a->activated();
        }
        headSev = allDone ? 3 : 1;
        if (tracker.acts.empty()) {
            const char *name = adif::programName(prog);
            [tracker.w.pane setHeadline:[NSString stringWithFormat:T(@"No %s activations in this log"), name] severity:-1];
            [tracker.w.pane setStatus:wwff   ? N(@"The tracker counts records with MY_WWFF_REF, or MY_SIG WWFF and MY_SIG_INFO.")
                                      : sota ? N(@"The tracker counts records with MY_SOTA_REF, or MY_SIG SOTA and MY_SIG_INFO.")
                                             : N(@"The tracker counts records with MY_SIG POTA and MY_SIG_INFO (or MY_POTA_REF) set to "
                                                 @"your park. New QSO carries them from one contact to the next.")
                             severity:-1];
            return;
        }
        [tracker.w.pane setHeadline:ADIFString(head) severity:headSev];
        [tracker.w.pane setStatus:wwff ? N(@"WWFF: 44 QSOs per reference, gathered over any number of days; the same call counts "
                                           @"again on another band, mode or date (WWFF Global Rules 5.10, 4.6-4.7). Double-click a "
                                           @"row to go to its first record.")
                                  : sota ? N(@"SOTA: one QSO activates a summit; four different stations score its points (from "
                                             @"SOTA guides: check sota.org.uk). The QSOs column counts stations. Double-click a "
                                             @"row to go to its first record.")
                                         : N(@"An activation is 10 QSOs from one park in one UTC day. Each CALL counts once per "
                                             @"band, mode and park-to-park park; repeats and records missing CALL, TIME_ON, BAND or "
                                             @"MODE don't count (POTA rules, 2026-10-04). Double-click a row to go to its first record.")
                         severity:-1];
    } catch (...) {
    }
}

adif::Program trackerProgram() {
    NSInteger i = tracker.program ? tracker.program.indexOfSelectedItem : 0;
    return i == 1 ? adif::Program::WWFF : i == 2 ? adif::Program::SOTA : adif::Program::POTA;
}

void trackerDocumentChanged() {
    if (tracker.w && tracker.w.window.visible) trackerRefresh();
}

}  // namespace logtools::internal

namespace logtools {

void cmdActivationTracker() {
    if (!tracker.w) {
        ADIFTaskWindow *w = [[ADIFTaskWindow alloc] initWithTitle:@"Activation Tracker"
                                                       identifier:@"tracker.window"
                                                             size:NSMakeSize(940, 480)
                                                         headline:YES];
        tracker.w = w;
        tracker.program = ADIFPopup(@[ @"POTA", @"WWFF", @"SOTA" ]);
        std::string saved = settings::trackerProgram.get();
        [tracker.program selectItemAtIndex:saved == "WWFF" ? 1 : saved == "SOTA" ? 2 : 0];
        ADIFOnAction(tracker.program, ^{
            settings::trackerProgram.set(adif::programName(trackerProgram()));
            trackerRefresh();
        });
        [w.pane addOptionRow:@[ ADIFLabel(@"Program:"), tracker.program ]];
        [w.pane.table setColumns:std::vector<ADIFRecordsColumn>{{"park", "Reference", 96}, {"date", "UTC Date", 84}, {"station", "Station", 72},
                                  {"qsos", "QSOs", 44}, {"need", "Needed", 60}, {"p2p", "P2P", 36}, {"dupes", "Dupes", 46},
                                  {"rejected", "Rejected", 62}, {"bands", "Bands", 104}, {"modes", "Modes", 92}, {"first", "First", 56},
                                  {"last", "Last", 56}}
            checkboxes:NO
              sortable:YES];
        w.pane.table.onActivateRow = ^(NSInteger row) {
            if ((size_t)row < tracker.starts.size()) goTo(scintilla(), tracker.starts[(size_t)row], true);
        };
        [w.pane addButton:@"Export Logs…" trailing:NO action:^{ openPotaExport(trackerProgram()); }];
    }
    trackerRefresh();
    [tracker.w show];
}

}  // namespace logtools
