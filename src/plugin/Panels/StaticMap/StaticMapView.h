// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Static Map's content: the view its window, or its console frame, shows.
//
// Hosting:      the content of the Static Map's host (StaticMap.mm).
// Settings:     contactMapSpotInfo, Spot Info's button (stored key: never renamed); its menu's, StaticMapInternal.h's.
// Identifiers:  contactmap.spotinfo (the Spot Info button); its menu's items staticmap.size.…, staticmap.show.…, staticmap.colour.<what>.…,
//               staticmap.overlay.…, staticmap.region.… and staticmap.copy.
// See:          docs/reference/panels.md, "The Static Map".
#pragma once

#import <Cocoa/Cocoa.h>

/// The contact (New QSO's) and your station on a small map, the way between them, and (Spot Info, on at first) a card of its spot
/// when it is spotted, in a corner clear of both. The contact is where currentqso::place() puts it, as on the Interactive Map
/// (roughly: its country); your station at MY_LAT and MY_LON, else MY_GRIDSQUARE (a station profile's, a park's), else Your
/// Station's grid, else the Map's home (the log's most used MY_GRIDSQUARE). The map shows both. Drawn again when New QSO's fields
/// or the spots change; VoiceOver reads it as one image, its caption and its card.
/// Its menu (a right-click, and the frame's ⋯): Size, Show (and the colours of its dots), Overlays, Region (Choose Region… drags a box), Copy Map.
@interface ADIFStaticMapView : NSView
/// The menu's items added to `menu`: Size and Show under their headings, or as submenus when `compact` (the frame's ⋯ menu).
- (void)addOptionsTo:(NSMenu *)menu compact:(BOOL)compact;
/// The longitudes (x) and latitudes (y) the map last drawn shows, in degrees.
- (NSRect)degreesShown;
@end
