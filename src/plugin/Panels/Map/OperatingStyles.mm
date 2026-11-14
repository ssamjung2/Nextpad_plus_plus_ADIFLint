// Operating styles: Social, Chasing, Contest and Portable, the Map's own settings for a way of operating.
#import "Panels/Map/MapInternal.h"
#import "Map.h"
#import "L10n.h"
#import "MapView.h"
#import "PluginHost.h"
#import "Spots.h"
#import "ToolWindow.h"
#import "Workspace.h"
#include "adif_styles.h"
#include "adif_world.h"

#include <algorithm>
#include <map>
#include <optional>
#include <set>
#include <tuple>

using namespace adifhost;

namespace worldmap {

// ── Operating styles (docs/OPERATING_STYLES_PLAN.md): Social, Chasing, Contest and Portable,
// each the Map's own settings for a way of operating (adif_styles.h). The toolbar's style menu
// chooses one; the style left keeps what it was as it was left, and its last change can be
// undone and shown. A style never moves the map, changes the band and mode, or what is chosen ──

void styleChangedElsewhere() { [[NSNotificationCenter defaultCenter] postNotificationName:ADIFOperatingStyleChangedNotification object:nil]; }

std::optional<styles::OperatingStyle> operatingStyle() { return styles::parse(setting("mapOperatingStyle")); }
std::vector<std::string> styleKeys() { return styles::ownedKeys(workflowKeys()); }
std::string styleGet(const std::string &key) { return setting(key.c_str()); }
void styleSet(const std::string &key, const std::string &value) { setSetting(key.c_str(), value); }

// This session's last change of style: What Changed shows it, Restore Previous Layout undoes it.
std::optional<styles::Transition> lastStyleChange;

void fillOperatingStyleBar();

// What is chosen on the map, kept across a change of style, which makes the map's data afresh:
// the thing itself (a square, an entity, a park, a contact's place, a station on a band), found
// again in the new data. The other kinds' indexes don't depend on the log (beacons, IOTA groups,
// POTA's parks, areas) and stay as they are.
struct ChosenThing {
    ADIFMapHit hit;
    std::string key;
    double lat = 0, lon = 0;
};
ChosenThing chosenThing() {
    ChosenThing c{mw.view.selectedHit, "", 0, 0};
    const ADIFMapHit &h = c.hit;
    if (h.kind == ADIFMapHit::Square && h.index < mw.data.squares.size()) c.key = mw.data.squares[h.index].grid;
    else if (h.kind == ADIFMapHit::Dxcc && h.index < mw.dxcc.size()) c.key = std::to_string(mw.dxcc[h.index].dxcc);
    else if (h.kind == ADIFMapHit::Park && h.index < mw.data.parks.size()) c.key = mw.data.parks[h.index].program + " " + mw.data.parks[h.index].reference;
    else if (h.kind == ADIFMapHit::Contact && h.index < mw.view.contacts.size()) c.lat = mw.view.contacts[h.index].lat, c.lon = mw.view.contacts[h.index].lon;
    else if (h.kind == ADIFMapHit::Spot && h.index < mw.view.spots.size()) c.key = mw.view.spots[h.index].spot.activator + " " + mw.view.spots[h.index].spot.band;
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

// The settings a style sets, on the map: its workflow first (the one left keeps its own, as a
// change of workflow does), then the rest. The first time (and on Reset), its Quick View is
// chosen too, which sets the layers History's names. What is chosen stays chosen when it is
// still there.
void setStyleValues(const styles::Settings &values, bool first) {
    ChosenThing chosen = chosenThing();
    if (auto it = values.find("mapWorkflow"); it != values.end() && !it->second.empty()) {
        int to = std::clamp(std::atoi(it->second.c_str()), 0, 3);
        if (to != workflow()) switchWorkflow(to);
    }
    if (auto it = values.find("mapQuickView"); first && !live() && it != values.end() && !it->second.empty()) chooseQuickView(std::atoi(it->second.c_str()));
    for (const auto &[key, value] : values)
        if (key != "mapWorkflow") setSetting(key.c_str(), value);
    syncControls();
    fillDxccPotaBars();
    applyStyle();
    fillStyle();
    fillPrograms();
    chooseAgain(chosen);
}

// A change of style made: kept for What Changed and Restore Previous Layout, and said.
void noteStyleChange(std::optional<styles::OperatingStyle> from, std::optional<styles::OperatingStyle> to, const styles::Settings &before) {
    lastStyleChange = styles::diff(from, to, before, styles::snapshot(styleKeys(), styleGet));
    fillOperatingStyleBar();
    NSString *said = to ? TF(@"{style} style: {n} settings changed", @{@"style" : T(ADIFString(styles::title(*to))), @"n" : @(lastStyleChange->changes.size())})
                        : T(@"No operating style: the map stays as it is");
    if (mw.window) NSAccessibilityPostNotificationWithUserInfo(mw.window, NSAccessibilityAnnouncementRequestedNotification,
                                                         @{NSAccessibilityAnnouncementKey : said, NSAccessibilityPriorityKey : @(NSAccessibilityPriorityHigh)});
}

// The panels as the style lays them out (Workspace.h; unless Arrange Panels is off). After the
// click that chose it: the Map itself may move into the console.
void arrangeForStyle(styles::OperatingStyle s) {
    std::string id(styles::id(s));
    dispatch_async(dispatch_get_main_queue(), ^{
        workspace::styleChosen(id);
        fillOperatingStyleBar();
    });
}

// A style chosen (or none): the one left saved as it is, the new one as it was left, else its
// defaults. None leaves the map as it is.
void chooseOperatingStyle(std::optional<styles::OperatingStyle> to) {
    std::optional<styles::OperatingStyle> from = operatingStyle();
    if (to == from) return;
    std::vector<std::string> keys = styleKeys();
    styles::Settings before = styles::snapshot(keys, styleGet);
    if (from) styles::save(*from, keys, styleGet, styleSet);
    setSetting("mapOperatingStyle", to ? std::string(styles::id(*to)) : "");
    if (to) setStyleValues(styles::target(*to, keys, styleGet), !styles::hasSaved(*to, styleGet));
    noteStyleChange(from, to, before);
    if (from == styles::OperatingStyle::Portable || to == styles::OperatingStyle::Portable) spotfeeds::policyChanged();  // its lighter spots
    styleChangedElsewhere();
    if (to) arrangeForStyle(*to);
}

// Reset: the style's defaults again, its saved changes forgotten.
void resetOperatingStyle() {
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
void saveOperatingStyle() {
    std::optional<styles::OperatingStyle> s = operatingStyle();
    if (!s) return;
    std::vector<std::string> keys = styleKeys();
    styles::saveMine(*s, keys, styleGet, styleSet);
    styles::save(*s, keys, styleGet, styleSet);
    workspace::keepStyleLayout(std::string(styles::id(*s)));  // the console's arrangement too, when it is open
    fillOperatingStyleBar();
    NSString *said = TF(@"{style}: these settings are now its own defaults", @{@"style" : T(ADIFString(styles::title(*s)))});
    if (mw.window) NSAccessibilityPostNotificationWithUserInfo(mw.window, NSAccessibilityAnnouncementRequestedNotification,
                                                         @{NSAccessibilityAnnouncementKey : said, NSAccessibilityPriorityKey : @(NSAccessibilityPriorityHigh)});
}

// The recommended defaults again: your own (Save) forgotten, and the style reset to them.
void recommendedOperatingStyle() {
    std::optional<styles::OperatingStyle> s = operatingStyle();
    if (!s) return;
    std::vector<std::string> keys = styleKeys();
    styles::Settings before = styles::snapshot(keys, styleGet);
    styles::forgetMine(*s, keys, styleSet);
    styles::forget(*s, keys, styleSet);
    setStyleValues(styles::defaults(*s), true);
    noteStyleChange(s, s, before);
    workspace::forgetStyleLayout(std::string(styles::id(*s)));
    arrangeForStyle(*s);
}

// Restore Previous Layout: the last change of style undone, the settings and the style chosen
// both; the style left keeps what it was, as when another is chosen.
void restorePreviousStyle() {
    if (!lastStyleChange) return;
    styles::Transition back = styles::reversed(*lastStyleChange);
    std::vector<std::string> keys = styleKeys();
    if (std::optional<styles::OperatingStyle> now = operatingStyle(); now && now != back.to) styles::save(*now, keys, styleGet, styleSet);
    styles::Settings values;
    for (const styles::Change &c : back.changes) values[c.key] = c.after;
    setSetting("mapOperatingStyle", back.to ? std::string(styles::id(*back.to)) : "");
    setStyleValues(values, false);
    lastStyleChange.reset();
    fillOperatingStyleBar();
    if (back.from == styles::OperatingStyle::Portable || back.to == styles::OperatingStyle::Portable) spotfeeds::policyChanged();
    styleChangedElsewhere();
    dispatch_async(dispatch_get_main_queue(), ^{ workspace::restoreBeforeStyle(); });  // the panels as they were too
}

// A setting as What Changed names it, and its value, in the words of the sidebar, the toolbar and
// Style Options; a value not set reads as the setting's first. `wf`: the workflow then (whose
// Quick Views the number counts).
std::pair<std::string, std::string> describeStyleSetting(const std::string &key, const std::string &value, int wf) {
    auto onOff = [&](bool fallback) { return tr((value.empty() ? fallback : value == "1") ? "On" : "Off"); };
    auto pick = [&](NSArray<NSString *> *titles, int fallback) {
        int i = value.empty() ? fallback : std::atoi(value.c_str());
        return i >= 0 && i < (int)titles.count ? ADIFStd(T(titles[(NSUInteger)i])) : value;
    };
    if (key == "mapWorkflow") return {tr("Workflow"), pick(@[ N(@"History"), N(@"Live"), N(@"DX Chase"), N(@"POTA") ], 0)};
    if (key == "mapQuickView") {
        int i = value.empty() ? 0 : std::atoi(value.c_str());
        std::string v = i < 0                                                ? tr("None (the layers changed since)")
                        : wf == 0 && (size_t)i < std::size(kHistoryViews) ? tr(kHistoryViews[i].title)
                        : wf > 0 && (size_t)i < kLiveViewCount             ? tr(kLiveViews[i].title)
                                                                           : tr("One of yours");
        return {tr("Quick View"), v};
    }
    if (key == "mapPalette") return {tr("Palette"), pick(kPaletteTitles, 0)};
    if (key == "mapTextSize") return {tr("Map text"), pick(@[ N(@"Standard##text"), N(@"Large##text") ], 0)};
    if (key == "mapColorBy")
        return {tr("Colour by"), pick(@[ N(@"Colour by confirmation"), N(@"Colour by band"), N(@"Colour by mode"), N(@"Colour by QSO count"), N(@"Colour by year first worked") ], 0)};
    if (key == "mapListKind") return {tr("List"), pick(@[ N(@"Selected"), N(@"Contacts"), N(@"Parks"), N(@"Spots"), N(@"Recent"), N(@"Issues"), N(@"DXCC") ], 0)};
    if (key == "mapSpotsProgram") return {tr("Program"), tr(value == "-" ? "Plain DX only" : value == "POTA" ? "POTA only" : "Any program")};
    if (key == "mapSpotsDxOnly") return {tr("Only DX"), onOff(wf == 2)};  // DX Chase's at first
    static const std::map<std::string, std::pair<const char *, bool>> kBoxes = {
        {"mapRings", {N_("Distance rings from my grid"), false}}, {"mapGreyLine", {N_("Grey line"), false}},  {"mapDayNight", {N_("Day and night"), false}},
        {"mapSolar", {N_("Space weather"), false}},               {"mapAurora", {N_("Aurora"), false}},      {"mapContacts", {N_("QSO markers"), false}},
        {"mapPaths", {N_("Contact paths"), false}},               {"mapMine", {N_("Home station"), true}},   {"mapBeacons", {N_("NCDXF beacons"), false}},
    };
    if (auto it = kBoxes.find(key); it != kBoxes.end()) return {tr(it->second.first), onOff(it->second.second)};
    for (const LayerUi &l : kLayerUi) {
        std::string layer = ADIFStd(T(l.title));
        bool spots = l.id == kLayerSpots;
        if (l.showKey && key == l.showKey) return {spots ? layer : trf("{layer}: worked", {{"layer", layer}}), onOff(l.showOn)};
        if (key == l.overlayKey) return {spots ? tr("Lines from the spotters") : trf("{layer}: all", {{"layer", layer}}), onOff(l.overlayOn)};
        if (key == l.labelsKey) return {trf("{layer}: labels", {{"layer", layer}}), onOff(true)};
    }
    return {key, value.empty() ? tr("as at first") : value};
}

// Each style's colour, on its segment when chosen: Social purple (people), Chasing orange (the hunt),
// Contest red (competition), Portable green (outdoors). Apart from the workflows' blue.
NSColor *styleColour(styles::OperatingStyle s) { return theme::styleAccent((int)s); }  // Theme.h's accents

static NSString *const kStyleTips[styles::kStyleCount] = {
    N(@"Social: a comfortable QSO with context. Your log's contacts and lines to them, with distance and bearing; spots quiet"),
    N(@"Chasing: the next needed contact. DX Chase, the stations needed on their band first, with DXCC shading and the grey line"),
    N(@"Contest: valid contacts quickly. Live, every spot with its call, CQ zones, high contrast; nothing else moves"),
    N(@"Portable: operate in the field. Your log's contacts, distance rings, larger high-contrast text; no feed starts by itself")};

// Info: the style chosen and what it is for; whose defaults it starts from (the recommended, or
// yours from Save) and what differs from them now; the last change of style, setting by setting.
// Its buttons: Restore Previous Layout, and the recommended defaults again once you saved your own.
void showStyleInfo() {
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
        [grid setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];  // its columns as wide as their words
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
        std::stable_partition(changes.begin(), changes.end(), [](const styles::Change &c) { return c.key == "mapWorkflow" || c.key == "mapQuickView"; });
        std::stable_partition(changes.begin(), changes.end(), [](const styles::Change &c) { return c.key == "mapWorkflow"; });
        return changes;
    };
    auto workflowOf = [](const styles::Settings &v) {
        auto it = v.find("mapWorkflow");
        return it == v.end() || it->second.empty() ? 0 : std::clamp(std::atoi(it->second.c_str()), 0, 3);
    };
    NSMutableArray<NSView *> *parts = [NSMutableArray array];
    // The style, what it is for, and whose defaults.
    [parts addObject:label(now ? T(ADIFString(styles::title(*now))) : T(@"No style"), NSFont.systemFontSize + 1, NSFontWeightSemibold,
                           now ? styleColour(*now) : NSColor.labelColor)];
    if (now) {
        [parts addObject:label(T(kStyleTips[(int)*now]), small, NSFontWeightRegular, theme::faint())];
        bool mine = styles::hasMine(*now, styleGet);
        [parts addObject:label(mine ? T(@"Its defaults: yours, saved with Save") : T(@"Its defaults: the recommended ones"), small, NSFontWeightMedium,
                               NSColor.labelColor)];
        NSTextField *panels = label(TF(@"Its panels: {layout}", @{@"layout" : ADIFString(workspace::styleLayoutName(std::string(styles::id(*now))))}), small,
                                    NSFontWeightRegular, theme::faint());
        panels.identifier = @"map.operatingStyle.layout";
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
            [parts addObject:table(rows, @"map.operatingStyle.differs")];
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
            if (c.key == "mapWorkflow") wfBefore = std::clamp(std::atoi(c.before.c_str()), 0, 3), wfAfter = std::clamp(std::atoi(c.after.c_str()), 0, 3);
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
        [parts addObject:label(rows.count > 1 ? TP(@"{n} setting changed", @"{n} settings changed", (long long)rows.count - 1) : T(@"Nothing on the map changed"),
                               small, NSFontWeightRegular, theme::faint())];
        if (rows.count > 1) [parts addObject:table(rows, @"map.operatingStyle.changes")];
    }
    // Its buttons.
    NSMutableArray<NSView *> *buttons = [NSMutableArray array];
    __block NSPopover *pop = nil;
    NSButton *restore = [NSButton buttonWithTitle:T(@"Restore Previous Layout") target:nil action:nil];
    restore.controlSize = NSControlSizeSmall;
    restore.font = [NSFont systemFontOfSize:small];
    restore.identifier = @"map.operatingStyle.restore";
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
        recommended.identifier = @"map.operatingStyle.recommended";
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
    body.identifier = @"map.operatingStyle.info";
    for (NSView *v in parts)
        if ([v isKindOfClass:NSTextField.class] && ((NSTextField *)v).cell.wraps) [body setCustomSpacing:8 afterView:v];
    NSViewController *vc = [[NSViewController alloc] init];
    vc.view = body;
    pop = [[NSPopover alloc] init];
    pop.behavior = NSPopoverBehaviorTransient;
    pop.contentViewController = vc;
    theme::hostPopover(pop);
    [body layoutSubtreeIfNeeded];
    CGFloat wide = 0;
    for (NSView *v in parts) wide = std::max(wide, std::min<CGFloat>(380, v.fittingSize.width));
    for (NSView *v in parts)
        if (![v isKindOfClass:NSTextField.class]) wide = std::max(wide, v.fittingSize.width);
    pop.contentSize = NSMakeSize(wide + body.edgeInsets.left + body.edgeInsets.right, body.fittingSize.height);
    [pop showRelativeToRect:mw.operatingStyleMenu.bounds ofView:mw.operatingStyleMenu preferredEdge:NSRectEdgeMaxY];
    mw.styleChangesPopover = pop;
}

// The styles' segments (the one chosen selected, a dot after its name once its settings were
// changed), and their menu: No Style, Reset, Restore Previous Layout, What Changed.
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
    bar.accessibilityValue = now ? (changed ? TF(@"{style}, changed", @{@"style" : T(ADIFString(styles::title(*now)))}) : T(ADIFString(styles::title(*now))))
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
    reset.toolTip = now ? TF(@"{style} as at first: its defaults again (yours from Save, else the recommended); the changes you made since are forgotten",
                             @{@"style" : styleName})
                        : T(@"Choose a style first");
    ADIFBlockMenuItem(reset, ^{ resetOperatingStyle(); });
    NSMenuItem *save = [menu addItemWithTitle:T(@"Save") action:nil keyEquivalent:@""];
    save.enabled = changed || (now && workspace::styleLayoutDiffers(std::string(styles::id(*now))));  // its settings, or the panels moved
    save.toolTip = now ? TF(@"Keep these settings as {style}'s own defaults: what it starts from, and what Reset gives back (Info has the recommended ones again)",
                            @{@"style" : styleName})
                       : T(@"Choose a style first");
    ADIFBlockMenuItem(save, ^{ saveOperatingStyle(); });
    NSMenuItem *info = [menu addItemWithTitle:T(@"Info...") action:nil keyEquivalent:@""];
    info.toolTip = T(@"What the style is for, how the map differs from its defaults, and the last change of style (with Restore Previous Layout)");
    ADIFBlockMenuItem(info, ^{ showStyleInfo(); });
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *arrange = [menu addItemWithTitle:T(@"Arrange Panels") action:nil keyEquivalent:@""];
    arrange.state = workspace::stylesArrange() ? NSControlStateValueOn : NSControlStateValueOff;
    arrange.identifier = @"map.operatingStyle.arrange";
    arrange.toolTip = T(@"Choosing a style puts the panels in its layout in the Operating Console (yours, after Save); off, a style changes only the map");
    ADIFBlockMenuItem(arrange, ^{
        workspace::setStylesArrange(!workspace::stylesArrange());
        fillOperatingStyleBar();
    });
}

}  // namespace worldmap
