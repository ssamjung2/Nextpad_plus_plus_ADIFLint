// The Log Table panel: the active log's records as a table, edited as a spreadsheet; its window made when it first opens. A
// panel of the console (Panels.h).
#pragma once

#ifdef __OBJC__
#import <Cocoa/Cocoa.h>
#endif

#include <cstddef>
#include <vector>

namespace logtable {

void open();
bool shown();   // open: its window, or its frame in the Operating Console
void toggle();  // open it, or close it when it shows (the Map's toolbar button)
#ifdef __OBJC__
NSWindow *window();  // nil before the Log Table opens
#endif
// The record starting at `start` chosen in the Log Table, when it is open (after New QSO logs it).
void showRecord(size_t start);
// The active document changed: the table follows while it shows (the shell calls it with the log tools).
void documentChanged();
// Groups (DocModel indices) of the rows selected in the Log Table, when it shows the active log (Bulk Edit's, through the
// shell).
bool selection(std::vector<int> *groups);

}  // namespace logtable
