// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Offline and Night as a toolbar's item: see OfflineNight.h.
#import "Windowing/OfflineNight.h"

#import "Foundation/L10n.h"
#import "Foundation/MainThread.h"
#import "Foundation/Network.h"
#import "Foundation/Observe.h"
#import "Foundation/SettingChanged.h"
#import "Foundation/Strings.h"
#import "UI/Night.h"

#import <objc/runtime.h>

@interface ADIFOfflineNight () <NSToolbarItemValidation>
@end

@implementation ADIFOfflineNight {
    __weak NSToolbarItemGroup *_group;  // which keeps this
}

+ (NSToolbarItemGroup *)newItem:(NSToolbarItemIdentifier)identifier prefix:(NSString *)prefix {
    ADIFOfflineNight *me = [[ADIFOfflineNight alloc] init];
    NSArray<NSImage *> *images = @[
        [NSImage imageWithSystemSymbolName:@"wifi.slash" accessibilityDescription:nil],
        [NSImage imageWithSystemSymbolName:@"moon.stars" accessibilityDescription:nil]
    ];
    NSToolbarItemGroup *group = [NSToolbarItemGroup groupWithItemIdentifier:identifier images:images
                                                              selectionMode:NSToolbarItemGroupSelectionModeSelectAny
                                                                     labels:@[ T(@"Offline"), T(@"Night") ]
                                                                     target:me action:@selector(clicked:)];
    NSMutableArray<NSToolbarItem *> *items = [NSMutableArray array];
    for (NSString *name in @[ @"offline", @"night" ]) {
        NSToolbarItem *item = [[NSToolbarItem alloc] initWithItemIdentifier:[prefix stringByAppendingString:name]];
        item.image = images[items.count];
        [items addObject:item];
    }
    group.subitems = items;
    group.selectionMode = NSToolbarItemGroupSelectionModeSelectAny;
    // Buttons or nothing: never AppKit's collapsed pop-up, a blank capsule for buttons that can each be on.
    group.controlRepresentation = NSToolbarItemGroupControlRepresentationExpanded;
    objc_setAssociatedObject(group, @selector(newItem:prefix:), me, OBJC_ASSOCIATION_RETAIN_NONATOMIC);  // a target is weak
    me->_group = group;
    [me retitle];
    [me follow];
    __weak ADIFOfflineNight *weakMe = me;
    settings::observe({&settings::offline.spec, &settings::nightMode.spec}, me, ^(NSNotification *) { [weakMe follow]; });
    ui::observe(ADIFLanguageChangedNotification, nil, me, ^(NSNotification *) { [weakMe retitle]; });
    return group;
}

- (void)retitle {
    NSToolbarItemGroup *group = _group;
    group.paletteLabel = T(@"Offline and Night");
    NSString *const names[] = {T(@"Offline"), T(@"Night")};
    NSString *const tips[] = {T(@"Offline Mode: nothing fetched or sent, for when there is no signal (on while lit)"),
                              T(@"Night Mode: red, for your night vision (on while lit)")};
    for (NSUInteger i = 0; i < 2 && i < group.subitems.count; ++i) {
        group.subitems[i].label = names[i];
        group.subitems[i].toolTip = tips[i];
        group.subitems[i].image.accessibilityDescription = names[i];
    }
}

- (void)follow {
    NSToolbarItemGroup *group = _group;
    const BOOL on[] = {ADIFOffline(), ADIFNightMode()};
    for (NSInteger i = 0; i < 2 && i < (NSInteger)group.subitems.count; ++i)
        if ([group isSelectedAtIndex:i] != on[i]) [group setSelected:on[i] atIndex:i];
}

- (BOOL)validateToolbarItem:(NSToolbarItem *)item {
    [self follow];
    return YES;
}

// The one clicked is the one that no longer says what its switch is.
- (void)clicked:(id)sender {
    ADIF_ASSERT_MAIN("a view's Offline or Night clicked");
    NSToolbarItemGroup *group = _group;
    if ([group isSelectedAtIndex:0] != ADIFOffline()) ADIFSetOffline(!ADIFOffline());
    else if ([group isSelectedAtIndex:1] != ADIFNightMode()) ADIFSetNightMode(!ADIFNightMode());
    [self follow];
}

@end
