// Popovers and sheets (ui::popover, ui::sheet): made and hosted by the theme in one call, so none themes itself.
#pragma once

#import <Cocoa/Cocoa.h>

namespace ui {

// A popover with `behaviour` showing `content` (in a view controller of its own), hosted (Theme.h's hostPopover). The caller
// sizes and shows it.
NSPopover *popover(NSPopoverBehavior behaviour, NSView *content);
// `sheet` hosted as a window is (Theme.h's host) and run on `parent` (beginSheet:completionHandler:); `handler`, if any, runs
// when it ends. With no parent it is only hosted, and the result is NO: the caller shows it as a window of its own.
bool sheet(NSWindow *sheet, NSWindow *parent, void (^handler)(NSModalResponse returnCode) = nil);

}  // namespace ui
