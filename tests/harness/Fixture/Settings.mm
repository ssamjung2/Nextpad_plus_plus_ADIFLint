// SPDX-License-Identifier: GPL-3.0-or-later

// Settings as the checks reach it: its window and pages, ADIFLint.ini and a setting in it, the account cards, and Map Display's page
// as the Map's Map Display... button shows it (the page Settings showed before put back after).

#import "Harness.h"

#include "adif_settings.h"

#include <memory>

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
// Opens a card as a click on its disclosure triangle does, if it is closed.
void openAccount(const SettingsRow &r) {
    NSView *body = viewWithIdentifier(r.box, @"account.body");
    if (body && body.hidden) [(NSButton *)viewWithIdentifier(r.box, @"account.disclosure") performClick:nil];
}

// Each setting's control on a page in Settings' row (the Settings plan's section 5, settingRow): a 13-point medium name, a 12-point note
// in the secondary colour (dimmed with its row), the control at the row's trailing edge, a popup, a field or a segmented control at 260
// points, a switch the mini size. What isn't so, by its identifier (a closed card's rows by their fonts alone). A control in a card's
// heading isn't a row's (a switch there: "The switches that were in a card's heading").
std::string settingRowsUnlike(NSView *page) {
    std::string off;
    NSMutableArray *views = [NSMutableArray array];
    collect(page, NSControl.class, views);
    for (NSControl *c in views) {
        bool setting = [c isKindOfClass:NSSwitch.class] || ([c isKindOfClass:NSPopUpButton.class] && !((NSPopUpButton *)c).pullsDown) ||
                       [c isKindOfClass:NSSegmentedControl.class] || ([c isKindOfClass:NSTextField.class] && ((NSTextField *)c).editable);
        if (!setting || [c.superview isKindOfClass:NSTableCellView.class]) continue;
        bool heading = false;  // a card's heading's control: the header switches check's
        for (NSView *v = c.superview; v && !heading; v = v.superview) heading = [v isKindOfClass:NSClassFromString(@"ADIFCardLiftHeader")];
        if (heading) continue;
        NSStackView *row = settingRowOf(c);
        NSTextField *name = settingRowName(row), *note = settingRowNote(row);
        std::string what = std::string(" ") + (c.identifier.UTF8String ?: NSStringFromClass(c.class).UTF8String);
        if (!row) {
            off += what + " (no row)";
            continue;
        }
        NSDictionary *traits = [name.font.fontDescriptor objectForKey:NSFontTraitsAttribute];
        bool available = [[row valueForKey:@"available"] boolValue];
        if (!name.stringValue.length || std::fabs(name.font.pointSize - 13) > 0.1 || std::fabs([traits[NSFontWeightTrait] doubleValue] - NSFontWeightMedium) > 0.05)
            off += what + " (its name)";
        if (std::fabs(note.font.pointSize - 12) > 0.1 ||
            (!note.hidden && ![note.textColor isEqual:available ? NSColor.secondaryLabelColor : NSColor.disabledControlTextColor]))
            off += what + " (its note)";
        NSView *held = c;  // the row's own view that holds it (a segmented control in a stack of its own: the stack)
        while (held.superview && held.superview != row) held = held.superview;
        bool sized = [c isKindOfClass:NSSwitch.class] ? c.controlSize == NSControlSizeMini : held != c || std::fabs(NSWidth(c.frame) - 260) < 0.5;
        if (!sized) off += what + " (its size)";
        if (!c.hiddenOrHasHiddenAncestor && NSWidth(row.bounds) > 0 && std::fabs(NSMaxX(held.frame) - NSWidth(row.bounds)) > 1.5)
            off += what + " (not trailing)";
    }
    return off;
}

void cardSwitchesUnlike(NSArray<NSString *> *pages, std::string *seen, std::string *off) {
    for (NSString *key in pages) {
        NSView *page = madeSettingsPage(key);
        NSMutableArray *headings = [NSMutableArray array], *switches = [NSMutableArray array];
        collect(page, NSClassFromString(@"ADIFCardLiftHeader"), headings);
        size_t inHeading = 0, cards = 0;
        for (NSView *h in headings) {
            NSMutableArray *found = [NSMutableArray array];
            collect(h, NSSwitch.class, found);
            inHeading += found.count;
        }
        collect(page, NSSwitch.class, switches);
        for (NSSwitch *t in switches) {
            NSView *card = t.superview;
            while (card && ![card respondsToSelector:NSSelectorFromString(@"expanded")]) card = card.superview;
            if (!card) continue;  // the page's own switch, not a card's
            ++cards;
            NSStackView *row = settingRowOf(t);
            NSString *name = settingRowName(row).stringValue;
            if (!row || !name.length || ![t.accessibilityLabel isEqualToString:name] || ![name isEqualToString:card.accessibilityLabel] || !t.action ||
                ![t.target respondsToSelector:t.action])
                *off += std::string(" ") + key.UTF8String + ":" + (t.identifier.UTF8String ?: "?") + " (" + (name.UTF8String ?: "no row") + ")";
            // Closed, the card still shows whether it is on: its heading says Off (its pill, or the line under its name) while it is off.
            NSMutableArray *heads = [NSMutableArray array], *labels = [NSMutableArray array];
            collect(card, NSClassFromString(@"ADIFCardLiftHeader"), heads);
            collect(heads.firstObject, NSTextField.class, labels);
            bool saysOff = false;
            for (NSTextField *f in labels) saysOff |= !f.hidden && [f.stringValue isEqualToString:@"Off"];
            if (saysOff != (t.state == NSControlStateValueOff))
                *off += std::string(" ") + key.UTF8String + ":" + (t.identifier.UTF8String ?: "?") + (saysOff ? " (on, its heading says Off)" : " (off, its heading doesn't say so)");
        }
        if (inHeading) *off += std::string(" ") + key.UTF8String + ": " + std::to_string(inHeading) + " in a heading";
        *seen += std::string("; ") + key.UTF8String + ": " + std::to_string(cards) + " cards' switches";
    }
}

std::string buttonRowsUnlike(NSWindow *w, const std::vector<SettingsButtonRow> &rows, std::string *seen) {
    std::string off;
    NSString *shownWas = settingsPageShown();
    for (const SettingsButtonRow &r : rows) {
        NSView *page = madeSettingsPage(r.page);
        showSettingsPage(r.page);
        if (r.manage) [(NSButton *)viewWithIdentifier(page, r.manage) performClick:nil];
        NSView *card = r.card ? viewWithIdentifier(page, r.card) : nil;
        bool wasOpen = card && [[card valueForKey:@"expanded"] boolValue];
        if (card) ((void (*)(id, SEL, BOOL))objc_msgSend)(card, NSSelectorFromString(@"setExpanded:"), YES);
        [w.contentView layoutSubtreeIfNeeded];
        NSView *within = card ?: page;  // a card's buttons are found in it: each card has its own of the same names
        NSView *body = viewWithIdentifier(within, r.buttons.firstObject).superview.superview;  // its row, then the group's body it is in
        CGFloat right = NSWidth(body.bounds), line = CGFLOAT_MAX;  // a row too narrow for its buttons wraps: each line trails
        std::string said;
        for (NSString *ident in r.buttons.reverseObjectEnumerator) {
            NSView *b = viewWithIdentifier(within, ident);
            NSRect at = [b convertRect:b.bounds toView:body];
            bool lineEnd = ident == r.buttons.lastObject || std::fabs(NSMidY(at) - line) > 2;
            if (lineEnd) right = NSWidth(body.bounds);
            bool trailing = b && body && b.superview.superview == body && NSMaxX(at) <= right + 0.5 && right - NSMaxX(at) < (lineEnd ? 1.5 : 13);
            right = NSMinX(at), line = NSMidY(at);
            NSString *shown = [ident hasPrefix:@"settings."] ? [ident substringFromIndex:9] : ident;
            said.insert(0, std::string(shown.UTF8String) + (said.empty() ? "" : " "));
            if (!trailing) off += std::string(" ") + ident.UTF8String + " (" + std::to_string((int)NSMaxX(at)) + " of " + std::to_string((int)NSWidth(body.bounds)) + ")";
        }
        *seen += std::string(seen->empty() ? "" : "; ") + said;
        if (r.manage) [(NSButton *)viewWithIdentifier(page, r.manage) performClick:nil];
        if (card) ((void (*)(id, SEL, BOOL))objc_msgSend)(card, NSSelectorFromString(@"setExpanded:"), wasOpen);
    }
    showSettingsPage(shownWas);
    return off;
}

// One of Settings' questions (Database's Delete and Restore, Sync's Remove Pipeline), asked by its button and answered by `answer`'s (its
// action's title, or Cancel): whether
// it came as a sheet on Settings' window, its action marked destructive and Cancel not the default (HIG, Alerts), and what it showed.
// Were it app-modal, it is closed unanswered (nothing done) and said so, rather than holding the run.
SheetAsked askInSheet(NSWindow *w, NSView *page, NSString *button, NSString *answer) {
    SheetAsked a;
    __block bool modal = false;
    NSTimer *t = [NSTimer timerWithTimeInterval:0.3 repeats:YES block:^(NSTimer *) {
        if (NSApp.modalWindow) modal = true, [NSApp abortModal];
    }];
    [[NSRunLoop currentRunLoop] addTimer:t forMode:NSRunLoopCommonModes];
    [(NSButton *)viewWithIdentifier(page, button) performClick:nil];
    waitUntil([&] { return w.attachedSheet != nil || NSApp.modalWindow != nil; }, 5);
    NSWindow *sheet = w.attachedSheet;
    NSButton *action = nil, *cancel = nil;
    NSMutableArray *buttons = [NSMutableArray array];
    collect(sheet.contentView, NSButton.class, buttons);
    for (NSButton *b in buttons) {
        if ([b.title isEqualToString:@"Cancel"]) cancel = b;
        else if (b.title.length && !action) action = b;
    }
    bool cancelDefault = [cancel.keyEquivalent isEqualToString:@"\r"] || (cancel && sheet.defaultButtonCell == cancel.cell);
    a.ok = sheet && !modal && action.hasDestructiveAction && cancel && !cancelDefault;
    a.said = std::string(sheet ? "a sheet" : modal ? "app-modal" : "nothing asked") + ", " + (action.title.UTF8String ?: "?") +
             (action.hasDestructiveAction ? " destructive" : " not destructive") + ", Cancel " + (cancelDefault ? "the default" : "not the default");
    [([answer isEqualToString:@"Cancel"] ? cancel : action) performClick:nil];
    waitUntil([&] { return !w.attachedSheet; }, 5);
    [t invalidate];
    return a;
}

SheetQuestion answerSheet(NSWindow *w, NSString *action, NSString *answer) {
    SheetQuestion q;
    waitUntil([&] { return w.attachedSheet != nil; }, 5);
    NSWindow *sheet = w.attachedSheet;
    if (!sheet) {
        q.said = "nothing asked";
        return q;
    }
    q.shown = true;
    NSButton *go = nil, *cancel = nil;
    NSMutableArray *buttons = [NSMutableArray array], *fields = [NSMutableArray array];
    collect(sheet.contentView, NSButton.class, buttons);
    collect(sheet.contentView, NSTextField.class, fields);
    for (NSButton *b in buttons) {
        if ([b.title isEqualToString:@"Cancel"]) cancel = b;
        else if ([b.title isEqualToString:action]) go = b;
    }
    // NSAlert's message is its bold text, its informative text the other (the order AppKit lays them out in).
    for (NSTextField *f in fields) {
        if (!f.stringValue.length || f.editable) continue;
        std::string text = f.stringValue.UTF8String;
        if (q.message.empty()) q.message = text;
        else if (q.details.empty()) q.details = text;
    }
    bool cancelDefault = [cancel.keyEquivalent isEqualToString:@"\r"] || (cancel && sheet.defaultButtonCell == cancel.cell);
    bool escape = [cancel.keyEquivalent isEqualToString:@"\e"];
    q.ok = go && go.hasDestructiveAction && cancel && !cancelDefault && escape;
    q.said = std::string("a sheet, ") + (go ? action.UTF8String : "no action") + (go.hasDestructiveAction ? " destructive" : " not destructive") +
             ", Cancel " + (!cancel ? "missing" : cancelDefault ? "the default" : "not the default") + (escape ? " (Escape)" : " (no Escape)");
    if (answer) {
        [([answer isEqualToString:@"Cancel"] ? cancel : go) performClick:nil];
        waitUntil([&] { return w.attachedSheet != sheet; }, 5);
    }
    return q;
}

SheetQuestion askedBy(NSButton *button, NSString *action, NSString *answer, NSWindow *w) {
    w = w ?: button.window;
    auto modal = std::make_shared<bool>(false);  // set by the timer's block, read by the wait's lambda
    NSTimer *t = [NSTimer timerWithTimeInterval:0.3 repeats:YES block:^(NSTimer *) {
        if (NSApp.modalWindow) *modal = true, [NSApp abortModal];
    }];
    [[NSRunLoop currentRunLoop] addTimer:t forMode:NSRunLoopCommonModes];
    NSWindow *before = w.attachedSheet;
    [button performClick:nil];
    waitUntil([&] { return (w.attachedSheet && w.attachedSheet != before) || *modal; }, 5);
    [t invalidate];
    if (*modal || !w.attachedSheet || w.attachedSheet == before) {
        SheetQuestion q;
        q.said = *modal ? "app-modal" : before ? "queued behind another sheet" : "nothing asked";
        return q;
    }
    return answerSheet(w, action, answer);
}

NSWindow *openSectionPanel(NSString *panel) {
    NSString *menuId = [@"org.nextpad.adiflint.panels." stringByAppendingString:panel];
    NSString *windowId = [@"settings.panel." stringByAppendingString:panel];
    NSMenuItem *item = nil;
    std::function<void(NSMenu *)> seek = [&](NSMenu *m) {
        for (NSMenuItem *mi in m.itemArray) {
            if ([mi.identifier isEqualToString:menuId]) item = mi;
            if (mi.submenu) seek(mi.submenu);
        }
    };
    seek(NSApp.mainMenu);
    if (item) [item.menu performActionForItemAtIndex:[item.menu indexOfItem:item]];
    waitUntil([&] { return windowIdentified(windowId).visible; }, 5);
    return windowIdentified(windowId);
}

std::vector<std::string> profileRecords() {
    NSString *text = [NSString stringWithContentsOfFile:[tmp stringByAppendingPathComponent:@"ADIFLint-profiles.adi"]
                                               encoding:NSUTF8StringEncoding
                                                  error:nil] ?: @"";
    std::vector<std::string> out;
    bool body = false;
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        if (body && line.length) out.push_back(line.UTF8String);
        body |= [line isEqualToString:@"<EOH>"];
    }
    return out;
}

std::string profileNameOf(const std::string &record) {
    const std::string tag = "<APP_ADIFLINT_PROFILE:";
    size_t at = record.find(tag), close = at == std::string::npos ? at : record.find('>', at);
    if (close == std::string::npos) return "";
    long n = std::atol(record.substr(at + tag.size(), close - at - tag.size()).c_str());  // its length in characters: the names are ASCII
    return record.substr(close + 1, (size_t)n);
}

std::string profileNames() {
    std::string out;
    for (const std::string &r : profileRecords()) out += (out.empty() ? "" : ", ") + profileNameOf(r);
    return out;
}

std::string cardMovesUnlike(NSWindow *w, NSStackView *list, NSString *titleIdent, std::function<std::string()> stored, std::string *said) {
    NSMutableArray<NSView *> *cards = [NSMutableArray array];
    for (NSView *v in list.arrangedSubviews)
        if (!v.hidden && [v isKindOfClass:NSClassFromString(@"ADIFCard")]) [cards addObject:v];
    if (cards.count < 3) return " (fewer than three cards)";
    std::string off, was = stored();
    NSArray<NSView *> *order = [cards copy];
    auto index = [&](NSView *card) { return (NSInteger)[list.arrangedSubviews indexOfObject:card]; };
    auto first = [&](NSView *root, NSString *cls) -> NSView * {
        NSMutableArray *found = [NSMutableArray array];
        collect(root, NSClassFromString(cls), found);
        return found.firstObject;
    };
    auto heading = [&](NSView *card) { return first(card, @"ADIFCardLiftHeader"); };
    auto titleOf = [&](NSView *card) { return ((NSTextField *)viewWithIdentifier(card, titleIdent)).stringValue ?: @""; };
    auto menuOf = [&](NSView *card) {
        NSEvent *click = [NSEvent mouseEventWithType:NSEventTypeRightMouseDown location:NSZeroPoint modifierFlags:0 timestamp:0
                                        windowNumber:w.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1];
        return [heading(card) menuForEvent:click];
    };
    // Its items as "Move Up on, Move Down off, …", and whether any shows a key (none should: a context menu, HIG).
    auto menuSays = [&](NSMenu *menu) {
        std::string out;
        for (NSMenuItem *mi in menu.itemArray) {
            out += std::string(out.empty() ? "" : ", ") + mi.title.UTF8String + (mi.enabled ? " on" : " off");
            if (mi.keyEquivalent.length) out += " (a key)";
        }
        return out;
    };
    auto choose = [&](NSView *card, NSString *title) {
        NSMenu *menu = menuOf(card);
        NSInteger at = [menu indexOfItemWithTitle:title];
        if (at < 0 || ![menu itemAtIndex:at].enabled) return false;
        [menu performActionForItemAtIndex:at];
        pump(0.3);
        return true;
    };
    auto actionsOf = [&](NSView *v) {
        std::string out;
        for (NSAccessibilityCustomAction *a in v.accessibilityCustomActions ?: @[]) out += std::string(out.empty() ? "" : ", ") + a.name.UTF8String;
        return out;
    };
    auto said_ = [&]() { return std::string([[NSClassFromString(@"ADIFCardColumn") valueForKey:@"lastMoveSaid"] UTF8String] ?: ""); };
    auto position = [&](NSView *card, NSUInteger n) {
        return std::string(titleOf(card).UTF8String) + ", position " + std::to_string(n) + " of " + std::to_string(cards.count);
    };
    // The menu at each end and in the middle.
    std::string top = menuSays(menuOf(cards.firstObject)), middle = menuSays(menuOf(cards[1])), bottom = menuSays(menuOf(cards.lastObject));
    if (top != "Move Up off, Move Down on, Move to Top off, Move to Bottom on") off += " (the first card's menu: " + top + ")";
    if (middle != "Move Up on, Move Down on, Move to Top on, Move to Bottom on") off += " (a middle card's menu: " + middle + ")";
    if (bottom != "Move Up on, Move Down off, Move to Top on, Move to Bottom off") off += " (the last card's menu: " + bottom + ")";
    // VoiceOver: the card is one element, named by its title, with the moves it can make; its grip and heading have none.
    for (NSView *card in @[ cards.firstObject, cards.lastObject ]) {
        std::string want = card == cards.firstObject ? "Move Down, Move to Bottom" : "Move Up, Move to Top";
        NSView *grip = first(card, @"ADIFCardGrip");
        if (actionsOf(card) != want || !card.isAccessibilityElement || ![card.accessibilityLabel isEqualToString:titleOf(card)])
            off += " (VoiceOver on " + std::string(titleOf(card).UTF8String) + ": " + actionsOf(card) + ")";
        if ((grip && (grip.isAccessibilityElement || !actionsOf(grip).empty())) || !actionsOf(heading(card)).empty())
            off += " (actions on " + std::string(titleOf(card).UTF8String) + "'s grip or heading)";
    }
    // The keyboard: the first card's heading takes it; Option-Down moves the card a step, Option-Up back.
    NSView *card0 = cards.firstObject, *card1 = cards[1], *head = heading(card0);
    NSResponder *keyboardWas = w.firstResponder;
    bool takes = head.acceptsFirstResponder && head.canBecomeKeyView == NSApp.isFullKeyboardAccessEnabled && [w makeFirstResponder:head] &&
                 w.firstResponder == head;  // a Tab stop with keyboard navigation on
    auto key = [&](unsigned short code) {
        unichar c = code == 126 ? NSUpArrowFunctionKey : NSDownArrowFunctionKey;
        NSString *s = [NSString stringWithCharacters:&c length:1];
        [w sendEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:NSEventModifierFlagOption | NSEventModifierFlagNumericPad |
                                                   NSEventModifierFlagFunction timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:w.windowNumber
                                         context:nil characters:s charactersIgnoringModifiers:s isARepeat:NO keyCode:code]];
        pump(0.3);
    };
    key(125);
    std::string keyOrder = stored(), downSaid = said_();
    bool down = index(card0) == index(card1) + 1 && downSaid == position(card0, 2) && w.firstResponder == head;
    key(126);
    bool up = index(card0) < index(card1) && stored() == was && said_() == position(card0, 1);
    bool editing = [keyboardWas isKindOfClass:NSTextView.class] && ((NSTextView *)keyboardWas).fieldEditor;
    [w makeFirstResponder:editing ? (NSResponder *)((NSTextView *)keyboardWas).delegate : keyboardWas];
    if (!takes) off += " (the heading doesn't take the keyboard)";
    if (!down || !up) off += " (Option-Down " + std::string(down ? "ok" : "not") + " (" + downSaid + "), Option-Up " + (up ? "ok" : "not") + ")";
    // The same place by a drag: the second card dragged above the first, as a person drags it (the window's events).
    NSRect frameWas = w.frame;
    [w setFrame:NSMakeRect(NSMinX(frameWas), NSMinY(frameWas), NSWidth(frameWas), 1700) display:NO];  // both cards in view: no scrolling
    [w.contentView layoutSubtreeIfNeeded];
    [card1 scrollRectToVisible:card1.bounds];
    [card0 scrollRectToVisible:card0.bounds];
    [w.contentView layoutSubtreeIfNeeded];
    auto mouse = [&](NSEventType type, NSPoint p) {
        return [NSEvent mouseEventWithType:type location:p modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:w.windowNumber
                                   context:nil eventNumber:0 clickCount:1 pressure:type == NSEventTypeLeftMouseUp ? 0 : 1];
    };
    NSView *title = viewWithIdentifier(card1, titleIdent);
    NSRect t = [title convertRect:title.bounds toView:nil];
    NSPoint p = NSMakePoint(NSMidX(t), NSMidY(t));
    [w sendEvent:mouse(NSEventTypeLeftMouseDown, p)];
    for (int i = 0; i < 60 && index(card1) > index(card0); ++i) {
        NSRect target = [card0 convertRect:card0.bounds toView:nil];
        p.y = MIN(p.y + 24, NSMaxY(target) + 8);
        [w sendEvent:mouse(NSEventTypeLeftMouseDragged, p)];
        pump(0.02);
    }
    [w sendEvent:mouse(NSEventTypeLeftMouseUp, p)];
    pump(0.4);
    std::string dragOrder = stored();
    if (dragOrder != keyOrder) off += " (Option-Down kept '" + keyOrder + "', the drag '" + dragOrder + "')";
    choose(card0, @"Move to Top");
    [w setFrame:frameWas display:NO];
    [w.contentView layoutSubtreeIfNeeded];
    // Move to Bottom, then VoiceOver's Move to Top.
    bool bottomed = choose(card0, @"Move to Bottom") && index(card0) > index(order.lastObject) && said_() == position(card0, cards.count);
    NSAccessibilityCustomAction *toTop = nil;
    for (NSAccessibilityCustomAction *a in card0.accessibilityCustomActions)
        if ([a.name isEqualToString:@"Move to Top"]) toTop = a;
    bool topped = toTop && toTop.handler() && index(card0) == index(card1) - 1 && said_() == position(card0, 1);
    pump(0.3);
    if (!bottomed || !topped) off += std::string(" (Move to Bottom ") + (bottomed ? "ok" : "not") + ", VoiceOver's Move to Top " + (topped ? "ok" : "not") + ")";
    for (NSUInteger i = 0; i < order.count; ++i)
        if (index(order[i]) != index(order.firstObject) + (NSInteger)i) off += " (not left in its order)";
    if (stored() != was) off += " (its stored order not as found: '" + stored() + "', was '" + was + "')";
    *said = std::to_string(cards.count) + " cards; the first's menu " + top + "; the last's " + bottom + "; VoiceOver on the first: " +
            actionsOf(card0) + "; Option-Down said '" + downSaid + "', kept as the drag keeps it";
    return off;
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

