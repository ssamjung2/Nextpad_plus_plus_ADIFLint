// The Map's window, made once: its header and toolbar, the sidebar, the list, the selected panel, the map and the footer.
#import "Panels/Map/MapInternal.h"
#import "Panels/Map/Map.h"
#import "UI/Cards.h"
#import "UI/Night.h"
#import "Services/ParkOutlines.h"
#import "Foundation/L10n.h"
#import "Panels/Map/MapView.h"
#import "Foundation/Network.h"
#import "Foundation/PluginHost.h"
#import "Services/Solar.h"
#import "Windowing/Panels.h"
#import "Services/Spots.h"
#import "Foundation/Strings.h"
#import "Windowing/WindowHost.h"
#import "UI/Controls.h"
#import "UI/WrapRow.h"
#import "Foundation/Observe.h"
#import "Foundation/Timers.h"
#import "Foundation/SettingChanged.h"
#include "adif_layout.h"
#include "adif_styles.h"

#include <algorithm>
#include <cmath>
#include <optional>
#include <set>

using namespace adifhost;

using namespace mapview;

namespace map {

void cmdMap() {
    if (!mw.window) {
        mw.window = windowing::makeHost(adif::layout::kMap, windowing::HostKind::Window, NSMakeRect(0, 0, 1460, 900),
                                        NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable |
                                            NSWindowStyleMaskMiniaturizable,
                                        T(@"Interactive Map"), @"map.window" /* its title names the log */, NO);
        mw.window.collectionBehavior |= NSWindowCollectionBehaviorFullScreenPrimary;
        mw.window.contentMinSize = NSMakeSize(1100, 700);
        // In this window or a console frame (PanelHost.h): a view of its own, which the window has while it shows.
        NSView *root = [[NSView alloc] initWithFrame:mw.window.contentView.frame];
        mw.host = windowing::hostContent(mw.window, root);
        mw.zoomLabel = ADIFLabel(@"1.0×");
        [mw.zoomLabel.widthAnchor constraintEqualToConstant:42].active = YES;  // up to "16384×" (Map Detail)
        NSButton *out = smallButton(@"−", @"Zoom out (−)", ^{ [mw.view zoomBy:1 / 1.5]; });
        NSButton *in = smallButton(@"+", @"Zoom in (+, or double-click the map)", ^{ [mw.view zoomBy:1.5]; });
        NSButton *fit = smallButton(@"Fit Log", @"Zoom to the log's QSOs (in Live, to the spots shown)", ^{
            if (live()) [mw.view fitSpots];
            else [mw.view fitLog];
        });
        NSButton *home = smallButton(@"Home", @"Your station in the middle of the map, at the zoom it has (Settings, Your Station's grid); or "
                                              @"the Home view you set (right-click: Set Home View)",
                                     ^{ goHomeView(); });
        home.identifier = @"map.home";
        mw.homeMenu = [[NSMenu alloc] init];  // filled by the list's menu delegate, made below
        home.menu = mw.homeMenu;
        NSButton *world = smallButton(@"World", @"The whole world (0)", ^{ [mw.view showWorld]; });
        makeList();
        mw.homeMenu.delegate = mw.listRows;  // the list's delegate fills it as it opens
        mw.view = [[ADIFMapView alloc] initWithFrame:NSZeroRect];
        mw.view.onHover = ^(const ADIFMapHit &h) {  // what's under the pointer, in the footer; else how to use the map
            std::string d = describe(h);
            showHover(d.empty() ? idleStatus() : d);
        };
        mw.view.onSelect = ^(const ADIFMapHit &h) { selected(h); };
        mw.window.keyEquivalent = ^BOOL(NSEvent *e) { return mapShortcut(e); };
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

        // ── The window: a header (History or Live, the log, Map Display and Export, the panes'
        // buttons); the sidebar (Quick Views, Spots, Layers, Map, Filters); the map over its list;
        // the panel of what was chosen; a footer for what is under the pointer ──
        MapHeader header = makeHeader();
        // What the map shows (in the status bar, under the map): History's QSOs and their dates; Live's
        // stations, a dot of the feeds' health, and a click for Sources and Filters.
        mw.scopeLabel = [NSTextField labelWithString:@""];
        mw.scopeLabel.font = theme::small(NSFontWeightMedium);
        mw.scopeLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        mw.scopeLabel.identifier = @"map.scope";
        ADIFOnClick(mw.scopeLabel, ^{
            if (live()) showSpotsPopover();
        });

        CGFloat leastSidebar = 0;
        makeSidebar(&leastSidebar);

        makeSelectedPanel();

        // The zoom buttons on the map, as on other maps: in, the zoom, out; then the log and the world.
        auto mapButton = [&](NSButton *b, NSString *symbol, NSString *spoken) {
            iconOnly(b, symbol);
            b.bordered = NO;
            b.accessibilityLabel = T(spoken);
            [b.widthAnchor constraintEqualToConstant:30].active = YES;
            [b.heightAnchor constraintEqualToConstant:22].active = YES;
        };
        mapButton(in, @"plus", N(@"Zoom In"));
        mapButton(out, @"minus", N(@"Zoom Out"));
        mapButton(fit, @"viewfinder", N(@"Fit Log"));
        mapButton(world, @"globe", N(@"World"));
        mapButton(home, @"house", N(@"Home"));
        mw.zoomLabel.font = theme::digits(10, NSFontWeightMedium);
        mw.zoomLabel.alignment = NSTextAlignmentCenter;
        mw.zoomLabel.textColor = theme::faint();
        NSBox *navRule = [[NSBox alloc] initWithFrame:NSZeroRect];
        navRule.boxType = NSBoxSeparator;
        [navRule.widthAnchor constraintEqualToConstant:24].active = YES;
        NSStackView *navStack = controlRows(@[ in, mw.zoomLabel, out, navRule, home, fit, world ], 6);  // the buttons' frames reach 3 points past their faces
        navStack.alignment = NSLayoutAttributeCenterX;
        mw.nav = [[ADIFMapPanel alloc] initWithFrame:NSZeroRect];
        mw.nav.identifier = @"map.nav";
        navStack.translatesAutoresizingMaskIntoConstraints = NO;
        [mw.nav addSubview:navStack];
        NSView *mapHost = [[NSView alloc] initWithFrame:NSZeroRect];  // the map, the zoom buttons on it
        mapHost.identifier = @"map.host";
        for (NSView *v in @[ mw.view, mw.nav ]) {
            v.translatesAutoresizingMaskIntoConstraints = NO;
            [mapHost addSubview:v];
        }
        [NSLayoutConstraint activateConstraints:@[
            [navStack.topAnchor constraintEqualToAnchor:mw.nav.topAnchor constant:5],
            [navStack.bottomAnchor constraintEqualToAnchor:mw.nav.bottomAnchor constant:-5],
            [navStack.leadingAnchor constraintEqualToAnchor:mw.nav.leadingAnchor constant:4],
            [navStack.trailingAnchor constraintEqualToAnchor:mw.nav.trailingAnchor constant:-4],
            [mw.view.topAnchor constraintEqualToAnchor:mapHost.topAnchor],
            [mw.view.bottomAnchor constraintEqualToAnchor:mapHost.bottomAnchor],
            [mw.view.leadingAnchor constraintEqualToAnchor:mapHost.leadingAnchor],
            [mw.view.trailingAnchor constraintEqualToAnchor:mapHost.trailingAnchor],
            [mw.nav.topAnchor constraintEqualToAnchor:mapHost.topAnchor constant:10],
            [mw.nav.leadingAnchor constraintEqualToAnchor:mapHost.leadingAnchor constant:10],
        ]];
        mw.view.clearInsets = NSEdgeInsetsMake(0, mw.nav.fittingSize.width + 20, 0, 0);  // Fit Log and the rest keep clear of the buttons

        // The status bar: what the map shows (the feeds' health in Live), then what is under the pointer.
        mw.hover = [NSTextField labelWithString:@""];
        mw.hover.font = theme::small();
        mw.hover.textColor = theme::faint();
        mw.hover.lineBreakMode = NSLineBreakByTruncatingTail;
        [mw.hover setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
        mw.hover.identifier = @"map.hover";
        NSStackView *footer = controlLine(@[ mw.scopeLabel, mw.hover ]);
        footer.spacing = 18;
        footer.edgeInsets = NSEdgeInsetsMake(4, 12, 5, 12);
        footer.identifier = @"map.footer";
        showHover(idleStatus());

        // The panes: the sidebar | the map over its list | the selected panel; dividers to drag.
        mw.splitKeeper = [[ADIFSplitKeeper alloc] init];
        mw.splitKeeper.leastSidebar = leastSidebar;
        auto split = [](NSString *ident, BOOL vertical, NSArray<NSView *> *views) {
            NSSplitView *sv = [[NSSplitView alloc] initWithFrame:NSMakeRect(0, 0, 1200, 700)];
            sv.identifier = ident;
            sv.vertical = vertical;
            sv.dividerStyle = NSSplitViewDividerStyleThin;
            sv.arrangesAllSubviews = YES;
            for (NSView *v in views) [sv addArrangedSubview:v];
            sv.delegate = mw.splitKeeper;
            return sv;
        };
        mw.middleSplit = split(@"map.middle.split", NO, @[ mapHost, mw.listPanel ]);
        [mw.middleSplit setHoldingPriority:NSLayoutPriorityDefaultLow - 10 forSubviewAtIndex:0];  // the map takes a window's growth
        [mw.middleSplit setHoldingPriority:NSLayoutPriorityDefaultLow + 10 forSubviewAtIndex:1];
        mw.bodySplit = split(@"map.body.split", YES, @[ mw.sidebar, mw.middleSplit, mw.selectedPanel ]);
        [mw.bodySplit setHoldingPriority:NSLayoutPriorityDefaultLow + 20 forSubviewAtIndex:0];
        [mw.bodySplit setHoldingPriority:NSLayoutPriorityDefaultLow - 10 forSubviewAtIndex:1];
        [mw.bodySplit setHoldingPriority:NSLayoutPriorityDefaultLow + 20 forSubviewAtIndex:2];
        mw.splitKeeper.onMoved = ^(NSSplitView *sv) {
            fitListBars();
            if (!mw.splitsRestored) return;
            if (sv == mw.bodySplit && !mw.sidebar.hidden) settings::mapSidebarWidth.setRounded(mw.sidebar.frame.size.width);
            if (sv == mw.bodySplit && !mw.selectedPanel.hidden) settings::mapSelectedWidth.setRounded(mw.selectedPanel.frame.size.width);
            if (sv == mw.middleSplit && !mw.listPanel.hidden) settings::mapListHeight.setRounded(mw.listPanel.frame.size.height);
        };
        NSLayoutYAxisAnchor *underHeader = placeHeader(root, header);  // its rows, a rule under each
        NSBox *overFooter = [[NSBox alloc] initWithFrame:NSZeroRect];
        overFooter.boxType = NSBoxSeparator;
        for (NSView *v in @[ mw.bodySplit, overFooter, footer ]) {
            v.translatesAutoresizingMaskIntoConstraints = NO;
            [root addSubview:v];
        }
        [NSLayoutConstraint activateConstraints:@[
            [mw.bodySplit.topAnchor constraintEqualToAnchor:underHeader],
            [mw.bodySplit.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
            [mw.bodySplit.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
            [overFooter.topAnchor constraintEqualToAnchor:mw.bodySplit.bottomAnchor],
            [overFooter.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
            [overFooter.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
            [footer.topAnchor constraintEqualToAnchor:overFooter.bottomAnchor],
            [footer.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
            [footer.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
            [footer.bottomAnchor constraintEqualToAnchor:root.bottomAnchor],
            [mw.view.widthAnchor constraintGreaterThanOrEqualToConstant:420],
            [mw.view.heightAnchor constraintGreaterThanOrEqualToConstant:240],
            [mw.listPanel.heightAnchor constraintGreaterThanOrEqualToConstant:110],
            [mw.sidebar.widthAnchor constraintGreaterThanOrEqualToConstant:mw.splitKeeper.leastSidebar],
            [mw.selectedPanel.widthAnchor constraintGreaterThanOrEqualToConstant:240],
        ]];
        for (int i = 0; i < 3; ++i) showPane(i, paneWanted(i));
        mw.spotLens = live() ? lensOfView(quickView()) : 0;
        [mw.window center];
        // New spots redraw the layer; closing the window stops the feeds.
        // Outlines downloaded or removed, or shown or not (Settings → POTA): drawn again.
        void (^outlines)(NSNotification *) = ^(NSNotification *) {
            [mw.view markChanges:mapview::kChangeParks];
            fillLook();  // outline only needs outlines
            queueViewList();
        };
        ui::observe(ADIFParkOutlinesChangedNotification, nil, nil, outlines);
        settings::observe({&settings::parkOutlinesOn.spec}, nil, outlines);
        settings::observe({&settings::nightMode.spec}, nil, ^(NSNotification *) {
            applyLook();
            fillLook();
            fillPrograms();
        });
        // Settings' Map Display page changed the look (a change named as another's, settings::From): drawn at once, as its control did
        // beside the Map, a popup's (a number) and Reset's with the programs' swatches. The Map's own changes are drawn where it makes
        // them.
        ui::observe(ADIFSettingChangedNotification, nil, nil, ^(NSNotification *note) {
            if (!note.object || note.object == mw.view || !settings::changedOf(note, settings::Owner::mapDisplay)) return;
            bool reset = [note.userInfo[ADIFSettingMadeByKey] unsignedIntValue] & settings::kResets, popup = false;
            for (const settings::Spec *s : settings::changes(note)) popup |= s->type == settings::Type::number;
            applyLook();
            if (reset) fillPrograms();
            fillLook();
            if (popup && !reset) fillPrograms();  // program swatches follow the palette
        });
        mw.spotsObserver = ui::observe(ADIFSpotsChangedNotification, nil, nil, ^(NSNotification *) { refreshSpots(); });
        void (^closed)(NSNotification *) = ^(NSNotification *) {
            [mw.view putAwayGesture];
            spotfeeds::setWanted(false);
            solar::setWanted(false, false);
            [mw.beaconTimer invalidate];
            mw.beaconTimer = nil;
        };
        mw.closeObserver = ui::observe(NSWindowWillCloseNotification, mw.window, nil, closed);
        ui::observe(ADIFPanelClosedInConsoleNotification, mw.host, nil, closed);  // its frame closed by the console: as its window's closing
        mw.solarObserver = ui::observeOnMain(ADIFSolarChangedNotification, nil, nil, ^(NSNotification *) {
            fillSolarTile();
            fillBandConditions();
            if (mw.solarPopover.shown) showSolarPopover();
            [mw.view markChanges:mapview::kChangeClock];  // the aurora, its legend
        });
    }
    if (!mw.sunTimer)
        mw.sunTimer = ui::every(60, nil, ^(NSTimer *) {
            ADIFMapLook st = mw.view.look;
            if (mapShown() && (st.dayNight || st.greyLine) && st.sunTime == 0)
                [mw.view markChanges:mapview::kChangeClock];  // the sun's place: the sky's layer and the legend's time
            // Spots age: their filter, fading and labels follow.
            if (mapShown() && st[kLayerSpots].show) refreshSpots();
            else if (mapShown()) showSituation();  // the sun moves on
        });
    refresh();
    [mw.host show];
    if (!mw.splitsRestored) {  // the dividers where they were left: the sidebar's and the selected panel's widths, the list's height
        [mw.window layoutIfNeeded];  // its own window's: in the console none of its content, which the console lays out after
        for (int i = 0; i < 3; ++i)
            if (paneWanted(i)) restorePane(i);
        mw.splitsRestored = true;
    }
    makeFirstResponder(mw.view);
    refreshSpots();  // the feeds start once the window shows
    updatePropagation();
}

}  // namespace map
