// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Export window's checks: Cabrillo from the features log, saved; QSL labels as a PDF (saved in a folder of the run's own,
// ADIFLINT_TEST_SAVE_DIR), and Mark as Sent; labels made before the log changed marking nothing.
//
// Needs:    the features log as Bulk Edit's DISTANCE leaves it, and its folder (imports::outDir).

#import "Harness.h"
#import "Parts.h"

namespace exports {

#pragma mark - Cabrillo

void cabrillo() {
    using imports::outDir;
    run("Export Cabrillo...");
    NSWindow *cw = windowTitled(@"Export Cabrillo");
    if (NEED(cw, "Export Cabrillo opens")) {
        NSMutableArray *tvs = [NSMutableArray array];
        collect(cw.contentView, NSTextView.class, tvs);
        NSString *cab = @"";  // the longest: a field editor may be in the window too
        for (NSTextView *tv in tvs)
            if (tv.string.length > cab.length) cab = tv.string;
        CHECK([cab hasPrefix:@"START-OF-LOG: 3.0\nCALLSIGN: KW9D\n"] &&
                  [cab containsString:@"\nQSO: 14000 CW 2026-10-06 2300 KW9D "] && [cab hasSuffix:@"END-OF-LOG:\n"],
              "Cabrillo:\n%s", cab.UTF8String);
        [cw.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(cw.contentView) == 0, "Cabrillo controls do not overlap (%d)", overlaps(cw.contentView));
        snapshot(cw, "export-cabrillo");
        [findButton(cw.contentView, @"Save…") performClick:nil];
        NSString *saved = [NSString stringWithContentsOfFile:[outDir stringByAppendingPathComponent:@"features.log"]
                                                    encoding:NSUTF8StringEncoding
                                                       error:nil];
        CHECK([saved isEqualToString:cab] && status(cw).find("Saved 4 QSOs to features.log") == 0, "Cabrillo saved: %s",
              status(cw).c_str());
        [cw orderOut:nil];
    }
}

#pragma mark - QSL labels

void labels() {
    NSString *labelDir = [tmp stringByAppendingPathComponent:@"labels"];
    [[NSFileManager defaultManager] createDirectoryAtPath:labelDir withIntermediateDirectories:YES attributes:nil error:nil];
    setenv("ADIFLINT_TEST_SAVE_DIR", labelDir.UTF8String, 1);
    H.doc = "cards\n<ADIF_VER:5>3.1.7\n<EOH>\n"
            "<CALL:4>K1AB <QSO_DATE:8>20261009 <TIME_ON:4>1230 <BAND:3>20m <MODE:3>SSB <RST_SENT:2>59 <QSL_SENT:1>R <EOR>\n"
            "<CALL:4>K1AB <QSO_DATE:8>20261009 <TIME_ON:4>1330 <BAND:3>40m <MODE:2>CW <RST_SENT:3>599 <QSL_SENT:1>Q <EOR>\n"
            "<CALL:4>W2CD <QSO_DATE:8>20261009 <TIME_ON:4>1240 <BAND:3>20m <MODE:2>CW <QSL_SENT:1>R <QSL_VIA:4>W2XX <EOR>\n"
            "<CALL:4>W3EF <QSO_DATE:8>20261009 <TIME_ON:4>1250 <BAND:3>20m <MODE:2>CW <QSL_SENT:1>Y <EOR>\n";
    H.path = std::string(tmp.UTF8String) + "/cards.adi";
    notify(NPPN_BUFFERACTIVATED);
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.3);
    run("Print QSL Labels...");
    NSWindow *lwin = windowTitled(@"Print QSL Labels");
    NSTableView *lt = lwin ? findTable(lwin.contentView) : nil;
    CHECK(lt && [lt.dataSource numberOfRowsInTableView:lt] == 2 && [cell(lt, 1, @"2") isEqualToString:@"W2XX"] &&
              [cell(lt, 0, @"3") containsString:@"1330Z 40m CW 599"],
          "two labels, K1AB's two QSOs on one: %s", lt ? cell(lt, 0, @"3").UTF8String : "");
    [findButton(lwin.contentView, @"Save PDF…") performClick:nil];
    NSString *pdfPath = [labelDir stringByAppendingPathComponent:@"cards QSL labels.pdf"];
    CGPDFDocumentRef pdf = CGPDFDocumentCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:pdfPath]);
    CHECK(pdf && CGPDFDocumentGetNumberOfPages(pdf) == 1, "the PDF has one page");
    if (pdf) CGPDFDocumentRelease(pdf);
    if (const char *snap = getenv("ADIFLINT_SNAPSHOT_DIR")) {
        NSString *copy = [@(snap) stringByAppendingPathComponent:@"qsl-labels.pdf"];
        [[NSFileManager defaultManager] removeItemAtPath:copy error:nil];
        [[NSFileManager defaultManager] copyItemAtPath:pdfPath toPath:copy error:nil];
    }
    NSMutableArray *lfields = [NSMutableArray array];
    collect(lwin.contentView, NSTextField.class, lfields);
    for (NSTextField *f in lfields)
        if ([f.placeholderString isEqualToString:@"1"]) {
            f.stringValue = @"30";  // the last label of a 5160 sheet: the second label goes on a new page
            [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:f];
        }
    [[NSFileManager defaultManager] removeItemAtPath:pdfPath error:nil];
    [findButton(lwin.contentView, @"Save PDF…") performClick:nil];
    pdf = CGPDFDocumentCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:pdfPath]);
    CHECK(pdf && CGPDFDocumentGetNumberOfPages(pdf) == 2, "starting at label 30 takes two pages");
    if (pdf) CGPDFDocumentRelease(pdf);
    if (lwin) {
        [lwin.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(lwin.contentView) == 0, "Print QSL Labels does not overlap");
        snapshot(lwin, "qsl-labels");
    }
    [findButton(lwin.contentView, @"Mark 3 QSOs as Sent") performClick:nil];
    CHECK(std::count(H.doc.begin(), H.doc.end(), 'Y') >= 4 && H.doc.find("<QSL_SENT:1>R") == std::string::npos &&
              H.doc.find("<QSL_SENT:1>Q") == std::string::npos && H.doc.find("<QSLSDATE:8>" + utcDate()) != std::string::npos,
          "marked sent:\n%s", H.doc.c_str());
    unsetenv("ADIFLINT_TEST_SAVE_DIR");
    [lwin orderOut:nil];
}

#pragma mark - Labels made before the log changed

// Mark as Sent marks the labels' QSOs only in the log they were made from: a record typed above them in the editor between the labels
// and the click, nothing is written (the text byte for byte), the status line says so, and the labels are made again; then it marks
// the QSOs the labels are for.
void stale() {
    const std::string was = H.doc, wasPath = H.path;
    const std::string head = "cards\n<ADIF_VER:5>3.1.7\n<EOH>\n";
    const std::string base = head + "<CALL:4>K1AB <QSO_DATE:8>20261009 <TIME_ON:4>1230 <BAND:3>20m <MODE:3>SSB <QSL_SENT:1>R <EOR>\n"
                                    "<CALL:4>W2CD <QSO_DATE:8>20261009 <TIME_ON:4>1240 <BAND:3>20m <MODE:2>CW <QSL_SENT:1>R <EOR>\n"
                                    "<CALL:4>W3EF <QSO_DATE:8>20261009 <TIME_ON:4>1250 <BAND:3>20m <MODE:2>CW <QSL_SENT:1>N <EOR>\n";
    const std::string refused = "Not written: the log changed since the list was made. The list now shows the log as it is: check it, then "
                                "apply again.";
    auto press = [](NSButton *b) { [b sendAction:b.action to:b.target]; };  // at once: performClick: runs the run loop, and replies with it
    H.doc = base;
    H.path = std::string(tmp.UTF8String) + "/cards.adi";
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    run("Print QSL Labels...");
    NSWindow *lwin = windowTitled(@"Print QSL Labels");
    NSButton *mark = lwin ? findButton(lwin.contentView, @"Mark 2 QSOs as Sent") : nil;
    H.doc.insert(head.size(), "<CALL:4>W9ZZ <QSO_DATE:8>20261009 <TIME_ON:4>1200 <BAND:3>20m <MODE:2>CW <QSL_SENT:1>N <EOR>\n");
    notify(SCN_MODIFIED, 0, (intptr_t)head.size(), SC_MOD_INSERTTEXT);
    const std::string then = H.doc;
    press(mark);
    std::string said = lwin ? std::string(labelWithLines(lwin.contentView, 4).UTF8String) : "";
    CHECK(mark && H.doc == then && said == refused, "QSL labels, a record typed above after they were made: Mark as Sent writes nothing "
          "(%s), and says so: %s", H.doc == then ? "so" : "written", said.c_str());
    NSButton *again = lwin ? findButton(lwin.contentView, @"Mark 2 QSOs as Sent") : nil;
    press(again);
    auto sent = [](const char *call) {
        size_t at = H.doc.find(std::string("<CALL:4>") + call);
        return at != std::string::npos && H.doc.substr(at, H.doc.find('\n', at) - at).find("<QSL_SENT:1>Y") != std::string::npos;
    };
    CHECK(again && sent("K1AB") && sent("W2CD") && !sent("W9ZZ") && !sent("W3EF"),
          "and the labels made again, Mark as Sent marks the two QSOs they are for, no other:\n%s", H.doc.c_str());
    [lwin orderOut:nil];
    H.doc = was;
    H.path = wasPath;
    int checked = gDocChecks;
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    documentFollowed(checked);
}

}  // namespace exports
