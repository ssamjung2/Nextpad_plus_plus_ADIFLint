// The cards and the card column: see Cards.h.
#import "UI/Cards.h"
#import "UI/Theme.h"

#import "Foundation/Timers.h"
#import "Foundation/L10n.h"

#include <objc/message.h>

#include <algorithm>
#include <cmath>

// What a card being dragged puts on the pasteboard: its identifier. Private to the Map's columns.
static NSPasteboardType const kCardPasteboardType = @"io.github.ssamjung2.adiflint.card";

// Apple: a drag image once the pointer has moved about three points.
static const CGFloat kDragStartDistance = 3;

static bool reduceMotion() {
    return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
}

// Changes animated as AppKit animates a layout, or made at once when the user asked for less motion or
// the window isn't on screen (a test, a snapshot), so their end is never left waiting.
static void animate(NSView *view, NSTimeInterval duration, void (^changes)(void), void (^done)(void)) {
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

@interface ADIFCardHeader () <NSDraggingSource, NSMenuItemValidation>
@end

@implementation ADIFCardHeader {
    NSInteger _level;
    NSString *_spoken;
    NSImageView *_chevron, *_icon, *_grip;
    NSTextField *_summaryField;
    NSStackView *_row;
    NSTrackingArea *_tracking;
    BOOL _hover, _pressed;
    NSPoint _downAt;  // in the window, where the pointer went down
    NSMutableArray<NSView *> *_accessories;
}

- (instancetype)initWithTitle:(NSString *)title symbol:(NSString *)symbol level:(NSInteger)level {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;
    _level = level;
    _spoken = T(title);
    _accessories = [NSMutableArray array];
    _chevron = [[NSImageView alloc] initWithFrame:NSZeroRect];
    _chevron.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:level == 1 ? 9 : 10 weight:NSFontWeightBold];
    _chevron.contentTintColor = theme::faint();
    [_chevron.widthAnchor constraintEqualToConstant:12].active = YES;  // as wide either way: the title stays put
    _titleField = [NSTextField labelWithString:_spoken];
    _titleField.font = level == 2 ? [NSFont systemFontOfSize:NSFont.systemFontSize weight:NSFontWeightSemibold]
                       : level    ? theme::small(NSFontWeightSemibold)
                                  : theme::small(NSFontWeightBold);
    _titleField.textColor = level ? NSColor.labelColor : theme::faint();
    _titleField.lineBreakMode = NSLineBreakByTruncatingTail;
    [_titleField setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    _summaryField = [NSTextField labelWithString:@""];
    _summaryField.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize - (level ? 0 : 1)];
    _summaryField.textColor = theme::faint();  // tertiary is too faint to read (HIG Accessibility: 4.5:1)
    _summaryField.lineBreakMode = NSLineBreakByTruncatingTail;
    _summaryField.hidden = YES;
    [_summaryField setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow - 1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    _row = [[NSStackView alloc] initWithFrame:NSZeroRect];
    _row.spacing = 5;
    _row.edgeInsets = level == 2 ? NSEdgeInsetsMake(10, 12, 10, 12) : level ? NSEdgeInsetsMake(4, 2, 4, 2) : NSEdgeInsetsMake(10, 16, 8, 14);
    _row.spacing = level == 2 ? 7 : 5;
    [_row addView:_chevron inGravity:NSStackViewGravityLeading];
    if (symbol.length) {
        _icon = [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil] ?: [NSImage new]];
        _icon.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:level == 1 ? 11 : 12 weight:NSFontWeightRegular];
        _icon.contentTintColor = level == 2 ? NSColor.controlAccentColor : theme::faint();
        [_icon.widthAnchor constraintEqualToConstant:18].active = YES;  // the titles line up whatever the symbol's width
        [_row addView:_icon inGravity:NSStackViewGravityLeading];
    }
    [_row addView:_titleField inGravity:NSStackViewGravityLeading];
    // A card in a card says what is set in it at its far end, as a value beside its name.
    [_row addView:_summaryField inGravity:level == 2 ? NSStackViewGravityTrailing : NSStackViewGravityLeading];
    if (level == 2) _summaryField.alignment = NSTextAlignmentRight;
    for (NSView *v in @[ _chevron, _titleField, _summaryField ]) v.accessibilityElement = NO;
    _icon.accessibilityElement = NO;
    _row.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:_row];
    [NSLayoutConstraint activateConstraints:@[
        [_row.topAnchor constraintEqualToAnchor:self.topAnchor],
        [_row.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        [_row.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [_row.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
    ]];
    self.open = YES;
    self.rule = level == 1;
    return self;
}

- (BOOL)isFlipped {
    return YES;
}

- (void)setRule:(BOOL)rule {
    _rule = rule;
    NSEdgeInsets e = _row.edgeInsets;
    e.top = _level == 1 ? (rule ? 8 : 4) : _level == 2 ? 10 : 10;
    _row.edgeInsets = e;
    [self setNeedsDisplay:YES];
}

- (void)setOpen:(BOOL)open {
    _open = open;
    _chevron.image = [NSImage imageWithSystemSymbolName:open ? @"chevron.down" : @"chevron.forward" accessibilityDescription:nil];
    [self setNeedsDisplay:YES];
}

- (void)setSummary:(NSString *)summary {
    _summary = [summary copy];
    _summaryField.stringValue = summary ?: @"";
    _summaryField.toolTip = summary.length ? summary : nil;  // whole when the heading is too narrow for it
    _summaryField.hidden = summary.length == 0;
}

- (void)addAccessory:(NSView *)view {
    [_accessories addObject:view];
    [_row addView:view inGravity:NSStackViewGravityTrailing];
}

- (void)toggle {
    self.open = !_open;
    if (self.onToggle) self.onToggle(_open);
}

// Its accessories take their own clicks; anywhere else is the header's.
- (NSView *)hitTest:(NSPoint)point {
    NSView *hit = [super hitTest:point];
    if (!hit) return nil;
    for (NSView *a in _accessories)
        if (hit == a || [hit isDescendantOf:a]) return hit;
    return self;
}

- (void)mouseDown:(NSEvent *)event {
    _pressed = YES;
    _downAt = event.locationInWindow;
    [self setNeedsDisplay:YES];
}

// A card's header dragged a few points starts moving the card; a click anywhere on it toggles.
- (void)mouseDragged:(NSEvent *)event {
    ADIFCard *card = self.card;
    if (!_reorderable || !_pressed || !card) return;
    NSPoint at = event.locationInWindow;
    if (std::hypot(at.x - _downAt.x, at.y - _downAt.y) < kDragStartDistance) return;
    _pressed = NO;
    [self showGrip:YES];
    NSPasteboardItem *board = [[NSPasteboardItem alloc] init];
    [board setString:card.identifier ?: @"" forType:kCardPasteboardType];
    NSDraggingItem *item = [[NSDraggingItem alloc] initWithPasteboardWriter:board];
    [item setDraggingFrame:self.bounds contents:[self dragImage]];
    [self beginDraggingSessionWithItems:@[ item ] event:event source:self];  // the card slides back if it isn't dropped in its column
}

- (void)mouseUp:(NSEvent *)event {
    BOOL wasPressed = _pressed;
    _pressed = NO;
    [self setNeedsDisplay:YES];
    if (wasPressed && NSPointInRect([self convertPoint:event.locationInWindow fromView:nil], self.bounds)) [self toggle];
}

- (void)performClick:(id)sender {
    [self toggle];
}

- (void)updateTrackingAreas {
    if (_tracking) [self removeTrackingArea:_tracking];
    _tracking = [[NSTrackingArea alloc] initWithRect:NSZeroRect
                                             options:NSTrackingMouseEnteredAndExited | NSTrackingActiveInActiveApp | NSTrackingInVisibleRect
                                               owner:self
                                            userInfo:nil];
    [self addTrackingArea:_tracking];
    [super updateTrackingAreas];
}

- (void)mouseEntered:(NSEvent *)event {
    _hover = YES;
    [self showGrip:YES];
    [self setNeedsDisplay:YES];
}

- (void)mouseExited:(NSEvent *)event {
    _hover = NO;
    [self showGrip:NO];
    [self setNeedsDisplay:YES];
}

- (void)drawRect:(NSRect)dirty {
    CGFloat top = _rule ? 4 : 0;
    if (_rule) {  // a group's hairline, tying it to the groups above and below: one pixel
        [NSColor.separatorColor setFill];
        NSRectFill(NSMakeRect(0, 0, NSWidth(self.bounds), 1 / (self.window.backingScaleFactor ?: 2)));
    }
    if (!_hover && !_pressed) return;
    [[NSColor.labelColor colorWithAlphaComponent:_pressed ? 0.1 : 0.05] setFill];
    CGFloat radius = 6;
    [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(0, top, NSWidth(self.bounds), NSHeight(self.bounds) - top) xRadius:radius yRadius:radius] fill];
}

// The keyboard: Space or Return toggles; the arrows open (right) and close (left), as in a list.
- (BOOL)acceptsFirstResponder {
    return YES;
}

- (BOOL)canBecomeKeyView {
    return NSApp.isFullKeyboardAccessEnabled;
}

- (void)keyDown:(NSEvent *)event {
    unsigned short k = event.keyCode;
    NSEventModifierFlags mods = event.modifierFlags & (NSEventModifierFlagOption | NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagShift);
    if (_reorderable && mods == NSEventModifierFlagOption && (k == 126 || k == 125)) [self moveBy:k == 126 ? ADIFCardMoveUp : ADIFCardMoveDown];
    else if (k == 49 || k == 36 || k == 76) [self toggle];
    else if (k == 124 && !_open) [self toggle];
    else if (k == 123 && _open) [self toggle];
    else [super keyDown:event];
}

- (NSRect)focusRingMaskBounds {
    return self.bounds;
}

- (void)drawFocusRingMask {
    [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 1, 1) xRadius:6 yRadius:6] fill];
}

- (BOOL)isAccessibilityElement {
    return YES;
}

- (NSAccessibilityRole)accessibilityRole {
    return NSAccessibilityDisclosureTriangleRole;
}

- (NSString *)accessibilityLabel {
    return _summary.length ? [NSString stringWithFormat:@"%@, %@", _spoken, _summary] : _spoken;
}

- (id)accessibilityValue {
    return @(_open ? 1 : 0);
}

- (BOOL)isAccessibilityExpanded {
    return _open;
}

- (BOOL)accessibilityPerformPress {
    [self toggle];
    return YES;
}

#pragma mark Moving the card

- (ADIFCard *)card {
    return [self.superview isKindOfClass:ADIFCard.class] ? (ADIFCard *)self.superview : nil;
}

- (ADIFCardColumn *)column {
    NSView *up = self.card.superview;
    return [up isKindOfClass:ADIFCardColumn.class] ? (ADIFCardColumn *)up : nil;
}

- (void)setReorderable:(BOOL)reorderable {
    if (reorderable == _reorderable) return;
    _reorderable = reorderable;
    if (reorderable && !_grip) {  // at the far end, whatever else is there; seen only while the pointer is over the header
        _grip = [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:@"line.3.horizontal" accessibilityDescription:nil] ?: [NSImage new]];
        _grip.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:10 weight:NSFontWeightRegular];
        _grip.contentTintColor = theme::faint();
        _grip.accessibilityElement = NO;
        _grip.toolTip = T(@"Drag to move this card");
        _grip.alphaValue = 0;
        [_grip.widthAnchor constraintEqualToConstant:14].active = YES;
        [_grip setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
        [_row addView:_grip inGravity:NSStackViewGravityTrailing];
    }
    _grip.hidden = !reorderable;
    self.menu = reorderable ? [self cardMenu] : nil;
}

- (void)showGrip:(BOOL)show {
    _grip.alphaValue = show ? 1 : 0;
}

// The moves for those who can't or don't drag: the header's menu, its keys (shown there), VoiceOver's actions.
- (NSMenu *)cardMenu {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
    auto add = [&](NSString *title, SEL action, unichar arrow) {
        NSMenuItem *item = [menu addItemWithTitle:title action:action keyEquivalent:arrow ? [NSString stringWithCharacters:&arrow length:1] : @""];
        item.target = self;
        if (arrow) item.keyEquivalentModifierMask = NSEventModifierFlagOption;
    };
    add(T(@"Move Up"), @selector(moveCardUp:), NSUpArrowFunctionKey);
    add(T(@"Move Down"), @selector(moveCardDown:), NSDownArrowFunctionKey);
    add(T(@"Move to Top"), @selector(moveCardToTop:), 0);
    add(T(@"Move to Bottom"), @selector(moveCardToBottom:), 0);
    [menu addItem:NSMenuItem.separatorItem];
    add(T(@"Reset Card Order"), @selector(resetCardOrder:), 0);
    return menu;
}

- (BOOL)validateMenuItem:(NSMenuItem *)item {
    ADIFCard *card = self.card;
    ADIFCardColumn *column = self.column;
    if (!card || !column) return NO;
    SEL action = item.action;
    if (action == @selector(moveCardUp:)) return [column canMoveCard:card by:ADIFCardMoveUp];
    if (action == @selector(moveCardDown:)) return [column canMoveCard:card by:ADIFCardMoveDown];
    if (action == @selector(moveCardToTop:)) return [column canMoveCard:card by:ADIFCardMoveToTop];
    if (action == @selector(moveCardToBottom:)) return [column canMoveCard:card by:ADIFCardMoveToBottom];
    if (action == @selector(resetCardOrder:)) return ![column.order isEqualToArray:column.defaultOrder];
    return YES;
}

- (BOOL)moveBy:(ADIFCardMove)move {
    ADIFCard *card = self.card;
    ADIFCardColumn *column = self.column;
    if (!card || !column || ![column moveCard:card by:move]) return NO;
    NSInteger place = 0, count = 0;
    for (NSView *v in column.arrangedSubviews) {
        if (v.hidden) continue;
        ++count;
        if (v == card) place = count;
    }
    NSAccessibilityPostNotificationWithUserInfo(
        self, NSAccessibilityAnnouncementRequestedNotification,
        @{ NSAccessibilityAnnouncementKey : TF(@"{name}, position {n} of {count}", @{@"name" : _spoken, @"n" : @(place), @"count" : @(count)}),
           NSAccessibilityPriorityKey : @(NSAccessibilityPriorityHigh) });
    return YES;
}

- (void)moveCardUp:(id)sender {
    [self moveBy:ADIFCardMoveUp];
}

- (void)moveCardDown:(id)sender {
    [self moveBy:ADIFCardMoveDown];
}

- (void)moveCardToTop:(id)sender {
    [self moveBy:ADIFCardMoveToTop];
}

- (void)moveCardToBottom:(id)sender {
    [self moveBy:ADIFCardMoveToBottom];
}

- (void)resetCardOrder:(id)sender {
    [self.column resetOrder];
}

- (NSString *)accessibilityHelp {
    return _reorderable ? T(@"Option-Up Arrow and Option-Down Arrow move this card") : nil;
}

- (NSArray<NSAccessibilityCustomAction *> *)accessibilityCustomActions {
    ADIFCard *card = self.card;
    ADIFCardColumn *column = self.column;
    if (!_reorderable || !card || !column) return @[];
    NSMutableArray<NSAccessibilityCustomAction *> *actions = [NSMutableArray array];
    NSArray<NSString *> *names = @[ T(@"Move Up"), T(@"Move Down"), T(@"Move to Top"), T(@"Move to Bottom") ];
    const ADIFCardMove moves[] = { ADIFCardMoveUp, ADIFCardMoveDown, ADIFCardMoveToTop, ADIFCardMoveToBottom };
    __weak ADIFCardHeader *weak = self;
    for (NSUInteger i = 0; i < names.count; i++) {
        ADIFCardMove move = moves[i];
        if (![column canMoveCard:card by:move]) continue;
        [actions addObject:[[NSAccessibilityCustomAction alloc] initWithName:names[i] handler:^BOOL {
            return [weak moveBy:move];
        }]];
    }
    return actions;
}

// What is dragged: the header on a translucent card of its own (the card itself stays put, dimmed).
- (NSImage *)dragImage {
    NSRect bounds = self.bounds;
    _hover = _pressed = NO;
    NSBitmapImageRep *rep = [self bitmapImageRepForCachingDisplayInRect:bounds];
    [self cacheDisplayInRect:bounds toBitmapImageRep:rep];
    NSImage *content = [[NSImage alloc] initWithSize:bounds.size];
    [content addRepresentation:rep];
    NSAppearance *appearance = self.effectiveAppearance;
    return [NSImage imageWithSize:bounds.size
                          flipped:NO
                   drawingHandler:^BOOL(NSRect r) {
                       [appearance performAsCurrentDrawingAppearance:^{
                           NSBezierPath *card = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(r, 0.5, 0.5) xRadius:8 yRadius:8];
                           [[NSColor.windowBackgroundColor colorWithAlphaComponent:0.9] setFill];
                           [card fill];
                           [NSColor.separatorColor setStroke];
                           [card stroke];
                           [content drawInRect:r fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:0.92];
                       }];
                       return YES;
                   }];
}

- (NSDragOperation)draggingSession:(NSDraggingSession *)session sourceOperationMaskForDraggingContext:(NSDraggingContext)context {
    return context == NSDraggingContextWithinApplication ? NSDragOperationMove : NSDragOperationNone;
}

- (BOOL)ignoreModifierKeysForDraggingSession:(NSDraggingSession *)session {
    return YES;  // a card only moves: Option doesn't make it a copy
}

- (void)draggingSession:(NSDraggingSession *)session willBeginAtPoint:(NSPoint)screenPoint {
    self.card.alphaValue = 0.35;  // it stays where it is, dim, to show where it comes from
}

- (void)draggingSession:(NSDraggingSession *)session endedAtPoint:(NSPoint)screenPoint operation:(NSDragOperation)operation {
    self.card.alphaValue = 1;
    _pressed = NO;
    _hover = self.window && NSPointInRect([self convertPoint:[self.window convertPointFromScreen:NSEvent.mouseLocation] fromView:nil], self.bounds);
    [self showGrip:_hover];
    [self setNeedsDisplay:YES];
}

@end

@implementation ADIFCard {
    NSInteger _level;
    NSLayoutConstraint *_openBottom, *_closedBottom, *_bodyLeading, *_bodyTrailing;
    NSColor *_cardTint;
}

- (instancetype)initWithIdentifier:(NSString *)ident title:(NSString *)title symbol:(NSString *)symbol body:(NSView *)body level:(NSInteger)level {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;
    _level = level;
    self.identifier = ident;
    _header = [[ADIFCardHeader alloc] initWithTitle:title symbol:symbol level:level];
    _header.identifier = [ident stringByAppendingString:@".header"];
    _body = body;
    __weak ADIFCard *weak = self;
    _header.onToggle = ^(BOOL open) {
        ADIFCard *me = weak;
        if (!me) return;
        [me showBody:open];
        [me setNeedsDisplay:YES];
        if (me.onToggle) me.onToggle(open);
        if (open)  // what just opened, in sight: from its header down, as much as fits
            dispatch_async(dispatch_get_main_queue(), ^{
                CGFloat room = me.enclosingScrollView ? NSHeight(me.enclosingScrollView.contentView.bounds) : NSHeight(me.bounds);
                [me scrollRectToVisible:NSMakeRect(0, 0, NSWidth(me.bounds), MIN(NSHeight(me.bounds), room))];
            });
    };
    for (NSView *v in @[ _header, body ]) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:v];
    }
    CGFloat inset = level == 1 ? 0 : 1, side = level == 1 ? 0 : level == 2 ? 12 : 16, below = level == 1 ? 6 : 16;
    _openBottom = [body.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-below];
    _closedBottom = [_header.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-inset];
    _bodyLeading = [body.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:side];
    _bodyTrailing = [body.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-side];
    [NSLayoutConstraint activateConstraints:@[
        [_header.topAnchor constraintEqualToAnchor:self.topAnchor constant:inset],
        [_header.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:inset],
        [_header.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-inset],
        [body.topAnchor constraintEqualToAnchor:_header.bottomAnchor constant:level == 1 ? 2 : level == 2 ? 10 : 0],
        _bodyLeading,
        _bodyTrailing,
    ]];
    [self showBody:YES];
    return self;
}

- (BOOL)isFlipped {
    return YES;
}

- (void)showBody:(BOOL)open {
    _body.hidden = !open;
    _closedBottom.active = NO;
    _openBottom.active = NO;
    (open ? _openBottom : _closedBottom).active = YES;
}

- (BOOL)open {
    return _header.open;
}

- (void)setOpen:(BOOL)open {
    _header.open = open;
    [self showBody:open];
    [self setNeedsDisplay:YES];
}

- (BOOL)rule {
    return _header.rule;
}

- (void)setRule:(BOOL)rule {
    _header.rule = rule;
}

- (CGFloat)bodyInset {
    return _bodyLeading.constant;
}

- (void)setBodyInset:(CGFloat)bodyInset {
    _bodyLeading.constant = bodyInset;
    _bodyTrailing.constant = -bodyInset;
    _openBottom.constant = -bodyInset;
}

- (NSColor *)cardTint {
    return _cardTint;
}

- (void)setCardTint:(NSColor *)cardTint {
    _cardTint = cardTint;
    [self setNeedsDisplay:YES];
}

- (void)drawRect:(NSRect)dirty {
    if (_level == 1) return;
    bool dark = [[self.effectiveAppearance bestMatchFromAppearancesWithNames:@[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]]
        isEqualToString:NSAppearanceNameDarkAqua];
    CGFloat pixel = 1 / (self.window.backingScaleFactor ?: 2), half = pixel / 2;
    if (_level == 0) {  // the card: the system's fill for a group's area, and a hairline edge
        NSBezierPath *card = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, half, half) xRadius:10 yRadius:10];
        NSColor *fill = nil;
        NSColor *edge = NSColor.separatorColor;
        if (_cardTint) {
            fill = [_cardTint colorWithAlphaComponent:dark ? 0.24 : 0.08];
            edge = [_cardTint colorWithAlphaComponent:dark ? 0.45 : 0.18];
        } else {
            if (@available(macOS 14.0, *)) fill = NSColor.quaternarySystemFillColor;
            fill = fill ?: [NSColor.labelColor colorWithAlphaComponent:0.05];
        }
        [fill setFill];
        [card fill];
        [edge setStroke];
        card.lineWidth = pixel;
        [card stroke];
        return;
    }
    // A card in a card: set into the one round it (a shade darker, with a darker edge), its heading
    // a band of its own over a line in the same dark. Its corners are concentric with the card's:
    // that one's 10 less the 10 between, kept at 6 so it still reads as a card.
    NSColor *edge = [NSColor.blackColor colorWithAlphaComponent:dark ? 0.42 : 0.14];
    NSBezierPath *card = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, half, half) xRadius:6 yRadius:6];
    [[NSColor.blackColor colorWithAlphaComponent:dark ? 0.16 : 0.025] setFill];
    [card fill];
    NSRect band = [self convertRect:_header.bounds fromView:_header];
    [NSGraphicsContext saveGraphicsState];
    [card addClip];
    [(dark ? [NSColor.whiteColor colorWithAlphaComponent:0.035] : [NSColor.whiteColor colorWithAlphaComponent:0.55]) setFill];
    NSRectFill(band);
    if (_header.open) {
        [edge setFill];
        NSRectFill(NSMakeRect(NSMinX(band), NSMaxY(band), NSWidth(band), pixel));
    }
    [NSGraphicsContext restoreGraphicsState];
    [edge setStroke];
    card.lineWidth = pixel;
    [card stroke];
}

- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    self.needsDisplay = YES;
}

@end

@implementation ADIFSettingsCard
// Not flipped, as it was before it was a card (a card with a header is): its kinds lay out their own heading and body.
- (BOOL)isFlipped {
    return NO;
}
- (void)drawRect:(NSRect)dirtyRect {
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0.5, 0.5) xRadius:10 yRadius:10];
    [[NSColor.labelColor colorWithAlphaComponent:0.045] setFill];
    [path fill];
    [NSColor.separatorColor setStroke];
    [path stroke];
}
@end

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

#pragma mark - Cards that move

@implementation ADIFDropLine

- (NSView *)hitTest:(NSPoint)point {
    return nil;
}

- (BOOL)isAccessibilityElement {
    return NO;
}

- (void)drawRect:(NSRect)dirty {
    [NSColor.controlAccentColor setFill];
    CGFloat radius = std::min(NSWidth(self.bounds), NSHeight(self.bounds)) / 2;  // across a column or down a row
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:radius yRadius:radius] fill];
}

@end

// A card while it is dragged with the gap look (an account's, a spot source's): a picture of it, lifted off the list (a
// shadow, an accent edge), following the pointer. The card itself stays in the list as the gap it will drop into.
@interface ADIFDragGhost : NSView
- (instancetype)initWithFrame:(NSRect)frame image:(NSImage *)image;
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

// A card's top and bottom edges, as how far down the column they are (the column may or may not be flipped).
static void edges(NSView *column, NSView *card, CGFloat *top, CGFloat *bottom) {
    NSRect f = card.frame;
    *top = column.isFlipped ? NSMinY(f) : NSHeight(column.bounds) - NSMaxY(f);
    *bottom = *top + NSHeight(f);
}

@interface ADIFCardColumn ()
// The gap look: the card's heading follows the pointer and tells the column, in the column's
// coordinates. Pressed and moved, the card is lifted (one left lifted is dropped first by the
// caller); moved, it follows the pointer and the cards make room, YES when they moved (a drag held
// past the edge of `scroll` scrolls it); released, it drops into its place, YES when it was the card
// lifted. One card is lifted at a time, in whichever column.
- (void)liftCard:(ADIFCard<ADIFDraggableCard> *)card at:(NSPoint)point;
- (BOOL)dragCard:(ADIFCard<ADIFDraggableCard> *)card to:(NSPoint)point event:(NSEvent *)event scrolling:(NSScrollView *)scroll;
- (BOOL)dropCard:(ADIFCard<ADIFDraggableCard> *)card;
@end

@implementation ADIFCardColumn {
    NSArray<NSString *> *_defaultOrder;
    ADIFDropLine *_line;
    NSTimer *_scroller;
    NSPoint _pointer;         // where the drag is, in the window
    ADIFCard *_dragged;       // the card being dragged, while the drag is over this column
    ADIFCard *_before;        // the card it would go ahead of; nil: at the end
    BOOL _changes;            // dropping it now would change the order
    // The gap look: the picture of the card lifted, above the cards; where it was grabbed; whether it was open.
    ADIFDragGhost *_ghost;
    NSPoint _grab;
    BOOL _wasExpanded;
}

+ (NSPasteboardType)pasteboardType {
    return kCardPasteboardType;
}

+ (instancetype)columnWithCards:(NSArray<ADIFCard *> *)cards spacing:(CGFloat)spacing {
    return [self columnWithCards:cards spacing:spacing look:ADIFCardDragLine];
}

+ (instancetype)columnWithCards:(NSArray<ADIFCard *> *)cards spacing:(CGFloat)spacing look:(ADIFCardDragLook)look {
    ADIFCardColumn *column = [[self alloc] initWithFrame:NSZeroRect];
    column->_look = look;
    if (look == ADIFCardDragLine) [column registerForDraggedTypes:@[ kCardPasteboardType ]];  // the gap look's headings move their cards themselves
    column.orientation = NSUserInterfaceLayoutOrientationVertical;
    column.alignment = NSLayoutAttributeLeading;
    column.spacing = spacing;
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (ADIFCard *card in cards) {
        [column addArrangedSubview:card];
        card.header.reorderable = YES;
        [names addObject:card.identifier ?: @""];
    }
    column->_defaultOrder = names;
    return column;
}

- (void)dealloc {
    [_scroller invalidate];
}

- (NSArray<NSString *> *)defaultOrder {
    return _defaultOrder;
}

- (NSArray<NSString *> *)order {
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (NSView *v in self.arrangedSubviews)
        if ([v isKindOfClass:ADIFCard.class]) [names addObject:v.identifier ?: @""];
    return names;
}

// The cards that take room, top to bottom.
- (NSArray<ADIFCard *> *)shownCards {
    NSMutableArray<ADIFCard *> *shown = [NSMutableArray array];
    for (NSView *v in self.arrangedSubviews)
        if ([v isKindOfClass:ADIFCard.class] && !v.hidden) [shown addObject:(ADIFCard *)v];
    return shown;
}

#pragma mark Moving

// Changes the arrangement, sliding the cards to their new places unless that would only distract.
// The gap look's slide is a little quicker, and its cards are laid out at once either way: where a
// lifted card would go is found from where they are.
- (void)rearrange:(void (^)(void))change animated:(BOOL)animated {
    bool gap = _look == ADIFCardDragGap;
    if (!animated || !self.window.visible || reduceMotion()) {
        change();
        if (gap) [self layoutSubtreeIfNeeded];
        return;
    }
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = gap ? 0.18 : 0.2;
        context.allowsImplicitAnimation = YES;
        change();
        [self layoutSubtreeIfNeeded];
    }];
}

// Puts the card ahead of the one given, or last when there is none. A hidden card goes with the
// showing one above it (Spots with Quick Views): moving a card down and up again leaves everything
// as it was, hidden cards too.
- (void)place:(ADIFCard *)card before:(NSView *)before animated:(BOOL)animated {
    NSMutableArray<NSView *> *rest = [self.arrangedSubviews mutableCopy];
    NSUInteger at = [rest indexOfObject:card];
    if (at == NSNotFound) return;
    NSRange group = NSMakeRange(at, 1);
    while (NSMaxRange(group) < rest.count && rest[NSMaxRange(group)].hidden) ++group.length;
    NSArray<NSView *> *moving = [rest subarrayWithRange:group];
    [rest removeObjectsInRange:group];
    NSUInteger index = before ? [rest indexOfObject:before] : rest.count;
    if (index == NSNotFound) return;
    [self rearrange:^{
        for (NSView *v in moving) [self removeArrangedSubview:v];  // they stay subviews, and keep the constraints that size them
        for (NSUInteger i = 0; i < moving.count; ++i) [self insertArrangedSubview:moving[i] atIndex:index + i];
    } animated:animated];
}

// The card a move would put this one ahead of (nil: at the end); NO when there is no card showing that way.
- (BOOL)destinationOf:(ADIFCard *)card by:(ADIFCardMove)move before:(ADIFCard **)before {
    NSArray<ADIFCard *> *shown = [self shownCards];
    NSUInteger at = [shown indexOfObject:card];
    if (at == NSNotFound) return NO;
    bool up = move == ADIFCardMoveUp || move == ADIFCardMoveToTop;
    if (up ? at == 0 : at + 1 >= shown.count) return NO;
    switch (move) {
        case ADIFCardMoveUp: *before = shown[at - 1]; break;
        case ADIFCardMoveToTop: *before = shown[0]; break;
        case ADIFCardMoveDown: *before = at + 2 < shown.count ? shown[at + 2] : nil; break;
        case ADIFCardMoveToBottom: *before = nil; break;
    }
    return YES;
}

- (BOOL)canMoveCard:(ADIFCard *)card by:(ADIFCardMove)move {
    ADIFCard *before = nil;
    return [self destinationOf:card by:move before:&before];
}

- (BOOL)moveCard:(ADIFCard *)card by:(ADIFCardMove)move {
    ADIFCard *before = nil;
    if (![self destinationOf:card by:move before:&before]) return NO;
    [self place:card before:before animated:YES];
    [self reordered];
    return YES;
}

- (void)reordered {
    if (_onReorder) _onReorder(self.order);
}

- (void)arrange:(NSArray<NSString *> *)identifiers animated:(BOOL)animated {
    NSMutableArray<NSView *> *rest = [self.arrangedSubviews mutableCopy], *wanted = [NSMutableArray array];
    for (NSString *ident in identifiers) {
        NSUInteger i = [rest indexOfObjectPassingTest:^BOOL(NSView *v, NSUInteger, BOOL *) {
            return [v isKindOfClass:ADIFCard.class] && [v.identifier isEqualToString:ident];
        }];
        if (i == NSNotFound) continue;
        [wanted addObject:rest[i]];
        [rest removeObjectAtIndex:i];
    }
    [wanted addObjectsFromArray:rest];
    [self rearrange:^{
        for (NSUInteger i = 0; i < wanted.count; ++i) {
            if (self.arrangedSubviews[i] == wanted[i]) continue;
            [self removeArrangedSubview:wanted[i]];
            [self insertArrangedSubview:wanted[i] atIndex:i];
        }
    } animated:animated];
}

- (void)arrangeInOrder:(NSArray<NSString *> *)identifiers {
    [self arrange:identifiers animated:NO];
}

- (void)resetOrder {
    if ([self.order isEqualToArray:_defaultOrder]) return;
    [self arrange:_defaultOrder animated:YES];
    [self reordered];
}

#pragma mark Dropping

// The card of this column being dragged, nil for anything else.
- (ADIFCard *)cardDragged:(id<NSDraggingInfo>)info {
    NSString *ident = [info.draggingPasteboard stringForType:kCardPasteboardType];
    if (!ident.length) return nil;
    for (NSView *v in self.arrangedSubviews)
        if ([v isKindOfClass:ADIFCard.class] && [v.identifier isEqualToString:ident]) return (ADIFCard *)v;
    return nil;
}

// With the pointer where it is: the card the dragged one would go ahead of (the first, below the
// pointer, whose middle is under it), and the line between the cards that shows it. Nothing shows
// where the card would stay as it is.
- (void)showDestination {
    NSArray<ADIFCard *> *shown = [self shownCards];
    NSUInteger at = _dragged ? [shown indexOfObject:_dragged] : NSNotFound;
    if (at == NSNotFound) {
        _changes = NO;
        _line.hidden = YES;
        return;
    }
    NSPoint p = [self convertPoint:_pointer fromView:nil];
    CGFloat y = self.isFlipped ? p.y : NSHeight(self.bounds) - p.y;
    _before = nil;
    for (ADIFCard *c in shown) {
        if (c == _dragged) continue;
        CGFloat top, bottom;
        edges(self, c, &top, &bottom);
        if (y < (top + bottom) / 2) {
            _before = c;
            break;
        }
    }
    _changes = _before != (at + 1 < shown.count ? shown[at + 1] : nil);
    if (!_changes) {
        _line.hidden = YES;
        return;
    }
    // Midway through the gap it would go into.
    CGFloat gap, top, bottom, unused;
    if (_before) {
        NSUInteger i = [shown indexOfObject:_before];
        edges(self, _before, &top, &unused);
        if (i) {
            edges(self, shown[i - 1], &unused, &bottom);
            gap = (bottom + top) / 2;
        } else {
            gap = top - self.spacing / 2;
        }
    } else {
        edges(self, shown.lastObject, &unused, &bottom);
        gap = bottom + self.spacing / 2;
    }
    if (!_line) {
        _line = [[ADIFDropLine alloc] initWithFrame:NSMakeRect(0, 0, 0, 3)];
        _line.hidden = YES;
    }
    if (self.subviews.lastObject != _line) [self addSubview:_line positioned:NSWindowAbove relativeTo:nil];  // over the cards, not under
    NSEdgeInsets inset = self.edgeInsets;
    CGFloat thickness = 3, topEdge = gap - thickness / 2;
    _line.frame = NSMakeRect(inset.left, self.isFlipped ? topEdge : NSHeight(self.bounds) - topEdge - thickness,
                             NSWidth(self.bounds) - inset.left - inset.right, thickness);
    _line.hidden = NO;
}

- (NSDragOperation)trackDrag:(id<NSDraggingInfo>)info {
    ADIFCard *card = [self cardDragged:info];
    if (!card) {  // another column's card, or something else: no drop here
        [self finishDrag];
        return NSDragOperationNone;
    }
    _dragged = card;
    _pointer = info.draggingLocation;
    [self startScrolling];
    [self showDestination];
    return NSDragOperationMove;
}

- (void)finishDrag {
    [self stopScrolling];
    _line.hidden = YES;
    _dragged = nil;
    _before = nil;
    _changes = NO;
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)info {
    return [self trackDrag:info];
}

- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)info {
    return [self trackDrag:info];
}

- (void)draggingExited:(id<NSDraggingInfo>)info {
    [self finishDrag];
}

- (void)draggingEnded:(id<NSDraggingInfo>)info {
    [self finishDrag];
}

- (BOOL)wantsPeriodicDraggingUpdates {
    return NO;  // the timer scrolls it, which a drag held still can't ask for
}

- (BOOL)prepareForDragOperation:(id<NSDraggingInfo>)info {
    return [self cardDragged:info] != nil;
}

// A drop that changes nothing isn't one: the image goes back to where the card is.
- (BOOL)performDragOperation:(id<NSDraggingInfo>)info {
    _dragged = [self cardDragged:info];
    _pointer = info.draggingLocation;
    [self showDestination];
    ADIFCard *card = _dragged, *before = _before;
    BOOL changes = _changes;
    [self finishDrag];
    if (!card || !changes) return NO;
    [self place:card before:before animated:YES];
    [self reordered];
    return YES;
}

#pragma mark Scrolling while dragging

- (void)startScrolling {
    if (_scroller || !self.enclosingScrollView) return;
    __weak ADIFCardColumn *weak = self;
    _scroller = ui::every(1.0 / 60, self, ^(NSTimer *) { [weak scrollTowardPointer]; }, ui::TimerModes::Common);  // a drag runs in its own mode
}

- (void)stopScrolling {
    [_scroller invalidate];
    _scroller = nil;
}

// The pointer within a few points of the top or bottom of what shows scrolls the column that way,
// faster the nearer the edge; the card's place is found again for what is now under the pointer.
- (void)scrollTowardPointer {
    NSScrollView *scroll = self.enclosingScrollView;
    if (!_dragged || !scroll) {
        [self stopScrolling];
        return;
    }
    NSClipView *clip = scroll.contentView;
    NSRect visible = clip.bounds;
    NSPoint at = [clip convertPoint:_pointer fromView:nil];
    CGFloat fromTop = clip.isFlipped ? at.y - NSMinY(visible) : NSMaxY(visible) - at.y;
    CGFloat fromBottom = NSHeight(visible) - fromTop;
    const CGFloat zone = 44, fastest = 14;
    CGFloat step = 0;  // down is positive
    if (fromTop < zone) step = -(zone - std::max<CGFloat>(fromTop, 0)) / zone * fastest;
    else if (fromBottom < zone) step = (zone - std::max<CGFloat>(fromBottom, 0)) / zone * fastest;
    if (step == 0) return;
    NSRect wanted = visible;
    wanted.origin.y += clip.isFlipped ? step : -step;
    NSPoint origin = [clip constrainBoundsRect:wanted].origin;
    if (origin.y == visible.origin.y) return;
    [clip scrollToPoint:origin];
    [scroll reflectScrolledClipView:clip];
    [self showDestination];
}

#pragma mark Lifting a card (the gap look)

// The card lifted, in whichever column: one at a time, as there is one pointer.
static ADIFCard<ADIFDraggableCard> *gLifted;
static __weak ADIFCardColumn *gLiftedFrom;  // its column, which still drops it when a list filled afresh has let it go

+ (ADIFCard<ADIFDraggableCard> *)liftedCard {
    return gLifted;
}

// Picked up: the card is drawn lifted above the list, following the pointer, and its place in the list is a gap.
- (void)liftCard:(ADIFCard<ADIFDraggableCard> *)card at:(NSPoint)point {
    if (self.arrangedSubviews.count < 2 || [self.arrangedSubviews indexOfObject:card] == NSNotFound) return;
    gLifted = card;
    gLiftedFrom = self;
    _wasExpanded = card.expanded;
    if (card.expanded) [card setExpanded:NO];  // lifted closed, its heading under the pointer
    [self layoutSubtreeIfNeeded];
    NSRect frame = card.frame;
    NSImage *picture = nil;
    if (NSBitmapImageRep *rep = [card bitmapImageRepForCachingDisplayInRect:card.bounds]) {
        [card cacheDisplayInRect:card.bounds toBitmapImageRep:rep];
        picture = [[NSImage alloc] initWithSize:card.bounds.size];
        [picture addRepresentation:rep];
    }
    ADIFDragGhost *ghost = [[ADIFDragGhost alloc] initWithFrame:frame image:picture];
    [self addSubview:ghost positioned:NSWindowAbove relativeTo:nil];
    _ghost = ghost;
    _grab = NSMakePoint(point.x - NSMinX(frame), MAX(0, MIN(NSHeight(frame), point.y - NSMinY(frame))));
    card.placeholder = YES;
    [NSCursor.closedHandCursor push];
    animate(self, 0.12, ^{ ghost.frame = NSInsetRect(frame, -3, -2); }, nil);
}

// The pointer moved: the picture follows it up and down, the list scrolls at its edges, and the cards make room where it
// would drop.
- (BOOL)dragCard:(ADIFCard<ADIFDraggableCard> *)card to:(NSPoint)point event:(NSEvent *)event scrolling:(NSScrollView *)scroll {
    if (card != gLifted) return NO;
    if (event && [scroll.contentView autoscroll:event]) point = [self convertPoint:event.locationInWindow fromView:nil];
    NSRect f = _ghost.frame;
    f.origin.y = MAX(-NSHeight(f) / 2, MIN(NSHeight(self.bounds) - NSHeight(f) / 2, point.y - _grab.y));
    _ghost.frame = f;
    CGFloat middle = NSMidY(f);
    NSInteger index = 0;
    for (NSView *v in self.arrangedSubviews) {
        if (v == card) continue;
        CGFloat m = NSMidY(v.frame);
        if (self.isFlipped ? m < middle : m > middle) ++index;
    }
    NSInteger from = (NSInteger)[self.arrangedSubviews indexOfObject:card];
    if (from == NSNotFound || from == index) return NO;
    NSMutableArray<NSView *> *others = [self.arrangedSubviews mutableCopy];
    [others removeObject:card];
    [self place:card before:index < (NSInteger)others.count ? others[(NSUInteger)index] : nil animated:YES];
    [self addSubview:_ghost positioned:NSWindowAbove relativeTo:nil];  // still above the cards
    return YES;
}

// Dropped: the picture settles into the gap, and the card shows again.
- (BOOL)dropCard:(ADIFCard<ADIFDraggableCard> *)card {
    if (card != gLifted) return NO;
    [NSCursor pop];
    ADIFDragGhost *ghost = _ghost;
    BOOL reopen = _wasExpanded;
    gLifted = nil;
    gLiftedFrom = nil;
    _ghost = nil;
    [self layoutSubtreeIfNeeded];
    NSRect target = card.frame;
    animate(self, 0.15, ^{ ghost.frame = target; },
            ^{
                [ghost removeFromSuperview];
                card.placeholder = NO;
                if (reopen) [card setExpanded:YES];
            });
    return YES;
}

#pragma mark Dragging a card by its heading (the gap look)

// The column a card is dragged or moved in: while it is lifted, the one it was lifted from; else the one it is in. None
// for a card in a plain list (a database's, Sync's): it isn't moved.
static ADIFCardColumn *columnOf(ADIFCard *card) {
    if (card && card == gLifted) return gLiftedFrom;
    return [card.superview isKindOfClass:ADIFCardColumn.class] ? (ADIFCardColumn *)card.superview : nil;
}

// Picked up: the card is drawn lifted above the list, following the pointer, and its place in the list is a gap (the list's
// card column does it).
+ (void)beginDragOf:(ADIFCard<ADIFDraggableCard> *)card at:(NSPoint)windowPoint {
    ADIFCardColumn *column = columnOf(card);
    NSPoint point = [column convertPoint:windowPoint fromView:nil];
    if (gLifted) [self endDragOf:gLifted];  // one left unfinished (its release never came): dropped where it is
    [column liftCard:card at:point];
}

// The pointer moved: the picture follows it up and down, the list scrolls at its edges (the scroll view it is in now: Settings', or a
// section panel's while its section is lent there), and the cards make room where it would drop.
+ (void)dragOf:(ADIFCard<ADIFDraggableCard> *)card event:(NSEvent *)event {
    ADIFCardColumn *column = columnOf(card);
    NSPoint point = [column convertPoint:event.locationInWindow fromView:nil];
    if ([column dragCard:card to:point event:event scrolling:column.enclosingScrollView] && column.onOrderChanged) column.onOrderChanged();
}

// Dropped: the picture settles into the gap, the card shows again, and the order is kept.
+ (void)endDragOf:(ADIFCard<ADIFDraggableCard> *)card {
    ADIFCardColumn *column = columnOf(card);
    if ([column dropCard:card] && column.onDropped) column.onDropped(card);
}

#pragma mark Moving a card without a pointer (the gap look)

static NSString *gLastMoveSaid;  // what the last move without a pointer said to VoiceOver

+ (NSString *)lastMoveSaid {
    return gLastMoveSaid;
}

// The keyboard, the heading's menu and VoiceOver's actions: a step up or down, or to an end. The order is kept as a drop keeps it, and
// the card's new place is said: an announcement, as VoiceOver would otherwise say nothing of a move it didn't see (AppKit:
// NSAccessibilityAnnouncementRequestedNotification, posted for the application, with its priority).
+ (BOOL)move:(ADIFCard<ADIFDraggableCard> *)card by:(ADIFCardMove)move {
    ADIFCardColumn *column = columnOf(card);
    if (gLifted || ![column moveCard:card by:move]) return NO;
    if (column.onDropped) column.onDropped(card);
    gLastMoveSaid = [self positionOf:card];
    NSAccessibilityPostNotificationWithUserInfo(NSApp, NSAccessibilityAnnouncementRequestedNotification,
                                                @{NSAccessibilityAnnouncementKey : gLastMoveSaid, NSAccessibilityPriorityKey : @(NSAccessibilityPriorityHigh)});
    return YES;
}

+ (NSString *)positionOf:(ADIFCard *)card {
    NSArray<ADIFCard *> *shown = [columnOf(card) shownCards];
    NSUInteger at = [shown indexOfObject:card];
    return TF(@"{name}, position {n} of {count}",
              @{@"name" : card.accessibilityLabel ?: @"", @"n" : @(at == NSNotFound ? 0 : at + 1), @"count" : @(shown.count)});
}

// The four moves, in the menu's and VoiceOver's order.
static const struct {
    NSString *title;
    ADIFCardMove move;
} kMoves[] = {{N(@"Move Up"), ADIFCardMoveUp}, {N(@"Move Down"), ADIFCardMoveDown}, {N(@"Move to Top"), ADIFCardMoveToTop},
              {N(@"Move to Bottom"), ADIFCardMoveToBottom}};

+ (NSMenu *)moveMenuFor:(ADIFCard<ADIFDraggableCard> *)card {
    ADIFCardColumn *column = columnOf(card);
    if (!column) return nil;
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
    menu.autoenablesItems = NO;  // each item's state as it is made: the menu is made afresh each time it is shown
    for (const auto &m : kMoves) {
        NSMenuItem *item = [menu addItemWithTitle:T(m.title) action:@selector(moveFromMenu:) keyEquivalent:@""];
        item.target = self;
        item.tag = m.move;
        item.representedObject = card;
        item.enabled = !gLifted && [column canMoveCard:card by:m.move];
    }
    return menu;
}

+ (void)moveFromMenu:(NSMenuItem *)item {
    [self move:item.representedObject by:(ADIFCardMove)item.tag];
}

+ (NSArray<NSAccessibilityCustomAction *> *)moveActionsFor:(ADIFCard<ADIFDraggableCard> *)card {
    ADIFCardColumn *column = columnOf(card);
    if (!column || gLifted) return @[];
    NSMutableArray<NSAccessibilityCustomAction *> *actions = [NSMutableArray array];
    __weak ADIFCard<ADIFDraggableCard> *weak = card;
    for (const auto &m : kMoves) {
        if (![column canMoveCard:card by:m.move]) continue;
        ADIFCardMove move = m.move;
        [actions addObject:[[NSAccessibilityCustomAction alloc] initWithName:T(m.title) handler:^BOOL { return [ADIFCardColumn move:weak by:move]; }]];
    }
    return actions;
}

@end

@implementation ADIFCardLiftHeader {
    NSPoint _down;
    BOOL _dragging;
}
// The card this heading heads: the nearest view round it that opens and closes (an account's, a source's, a profile's).
- (ADIFCard *)card {
    for (NSView *v = self.superview; v; v = v.superview)
        if ([v isKindOfClass:ADIFCard.class] && [v respondsToSelector:@selector(expanded)]) return (ADIFCard *)v;
    return nil;
}
- (BOOL)cardOpen {
    ADIFCard *card = [self card];
    return card && ((BOOL (*)(id, SEL))objc_msgSend)(card, @selector(expanded));
}
- (BOOL)acceptsFirstResponder {
    return self.onClick != nil;  // a heading that opens its card; not a card being set up (Add Account's)
}
- (BOOL)canBecomeKeyView {  // a Tab stop with keyboard navigation on, as every control is (HIG, Keyboards: Full Keyboard Access)
    return self.onClick != nil && NSApp.isFullKeyboardAccessEnabled && !self.hiddenOrHasHiddenAncestor;
}
- (void)keyDown:(NSEvent *)event {
    unsigned short k = event.keyCode;
    NSEventModifierFlags mods = event.modifierFlags & (NSEventModifierFlagOption | NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagShift);
    ADIFCard *card = [self card];
    if (mods == NSEventModifierFlagOption && (k == 126 || k == 125)) {  // Option-Up, Option-Down
        if ([card conformsToProtocol:@protocol(ADIFDraggableCard)])
            [ADIFCardColumn move:(ADIFCard<ADIFDraggableCard> *)card by:k == 126 ? ADIFCardMoveUp : ADIFCardMoveDown];
    } else if (!mods && (k == 49 || k == 36 || k == 76)) {  // Space, Return, Enter
        if (self.onClick) self.onClick();
    } else if (!mods && k == 124 && ![self cardOpen]) {  // Right Arrow opens
        if (self.onClick) self.onClick();
    } else if (!mods && k == 123 && [self cardOpen]) {  // Left Arrow closes
        if (self.onClick) self.onClick();
    } else {
        [super keyDown:event];
    }
}
// The ring round the heading, drawn inside the bounds it gives (AppKit and Accessibility's zoom size the ring by them), as the
// Map's card heading draws its own.
- (NSRect)focusRingMaskBounds {
    return self.bounds;
}
- (void)drawFocusRingMask {
    [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 1, 1) xRadius:6 yRadius:6] fill];
}
- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    return YES;
}
- (void)mouseDown:(NSEvent *)event {
    _down = event.locationInWindow;
    _dragging = NO;
}
- (void)mouseDragged:(NSEvent *)event {
    if (!self.onDragBegin) return;
    NSPoint p = event.locationInWindow;
    if (!_dragging) {
        if (hypot(p.x - _down.x, p.y - _down.y) < 4) return;  // a click that wobbled, not a drag
        _dragging = YES;
        self.onDragBegin(_down);
    }
    if (self.onDragMove) self.onDragMove(event);
}
- (void)mouseUp:(NSEvent *)event {
    if (_dragging) {
        _dragging = NO;
        if (self.onDragEnd) self.onDragEnd();
    } else if (self.onClick) {
        self.onClick();
    }
}
- (NSMenu *)menuForEvent:(NSEvent *)event {
    return self.menuMaker ? self.menuMaker() : nil;
}
- (void)resetCursorRects {
    if (self.grip && !self.grip.hidden && self.onDragBegin)
        [self addCursorRect:NSInsetRect([self convertRect:self.grip.bounds fromView:self.grip], -4, -6) cursor:NSCursor.openHandCursor];
}
@end

@implementation ADIFCardGrip
- (NSView *)hitTest:(NSPoint)point {
    return nil;
}
- (BOOL)isAccessibilityElement {
    return NO;  // a picture of what dragging does; the card itself has the moves
}
@end

@implementation ADIFCardScrollView

- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    [self registerForDraggedTypes:@[ kCardPasteboardType ]];
    return self;
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)info {
    return [self.column draggingEntered:info];
}

- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)info {
    return [self.column draggingUpdated:info];
}

- (void)draggingExited:(id<NSDraggingInfo>)info {
    [self.column draggingExited:info];
}

- (void)draggingEnded:(id<NSDraggingInfo>)info {
    [self.column draggingEnded:info];
}

- (BOOL)wantsPeriodicDraggingUpdates {
    return NO;
}

- (BOOL)prepareForDragOperation:(id<NSDraggingInfo>)info {
    return [self.column prepareForDragOperation:info];
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)info {
    return [self.column performDragOperation:info];
}

@end

@implementation ADIFInsetBox {
    NSColor *_tint;
}

- (instancetype)initWithTint:(NSColor *)tint {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;
    _tint = tint;
    return self;
}

- (BOOL)isFlipped {
    return YES;
}

- (void)drawRect:(NSRect)dirty {
    bool dark = [[self.effectiveAppearance bestMatchFromAppearancesWithNames:@[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]]
        isEqualToString:NSAppearanceNameDarkAqua];
    NSColor *fill = _tint ? [_tint colorWithAlphaComponent:dark ? 0.14 : 0.10] : [NSColor.blackColor colorWithAlphaComponent:dark ? 0.16 : 0.025];
    [fill setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:6 yRadius:6] fill];
}

- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    self.needsDisplay = YES;
}

@end
