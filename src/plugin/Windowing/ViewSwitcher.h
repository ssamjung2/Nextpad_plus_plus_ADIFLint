// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The view switcher: World Map, Operating, Logbook and Activation as a segmented control, the first item of each toolbar the one
// window shows (ConsoleToolbar.mm). Each toolbar has a switcher of its own, and every one shows the view the window is in.
//
// Identifiers:   views.switcher, the item's and the control's; views.switcher.<view id>, its items in the overflow menu (none stored).
// Notifications: follows ADIFViewChangedNotification (Windowing/Console.h) and ADIFLanguageChangedNotification.
// Threading:     the main thread.
// See:           docs/design/WINDOWING_ARCHITECTURE.md, 7 "Toolbars and menus (HIG)"; HIG, Toolbars, Segmented controls.
#pragma once

#import <Cocoa/Cocoa.h>

/// The view switcher's item identifier in a toolbar.
extern NSToolbarItemIdentifier const ADIFViewSwitcherItem;

/// The control: a segment for each view, a click showing it (console::showView).
@interface ADIFViewSwitcher : NSSegmentedControl
/// A new switcher as a toolbar's item, the last to go into its overflow menu (where it is a menu of the views).
+ (NSToolbarItem *)newItem;
@end
