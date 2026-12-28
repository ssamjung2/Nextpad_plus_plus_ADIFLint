// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Log Table's state, and the functions its files share: LogTable.mm (the panel, its table filled from the active log),
// LogTableEditing.mm (its editing, as in a spreadsheet), LogbookToolbar.mm (its toolbars), LogFilterBar.mm (its filter bar),
// LogbookPanels.mm (the Logbook's panels), LogbookRows.mm (the rows' menu, for managing QSOs) and LogbookFiles.mm (Import's and
// Export's files). The panel's interface is LogTable.h.
#pragma once

#import "UI/ToolPane.h"
#import "Foundation/PluginHost.h"
#import "Windowing/PanelHost.h"
#include "adif_logfilter.h"
#include "adif_tools.h"

#include <set>
#include <string>
#include <vector>

namespace logtable::internal {

/// What a row action acts on, taken when it is chosen: the rows and the active column's field, by name.
struct Chosen {
    std::vector<NSInteger> rows;  ///< model rows of the table's records, in the order shown
    std::string field;            ///< the active column's field, or "" ("#", or no column active)
};

/// What the rows' menu acts on, taken as it opens. A write elsewhere may make the table's rows and columns again while it is open;
/// its rows follow their records through each refresh until it closes, and its fields are kept by name.
struct RowMenu {
    bool open = false;    ///< taken, and not yet acted on
    bool closed = false;  ///< closed (AppKit may say so before it sends the item's action): a refresh forgets it
    Chosen chosen;        ///< the selection and the active column's field as it opened
    std::string clicked;  ///< the field of the column right-clicked (Remove FIELD), or ""
};

/// The Log Table's views, the log as it last showed it, and its menus.
struct Table {
    ADIFToolPane *w = nil;                        ///< the panel's content: its search row, table, buttons and status line
    ADIFPanelHost *host = nil;                    ///< w in a panel host, shown through it (in its window or a console frame)
    NSSearchField *search = nil;                  ///< the filter
    intptr_t buffer = 0;                          ///< the Nextpad++ buffer of the log shown
    adifhost::Version shown;                      ///< the log as the table last showed it: a change it wrote and showed isn't shown again
    std::vector<adif::Record> recs;               ///< per model row
    std::vector<std::string> columns;             ///< the fields shown, after "#"
    std::vector<std::string> all;                 ///< every field the log uses, and those added with Add Field
    std::vector<size_t> starts;                   ///< each model row's record start in the text
    std::vector<std::vector<std::string>> cells;  ///< the rows as shown (dates and times readable)
    std::vector<std::string> extra;               ///< columns added with Add Field, before any record has the field
    NSMenu *menu = nil;                           ///< the headings' menu: show or hide columns, add or remove a field
    NSMenuItem *removeItem = nil;                 ///< "Remove FIELD from Every Record" in it
    std::string menuField;                        ///< the field the headings' menu opened over (by name: the columns may be made again)
    NSMenuItem *rowRemoveItem = nil;              ///< "Remove FIELD from Every Record" in the rows' menu
    RowMenu rowMenu;                              ///< what the rows' menu took as it opened
    NSView *addRow = nil;                         ///< the Add Field row: the name to add, Add Column and Cancel
    NSComboBox *addName = nil;                    ///< the field's name in it, typed or chosen
    bool lotwShown = false;                       ///< the LoTW column (each call's last LoTW upload) shows, after the fields
    adif::logfilter::Filter filter;               ///< the filter bar's choices, applied with the search (for the session)
};
/// The Log Table's state (LogTable.mm).
extern Table table;

// In LogTable.mm.

/// The columns hidden (tableHidden, a comma-separated list of fields).
std::set<std::string> tableHidden();
/// Whether the panel shows, through its host: in its own window or in a console frame; false before it is first made.
bool tableVisible();
/// Shows the active log in the table again: its records, the columns not hidden (and the LoTW column when wanted), the headings'
/// menu and the status line; the sort kept (tableSort) when the columns are made again. The rows the rows' menu took follow their
/// records (tableRowMenuFollows).
void tableRefresh();
/// Its summary: how many records, or how many of them the search and the filters show.
void tableUpdateCount();
/// Sort and Organize from the table: seeded with its sort and its columns as shown (hidden ones after).
void tableOrganize();
/// The rows shown saved as a CSV file, in the columns shown, where the user chooses; what came of it in the status line.
void tableExportCsv();

// In LogTableEditing.mm. An action on rows finds their records in the log as it is now (the table follows the log a moment after
// it changes) and writes nothing when one went or can't be told from another: the status line says so, and VoiceOver.

/// The status line, said to VoiceOver too: an action's result or refusal comes where VoiceOver may not be looking.
void tableSay(NSString *text, int severity);
/// A row action refused: a row chosen in the table names no record in the log as it is now (the table follows the log a moment
/// late), or one it can't tell from another. The status line says so, and VoiceOver.
void tableRowsNotWritten();
/// Applies cell changes, record removals and new records, worked out from the log at version `v` (their groups are its), as one
/// undo step. An uploaded QSO whose data changes becomes M. Then the table is redrawn at once. False when nothing was written:
/// the log isn't the one shown, is read-only or has structural problems, or changed since `v` (the status line says why).
bool tableChange(const adifhost::Version &v, const std::vector<adif::CellChange> &changes, const std::vector<int> &removeGroups,
                 const std::vector<std::vector<std::pair<std::string, std::string>>> &newRecords);
/// The table's `rows` (model rows, as the table gives them) in the log as it is now, ready for an edit: each one's group in it,
/// found as a record is followed through a change (adif::recordsFollowed), all at once, and the log's version; with `found`, each
/// one's record as it is now. False, nothing to write, when a row's record went or can't be told from another; the status line
/// and VoiceOver say so.
bool rowsNow(const std::vector<NSInteger> &rows, std::vector<int> *groups, adifhost::Version *v,
             std::vector<adif::Record> *found = nullptr);
/// The field of a table column (0 is "#"), or "".
std::string tableField(NSInteger column);
/// The Remove item's title, naming the field when there is one.
NSString *tableRemoveTitle(const std::string &field);
/// The selection and the active column as they are (for the keys).
Chosen tableChosen();
/// What the rows' menu took as it opened, then forgotten; the selection as it is when the menu didn't open.
Chosen tableMenuChosen();
/// The rows' menu opens over `column`: the table has chosen the row clicked and made the column clicked active. Takes them, with
/// the field of the column clicked for Remove, named in its title.
void tableRowMenuOpens(NSInteger column);
/// Edit in QSO Panel (the rows' menu, a double-click on #): New QSO edits the table's record `row` (Services/ChosenQso.h); on a
/// log that isn't the active one, the status line says why not.
void tableEditInQsoPanel(NSInteger row);
/// The table's records are about to become `now`: the rows the open menu took follow their records there (adif::recordsFollowed),
/// -1 for one that went or can't be told from another, or for every one when `now` is another log's (`sameLog` false). A closed
/// menu is forgotten.
void tableRowMenuFollows(const std::vector<adif::Record> &now, bool sameLog);
/// A value edited in the table (its onEditCell): written with its length (an empty value removes the field), as one undo step; an
/// uploaded QSO becomes M (modified since upload). Only into the record edited: when it went while the value was typed, or can't
/// be told from another, nothing is written, the status line says so, and it returns -1. Returns the record's row once written
/// (the table then shows the log as it is), and `row` when nothing is written for another reason: the "#" column, or a write
/// refused (the status line says why).
NSInteger tableEdit(NSInteger row, size_t column, NSString *text);
/// The same for a field by name, whether or not the table shows it (the Logbook's Details, its All Fields).
NSInteger tableEditField(NSInteger row, const std::string &field, NSString *text);
/// Copies the selected rows' cells, in the columns' order shown, with a heading row of field names, as tab-separated text: for
/// Numbers or Excel, or this table.
void tableCopy();
/// Pastes tab-separated text (or one cell per line): by field name when its first row names fields, else column by column from the
/// active cell; from the first selected row down (from the end when none is), rows past the end of the log as new QSOs; one undo
/// step.
void tablePaste(NSString *pasted);
/// The first chosen row's value of the chosen field, as the log has it, into the other chosen rows (one undo step).
void tableFillDown(const Chosen &chosen);
/// Removes the chosen field from the chosen rows' records (one undo step).
void tableClearCells(const Chosen &chosen);
/// Deletes the chosen rows' records (one undo step).
void tableDeleteRows(const Chosen &chosen);
/// New File…: a new log (its header only), saved where the user chooses and opened in Nextpad++; the table then shows it, as it
/// shows whichever log is active.
void tableNewFile();
/// Open File…: a log already made, chosen and opened in Nextpad++.
void tableOpenFile();
/// A new QSO at the end: today's UTC date and time and the station's fields from the last record (as New QSO carries them over);
/// then its CALL cell is edited.
void tableAddRow();
/// Shows the Add Field row, listing the fields the table doesn't show, with the keyboard in it.
void tableShowAddField();
/// Adds the column the Add Field row names (an ADIF QSO field, an APP_ field, or a field the log uses), shown before any record
/// has it.
void tableAddField();
/// Removes `field` from every record that has it in the log as it is now (one undo step); when none has it, the status line says
/// so.
void tableRemoveField(const std::string &field);

// In LogbookToolbar.mm.

/// A toolbar of the Log Table's: the Logbook view's (`own` false; after the view switcher, changed by Customize Toolbar… and kept)
/// or its own window's: the Log pop-up, Import, Export and Log Tools, each its symbol over its name (Icon and Text).
NSToolbar *logbookToolbar(bool own);
/// The toolbar's menus in the table's frame's ⋯ menu, in the Operating and Activation views: Log, Import, Export, Log Tools.
void addLogbookMenus(NSMenu *menu);
/// The log the table shows, followed: the Log pop-up's name, and Recent's first (tableRecent).
void followLog();

// In LogFilterBar.mm.

/// The filter bar's controls, for the search's row: Band to Problems, More Filters… and Clear.
NSArray<NSView *> *makeFilterBar();
/// The bar is in `row` (the search's): from now on, when the row has no room for every filter on one line, those from Program on
/// go into More Filters….
void filterBarPlaced(NSView *row);
/// The controls the Filters button hides and shows itself (the rest follow filtersShownChanged).
NSArray<NSView *> *filterBarRows();
/// The Filters button hid or showed the bar.
void filtersShownChanged();
/// The rows of the log as `r` reads `text` the bar's filters let through, by model row; empty when none is on (every row).
std::vector<bool> filterRowsFor(std::string_view text, const adif::LintResult &r);
/// Whether the bar's filters keep just the QSOs counting under `name` in a block of the Summary (`what`, as logfilter::keysOf's):
/// by the bar's own control for it (a band, a country, a zone, a year), else by Filter::pick.
bool barFiltered(const std::string &what, const std::string &name);
/// The table filtered to those QSOs; when it is already, that filter off again.
void filterToBar(const std::string &what, const std::string &name);
/// Every filter off (the search stays).
void clearFilters();
/// Find Incomplete QSOs (Log Tools): the rows without a name, QTH or grid, the bar shown.
void findIncomplete();
/// Each record's facts for the rows as the table shows them (by model row; none before they are worked out, or for another log):
/// worked out once for each refresh, as a filter or a panel first needs them.
const std::vector<adif::logfilter::Facts> &tableFacts();

// In LogbookSummary.mm.

/// The Summary's page: its blocks from the top, as high as they need; made once.
NSView *makeSummary();
/// Its blocks counted again, for the rows the table shows (by model row).
void fillSummary(const std::vector<bool> &shown);

// In LogbookAwards.mm.

/// The Awards' page: this log's awards and the chosen sites'; made once.
NSView *makeAwards();
/// Counted again for the rows the table shows (by model row); `refreshed` when the log changed. Sites whose answer is over a day
/// old are asked.
void fillAwards(const std::vector<bool> &shown, bool refreshed);

// In LogbookPanels.mm.

/// The Logbook's panels, in their buttons' order: Details, and the three of which one shows at a time.
enum PanelKind { kDetailsPanel, kMapPanel, kSummaryPanel, kAwardsPanel, kPanelKinds };
/// The column of panels at the table's right (the pane's sideView), made once, with the table.
void makePanels();
/// The panels show what the table shows and has chosen now: once, after this turn's changes. `counts`: Summary and Awards count
/// again though the rows shown are the same (the log refreshed); else only when they are others.
void panelsFollow(bool counts = false);
/// Whether a panel is on (tablePanels), and its name ("Details").
bool panelShown(PanelKind kind);
NSString *panelTitle(PanelKind kind);
/// A panel shown or hidden (its toolbar button); Map, Summary and Awards each in place of the other two.
void togglePanel(PanelKind kind);
/// A panel on, if it isn't, from its top (the rows' menu's Show in Details, Log Summary and Awards).
void showPanel(PanelKind kind);
/// Whether the panels belong where the table is: the Logbook view or the table's own window, not a console frame of Operating or
/// Activation (those have their own QSO Details and Static Map).
bool panelsHere();
/// The status bar's numbers for the whole log: "98 entities · 41 states · 22 zones · 7 modes · 12 bands · 2019–2026 · 64 KB" (none
/// that are 0), worked out once each time the log refreshes, in the panels' pass; "" where the panels don't belong (panelsHere) or
/// before it first runs.
std::string logNumbers();

// In LogbookRows.mm.

/// The rows' menu's items for managing QSOs, added to `menu` in the sheet's order: Edit in QSO Panel, Show in Details, Show on
/// World Map, Look Up (QRZ.com); Enrich ▸, Send Through Pipeline ▸, QSL ▸ Sent, Received, Requested, Upload ▸; Copy as ADIF,
/// Copy as CSV, Duplicate N
/// QSOs, Delete N QSOs…; Log Summary, Awards, World Map of These QSOs, Go to Record in the Editor. Each acts on what the menu took
/// as it opened (tableMenuChosen).
void addRowItems(NSMenu *menu);
/// The rows' menu opens over `chosen`: its items enabled for them (one row of the active log for Edit, the World Map and Go to; one
/// with a CALL for Look Up; the active log's rows for a write, Enrich and Upload), Duplicate and Delete named for how many.
void rowItemsFollow(const Chosen &chosen);
/// The rows the Logbook's toolbar acts on (hunt1): the chosen ones, else those shown when the search or the filters hide some;
/// none for the whole log, or when the table shows a log that isn't the active one.
std::vector<NSInteger> toolbarRows();
/// Enrich Log from `source` (an ADIFSource) for `rows`, Upload to `service` (an adif::UploadService) for them, and the World Map
/// of them alone: none means the whole log. Each is refused, and said, unless the table shows the active log.
void tableEnrich(long source, const std::vector<NSInteger> &rows);
/// Enrich's sources added to `menu` (QRZ.com…, HamQTH…, Country Data (offline)…; identifiers `prefix` + qrz, hamqth, country), each
/// opening Enrich Log for the rows `rows` gives as it is chosen: the rows' menu's Enrich ▸ and the toolbar's Enrich.
void addEnrichItems(NSMenu *menu, NSString *prefix, std::vector<NSInteger> (^rows)(void));
/// Send Through Pipeline: `rows` (none: the whole log) sent through Settings → Sync's pipeline `pipeline` (syncengine::sendLogged),
/// asked first with what its steps and destinations will do; refused, and said, unless the table shows the active log.
void tableSend(const std::string &pipeline, const std::vector<NSInteger> &rows);
/// Settings → Sync's pipelines added to `menu` (identifiers `prefix` + each pipeline's id; one that can't take QSOs shown off,
/// its tooltip saying why), then Sync Settings…: the rows' menu's Send Through Pipeline ▸ and the toolbar's Send.
void addSendItems(NSMenu *menu, NSString *prefix, std::vector<NSInteger> (^rows)(void));
void tableUpload(int service, const std::vector<NSInteger> &rows);
void tableWorldMapOf(const std::vector<NSInteger> &rows);
/// Renumber Serials… (Log Tools): STX counting from 1 in time order, each contest's apart (adif::renumberSerials), for the chosen
/// rows, else the rows shown; asked first, then one undo step.
void tableRenumberSerials();

// In LogbookFiles.mm.

/// Import's ADIF or ADX File… (`cabrillo` false) and Cabrillo File…: a file chosen, then Compare and Merge Logs with it, which shows
/// what it would add before it does and adds nothing twice. Refused unless the table shows the active log.
void tableImportFile(bool cabrillo);
/// What Export saves the rows shown as.
enum class ExportKind { adif, adx, kml };
/// Export's QSOs Shown as ADIF…, ADX… and KML…: the rows the table shows saved where the user chooses (KML: those with a place);
/// how it went in the status line.
void tableExportShown(ExportKind kind);

}  // namespace logtable::internal
