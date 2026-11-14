#import "Night.h"

#import <CoreImage/CoreImage.h>

#import "UI/Dockable.h"
#include "PluginHost.h"

NSString *const ADIFNightModeChangedNotification = @"ADIFNightModeChanged";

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

// Docked, its content is in the console's window, under the console's own filter: none of its own.
BOOL docked(NSWindow *w) { return [w conformsToProtocol:@protocol(ADIFDockable)] && ((id<ADIFDockable>)w).dockHost != nil; }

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
    tint(w.contentView, on && !docked(w));
}

// Every window of the application, not only ADIF Lint's: Nextpad++'s editor windows and its own panels too (a plugin
// runs in Nextpad++'s process, so their content can take the same filter). Not the menu bar, status items or the Touch
// Bar (the system's), and not popovers' windows (a popover is tinted through its view, where ADIF Lint tracks it).
BOOL tintable(NSWindow *w) {
    NSString *cls = NSStringFromClass(w.class);
    for (NSString *skip in @[ @"MenuBar", @"StatusBar", @"TouchBar", @"NSMenuWindow", @"Carbon", @"PopoverWindow", @"NSToolTip" ])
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
    gSweep = [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *) { sweep(); }];
    static id observer;
    if (!observer)
        observer = [NSNotificationCenter.defaultCenter addObserverForName:NSWindowDidBecomeKeyNotification object:nil queue:NSOperationQueue.mainQueue
                                                               usingBlock:^(NSNotification *) { sweep(); }];
    sweep();
}

void tintPopover(NSPopover *p, BOOL on) {
    p.appearance = on ? [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua] : nil;
    tint(p.contentViewController.view, on);
}

}  // namespace

BOOL ADIFNightMode(void) { return adifhost::setting("nightMode") == "1"; }

void ADIFSetNightMode(BOOL on) {
    adifhost::setSetting("nightMode", on ? "1" : "0");
    for (NSWindow *w in gWindows) tintWindow(w, on);
    for (NSPopover *p in gPopovers) tintPopover(p, on);
    watchWindows(on);
    [[NSNotificationCenter defaultCenter] postNotificationName:ADIFNightModeChangedNotification object:nil];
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
