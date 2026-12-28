// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Blocks drawn over one another on a page: see Blocks.h.
#import "UI/Blocks.h"

#import "Foundation/Strings.h"
#import "UI/Charts.h"
#import "UI/Theme.h"

#include <algorithm>
#include <cmath>

namespace blocks {

namespace {

NSDictionary *attributes(NSFont *font, NSColor *colour, NSLineBreakMode mode) {
    NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
    style.lineBreakMode = mode;
    return @{NSFontAttributeName : font, NSForegroundColorAttributeName : colour, NSParagraphStyleAttributeName : style};
}

// `shape` filled where it is within `clip`.
void filled(NSRect clip, NSBezierPath *shape, NSColor *colour) {
    [NSGraphicsContext saveGraphicsState];
    NSRectClip(clip);
    [colour setFill];
    [shape fill];
    [NSGraphicsContext restoreGraphicsState];
}

}  // namespace

CGFloat widthOf(const std::string &str, NSFont *font) {
    return std::ceil([(ADIFString(str) ?: @"") sizeWithAttributes:@{NSFontAttributeName : font}].width);
}

CGFloat Pen::text(const std::string &str, CGFloat x, CGFloat y, NSFont *font, NSColor *colour, int align, CGFloat most) const {
    NSDictionary *attrs = attributes(font, colour, NSLineBreakByTruncatingTail);
    NSString *t = ADIFString(str) ?: @"";
    const NSSize size = [t sizeWithAttributes:attrs];
    const CGFloat w = std::min<CGFloat>(std::ceil(size.width), std::max<CGFloat>(most, 0));
    if (draw) [t drawInRect:NSMakeRect(align > 0 ? x - w : x, y, w, std::ceil(size.height)) withAttributes:attrs];
    return w;
}

CGFloat Pen::wrapped(const std::string &str, CGFloat x, CGFloat y, NSFont *font, NSColor *colour, CGFloat wide) const {
    NSDictionary *attrs = attributes(font, colour, NSLineBreakByWordWrapping);
    NSString *t = ADIFString(str) ?: @"";
    const NSStringDrawingOptions how = NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading;
    const CGFloat h = std::ceil([t boundingRectWithSize:NSMakeSize(wide, 10000) options:how attributes:attrs].size.height);
    if (draw) [t drawWithRect:NSMakeRect(x, y, wide, h) options:how attributes:attrs];
    return h;
}

void Pen::hairline(CGFloat y) const {
    if (!draw) return;
    [theme::separator() setFill];
    NSRectFillUsingOperation(NSMakeRect(0, y, width, 1), NSCompositingOperationSourceOver);
}

void Pen::bar(CGFloat x, CGFloat y, CGFloat wide, CGFloat high, NSColor *colour) const {
    if (!draw || wide <= 0) return;
    const CGFloat r = std::min<CGFloat>(4, wide / 2);
    filled(NSMakeRect(x, y, wide, high), [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x - r, y, wide + r, high) xRadius:r yRadius:r], colour);
}

void Pen::column(CGFloat x, CGFloat base, CGFloat wide, CGFloat high, NSColor *colour) const {
    if (!draw || high <= 0) return;
    const CGFloat r = std::min<CGFloat>({4, wide / 2, high});
    filled(NSMakeRect(x, base - high, wide, high),
           [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x, base - high, wide, high + r) xRadius:r yRadius:r], colour);
}

}  // namespace blocks

// A mark, for VoiceOver.
@interface ADIFBlockElement : NSAccessibilityElement
@property(nonatomic, weak) NSView *block;
@property(nonatomic) NSRect rect;
@property(nonatomic, copy) void (^press)(void);
@end
@implementation ADIFBlockElement
- (NSRect)accessibilityFrame {
    NSView *v = self.block;
    return v.window ? [v.window convertRectToScreen:[v convertRect:self.rect toView:nil]] : NSZeroRect;
}
- (BOOL)accessibilityPerformPress {
    if (!self.press) return NO;
    self.press();
    return YES;
}
@end

@implementation ADIFBlock {
    std::vector<blocks::Mark> _marks;
    NSArray *_elements;
}

- (CGFloat)paint:(const blocks::Pen &)pen {
    return 0;
}
- (void)does:(const blocks::Mark &)mark {
}
- (NSMenu *)menuAt:(const blocks::Mark *)at {
    return nil;
}
- (NSString *)title {
    return @"";
}

- (void)mark:(const blocks::Mark &)mark {
    _marks.push_back(mark);
}
- (const blocks::Mark *)markAt:(NSPoint)point {
    for (const blocks::Mark &m : _marks)
        if (NSPointInRect(point, m.rect)) return &m;
    return nullptr;
}

- (CGFloat)pass:(BOOL)draw width:(CGFloat)width {
    _marks.clear();
    blocks::Pen pen;
    pen.draw = draw, pen.width = width, pen.dark = charts::isDark(self);
    return [self paint:pen];
}

- (BOOL)isFlipped {
    return YES;
}
// Its tooltips are the view's own, each given by number: AppKit doesn't keep the owner of one (as Charts.mm's).
- (void)setFrame:(NSRect)frame {
    [super setFrame:frame];
    [self pass:NO width:NSWidth(frame)];
    [self removeAllToolTips];
    for (size_t i = 0; i < _marks.size(); ++i) [self addToolTipRect:_marks[i].rect owner:self userData:(void *)(intptr_t)i];
    _elements = nil;
    self.needsDisplay = YES;
}
- (NSString *)view:(NSView *)view stringForToolTip:(NSToolTipTag)tag point:(NSPoint)point userData:(void *)data {
    const size_t i = (size_t)(intptr_t)data;
    return i < _marks.size() ? ADIFString(_marks[i].said) : @"";
}
- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    self.needsDisplay = YES;
}
- (void)drawRect:(NSRect)dirty {
    [self pass:YES width:NSWidth(self.bounds)];
}

- (void)mouseDown:(NSEvent *)event {  // a click is done as the button comes up
}
- (void)mouseUp:(NSEvent *)event {
    const blocks::Mark *m = [self markAt:[self convertPoint:event.locationInWindow fromView:nil]];
    if (!m || !m->does) return;
    const blocks::Mark mark = *m;  // a copy: what it does may make the blocks again
    [self does:mark];
}
- (void)resetCursorRects {
    for (const blocks::Mark &m : _marks)
        if (m.does) [self addCursorRect:m.rect cursor:NSCursor.pointingHandCursor];
}
- (NSMenu *)menuForEvent:(NSEvent *)event {
    return [self menuAt:[self markAt:[self convertPoint:event.locationInWindow fromView:nil]]];
}

- (BOOL)isAccessibilityElement {
    return YES;
}
- (NSAccessibilityRole)accessibilityRole {
    return NSAccessibilityGroupRole;
}
- (NSString *)accessibilityLabel {
    return self.title;
}
- (NSArray *)accessibilityChildren {
    if (_elements) return _elements;
    NSMutableArray *all = [NSMutableArray array];
    for (const blocks::Mark &m : _marks) {
        ADIFBlockElement *e = [[ADIFBlockElement alloc] init];
        e.accessibilityParent = self;
        e.accessibilityRole = m.does ? NSAccessibilityButtonRole : NSAccessibilityStaticTextRole;
        e.accessibilityLabel = ADIFString(m.said);
        e.accessibilitySelected = m.selected;
        e.block = self;
        e.rect = m.rect;
        const blocks::Mark mark = m;
        __weak ADIFBlock *weak = self;
        if (m.does) e.press = ^{ [weak does:mark]; };
        [all addObject:e];
    }
    return _elements = all;
}
- (BOOL)accessibilityPerformShowMenu {
    NSMenu *menu = [self menuAt:nullptr];
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, 18) inView:self];
    return menu != nil;
}

@end

@implementation ADIFBlocksPage {
    NSArray<ADIFBlock *> *_blocks;
    NSTextField *_help;
    CGFloat _height, _width;
}
- (BOOL)isFlipped {
    return YES;
}
- (NSSize)intrinsicContentSize {
    return NSMakeSize(NSViewNoIntrinsicMetric, _height);
}
- (void)setHint:(NSString *)hint {
    _hint = [hint copy];
    if (!_help) {
        _help = [NSTextField wrappingLabelWithString:@""];
        _help.font = theme::footnote();
        _help.textColor = theme::faint();
        _help.selectable = NO;
        _help.identifier = @"blocks.hint";
        [self addSubview:_help];
    }
    _help.stringValue = hint;
}
- (void)setBlocks:(NSArray<ADIFBlock *> *)blocks {
    for (NSView *v in _blocks) [v removeFromSuperview];
    _blocks = [blocks copy];
    for (NSView *v in _blocks) [self addSubview:v];
    [self arrange];
}
- (void)arrange {
    _width = NSWidth(self.bounds);
    const CGFloat margin = theme::kMargin, w = std::max<CGFloat>(120, _width - 2 * margin);
    CGFloat y = 2;
    for (ADIFBlock *b in _blocks) {
        const CGFloat h = std::ceil([b pass:NO width:w]);
        b.frame = NSMakeRect(margin, y, w, h);
        y += h + 14;
    }
    if (_help) {
        const CGFloat h = std::ceil([_help.cell cellSizeForBounds:NSMakeRect(0, 0, w, 1000)].height);
        _help.frame = NSMakeRect(margin, y, w, h);
        y += h;
    }
    if (std::fabs(y - _height) > 0.5) _height = y, [self invalidateIntrinsicContentSize];
}
- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    if (_blocks && size.width != _width) [self arrange];
}
- (NSMenu *)menuForEvent:(NSEvent *)event {
    return self.pageMenu ? self.pageMenu() : nil;
}
@end
