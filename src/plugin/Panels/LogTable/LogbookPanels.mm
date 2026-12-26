// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Logbook's panels (LogTableInternal.h): Details, Map, Summary and Awards, one above another in a column at the table's right
// (the pane's sideView), each shown by its toolbar button, all following the rows shown (the search and the filter bar) and the
// rows chosen. In the Logbook view and the table's own window; in a frame of Operating or Activation, which have QSO Details and
// the Static Map of their own, the column hides.
//
// Settings:    tablePanels, tableSideWidth.
// Identifiers: table.panels (the column), table.panel.{details,map,summary,awards} and their .title; table.fields, table.field.<field>
//              (lower case), table.fields.add and its popover's table.fields.add.*; table.map; table.summary.<row>; table.awards.<row>.
#import "Panels/LogTable/LogTableInternal.h"
#import "Foundation/L10n.h"
#import "Foundation/Observe.h"
#import "Foundation/SettingChanged.h"
#import "Foundation/Strings.h"
#import "Services/ChosenQso.h"
#import "Services/Country.h"
#import "UI/Controls.h"
#import "UI/Presenting.h"
#import "UI/QsoDetailsView.h"
#import "UI/RecordsTable.h"
#import "UI/Theme.h"
#import "Windowing/Console.h"
#include "adif_geo.h"
#include "adif_logcounts.h"
#include "adif_settings.h"
#include "adif_spec.h"

#include <algorithm>
#include <cmath>
#include <functional>
#include <map>
#include <set>

using namespace adifhost;
using namespace logtable::internal;
namespace lc = adif::logcounts;
namespace lf = adif::logfilter;

namespace {

NSString *const kNames[kPanelKinds] = {@"details", @"map", @"summary", @"awards"};
const char *const kTitles[kPanelKinds] = {N_("Details"), N_("Map"), N_("Summary"), N_("Awards")};

struct Dot {
    double lat = 0, lon = 0;
    bool confirmed = false;
};

}  // namespace

// The Map panel: the land, and a dot for each QSO placed (the chosen ones, else every one shown), confirmed solid and the rest
// hollow, as the Static Map's Log History draws them; fitted round them, the whole world when they spread wide. VoiceOver reads its
// caption.
@interface ADIFLogbookMap : NSView
- (void)setDots:(std::vector<Dot>)dots caption:(NSString *)caption;
@end

@implementation ADIFLogbookMap {
    std::vector<Dot> _dots;
    NSString *_caption;
}

- (void)setDots:(std::vector<Dot>)dots caption:(NSString *)caption {
    _dots = std::move(dots);
    _caption = caption;
    self.accessibilityLabel = caption;
    self.needsDisplay = YES;
}

- (BOOL)isAccessibilityElement {
    return YES;
}
- (NSAccessibilityRole)accessibilityRole {
    return NSAccessibilityImageRole;
}

- (void)drawRect:(NSRect)dirty {
    const NSRect bounds = self.bounds;
    [[NSColor.controlBackgroundColor colorWithAlphaComponent:0.98] setFill];
    NSRectFill(bounds);
    NSRect map = NSInsetRect(bounds, 6, 6);
    map.origin.y += 16, map.size.height -= 16;  // the caption under it
    // Round the dots, a little room about them; the world when they span more than half of it.
    double west = -180, east = 180, south = -60, north = 82;
    if (!_dots.empty()) {
        double w = 180, e = -180, s = 90, n = -90;
        for (const Dot &d : _dots) w = std::min(w, d.lon), e = std::max(e, d.lon), s = std::min(s, d.lat), n = std::max(n, d.lat);
        if (e - w <= 180) {
            const double dx = std::max(12.0, e - w) * 0.15, dy = std::max(8.0, n - s) * 0.15;
            west = w - dx, east = e + dx, south = s - dy, north = n + dy;
        }
    }
    south = std::max(-85.0, south), north = std::min(85.0, north);
    const double midLat = (south + north) / 2, midLon = (west + east) / 2;
    const double cosLat = std::max(0.2, std::cos(midLat * M_PI / 180));
    const double aspect = NSWidth(map) / std::max<CGFloat>(1, NSHeight(map));
    double lonSpan = std::max(1.0, east - west), latSpan = std::max(1.0, north - south);
    if (lonSpan * cosLat / latSpan > aspect) latSpan = lonSpan * cosLat / aspect;
    else lonSpan = latSpan * aspect / cosLat;
    west = midLon - lonSpan / 2, east = midLon + lonSpan / 2;
    south = midLat - latSpan / 2, north = midLat + latSpan / 2;
    auto at = [&](double lon, double lat) {
        return NSMakePoint(NSMinX(map) + (lon - west) / (east - west) * NSWidth(map), NSMinY(map) + (lat - south) / (north - south) * NSHeight(map));
    };
    [NSGraphicsContext saveGraphicsState];
    NSRectClip(map);
    [[theme::mapLand() colorWithAlphaComponent:0.28] setFill];
    [[theme::separator() colorWithAlphaComponent:0.35] setStroke];
    for (size_t i = 0; i < adif::layerShapeCount(adif::MapLayer::Land110); ++i) {
        auto points = adif::layerShape(adif::MapLayer::Land110, i);
        if (points.empty() || (south > -60 && std::all_of(points.begin(), points.end(), [](const auto &p) { return p.second < -60; })))
            continue;  // Antarctica, unless the map reaches it (its ring runs round the date line)
        NSBezierPath *land = [NSBezierPath bezierPath];
        [land moveToPoint:at(points[0].first, points[0].second)];
        for (size_t k = 1; k < points.size(); ++k) [land lineToPoint:at(points[k].first, points[k].second)];
        [land closePath];
        [land fill];
        [land stroke];
    }
    NSBezierPath *solid = [NSBezierPath bezierPath], *open = [NSBezierPath bezierPath];
    const CGFloat r = _dots.size() < 50 ? 3.5 : 2.5;
    for (const Dot &d : _dots) {
        NSPoint p = at(d.lon, d.lat);
        NSRect dot = NSMakeRect(p.x - r, p.y - r, 2 * r, 2 * r);
        if (d.confirmed) [solid appendBezierPathWithOvalInRect:dot];
        else [open appendBezierPathWithOvalInRect:NSInsetRect(dot, 0.5, 0.5)];
    }
    NSColor *colour = [NSColor.systemOrangeColor colorWithAlphaComponent:0.9];
    [colour setFill];
    [solid fill];
    [colour setStroke];
    open.lineWidth = 1;
    [open stroke];
    [NSGraphicsContext restoreGraphicsState];
    NSDictionary *font = @{NSFontAttributeName : theme::small(), NSForegroundColorAttributeName : theme::faint()};
    [(_caption ?: @"") drawInRect:NSMakeRect(NSMinX(bounds) + 6, NSMinY(bounds) + 3, NSWidth(bounds) - 12, 15) withAttributes:font];
}

@end

// The column's content, flipped: its sections from the top.
@interface ADIFPanelsColumn : NSView
@end
@implementation ADIFPanelsColumn
- (BOOL)isFlipped {
    return YES;
}
@end

// The column: taken into another window with the table (a frame, the Logbook view, its own window), it asks again whether it belongs.
@interface ADIFPanelsScroll : NSScrollView
@end
@implementation ADIFPanelsScroll
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    logtable::internal::panelsFollow();
}
@end

namespace {

struct Panels {
    NSScrollView *column = nil;               // the pane's sideView
    NSStackView *stack = nil;                 // its sections
    NSView *sections[kPanelKinds] = {};       // each: its title, its content
    ADIFQsoDetailsView *details = nil;
    NSStackView *fieldsBox = nil;             // All Fields: its heading, the grid, Add Field…
    NSGridView *fields = nil;
    ADIFLogbookMap *map = nil;
    NSGridView *summary = nil, *awards = nil;
    std::string fieldsShape;                  // the record All Fields shows, and its fields' names
    NSPopover *addPopover = nil;
    bool pending = false;                     // a follow asked for this turn
    bool countsStale = true;                  // Summary and Awards to count again: the log refreshed, a panel shown
    std::vector<bool> countedMask;            // the rows they counted
    std::string numbers;                      // the status bar's numbers for the whole log (logNumbers)
    bool numbersStale = true;                 // to work out again: the log refreshed
};
Panels panels;

// The panels on: tablePanels read with its default ("details"); "none", none.
std::vector<std::string> shownList() {
    std::vector<std::string> items = settings::splitItems(settings::tablePanels.get(), ',');
    items.erase(std::remove(items.begin(), items.end(), std::string("none")), items.end());
    return items;
}

std::set<std::string> shownSet() {
    std::vector<std::string> items = shownList();
    return {items.begin(), items.end()};
}

// A grid emptied: its rows and their views (removeRowAtIndex: leaves a row's views in the grid, drawn where they were).
void clearGrid(NSGridView *grid) {
    while (grid.numberOfRows) {
        NSGridRow *row = [grid rowAtIndex:0];
        for (NSInteger c = 0; c < row.numberOfCells; ++c) [[row cellAtIndex:c].contentView removeFromSuperview];
        [grid removeRowAtIndex:0];
    }
}

// Whether the column belongs where the table is: the Logbook view, or the table's own window (whose toolbar is the Logbook's).
bool wanted() {
    NSString *toolbar = table.w.view.window.toolbar.identifier;
    return [toolbar isEqualToString:@"log.view.toolbar"] || [toolbar isEqualToString:@"log.window.toolbar"];
}

NSTextField *label(NSString *text, NSFont *font, NSColor *colour) {
    NSTextField *t = [NSTextField wrappingLabelWithString:text ?: @""];
    t.font = font;
    t.textColor = colour;
    t.selectable = YES;
    return t;
}

NSString *number(size_t n) {
    return [NSNumberFormatter localizedStringFromNumber:@(n) numberStyle:NSNumberFormatterDecimalStyle];
}

const std::map<int, std::string> &entityNames() {
    static std::map<int, std::string> names;
    if (names.empty())
        for (const adif::CountryInfo &c : ADIFCountries().all())
            if (!names.count(c.dxcc)) names[c.dxcc] = c.name;
    return names;
}

// A grid's rows made again: label and value, the label faint and trailing (as QSO Details' facts).
void fillGrid(NSGridView *grid, const std::vector<std::tuple<NSString *, NSString *, NSString *>> &rows) {
    clearGrid(grid);
    for (const auto &[ident, name, value] : rows) {
        NSTextField *l = [NSTextField labelWithString:name];
        l.font = theme::small();
        l.textColor = theme::faint();
        NSTextField *v = label(value, theme::small(), NSColor.labelColor);
        v.identifier = ident;
        [grid addRowWithViews:@[ l, v ]];
    }
}

// "20m 120 · 40m 80 · 15m 20", the first few, then how many more.
NSString *line(const std::vector<lc::Count> &counts, size_t few, std::function<std::string(const std::string &)> name) {
    NSMutableArray *parts = [NSMutableArray array];
    for (size_t i = 0; i < counts.size() && i < few; ++i)
        [parts addObject:[NSString stringWithFormat:@"%@ %@", ADIFString(name ? name(counts[i].key) : counts[i].key), number(counts[i].qsos)]];
    if (counts.size() > few) [parts addObject:TF(@"{n} more", @{@"n" : number(counts.size() - few)})];
    return parts.count ? [parts componentsJoinedByString:@"  ·  "] : @"—";
}

// The rows the panels count: those shown (the search and the filters), by model row.
std::vector<bool> shownMask() {
    std::vector<bool> mask(table.recs.size(), false);
    for (NSInteger row : [table.w.table shownRows])
        if (row >= 0 && (size_t)row < mask.size()) mask[(size_t)row] = true;
    return mask;
}

void fillSummary(const std::vector<lf::Facts> &qsos, const std::vector<bool> &mask) {
    const lc::Summary s = lc::summarize(qsos, mask);
    NSString *confirmed = s.qsos ? TF(@"{n} (LoTW {lotw} · eQSL {eqsl} · card {card})",
                                      @{@"n" : number(s.confirmed), @"lotw" : number(s.lotw), @"eqsl" : number(s.eqsl), @"card" : number(s.card)})
                                 : @"—";
    auto entity = [](const std::string &key) {
        auto it = entityNames().find(std::atoi(key.c_str()));
        return it == entityNames().end() ? "DXCC " + key : it->second;
    };
    fillGrid(panels.summary, {
                                 {@"table.summary.qsos", T(@"QSOs"), number(s.qsos)},
                                 {@"table.summary.confirmed", T(@"Confirmed"), confirmed},
                                 {@"table.summary.bands", T(@"Bands"), line(s.bands, 8, nullptr)},
                                 {@"table.summary.modes", T(@"Modes"), line(s.modes, 6, nullptr)},
                                 {@"table.summary.years", T(@"Years"), line(s.years, 6, nullptr)},
                                 {@"table.summary.entities", TF(@"Entities ({n})", @{@"n" : number(s.entities.size())}),
                                  line(s.entities, 5, entity)},
                             });
}

void fillAwards(const std::vector<lf::Facts> &qsos, const std::vector<bool> &mask) {
    const lc::Awards a = lc::awards(qsos, mask);
    auto worked = [](const lc::Tally &t) { return t.of ? TF(@"{n} of {of}", @{@"n" : number(t.worked), @"of" : number(t.of)}) : number(t.worked); };
    NSGridView *g = panels.awards;
    clearGrid(g);
    auto row = [&](NSString *ident, NSString *name, NSString *w, NSString *c, NSString *tip) {
        NSTextField *l = [NSTextField labelWithString:name];
        l.font = theme::small(NSFontWeightMedium);
        l.toolTip = tip;
        NSTextField *wv = [NSTextField labelWithString:w], *cv = [NSTextField labelWithString:c];
        for (NSTextField *t : {wv, cv}) t.font = theme::digits(NSFont.smallSystemFontSize, NSFontWeightRegular);
        wv.identifier = [ident stringByAppendingString:@".worked"];
        cv.identifier = [ident stringByAppendingString:@".confirmed"];
        [g addRowWithViews:@[ l, wv, cv ]];
    };
    NSTextField *h1 = [NSTextField labelWithString:@""], *h2 = [NSTextField labelWithString:T(@"Worked")],
                *h3 = [NSTextField labelWithString:T(@"Confirmed")];
    for (NSTextField *t : {h1, h2, h3}) t.font = theme::footnote(NSFontWeightSemibold), t.textColor = theme::faint();
    [g addRowWithViews:@[ h1, h2, h3 ]];
    row(@"table.awards.dxcc", @"DXCC", worked(a.dxcc), number(a.dxcc.confirmed),
        T(@"DXCC entities; confirmed by LoTW or QSL card (ARRL takes no eQSL for DXCC)"));
    row(@"table.awards.was", @"WAS", worked(a.was), number(a.was.confirmed),
        T(@"US states (DC counts for Maryland); confirmed by LoTW or QSL card"));
    row(@"table.awards.waz", @"WAZ", worked(a.waz), number(a.waz.confirmed),
        T(@"CQ zones; confirmed by LoTW, QSL card or eQSL Authenticity Guaranteed (EQSL_AG)"));
    for (const auto &[band, t] : a.vucc)
        row([@"table.awards.vucc." stringByAppendingString:ADIFString(band).lowercaseString],
            band == "SAT" ? T(@"VUCC Satellite") : TF(@"VUCC {band}", @{@"band" : ADIFString(band)}), worked(t), number(t.confirmed),
            T(@"Grid squares (4 characters) on this band; confirmed by LoTW or QSL card"));
    row(@"table.awards.pota", T(@"POTA parks"), worked(a.pota), @"—",
        T(@"Parks hunted: POTA gives the credit from the activators' logs, so there is nothing to confirm"));
}

void fillMap(const std::vector<lf::Facts> &qsos, const std::vector<bool> &mask) {
    std::vector<NSInteger> chosen = [table.w.table selectedRows];
    std::vector<Dot> dots;
    size_t counted = 0;
    auto add = [&](size_t i) {
        if (i >= qsos.size()) return;
        ++counted;
        if (qsos[i].placed) dots.push_back({qsos[i].lat, qsos[i].lon, qsos[i].confirmed()});
    };
    if (!chosen.empty()) {
        for (NSInteger row : chosen) add((size_t)row);
    } else {
        for (size_t i = 0; i < mask.size(); ++i)
            if (mask[i]) add(i);
    }
    NSString *what = !chosen.empty() ? TP(@"{n} QSO chosen", @"{n} QSOs chosen", (long long)counted)
                                     : TP(@"{n} QSO shown", @"{n} QSOs shown", (long long)counted);
    NSString *caption = dots.size() == counted ? what : TF(@"{what}, {n} placed", @{@"what" : what, @"n" : number(dots.size())});
    [panels.map setDots:std::move(dots) caption:caption];
}

// The first chosen row, while it is the active log's; -1 none.
NSInteger firstChosen() {
    std::vector<NSInteger> chosen = [table.w.table selectedRows];
    return !chosen.empty() && chosen[0] >= 0 && (size_t)chosen[0] < table.recs.size() && table.buffer == buffer() ? chosen[0] : -1;
}

// All Fields: the first chosen row's fields, each value a field to type in; Return, or leaving it, writes it as one undo step. The
// same record with the same fields after a write: its values set again in place (but the one being typed in), so Tab moves on.
void fillFields() {
    NSGridView *g = panels.fields;
    const NSInteger row = firstChosen();
    panels.fieldsBox.hidden = row < 0;
    if (row < 0) {
        clearGrid(g);
        panels.fieldsShape.clear();
        return;
    }
    const adif::Record &rec = table.recs[(size_t)row];
    std::string shape = std::to_string(rec.number);
    for (const auto &[name, value] : rec.fields) shape += "|" + name;
    if (shape == panels.fieldsShape) {
        for (NSInteger i = 0; i < g.numberOfRows && (size_t)i < rec.fields.size(); ++i) {
            NSTextField *v = (NSTextField *)[g cellAtColumnIndex:1 rowIndex:i].contentView;
            if (v.currentEditor) continue;
            NSString *now = ADIFString(rec.fields[(size_t)i].second);
            if (![v.stringValue isEqualToString:now]) v.stringValue = now;
        }
        return;
    }
    panels.fieldsShape = shape;
    clearGrid(g);
    for (const auto &[name, value] : rec.fields) {
        NSTextField *l = [NSTextField labelWithString:ADIFString(name)];
        l.font = theme::monospaced(theme::small());
        l.textColor = theme::faint();
        NSTextField *v = [NSTextField textFieldWithString:ADIFString(value)];
        v.font = theme::small();
        v.controlSize = NSControlSizeSmall;
        v.identifier = [@"table.field." stringByAppendingString:ADIFString(name).lowercaseString];
        v.lineBreakMode = NSLineBreakByTruncatingTail;
        [v setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
        [v setContentHuggingPriority:NSLayoutPriorityDefaultLow - 1 forOrientation:NSLayoutConstraintOrientationHorizontal];  // the rest
        [l setContentHuggingPriority:NSLayoutPriorityRequired - 1 forOrientation:NSLayoutConstraintOrientationHorizontal];
        v.cell.sendsActionOnEndEditing = YES;
        const std::string field = name;
        __weak NSTextField *weak = v;
        ADIFOnAction(v, ^{  // Return, or the field left: written when it differs from the record as the table has it now
            NSTextField *me = weak;
            const NSInteger at = firstChosen();
            if (!me || at < 0 || ADIFStd(me.stringValue) == table.recs[(size_t)at].get(field)) return;
            tableEditField(at, field, me.stringValue);
        });
        [g addRowWithViews:@[ l, v ]];
    }
}

// Add Field…: a field the record hasn't, and its value, written into the first chosen record (one undo step).
void showAddField(NSView *from) {
    const NSInteger row = firstChosen();
    if (row < 0) return;
    const adif::Record &rec = table.recs[(size_t)row];
    NSMutableArray *names = [NSMutableArray array];
    try {
        for (const std::string &f : adif::fieldNameChoices(lint(scintilla()).model, false))
            if (!rec.has(f)) [names addObject:ADIFString(f)];
    } catch (...) {
    }
    NSComboBox *name = ADIFComboBox(names, 180);
    name.placeholderString = T(@"e.g. RST_SENT");
    name.identifier = @"table.fields.add.name";
    NSTextField *value = ADIFTextField(T(@"Value"), 180);
    value.identifier = @"table.fields.add.value";
    NSButton *add = [NSButton buttonWithTitle:T(@"Add") target:nil action:nil];
    add.identifier = @"table.fields.add.ok";
    add.keyEquivalent = @"\r";
    __weak NSComboBox *wn = name;
    __weak NSTextField *wv = value;
    ADIFOnAction(add, ^{
        std::string f = ADIFStd(wn.stringValue);
        std::transform(f.begin(), f.end(), f.begin(), ::toupper);
        while (!f.empty() && f.back() == ' ') f.pop_back();
        const adif::FieldDef *d = adif::findField(f);
        if (f.empty() || (!(d && !d->header) && f.rfind("APP_", 0) != 0)) {
            tableSay(ADIFString(f.empty() ? tr("Type an ADIF field to add.")
                                          : trf("{field} is not a QSO field: choose an ADIF field to add.", {{"field", f}})), 2);
            return;
        }
        [panels.addPopover close];
        if (const NSInteger at = firstChosen(); at >= 0) tableEditField(at, f, wv.stringValue);
    });
    NSGridView *form = [NSGridView gridViewWithViews:@[ @[ ADIFLabel(@"Field:"), name ], @[ ADIFLabel(@"Value:"), value ] ]];
    [form columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;
    form.rowSpacing = 8;
    NSStackView *stack = [NSStackView stackViewWithViews:@[ form, add ]];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeTrailing;
    stack.spacing = 10;
    stack.edgeInsets = NSEdgeInsetsMake(14, 14, 14, 14);
    stack.identifier = @"table.fields.add.form";
    [panels.addPopover close];
    panels.addPopover = ui::popover(NSPopoverBehaviorTransient, stack);
    [from scrollRectToVisible:from.bounds];  // AppKit shows no popover from a button scrolled out of the column's sight
    [panels.addPopover showRelativeToRect:from.bounds ofView:from preferredEdge:NSRectEdgeMaxY];
}

// `v` inset by the margin at either side, as QSO Details' content is.
NSView *inset(NSView *v) {
    NSStackView *s = [NSStackView stackViewWithViews:@[ v ]];
    s.orientation = NSUserInterfaceLayoutOrientationVertical;
    s.alignment = NSLayoutAttributeLeading;
    s.edgeInsets = NSEdgeInsetsMake(0, theme::kMargin, 0, theme::kMargin);
    [v.widthAnchor constraintEqualToAnchor:s.widthAnchor constant:-2 * theme::kMargin].active = YES;
    return s;
}

NSView *section(PanelKind kind, NSView *content) {
    NSTextField *title = [NSTextField labelWithString:[ADIFString(tr(kTitles[kind])) uppercaseString]];
    title.font = theme::footnote(NSFontWeightSemibold);
    title.textColor = theme::faint();
    title.identifier = [NSString stringWithFormat:@"table.panel.%@.title", kNames[kind]];
    NSBox *rule = [[NSBox alloc] init];
    rule.boxType = NSBoxSeparator;
    NSView *heading = inset(title);
    NSStackView *s = [NSStackView stackViewWithViews:@[ rule, heading, content ]];
    s.orientation = NSUserInterfaceLayoutOrientationVertical;
    s.alignment = NSLayoutAttributeLeading;
    s.spacing = 6;
    s.edgeInsets = NSEdgeInsetsMake(6, 0, 12, 0);
    s.identifier = [@"table.panel." stringByAppendingString:kNames[kind]];
    for (NSView *v in @[ rule, heading, content ]) [v.widthAnchor constraintEqualToAnchor:s.widthAnchor].active = YES;
    return s;
}

NSView *viewWithIdentifierIn(NSView *v, NSString *ident) {
    if ([v.identifier isEqualToString:ident]) return v;
    for (NSView *k in v.subviews)
        if (NSView *found = viewWithIdentifierIn(k, ident)) return found;
    return nil;
}

NSGridView *grid(NSInteger columns) {
    NSGridView *g = [NSGridView gridViewWithNumberOfColumns:columns rows:0];
    g.rowSpacing = 3;
    g.columnSpacing = 8;
    g.rowAlignment = NSGridRowAlignmentFirstBaseline;
    [g columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;
    return g;
}

void make() {
    ADIFPanelsColumn *content = [[ADIFPanelsColumn alloc] initWithFrame:NSMakeRect(0, 0, 300, 400)];
    panels.stack = [[NSStackView alloc] initWithFrame:NSZeroRect];
    panels.stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    panels.stack.alignment = NSLayoutAttributeLeading;
    panels.stack.spacing = 0;
    panels.stack.translatesAutoresizingMaskIntoConstraints = NO;
    [content addSubview:panels.stack];

    // Details: QSO Details' view (the chosen QSO: who, why it was worth having, your QSOs with the call), then All Fields.
    panels.details = [[ADIFQsoDetailsView alloc] initWithFrame:NSMakeRect(0, 0, 300, 120)];
    panels.details.chosenOnly = YES;
    if (NSView *inner = viewWithIdentifierIn(panels.details, @"qsodetails.stack")) {  // as tall as what it shows
        NSLayoutConstraint *hug = [inner.bottomAnchor constraintEqualToAnchor:panels.details.bottomAnchor];
        hug.priority = NSLayoutPriorityRequired - 1;
        hug.active = YES;
    }
    panels.fields = grid(2);
    panels.fields.identifier = @"table.fields";
    [panels.fields columnAtIndex:1].xPlacement = NSGridCellPlacementFill;
    NSTextField *fieldsTitle = [NSTextField labelWithString:[T(@"All Fields") uppercaseString]];
    fieldsTitle.font = theme::footnote(NSFontWeightSemibold);
    fieldsTitle.textColor = theme::faint();
    NSButton *add = ui::smallButton(@"Add Field…", @"Add a field to the chosen QSO, with its value (one undo step)", nil);
    add.identifier = @"table.fields.add";
    __weak NSButton *weakAdd = add;
    ADIFOnAction(add, ^{ showAddField(weakAdd); });
    panels.fieldsBox = [NSStackView stackViewWithViews:@[ fieldsTitle, panels.fields, add ]];
    panels.fieldsBox.orientation = NSUserInterfaceLayoutOrientationVertical;
    panels.fieldsBox.alignment = NSLayoutAttributeLeading;
    panels.fieldsBox.spacing = 6;
    panels.fieldsBox.edgeInsets = NSEdgeInsetsMake(0, theme::kMargin, 0, theme::kMargin);
    [panels.fields.widthAnchor constraintEqualToAnchor:panels.fieldsBox.widthAnchor constant:-2 * theme::kMargin].active = YES;
    NSStackView *details = [NSStackView stackViewWithViews:@[ panels.details, panels.fieldsBox ]];
    details.orientation = NSUserInterfaceLayoutOrientationVertical;
    details.alignment = NSLayoutAttributeLeading;
    details.spacing = 4;
    for (NSView *v in @[ panels.details, panels.fieldsBox ]) [v.widthAnchor constraintEqualToAnchor:details.widthAnchor].active = YES;

    panels.map = [[ADIFLogbookMap alloc] initWithFrame:NSMakeRect(0, 0, 300, 190)];
    panels.map.identifier = @"table.map";
    [panels.map.heightAnchor constraintEqualToConstant:190].active = YES;
    panels.summary = grid(2);
    panels.summary.identifier = @"table.summary";
    panels.awards = grid(3);
    panels.awards.identifier = @"table.awards";
    for (NSInteger c = 1; c < 3; ++c) [panels.awards columnAtIndex:c].xPlacement = NSGridCellPlacementTrailing;
    [panels.awards columnAtIndex:0].xPlacement = NSGridCellPlacementLeading;
    // Why an eQSL confirmation may not count: said under the counts, each award's rule in its tooltip.
    NSTextField *rules = label(T(@"Confirmed counts what each sponsor accepts: LoTW and QSL cards, and for WAZ eQSL's Authenticity "
                                 @"Guaranteed too. Point at an award for its rule."),
                               theme::footnote(NSFontWeightRegular), theme::faint());
    rules.identifier = @"table.awards.rules";
    NSStackView *awards = [NSStackView stackViewWithViews:@[ panels.awards, rules ]];
    awards.orientation = NSUserInterfaceLayoutOrientationVertical;
    awards.alignment = NSLayoutAttributeLeading;
    awards.spacing = 6;
    awards.edgeInsets = NSEdgeInsetsMake(0, theme::kMargin, 0, theme::kMargin);
    [rules.widthAnchor constraintEqualToAnchor:awards.widthAnchor constant:-2 * theme::kMargin].active = YES;

    NSView *contents[kPanelKinds] = {details, inset(panels.map), inset(panels.summary), awards};
    for (int k = 0; k < kPanelKinds; ++k) {
        panels.sections[k] = section((PanelKind)k, contents[k]);
        [panels.stack addArrangedSubview:panels.sections[k]];
        [panels.sections[k].widthAnchor constraintEqualToAnchor:panels.stack.widthAnchor].active = YES;
    }

    panels.column = [[ADIFPanelsScroll alloc] initWithFrame:NSMakeRect(0, 0, 300, 400)];
    panels.column.identifier = @"table.panels";
    panels.column.hasVerticalScroller = YES;
    panels.column.autohidesScrollers = YES;
    panels.column.drawsBackground = NO;
    panels.column.documentView = content;
    content.translatesAutoresizingMaskIntoConstraints = NO;
    NSClipView *clip = panels.column.contentView;
    [NSLayoutConstraint activateConstraints:@[
        [content.topAnchor constraintEqualToAnchor:clip.topAnchor], [content.leadingAnchor constraintEqualToAnchor:clip.leadingAnchor],
        [content.widthAnchor constraintEqualToAnchor:clip.widthAnchor],
        [panels.stack.topAnchor constraintEqualToAnchor:content.topAnchor], [panels.stack.leadingAnchor constraintEqualToAnchor:content.leadingAnchor],
        [panels.stack.trailingAnchor constraintEqualToAnchor:content.trailingAnchor],
        [panels.stack.bottomAnchor constraintEqualToAnchor:content.bottomAnchor],
    ]];
}

// Each panel shown as tablePanels says, the column while one is and it belongs where the table is; then what they show.
void place() {
    if (!panels.column || !table.w) return;
    const std::set<std::string> on = shownSet();
    bool any = false;
    for (int k = 0; k < kPanelKinds; ++k) {
        const BOOL hide = !on.count(ADIFStd(kNames[k]));
        if (panels.sections[k].hidden != hide) panels.sections[k].hidden = hide;
        any |= !hide;
    }
    // The first shown has no rule above it.
    bool first = true;
    for (int k = 0; k < kPanelKinds; ++k) {
        if (panels.sections[k].hidden) continue;
        NSStackView *s = (NSStackView *)panels.sections[k];
        s.arrangedSubviews.firstObject.hidden = first;
        first = false;
    }
    const BOOL hideColumn = !any || !wanted();
    if (panels.column.hidden != hideColumn) panels.column.hidden = hideColumn;
}

// The whole log's numbers for the status bar (logNumbers), from each record's facts: entities, states and zones worked, modes,
// bands, the years it spans, its size. "" for another log than the active one (no facts).
std::string countNumbers() {
    const std::vector<lf::Facts> &qsos = tableFacts();
    if (qsos.empty()) return "";
    const lc::Summary s = lc::summarize(qsos, {});
    const lc::Awards a = lc::awards(qsos, {});
    std::vector<std::string> parts;
    auto count = [&](size_t n, NSString *said) {
        if (n) parts.push_back(ADIFStd(said));
    };
    count(s.entities.size(), TP(@"{n} entity", @"{n} entities", (long long)s.entities.size()));
    count(a.was.worked, TP(@"{n} state", @"{n} states", (long long)a.was.worked));
    count(a.waz.worked, TP(@"{n} zone", @"{n} zones", (long long)a.waz.worked));
    count(s.modes.size(), TP(@"{n} mode", @"{n} modes", (long long)s.modes.size()));
    count(s.bands.size(), TP(@"{n} band", @"{n} bands", (long long)s.bands.size()));
    if (!s.years.empty()) {  // newest first
        const std::string &last = s.years.front().key, &first = s.years.back().key;
        parts.push_back(first == last ? first : first + "\u2013" + last);
    }
    const long long bytes = (long long)adifhost::text(scintilla()).size();
    parts.push_back(ADIFStd([NSByteCountFormatter stringFromByteCount:bytes countStyle:NSByteCountFormatterCountStyleFile]));
    std::string out;
    for (const std::string &p : parts) out += (out.empty() ? "" : " \u00b7 ") + p;
    return out;
}

// What the panels show, made again: All Fields and the Map each time (they follow the rows chosen), Summary and Awards only when the
// rows shown are others or the log refreshed (a row chosen with the arrow keys counts nothing again). And the status bar's count,
// its numbers for the whole log worked out again only when the log refreshed.
void followNow() {
    panels.pending = false;
    place();
    if (wanted() && panels.numbersStale) {
        panels.numbers = countNumbers();
        panels.numbersStale = false;
    }
    tableUpdateCount();
    if (!panels.column || panels.column.hidden) {
        panels.countsStale = true;
        return;
    }
    const std::set<std::string> on = shownSet();
    if (on.count("details")) fillFields();  // QSO Details' view follows the chosen QSO itself
    if (!on.count("map") && !on.count("summary") && !on.count("awards")) return;
    const std::vector<lf::Facts> &qsos = tableFacts();
    std::vector<bool> mask = shownMask();
    if (on.count("map")) fillMap(qsos, mask);
    if (!panels.countsStale && mask == panels.countedMask) return;
    if (on.count("summary")) fillSummary(qsos, mask);
    if (on.count("awards")) fillAwards(qsos, mask);
    panels.countsStale = false;
    panels.countedMask = std::move(mask);
}

}  // namespace

namespace logtable::internal {

void makePanels() {
    if (panels.column || !table.w) return;
    make();
    table.w.sideWidth = settings::tableSideWidth.get();
    table.w.onSideWidth = ^(CGFloat width) { settings::tableSideWidth.set(std::lround(width)); };
    table.w.sideView = panels.column;
    ui::observe(ADIFSettingChangedNotification, nil, panels.column, ^(NSNotification *note) {
        if (settings::changed(note, {&settings::tablePanels.spec})) panelsFollow(true);
    });
    ui::observe(ADIFViewChangedNotification, nil, panels.column, ^(NSNotification *) { panelsFollow(); });
    place();
}

void panelsFollow(bool counts) {
    panels.countsStale |= counts;
    panels.numbersStale |= counts;
    if (panels.pending || !panels.column) return;
    panels.pending = true;
    dispatch_async(dispatch_get_main_queue(), ^{ followNow(); });  // once for the changes of this turn
}

bool panelShown(PanelKind kind) { return shownSet().count(ADIFStd(kNames[kind])) > 0; }

void togglePanel(PanelKind kind) {
    std::vector<std::string> items = shownList();
    const std::string name = ADIFStd(kNames[kind]);
    auto it = std::find(items.begin(), items.end(), name);
    if (it == items.end()) items.push_back(name);
    else items.erase(it);
    if (items.empty()) items.push_back("none");  // empty would read as its default
    settings::tablePanels.setItems(items);
}

NSString *panelTitle(PanelKind kind) { return ADIFString(tr(kTitles[kind])); }

void showPanel(PanelKind kind) {
    if (!panelShown(kind)) togglePanel(kind);  // the column follows the setting (its observer), this turn
    dispatch_async(dispatch_get_main_queue(), ^{  // after that pass: the section shown and laid out
        NSView *section = panels.sections[kind];
        if (!section || section.hidden || !panels.column) return;
        [panels.column layoutSubtreeIfNeeded];
        [section scrollRectToVisible:section.bounds];
    });
}

bool panelsHere() { return table.w && wanted(); }

std::string logNumbers() { return panelsHere() ? panels.numbers : std::string(); }

}  // namespace logtable::internal
