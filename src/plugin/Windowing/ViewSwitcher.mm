// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The view switcher: see ViewSwitcher.h. Its parts: the control, and its item with its form in the overflow menu.
#import "Windowing/ViewSwitcher.h"

#import "Foundation/L10n.h"
#import "Foundation/Observe.h"
#import "Foundation/Strings.h"
#import "Windowing/Console.h"
#include "adif_layout.h"

namespace layout = adif::layout;

NSToolbarItemIdentifier const ADIFViewSwitcherItem = @"views.switcher";

@interface ADIFViewSwitcher () <NSMenuDelegate>
@end

@implementation ADIFViewSwitcher {
    NSMenuItem *_form;  // in the overflow menu: View, its submenu the views, the one shown ticked
}

- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.segmentCount = (NSInteger)layout::kViews.size();
    self.trackingMode = NSSegmentSwitchTrackingSelectOne;
    self.identifier = ADIFViewSwitcherItem;
    self.target = self;
    self.action = @selector(chosen:);
    _form = [[NSMenuItem alloc] initWithTitle:@"" action:nil keyEquivalent:@""];
    _form.identifier = ADIFViewSwitcherItem;
    _form.submenu = [[NSMenu alloc] initWithTitle:@""];
    _form.submenu.delegate = self;
    for (layout::View v : layout::kViews) {
        NSMenuItem *mi = [_form.submenu addItemWithTitle:@"" action:@selector(itemChosen:) keyEquivalent:@""];
        mi.target = self;
        mi.tag = (NSInteger)v;
        mi.identifier = [ADIFViewSwitcherItem stringByAppendingFormat:@".%s", layout::idOf(v)];
    }
    [self retitle];
    [self follow];
    __weak ADIFViewSwitcher *me = self;
    ui::observe(ADIFViewChangedNotification, nil, self, ^(NSNotification *) { [me follow]; });
    ui::observe(ADIFLanguageChangedNotification, nil, self, ^(NSNotification *) { [me retitle]; });
    return self;
}

- (void)follow {
    self.selectedSegment = (NSInteger)console::view();
}

- (void)retitle {
    self.accessibilityLabel = T(@"View");
    _form.title = _form.submenu.title = T(@"View");
    for (NSInteger i = 0; i < self.segmentCount; ++i) {
        NSString *name = T(@(layout::nameOf(layout::kViews[(size_t)i])));
        [self setLabel:name forSegment:i];
        [self setToolTip:[NSString stringWithFormat:@"%@ (⌘%ld)", name, (long)i + 1] forSegment:i];
        _form.submenu.itemArray[(NSUInteger)i].title = name;
    }
    [self sizeToFit];
}

- (void)chosen:(id)sender {
    const NSInteger at = self.selectedSegment;
    if (at >= 0) console::showView(layout::kViews[(size_t)at]);
    [self follow];
}

- (void)itemChosen:(NSMenuItem *)sender {
    console::showView((layout::View)sender.tag);
}

- (void)menuNeedsUpdate:(NSMenu *)menu {
    for (NSMenuItem *mi in menu.itemArray) mi.state = mi.tag == (NSInteger)console::view() ? NSControlStateValueOn : NSControlStateValueOff;
}

+ (NSToolbarItem *)newItem {
    ADIFViewSwitcher *control = [[ADIFViewSwitcher alloc] initWithFrame:NSZeroRect];
    NSToolbarItem *item = [[NSToolbarItem alloc] initWithItemIdentifier:ADIFViewSwitcherItem];
    item.view = control;
    item.label = item.paletteLabel = T(@"View");
    item.visibilityPriority = NSToolbarItemVisibilityPriorityUser;
    item.menuFormRepresentation = control->_form;
    return item;
}

@end
