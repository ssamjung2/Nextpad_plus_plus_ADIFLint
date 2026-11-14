// Settings' cards, pills, info button and status line: see SettingsCards.h.
#import "Settings/SettingsInternal.h"

#import "Theme.h"
#import "L10n.h"

using namespace settingsinternal;

@implementation ADIFSettingsCard
- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    [self setNeedsDisplay:YES];
}
- (void)drawRect:(NSRect)dirtyRect {
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0.5, 0.5) xRadius:10 yRadius:10];
    [[NSColor.labelColor colorWithAlphaComponent:0.045] setFill];
    [path fill];
    [NSColor.separatorColor setStroke];
    [path stroke];
}
@end

namespace settingsinternal {

// Changes animated as AppKit animates a layout, or made at once when the user asked for less motion or
// the window isn't on screen (a test, a snapshot), so their end is never left waiting.
void animate(NSView *view, NSTimeInterval duration, void (^changes)(void), void (^done)(void)) {
    if (NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion || !view.window.visible) {
        changes();
        if (done) done();
        return;
    }
    [NSAnimationContext
        runAnimationGroup:^(NSAnimationContext *context) {
            context.duration = duration;
            context.allowsImplicitAnimation = YES;
            changes();
        }
        completionHandler:done];
}

}  // namespace settingsinternal

@implementation ADIFChoiceCard {
    BOOL _hover, _pressed;
    NSTrackingArea *_tracking;
}
- (BOOL)acceptsFirstResponder {
    return YES;
}
- (BOOL)canBecomeKeyView {
    return YES;
}
- (BOOL)becomeFirstResponder {
    [self setNeedsDisplay:YES];
    return YES;
}
- (BOOL)resignFirstResponder {
    [self setNeedsDisplay:YES];
    return YES;
}
// Its labels and icon are its own: a click anywhere on it is the card's.
- (NSView *)hitTest:(NSPoint)point {
    return [super hitTest:point] ? self : nil;
}
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_tracking) [self removeTrackingArea:_tracking];
    _tracking = [[NSTrackingArea alloc] initWithRect:NSZeroRect
                                             options:NSTrackingMouseEnteredAndExited | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect
                                               owner:self
                                            userInfo:nil];
    [self addTrackingArea:_tracking];
}
- (void)mouseEntered:(NSEvent *)event {
    _hover = YES;
    [self setNeedsDisplay:YES];
}
- (void)mouseExited:(NSEvent *)event {
    _hover = NO;
    [self setNeedsDisplay:YES];
}
- (void)mouseDown:(NSEvent *)event {
    _pressed = YES;
    [self setNeedsDisplay:YES];
}
- (void)mouseUp:(NSEvent *)event {
    _pressed = NO;
    [self setNeedsDisplay:YES];
    if (NSPointInRect([self convertPoint:event.locationInWindow fromView:nil], self.bounds)) [self performClick:self];
}
- (void)keyDown:(NSEvent *)event {
    if ([event.charactersIgnoringModifiers isEqualToString:@" "] || [event.charactersIgnoringModifiers isEqualToString:@"\r"]) [self performClick:self];
    else [super keyDown:event];
}
- (void)performClick:(id)sender {
    if (self.onPress) self.onPress();
}
- (BOOL)isAccessibilityElement {
    return YES;
}
- (NSAccessibilityRole)accessibilityRole {
    return NSAccessibilityButtonRole;
}
- (BOOL)accessibilityPerformPress {
    [self performClick:self];
    return YES;
}
- (NSRect)focusRingMaskBounds {
    return self.bounds;
}
- (void)drawFocusRingMask {
    [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0.5, 0.5) xRadius:10 yRadius:10] fill];
}
- (void)drawRect:(NSRect)dirtyRect {
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0.5, 0.5) xRadius:10 yRadius:10];
    [[NSColor.labelColor colorWithAlphaComponent:_pressed ? 0.12 : _hover ? 0.08 : 0.045] setFill];
    [path fill];
    [(_hover ? [NSColor.controlAccentColor colorWithAlphaComponent:0.6] : NSColor.separatorColor) setStroke];
    [path stroke];
}
@end

@implementation ADIFDragGhost {
    NSImage *_image;
}
- (instancetype)initWithFrame:(NSRect)frame image:(NSImage *)image {
    if (!(self = [super initWithFrame:frame])) return nil;
    _image = image;
    self.wantsLayer = YES;
    NSShadow *shadow = [[NSShadow alloc] init];
    shadow.shadowBlurRadius = 16;
    shadow.shadowOffset = NSMakeSize(0, -6);
    shadow.shadowColor = [NSColor colorWithWhite:0 alpha:0.35];
    self.shadow = shadow;
    self.identifier = @"settings.accounts.dragging";
    return self;
}
- (NSView *)hitTest:(NSPoint)point {
    return nil;  // the pointer's events stay with the card being dragged
}
- (void)drawRect:(NSRect)dirtyRect {
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0.5, 0.5) xRadius:10 yRadius:10];
    [NSColor.windowBackgroundColor setFill];
    [path fill];
    [NSGraphicsContext saveGraphicsState];
    [path addClip];
    [_image drawInRect:self.bounds];
    [NSGraphicsContext restoreGraphicsState];
    [[NSColor.controlAccentColor colorWithAlphaComponent:0.8] setStroke];
    path.lineWidth = 1.5;
    [path stroke];
}
@end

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
- (NSColor *)statusTint {
    return self.failed ? theme::error() : self.positive ? theme::fine() : theme::faint();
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
    return @{NSFontAttributeName : [NSFont systemFontOfSize:11 weight:NSFontWeightMedium], NSForegroundColorAttributeName : self.tint};
}
- (NSSize)intrinsicContentSize {
    NSSize text = [self.title ?: @"" sizeWithAttributes:self.textAttributes];
    return NSMakeSize(std::ceil(7 + 12 + 4 + text.width + 8), 18);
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

@implementation ADIFInfoButton {
    NSPopover *_popover;
    BOOL _hovered, _pinned;
}
+ (instancetype)infoWithDetails:(NSString *)details {
    ADIFInfoButton *button = [ADIFInfoButton buttonWithImage:settingsGlyph(@"info.circle", theme::faint(), 14) target:nil action:@selector(clicked:)];
    button.target = button;
    button.bordered = NO;
    button.imagePosition = NSImageOnly;
    button.details = T(details);
    button.accessibilityLabel = T(@"More information");
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [button.widthAnchor constraintEqualToConstant:18].active = YES;
    [button.heightAnchor constraintEqualToConstant:18].active = YES;
    [button setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    return button;
}
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    for (NSTrackingArea *area in self.trackingAreas) [self removeTrackingArea:area];
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
                                                        options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect
                                                          owner:self
                                                       userInfo:nil]];
}
- (void)mouseEntered:(NSEvent *)event {
    _hovered = YES;
    [self showDetails];
}
- (void)mouseExited:(NSEvent *)event {
    _hovered = NO;
    // A short wait lets the pointer reach the details without them closing under it.
    __weak ADIFInfoButton *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        ADIFInfoButton *s = weakSelf;
        if (s && !s->_hovered && !s->_pinned) [s->_popover close];
    });
}
- (void)clicked:(id)sender {
    _pinned = !_pinned;
    if (_pinned) [self showDetails];
    else [_popover close];
}
- (void)showDetails {
    if (_popover.shown) return;
    if (!_popover) {
        _popover = [NSPopover new];
        _popover.behavior = NSPopoverBehaviorApplicationDefined;  // a click elsewhere leaves it open; hovering off or clicking closes it
        _popover.delegate = self;
    }
    NSViewController *controller = [NSViewController new];
    controller.view = [self detailsView];
    _popover.contentViewController = controller;
    [_popover showRelativeToRect:self.bounds ofView:self preferredEdge:NSRectEdgeMaxY];
}
- (void)popoverDidClose:(NSNotification *)notification {
    _pinned = NO;
}
- (NSView *)detailsView {
    NSTextField *text = [NSTextField wrappingLabelWithString:self.details];
    text.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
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

@implementation ADIFStatusLine
- (void)setStringValue:(NSString *)value {
    [super setStringValue:value ?: @""];
    self.hidden = self.stringValue.length == 0;
}
@end
