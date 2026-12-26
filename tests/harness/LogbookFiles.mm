// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Logbook's files (src/plugin/Panels/LogTable/LogbookFiles.mm) in the Log Table's own window: Export's QSOs Shown as ADIF…,
// ADX… and KML… saving the rows the search shows, each file named after the log (the save dialog answered by
// ADIFLINT_TEST_SAVE_DIR) and said in the status line; Import's ADIF or ADX File… and Cabrillo File… opening Compare and Merge
// Logs with the file chosen (ADIFLINT_TEST_OPEN_FILE), its QSO new to this log listed, then added by Apply.
//
// Needs:    nothing; it leaves the log, the search and the window as it found them.

#import "Harness.h"
#import "Parts.h"

namespace logtable {

void files() {
    auto rec = [](std::vector<std::pair<const char *, std::string>> fields) {
        std::string s;
        for (const auto &[name, value] : fields) s += "<" + std::string(name) + ":" + std::to_string(value.size()) + ">" + value + " ";
        return s + "<EOR>\n";
    };
    const std::string was = H.doc;
    const std::string log = "files\n<ADIF_VER:5>3.1.7\n<USERDEF1:11>SWEATERSIZE\n<EOH>\n" +
                            rec({{"CALL", "K1AAA"}, {"QSO_DATE", "20260101"}, {"TIME_ON", "1200"}, {"BAND", "20m"}, {"MODE", "CW"},
                                 {"GRIDSQUARE", "FN42"}, {"QSL_RCVD", "Y"}, {"SWEATERSIZE", "M"}, {"APP_HARNESS_X", "1"}}) +
                            rec({{"CALL", "DL1BBB"}, {"QSO_DATE", "20251010"}, {"TIME_ON", "1300"}, {"BAND", "40m"}, {"MODE", "SSB"},
                                 {"GRIDSQUARE", "JO62"}}) +
                            rec({{"CALL", "JA1CCC"}, {"QSO_DATE", "20260301"}, {"TIME_ON", "0000"}, {"BAND", "15m"}, {"MODE", "FT8"},
                                 {"GRIDSQUARE", "PM95"}});
    openPanel(@"logtable");
    pump(0.3);
    NSWindow *lw = windowTitled(@"Log Table");
    NSView *pane = lw ? panelView(lw) : nil;
    NSTableView *gt = pane ? findTable(pane) : nil;
    CHECK(gt, "the Log Table on its own, for its files");
    if (!gt) return;
    auto follow = [&]() {  // the log changed, with Scintilla's notice: the table follows a moment later
        int checked = gDocChecks;
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        documentFollowed(checked);
    };
    H.doc = log;
    follow();
    auto statusLine = [&]() { return std::string(labelWithLines(pane, 4).UTF8String ?: ""); };
    auto has = [](const std::string &s, const char *part) { return s.find(part) != std::string::npos; };
    NSSearchField *search = nil;
    {
        NSMutableArray *fields = [NSMutableArray array];
        collect(lw.contentView, NSSearchField.class, fields);
        for (NSSearchField *f in fields)
            if ([f.placeholderString hasPrefix:@"Filter"]) search = f;
    }
    CHECK(search, "Logbook files: the table's search, to narrow the rows shown");
    auto searchFor = [&](NSString *text) {
        search.stringValue = text;
        [search sendAction:search.action to:search.target];
        pump(0.3);
    };

    // Export: the rows the search shows (K1AAA and JA1CCC, not DL1BBB), named after the log, said in the status line.
    NSString *outDir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"adiflint-logbook-files"];
    [NSFileManager.defaultManager removeItemAtPath:outDir error:nil];
    [NSFileManager.defaultManager createDirectoryAtPath:outDir withIntermediateDirectories:YES attributes:nil error:nil];
    const char *saveDir = getenv("ADIFLINT_TEST_SAVE_DIR");
    const std::string saveDirWas = saveDir ? saveDir : "";  // the earlier parts' answer, put back for the parts after
    setenv("ADIFLINT_TEST_SAVE_DIR", outDir.UTF8String, 1);
    searchFor(@"AAA");
    const NSInteger oneShown = [gt.dataSource numberOfRowsInTableView:gt];
    NSString *stem = [@(H.path.c_str()) lastPathComponent].stringByDeletingPathExtension;
    auto saved = [&](NSString *extension) {
        return std::string([NSString stringWithContentsOfFile:[outDir stringByAppendingPathComponent:[stem stringByAppendingPathExtension:extension]]
                                                     encoding:NSUTF8StringEncoding
                                                        error:nil]
                               .UTF8String ?: "");
    };
    const bool adif = logbookCommand(lw.contentView, @"export", @"log.export.shown.adif");
    std::string adi = saved(@"adi"), said = statusLine();
    CHECK(oneShown == 1 && adif && has(adi, "<PROGRAMID:9>ADIF Lint") && has(adi, "<USERDEF1:11>SWEATERSIZE") &&
              has(adi, "<CALL:5>K1AAA") && !has(adi, "DL1BBB") && has(adi, "<SWEATERSIZE:1>M") && said.rfind("Saved 1 QSO to ", 0) == 0,
          "Logbook files: QSOs Shown as ADIF… saves the row shown (%ld), with the log's USERDEF1; said: %s\n%s", (long)oneShown,
          said.c_str(), adi.c_str());
    const bool adxSaved = logbookCommand(lw.contentView, @"export", @"log.export.shown.adx");
    std::string adx = saved(@"adx");
    said = statusLine();
    CHECK(adxSaved && adx.rfind("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<ADX>", 0) == 0 &&
              has(adx, "<USERDEF FIELDID=\"1\" TYPE=\"S\">SWEATERSIZE</USERDEF>") && has(adx, "<USERDEF FIELDNAME=\"SWEATERSIZE\">M</USERDEF>") &&
              has(adx, "<APP PROGRAMID=\"HARNESS\" FIELDNAME=\"X\">1</APP>") && has(adx, "<CALL>K1AAA</CALL>") && !has(adx, "DL1BBB") &&
              said.rfind("Saved 1 QSO to ", 0) == 0,
          "Logbook files: QSOs Shown as ADX… saves the row shown, its USERDEF and APP fields as ADX has them; said: %s\n%s", said.c_str(),
          adx.c_str());
    searchFor(@"");
    const bool kmlSaved = logbookCommand(lw.contentView, @"export", @"log.export.shown.kml");
    std::string kml = saved(@"kml");
    said = statusLine();
    size_t placemarks = 0;
    for (size_t at = kml.find("<Placemark>"); at != std::string::npos; at = kml.find("<Placemark>", at + 1)) ++placemarks;
    CHECK(kmlSaved && has(kml, "<kml xmlns=\"http://www.opengis.net/kml/2.2\">") && placemarks == 3 && has(kml, "<name>K1AAA</name>") &&
              has(kml, "<styleUrl>#confirmed</styleUrl>") && has(kml, "<styleUrl>#worked</styleUrl>") &&
              said.rfind("Saved 3 QSOs to ", 0) == 0,
          "Logbook files: QSOs Shown as KML… saves the 3 rows shown (%zu placemarks), confirmed and not; said: %s", placemarks,
          said.c_str());
    if (saveDir) setenv("ADIFLINT_TEST_SAVE_DIR", saveDirWas.c_str(), 1);
    else unsetenv("ADIFLINT_TEST_SAVE_DIR");

    // Import: the file chosen opens Compare and Merge Logs with it; its QSO new to this log listed, then added by Apply (with what
    // the QSOs both have and this log lacks), one undo step. What it said, and the log after, are given back.
    auto importFrom = [&](NSString *item, NSString *file, const std::string &text, const char *call, const char *what,
                          std::string *said, std::string *after) {
        NSString *path = [outDir stringByAppendingPathComponent:file];
        [@(text.c_str()) writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
        setenv("ADIFLINT_TEST_OPEN_FILE", path.UTF8String, 1);
        const bool chosen = logbookCommand(lw.contentView, @"import", item);
        unsetenv("ADIFLINT_TEST_OPEN_FILE");
        pump(0.3);
        NSWindow *mw = windowTitled(@"Compare and Merge Logs");
        NSTableView *mt = mw ? findTable(mw.contentView) : nil;
        NSInteger row = -1;
        for (NSInteger r = 0; mt && r < tableRows(mt); ++r)
            if ([cell(mt, r, @"2") isEqualToString:@(call)]) row = r;
        *said = mw ? status(mw) : "(no window)";
        CHECK(chosen && mw.visible && row >= 0 && [cell(mt, row, @"7") isEqualToString:@"only in that log"] &&
                  said->find("1 QSO only there") != std::string::npos,
              "Logbook files: Import's %s opens Compare and Merge Logs with it, %s only in that log: %s", what, call, said->c_str());
        NSMutableArray *buttons = [NSMutableArray array];
        if (mw) collect(mw.contentView, NSButton.class, buttons);
        NSButton *apply = nil;
        for (NSButton *b in buttons)
            if ([b.title hasPrefix:@"Apply "] && b.enabled) apply = b;
        int undo = H.undoActions;
        [apply performClick:nil];
        pump(0.2);
        *after = H.doc;
        CHECK(apply && has(H.doc, ("<CALL:" + std::to_string(strlen(call)) + ">" + call).c_str()) && H.undoActions == undo + 1,
              "Logbook files: Apply adds %s from the %s, one undo step:\n%s", call, what, H.doc.c_str());
        [mw orderOut:nil];
        H.doc = log;
        follow();
    };
    auto count = [](const std::string &s, const std::string &part) {
        size_t n = 0;
        for (size_t at = s.find(part); at != std::string::npos; at = s.find(part, at + 1)) ++n;
        return n;
    };
    std::string said2, after;
    importFrom(@"log.import.adif", @"other.adx",
               "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<ADX><HEADER><ADIF_VER>3.1.7</ADIF_VER></HEADER><RECORDS>"
               "<RECORD><CALL>K1AAA</CALL><QSO_DATE>20260101</QSO_DATE><TIME_ON>1200</TIME_ON><BAND>20m</BAND><MODE>CW</MODE></RECORD>"
               "<RECORD><CALL>W9ADX</CALL><QSO_DATE>20260102</QSO_DATE><TIME_ON>0900</TIME_ON><BAND>20m</BAND><MODE>CW</MODE></RECORD>"
               "</RECORDS></ADX>\n",
               "W9ADX", "ADIF or ADX File… (an ADX file)", &said2, &after);
    CHECK(count(after, "<CALL:5>K1AAA") == 1, "Logbook files: the ADX file's K1AAA, already here, isn't added again:\n%s", after.c_str());
    // A Cabrillo log: DL1BBB's phone QSO is the one here (its contest fields copied in), the DG line pairs with JA1CCC's FT8 QSO.
    importFrom(@"log.import.cabrillo", @"contest.log",
               "START-OF-LOG: 3.0\r\nCONTEST: MY-TEST\r\nCALLSIGN: KW9D\r\n"
               "QSO:  7150 PH 2025-10-10 1300 KW9D          59  1      DL1BBB        59  5\r\n"
               "QSO: 21000 DG 2026-03-01 0000 KW9D           -  -      JA1CCC         -  -\r\n"
               "QSO: 14025 CW 2026-01-03 1500 KW9D         599  2      W9CAB         599  7\r\n"
               "X-QSO: 14025 CW 2026-01-03 1501 KW9D       599  3      W9XXX         599  8\r\n"
               "END-OF-LOG:\r\n",
               "W9CAB", "Cabrillo File…", &said2, &after);
    CHECK(has(said2, "Read as a Cabrillo log: 3 QSOs.") && has(said2, "1 DG QSO has no MODE") && has(said2, "1 X-QSO line left out") &&
              count(after, "<CALL:6>JA1CCC") == 1 && count(after, "<CALL:6>DL1BBB") == 1 && !has(after, "W9XXX") &&
              has(after, "<CONTEST_ID:7>MY-TEST") && has(after, "<FREQ:6>14.025"),
          "Logbook files: the Cabrillo log read (%s); JA1CCC and DL1BBB not added again, W9XXX left out as the log asks:\n%s",
          said2.c_str(), after.c_str());

    H.doc = was;
    follow();
    [findButton(pane, @"Close") performClick:nil];
    pump(0.2);
}

}  // namespace logtable
