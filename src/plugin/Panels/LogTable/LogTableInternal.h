// The Log Table's state, and the functions its two files (LogTable.mm, LogTableEditing.mm) share.
#pragma once

#import "UI/ToolPane.h"
#import "Foundation/PluginHost.h"
#import "Windowing/PanelHost.h"
#include "adif_tools.h"

#include <set>
#include <string>
#include <vector>

namespace logtable::internal {

// What a row action acts on, taken when it is chosen: the rows (model rows of the table's records, in the order shown) and the
// active column's field, by name.
struct Chosen {
    std::vector<NSInteger> rows;
    std::string field;
};

// What the rows' menu acts on, taken as it opens. A write elsewhere may make the table's rows and columns again while it is open;
// its rows follow their records through each refresh until it closes, and its fields are kept by name.
struct RowMenu {
    bool open = false;    // taken, and not yet acted on
    bool closed = false;  // closed (AppKit may say so before it sends the item's action): a refresh forgets it
    Chosen chosen;
    std::string clicked;  // the field of the column right-clicked (Remove FIELD), or ""
};

struct Table {
    ADIFToolPane *w = nil;   // its panel's window's content
    ADIFPanelHost *host = nil;  // w in a panel host, shown through it (in the window or a console frame), which has the window
    NSSearchField *search = nil;
    NSTextField *count = nil;
    intptr_t buffer = 0;
    adifhost::Version shown;          // the log as the table last showed it: a change it showed as it wrote it isn't shown again
    std::vector<adif::Record> recs;   // per model row
    std::vector<std::string> columns; // shown, after "#"
    std::vector<std::string> all;     // every field the log uses
    std::vector<size_t> starts;       // record start per model row
    std::vector<std::vector<std::string>> cells;  // the rows as shown (dates and times readable)
    std::vector<std::string> extra;   // columns added with Add Field, before any record has the field
    NSMenu *menu = nil;               // the headings' menu: show or hide columns, add or remove a field
    NSMenuItem *removeItem = nil;     // "Remove FIELD from Every Record" in it
    std::string menuField;            // the field the headings' menu opened over (its name: the columns may be made again meanwhile)
    NSMenuItem *rowRemoveItem = nil;  // "Remove FIELD from Every Record" in the rows' menu
    RowMenu rowMenu;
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
NSString *tableRemoveTitle(const std::string &field);  // the Remove item's title, naming the field when there is one
Chosen tableChosen();      // the selection and the active column, now (the keys)
Chosen tableMenuChosen();  // what the rows' menu took as it opened, now acted on (the selection now if it didn't open)
void tableRowMenuOpens(NSInteger column);
void tableRowMenuFollows(const std::vector<adif::Record> &now, bool sameLog);
NSInteger tableEdit(NSInteger row, size_t column, NSString *text);
void tableCopy();
void tablePaste(NSString *pasted);
void tableFillDown(const Chosen &chosen);
void tableClearCells(const Chosen &chosen);
void tableDeleteRows(const Chosen &chosen);
void tableNewFile();
void tableOpenFile();
void tableAddRow();
void tableShowAddField();
void tableAddField();
void tableRemoveField(const std::string &field);

}  // namespace logtable::internal
