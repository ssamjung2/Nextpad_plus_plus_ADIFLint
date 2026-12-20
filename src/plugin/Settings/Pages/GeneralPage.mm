// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' General page: see GeneralPage.h. Its parts: the page's table for search; Keyboard Shortcuts' rows and the view that
// takes the keys pressed; the groups (Night Mode, Offline Mode, Slow Network Connection, Language, Keyboard Shortcuts); the sheet
// that adds or changes a shortcut; and search's entries.
#import "Settings/Pages/GeneralPage.h"
#import "Settings/SettingsInternal.h"
#import "Settings/SettingsWindowInternal.h"

#import "UI/Theme.h"
#import "UI/Night.h"
#import "Foundation/L10n.h"

#import "Foundation/Network.h"
#import "Foundation/Observe.h"

#import "Services/Shortcuts.h"

#include "Foundation/PluginHost.h"

#import "Foundation/Strings.h"
#import "Foundation/SettingChanged.h"
#import "UI/Presenting.h"

using namespace settingsinternal;

namespace {

// The language popup's first item: Nextpad++'s, named.
NSString *sameAsHost() {
    std::string host = ADIFHostLanguage(), hostName = "English";
    for (const auto &[c, name] : ADIFLanguages())
        if (c == host) hostName = name;
    return TF(@"Same as Nextpad++ ({language})", @{@"language" : @(hostName.c_str())});
}

// The language chosen, as its popup shows it.
NSString *languageShown() {
    for (const auto &[code, name] : ADIFLanguages())
        if (code == settings::uiLanguage.get()) return @(name.c_str());
    return sameAsHost();
}

// What the page shows, in its order: each group's heading, then what is in it (Search.h, searchEntries); the page labels its rows
// from it, so each label is written once.
const settingssearch::Entries &entries() {
    static const settingssearch::Entries table = {
        {@"settings.night", nil, N(@"Night Mode"), nil, &settings::nightMode.spec},
        {@"settings.night", @"settings.night.switch", N(@"Night Mode"), nil, &settings::nightMode.spec},
        {@"settings.offline", nil, N(@"Offline Mode"), nil, &settings::offline.spec},
        {@"settings.offline", @"settings.offline.switch", N(@"Offline Mode"), nil, &settings::offline.spec},
        {@"settings.slownet", nil, N(@"Slow Network Connection"), nil, &settings::slowNetwork.spec},
        {@"settings.slownet", @"settings.slownet.switch", N(@"Slow Network Connection"), nil, &settings::slowNetwork.spec},
        // Its heading sums up the language chosen.
        {@"settings.language", nil, N(@"Language"), nil, nullptr, true, nil, ^NSString * { return languageShown(); }},
        {@"settings.language", @"settings.language.popup", N(@"Language"), nil, &settings::uiLanguage.spec, true, nil,
         ^NSString * { return languageShown(); }},
        {@"settings.keyboard", nil, N(@"Keyboard Shortcuts")},
        {@"settings.keyboard", @"settings.keyboard.add", N(@"Add…")},
        {@"settings.keyboard", @"settings.keyboard.change", N(@"Change…")},
        {@"settings.keyboard", @"settings.keyboard.remove", N(@"Remove")},
    };
    return table;
}
NSString *label(NSString *group, NSString *control) { return settingssearch::label(entries(), group, control); }
NSString *groupTitle(NSString *group) { return settingssearch::title(entries(), group, nil); }  // English: sectionGroup translates

}  // namespace

#pragma mark - The rows and keys of Keyboard Shortcuts

// The table's rows, and the field that takes the keys pressed.

// The commands with a shortcut, in the menu's order.
@interface ADIFShortcutRows : NSObject <NSTableViewDataSource, NSTableViewDelegate> {
@public
    std::vector<std::string> ids;
}
- (void)reload;
@end

@implementation ADIFShortcutRows
- (void)reload {
    ids.clear();
    for (const shortcuts::Command &c : shortcuts::commands())
        if (!shortcuts::shortcutOf(c).empty()) ids.push_back(c.id);
}
- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView {
    return (NSInteger)ids.size();
}
- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    NSTextField *f = [tableView makeViewWithIdentifier:column.identifier owner:self];
    if (!f) {
        f = [NSTextField labelWithString:@""];
        f.identifier = column.identifier;
        f.lineBreakMode = NSLineBreakByTruncatingTail;
    }
    const shortcuts::Command *c = row >= 0 && (size_t)row < ids.size() ? shortcuts::find(ids[(size_t)row]) : nullptr;
    BOOL keys = [column.identifier isEqualToString:@"shortcut"];
    f.stringValue = !c ? @"" : keys ? ADIFString(shortcuts::shortcutOf(*c)) : c->item.title;
    f.font = keys ? [NSFont monospacedSystemFontOfSize:NSFont.systemFontSize weight:NSFontWeightRegular]
                  : [NSFont systemFontOfSize:NSFont.systemFontSize];
    return f;
}
@end

// Takes the next keys pressed (Escape cancels), whatever they are: the menus don't see them while it is focused.
@interface ADIFKeyRecorder : NSView
@property(nonatomic, copy) void (^onKeys)(NSString *key, NSEventModifierFlags modifiers);
@property(nonatomic, copy) void (^onCancel)(void);
@property(nonatomic, copy) void (^onRefused)(void);
@end

@implementation ADIFKeyRecorder
- (BOOL)acceptsFirstResponder {
    return YES;
}
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    if (self.window.firstResponder != self) return NO;
    [self take:event];
    return YES;
}
- (void)keyDown:(NSEvent *)event {
    [self take:event];
}
- (void)take:(NSEvent *)event {
    if ([event.charactersIgnoringModifiers isEqualToString:@"\x1b"]) {
        if (self.onCancel) self.onCancel();
        return;
    }
    NSString *key = nil;
    NSEventModifierFlags modifiers = 0;
    if (shortcuts::fromEvent(event, &key, &modifiers)) {
        if (self.onKeys) self.onKeys(key, modifiers);
    } else if (self.onRefused) {
        self.onRefused();
    }
}
- (BOOL)becomeFirstResponder {
    self.needsDisplay = YES;
    return YES;
}
- (void)drawRect:(NSRect)dirty {
    NSBezierPath *box = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 1, 1) xRadius:6 yRadius:6];
    [NSColor.textBackgroundColor setFill];
    [box fill];
    [(self.window.firstResponder == self ? NSColor.keyboardFocusIndicatorColor : NSColor.separatorColor) setStroke];
    box.lineWidth = self.window.firstResponder == self ? 2 : 1;
    [box stroke];
}
@end

#pragma mark - The page

@implementation ADIFGeneralPage {
    NSSwitch *_offline;
    NSPopUpButton *_language;
    NSSwitch *_night;  // Night Mode's
    id _nightObserver, _shortcutsObserver;
    NSTableView *_shortcutsTable;                    // General → Keyboard Shortcuts
    id _shortcutRows;                                // its rows (ADIFShortcutRows)
    NSTextField *_shortcutsStatus;
    NSWindow *_shortcutSheet;                        // Add or Change a shortcut
    NSPopUpButton *_shortcutCommand;                 // Add: the command
    NSTextField *_shortcutKeys, *_shortcutProblem;
    NSButton *_shortcutSet;
    NSString *_shortcutEditing;                      // Change: the command's id
    NSString *_shortcutPendingKey;
    NSEventModifierFlags _shortcutPendingModifiers;
    NSSwitch *_slowNetwork;
}

// Made in this order, so their observers (Night Mode's, Keyboard Shortcuts') are added in it; shown with Night Mode first.
- (NSArray<NSView *> *)sections {
    NSStackView *language = [self languageSection], *offline = [self offlineSection], *slowNetwork = [self slowNetworkSection];
    NSStackView *night = [self nightSection], *keyboard = [self keyboardSection];
    NSArray<NSStackView *> *groups = @[ night, offline, slowNetwork, language, keyboard ];
    for (NSStackView *group in groups) [self registerGroup:group];
    return groups;
}

- (NSStackView *)languageSection {
    _language = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    _language.identifier = @"settings.language.popup";
    [_language addItemWithTitle:@"-"];  // Nextpad++'s language, named in setLanguage:
    _language.lastItem.representedObject = @"";
    for (const auto &[code, name] : ADIFLanguages()) {
        [_language addItemWithTitle:@(name.c_str())];
        _language.lastItem.representedObject = @(code.c_str());
    }
    _language.target = self;
    _language.action = @selector(languageChosen:);
    // Its explanation is the row's note: when a choice shows, and who drafted the translations.
    NSString *help = T(@"The language of ADIF Lint's menu, windows and messages. The translations were drafted by Claude, "
                       @"an AI, and are waiting for review by native speakers; anything not yet translated shows in "
                       @"English, and so does the User Guide. The menu and new messages change at once; windows ADIF "
                       @"Lint has already shown change when Nextpad++ starts again.");
    return sectionGroup(groupTitle(@"settings.language"), @"globe",
                        @[ withNoteBelow(settingRow(label(@"settings.language", @"settings.language.popup"), help, nil, @[ steady(_language) ])) ],
                        @"settings.language", YES, nil);
}

- (void)languageChosen:(id)sender {
    NSString *code = _language.selectedItem.representedObject ?: @"";
    settings::uiLanguage.set(ADIFStd(code));
    ADIFLoadLanguage();
}

- (void)setLanguage:(NSString *)code {
    [_language itemAtIndex:0].title = sameAsHost();
    NSInteger at = [_language indexOfItemWithRepresentedObject:code ?: @""];
    [_language selectItemAtIndex:at < 0 ? 0 : at];
    [self summarize];
}

// Each of the three switches below (Offline Mode, Slow Network Connection, Night Mode) is a row of its card, its explanation the row's
// note (the Settings plan's section 5: one setting a row, its control at the trailing edge).
- (NSStackView *)offlineSection {
    _offline = [self toggleWithAction:@selector(offlineToggled:)];
    _offline.identifier = @"settings.offline.switch";
    NSString *help = T(@"For off-grid operating, or to be sure nothing is sent. Callbook lookups, spots, uploads (TQSL "
                       @"too), imports from the online services, downloads and web pages are refused while it is on; "
                       @"everything that works on this Mac's files goes on, and Sync Activity still hears the programs on "
                       @"this Mac.");
    return sectionGroup(groupTitle(@"settings.offline"), @"wifi.slash",
                        @[ settingRow(label(@"settings.offline", @"settings.offline.switch"), help, nil, @[ _offline ]) ], @"settings.offline", YES,
                        nil);
}

// Slow Network Connection: the small requests operating needs, none of the heavy ones (Network.h).
- (NSStackView *)slowNetworkSection {
    _slowNetwork = [self toggleWithAction:@selector(slowNetworkToggled:)];
    _slowNetwork.identifier = @"settings.slownet.switch";
    _slowNetwork.state = ADIFSlowNetwork() ? NSControlStateValueOn : NSControlStateValueOff;
    ADIFSettingRow *row = settingRow(label(@"settings.slownet", @"settings.slownet.switch"),
                                     T(@"For a slow or metered link (a phone's hotspot, a satellite link): callbook lookups, uploads and Sync, "
                                       @"imports you ask for, and the spot list from Spothole and ClubsOTA every five minutes go on; the heavy "
                                       @"downloads wait."),
                                     @"Left out while it is on: DX cluster connections and PSKReporter's reports, Map Detail and park-outline "
                                     @"downloads, space weather, and the LoTW user list's weekly update. Turn it off when you're on a faster "
                                     @"connection, and they pick up where they left off.",
                                     @[ _slowNetwork ]);
    return sectionGroup(groupTitle(@"settings.slownet"), @"tortoise", @[ row ], @"settings.slownet", YES, nil);
}

- (void)slowNetworkToggled:(NSSwitch *)sender {
    ADIFSetSlowNetwork(sender.state == NSControlStateValueOn);
    [self summarize];
}

- (void)offlineToggled:(id)sender {
    ADIFSetOffline(_offline.state == NSControlStateValueOn);
    [self summarize];
}

- (void)setOffline:(BOOL)on {
    _offline.state = on ? NSControlStateValueOn : NSControlStateValueOff;
    [self summarize];
}

- (NSStackView *)nightSection {
    _night = [self toggleWithAction:@selector(nightToggled:)];
    _night.identifier = @"settings.night.switch";
    _night.state = ADIFNightMode() ? NSControlStateValueOn : NSControlStateValueOff;
    if (!_nightObserver) {
        __weak ADIFGeneralPage *weakSelf = self;
        _nightObserver = settings::observe({&settings::nightMode.spec}, self, ^(NSNotification *) {
            ADIFGeneralPage *me = weakSelf;
            if (me) me->_night.state = ADIFNightMode() ? NSControlStateValueOn : NSControlStateValueOff;
        });
    }
    ADIFSettingRow *row = settingRow(label(@"settings.night", @"settings.night.switch"),
                                     T(@"Red on black, to keep your night vision: the Map in its Night palette, and every window drawn red: ADIF "
                                       @"Lint's, Nextpad++'s editor and its other windows, and each one opened while it is on."),
                                     @"Title bars and the menu bar are drawn by macOS, outside any app: for the whole screen, add macOS's Color "
                                     @"Filters (System Settings, Accessibility, Display, Color Filters: Color Tint, red).",
                                     @[ _night ]);
    return sectionGroup(groupTitle(@"settings.night"), @"moon.stars", @[ row ], @"settings.night", YES, nil);
}

- (void)nightToggled:(NSSwitch *)sender {
    ADIFSetNightMode(sender.state == NSControlStateValueOn);
}

#pragma mark - Keyboard Shortcuts

- (NSStackView *)keyboardSection {
    NSView *help = explained(@"ADIF Lint's commands that have a shortcut. Add gives one to another command; Change and Remove act on the "
                             @"one chosen.",
                             @"A shortcut is its menu item's: one set in Nextpad++'s Shortcut Mapper (Edit, Shortcut Mapper, the Plugin "
                             @"commands tab) shows here too, and Nextpad++ puts its own back when it starts. The ones set here are kept in "
                             @"ADIFLint.ini and put back on commands that have none. A shortcut needs Command, Control or Option (a function "
                             @"key will do alone); one another menu item already uses is refused, naming it.");
    ADIFShortcutRows *rows = [[ADIFShortcutRows alloc] init];
    [rows reload];
    _shortcutRows = rows;
    _shortcutsTable = [[NSTableView alloc] initWithFrame:NSZeroRect];
    _shortcutsTable.identifier = @"settings.keyboard.table";
    _shortcutsTable.usesAlternatingRowBackgroundColors = YES;
    _shortcutsTable.allowsMultipleSelection = NO;
    _shortcutsTable.target = self;
    _shortcutsTable.doubleAction = @selector(shortcutChange:);
    NSTableColumn *command = [[NSTableColumn alloc] initWithIdentifier:@"command"];
    command.title = T(@"Command");
    command.resizingMask = NSTableColumnAutoresizingMask;
    command.width = 280;
    NSTableColumn *keys = [[NSTableColumn alloc] initWithIdentifier:@"shortcut"];
    keys.title = T(@"Shortcut");
    keys.width = 110;
    [_shortcutsTable addTableColumn:command];
    [_shortcutsTable addTableColumn:keys];
    _shortcutsTable.columnAutoresizingStyle = NSTableViewFirstColumnOnlyAutoresizingStyle;
    _shortcutsTable.dataSource = rows;
    _shortcutsTable.delegate = rows;
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    scroll.documentView = _shortcutsTable;
    scroll.hasVerticalScroller = YES;
    scroll.autohidesScrollers = YES;
    scroll.borderType = NSBezelBorder;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll.heightAnchor constraintEqualToConstant:170].active = YES;
    NSButton *add = [NSButton buttonWithTitle:label(@"settings.keyboard", @"settings.keyboard.add") target:self
                                       action:@selector(shortcutAdd:)];
    add.identifier = @"settings.keyboard.add";
    NSButton *change = [NSButton buttonWithTitle:label(@"settings.keyboard", @"settings.keyboard.change") target:self
                                          action:@selector(shortcutChange:)];
    change.identifier = @"settings.keyboard.change";
    NSButton *remove = [NSButton buttonWithTitle:label(@"settings.keyboard", @"settings.keyboard.remove") target:self
                                          action:@selector(shortcutRemove:)];
    remove.identifier = @"settings.keyboard.remove";
    ADIFWrapRow *buttons = trailingButtons(@[ add, change, remove ]);  // under the list, at its trailing edge (Settings' button rows)
    _shortcutsStatus = wrapping(@"", theme::small(), theme::faint());
    _shortcutsStatus.identifier = @"settings.keyboard.status";
    if (!_shortcutsObserver) {
        __weak ADIFGeneralPage *weakSelf = self;
        // A shortcut kept, or removed (its setting), and the kept ones put on the menus again: the list again.
        _shortcutsObserver = settings::observe({&settings::shortcut.spec()}, self, ^(NSNotification *) { [weakSelf reloadShortcuts]; });
        ui::observe(ADIFShortcutsRestoredNotification, nil, self, ^(NSNotification *) { [weakSelf reloadShortcuts]; });
    }
    NSStackView *group = sectionGroup(groupTitle(@"settings.keyboard"), @"keyboard", @[ help, scroll, buttons, _shortcutsStatus ],
                                      @"settings.keyboard", YES, nil);
    [scroll.widthAnchor constraintEqualToAnchor:help.widthAnchor].active = YES;
    return group;
}

- (void)reloadShortcuts {
    [(ADIFShortcutRows *)_shortcutRows reload];
    [_shortcutsTable reloadData];
}

// The chosen row's command, "" none.
- (std::string)chosenShortcut {
    ADIFShortcutRows *rows = (ADIFShortcutRows *)_shortcutRows;
    NSInteger r = _shortcutsTable.selectedRow;
    return r >= 0 && (size_t)r < rows->ids.size() ? rows->ids[(size_t)r] : std::string();
}

- (void)shortcutRemove:(id)sender {
    std::string id = [self chosenShortcut];
    if (id.empty()) {
        _shortcutsStatus.stringValue = T(@"Choose the shortcut to remove.");
        return;
    }
    shortcuts::remove(id);
    _shortcutsStatus.stringValue = @"";
}

- (void)shortcutAdd:(id)sender {
    [self showShortcutSheet:nil];
}

- (void)shortcutChange:(id)sender {
    std::string id = [self chosenShortcut];
    if (id.empty()) {
        _shortcutsStatus.stringValue = T(@"Choose the shortcut to change.");
        return;
    }
    [self showShortcutSheet:ADIFString(id)];
}

#pragma mark - The shortcut sheet

// Add or Change: the command (Add: chosen from those with no shortcut), the keys pressed, Set.
- (void)showShortcutSheet:(NSString *)commandId {
    if (_shortcutSheet) return;
    _shortcutEditing = commandId;
    _shortcutPendingKey = nil;
    _shortcutPendingModifiers = 0;
    NSWindow *sheet = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 440, 230)
                                                  styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
    sheet.identifier = @"settings.keyboard.sheet";
    sheet.releasedWhenClosed = NO;
    _shortcutSheet = sheet;
    NSTextField *title = [NSTextField labelWithString:commandId ? T(@"Change Shortcut") : T(@"Add Shortcut")];
    title.font = theme::title2(NSFontWeightBold);
    NSView *which = nil;
    if (commandId) {
        const shortcuts::Command *c = shortcuts::find(ADIFStd(commandId));
        which = [NSTextField labelWithString:c ? c->item.title : commandId];
    } else {
        _shortcutCommand = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
        _shortcutCommand.identifier = @"settings.keyboard.command";
        for (const shortcuts::Command &c : shortcuts::commands())
            if (shortcuts::shortcutOf(c).empty()) {
                [_shortcutCommand addItemWithTitle:c.item.title];
                _shortcutCommand.lastItem.representedObject = ADIFString(c.id);
            }
        which = _shortcutCommand;
    }
    ADIFKeyRecorder *recorder = [[ADIFKeyRecorder alloc] initWithFrame:NSZeroRect];
    recorder.identifier = @"settings.keyboard.recorder";
    recorder.translatesAutoresizingMaskIntoConstraints = NO;
    [recorder.heightAnchor constraintEqualToConstant:34].active = YES;
    _shortcutKeys = [NSTextField labelWithString:T(@"Type the shortcut")];
    _shortcutKeys.identifier = @"settings.keyboard.keys";
    _shortcutKeys.font = theme::monospaced(theme::title3());
    _shortcutKeys.translatesAutoresizingMaskIntoConstraints = NO;
    [recorder addSubview:_shortcutKeys];
    [NSLayoutConstraint activateConstraints:@[
        [_shortcutKeys.centerYAnchor constraintEqualToAnchor:recorder.centerYAnchor],
        [_shortcutKeys.leadingAnchor constraintEqualToAnchor:recorder.leadingAnchor constant:10]
    ]];
    _shortcutProblem = wrapping(@"", theme::small(), theme::error());
    _shortcutProblem.identifier = @"settings.keyboard.problem";
    __weak ADIFGeneralPage *weakSelf = self;
    recorder.onKeys = ^(NSString *key, NSEventModifierFlags modifiers) {
        ADIFGeneralPage *me = weakSelf;
        if (!me) return;
        me->_shortcutPendingKey = key;
        me->_shortcutPendingModifiers = modifiers;
        me->_shortcutKeys.stringValue = ADIFString(shortcuts::describe(key, modifiers));
        me->_shortcutProblem.stringValue = @"";
        me->_shortcutSet.enabled = YES;
    };
    recorder.onRefused = ^{
        ADIFGeneralPage *me = weakSelf;
        if (me) me->_shortcutProblem.stringValue = T(@"A shortcut needs Command, Control or Option (a function key will do alone).");
    };
    recorder.onCancel = ^{ [weakSelf closeShortcutSheet:nil]; };
    NSButton *cancel = [NSButton buttonWithTitle:T(@"Cancel") target:self action:@selector(closeShortcutSheet:)];
    cancel.identifier = @"settings.keyboard.cancel";
    _shortcutSet = [NSButton buttonWithTitle:T(@"Set") target:self action:@selector(shortcutSetPressed:)];
    _shortcutSet.identifier = @"settings.keyboard.set";
    _shortcutSet.enabled = NO;
    NSView *gap = [NSView new];
    [gap setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSStackView *buttons = [NSStackView stackViewWithViews:@[ gap, cancel, _shortcutSet ]];
    NSStackView *stack = [NSStackView stackViewWithViews:@[ title, which, recorder, _shortcutProblem, buttons ]];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.spacing = 10;
    stack.edgeInsets = NSEdgeInsetsMake(18, 20, 16, 20);
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [sheet.contentView addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:sheet.contentView.topAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:sheet.contentView.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:sheet.contentView.trailingAnchor],
        [stack.bottomAnchor constraintLessThanOrEqualToAnchor:sheet.contentView.bottomAnchor],
        [recorder.widthAnchor constraintEqualToAnchor:stack.widthAnchor constant:-40],
        [buttons.widthAnchor constraintEqualToAnchor:stack.widthAnchor constant:-40],
        [_shortcutProblem.widthAnchor constraintEqualToAnchor:stack.widthAnchor constant:-40]
    ]];
    if (!ui::sheet(sheet, self.settings.view.window)) [sheet makeKeyAndOrderFront:nil];
    [sheet makeFirstResponder:recorder];
}

- (void)closeShortcutSheet:(id)sender {
    NSWindow *sheet = _shortcutSheet;
    _shortcutSheet = nil;
    if (!sheet) return;
    if (sheet.sheetParent) [sheet.sheetParent endSheet:sheet];
    [sheet orderOut:nil];
}

- (void)shortcutSetPressed:(id)sender {
    std::string id = _shortcutEditing ? ADIFStd(_shortcutEditing) : ADIFStd(_shortcutCommand.selectedItem.representedObject);
    if (id.empty() || !_shortcutPendingKey) return;
    std::string conflict;
    if (!shortcuts::assign(id, _shortcutPendingKey, _shortcutPendingModifiers, &conflict)) {
        _shortcutProblem.stringValue = conflict.empty() ? T(@"That shortcut can't be used.")
                                                        : TF(@"{item} uses it already: choose another, or remove it there first.",
                                                             @{@"item" : ADIFString(conflict)});
        return;
    }
    [self closeShortcutSheet:nil];
    _shortcutsStatus.stringValue = @"";
}

#pragma mark - Summary and search

// What its group's heading says (Settings' summarize).
- (void)summarizeGroups {
    auto say = ^(NSString *ident, NSString *text) { [self say:text ofGroup:ident]; };
    say(@"settings.language", _language.titleOfSelectedItem);
}

+ (settingssearch::Entries)searchEntries {
    return entries();
}

@end
