// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' Map Display page: how the Map looks, in eight groups, and Reset to Defaults.
//
// Hosting:     a page of the Settings window (Settings/PageTable.mm, key map-display), made the first time it is needed; the Map's
//              Map Display… (its More menu and the menu bar) opens it.
// Settings:    the Map's look, a declaration per choice (page::mapDisplay in adif_settings.h; stored keys: never renamed).
// Identifiers: settings.mapdisplay.<group> and settings.mapdisplay.<choice>, settings.mapdisplay.spots.note,
//              settings.mapdisplay.nightnote, settings.mapdisplay.reset.
#pragma once

#import "Settings/SettingsPage.h"

/// Settings' Map Display page (page table key map-display).
@interface ADIFMapDisplayPage : ADIFSettingsPage
/// The palette's popup (its group is always open), where Settings puts the keyboard when the Map opens the page; nil before the
/// page's view is made.
- (NSView *)firstControl;
@end
