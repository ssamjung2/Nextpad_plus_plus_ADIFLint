// Quick Views: History's layers, Live's kinds of spots, and your own (Save View...).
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

// ── Quick Views ──

// History's: the whole log, or one layer: what you worked on it, among all of it.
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

// Live's: which of the spots show, by what they mean for the log.
const LiveView kLiveViews[] = {
    {N_("All spots"), @"antenna.radiowaves.left.and.right", N_("Every station spotted now, as the spots' own filters allow")},
    {N_("Needed on its band"), @"sparkles", N_("Stations in a DXCC entity you haven't worked on their band: a new DXCC or a new band")},
    {N_("New DXCC"), @"star.circle", N_("Stations in a DXCC entity you haven't worked")},
    {N_("New band"), @"plus.circle", N_("Stations in an entity you worked, but not on this band")},
    {N_("New mode"), @"plus.circle", N_("Stations in an entity you worked on this band, but not in this mode (CW, phone or data)")},
    {N_("New POTA parks"), @"leaf", N_("POTA activators at parks you haven't worked")},
    {N_("POTA activators"), @"leaf", N_("Every POTA activator spotted")},
    {N_("My watch list"), @"star", N_("The calls, references and DXCC entities you watch, when spotted (Watch List... in Spots)")},
    {N_("Worked before"), @"checkmark.circle", N_("Stations whose entity you worked on this band and mode already")},
};
const size_t kLiveViewCount = sizeof kLiveViews / sizeof kLiveViews[0];
static_assert(kLiveViewCount == sizeof mw.lensCounts / sizeof mw.lensCounts[0], "a count for each of Live's views");
const int kWatchView = 7;  // My watch list

// Whether a spotted station belongs in one of Live's views.
bool inLens(int lens, const adif::Spot &sp, const adif::SpotStatus &st, bool watched) {
    switch (lens) {
        case 1: return !sp.heardMe && (st.need == adif::SpotNeed::NewDxcc || st.need == adif::SpotNeed::NewBand);
        case 2: return !sp.heardMe && st.need == adif::SpotNeed::NewDxcc;
        case 3: return !sp.heardMe && st.need == adif::SpotNeed::NewBand;
        case 4: return !sp.heardMe && st.need == adif::SpotNeed::NewMode;
        case 5: return mapview::potaSpot(sp) && st.newPark;
        case 6: return mapview::potaSpot(sp);
        case kWatchView: return watched;
        case 8: return !sp.heardMe && (st.need == adif::SpotNeed::Worked || st.need == adif::SpotNeed::Confirmed);
        default: return true;
    }
}

// History's Quick View for a layer (its row), -1 when none.
int historyViewOf(int layer) {
    for (size_t i = 0; i < std::size(kHistoryViews); ++i)
        if (kHistoryViews[i].layer == layer) return (int)i;
    return -1;
}

// History's Needs confirmation sets the Confirmed menu to Not confirmed; another view, or Live,
// puts it back as it was.
void applyViewFilters() {
    int v = quickView();
    bool needs = !live() && v >= 0 && (size_t)v < std::size(kHistoryViews) && kHistoryViews[v].layer == -3;
    if (needs && !mw.viewSetConfirmed) {
        [mw.confirmed selectItemAtIndex:2];
        mw.viewSetConfirmed = true;
    } else if (!needs && mw.viewSetConfirmed) {
        [mw.confirmed selectItemAtIndex:0];
        mw.viewSetConfirmed = false;
    }
}

std::string grouped(size_t n) { return ADIFStd([NSNumberFormatter localizedStringFromNumber:@(n) numberStyle:NSNumberFormatterDecimalStyle]); }

// ── Your own Quick Views (Save View...): a workflow's layers, colours and filters as they were,
// and in Live which spots; kept in mapUserViews (JSON: name, wf, lens, values by setting, and the
// toolbar's band, mode, dates and confirmation) ──

// The settings a view keeps besides the workflow's own (workflowKeys): More Filters' and the dates'.
const settings::Key *const kViewFilters[] = {&settings::mapFilterContinents, &settings::mapFilterDxcc,   &settings::mapFilterCq,
                                             &settings::mapFilterItu,        &settings::mapFilterStates, &settings::mapFilterCounties,
                                             &settings::mapFilterRegions,    &settings::mapFilterPota,   &settings::mapFilterWithinKm,
                                             &settings::mapFilterRecords,    &settings::mapFilterParks,  &settings::mapDateFrom,
                                             &settings::mapDateTo};

NSArray<NSDictionary *> *userViews() {
    NSData *d = [ADIFString(settings::mapUserViews.get()) dataUsingEncoding:NSUTF8StringEncoding];
    id v = d.length ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
    NSMutableArray *out = [NSMutableArray array];
    for (id item in [v isKindOfClass:NSArray.class] ? (NSArray *)v : @[])
        if ([item isKindOfClass:NSDictionary.class] && [item[@"name"] isKindOfClass:NSString.class] && [item[@"values"] isKindOfClass:NSDictionary.class])
            [out addObject:item];
    return out;
}

void saveUserViews(NSArray *views) {
    NSData *d = [NSJSONSerialization dataWithJSONObject:views options:0 error:nil];
    settings::mapUserViews.set(d ? ADIFStd([[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding]) : "");
}

size_t builtinViews() { return live() ? kLiveViewCount : std::size(kHistoryViews); }

// This workflow's own views, each with its place in mapUserViews.
std::vector<std::pair<NSUInteger, NSDictionary *>> viewsHere() {
    std::vector<std::pair<NSUInteger, NSDictionary *>> out;
    NSArray<NSDictionary *> *all = userViews();
    for (NSUInteger i = 0; i < all.count; ++i)
        if ([all[i][@"wf"] respondsToSelector:@selector(intValue)] && [all[i][@"wf"] intValue] == workflow()) out.emplace_back(i, all[i]);
    return out;
}

// Which spots a Quick View shows (Live): its own, or the one your view was saved with.
int lensOfView(int view) {
    int most = (int)kLiveViewCount - 1;
    if (view < 0) return 0;
    if (view <= most) return view;
    std::vector<std::pair<NSUInteger, NSDictionary *>> mine = viewsHere();
    size_t at = (size_t)view - kLiveViewCount;
    if (at >= mine.size()) return 0;
    id lens = mine[at].second[@"lens"];
    return [lens respondsToSelector:@selector(intValue)] ? std::clamp([lens intValue], 0, most) : 0;
}

// The view as it is now, kept under `name`; chosen.
void saveViewAs(NSString *name) {
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    for (const std::string &k : workflowKeys())
        if (k != settings::mapQuickView.key()) values[ADIFString(k)] = ADIFString(settings::textNamed(k));
    for (const settings::Key *k : kViewFilters) values[@(k->key())] = ADIFString(k->text());
    NSDictionary *view = @{
        @"name" : name, @"wf" : @(workflow()), @"lens" : @(mw.spotLens), @"values" : values,
        @"band" : mw.band.indexOfSelectedItem > 0 ? mw.band.titleOfSelectedItem : @"",
        @"mode" : mw.mode.indexOfSelectedItem > 0 ? mw.mode.titleOfSelectedItem : @"",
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
void applyUserView(NSDictionary *v) {
    NSDictionary *values = v[@"values"];
    for (id k in values)
        if ([k isKindOfClass:NSString.class] && [values[k] isKindOfClass:NSString.class]) settings::setTextNamed(ADIFStd(k), ADIFStd(values[k]));
    auto pick = [](NSPopUpButton *p, id title) {
        NSString *t = [title isKindOfClass:NSString.class] ? title : @"";
        if (t.length && ![p itemWithTitle:t]) [p addItemWithTitle:t];
        if (t.length) [p selectItemWithTitle:t];
        else [p selectItemAtIndex:0];
    };
    pick(mw.band, v[@"band"]);
    pick(mw.mode, v[@"mode"]);
    if ([v[@"year"] isKindOfClass:NSString.class] && [(NSString *)v[@"year"] length] && [mw.dates itemWithTitle:v[@"year"]]) [mw.dates selectItemWithTitle:v[@"year"]];
    else [mw.dates selectItemAtIndex:std::clamp([v[@"dates"] respondsToSelector:@selector(intValue)] ? [v[@"dates"] intValue] : 0, 0, 4)];
    [mw.confirmed selectItemAtIndex:std::clamp([v[@"confirmed"] respondsToSelector:@selector(intValue)] ? [v[@"confirmed"] intValue] : 0, 0, 6)];
    mw.viewSetConfirmed = false;
    if (mw.filterPopover) fillPlaceControls();
    mw.applyingView = true;
    syncControls();
    mw.applyingView = false;
}

// Save View...: a name for the view as it is.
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
                                                                   @"they are now, and in Live which spots show.")];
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
    [mw.saveViewPopover showRelativeToRect:anchor.bounds ofView:anchor preferredEdge:NSRectEdgeMaxX];
}

// A Quick View's own menu (right-click): one of yours can be removed.
void fillViewsMenu(NSMenu *menu) {
    [menu removeAllItems];
    NSInteger row = mw.quickTable.clickedRow >= 0 ? mw.quickTable.clickedRow : mw.quickTable.selectedRow;
    std::vector<std::pair<NSUInteger, NSDictionary *>> mine = viewsHere();
    if (row < (NSInteger)builtinViews() || (size_t)(row - (NSInteger)builtinViews()) >= mine.size()) {
        [menu addItemWithTitle:T(@"Save View... keeps yours here") action:nil keyEquivalent:@""].enabled = NO;
        return;
    }
    NSUInteger at = mine[(size_t)(row - (NSInteger)builtinViews())].first;
    NSString *name = mine[(size_t)(row - (NSInteger)builtinViews())].second[@"name"];
    NSMenuItem *remove = [menu addItemWithTitle:TF(@"Remove \u201C{name}\u201D", @{@"name" : name}) action:nil keyEquivalent:@""];
    NSInteger removed = row;
    ADIFBlockMenuItem(remove, ^{
        NSMutableArray *all = [userViews() mutableCopy];
        if (at < all.count) [all removeObjectAtIndex:at];
        saveUserViews(all);
        int chosen = quickView();
        if (chosen == removed) settings::mapQuickView.set(live() ? 0 : -1);
        else if (chosen > removed) settings::mapQuickView.set(chosen - 1);
        mw.spotLens = live() ? lensOfView(quickView()) : 0;
        fillQuickViews();
        if (live()) refreshSpots();
    });
}

// The workflow's Quick Views, with their counts, the chosen one selected.
void fillQuickViews() {
    if (!mw.quickTable) return;
    std::vector<ADIFQuickRow> rows;
    const MapPalette &pal = paletteAt(mw.view.style.palette);
    if (!live()) {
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
            r.count = grouped(worked);
            r.tip = tr(v.tip) + (v.layer == -2 || v.layer == -3 ? "" : "\n" + trf("{worked} worked, {confirmed} confirmed", {{"worked", grouped(worked)}, {"confirmed", grouped(confirmed)}}));
            rows.push_back(r);
        }
    } else {
        for (size_t i = 0; i < kLiveViewCount; ++i) {
            ADIFQuickRow r;
            r.title = tr(kLiveViews[i].title), r.symbol = kLiveViews[i].symbol, r.tip = tr(kLiveViews[i].tip);
            r.count = mw.view.style[kLayerSpots].show ? grouped(mw.lensCounts[i]) : "";
            r.colour = i == 1 || i == 2 ? pal.needDxcc : i == 3 || i == 4 ? pal.needBand : i == 5 || i == 6 ? pal.park : i == kWatchView ? 0xD99A00 : i == 8 ? pal.worked : 0;
            rows.push_back(r);
        }
    }
    for (const auto &[index, v] : viewsHere()) {  // yours, after them
        ADIFQuickRow r;
        r.title = ADIFStd(v[@"name"]), r.symbol = @"bookmark";
        r.tip = tr("Your own view: the layers, colours and filters as you saved them (right-click to remove it)");
        if (live() && mw.view.style[kLayerSpots].show) {
            int lens = [v[@"lens"] respondsToSelector:@selector(intValue)] ? std::clamp([v[@"lens"] intValue], 0, (int)kLiveViewCount - 1) : 0;
            r.count = grouped(mw.lensCounts[lens]);
        }
        rows.push_back(r);
    }
    mw.quickRows.filling = YES;
    mw.quickRows.rows = rows;
    [mw.quickTable reloadData];
    int chosen = quickView();
    if (chosen >= 0 && (size_t)chosen < rows.size()) [mw.quickTable selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)chosen] byExtendingSelection:NO];
    else [mw.quickTable deselectAll:nil];
    mw.quickHeight.constant = rows.size() * (mw.quickTable.rowHeight + mw.quickTable.intercellSpacing.height) + 12;  // and the list's own margins
    mw.quickRows.filling = NO;
}

// A Quick View chosen. Live: only those spots. History: the layer's worked areas among all of it,
// named, the other layers' worked shading off; All QSOs: squares, countries and parks as at first.
void chooseQuickView(NSInteger row) {
    settings::mapQuickView.set(row);
    if (row >= (NSInteger)builtinViews()) {  // one of yours
        std::vector<std::pair<NSUInteger, NSDictionary *>> mine = viewsHere();
        if ((size_t)(row - (NSInteger)builtinViews()) < mine.size()) applyUserView(mine[(size_t)(row - (NSInteger)builtinViews())].second);
        return;
    }
    if (live()) {
        mw.spotLens = (int)std::min<NSInteger>(row, (NSInteger)kLiveViewCount - 1);
        refreshSpots();
        return;
    }
    if (row < 0 || (size_t)row >= sizeof kHistoryViews / sizeof kHistoryViews[0]) return;
    const HistoryView &v = kHistoryViews[row];
    for (const LayerUi &l : kLayerUi) {
        if (l.id == kLayerSpots || l.id == kLayerCities) continue;
        bool focus = v.layer == -1 || v.layer == -3 ? l.id == kLayerSquares || l.id == kLayerCountries || l.id == kLayerPota : l.id == v.layer;
        if (l.showSetting) l.showSetting->set(focus);
        l.overlaySetting->set(focus && v.layer >= 0 ? true : l.overlaySetting->byDefault());
        if (focus) l.labelsSetting->set(true);
    }
    settings::mapContacts.set(v.layer == -2);
    settings::mapPaths.set(v.layer == -2);
    mw.applyingView = true;
    syncControls();
    mw.applyingView = false;
}

}  // namespace map
