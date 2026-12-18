// The panel host (decision 6): a panel's content as a view controller, shown in its own window or a console frame.
#pragma once

#import <Cocoa/Cocoa.h>

#import "Windowing/WindowHost.h"

// Where a panel's content shows: nowhere, in its own window, or in a frame of the Operating Console.
typedef NS_ENUM(NSInteger, ADIFPanelPlace) { ADIFPanelPlaceNowhere, ADIFPanelPlaceWindow, ADIFPanelPlaceConsole };

/// A panel closed, its host the object: its own window closed, or its frame closed by the console (its frame's close button, the
/// console closed while it showed, a layout or a frame's menu without it). Posted by its host once for each closing, whichever way
/// it closes, so its module observes this alone (G19); the Map's buttons and the Panels menu follow (ADIFPanelShownChanged).
extern NSString *const ADIFPanelClosedNotification;

// A panel's content, and the window of its own that shows it when the console does not (controller containment,
// docs/WINDOWING_ARCHITECTURE.md G2, decisions 6 and 15). The console adopts the content as a child view controller of its window's
// and puts its view in the frame; the window then has no content and is not shown. Its module shows, hides and asks through the
// host, not the window.
@interface ADIFPanelHost : NSObject
// Its window is windowing::makeHost's, with its panel's id; the content goes in it. A panel's window is titled here, by its entry in the
// panel table (Panels.h), in the language now chosen, and again whenever the language changes, with no restart; but the Map's, which its
// module titles (its entry's `ownTitle`).
- (instancetype)initWithContent:(NSViewController *)content window:(__kindof NSWindow<ADIFWindowHost> *)window;
@property(nonatomic, readonly) NSViewController *content;
@property(nonatomic, readonly) __kindof NSWindow<ADIFWindowHost> *window;  // its own
@property(nonatomic, readonly) NSString *panelId;                          // its panel's id (adif_layout.h), as its window says
@property(nonatomic, readonly) ADIFPanelPlace place;
@property(nonatomic, readonly) BOOL shown;           // its own window on screen, or its frame in the console showing
@property(nonatomic, copy) NSString *title;          // its window's and its frame's (the frame shows what it adds to its panel's name)
@property(nonatomic, readonly) NSWindow *contentWindow;  // the window its content is in now (none behind a tab)
- (void)show;  // in its frame when the console holds its place (or the one it was closed from), else its own window; brought forward
- (void)hide;  // its frame closed, its place kept; or its own window closed
/// In the window its content is in now. While the content has no window (the console putting it in a frame, or behind a tab) the
/// responder is kept, and given once the console has put the content in its frame (contentsPlaced:); NO is returned then.
- (BOOL)makeFirstResponder:(NSResponder *)responder;
/// The responder last asked for (makeFirstResponder:) asked for again, as it was, while it is still in the content: for the console, whose
/// rebuild moves a frame's content out of its window and back, which takes the window's first responder with it.
- (void)askAgain;
- (BOOL)keyEquivalent:(NSEvent *)event;               // its panel's shortcuts (its window's keyEquivalent) while in a frame

// The console's (Console.mm), as it adopts the content or gives it back.
- (void)movedToConsole;  // out of its own window, which is put away with no content
- (void)movedToWindow;   // its own window's content again, not shown
/// Its frame closed by the console, which its own window doesn't post: told as its window's closing is (ADIFPanelClosedNotification).
- (void)closedInConsole;
/// The console has put these hosts' contents where they show (or behind tabs). Of the responders kept by makeFirstResponder: for
/// those now in a window, the one asked for first is given and the rest are forgotten (a window has one first responder); one behind
/// a tab is kept until its tab comes to the front.
+ (void)contentsPlaced:(NSArray<ADIFPanelHost *> *)hosts;
@end

namespace windowing {

// A panel's content put in its own window (windowing::makeHost's) as a panel host's content, the host returned. A view is given a
// plain view controller of its own.
ADIFPanelHost *hostContent(__kindof NSWindow<ADIFWindowHost> *window, NSViewController *content);
ADIFPanelHost *hostContent(__kindof NSWindow<ADIFWindowHost> *window, NSView *content);

}  // namespace windowing
