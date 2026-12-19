// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Map's controls made alike: the token fields' completions, swatches, menu items, lines and rows of views, and icon buttons.
// Its parts: ADIFTokenCompleter, swatch, menuItem, controlLine, controlRows, iconOnly (interface in MapInternal.h).

#import "Panels/Map/MapInternal.h"
#import "Foundation/L10n.h"
#import "UI/Controls.h"

#include <algorithm>

@implementation ADIFTokenCompleter
- (NSArray *)tokenField:(NSTokenField *)tokenField
    completionsForSubstring:(NSString *)substring
               indexOfToken:(NSInteger)tokenIndex
        indexOfSelectedItem:(NSInteger *)selectedIndex {
    NSMutableArray *starts = [NSMutableArray array], *contains = [NSMutableArray array];
    for (NSString *c in _candidates) {
        NSRange r = [c rangeOfString:substring options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch];
        if (r.location == 0) [starts addObject:c];
        else if (r.location != NSNotFound) [contains addObject:c];
        if (starts.count >= 40) break;
    }
    [starts addObjectsFromArray:[contains subarrayWithRange:NSMakeRange(0, std::min<NSUInteger>(contains.count,
                                                                                    40 - std::min<NSUInteger>(40, starts.count)))]];
    if (selectedIndex) *selectedIndex = starts.count ? 0 : -1;
    return starts;
}
@end

namespace map {

NSImage *swatch(NSColor *color, bool diamond) {
    return [NSImage imageWithSize:NSMakeSize(12, 12)
                          flipped:NO
                   drawingHandler:^BOOL(NSRect r) {
                       NSBezierPath *p = [NSBezierPath bezierPath];
                       if (diamond) {
                           [p moveToPoint:NSMakePoint(6, 11)];
                           [p lineToPoint:NSMakePoint(1, 6)];
                           [p lineToPoint:NSMakePoint(6, 1)];
                           [p lineToPoint:NSMakePoint(11, 6)];
                           [p closePath];
                       } else {
                           p = [NSBezierPath bezierPathWithRect:NSInsetRect(r, 1, 1)];
                       }
                       [color setFill];
                       [p fill];
                       return YES;
                   }];
}

NSMenuItem *menuItem(NSMenu *menu, NSString *title, bool on, void (^action)(void)) {
    NSMenuItem *i = [menu addItemWithTitle:T(title) action:nil keyEquivalent:@""];
    i.state = on ? NSControlStateValueOn : NSControlStateValueOff;
    if (action) ADIFBlockMenuItem(i, action);
    else i.enabled = NO;
    return i;
}

NSStackView *controlLine(NSArray<NSView *> *views) {
    NSStackView *r = [NSStackView stackViewWithViews:views];
    r.spacing = 8;
    return r;
}

NSStackView *controlRows(NSArray<NSView *> *views, CGFloat spacing) {
    NSStackView *c = [NSStackView stackViewWithViews:views];
    c.orientation = NSUserInterfaceLayoutOrientationVertical;
    c.alignment = NSLayoutAttributeLeading;
    c.spacing = spacing;
    return c;
}

void iconOnly(NSButton *b, NSString *symbol) {
    b.image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
    if (b.image) b.imagePosition = NSImageOnly;
}

}  // namespace map
