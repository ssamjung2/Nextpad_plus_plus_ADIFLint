// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Night Mode: see Night.h. Its parts: the red colour matrix, a window or popover tinted, the sweep that finds the application's
// other windows (Nextpad++'s), and the calls.
#import "UI/Night.h"

#import <CoreImage/CoreImage.h>

#import "Foundation/Observe.h"
#import "Foundation/Timers.h"
#include "Foundation/PluginHost.h"

namespace {

NSHashTable<NSWindow *> *gWindows;
NSHashTable<NSPopover *> *gPopovers;
NSHashTable<NSWindow *> *gHost;            // windows that aren't ADIF Lint's (Nextpad++'s own), found by the sweep
NSMapTable<NSWindow *, id> *gAppearance;  // such a window's own appearance before it was tinted (NSNull: none)
NSTimer *gSweep;                           // while Night Mode is on: windows opened since, tinted too

// Each colour to red at its brightness (Rec. 601 weights, a little dimmed); green and blue none.
CIFilter *redMatrix() {
    CIFilter *m = [CIFilter filterWithName:@"CIColorMatrix"];
    [m setDefaults];
    [m setValue:[CIVector vectorWithX:0.27 Y:0.53 Z:0.10 W:0] forKey:@"inputRVector"];
    [m setValue:[CIVector vectorWithX:0 Y:0 Z:0 W:0] forKey:@"inputGVector"];
    [m setValue:[CIVector vectorWithX:0 Y:0 Z:0 W:0] forKey:@"inputBVector"];
    return m;
}

// Dark, so the backgrounds stay black, and through the red matrix; or back to the system's look.
void tint(NSView *v, BOOL on) {
    if (!v) return;
    if (on) {
        v.wantsLayer = YES;
        v.layerUsesCoreImageFilters = YES;
        v.contentFilters = @[ redMatrix() ];
    } else {
        v.contentFilters = @[];
    }
}

// ADIF Lint's own windows go dark and back to the system's look; another (Nextpad++'s) gets its own look back after.
void tintWindow(NSWindow *w, BOOL on) {
    if (!gAppearance) gAppearance = [NSMapTable weakToStrongObjectsMapTable];
    bool host = [gHost containsObject:w];
    if (on && host && ![gAppearance objectForKey:w]) [gAppearance setObject:w.appearance ?: (id)NSNull.null forKey:w];
    if (on) w.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    else if (host) {
        id was = [gAppearance objectForKey:w];
        w.appearance = [was isKindOfClass:NSAppearance.class] ? was : nil;  // as it was: Nextpad++'s own choice kept
        [gAppearance removeObjectForKey:w];
    } else {
        w.appearance = nil;
    }
    tint(w.contentView, on);  // a panel in the console has none here: its view is under the console's filter only
    // The title bar and its toolbar: AppKit's views beside the content view in the window's frame view (the title bar's container,
    // the window's background), tinted as the content is, so the whole window is one red. A titled window has the container from the
    // start, and it keeps its filter when a toolbar is set later (macOS 27.2, tried).
    for (NSView *v in w.contentView.superview.subviews)
        if (v != w.contentView) tint(v, on);
}

// Every window of the application, not only ADIF Lint's: Nextpad++'s editor windows and its own panels too (a plugin
// runs in Nextpad++'s process, so their content can take the same filter). Not the menu bar, status items or the Touch
// Bar (the system's), not popovers' windows (a popover is tinted through its view, where ADIF Lint tracks it), and not the
// window AppKit makes for a full-screen window's title bar and toolbar (NSToolbarFullScreenWindow), which holds that window's own
// title bar views, already tinted with it: tinted too, they would go through the red filter twice.
BOOL tintable(NSWindow *w) {
    NSString *cls = NSStringFromClass(w.class);
    for (NSString *skip in @[ @"MenuBar", @"StatusBar", @"TouchBar", @"NSMenuWindow", @"Carbon", @"PopoverWindow", @"NSToolTip",
                              @"ToolbarFullScreenWindow" ])
        if ([cls containsString:skip]) return NO;
    return w.contentView != nil;
}

void sweep() {
    if (!ADIFNightMode()) return;
    if (!gWindows) gWindows = [NSHashTable weakObjectsHashTable];
    for (NSWindow *w in NSApp.windows)
        if (tintable(w) && ![gWindows containsObject:w]) {
            if (!gHost) gHost = [NSHashTable weakObjectsHashTable];
            [gHost addObject:w];
            [gWindows addObject:w];
            tintWindow(w, YES);
        }
}

// A sweep every second while Night Mode is on, and whenever a window comes to the front: a window opened meanwhile is
// red from the start.
void watchWindows(BOOL on) {
    [gSweep invalidate];
    gSweep = nil;
    if (!on) return;
    gSweep = ui::every(1, nil, ^(NSTimer *) { sweep(); });
    static id observer;
    if (!observer) {
        observer = ui::observeOnMain(NSWindowDidBecomeKeyNotification, nil, nil, ^(NSNotification *) { sweep(); });
        // In full screen AppKit moves a window's title bar and toolbar into a window of its own, and back as it leaves: each
        // tracked window tinted again then, so title bar views made anew are red too.
        for (NSNotificationName going : {NSWindowDidEnterFullScreenNotification, NSWindowDidExitFullScreenNotification})
            ui::observe(going, nil, nil, ^(NSNotification *note) {
                NSWindow *w = note.object;
                if (ADIFNightMode() && [gWindows containsObject:w]) tintWindow(w, YES);
            });
    }
    sweep();
}

void tintPopover(NSPopover *p, BOOL on) {
    p.appearance = on ? [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua] : nil;
    tint(p.contentViewController.view, on);
}

}  // namespace

BOOL ADIFNightMode(void) { return settings::nightMode.get(); }

void ADIFSetNightMode(BOOL on) {
    settings::Batch tinted;  // the change told once every window is tinted, as its observers draw
    settings::nightMode.set(on);
    for (NSWindow *w in gWindows) tintWindow(w, on);
    for (NSPopover *p in gPopovers) tintPopover(p, on);
    watchWindows(on);
}

void ADIFNightTrack(NSWindow *window) {
    if (ADIFNightMode() && !gSweep) watchWindows(YES);  // on since the plugin started: every window, from the first one tracked
    if (window && [gHost containsObject:window]) {  // the sweep found it first, but it is ADIF Lint's
        [gHost removeObject:window];
        [gAppearance removeObjectForKey:window];
    }
    if (!window || [gWindows containsObject:window]) return;
    if (!gWindows) gWindows = [NSHashTable weakObjectsHashTable];
    [gWindows addObject:window];
    if (ADIFNightMode()) tintWindow(window, YES);
}

void ADIFNightStart(void) {
    if (ADIFNightMode()) watchWindows(YES);
}

void ADIFNightRetint(NSWindow *window) {
    if (window && [gWindows containsObject:window]) tintWindow(window, ADIFNightMode());
}

void ADIFNightTrackPopover(NSPopover *popover) {
    if (!popover) return;
    if ([gPopovers containsObject:popover]) return tintPopover(popover, ADIFNightMode());  // its view may be new
    if (!gPopovers) gPopovers = [NSHashTable weakObjectsHashTable];
    [gPopovers addObject:popover];
    if (ADIFNightMode()) tintPopover(popover, YES);
}
