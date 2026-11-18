// Popovers and sheets (ui::popover, ui::sheet): made and hosted by the theme in one call, so none themes itself. The open and
// save panels (ui::chooseOpen, ui::chooseSave), and records saved as a CSV file through one (ui::exportCsv).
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

// The path chosen in a save panel, or in an open panel (a file with one of `extensions`, nil: .adi or .adif; or a folder); ""
// when cancelled.
std::string chooseSave(NSString *suggested, NSArray<NSString *> *extensions);
std::string chooseOpen(NSString *message, bool folder, NSArray<NSString *> *extensions = nil);
// The records as a CSV file, a column for each of `columns`, saved where the user chooses; the outcome in `w`'s status (none: a
// call tip).
void exportCsv(const std::vector<adif::Record> &recs, const std::vector<std::string> &columns, ADIFToolPane *w);

}  // namespace ui
