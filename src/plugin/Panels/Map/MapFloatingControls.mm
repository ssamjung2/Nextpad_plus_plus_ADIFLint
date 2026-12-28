// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Map's floating controls: the buttons over the map's top left, as on other maps (zoom in, the zoom, zoom out; Home, Fit
// Log, World), in a translucent view of their own, and the map with them on it. Its parts: ADIFFloatingControlsView,
// makeFloatingControls (interface in MapInternal.h).
//
// Hosting:      the map's area (map.host), the top of the panes' middle (MapPanes.mm).
// Identifiers:  map.nav (the controls' view), map.host, map.home (its menu: Set Home View, filled by the list's delegate).

#import "Panels/Map/MapInternal.h"
#import "Foundation/L10n.h"
#import "Panels/Map/MapView.h"
#import "UI/Controls.h"

using namespace adifhost;

using namespace mapview;

#pragma mark - The translucent view

@implementation ADIFFloatingControlsView
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        NSShadow *shadow = [[NSShadow alloc] init];
        shadow.shadowColor = [NSColor colorWithCalibratedWhite:0 alpha:0.28];
        shadow.shadowBlurRadius = 6;
        shadow.shadowOffset = NSMakeSize(0, -1);
        self.shadow = shadow;
    }
    return self;
}
- (void)drawRect:(NSRect)dirty {
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0.5, 0.5) xRadius:9 yRadius:9];
    [[NSColor.windowBackgroundColor colorWithAlphaComponent:0.8] setFill];
    [p fill];
    [NSColor.separatorColor setStroke];
    [p stroke];
}
- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    return YES;
}
- (BOOL)mouseDownCanMoveWindow {
    return NO;
}
- (void)mouseDown:(NSEvent *)event {
}
- (void)rightMouseDown:(NSEvent *)event {
}
- (void)scrollWheel:(NSEvent *)event {
}
- (void)magnifyWithEvent:(NSEvent *)event {
}
@end

#pragma mark - Made with the window

namespace map {

NSView *makeFloatingControls() {
    mw.zoomLabel = ADIFLabel(@"1.0×");
    [mw.zoomLabel.widthAnchor constraintEqualToConstant:42].active = YES;  // up to "16384×" (Map Detail)
    NSButton *out = smallButton(@"−", @"Zoom out (−)", ^{ [mw.view zoomBy:1 / 1.5]; });
    NSButton *in = smallButton(@"+", @"Zoom in (+, or double-click the map)", ^{ [mw.view zoomBy:1.5]; });
    NSButton *fit = smallButton(@"Fit Log", @"Zoom to the log's QSOs (On the Air, to the spots shown)", ^{
        if (onAir()) [mw.view fitSpots];
        else [mw.view fitLog];
    });
    NSButton *home = smallButton(@"Home", @"Your station in the middle of the map, at the zoom it has (Settings, Your Station's grid); or "
                                          @"the Home view you set (right-click: Set Home View)",
                                 ^{ goHomeView(); });
    home.identifier = @"map.home";
    mw.homeMenu = [[NSMenu alloc] init];
    mw.homeMenu.delegate = mw.listRows;  // which fills it as it opens
    home.menu = mw.homeMenu;
    NSButton *world = smallButton(@"World", @"The whole world (0)", ^{ [mw.view showWorld]; });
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
    // 6 apart: the buttons' frames reach 3 points past their faces.
    NSStackView *navStack = controlRows(@[ in, mw.zoomLabel, out, navRule, home, fit, world ], 6);
    navStack.alignment = NSLayoutAttributeCenterX;
    mw.nav = [[ADIFFloatingControlsView alloc] initWithFrame:NSZeroRect];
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
    mw.view.controlsCorner = NSMakeSize(mw.nav.fittingSize.width + 20, mw.nav.fittingSize.height + 20);
    return mapHost;
}

}  // namespace map
