// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Clocks panel's checks: its own window a normal window; UTC and local time at first, ticking; the panel's menu (Control-click
// between the clocks) adds and removes them; a clock's own menu sets how it looks; a clock moved by a drag, by VoiceOver's actions
// and by the keyboard; closed, the clocks stop; New QSO has none of its own.
//
// Needs:    New QSO's window as the console's Start Logging holds it (operatingconsole::qwL).

#import "Harness.h"
#import "Parts.h"

namespace clocks {

using operatingconsole::qwL;

#pragma mark - The Clocks panel

void panel() {
    NSMenuItem *show = nil;
    std::function<void(NSMenu *)> seekPanel = [&](NSMenu *m) {
        for (NSMenuItem *mi in m.itemArray) {
            if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.panels.clocks"]) show = mi;
            if (mi.submenu) seekPanel(mi.submenu);
        }
    };
    seekPanel(NSApp.mainMenu);
    if (show) [show.menu performActionForItemAtIndex:[show.menu indexOfItem:show]];
    pump(0.3);
    NSWindow *cw = windowIdentified(@"clocks.window");
    NSView *shelf = cw ? viewWithIdentifier(cw.contentView, @"clocks.shelf") : nil;
    auto clockOf = [&](NSString *zone) {
        NSString *ident = [zone isEqualToString:@"UTC"]     ? @"clock.utc"
                          : [zone isEqualToString:@"local"] ? @"clock.local"
                                                            : [@"clock." stringByAppendingString:zone];
        return cw ? viewWithIdentifier(cw.contentView, ident) : nil;
    };
    NSView *utcClock = clockOf(@"UTC"), *localClock = clockOf(@"local");
    NSString *utcSpoken = utcClock.accessibilityLabel;
    // Its own window a normal window (HIG Panels: panels hide while the app is inactive; a clock is wanted in sight, which a normal window
    // is by nature): no panel, at the normal level (above no other window), not hidden while the app is inactive, key and main when
    // clicked, in Mission Control and the window cycle as a normal window is (AppKit's default at that level), shown beside a full-screen
    // window as every window host is (FullScreenAuxiliary), a minimise button, as the panels' other normal windows have; its identifier
    // clocks.window, and its least size 220 by 90 points.
    const NSWindowCollectionBehavior managed = NSWindowCollectionBehaviorTransient | NSWindowCollectionBehaviorStationary |
                                               NSWindowCollectionBehaviorIgnoresCycle;
    CHECK(cw && ![cw isKindOfClass:NSPanel.class] && cw.level == NSNormalWindowLevel && !cw.hidesOnDeactivate && cw.canBecomeKeyWindow &&
              cw.canBecomeMainWindow && !(cw.collectionBehavior & managed) &&
              (cw.collectionBehavior & NSWindowCollectionBehaviorFullScreenAuxiliary) && (cw.styleMask & NSWindowStyleMaskMiniaturizable) &&
              cw.tabbingMode == NSWindowTabbingModeDisallowed && [cw.identifier isEqualToString:@"clocks.window"] &&
              NSEqualSizes(cw.contentMinSize, NSMakeSize(220, 90)) && [cw.title isEqualToString:@"Clocks"],
          "Clocks: its own window a normal window, '%s' (%s, level %ld, hidden while the app is inactive: %s, key %s, main %s, its "
          "collection behaviour %lu, minimise %s; %s, least %s)",
          cw.title.UTF8String, NSStringFromClass(cw.class).UTF8String, (long)cw.level, cw.hidesOnDeactivate ? "yes" : "no",
          cw.canBecomeKeyWindow ? "yes" : "no", cw.canBecomeMainWindow ? "yes" : "no", (unsigned long)cw.collectionBehavior,
          cw.styleMask & NSWindowStyleMaskMiniaturizable ? "on" : "off", cw.identifier.UTF8String, NSStringFromSize(cw.contentMinSize).UTF8String);
    CHECK(show && cw.visible && utcClock && localClock && NSWidth(utcClock.frame) > 100 && [utcSpoken hasPrefix:@"UTC"] &&
              [utcSpoken rangeOfString:@"^UTC .*\\d\\d:\\d\\d:\\d\\d(, \\d{4}-\\d\\d-\\d\\d \\w+)?$" options:NSRegularExpressionSearch].location !=
                  NSNotFound &&
              !viewWithIdentifier(cw.contentView, @"clocks.add") && !viewWithIdentifier(panelView(qwL), @"clock.utc"),
          "Clocks: UTC and local time, ticking (%s); no Add Clock button; none in New QSO", utcSpoken.UTF8String);
    auto saved = [&](NSString *key) { return iniValue(key.UTF8String); };
    // A menu's item by its titles (a submenu's, then its item's), chosen.
    auto choose = [&](NSMenu *m, NSArray<NSString *> *path) {
        for (NSUInteger i = 0; m && i + 1 < path.count; ++i) m = [m itemWithTitle:path[i]].submenu;
        NSInteger at = m ? [m indexOfItemWithTitle:path.lastObject] : -1;
        if (at < 0 || ![m itemAtIndex:at].enabled) return false;
        [m performActionForItemAtIndex:at];
        pump(0.1);
        return true;
    };
    auto state = [&](NSMenu *m, NSArray<NSString *> *path) {
        for (NSUInteger i = 0; m && i + 1 < path.count; ++i) m = [m itemWithTitle:path[i]].submenu;
        return [m itemWithTitle:path.lastObject].state == NSControlStateValueOn;
    };
    auto cityTitle = [&](NSString *zone) {
        NSString *city = [[zone componentsSeparatedByString:@"/"].lastObject stringByReplacingOccurrencesOfString:@"_" withString:@" "];
        return [NSString stringWithFormat:@"%@ (%@)", city, [[NSTimeZone timeZoneWithName:zone] abbreviationForDate:NSDate.date]];
    };
    // Add Clock, from the panel's own menu.
    bool added = choose(shelf.menu, @[ @"Add Clock", cityTitle(@"America/Chicago") ]);
    NSView *cityClock = clockOf(@"America/Chicago");
    NSString *citySpoken = cityClock.accessibilityLabel;
    NSMenu *others = [[shelf.menu itemWithTitle:@"Add Clock"].submenu itemWithTitle:@"Other Time Zones"].submenu;
    [others.delegate menuNeedsUpdate:others];  // made when it opens
    NSMenu *americas = [others itemWithTitle:@"America"].submenu;
    CHECK(added && [citySpoken hasPrefix:@"CHICAGO \u00B7 C"] && saved(@"clockZones") == "UTC,local,America/Chicago" &&
              [americas itemWithTitle:cityTitle(@"America/Chicago")].state == NSControlStateValueOn &&
              ![americas itemWithTitle:cityTitle(@"America/Chicago")].enabled && [americas itemWithTitle:cityTitle(@"America/Denver")].enabled,
          "Clocks: Chicago added from the panel's menu (%s), ticked in Other Time Zones", citySpoken.UTF8String);

    // How a clock looks, from its own menu: kept, and only what differs from the first look.
    NSString *chi = @"America/Chicago";
    bool looked = choose(clockOf(chi).menu, @[ @"Style", @"Dial" ]) && choose(clockOf(chi).menu, @[ @"Colour", @"Red" ]) &&
                  choose(clockOf(chi).menu, @[ @"Size", @"Large" ]) && choose(clockOf(chi).menu, @[ @"Label Size", @"Small" ]) &&
                  choose(clockOf(chi).menu, @[ @"Show Date" ]) && choose(clockOf(chi).menu, @[ @"Time Format", @"12-Hour" ]) &&
                  choose(clockOf(chi).menu, @[ @"Time Format", @"Show Seconds" ]);
    cityClock = clockOf(chi);
    citySpoken = cityClock.accessibilityLabel;
    NSMenu *own = cityClock.menu;
    CHECK(looked && viewWithIdentifier(cityClock, @"clock.face") && !viewWithIdentifier(cityClock, @"clock.digits") &&
              !viewWithIdentifier(cityClock, @"clock.date") &&
              [citySpoken rangeOfString:@"^CHICAGO \u00B7 C[SD]T \\d{1,2}:\\d\\d (AM|PM)$" options:NSRegularExpressionSearch].location !=
                  NSNotFound &&
              saved(@"clockLooks") == "America/Chicago style=analog face=dial colour=red size=large label=small date=no hours=12 seconds=no" &&
              state(own, @[ @"Style", @"Analog" ]) && state(own, @[ @"Style", @"Dial" ]) && !state(own, @[ @"Style", @"Studio" ]) &&
              state(own, @[ @"Colour", @"Red" ]) && !state(own, @[ @"Colour", @"By Time Zone" ]) && state(own, @[ @"Size", @"Large" ]) &&
              state(own, @[ @"Label Size", @"Small" ]) && !state(own, @[ @"Show Date" ]) && state(own, @[ @"Time Format", @"12-Hour" ]) &&
              !state(own, @[ @"Time Format", @"Show Seconds" ]),
          "Clocks: Chicago's own look, an analog Dial, red, large, 12-hour without seconds or the date (%s; %s)", citySpoken.UTF8String,
          saved(@"clockLooks").c_str());
    [cw.contentView layoutSubtreeIfNeeded];
    NSRect seen = [cityClock convertRect:cityClock.bounds toView:cw.contentView];
    CHECK(NSHeight(seen) > 150 && NSContainsRect(cw.contentView.bounds, seen),
          "Clocks: the panel grew to show the large analog clock whole (%s in %s)", NSStringFromRect(seen).UTF8String,
          NSStringFromRect(cw.contentView.bounds).UTF8String);
    choose(clockOf(chi).menu, @[ @"Style", @"Digital" ]);
    cityClock = clockOf(chi);
    NSView *digits = viewWithIdentifier(cityClock, @"clock.digits");
    CHECK(digits && !viewWithIdentifier(cityClock, @"clock.face") && [[digits valueForKey:@"meridiem"] length] == 2 &&
              [[digits valueForKey:@"text"] length] == 5 && state(cityClock.menu, @[ @"Style", @"Digital" ]) &&
              !state(cityClock.menu, @[ @"Style", @"Dial" ]),
          "Clocks: digital again, 12-hour (%s %s)", [[digits valueForKey:@"text"] UTF8String], [[digits valueForKey:@"meridiem"] UTF8String]);
    CHECK(state(cityClock.menu, @[ @"Style", @"LED" ]) && !state(cityClock.menu, @[ @"Style", @"VFD" ]), "Clocks: the digital face is LED at first");
    // The VFD face: dot-matrix digits, kept as digital=vfd; then LED again.
    choose(clockOf(chi).menu, @[ @"Style", @"VFD" ]);
    cityClock = clockOf(chi);
    NSView *vfd = viewWithIdentifier(cityClock, @"clock.vfd");
    [cw.contentView layoutSubtreeIfNeeded];
    CHECK(vfd && !viewWithIdentifier(cityClock, @"clock.digits") && !viewWithIdentifier(cityClock, @"clock.face") &&
              [[vfd valueForKey:@"text"] length] == 5 && [[vfd valueForKey:@"meridiem"] length] == 2 && NSWidth(vfd.frame) > 40 &&
              state(cityClock.menu, @[ @"Style", @"VFD" ]) && !state(cityClock.menu, @[ @"Style", @"LED" ]) &&
              state(cityClock.menu, @[ @"Style", @"Digital" ]) &&
              saved(@"clockLooks").find("digital=vfd colour=red") != std::string::npos,  // its analog face is still remembered
          "Clocks: the VFD face (%s; %s)", NSStringFromRect(vfd.frame).UTF8String, saved(@"clockLooks").c_str());
    snapshot(cw, "clocks-vfd");
    choose(clockOf(chi).menu, @[ @"Style", @"LED" ]);
    cityClock = clockOf(chi);
    CHECK(viewWithIdentifier(cityClock, @"clock.digits") && !viewWithIdentifier(cityClock, @"clock.vfd") &&
              saved(@"clockLooks").find("digital=") == std::string::npos,
          "Clocks: LED again, and nothing kept for it (%s)", saved(@"clockLooks").c_str());

    // Dragged: a line shows where it will go, and it goes there; dropped where it is, nothing moves.
    FakeDrag *drag = [[FakeDrag alloc] init];
    drag.draggingPasteboard = [NSPasteboard pasteboardWithUniqueName];
    id<NSDraggingInfo> info = (id<NSDraggingInfo>)(id)drag;
    NSPasteboardType clockType = shelf.registeredDraggedTypes.firstObject;
    auto pickUp = [&](NSString *zone) {
        [drag.draggingPasteboard clearContents];
        [drag.draggingPasteboard setString:zone forType:clockType];
    };
    auto lineShown = [&]() {
        for (NSView *v in shelf.subviews)
            if ([NSStringFromClass(v.class) isEqualToString:@"ADIFDropLine"] && !v.hidden) return true;
        return false;
    };
    auto over = [&](NSString *zone, CGFloat across) {  // that far across a clock (0 to 1), in the window
        [cw.contentView layoutSubtreeIfNeeded];  // where it is seen after the last drop
        NSView *c = clockOf(zone);
        NSRect r = [c convertRect:c.bounds toView:nil];
        drag.draggingLocation = NSMakePoint(NSMinX(r) + NSWidth(r) * across, NSMidY(r));
        return [(id<NSDraggingDestination>)shelf draggingUpdated:info];
    };
    pickUp(@"UTC");
    NSDragOperation moving = over(chi, 0.9);
    bool showed = lineShown();
    bool dropped = [(id<NSDraggingDestination>)shelf performDragOperation:info];
    std::string afterDrop = saved(@"clockZones");
    pickUp(@"UTC");
    over(@"local", 0.1);
    bool back = [(id<NSDraggingDestination>)shelf performDragOperation:info];
    pickUp(@"local");
    over(@"local", 0.4);
    bool stayShowed = lineShown();
    bool stayed = [(id<NSDraggingDestination>)shelf performDragOperation:info];
    [drag.draggingPasteboard clearContents];
    [drag.draggingPasteboard setString:@"something else" forType:NSPasteboardTypeString];
    NSDragOperation foreign = over(@"local", 0.5);
    CHECK(moving == NSDragOperationMove && showed && dropped && afterDrop == "local,America/Chicago,UTC" && back &&
              saved(@"clockZones") == "UTC,local,America/Chicago" && !stayShowed && !stayed && foreign == NSDragOperationNone &&
              !lineShown(),
          "Clocks: UTC dragged to the end (%s) and back (%s); dropped where it was, nothing moves", afterDrop.c_str(),
          saved(@"clockZones").c_str());
    // Without a pointer: VoiceOver's Move Left and Move Right.
    NSArray<NSAccessibilityCustomAction *> *actions = clockOf(@"local").accessibilityCustomActions;
    bool movedLeft = actions.count == 2 && [actions[0].name isEqualToString:@"Move Left"] && actions[0].handler();
    std::string afterLeft = saved(@"clockZones");
    for (NSAccessibilityCustomAction *a in clockOf(@"local").accessibilityCustomActions)  // first now: Move Right is its one action
        if ([a.name isEqualToString:@"Move Right"]) a.handler();
    CHECK(movedLeft && afterLeft == "local,UTC,America/Chicago" && saved(@"clockZones") == "UTC,local,America/Chicago",
          "Clocks: Move Left and Move Right as VoiceOver's actions (%s)", afterLeft.c_str());
    {  // VoiceOver's place kept: moved by its action, or its look changed from its menu, the clock made again has the focus; its label
       // has the date it shows.
        NSResponder *keyboardWas = cw.firstResponder;
        for (NSAccessibilityCustomAction *a in clockOf(@"local").accessibilityCustomActions)
            if ([a.name isEqualToString:@"Move Right"]) a.handler();
        bool moveKept = cw.firstResponder == clockOf(@"local");
        for (NSAccessibilityCustomAction *a in clockOf(@"local").accessibilityCustomActions)
            if ([a.name isEqualToString:@"Move Left"]) a.handler();
        NSTextField *date = (NSTextField *)viewWithIdentifier(clockOf(@"UTC"), @"clock.date");
        bool dated = date.stringValue.length && [clockOf(@"UTC").accessibilityLabel containsString:date.stringValue];
        auto showDate = [&] {
            NSMenu *menu = clockOf(@"UTC").menu;
            NSInteger at = [menu indexOfItemWithTitle:@"Show Date"];
            if (at >= 0) [menu performActionForItemAtIndex:at];
            return at >= 0;
        };
        [cw makeFirstResponder:clockOf(@"local")];
        bool looked = showDate();
        bool lookKept = cw.firstResponder == clockOf(@"UTC");
        showDate();
        CHECK(moveKept && dated && looked && lookKept && saved(@"clockZones") == "UTC,local,America/Chicago",
              "VoiceOver: a clock moved by its action keeps the focus (%d); its look changed from its menu, too (%d); its label has its date (%s)",
              moveKept, lookKept, clockOf(@"UTC").accessibilityLabel.UTF8String);
        [cw makeFirstResponder:keyboardWas];
    }
    {  // Without a pointer (HIG, Accessibility: "Let people use the keyboard alone"): a clock takes the keyboard (a Tab stop, a focus ring
       // round it); Option-Right moves it a step along the clocks' order and Option-Left back, the keyboard staying on it and its place said
       // to VoiceOver; clockZones as the drag to the same place writes it; its menu's Move Left off at the first clock and Move Right at
       // the last; VoiceOver's actions only those it can make there. The order left as it was.
        NSView *utc = clockOf(@"UTC");
        NSResponder *keyboardWas = cw.firstResponder;
        bool takes = utc.acceptsFirstResponder && utc.canBecomeKeyView == NSApp.isFullKeyboardAccessEnabled && [cw makeFirstResponder:utc] &&
                     cw.firstResponder == utc;  // a Tab stop with keyboard navigation on
        auto key = [&](unsigned short code) {
            unichar c = code == 123 ? NSLeftArrowFunctionKey : NSRightArrowFunctionKey;
            NSString *k = [NSString stringWithCharacters:&c length:1];
            [cw sendEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
                                      modifierFlags:NSEventModifierFlagOption | NSEventModifierFlagNumericPad | NSEventModifierFlagFunction
                                          timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:cw.windowNumber
                                            context:nil characters:k charactersIgnoringModifiers:k isARepeat:NO keyCode:code]];
            pump(0.1);
        };
        key(124);
        std::string keyOrder = saved(@"clockZones");
        NSString *said = [NSClassFromString(@"ADIFStatusClock") valueForKey:@"lastMoveSaid"] ?: @"";
        bool followed = cw.firstResponder == clockOf(@"UTC");
        key(123);
        bool keyBack = saved(@"clockZones") == "UTC,local,America/Chicago" && cw.firstResponder == clockOf(@"UTC");
        [cw makeFirstResponder:keyboardWas];
        pickUp(@"UTC");
        over(chi, 0.1);
        [(id<NSDraggingDestination>)shelf performDragOperation:info];
        std::string dragOrder = saved(@"clockZones");
        pickUp(@"UTC");
        over(@"local", 0.1);
        [(id<NSDraggingDestination>)shelf performDragOperation:info];
        auto names = [&](NSView *clock) {
            std::string out;
            for (NSAccessibilityCustomAction *a in clock.accessibilityCustomActions) out += std::string(out.empty() ? "" : ", ") + a.name.UTF8String;
            return out;
        };
        NSMenu *firstMenu = clockOf(@"UTC").menu, *lastMenu = clockOf(chi).menu;
        bool ends = ![firstMenu itemWithTitle:@"Move Left"].enabled && [firstMenu itemWithTitle:@"Move Right"].enabled &&
                    [lastMenu itemWithTitle:@"Move Left"].enabled && ![lastMenu itemWithTitle:@"Move Right"].enabled;
        std::string first = names(clockOf(@"UTC")), last = names(clockOf(chi));
        CHECK(takes && keyOrder == "local,UTC,America/Chicago" && keyOrder == dragOrder && followed &&
                  [said isEqualToString:@"UTC, position 2 of 3"] && keyBack && ends && first == "Move Right" && last == "Move Left" &&
                  saved(@"clockZones") == "UTC,local,America/Chicago",
              "Clocks without a pointer: UTC takes the keyboard (%d); Option-Right %s, as the drag writes it (%s), said '%s'; Option-Left back (%d); "
              "the menus off at the ends (%d); VoiceOver's actions: the first %s, the last %s",
              takes, keyOrder.c_str(), dragOrder.c_str(), said.UTF8String, keyBack, ends, first.c_str(), last.c_str());
    }

    {  // London, Tokyo and Sydney too, each face, for the picture; then removed
        choose(clockOf(chi).menu, @[ @"Colour", @"By Time Zone" ]);
        choose(clockOf(chi).menu, @[ @"Size", @"Medium" ]);
        choose(clockOf(chi).menu, @[ @"Label Size", @"Medium" ]);
        choose(clockOf(chi).menu, @[ @"Show Date" ]);
        choose(clockOf(chi).menu, @[ @"Time Format", @"Show Seconds" ]);
        choose(clockOf(chi).menu, @[ @"Time Format", @"24-Hour" ]);
        choose(clockOf(@"local").menu, @[ @"Time Format", @"12-Hour" ]);
        NSArray<NSString *> *cities = @[ @"Europe/London", @"Asia/Tokyo", @"Australia/Sydney" ];
        NSArray<NSString *> *faces = @[ @"Studio", @"Dial", @"Minimal" ];
        for (NSUInteger i = 0; i < cities.count; ++i) {
            choose(shelf.menu, @[ @"Add Clock", cityTitle(cities[i]) ]);
            choose(clockOf(cities[i]).menu, @[ @"Style", faces[i] ]);
        }
        choose(clockOf(@"Asia/Tokyo").menu, @[ @"Colour", @"Amber" ]);
        choose(clockOf(@"Australia/Sydney").menu, @[ @"Colour", @"Violet" ]);
        [cw setContentSize:NSMakeSize(640, 380)];
        [cw.contentView layoutSubtreeIfNeeded];
        [cw setContentSize:NSMakeSize(640, std::ceil(shelf.intrinsicContentSize.height) + 28)];  // as tall as the clocks
        [cw.contentView layoutSubtreeIfNeeded];
        CHECK(overlaps(cw.contentView) == 0, "Clocks: nothing overlaps (%d)", overlaps(cw.contentView));
        snapshot(cw, "clocks");
        for (NSString *zone in cities) choose(shelf.menu, @[ @"Remove Clock", cityTitle(zone) ]);
        choose(clockOf(@"local").menu, @[ @"Time Format", @"24-Hour" ]);
    }
    // Removed from the panel's menu, its look goes with it; the last clock stays.
    bool removed = choose(shelf.menu, @[ @"Remove Clock", cityTitle(chi) ]);
    std::string zonesLeft = saved(@"clockZones"), looksLeft = saved(@"clockLooks");
    choose(shelf.menu, @[ @"Remove Clock", @"UTC" ]);
    bool lastStays = !choose(shelf.menu, @[ @"Remove Clock", [[shelf.menu itemWithTitle:@"Remove Clock"].submenu itemAtIndex:0].title ]) &&
                     ![clockOf(@"local").menu itemWithTitle:@"Remove This Clock"].enabled;
    std::string oneLeft = saved(@"clockZones");
    choose(shelf.menu, @[ @"Add Clock", @"UTC" ]);
    pickUp(@"UTC");
    over(@"local", 0.1);
    [(id<NSDraggingDestination>)shelf performDragOperation:info];
    CHECK(removed && zonesLeft == "UTC,local" && looksLeft.empty() && oneLeft == "local" && lastStays &&
              saved(@"clockZones") == "UTC,local" && !clockOf(chi),
          "Clocks: Chicago removed from the panel's menu, its look too (%s; '%s'); the last clock stays (%s)", zonesLeft.c_str(),
          looksLeft.c_str(), oneLeft.c_str());
    {  // Closed, the clocks stop: nothing is kept to the second in a window no one sees.
        NSView *utc = clockOf(@"UTC");
        [cw performClose:nil];
        pump(0.2);
        NSString *closedSaid = [utc.accessibilityLabel copy];
        pump(1.3);
        CHECK(!cw.visible && utc && [utc.accessibilityLabel isEqualToString:closedSaid], "Clocks closed: the clocks stop (%s, then %s)",
              closedSaid.UTF8String, utc.accessibilityLabel.UTF8String);
    }
}

}  // namespace clocks
