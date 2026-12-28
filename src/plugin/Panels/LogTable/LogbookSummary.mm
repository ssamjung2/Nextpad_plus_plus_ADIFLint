// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Logbook's Summary (LogTableInternal.h): blocks over one another, each a count of the QSOs shown (adif_logcounts.h) as bars,
// numbers or a table. A click on a bar filters the table to it, again undoes it; the right-click menu adds, removes, moves, sorts and
// copies them. VoiceOver reads each block as a group with an element for each row.
//
// Settings:    tableSummary ("bands:table:most": a block, its form and sort when not its own).
// Identifiers: table.summary (the page), table.summary.<block>; the menu's table.summary.{add,form,sort}.<name>,
//              table.summary.{up,down,remove,picture,text,standard}, table.summary.year.<year>.
#import "Panels/LogTable/LogTableInternal.h"
#import "Foundation/Clipboard.h"
#import "Foundation/L10n.h"
#import "Foundation/SettingChanged.h"
#import "Foundation/Strings.h"
#import "Services/Country.h"
#import "UI/Charts.h"
#import "UI/Controls.h"
#import "UI/Theme.h"
#include "adif_logcounts.h"
#include "adif_parks.h"
#include "adif_settings.h"

#include <algorithm>
#include <cmath>
#include <map>
#include <set>

using namespace adifhost;
using namespace logtable::internal;
namespace lc = adif::logcounts;
namespace lf = adif::logfilter;

namespace {

// What a block is made of: counts of one kind (keysOf's), or its own (tiles, columns, a heat grid, a small table).
enum class Kind { counts, glance, overTime, hours, newOnes, distance };
struct BlockDef {
    const char *what, *title;
    Kind kind;
    bool ordered;  // comes in its own order (bands, zones, years), not most first
};
const BlockDef kBlocks[] = {
    {"glance", N_("At a glance"), Kind::glance, false},      {"confirmed", N_("Confirmed by"), Kind::counts, true},
    {"overtime", N_("QSOs over time"), Kind::overTime, true}, {"bands", N_("Bands"), Kind::counts, true},
    {"entities", N_("Entities"), Kind::counts, false},       {"modes", N_("Modes"), Kind::counts, false},
    {"continents", N_("Continents"), Kind::counts, false},   {"states", N_("US States"), Kind::counts, false},
    {"cqzones", N_("CQ Zones"), Kind::counts, false},        {"ituzones", N_("ITU Zones"), Kind::counts, false},
    {"grids", N_("Grid Squares"), Kind::counts, false},      {"years", N_("Years"), Kind::counts, true},
    {"hours", N_("Hours of the Day"), Kind::hours, true},    {"new", N_("New Ones"), Kind::newOnes, true},
    {"distance", N_("Distance"), Kind::distance, true},      {"activations", N_("Activations"), Kind::counts, false},
    {"contests", N_("Contests"), Kind::counts, false},       {"satellites", N_("Satellites"), Kind::counts, false},
    {"calls", N_("Stations Worked Most"), Kind::counts, false},
};

const BlockDef *blockDef(const std::string &what) {
    for (const BlockDef &d : kBlocks)
        if (what == d.what) return &d;
    return nullptr;
}

// A block as arranged: its form (bars, numbers, table) and whether it is most first.
struct Arranged {
    const BlockDef *def;
    std::string form;
    bool most;
};

std::vector<Arranged> arrangement() {
    std::vector<Arranged> out;
    for (const std::string &item : settings::tableSummary.items()) {
        std::vector<std::string> parts = settings::splitItems(item, ':');
        const BlockDef *d = parts.empty() ? nullptr : blockDef(parts[0]);
        if (!d || std::any_of(out.begin(), out.end(), [&](const Arranged &a) { return a.def == d; })) continue;
        Arranged a{d, "bars", !d->ordered};
        for (size_t i = 1; i < parts.size(); ++i) {
            if (parts[i] == "numbers" || parts[i] == "table") a.form = parts[i];
            if (parts[i] == "most" || parts[i] == "order") a.most = parts[i] == "most";
        }
        out.push_back(a);
    }
    return out;
}

void keep(const std::vector<Arranged> &blocks) {
    std::vector<std::string> items;
    for (const Arranged &a : blocks) {
        std::string item = a.def->what;
        if (a.form != "bars") item += ":" + a.form;
        if (a.most == a.def->ordered) item += a.most ? ":most" : ":order";
        items.push_back(item);
    }
    if (items.empty()) items.push_back("none");  // empty would read as its default
    settings::tableSummary.setItems(items);
}

// One row, column or square of a block: what it counts under (a click filters to it), how it reads, how many.
struct Item {
    std::string name, shown;
    size_t n = 0;
};

// A block worked out, ready to draw.
struct Shown {
    Arranged as;
    std::string what;                             // its items' kind for the filter ("months" in QSOs over time)
    std::string note;                             // at the heading's right
    std::vector<Item> items;
    size_t total = 0;                             // the QSOs shown, for the percentages
    std::string picked;                           // the item the table is filtered to
    std::vector<std::vector<std::string>> cells;  // a table of its own, its headings first (New Ones, Distance, At a glance)
};

// Where a click does something, or the pointer has something to read.
struct Mark {
    enum Does { nothing, filters, expands, years } does = nothing;
    NSRect rect;
    std::string name, said;
};

struct State {
    NSView *page = nil;
    std::vector<bool> mask;        // the rows shown
    std::vector<bool> before;      // those shown before a bar was clicked: its block goes on showing every bar
    std::string pickedWhat, picked;
    std::set<std::string> longer;  // the blocks showing every row
    std::string year;              // QSOs over time's year; "" all
};
State state;

std::string percent(size_t n, size_t of) {
    if (!of || !n) return "0%";
    const double p = 100.0 * (double)n / (double)of;
    return p < 0.5 ? "<1%" : ADIFCount(p) + "%";
}

std::string qsosSaid(size_t n) { return adif::i18n::trp("{n} QSO", "{n} QSOs", (long long)n); }

std::string shownAs(const std::string &what, const std::string &name) {
    if (what == "entities") {
        static std::map<int, std::string> names;
        if (names.empty())
            for (const adif::CountryInfo &c : ADIFCountries().all()) names.emplace(c.dxcc, c.name);
        auto it = names.find(std::atoi(name.c_str()));
        return it == names.end() ? "DXCC " + name : it->second;
    }
    if (what == "continents") {
        static const std::map<std::string, const char *> names = {
            {"AF", N_("Africa")}, {"AN", N_("Antarctica")},    {"AS", N_("Asia")},          {"EU", N_("Europe")},
            {"OC", N_("Oceania")}, {"NA", N_("North America")}, {"SA", N_("South America")}};
        auto it = names.find(name);
        return it == names.end() ? name : adif::i18n::tr(it->second);
    }
    if (what == "confirmed") return name == "lotw" ? "LoTW" : name == "eqsl" ? "eQSL" : name == "qrz" ? "QRZ.com" : adif::i18n::tr("Card");
    if (what == "months") return name.substr(0, 4) + "-" + name.substr(4);
    if (what == "hours") {
        static const char *const kDays[] = {N_("Monday"), N_("Tuesday"), N_("Wednesday"), N_("Thursday"), N_("Friday"), N_("Saturday"), N_("Sunday")};
        const int hour = std::atoi(name.c_str() + 2);
        char hours[32];
        std::snprintf(hours, sizeof hours, "%02d:00\u2013%02d:00 UTC", hour, (hour + 1) % 24);
        return adif::i18n::tr(kDays[std::clamp(name[0] - '0', 0, 6)]) + " " + hours;
    }
    return name;
}

// The rows a block counts: those shown; for the kind of the bar clicked, those shown before it, so the other bars stay to click.
// Only while the table shows just what that click left (another filter, or the search, changed since: the rows shown).
const std::vector<bool> &rowsFor(const std::string &what, const std::vector<lf::Facts> &qsos, std::string *picked) {
    if (what != state.pickedWhat || state.picked.empty() || !barFiltered(what, state.picked) || state.before.size() != state.mask.size())
        return state.mask;
    for (size_t i = 0; i < state.mask.size() && i < qsos.size(); ++i) {
        bool has = false;
        if (state.before[i]) {
            const std::vector<std::string> under = lf::keysOf(what, qsos[i]);
            has = std::find(under.begin(), under.end(), state.picked) != under.end();
        }
        if (has != state.mask[i]) return state.mask;
    }
    *picked = state.picked;
    return state.before;
}

// The items of QSOs over time: the years, or the months when a year is chosen or the log spans two at most; none left out between.
std::vector<Item> overTime(const std::string &what, const std::vector<lc::Count> &counts) {
    std::map<std::string, size_t> by;
    for (const lc::Count &c : counts)
        if (state.year.empty() || c.key.compare(0, 4, state.year) == 0) by[c.key] = c.qsos;
    std::vector<Item> out;
    if (by.empty()) return out;
    const bool months = what == "months";
    int at = std::atoi(by.begin()->first.c_str()), last = std::atoi(by.rbegin()->first.c_str());
    if (months && !state.year.empty()) at = std::atoi(state.year.c_str()) * 100 + 1, last = at + 11;
    while (at <= last && out.size() < 200) {
        const std::string name = std::to_string(at);
        auto it = by.find(name);
        out.push_back({name, shownAs(what, name), it == by.end() ? 0 : it->second});
        at = months && at % 100 >= 12 ? (at / 100 + 1) * 100 + 1 : at + 1;
    }
    return out;
}

Shown workOut(const Arranged &as, const std::vector<lf::Facts> &qsos) {
    using adif::i18n::tr;
    Shown s;
    s.as = as;
    s.what = as.def->what;
    if (as.def->kind == Kind::overTime) {
        const std::vector<lc::Count> years = lc::countBy("years", qsos, state.mask);
        const bool span = years.size() > 2 || (years.size() == 2 && std::stoi(years[1].key) - std::stoi(years[0].key) > 1);
        s.what = state.year.empty() && span ? "years" : "months";
        s.note = (state.year.empty() ? tr("All Years") : state.year) + " \u25be";
    }
    const std::vector<bool> &rows = rowsFor(s.what, qsos, &s.picked);
    s.total = (size_t)std::count(rows.begin(), rows.end(), true);
    const size_t all = std::max(rows.size(), qsos.size());
    switch (as.def->kind) {
        case Kind::glance: {
            const lc::Summary sum = lc::summarize(qsos, rows);
            if (s.total < all) s.note = adif::i18n::trf("{n} of {total} shown", {{"n", ADIFCount((double)s.total)}, {"total", ADIFCount((double)all)}});
            s.cells = {{tr("QSOs"), ADIFCount((double)sum.qsos)},
                       {tr("calls"), ADIFCount((double)lc::countBy("calls", qsos, rows).size())},
                       {tr("entities"), ADIFCount((double)sum.entities.size())},
                       {tr("confirmed"), percent(sum.confirmed, sum.qsos)}};
            break;
        }
        case Kind::overTime: s.items = overTime(s.what, lc::countBy(s.what, qsos, rows)); break;
        case Kind::newOnes: {
            std::vector<lc::NewOnes> years = lc::newOnes(qsos, rows);
            s.cells = {{tr("Year"), tr("Entities"), tr("States"), tr("Squares")}};
            for (auto y = years.rbegin(); y != years.rend(); ++y)
                s.cells.push_back({y->year, ADIFCount((double)y->entities), ADIFCount((double)y->states), ADIFCount((double)y->grids)});
            if (years.empty()) s.cells.clear();
            break;
        }
        case Kind::distance: {
            const lc::Distances d = lc::distances(qsos, rows);
            if (d.longest < 0) break;
            const bool mi = settings::mapListUnits.get() == "mi";
            s.cells = {{}, {tr("Longest"), d.call + "  " + adif::distanceText(d.longest, mi)}, {tr("Average"), adif::distanceText(d.average, mi)}};
            if (d.unknown) s.cells.push_back({tr("Not known"), qsosSaid(d.unknown)});
            break;
        }
        case Kind::counts:
        case Kind::hours: {
            std::vector<lc::Count> counts = lc::countBy(s.what, qsos, rows);
            for (const lc::Count &c : counts) s.items.push_back({c.key, shownAs(s.what, c.key), c.qsos});
            if (s.what == "confirmed") {  // LoTW, eQSL, card, QRZ.com, each named though it has none
                std::vector<Item> four;
                for (const char *by : {"lotw", "eqsl", "card", "qrz"}) {
                    auto it = std::find_if(s.items.begin(), s.items.end(), [&](const Item &i) { return i.name == by; });
                    four.push_back(it != s.items.end() ? *it : Item{by, shownAs("confirmed", by), 0});
                }
                s.items = s.total ? four : std::vector<Item>();
            }
            if (s.what == "years") std::reverse(s.items.begin(), s.items.end());  // the newest first
            if (s.what == "entities" || s.what == "continents")
                std::sort(s.items.begin(), s.items.end(), [](const Item &a, const Item &b) { return a.shown < b.shown; });
            if (as.most && as.def->kind == Kind::counts)
                std::stable_sort(s.items.begin(), s.items.end(), [](const Item &a, const Item &b) { return a.n > b.n; });
            break;
        }
    }
    return s;
}

// A block as tab-separated text, its title first: for Copy as Text.
std::string asText(const Shown &s) {
    std::string out = adif::i18n::tr(s.as.def->title) + "\n";
    for (const auto &row : s.cells) {
        if (row.empty()) continue;
        for (size_t c = 0; c < row.size(); ++c) out += (c ? "\t" : "") + row[c];
        out += "\n";
    }
    for (const Item &i : s.items) out += i.shown + "\t" + std::to_string(i.n) + "\t" + percent(i.n, s.total) + "\n";
    return out;
}

void again();                                                      // the blocks worked out and laid out again
void barClicked(const std::string &what, const std::string &name);
NSMenu *menuFor(const std::string &what, NSView *block);           // the right-click menu; "" away from the blocks
void showYears(NSView *from, NSRect at);

}  // namespace

// A row of a block, for VoiceOver: read as "20m, 120 QSOs, 25%"; pressed, as a click on it.
@interface ADIFSummaryElement : NSAccessibilityElement
@property(nonatomic, weak) NSView *block;
@property(nonatomic) NSRect rect;
@property(nonatomic, copy) void (^press)(void);
@end
@implementation ADIFSummaryElement
- (NSRect)accessibilityFrame {
    NSView *v = self.block;
    return v.window ? [v.window convertRectToScreen:[v convertRect:self.rect toView:nil]] : NSZeroRect;
}
- (BOOL)accessibilityPerformPress {
    if (!self.press) return NO;
    self.press();
    return YES;
}
@end

// One block, drawn in one pass that also measures it and says where its marks are (as Log Summary's charts, Charts.mm).
@interface ADIFSummaryBlock : NSView
- (void)show:(const Shown &)shown;
- (CGFloat)heightFor:(CGFloat)width;
@end

@implementation ADIFSummaryBlock {
    Shown _s;
    std::vector<Mark> _marks;
    NSArray *_elements;
}

- (BOOL)isFlipped {
    return YES;
}

- (void)show:(const Shown &)shown {
    _s = shown;
    self.identifier = [@"table.summary." stringByAppendingString:ADIFString(_s.as.def->what)];
}

- (CGFloat)heightFor:(CGFloat)width {
    return [self paint:NO width:width];
}

- (void)setFrame:(NSRect)frame {
    [super setFrame:frame];
    [self paint:NO width:NSWidth(frame)];
    [self removeAllToolTips];
    for (size_t i = 0; i < _marks.size(); ++i) [self addToolTipRect:_marks[i].rect owner:self userData:(void *)(intptr_t)i];
    _elements = nil;
    self.needsDisplay = YES;
}

- (NSString *)view:(NSView *)view stringForToolTip:(NSToolTipTag)tag point:(NSPoint)point userData:(void *)data {
    const size_t i = (size_t)(intptr_t)data;
    return i < _marks.size() ? ADIFString(_marks[i].said) : @"";
}

- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    self.needsDisplay = YES;
}

- (void)drawRect:(NSRect)dirty {
    [self paint:YES width:NSWidth(self.bounds)];
}

- (CGFloat)paint:(BOOL)draw width:(CGFloat)width {
    using adif::i18n::tr;
    _marks.clear();
    const bool dark = charts::isDark(self);
    NSColor *ink = NSColor.labelColor, *quiet = theme::faint(), *blue = charts::series(dark);
    NSFont *plain = theme::small(), *figures = theme::digits(NSFont.smallSystemFontSize);
    // `align` -1 from x on, 1 up to x; cut with "…" at `most` points wide. Its width.
    auto text = [&](const std::string &str, CGFloat x, CGFloat y, NSFont *font, NSColor *colour, int align, CGFloat most) {
        NSMutableParagraphStyle *cut = [[NSMutableParagraphStyle alloc] init];
        cut.lineBreakMode = NSLineBreakByTruncatingTail;
        NSDictionary *attrs = @{NSFontAttributeName : font, NSForegroundColorAttributeName : colour, NSParagraphStyleAttributeName : cut};
        NSString *t = ADIFString(str);
        const NSSize size = [t sizeWithAttributes:attrs];
        const CGFloat w = std::min<CGFloat>(std::ceil(size.width), std::max<CGFloat>(most, 0));
        if (draw) [t drawInRect:NSMakeRect(align > 0 ? x - w : x, y, w, std::ceil(size.height)) withAttributes:attrs];
        return w;
    };
    auto widthOf = [&](const std::string &str, NSFont *font) { return std::ceil([ADIFString(str) sizeWithAttributes:@{NSFontAttributeName : font}].width); };
    auto hairline = [&](CGFloat y) {
        if (!draw) return;
        [theme::separator() setFill];
        NSRectFill(NSMakeRect(0, y, width, 1));
    };
    auto said = [&](const Item &i) { return i.shown + ": " + qsosSaid(i.n) + " (" + percent(i.n, _s.total) + ")"; };
    auto faded = [&](const Item &i, NSColor *c) { return _s.picked.empty() || _s.picked == i.name ? c : [c colorWithAlphaComponent:0.35]; };

    CGFloat y = 0;
    const CGFloat noteWide = _s.note.empty() ? 0 : widthOf(_s.note, theme::footnote());
    text(tr(_s.as.def->title), 0, y, theme::small(NSFontWeightSemibold), ink, -1, width - noteWide - 8);
    if (noteWide) {
        text(_s.note, width, y + 1, theme::footnote(), quiet, 1, width);
        if (_s.as.def->kind == Kind::overTime) _marks.push_back({Mark::years, NSMakeRect(width - noteWide - 4, y, noteWide + 4, 16), "", tr("Choose a year")});
    }
    y += 20;
    if (_s.items.empty() && _s.cells.empty()) {
        text(tr("None in the QSOs shown"), 0, y, plain, quiet, -1, width);
        return y + 18;
    }

    if (_s.as.def->kind == Kind::glance) {
        const CGFloat w = width / (CGFloat)_s.cells.size();
        for (size_t i = 0; i < _s.cells.size(); ++i) {
            text(_s.cells[i][1], w * i, y, theme::title2(NSFontWeightSemibold), ink, -1, w - 6);
            text(_s.cells[i][0], w * i, y + 22, theme::footnote(), quiet, -1, w - 6);
            _marks.push_back({Mark::nothing, NSMakeRect(w * i, y, w - 6, 36), "", _s.cells[i][1] + " " + _s.cells[i][0]});
        }
        return y + 38;
    }

    if (_s.as.def->kind == Kind::hours) {
        std::map<std::string, const Item *> by;
        size_t top = 1;
        for (const Item &i : _s.items) by[i.name] = &i, top = std::max(top, i.n);
        const CGFloat axis = 30, cellW = std::max<CGFloat>(3, (width - axis) / 24), cellH = 13;
        for (int d = 0; d < 7; ++d) {
            const std::string day = shownAs("hours", std::to_string(d) + "-0");
            text(ADIFStd([ADIFString(day.substr(0, day.find(' '))) substringToIndex:std::min<NSUInteger>(3, ADIFString(day.substr(0, day.find(' '))).length)]),
                 0, y, theme::footnote(), quiet, -1, axis - 4);
            for (int h = 0; h < 24; ++h) {
                const std::string name = std::to_string(d) + "-" + std::to_string(h);
                const NSRect cell = NSMakeRect(axis + h * cellW, y, cellW, cellH);
                auto it = by.find(name);
                if (draw) {
                    NSColor *fill = it == by.end() ? [theme::separator() colorWithAlphaComponent:0.12]
                                                   : faded(*it->second, charts::ramp((double)it->second->n / (double)top, dark));
                    [fill setFill];
                    [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(cell, 1, 1) xRadius:2 yRadius:2] fill];
                }
                if (it != by.end()) _marks.push_back({Mark::filters, cell, name, said(*it->second)});
            }
            y += cellH;
        }
        for (int h = 0; h < 24; h += 6) text(std::to_string(h), axis + h * cellW, y + 2, theme::footnote(), quiet, -1, 30);
        text("UTC", width, y + 2, theme::footnote(), quiet, 1, 40);
        return y + 18;
    }

    if (_s.as.def->kind == Kind::overTime && _s.as.form == "bars") {
        size_t top = 1, peak = 0;
        for (size_t i = 0; i < _s.items.size(); ++i)
            if (_s.items[i].n > _s.items[peak].n) peak = i;
        top = std::max<size_t>(1, _s.items[peak].n);
        const CGFloat plot = 64, step = width / (CGFloat)_s.items.size(), wide = std::min<CGFloat>(24, std::max<CGFloat>(1, step - 2));
        const CGFloat base = y + 14 + plot;
        for (size_t i = 0; i < _s.items.size(); ++i) {
            const Item &it = _s.items[i];
            const CGFloat h = it.n ? std::max<CGFloat>(2, plot * (CGFloat)it.n / (CGFloat)top) : 0, x = step * i + (step - wide) / 2;
            if (draw && h > 0) {
                [NSGraphicsContext saveGraphicsState];
                NSRectClip(NSMakeRect(x, base - h, wide, h));  // rounded at its top, square at the baseline
                const CGFloat r = std::min<CGFloat>({4, wide / 2, h});
                [faded(it, blue) setFill];
                [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x, base - h, wide, h + r) xRadius:r yRadius:r] fill];
                [NSGraphicsContext restoreGraphicsState];
            }
            if (i == peak) {
                const std::string n = ADIFCount((double)it.n);
                const CGFloat half = widthOf(n, theme::footnote()) / 2;
                text(n, std::clamp(x + wide / 2, half, std::max(half, width - half)) - half, base - h - 13, theme::footnote(), quiet, -1, 80);
            }
            _marks.push_back({it.n ? Mark::filters : Mark::nothing, NSMakeRect(step * i, y, step, 14 + plot), it.name, said(it)});
        }
        hairline(base);
        text(_s.items.front().shown, 0, base + 3, theme::footnote(), quiet, -1, width / 2);
        if (_s.items.size() > 1) text(_s.items.back().shown, width, base + 3, theme::footnote(), quiet, 1, width / 2);
        return base + 18;
    }

    if (!_s.cells.empty()) {  // a small table of its own
        const size_t columns = _s.cells.back().size();
        const CGFloat w = columns > 2 ? width / (CGFloat)columns : 0;
        for (size_t r = 0; r < _s.cells.size(); ++r) {
            const std::vector<std::string> &row = _s.cells[r];
            if (row.empty()) continue;
            NSFont *font = r ? figures : theme::footnote(NSFontWeightSemibold);
            text(row[0], 0, y, font, r ? ink : quiet, -1, columns > 2 ? w : width * 0.4);
            for (size_t c = 1; c < row.size(); ++c) text(row[c], columns > 2 ? w * (c + 1) : width, y, font, r ? ink : quiet, 1, columns > 2 ? w - 4 : width * 0.6);
            if (r) {
                std::string line = row[0];
                for (size_t c = 1; c < row.size(); ++c) line += (c > 1 ? ", " : ": ") + row[c] + (columns > 2 ? " " + _s.cells[0][c] : "");
                _marks.push_back({Mark::nothing, NSMakeRect(0, y, width, 17), "", line});
            }
            y += 17;
            if (!r) hairline(y - 2);
        }
        return y;
    }

    // Counts, as bars, numbers or a table: the first few, then how many more.
    const size_t few = _s.as.most ? 6 : 16;
    const bool all = state.longer.count(_s.as.def->what) || _s.items.size() <= few + 1;  // no "1 more"
    const size_t shown = all ? _s.items.size() : few;
    if (_s.as.form == "numbers") {
        CGFloat x = 0;
        for (size_t i = 0; i < shown; ++i) {
            const Item &it = _s.items[i];
            const std::string n = ADIFCount((double)it.n);
            const CGFloat nameWide = std::min(widthOf(it.shown, plain), width * 0.7), wide = nameWide + 4 + widthOf(n, figures);
            if (x > 0 && x + wide > width) x = 0, y += 18;
            text(it.shown, x, y, plain, faded(it, quiet), -1, nameWide);
            text(n, x + nameWide + 4, y, figures, faded(it, ink), -1, 80);
            _marks.push_back({it.n ? Mark::filters : Mark::nothing, NSMakeRect(x - 3, y - 1, wide + 6, 17), it.name, said(it)});
            x += wide + 14;
        }
        y += 18;
    } else {
        const bool table = _s.as.form == "table", percents = table || _s.what == "confirmed";
        const CGFloat rowH = table ? 17 : 19;
        if (table) {
            text(tr("QSOs"), width - 44, y, theme::footnote(NSFontWeightSemibold), quiet, 1, 80);
            text("%", width, y, theme::footnote(NSFontWeightSemibold), quiet, 1, 40);
            y += 16;
            hairline(y - 2);
        }
        CGFloat label = 0, number = 0;
        size_t top = 1;
        for (size_t i = 0; i < shown; ++i) {
            label = std::max(label, widthOf(_s.items[i].shown, plain));
            number = std::max(number, widthOf(ADIFCount((double)_s.items[i].n), figures));
            top = std::max(top, _s.items[i].n);
        }
        const CGFloat right = percents ? 44 : 0;
        label = table ? width - right - number - 8 : std::min(label, std::floor(width * 0.4));
        const CGFloat from = label + 8, room = std::max<CGFloat>(8, width - right - number - 8 - from);
        for (size_t i = 0; i < shown; ++i) {
            const Item &it = _s.items[i];
            text(it.shown, 0, y + 1, plain, faded(it, ink), -1, label);
            text(ADIFCount((double)it.n), width - right, y + 1, figures, faded(it, ink), 1, 80);
            if (percents) text(percent(it.n, _s.total), width, y + 1, figures, quiet, 1, 40);
            if (draw && !table && it.n) {  // square at its start, rounded at its end
                const NSRect bar = NSMakeRect(from, y + 4, std::max<CGFloat>(2, room * (CGFloat)it.n / (CGFloat)top), 10);
                const CGFloat r = std::min<CGFloat>(4, NSWidth(bar) / 2);
                [NSGraphicsContext saveGraphicsState];
                NSRectClip(bar);
                [faded(it, blue) setFill];
                [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(NSMinX(bar) - r, NSMinY(bar), NSWidth(bar) + r, 10) xRadius:r yRadius:r] fill];
                [NSGraphicsContext restoreGraphicsState];
            }
            _marks.push_back({it.n ? Mark::filters : Mark::nothing, NSMakeRect(0, y, width, rowH), it.name, said(it)});
            y += rowH;
        }
    }
    if (!all || (state.longer.count(_s.as.def->what) && _s.items.size() > few + 1)) {
        const std::string more = all ? tr("Show Fewer") : adif::i18n::trf("{n} more\u2026", {{"n", ADIFCount((double)(_s.items.size() - shown))}});
        const CGFloat w = text(more, 0, y + 1, plain, NSColor.linkColor, -1, width);
        _marks.push_back({Mark::expands, NSMakeRect(0, y, w + 4, 17), "", all ? tr("Show Fewer") : tr("Show them all")});
        y += 18;
    }
    return y;
}

- (void)does:(const Mark &)mark {
    const std::string what = _s.as.def->what;
    switch (mark.does) {
        case Mark::filters: barClicked(_s.what, mark.name); break;
        case Mark::expands:
            if (!state.longer.erase(what)) state.longer.insert(what);
            again();
            break;
        case Mark::years: showYears(self, mark.rect); break;
        case Mark::nothing: break;
    }
}

- (void)mouseDown:(NSEvent *)event {  // a click is done as the button comes up
}
- (void)mouseUp:(NSEvent *)event {
    const NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    for (const Mark &m : std::vector<Mark>(_marks))  // a copy: what it does lays the block out again
        if (NSPointInRect(p, m.rect)) return [self does:m];
}
- (void)resetCursorRects {
    for (const Mark &m : _marks)
        if (m.does != Mark::nothing) [self addCursorRect:m.rect cursor:NSCursor.pointingHandCursor];
}
- (NSMenu *)menuForEvent:(NSEvent *)event {
    return menuFor(_s.as.def->what, self);
}

- (std::string)text {
    return asText(_s);
}

- (BOOL)isAccessibilityElement {
    return YES;
}
- (NSAccessibilityRole)accessibilityRole {
    return NSAccessibilityGroupRole;
}
- (NSString *)accessibilityLabel {
    return ADIFString(adif::i18n::tr(_s.as.def->title) + (_s.note.empty() ? "" : ", " + _s.note));
}
- (NSArray *)accessibilityChildren {
    if (_elements) return _elements;
    NSMutableArray *all = [NSMutableArray array];
    for (const Mark &m : _marks) {
        ADIFSummaryElement *e = [[ADIFSummaryElement alloc] init];
        e.accessibilityParent = self;
        e.accessibilityRole = m.does == Mark::nothing ? NSAccessibilityStaticTextRole : NSAccessibilityButtonRole;
        e.accessibilityLabel = ADIFString(m.said);
        e.accessibilitySelected = m.does == Mark::filters && !_s.picked.empty() && m.name == _s.picked;
        e.block = self;
        e.rect = m.rect;
        const Mark mark = m;
        __weak ADIFSummaryBlock *weak = self;
        if (m.does != Mark::nothing) e.press = ^{ [weak does:mark]; };
        [all addObject:e];
    }
    return _elements = all;
}
- (BOOL)accessibilityPerformShowMenu {
    [menuFor(_s.as.def->what, self) popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, 18) inView:self];
    return YES;
}

@end

// The page: the blocks from its top, each as high as it needs at the page's width; then a line saying how to change them.
@interface ADIFSummaryPage : NSView
- (void)fill;
@end
@implementation ADIFSummaryPage {
    CGFloat _height, _width;
    NSTextField *_hint;
}
- (BOOL)isFlipped {
    return YES;
}
- (NSSize)intrinsicContentSize {
    return NSMakeSize(NSViewNoIntrinsicMetric, _height);
}
- (void)fill {
    const std::vector<lf::Facts> &qsos = tableFacts();
    for (NSView *v in self.subviews.copy)
        if (v != _hint) [v removeFromSuperview];
    for (const Arranged &a : arrangement()) {
        ADIFSummaryBlock *b = [[ADIFSummaryBlock alloc] initWithFrame:NSZeroRect];
        [b show:workOut(a, qsos)];
        [self addSubview:b];
    }
    if (!_hint) {
        _hint = [NSTextField wrappingLabelWithString:T(@"Click a bar to filter the table to it. Right-click to add, change or move the blocks.")];
        _hint.font = theme::footnote();
        _hint.textColor = theme::faint();
        _hint.selectable = NO;
        _hint.identifier = @"table.summary.hint";
        [self addSubview:_hint];
    }
    [self arrange];
}
- (void)arrange {
    _width = NSWidth(self.bounds);
    const CGFloat margin = theme::kMargin, w = std::max<CGFloat>(120, _width - 2 * margin);
    CGFloat y = 2;
    for (NSView *v in self.subviews) {
        if (v == _hint) continue;
        ADIFSummaryBlock *b = (ADIFSummaryBlock *)v;
        const CGFloat h = [b heightFor:w];
        b.frame = NSMakeRect(margin, y, w, h);
        y += h + 14;
    }
    const CGFloat h = std::ceil([_hint.cell cellSizeForBounds:NSMakeRect(0, 0, w, 1000)].height);
    _hint.frame = NSMakeRect(margin, y, w, h);
    y += h;
    if (std::fabs(y - _height) > 0.5) _height = y, [self invalidateIntrinsicContentSize];
}
- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    if (_hint && size.width != _width) [self arrange];
}
- (NSMenu *)menuForEvent:(NSEvent *)event {
    return menuFor("", nil);
}
@end

namespace {

void again() { [(ADIFSummaryPage *)state.page fill]; }

void barClicked(const std::string &what, const std::string &name) {
    if (barFiltered(what, name)) {
        state.pickedWhat.clear(), state.picked.clear();
    } else {
        std::string now;
        const std::vector<bool> rows = rowsFor(what, tableFacts(), &now);  // another bar of the same block: the rows before both
        state.before = rows;
        state.pickedWhat = what, state.picked = name;
    }
    filterToBar(what, name);
}

void showYears(NSView *from, NSRect at) {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
    menu.autoenablesItems = NO;
    auto add = [&](NSString *title, const std::string &year) {
        NSMenuItem *mi = [menu addItemWithTitle:title action:nil keyEquivalent:@""];
        mi.identifier = [@"table.summary.year." stringByAppendingString:year.empty() ? @"all" : ADIFString(year)];
        mi.state = state.year == year ? NSControlStateValueOn : NSControlStateValueOff;
        ADIFBlockMenuItem(mi, ^{
            state.year = year;
            again();
        });
    };
    add(T(@"All Years"), "");
    const std::vector<lc::Count> years = lc::countBy("years", tableFacts(), state.mask);
    for (auto y = years.rbegin(); y != years.rend(); ++y) add(ADIFString(y->key), y->key);
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(NSMinX(at), NSMaxY(at)) inView:from];
}

NSMenu *menuFor(const std::string &what, NSView *block) {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
    menu.autoenablesItems = NO;
    const std::vector<Arranged> now = arrangement();
    const auto here = std::find_if(now.begin(), now.end(), [&](const Arranged &a) { return what == a.def->what; });
    const size_t at = (size_t)(here - now.begin());
    auto item = [](NSMenu *in, NSString *title, const std::string &ident, bool on, void (^does)(void)) {
        NSMenuItem *mi = [in addItemWithTitle:title action:nil keyEquivalent:@""];
        mi.identifier = [@"table.summary." stringByAppendingString:ADIFString(ident)];
        mi.state = on ? NSControlStateValueOn : NSControlStateValueOff;
        ADIFBlockMenuItem(mi, does);
        return mi;
    };
    auto submenu = [&](NSString *title) {
        NSMenuItem *holder = [menu addItemWithTitle:title action:nil keyEquivalent:@""];
        holder.submenu = [[NSMenu alloc] initWithTitle:title];
        holder.submenu.autoenablesItems = NO;
        return holder.submenu;
    };
    NSMenu *add = submenu(T(@"Add"));
    for (const BlockDef &d : kBlocks) {
        if (std::any_of(now.begin(), now.end(), [&](const Arranged &a) { return a.def == &d; })) continue;
        const BlockDef *def = &d;
        item(add, ADIFString(adif::i18n::tr(d.title)), std::string("add.") + d.what, false, ^{  // under the block clicked, else last
            std::vector<Arranged> blocks = arrangement();
            blocks.insert(blocks.begin() + (std::ptrdiff_t)std::min(at + 1, blocks.size()), Arranged{def, "bars", !def->ordered});
            keep(blocks);
        });
    }
    if (!add.numberOfItems) menu.itemArray.firstObject.enabled = NO;
    if (here != now.end()) {
        auto change = [&](NSMenu *in, NSString *title, const std::string &ident, bool on, void (^does)(std::vector<Arranged> &blocks)) {
            return item(in, title, ident, on, ^{
                std::vector<Arranged> blocks = arrangement();
                if (at < blocks.size() && what == blocks[at].def->what) does(blocks), keep(blocks);
            });
        };
        const Kind kind = here->def->kind;
        if (kind == Kind::counts || kind == Kind::overTime) {
            NSMenu *form = submenu(T(@"Show as"));
            const std::pair<const char *, NSString *> forms[] = {{"bars", T(@"Bars")}, {"numbers", T(@"Numbers##form")}, {"table", T(@"Table")}};
            for (const auto &entry : forms) {
                const std::string to = entry.first;
                change(form, entry.second, "form." + to, here->form == to, ^(std::vector<Arranged> &blocks) { blocks[at].form = to; });
            }
        }
        if (kind == Kind::counts) {
            NSMenu *sort = submenu(T(@"Sort"));
            change(sort, T(@"Most First"), "sort.most", here->most, ^(std::vector<Arranged> &blocks) { blocks[at].most = true; });
            change(sort, T(@"In Order"), "sort.order", !here->most, ^(std::vector<Arranged> &blocks) { blocks[at].most = false; });
        }
        [menu addItem:NSMenuItem.separatorItem];
        change(menu, T(@"Move Up"), "up", false, ^(std::vector<Arranged> &blocks) { std::swap(blocks[at], blocks[at - 1]); }).enabled = at > 0;
        change(menu, T(@"Move Down"), "down", false, ^(std::vector<Arranged> &blocks) { std::swap(blocks[at], blocks[at + 1]); }).enabled =
            at + 1 < now.size();
        change(menu, TF(@"Remove “{name}”", @{@"name" : ADIFString(adif::i18n::tr(here->def->title))}), "remove", false,
               ^(std::vector<Arranged> &blocks) { blocks.erase(blocks.begin() + (std::ptrdiff_t)at); });
        [menu addItem:NSMenuItem.separatorItem];
        __weak NSView *weak = block;
        item(menu, T(@"Copy as Picture"), "picture", false, ^{
            NSView *v = weak;
            NSBitmapImageRep *rep = v ? [v bitmapImageRepForCachingDisplayInRect:v.bounds] : nil;
            if (!rep) return;
            [NSGraphicsContext saveGraphicsState];  // on the window's colour: the block draws none of its own
            NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
            [v.effectiveAppearance performAsCurrentDrawingAppearance:^{
                [NSColor.windowBackgroundColor setFill];
                NSRectFill(v.bounds);
            }];
            [NSGraphicsContext restoreGraphicsState];
            [v cacheDisplayInRect:v.bounds toBitmapImageRep:rep];
            NSPasteboard *pb = clipboard::pasteboard();
            [pb clearContents];
            [pb setData:[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] forType:NSPasteboardTypePNG];
        });
        item(menu, T(@"Copy as Text"), "text", false, ^{
            ADIFSummaryBlock *b = (ADIFSummaryBlock *)weak;
            if (!b) return;
            NSPasteboard *pb = clipboard::pasteboard();
            [pb clearContents];
            [pb setString:ADIFString([b text]) forType:NSPasteboardTypeString];
        });
    }
    [menu addItem:NSMenuItem.separatorItem];
    item(menu, T(@"Standard Summary"), "standard", false, ^{ settings::tableSummary.set(""); });
    return menu;
}

}  // namespace

namespace logtable::internal {

NSView *makeSummary() {
    if (!state.page) {
        state.page = [[ADIFSummaryPage alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)];
        state.page.identifier = @"table.summary";
    }
    return state.page;
}

void fillSummary(const std::vector<bool> &shown) {
    state.mask = shown;
    if (!state.year.empty()) {  // a year the rows shown no longer have, unless a bar of it is what filters them
        const std::vector<lc::Count> years = lc::countBy("years", tableFacts(), state.mask);
        if (std::none_of(years.begin(), years.end(), [](const lc::Count &c) { return c.key == state.year; })) state.year.clear();
    }
    again();
}

}  // namespace logtable::internal
