// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Offline and Night as a toolbar's item: two buttons, each lit while its switch is on, whoever turned it. The Operating, Activation and
// Logbook views' toolbars each have one of their own (an item is in one toolbar only); the World Map's are the Map's (MapToolbar.mm).
//
// Identifiers:   the item's as given; its buttons' the prefix given, then offline and night.
// Notifications: follows the offline and nightMode settings and ADIFLanguageChangedNotification.
// Threading:     the main thread.
// See:           docs/design/WINDOWING_ARCHITECTURE.md, 7 "Toolbars and menus (HIG)".
#pragma once

#import <Cocoa/Cocoa.h>

/// The two switches' target, kept by its item.
@interface ADIFOfflineNight : NSObject
/// A new item of this identifier, its buttons' identifiers `prefix` and then offline or night.
+ (NSToolbarItemGroup *)newItem:(NSToolbarItemIdentifier)identifier prefix:(NSString *)prefix;
@end
