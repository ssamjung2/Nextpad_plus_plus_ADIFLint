// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Interactive Map's checks on spots: Settings' Spot Sources and a node added; On the Air, its find, the spots' popover and filters, a
// spot described, read by VoiceOver (VoiceOver.mm) and used in New QSO; the list of spots, spotters, the feeds' limits, Night Mode,
// Who hears, Spot when logging and HRDLog.net On Air; then off and on again, On the Air's hunt (the Spots panel's ticks, Needed and band,
// and the spot chosen, in step with the panel), the watch list, offline, Only DX.
//
// Needs:    Activations' station profiles (New QSO's first row says the station's), and the console as Field Day's checks leave it.
// Never:    the network: Spothole and PSKReporter answer from fixtures written at the run's time (their times matter), a DX cluster
//           from a loopback port of the run's own, HRDLog.net and QRZ.com from the lookup fixtures (ADIFLINT_FAKE_LOOKUP_DIR, put back
//           at the end); the feeds keep the run's clock (ADIFLINT_TEST_SPOTS_CLOCK).

#import "Harness.h"
#import "Parts.h"

namespace interactivemap {

static std::string fixtures;     // the lookup fixtures' folder, put back at the end
static NSString *spotLog;         // the spot feeds' requests, as the stand-in network notes them
static bool clientClosed;         // the cluster's client went away
static int lfd;                   // the cluster's listening socket
static dispatch_source_t acceptSrc;
static NSTextField *spotStatus;   // the spots' popover's status
static std::string req;           // the requests, as last read

// The feeds' clock (ADIFLINT_TEST_SPOTS_CLOCK, Services/Spots.mm), which keeps their asking intervals: set to when the spots first
// show, then to the time a normal run takes to reach each check of the intervals, so that how fast this run goes doesn't decide
// whether a feed is asked again.
static long long feedsStart;
static void feedsClockAt(long long seconds) { setenv("ADIFLINT_TEST_SPOTS_CLOCK", std::to_string(feedsStart + seconds).c_str(), 1); }
static std::string requests() {
    return std::string(([NSString stringWithContentsOfFile:spotLog encoding:NSUTF8StringEncoding error:nil] ?: @"").UTF8String);
}

static size_t count(const std::string &hay, const std::string &needle) {
    size_t n = 0;
    for (size_t p = hay.find(needle); p != std::string::npos; p = hay.find(needle, p + 1)) ++n;
    return n;
}

static NSView *popoverView(NSString *ident) {
    for (NSWindow *w in NSApp.windows)
        if (NSView *v = viewWithIdentifier(w.contentView, ident)) return v;
    return nil;
}

#pragma mark - Spots

void spots() {
    long long now = (long long)time(nullptr);
    NSString *spotDir = [tmp stringByAppendingPathComponent:@"spotfeeds"];
    for (NSString *sub in @[ @"spothole", @"pskreporter" ])
        [[NSFileManager defaultManager] createDirectoryAtPath:[spotDir stringByAppendingPathComponent:sub]
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:nil];
    [[NSFileManager defaultManager] copyItemAtPath:[@(argv[2]) stringByAppendingPathComponent:@"spothole/options.json"]
                                            toPath:[spotDir stringByAppendingPathComponent:@"spothole/options.json"]
                                             error:nil];
    NSString *mapSpots = [NSString stringWithFormat:
        @"[{\"id\":\"m1\",\"dx_call\":\"JA1XYZ\",\"freq\":14025000,\"mode\":\"CW\",\"time\":%lld,\"activities\":[],\"activity_refs\":[],"
        @"\"dx_grid\":\"PM95\",\"dx_latitude\":35.6,\"dx_longitude\":139.7,\"dx_location_good\":false,\"de_call\":\"W3LPL-#\","
        @"\"de_latitude\":39.3,\"de_longitude\":-76.6,\"comment\":\"CW 20 dB 25 WPM CQ\",\"source\":\"RBN\",\"received_time\":%lld},"
        @"{\"id\":\"m2\",\"dx_call\":\"K9ABC\",\"freq\":7185000,\"mode\":\"SSB\",\"time\":%lld,\"activities\":[\"POTA\"],"
        @"\"activity_refs\":[{\"id\":\"US-1234\",\"activity\":\"POTA\",\"name\":\"Test Park\",\"grid\":\"EN53xb\"}],\"dx_latitude\":43.07,"
        @"\"dx_longitude\":-89.4,\"dx_location_good\":true,\"de_call\":\"N9XYZ\",\"source\":\"POTA\",\"received_time\":%lld},"
        @"{\"id\":\"m3\",\"dx_call\":\"W7SOTA\",\"freq\":14062000,\"mode\":\"CW\",\"time\":%lld,\"activities\":[\"SOTA\"],"
        @"\"activity_refs\":[{\"id\":\"W7A/AE-001\"}],\"source\":\"SOTA\",\"received_time\":%lld},"
        @"{\"id\":\"m4\",\"dx_call\":\"VK2OLD\",\"freq\":14025000,\"mode\":\"CW\",\"time\":%lld,\"source\":\"Cluster\",\"received_time\":%lld},"
        @"{\"id\":\"m5\",\"dx_call\":\"1A0KM\",\"freq\":7010000,\"mode\":\"CW\",\"time\":%lld,\"activities\":[],\"activity_refs\":[],"
        @"\"dx_latitude\":41.9,\"dx_longitude\":12.43,\"dx_location_good\":true,\"de_call\":\"IK0XYZ\",\"source\":\"Cluster\",\"received_time\":%lld}]",
        now - 300, now - 290, now - 120, now - 100, now - 60, now - 50, now - 5000, now - 4990, now - 30, now - 25];
    [mapSpots writeToFile:[spotDir stringByAppendingPathComponent:@"spothole/map-spots.json"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    NSString *psk = [NSString stringWithFormat:
        @"<?xml version=\"1.0\"?><receptionReports><receptionReport receiverCallsign=\"G4RCV\" receiverLocator=\"IO91wm\" "
        @"senderCallsign=\"K9TST\" senderLocator=\"EN52\" frequency=\"14074123\" flowStartSeconds=\"%lld\" mode=\"FT8\" sNR=\"-15\" />"
        @"</receptionReports>", now - 200];
    [psk writeToFile:[spotDir stringByAppendingPathComponent:@"pskreporter/query.xml"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    // The Spots panel hidden, if a layout left it showing (Panes: Spots Focus, All-in-One): it wants the spot feeds while it shows
    // (the hunt, bv-14), and here the Map alone asks for them. Docked, the Operating view closed, which keeps its layouts as they are.
    if (NSWindow *panel = windowTitled(@"Spots"); panel && panelShown(panel)) {
        NSWindow *console = consoleOf(panel);
        [console ?: panel performClose:nil];
        pump(0.3);
    }
    fixtures = getenv("ADIFLINT_FAKE_LOOKUP_DIR") ?: "";
    setenv("ADIFLINT_FAKE_LOOKUP_DIR", spotDir.UTF8String, 1);
    spotLog = [spotDir stringByAppendingPathComponent:@"uploads.log"];

    // The cluster: "login: ", then after the call a spot at today's time; it notes what it heard and when it closed.
    __block std::string heard;
    __block size_t scanned = 0;  // how far `heard` has been read for dx commands
    clientClosed = false;
    lfd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    sockaddr_in a{};
    a.sin_family = AF_INET;
    a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    socklen_t alen = sizeof a;
    bind(lfd, (sockaddr *)&a, sizeof a);
    listen(lfd, 2);
    getsockname(lfd, (sockaddr *)&a, &alen);
    int clusterPort = ntohs(a.sin_port);
    acceptSrc = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, (uintptr_t)lfd, 0, dispatch_get_main_queue());
    __block dispatch_source_t readSrc = nil;
    dispatch_source_set_event_handler(acceptSrc, ^{
        int cfd = accept(lfd, nullptr, nullptr);
        if (cfd < 0) return;
        const char hello[] = "Welcome to the test node\r\nlogin: ";
        write(cfd, hello, sizeof hello - 1);
        readSrc = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, (uintptr_t)cfd, 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(readSrc, ^{
            char buf[512];
            ssize_t n = read(cfd, buf, sizeof buf);
            if (n <= 0) {
                clientClosed = true;
                dispatch_source_cancel(readSrc);
                return;
            }
            bool first = heard.find("\r\n") == std::string::npos;
            heard.append(buf, (size_t)n);
            if (first && heard.find("\r\n") != std::string::npos) {
                time_t t = (time_t)time(nullptr);
                struct tm tm{};
                gmtime_r(&t, &tm);
                char line[160];
                snprintf(line, sizeof line, "DX de K1TTT:      7012.0  DL1ABC       up 1 JO62                       %02d%02dZ FN32\r\n",
                         tm.tm_hour, tm.tm_min);
                write(cfd, line, strlen(line));
            }
            // A spot posted ("dx 7012.0 DL1ABC CW"): echoed back as the node sends spots.
            for (size_t e; (e = heard.find("\r\n", scanned)) != std::string::npos; scanned = e + 2) {
                std::string got = heard.substr(scanned, e - scanned);
                char freq[32] = "", call[32] = "", remark[64] = "";
                if (got.rfind("dx ", 0) != 0 || sscanf(got.c_str() + 3, "%31s %31s %63[^\r]", freq, call, remark) < 2) continue;
                time_t t = (time_t)time(nullptr);
                struct tm tm{};
                gmtime_r(&t, &tm);
                char echo[200];
                snprintf(echo, sizeof echo, "DX de K9TST:      %s  %-12s %-30s %02d%02dZ\r\n", freq, call, remark, tm.tm_hour, tm.tm_min);
                write(cfd, echo, strlen(echo));
            }
        });
        dispatch_source_set_cancel_handler(readSrc, ^{ close(cfd); });
        dispatch_resume(readSrc);
    });
    dispatch_resume(acceptSrc);

    // Settings → Spot Sources: the cluster on the loopback port, PSKReporter with an address.
    run("Settings...");
    NSWindow *setw = settingsWindow();
    madeSettingsPage(@"spot-sources");  // a page is made the first time it is shown, or asked for
    auto setField = [&](NSString *ident, NSString *value) {
        NSTextField *f = (NSTextField *)viewWithIdentifier(setw.contentView, ident);
        f.stringValue = value;
    };
    CHECK(viewWithIdentifier(setw.contentView, @"settings.spots") != nil &&
              ((NSButton *)viewWithIdentifier(setw.contentView, @"settings.spots.spothole")).state == NSControlStateValueOn &&
              ((NSButton *)viewWithIdentifier(setw.contentView, @"settings.spots.psk")).state == NSControlStateValueOn &&
              !viewWithIdentifier(setw.contentView, @"settings.spots.card.node.c1"),
          "Settings has Spot Sources: Spothole and PSKReporter on at first, no DX cluster node");
    // A node, added as an account is: Add..., DX Cluster Node, its form (the known nodes offered), Add Node.
    [(NSButton *)viewWithIdentifier(setw.contentView, @"settings.spots.add") performClick:nil];
    pump(0.2);
    NSWindow *addSheet = setw.attachedSheet;
    NSView *addContent = addSheet.contentView;
    NSView *clusterChoice = viewWithIdentifier(addContent, @"spots.add.cluster");
    CHECK(addSheet && clusterChoice && !viewWithIdentifier(addContent, @"spots.add.clubsota"),
          "Add Spot Source: a DX cluster node (ClubsOTA is in the list already, with its account)");
    [(NSButton *)clusterChoice performClick:nil];
    NSComboBox *nodeBox = (NSComboBox *)viewWithIdentifier(addContent, @"settings.spots.add.node");
    NSPopUpButton *insert = (NSPopUpButton *)viewWithIdentifier(addContent, @"settings.spots.add.insert");
    CHECK(nodeBox && !viewWithIdentifier(addContent, @"settings.spots.add.form").hidden && nodeBox.numberOfItems >= 15 &&
              [insert indexOfItemWithTitle:@"CC Cluster: set/skimmer (skimmer (RBN) spots on)"] > 0,
          "the node's form: %ld known nodes, the commands each software documents", (long)nodeBox.numberOfItems);
    [(NSButton *)viewWithIdentifier(addContent, @"settings.spots.add.save") performClick:nil];
    CHECK(setw.attachedSheet == addSheet &&
              [((NSTextField *)viewWithIdentifier(addContent, @"settings.spots.add.problem")).stringValue hasPrefix:@"Choose a node"],
          "no node chosen: Add Node says so");
    nodeBox.stringValue = [NSString stringWithFormat:@"127.0.0.1:%d", clusterPort];
    ((NSTextField *)viewWithIdentifier(addContent, @"settings.spots.add.nodename")).stringValue = @"Test node";
    ((NSTextField *)viewWithIdentifier(addContent, @"settings.spots.add.login")).stringValue = @"k9tst";
    ((NSTextField *)viewWithIdentifier(addContent, @"settings.spots.add.commands")).stringValue = @"set/skimmer; sh/dx 5";
    [addSheet.contentView layoutSubtreeIfNeeded];
    CHECK(overlaps(addSheet.contentView) == 0, "Add Spot Source does not overlap");
    snapshot(addSheet, "settings-spots-add");
    [(NSButton *)viewWithIdentifier(addContent, @"settings.spots.add.save") performClick:nil];
    pump(0.3);
    NSString *iniNow = @(::ini().c_str());
    CHECK(!setw.attachedSheet && viewWithIdentifier(setw.contentView, @"settings.spots.card.node.c1") &&
              ((NSButton *)viewWithIdentifier(setw.contentView, @"settings.spots.switch.c1")).state == NSControlStateValueOn &&
              [iniNow containsString:@"spotsCluster.c1.host=127.0.0.1"] && [iniNow containsString:@"spotsCluster.c1.login=k9tst"] &&
              viewWithIdentifier(setw.contentView, @"settings.spots.capability.cluster.spotting"),
          "the node added, on: its card in the list, its Spots and Spotting pills");
    NSView *usedPill = viewWithIdentifier(setw.contentView, @"settings.spots.capability.cluster.spotting");
    CHECK([[usedPill valueForKey:@"title"] isEqualToString:@"Used for spotting"],
          "the only node that takes spots is Used for spotting (%s)", ((NSString *)[usedPill valueForKey:@"title"]).UTF8String);
    openSettingsGroup(setw, @"settings.spots");
    [setw.contentView layoutSubtreeIfNeeded];
    CHECK(overlaps(setw.contentView) == 0, "Spot Sources' cards do not overlap");
    snapshot(setw, "settings-spot-sources");
    // Its disclosure triangle opens its card, with its own settings in it.
    [(NSButton *)viewWithIdentifier(setw.contentView, @"settings.spots.disclosure.node.c1") performClick:nil];
    NSString *expectedNode = [NSString stringWithFormat:@"127.0.0.1:%d", clusterPort];
    CHECK(!viewWithIdentifier(setw.contentView, @"settings.spots.body.node.c1").hidden &&
              [((NSTextField *)viewWithIdentifier(setw.contentView, @"settings.spots.c1.nodename")).stringValue isEqualToString:@"Test node"] &&
              [((NSComboBox *)viewWithIdentifier(setw.contentView, @"settings.spots.c1.node")).stringValue isEqualToString:expectedNode] &&
              ((NSButton *)viewWithIdentifier(setw.contentView, @"settings.spots.c1.post")).state == NSControlStateValueOn,
          "a node's card opens to its own settings");
    [(NSButton *)viewWithIdentifier(setw.contentView, @"settings.spots.disclosure.node.c1") performClick:nil];
    {  // A second node, moved to the top (as dragging does): it is Used for spotting; then removed.
        [(NSButton *)viewWithIdentifier(setw.contentView, @"settings.spots.add") performClick:nil];
        pump(0.2);
        NSWindow *sheet2 = setw.attachedSheet;
        [(NSButton *)viewWithIdentifier(sheet2.contentView, @"spots.add.cluster") performClick:nil];
        NSComboBox *box2 = (NSComboBox *)viewWithIdentifier(sheet2.contentView, @"settings.spots.add.node");
        NSInteger iz = [box2 indexOfItemWithObjectValue:@"cluster.iz3mez.it:8000"];
        [box2 selectItemAtIndex:iz];
        [[NSNotificationCenter defaultCenter] postNotificationName:NSComboBoxSelectionDidChangeNotification object:box2];  // as a click does
        bool readOnly = iz >= 0 && ((NSButton *)viewWithIdentifier(sheet2.contentView, @"settings.spots.add.post")).state == NSControlStateValueOff;
        box2.stringValue = @"127.0.0.1:1";
        ((NSTextField *)viewWithIdentifier(sheet2.contentView, @"settings.spots.add.login")).stringValue = @"k9tst";
        ((NSButton *)viewWithIdentifier(sheet2.contentView, @"settings.spots.add.post")).state = NSControlStateValueOn;
        [(NSButton *)viewWithIdentifier(sheet2.contentView, @"settings.spots.add.save") performClick:nil];
        pump(0.3);
        NSView *c2 = viewWithIdentifier(setw.contentView, @"settings.spots.card.node.c2");
        NSView *grip2 = nil;
        NSMutableArray *imgs = [NSMutableArray array];
        collect(c2, NSImageView.class, imgs);
        for (NSView *v in imgs)
            if ([NSStringFromClass(v.class) isEqualToString:@"ADIFCardGrip"]) grip2 = v;
        if (grip2) {  // its heading's menu: Move to Top (the moves without a pointer are the card's)
            NSMutableArray *heads = [NSMutableArray array];
            collect(c2, NSClassFromString(@"ADIFCardLiftHeader"), heads);
            NSMenu *moves = [(NSView *)heads.firstObject menuForEvent:[NSApp currentEvent]];
            if ([moves indexOfItemWithTitle:@"Move to Top"] >= 0) [moves performActionForItemAtIndex:[moves indexOfItemWithTitle:@"Move to Top"]];
        }
        pump(0.3);
        NSString *ini2 = @(::ini().c_str());
        NSString *p1 = [viewWithIdentifier(setw.contentView, @"settings.spots.capability.cluster.spotting") valueForKey:@"title"],
                 *p2 = [viewWithIdentifier(setw.contentView, @"node.c2.spotting") valueForKey:@"title"];
        NSStackView *cards = (NSStackView *)viewWithIdentifier(setw.contentView, @"settings.spots.cards");
        CHECK(readOnly && c2 && grip2 && cards.arrangedSubviews.firstObject.identifier &&
                  [cards.arrangedSubviews.firstObject.identifier isEqualToString:@"settings.spots.card.node.c2"] &&
                  [ini2 containsString:@"spotsOrder=node.c2,"] && [ini2 containsString:@"spotsClusterIds=c2,c1"] &&
                  [p2 isEqualToString:@"Used for spotting"] && [p1 isEqualToString:@"Spotting"],
              "a node from the list that wants a password isn't posted to at first (%d); moved to the top, a node is Used "
              "for spotting (%s / %s)",
              readOnly, p2.UTF8String, p1.UTF8String);
        {  // Spot Sources' cards moved without a pointer (Settings' rule for a reorderable list), here where their order is kept
           // already (spotsOrder), so that ADIFLint.ini ends as it began: the order left as it was.
            std::string said, off = cardMovesUnlike(setw, cards, @"source.title", [&] { return iniValue("spotsOrder"); }, &said);
            CHECK(off.empty(), "Spot Sources' cards moved without a pointer: %s (not:%s)", said.c_str(), off.empty() ? " none" : off.c_str());
        }
        {  // A card dragged past the bottom of Spot Configuration (the section lent to a panel) scrolls the panel's own view, never
           // Settings' (Settings at its longest page, Map Display, at its top); the card put back first after.
            NSMenuItem *item = nil;
            std::function<void(NSMenu *)> seek = [&](NSMenu *m) {
                for (NSMenuItem *mi in m.itemArray) {
                    if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.panels.spotsources"]) item = mi;
                    if (mi.submenu) seek(mi.submenu);
                }
            };
            seek(NSApp.mainMenu);
            showSettingsPage(@"map-display");
            NSClipView *settingsClip = viewWithIdentifier(setw.contentView, @"settings.page.map-display").enclosingScrollView.contentView;
            [settingsClip scrollToPoint:NSZeroPoint];
            NSPoint settingsWas = settingsClip.bounds.origin;
            if (item) [item.menu performActionForItemAtIndex:[item.menu indexOfItem:item]];
            pump(0.3);
            NSWindow *pw = windowIdentified(@"settings.panel.spotsources");
            NSStackView *lent = (NSStackView *)viewWithIdentifier(pw.contentView, @"settings.spots.cards");
            NSView *first = lent.arrangedSubviews.firstObject, *title = viewWithIdentifier(first, @"source.title");
            NSClipView *panelClip = lent.enclosingScrollView.contentView;
            [pw setContentSize:NSMakeSize(340, 300)];
            [pw.contentView layoutSubtreeIfNeeded];
            [panelClip scrollToPoint:NSZeroPoint];
            NSPoint panelWas = panelClip.bounds.origin;
            auto mouse = [&](NSEventType type, NSPoint p) {
                return [NSEvent mouseEventWithType:type location:p modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime
                                      windowNumber:pw.windowNumber context:nil eventNumber:0 clickCount:1
                                          pressure:type == NSEventTypeLeftMouseUp ? 0 : 1];
            };
            NSRect t = [title convertRect:title.bounds toView:nil];
            NSPoint p = NSMakePoint(NSMidX(t), NSMidY(t));
            [pw sendEvent:mouse(NSEventTypeLeftMouseDown, p)];
            for (int i = 0; i < 40; ++i) {  // down past the panel's bottom edge, and held there
                p.y = MAX(p.y - 30, -20.0);
                [pw sendEvent:mouse(NSEventTypeLeftMouseDragged, p)];
                pump(0.02);
            }
            [pw sendEvent:mouse(NSEventTypeLeftMouseUp, p)];
            pump(0.4);
            bool panelScrolled = panelClip.bounds.origin.y != panelWas.y, settingsStill = NSEqualPoints(settingsClip.bounds.origin, settingsWas);
            NSMutableArray *heads = [NSMutableArray array];
            collect(first, NSClassFromString(@"ADIFCardLiftHeader"), heads);
            NSMenu *moves = [(NSView *)heads.firstObject menuForEvent:[NSApp currentEvent]];
            if ([moves indexOfItemWithTitle:@"Move to Top"] >= 0 && [moves itemAtIndex:[moves indexOfItemWithTitle:@"Move to Top"]].enabled)
                [moves performActionForItemAtIndex:[moves indexOfItemWithTitle:@"Move to Top"]];
            bool back = lent.arrangedSubviews.firstObject == first;
            [pw performClose:nil];
            pump(0.3);
            showSettingsPage(@"spot-sources");
            CHECK(pw && panelScrolled && settingsStill && back,
                  "A card dragged past Spot Configuration's bottom edge scrolls its own panel (%d), not Settings (%d); put back first (%d)",
                  panelScrolled, settingsStill, back);
        }
        askInSheet(setw, setw.contentView, @"settings.spots.c2.remove", @"Remove");  // it asks first: answered Remove
        pump(0.3);
        CHECK(!viewWithIdentifier(setw.contentView, @"settings.spots.card.node.c2") &&
                  [[viewWithIdentifier(setw.contentView, @"settings.spots.capability.cluster.spotting") valueForKey:@"title"]
                      isEqualToString:@"Used for spotting"],
              "removed: the first node is Used for spotting again");
    }
    setField(@"settings.spots.email", @"test@example.org");
    setField(@"settings.spots.pskcall", @"k9tst");  // PSKReporter's callsign (no Your Station callsign here)
    [(NSButton *)viewWithIdentifier(setw.contentView, @"settings.spots.save") performClick:nil];
    [setw.contentView layoutSubtreeIfNeeded];
    CHECK(overlaps(setw.contentView) == 0, "Settings with Spots does not overlap");
    doneWithSettings();
    NSWindow *spotsPanel = windowTitled(@"Spots");
    CHECK(requests().empty(), "nothing is fetched before the Spots layer shows (the Spots panel %s; asked: %s)",
          spotsPanel && panelShown(spotsPanel) ? "shows" : "hidden", requests().c_str());

    // On the Air: the spots layer shows (its first time, with the spots' list and the countries worked, no squares);
    // the three feeds start. Their clock starts 150 seconds past the system's: a layout earlier (Panes: Spots Focus) showed the Spots
    // panel, whose feeds asked Spothole by the system's clock, and Spothole's two minutes are past for this first ask.
    feedsStart = (long long)time(nullptr) + 150;
    feedsClockAt(0);  // the feeds first asked now, by their clock
    [mapw makeKeyAndOrderFront:nil];
    NSSegmentedControl *liveSwitch = (NSSegmentedControl *)mapControl(@"map.workflow");
    liveSwitch.selectedSegment = 1;
    [liveSwitch sendAction:liveSwitch.action to:liveSwitch.target];
    CHECK(mapBox(@"show", @"spots").state == NSControlStateValueOn && mapBox(@"show", @"grid").state == NSControlStateValueOff &&
              mapBox(@"show", @"countries").state == NSControlStateValueOn && shown(@"map.group.spots") &&
              ((NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.list.kind")).selectedSegment == 3,
          "On the Air, the first time: the spots (%d) and their list (tab %ld), the countries worked (%d), no squares (%d); the Spots group shown %d, "
          "the workflow %s, kept before: %s",
          (int)mapBox(@"show", @"spots").state, (long)((NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.list.kind")).selectedSegment,
          (int)mapBox(@"show", @"countries").state, (int)mapBox(@"show", @"grid").state, shown(@"map.group.spots"),
          iniValue("mapWorkflow").c_str(), iniValue("mapWf1Saved").c_str());
    {  // On the Air's find: a grid is zoomed to and outlined; a call is placed (no callbook here: by its spot or country) and marked
        NSView *foundMap = nil;
        std::function<void(NSView *)> seek = [&](NSView *v) {
            if ([NSStringFromClass(v.class) isEqualToString:@"ADIFMapView"]) foundMap = v;
            for (NSView *sub in v.subviews)
                if (!foundMap) seek(sub);
        };
        seek(mapw.contentView);
        NSSearchField *find = (NSSearchField *)mapControl(@"map.find");
        double before = [[foundMap valueForKey:@"zoom"] doubleValue];
        find.stringValue = @"FN31";
        [find sendAction:find.action to:find.target];
        pump(0.2);
        bool gridMarked = [[foundMap valueForKey:@"hasFound"] boolValue] && [[foundMap valueForKey:@"zoom"] doubleValue] > before;
        find.stringValue = @"FN31PR61";
        [find sendAction:find.action to:find.target];
        pump(0.2);
        bool grid8 = [[foundMap valueForKey:@"hasFound"] boolValue] && [[foundMap valueForKey:@"zoom"] doubleValue] > before * 100;
        find.stringValue = @"1A0KM";
        [find sendAction:find.action to:find.target];
        pump(0.6);
        NSTextField *hover = (NSTextField *)viewWithIdentifier(mapw.contentView, @"map.hover");
        bool callMarked = [[foundMap valueForKey:@"hasFound"] boolValue] && [[foundMap valueForKey:@"zoom"] doubleValue] >= 6;
        if (SEL clear = NSSelectorFromString(@"clearFound"); [foundMap respondsToSelector:clear])  // returns nothing: called as such
            ((void (*)(id, SEL))[foundMap methodForSelector:clear])(foundMap, clear);
        find.stringValue = @"";
        CHECK(foundMap && gridMarked && grid8 && callMarked,
              "On the Air's find: FN31 zoomed to and outlined (%d), FN31PR61 closer (%d); 1A0KM placed and marked (%d) (%s)", gridMarked,
              grid8, callMarked, hover.stringValue.UTF8String);
    }
    [(NSButton *)viewWithIdentifier(mapw.contentView, @"map.spots.open") performClick:nil];
    pump(0.2);
    spotStatus = (NSTextField *)popoverView(@"map.spots.status");
    waitUntil([&] { return [spotStatus.stringValue hasPrefix:@"5 stations on the map"]; });
    req = requests();
    CHECK([spotStatus.stringValue hasPrefix:@"5 stations on the map, from 6 spots."] &&
              [spotStatus.stringValue containsString:@"DX cluster: connected to 127.0.0.1"] &&
              [spotStatus.stringValue containsString:@"as K9TST"] && [spotStatus.stringValue containsString:@"PSKReporter: 1 report of K9TST"],
          "the feeds' spots on the map: an RBN, a POTA and a DX spot from Spothole, the cluster's, PSKReporter's; SOTA dropped, "
          "the old one filtered (%s)",
          spotStatus.stringValue.UTF8String);
    CHECK(count(req, "SPOTHOLE https://spothole.app/api/v3/spots?activity=") == 1 && req.find("NO_ACTIVITY") != std::string::npos &&
              req.find("POTA") != std::string::npos && req.find("SOTA") == std::string::npos &&
              req.find("allow_qrt=false&limit=1000&max_age=86400") != std::string::npos,
          "Spothole asked once, for the programs and plain DX, never SOTA: %s", req.c_str());
    CHECK(count(req, "PSKREPORTER https://retrieve.pskreporter.info/query?callsign=K9TST&flowStartSeconds=-3600&rronly=1"
                     "&rptlimit=1000&appcontact=test%40example.org") == 1,
          "PSKReporter asked once, for the callsign on either side, with the address given");
    CHECK(heard == "K9TST\r\nset/skimmer\r\nsh/dx 5\r\n", "the cluster heard the login and the commands: '%s'", heard.c_str());
    [mapw.contentView layoutSubtreeIfNeeded];
    if (NSView *pv = popoverView(@"map.spots")) {
        CHECK(overlaps(pv.window.contentView) == 0, "the Spots popover does not overlap");
        snapshot(pv.window, "map-spots-popover");
    }

    // The popover's filters: a source unticked. Which programs show is the hunt's (no program pop-up since bv-14).
    NSButton *fromSpothole = (NSButton *)popoverView(@"map.spots.source.0");
    setBox(fromSpothole, false);
    CHECK([spotStatus.stringValue hasPrefix:@"2 stations on the map"], "Spothole's spots hidden: %s", spotStatus.stringValue.UTF8String);
    setBox(fromSpothole, true);
    CHECK(!popoverView(@"map.spots.program"), "Sources and Filters has no program pop-up: the hunt chooses");
    NSButton *potaTick = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.hunt.pota");
    const bool potaWas = potaTick.state == NSControlStateValueOn;
    setBox(potaTick, true);
    CHECK(potaTick && [spotStatus.stringValue hasPrefix:@"1 station on the map"], "the hunt's POTA tick: only POTA spots: %s",
          spotStatus.stringValue.UTF8String);
    setBox(potaTick, potaWas);
    CHECK([spotStatus.stringValue hasPrefix:@"5 stations on the map"], "nothing ticked: every spot again: %s",
          spotStatus.stringValue.UTF8String);
    for (NSWindow *w in [NSApp.windows copy])
        if (viewWithIdentifier(w.contentView, @"map.spots")) [w orderOut:nil];

    // A click on the cluster's spot (JO62, Berlin) describes it; Use in New QSO fills New QSO.
    [findButton(mapw.contentView, @"World") performClick:nil];
    pump(0.1);
    NSPoint berlin = pointFor(13.0, 52.5);
    [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, berlin, 1)];
    [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, berlin, 1)];
    NSString *described = labelContaining(mapw.contentView, @"DL1ABC on 7012 kHz");
    NSButton *useSpot = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.spots.use");
    CHECK([described containsString:@"by K1TTT (DX cluster); not in this log."] && !useSpot.hidden,
          "a spot clicked: %s", described.UTF8String);
    {  // Its information in the order you work it: what to tune, why, then the details, the source last but Heard by
        // (the rows a spot has: DL1ABC's country isn't in the test country file, nor its mode in the spot)
        std::string info = ((NSString *)[mapView performSelector:@selector(infoText)] ?: @"").UTF8String;
        size_t last = 0, found = 0;
        bool inOrder = true;
        for (const char *label : {"Frequency: ", "Mode: ", "Band: ", "For this log: ", "Reference: ", "Name: ", "Spotted: ", "Comment: ",
                                  "Signal report: ", "Distance: ", "In this log: ", "Grid: ", "Country: ", "Position: ", "Source: ", "Heard by: "})
            if (size_t at = info.find(std::string("\n") + label); at != std::string::npos) inOrder &= at > last, last = at, ++found;
        CHECK(inOrder && found >= 8 && info.find("\nFrequency: ") < info.find("\nSpotted: ") && info.find("\nDistance: ") < info.find("\nSource: "),
              "the spot's information in operating order: %s",
              [@(info.c_str()) stringByReplacingOccurrencesOfString:@"\n" withString:@" | "].UTF8String);
    }
    {  // Under the pointer, its ring turns: two long dashes, as large as the spot's own ring; away from it, gone
        [mapView mouseMoved:mouse(NSEventTypeMouseMoved, berlin, 0)];
        pump(0.1);
        NSView *ringsView = viewWithIdentifier(mapView, @"map.hoverrings");
        NSArray<CALayer *> *rings = ringsView.layer.sublayers;
        CAShapeLayer *ring = (CAShapeLayer *)rings.firstObject;
        bool shown = rings.count == 1 && !ring.hidden;
        CABasicAnimation *turn = (CABasicAnimation *)[ring animationForKey:@"turn"];
        bool reduced = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
        bool turning = reduced || (turn && [turn.toValue doubleValue] > 0);
        double circumference = shown ? M_PI * CGRectGetWidth(CGPathGetBoundingBox(ring.path)) : 0;
        bool dashed = shown && ring.lineDashPattern.count == 2 && [ring.lineDashPattern.firstObject doubleValue] > circumference / 4;
        bool own = shown && CGRectGetWidth(CGPathGetBoundingBox(ring.path)) <= 13;  // a spot's ring, 12 points across, no larger
        [mapView mouseExited:mouse(NSEventTypeMouseMoved, berlin, 0)];
        pump(0.1);
        CHECK(ringsView && shown && turning && dashed && own && ring.hidden,
              "a spot under the pointer: its own ring in two long dashes, turning (%d %d %d %d); away, gone", shown, turning, dashed, own);
    }
    if (mapw) snapshot(mapw, "map-spots");
    // The list under the map, of spots: each station spotted in view, with its frequency, mode and age;
    // a row chooses the spot as a click on it does.
    {
        NSSegmentedControl *kind = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.list.kind");
        NSTableView *rowsTable = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.list.table");
        NSTextField *title = (NSTextField *)viewWithIdentifier(mapw.contentView, @"map.list.title");
        kind.selectedSegment = 3;
        [kind sendAction:kind.action to:kind.target];
        NSInteger rows = [rowsTable.dataSource numberOfRowsInTableView:rowsTable], dl = -1;
        for (NSInteger r = 0; r < rows; ++r)
            if ([cell(rowsTable, r, @"call") isEqualToString:@"DL1ABC"]) dl = r;
        CHECK(rows >= 3 && [title.stringValue hasPrefix:@"Spots in View ("] && dl >= 0 && [cell(rowsTable, dl, @"khz") isEqualToString:@"7012"] &&
                  rowsTable.selectedRow == dl,
              "Spots: the stations spotted in view (%s), DL1ABC on 7012 kHz chosen as on the map (row %ld)", title.stringValue.UTF8String, (long)dl);
        [rowsTable deselectAll:nil];
        if (dl >= 0) [rowsTable selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)dl] byExtendingSelection:NO];
        CHECK([labelContaining(mapw.contentView, @"DL1ABC on 7012 kHz") length] && !useSpot.hidden, "a spot's row chooses the spot");
        [mapw.contentView layoutSubtreeIfNeeded];
        NSScrollView *listScroll = rowsTable.enclosingScrollView;
        CHECK(NSMaxX([rowsTable rectOfColumn:rowsTable.numberOfColumns - 1]) <= NSWidth(listScroll.contentView.bounds) + 0.5,
              "the spots' columns fit the panel (%.0f of %.0f)", NSMaxX([rowsTable rectOfColumn:rowsTable.numberOfColumns - 1]),
              NSWidth(listScroll.contentView.bounds));
        snapshot(mapw, "map-list-spots");
        // A POTA activator's spot (K9ABC, from Spothole): POTA's tree as its mark in the list, and on the map
        // the park badge with the spot's ring round it (its pale disc beside the tree), found to its ring.
        NSInteger k9 = -1;
        for (NSInteger r = 0; r < rows; ++r)
            if ([cell(rowsTable, r, @"call") isEqualToString:@"K9ABC"]) k9 = r;
        auto markOf = [&](NSInteger r) {
            NSTextField *m = (NSTextField *)[rowsTable.delegate tableView:rowsTable viewForTableColumn:[rowsTable tableColumnWithIdentifier:@"mark"]
                                                                     row:r];
            return m.attributedStringValue;
        };
        CHECK(k9 >= 0 && dl >= 0 && markOf(k9).containsAttachments && !markOf(dl).containsAttachments,
              "a POTA spot's row has POTA's tree, a plain spot's a dot");
        // Colour by applies to spots: by confirmation, what each means for the log (1A0KM on 40m: the SMOM
        // worked only on 20m, a new band; DL1ABC: an entity the test country data doesn't know, grey); by band
        // and by mode, their own.
        NSInteger sm = -1;
        for (NSInteger r = 0; r < [rowsTable.dataSource numberOfRowsInTableView:rowsTable]; ++r)
            if ([cell(rowsTable, r, @"call") isEqualToString:@"1A0KM"]) sm = r;
        auto markColour = [&](NSInteger r) {
            NSTextField *m = (NSTextField *)[rowsTable.delegate tableView:rowsTable viewForTableColumn:[rowsTable tableColumnWithIdentifier:@"mark"]
                                                                     row:r];
            return [m.textColor colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
        };
        pick(colour, @"Colour by confirmation");
        [kind sendAction:kind.action to:kind.target];
        NSColor *smNeed = markColour(sm), *dlNeed = markColour(dl);
        {  // POTA activators' spots by their park: the legend has a park not hunted and one hunted (VoiceOver's actions name them)
            [mapView display];
            NSMutableArray *names = [NSMutableArray array];
            for (NSAccessibilityCustomAction *a in mapView.accessibilityCustomActions) [names addObject:a.name];
            NSString *all = [names componentsJoinedByString:@" | "];
            CHECK([all containsString:@"POTA activators: a park you haven't hunted"] && [all containsString:@"POTA activators: a park you've hunted"],
                  "the legend: POTA activators by their park (%s)", all.UTF8String);
            SEL drawnSel = NSSelectorFromString(@"legendLayersForTests");  // the layers whose rows it drew, the spots' among them
            NSString *drawn = [mapView respondsToSelector:drawnSel] ? ((NSString * (*)(id, SEL)) objc_msgSend)(mapView, drawnSel) : @"";
            CHECK([[drawn componentsSeparatedByString:@" "] containsObject:@"spots"],
                  "the legend: the spots' section, from the Spots layer's entry (%s)", drawn.UTF8String);
        }
        pick(colour, @"Colour by band");
        [kind sendAction:kind.action to:kind.target];
        NSColor *smBand = markColour(sm);
        pick(colour, @"Colour by mode");
        [kind sendAction:kind.action to:kind.target];
        NSColor *smMode = markColour(sm);
        CHECK(sm >= 0 && ![smNeed isEqual:dlNeed] && ![smNeed isEqual:smBand] && ![smBand isEqual:smMode],
              "spots follow Colour by: what they mean for the log, their band, their mode");
        pick(colour, @"Colour by confirmation");
        [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, pointFor(12.43, 41.9), 1)];
        [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, pointFor(12.43, 41.9), 1)];
        std::string smInfo = ((NSString *)[mapView performSelector:@selector(infoText)] ?: @"").UTF8String;
        CHECK(smInfo.find("For this log: new band for Sov Mil Order of Malta (40m)") != std::string::npos,
              "the spot says what it means for the log: %s", smInfo.c_str());
        voiceOver();  // the legend with the spots' section, 1A0KM's spot chosen
        {  // JA1XYZ's spot gives no grid and no good place: at its country's centre, its distance rough; 1A0KM's place is good
            NSInteger ja = -1;
            for (NSInteger r = 0; r < [rowsTable.dataSource numberOfRowsInTableView:rowsTable]; ++r)
                if ([cell(rowsTable, r, @"call") isEqualToString:@"JA1XYZ"]) ja = r;
            CHECK(ja >= 0 && [cell(rowsTable, ja, @"distance") hasPrefix:@"\u2248 "] && ![cell(rowsTable, sm, @"distance") hasPrefix:@"\u2248"],
                  "a spot at its country's centre: a rough distance (%s), one with a good place not (%s)",
                  ja >= 0 ? cell(rowsTable, ja, @"distance").UTF8String : "", cell(rowsTable, sm, @"distance").UTF8String);
        }
        // The selected panel: the contact (the station's DXCC entity's bands and modes, and your QSOs with the call), and
        // the situation (today, the spots most wanted as links, the bands on the air, the sun at home).
        [mapView mouseMoved:mouse(NSEventTypeMouseMoved, pointFor(12.43, 41.9), 0)];
        NSTextField *slots = (NSTextField *)viewWithIdentifier(mapw.contentView, @"map.contact.slots");
        CHECK(!slots.hidden && [slots.stringValue hasPrefix:@"Sov Mil Order of Malta:"] && [slots.stringValue containsString:@" 20 "] &&
                  [slots.stringValue containsString:@"1A0KM not in this log"],
              "the contact: the spotted station's entity, its bands and modes, the call not in the log (%s)", slots.stringValue.UTF8String);
        NSButton *wantedLink = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.wanted.0");
        NSString *air = ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.air")).stringValue;
        NSString *today = ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.today")).stringValue;
        NSString *bands = ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.bands.line")).stringValue;
        CHECK(wantedLink && [wantedLink.attributedTitle.string isEqualToString:@"1A0KM 40m new band"] && ![air containsString:@"On the air: "] &&
                  [air containsString:@"Sun at EN52WA: "] && [today hasPrefix:@"Today (UTC): "] && shown(@"map.bands.section") &&
                  [bands rangeOfString:@" spotted"].location != NSNotFound && viewWithIdentifier(mapw.contentView, @"map.band.40m"),
              "the situation: %s; %s; %s; band conditions: %s", wantedLink.attributedTitle.string.UTF8String, today.UTF8String, air.UTF8String,
              bands.UTF8String);
        {  // A band's name in Band conditions sets the band filter, and clears it again.
            NSButton *forty = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.band.40m");
            NSPopUpButton *bandMenu = findPopupWith(mapw.contentView, @"All bands");
            [forty performClick:nil];
            NSString *chosenBand = bandMenu.titleOfSelectedItem;
            bool focused = [((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.bands.line")).stringValue hasPrefix:@"40m: "];
            NSString *bandHeading = ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.bands.caption")).stringValue;
            NSString *fewer = ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.scope")).stringValue;
            [(NSButton *)viewWithIdentifier(mapw.contentView, @"map.band.40m") performClick:nil];
            NSString *allHeading = ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.bands.caption")).stringValue;
            CHECK([chosenBand isEqualToString:@"40m"] && focused && bandMenu.indexOfSelectedItem == 0,
                  "Band conditions: 40m chosen sets the band filter and its line (%s), again clears it", chosenBand.UTF8String);
            CHECK([bandHeading isEqualToString:@"Band conditions: every band, 40m in focus"] && [allHeading isEqualToString:@"Band conditions"] &&
                      [fewer rangeOfString:@" of "].location != NSNotFound && [fewer containsString:@"stations on the map"],
                  "the band filter: Band conditions says it shows every band (%s, then %s); the toolbar says how many the filters keep (%s)",
                  bandHeading.UTF8String, allHeading.UTF8String, fewer.UTF8String);
        }
        [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, berlin, 1)];
        [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, berlin, 1)];
        [wantedLink performClick:nil];
        std::string chosenInfo = ((NSString *)[mapView performSelector:@selector(infoText)] ?: @"").UTF8String;
        CHECK(chosenInfo.find("1A0KM\n") == 0, "a wanted spot's link chooses it on the map: %s", chosenInfo.c_str());
        snapshot(mapw, "map-status");
        [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, berlin, 1)];  // DL1ABC again, for Use in New QSO below
        [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, berlin, 1)];
        kind.selectedSegment = 2;
        [kind sendAction:kind.action to:kind.target];
        showBox(-90.2, 42.6, -88.6, 43.5);
        NSPoint madison = pointFor(-89.4, 43.07);
        [mapView mouseMoved:mouse(NSEventTypeMouseMoved, NSMakePoint(madison.x - 60, madison.y - 60), 0)];
        NSColor *disc = colourAt(mapImage(), NSMakePoint(madison.x + 0.5 * 6.5, madison.y + 0.5 * 6.5));
        [mapView mouseMoved:mouse(NSEventTypeMouseMoved, NSMakePoint(madison.x + 9.5, madison.y), 0)];
        NSString *onRing = hoverText();  // what the pointer is on, in the footer
        CHECK(disc.redComponent > 0.8 && disc.redComponent - disc.blueComponent > 0.06 && [onRing containsString:@"K9ABC on 7185 kHz"],
              "a POTA spot on the map: the park badge (%.2f %.2f %.2f), found at its ring: %s", disc.redComponent, disc.greenComponent,
              disc.blueComponent, onRing.UTF8String);
        snapshot(mapw, "map-pota-spot");
        [findButton(mapw.contentView, @"World") performClick:nil];
    }
    [useSpot performClick:nil];
    pump(0.3);
    NSWindow *qwSpot = qsoWindow();
    CHECK(qwSpot && [qsoControl(qwSpot, @"CALL").stringValue isEqualToString:@"DL1ABC"] &&
              [qsoControl(qwSpot, @"FREQ").stringValue isEqualToString:@"7.012"] && !qsoControl(qwSpot, @"SIG"),
          "the spot in New QSO, with no program rows for a plain DX spot");
    if (qwSpot) {
        qsoControl(qwSpot, @"CALL").stringValue = @"";
        [findButton(panelView(qwSpot), @"Close") performClick:nil];  // in the console (it is open): its frame closed
    }

    // Spots... and Refresh sit in the Markers row; Refresh works while spots show.
    NSView *spotsOpen = viewWithIdentifier(mapw.contentView, @"map.spots.open");
    NSButton *refreshButton = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.spots.refresh");
    NSView *moreFiltersView = viewWithIdentifier(mapw.contentView, @"map.filter.more");
    CHECK(spotsOpen && refreshButton && refreshButton.enabled && spotsOpen.superview == refreshButton.superview &&
              spotsOpen.superview != moreFiltersView.superview && [refreshButton.accessibilityLabel isEqualToString:@"Refresh Spots"],
          "Spots... and Refresh in the Markers row, Refresh on while spots show");
    // The station that heard a spot: an RBN skimmer near Baltimore, its own marker; clicked, it says what it heard.
    NSPoint skimmer = pointFor(-76.6, 39.3);
    [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, skimmer, 1)];
    [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, skimmer, 1)];
    NSString *spotterText = labelContaining(mapw.contentView, @"W3LPL-#, a spotter");
    CHECK([spotterText containsString:@"heard 1 station: JA1XYZ 20m."] && [spotterText containsString:@"A Reverse Beacon Network skimmer."] &&
              useSpot.hidden,
          "a spotter clicked: %s", spotterText.UTF8String);
    // PSKReporter: your signal is the spot; G4RCV (London), which heard it, is a spotter.
    auto infoText = [&]() { return std::string(((NSString *)[mapView performSelector:@selector(infoText)] ?: @"").UTF8String); };
    NSPoint london = pointFor(-0.1, 51.5);
    [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, london, 1)];
    [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, london, 1)];
    NSString *heardYou = labelContaining(mapw.contentView, @"G4RCV, a spotter: heard 1 station: K9TST 20m.");
    std::string box = infoText();
    CHECK(heardYou && box.find("G4RCV\n") == 0 && box.find("Grid: IO91wm") != std::string::npos &&
              box.find("Position: 51.52\u00B0 N, 0.13\u00B0 W (from its grid)") != std::string::npos &&
              box.find("Heard: K9TST 20m FT8   -15 dB") != std::string::npos,
          "a station that heard your signal, and its information box: %s", box.c_str());
    // A skimmer's spot gives its signal report.
    NSPoint tokyo = pointFor(139.7, 35.6);
    [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, tokyo, 1)];
    [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, tokyo, 1)];
    NSString *skimmed = labelContaining(mapw.contentView, @"JA1XYZ on 14025 kHz CW");
    CHECK([skimmed containsString:@"by W3LPL-# (Spothole)"] && [skimmed containsString:@"Signal report +20 dB."], "a skimmer's spot: %s",
          skimmed.UTF8String);
    box = infoText();
    CHECK(box.find("JA1XYZ\nFrequency: 14025 kHz\nMode: CW\nBand: 20m\nSpotted: ") == 0 &&
              box.find("Source: Spothole (RBN)") != std::string::npos && box.find("Location:") == std::string::npos &&
              box.find("Signal report: +20 dB") != std::string::npos &&
              box.find("Position: 35.60\u00B0 N, 139.70\u00B0 E (from the spot)") != std::string::npos &&
              box.find("Distance: ") != std::string::npos && box.find("In this log: not in this log") != std::string::npos &&
              box.find("Comment: CW 20 dB 25 WPM CQ") != std::string::npos && box.find("Heard by: W3LPL-#   +20 dB") != std::string::npos,
          "a spot's information box: %s", box.c_str());
    if (mapw) snapshot(mapw, "map-spot-info");
    NSPoint ocean = pointFor(-40, -40);  // the South Atlantic: nothing there
    [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, ocean, 1)];
    [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, ocean, 1)];
    CHECK(infoText().empty(), "clicking elsewhere closes the information box");
    // Refresh keeps to the feeds' limits: Spothole asked under a minute ago, PSKReporter under five; the cluster is live.
    feedsClockAt(30);
    [refreshButton performClick:nil];
    pump(0.3);
    NSString *refreshed = labelContaining(mapw.contentView, @"Spothole: asked");
    req = requests();
    CHECK([refreshed containsString:@"Spothole: asked less than a minute ago."] &&
              [refreshed containsString:@"DX cluster: connected to Test node; spots arrive as the node sends them."] &&
              [refreshed containsString:@"PSKReporter: asked at most once in 5 minutes; next at "] && count(req, "SPOTHOLE ") == 1 &&
              count(req, "PSKREPORTER ") == 1,
          "Refresh keeps to the feeds' limits: %s", refreshed.UTF8String);
    // Map Display → Spots: spotters hidden take their markers away; label details are kept.
    CHECK(mapDisplayPick(@"spotters", @"Hidden") && mapDisplaySet(@"spotfreq", true) && mapDisplaySet(@"spotfade", false) &&
              mapDisplayControl(@"spotmode") && mapDisplayControl(@"spotage") && mapDisplayControl(@"spotsnr"),
          "Style Options has Spots: spotters, the label's details, fading");
    [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, skimmer, 1)];
    [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, skimmer, 1)];
    CHECK(!labelContaining(mapw.contentView, @"W3LPL-#, a spotter"), "spotters hidden: no spotter under the pointer");
    CHECK(mapDisplayPick(@"spotters", @"Faint grey") && mapDisplayPick(@"spotlines", @"Faint grey") &&
              mapDisplayPick(@"spotlines", @"Faint, in the spot's colour"),
          "spotters faint grey; the spotters' lines faint grey or faint");
    CHECK(mapDisplayPick(@"spotters", @"Markers and calls"), "spotters with their calls");
    if (mapw) snapshot(mapw, "map-spotters");
    if (NSView *sp = mapDisplayPage()) {
        CHECK(overlaps(sp) == 0, "Map Display with Spots: no overlaps (%d)", overlaps(sp));
        snapshotView(viewWithIdentifier(mapDisplayWindow().contentView, @"settings.page.map-display"), "settings-map-display-spots");
    }
    {
        NSString *ini = @(::ini().c_str());
        CHECK([ini containsString:@"mapSpotLabelFreq=1"] && [ini containsString:@"mapSpotFade=0"] &&
                  [ini containsString:@"mapSpotterStyle=3"] && [ini containsString:@"mapSpotLineStyle=1"],
              "the spot style is kept");
    }
    mapDisplayPick(@"spotters", @"Markers"), mapDisplayPick(@"spotlines", @"In the spot's colour"), mapDisplaySet(@"spotfreq", false),
        mapDisplaySet(@"spotfade", true);
    closeMapDisplay();  // Settings as it was, for its visit below
    // Settings → Spot Sources: PSKReporter around the grid square; switching doesn't ask again within five minutes.
    run("Settings...");
    openSettingsGroup(setw, @"settings.spots");  // its status line, in Settings' own window
    {  // PSKReporter's card, open
        NSView *pskBody = viewWithIdentifier(setw.contentView, @"settings.spots.body.psk");
        if (pskBody.hidden) [(NSButton *)viewWithIdentifier(setw.contentView, @"settings.spots.disclosure.psk") performClick:nil];
    }
    NSPopUpButton *pskQuery = (NSPopUpButton *)viewWithIdentifier(setw.contentView, @"settings.spots.pskquery");
    CHECK(pskQuery.numberOfItems == 4, "Settings offers PSKReporter by callsign, around the grid square, the ARRL section's region or the state");
    feedsClockAt(40);
    [pskQuery selectItemAtIndex:1];
    [pskQuery sendAction:pskQuery.action to:pskQuery.target];
    pump(0.5);
    NSString *pskSaid = labelContaining(setw.contentView, @"asked at most once");
    CHECK([pskSaid containsString:@"PSKReporter: asked at most once in 5 minutes; next at "] && count(requests(), "PSKREPORTER ") == 1,
          "around the grid: no new question within five minutes (%s)", pskSaid.UTF8String);
    [pskQuery selectItemAtIndex:0];
    [pskQuery sendAction:pskQuery.action to:pskQuery.target];
    // Another callsign to ask PSKReporter about; kept, and still no question within five minutes.
    NSTextField *pskCall = (NSTextField *)viewWithIdentifier(setw.contentView, @"settings.spots.pskcall");
    pskCall.stringValue = @"k1abc";
    [(NSButton *)viewWithIdentifier(setw.contentView, @"settings.spots.save") performClick:nil];
    pump(0.3);
    {
        NSString *ini = @(::ini().c_str());
        CHECK([ini containsString:@"spotsPskCall=K1ABC"] && count(requests(), "PSKREPORTER ") == 1,
              "PSKReporter's callsign kept (upper case); no new question within five minutes");
    }
    pskCall.stringValue = @"K9TST";
    [(NSButton *)viewWithIdentifier(setw.contentView, @"settings.spots.save") performClick:nil];
    doneWithSettings();
    // Night Mode: every ADIF Lint window dark and through the red filter, the Map in its Night palette; off again.
    run("Night Mode");
    auto nightOn = [](NSWindow *w) {
        return w && [w.appearance.name isEqualToString:NSAppearanceNameDarkAqua] && w.contentView.contentFilters.count == 1 &&
               w.contentView.layerUsesCoreImageFilters;
    };
    NSView *displayw = mapDisplayPage();
    NSControl *palettePick = mapDisplayControl(@"palette");
    NSView *nightNote = displayw ? viewWithIdentifier(displayw, @"settings.mapdisplay.nightnote") : nil;
    CHECK(nightOn(mapw) && nightOn(setw) && displayw && mapDisplayWindow() == setw && palettePick && !palettePick.enabled && nightNote &&
              !nightNote.hidden,
          "Night Mode: the Map and Settings red on black, Settings at Map Display; the palette set by it, and said so");
    [(NSButton *)viewWithIdentifier(mapw.contentView, @"map.spots.open") performClick:nil];
    pump(0.2);
    NSView *spotsContent = popoverView(@"map.spots");
    CHECK(spotsContent && spotsContent.contentFilters.count == 1, "Night Mode: the Spots popover too");
    for (NSWindow *w in [NSApp.windows copy])
        if (viewWithIdentifier(w.contentView, @"map.spots")) [w orderOut:nil];
    if (mapw) snapshot(mapw, "map-night");
    run("Night Mode");
    CHECK(mapw.contentView.contentFilters.count == 0 && !mapw.appearance && mapDisplayControl(@"palette").enabled && nightNote.hidden,
          "Night Mode off: the windows as they were (filters %lu, appearance %s, palette %d, its line %s)",
          (unsigned long)mapw.contentView.contentFilters.count, mapw.appearance.name.UTF8String ?: "none", (int)mapDisplayControl(@"palette").enabled,
          nightNote.hidden ? "gone" : "shown");
    closeMapDisplay();  // Settings as it was, for the checks after

    // More Filters' Spots. Who hears one station: DL1ABC (the cluster's spot), with K1TTT, which heard it.
    [(NSButton *)viewWithIdentifier(mapw.contentView, @"map.filter.more") performClick:nil];
    pump(0.2);
    NSButton *onlyBox = (NSButton *)popoverView(@"map.spots.only");
    NSTextField *onlyCall = (NSTextField *)popoverView(@"map.spots.onlycall");
    CHECK(onlyBox && onlyCall && [onlyBox isDescendantOf:popoverView(@"map.filters")] && !viewWithIdentifier(mapw.contentView, @"map.spots.only") &&
              onlyBox.state == NSControlStateValueOff && [onlyBox.title isEqualToString:@"Show who hears"],
          "Who hears, in More Filters' Spots (no longer in the sidebar), off at first");
    onlyCall.stringValue = @"dl1abc";
    [onlyCall sendAction:onlyCall.action to:onlyCall.target];
    [(NSButton *)viewWithIdentifier(mapw.contentView, @"map.spots.open") performClick:nil];
    pump(0.2);
    spotStatus = (NSTextField *)popoverView(@"map.spots.status");
    CHECK(onlyBox.state == NSControlStateValueOn && [onlyCall.stringValue isEqualToString:@"DL1ABC"] &&
              [spotStatus.stringValue hasPrefix:@"1 station on the map"],
          "a callsign typed: who hears it (%s)", spotStatus.stringValue.UTF8String);
    {  // The markers are the stations that heard it: each said as "heard DL1ABC", never as a spot made by DL1ABC.
        NSTableView *listTable = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.list.table");
        NSSegmentedControl *listKind = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.list.kind");
        NSInteger kindWas = listKind.selectedSegment;
        listKind.selectedSegment = 3;  // Spots
        [listKind sendAction:listKind.action to:listKind.target];
        pump(0.2);
        std::string cells;
        bool heardSaid = false, spottedBy = false;
        for (NSInteger r = 0; listTable && r < [listTable.dataSource numberOfRowsInTableView:listTable]; ++r)
            for (NSTableColumn *col in listTable.tableColumns) {
                NSString *t = cell(listTable, r, col.identifier);
                heardSaid |= [t isEqualToString:@"heard DL1ABC"];
                spottedBy |= [col.identifier isEqualToString:@"spotter"] && [t isEqualToString:@"DL1ABC"];
                if (t.length) cells += std::string(t.UTF8String) + "|";
            }
        CHECK(heardSaid && !spottedBy, "Who hears: the list says each station heard DL1ABC (%s)", cells.c_str());
        listKind.selectedSegment = kindWas;
        [listKind sendAction:listKind.action to:listKind.target];
        pump(0.2);
    }
    setBox(onlyBox, false);
    CHECK(![spotStatus.stringValue hasPrefix:@"1 station on the map"], "Who hears off: every station again (%s)",
          spotStatus.stringValue.UTF8String);
    {  // Stations spotted and Heard by, alone and together; a tag removes one
        NSTokenField *spotted = (NSTokenField *)popoverView(@"map.filter.spotted"), *heardBy = (NSTokenField *)popoverView(@"map.filter.heardby");
        auto scope = [&]() {
            pump(0.2);
            return std::string((((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.scope")).stringValue ?: @"").UTF8String);
        };
        auto calls = [&](NSTokenField *t, NSArray *list) {
            t.objectValue = list;
            [t sendAction:t.action to:t.target];
        };
        calls(spotted, @[ @"dl1abc" ]);
        std::string one = scope();
        calls(heardBy, @[ @"K1TTT" ]);
        std::string both = scope();
        if (NSView *filters = popoverView(@"map.filters")) snapshot(filters.window, "map-filters-spots");
        calls(heardBy, @[ @"N0BODY" ]);
        std::string none = scope();
        NSButton *tag = nil;
        for (NSView *v in viewWithIdentifier(mapw.contentView, @"map.chips").subviews)
            if ([v isKindOfClass:NSButton.class] && [((NSButton *)v).title hasPrefix:@"Heard by: N0BODY"]) tag = (NSButton *)v;
        [tag performClick:nil];
        std::string untagged = scope();
        calls(spotted, @[]);
        std::string all = scope();
        auto count = [](const std::string &t) {  // "(the feeds' symbol)  1 of 5 stations on the map": 1
            size_t of = t.find(" of ");
            size_t from = of == std::string::npos ? 0 : t.rfind(' ', of - 1);
            return of == std::string::npos ? -1 : std::atoi(t.substr(from + 1, of - from - 1).c_str());
        };
        CHECK(count(one) == 1 && count(both) == 1 && count(none) == 0 && tag && count(untagged) == 1 && count(all) > 1,
              "Stations spotted DL1ABC (%s); heard by K1TTT too (%s), by N0BODY (%s); its tag removed (%s); none chosen (%s)", one.c_str(),
              both.c_str(), none.c_str(), untagged.c_str(), all.c_str());
    }
    for (NSWindow *w in [NSApp.windows copy])
        if (viewWithIdentifier(w.contentView, @"map.spots")) [w orderOut:nil];

    // Spot when logging: DL1ABC logged from its spot. New QSO's two boxes, off at first; ticked, Log QSO posts a
    // dx command the node echoes, and the box stays ticked; the same station on the same band within 10 minutes isn't.
    [findButton(mapw.contentView, @"World") performClick:nil];
    pump(0.1);
    [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, berlin, 1)];
    [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, berlin, 1)];
    [useSpot performClick:nil];
    pump(0.3);
    {  // the Static Map of the spotted station, its Spot Info card on: kept, and its place, when the hunt leaves the station out
        NSWindow *cm = showPanel(@"contactmap", @"Static Map");
        if (cm) {
            auto said = [&] { return std::string((panelView(cm).accessibilityLabel ?: @"").UTF8String); };
            NSButton *pota = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.hunt.pota");
            const std::string before = said();
            const std::string scope = ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.scope")).stringValue.UTF8String;
            [pota performClick:nil];
            pump(0.3);
            const std::string hunting = said();
            const std::string scoped = ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.scope")).stringValue.UTF8String;
            [pota performClick:nil];
            pump(0.3);
            CHECK(pota && before.find("DL1ABC spotted") != std::string::npos && hunting == before && scoped != scope && said() == before,
                  "the hunt ticked to parks (%s; then %s): the station in hand keeps its card and its place (%s; then %s)", scope.c_str(),
                  scoped.c_str(), before.c_str(), hunting.c_str());
        }
        if (cm && getenv("ADIFLINT_SNAPSHOT_DIR")) {
            [cm setContentSize:NSMakeSize(560, 380)];
            [panelView(cm) display];
            snapshot(cm, "contact-map-spot");
            std::function<void(NSMenu *)> hide = [&](NSMenu *m) {  // hidden again from the Panels menu: in the console, its frame closes
                for (NSMenuItem *mi in m.itemArray) {
                    if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.panels.contactmap"]) [m performActionForItemAtIndex:[m indexOfItem:mi]];
                    else if (mi.submenu) hide(mi.submenu);
                }
            };
            if (panelShown(cm)) hide(NSApp.mainMenu);
            pump(0.2);
        } else if (cm && panelShown(cm)) [cm performClose:nil];
    }
    NSWindow *qwLog = qsoWindow();
    NSButton *spotCluster = (NSButton *)viewWithIdentifier(panelView(qwLog), @"qso.spot.cluster");
    NSButton *spotPota = (NSButton *)viewWithIdentifier(panelView(qwLog), @"qso.spot.pota");
    NSTextField *spotLine = (NSTextField *)viewWithIdentifier(panelView(qwLog), @"qso.spot.status");
    size_t (^dxSent)(void) = ^size_t {  // a block: heard is __block
        size_t n = 0;
        for (size_t at = heard.find("\r\ndx 7012.0 DL1ABC"); at != std::string::npos; at = heard.find("\r\ndx 7012.0 DL1ABC", at + 1)) ++n;
        return n;
    };
    auto logIt = [&]() {
        qsoControl(qwLog, @"CALL").stringValue = @"DL1ABC";
        qsoControl(qwLog, @"FREQ").stringValue = @"7.012";
        qsoControl(qwLog, @"MODE").stringValue = @"CW";
        [findButton(panelView(qwLog), @"Log QSO") performClick:nil];
        pump(0.3);
    };
    pump(0.6);
    waitUntil([&] { return [spotCluster.toolTip containsString:@"(127.0.0.1:"]; });  // the spots' change notice: the cluster is connected
    CHECK(spotCluster && spotPota && spotCluster.state == NSControlStateValueOff && spotPota.state == NSControlStateValueOff &&
              spotCluster.enabled && [spotCluster.toolTip containsString:@"(127.0.0.1:"] && spotPota.enabled &&
              [spotPota.toolTip containsString:@"POTA activation"] && spotLine.hidden,
          "New QSO's spot boxes: both editable; the cluster can (connected), pota.app can't (not activating): '%s'",
          spotPota.toolTip.UTF8String);
    setBox(spotPota, true);
    CHECK(spotPota.state == NSControlStateValueOn, "an unavailable spot option can still be selected");
    setBox(spotPota, false);
    NSTextField *stationLine = (NSTextField *)viewWithIdentifier(panelView(qwLog), @"qso.station.summary");
    NSView *stationPopup = viewWithIdentifier(panelView(qwLog), @"qso.station");
    CHECK([stationLine.stringValue isEqualToString:@"KW9D \u00B7 EN52wa \u00B7 5 W \u00B7 Elecraft T1"] &&
              NSMinY([stationPopup convertRect:stationPopup.bounds toView:nil]) >
                  NSMinY([qsoControl(qwLog, @"CALL") convertRect:qsoControl(qwLog, @"CALL").bounds toView:nil]),
          "New QSO's first row: the station's profile and what it writes (%s)", stationLine.stringValue.UTF8String);
    logIt();
    CHECK(dxSent() == 0 && spotLine.hidden, "logged with the boxes off: nothing spotted, nothing said");
    setBox(spotCluster, true);
    logIt();
    waitUntil([&] { return [spotLine.stringValue containsString:@"spotted"]; });
    CHECK(heard.find("\r\ndx 7012.0 DL1ABC CW\r\n") != std::string::npos && dxSent() == 1 && !spotLine.hidden &&
              [spotLine.stringValue hasPrefix:@"DX cluster: spotted (DX de K9TST:"],
          "ticked: Log QSO spots DL1ABC on the cluster, the mode as its comment, and says the node's echo (%s)",
          spotLine.stringValue.UTF8String);
    CHECK(overlaps(panelView(qwLog)) == 0, "New QSO with the spot line does not overlap");
    snapshot(qwLog, "new-qso-spotted");
    logIt();
    CHECK(dxSent() == 1 && spotCluster.state == NSControlStateValueOn &&
              [spotLine.stringValue isEqualToString:@"DX cluster: DL1ABC was spotted on 40m in the last 10 minutes."],
          "the box stays ticked; the same station on the same band again within 10 minutes isn't spotted (%s)",
          spotLine.stringValue.UTF8String);
    setBox(spotCluster, false);
    // HRDLog.net On Air: the box shows with its account; ticked, the QSO's frequency, mode and rig go there.
    NSButton *spotHrdlog = (NSButton *)viewWithIdentifier(panelView(qwLog), @"qso.spot.hrdlog");
    NSButton *spotOhc = (NSButton *)viewWithIdentifier(panelView(qwLog), @"qso.spot.openhamclock");
    NSString *fakeLog = [@(getenv("ADIFLINT_FAKE_LOOKUP_DIR")) stringByAppendingPathComponent:@"uploads.log"];
    auto sentLog = [&] {
        return std::string(([NSString stringWithContentsOfFile:fakeLog encoding:NSUTF8StringEncoding error:nil] ?: @"").UTF8String);
    };
    CHECK(spotHrdlog && !spotHrdlog.hiddenOrHasHiddenAncestor && spotOhc && !spotOhc.hiddenOrHasHiddenAncestor &&
              [spotOhc.toolTip containsString:@"grid (GRIDSQUARE)"],
          "the account boxes show with their accounts: HRDLog.net On Air, and OpenHamClock (it needs the grid: %s)",
          spotOhc.toolTip.UTF8String);
    setBox(spotHrdlog, true);
    qsoControl(qwLog, @"CALL").stringValue = @"DL2XYZ";
    qsoControl(qwLog, @"FREQ").stringValue = @"7.012";
    qsoControl(qwLog, @"MODE").stringValue = @"CW";
    [findButton(panelView(qwLog), @"Log QSO") performClick:nil];
    waitUntil([&] { return [spotLine.stringValue containsString:@"On Air: 7012"]; });
    CHECK(sentLog().find("HRDLOG ONAIR TEST 7012000 CW") != std::string::npos && [spotLine.stringValue containsString:@"HRDLog.net On Air: 7012"] &&
              sentLog().find("HRDLOG ONAIR") != std::string::npos && sentLog().find("Code=") == std::string::npos,
          "On Air: the frequency in Hz and the mode sent, never the upload code in the log (%s)", spotLine.stringValue.UTF8String);
    setBox(spotHrdlog, false);
    [findButton(panelView(qwLog), @"Close") performClick:nil];  // in the console (it is open): its frame closed
}

#pragma mark - Off and on again, the hunt, offline, Only DX

// The Spots panel and the Map in step (Services/Hunt): one hunt, its ticks in both; one band, the panel's strip and the Map's band
// filter; a spot chosen in one chosen in the other. The panel opened from the Panels menu and closed from it again, so that the feeds
// are no longer wanted for it.
static void huntInStep(NSTableView *mapList, const std::function<void()> &allSpots, const std::function<std::string()> &listedCalls) {
    openPanel(@"spots");
    pump(0.3);
    NSWindow *spw = windowTitled(@"Spots");
    NSTableView *spt = spw ? findTable(spw.contentView) : nil;
    auto rows = [](NSTableView *t) { return t ? [t.dataSource numberOfRowsInTableView:t] : 0; };
    auto rowOf = [&](NSTableView *t, NSString *column, NSString *call) -> NSInteger {
        for (NSInteger r = 0; r < rows(t); ++r)
            if ([cell(t, r, column) isEqualToString:call]) return r;
        return -1;
    };
    waitUntil([&] { return rowOf(spt, @"1", @"1A0KM") >= 0 && rowOf(spt, @"1", @"K9ABC") >= 0; });
    const bool both = spt && rowOf(spt, @"1", @"1A0KM") >= 0 && rowOf(spt, @"1", @"K9ABC") >= 0;
    if (!NEED(both, "the Spots panel lists the feeds' 1A0KM and K9ABC")) return;
    // The ticks: POTA ticked in the panel is ticked on the Map, which lists POTA's activator; unticked there, unticked in the panel.
    NSButton *panelPota = (NSButton *)viewWithIdentifier(spw.contentView, @"spots.hunt.pota"),
             *mapPota = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.hunt.pota");
    setBox(panelPota, true);
    const bool mapTicked = mapPota.state == NSControlStateValueOn;
    const std::string mapCalls = listedCalls();
    setBox(mapPota, false);
    pump(0.2);
    const bool panelUnticked = panelPota.state == NSControlStateValueOff;
    // The band: 40m from the panel's strip is the Map's band filter; All there is every band on the Map.
    NSSegmentedControl *strip = (NSSegmentedControl *)viewWithIdentifier(spw.contentView, @"spots.bands");
    NSPopUpButton *bandMenu = findPopupWith(mapw.contentView, @"All bands");
    NSInteger forty = -1;
    for (NSInteger i = 0; i < strip.segmentCount; ++i)
        if ([[strip labelForSegment:i] hasPrefix:@"40m "]) forty = i;
    strip.selectedSegment = forty;
    [strip sendAction:strip.action to:strip.target];
    listedCalls();
    const bool mapForty = forty > 0 && [bandMenu.titleOfSelectedItem isEqualToString:@"40m"];
    strip.selectedSegment = 0;
    [strip sendAction:strip.action to:strip.target];
    listedCalls();
    const bool mapAll = bandMenu.indexOfSelectedItem == 0;
    // Chosen in the panel: chosen and shown on the Map. Chosen in the Map's list: chosen in the panel.
    [spt selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)rowOf(spt, @"1", @"1A0KM")] byExtendingSelection:NO];
    pump(0.3);
    NSString *mapChosen = ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.contact.title")).stringValue ?: @"";
    NSInteger k9 = rowOf(mapList, @"call", @"K9ABC");
    if (k9 >= 0) {
        [mapList selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)k9] byExtendingSelection:NO];
        [mapList.delegate tableViewSelectionDidChange:[NSNotification notificationWithName:NSTableViewSelectionDidChangeNotification
                                                                                     object:mapList]];
        pump(0.3);
    }
    NSString *panelChosen = spt.selectedRow >= 0 ? cell(spt, spt.selectedRow, @"1") : @"";
    CHECK(mapTicked && mapCalls == "K9ABC" && panelUnticked && mapForty && mapAll && [mapChosen hasPrefix:@"1A0KM"] && k9 >= 0 &&
              [panelChosen isEqualToString:@"K9ABC"],
          "the Spots panel and the Map in step: POTA ticked in the panel, ticked on the Map (%d, listing %s), unticked there, unticked in "
          "the panel (%d); 40m from the strip the Map's band (%d), All every band (%d); 1A0KM chosen in the panel, chosen on the Map (%s); "
          "K9ABC chosen on the Map, chosen in the panel (%s)",
          mapTicked, mapCalls.c_str(), panelUnticked, mapForty, mapAll, mapChosen.UTF8String, panelChosen.UTF8String);
    NSMenuItem *hide = nil;
    std::function<void(NSMenu *)> seek = [&](NSMenu *m) {
        for (NSMenuItem *mi in m.itemArray) {
            if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.panels.spots"]) hide = mi;
            if (mi.submenu) seek(mi.submenu);
        }
    };
    seek(NSApp.mainMenu);
    if (hide && panelShown(spw)) [hide.menu performActionForItemAtIndex:[hide.menu indexOfItem:hide]];
    pump(0.2);
    allSpots();
}

void spotsAgain() {
    // Off and on again: PSKReporter isn't asked again within five minutes; the cluster closes and reconnects.
    setBox(mapBox(@"show", @"spots"), false);
    waitUntil(^bool { return clientClosed; });  // clientClosed: set by the cluster's handler
    CHECK(clientClosed, "hiding the layer closes the cluster connection");
    feedsClockAt(81);
    setBox(mapBox(@"show", @"spots"), true);
    pump(0.5);
    req = requests();
    CHECK(count(req, "PSKREPORTER ") == 1 && count(req, "SPOTHOLE ") == 1,
          "shown again: PSKReporter not asked again within five minutes, nor Spothole within two");

    // On the Air's hunt: the spots by what you are looking for and what they mean for the log. Each workflow is as it was left when
    // you come back to it.
    {
        NSSegmentedControl *wf = (NSSegmentedControl *)mapControl(@"map.workflow");
        NSTableView *views = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.views");
        NSTableView *rowsTable = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.list.table");
        NSSegmentedControl *listKind = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.list.kind");
        auto toWorkflow = [&](NSInteger w) {
            wf.selectedSegment = w;
            [wf sendAction:wf.action to:wf.target];
            pump(0.3);
        };
        auto isOn = [&](NSString *kind, NSString *layer) { return mapBox(kind, layer).state == NSControlStateValueOn; };
        auto rowsNow = [&]() { return [rowsTable.dataSource numberOfRowsInTableView:rowsTable]; };
        auto listedCalls = [&]() {  // the spots' list, its calls in order
            pump(0.3);
            queuedAfter(0.25);  // the list follows a sixth of a second later
            std::string calls;
            for (NSInteger k = 0; k < rowsNow(); ++k)
                calls += std::string(calls.empty() ? "" : " ") + cell(rowsTable, k, @"call").UTF8String;
            return calls;
        };
        auto huntBox = [&](NSString *tick) {
            return (NSButton *)viewWithIdentifier(mapw.contentView, [@"map.hunt." stringByAppendingString:tick]);
        };
        NSSegmentedControl *neededBar = (NSSegmentedControl *)viewWithIdentifier(mapw.contentView, @"map.hunt.needed");
        auto needed = [&](NSInteger i) {
            neededBar.selectedSegment = i;
            [neededBar sendAction:neededBar.action to:neededBar.target];
            listedCalls();
        };
        NSPopUpButton *bandMenu = findPopupWith(mapw.contentView, @"All bands");
        auto chooseBand = [&](NSString *band) {  // the Map's band filter, the hunt's band too
            if (band.length && ![bandMenu itemWithTitle:band]) [bandMenu addItemWithTitle:band];
            if (band.length) [bandMenu selectItemWithTitle:band];
            else [bandMenu selectItemAtIndex:0];
            [bandMenu sendAction:bandMenu.action to:bandMenu.target];
            listedCalls();
        };
        auto allSpots = [&]() {  // nothing ticked, every band: every spot
            for (NSString *t in @[ @"dx", @"pota", @"wwff", @"grids", @"p2p", @"watch" ])
                if (huntBox(t).state == NSControlStateValueOn) setBox(huntBox(t), false);
            needed(0);
            chooseBand(@"");
        };
        auto newBand = [&]() {  // Needed only, every band: 1A0KM (40m, new for the SMOM) among the stations you need
            allSpots();
            needed(2);
        };
        auto rowOfCall = [&](NSString *call) -> NSInteger {  // its row in the list, -1 none
            for (NSInteger k = 0; k < rowsNow(); ++k)
                if ([cell(rowsTable, k, @"call") isEqualToString:call]) return k;
            return (NSInteger)-1;
        };
        auto chooseRow = [&](NSInteger row) {  // chosen in the list, as a click does
            if (row < 0) return;
            [rowsTable selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)row] byExtendingSelection:NO];
            [rowsTable.delegate tableViewSelectionDidChange:[NSNotification notificationWithName:NSTableViewSelectionDidChangeNotification
                                                                                            object:rowsTable]];
        };
        listKind.selectedSegment = 3;  // the spots' list
        [listKind sendAction:listKind.action to:listKind.target];
        {  // On the Air's hunt (Services/Hunt, the Spots panel's): POTA ticked keeps POTA's activators, kept in the settings and not one of
           // the filters Clear counts; Needed only keeps the stations you need.
            setBox(huntBox(@"pota"), true);
            const std::string pota = listedCalls();
            const bool potaKept = iniValue("huntTicks") == "POTA";
            NSString *clearTitle = ((NSButton *)viewWithIdentifier(mapw.contentView, @"map.filter.clear")).title;
            setBox(huntBox(@"pota"), false);
            const NSInteger all = (listedCalls(), rowsNow());
            needed(2);
            const std::string need = listedCalls();
            const NSInteger needRows = rowsNow();
            needed(0);
            CHECK(pota == "K9ABC" && potaKept && ![clearTitle containsString:@"("] && need.find("1A0KM") != std::string::npos &&
                      needRows < all && rowsNow() == all && iniValue("huntNeeded") == "all",
                  "On the Air's hunt: POTA ticked lists %s (kept: %d; %s), Needed only %s (%ld of %ld)", pota.c_str(), potaKept,
                  clearTitle.UTF8String, need.c_str(), (long)needRows, (long)all);
        }
        {  // On the Air's filters: how new and from which source; the status bar says when the feeds last brought spots.
            NSPopUpButton *age = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.filter.age");
            NSPopUpButton *source = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.filter.source");
            NSString *scopeNow = ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.scope")).stringValue;
            // All, Spothole, DX cluster, PSKReporter, ClubsOTA, WSJT-X
            bool shownInLive = !age.hidden && !source.hidden && source.numberOfItems == 6;
            [source selectItemAtIndex:1];  // Spothole only
            [source sendAction:source.action to:source.target];
            pump(0.2);
            NSInteger onlySpothole = [rowsTable.dataSource numberOfRowsInTableView:rowsTable];
            [source selectItemAtIndex:0];
            [source sendAction:source.action to:source.target];
            pump(0.2);
            NSInteger all = [rowsTable.dataSource numberOfRowsInTableView:rowsTable];
            CHECK(shownInLive && [scopeNow containsString:@"updated"] && onlySpothole <= all && source.indexOfSelectedItem == 0 &&
                      [age.titleOfSelectedItem isEqualToString:@"Last 30 minutes"],
                  "On the Air's toolbar: %s; age and source menus (%ld of %ld rows from Spothole)", scopeNow.UTF8String,
                  (long)onlySpothole, (long)all);
            // The feeds' state before the line: a symbol for it (an attachment), named for VoiceOver, not a dot told by its colour alone.
            NSTextField *scopeField = (NSTextField *)viewWithIdentifier(mapw.contentView, @"map.scope");
            NSAttributedString *line = scopeField.attributedStringValue;
            NSTextAttachment *mark = line.length ? [line attribute:NSAttachmentAttributeName atIndex:0 effectiveRange:nil] : nil;
            NSString *said = mark.image.accessibilityDescription ?: @"";
            CHECK(mark.image && [scopeField.accessibilityLabel isEqualToString:said] && ![line.string containsString:@"\u25CF"] &&
                      ([said isEqualToString:@"Spot sources: up to date"] || [said isEqualToString:@"Spot sources: late or not answering"]),
                  "On the Air's line: the feeds' state a symbol before it, named for VoiceOver (%s)", said.UTF8String);
        }
        NSString *cardName = viewWithIdentifier(mapw.contentView, @"map.section.views").accessibilityLabel ?: @"";
        CHECK(wf.selectedSegment == 1 && [views.dataSource numberOfRowsInTableView:views] == 0 && [cardName hasPrefix:@"Hunt"] &&
                  huntBox(@"dx") && huntBox(@"watch") && huntBox(@"p2p") && !huntBox(@"p2p").enabled && neededBar.segmentCount == 3,
              "On the Air's sidebar: the Hunt card (%s), its ticks (Park-to-Park only in an activation) and Needed; no Quick Views of its "
              "own until one is saved (%ld)",
              cardName.UTF8String, (long)[views.dataSource numberOfRowsInTableView:views]);
        newBand();
        const NSInteger km = rowOfCall(@"1A0KM");
        CHECK(km >= 0 && [cell(rowsTable, km, @"need") isEqualToString:@"New on 40m"],
              "Needed only: 1A0KM on the map and in the list, new on 40m (%s; row %ld of %ld)",
              km >= 0 ? cell(rowsTable, km, @"need").UTF8String : "", (long)km, (long)rowsNow());
        {  // What a spot means is the whole log's, whatever the filters keep (part 2 Q14): with 40m alone, the SMOM's QSO on 20m out
           // of the map, 1A0KM is still new on 40m, not a new DXCC
            chooseBand(@"40m");
            const NSInteger on40 = rowOfCall(@"1A0KM");
            NSString *need = on40 >= 0 ? cell(rowsTable, on40, @"need") : @"";
            chooseBand(@"");
            CHECK([need isEqualToString:@"New on 40m"], "the band filter on 40m: 1A0KM still new on 40m, from the whole log (%s)",
                  need.UTF8String);
        }
        // The selected panel's facts for the spot, and the row's own menu.
        chooseRow(km);
        NSMutableArray *factLabels = [NSMutableArray array];
        collect(viewWithIdentifier(mapw.contentView, @"map.chosen.facts"), NSTextField.class, factLabels);
        NSMutableArray *factTexts = [NSMutableArray array];
        for (NSTextField *f in factLabels) [factTexts addObject:f.stringValue];
        NSString *facts = [factTexts componentsJoinedByString:@"|"];
        CHECK([facts containsString:@"Frequency|7.010 MHz (40m)"] && [facts containsString:@"Spotter|IK0XYZ"] &&
                  [facts containsString:@"Grid|Unavailable"] && [facts containsString:@"Name|not in your log"],
              "the spot's facts: %s", facts.UTF8String);
        // With QRZ.com as New QSO's Look up, the name of a call not in the log is asked of it, once.
        {
            NSWindow *qwName = qsoWindow();
            NSStackView *lr = qwName ? lookupRow(qwName) : nil;
            NSPopUpButton *lookupPop = lr ? (NSPopUpButton *)lr.arrangedSubviews[1] : nil;
            [lookupPop selectItemWithTag:2];
            [lookupPop sendAction:lookupPop.action to:lookupPop.target];
            auto nameFact = [&]() -> std::string {
                NSMutableArray *labels = [NSMutableArray array];
                collect(viewWithIdentifier(mapw.contentView, @"map.chosen.facts"), NSTextField.class, labels);
                for (NSUInteger i = 0; i + 1 < labels.count; ++i)
                    if ([((NSTextField *)labels[i]).stringValue isEqualToString:@"Name"])
                        return ((NSTextField *)labels[i + 1]).stringValue.UTF8String;
                return "(none)";
            };
            [rowsTable.delegate tableViewSelectionDidChange:[NSNotification notificationWithName:NSTableViewSelectionDidChangeNotification
                                                                                            object:rowsTable]];
            std::string first = nameFact();
            waitUntil([&] { return nameFact().find("asking") == std::string::npos; });
            CHECK(lookupPop && (first == "asking QRZ.com…" || first == "not in your log or QRZ.com") &&
                      nameFact() == "not in your log or QRZ.com",
                  "a spot's name from QRZ.com: '%s', then '%s'", first.c_str(), nameFact().c_str());
            [lookupPop selectItemWithTitle:@"Country data"];
            [lookupPop sendAction:lookupPop.action to:lookupPop.target];
        }
        NSMenu *rowMenu = rowsTable.menu;
        [rowMenu.delegate menuNeedsUpdate:rowMenu];
        NSMutableArray *menuTitles = [NSMutableArray array];
        for (NSMenuItem *i in rowMenu.itemArray) [menuTitles addObject:i.title];
        CHECK([[menuTitles componentsJoinedByString:@","] isEqualToString:@"New QSO,Center,Zoom to It,Watch 1A0KM"], "a spot's own menu: %s",
              [menuTitles componentsJoinedByString:@","].UTF8String);
        // Watch: the station on your watch list; a star in the list, first among the spots, the hunt's Watch List, and under the bell,
        // whose menu chooses it.
        NSButton *watch = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.watch");
        NSButton *bell = (NSButton *)mapControl(@"map.bell");
        CHECK(watch && !watch.hidden && [watch.title isEqualToString:@"Watch"] && bell && bell.title.length == 0, "Watch shown for the spot (%s)",
              watch.title.UTF8String);
        [watch performClick:nil];
        pump(0.2);
        const NSInteger kw = rowOfCall(@"1A0KM");
        NSString *watchedNeed = kw >= 0 ? cell(rowsTable, kw, @"need") : @"";
        CHECK([watch.title isEqualToString:@"Watching"] && [bell.title isEqualToString:@"1"] && kw >= 0 &&
                  [cell(rowsTable, kw, @"watch") isEqualToString:@"\u2605"] && [watchedNeed hasPrefix:@"Watched + New on 40m"] &&
                  labelContaining(viewWithIdentifier(mapw.contentView, @"map.selected"), @"On your watch list (1A0KM)"),
              "watched: %s, bell %s, %s", watch.title.UTF8String, bell.title.UTF8String, watchedNeed.UTF8String);
        NSMenu *bellMenu = bell.menu;  // also its right-click menu
        [bellMenu.delegate menuNeedsUpdate:bellMenu];
        NSInteger bellSpot = -1;
        for (NSInteger k = 0; k < bellMenu.numberOfItems; ++k)
            if ([[bellMenu itemAtIndex:k].title hasPrefix:@"1A0KM  7.010"]) bellSpot = k;
        CHECK(bellMenu.numberOfItems > 2 && [[bellMenu itemAtIndex:0].title isEqualToString:@"1 watched station spotted"] && bellSpot == 1 &&
                  [[bellMenu itemAtIndex:bellMenu.numberOfItems - 1].title isEqualToString:@"Edit Watch List…"],
              "the bell's menu: %s, %s", [bellMenu itemAtIndex:0].title.UTF8String,
              bellMenu.numberOfItems > 1 ? [bellMenu itemAtIndex:1].title.UTF8String : "");
        allSpots();  // every spot: the watched one first, best opportunity
        const std::string firstCall = rowsNow() ? cell(rowsTable, 0, @"call").UTF8String : "";
        setBox(huntBox(@"watch"), true);
        const std::string watchedOnly = listedCalls();
        setBox(huntBox(@"watch"), false);
        listedCalls();
        CHECK(firstCall == "1A0KM" && watchedOnly == "1A0KM", "the watched station first among all the spots (%s); the hunt's Watch List "
              "alone lists it (%s)", firstCall.c_str(), watchedOnly.c_str());
        [rowsTable deselectAll:nil];
        if (bellSpot >= 0) [bellMenu performActionForItemAtIndex:bellSpot];
        pump(0.2);
        CHECK(rowsTable.selectedRow == 0 && [cell(rowsTable, 0, @"call") isEqualToString:@"1A0KM"] && [watch.title isEqualToString:@"Watching"],
              "the bell's 1A0KM chooses its spot (row %ld)", (long)rowsTable.selectedRow);
        // The editor: the list as tokens; emptied, nothing is watched.
        [(NSButton *)viewWithIdentifier(mapw.contentView, @"map.watch.edit") performClick:nil];
        pump(0.2);
        NSTokenField *tokens = nil;
        for (NSWindow *w in NSApp.windows)
            if (!tokens) tokens = (NSTokenField *)viewWithIdentifier(w.contentView, @"map.watch.tokens");
        CHECK(tokens && [[(NSArray *)tokens.objectValue componentsJoinedByString:@","] isEqualToString:@"1A0KM"], "the watch list's editor: %s",
              [[(NSArray *)tokens.objectValue componentsJoinedByString:@","] UTF8String]);
        tokens.objectValue = @[];
        [tokens sendAction:tokens.action to:tokens.target];
        pump(0.2);
        setBox(huntBox(@"watch"), true);
        const std::string nobody = listedCalls();
        setBox(huntBox(@"watch"), false);
        listedCalls();
        CHECK([watch.title isEqualToString:@"Watch"] && bell.title.length == 0 && nobody.empty(),
              "emptied: nothing watched (%s, bell %s; the Watch List hunts %s)", watch.title.UTF8String, bell.title.UTF8String,
              nobody.empty() ? "nobody" : nobody.c_str());
        for (NSWindow *w in [NSApp.windows copy])
            if (viewWithIdentifier(w.contentView, @"map.watch.tokens")) [w orderOut:nil];
        newBand();  // 1A0KM again, for the picture
        chooseRow(rowOfCall(@"1A0KM"));
        {  // The path from your station to the chosen spot: dashed in the accent colour, its distance and bearing in a tag
           // at its middle (EN52WA to the SMOM's centre, over the Atlantic); none with nothing chosen.
            [findButton(mapw.contentView, @"World") performClick:nil];
            double la1 = 42.0 * M_PI / 180, lo1 = -89.0 * M_PI / 180, la2 = 41.9 * M_PI / 180, lo2 = 12.4 * M_PI / 180;
            double x = std::cos(la1) * std::cos(lo1) + std::cos(la2) * std::cos(lo2),
                   y = std::cos(la1) * std::sin(lo1) + std::cos(la2) * std::sin(lo2), z = std::sin(la1) + std::sin(la2);
            NSPoint mid = pointFor(std::atan2(y, x) * 180 / M_PI, std::atan2(z, std::hypot(x, y)) * 180 / M_PI);
            NSColor *accent = [NSColor.controlAccentColor colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
            (void)accent;
            auto tagNear = [&]() {  // the tag's blue (the accent, as the view draws it) round the middle, in many places
                NSBitmapImageRep *rep = mapImage();
                int blue = 0;
                for (int dx = -60; dx <= 60; dx += 3)
                    for (int dy = -6; dy <= 6; dy += 3) {
                        NSColor *c = colourAt(rep, NSMakePoint(mid.x + dx, mid.y + dy));
                        blue += c && c.blueComponent > 0.85 && c.blueComponent - c.redComponent > 0.5;
                    }
                return blue >= 12;
            };
            bool withPath = tagNear();
            [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, pointFor(-140, -50), 1)];  // the empty Pacific
            [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, pointFor(-140, -50), 1)];
            bool without = tagNear();
            CHECK(withPath && !without, "the chosen spot's path from your station, its distance in a tag at the middle (%d, then %d)", withPath,
                  without);
            chooseRow(rowOfCall(@"1A0KM"));
        }
        snapshot(mapw, "map-live");
        {  // The reasons' arrows: Needed on 40m shows the entity in the list's DXCC (the spot stays chosen); Details says who
           // heard it and the entity.
            NSButton *firstWhy = nil;  // the DXCC reason (the watch list's comes first for a watched station)
            for (int k = 0; k < 6 && !firstWhy; ++k)
                if (NSButton *b = (NSButton *)viewWithIdentifier(mapw.contentView, [NSString stringWithFormat:@"map.why.%d", k]))
                    if ([b.toolTip containsString:@"DXCC"]) firstWhy = b;
            NSString *tip = firstWhy.toolTip ?: @"";
            [firstWhy performClick:nil];
            pump(0.2);
            NSInteger dxRow = rowsTable.selectedRow;
            NSString *entityRow = dxRow >= 0 ? cell(rowsTable, dxRow, @"entity") : @"";
            NSString *stillChosen = ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.contact.title")).stringValue;
            NSString *details = ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.details")).stringValue;
            CHECK(firstWhy && [tip containsString:@"DXCC"] && listKind.selectedSegment == 6 &&
                      [entityRow isEqualToString:@"Sov Mil Order of Malta"] && [stillChosen hasPrefix:@"1A0KM"] &&
                      shown(@"map.details.section") && [details containsString:@"Heard by"] && [details containsString:@"IK0XYZ"] &&
                      [details containsString:@"DXCC 246"],
                  "the reason's arrow: the DXCC list at %s, %s still chosen; details: %s", entityRow.UTF8String, stillChosen.UTF8String,
                  [details stringByReplacingOccurrencesOfString:@"\n" withString:@" | "].UTF8String);
            listKind.selectedSegment = 3;
            [listKind sendAction:listKind.action to:listKind.target];
        }
        {  // The legend, top right: a click on "new band or mode" hides 1A0KM (new on 40m) from the map and the list, and
           // another shows it again.
            allSpots();
            NSRect legend = ((NSValue *)[mapView valueForKey:@"legendFrame"]).rectValue;
            auto listed = [&]() {
                for (NSInteger k = 0; k < [rowsTable.dataSource numberOfRowsInTableView:rowsTable]; ++k)
                    if ([cell(rowsTable, k, @"call") isEqualToString:@"1A0KM"]) return true;
                return false;
            };
            bool before = listed(), hid = false;
            NSInteger rowsBefore = [rowsTable.dataSource numberOfRowsInTableView:rowsTable];
            for (CGFloat y = NSMaxY(legend) - 13; y > NSMinY(legend); y -= 16) {  // each row clicked off, looked at, and on again
                NSPoint at = [mapView convertPoint:NSMakePoint(NSMidX(legend), y) toView:nil];
                NSInteger was = [rowsTable.dataSource numberOfRowsInTableView:rowsTable];
                [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, at, 1)];
                [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, at, 1)];
                pump(0.3);
                queuedAfter(0.25);  // the list follows a sixth of a second later
                if (!listed()) hid = [rowsTable.dataSource numberOfRowsInTableView:rowsTable] == was - 1;
                [mapView mouseDown:mouse(NSEventTypeLeftMouseDown, at, 1)];
                [mapView mouseUp:mouse(NSEventTypeLeftMouseUp, at, 1)];
                pump(0.3);
                queuedAfter(0.25);
            }
            NSRect inView = legend;
            CHECK(before && hid && listed() && [rowsTable.dataSource numberOfRowsInTableView:rowsTable] == rowsBefore &&
                      NSMaxX(inView) > NSMaxX(mapView.bounds) - 20 && NSMaxY(inView) > NSMaxY(mapView.bounds) - 20,
                  "the legend at the top right; its new-band entry hides 1A0KM, and shows it again (%d %d %d; %s in %s; %ld rows, was %ld)",
                  before, hid, listed(), NSStringFromRect(inView).UTF8String, NSStringFromRect(mapView.bounds).UTF8String,
                  (long)[rowsTable.dataSource numberOfRowsInTableView:rowsTable], (long)rowsBefore);
            // Its entries as VoiceOver actions: Hide IOTA, then Show IOTA puts it back.
            auto legendAction = [&](NSString *name) -> NSAccessibilityCustomAction * {
                for (NSAccessibilityCustomAction *a in mapView.accessibilityCustomActions)
                    if ([a.name isEqualToString:name]) return a;
                return nil;
            };
            NSArray *actions = mapView.accessibilityCustomActions;
            bool hideNewDxcc = legendAction(@"Hide in the legend: new DXCC") != nil, showIota = false;
            // IOTA's action, whichever is on offer (the rows clicked above may have left it hidden), then back.
            bool hidden = legendAction(@"Show in the legend: IOTA") != nil;
            NSString *first = hidden ? @"Show in the legend: IOTA" : @"Hide in the legend: IOTA",
                     *second = hidden ? @"Hide in the legend: IOTA" : @"Show in the legend: IOTA";
            if (NSAccessibilityCustomAction *a = legendAction(first)) {
                a.handler();
                pump(0.2);
                [mapView display];
                if (NSAccessibilityCustomAction *b = legendAction(second)) {
                    showIota = true;
                    b.handler();
                    pump(0.2);
                    [mapView display];
                }
            }
            CHECK(actions.count >= 4 && hideNewDxcc && showIota, "the legend's entries are VoiceOver actions too (%lu)",
                  (unsigned long)actions.count);
        }
        {  // The keyboard: ⌥⌘] the next row (chosen on the map), ] with the map focused the same; ⌘D watch it and again stop;
           // ⌘F the search.
            allSpots();
            [rowsTable deselectAll:nil];
            auto key = [&](NSString *k, NSEventModifierFlags mods) {
                return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:mods timestamp:0
                                    windowNumber:mapw.windowNumber context:nil characters:k charactersIgnoringModifiers:k isARepeat:NO keyCode:0];
            };
            bool took = [mapw performKeyEquivalent:key(@"]", NSEventModifierFlagOption | NSEventModifierFlagCommand)];
            pump(0.2);
            NSInteger first = rowsTable.selectedRow;
            NSString *firstCall = first >= 0 ? cell(rowsTable, first, @"call") : @"";
            NSString *chosenTitle = ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.contact.title")).stringValue;
            [mapw makeFirstResponder:mapView];
            [mapView keyDown:key(@"]", 0)];
            pump(0.2);
            NSInteger second = rowsTable.selectedRow;
            NSButton *watchNow = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.watch");
            [mapw performKeyEquivalent:key(@"d", NSEventModifierFlagCommand)];
            pump(0.2);
            NSString *watching = watchNow.title;
            [mapw performKeyEquivalent:key(@"d", NSEventModifierFlagCommand)];
            pump(0.2);
            [mapw performKeyEquivalent:key(@"f", NSEventModifierFlagCommand)];
            pump(0.4);  // the toolbar's search item opens first when it was a button (NSSearchToolbarItem's beginSearchInteraction)
            NSResponder *focus = mapw.firstResponder;
            bool findFocused = [focus isKindOfClass:NSTextView.class] && [((NSTextView *)focus).delegate isKindOfClass:NSSearchField.class];
            CHECK(took && first == 0 && [chosenTitle hasPrefix:firstCall] && second == 1 && [watching isEqualToString:@"Watching"] &&
                      [watchNow.title isEqualToString:@"Watch"] && findFocused,
                  "the keyboard: ⌥⌘] chose %s (%s), ] the next (%ld); ⌘D %s and back; ⌘F the search (%d)", firstCall.UTF8String,
                  chosenTitle.UTF8String, (long)second, watching.UTF8String, findFocused);
            [mapw makeFirstResponder:mapView];
        }
        // Every spot again: Sort by nearest puts K9TST (90 km) first; Recent spots: the newest, a link to each.
        allSpots();
        NSPopUpButton *sortMenu = (NSPopUpButton *)viewWithIdentifier(mapw.contentView, @"map.list.sort");
        bool bestFirst = [sortMenu.titleOfSelectedItem isEqualToString:@"Sort: Best opportunity"];
        [sortMenu selectItemWithTitle:@"Sort: Nearest"];
        [sortMenu sendAction:sortMenu.action to:sortMenu.target];
        std::string order;
        bool nearestFirst = true;
        double was = -1;
        for (NSInteger k = 0; k < [rowsTable.dataSource numberOfRowsInTableView:rowsTable]; ++k) {
            double km = [[cell(rowsTable, k, @"distance") stringByReplacingOccurrencesOfString:@"," withString:@""]
                            stringByReplacingOccurrencesOfString:@"\u2248 " withString:@""].doubleValue;
            nearestFirst &= km >= was;
            was = km;
            order += std::string(cell(rowsTable, k, @"call").UTF8String) + "/" + cell(rowsTable, k, @"distance").UTF8String + " ";
        }
        CHECK(bestFirst && nearestFirst && [rowsTable.dataSource numberOfRowsInTableView:rowsTable] > 1, "Sort: Nearest (%s)", order.c_str());
        [sortMenu selectItemWithTitle:@"Sort: Best opportunity"];
        [sortMenu sendAction:sortMenu.action to:sortMenu.target];
        NSButton *newest = (NSButton *)viewWithIdentifier(mapw.contentView, @"map.recent.0");
        [newest performClick:nil];
        std::string chosenNow = ((NSString *)[mapView performSelector:@selector(infoText)] ?: @"").UTF8String;
        CHECK(newest && !viewWithIdentifier(mapw.contentView, @"map.recent.section").hidden &&
                  chosenNow.find(newest.attributedTitle.string.UTF8String) == 0,
              "Recent spots: the newest (%s) chooses its spot (%s)", newest.attributedTitle.string.UTF8String, chosenNow.c_str());
        setBox(mapBox(@"labels", @"spots"), false);
        toWorkflow(0);
        CHECK(wf.selectedSegment == 0 && !shown(@"map.group.spots") && [views.dataSource numberOfRowsInTableView:views] == 11,
              "History: its own Quick Views, no Spots section");
        toWorkflow(1);
        CHECK(!isOn(@"labels", @"spots") && shown(@"map.hunt") && listKind.selectedSegment == 3 && shown(@"map.group.spots") &&
                  rowsNow() > 1,
              "On the Air again as it was left: spot labels off, the hunt shown, the spots' list (%ld)", (long)rowsNow());
        {  // The hunt for what DX Chase and POTA were: Needed only (the entities and bands you need) and POTA ticked with Needed first
           // (those at parks you haven't hunted first); two workflows, and On the Air as it was after them.
            needed(2);
            const std::string need = listedCalls();
            needed(1);
            setBox(huntBox(@"pota"), true);
            const std::string pota = listedCalls();
            allSpots();
            CHECK(wf.segmentCount == 2 && [[wf labelForSegment:1] isEqualToString:@"On the Air"] &&
                      need.find("1A0KM") != std::string::npos && pota == "K9ABC" && rowsNow() > 1 && isOn(@"show", @"countries"),
                  "two workflows, History and On the Air; Needed only lists %s, POTA %s; every spot again", need.c_str(), pota.c_str());
        }
        huntInStep(rowsTable, allSpots, listedCalls);
        setBox(mapBox(@"labels", @"spots"), true);
        allSpots();
    }

    // Offline: the Map goes to Log History (bv-20). On the Air chosen again meanwhile stays, its feeds stopped and saying why.
    setBox(mapBox(@"show", @"spots"), false);
    feedsClockAt(110);
    run("Offline Mode");
    {
        NSSegmentedControl *wf = (NSSegmentedControl *)mapControl(@"map.workflow");
        const long taken = (long)wf.selectedSegment;
        wf.selectedSegment = 1;
        [wf sendAction:wf.action to:wf.target];
        pump(0.3);
        CHECK(taken == 0 && wf.selectedSegment == 1 && iniValue("mapWorkflow") == "1",
              "offline: the Map goes to Log History (%ld), and On the Air can be chosen again (%ld)", taken, (long)wf.selectedSegment);
    }
    setBox(mapBox(@"show", @"spots"), true);
    [(NSButton *)viewWithIdentifier(mapw.contentView, @"map.spots.open") performClick:nil];
    pump(0.2);
    spotStatus = (NSTextField *)popoverView(@"map.spots.status");
    waitUntil([&] { return [spotStatus.stringValue containsString:@"Offline mode is on"]; });
    CHECK([spotStatus.stringValue containsString:@"Offline mode is on"] && count(requests(), "SPOTHOLE ") == 1,
          "offline: no feed runs (%s)", spotStatus.stringValue.UTF8String);
    NSString *offScope = ((NSTextField *)viewWithIdentifier(mapw.contentView, @"map.scope")).stringValue;
    CHECK([offScope containsString:@"Offline Mode: nothing is fetched"], "offline: the toolbar says so (%s)", offScope.UTF8String);
    for (NSWindow *w in [NSApp.windows copy])
        if (viewWithIdentifier(w.contentView, @"map.spots")) [w orderOut:nil];
    {  // Only DX leaves out the stations in your own DXCC entity, the one your grid is in, with a tag saying so; off On the Air at
       // first (a hunter's look has it on), and unticked in Sources and Filters they are back. The country file here is the first
       // 60 lines of AD1C's, without the United States, so home goes to Rome (JN61) for this: the Order of Malta is the only entity
       // there, its land is Italy's, and 1A0KM is yours. Still offline: the spots stay as they were, and no feed runs while
       // Settings is open.
        NSSegmentedControl *wf = (NSSegmentedControl *)mapControl(@"map.workflow");
        NSTableView *rowsTable = (NSTableView *)viewWithIdentifier(mapw.contentView, @"map.list.table");
        auto toWorkflow = [&](NSInteger w) {
            wf.selectedSegment = w;
            [wf sendAction:wf.action to:wf.target];
            pump(0.3);
        };
        auto listedCalls = [&]() {
            pump(0.3);
            std::string calls;
            for (NSInteger k = 0; k < [rowsTable.dataSource numberOfRowsInTableView:rowsTable]; ++k)
                calls += std::string(calls.empty() ? "" : " ") + cell(rowsTable, k, @"call").UTF8String;
            return calls;
        };
        auto dxTag = [&]() -> NSButton * {
            for (NSView *v in viewWithIdentifier(mapw.contentView, @"map.chips").subviews)
                if ([v isKindOfClass:NSButton.class] && [((NSButton *)v).title hasPrefix:@"Only DX"]) return (NSButton *)v;
            return nil;
        };
        auto setHome = [&](NSString *grid) -> NSString * {  // Your Station's grid saved; the one it had
            run("Settings...");
            NSWindow *sw = settingsWindow();
            openSettingsGroup(sw, @"settings.station");
            NSTextField *field = sw ? (NSTextField *)viewWithIdentifier(sw.contentView, @"settings.station.grid") : nil;
            NSString *was = field.stringValue ?: @"";
            field.stringValue = grid;
            [field sendAction:field.action to:field.target];  // kept as typed, as leaving the field does
            closeSettings();
            return was;
        };
        NSString *home = setHome(@"JN61");  // "" here: home is the log's MY_GRIDSQUARE
        toWorkflow(0);
        toWorkflow(1);  // the Map again, from Rome
        std::string before = listedCalls();
        bool tagless = dxTag() == nil;
        [(NSButton *)viewWithIdentifier(mapw.contentView, @"map.spots.open") performClick:nil];
        pump(0.2);
        NSButton *dxBox = (NSButton *)popoverView(@"map.spots.dxonly");
        std::string boxTitle = dxBox.title.UTF8String ?: "";
        bool offAtFirst = dxBox.state == NSControlStateValueOff && dxBox.enabled;
        [dxBox performClick:nil];
        std::string dxOnly = listedCalls();
        bool tagged = dxTag() != nil;
        [dxBox performClick:nil];  // off again: On the Air as it was
        std::string everyone = listedCalls();
        bool untagged = dxTag() == nil;
        for (NSWindow *w in [NSApp.windows copy])
            if (viewWithIdentifier(w.contentView, @"map.spots")) [w orderOut:nil];
        setHome(home);
        CHECK(offAtFirst && tagless && tagged && boxTitle == "Only DX: not Sov Mil Order of Malta" && untagged &&
                  before.find("1A0KM") != std::string::npos && dxOnly.find("1A0KM") == std::string::npos &&
                  dxOnly.find("JA1XYZ") != std::string::npos && everyone == before,
              "On the Air from Rome, Only DX: %s, off at first (%s); ticked: %s; unticked: %s; its tag (%d %d %d)", boxTitle.c_str(),
              before.c_str(), dxOnly.c_str(), everyone.c_str(), tagless, tagged, untagged);
    }
    run("Offline Mode");
    setBox(mapBox(@"show", @"spots"), false);
    dispatch_source_cancel(acceptSrc);
    close(lfd);
    setenv("ADIFLINT_FAKE_LOOKUP_DIR", fixtures.c_str(), 1);
    unsetenv("ADIFLINT_TEST_SPOTS_CLOCK");  // the system's clock again
}

}  // namespace interactivemap
