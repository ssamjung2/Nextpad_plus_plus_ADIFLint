// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Logbook's Awards (LogTableInternal.h): a section for this log's awards, counted from the QSOs shown (adif_logcounts.h), and one
// for each site chosen (Services/AwardSites.h), each its own programme's. A click on an award of the log's filters the table to its
// QSOs, again undoes it. The right-click menu chooses the sources, the awards and their bands.
//
// Settings:    tableAwards ("auto": this log and each site set up), tableAwardsShown, tableAwardsBands.
// Identifiers: table.awards (the page), table.awards.<source>; the menu's table.awards.{source,shown,bands}.<name>,
//              table.awards.{missing,qsos,up,down,remove,refresh,page,window,accounts}.
#import "Panels/LogTable/LogTableInternal.h"
#import "Foundation/L10n.h"
#import "Foundation/Network.h"
#import "Foundation/Observe.h"
#import "Foundation/PluginHost.h"
#import "Foundation/SettingChanged.h"
#import "Foundation/Strings.h"
#import "Services/AwardSites.h"
#import "UI/Blocks.h"
#import "UI/Charts.h"
#import "UI/Controls.h"
#import "UI/Theme.h"
#include "adif_logcounts.h"
#include "adif_settings.h"

#include <algorithm>
#include <cmath>
#include <set>

using namespace adifhost;
using namespace logtable::internal;
namespace lc = adif::logcounts;
using adif::services::Award;

namespace {

const char *const kLog = "log";
// The sites in the order they come, each with its name here.
struct Source {
    size_t site;
    const char *title;
};
const Source kSources[] = {{awardsites::kLotw, N_("ARRL (LoTW credits)")},
                           {awardsites::kPota, N_("Parks on the Air")},
                           {awardsites::kQrz, N_("QRZ.com (estimated)")},
                           {awardsites::kClubsota, "ClubsOTA"},
                           {awardsites::kEqslInfo, "eQSL.info"}};
const Source *sourceOf(const std::string &id) {
    for (const Source &s : kSources)
        if (id == awardsites::site(s.site).id) return &s;
    return nullptr;
}
std::string titleOf(const std::string &id) {
    const Source *s = sourceOf(id);
    return adif::i18n::tr(s ? s->title : N_("From this log"));
}

// The log's awards, each with the name its line has.
struct LogAward {
    const char *id, *name;
    bool byBand;  // Each Band offers it
    const char *rule;  // what counts, in its tooltip
};
const LogAward kLogAwards[] = {
    {"dxcc", "DXCC", true, N_("DXCC entities; confirmed by LoTW or QSL card (ARRL takes no eQSL for DXCC)")},
    {"was", "WAS", true, N_("US states (DC counts for Maryland); confirmed by LoTW or QSL card")},
    {"waz", "WAZ", false, N_("CQ zones; confirmed by LoTW, QSL card or eQSL Authenticity Guaranteed (EQSL_AG)")},
    {"vucc", "VUCC", false, N_("Grid squares (4 characters) on this band; confirmed by LoTW or QSL card")},
    {"pota", N_("POTA parks"), false, N_("Parks hunted: POTA gives the credit from the activators' logs, so there is nothing to confirm")},
};
const LogAward &logAward(const std::string &id) {
    return *std::find_if(std::begin(kLogAwards), std::end(kLogAwards) - 1, [&](const LogAward &a) { return id == a.id; });
}

struct State {
    ADIFBlocksPage *page = nil;
    std::vector<bool> mask;           // the rows shown
    std::vector<bool> before;         // those shown before an award was clicked: its section goes on counting them
    std::string picked;
    std::set<std::string> opened;     // the lines whose Missing is open
    std::set<std::string> longer;     // the sites showing every award
};
State state;

// The sections: tableAwards, or (as it comes) this log and each site set up.
std::vector<std::string> sections() {
    std::vector<std::string> kept = settings::splitItems(settings::tableAwards.get(), ','), out;
    if (kept == std::vector<std::string>{"auto"}) {
        out.push_back(kLog);
        for (const Source &s : kSources)
            if (awardsites::setUp(s.site)) out.push_back(awardsites::site(s.site).id);
        return out;
    }
    for (const std::string &id : kept)
        if ((id == kLog || sourceOf(id)) && std::find(out.begin(), out.end(), id) == out.end()) out.push_back(id);
    return out;
}
void keepSections(std::vector<std::string> ids) {
    if (ids.empty()) ids.push_back("none");  // empty would read as its default
    settings::tableAwards.setItems(ids);
}
// A name in a list setting or out of it, the list in `all`'s order.
void toggle(const settings::Text &list, const std::string &name) {
    std::vector<std::string> now = settings::splitItems(list.get(), ','), out;
    const bool was = std::find(now.begin(), now.end(), name) != now.end();
    for (const LogAward &a : kLogAwards) {
        const bool on = std::find(now.begin(), now.end(), a.id) != now.end();
        if (name == a.id ? !was : on) out.push_back(a.id);
    }
    if (out.empty()) out.push_back("none");
    list.setItems(out);
}

// The rows the log's awards count: those shown; with an award of theirs clicked, those shown before it, so the others stay to
// click. Only while the table shows just what that click left.
const std::vector<bool> &rowsFor(const std::vector<adif::logfilter::Facts> &qsos) {
    if (state.picked.empty() || !barFiltered("awards", state.picked) || state.before.size() != state.mask.size()) return state.mask;
    adif::logfilter::Filter only;
    only.pickWhat = "awards", only.pick = state.picked;
    for (size_t i = 0; i < state.mask.size() && i < qsos.size(); ++i)
        if ((state.before[i] && adif::logfilter::matches(only, qsos[i])) != state.mask[i]) return state.mask;
    return state.before;
}

void again();
void awardClicked(const std::string &line);
NSMenu *menuFor(std::string section, std::string line);

enum Does { kNothing, kFilters, kMissing, kRefresh, kExpands, kSettings };

NSColor *track(bool dark) { return [NSColor.labelColor colorWithAlphaComponent:dark ? 0.16 : 0.10]; }
NSColor *workedColour(bool dark) { return theme::srgb(dark ? 0x256abf : 0x9ec5f4); }  // of the same blue, fainter: not confirmed yet
NSColor *confirmedColour(bool dark) { return dark ? theme::srgb(0x86b6ef) : charts::series(false); }

}  // namespace

// This log's awards: a bar each, its part confirmed over its part worked, on what the award takes.
@interface ADIFLogAwardsBlock : ADIFBlock
- (instancetype)initWithLines:(std::vector<lc::AwardLine>)lines picked:(std::string)picked;
@end
@implementation ADIFLogAwardsBlock {
    std::vector<lc::AwardLine> _lines;
    std::string _picked;
}
- (instancetype)initWithLines:(std::vector<lc::AwardLine>)lines picked:(std::string)picked {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;
    _lines = std::move(lines), _picked = std::move(picked);
    self.identifier = @"table.awards.log";
    return self;
}
- (NSString *)title {
    return ADIFString(titleOf(kLog));
}
- (CGFloat)paint:(const blocks::Pen &)pen {
    using adif::i18n::tr;
    using adif::i18n::trf;
    NSColor *ink = NSColor.labelColor, *quiet = theme::faint();
    pen.text(titleOf(kLog), 0, 0, theme::small(NSFontWeightSemibold), ink, -1, pen.width);
    pen.text(tr("the QSOs shown"), pen.width, 1, theme::footnote(), quiet, 1, pen.width / 2);
    CGFloat y = 20;
    // The two parts' colours, named once.
    CGFloat x = 0;
    for (const auto &[colour, name] : {std::pair<NSColor *, std::string>{confirmedColour(pen.dark), tr("confirmed")}, {workedColour(pen.dark), tr("worked")}}) {
        pen.bar(x, y + 3, 10, 8, colour);
        x += 14 + pen.text(name, x + 14, y, theme::footnote(), quiet, -1, 120) + 12;
    }
    y += 18;
    CGFloat label = 0;
    auto nameOf = [](const lc::AwardLine &l) {
        return tr(logAward(l.award).name) + (l.band.empty() ? "" : " " + (l.band == "SAT" ? tr("Satellite") : l.band));
    };
    for (const lc::AwardLine &l : _lines) label = std::max(label, blocks::widthOf(nameOf(l), theme::small()));
    label = std::min(label, std::floor(pen.width * 0.4));
    for (const lc::AwardLine &l : _lines) {
        const lc::Tally &t = l.tally;
        const CGFloat top = y, from = label + 8, room = std::max<CGFloat>(20, pen.width - from);
        const bool faded = !_picked.empty() && _picked != l.id;
        auto tone = [&](NSColor *c) { return faded ? [c colorWithAlphaComponent:0.35] : c; };
        pen.text(nameOf(l), 0, y, theme::small(), tone(ink), -1, label);
        if (!t.of) {  // open-ended (POTA's parks): a number, no bar
            const std::string worked = trf("{n} worked", {{"n", ADIFCount((double)t.worked)}});
            pen.text(worked, from, y + 1, theme::footnote(), tone(quiet), -1, room);
            [self mark:{NSMakeRect(0, top, pen.width, 18), nameOf(l) + ": " + worked + ". " + tr(logAward(l.award).rule), l.id,
                        t.worked ? kFilters : kNothing, _picked == l.id}];
            y += 22;
            continue;
        }
        const double whole = (double)std::max({t.of, t.worked, (size_t)1});  // past what it takes, the bar is what was worked
        pen.bar(from, y + 3, room, 10, tone(track(pen.dark)));
        if (t.worked) pen.bar(from, y + 3, std::max<CGFloat>(2, room * t.worked / whole), 10, tone(workedColour(pen.dark)));
        if (t.confirmed) pen.bar(from, y + 3, std::max<CGFloat>(2, room * t.confirmed / whole), 10, tone(confirmedColour(pen.dark)));
        const std::string said = trf("{n} confirmed", {{"n", ADIFCount((double)t.confirmed)}}) + " \u00b7 " +
                                 trf("{n} worked", {{"n", ADIFCount((double)t.worked)}}) + " \u00b7 " +
                                 trf("of {n}", {{"n", ADIFCount((double)t.of)}});
        pen.text(said, from, y + 15, theme::footnote(), tone(quiet), -1, room);
        y += 32;
        [self mark:{NSMakeRect(0, top, pen.width, 31), nameOf(l) + ": " + said + ". " + tr(logAward(l.award).rule), l.id, t.worked ? kFilters : kNothing, _picked == l.id}];
        if (l.missing.empty()) continue;
        const bool open = state.opened.count(l.id);
        std::string line = trf("Missing: {n}", {{"n", ADIFCount((double)l.missing.size())}});
        if (open) {
            std::string all;
            for (const std::string &m : l.missing) all += (all.empty() ? "" : ", ") + m;
            line = trf("Missing: {n}", {{"n", all}});
        }
        const CGFloat h = pen.wrapped((open ? "\u25be " : "\u25b8 ") + line, from, y - 2, theme::footnote(), tone(quiet), room);
        [self mark:{NSMakeRect(from, y - 2, room, h), nameOf(l) + ", " + line, l.id, kMissing, false}];
        y += h + 5;
    }
    if (_lines.empty()) pen.text(tr("None in the QSOs shown"), 0, y, theme::small(), quiet, -1, pen.width), y += 18;
    return y;
}
- (void)does:(const blocks::Mark &)mark {
    if (mark.does == kFilters) awardClicked(mark.name);
    if (mark.does == kMissing) {
        if (!state.opened.erase(mark.name)) state.opened.insert(mark.name);
        again();
    }
}
- (NSMenu *)menuAt:(const blocks::Mark *)at {
    return menuFor(kLog, at ? at->name : "");
}
@end

// A site's awards: those on the way a bar, those earned a rosette and the day.
@interface ADIFSiteAwardsBlock : ADIFBlock
- (instancetype)initWithSource:(const Source &)source;
@end
@implementation ADIFSiteAwardsBlock {
    size_t _site;
    std::string _id;
}
- (instancetype)initWithSource:(const Source &)source {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;
    _site = source.site;
    _id = awardsites::site(_site).id;
    self.identifier = [@"table.awards." stringByAppendingString:ADIFString(_id)];
    return self;
}
- (NSString *)title {
    return ADIFString(titleOf(_id));
}
- (CGFloat)paint:(const blocks::Pen &)pen {
    using adif::i18n::tr;
    using adif::i18n::trf;
    const awardsites::Site &s = awardsites::site(_site);
    NSColor *ink = NSColor.labelColor, *quiet = theme::faint();
    const std::string asked = s.loading ? tr("asking\u2026") : awardsites::answeredAt(s).empty() ? "" : awardsites::answeredAt(s) + " UTC";
    const std::string note = asked + (asked.empty() ? "" : "  ") + "\u21bb";
    const CGFloat noteWide = blocks::widthOf(note, theme::footnote());
    pen.text(titleOf(_id), 0, 0, theme::small(NSFontWeightSemibold), ink, -1, pen.width - noteWide - 8);
    pen.text(note, pen.width, 1, theme::footnote(), quiet, 1, pen.width);
    [self mark:{NSMakeRect(pen.width - noteWide - 4, 0, noteWide + 4, 17), trf("Ask {site} again", {{"site", s.name}}), "", kRefresh, false}];
    [self mark:{NSMakeRect(0, 0, pen.width - noteWide - 8, 17), tr(s.note) + (s.severity == 0 && !s.message.empty() ? " " + s.message : ""), "", kNothing, false}];
    CGFloat y = 20;
    std::string why = s.severity > 0 ? s.message : "";
    if (why.empty() && s.awards.empty() && !s.loading) why = ADIFOffline() ? ADIFStd(ADIFOfflineReason()) : tr("Nothing yet.");
    if (!why.empty()) {
        const CGFloat h = pen.wrapped(why, 0, y, theme::footnote(), s.severity >= 2 ? theme::warning() : quiet, pen.width);
        [self mark:{NSMakeRect(0, y, pen.width, h), why, "", s.severity == 1 ? kSettings : kNothing, false}];
        y += h + 6;
    }
    // Those earned or begun first, in the site's order; then those with nothing toward them.
    std::vector<Award> awards = s.awards;
    std::stable_partition(awards.begin(), awards.end(), [](const Award &a) { return a.earned || a.progress > 0 || a.percent > 0; });
    const size_t few = 8;
    const bool all = state.longer.count(_id) || s.awards.size() <= few + 1;
    const size_t shown = all ? s.awards.size() : few;
    static NSImage *rosette = [NSImage imageWithSystemSymbolName:@"rosette" accessibilityDescription:nil];
    for (size_t i = 0; i < shown; ++i) {
        const Award &a = awards[i];
        const bool measured = a.threshold > 0 && a.progress >= 0;
        const std::string name = a.name.empty() ? a.code : a.name;
        std::string said, day = a.earnedOn.substr(0, 10);
        if (measured) said = trf("{have} of {need}", {{"have", ADIFCount(a.progress)}, {"need", ADIFCount((double)a.threshold)}});
        else if (a.percent >= 0) said = ADIFCount(std::floor(a.percent)) + "%";
        else if (a.earned) said = day.empty() ? tr("Earned") : day;
        else said = tr("Not yet");
        const CGFloat saidWide = blocks::widthOf(said, theme::footnote()), indent = a.earned ? 18 : 0, top = y;
        if (a.earned && pen.draw) {
            NSImage *mark = [rosette imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:11 weight:NSFontWeightRegular]];
            NSImage *inked = [NSImage imageWithSize:NSMakeSize(12, 13) flipped:NO drawingHandler:^BOOL(NSRect r) {  // a template image draws black
                [mark drawInRect:r];
                [NSColor.labelColor setFill];
                NSRectFillUsingOperation(r, NSCompositingOperationSourceAtop);
                return YES;
            }];
            [inked drawInRect:NSMakeRect(1, y + 1, 12, 13) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1
                respectFlipped:YES hints:nil];
        }
        pen.text(name, indent, y, theme::small(), ink, -1, pen.width - indent - saidWide - 8);
        pen.text(said, pen.width, y + 1, theme::footnote(), quiet, 1, saidWide);
        y += 17;
        if (!a.earned && (measured || a.percent >= 0)) {
            const double part = std::clamp(measured ? a.progress / (double)a.threshold : a.percent / 100, 0.0, 1.0);
            pen.bar(0, y, pen.width, 6, track(pen.dark));
            pen.bar(0, y, pen.width * part, 6, confirmedColour(pen.dark));
            y += 11;
        }
        std::string words = name + ": " + said + (a.earned && measured ? ", " + tr("Earned") + (day.empty() ? "" : " " + day) : "");
        if (!a.description.empty()) words += ". " + a.description;
        [self mark:{NSMakeRect(0, top, pen.width, y - top), words, "", kNothing, false}];
    }
    if (s.awards.size() > few + 1) {
        const std::string more = all ? tr("Show Fewer") : trf("{n} more\u2026", {{"n", ADIFCount((double)(s.awards.size() - shown))}});
        const CGFloat w = pen.text(more, 0, y + 1, theme::small(), NSColor.linkColor, -1, pen.width);
        [self mark:{NSMakeRect(0, y, w + 4, 17), more, "", kExpands, false}];
        y += 18;
    }
    return y;
}
- (void)does:(const blocks::Mark &)mark {
    if (mark.does == kRefresh) awardsites::ask(_site);
    if (mark.does == kSettings) _site == awardsites::kPota ? openSettings(-1) : openAccount(_id);
    if (mark.does == kExpands) {
        if (!state.longer.erase(_id)) state.longer.insert(_id);
        again();
    }
}
- (NSMenu *)menuAt:(const blocks::Mark *)at {
    return menuFor(_id, "");
}
@end

namespace {

void again() {
    const std::vector<adif::logfilter::Facts> &qsos = tableFacts();
    NSMutableArray *made = [NSMutableArray array];
    for (const std::string &id : sections()) {
        if (const Source *s = sourceOf(id)) {
            [made addObject:[[ADIFSiteAwardsBlock alloc] initWithSource:*s]];
            continue;
        }
        const std::vector<bool> &rows = rowsFor(qsos);
        const std::string picked = !state.picked.empty() && barFiltered("awards", state.picked) ? state.picked : "";
        [made addObject:[[ADIFLogAwardsBlock alloc] initWithLines:lc::awardLines(qsos, rows, settings::splitItems(settings::tableAwardsShown.get(), ','), settings::splitItems(settings::tableAwardsBands.get(), ','))
                                                           picked:picked]];
    }
    [state.page setBlocks:made];
}

void awardClicked(const std::string &line) {
    if (barFiltered("awards", line)) {
        state.picked.clear();
    } else {
        const std::vector<bool> rows = rowsFor(tableFacts());  // another award: the rows before both
        state.before = rows;
        state.picked = line;
    }
    filterToBar("awards", line);
}

NSMenu *menuFor(std::string section, std::string line) {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
    menu.autoenablesItems = NO;
    auto item = [](NSMenu *in, NSString *title, const std::string &ident, bool on, void (^does)(void)) {
        NSMenuItem *mi = [in addItemWithTitle:title action:nil keyEquivalent:@""];
        mi.identifier = [@"table.awards." stringByAppendingString:ADIFString(ident)];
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
    const std::vector<std::string> now = sections();
    const auto here = std::find(now.begin(), now.end(), section);
    const size_t at = (size_t)(here - now.begin());
    // The sources, ticked while they show.
    NSMenu *add = submenu(T(@"Add Source"));
    auto source = [&](std::string id, NSString *title) {
        const bool on = std::find(now.begin(), now.end(), id) != now.end();
        item(add, title, "source." + id, on, ^{
            std::vector<std::string> ids = sections();
            auto it = std::find(ids.begin(), ids.end(), id);
            if (it != ids.end()) ids.erase(it);
            else ids.push_back(id);
            keepSections(ids);
        });
    };
    source(kLog, T(@"This Log"));
    for (const Source &s : kSources) source(awardsites::site(s.site).id, ADIFString(adif::i18n::tr(s.title)));
    [add addItem:NSMenuItem.separatorItem];
    item(add, T(@"Accounts…"), "accounts", false, ^{ openAccount("lotw"); });
    const Source *site = sourceOf(section);
    if (section == kLog) {
        NSMenu *shown = submenu(T(@"Awards Shown")), *bands = submenu(T(@"Each Band"));
        const std::vector<std::string> on = settings::splitItems(settings::tableAwardsShown.get(), ','), each = settings::splitItems(settings::tableAwardsBands.get(), ',');
        for (const LogAward &a : kLogAwards) {
            const std::string id = a.id;
            NSString *name = ADIFString(adif::i18n::tr(a.name));
            item(shown, name, "shown." + id, std::find(on.begin(), on.end(), id) != on.end(), ^{ toggle(settings::tableAwardsShown, id); });
            if (a.byBand) item(bands, name, "bands." + id, std::find(each.begin(), each.end(), id) != each.end(), ^{ toggle(settings::tableAwardsBands, id); });
        }
        [menu addItem:NSMenuItem.separatorItem];
        const bool open = state.opened.count("was") && state.opened.count("waz");
        item(menu, T(@"Show What Is Missing"), "missing", open, ^{
            if (open) state.opened.clear();
            else state.opened.insert({"was", "waz"});
            again();
        });
        const bool filtered = !line.empty() && barFiltered("awards", line);
        item(menu, T(@"Show These QSOs"), "qsos", filtered, ^{ awardClicked(line); }).enabled = !line.empty();
    }
    if (here != now.end()) {
        [menu addItem:NSMenuItem.separatorItem];
        auto move = ^(size_t a, size_t b) {
            std::vector<std::string> ids = sections();
            if (a < ids.size() && b < ids.size()) std::swap(ids[a], ids[b]), keepSections(ids);
        };
        item(menu, T(@"Move Up"), "up", false, ^{ move(at, at - 1); }).enabled = at > 0;
        item(menu, T(@"Move Down"), "down", false, ^{ move(at, at + 1); }).enabled = at + 1 < now.size();
        item(menu, TF(@"Remove “{name}”", @{@"name" : ADIFString(titleOf(section))}), "remove", false, ^{
            std::vector<std::string> ids = sections();
            ids.erase(std::remove(ids.begin(), ids.end(), section), ids.end());
            keepSections(ids);
        });
    }
    [menu addItem:NSMenuItem.separatorItem];
    if (site) {
        const size_t k = site->site;
        item(menu, T(@"Refresh"), "refresh", false, ^{ awardsites::ask(k); });
        item(menu, T(@"Open Awards Page"), "page", false, ^{
            ADIFOpenURL(ADIFString(awardsites::site(k).website), ^(NSString *why) {
                tableSay(why, 1);
            });
        });
    }
    item(menu, T(@"Open Awards Window…"), "window", false, ^{ openAwards(); });
    return menu;
}

}  // namespace

namespace logtable::internal {

NSView *makeAwards() {
    if (!state.page) {
        state.page = [[ADIFBlocksPage alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)];
        state.page.identifier = @"table.awards";
        state.page.hint = T(@"Confirmed counts what each sponsor accepts: LoTW and QSL cards, and for WAZ eQSL's Authenticity Guaranteed too. "
                            @"Click an award to filter the table to its QSOs; right-click to add sources and choose awards.");
        state.page.pageMenu = ^{ return menuFor("", ""); };
        ui::observe(ADIFAwardSitesChangedNotification, nil, state.page, ^(NSNotification *) {
            if (panelShown(kAwardsPanel) && panelsHere()) again();
        });
    }
    return state.page;
}

void fillAwards(const std::vector<bool> &shown, bool refreshed) {
    state.mask = shown;
    for (const std::string &id : sections())
        if (const Source *s = sourceOf(id)) {
            if (s->site != awardsites::kQrz) awardsites::askIfOld(s->site);
            else if (refreshed) awardsites::ask(s->site);  // counts the open log again
        }
    again();
}

}  // namespace logtable::internal
