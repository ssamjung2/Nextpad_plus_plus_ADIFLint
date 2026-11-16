// The Map's keyboard shortcuts, and a layer's own menu (right-click its name).
#import "Panels/Map/MapInternal.h"
#import "Foundation/L10n.h"
#import "Panels/Map/MapView.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "UI/Controls.h"

#include <algorithm>

using namespace adifhost;

namespace worldmap {

// ── Shortcuts: ⌘] and ⌘[ the list's next and previous row (chosen on the map); ⌘↩ New QSO with
// the spot chosen; ⌘L the map centred on what is chosen; ⌘D watch it, or stop; ⌘F the search ──

// The list's next or previous row (the first when none is), chosen on the map as a click on it would.
bool stepList(int by) {
    NSInteger n = mw.listTable.numberOfRows;
    if (!n || mw.listPanel.hidden) return false;
    NSInteger r = mw.listTable.selectedRow;
    NSInteger to = r < 0 ? 0 : std::clamp<NSInteger>(r + by, 0, n - 1);
    [mw.listTable selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)to] byExtendingSelection:NO];
    [mw.listTable scrollRowToVisible:to];
    return true;
}

bool mapShortcut(NSEvent *e) {
    NSEventModifierFlags mods = e.modifierFlags & NSEventModifierFlagDeviceIndependentFlagsMask & ~(NSEventModifierFlagNumericPad | NSEventModifierFlagFunction);
    NSString *k = e.charactersIgnoringModifiers.lowercaseString;
    if ([k isEqualToString:@"g"] && (mods == NSEventModifierFlagCommand || mods == (NSEventModifierFlagCommand | NSEventModifierFlagShift)))
        return stepOpportunity(mods & NSEventModifierFlagShift ? -1 : 1);  // as Find Next and Find Previous
    if (mods != NSEventModifierFlagCommand) return false;
    ADIFMapHit h = mw.view.selectedHit;
    if ([k isEqualToString:@"]"] || [k isEqualToString:@"["]) return stepList([k isEqualToString:@"]"] ? 1 : -1);
    if ([k isEqualToString:@"\r"]) {
        if (h.kind != ADIFMapHit::Spot) return false;
        useSelectedSpot();
        return true;
    }
    if ([k isEqualToString:@"l"]) {
        if (h.kind == ADIFMapHit::None) return false;
        centerChosen();
        return true;
    }
    if ([k isEqualToString:@"d"]) {
        std::string token = watchTokenFor(h);
        if (token.empty()) return false;
        toggleWatch(token);
        return true;
    }
    if ([k isEqualToString:@"f"]) {
        [mw.window makeFirstResponder:mw.findField];
        return true;
    }
    return false;
}

// A layer's own menu (right-click its name): its boxes; this layer only; how strongly worked
// areas are shaded.
void fillLayerMenu(NSMenu *menu) {
    [menu removeAllItems];
    std::string ident = ADIFStd(menu.title).substr(6);  // "layer:grid"
    const LayerUi *layer = nullptr;
    for (const LayerUi &l : kLayerUi)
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
    if (id == kLayerSpots) {  // as its row: All, Labels; and the lines from the spotters
        toggle(N(@"All"), mw.show[id]);
        toggle(N(@"Labels"), mw.labels[id]);
        toggle(N(@"Lines from the spotters"), mw.overlay[id]);
    } else {
        toggle(N(@"Worked"), mw.show[id]);
        toggle(N(@"All"), mw.overlay[id]);
        toggle(N(@"Labels"), mw.labels[id]);
    }
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *only = [menu addItemWithTitle:T(@"Only This Layer") action:nil keyEquivalent:@""];
    ADIFBlockMenuItem(only, ^{  // this one shown, with its labels; the other layers (not the spots) off
        for (const LayerUi &l : kLayerUi) {
            if (l.id == kLayerSpots) continue;
            bool me = l.id == id;
            if (mw.show[l.id]) mw.show[l.id].state = me ? NSControlStateValueOn : NSControlStateValueOff;
            mw.overlay[l.id].state = me ? NSControlStateValueOn : NSControlStateValueOff;
            if (me) mw.labels[l.id].state = NSControlStateValueOn;
        }
        layerChanged(id, 1);
    });
    if (layer->showKey && id != kLayerPota && id != kLayerIota) {
        NSMenuItem *shade = [menu addItemWithTitle:T(@"Worked Areas' Shading") action:nil keyEquivalent:@""];
        NSMenu *sub = [[NSMenu alloc] init];
        int now = number("mapAreaShade", 1, 2);
        NSArray<NSString *> *names = @[ N(@"Light##shade"), N(@"Medium##shade"), N(@"Strong##shade") ];
        for (int i = 0; i < 3; ++i) {
            NSMenuItem *it = [sub addItemWithTitle:T(names[i]) action:nil keyEquivalent:@""];
            it.state = i == now ? NSControlStateValueOn : NSControlStateValueOff;
            ADIFBlockMenuItem(it, ^{
                setSetting("mapAreaShade", std::to_string(i));
                applyStyle();
                fillStyle();
            });
        }
        shade.submenu = sub;
    }
}

}  // namespace worldmap
