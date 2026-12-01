// SPDX-License-Identifier: GPL-3.0-or-later

// The Operating Console's toolbar: see ConsoleToolbar.h. Its parts: the layout menu, and the delegate that makes it (AppKit's facts
// as read in Apple's documentation and the macOS 27.2 SDK's headers, 2026-12-01).
#import "Windowing/ConsoleToolbar.h"

#import "Foundation/L10n.h"
#import "Foundation/MainThread.h"

namespace {

NSToolbarIdentifier const kToolbar = @"console.toolbar";
NSToolbarItemIdentifier const kLayout = @"console.toolbar.layout";

}  // namespace

#pragma mark - The layout menu

// The layout menu: Console Layout Options' own menu. AppKit's menu form of an NSMenuToolbarItem (what its overflow menu shows) makes
// the item's menu its submenu every time it is asked for, and a menu that is already a submenu (the plugin's menu holds this one)
// can't be another's: AppKit raises "Menu to be set as submenu is already a submenu of some menu" (macOS 27.2). So its form is its
// own: an item that shows the same menu where the pointer is.
@interface ADIFConsoleLayoutItem : NSMenuToolbarItem
@end

@implementation ADIFConsoleLayoutItem {
    NSMenuItem *_form;
}
- (NSMenuItem *)menuFormRepresentation {
    return _form;
}
- (void)setMenuFormRepresentation:(NSMenuItem *)form {
    _form = form;
}
- (void)showLayouts:(id)sender {
    [self.menu popUpMenuPositioningItem:nil atLocation:NSEvent.mouseLocation inView:nil];
}
@end

#pragma mark - The toolbar

@interface ADIFConsoleToolbar () <NSToolbarDelegate>
@end

@implementation ADIFConsoleToolbar {
    NSToolbar *_toolbar;
    NSMenu *_layouts;
    ADIFConsoleLayoutItem *_layoutItem;
    NSString *_layoutName, *_layoutTip;
}

- (instancetype)initWithLayouts:(NSMenu *)layouts {
    if (!(self = [super init])) return nil;
    _layouts = layouts;
    _layoutName = T(@"Console Layout Options");
    _layoutTip = _layoutName;
    _toolbar = [[NSToolbar alloc] initWithIdentifier:kToolbar];
    _toolbar.delegate = self;
    // Not customisable, and nothing kept: no configuration autosaved (NSToolbar's default, said here), the display mode fixed.
    _toolbar.allowsUserCustomization = NO;
    _toolbar.autosavesConfiguration = NO;
    if (@available(macOS 15.0, *)) _toolbar.allowsDisplayModeCustomization = NO;
    _toolbar.displayMode = NSToolbarDisplayModeIconOnly;  // HIG Toolbars: symbols rather than text
    return self;
}

- (NSToolbar *)toolbar {
    return _toolbar;
}

- (NSArray<NSToolbarItemIdentifier> *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar {
    // The layout menu, leading.
    return @[ kLayout ];
}

- (NSArray<NSToolbarItemIdentifier> *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar {
    return [self toolbarDefaultItemIdentifiers:toolbar];
}

- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar itemForItemIdentifier:(NSToolbarItemIdentifier)identifier willBeInsertedIntoToolbar:(BOOL)flag {
    ADIF_ASSERT_MAIN("the console's toolbar made an item");
    if ([identifier isEqualToString:kLayout]) return [self layoutItem];
    return nil;
}

// The layout menu: the layout in force as its title, a pull-down of Console Layout Options. The last to go into the overflow menu
// (HIG Toolbars: define which items move there first): its form shows the same menu.
- (NSToolbarItem *)layoutItem {
    if (_layoutItem) return _layoutItem;
    _layoutItem = [[ADIFConsoleLayoutItem alloc] initWithItemIdentifier:kLayout];
    NSMenuItem *form = [[NSMenuItem alloc] initWithTitle:_layoutName action:@selector(showLayouts:) keyEquivalent:@""];
    form.target = _layoutItem;
    form.identifier = kLayout;
    _layoutItem.menuFormRepresentation = form;  // before the menu, which AppKit's own form would take as its submenu
    _layoutItem.menu = _layouts;
    _layoutItem.visibilityPriority = NSToolbarItemVisibilityPriorityHigh;
    [self showLayout:_layoutName tip:_layoutTip];
    return _layoutItem;
}

- (void)showLayout:(NSString *)name tip:(NSString *)tip {
    _layoutName = name, _layoutTip = tip;
    if (!_layoutItem) return;
    if (![_layoutItem.title isEqualToString:name]) _layoutItem.title = name;
    _layoutItem.label = T(@"Console Layout Options");
    _layoutItem.paletteLabel = _layoutItem.label;
    _layoutItem.toolTip = tip;
    _layoutItem.menuFormRepresentation.title = name;
}

- (void)retitle {
    [self showLayout:_layoutName tip:_layoutTip];
}

@end
