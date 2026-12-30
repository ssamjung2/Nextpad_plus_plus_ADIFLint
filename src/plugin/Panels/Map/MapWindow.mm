// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Map's window, made once from its parts and shown (cmdMap, Map.h): the window and its root view, given to its host; the map
// view and its callbacks to the other parts; the frame (the header's rows, the panes, a rule, the footer); the observers that live
// with the window, and the sun's timer; the first show. The parts are made in their own files (MapInternal.h): the list first, as
// its menu delegate fills the menus the others make, and the map view before the header, whose bell reads its look. Its parts:
// cmdMap (Map.h); makeWindow, makeMapView, placeParts, fitLeastSize, observeWindow, file-private.
//
// Hosting:      its own window (windowing::makeHost) or a frame in the one window, through its host (mw.host).
// Identifiers:  map.window; each part's in its own file.
// See:          docs/design/WINDOWING_ARCHITECTURE.md, 10.1 and 10.2.

#import "Panels/Map/MapInternal.h"
#import "Panels/Map/Map.h"
#import "Panels/Map/MapView.h"
#import "Foundation/L10n.h"
#import "Foundation/Network.h"
#import "Foundation/Observe.h"
#import "Foundation/SettingChanged.h"
#import "Foundation/Timers.h"
#import "Services/ParkOutlines.h"
#import "Services/Solar.h"
#import "Services/Spots.h"
#import "Windowing/Panels.h"
#import "Windowing/WindowHost.h"
#include "adif_layout.h"

#include <algorithm>
#include <set>

using namespace adifhost;

using namespace mapview;

namespace map {

namespace {

NSTimer *sunTimer = nil;  // each minute from the first show: the sun, the spots' ages and Situation, while the Map shows

#pragma mark - The window

// The Map's window and its shortcuts, given to its host with a root view of its own, which the parts are placed in; the root
// returned. The window is the host's from then on (mw.host.window).
NSView *makeWindow() {
    NSWindow<ADIFWindowHost> *window =
        windowing::makeHost(adif::layout::kMap, windowing::HostKind::Window, NSMakeRect(0, 0, 1460, 900),
                            NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable |
                                NSWindowStyleMaskMiniaturizable,
                            T(@"Interactive Map"), @"map.window" /* its subtitle names the log */, NO);
    window.collectionBehavior |= NSWindowCollectionBehaviorFullScreenPrimary;
    window.toolbarStyle = NSWindowToolbarStyleUnified;  // the toolbar beside the title (11.0); its items MapToolbar.mm's
    // In this window or a console frame (PanelHost.h): a view of its own, which the window has while it shows.
    NSView *root = makeRootView(window.contentView.frame);
    mw.host = windowing::hostContent(window, root);
    window.keyEquivalent = ^BOOL(NSEvent *e) { return mapShortcut(e); };
    return root;
}

#pragma mark - The map view

// The map view, with its callbacks to the other parts: what's under the pointer to the footer, a choice to the selected panel, a
// step or Return to the list, the legend's clicks, the view changed or settled to the zoom and the list.
void makeMapView() {
    mw.view = [[ADIFMapView alloc] initWithFrame:NSZeroRect];
    mw.view.onHover = ^(const ADIFMapHit &h) {  // what's under the pointer, in the footer; else how to use the map
        std::string d = describe(h);
        showHover(d.empty() ? idleStatus() : d);
    };
    mw.view.onSelect = ^(const ADIFMapHit &h) { selected(h); };
    mw.view.menuAt = ^NSMenu *(const ADIFMapHit &h) { return displayMenu(h); };
    mw.view.onStep = ^(int by) { stepList(by); };
    mw.view.onReturn = ^{  // a spot: New QSO; one QSO: its record
        ADIFMapHit h = mw.view.selectedHit;
        if (h.kind == ADIFMapHit::Spot) useSelectedSpot();
        else if (mw.listed.size() == 1) goToQso(mw.listed[0]);
    };
    ui::observeOnMain(NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification, nil, nil,
                      ^(NSNotification *) {  // Increase contrast: the faint text again
                          labelsFollow();
                          refresh();
                      },
                      NSWorkspace.sharedWorkspace.notificationCenter);
    // A legend entry clicked: another program's references (as Other programs' menu), or a kind
    // or band of spots, off or on.
    mw.view.onLegendToggle = ^(const std::string &id) {
        if (id == "satellite.elements") return toggleSatelliteElements();
        if (id.rfind("program.", 0) == 0) {
            std::set<std::string> h = hiddenPrograms();
            if (!h.erase(id.substr(8))) h.insert(id.substr(8));
            saveHidden(h);
            applyLook();
            fillPrograms();
            return;
        }
        std::vector<std::string> off = settings::mapLegendHidden.items();
        auto at = std::find(off.begin(), off.end(), id);
        if (at != off.end()) off.erase(at);
        else off.push_back(id);
        std::string v;
        for (const std::string &o : off) v += (v.empty() ? "" : ",") + o;
        settings::mapLegendHidden.set(v);
        applyLook();
        refreshSpots();
    };
    mw.view.onLegendPlaced = ^(int position) {
        settings::mapLegend.set(position);
        applyLook();
        fillLook();
    };
    mw.view.onViewChanged = ^{
        updateZoomLabel();
        queueViewList();
    };
    mw.view.onViewSettled = ^{  // a gesture ended: the list it waited for
        if (!mw.listAfterGesture) return;
        mw.listAfterGesture = false;
        queueViewList();
    };
}

#pragma mark - The frame

// The parts in the root view, top to bottom: the header's rows (a rule under each), the panes, a rule, the footer. The panes keep
// their least sizes themselves (their items').
void placeParts(NSView *root, const MapHeader &header, NSView *body, NSView *footer) {
    NSLayoutYAxisAnchor *underHeader = placeHeader(root, header);
    NSBox *overFooter = [[NSBox alloc] initWithFrame:NSZeroRect];
    overFooter.boxType = NSBoxSeparator;
    // The footer keeps its height (a stack view's edges hug at DefaultLow unless told: NSStackView, macOS 10.9), above a divider's
    // drag: a divider dragged past a pane's least stops there rather than taking from the footer.
    if ([footer isKindOfClass:NSStackView.class])
        [(NSStackView *)footer setHuggingPriority:NSLayoutPriorityDefaultHigh forOrientation:NSLayoutConstraintOrientationVertical];
    for (NSView *v in @[ body, overFooter, footer ]) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [root addSubview:v];
    }
    [NSLayoutConstraint activateConstraints:@[
        [body.topAnchor constraintEqualToAnchor:underHeader],
        [body.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [body.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        [overFooter.topAnchor constraintEqualToAnchor:body.bottomAnchor],
        [overFooter.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [overFooter.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        [footer.topAnchor constraintEqualToAnchor:overFooter.bottomAnchor],
        [footer.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [footer.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        [footer.bottomAnchor constraintEqualToAnchor:root.bottomAnchor],
    ]];
}

// Its own window's least size: as narrow as the panes need with each shown (panesLeastSize), so a window made smaller never squeezes
// a pane below its least, and as short as the header's rows, the panes and the footer need at that width (the filter bar wraps
// when narrow: asked of the layout, before the window first shows). The toolbar's items that have no room go into its overflow
// menu (AppKit's). Whatever needs more width than the panes (the filter bar's widest group, which doesn't wrap within) holds the
// window wider through its constraints. In a console frame the Map's root is as wide as the panes at their sizes (MapToolbar.mm),
// the frame scrolling.
void fitLeastSize(NSView *root) {
    NSWindow *window = mw.host.window;
    NSRect was = window.frame;
    NSSize panes = panesLeastSize();
    window.contentMinSize = NSMakeSize(1, 1);
    // At the least width and the height it has (the window grows if the content needs more): no taller, so that the list and the
    // panes lay out no more than the window will show.
    [window setContentSize:NSMakeSize(panes.width, NSHeight([window contentRectForFrameRect:was]))];
    [root layoutSubtreeIfNeeded];
    [window setContentSize:NSMakeSize(NSWidth(root.bounds), 1)];
    [root layoutSubtreeIfNeeded];
    CGFloat high = NSHeight(root.bounds);
    [window setFrame:was display:NO];
    [root layoutSubtreeIfNeeded];
    window.contentMinSize = NSMakeSize(ceil(panes.width), ceil(high));
}

#pragma mark - What the window follows

// The observers made with the window, for the plugin's life (no owner, Observe.h): park outlines, Night Mode, Map Display's
// settings, new spots, the window's closing (or its frame's in the console), space weather.
void observeWindow() {
    // New spots redraw the layer; closing the window stops the feeds.
    // Outlines downloaded or removed, or shown or not (Settings → Reference Data → Park outlines): drawn again.
    void (^outlines)(NSNotification *) = ^(NSNotification *) {
        [mw.view markChanges:mapview::kChangeParks];
        fillLook();  // outline only needs outlines
        queueViewList();
    };
    ui::observe(ADIFParkOutlinesChangedNotification, nil, nil, outlines);
    settings::observe({&settings::parkOutlinesOn.spec}, nil, outlines);
    settings::observe({&settings::offline.spec}, nil, ^(NSNotification *) { offlineChanged(); });
    settings::observe({&settings::nightMode.spec}, nil, ^(NSNotification *) {
        followModeAndSwitches();
        applyLook();
        fillLook();
        fillPrograms();
    });
    // Settings' Map Display page changed the look (a change named as another's, settings::From): drawn at once; after a popup's
    // change (a number) or Reset's, the programs' swatches too. The Map's own changes are drawn where it makes them.
    ui::observe(ADIFSettingChangedNotification, nil, nil, ^(NSNotification *note) {
        if (!note.object || note.object == mw.view || !settings::changedOf(note, settings::Owner::mapDisplay)) return;
        bool reset = [note.userInfo[ADIFSettingMadeByKey] unsignedIntValue] & settings::kResets, popup = false;
        for (const settings::Spec *s : settings::changes(note)) popup |= s->type == settings::Type::number;
        applyLook();
        if (reset) fillPrograms();
        fillLook();
        if (popup && !reset) fillPrograms();  // program swatches follow the palette
    });
    ui::observe(ADIFSpotsChangedNotification, nil, nil, ^(NSNotification *) { refreshSpots(); });
    ui::observe(ADIFHuntChangedNotification, nil, nil, ^(NSNotification *) { huntChanged(); });  // the Spots panel's ticks and band
    observeInHand();
    observeSatellites();
    void (^closed)(NSNotification *) = ^(NSNotification *) {
        [mw.view putAwayGesture];
        [mw.view letGoOfPictures];  // drawn again as it next shows (cmdMap)
        spotfeeds::setWanted(false);
        solar::setWanted(false, false);
        stopSatellites();
        [mw.beaconTimer invalidate];
        mw.beaconTimer = nil;
    };
    ui::observe(ADIFPanelClosedNotification, mw.host, nil, closed);  // its window closed, or its frame by the console
    ui::observeOnMain(ADIFSolarChangedNotification, nil, nil, ^(NSNotification *) {
        fillSolarTile();
        fillBandConditions();
        if (mw.solarPopover.shown) showSolarPopover();
        [mw.view markChanges:mapview::kChangeClock];  // the aurora, its legend
    });
}

}  // namespace

#pragma mark - Made and shown

void cmdMap() {
    if (!mw.host) {  // not made yet
        NSView *root = makeWindow();
        NSView *list = makeList();
        makeMapView();
        MapHeader header = makeHeader();
        header.bar = makeFrameBar(root);
        CGFloat leastSidebar = 0;
        NSView *sidebar = makeSidebar(&leastSidebar);
        NSView *selected = makeSelectedPanel();
        NSView *mapHost = makeFloatingControls();  // the map, its floating controls on it
        NSView *footer = makeFooter();
        NSView *body = makePanes(sidebar, mapHost, list, selected, leastSidebar);
        placeParts(root, header, body, footer);
        placeToolbar();  // its own window's toolbar, or the frame's row
        fitLeastSize(root);  // every pane shown, as made
        for (int i = 0; i < 3; ++i) showPane(i, paneWanted(i));  // at once: the panes aren't restored yet
        observeWindow();
        if (ADIFOffline() && onAir()) offlineChanged();  // made in Offline Mode: Log History, as turning it on takes it there
    }
    if (!sunTimer)
        sunTimer = ui::every(60, nil, ^(NSTimer *) {
            ADIFMapLook st = mw.view.look;
            if (mapShown() && (st.dayNight || st.greyLine) && st.sunTime == 0)
                [mw.view markChanges:mapview::kChangeClock];  // the sun's place: the sky's layer and the legend's time
            // Spots age: their filter, fading and labels follow.
            if (mapShown() && st[kLayerSpots].show) refreshSpots();
            else if (mapShown()) showSituation();  // the sun moves on
        });
    refresh();
    [mw.view drawPicturesAgain];  // after its closing let them go
    [mw.host show];
    if (!mw.splitsRestored) {  // the dividers where they were left: the sidebar's and the selected panel's widths, the list's height
        [mw.host.window layoutIfNeeded];  // its own window's: in the console none of its content, which the console lays out after
        if (paneWanted(0) || paneWanted(2)) restorePane(0);  // the body's two dividers, the sidebar's and the selected panel's, at once
        if (paneWanted(1)) restorePane(1);
        mw.splitsRestored = true;
    }
    makeFirstResponder(mw.view);
    refreshSpots();  // the feeds start once the window shows
    showInHand();    // the contact New QSO has already
    bringInHandIn();
    updatePropagation();
    updateSatellites();
}

}  // namespace map
