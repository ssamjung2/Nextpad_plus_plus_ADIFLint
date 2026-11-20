// The panel host (decision 6's prototype, on with windowing::containment()): a panel's content as a view controller, shown in its own window or a console frame.
#pragma once

#import <Cocoa/Cocoa.h>

#import "UI/Dockable.h"

namespace windowing {

// Controller containment in place of a window answering for its frame (docs/WINDOWING_ARCHITECTURE.md G2, decisions 6 and 15):
// the setting `windowContainment` ("1" is on), or ADIFLINT_CONTAINMENT, which wins (for tests); read once. Off, every panel
// is the window host it was. On, every panel (Clocks, Sync Activity, Operating Aids, the Static Map, QSO Details, Activations &
// Spots, the Log Table, Spot Configuration, Your Station, New QSO, the Interactive Map) has a panel host.
bool containment();

}  // namespace windowing

// Where a panel's content shows: nowhere, in its own window, or in a frame of the Operating Console.
typedef NS_ENUM(NSInteger, ADIFPanelPlace) { ADIFPanelPlaceNowhere, ADIFPanelPlaceWindow, ADIFPanelPlaceConsole };

// A contained panel closed by the console, its host the object: its frame closed, the console closed while it showed, or a layout
// or a frame's menu without it. The console tells a docked window so with its window's NSWindowWillCloseNotification, posted for a
// window that stays (G19); a contained panel's own window posts that only when it closes itself, so the console tells the panel with
// this, at the same moments. Not when the console only gives a panel back (abandoned as it opens), as no window is told then either.
extern NSString *const ADIFPanelClosedInConsoleNotification;

// A panel's content, and the window of its own that shows it when the console does not. The console adopts the content as a
// child view controller of its window's and puts its view in the frame; the window then has no content and is not shown, and
// never answers for the frame (it is `hosted`, WindowHost.h). Its module shows, hides and asks through the host, not the window.
@interface ADIFPanelHost : NSObject
// Its window is windowing::makeHost's, with its dock item; the content goes in it.
- (instancetype)initWithContent:(NSViewController *)content window:(__kindof NSWindow<ADIFDockable> *)window;
@property(nonatomic, readonly) NSViewController *content;
@property(nonatomic, readonly) __kindof NSWindow<ADIFDockable> *window;  // its own
@property(nonatomic, readonly) int item;                                 // its dock item (Console.h)
@property(nonatomic, readonly) ADIFPanelPlace place;
@property(nonatomic, readonly) BOOL shown;           // its own window on screen, or its frame in the console showing
@property(nonatomic, copy) NSString *title;          // its window's and its frame's
@property(nonatomic, readonly) NSWindow *contentWindow;  // the window its content is in now (none behind a tab)
- (void)show;  // in its frame when the console holds its place (or the one it was closed from), else its own window; brought forward
- (void)hide;  // its frame closed, its place kept; or its own window closed
- (BOOL)makeFirstResponder:(NSResponder *)responder;  // in the window its content is in now
- (BOOL)keyEquivalent:(NSEvent *)event;               // its panel's shortcuts (its window's keyEquivalent) while in a frame

// The console's (Console.mm), as it adopts the content or gives it back.
- (void)movedToConsole;  // out of its own window, which is put away with no content
- (void)movedToWindow;   // its own window's content again, not shown
@end

namespace windowing {

// A panel's content put in its own window (windowing::makeHost's): with containment(), as a panel host's content, the host
// returned; else as the window's content view, as before, and nil. A view is given a plain view controller of its own.
ADIFPanelHost *hostContent(__kindof NSWindow<ADIFDockable> *window, NSViewController *content);
ADIFPanelHost *hostContent(__kindof NSWindow<ADIFDockable> *window, NSView *content);

}  // namespace windowing
