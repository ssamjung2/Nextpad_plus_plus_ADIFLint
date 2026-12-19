// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The QSO Details panel: see QsoDetails.h. Its parts: its view and host, kept, and the calls QsoDetails.h declares.
#import "Panels/QsoDetails/QsoDetails.h"

#import "Foundation/Observe.h"
#import "Panels/QsoDetails/QsoDetailsView.h"
#import "Services/CurrentQso.h"
#import "Windowing/PanelHost.h"
#import "Windowing/Panels.h"
#import "Windowing/WindowHost.h"
#include "adif_layout.h"

namespace {
ADIFQsoDetailsView *gQsoDetailsView;  // its content, kept: in the console, its window has none
ADIFPanelHost *gQsoDetailsHost;       // its content a view controller, shown through its host
}  // namespace

namespace qsodetails {

void open() {
    if (!gQsoDetailsHost) {
        NSWindow<ADIFWindowHost> *window =
            windowing::makeHost(adif::layout::kQsoDetails, windowing::HostKind::Panel, NSMakeRect(0, 0, 360, 250),
                                NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable, nil, nil);
        gQsoDetailsView = [[ADIFQsoDetailsView alloc] initWithFrame:NSMakeRect(0, 0, 360, 250)];
        gQsoDetailsHost = windowing::hostContent(window, gQsoDetailsView);  // in this window or a console frame; titled by its entry
    }
    [gQsoDetailsView show:currentqso::details()];
    [gQsoDetailsHost show];
    ADIFPanelShownChanged();
}

bool shown() { return gQsoDetailsHost.shown; }

void toggle() {
    if (!shown()) return open();
    [gQsoDetailsHost hide];  // in the console, its frame closes
    ADIFPanelShownChanged();
}

}  // namespace qsodetails
