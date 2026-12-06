// SPDX-License-Identifier: GPL-3.0-or-later

// The Map's header: the row across the top of its window (the log's summary, space weather, QSL sync, Find, the watch list's
// bell, Map Display, Export PNG, Settings, Help) and the toolbar under it (the sidebar's button, the operating styles, the
// workflows, the panels' and the panes' buttons, the filters and their tags, More Filters, Clear, Save View, Copy Map, Focus
// Map). Its parts: the QSO filters' action, makeHeader, placeHeader (interface in MapInternal.h).
//
// Hosting:      the Map's root view, at its top (MapWindow.mm); K2 replaces both with the window's NSToolbar (D8).
// Identifiers:  map.header, map.toolbar, map.toolbar.*, map.filter.*, map.workflow, map.operatingstyle(.menu), the panes'
//               map.*.toggle, map.summary, map.solar, map.synced, map.find, map.bell, map.display.open, map.settings, map.help,
//               map.chips; More Filters' map.spots.only, map.spots.onlycall, map.parkplaces.open.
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
    NSButton *displayButton = smallButton(@"Map Display...", @"Map Display, in Settings: colours, markers, how worked areas are shaded, lines to contacts, the legend, "
                                                         @"distance rings, day and night, the grey line",
                                        ^{ openSettings(-7); });  // Settings at its Map Display page
    displayButton.identifier = @"map.display.open";
    for (NSControl *c in @[ mw.band, mw.mode, mw.dates, mw.confirmed ]) ADIFOnAction(c, ^{ qsoFilterChanged(c); });
    NSButton *save = smallButton(@"Export PNG...", @"Save the map as it is shown now, with its legend", ^{ exportPng(); });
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
    auto toolbarIcon = [&](NSButton *b, NSString *symbol) {
        iconOnly(b, symbol);
        b.controlSize = NSControlSizeRegular;
        b.bezelStyle = NSBezelStyleRounded;
        if (b.image)
            b.image = [b.image imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:16
                                                                                                             weight:NSFontWeightMedium]];
        [b.widthAnchor constraintEqualToConstant:36].active = YES;
        [b.heightAnchor constraintEqualToConstant:30].active = YES;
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
    mw.summaryLabel = [NSTextField labelWithString:@""];
    mw.summaryLabel.font = [NSFont systemFontOfSize:NSFont.systemFontSize weight:NSFontWeightSemibold];
    mw.summaryLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [mw.summaryLabel setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    mw.summaryLabel.identifier = @"map.summary";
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
    toolbarIcon(displayButton, @"paintpalette");
    toolbarIcon(save, @"square.and.arrow.up");
    NSStackView *header = [[NSStackView alloc] initWithFrame:NSZeroRect];
    header.spacing = 12;
    header.edgeInsets = NSEdgeInsetsMake(8, 12, 8, 12);
    header.identifier = @"map.header";
    [header addView:mw.summaryLabel inGravity:NSStackViewGravityLeading];
    // The panels, beside the panes in the toolbar: on (blue) while each shows, as a window or a frame of
    // the Operating Console; a click opens or closes it.
    mw.panelButtons = [NSMutableArray array];
    for (const panels::Spec *p : toolbarPanels()) {
        std::string id = p->id;
        __block NSButton *me = nil;
        NSButton *b = smallButton(p->title, p->tip, ^{
            bool want = me.state == NSControlStateValueOn;  // what the click asks for: on shows it, off closes it
            if (want != panels::shown(id)) panels::setShown(id, want);
            syncPanelButtons();
        });
        me = b;
        [b setButtonType:NSButtonTypePushOnPushOff];
        toolbarIcon(b, p->symbol);
        b.identifier = p->identifier;
        [mw.panelButtons addObject:b];
    }
    // Any window closed, shown or hidden, or made key: one of them, perhaps (a window hidden doesn't close).
    for (NSNotificationName name in @[ ADIFPanelShownNotification, NSWindowWillCloseNotification, NSWindowDidChangeOcclusionStateNotification,
                                       NSWindowDidBecomeKeyNotification ])
        ui::observe(name, nil, nil, ^(NSNotification *) { dispatch_async(dispatch_get_main_queue(), ^{ syncPanelButtons(); }); });
    NSButton *settings = smallButton(@"Settings", @"ADIF Lint's Settings: your station, the spot sources, park and map data", ^{ openSettings(-1); });
    toolbarIcon(settings, @"gearshape");
    settings.identifier = @"map.settings";
    NSButton *help = smallButton(@"Help", @"The user guide's Map section, in your browser", ^{
        ADIFOpenURL(@"https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/blob/main/docs/USER_GUIDE.md#interactive-map");
    });
    toolbarIcon(help, @"questionmark.circle");
    help.identifier = @"map.help";
    // The bell: the stations on your watch list spotted now, in a menu.
    mw.bell = [NSButton buttonWithTitle:@"" target:nil action:nil];
    mw.bell.controlSize = NSControlSizeRegular;
    mw.bell.font = [NSFont systemFontOfSize:NSFont.systemFontSize];
    mw.bell.bezelStyle = NSBezelStyleRounded;
    mw.bell.identifier = @"map.bell";
    mw.bell.accessibilityLabel = T(@"Watch list alerts");
    mw.bellMenu = [[NSMenu alloc] init];
    mw.bellMenu.delegate = mw.listRows;
    mw.bell.menu = mw.bellMenu;  // right-click too
    ADIFOnAction(mw.bell, ^{ [mw.bellMenu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, NSMaxY(mw.bell.bounds) + 4) inView:mw.bell]; });
    fillBell();
    mw.synced = [NSButton buttonWithTitle:@"" target:nil action:nil];
    mw.synced.bordered = NO;
    mw.synced.font = theme::small();
    mw.synced.contentTintColor = theme::faint();
    mw.synced.image = [NSImage imageWithSystemSymbolName:@"arrow.triangle.2.circlepath" accessibilityDescription:nil];
    mw.synced.imagePosition = NSImageLeading;
    mw.synced.identifier = @"map.synced";
    ADIFOnAction(mw.synced, ^{ adifhost::openUploads(); });
    [mw.synced setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    mw.findField = [[NSSearchField alloc] initWithFrame:NSZeroRect];
    mw.findField.placeholderString = T(@"Find a call, grid, DXCC entity or park");
    mw.findField.toolTip = T(@"Find on the map: a call (your QSOs with it, or its spot), a grid square, a DXCC entity you worked, a POTA park "
                             @"(by reference or name). Return chooses it; more than one, a menu of them");
    mw.findField.identifier = @"map.find";
    mw.findField.toolTip = [mw.findField.toolTip stringByAppendingString:@"  (\u2318F)"];
    mw.findField.sendsWholeSearchString = YES;
    mw.findField.controlSize = NSControlSizeSmall;
    NSLayoutConstraint *findWidth = [mw.findField.widthAnchor constraintEqualToConstant:230];
    findWidth.priority = NSLayoutPriorityDefaultLow;
    findWidth.active = YES;
    [mw.findField.widthAnchor constraintGreaterThanOrEqualToConstant:140].active = YES;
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
    for (NSView *v in @[ mw.solarTile, mw.synced, mw.findField, mw.bell, displayButton, save, settings, help ])
        [header addView:v inGravity:NSStackViewGravityTrailing];
    [header setVisibilityPriority:NSStackViewVisibilityPriorityDetachOnlyIfNecessary forView:mw.synced];  // the first to go when narrow
    [header setVisibilityPriority:NSStackViewVisibilityPriorityDetachOnlyIfNecessary - 1 forView:mw.solarTile];
    [header setCustomSpacing:14 afterView:mw.solarTile];
    fillSynced();
    [header setCustomSpacing:14 afterView:mw.findField];
    [header setCustomSpacing:20 afterView:mw.bell];
    [header setCustomSpacing:6 afterView:displayButton];
    [header setCustomSpacing:20 afterView:save];
    [header setCustomSpacing:6 afterView:settings];

    // The toolbar under the header: History or Live; what the map shows now (the QSOs and their
    // dates, or the stations spotted); the filters, the ones it can't show as tags; Clear.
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
    // Its own actions, at its end: the view kept as a Quick View, the map copied, the map alone.
    NSButton *keepView = smallButton(@"Save View...", @"Keep the layers, colours and filters as they are now as a Quick View of your own, in "
                                                      @"this workflow (right-click one of yours to remove it)",
                                     ^{});
    __weak NSButton *weakKeep = keepView;
    ADIFOnAction(keepView, ^{ showSaveView(weakKeep); });
    toolbarIcon(keepView, @"bookmark");
    keepView.identifier = @"map.toolbar.saveview";
    NSButton *copyButton = smallButton(@"Copy Map", @"Copy the map as it is shown now, with its legend, to paste into a message or document "
                                                    @"(Export PNG... saves it)",
                                       ^{ copyMap(); });
    toolbarIcon(copyButton, @"doc.on.doc");
    copyButton.identifier = @"map.toolbar.copy";
    mw.focusButton = smallButton(@"Focus Map", @"The map alone: hide the sidebar, the list and the selected panel (again to bring them back)",
                                 ^{ focusMap(); });
    [mw.focusButton setButtonType:NSButtonTypePushOnPushOff];
    toolbarIcon(mw.focusButton, @"arrow.up.left.and.arrow.down.right");
    mw.focusButton.identifier = @"map.toolbar.focus";
    // New QSO, the Log Table and the panes: a group of their own at the right of the styles and workflows.
    // Apple's order (HIG Toolbars): the sidebar button at the leading edge, beside the sidebar; the
    // panels; the list and the selected panel (the inspector) at the trailing edge, beside it.
    NSStackView *windowsAndPanes = cluster([mw.panelButtons arrayByAddingObjectsFromArray:@[ mw.paneToggle[1], mw.paneToggle[2] ]]);
    windowsAndPanes.identifier = @"map.toolbar.panes";
    [windowsAndPanes setCustomSpacing:14 afterView:mw.panelButtons.lastObject];  // the panels, then the Map's own panes
    toolbar.pinnedRight = windowsAndPanes;
    syncPanelButtons();
    NSStackView *leading = cluster(@[ mw.paneToggle[0], mw.operatingStyleBar, mw.operatingStyleMenu ]);
    [leading setCustomSpacing:12 afterView:mw.paneToggle[0]];
    leading.identifier = @"map.toolbar.leading";
    for (NSView *v in @[ leading, mw.workflow, windowsAndPanes, cluster(@[ mw.band, mw.mode, mw.dates, mw.confirmed, mw.dxccBar, mw.potaBar, mw.spotAgeBar, mw.spotSourceBar, mw.continentPopup, mw.moreFilters ]),
                         cluster(@[ mw.chips, mw.clearFilters ]), cluster(@[ keepView, copyButton, mw.focusButton ]) ])
        [toolbar addSubview:v];
    return MapHeader{header, toolbar};
}

NSLayoutYAxisAnchor *placeHeader(NSView *root, const MapHeader &h) {
    NSBox *underHeader = [[NSBox alloc] initWithFrame:NSZeroRect], *underToolbar = [[NSBox alloc] initWithFrame:NSZeroRect];
    underHeader.boxType = underToolbar.boxType = NSBoxSeparator;
    for (NSView *v in @[ h.header, underHeader, h.toolbar, underToolbar ]) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [root addSubview:v];
    }
    [NSLayoutConstraint activateConstraints:@[
        [h.header.topAnchor constraintEqualToAnchor:root.topAnchor],
        [h.header.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [h.header.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        [underHeader.topAnchor constraintEqualToAnchor:h.header.bottomAnchor],
        [underHeader.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [underHeader.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        [h.toolbar.topAnchor constraintEqualToAnchor:underHeader.bottomAnchor constant:6],
        [h.toolbar.leadingAnchor constraintEqualToAnchor:root.leadingAnchor constant:12],
        [h.toolbar.trailingAnchor constraintEqualToAnchor:root.trailingAnchor constant:-12],
        [underToolbar.topAnchor constraintEqualToAnchor:h.toolbar.bottomAnchor constant:6],
        [underToolbar.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [underToolbar.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
    ]];
    return underToolbar.bottomAnchor;
}

}  // namespace map
