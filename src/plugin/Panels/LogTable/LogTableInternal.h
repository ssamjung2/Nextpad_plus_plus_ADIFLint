// The Log Table's state, and the functions its two files (LogTable.mm, LogTableEditing.mm) share.
#pragma once

#import "UI/ToolPane.h"
#import "Windowing/PanelHost.h"
#include "adif_tools.h"

#include <set>
#include <string>
#include <vector>

namespace logtable::internal {

struct Table {
    NSWindow *window = nil;  // its panel's window
    ADIFToolPane *w = nil;   // the window's content
    ADIFPanelHost *host = nil;  // w in a panel host, shown through it (in the window or a console frame)
    NSSearchField *search = nil;
    NSTextField *count = nil;
    intptr_t buffer = 0;
    std::vector<adif::Record> recs;   // per model row
    std::vector<std::string> columns; // shown, after "#"
    std::vector<std::string> all;     // every field the log uses
    std::vector<size_t> starts;       // record start per model row
    std::vector<std::vector<std::string>> cells;  // the rows as shown (dates and times readable)
    std::vector<std::string> extra;   // columns added with Add Field, before any record has the field
    NSMenu *menu = nil;               // the headings' menu: show or hide columns, add or remove a field
    NSMenuItem *removeItem = nil;     // "Remove FIELD from Every Record" in it
    std::string menuField;            // the field the headings' menu opened over (its name: the columns may be made again meanwhile)
    NSView *addRow = nil;        // Add Field: the name to add
    NSComboBox *addName = nil;
    bool lotwShown = false;           // the LoTW column (each call's last LoTW upload) after the fields
};
extern Table table;

// LogTable.mm
std::set<std::string> tableHidden();
bool tableVisible();
void tableRefresh();

// LogTableEditing.mm
std::string tableField(NSInteger column);
NSInteger tableEdit(NSInteger row, size_t column, NSString *text);
void tableCopy();
void tablePaste(NSString *pasted);
void tableFillDown();
void tableClearCells();
void tableDeleteRows();
void tableNewFile();
void tableOpenFile();
void tableAddRow();
void tableShowAddField();
void tableAddField();
void tableRemoveField(const std::string &field);

}  // namespace logtable::internal
