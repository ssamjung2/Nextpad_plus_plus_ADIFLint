// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Log Table's filter bar (LogTableInternal.h), in the search's row, as the Map's: Band, Mode, Date, Confirmation, Program,
// Country, Grid, Zone, Distance, Power and Problems, applied together with the search (adif_logfilter.h); in a narrow frame the
// filters from Program on go into More Filters…; Clear. Its choices last the session; the Filters button hides it (kept).
//
// Settings:    tableFiltersHidden.
// Identifiers: table.filter.{band,mode,date,confirmation,program,country,grid,zone,distance,power,problems}, table.filter.more,
//              table.filter.clear; the ranges' table.filter.dates.{from,to}, table.filter.km.{from,to}.
#import "Panels/LogTable/LogTableInternal.h"
#import "Foundation/L10n.h"
#import "Foundation/Observe.h"
#import "Foundation/SettingChanged.h"
#import "Foundation/Strings.h"
#import "Services/Country.h"
#import "Services/Hunt.h"
#import "Services/PotaParks.h"
#import "UI/Controls.h"
#import "UI/Presenting.h"
#import "UI/RecordsTable.h"
#import "UI/Theme.h"
#include "adif_logfilter.h"
#include "adif_settings.h"
#include "adif_tools.h"

#include <algorithm>
#include <cmath>
#include <map>
#include <set>

using namespace adifhost;
using namespace logtable::internal;
namespace lf = adif::logfilter;

namespace {

enum Kind { kBand, kMode, kDate, kConfirmation, kProgram, kCountry, kGrid, kZone, kDistance, kPower, kProblems, kKinds };
constexpr Kind kFirstSecondary = kProgram;  // from it on, into More Filters… in a narrow frame
NSString *const kIds[kKinds] = {@"band", @"mode", @"date", @"confirmation", @"program", @"country", @"grid", @"zone", @"distance",
                                @"power", @"problems"};
const char *const kLabels[kKinds] = {N_("Band"), N_("Mode"), N_("Date"), N_("Confirmation"), N_("Program"), N_("Country"), N_("Grid"),
                                     N_("Zone"), N_("Distance"), N_("Power"), N_("Problems")};
const char *const kTips[kKinds] = {
    N_("Keep the QSOs on one band"),
    N_("Keep the QSOs in a mode group (CW, Phone, Data) or one mode"),
    N_("Keep the QSOs of a day or a span of days (UTC, as QSO_DATE has them)"),
    N_("Keep the QSOs confirmed (by LoTW, eQSL or card), or not, or not uploaded anywhere"),
    N_("Keep the QSOs with a station in a program: POTA, SOTA, WWFF or IOTA"),
    N_("Keep the QSOs with one DXCC entity"),
    N_("Keep the QSOs in a grid field or square: type EN or EN52"),
    N_("Keep the QSOs in one CQ or ITU zone"),
    N_("Keep the QSOs by how far the other station was"),
    N_("Keep the QSOs by the power you wrote (TX_PWR)"),
    N_("Keep the QSOs Check Log finds problems in, or those without a name, QTH or grid: the ones worth enriching"),
};

// The bar's own state, besides the filter itself: how the date and the distance were chosen (a preset follows the clock and
// the units; a range is as typed), the facts the filters read, and the controls showing them (the bar's, and More Filters').
struct Bar {
    std::string date;       // "", "today", "7d", "month", "year", "range"
    std::string distance;   // "", "near", "mid", "far", "unknown", "range"
    NSDate *dateFrom = nil, *dateTo = nil;  // the range, when date is "range"
    double rangeFrom = -1, rangeTo = -1;    // the distance range in the units shown, when distance is "range"
    std::vector<lf::Facts> facts;           // per model row, for table.recs as last shown
    bool factsFresh = false;                // computed for the rows as they are
    NSView *row = nil;                      // the search's row
    NSArray<NSView *> *controls = nil;      // the bar's own, by Kind
    NSButton *more = nil, *clear = nil;
    NSPopover *morePopover = nil, *rangePopover = nil;
    bool compact = false;                   // the secondary filters in More Filters…
};
Bar bar;

NSHashTable *shownControls() {  // every control showing a filter, the bar's and More Filters', to follow a change
    static NSHashTable *all = [NSHashTable weakObjectsHashTable];
    return all;
}

bool miles() { return settings::mapListUnits.get() == "mi"; }
double toKm(double d) { return miles() ? d * 1.609344 : d; }

// The facts for the rows the table shows now, computed when a filter or a menu needs them.
const std::vector<lf::Facts> &facts() {
    if (bar.factsFresh || !table.w) return bar.facts;
    try {
        NppHandle h = scintilla();
        if (table.buffer == buffer()) {
            adif::MapContext context;
            context.countries = &ADIFCountries();
            context.parks = &ADIFPotaParks();
            bar.facts = lf::facts(adifhost::text(h), lint(h), context, hunt::homeGrid());
        }
    } catch (...) {
    }
    if (bar.facts.size() != table.recs.size()) bar.facts.clear();  // another log's, or not yet: none
    bar.factsFresh = true;
    return bar.facts;
}

// YYYYMMDD of a day `back` days before today (UTC).
std::string dayBefore(int back) {
    NSDateFormatter *f = [[NSDateFormatter alloc] init];
    f.dateFormat = @"yyyyMMdd";
    f.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
    f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    return ADIFStd([f stringFromDate:[NSDate dateWithTimeIntervalSinceNow:-86400.0 * back]]);
}

NSString *day(NSDate *d) {
    NSDateFormatter *f = [[NSDateFormatter alloc] init];
    f.dateFormat = @"yyyyMMdd";
    f.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
    f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    return d ? [f stringFromDate:d] : @"";
}

// The filter's date and distance from the bar's presets and ranges, now.
void settle() {
    lf::Filter &f = table.filter;
    f.from.clear(), f.to.clear();
    const std::string today = utcNow("%Y%m%d");
    if (bar.date == "today") f.from = f.to = today;
    else if (bar.date == "7d") f.from = dayBefore(6), f.to = today;
    else if (bar.date == "month") f.from = today.substr(0, 6) + "01", f.to = today;
    else if (bar.date == "year") f.from = today.substr(0, 4) + "0101", f.to = today;
    else if (bar.date == "range") f.from = ADIFStd(day(bar.dateFrom)), f.to = ADIFStd(day(bar.dateTo));
    f.distanceUnknown = bar.distance == "unknown";
    f.kmFrom = f.kmTo = -1;
    const double nearTo = miles() ? 300 : 500, farFrom = miles() ? 1900 : 3000;
    if (bar.distance == "near") f.kmTo = toKm(nearTo);
    else if (bar.distance == "mid") f.kmFrom = toKm(nearTo), f.kmTo = toKm(farFrom);
    else if (bar.distance == "far") f.kmFrom = toKm(farFrom);
    else if (bar.distance == "range") f.kmFrom = bar.rangeFrom >= 0 ? toKm(bar.rangeFrom) : -1, f.kmTo = bar.rangeTo >= 0 ? toKm(bar.rangeTo) : -1;
}

void follow();  // every control set from the filter, the rows shown again
void showRange(Kind kind, NSView *from);

// A choice of a pop-up: its title and the key it stands for ("" the first, which filters nothing); no title, a separator.
struct Choice {
    NSString *title;
    std::string key;
};

NSString *distanceTitle(double d) {
    NSNumberFormatter *f = [[NSNumberFormatter alloc] init];
    f.numberStyle = NSNumberFormatterDecimalStyle;
    f.maximumFractionDigits = 0;
    return [NSString stringWithFormat:@"%@ %@", [f stringFromNumber:@(d)], miles() ? @"mi" : @"km"];
}

std::vector<Choice> choices(Kind kind) {
    std::vector<Choice> out;
    static const std::vector<lf::Facts> none;
    const bool fromLog = kind == kBand || kind == kMode || kind == kCountry || kind == kZone;
    const std::vector<lf::Facts> &qsos = fromLog ? facts() : none;
    switch (kind) {
        case kBand: {
            out.push_back({T(@"All bands"), ""});
            std::vector<std::string> bands;
            for (const lf::Facts &q : qsos)
                if (!q.band.empty() && std::find(bands.begin(), bands.end(), q.band) == bands.end()) bands.push_back(q.band);
            std::sort(bands.begin(), bands.end(), [](const std::string &a, const std::string &b) { return adif::compareFieldValues("BAND", a, b) < 0; });
            for (const std::string &b : bands) out.push_back({ADIFString(b), b});
            break;
        }
        case kMode: {
            out.push_back({T(@"All modes"), ""});
            out.push_back({T(@"CW"), "g0"}), out.push_back({T(@"Phone"), "g1"}), out.push_back({T(@"Data"), "g2"});
            std::set<std::string> modes;  // the log's, but CW: its group is the same
            for (const lf::Facts &q : qsos) {
                if (!q.mode.empty() && q.mode != "CW") modes.insert(q.mode);
                if (!q.submode.empty()) modes.insert(q.submode);
            }
            if (!modes.empty()) out.push_back({nil, "-"});
            for (const std::string &m : modes) out.push_back({ADIFString(m), "m:" + m});
            break;
        }
        case kDate:
            out = {{T(@"All dates"), ""}, {T(@"Today"), "today"}, {T(@"Last 7 days"), "7d"}, {T(@"This month"), "month"},
                   {T(@"This year"), "year"}};
            if (bar.date == "range")
                out.push_back({TF(@"{from} to {to}", @{@"from" : day(bar.dateFrom), @"to" : day(bar.dateTo)}), "range"});
            out.push_back({T(@"Custom Range…"), "choose"});
            break;
        case kConfirmation:
            out = {{T(@"Any confirmation"), ""},   {T(@"Confirmed"), "1"},         {T(@"Not confirmed"), "2"}, {T(@"Confirmed on LoTW"), "3"},
                   {T(@"Confirmed by eQSL"), "4"}, {T(@"Confirmed by card"), "5"}, {T(@"Not uploaded"), "6"}};
            break;
        case kProgram:
            out = {{T(@"Any program"), ""}, {@"POTA", "POTA"}, {@"SOTA", "SOTA"}, {@"WWFF", "WWFF"}, {@"IOTA", "IOTA"}};
            break;
        case kCountry: {
            out.push_back({T(@"Any country"), ""});
            std::set<int> codes;
            for (const lf::Facts &q : qsos)
                if (q.dxcc) codes.insert(q.dxcc);
            std::map<int, std::string> names;
            for (const adif::CountryInfo &c : ADIFCountries().all())
                if (codes.count(c.dxcc) && !names.count(c.dxcc)) names[c.dxcc] = c.name;
            std::vector<std::pair<std::string, int>> sorted;
            for (int code : codes) sorted.push_back({names.count(code) ? names[code] : "DXCC " + std::to_string(code), code});
            std::sort(sorted.begin(), sorted.end());
            for (const auto &[name, code] : sorted) out.push_back({ADIFString(name), std::to_string(code)});
            break;
        }
        case kZone: {
            out.push_back({T(@"Any zone"), ""});
            std::set<int> cq, itu;
            for (const lf::Facts &q : qsos) {
                if (q.cq) cq.insert(q.cq);
                if (q.itu) itu.insert(q.itu);
            }
            for (int z : cq) out.push_back({TF(@"CQ zone {n}", @{@"n" : [NSString stringWithFormat:@"%d", z]}), "c" + std::to_string(z)});
            for (int z : itu) out.push_back({TF(@"ITU zone {n}", @{@"n" : [NSString stringWithFormat:@"%d", z]}), "i" + std::to_string(z)});
            break;
        }
        case kDistance: {
            const double nearTo = miles() ? 300 : 500, farFrom = miles() ? 1900 : 3000;
            out = {{T(@"Any distance"), ""},
                   {TF(@"Under {d}", @{@"d" : distanceTitle(nearTo)}), "near"},
                   {TF(@"{from} to {to}", @{@"from" : distanceTitle(nearTo), @"to" : distanceTitle(farFrom)}), "mid"},
                   {TF(@"Over {d}", @{@"d" : distanceTitle(farFrom)}), "far"},
                   {T(@"Distance not known"), "unknown"}};
            if (bar.distance == "range") {
                NSString *a = bar.rangeFrom >= 0 ? distanceTitle(bar.rangeFrom) : @"0", *b = bar.rangeTo >= 0 ? distanceTitle(bar.rangeTo) : @"…";
                out.push_back({TF(@"{from} to {to}", @{@"from" : a, @"to" : b}), "range"});
            }
            out.push_back({T(@"Custom Range…"), "choose"});
            break;
        }
        case kPower:
            out = {{T(@"Any power"), ""}, {T(@"QRP (5 W or less)"), "1"}, {T(@"100 W or less"), "2"}, {T(@"Over 100 W"), "3"},
                   {T(@"Power not recorded"), "4"}};
            break;
        case kProblems:
            out = {{T(@"All records"), ""}, {T(@"With problems (Check Log)"), "1"}, {T(@"Incomplete (no name, QTH or grid)"), "2"}};
            break;
        case kGrid:
        case kKinds: break;
    }
    return out;
}

// The key a pop-up shows for the filter as it is.
std::string keyOf(Kind kind) {
    const lf::Filter &f = table.filter;
    switch (kind) {
        case kBand: return f.band;
        case kMode: return f.modeGroup >= 0 ? "g" + std::to_string(f.modeGroup) : f.mode.empty() ? "" : "m:" + f.mode;
        case kDate: return bar.date;
        case kConfirmation: return f.confirmation == lf::Confirmation::any ? "" : std::to_string((int)f.confirmation);
        case kProgram: return f.program;
        case kCountry: return f.dxcc ? std::to_string(f.dxcc) : "";
        case kZone: return f.cq ? "c" + std::to_string(f.cq) : f.itu ? "i" + std::to_string(f.itu) : "";
        case kDistance: return bar.distance;
        case kPower: return f.power == lf::Power::any ? "" : std::to_string((int)f.power);
        case kProblems: return f.problems == lf::Problems::any ? "" : std::to_string((int)f.problems);
        case kGrid:
        case kKinds: break;
    }
    return "";
}

void choose(Kind kind, const std::string &key, NSView *from) {
    lf::Filter &f = table.filter;
    if (key == "choose") return showRange(kind, from);
    switch (kind) {
        case kBand: f.band = key; break;
        case kMode:
            f.modeGroup = key.size() == 2 && key[0] == 'g' ? key[1] - '0' : -1;
            f.mode = key.rfind("m:", 0) == 0 ? key.substr(2) : "";
            break;
        case kDate: bar.date = key; break;
        case kConfirmation: f.confirmation = key.empty() ? lf::Confirmation::any : (lf::Confirmation)std::stoi(key); break;
        case kProgram: f.program = key; break;
        case kCountry: f.dxcc = key.empty() ? 0 : std::stoi(key); break;
        case kZone:
            f.cq = key.size() > 1 && key[0] == 'c' ? std::stoi(key.substr(1)) : 0;
            f.itu = key.size() > 1 && key[0] == 'i' ? std::stoi(key.substr(1)) : 0;
            break;
        case kDistance: bar.distance = key; break;
        case kPower: f.power = key.empty() ? lf::Power::any : (lf::Power)std::stoi(key); break;
        case kProblems: f.problems = key.empty() ? lf::Problems::any : (lf::Problems)std::stoi(key); break;
        case kGrid:
        case kKinds: break;
    }
    follow();
}

}  // namespace

// A filter's pop-up: its choices made again as it opens (the log's bands, modes, countries and zones), the filter's shown; as wide
// as the choice it shows, not its longest, so the bar holds eleven.
@interface ADIFFilterPopUp : NSPopUpButton <NSMenuDelegate>
@property(nonatomic) Kind kind;
@end

@implementation ADIFFilterPopUp
- (void)menuNeedsUpdate:(NSMenu *)menu {
    [self fill];
}
- (NSSize)intrinsicContentSize {
    NSSize size = [super intrinsicContentSize];
    NSDictionary *font = @{NSFontAttributeName : self.font ?: theme::small()};
    CGFloat widest = 0;
    for (NSMenuItem *item in self.itemArray) widest = std::max(widest, [item.title sizeWithAttributes:font].width);
    size.width -= std::floor(widest - [self.titleOfSelectedItem ?: @"" sizeWithAttributes:font].width);
    return size;
}
- (void)fill {
    [self removeAllItems];
    const std::string now = keyOf(self.kind);
    for (const Choice &c : choices(self.kind)) {
        if (!c.title) {
            [self.menu addItem:NSMenuItem.separatorItem];
            continue;
        }
        NSMenuItem *item = [self.menu addItemWithTitle:c.title action:nil keyEquivalent:@""];
        item.representedObject = ADIFString(c.key);
        if (c.key == now) [self selectItem:item];
    }
    if (self.indexOfSelectedItem < 0 && self.numberOfItems) [self selectItemAtIndex:0];
    [self invalidateIntrinsicContentSize];
}
@end

namespace {

NSView *makeControl(Kind kind) {
    NSControl *c = nil;
    if (kind == kGrid) {
        NSTextField *grid = [NSTextField textFieldWithString:ADIFString(table.filter.grid)];
        grid.placeholderString = T(@"Grid");
        [grid.widthAnchor constraintEqualToConstant:64].active = YES;
        __weak NSTextField *weak = grid;
        ui::observe(NSControlTextDidChangeNotification, grid, grid, ^(NSNotification *) {
            std::string typed = ADIFStd(weak.stringValue);
            typed.erase(std::remove(typed.begin(), typed.end(), ' '), typed.end());
            if (typed == table.filter.grid) return;
            table.filter.grid = typed;
            follow();
        });
        c = grid;
    } else {
        ADIFFilterPopUp *pop = [[ADIFFilterPopUp alloc] initWithFrame:NSZeroRect pullsDown:NO];
        pop.kind = kind;
        pop.menu.delegate = pop;
        pop.autoenablesItems = NO;
        [pop fill];
        __weak ADIFFilterPopUp *weak = pop;
        ADIFOnAction(pop, ^{
            ADIFFilterPopUp *me = weak;
            NSString *key = me.selectedItem.representedObject ?: @"";
            choose(me.kind, ADIFStd(key), me);
        });
        c = pop;
    }
    c.identifier = [@"table.filter." stringByAppendingString:kIds[kind]];
    c.toolTip = ADIFString(tr(kTips[kind]));
    c.accessibilityLabel = ADIFString(tr(kLabels[kind]));
    c.controlSize = NSControlSizeSmall;
    c.font = theme::small();
    [shownControls() addObject:c];
    return c;
}

// Every control showing a filter set from it: the pop-ups' titles, the grid's text, More Filters' too.
void syncControls() {
    for (NSControl *c in shownControls().allObjects) {
        if ([c isKindOfClass:ADIFFilterPopUp.class]) [(ADIFFilterPopUp *)c fill];
        else if (ADIFStd(c.stringValue) != table.filter.grid && c.window.firstResponder != c.currentEditor)
            c.stringValue = ADIFString(table.filter.grid);
    }
    bar.clear.enabled = table.filter.count() > 0;
    // More Filters' own on, as the Map's says them: "More Filters (2)…".
    const lf::Filter &f = table.filter;
    const size_t n = !f.program.empty() + (f.dxcc != 0) + !f.grid.empty() + (f.cq || f.itu) +
                     (f.distanceUnknown || f.kmFrom >= 0 || f.kmTo >= 0) + (f.power != lf::Power::any) + (f.problems != lf::Problems::any);
    bar.more.title = n ? [NSString stringWithFormat:T(@"More Filters (%zu)…"), n] : T(@"More Filters…");
}

// The rows the filters let through, by model row; empty for all.
std::vector<bool> allowed() {
    if (table.filter.count() == 0) return {};
    const std::vector<lf::Facts> &qsos = facts();
    std::vector<bool> out(table.recs.size(), false);
    for (size_t i = 0; i < out.size() && i < qsos.size(); ++i) out[i] = lf::matches(table.filter, qsos[i]);
    return out;
}

void place();

void follow() {
    settle();
    syncControls();
    place();  // a choice's title wider or narrower: the room the bar needs changed
    if (!table.w) return;
    [table.w.table setAllowedRows:allowed()];
    table.w.filtersOn = table.filter.count();
    tableUpdateCount();
    panelsFollow();
}

// The bar placed: the secondary filters in it when the row has room for every control on one line, else in More Filters….
void place() {
    if (!bar.row || !table.w) return;
    const bool shown = table.w.filtersShown;
    CGFloat need = 0;
    NSInteger n = 0;
    for (NSView *v in bar.row.subviews) {
        if (v == bar.more) continue;
        if (v.hidden && ![bar.controls containsObject:v]) continue;
        need += v.fittingSize.width, ++n;
    }
    need += 6 * std::max<NSInteger>(n - 1, 0);
    const bool compact = need > NSWidth(bar.row.bounds) + 0.5;
    bar.compact = compact;
    for (NSInteger k = kFirstSecondary; k < kKinds && k < (NSInteger)bar.controls.count; ++k) {
        const BOOL hide = !shown || compact;
        if (bar.controls[(NSUInteger)k].hidden != hide) bar.controls[(NSUInteger)k].hidden = hide;
    }
    const BOOL hideMore = !shown || !compact;
    if (bar.more.hidden != hideMore) bar.more.hidden = hideMore;
    if (!compact) [bar.morePopover close];
}

void showMore() {
    NSGridView *grid = [NSGridView gridViewWithNumberOfColumns:2 rows:0];
    grid.rowSpacing = 8;
    grid.columnSpacing = 8;
    grid.rowAlignment = NSGridRowAlignmentFirstBaseline;
    [grid columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;
    for (NSInteger k = kFirstSecondary; k < kKinds; ++k) {
        NSTextField *label = [NSTextField labelWithString:ADIFString(tr(kLabels[k]) + ":")];
        label.font = theme::small();
        NSView *control = makeControl((Kind)k);
        control.identifier = [control.identifier stringByAppendingString:@".more"];
        [grid addRowWithViews:@[ label, control ]];
    }
    NSStackView *stack = [NSStackView stackViewWithViews:@[ grid ]];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;  // a horizontal one doesn't hold its insets above and below: rows cut off
    stack.edgeInsets = NSEdgeInsetsMake(14, 14, 14, 14);
    stack.identifier = @"table.filter.more.content";
    bar.morePopover = ui::popover(NSPopoverBehaviorTransient, stack);
    [stack layoutSubtreeIfNeeded];
    bar.morePopover.contentSize = stack.fittingSize;
    [bar.morePopover showRelativeToRect:bar.more.bounds ofView:bar.more preferredEdge:NSRectEdgeMaxY];
}

// Choose Dates… and Choose a Range…: from and to, each applied as it changes.
void showRange(Kind kind, NSView *from) {
    NSStackView *row = nil;
    NSString *help = nil;
    if (kind == kDate) {
        auto picker = [](NSString *ident, NSDate *date) {
            NSDatePicker *p = [[NSDatePicker alloc] initWithFrame:NSZeroRect];
            p.datePickerStyle = NSDatePickerStyleTextFieldAndStepper;
            p.datePickerElements = NSDatePickerElementFlagYearMonthDay;
            p.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
            p.calendar = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
            p.identifier = ident;
            p.dateValue = date;
            return p;
        };
        if (bar.date != "range") {  // the first time, this year so far
            NSDateFormatter *f = [[NSDateFormatter alloc] init];
            f.dateFormat = @"yyyyMMdd";
            f.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
            bar.dateFrom = [f dateFromString:ADIFString(utcNow("%Y") + "0101")];
            bar.dateTo = [f dateFromString:ADIFString(utcNow("%Y%m%d"))];
        }
        NSDatePicker *a = picker(@"table.filter.dates.from", bar.dateFrom), *b = picker(@"table.filter.dates.to", bar.dateTo);
        __weak NSDatePicker *wa = a, *wb = b;
        auto changed = ^{
            bar.dateFrom = wa.dateValue, bar.dateTo = wb.dateValue;
            bar.date = "range";
            follow();
        };
        ADIFOnAction(a, changed);
        ADIFOnAction(b, changed);
        row = [NSStackView stackViewWithViews:@[ ADIFLabel(@"From:"), a, ADIFLabel(@"To:"), b ]];
        help = T(@"The QSOs from the first day to the last, both included (UTC, as QSO_DATE has them).");
        changed();
    } else {
        auto field = [](NSString *ident, double value) {
            NSTextField *t = ADIFTextField(@"", 72);
            t.identifier = ident;
            if (value >= 0) t.stringValue = [NSString stringWithFormat:@"%g", value];
            return t;
        };
        NSTextField *a = field(@"table.filter.km.from", bar.rangeFrom), *b = field(@"table.filter.km.to", bar.rangeTo);
        a.placeholderString = @"0";
        b.placeholderString = @"…";
        __weak NSTextField *wa = a, *wb = b;
        auto read = [](NSTextField *t) { return t.stringValue.length ? std::max(0.0, t.stringValue.doubleValue) : -1.0; };
        for (NSTextField *t in @[ a, b ])
            ui::observe(NSControlTextDidChangeNotification, t, t, ^(NSNotification *) {
                bar.rangeFrom = read(wa), bar.rangeTo = read(wb);
                bar.distance = "range";
                follow();
            });
        row = [NSStackView stackViewWithViews:@[ ADIFLabel(@"From:"), a, ADIFLabel(@"To:"), b, [NSTextField labelWithString:miles() ? @"mi" : @"km"] ]];
        help = T(@"The QSOs at least the first distance away and at most the second; leave either empty for no limit.");
        bar.distance = "range";
        follow();
    }
    row.spacing = 8;
    NSTextField *note = [NSTextField wrappingLabelWithString:help];
    note.font = theme::small();
    note.textColor = theme::faint();
    NSStackView *stack = [NSStackView stackViewWithViews:@[ note, row ]];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.spacing = 10;
    stack.edgeInsets = NSEdgeInsetsMake(14, 14, 14, 14);
    stack.identifier = kind == kDate ? @"table.filter.dates" : @"table.filter.km";
    [note.widthAnchor constraintEqualToAnchor:row.widthAnchor].active = YES;
    [bar.rangePopover close];
    bar.rangePopover = ui::popover(NSPopoverBehaviorTransient, stack);
    NSView *anchor = from.window ? from : bar.row;
    [bar.rangePopover showRelativeToRect:anchor.bounds ofView:anchor preferredEdge:NSRectEdgeMaxY];
}

}  // namespace

namespace logtable::internal {

NSArray<NSView *> *makeFilterBar() {
    NSMutableArray *controls = [NSMutableArray array];
    for (NSInteger k = 0; k < kKinds; ++k) [controls addObject:makeControl((Kind)k)];
    bar.controls = controls;
    bar.more = ui::smallButton(@"More Filters…", @"The filters the frame has no room for: program, country, grid, zone, distance, power "
                                                 @"and problems", ^{ showMore(); });
    bar.more.identifier = @"table.filter.more";
    bar.more.hidden = YES;
    bar.clear = ui::smallButton(@"Clear", @"Show every QSO again: no filter but the search", ^{ clearFilters(); });
    bar.clear.identifier = @"table.filter.clear";
    bar.clear.enabled = NO;
    for (NSButton *b in @[ bar.more, bar.clear ]) {
        b.controlSize = NSControlSizeSmall;
        b.font = theme::small();
    }
    return [controls arrayByAddingObjectsFromArray:@[ bar.more, bar.clear ]];
}

void filterBarPlaced(NSView *row) {
    bar.row = row;
    row.postsFrameChangedNotifications = YES;
    ui::observe(NSViewFrameDidChangeNotification, row, row, ^(NSNotification *) {
        dispatch_async(dispatch_get_main_queue(), ^{ place(); });  // after the layout that moved it
    });
    // The units changed: the distances' titles and limits follow.
    ui::observe(ADIFSettingChangedNotification, nil, row, ^(NSNotification *note) {
        if (settings::changed(note, {&settings::mapListUnits.spec})) follow();
    });
    place();
}

NSArray<NSView *> *filterBarRows() {
    NSMutableArray *rows = [NSMutableArray array];
    for (NSInteger k = 0; k < kFirstSecondary && k < (NSInteger)bar.controls.count; ++k) [rows addObject:bar.controls[(NSUInteger)k]];
    if (bar.clear) [rows addObject:bar.clear];
    return rows;
}

void filtersShownChanged() { place(); }

std::vector<bool> filterRowsFor(std::string_view text, const adif::LintResult &r) {
    bar.factsFresh = false;
    if (table.filter.count() == 0) return {};
    adif::MapContext context;
    context.countries = &ADIFCountries();
    context.parks = &ADIFPotaParks();
    bar.facts = lf::facts(text, r, context, hunt::homeGrid());
    bar.factsFresh = true;
    settle();
    std::vector<bool> out(bar.facts.size(), false);
    for (size_t i = 0; i < out.size(); ++i) out[i] = lf::matches(table.filter, bar.facts[i]);
    return out;
}

namespace {

// The bar's control for a bar of the Summary, and its choice there; kKinds when it has none (Filter::pick). Modes have none: the
// Mode filter's SSB takes USB and LSB too, the Summary counts them apart.
std::pair<Kind, std::string> controlFor(const std::string &what, const std::string &name) {
    if (what == "bands") return {kBand, name};
    if (what == "entities") return {kCountry, name};
    if (what == "cqzones") return {kZone, "c" + name};
    if (what == "ituzones") return {kZone, "i" + name};
    if (what == "grids") return {kGrid, name};
    if (what == "years") return {kDate, name + "0101-" + name + "1231"};
    if (what == "months") return {kDate, name + "01-" + name + "31"};  // compared as text: the 31st ends every month
    if (what == "confirmed" && name != "qrz")
        return {kConfirmation, std::to_string((int)(name == "lotw" ? lf::Confirmation::lotw : name == "eqsl" ? lf::Confirmation::eqsl : lf::Confirmation::card))};
    return {kKinds, ""};
}

// The last day of a month of the filter's text dates ("20260231" is no day): for the date pickers and the bar's own text.
NSDate *dayOf(const std::string &d, bool last) {
    NSCalendar *utc = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    utc.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
    NSDateComponents *c = [[NSDateComponents alloc] init];
    c.year = std::stoi(d.substr(0, 4)), c.month = std::stoi(d.substr(4, 2)) + (last ? 1 : 0), c.day = last ? 0 : 1;  // day 0: the one before
    return [utc dateFromComponents:c];
}

}  // namespace

bool barFiltered(const std::string &what, const std::string &name) {
    const auto [kind, key] = controlFor(what, name);
    const lf::Filter &f = table.filter;
    if (kind == kKinds) return f.pickWhat == what && f.pick == name;
    if (kind == kGrid) return f.grid == key;
    if (kind == kDate)
        return bar.date == "range" && f.from == key.substr(0, 8) && f.to == ADIFStd(day(dayOf(key.substr(9), true)));
    return keyOf(kind) == key;
}

void filterToBar(const std::string &what, const std::string &name) {
    const auto [kind, key] = controlFor(what, name);
    const bool off = barFiltered(what, name);
    if (kind == kKinds) {
        table.filter.pickWhat = off ? "" : what, table.filter.pick = off ? "" : name;
    } else if (kind == kGrid) {
        table.filter.grid = off ? "" : key;
    } else if (kind == kDate) {
        bar.date = off ? "" : "range";
        if (!off) bar.dateFrom = dayOf(key, false), bar.dateTo = dayOf(key.substr(9), true);
    } else {
        return choose(kind, off ? "" : key, nil);
    }
    follow();
}

void clearFilters() {
    table.filter = lf::Filter();
    bar.date.clear(), bar.distance.clear();
    [bar.rangePopover close];
    follow();
}

const std::vector<lf::Facts> &tableFacts() { return facts(); }

void findIncomplete() {
    table.filter.problems = lf::Problems::incomplete;
    if (table.w && !table.w.filtersShown) {
        table.w.filtersShown = YES;
        settings::tableFiltersHidden.set(false);
        place();
    }
    follow();
}

}  // namespace logtable::internal
