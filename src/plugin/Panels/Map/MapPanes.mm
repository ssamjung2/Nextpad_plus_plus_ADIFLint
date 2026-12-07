// The Map's panes: the sidebar, the list under the map and the selected panel; their dividers and Focus Map.
#import "Panels/Map/MapInternal.h"
#import "UI/Cards.h"
#import "Foundation/PluginHost.h"
#import "Windowing/Panels.h"
#import "Foundation/Strings.h"
#import "Windowing/Console.h"
#include "adif_layout.h"

#include <algorithm>
#include <set>

using namespace adifhost;

@implementation ADIFSplitKeeper
// The body: sidebar | map and list | selected (dividers 0 and 1); the middle: map over list.
- (CGFloat)splitView:(NSSplitView *)s constrainMinCoordinate:(CGFloat)proposed ofSubviewAt:(NSInteger)i {
    if (!s.vertical) return std::max(proposed, (CGFloat)240);  // the map keeps this much height
    if (i == 0) return std::max(proposed, std::max(self.leastSidebar, (CGFloat)280));  // the sidebar as wide as its layers' grid
    NSView *left = s.arrangedSubviews.firstObject;
    return std::max(proposed, (left.hidden ? 0 : NSMaxX(left.frame)) + 420);  // the map at least 420 wide
}
- (CGFloat)splitView:(NSSplitView *)s constrainMaxCoordinate:(CGFloat)proposed ofSubviewAt:(NSInteger)i {
    CGFloat whole = s.vertical ? s.bounds.size.width : s.bounds.size.height;
    if (!s.vertical) return std::min(proposed, whole - 110);  // the list keeps this much
    if (i == 1) return std::min(proposed, whole - 240);       // the selected panel at least this wide
    NSView *right = s.arrangedSubviews.lastObject;
    return std::min({proposed, (CGFloat)380, (right.hidden ? whole : NSMinX(right.frame)) - 420});
}
- (BOOL)splitView:(NSSplitView *)s canCollapseSubview:(NSView *)v {
    return NO;
}
// The window resized: the map (and its list) take the change, the sidebar and the selected panel
// keep their widths and the list its height (scaled with the rest, they went under their least).
- (BOOL)splitView:(NSSplitView *)s shouldAdjustSizeOfSubview:(NSView *)v {
    if (!s.vertical) return v != s.arrangedSubviews.lastObject;
    return v != s.arrangedSubviews.firstObject && v != s.arrangedSubviews.lastObject;
}
- (void)splitViewDidResizeSubviews:(NSNotification *)n {
    if (self.onMoved) self.onMoved(n.object);
}
@end

// A view whose content starts at its top: the Map's sidebars scroll down from there.
@interface ADIFMapColumnView : NSView
@end

@implementation ADIFMapColumnView
- (BOOL)isFlipped {
    return YES;
}
@end

namespace map {

// Focus Map: the map alone (the sidebar, the list and the selected panel hidden); again, the
// panes it hid come back.
void focusMap() {
    bool any = false;
    for (int i = 0; i < 3; ++i) any = any || mw.paneToggle[i].state == NSControlStateValueOn;
    if (any) {
        for (int i = 0; i < 3; ++i) {
            mw.focusRestore[i] = mw.paneToggle[i].state == NSControlStateValueOn;
            if (mw.focusRestore[i]) showPane(i, false);
        }
    } else {
        bool some = mw.focusRestore[0] || mw.focusRestore[1] || mw.focusRestore[2];
        for (int i = 0; i < 3; ++i)
            if (mw.focusRestore[i] || !some) showPane(i, true);
    }
}

// ── The panes: the sidebar, the list under the map, the selected panel ──

// The panes by their names in the console's arrangement (adif_layout.h), where they are kept:
// with your layouts, and for the Map on its own.
const char *const kPaneNames[3] = {"sidebar", "list", "selected"};
bool paneWanted(int pane) { return console::paneShown(adif::layout::kMap, kPaneNames[pane]); }
bool gListSuppressed = false;  // the list hidden while the Log Table shows the same records beside the Map

// A pane at the size it was left, else its first size; the sidebar's and the selected panel's
// together, so that neither squeezes the other. Not saved again as it moves.
void restorePane(int pane) {
    bool restored = mw.splitsRestored;
    mw.splitsRestored = false;
    if (pane == 1) {
        CGFloat h = settings::mapListHeight.get();
        [mw.middleSplit setPosition:mw.middleSplit.bounds.size.height - (h >= 110 ? h : 230) - mw.middleSplit.dividerThickness ofDividerAtIndex:0];
    } else {
        CGFloat side = settings::mapSidebarWidth.get();
        CGFloat chosen = settings::mapSelectedWidth.get();
        CGFloat whole = mw.bodySplit.bounds.size.width, divider = mw.bodySplit.dividerThickness;
        for (int pass = 0; pass < 2; ++pass) {  // each divider set, then the right one again once the left one moved
            if (!mw.selectedPanel.hidden) [mw.bodySplit setPosition:whole - (chosen >= 240 ? chosen : 300) - divider ofDividerAtIndex:1];
            CGFloat least = std::max(mw.splitKeeper.leastSidebar, (CGFloat)280);
            if (!mw.sidebar.hidden && pass == 0) [mw.bodySplit setPosition:side >= least ? side : std::max(least, (CGFloat)284) ofDividerAtIndex:0];
        }
    }
    mw.splitsRestored = restored;
}

// A pane shown or hidden (its button at the right of the header): hidden, the map takes its room.
// The panels' buttons (Panels.h's, but the Map's own): one each, in the registry's order.
std::vector<const panels::Spec *> toolbarPanels() {
    std::vector<const panels::Spec *> out;
    for (const panels::Spec &p : panels::all())
        if (p.toolbar) out.push_back(&p);
    return out;
}

// Each panel's button on while it shows.
void syncPanelButtons() {
    std::vector<const panels::Spec *> list = toolbarPanels();
    for (NSUInteger i = 0; i < mw.panelButtons.count && i < list.size(); ++i)
        mw.panelButtons[i].state = panels::shown(list[i]->id) ? NSControlStateValueOn : NSControlStateValueOff;
}

void showPane(int pane, bool on) {
    console::setPane(adif::layout::kMap, kPaneNames[pane], on);
    mw.paneToggle[pane].state = on ? NSControlStateValueOn : NSControlStateValueOff;
    NSView *v = pane == 0 ? mw.sidebar : pane == 1 ? mw.listPanel : mw.selectedPanel;
    bool restored = mw.splitsRestored;
    mw.splitsRestored = false;  // the dividers moving now aren't the user's: their sizes stay as they were left
    v.hidden = !on;
    if (pane == 2) mw.view.infoHidden = on;  // the selected panel has what the map's information box would
    [pane == 1 ? mw.middleSplit : mw.bodySplit adjustSubviews];
    mw.splitsRestored = restored;
    if (on && restored) restorePane(pane);
    // Shown while its window or frame is changing (the Operating Console giving the Map back),
    // the list can come back with no height: once the layout is done, its size again.
    if (pane == 1 && on)
        dispatch_async(dispatch_get_main_queue(), ^{
            if (mw.listPanel.hidden || NSHeight(mw.listPanel.frame) >= 110) return;
            [mw.middleSplit.window.contentView layoutSubtreeIfNeeded];
            restorePane(1);
        });
    if (pane == 1 && on) queueViewList();
    if (mw.focusButton) {  // on while the map is alone
        bool alone = true;
        for (int i = 0; i < 3; ++i) alone = alone && mw.paneToggle[i].state != NSControlStateValueOn;
        mw.focusButton.state = alone ? NSControlStateValueOn : NSControlStateValueOff;
        mw.focusButton.image = [NSImage imageWithSystemSymbolName:alone ? @"arrow.down.right.and.arrow.up.left" : @"arrow.up.left.and.arrow.down.right"
                                         accessibilityDescription:nil];
    }
}

// The cards closed until opened: Style Options and Settings, in the selected panel.
static bool closedAtFirst(NSString *name) { return [name isEqualToString:@"style"] || [name isEqualToString:@"settings"]; }

// A card in the sidebar or the selected panel open or closed (its header's chevron); remembered:
// the cards closed (the others open at first), or opened (those closed at first).
static void setSectionOpen(NSString *name, bool open) {
    ADIFCard *card = mw.sectionCards[name];
    if (!card) return;
    card.open = open;
    bool listOpen = closedAtFirst(name);
    const settings::Text &kept = listOpen ? settings::mapSectionsOpen : settings::mapSectionsClosed;
    std::set<std::string> listed;
    for (const std::string &n : kept.items()) listed.insert(n);
    if (open == listOpen) listed.insert(ADIFStd(name));
    else listed.erase(ADIFStd(name));
    std::string v;
    for (const std::string &n : listed) v += (v.empty() ? "" : ",") + n;
    kept.set(v);
}

// A sub-card of the Layers section open or closed (its header's chevron); remembered.
void setLayerGroupOpen(NSString *name, bool open) {
    mw.layerGroupCards[name].open = open;
    std::set<std::string> closed;
    for (const std::string &n : settings::mapLayerGroupsClosed.items()) closed.insert(n);
    if (open) closed.erase(ADIFStd(name));
    else closed.insert(ADIFStd(name));
    std::string v;
    for (const std::string &n : closed) v += (v.empty() ? "" : ",") + n;
    settings::mapLayerGroupsClosed.set(v);
}

void switchWorkflow(int to);

// A section's control asked for (its popover; or a test): the sidebar shown and the section open;
// the Spots section is Live's.
void revealSection(NSString *name) {
    if ([name isEqualToString:@"spots"] && !live()) switchWorkflow(1);
    bool right = [@[ @"selected", @"situation", @"awards", @"style", @"settings" ] containsObject:name];
    if (right ? mw.selectedPanel.hidden : mw.sidebar.hidden) showPane(right ? 2 : 0, true);
    if (!mw.sectionCards[name].open) setSectionOpen(name, true);
    [mw.host.window layoutIfNeeded];
    [mw.sectionCards[name] scrollRectToVisible:mw.sectionCards[name].bounds];  // its button in sight, for the popover
}

#pragma mark - The panes, made with the window

NSSplitView *makePanes(NSView *sidebar, NSView *mapArea, NSView *list, NSView *selected, CGFloat leastSidebar) {
    mw.splitKeeper = [[ADIFSplitKeeper alloc] init];
    mw.splitKeeper.leastSidebar = leastSidebar;
    auto split = [](NSString *ident, BOOL vertical, NSArray<NSView *> *views) {
        NSSplitView *sv = [[NSSplitView alloc] initWithFrame:NSMakeRect(0, 0, 1200, 700)];
        sv.identifier = ident;
        sv.vertical = vertical;
        sv.dividerStyle = NSSplitViewDividerStyleThin;
        sv.arrangesAllSubviews = YES;
        for (NSView *v in views) [sv addArrangedSubview:v];
        sv.delegate = mw.splitKeeper;
        return sv;
    };
    mw.middleSplit = split(@"map.middle.split", NO, @[ mapArea, list ]);
    [mw.middleSplit setHoldingPriority:NSLayoutPriorityDefaultLow - 10 forSubviewAtIndex:0];  // the map takes a window's growth
    [mw.middleSplit setHoldingPriority:NSLayoutPriorityDefaultLow + 10 forSubviewAtIndex:1];
    mw.bodySplit = split(@"map.body.split", YES, @[ sidebar, mw.middleSplit, selected ]);
    [mw.bodySplit setHoldingPriority:NSLayoutPriorityDefaultLow + 20 forSubviewAtIndex:0];
    [mw.bodySplit setHoldingPriority:NSLayoutPriorityDefaultLow - 10 forSubviewAtIndex:1];
    [mw.bodySplit setHoldingPriority:NSLayoutPriorityDefaultLow + 20 forSubviewAtIndex:2];
    mw.splitKeeper.onMoved = ^(NSSplitView *sv) {
        fitListBars();
        if (!mw.splitsRestored) return;
        if (sv == mw.bodySplit && !mw.sidebar.hidden) settings::mapSidebarWidth.setRounded(mw.sidebar.frame.size.width);
        if (sv == mw.bodySplit && !mw.selectedPanel.hidden) settings::mapSelectedWidth.setRounded(mw.selectedPanel.frame.size.width);
        if (sv == mw.middleSplit && !mw.listPanel.hidden) settings::mapListHeight.setRounded(mw.listPanel.frame.size.height);
    };
    return mw.bodySplit;
}

NSArray<NSLayoutConstraint *> *paneLeastSizes() {
    return @[
    [mw.view.widthAnchor constraintGreaterThanOrEqualToConstant:420],
    [mw.view.heightAnchor constraintGreaterThanOrEqualToConstant:240],
    [mw.listPanel.heightAnchor constraintGreaterThanOrEqualToConstant:110],
    [mw.sidebar.widthAnchor constraintGreaterThanOrEqualToConstant:mw.splitKeeper.leastSidebar],
    [mw.selectedPanel.widthAnchor constraintGreaterThanOrEqualToConstant:240],
    ];
}

#pragma mark - The panes' cards and columns

ADIFCard *sectionCard(NSString *name, NSString *title, NSString *symbol, NSView *body) {
    ADIFCard *card = [[ADIFCard alloc] initWithIdentifier:[@"map.group." stringByAppendingString:name] title:title symbol:symbol body:body level:0];
    card.header.identifier = [@"map.section." stringByAppendingString:name];
    if (!mw.sectionCards) mw.sectionCards = [NSMutableDictionary dictionary];
    mw.sectionCards[name] = card;
    std::set<std::string> listed;  // closed at first: those opened; else those closed
    for (const std::string &n : (closedAtFirst(name) ? settings::mapSectionsOpen : settings::mapSectionsClosed).items()) listed.insert(n);
    card.open = closedAtFirst(name) ? listed.count(ADIFStd(name)) > 0 : !listed.count(ADIFStd(name));
    card.onToggle = ^(BOOL open) { setSectionOpen(name, open); };
    return card;
}

ADIFCardColumn *cardColumn(NSArray<NSView *> *cards, const settings::Text *kept) {
    ADIFCardColumn *column = [ADIFCardColumn columnWithCards:(NSArray<ADIFCard *> *)cards spacing:8];
    column.edgeInsets = NSEdgeInsetsMake(10, 8, 16, 8);
    for (NSView *v in cards) [v.widthAnchor constraintEqualToAnchor:column.widthAnchor constant:-16].active = YES;
    NSString *prefix = @"map.group.";
    NSMutableArray<NSString *> *saved = [NSMutableArray array];
    for (const std::string &n : kept->items()) [saved addObject:[prefix stringByAppendingString:ADIFString(n)]];
    [column arrangeInOrder:saved];
    NSArray<NSString *> *original = column.defaultOrder;
    column.onReorder = ^(NSArray<NSString *> *order) {
        std::string names;
        if (![order isEqualToArray:original])
            for (NSString *ident in order) names += (names.empty() ? "" : ",") + ADIFStd([ident substringFromIndex:prefix.length]);
        kept->set(names);
    };
    return column;
}

NSView *scrollingPane(NSView *content, NSString *ident, BOOL sidebar) {
    ADIFMapColumnView *doc = [[ADIFMapColumnView alloc] initWithFrame:NSZeroRect];
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [doc addSubview:content];
    NSScrollView *scroll = [[ADIFCardScrollView alloc] initWithFrame:NSZeroRect];
    if ([content isKindOfClass:ADIFCardColumn.class]) ((ADIFCardScrollView *)scroll).column = (ADIFCardColumn *)content;  // a card dropped below the cards is dropped on them
    scroll.drawsBackground = NO;
    scroll.borderType = NSNoBorder;
    scroll.hasVerticalScroller = YES;
    scroll.autohidesScrollers = YES;
    scroll.documentView = doc;
    doc.translatesAutoresizingMaskIntoConstraints = NO;
    NSVisualEffectView *pane = [[NSVisualEffectView alloc] initWithFrame:NSMakeRect(0, 0, 280, 400)];
    pane.material = sidebar ? NSVisualEffectMaterialSidebar : NSVisualEffectMaterialContentBackground;
    pane.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    pane.identifier = ident;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [pane addSubview:scroll];
    [NSLayoutConstraint activateConstraints:@[
        [content.topAnchor constraintEqualToAnchor:doc.topAnchor],
        [content.leadingAnchor constraintEqualToAnchor:doc.leadingAnchor],
        [content.trailingAnchor constraintEqualToAnchor:doc.trailingAnchor],
        [content.bottomAnchor constraintEqualToAnchor:doc.bottomAnchor],
        [doc.topAnchor constraintEqualToAnchor:scroll.contentView.topAnchor],
        [doc.leadingAnchor constraintEqualToAnchor:scroll.contentView.leadingAnchor],
        [doc.widthAnchor constraintEqualToAnchor:scroll.contentView.widthAnchor],
        [scroll.topAnchor constraintEqualToAnchor:pane.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:pane.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:pane.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:pane.trailingAnchor],
    ]];
    return pane;
}

}  // namespace map
