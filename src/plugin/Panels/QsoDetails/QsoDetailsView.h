// QSO Details' content: the view its window, or its frame of the Operating Console, shows.
#pragma once

#import <Cocoa/Cocoa.h>

#import "Windowing/Workspace.h"

// QSO Details: who you are working, and why it is worth having, as the Map's selected panel says it
// for a spot. A column of sections that wrap at the frame's width: the call and who it is; the
// reasons, each with its mark; the lookup's facts; this QSO; your QSOs with the call.
@interface ADIFQsoDetailsView : NSView
- (void)show:(const workspace::QsoDetails &)d;
@end
