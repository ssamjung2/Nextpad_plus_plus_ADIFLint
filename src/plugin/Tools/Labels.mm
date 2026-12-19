// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Print QSL Labels: see Labels.h. Its parts: the labels made from the log, the PDF, Mark as Sent, and the window.
#import "Tools/Labels.h"
#import "Foundation/L10n.h"

#import "Tools/Families.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "Tools/TaskWindow.h"
#import "UI/Controls.h"
#import "UI/Presenting.h"
#import "Foundation/Observe.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include "Scintilla.h"
#include "adif_labels.h"
#include "adif_tools.h"

#include <set>

using namespace adifhost;

namespace labels {
namespace {

#pragma mark - The labels

struct {
    ADIFTaskWindow *w = nil;
    NSPopUpButton *which = nil, *sheet = nil;
    NSTextField *start = nil, *from = nil, *closing = nil;
    NSButton *save = nil, *mark = nil;
    std::vector<adif::QslLabel> labels;
    std::vector<int> groups;  // the records the labels are for
    intptr_t buffer = 0;
    Version planned;  // the log the labels were made from: Mark as Sent writes nothing into any other, or into it changed
} lw;

const adif::LabelSheet &chosenSheet() {
    const std::vector<adif::LabelSheet> &all = adif::labelSheets();
    NSInteger i = lw.sheet.indexOfSelectedItem;
    return all[(size_t)(i >= 0 && (size_t)i < all.size() ? i : 0)];
}

// The callsign the labels are from: as typed, else the first record's station callsign, else the one in Settings.
std::string myCall(std::string_view text, const adif::DocModel &m) {
    std::string typed = ADIFStd(lw.from.stringValue);
    if (!typed.empty()) return typed;
    for (const adif::Record &r : adif::records(text, m))
        if (std::string s = adif::stationCall(r); !s.empty()) return s;
    return settings::stationCall.get();
}

// The labels made again from the log and the options: the table, the buttons and the status line.
void plan() {
    if (!lw.w) return;
    try {
        NppHandle h = scintilla();
        const adif::LintResult &r = lint(h);
        std::string_view text = adifhost::text(h);
        lw.buffer = buffer();
        lw.planned = version(h);
        [lw.w.pane setTarget:TF(@"Log: {name}", @{@"name" : ADIFString(documentName())})];
        if (lw.which.indexOfSelectedItem == 1) {  // the records the editor selection touches
            size_t b = (size_t)sci(h, SCI_GETSELECTIONSTART), e = (size_t)sci(h, SCI_GETSELECTIONEND);
            lw.groups.clear();
            for (size_t i = 0; i < r.model.groups.size(); ++i) {
                const adif::ModelGroup &g = r.model.groups[i];
                size_t gb = adif::groupStart(r.model, g), ge = adif::groupEnd(r.model, g);
                if (!g.header && (b == e ? (gb <= b && b <= ge) : (gb < e && ge > b))) lw.groups.push_back((int)i);
            }
        } else {
            lw.groups = adif::qslWanted(text, r.model);
        }
        const adif::LabelSheet &sheet = chosenSheet();
        lw.labels = adif::qslLabels(text, r.model, lw.groups, sheet.perLabel);
        std::string me = myCall(text, r.model), closing = ADIFStd(lw.closing.stringValue);
        lw.from.placeholderString = me.empty() ? T(@"your callsign") : ADIFString(me);
        std::vector<std::vector<std::string>> rows;
        for (size_t i = 0; i < lw.labels.size(); ++i) {
            std::vector<std::string> lines = adif::labelLines(lw.labels[i], me, closing);
            std::string qsos;
            for (size_t k = 1; k + (closing.empty() && me.empty() ? 0 : 1) < lines.size(); ++k) qsos += (qsos.empty() ? "" : "  ·  ") + lines[k];
            rows.push_back({std::to_string(i + 1), lw.labels[i].call, lw.labels[i].via, qsos});
        }
        [lw.w.pane.table setRows:rows severities:std::vector<int>()];
        long start = std::max(1L, (long)lw.start.integerValue);
        size_t perPage = (size_t)(sheet.columns * sheet.rows);
        size_t pages = lw.labels.empty() ? 0 : ((size_t)start - 1 + lw.labels.size() + perPage - 1) / perPage;
        lw.save.enabled = !lw.labels.empty();
        lw.mark.enabled = !lw.groups.empty();
        lw.mark.title = lw.groups.empty() ? T(@"Mark as Sent") : ADIFString(trf("Mark {qsos} as Sent", {{"qsos", plural(lw.groups.size(), "QSO")}}));
        std::string st =
            lw.labels.empty()
                ? (lw.which.indexOfSelectedItem == 1 ? tr("No records in the editor selection.")
                                                     : tr("No cards to send: no record has QSL_SENT R (requested) or Q (queued)."))
                : trf("{labels} for {qsos}, {pages}.",
                      {{"labels", plural(lw.labels.size(), "label")}, {"qsos", plural(lw.groups.size(), "QSO")},
                       {"pages", plural(pages, "page")}}) +
                      " " +
                      tr("Save PDF… and print it at 100% (no scaling); try a page on plain paper against a sheet first. Mark as Sent then "
                         "sets QSL_SENT Y and QSLSDATE today (one undo step).");
        [lw.w.pane setStatus:ADIFString(st) severity:lw.labels.empty() ? 1 : -1];
    } catch (...) {
    }
}

#pragma mark - The PDF

// The labels drawn into a PDF, one sheet per page; `start` skips labels already used on the first sheet.
bool writePdf(const std::string &path, const adif::LabelSheet &sheet, size_t start, const std::string &me, const std::string &closing,
              std::string *error) {
    CGRect box = CGRectMake(0, 0, sheet.pageWidth, sheet.pageHeight);
    CFURLRef url = (__bridge CFURLRef)[NSURL fileURLWithPath:ADIFString(path)];
    CGContextRef pdf = CGPDFContextCreateWithURL(url, &box, nullptr);
    if (!pdf) {
        *error = tr("could not create the file");
        return false;
    }
    size_t perPage = (size_t)(sheet.columns * sheet.rows);
    NSGraphicsContext *saved = NSGraphicsContext.currentContext;
    for (size_t i = 0; i < lw.labels.size(); ++i) {
        size_t slot = start + i;
        if (i == 0 || slot % perPage == 0) {
            if (i != 0) {
                [NSGraphicsContext setCurrentContext:saved];
                CGPDFContextEndPage(pdf);
            }
            CGPDFContextBeginPage(pdf, nullptr);
            // AppKit text drawing, with y running down the page as label positions do.
            CGContextTranslateCTM(pdf, 0, sheet.pageHeight);
            CGContextScaleCTM(pdf, 1, -1);
            [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:pdf flipped:YES]];
        }
        double x = 0, y = 0;
        adif::labelPosition(sheet, slot, &x, &y);
        std::vector<std::string> lines = adif::labelLines(lw.labels[i], me, closing);
        double pad = 6, lineHeight = std::min(11.0, (sheet.height - 2 * pad) / (double)std::max<size_t>(1, lines.size()));
        CGFloat size = (CGFloat)std::max(5.0, lineHeight / 1.25);
        // Small enough that the widest line fits across the label.
        double widest = 0;
        for (size_t k = 0; k < lines.size(); ++k) {
            NSFont *f = k == 0 ? [NSFont boldSystemFontOfSize:size * 1.15] : [NSFont monospacedSystemFontOfSize:size weight:NSFontWeightRegular];
            widest = std::max(widest, (double)[ADIFString(lines[k]) sizeWithAttributes:@{NSFontAttributeName : f}].width);
        }
        if (widest > sheet.width - 2 * pad) size = (CGFloat)std::max(4.0, size * (sheet.width - 2 * pad) / widest);
        CGContextSaveGState(pdf);
        CGContextClipToRect(pdf, CGRectMake(x, y, sheet.width, sheet.height));
        for (size_t k = 0; k < lines.size(); ++k) {
            NSFont *font = k == 0 ? [NSFont boldSystemFontOfSize:size * 1.15] : [NSFont monospacedSystemFontOfSize:size weight:NSFontWeightRegular];
            NSDictionary *attrs = @{NSFontAttributeName : font, NSForegroundColorAttributeName : NSColor.blackColor};
            [ADIFString(lines[k]) drawAtPoint:NSMakePoint(x + pad, y + pad + lineHeight * (double)k) withAttributes:attrs];
        }
        CGContextRestoreGState(pdf);
    }
    [NSGraphicsContext setCurrentContext:saved];
    if (!lw.labels.empty()) CGPDFContextEndPage(pdf);
    CGPDFContextClose(pdf);
    CGContextRelease(pdf);
    return true;
}

void savePdfTo(const std::string &path, const std::string &me);

void savePdf() {
    try {
        plan();
        if (lw.labels.empty()) return;
        NppHandle h = scintilla();
        std::string me = myCall(adifhost::text(h), lint(h).model);
        std::string base = documentName();
        if (size_t dot = base.rfind('.'); dot != std::string::npos) base.resize(dot);
        ui::chooseSave(lw.w.window, ADIFString(base + " QSL labels.pdf"), @[ @"pdf" ], ^(const std::string &path) {
            if (!path.empty()) savePdfTo(path, me);
        });
    } catch (...) {
        [lw.w.pane setStatus:@"Something went wrong saving the labels." severity:2];
    }
}

// The labels written to `path`, the sheet and closing kept for next time, and the PDF opened to print.
void savePdfTo(const std::string &path, const std::string &me) {
    try {
        std::string error;
        const adif::LabelSheet &sheet = chosenSheet();
        size_t start = (size_t)std::max(1L, (long)lw.start.integerValue) - 1;
        if (!writePdf(path, sheet, start % (size_t)(sheet.columns * sheet.rows), me, ADIFStd(lw.closing.stringValue), &error)) {
            [lw.w.pane setStatus:ADIFString(trf("Could not save the labels: {why}.", {{"why", error}})) severity:2];
            return;
        }
        settings::labelSheet.set(lw.sheet.indexOfSelectedItem);
        settings::labelClosing.set(ADIFStd(lw.closing.stringValue));
        if (!getenv("ADIFLINT_TEST_SAVE_DIR")) [[NSWorkspace sharedWorkspace] openURL:[NSURL fileURLWithPath:ADIFString(path)]];
        [lw.w.pane setStatus:ADIFString(trf("Saved {labels} to {file}. Print it at 100%, then Mark as Sent.",
                                            {{"labels", plural(lw.labels.size(), "label")}, {"file", ADIFStd(ADIFString(path).lastPathComponent)}}))
                severity:3];
    } catch (...) {
        [lw.w.pane setStatus:@"Something went wrong saving the labels." severity:2];
    }
}

#pragma mark - Mark as Sent

void markSent() {
    try {
        NppHandle h = scintilla();
        if (lw.buffer != buffer()) {
            [lw.w.pane setStatus:@"Switch back to the log the labels are for." severity:2];
            return;
        }
        if (readOnly(h)) {
            [lw.w.pane setStatus:@"This document is read-only." severity:2];
            return;
        }
        adif::LintResult r = lint(h);
        std::string_view text = adifhost::text(h);
        std::vector<int> groups = lw.groups;
        if (groups.empty()) return;
        // The labels' records by their places when the labels were made: written only if it is still that log, unchanged.
        std::vector<adif::TextEdit> edits = adif::cellEdits(text, r.model, adif::qslSentChanges(groups, utcNow("%Y%m%d")), lengthUnit(), utf8(h));
        if (!adifhost::apply(h, lw.planned, edits)) {
            plan();
            [lw.w.pane setNotWritten:ADIFString(notWrittenListChanged())];
            return;
        }
        plan();
        [lw.w.pane setStatus:ADIFString(trf("Marked {qsos} QSL_SENT Y with today's QSLSDATE (one undo step).",
                                            {{"qsos", plural(groups.size(), "QSO")}}))
                severity:3];
    } catch (...) {
        [lw.w.pane setStatus:@"Something went wrong marking the QSOs." severity:2];
    }
}

}  // namespace

#pragma mark - The window

void cmdQslLabels() {
    if (!lw.w) {
        ADIFTaskWindow *w = [[ADIFTaskWindow alloc] initWithTitle:@"Print QSL Labels" identifier:@"export.labels.window"
                                                             size:NSMakeSize(860, 480) headline:NO];
        lw.w = w;
        [w.pane addOptionRow:@[ ADIFLabel(@"Export:"), families::popup(families::kExport, families::kExportLabels) ]];
        lw.which = ADIFPopup(@[ @"Cards to send (QSL_SENT R or Q)", @"Records in the editor selection" ]);
        NSMutableArray *sheets = [NSMutableArray array];
        for (const adif::LabelSheet &s : adif::labelSheets()) [sheets addObject:ADIFString(tr(s.name))];
        lw.sheet = ADIFPopup(sheets);
        NSInteger keep = (NSInteger)settings::labelSheet.get();
        if (keep > 0 && keep < lw.sheet.numberOfItems) [lw.sheet selectItemAtIndex:keep];
        [w.pane addOptionRow:@[ ADIFLabel(@"QSOs:"), lw.which, ADIFLabel(@"Sheet:"), lw.sheet ]];
        lw.start = ADIFTextField(@"1", 40);
        lw.start.stringValue = @"1";
        lw.start.toolTip = T(@"The first free label on the sheet (counting across, then down), to use a sheet already started");
        lw.from = ADIFTextField(@"your callsign", 100);
        lw.closing = ADIFTextField(@"TNX QSO 73", 160);
        lw.closing.stringValue = settings::labelClosing.get().empty() ? T(@"TNX QSO 73") : ADIFString(settings::labelClosing.get());
        [w.pane addOptionRow:@[ ADIFLabel(@"Start at label:"), lw.start, ADIFLabel(@"From:"), lw.from, ADIFLabel(@"Closing:"), lw.closing ]];
        for (NSControl *c in @[ lw.which, lw.sheet ]) ADIFOnAction(c, ^{ plan(); });
        for (NSTextField *f in @[ lw.start, lw.from, lw.closing ])
            ui::observe(NSControlTextDidChangeNotification, f, nil, ^(NSNotification *) { plan(); });
        [w.pane.table setColumns:std::vector<ADIFRecordsColumn>{{"n", "Label", 50}, {"call", "To", 90}, {"via", "Via", 80}, {"qsos", "QSOs", 560}}
            checkboxes:NO
              sortable:NO];
        lw.mark = [w.pane addButton:@"Mark as Sent" trailing:NO action:^{ markSent(); }];
        lw.save = [w.pane addButton:@"Save PDF…" trailing:YES action:^{ savePdf(); }];
        [w.pane setDefaultButton:lw.save];
    }
    plan();
    [lw.w show];
}

void documentChanged() {
    if (lw.w && lw.w.window.visible) plan();
}

}  // namespace labels
