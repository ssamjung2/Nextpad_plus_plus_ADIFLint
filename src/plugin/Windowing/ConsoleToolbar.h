// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The one window's toolbars, the view switcher first: the Operating view's, the layout menu and the mode toggle (New QSO's and the
// hunt's; All, the hunt's only); the Activation view's, the mode toggle, Spot Myself and Park-to-Park. Both: a running contest's menu,
// Offline and Night, the panels' buttons lit while each shows (the Operating view's without the Static Map). Others: the switcher.
// Hosting:       the console's window (Console.mm), unified with its title bar; not customisable, and nothing of them is stored.
// Identifiers:   views.toolbar.<view id> (the Operating view's console.toolbar), with console.toolbar.layout, .contest, .panels,
//                .<panel id>, and .panels.<panel id> in the overflow menu, .mode (.mode.cw, …), .switches (.offline, .night);
//                activation.toolbar.mode (.cw, .phone, .data, .all), .spotmyself, .p2p (.p2p.button), .switches (.offline, .night).
// Notifications: follows ADIFPanelShownNotification, ADIFCurrentQsoChangedNotification, ADIFHuntChangedNotification and the offline,
//                nightMode and contest settings.
// See:           docs/design/WINDOWING_ARCHITECTURE.md, 7 "Toolbars and menus (HIG)"; HIG, Toolbars.
#pragma once

#import <Cocoa/Cocoa.h>

namespace adif::layout {
enum class View;
}

/// The panels' buttons under a press in the window (ADIFConsoleWindow's sendEvent:): whose they are, their click, their menu, and their drag.
@protocol ADIFPanelButtons
/// The panel whose button `event` (a press in the window) is on, and the control it is in; nil for none.
- (NSString *)panelAt:(NSEvent *)event control:(NSView *__autoreleasing *)control;
/// A panel button clicked: its panel shown or hidden in the view (panels::toggleInView), and every button lit as its panel is.
- (void)press:(NSString *)panel;
/// A panel button's right-click: Show or Hide, and Place ▸ (console::placeMenu).
- (NSMenu *)menuForPanel:(NSString *)panel;
/// A panel button dragged from `control`, `event` the drag that began it: the panel carried to a frame (ADIFPanelPasteboardType).
- (void)dragPanel:(NSString *)panel from:(NSView *)control event:(NSEvent *)event;
@end

/// The window's toolbars and their delegate, made once with the window, which keeps it (a toolbar's delegate is weak). Main thread
/// only.
@interface ADIFConsoleToolbar : NSObject <ADIFPanelButtons>

/// The toolbars, each made as its view first shows. `layouts` is Layout Options' own menu, which the plugin's menu also shows:
/// the layout menu shows that menu itself, never a copy.
- (instancetype)initWithLayouts:(NSMenu *)layouts;

/// The toolbar to give the window in a view.
- (NSToolbar *)toolbarFor:(adif::layout::View)view;

/// The layout menu names the layout in force, `tip` saying what it is for.
- (void)showLayout:(NSString *)name tip:(NSString *)tip;

/// Its names and tooltips again, in the language now chosen.
- (void)retitle;

@end
