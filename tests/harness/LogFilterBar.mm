// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Log Table's filter bar (src/plugin/Panels/LogTable/LogFilterBar.mm): each filter keeps the QSOs it says, together with the
// others and the search, the summary following; Clear; Find Incomplete QSOs; the Filters button hiding the bar and saying how many
// are on; a narrow window's More Filters…, whose controls are the bar's; a change to the log, the filters kept; Bulk Edit on the
// rows shown.
//
// Needs:    nothing; it leaves the log, the filters and the window as it found them.

#import "Harness.h"
#import "Parts.h"

#include <algorithm>

namespace logtable {

void filters() {
    NSDateFormatter *day = [[NSDateFormatter alloc] init];
    day.dateFormat = @"yyyyMMdd";
    day.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
    day.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    const std::string today = [day stringFromDate:NSDate.date].UTF8String;
    auto rec = [](std::vector<std::pair<const char *, std::string>> fields) {
        std::string s;
        for (const auto &[name, value] : fields) s += "<" + std::string(name) + ":" + std::to_string(value.size()) + ">" + value + " ";
        return s + "<EOR>\n";
    };
    const std::string was = H.doc, head = "filters\n<ADIF_VER:5>3.1.7\n<EOH>\n";
    const std::string log =
        head +
        rec({{"CALL", "K1AAA"}, {"QSO_DATE", today.substr(0, 4) + "0101"}, {"TIME_ON", "1200"}, {"BAND", "20m"}, {"MODE", "CW"},
             {"LOTW_QSL_RCVD", "Y"}, {"GRIDSQUARE", "EN52"}, {"TX_PWR", "5"}, {"NAME", "AL"}, {"QTH", "Chicago"}, {"DISTANCE", "100"},
             {"POTA_REF", "US-0001"}, {"DXCC", "291"}, {"CQZ", "4"}}) +
        rec({{"CALL", "DL1BBB"}, {"QSO_DATE", "20251010"}, {"TIME_ON", "1300"}, {"BAND", "40m"}, {"MODE", "SSB"}, {"GRIDSQUARE", "JO62"},
             {"TX_PWR", "100"}, {"QTH", "Berlin"}, {"DISTANCE", "7000"}, {"DXCC", "230"}, {"CQZ", "14"}}) +
        rec({{"CALL", "JA1CCC"}, {"QSO_DATE", today}, {"TIME_ON", "0000"}, {"BAND", "15m"}, {"MODE", "FT8"}, {"QSL_RCVD", "Y"},
             {"NAME", "KEN"}, {"QTH", "Tokyo"}, {"TX_PWR", "400"}, {"DXCC", "339"}, {"CQZ", "25"}}) +
        rec({{"CALL", "VK2DDD"}, {"QSO_DATE", "20240505"}, {"TIME_ON", "0100"}, {"BAND", "20m"}, {"MODE", "FT8"},
             {"SOTA_REF", "VK2/HU-001"}, {"NAME", "JO"}, {"QTH", "Sydney"}, {"DXCC", "150"}, {"CQZ", "30"}});
    openPanel(@"logtable");
    pump(0.3);
    NSWindow *lw = windowTitled(@"Log Table");
    NSView *pane = lw ? panelView(lw) : nil;
    NSTableView *gt = pane ? findTable(pane) : nil;
    CHECK(gt, "the Log Table on its own, for its filter bar");
    if (!gt) return;
    const NSRect frame = lw.frame;
    auto follow = [&]() {  // the log changed, with Scintilla's notice: the table follows a moment later
        int checked = gDocChecks;
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        documentFollowed(checked);
    };
    H.doc = log;
    follow();
    auto control = [&](NSString *ident) { return viewWithIdentifier(pane, [@"table.filter." stringByAppendingString:ident]); };
    auto titles = [&](NSString *ident) {  // a pop-up's items, as its menu opens
        NSPopUpButton *p = (NSPopUpButton *)control(ident);
        [p.menu.delegate menuNeedsUpdate:p.menu];
        std::string out;
        for (NSMenuItem *mi in p.itemArray) out += (out.empty() ? "" : ", ") + std::string(mi.separatorItem ? "—" : mi.title.UTF8String);
        return out;
    };
    auto choose = [&](NSPopUpButton *p, NSString *key) {  // its menu opened and the item for `key` chosen
        [p.menu.delegate menuNeedsUpdate:p.menu];
        NSInteger i = [p indexOfItemWithRepresentedObject:key];
        if (i < 0) return false;
        [p selectItemAtIndex:i];
        [p sendAction:p.action to:p.target];
        return true;
    };
    auto pick = [&](NSString *ident, NSString *key) { return choose((NSPopUpButton *)control(ident), key); };
    auto type = [&](NSTextField *field, NSString *text) {
        field.stringValue = text;
        [NSNotificationCenter.defaultCenter postNotificationName:NSControlTextDidChangeNotification object:field];
    };
    auto calls = [&]() {  // the calls shown, sorted (the table may be sorted as an earlier part left it)
        NSString *column = nil;
        for (NSTableColumn *c in gt.tableColumns)
            if ([c.title isEqualToString:@"CALL"]) column = c.identifier;
        std::vector<std::string> shown;
        for (NSInteger r = 0; r < [gt.dataSource numberOfRowsInTableView:gt]; ++r) shown.push_back(cell(gt, r, column).UTF8String);
        std::sort(shown.begin(), shown.end());
        std::string out;
        for (const std::string &c : shown) out += (out.empty() ? "" : " ") + c;
        return out;
    };
    NSButton *clear = (NSButton *)control(@"clear");
    auto clearAll = [&]() { [clear sendAction:clear.action to:clear.target]; };
    const std::string all = "DL1BBB JA1CCC K1AAA VK2DDD";

    bool every = true;
    for (NSString *k in @[ @"band", @"mode", @"date", @"confirmation", @"program", @"country", @"grid", @"zone", @"distance", @"power",
                           @"problems", @"more", @"clear" ])
        every = every && control(k);
    CHECK(every && calls() == all && !clear.enabled, "Log Table: the filter bar's controls, every QSO shown (%s), Clear off", calls().c_str());
    CHECK(titles(@"band") == "All bands, 40m, 20m, 15m", "Log Table: Band lists the log's bands, by frequency (%s)", titles(@"band").c_str());
    CHECK(titles(@"mode") == "All modes, CW, Phone, Data, —, FT8, SSB", "Log Table: Mode lists the groups, then the log's other modes (%s)",
          titles(@"mode").c_str());

    // Each filter alone.
    pick(@"band", @"20m");
    NSString *summary = summaryLabel(pane).stringValue;
    CHECK(calls() == "K1AAA VK2DDD" && clear.enabled && [summary containsString:@"2"] && [summary containsString:@"4"],
          "Log Table: Band 20m keeps K1AAA and VK2DDD (%s), Clear on, the summary says 2 of 4 (%s)", calls().c_str(), summary.UTF8String);
    pick(@"mode", @"g0");
    CHECK(calls() == "K1AAA", "Log Table: with Mode CW too, K1AAA (%s)", calls().c_str());
    clearAll();
    CHECK(calls() == all && !clear.enabled && ((NSPopUpButton *)control(@"band")).indexOfSelectedItem == 0,
          "Log Table: Clear shows every QSO (%s), Band back to All bands", calls().c_str());
    struct Case {
        NSString *ident, *key;
        std::string expect;
    };
    const Case cases[] = {
        {@"mode", @"g2", "JA1CCC VK2DDD"},       {@"mode", @"m:SSB", "DL1BBB"},
        {@"date", @"today", "JA1CCC"},           {@"date", @"year", "JA1CCC K1AAA"},
        {@"confirmation", @"1", "JA1CCC K1AAA"}, {@"confirmation", @"3", "K1AAA"},
        {@"confirmation", @"5", "JA1CCC"},       {@"confirmation", @"2", "DL1BBB VK2DDD"},
        {@"confirmation", @"6", all},            {@"program", @"POTA", "K1AAA"},
        {@"program", @"SOTA", "VK2DDD"},         {@"country", @"230", "DL1BBB"},
        {@"zone", @"c14", "DL1BBB"},             {@"distance", @"near", "K1AAA"},
        {@"distance", @"far", "DL1BBB"},         {@"distance", @"unknown", "JA1CCC VK2DDD"},
        {@"power", @"1", "K1AAA"},               {@"power", @"2", "DL1BBB K1AAA"},
        {@"power", @"3", "JA1CCC"},              {@"power", @"4", "VK2DDD"},
        {@"problems", @"2", "DL1BBB JA1CCC VK2DDD"},
    };
    for (const Case &c : cases) {
        bool chosen = pick(c.ident, c.key);
        CHECK(chosen && calls() == c.expect, "Log Table: %s %s keeps %s (%s)", c.ident.UTF8String, c.key.UTF8String, c.expect.c_str(),
              calls().c_str());
        clearAll();
    }
    NSTextField *grid = (NSTextField *)control(@"grid");
    type(grid, @"en");
    CHECK(calls() == "K1AAA", "Log Table: Grid en keeps the QSOs in EN (%s)", calls().c_str());
    type(grid, @"EN53");
    CHECK(calls().empty(), "Log Table: Grid EN53 keeps none (%s)", calls().c_str());
    clearAll();
    CHECK(calls() == all && grid.stringValue.length == 0, "Log Table: Clear empties the grid (%s, \"%s\")", calls().c_str(),
          grid.stringValue.UTF8String);

    // Together, and with the search.
    pick(@"band", @"20m");
    pick(@"power", @"4");
    CHECK(calls() == "VK2DDD", "Log Table: Band 20m and power not recorded keep VK2DDD (%s)", calls().c_str());
    clearAll();
    NSSearchField *search = nil;
    for (NSView *v = control(@"band").superview; v && !search; v = nil)
        for (NSView *s in v.subviews)
            if ([s isKindOfClass:NSSearchField.class]) search = (NSSearchField *)s;
    pick(@"problems", @"2");
    search.stringValue = @"JA";
    [search sendAction:search.action to:search.target];
    CHECK(search && calls() == "JA1CCC", "Log Table: the search JA with Problems incomplete keeps JA1CCC (%s)", calls().c_str());
    search.stringValue = @"";
    [search sendAction:search.action to:search.target];
    clearAll();

    // Bulk Edit on the rows shown, none chosen; none shown, nothing to edit.
    pick(@"band", @"20m");
    [gt deselectAll:nil];
    NSMenuItem *bulk = logbookItem(pane, @"tools", @"log.tools.bulk");
    CHECK([bulk.title isEqualToString:@"Bulk Edit 2 Rows Shown…"] && bulk.enabled, "Log Table: with a filter on and none chosen, %s",
          bulk.title.UTF8String);
    type(grid, @"ZZ");
    bulk = logbookItem(pane, @"tools", @"log.tools.bulk");
    NSMenuItem *shift = logbookItem(pane, @"tools", @"log.tools.shift");
    CHECK(bulk && !bulk.enabled && shift && !shift.enabled, "Log Table: none shown: Bulk Edit and Shift QSO Times off (%s)",
          bulk.title.UTF8String);
    clearAll();

    // The log changes: the filters stay, and its rows follow them.
    pick(@"band", @"20m");
    H.doc += rec({{"CALL", "K2EEE"}, {"QSO_DATE", "20261001"}, {"TIME_ON", "1500"}, {"BAND", "20m"}, {"MODE", "CW"}});
    follow();
    CHECK(calls() == "K1AAA K2EEE VK2DDD", "Log Table: a QSO on 20m added to the log shows with Band 20m on (%s)", calls().c_str());
    clearAll();
    H.doc = log;
    follow();

    // The Filters button hides the bar and says how many are on; Find Incomplete QSOs shows it again.
    NSButton *filtersButton = (NSButton *)viewWithIdentifier(pane, @"pane.filters");
    pick(@"band", @"20m");
    [filtersButton sendAction:filtersButton.action to:filtersButton.target];
    pump(0.1);
    CHECK(control(@"band").hidden && control(@"program").hidden && control(@"more").hidden && clear.hidden &&
              [filtersButton.title isEqualToString:@"Filters (1)"] && calls() == "K1AAA VK2DDD",
          "Log Table: Filters hides the bar (band %d, program %d, Clear %d), says Filters (1) (%s), the filter still on (%s)",
          control(@"band").hidden, control(@"program").hidden, clear.hidden, filtersButton.title.UTF8String, calls().c_str());
    clearAll();
    bool found = logbookCommand(pane, @"tools", @"log.tools.incomplete");
    pump(0.1);
    CHECK(found && calls() == "DL1BBB JA1CCC VK2DDD" && !control(@"band").hidden &&
              [((NSPopUpButton *)control(@"problems")).selectedItem.representedObject isEqual:@"2"],
          "Log Table: Find Incomplete QSOs keeps the QSOs without a name, QTH or grid (%s), the bar shown again", calls().c_str());
    clearAll();

    // A narrow window: the filters from Program on in More Filters…, its controls the bar's.
    [lw setFrame:NSMakeRect(NSMinX(frame), NSMinY(frame), 1700, NSHeight(frame)) display:YES];
    pump(0.2);
    const bool wide = !control(@"program").hidden && !control(@"problems").hidden && control(@"more").hidden;
    [lw setFrame:NSMakeRect(NSMinX(frame), NSMinY(frame), 700, NSHeight(frame)) display:YES];
    pump(0.2);
    const bool narrow = control(@"program").hidden && control(@"problems").hidden && !control(@"more").hidden && !control(@"band").hidden;
    CHECK(wide && narrow, "Log Table: every filter in the bar in a wide window (%d), Program on in More Filters… in a narrow one (%d)",
          wide, narrow);
    NSButton *more = (NSButton *)control(@"more");
    [more sendAction:more.action to:more.target];
    pump(0.2);
    NSPopUpButton *power = nil;
    for (NSWindow *w in NSApp.windows)
        if (!power) power = (NSPopUpButton *)viewWithIdentifier(w.contentView, @"table.filter.power.more");
    // Every row whole, a margin round them all.
    NSView *content = power;
    while (content && ![content.identifier isEqualToString:@"table.filter.more.content"]) content = content.superview;
    CGFloat margin = content ? 1000 : -1;
    for (NSString *kind in @[ @"program", @"country", @"grid", @"zone", @"distance", @"power", @"problems" ]) {
        NSView *one = content ? viewWithIdentifier(content, [NSString stringWithFormat:@"table.filter.%@.more", kind]) : nil;
        const NSRect at = one ? [one convertRect:one.bounds toView:content] : NSZeroRect, all = content.bounds;
        margin = one ? std::min({margin, NSMinY(at) - NSMinY(all), NSMaxY(all) - NSMaxY(at), NSMinX(at) - NSMinX(all), NSMaxX(all) - NSMaxX(at)}) : -1;
        if (margin < 0) break;
    }
    if (content) snapshot(content.window, "table-more-filters");
    CHECK(margin >= 8, "Log Table: More Filters shows every row whole, %.0f points or more round them", margin);
    bool chosen = power && choose(power, @"3");
    CHECK(chosen && calls() == "JA1CCC" && [more.title isEqualToString:@"More Filters (1)…"],
          "Log Table: More Filters' Power over 100 W keeps JA1CCC (%s), the button says %s", calls().c_str(), more.title.UTF8String);
    [lw setFrame:frame display:YES];
    pump(0.2);
    NSPopUpButton *barPower = (NSPopUpButton *)control(@"power");
    CHECK([barPower.selectedItem.representedObject isEqual:@"3"],
          "Log Table: the bar's Power shows what More Filters chose (%s)", barPower.selectedItem.title.UTF8String);
    clearAll();

    H.doc = was;
    follow();
    [findButton(pane, @"Close") performClick:nil];
    pump(0.2);
}

}  // namespace logtable
