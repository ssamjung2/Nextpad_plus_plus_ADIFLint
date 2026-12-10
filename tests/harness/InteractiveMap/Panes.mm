// SPDX-License-Identifier: GPL-3.0-or-later

// The Interactive Map's panes: the sidebar, the list and the selected panel, each hidden and shown, sized and kept; the Map at its
// smallest, the header and the panes fitting, nothing overlapping or off the window.

#import "Harness.h"
#import "Parts.h"

namespace interactivemap {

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
        CHECK(toggles.count == 3 && !shown(@"map.sidebar") && !shown(@"map.list") && !shown(@"map.selected") && mapView.frame.size.width > wide + 400 &&
                  mapView.frame.size.height > tall + 100 && overlaps(mapw.contentView) == 0,
              "the panes hidden: the map %.0f x %.0f, was %.0f x %.0f", mapView.frame.size.width, mapView.frame.size.height, wide, tall);
        snapshot(mapw, "map-panes-hidden");
        for (NSButton *t in toggles) [t performClick:nil];
        [mapw.contentView layoutSubtreeIfNeeded];
        CHECK(shown(@"map.sidebar") && shown(@"map.list") && shown(@"map.selected") && std::fabs(mapView.frame.size.width - wide) < 3 &&
                  std::fabs(mapView.frame.size.height - tall) < 3 && std::fabs(inWindow(@"map.sidebar").size.width - sideWidth) < 3,
              "and shown again at their sizes (%.0f x %.0f, was %.0f x %.0f; sidebar %.0f, was %.0f)", mapView.frame.size.width, mapView.frame.size.height,
              wide, tall, inWindow(@"map.sidebar").size.width, sideWidth);
        {  // More's own three: Focus Map (the map alone, then the panes back; ticked while alone), Copy Map, Save View...
            bool there = moreItem(@"map.toolbar.focus");
            [toggles[1] performClick:nil];  // the list hidden first: Focus Map brings back only the panes it hid
            chooseMore(@"map.toolbar.focus");
            [mapw.contentView layoutSubtreeIfNeeded];
            bool alone = !shown(@"map.sidebar") && !shown(@"map.list") && !shown(@"map.selected") &&
                         moreItem(@"map.toolbar.focus").state == NSControlStateValueOn;
            chooseMore(@"map.toolbar.focus");
            [mapw.contentView layoutSubtreeIfNeeded];
            bool back = shown(@"map.sidebar") && !shown(@"map.list") && shown(@"map.selected") &&
                        moreItem(@"map.toolbar.focus").state == NSControlStateValueOff;
            [toggles[1] performClick:nil];
            CHECK(there && alone && back, "More's Focus Map: the map alone, ticked (%d), then the panes it hid back (%d)", alone, back);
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
        // The toolbar: what the map shows (the QSOs and their dates); a filter on, Clear can clear it; the
        // continent menu and a place chosen in More Filters (a tag, which removes it when clicked).
        NSPopUpButton *bands = findPopupWith(mapw.contentView, @"All bands");
        NSButton *clearButton = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.filter.clear");
        NSTextField *scope = (NSTextField *)viewWithIdentifier(mapw.contentView, @"map.scope");
        CHECK([scope.stringValue hasPrefix:@"5 QSOs on the map"] && !clearButton.enabled, "the toolbar says what the map shows: %s", scope.stringValue.UTF8String);
        CGFloat allWide = bands.cell.cellSize.width;
        [bands selectItemWithTitle:@"15m"];
        [bands sendAction:bands.action to:bands.target];
        CHECK([bands.cell respondsToSelector:@selector(prefix)] && [[(id)bands.cell prefix] isEqualToString:@"Band:"] &&
                  bands.cell.cellSize.width > allWide && [clearButton.title isEqualToString:@"Clear (1)"] &&
                  [clearButton.toolTip isEqualToString:@"Clear: 15m"],
              "the band menu says Band: while it filters (%.0f, was %.0f); %s, %s", bands.cell.cellSize.width, allWide, clearButton.title.UTF8String,
              clearButton.toolTip.UTF8String);
        {  // The status bar's log (the station, the log, its QSOs), and when QSL Sync last downloaded (a click opens it).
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
                  "the status bar: %s; %s opens QSL Sync", title.stringValue.UTF8String, synced.title.UTF8String);
            [sync orderOut:nil];
        }
        CHECK(clearButton.enabled && [scope.stringValue hasPrefix:@"1 of 5 QSOs on the map"], "one filter on: Clear enabled, %s", scope.stringValue.UTF8String);
        [bands selectItemAtIndex:0];
        [bands sendAction:bands.action to:bands.target];
        NSPopUpButton *continents = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.filter.continent");
        [continents selectItemWithTitle:@"Europe"];
        [continents sendAction:continents.action to:continents.target];
        CHECK([scope.stringValue hasPrefix:@"1 of 5 QSOs on the map"] && clearButton.enabled, "the continent menu: Europe's QSO (%s)", scope.stringValue.UTF8String);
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
            CHECK(from && to && in1990 == 0 && [rangeTitle isEqualToString:@"1990-01-01 to 1990-12-31"] && wide == 5 && datesMenu.indexOfSelectedItem == 4,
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
            CHECK(noGrid == 1 && withinField.enabled && near < 5 && withinChip && scope.stringValue.integerValue == 5 && withinField.stringValue.length == 0,
                  "More Filters: %ld QSO without a grid square; %ld within 1 km of the station, its tag removes it (%d %d %s, %s)", (long)noGrid, (long)near, withinField.enabled,
                  withinChip != nil, scope.stringValue.UTF8String, withinField.stringValue.UTF8String);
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
              "Center: 1A's dot in the middle of the map (%.1f px off), at the same zoom (%s, was %s)", std::hypot(dot.x - middle.x, dot.y - middle.y),
              zoomShown().c_str(), zoomBefore.c_str());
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
            // A switch writes its setting as its checkbox did, "1" or "0", and the Map draws it at once.
            CHECK(hatched && unhatched && hatchOn == "1" && hatchOff == "0" && ![plain isEqualToData:withHatch] && [plain isEqualToData:again],
                  "Map Display's Hatch switch: on writes mapHatch=%s, off %s, as its checkbox did; the Map drawn hatched, then as it was (%d %d)",
                  hatchOn.c_str(), hatchOff.c_str(), ![plain isEqualToData:withHatch], [plain isEqualToData:again]);
            [findButton(mapw.contentView, @"World") performClick:nil];
            CHECK(large && legendLarge > legendTall + 5 && hatched && ![plain isEqualToData:withHatch],
                  "Style Options: Large map text (the legend %.0f, was %.0f); hatching what isn't confirmed (%d %d; squares %d)", legendLarge, legendTall,
                  hatched, ![plain isEqualToData:withHatch], mapBox(@"show", @"grid").state == NSControlStateValueOn);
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
        NSSize least = mapw.contentMinSize;
        [mapw setFrame:NSMakeRect(was.origin.x, was.origin.y, least.width, least.height + NSHeight(mapw.frame) - NSHeight(mapw.contentView.frame))
               display:YES];
        [mapw.contentView layoutSubtreeIfNeeded];
        NSRect toggle = inWindow(@"map.selected.toggle");
        NSRect watchAt = inWindow(@"map.watch"), panelAt = inWindow(@"map.selected");
        CHECK(overlaps(mapw.contentView) == 0 && NSMaxX(toggle) <= NSWidth(mapw.contentView.bounds) + 0.5 && mapView.frame.size.width >= 419.5 &&
                  shown(@"map.sidebar") && shown(@"map.selected") && inWindow(@"map.sidebar").size.width >= 279.5 && panelAt.size.width >= 239.5 &&
                  (NSIsEmptyRect(watchAt) || NSMaxX(watchAt) <= NSMaxX(panelAt)),
              "the smallest Map window: nothing overlaps (%d), the panes' buttons within it (%.0f of %.0f), the map %.0f wide, the sidebar %.0f "
              "and the selected panel %.0f at their least, Watch within it",
              overlaps(mapw.contentView), NSMaxX(toggle), NSWidth(mapw.contentView.bounds), mapView.frame.size.width,
              inWindow(@"map.sidebar").size.width, panelAt.size.width);
        snapshot(mapw, "map-narrow");
        [mapw setFrame:was display:YES];
        [mapw.contentView layoutSubtreeIfNeeded];
    }
}

}  // namespace interactivemap
