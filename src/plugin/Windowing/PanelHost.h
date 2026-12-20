// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The panel host: a panel's content as a view controller, shown in the panel's own window or in a frame of the Operating Console.
// The console adopts the content as a child view controller of its window's and puts its view in the frame; the panel's own window
// then has no content and is not shown. A panel's module shows, hides and asks through its host, never its window.
//
// Notifications: ADIFPanelClosedNotification, for each closing of a panel, however it closes.
// See:           docs/WINDOWING_ARCHITECTURE.md, 10.2 "One type for each kind of surface" (the window host and the console frame take
//                the same view controller).
#pragma once

#import <Cocoa/Cocoa.h>

#import "Windowing/WindowHost.h"

/// Where a panel's content shows: nowhere, in its own window, or in a frame of the Operating Console.
typedef NS_ENUM(NSInteger, ADIFPanelPlace) { ADIFPanelPlaceNowhere, ADIFPanelPlaceWindow, ADIFPanelPlaceConsole };

/// A panel closed, its host the object: its own window closed, or its frame closed by the console (its frame's close button, the
/// console closed while it showed, a layout or a frame's menu without it). Posted by its host once for each closing, whichever way
/// it closes, so its module observes this alone; what follows the panels shown is told too (ADIFPanelShownChanged, Panels.h).
extern NSString *const ADIFPanelClosedNotification;

/// A panel's content, and the window of its own that shows it when the console does not.
@interface ADIFPanelHost : NSObject
/// Its window is windowing::makeHost's, with its panel's id; the content goes in it. A panel's window is titled here, by its entry in
/// the panel table (Panels.h), in the language now chosen, and again whenever the language changes; but the Map's, which its module
/// titles (its entry's `ownTitle`).
- (instancetype)initWithContent:(NSViewController *)content window:(__kindof NSWindow<ADIFWindowHost> *)window;
/// Its panel's content.
@property(nonatomic, readonly) NSViewController *content;
/// Its own window, made by windowing::makeHost.
@property(nonatomic, readonly) __kindof NSWindow<ADIFWindowHost> *window;
/// Its panel's id (adif_layout.h), as its window says.
@property(nonatomic, readonly) NSString *panelId;
/// Where its content shows now.
@property(nonatomic, readonly) ADIFPanelPlace place;
/// Its own window on screen, or its frame in the console showing.
@property(nonatomic, readonly) BOOL shown;
/// Its window's and its frame's title (the frame shows what it adds to its panel's name); set, both follow.
@property(nonatomic, copy) NSString *title;
/// The window its content is in now; nil while it has none (behind a tab, or between its window and its frame).
@property(nonatomic, readonly) NSWindow *contentWindow;
/// Shown in its frame when the console holds its place (or the one it was closed from), else in its own window; brought forward.
- (void)show;
/// Its frame closed, its place kept; or its own window closed.
- (void)hide;
/// In the window its content is in now. While the content has no window (the console putting it in a frame, or behind a tab) the
/// responder is kept, and given once the console has put the content in its frame (contentsPlaced:); NO is returned then.
- (BOOL)makeFirstResponder:(NSResponder *)responder;
/// The responder last asked for (makeFirstResponder:) asked for again, as it was, while it is still in the content: for the console,
/// whose rebuild moves a frame's content out of its window and back, which takes the window's first responder with it.
- (void)askAgain;
/// Its panel's shortcuts (its window's keyEquivalent block), for the console while the content is in a frame; YES when one was used.
- (BOOL)keyEquivalent:(NSEvent *)event;

/// The console's (Console.mm), as it adopts the content: out of its own window, which is put away with no content.
- (void)movedToConsole;
/// The console's, as it gives the content back: its own window's content again, not shown.
- (void)movedToWindow;
/// Its frame closed by the console, which its own window doesn't post: told as its window's closing is (ADIFPanelClosedNotification).
- (void)closedInConsole;
/// The console has put these hosts' contents where they show (or behind tabs). Of the responders kept by makeFirstResponder: for
/// those in a window, the one asked for first is given and the rest are forgotten (a window has one first responder); one behind a
/// tab is kept until its tab comes to the front.
+ (void)contentsPlaced:(NSArray<ADIFPanelHost *> *)hosts;
@end

namespace windowing {

/// A panel's content put in its own window (windowing::makeHost's), the panel host returned.
ADIFPanelHost *hostContent(__kindof NSWindow<ADIFWindowHost> *window, NSViewController *content);
/// A panel's view put in its own window, given a plain view controller of its own; the panel host returned.
ADIFPanelHost *hostContent(__kindof NSWindow<ADIFWindowHost> *window, NSView *content);

}  // namespace windowing
