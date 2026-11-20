// Settings' Map Display page: how the Map looks, in groups; each choice applies at once and is kept (it was Map Appearance).
#import "Settings/Pages/MapDisplayPage.h"

#import "Foundation/L10n.h"
#import "Foundation/Observe.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "Services/MapDisplay.h"
#import "Services/Opportunities.h"
#import "Services/ParkOutlines.h"
#import "UI/Cards.h"
#import "UI/Controls.h"
#import "UI/Night.h"
#import "UI/Theme.h"

#include <algorithm>
#include <set>
#include <string>
#include <utility>
#include <vector>

using namespace adifhost;
using namespace mapdisplay;

namespace {

// Style Options: how the map looks, in sections; each choice applies at once and is kept.
struct StyleChoice {
    const char *key;
    NSString *ident;
    int fallback;
    NSArray<NSString *> *titles;  // a popup; nil: a checkbox
    NSString *title, *tip;
};

// The view with this identifier inside v, or nil (as the Map's own, Map.mm).
NSView *findView(NSView *v, NSString *ident) {
    if ([v.identifier isEqualToString:ident]) return v;
    for (NSView *sub in v.subviews)
        if (NSView *found = findView(sub, ident)) return found;
    return nil;
}

}  // namespace

@implementation ADIFMapDisplayPage {
    // Style Options' controls and their settings, to show what is saved (after Reset, or a box in the
    // sidebar that is also here).
    std::vector<std::pair<StyleChoice, NSControl *>> _styleControls;
    // Each group's card, with the popups whose choices its heading sums up.
    std::vector<std::pair<ADIFCard *, NSArray<NSPopUpButton *> *>> _styleGroups;
    NSView *_styleBody;
    NSTextField *_nightNote;  // under the palette while Night Mode is on: why it can't be chosen
    NSUInteger _shown;        // how many times the controls were shown again (changed: below)
}

- (NSArray<NSView *> *)sections {
    // The Map's own changes (fillStyle's post: its sidebar, a style, the legend dragged), Night Mode and park outlines downloaded,
    // shown at once, the Map open or not. Only shown: nothing here is written on a post.
    __weak ADIFMapDisplayPage *weakSelf = self;
    ui::observe(ADIFMapDisplayChangedNotification, nil, self, ^(NSNotification *note) {
        ADIFMapDisplayPage *me = weakSelf;
        if (me && note.object != me) [me showStyle];
    });
    ui::observe(ADIFNightModeChangedNotification, nil, self, ^(NSNotification *) { [weakSelf showStyle]; });
    ui::observe(ADIFParkOutlinesChangedNotification, nil, self, ^(NSNotification *) { [weakSelf showStyle]; });
    return @[ [self buildStyleOptions] ];
}

// A control wrote its setting: the Map draws it, as the control did beside the Map, and shows the page again through its post
// (fillStyle's). The Map not made yet, the page shows it again itself (Sun at follows Day and night), once either way.
- (void)changed:(Change)change {
    NSUInteger before = _shown;
    [NSNotificationCenter.defaultCenter postNotificationName:ADIFMapDisplayChangedNotification object:self userInfo:@{ADIFMapDisplayChangeKey : @(change)}];
    if (_shown == before) [self showStyle];
}

// The controls as saved, and which of them can be used now (the Map's fillStyle did it for Map Appearance).
- (void)showStyle {
    ++_shown;
    // What the rules ask of the look, from the keys the Map reads them from, with its defaults (Map.mm's savedStyle).
    struct {
        bool paths, spots, dayNight, greyLine;
    } s = {flag("mapPaths", false), flag("mapShowSpots", false), flag("mapDayNight", false), flag("mapGreyLine", false)};
    [self syncStyleControls];
    if (!_styleBody) return;
    NSView *root = _styleBody;
    if (NSPopUpButton *p = (NSPopUpButton *)findView(root, @"map.style.palette")) [p selectItemAtIndex:number("mapPalette", 0, 4)];
    for (NSString *ident in @[ @"map.style.line", @"map.style.width", @"map.style.strength" ])
        if (NSControl *c = (NSControl *)findView(root, ident)) c.enabled = s.paths;
    if (NSControl *c = (NSControl *)findView(root, @"map.style.arcs")) c.enabled = s.paths || s.spots;  // the spots' lines arch too
    if (NSControl *c = (NSControl *)findView(root, @"map.style.rings")) c.enabled = !opportunities::stationHome().empty();  // the Map's home
    if (NSControl *c = (NSControl *)findView(root, @"map.style.sunTime")) c.enabled = s.dayNight || s.greyLine;
    if (NSControl *c = (NSControl *)findView(root, @"map.style.palette")) c.enabled = !ADIFNightMode();  // Night Mode sets it
    _nightNote.hidden = !ADIFNightMode();                                                                // and says so
    if (NSControl *c = (NSControl *)findView(root, @"map.style.parkOutlines")) c.enabled = !parkoutlines::all().empty();
    for (NSString *ident in @[ @"map.style.spotters", @"map.style.spotLines", @"map.style.spotMode", @"map.style.spotFreq", @"map.style.spotAge", @"map.style.spotTime", @"map.style.spotSnr",
                               @"map.style.spotFade", @"map.style.spotRate" ])
        if (NSControl *c = (NSControl *)findView(root, ident)) c.enabled = s.spots;
}

- (void)syncStyleControls {
    for (const auto &[c, control] : _styleControls) {
        if (c.titles) [(NSPopUpButton *)control selectItemAtIndex:std::clamp(number(c.key, c.fallback, (int)c.titles.count - 1), 0, (int)c.titles.count - 1)];
        else ((NSButton *)control).state = flag(c.key, c.fallback) ? NSControlStateValueOn : NSControlStateValueOff;
    }
    for (const auto &[card, popups] : _styleGroups) {
        NSMutableArray *chosen = [NSMutableArray array];
        for (NSPopUpButton *p in popups) [chosen addObject:p.titleOfSelectedItem ?: @""];
        card.header.summary = [chosen componentsJoinedByString:@" · "];
    }
}

// Style Options: how the map looks, a card in the selected panel, in groups (each opens and closes,
// remembered); each choice applies at once and is kept.
- (NSView *)buildStyleOptions {
    _styleControls.clear();
    _styleGroups.clear();
    __weak ADIFMapDisplayPage *weakSelf = self;
    struct Group {
        NSString *ident, *title, *symbol;
        NSMutableArray<NSView *> *views;
    };
    std::vector<Group> groups;
    auto section = [&](NSString *ident, NSString *title, NSString *symbol) { groups.push_back({ident, title, symbol, [NSMutableArray array]}); };
    auto note = [&](NSString *text) {  // a label over the boxes after it
        NSTextField *t = ADIFLabel(text);
        t.font = theme::small();
        t.textColor = theme::faint();
        [groups.back().views addObject:t];
    };
    auto add = [&](const StyleChoice &c) {
        NSControl *control;
        __weak ADIFMapDisplayPage *page = weakSelf;  // the blocks' own (the lambda has only a reference to weakSelf)
        if (c.titles) {
            NSPopUpButton *pop = ADIFPopup(c.titles);
            std::string key = c.key;
            ADIFOnAction(pop, ^{
                setSetting(key.c_str(), std::to_string(pop.indexOfSelectedItem));
                [page changed:kPopup];  // the Map: applyStyle(); fillStyle(); fillPrograms(); (program swatches follow the palette)
            });
            [pop setContentCompressionResistancePriority:200 forOrientation:NSLayoutConstraintOrientationHorizontal];  // the panel's width rules
            control = pop;
            note(c.title);  // its name over it: the panel is narrow
        } else {
            NSButton *box = ADIFCheckbox(c.title, flag(c.key, c.fallback));
            std::string key = c.key;
            ADIFOnAction(box, ^{
                saveFlag(key.c_str(), box.state == NSControlStateValueOn);
                [page changed:kBox];  // the Map: applyStyle(); fillStyle();
            });
            control = box;
        }
        control.identifier = c.ident;
        control.toolTip = T(c.tip);
        [groups.back().views addObject:control];
        _styleControls.emplace_back(c, control);
    };
    section(@"colours", N(@"Colours"), @"paintpalette");
    add({"mapPalette", @"map.style.palette", 0, kPaletteTitles, N(@"Palette:"),
         N(@"Colour-blind safe: colours that stay apart for red-green and blue-yellow colour blindness. Light: for printing. Night (red): red on "
         @"black, to keep your night vision")});
    // Under the palette while Night Mode is on (showStyle): the reason it can't be chosen, as the switch is on another page.
    _nightNote = ui::wrapping(@"Night Mode sets the Night (red) palette while it is on (Preferences).", NSFont.smallSystemFontSize, theme::faint());
    _nightNote.identifier = @"map.style.nightNote";
    [groups.back().views addObject:_nightNote];
    section(@"markers", N(@"Markers"), @"mappin.and.ellipse");
    add({"mapMarkerSize", @"map.style.size", 1, @[ N(@"Small"), N(@"Medium##size"), N(@"Large"), N(@"Extra large") ], N(@"Size:"), nil});
    add({"mapMarkerShape", @"map.style.shape", 0, @[ N(@"By layer: dots, triangles, diamonds"), N(@"All circles"), N(@"All squares") ], N(@"Shape:"), nil});
    add({"mapContactMarker", @"map.style.contact", 0, @[ N(@"Pins"), N(@"Dots"), N(@"Crosshairs") ], N(@"Contacts:"), nil});
    section(@"areas", N(@"Worked areas"), @"square.grid.3x3.fill");
    add({"mapSquareFill", @"map.style.fill", 0, @[ N(@"Solid##fill"), N(@"See-through"), N(@"Outlines") ], N(@"Grid squares:"), nil});
    add({"mapAreaShade", @"map.style.shade", 1, @[ N(@"Light##shade"), N(@"Medium##shade"), N(@"Strong##shade") ], N(@"Other areas:"),
         N(@"How strongly worked countries, states, counties and zones are shaded")});
    add({"mapHatch", @"map.style.hatch", 0, nil, N(@"Hatch what isn't confirmed"),
         N(@"Worked squares, countries and areas not yet confirmed get diagonal lines, so confirmation shows without relying on colour")});
    section(@"lines", N(@"Lines to contacts"), @"line.diagonal");
    add({"mapLineStyle", @"map.style.line", 0, @[ N(@"Solid##line"), N(@"Dashed"), N(@"Dotted") ], N(@"Line:"), nil});
    add({"mapLineWidth", @"map.style.width", 1, @[ N(@"Thin"), N(@"Medium##width"), N(@"Thick") ], N(@"Width:"), nil});
    add({"mapLineOpacity", @"map.style.strength", 1, @[ N(@"Faint"), N(@"Medium##strength"), N(@"Solid##strength") ], N(@"Strength:"),
         N(@"Each line is its contact's marker colour; this is how strongly it shows")});
    add({"mapArcs", @"map.style.arcs", 1, nil, N(@"Arch over the globe"),
         N(@"On the globe, draw each line as an arch rising over it (for looks: the true path, and the beam heading, is the straight line "
         @"you get with this off)")});
    section(@"spots", N(@"Spots"), @"antenna.radiowaves.left.and.right");
    add({"mapSpotterStyle", @"map.style.spotters", spotterStyleFallback(), @[ N(@"Hidden##spotters"), N(@"Faint grey"), N(@"Markers"), N(@"Markers and calls") ],
         N(@"Spotters:"),
         N(@"The stations that heard the spots (a cluster's spotters, RBN skimmers; for PSKReporter, you), each a triangle. Point at a "
         @"spot or a spotter for its lines")});
    add({"mapSpotLineStyle", @"map.style.spotLines", 0, @[ N(@"In the spot's colour"), N(@"Faint, in the spot's colour"), N(@"Faint grey") ], N(@"Lines:"),
         N(@"The lines from the spotters (the Spots layer's Overlay). The spot under the pointer always shows its lines in its own colour")});
    note(N(@"Labels show:"));
    add({"mapSpotLabelMode", @"map.style.spotMode", 1, nil, N(@"Mode"), N(@"Under each spot's call (the Spots layer's Labels): its mode")});
    add({"mapSpotLabelFreq", @"map.style.spotFreq", 0, nil, N(@"Frequency"), N(@"Under each spot's call: its frequency in kHz")});
    add({"mapSpotLabelAge", @"map.style.spotAge", 1, nil, N(@"Time since spotted"), N(@"Under each spot's call: how long ago it was spotted")});
    add({"mapSpotLabelTime", @"map.style.spotTime", 0, nil, N(@"Last heard"),
         N(@"Under each spot's call: the time (UTC) it was last heard")});
    add({"mapSpotLabelSnr", @"map.style.spotSnr", 1, nil, N(@"Signal report"),
         N(@"Under each spot's call: the signal report in dB, from an RBN skimmer or PSKReporter")});
    add({"mapSpotFade", @"map.style.spotFade", 1, nil, N(@"Fade older spots"),
         N(@"Spots older than 10 minutes fainter, down to half at the Spots filter's age")});
    add({"mapSpotRate", @"map.style.spotRate", 0, nil, N(@"Show the spot rate"),
         N(@"The spots a minute, and the last five minutes' average, in the map's top right corner (the Spots filters apply)")});
    section(@"parks", N(@"POTA parks"), @"leaf");
    add({"mapParkOutlines", @"map.style.parkOutlines", 0, @[ N(@"Badge and outline"), N(@"Outline only") ], N(@"Parks with an outline:"),
         N(@"For the parks whose outlines you downloaded (Settings, POTA Parks, Park Outlines): a badge on the outline, or the outline "
         @"and the park's label alone once it is big enough to see (zoomed further out, the badge again)")});
    section(@"sun", N(@"Sun"), @"sun.max");
    add({"mapDayNight", @"map.style.dayNight", 0, nil, N(@"Day and night"), N(@"The night side shaded, deeper as the sun goes further down, and the "
                                                                          @"line between day and night; the sun where it is overhead")});
    add({"mapGreyLine", @"map.style.greyLine", 0, nil, N(@"Grey line"),
         N(@"The twilight band, where the sun has set but is less than 6 degrees down (civil twilight), tinted gold: a common time for "
         @"long-distance openings")});
    add({"mapSunTime", @"map.style.sunTime", 0, @[ N(@"Now"), N(@"The selected QSO's time") ], N(@"Sun at:"),
         N(@"Draw day and night for now (updated each minute), or for the time of the QSO you clicked")});
    section(@"map", N(@"On the map"), @"map");
    add({"mapReference", @"map.style.reference", 1, @[ N(@"Strong##reference"), N(@"Subtle"), N(@"Faint##reference") ], N(@"Reference layers:"),
         N(@"How strongly the grid, the overlays' lines and names, and the distance rings show: subtle or faint, your QSOs, parks and "
         @"spots stand out from them")});
    add({"mapLegend", @"map.style.legend", 1, @[ N(@"Off##legend"), N(@"Top right"), N(@"Bottom left"), N(@"Top left"), N(@"Bottom right") ], N(@"Legend:"),
         N(@"The key to the map's colours and markers; click a spot's kind or band, or another program, in it to hide or show those. Drag it to another corner")});
    add({"mapLegendLayout", @"map.style.legendLayout", 0, @[ N(@"Column"), N(@"Across the map") ], N(@"Legend layout:"),
         N(@"A column in its corner, or a band across the map's top or bottom edge")});
    add({"mapTextSize", @"map.style.textSize", 0, @[ N(@"Standard##text"), N(@"Large##text") ], N(@"Map text:"),
         N(@"How big the map's labels, legend, tags and information box are")});
    add({"mapFlags", @"map.style.flags", 1, nil, N(@"Country flags"),
         N(@"A flag before each DXCC entity and station: in the list's Country and DXCC entity columns and the selected panel's title")});
    add({"mapSpotlight", @"map.style.spotlight", 0, nil, N(@"Spotlight what's chosen"),
         N(@"With something clicked on the map, dim the rest of it: the chosen marker, square, area, outline or box stays clear")});
    add({"mapRings", @"map.style.rings", 0, nil, N(@"Distance rings from my grid"), nil});
    NSButton *reset = [NSButton buttonWithTitle:T(@"Reset to Defaults") target:nil action:nil];
    reset.identifier = @"map.style.reset";
    reset.toolTip = T(@"Every Map Display setting back as it was at first (the Map's layers stay as they are)");
    ADIFOnAction(reset, ^{
        for (const char *key : {"mapPalette", "mapMarkerSize", "mapMarkerShape", "mapContactMarker", "mapSquareFill", "mapAreaShade", "mapLineStyle",
                                "mapLineWidth", "mapLineOpacity", "mapArcs", "mapLegend", "mapLegendLayout", "mapSpotRate", "mapTextSize", "mapHatch", "mapRings", "mapDayNight", "mapGreyLine", "mapSunTime",
                                "mapSpotters", "mapSpotterStyle", "mapSpotLineStyle", "mapSpotLabelMode", "mapSpotLabelFreq", "mapSpotLabelAge",
                                "mapSpotLabelTime", "mapSpotLabelSnr", "mapSpotFade", "mapParkOutlines", "mapReference", "mapSpotlight", "mapFlags"})
            setSetting(key, "");
        [weakSelf changed:kReset];  // the Map: applyStyle(); fillPrograms(); fillStyle();
    });
    // The groups, each a card closed at first (its heading sums up what is chosen in it): the ones
    // opened are remembered.
    std::set<std::string> opened;
    for (const std::string &n : splitSetting("mapStyleGroupsOpen", ',')) opened.insert(n);
    NSMutableArray<NSView *> *parts = [NSMutableArray array];
    for (size_t i = 0; i < groups.size(); ++i) {
        const Group &g = groups[i];
        NSStackView *body = [NSStackView stackViewWithViews:g.views];
        body.orientation = NSUserInterfaceLayoutOrientationVertical;
        body.alignment = NSLayoutAttributeLeading;
        body.spacing = 6;
        for (NSView *v in g.views) {
            if ([v isKindOfClass:NSPopUpButton.class]) {
                [v.widthAnchor constraintEqualToAnchor:body.widthAnchor].active = YES;  // as wide as the panel
                [body setCustomSpacing:9 afterView:v];
            } else if (v == _nightNote) {
                [v.widthAnchor constraintEqualToAnchor:body.widthAnchor].active = YES;  // it wraps at the page's width
            } else if ([v isKindOfClass:NSTextField.class]) {
                [body setCustomSpacing:3 afterView:v];  // a name, close to its popup or boxes
            }
        }
        ADIFCard *group = [[ADIFCard alloc] initWithIdentifier:[@"map.stylegroup." stringByAppendingString:g.ident] title:g.title symbol:g.symbol body:body level:1];
        NSMutableArray<NSPopUpButton *> *popups = [NSMutableArray array];
        for (NSView *v in g.views)
            if ([v isKindOfClass:NSPopUpButton.class]) [popups addObject:(NSPopUpButton *)v];
        _styleGroups.emplace_back(group, popups);
        std::string name = ADIFStd(g.ident);
        group.open = opened.count(name) > 0;
        group.onToggle = ^(BOOL open) {
            std::set<std::string> now;
            for (const std::string &n : splitSetting("mapStyleGroupsOpen", ',')) now.insert(n);
            if (open) now.insert(name);
            else now.erase(name);
            std::string v;
            for (const std::string &n : now) v += (v.empty() ? "" : ",") + n;
            setSetting("mapStyleGroupsOpen", v);
        };
        group.rule = i > 0;  // flat groups like the Layers pane's; the first sits right under the card's heading
        [parts addObject:group];
    }
    [parts addObject:reset];
    NSStackView *all = [NSStackView stackViewWithViews:parts];
    all.orientation = NSUserInterfaceLayoutOrientationVertical;
    all.alignment = NSLayoutAttributeLeading;
    all.spacing = 6;
    [all setCustomSpacing:10 afterView:parts[parts.count - 2]];
    for (NSView *v in parts)
        if (v != reset) [v.widthAnchor constraintEqualToAnchor:all.widthAnchor].active = YES;
    all.identifier = @"map.style";
    _styleBody = all;
    [self showStyle];
    return all;
}

- (NSView *)firstControl {
    if (_styleGroups.empty() || _styleControls.empty()) return nil;
    ADIFCard *colours = _styleGroups.front().first;
    return colours.open ? _styleControls.front().second : colours.header;
}

// Settings' summarize, on every open: the page as saved.
- (void)summarizeGroups {
    [self showStyle];
}

// A setting search found here: the group holding it opened, as a click on its heading opens it (not remembered: the search didn't
// choose it).
- (void)revealMatch:(NSView *)match {
    for (const auto &[card, popups] : _styleGroups)
        if (match && [match isDescendantOf:card]) card.open = YES;
}

@end
