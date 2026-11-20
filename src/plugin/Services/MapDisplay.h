// Map Display, how the Map looks: what Settings' Map Display page, which sets it, and the Map, which draws it, share (decision 8).
#pragma once

#import <Foundation/Foundation.h>

#include <string>
#include <vector>

// Posted when the Map's look changed, both ways. By Settings' Map Display page (its object the page) after one of its controls
// wrote its setting, with ADIFMapDisplayChangeKey: the Map draws it. By the Map (its object the Map's view) after it showed the
// look's settings again (fillStyle), with no change: the page follows. The page never writes on a post, and the Map draws only
// a post that says what changed, so nothing comes back.
extern NSString *const ADIFMapDisplayChangedNotification;
extern NSString *const ADIFMapDisplayChangeKey;  // the page's posts: an NSNumber of mapdisplay::Change

namespace mapdisplay {

// What the page changed, which says what the Map does, as the control did beside it: a switch draws the Map again; a popup and
// Reset to Defaults redraw the Other programs' swatches too, a popup after the look's settings and Reset before them.
enum Change { kSwitch, kPopup, kReset };

extern NSArray<NSString *> *const kPaletteTitles;  // the palettes, in mapPalette's order (English, N())

// Saved choices, in ADIFLint.ini: an on-or-off one ("1" or "0", empty the fallback), a number clamped to 0...max, an on-or-off one
// saved, a list.
bool flag(const char *key, bool fallback);
int number(const char *key, int fallback, int max);
void saveFlag(const char *key, bool on);
std::vector<std::string> splitSetting(const char *key, char sep);
int spottersFallback();  // the Spotters choice (mapSpotterStyle) when it was never made

}  // namespace mapdisplay
