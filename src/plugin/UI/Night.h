// Night Mode (Settings → General): the Map in its Night (red) palette and every window of the
// application red on black, to keep night vision: ADIF Lint's windows and popovers, and Nextpad++'s
// own editor windows and panels (a plugin runs in Nextpad++'s process), each one opened while it is
// on too. Each window's content, and its title bar and toolbar (AppKit's views beside the content in
// the window's frame view), is drawn dark and through a red colour matrix (NSView contentFilters,
// Core Image's built-in CIColorMatrix); its own appearance is put back when Night Mode goes off. The
// menu bar is drawn by macOS, outside any app's windows: macOS's Color Filters (Color Tint, red)
// cover the whole screen. Kept in the settings as "nightMode".
// AppKit, Foundation and Core Image.
#pragma once

#import <Cocoa/Cocoa.h>

BOOL ADIFNightMode(void);
void ADIFSetNightMode(BOOL on);  // saved, every tracked window tinted or not; then a change posts ADIFSettingChangedNotification (nightMode)

// An ADIF Lint window, or popover: red now if Night Mode is on, and whenever it changes. Held
// weakly; a window or popover that goes away is forgotten.
// Through Theme.h's host and hostPopover; a panel in the Operating Console takes the console's
// tint (one filter for all its frames), not one of its own: its window then has no content.
void ADIFNightTrack(NSWindow *window);
void ADIFNightTrackPopover(NSPopover *popover);
void ADIFNightRetint(NSWindow *window);  // its content back from the console just now
void ADIFNightStart(void);                // NPPN_READY: on since the last run, every window red
