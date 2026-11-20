// The window host: the window of its own that an operating panel or a task window shows in, and the one way to make it.
#pragma once

#import <Cocoa/Cocoa.h>

// What both window hosts are: their panel's item, and their panel's shortcuts. A panel's content shows in it through its
// ADIFPanelHost (PanelHost.h), which takes the content into a console frame and gives it back; the window never answers for a frame.
@protocol ADIFWindowHost <NSObject>
@property(nonatomic) int panelItem;  // its panel's item in the console (an ADIFDockItem, Console.h); kDockNone: a task window's
@property(nonatomic, copy) BOOL (^keyEquivalent)(NSEvent *event);
@end

// The panel the tool windows are.
@interface ADIFHostPanel : NSPanel <ADIFWindowHost>
@property(nonatomic, copy) BOOL (^keyEquivalent)(NSEvent *event);  // its panel's shortcuts before the app's menus see them (the Map's)
@end

// A normal window: New QSO (HIG: no typing in floating panels).
@interface ADIFHostWindow : NSWindow <ADIFWindowHost>
@property(nonatomic, copy) BOOL (^keyEquivalent)(NSEvent *event);
@end

namespace windowing {

enum class HostKind { Panel, Window };  // an ADIFHostPanel, or an ADIFHostWindow: the base classes differ

// Makes a panel's window, or a task window's (no panel id: it is no panel's): the window, its panel's item from the panel
// table (Panels.h), its title and identifier when given, and not released when closed, in that order. What only some
// hosts are (floating, hidden with the app, of a least size, centred) their makers set after.
__kindof NSWindow<ADIFWindowHost> *makeHost(const char *panelId, HostKind kind, NSRect contentRect, NSWindowStyleMask styleMask, NSString *title,
                                            NSString *identifier, BOOL defer = YES);

}  // namespace windowing
