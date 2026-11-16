// The window host: the window of its own that an operating panel or a task window shows in, and the one way to make it.
#pragma once

#import <Cocoa/Cocoa.h>

#import "UI/Dockable.h"

// The panel the tool windows are.
@interface ADIFHostPanel : NSPanel <ADIFDockable>
@property(nonatomic, copy) BOOL (^keyEquivalent)(NSEvent *event);  // its panel's shortcuts before the app's menus see them (the Map's)
@end

// A normal window that docks: New QSO (HIG: no typing in floating panels).
@interface ADIFHostWindow : NSWindow <ADIFDockable>
@property(nonatomic, copy) BOOL (^keyEquivalent)(NSEvent *event);
@end

namespace windowing {

enum class HostKind { Panel, Window };  // an ADIFHostPanel, or an ADIFHostWindow: the base classes differ

// Makes a panel's window, or a task window's (no panel id: it never docks): the window, its dock item from the panel
// table (Panels.h), its title and identifier when given, and not released when closed, in that order. What only some
// hosts are (floating, hidden with the app, of a least size, centred) their makers set after.
__kindof NSWindow<ADIFDockable> *makeHost(const char *panelId, HostKind kind, NSRect contentRect, NSWindowStyleMask styleMask, NSString *title,
                                          NSString *identifier, BOOL defer = YES);

}  // namespace windowing
