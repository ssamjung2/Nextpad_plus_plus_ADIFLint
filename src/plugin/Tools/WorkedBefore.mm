// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Worked Before: a call's QSOs in the other logs, from the logs folder's index (Services/LogsFolder.h). A log tool: its command,
// logtools::cmdWorkedBefore, is declared in Tools/LogTools.h, and the helpers it shares in Tools/LogToolsInternal.h. Its parts:
// the index's status line, the window's state and its refresh, and the command.
//
// Hosting:     a task window (Tools/TaskWindow.h), identifier workedbefore.window.
// Settings:    logsFolder (stored key: never renamed), chosen here or on Settings → Station & Profiles.
#import "Tools/LogTools.h"
#import "Foundation/L10n.h"
#import "Services/LogsFolder.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "Tools/TaskWindow.h"
#import "UI/Controls.h"
#import "Tools/LogToolsInternal.h"
#include "adif_enrich.h"
#include "adif_tools.h"

#include <algorithm>

using namespace adifhost;
using namespace logsfolder;
using namespace logtools::internal;

namespace logtools::internal {

static std::string indexStatus() {
    std::string folder = logsFolder();
    if (folder.empty()) return tr("Choose the folder that holds your logs. Its .adi and .adif files (and those in its subfolders) are searched.");
    std::string where = ADIFStd(tilde(folder));
    if (idx.building && idx.folder != folder) return trf("Reading the logs in {folder}…", {{"folder", where}});
    if (!idx.error.empty()) return trf("Could not read {folder}: {why}.", {{"folder", where}, {"why", idx.error}});
    std::string s = trf("Searched {qsos} in {logs} under {folder}.",
                        {{"qsos", plural(idx.qsos, "QSO")}, {"logs", plural(idx.logs.size(), "log")}, {"folder", where}});
    if (idx.skipped) s += " " + trf("Skipped {files} (unreadable, over 64 MB, or past 5000 files).", {{"files", plural(idx.skipped, "file")}});
    if (idx.building) s += " " + tr("Updating…");
    return s;
}

static struct {
    ADIFTaskWindow *w = nil;
    NSTextField *folder = nil;
    NSSearchField *call = nil;
    std::vector<adif::WorkedHit> hits;
} worked;

static void workedRefresh() {
    if (!worked.w) return;
    worked.folder.stringValue = logsFolder().empty() ? T(@"(none)") : tilde(logsFolder());
    std::string call = ADIFStd(worked.call.stringValue);
    while (!call.empty() && call.back() == ' ') call.pop_back();
    worked.hits = call.empty() ? std::vector<adif::WorkedHit>() : indexLookup(call);
    std::sort(worked.hits.begin(), worked.hits.end(), [](const adif::WorkedHit &a, const adif::WorkedHit &b) {
        return a.contact.date + a.contact.time > b.contact.date + b.contact.time;
    });
    std::vector<std::vector<std::string>> rows;
    for (const adif::WorkedHit &hit : worked.hits)
        rows.push_back({hit.log, adif::displayDate(hit.contact.date), adif::displayTime(hit.contact.time), hit.contact.call,
                        hit.contact.band, hit.contact.mode, hit.contact.myPark, hit.contact.theirPark});
    [worked.w.pane.table setRows:rows severities:kNoSev];
    std::string status = indexStatus();
    if (!call.empty() && !idx.building)
        status = (worked.hits.empty() ? trf("{call}: not in the other logs.", {{"call", adif::lookupCall(call)}})
                                      : adif::workedSummary(adif::lookupCall(call), worked.hits)) +
                 "\n" + status;
    [worked.w.pane setStatus:ADIFString(status) severity:-1];
}

}  // namespace logtools::internal

namespace logtools {

void cmdWorkedBefore() {
    if (!worked.w) {
        ADIFTaskWindow *w = [[ADIFTaskWindow alloc] initWithTitle:@"Worked Before" identifier:@"workedbefore.window"
                                                             size:NSMakeSize(880, 480) headline:NO];
        worked.w = w;
        worked.folder = ADIFLabel(@"");
        worked.folder.lineBreakMode = NSLineBreakByTruncatingMiddle;
        [worked.folder.widthAnchor constraintLessThanOrEqualToConstant:460].active = YES;
        NSButton *choose = [NSButton buttonWithTitle:T(@"Choose…") target:nil action:nil];
        ADIFOnAction(choose, ^{
            chooseOpen(worked.w.window, @"Choose the folder that holds your ADIF logs", true, nil, ^(const std::string &dir) {
                if (dir.empty()) return;
                settings::logsFolder.set(dir);
                indexRebuild();
                workedRefresh();
            });
        });
        NSButton *rescan = [NSButton buttonWithTitle:T(@"Rescan") target:nil action:nil];
        ADIFOnAction(rescan, ^{
            indexRebuild();
            workedRefresh();
        });
        [w.pane addOptionRow:@[ ADIFLabel(@"Logs folder:"), worked.folder, choose, rescan ]];
        worked.call = [[NSSearchField alloc] initWithFrame:NSZeroRect];
        worked.call.placeholderString = T(@"Callsign");
        worked.call.sendsSearchStringImmediately = NO;
        [worked.call.widthAnchor constraintEqualToConstant:200].active = YES;
        ADIFOnAction(worked.call, ^{ workedRefresh(); });
        [w.pane addOptionRow:@[ ADIFLabel(@"Call:"), worked.call, ADIFLabel(@"(portable forms match: VE3/K1ABC/P finds K1ABC)") ]];
        [w.pane.table setColumns:std::vector<ADIFRecordsColumn>{{"log", "Log", 200}, {"date", "Date", 84}, {"time", "Time", 64},
                                  {"call", "Call", 100}, {"band", "Band", 50},
                                  {"mode", "Mode", 60}, {"mypark", "My Park", 90}, {"park", "Their Park", 90}}
            checkboxes:NO
              sortable:YES];
    }
    [worked.w.pane setTarget:logLine()];
    indexRebuild();
    workedRefresh();
    [worked.w show];
    [worked.w.window makeFirstResponder:worked.call];
}

}  // namespace logtools
