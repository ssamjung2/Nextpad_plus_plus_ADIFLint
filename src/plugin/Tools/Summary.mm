// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Log Summary: the log's numbers, as text (adif::summaryReport, src/core/adif_tools.h) or as charts (adif::summaryStats,
// src/core/adif_stats.h, drawn by UI/Charts.h), to copy or to save as a PNG (logtools::cmdSummary: see LogTools.h).
//
// Settings:    summaryView ("text" or "charts"; a stored key, never renamed).
// Identifiers: summary.window (its frame is kept under it), summary.view, summary.charts.
#import "Tools/LogTools.h"
#import "UI/Charts.h"
#import "Services/Country.h"
#import "Foundation/Clipboard.h"
#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "Tools/TaskWindow.h"
#import "UI/Controls.h"
#import "Tools/LogToolsInternal.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include "adif_stats.h"
#include "adif_tools.h"

#include <cstdlib>

using namespace adifhost;
using namespace logtools::internal;

namespace logtools::internal {

static struct {
    ADIFTaskWindow *w = nil;
    NSSegmentedControl *view = nil;  // Text or Charts (remembered: summaryView)
    ADIFChartsView *charts = nil;
    NSButton *exportPng = nil;
} summary;

static bool summaryCharts() { return summary.view.selectedSegment == 1; }

// The text or the charts made again from the log, with a warning when the log has errors.
static void summaryRefresh() {
    if (!summary.w) return;
    try {
        NppHandle h = scintilla();
        const adif::LintResult &r = lint(h);
        [summary.w.pane setTarget:logLine()];
        std::string_view text = adifhost::text(h);
        if (summaryCharts()) {
            [summary.charts setStats:adif::summaryStats(text, r.model, &ADIFCountries())];
            [summary.w.pane setDocumentView:summary.charts];
        } else {
            [summary.w.pane setText:ADIFString(adif::summaryReport(text, r.model, documentName()))];
        }
        summary.exportPng.hidden = !summaryCharts();
        [summary.w.pane setStatus:r.errors ? ADIFString(trf("The log has {errors}; records with problems may be counted wrongly.",
                                                            {{"errors", plural(r.errors, "error")}}))
                                           : @""
                         severity:r.errors ? 1 : -1];
    } catch (...) {
    }
}

void summaryDocumentChanged() {
    if (summary.w && summary.w.window.visible) summaryRefresh();
}

}  // namespace logtools::internal

namespace logtools {

void cmdSummary() {
    if (!summary.w) {
        ADIFTaskWindow *w = [[ADIFTaskWindow alloc] initWithTitle:@"Log Summary" identifier:@"summary.window" size:NSMakeSize(680, 720) headline:NO];
        summary.w = w;
        // Text (the numbers, a table) or Charts (the same, drawn).
        summary.view = [NSSegmentedControl segmentedControlWithLabels:@[ T(@"Text"), T(@"Charts") ]
                                                         trackingMode:NSSegmentSwitchTrackingSelectOne
                                                               target:nil
                                                               action:nil];
        summary.view.identifier = @"summary.view";
        summary.view.selectedSegment = settings::summaryView.get() == "charts" ? 1 : 0;
        ADIFOnAction(summary.view, ^{
            settings::summaryView.set(summaryCharts() ? "charts" : "text");
            summaryRefresh();
        });
        [w.pane addOptionRow:@[ summary.view ]];
        summary.charts = [[ADIFChartsView alloc] initWithFrame:NSMakeRect(0, 0, 640, 400)];
        summary.charts.identifier = @"summary.charts";
        [w.pane addButton:@"Copy" trailing:NO action:^{
            NSPasteboard *pb = clipboard::pasteboard();
            [pb clearContents];
            if (summaryCharts()) {
                [pb setData:[summary.charts pngData] forType:NSPasteboardTypePNG];
            } else {
                std::string text = adif::summaryReport(adifhost::text(scintilla()), lint(scintilla()).model, documentName());
                [pb setString:ADIFString(text) forType:NSPasteboardTypeString];
            }
            [summary.w.pane setStatus:@"Copied." severity:-1];
        }];
        summary.exportPng = [w.pane addButton:@"Export PNG…" trailing:NO action:^{
            std::string base = documentName();
            if (size_t dot = base.rfind('.'); dot != std::string::npos) base.resize(dot);
            NSData *png = [summary.charts pngData];  // taken at the click: the charts may be drawn again while the save panel is up
            chooseSave(summary.w.window, ADIFString(base + " summary.png"), @[ @"png" ], ^(const std::string &path) {
                if (path.empty()) return;
                bool ok = [png writeToFile:ADIFString(path) atomically:YES];
                [summary.w.pane setStatus:ok ? TF(@"Saved {file}.", @{@"file" : ADIFString(path).lastPathComponent})
                                             : T(@"Could not save the charts.")
                                 severity:ok ? -1 : 2];
            });
        }];
    }
    summaryRefresh();
    [summary.w show];
}

}  // namespace logtools
