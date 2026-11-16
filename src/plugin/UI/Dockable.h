// What a window that docks in the Operating Console answers to (the window hosts, Windowing/WindowHost.h).
#pragma once

#import <Cocoa/Cocoa.h>

@protocol ADIFDockable <NSObject>
@property(nonatomic) int dockItem;                   // an ADIFDockItem; kDockNone: never docks
@property(nonatomic, weak) NSWindow *dockHost;       // the layout's window while docked
@end
