// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Export Cabrillo: the log as a contest's Cabrillo file, shown in its task window as the options change, then saved
// (logtools::cmdExportCabrillo: see LogTools.h). The file is made by adif::toCabrillo (src/core/adif_formats.h).
//
// Identifiers: export.cabrillo.window (its frame is kept under it).
#import "Tools/LogTools.h"
#import "Tools/Families.h"
#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "Tools/TaskWindow.h"
#import "UI/Controls.h"
#import "Tools/LogToolsInternal.h"
#import "Foundation/Observe.h"
#include "adif_formats.h"
#include "adif_tools.h"

#include <algorithm>
#include <set>

using namespace adifhost;
using namespace logtools::internal;

namespace logtools::internal {

static struct {
    ADIFTaskWindow *w = nil;
    NSComboBox *contest = nil;
    NSTextField *callsign = nil, *grid = nil, *location = nil;
    NSPopUpButton *op = nil, *power = nil;
    adif::CabrilloLog log;
} cab;

// The file made again from the log and the options, shown in the pane, with what it lacks in the status line.
static void cabPlan() {
    if (!cab.w) return;
    try {
        NppHandle h = scintilla();
        const adif::LintResult &r = lint(h);
        [cab.w.pane setTarget:logLine()];
        adif::CabrilloOptions o;
        o.contest = ADIFStd(cab.contest.stringValue);
        o.callsign = ADIFStd(cab.callsign.stringValue);
        o.grid = ADIFStd(cab.grid.stringValue);
        o.location = ADIFStd(cab.location.stringValue);
        o.categoryOperator = cab.op.indexOfSelectedItem > 0 ? ADIFStd(cab.op.titleOfSelectedItem) : "";
        o.categoryPower = cab.power.indexOfSelectedItem > 0 ? ADIFStd(cab.power.titleOfSelectedItem) : "";
        o.createdBy = std::string("ADIF Lint ") + ADIFLINT_VERSION;
        std::set<std::string> ops;
        std::vector<adif::Record> recs = adif::records(adifhost::text(h), r.model);
        for (const adif::Record &rec : recs)
            if (!rec.get("OPERATOR").empty()) ops.insert(rec.get("OPERATOR"));
        for (const std::string &x : ops) o.operators += (o.operators.empty() ? "" : " ") + x;
        cab.log = adif::toCabrillo(recs, o);
        [cab.w.pane setText:ADIFString(cab.log.text)];
        std::string st = plural(cab.log.qsos, "QSO line");
        if (cab.log.incomplete) st += "; " + trf("{lines} show - for a missing report or exchange", {{"lines", plural(cab.log.incomplete, "line")}});
        if (cab.log.skipped)
            st += "; " + trf("{records} left out (no CALL, date, time, band or mode)", {{"records", plural(cab.log.skipped, "record")}});
        st += ". " + tr("The sent and received exchange come from STX_STRING or STX and SRX_STRING or SRX: check the contest's own Cabrillo "
                        "template before you submit.");
        [cab.w.pane setStatus:ADIFString(st) severity:cab.log.incomplete || cab.log.skipped ? 1 : -1];
    } catch (...) {
    }
}

}  // namespace logtools::internal

namespace logtools {

void cmdExportCabrillo() {
    try {
        NppHandle h = scintilla();
        const adif::LintResult &r = lint(h);
        std::vector<adif::Record> recs = adif::records(adifhost::text(h), r.model);
        if (!cab.w) {
            ADIFTaskWindow *w = [[ADIFTaskWindow alloc] initWithTitle:@"Export Cabrillo" identifier:@"export.cabrillo.window"
                                                                 size:NSMakeSize(900, 600) headline:NO];
            cab.w = w;
            [w.pane addOptionRow:@[ ADIFLabel(@"Export:"), families::popup(families::kExport, families::kExportCabrillo) ]];
            cab.contest = ADIFComboBox(@[], 220);
            cab.contest.placeholderString = T(@"e.g. ARRL-SS-CW");
            cab.callsign = ADIFTextField(@"your call", 110);
            [w.pane addOptionRow:@[ ADIFLabel(@"Contest:"), cab.contest, ADIFLabel(@"Callsign:"), cab.callsign ]];
            cab.op = ADIFPopup(@[ @"(operator)", @"SINGLE-OP", @"MULTI-OP", @"CHECKLOG" ]);
            cab.power = ADIFPopup(@[ @"(power)", @"HIGH", @"LOW", @"QRP" ]);
            cab.grid = ADIFTextField(@"grid", 80);
            cab.location = ADIFTextField(@"ARRL section or DX", 130);
            [w.pane addOptionRow:@[ ADIFLabel(@"Category:"), cab.op, cab.power, ADIFLabel(@"Grid:"), cab.grid, ADIFLabel(@"Location:"),
                                    cab.location ]];
            for (NSControl *c in @[ cab.op, cab.power, cab.contest ]) ADIFOnAction(c, ^{ cabPlan(); });
            ui::observe(NSControlTextDidChangeNotification, nil, nil, ^(NSNotification *n) {
                NSView *v = n.object;
                if ([v isKindOfClass:NSView.class] && v.window == cab.w.window) cabPlan();
            });
            [w.pane addButton:@"Save…" trailing:YES action:^{
                std::string name = stem(path().empty() ? std::string("log") : documentName()) + ".log";
                std::string text = cab.log.text;  // as shown at the click: the log may change while the save panel is up
                const size_t qsos = cab.log.qsos;
                chooseSave(cab.w.window, ADIFString(name), @[ @"log", @"cbr" ], ^(const std::string &dest) {
                    if (dest.empty()) return;
                    std::string error;
                    if (!writeFile(dest, text, &error)) [cab.w.pane setStatus:ADIFString("Could not save: " + error) severity:2];
                    else [cab.w.pane setStatus:ADIFString("Saved " + plural(qsos, "QSO") + " to " + fileName(dest) + ".") severity:-1];
                });
            }];
        }
        std::set<std::string> contests;
        std::string grid;
        for (const adif::Record &rec : recs) {
            if (!rec.get("CONTEST_ID").empty()) contests.insert(rec.get("CONTEST_ID"));
            if (grid.empty()) grid = rec.get("MY_GRIDSQUARE");
        }
        [cab.contest removeAllItems];
        for (const std::string &c : contests) [cab.contest addItemWithObjectValue:ADIFString(c)];
        if (!cab.contest.stringValue.length && !contests.empty()) cab.contest.stringValue = ADIFString(*contests.begin());
        if (!cab.callsign.stringValue.length) {
            std::string usual = usualStation(adifhost::text(h), r.model);
            cab.callsign.stringValue = ADIFString(usual.empty() ? settings::stationCall.get() : usual);
        }
        if (!cab.grid.stringValue.length) cab.grid.stringValue = ADIFString(grid.substr(0, std::min<size_t>(grid.size(), 6)));
        cabPlan();
        [cab.w show];
    } catch (...) {
    }
}

}  // namespace logtools
