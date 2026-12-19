// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Map Display, how the Map looks: what Settings' Map Display page, which sets it, and the Map, which draws it, share.
//
// The two ways, each the other's: the page writes a setting as its own (settings::From, Foundation/SettingChanged.h), and the
// Map draws it from ADIFSettingChangedNotification: a switch draws the Map again, a popup and Reset to Defaults redraw the Other
// programs' swatches too, a popup after the look's settings and Reset before them. The Map tells the page what it shows with
// ADIFMapLookShownNotification. The page never writes on a post, and the Map draws only what another wrote, so nothing comes back.
//
// Settings:      the Map Display page's keys (Owner::mapDisplay in adif_settings.h); mapSpotters only read.
// Notifications: ADIFMapLookShownNotification.
#pragma once

#import <Foundation/Foundation.h>

#include <string>
#include <vector>

/// Posted by the Map once it has shown its look's settings again (fillLook: after its data and its home, a layer, the look or
/// Night Mode changed), its object the Map's view. Settings' Map Display page follows it: what it enables depends on the Map's
/// layers and home.
extern NSString *const ADIFMapLookShownNotification;

namespace mapdisplay {

/// The palettes' titles, in mapPalette's order (English, marked for translation with N()).
extern NSArray<NSString *> *const kPaletteTitles;

/// The Spotters choice (mapSpotterStyle) when it was never made: what mapSpotters, the key of versions before "Faint grey" was a
/// choice, says; markers when neither was set.
int spottersFallback();

}  // namespace mapdisplay
