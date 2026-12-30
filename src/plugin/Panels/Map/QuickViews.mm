// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Map's Quick Views, the sidebar's first card: a row each, one chosen at a time. History's (the whole log, or one layer: what
// you worked on it, among all of it), then your own (Save View...). On the Air the card is the hunt (Services/Hunt.h: its ticks and
// Needed, the Spots panel's too), then your own views, each keeping the hunt it was saved with. Its parts: the rows' table
// (ADIFQuickViews), the built-in views and an old view's lens, your own views, the rows filled and the hunt shown, a view chosen
// (interface in MapInternal.h).
//
// Settings:     mapQuickView, mapUserViews (your own, as JSON) (stored keys: never renamed).
// Identifiers:  map.views.saving (Save View...'s popover), map.views.name, map.views.saveok.
// See:          docs/reference/map.md, "The Interactive Map".
#import "Panels/Map/MapInternal.h"
#import "Foundation/L10n.h"
#import "Panels/Map/MapView.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "UI/Controls.h"
#import "UI/Presenting.h"
#include "adif_world.h"

#include <algorithm>
#include <map>
#include <set>

using namespace adifhost;

using namespace mapview;

#pragma mark - The table

@implementation ADIFQuickViews
- (NSInteger)numberOfRowsInTableView:(NSTableView *)t {
    return (NSInteger)_rows.size();
}
- (NSView *)tableView:(NSTableView *)t viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    NSTableCellView *cell = [t makeViewWithIdentifier:@"quick" owner:self];
    NSTextField *count = nil;
    if (!cell) {
        cell = [[NSTableCellView alloc] initWithFrame:NSZeroRect];
        cell.identifier = @"quick";
        NSImageView *icon = [[NSImageView alloc] initWithFrame:NSZeroRect];
        icon.imageScaling = NSImageScaleProportionallyDown;
        NSTextField *title = [NSTextField labelWithString:@""];
        title.lineBreakMode = NSLineBreakByTruncatingTail;
        [title setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
        count = [NSTextField labelWithString:@""];
        count.identifier = @"count";
        count.alignment = NSTextAlignmentRight;
        count.font = theme::digits(NSFont.smallSystemFontSize, NSFontWeightRegular);
        count.textColor = theme::faint();
        [count setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
        for (NSView *v in @[ icon, title, count ]) {
            v.translatesAutoresizingMaskIntoConstraints = NO;
            [cell addSubview:v];
        }
        cell.imageView = icon;
        cell.textField = title;
        [NSLayoutConstraint activateConstraints:@[
            [icon.leadingAnchor constraintEqualToAnchor:cell.leadingAnchor constant:2],
            [icon.centerYAnchor constraintEqualToAnchor:cell.centerYAnchor],
            [icon.widthAnchor constraintEqualToConstant:16],
            [icon.heightAnchor constraintEqualToConstant:16],
            [title.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:7],
            [title.centerYAnchor constraintEqualToAnchor:cell.centerYAnchor],
            [title.trailingAnchor constraintLessThanOrEqualToAnchor:count.leadingAnchor constant:-6],
            [count.trailingAnchor constraintEqualToAnchor:cell.trailingAnchor constant:-4],
            [count.centerYAnchor constraintEqualToAnchor:cell.centerYAnchor],
        ]];
    }
    for (NSView *v in cell.subviews)
        if ([v.identifier isEqualToString:@"count"]) count = (NSTextField *)v;
    if ((size_t)row >= _rows.size()) return cell;
    const ADIFQuickRow &r = _rows[(size_t)row];
    cell.imageView.image = r.symbol ? [NSImage imageWithSystemSymbolName:r.symbol accessibilityDescription:nil] : nil;
    cell.imageView.contentTintColor = r.colour ? [NSColor colorWithSRGBRed:((r.colour >> 16) & 255) / 255.0
                                                                     green:((r.colour >> 8) & 255) / 255.0
                                                                      blue:(r.colour & 255) / 255.0
                                                                     alpha:1]
                                               : theme::faint();
    cell.textField.stringValue = ADIFString(r.title);
    count.stringValue = ADIFString(r.count);
    cell.toolTip = ADIFString(r.tip);
    return cell;
}
- (void)tableViewSelectionDidChange:(NSNotification *)n {
    NSTableView *t = n.object;
    if (!_filling && self.onChoose && t.selectedRow >= 0) self.onChoose(t.selectedRow);
}
@end

namespace map {

#pragma mark - The built-in views

const HistoryView kHistoryViews[] = {
    {N_("All QSOs"), @"list.bullet", -1, N_("The log as it first shows: worked grid squares, DXCC entities and POTA parks")},
    {N_("Needs confirmation"), @"envelope.badge", -3,
     N_("The QSOs not yet confirmed (by card, LoTW or eQSL), with the grid squares, DXCC entities and POTA parks they reached")},
    {N_("Grid squares"), @"square.grid.3x3", kLayerSquares, N_("The grid squares you worked, in the grid")},
    {N_("DXCC entities"), @"globe", kLayerCountries, N_("The DXCC entities you worked, among every country")},
    {N_("US states"), @"map", kLayerStates, N_("The US states you worked, among all 50")},
    {N_("US counties"), @"map", kLayerCounties, N_("The US counties you worked, among them all")},
    {N_("CQ zones"), @"circle.grid.cross", kLayerCq, N_("The CQ zones you worked, among all 40")},
    {N_("ITU zones"), @"circle.grid.cross", kLayerItu, N_("The ITU zones you worked, among all 90")},
    {N_("POTA parks"), @"leaf", kLayerPota, N_("The POTA parks you hunted and activated, among the others")},
    {N_("IOTA groups"), @"drop", kLayerIota, N_("The IOTA groups you worked, among them all")},
    {N_("Contacts"), @"mappin.and.ellipse", -2, N_("Each contact at its own place, with a line to it")},
};

const int kOnAirFirstOwn = 9;

adif::hunt::Hunt huntOfLens(int lens) {
    using namespace adif::hunt;
    switch (lens) {
        case 1:  // Needed on its band
        case 2:  // New DXCC
        case 3:  // New band
        case 4: return {0, Needed::Only};  // New mode
        case 5: return {kPota, Needed::Only};  // New POTA parks
        case 6: return {kPota, Needed::All};   // POTA activators
        case 7: return {kWatch, Needed::All};  // My watch list
        default: return {0, Needed::All};      // All spots, Worked before
    }
}

int historyViewOf(int layer) {
    for (size_t i = 0; i < std::size(kHistoryViews); ++i)
        if (kHistoryViews[i].layer == layer) return (int)i;
    return -1;
}

// Item 2 of the Confirmed menu is Not confirmed. Only what Needs confirmation set is undone (mw.viewSetConfirmed), to item 0, All
// QSOs, not to what was chosen before.
void applyViewFilters() {
    int v = quickView();
    bool needs = !onAir() && v >= 0 && (size_t)v < std::size(kHistoryViews) && kHistoryViews[v].layer == -3;
    if (needs && !mw.viewSetConfirmed) {
        [mw.confirmed selectItemAtIndex:2];
        mw.viewSetConfirmed = true;
    } else if (!needs && mw.viewSetConfirmed) {
        [mw.confirmed selectItemAtIndex:0];
        mw.viewSetConfirmed = false;
    }
}

#pragma mark - Your own views

// Save View... keeps a workflow's layers, colours and filters as they are, and On the Air which spots, in mapUserViews (JSON: name, wf,
// lens, values by setting, and the filter bar's band, mode, dates and confirmation).

NSArray<NSDictionary *> *userViews() {
    NSData *d = [ADIFString(settings::mapUserViews.get()) dataUsingEncoding:NSUTF8StringEncoding];
    id v = d.length ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
    NSMutableArray *out = [NSMutableArray array];
    for (id item in [v isKindOfClass:NSArray.class] ? (NSArray *)v : @[])
        if ([item isKindOfClass:NSDictionary.class] && [item[@"name"] isKindOfClass:NSString.class] &&
            [item[@"values"] isKindOfClass:NSDictionary.class])
            [out addObject:item];
    return out;
}

void saveUserViews(NSArray *views) {
    NSData *d = [NSJSONSerialization dataWithJSONObject:views options:0 error:nil];
    settings::mapUserViews.set(d ? ADIFStd([[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding]) : "");
}

// Where the workflow's views of your own start among the kept rows (mapQuickView), and among the table's: On the Air's table lists only
// yours, from its first row, but they are kept from kOnAirFirstOwn.
static size_t builtinViews() { return onAir() ? (size_t)kOnAirFirstOwn : std::size(kHistoryViews); }
static size_t builtinRows() { return onAir() ? 0 : std::size(kHistoryViews); }
static NSInteger rowOfView(int view) { return onAir() ? view - kOnAirFirstOwn : view; }
static int viewOfRow(NSInteger row) { return onAir() ? (int)row + kOnAirFirstOwn : (int)row; }

// This workflow's own views, each with its place in mapUserViews.
static std::vector<std::pair<NSUInteger, NSDictionary *>> viewsHere() {
    std::vector<std::pair<NSUInteger, NSDictionary *>> out;
    NSArray<NSDictionary *> *all = userViews();
    for (NSUInteger i = 0; i < all.count; ++i)
        if ([all[i][@"wf"] respondsToSelector:@selector(intValue)] && [all[i][@"wf"] intValue] == workflow()) out.emplace_back(i, all[i]);
    return out;
}

// The hunt a view of yours was saved with (On the Air): its ticks and Needed, or an older view's lens and program.
static adif::hunt::Hunt huntOfView(NSDictionary *v) {
    if ([v[@"hunt"] isKindOfClass:NSString.class]) {
        adif::hunt::Hunt h;
        h.ticks = adif::hunt::readTicks(ADIFStd(v[@"hunt"]));
        h.needed = adif::hunt::readNeeded([v[@"needed"] isKindOfClass:NSString.class] ? ADIFStd(v[@"needed"]) : "");
        return h;
    }
    id lens = v[@"lens"];
    adif::hunt::Hunt h = huntOfLens([lens respondsToSelector:@selector(intValue)] ? [lens intValue] : 0);
    id program = [v[@"values"] isKindOfClass:NSDictionary.class] ? v[@"values"][ADIFString(settings::mapSpotsProgram.key())] : nil;
    if ([program isKindOfClass:NSString.class] && [(NSString *)program length])
        h.ticks |= [program isEqualToString:@"-"] ? adif::hunt::kDx : adif::hunt::readTicks(ADIFStd(program));
    return h;
}

// The view as it is now, kept under `name`; chosen.
static void saveViewAs(NSString *name) {
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    for (const std::string &k : workflowKeys())
        if (k != settings::mapQuickView.key()) values[ADIFString(k)] = ADIFString(settings::textNamed(k));
    // Then what a view keeps besides the workflow's own (adif_settings.h, kKeptByView): More Filters' and the dates'.
    for (const settings::Spec *k : settings::inGroup(settings::kKeptByView)) values[@(k->key)] = ADIFString(settings::textOf(*k));
    adif::hunt::Hunt hunt = hunt::current();
    NSDictionary *view = @{
        @"name" : name, @"wf" : @(workflow()), @"hunt" : ADIFString(adif::hunt::ticksText(onAir() ? hunt.ticks : 0)),
        @"needed" : @(adif::hunt::neededText(onAir() ? hunt.needed : adif::hunt::Needed::All)), @"values" : values,
        @"band" : mw.band.indexOfSelectedItem > 0 ? mw.band.titleOfSelectedItem : @"",
        @"mode" : mw.mode.indexOfSelectedItem > 0 ? mw.mode.titleOfSelectedItem : @"", @"modeGroup" : @(modeGroupNow()),
        @"dates" : @(std::min<NSInteger>(mw.dates.indexOfSelectedItem, 4)),
        @"year" : mw.dates.indexOfSelectedItem > 4 ? mw.dates.titleOfSelectedItem : @"",
        @"confirmed" : @(mw.confirmed.indexOfSelectedItem)
    };
    NSMutableArray *all = [userViews() mutableCopy];
    [all addObject:view];
    saveUserViews(all);
    settings::mapQuickView.set(builtinViews() + viewsHere().size() - 1);
    mw.viewSetConfirmed = false;
    fillQuickViews();
}

// One of yours chosen: its settings back, then the controls and the map.
static void applyUserView(NSDictionary *v) {
    NSDictionary *values = v[@"values"];
    std::vector<std::string> keys = workflowKeys();  // an older view's others (its program) are the hunt's now
    for (id k in values)
        if ([k isKindOfClass:NSString.class] && [values[k] isKindOfClass:NSString.class] &&
            std::find(keys.begin(), keys.end(), ADIFStd(k)) != keys.end())
            settings::setTextNamed(ADIFStd(k), ADIFStd(values[k]));
    auto pick = [](NSPopUpButton *p, id title) {
        NSString *t = [title isKindOfClass:NSString.class] ? title : @"";
        if (t.length && ![p itemWithTitle:t]) [p addItemWithTitle:t];
        if (t.length) [p selectItemWithTitle:t];
        else [p selectItemAtIndex:0];
    };
    pick(mw.band, v[@"band"]);
    pick(mw.mode, v[@"mode"]);
    if ([v[@"year"] isKindOfClass:NSString.class] && [(NSString *)v[@"year"] length] && [mw.dates itemWithTitle:v[@"year"]])
        [mw.dates selectItemWithTitle:v[@"year"]];
    else [mw.dates selectItemAtIndex:std::clamp([v[@"dates"] respondsToSelector:@selector(intValue)] ? [v[@"dates"] intValue] : 0, 0, 4)];
    [mw.confirmed selectItemAtIndex:std::clamp([v[@"confirmed"] respondsToSelector:@selector(intValue)] ? [v[@"confirmed"] intValue] : 0, 0, 6)];
    mw.viewSetConfirmed = false;
    if (mw.filterPopover) fillPlaceControls();
    mw.applyingView = true;
    hunt::setBand(mw.band.indexOfSelectedItem > 0 ? ADIFStd(mw.band.titleOfSelectedItem) : "");  // one band everywhere
    const int group = [v[@"modeGroup"] respondsToSelector:@selector(intValue)] ? std::clamp([v[@"modeGroup"] intValue], -1, 2) : -1;
    if (onAir()) {  // the hunt it was saved with, the Spots panel's too
        adif::hunt::Hunt h = huntOfView(v);
        hunt::setTicks(h.ticks);
        hunt::setNeeded(h.needed);
        hunt::setModeGroup(group);
    } else {
        mw.historyModeGroup = group;
    }
    syncControls();
    mw.applyingView = false;
}

void addOwnViews(NSMenu *menu) {
    const std::vector<std::pair<NSUInteger, NSDictionary *>> mine = viewsHere();
    if (mine.empty()) return;
    [menu addItem:NSMenuItem.separatorItem];
    for (size_t i = 0; i < mine.size(); ++i) {
        NSMenuItem *item = [menu addItemWithTitle:mine[i].second[@"name"] action:nil keyEquivalent:@""];
        item.identifier = @"map.menu.view.own";
        const int view = (int)(builtinViews() + i);
        item.state = quickView() == view ? NSControlStateValueOn : NSControlStateValueOff;
        ADIFBlockMenuItem(item, ^{
            chooseQuickView(rowOfView(view));
            fillQuickViews();
        });
    }
}

void showSaveView(NSView *anchor) {
    if (!mw.saveViewPopover) {
        mw.saveViewName = ADIFTextField(@"Name, e.g. Evening on 40m", 220);
        mw.saveViewName.identifier = @"map.views.name";
        NSButton *save = [NSButton buttonWithTitle:T(@"Save") target:nil action:nil];
        save.identifier = @"map.views.saveok";
        save.keyEquivalent = @"\r";
        ADIFOnAction(save, ^{
            NSString *name = [mw.saveViewName.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            if (!name.length) return;
            saveViewAs(name);
            [mw.saveViewPopover close];
        });
        NSTextField *help = [NSTextField wrappingLabelWithString:T(@"A Quick View of your own, in this workflow: the layers, colours and filters as "
                                                                   @"they are now, and On the Air the hunt.")];
        help.font = theme::small();
        help.textColor = theme::faint();
        NSStackView *line = [NSStackView stackViewWithViews:@[ mw.saveViewName, save ]];
        line.spacing = 8;
        NSStackView *stack = [NSStackView stackViewWithViews:@[ help, line ]];
        stack.orientation = NSUserInterfaceLayoutOrientationVertical;
        stack.alignment = NSLayoutAttributeLeading;
        stack.spacing = 10;
        stack.edgeInsets = NSEdgeInsetsMake(14, 14, 14, 14);
        stack.identifier = @"map.views.saving";
        [help.widthAnchor constraintEqualToAnchor:line.widthAnchor].active = YES;
        mw.saveViewPopover = ui::popover(NSPopoverBehaviorTransient, stack);
    }
    mw.saveViewName.stringValue = @"";
    [mw.saveViewPopover showRelativeToRect:anchorFor(anchor).bounds ofView:anchorFor(anchor) preferredEdge:NSRectEdgeMaxX];
}

void fillViewsMenu(NSMenu *menu) {
    [menu removeAllItems];
    NSInteger row = mw.quickTable.clickedRow >= 0 ? mw.quickTable.clickedRow : mw.quickTable.selectedRow;
    std::vector<std::pair<NSUInteger, NSDictionary *>> mine = viewsHere();
    if (row < (NSInteger)builtinRows() || (size_t)(row - (NSInteger)builtinRows()) >= mine.size()) {
        [menu addItemWithTitle:T(@"Save View… keeps yours here") action:nil keyEquivalent:@""].enabled = NO;
        return;
    }
    NSUInteger at = mine[(size_t)(row - (NSInteger)builtinRows())].first;
    NSString *name = mine[(size_t)(row - (NSInteger)builtinRows())].second[@"name"];
    NSMenuItem *remove = [menu addItemWithTitle:TF(@"Remove \u201C{name}\u201D", @{@"name" : name}) action:nil keyEquivalent:@""];
    int removed = viewOfRow(row);
    ADIFBlockMenuItem(remove, ^{
        NSMutableArray *all = [userViews() mutableCopy];
        if (at < all.count) [all removeObjectAtIndex:at];
        saveUserViews(all);
        int chosen = quickView();
        if (chosen == removed) settings::mapQuickView.set(onAir() ? 0 : -1);
        else if (chosen > removed) settings::mapQuickView.set(chosen - 1);
        fillQuickViews();
        if (onAir()) refreshSpots();
    });
}

#pragma mark - The rows and the hunt shown, and a view chosen

void fillHunt() {
    if (!mw.huntBox) return;
    bool air = onAir();
    mw.huntBox.hidden = !air;
    [mw.sectionCards[@"views"].header rename:air ? N(@"Hunt") : N(@"Quick Views")];
    if (!air) return;
    adif::hunt::Hunt h = hunt::current();
    bool activating = hunt::context().activating;
    for (auto &[tick, box] : mw.huntTicks) {
        box.state = (h.ticks & tick) ? NSControlStateValueOn : NSControlStateValueOff;
        if (tick == adif::hunt::kParkToPark) box.enabled = activating;
    }
    mw.huntNeeded.selectedSegment = (NSInteger)h.needed;
}

void huntChanged() {
    if (!mw.host) return;
    // The band: the Spots panel's strip chose it (added to the pop-up if the log has none on it).
    NSString *band = ADIFString(hunt::band());
    NSInteger at = 0;
    for (NSInteger i = 1; band.length && i < mw.band.numberOfItems; ++i)
        if ([[mw.band itemAtIndex:i].title caseInsensitiveCompare:band] == NSOrderedSame) at = i;
    if (band.length && at == 0) {
        [mw.band addItemWithTitle:band];
        at = mw.band.numberOfItems - 1;
    }
    bool bandChanged = at != mw.band.indexOfSelectedItem;
    if (bandChanged) [mw.band selectItemAtIndex:at];
    // A view of yours whose hunt is no longer the one in force: the hunt alone, as ticked.
    int v = quickView();
    if (onAir() && v >= kOnAirFirstOwn && !mw.applyingView) {
        std::vector<std::pair<NSUInteger, NSDictionary *>> mine = viewsHere();
        adif::hunt::Hunt now = hunt::current(), saved = (size_t)(v - kOnAirFirstOwn) < mine.size()
                                                            ? huntOfView(mine[(size_t)(v - kOnAirFirstOwn)].second)
                                                            : adif::hunt::Hunt{};
        if (saved.ticks != now.ticks || saved.needed != now.needed) {
            settings::mapQuickView.set(0);
            fillQuickViews();
        }
    }
    fillHunt();
    followModeAndSwitches();
    const bool modeChanged = onAir() && hunt::modeGroup() != mw.modeGroupUsed;  // the hunt's Mode, the toolbar's in On the Air
    if (bandChanged || modeChanged) refresh();  // the QSOs and the spots on the band, in the mode
    else if (onAir()) refreshSpots();
}

void fillQuickViews() {
    if (!mw.quickTable) return;
    std::vector<ADIFQuickRow> rows;
    if (!onAir()) {
        for (const HistoryView &v : kHistoryViews) {
            ADIFQuickRow r;
            r.title = tr(v.title), r.symbol = v.symbol;
            size_t worked = 0, confirmed = 0;
            if (v.layer == -1) {
                worked = mw.data.qsos.size();
                for (const adif::MapQso &q : mw.data.qsos) confirmed += q.confirmed;
            } else if (v.layer == -3) {
                for (const adif::MapQso &q : mw.data.qsos) worked += !q.confirmed;
            } else if (v.layer == -2) {
                worked = mw.view.contacts.size();
            } else if (v.layer == kLayerSquares) {
                worked = mw.data.squares.size();
                for (const adif::MapSquare &sq : mw.data.squares) confirmed += sq.confirmed;
            } else if (v.layer == kLayerCountries) {
                worked = mw.dxcc.size();
                for (const ADIFMapEntity &e : mw.dxcc) confirmed += e.confirmed;
            } else {
                std::pair<size_t, size_t> c = [mw.view workedCount:v.layer];
                worked = c.first, confirmed = c.second;
            }
            r.count = ADIFCount(worked);
            r.tip = tr(v.tip) + (v.layer == -2 || v.layer == -3 ? ""
                                                                : "\n" + trf("{worked} worked, {confirmed} confirmed",
                                                                              {{"worked", ADIFCount(worked)}, {"confirmed", ADIFCount(confirmed)}}));
            rows.push_back(r);
        }
    }
    for (const auto &[index, v] : viewsHere()) {  // yours, after them (On the Air, after the hunt)
        ADIFQuickRow r;
        r.title = ADIFStd(v[@"name"]), r.symbol = @"bookmark";
        r.tip = tr("Your own view: the layers, colours and filters as you saved them (right-click to remove it)");
        rows.push_back(r);
    }
    fillHunt();
    mw.quickRows.filling = YES;
    mw.quickRows.rows = rows;
    [mw.quickTable reloadData];
    NSInteger chosen = rowOfView(quickView());
    if (chosen >= 0 && (size_t)chosen < rows.size())
        [mw.quickTable selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)chosen] byExtendingSelection:NO];
    else [mw.quickTable deselectAll:nil];
    mw.quickHeight.constant = rows.size() * (mw.quickTable.rowHeight + mw.quickTable.intercellSpacing.height) + 12;  // and the list's own margins
    mw.quickRows.filling = NO;
}

// History: the view's layer alone, with All and Labels on (All QSOs and Needs confirmation: squares, countries and parks, All as
// at first; Contacts: no layer, the contacts and their lines).
void chooseQuickView(NSInteger row) {
    int view = viewOfRow(row);
    settings::mapQuickView.set(view);
    if (view >= (int)builtinViews()) {  // one of yours
        std::vector<std::pair<NSUInteger, NSDictionary *>> mine = viewsHere();
        if ((size_t)(view - (int)builtinViews()) < mine.size()) applyUserView(mine[(size_t)(view - (int)builtinViews())].second);
        return;
    }
    if (onAir()) return refreshSpots();
    if (row < 0 || (size_t)row >= sizeof kHistoryViews / sizeof kHistoryViews[0]) return;
    const HistoryView &v = kHistoryViews[row];
    for (const MapLayerSpec &l : mapLayers()) {
        if (!l.showSetting || l.boxes != LayerBoxes::WorkedAllLabels) continue;  // a layer with Worked: not the cities, nor the spots
        bool focus = v.layer == -1 || v.layer == -3 ? l.id == kLayerSquares || l.id == kLayerCountries || l.id == kLayerPota : l.id == v.layer;
        l.showSetting->set(focus);
        if (l.overlaySetting) l.overlaySetting->set(focus && v.layer >= 0 ? true : l.overlaySetting->byDefault());
        if (focus && l.labelsSetting) l.labelsSetting->set(true);
    }
    settings::mapContacts.set(v.layer == -2);
    settings::mapPaths.set(v.layer == -2);
    mw.applyingView = true;
    syncControls();
    mw.applyingView = false;
}

}  // namespace map
