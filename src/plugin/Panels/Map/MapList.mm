// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Interactive Map's list, under the map: the QSOs chosen; the contacts, parks or spots in view; the log's QSOs, the newest first;
// Check Log's problems in them; the DXCC entities worked, by band and mode. Its parts: ADIFViewList (the table's data source, and the
// delegate that fills every menu of the Map's window), each kind's columns, sort and rows, the cells, the bars, the row's menu,
// makeList (interface in MapInternal.h).
//
// Hosting:      the middle pane's lower item, under the map (MapPanes.mm).
// Settings:     mapListKind, mapListColumns<kind>, mapListSort<kind>, mapListFrom, mapListGrid, mapListUnits, mapListPageSize,
//               mapListWithin (stored keys: never renamed).
// Identifiers:  map.list and map.list.<part> (kind, title, table, search, sort, back, from, grid, units, within, page, pagesize...).
// See:          docs/reference/map.md, "The list: the QSOs chosen, and what's in view".

#import "Panels/Map/MapInternal.h"
#import "Foundation/MainThread.h"
#import "Services/ParkOutlines.h"
#import "Foundation/L10n.h"
#import "Panels/Map/MapView.h"
#import "Services/Country.h"
#import "Services/PotaParks.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "UI/Controls.h"
#include "adif_geo.h"
#include "adif_world.h"

#include <algorithm>
#include <cmath>
#include <map>
#include <set>

using namespace adifhost;

using namespace mapview;

// A list row's mark: POTA's tree in a colour, as text (an attachment), for a POTA activator's spot.
static NSAttributedString *treeMark(NSColor *color) {
    NSImage *image = [NSImage imageWithSize:NSMakeSize(11, 12)
                                    flipped:NO
                             drawingHandler:^BOOL(NSRect) {
                                 [color setFill];
                                 [ADIFTreePath(NSMakePoint(5.5, 6), 12) fill];
                                 return YES;
                             }];
    image.accessibilityDescription = T(@"POTA");
    NSTextAttachment *a = [[NSTextAttachment alloc] init];
    a.image = image;
    a.bounds = NSMakeRect(0, -2, 11, 12);
    return [NSAttributedString attributedStringWithAttachment:a];
}

#pragma mark - ADIFViewList

@implementation ADIFViewList
- (NSInteger)numberOfRowsInTableView:(NSTableView *)t {
    return (NSInteger)_rows.size();
}
- (NSView *)tableView:(NSTableView *)t viewForTableColumn:(NSTableColumn *)col row:(NSInteger)row {
    NSTextField *f = [t makeViewWithIdentifier:col.identifier owner:self];
    if (!f) {
        f = [NSTextField labelWithString:@""];
        f.identifier = col.identifier;
        f.lineBreakMode = NSLineBreakByTruncatingTail;
    }
    std::string column = ADIFStd(col.identifier);
    bool mark = column == "mark";
    auto st = _styles.find(column);
    int style = mark || st == _styles.end() ? 0 : st->second;
    f.alignment = style == 2 ? NSTextAlignmentRight : NSTextAlignmentLeft;
    f.font = style ? theme::digits(NSFont.smallSystemFontSize, NSFontWeightRegular)
                   : theme::small();
    f.textColor = NSColor.labelColor;
    if (row < 0 || (size_t)row >= _rows.size()) return f;
    const ADIFViewRow &r = _rows[(size_t)row];
    if (mark && r.tree) {
        f.attributedStringValue = treeMark(r.color ?: theme::faint());
    } else if (mark) {
        f.stringValue = r.color ? @"●" : @"";
        f.textColor = r.color ?: theme::faint();
    } else {
        f.stringValue = self.text ? self.text(r, column) : @"";
    }
    return f;
}
- (void)tableViewSelectionDidChange:(NSNotification *)n {
    NSTableView *t = n.object;
    if (_quiet || t.selectedRow < 0 || (size_t)t.selectedRow >= _rows.size()) return;
    if (self.onChoose) self.onChoose(_rows[(size_t)t.selectedRow]);
}
- (void)tableView:(NSTableView *)t sortDescriptorsDidChange:(NSArray<NSSortDescriptor *> *)old {
    if (!_building && self.onSort) self.onSort();
}
- (void)tableViewColumnDidMove:(NSNotification *)n {
    if (!_building && self.onColumnsChanged) self.onColumnsChanged();
}
- (void)tableViewColumnDidResize:(NSNotification *)n {
    if (!_building && self.onColumnsChanged) self.onColumnsChanged();
}
- (void)menuNeedsUpdate:(NSMenu *)menu {
    if (self.fillMenu) self.fillMenu(menu);
}
- (void)opened:(id)sender {
    NSTableView *t = sender;
    NSInteger row = t.clickedRow >= 0 ? t.clickedRow : t.selectedRow;  // the row double-clicked, else the one chosen
    if (row >= 0 && (size_t)row < _rows.size() && self.onOpen) self.onOpen(_rows[(size_t)row]);
}
@end

namespace map {

#pragma mark - Columns and sort

static bool qsoList(int kind) { return kind == kListSelected || kind == kListContacts || kind == kListRecent; }  // a QSO a row

// A column the list can show: its id, title, width, style (0 text, 1 digits, 2 digits on the
// right), whether it shows at first, and whether it sorts as a number.
struct ListColumn {
    const char *id, *title;
    CGFloat width;
    int style;
    bool on, number;
};

static const std::vector<ListColumn> &listColumns(int kind) {
    static const std::vector<ListColumn> kSelected = {
        {"record", N_("Record"), 66, 2, true, true},      {"call", N_("Call"), 76, 0, true, false},     {"date", N_("Date"), 76, 1, true, false},
        {"time", "UTC", 44, 1, true, false},               {"band", N_("Band"), 42, 1, true, false},     {"mode", N_("Mode"), 46, 0, true, false},
        {"grid", N_("Grid"), 62, 0, true, false},          {"confirmed", N_("Confirmed"), 68, 0, true, false},
        {"country", N_("Country"), 120, 0, false, false},  {"state", N_("State"), 42, 0, false, false},
        {"county", N_("County"), 100, 0, false, false},
        {"cq", "CQ", 32, 2, false, true},                  {"itu", "ITU", 32, 2, false, true},           {"park", N_("Park"), 76, 0, false, false},
        {"distance", N_("Distance"), 64, 2, false, true},  {"bearing", N_("Bearing"), 54, 2, false, true},
    };
    static const std::vector<ListColumn> kContacts = [] {
        std::vector<ListColumn> c = kSelected;
        for (ListColumn &col : c) {
            std::string id = col.id;
            col.on = id == "call" || id == "date" || id == "band" || id == "mode" || id == "distance" || id == "bearing";
        }
        return c;
    }();
    static const std::vector<ListColumn> kParks = {
        {"ref", N_("Reference"), 72, 1, true, false},     {"name", N_("Park"), 170, 0, true, false},
        {"location", N_("Location"), 80, 0, false, false},
        {"worked", N_("Worked"), 110, 0, false, false},   {"outline", N_("Outline"), 70, 0, false, false}, {"grid", N_("Grid"), 62, 0, false, false},
        {"distance", N_("Distance"), 64, 2, true, true},  {"bearing", N_("Bearing"), 54, 2, true, true},
    };
    static const std::vector<ListColumn> kSpots = {
        {"watch", "\u2605", 24, 1, true, true},             // on your watch list
        {"call", N_("Call"), 76, 0, true, false},          {"country", N_("Country"), 96, 0, true, false}, {"grid", N_("Grid"), 62, 0, true, false},
        {"distance", N_("Distance"), 64, 2, true, true},   {"khz", "kHz", 60, 2, true, true},             {"band", N_("Band"), 42, 1, true, false},
        {"mode", N_("Mode"), 46, 0, true, false},          {"spotter", N_("Spotter"), 66, 0, true, false}, {"age", N_("Age"), 52, 2, true, true},
        {"need", N_("Why it matters"), 150, 0, true, true}, {"time", "UTC", 44, 1, false, false},
        {"program", N_("Program"), 60, 0, false, false},
        {"ref", N_("Reference"), 76, 0, false, false},     {"park", N_("Park"), 140, 0, false, false},
        {"source", N_("Source"), 80, 0, false, false},
        {"snr", "SNR", 44, 2, false, true},                {"comment", N_("Comment"), 160, 0, false, false},
        {"bearing", N_("Bearing"), 54, 2, false, true},
    };
    static const std::vector<ListColumn> kRecent = [] {
        std::vector<ListColumn> c = kSelected;
        for (ListColumn &col : c) {
            std::string id = col.id;
            col.on = id == "call" || id == "date" || id == "time" || id == "band" || id == "mode" || id == "grid" || id == "country" ||
                     id == "confirmed";
        }
        return c;
    }();
    static const std::vector<ListColumn> kIssues = {
        {"record", N_("Record"), 66, 2, true, true},      {"call", N_("Call"), 76, 0, true, false},  {"date", N_("Date"), 76, 1, true, false},
        {"band", N_("Band"), 42, 1, false, false},         {"severity", N_("Kind"), 66, 0, true, false}, {"field", N_("Field"), 110, 0, true, false},
        {"problem", N_("Problem"), 420, 0, true, false},   {"distance", N_("Distance"), 64, 2, false, true},
    };
    // DXCC Progress: each entity worked, its bands from 160m to 6m and its modes, ● confirmed, ○ worked.
    static const std::vector<ListColumn> kDxcc = {
        {"entity", N_("DXCC entity"), 160, 0, true, false}, {"dxcc", "DXCC", 44, 2, false, true},
        {"cont", N_("Continent"), 64, 1, false, false},
        {"qsos", N_("QSOs"), 48, 2, true, true},           {"bands", N_("Bands"), 48, 2, true, true},
        {"confirmedBands", N_("Confirmed"), 70, 2, true, true},
        {"b160m", "160", 30, 1, true, true}, {"b80m", "80", 26, 1, true, true}, {"b60m", "60", 26, 1, false, true}, {"b40m", "40", 26, 1, true, true},
        {"b30m", "30", 26, 1, true, true},   {"b20m", "20", 26, 1, true, true}, {"b17m", "17", 26, 1, true, true},  {"b15m", "15", 26, 1, true, true},
        {"b12m", "12", 26, 1, true, true},   {"b10m", "10", 26, 1, true, true}, {"b6m", "6", 26, 1, true, true},    {"cw", "CW", 32, 1, true, true},
        {"phone", N_("Phone"), 48, 1, true, true},         {"data", N_("Data"), 42, 1, true, true},
        {"distance", N_("Distance"), 64, 2, false, true},
        {"bearing", N_("Bearing"), 54, 2, false, true},
    };
    static const std::vector<ListColumn> kSatellites = {
        {"name", N_("Satellite"), 96, 0, true, false},     {"now", N_("Now"), 104, 1, true, false},
        {"status", N_("Status"), 92, 0, true, false},
        {"next", N_("Next pass"), 86, 2, true, true},      {"highest", N_("Highest"), 58, 2, true, true},
        {"downlink", N_("Downlink"), 118, 1, true, false}, {"mode", N_("Mode"), 52, 0, true, false},
        {"uplink", N_("Uplink"), 118, 1, false, false},    {"height", N_("Height"), 64, 2, false, true},
        {"distance", N_("Distance"), 64, 2, false, true},  {"bearing", N_("Bearing"), 54, 2, false, true},
    };
    switch (kind) {
        case kListSatellites: return kSatellites;
        case kListSelected: return kSelected;
        case kListContacts: return kContacts;
        case kListParks: return kParks;
        case kListRecent: return kRecent;
        case kListIssues: return kIssues;
        case kListDxcc: return kDxcc;
        default: return kSpots;
    }
}

static const ListColumn *listColumn(int kind, const std::string &id) {
    for (const ListColumn &c : listColumns(kind))
        if (id == c.id) return &c;
    return nullptr;
}

// The columns shown, in order, with their widths: as last left (mapListColumns<kind>:
// "call:76,date:76"), else the kind's own.
static std::vector<std::pair<std::string, CGFloat>> shownColumns(int kind) {
    std::vector<std::pair<std::string, CGFloat>> out;
    for (const std::string &item : settings::mapListColumns.items(std::to_string(kind))) {
        std::string id = item.substr(0, item.find(':'));
        const ListColumn *c = listColumn(kind, id);
        if (!c) continue;
        CGFloat width = item.find(':') == std::string::npos ? c->width : std::atof(item.c_str() + item.find(':') + 1);
        out.emplace_back(id, std::clamp(width, (CGFloat)24, (CGFloat)600));
    }
    if (out.empty())
        for (const ListColumn &c : listColumns(kind))
            if (c.on) out.emplace_back(c.id, c.width);
    return out;
}

// The sort chosen (mapListSort<kind>: "distance", "-date"), else the kind's: the log's order for the QSOs chosen and for the
// problems, the newest first for Recent, the best spots first, the DXCC entities by name, else the nearest first.
static std::pair<std::string, bool> listSort(int kind) {
    std::string v = settings::mapListSort.text(std::to_string(kind));
    bool ascending = v.empty() || v[0] != '-';
    std::string id = ascending ? v : v.substr(1);
    if (!listColumn(kind, id)) {
        id = kind == kListSelected || kind == kListIssues ? "record"
             : kind == kListRecent                        ? "date"
             : kind == kListSpots                         ? "need"
             : kind == kListDxcc                          ? "entity"
             : kind == kListSatellites                    ? "next"
                                                          : "distance";
        ascending = kind != kListRecent;
    }
    return {id, ascending};
}

// The list's Sort menu: the orders that matter for each kind (a column clicked can sort by any).
static const std::vector<SortChoice> &sortChoices(int kind) {
    static const std::vector<SortChoice> kSpots = {{N_("Best opportunity"), "need", true}, {N_("Newest"), "age", true},
                                                   {N_("Nearest"), "distance", true},      {N_("Strongest signal"), "snr", false},
                                                   {N_("Band"), "band", true},             {N_("Call"), "call", true}};
    static const std::vector<SortChoice> kQsos = {{N_("Newest"), "date", false}, {N_("Oldest"), "date", true},   {N_("Call"), "call", true},
                                                  {N_("Band"), "band", true},    {N_("Nearest"), "distance", true},
                                                  {N_("Log order"), "record", true}};
    static const std::vector<SortChoice> kParks = {{N_("Nearest"), "distance", true}, {N_("Reference"), "ref", true}, {N_("Name"), "name", true}};
    static const std::vector<SortChoice> kIssues = {{N_("Log order"), "record", true}, {N_("Errors first"), "severity", true},
                                                    {N_("Field"), "field", true}, {N_("Call"), "call", true}};
    static const std::vector<SortChoice> kDxcc = {{N_("Name"), "entity", true},           {N_("Most bands"), "bands", false},
                                                  {N_("Most confirmed"), "confirmedBands", false}, {N_("Fewest confirmed"), "confirmedBands", true},
                                                  {N_("Most QSOs"), "qsos", false},       {N_("Nearest"), "distance", true}};
    static const std::vector<SortChoice> kSatellites = {{N_("Next pass"), "next", true}, {N_("Highest"), "highest", false}, {N_("Name"), "name", true},
                                                        {N_("Nearest"), "distance", true}};
    if (kind == kListSatellites) return kSatellites;
    return kind == kListSpots ? kSpots : kind == kListParks ? kParks : kind == kListIssues ? kIssues : kind == kListDxcc ? kDxcc : kQsos;
}

// The Sort menu for the list shown, its sort chosen ("By a column" when a column's title chose another).
static void fillSortMenu(int kind) {
    NSPopUpButton *p = mw.listSortMenu;
    if (!p) return;
    std::pair<std::string, bool> now = listSort(kind);
    [p removeAllItems];
    NSInteger chosen = -1;
    for (const SortChoice &c : sortChoices(kind)) {
        [p addItemWithTitle:TF(@"Sort: {how}", @{@"how" : ADIFString(tr(c.title))})];
        if (c.id == now.first && c.ascending == now.second) chosen = p.numberOfItems - 1;
    }
    if (chosen < 0) {
        [p addItemWithTitle:T(@"Sort: by a column")];
        chosen = p.numberOfItems - 1;
    }
    [p selectItemAtIndex:chosen];
}

// The table's columns for a kind: the colour mark, then those shown.
static void setListColumns(int kind, bool force = false) {
    if (mw.listColumnsFor == kind && !force) return;
    mw.listColumnsFor = kind;
    mw.listRows.building = YES;
    while (mw.listTable.tableColumns.count) [mw.listTable removeTableColumn:mw.listTable.tableColumns.lastObject];
    NSTableColumn *mark = [[NSTableColumn alloc] initWithIdentifier:@"mark"];
    mark.title = @"";
    mark.width = mark.minWidth = 14;
    mark.resizingMask = NSTableColumnNoResizing;
    [mw.listTable addTableColumn:mark];
    std::map<std::string, int> styles;
    for (const auto &shown : shownColumns(kind)) {
        const std::string &id = shown.first;
        CGFloat width = shown.second;
        const ListColumn *c = listColumn(kind, id);
        NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier:ADIFString(id)];
        col.title = *c->title ? @(tr(c->title).c_str()) : @"";
        col.width = width;
        col.minWidth = 24;
        col.resizingMask = NSTableColumnUserResizingMask;
        col.sortDescriptorPrototype = [NSSortDescriptor sortDescriptorWithKey:ADIFString(id) ascending:c->style != 2 || id == "distance"];
        if (c->style == 2) col.headerCell.alignment = NSTextAlignmentRight;
        [mw.listTable addTableColumn:col];
        styles[id] = c->style;
    }
    mw.listRows.styles = styles;
    auto [sortId, ascending] = listSort(kind);
    mw.listTable.sortDescriptors = @[ [NSSortDescriptor sortDescriptorWithKey:ADIFString(sortId) ascending:ascending] ];
    mw.listRows.building = NO;
}

// The columns as the person left them (order and widths), kept for the kind.
static void saveListColumns() {
    std::vector<std::string> items;
    for (NSTableColumn *col in mw.listTable.tableColumns)
        if (![col.identifier isEqualToString:@"mark"]) items.push_back(ADIFStd(col.identifier) + ":" + std::to_string((int)std::lround(col.width)));
    settings::mapListColumns.setItems(std::to_string(mw.listColumnsFor), items);
}

// The columns menu (the header's, and the Columns button's): a column each, ticked when shown;
// choosing one shows or hides it; Reset Columns goes back to the kind's own.
static void fillColumnsMenu(NSMenu *menu, bool pullDown) {
    [menu removeAllItems];
    if (pullDown) [menu addItemWithTitle:T(@"Columns") action:nil keyEquivalent:@""];  // the pull-down's own title
    int kind = mw.listColumnsFor < 0 ? 0 : mw.listColumnsFor;
    std::set<std::string> shown;
    for (const auto &c : shownColumns(kind)) shown.insert(c.first);
    for (const ListColumn &c : listColumns(kind)) {
        NSMenuItem *item = [menu addItemWithTitle:@(tr(c.title).c_str()) action:nil keyEquivalent:@""];
        item.state = shown.count(c.id) ? NSControlStateValueOn : NSControlStateValueOff;
        std::string id = c.id;
        ADIFBlockMenuItem(item, ^{
            std::vector<std::pair<std::string, CGFloat>> cols = shownColumns(kind);
            auto it = std::find_if(cols.begin(), cols.end(), [&](const auto &p) { return p.first == id; });
            if (it != cols.end()) {
                if (cols.size() > 1) cols.erase(it);  // the last one stays
            } else {
                cols.emplace_back(id, listColumn(kind, id)->width);
            }
            std::vector<std::string> items;
            for (const auto &[cid, w] : cols) items.push_back(cid + ":" + std::to_string((int)std::lround(w)));
            settings::mapListColumns.setItems(std::to_string(kind), items);
            setListColumns(kind, true);
            fillViewList();
        });
    }
    [menu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *reset = [menu addItemWithTitle:T(@"Reset Columns") action:nil keyEquivalent:@""];
    ADIFBlockMenuItem(reset, ^{
        settings::reset(settings::kResetByListColumns, std::to_string(kind));  // its columns and its sort (adif_settings.h)
        setListColumns(kind, true);
        fillViewList();
    });
}

#pragma mark - The rows of each kind

// Where the list measures from: your station (home), the map's centre, or a grid square typed.
// False when there's no such place (no home, a grid that isn't one): then the map's centre.
static bool listFromPlace(double *lat, double *lon, std::string *from) {
    NSInteger choice = mw.listFrom.indexOfSelectedItem;
    if (choice == 0 && !mw.home.empty() && adif::gridToLatLon(mw.home, lat, lon)) return *from = mw.home, true;
    std::string grid = ADIFStd([mw.listGrid.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]);
    if (choice == 2 && adif::gridToLatLon(grid, lat, lon)) return *from = grid, true;
    NSRect b = mw.view.bounds;
    double clon = 0, clat = 0;
    if (![mw.view lonLatAt:NSMakePoint(NSMidX(b), NSMidY(b)) lon:&clon lat:&clat]) clon = clat = 0;
    *lat = clat, *lon = clon, *from = adif::squareAt(clon, clat);
    return choice == 1;
}

static bool inView(double lat, double lon) { return NSPointInRect([mw.view viewPointForLon:lon lat:lat], mw.view.bounds); }

// A QSO's place: LAT/LON, else its GRIDSQUARE.
static bool qsoPlace(const adif::MapQso &q, double *lat, double *lon) {
    if (q.located) return *lat = q.lat, *lon = q.lon, true;
    return adif::gridToLatLon(q.grid, lat, lon);
}

// The rows for QSOs: the ones chosen (Selected: a row chooses nothing on the map), the log's (Recent), or those whose place is in
// view (Contacts). A Recent or Contacts row chooses its contact's marker while the contacts show, else its square; a Contacts row
// with neither is left out. Each with its distance and bearing when it has a place.
static std::vector<ADIFViewRow> qsoRows(int kind, double lat, double lon) {
    std::map<size_t, size_t> contactOf;  // QSO -> its marker in the view's contacts
    const std::vector<ADIFMapContact> &contacts = mw.view.contacts;
    for (size_t j = 0; j < contacts.size(); ++j)
        for (size_t qi : contacts[j].qsos) contactOf[qi] = j;
    std::map<std::string, size_t> squareOf;
    for (size_t s = 0; s < mw.data.squares.size(); ++s) squareOf[mw.data.squares[s].grid] = s;
    std::vector<size_t> qsos;
    if (kind == kListSelected) qsos = mw.listed;
    else if (kind == kListRecent)
        for (size_t i = 0; i < mw.data.qsos.size(); ++i) qsos.push_back(i);
    else
        for (size_t i = 0; i < mw.data.qsos.size(); ++i) {
            double a, o;
            if (qsoPlace(mw.data.qsos[i], &a, &o) && inView(a, o)) qsos.push_back(i);
        }
    std::vector<ADIFViewRow> rows;
    for (size_t i : qsos) {
        if (i >= mw.data.qsos.size()) continue;
        const adif::MapQso &q = mw.data.qsos[i];
        ADIFViewRow r;
        r.item = i;
        if (qsoPlace(q, &r.lat, &r.lon))
            r.km = adif::greatCircleKm(lat, lon, r.lat, r.lon), r.bearing = adif::initialBearing(lat, lon, r.lat, r.lon);
        std::string grid4 = q.grid.substr(0, std::min<size_t>(4, q.grid.size()));
        for (char &c : grid4) c = (char)toupper((unsigned char)c);
        if (kind == kListContacts || kind == kListRecent) {  // the row chooses its contact, else its square
            if (auto c = contactOf.find(i); q.located && c != contactOf.end() && mw.view.showContacts) {
                r.hit.kind = ADIFMapHit::Contact, r.hit.index = c->second, r.hit.square = adif::squareAt(r.lon, r.lat);
                r.span = 0.02;
            } else if (auto sq = squareOf.find(grid4); sq != squareOf.end()) {
                r.hit.kind = ADIFMapHit::Square, r.hit.index = sq->second, r.hit.square = grid4;
                r.span = q.grid.size() >= 6 ? 0.05 : 0.6;
            } else if (kind == kListContacts) {
                continue;
            }
        }
        r.color = [mw.view colorFor:[mw.view aggregate:std::vector<size_t>(1, i)] entity:NO];
        rows.push_back(r);
    }
    return rows;
}

// The rows for parks: those the map marks in the view.
static std::vector<ADIFViewRow> parkRows(double lat, double lon) {
    const adif::PotaParks &list = ADIFPotaParks();
    std::map<size_t, ADIFParkSpot> byPark;
    std::vector<size_t> candidates;
    for (const ADIFParkSpot &sp : [mw.view parksInView])
        if (byPark.emplace(sp.park, sp).second) candidates.push_back(sp.park);
    std::vector<ADIFViewRow> rows;
    for (const adif::ParkDistance &d : adif::nearestParks(list.parks(), candidates, lat, lon, candidates.size())) {
        const adif::PotaPark &p = list.parks()[d.park];
        ADIFViewRow r;
        r.item = d.park;
        r.hit.kind = ADIFMapHit::Pota, r.hit.index = d.park, r.hit.square = adif::squareAt(p.lon, p.lat);
        r.lat = p.lat, r.lon = p.lon, r.km = d.km, r.bearing = d.bearing;
        r.color = [mw.view parkColor:byPark[d.park]];
        rows.push_back(r);
    }
    return rows;
}

// The rows for spots: the stations spotted in view (the Spots layer's).
static std::vector<ADIFViewRow> spotRows(double lat, double lon) {
    const std::vector<ADIFMapSpot> &spots = mw.view.spots;
    std::vector<ADIFViewRow> rows;
    for (size_t k = 0; k < spots.size(); ++k) {
        const ADIFMapSpot &ms = spots[k];
        if (!inView(ms.lat, ms.lon)) continue;
        ADIFViewRow r;
        r.item = k;
        r.hit.kind = ADIFMapHit::Spot, r.hit.index = k, r.hit.square = adif::squareAt(ms.lon, ms.lat);
        r.lat = ms.lat, r.lon = ms.lon, r.span = ms.exact ? 0.1 : 1, r.rough = ms.rough;
        r.km = adif::greatCircleKm(lat, lon, ms.lat, ms.lon), r.bearing = adif::initialBearing(lat, lon, ms.lat, ms.lon);
        r.color = [mw.view spotColor:ms];
        r.tree = potaSpot(ms.spot);
        rows.push_back(r);
    }
    return rows;
}

// The rows for Check Log's problems: one a problem, at its QSO's contact or square.
static std::vector<ADIFViewRow> issueRows(double lat, double lon) {
    std::map<size_t, ADIFViewRow> byQso;
    for (const ADIFViewRow &r : qsoRows(kListRecent, lat, lon)) byQso[r.item] = r;
    std::vector<ADIFViewRow> rows;
    for (size_t i = 0; i < mw.issues.size(); ++i) {
        auto at = byQso.find(mw.issues[i].qso);
        ADIFViewRow r = at != byQso.end() ? at->second : ADIFViewRow();
        r.item = i;
        r.color = mw.issues[i].error ? theme::error() : theme::warning();
        rows.push_back(r);
    }
    return rows;
}

// The rows for DXCC Progress: each entity worked (as the filters keep the QSOs).
static std::vector<ADIFViewRow> dxccRows(double lat, double lon) {
    std::vector<ADIFViewRow> rows;
    for (size_t i = 0; i < mw.dxcc.size(); ++i) {
        const ADIFMapEntity &e = mw.dxcc[i];
        ADIFViewRow r;
        r.item = i;
        r.hit.kind = ADIFMapHit::Dxcc, r.hit.index = i, r.hit.square = adif::squareAt(e.lon, e.lat);
        r.lat = e.lat, r.lon = e.lon, r.span = 8;
        r.km = adif::greatCircleKm(lat, lon, e.lat, e.lon), r.bearing = adif::initialBearing(lat, lon, e.lat, e.lon);
        r.color = [mw.view colorFor:[mw.view aggregate:e.qsos] entity:YES];
        rows.push_back(r);
    }
    return rows;
}

// The rows for the satellites the map shows, wherever they are.
static std::vector<ADIFViewRow> satelliteRows(double lat, double lon) {
    std::vector<ADIFViewRow> rows;
    const std::vector<ADIFMapSatellite> &all = mw.view.satellites;
    for (size_t i = 0; i < all.size(); ++i) {
        ADIFViewRow r;
        r.item = i;
        r.hit.kind = ADIFMapHit::Satellite, r.hit.index = i;
        r.lat = all[i].lat, r.lon = all[i].lon, r.span = 25;
        r.km = adif::greatCircleKm(lat, lon, r.lat, r.lon), r.bearing = adif::initialBearing(lat, lon, r.lat, r.lon);
        r.color = all[i].fromStation && all[i].look.elevation > 0 ? NSColor.systemGreenColor : nil;  // up now
        rows.push_back(r);
    }
    return rows;
}

#pragma mark - Cells

// A DXCC entity's state on a band ("20m") or in a mode group (0 CW, 1 phone, 2 data): 2
// confirmed, 1 worked, 0 not.
static int entitySlot(int dxcc, const std::string &band, int mode) {
    const adif::WorkedIndex &w = mw.shownWorked;
    auto it = w.entities.find(dxcc);
    if (it == w.entities.end()) return 0;
    const adif::WorkedIndex::Entity &e = it->second;
    if (!band.empty()) return e.confirmedBands.count(band) ? 2 : e.bands.count(band) ? 1 : 0;
    return e.confirmedModes.count(mode) ? 2 : e.modes.count(mode) ? 1 : 0;
}

// A DXCC entity's continent, from the country data.
static std::string entityContinent(int dxcc) {
    static std::map<int, std::string> conts;
    static size_t contsFor = 0;
    const adif::CountryTable &countries = ADIFCountries();
    if (contsFor != countries.entities()) {
        conts.clear();
        for (const adif::CountryInfo &c : countries.all()) conts.emplace(c.dxcc, c.continent);
        contsFor = countries.entities();
    }
    auto it = conts.find(dxcc);
    return it == conts.end() ? "" : it->second;
}

// The DXCC entity of a list row, for its flag: an entity's, a spot's, a QSO's; 0 for the others.
static int cellDxcc(int kind, const ADIFViewRow &r) {
    if (kind == kListDxcc) return r.item < mw.dxcc.size() ? mw.dxcc[r.item].dxcc : 0;
    if (kind == kListSpots) return r.item < mw.view.spots.size() && !mw.view.spots[r.item].spot.heardMe ? mw.view.spots[r.item].status.dxcc : 0;
    size_t qso = r.item;
    if (kind == kListIssues) {
        if (r.item >= mw.issues.size()) return 0;
        qso = mw.issues[r.item].qso;
    } else if (!qsoList(kind)) return 0;
    return qso < mw.data.qsos.size() ? entityOf(mw.data.qsos[qso].dxcc, mw.data.qsos[qso].call) : 0;
}

// The names are kept by entity until the country data changes; an entity not in it is named by the call's lookup.
std::string entityName(int dxcc, const std::string &call) {
    static std::map<int, std::string> names;
    static size_t namesFor = 0;
    const adif::CountryTable &countries = ADIFCountries();
    if (namesFor != countries.entities()) {
        names.clear();
        for (const adif::CountryInfo &c : countries.all()) names.emplace(c.dxcc, c.name);
        namesFor = countries.entities();
    }
    if (auto it = names.find(dxcc); dxcc > 0 && it != names.end()) return it->second;
    adif::CountryInfo info;
    return !countries.empty() && countries.lookup(call, &info) ? info.name : "";
}

// A row's text in a column.
static std::string cellText(int kind, const ADIFViewRow &r, const std::string &id) {
    if (id == "distance") return r.km < 0 ? "" : (r.rough ? "\u2248 " : "") + adif::distanceText(r.km, mw.listUnits.selectedSegment == 0);
    if (id == "bearing") {
        if (r.km < 0) return "";
        char deg[16];
        snprintf(deg, sizeof deg, "%.0f°", std::fmod(std::round(r.bearing) + 360, 360));
        return deg;
    }
    if (kind == kListSatellites) {
        if (r.item >= mw.view.satellites.size()) return "";
        const ADIFMapSatellite &s = mw.view.satellites[r.item];
        if (id == "name") return s.name;
        if (id == "now") return satelliteNow(s.catalog);
        if (id == "status") {
            const satellites::Satellite *known = satelliteOf(s.catalog);
            return known ? satellites::stateName(satellites::stateOf(*known)) : "";
        }
        if (id == "height") return adif::distanceText(std::round(s.heightKm / 10) * 10, mw.listUnits.selectedSegment == 0);
        if (id == "next" || id == "highest") {
            const std::vector<adif::sat::Pass> *next = passesOf(s.catalog);
            if (!next || next->empty()) return "";
            return id == "next" ? passClock(next->front()) : std::to_string(std::lround(next->front().maxElevation)) + "\u00B0";
        }
        const satellites::Satellite *data = satelliteOf(s.catalog);
        const adif::sat::Transmitter *t = data ? adif::sat::mainTransmitter(data->transmitters) : nullptr;
        if (!t) return "";
        if (id == "downlink") return adif::sat::mhzText(t->downlinkLow, t->downlinkHigh);
        if (id == "uplink") return adif::sat::mhzText(t->uplinkLow, t->uplinkHigh);
        if (id == "mode") return adif::sat::kindOf(*t) == adif::sat::kLinear ? tr("Linear") : t->mode;
        return "";
    }
    if (kind == kListIssues) {
        if (r.item >= mw.issues.size()) return "";
        const ADIFIssue &is = mw.issues[r.item];
        if (id == "severity") return is.error ? tr("Error") : tr("Warning");
        if (id == "field") return is.field;
        if (id == "problem") return is.message;
        ADIFViewRow q = r;
        q.item = is.qso;
        return cellText(kListRecent, q, id);
    }
    if (kind == kListDxcc) {
        if (r.item >= mw.dxcc.size()) return "";
        const ADIFMapEntity &e = mw.dxcc[r.item];
        auto mark = [](int slot) { return slot == 2 ? std::string("\u25CF") : slot == 1 ? std::string("\u25CB") : std::string(); };
        if (id == "entity") return e.name.empty() ? std::to_string(e.dxcc) : e.name;
        if (id == "dxcc") return std::to_string(e.dxcc);
        if (id == "cont") return entityContinent(e.dxcc);
        if (id == "qsos") return ADIFCount(e.qsos.size());
        if (id.size() > 1 && id[0] == 'b' && id.back() == 'm') return mark(entitySlot(e.dxcc, id.substr(1), 0));
        if (id == "cw" || id == "phone" || id == "data") return mark(entitySlot(e.dxcc, "", id == "cw" ? 0 : id == "phone" ? 1 : 2));
        auto it = mw.shownWorked.entities.find(e.dxcc);
        if (id == "bands") return it == mw.shownWorked.entities.end() ? "" : std::to_string(it->second.bands.size());
        if (id == "confirmedBands") return it == mw.shownWorked.entities.end() ? "" : std::to_string(it->second.confirmedBands.size());
        return "";
    }
    if (qsoList(kind)) {
        if (r.item >= mw.data.qsos.size()) return "";
        const adif::MapQso &q = mw.data.qsos[r.item];
        if (id == "record") return std::to_string(q.record);
        if (id == "call") return q.call;
        if (id == "date") return q.date;
        if (id == "time") return q.time;
        if (id == "band") return q.band;
        if (id == "mode") return q.mode;
        if (id == "grid") return q.grid;
        if (id == "confirmed") return q.confirmed ? tr("yes") : "";
        if (id == "country") return entityName(q.dxcc, q.call);
        if (id == "state") return q.areas.state;
        if (id == "county") return q.areas.county;
        if (id == "cq") return q.areas.cq ? std::to_string(q.areas.cq) : "";
        if (id == "itu") return q.areas.itu ? std::to_string(q.areas.itu) : "";
        if (id == "park") {
            std::string out;
            for (const std::string &p : q.potaHunted) out += (out.empty() ? "" : ", ") + p;
            return out;
        }
        return "";
    }
    if (kind == kListParks) {
        const adif::PotaParks &list = ADIFPotaParks();
        if (r.item >= list.size()) return "";
        const adif::PotaPark &p = list.parks()[r.item];
        if (id == "ref") return p.ref;
        if (id == "name") return p.name;
        if (id == "location") return p.location;
        if (id == "grid") return adif::squareAt(p.lon, p.lat);
        if (id == "worked") {
            ADIFParkWork w = [mw.view parkWork:p.ref];
            std::string out;
            if (!w.hunted.empty()) out = trp("hunted, {n} QSO", "hunted, {n} QSOs", (long long)w.hunted.size());
            if (!w.activated.empty()) out += (out.empty() ? "" : "; ") + trp("activated, {n} QSO", "activated, {n} QSOs",
                                                                             (long long)w.activated.size());
            return out;
        }
        if (id == "outline") {
            const adif::ParkOutline *o = parkoutlines::find(p.ref);
            return o ? o->source + (o->matched ? "*" : "") : "";
        }
        return "";
    }
    const std::vector<ADIFMapSpot> &spots = mw.view.spots;
    if (r.item >= spots.size()) return "";
    const ADIFMapSpot &ms = spots[r.item];
    const adif::Spot &sp = ms.spot;
    if (id == "call") return sp.activator;
    if (id == "khz") {
        char khz[24] = "";  // to 100 Hz: PSKReporter gives Hz
        if (double f = std::atof(sp.khz.c_str()); f > 0) snprintf(khz, sizeof khz, std::fmod(f, 1) == 0 ? "%.0f" : "%.1f", f);
        return khz;
    }
    if (id == "band") return sp.band;
    if (id == "mode") return sp.mode;
    if (id == "watch") return ms.watched.empty() ? "" : "\u2605";
    if (id == "need") {  // your watch list, what it means for the log, its program, whether stations near you hear it
        if (sp.heardMe) return "";
        std::string out = ms.watched.empty() ? "" : tr("Watched");
        auto plus = [&](const std::string &more) { out += (out.empty() ? "" : " + ") + more; };
        switch (ms.status.need) {
            case adif::SpotNeed::NewDxcc: plus(tr("New DXCC")); break;
            case adif::SpotNeed::NewBand: plus(trf("New on {band}", {{"band", sp.band}})); break;
            case adif::SpotNeed::NewMode: plus(tr("New mode")); break;
            case adif::SpotNeed::Worked: plus(tr("Worked, not confirmed")); break;
            case adif::SpotNeed::Confirmed: plus(tr("Confirmed")); break;
            default: break;
        }
        if (ms.status.newPark) plus(trf("new {program} park", {{"program", sp.program}}));
        else if (!sp.program.empty()) plus(sp.program);
        double hlat, hlon;
        if (!mw.home.empty() && adif::gridToLatLon(mw.home, &hlat, &hlon))
            for (const ADIFSpotHeard &by : ms.heard)
                if (adif::greatCircleKm(hlat, hlon, by.lat, by.lon) <= 1500) {
                    plus(tr("heard near you"));
                    break;
                }
        return out;
    }
    if (id == "age") return adif::spotAge(sp.epoch, (long long)time(nullptr));
    if (id == "time") return sp.time;
    if (id == "program") return sp.program;
    if (id == "ref") return sp.reference;
    if (id == "park") return sp.park;
    if (id == "spotter") return sp.hearer ? trf("heard {call}", {{"call", sp.spotter}}) : sp.spotter;
    if (id == "source") return tr(adif::spotSourceName(sp.source));
    if (id == "snr") return adif::spotSnr(sp);
    if (id == "grid") return sp.grid;
    if (id == "country") return ms.status.entity;
    if (id == "comment") return sp.comments;
    return "";
}

// A row's value in a numeric column, for sorting: a spot's age in seconds; a missing distance, bearing or age as 1e12 and a missing
// report as -1e12, so that each sorts last in its usual order.
static double cellNumber(int kind, const ADIFViewRow &r, const std::string &id) {
    if (id == "distance") return r.km < 0 ? 1e12 : r.km;
    if (id == "bearing") return r.km < 0 ? 1e12 : std::fmod(r.bearing + 360, 360);
    if (kind == kListSatellites && r.item < mw.view.satellites.size()) {
        const ADIFMapSatellite &s = mw.view.satellites[r.item];
        if (id == "height") return s.heightKm;
        const std::vector<adif::sat::Pass> *next = passesOf(s.catalog);
        if (!next || next->empty()) return id == "highest" ? -1 : 1e12;
        return id == "highest" ? next->front().maxElevation : next->front().rise;
    }
    if (kind == kListIssues && id == "record" && r.item < mw.issues.size() && mw.issues[r.item].qso < mw.data.qsos.size())
        return mw.data.qsos[mw.issues[r.item].qso].record;
    if (kind == kListDxcc && r.item < mw.dxcc.size()) {
        const ADIFMapEntity &e = mw.dxcc[r.item];
        if (id == "dxcc") return e.dxcc;
        if (id == "qsos") return e.qsos.size();
        if (id.size() > 1 && id[0] == 'b' && id.back() == 'm') return entitySlot(e.dxcc, id.substr(1), 0);
        if (id == "cw" || id == "phone" || id == "data") return entitySlot(e.dxcc, "", id == "cw" ? 0 : id == "phone" ? 1 : 2);
        auto it = mw.shownWorked.entities.find(e.dxcc);
        if (it == mw.shownWorked.entities.end()) return 0;
        if (id == "bands") return it->second.bands.size();
        if (id == "confirmedBands") return it->second.confirmedBands.size();
        return 0;
    }
    if (kind == kListSpots && r.item < mw.view.spots.size()) {
        const adif::Spot &sp = mw.view.spots[r.item].spot;
        if (id == "khz") return std::atof(sp.khz.c_str());
        if (id == "age") return sp.epoch > 0 ? (double)((long long)time(nullptr) - sp.epoch) : 1e12;
        if (id == "snr") return sp.hasSnr ? sp.snr : -1e12;
    }
    if (id == "need" && kind == kListSpots && r.item < mw.view.spots.size()) {  // the most wanted first, those you watch before them
        const ADIFMapSpot &ms = mw.view.spots[r.item];
        return opportunity(ms);
    }
    if (id == "watch" && kind == kListSpots && r.item < mw.view.spots.size()) return mw.view.spots[r.item].watched.empty();
    if (qsoList(kind) && r.item < mw.data.qsos.size()) {
        const adif::MapQso &q = mw.data.qsos[r.item];
        if (id == "record") return q.record;
        if (id == "cq") return q.areas.cq;
        if (id == "itu") return q.areas.itu;
    }
    return 0;
}

// A row's value in a text column, for sorting: its text in lower case; a QSO's date with its time.
static std::string sortText(int kind, const ADIFViewRow &r, const std::string &id) {
    if (kind == kListIssues && id == "date" && r.item < mw.issues.size() && mw.issues[r.item].qso < mw.data.qsos.size())
        return mw.data.qsos[mw.issues[r.item].qso].date8 + mw.data.qsos[mw.issues[r.item].qso].time;
    if (qsoList(kind) && id == "date" && r.item < mw.data.qsos.size())
        return mw.data.qsos[r.item].date8 + mw.data.qsos[r.item].time;
    std::string t = cellText(kind, r, id);
    for (char &c : t) c = (char)tolower((unsigned char)c);
    return t;
}

#pragma mark - Bars of the list

void showListRow(const ADIFMapHit &h);

// The list's bars in the room the list has: narrow, the page size goes first, then Columns (a
// column title's right-click has them), "Nearest to:", the distance; above, Sort (a column's title
// sorts too). The tabs shorten rather than squeeze the map.
void fitListBars() {
    if (!mw.listPanel || !mw.listFooter) return;
    CGFloat room = NSWidth(mw.listPanel.bounds) - 20;
    auto need = [](NSStackView *bar, NSView *skip) {
        CGFloat w = 0;
        NSInteger n = 0;
        for (NSView *v in bar.views)
            if (!v.hidden && v != skip) w += v.fittingSize.width, ++n;
        return w + bar.spacing * std::max<NSInteger>(0, n - 1) + 20;  // and the wider gaps
    };
    NSArray<NSView *> *optional = @[ mw.listPageSize, mw.listColumnsMenu, mw.nearestTo, mw.listWithin ];
    for (NSView *v in optional) v.hidden = NO;
    for (NSView *v in optional)  // a distance chosen stays
        if (need(mw.listFooter, mw.listHint) > room && !(v == mw.listWithin && mw.listWithin.selectedTag > 0)) v.hidden = YES;
    mw.listSortMenu.hidden = NO;
    mw.listSortMenu.hidden = need(mw.listTop, nil) - mw.listSearch.fittingSize.width + 120 > room;  // the search field at its least
}

#pragma mark - Filling the list

// The Satellites tab, the last, is there while their layer shows; the tab chosen before it went gives way to Selected.
void listTabsFollow(int kind) {
    const int tabs = settings::mapSatellites.get() ? kListKinds : kListSatellites;
    if (kind >= tabs) kind = kListSelected;
    if (mw.listKind.segmentCount != tabs) {
        mw.listKind.selectedSegment = std::min<NSInteger>(kind, std::min<NSInteger>(tabs, mw.listKind.segmentCount) - 1);
        mw.listKind.segmentCount = tabs;
    }
    if (mw.listKind.selectedSegment != kind) mw.listKind.selectedSegment = kind;
}

// The satellites' cells in sight again (now, the next pass), the rows, the scrolling and the choice as they are.
void refreshSatelliteCells() {
    if (!mw.listPanel || mw.listPanel.hidden || mw.listKind.selectedSegment != kListSatellites) return;
    const NSRange rows = [mw.listTable rowsInRect:mw.listTable.visibleRect];
    [mw.listTable reloadDataForRowIndexes:[NSIndexSet indexSetWithIndexesInRange:rows]
                            columnIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, (NSUInteger)mw.listTable.numberOfColumns)]];
}

// In turn: the kind's rows, narrowed by the search and the distance, sorted, the page; then the titles, the tabs' counts, the hint
// and Back.
void fillViewList() {
    MAP_INTERVAL("fillViewList");
    mw.listQueued = false;
    if (!mw.listPanel || mw.listPanel.hidden) return;
    listTabsFollow((int)mw.listKind.selectedSegment);
    int kind = (int)std::clamp<NSInteger>(mw.listKind.selectedSegment, 0, kListKinds - 1);
    setListColumns(kind);
    std::string home = mw.home.empty() ? tr("no grid set") : mw.home;
    [mw.listFrom itemAtIndex:0].title = TF(@"Your station ({grid})", @{@"grid" : ADIFString(home)});
    [mw.listFrom itemAtIndex:0].enabled = !mw.home.empty();
    mw.listGrid.hidden = mw.listFrom.indexOfSelectedItem != 2;
    double lat = 0, lon = 0;
    std::string from;
    bool chosenPlace = listFromPlace(&lat, &lon, &from);
    std::vector<ADIFViewRow> rows = kind == kListParks    ? parkRows(lat, lon)
                                    : kind == kListSpots  ? spotRows(lat, lon)
                                    : kind == kListIssues ? issueRows(lat, lon)
                                    : kind == kListDxcc   ? dxccRows(lat, lon)
                                    : kind == kListSatellites ? satelliteRows(lat, lon)
                                                              : qsoRows(kind, lat, lon);
    // Narrowed by the search (a call, reference, name... in any column shown, or the list's own
    // key columns) and the distance limit (in the units chosen).
    bool miles = mw.listUnits.selectedSegment == 0;
    for (NSMenuItem *item in mw.listWithin.itemArray)
        if (item.tag > 0) item.title = TF(miles ? @"Within {n} mi" : @"Within {n} km", @{@"n" : @(item.tag)});
    double limitKm = mw.listWithin.selectedTag * (miles ? 1.609344 : 1.0);
    std::string query = ADIFStd([[mw.listSearch.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] lowercaseString]);
    size_t found = rows.size();
    if (limitKm > 0 || !query.empty()) {
        std::set<std::string> searched = {"call", "ref", "name", "park", "country", "grid"};
        for (const auto &c : shownColumns(kind)) searched.insert(c.first);
        std::vector<ADIFViewRow> kept;
        for (const ADIFViewRow &r : rows) {
            if (limitKm > 0 && (r.km < 0 || r.km > limitKm)) continue;
            bool match = query.empty();
            for (const std::string &id : searched) {
                if (match) break;
                if (!listColumn(kind, id)) continue;
                std::string t = cellText(kind, r, id);
                for (char &c : t) c = (char)tolower((unsigned char)c);
                match = t.find(query) != std::string::npos;
            }
            if (match) kept.push_back(r);
        }
        rows.swap(kept);
    }
    // Sorted by the column chosen (its values worked out once), ties in the order they came.
    std::pair<std::string, bool> sort = listSort(kind);
    const std::string sortId = sort.first;
    const bool ascending = sort.second;
    const ListColumn *sortCol = listColumn(kind, sortId);
    std::vector<size_t> order(rows.size());
    for (size_t i = 0; i < order.size(); ++i) order[i] = i;
    if (sortCol && sortCol->number) {
        std::vector<double> keys(rows.size());
        for (size_t i = 0; i < rows.size(); ++i) keys[i] = cellNumber(kind, rows[i], sortId);
        std::stable_sort(order.begin(), order.end(), [&](size_t a, size_t b) { return ascending ? keys[a] < keys[b] : keys[a] > keys[b]; });
    } else if (sortCol) {
        std::vector<std::string> keys(rows.size());
        for (size_t i = 0; i < rows.size(); ++i) keys[i] = sortText(kind, rows[i], sortId);
        std::stable_sort(order.begin(), order.end(), [&](size_t a, size_t b) {
            if (keys[a].empty() != keys[b].empty()) return keys[b].empty();  // the empty ones last, either way
            return ascending ? ADIFNaturalCompare(keys[a], keys[b]) < 0 : ADIFNaturalCompare(keys[a], keys[b]) > 0;
        });
    }
    // The page.
    size_t pageSize = (size_t)std::max<NSInteger>(10, mw.listPageSize.selectedTag);
    size_t pages = std::max<size_t>(1, (rows.size() + pageSize - 1) / pageSize);
    if (mw.pageToChosen) {
        const ADIFMapHit &h = mw.view.selectedHit;
        for (size_t i = 0; i < order.size(); ++i)
            if (rows[order[i]].hit.kind == h.kind && rows[order[i]].hit.index == h.index) mw.listPage[kind] = i / pageSize;
        mw.pageToChosen = false;
    }
    size_t page = std::min(mw.listPage[kind], pages - 1);
    mw.listPage[kind] = page;
    std::vector<ADIFViewRow> shown;
    for (size_t i = page * pageSize; i < rows.size() && i < (page + 1) * pageSize; ++i) shown.push_back(rows[order[i]]);
    mw.listRows.rows = shown;
    fillSortMenu(kind);
    mw.listRows.quiet = YES;
    [mw.listTable reloadData];
    showListRow(mw.view.selectedHit);
    mw.listRows.quiet = NO;
    mw.listPageLabel.stringValue = rows.empty() ? T(@"none")
                                                : TF(@"Showing {from}–{to} of {total}", @{@"from" : @(page * pageSize + 1),
                                                                                          @"to" : @(page * pageSize + shown.size()),
                                                                                          @"total" : @(rows.size())});
    mw.listPrev.enabled = page > 0;
    mw.listNext.enabled = page + 1 < pages;
    NSDictionary *counts = @{@"n" : @(rows.size())};
    switch (kind) {
        case kListSelected: mw.listTitle.stringValue = TF(@"Selected ({n})", counts); break;
        case kListContacts: mw.listTitle.stringValue = TF(@"Contacts in View ({n})", counts); break;
        case kListParks: mw.listTitle.stringValue = TF(@"Parks in View ({n})", counts); break;
        case kListRecent: mw.listTitle.stringValue = TF(@"Recent QSOs ({n})", counts); break;
        case kListIssues: mw.listTitle.stringValue = TF(@"Log Issues ({n})", counts); break;
        case kListDxcc: mw.listTitle.stringValue = TF(@"DXCC Progress ({n})", counts); break;
        case kListSatellites: mw.listTitle.stringValue = TF(@"Satellites ({n})", counts); break;
        default: mw.listTitle.stringValue = TF(@"Spots in View ({n})", counts); break;
    }
    // Each tab says how many it has: the QSOs chosen, the contacts, parks and spots in view, the log.
    size_t tabCounts[kListKinds] = {mw.listed.size(), 0, 0, mw.view.spots.size(), mw.data.qsos.size(), mw.issues.size(), mw.dxcc.size(),
                                    mw.view.satellites.size()};
    tabCounts[kListContacts] = kind == kListContacts ? found : qsoRows(kListContacts, lat, lon).size();
    tabCounts[kListParks] = kind == kListParks ? found : parkRows(lat, lon).size();
    NSString *const tabTitles[kListKinds] = {N(@"Selected ({n})"), N(@"Contacts ({n})"), N(@"Parks ({n})"), N(@"Spots ({n})"),
                                             N(@"Recent ({n})"),   N(@"Issues ({n})"),   N(@"DXCC ({n})"),
                                             N(@"Satellites ({n})")};
    for (int k = 0; k < (int)mw.listKind.segmentCount; ++k) {
        NSString *label = TF(tabTitles[k], @{@"n" : @(tabCounts[k])});
        [mw.listKind setLabel:label forSegment:k];
        [mw.listKind setToolTip:label forSegment:k];  // whole, when the tabs are shortened
    }
    const ADIFMapLook &st = mw.view.look;
    std::string hint;
    if (kind == kListRecent)
        hint = tr("The log's QSOs (as the filters keep them), the newest first. Click one to find it on the map; double-click to go "
                  "to it in the log.");
    else if (kind == kListIssues)
        hint = rows.empty() ? tr("No errors or warnings from Check Log in the QSOs shown.")
                            : tr("Check Log's errors and warnings in the QSOs shown. Click one to find its QSO on the map; double-click to go to the "
                                 "problem in the log.");
    else if (kind == kListDxcc)
        hint = tr("The DXCC entities worked: \u25CF confirmed, \u25CB worked, on each band and in each mode (CW, phone, data). Click one to show it "
                  "on the map.");
    else if (kind == kListSatellites)
        hint = mw.view.satellites.empty()
                   ? (mw.view.satellitesFiltered ? tr("No satellite now that the filter keeps.") : satellites::status())
               : mw.home.empty() ? tr("No grid for your station (Settings, Your Station): no passes without it.")
                                 : trf("Passes over {grid}, in UTC. Click a satellite to choose it on the map.", {{"grid", mw.home}});
    else if (kind == kListSelected)
        hint = rows.empty() ? tr("Click a square, contact, park or area on the map for its QSOs.")
                            : tr("The QSOs of what you clicked on the map. Double-click one to go to it in the log.");
    else if (kind == kListParks && !ADIFPotaParks().size()) hint = tr("Download POTA's park list first: Settings, Reference Data, POTA parks.");
    else if (kind == kListParks && !st[kLayerPota].show && !st[kLayerPota].overlay)
        hint = tr("Tick the POTA layer's Show (the parks you worked) or Overlay (the others) to list its parks.");
    else if (kind == kListSpots && !st[kLayerSpots].show) hint = tr("Tick the Spots layer's Show to list the stations spotted.");
    else if (rows.empty())
        hint = kind == kListParks    ? (st[kLayerPota].overlay ? trf("No POTA parks in view (POTA parks in: {places}).",
                                                                     {{"places", parkPlacesName(parkPlaces())}})
                                                               : tr("No parks you worked in view; tick POTA's Overlay for the others."))
               : kind == kListContacts ? tr("No QSOs with a grid or a place in view.")
                                       : tr("No spots in view.");
    else if (!chosenPlace && mw.listFrom.indexOfSelectedItem != 1)
        hint = mw.listFrom.indexOfSelectedItem == 2 ? trf("Not a grid square; from the map's centre ({grid}).", {{"grid", from}})
                                                    : trf("No grid for your station (Settings, Your Station); from the map's centre ({grid}).",
                                                          {{"grid", from}});
    else hint = trf("Distances from {grid}. Click a row to choose it on the map; double-click to zoom to it. Click a column's title to sort by it.",
                    {{"grid", from}});
    if (rows.size() < found)  // the search or the distance limit left some out: say how many
        hint = trp("{n} of {total} matches the search and distance.", "{n} of {total} match the search and distance.", (long long)rows.size(),
                   {{"total", std::to_string(found)}}) +
               " " + hint;
    mw.listHint.stringValue = ADIFString(hint);
    mw.listHint.toolTip = mw.listHint.stringValue;
    // A click on the map switched the list to Selected: back to what it listed.
    static NSString *const kTabNames[kListKinds] = {N(@"Selected"), N(@"Contacts"), N(@"Parks"), N(@"Spots"), N(@"Recent"), N(@"Issues"), N(@"DXCC"),
                                                      N(@"Satellites")};
    bool back = kind == kListSelected && mw.listBackKind > 0 && mw.listBackKind < kListKinds;
    mw.listBack.hidden = !back;
    if (back) mw.listBack.title = TF(@"\u2190 Back to {list}", @{@"list" : T(kTabNames[mw.listBackKind])});
    fitListBars();
}

// A sixth of a second after the view changed; while a gesture is under way (a drag, a pinch...), once it ends.
void queueViewList() {
    ADIF_ASSERT_MAIN("the Map's list queued (its flag, listQueued, is the main thread's)");
    if (mw.listQueued || !mw.listPanel || mw.listPanel.hidden) return;
    if (mw.view.gesturing) {
        mw.listAfterGesture = true;
        return;
    }
    mw.listQueued = true;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(NSEC_PER_SEC / 6)), dispatch_get_main_queue(), ^{
        if (mw.view.gesturing) {  // a gesture began since: after it
            mw.listQueued = false;
            mw.listAfterGesture = true;
            return;
        }
        fillViewList();
    });
}

#pragma mark - Showing a kind or a row

void showListKind(int kind) {
    if (!mw.listKind) return;
    listTabsFollow(kind);
    settings::mapListKind.set(kind);
    fillViewList();
}

// mw.markedFor keeps what was chosen on the map, so the mark goes once something else is chosen (selected, SelectedPanel.mm).
void showDxccRow(int dxcc) {
    if (mw.listPanel.hidden) showPane(1, true);
    mw.markedDxcc = dxcc, mw.markedFor = mw.view.selectedHit;
    showListKind(kListDxcc);  // its row marked as the list is filled (showListRow)
}

// Opened here, it stays open next time (mapBandsClosed), as its own toggle keeps it.
void revealBands() {
    if (!mw.bandSection || mw.bandSection.hidden) return;
    if (mw.bandBody.hidden) {
        mw.bandBody.hidden = NO;
        settings::mapBandsClosed.set(false);
        for (NSView *v in mw.bandSection.subviews)
            for (NSView *b in v.subviews)
                if ([b.identifier isEqualToString:@"map.bands.toggle"]) ((NSButton *)b).state = NSControlStateValueOn;
    }
    [mw.selectedPanel layoutSubtreeIfNeeded];
    [mw.bandSection scrollRectToVisible:mw.bandSection.bounds];
}

// Its first row on the page; in DXCC, else the entity a reason's arrow marked; else no row (Selected keeps the one it has). The
// table stays quiet meanwhile, so the map isn't told back.
void showListRow(const ADIFMapHit &h) {
    if (!mw.listTable) return;
    BOOL was = mw.listRows.quiet;
    mw.listRows.quiet = YES;
    NSInteger at = -1;
    for (size_t i = 0; i < mw.listRows.rows.size() && at < 0; ++i)
        if (mw.listRows.rows[i].hit.kind == h.kind && mw.listRows.rows[i].hit.index == h.index && h.kind != ADIFMapHit::None) at = (NSInteger)i;
    if (at < 0 && mw.listKind.selectedSegment == kListDxcc && mw.markedDxcc)  // a reason's arrow marked this entity
        for (size_t i = 0; i < mw.listRows.rows.size() && at < 0; ++i)
            if (size_t item = mw.listRows.rows[i].item; item < mw.dxcc.size() && mw.dxcc[item].dxcc == mw.markedDxcc) at = (NSInteger)i;
    if (at >= 0) {
        [mw.listTable selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)at] byExtendingSelection:NO];
        [mw.listTable scrollRowToVisible:at];
    } else if (mw.listKind.selectedSegment != kListSelected) {
        [mw.listTable deselectAll:nil];
    }
    mw.listRows.quiet = was;
}

void useSelectedSpot();
void centerChosen();
static void zoomToRow(const ADIFViewRow &r);

// A row's own menu (right-click): for a spot New QSO; for a QSO View QSO; for a problem Go to Problem and View QSO; Center and Zoom
// to It for what the map can choose; Watch or Stop Watching.
static void fillRowMenu(NSMenu *menu) {
    [menu removeAllItems];
    // The row clicked, else the one chosen.
    NSInteger row = mw.listTable.clickedRow >= 0 ? mw.listTable.clickedRow : mw.listTable.selectedRow;
    if (row < 0 || (size_t)row >= mw.listRows.rows.size()) return;
    ADIFViewRow r = mw.listRows.rows[(size_t)row];
    int kind = (int)mw.listKind.selectedSegment;
    auto add = [&](NSString *title, void (^action)(void)) {
        NSMenuItem *item = [menu addItemWithTitle:T(title) action:nil keyEquivalent:@""];
        ADIFBlockMenuItem(item, action);
    };
    auto choose = [](const ADIFViewRow &x) {
        mw.choosingFromList = true;
        [mw.view selectHit:x.hit];
        mw.choosingFromList = false;
    };
    if (kind == kListSpots && r.hit.kind == ADIFMapHit::Spot)
        add(@"New QSO", ^{
            choose(r);
            useSelectedSpot();
        });
    if (qsoList(kind) && r.item < mw.data.qsos.size()) add(@"View QSO", ^{ goToQso(r.item); });
    if (kind == kListIssues && r.item < mw.issues.size()) {
        add(@"Go to Problem", ^{ goToIssue(r.item); });
        size_t qso = mw.issues[r.item].qso;
        add(@"View QSO", ^{ goToQso(qso); });
    }
    if (r.hit.kind != ADIFMapHit::None) {
        add(@"Center", ^{
            choose(r);
            centerChosen();
        });
        add(@"Zoom to It", ^{ zoomToRow(r); });
    }
    if (std::string token = watchTokenFor(r.hit); !token.empty()) {
        NSMenuItem *item = [menu addItemWithTitle:ADIFString(onWatchList(token) ? trf("Stop Watching {what}", {{"what", token}})
                                                                                 : trf("Watch {what}", {{"what", token}}))
                                           action:nil
                                    keyEquivalent:@""];
        ADIFBlockMenuItem(item, ^{ toggleWatch(token); });
    }
}

// Zoom to It, and a double-click on a row that is neither a QSO in Selected or Recent nor a problem: the map filled with it (a
// park's outline where downloaded, a square, else a little round it), chosen.
static void zoomToRow(const ADIFViewRow &r) {
    double w, s, e, n;
    const adif::PotaParks &list = ADIFPotaParks();
    const adif::ParkOutline *o =
        r.hit.kind == ADIFMapHit::Pota && r.hit.index < list.size() ? parkoutlines::find(list.parks()[r.hit.index].ref) : nullptr;
    // A 4-character grid's square, whole.
    bool square = !o && r.hit.kind == ADIFMapHit::Square && r.span > 0.5 && adif::squareBounds(r.hit.square, &w, &s, &e, &n);
    if (o) w = o->west, s = o->south, e = o->east, n = o->north;
    else if (!square) w = r.lon - r.span, e = r.lon + r.span, s = r.lat - r.span * 0.67, n = r.lat + r.span * 0.67;
    [mw.view showPlaceWest:w south:s east:e north:n];
    mw.choosingFromList = true;
    [mw.view selectHit:r.hit];
    mw.choosingFromList = false;
}

// Double-click: a QSO in Selected or Recent goes to its record, a problem to its place in the log; anything else is zoomed to.
static void openRow(const ADIFViewRow &r) {
    if (mw.listKind.selectedSegment == kListSelected || mw.listKind.selectedSegment == kListRecent) return goToQso(r.item);
    if (mw.listKind.selectedSegment == kListIssues) return goToIssue(r.item);
    zoomToRow(r);
}

#pragma mark - The list, made with the window

NSView *makeList() {
    mw.listPanel = [[NSView alloc] initWithFrame:NSZeroRect];
    mw.listPanel.identifier = @"map.list";
    mw.listKind = [NSSegmentedControl segmentedControlWithLabels:@[ T(@"Selected"), T(@"Contacts"), T(@"Parks"), T(@"Spots"),
                                                                    T(@"Recent"), T(@"Issues"), T(@"DXCC") ]
                                                     trackingMode:NSSegmentSwitchTrackingSelectOne
                                                           target:nil
                                                           action:nil];
    listTabsFollow(settings::mapListKind.get());
    mw.listKind.toolTip = T(@"What the list shows: the QSOs of what you clicked on the map; the contacts (QSOs with a grid or a place), the POTA "
                            @"parks or the spots in view; the log's QSOs, the newest first; Check Log's problems in them; or the DXCC "
                            @"entities worked, by band and mode");
    mw.listKind.identifier = @"map.list.kind";
    ADIFOnAction(mw.listKind, ^{
        mw.markedDxcc = 0;
        mw.listBackKind = -1;
        settings::mapListKind.set(mw.listKind.selectedSegment);
        fillViewList();
    });
    mw.listTitle = ADIFLabel(@"Parks in View");
    mw.listTitle.font = [NSFont boldSystemFontOfSize:NSFont.systemFontSize];
    mw.listTitle.lineBreakMode = NSLineBreakByTruncatingTail;
    mw.listTitle.identifier = @"map.list.title";
    mw.listTitle.hidden = YES;  // the tabs say what they list, and how many
    [mw.listTitle setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    mw.listUnits = [NSSegmentedControl segmentedControlWithLabels:@[ @"mi", @"km" ] trackingMode:NSSegmentSwitchTrackingSelectOne target:nil
                                                           action:nil];
    mw.listUnits.controlSize = NSControlSizeSmall;
    mw.listUnits.selectedSegment = settings::mapListUnits.get() == "mi" ? 0 : 1;
    mw.listUnits.toolTip = T(@"Distances in miles or kilometres");
    mw.listUnits.identifier = @"map.list.units";
    ADIFOnAction(mw.listUnits, ^{
        settings::mapListUnits.set(mw.listUnits.selectedSegment == 0 ? "mi" : "km");
        mw.view.scaleInMiles = mw.listUnits.selectedSegment == 0;  // the map's distance scale too (it marks what shows it)
        fillViewList();
    });
    mw.listFrom = ADIFPopup(@[ @"Your station", @"Map centre", @"Grid square:" ]);
    mw.listFrom.controlSize = NSControlSizeSmall;
    mw.listFrom.font = theme::small();
    mw.listFrom.autoenablesItems = NO;
    [mw.listFrom selectItemAtIndex:settings::mapListFrom.get()];
    mw.listFrom.toolTip = T(@"Where the distances and bearings are from, and so what comes first: your station's grid (Settings, Your "
                            @"Station), the middle of the map, or a grid square you type");
    mw.listFrom.identifier = @"map.list.from";
    mw.listGrid = [NSTextField textFieldWithString:ADIFString(settings::mapListGrid.get())];
    mw.listGrid.placeholderString = @"EN50";
    mw.listGrid.toolTip = T(@"A grid square of 4, 6 or 8 characters");
    mw.listGrid.identifier = @"map.list.grid";
    ((NSTextFieldCell *)mw.listGrid.cell).sendsActionOnEndEditing = YES;
    [mw.listGrid.widthAnchor constraintEqualToConstant:76].active = YES;
    ADIFOnAction(mw.listFrom, ^{
        settings::mapListFrom.set(mw.listFrom.indexOfSelectedItem);
        fillViewList();
        if (mw.listFrom.indexOfSelectedItem == 2 && !mw.listGrid.stringValue.length) makeFirstResponder(mw.listGrid);
    });
    ADIFOnAction(mw.listGrid, ^{
        mw.listGrid.stringValue = [mw.listGrid.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        settings::mapListGrid.set(ADIFStd(mw.listGrid.stringValue));
        fillViewList();
    });
    mw.listRows = [[ADIFViewList alloc] init];
    mw.listRows.onChoose = ^(const ADIFViewRow &r) {
        if (r.hit.kind == ADIFMapHit::None) return;  // a QSO chosen: double-click goes to it
        mw.choosingFromList = true;
        [mw.view selectHit:r.hit];
        mw.choosingFromList = false;
    };
    mw.listRows.text = ^NSString *(const ADIFViewRow &r, const std::string &column) {
        int kind = (int)mw.listKind.selectedSegment;
        std::string text = cellText(kind, r, column);
        if (column == "country" || column == "entity") text = flagged(cellDxcc(kind, r), text);  // shown, not sorted or searched by
        return ADIFString(text);
    };
    mw.listRows.onSort = ^{
        NSSortDescriptor *d = mw.listTable.sortDescriptors.firstObject;
        if (!d) return;
        int kind = (int)mw.listKind.selectedSegment;
        settings::mapListSort.setText(std::to_string(kind), std::string(d.ascending ? "" : "-") + ADIFStd(d.key));
        mw.listPage[kind] = 0;
        fillViewList();
    };
    mw.listRows.onColumnsChanged = ^{ saveListColumns(); };
    mw.listRows.onOpen = ^(const ADIFViewRow &r) { openRow(r); };
    mw.listTable = [[NSTableView alloc] initWithFrame:NSZeroRect];
    mw.listTable.columnAutoresizingStyle = NSTableViewNoColumnAutoresizing;  // each column as wide as it was left; scroll for more
    mw.listTable.style = NSTableViewStylePlain;
    mw.listTable.allowsColumnReordering = YES;
    mw.listTable.headerView.menu = [[NSMenu alloc] init];  // right-click a title: which columns show
    mw.listTable.headerView.menu.delegate = mw.listRows;
    mw.listTable.intercellSpacing = NSMakeSize(4, 2);
    mw.listTable.dataSource = mw.listRows;
    mw.listTable.delegate = mw.listRows;
    mw.listTable.target = mw.listRows;
    mw.listTable.doubleAction = @selector(opened:);
    mw.listTable.usesAlternatingRowBackgroundColors = YES;
    mw.listTable.allowsEmptySelection = YES;
    mw.listTable.identifier = @"map.list.table";
    mw.listTable.accessibilityLabel = T(@"List");
    NSScrollView *listScroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    listScroll.documentView = mw.listTable;
    listScroll.hasVerticalScroller = YES;
    listScroll.hasHorizontalScroller = YES;
    listScroll.autohidesScrollers = YES;
    listScroll.borderType = NSBezelBorder;
    mw.listHint = [NSTextField labelWithString:@""];  // one line in the list's footer; all of it as its tooltip
    mw.listHint.font = theme::small();
    mw.listHint.textColor = theme::faint();
    mw.listHint.lineBreakMode = NSLineBreakByTruncatingTail;
    [mw.listHint setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow - 1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    mw.listHint.identifier = @"map.list.hint";
    // The list's footer: the page (with the previous and next), how many a page, the columns.
    mw.listPrev = smallButton(@"", @"The previous page", ^{
        int kind = (int)mw.listKind.selectedSegment;
        if (mw.listPage[kind] > 0) --mw.listPage[kind];
        fillViewList();
    });
    mw.listPrev.image = [NSImage imageWithSystemSymbolName:@"chevron.left" accessibilityDescription:T(@"Previous Page")];
    mw.listPrev.imagePosition = NSImageOnly;
    mw.listPrev.identifier = @"map.list.prev";
    mw.listNext = smallButton(@"", @"The next page", ^{
        ++mw.listPage[mw.listKind.selectedSegment];
        fillViewList();
    });
    mw.listNext.image = [NSImage imageWithSystemSymbolName:@"chevron.right" accessibilityDescription:T(@"Next Page")];
    mw.listNext.imagePosition = NSImageOnly;
    mw.listNext.identifier = @"map.list.next";
    mw.listPageLabel = ADIFLabel(@"");
    mw.listPageLabel.font = theme::digits(NSFont.smallSystemFontSize, NSFontWeightRegular);
    mw.listPageLabel.identifier = @"map.list.page";
    mw.listPageSize = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    for (int n : {25, 50, 100, 250, 500}) [mw.listPageSize.menu addItemWithTitle:TF(@"{n} a page", @{@"n" : @(n)})
                                                                          action:nil keyEquivalent:@""].tag = n;
    if (![mw.listPageSize selectItemWithTag:settings::mapListPageSize.get()]) [mw.listPageSize selectItemWithTag:50];
    mw.listPageSize.controlSize = NSControlSizeSmall;
    mw.listPageSize.toolTip = T(@"How many rows a page shows");
    mw.listPageSize.identifier = @"map.list.pagesize";
    ADIFOnAction(mw.listPageSize, ^{
        settings::mapListPageSize.set(mw.listPageSize.selectedTag);
        for (size_t &page : mw.listPage) page = 0;
        fillViewList();
    });
    mw.listColumnsMenu = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES];
    [mw.listColumnsMenu addItemWithTitle:T(@"Columns")];
    mw.listColumnsMenu.controlSize = NSControlSizeSmall;
    mw.listColumnsMenu.toolTip = T(@"Which columns show (also: right-click a column's title); drag a title to move its column, its edge to size it");
    mw.listColumnsMenu.identifier = @"map.list.columns";
    mw.listColumnsMenu.menu.delegate = mw.listRows;
    {
        // Both menus fill themselves as they open: the Columns button's under its own title.
        NSMenu *columnsMenu = mw.listColumnsMenu.menu;
        mw.listRowMenu = [[NSMenu alloc] init];
        mw.listRowMenu.delegate = mw.listRows;
        mw.listTable.menu = mw.listRowMenu;
        mw.listRows.fillMenu = ^(NSMenu *menu) {
            if (menu == mw.listRowMenu) fillRowMenu(menu);
            else if (menu == mw.bellMenu) fillBellMenu(menu);
            else if (menu == mw.homeMenu) fillHomeMenu(menu);
            else if (menu == mw.findMenu) fillFindMenu(menu);
            else if (menu == mw.viewsMenu) fillViewsMenu(menu);
            else if ([menu.title hasPrefix:@"layer:"]) fillLayerMenu(menu);
            else fillColumnsMenu(menu, menu == columnsMenu);
        };
    }
    mw.listSearch = [[NSSearchField alloc] initWithFrame:NSZeroRect];
    mw.listSearch.placeholderString = T(@"Search: a call, reference, name…");
    mw.listSearch.toolTip = T(@"Keep the rows with this in any column shown (or in the call, reference, name, park, country or grid)");
    mw.listSearch.identifier = @"map.list.search";
    mw.listSearch.controlSize = NSControlSizeSmall;
    mw.listSearch.font = theme::small();
    [mw.listSearch setContentHuggingPriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    ADIFOnAction(mw.listSearch, ^{
        mw.listPage[mw.listKind.selectedSegment] = 0;
        fillViewList();
    });
    mw.listWithin = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [mw.listWithin addItemWithTitle:T(@"Any distance")];
    for (int n : {10, 25, 50, 100, 250, 500, 1000}) [mw.listWithin.menu addItemWithTitle:@"" action:nil keyEquivalent:@""].tag = n;
    if (![mw.listWithin selectItemWithTag:settings::mapListWithin.get()]) [mw.listWithin selectItemAtIndex:0];
    mw.listWithin.controlSize = NSControlSizeSmall;
    mw.listWithin.font = theme::small();
    mw.listWithin.toolTip = T(@"Keep the rows within this distance of where the list measures from (Nearest to)");
    mw.listWithin.identifier = @"map.list.within";
    for (NSMenuItem *item in mw.listWithin.itemArray)  // titled now; again by the list, as the units change
        if (item.tag > 0) item.title = TF(settings::mapListUnits.get() == "mi" ? @"Within {n} mi" : @"Within {n} km", @{@"n" : @(item.tag)});
    ADIFOnAction(mw.listWithin, ^{
        settings::mapListWithin.set(mw.listWithin.selectedTag);
        for (size_t &page : mw.listPage) page = 0;
        fillViewList();
    });
    // Across its top: what it lists and its title, then the search and the distance; under the
    // table: the pages, where it measures from, the hint, how many a page and the columns.
    NSStackView *listTop = [[NSStackView alloc] initWithFrame:NSZeroRect];
    listTop.spacing = 8;
    listTop.identifier = @"map.list.top";
    for (NSView *v in @[ mw.listKind, mw.listTitle ]) [listTop addView:v inGravity:NSStackViewGravityLeading];
    mw.listSortMenu = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    mw.listSortMenu.controlSize = NSControlSizeSmall;
    mw.listSortMenu.font = theme::small();
    mw.listSortMenu.toolTip = T(@"How the list is sorted (click a column's title to sort by it)");
    mw.listSortMenu.identifier = @"map.list.sort";
    ADIFOnAction(mw.listSortMenu, ^{
        int kind = (int)mw.listKind.selectedSegment;
        NSInteger i = mw.listSortMenu.indexOfSelectedItem;
        const std::vector<SortChoice> &choices = sortChoices(kind);
        if (i < 0 || (size_t)i >= choices.size()) return;
        settings::mapListSort.setText(std::to_string(kind), std::string(choices[(size_t)i].ascending ? "" : "-") + choices[(size_t)i].id);
        mw.listRows.building = YES;  // the column titles show it too; not a click on one
        mw.listTable.sortDescriptors = @[ [NSSortDescriptor sortDescriptorWithKey:ADIFString(choices[(size_t)i].id)
                                                                        ascending:choices[(size_t)i].ascending] ];
        mw.listRows.building = NO;
        mw.listPage[kind] = 0;
        fillViewList();
    });
    [mw.listSortMenu setContentCompressionResistancePriority:NSLayoutPriorityDefaultHigh + 1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    for (NSView *v in @[ mw.listSortMenu, mw.listSearch ]) [listTop addView:v inGravity:NSStackViewGravityTrailing];
    mw.listTop = listTop;
    listTop.detachesHiddenViews = YES;
    mw.listBack = [NSButton buttonWithTitle:@"" target:nil action:nil];
    mw.listBack.bordered = NO;
    mw.listBack.font = theme::small();
    mw.listBack.contentTintColor = NSColor.linkColor;
    mw.listBack.toolTip = T(@"A click on the map showed its QSOs here; back to what the list showed");
    mw.listBack.identifier = @"map.list.back";
    mw.listBack.hidden = YES;
    ADIFOnAction(mw.listBack, ^{
        int kind = mw.listBackKind;
        mw.listBackKind = -1;
        if (kind > 0 && kind < kListKinds) showListKind(kind);
    });
    [listTop insertView:mw.listBack atIndex:1 inGravity:NSStackViewGravityLeading];
    mw.listKind.controlSize = NSControlSizeSmall;
    mw.listKind.font = theme::small();
    [mw.listKind setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSLayoutConstraint *searchWidth = [mw.listSearch.widthAnchor constraintEqualToConstant:220];
    searchWidth.priority = NSLayoutPriorityDefaultLow - 1;  // the tabs whole first
    searchWidth.active = YES;
    [mw.listSearch.widthAnchor constraintGreaterThanOrEqualToConstant:120].active = YES;
    [mw.listWithin setContentCompressionResistancePriority:NSLayoutPriorityDefaultHigh + 1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSStackView *listFooter = [[NSStackView alloc] initWithFrame:NSZeroRect];
    listFooter.spacing = 6;
    listFooter.identifier = @"map.list.footer";
    NSTextField *nearestTo = ADIFLabel(@"Nearest to:");
    nearestTo.font = theme::small();
    for (NSView *v in @[ mw.listPrev, mw.listPageLabel, mw.listNext, nearestTo, mw.listFrom, mw.listGrid, mw.listUnits, mw.listWithin, mw.listHint ])
        [listFooter addView:v inGravity:NSStackViewGravityLeading];  // how far: beside where from and the units
    [listFooter setCustomSpacing:14 afterView:mw.listNext];
    // In a narrow window "Nearest to" gives way before the page size and the columns.
    [mw.listFrom setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    for (NSView *v in @[ mw.listPageSize, mw.listColumnsMenu ])
        [v setContentCompressionResistancePriority:NSLayoutPriorityDefaultHigh + 1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    [listFooter setCustomSpacing:14 afterView:mw.listUnits];
    for (NSView *v in @[ mw.listPageSize, mw.listColumnsMenu ]) [listFooter addView:v inGravity:NSStackViewGravityTrailing];
    mw.listFooter = listFooter;
    mw.nearestTo = nearestTo;
    listFooter.detachesHiddenViews = YES;
    for (NSView *v in @[ listTop, listScroll, listFooter ]) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [mw.listPanel addSubview:v];
    }
    [NSLayoutConstraint activateConstraints:@[
        [listTop.topAnchor constraintEqualToAnchor:mw.listPanel.topAnchor constant:8],
        [listTop.leadingAnchor constraintEqualToAnchor:mw.listPanel.leadingAnchor constant:10],
        [listTop.trailingAnchor constraintEqualToAnchor:mw.listPanel.trailingAnchor constant:-10],
        [listScroll.topAnchor constraintEqualToAnchor:listTop.bottomAnchor constant:6],
        [listScroll.leadingAnchor constraintEqualToAnchor:mw.listPanel.leadingAnchor constant:10],
        [listScroll.trailingAnchor constraintEqualToAnchor:mw.listPanel.trailingAnchor constant:-10],
        [listFooter.topAnchor constraintEqualToAnchor:listScroll.bottomAnchor constant:6],
        [listFooter.leadingAnchor constraintEqualToAnchor:mw.listPanel.leadingAnchor constant:10],
        [listFooter.trailingAnchor constraintEqualToAnchor:mw.listPanel.trailingAnchor constant:-10],
        [listFooter.bottomAnchor constraintEqualToAnchor:mw.listPanel.bottomAnchor constant:-6],
    ]];
    return mw.listPanel;
}

}  // namespace map
