// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Log Table's toolbars (LogTableInternal.h): the Logbook view's, after the view switcher, and its own window's. Their items:
// the Log pop-up (the open logs, Recent, the local logbooks, New Log… and Open Log…), Import, Export and Log Tools, each its symbol
// over its name (HIG Toolbars: a label under each item where they are few). In a console frame the same menus are in its ⋯ menu.
// Every menu is filled as it opens, from the log and the table as they are then.
//
// Identifiers: log.view.toolbar, log.window.toolbar; log.toolbar.{log,import,export,enrich,send,tools}; their items log.log.*,
//              log.import.{adif,cabrillo,N}, log.export.*, log.enrich.{qrz,hamqth,country,all}, log.send.{<pipeline>,settings},
//              log.tools.*; the panel buttons log.toolbar.panels, its log.toolbar.{details,map,summary,awards}.
#import "Panels/LogTable/LogTableInternal.h"
#import "Foundation/L10n.h"
#import "Foundation/Observe.h"
#import "Foundation/SettingChanged.h"
#import "Foundation/Strings.h"
#import "Services/LocalDB.h"
#import "UI/Controls.h"
#import "UI/RecordsTable.h"
#import "Windowing/OfflineNight.h"
#import "Windowing/ViewSwitcher.h"
#include "adif_settings.h"
#include "adif_tools.h"

#include <algorithm>
#include <objc/runtime.h>

using namespace adifhost;
using namespace logtable::internal;

static NSToolbarItemIdentifier const kLogItem = @"log.toolbar.log";
static NSToolbarItemIdentifier const kImportItem = @"log.toolbar.import";
static NSToolbarItemIdentifier const kExportItem = @"log.toolbar.export";
static NSToolbarItemIdentifier const kEnrichItem = @"log.toolbar.enrich";
static NSToolbarItemIdentifier const kSendItem = @"log.toolbar.send";
static NSToolbarItemIdentifier const kToolsItem = @"log.toolbar.tools";
static NSToolbarItemIdentifier const kSwitchesItem = @"log.toolbar.switches";  // its buttons log.toolbar.{offline,night}
static NSToolbarItemIdentifier const kPanelsItem = @"log.toolbar.panels";  // its buttons log.toolbar.{details,map,summary,awards}

namespace {

enum class Menu { log, import, exportTo, enrich, send, tools };

constexpr size_t kRecentKept = 10;

// A log by its path: ADIF or ADX, by its extension.
bool isLog(const std::string &path) {
    if (isAdiPath(path)) return true;
    size_t dot = path.find_last_of('.');
    return dot != std::string::npos && path.find('/', dot) == std::string::npos && adif::equalsNoCase(path.substr(dot + 1), "adx");
}

// A log's name as the Log pop-up shows it: its file's, or a local logbook's ("Local: Field Day"); an untitled document's own.
NSString *nameOf(const std::string &path) {
    if (path.empty()) return ADIFString(documentName());
    NSString *file = ADIFString(path).lastPathComponent;
    if (localdb::isCopy(path)) return TF(@"Local: {name}", @{@"name" : file.stringByDeletingPathExtension});
    return file;
}

NSMenuItem *add(NSMenu *menu, NSString *title, NSString *ident, void (^block)(void)) {
    NSMenuItem *item = [menu addItemWithTitle:title action:nil keyEquivalent:@""];
    item.identifier = ident;
    if (block) ADIFBlockMenuItem(item, block);
    else item.enabled = NO;  // shown, not chosen
    return item;
}

// The table's chosen rows, while it shows the active log.
size_t chosenRows() {
    if (!table.w || table.buffer != buffer()) return 0;
    return [table.w.table selectedRows].size();
}

// With none chosen, the toolbar's menus act on the rows shown when the search or the filters hide some (hunt1): -1 when they hide
// none (the whole log), else how many show.
long shownOnly() {
    if (!table.w || table.buffer != buffer() || chosenRows()) return -1;
    const size_t n = [table.w.table shownRows].size();
    return n < table.recs.size() ? (long)n : -1;
}

// Bulk Edit or Shift QSO Times on the chosen rows; with none chosen, on the rows shown (chosen first), else the whole log.
void bulkEdit(bool shift) {
    if (shownOnly() > 0) [(NSTableView *)table.w.table.view.documentView selectAll:nil];
    openBulkEdit(shift, chosenRows() > 0);
}

void fill(Menu kind, NSMenu *menu);
void fillLog(NSMenu *menu);

}  // namespace

// Fills its menu as it opens (the menu holds its delegate weakly: the item or the menu keeps it).
@interface ADIFLogbookMenu : NSObject <NSMenuDelegate>
@property(nonatomic) Menu kind;
@end

@implementation ADIFLogbookMenu
- (void)menuNeedsUpdate:(NSMenu *)menu {
    fill(self.kind, menu);
}
@end

// The Log pop-up: a pull-down naming the log, its width following the name; its menu filled as it opens, after the name.
@interface ADIFLogPopUp : NSPopUpButton <NSMenuDelegate>
@property(nonatomic) NSLayoutConstraint *width;
@end

@implementation ADIFLogPopUp
- (void)menuNeedsUpdate:(NSMenu *)menu {
    while (menu.numberOfItems > 1) [menu removeItemAtIndex:1];
    fillLog(menu);
}
@end

namespace {

NSHashTable<ADIFLogPopUp *> *popUps() {
    static NSHashTable *all = [NSHashTable weakObjectsHashTable];
    return all;
}

void name(ADIFLogPopUp *pop) {
    NSString *title = nameOf(path());
    NSMenuItem *first = pop.menu.numberOfItems ? [pop.menu itemAtIndex:0] : nil;
    if (!first || ![first.title isEqualToString:title]) {
        if (!first) first = [pop.menu addItemWithTitle:title action:nil keyEquivalent:@""];
        first.title = title;
        first.image = [NSImage imageWithSystemSymbolName:@"doc.text" accessibilityDescription:nil];
    }
    // As wide as its name, within reason: a long name is cut in the middle (the pop-up's cell), the full name in its tooltip.
    NSDictionary *font = @{NSFontAttributeName : pop.font ?: [NSFont systemFontOfSize:NSFont.systemFontSize]};
    const CGFloat want = std::clamp<CGFloat>(std::ceil([title sizeWithAttributes:font].width) + 58, 120, 260);
    if (!pop.width) {
        pop.width = [pop.widthAnchor constraintEqualToConstant:want];
        pop.width.active = YES;
    } else if (pop.width.constant != want) {
        pop.width.constant = want;
    }
    pop.toolTip = TF(@"The log the table shows: {name}. Choose another open log, a recent one or a local logbook.",
                     @{@"name" : path().empty() ? title : ADIFString(path())});
}

ADIFLogPopUp *makePopUp() {
    ADIFLogPopUp *pop = [[ADIFLogPopUp alloc] initWithFrame:NSZeroRect pullsDown:YES];
    pop.identifier = kLogItem;
    pop.bezelStyle = NSBezelStyleToolbar;
    ((NSPopUpButtonCell *)pop.cell).lineBreakMode = NSLineBreakByTruncatingMiddle;
    pop.menu.autoenablesItems = NO;
    pop.menu.delegate = pop;
    pop.accessibilityLabel = T(@"Log");
    name(pop);
    [popUps() addObject:pop];
    return pop;
}

// A local logbook opened: its copy brought to the front when it is open already (written again, Nextpad++ would ask to reload it),
// else written from the database now and opened, read-only.
void openLogbook(const adif::db::Logbook &book) {
    const std::string copy = localdb::copyPath(book);
    bool known = false;
    std::vector<std::string> open = openFiles(&known);
    if (!copy.empty() && std::find(open.begin(), open.end(), copy) != open.end()) {
        openFile(copy, false);
        return;
    }
    std::string error;
    if (!localdb::writeCopy(book, &error)) return tableSay(ADIFString(error), 2);
    if (!openFile(copy, false)) tableSay(T(@"Nextpad++ did not open the log."), 2);
}

void fillLog(NSMenu *menu) {
    const std::string now = path();
    bool known = false;
    std::vector<std::string> open = openFiles(&known);
    [menu addItem:ui::menuHeading(T(@"Open Logs"))];
    size_t listed = 0;
    // Each block keeps its own copy: a block captures a reference variable as a reference, which outlives the loop.
    for (const std::string &each : open) {
        const std::string file = each;
        if (!isLog(file) && file != now) continue;
        NSMenuItem *item = add(menu, nameOf(file), @"log.log.open", ^{
            if (file != path()) openFile(file, false);
        });
        item.state = file == now ? NSControlStateValueOn : NSControlStateValueOff;
        item.toolTip = ADIFString(file);
        ++listed;
    }
    if (!listed) add(menu, now.empty() && !documentName().empty() ? nameOf(now) : T(@"No Log Open"), @"log.log.none", nil);

    // Recent: the logs the table showed last that aren't open now, newest first; Clear Menu, as a Mac app's Open Recent ends.
    NSMenuItem *recent = [menu addItemWithTitle:T(@"Recent Logs") action:nil keyEquivalent:@""];
    recent.identifier = @"log.log.recent";
    recent.submenu = [[NSMenu alloc] initWithTitle:T(@"Recent Logs")];
    recent.submenu.autoenablesItems = NO;
    size_t recents = 0;
    for (const std::string &each : settings::tableRecent.items()) {
        const std::string file = each;
        if (std::find(open.begin(), open.end(), file) != open.end() || ![NSFileManager.defaultManager fileExistsAtPath:ADIFString(file)])
            continue;
        add(recent.submenu, ADIFString(file).lastPathComponent, @"log.log.recent.file", ^{
            if (!openFile(file, false)) tableSay(T(@"Nextpad++ did not open the log."), 2);
        }).toolTip = ADIFString(file);
        ++recents;
    }
    if (recents) [recent.submenu addItem:NSMenuItem.separatorItem];
    NSMenuItem *clear = add(recent.submenu, T(@"Clear Menu"), @"log.log.recent.clear", ^{ settings::tableRecent.setItems({}); });
    clear.enabled = !settings::tableRecent.items().empty();

    // The local logbooks (Settings → Database), opened as read-only copies.
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItem:ui::menuHeading(T(@"Local Logbooks"))];
    std::vector<adif::db::Logbook> books = localdb::logbooks();
    for (const adif::db::Logbook &each : books) {
        const adif::db::Logbook book = each;
        NSString *title = TF(@"{name} ({qsos})", @{@"name" : ADIFString(book.name), @"qsos" : ADIFString(plural((size_t)book.qsos, "QSO"))});
        NSMenuItem *item = add(menu, title, @"log.log.local", ^{ openLogbook(book); });
        item.state = localdb::copyPath(book) == now ? NSControlStateValueOn : NSControlStateValueOff;
        item.toolTip = T(@"Opens a read-only copy of this logbook from Settings → Database.");
    }
    if (books.empty()) add(menu, T(@"None yet: make one in Settings → Database"), @"log.log.local.none", nil);

    [menu addItem:NSMenuItem.separatorItem];
    add(menu, T(@"New Log…"), @"log.log.new", ^{ tableNewFile(); });
    add(menu, T(@"Open Log…"), @"log.log.openfile", ^{ tableOpenFile(); });
}

void fillImport(NSMenu *menu) {
    const bool active = table.buffer == buffer();
    NSMenuItem *adif = add(menu, T(@"ADIF or ADX File…"), @"log.import.adif", ^{ tableImportFile(false); });
    adif.toolTip = T(@"QSOs from another log, through Compare and Merge Logs: what it adds is shown first, and nothing is added twice.");
    adif.enabled = active;
    NSMenuItem *cabrillo = add(menu, T(@"Cabrillo File…"), @"log.import.cabrillo", ^{ tableImportFile(true); });
    cabrillo.toolTip = T(@"A contest log's QSOs, through Compare and Merge Logs.");
    cabrillo.enabled = active;
    [menu addItem:NSMenuItem.separatorItem];
    std::vector<NSString *> names = familyNames(false);
    for (size_t i = 0; i < names.size(); ++i)
        add(menu, [T(names[i]) stringByAppendingString:@"…"], [NSString stringWithFormat:@"log.import.%zu", i], ^{ openFamily(false, (long)i); });
}

void fillExport(NSMenu *menu) {
    add(menu, T(@"QSOs Shown as CSV…"), @"log.export.shown.csv", ^{ tableExportCsv(); }).toolTip =
        T(@"The rows the table shows, in its columns, as a CSV file for Numbers or Excel.");
    add(menu, T(@"QSOs Shown as ADIF…"), @"log.export.shown.adif", ^{ tableExportShown(ExportKind::adif); }).toolTip =
        T(@"The rows the table shows, every field, as an ADIF file for another log or a QSL service.");
    add(menu, T(@"QSOs Shown as ADX…"), @"log.export.shown.adx", ^{ tableExportShown(ExportKind::adx); }).toolTip =
        T(@"The rows the table shows as ADX, ADIF's XML form.");
    add(menu, T(@"QSOs Shown as KML…"), @"log.export.shown.kml", ^{ tableExportShown(ExportKind::kml); }).toolTip =
        T(@"The rows the table shows as places for Google Earth: confirmed QSOs in green, the others in orange.");
    [menu addItem:NSMenuItem.separatorItem];
    std::vector<NSString *> names = familyNames(true);
    for (size_t i = 0; i < names.size(); ++i)
        add(menu, [T(names[i]) stringByAppendingString:@"…"], [NSString stringWithFormat:@"log.export.%zu", i], ^{ openFamily(true, (long)i); });
}

// Enrich: Enrich Log for the chosen rows, else the rows shown, else the whole log, from the source chosen; then Enrich Whole Log…
// (Enrich Log… as the menu bar opens it, from the source used last).
void fillEnrich(NSMenu *menu) {
    const size_t chosen = chosenRows();
    const long shown = shownOnly();
    const bool active = table.w && table.buffer == buffer();
    NSString *heading = chosen ? TP(@"Enrich {n} chosen row from", @"Enrich {n} chosen rows from", (long long)chosen)
                      : shown >= 0 ? TP(@"Enrich {n} row shown from", @"Enrich {n} rows shown from", (long long)shown)
                                   : T(@"Enrich the whole log from");
    add(menu, heading, @"log.enrich.heading", nil);
    addEnrichItems(menu, @"log.enrich.", ^{ return toolbarRows(); });
    for (NSMenuItem *item in menu.itemArray)  // the sources, for the active log's rows (none shown: nothing)
        if (![item.identifier isEqualToString:@"log.enrich.heading"]) item.enabled = active && shown != 0;
    [menu addItem:NSMenuItem.separatorItem];
    add(menu, T(@"Enrich Whole Log…"), @"log.enrich.all", ^{ openEnrichLog(); });
}

// Send: the chosen rows, else the rows shown, else the whole log, through a pipeline of Settings → Sync's, asked first; then Sync
// Settings….
void fillSend(NSMenu *menu) {
    const size_t chosen = chosenRows();
    const long shown = shownOnly();
    const bool active = table.w && table.buffer == buffer();
    NSString *heading = chosen ? TP(@"Send {n} chosen row through", @"Send {n} chosen rows through", (long long)chosen)
                      : shown >= 0 ? TP(@"Send {n} row shown through", @"Send {n} rows shown through", (long long)shown)
                                   : T(@"Send the whole log through");
    add(menu, heading, @"log.send.heading", nil);
    addSendItems(menu, @"log.send.", ^{ return toolbarRows(); });
    if (!active || shown == 0)  // the pipelines take the active log's rows (none shown: nothing)
        for (NSMenuItem *item in menu.itemArray)
            if (![item.identifier isEqualToString:@"log.send.settings"]) item.enabled = NO;
}

void fillTools(NSMenu *menu) {
    const size_t chosen = chosenRows();
    const long shown = shownOnly();
    add(menu, T(@"Check Log…"), @"log.tools.check", ^{ openCheckLog(); });
    add(menu, T(@"Find Incomplete QSOs"), @"log.tools.incomplete", ^{ findIncomplete(); });
    NSMenuItem *renumber = add(menu, T(@"Renumber Serials…"), @"log.tools.renumber", ^{ tableRenumberSerials(); });
    renumber.toolTip =
        T(@"Serial numbers (STX) counting from 1 in time order, each contest's apart: the chosen rows, else the rows shown.");
    renumber.enabled = shown != 0 && table.buffer == buffer();
    [menu addItem:NSMenuItem.separatorItem];
    // Bulk Edit and Shift QSO Times take the chosen rows, else the rows shown, else the whole log; none shown, nothing.
    NSString *bulk = chosen == 1  ? T(@"Bulk Edit 1 Row…")
                   : chosen       ? TF(@"Bulk Edit {n} Rows…", @{@"n" : [NSString stringWithFormat:@"%zu", chosen]})
                   : shown == 1   ? T(@"Bulk Edit 1 Row Shown…")
                   : shown > 1    ? TF(@"Bulk Edit {n} Rows Shown…", @{@"n" : [NSString stringWithFormat:@"%ld", shown]})
                                  : T(@"Bulk Edit…");
    add(menu, bulk, @"log.tools.bulk", ^{ bulkEdit(false); }).enabled = shown != 0;
    add(menu, T(@"Shift QSO Times…"), @"log.tools.shift", ^{ bulkEdit(true); }).enabled = shown != 0;
    add(menu, T(@"Remove Duplicates…"), @"log.tools.dupes", ^{ openRemoveDuplicates(); });
    add(menu, T(@"Sort & Organize…"), @"log.tools.organize", ^{ tableOrganize(); });
    add(menu, T(@"Compare and Merge Logs…"), @"log.tools.merge", ^{ openCompareLogs(); });
    [menu addItem:NSMenuItem.separatorItem];
    add(menu, T(@"Uploads & Confirmations…"), @"log.tools.uploads", ^{ openUploads(); });
    add(menu, T(@"Fix Field Lengths"), @"log.tools.lengths", ^{ fixLengths(); });
}

void fill(Menu kind, NSMenu *menu) {
    [menu removeAllItems];
    menu.autoenablesItems = NO;
    switch (kind) {
        case Menu::log: fillLog(menu); break;
        case Menu::import: fillImport(menu); break;
        case Menu::exportTo: fillExport(menu); break;
        case Menu::enrich: fillEnrich(menu); break;
        case Menu::send: fillSend(menu); break;
        case Menu::tools: fillTools(menu); break;
    }
}

// A menu filled as it opens, its delegate kept by it.
NSMenu *menuOf(Menu kind, NSString *title) {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:title];
    ADIFLogbookMenu *filler = [[ADIFLogbookMenu alloc] init];
    filler.kind = kind;
    menu.delegate = filler;
    objc_setAssociatedObject(menu, @selector(menuNeedsUpdate:), filler, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return menu;
}

struct MenuItemSpec {
    NSToolbarItemIdentifier ident;
    Menu kind;
    NSString *label, *symbol, *tip;
};

const MenuItemSpec kMenuItems[] = {
    {kImportItem, Menu::import, N(@"Import"), @"square.and.arrow.down", N(@"Import QSOs from a site or a file")},
    {kExportItem, Menu::exportTo, N(@"Export"), @"square.and.arrow.up", N(@"Export the QSOs shown, or the log")},
    {kEnrichItem, Menu::enrich, N(@"Enrich"), @"sparkles",
     N(@"Fill in names, QTHs, grids and zones from a callbook or the country data: the chosen rows, else the rows shown")},
    {kSendItem, Menu::send, N(@"Send"), @"paperplane",
     N(@"Send the chosen rows, else the rows shown, through one of Settings → Sync's pipelines, asked first")},
    {kToolsItem, Menu::tools, N(@"Log Tools"), @"wrench.and.screwdriver", N(@"Check, edit, sort and merge the log")},
};

}  // namespace

// Both toolbars' delegate: the same items, the view switcher leading the Logbook view's only.
@interface ADIFLogbookToolbar : NSObject <NSToolbarDelegate>
@property(nonatomic, readonly) NSToolbar *view, *own;
- (void)followPanels;
- (void)addLaterItems;
@end

@implementation ADIFLogbookToolbar {
    NSMutableArray<NSToolbarItemGroup *> *_panelButtons;  // each toolbar's
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    // The Logbook view's is the person's to arrange (HIG Toolbars: "consider letting people customize the toolbar"), kept by AppKit in
    // the host's defaults; the own window's, rarely used, keeps its items as they come.
    _panelButtons = [NSMutableArray array];
    _view = [self toolbarNamed:@"log.view.toolbar" customized:YES];
    _own = [self toolbarNamed:@"log.window.toolbar" customized:NO];
    return self;
}

// The panel buttons, as the Operating view's: a button each, any number lit, each lit while its panel shows (tablePanels), read
// again when it changes and as the toolbar validates; a click shows or hides the panel.
- (NSToolbarItemGroup *)panelButtons {
    static NSString *const symbols[kPanelKinds] = {@"list.bullet.rectangle", @"map", @"sum", @"rosette"};
    static NSString *const names[kPanelKinds] = {@"details", @"map", @"summary", @"awards"};
    NSMutableArray<NSImage *> *images = [NSMutableArray array];
    NSMutableArray<NSString *> *labels = [NSMutableArray array];
    for (int k = 0; k < kPanelKinds; ++k) {
        [labels addObject:panelTitle((PanelKind)k)];
        [images addObject:[NSImage imageWithSystemSymbolName:symbols[k] accessibilityDescription:labels.lastObject]];
    }
    NSToolbarItemGroup *group = [NSToolbarItemGroup groupWithItemIdentifier:kPanelsItem images:images
                                                              selectionMode:NSToolbarItemGroupSelectionModeSelectAny labels:labels
                                                                     target:self action:@selector(panelClicked:)];
    NSMutableArray<NSToolbarItem *> *buttons = [NSMutableArray array];
    for (int k = 0; k < kPanelKinds; ++k) {
        NSToolbarItem *button = [[NSToolbarItem alloc] initWithItemIdentifier:[@"log.toolbar." stringByAppendingString:names[k]]];
        button.image = images[(NSUInteger)k];
        button.label = labels[(NSUInteger)k];
        button.toolTip = TF(@"Show or hide {panel} at the table's right", @{@"panel" : labels[(NSUInteger)k]});
        [buttons addObject:button];
    }
    group.subitems = buttons;
    group.selectionMode = NSToolbarItemGroupSelectionModeSelectAny;
    group.controlRepresentation = NSToolbarItemGroupControlRepresentationExpanded;  // buttons or nothing, as Operating's
    group.label = T(@"Panels");
    group.paletteLabel = group.label;
    NSMenuItem *form = [[NSMenuItem alloc] initWithTitle:group.label action:nil keyEquivalent:@""];
    NSMenu *menu = [[NSMenu alloc] initWithTitle:group.label];
    for (int k = 0; k < kPanelKinds; ++k) {
        NSMenuItem *mi = [menu addItemWithTitle:labels[(NSUInteger)k] action:@selector(panelChosen:) keyEquivalent:@""];
        mi.target = self;
        mi.tag = k;
        mi.identifier = [@"log.toolbar.panels." stringByAppendingString:names[k]];
    }
    form.submenu = menu;
    group.menuFormRepresentation = form;
    [_panelButtons addObject:group];
    [self followPanels];
    return group;
}

- (void)followPanels {
    for (NSToolbarItemGroup *group in _panelButtons)
        for (NSInteger k = 0; k < kPanelKinds && k < (NSInteger)group.subitems.count; ++k) {
            const bool on = panelShown((PanelKind)k);
            if ([group isSelectedAtIndex:k] != on) [group setSelected:on atIndex:k];
        }
}

// A button clicked: AppKit has turned it on or off and sends the group's action, the group its sender and its selectedIndex the button
// clicked (as Operating's). Should the index name a button that still says what its panel does, the clicked one is the button that
// no longer does.
- (void)panelClicked:(id)sender {
    NSToolbarItemGroup *group = nil;
    for (NSToolbarItemGroup *g in _panelButtons)
        if (g == sender || [g.subitems containsObject:sender]) group = g;
    if (!group) return;
    const NSInteger count = std::min((NSInteger)kPanelKinds, (NSInteger)group.subitems.count);
    auto turned = [&](NSInteger i) { return i >= 0 && i < count && [group isSelectedAtIndex:i] != panelShown((PanelKind)i); };
    NSInteger clicked = sender == group ? group.selectedIndex : (NSInteger)[group.subitems indexOfObject:sender];
    for (NSInteger i = 0; !turned(clicked) && i < count; ++i)
        if (turned(i)) clicked = i;
    if (turned(clicked)) togglePanel((PanelKind)clicked);
    [self followPanels];
}

- (void)panelChosen:(NSMenuItem *)sender {
    togglePanel((PanelKind)sender.tag);
}

- (BOOL)validateMenuItem:(NSMenuItem *)item {
    if (item.action == @selector(panelChosen:))
        item.state = panelShown((PanelKind)item.tag) ? NSControlStateValueOn : NSControlStateValueOff;
    return YES;
}

- (BOOL)validateToolbarItem:(NSToolbarItem *)item {
    [self followPanels];
    return YES;
}

- (NSToolbar *)toolbarNamed:(NSToolbarIdentifier)identifier customized:(BOOL)customized {
    NSToolbar *t = [[NSToolbar alloc] initWithIdentifier:identifier];
    t.delegate = self;
    t.allowsUserCustomization = customized;
    t.autosavesConfiguration = customized;
    t.displayMode = NSToolbarDisplayModeIconAndLabel;  // its few items named (the owner's choice, 2026-12-25)
    return t;
}

- (NSArray<NSToolbarItemIdentifier> *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar {
    NSArray *items =
        @[ kLogItem, kImportItem, kExportItem, kEnrichItem, kSendItem, kToolsItem, NSToolbarFlexibleSpaceItemIdentifier,
           kSwitchesItem, kPanelsItem ];
    return toolbar == _view ? [@[ ADIFViewSwitcherItem ] arrayByAddingObjectsFromArray:items] : items;
}

- (NSArray<NSToolbarItemIdentifier> *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar {
    NSArray *items = @[
        kLogItem,    kImportItem, kExportItem, kEnrichItem, kSendItem, kToolsItem, kSwitchesItem, kPanelsItem,
        NSToolbarSpaceItemIdentifier, NSToolbarFlexibleSpaceItemIdentifier
    ];
    return toolbar == _view ? [@[ ADIFViewSwitcherItem ] arrayByAddingObjectsFromArray:items] : items;
}

// Offline and Night joined the default set on 2026-12-27: put once into an arrangement AppKit kept from before, before the panel
// buttons, and named in tableToolbarAdded so that one taken out later stays out (as the Map's, MapToolbar.mm).
- (void)addLaterItems {
    std::vector<std::string> added = settings::tableToolbarAdded.items();
    const std::string name = ADIFStd(kSwitchesItem);
    if (!_view.items.count || std::find(added.begin(), added.end(), name) != added.end()) return;
    NSArray<NSString *> *ids = [_view.items valueForKey:@"itemIdentifier"];
    if (![ids containsObject:kSwitchesItem]) {
        const NSUInteger panels = [ids indexOfObject:kPanelsItem];
        [_view insertItemWithItemIdentifier:kSwitchesItem atIndex:(NSInteger)(panels == NSNotFound ? ids.count : panels)];
    }
    added.push_back(name);
    settings::tableToolbarAdded.setItems(added);
}

// The view switcher stays first, where every view has it (13.0; before it, Customize Toolbar can't put anything in its place).
- (NSSet<NSToolbarItemIdentifier> *)toolbarImmovableItemIdentifiers:(NSToolbar *)toolbar {
    return toolbar == _view ? [NSSet setWithObject:ADIFViewSwitcherItem] : [NSSet set];
}

- (BOOL)toolbar:(NSToolbar *)toolbar itemIdentifier:(NSToolbarItemIdentifier)ident canBeInsertedAtIndex:(NSInteger)index {
    return toolbar != _view || index != 0;
}

- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar itemForItemIdentifier:(NSToolbarItemIdentifier)identifier willBeInsertedIntoToolbar:(BOOL)flag {
    if ([identifier isEqualToString:ADIFViewSwitcherItem]) return [ADIFViewSwitcher newItem];
    if ([identifier isEqualToString:kPanelsItem]) return [self panelButtons];
    if ([identifier isEqualToString:kSwitchesItem]) return [ADIFOfflineNight newItem:identifier prefix:@"log.toolbar."];
    if ([identifier isEqualToString:kLogItem]) {
        NSToolbarItem *item = [[NSToolbarItem alloc] initWithItemIdentifier:kLogItem];
        item.view = makePopUp();
        item.label = T(@"Log");
        item.paletteLabel = item.label;
        item.visibilityPriority = NSToolbarItemVisibilityPriorityHigh;
        // Its form in the overflow menu and as text only: Log ▸, the same menu.
        NSMenuItem *form = [[NSMenuItem alloc] initWithTitle:item.label action:nil keyEquivalent:@""];
        form.submenu = menuOf(Menu::log, item.label);
        item.menuFormRepresentation = form;
        return item;
    }
    for (const MenuItemSpec &spec : kMenuItems) {
        if (![identifier isEqualToString:spec.ident]) continue;
        NSMenuToolbarItem *item = [[NSMenuToolbarItem alloc] initWithItemIdentifier:spec.ident];
        item.label = T(spec.label);
        item.paletteLabel = item.label;
        item.toolTip = T(spec.tip);
        item.image = [NSImage imageWithSystemSymbolName:spec.symbol accessibilityDescription:item.label];
        item.menu = menuOf(spec.kind, item.label);
        return item;
    }
    return nil;
}

@end

namespace logtable::internal {

static ADIFLogbookToolbar *toolbars() {
    static ADIFLogbookToolbar *made = [[ADIFLogbookToolbar alloc] init];
    return made;
}

NSToolbar *logbookToolbar(bool own) {
    static bool observed = false;
    if (!observed) {  // the panel buttons lit as the panels are
        observed = true;
        ui::observe(ADIFSettingChangedNotification, nil, toolbars(), ^(NSNotification *note) {
            if (settings::changed(note, {&settings::tablePanels.spec})) [toolbars() followPanels];
        });
    }
    if (!own) dispatch_async(dispatch_get_main_queue(), ^{ [toolbars() addLaterItems]; });  // once the window has loaded what was kept
    return own ? toolbars().own : toolbars().view;
}

void addLogbookMenus(NSMenu *menu) {
    [menu addItem:NSMenuItem.separatorItem];
    const struct {
        Menu kind;
        NSString *title, *ident;
    } menus[] = {{Menu::log, N(@"Log"), @"log.menu.log"},
                 {Menu::import, N(@"Import"), @"log.menu.import"},
                 {Menu::exportTo, N(@"Export"), @"log.menu.export"},
                 {Menu::enrich, N(@"Enrich"), @"log.menu.enrich"},
                 {Menu::send, N(@"Send"), @"log.menu.send"},
                 {Menu::tools, N(@"Log Tools"), @"log.menu.tools"}};
    for (const auto &m : menus) {
        NSMenuItem *item = [menu addItemWithTitle:T(m.title) action:nil keyEquivalent:@""];
        item.identifier = m.ident;
        item.submenu = menuOf(m.kind, item.title);
    }
}

void followLog() {
    for (ADIFLogPopUp *pop in popUps()) name(pop);
    const std::string now = path();
    if (now.empty() || !isLog(now) || localdb::isCopy(now) || now.find('|') != std::string::npos) return;
    std::vector<std::string> recent = settings::tableRecent.items();
    if (!recent.empty() && recent.front() == now) return;  // as it was: nothing written
    recent.erase(std::remove(recent.begin(), recent.end(), now), recent.end());
    recent.insert(recent.begin(), now);
    if (recent.size() > kRecentKept) recent.resize(kRecentKept);
    settings::tableRecent.setItems(recent);
}

}  // namespace logtable::internal
