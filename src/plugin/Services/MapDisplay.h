// Map Display, how the Map looks: what Settings' Map Display page, which sets it, and the Map, which draws it, share (decision 8).
#pragma once

#import <Foundation/Foundation.h>

#include <string>
#include <vector>

// The two ways, each the other's: Settings' Map Display page writes a setting as its own (settings::From, Foundation/SettingChanged.h),
// and the Map draws it, as the control did beside it, from ADIFSettingChangedNotification: a switch draws the Map again, a popup and
// Reset to Defaults redraw the Other programs' swatches too, a popup after the look's settings and Reset before them. The Map, once
// it has shown its look's settings again (fillStyle: after its data and its home, a layer, the look or Night Mode changed), posts
// ADIFMapLookShownNotification, its object the Map's view: the page follows (what it enables depends on the Map's layers and home).
// The page never writes on a post, and the Map draws only what another wrote, so nothing comes back.
extern NSString *const ADIFMapLookShownNotification;

namespace mapdisplay {

extern NSArray<NSString *> *const kPaletteTitles;  // the palettes, in mapPalette's order (English, N())

/// The Spotters choice (mapSpotterStyle) when it was never made: as mapSpotters, before "Faint grey" was a choice, said.
int spottersFallback();

}  // namespace mapdisplay
