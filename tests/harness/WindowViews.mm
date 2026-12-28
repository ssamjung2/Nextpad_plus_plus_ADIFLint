// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The one window's views (World Map, Operating, Logbook, Activation): the commands that open them, their keys; what each shows, by the
// switcher, Command-1 to Command-4 and a layout chosen; the World Map view's toolbar and the Activation view's; a half-typed QSO, the
// Operating view's layout and Activation's frames kept from view to view; a panel in a window of its own taken back, or left; what the
// Panels menu and Layout Options offer in each; the switcher in another language; and Activation opened on a document that isn't a log;
// a logged QSO chosen in the Log Table, shown and edited.
//
// Needs:    nothing of an earlier part. Leaves the window closed, the console's Map Focus layout as it comes, and the document as it was.

#import "Harness.h"
#import "Parts.h"
#include "adif_db.h"
#import <objc/runtime.h>

// The map's Show the Whole World (MapView.h), called through the runtime.
@protocol MapShowsWorld
- (void)showWorld;
@end

namespace windowviews {

enum { kMap, kConsole, kLog, kActivation };  // the switcher's segments

static NSWindow *window() { return windowIdentified(@"console.window"); }

// The switcher in the window's toolbar now: each view's toolbar has its own.
static NSSegmentedControl *switcher() {
    for (NSToolbarItem *item in window().toolbar.items)
        if ([item.itemIdentifier isEqualToString:@"views.switcher"]) return (NSSegmentedControl *)item.view;
    return nil;
}

static void choose(int view) {
    NSSegmentedControl *s = switcher();
    s.selectedSegment = view;
    [s sendAction:s.action to:s.target];
    pump(0.4);
}

static bool press(NSString *key, NSEventModifierFlags held) {
    NSEvent *event = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:held timestamp:0
                                  windowNumber:window().windowNumber context:nil characters:key charactersIgnoringModifiers:key
                                     isARepeat:NO keyCode:0];
    bool taken = [window() performKeyEquivalent:event];
    pump(0.4);
    return taken;
}

static NSArray<NSView *> *frames() {
    NSMutableArray *out = [NSMutableArray array];
    collect(window().contentView, NSClassFromString(@"ADIFConsoleFrame"), out);
    return out;
}

static NSString *frontOf(NSView *frame) { return [frame valueForKey:@"front"]; }

static NSView *frameOf(NSString *panel) {
    for (NSView *f in frames())
        if ([frontOf(f) isEqual:panel]) return f;
    return nil;
}

// The panels the window's frames show, in order.
static std::string panels() {
    std::string out;
    for (NSView *f in frames()) out += (out.empty() ? "" : " ") + str(frontOf(f));
    return out;
}

static bool inSight(NSView *v) { return v && !v.hiddenOrHasHiddenAncestor; }

// How a frame is headed: "menu" (it can be changed and closed), its panel's name (it can't), or "none"; "?" for anything between.
static std::string headOf(NSView *f) {
    NSTextField *name = (NSTextField *)viewWithIdentifier(f, @"frame.name");
    NSButton *close = nil;
    NSMutableArray *buttons = [NSMutableArray array];
    collect(f, NSButton.class, buttons);
    for (NSButton *b in buttons)
        if ([b.accessibilityLabel isEqualToString:@"Close this frame"]) close = b;
    const bool named = inSight(name), more = inSight(viewWithIdentifier(f, @"frame.actions")), closes = inSight(close);
    if (!named && more && closes) return "menu";
    if (named && !more && !closes) return str(name.stringValue);
    return !named && !more && !closes ? "none" : "?";
}

// The window as it shows: its title, its panels, its toolbar's items, whether it has its status bar, its frames' heads (once when alike)
// and the switcher's choice.
static std::string shows() {
    std::string items, heads;
    for (NSToolbarItem *item in window().toolbar.items)
        if (![item.itemIdentifier isEqualToString:NSToolbarFlexibleSpaceItemIdentifier])
            items += (items.empty() ? "" : " ") + str(item.itemIdentifier);
    for (NSView *f in frames()) {
        const std::string h = headOf(f);
        if (heads != h) heads += (heads.empty() ? "" : ", ") + h;
    }
    return str(window().title) + " | " + panels() + " | " + items + " | " +
           (inSight(viewWithIdentifier(window().contentView, @"console.status")) ? "status bar" : "no status bar") + " | " + heads + " | " +
           std::to_string(switcher().selectedSegment);
}

static NSMenuItem *command(NSString *identifier, NSString *title = nil) {
    std::function<NSMenuItem *(NSMenu *)> seek = [&](NSMenu *m) -> NSMenuItem * {
        for (NSMenuItem *mi in m.itemArray) {
            if (identifier ? [mi.identifier isEqualToString:identifier] : [mi.title isEqualToString:title]) return mi;
            if (NSMenuItem *found = mi.submenu ? seek(mi.submenu) : nil) return found;
        }
        return nil;
    };
    NSMenuItem *mi = seek(NSApp.mainMenu);
    if (mi.menu.delegate && [mi.menu.delegate respondsToSelector:@selector(menuNeedsUpdate:)]) [mi.menu.delegate menuNeedsUpdate:mi.menu];
    [mi.menu update];  // as when it opens
    return mi;
}

static bool choose(NSMenuItem *mi) {
    if (!mi.enabled) return false;
    [mi.menu performActionForItemAtIndex:[mi.menu indexOfItem:mi]];
    pump(0.4);
    return true;
}

static NSMenuItem *layoutCommand(NSString *id) { return command([@"org.nextpad.adiflint.layouts." stringByAppendingString:id]); }

// A panel's own Close button is in sight: it has something to close.
static bool closes(NSWindow *w) {
    NSMutableArray *buttons = [NSMutableArray array];
    collect(panelView(w), NSButton.class, buttons);
    for (NSButton *b in buttons)
        if ([b.title isEqualToString:@"Close"] && inSight(b)) return true;
    return false;
}

// The field being edited in the window, and where its insertion point is.
static NSTextField *editing(NSRange *selected = nullptr) {
    NSText *editor = [window().firstResponder isKindOfClass:NSText.class] ? (NSText *)window().firstResponder : nil;
    if (selected && editor) *selected = editor.selectedRange;
    return (NSTextField *)editor.delegate;
}

// The first divider of the window's outer split moved by `dx`, as a drag moves it.
static void dragDivider(CGFloat dx) {
    NSMutableArray *splits = [NSMutableArray array];
    collect(window().contentView, NSSplitView.class, splits);
    NSSplitView *outer = splits.firstObject;
    [NSApp postEvent:[NSEvent mouseEventWithType:NSEventTypeLeftMouseDragged location:NSZeroPoint modifierFlags:0 timestamp:0
                                    windowNumber:window().windowNumber context:nil eventNumber:0 clickCount:1 pressure:1]
             atStart:YES];
    [NSApp nextEventMatchingMask:NSEventMaskLeftMouseDragged untilDate:NSDate.date inMode:NSDefaultRunLoopMode dequeue:YES];
    [outer setPosition:NSWidth(outer.subviews.firstObject.frame) + dx ofDividerAtIndex:0];
    pump(0.8);  // kept once it rests
}

// A log open as "views.adi", and the document as it was after.
struct LogOpen {
    const std::string path = H.path, doc = H.doc;
    LogOpen() {
        H.path = "/tmp/views.adi";
        H.doc = "log\n<ADIF_VER:5>3.1.7\n<EOH>\n"
                "<CALL:4>W1AW<QSO_DATE:8>20261001<TIME_ON:4>1200<BAND:3>20m<MODE:2>CW<GRIDSQUARE:4>FN31<EOR>\n";
        follow();
    }
    ~LogOpen() {
        H.path = path;
        H.doc = doc;
        follow();
    }
    static void follow() {
        notify(NPPN_BUFFERACTIVATED);
        notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
        pump(0.6);
    }
};

// The Map's own window's arrangement kept by AppKit, in the host's defaults (here host_harness's), has the item.
static bool kept(NSString *item) {
    NSArray *ids = [NSUserDefaults.standardUserDefaults dictionaryForKey:@"NSToolbar Configuration map.window.toolbar"][@"TB Item Identifiers"];
    return [ids containsObject:item];
}

static NSArray<NSString *> *identifiers(NSToolbar *t) { return [t.items valueForKey:@"itemIdentifier"]; }

// The World Map view's toolbar: the Map's controls in the one window's, the view switcher first; the frame's row in the Operating view; one
// arrangement for both and the Map's own window; Find, Customize Toolbar and the Map's keys; and a narrow window.
void mapToolbars() {
    LogOpen log;
    if (window().visible) [window() performClose:nil];
    run("Start Logging");
    pump(0.4);
    choose(layoutCommand(@"reset"));
    NSWindow *map = windowIdentified(@"map.window");
    NSArray<NSString *> *const controls = @[ @"map.sidebar.toggle", @"map.workflow", @"map.solar", @"map.bell", @"map.find",
                                             @"map.list.toggle", @"map.selected.toggle" ];
    // Each control in the one window and to be seen; "" when all are.
    auto unseen = [&](bool inToolbar) {
        std::string out;
        for (NSString *ident in controls) {
            NSView *v = mapControl(ident);
            const bool there = v.window == window() && !v.hiddenOrHasHiddenAncestor && [v isDescendantOf:panelView(map)] != inToolbar;
            if (!there) out += " " + str(ident);
        }
        return out;
    };
    std::string wrong;
    for (int i = 0; i < 2; ++i) {
        choose(kMap);
        NSView *filters = mapControl(@"map.toolbar");
        if (!unseen(true).empty()) wrong += "; World Map view:" + unseen(true);
        if (inSight(viewWithIdentifier(panelView(map), @"map.frame.bar"))) wrong += "; World Map view: the frame's row";
        if (!inSight(filters) || NSIsEmptyRect(filters.visibleRect)) wrong += "; World Map view: no filter bar";
        choose(kConsole);
        std::string away = unseen(false);
        if (!away.empty()) wrong += "; Operating view:" + away;
        if (window().toolbar != nil && toolbarOfMap()) wrong += "; Operating view: the Map's toolbar";
    }
    CHECK(wrong.empty(), "the Map's controls in the window's toolbar in World Map, its filters under it, and in its frame's row in the "
                         "Operating view, twice (%s)",
          wrong.empty() ? "each" : wrong.c_str());

    // The person's arrangement: one for the Map's own window, the World Map view and the frame's row, the view switcher never in it.
    choose(kMap);
    NSToolbar *t = window().toolbar, *own = map.toolbar;
    NSArray<NSString *> *const whole = identifiers(own);
    const bool alike = [identifiers(t) isEqualToArray:[@[ @"views.switcher" ] arrayByAddingObjectsFromArray:whole]];
    [t removeItemAtIndex:(NSInteger)[identifiers(t) indexOfObject:@"map.bell"]];
    pump(0.3);
    const bool out = ![identifiers(own) containsObject:@"map.bell"] && identifiers(own).count == whole.count - 1 && !kept(@"map.bell") &&
                     kept(@"map.find") && !kept(@"views.switcher");
    choose(kConsole);
    NSStackView *row = (NSStackView *)viewWithIdentifier(panelView(map), @"map.frame.bar");
    const bool rowToo = ![row.views containsObject:mapControl(@"map.bell")] && !mapControl(@"map.bell");
    choose(kMap);
    const bool still = t == window().toolbar && ![identifiers(t) containsObject:@"map.bell"];
    [own insertItemWithItemIdentifier:@"map.bell" atIndex:(NSInteger)[whole indexOfObject:@"map.bell"]];  // as Reset to Defaults does
    pump(0.3);
    CHECK(alike && out && rowToo && still && [identifiers(own) isEqualToArray:whole] &&
              [identifiers(t) isEqualToArray:[@[ @"views.switcher" ] arrayByAddingObjectsFromArray:whole]] && unseen(true).empty(),
          "one arrangement of the Map's toolbar: the bell taken out in World Map, out of its own window's and kept so (%d), and of the "
          "frame's row (%d); put back in its own window's, back in World Map (%s)",
          out, rowToo, unseen(true).empty() ? "each control there" : unseen(true).c_str());
    bool stays = [[t.delegate toolbarDefaultItemIdentifiers:t].firstObject isEqualToString:@"views.switcher"];
    if (@available(macOS 13.0, *))
        stays = stays && [[t.delegate toolbarImmovableItemIdentifiers:t] containsObject:@"views.switcher"] &&
                ![t.delegate toolbar:t itemIdentifier:@"map.bell" canBeInsertedAtIndex:0] &&
                [t.delegate toolbar:t itemIdentifier:@"map.bell" canBeInsertedAtIndex:1];
    [t removeItemAtIndex:0];  // as a drag could before macOS 13
    pump(0.3);
    CHECK(stays && [identifiers(t).firstObject isEqualToString:@"views.switcher"] && identifiers(t).count == whole.count + 1 && switcher(),
          "the view switcher stays the World Map view's first item (%d), put back when it is taken out (%s)", stays,
          str([identifiers(t) componentsJoinedByString:@" "]).c_str());

    // Customize Toolbar opens on the one window; Hide Toolbar would take the view switcher away, so it isn't offered there.
    const bool hides = command(@"map.command.toolbar").enabled;
    const bool customize = choose(command(@"map.command.customizetoolbar"));
    pump(0.4);
    NSWindow *sheet = window().attachedSheet;
    const bool open = t.customizationPaletteIsRunning && sheet, held = unseen(true).empty();
    if (NSButton *done = sheet ? findButton(sheet.contentView, @"Done") : nil) [done performClick:nil];
    else if (sheet) [window() endSheet:sheet];
    pump(0.5);
    CHECK(!hides && customize && open && held && !t.customizationPaletteIsRunning,
          "the World Map view: Customize Toolbar opens on the one window (%d), the controls staying in the toolbar (%d); Hide Toolbar not "
          "offered (%d)", open, held, !hides);

    // Find on Map: the keyboard in the toolbar's field, by its key; the Map's keys and the views' work from there too.
    NSView *find = mapControl(@"map.find");
    [window() makeFirstResponder:nil];
    const bool taken = press(@"f", NSEventModifierFlagCommand | NSEventModifierFlagOption);
    const bool finds = waitUntil([&] { return editing() == find; }, 2);
    const bool sidebar = inSight(viewWithIdentifier(panelView(map), @"map.sidebar"));
    const bool focus = press(@"k", NSEventModifierFlagCommand | NSEventModifierFlagOption);
    const bool alone = !inSight(viewWithIdentifier(panelView(map), @"map.sidebar"));
    press(@"k", NSEventModifierFlagCommand | NSEventModifierFlagOption);
    const bool leaves = press(@"3", NSEventModifierFlagCommand) && panels() == "logtable";
    choose(kMap);
    CHECK(taken && finds && focus && sidebar && alone && leaves,
          "World Map: Find on Map's key puts the keyboard in the toolbar's field (%d, %d); from there Focus Map's key (%d, %d) and "
          "Command-3 (%d)", taken, finds, focus, alone, leaves);

    // The window at its narrowest: the view switcher, the sidebar's button and More still in the toolbar.
    const NSRect was = window().frame;
    [window() setFrame:NSMakeRect(NSMinX(was), NSMinY(was), window().minSize.width, NSHeight(was)) display:YES];
    pump(0.4);
    std::string gone;
    for (NSString *ident in @[ @"views.switcher", @"map.sidebar.toggle", @"map.more" ])
        if (![[t.visibleItems valueForKey:@"itemIdentifier"] containsObject:ident]) gone += " " + str(ident);
    const CGFloat narrow = NSWidth(window().frame);
    [window() setFrame:was display:YES];
    pump(0.4);
    CHECK(gone.empty() && unseen(true).empty(), "World Map %.0f wide: the view switcher, the sidebar's button and More in sight (not:%s); "
                                                "wide again, each control (not:%s)",
          narrow, gone.empty() ? " none" : gone.c_str(), unseen(true).empty() ? " none" : unseen(true).c_str());

    // The Map in its own window: the controls in its toolbar, and back.
    choose(command(@"map.command.newwindow"));
    const bool apart = map.visible && mapControl(@"map.workflow").window == map && mapControl(@"map.find").window == map;
    choose(kMap);
    CHECK(apart && unseen(true).empty(), "the Map in its own window from World Map: its controls in its toolbar (%d); World Map "
                                         "again: in the window's (%s)", apart, unseen(true).empty() ? "each" : unseen(true).c_str());
    [window() performClose:nil];
    pump(0.3);
}

// The World Map view's Mode, Offline and Night (bv-20): where they stand in its toolbar, named once as added; Log History's Mode its
// own, narrowing the QSOs and the filter bar's Mode, counted and cleared by Clear; On the Air's the hunt's, one with the Operating
// view's; Offline taking On the Air to Log History and back; Night; their overflow forms; none in a frame's row; the right-click here.
void mapModes() {
    LogOpen log;
    H.doc = "log\n<ADIF_VER:5>3.1.7\n<EOH>\n"
            "<CALL:4>W1AW<QSO_DATE:8>20261001<TIME_ON:4>1200<BAND:3>20m<MODE:2>CW<GRIDSQUARE:4>FN31<EOR>\n"
            "<CALL:4>K1AB<QSO_DATE:8>20261002<TIME_ON:4>1200<BAND:3>40m<MODE:3>SSB<GRIDSQUARE:4>FN42<EOR>\n"
            "<CALL:4>K2CD<QSO_DATE:8>20261003<TIME_ON:4>1200<BAND:3>20m<MODE:3>FT8<GRIDSQUARE:4>FN20<EOR>\n";
    LogOpen::follow();
    if (window().visible) [window() performClose:nil];
    run("Start Logging");
    pump(0.4);
    choose(layoutCommand(@"reset"));
    choose(kMap);
    NSSegmentedControl *workflow = (NSSegmentedControl *)mapControl(@"map.workflow"), *mode = (NSSegmentedControl *)mapControl(@"map.mode");
    NSButton *offline = (NSButton *)mapControl(@"map.offline"), *night = (NSButton *)mapControl(@"map.night");
    NSTextField *scope = (NSTextField *)mapControl(@"map.scope"), *hover = (NSTextField *)mapControl(@"map.hover");
    NSButton *clear = (NSButton *)mapControl(@"map.filter.clear");
    const NSInteger workflowWas = workflow.selectedSegment;
    auto chooseWorkflow = [&](NSInteger w) {
        workflow.selectedSegment = w;
        [workflow sendAction:workflow.action to:workflow.target];
        pump(0.4);
    };
    auto chooseMode = [&](NSInteger segment) {
        mode.selectedSegment = segment;
        [mode sendAction:mode.action to:mode.target];
        pump(0.4);
    };
    auto qsos = [&] { return str(scope.stringValue).substr(0, str(scope.stringValue).find(" on the map")); };

    // Where they stand: Mode after the workflows; Night and Offline just before the panes' buttons; each named; mapToolbarAdded
    // naming the three, so that one taken out stays out.
    NSArray<NSString *> *ids = identifiers(window().toolbar);
    bool placed = true;
    for (NSString *i in @[ @"map.workflow", @"map.mode", @"map.offline", @"map.night", @"map.list.toggle" ])
        placed = placed && [ids containsObject:i];
    auto at = [&](NSString *i) { return (NSInteger)[ids indexOfObject:i]; };
    placed = placed && at(@"map.mode") == at(@"map.workflow") + 1 && at(@"map.night") == at(@"map.offline") + 1 &&
             at(@"map.list.toggle") == at(@"map.night") + 1;
    const bool named = [toolbarItem(window(), @"map.mode").label isEqualToString:@"Mode"] &&
                       [toolbarItem(window(), @"map.offline").label isEqualToString:@"Offline"] &&
                       [toolbarItem(window(), @"map.night").label isEqualToString:@"Night"] && mode.segmentCount == 4 &&
                       [[mode labelForSegment:1] isEqualToString:@"Phone"] && [[mode labelForSegment:3] isEqualToString:@"All"];
    const std::string added = iniValue("mapToolbarAdded");
    CHECK(placed && named && added.find("map.mode") != std::string::npos && added.find("map.offline") != std::string::npos &&
              added.find("map.night") != std::string::npos,
          "the World Map view's toolbar: Mode after the workflows, Night and Offline before the panes' buttons (%d), named (%d); kept as "
          "added (%s)",
          placed, named, added.c_str());

    // Log History's Mode: Phone keeps K1AB's SSB, the filter bar's Mode offering the phone modes alone; Clear counts it and clears it.
    chooseWorkflow(0);
    chooseMode(3);
    const std::string every = qsos();
    chooseMode(1);
    const std::string phone = qsos();
    NSPopUpButton *modes = findPopupWith(panelView(windowIdentified(@"map.window")), @"All modes");
    const bool narrowed = modes && [modes itemWithTitle:@"SSB"] && ![modes itemWithTitle:@"CW"] && ![modes itemWithTitle:@"FT8"];
    const std::string counted = str(clear.title), said = str(clear.toolTip);
    [clear performClick:nil];
    pump(0.4);
    CHECK(every == "3 QSOs" && phone == "1 of 3 QSOs" && narrowed && counted == "Clear (1)" && said == "Clear: Phone" &&
              mode.selectedSegment == 3 && qsos() == "3 QSOs",
          "Log History's Mode: %s, Phone %s, the filter bar's Mode its phone modes (%d); \"%s\" (%s) clears it (%ld, %s)", every.c_str(),
          phone.c_str(), narrowed, counted.c_str(), said.c_str(), (long)mode.selectedSegment, qsos().c_str());

    // On the Air's Mode is the hunt's: chosen here, the Operating view's follows, and back; Log History keeps its own.
    chooseMode(1);
    chooseWorkflow(1);
    const NSInteger huntShown = mode.selectedSegment;
    chooseMode(2);
    choose(kConsole);
    NSToolbarItemGroup *opModes = (NSToolbarItemGroup *)toolbarItem(window(), @"console.toolbar.mode");
    const NSInteger opFollows = opModes ? opModes.selectedIndex : -1;
    clickToolbarItem(window(), @"console.toolbar.mode.cw");
    pump(0.3);
    choose(kMap);
    const NSInteger mapFollows = mode.selectedSegment;
    chooseWorkflow(0);
    const NSInteger historyKept = mode.selectedSegment;
    const std::string historyQsos = qsos();
    chooseWorkflow(1);
    const NSInteger huntKept = mode.selectedSegment;
    CHECK(huntShown == 3 && opFollows == 2 && mapFollows == 0 && historyKept == 1 && historyQsos == "1 of 3 QSOs" && huntKept == 0,
          "On the Air's Mode the hunt's: every mode as it was (%ld); Data here lights the Operating view's Data (%ld), its CW lights "
          "CW here (%ld); Log History's own Phone kept (%ld, %s), the hunt's CW again (%ld)",
          (long)huntShown, (long)opFollows, (long)mapFollows, (long)historyKept, historyQsos.c_str(), (long)huntKept);
    chooseMode(3);  // the hunt's every mode again, as the parts after expect

    // Offline: On the Air goes to Log History, said under the map, and comes back when Offline is off; Log History chosen meanwhile
    // stays.
    [offline performClick:nil];
    pump(0.4);
    const bool toHistory = iniValue("offline") == "1" && offline.state == NSControlStateValueOn && workflow.selectedSegment == 0 &&
                           [hover.stringValue isEqualToString:@"Offline: Log History until you're back on line"];
    [offline performClick:nil];
    pump(0.4);
    const bool back = iniValue("offline") != "1" && offline.state == NSControlStateValueOff && workflow.selectedSegment == 1;
    run("Offline Mode");
    pump(0.3);
    chooseWorkflow(1);
    chooseWorkflow(0);
    run("Offline Mode");
    pump(0.3);
    const bool stays = iniValue("offline") != "1" && workflow.selectedSegment == 0 && offline.state == NSControlStateValueOff;
    CHECK(toHistory && back && stays,
          "Offline from the World Map view in On the Air: Log History, lit, said under the map (%d: \"%s\"); off, On the Air again (%d); "
          "Log History chosen meanwhile stays (%d)",
          toHistory, str(hover.stringValue).c_str(), back, stays);

    // Night: lit while on, from its button and from the menu.
    [night performClick:nil];
    pump(0.3);
    const bool nightOn = iniValue("nightMode") == "1" && night.state == NSControlStateValueOn;
    run("Night Mode");
    pump(0.3);
    CHECK(nightOn && iniValue("nightMode") != "1" && night.state == NSControlStateValueOff,
          "Night from the World Map view: on, lit (%d); off from the menu, not lit (%d)", nightOn, night.state == NSControlStateValueOff);

    // Their overflow forms: Mode's four, the one in force ticked, choosing; Offline's turning it over.
    NSMenuItem *modeForm = toolbarItem(window(), @"map.mode").menuFormRepresentation;
    NSMenuItem *dataForm = modeForm.submenu.numberOfItems == 4 ? [modeForm.submenu itemAtIndex:2] : nil;
    bool formsWork = dataForm && [dataForm.identifier isEqualToString:@"map.mode.form.2"];
    if (formsWork) {
        [NSApp sendAction:dataForm.action to:dataForm.target from:dataForm];
        pump(0.4);
        [(id<NSMenuItemValidation>)dataForm.target validateMenuItem:dataForm];
        formsWork = mode.selectedSegment == 2 && dataForm.state == NSControlStateValueOn && qsos() == "1 of 3 QSOs";
    }
    NSMenuItem *offlineForm = toolbarItem(window(), @"map.offline").menuFormRepresentation;
    [NSApp sendAction:offlineForm.action to:offlineForm.target from:offlineForm];
    pump(0.3);
    const bool offlineFormOn = iniValue("offline") == "1" && offline.state == NSControlStateValueOn;
    [NSApp sendAction:offlineForm.action to:offlineForm.target from:offlineForm];
    pump(0.3);
    chooseMode(3);
    CHECK(formsWork && offlineFormOn && iniValue("offline") != "1",
          "the overflow forms: Mode's Data chooses Data, ticked (%d); Offline's turns it on (%d) and off", formsWork, offlineFormOn);

    // The right-click here too (MapDisplayMenu.mm): its display submenus.
    NSView *mapView = nil;
    std::function<void(NSView *)> seek = [&](NSView *v) {
        if (!mapView && [NSStringFromClass(v.class) isEqualToString:@"ADIFMapView"]) mapView = v;
        for (NSView *k in v.subviews) seek(k);
    };
    seek(window().contentView);
    const NSPoint corner = [mapView convertPoint:NSMakePoint(NSMidX(mapView.bounds), NSMinY(mapView.bounds) + 12) toView:nil];
    NSEvent *click = [NSEvent mouseEventWithType:NSEventTypeRightMouseDown location:corner modifierFlags:0 timestamp:0
                                    windowNumber:window().windowNumber context:nil eventNumber:0 clickCount:1 pressure:1];
    NSMenu *menu = mapView ? [mapView menuForEvent:click] : nil;
    auto has = [&](NSString *ident) {
        for (NSMenuItem *mi in menu.itemArray)
            if ([mi.identifier isEqualToString:ident]) return true;
        return false;
    };
    CHECK(has(@"map.menu.display") && has(@"map.menu.layer.countries"), "the World Map view's right-click: the Map's display menu (%ld "
          "items)", (long)menu.numberOfItems);

    // The Operating view: the frame's row leaves the three to the view's toolbar; its Offline takes the Map to Log History as well.
    chooseWorkflow(1);
    choose(kConsole);
    NSView *row = viewWithIdentifier(frameOf(@"map"), @"map.frame.bar");
    const bool leftOut = row && !viewWithIdentifier(row, @"map.mode") && !viewWithIdentifier(row, @"map.offline") &&
                         !viewWithIdentifier(row, @"map.night") && viewWithIdentifier(row, @"map.workflow");
    clickToolbarItem(window(), @"console.toolbar.offline");
    pump(0.4);
    const bool opHistory = iniValue("offline") == "1" && workflow.selectedSegment == 0;
    run("Offline Mode");
    pump(0.4);
    CHECK(leftOut && opHistory && iniValue("offline") != "1" && workflow.selectedSegment == 1,
          "the Operating view: the Map's row without Mode, Offline and Night (%d); its Offline takes the Map to Log History (%d) and "
          "back (%ld)",
          leftOut, opHistory, (long)workflow.selectedSegment);
    chooseWorkflow(workflowWas);
    [window() performClose:nil];
    pump(0.3);
}

// The Map's filter bar and right-click in the Operating view: the bar under the frame's row, the row's Filters showing or hiding it (a
// count while hidden with a filter on), Show Filter Bar in the menu bar; a right-click away from a marker: the layers ticked as the
// sidebar's boxes, its submenus, each acting as the box or pop-up does; the Interactive Map menu's submenus the same.
void mapDisplay() {
    LogOpen log;
    if (window().visible) [window() performClose:nil];
    run("Start Logging");
    pump(0.4);
    choose(layoutCommand(@"reset"));
    choose(kConsole);
    NSView *frame = frameOf(@"map");
    NSView *bar = viewWithIdentifier(frame, @"map.toolbar"), *row = viewWithIdentifier(frame, @"map.frame.bar");
    NSButton *filters = (NSButton *)viewWithIdentifier(frame, @"map.frame.filters");
    auto under = [&] {  // the bar in sight, just under the row
        if (!inSight(bar) || !inSight(row) || NSIsEmptyRect(bar.visibleRect)) return false;
        const NSRect b = [bar convertRect:bar.bounds toView:nil], r = [row convertRect:row.bounds toView:nil];
        return NSMaxY(b) <= NSMinY(r) + 1 && NSMinY(r) - NSMaxY(b) < 20;
    };
    const bool first = under() && filters.state == NSControlStateValueOn && [filters.title isEqualToString:@"Filters"];
    [filters performClick:nil];
    pump(0.4);
    const bool hidden = !inSight(bar) && iniValue("mapFilterBar") == "0" && filters.state == NSControlStateValueOff;
    NSPopUpButton *continent = (NSPopUpButton *)viewWithIdentifier(frame, @"map.filter.continent");  // History's and On the Air's
    [continent selectItemAtIndex:1];
    [NSApp sendAction:continent.action to:continent.target from:continent];
    pump(0.4);
    const std::string counted = str(filters.title);
    NSMenuItem *show = command(@"map.command.filterbar");
    const std::string showTitle = str(show.title);
    choose(show);
    const bool back = under() && iniValue("mapFilterBar") != "0" && [filters.title isEqualToString:@"Filters"] &&
                      str(command(@"map.command.filterbar").title) == "Hide Filter Bar";
    [continent selectItemAtIndex:0];
    [NSApp sendAction:continent.action to:continent.target from:continent];
    pump(0.3);
    CHECK(first && hidden && counted == "Filters (1)" && showTitle == "Show Filter Bar" && back,
          "the Map's filter bar in the Operating view: under its row, Filters lit (%d); Filters hides it, kept (%d); hidden with a filter "
          "on, \"%s\"; the menu bar's \"%s\" shows it again (%d)",
          first, hidden, counted.c_str(), showTitle.c_str(), back);

    // The right-click away from a marker (the map's top left, open sea at the whole world).
    NSView *mapView = nil;
    std::function<void(NSView *)> seek = [&](NSView *v) {
        if (!mapView && [NSStringFromClass(v.class) isEqualToString:@"ADIFMapView"]) mapView = v;
        for (NSView *k in v.subviews) seek(k);
    };
    seek(frame);
    choose(command(@"map.command.focus"));
    [(id<MapShowsWorld>)mapView showWorld];
    pump(0.4);
    const NSPoint at = [mapView convertPoint:NSMakePoint(NSMidX(mapView.bounds), NSMinY(mapView.bounds) + 12) toView:nil];
    NSEvent *click = [NSEvent mouseEventWithType:NSEventTypeRightMouseDown location:at modifierFlags:0 timestamp:0
                                    windowNumber:window().windowNumber context:nil eventNumber:0 clickCount:1 pressure:1];
    NSMenu *menu = [mapView menuForEvent:click];
    auto item = [&](NSMenu *m, NSString *ident) -> NSMenuItem * {
        for (NSMenuItem *mi in m.itemArray)
            if ([mi.identifier isEqualToString:ident]) return mi;
        return nil;
    };
    NSButton *countriesBox = (NSButton *)viewWithIdentifier(frame, @"map.show.countries");
    NSMenuItem *countries = item(menu, @"map.menu.layer.countries");
    std::string missing;
    for (NSString *ident in @[ @"map.menu.views", @"map.menu.layer.coverage", @"map.menu.layer.grid", @"map.menu.layer.spots", @"map.menu.labels", @"map.menu.sun", @"map.menu.projection",
                               @"map.menu.region", @"map.menu.filterbar", @"map.menu.display" ])
        if (!item(menu, ident)) missing += " " + str(ident);
    const bool sameTick =
        countries && countriesBox && (countries.state == NSControlStateValueOn) == (countriesBox.state == NSControlStateValueOn);
    const bool wasOn = countriesBox.state == NSControlStateValueOn;
    if (countries) [menu performActionForItemAtIndex:[menu indexOfItem:countries]];
    pump(0.4);
    const bool flipped = (countriesBox.state == NSControlStateValueOn) != wasOn && iniValue("mapDxcc") == (wasOn ? "0" : "1");
    NSMenu *projections = item(menu, @"map.menu.projection").submenu;
    NSMenuItem *mercator = item(projections, @"map.menu.projection.1");
    const std::string projectionWas = iniValue("mapProjection");
    if (mercator) [projections performActionForItemAtIndex:[projections indexOfItem:mercator]];
    pump(0.4);
    const std::string projected = iniValue("mapProjection");
    NSMenu *regions = item(menu, @"map.menu.region").submenu;
    NSMenuItem *europe = item(regions, @"map.menu.region.europe");
    CHECK(menu && missing.empty() && sameTick && flipped && projected == "1" && europe && item(regions, @"map.menu.region.world") &&
              str(item(menu, @"map.menu.filterbar").title) == "Hide Filter Bar",
          "the map's right-click: the layers, Labels, Sun and Propagation, Projection, Region, the filter bar, Map Display (missing:%s); "
          "Countries ticked as its box (%d), and turns it over (%d); Mercator chosen (%s)",
          missing.empty() ? " none" : missing.c_str(), sameTick, flipped, projected.c_str());
    // Each submenu also in the Interactive Map menu (HIG Context menus): the same items.
    std::string notInMenuBar;
    for (auto [command_, inside] :
         {std::pair{@"map.command.views", @"map.menu.view.pota"}, std::pair{@"map.command.layers", @"map.menu.layer.countries"}, std::pair{@"map.command.labels", @"map.menu.labels.grid"},
          std::pair{@"map.command.sun", @"map.menu.sun.daynight"}, std::pair{@"map.command.projection", @"map.menu.projection.3"},
          std::pair{@"map.command.region", @"map.menu.region.europe"}}) {
        NSMenuItem *c = command(command_);
        if (c.submenu.delegate) [c.submenu.delegate menuNeedsUpdate:c.submenu];
        if (!c.submenu || !item(c.submenu, inside)) notInMenuBar += " " + str(command_);
    }
    NSMenuItem *again = command(@"map.command.layers");
    if (again.submenu.delegate) [again.submenu.delegate menuNeedsUpdate:again.submenu];
    NSMenuItem *countriesAgain = item(again.submenu, @"map.menu.layer.countries");
    if (countriesAgain) [again.submenu performActionForItemAtIndex:[again.submenu indexOfItem:countriesAgain]];  // turned back
    pump(0.4);
    NSMenuItem *projectBack = command(@"map.command.projection");
    if (projectBack.submenu.delegate) [projectBack.submenu.delegate menuNeedsUpdate:projectBack.submenu];
    NSString *wasIdent = [@"map.menu.projection." stringByAppendingString:@(projectionWas.empty() ? "0" : projectionWas.c_str())];
    NSMenuItem *was = item(projectBack.submenu, wasIdent);
    if (was) [projectBack.submenu performActionForItemAtIndex:[projectBack.submenu indexOfItem:was]];
    pump(0.4);
    CHECK(notInMenuBar.empty() && (countriesBox.state == NSControlStateValueOn) == wasOn &&
              iniValue("mapProjection") == (projectionWas.empty() ? "0" : projectionWas),
          "the Interactive Map menu's Layers, Labels, Sun and Propagation, Projection and Region (not:%s); its Countries turns the box "
          "back (%d), its projection back (%s)",
          notInMenuBar.empty() ? " none" : notInMenuBar.c_str(), (countriesBox.state == NSControlStateValueOn) == wasOn,
          iniValue("mapProjection").c_str());
    choose(command(@"map.command.focus"));

    // The display items: offered in Customize Toolbar, none in the default set; added, each works in the World Map view's toolbar and
    // the Operating view's row (Filter Bar there the row's own Filters, not twice); taken out again.
    choose(kMap);
    NSToolbar *t = window().toolbar;
    NSArray<NSString *> *const display = @[ @"map.display.projection", @"map.display.labels", @"map.display.layers", @"map.display.legend",
                                            @"map.filterbar", @"map.display.region", @"map.display.heatmap" ];
    NSArray<NSString *> *allowed = [t.delegate toolbarAllowedItemIdentifiers:t], *defaults = [t.delegate toolbarDefaultItemIdentifiers:t];
    std::string offer;
    for (NSString *ident in display)
        if (![allowed containsObject:ident] || [defaults containsObject:ident]) offer += " " + str(ident);
    NSArray<NSString *> *const before = identifiers(t);
    for (NSString *ident in @[ @"map.display.layers", @"map.display.legend", @"map.filterbar" ])
        [t insertItemWithItemIdentifier:ident atIndex:(NSInteger)identifiers(t).count - 1];  // before More
    pump(0.4);
    NSPopUpButton *layers = (NSPopUpButton *)mapControl(@"map.display.layers");
    [layers.menu.delegate menuNeedsUpdate:layers.menu];
    const bool layersMenu = layers.window == window() && item(layers.menu, @"map.menu.layer.countries") != nil;
    NSButton *legend = (NSButton *)mapControl(@"map.display.legend");
    const std::string legendWas = iniValue("mapLegend");
    const bool legendLit = legend.state == NSControlStateValueOn;
    [legend performClick:nil];
    pump(0.3);
    const bool legendOff = iniValue("mapLegend") == "0" && legend.state == NSControlStateValueOff;
    [legend performClick:nil];
    pump(0.3);
    const bool legendBack = iniValue("mapLegend") == (legendWas.empty() ? "1" : legendWas) && legend.state == NSControlStateValueOn;
    NSButton *barButton = (NSButton *)mapControl(@"map.frame.filters");
    const bool inToolbar = barButton.window == window() && ![barButton isDescendantOf:frameOf(@"map")] && ![barButton isDescendantOf:frame];
    [barButton performClick:nil];
    pump(0.4);
    const bool barHidden = !inSight(mapControl(@"map.toolbar")) && iniValue("mapFilterBar") == "0";
    [barButton performClick:nil];
    pump(0.4);
    const bool barBack = inSight(mapControl(@"map.toolbar")) && iniValue("mapFilterBar") != "0";
    choose(kConsole);
    NSStackView *mapRow = (NSStackView *)viewWithIdentifier(frameOf(@"map"), @"map.frame.bar");
    int filtersInRow = 0;
    for (NSView *v in mapRow.views) filtersInRow += [v.identifier isEqualToString:@"map.frame.filters"];
    const bool inRow = [mapRow.views containsObject:mapControl(@"map.display.layers")] && filtersInRow == 1;
    choose(kMap);
    for (NSString *ident in @[ @"map.filterbar", @"map.display.legend", @"map.display.layers" ])
        if (NSUInteger at = [identifiers(t) indexOfObject:ident]; at != NSNotFound) [t removeItemAtIndex:(NSInteger)at];
    pump(0.4);
    CHECK(offer.empty() && layersMenu && legendLit && legendOff && legendBack && inToolbar && barHidden && barBack && inRow &&
              [identifiers(t) isEqualToArray:before],
          "the display items: offered, not in the default set (wrong:%s); Layers' menu (%d); Legend lit, off and back (%d, %d, %d); "
          "Filter Bar in the toolbar hides and shows the bar (%d, %d, %d); in the Operating view's row, Filters once (%d); taken out (%d)",
          offer.empty() ? " none" : offer.c_str(), layersMenu, legendLit, legendOff, legendBack, inToolbar, barHidden, barBack, inRow,
          [identifiers(t) isEqualToArray:before]);
    [window() performClose:nil];
    pump(0.3);
}

// The Activation view's toolbar, the activator's: the switcher, the mode, Spot Myself, Offline and Night, the panels' buttons at its
// trailing edge, each named for VoiceOver; each following what it changes. Its frames changed by the panels' buttons, kept from view
// to view, and its five again with Restore Default Layout.
void activation() {
    LogOpen log;
    if (window().visible) [window() performClose:nil];
    run("Start Logging");
    pump(0.4);
    choose(kActivation);
    choose(layoutCommand(@"reset"));  // its five panels as they come, whatever a part before changed there
    NSToolbar *t = window().toolbar;
    NSArray<NSString *> *const want = @[ @"views.switcher", @"activation.toolbar.mode", @"activation.toolbar.spotmyself",
                                         @"activation.toolbar.p2p", NSToolbarFlexibleSpaceItemIdentifier, @"activation.toolbar.switches",
                                         @"console.toolbar.panels" ];
    std::string unnamed;
    for (NSToolbarItem *item in t.items) {
        if ([item.itemIdentifier hasPrefix:@"NSToolbar"]) continue;
        const bool each = [item.itemIdentifier isEqualToString:@"activation.toolbar.switches"];  // its two buttons' names alone under them
        if (!(each ? item.paletteLabel : item.label).length) unnamed += " " + str(item.itemIdentifier);
        if ([item isKindOfClass:NSToolbarItemGroup.class])
            for (NSToolbarItem *button in ((NSToolbarItemGroup *)item).subitems)
                if (!button.label.length || !button.toolTip.length) unnamed += " " + str(button.itemIdentifier);
    }
    CHECK([identifiers(t) isEqualToArray:want] && unnamed.empty(),
          "the Activation view's toolbar: %s; each item and button named, each button explained (not:%s)",
          str([identifiers(t) componentsJoinedByString:@" "]).c_str(), unnamed.empty() ? " none" : unnamed.c_str());
    {  // The status bar: a section each for the Spots panel and the Log Table, their full text on hover; their panes say nothing
       // of it themselves (Log: only in the Spots panel's own window).
        pump(0.5);
        NSButton *spotsSection = (NSButton *)viewWithIdentifier(window().contentView, @"console.status.spots");
        NSButton *tableSection = (NSButton *)viewWithIdentifier(window().contentView, @"console.status.logtable");
        NSView *spotsPane = panelView(windowTitled(@"Spots")), *tablePane = panelView(windowTitled(@"Log Table"));
        const bool quiet = spotsPane && tablePane && ![labelWithLines(spotsPane, 4) hasPrefix:@"Spots: "] &&
                           ![labelWithLines(tablePane, 4) hasPrefix:@"Log: "] && !labelContaining(spotsPane, @"Log: ");
        CHECK([spotsSection.title hasPrefix:@"Spots: "] && spotsSection.toolTip.length && [tableSection.title hasPrefix:@"Log: "] &&
                  tableSection.toolTip.length && inSight(spotsSection) && inSight(tableSection) && quiet,
              "the Activation view's status bar: the Spots panel's section (%s) and the Log Table's (%s), not in their panes (%s)",
              str(spotsSection.title).c_str(), str(tableSection.title).c_str(), quiet ? "so" : "said there too");
    }
    {  // The panel buttons, Offline and Night, and Park-to-Park as buttons or not at all: short of room they go into the » menu whole,
       // never AppKit's collapsed pop-up, a blank capsule for buttons that can each be on (as the trail's pictures show it, 900 points
       // wide).
        NSToolbarItemGroup *panels = (NSToolbarItemGroup *)toolbarItem(window(), @"console.toolbar.panels");
        NSToolbarItemGroup *switches = (NSToolbarItemGroup *)toolbarItem(window(), @"activation.toolbar.switches");
        NSToolbarItemGroup *p2p = (NSToolbarItemGroup *)toolbarItem(window(), @"activation.toolbar.p2p");
        CHECK(panels.controlRepresentation == NSToolbarItemGroupControlRepresentationExpanded &&
                  switches.controlRepresentation == NSToolbarItemGroupControlRepresentationExpanded &&
                  p2p.controlRepresentation == NSToolbarItemGroupControlRepresentationExpanded,
              "Activation's panel buttons, Offline and Night, and Park-to-Park never collapse into a pop-up (%ld, %ld, %ld)",
              (long)panels.controlRepresentation, (long)switches.controlRepresentation, (long)p2p.controlRepresentation);
    }
    {  // New QSO's spare height, however tall its frame, goes to the message under the notes: Look up just under the time's box,
       // Spot when logging's boxes one under the other.
        NSView *qsoView = panelView(qsoWindow());
        NSButton *now = findButton(qsoView, @"Use the current UTC date and time when logging");
        NSPopUpButton *lookUp = findPopupWith(qsoView, @"Country data");
        const CGFloat under = now && lookUp ? NSMinY([now convertRect:now.bounds toView:nil]) -
                                                  NSMaxY([lookUp convertRect:lookUp.bounds toView:nil])
                                            : -1;
        std::vector<NSRect> boxes;
        for (NSString *ident in @[ @"cluster", @"pota", @"clubsota", @"hrdlog", @"openhamclock" ]) {
            NSView *v = viewWithIdentifier(window().contentView, [@"qso.spot." stringByAppendingString:ident]);
            if (v && !v.isHiddenOrHasHiddenAncestor && NSHeight(v.frame) > 0) boxes.push_back([v convertRect:v.bounds toView:nil]);
        }
        std::sort(boxes.begin(), boxes.end(), [](NSRect a, NSRect b) { return NSMaxY(a) > NSMaxY(b); });
        CGFloat gap = 0;
        for (size_t i = 1; i < boxes.size(); ++i) gap = std::max(gap, NSMinY(boxes[i - 1]) - NSMaxY(boxes[i]));
        CHECK(under >= 0 && under <= 16 && boxes.size() >= 2 && gap <= 12,
              "Activation's New QSO: Look up just under the time's box (%.0f points), Spot when logging's %zu boxes one under the other "
              "(%.0f points apart at most)",
              under, boxes.size(), gap);
    }

    // The mode: New QSO's, as its group shows it; Phone SSB and Data FT8 with no QSO of theirs in the log, CW again.
    NSWindow *qso = qsoWindow();
    auto field = [&](NSString *name, NSString *value) {  // a New QSO field, as typed
        NSTextField *f = qsoControl(qso, name);
        f.stringValue = value;
        [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:f];
        pump(0.4);
    };
    NSToolbarItemGroup *modes = (NSToolbarItemGroup *)toolbarItem(window(), @"activation.toolbar.mode");
    auto modeNow = [&] { return str(qsoControl(qso, @"MODE").stringValue); };
    field(@"MODE", @"CW");
    // All: the Spots panel's every mode, New QSO's left as it is; then CW lights CW, the panel's mode CW too.
    NSPopUpButton *spotsMode = (NSPopUpButton *)viewWithIdentifier(window().contentView, @"spots.mode");
    clickToolbarItem(window(), @"activation.toolbar.mode.all");
    pump(0.3);
    const NSInteger allShown = modes.selectedIndex, allSpots = spotsMode ? spotsMode.indexOfSelectedItem : -1;
    const std::string allMode = modeNow();
    clickToolbarItem(window(), @"activation.toolbar.mode.cw");
    pump(0.3);
    const NSInteger cw = modes.selectedIndex, cwSpots = spotsMode ? spotsMode.indexOfSelectedItem : -1;
    clickToolbarItem(window(), @"activation.toolbar.mode.phone");
    waitUntil([&] { return modeNow() != "CW"; }, 2);
    const std::string phone = modeNow();
    const NSInteger phoneShown = modes.selectedIndex;
    clickToolbarItem(window(), @"activation.toolbar.mode.data");
    waitUntil([&] { return modeNow() != phone; }, 2);
    const std::string data = modeNow();
    field(@"MODE", @"RTTY");
    const NSInteger rtty = modes.selectedIndex;
    clickToolbarItem(window(), @"activation.toolbar.mode.cw");
    waitUntil([&] { return modeNow() == "CW"; }, 2);
    CHECK(cw == 0 && phone == "SSB" && phoneShown == 1 && data == "FT8" && rtty == 2 && modeNow() == "CW",
          "the mode: CW shown for CW (%ld); Phone puts SSB in New QSO (%s, shown %ld), Data FT8 (%s); RTTY typed shows Data (%ld); CW "
          "again (%s)",
          (long)cw, phone.c_str(), (long)phoneShown, data.c_str(), (long)rtty, modeNow().c_str());
    CHECK(allShown == 3 && allMode == "CW" && allSpots == 0 && cwSpots == 1,
          "the mode's All: lit (%ld), the Spots panel's every mode (its pop-up at %ld), New QSO's mode left (%s); CW sets the panel's "
          "CW (%ld)",
          (long)allShown, (long)allSpots, allMode.c_str(), (long)cwSpots);
    clickToolbarItem(window(), @"activation.toolbar.mode.all");  // the hunt's every mode again, as the parts after expect
    pump(0.3);

    // Spot Myself: dimmed, saying why, until an activation runs and New QSO has a frequency; then pota.app opens; not in Offline Mode.
    NSToolbarItem *spot = toolbarItem(window(), @"activation.toolbar.spotmyself");
    auto spotNow = [&] {
        [t validateVisibleItems];
        return std::string(spot.enabled ? "on: " : "off: ") + str(spot.toolTip);
    };
    // Park-to-Park: the hunt's tick, available only while an activation runs; a click ticks it (huntTicks), lit; again, unticks it.
    NSToolbarItemGroup *p2pGroup = nil;
    NSInteger p2pAt = -1;
    NSToolbarItem *p2p = toolbarItem(window(), @"activation.toolbar.p2p.button", &p2pGroup, &p2pAt);
    auto p2pNow = [&] {
        [t validateVisibleItems];
        return p2p && p2p.enabled;
    };
    auto p2pLit = [&] { return p2pGroup && p2pAt >= 0 && [p2pGroup isSelectedAtIndex:p2pAt]; };
    field(@"FREQ", @"");
    const std::string idle = spotNow();
    const bool p2pIdle = p2pNow();
    NSWindow *task = operatingaidspanel::startActivation();
    choose(kActivation);
    field(@"FREQ", @"");
    const std::string noFreq = spotNow();
    field(@"FREQ", @"14.062");
    const std::string ready = spotNow();
    const bool p2pActive = p2pNow();
    clickToolbarItem(window(), @"activation.toolbar.p2p.button");
    pump(0.3);
    const bool p2pTicked = iniValue("huntTicks").find("P2P") != std::string::npos && p2pLit();
    clickToolbarItem(window(), @"activation.toolbar.p2p.button");
    pump(0.3);
    const bool p2pUnticked = iniValue("huntTicks").find("P2P") == std::string::npos && !p2pLit();
    NSString *urlLog = [tmp stringByAppendingPathComponent:@"activation-urls.txt"];
    setenv("ADIFLINT_TEST_URL_LOG", urlLog.UTF8String, 1);
    clickToolbarItem(window(), @"activation.toolbar.spotmyself");
    pump(0.4);
    unsetenv("ADIFLINT_TEST_URL_LOG");
    NSString *opened = [NSString stringWithContentsOfFile:urlLog encoding:NSUTF8StringEncoding error:nil] ?: @"";
    {  // A contest running: its menu in the toolbar; Spot Myself still available, asking first. Cancel spots nothing; End Contest
       // and Spot ends the contest, takes its menu away, and spots (on 40m: 20m's spot was just opened, and isn't again for 10 minutes).
        [findButton(panelView(qso), @"Contest…") performClick:nil];
        pump(0.3);
        NSWindow *contestTask = windowTitled(@"Contest");
        NSPopUpButton *preset = contestTask ? (NSPopUpButton *)viewWithIdentifier(contestTask.contentView, @"contest.preset") : nil;
        [preset selectItemWithTitle:@"Serial numbers"];
        [preset sendAction:preset.action to:preset.target];
        [findButton(contestTask.contentView, @"Start") performClick:nil];
        pump(0.5);
        [contestTask orderOut:nil];
        NSMenuToolbarItem *contestItem = (NSMenuToolbarItem *)toolbarItem(window(), @"console.toolbar.contest");
        NSString *named = contestItem.menu.numberOfItems ? [contestItem.menu itemAtIndex:0].title : @"";
        NSString *status = ((NSTextField *)viewWithIdentifier(window().contentView, @"console.status")).stringValue ?: @"";
        const bool inStatus = named.length && [status containsString:named];  // the status bar names it too (New QSO's target)
        field(@"FREQ", @"7.062");  // the contest's start empties New QSO
        const bool menu = contestItem != nil;
        const std::string during = spotNow();
        NSString *log2 = [tmp stringByAppendingPathComponent:@"activation-urls-contest.txt"];
        setenv("ADIFLINT_TEST_URL_LOG", log2.UTF8String, 1);
        auto answer = [&](NSInteger button) {
            clickToolbarItem(window(), @"activation.toolbar.spotmyself");
            pump(0.4);
            NSWindow *question = window().attachedSheet;
            const bool asked = question && [question.identifier isEqualToString:@"spotmyself.contest"];
            NSString *ident = [NSString stringWithFormat:@"spotmyself.contest.%ld", (long)button];
            if (NSButton *b = question ? (NSButton *)viewWithIdentifier(question.contentView, ident) : nil) [b performClick:nil];
            else if (question) [window() endSheet:question];
            pump(0.5);
            return asked;
        };
        const bool askedCancel = answer(2);
        NSString *afterCancel = [NSString stringWithContentsOfFile:log2 encoding:NSUTF8StringEncoding error:nil] ?: @"";
        const bool askedEnd = answer(0);
        NSString *afterEnd = [NSString stringWithContentsOfFile:log2 encoding:NSUTF8StringEncoding error:nil] ?: @"";
        unsetenv("ADIFLINT_TEST_URL_LOG");
        const bool ended = iniValue("contestActive") != "1" && !toolbarItem(window(), @"console.toolbar.contest");
        CHECK(menu && inStatus && during.rfind("on: ", 0) == 0 && askedCancel && !afterCancel.length && askedEnd &&
                  [afterEnd hasPrefix:@"opened https://pota.app/"] && ended,
              "a contest running: its toolbar menu (%d), named in the status bar (%s: %s); Spot Myself available (%s), asking first "
              "(%d); Cancel spots nothing (%s); End Contest and Spot asked (%d), spots (%s), the contest ended and its menu gone (%d)",
              menu, str(named).c_str(), str(status).c_str(), during.c_str(), askedCancel, str(afterCancel).c_str(), askedEnd,
              str(afterEnd).c_str(), ended);
        field(@"FREQ", @"14.062");
    }
    run("Offline Mode");
    const std::string offline = spotNow();
    run("Offline Mode");
    operatingaidspanel::finishActivation(task);
    choose(kActivation);
    field(@"FREQ", @"");
    CHECK(idle.rfind("off: Spot yourself during a POTA activation", 0) == 0 &&
              noFreq == "off: Spot yourself once New QSO has your frequency (FREQ)." &&
              ready.rfind("on: Spot yourself at your park", 0) == 0 &&
              [opened hasPrefix:@"opened https://pota.app/"] && offline == "off: Not in Offline Mode.",
          "Spot Myself: %s; in an activation, %s; with FREQ, %s; clicked, pota.app (%s); in Offline Mode, %s", idle.c_str(), noFreq.c_str(),
          ready.c_str(), str([opened stringByTrimmingCharactersInSet:NSCharacterSet.newlineCharacterSet]).c_str(), offline.c_str());
    CHECK(p2p && !p2pIdle && p2pActive && p2pTicked && p2pUnticked,
          "Park-to-Park: dimmed with no activation (%d), available in one (%d); a click ticks the hunt's Park-to-Park, lit (%d); again, "
          "unticks it (%d)",
          !p2pIdle, p2pActive, p2pTicked, p2pUnticked);

    // Offline and Night: each turns its setting over, lit while on; the menu's command turns it back, and the button follows.
    NSToolbarItemGroup *switches = nil;
    NSInteger offlineAt = -1, nightAt = -1;
    toolbarItem(window(), @"activation.toolbar.offline", &switches, &offlineAt);
    toolbarItem(window(), @"activation.toolbar.night", nullptr, &nightAt);
    auto lit = [&](NSInteger at) { return switches && at >= 0 && [switches isSelectedAtIndex:at]; };
    clickToolbarItem(window(), @"activation.toolbar.offline");
    pump(0.3);
    const bool offlineOn = iniValue("offline") == "1" && lit(offlineAt);
    run("Offline Mode");
    const bool offlineOff = iniValue("offline") != "1" && !lit(offlineAt);
    clickToolbarItem(window(), @"activation.toolbar.night");
    pump(0.3);
    const bool nightOn = iniValue("nightMode") == "1" && lit(nightAt);
    run("Night Mode");
    const bool nightOff = iniValue("nightMode") != "1" && !lit(nightAt);
    CHECK(offlineOn && offlineOff && nightOn && nightOff,
          "Offline: on from its button, lit (%d), off from the menu, not lit (%d); Night the same (%d, %d)", offlineOn, offlineOff, nightOn,
          nightOff);

    // The Operating view's own mode toggle and Offline and Night, the same as these and each following the other; no Static Map
    // button there.
    choose(kConsole);
    NSToolbarItemGroup *opModes = (NSToolbarItemGroup *)toolbarItem(window(), @"console.toolbar.mode");
    const NSInteger opAll = opModes ? opModes.selectedIndex : -1;
    clickToolbarItem(window(), @"console.toolbar.mode.phone");
    waitUntil([&] { return modeNow() == "SSB"; }, 2);
    const std::string opPhone = modeNow();
    NSToolbarItemGroup *opSwitches = nil;
    NSInteger opOfflineAt = -1;
    toolbarItem(window(), @"console.toolbar.offline", &opSwitches, &opOfflineAt);
    clickToolbarItem(window(), @"console.toolbar.offline");
    pump(0.3);
    const bool opOffline = iniValue("offline") == "1" && opSwitches && opOfflineAt >= 0 && [opSwitches isSelectedAtIndex:opOfflineAt];
    run("Offline Mode");
    const bool opBack = iniValue("offline") != "1" && ![opSwitches isSelectedAtIndex:opOfflineAt];
    const bool noStaticMap = !toolbarItem(window(), @"console.toolbar.contactmap") && toolbarItem(window(), @"console.toolbar.qsodetails");
    choose(kActivation);
    const NSInteger followed = modes.selectedIndex;
    clickToolbarItem(window(), @"activation.toolbar.mode.all");  // the hunt's every mode again, as the parts after expect
    pump(0.3);
    CHECK(opAll == 3 && opPhone == "SSB" && followed == 1 && opOffline && opBack && noStaticMap,
          "the Operating view: its own mode toggle (All lit, %ld; Phone puts %s in New QSO, the Activation view's toggle then on Phone, "
          "%ld), its Offline (on and lit %d, off from the menu %d), and no Static Map button (%d)",
          (long)opAll, opPhone.c_str(), (long)followed, opOffline, opBack, noStaticMap);

    // The frames: the Log Table's button closes its frame; kept so in another view and in the ini; Restore Default Layout's five.
    const std::string five = panels();
    clickToolbarItem(window(), @"console.toolbar.logtable");
    pump(0.4);
    const std::string closed = panels();
    choose(kMap);
    choose(kActivation);
    const std::string kept = panels();
    const bool written = iniValue("consoleLayoutsAdjusted").find("\"activation\"") != std::string::npos;
    const bool restored = choose(layoutCommand(@"reset"));
    CHECK(five == "newqso qsodetails contactmap logtable spots" && closed == "newqso qsodetails contactmap spots" && kept == closed &&
              written && restored && panels() == five,
          "Activation's frames: the Log Table's button closes its frame (%s), kept in another view (%s) and in the ini (%d); Restore "
          "Default Layout, the five again (%s)",
          closed.c_str(), kept.c_str(), written, panels().c_str());
    [window() performClose:nil];
    pump(0.3);
}

// The commands: the plugin's menu's Views, ticked and with their keys as the window has them; and the commands that open a panel in the
// view that has it.
void commands() {
    LogOpen log;
    if (window().visible) [window() performClose:nil];
    pump(0.2);
    NSArray<NSString *> *const names = @[ @"World Map", @"Operating", @"Logbook", @"Activation" ];
    auto item = [&](NSUInteger i) {
        for (NSMenuItem *mi in pluginMenu.itemArray)
            if ([mi.title isEqualToString:names[i]]) return mi;
        return (NSMenuItem *)nil;
    };
    // The four items' ticks and keys: "- - - -" (none), "1 2 3 4" (Command and the digit), a tick before the one ticked.
    auto items = [&] {
        std::string out;
        for (NSUInteger i = 0; i < names.count; ++i) {
            NSMenuItem *mi = item(i);
            const bool command = mi.keyEquivalentModifierMask == NSEventModifierFlagCommand;
            out += std::string(i ? " " : "") + (mi.state == NSControlStateValueOn ? "✓" : "") +
                   (!mi.keyEquivalent.length ? "-" : (command ? "" : "?") + str(mi.keyEquivalent));
        }
        return out;
    };
    auto front = [&](bool on) {  // the window in front, or behind another, as AppKit tells it
        [NSNotificationCenter.defaultCenter postNotificationName:on ? NSWindowDidBecomeKeyNotification : NSWindowDidResignKeyNotification
                                                          object:window()];
    };
    const std::string closed = items();
    std::string wrong;
    for (int v : {kLog, kActivation, kMap, kConsole}) {
        runItem(names[(NSUInteger)v].UTF8String);
        pump(0.4);
        front(false);
        std::string want;
        for (int i = 0; i < 4; ++i) want += std::string(i ? " " : "") + (i == v ? "✓" : "") + "-";
        if (!window().visible || switcher().selectedSegment != v || items() != want)
            wrong += " " + str(names[(NSUInteger)v]) + ": " + std::to_string(switcher().selectedSegment) + ", " + items() + ";";
    }
    CHECK(closed == "- - - -" && wrong.empty(), "Views in the menu: the window closed, none ticked and no key (%s); each command opens its "
                                                "view, ticked (%s)", closed.c_str(), wrong.empty() ? "each" : wrong.c_str());
    front(true);
    const std::string keyed = items();
    front(false);
    const std::string behind = items();
    item(kLog).keyEquivalent = @"l";  // a shortcut of its own, as Keyboard Shortcuts gives it
    item(kLog).keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagControl;
    front(true);
    const std::string own = items();
    front(false);
    const std::string after = items();
    item(kLog).keyEquivalent = @"";
    front(true);
    [window() performClose:nil];
    pump(0.3);
    const std::string gone = items();
    CHECK(keyed == "1 ✓2 3 4" && behind == "- ✓- - -" && own == "1 ✓2 ?l 4" && after == "- ✓- ?l -" && gone == "- - - -",
          "the views' keys in the menu while the window is in front (%s) and not behind another (%s); a shortcut of its own stays (%s; %s); "
          "the window closed (%s)", keyed.c_str(), behind.c_str(), own.c_str(), after.c_str(), gone.c_str());

    // The commands that open a panel, from the window closed and from another view.
    auto onAir = [] { return ((NSSegmentedControl *)mapControl(@"map.workflow")).selectedSegment != 0; };
    for (int open = 0; open < 2; ++open) {
        std::string said;
        auto expect = [&](const char *name, int view, const std::string &holds) {
            if (!open && window().visible) [window() performClose:nil];
            if (open) choose(view == kActivation ? kMap : kActivation);
            pump(0.2);
            runItem(name);
            pump(0.5);
            if (!window().visible || switcher().selectedSegment != view || panels() != holds)
                said += std::string(" ") + name + ": " + std::to_string(switcher().selectedSegment) + ", " + panels() + ";";
        };
        expect("Map & Explorer...", kMap, "map");
        if (NSSegmentedControl *flow = (NSSegmentedControl *)mapControl(@"map.workflow")) {  // History
            flow.selectedSegment = 0;
            [flow sendAction:flow.action to:flow.target];
            pump(0.2);
        }
        if (onAir()) said += " still On the Air;";
        expect("On the Air Map...", kMap, "map");
        if (!onAir()) said += " On the Air Map... not On the Air;";
        expect("Log Table...", kLog, "logtable");
        expect("Spots & Hunting...", kConsole, "map spots aids newqso");
        expect("Start Logging", kConsole, "map newqso");
        CHECK(said.empty(), "the commands that open a panel, %s: each in the view that has it (%s)",
              open ? "from the Activation view" : "the window closed", said.empty() ? "each" : said.c_str());
    }
    // The Log Table in a window of its own: Log Table... takes it into the Logbook view.
    choose(layoutCommand(@"preset.all-in-one"));  // the Log Table in a frame of its own
    NSWindow *table = windowTitled(@"Log Table");
    const bool apart = openInNewWindow(table);
    runItem("Log Table...");
    pump(0.4);
    CHECK(apart && !table.visible && consoleOf(table) == window() && panels() == "logtable",
          "the Log Table in its own window (%d): Log Table... takes it into the Logbook view (%s)", apart, panels().c_str());
    choose(kConsole);
    choose(layoutCommand(@"preset.map-focus"));
    [window() performClose:nil];
    pump(0.3);
}

void views() {
    LogOpen open;
    if (window().visible) [window() performClose:nil];
    run("Start Logging");
    pump(0.4);
    choose(layoutCommand(@"reset"));  // Map Focus as it comes, whatever a part before left of it
    // Activation's five panels as they come: it keeps what was changed there (a part before closed the Log Table in it).
    choose(kActivation);
    choose(layoutCommand(@"reset"));
    choose(kConsole);

    // What each view shows.
    const std::string consoleItems = "views.switcher console.toolbar.layout console.toolbar.mode console.toolbar.switches "
                                     "console.toolbar.panels";
    const std::string mapItems = "views.switcher map.sidebar.toggle map.workflow map.mode map.solar map.bell map.find map.offline "
                                 "map.night map.list.toggle map.selected.toggle map.more";
    const struct {
        int view;
        std::string is;
    } all[] = {
        {kMap, "World Map — views.adi | map | " + mapItems + " | no status bar | none | 0"},
        {kLog, "Logbook — views.adi | logtable | views.switcher log.toolbar.log log.toolbar.import log.toolbar.export log.toolbar.enrich "
               "log.toolbar.send log.toolbar.tools log.toolbar.switches log.toolbar.panels | status bar | none | 2"},
        {kActivation, "Activation — views.adi | newqso qsodetails contactmap logtable spots | views.switcher activation.toolbar.mode "
                      "activation.toolbar.spotmyself activation.toolbar.p2p activation.toolbar.switches console.toolbar.panels | "
                      "status bar | menu | 3"},
        {kConsole, "Operating — views.adi | map newqso | " + consoleItems + " | status bar | menu | 1"}};
    CHECK(window().visible && shows() == all[3].is, "Start Logging: the Operating view, in its Map Focus layout (%s)", shows().c_str());
    CHECK(window().titleVisibility == NSWindowTitleHidden && switcher().segmentCount == 4 &&
              [[switcher() toolTipForSegment:2] isEqualToString:@"Logbook (⌘3)"],
          "the view switcher: four views in place of the title, each tooltip its shortcut (%s)",
          str([switcher() toolTipForSegment:2]).c_str());
    const NSRect frame = window().frame;
    for (const auto &v : all) {
        choose(v.view);
        CHECK(shows() == v.is && NSEqualRects(window().frame, frame), "the view switcher, segment %d: %s; the window where it was (%s)",
              v.view, shows().c_str(), NSStringFromRect(window().frame).UTF8String);
    }
    {  // The Operating view's panel buttons at its toolbar's trailing edge, after a flexible space and Offline and Night; nothing
       // centred.
        NSToolbar *t = window().toolbar;
        NSToolbarItemGroup *buttons = (NSToolbarItemGroup *)toolbarItem(window(), @"console.toolbar.panels");
        NSView *control = buttons.view;
        std::function<void(NSView *)> seek = [&](NSView *v) {  // AppKit gives the group no view: its segmented control, in the toolbar
            if (v == window().contentView) return;
            if (!control && [v isKindOfClass:NSSegmentedControl.class] && v != switcher() &&
                ((NSSegmentedControl *)v).segmentCount == (NSInteger)buttons.subitems.count)
                control = v;
            for (NSView *k in v.subviews) seek(k);
        };
        if (!control) seek(window().contentView.superview);
        const NSRect at = control.window == window() ? [control convertRect:control.bounds toView:nil] : NSZeroRect;
        const CGFloat gap = NSWidth(window().frame) - NSMaxX(at);
        bool centred = false;
        if (@available(macOS 13.0, *)) centred = t.centeredItemIdentifiers.count > 0;
        NSArray<NSString *> *ids = [t.items valueForKey:@"itemIdentifier"];
        CHECK(control && !centred && ids.count >= 3 && [ids.lastObject isEqualToString:@"console.toolbar.panels"] &&
                  [ids[ids.count - 2] isEqualToString:@"console.toolbar.switches"] &&
                  [ids[ids.count - 3] isEqualToString:NSToolbarFlexibleSpaceItemIdentifier] && gap >= 0 && gap < 40,
              "the Operating view's toolbar: its panel buttons at its trailing edge (%.0f points from it), after a flexible space and "
              "Offline and Night, nothing centred (%d)",
              gap, centred);
    }
    // Command-1 to Command-4, the keypad's digits and a French keyboard's (Shift) among them; no other key of theirs.
    std::string wrong;
    const NSEventModifierFlags cmd = NSEventModifierFlagCommand;
    for (auto [key, held, view] : {std::tuple{@"1", cmd, 0}, std::tuple{@"3", cmd | NSEventModifierFlagNumericPad, 1},
                                   std::tuple{@"4", cmd | NSEventModifierFlagShift, 2},
                                   std::tuple{@"2", cmd | NSEventModifierFlagCapsLock, 3}})
        if (!press(key, held) || shows() != all[view].is) wrong += std::string(" ") + key.UTF8String + ": " + shows();
    for (auto [key, held] : {std::pair{@"5", cmd}, std::pair{@"1", cmd | NSEventModifierFlagOption},
                             std::pair{@"1", (NSEventModifierFlags)0}})
        if (press(key, held) || shows() != all[3].is) wrong += std::string(" taken: ") + key.UTF8String;
    CHECK(wrong.empty(), "Command-1 to Command-4 choose the views (%s)", wrong.c_str());

    // A half-typed QSO: in another view and back, with what is typed, the keyboard where it was and its insertion point.
    NSWindow *qso = qsoWindow();
    for (int by : {kMap, kLog, kActivation}) {
        qsoControl(qso, @"CALL").stringValue = @"K7ABC";
        NSTextField *rst = qsoControl(qso, @"RST_RCVD");
        [window() makeFirstResponder:rst];
        rst.currentEditor.string = @"57";
        rst.currentEditor.selectedRange = NSMakeRange(1, 0);
        choose(by);
        const bool held = by == kActivation ? consoleOf(qso) == window() : !panelShown(qso);
        choose(kConsole);
        NSRange at = NSMakeRange(NSNotFound, 0);
        NSTextField *field = editing(&at);
        CHECK(held && consoleOf(qso) == window() && [qsoControl(qso, @"CALL").stringValue isEqualToString:@"K7ABC"] &&
                  [qsoControl(qso, @"RST_RCVD").stringValue isEqualToString:@"57"] && field == qsoControl(qso, @"RST_RCVD") &&
                  at.location == 1 && at.length == 0,
              "a half-typed QSO, the view %d and back: held as it was (%d; CALL %s, RST_RCVD %s), the keyboard in its field (%d) at %s",
              by, held, str(qsoControl(qso, @"CALL").stringValue).c_str(), str(qsoControl(qso, @"RST_RCVD").stringValue).c_str(),
              field == qsoControl(qso, @"RST_RCVD"), NSStringFromRange(at).UTF8String);
    }
    choose(layoutCommand(@"preset.all-in-one"));  // the Operating view with the Log Table in a frame of it
    choose(kLog);
    NSWindow *log = windowTitled(@"Log Table"), *map = windowIdentified(@"map.window"), *spots = windowTitled(@"Spots");
    const bool rows = window().firstResponder == findTable(panelView(log)), logStays = !closes(log);
    choose(kActivation);  // its frames changed as the Operating view's are
    CHECK(rows && logStays && closes(qso) && closes(log) && closes(spots),
          "the Logbook view: the keyboard in the table's rows (%d), no Close button for its panel (%d); Activation's panels' Close buttons "
          "(%d, %d, %d)",
          rows, logStays, closes(qso), closes(log), closes(spots));
    choose(kConsole);
    CHECK(closes(qso) && closes(log), "the Operating view: New QSO's and the Log Table's Close buttons again (%d, %d)", closes(qso),
          closes(log));

    // The Operating view's layout, changed, is as it was after another view.
    const bool closed = frameAction(log, @"frame.actions.close");
    const std::string changed = panels();
    choose(kLog);
    const std::string between = panels();
    choose(kConsole);
    CHECK(closed && changed == "map spots newqso" && between == "logtable" && panels() == changed,
          "the Log Table closed in Operating, shown in Logbook (%s), closed in Operating still (%s)", between.c_str(),
          panels().c_str());
    choose(layoutCommand(@"reset"));
    choose(layoutCommand(@"preset.map-focus"));  // Start Logging's again

    // Activation's frames sized: kept in another view and in the ini; Reset Panel Sizes as they come.
    choose(kActivation);
    const CGFloat was = NSWidth(frameOf(@"newqso").frame);
    dragDivider(90);
    const CGFloat wider = NSWidth(frameOf(@"newqso").frame);
    const bool written = iniValue("consoleLayoutsAdjusted").find("\"activation\"") != std::string::npos;
    choose(kMap);
    choose(kActivation);
    const CGFloat after = NSWidth(frameOf(@"newqso").frame);
    const bool reset = choose(command(nil, @"Reset Panel Sizes"));
    CHECK(std::fabs(wider - was - 90) < 2 && written && std::fabs(after - wider) < 2 && reset &&
              std::fabs(NSWidth(frameOf(@"newqso").frame) - was) < 2 &&
              iniValue("consoleLayoutsAdjusted").find("\"activation\"") == std::string::npos,
          "Activation's divider moved: New QSO %.0f wide, then %.0f, kept (%d; %.0f from another view), and as it came with Reset Panel "
          "Sizes (%d, %.0f)",
          was, wider, written, after, reset, NSWidth(frameOf(@"newqso").frame));

    // The Panels menu and Layout Options: a view that keeps its panels offers none of what would change the Operating view's.
    auto offered = [&] {
        std::string out;
        for (auto [name, mi] : {std::pair{"Map", command(@"org.nextpad.adiflint.panels.map")}, std::pair{"save", layoutCommand(@"save")},
                                std::pair{"sizes", command(nil, @"Reset Panel Sizes")},
                                std::pair{"layouts", layoutCommand(@"preset.spots-focus")}})
            if (mi.enabled) out += std::string(out.empty() ? "" : " ") + name;
        return out;
    };
    std::string inEach;
    for (int v : {kMap, kLog, kActivation, kConsole}) {
        choose(v);
        inEach += (inEach.empty() ? "" : "; ") + offered();
    }
    CHECK(inEach == "layouts; Map layouts; Map sizes layouts; Map save sizes layouts",
          "Hide Interactive Map, Save Layout As, Reset Panel Sizes and the layouts, in the World Map, Logbook, Activation and Operating "
          "views (%s)",
          inEach.c_str());
    choose(kMap);
    const bool chose = choose(layoutCommand(@"preset.spots-focus"));
    CHECK(chose && panels() == "map spots aids newqso" && switcher().selectedSegment == kConsole,
          "a layout chosen in the World Map view: the Operating view in it (%s)", shows().c_str());
    choose(layoutCommand(@"preset.map-focus"));

    // A panel in a window of its own: the Map, from World Map, leaves it for Operating, and World Map takes it back; one
    // the view doesn't hold opens in its own window, until a view that holds it is chosen.
    choose(kMap);
    const bool apart = choose(command(@"map.command.newwindow")) && map.visible && !consoleOf(map);
    const std::string without = shows();
    choose(kMap);
    CHECK(apart && without == "Operating — views.adi | newqso | " + consoleItems + " | status bar | menu | 1" &&
              shows() == all[0].is && !map.visible && consoleOf(map) == window(),
          "World Map, Open in New Window: the Map in its own window (%d), the one window in Operating (%s); World Map chosen: "
          "the Map in it again (%s)",
          apart, without.c_str(), shows().c_str());
    NSWindow *contact = showPanel(@"contactmap", @"Static Map");
    const bool beside = contact.visible && shows() == all[0].is;
    choose(kActivation);
    const bool taken = !contact.visible && consoleOf(contact) == window();
    choose(kConsole);
    CHECK(beside && taken && !panelShown(contact),
          "the Static Map shown in World Map: in its own window (%d), taken into Activation (%d), put away with it (%d)", beside, taken,
          !panelShown(contact));

    // The switcher and the title follow the language, and the title the document.
    setenv("ADIFLINT_TEST_HOST_LANGUAGE", "de", 1);
    [NSNotificationCenter.defaultCenter postNotificationName:@"NPPLocalizationChanged" object:nil];
    pump(0.3);
    std::string german = str(window().title);
    for (NSInteger i = 0; i < switcher().segmentCount; ++i) german += " " + str([switcher() labelForSegment:i]);
    unsetenv("ADIFLINT_TEST_HOST_LANGUAGE");
    [NSNotificationCenter.defaultCenter postNotificationName:@"NPPLocalizationChanged" object:nil];
    pump(0.3);
    H.path = "/tmp/other.adi";
    notify(NPPN_FILESAVED);
    pump(0.3);
    CHECK(german == "Betrieb — views.adi Weltkarte Betrieb Logbuch Aktivierung" &&
              [window().title isEqualToString:@"Operating — other.adi"],
          "the title and the switcher in German (%s), and the title of the document saved under another name (%s)", german.c_str(),
          str(window().title).c_str());

    // A document that isn't a log: Activation opens, New QSO's place waiting; New QSO on a log takes it.
    [window() performClose:nil];
    pump(0.3);
    H.doc = "Not a log\n";
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.6);
    run("Start Activation...");
    pump(0.4);
    const std::string waiting = panels();
    H.doc = "log\n<EOH>\n";
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    pump(0.6);
    run("New QSO...");
    pump(0.4);
    CHECK(waiting == "qsodetails contactmap logtable spots" && switcher().selectedSegment == kActivation &&
              panels() == "newqso qsodetails contactmap logtable spots",
          "Start Activation, the document no log: its view with New QSO's place waiting (%s), taken once it opens (%s)", waiting.c_str(),
          panels().c_str());
    [windowTitled(@"Start Activation") performClose:nil];
    [window() performClose:nil];
    pump(0.3);
    CHECK(!window().visible && !panelShown(qso) && !panelShown(map), "the one window closed, its panels with it");
}

// A logged QSO chosen in the Log Table: QSO Details and the Static Map show it, under a line naming it, until Back to New QSO or a
// new contact typed; several chosen, the first and how many more. Edit in QSO Panel: the QSO panel edits the record, what was typed
// kept aside; Save Changes writes the field changed as one undo step, Cancel nothing; either brings back what was typed.
void chosenQso() {
    LogOpen log;
    H.doc = "log\n<ADIF_VER:5>3.1.7\n<EOH>\n"
            "<CALL:4>W1AW<QSO_DATE:8>20261001<TIME_ON:4>1200<BAND:3>20m<MODE:2>CW<GRIDSQUARE:4>FN31<EOR>\n"
            "<CALL:5>K7BKV<QSO_DATE:8>20261002<TIME_ON:4>1504<BAND:3>40m<MODE:2>CW<GRIDSQUARE:6>CN87tv<NAME:3>Bob<EOR>\n";
    LogOpen::follow();
    if (window().visible) [window() performClose:nil];
    run("Start Logging");
    pump(0.4);
    choose(kActivation);
    choose(layoutCommand(@"reset"));
    NSWindow *qso = qsoWindow();
    auto field = [&](NSString *name, NSString *value) {  // a New QSO field, as typed
        NSTextField *f = qsoControl(qso, name);
        f.stringValue = value;
        [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:f];
        pump(0.4);
    };
    auto value = [&](NSString *name) { return str(qsoControl(qso, name).stringValue); };
    field(@"CALL", @"K1ABC");
    NSView *details = panelView(windowTitled(@"QSO Details"));
    NSTableView *lt = findTable(panelView(windowTitled(@"Log Table")));
    NSInteger callCol = -1;
    for (NSTableColumn *c in lt.tableColumns)
        if ([c.title isEqualToString:@"CALL"]) callCol = c.identifier.integerValue;
    auto rowOf = [&](NSString *call) -> NSInteger {
        for (NSInteger r = 0; lt && r < [lt.dataSource numberOfRowsInTableView:lt]; ++r)
            if ([cell(lt, r, [NSString stringWithFormat:@"%ld", (long)callCol]) isEqualToString:call]) return r;
        return -1;
    };
    auto pick = [&](NSArray<NSString *> *calls) {
        NSMutableIndexSet *rows = [NSMutableIndexSet indexSet];
        for (NSString *c in calls)
            if (rowOf(c) >= 0) [rows addIndex:(NSUInteger)rowOf(c)];
        [lt deselectAll:nil];
        [lt selectRowIndexes:rows byExtendingSelection:NO];
        pump(0.3);
    };
    auto headingNow = [&] { return str(((NSTextField *)viewWithIdentifier(details, @"qsodetails.chosen")).stringValue); };
    auto callShown = [&] { return str(((NSTextField *)viewWithIdentifier(details, @"qsodetails.call")).stringValue); };
    NSView *staticMap = nil;
    std::function<void(NSView *)> seek = [&](NSView *v) {
        if ([NSStringFromClass(v.class) isEqualToString:@"ADIFStaticMapView"]) staticMap = v;
        for (NSView *s in v.subviews) seek(s);
    };
    seek(panelView(windowTitled(@"Static Map")));

    pick(@[ @"K7BKV" ]);
    const std::string chosenHeading = headingNow(), chosenCall = callShown(), said = str(staticMap.accessibilityLabel);
    CHECK(chosenHeading == "Logged QSO #2: K7BKV, 2026-10-02 15:04" && chosenCall == "K7BKV" && value(@"CALL") == "K1ABC" &&
              said.rfind("Logged QSO #2: K7BKV", 0) == 0 && said.find("CN87tv") != std::string::npos &&
              viewWithIdentifier(details, @"qsodetails.back"),
          "a row chosen: QSO Details (%s, %s) and the Static Map (%s) show it, New QSO's K1ABC kept (%s)", chosenHeading.c_str(),
          chosenCall.c_str(), said.c_str(), value(@"CALL").c_str());
    [(NSButton *)viewWithIdentifier(details, @"qsodetails.back") performClick:nil];
    pump(0.3);
    CHECK(!viewWithIdentifier(details, @"qsodetails.chosen") && callShown() == "K1ABC" &&
              str(staticMap.accessibilityLabel).find("Logged QSO") == std::string::npos,
          "Back to New QSO: K1ABC again (%s; %s)", callShown().c_str(), str(staticMap.accessibilityLabel).c_str());
    pick(@[ @"K7BKV" ]);
    const bool again = headingNow().rfind("Logged QSO #2", 0) == 0;
    field(@"CALL", @"K1ABD");
    CHECK(again && !viewWithIdentifier(details, @"qsodetails.chosen") && callShown() == "K1ABD",
          "chosen again, then a new contact typed: QSO Details follows New QSO (%s)", callShown().c_str());
    pick(@[ @"W1AW", @"K7BKV" ]);
    CHECK(headingNow().find(", and 1 more") != std::string::npos, "two rows chosen: the first, and 1 more (%s)", headingNow().c_str());

    // Edit in QSO Panel, from the rows' menu with K7BKV chosen.
    pick(@[ @"K7BKV" ]);
    auto rowsMenu = [&]() {
        NSEvent *key = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
                                    windowNumber:lt.window.windowNumber context:nil characters:@"" charactersIgnoringModifiers:@""
                                       isARepeat:NO keyCode:0];
        [lt willOpenMenu:lt.menu withEvent:key];
        return lt.menu;
    };
    auto item = [](NSMenu *menu, NSString *title) -> NSMenuItem * {
        NSInteger i = [menu indexOfItemWithTitle:title];
        return i >= 0 ? [menu itemAtIndex:i] : nil;
    };
    auto perform = [](NSMenuItem *mi) {
        if (mi.menu) [mi.menu performActionForItemAtIndex:[mi.menu indexOfItem:mi]];
        pump(0.4);
    };
    NSMenu *menu = rowsMenu();
    NSMenuItem *edit = item(menu, @"Edit in QSO Panel"), *goTo = item(menu, @"Go to Record in the Editor");
    CHECK(edit.enabled && goTo.enabled, "the rows' menu: Edit in QSO Panel and Go to Record in the Editor, one row chosen");
    perform(edit);
    NSButton *logButton = findButton(panelView(qso), @"Save Changes");
    NSButton *cancel = (NSButton *)viewWithIdentifier(panelView(qso), @"qso.edit.cancel");
    const std::string editing = str(labelContaining(panelView(qso), @"Editing logged QSO") ?: @"");
    CHECK(value(@"CALL") == "K7BKV" && value(@"BAND") == "40m" && value(@"TIME_ON") == "1504" && logButton && cancel && !cancel.hidden &&
              editing == "Editing logged QSO #2: K7BKV, 2026-10-02 15:04" && labelContaining(panelView(qso), @"K1ABD, half typed"),
          "Edit in QSO Panel: the record's fields (%s %s %s), Save Changes and Cancel, the line saying so (%s), K1ABD kept aside",
          value(@"CALL").c_str(), value(@"BAND").c_str(), value(@"TIME_ON").c_str(), editing.c_str());
    const int undo = H.undoActions;
    field(@"BAND", @"30m");
    [logButton performClick:nil];
    pump(0.4);
    const bool written = H.doc.find("<CALL:5>K7BKV<QSO_DATE:8>20261002<TIME_ON:4>1504<BAND:3>30m") != std::string::npos;
    CHECK(written && H.undoActions == undo + 1 && value(@"CALL") == "K1ABD" && findButton(panelView(qso), @"Log QSO") &&
              cancel.hidden && labelContaining(panelView(qso), @"Record 2 saved: BAND changed (one undo step)."),
          "Save Changes: BAND written in one undo step (%s, %d), K1ABD back, Log QSO again", written ? "so" : "not", H.undoActions - undo);
    const std::string before = H.doc;
    pick(@[ @"K7BKV" ]);
    perform(item(rowsMenu(), @"Edit in QSO Panel"));
    field(@"BAND", @"17m");
    [cancel performClick:nil];
    pump(0.4);
    CHECK(H.doc == before && value(@"CALL") == "K1ABD" && cancel.hidden, "Cancel: nothing written, K1ABD back (%s)",
          value(@"CALL").c_str());

    // Show on World Map, from the rows' menu with K7BKV chosen: the World Map view, the Map in History with K7BKV listed in Selected;
    // then back to the Activation view.
    {
        pick(@[ @"K7BKV" ]);
        perform(item(rowsMenu(), @"Show on World Map"));
        pump(0.4);
        NSView *root = panelView(windowIdentified(@"map.window"));
        NSSegmentedControl *kind = (NSSegmentedControl *)viewWithIdentifier(root, @"map.list.kind");
        NSTableView *list = (NSTableView *)viewWithIdentifier(root, @"map.list.table");
        const std::string first = list.numberOfRows ? str(cell(list, 0, @"call")) : "none", workflow = iniValue("mapWorkflow");
        CHECK(switcher().selectedSegment == kMap && workflow != "1" && kind.selectedSegment == 0 && list.numberOfRows == 1 &&
                  first == "K7BKV",
              "Show on World Map: the World Map view (%ld), History (mapWorkflow \"%s\"), Selected (%ld) listing %ld: %s",
              (long)switcher().selectedSegment, workflow.c_str(), (long)kind.selectedSegment, (long)list.numberOfRows, first.c_str());
        choose(kActivation);
    }

    // World Map of These QSOs, from the rows' menu with two of three rows chosen: the World Map view with those two alone, listed in
    // Selected, under a tag that Clear names; the tag clicked, every QSO again. The log as it was after.
    {
        const std::string wasLog = H.doc;
        H.doc += "<CALL:5>JA1ZZZ<QSO_DATE:8>20261003<TIME_ON:4>0100<BAND:3>15m<MODE:3>FT8<GRIDSQUARE:4>PM95<EOR>\n";
        LogOpen::follow();
        pick(@[ @"W1AW", @"JA1ZZZ" ]);
        perform(item(rowsMenu(), @"World Map of These QSOs"));
        pump(0.4);
        NSView *root = panelView(windowIdentified(@"map.window"));
        NSTableView *list = (NSTableView *)viewWithIdentifier(root, @"map.list.table");
        NSButton *clear = (NSButton *)viewWithIdentifier(root, @"map.filter.clear");
        NSButton *tag = nil;
        NSMutableArray *buttons = [NSMutableArray array];
        collect(root, NSButton.class, buttons);
        for (NSButton *b in buttons)
            if ([b.identifier isEqualToString:@"map.chip"] && [b.title hasPrefix:@"These 2 QSOs"]) tag = b;
        std::string listed;
        for (NSInteger r = 0; r < list.numberOfRows; ++r) listed += " " + str(cell(list, r, @"call"));
        CHECK(switcher().selectedSegment == kMap && tag && [clear.toolTip containsString:@"These 2 QSOs"] && list.numberOfRows == 2 &&
                  listed.find("K7BKV") == std::string::npos,
              "World Map of These QSOs: the World Map view (%ld), a tag (%s), Clear naming it (%s), the two alone in Selected:%s",
              (long)switcher().selectedSegment, tag ? "shown" : "none", str(clear.toolTip).c_str(), listed.c_str());
        [tag performClick:nil];
        pump(0.4);
        bool tagGone = true;
        [buttons removeAllObjects];
        collect(root, NSButton.class, buttons);
        for (NSButton *b in buttons)
            if ([b.identifier isEqualToString:@"map.chip"] && [b.title hasPrefix:@"These"]) tagGone = false;
        CHECK(tagGone && ![clear.toolTip containsString:@"These"], "World Map of These QSOs: the tag clicked lets them go (%s)",
              str(clear.toolTip).c_str());
        choose(kActivation);
        H.doc = wasLog;
        LogOpen::follow();
    }

    // The Static Map's menu in its frame's ⋯ menu; Size moves the frame's place in its stack, kept as a dragged divider is.
    NSView *mapFrame = frameOf(@"contactmap");
    NSMenu *acts = [mapFrame respondsToSelector:@selector(actionsMenu)] ? [mapFrame performSelector:@selector(actionsMenu)] : nil;
    NSMenuItem *sizes = acts ? item(acts, @"Size") : nil;
    auto sized = [&](NSString *ident) {
        NSMenu *fresh = [mapFrame performSelector:@selector(actionsMenu)];
        NSMenu *in = item(fresh, @"Size").submenu;
        for (NSMenuItem *mi in in.itemArray)
            if ([mi.identifier isEqualToString:ident]) [in performActionForItemAtIndex:[in indexOfItem:mi]];
        pump(0.4);
        return NSHeight(staticMap.bounds);
    };
    CHECK(sizes.submenu.numberOfItems == 4 && item(acts, @"Show").submenu && item(acts, @"Overlays").submenu &&
              item(acts, @"Region").submenu && item(acts, @"Copy Map"),
          "the Static Map's frame's ⋯ menu: Size, Show, Overlays, Region and Copy Map");
    const CGFloat small = sized(@"staticmap.size.small"), medium = sized(@"staticmap.size.medium");
    choose(kLog);
    choose(kActivation);
    const CGFloat back = NSHeight(staticMap.bounds);
    sized(@"staticmap.size.fill");
    // Small: 180, or as low as its row goes (QSO Details beside it is at least 200 high).
    CHECK(small > 178 && small < 202 && std::abs(medium - 280) < 2 && std::abs(back - 280) < 3,
          "Size in a frame: Small and Medium move its divider (%.0f, %.0f), kept after another view (%.0f)", small, medium, back);
    choose(layoutCommand(@"reset"));
    field(@"CALL", @"");
    [window() performClose:nil];
    pump(0.3);
}

}  // namespace windowviews

// What the toolbar's panel buttons answer the window (ConsoleToolbar.h's ADIFPanelButtons), asked through the runtime.
@protocol PanelButtonsAsked
- (NSString *)panelAt:(NSEvent *)event control:(NSView *__autoreleasing *)control;
- (void)press:(NSString *)panel;
- (NSMenu *)menuForPanel:(NSString *)panel;
- (void)dragPanel:(NSString *)panel from:(NSView *)control event:(NSEvent *)event;
@end

// The panel buttons as the window sees them, a drag only noted: what a press on a button does, without a real drag session (one
// needs a mouse the window server tracks).
@interface PanelButtonsSpy : NSObject <PanelButtonsAsked>
@property(strong) id<PanelButtonsAsked> real;
@property(copy) NSString *dragged;
@property int presses;
@end

@implementation PanelButtonsSpy
- (NSString *)panelAt:(NSEvent *)event control:(NSView *__autoreleasing *)control { return [self.real panelAt:event control:control]; }
- (void)press:(NSString *)panel { ++self.presses, [self.real press:panel]; }
- (NSMenu *)menuForPanel:(NSString *)panel { return [self.real menuForPanel:panel]; }
- (void)dragPanel:(NSString *)panel from:(NSView *)control event:(NSEvent *)event { self.dragged = panel; }
@end

namespace windowviews {

// A panel's toolbar button dropped on a frame: near its bottom edge (below it) or in its middle (a tab there), as a frame's own drag;
// whether it took the drop.
static bool dropPanel(NSString *panel, NSView *onto, bool middle) {
    if (!onto) return false;
    FakeDrag *fake = [[FakeDrag alloc] init];
    fake.draggingPasteboard = [NSPasteboard pasteboardWithUniqueName];
    [fake.draggingPasteboard clearContents];
    [fake.draggingPasteboard setString:panel forType:@"org.nextpad.adiflint.panel"];
    NSRect body = [onto convertRect:onto.bounds toView:nil];
    fake.draggingLocation = middle ? NSMakePoint(NSMidX(body), NSMidY(body) - NSHeight(body) / 4)
                                   : NSMakePoint(NSMidX(body), NSMinY(body) + 6);
    id<NSDraggingInfo> info = (id<NSDraggingInfo>)(id)fake;
    const NSDragOperation op = [(id<NSDraggingDestination>)onto draggingUpdated:info];
    const bool took = op != NSDragOperationNone && [(id<NSDraggingDestination>)onto performDragOperation:info];
    [fake.draggingPasteboard releaseGlobally];
    pump(0.4);
    return took;
}

// A frame's place in the window.
static NSRect placed(NSString *panel) {
    NSView *f = frameOf(panel);
    return f ? [f convertRect:f.bounds toView:nil] : NSZeroRect;
}

// Place ▸'s item `ident` in a menu, filled as when it opens.
static NSMenuItem *placeItem(NSMenu *place, NSString *ident) {
    [place.delegate menuNeedsUpdate:place];
    for (NSMenuItem *mi in place.itemArray)
        if ([mi.identifier isEqualToString:ident]) return mi;
    return nil;
}

// Placing a panel: its toolbar button dropped on a frame goes beside it or into a tab there, and a shown one moves; onto its own frame,
// refused. Place ▸ in the Panels menu (Left of, Right of, Above, Below and In a Tab with each frame, dimmed in a view that keeps its
// panels) and in a button's own menu with Show or Hide. A press on a button: a click as before, a drag of a few points the panel's.
void placing() {
    LogOpen log;
    if (window().visible) [window() performClose:nil];
    run("Start Logging");
    pump(0.4);
    choose(kActivation);
    choose(layoutCommand(@"reset"));

    // Dropped: Clocks below the Log Table; Elmer in a tab with Spots; Elmer onto its own frame, refused; Clocks moved below QSO Details.
    const bool below = dropPanel(@"clocks", frameOf(@"logtable"), false);
    const NSRect clocks = placed(@"clocks"), table = placed(@"logtable");
    const bool underTable = NSMaxY(clocks) <= NSMinY(table) + 2 && NSMidX(clocks) > NSMinX(table) && NSMidX(clocks) < NSMaxX(table);
    const NSUInteger six = frames().count;
    const bool tabbed = dropPanel(@"aids", frameOf(@"spots"), true);
    const bool asTab = frameOf(@"aids") && !frameOf(@"spots") && frames().count == six;
    const bool onItself = dropPanel(@"aids", frameOf(@"aids"), true);
    const bool moved = dropPanel(@"clocks", frameOf(@"qsodetails"), false);
    const NSRect clocksNow = placed(@"clocks"), details = placed(@"qsodetails");
    const bool underDetails = NSMaxY(clocksNow) <= NSMinY(details) + 2 && NSMidX(clocksNow) > NSMinX(details) &&
                              NSMidX(clocksNow) < NSMaxX(details) && frames().count == six;
    CHECK(below && underTable && six == 6 && tabbed && asTab && !onItself && moved && underDetails,
          "a panel's button dropped: Clocks below the Log Table (%d, %d; %lu frames), Elmer in a tab with Spots (%d, %d), not onto its "
          "own frame (%d), Clocks moved below QSO Details (%d, %d): %s",
          below, underTable, (unsigned long)six, tabbed, asTab, onItself, moved, underDetails, panels().c_str());

    // Place ▸ in the Panels menu: Your Station right of New QSO; an item a way for each frame, none for the panel itself.
    NSMenu *place = command(@"org.nextpad.adiflint.place.station").submenu;
    NSMenuItem *right = placeItem(place, @"console.place.right.newqso");
    NSUInteger lefts = 0;
    for (NSMenuItem *mi in place.itemArray) lefts += [mi.identifier hasPrefix:@"console.place.left."];
    const std::string rightTitle = str(right.title);
    const bool chose = choose(right);
    const NSRect station = placed(@"station"), newQso = placed(@"newqso");
    const bool besideQso = chose && NSMinX(station) >= NSMaxX(newQso) - 2 && frames().count == six + 1;
    CHECK(lefts == six && rightTitle == "Right of QSO" && besideQso,
          "Place ▸ in the Panels menu: a Left of for each frame (%lu of %lu), \"%s\" puts Your Station right of the QSO panel (%d): %s",
          (unsigned long)lefts, (unsigned long)six, rightTitle.c_str(), besideQso, panels().c_str());

    // A button's own menu: Hide Log Table hides it; Place ▸ In a Tab with Elmer puts it there.
    id<PanelButtonsAsked> buttons = [window() valueForKey:@"panelButtons"];
    NSMenu *menu = [buttons menuForPanel:@"logtable"];
    NSMenuItem *hide = [menu itemWithTitle:@"Hide Log Table"];
    const bool hidden = [hide.identifier isEqualToString:@"console.toolbar.menu.show.logtable"] && choose(hide) && !frameOf(@"logtable");
    NSMenuItem *placeSub = nil;
    for (NSMenuItem *mi in menu.itemArray)
        if ([mi.identifier isEqualToString:@"console.toolbar.menu.place.logtable"]) placeSub = mi;
    const bool inTab = choose(placeItem(placeSub.submenu, @"console.place.tab.aids")) && frameOf(@"logtable") && !frameOf(@"aids");
    CHECK(hidden && placeSub && inTab, "a button's menu: Hide Log Table (%d), Place ▸ In a Tab with Elmer (%d): %s", hidden, inTab,
          panels().c_str());

    // In the World Map view, which keeps its panels: one dimmed line.
    choose(kMap);
    [place.delegate menuNeedsUpdate:place];
    const bool dimmed = place.numberOfItems == 1 && !place.itemArray.firstObject.enabled;
    choose(kActivation);
    CHECK(dimmed, "Place ▸ in the World Map view: one dimmed line (%ld)", (long)place.numberOfItems);

    // A press on QSO Details' button: given back as a click (its frame closes), carried off the button the panel's drag (no click).
    NSToolbarItemGroup *group = (NSToolbarItemGroup *)toolbarItem(window(), @"console.toolbar.panels");
    NSMutableArray *segs = [NSMutableArray array];
    collect(window().contentView.superview, NSSegmentedControl.class, segs);
    NSSegmentedControl *seg = nil;
    for (NSSegmentedControl *s in segs)
        if (s.segmentCount == (NSInteger)group.subitems.count && ![s isDescendantOf:window().contentView]) seg = s;
    NSInteger at = -1;
    for (NSInteger i = 0; i < (NSInteger)group.subitems.count; ++i)
        if ([group.subitems[i].itemIdentifier isEqualToString:@"console.toolbar.qsodetails"]) at = i;
    const NSPoint middle = seg ? NSMakePoint(NSWidth(seg.bounds) * (at + 0.5) / seg.segmentCount, NSMidY(seg.bounds)) : NSZeroPoint;
    const NSPoint where = seg && at >= 0 ? [seg convertPoint:middle toView:nil] : NSZeroPoint;
    auto mouse = [&](NSEventType type, NSPoint p) {
        return [NSEvent mouseEventWithType:type location:p modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime
                              windowNumber:window().windowNumber context:nil eventNumber:0 clickCount:1
                                  pressure:type == NSEventTypeLeftMouseUp ? 0 : 1];
    };
    NSView *control = nil;
    NSString *found = [buttons panelAt:mouse(NSEventTypeLeftMouseDown, where) control:&control];
    PanelButtonsSpy *spy = [[PanelButtonsSpy alloc] init];
    spy.real = buttons;
    [window() setValue:spy forKey:@"panelButtons"];
    // Released on the button: the click done by the window, once, and no release given back to AppKit, which sent no action for a
    // real press given back to it so (macOS 27.3; no press made here fails so).
    const bool shownBefore = frameOf(@"qsodetails") != nil;
    [NSApp postEvent:mouse(NSEventTypeLeftMouseUp, where) atStart:NO];
    [window() sendEvent:mouse(NSEventTypeLeftMouseDown, where)];
    NSEvent *back = [NSApp nextEventMatchingMask:NSEventMaskLeftMouseUp | NSEventMaskLeftMouseDragged untilDate:nil
                                          inMode:NSDefaultRunLoopMode dequeue:YES];
    pump(0.2);
    const bool clicked = shownBefore && !spy.dragged && !back && spy.presses == 1 && !frameOf(@"qsodetails");
    const bool shownNow = frameOf(@"qsodetails") != nil;
    // Any release of the first press still queued, taken: it would end the second as a click.
    while ([NSApp nextEventMatchingMask:NSEventMaskLeftMouseUp | NSEventMaskLeftMouseDragged untilDate:nil inMode:NSDefaultRunLoopMode
                                dequeue:YES]) {}
    [NSApp postEvent:mouse(NSEventTypeLeftMouseDragged, NSMakePoint(where.x, where.y - 60)) atStart:NO];
    [window() sendEvent:mouse(NSEventTypeLeftMouseDown, where)];
    pump(0.2);
    const std::string dragged = str(spy.dragged);
    const bool noClick = spy.presses == 1 && (frameOf(@"qsodetails") != nil) == shownNow;
    [window() setValue:buttons forKey:@"panelButtons"];
    CHECK(seg && [found isEqualToString:@"qsodetails"] && control == seg && clicked && dragged == "qsodetails" && noClick,
          "a press on QSO Details' button: found (%s), its click done once and not given back to AppKit (%d), a drag is the panel's (%s) and no click (%d)",
          str(found).c_str(), clicked, dragged.c_str(), noClick);

    choose(layoutCommand(@"reset"));
    [window() performClose:nil];
    pump(0.3);
}

#pragma mark - Real clicks

// A press at `at` (in the window), `moved` along before its release, through NSApp's queue and the window's sendEvent: as a mouse makes
// them; `clicks` 2, the second of a double-click. The window's class says it is key meanwhile: the harness is never the active
// application, and a control of a window that isn't key doesn't track a press.
static void realClick(NSPoint at, CGFloat moved = 0, NSInteger clicks = 1) { @autoreleasepool {
    if (NSEqualPoints(at, NSZeroPoint)) return;  // nothing found to click; at the window's corner AppKit would resize it, without end
    Class cls = window().class;
    Method method = class_getInstanceMethod(cls, @selector(isKeyWindow));
    IMP was = method_getImplementation(method);
    class_replaceMethod(cls, @selector(isKeyWindow), imp_implementationWithBlock(^BOOL(id) { return YES; }), method_getTypeEncoding(method));
    auto event = [&](NSEventType type, CGFloat along) {
        return [NSEvent mouseEventWithType:type location:NSMakePoint(at.x + along, at.y) modifierFlags:0
                                 timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:window().windowNumber context:nil
                               eventNumber:0 clickCount:clicks pressure:type == NSEventTypeLeftMouseUp ? 0 : 1];
    };
    NSEvent *drag = moved != 0 ? event(NSEventTypeLeftMouseDragged, moved) : nil, *up = event(NSEventTypeLeftMouseUp, moved);
    NSTimer *release = [NSTimer timerWithTimeInterval:0.05 repeats:NO block:^(NSTimer *) {
        if (drag) [NSApp postEvent:drag atStart:NO];
        [NSApp postEvent:up atStart:NO];
    }];
    [NSRunLoop.currentRunLoop addTimer:release forMode:NSRunLoopCommonModes];
    [NSRunLoop.currentRunLoop addTimer:release forMode:NSEventTrackingRunLoopMode];
    [NSApp postEvent:event(NSEventTypeLeftMouseDown, 0) atStart:YES];  // by the queue: AppKit asks for NSApp's currentEvent
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow:0.35];
    while (NSEvent *e = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:until inMode:NSDefaultRunLoopMode dequeue:YES]) @autoreleasepool {
        [NSApp sendEvent:e];
        [NSApp updateWindows];
    }
    class_replaceMethod(cls, @selector(isKeyWindow), was, method_getTypeEncoding(method));
} }

// The middle of a toolbar group's button `at`, in the window, as VoiceOver has its segment.
static NSPoint middleOf(NSToolbarItemGroup *group, NSInteger at) {
    NSMutableArray *segs = [NSMutableArray array];
    collect(window().contentView.superview, NSSegmentedControl.class, segs);
    for (NSSegmentedControl *s in segs) {
        NSArray *kids = s.cell.accessibilityChildren;
        if ([s isDescendantOf:window().contentView] || kids.count != group.subitems.count || at >= (NSInteger)kids.count) continue;
        if (![[kids[(NSUInteger)at] accessibilityLabel] isEqual:group.subitems[(NSUInteger)at].label]) continue;
        const NSRect r = [window() convertRectFromScreen:[kids[(NSUInteger)at] accessibilityFrame]];
        return NSMakePoint(NSMidX(r), NSMidY(r));
    }
    return NSZeroPoint;
}

// The window's toolbar pictured (snapshot leaves the title bar out), with ADIFLINT_SNAPSHOT_DIR.
static void pictureToolbar(const std::string &name) {
    const char *dir = getenv("ADIFLINT_SNAPSHOT_DIR");
    NSView *all = window().contentView.superview;
    if (!dir || !all) return;
    const NSRect top = NSMakeRect(0, all.flipped ? 0 : NSHeight(all.bounds) - 90, NSWidth(all.bounds), 90);
    NSBitmapImageRep *rep = [all bitmapImageRepForCachingDisplayInRect:top];
    [all cacheDisplayInRect:top toBitmapImageRep:rep];
    [[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:[NSString stringWithFormat:@"%s/%s.png", dir, name.c_str()]
                                                                           atomically:YES];
}

// The panels in windows of their own.
static std::string ownWindows() {
    std::string out;
    for (NSString *title in @[ @"Log Table", @"Spots", @"QSO Details", @"“Elmer” Operating Aids", @"Clocks", @"QSO" ])
        for (NSWindow *w in NSApp.windows)
            if (w.visible && w != window() && [w.title isEqualToString:title]) out += " " + str(title);
    return out;
}

void clicks() {
    LogOpen open;
    if (!window().visible) run("Start Logging");
    pump(0.5);
    choose(layoutCommand(@"reset"));

    // Every view: Offline and Night in its toolbar, one switch in all; each toolbar's items named under their symbols.
    std::string missing, unnamed;
    for (int v : {kMap, kConsole, kLog, kActivation}) {
        choose(v);
        pump(0.4);
        NSString *prefix = v == kMap ? @"map." : v == kConsole ? @"console.toolbar." : v == kLog ? @"log.toolbar." : @"activation.toolbar.";
        for (NSString *name in @[ @"offline", @"night" ])
            if (!toolbarItem(window(), [prefix stringByAppendingString:name])) missing += " " + str([prefix stringByAppendingString:name]);
        if (window().toolbar.displayMode != NSToolbarDisplayModeIconAndLabel) unnamed += " " + std::to_string(v);
        pictureToolbar("clicks-view-" + std::to_string(v));
    }
    CHECK(missing.empty() && unnamed.empty(), "Offline and Night in every view's toolbar (missing:%s), each toolbar's names shown (not in:%s)",
          missing.c_str(), unnamed.c_str());

    // The Logbook's Offline, clicked: on in the Operating view's too; clicked off there, off in the Logbook's.
    choose(kLog);
    NSToolbarItemGroup *switches = (NSToolbarItemGroup *)toolbarItem(window(), @"log.toolbar.switches");
    const std::string offlineWas = iniValue("offline");
    realClick(middleOf(switches, 0));
    const bool on = iniValue("offline") == "1" && [switches isSelectedAtIndex:0];
    choose(kConsole);
    pump(0.3);
    NSToolbarItemGroup *operating = (NSToolbarItemGroup *)toolbarItem(window(), @"console.toolbar.switches");
    const bool there = [operating isSelectedAtIndex:0];
    realClick(middleOf(operating, 0));
    const bool off = iniValue("offline") != "1" && ![operating isSelectedAtIndex:0] && ![switches isSelectedAtIndex:0];
    CHECK(on && there && off, "Offline clicked in the Logbook (on: %d), lit in Operating (%d), clicked off there (off in both: %d); it was \"%s\"",
          on, there, off, offlineWas.c_str());

    // Each panel's button in the Operating and Activation views: a click puts the panel in or out of the view's frames, never in a
    // window of its own, though the layout has no place for it; another click undoes it. Then the same with the pointer moved 6 points
    // within the button while held.
    for (int v : {kConsole, kActivation}) {
        choose(v);
        pump(0.4);
        NSToolbarItemGroup *group = (NSToolbarItemGroup *)toolbarItem(window(), @"console.toolbar.panels");
        std::string wrong;
        for (NSInteger i = 0; i < (NSInteger)group.subitems.count; ++i) {
            NSString *panel = [group.subitems[(NSUInteger)i].itemIdentifier substringFromIndex:@"console.toolbar.".length];
            const bool was = frameOf(panel) != nil;
            for (CGFloat moved : {0.0, 6.0}) {
                realClick(middleOf(group, i), moved);
                const bool turned = (frameOf(panel) != nil) != was && [group isSelectedAtIndex:i] != was && ownWindows().empty();
                if (getenv("ADIFLINT_SNAPSHOT_DIR") && moved == 0) snapshot(window(), ("clicks-" + std::to_string(v) + "-" + str(panel)).c_str());
                const std::string then = panels() + ownWindows();
                realClick(middleOf(group, i), moved);
                const bool back = (frameOf(panel) != nil) == was && [group isSelectedAtIndex:i] == was;
                if (!turned || !back) wrong += " " + str(panel) + (moved != 0 ? " (moved)" : "") + ": " + then + " then " + panels() + ";";
            }
        }
        CHECK(group && wrong.empty(), "view %d's panel buttons, clicked: each panel in or out of its frames, and back (not:%s)", v, wrong.c_str());
    }
    // Every panel at once, from Map Focus: all in frames.
    choose(kConsole);
    choose(layoutCommand(@"reset"));
    pump(0.3);
    NSToolbarItemGroup *group = (NSToolbarItemGroup *)toolbarItem(window(), @"console.toolbar.panels");
    for (NSInteger i = 0; i < (NSInteger)group.subitems.count; ++i)
        if (![group isSelectedAtIndex:i]) realClick(middleOf(group, i));
    if (getenv("ADIFLINT_SNAPSHOT_DIR")) snapshot(window(), "clicks-all");
    CHECK(frames().count == group.subitems.count + 1 && ownWindows().empty(), "every panel's button clicked on: the Map and %ld panels in frames (%s;%s)",
          (long)group.subitems.count, panels().c_str(), ownWindows().c_str());
    choose(layoutCommand(@"reset"));
    pump(0.3);

    // The Logbook's panel buttons, clicked.
    choose(kLog);
    pump(0.3);
    NSToolbarItemGroup *logPanels = (NSToolbarItemGroup *)toolbarItem(window(), @"log.toolbar.panels");
    std::string wrong;
    for (NSInteger i = 0; i < (NSInteger)logPanels.subitems.count; ++i) {
        const bool was = [logPanels isSelectedAtIndex:i];
        NSString *section = [@"table.panel." stringByAppendingString:[logPanels.subitems[(NSUInteger)i].itemIdentifier substringFromIndex:12]];
        realClick(middleOf(logPanels, i));
        NSView *v = viewWithIdentifier(window().contentView, section);
        const bool turned = [logPanels isSelectedAtIndex:i] != was && v && v.isHiddenOrHasHiddenAncestor == was;
        realClick(middleOf(logPanels, i));
        if (!turned || [logPanels isSelectedAtIndex:i] != was) wrong += " " + str(section);
    }
    // One of Map, Summary and Awards shows at a time: each took the Map's place, so the Map is put back for the parts after.
    if (logPanels && ![logPanels isSelectedAtIndex:1]) realClick(middleOf(logPanels, 1));
    CHECK(logPanels && wrong.empty(), "the Logbook's panel buttons, clicked: each panel shown or hidden, and back (not:%s)", wrong.c_str());

    // A QSO clicked is chosen; clicked again, in a cell that is edited too, none is; a double-click edits its cell.
    NSTableView *t = findTable(frameOf(@"logtable"));
    NSInteger callColumn = -1;
    for (NSInteger c = 0; c < t.numberOfColumns; ++c)
        if ([t.tableColumns[(NSUInteger)c].title isEqualToString:@"CALL"]) callColumn = c;
    [t deselectAll:nil];
    const NSRect cellRect = callColumn >= 0 && t.numberOfRows ? [t frameOfCellAtColumn:callColumn row:0] : NSZeroRect;
    const NSPoint cell = [t convertPoint:NSMakePoint(NSMidX(cellRect), NSMidY(cellRect)) toView:nil];
    auto editing = [&] { return [window().firstResponder isKindOfClass:NSTextView.class] && [(NSView *)window().firstResponder isDescendantOf:t]; };
    realClick(cell);
    const NSInteger first = t.numberOfSelectedRows;
    pump(0.7);  // past a double-click's interval
    realClick(cell);
    pump(0.7);
    const NSInteger second = t.numberOfSelectedRows;
    const bool edited = editing();
    realClick(cell);
    const NSInteger third = t.numberOfSelectedRows;
    pump(0.7);
    realClick(cell);
    realClick(cell, 0, 2);
    const bool doubled = editing() && t.numberOfSelectedRows == 1;
    [window() makeFirstResponder:t];
    [t deselectAll:nil];
    CHECK(first == 1 && second == 0 && !edited && third == 1 && doubled,
          "a QSO clicked in the Logbook: chosen (%ld), clicked again let go (%ld) and not edited (%d), again chosen (%ld); double-clicked, "
          "its cell edited (%d)", (long)first, (long)second, edited, (long)third, doubled);

    choose(kConsole);
    [window() performClose:nil];
    pump(0.3);
}

#pragma mark - The Logbook's toolbar

// A menu's items as it opens, by identifier.
static NSArray<NSMenuItem *> *itemsOf(NSMenu *menu) {
    [menu.delegate menuNeedsUpdate:menu];
    return menu.itemArray;
}

static NSMenuItem *itemIn(NSMenu *menu, NSString *ident, NSString *title = nil) {
    for (NSMenuItem *mi in itemsOf(menu))
        if ([mi.identifier isEqualToString:ident] && (!title || [mi.title isEqualToString:title])) return mi;
    return nil;
}

static void chooseIn(NSMenu *menu, NSMenuItem *mi) {
    if (mi) [menu performActionForItemAtIndex:[menu indexOfItem:mi]];
    pump(0.5);
}

void logbook() {
    LogOpen open;
    const std::vector<std::string> openWas = H.openFiles;
    if (!window().visible) run("Start Logging");
    pump(0.4);
    choose(kLog);

    // Its items: the view switcher, the Log pop-up, Import, Export, Enrich, Send, Log Tools, each its symbol over its name; the
    // person's to arrange.
    NSToolbar *t = window().toolbar;
    std::string labels;
    for (NSToolbarItem *item in t.items)
        if (item.label.length && ![item.itemIdentifier isEqualToString:@"views.switcher"])
            labels += (labels.empty() ? "" : ", ") + str(item.label);
    CHECK([t.identifier isEqualToString:@"log.view.toolbar"] && t.displayMode == NSToolbarDisplayModeIconAndLabel &&
              t.allowsUserCustomization && labels == "Log, Import, Export, Enrich, Send, Log Tools, Panels" && toolbarItem(window(), @"log.toolbar.switches"),
          "the Logbook's toolbar (%s): Icon and Text (%ld), customisable (%d): %s", str(t.identifier).c_str(), (long)t.displayMode,
          t.allowsUserCustomization, labels.c_str());

    // Its panels at the table's right, Details as it comes; in Activation's frame the column hides (QSO Details is a panel there).
    auto column = [&]() {
        NSView *v = viewWithIdentifier(window().contentView, @"table.panels");
        return v && !v.hidden && v.window;
    };
    const bool inLogbook = column();
    choose(kActivation);
    pump(0.3);
    const bool inActivation = column();
    choose(kLog);
    pump(0.3);
    CHECK(inLogbook && !inActivation && column(), "the Logbook's panels: shown in the Logbook view (%d), hidden in Activation's frame (%d)",
          inLogbook, inActivation);

    // The Log pop-up names the log; it lists the open logs (not other files), the log shown ticked; choosing one brings it to the front.
    NSString *other = [tmp stringByAppendingPathComponent:@"other.adi"];
    [@"other\n<EOH>\n<CALL:4>K1AB<QSO_DATE:8>20261002<TIME_ON:4>1300<EOR>\n" writeToFile:other atomically:YES encoding:NSUTF8StringEncoding
                                                                                   error:nil];
    H.openFiles = {str(other), "/tmp/notes.txt"};
    NSPopUpButton *pop = (NSPopUpButton *)toolbarItem(window(), @"log.toolbar.log").view;
    {  // Recent Logs emptied of the logs the parts before showed
        NSMenu *recentWas = itemIn(pop.menu, @"log.log.recent").submenu;
        for (NSMenuItem *mi in recentWas.itemArray)
            if ([mi.identifier isEqualToString:@"log.log.recent.clear"] && mi.enabled)
                [recentWas performActionForItemAtIndex:[recentWas indexOfItem:mi]];
    }
    std::string openLogs;
    for (NSMenuItem *mi in itemsOf(pop.menu))
        if ([mi.identifier isEqualToString:@"log.log.open"])
            openLogs += (openLogs.empty() ? "" : ", ") + str(mi.title) + (mi.state == NSControlStateValueOn ? " (ticked)" : "");
    const std::string named = str([pop itemAtIndex:0].title);
    chooseIn(pop.menu, itemIn(pop.menu, @"log.log.open", @"other.adi"));
    CHECK(named == "views.adi" && openLogs == "views.adi (ticked), other.adi" && !H.opened.empty() && H.opened.back() == str(other),
          "the Log pop-up names the log (%s), lists the open logs (%s), and brings one to the front (%s)", named.c_str(),
          openLogs.c_str(), H.opened.empty() ? "none" : H.opened.back().c_str());

    // Recent: a log the table showed that isn't open now; Clear Menu empties it.
    H.path = "/tmp/views.adi";
    H.openFiles = {};
    LogOpen::follow();
    NSMenuItem *recent = itemIn(pop.menu, @"log.log.recent");
    std::string recents;
    for (NSMenuItem *mi in recent.submenu.itemArray)
        if ([mi.identifier isEqualToString:@"log.log.recent.file"]) recents += (recents.empty() ? "" : ", ") + str(mi.title);
    NSMenuItem *clear = nil;
    for (NSMenuItem *mi in recent.submenu.itemArray)
        if ([mi.identifier isEqualToString:@"log.log.recent.clear"]) clear = mi;
    if (clear) [recent.submenu performActionForItemAtIndex:[recent.submenu indexOfItem:clear]];
    pump(0.2);
    CHECK(recent.enabled && recents == "other.adi" && clear && iniValue("tableRecent").empty(),
          "the Log pop-up's Recent Logs: %s; Clear Menu empties it (%s)", recents.c_str(), iniValue("tableRecent").c_str());

    // A local logbook: listed with its QSOs, opened as a read-only copy, and named as one.
    NSString *dbFile = [tmp stringByAppendingPathComponent:@"ADIFLint.sqlite"];
    adif::db::Database db;
    std::string error;
    long long book = db.open(dbFile.UTF8String, &error) ? db.createLogbook("Field Day", "W9BEN", "2026-12-26T00:00:00Z", &error) : -1;
    if (book > 0)
        db.addQsos(book, {{{"CALL", "K9XX"}, {"QSO_DATE", "20261226"}, {"TIME_ON", "1500"}, {"BAND", "40m"}, {"MODE", "SSB"}}}, "test",
                   "2026-12-26T00:00:00Z", &error);
    db.close();
    [NSNotificationCenter.defaultCenter postNotificationName:@"ADIFDatabaseChanged" object:nil];
    NSMenuItem *local = itemIn(pop.menu, @"log.log.local");
    const std::string localTitle = str(local.title);
    chooseIn(pop.menu, local);
    pump(0.4);
    NSString *copy = [[tmp stringByAppendingPathComponent:@"Local Logbooks"] stringByAppendingPathComponent:@"Field Day.adi"];
    NSDictionary *attrs = [NSFileManager.defaultManager attributesOfItemAtPath:copy error:nil];
    const bool readOnly = H.readOnly && [attrs[NSFilePosixPermissions] integerValue] == 0444;
    const std::string namedNow = str([pop itemAtIndex:0].title);
    CHECK(book > 0 && localTitle == "Field Day (1 QSO)" && H.path == str(copy) && H.doc.find("<CALL:4>K9XX") != std::string::npos &&
              readOnly && namedNow == "Local: Field Day",
          "a local logbook (%s): opened as its copy (%s), read-only (%d), named %s", localTitle.c_str(), H.path.c_str(), readOnly,
          namedNow.c_str());
    if (db.open(dbFile.UTF8String, &error)) db.deleteLogbook(book, &error);
    db.close();
    [NSNotificationCenter.defaultCenter postNotificationName:@"ADIFDatabaseChanged" object:nil];
    H.readOnly = false;
    [NSFileManager.defaultManager removeItemAtPath:copy error:nil];
    H.path = "/tmp/views.adi";
    H.doc = "log\n<ADIF_VER:5>3.1.7\n<EOH>\n"
            "<CALL:4>W1AW<QSO_DATE:8>20261001<TIME_ON:4>1200<BAND:3>20m<MODE:2>CW<GRIDSQUARE:4>FN31<EOR>\n";
    LogOpen::follow();

    // Log Tools: Bulk Edit names the rows chosen, else the whole log's; Import and Export list their windows, Export the QSOs shown
    // first.
    NSMenu *tools = ((NSMenuToolbarItem *)toolbarItem(window(), @"log.toolbar.tools")).menu;
    NSTableView *lt = findTable(frameOf(@"logtable"));
    [lt selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
    pump(0.2);
    const std::string one = str(itemIn(tools, @"log.tools.bulk").title);
    [lt deselectAll:nil];
    pump(0.2);
    const std::string none = str(itemIn(tools, @"log.tools.bulk").title);
    std::string toolIds;
    for (NSMenuItem *mi in itemsOf(tools))
        if ([mi.identifier hasPrefix:@"log.tools."]) toolIds += (toolIds.empty() ? "" : " ") + str([mi.identifier substringFromIndex:10]);
    NSMenu *imports = ((NSMenuToolbarItem *)toolbarItem(window(), @"log.toolbar.import")).menu;
    NSMenu *exports = ((NSMenuToolbarItem *)toolbarItem(window(), @"log.toolbar.export")).menu;
    NSInteger importCount = 0, exportCount = 0;
    for (NSMenuItem *mi in itemsOf(imports)) importCount += [mi.identifier hasPrefix:@"log.import."];
    for (NSMenuItem *mi in itemsOf(exports)) exportCount += [mi.identifier hasPrefix:@"log.export."];
    CHECK(one == "Bulk Edit 1 Row…" && none == "Bulk Edit…" &&
              toolIds == "check incomplete renumber bulk shift dupes organize merge uploads lengths" &&
              importCount == 9 && exportCount == 8 && [exports.itemArray.firstObject.identifier isEqualToString:@"log.export.shown.csv"],
          "Log Tools: %s, then %s (%s); Import lists %ld, Export %ld (first %s)", one.c_str(), none.c_str(), toolIds.c_str(),
          (long)importCount, (long)exportCount, str(exports.itemArray.firstObject.identifier).c_str());

    // Its own window has the same items, without the view switcher, as they come.
    NSWindow *own = windowTitled(@"Log Table");
    NSArray *ownItems = [own.toolbar.items valueForKey:@"itemIdentifier"];
    CHECK([own.toolbar.identifier isEqualToString:@"log.window.toolbar"] && !own.toolbar.allowsUserCustomization &&
              ![ownItems containsObject:@"views.switcher"] && [ownItems containsObject:@"log.toolbar.tools"],
          "the Log Table's own window: its toolbar (%s) without the view switcher (%s)", str(own.toolbar.identifier).c_str(),
          str([ownItems componentsJoinedByString:@" "]).c_str());

    H.openFiles = openWas;
    [NSFileManager.defaultManager removeItemAtPath:other error:nil];
    choose(kConsole);
    [window() performClose:nil];
    pump(0.3);
}

}  // namespace windowviews
