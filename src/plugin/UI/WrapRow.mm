// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The wrapping row: see WrapRow.h. Its parts: the three ways a row places its views, the views added (a buttonRow's, by
// constraints), and the flow that lays them out in lines.
#import "UI/WrapRow.h"
#import "UI/Theme.h"

#include <algorithm>
#include <cmath>
#include <vector>

// How a row places its views, by the way it was made (WrapRow.h); each rounds its views' places in its own way.
typedef NS_ENUM(NSInteger, ADIFWrapPlacing) {
    ADIFWrapOwnWidths,  // initWithFrame: frames at the views' own sizes, each centred on its line to the nearest point
    ADIFWrapFitted,     // rowWithViews: frames no wider than the row, each centred with an odd half point below it
    ADIFWrapPinned,     // buttonRow: constraints at whole points, no wider than the row; the row's height a constraint
};

@implementation ADIFWrapRow {
    ADIFWrapPlacing _placing;
    CGFloat _height;                        // its lines' height: its intrinsic height (not buttonRow's)
    NSLayoutConstraint *_heightConstraint;  // buttonRow's height
    NSMutableArray<NSArray *> *_entries;    // buttonRow's: view, its leading and top constraints, and whether it is a trailing one
    std::vector<NSRect> _ruleRects;
}

- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _placing = ADIFWrapOwnWidths;
    _spacing = 8;
    _lineSpacing = 6;
    return self;
}

+ (instancetype)rowWithViews:(NSArray<NSView *> *)views {
    ADIFWrapRow *r = [[ADIFWrapRow alloc] initWithFrame:NSZeroRect];
    r->_placing = ADIFWrapFitted;
    r.spacing = 8;
    for (NSView *v in views) {
        v.translatesAutoresizingMaskIntoConstraints = YES;
        [r addSubview:v];
    }
    r->_height = [r flow:10000 apply:NO];
    return r;
}

+ (instancetype)buttonRow {
    ADIFWrapRow *r = [[ADIFWrapRow alloc] initWithFrame:NSZeroRect];
    r->_placing = ADIFWrapPinned;
    r->_entries = [NSMutableArray array];
    r.spacing = theme::kSpacing;
    r.translatesAutoresizingMaskIntoConstraints = NO;
    r->_heightConstraint = [r.heightAnchor constraintEqualToConstant:24];
    r->_heightConstraint.active = YES;
    return r;
}

- (void)dealloc {
    for (NSArray *e in _entries) [e[0] removeObserver:self forKeyPath:@"hidden"];
}

- (BOOL)isFlipped {
    return YES;
}

- (NSArray<NSView *> *)items {
    NSMutableArray *views = [NSMutableArray array];
    for (NSArray *e in _entries) [views addObject:e[0]];
    return views;
}

// Views stay inside the row's width: one too wide to fit is squeezed, not pushed out of sight.
- (void)add:(NSView *)view trailing:(BOOL)trailing {
    view.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:view];
    NSLayoutConstraint *x = [view.leadingAnchor constraintEqualToAnchor:self.leadingAnchor];
    NSLayoutConstraint *y = [view.topAnchor constraintEqualToAnchor:self.topAnchor];
    NSLayoutConstraint *fit = [view.widthAnchor constraintLessThanOrEqualToAnchor:self.widthAnchor];
    [NSLayoutConstraint activateConstraints:@[ x, y, fit ]];
    [_entries addObject:@[ view, x, y, @(trailing) ]];
    [view addObserver:self forKeyPath:@"hidden" options:0 context:nil];
    self.needsLayout = YES;
}
- (void)addLeading:(NSView *)view { [self add:view trailing:NO]; }
- (void)addTrailing:(NSView *)view { [self add:view trailing:YES]; }

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    self.needsLayout = YES;
}

// Lays the views that show out in lines no wider than width and returns their height; with apply, puts them there. A line's views
// run from its left, but the trailing ones and the pinned one go to its right end. The trailing ones are on the line of the
// leading ones when they all fit on one, otherwise on lines of their own; the line ends after the pinned one.
- (CGFloat)flow:(CGFloat)width apply:(BOOL)apply {
    struct Item {
        NSView *view;
        NSArray *entry;  // buttonRow's: the view's constraints
        NSSize size;
        bool right = false, breakBefore = false, breakAfter = false;
    };
    const CGFloat gap = _spacing;
    const bool squeeze = _placing != ADIFWrapOwnWidths;
    auto sizeOf = [&](NSView *v) {
        NSSize f = v.fittingSize;
        return squeeze ? NSMakeSize(std::min(f.width, width), f.height) : f;
    };
    std::vector<Item> items;
    if (_placing == ADIFWrapPinned) {
        for (int trailing = 0; trailing < 2; ++trailing)
            for (NSArray *e in _entries) {
                NSView *v = e[0];
                if (v.hidden || [e[3] boolValue] != (trailing == 1)) continue;
                Item i{v, e, sizeOf(v)};
                i.right = trailing == 1;
                items.push_back(i);
            }
        CGFloat total = 0;
        for (const Item &i : items) total += i.size.width + gap;
        bool oneLine = !items.empty() && total - gap <= width;
        for (Item &i : items)
            if (i.right) {
                i.breakBefore = !oneLine;
                break;
            }
    } else {
        for (NSView *v in self.subviews) {
            if (v.hidden) continue;
            Item i{v, nil, sizeOf(v)};
            i.right = i.breakAfter = v == _pinnedRight;
            items.push_back(i);
        }
    }
    auto put = [&](const Item &i, CGFloat x, CGFloat y, CGFloat h) {
        switch (_placing) {
            case ADIFWrapPinned:
                ((NSLayoutConstraint *)i.entry[1]).constant = std::round(x);
                ((NSLayoutConstraint *)i.entry[2]).constant = std::round(y + (h - i.size.height) / 2);
                break;
            case ADIFWrapFitted:
                i.view.frame = NSMakeRect(x, y + std::floor((h - i.size.height) / 2), i.size.width, i.size.height);
                break;
            case ADIFWrapOwnWidths:
                i.view.frame = NSMakeRect(x, std::round(y + (h - i.size.height) / 2), i.size.width, i.size.height);
                break;
        }
    };
    std::vector<NSRect> rules;
    CGFloat y = 0;
    for (size_t i = 0; i < items.size();) {
        size_t j = i;  // the line: items i to j - 1, as many as fit (one at least)
        CGFloat x = 0, h = 0;
        while (j < items.size()) {
            const Item &it = items[j];
            if (j > i && (it.breakBefore || items[j - 1].breakAfter || x + it.size.width > width)) break;
            x += it.size.width + gap;
            h = std::max(h, it.size.height);
            ++j;
        }
        if (apply) {
            CGFloat at = 0;
            for (size_t k = i; k < j; ++k) {
                if (items[k].right && (k == i || !items[k - 1].right)) {  // the right ones: at the line's right end
                    CGFloat w = 0;
                    for (size_t m = k; m < j; ++m) w += (m > k ? gap : 0) + items[m].size.width;
                    at = std::max(at, width - w);
                }
                if (at > 0) rules.push_back(NSMakeRect(std::round(at - gap / 2), y, 1, h));  // its rule moves with it
                put(items[k], at, y, h);
                at += items[k].size.width + gap;
            }
        }
        y += h + _lineSpacing;
        i = j;
    }
    if (apply && _rules) {
        _ruleRects = rules;
        self.needsDisplay = YES;
    }
    return items.empty() ? 0 : y - _lineSpacing;
}

- (NSSize)intrinsicContentSize {
    if (_placing == ADIFWrapPinned) return [super intrinsicContentSize];  // its height is a constraint
    return NSMakeSize(NSViewNoIntrinsicMetric, _height);
}

- (void)layout {
    if (_placing == ADIFWrapPinned) {  // the constraints first, for Auto Layout to place the views by
        CGFloat width = NSWidth(self.bounds);
        if (width >= 1) {
            CGFloat h = [self flow:width apply:YES];
            if (std::fabs(h - _heightConstraint.constant) > 0.5) _heightConstraint.constant = h;
        }
        [super layout];
        return;
    }
    [super layout];
    CGFloat h = [self flow:NSWidth(self.bounds) apply:YES];
    if (_placing == ADIFWrapFitted ? h != _height : std::fabs(h - _height) > 0.5) {
        _height = h;
        [self invalidateIntrinsicContentSize];
    }
}

- (void)drawRect:(NSRect)dirty {
    if (!_rules) return;
    [[theme::separator() colorWithAlphaComponent:0.9] setFill];
    for (const NSRect &r : _ruleRects) NSRectFill(r);
}

@end
