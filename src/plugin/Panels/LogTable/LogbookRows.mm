// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Logbook's rows' menu, for managing QSOs (see LogTableInternal.h): Edit in QSO Panel, Show in Details, Show on World Map and
// Look Up; QSL ▸; Copy as ADIF, Copy as CSV, Duplicate and Delete…; Log Summary, Awards and Go to Record in the Editor. And Log
// Tools' Renumber Serials…. Each acts on the rows the menu took as it opened (tableMenuChosen); a write is one undo step, through
// tableChange, into the records found in the log as it is now (rowsNow). The spreadsheet's items stay in LogTable.mm.
#import "Panels/LogTable/LogTableInternal.h"
#import "Foundation/Clipboard.h"
#import "Foundation/L10n.h"
#import "Foundation/Network.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "Services/ChosenQso.h"
#import "Services/Lookup.h"
#import "Services/Sync.h"
#import "UI/Controls.h"
#import "UI/Presenting.h"
#import "UI/RecordsTable.h"
#import "Windowing/Panels.h"
#include "adif_contest.h"
#include "adif_edit.h"
#include "adif_layout.h"
#include "adif_tools.h"
#include "adif_upload.h"

#include <algorithm>
#include <objc/runtime.h>
#include <string>
#include <string_view>
#include <vector>

using namespace adifhost;

namespace logtable::internal {
namespace {

// A value as written, without the spaces around it; and upper case (an enumeration's: ADIF's are case-insensitive).
std::string trimmed(std::string_view s) {
    const size_t b = s.find_first_not_of(" \t\r\n"), e = s.find_last_not_of(" \t\r\n");
    return b == std::string_view::npos ? std::string() : std::string(s.substr(b, e - b + 1));
}

std::string upperTrimmed(std::string_view s) {
    std::string o = trimmed(s);
    for (char &c : o)
        if (c >= 'a' && c <= 'z') c = (char)(c - 'a' + 'A');
    return o;
}

// The items whose state follows the rows a menu opens over: the rows' menu's (rowItemsFollow), and the menu bar's Chosen QSOs,
// made again each time it opens.
struct RowItems {
    NSMenuItem *edit = nil, *details = nil, *worldMap = nil, *lookUp = nil, *enrich = nil, *send = nil, *qsl = nil, *upload = nil,
               *copyAdif = nil, *copyCsv = nil, *duplicate = nil, *remove = nil, *worldMapAll = nil, *goTo = nil;
};
RowItems rowMenuItems;

// The records of `rows`, as the table shows them.
std::vector<adif::Record> recordsOf(const std::vector<NSInteger> &rows) {
    std::vector<adif::Record> out;
    for (NSInteger row : rows)
        if (row >= 0 && (size_t)row < table.recs.size()) out.push_back(table.recs[(size_t)row]);
    return out;
}

// The rows of `then` (the table's records when a question was asked) among the table's records now: a refresh may come before
// it's answered. Empty, and said, when one went or can't be told from another.
std::vector<NSInteger> rowsAgain(const std::vector<adif::Record> &then, const std::vector<NSInteger> &rows) {
    std::vector<NSInteger> out;
    for (long at : adif::recordsFollowed(then, std::vector<long>(rows.begin(), rows.end()), table.recs)) {
        if (at < 0) {
            tableRowsNotWritten();
            return {};
        }
        out.push_back(at);
    }
    return out;
}

// The window the table is in, for its questions (a sheet on it: only that window waits).
NSWindow *tableWindow() { return table.w.view.window; }

#pragma mark - Showing a QSO

// Show in Details: Details on in the Logbook, scrolled to; in a console frame of Operating or Activation, QSO Details shown (it
// shows the QSOs chosen there too).
void showInDetails() {
    if (panelsHere()) showPanel(kDetailsPanel);
    else panels::setShown(adif::layout::kQsoDetails, true);
}

void showOnWorldMap(NSInteger row) {
    if (row < 0 || (size_t)row >= table.recs.size()) return;
    if (table.buffer != buffer()) return tableSay(T(@"The World Map shows the active log: make this log the active one first."), 1);
    chosenqso::showOnMap(table.recs[(size_t)row].number);
}

// Look Up: the call's page on QRZ.com, in the browser (its /db/ page, as Awards opens one).
void lookUp(NSInteger row) {
    if (row < 0 || (size_t)row >= table.recs.size()) return;
    const std::string call = trimmed(table.recs[(size_t)row].get("CALL"));
    if (call.empty()) return;
    NSString *path = [ADIFString(call) stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLPathAllowedCharacterSet];
    ADIFOpenURL([@"https://www.qrz.com/db/" stringByAppendingString:path ?: @""], ^(NSString *why) { tableSay(why, 1); });
}

// Log Summary and Awards: their panels on in the Logbook; elsewhere their windows, as the plugin's menu opens them.
void showCounts(PanelKind kind) {
    if (panelsHere()) return showPanel(kind);
    if (kind == kSummaryPanel) openLogSummary();
    else openAwards();
}

#pragma mark - QSL

enum class Qsl { sent, received, requested };

// QSL ▸ (ADIF 3.1.8's QSL_SENT and QSL_RCVD): Sent is QSL_SENT Y with QSLSDATE today; Received, QSL_RCVD Y with QSLRDATE today;
// Requested, QSL_RCVD R ("the logging station has requested a QSL card"), no date (QSLRDATE is for Y, I and V only). A QSO
// already so, or received when asking for the card, is left as it is, and said.
void markQsl(Qsl what) {
    const Chosen chosen = tableMenuChosen();
    if (chosen.rows.empty()) return;
    std::vector<int> groups;
    Version v;
    std::vector<adif::Record> found;
    if (!rowsNow(chosen.rows, &groups, &v, &found)) return;
    const std::string today = utcNow("%Y%m%d");
    std::vector<adif::CellChange> changes;
    size_t marked = 0;
    for (size_t i = 0; i < found.size(); ++i) {
        const std::string sent = upperTrimmed(found[i].get("QSL_SENT"));
        const std::string rcvd = upperTrimmed(found[i].get("QSL_RCVD"));
        if (what == Qsl::sent) {
            if (sent == "Y") continue;
            changes.push_back({groups[i], "QSL_SENT", "Y"});
            changes.push_back({groups[i], "QSLSDATE", today});
        } else if (what == Qsl::received) {
            if (rcvd == "Y") continue;
            changes.push_back({groups[i], "QSL_RCVD", "Y"});
            changes.push_back({groups[i], "QSLRDATE", today});
        } else {
            if (rcvd == "Y" || rcvd == "R") continue;
            changes.push_back({groups[i], "QSL_RCVD", "R"});
        }
        ++marked;
    }
    const size_t left = found.size() - marked;
    if (!marked) {
        tableSay(what == Qsl::sent       ? TP(@"The QSO was already marked sent.", @"The {n} QSOs were already marked sent.", (long long)left)
                 : what == Qsl::received ? TP(@"The QSO was already marked received.", @"The {n} QSOs were already marked received.",
                                              (long long)left)
                                         : TP(@"The QSO's card was already requested or received.",
                                              @"The {n} QSOs' cards were already requested or received.", (long long)left),
                 -1);
        return;
    }
    if (!tableChange(v, changes, {}, {})) return;
    NSString *done = what == Qsl::sent       ? TP(@"Marked {n} QSO sent, dated today.", @"Marked {n} QSOs sent, dated today.", (long long)marked)
                     : what == Qsl::received ? TP(@"Marked {n} QSO received, dated today.", @"Marked {n} QSOs received, dated today.",
                                                  (long long)marked)
                                             : TP(@"Marked {n} QSO's card requested.", @"Marked {n} QSOs' cards requested.", (long long)marked);
    NSString *also = left ? [@" " stringByAppendingString:TP(@"{n} was already so.", @"{n} were already so.", (long long)left)] : @"";
    tableSay([NSString stringWithFormat:@"%@%@ %@", done, also, T(@"One undo step brings them back.")], -1);
}

#pragma mark - Copy, duplicate and delete

void copyAsAdif() {
    const std::vector<adif::Record> recs = recordsOf(tableMenuChosen().rows);
    if (recs.empty()) return;
    std::string text;
    for (const adif::Record &r : recs) text += adif::buildRecord(r.fields, adif::Layout::RecordPerLine, "\n", lengthUnit(), true).text;
    NSPasteboard *pb = clipboard::pasteboard();
    [pb clearContents];
    [pb setString:ADIFString(text) forType:NSPasteboardTypeString];
    tableSay(TP(@"Copied {n} QSO as ADIF: paste it into a log.", @"Copied {n} QSOs as ADIF: paste them into a log.",
                (long long)recs.size()),
             -1);
}

// Copy as CSV: the columns shown, in their order, as Export's QSOs Shown as CSV writes them (RFC 4180).
void copyAsCsv() {
    const std::vector<adif::Record> recs = recordsOf(tableMenuChosen().rows);
    if (recs.empty()) return;
    std::vector<std::string> columns;
    for (size_t c : [table.w.table columnOrder])
        if (c >= 1 && c <= table.columns.size()) columns.push_back(table.columns[c - 1]);
    NSString *csv = ADIFString(adif::toCsv(recs, columns));
    NSPasteboard *pb = clipboard::pasteboard();
    [pb clearContents];
    [pb setString:csv forType:NSPasteboardTypeString];
    [pb setString:csv forType:@"public.comma-separated-values-text"];
    tableSay(TP(@"Copied {n} QSO as CSV, with a heading row of field names.", @"Copied {n} QSOs as CSV, with a heading row of field names.",
                (long long)recs.size()),
             -1);
}

// Duplicate: each QSO again at the end of the log, without what says it was uploaded or confirmed (adif::isTrackingField: the
// statuses, their dates and APP_ fields), the first copy chosen.
void duplicate() {
    const Chosen chosen = tableMenuChosen();
    if (chosen.rows.empty()) return;
    std::vector<int> groups;
    Version v;
    std::vector<adif::Record> found;
    if (!rowsNow(chosen.rows, &groups, &v, &found)) return;
    std::vector<std::vector<std::pair<std::string, std::string>>> copies;
    for (const adif::Record &r : found) {
        std::vector<std::pair<std::string, std::string>> fields;
        for (const auto &f : r.fields)
            if (!adif::isTrackingField(f.first) && !f.second.empty()) fields.push_back(f);
        copies.push_back(std::move(fields));
    }
    const size_t before = table.recs.size();
    if (!tableChange(v, {}, {}, copies)) return;
    if (table.recs.size() > before) [table.w.table selectRow:(NSInteger)before];
    tableSay(TP(@"Added a copy of the QSO at the end, without its upload and QSL statuses. Command-Z takes it away.",
                @"Added copies of the {n} QSOs at the end, without their upload and QSL statuses. Command-Z takes them away.",
                (long long)copies.size()),
             -1);
}

// Delete…: asked first, as a sheet on the table's window (the menu's item; Command-Delete deletes at once, as in a spreadsheet).
void deleteAsked() {
    const Chosen chosen = tableMenuChosen();
    if (chosen.rows.empty()) return;
    const std::vector<adif::Record> then = table.recs;
    const std::vector<NSInteger> rows = chosen.rows;
    const long long n = (long long)rows.size();
    ui::ask(tableWindow(), @"table.delete", TP(@"Delete {n} QSO?", @"Delete {n} QSOs?", n), T(@"One undo step brings them back."),
            @[ T(@"Delete"), T(@"Cancel") ], ^(NSInteger answer) {
                if (answer != 0) return;
                std::vector<NSInteger> now = rowsAgain(then, rows);
                if (!now.empty()) tableDeleteRows({now, ""});
            },
            true);
}

}  // namespace

#pragma mark - Enrich, Upload and the World Map on rows

std::vector<NSInteger> toolbarRows() {
    if (!table.w || table.buffer != buffer()) return {};
    std::vector<NSInteger> rows = [table.w.table selectedRows];
    if (!rows.empty()) return rows;
    rows = [table.w.table shownRows];
    return rows.size() < table.recs.size() ? rows : std::vector<NSInteger>();
}

void tableEnrich(long source, const std::vector<NSInteger> &rows) {
    if (table.buffer != buffer()) return tableSay(T(@"Enrich Log changes the active log: make this log the active one first."), 1);
    openEnrichFor(source, recordsOf(rows));
}

void tableUpload(int service, const std::vector<NSInteger> &rows) {
    if (table.buffer != buffer()) return tableSay(T(@"Uploads send the active log's QSOs: make this log the active one first."), 1);
    openUploadFor(service, recordsOf(rows));
}

void tableWorldMapOf(const std::vector<NSInteger> &rows) {
    if (table.buffer != buffer()) return tableSay(T(@"The World Map shows the active log: make this log the active one first."), 1);
    showWorldMapOf(recordsOf(rows));
}

namespace {

// The sources Enrich offers on rows (Enrich Log's, an ADIFSource each), and the services Upload does (the sheet's four).
const struct {
    long source;
    NSString *title, *ident;
} kEnrichSources[] = {{ADIFSourceQRZ, N(@"QRZ.com…"), @"qrz"},
                      {ADIFSourceHamQTH, N(@"HamQTH…"), @"hamqth"},
                      {ADIFSourceCountryData, N(@"Country Data (offline)…"), @"country"}};
const struct {
    adif::UploadService service;
    NSString *ident;
} kUploadServices[] = {{adif::UploadService::LoTW, @"lotw"},
                       {adif::UploadService::ClubLog, @"clublog"},
                       {adif::UploadService::QRZ, @"qrz"},
                       {adif::UploadService::EQSL, @"eqsl"}};

}  // namespace

void addEnrichItems(NSMenu *menu, NSString *prefix, std::vector<NSInteger> (^rows)(void)) {
    for (const auto &s : kEnrichSources) {
        const long source = s.source;
        NSMenuItem *item = [menu addItemWithTitle:T(s.title) action:nil keyEquivalent:@""];
        item.identifier = [prefix stringByAppendingString:s.ident];
        ADIFBlockMenuItem(item, ^{ tableEnrich(source, rows()); });
    }
}

// The rows and pipeline copied into the question's block, which keeps a C++ reference as a reference (both arrive as temporaries).
void tableSend(const std::string &pipelineNow, const std::vector<NSInteger> &rowsNow) {
    const std::string pipeline = pipelineNow;
    const std::vector<NSInteger> rows = rowsNow;
    if (table.buffer != buffer())
        return tableSay(T(@"Send Through Pipeline sends the active log's QSOs: make this log the active one first."), 1);
    const size_t n = rows.empty() ? table.recs.size() : rows.size();
    if (!n) return tableSay(T(@"The log has no QSOs to send."), -1);
    const syncengine::SendPlan plan = syncengine::sendPlan(pipeline, path());
    if (!plan.refused.empty()) return tableSay(ADIFString(plan.refused), 1);
    const std::vector<adif::Record> then = table.recs;
    const std::string name = plan.name;
    ui::ask(tableWindow(), @"table.send",
            ADIFString(trp("Send {n} QSO through {pipeline}?", "Send {n} QSOs through {pipeline}?", (long long)n, {{"pipeline", name}})),
            ADIFString(plan.detail), @[ T(@"Send"), T(@"Cancel") ], ^(NSInteger answer) {
                if (answer != 0) return;
                std::vector<adif::Record> records;
                if (rows.empty()) records = table.recs;  // the whole log as it is now
                else {
                    std::vector<NSInteger> now = rowsAgain(then, rows);
                    if (now.empty()) return;
                    records = recordsOf(now);
                }
                std::vector<adif::FieldList> qsos;
                for (const adif::Record &r : records) qsos.push_back(r.fields);
                std::string why;
                if (!syncengine::sendLogged(pipeline, path(), qsos, &why)) return tableSay(ADIFString(why), 1);
                tableSay(ADIFString(trf("{qsos} on their way through {pipeline}: Sync Activity shows where each goes.",
                                        {{"qsos", plural(qsos.size(), "QSO")}, {"pipeline", name}})),
                         -1);
            });
}

void addSendItems(NSMenu *menu, NSString *prefix, std::vector<NSInteger> (^rows)(void)) {
    const std::string log = path();
    const std::vector<adif::sync::Pipeline> pipes = syncengine::pipelines();
    for (const adif::sync::Pipeline &p : pipes) {
        const std::string id = p.id;
        const syncengine::SendPlan plan = syncengine::sendPlan(id, log);
        NSMenuItem *item = [menu addItemWithTitle:[ADIFString(plan.name) stringByAppendingString:@"…"] action:nil keyEquivalent:@""];
        item.identifier = [prefix stringByAppendingString:ADIFString(id)];
        if (plan.refused.empty()) {
            ADIFBlockMenuItem(item, ^{ tableSend(id, rows()); });
            item.toolTip = ADIFString(plan.detail);
        } else {
            item.enabled = NO;
            item.toolTip = ADIFString(plan.refused);
        }
    }
    if (pipes.empty()) {
        NSMenuItem *none = [menu addItemWithTitle:T(@"No pipelines yet") action:nil keyEquivalent:@""];
        none.identifier = [prefix stringByAppendingString:@"none"];
        none.enabled = NO;
    }
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *settings = [menu addItemWithTitle:T(@"Sync Settings…") action:nil keyEquivalent:@""];
    settings.identifier = [prefix stringByAppendingString:@"settings"];
    settings.toolTip = T(@"Settings → Sync: the pipelines, their steps and where their QSOs go");
    ADIFBlockMenuItem(settings, ^{ openSettings(-6); });
}

#pragma mark - The rows' menu

namespace {

// The items for managing QSOs, added to `menu` in the sheet's order.
RowItems makeRowItems(NSMenu *menu) {
    RowItems items;
    auto add = [&](NSMenu *into, NSString *title, NSString *ident, void (^block)(void)) {
        NSMenuItem *item = [into addItemWithTitle:title action:nil keyEquivalent:@""];
        item.identifier = ident;
        ADIFBlockMenuItem(item, block);
        return item;
    };
    // One row: the QSO in the QSO panel, Details, the World Map, QRZ.com.
    items.edit = add(menu, T(@"Edit in QSO Panel"), @"table.row.edit", ^{
        std::vector<NSInteger> rows = tableMenuChosen().rows;
        if (rows.size() == 1) tableEditInQsoPanel(rows[0]);
    });
    items.details = add(menu, T(@"Show in Details"), @"table.row.details", ^{
        tableMenuChosen();  // the rows chosen are the menu's (a right-click chooses the row clicked)
        showInDetails();
    });
    items.worldMap = add(menu, T(@"Show on World Map"), @"table.row.worldmap", ^{
        std::vector<NSInteger> rows = tableMenuChosen().rows;
        if (rows.size() == 1) showOnWorldMap(rows[0]);
    });
    items.lookUp = add(menu, T(@"Look Up (QRZ.com)"), @"table.row.lookup", ^{
        std::vector<NSInteger> rows = tableMenuChosen().rows;
        if (rows.size() == 1) lookUp(rows[0]);
    });
    [menu addItem:NSMenuItem.separatorItem];
    // Enrich ▸ and Upload ▸: Enrich Log and an Upload window for the chosen rows only, each shown before anything changes or is sent.
    items.enrich = [menu addItemWithTitle:T(@"Enrich") action:nil keyEquivalent:@""];
    items.enrich.identifier = @"table.row.enrich";
    items.enrich.submenu = [[NSMenu alloc] initWithTitle:T(@"Enrich")];
    addEnrichItems(items.enrich.submenu, @"table.row.enrich.", ^{ return tableMenuChosen().rows; });
    items.send = [menu addItemWithTitle:T(@"Send Through Pipeline") action:nil keyEquivalent:@""];  // filled as the menu opens
    items.send.identifier = @"table.row.send";
    items.send.submenu = [[NSMenu alloc] initWithTitle:T(@"Send Through Pipeline")];
    items.qsl = [menu addItemWithTitle:T(@"QSL") action:nil keyEquivalent:@""];
    items.qsl.identifier = @"table.row.qsl";
    NSMenu *qsl = [[NSMenu alloc] initWithTitle:T(@"QSL")];
    add(qsl, T(@"Sent"), @"table.row.qsl.sent", ^{ markQsl(Qsl::sent); }).toolTip =
        T(@"Your card sent: QSL_SENT Y, QSLSDATE today.");
    add(qsl, T(@"Received"), @"table.row.qsl.received", ^{ markQsl(Qsl::received); }).toolTip =
        T(@"Their card received: QSL_RCVD Y, QSLRDATE today.");
    add(qsl, T(@"Requested"), @"table.row.qsl.requested", ^{ markQsl(Qsl::requested); }).toolTip =
        T(@"You asked for their card: QSL_RCVD R.");
    items.qsl.submenu = qsl;
    items.upload = [menu addItemWithTitle:T(@"Upload") action:nil keyEquivalent:@""];
    items.upload.identifier = @"table.row.upload";
    NSMenu *upload = [[NSMenu alloc] initWithTitle:T(@"Upload")];
    for (const auto &u : kUploadServices) {
        const int service = (int)u.service;
        add(upload, [ADIFString(adif::uploadServiceName(u.service)) stringByAppendingString:@"…"],
            [@"table.row.upload." stringByAppendingString:u.ident], ^{ tableUpload(service, tableMenuChosen().rows); });
    }
    items.upload.submenu = upload;
    [menu addItem:NSMenuItem.separatorItem];
    items.copyAdif = add(menu, T(@"Copy as ADIF"), @"table.row.copyadif", ^{ copyAsAdif(); });
    items.copyCsv = add(menu, T(@"Copy as CSV"), @"table.row.copycsv", ^{ copyAsCsv(); });
    items.duplicate = add(menu, TP(@"Duplicate {n} QSO", @"Duplicate {n} QSOs", 1), @"table.row.duplicate", ^{ duplicate(); });
    items.remove = add(menu, TP(@"Delete {n} QSO…", @"Delete {n} QSOs…", 1), @"table.row.delete", ^{ deleteAsked(); });
    [menu addItem:NSMenuItem.separatorItem];
    add(menu, T(@"Log Summary"), @"table.row.summary", ^{
        tableMenuChosen();
        showCounts(kSummaryPanel);
    });
    add(menu, T(@"Awards"), @"table.row.awards", ^{
        tableMenuChosen();
        showCounts(kAwardsPanel);
    });
    // The rows chosen, when there are several; else the rows shown, as the Logbook's filters leave them (none hidden: the whole log).
    items.worldMapAll = add(menu, T(@"World Map of These QSOs"), @"table.row.worldmapall", ^{
        std::vector<NSInteger> rows = tableMenuChosen().rows;
        if (rows.size() < 2) {
            rows = [table.w.table shownRows];
            if (rows.size() == table.recs.size()) rows.clear();
        }
        tableWorldMapOf(rows);
    });
    items.goTo = add(menu, T(@"Go to Record in the Editor"), @"table.row.goto", ^{
        std::vector<NSInteger> rows = tableMenuChosen().rows;
        if (rows.size() == 1 && table.buffer == buffer() && (size_t)rows[0] < table.starts.size())
            goTo(scintilla(), table.starts[(size_t)rows[0]], true);
    });
    return items;
}

// `items` enabled for `chosen`, Duplicate and Delete named for how many, Send's pipelines as they are now.
void follow(const RowItems &items, const Chosen &chosen) {
    const size_t n = chosen.rows.size();
    const bool active = table.w && table.buffer == buffer(), one = n == 1;
    const bool call = one && (size_t)chosen.rows[0] < table.recs.size() &&
                      !trimmed(table.recs[(size_t)chosen.rows[0]].get("CALL")).empty();
    items.edit.enabled = items.goTo.enabled = items.worldMap.enabled = one && active;
    items.lookUp.enabled = call;
    items.details.enabled = items.copyAdif.enabled = items.copyCsv.enabled = n > 0;
    items.qsl.enabled = items.duplicate.enabled = items.remove.enabled = items.enrich.enabled = items.upload.enabled =
        items.send.enabled = n > 0 && active;
    [items.send.submenu removeAllItems];  // the pipelines as they are now
    addSendItems(items.send.submenu, @"table.row.send.", ^{ return tableMenuChosen().rows; });
    items.worldMapAll.enabled = active;
    items.worldMapAll.toolTip = n > 1 ? TP(@"The World Map with only the {n} chosen QSO.", @"The World Map with only the {n} chosen QSOs.",
                                           (long long)n)
                                      : T(@"The World Map with only the QSOs the Logbook shows (all of them, when nothing is hidden).");
    const long long count = (long long)std::max<size_t>(n, 1);
    items.duplicate.title = TP(@"Duplicate {n} QSO", @"Duplicate {n} QSOs", count);
    items.remove.title = TP(@"Delete {n} QSO…", @"Delete {n} QSOs…", count);
}

}  // namespace

void addRowItems(NSMenu *menu) { rowMenuItems = makeRowItems(menu); }

void rowItemsFollow(const Chosen &chosen) { follow(rowMenuItems, chosen); }

#pragma mark - Renumber Serials

void tableRenumberSerials() {
    if (!table.w) return;
    std::vector<NSInteger> rows = [table.w.table selectedRows];
    if (rows.empty()) rows = [table.w.table shownRows];
    if (rows.empty()) return;
    if (table.buffer != buffer()) return tableSay(T(@"Renumber Serials changes the active log: make this log the active one first."), 1);
    size_t contests = 0;
    const size_t changing = adif::renumberSerials(recordsOf(rows), &contests).size();
    if (!changing) return tableSay(T(@"The serial numbers already count 1, 2, 3… in time order."), -1);
    const std::vector<adif::Record> then = table.recs;
    NSString *detail = contests == 1
                           ? TP(@"STX counts from 1 in time order: {n} QSO gets a new serial number. One undo step brings the old ones back.",
                                @"STX counts from 1 in time order: {n} QSOs get new serial numbers. One undo step brings the old ones back.",
                                (long long)changing)
                           : TF(@"Each of the {contests} contests (CONTEST_ID) counts from 1 in time order: {n} QSOs get new serial numbers. "
                                @"One undo step brings the old ones back.",
                                @{@"contests" : @(contests), @"n" : @(changing)});
    ui::ask(tableWindow(), @"table.renumber",
            TP(@"Renumber the serials of {n} QSO?", @"Renumber the serials of {n} QSOs?", (long long)rows.size()), detail,
            @[ T(@"Renumber"), T(@"Cancel") ], ^(NSInteger answer) {
                if (answer != 0) return;
                std::vector<NSInteger> now = rowsAgain(then, rows);
                std::vector<int> groups;
                Version v;
                std::vector<adif::Record> found;
                if (now.empty() || !rowsNow(now, &groups, &v, &found)) return;
                std::vector<adif::CellChange> changes;
                for (const adif::Renumbered &r : adif::renumberSerials(found))
                    changes.push_back({groups[r.index], "STX", std::to_string(r.serial)});
                if (changes.empty() || !tableChange(v, changes, {}, {})) return;
                tableSay(TP(@"Renumbered {n} serial number (one undo step).", @"Renumbered {n} serial numbers (one undo step).",
                            (long long)changes.size()),
                         -1);
            });
}

}  // namespace logtable::internal

// Fills the menu bar's Chosen QSOs as it opens (the menu holds its delegate weakly: the item keeps it).
@interface ADIFChosenQsosMenu : NSObject <NSMenuDelegate>
@end

@implementation ADIFChosenQsosMenu
- (void)menuNeedsUpdate:(NSMenu *)menu {
    using namespace logtable::internal;
    [menu removeAllItems];
    menu.autoenablesItems = NO;
    follow(makeRowItems(menu), table.w ? tableChosen() : Chosen());  // no table: every item off
}
@end

namespace logtable {

NSMenuItem *chosenQsosMenuItem() {
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:T(@"Chosen QSOs") action:nil keyEquivalent:@""];
    item.identifier = @"org.nextpad.adiflint.menu.logbook";
    item.submenu = [[NSMenu alloc] initWithTitle:item.title];
    ADIFChosenQsosMenu *filler = [[ADIFChosenQsosMenu alloc] init];
    item.submenu.delegate = filler;
    objc_setAssociatedObject(item, @selector(menuNeedsUpdate:), filler, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return item;
}

}  // namespace logtable
