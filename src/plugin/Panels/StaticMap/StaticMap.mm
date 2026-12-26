// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Static Map panel: see StaticMap.h. Its parts: its view and host, kept once made; open, shown and toggle; its size and its
// frame's menu.
#import "Panels/StaticMap/StaticMap.h"

#import "Panels/StaticMap/StaticMapView.h"
#import "Windowing/PanelHost.h"
#import "Windowing/Panels.h"
#import "Windowing/WindowHost.h"
#include "adif_layout.h"

namespace {
ADIFStaticMapView *gStaticMapView;  // its content, kept: in the console, its window has none
ADIFPanelHost *gStaticMapHost;      // its content a view controller, shown through its host
}  // namespace

namespace staticmap {

void open() {
    if (!gStaticMapHost) {
        NSWindow<ADIFWindowHost> *window =
            windowing::makeHost(adif::layout::kStaticMap, windowing::HostKind::Panel, NSMakeRect(0, 0, 360, 250),
                                NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable, nil, nil);
        gStaticMapView = [[ADIFStaticMapView alloc] initWithFrame:NSMakeRect(0, 0, 360, 250)];
        gStaticMapHost = windowing::hostContent(window, gStaticMapView);  // in this window or a console frame; titled by its entry
    }
    [gStaticMapView setNeedsDisplay:YES];
    [gStaticMapHost show];
    ADIFPanelShownChanged();
}

bool shown() { return gStaticMapHost.shown; }

void toggle() {
    if (!shown()) return open();
    [gStaticMapHost hide];  // in the console, its frame closes
    ADIFPanelShownChanged();
}

void growContent(CGFloat by) { [gStaticMapHost growContentBy:by]; }

void addCommands(NSMenu *menu, bool inFrame) {
    if (!gStaticMapView || !inFrame) return;
    [menu addItem:NSMenuItem.separatorItem];
    [gStaticMapView addOptionsTo:menu compact:YES];
}

}  // namespace staticmap
