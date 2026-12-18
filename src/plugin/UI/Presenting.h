// Popovers and sheets (ui::popover, ui::sheet): made and hosted by the theme in one call, so none themes itself. The open and
// save panels (ui::chooseOpen, ui::chooseSave), and records saved as a CSV file through one (ui::exportCsv). Why a web page
// didn't open, as a sheet (ui::tellNotOpened).
#pragma once

#import <Cocoa/Cocoa.h>

#include <string>
#include <vector>

@class ADIFToolPane;
namespace adif {
struct Record;
}

namespace ui {

// A popover with `behaviour` showing `content` (in a view controller of its own), hosted (Theme.h's hostPopover). The caller
// sizes and shows it.
NSPopover *popover(NSPopoverBehavior behaviour, NSView *content);
// `sheet` hosted as a window is (Theme.h's host) and run on `parent` (beginSheet:completionHandler:); `handler`, if any, runs
// when it ends. With no parent it is only hosted, and the result is NO: the caller shows it as a window of its own.
bool sheet(NSWindow *sheet, NSWindow *parent, void (^handler)(NSModalResponse returnCode) = nil);
/// Why a web page didn't open (ADIFOpenURL's `refused`, Offline Mode on), for a window with no status line of its own: an alert with
/// OK, hosted, run as a sheet on `window` so only that window waits (HIG, Sheets; NSAlert's beginSheetModalForWindow:). With no
/// window, app-modal (runModal).
void tellNotOpened(NSWindow *window, NSString *why);

/// A configured open or save panel run as a sheet on `window` (HIG Sheets: a sheet helps with "a scoped task that's closely related to
/// their current context", such as "choosing a location to save it"), so only that window waits; with no window shown, app-modal.
/// `done` gets the URL chosen, nil when cancelled.
void runPanel(NSSavePanel *panel, NSWindow *window, void (^done)(NSURL *url));
/// The path chosen in a save panel, or in an open panel (a file with one of `extensions`, nil: .adi or .adif; or a folder), each run
/// as runPanel runs it; `chosen` gets "" when cancelled. The harness's ADIFLINT_TEST_SAVE_DIR, ADIFLINT_TEST_FOLDER and
/// ADIFLINT_TEST_OPEN_FILE answer at once, with no panel.
void chooseSave(NSWindow *window, NSString *suggested, NSArray<NSString *> *extensions, void (^chosen)(const std::string &path));
void chooseOpen(NSWindow *window, NSString *message, bool folder, NSArray<NSString *> *extensions, void (^chosen)(const std::string &path));
// The records as a CSV file, a column for each of `columns`, saved where the user chooses (a sheet on `w`'s window); the outcome in
// `w`'s status (none: a call tip).
void exportCsv(const std::vector<adif::Record> &recs, const std::vector<std::string> &columns, ADIFToolPane *w);

}  // namespace ui
