// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Map's display menus: the layers ticked as the sidebar's Layers card ticks them, their labels, the sun and propagation, the
// projection; the map's right-click away from a marker holds them, with Region, the filter bar and Map Display…; the Interactive Map
// menu has each as a submenu (MapCommands.mm). An item acts through the sidebar's own box or pop-up, so the two never disagree.
//
// Identifiers:  map.menu.layer.<layer>, map.menu.labels.<layer>, map.menu.sun.<daynight|greyline|aurora|beacons>,
//               map.menu.projection.<0-3>, map.menu.region.<world|continent>, map.menu.filterbar, map.menu.display.
// See:          HIG Context menus ("Always make context menu items available in the main interface, too"; read 2026-11-13).

#import "Panels/Map/MapInternal.h"
#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"
#import "Panels/Map/MapView.h"
#import "UI/Controls.h"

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
        case ADIFMapHit::InHand: return nil;
        default: break;
    }
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
    menu.autoenablesItems = NO;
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

}  // namespace map
