// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The panel table's checks (PanelTable.mm, through Windowing/Panels.h). panels(): the layouts' panel ids, the Panels menu and the
// console's frame menu agree, and each panel shows from its Panels menu item and hides again. commands(): every command that shows,
// hides, moves or arranges a panel, each followed by one check that every panel says the same in every place that shows it
// (panelStates() reads the places, disagreements() compares them), but the known exceptions; after them all, one check that every
// window host and console frame said its entry's id (noteIds()), and one that every place naming a panel said its entry's title
// (noteTitles()). Last among the panels' checks in the full run; each part leaves every panel as it found it. titles(): that last check
// in the language report's run, once in each table's language.
//
// Modes:    panels() and commands() the full run's; titles() the language report's (ADIFLINT_TEST_LANG_REPORT).
// See:      docs/WINDOWING_ARCHITECTURE.md, 10.6 "Adding a surface" and 10.7 "Keeping it so".

#import "Harness.h"
#import "Parts.h"

namespace paneltable {

namespace {

#pragma mark - Known exceptions

// Where the plugin disagrees with itself, each exactly: the command as the checks name it, the panel, the places that disagree (as
// disagreements() names them) and why. The check after that command expects exactly these and fails on any other, and on one listed
// here that doesn't happen, so a fix removes its line; a command commands() runs more than once must disagree so each time. The list
// is empty: every command checked leaves every panel the same in every place.
struct KnownException {
    const char *command, *panel, *places, *why;
};
const std::vector<KnownException> kKnown = {};

#pragma mark - The Panels menu

NSString *const kPanelPrefix = @"org.nextpad.adiflint.panels.";

// The Panels menu (org.nextpad.adiflint.menu.panels), as the plugin built it into the menu bar.
NSMenu *panelsMenu() {
    NSMenuItem *panelsItem = nil;
    std::function<void(NSMenu *)> seekPanels = [&](NSMenu *m) {
        for (NSMenuItem *mi in m.itemArray) {
            if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.menu.panels"]) panelsItem = mi;
            if (mi.submenu) seekPanels(mi.submenu);
        }
    };
    seekPanels(NSApp.mainMenu);
    return panelsItem.submenu;
}

// The Panels menu as it opens: each panel's id and item ("Show Clocks", or "Hide Clocks" while it shows).
std::vector<std::pair<std::string, NSMenuItem *>> entries() {
    NSMenu *menu = panelsMenu();
    [menu.delegate menuNeedsUpdate:menu];
    std::vector<std::pair<std::string, NSMenuItem *>> out;
    for (NSMenuItem *mi in menu.itemArray)
        if ([mi.identifier hasPrefix:kPanelPrefix]) out.push_back({[mi.identifier substringFromIndex:kPanelPrefix.length].UTF8String, mi});
    return out;
}

// A Panels menu item's panel, less "Show " or "Hide ".
NSString *nameOf(NSMenuItem *mi) { return mi.title.length > 5 ? [mi.title substringFromIndex:5] : @""; }

// Whether each panel shows, as its Panels menu item says (Hide while it shows).
std::map<std::string, bool> states() {
    std::map<std::string, bool> out;
    for (const auto &[id, mi] : entries()) out[id] = [mi.title hasPrefix:@"Hide "];
    return out;
}

// A panel's Panels menu item chosen, as a click does; then the run loop run for `wait` seconds (commands() waits for what follows instead).
void choose(const std::string &id, double wait = 0.3) {
    NSMenu *menu = panelsMenu();
    for (const auto &[pid, mi] : entries())
        if (pid == id) [menu performActionForItemAtIndex:[menu indexOfItem:mi]];
    pump(wait);
}

// Whether a window is a window host whose panel's id (WindowHost.h) is `id`.
bool hostOf(NSWindow *w, const std::string &id) {
    return [w respondsToSelector:NSSelectorFromString(@"panelId")] && [[w valueForKey:@"panelId"] isEqual:@(id.c_str())];
}

// The window of a panel's own (its window host, by the panel's id), shown or not; nil until it is first made.
NSWindow *ownWindow(const std::string &id) {
    for (NSWindow *w in NSApp.windows)
        if (hostOf(w, id)) return w;
    return nil;
}

// Whether a panel's own window (by the panel's id) shows.
bool windowShows(const std::string &id) {
    for (NSWindow *w in NSApp.windows)
        if (hostOf(w, id) && w.visible) return true;
    return false;
}

#pragma mark - What each place says

NSWindow *consoleWindow() { return windowIdentified(@"console.window"); }

// The console's window is in a view that keeps its panels: World Map, Logbook or Activation (its switcher's Operating is the second).
bool fixedView() {
    for (NSToolbarItem *item in consoleWindow().toolbar.items)
        if ([item.itemIdentifier isEqualToString:@"views.switcher"]) return ((NSSegmentedControl *)item.view).selectedSegment != 1;
    return false;
}

// Layout Options (its items org.nextpad.adiflint.layouts.*), as it opens.
NSMenu *optionsMenu() {
    NSMenu *found = nil;
    std::function<void(NSMenu *)> seek = [&](NSMenu *m) {
        for (NSMenuItem *mi in m.itemArray) {
            if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.layouts.standard"]) found = m;
            if (mi.submenu && !found) seek(mi.submenu);
        }
    };
    seek(NSApp.mainMenu);
    [found.delegate menuNeedsUpdate:found];
    return found;
}

// Layout Options' Visible Panels items, by panel: each one's item, ticked while its panel is in the console.
std::map<std::string, NSMenuItem *> visiblePanels() {
    std::map<std::string, NSMenuItem *> out;
    for (NSMenuItem *mi in optionsMenu().itemArray)
        if (mi.action == NSSelectorFromString(@"frameToggled:")) out[mi.title.UTF8String] = mi;
    return out;
}

// The console's frames while it shows, in its order (left to right, top to bottom).
std::vector<NSView *> frames() {
    std::vector<NSView *> out;
    NSWindow *console = consoleWindow();
    if (!console.visible) return out;
    std::function<void(NSView *)> walk = [&](NSView *v) {
        if ([NSStringFromClass(v.class) isEqualToString:@"ADIFConsoleFrame"]) out.push_back(v);
        else
            for (NSView *k in v.subviews) walk(k);
    };
    walk(console.contentView);
    return out;
}

// A frame's header: its menu of what it shows, its tabs, its actions menu (⋯) and its close button, and the title beside them; in a view
// that keeps its panels (Console.h), the panel's name in place of them all.
struct Header {
    NSPopUpButton *contents = nil, *actions = nil;
    NSSegmentedControl *tabs = nil;
    NSButton *close = nil;
    NSTextField *title = nil, *name = nil;
    NSView *view = nil;
    bool fixed() const { return name && !name.hidden; }
};
Header headerOf(NSView *frame) {
    Header h;
    for (NSView *k in frame.subviews)
        if ([NSStringFromClass(k.class) isEqualToString:@"ADIFConsoleHeader"]) h.view = k;
    for (NSView *v in h.view.subviews) {  // its menu of what it shows by its kind, whatever the language: the pop-up that isn't ⋯
        if ([v.identifier isEqualToString:@"frame.actions"]) h.actions = (NSPopUpButton *)v;
        else if ([v isKindOfClass:NSPopUpButton.class]) h.contents = (NSPopUpButton *)v;
        else if ([v.identifier isEqualToString:@"frame.tabs"]) h.tabs = (NSSegmentedControl *)v;
        else if ([v isKindOfClass:NSButton.class] && ((NSButton *)v).action == NSSelectorFromString(@"closePressed:")) h.close = (NSButton *)v;
        else if ([v isKindOfClass:NSTextField.class]) ([v.identifier isEqualToString:@"frame.name"] ? h.name : h.title) = (NSTextField *)v;
    }
    return h;
}

// What a frame says of the panels it holds, from each of its parts: its record (the panels it holds, as tabs, and the one in front),
// its header (its menu's choice, or its tabs and the one chosen; in a view that keeps its panels, the name alone, and whether any of the
// rest shows), its actions menu (Close and Move {panel} to Its Own Frame, and the panels Add Tab offers), and its close button's tooltip.
struct FrameSays {
    NSView *view = nil;
    int number = 0;  // its place in the console, from 1
    std::vector<std::string> holds, header;
    std::string front, headerFront, menuClose, menuMove, closeTip;
    std::string frontId;  // its record's panel in front, by id (the panel table's ids' check)
    bool tabbed = false, fixed = false, offers = false;
    std::set<std::string> addable;
};
FrameSays frameSays(NSView *frame) {
    FrameSays f;
    f.view = frame;
    f.number = [[frame valueForKey:@"index"] intValue] + 1;
    Header h = headerOf(frame);
    std::map<std::string, std::string> named;  // the panels by id ("" Empty), as the header's menu names them
    for (NSMenuItem *mi in h.contents.itemArray) named[[mi.representedObject UTF8String] ?: ""] = mi.title.UTF8String;
    for (NSString *panel in [frame valueForKey:@"panels"]) f.holds.push_back(named[panel.UTF8String]);
    f.frontId = [[frame valueForKey:@"front"] UTF8String] ?: "";
    f.front = named[f.frontId];
    f.tabbed = h.tabs && !h.tabs.hidden;
    f.fixed = h.fixed();
    f.offers = f.tabbed || !h.contents.hidden || !h.actions.hidden || !h.close.hidden;
    if (f.fixed) {
        f.headerFront = h.name.stringValue.UTF8String;
        f.header.push_back(f.headerFront);
    } else if (f.tabbed) {
        for (NSInteger i = 0; i < h.tabs.segmentCount; ++i) f.header.push_back([h.tabs labelForSegment:i].UTF8String ?: "");
        if (h.tabs.selectedSegment >= 0) f.headerFront = [h.tabs labelForSegment:h.tabs.selectedSegment].UTF8String ?: "";
    } else if (h.contents && !h.contents.hidden) {
        f.headerFront = h.contents.titleOfSelectedItem.UTF8String ?: "";
        f.header.push_back(f.headerFront);
    }
    [h.actions.menu.delegate menuNeedsUpdate:h.actions.menu];
    for (NSMenuItem *mi in h.actions.menu.itemArray) {
        NSString *t = mi.title;
        if ([mi.identifier isEqualToString:@"frame.actions.close"] && [t hasPrefix:@"Close "]) f.menuClose = [t substringFromIndex:6].UTF8String;
        if ([mi.identifier isEqualToString:@"frame.actions.split"] && [t hasPrefix:@"Move "] && [t hasSuffix:@" to Its Own Frame"])
            f.menuMove = [t substringWithRange:NSMakeRange(5, t.length - 5 - 17)].UTF8String;
        if ([mi.identifier isEqualToString:@"frame.actions.addtab"])
            for (NSMenuItem *add in mi.submenu.itemArray) f.addable.insert(add.title.UTF8String);
    }
    f.closeTip = h.close.toolTip.UTF8String ?: "";
    return f;
}

// The Settings section a panel is, by its id (Settings/SectionPanels.mm): its group, and a control of the section that goes into the
// panel while it shows.
const std::map<std::string, std::pair<NSString *, NSString *>> kSections = {
    {"spotsources", {@"settings.spots", @"settings.spots.spothole"}},
    {"station", {@"settings.station", @"settings.station.call"}},
};

// What each place that shows a panel says of it.
struct PanelSays {
    std::string id, name;
    bool menuHide = false;        // the Panels menu says Hide
    NSWindow *own = nil;          // its own window (nil until made)
    bool ownVisible = false;
    std::vector<int> frames;      // the frames of the visible console holding it (as their records say), by number
    bool front = false;           // in front in the frame holding it
    NSViewController *vc = nil;   // its view controller (its host's content), once seen
    bool vcInOwn = false, vcInConsole = false;  // its own window's content view controller; a child of the console window's
    NSWindow *viewWindow = nil;   // the window its view is in
    int viewFrame = 0;            // the frame whose body holds its view (0 none)
    int button = -1;              // the Map's More ▸ Panels item for it: -1 none, else Hide (1) or Show (0)
    int consoleButton = -1;       // the console's toolbar button for it (once the console was made): -1 none, else lit (1) or not (0)
    int tick = -1;                // Layout Options' tick, while the console shows
    int link = -1;                // New QSO's View Contact Details (QSO Details' only): shown (1) or hidden (0)
    int section = -1, note = -1;  // a Settings section's: its controls in the panel (1); Settings' note that it is in a panel (1)
    // For the ids' check: the window host its module made, found by its title (the entry's name), not by its id; the id it says; and
    // the id the frame whose body shows its view says is in front.
    NSWindow *titled = nil;
    std::string titledId, titledFrameId;
    bool titledInFrame = false;
    bool inConsole() const { return !frames.empty(); }
    bool shown() const { return ownVisible || inConsole(); }
};

// Everything at once: the console, each panel, each frame, and the Map's panes (its buttons, the panes, Focus Map).
struct Said {
    bool console = false;
    std::vector<PanelSays> panels;
    std::vector<FrameSays> frames;
    bool mapMade = false;
    int paneOn[3] = {0, 0, 0}, paneShown[3] = {0, 0, 0}, focus = 0;
};

// The console's toolbar button for a panel (console.toolbar.<id>, Windowing/ConsoleToolbar.h): lit (1) or not (0), -1 none (the console
// not made yet, or no button for that panel).
int consoleState(const std::string &id) {
    NSToolbarItemGroup *group = nil;
    NSInteger at = -1;
    NSWindow *console = consoleWindow();
    if (!console || !toolbarItem(console, [@"console.toolbar." stringByAppendingString:@(id.c_str())], &group, &at) || !group) return -1;
    return [group isSelectedAtIndex:at];
}

// Each panel's view controller, once seen: its host's content, the same for the run.
std::map<std::string, NSViewController *> &controllers() {
    static std::map<std::string, NSViewController *> seen;
    return seen;
}

// The Map's More ▸ Panels in its own window's toolbar, as it is when it opens: there while the Map is in a frame too (the toolbar
// stays with the window), though only the window's toolbar shows it; nil before the Map is made.
NSMenu *mapPanelsMenu() {
    NSMenuToolbarItem *more = (NSMenuToolbarItem *)toolbarItem(windowIdentified(@"map.window"), @"map.more");
    if (![more isKindOfClass:NSMenuToolbarItem.class]) return nil;
    for (NSMenuItem *mi in more.menu.itemArray)
        if ([mi.identifier isEqualToString:@"map.more.panels"]) {
            [mi.submenu.delegate menuNeedsUpdate:mi.submenu];
            return mi.submenu;
        }
    return nil;
}

// The Map's More ▸ Panels item for a panel (by its id) where it can be chosen, nil when More has none (the Map in a frame, whose
// row's More has no Panels: the console's toolbar has them; or the Map not made).
NSMenuItem *morePanel(const std::string &id) {
    for (NSMenuItem *mi in moreItem(@"map.more.panels").submenu.itemArray)
        if ([mi.representedObject isEqual:@(id.c_str())]) return mi;
    return nil;
}

// What every place says of every panel now.
Said panelStates() {
    Said s;
    NSWindow *console = consoleWindow();
    s.console = console.visible;
    for (NSView *f : frames()) s.frames.push_back(frameSays(f));
    NSArray<NSViewController *> *children = console.contentViewController.childViewControllers ?: @[];
    std::map<std::string, NSMenuItem *> ticks = visiblePanels();
    NSView *map = nil;
    NSWindow *settings = settingsWindow();
    for (const auto &[id, mi] : entries()) {
        PanelSays p;
        p.id = id;
        p.name = nameOf(mi).UTF8String;
        p.menuHide = [mi.title hasPrefix:@"Hide "];
        p.own = ownWindow(p.id);
        p.ownVisible = p.own.visible;
        for (const FrameSays &f : s.frames)
            if (std::find(f.holds.begin(), f.holds.end(), p.name) != f.holds.end()) {
                p.frames.push_back(f.number);
                p.front = p.front || f.front == p.name;
            }
        NSViewController *__strong &vc = controllers()[id];
        if (!vc && p.own.contentViewController) vc = p.own.contentViewController;
        if (!vc && p.own)
            for (NSViewController *c in children)
                if ([c.title isEqualToString:p.own.title]) vc = c;
        p.vc = vc;
        if (vc) {
            p.vcInOwn = p.own.contentViewController == vc;
            p.vcInConsole = [children containsObject:vc];
            p.viewWindow = vc.viewLoaded ? vc.view.window : nil;
            for (const FrameSays &f : s.frames)
                if (vc.viewLoaded && [vc.view isDescendantOf:f.view]) p.viewFrame = f.number;
        }
        if (s.console && ticks.count(p.name)) p.tick = ticks[p.name].state == NSControlStateValueOn;
        if (kSections.count(id)) {
            if (vc.viewLoaded) p.section = viewWithIdentifier(vc.view, kSections.at(id).second) != nil;
            if (settings) p.note = viewWithIdentifier(settings.contentView, [kSections.at(id).first stringByAppendingString:@".away"]) != nil;
        }
        if (id == "map") map = vc.viewLoaded ? vc.view : nil;
        NSString *name = @(p.name.c_str());
        for (NSWindow *w in NSApp.windows)  // titled as its entry, the Map's naming the log after it ("Interactive Map — test.adi")
            if ([w respondsToSelector:NSSelectorFromString(@"panelId")] && [w valueForKey:@"panelId"] &&
                ([w.title isEqualToString:name] || [w.title hasPrefix:[name stringByAppendingString:@" — "]]))
                p.titled = w;
        if (p.titled) {
            p.titledId = [[p.titled valueForKey:@"panelId"] UTF8String] ?: "";
            NSViewController *made = p.titled.contentViewController;  // in the console its window has none: the console's child of its title
            for (NSViewController *c in children)
                if (!made && [c.title isEqualToString:p.titled.title]) made = c;
            for (const FrameSays &f : s.frames)
                if (made.viewLoaded && [made.view isDescendantOf:f.view]) p.titledInFrame = true, p.titledFrameId = f.frontId;
        }
        s.panels.push_back(p);
    }
    // What stands for a panel: the Map's More ▸ Panels (in its own window: Hide while the panel shows), and New QSO's link to QSO
    // Details.
    NSView *qso = controllers()["newqso"].viewLoaded ? controllers()["newqso"].view : nil;
    NSButton *link = qso ? (NSButton *)viewWithIdentifier(qso, @"qso.lookup.details") : nil;
    for (PanelSays &p : s.panels) {
        if (NSMenuItem *mi = morePanel(p.id)) p.button = [mi.title hasPrefix:@"Hide "];
        if (p.id == "qsodetails" && link) p.link = !link.hidden;
        p.consoleButton = consoleState(p.id);
    }
    // The Map's panes: each button, each pane, and Focus Map.
    s.mapMade = map != nil;
    NSString *const toggles[3] = {@"map.sidebar.toggle", @"map.list.toggle", @"map.selected.toggle"};
    NSString *const panes[3] = {@"map.sidebar", @"map.list", @"map.selected"};
    for (int i = 0; map && i < 3; ++i) {
        s.paneOn[i] = ((NSButton *)mapControl(toggles[i])).state == NSControlStateValueOn;  // the toolbar's, or the frame's row's
        s.paneShown[i] = !viewWithIdentifier(map, panes[i]).hidden;
    }
    if (map) s.focus = moreItem(@"map.toolbar.focus").state == NSControlStateValueOn;  // More's Focus Map, ticked while the map is alone
    return s;
}

#pragma mark - The invariant

// Where a panel is on screen, in words.
std::string where(const PanelSays &p) {
    std::string out = p.ownVisible ? "its window" : "";
    for (int k : p.frames) out += (out.empty() ? "" : " and ") + std::string("frame ") + std::to_string(k) + (p.front ? "" : " behind a tab");
    return out.empty() ? "nowhere" : out;
}

// The names, a bar between.
std::string joined(const std::vector<std::string> &v) {
    std::string out;
    for (const std::string &s : v) out += (out.empty() ? "" : "|") + s;
    return out;
}

// A place that disagrees about a panel: the panel, the places (as the known exceptions name them) and what each said.
struct Disagreement {
    std::string panel, places, said;
};

// Every panel's places compared with where the panel is on screen (its own window shown, or a frame of the visible console holding it,
// in front or behind a tab), each place by the name a known exception gives it: the "Panels menu"; "its window, the console" (both at
// once) and "the console" (two frames); "its controller" (hosted by its window, or a child of the console's, as it shows) and "its
// view" (in that window or that frame's body, in no window behind a tab or hidden); "the Map's More" (its Panels' Show or Hide, in its
// own window); "the console's button" (its toolbar's, lit, whether the console shows or not); "Layout Options" (Layout
// Options' tick, the console open); "the details link" (New QSO's View Contact Details hidden while QSO Details shows); "Settings'
// section" (a section panel's controls in it, and Settings' note saying so, while it shows). Each frame's "frame header", "frame
// menu" and "close button" with the panels it holds; in a view that keeps its panels, its name alone, no control shown. The Map's "pane
// buttons" with its panes, and "Focus Map" (More's) on when all three are off.
std::vector<Disagreement> disagreements(const Said &s) {
    std::vector<Disagreement> out;
    NSWindow *console = consoleWindow();
    auto add = [&](const std::string &panel, const char *places, const std::string &said) { out.push_back({panel, places, said}); };
    for (const PanelSays &p : s.panels) {
        const std::string screen = "on screen: " + where(p);
        if (p.menuHide != p.shown()) add(p.name, "Panels menu", std::string("says ") + (p.menuHide ? "Hide" : "Show") + "; " + screen);
        if (p.ownVisible && p.inConsole()) add(p.name, "its window, the console", screen);
        if (p.frames.size() > 1) add(p.name, "the console", screen);
        if (p.vc) {
            bool hosted = p.inConsole() ? p.vcInConsole && !p.vcInOwn : p.ownVisible ? p.vcInOwn && !p.vcInConsole : !p.vcInConsole;
            if (!hosted)
                add(p.name, "its controller",
                    std::string(p.vcInOwn ? "its window's content" : "not its window's") + ", " +
                        (p.vcInConsole ? "a child of the console's" : "not the console's") + "; " + screen);
            bool placed = p.inConsole() ? (p.front ? p.viewWindow == console && p.viewFrame == p.frames.front() : !p.viewWindow)
                          : p.ownVisible ? p.viewWindow == p.own && !p.viewFrame
                                         : !p.viewWindow.visible;
            if (!placed) {
                const char *in = !p.viewWindow             ? "no window"
                                 : p.viewWindow == p.own   ? "its window"
                                 : p.viewWindow == console ? "the console"
                                                           : "another window";
                add(p.name, "its view",
                    std::string("in ") + in + (p.viewFrame ? ", frame " + std::to_string(p.viewFrame) : "") +
                        (p.viewWindow.visible ? "" : " (not shown)") + "; " + screen);
            }
        }
        if (p.button >= 0 && (p.button == 1) != p.shown()) add(p.name, "the Map's More", std::string(p.button ? "Hide" : "Show") + "; " + screen);
        if (p.consoleButton >= 0 && (p.consoleButton == 1) != p.shown())
            add(p.name, "the console's button", std::string(p.consoleButton ? "lit" : "not lit") + "; " + screen);
        if (p.tick >= 0 && (p.tick == 1) != p.inConsole())
            add(p.name, "Layout Options", std::string(p.tick ? "ticked" : "not ticked") + "; " + screen);
        if (p.link == 1 && p.shown()) add(p.name, "the details link", "New QSO's View Contact Details shown; " + screen);
        if ((p.section >= 0 && (p.section == 1) != p.shown()) || (p.note >= 0 && (p.note == 1) != p.shown()))
            add(p.name, "Settings' section",
                std::string("its controls ") + (p.section == 1 ? "in the panel" : "in Settings") + ", " +
                    (p.note == 1 ? "Settings' note" : "no note") + "; " + screen);
    }
    std::set<std::string> all;
    for (const PanelSays &p : s.panels) all.insert(p.name);
    for (const FrameSays &f : s.frames) {
        const std::string who = f.holds.empty() ? "frame " + std::to_string(f.number) : f.front;  // a frame by its panel in front (none: a fault)
        const std::string frame =
            "frame " + std::to_string(f.number) + " holds " + (f.holds.empty() ? "none" : joined(f.holds) + ", " + f.front + " in front");
        if (f.holds.empty() || f.header != f.holds || f.headerFront != f.front || f.tabbed != (f.holds.size() > 1))
            add(who, "frame header",
                frame + "; its header names " + joined(f.header) + ", " + f.headerFront +
                    (f.fixed ? " (its name)" : f.tabbed ? " (tabs)" : " (its menu)"));
        if (f.fixed != fixedView())
            add(who, "frame header", frame + (f.fixed ? "; fixed in the Operating view" : "; not fixed in a view that keeps it"));
        if (f.fixed) {  // nothing to choose, move or close there
            if (f.offers) add(who, "frame header", frame + "; fixed, a control of its header shown");
            continue;
        }
        std::set<std::string> addable = all;
        for (const std::string &h : f.holds) addable.erase(h);
        if (f.menuClose != f.front || (f.tabbed && f.menuMove != f.front) || f.addable != addable)
            add(who, "frame menu",
                frame + "; its ⋯ menu: Close " + f.menuClose + ", Move " + f.menuMove + ", " + std::to_string(f.addable.size()) + " to add");
        if (f.closeTip != (f.tabbed ? "Close " + f.front : std::string("Close this frame")))
            add(who, "close button", frame + "; its close button: " + f.closeTip);
    }
    if (s.mapMade) {
        const char *names[3] = {"Sidebar", "List", "Selected"};
        std::string panes;
        bool same = true, alone = true;
        for (int i = 0; i < 3; ++i) {
            same = same && s.paneOn[i] == s.paneShown[i];
            alone = alone && !s.paneOn[i];
            panes += std::string(i ? ", " : "") + names[i] + " " + (s.paneOn[i] ? "on" : "off") + (s.paneShown[i] ? " shown" : " hidden");
        }
        if (!same) add("Interactive Map", "pane buttons", panes);
        if (s.focus != alone) add("Interactive Map", "Focus Map", std::string(s.focus ? "on; " : "off; ") + panes);
    }
    return out;
}

// What shows where, for a check's message.
std::string shownList(const Said &s) {
    std::string out;
    for (const PanelSays &p : s.panels)
        if (p.shown()) out += (out.empty() ? "" : "; ") + p.name + " " + where(p);
    return out.empty() ? "none shown" : "shown: " + out;
}

std::set<std::string> gCommandsRun;  // each command checked, for the known exceptions' own check

// The panel table's ids as the commands leave them (the check after them all, in commands()): how many commands, after how many each
// entry's window host and a frame showing it were seen, and what said another id (the first few, and how many in all).
struct IdsSeen {
    int commands = 0, otherwise = 0;
    std::map<std::string, int> hosts, frames;
    std::string said;
} gIds;

// After a command: each entry's window host (found by its title) and the console frame showing its view, by the id each says.
void noteIds(const std::string &command, const Said &s) {
    ++gIds.commands;
    for (const PanelSays &p : s.panels) {
        auto otherwise = [&](const char *place, const std::string &id) {
            if (++gIds.otherwise <= 4)
                gIds.said += "; " + p.name + " (" + p.id + "): " + place + " says " + (id.empty() ? "none" : id) + ", after " + command;
        };
        if (p.titled) {
            ++gIds.hosts[p.id];
            if (p.titledId != p.id) otherwise("its window host", p.titledId);
        }
        if (p.titledInFrame) {
            ++gIds.frames[p.id];
            if (p.titledFrameId != p.id) otherwise("the console frame showing it", p.titledFrameId);
        }
    }
}

#pragma mark - VoiceOver told of each layout change

// The console's own count of what it told VoiceOver (Console.mm's layoutChangesForTests, reached through the runtime): rebuilds run,
// layout changes told, the frames the last one named and the window it was told on.
NSDictionary *layoutChanges() {
    Class console = NSClassFromString(@"ADIFConsole");
    SEL ask = NSSelectorFromString(@"layoutChangesForTests");
    return [console respondsToSelector:ask] ? ((NSDictionary * (*)(id, SEL)) objc_msgSend)(console, ask) : @{};
}

// What the console's frames show, as a person sees it: each frame's panels, the one in front and how it sits in its split (beside or
// above another), in the console's order; "" while the console is closed.
std::string framesShown(const Said &s) {
    if (!s.console) return "";
    std::string out;
    for (const FrameSays &f : s.frames)
        out += "[" + joined(f.holds) + ">" + f.front + " " + std::to_string([[f.view valueForKey:@"split"] intValue]) + "]";
    return out;
}

// Through the commands: those after which the console's frames showed otherwise than before (the console open both times, or opened
// by it), each to have told VoiceOver of a layout change at least once; never more layout changes told than rebuilds run (one for a
// rebuild, not one for each frame); the last one told on the console's window, naming frames the console shows, each a group VoiceOver
// names by its panel. The first few otherwise, and how many.
struct LayoutTold {
    std::string frames;
    long posts = 0, rebuilds = 0;
    int changes = 0, otherwise = 0;
    std::string said;
} gTold;

void noteLayoutTold(const std::string &command, const Said &s) {
    NSDictionary *now = layoutChanges();
    const long posts = [now[@"posts"] longValue], rebuilds = [now[@"rebuilds"] longValue];
    const std::string frames = framesShown(s);
    auto otherwise = [&](const std::string &what) {
        if (++gTold.otherwise <= 4) gTold.said += "; after " + command + ": " + what;
    };
    const bool changed = !frames.empty() && frames != gTold.frames;
    if (changed) {
        ++gTold.changes;
        if (posts == gTold.posts)
            otherwise("the frames changed (" + gTold.frames + " to " + frames + "), no layout change told (" + std::to_string(posts) + " told, " +
                      std::to_string(rebuilds) + " rebuilds)");
    }
    if (posts - gTold.posts > rebuilds - gTold.rebuilds)
        otherwise(std::to_string(posts - gTold.posts) + " layout changes told in " + std::to_string(rebuilds - gTold.rebuilds) + " rebuilds");
    if (posts > gTold.posts && s.console) {
        NSArray *elements = now[@"elements"];
        std::string bad;
        if (now[@"window"] != consoleWindow()) bad += " told on another window;";
        if (!elements.count) bad += " no frames named;";
        for (NSView *e in elements) {
            const FrameSays *f = nullptr;
            for (const FrameSays &k : s.frames)
                if (k.view == e) f = &k;
            if (!f) bad += " a frame named that the console doesn't show;";
            else if (!e.isAccessibilityElement || ![e.accessibilityRole isEqual:NSAccessibilityGroupRole] ||
                     ![e.accessibilityLabel isEqual:@(f->front.c_str())])
                bad += " frame " + std::to_string(f->number) + " not a group named " + f->front + " (" +
                       (e.accessibilityLabel.UTF8String ?: "none") + ");";
        }
        if (!bad.empty()) otherwise("the layout change told:" + bad);
    }
    gTold.frames = frames, gTold.posts = posts, gTold.rebuilds = rebuilds;
}

#pragma mark - The titles

// The panel table's titles: what each place that names a panel said, against its Panels menu item's name (the entry's title, in the
// language shown). For each panel's id, the places seen naming it so; and the first few places that said another name, and how many.
struct TitlesSeen {
    int times = 0;
    std::map<std::string, std::set<std::string>> places;
    int otherwise = 0;
    std::string said;
} gTitles;

// The toolbar buttons (the Map's and the console's: the same tips) whose tooltip doesn't start with its panel's name, each exactly: the
// language (nullptr: every language), the panel, how the tooltip starts, and why. The check fails on any other tooltip that doesn't
// start with its panel's name, and on one listed here that does, so a change to it removes its line.
struct TipException {
    const char *language, *panel, *starts, *why;
};
const std::vector<TipException> kTips = {
    {nullptr, "logtable", "The log as a table: …", "it says what the panel is, not its name"},
};

// A text as the places can be compared: AppKit keeps a menu item's no-break space (French « », and before its colons) as a plain
// one (ADIFLint.mm, menuNameText), where a window's title, a button's and a tab's keep it, so both are read as a plain space.
std::string folded(NSString *text) {
    NSString *t = [[(text ?: @"") stringByReplacingOccurrencesOfString:@"\u00a0" withString:@" "] stringByReplacingOccurrencesOfString:@"\u202f"
                                                                                                                         withString:@" "];
    return t.UTF8String ?: "";
}

// A Panels menu item's panel, in the language shown: its title less the words round the name in that language's "Show {panel}" or
// "Hide {panel}" (German "{panel} einblenden"), from the table the plugin reads in the language report (ADIFLINT_LANG_DIR); English
// with none. nameOf() is the English runs'.
NSString *nameShown(NSMenuItem *mi) {
    static NSDictionary *table = [] {
        const char *dir = getenv("ADIFLINT_LANG_DIR"), *code = getenv("ADIFLINT_TEST_HOST_LANGUAGE");
        NSData *d = dir && code ? [NSData dataWithContentsOfFile:[NSString stringWithFormat:@"%s/%s.json", dir, code]] : nil;
        NSDictionary *json = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
        return [json isKindOfClass:NSDictionary.class] && [json[@"strings"] isKindOfClass:NSDictionary.class] ? json[@"strings"] : @{};
    }();
    for (NSString *key in @[ @"Show {panel}", @"Hide {panel}" ]) {
        NSString *form = [table[key] isKindOfClass:NSString.class] ? table[key] : key;
        NSRange at = [form rangeOfString:@"{panel}"];
        if (at.location == NSNotFound) continue;
        NSString *before = [form substringToIndex:at.location], *after = [form substringFromIndex:NSMaxRange(at)], *title = mi.title ?: @"";
        // (hasPrefix: and hasSuffix: answer NO for an empty string: English has nothing after the name)
        if (title.length > before.length + after.length && (!before.length || [title hasPrefix:before]) && (!after.length || [title hasSuffix:after]))
            return [title substringWithRange:NSMakeRange(before.length, title.length - before.length - after.length)];
    }
    return @"";
}

// Each place that names a panel, as it is when called, against the Panels menu's name for it. The places: its own window's title (once
// made; the Map's names its log after " — "), each console frame's menu of what it shows (every panel, by its id) and its tabs, or its
// name in a view that keeps its panels, Layout Options' Visible Panels item, the console's toolbar (once made: each button, by its
// panel's id, and its tooltip, starting with the name but kTips's) and the Map's More ▸ Panels in its own window (each item's Show or
// Hide and the name, by its panel's id). Each text read with its no-break spaces plain (folded()). `when` names the moment in a
// message.
void noteTitles(const std::string &when, TitlesSeen &seen) {
    ++seen.times;
    std::map<std::string, std::string> names;
    auto otherwise = [&](const std::string &place, const std::string &said, const std::string &name) {
        if (++seen.otherwise <= 4) seen.said += "; " + place + " says \"" + said + "\", not \"" + name + "\", " + when;
    };
    for (const auto &[id, mi] : entries()) {
        names[id] = folded(nameShown(mi));
        if (!names[id].empty()) seen.places[id].insert("the Panels menu");
        else otherwise("the Panels menu's item for " + id, mi.title.UTF8String ?: "", "Show (or Hide) and its name");
    }
    auto check = [&](const std::string &id, const char *place, NSString *said) {
        const std::string text = folded(said);
        if (!names.count(id)) return otherwise(std::string(place) + " of " + (id.empty() ? "none" : id), text, "an entry");
        if (text == names[id]) seen.places[id].insert(place);
        else otherwise(std::string(place) + " of " + id, text, names[id]);
    };
    for (const auto &[id, name] : names) {
        NSWindow *own = ownWindow(id);
        if (!own) continue;
        const std::string title = folded(own.title);
        if (title == name || title.rfind(name + " — ", 0) == 0) seen.places[id].insert("its window");
        else otherwise("the window of " + id, title, name);
    }
    for (NSView *frame : frames()) {
        Header h = headerOf(frame);
        if (h.fixed()) {
            check([[frame valueForKey:@"front"] UTF8String] ?: "", "a frame's name", h.name.stringValue);
            continue;
        }
        for (NSMenuItem *mi in h.contents.itemArray)  // its menu of what it shows
            if (mi.representedObject) check([mi.representedObject UTF8String], "a frame's menu", mi.title);
        NSArray<NSString *> *held = [frame valueForKey:@"panels"];
        if (h.tabs && !h.tabs.hidden)
            for (NSInteger i = 0; i < h.tabs.segmentCount && (NSUInteger)i < held.count; ++i)
                check(held[(NSUInteger)i].UTF8String, "a frame's tab", [h.tabs labelForSegment:i]);
    }
    for (NSMenuItem *mi in optionsMenu().itemArray)
        if (mi.action == NSSelectorFromString(@"frameToggled:") && mi.representedObject)
            check([mi.representedObject UTF8String], "Layout Options", mi.title);
    const char *language = getenv("ADIFLINT_TEST_HOST_LANGUAGE") ?: "en";
    auto tipListed = [&](const std::string &id) {
        return std::any_of(kTips.begin(), kTips.end(), [&](const TipException &k) {
            return id == k.panel && (!k.language || !std::strcmp(k.language, language));
        });
    };
    // The console's toolbar (once it was made): each button's name, and its tooltip, which starts with the name (but kTips's), as the
    // Map's.
    for (const auto &[id, name] : names) {
        NSToolbarItem *b = consoleWindow() ? toolbarItem(consoleWindow(), [@"console.toolbar." stringByAppendingString:@(id.c_str())]) : nil;
        if (!b) continue;
        check(id, "the console's button", b.label);
        const bool named = folded(b.toolTip).rfind(names[id], 0) == 0;
        if (named != tipListed(id)) seen.places[id].insert("the console's tooltip");
        else otherwise("the console's button's tooltip for " + id, folded(b.toolTip), tipListed(id) ? "(listed in kTips)" : names[id] + ": …");
    }
    for (NSMenuItem *mi in mapPanelsMenu().itemArray)
        check([mi.representedObject UTF8String] ?: "", "the Map's More", nameShown(mi));
}

// The places every entry has (its window once made, by the time the titles are checked): the entries never seen saying its name in
// one, each with the place; and the panels the Map's More lists and the console's toolbar has a button for, by id.
std::string unseenTitles(const TitlesSeen &seen, std::string &buttons, std::string &consoleButtons) {
    std::string out;
    for (const auto &[id, mi] : entries()) {
        const std::set<std::string> &at = seen.places.count(id) ? seen.places.at(id) : std::set<std::string>();
        for (const char *place : {"its window", "a frame's menu", "Layout Options"})
            if (!at.count(place)) out += "; " + id + " never named so in " + place;
        if (at.count("the Map's More")) buttons += (buttons.empty() ? "" : ", ") + id;
        if (at.count("the console's button"))
            consoleButtons += (consoleButtons.empty() ? "" : ", ") + id + (at.count("the console's tooltip") ? "" : " (not its tooltip)");
    }
    return out;
}

// What a command queued on the main queue has run, and what that queued in turn (a style arranges the console from the queue, which
// posts a notification from the queue, which the Map's buttons follow from the queue): a marker queued now has run, three times.
void settle() {
    for (int round = 0; round < 3; ++round) {
        __block bool ran = false;
        dispatch_async(dispatch_get_main_queue(), ^{ ran = true; });
        NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:15];
        while (!ran && limit.timeIntervalSinceNow > 0)
            [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    }
}

// After a command: one check that each panel says the same in every place that shows it, but the known exceptions for that command,
// which must happen as listed. What a command changes later still (the window server's answers) is waited for, up to 3 seconds. Under
// ADIFLINT_SNAPSHOT_DIR, a picture of the console and of each panel's window shown whenever any place disagrees.
void agreeAfter(const std::string &command) {
    gCommandsRun.insert(command);
    settle();
    std::set<std::pair<std::string, std::string>> expected;
    for (const KnownException &k : kKnown)
        if (command == k.command) expected.insert({k.panel, k.places});
    Said said;
    std::vector<Disagreement> found;
    auto keys = [&]() {
        std::set<std::pair<std::string, std::string>> out;
        for (const Disagreement &d : found) out.insert({d.panel, d.places});
        return out;
    };
    bool same = waitUntil([&] {
        said = panelStates();
        found = disagreements(said);
        return keys() == expected;
    }, 3);
    noteIds(command, said);
    noteTitles("after " + command, gTitles);
    noteLayoutTold(command, said);
    std::string detail;
    for (const Disagreement &d : found)
        detail += std::string("; ") + (expected.count({d.panel, d.places}) ? "known: " : "") + d.panel + ": " + d.places + " (" + d.said + ")";
    for (const auto &[panel, places] : expected)
        if (!keys().count({panel, places})) detail += "; listed but not seen: " + panel + ": " + places;
    if (!found.empty() || !expected.empty()) {
        std::string name = "panel-table";  // the command in lower case, a dash for each run of anything else
        for (char c : command)
            if (std::isalnum((unsigned char)c)) name += (char)std::tolower((unsigned char)c);
            else if (name.back() != '-') name += '-';
        if (said.console) snapshot(consoleWindow(), (name + "-console").c_str());
        for (const PanelSays &p : said.panels)
            if (p.ownVisible) snapshot(p.own, (name + "-" + p.id).c_str());
    }
    CHECK(same, "after %s: every panel the same in every place that shows it (%s)%s", command.c_str(), shownList(said).c_str(), detail.c_str());
}

#pragma mark - Controls the commands use

// The console's frame holding `name` in front, else holding it at all; nil none.
NSView *frameWith(const std::string &name) {
    NSView *any = nil;
    for (NSView *f : frames()) {
        FrameSays s = frameSays(f);
        if (s.front == name) return f;
        if (!any && std::find(s.holds.begin(), s.holds.end(), name) != s.holds.end()) any = f;
    }
    return any;
}

// An item of a frame's actions menu (⋯), by its identifier; or a panel in that item's submenu.
bool act(NSView *frame, NSString *ident, NSString *panel = nil) {
    NSPopUpButton *more = headerOf(frame).actions;
    [more.menu.delegate menuNeedsUpdate:more.menu];
    for (NSMenuItem *mi in more.menu.itemArray) {
        if (![mi.identifier isEqualToString:ident] || !mi.enabled) continue;
        if (!panel) return [mi.menu performActionForItemAtIndex:[mi.menu indexOfItem:mi]], true;
        NSInteger i = [mi.submenu indexOfItemWithTitle:panel];
        if (i >= 0) return [mi.submenu performActionForItemAtIndex:i], true;
    }
    return false;
}

// The menu a person brings up on a frame's header, caught as it starts to track and closed at once: a right-click (or a Control-click)
// at `at` (in the window) sent through the console's window, as the window server sends it; or VoiceOver's Show Menu on `frame` (a
// group named by its panel). nil when no menu showed.
NSMenu *menuShown(void (^bringUp)(void)) {
    __block NSMenu *shown = nil;
    id observer = [NSNotificationCenter.defaultCenter addObserverForName:NSMenuDidBeginTrackingNotification object:nil queue:nil
                                                              usingBlock:^(NSNotification *note) {
        NSMenu *menu = note.object;
        if (shown) return;
        shown = menu;
        // Closed once it tracks (a menu's tracking runs the run loop in its own mode).
        NSTimer *close = [NSTimer timerWithTimeInterval:0.05 repeats:NO block:^(NSTimer *) { [menu cancelTrackingWithoutAnimation]; }];
        [NSRunLoop.mainRunLoop addTimer:close forMode:NSRunLoopCommonModes];
    }];
    bringUp();
    [NSNotificationCenter.defaultCenter removeObserver:observer];
    return shown;
}
NSMenu *headerMenu(NSPoint at, bool control) {
    NSWindow *w = consoleWindow();
    NSEventType down = control ? NSEventTypeLeftMouseDown : NSEventTypeRightMouseDown;
    NSEventModifierFlags flags = control ? NSEventModifierFlagControl : 0;
    auto event = [&](NSEventType type) {
        return [NSEvent mouseEventWithType:type location:at modifierFlags:flags timestamp:NSProcessInfo.processInfo.systemUptime
                              windowNumber:w.windowNumber context:nil eventNumber:0 clickCount:1 pressure:type == down ? 1 : 0];
    };
    // A control that took the click itself would wait for its mouse-up: one is queued, and taken out again if still there.
    [NSApp postEvent:event(control ? NSEventTypeLeftMouseUp : NSEventTypeRightMouseUp) atStart:NO];
    NSMenu *menu = menuShown(^{ [w sendEvent:event(down)]; });
    [NSApp discardEventsMatchingMask:NSEventMaskLeftMouseUp | NSEventMaskRightMouseUp beforeEvent:nil];
    return menu;
}

// A menu's items as AppKit shows them (validated first, as it is before it shows), from `from` (a pull-down's face is its first): each
// one's identifier, title, action, target (the frame `frame`, or its class), enablement and tick, and its submenu's items. An item
// holding a submenu with no action of its own has AppKit's, which differs by where the menu is (a pop-up button's _popUpItemAction:, a
// menu's submenuAction:): said as AppKit's.
std::string itemsSaid(NSMenu *menu, NSInteger from, NSView *frame) {
    [menu update];
    auto one = [&](NSMenuItem *mi) {
        if (mi.isSeparatorItem) return std::string("—");
        const bool appKits = mi.submenu && (mi.action == @selector(submenuAction:) || mi.action == NSSelectorFromString(@"_popUpItemAction:"));
        std::string target =
            appKits ? "AppKit's" : mi.target == frame ? "the frame" : mi.target ? NSStringFromClass([mi.target class]).UTF8String : "none";
        return std::string(mi.identifier.UTF8String ?: "") + " \"" + (mi.title.UTF8String ?: "") + "\" " +
               (appKits ? "AppKit's" : mi.action ? sel_getName(mi.action) : "-") + " " + target + (mi.enabled ? " on" : " off") +
               (mi.state == NSControlStateValueOn ? " ticked" : "");
    };
    std::string out;
    for (NSInteger i = from; i < menu.numberOfItems; ++i) {
        NSMenuItem *mi = [menu itemAtIndex:i];
        out += (out.empty() ? "" : " | ") + one(mi);
        if (mi.submenu) {
            [mi.submenu update];
            for (NSMenuItem *k in mi.submenu.itemArray) out += " > " + one(k);
        }
    }
    return out;
}

// A point between a frame's title and its ⋯ menu: the header's own, no control's (in the window).
NSPoint headerGap(NSView *frame) {
    Header h = headerOf(frame);
    return [h.view convertPoint:NSMakePoint(NSMinX(h.actions.frame) - 3, NSMidY(h.view.bounds)) toView:nil];
}

// An item of a frame's header's context menu (a right-click, or a Control-click, between its title and ⋯), by its identifier; or a
// panel in that item's submenu.
bool actFromHeader(NSView *frame, NSString *ident, NSString *panel, bool control) {
    NSMenu *menu = frame ? headerMenu(headerGap(frame), control) : nil;
    [menu update];
    for (NSMenuItem *mi in menu.itemArray) {
        if (![mi.identifier isEqualToString:ident] || !mi.enabled) continue;
        if (!panel) return [menu performActionForItemAtIndex:[menu indexOfItem:mi]], true;
        NSInteger i = [mi.submenu indexOfItemWithTitle:panel];
        if (i >= 0) return [mi.submenu performActionForItemAtIndex:i], true;
    }
    return false;
}

// For every frame of the console: the menu a right-click and a Control-click bring up on each part of its header (its menu of what it
// shows or its tabs, its title, ⋯, its close button, and the header between them), and VoiceOver's Show Menu on the frame, each the
// ⋯ menu's items as it opens. How many menus compared, in how many frames; what differed, in `bad`.
int headerMenusAgree(size_t &frameCount, std::string &bad) {
    int menus = 0;
    std::vector<NSView *> all = frames();
    frameCount = all.size();
    for (NSView *frame : all) {
        Header h = headerOf(frame);
        [h.actions.menu.delegate menuNeedsUpdate:h.actions.menu];
        const std::string expected = itemsSaid(h.actions.menu, 1, frame), who = frameSays(frame).front;
        std::vector<std::pair<std::string, NSPoint>> parts;
        auto part = [&](const char *name, NSView *v) {
            if (v && !v.hiddenOrHasHiddenAncestor && NSWidth(v.bounds) >= 2)
                parts.push_back({name, [v convertPoint:NSMakePoint(NSMidX(v.bounds), NSMidY(v.bounds)) toView:nil]});
        };
        part("its menu", h.contents);
        part("its tabs", h.tabs);
        for (NSView *v in h.view.subviews)
            if ([v isKindOfClass:NSTextField.class]) part("its title", v);
        part("⋯", h.actions);
        part("its close button", h.close);
        parts.push_back({"the header between them", headerGap(frame)});
        for (const auto &[name, at] : parts)
            for (bool control : {false, true}) {
                NSMenu *menu = headerMenu(at, control);
                ++menus;
                const std::string said = menu ? itemsSaid(menu, 0, frame) : "no menu";
                if (said != expected && bad.size() < 1500)
                    bad += "; " + who + ", " + (control ? "a Control-click on " : "a right-click on ") + name + ": " + said +
                           " (its ⋯ menu: " + expected + ")";
            }
        NSMenu *shown = menuShown(^{ [frame accessibilityPerformShowMenu]; });
        ++menus;
        const std::string said = shown ? itemsSaid(shown, 0, frame) : "no menu";
        if (said != expected && bad.size() < 1500) bad += "; " + who + ", VoiceOver's Show Menu: " + said;
    }
    return menus;
}

// For every frame of the console: each control of its header (its menu of what it shows, or its tabs; ⋯; its close button) hit at the
// four corners of a 20-point square about its centre (HIG, Accessibility: 20 × 20 at least on macOS), as the window finds the view a
// click goes to (hitTest:), and as big as that square at least, so a click there is the control's from its press to its release. How
// many controls; what wasn't so, in `bad`.
int hitRegionsUnlike(std::string &bad) {
    int controls = 0;
    for (NSView *frame : frames()) {
        Header h = headerOf(frame);
        const std::string who = frameSays(frame).front;
        for (auto [name, control] : {std::pair{"its menu", (NSView *)h.contents}, std::pair{"its tabs", (NSView *)h.tabs},
                                     std::pair{"⋯", (NSView *)h.actions}, std::pair{"its close button", (NSView *)h.close}}) {
            if (!control || control.hiddenOrHasHiddenAncestor) continue;
            ++controls;
            NSRect r = control.frame;  // in the header's coordinates
            std::string corners;
            for (NSPoint c : {NSMakePoint(-9.5, -9.5), NSMakePoint(9.5, -9.5), NSMakePoint(-9.5, 9.5), NSMakePoint(9.5, 9.5)}) {
                NSPoint p = NSMakePoint(NSMidX(r) + c.x, NSMidY(r) + c.y);
                NSView *hit = [h.view hitTest:[h.view convertPoint:p toView:h.view.superview]];
                corners += hit == control || [hit isDescendantOf:control] ? "y" : "n";
            }
            if (corners != "yyyy" || NSWidth(r) < 20 || NSHeight(r) < 20)
                bad += "; " + who + ", " + name + ": " + NSStringFromSize(r.size).UTF8String + ", corners hit " + corners;
        }
    }
    return controls;
}

// Every frame's texts as `table` has them (a language's strings; empty: English), its panels named as `names` has them in English (by
// id): its ⋯ menu's items as it opens and its header's context menu's (each action's title, a panel's name in it), its menu of what it
// shows (each panel, and Empty), its tabs, its tooltips and VoiceOver's names for its controls. How many texts looked at; what wasn't so,
// in `bad`.
int frameTextsUnlike(NSDictionary *table, const std::map<std::string, std::string> &names, std::string &bad) {
    auto tr = [&](NSString *english) { return [table[english] isKindOfClass:NSString.class] ? (NSString *)table[english] : english; };
    auto named = [&](const std::string &id) { return names.count(id) ? tr(@(names.at(id).c_str())) : @"?"; };
    auto withPanel = [&](NSString *form, NSString *panel) { return [tr(form) stringByReplacingOccurrencesOfString:@"{panel}" withString:panel]; };
    int looked = 0;
    auto expect = [&](const std::string &where, NSString *said, NSString *wanted) {
        ++looked;
        if (![said isEqualToString:wanted] && bad.size() < 1500)
            bad += "; " + where + ": \"" + (said.UTF8String ?: "") + "\", not \"" + (wanted.UTF8String ?: "") + "\"";
    };
    for (NSView *frame : frames()) {
        Header h = headerOf(frame);
        NSArray<NSString *> *held = [frame valueForKey:@"panels"];
        NSString *front = named([[frame valueForKey:@"front"] UTF8String] ?: "");
        const std::string who = front.UTF8String;
        const std::map<std::string, NSString *> titles = {
            {"frame.actions.addtab", tr(@"Add Tab")}, {"frame.actions.splitright", tr(@"Split Right")},
            {"frame.actions.splitdown", tr(@"Split Down")}, {"frame.actions.split", withPanel(@"Move {panel} to Its Own Frame", front)},
            {"frame.actions.sidebyside", tr(@"Side by Side")}, {"frame.actions.oneabove", tr(@"One Above the Other")},
            {"frame.actions.move", tr(@"Move Frame")}, {"frame.actions.settings", withPanel(@"{panel} Settings…", front)},
            {"frame.actions.newwindow", tr(@"Open in New Window")},
            {"frame.actions.close", withPanel(@"Close {panel}", front)}};
        [h.actions.menu.delegate menuNeedsUpdate:h.actions.menu];
        for (NSMenu *menu : {h.actions.menu, headerMenu(headerGap(frame), false)})
            for (NSMenuItem *mi in menu.itemArray) {
                if (mi.identifier && titles.count(mi.identifier.UTF8String))
                    expect(who + "'s " + (menu == h.actions.menu ? "⋯ menu" : "context menu"), mi.title, titles.at(mi.identifier.UTF8String));
                for (NSMenuItem *k in mi.submenu.itemArray)  // Add Tab's, Split Right's and Split Down's panels
                    if (k.representedObject) expect(who + "'s " + mi.title.UTF8String, k.title, named([k.representedObject UTF8String]));
            }
        for (NSMenuItem *mi in h.contents.itemArray)
            expect(who + "'s menu of what it shows", mi.title, mi.representedObject ? named([mi.representedObject UTF8String]) : tr(@"Empty"));
        for (NSInteger i = 0; !h.tabs.hidden && i < h.tabs.segmentCount && (NSUInteger)i < held.count; ++i)
            expect(who + "'s tab", [h.tabs labelForSegment:i], named(held[(NSUInteger)i].UTF8String));
        expect(who + "'s header's tooltip", h.view.toolTip,
               tr(@"Drag a frame by its header onto another frame to swap them, onto its header to make it a tab there, or near one of its "
                  @"edges to put it beside that frame there"));
        expect(who + "'s menu's tooltip", h.contents.toolTip, tr(@"What this frame shows: choosing one that is in another frame swaps them"));
        expect(who + "'s menu's name", h.contents.accessibilityLabel, tr(@"Frame contents"));
        expect(who + "'s tabs' name", h.tabs.accessibilityLabel, tr(@"Tabs"));
        expect(who + "'s ⋯ tooltip", h.actions.toolTip,
               tr(@"Frame actions: a panel as a tab here or beside it, the frames side by side or one above the other, the frame to an edge "
                  @"of the window, close"));
        expect(who + "'s ⋯ name", h.actions.accessibilityLabel, tr(@"Frame actions"));
        expect(who + "'s close button's tooltip", h.close.toolTip, held.count > 1 ? withPanel(@"Close {panel}", front) : tr(@"Close this frame"));
        expect(who + "'s close button's name", h.close.accessibilityLabel, tr(@"Close this frame"));
    }
    return looked;
}

// Every panel's own window (each made by then) and each console frame titled as `table` has its panel's entry title (a language's
// strings; empty: English), the panels named as `names` has them in English (by id): a window's title its panel's name (the Map's, its
// name, " — " and its log's: its module's own), its content's title the same where the window has its content; a frame's title what its
// front panel's window adds to the name (nothing, but the Map's log). How many windows and frames looked at; what wasn't so, in `bad`.
int windowTitlesUnlike(NSDictionary *table, const std::map<std::string, std::string> &names, int &framesSeen, std::string &bad) {
    auto tr = [&](NSString *english) { return [table[english] isKindOfClass:NSString.class] ? (NSString *)table[english] : english; };
    auto otherwise = [&](const std::string &where, NSString *said, NSString *wanted) {
        if (bad.size() < 1500) bad += "; " + where + ": \"" + (said.UTF8String ?: "") + "\", not \"" + (wanted.UTF8String ?: "") + "\"";
    };
    int windows = 0;
    for (const auto &[id, english] : names) {
        NSWindow *own = ownWindow(id);
        NSString *name = tr(@(english.c_str()));
        if (!own) {
            otherwise(id + "'s window", @"(not made)", name);
            continue;
        }
        ++windows;
        if (![own.title isEqualToString:name] && !(id == "map" && [own.title hasPrefix:[name stringByAppendingString:@" — "]]))
            otherwise(id + "'s window", own.title, name);
        NSViewController *vc = own.contentViewController;  // none while the console holds its content
        if (vc && ![vc.title isEqualToString:own.title]) otherwise(id + "'s content", vc.title, own.title);
    }
    framesSeen = 0;
    for (NSView *frame : frames()) {
        ++framesSeen;
        Header h = headerOf(frame);
        const std::string front = [[frame valueForKey:@"front"] UTF8String] ?: "";
        NSTextField *title = h.title;
        NSString *own = ownWindow(front).title ?: @"", *name = names.count(front) ? tr(@(names.at(front).c_str())) : @"?";
        NSString *adds = [own hasPrefix:name]
                             ? [[own substringFromIndex:name.length] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]
                             : own;
        if (!title || ![title.stringValue isEqualToString:adds]) otherwise(front + "'s frame's title", title.stringValue ?: @"(none)", adds);
    }
    return windows;
}

// Save Layout As... given a key equivalent, ⌃⌥⌘L (as App Shortcuts gives a menu item one), and that key sent to the menu bar as AppKit
// sends a key no window took: how many times its command ran (counted while it is sent, not run: no sheet). AppKit runs an item's key
// equivalent only while validation enables it (HIG, Menus: a command that is unavailable can't run from the keyboard either).
int saveLayoutKeyRuns() {
    NSMenuItem *save = nil;
    std::function<void(NSMenu *)> seek = [&](NSMenu *m) {  // as a key reaches it: no menu opened
        for (NSMenuItem *mi in m.itemArray) {
            if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.layouts.save"]) save = mi;
            if (mi.submenu && !save) seek(mi.submenu);
        }
    };
    seek(NSApp.mainMenu);
    Method command = class_getInstanceMethod(NSClassFromString(@"ADIFConsole"), NSSelectorFromString(@"saveLayoutAs:"));
    if (!save || !command) return -1;
    __block int runs = 0;
    IMP was = method_setImplementation(command, imp_implementationWithBlock(^(id, id) { ++runs; }));
    const NSEventModifierFlags keys = NSEventModifierFlagControl | NSEventModifierFlagOption | NSEventModifierFlagCommand;
    save.keyEquivalent = @"l";
    save.keyEquivalentModifierMask = keys;
    [NSApp.mainMenu performKeyEquivalent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:keys timestamp:0
                                                     windowNumber:0 context:nil characters:@"l" charactersIgnoringModifiers:@"l"
                                                        isARepeat:NO keyCode:37]];
    save.keyEquivalent = @"";
    save.keyEquivalentModifierMask = 0;
    method_setImplementation(command, was);
    return runs;
}

// Layout Options' item: by identifier, a layout by its title, or a panel's Visible Panels tick by its name.
bool option(NSString *identOrTitle) {
    NSMenu *options = optionsMenu();
    for (NSMenuItem *mi in options.itemArray)
        if (mi.enabled && ([mi.identifier isEqualToString:identOrTitle] ||
                           ((mi.action == NSSelectorFromString(@"presetChosen:") || mi.action == NSSelectorFromString(@"frameToggled:") ||
                             mi.action == NSSelectorFromString(@"mineChosen:") || mi.action == NSSelectorFromString(@"resetSizes:")) &&
                            [mi.title isEqualToString:identOrTitle])))
            return [options performActionForItemAtIndex:[options indexOfItem:mi]], true;
    return false;
}

// A frame's menu of what it shows set to `name` (a panel, or Empty), as a person chooses it; whether it shows (no tabs).
bool chooseIn(NSView *frame, NSString *name) {
    NSPopUpButton *contents = headerOf(frame).contents;
    if (!contents || contents.hidden || [contents indexOfItemWithTitle:name] < 0) return false;
    [contents selectItemWithTitle:name];
    [contents sendAction:contents.action to:contents.target];
    return true;
}

// A frame's tab chosen, as a click does; whether it has that tab.
bool chooseTab(NSView *frame, NSString *name) {
    NSSegmentedControl *tabs = headerOf(frame).tabs;
    for (NSInteger i = 0; tabs && !tabs.hidden && i < tabs.segmentCount; ++i)
        if ([[tabs labelForSegment:i] isEqualToString:name]) {
            tabs.selectedSegment = i;
            [tabs sendAction:tabs.action to:tabs.target];
            return true;
        }
    return false;
}

// A frame dragged by its header onto another (a drag's destination is told of it as AppKit would: FakeDrag): onto its middle (they
// swap), its header (a tab there), or near its bottom edge (below it); whether it took the drop.
enum class Drop { Middle, Header, BottomEdge };
bool drag(NSView *from, NSView *onto, Drop where) {
    if (!from || !onto) return false;
    FakeDrag *fake = [[FakeDrag alloc] init];
    fake.draggingPasteboard = [NSPasteboard pasteboardWithUniqueName];
    [fake.draggingPasteboard clearContents];
    [fake.draggingPasteboard setString:[[from valueForKey:@"index"] stringValue] forType:@"org.nextpad.adiflint.frame"];
    NSRect body = [onto convertRect:onto.bounds toView:nil];
    NSView *head = headerOf(onto).view;
    NSRect top = [head convertRect:head.bounds toView:nil];
    fake.draggingLocation = where == Drop::Header       ? NSMakePoint(NSMidX(top), NSMidY(top))
                            : where == Drop::BottomEdge ? NSMakePoint(NSMidX(body), NSMinY(body) + 6)
                                                        : NSMakePoint(NSMidX(body), NSMidY(body) - NSHeight(body) / 4);
    id<NSDraggingInfo> info = (id<NSDraggingInfo>)(id)fake;
    [(id<NSDraggingDestination>)onto draggingUpdated:info];
    bool took = [(id<NSDraggingDestination>)onto performDragOperation:info];
    [fake.draggingPasteboard releaseGlobally];
    return took;
}

// The Map's More ▸ Panels item for a panel named in English (its Show or Hide less), nil when More has none (in a frame, or not made).
NSMenuItem *morePanelNamed(NSString *name) {
    for (NSMenuItem *mi in moreItem(@"map.more.panels").submenu.itemArray)
        if ([nameOf(mi) isEqualToString:name]) return mi;
    return nil;
}

// A popover's window closed as its popover closes (found up the responder chain from its content), and waited for until it has, so
// that it shows again when asked; ordered out when none is found.
void closePopover(NSWindow *o) {
    NSMutableArray *views = [NSMutableArray array];
    collect(o.contentView, NSView.class, views);
    for (NSView *v in views)
        for (NSResponder *r = v.nextResponder; r; r = r.nextResponder)
            if ([r isKindOfClass:NSPopover.class]) {
                NSPopover *p = (NSPopover *)r;
                [p close];
                waitUntil([&] { return !p.shown && !o.visible; }, 2);
                return;
            }
    [o orderOut:nil];
}

// A menu item's key as its menu shows it, its modifiers in Apple's order (Control, Option, Shift, Command): "⌥⇧⌘G", "⌘↩"; "" none.
std::string keyShown(NSMenuItem *mi) {
    if (!mi.keyEquivalent.length) return "";
    const NSEventModifierFlags m = mi.keyEquivalentModifierMask;
    std::string out = std::string(m & NSEventModifierFlagControl ? "⌃" : "") + (m & NSEventModifierFlagOption ? "⌥" : "") +
                      (m & NSEventModifierFlagShift ? "⇧" : "") + (m & NSEventModifierFlagCommand ? "⌘" : "");
    return out + ([mi.keyEquivalent isEqualToString:@"\r"] ? std::string("↩") : std::string(mi.keyEquivalent.uppercaseString.UTF8String));
}

// A key pressed in a window, as the keyboard sends it to the window's key equivalents first; whether something took it.
bool pressKey(NSWindow *w, NSString *k, NSEventModifierFlags mods) {
    return [w performKeyEquivalent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:mods timestamp:0
                                                windowNumber:w.windowNumber context:nil characters:k charactersIgnoringModifiers:k
                                                   isARepeat:NO keyCode:0]];
}

// The Map's commands in the menu bar (Map & Spots ▸ Interactive Map, org.nextpad.adiflint.menu.map), as the plugin built it there.
NSMenu *mapCommandsMenu() {
    NSMenuItem *found = nil;
    std::function<void(NSMenu *)> seek = [&](NSMenu *m) {
        for (NSMenuItem *mi in m.itemArray) {
            if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.menu.map"]) found = mi;
            if (mi.submenu && !found) seek(mi.submenu);
        }
    };
    seek(NSApp.mainMenu);
    return found.submenu;
}

// One of the Map's commands (map.command.<name>), in the menu bar's menu or, given a frame, its ⋯ menu, as it is when its menu opens
// (filled and validated); nil none.
NSMenuItem *mapCommand(NSString *ident, NSView *frame = nil) {
    NSMenu *menu = frame ? headerOf(frame).actions.menu : mapCommandsMenu();
    [menu.delegate menuNeedsUpdate:menu];
    [menu update];
    for (NSMenuItem *mi in menu.itemArray)
        if ([mi.identifier isEqualToString:ident]) {
            if (mi.submenu) [mi.submenu.delegate menuNeedsUpdate:mi.submenu], [mi.submenu update];
            return mi;
        }
    return nil;
}

// That command chosen, as a click does, when it is enabled; whether it was.
bool chooseMapCommand(NSString *ident, NSView *frame = nil) {
    NSMenuItem *mi = mapCommand(ident, frame);
    if (!mi.enabled) return false;
    [mi.menu performActionForItemAtIndex:[mi.menu indexOfItem:mi]];
    return true;
}

// An item of one of its submenus (the workflows', the styles') chosen by its tag, when enabled; whether it was.
bool chooseMapSubcommand(NSString *ident, NSInteger tag) {
    NSMenuItem *mi = mapCommand(ident);
    if (!mi.enabled) return false;
    NSInteger at = [mi.submenu indexOfItemWithTag:tag];
    if (at < 0 || ![mi.submenu itemAtIndex:at].enabled) return false;
    [mi.submenu performActionForItemAtIndex:at];
    return true;
}

// One of the Map's controls (by its identifier: the toolbar's or the frame's row's, the selected panel's Hide), More's Focus Map
// (map.toolbar.focus), or More ▸ Panels' item for a panel (by its name), clicked or chosen; whether it was there.
bool mapClick(NSString *identOrName) {
    if ([identOrName isEqualToString:@"map.toolbar.focus"]) return chooseMore(identOrName);
    if (NSMenuItem *mi = morePanelNamed(identOrName)) {
        [mi.menu performActionForItemAtIndex:[mi.menu indexOfItem:mi]];
        return true;
    }
    NSButton *b = (NSButton *)mapControl(identOrName);
    [b performClick:nil];
    return b != nil;
}

// The state of one of those (on: 1; a panel's item Hide while it shows), -1 none.
int mapState(NSString *identOrName) {
    if ([identOrName isEqualToString:@"map.toolbar.focus"]) {
        NSMenuItem *focus = moreItem(identOrName);
        return focus ? focus.state == NSControlStateValueOn : -1;
    }
    if (NSMenuItem *mi = morePanelNamed(identOrName)) return [mi.title hasPrefix:@"Hide "];
    NSButton *b = (NSButton *)mapControl(identOrName);
    return b ? b.state == NSControlStateValueOn : -1;
}

// The operating style chosen in the Map's toolbar: a style by its id (its segment), else the menu beside them by an item's title
// (No Style, Reset, Save; Restore Previous Style through Info's popover), when enabled; whether it was there.
bool style(NSString *idOrTitle) {
    NSSegmentedControl *bar = (NSSegmentedControl *)mapControl(@"map.operatingstyle");
    NSPopUpButton *menu = (NSPopUpButton *)mapControl(@"map.operatingstyle.menu");
    NSUInteger seg = [@[ @"social", @"chasing", @"contest", @"portable" ] indexOfObject:idOrTitle];
    if (bar && seg != NSNotFound) {
        [bar setSelected:YES forSegment:(NSInteger)seg];
        [bar sendAction:bar.action to:bar.target];
        return true;
    }
    auto item = [&](NSString *title) -> NSInteger {
        [menu.menu.delegate menuNeedsUpdate:menu.menu];
        for (NSInteger k = 1; k < menu.menu.numberOfItems; ++k)
            if ([[menu.menu itemAtIndex:k].title hasPrefix:title] && [menu.menu itemAtIndex:k].enabled) return k;
        return -1;
    };
    if ([idOrTitle isEqualToString:@"Restore Previous Style"]) {
        NSInteger info = item(@"Info…");
        if (info < 0) return false;
        [menu.menu performActionForItemAtIndex:info];
        NSButton *restore = nil;
        for (NSWindow *w in NSApp.windows)
            if (w.visible && !restore) restore = (NSButton *)viewWithIdentifier(w.contentView, @"map.operatingstyle.restore");
        bool ok = restore.enabled;
        if (ok) [restore performClick:nil];
        for (NSWindow *w in [NSApp.windows copy])
            if (viewWithIdentifier(w.contentView, @"map.operatingstyle.info")) [w orderOut:nil];
        return ok;
    }
    NSInteger i = item(idOrTitle);
    if (i > 0) [menu.menu performActionForItemAtIndex:i];
    return i > 0;
}

// The style chosen now (its id, "" none).
std::string styleNow() {
    NSSegmentedControl *bar = (NSSegmentedControl *)mapControl(@"map.operatingstyle");
    NSArray<NSString *> *ids = @[ @"social", @"chasing", @"contest", @"portable" ];
    for (NSInteger k = 0; k < bar.segmentCount && k < (NSInteger)ids.count; ++k)
        if ([bar isSelectedForSegment:k]) return ids[(NSUInteger)k].UTF8String;
    return "";
}
}  // namespace

void checkEveryPanel(const std::string &when) { agreeAfter(when); }

#pragma mark - The panel table

// The panel table (PanelTable.mm): the layouts' ids, the Panels menu and the console's frames agree, and each panel shows from its Panels
// menu item and hides again. Last among the panels' checks, so what it opens and closes changes nothing a later check sees.
void panels() {
    NSMenu *menu = panelsMenu();
    const std::vector<std::string> &known = adif::layout::knownPanels();
    std::vector<std::pair<std::string, NSMenuItem *>> list = entries();
    std::string bad;
    for (const std::string &id : known) {
        size_t count = (size_t)std::count_if(list.begin(), list.end(), [&](const auto &e) { return e.first == id; });
        if (count != 1) bad += " " + id + ": " + std::to_string(count) + " entries;";
    }
    for (const auto &[id, mi] : list) {
        if (!contains(known, id.c_str())) bad += " " + id + ": not a layout id;";
        if (![mi.representedObject isEqual:@(id.c_str())]) bad += " " + id + ": its menu item stands for another;";
    }
    CHECK(menu && bad.empty() && list.size() == known.size() && (NSInteger)list.size() == menu.numberOfItems,
          "the panel table: one entry for each of the layouts' %zu panel ids, each with its Panels menu item (%zu items;%s)", known.size(),
          list.size(), bad.c_str());

    // The console's frame menu lists each panel in the Panels menu's order, then Empty; each item stands for that panel's id again.
    run("Start Logging");
    pump(0.5);
    NSWindow *console = windowIdentified(@"console.window");
    NSPopUpButton *contents = nil;
    std::function<void(NSView *)> seekChoice = [&](NSView *v) {
        if (!contents && [v isKindOfClass:NSPopUpButton.class] && [v.accessibilityLabel isEqualToString:@"Frame contents"])
            contents = (NSPopUpButton *)v;
        for (NSView *k in v.subviews) seekChoice(k);
    };
    if (console.visible) seekChoice(console.contentView);
    bad.clear();
    std::set<std::string> ids;
    for (size_t i = 0; contents && i < list.size(); ++i) {
        NSMenuItem *ci = (NSInteger)i < contents.numberOfItems ? [contents itemAtIndex:(NSInteger)i] : nil;
        NSString *stands = ci.representedObject;
        if (![ci.title isEqualToString:nameOf(list[i].second)] || ![stands isEqual:@(list[i].first.c_str())] ||
            !ids.insert(list[i].first).second)
            bad += " " + list[i].first + ": " +
                   (ci ? std::string(ci.title.UTF8String) + " " + (stands.UTF8String ?: "none") : std::string("none")) + ";";
    }
    NSMenuItem *none = contents.numberOfItems ? [contents itemAtIndex:contents.numberOfItems - 1] : nil;
    CHECK(contents && bad.empty() && contents.numberOfItems == (NSInteger)list.size() + 1 && [none.title isEqualToString:@"Empty"] &&
              !none.representedObject,
          "the console's frame menu: each panel in the Panels menu's order, each by its own panel id, then Empty (%ld items;%s)",
          (long)contents.numberOfItems, bad.c_str());
    [console performClose:nil];
    pump(0.3);

    // Each panel from its Panels menu item: shown (its menu item says Hide, a window of its panel's id shows), then hidden
    // again; each panel left as it was found.
    const std::map<std::string, bool> found = states();
    bad.clear();
    for (const auto &[id, mi] : entries()) {
        NSString *name = nameOf(mi);
        const std::map<std::string, bool> before = states();
        bool was = before.at(id);
        choose(id);
        bool firstShows = windowShows(id);
        NSString *first = states().at(id) ? [@"Hide " stringByAppendingString:name] : [@"Show " stringByAppendingString:name];
        choose(id);
        bool secondShows = windowShows(id);
        NSString *second = states().at(id) ? [@"Hide " stringByAppendingString:name] : [@"Show " stringByAppendingString:name];
        NSString *onTitle = was ? second : first, *offTitle = was ? first : second;
        bool on = was ? secondShows : firstShows, off = was ? firstShows : secondShows;
        if (![onTitle isEqualToString:[@"Hide " stringByAppendingString:name]] ||
            ![offTitle isEqualToString:[@"Show " stringByAppendingString:name]] || !on || off)
            bad += " " + id + " (" + onTitle.UTF8String + ", " + offTitle.UTF8String + ", window " + (on ? "shown" : "not shown") + " then " +
                   (off ? "shown" : "hidden") + ");";
        for (const auto &[other, shows] : before)  // another it opened: as it was
            if (states().at(other) != shows) choose(other);
    }
    CHECK(menu && bad.empty() && states() == found,
          "each panel from its Panels menu item: shown (Hide, its window shows), then hidden (Show), each left as it was (%s)", bad.c_str());

    // Each panel's own window (all made above) by what it takes (HIG Panels, Windows): one to look at, a panel (an NSPanel), becomes the
    // key window only when a control in it needs the keyboard or its title bar is clicked, so a click on it leaves the keyboard where it
    // was; one people type in is a normal window, key when clicked. A click can't show the difference here: the harness's application
    // is never active, and AppKit makes no window key for a click in an inactive application's window, whatever the property says; so
    // the property is checked, and the clicks are left to a check by hand.
    bad.clear();
    std::string keyOnly, normal;
    for (const auto &[id, mi] : entries()) {
        NSWindow *own = ownWindow(id);
        const bool panel = [own isKindOfClass:NSPanel.class];
        if (!own) bad += " " + id + ": no window;";
        else if (panel && !((NSPanel *)own).becomesKeyOnlyIfNeeded) bad += " " + id + ": a panel that becomes key when clicked;";
        else if (!panel && !own.canBecomeKeyWindow) bad += " " + id + ": a window that can't be key;";
        (panel ? keyOnly : normal) += (std::string)((panel ? keyOnly : normal).empty() ? "" : ", ") + id;
    }
    for (const char *typed : {"newqso", "logtable", "spots", "spotsources", "station"})
        if ([ownWindow(typed) isKindOfClass:NSPanel.class]) bad += std::string(" ") + typed + ": typed in, but a panel;";
    CHECK(bad.empty() && !keyOnly.empty(),
          "each panel's own window by what it takes: the panels to look at become the key window only when needed (%s); the others are "
          "normal windows, key when clicked (%s)%s",
          keyOnly.c_str(), normal.c_str(), bad.c_str());

    // Each panel's own window no smaller than its content needs: its least content size, the panel table's for it (the Map's follows its
    // panes, so it isn't here).
    const std::map<std::string, NSSize> least = {{"newqso", {420, 260}},      {"logtable", {520, 320}}, {"spots", {520, 320}},
                                                 {adif::layout::kStaticMap, {240, 160}}, {"qsodetails", {240, 160}}, {"aids", {300, 90}},
                                                 {"activity", {520, 320}},    {"clocks", {220, 90}},     {"spotsources", {320, 200}},
                                                 {"station", {320, 200}}};
    bad.clear();
    for (const auto &[id, size] : least)
        if (NSWindow *own = ownWindow(id); !own || !NSEqualSizes(own.contentMinSize, size))
            bad += " " + id + ": " + (own ? NSStringFromSize(own.contentMinSize).UTF8String : "no window") + ";";
    CHECK(bad.empty(), "each panel's own window keeps its least content size (%zu panels;%s)", least.size(), bad.c_str());

    // Layout Options' Visible Panels: each panel once, in its groups (not the Panels menu's order), a separator between them.
    std::string groups;
    bool under = false;
    for (NSMenuItem *mi in optionsMenu().itemArray) {
        if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.layouts.visible"]) under = true;
        else if (under && mi.action == NSSelectorFromString(@"frameToggled:")) groups += (groups.empty() || groups.back() == ' ' ? "" : ",") +
                                                                                        std::string([mi.representedObject UTF8String] ?: "?");
        else if (under && mi.isSeparatorItem) groups += " | ";
        else if (under) break;
    }
    CHECK(groups == std::string("newqso | logtable | spots,activity | ") + adif::layout::kStaticMap +
                        ",qsodetails | map | aids | clocks,spotsources,station | ",
          "Layout Options' Visible Panels: every panel in its group, the groups apart (%s)", groups.c_str());
}

#pragma mark - Every command

// Every command that shows, hides, moves or arranges a panel, each followed by the invariant's check (agreeAfter, which names the
// command); the commands that apply to a panel, for each panel. Each panel, the Map's panes, its operating style and its
// workflow left as they were found.
void commands() {
    const std::map<std::string, bool> found = states();
    const std::vector<std::pair<std::string, NSMenuItem *>> list = entries();
    panelStates();  // each made panel's view controller seen
    NSString *const toggles[3] = {@"map.sidebar.toggle", @"map.list.toggle", @"map.selected.toggle"};
    const int panesWere[3] = {mapState(toggles[0]), mapState(toggles[1]), mapState(toggles[2])};
    const std::string styleWas = styleNow();
    NSSegmentedControl *workflow = (NSSegmentedControl *)mapControl(@"map.workflow");
    const NSInteger workflowWas = workflow ? workflow.selectedSegment : -1;
    std::map<std::string, std::string> names;  // each panel's name, by id
    for (const auto &[id, mi] : list) names[id] = nameOf(mi).UTF8String;
    auto name = [&](const std::string &id) { return @(names[id].c_str()); };
    // A panel's closing, told by its host (ADIFPanelClosedNotification, PanelHost.h), counted by panel: once for each close, whichever
    // way it closes (its window's close button, its frame's).
    std::map<std::string, int> told, *tells = &told;
    std::string toldBad;
    id toldObserver = [NSNotificationCenter.defaultCenter addObserverForName:@"ADIFPanelClosedNotification" object:nil queue:nil
                                                                  usingBlock:^(NSNotification *n) {
                                                                      NSString *pid = [n.object valueForKey:@"panelId"];
                                                                      ++(*tells)[pid.UTF8String ?: "?"];
                                                                  }];
    auto toldOnce = [&](const std::string &id, int was, const char *how) {
        if (told[id] != was + 1) toldBad += " " + id + ", " + how + ": told " + std::to_string(told[id] - was) + ";";
    };
    auto shows = [&](const std::string &id) { return states().at(id); };
    auto viewOf = [&](const std::string &id) -> NSView * {
        NSViewController *vc = controllers()[id];
        return vc.viewLoaded ? vc.view : nil;
    };
    // The Panels menu's item for a panel, then the check; "Show" or "Hide" as it says, and where the console is.
    auto menuToggle = [&](const std::string &id) {
        bool was = shows(id);
        choose(id, 0);
        agreeAfter("the Panels menu's " + std::string(was ? "Hide " : "Show ") + names[id] +
                   (was ? "" : consoleWindow().visible ? ", the console open" : ", the console closed"));
    };
    auto menuShow = [&](const std::string &id) {
        if (!shows(id)) menuToggle(id);
    };
    auto menuHide = [&](const std::string &id) {
        if (shows(id)) menuToggle(id);
    };
    auto closeConsole = [&](const std::string &how) {
        if (!consoleWindow().visible) return;
        [[consoleWindow() standardWindowButton:NSWindowCloseButton] performClick:nil];
        agreeAfter(how);
    };
    closeConsole("the console's close button, as it was found open");
    const int keyRunsClosed = saveLayoutKeyRuns();  // Save Layout As... unavailable: the console closed

    // The console closed: each panel from the Panels menu, its window's close button, and its own Close button where it has one (New QSO
    // and the tool panes: the Log Table, Spots, Sync Activity).
    for (const auto &[id, mi] : list) {
        menuHide(id);
        menuShow(id);
        const int toldWas = told[id];
        [[ownWindow(id) standardWindowButton:NSWindowCloseButton] performClick:nil];
        toldOnce(id, toldWas, "its window's close button");
        agreeAfter(names[id] + "'s window closed by its close button");
        menuShow(id);
        if (NSButton *close = viewOf(id) ? findButton(viewOf(id), @"Close") : nil) {
            [close performClick:nil];
            agreeAfter(names[id] + "'s own Close button, in its window");
            menuShow(id);
        }
        menuHide(id);
    }
    // The menu commands that open a panel (New QSO's, the Log Table's and Spots & Hunting's are Nextpad++'s toolbar buttons too), in its
    // own window or in the one window's view that has it.
    for (auto [command, id] : {std::pair{"Map & Explorer...", "map"}, std::pair{"On the Air Map...", "map"},
                               std::pair{"Log Table...", "logtable"}, std::pair{"Spots & Hunting...", "spots"},
                               std::pair{"Sync Activity...", "activity"}, std::pair{"New QSO...", "newqso"}}) {
        runItem(command);
        agreeAfter(std::string("the menu command ") + command);
        closeConsole(std::string("the console's close button, after ") + command);
        menuHide(id);
    }

    // The Map's commands in the menu bar (Map & Spots ▸ Interactive Map): each dimmed while the Map doesn't show (HIG Menus), but
    // Operating Style, whose styles set up the Operating view's Map wherever it is.
    {
        NSMenu *menu = mapCommandsMenu();
        [menu.delegate menuNeedsUpdate:menu];
        [menu update];
        std::string on;
        int commands = 0;
        bool styles = false;
        for (NSMenuItem *mi in menu.itemArray)
            if (mi.identifier) {
                ++commands;
                if ([mi.identifier isEqualToString:@"map.command.operatingstyle"]) styles = mi.enabled;
                else if (mi.enabled) on += std::string(" ") + mi.identifier.UTF8String;
            }
        CHECK(menu && commands >= 20 && on.empty() && styles && !shows("map"),
              "the menu bar's Interactive Map: each of its %d commands dimmed while the Map doesn't show (%s), Operating Style not (%d)",
              commands, on.empty() ? "none enabled" : on.c_str(), styles);
    }

    // The Map's More ▸ Panels: each panel's item, Show and Hide (the console closed, each opens in its window; open, in its frame or
    // its window); none while the Map is in a frame, where the console's toolbar has them.
    menuShow("map");
    auto mapButtons = [&](const std::string &where) {
        for (const auto &[id, mi] : list) {
            int was = mapState(name(id));
            if (was < 0) continue;
            for (int k = 0; k < 2; ++k) {
                mapClick(name(id));
                agreeAfter("the Map's More: " + std::string((was ^ k) ? "Hide " : "Show ") + names[id] + where);
            }
        }
    };
    mapButtons(", the console closed");
    // Its panes' buttons, off and on, the selected panel's own Hide, and Focus Map twice.
    auto paneButtons = [&](const std::string &where) {
        const char *paneNames[3] = {"Sidebar", "List", "Selected"};
        for (int i = 0; i < 3; ++i)
            for (int k = 0; k < 2; ++k) {
                int was = mapState(toggles[i]);
                mapClick(toggles[i]);
                agreeAfter(std::string("the Map's ") + paneNames[i] + " button " + (was ? "off" : "on") + where);
            }
        if (mapState(toggles[2]) == 1 && mapClick(@"map.selected.close")) {
            agreeAfter("the selected panel's Hide button" + where);
            mapClick(toggles[2]);
            agreeAfter("the Map's Selected button on" + where);
        }
        for (int k = 0; k < 2; ++k) {
            mapClick(@"map.toolbar.focus");
            agreeAfter(std::string("Focus Map") + (k ? " again" : "") + where);
        }
    };

    // The Map's commands (MapCommands.mm): from the menu bar's Interactive Map, each enabled while the Map shows and acting on it
    // wherever it is; in a console frame, More's actions from its ⋯ menu too, the same commands. Each followed by the check, and by
    // one that it did what it says: Focus Map, the panes' Show and Hide, the toolbar's, a workflow, Find on Map, Copy Map, Save View…,
    // Export PNG…, Map Display…, Space Weather…, the watch list's alerts, the opportunities, the list's rows and Center on Selection.
    std::string commandsSaid;
    auto mapCommands = [&](const std::string &where, NSView *frame) {
        std::string bad;
        NSWindow *w = frame ? consoleWindow() : ownWindow("map");
        auto note = [&](bool ok, const std::string &what) {
            if (!ok) bad += "; " + what;
        };
        // In a frame, its ⋯ menu: More's actions after the frame's own, the same commands as the menu bar's, enabled.
        std::vector<NSView *> menus = {nil};
        if (frame) {
            menus.push_back(frame);
            std::string ids;
            for (NSMenuItem *mi in headerOf(frame).actions.menu.itemArray)
                if ([mi.identifier hasPrefix:@"map.command."])
                    ids += std::string(ids.empty() ? "" : " ") + mi.identifier.UTF8String + (mi.enabled ? "" : " (off)");
            note(ids == "map.command.find map.command.focus map.command.saveview map.command.copy map.command.export",
                 "the ⋯ menu's Map commands: " + ids);
        }
        for (NSView *in : menus) {
            const std::string from = in ? "the ⋯ menu's " : "the menu bar's ";
            for (int k = 0; k < 2; ++k) {
                const int before[3] = {mapState(toggles[0]), mapState(toggles[1]), mapState(toggles[2])};
                const bool alone = !before[0] && !before[1] && !before[2];
                note(chooseMapCommand(@"map.command.focus", in), from + "Focus Map not enabled");
                agreeAfter(from + "Focus Map" + (k ? " again" : "") + where);
                const bool nowAlone = !mapState(toggles[0]) && !mapState(toggles[1]) && !mapState(toggles[2]);
                note(nowAlone != alone && (mapCommand(@"map.command.focus", in).state == NSControlStateValueOn) == nowAlone,
                     from + "Focus Map " + (alone ? "didn't bring the panes back" : "didn't leave the map alone, ticked"));
            }
            [w makeFirstResponder:nil];
            note(chooseMapCommand(@"map.command.find", in), from + "Find on Map not enabled");
            agreeAfter(from + "Find on Map" + where);
            NSView *field = mapControl(@"map.find");
            auto inField = [&] {  // the field, or its field editor (the toolbar's search item begins its search a turn later)
                NSResponder *r = w.firstResponder;
                return field && (r == field || ([r isKindOfClass:NSText.class] && ((NSText *)r).delegate == (id)field));
            };
            note(waitUntil(inField, 2), from + "Find on Map: the keyboard not in the search field");
            [w makeFirstResponder:nil];
            [gClipboard clearContents];
            note(chooseMapCommand(@"map.command.copy", in), from + "Copy Map not enabled");
            agreeAfter(from + "Copy Map" + where);
            note([gClipboard dataForType:NSPasteboardTypePNG].length > 1000, from + "Copy Map: no PNG on the clipboard");
            note(chooseMapCommand(@"map.command.saveview", in), from + "Save View… not enabled");
            agreeAfter(from + "Save View…" + where);
            NSWindow *asking = nil;  // the popover's window (shown a turn later when the menu bar's left it closing)
            waitUntil([&] {
                for (NSWindow *o in NSApp.windows)
                    if (o.visible && viewWithIdentifier(o.contentView, @"map.views.name")) asking = o;
                return asking != nil;
            }, 2);
            if (asking) closePopover(asking);
            note(asking != nil, from + "Save View… didn't ask for the view's name");
            NSString *dir = [tmp stringByAppendingPathComponent:[NSString stringWithFormat:@"map-commands-%zu", commandsSaid.size()]];
            [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
            setenv("ADIFLINT_TEST_SAVE_DIR", dir.UTF8String, 1);
            note(chooseMapCommand(@"map.command.export", in), from + "Export PNG… not enabled");
            unsetenv("ADIFLINT_TEST_SAVE_DIR");
            agreeAfter(from + "Export PNG…" + where);
            NSArray *saved = [NSFileManager.defaultManager contentsOfDirectoryAtPath:dir error:nil];
            note(saved.count == 1 && [saved.firstObject hasSuffix:@".png"], from + "Export PNG… saved no PNG");
            commandsSaid += from + "five" + where + "; ";
        }
        // The menu bar's alone: the panes' Show and Hide, each twice, titled as each is now.
        const char *paneIds[3] = {"sidebar", "list", "selected"}, *paneNames[3] = {"Sidebar", "List", "Selected Panel"};
        for (int i = 0; i < 3; ++i)
            for (int k = 0; k < 2; ++k) {
                NSString *ident = [@"map.command." stringByAppendingString:@(paneIds[i])];
                const int was = mapState(toggles[i]);
                NSString *title = mapCommand(ident).title;
                note([title isEqualToString:[NSString stringWithFormat:@"%@ %s", was ? @"Hide" : @"Show", paneNames[i]]],
                     std::string("the ") + paneNames[i] + " command titled " + title.UTF8String);
                note(chooseMapCommand(ident), std::string("the ") + paneNames[i] + " command not enabled");
                agreeAfter(std::string("the menu bar's ") + title.UTF8String + where);
                note(mapState(toggles[i]) == !was, std::string("the ") + paneNames[i] + " command didn't show or hide it");
            }
        // Its own window's toolbar, as a View menu has it: Show and Hide, each titled as it is now; Customize Toolbar…'s palette, closed
        // by Done. Both dimmed in a frame, where the window is the console's.
        if (frame)
            note(!mapCommand(@"map.command.toolbar").enabled && !mapCommand(@"map.command.customizetoolbar").enabled,
                 "Show Toolbar or Customize Toolbar… enabled in a frame");
        else {
            NSToolbar *t = w.toolbar;
            for (int k = 0; k < 2; ++k) {
                const bool was = t.visible;
                NSString *title = mapCommand(@"map.command.toolbar").title;
                note([title isEqualToString:was ? @"Hide Toolbar" : @"Show Toolbar"],
                     std::string("the toolbar's command titled ") + title.UTF8String);
                note(chooseMapCommand(@"map.command.toolbar"), "Show Toolbar not enabled");
                agreeAfter(std::string("the menu bar's ") + title.UTF8String + where);
                note(t.visible == !was, std::string(title.UTF8String) + " didn't");
            }
            note(chooseMapCommand(@"map.command.customizetoolbar"), "Customize Toolbar… not enabled");
            pump(0.6);
            const bool palette = t.customizationPaletteIsRunning;
            NSWindow *sheet = w.attachedSheet;
            if (NSButton *done = sheet ? findButton(sheet.contentView, @"Done") : nil) [done performClick:nil];
            else if (sheet) [w endSheet:sheet];
            pump(0.5);
            agreeAfter("the menu bar's Customize Toolbar…" + where);
            note(palette && !t.customizationPaletteIsRunning && !w.attachedSheet && t.visible,
                 "Customize Toolbar…: no palette, or Done didn't close it");
        }
        // A workflow and back, ticked as the toolbar's control is.
        NSSegmentedControl *flows = (NSSegmentedControl *)mapControl(@"map.workflow");
        const NSInteger flowWas = flows.selectedSegment, flowTo = flowWas == 0 ? 1 : 0;
        for (NSInteger to : {flowTo, flowWas}) {
            note(chooseMapSubcommand(@"map.command.workflow", to), "the workflow " + std::to_string(to) + " not chosen");
            agreeAfter("the menu bar's Workflow ▸ " + std::to_string(to) + where);
            NSMenuItem *ticked = nil;
            for (NSMenuItem *mi in mapCommand(@"map.command.workflow").submenu.itemArray)
                if (mi.state == NSControlStateValueOn) ticked = mi;
            note(flows.selectedSegment == to && ticked.tag == to, "the workflow " + std::to_string(to) + " not in force or not ticked");
        }
        // Map Display…: Settings at its page.
        const bool settingsWere = settingsWindow().visible;
        NSString *pageWas = settingsPageShown();
        note(chooseMapCommand(@"map.command.display"), "Map Display… not enabled");
        settle();
        note(settingsWindow().visible && [settingsPageShown() isEqualToString:@"map-display"], "Map Display… didn't show Settings at its page");
        if (pageWas) showSettingsPage(pageWas);
        if (!settingsWere) closeSettings();
        // Space Weather…: its popover; the watch list's alerts: the bell's menu, as a submenu.
        note(chooseMapCommand(@"map.command.spaceweather"), "Space Weather… not enabled");
        pump(0.2);
        bool weather = false;
        for (NSWindow *o in [NSApp.windows copy])
            if (o.visible && viewWithIdentifier(o.contentView, @"map.solar.on")) weather = true, closePopover(o);
        note(weather, "Space Weather… showed no popover");
        NSMenuItem *alerts = mapCommand(@"map.command.alerts");
        note(alerts.enabled && alerts.submenu.numberOfItems >= 2, "the watch list's alerts: no submenu");
        // The opportunities, each way (with no spot to go to, nothing chosen); the list's rows and Center on Selection, as the map's list
        // and selection let them.
        for (NSString *ident in @[ @"map.command.nextopportunity", @"map.command.previousopportunity" ]) {
            note(chooseMapCommand(ident), std::string(ident.UTF8String) + " not enabled");
            agreeAfter(std::string("the menu bar's ") + mapCommand(ident).title.UTF8String + where);
        }
        NSTableView *rows = (NSTableView *)viewWithIdentifier(w.contentView, @"map.list.table");
        const bool listed = rows && rows.numberOfRows > 0 && mapState(toggles[1]) == 1;
        note(mapCommand(@"map.command.nextrow").enabled == listed && mapCommand(@"map.command.previousrow").enabled == listed,
             std::string("the list's rows ") + (listed ? "dimmed with rows listed" : "enabled with none listed"));
        if (listed) {
            chooseMapCommand(@"map.command.nextrow");
            agreeAfter("the menu bar's Next in List" + where);
            note(rows.selectedRow >= 0 && mapCommand(@"map.command.center").enabled, "Next in List chose no row, or Center on Selection dimmed");
            chooseMapCommand(@"map.command.center");
            agreeAfter("the menu bar's Center on Selection" + where);
        }
        // The keys (MapCommands.mm's table): each shown by its command in the menu bar's Interactive Map, none in the ⋯ menu (the frame's
        // context menu too); no key twice in the plugin's menu. While the Map has the keyboard (its own window key, or the console's
        // routing with the keyboard in the map) the Map takes each, before the menu bar: Focus Map's and the toolbar's do what they say,
        // Find on Map's (and ⌘F) put the keyboard in the search field; the others taken, as they can run or with a beep.
        {
            static const std::pair<const char *, const char *> kKeysShown[] = {
                {"find", "⌥⌘F"}, {"nextopportunity", "⌥⌘G"}, {"previousopportunity", "⌥⇧⌘G"}, {"nextrow", "⌥⌘]"}, {"previousrow", "⌥⌘["},
                {"center", "⌘L"}, {"watch", "⌘D"}, {"newqso", "⌘↩"}, {"toolbar", "⌥⌘T"}, {"focus", "⌥⌘K"},
            };
            std::string shown;
            int keyed = 0;
            for (NSMenuItem *mi in mapCommandsMenu().itemArray)
                if (mi.keyEquivalent.length) ++keyed;
            for (const auto &[name, key] : kKeysShown) {
                NSMenuItem *mi = mapCommand([@"map.command." stringByAppendingString:@(name)]);
                if (keyShown(mi) != key) shown += std::string(" ") + name + "=" + keyShown(mi);
            }
            note(shown.empty() && keyed == (int)std::size(kKeysShown), "the menu bar's keys:" + shown + " (" + std::to_string(keyed) + " keyed)");
            if (frame) {
                std::string keyedThere;
                for (NSMenuItem *mi in headerOf(frame).actions.menu.itemArray)
                    if (mi.keyEquivalent.length) keyedThere += " " + keyShown(mi);
                note(keyedThere.empty(), "the ⋯ menu shows keys:" + keyedThere);
            }
            NSMenu *plugin = mapCommandsMenu();
            while (plugin.supermenu && plugin.supermenu != NSApp.mainMenu) plugin = plugin.supermenu;
            std::map<std::string, std::string> taken;
            std::string twice;
            std::function<void(NSMenu *)> walk = [&](NSMenu *m) {
                for (NSMenuItem *mi in m.itemArray) {
                    if (std::string k = keyShown(mi); !k.empty()) {
                        if (taken.count(k)) twice += " " + k + " (" + taken[k] + ", " + mi.title.UTF8String + ")";
                        taken[k] = mi.title.UTF8String;
                    }
                    if (mi.submenu) walk(mi.submenu);
                }
            };
            walk(plugin);
            note(twice.empty(), "a key twice in the plugin's menu:" + twice);
            // The keyboard in the Map: anywhere in its own window; in a frame, the map itself.
            NSMutableArray *maps = [NSMutableArray array];
            collect(w.contentView, NSClassFromString(@"ADIFMapView"), maps);
            [w makeFirstResponder:frame ? maps.firstObject : nil];
            const NSEventModifierFlags cmd = NSEventModifierFlagCommand, opt = NSEventModifierFlagOption;
            for (int k = 0; k < 2; ++k) {
                const bool alone = !mapState(toggles[0]) && !mapState(toggles[1]) && !mapState(toggles[2]);
                note(pressKey(w, @"k", opt | cmd), "⌥⌘K not taken");
                agreeAfter("⌥⌘K (Focus Map)" + where);
                note(alone != (!mapState(toggles[0]) && !mapState(toggles[1]) && !mapState(toggles[2])), "⌥⌘K didn't Focus Map");
            }
            if (!frame)
                for (int k = 0; k < 2; ++k) {
                    const bool was = w.toolbar.visible;
                    note(pressKey(w, @"t", opt | cmd) && w.toolbar.visible == !was, "⌥⌘T didn't show or hide the toolbar");
                    agreeAfter("⌥⌘T (Show/Hide Toolbar)" + where);
                }
            for (NSEventModifierFlags mods : {opt | cmd, cmd}) {
                if (frame) [w makeFirstResponder:maps.firstObject];
                else [w makeFirstResponder:nil];
                const bool took = pressKey(w, @"f", mods);
                agreeAfter(std::string(mods & opt ? "⌥⌘F" : "⌘F") + " (Find on Map)" + where);
                NSView *field = mapControl(@"map.find");
                note(took && waitUntil([&] {
                         NSResponder *r = w.firstResponder;
                         return field && (r == field || ([r isKindOfClass:NSText.class] && ((NSText *)r).delegate == (id)field));
                     }, 2),
                     std::string(mods & opt ? "⌥⌘F" : "⌘F") + " didn't put the keyboard in the search field");
            }
            [w makeFirstResponder:frame ? maps.firstObject : nil];
            std::string untaken;
            const std::tuple<NSString *, NSEventModifierFlags, const char *> others[] = {
                {@"g", opt | cmd, "⌥⌘G"}, {@"g", opt | NSEventModifierFlagShift | cmd, "⌥⇧⌘G"}, {@"]", opt | cmd, "⌥⌘]"},
                {@"[", opt | cmd, "⌥⌘["}, {@"l", cmd, "⌘L"}, {@"d", cmd, "⌘D"}, {@"d", cmd, "⌘D again"}, {@"\r", cmd, "⌘↩"},
            };
            for (const auto &[k, mods, said] : others)
                if (!pressKey(w, k, mods)) untaken += std::string(" ") + said;
            agreeAfter("the Map's other keys" + where);
            note(untaken.empty(), "the Map didn't take" + untaken);
            [w makeFirstResponder:nil];
        }
        CHECK(bad.empty(), "the Map's commands%s: from the menu bar's Interactive Map%s, each did what it says (%s%s)", where.c_str(),
              frame ? " and the frame's ⋯ menu" : "", listed ? "the list's rows too" : "no rows listed", bad.c_str());
    };
    mapCommands(", in its own window", nil);

    // New QSO's buttons: Spots... (Spots), and View Contact Details (QSO Details) while its lookup has facts.
    menuShow("newqso");
    if (NSButton *spots = findButton(viewOf("newqso"), @"Spots…")) {
        menuHide("spots");
        [spots performClick:nil];
        agreeAfter("New QSO's Spots... button");
        menuHide("spots");
    }
    NSTextField *call = qsoControl(qsoWindow(), @"CALL");
    NSString *callWas = [call.stringValue copy] ?: @"";
    menuHide("qsodetails");
    call.stringValue = @"DL2XYZ";
    [NSNotificationCenter.defaultCenter postNotificationName:NSControlTextDidChangeNotification object:call];
    NSButton *link = (NSButton *)viewWithIdentifier(viewOf("newqso"), @"qso.lookup.details");
    waitUntil([&] { return !link.hidden; }, 5);
    [link performClick:nil];
    agreeAfter("New QSO's View Contact Details");
    menuHide("qsodetails");
    call.stringValue = callWas;
    [NSNotificationCenter.defaultCenter postNotificationName:NSControlTextDidChangeNotification object:call];
    menuHide("newqso");

    // Settings: a section's button that shows it as a panel (its heading's), and Show It in its place while it is one.
    NSWindow *settings = settingsWindow();
    const bool settingsWere = settings.visible;
    NSString *pageWas = settingsPageShown();
    runItem("Settings...");
    for (const auto &[id, section] : kSections) {
        menuHide(id);
        openSettingsGroup(settingsWindow(), section.first);
        [(NSButton *)viewWithIdentifier(settingsWindow().contentView, [section.first stringByAppendingString:@".openpanel"]) performClick:nil];
        agreeAfter("Settings' button showing " + names[id] + " as a panel");
        [(NSButton *)viewWithIdentifier(settingsWindow().contentView, [section.first stringByAppendingString:@".showpanel"]) performClick:nil];
        agreeAfter("Settings' Show It, " + names[id] + " a panel");
        menuHide(id);
    }
    if (pageWas) showSettingsPage(pageWas);
    if (!settingsWere) closeSettings();

    // The console: Start Logging; then each panel put in it from Layout Options, closed from its frame's ⋯ menu, back in its
    // place from the Panels menu, closed by its frame's close button and by its own Close button where it has one, and taken out of
    // the console again from Layout Options. The Map last, the Log Table beside it, so that no close is the console's last.
    runItem("Start Logging");
    agreeAfter("Start Logging, the console closed");
    const int keyRunsOpen = saveLayoutKeyRuns();  // and available, the console open
    CHECK(keyRunsClosed == 0 && keyRunsOpen == 1,
          "a menu item's key equivalent runs only while validation enables it: Save Layout As..., given ⌃⌥⌘L, ran %d times from the key "
          "with the console closed (unavailable) and %d with it open", keyRunsClosed, keyRunsOpen);
    auto reset = [&]() {
        if (option(@"org.nextpad.adiflint.layouts.reset")) agreeAfter("Layout Options: Restore Default Layout");
    };
    reset();
    auto tick = [&](const std::string &id) {
        bool was = frameWith(names[id]) != nil;
        option(name(id));
        agreeAfter("Layout Options: " + names[id] + (was ? " unticked" : " ticked"));
    };
    auto inConsole = [&](const std::string &id) {
        if (!frameWith(names[id])) tick(id);
    };
    // "{Panel} Settings..." in a frame's ⋯ menu: for the panels with a Settings page of their own, and those alone, each opening
    // Settings at its page, shown and named (its window titled by it). Settings left as it was.
    const std::map<std::string, NSString *> kSettingsPages = {{"newqso", @"station"}, {"map", @"map-display"}, {"spots", @"spot-sources"},
                                                              {"activity", @"sync"}};
    std::string settingsSeen, settingsBad;
    auto settingsItem = [&](const std::string &id) {
        NSView *frame = frameWith(names[id]);
        NSPopUpButton *more = headerOf(frame).actions;
        [more.menu.delegate menuNeedsUpdate:more.menu];
        NSMenuItem *item = nil;
        for (NSMenuItem *mi in more.menu.itemArray)
            if ([mi.identifier isEqualToString:@"frame.actions.settings"]) item = mi;
        const bool expected = kSettingsPages.count(id);
        if (!frame || (bool)item != expected) {
            settingsBad += "; " + names[id] + (!frame ? ": no frame" : item ? ": an item it shouldn't have" : ": no item");
            return;
        }
        if (!item) return;
        NSString *key = kSettingsPages.at(id), *title = [NSString stringWithFormat:@"%s Settings…", names[id].c_str()];
        NSWindow *settings = settingsWindow();
        const bool settingsWere = settings.visible;
        NSString *pageWas = settingsPageShown();
        [more.menu performActionForItemAtIndex:[more.menu indexOfItem:item]];
        settle();
        settings = settingsWindow();
        NSString *row = settingsNavRow(key).textField.stringValue ?: @"";
        const bool shown = settings.visible && [settingsPageShown() isEqualToString:key] && [settingsPageChosen() isEqualToString:key] &&
                           row.length && [settings.title isEqualToString:row];
        settingsSeen += std::string(settingsSeen.empty() ? "" : ", ") + item.title.UTF8String + " → " + (settings.title.UTF8String ?: "none");
        if (![item.title isEqualToString:title] || !shown)
            settingsBad += "; " + names[id] + ": \"" + item.title.UTF8String + "\" showed " + (settingsPageShown().UTF8String ?: "nothing") +
                           (settings.visible ? "" : " (Settings not shown)") + ", titled " + (settings.title.UTF8String ?: "none");
        if (pageWas) showSettingsPage(pageWas);
        if (!settingsWere) closeSettings();
    };
    auto frameCommands = [&](const std::string &id) {
        inConsole(id);
        settingsItem(id);
        act(frameWith(names[id]), @"frame.actions.close");
        agreeAfter("the ⋯ menu's Close " + names[id]);
        menuShow(id);
        const int toldWas = told[id];
        [headerOf(frameWith(names[id])).close performClick:nil];
        toldOnce(id, toldWas, "its frame's close button");
        agreeAfter("a frame's close button, " + names[id]);
        if (NSButton *close = viewOf(id) ? findButton(viewOf(id), @"Close") : nil) {
            inConsole(id);
            [close performClick:nil];
            agreeAfter(names[id] + "'s own Close button, in its frame");
        }
        inConsole(id);
        tick(id);
    };
    for (const auto &[id, mi] : list)
        if (id != "map") frameCommands(id);
    inConsole("logtable");
    frameCommands("map");
    reset();
    CHECK(settingsBad.empty() && std::count(settingsSeen.begin(), settingsSeen.end(), ',') + 1 == (long)kSettingsPages.size(),
          "a frame's ⋯ menu has \"{Panel} Settings...\" for the panels with a Settings page of their own, and those alone, each opening "
          "Settings at its page, shown and named (%s%s)",
          settingsSeen.c_str(), settingsBad.c_str());

    // A frame's other commands: Add Tab (a panel not shown, and one from another frame), a tab chosen, Move to Its Own Frame, Split
    // Right and Split Down, Side by Side and One Above the Other, Move Frame to each edge; its menu of what it shows (a panel not shown,
    // one in another frame, Empty); a frame dragged onto another (its middle, its header, near its edge); Escape in the Log Table's frame.
    act(frameWith("QSO"), @"frame.actions.addtab", @"Clocks");
    agreeAfter("the ⋯ menu's Add Tab, Clocks not shown");
    act(frameWith("Clocks"), @"frame.actions.addtab", @"Log Table");
    agreeAfter("the ⋯ menu's Add Tab, the Log Table from its frame");
    chooseTab(frameWith("QSO"), @"QSO");
    agreeAfter("a frame's tab, QSO");
    {  // A frame's header's context menu is its ⋯ menu (HIG, Pull-down buttons): the same items, from the same builder.
        size_t frameCount = 0;
        std::string bad;
        const int menus = headerMenusAgree(frameCount, bad);
        CHECK(frameCount >= 2 && menus >= (int)frameCount * 9 && bad.empty(),  // a title with no text is no part
              "the header's context menu is its ⋯ menu: in every frame, a right-click and a Control-click on each part of its header (its "
              "menu or tabs, its title, ⋯, its close button, the header between them) and VoiceOver's Show Menu on the frame show the ⋯ "
              "menu's items, with the same titles, identifiers, actions, targets, enablement and ticks (%d menus in %zu frames%s)",
              menus, frameCount, bad.c_str());
    }
    {  // Each header control hit within 20 × 20 at least (HIG, Accessibility), in frames with a menu and with tabs.
        std::string bad;
        const int controls = hitRegionsUnlike(bad);
        CHECK(controls >= (int)frames().size() * 3 && frames().size() >= 2 && bad.empty(),
              "every frame header's control hit within 20 × 20 points at least: its menu or tabs, ⋯ and its close button each hit at the "
              "corners of a 20-point square about its centre, and as big (%d controls in %zu frames%s)",
              controls, frames().size(), bad.c_str());
    }
    {  // The language changed with the console open (Nextpad++'s, which the plugin follows, and back): every frame's ⋯ menu, its
       // header's context menu and its header's names, tooltips and menu of what it shows in German at once, with no restart; then English.
        NSData *data =
            [NSData dataWithContentsOfFile:[[@(argv[1]) stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"lang/de.json"]];
        NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSDictionary *german =
            [json isKindOfClass:NSDictionary.class] && [json[@"strings"] isKindOfClass:NSDictionary.class] ? json[@"strings"] : @{};
        auto language = [](const char *code) {
            if (code) setenv("ADIFLINT_TEST_HOST_LANGUAGE", code, 1);
            else unsetenv("ADIFLINT_TEST_HOST_LANGUAGE");
            [NSNotificationCenter.defaultCenter postNotificationName:@"NPPLocalizationChanged" object:nil];
            settle();
        };
        std::string before, inGerman, after;
        frameTextsUnlike(@{}, names, before);
        language("de");
        const int looked = frameTextsUnlike(german, names, inGerman);
        language(nullptr);
        frameTextsUnlike(@{}, names, after);
        CHECK(german.count && looked > 100 && before.empty() && inGerman.empty() && after.empty(),
              "a language change with the console open: every frame's ⋯ menu, header's context menu, menu of what it shows, tabs, tooltips "
              "and VoiceOver's names in German at once (%d texts in %zu frames), and in English again after (before%s; in German%s; after%s)",
              looked, frames().size(), before.empty() ? ": as English" : before.c_str(), inGerman.empty() ? ": as its table" : inGerman.c_str(),
              after.empty() ? ": as English" : after.c_str());
    }
    {  // Each panel's own window titled by its entry in the language chosen, and its frame with it while it is in the console: Nextpad++'s
       // language changed to each of the five tables' in turn, then back to English, with no restart (the panels' windows made by
       // panels(); the console open, some panels in it, the others' windows shown or not).
        auto language = [](const char *code) {
            if (code) setenv("ADIFLINT_TEST_HOST_LANGUAGE", code, 1);
            else unsetenv("ADIFLINT_TEST_HOST_LANGUAGE");
            [NSNotificationCenter.defaultCenter postNotificationName:@"NPPLocalizationChanged" object:nil];
            settle();
        };
        NSString *dir = [[@(argv[1]) stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"lang"];
        std::string bad, said;
        int windows = 0, framesSeen = 0, tables = 0;
        for (const char *code : {"de", "es", "fr", "ja", "ko", (const char *)nullptr}) {
            NSDictionary *strings = @{};
            if (code) {
                NSData *data = [NSData dataWithContentsOfFile:[dir stringByAppendingFormat:@"/%s.json", code]];
                NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
                if ([json isKindOfClass:NSDictionary.class] && [json[@"strings"] isKindOfClass:NSDictionary.class])
                    strings = json[@"strings"], ++tables;
            }
            language(code);
            NSString *map = names.count("map") ? @(names.at("map").c_str()) : @"";
            map = [strings[map] isKindOfClass:NSString.class] ? strings[map] : map;
            waitUntil([&] { return [ownWindow("map").title hasPrefix:map]; }, 5);  // the Map's module retitles it as its log is checked again
            std::string unlike;
            windows = windowTitlesUnlike(strings, names, framesSeen, unlike);
            said += std::string(said.empty() ? "" : ", ") + (code ?: "en") + " " + std::to_string(windows) + " windows, " +
                    std::to_string(framesSeen) + " frames";
            if (!unlike.empty()) bad += std::string(" in ") + (code ?: "English") + unlike;
        }
        CHECK(tables == 5 && windows == (int)names.size() && framesSeen >= 2 && bad.empty(),
              "a language change, each of the five and back to English: every panel's own window titled by its entry in the language "
              "chosen, its content titled the same, and each console frame's title what its panel's window adds to that name, with no "
              "restart (%s%s)",
              said.c_str(), bad.c_str());
    }
    act(frameWith("QSO"), @"frame.actions.split");
    agreeAfter("the ⋯ menu's Move QSO to Its Own Frame");
    act(frameWith("Interactive Map"), @"frame.actions.splitright", @"QSO Details");
    agreeAfter("the ⋯ menu's Split Right, QSO Details not shown");
    act(frameWith("Interactive Map"), @"frame.actions.splitdown", @"Clocks");
    agreeAfter("the ⋯ menu's Split Down, Clocks from another frame");
    act(frameWith("Clocks"), @"frame.actions.sidebyside");
    agreeAfter("the ⋯ menu's Side by Side");
    act(frameWith("Clocks"), @"frame.actions.oneabove");
    agreeAfter("the ⋯ menu's One Above the Other");
    for (NSString *edge in @[ @"To the Left Edge", @"To the Right Edge", @"To the Top Edge", @"To the Bottom Edge" ]) {
        act(frameWith("Clocks"), @"frame.actions.move", edge);
        agreeAfter(std::string("the ⋯ menu's Move Frame ") + edge.UTF8String);
    }
    chooseIn(frameWith("Clocks"), @"Static Map");
    agreeAfter("a frame's menu, the Static Map in place of Clocks");
    chooseIn(frameWith("Static Map"), @"QSO");
    agreeAfter("a frame's menu, QSO from another frame");
    chooseIn(frameWith("Static Map"), @"Empty");
    agreeAfter("a frame's menu, Empty");
    reset();
    // The same actions from a frame's header's context menu: a right-click on the header, a Control-click every other time.
    actFromHeader(frameWith("QSO"), @"frame.actions.addtab", @"Clocks", false);
    agreeAfter("the header's context menu's Add Tab, Clocks not shown");
    actFromHeader(frameWith("Clocks"), @"frame.actions.addtab", @"Log Table", true);
    agreeAfter("the header's context menu's Add Tab, the Log Table from its frame (a Control-click)");
    chooseTab(frameWith("QSO"), @"QSO");
    agreeAfter("a frame's tab, QSO, again");
    actFromHeader(frameWith("QSO"), @"frame.actions.split", nil, false);
    agreeAfter("the header's context menu's Move QSO to Its Own Frame");
    actFromHeader(frameWith("Interactive Map"), @"frame.actions.splitright", @"QSO Details", true);
    agreeAfter("the header's context menu's Split Right, QSO Details not shown (a Control-click)");
    actFromHeader(frameWith("Interactive Map"), @"frame.actions.splitdown", @"Clocks", false);
    agreeAfter("the header's context menu's Split Down, Clocks from another frame");
    actFromHeader(frameWith("Clocks"), @"frame.actions.sidebyside", nil, true);
    agreeAfter("the header's context menu's Side by Side (a Control-click)");
    actFromHeader(frameWith("Clocks"), @"frame.actions.oneabove", nil, false);
    agreeAfter("the header's context menu's One Above the Other");
    bool control = true;
    for (NSString *edge in @[ @"To the Left Edge", @"To the Right Edge", @"To the Top Edge", @"To the Bottom Edge" ]) {
        actFromHeader(frameWith("Clocks"), @"frame.actions.move", edge, control);
        agreeAfter(std::string("the header's context menu's Move Frame ") + edge.UTF8String + (control ? " (a Control-click)" : ""));
        control = !control;
    }
    actFromHeader(frameWith("Clocks"), @"frame.actions.close", nil, false);
    agreeAfter("the header's context menu's Close Clocks");
    reset();
    drag(frameWith("Log Table"), frameWith("Interactive Map"), Drop::Middle);
    agreeAfter("a frame dragged onto another's middle");
    drag(frameWith("QSO"), frameWith("Log Table"), Drop::Header);
    agreeAfter("a frame dragged onto another's header");
    drag(frameWith("QSO"), frameWith("Interactive Map"), Drop::BottomEdge);
    agreeAfter("a frame dragged near another's edge");
    reset();
    if (NSView *table = viewOf("logtable"); table && frameWith("Log Table")) {  // Escape typed in the Log Table, as its Close button's key
        NSTextField *probe = [NSTextField textFieldWithString:@""];
        probe.frame = NSMakeRect(0, 0, 60, 22);
        [table addSubview:probe];
        [consoleWindow() makeFirstResponder:probe];
        NSEvent *esc = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
                                    windowNumber:consoleWindow().windowNumber context:nil characters:@"\x1b" charactersIgnoringModifiers:@"\x1b"
                                       isARepeat:NO keyCode:53];
        [consoleWindow() performKeyEquivalent:esc];
        [consoleWindow() makeFirstResponder:nil];
        [probe removeFromSuperview];
        agreeAfter("Escape in the Log Table's frame");
        menuShow("logtable");
    }

    // Layout Options: each layout, Restore Default Layout, Reset Panel Sizes; a layout of your own saved, chosen and deleted.
    for (NSMenuItem *mi in optionsMenu().itemArray)
        if (mi.action == NSSelectorFromString(@"presetChosen:")) {
            option(mi.title);
            agreeAfter(std::string("Layout Options: the layout ") + mi.title.UTF8String);
        }
    reset();
    option(@"Reset Panel Sizes");
    agreeAfter("Layout Options: Reset Panel Sizes");
    if (option(@"org.nextpad.adiflint.layouts.save")) {
        NSWindow *sheet = consoleWindow().attachedSheet;
        NSTextField *named = (NSTextField *)viewWithIdentifier(sheet.contentView, @"layouts.name");
        named.stringValue = @"Panel Table";
        [NSNotificationCenter.defaultCenter postNotificationName:NSControlTextDidChangeNotification object:named];
        [(NSButton *)viewWithIdentifier(sheet.contentView, @"layouts.save") performClick:nil];
        agreeAfter("Save Layout As...");
    }
    option(@"Log Focus");
    agreeAfter("Layout Options: the layout Log Focus");
    openInNewWindow(windowTitled(@"Log Table"));
    agreeAfter("the Log Table's frame's Open in New Window");
    option(@"org.nextpad.adiflint.layouts.mine.Panel Table");
    agreeAfter("Layout Options: a layout of yours");
    for (NSMenuItem *mi in optionsMenu().itemArray)
        if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.layouts.delete"] && [mi.submenu indexOfItemWithTitle:@"Panel Table"] >= 0) {
            [mi.submenu performActionForItemAtIndex:[mi.submenu indexOfItemWithTitle:@"Panel Table"]];
            agreeAfter("Delete Saved Layout...");
        }

    // Start Logging's layout again; a panel it doesn't hold shown from the Panels menu (its own window, the console open), closed, and
    // then moved from its window into the console from Layout Options; the Map's More ▸ Panels and its panes, the console open.
    runItem("Start Logging");
    agreeAfter("Start Logging, the console open");
    reset();
    menuShow("clocks");
    [[ownWindow("clocks") standardWindowButton:NSWindowCloseButton] performClick:nil];
    agreeAfter("Clocks's window closed by its close button, the console open");
    menuShow("clocks");
    option(name("clocks"));
    agreeAfter("Layout Options: Clocks ticked, from its window");
    tick("clocks");
    mapButtons(", the console open");
    // The console's toolbar buttons, each on and off: a click shows or hides its panel, as its Panels menu item does. The buttons are
    // the panels the Map's More ▸ Panels lists (the panel table's toolbar flag), in the Panels menu's order.
    {
        std::string unlike, consoleIds, mapIds;
        int clicks = 0;
        for (const auto &[id, mi] : list) {
            for (NSMenuItem *mi in mapPanelsMenu().itemArray)
                if ([mi.representedObject isEqual:@(id.c_str())]) mapIds += " " + id;
            int was = consoleState(id);
            if (was < 0) continue;
            consoleIds += " " + id;
            for (int k = 0; k < 2; ++k) {
                bool before = shows(id);
                clicks += clickToolbarItem(consoleWindow(), [@"console.toolbar." stringByAppendingString:@(id.c_str())]);
                agreeAfter("the console's " + names[id] + " button " + ((was ^ k) ? "off" : "on") + ", the console open");
                if (shows(id) == before) unlike += " " + names[id] + (before ? " (not hidden)" : " (not shown)");
            }
        }
        const int buttons = (int)std::count(consoleIds.begin(), consoleIds.end(), ' ');
        CHECK(!consoleIds.empty() && consoleIds == mapIds && clicks == 2 * buttons && unlike.empty(),
              "the console's toolbar buttons: the Map's panels' (%s), in the Panels menu's order; each click showed or hid its panel, as its "
              "Panels menu item does (%d clicks;%s)", consoleIds.c_str(), clicks, unlike.c_str());
    }
    paneButtons(", the console open");
    NSView *mapFrame = frameWith(names["map"]);
    CHECK(mapFrame, "the Map in a console frame, for its commands there");
    if (mapFrame) mapCommands(", in a console frame", mapFrame);

    // The operating styles, which move no panel: each style, Reset, Restore Previous Style; one with the console closed; No Style.
    for (NSString *id in @[ @"social", @"chasing", @"contest", @"portable" ])
        if (styleNow() != id.UTF8String) {
            style(id);
            agreeAfter(std::string("the operating style ") + id.UTF8String + ", the console open");
        }
    if (style(@"Reset")) agreeAfter("the operating style's Reset");
    if (style(@"Restore Previous Style")) agreeAfter("the operating style's Restore Previous Style");
    closeConsole("the console's close button");
    for (NSString *id in @[ @"social", @"chasing" ])
        if (styleNow() != id.UTF8String && !consoleWindow().visible) {
            style(id);
            agreeAfter(std::string("the operating style ") + id.UTF8String + ", the console closed");
        }
    style(@"No Style");
    agreeAfter("No Style");

    // Start Activation and Start Contest, the console open and closed; the console closed by its close button, and by its last frame.
    for (const char *command : {"Start Activation...", "Start Contest..."})
        for (int closed = 0; closed < 2; ++closed) {
            if (closed) closeConsole("the console's close button");
            else if (!consoleWindow().visible) {
                runItem("Start Logging");
                agreeAfter("Start Logging, the console closed");
            }
            runItem(command);
            agreeAfter(std::string(command) + (closed ? ", the console closed" : ", the console open"));
            for (NSString *task : @[ @"Start Activation", @"Contest" ]) [windowTitled(task) performClose:nil];
        }
    for (int k = 0; k < 20 && !frames().empty(); ++k) {
        FrameSays first = frameSays(frames().front());
        bool last = frames().size() == 1 && first.holds.size() == 1;
        act(first.view, @"frame.actions.close");
        agreeAfter("the ⋯ menu's Close " + first.front + (last ? ", the console's last frame" : ""));
    }

    // Start Logging refused (the document no log: New QSO doesn't open), the Map and the Log Table shown in their windows before.
    menuShow("map");
    menuShow("logtable");
    menuHide("newqso");
    const std::string docWas = H.doc;
    H.doc = "Not a log\n";
    runItem("Start Logging");
    agreeAfter("Start Logging refused, the document no log");
    H.doc = docWas;
    int since = gDocChecks;
    notify(SCN_MODIFIED, 0, 0, SC_MOD_INSERTTEXT);
    documentFollowed(since);

    // Each panel as it was found; the Map's panes, its operating style and its workflow too (On the Air Map... and Start Logging
    // switch it to On the Air).
    closeConsole("the console's close button");
    for (const auto &[id, was] : found)
        if (shows(id) != was) choose(id, 0);
    for (int i = 0; i < 3; ++i)
        if (mapState(toggles[i]) != panesWere[i]) mapClick(toggles[i]);
    if (workflow && workflow.selectedSegment != workflowWas) {
        workflow.selectedSegment = workflowWas;
        [workflow sendAction:workflow.action to:workflow.target];
    }
    if (styleNow() != styleWas) style(styleWas.empty() ? @"No Style" : @(styleWas.c_str()));
    settle();
    CHECK(states() == found && mapState(toggles[0]) == panesWere[0] && mapState(toggles[1]) == panesWere[1] &&
              mapState(toggles[2]) == panesWere[2] && styleNow() == styleWas &&
              (!workflow || workflow.selectedSegment == workflowWas),
          "the commands: each panel left as it was found, the Map's panes, its operating style (%s) and its workflow too",
          styleWas.empty() ? "none" : styleWas.c_str());
    std::string unrun;
    for (const KnownException &k : kKnown)
        if (!gCommandsRun.count(k.command)) unrun += std::string("; ") + k.command;
    CHECK(unrun.empty(), "the known exceptions: each one's command among those run (%zu listed%s)", kKnown.size(), unrun.c_str());

    // The panel table's ids, which the console, the window host and the harness name each panel by: after every command above, each
    // entry's window host (its module's, found by its title) and the console frame showing it said the entry's id, and each entry was
    // seen in both.
    std::string unseen;
    for (const auto &[id, mi] : list)
        if (!gIds.hosts[id] || !gIds.frames[id])
            unseen += "; " + id + (gIds.hosts[id] ? "" : " never in a window host") + (gIds.frames[id] ? "" : " never in a frame");
    CHECK(gIds.commands > 0 && !gIds.otherwise && unseen.empty(),
          "the panel table's ids: after each of %d commands, every entry's window host and the console frame showing it say the entry's "
          "id (%zu entries; %d said another%s%s)",
          gIds.commands, list.size(), gIds.otherwise, gIds.said.c_str(), unseen.c_str());

    // The panel table's titles (docs/WINDOWING_ARCHITECTURE.md, 10.6: a panel's name is its entry's title alone): after every command
    // above, each place that names a panel said its Panels menu item's name, and each entry was seen named so in its window, a frame's
    // menu and Layout Options; the console's toolbar named the panels the Map's More ▸ Panels names. In the other languages,
    // titles() (the language report's run).
    std::string buttons, consoleButtons, unnamed = unseenTitles(gTitles, buttons, consoleButtons);
    CHECK(gTitles.times > 0 && !gTitles.otherwise && unnamed.empty() && consoleButtons == buttons,
          "the panel table's titles: after each of %d commands, every entry named as its Panels menu item names it in its window, the "
          "console frames' menus and tabs, Layout Options, the Map's toolbar (the buttons for %s, and their tooltips) and the "
          "console's (the buttons for %s, and their tooltips) (%zu entries; %d said another%s%s)",
          gTitles.times, buttons.c_str(), consoleButtons.c_str(), list.size(), gTitles.otherwise, gTitles.said.c_str(), unnamed.c_str());

    // VoiceOver told of each layout change (HIG, VoiceOver: "Inform VoiceOver when visible content or layout changes occur"): after
    // every command above that changed what the console's frames show, a layout change told on the console's window, once for a
    // rebuild (never more than the rebuilds run), naming frames it shows, each a group named by its panel.
    CHECK(gTold.changes > 0 && !gTold.otherwise,
          "VoiceOver told of each layout change: after each of %d commands that changed the console's frames, a layout change told on "
          "its window, at most one for a rebuild, naming the frames changed, each a group named by its panel (%ld told in %ld rebuilds; "
          "%d otherwise%s)",
          gTold.changes, gTold.posts, gTold.rebuilds, gTold.otherwise, gTold.said.c_str());
    [NSNotificationCenter.defaultCenter removeObserver:toldObserver];
    CHECK(toldBad.empty() && told.size() == list.size(),
          "each panel's closing told once by its host, as its window's close button closes it and as its frame's does (%zu of %zu "
          "panels told;%s)", told.size(), list.size(), toldBad.c_str());
}

// The panel table's titles in the language the run is in (the language report's mode: lang_layout runs it in each table's language,
// and fails on its FAIL line): every panel's window made (each shown from the Panels menu and hidden again, by its id), the console
// opened by Start Logging and put in the Spots Focus layout (the Map, the spots, “Elmer” Operating Aids and New QSO in frames),
// then commands()' last check, once.
void titles() {
    for (const auto &[id, mi] : entries())
        if (!ownWindow(id)) choose(id), choose(id);
    if (NSWindow *console = consoleWindow()) [console performClose:nil];  // the report orders every window out, the console too
    settle();
    runItemShown("Start Logging");
    settle();
    NSMenuItem *spotsFocus = nil;  // its item in Layout Options, by its identifier (its title is translated)
    std::function<void(NSMenu *)> seek = [&](NSMenu *m) {
        for (NSMenuItem *mi in m.itemArray) {
            if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.layouts.preset.spots-focus"]) spotsFocus = mi;
            if (mi.submenu) seek(mi.submenu);
        }
    };
    seek(NSApp.mainMenu);
    if (spotsFocus) [spotsFocus.menu performActionForItemAtIndex:[spotsFocus.menu indexOfItem:spotsFocus]];
    settle();
    waitUntil([] { return !frames().empty(); }, 3);
    TitlesSeen seen;
    noteTitles("in the Spots Focus layout", seen);
    std::string buttons, consoleButtons, unnamed = unseenTitles(seen, buttons, consoleButtons);
    const char *language = getenv("ADIFLINT_TEST_HOST_LANGUAGE") ?: "en";
    CHECK(spotsFocus && !frames().empty() && !seen.otherwise && unnamed.empty() && consoleButtons == buttons,
          "the panel table's titles in %s: every entry named as its Panels menu item names it in its window, the console frames' menus "
          "and tabs, Layout Options, the Map's toolbar (the buttons for %s, and their tooltips) and the console's (the buttons for "
          "%s, and their tooltips), in the Spots Focus layout (%zu entries, %zu frames; %d said another%s%s)",
          language, buttons.c_str(), consoleButtons.c_str(), entries().size(), frames().size(), seen.otherwise, seen.said.c_str(),
          unnamed.c_str());
}

}  // namespace paneltable
