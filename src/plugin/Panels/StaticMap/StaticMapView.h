// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Static Map's content: the view its window, or its console frame, shows.
//
// Hosting:      the content of the Static Map's host (StaticMap.mm).
// Settings:     contactMapSpotInfo, Spot Info's button (stored key: never renamed).
// Identifiers:  contactmap.spotinfo (the Spot Info button).
// See:          docs/USER_GUIDE.md, "The Static Map".
#pragma once

#import <Cocoa/Cocoa.h>

/// The contact (New QSO's) and your station on a small map, the way between them, and (Spot Info, on at first) a card of its spot
/// when it is spotted, in a corner clear of both. The contact is where currentqso::place() puts it, as on the Interactive Map
/// (roughly: its country); your station at MY_LAT and MY_LON, else MY_GRIDSQUARE (a station profile's, a park's), else Your
/// Station's grid, else the Map's home (the log's most used MY_GRIDSQUARE). The map shows both. Drawn again when New QSO's fields
/// or the spots change; VoiceOver reads it as one image, its caption and its card.
@interface ADIFStaticMapView : NSView
@end
