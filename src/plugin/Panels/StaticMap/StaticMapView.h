// The Static Map's content: the view its window, or its frame of the Operating Console, shows.
#pragma once

#import <Cocoa/Cocoa.h>

// The contact (New QSO's) and your station on a small map, the way between them, and (Spot Info,
// on at first) a card of its spot when it is spotted, in a corner clear of both. The contact where
// currentqso::place() puts it, as on the Interactive Map (roughly, its country); your station
// at MY_LAT and MY_LON, else MY_GRIDSQUARE (a station profile's, a park's), else Your Station's grid.
// The map shows both.
@interface ADIFStaticMapView : NSView
@end
