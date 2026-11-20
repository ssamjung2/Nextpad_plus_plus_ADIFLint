// Settings' Map Display page: how the Map looks, in groups; each choice applies at once and is kept (it was Map Appearance).
#import "Settings/Pages/MapDisplayPage.h"
#import "Settings/SettingsInternal.h"

#import "Foundation/L10n.h"
#import "Foundation/Observe.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "Services/MapDisplay.h"
#import "Services/Opportunities.h"
#import "Services/ParkOutlines.h"
#import "UI/Controls.h"
#import "UI/Night.h"
#import "UI/Theme.h"
#import "UI/WrapRow.h"

#include <algorithm>
#include <string>
#include <utility>
#include <vector>

using namespace adifhost;
using namespace mapdisplay;
using namespace settingsinternal;

namespace {

// A choice of how the Map looks: the setting it is kept in, its control's identifier, its value at first, a popup's items (nil:
// a switch), its name and its tooltip.
struct DisplayChoice {
    const char *key;
    NSString *ident;
    int fallback;
    NSArray<NSString *> *titles;  // a popup; nil: a switch
    NSString *title, *tip;
};

}  // namespace

@implementation ADIFMapDisplayPage {
    // The page's controls, each with its choice, to show what is saved (after Reset, or a choice made in the Map's sidebar that is
    // also here).
    std::vector<std::pair<DisplayChoice, NSControl *>> _controls;
    // Each group's identifier, with the popups whose choices its heading sums up.
    std::vector<std::pair<NSString *, NSArray<NSPopUpButton *> *>> _groupPopups;
    NSTextField *_nightNote;  // under the palette while Night Mode is on: why it can't be chosen
    NSUInteger _filled;       // how many times the controls were filled again (choiceChanged: below)
}

- (NSArray<NSView *> *)sections {
    // The Map's own changes (fillStyle's post: its sidebar, an operating style, the legend dragged), Night Mode and park outlines
    // downloaded, shown at once, the Map open or not. Only shown: nothing here is written on a post.
    __weak ADIFMapDisplayPage *weakSelf = self;
    ui::observe(ADIFMapDisplayChangedNotification, nil, self, ^(NSNotification *note) {
        ADIFMapDisplayPage *me = weakSelf;
        if (me && note.object != me) [me fillDisplay];
    });
    ui::observe(ADIFNightModeChangedNotification, nil, self, ^(NSNotification *) { [weakSelf fillDisplay]; });
    ui::observe(ADIFParkOutlinesChangedNotification, nil, self, ^(NSNotification *) { [weakSelf fillDisplay]; });
    return [self displaySections];
}

// A control wrote its setting: the Map draws it, as the control did beside the Map, and fills the page again through its post
// (fillStyle's). The Map not made yet, the page fills itself again (Sun at follows Day and night), once either way.
- (void)choiceChanged:(Change)change {
    NSUInteger before = _filled;
    [NSNotificationCenter.defaultCenter postNotificationName:ADIFMapDisplayChangedNotification object:self userInfo:@{ADIFMapDisplayChangeKey : @(change)}];
    if (_filled == before) [self fillDisplay];
}

// The control named settings.mapdisplay.<name>, or nil.
- (NSControl *)controlNamed:(NSString *)name {
    NSString *ident = [@"settings.mapdisplay." stringByAppendingString:name];
    for (const auto &[c, control] : _controls)
        if ([c.ident isEqualToString:ident]) return control;
    return nil;
}

// The controls as saved, and which of them can be used now (the Map's fillStyle did it while the controls were beside the Map).
- (void)fillDisplay {
    ++_filled;
    // What the rules ask of the look, from the keys the Map reads them from, with its defaults (Map.mm's savedStyle).
    struct {
        bool paths, spots, dayNight, greyLine;
    } s = {flag("mapPaths", false), flag("mapShowSpots", false), flag("mapDayNight", false), flag("mapGreyLine", false)};
    [self fillChoices];
    if (NSPopUpButton *p = (NSPopUpButton *)[self controlNamed:@"palette"]) [p selectItemAtIndex:number("mapPalette", 0, 4)];
    for (NSString *name in @[ @"line", @"width", @"strength" ])
        if (NSControl *c = [self controlNamed:name]) c.enabled = s.paths;
    if (NSControl *c = [self controlNamed:@"arcs"]) c.enabled = s.paths || s.spots;  // the spots' lines arch too
    if (NSControl *c = [self controlNamed:@"rings"]) c.enabled = !opportunities::stationHome().empty();  // the Map's home
    if (NSControl *c = [self controlNamed:@"sunTime"]) c.enabled = s.dayNight || s.greyLine;
    if (NSControl *c = [self controlNamed:@"palette"]) c.enabled = !ADIFNightMode();  // Night Mode sets it
    _nightNote.hidden = !ADIFNightMode();                                             // and says so
    if (NSControl *c = [self controlNamed:@"parkOutlines"]) c.enabled = !parkoutlines::all().empty();
    for (NSString *name in @[ @"spotters", @"spotLines", @"spotMode", @"spotFreq", @"spotAge", @"spotTime", @"spotSnr", @"spotFade", @"spotRate" ])
        if (NSControl *c = [self controlNamed:name]) c.enabled = s.spots;
    // A row's name is dimmed with its control, as a checkbox's title was.
    for (const auto &[c, control] : _controls) {
        NSStackView *row = [control.superview isKindOfClass:NSStackView.class] ? (NSStackView *)control.superview : nil;
        if (NSTextField *name = [row.arrangedSubviews.firstObject isKindOfClass:NSTextField.class] ? row.arrangedSubviews.firstObject : nil)
            name.textColor = control.enabled ? NSColor.labelColor : NSColor.disabledControlTextColor;
    }
}

// Each control as its setting is saved, and each group's heading its popups' choices.
- (void)fillChoices {
    for (const auto &[c, control] : _controls) {
        if (c.titles) [(NSPopUpButton *)control selectItemAtIndex:std::clamp(number(c.key, c.fallback, (int)c.titles.count - 1), 0, (int)c.titles.count - 1)];
        else ((NSSwitch *)control).state = flag(c.key, c.fallback) ? NSControlStateValueOn : NSControlStateValueOff;
    }
    for (const auto &[group, popups] : _groupPopups) {
        NSMutableArray *chosen = [NSMutableArray array];
        for (NSPopUpButton *p in popups) [chosen addObject:p.titleOfSelectedItem ?: @""];
        [self say:[chosen componentsJoinedByString:@" · "] ofGroup:group];
    }
}

// The page's sections: how the Map looks, in Settings' groups (each always open, its heading summing up its popups' choices), then
// Reset to Defaults; each choice applies at once and is kept.
- (NSArray<NSView *> *)displaySections {
    _controls.clear();
    _groupPopups.clear();
    __weak ADIFMapDisplayPage *weakSelf = self;
    struct Group {
        NSString *ident, *title, *symbol;
        NSMutableArray<NSView *> *views;
        NSMutableArray<NSPopUpButton *> *popups;
    };
    std::vector<Group> groups;
    auto group = [&](NSString *ident, NSString *title, NSString *symbol) {
        groups.push_back({ident, title, symbol, [NSMutableArray array], [NSMutableArray array]});
    };
    auto note = [&](NSString *text) {  // a label over the switches after it
        NSTextField *t = ADIFLabel(text);
        t.font = theme::small();
        t.textColor = theme::faint();
        [groups.back().views addObject:t];
    };
    auto add = [&](const DisplayChoice &c) {
        NSControl *control;
        __weak ADIFMapDisplayPage *page = weakSelf;  // the blocks' own (the lambda has only a reference to weakSelf)
        if (c.titles) {
            NSPopUpButton *pop = ADIFPopup(c.titles);
            std::string key = c.key;
            ADIFOnAction(pop, ^{
                setSetting(key.c_str(), std::to_string(pop.indexOfSelectedItem));
                [page choiceChanged:kPopup];  // the Map: applyStyle(); fillStyle(); fillPrograms(); (program swatches follow the palette)
            });
            control = pop;
            [groups.back().views addObject:field(T(c.title), pop)];  // its name beside it, as Settings sets a row
            [groups.back().popups addObject:pop];
        } else {
            NSSwitch *toggle = [self toggleWithAction:nil];  // Settings' mini switch; its action is the block's
            toggle.state = flag(c.key, c.fallback) ? NSControlStateValueOn : NSControlStateValueOff;
            std::string key = c.key;
            ADIFOnAction(toggle, ^{
                saveFlag(key.c_str(), toggle.state == NSControlStateValueOn);
                [page choiceChanged:kSwitch];  // the Map: applyStyle(); fillStyle();
            });
            control = toggle;
            NSStackView *row = toggleRow(T(c.title), toggle);  // VoiceOver's name for the switch, as the checkbox's title was
            // Pointed at, its name explains itself as the checkbox's title did.
            ((NSTextField *)row.arrangedSubviews.firstObject).toolTip = T(c.tip);
            [groups.back().views addObject:row];
        }
        control.identifier = c.ident;
        control.toolTip = T(c.tip);
        _controls.emplace_back(c, control);
    };
    group(@"colours", N(@"Colours"), @"paintpalette");
    add({"mapPalette", @"settings.mapdisplay.palette", 0, kPaletteTitles, N(@"Palette:"),
         N(@"Colour-blind safe: colours that stay apart for red-green and blue-yellow colour blindness. Light: for printing. Night (red): red on "
         @"black, to keep your night vision")});
    // Under the palette while Night Mode is on (fillDisplay): the reason it can't be chosen, as the switch is on another page.
    _nightNote = ui::wrapping(@"Night Mode sets the Night (red) palette while it is on (Preferences).", NSFont.smallSystemFontSize, theme::faint());
    _nightNote.identifier = @"settings.mapdisplay.nightNote";
    [groups.back().views addObject:_nightNote];
    group(@"markers", N(@"Markers"), @"mappin.and.ellipse");
    add({"mapMarkerSize", @"settings.mapdisplay.size", 1, @[ N(@"Small"), N(@"Medium##size"), N(@"Large"), N(@"Extra large") ], N(@"Size:"), nil});
    add({"mapMarkerShape", @"settings.mapdisplay.shape", 0, @[ N(@"By layer"), N(@"All circles"), N(@"All squares") ], N(@"Shape:"),
         N(@"By layer: DXCC entities as dots, POTA parks (at the QSO's grid) as triangles, the other programs (WWFF, SOTA, IOTA and the rest) "
         @"as diamonds. With All squares, contacts shown as dots are squares too")});
    add({"mapContactMarker", @"settings.mapdisplay.contact", 0, @[ N(@"Pins"), N(@"Dots"), N(@"Crosshairs") ], N(@"Contacts:"), nil});
    group(@"areas", N(@"Worked areas"), @"square.grid.3x3.fill");
    add({"mapSquareFill", @"settings.mapdisplay.fill", 0, @[ N(@"Solid##fill"), N(@"See-through"), N(@"Outlines") ], N(@"Grid squares:"), nil});
    add({"mapAreaShade", @"settings.mapdisplay.shade", 1, @[ N(@"Light##shade"), N(@"Medium##shade"), N(@"Strong##shade") ], N(@"Other areas:"),
         N(@"How strongly worked countries, states, counties and zones are shaded")});
    add({"mapHatch", @"settings.mapdisplay.hatch", 0, nil, N(@"Hatch what isn't confirmed"),
         N(@"Worked squares, countries and areas not yet confirmed get diagonal lines, so confirmation shows without relying on colour")});
    group(@"lines", N(@"Lines to contacts"), @"line.diagonal");
    add({"mapLineStyle", @"settings.mapdisplay.line", 0, @[ N(@"Solid##line"), N(@"Dashed"), N(@"Dotted") ], N(@"Line:"), nil});
    add({"mapLineWidth", @"settings.mapdisplay.width", 1, @[ N(@"Thin"), N(@"Medium##width"), N(@"Thick") ], N(@"Width:"), nil});
    add({"mapLineOpacity", @"settings.mapdisplay.strength", 1, @[ N(@"Faint"), N(@"Medium##strength"), N(@"Solid##strength") ], N(@"Strength:"),
         N(@"Each line is its contact's marker colour; this is how strongly it shows")});
    add({"mapArcs", @"settings.mapdisplay.arcs", 1, nil, N(@"Arch over the globe"),
         N(@"On the globe, draw each line as an arch rising over it (for looks: the true path, and the beam heading, is the straight line "
         @"you get with this off)")});
    group(@"spots", N(@"Spots"), @"antenna.radiowaves.left.and.right");
    add({"mapSpotterStyle", @"settings.mapdisplay.spotters", spottersFallback(),
         @[ N(@"Hidden##spotters"), N(@"Faint grey"), N(@"Markers"), N(@"Markers and calls") ], N(@"Spotters:"),
         N(@"The stations that heard the spots (a cluster's spotters, RBN skimmers; for PSKReporter, you), each a triangle. Point at a "
         @"spot or a spotter for its lines")});
    add({"mapSpotLineStyle", @"settings.mapdisplay.spotLines", 0, @[ N(@"In the spot's colour"), N(@"Faint, in the spot's colour"), N(@"Faint grey") ],
         N(@"Lines:"),
         N(@"The lines from the spotters (the Spots layer's Overlay). The spot under the pointer always shows its lines in its own colour")});
    note(N(@"Labels show:"));
    add({"mapSpotLabelMode", @"settings.mapdisplay.spotMode", 1, nil, N(@"Mode"), N(@"Under each spot's call (the Spots layer's Labels): its mode")});
    add({"mapSpotLabelFreq", @"settings.mapdisplay.spotFreq", 0, nil, N(@"Frequency"), N(@"Under each spot's call: its frequency in kHz")});
    add({"mapSpotLabelAge", @"settings.mapdisplay.spotAge", 1, nil, N(@"Time since spotted"),
         N(@"Under each spot's call: how long ago it was spotted")});
    add({"mapSpotLabelTime", @"settings.mapdisplay.spotTime", 0, nil, N(@"Last heard"),
         N(@"Under each spot's call: the time (UTC) it was last heard")});
    add({"mapSpotLabelSnr", @"settings.mapdisplay.spotSnr", 1, nil, N(@"Signal report"),
         N(@"Under each spot's call: the signal report in dB, from an RBN skimmer or PSKReporter")});
    add({"mapSpotFade", @"settings.mapdisplay.spotFade", 1, nil, N(@"Fade older spots"),
         N(@"Spots older than 10 minutes fainter, down to half at the Spots filter's age")});
    add({"mapSpotRate", @"settings.mapdisplay.spotRate", 0, nil, N(@"Show the spot rate"),
         N(@"The spots a minute, and the last five minutes' average, in the map's top right corner (the Spots filters apply)")});
    group(@"parks", N(@"POTA parks"), @"leaf");
    add({"mapParkOutlines", @"settings.mapdisplay.parkOutlines", 0, @[ N(@"Badge and outline"), N(@"Outline only") ], N(@"Parks with an outline:"),
         N(@"For the parks whose outlines you downloaded (Settings, POTA Parks, Park Outlines): a badge on the outline, or the outline "
         @"and the park's label alone once it is big enough to see (zoomed further out, the badge again)")});
    group(@"sun", N(@"Sun"), @"sun.max");
    add({"mapDayNight", @"settings.mapdisplay.dayNight", 0, nil, N(@"Day and night"),
         N(@"The night side shaded, deeper as the sun goes further down, and the line between day and night; the sun where it is overhead")});
    add({"mapGreyLine", @"settings.mapdisplay.greyLine", 0, nil, N(@"Grey line"),
         N(@"The twilight band, where the sun has set but is less than 6 degrees down (civil twilight), tinted gold: a common time for "
         @"long-distance openings")});
    add({"mapSunTime", @"settings.mapdisplay.sunTime", 0, @[ N(@"Now"), N(@"The selected QSO's time") ], N(@"Sun at:"),
         N(@"Draw day and night for now (updated each minute), or for the time of the QSO you clicked")});
    group(@"map", N(@"On the map"), @"map");
    add({"mapReference", @"settings.mapdisplay.reference", 1, @[ N(@"Strong##reference"), N(@"Subtle"), N(@"Faint##reference") ],
         N(@"Reference layers:"),
         N(@"How strongly the grid, the overlays' lines and names, and the distance rings show: subtle or faint, your QSOs, parks and "
         @"spots stand out from them")});
    add({"mapLegend", @"settings.mapdisplay.legend", 1,
         @[ N(@"Off##legend"), N(@"Top right"), N(@"Bottom left"), N(@"Top left"), N(@"Bottom right") ],
         N(@"Legend:"),
         N(@"The key to the map's colours and markers; click a spot's kind or band, or another program, in it to hide or show those. Drag it to another corner")});
    add({"mapLegendLayout", @"settings.mapdisplay.legendLayout", 0, @[ N(@"Column"), N(@"Across the map") ], N(@"Legend layout:"),
         N(@"A column in its corner, or a band across the map's top or bottom edge")});
    add({"mapTextSize", @"settings.mapdisplay.textSize", 0, @[ N(@"Standard##text"), N(@"Large##text") ], N(@"Map text:"),
         N(@"How big the map's labels, legend, tags and information box are")});
    add({"mapFlags", @"settings.mapdisplay.flags", 1, nil, N(@"Country flags"),
         N(@"A flag before each DXCC entity and station: in the list's Country and DXCC entity columns and the selected panel's title")});
    add({"mapSpotlight", @"settings.mapdisplay.spotlight", 0, nil, N(@"Spotlight what's chosen"),
         N(@"With something clicked on the map, dim the rest of it: the chosen marker, square, area, outline or box stays clear")});
    add({"mapRings", @"settings.mapdisplay.rings", 0, nil, N(@"Distance rings from my grid"), nil});
    NSButton *reset = [NSButton buttonWithTitle:T(@"Reset to Defaults") target:nil action:nil];
    reset.identifier = @"settings.mapdisplay.reset";
    reset.toolTip = T(@"Every Map Display setting back as it was at first (the Map's layers stay as they are)");
    ADIFOnAction(reset, ^{
        for (const char *key : {"mapPalette", "mapMarkerSize", "mapMarkerShape", "mapContactMarker", "mapSquareFill", "mapAreaShade", "mapLineStyle",
                                "mapLineWidth", "mapLineOpacity", "mapArcs", "mapLegend", "mapLegendLayout", "mapSpotRate", "mapTextSize", "mapHatch", "mapRings", "mapDayNight", "mapGreyLine", "mapSunTime",
                                "mapSpotters", "mapSpotterStyle", "mapSpotLineStyle", "mapSpotLabelMode", "mapSpotLabelFreq", "mapSpotLabelAge",
                                "mapSpotLabelTime", "mapSpotLabelSnr", "mapSpotFade", "mapParkOutlines", "mapReference", "mapSpotlight", "mapFlags"})
            setSetting(key, "");
        [weakSelf choiceChanged:kReset];  // the Map: applyStyle(); fillPrograms(); fillStyle();
    });
    // The groups, each a Settings group (its heading sums up what is chosen in it), always open. mapStyleGroupsOpen, which
    // remembered the cards opened here before the groups were Settings', is reserved: never to be read or written again (an ini that
    // has it keeps it, unread).
    NSMutableArray<NSView *> *parts = [NSMutableArray array];
    for (const Group &g : groups) {
        NSString *ident = [@"settings.mapdisplay." stringByAppendingString:g.ident];
        NSStackView *group = sectionGroup(g.title, g.symbol, g.views, ident, YES, nil);
        [self registerGroup:group];
        _groupPopups.emplace_back(ident, g.popups);
        [parts addObject:group];
    }
    // Reset acts on every group, so it is the page's, at its foot: no other page has an action for the whole page to follow (each
    // page's actions are its groups', in their headings). At the foot's trailing edge, flush with the groups' cards, as System Settings
    // puts a pane's own buttons: a page that nothing dismisses has no OK or Cancel to keep that place for. Pinned right (not a button
    // row, whose height is a constraint of its own), the row keeps its height and its gap above at every width.
    ADIFWrapRow *foot = [ADIFWrapRow rowWithViews:@[ reset ]];
    foot.pinnedRight = reset;
    [parts addObject:foot];
    [self fillDisplay];
    return parts;
}

- (NSView *)firstControl {
    return _controls.empty() ? nil : _controls.front().second;
}

// Settings' summarize, on every open: the page as saved.
- (void)summarizeGroups {
    [self fillDisplay];
}

@end
