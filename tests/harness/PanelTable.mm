// SPDX-License-Identifier: GPL-3.0-or-later

// The panel table's checks (Windowing/Panels.mm): the layouts' panel ids, the Panels menu and the console's frame menu agree, and each
// panel shows from its Panels menu item and hides again. Last in the full run, so what it opens and closes changes nothing a later
// check sees.

#import "Harness.h"
#import "Parts.h"

namespace paneltable {

#pragma mark - The panel table

// The panel table (Panels.mm): the layouts' ids, the Panels menu and the console's frames agree, and each panel shows from its Panels menu
// item and hides again. Last, so what it opens and closes changes nothing a later check sees.
void panels() {
    NSMenuItem *panelsItem = nil;
    std::function<void(NSMenu *)> seekPanels = [&](NSMenu *m) {
        for (NSMenuItem *mi in m.itemArray) {
            if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.menu.panels"]) panelsItem = mi;
            if (mi.submenu) seekPanels(mi.submenu);
        }
    };
    seekPanels(NSApp.mainMenu);
    NSMenu *menu = panelsItem.submenu;
    NSString *const prefix = @"org.nextpad.adiflint.panels.";
    auto entries = [&]() {  // the Panels menu as it opens: each panel's id and item ("Show Clocks", or "Hide Clocks" while it shows)
        [menu.delegate menuNeedsUpdate:menu];
        std::vector<std::pair<std::string, NSMenuItem *>> out;
        for (NSMenuItem *mi in menu.itemArray)
            if ([mi.identifier hasPrefix:prefix]) out.push_back({[mi.identifier substringFromIndex:prefix.length].UTF8String, mi});
        return out;
    };
    auto nameOf = [](NSMenuItem *mi) { return mi.title.length > 5 ? [mi.title substringFromIndex:5] : @""; };  // less "Show " or "Hide "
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

    // The console's frame menu lists each panel in the Panels menu's order, then Empty; its dock item names that panel again.
    std::map<std::string, int> itemOfPanel;
    run("Start Logging");
    pump(0.5);
    NSWindow *console = windowTitled(@"Operating Console");
    NSPopUpButton *contents = nil;
    std::function<void(NSView *)> seekChoice = [&](NSView *v) {
        if (!contents && [v isKindOfClass:NSPopUpButton.class] && [v.accessibilityLabel isEqualToString:@"Frame contents"]) contents = (NSPopUpButton *)v;
        for (NSView *k in v.subviews) seekChoice(k);
    };
    if (console.visible) seekChoice(console.contentView);
    bad.clear();
    std::set<NSInteger> tags;
    for (size_t i = 0; contents && i < list.size(); ++i) {
        NSMenuItem *ci = (NSInteger)i < contents.numberOfItems ? [contents itemAtIndex:(NSInteger)i] : nil;
        if (![ci.title isEqualToString:nameOf(list[i].second)] || ci.tag <= 0 || ci.tag > (NSInteger)list.size() || !tags.insert(ci.tag).second)
            bad += " " + list[i].first + ": " + (ci ? std::string(ci.title.UTF8String) + " " + std::to_string(ci.tag) : std::string("none")) + ";";
        else
            itemOfPanel[list[i].first] = (int)ci.tag;
    }
    NSMenuItem *none = contents.numberOfItems ? [contents itemAtIndex:contents.numberOfItems - 1] : nil;
    CHECK(contents && bad.empty() && contents.numberOfItems == (NSInteger)list.size() + 1 && [none.title isEqualToString:@"Empty"] && none.tag == 0,
          "the console's frame menu: each panel in the Panels menu's order, each by its own dock item, then Empty (%ld items;%s)",
          (long)contents.numberOfItems, bad.c_str());
    [console performClose:nil];
    pump(0.3);

    // Each panel from its Panels menu item: shown (its menu item says Hide, a window of its dock item shows), then hidden
    // again; each panel left as it was found.
    auto states = [&]() {
        std::map<std::string, bool> out;
        for (const auto &[id, mi] : entries()) out[id] = [mi.title hasPrefix:@"Hide "];
        return out;
    };
    auto choose = [&](const std::string &id) {
        for (const auto &[pid, mi] : entries())
            if (pid == id) [menu performActionForItemAtIndex:[menu indexOfItem:mi]];
        pump(0.3);
    };
    auto windowShows = [&](int item) {
        for (NSWindow *w in NSApp.windows)
            if (item > 0 && [w respondsToSelector:NSSelectorFromString(@"panelItem")] && [[w valueForKey:@"panelItem"] intValue] == item &&
                w.visible)
                return true;
        return false;
    };
    const std::map<std::string, bool> found = states();
    bad.clear();
    for (const auto &[id, mi] : entries()) {
        NSString *name = nameOf(mi);
        const std::map<std::string, bool> before = states();
        bool was = before.at(id);
        choose(id);
        bool firstShows = windowShows(itemOfPanel[id]);
        NSString *first = states().at(id) ? [@"Hide " stringByAppendingString:name] : [@"Show " stringByAppendingString:name];
        choose(id);
        bool secondShows = windowShows(itemOfPanel[id]);
        NSString *second = states().at(id) ? [@"Hide " stringByAppendingString:name] : [@"Show " stringByAppendingString:name];
        NSString *onTitle = was ? second : first, *offTitle = was ? first : second;
        bool on = was ? secondShows : firstShows, off = was ? firstShows : secondShows;
        if (![onTitle isEqualToString:[@"Hide " stringByAppendingString:name]] || ![offTitle isEqualToString:[@"Show " stringByAppendingString:name]] ||
            !on || off)
            bad += " " + id + " (" + onTitle.UTF8String + ", " + offTitle.UTF8String + ", window " + (on ? "shown" : "not shown") + " then " +
                   (off ? "shown" : "hidden") + ");";
        for (const auto &[other, shows] : before)  // another it opened: as it was
            if (states().at(other) != shows) choose(other);
    }
    CHECK(menu && bad.empty() && states() == found,
          "each panel from its Panels menu item: shown (Hide, its window shows), then hidden (Show), each left as it was (%s)", bad.c_str());
}

}  // namespace paneltable
