// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Pills: see Pills.h. Its parts: the glyphs, the status pill, the capability pill (drawn whole, with its accessibility), the info
// button (its details in a popover kept open while the pointer is on it or after a click), and the status line.
#import "UI/Pills.h"
#import "UI/Presenting.h"
#import "UI/Theme.h"
#import "Foundation/L10n.h"

#include <algorithm>
#include <cmath>

#pragma mark - The glyphs

namespace ui {

NSImage *settingsGlyph(NSString *symbol, NSColor *colour, CGFloat pointSize) {
    NSImage *glyph = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
    if (!glyph) return [NSImage new];
    glyph = [glyph imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:pointSize weight:NSFontWeightRegular]];
    return [NSImage imageWithSize:glyph.size
                          flipped:NO
                   drawingHandler:^BOOL(NSRect rect) {
                       [glyph drawInRect:rect];
                       [colour set];
                       NSRectFillUsingOperation(rect, NSCompositingOperationSourceAtop);  // the symbol's shape, in colour
                       return YES;
                   }];
}

NSString *stateSymbol(ADIFCapabilityState state) {
    switch (state) {
        case ADIFCapabilityActive: return @"checkmark.circle.fill";
        case ADIFCapabilityNeeds: return @"exclamationmark.triangle.fill";
        case ADIFCapabilityOff: return @"minus.circle";
        case ADIFCapabilityReady: return @"circle";
    }
    return @"circle";
}

}  // namespace ui

using ui::settingsGlyph;

#pragma mark - The status pill

@implementation ADIFStatusPill
+ (instancetype)pill {
    ADIFStatusPill *pill = [[ADIFStatusPill alloc] initWithFrame:NSZeroRect];
    pill.stringValue = @"";
    pill.editable = NO;
    pill.selectable = NO;
    pill.bezeled = NO;
    pill.drawsBackground = NO;
    pill.usesSingleLineMode = YES;
    pill.lineBreakMode = NSLineBreakByTruncatingTail;
    pill.alignment = NSTextAlignmentCenter;
    pill.font = theme::small();
    // Its width is its text's and its ends; the heading beside it gives way, never the capsule.
    [pill setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    [pill setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    pill.positive = NO;
    return pill;
}
- (void)setPositive:(BOOL)positive {
    _positive = positive;
    [self refreshTint];
}
- (void)setFailed:(BOOL)failed {
    _failed = failed;
    [self refreshTint];
}
- (void)setBusy:(BOOL)busy {
    _busy = busy;
    [self refreshTint];
}
- (NSColor *)statusTint {
    return self.failed ? theme::error() : self.busy ? theme::accent() : self.positive ? theme::fine() : theme::faint();
}
- (void)refreshTint {
    self.textColor = self.statusTint;
    [self setNeedsDisplay:YES];
}
- (NSSize)intrinsicContentSize {
    NSSize size = [super intrinsicContentSize];
    size.width += 16;  // the capsule's rounded ends
    size.height += 2;
    return size;
}
// The capsule fills its frame and draws its text inset itself, so its frame is its place in a layout: a text field's own 2-point
// insets would put the capsule's ends past the place it was given (clipped at a row's trailing edge).
- (NSEdgeInsets)alignmentRectInsets {
    return NSEdgeInsetsZero;
}
- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    [self setNeedsDisplay:YES];
}
- (void)drawRect:(NSRect)dirtyRect {
    NSColor *tint = self.statusTint;
    NSRect capsule = NSInsetRect(self.bounds, 0.5, 0.5);
    CGFloat radius = NSHeight(capsule) / 2;
    [[tint colorWithAlphaComponent:0.16] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:capsule xRadius:radius yRadius:radius] fill];
    [self.cell drawInteriorWithFrame:NSInsetRect(self.bounds, 8, 0) inView:self];  // the text, inside the capsule's rounded ends
}
@end

#pragma mark - The capability pill

@implementation ADIFCapabilityPill
+ (instancetype)pillWithTitle:(NSString *)title symbol:(NSString *)symbol {
    ADIFCapabilityPill *pill = [[ADIFCapabilityPill alloc] initWithFrame:NSZeroRect];
    pill.title = title;
    pill.symbol = symbol;
    [pill setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    [pill setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    return pill;
}
- (void)changed {
    [self invalidateIntrinsicContentSize];
    [self.superview setNeedsLayout:YES];
    [self setNeedsDisplay:YES];
}
- (void)setTitle:(NSString *)title {
    if ([title isEqualToString:_title]) return;
    _title = [title copy];
    [self changed];
}
- (void)setState:(ADIFCapabilityState)state {
    if (state == _state) return;
    _state = state;
    [self changed];
}
- (NSColor *)tint {
    switch (self.state) {
        case ADIFCapabilityActive: return theme::fine();
        case ADIFCapabilityNeeds: return theme::warning();
        case ADIFCapabilityOff: return theme::fainter();
        case ADIFCapabilityReady: return NSColor.secondaryLabelColor;
    }
    return NSColor.secondaryLabelColor;
}
- (NSDictionary *)textAttributes {
    return @{NSFontAttributeName : theme::small(), NSForegroundColorAttributeName : self.tint};
}
- (NSImage *)stateGlyph {
    return settingsGlyph(ui::stateSymbol(self.state), self.tint, 9);
}
// Its parts, from the leading end: 7 to its symbol, 12 for it, 4, the title, 4, 11 for its state's symbol, 7 to the trailing end.
- (NSSize)intrinsicContentSize {
    NSSize text = [self.title ?: @"" sizeWithAttributes:self.textAttributes];
    return NSMakeSize(std::ceil(7 + 12 + 4 + text.width + 4 + 11 + 7), 18);
}
- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    [self setNeedsDisplay:YES];
}
- (void)drawRect:(NSRect)dirtyRect {
    NSColor *tint = self.tint;
    NSRect capsule = NSInsetRect(self.bounds, 0.5, 0.5);
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:capsule xRadius:NSHeight(capsule) / 2 yRadius:NSHeight(capsule) / 2];
    [[tint colorWithAlphaComponent:self.state == ADIFCapabilityOff ? 0.05 : 0.15] setFill];
    [path fill];
    if (self.state == ADIFCapabilityOff) {
        [[tint colorWithAlphaComponent:0.5] setStroke];
        [path stroke];
    }
    NSImage *glyph = settingsGlyph(self.symbol ?: @"circle", tint, 11);
    NSSize g = glyph.size;
    CGFloat scale = g.height > 12 ? 12 / g.height : 1;
    [glyph drawInRect:NSMakeRect(7, std::round(NSMidY(self.bounds) - g.height * scale / 2), g.width * scale, g.height * scale)];
    NSDictionary *attrs = self.textAttributes;
    NSSize text = [self.title ?: @"" sizeWithAttributes:attrs];
    [self.title drawAtPoint:NSMakePoint(7 + 12 + 4, std::round(NSMidY(self.bounds) - text.height / 2)) withAttributes:attrs];
    NSImage *state = self.stateGlyph;  // fitted into its 11 points, centred
    NSSize s = state.size;
    CGFloat fit = std::min<CGFloat>(1, 11 / std::max<CGFloat>(1, std::max(s.width, s.height)));
    NSRect slot = NSMakeRect(NSWidth(self.bounds) - 7 - 11, std::round(NSMidY(self.bounds) - 5.5), 11, 11);
    [state drawInRect:NSMakeRect(NSMidX(slot) - s.width * fit / 2, NSMidY(slot) - s.height * fit / 2, s.width * fit, s.height * fit)];
}
- (BOOL)isAccessibilityElement {
    return YES;
}
- (NSAccessibilityRole)accessibilityRole {
    return NSAccessibilityStaticTextRole;
}
- (NSString *)accessibilityLabel {
    return self.title;
}
- (id)accessibilityValue {
    switch (self.state) {
        case ADIFCapabilityActive: return T(@"in use");
        case ADIFCapabilityNeeds: return T(@"needs attention");
        case ADIFCapabilityOff: return T(@"off");
        case ADIFCapabilityReady: return T(@"ready");
    }
    return nil;
}
- (NSString *)accessibilityHelp {
    return self.toolTip;
}
@end

#pragma mark - The info button

@implementation ADIFInfoButton {
    NSPopover *_popover;
    NSTrackingArea *_tracking, *_detailsTracking;  // its own, on the button and on the details shown
    BOOL _hovered, _overDetails, _pinned;
}
+ (instancetype)infoWithDetails:(NSString *)details {
    ADIFInfoButton *button = [ADIFInfoButton buttonWithImage:settingsGlyph(@"info.circle", theme::faint(), 14) target:nil action:@selector(clicked:)];
    button.target = button;
    button.bordered = NO;
    button.imagePosition = NSImageOnly;
    button.details = T(details);
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [button.widthAnchor constraintEqualToConstant:18].active = YES;
    [button.heightAnchor constraintEqualToConstant:18].active = YES;
    [button setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    return button;
}
- (NSString *)accessibilityLabel {
    NSString *name = self.aboutLabel.stringValue.length ? self.aboutLabel.stringValue : self.about;
    return name.length ? TF(@"More information about {setting}", @{@"setting" : name}) : T(@"More information");
}
- (NSString *)accessibilityHelp {
    return self.details;
}
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_tracking) [self removeTrackingArea:_tracking];  // its own only: another's stays
    _tracking = [[NSTrackingArea alloc] initWithRect:NSZeroRect
                                             options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect
                                               owner:self
                                            userInfo:nil];
    [self addTrackingArea:_tracking];
}
- (void)mouseEntered:(NSEvent *)event {
    if (event.trackingArea == _detailsTracking) {
        _overDetails = YES;
        return;
    }
    _hovered = YES;
    [self showDetails];
}
- (void)mouseExited:(NSEvent *)event {
    if (event.trackingArea == _detailsTracking) _overDetails = NO;
    else _hovered = NO;
    // A short wait lets the pointer reach the details without them closing under it; on them, they stay open.
    __weak ADIFInfoButton *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        ADIFInfoButton *s = weakSelf;
        if (s && !s->_hovered && !s->_overDetails && !s->_pinned) [s->_popover close];
    });
}
- (void)clicked:(id)sender {
    _pinned = !_pinned;
    if (_pinned) [self showDetails];
    else [_popover close];
}
- (void)showDetails {
    if (_popover.shown) return;
    // Made anew each time (its view is new, which Night Mode tints) by ui::popover, which hosts it: a click elsewhere leaves it open;
    // hovering off it and the button, or clicking, closes it.
    NSView *details = [self detailsView];
    _detailsTracking = [[NSTrackingArea alloc] initWithRect:NSZeroRect
                                                    options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect
                                                      owner:self
                                                   userInfo:nil];
    [details addTrackingArea:_detailsTracking];
    _overDetails = NO;
    _popover = ui::popover(NSPopoverBehaviorApplicationDefined, details);
    _popover.delegate = self;
    [_popover showRelativeToRect:self.bounds ofView:self preferredEdge:NSRectEdgeMaxY];
}
- (void)popoverDidClose:(NSNotification *)notification {
    _pinned = NO;
    _overDetails = NO;
}
- (NSView *)detailsView {
    NSTextField *text = [NSTextField wrappingLabelWithString:self.details];
    text.font = theme::small();
    text.translatesAutoresizingMaskIntoConstraints = NO;
    [text.widthAnchor constraintEqualToConstant:300].active = YES;
    NSView *view = [[NSView alloc] initWithFrame:NSZeroRect];
    [view addSubview:text];
    [NSLayoutConstraint activateConstraints:@[
        [text.topAnchor constraintEqualToAnchor:view.topAnchor constant:12],
        [text.bottomAnchor constraintEqualToAnchor:view.bottomAnchor constant:-12],
        [text.leadingAnchor constraintEqualToAnchor:view.leadingAnchor constant:14],
        [text.trailingAnchor constraintEqualToAnchor:view.trailingAnchor constant:-14],
    ]];
    [view setFrameSize:[view fittingSize]];
    return view;
}
@end

#pragma mark - The status line

@implementation ADIFStatusLine
- (void)setStringValue:(NSString *)value {
    [super setStringValue:value ?: @""];
    self.hidden = self.stringValue.length == 0;
}
@end
