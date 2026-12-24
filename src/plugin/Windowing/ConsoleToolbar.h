// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The one window's toolbars, one for each view, the view switcher first in each. The Operating view's has the layout menu after it
// (Layout Options' own menu, titled by the layout in force), the operating styles (the Map's item, console::stylesItem), then a
// button for each panel the panel table gives one (its toolbar flag), lit while that panel shows; the others have the switcher alone.
// Hosting:       the console's window (Console.mm), unified with its title bar; not customisable, and nothing of them is stored.
// Identifiers:   views.toolbar.<view id>; the Operating view's console.toolbar, its items console.toolbar.layout, .styles and .panels,
//                the panels' buttons console.toolbar.<panel id>, their items in the overflow menu console.toolbar.panels.<panel id> (none
//                stored).
// Notifications: follows ADIFPanelShownNotification (Windowing/Panels.h).
// See:           docs/WINDOWING_ARCHITECTURE.md, 7 "Toolbars and menus (HIG)"; HIG, Toolbars.
#pragma once

#import <Cocoa/Cocoa.h>

namespace adif::layout {
enum class View;
}

/// The window's toolbars and their delegate, made once with the window, which keeps it (a toolbar's delegate is weak). Main thread
/// only.
@interface ADIFConsoleToolbar : NSObject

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
