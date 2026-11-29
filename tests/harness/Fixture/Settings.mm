// SPDX-License-Identifier: GPL-3.0-or-later

// Settings as the checks reach it: its window and pages, ADIFLint.ini and a setting in it, the account cards, and Map Display's page
// as the Map's Map Display... button shows it (the page Settings showed before put back after).

#import "Harness.h"

#include "adif_settings.h"

// Settings: its own window (it was a card in the Map), and done with it (the window closed).
NSWindow *settingsWindow() {
    for (NSWindow *w in NSApp.windows)
        if ([w.identifier isEqualToString:@"settings.window"] && viewWithIdentifier(w.contentView, @"settings")) return w;
    return nil;
}
void doneWithSettings() { [settingsWindow() orderOut:nil]; }
// Settings' window object (ADIFSettingsWindow, its search field's target), nil before it is made.
id settingsObject() {
    NSSearchField *search = (NSSearchField *)viewWithIdentifier(settingsWindow().contentView.superview, @"settings.search");
    return search.target;
}
// A page made as Settings makes one the first time it is needed (its window's page:), the page shown left as it was.
NSView *madeSettingsPage(NSString *key) {
    id window = settingsObject();
    if (window) ((id (*)(id, SEL, NSString *))objc_msgSend)(window, NSSelectorFromString(@"page:"), key);
    return viewWithIdentifier(settingsWindow().contentView, [@"settings.page." stringByAppendingString:key]);
}
void closeSettings() { doneWithSettings(); }
// The page Settings shows ("station", "map-display"...), nil before it is made; and a page shown, as a click on its name does.
NSString *settingsPageShown() {
    NSStackView *pages = (NSStackView *)viewWithIdentifier(settingsWindow().contentView, @"settings.pages");
    for (NSView *page in pages.arrangedSubviews)
        if (!page.hidden && [page.identifier hasPrefix:@"settings.page."]) return [page.identifier substringFromIndex:14];
    return nil;
}
void showSettingsPage(NSString *key) {
    NSWindow *w = settingsWindow();
    NSOutlineView *sidebar = settingsSidebar();
    for (NSInteger r = 0; r < sidebar.numberOfRows; ++r)
        if ([[sidebar itemAtRow:r] isEqual:key]) [sidebar selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)r] byExtendingSelection:NO];
    [w.contentView layoutSubtreeIfNeeded];
}
// The sidebar: its rows' items are the page table's keys (and, for a group's heading, the group's title).
NSOutlineView *settingsSidebar() { return (NSOutlineView *)viewWithIdentifier(settingsWindow().contentView, @"settings.sidebar"); }
NSString *settingsPageChosen() {
    NSOutlineView *sidebar = settingsSidebar();
    id item = sidebar.selectedRow >= 0 ? [sidebar itemAtRow:sidebar.selectedRow] : nil;
    return [item isKindOfClass:NSString.class] ? item : nil;
}
NSArray<NSString *> *settingsSidebarPages() {
    NSOutlineView *sidebar = settingsSidebar();
    NSMutableArray *keys = [NSMutableArray array];
    for (NSInteger r = 0; r < sidebar.numberOfRows; ++r)
        if (![sidebar.delegate respondsToSelector:@selector(outlineView:isGroupItem:)] || ![sidebar.delegate outlineView:sidebar isGroupItem:[sidebar itemAtRow:r]])
            [keys addObject:[sidebar itemAtRow:r]];
    return keys;
}
NSTableCellView *settingsNavRow(NSString *key) {
    NSOutlineView *sidebar = settingsSidebar();
    for (NSInteger r = 0; r < sidebar.numberOfRows; ++r)
        if ([[sidebar itemAtRow:r] isEqual:key]) return [sidebar viewAtColumn:0 row:r makeIfNecessary:YES];
    return nil;
}
// A setting's row, as Settings makes it (ADIFSettingRow, the plugin's): the row round a view, its name and its note.
NSStackView *settingRowOf(NSView *view) {
    Class row = NSClassFromString(@"ADIFSettingRow");
    for (NSView *v = view; v; v = v.superview)
        if (row && [v isKindOfClass:row]) return (NSStackView *)v;
    return nil;
}
NSTextField *settingRowName(NSStackView *row) { return settingRowOf(row) == row && row ? [row valueForKey:@"name"] : nil; }
NSTextField *settingRowNote(NSStackView *row) { return settingRowOf(row) == row && row ? [row valueForKey:@"note"] : nil; }
// Settings as the Map's Map Display... leaves it (watchFront() called before the click): asked in front as the key window, at Map Display
// alone, chosen in the sidebar and named in the heading, the keyboard on its first control, the palette popup (its group is always
// open). What it shows, in `said`.
bool settingsAtMapDisplay(std::string *said) {
    NSWindow *w = settingsWindow();
    NSMutableArray<NSString *> *shown = [NSMutableArray array];
    for (NSView *page in ((NSStackView *)viewWithIdentifier(w.contentView, @"settings.pages")).arrangedSubviews)
        if (!page.hidden) [shown addObject:page.identifier ?: @"?"];
    NSString *heading = ((NSTextField *)viewWithIdentifier(w.contentView, @"settings.heading.title")).stringValue ?: @"";
    NSView *palette = viewWithIdentifier(w.contentView, @"settings.mapdisplay.palette");
    NSResponder *fr = w.firstResponder;
    bool focused = palette && [palette isKindOfClass:NSPopUpButton.class] && fr == palette;
    *said = std::string([shown componentsJoinedByString:@","].UTF8String) + "; " + heading.UTF8String + "; asked in front " +
            (gAskedFront.title.UTF8String ?: "none") + " (in front now " + (NSApp.orderedWindows.firstObject.title.UTF8String ?: "none") +
            "); keyboard " + NSStringFromClass(fr.class).UTF8String;
    return w.visible && gAskedFront == w && shown.count == 1 && [shown.firstObject isEqualToString:@"settings.page.map-display"] &&
           [settingsPageChosen() isEqualToString:@"map-display"] &&
           [heading isEqualToString:@"Map Display"] && focused;
}
// ADIFLint.ini, as the checks read it: its text, and a setting in it read as the plugin reads the file.
std::string ini(NSString *dir) {
    NSString *f = [NSString stringWithContentsOfFile:[dir ?: tmp stringByAppendingPathComponent:@"ADIFLint.ini"] encoding:NSUTF8StringEncoding
                                               error:nil];
    return std::string((f ?: @"").UTF8String);
}
std::string iniValue(const std::string &key, NSString *dir) {
    std::map<std::string, std::string> kept = adif::settings::parse(ini(dir));
    auto it = kept.find(key);
    return it == kept.end() ? std::string() : it->second;
}
// The ini's mapStyleGroupsOpen: the cards Map Appearance remembered open, reserved since Map Display's groups are always open.
std::string mapDisplayGroupsOpen(NSString *dir) { return iniValue("mapStyleGroupsOpen", dir); }
// Select the sidebar category containing a settings group ("settings.station", "settings.account.qrz-xml"...); a dataset's in parts on
// Reference Data (park outlines, Map Detail's regions) with its parts shown, as its Manage... shows them.
void openSettingsGroup(NSWindow *w, NSString *ident) {
    NSString *category = [ident hasPrefix:@"settings.station"] ? @"station"
                         : [ident hasPrefix:@"settings.profile"] || [ident hasPrefix:@"settings.tqsl"] ? @"station"
                         : [ident hasPrefix:@"settings.editor"] ? @"editor"
                         : [ident hasPrefix:@"settings.adifversion"] || [ident hasPrefix:@"settings.adx"] || [ident hasPrefix:@"settings.checklog"] ||
                                 [ident hasPrefix:@"settings.checkonopen"] || [ident hasPrefix:@"settings.rules"]
                             ? @"linting"
                         : [ident hasPrefix:@"settings.accounts"] || [ident hasPrefix:@"settings.account."] ? @"accounts"
                         : [ident hasPrefix:@"settings.country"] || [ident hasPrefix:@"settings.lotwusers"] || [ident hasPrefix:@"settings.iota"] ||
                                 [ident hasPrefix:@"settings.pota"] || [ident hasPrefix:@"settings.outlines"] || [ident hasPrefix:@"settings.mapdetail"] ||
                                 [ident hasPrefix:@"settings.lookups"] || [ident hasPrefix:@"settings.parks"] || [ident hasPrefix:@"settings.mapregions"]
                             ? @"data"
                         : [ident hasPrefix:@"settings.spots"] ? @"spot-sources"
                         : [ident hasPrefix:@"settings.applications"] || [ident hasPrefix:@"settings.apps."] ? @"applications"
                                                                  : @"general";
    if (w) showSettingsPage(category);
    NSString *manage = [ident hasPrefix:@"settings.outlines"] ? @"settings.outlines.manage"
                       : [ident hasPrefix:@"settings.mapdetail"] || [ident hasPrefix:@"settings.mapregions"] ? @"settings.mapregions.manage"
                                                                                                             : nil;
    NSButton *button = manage && w ? (NSButton *)viewWithIdentifier(w.contentView, manage) : nil;
    if (button.state == NSControlStateValueOff && !button.hidden) [button performClick:nil];
    [w.contentView layoutSubtreeIfNeeded];
}
// An account's card, by its identifier ("settings.account.qrz-xml", or "settings.account.qrz-logbook.W1AW" for a log's): in
// Settings' lists, or in Add Account's sheet (".new" for the one being set up).
SettingsRow accountRow(NSWindow *w, NSString *ident) {
    SettingsRow r;
    r.box = viewWithIdentifier(w.contentView, ident);
    if (!r.box) return r;
    r.user = (NSTextField *)viewWithIdentifier(r.box, @"account.user");
    r.secret = (NSSecureTextField *)viewWithIdentifier(r.box, @"account.secret");
    r.pill = (NSTextField *)viewWithIdentifier(r.box, @"account.pill");
    r.title = (NSTextField *)viewWithIdentifier(r.box, @"account.title");
    return r;
}
// The integration catalog's id for each of the plugin's sources (Lookup.h's ADIFSource; data/integrations/catalog.json).
NSString *integrationId(NSInteger source) {
    switch (source) {
        case 0: return @"qrz-xml";
        case 1: return @"hamqth";
        case 2: return @"lotw";
        case 3: return @"qrz-logbook";
        case 4: return @"clublog";
        case 6: return @"eqsl";
        case 7: return @"tqsl";
        case 8: return @"wrl";
        case 9: return @"hrdlog";
    }
    return @"";
}
SettingsRow settingsRow(NSWindow *w, NSInteger source) {
    return accountRow(w, [@"settings.account." stringByAppendingString:integrationId(source)]);
}
// Opens a card as a click on its chevron does, if it is closed.
void openAccount(const SettingsRow &r) {
    NSView *body = viewWithIdentifier(r.box, @"account.body");
    if (body && body.hidden) [(NSButton *)viewWithIdentifier(r.box, @"account.chevron") performClick:nil];
}

#pragma mark - Map Display
NSButton *mapDisplayButton;
// Map Display: Settings' page (it was the Map's Map Appearance panel, the Style Options card before), opened by the Map's button;
// its controls by identifier (settings.mapdisplay.<name>: a popup, or a switch where Map Appearance had a checkbox). Settings put
// back after as it was before the button: its page, and closed unless it was open, so that the checks after that open Settings see
// what they did.
NSWindow *mapDisplayWindow() { return settingsWindow(); }

NSString *mapDisplayPageWas = nil;  // the page Settings showed before the button (kept while Map Display shows for it), and if it was open
bool mapDisplaySettingsWasOpen = false;
NSView *mapDisplayPage() {
    if (!mapDisplayPageWas || ![settingsPageShown() isEqualToString:@"map-display"])
        mapDisplayPageWas = settingsPageShown() ?: @"station", mapDisplaySettingsWasOpen = settingsWindow().visible;
    [mapDisplayButton performClick:nil];
    NSWindow *w = mapDisplayWindow();
    NSView *page = w.visible ? viewWithIdentifier(w.contentView, @"settings.page.map-display") : nil;
    return page && !page.hidden ? page : nil;
}

void closeMapDisplay() {
    if (mapDisplayPageWas) showSettingsPage(mapDisplayPageWas);
    if (!mapDisplaySettingsWasOpen) doneWithSettings();
    mapDisplayPageWas = nil;
}

NSControl *mapDisplayControl(NSString *name) {
    NSView *v = mapDisplayPage();
    return v ? (NSControl *)viewWithIdentifier(v, [@"settings.mapdisplay." stringByAppendingString:name]) : nil;
}

bool mapDisplayPick(NSString *name, NSString *title) {
    NSPopUpButton *p = (NSPopUpButton *)mapDisplayControl(name);
    if (![p isKindOfClass:NSPopUpButton.class] || ![p itemWithTitle:title] || !p.enabled) return false;
    [p selectItemWithTitle:title];
    [p sendAction:p.action to:p.target];
    return (bool)[((NSPopUpButton *)mapDisplayControl(name)).titleOfSelectedItem isEqualToString:title];
}

bool mapDisplaySet(NSString *name, bool on) {  // a switch, as a click turns it
    NSSwitch *b = (NSSwitch *)mapDisplayControl(name);
    if (![b isKindOfClass:NSSwitch.class] || !b.enabled) return false;
    b.state = on ? NSControlStateValueOn : NSControlStateValueOff;
    [b sendAction:b.action to:b.target];
    return (((NSSwitch *)mapDisplayControl(name)).state == NSControlStateValueOn) == on;
}

// Map Display's groups (settings.mapdisplay.<group>), each open, its heading's summary its popups' choices with " · " between,
// as the page shows them now (it isn't opened again): a group's summary, and whether every group's is right (what each says).
NSString *groupSummary(NSView *page, NSString *g) {
    NSStackView *group = (NSStackView *)viewWithIdentifier(page, [@"settings.mapdisplay." stringByAppendingString:g]);
    NSMutableArray *labels = [NSMutableArray array];
    if ([group isKindOfClass:NSStackView.class] && group.arrangedSubviews.count)
        collect(group.arrangedSubviews.firstObject, NSTextField.class, labels);
    for (NSTextField *f in labels)
        if ([NSStringFromClass(f.class) isEqualToString:@"ADIFStatusPill"]) return f.hidden ? @"" : f.stringValue;
    return nil;
}

bool groupsSaid(NSView *page, std::string *said) {
    bool all = page != nil;
    [page.window.contentView layoutSubtreeIfNeeded];
    for (NSString *g in @[ @"colours", @"markers", @"areas", @"lines", @"spots", @"parks", @"sun", @"map" ]) {
        NSStackView *group = (NSStackView *)viewWithIdentifier(page, [@"settings.mapdisplay." stringByAppendingString:g]);
        NSView *content = [group isKindOfClass:NSStackView.class] && group.arrangedSubviews.count > 1 ? group.arrangedSubviews[1] : nil;
        NSMutableArray *popups = [NSMutableArray array];
        collect(content, NSPopUpButton.class, popups);
        NSMutableArray *chosen = [NSMutableArray array];
        for (NSPopUpButton *p in popups) [chosen addObject:p.titleOfSelectedItem ?: @""];
        NSString *want = [chosen componentsJoinedByString:@" · "], *summary = groupSummary(page, g);
        bool open = content && !content.hidden && NSHeight(content.frame) > 20;
        bool ok = open && popups.count && [summary isEqualToString:want];
        all &= ok;
        *said += std::string(g.UTF8String) + " " + (summary.UTF8String ?: "(none)") +
                 (ok ? "" : std::string(" (not ") + want.UTF8String + (open ? ")" : ", closed)")) + "; ";
    }
    return all;
}

