// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The list's next and previous row, chosen on the map (Next in List and Previous in List, MapCommands.mm, whose table has the Map's
// keys; the focused map's plain ] and [, MapView.mm), and a layer's own menu (right-click its name). Its parts: stepList,
// fillLayerMenu (interface in MapInternal.h).

#import "Panels/Map/MapInternal.h"
#import "Foundation/L10n.h"
#import "Panels/Map/MapView.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "UI/Controls.h"

#include <algorithm>

using namespace adifhost;

namespace map {

#pragma mark - Stepping through the list

// The row's selection chooses it on the map, through the list's delegate (onChoose), as a click would.
bool stepList(int by) {
    NSInteger n = mw.listTable.numberOfRows;
    if (!n || mw.listPanel.hidden) return false;
    NSInteger r = mw.listTable.selectedRow;
    NSInteger to = r < 0 ? 0 : std::clamp<NSInteger>(r + by, 0, n - 1);
    [mw.listTable selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)to] byExtendingSelection:NO];
    [mw.listTable scrollRowToVisible:to];
    return true;
}

#pragma mark - The menu of a layer

// Each box's item acts as a click on the box does (its action sent), so the sidebar and the map follow alike.
void fillLayerMenu(NSMenu *menu) {
    [menu removeAllItems];
    std::string ident = ADIFStd(menu.title).substr(6);  // "layer:grid"
    const MapLayerSpec *layer = nullptr;
    for (const MapLayerSpec &l : mapLayers())
        if (ADIFStd(l.ident) == ident) layer = &l;
    if (!layer) return;
    MapLayerId id = layer->id;
    auto toggle = [&](NSString *title, NSButton *b) {
        if (!b) return;
        NSMenuItem *item = [menu addItemWithTitle:T(title) action:nil keyEquivalent:@""];
        item.state = b.state;
        item.enabled = b.enabled;
        ADIFBlockMenuItem(item, ^{
            b.state = b.state == NSControlStateValueOn ? NSControlStateValueOff : NSControlStateValueOn;
            [b sendAction:b.action to:b.target];
        });
    };
    menu.autoenablesItems = NO;
    if (layer->boxes == LayerBoxes::AllLabelsLines) {  // as its row: All, Labels; and the lines from the spotters
        toggle(N(@"All"), mw.show[id]);
        toggle(N(@"Labels"), mw.labels[id]);
        toggle(N(@"Lines from the spotters"), mw.overlay[id]);
    } else if (layer->boxes == LayerBoxes::All) {  // one box, and no layer to show alone: it marks one contact
        return toggle(N(@"All"), mw.show[id]);
    } else if (layer->boxes == LayerBoxes::AllLabels) {  // the satellites: their boxes, those under the row too
        toggle(N(@"All"), mw.show[id]);
        toggle(N(@"Labels"), mw.labels[id]);
        if (mw.satelliteBoxes.hidden) return;
        toggle(N(@"Footprint"), mw.satelliteFootprintBox);
        toggle(N(@"Track"), mw.satelliteTrackBox);
        toggle(N(@"Coverage of all"), mw.satelliteCoverageBox);
        return toggle(N(@"At their height on the globe"), mw.satelliteOrbitBox);
    } else {
        toggle(N(@"Worked"), mw.show[id]);
        toggle(N(@"All"), mw.overlay[id]);
        toggle(N(@"Labels"), mw.labels[id]);
    }
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *only = [menu addItemWithTitle:T(@"Only This Layer") action:nil keyEquivalent:@""];
    ADIFBlockMenuItem(only, ^{  // this one shown, with its labels; the other layers (not the spots, nor the contact in hand) off
        for (const MapLayerSpec &l : mapLayers()) {
            if (l.boxes != LayerBoxes::WorkedAllLabels) continue;
            bool me = l.id == id;
            if (mw.show[l.id]) mw.show[l.id].state = me ? NSControlStateValueOn : NSControlStateValueOff;
            mw.overlay[l.id].state = me ? NSControlStateValueOn : NSControlStateValueOff;
            if (me) mw.labels[l.id].state = NSControlStateValueOn;
        }
        layerChanged(id, 1);
    });
    if (layer->shadingMenu) {
        NSMenuItem *shade = [menu addItemWithTitle:T(@"Worked Areas' Shading") action:nil keyEquivalent:@""];
        NSMenu *sub = [[NSMenu alloc] init];
        int now = settings::mapAreaShade.get();
        NSArray<NSString *> *names = @[ N(@"Light##shade"), N(@"Medium##shade"), N(@"Strong##shade") ];
        for (int i = 0; i < 3; ++i) {
            NSMenuItem *it = [sub addItemWithTitle:T(names[i]) action:nil keyEquivalent:@""];
            it.state = i == now ? NSControlStateValueOn : NSControlStateValueOff;
            ADIFBlockMenuItem(it, ^{
                settings::mapAreaShade.set(i);
                applyLook();
                fillLook();
            });
        }
        shade.submenu = sub;
    }
}

}  // namespace map
