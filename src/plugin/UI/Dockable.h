// What a window that docks in the Operating Console answers to (ADIF_DOCKABLE_WINDOW, Workspace.h).
#pragma once

#import <Cocoa/Cocoa.h>

@protocol ADIFDockable <NSObject>
@property(nonatomic) int dockItem;                   // an ADIFDockItem; kDockNone: never docks
@property(nonatomic, weak) NSWindow *dockHost;       // the layout's window while docked
@end
