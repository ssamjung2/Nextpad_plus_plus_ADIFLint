// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The operating styles: Social, Chasing, Contest and Portable, each the Map's own settings for a way of operating (adif_styles.h),
// chosen in the Activation view's toolbar or the menu bar. A style sets up the Map's Operating set-up (Setups.mm), never the World
// Map's (chosen while that isn't in force, it is set up when it next is), and Elmer and the spots at once. The style left keeps what it
// was; its last change can be shown (Info) and undone (Restore Previous Style). It never moves the map, changes the band and mode or
// what is chosen, arranges a panel or opens a window. Parts: the style in force, choosing, Reset, Save, Info, the control and its menu.
// Settings:     mapOperatingStyle; mapStyle<Style><key>, each style's saved state and your own defaults (adif_styles.h)
//               (stored keys: never renamed).
// Identifiers:  map.operatingstyle, its menu map.operatingstyle.menu, its overflow form map.operatingstyle.form; Info's
//               map.operatingstyle.info, .differs, .changes, .restore, .recommended.
// See:          docs/OPERATING_STYLES_PLAN.md; docs/USER_GUIDE.md, "Operating styles".
#import "Panels/Map/MapInternal.h"
#import "Panels/Map/Map.h"
#import "Foundation/L10n.h"
#import "Panels/Map/MapView.h"
#import "Foundation/PluginHost.h"
#import "Services/Spots.h"
#import "Foundation/Strings.h"
#import "UI/Controls.h"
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
// Whether the keys hold the Operating set-up, which a style sets up; else it waits (catchUpStyle).
static bool setUpHere() { return setupInForce() == Setup::Operating; }
// The Operating set-up's values, wherever they are (in force, or kept apart), for its changed mark and Info.
static std::string operatingGet(const std::string &key) {
    static const std::vector<std::string> owned = styleKeys();
    return std::binary_search(owned.begin(), owned.end(), key) ? operatingValue(key) : settings::textNamed(key);
}

// This session's last change of style: Info shows it, Restore Previous Style undoes it.
static std::optional<styles::Transition> lastStyleChange;
static NSPopover *styleChangesPopover = nil;  // Info's, held while it shows

void fillOperatingStyleBar();

#pragma mark - What is chosen, kept across a change

// What is chosen on the map, kept across a change of style or set-up, which makes the map's data afresh: the thing itself (a square,
// an entity, a park, a contact's place, a station on a band), found again in the new data. The other kinds' indexes don't depend on
// the log (beacons, IOTA groups, POTA's parks, areas) and stay as they are.
ChosenThing chosenThing() {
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
void chooseAgain(const ChosenThing &c) {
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

void controlsFollow() {
    if (!mw.host) return;  // not made yet: it reads the settings as it is
    syncControls();
    fillDxccPotaBars();
    applyLook();
    fillLook();
    fillPrograms();
}

// The settings a style sets, on the map: its workflow first (the one left keeps its own, as a change of workflow does), then the
// rest. The first time (and on Reset), its Quick View is chosen too, which sets the layers History's names. What is chosen stays
// chosen when it is still there.
static void setStyleValues(const styles::Settings &values, bool first) {
    ChosenThing chosen = chosenThing();
    if (auto it = values.find(settings::mapWorkflow.key()); it != values.end() && !it->second.empty()) {
        int to = std::clamp(std::atoi(it->second.c_str()), 0, 1);
        if (to != workflow()) switchWorkflow(to);
    }
    if (auto it = values.find(settings::mapQuickView.key()); first && !onAir() && it != values.end() && !it->second.empty())
        chooseQuickView(std::atoi(it->second.c_str()));
    for (const auto &[key, value] : values)
        if (key != settings::mapWorkflow.key()) settings::setTextNamed(key, value);
    controlsFollow();
    chooseAgain(chosen);
}

// A change of style made: kept for Info and Restore Previous Style, and said.
static void noteStyleChange(std::optional<styles::OperatingStyle> from, std::optional<styles::OperatingStyle> to,
                            const styles::Settings &before) {
    lastStyleChange = styles::diff(from, to, before, styles::snapshot(styleKeys(), styleGet));
    fillOperatingStyleBar();
    NSString *said = to ? TF(@"{style} style: {n} settings changed",
                             @{@"style" : T(ADIFString(styles::title(*to))), @"n" : @(lastStyleChange->changes.size())})
                        : T(@"No operating style: the map stays as it is");
    announce(said);
}

// From one style (or none) to another (or none), on the Operating set-up in force: the one left saved as it is, the new one's values
// set, the change kept and said.
static void changeStyle(std::optional<styles::OperatingStyle> from, std::optional<styles::OperatingStyle> to) {
    std::vector<std::string> keys = styleKeys();
    styles::Settings before = styles::snapshot(keys, styleGet);
    if (from) styles::save(*from, keys, styleGet, styleSet);
    if (to) setStyleValues(styles::target(*to, keys, styleGet), !styles::hasSaved(*to, styleGet));
    noteStyleChange(from, to, before);
}

void chooseOperatingStyle(std::optional<styles::OperatingStyle> to) {
    std::optional<styles::OperatingStyle> from = operatingStyle();
    if (to == from) return;
    {
        // One change, made by a style, told once its values, Info's last change and the spots' policy are done.
        settings::Batch chosen(settings::kKeptByStyle);
        settings::mapOperatingStyle.set(to ? std::string(styles::id(*to)) : "");
        if (setUpHere()) {
            changeStyle(from, to);
        } else {  // the World Map's set-up in force: Elmer and the spots follow now, the Operating set-up when it is next in force
            lastStyleChange.reset();
            fillOperatingStyleBar();
            NSString *name = to ? T(ADIFString(styles::title(*to))) : @"";
            announce(to ? TF(@"{style} style: the Map is set up for it in the Operating view", @{@"style" : name})
                        : T(@"No operating style: the map stays as it is"));
        }
        if (from == styles::OperatingStyle::Portable || to == styles::OperatingStyle::Portable) spotfeeds::policyChanged();  // its lighter spots
    }
}

void catchUpStyle() {
    std::optional<styles::OperatingStyle> was = styles::parse(settings::mapSetupStyle.get()), now = operatingStyle();
    if (was == now) return;
    settings::Batch chosen(settings::kKeptByStyle);
    changeStyle(was, now);
}

// Reset: the style's defaults again, its saved changes forgotten.
static void resetOperatingStyle() {
    std::optional<styles::OperatingStyle> s = operatingStyle();
    if (!s || !setUpHere()) return;
    std::vector<std::string> keys = styleKeys();
    styles::Settings before = styles::snapshot(keys, styleGet);
    styles::forget(*s, keys, styleSet);
    setStyleValues(styles::startingPoint(*s, keys, styleGet), !styles::hasMine(*s, styleGet));  // yours (Save), else the recommended
    noteStyleChange(s, s, before);
}

// Save: the settings now become the style's own defaults, what it starts from and what Reset gives back.
static void saveOperatingStyle() {
    std::optional<styles::OperatingStyle> s = operatingStyle();
    if (!s || !setUpHere()) return;
    std::vector<std::string> keys = styleKeys();
    styles::saveMine(*s, keys, styleGet, styleSet);
    styles::save(*s, keys, styleGet, styleSet);
    fillOperatingStyleBar();
    NSString *said = TF(@"{style}: these settings are now its own defaults", @{@"style" : T(ADIFString(styles::title(*s)))});
    announce(said);
}

// The recommended defaults again: your own (Save) forgotten, and the style reset to them.
static void recommendedOperatingStyle() {
    std::optional<styles::OperatingStyle> s = operatingStyle();
    if (!s || !setUpHere()) return;
    std::vector<std::string> keys = styleKeys();
    styles::Settings before = styles::snapshot(keys, styleGet);
    styles::forgetMine(*s, keys, styleSet);
    styles::forget(*s, keys, styleSet);
    setStyleValues(styles::defaults(*s), true);
    noteStyleChange(s, s, before);
}

// Restore Previous Style: the last change of style undone, the settings and the style chosen both; the style left keeps what it
// was, as when another is chosen.
static void restorePreviousStyle() {
    if (!lastStyleChange || !setUpHere()) return;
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
    if (key == settings::mapWorkflow.key()) return {tr("Workflow"), pick(@[ N(@"History"), N(@"On the Air") ], 0)};
    if (key == settings::mapQuickView.key()) {
        int i = value.empty() ? 0 : std::atoi(value.c_str());
        std::string v = i < 0                                                ? tr("None (the layers changed since)")
                        : wf == 0 && (size_t)i < std::size(kHistoryViews) ? tr(kHistoryViews[i].title)
                        : wf > 0 && (size_t)i < kOnAirViewCount             ? tr(kOnAirViews[i].title)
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
    if (key == settings::mapSpotsDxOnly.key()) return {tr("Only DX"), onOff(false)};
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
    N(@"Chasing: the next needed contact. On the Air, the stations needed on their band first, plain DX only, with DXCC shading and "
      @"the grey line"),
    N(@"Contest: valid contacts quickly. On the Air, every spot with its call, CQ zones, high contrast; nothing else moves"),
    N(@"Portable: operate in the field. Your log's contacts, distance rings, larger high-contrast text; no feed starts by itself")};

// Info: the style chosen and what it is for; whose defaults it starts from (the recommended, or yours from Save) and what differs from
// them now; the last change of style, setting by setting. Its buttons: Restore Previous Style, and the recommended defaults again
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
        return it == v.end() || it->second.empty() ? 0 : std::clamp(std::atoi(it->second.c_str()), 0, 1);
    };
    NSMutableArray<NSView *> *parts = [NSMutableArray array];
    // The style, what it is for, and whose defaults.
    [parts addObject:label(now ? T(ADIFString(styles::title(*now))) : T(@"No style"), NSFont.systemFontSize + 1, NSFontWeightSemibold,
                           now ? styleColour(*now) : NSColor.labelColor)];
    if (now) {
        [parts addObject:label(T(kStyleTips[(int)*now]), small, NSFontWeightRegular, theme::faint())];
        bool mine = styles::hasMine(*now, operatingGet);
        [parts addObject:label(mine ? T(@"Its defaults: yours, saved with Save") : T(@"Its defaults: the recommended ones"), small,
                               NSFontWeightMedium, NSColor.labelColor)];
        // What differs from them now.
        styles::Settings start = styles::startingPoint(*now, keys, operatingGet), current;
        for (const auto &kv : start) current[kv.first] = operatingGet(kv.first);
        styles::Transition differs = styles::diff(now, now, start, current);
        int wfStart = workflowOf(start), wfNow = workflowOf(current);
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
                wfBefore = std::clamp(std::atoi(c.before.c_str()), 0, 1), wfAfter = std::clamp(std::atoi(c.after.c_str()), 0, 1);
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
    NSButton *restore = [NSButton buttonWithTitle:T(@"Restore Previous Style") target:nil action:nil];
    restore.controlSize = NSControlSizeSmall;
    restore.font = [NSFont systemFontOfSize:small];
    restore.identifier = @"map.operatingstyle.restore";
    restore.toolTip = T(@"Undo the last change of style: the map's settings, and the style chosen, as they were before it");
    restore.enabled = lastStyleChange.has_value() && setUpHere();
    ADIFOnAction(restore, ^{
        [pop close];
        restorePreviousStyle();
    });
    [buttons addObject:restore];
    if (now && styles::hasMine(*now, styleGet) && setUpHere()) {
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
    NSView *menu = mw.operatingStyleMenu;
    if (menu.window.visible && !menu.hiddenOrHasHiddenAncestor) {  // in sight (the Activation view's toolbar)
        [pop showRelativeToRect:menu.bounds ofView:menu preferredEdge:NSRectEdgeMaxY];
    } else if (NSWindow *front = NSApp.keyWindow ?: NSApp.mainWindow ?: (mw.view.window.visible ? mw.view.window : nil)) {
        // In the toolbar's overflow, or the styles out of sight (the menu bar's Info…): the front window's top, else the Map's.
        NSView *content = front.contentView;
        NSRect b = content.bounds;
        [pop showRelativeToRect:NSMakeRect(NSMaxX(b) - 60, content.flipped ? NSMinY(b) : NSMaxY(b) - 1, 1, 1) ofView:content
                  preferredEdge:content.flipped ? NSRectEdgeMaxY : NSRectEdgeMinY];
    }
    styleChangesPopover = pop;
}

#pragma mark - The styles and their menu

// A style's segment's symbol.
static NSString *const kStyleSymbols[styles::kStyleCount] = {@"person.2", @"binoculars", @"trophy", @"backpack"};

// The styles' menu's items: the styles themselves when `withStyles` (the overflow menu's form), then No Style, Reset, Save, Info….
static void fillStyleMenu(NSMenu *menu, bool withStyles) {
    std::optional<styles::OperatingStyle> now = operatingStyle();
    menu.autoenablesItems = NO;
    if (withStyles)
        for (int i = 0; i < styles::kStyleCount; ++i) {
            auto st = (styles::OperatingStyle)i;
            NSMenuItem *item = [menu addItemWithTitle:T(ADIFString(styles::title(st))) action:nil keyEquivalent:@""];
            item.image = [NSImage imageWithSystemSymbolName:kStyleSymbols[i] accessibilityDescription:nil];
            item.state = now == st ? NSControlStateValueOn : NSControlStateValueOff;
            item.toolTip = T(kStyleTips[i]);
            ADIFBlockMenuItem(item, ^{ chooseOperatingStyle(st); });
        }
    NSMenuItem *none = [menu addItemWithTitle:T(@"No Style") action:nil keyEquivalent:@""];
    none.state = now ? NSControlStateValueOff : NSControlStateValueOn;
    none.toolTip = T(@"The map as you set it: choosing no style changes nothing");
    ADIFBlockMenuItem(none, ^{ chooseOperatingStyle(std::nullopt); });
    addStyleActions(menu);
}

void addStyleActions(NSMenu *menu) {
    std::optional<styles::OperatingStyle> now = operatingStyle();
    bool changed = now && styles::customized(*now, operatingGet, styleKeys());
    menu.autoenablesItems = NO;
    [menu addItem:NSMenuItem.separatorItem];
    NSString *styleName = now ? T(ADIFString(styles::title(*now))) : nil;
    NSString *elsewhere = T(@"Only while the Map has the Operating view's set-up, which it takes in the Operating view: it has the World "
                            @"Map's now");
    NSMenuItem *reset = [menu addItemWithTitle:T(@"Reset") action:nil keyEquivalent:@""];
    reset.enabled = setUpHere() && (changed || (now && styles::hasSaved(*now, styleGet)));
    reset.toolTip = !now ? T(@"Choose a style first")
                    : !setUpHere()
                        ? elsewhere
                        : TF(@"{style} as at first: its defaults again (yours from Save, else the recommended); the changes you made "
                             @"since are forgotten",
                             @{@"style" : styleName});
    ADIFBlockMenuItem(reset, ^{ resetOperatingStyle(); });
    NSMenuItem *save = [menu addItemWithTitle:T(@"Save") action:nil keyEquivalent:@""];
    save.enabled = setUpHere() && changed;
    save.toolTip = !now ? T(@"Choose a style first")
                   : !setUpHere() ? elsewhere
                                  : TF(@"Keep these settings as {style}'s own defaults: what it starts from, and what Reset gives back "
                                       @"(Info has the recommended ones again)",
                                       @{@"style" : styleName});
    ADIFBlockMenuItem(save, ^{ saveOperatingStyle(); });
    NSMenuItem *info = [menu addItemWithTitle:T(@"Info…") action:nil keyEquivalent:@""];
    info.toolTip =
        T(@"What the style is for, how the map differs from its defaults, and the last change of style (with Restore Previous Style)");
    ADIFBlockMenuItem(info, ^{ showStyleInfo(); });
}

void fillOperatingStyleBar() {
    NSSegmentedControl *bar = mw.operatingStyleBar;
    if (!bar) return;
    std::optional<styles::OperatingStyle> now = operatingStyle();
    bool changed = now && styles::customized(*now, operatingGet, styleKeys());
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
    NSMenuItem *face = [menu addItemWithTitle:@"" action:nil keyEquivalent:@""];  // a pull-down's title: its icon
    face.image = [NSImage imageWithSystemSymbolName:@"ellipsis.circle" accessibilityDescription:T(@"Operating style options")];
    fillStyleMenu(menu, false);
}

}  // namespace map

#pragma mark - The control and its toolbar item

/// The styles' menus' delegate: each filled as it opens, as the styles are then (the pull-down beside the segments, and the toolbar
/// item's form in the overflow menu).
@interface ADIFStyleMenus : NSObject <NSMenuDelegate>
@property(nonatomic, weak) NSMenu *form;  // the overflow menu form's submenu
@end

@implementation ADIFStyleMenus
- (void)menuNeedsUpdate:(NSMenu *)menu {
    if (menu == self.form) {
        [menu removeAllItems];
        map::fillStyleMenu(menu, true);
    } else {
        map::fillOperatingStyleBar();
    }
}
@end

namespace map {

NSToolbarItem *stylesItem(NSToolbarItemIdentifier ident) {
    static NSToolbarItem *item = nil;
    static ADIFStyleMenus *menus = [[ADIFStyleMenus alloc] init];
    if (item) return item;
    // A segment a style, its symbol, the one chosen in its colour (fillOperatingStyleBar); the one chosen clicked again is none.
    mw.operatingStyleBar = [NSSegmentedControl segmentedControlWithLabels:@[ @"", @"", @"", @"" ]
                                                             trackingMode:NSSegmentSwitchTrackingSelectAny
                                                                   target:nil
                                                                   action:nil];
    for (int i = 0; i < styles::kStyleCount; ++i)
        [mw.operatingStyleBar setImage:[NSImage imageWithSystemSymbolName:kStyleSymbols[i] accessibilityDescription:nil] forSegment:i];
    mw.operatingStyleBar.identifier = @"map.operatingstyle";
    mw.operatingStyleBar.accessibilityLabel = T(@"Operating style");
    ADIFOnAction(mw.operatingStyleBar, ^{
        // The segment whose state now differs from the style chosen is the one clicked: on, that style; off, none.
        std::optional<styles::OperatingStyle> now = operatingStyle();
        for (int i = 0; i < styles::kStyleCount; ++i) {
            bool on = [mw.operatingStyleBar isSelectedForSegment:i], was = now == (styles::OperatingStyle)i;
            if (on == was) continue;
            chooseOperatingStyle(on ? std::optional<styles::OperatingStyle>((styles::OperatingStyle)i) : std::nullopt);
            break;
        }
        fillOperatingStyleBar();
    });
    mw.operatingStyleMenu = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES];
    mw.operatingStyleMenu.bordered = NO;
    mw.operatingStyleMenu.identifier = @"map.operatingstyle.menu";
    mw.operatingStyleMenu.accessibilityLabel = T(@"Operating style options");
    mw.operatingStyleMenu.toolTip = T(@"No Style; Reset, Save and Info for the style chosen");
    mw.operatingStyleMenu.menu.delegate = menus;
    NSStackView *group = [NSStackView stackViewWithViews:@[ mw.operatingStyleBar, mw.operatingStyleMenu ]];
    group.spacing = 5;  // the menu's own empty margin (its alignment inset): it covers none of the last style
    fillOperatingStyleBar();
    item = [[NSToolbarItem alloc] initWithItemIdentifier:ident];
    item.view = group;
    item.label = T(@"Operating Style");
    item.paletteLabel = item.label;
    item.visibilityPriority = NSToolbarItemVisibilityPriorityLow - 1;  // into the overflow before the view switcher
    NSMenuItem *form = [[NSMenuItem alloc] initWithTitle:item.label action:nil keyEquivalent:@""];
    form.identifier = @"map.operatingstyle.form";
    form.submenu = [[NSMenu alloc] initWithTitle:item.label];
    form.submenu.delegate = menus;
    menus.form = form.submenu;
    item.menuFormRepresentation = form;
    return item;
}

void retitleStyles() {
    fillOperatingStyleBar();
    mw.operatingStyleBar.accessibilityLabel = T(@"Operating style");
    mw.operatingStyleMenu.accessibilityLabel = T(@"Operating style options");
    mw.operatingStyleMenu.toolTip = T(@"No Style; Reset, Save and Info for the style chosen");
}

}  // namespace map
