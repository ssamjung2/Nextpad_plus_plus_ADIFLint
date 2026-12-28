// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Map's display menus: the Map Views (MapViews.mm), the layers ticked as the sidebar's Layers card ticks them, their labels, the sun and propagation, the
// projection; the map's right-click away from a marker holds them, with Region, the filter bar and Map Display…; the Interactive Map
// menu has each as a submenu (MapCommands.mm), and Customize Toolbar offers them as items (Projection, Labels, Layers, Region, Legend,
// Heat Map: displayControl). An item acts through the sidebar's own box or pop-up, so the two never disagree.
//
// Identifiers:  map.menu.views, map.menu.layer.<layer>, map.menu.layer.coverage, map.menu.labels.<layer>, map.menu.sun.<daynight|greyline|aurora|beacons>,
//               map.menu.projection.<0-3>, map.menu.region.<world|continent>, map.menu.filterbar, map.menu.display; the toolbar's
//               items map.display.<projection|labels|layers|region|legend|heatmap>, their forms <id>.form.
// See:          HIG Context menus ("Always make context menu items available in the main interface, too"; read 2026-11-13).

#import "Panels/Map/MapInternal.h"
#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"
#import "Panels/Map/MapView.h"
#import "UI/Controls.h"

#import <objc/runtime.h>

namespace map {
namespace {

// Each layer's name in a menu, in title case (HIG Menus), by its identifier; the sidebar's rows say them in sentence case.
NSString *menuTitle(const MapLayerSpec &l) {
    static NSDictionary<NSString *, NSString *> *titles = @{
        @"grid" : N(@"Grid Squares"),
        @"countries" : N(@"Countries"),
        @"states" : N(@"US States"),
        @"counties" : N(@"US Counties"),
        @"cq" : N(@"CQ Zones"),
        @"itu" : N(@"ITU Zones"),
        @"pota" : N(@"POTA"),
        @"iota" : N(@"IOTA"),
        @"cities" : N(@"Cities"),
        @"spots" : N(@"Spots"),
        @"newqso" : N(@"New QSO"),
    };
    return T(titles[l.ident] ?: l.title);
}

// An item that turns `box` over as a click on it would (its state, then its action), ticked as the box is and dimmed while it is.
NSMenuItem *boxItem(NSString *title, NSString *ident, NSButton *box) {
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:nil keyEquivalent:@""];
    item.identifier = ident;
    item.state = box.state == NSControlStateValueOn ? NSControlStateValueOn : NSControlStateValueOff;
    item.enabled = box.enabled;
    __weak NSButton *weak = box;
    ADIFBlockMenuItem(item, ^{
        NSButton *b = weak;
        if (!b || !b.enabled) return;
        b.state = b.state == NSControlStateValueOn ? NSControlStateValueOff : NSControlStateValueOn;
        [NSApp sendAction:b.action to:b.target from:b];
    });
    return item;
}

// A submenu item for a right-click, filled now.
NSMenuItem *submenuItem(NSString *title, NSString *ident, void (*fill)(NSMenu *)) {
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:nil keyEquivalent:@""];
    item.identifier = ident;
    item.submenu = [[NSMenu alloc] initWithTitle:title];
    item.submenu.autoenablesItems = NO;
    fill(item.submenu);
    return item;
}

// The layers' items into `menu`: each layer's first box (Worked, else All), in the sidebar's order.
void addLayerItems(NSMenu *menu) {
    for (const MapLayerSpec &l : mapLayers())
        if (NSButton *box = mw.show[l.id] ?: mw.overlay[l.id])
            [menu addItem:boxItem(menuTitle(l), [@"map.menu.layer." stringByAppendingString:l.ident], box)];
    if (mw.satelliteCoverageBox) {
        NSMenuItem *coverage = boxItem(T(@"Satellite Coverage"), @"map.menu.layer.coverage", mw.satelliteCoverageBox);
        const bool shown = settings::mapSatellites.get() && settings::mapSatelliteCoverage.get();
        coverage.state = shown ? NSControlStateValueOn : NSControlStateValueOff;
        ADIFBlockMenuItem(coverage, ^{  // the satellites with it, which it is nothing without
            settings::mapSatelliteCoverage.set(!shown);
            if (!shown) settings::mapSatellites.set(true);
            syncControls();
        });
        [menu addItem:coverage];
    }
    if (mw.legendBox) [menu addItem:boxItem(T(@"Legend"), @"map.menu.layer.legend", mw.legendBox)];
}

}  // namespace

void fillLayersMenu(NSMenu *menu) {
    [menu removeAllItems];
    menu.autoenablesItems = NO;
    addLayerItems(menu);
}

void fillLabelsMenu(NSMenu *menu) {
    [menu removeAllItems];
    menu.autoenablesItems = NO;
    for (const MapLayerSpec &l : mapLayers())
        if (NSButton *box = mw.labels[l.id]) [menu addItem:boxItem(menuTitle(l), [@"map.menu.labels." stringByAppendingString:l.ident], box)];
}

void fillSunMenu(NSMenu *menu) {
    [menu removeAllItems];
    menu.autoenablesItems = NO;
    [menu addItem:boxItem(T(@"Day and Night"), @"map.menu.sun.daynight", mw.dayNightBox)];
    [menu addItem:boxItem(T(@"Grey Line"), @"map.menu.sun.greyline", mw.greyLineBox)];
    [menu addItem:boxItem(T(@"Aurora"), @"map.menu.sun.aurora", mw.auroraBox)];
    [menu addItem:boxItem(T(@"NCDXF Beacons"), @"map.menu.sun.beacons", mw.beaconsBox)];
}

void fillProjectionMenu(NSMenu *menu) {
    [menu removeAllItems];
    menu.autoenablesItems = NO;
    NSPopUpButton *pop = mw.projection;
    for (NSInteger i = 0; i < pop.numberOfItems; ++i) {
        NSMenuItem *item = [menu addItemWithTitle:[pop itemTitleAtIndex:i] action:nil keyEquivalent:@""];
        item.identifier = [NSString stringWithFormat:@"map.menu.projection.%ld", (long)i];
        item.state = i == pop.indexOfSelectedItem ? NSControlStateValueOn : NSControlStateValueOff;
        item.enabled = [pop itemAtIndex:i].enabled;
        ADIFBlockMenuItem(item, ^{
            [mw.projection selectItemAtIndex:i];
            [NSApp sendAction:mw.projection.action to:mw.projection.target from:mw.projection];
        });
    }
}

NSMenu *displayMenu(const ADIFMapHit &hit) {
    switch (hit.kind) {  // a marker: what it is, not the map's display
        case ADIFMapHit::Contact:
        case ADIFMapHit::Spot:
        case ADIFMapHit::Spotter:
        case ADIFMapHit::Park:
        case ADIFMapHit::Pota:
        case ADIFMapHit::Iota:
        case ADIFMapHit::Beacon:
        case ADIFMapHit::InHand:
        case ADIFMapHit::Satellite: return nil;
        default: break;
    }
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
    menu.autoenablesItems = NO;
    [menu addItem:submenuItem(T(@"Map Views"), @"map.menu.views", fillMapViewsMenu)];
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItem:ui::menuHeading(T(@"Layers"))];
    addLayerItems(menu);
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItem:submenuItem(T(@"Labels"), @"map.menu.labels", fillLabelsMenu)];
    [menu addItem:submenuItem(T(@"Sun and Propagation"), @"map.menu.sun", fillSunMenu)];
    [menu addItem:submenuItem(T(@"Projection"), @"map.menu.projection", fillProjectionMenu)];
    [menu addItem:submenuItem(T(@"Region"), @"map.menu.region", fillRegionMenu)];
    [menu addItem:NSMenuItem.separatorItem];
    const bool shown = filterBarShown();
    NSMenuItem *bar = [menu addItemWithTitle:shown ? T(@"Hide Filter Bar") : T(@"Show Filter Bar") action:nil keyEquivalent:@""];
    bar.identifier = @"map.menu.filterbar";
    ADIFBlockMenuItem(bar, ^{ showFilterBar(!shown); });
    NSMenuItem *display = [menu addItemWithTitle:T(@"Map Display…") action:nil keyEquivalent:@""];
    display.identifier = @"map.menu.display";
    ADIFBlockMenuItem(display, ^{ adifhost::openSettings(-7); });
    return menu;
}

#pragma mark - The toolbar's display items

namespace {

// A display item: its control's identifier, its title (English, for T()), its symbol, its tooltip, and the submenu it pulls down
// (nullptr: a toggle, lit while on).
struct DisplayItem {
    NSString *ident, *title, *symbol, *tip;
    void (*fill)(NSMenu *);
};

const DisplayItem kDisplayItems[] = {
    {@"map.display.projection", N(@"Projection"), @"globe", N(@"Projection: Equirectangular, Mercator, Equal Earth or the globe"),
     fillProjectionMenu},
    {@"map.display.labels", N(@"Labels"), @"textformat", N(@"Labels: the names or numbers each layer writes on the map"), fillLabelsMenu},
    {@"map.display.layers", N(@"Layers"), @"square.3.layers.3d", N(@"Layers: each one on or off, as the sidebar's Layers card"),
     fillLayersMenu},
    {@"map.display.region", N(@"Region"), @"map", N(@"Region: the whole world, or a continent"), fillRegionMenu},
    {@"map.display.legend", N(@"Legend"), @"list.bullet.rectangle", N(@"The legend on the map (lit while it shows)"), nullptr},
    {@"map.display.heatmap", N(@"Heat Map"), @"flame", N(@"The spots' heat map (lit while it shows)"), nullptr},
};

const DisplayItem *displayItem(NSString *ident) {
    for (const DisplayItem &d : kDisplayItems)
        if ([d.ident isEqualToString:ident]) return &d;
    return nullptr;
}

NSMutableDictionary<NSString *, NSView *> *displayControls = nil;  // made once, as asked for
int legendWas = 1;                                                 // where the legend was before Legend hid it (mapLegend's 1 to 4)

// The toggles' acts: the legend hidden or back where it was; the heat map as the sidebar's box.
void toggleDisplay(NSString *ident) {
    if ([ident isEqualToString:@"map.display.legend"]) {
        toggleLegend();
    } else if ([ident isEqualToString:@"map.display.heatmap"] && mw.heatBox) {
        mw.heatBox.state = mw.heatBox.state == NSControlStateValueOn ? NSControlStateValueOff : NSControlStateValueOn;
        [NSApp sendAction:mw.heatBox.action to:mw.heatBox.target from:mw.heatBox];
    }
    followDisplayItems();
}

// The items of `fill`, made now, in place of a menu's after its first (a pull-down's button).
void refill(NSMenu *menu, void (*fill)(NSMenu *), bool button) {
    while (menu.numberOfItems > (button ? 1 : 0)) [menu removeItemAtIndex:menu.numberOfItems - 1];
    NSMenu *made = [[NSMenu alloc] initWithTitle:@""];
    fill(made);
    for (NSMenuItem *mi in made.itemArray.copy) {
        [made removeItem:mi];
        [menu addItem:mi];
    }
}

}  // namespace
}  // namespace map

/// A display item's pull-down (or form's submenu), filled as it opens with the Map as it is then.
@interface ADIFDisplayMenuFill : NSObject <NSMenuDelegate>
@property(nonatomic) void (*fill)(NSMenu *);
@property(nonatomic) BOOL button;  // its first item is a pull-down's button, kept
@end

@implementation ADIFDisplayMenuFill
- (void)menuNeedsUpdate:(NSMenu *)menu {
    map::refill(menu, self.fill, self.button);
}
@end

namespace map {

void toggleLegend() {
    const int at = settings::mapLegend.get();
    if (at > 0) legendWas = at;
    settings::mapLegend.set(at > 0 ? 0 : legendWas);
    applyLook();
    fillLook();
}

NSView *displayControl(NSString *ident) {
    const DisplayItem *d = displayItem(ident);
    if (!d) return nil;
    if (!displayControls) displayControls = [NSMutableDictionary dictionary];
    if (NSView *made = displayControls[ident]) return made;
    NSImage *image = [NSImage imageWithSystemSymbolName:d->symbol accessibilityDescription:T(d->title)];
    NSControl *control = nil;
    if (d->fill) {  // a pull-down: the symbol and the name, the menu filled as it opens
        NSPopUpButton *pull = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES];
        pull.bezelStyle = NSBezelStyleToolbar;
        pull.menu.autoenablesItems = NO;
        [pull addItemWithTitle:T(d->title)];
        pull.itemArray.firstObject.image = image;
        ADIFDisplayMenuFill *filler = [[ADIFDisplayMenuFill alloc] init];
        filler.fill = d->fill;
        filler.button = YES;
        pull.menu.delegate = filler;
        objc_setAssociatedObject(pull, @selector(menuNeedsUpdate:), filler, OBJC_ASSOCIATION_RETAIN_NONATOMIC);  // the menu holds it weakly
        control = pull;
    } else {  // a toggle, lit while on
        NSButton *button = [NSButton buttonWithImage:image target:nil action:nil];
        button.bezelStyle = NSBezelStyleToolbar;
        [button setButtonType:NSButtonTypePushOnPushOff];
        NSString *key = d->ident;
        ADIFOnAction(button, ^{ toggleDisplay(key); });
        control = button;
    }
    control.identifier = d->ident;
    control.toolTip = T(d->tip);
    control.accessibilityLabel = T(d->title);
    displayControls[ident] = control;
    followDisplayItems();
    return control;
}

NSMenuItem *displayForm(NSString *ident) {
    const DisplayItem *d = displayItem(ident);
    if (!d) return nil;
    NSMenuItem *form = [[NSMenuItem alloc] initWithTitle:T(d->title) action:nil keyEquivalent:@""];
    form.identifier = [ident stringByAppendingString:@".form"];
    if (d->fill) {
        form.submenu = [[NSMenu alloc] initWithTitle:form.title];
        form.submenu.autoenablesItems = NO;
        ADIFDisplayMenuFill *filler = [[ADIFDisplayMenuFill alloc] init];
        filler.fill = d->fill;
        form.submenu.delegate = filler;
        objc_setAssociatedObject(form.submenu, @selector(menuNeedsUpdate:), filler, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        refill(form.submenu, d->fill, false);
    } else {
        NSButton *button = (NSButton *)displayControl(ident);
        form.state = button.state;
        NSString *key = d->ident;
        ADIFBlockMenuItem(form, ^{ toggleDisplay(key); });
    }
    return form;
}

void followDisplayItems() {
    auto lit = [](NSString *ident, bool on) {
        if (NSButton *b = (NSButton *)displayControls[ident]) b.state = on ? NSControlStateValueOn : NSControlStateValueOff;
    };
    lit(@"map.display.legend", settings::mapLegend.get() > 0);
    mw.legendBox.state = settings::mapLegend.get() > 0 ? NSControlStateValueOn : NSControlStateValueOff;
    lit(@"map.display.heatmap", mw.heatBox.state == NSControlStateValueOn);
}

}  // namespace map
