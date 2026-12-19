// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// POTA's park list (adif::PotaParks), for the Map's POTA layer and search, New QSO's lookups, and the parks suggested as a
// reference is typed (New QSO, Start Activation). Downloaded only when asked, into the plugin config folder
// (ADIFLint-pota-parks.csv); it is never shipped with the plugin.
//
// Notifications: ADIFPotaParksChangedNotification (Settings posts it).
// Network:       POTA's all_parks_ext.csv (pota.app), through Lookup.h's ADIFDownloadPotaParks (Foundation/Network.h's
//                services session), only from Settings → Reference Data → POTA parks (Download, Update).
#pragma once

#import <Foundation/Foundation.h>

#include "adif_parks.h"

/// The parks downloaded; empty before the first download. Read from the config folder on first use.
const adif::PotaParks &ADIFPotaParks(void);
/// The status line for Settings: "96,624 parks (92,313 active), downloaded 2026-10-14." or "Not downloaded."
NSString *ADIFPotaParksStatus(void);
/// The parks the part of a reference or name being typed could mean, nearest Your Station's grid first among equals, for
/// ADIFSuggestAsYouType: [reference, "US-0006  Yellowstone National Park (US-WY)"] each (an inactive park marked so), at
/// most 20; none before two letters or without the list.
NSArray<NSArray<NSString *> *> *ADIFParkSuggestions(NSString *part);
/// Downloads the list, checks it (64 MB at most), saves it and uses it; a download that isn't the list leaves the copy in
/// use. Completion on the main queue.
void ADIFUpdatePotaParks(void (^done)(BOOL ok, NSString *message));
/// Posted by Settings when a download of the list succeeded.
extern NSString *const ADIFPotaParksChangedNotification;
