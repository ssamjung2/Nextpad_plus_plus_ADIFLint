// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Map's header: its controls, which its toolbar shows (MapToolbar.mm: the window's NSToolbar, or the frame's row), and the
// filter bar under them, in the content (the QSO and spot filters, their tags, More Filters, Clear). Its parts: ADIFPrefixPopUpCell
// (file-private), the QSO filters' action, makeHeader, placeHeader (interface in MapInternal.h).
//
// Hosting:      the Map's root view, at its top (MapWindow.mm): the frame's row, then the filter bar; the toolbar's controls in the
//               window's toolbar or that row (MapToolbar.mm).
// Identifiers:  map.toolbar (the filter bar), map.filter.*, map.chips, map.workflow, the panes' map.*.toggle,
//               map.solar, map.find, map.bell; More Filters' map.spots.only, map.spots.onlycall, map.parkplaces.open.
// See:          docs/design/WINDOWING_ARCHITECTURE.md, 10.1 and 10.2.

#import "Panels/Map/MapInternal.h"
#import "Services/Hunt.h"
#import "Foundation/L10n.h"
#import "Foundation/Network.h"
#import "Foundation/Observe.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "Panels/Map/MapView.h"
#import "Services/Spots.h"
#import "UI/Controls.h"
#import "UI/Night.h"
#import "UI/WrapRow.h"
#import "Windowing/Console.h"
#import "Windowing/Panels.h"

#include <algorithm>
#include <cmath>
#include <optional>
#include <utility>

using namespace adifhost;

using namespace mapview;

#pragma mark - A filter popup that names its filter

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
        size.width += std::ceil(
            [[self.prefix stringByAppendingString:@" "] sizeWithAttributes:@{NSFontAttributeName : self.font ?: [NSFont systemFontOfSize:0]}].width);
    return size;
}
@end

namespace map {

#pragma mark - The QSO filters

void qsoFilterChanged(NSControl *c) {
    settings::mapContacts.set(mw.contacts.state == NSControlStateValueOn);
    if (c == mw.band) hunt::setBand(mw.band.indexOfSelectedItem > 0 ? ADIFStd(mw.band.titleOfSelectedItem) : "");  // one band everywhere
    if (c == mw.dates && mw.dates.indexOfSelectedItem == 4) showDateRange();
    if (c == mw.confirmed && mw.viewSetConfirmed) {  // your own choice now, not Needs confirmation's
        mw.viewSetConfirmed = false;
        settings::mapQuickView.set(-1);
    }
    refresh();
}

#pragma mark - Mode, Offline and Night

int modeGroupNow() { return onAir() ? hunt::modeGroup() : mw.historyModeGroup; }

void followModeAndSwitches() {
    if (mw.modeToggle) {
        const int group = modeGroupNow();
        const NSInteger segment = group < 0 ? 3 : group;  // All after the three groups
        if (mw.modeToggle.selectedSegment != segment) mw.modeToggle.selectedSegment = segment;
    }
    for (auto [button, on] : {std::pair{mw.offlineButton, ADIFOffline()}, std::pair{mw.nightButton, ADIFNightMode()}})
        if (button) button.state = on ? NSControlStateValueOn : NSControlStateValueOff;
}

// A segment of Mode chosen. On the Air's does what the Operating and Activation views' Mode does (the hunt's mode, and New QSO's in a
// group), so the three toolbars show one mode; the hunt's notice brings the QSOs and spots again (huntChanged). Log History's its own.
static void modeChosen() {
    const NSInteger segment = mw.modeToggle.selectedSegment;
    const int group = segment >= 0 && segment < 3 ? (int)segment : -1;
    if (onAir()) {
        if (console::activationCalls().setModeGroup) console::activationCalls().setModeGroup(group);
        else hunt::setModeGroup(group);
        return;
    }
    mw.historyModeGroup = group;
    refresh();
}

// On the Air needs the network: Offline Mode on takes the Map to Log History, said in the status bar; off brings On the Air back if
// Offline took it from there (owner, part 2 Q1). switchWorkflow lets backOnAir go, so a workflow chosen meanwhile stays.
void offlineChanged() {
    followModeAndSwitches();
    if (ADIFOffline() && onAir()) {
        switchWorkflow(0);
        mw.backOnAir = true;
        setStatus(N_("Offline: Log History until you're back on line"));
    } else if (!ADIFOffline() && mw.backOnAir) {
        switchWorkflow(1);
    }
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
    // On the Air's spot filters, in the toolbar too: how new, from which source.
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
        fillSourceBoxes(mw.moreSource);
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
        mw.spottedTokens.enabled = !settings::mapSpotsOnly.get();  // Who hears names the station itself
        refreshSpots();
    });
    ADIFOnAction(mw.spotsOnlyCall, ^{
        NSString *call = [[mw.spotsOnlyCall.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] uppercaseString];
        mw.spotsOnlyCall.stringValue = call;
        settings::mapSpotsOnlyCall.set(ADIFStd(call));
        if (call.length && mw.spotsOnly.state != NSControlStateValueOn) {  // a callsign typed: ticked too
            mw.spotsOnly.state = NSControlStateValueOn;
            settings::mapSpotsOnly.set(true);
            mw.spottedTokens.enabled = NO;
        }
        refreshSpots();
    });
    // POTA parks in: the park filter (which parks you haven't worked show), beside the spots.
    mw.parkPlacesButton = smallButton(@"everywhere", @"Which POTA parks you haven't worked show, on the map and in the list beside it: "
                                                     @"those in the POTA locations and US counties you choose (at first, your station's)",
                                      ^{ showParkPlaces(); });
    mw.parkPlacesButton.identifier = @"map.parkplaces.open";
    mw.moreFilters = smallButton(@"More Filters…", @"Keep the QSOs in chosen places: continents, countries, zones, US states, counties and "
                                                      @"regions, POTA locations; choose where unworked POTA parks show", ^{ showMoreFilters(); });
    mw.moreFilters.identifier = @"map.filter.more";
    mw.clearFilters = smallButton(@"Clear", @"Show every QSO again: all bands, modes, dates and places (and On the Air, every source and "
                                            @"place; the hunt stays as ticked)", ^{
        settings::Batch cleared;  // told once
        for (NSPopUpButton *p in @[ mw.band, mw.mode, mw.dates, mw.confirmed ]) [p selectItemAtIndex:0];
        mw.only.clear();  // the Logbook's QSOs, if they were alone
        hunt::setBand("");  // the Spots panel's band strip too
        if (onAir()) hunt::setModeGroup(-1);  // Mode: the hunt's, as its band
        else mw.historyModeGroup = -1;
        if (onAir()) {  // every source and country again (the hunt is the sidebar's, and the Spots panel's)
            settings::mapSpotsHidden.clear();
            settings::mapSpotsDxOnly.set(false);
            settings::mapSpotsStations.clear();
            settings::mapSpotsSpotters.clear();
            settings::mapSpotsOnly.set(false);
            if (mw.filterPopover) fillPlaceControls();
            fillSpotsPopover();
            refreshSpots();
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
    // The workflows: Log History, the log; On the Air, the spots. Their names alone (HIG Segmented controls: text or images, not both).
    mw.workflow = [NSSegmentedControl segmentedControlWithLabels:@[ T(@"Log History"), T(@"On the Air") ]
                                                     trackingMode:NSSegmentSwitchTrackingSelectOne
                                                           target:nil
                                                           action:nil];
    [mw.workflow setToolTip:T(@"Log History: your log on the map, and what it reached on each layer (squares, countries, states, zones, "
                              @"parks), to look back and plan")
                 forSegment:0];
    [mw.workflow setToolTip:T(@"On the Air: the stations spotted now, and which of them your log needs (a new DXCC, band, mode or park)")
                 forSegment:1];
    mw.workflow.selectedSegment = workflow();
    mw.workflow.identifier = @"map.workflow";
    ADIFOnAction(mw.workflow, ^{ switchWorkflow((int)mw.workflow.selectedSegment); });
    // Mode: the QSOs and spots by mode group, the filter bar's Mode keeping the exact modes within it. On the Air's is the hunt's,
    // one switch with the Spots panel's and the Operating and Activation views' Mode; Log History's its own (owner, part 2 Q2).
    mw.modeToggle = [NSSegmentedControl segmentedControlWithLabels:@[ T(@"CW"), T(@"Phone"), T(@"Data"), T(@"All") ]
                                                       trackingMode:NSSegmentSwitchTrackingSelectOne
                                                             target:nil
                                                             action:nil];
    NSString *const modeTips[4] = {N(@"CW: the QSOs and spots in CW"),
                                   N(@"Phone: the QSOs and spots in SSB, FM, AM or digital voice"),
                                   N(@"Data: the QSOs and spots in FT8, FT4, RTTY and the other data modes"),
                                   N(@"All: every mode (the filter bar's Mode can still choose one)")};
    for (NSInteger i = 0; i < 4; ++i) [mw.modeToggle setToolTip:T(modeTips[i]) forSegment:i];
    mw.modeToggle.toolTip =
        T(@"Mode: in On the Air the hunt's, the same as the Spots panel's and the Operating and Activation views' Mode; in Log History "
          @"its own");
    mw.modeToggle.identifier = @"map.mode";
    ADIFOnAction(mw.modeToggle, ^{ modeChosen(); });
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
    // Offline and Night: the settings' switches, as in Settings → General, the ADIF Lint menu and the other views' toolbars; lit
    // while on (followModeAndSwitches, whoever turned them).
    auto switchButton = [&](NSString *title, NSString *symbol, NSString *ident, NSString *tip) {
        NSButton *b = [NSButton buttonWithTitle:T(title) target:nil action:nil];
        [b setButtonType:NSButtonTypePushOnPushOff];
        toolbarIcon(b, symbol);
        b.toolTip = T(tip);
        b.identifier = ident;
        return b;
    };
    mw.offlineButton = switchButton(N(@"Offline"), @"wifi.slash", @"map.offline",
                                    N(@"Offline Mode: nothing fetched or sent, for when there is no signal (on while lit)"));
    ADIFOnAction(mw.offlineButton, ^{ ADIFSetOffline(mw.offlineButton.state == NSControlStateValueOn); });
    mw.nightButton = switchButton(N(@"Night"), @"moon.stars", @"map.night", N(@"Night Mode: red, for your night vision (on while lit)"));
    ADIFOnAction(mw.nightButton, ^{ ADIFSetNightMode(mw.nightButton.state == NSControlStateValueOn); });
    followModeAndSwitches();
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
    mw.findField.placeholderString = T(@"Find a call, grid, entity, park or satellite");
    mw.findField.toolTip = T(@"Find on the map: a call (your QSOs with it, or its spot), a grid square, a DXCC entity you worked, a satellite, a POTA park "
                             @"(by reference or name). Return chooses it; more than one, a menu of them");
    mw.findField.identifier = @"map.find";
    mw.findField.toolTip = [mw.findField.toolTip stringByAppendingString:@"  (\u2318F, \u2325\u2318F)"];  // in the Map; from anywhere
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
    mw.satellitePopup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    mw.satellitePopup.toolTip = T(@"Which satellites: On the Air, those the map shows (choosing some shows the Satellites layer); in Log History, your QSOs "
                                  @"by satellite, as SAT_NAME has it");
    mw.satellitePopup.identifier = @"map.filter.satellite";
    ADIFOnAction(mw.satellitePopup, ^{ satelliteFilterChosen(); });
    mw.satelliteStatePopup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    mw.satelliteStatePopup.toolTip = T(@"The satellites by status, from what operators reported to AMSAT in the last 3 days, else from the lists of "
                                       @"SatNOGS DB and CelesTrak. Working satellites leaves out those not active");
    mw.satelliteStatePopup.identifier = @"map.filter.satellitestate";
    mw.satelliteStatePopup.accessibilityLabel = T(@"Status");
    ADIFOnAction(mw.satelliteStatePopup, ^{ satelliteStateChosen(); });
    fillSatellitePopup();
    mw.chips = [[NSStackView alloc] initWithFrame:NSZeroRect];
    mw.chips.spacing = 4;
    mw.chips.identifier = @"map.chips";
    for (NSControl *c in @[ mw.band, mw.mode, mw.dates, mw.confirmed, mw.spotAgeBar, mw.spotSourceBar, mw.continentPopup, mw.satellitePopup, mw.satelliteStatePopup, mw.moreFilters,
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
    // The filters, then their tags and Clear. The workflows and the panes' buttons are the toolbar's (MapToolbar.mm);
    // Save View, Copy Map and Focus Map are in its More.
    for (NSView *v in @[ cluster(@[ mw.band, mw.mode, mw.dates, mw.confirmed, mw.spotAgeBar, mw.spotSourceBar, mw.continentPopup,
                                    mw.satellitePopup, mw.satelliteStatePopup, mw.moreFilters ]),
                         cluster(@[ mw.chips, mw.clearFilters ]) ])
        [toolbar addSubview:v];
    return MapHeader{nil, toolbar};
}

#pragma mark - Placing the header

// `v`'s trailing edge at `root`'s, giving way to the frame's row's cap (capRow, MapToolbar.mm) and to the window's size: below the
// priority at which a window keeps its size (AppKit: lower priorities "must be fulfilled using the current window size"). Above it, the
// cap held the Map, alone in a window (no split view to take the rest), and so the window, at the width the frame last showed.
static NSLayoutConstraint *trailingUnlessCapped(NSView *v, NSView *root) {
    NSLayoutConstraint *c = [v.trailingAnchor constraintEqualToAnchor:root.trailingAnchor];
    c.priority = NSLayoutPriorityWindowSizeStayPut - 1;
    return c;
}

NSLayoutYAxisAnchor *placeHeader(NSView *root, const MapHeader &h) {
    // The frame's row (empty, no height, in the Map's own window, whose toolbar has its controls), then the filter bar, a rule under.
    NSBox *underToolbar = [[NSBox alloc] initWithFrame:NSZeroRect];
    underToolbar.boxType = NSBoxSeparator;
    NSView *filters = filterSlot(h.toolbar);  // shown while the filter bar is on (Show Filter Bar, the frame row's Filters)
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
