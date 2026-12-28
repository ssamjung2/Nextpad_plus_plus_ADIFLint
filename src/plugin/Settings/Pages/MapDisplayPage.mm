// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' Map Display page: see MapDisplayPage.h. Each choice applies at once and is kept. Its parts: the page's rows (what it
// builds and what search finds), Reset to Defaults and the Map's toolbar, filling the controls as saved, and the sections.
//
// Stored:      Reset to Defaults also puts the Map's toolbar back as it came: AppKit keeps its arrangement in the host's defaults
//              ("NSToolbar Configuration map.window.toolbar"), not in ADIFLint.ini.
#import "Settings/Pages/MapDisplayPage.h"
#import "Settings/SettingsInternal.h"

#import "Foundation/L10n.h"
#import "Foundation/Observe.h"
#import "Foundation/PluginHost.h"
#import "Foundation/SettingChanged.h"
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

// A choice of how the Map looks: the setting it is kept in (a popup's number, a switch's flag), its control's identifier, a popup's
// items (nil: a switch), its name and its tooltip; a popup's value when its setting is empty: its declaration's, unless a rule
// says, asked each time the popup shows it (the rule the Map asks as it draws).
struct DisplayChoice {
    const settings::Number *number;
    const settings::Flag *flag;
    NSString *ident;
    NSArray<NSString *> *titles;
    NSString *title, *tip;
    int (*emptyRule)();  // nullptr: the declaration's default
    DisplayChoice(const settings::Number &n, NSString *ident, NSArray<NSString *> *titles, NSString *title, NSString *tip,
                  int (*emptyRule)() = nullptr)
        : number(&n), flag(nullptr), ident(ident), titles(titles), title(title), tip(tip), emptyRule(emptyRule) {}
    DisplayChoice(const settings::Flag &f, NSString *ident, NSString *title, NSString *tip)
        : number(nullptr), flag(&f), ident(ident), titles(nil), title(title), tip(tip), emptyRule(nullptr) {}
    /// The popup's value as kept: its setting's, else the rule's now (else the declaration's default).
    int value() const { return number->get(emptyRule ? emptyRule() : (int)number->byDefault()); }
};

// A row of the page: a group (its name, settings.mapdisplay.<name>, its title and symbol), a note over the switches after it, or a
// choice.
struct DisplayRow {
    NSString *group, *title, *symbol;  // a group's; a note's text in title
    bool note;
    std::vector<DisplayChoice> choice;  // a choice's, one
};

// The page's rows, in its order: what it builds and what search finds on it (searchEntries), each label written here once.
std::vector<DisplayRow> displayRows() {
    std::vector<DisplayRow> rows;
    auto group = [&](NSString *name, NSString *title, NSString *symbol) { rows.push_back({name, title, symbol, false, {}}); };
    auto note = [&](NSString *text) { rows.push_back({nil, text, nil, true, {}}); };
    auto add = [&](const DisplayChoice &c) { rows.push_back({nil, nil, nil, false, {c}}); };
    group(@"colours", N(@"Colours"), @"paintpalette");
    add({settings::mapPalette, @"settings.mapdisplay.palette", kPaletteTitles, N(@"Palette"),
         N(@"Colour-blind safe: colours that stay apart for red-green and blue-yellow colour blindness. Light: for printing. Night (red): red on "
         @"black, to keep your night vision")});
    group(@"markers", N(@"Markers"), @"mappin.and.ellipse");
    add({settings::mapMarkerSize, @"settings.mapdisplay.size", @[ N(@"Small"), N(@"Medium##size"), N(@"Large"), N(@"Extra large") ],
         N(@"Size"), nil});
    add({settings::mapMarkerShape, @"settings.mapdisplay.shape", @[ N(@"By layer"), N(@"All circles"), N(@"All squares") ], N(@"Shape"),
         N(@"By layer: DXCC entities as dots, POTA parks (at the QSO's grid) as triangles, the other programs (WWFF, SOTA, IOTA and the rest) "
         @"as diamonds. With All squares, contacts shown as dots are squares too")});
    add({settings::mapContactMarker, @"settings.mapdisplay.contact", @[ N(@"Pins"), N(@"Dots"), N(@"Crosshairs") ], N(@"Contacts"), nil});
    group(@"areas", N(@"Worked areas"), @"square.grid.3x3.fill");
    add({settings::mapSquareFill, @"settings.mapdisplay.fill", @[ N(@"Solid##fill"), N(@"See-through"), N(@"Outlines") ], N(@"Grid squares"), nil});
    add({settings::mapAreaShade, @"settings.mapdisplay.shade", @[ N(@"Light##shade"), N(@"Medium##shade"), N(@"Strong##shade") ], N(@"Other areas"),
         N(@"How strongly worked countries, states, counties and zones are shaded")});
    add({settings::mapHatch, @"settings.mapdisplay.hatch", N(@"Hatch what isn't confirmed"),
         N(@"Worked squares, countries and areas not yet confirmed get diagonal lines, so confirmation shows without relying on colour")});
    group(@"lines", N(@"Lines to contacts"), @"line.diagonal");
    add({settings::mapLineStyle, @"settings.mapdisplay.line", @[ N(@"Solid##line"), N(@"Dashed"), N(@"Dotted") ], N(@"Line"), nil});
    add({settings::mapLineWidth, @"settings.mapdisplay.width", @[ N(@"Thin"), N(@"Medium##width"), N(@"Thick") ], N(@"Width"), nil});
    add({settings::mapLineOpacity, @"settings.mapdisplay.strength", @[ N(@"Faint"), N(@"Medium##strength"), N(@"Solid##strength") ], N(@"Strength"),
         N(@"Each line is its contact's marker colour; this is how strongly it shows")});
    add({settings::mapArcs, @"settings.mapdisplay.arcs", N(@"Arch over the globe"),
         N(@"On the globe, draw each line as an arch rising over it (for looks: the true path, and the beam heading, is the straight line "
         @"you get with this off)")});
    group(@"spots", N(@"Spots"), @"antenna.radiowaves.left.and.right");
    // Spotters: when never chosen, as mapSpotters says (the key versions before 1.4.0 stored), the rule the Map asks each time it
    // draws (spottersFallback).
    add({settings::mapSpotterStyle, @"settings.mapdisplay.spotters",
         @[ N(@"Hidden##spotters"), N(@"Faint grey"), N(@"Markers"), N(@"Markers and calls") ], N(@"Spotters"),
         N(@"The stations that heard the spots (a cluster's spotters, RBN skimmers; for PSKReporter, you), each a triangle. Point at a "
         @"spot or a spotter for its lines"),
         spottersFallback});
    add({settings::mapSpotLineStyle, @"settings.mapdisplay.spotlines",
         @[ N(@"In the spot's colour"), N(@"Faint, in the spot's colour"), N(@"Faint grey") ],
         N(@"Lines"),
         N(@"The lines from the spotters (the Spots layer's Overlay). The spot under the pointer always shows its lines in its own colour")});
    note(N(@"Labels show"));
    add({settings::mapSpotLabelMode, @"settings.mapdisplay.spotmode", N(@"Mode"), N(@"Under each spot's call (the Spots layer's Labels): its mode")});
    add({settings::mapSpotLabelFreq, @"settings.mapdisplay.spotfreq", N(@"Frequency"), N(@"Under each spot's call: its frequency in kHz")});
    add({settings::mapSpotLabelAge, @"settings.mapdisplay.spotage", N(@"Time since spotted"),
         N(@"Under each spot's call: how long ago it was spotted")});
    add({settings::mapSpotLabelTime, @"settings.mapdisplay.spottime", N(@"Last heard"),
         N(@"Under each spot's call: the time (UTC) it was last heard")});
    add({settings::mapSpotLabelSnr, @"settings.mapdisplay.spotsnr", N(@"Signal report"),
         N(@"Under each spot's call: the signal report in dB, from an RBN skimmer or PSKReporter")});
    add({settings::mapSpotFade, @"settings.mapdisplay.spotfade", N(@"Fade older spots"),
         N(@"Spots older than 10 minutes fainter, down to half at the Spots filter's age")});
    add({settings::mapSpotRate, @"settings.mapdisplay.spotrate", N(@"Show the spot rate"),
         N(@"The spots a minute, and the last five minutes' average, in the map's top right corner (the Spots filters apply)")});
    add({settings::mapSpotsKept, @"settings.mapdisplay.spotskept",
         @[ N(@"No limit##spots"), N(@"100,000 spots"), N(@"50,000 spots"), N(@"20,000 spots"), N(@"5,000 spots") ], N(@"Spots kept"),
         N(@"The most spots kept, the newest (none older than 24 hours either way), for Newer than to show. No limit keeps every "
         @"spot the sources bring; a number spares memory on a busy day")});
    group(@"parks", N(@"POTA parks"), @"leaf");
    add({settings::mapParkOutlines, @"settings.mapdisplay.parkoutlines", @[ N(@"Badge and outline"), N(@"Outline only") ],
         N(@"Parks with an outline"),
         N(@"For the parks whose outlines you downloaded (Settings, Reference Data, Park outlines): a badge on the outline, or the outline "
         @"and the park's label alone once it is big enough to see (zoomed further out, the badge again)")});
    group(@"sun", N(@"Sun"), @"sun.max");
    add({settings::mapDayNight, @"settings.mapdisplay.daynight", N(@"Day and night"),
         N(@"The night side shaded, deeper as the sun goes further down, and the line between day and night; the sun where it is overhead")});
    add({settings::mapGreyLine, @"settings.mapdisplay.greyline", N(@"Grey line"),
         N(@"A band of gold along the border between day and night, where the sun is rising or setting: a common time for "
         @"long-distance openings")});
    add({settings::mapSunTime, @"settings.mapdisplay.suntime", @[ N(@"Now"), N(@"The selected QSO's time") ], N(@"Sun at"),
         N(@"Draw day and night for now (updated each minute), or for the time of the QSO you clicked")});
    group(@"satellites", N(@"Satellites"), @"dot.radiowaves.up.forward");
    add({settings::mapSatelliteHeight, @"settings.mapdisplay.satelliteheight", @[ N(@"Representative"), N(@"True to scale"), N(@"On the ground") ],
         N(@"Height over the globe"),
         N(@"Representative: every satellite at three times its height, so that they stand clear of the ground and keep their proportions. True to "
         @"scale: as high as they are, most of them close to the ground (the ISS a fifteenth of the Earth's radius up). On the ground: each at the place under it")});
    group(@"satellitetracks", N(@"Satellite tracks"), @"point.topleft.down.to.point.bottomright.curvepath");
    add({settings::mapSatelliteTrackLength, @"settings.mapdisplay.tracklength", @[ N(@"Next orbit"), N(@"Next 3 orbits"), N(@"Next 24 hours") ],
         N(@"Length"), N(@"How far ahead a satellite's track goes. Its last ten minutes show fainter")});
    add({settings::mapSatelliteTrackStyle, @"settings.mapdisplay.trackstyle", @[ N(@"Solid##line"), N(@"Dashed"), N(@"Dotted") ], N(@"Line"),
         N(@"The line ahead of the satellite. Behind it the line is solid, or dotted when you choose Solid")});
    add({settings::mapSatelliteTrackWidth, @"settings.mapdisplay.trackwidth", @[ N(@"Thin"), N(@"Medium##width"), N(@"Thick") ], N(@"Width"), nil});
    add({settings::mapSatelliteTrackColour, @"settings.mapdisplay.trackcolour", @[ N(@"By type"), N(@"Highlight"), N(@"One for each satellite"), N(@"Red"), N(@"Orange##colour"), N(@"Yellow"), N(@"Green"), N(@"Teal"),
            N(@"Blue"), N(@"Purple"), N(@"Pink"), N(@"White or black") ], N(@"Colour scheme"),
         N(@"By type: linear, FM, APRS or digital, as the satellite's marker. Highlight: the chosen satellite's colour for all. One for each "
         @"satellite: to tell their tracks apart. White or black: white on a dark map, black on a light one")});
    group(@"map", N(@"On the map"), @"map");
    add({settings::mapReference, @"settings.mapdisplay.reference", @[ N(@"Strong##reference"), N(@"Subtle"), N(@"Faint##reference") ],
         N(@"Reference layers"),
         N(@"How strongly the grid, the overlays' lines and names, and the distance rings show: subtle or faint, your QSOs, parks and "
         @"spots stand out from them")});
    add({settings::mapLegend, @"settings.mapdisplay.legend",
         @[ N(@"Off##legend"), N(@"Top right"), N(@"Bottom left"), N(@"Top left"), N(@"Bottom right") ],
         N(@"Legend"),
         N(@"The key to the map's colours and markers; click a spot's kind or band, or another program, in it to hide or show those. Drag it to another corner")});
    add({settings::mapLegendLayout, @"settings.mapdisplay.legendlayout", @[ N(@"Column"), N(@"Across the map") ], N(@"Legend layout"),
         N(@"A column in its corner, or a band across the map's top or bottom edge")});
    add({settings::mapTextSize, @"settings.mapdisplay.textsize", @[ N(@"Standard##text"), N(@"Large##text") ], N(@"Map text"),
         N(@"How big the map's labels, legend, tags and information box are")});
    add({settings::mapFlags, @"settings.mapdisplay.flags", N(@"Country flags"),
         N(@"A flag before each DXCC entity and station: in the list's Country and DXCC entity columns and the selected panel's title")});
    add({settings::mapSpotlight, @"settings.mapdisplay.spotlight", N(@"Spotlight what's chosen"),
         N(@"With something clicked on the map, dim the rest of it: the chosen marker, square, area, outline or box stays clear")});
    add({settings::mapRings, @"settings.mapdisplay.rings", N(@"Distance rings from my grid"), nil});
    return rows;
}

// Map Display's Reset to Defaults, at the page's foot.
NSString *const kResetTitle = N(@"Reset to Defaults");

// The Map's toolbar as it came, for Reset to Defaults: its default items in their order, shown, icons only, in the Map's own window
// (which keeps it while the Map is in a console frame; the frame's row follows it). AppKit keeps the arrangement in the host's
// defaults, not ADIFLint.ini, and drops it once the items are the default again; the Map not made yet, the kept arrangement goes.
// Found by its identifier: the Map is another unit (MapToolbar.mm makes it). Removed and inserted one by one, as every macOS this
// runs on has (10.0; NSToolbar's itemIdentifiers setter is 15.0's).
void resetMapToolbar() {
    NSString *const ident = @"map.window.toolbar";
    bool live = false;
    for (NSWindow *w in NSApp.windows) {
        NSToolbar *t = w.toolbar;
        if (![t.identifier isEqualToString:ident] || ![t.delegate respondsToSelector:@selector(toolbarDefaultItemIdentifiers:)]) continue;
        live = true;
        NSArray<NSToolbarItemIdentifier> *defaults = [t.delegate toolbarDefaultItemIdentifiers:t];
        if (![[t.items valueForKey:@"itemIdentifier"] isEqualToArray:defaults]) {
            while (t.items.count) [t removeItemAtIndex:(NSInteger)t.items.count - 1];
            for (NSToolbarItemIdentifier i in defaults) [t insertItemWithItemIdentifier:i atIndex:(NSInteger)t.items.count];
        }
        t.displayMode = NSToolbarDisplayModeIconAndLabel;
        t.visible = YES;
    }
    if (!live) [NSUserDefaults.standardUserDefaults removeObjectForKey:[@"NSToolbar Configuration " stringByAppendingString:ident]];
}

// The choices whose name doesn't say enough by itself: their tooltip's words are their row's note too (a note only where the name
// isn't enough). The rest keep them as their control's tooltip only.
bool noted(NSString *ident) {
    static NSSet<NSString *> *const kNoted = [NSSet setWithArray:@[
        @"settings.mapdisplay.shade", @"settings.mapdisplay.strength", @"settings.mapdisplay.arcs", @"settings.mapdisplay.spotlines",
        @"settings.mapdisplay.parkoutlines", @"settings.mapdisplay.reference", @"settings.mapdisplay.spotlight"
    ]];
    return [kNoted containsObject:ident];
}

}  // namespace

@implementation ADIFMapDisplayPage {
    // The page's controls, each with its choice, to show what is saved (after Reset, or a choice made in the Map's sidebar that is
    // also here).
    std::vector<std::pair<DisplayChoice, NSControl *>> _controls;
    // Each group's identifier, with the popups whose choices its heading sums up.
    std::vector<std::pair<NSString *, NSArray<NSPopUpButton *> *>> _groupPopups;
    NSTextField *_labelsNote;  // "Labels show", over the five label switches: dimmed with them
    NSUInteger _filled;       // how many times the controls were filled again (write: below)
}

- (NSArray<NSView *> *)sections {
    // The Map's own changes (fillLook's post: its sidebar, a set-up, the legend dragged), Night Mode and park outlines
    // downloaded, shown at once, the Map open or not. Only shown: nothing here is written on a post.
    __weak ADIFMapDisplayPage *weakSelf = self;
    ui::observe(ADIFMapLookShownNotification, nil, self, ^(NSNotification *) { [weakSelf fillDisplay]; });
    settings::observe({&settings::nightMode.spec}, self, ^(NSNotification *) { [weakSelf fillDisplay]; });
    ui::observe(ADIFParkOutlinesChangedNotification, nil, self, ^(NSNotification *) { [weakSelf fillDisplay]; });
    settings::observe({&settings::parkOutlinesOn.spec}, self, ^(NSNotification *) { [weakSelf fillDisplay]; });
    return [self displaySections];
}

// A control writes its setting, as the page's (settings::From): the Map draws it and fills the page again when it shows its look
// (ADIFMapLookShownNotification). The Map not made yet, or nothing changed, the page fills itself again (Sun at follows Day and
// night), once either way.
- (void)write:(void (^)(void))write {
    NSUInteger before = _filled;
    {
        settings::From page(self);
        write();
    }
    if (_filled == before) [self fillDisplay];
}

// The control named settings.mapdisplay.<name>, or nil.
- (NSControl *)controlNamed:(NSString *)name {
    NSString *ident = [@"settings.mapdisplay." stringByAppendingString:name];
    for (const auto &[c, control] : _controls)
        if ([c.ident isEqualToString:ident]) return control;
    return nil;
}

// The controls as saved, and which of them can be used now.
- (void)fillDisplay {
    ++_filled;
    // What the rules ask of the look, from the keys the Map reads them from, with its defaults (Panels/Map/Map.mm's savedLook).
    struct {
        bool paths, spots, dayNight, greyLine;
    } s = {settings::mapPaths.get(), settings::mapShowSpots.get(), settings::mapDayNight.get(), settings::mapGreyLine.get()};
    [self fillChoices];
    if (NSPopUpButton *p = (NSPopUpButton *)[self controlNamed:@"palette"]) [p selectItemAtIndex:settings::mapPalette.get()];
    // A choice the Map can't show now is dimmed, its row saying why (Settings' rule, ADIFSettingRow's setAvailable:reason:), in the
    // words the plugin already has for it where it has them (the palette's Night Mode, the Map's own "your grid first").
    auto available = [&](NSString *name, bool on, NSString *why) {
        NSControl *c = [self controlNamed:name];
        if ([c.superview isKindOfClass:ADIFSettingRow.class]) [(ADIFSettingRow *)c.superview setAvailable:on reason:why];
    };
    for (NSString *name in @[ @"line", @"width", @"strength" ]) available(name, s.paths, T(@"With the Map's Contact paths on (in its sidebar)."));
    available(@"arcs", s.paths || s.spots, T(@"With the Map's Contact paths or Show Spots on (in its sidebar)."));  // the spots' lines arch too
    available(@"rings", !opportunities::stationHome().empty(), T(@"your grid first (Settings)"));  // round the Map's home
    available(@"suntime", s.dayNight || s.greyLine, T(@"With Day and night or Grey line on (above)."));
    available(@"satelliteheight", settings::mapSatellites.get(), T(@"With the Map's Satellites on (in its sidebar)."));
    for (NSString *name in @[ @"tracklength", @"trackstyle", @"trackwidth", @"trackcolour" ])
        available(name, settings::mapSatellites.get(), T(@"With the Map's Satellites on (in its sidebar)."));
    available(@"palette", !ADIFNightMode(), T(@"Night Mode sets the Night (red) palette while it is on (General)."));  // Night Mode sets it
    available(@"parkoutlines", !parkoutlines::all().empty(), T(@"No park outlines downloaded yet (Settings, Reference Data, Park outlines)."));
    for (NSString *name in @[ @"spotters", @"spotlines", @"spotmode", @"spotfreq", @"spotage", @"spottime", @"spotsnr", @"spotfade", @"spotrate" ])
        available(name, s.spots, T(@"With the Map's Show Spots on (in its sidebar)."));
    _labelsNote.textColor = s.spots ? theme::faint() : NSColor.disabledControlTextColor;  // over the label switches, dimmed with them
}

// Each control as its setting is saved, and each group's heading its popups' choices.
- (void)fillChoices {
    for (const auto &[c, control] : _controls) {
        if (c.titles) [(NSPopUpButton *)control selectItemAtIndex:std::clamp(c.value(), 0, (int)c.titles.count - 1)];
        else ((NSSwitch *)control).state = c.flag->get() ? NSControlStateValueOn : NSControlStateValueOff;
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
    // A group's rows with a hairline between each two (the Settings plan's section 5), none after a note over the rows it heads.
    BOOL headed = NO;  // the last view added is a note over the rows after it
    auto put = [&](NSView *v, BOOL row) {
        if (row && groups.back().views.count && !headed) [groups.back().views addObject:settingsRule()];
        [groups.back().views addObject:v];
        headed = !row;
    };
    auto note = [&](NSString *text) {  // a label over the switches after it
        NSTextField *t = ADIFLabel(text);
        t.identifier = [[@"settings.mapdisplay." stringByAppendingString:groups.back().ident] stringByAppendingString:@".note"];
        t.font = theme::small();
        t.textColor = theme::faint();
        put(t, NO);
        _labelsNote = t;
    };
    auto add = [&](const DisplayChoice &c) {
        NSControl *control;
        __weak ADIFMapDisplayPage *page = weakSelf;  // the blocks' own (the lambda has only a reference to weakSelf)
        if (c.titles) {
            NSPopUpButton *pop = ADIFPopup(c.titles);
            const settings::Number *number = c.number;
            ADIFOnAction(pop, ^{
                [page write:^{ number->set(pop.indexOfSelectedItem); }];  // the Map: applyLook(); fillLook(); fillPrograms(); (the swatches)
            });
            control = pop;
            // Settings' row, its name beside it, its note (or why it is dimmed) under the row
            put(withNoteBelow(settingRow(T(c.title), noted(c.ident) ? T(c.tip) : nil, nil, @[ steady(pop) ])), YES);
            [groups.back().popups addObject:pop];
        } else {
            NSSwitch *toggle = [self toggleWithAction:nil];  // Settings' mini switch; its action is the block's
            toggle.state = c.flag->get() ? NSControlStateValueOn : NSControlStateValueOff;
            const settings::Flag *flag = c.flag;
            ADIFOnAction(toggle, ^{
                [page write:^{ flag->set(toggle.state == NSControlStateValueOn); }];  // the Map: applyLook(); fillLook();
            });
            control = toggle;
            put(settingRow(T(c.title), noted(c.ident) ? T(c.tip) : nil, nil, @[ toggle ]), YES);  // VoiceOver's name for the switch: its row's
        }
        control.identifier = c.ident;
        control.toolTip = T(c.tip);
        _controls.emplace_back(c, control);
    };
    for (const DisplayRow &r : displayRows()) {
        if (r.group) group(r.group, r.title, r.symbol);
        else if (r.note) note(r.title);
        else add(r.choice.front());
        if (!r.choice.empty() && [r.choice.front().ident isEqualToString:@"settings.mapdisplay.palette"]) {
            // The palette's note says only why it can't be chosen while Night Mode is on (fillDisplay), identified
            // settings.mapdisplay.nightnote.
            ((ADIFSettingRow *)[self controlNamed:@"palette"].superview).note.identifier = @"settings.mapdisplay.nightnote";
        }
    }
    NSButton *reset = [NSButton buttonWithTitle:T(kResetTitle) target:nil action:nil];
    reset.identifier = @"settings.mapdisplay.reset";
    reset.toolTip = T(@"Every Map Display setting back as it was at first, and the Map's toolbar as it came (the Map's layers stay as "
                      @"they are)");
    ADIFOnAction(reset, ^{
        // Every declaration in Map Display's Reset (adif_settings.h, kResetByMapDisplay), as at first. The Map: applyLook();
        // fillPrograms(); fillLook(). Then the Map's toolbar, kept outside ADIFLint.ini.
        [weakSelf write:^{ settings::reset(settings::kResetByMapDisplay); }];
        resetMapToolbar();
    });
    // The groups, each a Settings group (its heading sums up what is chosen in it), always open. mapStyleGroupsOpen, the cards
    // opened here as 1.10.0 and earlier stored them, is retired (adif_settings.h): never read or written (an ini that has it keeps
    // it, unread).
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

// What search finds here (Search.h), from the page's rows: each group's heading (found by what its heading sums up too, its popups'
// choices), its notes and its choices (a popup found by what it shows too), then Reset to Defaults.
+ (settingssearch::Entries)searchEntries {
    settingssearch::Entries out;
    NSString *group = nil;
    std::vector<DisplayRow> rows = displayRows();
    for (size_t i = 0; i < rows.size(); ++i) {
        const DisplayRow &r = rows[i];
        if (r.group) {
            group = [@"settings.mapdisplay." stringByAppendingString:r.group];
            std::vector<DisplayChoice> popups;
            for (size_t k = i + 1; k < rows.size() && !rows[k].group; ++k)
                if (!rows[k].choice.empty() && rows[k].choice.front().titles) popups.push_back(rows[k].choice.front());
            settingssearch::Entry heading{group, nil, r.title};
            if (!popups.empty())
                heading.shown = ^NSString * {
                    NSMutableArray *chosen = [NSMutableArray array];
                    for (const DisplayChoice &c : popups)
                        [chosen addObject:T(c.titles[(NSUInteger)std::clamp(c.value(), 0, (int)c.titles.count - 1)])];
                    return [chosen componentsJoinedByString:@" · "];
                };
            out.push_back(heading);
        } else if (r.note) {
            out.push_back({group, [group stringByAppendingString:@".note"], r.title});
        } else {
            const DisplayChoice c = r.choice.front();
            settingssearch::Entry e{group, c.ident, c.title, nil, c.number ? &c.number->spec : &c.flag->spec};
            if (c.titles) e.shown = ^NSString * { return T(c.titles[(NSUInteger)std::clamp(c.value(), 0, (int)c.titles.count - 1)]); };
            out.push_back(e);
        }
    }
    out.push_back({nil, @"settings.mapdisplay.reset", kResetTitle});
    return out;
}

- (NSView *)firstControl {
    return _controls.empty() ? nil : _controls.front().second;
}

// Settings' summarize, on every open: the page as saved.
- (void)summarizeGroups {
    [self fillDisplay];
}

@end
