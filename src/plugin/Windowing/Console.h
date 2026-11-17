// The Operating Console (Start Logging): New QSO, Log Table, Map, Spots, contact map and QSO details as frames of one window. Each is still
// the window it was (its code unchanged); while the layout is open its content is shown in a
// frame of the layout's window, and the window's own calls (show, close, visible, first
// responder, title) are answered for the frame.
#pragma once

#import <Cocoa/Cocoa.h>

#import "UI/Theme.h"
#import "UI/Dockable.h"

#include <functional>
#include <string>
#include <utility>
#include <vector>

@class ADIFPanelHost;

// Each panel's number in the console: the panel table (PanelTable.mm) gives each entry its own, and checks it has one entry for each.
enum ADIFDockItem { kDockNone = 0, kDockMap, kDockLog, kDockNewQso, kDockSpots, kDockStaticMap, kDockQsoDetails, kDockMapStyle, kDockAids, kDockSpotSources, kDockStation,
                    kDockClocks, kDockActivity, kDockCount };

namespace console {

bool active();  // the layout's window is open
// The menu command: open the layout, or close it. open() puts up the window and shows each panel
// it holds (through Panels.h, as the Panels menu would); they dock themselves.
bool open();  // false when New QSO would not open (it says why) and the layout is not
bool openActivation();  // the activation preset: New QSO and its log, spots, contact map and details
bool openLogging();  // restore the focused New QSO, interactive Map and Log Table layout
bool openContest();  // the Contest layout: New QSO over the log, the Map beside them
void abandon();
void close();
NSMenuItem *optionsMenuItem();
// A panel's panes (the Map's "sidebar", "list", "selected") as the console's arrangement keeps
// them, saved with your layouts: shown unless hidden.
bool paneShown(const char *panel, const char *pane);
void setPane(const char *panel, const char *pane, bool shown);
// Operating styles arrange the panels (docs/WINDOWING_ARCHITECTURE.md, "Operating styles as
// profiles"; the Map's style menu, Arrange Panels, on at first): a style chosen, or reset, puts
// the console in its layout (its own from Save, else its built-in one), opening the console when
// it is closed. A field being typed in keeps the keyboard.
bool stylesArrange();
void setStylesArrange(bool on);
void styleChosen(const std::string &style);        // a style's id ("social"); empty: none, nothing moves
void keepStyleLayout(const std::string &style);    // Save: the console as it is now, when it is open
void forgetStyleLayout(const std::string &style);  // Use Recommended Defaults: its built-in layout again
bool styleLayoutDiffers(const std::string &style);  // the console open in another shape than the style's
void restoreBeforeStyle();                          // Restore Previous Layout: the console as it was
std::string styleLayoutName(const std::string &style);  // for Info, translated
void retitleMenu();
// Told when the layout opens or closes.
void setOnChange(std::function<void(bool active)> onChange);
// The status bar's text (the log, what was last done); the UTC time sits beside it.
void setStatus(const std::string &text);
// The Map's own calls (the console names no panel), set by the shell (ADIFLint.mm) before the console arranges anything:
// its panes as the arrangement has them now (map::applyPanes), and its own list hidden while the Log Table shows the same
// records beside it (map::setListSuppressed). Each is called where the console called the Map, and not while unset.
void setApplyPanesHandler(void (^handler)(void));
void setListSuppressedHandler(void (^handler)(bool on));

// The docked windows' own calls (the window host's overrides, WindowHost.mm): true when the layout answered.
bool show(NSWindow<ADIFDockable> *window);
bool hide(NSWindow<ADIFDockable> *window, bool closing);
bool visible(NSWindow<ADIFDockable> *window);
void retitle(NSWindow<ADIFDockable> *window);
// What the window shows: while docked its content sits in a frame, not in the window.
NSView *content(NSWindow<ADIFDockable> *window);

// The same for a panel host (PanelHost.h; windowing::containment()): the console adopts its view controller into its frame.
bool adopt(ADIFPanelHost *host);   // shown in its frame, its tab in front: true when the console holds its place (as show)
bool hide(ADIFPanelHost *host);    // its frame closed, its place kept: true when it was in the console
bool visible(ADIFPanelHost *host);
void retitle(ADIFPanelHost *host);

}  // namespace console
