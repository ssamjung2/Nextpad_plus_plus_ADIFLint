// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Interactive Map's checks on its panes and what they hold: the sidebar, the list and the selected panel hidden and shown (the
// map to the window's edges), sliding unless Reduce Motion is on, dragged and kept; More's Focus Map, Copy Map and Save View...;
// History's Quick Views, the Awards and Situation cards; the filters and the status bar; Center and the Home view; Map Display's
// reference layers, text size and hatching; a layer's menu; the Map at its smallest; the panes in each layout's console frame and back.
//
// Needs:    for panesInFrames(), the console open with the Map in a frame (OperatingConsole's startLogging).
// Never:    the Mac's own Reduce Motion: stood in for the whole run (on: a pane hidden or shown anywhere changes at once, as the other
//           surfaces' checks expect); the panes' checks turn it off to see a pane slide. The general pasteboard: Copy Map goes to the
//           run's own (gClipboard).

#import "Harness.h"
#import "Parts.h"

#import <objc/runtime.h>

namespace interactivemap {

namespace {

bool reduceMotion = true;  // what NSWorkspace's accessibilityDisplayShouldReduceMotion answers in this run

// The stand-in, made before the plugin loads: NSWorkspace's getter (macOS 10.12) answers reduceMotion.
__attribute__((constructor)) void standInReduceMotion() {
    Method getter = class_getInstanceMethod(NSWorkspace.class, @selector(accessibilityDisplayShouldReduceMotion));
    if (getter) method_setImplementation(getter, imp_implementationWithBlock(^BOOL(id) { return reduceMotion; }));
}

// The map's area in its window's coordinates, as laid out now (none forced: a slide is seen as it is).
NSRect mapAt() { return [mapView convertRect:mapView.bounds toView:nil]; }

// Whether the map reaches the edges of the Map's content, left and right, and the rule over the footer: no strip left by a hidden
// pane.
bool mapAtEdges() {
    NSView *content = mapView.window.contentView;
    NSRect m = mapAt(), body = inWindow(@"map.body.split");
    return content && !NSIsEmptyRect(body) && NSMinX(m) <= NSMinX(content.frame) + 0.5 && NSMaxX(m) >= NSMaxX(content.frame) - 0.5 &&
           NSMinY(m) <= NSMinY(body) + 0.5;
}

// Whether the map reaches the left edge of the Map's content (the sidebar hidden).
bool mapAtLeftEdge() {
    NSView *content = mapView.window.contentView;
    return content && NSMinX(mapAt()) <= NSMinX(content.frame) + 0.5;
}

// A pane's width (the sidebar's, the selected panel's) or the list's height, as laid out now.
CGFloat widthOf(NSString *ident) { return inWindow(ident).size.width; }
CGFloat listHeight() { return inWindow(@"map.list").size.height; }

// The split view a pane is in, and the index of its place there (AppKit wraps an item's view in a view of its own).
NSSplitView *splitHolding(NSString *pane, NSInteger *index) {
    NSView *v = mapControl(pane);
    while (v.superview && ![v.superview isKindOfClass:NSSplitView.class]) v = v.superview;
    NSSplitView *split = (NSSplitView *)v.superview;
    if (index) *index = split ? (NSInteger)[split.arrangedSubviews indexOfObject:v] : -1;
    return split;
}

// The divider at a pane's inner edge (the sidebar's trailing one; the selected panel's leading one; the one over the list) dragged as a
// person drags it: pressed, moved to `to` (the split view's coordinate along its axis, flipped: from its left or its top) in steps,
// released. A timer posts the moves and the release one by one while the split view's own tracking waits for them, so the panes are
// laid out between the moves, as they are under a person's hand.
void dragDivider(NSString *pane, CGFloat to) {
    NSInteger index = -1;
    NSSplitView *split = splitHolding(pane, &index);
    NSInteger divider = [pane isEqualToString:@"map.sidebar"] ? index : index - 1;
    if (!split || divider < 0 || divider + 1 >= (NSInteger)split.arrangedSubviews.count) return;
    NSRect before = split.arrangedSubviews[(NSUInteger)divider].frame;
    CGFloat at = (split.vertical ? NSMaxX(before) : NSMaxY(before)) + split.dividerThickness / 2;
    NSWindow *w = split.window;
    auto event = [&](NSEventType type, CGFloat along) {
        NSPoint p = split.vertical ? NSMakePoint(along, NSMidY(split.bounds)) : NSMakePoint(NSMidX(split.bounds), along);
        return [NSEvent mouseEventWithType:type location:[split convertPoint:p toView:nil] modifierFlags:0
                                 timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:w.windowNumber context:nil eventNumber:0
                                clickCount:1 pressure:type == NSEventTypeLeftMouseUp ? 0 : 1];
    };
    auto drain = [] {  // a mouse event another check left in the queue would end the drag at once, or begin the next
        while ([NSApp nextEventMatchingMask:NSEventMaskLeftMouseDown | NSEventMaskLeftMouseUp | NSEventMaskLeftMouseDragged untilDate:nil
                                     inMode:NSDefaultRunLoopMode dequeue:YES]) {
        }
    };
    drain();
    __block int sent = 0;
    NSTimer *feed = [NSTimer timerWithTimeInterval:0.02 repeats:YES block:^(NSTimer *t) {
        ++sent;
        if (sent <= 8) [NSApp postEvent:event(NSEventTypeLeftMouseDragged, at + (to - at) * sent / 8) atStart:NO];
        else [NSApp postEvent:event(NSEventTypeLeftMouseUp, to) atStart:NO], [t invalidate];
    }];
    [NSRunLoop.currentRunLoop addTimer:feed forMode:NSRunLoopCommonModes];
    [split mouseDown:event(NSEventTypeLeftMouseDown, at)];
    [feed invalidate];  // (a press not on the divider returns at once)
    drain();
    pump(0.05);
    [w.contentView layoutSubtreeIfNeeded];
}

// Where the divider at a pane's inner edge is dragged to for the pane to be `size` wide (or high): in its split view's coordinates.
CGFloat toSize(NSString *pane, CGFloat size) {
    NSSplitView *split = splitHolding(pane, nullptr);
    if ([pane isEqualToString:@"map.sidebar"]) return size + split.dividerThickness / 2;
    CGFloat whole = split.vertical ? NSWidth(split.bounds) : NSHeight(split.bounds);
    return whole - size - split.dividerThickness / 2;
}

// The Map's window brought to a content size as a person drags its corner: in steps, each laid out (what wraps, wraps; what gives
// way, gives way) with the run loop turned between; it stops where its content allows.
void dragWindowTo(NSWindow *w, NSSize content) {
    NSRect from = w.frame;
    CGFloat chromeWide = NSWidth(from) - NSWidth(w.contentView.frame), chromeHigh = NSHeight(from) - NSHeight(w.contentView.frame);
    for (int i = 1; i <= 10; ++i) {
        CGFloat wide = NSWidth(from) + (content.width + chromeWide - NSWidth(from)) * i / 10;
        CGFloat high = NSHeight(from) + (content.height + chromeHigh - NSHeight(from)) * i / 10;
        [w setFrame:NSMakeRect(NSMinX(from), NSMinY(from), wide, high) display:YES];
        [w.contentView layoutSubtreeIfNeeded];
        pump(0.02);
    }
    [w.contentView layoutSubtreeIfNeeded];
}

// A stored pane size, as the ini has it now (-1 none).
double kept(const char *key) {
    std::string v = iniValue(key);
    return v.empty() ? -1 : std::atof(v.c_str());
}

}  // namespace

#pragma mark - The panes

void panes() {
    {  // The panes: the sidebar, the list under the map and the selected panel, each hidden (the map
       // takes the room) and shown again at its size
        [mapw.contentView layoutSubtreeIfNeeded];
        CGFloat wide = mapView.frame.size.width, tall = mapView.frame.size.height, sideWidth = inWindow(@"map.sidebar").size.width;
        NSArray<NSButton *> *toggles = @[
            (NSButton *)mapControl(@"map.sidebar.toggle"), (NSButton *)mapControl(@"map.list.toggle"),
            (NSButton *)mapControl(@"map.selected.toggle")
        ];
        for (NSButton *t in toggles) [t performClick:nil];
        [mapw.contentView layoutSubtreeIfNeeded];
        CHECK(toggles.count == 3 && !shown(@"map.sidebar") && !shown(@"map.list") && !shown(@"map.selected") &&
                  mapView.frame.size.width > wide + 400 && mapView.frame.size.height > tall + 100 && overlaps(mapw.contentView) == 0,
              "the panes hidden: the map %.0f x %.0f, was %.0f x %.0f", mapView.frame.size.width, mapView.frame.size.height, wide, tall);
        CHECK(mapAtEdges(), "the panes hidden: the map to the panes' edges, no strip left by a hidden pane (the map %.1f to %.1f, the panes %.1f "
              "to %.1f)", NSMinX(mapAt()), NSMaxX(mapAt()), NSMinX(inWindow(@"map.body.split")), NSMaxX(inWindow(@"map.body.split")));
        snapshot(mapw, "map-panes-hidden");
        for (NSButton *t in toggles) [t performClick:nil];
        [mapw.contentView layoutSubtreeIfNeeded];
        CHECK(shown(@"map.sidebar") && shown(@"map.list") && shown(@"map.selected") && std::fabs(mapView.frame.size.width - wide) < 3 &&
                  std::fabs(mapView.frame.size.height - tall) < 3 && std::fabs(inWindow(@"map.sidebar").size.width - sideWidth) < 3,
              "and shown again at their sizes (%.0f x %.0f, was %.0f x %.0f; sidebar %.0f, was %.0f)", mapView.frame.size.width,
              mapView.frame.size.height, wide, tall, inWindow(@"map.sidebar").size.width, sideWidth);
        {  // More's own three: Focus Map (the map alone, then the panes back; ticked while alone), Copy Map, Save View...
            bool there = moreItem(@"map.toolbar.focus");
            [toggles[1] performClick:nil];  // the list hidden first: Focus Map brings back only the panes it hid
            chooseMore(@"map.toolbar.focus");
            [mapw.contentView layoutSubtreeIfNeeded];
            bool alone = !shown(@"map.sidebar") && !shown(@"map.list") && !shown(@"map.selected") &&
                         moreItem(@"map.toolbar.focus").state == NSControlStateValueOn;
            bool focusEdges = mapAtEdges();
            NSRect focusMap = mapAt();
            chooseMore(@"map.toolbar.focus");
            [mapw.contentView layoutSubtreeIfNeeded];
            bool back = shown(@"map.sidebar") && !shown(@"map.list") && shown(@"map.selected") &&
                        moreItem(@"map.toolbar.focus").state == NSControlStateValueOff;
            [toggles[1] performClick:nil];
            CHECK(there && alone && back, "More's Focus Map: the map alone, ticked (%d), then the panes it hid back (%d)", alone, back);
            CHECK(focusEdges, "Focus Map: the map to the panes' edges (%.1f to %.1f, %.1f high)", NSMinX(focusMap), NSMaxX(focusMap),
                  NSHeight(focusMap));
            NSPasteboard *pb = gClipboard;
            [pb clearContents];
            chooseMore(@"map.toolbar.copy");
            NSData *copied = [pb dataForType:NSPasteboardTypePNG];
            NSBitmapImageRep *copiedRep = copied ? [NSBitmapImageRep imageRepWithData:copied] : nil;
            CHECK(copiedRep && copiedRep.pixelsWide == (NSInteger)(mapView.bounds.size.width * 2) && [pb dataForType:NSPasteboardTypeTIFF],
                  "Copy Map: the map as a PNG (and TIFF) on the clipboard, %ld px wide", (long)copiedRep.pixelsWide);
            chooseMore(@"map.toolbar.saveview");
            pump(0.2);
            NSTextField *named = nil;
            for (NSWindow *w in NSApp.windows)
                if (!named && w.visible) named = (NSTextField *)viewWithIdentifier(w.contentView, @"map.views.name");
            CHECK(named, "More's Save View... asks for the view's name");
            for (NSWindow *w in [NSApp.windows copy])
                if (viewWithIdentifier(w.contentView, @"map.views.name")) [w orderOut:nil];
        }
        {  // A divider dragged, in a window 1,100 wide: the selected panel's past the map's least, the sidebar gives way to its least and
           // the map keeps 420; the sidebar's past its most stops at 380; the list's keeps the map 240 high and itself 110. Each size
           // dragged to is kept (the ini) and comes back when its pane shows again. Then all as they were.
            NSRect was = mapw.frame;
            [mapw.contentView layoutSubtreeIfNeeded];
            CGFloat side = widthOf(@"map.sidebar"), sel = widthOf(@"map.selected"), list = listHeight();
            dragDivider(@"map.sidebar", toSize(@"map.sidebar", 372));  // room for it to give
            CGFloat sideWide = widthOf(@"map.sidebar");
            dragWindowTo(mapw, NSMakeSize(1100, NSHeight(mapw.contentView.frame)));
            CGFloat whole = NSWidth(mapw.contentView.bounds);
            auto middle = [] { return inWindow(@"map.middle.split").size.width; };
            dragDivider(@"map.selected", toSize(@"map.selected", whole - 2 - 420 - 280));  // past what the map and the sidebar can give
            CGFloat sideLeast = widthOf(@"map.sidebar"), mapLeast = middle(), selWide = widthOf(@"map.selected");
            CHECK(std::fabs(sideWide - 372) < 0.5 && sideLeast >= 279.5 && sideLeast < sideWide - 0.5 && std::fabs(mapLeast - 420) < 0.5 &&
                      selWide > sel + 10 && std::fabs(sideLeast + mapLeast + selWide + 2 - whole) < 1,
                  "the selected panel's divider dragged past the map's least, in a window %.0f wide: the sidebar gives way to its least (%.0f, "
                  "was %.0f), the map keeps 420 (%.0f), the selected panel %.0f wide (was %.0f)", whole, sideLeast, sideWide, mapLeast, selWide, sel);
            bool written = kept("mapSidebarWidth") == std::lround(sideLeast) && kept("mapSelectedWidth") == std::lround(selWide);
            NSButton *sideToggle = (NSButton *)mapControl(@"map.sidebar.toggle"), *selToggle = (NSButton *)mapControl(@"map.selected.toggle");
            for (NSButton *t in @[ sideToggle, selToggle, sideToggle, selToggle ]) [t performClick:nil];
            [mapw.contentView layoutSubtreeIfNeeded];
            bool readBack = std::fabs(widthOf(@"map.sidebar") - sideLeast) < 0.5 && std::fabs(widthOf(@"map.selected") - selWide) < 0.5;
            CHECK(written && readBack, "the widths dragged to kept: mapSidebarWidth %.0f, mapSelectedWidth %.0f; hidden and shown, %.0f and %.0f",
                  kept("mapSidebarWidth"), kept("mapSelectedWidth"), widthOf(@"map.sidebar"), widthOf(@"map.selected"));
            [mapw setFrame:was display:YES];
            [mapw.contentView layoutSubtreeIfNeeded];
            dragDivider(@"map.selected", toSize(@"map.selected", sel));
            dragDivider(@"map.sidebar", toSize(@"map.sidebar", 600));  // the sidebar past its most
            CGFloat sideMost = widthOf(@"map.sidebar");
            CHECK(std::fabs(sideMost - 380) < 0.5 && kept("mapSidebarWidth") == 380 && middle() >= 419.5,
                  "the sidebar's divider dragged past its most: 380 wide (%.0f), kept so (%.0f)", sideMost, kept("mapSidebarWidth"));
            dragDivider(@"map.list", toSize(@"map.list", 170));  // the list 170 high
            CGFloat list170 = listHeight();
            NSButton *listToggle = (NSButton *)mapControl(@"map.list.toggle");
            [listToggle performClick:nil], [listToggle performClick:nil];
            [mapw.contentView layoutSubtreeIfNeeded];
            bool listKept = std::fabs(list170 - 170) < 0.5 && kept("mapListHeight") == 170 && std::fabs(listHeight() - 170) < 0.5;
            dragDivider(@"map.list", toSize(@"map.list", 20));  // the list past its least
            CGFloat listLeast = listHeight();
            dragDivider(@"map.list", 10);  // the map past its least
            CGFloat mapLow = mapAt().size.height;
            CHECK(listKept && std::fabs(listLeast - 110) < 0.5 && mapLow >= 239.5,
                  "the list's divider: 170 high kept and shown again so (%d); past its least, 110 (%.0f); the map keeps 240 high (%.0f)", listKept,
                  listLeast, mapLow);
            dragDivider(@"map.list", toSize(@"map.list", list));
            dragDivider(@"map.sidebar", toSize(@"map.sidebar", side));
            [mapw.contentView layoutSubtreeIfNeeded];
            CHECK(std::fabs(widthOf(@"map.sidebar") - side) < 0.5 && std::fabs(widthOf(@"map.selected") - sel) < 0.5 &&
                      std::fabs(listHeight() - list) < 0.5,
                  "the panes dragged back as they were: %.0f, %.0f, %.0f (were %.0f, %.0f, %.0f)", widthOf(@"map.sidebar"),
                  widthOf(@"map.selected"), listHeight(), side, sel, list);
        }
        {  // Reduce Motion off: a pane hidden or shown slides (seen part-way; its view hidden once it has gone, the map then at the edge).
           // Turned on, the next is at once: it is asked each time, so a change to it is followed without a restart.
            reduceMotion = false;
            NSButton *sideToggle = (NSButton *)mapControl(@"map.sidebar.toggle");
            [mapw.contentView layoutSubtreeIfNeeded];
            CGFloat from = NSMinX(mapAt()), side = widthOf(@"map.sidebar");
            [sideToggle performClick:nil];
            bool startsShown = shown(@"map.sidebar"), partWay = false, backPartWay = false;
            waitUntil(
                [&] {
                    CGFloat x = NSMinX(mapAt());
                    partWay |= x > 1 && x < from - 1;
                    return !shown(@"map.sidebar");
                },
                3);
            [mapw.contentView layoutSubtreeIfNeeded];
            bool gone = !shown(@"map.sidebar") && mapAtLeftEdge();
            [sideToggle performClick:nil];
            waitUntil(
                [&] {
                    CGFloat x = NSMinX(mapAt());
                    backPartWay |= x > 1 && x < from - 1;
                    return std::fabs(x - from) < 0.5;
                },
                3);
            pump(0.1);
            [mapw.contentView layoutSubtreeIfNeeded];
            bool back = shown(@"map.sidebar") && std::fabs(widthOf(@"map.sidebar") - side) < 0.5;
            CHECK(startsShown && partWay && gone && backPartWay && back,
                  "Reduce Motion off: the sidebar slides away (shown as it starts %d, seen part-way %d, gone with the map at the edge %d) and "
                  "back (part-way %d, at its width %d: %.0f, was %.0f)", startsShown, partWay, gone, backPartWay, back, widthOf(@"map.sidebar"),
                  side);
            reduceMotion = true;
            [sideToggle performClick:nil];
            bool atOnce = !shown(@"map.sidebar") && mapAtLeftEdge();
            [sideToggle performClick:nil];
            [mapw.contentView layoutSubtreeIfNeeded];
            bool backAtOnce = shown(@"map.sidebar") && std::fabs(widthOf(@"map.sidebar") - side) < 0.5;
            CHECK(atOnce && backAtOnce, "Reduce Motion turned on: the sidebar hidden and shown again at once (%d, %d)", atOnce, backAtOnce);
        }
        {  // VoiceOver: each split view a split group, its dividers splitters (AppKit's own: their values are the dividers' places).
            NSView *bodySplit = mapControl(@"map.body.split"), *middleSplit = mapControl(@"map.middle.split");
            auto splitters = [](NSView *v) {
                int n = 0;
                for (id child in v.accessibilityChildren)
                    if ([[child accessibilityRole] isEqualToString:NSAccessibilitySplitterRole]) ++n;
                return n;
            };
            CHECK([bodySplit.accessibilityRole isEqualToString:NSAccessibilitySplitGroupRole] &&
                      [middleSplit.accessibilityRole isEqualToString:NSAccessibilitySplitGroupRole] && splitters(bodySplit) == 2 &&
                      splitters(middleSplit) == 1,
                  "VoiceOver: the panes' split groups (%s, %s), %d and %d splitters", bodySplit.accessibilityRole.UTF8String,
                  middleSplit.accessibilityRole.UTF8String, splitters(bodySplit), splitters(middleSplit));
        }
        // History's Quick Views: the log, and what it reached on each layer; one chosen shows that layer's worked
        // areas among all of it; a layer changed by hand leaves none chosen.
        NSTableView *views = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.views");
        auto viewCell = [&](NSInteger row) {
            return (NSTableCellView *)[views.delegate tableView:views viewForTableColumn:views.tableColumns.firstObject row:row];
        };
        auto viewCount = [&](NSInteger row) -> NSString * {
            for (NSView *v in viewCell(row).subviews)
                if ([v.identifier isEqualToString:@"count"]) return ((NSTextField *)v).stringValue;
            return @"";
        };
        auto chooseView = [&](NSInteger row) { [views selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)row] byExtendingSelection:NO]; };
        auto on = [&](NSString *kind, NSString *layer) { return mapBox(kind, layer).state == NSControlStateValueOn; };
        CHECK(views && [views.dataSource numberOfRowsInTableView:views] == 11 && [viewCell(0).textField.stringValue isEqualToString:@"All QSOs"] &&
                  [viewCount(0) isEqualToString:@"5"] && [viewCell(1).textField.stringValue isEqualToString:@"Needs confirmation"] &&
                  [viewCell(2).textField.stringValue isEqualToString:@"Grid squares"] && [viewCount(2) isEqualToString:@"4"] &&
                  [viewCell(4).textField.stringValue isEqualToString:@"US states"],
              "History's Quick Views: %s %s, %s %s", viewCell(0).textField.stringValue.UTF8String, viewCount(0).UTF8String,
              viewCell(2).textField.stringValue.UTF8String, viewCount(2).UTF8String);
        // Needs confirmation: the QSOs not confirmed (the Confirmed menu set for it), put back by another view.
        NSPopUpButton *confirmedMenu = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.filter.confirmed");
        NSString *unconfirmed = viewCount(1);
        chooseView(1);
        CHECK(views.selectedRow == 1 && [confirmedMenu.titleOfSelectedItem isEqualToString:@"Not confirmed"] && unconfirmed.integerValue > 0 &&
                  unconfirmed.integerValue < 5 && [viewCount(0) isEqualToString:unconfirmed] && on(@"show", @"grid") && on(@"show", @"countries"),
              "Needs confirmation: the %s QSOs not confirmed (All QSOs now %s), Confirmed: %s", unconfirmed.UTF8String, viewCount(0).UTF8String,
              confirmedMenu.titleOfSelectedItem.UTF8String);
        chooseView(4);
        CHECK(views.selectedRow == 4 && on(@"show", @"states") && on(@"overlay", @"states") && !on(@"show", @"grid") && !on(@"show", @"countries") &&
                  [confirmedMenu.titleOfSelectedItem isEqualToString:@"All QSOs"] && [viewCount(0) isEqualToString:@"5"],
              "US states chosen: the worked states among all of them, the squares and countries not shaded; the Confirmed menu put back");
        snapshot(mapw, "map-view-states");
        setBox(mapBox(@"show", @"cq"), true);
        CHECK(views.selectedRow == -1, "a layer changed by hand: no Quick View chosen");
        chooseView(0);
        CHECK(views.selectedRow == 0 && on(@"show", @"grid") && on(@"show", @"countries") && on(@"show", @"pota") && !on(@"show", @"states") &&
                  !on(@"show", @"cq"),
              "All QSOs: squares, countries and parks again");
        {  // Save View...: US states with CQ zones too, saved as your own; All QSOs, then it again; removed from its menu.
            chooseView(4);
            setBox(mapBox(@"show", @"cq"), true);
            [(NSButton *)viewWithIdentifier(mapw.contentView, @"map.views.save") performClick:nil];
            pump(0.2);
            NSTextField *name = nil;
            NSButton *saveOk = nil;
            for (NSWindow *w in NSApp.windows) {
                if (!name) name = (NSTextField *)viewWithIdentifier(w.contentView, @"map.views.name");
                if (!saveOk) saveOk = (NSButton *)viewWithIdentifier(w.contentView, @"map.views.saveok");
            }
            name.stringValue = @"States and CQ";
            [saveOk performClick:nil];
            pump(0.2);
            NSInteger rowsNow = [views.dataSource numberOfRowsInTableView:views];
            bool saved = rowsNow == 12 && [viewCell(11).textField.stringValue isEqualToString:@"States and CQ"] && views.selectedRow == 11;
            chooseView(0);
            bool back = !on(@"show", @"states") && !on(@"show", @"cq");
            chooseView(11);
            bool mine = on(@"show", @"states") && on(@"show", @"cq") && !on(@"show", @"grid") && views.selectedRow == 11;
            NSMenu *viewMenu = views.menu;
            [viewMenu.delegate menuNeedsUpdate:viewMenu];
            NSString *removeTitle = viewMenu.numberOfItems ? [viewMenu itemAtIndex:0].title : @"";
            if (viewMenu.numberOfItems) [viewMenu performActionForItemAtIndex:0];
            for (NSWindow *w in [NSApp.windows copy])
                if (viewWithIdentifier(w.contentView, @"map.views.saving")) [w orderOut:nil];
            CHECK(name && saved && back && mine && [removeTitle isEqualToString:@"Remove \u201CStates and CQ\u201D"] &&
                      [views.dataSource numberOfRowsInTableView:views] == 11,
                  "your own Quick View: saved (%ld rows), chosen again (%d), removed (%s)", (long)rowsNow, mine, removeTitle.UTF8String);
            chooseView(0);
        }
        {  // Awards (History): DXCC and WAS toward their goals; a name shows its layer.
            NSView *awards = viewWithIdentifier(mapw.contentView, @"map.awards");
            NSMutableArray *labels = [NSMutableArray array];
            collect(awards, NSTextField.class, labels);
            NSMutableArray *texts = [NSMutableArray array];
            for (NSTextField *f in labels) [texts addObject:f.stringValue];
            NSString *all = [texts componentsJoinedByString:@"|"];
            NSButton *was = findButton(awards, @"WAS");
            [was performClick:nil];
            pump(0.2);
            CHECK(shown(@"map.group.awards") && [all containsString:@" / 100"] && [all containsString:@" / 50"] && [all containsString:@" / 40"] &&
                      was && views.selectedRow == 4 && on(@"show", @"states"),
                  "Awards: %s; WAS shows the US states (%ld)", all.UTF8String, (long)views.selectedRow);
            chooseView(0);
        }
        {  // The Situation card's rows in a narrow panel give way as the Awards card's do: the names cut short first, the numbers (and
           // their column heads) kept whole; each at the Awards card's priorities.
            NSGridView *stats = (NSGridView *)viewWithIdentifier(mapw.contentView, @"map.stats"),
                       *awards = (NSGridView *)viewWithIdentifier(mapw.contentView, @"map.awards");
            auto resist = [](NSView *v) { return [v contentCompressionResistancePriorityForOrientation:NSLayoutConstraintOrientationHorizontal]; };
            float nameAt = awards.numberOfRows ? resist([awards cellAtColumnIndex:0 rowIndex:0].contentView) : -1,
                  countAt = awards.numberOfRows ? resist([awards cellAtColumnIndex:1 rowIndex:0].contentView) : -1;
            std::string unlike;
            int looked = 0;
            for (NSInteger r = 0; r < stats.numberOfRows; ++r)
                for (NSInteger c = 0; c < stats.numberOfColumns; ++c) {
                    NSView *v = [stats cellAtColumnIndex:c rowIndex:r].contentView;
                    if (![v isKindOfClass:NSControl.class] || (c > 0 && v == [stats cellAtColumnIndex:c - 1 rowIndex:r].contentView)) continue;
                    ++looked;
                    float want = c == 0 ? nameAt : countAt;
                    if (resist(v) != want)
                        unlike += std::string("; ") + (((NSControl *)v).stringValue.UTF8String ?: "?") + " " + std::to_string((int)resist(v));
                }
            CHECK(stats && looked >= 10 && nameAt > 0 && countAt > nameAt && unlike.empty(),
                  "the Situation card's names give way before its numbers, as the Awards card's (names %.0f, numbers %.0f; %d looked at%s)",
                  nameAt, countAt, looked, unlike.empty() ? ", each so" : unlike.c_str());
        }
        // The filter bar: the status bar says what the map shows (the QSOs and their dates); a filter on, Clear can clear it; the
        // continent menu; confirmation by service; a custom range of dates; More Filters' records and distance (a tag, which removes
        // it when clicked).
        NSPopUpButton *bands = findPopupWith(mapw.contentView, @"All bands");
        NSButton *clearButton = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.filter.clear");
        NSTextField *scope = (NSTextField *)viewWithIdentifier(mapw.contentView, @"map.scope");
        CHECK([scope.stringValue hasPrefix:@"5 QSOs on the map"] && !clearButton.enabled, "the toolbar says what the map shows: %s",
              scope.stringValue.UTF8String);
        CGFloat allWide = bands.cell.cellSize.width;
        [bands selectItemWithTitle:@"15m"];
        [bands sendAction:bands.action to:bands.target];
        CHECK([bands.cell respondsToSelector:@selector(prefix)] && [[(id)bands.cell prefix] isEqualToString:@"Band:"] &&
                  bands.cell.cellSize.width > allWide && [clearButton.title isEqualToString:@"Clear (1)"] &&
                  [clearButton.toolTip isEqualToString:@"Clear: 15m"],
              "the band menu says Band: while it filters (%.0f, was %.0f); %s, %s", bands.cell.cellSize.width, allWide, clearButton.title.UTF8String,
              clearButton.toolTip.UTF8String);
        {  // The status bar's log (the station, the log, its QSOs), and when confirmations were last downloaded (a click opens Uploads &
           // Confirmations).
            NSView *footer = viewWithIdentifier(mapw.contentView, @"map.footer");
            NSTextField *title = (NSTextField *)viewWithIdentifier(mapw.contentView, @"map.summary");
            NSButton *synced = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.synced");
            [synced performClick:nil];
            pump(0.2);
            NSWindow *sync = nil;
            for (NSWindow *w in NSApp.windows)
                if (w.visible && [w.title isEqualToString:@"Uploads & Confirmations"]) sync = w;
            CHECK([title.stringValue containsString:@"map.adi  ·  1 QSO"] && [title isDescendantOf:footer] && [synced isDescendantOf:footer] &&
                      [synced.title hasPrefix:@"QSL"] && sync,
                  "the status bar: %s; %s opens Uploads & Confirmations", title.stringValue.UTF8String, synced.title.UTF8String);
            [sync orderOut:nil];
        }
        CHECK(clearButton.enabled && [scope.stringValue hasPrefix:@"1 of 5 QSOs on the map"], "one filter on: Clear enabled, %s",
              scope.stringValue.UTF8String);
        [bands selectItemAtIndex:0];
        [bands sendAction:bands.action to:bands.target];
        NSPopUpButton *continents = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.filter.continent");
        [continents selectItemWithTitle:@"Europe"];
        [continents sendAction:continents.action to:continents.target];
        CHECK([scope.stringValue hasPrefix:@"1 of 5 QSOs on the map"] && clearButton.enabled, "the continent menu: Europe's QSO (%s)",
              scope.stringValue.UTF8String);
        [continents selectItemAtIndex:0];
        [continents sendAction:continents.action to:continents.target];
        // Confirmation by service: on LoTW and not on LoTW split the log.
        {
            NSPopUpButton *confirmedBy = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.filter.confirmed");
            auto pickTitle = [&](NSPopUpButton *p, NSString *title) {
                [p selectItemWithTitle:title];
                [p sendAction:p.action to:p.target];
                return scope.stringValue.integerValue;
            };
            NSInteger lotw = pickTitle(confirmedBy, @"Confirmed on LoTW"), notLotw = pickTitle(confirmedBy, @"Not confirmed on LoTW"),
                      anyWay = pickTitle(confirmedBy, @"Confirmed");
            pickTitle(confirmedBy, @"All QSOs");
            CHECK(confirmedBy.numberOfItems == 7 && lotw + notLotw == 5 && lotw <= anyWay && scope.stringValue.integerValue == 5,
                  "confirmed on LoTW %ld, not on LoTW %ld, by any %ld", (long)lotw, (long)notLotw, (long)anyWay);
            // Custom Range: the dates from one day to another; none in 1990, all of them 1900 to 2100.
            NSPopUpButton *datesMenu = findPopupWith(mapw.contentView, @"Last 30 days");
            [datesMenu selectItemAtIndex:4];
            [datesMenu sendAction:datesMenu.action to:datesMenu.target];
            pump(0.2);
            NSDatePicker *from = nil, *to = nil;
            for (NSWindow *w in NSApp.windows) {
                if (!from) from = (NSDatePicker *)viewWithIdentifier(w.contentView, @"map.dates.from");
                if (!to) to = (NSDatePicker *)viewWithIdentifier(w.contentView, @"map.dates.to");
            }
            NSDateFormatter *day = [[NSDateFormatter alloc] init];
            day.dateFormat = @"yyyyMMdd";
            day.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
            day.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
            auto range = [&](NSString *a, NSString *b) {
                from.dateValue = [day dateFromString:a];
                to.dateValue = [day dateFromString:b];
                [to sendAction:to.action to:to.target];
                return scope.stringValue.integerValue;
            };
            NSInteger in1990 = range(@"19900101", @"19901231");
            NSString *rangeTitle = datesMenu.titleOfSelectedItem;
            NSInteger wide = range(@"19000101", @"21001231");
            CHECK(from && to && in1990 == 0 && [rangeTitle isEqualToString:@"1990-01-01 to 1990-12-31"] && wide == 5 &&
                      datesMenu.indexOfSelectedItem == 4,
                  "a custom range of dates: %ld in 1990 (%s), %ld 1900 to 2100", (long)in1990, rangeTitle.UTF8String, (long)wide);
            for (NSWindow *w in [NSApp.windows copy])
                if (viewWithIdentifier(w.contentView, @"map.dates")) [w orderOut:nil];
            [datesMenu selectItemAtIndex:0];
            [datesMenu sendAction:datesMenu.action to:datesMenu.target];
            // More Filters: which records (those without a grid square), and how far from your station.
            [(NSButton *)viewWithIdentifier(mapw.contentView, @"map.filter.more") performClick:nil];
            pump(0.2);
            NSPopUpButton *recordsMenu = nil;
            NSTextField *withinField = nil;
            for (NSWindow *w in NSApp.windows) {
                if (!recordsMenu) recordsMenu = (NSPopUpButton *)viewWithIdentifier(w.contentView, @"map.filter.records");
                if (!withinField) withinField = (NSTextField *)viewWithIdentifier(w.contentView, @"map.filter.within");
            }
            NSInteger noGrid = pickTitle(recordsMenu, @"Without a grid square");
            pickTitle(recordsMenu, @"All records");
            withinField.stringValue = @"1";
            [withinField sendAction:withinField.action to:withinField.target];
            NSInteger near = scope.stringValue.integerValue;
            NSButton *withinChip = nil;
            for (NSView *v in viewWithIdentifier(mapw.contentView, @"map.chips").subviews)
                if ([v isKindOfClass:NSButton.class] && [((NSButton *)v).title hasPrefix:@"Within 1 km"]) withinChip = (NSButton *)v;
            [withinChip performClick:nil];
            CHECK(noGrid == 1 && withinField.enabled && near < 5 && withinChip && scope.stringValue.integerValue == 5 &&
                      withinField.stringValue.length == 0,
                  "More Filters: %ld QSO without a grid square; %ld within 1 km of the station, its tag removes it (%d %d %s, %s)", (long)noGrid,
                  (long)near, withinField.enabled, withinChip != nil, scope.stringValue.UTF8String, withinField.stringValue.UTF8String);
            for (NSWindow *w in [NSApp.windows copy])
                if (viewWithIdentifier(w.contentView, @"map.filters")) [w orderOut:nil];
        }
        // Center: the map on what was chosen, at its zoom.
        [findButton(mapw.contentView, @"World") performClick:nil];
        [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, pointFor(12.43, 41.9), 1)];  // 1A's dot
        [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, pointFor(12.43, 41.9), 1)];
        for (int i = 0; i < 3; ++i) [findButton(mapw.contentView, @"+") performClick:nil];  // about the middle: the dot moves off it
        std::string zoomBefore = zoomShown();
        NSButton *center = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.center");
        [center performClick:nil];
        NSRect clear = ((NSValue *)[mapView valueForKey:@"clearRect"]).rectValue;
        NSPoint middle = [mapView convertPoint:NSMakePoint(NSMidX(clear), NSMidY(clear)) toView:nil], dot = pointFor(12.43, 41.9);
        CHECK(center.enabled && std::hypot(dot.x - middle.x, dot.y - middle.y) < 3 && zoomShown() == zoomBefore,
              "Center: 1A's dot in the middle of the map (%.1f px off), at the same zoom (%s, was %s)",
              std::hypot(dot.x - middle.x, dot.y - middle.y), zoomShown().c_str(), zoomBefore.c_str());
        {  // Home view: this view set as Home (the Home button's menu); World, then Home comes back to it; forgotten, it can't be again.
            NSButton *homeButton = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.home");
            NSMenu *homeMenu = homeButton.menu;
            [homeMenu.delegate menuNeedsUpdate:homeMenu];
            bool nothingToForget = homeMenu.numberOfItems == 2 && ![homeMenu itemAtIndex:1].enabled;
            [homeMenu performActionForItemAtIndex:0];
            [findButton(mapw.contentView, @"World") performClick:nil];
            [homeButton performClick:nil];
            NSPoint again = pointFor(12.43, 41.9);
            double off = std::hypot(again.x - middle.x, again.y - middle.y);
            [homeMenu.delegate menuNeedsUpdate:homeMenu];
            bool canForget = [homeMenu itemAtIndex:1].enabled;
            [homeMenu performActionForItemAtIndex:1];
            [homeMenu.delegate menuNeedsUpdate:homeMenu];
            CHECK(nothingToForget && off < 3 && zoomShown() == zoomBefore && canForget && ![homeMenu itemAtIndex:1].enabled,
                  "the Home view: back to the view set (%.1f px off, %s), then forgotten", off, zoomShown().c_str());
        }
        // Reference layers: faint and strong draw the grid and the overlays differently.
        [findButton(mapw.contentView, @"World") performClick:nil];
        setBox(mapBox(@"overlay", @"grid"), true);
        CHECK(mapDisplayPick(@"reference", @"Faint"), "Style Options: Reference layers Faint");
        NSData *faint = [mapImage() TIFFRepresentation];
        mapDisplayPick(@"reference", @"Strong");
        NSData *strong = [mapImage() TIFFRepresentation];
        CHECK(faint.length && ![faint isEqualToData:strong], "faint and strong reference layers differ");
        mapDisplayPick(@"reference", @"Subtle");
        {  // Larger map text (the legend taller), and the worked areas not confirmed hatched (the map differs).
            CGFloat legendTall = ((NSValue *)[mapView valueForKey:@"legendFrame"]).rectValue.size.height;
            bool large = mapDisplayPick(@"textsize", @"Large");
            [mapView display];
            CGFloat legendLarge = ((NSValue *)[mapView valueForKey:@"legendFrame"]).rectValue.size.height;
            mapDisplayPick(@"textsize", @"Standard");
            {  // IO91, worked but not confirmed, big enough to hatch
                double box[4] = {-3.5, 50.5, 1.5, 52.5};
                SEL sel = NSSelectorFromString(@"showWest:south:east:north:");
                NSInvocation *inv = [NSInvocation invocationWithMethodSignature:[mapView methodSignatureForSelector:sel]];
                inv.target = mapView;
                inv.selector = sel;
                for (int i = 0; i < 4; ++i) [inv setArgument:&box[i] atIndex:2 + i];
                [inv invoke];
            }
            NSData *plain = [mapImage() TIFFRepresentation];
            bool hatched = mapDisplaySet(@"hatch", true);
            NSData *withHatch = [mapImage() TIFFRepresentation];
            std::string hatchOn = iniValue("mapHatch");
            bool unhatched = mapDisplaySet(@"hatch", false);
            std::string hatchOff = iniValue("mapHatch");
            NSData *again = [mapImage() TIFFRepresentation];
            // A switch writes its setting "1" or "0", the stored key's form, and the Map draws it at once.
            CHECK(hatched && unhatched && hatchOn == "1" && hatchOff == "0" && ![plain isEqualToData:withHatch] && [plain isEqualToData:again],
                  "Map Display's Hatch switch: on writes mapHatch=%s, off %s, as its checkbox did; the Map drawn hatched, then as it was (%d %d)",
                  hatchOn.c_str(), hatchOff.c_str(), ![plain isEqualToData:withHatch], [plain isEqualToData:again]);
            [findButton(mapw.contentView, @"World") performClick:nil];
            CHECK(large && legendLarge > legendTall + 5 && hatched && ![plain isEqualToData:withHatch],
                  "Style Options: Large map text (the legend %.0f, was %.0f); hatching what isn't confirmed (%d %d; squares %d)", legendLarge,
                  legendTall, hatched, ![plain isEqualToData:withHatch], mapBox(@"show", @"grid").state == NSControlStateValueOn);
        }
        closeMapDisplay();
        {  // A layer's own menu (right-click its name): Only This Layer shows it alone.
            NSMenu *layerMenu = viewWithIdentifier(mapw.contentView, @"map.layername.states").menu;
            [layerMenu.delegate menuNeedsUpdate:layerMenu];
            NSMutableArray *titles = [NSMutableArray array];
            for (NSMenuItem *i in layerMenu.itemArray)
                if (!i.isSeparatorItem) [titles addObject:i.title];
            NSInteger onlyAt = [layerMenu indexOfItemWithTitle:@"Only This Layer"];
            if (onlyAt >= 0) [layerMenu performActionForItemAtIndex:onlyAt];
            bool alone = mapBox(@"show", @"states").state == NSControlStateValueOn && mapBox(@"show", @"grid").state == NSControlStateValueOff &&
                         mapBox(@"overlay", @"grid").state == NSControlStateValueOff;
            CHECK([[titles componentsJoinedByString:@","] isEqualToString:@"Worked,All,Labels,Only This Layer,Worked Areas' Shading"] && alone,
                  "a layer's menu: %s; Only This Layer (%d)", [titles componentsJoinedByString:@","].UTF8String, alone);
            // The spots' menu has no shading: the spots shade nothing.
            NSMenu *spotsMenu = viewWithIdentifier(mapw.contentView, @"map.layername.spots").menu;
            [spotsMenu.delegate menuNeedsUpdate:spotsMenu];
            NSMutableArray *spotTitles = [NSMutableArray array];
            for (NSMenuItem *i in spotsMenu.itemArray)
                if (!i.isSeparatorItem) [spotTitles addObject:i.title];
            CHECK(spotsMenu && spotTitles.count && ![spotTitles containsObject:@"Worked Areas' Shading"],
                  "the Spots layer's menu: %s; no Worked Areas' Shading", [spotTitles componentsJoinedByString:@","].UTF8String);
            setBox(mapBox(@"show", @"states"), false), setBox(mapBox(@"overlay", @"states"), false);
            setBox(mapBox(@"overlay", @"grid"), true);
        }
        if (mapDisplayPage())
            snapshotView(viewWithIdentifier(mapDisplayWindow().contentView, @"settings.page.map-display"), "settings-map-display-layers");
        closeMapDisplay();
    }
    {  // At its smallest the header and the panes fit, the map keeps its room; nothing overlaps or runs off the window.
        NSRect was = mapw.frame;
        [mapw.contentView layoutSubtreeIfNeeded];
        CGFloat side = widthOf(@"map.sidebar"), sel = widthOf(@"map.selected"), list = listHeight();
        double keptSide = kept("mapSidebarWidth"), keptSel = kept("mapSelectedWidth"), keptList = kept("mapListHeight");
        NSSize least = mapw.contentMinSize;
        dragWindowTo(mapw, least);
        NSRect toggle = inWindow(@"map.selected.toggle");
        NSRect watchAt = inWindow(@"map.watch"), panelAt = inWindow(@"map.selected");
        CHECK(overlaps(mapw.contentView) == 0 && NSMaxX(toggle) <= NSWidth(mapw.contentView.bounds) + 0.5 && mapView.frame.size.width >= 419.5 &&
                  shown(@"map.sidebar") && shown(@"map.selected") && inWindow(@"map.sidebar").size.width >= 279.5 && panelAt.size.width >= 239.5 &&
                  (NSIsEmptyRect(watchAt) || NSMaxX(watchAt) <= NSMaxX(panelAt)),
              "the smallest Map window: nothing overlaps (%d), the panes' buttons within it (%.0f of %.0f), the map %.0f wide, the sidebar %.0f "
              "and the selected panel %.0f at their least, Watch within it",
              overlaps(mapw.contentView), NSMaxX(toggle), NSWidth(mapw.contentView.bounds), mapView.frame.size.width,
              inWindow(@"map.sidebar").size.width, panelAt.size.width);
        // What the panes need and no more (the window's toolbar puts what has no room in its overflow menu): the map 420 wide, the selected
        // panel 240 and the sidebar its least (280 at least); as short as the header, the panes (the map 240 high, the list 110) and
        // the footer need. Its corner dragged there, the window gets there: the filter bar wraps, the list's bars give way.
        NSView *filters = mapControl(@"map.toolbar");
        CGFloat sideLeast = least.width - 420 - 240 - 2, content = NSWidth(mapw.contentView.bounds);
        CGFloat groupWide = filters.subviews.count ? filters.subviews.firstObject.fittingSize.width : 0;
        CHECK(least.width < 1100 && least.height < 700 && sideLeast >= 279.5 && sideLeast <= 380.5 && widthOf(@"map.sidebar") >= sideLeast - 0.5 &&
                  inWindow(@"map.middle.split").size.width >= 419.5 && panelAt.size.width >= 239.5 && mapAt().size.height >= 239.5 &&
                  listHeight() >= 109.5 && std::fabs(content - least.width) < 1 && std::fabs(NSHeight(mapw.contentView.bounds) - least.height) < 1,
              "the Map's least size what its panes need: %.0f x %.0f (the sidebar's least %.0f); its corner dragged there, %.0f x %.0f (the "
              "filter bar's widest group %.0f): the sidebar %.0f, the map %.0f x %.0f, the selected panel %.0f, the list %.0f",
              least.width, least.height, sideLeast, content, NSHeight(mapw.contentView.bounds), groupWide, widthOf(@"map.sidebar"),
              inWindow(@"map.middle.split").size.width, mapAt().size.height, panelAt.size.width, listHeight());
        snapshot(mapw, "map-narrow");
        [mapw setFrame:NSMakeRect(NSMinX(was), NSMinY(was), 700, 500) display:YES];  // narrower than it can be
        [mapw.contentView layoutSubtreeIfNeeded];
        CHECK(widthOf(@"map.sidebar") >= 279.5 && inWindow(@"map.middle.split").size.width >= 419.5 && widthOf(@"map.selected") >= 239.5 &&
                  mapAt().size.height >= 239.5 && listHeight() >= 109.5,
              "a window asked to be 700 x 500: no pane under its least (%.0f, %.0f x %.0f, %.0f; the list %.0f)", widthOf(@"map.sidebar"),
              inWindow(@"map.middle.split").size.width, mapAt().size.height, widthOf(@"map.selected"), listHeight());
        [mapw setFrame:was display:YES];
        [mapw.contentView layoutSubtreeIfNeeded];
        pump(0.1);  // a squeeze undone once there is room
        [mapw.contentView layoutSubtreeIfNeeded];
        CHECK(std::fabs(widthOf(@"map.sidebar") - side) < 0.5 && std::fabs(widthOf(@"map.selected") - sel) < 0.5 &&
                  std::fabs(listHeight() - list) < 0.5 && kept("mapSidebarWidth") == keptSide && kept("mapSelectedWidth") == keptSel &&
                  kept("mapListHeight") == keptList,
              "the window as it was: the panes as they were (%.0f, %.0f, %.0f; were %.0f, %.0f, %.0f), the squeeze not kept", widthOf(@"map.sidebar"),
              widthOf(@"map.selected"), listHeight(), side, sel, list);
    }
}

#pragma mark - The panes in a console frame

void panesInFrames() {
    // After Start Logging (the console open, the Map in its frame). The layouts that hold the Map, each as it comes (a layout keeps
    // your changes: the tests' own reset), and Chasing with its spots closed, where the Map's list shows: the panes in its frame never
    // under their least (a frame narrower than they need scrolls), the sidebar and the selected panel at their widths, the list at its
    // height where it shows and the map has room; out of the console again, in its own window, each pane at the size it had before and
    // the ini's sizes unchanged. Then Start Logging's layout again, as the checks after expect.
    NSMutableArray<NSMenuItem *> *layouts = [NSMutableArray array];
    std::function<void(NSMenu *)> findLayouts = [&](NSMenu *m) {
        [m.delegate menuNeedsUpdate:m];
        for (NSMenuItem *mi in m.itemArray) {
            if (mi.action == NSSelectorFromString(@"presetChosen:")) [layouts addObject:mi];
            if (mi.submenu) findLayouts(mi.submenu);
        }
    };
    findLayouts(NSApp.mainMenu);
    auto layoutNamed = [&](NSString *title) -> NSMenuItem * {
        for (NSMenuItem *mi in layouts)
            if ([mi.title isEqualToString:title]) return mi;
        return nil;
    };
    auto choose = [&](NSMenuItem *mi) {
        NSMenu *options = mi.menu;
        [options performActionForItemAtIndex:[options indexOfItem:mi]];
        [options.delegate menuNeedsUpdate:options];
        for (NSMenuItem *r in options.itemArray)
            if ([r.identifier isEqualToString:@"org.nextpad.adiflint.layouts.reset"] && r.enabled) {
                [options performActionForItemAtIndex:[options indexOfItem:r]];
                break;
            }
        pump(0.3);
    };
    NSMenuItem *startLogging = layoutNamed(@"Map Focus");
    auto ownWindow = [&] {  // the Map from its frame into a window of its own
        openInNewWindow(mapw);
        [mapw.contentView layoutSubtreeIfNeeded];
        pump(0.1);
        [mapw.contentView layoutSubtreeIfNeeded];
    };
    if (!startLogging) {
        CHECK(false, "the layouts to choose: Map Focus among %lu", (unsigned long)layouts.count);
        return;
    }
    choose(startLogging);
    ownWindow();
    CGFloat side = widthOf(@"map.sidebar"), sel = widthOf(@"map.selected"), list = listHeight();
    double keptSide = kept("mapSidebarWidth"), keptSel = kept("mapSelectedWidth"), keptList = kept("mapListHeight");
    std::string bad, sizes;
    int held = 0, listed = 0;  // the frames the Map was in, and those with its list showing
    NSString *const withoutSpots = @"Spots Focus without its spots";
    for (NSString *title in @[ @"Map Focus", @"Spots Focus", @"All-in-One", withoutSpots ]) {  // Log Focus has no Map
        NSMenuItem *mi = layoutNamed(title == withoutSpots ? @"Spots Focus" : title);
        std::string name = title.UTF8String;
        if (mi) choose(mi);
        if (title == withoutSpots) frameAction(windowTitled(@"Activations & Spots"), @"frame.actions.close");
        NSWindow *console = mi ? consoleOf(mapw) : nil;
        if (!console) {
            bad += " " + name + ": not in a frame;";
            continue;
        }
        ++held;
        [console.contentView layoutSubtreeIfNeeded];
        pump(0.1);
        [console.contentView layoutSubtreeIfNeeded];
        CGFloat s = shown(@"map.sidebar") ? widthOf(@"map.sidebar") : -1, p = shown(@"map.selected") ? widthOf(@"map.selected") : -1;
        CGFloat l = shown(@"map.list") ? listHeight() : -1;  // hidden beside a table of the same records
        listed += l >= 0;
        CGFloat mapWide = inWindow(@"map.middle.split").size.width, mapHigh = mapAt().size.height;
        char said[200];
        std::snprintf(said, sizeof said, " %s: the map %.0f x %.0f, the sidebar %.0f, the selected panel %.0f, the list %.0f;", name.c_str(),
                      mapWide, mapHigh, s, p, l);
        sizes += said;
        bool least = (s < 0 || s >= 279.5) && (p < 0 || p >= 239.5) && (l < 0 || l >= 109.5) && mapWide >= 419.5 && mapHigh >= 239.5;
        bool widths = (s < 0 || std::fabs(s - side) < 0.5) && (p < 0 || std::fabs(p - sel) < 0.5);
        bool height = l < 0 || std::fabs(l - list) < 0.5 || (l < list && mapHigh < 240.5);
        if (!least || !widths || !height) bad += said;
        ownWindow();
        bool back = mapw.visible && !consoleOf(mapw) && std::fabs(widthOf(@"map.sidebar") - side) < 0.5 &&
                    std::fabs(widthOf(@"map.selected") - sel) < 0.5 && std::fabs(listHeight() - list) < 0.5 && kept("mapSidebarWidth") == keptSide &&
                    kept("mapSelectedWidth") == keptSel && kept("mapListHeight") == keptList;
        if (!back) {
            std::snprintf(said, sizeof said, " %s, back: %.0f, %.0f, %.0f;", name.c_str(), widthOf(@"map.sidebar"), widthOf(@"map.selected"),
                          listHeight());
            bad += said;
        }
    }
    CHECK(held == 4 && listed == 2 && bad.empty(),
          "the Map's panes in each layout's frame (%d of 4, its list showing in %d) never under their least, at their sizes, and kept "
          "back in its own window (%.0f, %.0f, %.0f):%s%s",
          held, listed, side, sel, list, bad.empty() ? " all so" : bad.c_str(), gVerbose ? sizes.c_str() : "");

    // The frame's row after a layout of another shape, the Map in a frame throughout (the console makes new frames and moves the Map
    // into one): narrowed, the row ends at the new frame's edge, not at the width of the frame it was in. The frame narrower than the
    // Map's least width throughout, so that the frame's own edge (its clip view) alone says how much of the row shows. In a frame
    // narrower than it, the Map's root is as wide as its panes at their sizes, the map at its least: its own window's least width
    // with the sidebar and the selected panel at their sizes in place of their least, and no figure of its own.
    {
        const CGFloat ownLeast = mapw.contentMinSize.width;  // its own window's, as the loop above left it
        const CGFloat sideLeast = ownLeast - 420 - 240 - 2, keptWide = ownLeast + (side - sideLeast) + (sel - 240);
        choose(startLogging);
        NSWindow *console = consoleOf(mapw);
        NSRect consoleWas = console.frame;
        auto rowAndClip = [&](CGFloat *row, CGFloat *clip) {
            [console.contentView layoutSubtreeIfNeeded];
            pump(0.3);
            [console.contentView layoutSubtreeIfNeeded];
            NSView *bar = viewWithIdentifier(panelView(mapw), @"map.frame.bar");
            *row = NSWidth(bar.frame);
            *clip = NSWidth(bar.enclosingScrollView.contentView.bounds);
        };
        auto narrow = [&](CGFloat by) {
            NSRect f = console.frame;
            [console setFrame:NSMakeRect(NSMinX(f), NSMinY(f), NSWidth(f) - by, NSHeight(f)) display:YES];
        };
        CGFloat row = 0, clip = 0;
        rowAndClip(&row, &clip);
        if (clip > 900) narrow(clip - 900);  // the frame under the Map's least width (its panes': 942 at least)
        rowAndClip(&row, &clip);
        NSView *rootInFrame = viewWithIdentifier(panelView(mapw), @"map.frame.bar").superview;
        CGFloat rootWide = NSWidth(rootInFrame.frame);
        CHECK(clip < keptWide && std::fabs(rootWide - keptWide) < 1,
              "in a frame %.0f wide, the Map's root %.0f wide: its panes at their sizes (%.0f: its own window's least %.0f, the sidebar "
              "%.0f and the selected panel %.0f), the frame scrolling",
              clip, rootWide, keptWide, ownLeast, side, sel);
        NSString *other = nil;
        for (NSString *title in @[ @"All-in-One", @"Spots Focus" ]) {
            NSView *frameWas = viewWithIdentifier(panelView(mapw), @"map.frame.bar").enclosingScrollView;
            if (NSMenuItem *mi = layoutNamed(title)) choose(mi);
            if (consoleOf(mapw) && viewWithIdentifier(panelView(mapw), @"map.frame.bar").enclosingScrollView != frameWas) {
                other = title;
                break;
            }
        }
        CGFloat rowBefore = 0, clipBefore = 0, rowAfter = 0, clipAfter = 0;
        rowAndClip(&rowBefore, &clipBefore);
        narrow(120);
        rowAndClip(&rowAfter, &clipAfter);
        [console setFrame:consoleWas display:YES];
        pump(0.2);
        CHECK(other && clipBefore < keptWide && clipAfter < clipBefore - 60 && rowAfter <= clipAfter + 1,
              "after %s's layout (new frames, the Map in one), the frame narrowed from %.0f to %.0f: the row %.0f wide (was %.0f), ending "
              "at the frame's edge",
              other ? other.UTF8String : "no other layout with the Map in a new frame", clipBefore, clipAfter, rowAfter, rowBefore);
    }
    // A layout that wants a pane shown, applied while that pane slides shut (Reduce Motion off): the pane shown once the slide has
    // ended, as the layout has it, its button on. A layout of your own (saved here with the sidebar shown): its Reset brings its own
    // panes, where a built-in layout keeps them as they are.
    {
        choose(startLogging);
        NSWindow *console = consoleOf(mapw);
        NSMenu *options = startLogging.menu;
        auto item = [&](NSString *ident) -> NSMenuItem * {
            [options.delegate menuNeedsUpdate:options];  // as when it opens
            for (NSMenuItem *mi in options.itemArray)
                if ([mi.identifier isEqualToString:ident]) return mi;
            return nil;
        };
        auto perform = [&](NSMenuItem *mi) {
            if (mi) [options performActionForItemAtIndex:[options indexOfItem:mi]];
        };
        NSButton *toggle = (NSButton *)mapControl(@"map.sidebar.toggle");
        bool wanted = shown(@"map.sidebar");
        perform(item(@"org.nextpad.adiflint.layouts.save"));
        pump(0.3);
        NSWindow *sheet = console.attachedSheet;
        NSTextField *name = sheet ? (NSTextField *)viewWithIdentifier(sheet.contentView, @"layouts.name") : nil;
        name.stringValue = @"Panes Test";
        [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:name];
        [(NSButton *)viewWithIdentifier(sheet.contentView, @"layouts.save") performClick:nil];
        pump(0.3);
        bool saved = item(@"org.nextpad.adiflint.layouts.mine.Panes Test").state == NSControlStateValueOn;
        reduceMotion = false;
        if (wanted) [toggle performClick:nil];  // sliding shut
        bool sliding = wanted && shown(@"map.sidebar");
        NSMenuItem *reset = item(@"org.nextpad.adiflint.layouts.reset");
        bool canReset = reset.enabled;
        perform(reset);  // at once, during the slide
        pump(1.0);       // past the slide
        reduceMotion = true;
        bool after = shown(@"map.sidebar"), on = toggle.state == NSControlStateValueOn;
        NSMenuItem *remove = item(@"org.nextpad.adiflint.layouts.delete");
        for (NSInteger k = 0; k < remove.submenu.numberOfItems; ++k)
            if ([[remove.submenu itemAtIndex:k].title isEqualToString:@"Panes Test"]) {
                [remove.submenu performActionForItemAtIndex:k];
                break;
            }
        pump(0.2);
        CHECK(wanted && saved && sliding && canReset && after && on && !item(@"org.nextpad.adiflint.layouts.mine.Panes Test"),
              "your layout reset while its sidebar slides shut (saved %d, sliding %d, Reset %d): the sidebar shown after the slide as the "
              "layout has it (%d), its button on (%d)",
              saved, sliding, canReset, after, on);
    }
    choose(startLogging);  // as Start Logging left it
}

}  // namespace interactivemap
