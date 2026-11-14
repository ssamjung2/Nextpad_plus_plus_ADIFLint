// The Map's control groups (ADIFFlowView): laid out in lines that wrap.
#import "Panels/Map/MapInternal.h"

#include <algorithm>
#include <cmath>

@implementation ADIFFlowView {
    CGFloat _height;
    std::vector<NSRect> _rules;
}
- (BOOL)isFlipped {
    return YES;
}
- (NSSize)intrinsicContentSize {
    return NSMakeSize(NSViewNoIntrinsicMetric, _height);
}
- (void)layout {
    [super layout];
    CGFloat width = self.bounds.size.width, x = 0, y = 0, lineHeight = 0;
    std::vector<NSRect> rules;
    std::vector<CGFloat> lineStarts;  // the x of each line's vertical rules, to size them when the line ends
    std::vector<NSView *> lineViews;
    auto endLine = [&]() {
        for (CGFloat rx : lineStarts) rules.push_back(NSMakeRect(rx, y, 1, lineHeight));
        if (_centred)
            for (NSView *lv : lineViews) [lv setFrameOrigin:NSMakePoint(lv.frame.origin.x, std::round(y + (lineHeight - lv.frame.size.height) / 2))];
        lineStarts.clear();
        lineViews.clear();
    };
    NSView *last = self.subviews.lastObject;
    bool breakNext = false;  // after the pinned group: a new line
    for (NSView *v in self.subviews) {
        if (v.hidden) continue;
        NSSize size = v.fittingSize;
        if (x > 0 && (breakNext || x + size.width > width)) {
            endLine();
            y += lineHeight + _gap;  // no rule across: the lines' own gap parts them
            x = 0, lineHeight = 0;
        }
        breakNext = v == _pinnedRight;
        if (((_trailingLast && v == last) || v == _pinnedRight) && x > 0) x = std::max(x, width - size.width);  // pushed to the right, its rule with it
        if (v == _pinnedRight && x == 0 && size.width < width) x = width - size.width;  // alone on its line: at its right end
        if (x > 0) lineStarts.push_back(std::round(x - _gap / 2));
        v.frame = NSMakeRect(x, y, size.width, size.height);
        lineViews.push_back(v);
        x += size.width + _gap;
        lineHeight = std::max(lineHeight, size.height);
    }
    endLine();
    CGFloat height = y + lineHeight;
    _rules = rules;
    self.needsDisplay = YES;
    if (std::fabs(height - _height) > 0.5) {
        _height = height;
        [self invalidateIntrinsicContentSize];
    }
}
- (void)drawRect:(NSRect)dirty {
    if (_plain) return;
    [[NSColor.separatorColor colorWithAlphaComponent:0.9] setFill];
    for (const NSRect &r : _rules) NSRectFill(r);
}
@end
