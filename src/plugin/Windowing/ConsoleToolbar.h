// SPDX-License-Identifier: GPL-3.0-or-later

// The Operating Console's toolbar: the layout menu (Console Layout Options' own menu, titled by the layout in force).
//
// Hosting:       the console's window (Console.mm), unified with its title bar; not customisable, and nothing of it is stored.
// Identifiers:   console.toolbar; its item console.toolbar.layout (none stored).
// See:           docs/WINDOWING_ARCHITECTURE.md, the Operating Console; HIG, Toolbars.
#pragma once

#import <Cocoa/Cocoa.h>

/// The console's toolbar and its delegate, made once with the console's window, which keeps it (a toolbar's delegate is weak).
/// Main thread only.
@interface ADIFConsoleToolbar : NSObject

/// A toolbar for the console's window. `layouts` is Console Layout Options' own menu, which the plugin's menu also shows: the layout
/// menu shows that menu itself, never a copy.
- (instancetype)initWithLayouts:(NSMenu *)layouts;

/// The toolbar to give the console's window.
@property(nonatomic, readonly) NSToolbar *toolbar;

/// The layout menu names the layout in force, `tip` saying what it is for.
- (void)showLayout:(NSString *)name tip:(NSString *)tip;

/// Its names and tooltips again, in the language now chosen.
- (void)retitle;

@end
