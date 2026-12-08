// SPDX-License-Identifier: GPL-3.0-or-later

// The Map's header: its controls, which its toolbar shows (MapToolbar.mm: the window's NSToolbar, or the frame's row), and the
// filter bar under them, in the content (the QSO and spot filters, their tags, More Filters, Clear). Its parts: the QSO filters'
// action, makeHeader, placeHeader (interface in MapInternal.h).
//
// Hosting:      the Map's root view, at its top (MapWindow.mm): the frame's row, then the filter bar; the toolbar's controls in the
//               window's toolbar or that row (MapToolbar.mm).
// Identifiers:  map.toolbar (the filter bar), map.filter.*, map.chips, map.workflow, map.operatingstyle(.menu), the panes'
//               map.*.toggle, map.solar, map.find, map.bell; More Filters' map.spots.only, map.spots.onlycall, map.parkplaces.open.
// See:          docs/WINDOWING_ARCHITECTURE.md 10.1 and 10.2.

#import "Panels/Map/MapInternal.h"
#import "Foundation/L10n.h"
#import "Foundation/Network.h"
#import "Foundation/Observe.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "Panels/Map/MapView.h"
#import "Services/Spots.h"
#import "UI/Controls.h"
#import "UI/WrapRow.h"
#import "Windowing/Panels.h"

#include <algorithm>
#include <cmath>
#include <optional>

using namespace adifhost;

using namespace mapview;

// A filter's popup that names what it filters while it filters ("Band: 20m"; "All bands" as it is).
@interface ADIFPrefixPopUpCell : NSPopUpButtonCell
@property(nonatomic, copy) NSString *prefix;
@end

@implementation ADIFPrefixPopUpCell
- (NSAttributedString *)shown:(NSAttributedString *)title {
    if (!self.prefix.length || self.indexOfSelectedItem <= 0 || !title.length) return title;
    NSMutableAttributedString *t = [title mutableCopy];
    [t insertAttributedString:[[NSAttributedString alloc] initWithString:[self.prefix stringByAppendingString:@" "]
                                                              attributes:[title attributesAtIndex:0 effectiveRange:nil]]
                      atIndex:0];
    return t;
}
- (NSRect)drawTitle:(NSAttributedString *)title withFrame:(NSRect)frame inView:(NSView *)view {
    // The frame is the item's own title's width: the prefix needs the room the popup has (less its arrows).
    if (self.prefix.length && self.indexOfSelectedItem > 0) frame.size.width = std::max(frame.size.width, NSWidth(view.bounds) - frame.origin.x - 18);
    return [super drawTitle:[self shown:title] withFrame:frame inView:view];
}
- (NSSize)cellSize {
    NSSize size = [super cellSize];
    if (self.prefix.length && self.indexOfSelectedItem > 0)
        size.width += std::ceil([[self.prefix stringByAppendingString:@" "] sizeWithAttributes:@{NSFontAttributeName : self.font ?: [NSFont systemFontOfSize:0]}].width);
    return size;
}
@end

namespace map {

#pragma mark - The QSO filters

// The toolbar's band, mode, dates and confirmation and the sidebar's QSO markers share it: each saves the markers' box too.
void qsoFilterChanged(NSControl *c) {
    settings::mapContacts.set(mw.contacts.state == NSControlStateValueOn);
    if (c == mw.dates && mw.dates.indexOfSelectedItem == 4) showDateRange();
    if (c == mw.confirmed && mw.viewSetConfirmed) {  // your own choice now, not Needs confirmation's
        mw.viewSetConfirmed = false;
        settings::mapQuickView.set(-1);
    }
    refresh();
}

#pragma mark - The header and the toolbar

MapHeader makeHeader() {
    // Filters: which QSOs.
    mw.band = ADIFPopup(@[ @"All bands" ]);
    mw.mode = ADIFPopup(@[ @"All modes" ]);
    for (NSPopUpButton *p in @[ mw.band, mw.mode ]) {  // "Band: 20m" while it filters
        NSMenu *items = p.menu;
        ADIFPrefixPopUpCell *c = [[ADIFPrefixPopUpCell alloc] initTextCell:@"" pullsDown:NO];
        p.cell = c;
        c.menu = items;
        c.prefix = p == mw.band ? T(@"Band:") : T(@"Mode:");
        [c selectItemAtIndex:0];
    }
    // Live's spot filters, in the toolbar too: how new, from which source.
    NSMutableArray *ageBarTitles = [NSMutableArray array];
    for (const char *t : kSpotAgeBarTitles) [ageBarTitles addObject:@(t)];
    mw.spotAgeBar = ADIFPopup(ageBarTitles);
    mw.spotAgeBar.identifier = @"map.filter.age";
    mw.spotAgeBar.toolTip = T(@"How new the spots are (as in Sources and Filters)");
    ADIFOnAction(mw.spotAgeBar, ^{
        settings::mapSpotsAgeAt.set(mw.spotAgeBar.indexOfSelectedItem);
        if (mw.spotAge) [mw.spotAge selectItemAtIndex:mw.spotAgeBar.indexOfSelectedItem];
        refreshSpots();
    });
    mw.dxccBar = ADIFPopup(@[ @"Any DXCC", @"Needed on its band", @"New DXCC", @"New band", @"New mode", @"Worked before" ]);
    mw.potaBar = ADIFPopup(@[ @"Any program", @"POTA only", @"New POTA parks", @"Plain DX only" ]);
    for (NSPopUpButton *p in @[ mw.dxccBar, mw.potaBar ]) {  // "DXCC: New band", "Spots: POTA only" while they filter (before
                                                              // their actions: a control's action is its cell's)
        NSMenu *items = p.menu;
        ADIFPrefixPopUpCell *c = [[ADIFPrefixPopUpCell alloc] initTextCell:@"" pullsDown:NO];
        p.cell = c;
        c.menu = items;
        c.prefix = p == mw.dxccBar ? T(@"DXCC:") : T(@"Spots:");
        [c selectItemAtIndex:0];
    }
    mw.dxccBar.identifier = @"map.filter.dxccneed";
    mw.dxccBar.toolTip = T(@"The spots by what they mean for your DXCC (the Quick Views have them too)");
    ADIFOnAction(mw.dxccBar, ^{
        static const int kLens[] = {0, 1, 2, 3, 4, 8};
        NSInteger i = std::clamp<NSInteger>(mw.dxccBar.indexOfSelectedItem, 0, 5);
        chooseQuickView(kLens[i]);
    });
    mw.potaBar.identifier = @"map.filter.pota";
    mw.potaBar.toolTip = T(@"POTA's spots: all of them with the rest, only POTA's, only parks you haven't worked, or none (plain DX spots, "
                           @"no program); as Sources and Filters' program");
    ADIFOnAction(mw.potaBar, ^{
        NSInteger i = mw.potaBar.indexOfSelectedItem;
        settings::mapSpotsProgram.set(i == 1 || i == 2 ? "POTA" : i == 3 ? "-" : "");
        fillSpotsPopover();
        if (i == 2) chooseQuickView(5);  // New POTA parks
        else if (mw.spotLens == 5 || mw.spotLens == 6) chooseQuickView(0);
        else refreshSpots();
    });
    mw.spotSourceBar = ADIFPopup(@[ @"All sources" ]);
    for (adif::SpotSource src : kSpotSources) [mw.spotSourceBar addItemWithTitle:ADIFString(tr(adif::spotSourceName(src)))];
    mw.spotSourceBar.identifier = @"map.filter.source";
    mw.spotSourceBar.toolTip = T(@"Which source's spots show: all, or one of them (Sources and Filters can choose two)");
    ADIFOnAction(mw.spotSourceBar, ^{
        NSInteger i = mw.spotSourceBar.indexOfSelectedItem;
        if (i < 0 || i > (NSInteger)kSpotSourceCount) return;  // "2 sources": as Sources and Filters left them
        std::string hidden;
        for (size_t k = 0; k < kSpotSourceCount && i > 0; ++k)
            if ((NSInteger)k != i - 1) hidden += std::string(hidden.empty() ? "" : ",") + adif::spotSourceName(kSpotSources[k]);
        settings::mapSpotsHidden.set(hidden);
        fillSpotsPopover();
        refreshSpots();
    });
    mw.dates = ADIFPopup(@[ @"All dates", @"Last 30 days", @"Last 12 months", @"This year" ]);
    mw.confirmed = ADIFPopup(@[ @"All QSOs", @"Confirmed", @"Not confirmed", @"Confirmed on LoTW", @"Confirmed by eQSL", @"Confirmed by card",
                                @"Not confirmed on LoTW" ]);
    mw.confirmed.toolTip = T(@"Confirmed by any of card (QSL_RCVD), LoTW or eQSL, or by one of them; or not");
    mw.confirmed.identifier = @"map.filter.confirmed";
    for (NSControl *c in @[ mw.band, mw.mode, mw.dates, mw.confirmed ]) ADIFOnAction(c, ^{ qsoFilterChanged(c); });
    // Who hears a station (More Filters' Spots): its spots turned around, as on PSKReporter's map.
    mw.spotsOnly = ADIFCheckbox(@"Show who hears", settings::mapSpotsOnly.get());
    mw.spotsOnly.toolTip = T(@"Turn the spots around: the stations that heard this one (you, when the callsign is empty), each where it is with "
                             @"a line to it, as on PSKReporter's map. PSKReporter is asked about this callsign while it is on");
    mw.spotsOnly.identifier = @"map.spots.only";
    mw.spotsOnlyCall = [NSTextField textFieldWithString:ADIFString(settings::mapSpotsOnlyCall.get())];
    mw.spotsOnlyCall.placeholderString = settings::stationCall.get().empty() ? T(@"callsign") : ADIFString(settings::stationCall.get());
    mw.spotsOnlyCall.toolTip = T(@"The station whose listeners to show; empty: your callsign (Your Station)");
    mw.spotsOnlyCall.identifier = @"map.spots.onlycall";
    ((NSTextFieldCell *)mw.spotsOnlyCall.cell).sendsActionOnEndEditing = YES;
    [mw.spotsOnlyCall.widthAnchor constraintEqualToConstant:110].active = YES;
    ADIFOnAction(mw.spotsOnly, ^{
        settings::mapSpotsOnly.set(mw.spotsOnly.state == NSControlStateValueOn);
        refreshSpots();
    });
    ADIFOnAction(mw.spotsOnlyCall, ^{
        NSString *call = [[mw.spotsOnlyCall.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] uppercaseString];
        mw.spotsOnlyCall.stringValue = call;
        settings::mapSpotsOnlyCall.set(ADIFStd(call));
        if (call.length && mw.spotsOnly.state != NSControlStateValueOn) {  // a callsign typed: ticked too
            mw.spotsOnly.state = NSControlStateValueOn;
            settings::mapSpotsOnly.set(true);
        }
        refreshSpots();
    });
    // POTA parks in: the park filter (which parks you haven't worked show), beside the spots.
    mw.parkPlacesButton = smallButton(@"everywhere", @"Which POTA parks you haven't worked show, on the map and in the list beside it: "
                                                     @"those in the POTA locations and US counties you choose (at first, your station's)",
                                      ^{ showParkPlaces(); });
    mw.parkPlacesButton.identifier = @"map.parkplaces.open";
    mw.moreFilters = smallButton(@"More Filters...", @"Keep the QSOs in chosen places: continents, countries, zones, US states, counties and "
                                                      @"regions, POTA locations; choose where unworked POTA parks show", ^{ showMoreFilters(); });
    mw.moreFilters.identifier = @"map.filter.more";
    mw.clearFilters = smallButton(@"Clear", @"Show every QSO again: all bands, modes, dates and places (and in Live, every spot)", ^{
        settings::Batch cleared;  // told once
        for (NSPopUpButton *p in @[ mw.band, mw.mode, mw.dates, mw.confirmed ]) [p selectItemAtIndex:0];
        if (live()) {  // every spot again: any program (POTA's own in POTA), source and country too
            settings::mapSpotsProgram.set(workflow() == 3 ? "POTA" : "");
            settings::mapSpotsHidden.clear();
            settings::mapSpotsDxOnly.set(false);
            settings::mapSpotsStations.clear();
            settings::mapSpotsSpotters.clear();
            settings::mapSpotsOnly.set(false);
            if (mw.filterPopover) fillPlaceControls();
            fillSpotsPopover();
            if (mw.spotLens > 0) chooseQuickView(0);
            else refreshSpots();
        }
        if (mw.viewSetConfirmed) {  // Needs confirmation's filter gone: All QSOs
            mw.viewSetConfirmed = false;
            settings::mapQuickView.set(0);
        }
        settings::reset(settings::kResetByMapClear);  // the place filters (adif_settings.h), as at first
        if (mw.filterPopover) fillPlaceControls();
        refresh();
    });
    mw.clearFilters.identifier = @"map.filter.clear";
    auto toolbarIcon = [&](NSButton *b, NSString *symbol) {  // as a toolbar's button: its bezel, its size the toolbar's
        iconOnly(b, symbol);
        b.controlSize = NSControlSizeRegular;
        b.bezelStyle = NSBezelStyleToolbar;
    };
    // The workflows: History, the log; Live, the spots.
    mw.workflow = [NSSegmentedControl segmentedControlWithLabels:@[ T(@"History"), T(@"Live"), T(@"DX Chase"), T(@"POTA") ]
                                                     trackingMode:NSSegmentSwitchTrackingSelectOne
                                                           target:nil
                                                           action:nil];
    [mw.workflow setImage:[NSImage imageWithSystemSymbolName:@"clock.arrow.circlepath" accessibilityDescription:nil] forSegment:0];
    [mw.workflow setImage:[NSImage imageWithSystemSymbolName:@"antenna.radiowaves.left.and.right" accessibilityDescription:nil] forSegment:1];
    [mw.workflow setToolTip:T(@"History: your log on the map, and what it reached on each layer (squares, countries, states, zones, parks), "
                              @"to look back and plan")
                 forSegment:0];
    [mw.workflow setToolTip:T(@"Live: the stations spotted now, and which of them your log needs (a new DXCC, band, mode or park)")
                 forSegment:1];
    [mw.workflow setImage:[NSImage imageWithSystemSymbolName:@"scope" accessibilityDescription:nil] forSegment:2];
    [mw.workflow setImage:[NSImage imageWithSystemSymbolName:@"leaf" accessibilityDescription:nil] forSegment:3];
    [mw.workflow setToolTip:T(@"DX Chase: Live for the DXCC entities and bands you need: their spots first (Needed on its band), plain DX "
                              @"spots, none from your own country, the grey line. It keeps its own settings")
                 forSegment:2];
    [mw.workflow setToolTip:T(@"POTA: Live for the parks: the POTA activators spotted, every park with those you worked, no DXCC shading. "
                              @"It keeps its own settings")
                 forSegment:3];
    mw.workflow.selectedSegment = workflow();
    mw.workflow.identifier = @"map.workflow";
    ADIFOnAction(mw.workflow, ^{ switchWorkflow((int)mw.workflow.selectedSegment); });
    // The operating style: what the Map shows for a way of operating, a segment each, like the
    // workflows'; the chosen one clicked again is no style. Its menu beside: Reset, Restore, What Changed.
    mw.operatingStyleBar = [NSSegmentedControl segmentedControlWithLabels:@[ @"", @"", @"", @"" ]
                                                             trackingMode:NSSegmentSwitchTrackingSelectAny
                                                                   target:nil
                                                                   action:nil];
    {
        static NSString *const kStyleSymbols[styles::kStyleCount] = {@"person.2", @"binoculars", @"trophy", @"backpack"};
        for (int i = 0; i < styles::kStyleCount; ++i)
            [mw.operatingStyleBar setImage:[NSImage imageWithSystemSymbolName:kStyleSymbols[i] accessibilityDescription:nil] forSegment:i];
    }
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
    mw.operatingStyleMenu.menu.delegate = mw.listRows;
    fillOperatingStyleBar();
    // The panes' buttons: the sidebar, the list, the selected panel.
    NSString *const paneTitles[3] = {N(@"Sidebar"), N(@"List"), N(@"Selected")};
    NSString *const paneSymbols[3] = {@"sidebar.left", @"rectangle.bottomthird.inset.fill", @"sidebar.right"};
    NSString *const paneIds[3] = {@"map.sidebar.toggle", @"map.list.toggle", @"map.selected.toggle"};
    NSString *const paneTips[3] = {
        N(@"Show or hide the sidebar: the Quick Views, the spots, the layers, the map's colours and the filters"),
        N(@"Show or hide the list under the map: the QSOs of what you click, or the contacts, POTA parks or spots in view, with their "
          @"distance and bearing from your station, the map's centre or a grid square"),
        N(@"Show or hide the panel of what you chose on the map (its QSOs, what it means for your log, New QSO), and the situation")};
    for (int i = 0; i < 3; ++i) {
        NSButton *b = [NSButton buttonWithTitle:T(paneTitles[i]) target:nil action:nil];
        [b setButtonType:NSButtonTypePushOnPushOff];
        toolbarIcon(b, paneSymbols[i]);
        b.toolTip = T(paneTips[i]);
        b.identifier = paneIds[i];
        int pane = i;
        ADIFOnAction(b, ^{ showPane(pane, mw.paneToggle[pane].state == NSControlStateValueOn); });
        mw.paneToggle[i] = b;
    }
    // The bell: the stations on your watch list spotted now, in a menu.
    mw.bell = [NSButton buttonWithTitle:@"" target:nil action:nil];
    mw.bell.controlSize = NSControlSizeRegular;
    mw.bell.font = [NSFont systemFontOfSize:NSFont.systemFontSize];
    mw.bell.bezelStyle = NSBezelStyleToolbar;
    mw.bell.identifier = @"map.bell";
    mw.bell.accessibilityLabel = T(@"Watch list alerts");
    mw.bellMenu = [[NSMenu alloc] init];
    mw.bellMenu.delegate = mw.listRows;
    mw.bell.menu = mw.bellMenu;  // right-click too
    ADIFOnAction(mw.bell, ^{ [mw.bellMenu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, NSMaxY(mw.bell.bounds) + 4) inView:mw.bell]; });
    fillBell();
    mw.findField = [[NSSearchField alloc] initWithFrame:NSZeroRect];
    mw.findField.placeholderString = T(@"Find a call, grid, DXCC entity or park");
    mw.findField.toolTip = T(@"Find on the map: a call (your QSOs with it, or its spot), a grid square, a DXCC entity you worked, a POTA park "
                             @"(by reference or name). Return chooses it; more than one, a menu of them");
    mw.findField.identifier = @"map.find";
    mw.findField.toolTip = [mw.findField.toolTip stringByAppendingString:@"  (\u2318F)"];
    mw.findField.sendsWholeSearchString = YES;
    mw.findField.controlSize = NSControlSizeSmall;
    mw.findMenu = [[NSMenu alloc] init];
    mw.findMenu.delegate = mw.listRows;
    mw.findField.menu = mw.findMenu;  // right-click: the results too
    ADIFOnAction(mw.findField, ^{ findTyped(); });
    // Space weather: the indices from NOAA SWPC, once turned on in its popover.
    mw.solarTile = [NSButton buttonWithTitle:@"" target:nil action:nil];
    mw.solarTile.bordered = NO;
    mw.solarTile.font = theme::digits(NSFont.smallSystemFontSize, NSFontWeightMedium);
    mw.solarTile.image = [NSImage imageWithSystemSymbolName:@"sun.max" accessibilityDescription:nil];
    mw.solarTile.imagePosition = NSImageLeading;
    mw.solarTile.identifier = @"map.solar";
    mw.solarTile.accessibilityLabel = T(@"Space weather");
    ADIFOnAction(mw.solarTile, ^{ showSolarPopover(); });
    [mw.solarTile setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    fillSolarTile();

    // The filter bar, under the toolbar: the filters, the ones it can't show as tags; Clear.
    mw.continentPopup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    mw.continentPopup.toolTip = T(@"Keep the QSOs and spots on one continent (More Filters can choose several)");
    mw.continentPopup.identifier = @"map.filter.continent";
    ADIFOnAction(mw.continentPopup, ^{
        NSString *code = mw.continentPopup.selectedItem.representedObject;
        if (mw.continentPopup.indexOfSelectedItem == 0) settings::mapFilterContinents.clear();
        else if (code) settings::mapFilterContinents.set(ADIFStd(code));
        else return;  // "2 continents": as More Filters left them
        if (mw.filterPopover) fillPlaceControls();
        refresh();
    });
    mw.chips = [[NSStackView alloc] initWithFrame:NSZeroRect];
    mw.chips.spacing = 4;
    mw.chips.identifier = @"map.chips";
    for (NSControl *c in @[ mw.band, mw.mode, mw.dates, mw.confirmed, mw.dxccBar, mw.potaBar, mw.spotAgeBar, mw.spotSourceBar, mw.continentPopup, mw.moreFilters,
                            mw.clearFilters ]) {
        c.controlSize = NSControlSizeSmall;
        c.font = theme::small();
    }
    auto cluster = [](NSArray<NSView *> *views) {
        NSStackView *c = [NSStackView stackViewWithViews:views];
        c.spacing = 6;
        c.detachesHiddenViews = YES;
        return c;
    };
    workflowBars(workflow());
    ADIFWrapRow *toolbar = [[ADIFWrapRow alloc] initWithFrame:NSZeroRect];  // wraps in a narrow window
    toolbar.spacing = toolbar.lineSpacing = 15;
    toolbar.rules = YES;
    toolbar.identifier = @"map.toolbar";
    // The filters, then their tags and Clear. The workflows, the styles and the panes' buttons are the toolbar's (MapToolbar.mm),
    // and so is what was at the toolbar's end (Save View, Copy Map, Focus Map: in More).
    for (NSView *v in @[ cluster(@[ mw.band, mw.mode, mw.dates, mw.confirmed, mw.dxccBar, mw.potaBar, mw.spotAgeBar, mw.spotSourceBar, mw.continentPopup,
                                    mw.moreFilters ]),
                         cluster(@[ mw.chips, mw.clearFilters ]) ])
        [toolbar addSubview:v];
    return MapHeader{nil, toolbar};
}

// `v`'s trailing edge at `root`'s, giving way (below required) to the frame's row's cap (capRow, MapToolbar.mm).
static NSLayoutConstraint *trailingUnlessCapped(NSView *v, NSView *root) {
    NSLayoutConstraint *c = [v.trailingAnchor constraintEqualToAnchor:root.trailingAnchor];
    c.priority = NSLayoutPriorityRequired - 1;
    return c;
}

NSLayoutYAxisAnchor *placeHeader(NSView *root, const MapHeader &h) {
    // The frame's row (empty, no height, in the Map's own window, whose toolbar has its controls), then the filter bar, a rule under.
    NSBox *underToolbar = [[NSBox alloc] initWithFrame:NSZeroRect];
    underToolbar.boxType = NSBoxSeparator;
    NSView *filters = filterSlot(h.toolbar);  // in a frame, the filter bar leaves it for Filters (n)'s popover
    for (NSView *v in @[ h.bar, filters, underToolbar ]) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [root addSubview:v];
    }
    [NSLayoutConstraint activateConstraints:@[
        [h.bar.topAnchor constraintEqualToAnchor:root.topAnchor],
        [h.bar.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        trailingUnlessCapped(h.bar, root),
        [filters.topAnchor constraintEqualToAnchor:h.bar.bottomAnchor],
        [filters.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [filters.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        [underToolbar.topAnchor constraintEqualToAnchor:filters.bottomAnchor],
        [underToolbar.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [underToolbar.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
    ]];
    return underToolbar.bottomAnchor;
}

}  // namespace map
