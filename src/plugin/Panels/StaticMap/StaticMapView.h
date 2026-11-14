// The Static Map's content: the view its window, or its frame of the Operating Console, shows.
#pragma once

#import <Cocoa/Cocoa.h>

// The contact (New QSO's) and your station on a small map, the way between them, and (Spot Info,
// on at first) a card of its spot when it is spotted, in a corner clear of both. The contact where
// New QSO's GRIDSQUARE or LAT and LON put it, else at the grid the lookup found, else where its spot
// places it, else in its country (roughly); your station
// at MY_LAT and MY_LON, else MY_GRIDSQUARE (a station profile's, a park's), else Your Station's grid.
// The map shows both.
@interface ADIFContactMapView : NSView
@end
