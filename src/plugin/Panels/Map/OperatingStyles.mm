// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Map's operating styles: Social, Chasing, Contest and Portable, each the Map's own settings for a way of operating
// (adif_styles.h), chosen from the toolbar's styles. The style left keeps what it was as it was left; its last change can be shown
// (Info) and undone (Restore Previous Layout). A style never moves the map, changes the band and mode, or what is chosen; it lays
// out the open console's panels too, unless the Map is in its own window (arrangesPanels). Its parts: the style in force, what is
// chosen kept across a change, choosing, Reset, Save and the recommended defaults, Info, the styles and their menu (MapInternal.h).
//
// Settings:     mapOperatingStyle; mapStyle<Style><key>, each style's saved state and your own defaults (adif_styles.h)
//               (stored keys: never renamed).
// Identifiers:  map.operatingstyle.info, .layout, .differs, .changes, .restore, .recommended, .arrange.
// See:          docs/OPERATING_STYLES_PLAN.md; docs/USER_GUIDE.md, "Operating styles".
#import "Panels/Map/MapInternal.h"
#import "Panels/Map/Map.h"
#import "Foundation/L10n.h"
#import "Panels/Map/MapView.h"
#import "Foundation/PluginHost.h"
#import "Services/Spots.h"
#import "Foundation/Strings.h"
#import "UI/Controls.h"
#import "Windowing/Console.h"
#import "UI/Presenting.h"
#include "adif_styles.h"
#include "adif_world.h"

#include <algorithm>
#include <map>
#include <optional>
#include <set>
#include <tuple>

using namespace adifhost;

namespace map {

#pragma mark - The style in force

std::optional<styles::OperatingStyle> operatingStyle() { return styles::parse(settings::mapOperatingStyle.get()); }
static std::vector<std::string> styleKeys() { return styles::ownedKeys(); }
// What adif_styles reads and writes: the keys a style owns (styleKeys), and what it keeps of them (mapStyle<Style><key>).
static std::string styleGet(const std::string &key) { return settings::textNamed(key); }
static void styleSet(const std::string &key, const std::string &value) { settings::setTextNamed(key, value); }

// This session's last change of style: Info shows it, Restore Previous Layout undoes it; and whether it laid out the console's
// panels, which Restore Previous Layout then puts back, and only then.
static std::optional<styles::Transition> lastStyleChange;
static bool lastChangeArranged = false;
static NSPopover *styleChangesPopover = nil;  // Info's, held while it shows

void fillOperatingStyleBar();

#pragma mark - What is chosen, kept across a change

// What is chosen on the map, kept across a change of style, which makes the map's data afresh: the thing itself (a square, an
// entity, a park, a contact's place, a station on a band), found again in the new data. The other kinds' indexes don't depend on the
// log (beacons, IOTA groups, POTA's parks, areas) and stay as they are.
struct ChosenThing {
    ADIFMapHit hit;
    std::string key;
    double lat = 0, lon = 0;
};
static ChosenThing chosenThing() {
    ChosenThing c{mw.view.selectedHit, "", 0, 0};
    const ADIFMapHit &h = c.hit;
    if (h.kind == ADIFMapHit::Square && h.index < mw.data.squares.size()) c.key = mw.data.squares[h.index].grid;
    else if (h.kind == ADIFMapHit::Dxcc && h.index < mw.dxcc.size()) c.key = std::to_string(mw.dxcc[h.index].dxcc);
    else if (h.kind == ADIFMapHit::Park && h.index < mw.data.parks.size())
        c.key = mw.data.parks[h.index].program + " " + mw.data.parks[h.index].reference;
    else if (h.kind == ADIFMapHit::Contact && h.index < mw.view.contacts.size())
        c.lat = mw.view.contacts[h.index].lat, c.lon = mw.view.contacts[h.index].lon;
    else if (h.kind == ADIFMapHit::Spot && h.index < mw.view.spots.size())
        c.key = mw.view.spots[h.index].spot.activator + " " + mw.view.spots[h.index].spot.band;
    return c;
}
static void chooseAgain(const ChosenThing &c) {
    ADIFMapHit h = c.hit;
    auto find = [&](size_t n, auto same) {
        for (size_t i = 0; i < n; ++i)
            if (same(i)) return h.index = i, true;
        return false;
    };
    bool found = true;
    switch (h.kind) {
        case ADIFMapHit::None:
        case ADIFMapHit::Empty:
        case ADIFMapHit::Spotter: return;  // nothing, or a spotter (its index follows the spots)
        case ADIFMapHit::Square: found = find(mw.data.squares.size(), [&](size_t i) { return mw.data.squares[i].grid == c.key; }); break;
        case ADIFMapHit::Dxcc: found = find(mw.dxcc.size(), [&](size_t i) { return std::to_string(mw.dxcc[i].dxcc) == c.key; }); break;
        case ADIFMapHit::Park:
            found = find(mw.data.parks.size(), [&](size_t i) { return mw.data.parks[i].program + " " + mw.data.parks[i].reference == c.key; });
            break;
        case ADIFMapHit::Contact:
            found = find(mw.view.contacts.size(), [&](size_t i) { return mw.view.contacts[i].lat == c.lat && mw.view.contacts[i].lon == c.lon; });
            break;
        case ADIFMapHit::Spot:
            found = find(mw.view.spots.size(), [&](size_t i) { return mw.view.spots[i].spot.activator + " " + mw.view.spots[i].spot.band == c.key; });
            break;
        default: break;
    }
    if (found) [mw.view selectHit:h];
}

#pragma mark - Choosing a style

// The settings a style sets, on the map: its workflow first (the one left keeps its own, as a change of workflow does), then the
// rest. The first time (and on Reset), its Quick View is chosen too, which sets the layers History's names. What is chosen stays
// chosen when it is still there.
static void setStyleValues(const styles::Settings &values, bool first) {
    ChosenThing chosen = chosenThing();
    if (auto it = values.find(settings::mapWorkflow.key()); it != values.end() && !it->second.empty()) {
        int to = std::clamp(std::atoi(it->second.c_str()), 0, 3);
        if (to != workflow()) switchWorkflow(to);
    }
    if (auto it = values.find(settings::mapQuickView.key()); first && !live() && it != values.end() && !it->second.empty())
        chooseQuickView(std::atoi(it->second.c_str()));
    for (const auto &[key, value] : values)
        if (key != settings::mapWorkflow.key()) settings::setTextNamed(key, value);
    syncControls();
    fillDxccPotaBars();
    applyLook();
    fillLook();
    fillPrograms();
    chooseAgain(chosen);
}

// A change of style made: kept for Info and Restore Previous Layout, and said.
static void noteStyleChange(std::optional<styles::OperatingStyle> from, std::optional<styles::OperatingStyle> to,
                            const styles::Settings &before) {
    lastStyleChange = styles::diff(from, to, before, styles::snapshot(styleKeys(), styleGet));
    fillOperatingStyleBar();
    NSString *said = to ? TF(@"{style} style: {n} settings changed",
                             @{@"style" : T(ADIFString(styles::title(*to))), @"n" : @(lastStyleChange->changes.size())})
                        : T(@"No operating style: the map stays as it is");
    announce(said);
}

// Whether a style lays out the console's panels: with Arrange Panels on and the console open, unless the Map is in its own window,
// where a style is the map's alone (in the console, or closed there, the Map is brought to its place). A closed console stays closed.
static bool arrangesPanels() {
    return mw.host.place != ADIFPanelPlaceWindow && console::active() && console::stylesArrange();
}

// Whether Save keeps the console's arrangement as the style's own: only with the Map in it, so that a layout without the Map is never
// the style's.
static bool keepsPanels() { return mw.host.place == ADIFPanelPlaceConsole && console::stylesArrange(); }

// The panels as the style lays them out (Console.h), when the style does (arrangesPanels), after the click that chose it.
static void arrangeForStyle(styles::OperatingStyle s) {
    lastChangeArranged = arrangesPanels();
    if (!lastChangeArranged) return;
    std::string id(styles::id(s));
    dispatch_async(dispatch_get_main_queue(), ^{
        console::styleChosen(id);
        fillOperatingStyleBar();
    });
}

void chooseOperatingStyle(std::optional<styles::OperatingStyle> to) {
    std::optional<styles::OperatingStyle> from = operatingStyle();
    if (to == from) return;
    {
        // One change, made by a style, told once its values, Info's last change and the spots' policy are done.
        settings::Batch chosen(settings::kKeptByStyle);
        std::vector<std::string> keys = styleKeys();
        styles::Settings before = styles::snapshot(keys, styleGet);
        if (from) styles::save(*from, keys, styleGet, styleSet);
        settings::mapOperatingStyle.set(to ? std::string(styles::id(*to)) : "");
        if (to) setStyleValues(styles::target(*to, keys, styleGet), !styles::hasSaved(*to, styleGet));
        noteStyleChange(from, to, before);
        if (from == styles::OperatingStyle::Portable || to == styles::OperatingStyle::Portable) spotfeeds::policyChanged();  // its lighter spots
    }
    if (to) arrangeForStyle(*to);
    else lastChangeArranged = false;  // No Style moves nothing
}

// Reset: the style's defaults again, its saved changes forgotten.
static void resetOperatingStyle() {
    std::optional<styles::OperatingStyle> s = operatingStyle();
    if (!s) return;
    std::vector<std::string> keys = styleKeys();
    styles::Settings before = styles::snapshot(keys, styleGet);
    styles::forget(*s, keys, styleSet);
    setStyleValues(styles::startingPoint(*s, keys, styleGet), !styles::hasMine(*s, styleGet));  // yours (Save), else the recommended
    noteStyleChange(s, s, before);
    arrangeForStyle(*s);
}

// Save: the settings now become the style's own defaults, what it starts from and what Reset gives back.
static void saveOperatingStyle() {
    std::optional<styles::OperatingStyle> s = operatingStyle();
    if (!s) return;
    std::vector<std::string> keys = styleKeys();
    styles::saveMine(*s, keys, styleGet, styleSet);
    styles::save(*s, keys, styleGet, styleSet);
    if (keepsPanels()) console::keepStyleLayout(std::string(styles::id(*s)));  // the console's arrangement too, the Map in it
    fillOperatingStyleBar();
    NSString *said = TF(@"{style}: these settings are now its own defaults", @{@"style" : T(ADIFString(styles::title(*s)))});
    announce(said);
}

// The recommended defaults again: your own (Save) forgotten, and the style reset to them.
static void recommendedOperatingStyle() {
    std::optional<styles::OperatingStyle> s = operatingStyle();
    if (!s) return;
    std::vector<std::string> keys = styleKeys();
    styles::Settings before = styles::snapshot(keys, styleGet);
    styles::forgetMine(*s, keys, styleSet);
    styles::forget(*s, keys, styleSet);
    setStyleValues(styles::defaults(*s), true);
    noteStyleChange(s, s, before);
    console::forgetStyleLayout(std::string(styles::id(*s)));
    arrangeForStyle(*s);
}

// Restore Previous Layout: the last change of style undone, the settings and the style chosen both; the style left keeps what it
// was, as when another is chosen.
static void restorePreviousStyle() {
    if (!lastStyleChange) return;
    bool panels = lastChangeArranged;
    lastChangeArranged = false;
    {
        settings::Batch restored(settings::kKeptByStyle);  // one change, made by a style, as choosing one is
        styles::Transition back = styles::reversed(*lastStyleChange);
        std::vector<std::string> keys = styleKeys();
        if (std::optional<styles::OperatingStyle> now = operatingStyle(); now && now != back.to) styles::save(*now, keys, styleGet, styleSet);
        styles::Settings values;
        for (const styles::Change &c : back.changes) values[c.key] = c.after;
        settings::mapOperatingStyle.set(back.to ? std::string(styles::id(*back.to)) : "");
        setStyleValues(values, false);
        lastStyleChange.reset();
        fillOperatingStyleBar();
        if (back.from == styles::OperatingStyle::Portable || back.to == styles::OperatingStyle::Portable) spotfeeds::policyChanged();
    }
    if (panels) dispatch_async(dispatch_get_main_queue(), ^{ console::restoreBeforeStyle(); });  // the panels as they were too
}

#pragma mark - Info

// A setting as Info names it, and its value, in the words of the sidebar, the toolbar and Map Display; a value not set reads as the
// setting's first. `wf`: the workflow then (whose Quick Views the number counts).
static std::pair<std::string, std::string> describeStyleSetting(const std::string &key, const std::string &value, int wf) {
    auto onOff = [&](bool fallback) { return tr((value.empty() ? fallback : value == "1") ? "On" : "Off"); };
    auto pick = [&](NSArray<NSString *> *titles, int fallback) {
        int i = value.empty() ? fallback : std::atoi(value.c_str());
        return i >= 0 && i < (int)titles.count ? ADIFStd(T(titles[(NSUInteger)i])) : value;
    };
    if (key == settings::mapWorkflow.key()) return {tr("Workflow"), pick(@[ N(@"History"), N(@"Live"), N(@"DX Chase"), N(@"POTA") ], 0)};
    if (key == settings::mapQuickView.key()) {
        int i = value.empty() ? 0 : std::atoi(value.c_str());
        std::string v = i < 0                                                ? tr("None (the layers changed since)")
                        : wf == 0 && (size_t)i < std::size(kHistoryViews) ? tr(kHistoryViews[i].title)
                        : wf > 0 && (size_t)i < kLiveViewCount             ? tr(kLiveViews[i].title)
                                                                           : tr("One of yours");
        return {tr("Quick View"), v};
    }
    if (key == settings::mapPalette.key()) return {tr("Palette"), pick(kPaletteTitles, 0)};
    if (key == settings::mapTextSize.key()) return {tr("Map text"), pick(@[ N(@"Standard##text"), N(@"Large##text") ], 0)};
    if (key == settings::mapColorBy.key())
        return {tr("Colour by"), pick(@[ N(@"Colour by confirmation"), N(@"Colour by band"), N(@"Colour by mode"), N(@"Colour by QSO count"),
                                         N(@"Colour by year first worked") ], 0)};
    if (key == settings::mapListKind.key())
        return {tr("List"), pick(@[ N(@"Selected"), N(@"Contacts"), N(@"Parks"), N(@"Spots"), N(@"Recent"), N(@"Issues"), N(@"DXCC") ], 0)};
    if (key == settings::mapSpotsProgram.key())
        return {tr("Program"), tr(value == "-" ? "Plain DX only" : value == "POTA" ? "POTA only" : "Any program")};
    if (key == settings::mapSpotsDxOnly.key()) return {tr("Only DX"), onOff(wf == 2)};  // DX Chase's at first
    static const std::pair<const settings::Flag *, const char *> kBoxes[] = {
        {&settings::mapRings, N_("Distance rings from my grid")}, {&settings::mapGreyLine, N_("Grey line")},
        {&settings::mapDayNight, N_("Day and night")},            {&settings::mapSolar, N_("Space weather")},
        {&settings::mapAurora, N_("Aurora")},                     {&settings::mapContacts, N_("QSO markers")},
        {&settings::mapPaths, N_("Contact paths")},               {&settings::mapMine, N_("Home station")},
        {&settings::mapBeacons, N_("NCDXF beacons")},
    };
    for (const auto &[box, name] : kBoxes)
        if (key == box->key()) return {tr(name), onOff(box->byDefault())};
    for (const MapLayerSpec &l : mapLayers()) {
        std::string layer = ADIFStd(T(l.title));
        if (l.boxes == LayerBoxes::All) continue;            // no style keeps it: the contact in hand is yours
        bool spots = l.boxes == LayerBoxes::AllLabelsLines;  // All is Show; the overlay is the lines from the spotters
        if (l.showSetting && key == l.showSetting->key())
            return {spots ? layer : trf("{layer}: worked", {{"layer", layer}}), onOff(l.showSetting->byDefault())};
        if (l.overlaySetting && key == l.overlaySetting->key())
            return {spots ? tr("Lines from the spotters") : trf("{layer}: all", {{"layer", layer}}), onOff(l.overlaySetting->byDefault())};
        if (l.labelsSetting && key == l.labelsSetting->key())
            return {trf("{layer}: labels", {{"layer", layer}}), onOff(l.labelsSetting->byDefault())};
    }
    return {key, value.empty() ? tr("as at first") : value};
}

// Each style's colour, on its segment when chosen: Social purple (people), Chasing orange (the hunt), Contest red (competition),
// Portable green (outdoors). Apart from the workflows' blue.
static NSColor *styleColour(styles::OperatingStyle s) { return theme::styleAccent((int)s); }  // Theme.h's accents

static NSString *const kStyleTips[styles::kStyleCount] = {
    N(@"Social: a comfortable QSO with context. Your log's contacts and lines to them, with distance and bearing; spots quiet"),
    N(@"Chasing: the next needed contact. DX Chase, the stations needed on their band first, with DXCC shading and the grey line"),
    N(@"Contest: valid contacts quickly. Live, every spot with its call, CQ zones, high contrast; nothing else moves"),
    N(@"Portable: operate in the field. Your log's contacts, distance rings, larger high-contrast text; no feed starts by itself")};

// Info: the style chosen and what it is for; whose defaults it starts from (the recommended, or yours from Save) and what differs from
// them now; the last change of style, setting by setting. Its buttons: Restore Previous Layout, and the recommended defaults again
// once you saved your own.
static void showStyleInfo() {
    if (!mw.operatingStyleMenu) return;
    std::optional<styles::OperatingStyle> now = operatingStyle();
    std::vector<std::string> keys = styleKeys();
    auto label = [](NSString *text, CGFloat size, NSFontWeight weight, NSColor *colour) {
        NSTextField *f = [NSTextField wrappingLabelWithString:text ?: @""];
        f.font = [NSFont systemFontOfSize:size weight:weight];
        f.textColor = colour;
        f.preferredMaxLayoutWidth = 380;
        return f;
    };
    const CGFloat small = NSFont.smallSystemFontSize;
    auto cell = [&](const std::string &text, bool head) {
        NSTextField *f = [NSTextField labelWithString:ADIFString(text)];
        f.font = [NSFont systemFontOfSize:small weight:head ? NSFontWeightSemibold : NSFontWeightRegular];
        if (head) f.textColor = theme::faint();
        return f;
    };
    // A table of settings (its heading row first), scrolling when long.
    auto table = [&](NSArray<NSArray<NSView *> *> *rows, NSString *ident) -> NSView * {
        NSGridView *grid = [NSGridView gridViewWithViews:rows];
        grid.columnSpacing = 14;
        grid.rowSpacing = 4;
        grid.identifier = ident;
        // Its columns as wide as their words.
        [grid setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
        NSSize fit = grid.fittingSize;
        [grid.widthAnchor constraintEqualToConstant:fit.width].active = YES;
        if (fit.height <= 260) return grid;
        grid.frame = NSMakeRect(0, 0, fit.width, fit.height);
        NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
        scroll.documentView = grid;
        scroll.drawsBackground = NO;
        scroll.hasVerticalScroller = YES;
        scroll.autohidesScrollers = YES;
        [scroll.widthAnchor constraintEqualToConstant:fit.width + 16].active = YES;
        [scroll.heightAnchor constraintEqualToConstant:260].active = YES;
        [grid scrollPoint:NSMakePoint(0, fit.height)];
        return scroll;
    };
    auto keysFirst = [](std::vector<styles::Change> changes) {  // the workflow and its Quick View first: they set the rest
        std::stable_partition(changes.begin(), changes.end(), [](const styles::Change &c) {
            return c.key == settings::mapWorkflow.key() || c.key == settings::mapQuickView.key();
        });
        std::stable_partition(changes.begin(), changes.end(), [](const styles::Change &c) { return c.key == settings::mapWorkflow.key(); });
        return changes;
    };
    auto workflowOf = [](const styles::Settings &v) {
        auto it = v.find(settings::mapWorkflow.key());
        return it == v.end() || it->second.empty() ? 0 : std::clamp(std::atoi(it->second.c_str()), 0, 3);
    };
    NSMutableArray<NSView *> *parts = [NSMutableArray array];
    // The style, what it is for, and whose defaults.
    [parts addObject:label(now ? T(ADIFString(styles::title(*now))) : T(@"No style"), NSFont.systemFontSize + 1, NSFontWeightSemibold,
                           now ? styleColour(*now) : NSColor.labelColor)];
    if (now) {
        [parts addObject:label(T(kStyleTips[(int)*now]), small, NSFontWeightRegular, theme::faint())];
        bool mine = styles::hasMine(*now, styleGet);
        [parts addObject:label(mine ? T(@"Its defaults: yours, saved with Save") : T(@"Its defaults: the recommended ones"), small,
                               NSFontWeightMedium, NSColor.labelColor)];
        // Its layout named; in the Map's own window, said to be the console's, for when the Map is in it.
        NSString *layoutName = ADIFString(console::styleLayoutName(std::string(styles::id(*now))));
        NSTextField *panels = label(console::stylesArrange() && mw.host.place == ADIFPanelPlaceWindow
                                        ? TF(@"Its panels, with the Map in the Operating Console: {layout}", @{@"layout" : layoutName})
                                        : TF(@"Its panels: {layout}", @{@"layout" : layoutName}),
                                    small, NSFontWeightRegular, theme::faint());
        panels.identifier = @"map.operatingstyle.layout";
        [parts addObject:panels];
        // What differs from them now.
        styles::Settings start = styles::startingPoint(*now, keys, styleGet), current;
        for (const auto &kv : start) current[kv.first] = styleGet(kv.first);
        styles::Transition differs = styles::diff(now, now, start, current);
        int wfStart = workflowOf(start), wfNow = workflow();
        NSMutableArray *rows = [NSMutableArray arrayWithObject:@[ cell(tr("Setting"), true), cell(tr("Its default"), true), cell(tr("Now"), true) ]];
        for (const styles::Change &c : keysFirst(differs.changes)) {
            auto [name, was] = describeStyleSetting(c.key, c.before, wfStart);
            std::string is = describeStyleSetting(c.key, c.after, wfNow).second;
            if (was != is) [rows addObject:@[ cell(name, false), cell(was, false), cell(is, false) ]];
        }
        if (rows.count > 1) {
            [parts addObject:label(TP(@"{n} setting differs from its defaults (Save keeps them, Reset undoes them):",
                                      @"{n} settings differ from its defaults (Save keeps them, Reset undoes them):", (long long)rows.count - 1),
                                   small, NSFontWeightRegular, theme::faint())];
            [parts addObject:table(rows, @"map.operatingstyle.differs")];
        } else {
            [parts addObject:label(T(@"Nothing differs from its defaults."), small, NSFontWeightRegular, theme::faint())];
        }
    } else {
        [parts addObject:label(T(@"The map as you set it. Choose a style to set it up for Social, Chasing, Contest or Portable operating."), small,
                               NSFontWeightRegular, theme::faint())];
    }
    // The last change of style.
    if (lastStyleChange) {
        const styles::Transition &t = *lastStyleChange;
        int wfBefore = workflow(), wfAfter = workflow();
        for (const styles::Change &c : t.changes)
            if (c.key == settings::mapWorkflow.key())
                wfBefore = std::clamp(std::atoi(c.before.c_str()), 0, 3), wfAfter = std::clamp(std::atoi(c.after.c_str()), 0, 3);
        NSMutableArray *rows = [NSMutableArray arrayWithObject:@[ cell(tr("Setting"), true), cell(tr("Before"), true), cell(tr("After"), true) ]];
        for (const styles::Change &c : keysFirst(t.changes)) {
            auto [name, before] = describeStyleSetting(c.key, c.before, wfBefore);
            std::string after = describeStyleSetting(c.key, c.after, wfAfter).second;
            if (before != after) [rows addObject:@[ cell(name, false), cell(before, false), cell(after, false) ]];
        }
        auto name = [](std::optional<styles::OperatingStyle> s) { return s ? tr(styles::title(*s)) : tr("No style"); };
        std::string heading = t.from == t.to ? trf("Last change: {style}, reset to its defaults", {{"style", name(t.to)}})
                                             : trf("Last change: {from} to {to}", {{"from", name(t.from)}, {"to", name(t.to)}});
        NSTextField *h = label(ADIFString(heading), small, NSFontWeightSemibold, NSColor.labelColor);
        [parts addObject:h];
        [parts addObject:label(rows.count > 1 ? TP(@"{n} setting changed", @"{n} settings changed", (long long)rows.count - 1)
                                              : T(@"Nothing on the map changed"),
                               small, NSFontWeightRegular, theme::faint())];
        if (rows.count > 1) [parts addObject:table(rows, @"map.operatingstyle.changes")];
    }
    // Its buttons.
    NSMutableArray<NSView *> *buttons = [NSMutableArray array];
    __block NSPopover *pop = nil;
    NSButton *restore = [NSButton buttonWithTitle:T(@"Restore Previous Layout") target:nil action:nil];
    restore.controlSize = NSControlSizeSmall;
    restore.font = [NSFont systemFontOfSize:small];
    restore.identifier = @"map.operatingstyle.restore";
    restore.toolTip = T(@"Undo the last change of style: the map's settings, and the style chosen, as they were before it");
    restore.enabled = lastStyleChange.has_value();
    ADIFOnAction(restore, ^{
        [pop close];
        restorePreviousStyle();
    });
    [buttons addObject:restore];
    if (now && styles::hasMine(*now, styleGet)) {
        NSButton *recommended = [NSButton buttonWithTitle:T(@"Use Recommended Defaults") target:nil action:nil];
        recommended.controlSize = NSControlSizeSmall;
        recommended.font = [NSFont systemFontOfSize:small];
        recommended.identifier = @"map.operatingstyle.recommended";
        recommended.toolTip = T(@"Forget the defaults you saved for this style, and reset it to the recommended ones");
        ADIFOnAction(recommended, ^{
            [pop close];
            recommendedOperatingStyle();
        });
        [buttons addObject:recommended];
    }
    NSStackView *buttonRow = [NSStackView stackViewWithViews:buttons];
    buttonRow.spacing = 8;
    [parts addObject:buttonRow];
    NSStackView *body = [NSStackView stackViewWithViews:parts];
    body.orientation = NSUserInterfaceLayoutOrientationVertical;
    body.alignment = NSLayoutAttributeLeading;
    body.spacing = 6;
    body.edgeInsets = NSEdgeInsetsMake(12, 14, 12, 14);
    body.identifier = @"map.operatingstyle.info";
    for (NSView *v in parts)
        if ([v isKindOfClass:NSTextField.class] && ((NSTextField *)v).cell.wraps) [body setCustomSpacing:8 afterView:v];
    pop = ui::popover(NSPopoverBehaviorTransient, body);
    [body layoutSubtreeIfNeeded];
    CGFloat wide = 0;
    for (NSView *v in parts) wide = std::max(wide, std::min<CGFloat>(380, v.fittingSize.width));
    for (NSView *v in parts)
        if (![v isKindOfClass:NSTextField.class]) wide = std::max(wide, v.fittingSize.width);
    pop.contentSize = NSMakeSize(wide + body.edgeInsets.left + body.edgeInsets.right, body.fittingSize.height);
    [pop showRelativeToRect:anchorFor(mw.operatingStyleMenu).bounds ofView:anchorFor(mw.operatingStyleMenu) preferredEdge:NSRectEdgeMaxY];
    styleChangesPopover = pop;
}

#pragma mark - The styles and their menu

void fillOperatingStyleBar() {
    NSSegmentedControl *bar = mw.operatingStyleBar;
    if (!bar) return;
    std::optional<styles::OperatingStyle> now = operatingStyle();
    bool changed = now && styles::customized(*now, styleGet, styleKeys());
    bar.selectedSegmentBezelColor = now ? styleColour(*now) : nil;  // the style's own colour, not the workflows' blue
    for (int i = 0; i < styles::kStyleCount; ++i) {
        auto s = (styles::OperatingStyle)i;
        NSString *name = T(ADIFString(styles::title(s)));
        bool chosen = now == s;
        [bar setLabel:chosen && changed ? [name stringByAppendingString:@" •"] : name forSegment:i];
        [bar setSelected:chosen forSegment:i];
        NSString *tip = T(kStyleTips[i]);
        if (chosen) tip = [tip stringByAppendingFormat:@"\n%@", changed ? T(@"• You changed its settings: Reset gives its own back (the menu beside)")
                                                                        : T(@"Chosen: click it again for no style")];
        [bar setToolTip:tip forSegment:i];
    }
    bar.accessibilityValue = now ? (changed ? TF(@"{style}, changed", @{@"style" : T(ADIFString(styles::title(*now)))})
                                            : T(ADIFString(styles::title(*now))))
                                 : T(@"None");
    [bar invalidateIntrinsicContentSize];
    NSPopUpButton *actions = mw.operatingStyleMenu;
    if (!actions) return;
    NSMenu *menu = actions.menu;
    [menu removeAllItems];
    menu.autoenablesItems = NO;
    NSMenuItem *face = [menu addItemWithTitle:@"" action:nil keyEquivalent:@""];  // a pull-down's title: its icon
    face.image = [NSImage imageWithSystemSymbolName:@"ellipsis.circle" accessibilityDescription:T(@"Operating style options")];
    NSMenuItem *none = [menu addItemWithTitle:T(@"No Style") action:nil keyEquivalent:@""];
    none.state = now ? NSControlStateValueOff : NSControlStateValueOn;
    none.toolTip = T(@"The map as you set it: choosing no style changes nothing");
    ADIFBlockMenuItem(none, ^{ chooseOperatingStyle(std::nullopt); });
    [menu addItem:NSMenuItem.separatorItem];
    NSString *styleName = now ? T(ADIFString(styles::title(*now))) : nil;
    NSMenuItem *reset = [menu addItemWithTitle:T(@"Reset") action:nil keyEquivalent:@""];
    reset.enabled = changed || (now && styles::hasSaved(*now, styleGet));
    reset.toolTip = now
        ? TF(@"{style} as at first: its defaults again (yours from Save, else the recommended); the changes you made since are forgotten",
             @{@"style" : styleName})
        : T(@"Choose a style first");
    ADIFBlockMenuItem(reset, ^{ resetOperatingStyle(); });
    NSMenuItem *save = [menu addItemWithTitle:T(@"Save") action:nil keyEquivalent:@""];
    // Its settings changed, or the panels moved while the Map is in the console.
    save.enabled = changed || (now && keepsPanels() && console::styleLayoutDiffers(std::string(styles::id(*now))));
    save.toolTip = now
        ? TF(@"Keep these settings as {style}'s own defaults: what it starts from, and what Reset gives back (Info has the recommended ones again)",
             @{@"style" : styleName})
        : T(@"Choose a style first");
    ADIFBlockMenuItem(save, ^{ saveOperatingStyle(); });
    NSMenuItem *info = [menu addItemWithTitle:T(@"Info…") action:nil keyEquivalent:@""];
    info.toolTip = T(@"What the style is for, how the map differs from its defaults, and the last change of style (with Restore Previous Layout)");
    ADIFBlockMenuItem(info, ^{ showStyleInfo(); });
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *arrange = [menu addItemWithTitle:T(@"Arrange Panels") action:nil keyEquivalent:@""];
    arrange.state = console::stylesArrange() ? NSControlStateValueOn : NSControlStateValueOff;
    arrange.identifier = @"map.operatingstyle.arrange";
    arrange.toolTip =
        T(@"With the Map in the Operating Console, choosing a style puts the panels in its layout (yours, after Save); in the Map's own "
          @"window, or off, a style changes only the map");
    ADIFBlockMenuItem(arrange, ^{
        console::setStylesArrange(!console::stylesArrange());
        fillOperatingStyleBar();
    });
}

}  // namespace map
