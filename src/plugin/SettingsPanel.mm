#import "SettingsPanel.h"
#import "Theme.h"
#import "Accordion.h"
#import "Night.h"
#import "L10n.h"

#import "Integrations.h"
#import "Lookup.h"
#import "Spots.h"
#import "Station.h"
#import "TqslCertificate.h"
#import "Uploads.h"
#import "ParkOutlines.h"
#import "Country.h"
#import "IotaGroups.h"
#import "LotwUsers.h"
#import "PotaParks.h"

#include "PluginHost.h"
#include "adif_geo.h"
#include "adif_profiles.h"
#include "adif_spec.h"

#include <algorithm>
#include <string>
#include <vector>
#import "ToolWindow.h"

// Flipped, so the sections start at the top of the scroll view.
@interface ADIFSettingsDocument : NSView
@end
@implementation ADIFSettingsDocument
- (BOOL)isFlipped {
    return YES;
}
@end

// A category's symbol in one colour, as System Settings draws its panes' icons.
// An account's state as Settings shows it: what the last action on it left.
typedef NS_ENUM(NSInteger, ADIFAccountState) {
    ADIFAccountNone,
    ADIFAccountSaved,
    ADIFAccountSignedIn,
    ADIFAccountSignInFailed,
    ADIFAccountTesting,
    ADIFAccountSaveFailed,
};

static NSImage *settingsGlyph(NSString *symbol, NSColor *colour, CGFloat pointSize) {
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

// A sidebar category: its symbol, its name (Station adds its callsign and grid under it) and a rounded
// highlight when it is the chosen one. It is still a button, so Tab, Space and VoiceOver work as they do for any button.
@interface ADIFSettingsNavButton : NSButton
@property(nonatomic, strong) NSImage *glyph, *chosenGlyph;  // the symbol in the text colour, and in white on the highlight
@property(nonatomic, copy) NSString *subtitle;              // a second line under the name; empty for none
@end
@implementation ADIFSettingsNavButton
- (void)setState:(NSControlStateValue)state {
    [super setState:state];
    [self setNeedsDisplay:YES];
}
- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    [self setNeedsDisplay:YES];
}
- (void)drawRect:(NSRect)dirtyRect {
    BOOL chosen = self.state == NSControlStateValueOn;
    NSRect pillRect = NSInsetRect(self.bounds, 0, 1);
    NSBezierPath *pill = [NSBezierPath bezierPathWithRoundedRect:pillRect xRadius:8 yRadius:8];
    if (chosen) {
        [NSColor.controlAccentColor setFill];
        [pill fill];
    }
    if (self.window.firstResponder == self) {  // the keyboard's focus ring
        [NSGraphicsContext saveGraphicsState];
        NSSetFocusRingStyle(NSFocusRingOnly);
        [pill fill];
        [NSGraphicsContext restoreGraphicsState];
    }
    NSImage *glyph = chosen ? self.chosenGlyph : self.glyph;
    NSRect glyphRect = NSMakeRect(NSMinX(pillRect) + 12, NSMidY(pillRect) - glyph.size.height / 2, glyph.size.width, glyph.size.height);
    [glyph drawInRect:glyphRect];
    NSDictionary *attributes = @{
        NSFontAttributeName : [NSFont systemFontOfSize:13 weight:NSFontWeightRegular],
        NSForegroundColorAttributeName : chosen ? NSColor.alternateSelectedControlTextColor : NSColor.labelColor
    };
    NSSize size = [self.title sizeWithAttributes:attributes];
    CGFloat x = NSMaxX(glyphRect) + 10;
    if (!self.subtitle.length) {
        [self.title drawAtPoint:NSMakePoint(x, NSMidY(pillRect) - size.height / 2) withAttributes:attributes];
        return;
    }
    NSDictionary *small = @{
        NSFontAttributeName : [NSFont systemFontOfSize:11],
        NSForegroundColorAttributeName : chosen ? [NSColor.alternateSelectedControlTextColor colorWithAlphaComponent:0.8] : NSColor.secondaryLabelColor
    };
    // The name's line is on top, the subtitle under it.
    CGFloat lines = size.height + [self.subtitle sizeWithAttributes:small].height;
    [self.title drawAtPoint:NSMakePoint(x, NSMidY(pillRect) + lines / 2 - size.height) withAttributes:attributes];
    [self.subtitle drawAtPoint:NSMakePoint(x, NSMidY(pillRect) - lines / 2) withAttributes:small];
}

// Drawn in the unflipped coordinates the lines above assume, whatever the view it sits in.
- (BOOL)isFlipped {
    return NO;
}
@end

// A group of settings: a rounded card with a faint fill and a hairline edge, as System Settings groups its rows.
@interface ADIFSettingsCard : NSView
@end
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

// A service in Add Account: the whole card is one button (a click, Space or Return, VoiceOver's press).
@interface ADIFChoiceCard : ADIFSettingsCard
@property(nonatomic, copy) void (^onPress)(void);
@property(nonatomic, copy) NSString *searchText;  // what the search field matches: name, line, capabilities
@property(nonatomic, weak) NSView *heading;      // its group's heading, hidden when the search leaves the group empty
- (void)performClick:(id)sender;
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

// An account card while it is dragged: a picture of it, lifted off the list (a shadow, an accent edge),
// following the pointer. The card itself stays in the list as the gap it will drop into.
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

// A group's status in its heading: a capsule, green when what it covers is set up or on, faint otherwise.
@interface ADIFStatusPill : NSTextField
@property(nonatomic) BOOL positive;
@property(nonatomic) BOOL failed;  // a problem, in red; takes precedence over positive
+ (instancetype)pill;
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

// A function an account's service does in ADIF Lint (Upload, Download, Confirmations...), as a pill with its symbol: neutral
// when it is ready, green when it is in use (Look up's account), orange when something it needs is missing, faint when
// the account is off. Its tooltip says where ADIF Lint does it, and what is missing.
typedef NS_ENUM(NSInteger, ADIFCapabilityState) {
    ADIFCapabilityReady,
    ADIFCapabilityActive,
    ADIFCapabilityNeeds,
    ADIFCapabilityOff,
};
@interface ADIFCapabilityPill : NSView
@property(nonatomic, copy) NSString *title, *symbol;
@property(nonatomic) ADIFCapabilityState state;
@property(nonatomic) uint32_t capability;  // adif::integrations::Capability
+ (instancetype)pillWithTitle:(NSString *)title symbol:(NSString *)symbol;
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

// The i beside a card's explanation: its details (credits, licence, sources, instructions) show when the pointer rests on it,
// and stay open when it is clicked, until clicked again.
@interface ADIFInfoButton : NSButton <NSPopoverDelegate>
@property(nonatomic, copy) NSString *details;
+ (instancetype)infoWithDetails:(NSString *)details;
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

// A region's outline, drawn to fit its box with its proportions kept.
@interface ADIFOutlineView : NSView
@property(nonatomic, strong) NSBezierPath *outline;
@end
@implementation ADIFOutlineView
- (void)drawRect:(NSRect)dirtyRect {
    if (!self.outline) return;
    NSRect box = self.outline.bounds;
    if (NSWidth(box) <= 0 || NSHeight(box) <= 0) return;
    NSRect area = NSInsetRect(self.bounds, 2, 2);
    CGFloat scale = MIN(NSWidth(area) / NSWidth(box), NSHeight(area) / NSHeight(box));
    NSAffineTransform *fit = [NSAffineTransform transform];
    [fit translateXBy:NSMinX(area) + (NSWidth(area) - NSWidth(box) * scale) / 2 yBy:NSMinY(area) + (NSHeight(area) - NSHeight(box) * scale) / 2];
    [fit scaleBy:scale];
    [fit translateXBy:-NSMinX(box) yBy:-NSMinY(box)];
    NSBezierPath *shape = [fit transformBezierPath:self.outline];
    NSColor *accent = NSColor.controlAccentColor;
    [[accent colorWithAlphaComponent:0.22] setFill];
    [shape fill];
    shape.lineWidth = 1.5;
    [accent setStroke];
    [shape stroke];
}
@end

// A Remove button that knows which downloaded area (a POTA location, a Map region) its card is for.
@interface ADIFAreaButton : NSButton
@property(nonatomic, copy) NSString *area;
@end
@implementation ADIFAreaButton
@end

@class ADIFAccountCard, ADIFProfileCard;

static NSStackView *field(NSString *label, NSView *control);
static NSString *colon(NSString *label);

// A DX cluster node's settings, in Settings (Configure) and in Add Spot Source: its name, its host and port (a list of known
// nodes, or typed), the login, the commands sent after logging in (with ones its software documents to insert), and
// whether to leave out skimmer spots. Identifiers: <prefix>.nodeName, .node, .login, .commands, .insert, .noSkimmer.
@interface ADIFNodeForm : NSObject
- (instancetype)initWithPrefix:(NSString *)prefix;
@property(nonatomic, readonly) NSView *view;
@property(nonatomic, readonly) NSComboBox *nodeBox;
- (void)load:(const spotfeeds::ClusterNode &)node;
- (spotfeeds::ClusterNode)node;  // id and switch left for the caller
@end

@implementation ADIFNodeForm {
    NSStackView *_view;
    NSTextField *_name, *_login, *_commands;
    NSPopUpButton *_insert;
    NSButton *_noSkimmer;
}

- (instancetype)initWithPrefix:(NSString *)prefix {
    if (!(self = [super init])) return nil;
    _name = [NSTextField textFieldWithString:@""];
    _name.placeholderString = T(@"the node's call, or a name of your own");
    _name.identifier = [prefix stringByAppendingString:@".nodeName"];
    _nodeBox = [[NSComboBox alloc] initWithFrame:NSZeroRect];
    _nodeBox.placeholderString = T(@"host:port");
    _nodeBox.identifier = [prefix stringByAppendingString:@".node"];
    _nodeBox.numberOfVisibleItems = 14;
    NSMutableArray *tips = [NSMutableArray array];
    for (size_t i = 0; i < spotfeeds::kNodeCount; ++i) {
        const spotfeeds::Node &n = spotfeeds::kNodes[i];
        NSString *node = [NSString stringWithFormat:@"%s:%d", n.host, n.port];
        [_nodeBox addItemWithObjectValue:node];
        [tips addObject:[NSString stringWithFormat:@"%@ (%s, %s): %@", node, n.call, n.software, T(@(n.note))]];
    }
    _nodeBox.toolTip = [tips componentsJoinedByString:@"\n"];
    _login = [NSTextField textFieldWithString:@""];
    _login.placeholderString = T(@"your callsign (Your Station)");
    _login.identifier = [prefix stringByAppendingString:@".login"];
    _commands = [NSTextField textFieldWithString:@""];
    _commands.placeholderString = T(@"optional, e.g. set/skimmer");
    _commands.toolTip = T(@"Commands to send after logging in, \";\" between them; they're the node's own (see its help)");
    _commands.identifier = [prefix stringByAppendingString:@".commands"];
    // Commands to choose spots, as each software documents them.
    _insert = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES];
    [_insert addItemWithTitle:T(@"Insert Command")];
    for (size_t i = 0; i < spotfeeds::kNodeCommandCount; ++i) {
        const spotfeeds::NodeCommand &c = spotfeeds::kNodeCommands[i];
        [_insert addItemWithTitle:[NSString stringWithFormat:@"%s: %s (%@)", c.software, c.command, T(@(c.what))]];
        _insert.lastItem.representedObject = @(c.command);
    }
    _insert.target = self;
    _insert.action = @selector(insertCommand:);
    _insert.identifier = [prefix stringByAppendingString:@".insert"];
    _insert.toolTip = T(@"Commands the node's software documents for choosing its spots (CC Cluster from NG3K's list; DXSpider from its command "
                        @"reference). Use the ones for your node's software: its card in the list says which.");
    _noSkimmer = [ADIFWrappingCheckbox boxWithTitle:@"Leave out skimmer spots (a spotter ending -#, as the Reverse Beacon Network's are)" target:nil action:nil];
    _noSkimmer.identifier = [prefix stringByAppendingString:@".noSkimmer"];
    // The menu stays narrow (its items are long): the commands field has the room.
    [_insert.widthAnchor constraintEqualToConstant:150].active = YES;
    [_insert setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    [_commands setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSStackView *commandsRow = [NSStackView stackViewWithViews:@[ _commands, _insert ]];
    commandsRow.spacing = 6;
    _view = [NSStackView stackViewWithViews:@[ field(colon(T(@"Name")), _name), field(colon(T(@"Node")), _nodeBox), field(colon(T(@"Login")), _login),
                                               field(colon(T(@"Then send")), commandsRow), _noSkimmer ]];
    _view.orientation = NSUserInterfaceLayoutOrientationVertical;
    _view.alignment = NSLayoutAttributeLeading;
    _view.spacing = 8;
    for (NSView *v in _view.arrangedSubviews) [v.widthAnchor constraintEqualToAnchor:_view.widthAnchor].active = YES;
    return self;
}

- (NSView *)view {
    return _view;
}

- (void)insertCommand:(NSPopUpButton *)sender {
    NSString *cmd = sender.selectedItem.representedObject;
    if (!cmd.length) return;
    NSString *now = [_commands.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    _commands.stringValue = now.length ? [now stringByAppendingFormat:@"; %@", cmd] : cmd;
}

- (void)load:(const spotfeeds::ClusterNode &)n {
    _name.stringValue = ADIFString(n.name);
    _nodeBox.stringValue = n.host.empty() ? @"" : [NSString stringWithFormat:@"%s:%d", n.host.c_str(), n.port];
    _login.stringValue = ADIFString(n.login);
    _commands.stringValue = ADIFString(n.commands);
    _noSkimmer.state = n.noSkimmer ? NSControlStateValueOn : NSControlStateValueOff;
}

- (spotfeeds::ClusterNode)node {
    spotfeeds::ClusterNode n;
    auto trimmed = ^(NSString *s) { return ADIFStd([s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]); };
    // "host:port", or a host alone (telnet's own port, 23).
    std::string node = trimmed(_nodeBox.stringValue);
    size_t colonAt = node.rfind(':');
    if (colonAt != std::string::npos && colonAt + 1 < node.size() && node.find_first_not_of("0123456789", colonAt + 1) == std::string::npos)
        n.host = node.substr(0, colonAt), n.port = std::atoi(node.c_str() + colonAt + 1);
    else
        n.host = node, n.port = node.empty() ? 0 : 23;
    n.name = trimmed(_name.stringValue);
    if (n.name.empty())  // a node from the list: its call
        for (size_t i = 0; i < spotfeeds::kNodeCount; ++i)
            if (adif::equalsNoCase(n.host, spotfeeds::kNodes[i].host) && n.port == spotfeeds::kNodes[i].port) n.name = spotfeeds::kNodes[i].call;
    n.login = trimmed(_login.stringValue);
    n.commands = trimmed(_commands.stringValue);
    n.noSkimmer = _noSkimmer.state == NSControlStateValueOn;
    return n;
}

@end

@interface ADIFSettingsPanel () <NSTextFieldDelegate, NSSearchFieldDelegate>
// Accounts: the cards' actions, and dragging one into place (points in the list's coordinates).
- (NSStackView *)listForCard:(ADIFAccountCard *)card;
- (void)accountCard:(ADIFAccountCard *)card beginDragAt:(NSPoint)point;
- (void)accountCard:(ADIFAccountCard *)card dragTo:(NSPoint)point event:(NSEvent *)event;
- (void)accountCardEndDrag:(ADIFAccountCard *)card;
- (void)accountCard:(ADIFAccountCard *)card movedBy:(NSInteger)steps;
- (void)accountCardDropped:(ADIFAccountCard *)card;
- (void)accountCardSave:(ADIFAccountCard *)card;
- (void)accountCardTest:(ADIFAccountCard *)card;
- (void)accountCardRemove:(ADIFAccountCard *)card;
- (void)accountCardCancel:(ADIFAccountCard *)card;
- (void)accountCardToggled:(ADIFAccountCard *)card on:(BOOL)on;
- (BOOL)addSheetIsDirect;
// Profiles: a card's actions.
- (void)profileCardSave:(ADIFProfileCard *)card;
- (void)profileCardRevert:(ADIFProfileCard *)card;
- (void)profileCardUse:(ADIFProfileCard *)card;
- (void)profileCardDuplicate:(ADIFProfileCard *)card;
- (void)profileCardRemove:(ADIFProfileCard *)card;
- (void)profileCard:(ADIFProfileCard *)card choseCertificate:(const adif::TqslCertificate *)chosen ask:(BOOL)ask;
- (void)profileCardForgetPassphrase:(ADIFProfileCard *)card call:(NSString *)call;
@end

// A status line: hidden while it has nothing to say, so an empty one leaves no gap in its card.
@interface ADIFStatusLine : NSTextField
@end
@implementation ADIFStatusLine
- (void)setStringValue:(NSString *)value {
    [super setStringValue:value ?: @""];
    self.hidden = self.stringValue.length == 0;
}
@end

// An account's card: a summary (its service, the account's name, its pills and switch) that opens to its credentials and
// actions. Dragging its heading moves it in the list. An account being set up is a card of its own in Add Account, open,
// until it is saved.
@interface ADIFAccountCard : ADIFSettingsCard <NSTextFieldDelegate>
@property(nonatomic, readonly) const integrations::Integration *integration;
@property(nonatomic, copy) NSString *label;  // a logbook's callsign for a per-logbook integration; empty for the first account
@property(nonatomic) BOOL isNew;             // an account being set up, not saved yet
@property(nonatomic, readonly) BOOL inSheet; // set up in Add Account: no switch, handle or chevron
@property(nonatomic) BOOL lookup;            // Look up uses it: the first callbook that is on
@property(nonatomic) BOOL placeholder;       // dragged: its place in the list, drawn as a gap
@property(nonatomic, readonly) BOOL expanded;
@property(nonatomic) ADIFAccountState state;
@property(nonatomic) NSUInteger testGeneration;
@property(nonatomic, copy) NSString *note;   // what the last sign-in or save said: the failure line and the pill's tooltip
@property(nonatomic, weak) ADIFSettingsPanel *owner;
- (instancetype)initWithIntegration:(const integrations::Integration *)integration
                              label:(NSString *)label
                              isNew:(BOOL)isNew
                            inSheet:(BOOL)inSheet
                              owner:(ADIFSettingsPanel *)owner;
- (std::string)integrationId;
- (NSString *)storeLabel;   // the label, or nil for the first account
- (void)refreshFromStore;   // the pills, toggle, buttons and placeholders, from what is saved
- (void)reloadFields;       // the saved username, and a blank password: the saved password is never shown
- (void)setExpanded:(BOOL)expanded;
- (void)focusFirstField;
- (NSString *)typedUser;
- (NSString *)typedSecret;
- (NSString *)typedLabel;   // a new account's logbook callsign, uppercased; empty when none is asked for
@end

// A station profile's card on the Profiles page: its name and callsign, pills for what it is used for, and, opened, its
// station fields, Station Facts, LoTW signing and logbook accounts, kept when Save is pressed.
@interface ADIFProfileCard : ADIFSettingsCard <NSTextFieldDelegate, NSComboBoxDelegate>
@property(nonatomic, copy) NSString *profileName;  // as saved: the profile the card edits
@property(nonatomic, weak) ADIFSettingsPanel *owner;
@property(nonatomic, readonly) BOOL expanded;
- (instancetype)initWithProfile:(const adif::StationProfile &)profile owner:(ADIFSettingsPanel *)owner;
- (void)loadProfile:(const adif::StationProfile &)profile chosen:(BOOL)chosen;  // its fields and pills, as saved
// The profile with the card's fields laid on it; NO, with *problem and the field to fix, when one can't be kept.
- (BOOL)apply:(adif::StationProfile *)profile problem:(NSString **)problem field:(NSView **)field;
- (BOOL)edited;  // a field differs from what is saved
- (void)refreshAccounts;  // the logbook accounts to choose from
- (void)setExpanded:(BOOL)expanded;
- (void)showFacts;        // opened at its Station Facts
- (void)focusName;
- (void)setStatus:(NSString *)text failed:(BOOL)failed;
@end

@implementation ADIFSettingsPanel {
    NSMutableDictionary<NSString *, NSStackView *> *_groups;
    NSMutableDictionary<NSString *, NSStackView *> *_groupBodies, *_groupHeaders;
    NSMutableDictionary<NSString *, NSTextField *> *_groupSummaries;
    NSMutableDictionary<NSString *, NSStackView *> *_taken;  // a section's controls, in their panel
    NSMutableDictionary<NSString *, NSView *> *_away;        // in its place here: where they are
    NSMutableDictionary<NSString *, NSStackView *> *_categoryPages;
    NSMutableDictionary<NSString *, NSButton *> *_categoryButtons;
    NSMutableDictionary<NSString *, NSString *> *_categoryDescriptions;
    NSArray<NSString *> *_categoryKeys;
    NSArray<NSString *> *_categoryTitles;
    NSString *_selectedCategory;
    NSSearchField *_searchField;
    NSTextField *_searchFeedback, *_categoryTitle, *_categoryDescription;
    NSImageView *_categoryIcon;
    NSArray<NSImage *> *_categoryIcons;
    NSScrollView *_settingsScroll;
    NSView *_settingsDocument;
    NSStackView *_accountList;                                          // the account cards, in their order
    NSTextField *_accountEmpty, *_accountProblem;
    NSButton *_addAccount;
    NSMutableDictionary<NSString *, ADIFAccountCard *> *_accountCards;  // the saved accounts, by integration and label
    ADIFAccountCard *_pendingAccount;                                   // an account being set up in Add Account: not saved yet
    // Add Account: a sheet with the services to choose from, then the chosen one's credentials.
    NSWindow *_addSheet;
    NSView *_addChooser, *_addForm;
    NSStackView *_addChoices, *_addFormStack;
    NSSearchField *_addSearch;
    NSTextField *_addNone;
    NSMutableArray<ADIFChoiceCard *> *_addCards;
    NSMutableArray<NSView *> *_addHeadings;  // a heading per group of services, hidden when the search leaves it empty
    BOOL _addDirect;                         // opened at one service's form (Settings opened for it): Back closes it
    // An account card being dragged: its picture above the list, where it was grabbed, and whether it was open.
    ADIFAccountCard *_dragCard;
    ADIFDragGhost *_dragGhost;
    NSPoint _dragGrab;
    BOOL _dragWasExpanded;
    // Profiles: a card for each station profile.
    NSStackView *_profileList;
    NSMutableArray<ADIFProfileCard *> *_profileCards;
    NSTextField *_profilesEmpty, *_profilesStatus;
    id _accountsObserver;
    NSTextField *_countryStatus;
    NSButton *_countryUpdate, *_lotwUpdate;
    NSTextField *_lotwStatus, *_iotaStatus, *_potaStatus;
    NSButton *_iotaUpdate, *_potaUpdate;
    BOOL _countryBusy, _lotwBusy, _iotaBusy, _potaBusy;  // a download started here, until its result comes back
    NSString *_outlinesBusy;                             // the POTA location whose outlines are downloading
    NSSwitch *_checkOnOpen;
    NSTextField *_detailWhat;                            // what the detail level chosen holds
    NSArray<NSString *> *_detailWhats;                   // each level's, from Basic
    NSTextField *_welcome, *_stationCall, *_stationGrid, *_logsFolder, *_stationStatus;
    NSArray<NSSwitch *> *_editorBoxes;
    NSSwitch *_adxSwitch;
    NSStackView *_adxGroup;
    NSSwitch *_offline;
    NSPopUpButton *_language;
    NSPopUpButton *_adifVersion;
    NSStackView *_spotsView;
    NSSwitch *_spotsSpothole, *_spotsPsk, *_spotsClubsota, *_spotsHrdlog;  // the sources' switches (the nodes' are below)
    NSMutableDictionary<NSString *, NSSwitch *> *_spotsNodeSwitches;    // each node's, by its id
    NSStackView *_spotsListPage;                                    // the help and the cards
    NSStackView *_spotsCards;                                       // a card a source, rebuilt by rebuildSpotCards
    NSButton *_spotsAdd;                                            // Add... in the heading
    NSMutableDictionary<NSString *, NSStackView *> *_spotsPages;   // one source's settings, by key
    NSMutableDictionary<NSString *, NSArray<ADIFCapabilityPill *> *> *_spotsPills;  // what each source does, and whether it can now
    NSMutableDictionary<NSString *, NSTextField *> *_spotsCardStatus;  // each card's line: what it is doing
    NSButton *_spotsSpotholePrograms, *_spotsSpotholeDx;
    ADIFNodeForm *_spotsNodeForm;                                   // the node page's form (Configure loads it)
    NSString *_spotsEditing;                                        // the id of the node on that page
    NSTextField *_spotsNodeStatus;
    NSPopUpButton *_spotsClubsotaWhich;
    NSButton *_spotsClubsotaRemove;
    NSWindow *_spotsAddSheet;                                       // Add Spot Source
    ADIFNodeForm *_spotsAddForm;
    NSView *_spotsAddChooser, *_spotsAddFormView;
    NSTextField *_spotsAddProblem;
    NSTextField *_spotsEmail, *_spotsStatus;
    NSPopUpButton *_spotsPskQuery;
    NSTextField *_spotsPskArea;
    NSComboBox *_outlinesLocation;
    NSButton *_outlinesDownload;
    NSSwitch *_outlinesOn;
    NSStackView *_outlinesCards;  // a card for each location downloaded
    NSTextField *_outlinesNone, *_outlinesStatus, *_outlinesSummary;
    NSTextField *_spotsPskCall;
    id _spotsObserver;
    NSPopUpButton *_detailRegion;
    NSStackView *_detailRegionCards, *_outlinesGroup, *_adifVersionGroup;  // the region cards; the POTA outlines and ADIF version cards
    NSSegmentedControl *_detailLevel;
    NSArray<NSNumber *> *_detailZooms;  // each segment's zoom, Basic first
    NSButton *_detailCheck, *_detailDownload, *_detailStop;
    NSTextField *_detailStatus, *_detailNone;
}

// A settings group has a persistent heading and a flat body; a push button goes in a row of its own size.
static NSStackView *sectionGroup(NSString *title, NSString *symbol, NSArray<NSView *> *views, NSString *identifier, BOOL card, NSView *control) {
    NSMutableArray<NSView *> *parts = [NSMutableArray array];
    for (NSView *v in views) {
        // A push button sits in a row of its own size, not stretched across the card; checkboxes and popups fill it.
        bool push = [v isKindOfClass:NSButton.class] && ![v isKindOfClass:ADIFWrappingCheckbox.class] && ![v isKindOfClass:NSPopUpButton.class];
        [parts addObject:push ? [ADIFWrapRow rowWithViews:@[ v ]] : v];
    }
    NSStackView *body = [[NSStackView alloc] initWithFrame:NSZeroRect];
    body.detachesHiddenViews = YES;
    body.translatesAutoresizingMaskIntoConstraints = NO;
    for (NSView *part in parts) [body addArrangedSubview:part];
    body.orientation = NSUserInterfaceLayoutOrientationVertical;
    body.alignment = NSLayoutAttributeLeading;
    body.spacing = 10;
    for (NSView *v in parts) {
        [v.widthAnchor constraintEqualToAnchor:body.widthAnchor].active = YES;
        [v setContentCompressionResistancePriority:200 forOrientation:NSLayoutConstraintOrientationHorizontal];  // the panel's width rules
    }
    NSTextField *heading = [NSTextField labelWithString:T(title)];
    heading.font = [NSFont systemFontOfSize:NSFont.systemFontSize + 1 weight:NSFontWeightSemibold];
    NSStackView *header = [[NSStackView alloc] initWithFrame:NSZeroRect];
    header.detachesHiddenViews = YES;
    header.translatesAutoresizingMaskIntoConstraints = NO;
    header.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    header.alignment = NSLayoutAttributeCenterY;
    header.spacing = 7;
    header.edgeInsets = NSEdgeInsetsMake(0, 0, 0, 4);  // keeps the status pill's trailing end inside the heading
    if (symbol.length) {
        NSImageView *icon = [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil] ?: [NSImage new]];
        icon.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:13 weight:NSFontWeightRegular];
        icon.contentTintColor = theme::faint();
        [icon.widthAnchor constraintEqualToConstant:18].active = YES;
        [header addView:icon inGravity:NSStackViewGravityLeading];
    }
    [heading setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    heading.lineBreakMode = NSLineBreakByTruncatingTail;
    [header addView:heading inGravity:NSStackViewGravityLeading];
    ADIFStatusPill *summary = [ADIFStatusPill pill];
    summary.font = theme::small();
    summary.textColor = theme::faint();
    summary.hidden = YES;
    summary.lineBreakMode = NSLineBreakByTruncatingTail;
    [header addView:summary inGravity:NSStackViewGravityTrailing];
    if (control) [header addView:control inGravity:NSStackViewGravityTrailing];  // a toggle, at the heading's trailing end

    // A card's settings sit in a rounded card, inset from its edges; a flat section has none.
    NSView *content = body;
    if (card) {
        ADIFSettingsCard *box = [[ADIFSettingsCard alloc] initWithFrame:NSZeroRect];
        box.translatesAutoresizingMaskIntoConstraints = NO;
        [box addSubview:body];
        [NSLayoutConstraint activateConstraints:@[
            [body.topAnchor constraintEqualToAnchor:box.topAnchor constant:12],
            [body.bottomAnchor constraintEqualToAnchor:box.bottomAnchor constant:-12],
            [body.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:14],
            [body.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-14],
        ]];
        content = box;
    }
    NSStackView *group = [[NSStackView alloc] initWithFrame:NSZeroRect];
    group.translatesAutoresizingMaskIntoConstraints = NO;
    [group addArrangedSubview:header];
    [group addArrangedSubview:content];
    group.detachesHiddenViews = YES;
    group.orientation = NSUserInterfaceLayoutOrientationVertical;
    group.alignment = NSLayoutAttributeLeading;
    group.spacing = 8;
    group.identifier = identifier;
    [header.widthAnchor constraintEqualToAnchor:group.widthAnchor].active = YES;
    [content.widthAnchor constraintEqualToAnchor:group.widthAnchor].active = YES;
    return group;
}

// A flat section: a heading, then its settings.
static NSStackView *sectionStack(NSString *title, NSString *symbol, NSArray<NSView *> *views, NSString *identifier) {
    return sectionGroup(title, symbol, views, identifier, NO, nil);
}

// "Callsign:" in the language in use (French puts a space before the colon).
static NSString *colon(NSString *label) { return TF(@"{label}:", @{@"label" : label}); }

// A field's name beside its control, as System Settings sets a row: the name leading, the control at the trailing
// edge at a steady width.
static NSStackView *field(NSString *label, NSView *control) {
    NSTextField *name = [NSTextField labelWithString:label];
    NSView *spacer = [NSView new];
    [spacer setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    [control.widthAnchor constraintEqualToConstant:260].active = YES;
    NSStackView *row = [NSStackView stackViewWithViews:@[ name, spacer, control ]];
    row.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    row.alignment = NSLayoutAttributeCenterY;
    row.spacing = 12;
    for (NSView *v in @[ name, control ]) [v setContentCompressionResistancePriority:200 forOrientation:NSLayoutConstraintOrientationHorizontal];
    return row;
}

// A setting's name at the leading edge and its switch at the trailing edge, as System Settings sets a toggle row.
static NSStackView *toggleRow(NSString *label, NSSwitch *toggle) {
    NSTextField *name = [NSTextField wrappingLabelWithString:label];
    NSView *spacer = [NSView new];
    [spacer setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSStackView *row = [NSStackView stackViewWithViews:@[ name, spacer, toggle ]];
    row.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    row.alignment = NSLayoutAttributeCenterY;
    row.spacing = 12;
    [name setContentCompressionResistancePriority:200 forOrientation:NSLayoutConstraintOrientationHorizontal];
    return row;
}

// A hairline between a page's sections.
static NSBox *settingsRule() {
    NSBox *rule = [NSBox new];
    rule.boxType = NSBoxSeparator;
    rule.translatesAutoresizingMaskIntoConstraints = NO;
    return rule;
}

static NSTextField *wrapping(NSString *text, CGFloat size, NSColor *color) {
    NSTextField *t = text.length ? [NSTextField wrappingLabelWithString:T(text)] : [ADIFStatusLine wrappingLabelWithString:@""];
    t.hidden = text.length == 0;
    t.font = [NSFont systemFontOfSize:size];
    t.textColor = color;
    [t setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    return t;
}

// A card's explanation label, with an i beside it for the details (credits, licence, sources, instructions).
static NSView *explainedLabel(NSTextField *t, NSString *details) {
    if (!details.length) return t;
    NSStackView *row = [NSStackView stackViewWithViews:@[ t, [ADIFInfoButton infoWithDetails:details] ]];
    row.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    row.alignment = NSLayoutAttributeTop;
    row.spacing = 8;
    return row;
}

// A card's explanation: what its settings are for, and an i beside it for the details.
static NSView *explained(NSString *text, NSString *details) {
    return explainedLabel(wrapping(text, NSFont.smallSystemFontSize, theme::faint()), details);
}




// A downloaded area as a card: its name and status pill (the pill at the heading's trailing edge), its summary, and a footnote
// along the bottom with Remove at the lower right. A graphic, when given, sits at the leading edge, centred on the card's height.
static ADIFSettingsCard *areaCard(NSString *name, NSString *status, BOOL positive, NSString *summary, NSString *details,
                                  NSString *footnote, NSView *graphic, NSButton *remove) {
    NSTextField *title = [NSTextField labelWithString:name];
    title.font = [NSFont systemFontOfSize:NSFont.systemFontSize weight:NSFontWeightSemibold];
    title.lineBreakMode = NSLineBreakByTruncatingTail;
    ADIFStatusPill *pill = [ADIFStatusPill pill];
    pill.stringValue = status;
    [pill setPositive:positive];
    NSStackView *heading = [[NSStackView alloc] initWithFrame:NSZeroRect];
    heading.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    heading.alignment = NSLayoutAttributeCenterY;
    heading.spacing = 6;
    heading.detachesHiddenViews = YES;
    [heading addView:title inGravity:NSStackViewGravityLeading];
    if (details.length) [heading addView:[ADIFInfoButton infoWithDetails:details] inGravity:NSStackViewGravityLeading];
    [heading addView:pill inGravity:NSStackViewGravityTrailing];

    NSTextField *text = [NSTextField wrappingLabelWithString:summary ?: @""];
    text.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
    text.textColor = theme::faint();
    text.hidden = summary.length == 0;

    NSTextField *foot = [NSTextField labelWithString:footnote ?: @""];
    foot.font = [NSFont systemFontOfSize:10];
    foot.textColor = NSColor.tertiaryLabelColor;
    foot.lineBreakMode = NSLineBreakByTruncatingTail;
    foot.hidden = footnote.length == 0;
    NSStackView *footer = [[NSStackView alloc] initWithFrame:NSZeroRect];
    footer.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    footer.alignment = NSLayoutAttributeCenterY;
    footer.spacing = 8;
    footer.detachesHiddenViews = YES;
    [footer addView:foot inGravity:NSStackViewGravityLeading];
    if (remove) [footer addView:remove inGravity:NSStackViewGravityTrailing];
    footer.hidden = footnote.length == 0 && !remove;

    NSStackView *column = [NSStackView stackViewWithViews:@[ heading, text, footer ]];
    column.orientation = NSUserInterfaceLayoutOrientationVertical;
    column.alignment = NSLayoutAttributeLeading;
    column.spacing = 6;
    column.detachesHiddenViews = YES;
    column.translatesAutoresizingMaskIntoConstraints = NO;

    ADIFSettingsCard *card = [[ADIFSettingsCard alloc] initWithFrame:NSZeroRect];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:column];
    NSMutableArray<NSLayoutConstraint *> *constraints = [NSMutableArray arrayWithArray:@[
        [column.topAnchor constraintEqualToAnchor:card.topAnchor constant:12],
        [column.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-12],
        [column.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
    ]];
    if (graphic) {
        graphic.translatesAutoresizingMaskIntoConstraints = NO;
        [card addSubview:graphic];
        [constraints addObjectsFromArray:@[
            [graphic.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
            [graphic.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
            [graphic.widthAnchor constraintEqualToConstant:104],
            [graphic.heightAnchor constraintEqualToConstant:80],
            [column.leadingAnchor constraintEqualToAnchor:graphic.trailingAnchor constant:14],
            [card.heightAnchor constraintGreaterThanOrEqualToConstant:104],
        ]];
    } else {
        [constraints addObject:[column.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14]];
    }
    [NSLayoutConstraint activateConstraints:constraints];
    for (NSView *v in @[ heading, text, footer ]) [v.widthAnchor constraintEqualToAnchor:column.widthAnchor].active = YES;
    return card;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _accountCards = [NSMutableDictionary dictionary];
    _profileCards = [NSMutableArray array];
    _groups = [NSMutableDictionary dictionary];
    _groupBodies = [NSMutableDictionary dictionary];
    _groupHeaders = [NSMutableDictionary dictionary];
    _groupSummaries = [NSMutableDictionary dictionary];
    _categoryPages = [NSMutableDictionary dictionary];
    _categoryButtons = [NSMutableDictionary dictionary];
    _categoryDescriptions = [NSMutableDictionary dictionary];

    _welcome = wrapping(@"Welcome to ADIF Lint. Enter your callsign and grid in Your Station: New QSO and the exports use them for "
                        @"a log that doesn't have them yet. Accounts for QRZ.com, LoTW, eQSL and Club Log are further "
                        @"down, when you want them.",
                        NSFont.systemFontSize, NSColor.labelColor);
    _welcome.hidden = YES;
    _welcome.identifier = @"settings.welcome";

    NSArray<NSStackView *> *primaryGroups = @[ [self stationSection], [self editorSection], [self languageSection], [self offlineSection],
                                                [self keyboardSection], [self countrySection], [self lotwSection], [self potaSection],
                                                [self iotaSection], [self mapDetailSection], [self spotsSection] ];
    for (NSStackView *group in primaryGroups) [self registerGroup:group];
    [self registerGroup:_outlinesGroup];
    [self registerGroup:_adifVersionGroup];
    [self registerGroup:_adxGroup];

    NSStackView *accountsGroup = [self accountsSection];
    [self registerGroup:accountsGroup];
    NSStackView *profilesGroup = [self profilesSection];
    [self registerGroup:profilesGroup];

    _categoryKeys = @[ @"station", @"profiles", @"editor", @"accounts", @"data", @"pota", @"map", @"spot-sources", @"application" ];
    _categoryTitles = @[ N(@"Station"), N(@"Profiles"), N(@"Editor"), N(@"Accounts"), N(@"Data"), N(@"POTA"), N(@"Map"), N(@"Spot Sources"),
                         N(@"Application") ];
    NSMutableArray<NSView *> *pagesInOrder = [NSMutableArray array];
    NSArray<NSString *> *descriptions = @[
        N(@"Station identity, callsign, grid square and logs folder."),
        N(@"Station profiles for the places, rigs and callsigns you operate from, with each one's LoTW signing and logbook accounts."),
        N(@"Validation, syntax highlighting, autocomplete and ADIF compatibility."),
        N(@"Accounts for the online services ADIF Lint looks up and uploads to."),
        N(@"Country data, LoTW users and IOTA groups."),
        N(@"POTA parks and their outlines for the Map."),
        N(@"Map detail puts streets, buildings and place names on the Map when you zoom in. Download the regions you log from or "
          @"activate: each is kept on this Mac, so the Map draws it fast and without a network connection. Choose a level of detail; "
          @"more detail means a bigger download."),
        N(@"Where spots come from: SpotHole, PSKReporter, DX cluster nodes and ClubsOTA; and where yours are posted."),
        N(@"Language, Offline Mode and keyboard shortcuts.")
    ];
    NSArray<NSArray<NSView *> *> *content = @[
        @[ _welcome, _groups[@"settings.station"] ],
        @[ profilesGroup ],
        @[ _groups[@"settings.editor"], _adxGroup, _adifVersionGroup ],
        @[ accountsGroup ],
        @[ _groups[@"settings.country"], _groups[@"settings.lotwusers"], _groups[@"settings.iota"] ],
        @[ _groups[@"settings.pota"], _outlinesGroup ],
        @[ _groups[@"settings.mapdetail"], _detailRegionCards ],
        @[ _groups[@"settings.spots"] ],
        @[ _groups[@"settings.offline"], _groups[@"settings.language"], _groups[@"settings.keyboard"] ]
    ];

    NSView *root = [[ADIFSettingsDocument alloc] initWithFrame:NSZeroRect];
    root.identifier = @"settings";
    [root.widthAnchor constraintGreaterThanOrEqualToConstant:640].active = YES;
    [root.heightAnchor constraintGreaterThanOrEqualToConstant:420].active = YES;
    NSStackView *sidebar = [NSStackView stackViewWithViews:@[]];
    sidebar.identifier = @"settings.sidebar";
    sidebar.orientation = NSUserInterfaceLayoutOrientationVertical;
    sidebar.detachesHiddenViews = YES;
    sidebar.alignment = NSLayoutAttributeLeading;
    sidebar.spacing = 4;
    sidebar.edgeInsets = NSEdgeInsetsMake(16, 14, 14, 12);
    sidebar.translatesAutoresizingMaskIntoConstraints = NO;
    // The search field is in the window's title bar (ADIFLint.mm), at the top right, as in System Settings.
    _searchField = [[NSSearchField alloc] initWithFrame:NSZeroRect];
    _searchField.translatesAutoresizingMaskIntoConstraints = NO;
    _searchField.placeholderString = T(@"Search Settings");
    _searchField.identifier = @"settings.search";
    _searchField.delegate = self;
    _searchField.target = self;
    _searchField.action = @selector(searchSettings:);
    NSLayoutConstraint *searchWidth = [_searchField.widthAnchor constraintEqualToConstant:220];
    searchWidth.priority = 750;  // the title bar's box gives the field its width; this is its preferred one
    searchWidth.active = YES;
    _searchFeedback = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _searchFeedback.translatesAutoresizingMaskIntoConstraints = NO;
    _searchFeedback.identifier = @"settings.search.feedback";

    // Each category's symbol, as in System Settings' sidebar; its page heading shows it large in the accent colour.
    NSArray<NSString *> *symbols = @[
        @"antenna.radiowaves.left.and.right", @"rectangle.stack.person.crop", @"square.and.pencil", @"key", @"cylinder.split.1x2", @"leaf",
        @"map", @"dot.radiowaves.left.and.right", @"slider.horizontal.3"
    ];
    NSMutableArray<NSImage *> *icons = [NSMutableArray array];
    for (NSUInteger i = 0; i < symbols.count; ++i) [icons addObject:settingsGlyph(symbols[i], NSColor.controlAccentColor, 30)];
    _categoryIcons = icons;

    for (NSUInteger i = 0; i < _categoryKeys.count; ++i) {
        NSString *key = _categoryKeys[i], *title = _categoryTitles[i];
        ADIFSettingsNavButton *button = [[ADIFSettingsNavButton alloc] initWithFrame:NSZeroRect];
        button.title = T(title);
        button.target = self;
        button.action = @selector(categorySelected:);
        button.buttonType = NSButtonTypeToggle;
        button.bordered = NO;
        button.glyph = settingsGlyph(symbols[i], NSColor.labelColor, 17);
        button.chosenGlyph = settingsGlyph(symbols[i], NSColor.alternateSelectedControlTextColor, 17);
        button.translatesAutoresizingMaskIntoConstraints = NO;
        button.identifier = [@"settings.nav." stringByAppendingString:key];
        button.accessibilityLabel = T(title);
        button.tag = (NSInteger)i;
        [sidebar addArrangedSubview:button];
        [button.widthAnchor constraintEqualToAnchor:sidebar.widthAnchor constant:-26].active = YES;
        [button.heightAnchor constraintEqualToConstant:[key isEqualToString:@"station"] ? 46 : 34].active = YES;
        _categoryButtons[key] = button;

        NSStackView *page = [[NSStackView alloc] initWithFrame:NSZeroRect];
        page.detachesHiddenViews = YES;
        page.translatesAutoresizingMaskIntoConstraints = NO;
        for (NSView *section in content[i]) {
            if (page.arrangedSubviews.count) [page addArrangedSubview:settingsRule()];
            [page addArrangedSubview:section];
        }
        page.orientation = NSUserInterfaceLayoutOrientationVertical;
        page.alignment = NSLayoutAttributeLeading;
        page.spacing = 18;
        page.identifier = [@"settings.page." stringByAppendingString:key];
        for (NSView *section in page.arrangedSubviews)
            [section.widthAnchor constraintEqualToAnchor:page.widthAnchor].active = YES;
        page.hidden = YES;
        _categoryPages[key] = page;
        [pagesInOrder addObject:page];
    }

    [sidebar addArrangedSubview:_searchFeedback];
    [_searchFeedback.widthAnchor constraintEqualToAnchor:sidebar.widthAnchor constant:-26].active = YES;

    NSStackView *main = [NSStackView stackViewWithViews:@[]];
    main.orientation = NSUserInterfaceLayoutOrientationVertical;
    main.detachesHiddenViews = YES;
    main.alignment = NSLayoutAttributeLeading;
    main.spacing = 14;
    main.edgeInsets = NSEdgeInsetsMake(18, 18, 16, 18);
    main.translatesAutoresizingMaskIntoConstraints = NO;
    // The page's heading: its large icon, then its name and a line about it.
    _categoryIcon = [NSImageView imageViewWithImage:_categoryIcons.firstObject];
    [_categoryIcon.widthAnchor constraintEqualToConstant:32].active = YES;
    [_categoryIcon.heightAnchor constraintEqualToConstant:32].active = YES;
    _categoryTitle = [NSTextField labelWithString:@""];
    _categoryTitle.font = [NSFont systemFontOfSize:24 weight:NSFontWeightBold];
    _categoryDescription = wrapping(@"", NSFont.systemFontSize, theme::faint());
    NSStackView *titles = [NSStackView stackViewWithViews:@[ _categoryTitle, _categoryDescription ]];
    titles.orientation = NSUserInterfaceLayoutOrientationVertical;
    titles.alignment = NSLayoutAttributeLeading;
    titles.spacing = 3;
    titles.detachesHiddenViews = YES;
    NSStackView *heading = [NSStackView stackViewWithViews:@[ _categoryIcon, titles ]];
    heading.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    heading.alignment = NSLayoutAttributeTop;
    heading.spacing = 14;
    [main addArrangedSubview:heading];
    _categoryDescription.hidden = NO;
    [_categoryDescription.widthAnchor constraintEqualToAnchor:main.widthAnchor constant:-(36 + 58)].active = YES;

    _settingsScroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    _settingsScroll.hasVerticalScroller = YES;
    _settingsScroll.autohidesScrollers = YES;
    _settingsScroll.drawsBackground = NO;
    _settingsScroll.borderType = NSNoBorder;
    _settingsScroll.translatesAutoresizingMaskIntoConstraints = NO;
    ADIFSettingsDocument *document = [[ADIFSettingsDocument alloc] initWithFrame:NSZeroRect];
    document.translatesAutoresizingMaskIntoConstraints = NO;
    _settingsDocument = document;
    NSStackView *pages = [[NSStackView alloc] initWithFrame:NSZeroRect];
    pages.orientation = NSUserInterfaceLayoutOrientationVertical;
    pages.alignment = NSLayoutAttributeLeading;
    pages.spacing = 0;
    pages.detachesHiddenViews = YES;
    pages.identifier = @"settings.pages";
    pages.translatesAutoresizingMaskIntoConstraints = NO;
    for (NSView *page in pagesInOrder) [pages addArrangedSubview:page];
    [document addSubview:pages];
    for (NSView *page in pages.arrangedSubviews)
        [page.widthAnchor constraintEqualToAnchor:pages.widthAnchor].active = YES;
    _settingsScroll.documentView = document;
    NSClipView *clip = _settingsScroll.contentView;
    [NSLayoutConstraint activateConstraints:@[
        [document.leadingAnchor constraintEqualToAnchor:clip.leadingAnchor],
        [document.topAnchor constraintEqualToAnchor:clip.topAnchor],
        [document.widthAnchor constraintEqualToAnchor:clip.widthAnchor],
        [pages.topAnchor constraintEqualToAnchor:document.topAnchor],
        [pages.leadingAnchor constraintEqualToAnchor:document.leadingAnchor],
        [pages.trailingAnchor constraintEqualToAnchor:document.trailingAnchor],
        [document.bottomAnchor constraintEqualToAnchor:pages.bottomAnchor],
    ]];
    [main addArrangedSubview:_settingsScroll];
    [_settingsScroll.widthAnchor constraintEqualToAnchor:main.widthAnchor constant:-36].active = YES;
    [_settingsScroll.heightAnchor constraintGreaterThanOrEqualToConstant:200].active = YES;

    NSView *divider = [NSView new];
    divider.translatesAutoresizingMaskIntoConstraints = NO;
    divider.wantsLayer = YES;
    divider.layer.backgroundColor = NSColor.separatorColor.CGColor;
    [divider.widthAnchor constraintEqualToConstant:1].active = YES;
    [root addSubview:sidebar];
    [root addSubview:divider];
    [root addSubview:main];
    [NSLayoutConstraint activateConstraints:@[
        [sidebar.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [sidebar.topAnchor constraintEqualToAnchor:root.topAnchor],
        [sidebar.bottomAnchor constraintEqualToAnchor:root.bottomAnchor],
        [sidebar.widthAnchor constraintEqualToConstant:210],
        [divider.leadingAnchor constraintEqualToAnchor:sidebar.trailingAnchor],
        [divider.topAnchor constraintEqualToAnchor:root.topAnchor],
        [divider.bottomAnchor constraintEqualToAnchor:root.bottomAnchor],
        [main.leadingAnchor constraintEqualToAnchor:divider.trailingAnchor],
        [main.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        [main.topAnchor constraintEqualToAnchor:root.topAnchor],
        [main.bottomAnchor constraintEqualToAnchor:root.bottomAnchor],
        [main.widthAnchor constraintGreaterThanOrEqualToConstant:360],
    ]];

    _view = root;
    for (NSUInteger i = 0; i < _categoryKeys.count; ++i) {
        NSStackView *page = _categoryPages[_categoryKeys[i]];
        page.identifier = [@"settings.page." stringByAppendingString:_categoryKeys[i]];
        page.accessibilityLabel = T(_categoryTitles[i]);
        _categoryDescriptions[_categoryKeys[i]] = T(descriptions[i]);
    }
    // The profiles' logbook accounts follow the accounts, wherever they change.
    __weak ADIFSettingsPanel *weakPanel = self;
    _accountsObserver = [[NSNotificationCenter defaultCenter] addObserverForName:ADIFAccountsChangedNotification
                                                                          object:nil
                                                                           queue:nil
                                                                      usingBlock:^(NSNotification *) {
                                                                          ADIFSettingsPanel *panel = weakPanel;
                                                                          if (!panel) return;
                                                                          for (ADIFProfileCard *card in panel->_profileCards) [card refreshAccounts];
                                                                      }];
    [self refresh];
    // The main button of each reference-data group sits in its heading, beside the status pill.
    [self putInHeader:_countryUpdate ofGroup:@"settings.country"];
    [self putInHeader:_potaUpdate ofGroup:@"settings.pota"];
    [self putInHeader:_iotaUpdate ofGroup:@"settings.iota"];
    [self selectCategory:@"station"];
    return self;
}

- (void)registerGroup:(NSStackView *)group {
    NSString *ident = group.identifier;
    _groups[ident] = group;
    _groupHeaders[ident] = group.arrangedSubviews.firstObject;
    NSView *content = group.arrangedSubviews.count > 1 ? group.arrangedSubviews[1] : nil;  // a card's rows are inside it
    _groupBodies[ident] = [content isKindOfClass:ADIFSettingsCard.class] ? (NSStackView *)content.subviews.firstObject : (NSStackView *)content;
    NSStackView *header = _groupHeaders[ident];
    for (NSView *v in header.arrangedSubviews)
        if ([v isKindOfClass:NSTextField.class] && ((NSTextField *)v).stringValue.length == 0) _groupSummaries[ident] = (NSTextField *)v;
}

- (NSStackView *)stationSection {
    _stationCall = [NSTextField textFieldWithString:@""];
    _stationCall.placeholderString = T(@"e.g. KW9D");
    _stationGrid = [NSTextField textFieldWithString:@""];
    _stationGrid.placeholderString = T(@"e.g. EN52");
    _stationCall.identifier = @"settings.station.call";
    _stationGrid.identifier = @"settings.station.grid";
    _logsFolder = [NSTextField labelWithString:@""];
    _logsFolder.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [_logsFolder setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSButton *choose = [NSButton buttonWithTitle:T(@"Choose...") target:self action:@selector(chooseFolder:)];
    NSStackView *folder = [NSStackView stackViewWithViews:@[ _logsFolder, choose ]];
    folder.spacing = 8;
    NSButton *save = [NSButton buttonWithTitle:T(@"Save") target:self action:@selector(saveStation:)];
    NSButton *profiles = [NSButton buttonWithTitle:T(@"Station Profiles...") target:self action:@selector(stationProfiles:)];
    profiles.toolTip = T(@"Named sets of your station's fields (home, portable, a club station) for New QSO and activations");
    ADIFWrapRow *buttons = [ADIFWrapRow rowWithViews:@[ save, profiles ]];
    _stationStatus = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _stationStatus.identifier = @"settings.station.status";
    NSTextField *help = wrapping(@"Used when a log doesn't say: New QSO fills STATION_CALLSIGN and MY_GRIDSQUARE from them "
                                 @"in a new log, and the exports use the callsign. Worked Before searches the logs folder.",
                                 NSFont.smallSystemFontSize, theme::faint());
    return sectionStack(N(@"Your Station"), @"person.crop.circle", @[ help, field(T(@"Callsign:"), _stationCall), field(T(@"Grid:"), _stationGrid), field(T(@"Logs folder:"), folder), buttons,
                                               _stationStatus ],
                        @"settings.station");
}

// Station Profiles... is on Your Station, which can be a panel of its own: the host shows Settings at its Profiles.
- (void)stationProfiles:(id)sender {
    if (self.onStationProfiles) self.onStationProfiles();
    else [self showProfile:nil facts:NO];
}

- (void)chooseFolder:(id)sender {
    if (self.onChooseLogsFolder) self.onChooseLogsFolder();
}

- (void)saveStation:(id)sender {
    if (self.onStationSave) self.onStationSave(_stationCall.stringValue, _stationGrid.stringValue);
}

- (void)setStationCall:(NSString *)call grid:(NSString *)grid logsFolder:(NSString *)folder {
    _stationCall.stringValue = call ?: @"";
    _stationGrid.stringValue = grid ?: @"";
    _logsFolder.stringValue = folder.length ? folder.stringByAbbreviatingWithTildeInPath : T(@"(none)");
    [self summarize];
    [self fillSpotsPills];  // the spot sources log in with, or ask around, your callsign and grid
}

- (void)setStationStatus:(NSString *)text ok:(BOOL)ok {
    _stationStatus.stringValue = T(text);
    _stationStatus.textColor = ok ? theme::faint() : theme::error();
}

- (NSStackView *)editorSection {
    NSArray<NSString *> *titles = @[
        N(@"Check .adi files while typing (problem marks)"), N(@"Colour ADIF syntax"),
        N(@"Autocomplete field names and values, with lengths"), N(@"Count lengths in characters, not bytes (for UTF-8 logs)")
    ];
    NSMutableArray<NSView *> *rows = [NSMutableArray array];
    NSMutableArray<NSSwitch *> *switches = [NSMutableArray array];
    for (NSUInteger i = 0; i < titles.count; ++i) {
        NSSwitch *s = [self toggleWithAction:@selector(editorOption:)];
        s.tag = (NSInteger)i;
        [switches addObject:s];
        [rows addObject:toggleRow(T(titles[i]), s)];
    }
    _editorBoxes = switches;
    // The ADIF version the checks follow: the newest (which moves on as ADIF Lint learns newer ones), or a fixed older one.
    _adifVersion = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    _adifVersion.identifier = @"settings.adifversion.popup";
    for (const auto &[value, title] : adifhost::adifVersionChoices()) {
        [_adifVersion addItemWithTitle:ADIFString(title)];
        _adifVersion.lastItem.representedObject = ADIFString(value);
    }
    _adifVersion.target = self;
    _adifVersion.action = @selector(adifVersionChosen:);
    NSTextField *help = wrapping(@"The ADIF version the problem marks, Check Log and autocomplete follow, and the one the logs ADIF Lint "
                                 @"writes declare. Choose an older one when your logs must suit a program that reads it: fields and "
                                 @"values that came later are marked, with the version that brought them. The version each log "
                                 @"declares checks every log against its own ADIF_VER. Check Log offers the same choice.",
                                 NSFont.smallSystemFontSize, theme::faint());
    _adifVersionGroup = sectionGroup(N(@"ADIF Version"), @"doc.text", @[ field(T(@"Check against:"), _adifVersion), help ], @"settings.adifversion", YES, nil);
    _adxSwitch = [self toggleWithAction:@selector(editorOption:)];
    _adxSwitch.tag = 4;
    _adxSwitch.identifier = @"settings.adx.switch";
    _adxGroup = sectionGroup(N(@"ADX Files"), @"doc.richtext",
                             @[ explained(@"ADX is ADIF's XML form. With this on, .adx and other XML files are checked against the ADX schemas.",
                                          @"ADX is defined by the ADIF specification (adif.org). Off, XML files are not checked and their problem marks are removed."),
                                toggleRow(T(@"Check ADX files"), _adxSwitch) ],
                             @"settings.adx", YES, nil);
    _checkOnOpen = [self toggleWithAction:@selector(editorOption:)];
    _checkOnOpen.tag = 5;
    _checkOnOpen.identifier = @"settings.checkonopen.switch";
    [rows addObject:toggleRow(T(@"Check the log when a file opens"), _checkOnOpen)];
    return sectionGroup(N(@"Editing"), @"pencil", rows, @"settings.editor", YES, nil);
}

- (void)adifVersionChosen:(id)sender {
    if (self.onAdifVersion) self.onAdifVersion(_adifVersion.selectedItem.representedObject ?: @"");
    [self summarize];
}

- (void)setAdifVersion:(NSString *)version {
    NSInteger at = [_adifVersion indexOfItemWithRepresentedObject:version ?: @""];
    [_adifVersion selectItemAtIndex:at < 0 ? 0 : at];
    [self summarize];
}

- (void)editorOption:(NSSwitch *)sender {
    if (self.onEditorOption) self.onEditorOption(sender.tag, sender.state == NSControlStateValueOn);
    [self summarize];
}

- (void)setCheckLogOnOpen:(BOOL)on {
    _checkOnOpen.state = on ? NSControlStateValueOn : NSControlStateValueOff;
    [self summarize];
}

- (void)setAdxCheck:(BOOL)on {
    _adxSwitch.state = on ? NSControlStateValueOn : NSControlStateValueOff;
}

- (void)setEditorValidate:(BOOL)validate colour:(BOOL)colour autocomplete:(BOOL)autocomplete characters:(BOOL)characters {
    BOOL on[] = {validate, colour, autocomplete, characters};
    for (NSUInteger i = 0; i < _editorBoxes.count && i < 4; ++i)
        _editorBoxes[i].state = on[i] ? NSControlStateValueOn : NSControlStateValueOff;
    [self summarize];
}

- (NSStackView *)languageSection {
    _language = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    _language.identifier = @"settings.language.popup";
    [_language addItemWithTitle:@"-"];  // Nextpad++'s language, named in setLanguage:
    _language.lastItem.representedObject = @"";
    for (const auto &[code, name] : ADIFLanguages()) {
        [_language addItemWithTitle:@(name.c_str())];
        _language.lastItem.representedObject = @(code.c_str());
    }
    _language.target = self;
    _language.action = @selector(languageChosen:);
    NSTextField *help = wrapping(@"The language of ADIF Lint's menu, windows and messages. The translations were drafted by Claude, "
                                 @"an AI, and are waiting for review by native speakers; anything not yet translated shows in "
                                 @"English, and so does the User Guide. The menu and new messages change at once; windows ADIF "
                                 @"Lint has already shown change when Nextpad++ starts again.",
                                 NSFont.smallSystemFontSize, theme::faint());
    return sectionGroup(N(@"Language"), @"globe", @[ help, field(T(@"Language:"), _language) ], @"settings.language", YES, nil);
}

- (void)languageChosen:(id)sender {
    if (self.onLanguageChosen) self.onLanguageChosen(_language.selectedItem.representedObject ?: @"");
}

- (void)setLanguage:(NSString *)code {
    std::string host = ADIFHostLanguage(), hostName = "English";
    for (const auto &[c, name] : ADIFLanguages())
        if (c == host) hostName = name;
    [_language itemAtIndex:0].title = TF(@"Same as Nextpad++ ({language})", @{@"language" : @(hostName.c_str())});
    NSInteger at = [_language indexOfItemWithRepresentedObject:code ?: @""];
    [_language selectItemAtIndex:at < 0 ? 0 : at];
    [self summarize];
}

- (NSStackView *)offlineSection {
    _offline = [self toggleWithAction:@selector(offlineToggled:)];  // in the card's heading
    _offline.identifier = @"settings.offline.switch";
    _offline.accessibilityLabel = T(@"Work offline: make no network requests");
    NSTextField *help = wrapping(@"For off-grid operating, or to be sure nothing is sent. Callbook lookups, spots, uploads (TQSL "
                                 @"too), imports from the online services, downloads and web pages are refused while it is on; "
                                 @"everything that works on this Mac's files goes on, and Monitor still hears the programs on "
                                 @"this Mac. Also in the ADIF Lint menu: Offline Mode.",
                                 NSFont.smallSystemFontSize, theme::faint());
    return sectionGroup(N(@"Offline Mode"), @"wifi.slash", @[ help ], @"settings.offline", YES, _offline);
}

- (NSStackView *)mapDetailSection {
    _detailWhat = wrapping(@"Streets, buildings, land use, water and place names on the Map when you zoom in, for the regions you choose.",
                           NSFont.smallSystemFontSize, theme::faint());
    NSView *help = explainedLabel(_detailWhat,
                                  @"Credits: © OpenStreetMap contributors, ODbL (openstreetmap.org/copyright).\n"
                                  @"Source: Protomaps' daily builds (protomaps.com), kept on this Mac; the Map draws only from what is kept here.\n"
                                  @"Check Size reads the build's index for the region and says what it would take: a city is about 10 MB with "
                                  @"streets and buildings, a state hundreds.");
    _detailRegion = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    _detailRegion.identifier = @"settings.mapdetail.region";
    // The detail is three segments, Basic to Detailed; each says its full name (the level's) when pointed at.
    _detailLevel = [[NSSegmentedControl alloc] initWithFrame:NSZeroRect];
    _detailLevel.identifier = @"settings.mapdetail.level";
    _detailLevel.trackingMode = NSSegmentSwitchTrackingSelectOne;
    for (NSControl *c in @[ _detailRegion, _detailLevel ]) {
        c.target = self;
        c.action = @selector(detailChoiceChanged:);
    }
    _detailCheck = [NSButton buttonWithTitle:T(@"Check Size") target:self action:@selector(detailCheck:)];
    _detailDownload = [NSButton buttonWithTitle:T(@"Download") target:self action:@selector(detailDownload:)];
    _detailStop = [NSButton buttonWithTitle:T(@"Stop") target:self action:@selector(detailStop:)];
    _detailDownload.enabled = _detailStop.enabled = NO;
    ADIFWrapRow *buttons = [ADIFWrapRow rowWithViews:@[ _detailCheck, _detailDownload, _detailStop ]];
    _detailStatus = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _detailStatus.identifier = @"settings.mapdetail.status";
    // What is downloaded: a card for each region (setMapDetailChoices:), or a line saying there is none.
    _detailNone = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _detailNone.identifier = @"settings.mapdetail.none";
    _detailRegionCards = [NSStackView stackViewWithViews:@[ _detailNone ]];
    _detailRegionCards.orientation = NSUserInterfaceLayoutOrientationVertical;
    _detailRegionCards.alignment = NSLayoutAttributeLeading;
    _detailRegionCards.spacing = 12;
    _detailRegionCards.detachesHiddenViews = YES;
    _detailRegionCards.identifier = @"settings.mapdetail.regions";
    return sectionGroup(N(@"Map Detail"), @"map",
                        @[ help, field(colon(T(@"Region")), _detailRegion), field(colon(T(@"Detail")), _detailLevel), buttons, _detailStatus ],
                        @"settings.mapdetail", YES, nil);
}

// The zoom of the detail segment chosen (nil until the levels are known).
- (NSNumber *)selectedDetailZoom {
    NSInteger at = _detailLevel.selectedSegment;
    return at >= 0 && at < (NSInteger)_detailZooms.count ? _detailZooms[(NSUInteger)at] : nil;
}

- (void)setMapDetailChoices:(NSArray<NSArray *> *)choices
                     levels:(NSArray<NSArray *> *)levels
                  installed:(NSArray<NSArray *> *)installed {
    id was = _detailRegion.selectedItem.representedObject, level = [self selectedDetailZoom];
    [_detailRegion removeAllItems];
    NSString *group = nil;
    for (NSArray *c in choices) {
        NSString *ident = c[0], *kind = [ident hasPrefix:@"state:"] ? @"state" : [ident hasPrefix:@"country:"] ? @"country" : @"view";
        if (group && ![group isEqualToString:kind]) [_detailRegion.menu addItem:[NSMenuItem separatorItem]];
        group = kind;
        NSMenuItem *item = [_detailRegion.menu addItemWithTitle:c[1] action:nil keyEquivalent:@""];
        item.representedObject = ident;
    }
    NSInteger at = was ? [_detailRegion indexOfItemWithRepresentedObject:was] : -1;
    if (at >= 0) [_detailRegion selectItemAtIndex:at];
    // Basic (the least detail) to Detailed, whatever order the levels come in. Each level: its zoom, its tooltip, its name on
    // the slider, and what it holds (shown when it is chosen).
    NSArray *ascending = [levels sortedArrayUsingComparator:^NSComparisonResult(NSArray *a, NSArray *b) { return [a[0] compare:b[0]]; }];
    NSMutableArray<NSNumber *> *zooms = [NSMutableArray array];
    NSMutableArray<NSString *> *whats = [NSMutableArray array];
    _detailLevel.segmentCount = (NSInteger)ascending.count;
    for (NSUInteger i = 0; i < ascending.count; ++i) {
        [_detailLevel setLabel:ascending[i][2] forSegment:(NSInteger)i];
        [_detailLevel setToolTip:ascending[i][1] forSegment:(NSInteger)i];
        [zooms addObject:ascending[i][0]];
        [whats addObject:ascending[i][3]];
    }
    _detailZooms = zooms;
    _detailWhats = whats;
    at = level ? (NSInteger)[zooms indexOfObject:level] : -1;
    _detailLevel.selectedSegment = at >= 0 ? at : (NSInteger)zooms.count - 1;  // the most detail, as the popup began
    [self showDetailWhat];
    // A card for each region downloaded, with its Remove; none, the line saying so.
    for (NSView *card in [_detailRegionCards.arrangedSubviews copy])
        if (card != _detailNone) {
            [_detailRegionCards removeArrangedSubview:card];
            [card removeFromSuperview];
        }
    _detailNone.stringValue = installed.count ? @"" : T(@"None downloaded yet.");
    __weak ADIFSettingsPanel *me = self;
    for (NSArray *region in installed) {  // @[ path, name, summary, size, outline or NSNull ]
        NSString *path = region[0];
        ADIFAreaButton *remove = [ADIFAreaButton buttonWithTitle:T(@"Remove") target:nil action:nil];
        ADIFOnAction(remove, ^{
            ADIFSettingsPanel *panel = me;
            if (panel.onMapDetailRemove) panel.onMapDetailRemove(path);
        });
        NSBezierPath *outline = [region[4] isKindOfClass:NSBezierPath.class] ? region[4] : nil;
        NSView *graphic = nil;
        if (outline) {
            ADIFOutlineView *shape = [[ADIFOutlineView alloc] initWithFrame:NSZeroRect];
            shape.outline = outline;
            graphic = shape;
        }
        ADIFSettingsCard *card = areaCard(region[1], T(@"Installed"), YES, region[2], nil, region[3], graphic, remove);
        card.identifier = [@"settings.mapdetail.region." stringByAppendingString:path];
        [_detailRegionCards addArrangedSubview:card];
        [card.widthAnchor constraintEqualToAnchor:_detailRegionCards.widthAnchor].active = YES;
    }
    [self summarize];
}

- (void)showDetailWhat {
    NSInteger at = _detailLevel.selectedSegment;
    if (at >= 0 && at < (NSInteger)_detailWhats.count) _detailWhat.stringValue = _detailWhats[(NSUInteger)at];
}

- (void)setMapDetailState:(NSString *)message ok:(BOOL)ok checked:(BOOL)checked busy:(BOOL)busy {
    _detailStatus.stringValue = T(message);
    _detailStatus.textColor = ok ? theme::faint() : theme::error();
    _detailDownload.enabled = checked && !busy;
    _detailStop.enabled = busy;
    _detailCheck.enabled = !busy;
    _detailRegion.enabled = _detailLevel.enabled = !busy;
}

- (void)detailChoiceChanged:(id)sender {
    if (sender == _detailLevel) [self showDetailWhat];
    _detailDownload.enabled = NO;  // check again for the new choice
    _detailStatus.stringValue = @"";
}

- (void)detailCheck:(id)sender {
    NSString *choice = _detailRegion.selectedItem.representedObject;
    NSNumber *zoom = [self selectedDetailZoom];
    if (choice && zoom && self.onMapDetailCheck) self.onMapDetailCheck(choice, zoom.integerValue);
}

- (void)detailDownload:(id)sender {
    if (self.onMapDetailDownload) self.onMapDetailDownload();
}

- (void)detailStop:(id)sender {
    if (self.onMapDetailStop) self.onMapDetailStop();
}

// Map Detail's Remove is on each region's card (setMapDetailChoices:).

- (void)offlineToggled:(id)sender {
    if (self.onOfflineToggled) self.onOfflineToggled(_offline.state == NSControlStateValueOn);
    [self summarize];
}

- (void)setOffline:(BOOL)on {
    _offline.state = on ? NSControlStateValueOn : NSControlStateValueOff;
    [self summarize];
}

- (NSStackView *)keyboardSection {
    NSTextField *help = wrapping(
        @"Nextpad++ binds plugin commands in its own Shortcut Mapper: Edit > Shortcut Mapper..., the Plugin commands tab. "
        @"Suggestions: New QSO Control-Option-N, Log Table Control-Option-T, Check Log Control-Option-C, Next Problem "
        @"Control-Option-Down, Previous Problem Control-Option-Up, Spots Control-Option-S (pick others if Nextpad++ "
        @"already uses one).",
        NSFont.smallSystemFontSize, theme::faint());
    return sectionGroup(N(@"Keyboard Shortcuts"), @"keyboard", @[ help ], @"settings.keyboard", YES, nil);
}

- (void)selectCategory:(NSString *)key {
    NSUInteger index = [_categoryKeys indexOfObject:key];
    if (index == NSNotFound) return;
    _selectedCategory = key;
    for (NSString *candidate in _categoryKeys) {
        _categoryPages[candidate].hidden = ![candidate isEqualToString:key];
        _categoryButtons[candidate].state = [candidate isEqualToString:key] ? NSControlStateValueOn : NSControlStateValueOff;
    }
    _categoryTitle.stringValue = T(_categoryTitles[index]);
    _categoryIcon.image = _categoryIcons[index];
    _categoryDescription.stringValue = _categoryDescriptions[key] ?: @"";
    [_settingsScroll layoutSubtreeIfNeeded];
    [_settingsScroll.contentView scrollToPoint:NSZeroPoint];
    [_settingsScroll reflectScrolledClipView:_settingsScroll.contentView];
}

- (void)categorySelected:(NSButton *)sender {
    NSString *prefix = @"settings.nav.";
    if ([sender.identifier hasPrefix:prefix]) [self selectCategory:[sender.identifier substringFromIndex:prefix.length]];
}

- (void)controlTextDidChange:(NSNotification *)notification {
    if (notification.object == _searchField) [self searchSettings:_searchField];
}

- (NSView *)matchingSettingInView:(NSView *)view query:(NSString *)query {
    if (!view) return nil;
    NSMutableString *text = [NSMutableString string];
    if ([view isKindOfClass:NSTextField.class]) {
        NSTextField *field = (NSTextField *)view;
        // A setting's name, field, status and heading are on one line; an explanation wraps over several, and is not searched.
        if (field.editable || field.lineBreakMode != NSLineBreakByWordWrapping)
            [text appendFormat:@"%@ %@", field.stringValue ?: @"", field.placeholderString ?: @""];
    } else if ([view isKindOfClass:NSButton.class]) {
        [text appendString:((NSButton *)view).title ?: @""];
    } else if ([view isKindOfClass:NSPopUpButton.class]) {
        for (NSMenuItem *item in ((NSPopUpButton *)view).itemArray) [text appendFormat:@" %@", item.title];
    } else if ([view isKindOfClass:NSComboBox.class]) {
        NSComboBox *combo = (NSComboBox *)view;
        [text appendFormat:@"%@ %@", combo.stringValue ?: @"", combo.placeholderString ?: @""];
        for (id item in combo.objectValues) [text appendFormat:@" %@", item];
    }
    if ([text rangeOfString:query options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch].location != NSNotFound)
        return view;
    for (NSView *child in view.subviews)
        if (NSView *match = [self matchingSettingInView:child query:query]) return match;
    return nil;
}

- (void)searchSettings:(id)sender {
    NSString *query = [_searchField.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!query.length) {
        _searchFeedback.stringValue = @"";
        _searchFeedback.hidden = YES;
        return;
    }
    // A setting first (its heading, field, button or switch, in any category), then a category's name.
    NSString *matchedCategory = nil;
    NSView *match = nil;
    for (NSString *key in _categoryKeys) {
        match = [self matchingSettingInView:_categoryPages[key] query:query];
        if (match) {
            matchedCategory = key;
            break;
        }
    }
    for (NSUInteger i = 0; !matchedCategory && i < _categoryKeys.count; ++i) {
        NSString *key = _categoryKeys[i];
        NSString *categoryText = [NSString stringWithFormat:@"%@ %@", T(_categoryTitles[i]), _categoryDescriptions[key]];
        if ([categoryText rangeOfString:query options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch].location != NSNotFound)
            matchedCategory = key;
    }
    if (!matchedCategory) {
        _searchFeedback.stringValue = T(@"No matching settings.");
        _searchFeedback.hidden = NO;
        return;
    }
    [self selectCategory:matchedCategory];
    if ([matchedCategory isEqualToString:@"spot-sources"]) {  // a provider's setting shows its page; anything else, the list
        NSString *page = nil;
        for (NSString *key in _spotsPages)
            if (match && [match isDescendantOf:_spotsPages[key]]) page = key;
        [self showSpotsPage:page];
    }
    _searchFeedback.stringValue = T(@"Showing matching setting.");
    _searchFeedback.hidden = NO;
    if (match) {
        [_settingsScroll layoutSubtreeIfNeeded];
        [match scrollRectToVisible:match.bounds];
    }
}

- (NSString *)categoryForGroup:(NSString *)ident {
    if ([ident hasPrefix:@"settings.station"]) return @"station";
    if ([ident hasPrefix:@"settings.profile"]) return @"profiles";
    if ([ident hasPrefix:@"settings.editor"]) return @"editor";
    if ([ident hasPrefix:@"settings.accounts"] || [ident hasPrefix:@"settings.account."]) return @"accounts";
    if ([ident hasPrefix:@"settings.country"] || [ident hasPrefix:@"settings.lotwusers"] || [ident hasPrefix:@"settings.iota"]) return @"data";
    if ([ident hasPrefix:@"settings.pota"] || [ident hasPrefix:@"settings.outlines"]) return @"pota";
    if ([ident hasPrefix:@"settings.mapdetail"]) return @"map";
    if ([ident hasPrefix:@"settings.spots"]) return @"spot-sources";
    if ([ident hasPrefix:@"settings.language"] || [ident hasPrefix:@"settings.offline"] ||
        [ident hasPrefix:@"settings.keyboard"]) return @"application";
    return nil;
}

- (void)showWelcome {
    _welcome.hidden = NO;
    [self selectCategory:@"station"];
    [_view.window makeFirstResponder:_stationCall];
    [_welcome scrollRectToVisible:_welcome.bounds];
}

- (void)openGroup:(NSString *)ident {
    NSString *category = [self categoryForGroup:ident];
    if (category) [self selectCategory:category];
    [_view layoutSubtreeIfNeeded];
    NSView *group = _groups[ident];
    if (group) {
        [_settingsScroll layoutSubtreeIfNeeded];
        [group scrollRectToVisible:group.bounds];
    }
}

- (NSStackView *)countrySection {
    NSView *help = explained(@"Works out a call's DXCC entity, CQ and ITU zones and continent from its prefix, offline, for Enrich and New QSO.",
                             @"Credits: Jim Reisert, AD1C, Big CTY country files (country-files.com).\n"
                             @"Licence: MIT (data/cty-copyright.txt).\n"
                             @"Update downloads the newest release, updated every few weeks.");
    _countryUpdate = [NSButton buttonWithTitle:T(@"Update") target:self action:@selector(countryUpdate:)];
    _countryStatus = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    return sectionGroup(N(@"Country Data"), @"flag", @[ help, _countryUpdate, _countryStatus ], @"settings.country", YES, nil);
}

- (NSStackView *)lotwSection {
    NSView *help = explained(@"Shows which stations upload to LoTW, and when they last did, in New QSO's lookup and in the Spots window.",
                             @"Credits: ARRL's LoTW user activity list (lotw.arrl.org/lotw-user-activity.csv), about 6 MB; not included with ADIF Lint.\n"
                             @"Downloaded when you press Update, and again once a week, into the plugin's settings folder on this Mac.");
    // Update takes the switch's place in the heading: the list is in use whenever it is downloaded.
    _lotwUpdate = [NSButton buttonWithTitle:T(@"Download") target:self action:@selector(lotwUpdate:)];
    _lotwUpdate.identifier = @"settings.lotwusers.update";
    _lotwStatus = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    return sectionGroup(N(@"LoTW Users"), @"checkmark.seal", @[ help, _lotwStatus ], @"settings.lotwusers", YES, _lotwUpdate);
}

- (void)lotwUpdate:(id)sender {
    _lotwBusy = YES;
    _lotwUpdate.enabled = NO;
    _lotwStatus.stringValue = T(@"Downloading ARRL's LoTW user list...");
    [self summarize];
    if (self.onLotwUsersUpdate) self.onLotwUsersUpdate();
}

- (void)setLotwUsersStatus:(NSString *)text ok:(BOOL)ok {
    _lotwBusy = NO;
    _lotwUpdate.enabled = YES;
    _lotwStatus.stringValue = T(text);
    _lotwStatus.textColor = ok ? theme::faint() : theme::error();
    [self summarize];
}

- (NSStackView *)potaSection {
    NSView *help = explained(@"Puts POTA parks on the Map: the ones you've activated or hunted, and the ones you haven't worked yet.",
                             @"Credits: Parks on the Air (pota.app), the park list: about 9.5 MB, every park's name and place.\n"
                             @"Downloaded when you press Download, into the plugin's settings folder on this Mac. ADIF Lint isn't affiliated "
                             @"with Parks on the Air, a registered service mark.");
    _potaUpdate = [NSButton buttonWithTitle:T(@"Download") target:self action:@selector(potaUpdate:)];
    _potaStatus = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    // Park Outlines has a card of its own, below the POTA parks card.
    NSView *outlinesHelp = explained(
        @"Draws each park as its outline on the Map, one POTA location at a time (US-IL, DE-HE, VK-NSW).",
        @"Downloaded when you press Download: OpenStreetMap's areas tagged with the park's reference (through Overpass, \u00A9 OpenStreetMap "
        @"contributors, ODbL); pota-map.info's for Austria, Czechia, Denmark, Germany, Luxembourg and Switzerland (DK5UR's compilation of "
        @"government park data); and USGS's PAD-US for US parks (public domain), matched by name and by POTA's place (drawn dashed, and "
        @"said so). A state can take a minute; Overpass is sometimes too busy, and then OpenStreetMap's are left for another try.");
    _outlinesLocation = [[NSComboBox alloc] initWithFrame:NSZeroRect];
    _outlinesLocation.completes = YES;
    _outlinesLocation.numberOfVisibleItems = 15;
    _outlinesLocation.placeholderString = T(@"POTA location, such as US-IL");
    _outlinesLocation.identifier = @"settings.outlines.location";
    [_outlinesLocation.widthAnchor constraintEqualToConstant:150].active = YES;  // a location's reference is short
    _outlinesLocation.target = self;
    _outlinesLocation.action = @selector(outlinesLocationChosen:);
    _outlinesDownload = [NSButton buttonWithTitle:T(@"Download") target:self action:@selector(outlinesDownload:)];
    _outlinesDownload.identifier = @"settings.outlines.download";
    ADIFWrapRow *outlinesRow = [ADIFWrapRow rowWithViews:@[ _outlinesLocation, _outlinesDownload ]];
    _outlinesStatus = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _outlinesStatus.identifier = @"settings.outlines.status";
    // What is downloaded: a card for each location, and all of them summed up.
    _outlinesCards = [[NSStackView alloc] initWithFrame:NSZeroRect];
    _outlinesCards.orientation = NSUserInterfaceLayoutOrientationVertical;
    _outlinesCards.alignment = NSLayoutAttributeLeading;
    _outlinesCards.spacing = 12;
    _outlinesCards.detachesHiddenViews = YES;
    _outlinesCards.identifier = @"settings.outlines.cards";
    _outlinesNone = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _outlinesNone.identifier = @"settings.outlines.none";
    _outlinesSummary = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _outlinesSummary.identifier = @"settings.outlines.summary";
    _outlinesOn = [self toggleWithAction:@selector(outlinesToggled:)];  // in the card's heading
    _outlinesOn.identifier = @"settings.outlines.switch";
    _outlinesOn.accessibilityLabel = T(@"Show park outlines on the Map");
    _outlinesOn.state = parkoutlines::shown() ? NSControlStateValueOn : NSControlStateValueOff;
    [self fillOutlines];
    _outlinesGroup = sectionGroup(N(@"Park Outlines"), @"mappin.and.ellipse",
                                  @[ outlinesHelp, outlinesRow, _outlinesStatus, _outlinesCards, _outlinesSummary ],
                                  @"settings.outlines", YES, _outlinesOn);
    return sectionGroup(N(@"POTA Parks"), @"leaf", @[ help, _potaUpdate, _potaStatus ], @"settings.pota", YES, nil);
}

// The locations to choose from (the park list's), the one to offer (the last chosen, else your
// grid's nearest park's), and what is downloaded.
- (void)fillOutlines {
    if (!_outlinesLocation) return;
    std::vector<std::string> locations = parkoutlines::locations();
    [_outlinesLocation removeAllItems];
    for (const std::string &l : locations) [_outlinesLocation addItemWithObjectValue:@(l.c_str())];
    if (!_outlinesLocation.stringValue.length) {
        std::string chosen = adifhost::setting("outlinesLocation");
        double lat, lon;
        if (chosen.empty() && adif::gridToLatLon(adifhost::setting("stationGrid"), &lat, &lon)) {
            double best = 1e9;
            for (const adif::PotaPark &p : ADIFPotaParks().parks()) {
                if (!p.active || !p.placed) continue;
                double d = std::hypot(p.lat - lat, (p.lon - lon) * std::cos(lat * M_PI / 180));
                if (d < best) best = d, chosen = p.location.substr(0, p.location.find(','));
            }
        }
        _outlinesLocation.stringValue = @(chosen.c_str());
    }
    bool none = locations.empty();
    _outlinesLocation.enabled = !none && !parkoutlines::busy();
    _outlinesDownload.enabled = !none && !parkoutlines::busy();
    std::vector<parkoutlines::Downloaded> have = parkoutlines::downloaded();
    [self showOutlineCards:have];
    _outlinesSummary.stringValue = @(parkoutlines::summary(have).c_str());
    if (parkoutlines::busy()) return;
    if (none) {
        _outlinesStatus.stringValue = T(@"Download POTA's park list first.");
        _outlinesStatus.textColor = theme::faint();
    } else {
        [self showOutlinesLocation];
    }
}

// What the location chosen has: its parks, and what was downloaded for it, and when.
- (void)showOutlinesLocation {
    std::string location = ADIFStd([[_outlinesLocation.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] uppercaseString]);
    size_t parks = parkoutlines::parksIn(location);
    std::string text;
    if (location.empty() || !parks) {
        text = location.empty() ? "" : adif::i18n::trf("{location}: no parks there in POTA's list.", {{"location", location}});
    } else {
        text = adif::i18n::trp("{location}: {n} park; not downloaded.", "{location}: {n} parks; not downloaded.", (long long)parks,
                               {{"location", location}});
        for (const parkoutlines::Downloaded &d : parkoutlines::downloaded())
            if (d.location == location)
                text = adif::i18n::trp("{location}: {have} of {n} park has an outline ({from}), downloaded {date}. Download again to update.",
                                       "{location}: {have} of {n} parks have an outline ({from}), downloaded {date}. Download again to update.",
                                       (long long)d.parks,
                                       {{"location", location}, {"have", std::to_string(d.outlines)}, {"from", parkoutlines::sources(d)}, {"date", d.date}});
    }
    _outlinesStatus.stringValue = @(text.c_str());
    _outlinesStatus.textColor = theme::faint();
}

- (void)outlinesLocationChosen:(id)sender {
    if (!parkoutlines::busy()) [self showOutlinesLocation];
}

- (void)outlinesDownload:(id)sender {
    std::string location = ADIFStd([[_outlinesLocation.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] uppercaseString]);
    adifhost::setSetting("outlinesLocation", location);
    _outlinesLocation.stringValue = @(location.c_str());  // as POTA writes it
    _outlinesDownload.enabled = NO, _outlinesLocation.enabled = NO;
    _outlinesBusy = location.empty() ? nil : @(location.c_str());
    __weak ADIFSettingsPanel *weakSelf = self;
    parkoutlines::download(
        location,
        ^(NSString *what) {
            ADIFSettingsPanel *me = weakSelf;
            if (!me) return;
            me->_outlinesStatus.stringValue = what;
            me->_outlinesStatus.textColor = theme::faint();
        },
        ^(BOOL ok, NSString *message) {
            ADIFSettingsPanel *me = weakSelf;
            if (!me) return;
            me->_outlinesBusy = nil;
            [me fillOutlines];
            me->_outlinesStatus.stringValue = message;
            me->_outlinesStatus.textColor = ok ? theme::faint() : theme::error();
        });
    [self fillOutlines];  // the card of this location now says Downloading (its Download is off until the result)
}

// A card for each location downloaded (or a line saying there are none). Each card is greyed out while the Map doesn't
// draw park outlines, and its Remove is off while a download runs.
- (void)showOutlineCards:(const std::vector<parkoutlines::Downloaded> &)have {
    for (NSView *old in [_outlinesCards.arrangedSubviews copy]) {
        [_outlinesCards removeArrangedSubview:old];
        [old removeFromSuperview];
    }
    if (have.empty()) {
        _outlinesNone.stringValue = T(@"No park outlines downloaded yet. Choose a POTA location and press Download.");
        [_outlinesCards addArrangedSubview:_outlinesNone];
        return;
    }
    BOOL shown = parkoutlines::shown(), idle = !parkoutlines::busy();
    for (const parkoutlines::Downloaded &d : have) {
        NSString *location = @(d.location.c_str());
        BOOL busy = [_outlinesBusy isEqualToString:location];
        NSString *size = [NSByteCountFormatter stringFromByteCount:d.bytes countStyle:NSByteCountFormatterCountStyleFile];
        std::string summary = adif::i18n::trp("{have} of {n} park has an outline ({from}).", "{have} of {n} parks have an outline ({from}).",
                                              (long long)d.parks, {{"have", std::to_string(d.outlines)}, {"from", parkoutlines::sources(d)}});
        NSString *footnote = TF(@"{size}, downloaded {date}", @{@"size" : size, @"date" : @(d.date.c_str())});
        NSString *details = [NSString stringWithFormat:@"Sources: %s.\nOpenStreetMap contributors (ODbL), pota-map.info (DK5UR) and USGS PAD-US "
                                                       @"(public domain). Their licences are in data/SOURCE.md.", parkoutlines::sources(d).c_str()];
        ADIFAreaButton *remove = [ADIFAreaButton buttonWithTitle:T(@"Remove") target:self action:@selector(outlinesRemove:)];
        remove.area = location;
        remove.identifier = @"settings.outlines.remove";
        remove.enabled = idle;
        ADIFSettingsCard *card = areaCard(location, busy ? T(@"Downloading") : T(@"Installed"), !busy, @(summary.c_str()), details, footnote, nil, remove);
        card.identifier = @"settings.outlines.card";
        card.alphaValue = shown ? 1 : 0.4;
        [_outlinesCards addArrangedSubview:card];
        [card.widthAnchor constraintEqualToAnchor:_outlinesCards.widthAnchor].active = YES;
    }
}

- (void)outlinesRemove:(ADIFAreaButton *)sender {
    parkoutlines::remove(ADIFStd(sender.area));
    [self fillOutlines];
}

- (void)outlinesToggled:(id)sender {
    parkoutlines::setShown(_outlinesOn.state == NSControlStateValueOn);
    [self fillOutlines];
    [self summarize];
}

- (void)potaUpdate:(id)sender {
    _potaBusy = YES;
    _potaUpdate.enabled = NO;
    _potaStatus.stringValue = T(@"Downloading POTA's park list...");
    _potaStatus.textColor = theme::faint();
    [self summarize];
    if (self.onPotaUpdate) self.onPotaUpdate();
}

- (void)setPotaStatus:(NSString *)text ok:(BOOL)ok {
    _potaBusy = NO;
    [self fillOutlines];  // the list's locations (it may have just been downloaded)
    _potaUpdate.enabled = YES;
    _potaStatus.stringValue = T(text);
    _potaStatus.textColor = ok ? theme::faint() : theme::error();
    [self summarize];
}

- (NSStackView *)iotaSection {
    NSView *help = explained(@"Draws IOTA's island groups on the Map, with the groups in your log filled in.",
                             @"Credits: \u00A9 RSGB and IOTA Ltd. IOTA is a registered trade mark of the RSGB.\n"
                             @"Not included with ADIF Lint: downloaded from iota-world.org (about 290 KB) for your own personal, "
                             @"non-commercial use, into the plugin's settings folder on this Mac.");
    _iotaUpdate = [NSButton buttonWithTitle:T(@"Download") target:self action:@selector(iotaUpdate:)];
    _iotaStatus = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    return sectionGroup(N(@"IOTA Groups"), @"drop", @[ help, _iotaUpdate, _iotaStatus ], @"settings.iota", YES, nil);
}

- (void)iotaUpdate:(id)sender {
    _iotaBusy = YES;
    _iotaUpdate.enabled = NO;
    _iotaStatus.stringValue = T(@"Downloading IOTA's group list...");
    _iotaStatus.textColor = theme::faint();
    [self summarize];
    if (self.onIotaUpdate) self.onIotaUpdate();
}

- (void)setIotaStatus:(NSString *)text ok:(BOOL)ok {
    _iotaBusy = NO;
    _iotaUpdate.enabled = YES;
    _iotaStatus.stringValue = T(text);
    _iotaStatus.textColor = ok ? theme::faint() : theme::error();
    [self summarize];
}

- (void)countryUpdate:(id)sender {
    _countryBusy = YES;
    _countryUpdate.enabled = NO;
    _countryStatus.stringValue = T(@"Downloading the newest country file...");
    _countryStatus.textColor = theme::faint();
    [self summarize];
    if (self.onCountryUpdate) self.onCountryUpdate();
}

- (void)setCountryStatus:(NSString *)text ok:(BOOL)ok {
    _countryBusy = NO;
    _countryUpdate.enabled = YES;
    _countryStatus.stringValue = T(text);
    _countryStatus.textColor = ok ? theme::faint() : theme::error();
    [self summarize];
}

// ── Accounts ──

namespace ai = adif::integrations;
using integrations::Integration;
using integrations::Scope;

// An account's key in the cards' dictionary ("qrz-logbook:W1AW"), and its card's identifier.
static NSString *accountKey(const std::string &integration, NSString *label) {
    return label.length ? [NSString stringWithFormat:@"%s:%@", integration.c_str(), label] : ADIFString(integration);
}
static NSString *accountIdentifier(const std::string &integration, NSString *label) {
    return label.length ? [NSString stringWithFormat:@"settings.account.%s.%@", integration.c_str(), label]
                        : [NSString stringWithFormat:@"settings.account.%s", integration.c_str()];
}

// How each function is shown: its pill's name and symbol, and where ADIF Lint does it ({name}: the service's), unless the
// catalog's "uses" says otherwise for a service.
struct CapabilityLook {
    ai::Capability capability;
    NSString *title, *symbol, *use;
};
static const CapabilityLook kCapabilityLooks[] = {
    {ai::kCallbookLookup, N(@"Lookup"), @"magnifyingglass", N(@"Look up in New QSO and Enrich Log find callsigns with it.")},
    {ai::kLogbookUpload, N(@"Upload"), @"arrow.up.circle", N(@"Upload to {name} sends your QSOs to it.")},
    {ai::kLogbookImport, N(@"Download"), @"arrow.down.circle", N(@"Import from {name} downloads your QSOs from it.")},
    {ai::kQslConfirmations, N(@"Confirmations"), @"checkmark.seal", N(@"QSL Sync's Download... brings its confirmations into your log.")},
    {ai::kAwardsStatus, N(@"Awards"), @"rosette", N(@"Your award progress, from it.")},
    {ai::kSpotsRead, N(@"Spots"), @"dot.radiowaves.left.and.right", N(@"Its spots, on the Map and in Spots.")},
    {ai::kSpotsPost, N(@"Spotting"), @"megaphone", N(@"Your spots, posted to it.")},
    {ai::kMapQsos, N(@"Map"), @"map", N(@"The QSOs you log, shown on its map.")},
    {ai::kQslSigning, N(@"Signing"), @"signature", N(@"Signs your QSOs for LoTW.")},
};

// A function missing from the table above shows its catalog name ("map.qsos"), plainly unfinished rather than mistaken
// for another.
static CapabilityLook capabilityLook(ai::Capability c) {
    for (const CapabilityLook &look : kCapabilityLooks)
        if (look.capability == c) return look;
    NSString *name = @(ai::capabilityName(c));
    return {c, name, @"circle", name};
}

static NSString *capabilityTitle(ai::Capability c) { return T(capabilityLook(c).title); }

// Where ADIF Lint does it with this service.
static NSString *capabilityUse(const Integration &in, ai::Capability c) {
    std::string note = in.use(c);
    return note.empty() ? TF(capabilityLook(c).use, @{@"name" : T(ADIFString(in.name))}) : T(ADIFString(note));
}

static ADIFCapabilityPill *capabilityPill(const Integration &in, ai::Capability c) {
    ADIFCapabilityPill *pill = [ADIFCapabilityPill pillWithTitle:capabilityTitle(c) symbol:capabilityLook(c).symbol];
    pill.capability = c;
    pill.toolTip = capabilityUse(in, c);
    pill.identifier = [@"account.capability." stringByAppendingString:@(ai::capabilityName(c))];
    return pill;
}

// Add Account's groups of services, in their order.
static const char *const kCategoryOrder[] = {"callbook", "logbook", "qsl", "activity", "display", "signing"};
static NSString *categoryTitle(const std::string &category) {
    if (category == "callbook") return T(@"Callsign Lookup");
    if (category == "logbook") return T(@"Logbooks");
    if (category == "qsl") return T(@"QSL Services");
    if (category == "activity") return T(@"Activity Programs");
    if (category == "display") return T(@"Station Displays");
    if (category == "signing") return T(@"Signing");
    return ADIFString(category);
}

// Test Sign-In: the catalog says the service has one, and its provider can run it.
static BOOL canTest(const Integration &in) {
    const integrations::Provider *p = integrations::provider(in.provider);
    return in.canTest && p && p->test;
}

// The accounts set up for one integration, in order.
static std::vector<ai::Account> accountsOf(const Integration &in) {
    std::vector<ai::Account> out;
    for (const ai::Account &a : integrations::listed(in.scope))
        if (a.integration == in.id) out.push_back(a);
    return out;
}

// The account Look up uses ("qrz-xml:"), or "": to tell when a change moved it.
static std::string lookupKey() {
    const ai::Account *a = integrations::lookupAccount();
    return a ? a->integration + ":" + a->label : std::string();
}

static NSStackView *cardList(NSString *identifier) {
    NSStackView *list = [[NSStackView alloc] initWithFrame:NSZeroRect];
    list.orientation = NSUserInterfaceLayoutOrientationVertical;
    list.alignment = NSLayoutAttributeLeading;
    list.spacing = 10;
    list.detachesHiddenViews = YES;
    list.wantsLayer = YES;  // the cards move aside, animated, while one is dragged
    list.identifier = identifier;
    return list;
}

// The Accounts section: a card for each account set up, in order, and Add beside its heading to set one up.
- (NSStackView *)accountsSection {
    _accountList = cardList(@"settings.accounts.list");
    _accountEmpty = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _accountEmpty.identifier = @"settings.accounts.none";
    _accountProblem = wrapping(@"", NSFont.smallSystemFontSize, theme::error());
    _accountProblem.identifier = @"settings.accounts.problem";
    _addAccount = [NSButton buttonWithTitle:T(@"Add...") target:self action:@selector(showAddAccount:)];
    _addAccount.identifier = @"settings.accounts.add";
    NSView *help = explained(@"Each account signs ADIF Lint in to an online service. Drag the accounts into the order you want: Look up uses the "
                             @"first callbook account that is on.",
                             @"Open an account to change its credentials. Switch an account off to keep its credentials without using it. "
                             @"Drag a card by its heading to move it, or Control-click its heading to move it a step at a time. The list is "
                             @"kept in ADIFLint-integrations.json beside ADIFLint.ini; the credentials are in your Keychain.");
    return sectionGroup(N(@"Configured Accounts"), @"key", @[ help, _accountProblem, _accountEmpty, _accountList ], @"settings.accounts", NO,
                        _addAccount);
}

// ── Add Account: the services that can be set up, as cards; a click opens the chosen one's credentials ──

- (void)showAddAccount:(id)sender {
    [self beginAddSheetScope:Scope::Account direct:nullptr];
}

- (BOOL)addSheetIsDirect {
    return _addDirect;
}

// The sheet, over Settings. `direct`: straight to that service's credentials (Settings opened for a service with no
// account yet), where Back closes it.
- (void)beginAddSheetScope:(Scope)scope direct:(const Integration *)direct {
    if (_addSheet) {
        [_addSheet makeKeyAndOrderFront:nil];
        return;
    }
    [self openGroup:@"settings.accounts"];
    NSWindow *sheet = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 580, 560)
                                                  styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
    sheet.title = T(@"Add Account");
    sheet.identifier = @"settings.accounts.add.window";
    sheet.releasedWhenClosed = NO;
    _addSheet = sheet;
    _addDirect = direct != nullptr;
    _addCards = [NSMutableArray array];
    _addHeadings = [NSMutableArray array];
    NSView *content = sheet.contentView;
    _addChooser = [self addChooserView:scope];
    _addForm = [self addFormView];
    for (NSView *v in @[ _addChooser, _addForm ]) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [content addSubview:v];
        [NSLayoutConstraint activateConstraints:@[
            [v.topAnchor constraintEqualToAnchor:content.topAnchor], [v.bottomAnchor constraintEqualToAnchor:content.bottomAnchor],
            [v.leadingAnchor constraintEqualToAnchor:content.leadingAnchor], [v.trailingAnchor constraintEqualToAnchor:content.trailingAnchor]
        ]];
    }
    _addForm.hidden = YES;
    if (direct) [self showAddForm:direct];
    theme::host(sheet);
    NSWindow *parent = self.view.window;
    if (parent) {
        __weak ADIFSettingsPanel *weakSelf = self;
        [parent beginSheet:sheet completionHandler:^(NSModalResponse) { [weakSelf addSheetEnded:sheet]; }];
    } else {
        [sheet center];
        [sheet makeKeyAndOrderFront:nil];
    }
    if (!direct) [sheet makeFirstResponder:_addSearch];
}

// The first step: a search field and the services, grouped (Callsign Lookup, Logbooks, QSL Services, Signing).
- (NSView *)addChooserView:(Scope)scope {
    NSView *view = [[NSView alloc] initWithFrame:NSZeroRect];
    NSTextField *title = [NSTextField labelWithString:T(@"Add Account")];
    title.font = [NSFont systemFontOfSize:17 weight:NSFontWeightSemibold];
    NSTextField *intro = wrapping(@"Choose a service to sign ADIF Lint in to. A new account goes to the end of the list: drag it up for Look up to use it first.",
                                  NSFont.smallSystemFontSize, theme::faint());
    _addSearch = [[NSSearchField alloc] initWithFrame:NSZeroRect];
    _addSearch.placeholderString = T(@"Search services");
    _addSearch.identifier = @"settings.accounts.add.search";
    _addSearch.target = self;
    _addSearch.action = @selector(addSearchChanged:);
    _addSearch.sendsSearchStringImmediately = YES;

    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    scroll.hasVerticalScroller = YES;
    scroll.autohidesScrollers = YES;
    scroll.drawsBackground = NO;
    scroll.borderType = NSNoBorder;
    ADIFSettingsDocument *document = [[ADIFSettingsDocument alloc] initWithFrame:NSZeroRect];
    document.translatesAutoresizingMaskIntoConstraints = NO;
    _addChoices = [[NSStackView alloc] initWithFrame:NSZeroRect];
    _addChoices.orientation = NSUserInterfaceLayoutOrientationVertical;
    _addChoices.alignment = NSLayoutAttributeLeading;
    _addChoices.spacing = 8;
    _addChoices.detachesHiddenViews = YES;
    _addChoices.translatesAutoresizingMaskIntoConstraints = NO;
    _addChoices.identifier = @"settings.accounts.add.list";
    [document addSubview:_addChoices];
    scroll.documentView = document;  // in the scroll view first: the constraints below join it to the clip view
    NSClipView *clip = scroll.contentView;
    [NSLayoutConstraint activateConstraints:@[
        [document.leadingAnchor constraintEqualToAnchor:clip.leadingAnchor], [document.topAnchor constraintEqualToAnchor:clip.topAnchor],
        [document.widthAnchor constraintEqualToAnchor:clip.widthAnchor],
        [_addChoices.topAnchor constraintEqualToAnchor:document.topAnchor constant:4],
        [_addChoices.leadingAnchor constraintEqualToAnchor:document.leadingAnchor constant:4],
        [_addChoices.trailingAnchor constraintEqualToAnchor:document.trailingAnchor constant:-4],
        [document.bottomAnchor constraintEqualToAnchor:_addChoices.bottomAnchor constant:4],
    ]];
    [self fillAddChoices:scope];

    NSButton *cancel = [NSButton buttonWithTitle:T(@"Cancel") target:self action:@selector(closeAddSheet:)];
    cancel.keyEquivalent = @"\e";
    cancel.identifier = @"settings.accounts.add.cancel";
    for (NSView *v in @[ title, intro, _addSearch, scroll, cancel ]) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [view addSubview:v];
    }
    [NSLayoutConstraint activateConstraints:@[
        [title.topAnchor constraintEqualToAnchor:view.topAnchor constant:20],
        [title.leadingAnchor constraintEqualToAnchor:view.leadingAnchor constant:22],
        [intro.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:4],
        [intro.leadingAnchor constraintEqualToAnchor:title.leadingAnchor],
        [intro.trailingAnchor constraintEqualToAnchor:view.trailingAnchor constant:-22],
        [_addSearch.topAnchor constraintEqualToAnchor:intro.bottomAnchor constant:12],
        [_addSearch.leadingAnchor constraintEqualToAnchor:view.leadingAnchor constant:20],
        [_addSearch.trailingAnchor constraintEqualToAnchor:view.trailingAnchor constant:-20],
        [scroll.topAnchor constraintEqualToAnchor:_addSearch.bottomAnchor constant:10],
        [scroll.leadingAnchor constraintEqualToAnchor:view.leadingAnchor constant:16],
        [scroll.trailingAnchor constraintEqualToAnchor:view.trailingAnchor constant:-16],
        [scroll.bottomAnchor constraintEqualToAnchor:cancel.topAnchor constant:-12],
        [cancel.trailingAnchor constraintEqualToAnchor:view.trailingAnchor constant:-20],
        [cancel.bottomAnchor constraintEqualToAnchor:view.bottomAnchor constant:-16],
    ]];
    return view;
}

// The services that can be set up: those with no account yet, and those with one account for each
// logbook (QRZ.com Logbook, LoTW), which can always have another.
- (void)fillAddChoices:(Scope)scope {
    std::vector<const Integration *> services = integrations::supportedIntegrations(scope);
    NSView *lastInGroup = nil;
    for (const char *category : kCategoryOrder) {
        NSTextField *heading = nil;
        for (const Integration *in : services) {
            if (in->category != category) continue;
            std::vector<ai::Account> have = accountsOf(*in);
            if (!have.empty() && !in->manyAccounts()) continue;
            if (!heading) {
                heading = [NSTextField labelWithString:categoryTitle(category)];
                heading.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize weight:NSFontWeightSemibold];
                heading.textColor = theme::faint();
                heading.identifier = [@"settings.accounts.add.group." stringByAppendingString:@(category)];
                if (lastInGroup) [_addChoices setCustomSpacing:16 afterView:lastInGroup];
                [_addChoices addArrangedSubview:heading];
                [_addHeadings addObject:heading];
            }
            ADIFChoiceCard *card = [self choiceCardFor:*in have:have.size()];
            card.heading = heading;
            [_addChoices addArrangedSubview:card];
            [card.widthAnchor constraintEqualToAnchor:_addChoices.widthAnchor].active = YES;
            [_addCards addObject:card];
            lastInGroup = card;
        }
    }
    _addNone = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _addNone.identifier = @"settings.accounts.add.none";
    [_addChoices addArrangedSubview:_addNone];
    [_addNone.widthAnchor constraintEqualToAnchor:_addChoices.widthAnchor].active = YES;
    _addNone.stringValue = _addCards.count ? @"" : T(@"Every service is set up.");
    _addNone.hidden = _addCards.count > 0;
}

// A service's card: its logo (a symbol for now), name and line, what it can do, and a chevron.
- (ADIFChoiceCard *)choiceCardFor:(const Integration &)in have:(size_t)have {
    ADIFChoiceCard *card = [[ADIFChoiceCard alloc] initWithFrame:NSZeroRect];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.identifier = [@"accounts.add." stringByAppendingString:ADIFString(in.id)];
    NSString *name = T(ADIFString(in.name)), *purpose = T(ADIFString(in.purpose));
    NSImageView *icon = [NSImageView imageViewWithImage:settingsGlyph(ADIFString(in.symbol), NSColor.labelColor, 20)];
    [icon.widthAnchor constraintEqualToConstant:28].active = YES;
    NSTextField *title = [NSTextField labelWithString:name];
    title.font = [NSFont systemFontOfSize:NSFont.systemFontSize weight:NSFontWeightSemibold];
    NSTextField *line = [NSTextField wrappingLabelWithString:purpose];
    line.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
    line.textColor = theme::faint();
    [line setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSStackView *tags = [[NSStackView alloc] initWithFrame:NSZeroRect];
    tags.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    tags.spacing = 5;
    NSMutableArray<NSString *> *tagNames = [NSMutableArray array];
    uint32_t caps = integrations::capabilities(in);
    for (ai::Capability c : ai::kCapabilities) {
        if (!(caps & c)) continue;
        ADIFCapabilityPill *tag = capabilityPill(in, c);
        [tags addArrangedSubview:tag];
        [tagNames addObject:tag.title];
    }
    if (!tags.arrangedSubviews.count) {
        NSTextField *none = [NSTextField labelWithString:T(@"Sign-in only in this version of ADIF Lint")];
        none.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
        none.textColor = theme::faint();
        [tags addArrangedSubview:none];
    }
    NSMutableArray<NSView *> *lines = [NSMutableArray arrayWithObjects:title, line, tags, nil];
    NSMutableArray<NSString *> *notes = [NSMutableArray array];
    if (in.manyAccounts() && have) [notes addObject:TP(@"{n} logbook is set up: this adds another.", @"{n} logbooks are set up: this adds another.", (long long)have)];
    if (const Integration *with = in.companionOf.empty() ? nullptr : integrations::find(in.companionOf))
        [notes addObject:TF(@"Works with your {name} account.", @{@"name" : T(ADIFString(with->name))})];
    if (notes.count) {
        NSTextField *note = [NSTextField wrappingLabelWithString:[notes componentsJoinedByString:@" "]];
        note.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
        note.textColor = theme::faint();
        [note setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
        [lines addObject:note];
    }
    NSStackView *text = [NSStackView stackViewWithViews:lines];
    text.orientation = NSUserInterfaceLayoutOrientationVertical;
    text.alignment = NSLayoutAttributeLeading;
    text.spacing = 3;
    [text setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSImageView *chevron = [NSImageView imageViewWithImage:settingsGlyph(@"chevron.right", theme::faint(), 12)];
    [chevron setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSStackView *row = [NSStackView stackViewWithViews:@[ icon, text, chevron ]];
    row.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    row.alignment = NSLayoutAttributeCenterY;
    row.spacing = 12;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:row];
    [NSLayoutConstraint activateConstraints:@[
        [row.topAnchor constraintEqualToAnchor:card.topAnchor constant:12], [row.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-12],
        [row.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [row.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14]
    ]];
    card.searchText = [@[ name, purpose, [tagNames componentsJoinedByString:@" "], ADIFString(in.id) ] componentsJoinedByString:@" "];
    card.accessibilityLabel = name;
    card.accessibilityHelp = purpose;
    card.toolTip = T(ADIFString(in.help));
    const Integration *chosen = &in;  // the catalog's entries last as long as the plugin
    __weak ADIFSettingsPanel *weakSelf = self;
    card.onPress = ^{ [weakSelf showAddForm:chosen]; };
    return card;
}

- (void)addSearchChanged:(id)sender {
    NSString *query = [_addSearch.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    NSUInteger shown = 0;
    for (ADIFChoiceCard *card in _addCards) {
        BOOL hit = !query.length || [card.searchText rangeOfString:query options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch].location != NSNotFound;
        card.hidden = !hit;
        shown += hit;
    }
    for (NSView *heading in _addHeadings) {
        BOOL any = NO;
        for (ADIFChoiceCard *card in _addCards) any |= card.heading == heading && !card.hidden;
        heading.hidden = !any;
    }
    _addNone.stringValue = shown ? @"" : _addCards.count ? T(@"No service matches.") : T(@"Every service is set up.");
    _addNone.hidden = shown > 0;
}

// The second step: the chosen service's credentials, in the same card an account has in the list.
- (NSView *)addFormView {
    NSView *view = [[NSView alloc] initWithFrame:NSZeroRect];
    NSTextField *title = [NSTextField labelWithString:T(@"Add Account")];
    title.font = [NSFont systemFontOfSize:17 weight:NSFontWeightSemibold];
    _addFormStack = [[NSStackView alloc] initWithFrame:NSZeroRect];
    _addFormStack.orientation = NSUserInterfaceLayoutOrientationVertical;
    _addFormStack.alignment = NSLayoutAttributeLeading;
    _addFormStack.identifier = @"settings.accounts.add.form";
    for (NSView *v in @[ title, _addFormStack ]) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [view addSubview:v];
    }
    [NSLayoutConstraint activateConstraints:@[
        [title.topAnchor constraintEqualToAnchor:view.topAnchor constant:20],
        [title.leadingAnchor constraintEqualToAnchor:view.leadingAnchor constant:22],
        [_addFormStack.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:14],
        [_addFormStack.leadingAnchor constraintEqualToAnchor:view.leadingAnchor constant:20],
        [_addFormStack.trailingAnchor constraintEqualToAnchor:view.trailingAnchor constant:-20],
    ]];
    NSLayoutConstraint *bottom = [_addFormStack.bottomAnchor constraintLessThanOrEqualToAnchor:view.bottomAnchor constant:-16];
    bottom.priority = NSLayoutPriorityDefaultHigh;  // a card grown by a failure line overflows rather than breaks the layout
    bottom.active = YES;
    return view;
}

- (void)showAddForm:(const Integration *)in {
    if (!_addSheet || !in) return;
    for (NSView *v in [_addFormStack.arrangedSubviews copy]) {
        [_addFormStack removeArrangedSubview:v];
        [v removeFromSuperview];
    }
    ADIFAccountCard *card = [[ADIFAccountCard alloc] initWithIntegration:in label:@"" isNew:YES inSheet:YES owner:self];
    card.identifier = [accountIdentifier(in->id, nil) stringByAppendingString:@".new"];
    _pendingAccount = card;
    [_addFormStack addArrangedSubview:card];
    [card.widthAnchor constraintEqualToAnchor:_addFormStack.widthAnchor].active = YES;
    _addChooser.hidden = YES;
    _addForm.hidden = NO;
    [card refreshFromStore];
    [_addForm layoutSubtreeIfNeeded];
    [self fitAddSheet:_addForm.fittingSize.height + 40];  // room for a failure line under the fields
    [card focusFirstField];
}

// The sheet's height (its width stays), keeping its top edge where it is.
- (void)fitAddSheet:(CGFloat)height {
    NSWindow *sheet = _addSheet;
    if (!sheet) return;
    NSRect content = [sheet contentRectForFrameRect:sheet.frame];
    CGFloat want = MAX(260, height);
    if (fabs(NSHeight(content) - want) < 1) return;
    content.origin.y += NSHeight(content) - want;
    content.size.height = want;
    [sheet setFrame:[sheet frameRectForContentRect:content] display:YES animate:sheet.visible];
}

- (void)closeAddSheet:(id)sender {
    NSWindow *sheet = _addSheet;
    if (!sheet) return;
    if (sheet.sheetParent) {
        [sheet.sheetParent endSheet:sheet returnCode:NSModalResponseCancel];
    } else {
        [sheet orderOut:nil];
        [self addSheetEnded:sheet];
    }
}

- (void)addSheetEnded:(NSWindow *)sheet {
    if (_addSheet != sheet) return;
    _addSheet = nil;
    _addChooser = _addForm = nil;
    _addChoices = _addFormStack = nil;
    _addSearch = nil;
    _addNone = nil;
    _addCards = nil;
    _addHeadings = nil;
    _pendingAccount = nil;
    _addDirect = NO;
}

// ── The lists ──

// The accounts' cards, in order; a card is made for an account the first time it is listed.
- (void)rebuildAccounts {
    if (!_accountList || _dragCard) return;
    [self fillList:_accountList scope:Scope::Account];
    BOOL none = _accountList.arrangedSubviews.count == 0;
    _accountEmpty.stringValue = none ? T(@"No accounts are set up. Choose Add to set one up.") : @"";
    _accountEmpty.hidden = !none;
    NSString *problem = integrations::problem();
    _accountProblem.stringValue = problem ? TF(@"ADIFLint-integrations.json could not be read ({why}), so changes here are not kept. Correct or "
                                               @"remove the file, then open Settings again.",
                                               @{@"why" : problem})
                                          : @"";
    _accountProblem.hidden = problem == nil;
    [self refreshLookupPills];
    spotfeeds::accountsChanged();
    if (_spotsCards) [self fillSpots];  // ClubsOTA's and HRDLog.net's spot cards follow their accounts
}

- (void)fillList:(NSStackView *)list scope:(Scope)scope {
    if (!list) return;
    NSMutableArray<ADIFAccountCard *> *wanted = [NSMutableArray array];
    for (const ai::Account &a : integrations::listed(scope)) {
        const Integration *in = integrations::find(a.integration);
        if (!in) continue;
        NSString *label = ADIFString(a.label), *key = accountKey(a.integration, label);
        ADIFAccountCard *card = _accountCards[key];
        if (!card) {
            card = [[ADIFAccountCard alloc] initWithIntegration:in label:label isNew:NO inSheet:NO owner:self];
            card.identifier = accountIdentifier(a.integration, label);
            _accountCards[key] = card;
        }
        [card refreshFromStore];
        [wanted addObject:card];
    }
    for (NSString *key in [_accountCards.allKeys copy]) {
        ADIFAccountCard *card = _accountCards[key];
        if (card.integration->scope != scope || [wanted containsObject:card]) continue;
        [_accountCards removeObjectForKey:key];
        [card removeFromSuperview];
    }
    for (NSView *v in [list.arrangedSubviews copy]) [list removeArrangedSubview:v];
    for (ADIFAccountCard *card in wanted) {
        if (card.superview != list) {
            [list addSubview:card];
            [card.widthAnchor constraintEqualToAnchor:list.widthAnchor].active = YES;
        }
        [list addArrangedSubview:card];
    }
}

// "Used for lookup" on the first card, in the list's order on screen, of a callbook account that is on: the one Look up
// uses. It follows a card being dragged.
- (void)refreshLookupPills {
    BOOL found = NO;
    for (NSView *v in _accountList.arrangedSubviews) {
        if (![v isKindOfClass:ADIFAccountCard.class]) continue;
        ADIFAccountCard *card = (ADIFAccountCard *)v;
        const Integration &in = *card.integration;
        ai::Account account{in.id, ADIFStd(card.label), integrations::enabled(in.id, card.storeLabel)};
        BOOL uses = !found && (integrations::capabilities(in) & ai::kCallbookLookup) && integrations::usable(account);
        found |= uses;
        if (card.lookup != uses) {
            card.lookup = uses;
            [card refreshFromStore];
        }
    }
}

- (NSStackView *)listForCard:(ADIFAccountCard *)card {
    return _accountList;
}

// ── Dragging a card into place ──

// Picked up: the card is drawn lifted above the list, following the pointer, and its place in the list is a gap.
- (void)accountCard:(ADIFAccountCard *)card beginDragAt:(NSPoint)point {
    if (_dragCard) [self accountCardEndDrag:_dragCard];  // one left unfinished (its release never came): dropped where it is
    NSStackView *list = [self listForCard:card];
    if (card.isNew || list != _accountList || list.arrangedSubviews.count < 2 || [list.arrangedSubviews indexOfObject:card] == NSNotFound)
        return;
    _dragCard = card;
    _dragWasExpanded = card.expanded;
    if (card.expanded) [card setExpanded:NO];  // lifted closed, its heading under the pointer
    [list layoutSubtreeIfNeeded];
    NSRect frame = card.frame;
    NSImage *picture = nil;
    if (NSBitmapImageRep *rep = [card bitmapImageRepForCachingDisplayInRect:card.bounds]) {
        [card cacheDisplayInRect:card.bounds toBitmapImageRep:rep];
        picture = [[NSImage alloc] initWithSize:card.bounds.size];
        [picture addRepresentation:rep];
    }
    ADIFDragGhost *ghost = [[ADIFDragGhost alloc] initWithFrame:frame image:picture];
    [list addSubview:ghost positioned:NSWindowAbove relativeTo:nil];
    _dragGhost = ghost;
    _dragGrab = NSMakePoint(point.x - NSMinX(frame), MAX(0, MIN(NSHeight(frame), point.y - NSMinY(frame))));
    card.placeholder = YES;
    [NSCursor.closedHandCursor push];
    animate(list, 0.12, ^{ ghost.frame = NSInsetRect(frame, -3, -2); }, nil);
}

// The pointer moved: the picture follows it up and down, the list scrolls at its edges, and the cards make room where it
// would drop.
- (void)accountCard:(ADIFAccountCard *)card dragTo:(NSPoint)point event:(NSEvent *)event {
    if (card != _dragCard) return;
    NSStackView *list = _accountList;
    if (event && [_settingsScroll.contentView autoscroll:event]) point = [list convertPoint:event.locationInWindow fromView:nil];
    NSRect f = _dragGhost.frame;
    f.origin.y = MAX(-NSHeight(f) / 2, MIN(NSHeight(list.bounds) - NSHeight(f) / 2, point.y - _dragGrab.y));
    _dragGhost.frame = f;
    CGFloat middle = NSMidY(f);
    NSInteger index = 0;
    for (NSView *v in list.arrangedSubviews) {
        if (v == card) continue;
        CGFloat m = NSMidY(v.frame);
        if (list.isFlipped ? m < middle : m > middle) ++index;
    }
    NSInteger from = (NSInteger)[list.arrangedSubviews indexOfObject:card];
    if (from == NSNotFound || from == index) return;
    animate(list, 0.18,
            ^{
                [list removeArrangedSubview:card];
                [list insertArrangedSubview:card atIndex:MIN(index, (NSInteger)list.arrangedSubviews.count)];
                [list layoutSubtreeIfNeeded];
            },
            nil);
    [list addSubview:_dragGhost positioned:NSWindowAbove relativeTo:nil];  // still above the cards
    [self refreshLookupPills];
}

// Dropped: the picture settles into the gap, the card shows again, and the order is kept.
- (void)accountCardEndDrag:(ADIFAccountCard *)card {
    if (card != _dragCard) return;
    [NSCursor pop];
    ADIFDragGhost *ghost = _dragGhost;
    BOOL reopen = _dragWasExpanded;
    _dragCard = nil;
    _dragGhost = nil;
    NSStackView *list = _accountList;
    [list layoutSubtreeIfNeeded];
    NSRect target = card.frame;
    animate(list, 0.15, ^{ ghost.frame = target; },
            ^{
                [ghost removeFromSuperview];
                card.placeholder = NO;
                if (reopen) [card setExpanded:YES];
            });
    [self accountCardDropped:card];
}

// The heading's menu (and VoiceOver's actions): a step up or down, or to the top.
- (void)accountCard:(ADIFAccountCard *)card movedBy:(NSInteger)steps {
    NSStackView *list = [self listForCard:card];
    NSInteger from = (NSInteger)[list.arrangedSubviews indexOfObject:card];
    if (from == NSNotFound || card.isNew || _dragCard) return;
    NSInteger to = MAX(0, MIN((NSInteger)list.arrangedSubviews.count - 1, from + steps));
    if (to == from) return;
    animate(list, 0.18,
            ^{
                [list removeArrangedSubview:card];
                [list insertArrangedSubview:card atIndex:to];
                [list layoutSubtreeIfNeeded];
            },
            nil);
    [self accountCardDropped:card];
}

// The order on screen is kept (the accounts not on this page keep theirs, after them).
- (void)accountCardDropped:(ADIFAccountCard *)card {
    std::string before = lookupKey();
    std::vector<std::pair<std::string, std::string>> shown;
    for (NSView *v in _accountList.arrangedSubviews)
        if ([v isKindOfClass:ADIFAccountCard.class]) shown.emplace_back(((ADIFAccountCard *)v).integrationId, ADIFStd(((ADIFAccountCard *)v).label));
    integrations::setOrder(shown);
    [self refreshLookupPills];
    [self summarize];
    if (self.onAccountsChanged) self.onAccountsChanged(lookupKey() != before);
}

// ── A card's actions ──

// Save: a new account's sign-in must have worked (unless the service has no test); an existing one's fields are kept as
// they are when left blank, the saved password included.
- (void)accountCardSave:(ADIFAccountCard *)card {
    const Integration &in = *card.integration;
    BOOL apiKey = in.credential == ai::CredentialKind::ApiKey, server = in.credential == ai::CredentialKind::Server;
    if (card.isNew && canTest(in) && card.state != ADIFAccountSignedIn && card.state != ADIFAccountSaveFailed) return;  // Save waits for a sign-in
    NSString *label = card.isNew ? card.typedLabel : card.label;
    NSString *storeLabel = label.length ? label : nil;
    NSString *user = card.typedUser, *secret = card.typedSecret;
    NSString *error = nil;
    if (card.isNew && in.manyAccounts() && !label.length && integrations::savedSecret(in, nil).length && !integrations::testing(in, nil))
        error = T(@"Enter the callsign of the log this key is for.");
    else if (label.length && !ai::validLabel(ADIFStd(label)))
        error = T(@"A log is named by its callsign, such as KW9D.");
    else if (card.isNew && integrations::saved(in, storeLabel) && !integrations::testing(in, storeLabel))
        error = T(@"That log already has an account.");
    else if (!card.isNew) {
        if (!user.length && !apiKey) user = integrations::savedUser(in, storeLabel) ?: @"";
        if (!secret.length) secret = integrations::savedSecret(in, storeLabel) ?: @"";
    }
    if (server && !error) {
        NSURL *url = [NSURL URLWithString:user];
        if (!user.length || !([url.scheme isEqualToString:@"http"] || [url.scheme isEqualToString:@"https"]) || !url.host.length)
            error = T(@"Enter the server's address, such as http://localhost:3000.");
    }
    if (!error && !secret.length && !server) error = T(@"Enter both fields.");
    if (!error && !apiKey && !user.length) error = T(@"Enter both fields.");
    if (error) {
        card.state = ADIFAccountSaveFailed;
        card.note = error;
        [card refreshFromStore];
        return;
    }
    std::string before = lookupKey();
    NSString *saveError = nil;
    if (!integrations::saveCredential(in, user, secret, storeLabel, &saveError)) {
        card.state = ADIFAccountSaveFailed;
        card.note = saveError ?: T(@"Could not save.");
        [card refreshFromStore];
        return;
    }
    if (card.isNew) {
        integrations::added(in.id, storeLabel);
        [self closeAddSheet:nil];
        [self rebuildAccounts];
        ADIFAccountCard *saved = _accountCards[accountKey(in.id, storeLabel)];
        saved.state = card.state == ADIFAccountSignedIn ? ADIFAccountSignedIn : ADIFAccountSaved;
        saved.note = card.note;
        [saved refreshFromStore];
        [self openGroup:@"settings.accounts"];
        [_settingsScroll layoutSubtreeIfNeeded];
        [saved scrollRectToVisible:saved.bounds];
    } else {
        card.state = ADIFAccountSaved;
        card.note = @"";
        [card reloadFields];  // the password typed is not kept in the window
        [self rebuildAccounts];
    }
    [self summarize];
    if (self.onChanged) self.onChanged(in.legacySource);
    if (self.onAccountsChanged) self.onAccountsChanged(lookupKey() != before);
}

// Test Sign-In: the typed username and password stand in for the saved ones, which are not changed by a test.
- (void)accountCardTest:(ADIFAccountCard *)card {
    const Integration &in = *card.integration;
    NSString *label = card.isNew ? card.typedLabel : card.label;
    NSString *storeLabel = label.length ? label : nil;
    NSString *user = card.typedUser, *secret = card.typedSecret;
    if (!card.isNew) {
        if (!user.length) user = integrations::savedUser(in, storeLabel) ?: @"";
        if (!secret.length) secret = integrations::savedSecret(in, storeLabel) ?: @"";
    }
    NSString *testedUser = [user copy], *testedSecret = [secret copy], *testedLabel = [label copy] ?: @"";
    NSUInteger generation = ++card.testGeneration;
    card.state = ADIFAccountTesting;
    card.note = @"";
    [card refreshFromStore];
    __weak ADIFAccountCard *weakCard = card;
    __weak ADIFSettingsPanel *weakSelf = self;
    integrations::testCredential(in, storeLabel, user, secret, ^(BOOL ok, NSString *message) {
        ADIFAccountCard *c = weakCard;
        ADIFSettingsPanel *panel = weakSelf;
        if (!c || !panel || c.testGeneration != generation) return;  // a later test, or the card is gone
        const Integration &i = *c.integration;
        NSString *nowUser = c.typedUser, *nowSecret = c.typedSecret, *nowLabel = c.isNew ? c.typedLabel : c.label;
        if (!c.isNew) {
            NSString *saved = nowLabel.length ? nowLabel : nil;
            if (!nowUser.length) nowUser = integrations::savedUser(i, saved) ?: @"";
            if (!nowSecret.length) nowSecret = integrations::savedSecret(i, saved) ?: @"";
        }
        BOOL unchanged = [nowUser isEqualToString:testedUser] && [nowSecret isEqualToString:testedSecret] && [nowLabel isEqualToString:testedLabel];
        c.state = unchanged ? (ok ? ADIFAccountSignedIn : ADIFAccountSignInFailed) : ADIFAccountNone;
        c.note = unchanged ? (message ?: @"") : T(@"Credentials changed during the test. Test again.");
        [c refreshFromStore];
        [panel summarize];
    });
}

// Remove: the account's credential is deleted, and it leaves the list (and Look up moves on to the next callbook).
- (void)accountCardRemove:(ADIFAccountCard *)card {
    const Integration &in = *card.integration;
    std::string before = lookupKey();
    integrations::remove(in.id, card.storeLabel);
    [self rebuildAccounts];
    [self summarize];
    if (self.onChanged) self.onChanged(in.legacySource);
    if (self.onAccountsChanged) self.onAccountsChanged(lookupKey() != before);
}

// Back (or Cancel, when Add Account opened at this service): the account being set up is dropped.
- (void)accountCardCancel:(ADIFAccountCard *)card {
    if (card != _pendingAccount) return;
    if (_addDirect) {
        [self closeAddSheet:nil];
        return;
    }
    [_addFormStack removeArrangedSubview:card];
    [card removeFromSuperview];
    _pendingAccount = nil;
    _addForm.hidden = YES;
    _addChooser.hidden = NO;
    [self fitAddSheet:560];
    [_addSheet makeFirstResponder:_addSearch];
}

- (void)accountCardToggled:(ADIFAccountCard *)card on:(BOOL)on {
    std::string before = lookupKey();
    integrations::setEnabled(card.integrationId, card.storeLabel, on);
    [card refreshFromStore];
    [self refreshLookupPills];
    [self summarize];
    if (self.onChanged) self.onChanged(card.integration->legacySource);
    if (self.onAccountsChanged) self.onAccountsChanged(lookupKey() != before);
}

// ── Profiles ──

// The Profiles section: a card for each station profile, and Add beside its heading.
- (NSStackView *)profilesSection {
    _profileList = cardList(@"settings.profiles.list");
    _profilesEmpty = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _profilesEmpty.identifier = @"settings.profiles.none";
    _profilesStatus = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _profilesStatus.identifier = @"settings.profiles.status";
    NSButton *add = [NSButton buttonWithTitle:T(@"Add...") target:self action:@selector(addProfile:)];
    add.identifier = @"settings.profiles.add";
    std::string file = station::profilesFile();
    NSView *help = explained(@"Your station's fields for different places, rigs or callsigns: home, portable, a club station. New QSO's Station popup "
                             @"and Start Activation write them into each QSO. Each profile also chooses the TQSL certificate its LoTW uploads "
                             @"sign with (its passphrase asked for when it has one, and kept in your Keychain), and the QRZ.com Logbook and "
                             @"LoTW accounts its QSOs use.",
                             file.empty() ? @"" : TF(@"Kept in {path}", @{@"path" : ADIFString(file).stringByAbbreviatingWithTildeInPath}));
    return sectionGroup(N(@"Station Profiles"), @"rectangle.stack.person.crop", @[ help, _profilesStatus, _profilesEmpty, _profileList ],
                        @"settings.profiles", NO, add);
}

// A card for each profile, in the file's order; a card with unsaved changes keeps them.
- (void)rebuildProfiles {
    if (!_profileList) return;
    std::vector<adif::StationProfile> list = station::profiles();
    NSInteger chosen = station::chosenProfile();
    NSMutableArray<ADIFProfileCard *> *wanted = [NSMutableArray array];
    for (size_t i = 0; i < list.size(); ++i) {
        NSString *name = ADIFString(list[i].name);
        ADIFProfileCard *card = nil;
        for (ADIFProfileCard *c in _profileCards)
            if ([c.profileName isEqualToString:name] && ![wanted containsObject:c]) card = c;
        if (!card) card = [[ADIFProfileCard alloc] initWithProfile:list[i] owner:self];
        [card loadProfile:list[i] chosen:chosen == (NSInteger)i + 1];
        card.identifier = [@"settings.profile." stringByAppendingString:name];
        [wanted addObject:card];
    }
    for (ADIFProfileCard *card in _profileCards)
        if (![wanted containsObject:card]) [card removeFromSuperview];
    for (NSView *v in [_profileList.arrangedSubviews copy]) [_profileList removeArrangedSubview:v];
    for (ADIFProfileCard *card in wanted) {
        if (card.superview != _profileList) {
            [_profileList addSubview:card];
            [card.widthAnchor constraintEqualToAnchor:_profileList.widthAnchor].active = YES;
        }
        [_profileList addArrangedSubview:card];
    }
    [_profileCards setArray:wanted];
    _profilesEmpty.stringValue = wanted.count ? @"" : T(@"No profiles yet. Choose Add to make one from Your Station's callsign and grid.");
    _profilesEmpty.hidden = wanted.count > 0;
}

- (void)setProfilesStatus:(NSString *)text failed:(BOOL)failed {
    _profilesStatus.stringValue = text ?: @"";
    _profilesStatus.textColor = failed ? theme::error() : theme::faint();
}

- (ADIFProfileCard *)profileCardNamed:(NSString *)name {
    for (ADIFProfileCard *card in _profileCards)
        if ([card.profileName isEqualToString:name]) return card;
    return nil;
}

// Add: a profile with Your Station's callsign and grid, open with its name chosen to be typed over.
- (void)addProfile:(id)sender {
    std::vector<adif::StationProfile> list = station::profiles();
    adif::StationProfile p;
    p.name = adif::newProfileName(list);
    p.set("STATION_CALLSIGN", adifhost::setting("stationCall"));
    p.set("MY_GRIDSQUARE", adifhost::setting("stationGrid"));
    list.push_back(p);
    if (!station::saveProfiles(list)) {
        [self setProfilesStatus:T(@"The profiles file could not be written.") failed:YES];
        return;
    }
    [self rebuildProfiles];
    [self summarize];
    [self setProfilesStatus:T(@"Added a profile with Your Station's callsign and grid: name it, then fill in the rest.") failed:NO];
    ADIFProfileCard *card = [self profileCardNamed:ADIFString(p.name)];
    [card setExpanded:YES];
    [_settingsScroll layoutSubtreeIfNeeded];
    [card scrollRectToVisible:card.bounds];
    [card focusName];
}

// The saved profiles and the index of the card's, or NSNotFound when it is gone (removed elsewhere).
- (NSUInteger)profileIndex:(ADIFProfileCard *)card in:(const std::vector<adif::StationProfile> &)list {
    std::string name = ADIFStd(card.profileName);
    for (size_t i = 0; i < list.size(); ++i)
        if (list[i].name == name) return i;
    return NSNotFound;
}

- (void)profileCardSave:(ADIFProfileCard *)card {
    std::vector<adif::StationProfile> list = station::profiles();
    NSUInteger index = [self profileIndex:card in:list];
    if (index == NSNotFound) {
        [card setStatus:T(@"This profile is no longer in the profiles file.") failed:YES];
        return;
    }
    adif::StationProfile p = list[index];
    NSString *problem = nil;
    NSView *field = nil;
    if (![card apply:&p problem:&problem field:&field]) {
        [card setStatus:problem failed:YES];
        [self.view.window makeFirstResponder:field];
        return;
    }
    std::string nameProblem = adif::profileNameProblem(list, index, p.name);
    if (!nameProblem.empty()) {
        [card setStatus:ADIFString(nameProblem) failed:YES];
        [card focusName];
        return;
    }
    BOOL chosen = station::chosenProfile() == (NSInteger)index + 1;
    BOOL renamed = p.name != list[index].name;
    list[index] = p;
    if (!station::saveProfiles(list)) {
        [card setStatus:T(@"The profiles file could not be written.") failed:YES];
        return;
    }
    if (chosen && renamed) station::chooseProfile((NSInteger)index + 1);  // New QSO keeps it under its new name
    card.profileName = ADIFString(p.name);
    [self rebuildProfiles];
    [card setStatus:TF(@"Saved {name}.", @{@"name" : card.profileName}) failed:NO];
    [self summarize];
}

- (void)profileCardRevert:(ADIFProfileCard *)card {
    std::vector<adif::StationProfile> list = station::profiles();
    NSUInteger index = [self profileIndex:card in:list];
    if (index == NSNotFound) return;
    [card loadProfile:list[index] chosen:station::chosenProfile() == (NSInteger)index + 1];
    [card setStatus:@"" failed:NO];
}

// Use for New QSO: New QSO's Station popup chooses it (and Operating Aids' scripts follow).
- (void)profileCardUse:(ADIFProfileCard *)card {
    std::vector<adif::StationProfile> list = station::profiles();
    NSUInteger index = [self profileIndex:card in:list];
    if (index == NSNotFound) return;
    station::chooseProfile((NSInteger)index + 1);
    [self rebuildProfiles];
    [card setStatus:TF(@"New QSO now writes {name}'s fields.", @{@"name" : card.profileName}) failed:NO];
}

- (void)profileCardDuplicate:(ADIFProfileCard *)card {
    std::vector<adif::StationProfile> list = station::profiles();
    NSUInteger index = [self profileIndex:card in:list];
    if (index == NSNotFound) return;
    adif::StationProfile copy = list[index];
    std::string base = copy.name + " " + tr("copy");
    copy.name = base;
    for (int n = 2; !adif::profileNameProblem(list, SIZE_MAX, copy.name).empty(); ++n) copy.name = base + " " + std::to_string(n);
    list.insert(list.begin() + (long)index + 1, copy);
    if (!station::saveProfiles(list)) {
        [card setStatus:T(@"The profiles file could not be written.") failed:YES];
        return;
    }
    [self rebuildProfiles];
    [self summarize];
    ADIFProfileCard *made = [self profileCardNamed:ADIFString(copy.name)];
    [made setExpanded:YES];
    [made setStatus:TF(@"A copy of {name}: rename it, then change what differs.", @{@"name" : card.profileName}) failed:NO];
    [_settingsScroll layoutSubtreeIfNeeded];
    [made scrollRectToVisible:made.bounds];
    [made focusName];
}

- (void)profileCardRemove:(ADIFProfileCard *)card {
    std::vector<adif::StationProfile> list = station::profiles();
    NSUInteger index = [self profileIndex:card in:list];
    if (index == NSNotFound) return;
    NSString *name = card.profileName;
    list.erase(list.begin() + (long)index);
    if (!station::saveProfiles(list)) {
        [card setStatus:T(@"The profiles file could not be written.") failed:YES];
        return;
    }
    [self rebuildProfiles];
    [self summarize];
    [self setProfilesStatus:TF(@"Removed {name}.", @{@"name" : name}) failed:NO];
}

// The certificate chosen in a card's popup, kept at once: one whose key has a passphrase that none saved unlocks asks
// for it first (a sheet over Settings), and Cancel there leaves the profile's certificate as it was. `ask`: Enter
// Passphrase..., to give another.
- (void)profileCard:(ADIFProfileCard *)card choseCertificate:(const adif::TqslCertificate *)chosen ask:(BOOL)ask {
    std::vector<adif::StationProfile> list = station::profiles();
    NSUInteger index = [self profileIndex:card in:list];
    if (index == NSNotFound) return;
    std::string name = list[index].name;
    __weak ADIFSettingsPanel *weakSelf = self;
    __weak ADIFProfileCard *weakCard = card;
    void (^keep)(const std::string &, const std::string &) = ^(const std::string &call, const std::string &serial) {
        std::vector<adif::StationProfile> now = station::profiles();
        for (adif::StationProfile &q : now)
            if (q.name == name) q.tqslCall = call, q.tqslSerial = serial;
        if (!station::saveProfiles(now)) {
            [weakCard setStatus:T(@"The profiles file could not be written.") failed:YES];
            return;
        }
        [weakSelf rebuildProfiles];
        bool kept = !call.empty() && ADIFTqslPassphrase(ADIFString(call));
        [weakCard setStatus:ADIFString(call.empty() ? trf("Saved {name}: its uploads sign with the Station Location's own certificate.", {{"name", name}})
                                       : kept       ? trf("Saved {name}: its uploads sign with the {call} certificate, its passphrase in your Keychain.",
                                                          {{"name", name}, {"call", call}})
                                                    : trf("Saved {name}: its uploads sign with the {call} certificate.", {{"name", name}, {"call", call}}))
                     failed:NO];
    };
    if (!chosen) {
        keep("", "");
        return;
    }
    adif::TqslCertificate cert = *chosen;
    tqslcert::ensurePassphrase(self.view.window, cert, ask, ^(bool ready) {
        if (ready) keep(cert.call, cert.serial);
        else [weakSelf rebuildProfiles];  // cancelled: the popup shows the profile's certificate again
    });
}

- (void)profileCardForgetPassphrase:(ADIFProfileCard *)card call:(NSString *)call {
    ADIFForgetTqslPassphrase(call);
    [self rebuildProfiles];
    [card setStatus:TF(@"The {call} certificate's passphrase was removed from your Keychain.", @{@"call" : call}) failed:NO];
}

// Settings at its Profiles: the profile named opened (or the list), at its Station Facts.
- (void)showProfile:(NSString *)name facts:(BOOL)facts {
    [self rebuildProfiles];
    [self selectCategory:@"profiles"];
    [_view layoutSubtreeIfNeeded];
    ADIFProfileCard *card = name.length ? [self profileCardNamed:name] : nil;
    if (!card && facts) card = _profileCards.firstObject;
    if (!card) {
        if (facts) [self setProfilesStatus:T(@"Add a profile first: Station Facts belong to a station profile.") failed:NO];
        [self openGroup:@"settings.profiles"];
        return;
    }
    [card setExpanded:YES];
    [_settingsScroll layoutSubtreeIfNeeded];
    if (facts) [card showFacts];
    else [card scrollRectToVisible:card.bounds];
}

- (NSStackView *)spotsSection {
    NSView *help = explained(@"Where the Map's Spots layer gets its spots, and where New QSO's Spot when logging posts. Switch a source off to keep "
                             @"it without using it.",
                             @"Nothing is fetched until you tick Show under Spots on the Map, and only while the Map is open; nothing at all in "
                             @"Offline Mode. Spothole and PSKReporter are always here; add DX cluster nodes (as many as you like, each its own "
                             @"connection) and ClubsOTA with Add.... ClubsOTA and HRDLog.net show here when their accounts are set up.");
    _spotsSpothole = [self toggleWithAction:@selector(spotsChanged:)];
    _spotsSpothole.identifier = @"settings.spots.spothole";
    _spotsPsk = [self toggleWithAction:@selector(spotsChanged:)];
    _spotsPsk.identifier = @"settings.spots.psk";
    _spotsClubsota = [self toggleWithAction:@selector(spotsChanged:)];
    _spotsClubsota.identifier = @"settings.spots.clubsota";
    _spotsHrdlog = [self toggleWithAction:@selector(spotsChanged:)];
    _spotsHrdlog.identifier = @"settings.spots.hrdlog";
    _spotsNodeSwitches = [NSMutableDictionary dictionary];
    _spotsCards = cardList(@"settings.spots.cards");
    _spotsAdd = [NSButton buttonWithTitle:T(@"Add...") target:self action:@selector(showAddSpotSource:)];
    _spotsAdd.identifier = @"settings.spots.add";
    _spotsListPage = [NSStackView stackViewWithViews:@[ help, _spotsCards ]];
    _spotsListPage.orientation = NSUserInterfaceLayoutOrientationVertical;
    _spotsListPage.alignment = NSLayoutAttributeLeading;
    _spotsListPage.spacing = 10;
    _spotsListPage.detachesHiddenViews = YES;
    _spotsListPage.identifier = @"settings.spots.list";
    for (NSView *row in _spotsListPage.arrangedSubviews) [row.widthAnchor constraintEqualToAnchor:_spotsListPage.widthAnchor].active = YES;
    if (!_spotsObserver)
        _spotsObserver = [[NSNotificationCenter defaultCenter] addObserverForName:ADIFSpotsChangedNotification
                                                                           object:nil
                                                                            queue:nil
                                                                       usingBlock:^(NSNotification *) { [self fillSpotsStatus]; }];
    _spotsPages = [NSMutableDictionary dictionary];
    // Spothole: which of its spots to ask for.
    _spotsSpotholePrograms = [ADIFWrappingCheckbox boxWithTitle:@"Programs' spots: POTA, WWFF, GMA, WWBOTA, IOTA and the others it gathers (never SOTA)"
                                                         target:self
                                                         action:@selector(spotsChanged:)];
    _spotsSpotholePrograms.identifier = @"settings.spots.spotholePrograms";
    _spotsSpotholeDx = [ADIFWrappingCheckbox boxWithTitle:@"Plain DX spots: the DX clusters and the Reverse Beacon Network it reads"
                                                   target:self
                                                   action:@selector(spotsChanged:)];
    _spotsSpotholeDx.identifier = @"settings.spots.spotholeDx";
    _spotsPages[@"spothole"] = [self providerPageKey:@"spothole" title:N(@"SpotHole")
                                                note:N(@"Spothole (spothole.app) gathers spots from dozens of programs, the DX clusters and the RBN; "
                                                       @"ADIF Lint asks it every 2 minutes, as it asks of programs. Choose what to ask for.")
                                               views:@[ _spotsSpotholePrograms, _spotsSpotholeDx ]];
    // PSKReporter: whose reports.
    _spotsPskQuery = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [_spotsPskQuery addItemsWithTitles:@[ T(@"My callsign"), T(@"Around my grid square"), T(@"My ARRL section's region"), T(@"My state") ]];
    _spotsPskQuery.target = self, _spotsPskQuery.action = @selector(spotsChanged:);
    _spotsPskQuery.toolTip = T(@"My callsign: the stations that heard you, and the ones your station heard if your program uploads what it hears "
                               @"(WSJT-X: Enable PSK Reporter Spotting). Around my grid square: what stations in your 4-character square heard, "
                               @"and who heard them, so there is something to see when you aren't on the air. My ARRL section's region and My state: "
                               @"reports with a station in that state, or in the states of the section's ARRL division (PSKReporter can't be asked by "
                               @"state, so the live feed is asked for the squares over it and the reports are kept to it)");
    _spotsPskQuery.identifier = @"settings.spots.pskQuery";
    _spotsPskCall = [NSTextField textFieldWithString:@""];
    _spotsPskCall.placeholderString = T(@"your callsign (Your Station)");
    _spotsPskCall.toolTip = T(@"The callsign whose reception reports PSKReporter gives: your own (Your Station) when empty, or another one: a "
                              @"club station, a portable call, or a friend's");
    _spotsPskCall.identifier = @"settings.spots.pskCall";
    _spotsPskArea = [NSTextField textFieldWithString:@""];
    _spotsPskArea.placeholderString = T(@"from your grid square");
    _spotsPskArea.toolTip = T(@"The state (WI) or ARRL section (WI, EMA, STX) for My state and My ARRL section's region; empty is where Your Station's "
                              @"grid square is");
    _spotsPskArea.identifier = @"settings.spots.pskArea";
    _spotsEmail = [NSTextField textFieldWithString:@""];
    _spotsEmail.placeholderString = T(@"optional");
    _spotsEmail.toolTip = T(@"PSKReporter asks the programs that query it often for a contact email address (appcontact), in case of a problem. "
                            @"Leave it empty to send none.");
    _spotsEmail.identifier = @"settings.spots.email";
    NSButton *save = [NSButton buttonWithTitle:T(@"Save") target:self action:@selector(spotsChanged:)];
    save.identifier = @"settings.spots.save";
    _spotsStatus = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _spotsPages[@"psk"] = [self providerPageKey:@"psk" title:N(@"PSKReporter")
                                           note:N(@"PSKReporter: the digital-mode reception reports of your callsign, grid square, ARRL section or state (every 5 minutes)")
                                          views:@[ field(colon(T(@"Reports")), _spotsPskQuery), field(T(@"Callsign:"), _spotsPskCall),
                                                   field(colon(T(@"State or section")), _spotsPskArea), field(colon(T(@"Your email")), _spotsEmail),
                                                   save, _spotsStatus ]];
    // A DX cluster node: its form (shared by every node; Configure loads it), Save and Remove.
    _spotsNodeForm = [[ADIFNodeForm alloc] initWithPrefix:@"settings.spots"];
    NSButton *nodeSave = [NSButton buttonWithTitle:T(@"Save") target:self action:@selector(spotsNodeSave:)];
    nodeSave.identifier = @"settings.spots.node.save";
    NSButton *nodeRemove = [NSButton buttonWithTitle:T(@"Remove Node") target:self action:@selector(spotsNodeRemove:)];
    nodeRemove.identifier = @"settings.spots.node.remove";
    _spotsNodeStatus = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _spotsNodeStatus.identifier = @"settings.spots.node.status";
    NSStackView *nodeButtons = [NSStackView stackViewWithViews:@[ nodeSave, nodeRemove ]];
    nodeButtons.spacing = 8;
    _spotsPages[@"node"] = [self providerPageKey:@"node" title:N(@"DX Cluster Node")
                                            note:N(@"A DX cluster node (telnet), logged in with your callsign. New QSO's Spot when logging posts to the "
                                                   @"first node in the list that is connected.")
                                           views:@[ _spotsNodeForm.view, nodeButtons, _spotsNodeStatus ]];
    // ClubsOTA: which of its spots.
    _spotsClubsotaWhich = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [_spotsClubsotaWhich addItemsWithTitles:@[ T(@"Its own spots and the RBN's"), T(@"Its whole board, with POTA's") ]];
    _spotsClubsotaWhich.target = self, _spotsClubsotaWhich.action = @selector(spotsChanged:);
    _spotsClubsotaWhich.identifier = @"settings.spots.clubsotaWhich";
    _spotsClubsotaWhich.toolTip = T(@"ClubsOTA's own spots (with their clubs) and the RBN's, or its whole board, which adds POTA's spots: Spothole "
                                    @"brings those too, so the Map would have them twice");
    NSButton *clubsotaRemove = [NSButton buttonWithTitle:T(@"Remove ClubsOTA") target:self action:@selector(spotsClubsotaRemove:)];
    clubsotaRemove.identifier = @"settings.spots.clubsota.remove";
    _spotsClubsotaRemove = clubsotaRemove;
    _spotsPages[@"clubsota"] = [self providerPageKey:@"clubsota" title:N(@"ClubsOTA")
                                                note:N(@"ClubsOTA (clubsota.app), an independent club awards programme: its spots of park activations, "
                                                       @"every minute, without a token. Park data is provided by Parks on the Air®; ClubsOTA is not "
                                                       @"affiliated with it.")
                                               views:@[ field(colon(T(@"Spots")), _spotsClubsotaWhich), clubsotaRemove ]];
    NSMutableArray<NSView *> *parts = [NSMutableArray arrayWithObject:_spotsListPage];
    for (NSString *key in @[ @"spothole", @"psk", @"node", @"clubsota" ]) [parts addObject:_spotsPages[key]];
    _spotsView = sectionGroup(N(@"Spot Sources"), @"antenna.radiowaves.left.and.right", parts, @"settings.spots", NO, _spotsAdd);
    [self fillSpots];
    return _spotsView;
}

// A medium switch, as the cards' toggles and the spot sources' use: its action is called when it changes.
- (NSSwitch *)toggleWithAction:(SEL)action {
    NSSwitch *toggle = [[NSSwitch alloc] initWithFrame:NSZeroRect];
    toggle.controlSize = NSControlSizeSmall;  // a medium toggle, not the large one
    toggle.target = self;
    toggle.action = action;
    return toggle;
}

// A spot source's card: its symbol, name and a line about it, its switch; its pills; Configure when it has settings, and
// Account... when its credentials are an account's; and a line saying what it is doing.
- (NSView *)spotCardKey:(NSString *)key name:(NSString *)name detail:(NSString *)detail symbol:(NSString *)symbol toggle:(NSSwitch *)toggle
              configure:(BOOL)configure account:(NSString *)account {
    ADIFSettingsCard *card = [[ADIFSettingsCard alloc] initWithFrame:NSZeroRect];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.identifier = [@"settings.spots.card." stringByAppendingString:key];
    NSImageView *icon = [NSImageView imageViewWithImage:settingsGlyph(symbol, NSColor.labelColor, 20)];
    NSTextField *title = [NSTextField labelWithString:name];
    title.font = [NSFont systemFontOfSize:NSFont.systemFontSize weight:NSFontWeightSemibold];
    title.lineBreakMode = NSLineBreakByTruncatingTail;
    NSTextField *line = wrapping(detail, NSFont.smallSystemFontSize, theme::faint());
    NSStackView *text = [NSStackView stackViewWithViews:@[ title, line ]];
    text.orientation = NSUserInterfaceLayoutOrientationVertical;
    text.alignment = NSLayoutAttributeLeading;
    text.spacing = 2;
    toggle.accessibilityLabel = name;
    NSView *toggleGap = [NSView new];  // pushes the switch to the card's trailing edge
    [toggleGap setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSStackView *top = [NSStackView stackViewWithViews:@[ icon, text, toggleGap, toggle ]];
    top.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    top.alignment = NSLayoutAttributeCenterY;
    top.spacing = 12;
    NSStackView *pills = [NSStackView stackViewWithViews:_spotsPills[key] ?: @[]];
    pills.spacing = 5;
    pills.identifier = [@"settings.spots.capabilities." stringByAppendingString:key];
    NSView *spacer = [NSView new];
    [spacer setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSMutableArray<NSView *> *bottomViews = [NSMutableArray arrayWithObjects:pills, spacer, nil];
    if (account.length) {
        NSButton *b = [NSButton buttonWithTitle:T(@"Account...") target:self action:@selector(spotsAccount:)];
        b.identifier = [@"settings.spots.account." stringByAppendingString:account];
        [bottomViews addObject:b];
    }
    if (configure) {
        NSButton *b = [NSButton buttonWithTitle:T(@"Configure...") target:self action:@selector(spotsConfigure:)];
        b.identifier = [@"settings.spots.configure." stringByAppendingString:key];
        [bottomViews addObject:b];
    }
    NSStackView *bottom = [NSStackView stackViewWithViews:bottomViews];
    bottom.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    bottom.alignment = NSLayoutAttributeCenterY;
    NSTextField *status = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    status.identifier = [@"settings.spots.status." stringByAppendingString:key];
    status.hidden = YES;
    _spotsCardStatus[key] = status;
    NSStackView *inner = [NSStackView stackViewWithViews:@[ top, bottom, status ]];
    inner.orientation = NSUserInterfaceLayoutOrientationVertical;
    inner.alignment = NSLayoutAttributeLeading;
    inner.spacing = 10;
    inner.detachesHiddenViews = YES;
    inner.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:inner];
    [NSLayoutConstraint activateConstraints:@[
        [inner.topAnchor constraintEqualToAnchor:card.topAnchor constant:12],
        [inner.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-12],
        [inner.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [inner.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14],
        [top.widthAnchor constraintEqualToAnchor:inner.widthAnchor],
        [bottom.widthAnchor constraintEqualToAnchor:inner.widthAnchor],
        [status.widthAnchor constraintEqualToAnchor:inner.widthAnchor],
    ]];
    return card;
}

// One source's page, opened by its card's Configure: a Back button to the list, its name, a line about it, and its settings.
- (NSStackView *)providerPageKey:(NSString *)key title:(NSString *)title note:(NSString *)note views:(NSArray<NSView *> *)views {
    NSButton *back = [NSButton buttonWithTitle:T(@"Spot Sources") target:self action:@selector(spotsBack:)];
    back.bordered = NO;
    back.image = [NSImage imageWithSystemSymbolName:@"chevron.left" accessibilityDescription:nil];
    back.imagePosition = NSImageLeading;
    back.identifier = [@"settings.spots.back." stringByAppendingString:key];
    NSTextField *heading = [NSTextField labelWithString:T(title)];
    heading.font = [NSFont systemFontOfSize:NSFont.systemFontSize + 1 weight:NSFontWeightSemibold];
    heading.identifier = [@"settings.spots.heading." stringByAppendingString:key];
    NSMutableArray<NSView *> *parts = [NSMutableArray arrayWithObjects:back, heading, nil];
    if (note.length) [parts addObject:wrapping(note, NSFont.systemFontSize, theme::faint())];
    [parts addObjectsFromArray:views];
    NSStackView *page = [NSStackView stackViewWithViews:parts];
    page.orientation = NSUserInterfaceLayoutOrientationVertical;
    page.alignment = NSLayoutAttributeLeading;
    page.spacing = 10;
    page.detachesHiddenViews = YES;
    page.translatesAutoresizingMaskIntoConstraints = NO;
    page.identifier = [@"settings.spots.page." stringByAppendingString:key];
    for (NSView *part in parts)
        if (part != back && ![part isKindOfClass:NSButton.class]) [part.widthAnchor constraintEqualToAnchor:page.widthAnchor].active = YES;
    page.hidden = YES;
    return page;
}

// The cards, afresh: Spothole and PSKReporter, the nodes, then ClubsOTA and HRDLog.net when they are there.
- (void)rebuildSpotCards {
    spotfeeds::Config c = spotfeeds::config();
    for (NSView *v in [_spotsCards.arrangedSubviews copy]) [v removeFromSuperview];
    _spotsPills = [NSMutableDictionary dictionary];
    _spotsCardStatus = [NSMutableDictionary dictionary];
    [_spotsNodeSwitches removeAllObjects];
    auto pill = ^(NSString *title, NSString *symbol, NSString *ident) {
        ADIFCapabilityPill *p = [ADIFCapabilityPill pillWithTitle:T(title) symbol:symbol];
        p.identifier = ident;
        return p;
    };
    NSString *spots = N(@"Spots"), *spotting = N(@"Spotting");
    _spotsPills[@"spothole"] = @[ pill(spots, @"dot.radiowaves.left.and.right", @"settings.spots.capability.spothole.spots") ];
    _spotsPills[@"psk"] = @[ pill(N(@"Reports"), @"waveform.path.ecg", @"settings.spots.capability.psk.reports") ];
    NSMutableArray<NSView *> *cards = [NSMutableArray array];
    [cards addObject:[self spotCardKey:@"spothole" name:@"SpotHole" detail:T(@"POTA, WWFF, GMA and other programs, DX clusters and the RBN")
                                symbol:@"antenna.radiowaves.left.and.right" toggle:_spotsSpothole configure:YES account:nil]];
    [cards addObject:[self spotCardKey:@"psk" name:@"PSKReporter" detail:T(@"Digital-mode reception reports: who hears whom")
                                symbol:@"waveform.path.ecg" toggle:_spotsPsk configure:YES account:nil]];
    for (const spotfeeds::ClusterNode &n : c.clusters) {
        NSString *key = [@"node." stringByAppendingString:ADIFString(n.id)];
        // The first node keeps the old identifiers of the one node there was.
        bool first = &n == &c.clusters.front();
        _spotsPills[key] = @[ pill(spots, @"dot.radiowaves.left.and.right",
                                   first ? @"settings.spots.capability.cluster.spots" : [key stringByAppendingString:@".spots"]),
                              pill(spotting, @"megaphone", first ? @"settings.spots.capability.cluster.spotting" : [key stringByAppendingString:@".spotting"]) ];
        NSSwitch *toggle = [self toggleWithAction:@selector(spotsChanged:)];
        toggle.identifier = [@"settings.spots.switch." stringByAppendingString:ADIFString(n.id)];
        toggle.state = n.on ? NSControlStateValueOn : NSControlStateValueOff;
        _spotsNodeSwitches[ADIFString(n.id)] = toggle;
        std::string where = n.host + ":" + std::to_string(n.port);
        NSString *detail = n.name.empty() ? T(@"DX cluster node (telnet)") : TF(@"DX cluster node (telnet), {node}", @{@"node" : ADIFString(where)});
        [cards addObject:[self spotCardKey:key name:ADIFString(n.label()) detail:detail symbol:@"network" toggle:toggle configure:YES account:nil]];
    }
    if (c.clubsotaShown) {
        bool account = ADIFIntegrationAccount("clubsota") != nil;
        _spotsPills[@"clubsota"] = account ? @[ pill(spots, @"dot.radiowaves.left.and.right", @"settings.spots.capability.clubsota.spots"),
                                                pill(spotting, @"megaphone", @"settings.spots.capability.clubsota.spotting") ]
                                           : @[ pill(spots, @"dot.radiowaves.left.and.right", @"settings.spots.capability.clubsota.spots") ];
        [cards addObject:[self spotCardKey:@"clubsota" name:@"ClubsOTA" detail:T(@"Park activations, from an independent club awards programme")
                                    symbol:@"leaf" toggle:_spotsClubsota configure:YES account:account ? @"clubsota" : nil]];
    }
    if (c.hrdlogShown) {
        _spotsPills[@"hrdlog"] = @[ pill(spotting, @"megaphone", @"settings.spots.capability.hrdlog.spotting") ];
        [cards addObject:[self spotCardKey:@"hrdlog" name:@"HRDLog.net On Air" detail:T(@"Your frequency, mode and rig, as you log")
                                    symbol:@"dot.radiowaves.up.forward" toggle:_spotsHrdlog configure:NO account:@"hrdlog"]];
    }
    for (NSView *card in cards) {
        [_spotsCards addArrangedSubview:card];
        [card.widthAnchor constraintEqualToAnchor:_spotsCards.widthAnchor].active = YES;
    }
}

// The Spot Sources list (key nil), or one source's page (spothole, psk, node, clubsota).
- (void)showSpotsPage:(NSString *)key {
    _spotsListPage.hidden = key != nil;
    for (NSString *page in _spotsPages) _spotsPages[page].hidden = ![page isEqualToString:key];
    _spotsAdd.enabled = key == nil;
}

- (void)spotsConfigure:(NSButton *)sender {
    NSString *prefix = @"settings.spots.configure.";
    if (![sender.identifier hasPrefix:prefix]) return;
    NSString *key = [sender.identifier substringFromIndex:prefix.length];
    if ([key hasPrefix:@"node."]) {
        std::string id = ADIFStd([key substringFromIndex:5]);
        for (const spotfeeds::ClusterNode &n : spotfeeds::config().clusters)
            if (n.id == id) [_spotsNodeForm load:n];
        _spotsEditing = ADIFString(id);
        [self fillNodeStatus];
        key = @"node";
    }
    if ([key isEqualToString:@"clubsota"]) _spotsClubsotaRemove.hidden = !spotfeeds::config().clubsotaAdded || ADIFIntegrationAccount("clubsota") != nil;
    [self showSpotsPage:key];
}

- (void)spotsBack:(NSButton *)sender {
    [self showSpotsPage:nil];
}

- (void)spotsAccount:(NSButton *)sender {
    NSString *prefix = @"settings.spots.account.";
    if ([sender.identifier hasPrefix:prefix]) [self showIntegration:[sender.identifier substringFromIndex:prefix.length]];
}

- (void)fillSpots {
    spotfeeds::Config c = spotfeeds::config();
    _spotsSpothole.state = c.spothole ? NSControlStateValueOn : NSControlStateValueOff;
    _spotsPsk.state = c.psk ? NSControlStateValueOn : NSControlStateValueOff;
    _spotsClubsota.state = c.clubsota ? NSControlStateValueOn : NSControlStateValueOff;
    _spotsHrdlog.state = c.hrdlog ? NSControlStateValueOn : NSControlStateValueOff;
    _spotsSpotholePrograms.state = c.spotholePrograms ? NSControlStateValueOn : NSControlStateValueOff;
    _spotsSpotholeDx.state = c.spotholeDx ? NSControlStateValueOn : NSControlStateValueOff;
    [_spotsPskQuery selectItemAtIndex:c.pskQuery];
    _spotsPskCall.stringValue = @(c.pskCall.c_str());
    _spotsPskArea.stringValue = @(c.pskArea.c_str());
    _spotsEmail.stringValue = @(c.email.c_str());
    [_spotsClubsotaWhich selectItemAtIndex:c.clubsotaBoard ? 1 : 0];
    [self rebuildSpotCards];
    [self fillSpotsStatus];
    [self summarize];
}

- (void)fillNodeStatus {
    std::string st = spotfeeds::clusterStatus(ADIFStd(_spotsEditing ?: @""));
    _spotsNodeStatus.stringValue = st.empty() ? T(@"It connects while the Map shows spots, when it is on.") : ADIFString(st);
}

- (void)fillSpotsStatus {
    std::string st = spotfeeds::status();
    _spotsStatus.stringValue = st.empty() ? T(@"Tick Show under Spots on the Map to fetch them.") : @(st.c_str());
    // Each card's line: what it is doing now (the nodes and ClubsOTA; the others' are in their pages and on the Map).
    for (NSString *key in _spotsCardStatus) {
        std::string s = [key hasPrefix:@"node."] ? spotfeeds::clusterStatus(ADIFStd([key substringFromIndex:5]))
                        : [key isEqualToString:@"clubsota"] ? spotfeeds::clubsotaStatus()
                                                             : std::string();
        _spotsCardStatus[key].stringValue = ADIFString(s);
        _spotsCardStatus[key].hidden = s.empty();
    }
    if (_spotsEditing && !_spotsPages[@"node"].hidden) [self fillNodeStatus];
    [self fillSpotsPills];
}

// Each source's pills: off with its switch; waiting for what it needs (a node, a callsign, a grid); else ready.
- (void)fillSpotsPills {
    spotfeeds::Config c = spotfeeds::config();
    NSString *call = ADIFString(adifhost::setting("stationCall")), *grid = ADIFString(adifhost::setting("stationGrid"));
    auto set = ^(NSString *key, NSUInteger i, BOOL on, NSString *needs, NSString *use) {
        NSArray<ADIFCapabilityPill *> *pills = self->_spotsPills[key];
        if (i >= pills.count) return;
        ADIFCapabilityPill *p = pills[i];
        p.state = !on ? ADIFCapabilityOff : needs ? ADIFCapabilityNeeds : ADIFCapabilityReady;
        p.toolTip = !on ? [T(@"Off: switch it on to use it.") stringByAppendingFormat:@" %@", use] : needs ? [needs stringByAppendingFormat:@" %@", use] : use;
    };
    NSString *spotholeNeeds = !c.spotholePrograms && !c.spotholeDx ? T(@"It needs its programs' spots or plain DX spots chosen (Configure...).") : nil;
    set(@"spothole", 0, c.spothole, spotholeNeeds, T(@"Its spots (POTA, WWFF, GMA, DX clusters and RBN) on the Map's Spots layer, while it shows them."));
    for (const spotfeeds::ClusterNode &n : c.clusters) {
        NSString *key = [@"node." stringByAppendingString:ADIFString(n.id)];
        NSString *needs = n.host.empty() ? T(@"It needs a node: choose one with Configure....")
                          : !n.login.empty() || call.length ? nil
                                                            : T(@"It logs in with your callsign: add it in Your Station, or a login with Configure....");
        set(key, 0, n.on, needs, T(@"The node's spots on the Map's Spots layer, while it shows them."));
        set(key, 1, n.on, needs,
            T(@"New QSO's Spot when logging posts the station you logged to the first node connected (the Map's Spots layer connects them)."));
    }
    NSString *pskNeeds = c.pskQuery == 0 ? (c.pskCall.empty() && !call.length ? T(@"It needs a callsign: add it in Your Station, or with Configure....") : nil)
                         : c.pskQuery == 1 ? (!grid.length ? T(@"It needs your grid square: add it in Your Station.") : nil)
                         : c.pskArea.empty() && !grid.length ? T(@"It needs a state or section (Configure...), or your grid square in Your Station.")
                                                             : nil;
    set(@"psk", 0, c.psk, pskNeeds,
        T(@"Reception reports from PSKReporter on the Map's Spots layer: who heard whom, not spots or QSOs, fetched at most every five minutes."));
    set(@"clubsota", 0, c.clubsota, nil, T(@"ClubsOTA's spots on the Map's Spots layer (every minute while it shows them), and in Spots & Hunting."));
    set(@"clubsota", 1, c.clubsota, nil, T(@"New QSO's Spot when logging offers Myself, on ClubsOTA while you activate a park (its account's token)."));
    set(@"hrdlog", 0, c.hrdlog, nil, T(@"New QSO's Spot when logging offers My frequency, on HRDLog.net On Air (its account's upload code)."));
}

- (void)spotsChanged:(id)sender {
    spotfeeds::Config c = spotfeeds::config();
    c.spothole = _spotsSpothole.state == NSControlStateValueOn;
    c.spotholePrograms = _spotsSpotholePrograms.state == NSControlStateValueOn;
    c.spotholeDx = _spotsSpotholeDx.state == NSControlStateValueOn;
    c.psk = _spotsPsk.state == NSControlStateValueOn;
    c.pskQuery = (int)std::max<NSInteger>(0, _spotsPskQuery.indexOfSelectedItem);
    auto trimmed = ^(NSTextField *f) { return ADIFStd([f.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]); };
    c.email = trimmed(_spotsEmail);
    c.pskCall = ADIFStd([[_spotsPskCall.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] uppercaseString]);
    c.pskArea = ADIFStd([[_spotsPskArea.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] uppercaseString]);
    for (spotfeeds::ClusterNode &n : c.clusters)
        if (NSSwitch *s = _spotsNodeSwitches[ADIFString(n.id)]) n.on = s.state == NSControlStateValueOn;
    if (c.clubsotaShown) c.clubsota = _spotsClubsota.state == NSControlStateValueOn;
    c.clubsotaBoard = _spotsClubsotaWhich.indexOfSelectedItem == 1;
    if (c.hrdlogShown) c.hrdlog = _spotsHrdlog.state == NSControlStateValueOn;
    spotfeeds::setConfig(c);
    [self fillSpots];
}

// Save on a node's page: the node as its form says (a new one when Add opened the page).
- (void)spotsNodeSave:(id)sender {
    spotfeeds::Config c = spotfeeds::config();
    spotfeeds::ClusterNode n = [_spotsNodeForm node];
    n.id = ADIFStd(_spotsEditing ?: @"");
    if (n.host.empty()) {
        _spotsNodeStatus.stringValue = T(@"Choose a node from the list, or type its host and port (host:port).");
        return;
    }
    bool found = false;
    for (spotfeeds::ClusterNode &m : c.clusters)
        if (m.id == n.id) n.on = m.on, m = n, found = true;
    if (!found) {
        n.id = spotfeeds::newClusterId(c);
        c.clusters.push_back(n);
        _spotsEditing = ADIFString(n.id);
    }
    spotfeeds::setConfig(c);
    [self fillSpots];
    [self showSpotsPage:nil];
}

- (void)spotsNodeRemove:(id)sender {
    spotfeeds::Config c = spotfeeds::config();
    std::string id = ADIFStd(_spotsEditing ?: @"");
    c.clusters.erase(std::remove_if(c.clusters.begin(), c.clusters.end(), [&](const spotfeeds::ClusterNode &n) { return n.id == id; }),
                     c.clusters.end());
    _spotsEditing = nil;
    spotfeeds::setConfig(c);
    [self fillSpots];
    [self showSpotsPage:nil];
}

- (void)spotsClubsotaRemove:(id)sender {
    spotfeeds::Config c = spotfeeds::config();
    c.clubsotaAdded = false;
    spotfeeds::setConfig(c);
    [self fillSpots];
    [self showSpotsPage:nil];
}

// ── Add a spot source: a sheet of the sources that can be added; a node's form in it ──

- (void)showAddSpotSource:(id)sender {
    if (_spotsAddSheet) {
        [_spotsAddSheet makeKeyAndOrderFront:nil];
        return;
    }
    [self showSpotsPage:nil];
    NSWindow *sheet = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 560, 500)
                                                  styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
    sheet.title = T(@"Add Spot Source");
    sheet.identifier = @"settings.spots.add.window";
    sheet.releasedWhenClosed = NO;
    _spotsAddSheet = sheet;
    NSView *content = sheet.contentView;
    // The first step: the sources, as cards.
    NSTextField *title = [NSTextField labelWithString:T(@"Add Spot Source")];
    title.font = [NSFont systemFontOfSize:17 weight:NSFontWeightSemibold];
    NSTextField *intro = wrapping(@"Choose a source to add. Spothole and PSKReporter are always in the list; switch them off there.", NSFont.smallSystemFontSize,
                                  theme::faint());
    NSStackView *choices = [[NSStackView alloc] initWithFrame:NSZeroRect];
    choices.orientation = NSUserInterfaceLayoutOrientationVertical;
    choices.alignment = NSLayoutAttributeLeading;
    choices.spacing = 8;
    choices.identifier = @"settings.spots.add.list";
    __weak ADIFSettingsPanel *weakSelf = self;
    auto choice = ^(NSString *ident, NSString *symbol, NSString *name, NSString *line, void (^press)(void)) {
        ADIFChoiceCard *card = [[ADIFChoiceCard alloc] initWithFrame:NSZeroRect];
        card.translatesAutoresizingMaskIntoConstraints = NO;
        card.identifier = ident;
        card.onPress = press;
        card.accessibilityLabel = name;
        NSImageView *icon = [NSImageView imageViewWithImage:settingsGlyph(symbol, NSColor.labelColor, 20)];
        [icon.widthAnchor constraintEqualToConstant:28].active = YES;
        NSTextField *t = [NSTextField labelWithString:name];
        t.font = [NSFont systemFontOfSize:NSFont.systemFontSize weight:NSFontWeightSemibold];
        NSTextField *l = wrapping(line, NSFont.smallSystemFontSize, theme::faint());
        NSStackView *text = [NSStackView stackViewWithViews:@[ t, l ]];
        text.orientation = NSUserInterfaceLayoutOrientationVertical;
        text.alignment = NSLayoutAttributeLeading;
        text.spacing = 2;
        NSImageView *chevron = [NSImageView imageViewWithImage:settingsGlyph(@"chevron.right", theme::faint(), 12)];
        NSStackView *row = [NSStackView stackViewWithViews:@[ icon, text, chevron ]];
        row.alignment = NSLayoutAttributeCenterY;
        row.spacing = 12;
        row.translatesAutoresizingMaskIntoConstraints = NO;
        [card addSubview:row];
        [NSLayoutConstraint activateConstraints:@[
            [row.topAnchor constraintEqualToAnchor:card.topAnchor constant:12], [row.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-12],
            [row.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
            [row.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14]
        ]];
        [choices addArrangedSubview:card];
        [card.widthAnchor constraintEqualToAnchor:choices.widthAnchor].active = YES;
    };
    choice(@"spots.add.cluster", @"network", T(@"DX Cluster Node"),
           T(@"A DX cluster node by telnet, logged in with your callsign: spots from it, and New QSO's spots posted to it. Add as many as you like."),
           ^{ [weakSelf showAddNodeForm]; });
    if (!spotfeeds::config().clubsotaShown)
        choice(@"spots.add.clubsota", @"leaf", @"ClubsOTA",
               T(@"Park activation spots from clubsota.app, an independent club awards programme; no token needed. Its account (Accounts) "
                 @"adds spotting yourself."),
               ^{
                   ADIFSettingsPanel *me = weakSelf;
                   spotfeeds::Config c = spotfeeds::config();
                   c.clubsotaAdded = true;
                   c.clubsota = true;
                   spotfeeds::setConfig(c);
                   [me closeAddSpotSource:nil];
                   [me fillSpots];
               });
    NSButton *cancel = [NSButton buttonWithTitle:T(@"Cancel") target:self action:@selector(closeAddSpotSource:)];
    cancel.keyEquivalent = @"\e";
    cancel.identifier = @"settings.spots.add.cancel";
    NSStackView *chooser = [NSStackView stackViewWithViews:@[ title, intro, choices ]];
    chooser.orientation = NSUserInterfaceLayoutOrientationVertical;
    chooser.alignment = NSLayoutAttributeLeading;
    chooser.spacing = 10;
    chooser.identifier = @"settings.spots.add.chooser";
    for (NSView *v in @[ intro, choices ]) [v.widthAnchor constraintEqualToAnchor:chooser.widthAnchor].active = YES;
    // The second step: a node's form.
    _spotsAddForm = [[ADIFNodeForm alloc] initWithPrefix:@"settings.spots.add"];
    NSTextField *formTitle = [NSTextField labelWithString:T(@"Add DX Cluster Node")];
    formTitle.font = [NSFont systemFontOfSize:17 weight:NSFontWeightSemibold];
    NSTextField *formIntro = wrapping(@"Choose a node from the list (NG3K's and DXCluster.info's, with each node's own notes) or type one, as host:port. "
                                      @"It logs in with your callsign; a node that asks for a password isn't used.",
                                      NSFont.smallSystemFontSize, theme::faint());
    NSButton *back = [NSButton buttonWithTitle:T(@"Back") target:self action:@selector(addSpotSourceBack:)];
    back.identifier = @"settings.spots.add.back";
    NSButton *add = [NSButton buttonWithTitle:T(@"Add Node") target:self action:@selector(addSpotNode:)];
    add.identifier = @"settings.spots.add.save";
    add.keyEquivalent = @"\r";
    _spotsAddProblem = wrapping(@"", NSFont.smallSystemFontSize, theme::error());
    _spotsAddProblem.identifier = @"settings.spots.add.problem";
    NSView *gap = [NSView new];
    [gap setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSStackView *formButtons = [NSStackView stackViewWithViews:@[ gap, back, add ]];
    formButtons.spacing = 8;
    NSStackView *form = [NSStackView stackViewWithViews:@[ formTitle, formIntro, _spotsAddForm.view, _spotsAddProblem, formButtons ]];
    form.orientation = NSUserInterfaceLayoutOrientationVertical;
    form.alignment = NSLayoutAttributeLeading;
    form.spacing = 10;
    form.detachesHiddenViews = YES;
    form.identifier = @"settings.spots.add.form";
    for (NSView *v in @[ formIntro, _spotsAddForm.view, _spotsAddProblem, formButtons ]) [v.widthAnchor constraintEqualToAnchor:form.widthAnchor].active = YES;
    form.hidden = YES;
    _spotsAddChooser = chooser;
    _spotsAddFormView = form;
    for (NSView *v in @[ chooser, form, cancel ]) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [content addSubview:v];
    }
    for (NSView *v in @[ chooser, form ])
        [NSLayoutConstraint activateConstraints:@[
            [v.topAnchor constraintEqualToAnchor:content.topAnchor constant:20], [v.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:22],
            [v.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-22],
            [v.bottomAnchor constraintLessThanOrEqualToAnchor:cancel.topAnchor constant:-12]
        ]];
    [NSLayoutConstraint activateConstraints:@[
        [cancel.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-22],
        [cancel.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-18]
    ]];
    theme::host(sheet);
    NSWindow *parent = self.view.window;
    if (parent) [parent beginSheet:sheet completionHandler:^(NSModalResponse) { [weakSelf spotSheetEnded]; }];
    else {
        [sheet center];
        [sheet makeKeyAndOrderFront:nil];
    }
}

- (void)showAddNodeForm {
    spotfeeds::ClusterNode blank;
    [_spotsAddForm load:blank];
    _spotsAddProblem.stringValue = @"";
    _spotsAddChooser.hidden = YES;
    _spotsAddFormView.hidden = NO;
    [_spotsAddSheet makeFirstResponder:_spotsAddForm.nodeBox];
}

- (void)addSpotSourceBack:(id)sender {
    _spotsAddFormView.hidden = YES;
    _spotsAddChooser.hidden = NO;
}

- (void)addSpotNode:(id)sender {
    spotfeeds::ClusterNode n = [_spotsAddForm node];
    if (n.host.empty() || n.port <= 0) {
        _spotsAddProblem.stringValue = T(@"Choose a node from the list, or type its host and port (host:port).");
        return;
    }
    spotfeeds::Config c = spotfeeds::config();
    n.id = spotfeeds::newClusterId(c);
    n.on = true;
    c.clusters.push_back(n);
    spotfeeds::setConfig(c);
    [self closeAddSpotSource:nil];
    [self fillSpots];
}

- (void)closeAddSpotSource:(id)sender {
    NSWindow *sheet = _spotsAddSheet;
    if (!sheet) return;
    if (sheet.sheetParent) [sheet.sheetParent endSheet:sheet];
    else [sheet orderOut:nil];
    [self spotSheetEnded];
}

- (void)spotSheetEnded {
    _spotsAddSheet = nil;
    _spotsAddForm = nil;
}

// A group's status pill: green when what it covers is set up or on.
- (void)markGroup:(NSString *)ident positive:(BOOL)positive {
    ADIFStatusPill *pill = (ADIFStatusPill *)self->_groupSummaries[ident];
    if ([pill isKindOfClass:ADIFStatusPill.class]) pill.positive = positive;
}

// A group's main button goes in its heading, beside its status pill, as a row's action does in System Settings.
- (void)putInHeader:(NSButton *)button ofGroup:(NSString *)ident {
    NSStackView *body = _groupBodies[ident];
    NSView *holder = button.superview;  // the row sectionStack put it in, if it is a push button's
    if ([holder isKindOfClass:ADIFWrapRow.class] && holder.superview == body) [holder removeFromSuperview];
    [button removeFromSuperview];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    [_groupHeaders[ident] addView:button inGravity:NSStackViewGravityTrailing];
}

// What each group's heading says is set in it, at a glance.
- (void)summarize {
    if (!_groups) return;
    auto say = ^(NSString *ident, NSString *text) {
        NSTextField *summary = self->_groupSummaries[ident];
        summary.stringValue = text ?: @"";
        summary.hidden = summary.stringValue.length == 0;
    };
    NSMutableArray *station = [NSMutableArray array];
    for (NSTextField *f in @[ _stationCall, _stationGrid ])
        if (f.stringValue.length) [station addObject:f.stringValue.uppercaseString];
    NSString *stationText = station.count ? [station componentsJoinedByString:@" \u00B7 "] : T(@"not set");
    say(@"settings.station", stationText);
    [self markGroup:@"settings.station" positive:station.count > 0];
    ADIFSettingsNavButton *stationNav = (ADIFSettingsNavButton *)_categoryButtons[@"station"];
    stationNav.subtitle = stationText;
    [stationNav setNeedsDisplay:YES];
    NSArray<NSSwitch *> *editing = _checkOnOpen ? [_editorBoxes arrayByAddingObject:_checkOnOpen] : _editorBoxes;
    NSInteger on = 0;
    for (NSSwitch *b in editing) on += b.state == NSControlStateValueOn;
    say(@"settings.editor", [_adifVersion.selectedItem.representedObject isEqual:@"file"]
                                ? TF(@"{on} of {all} on \u00B7 each log's ADIF_VER", @{@"on" : @(on), @"all" : @(editing.count)})
                                : TF(@"{on} of {all} on \u00B7 ADIF {version}", @{@"on" : @(on), @"all" : @(editing.count),
                                                                               @"version" : @(adif::specVersion())}));
    [self markGroup:@"settings.editor" positive:on > 0];
    say(@"settings.language", _language.titleOfSelectedItem);
    NSInteger regions = (NSInteger)_detailRegionCards.arrangedSubviews.count - 1;  // less the line that says none
    say(@"settings.mapdetail", regions ? TP(@"{n} region", @"{n} regions", regions) : T(@"none downloaded"));
    [self markGroup:@"settings.mapdetail" positive:regions > 0];
    NSMutableArray *sources = [NSMutableArray array];
    {
        spotfeeds::Config sc = spotfeeds::config();
        if (sc.spothole) [sources addObject:@"Spothole"];
        if (sc.psk) [sources addObject:@"PSKReporter"];
        size_t nodes = (size_t)std::count_if(sc.clusters.begin(), sc.clusters.end(), [](const spotfeeds::ClusterNode &n) { return n.on; });
        if (nodes == 1) [sources addObject:T(@"DX cluster")];
        else if (nodes > 1) [sources addObject:TP(@"{n} DX cluster", @"{n} DX clusters", (long long)nodes)];
        if (sc.clubsota) [sources addObject:@"ClubsOTA"];
        if (sc.hrdlog) [sources addObject:@"HRDLog.net"];
    }
    // Two by name; more as a count, so the heading keeps room for its title and Add.
    say(@"settings.spots", !sources.count       ? T(@"none")
                           : sources.count <= 2 ? [sources componentsJoinedByString:@", "]
                                                : TP(@"{n} source on", @"{n} sources on", (long long)sources.count));
    [self markGroup:@"settings.spots" positive:sources.count > 0];
    // The accounts: how many are set up; each card's pills follow its store and the order.
    std::vector<ai::Account> accounts = integrations::listed(Scope::Account);
    BOOL anyOn = NO;
    for (const ai::Account &a : accounts) anyOn |= a.enabled;
    say(@"settings.accounts", accounts.empty() ? T(@"none set up") : TP(@"{n} account", @"{n} accounts", (long long)accounts.size()));
    [self markGroup:@"settings.accounts" positive:anyOn];
    for (ADIFAccountCard *card in _accountCards.allValues) [card refreshFromStore];
    [_pendingAccount refreshFromStore];
    // The profiles.
    NSUInteger profiles = _profileCards.count;
    say(@"settings.profiles", profiles ? TP(@"{n} profile", @"{n} profiles", (long long)profiles) : T(@"none set up"));
    [self markGroup:@"settings.profiles" positive:profiles > 0];
    // Each reference set's heading: Downloading while its download runs, else Installed once it is here.
    auto reference = ^(NSString *ident, BOOL busy, BOOL have) {
        say(ident, busy ? T(@"Downloading") : have ? T(@"Installed") : T(@"Not installed"));
        [self markGroup:ident positive:have && !busy];
    };
    BOOL lotwHave = ADIFLotwUsersOn();
    reference(@"settings.lotwusers", _lotwBusy, lotwHave);
    _lotwUpdate.title = T(lotwHave ? @"Update" : @"Download");
    BOOL outlinesShown = parkoutlines::shown();
    say(@"settings.outlines", outlinesShown ? T(@"On") : T(@"Off"));
    [self markGroup:@"settings.outlines" positive:outlinesShown && !parkoutlines::all().empty()];
    BOOL installed = !ADIFCountries().empty();
    reference(@"settings.country", _countryBusy, installed);
    _countryUpdate.title = T(installed ? @"Update" : @"Download");  // Update once the data is here
    BOOL potaDownloaded = ADIFPotaParks().size() > 0;
    reference(@"settings.pota", _potaBusy, potaDownloaded);
    _potaUpdate.title = T(potaDownloaded ? @"Update" : @"Download");
    BOOL iotaDownloaded = !ADIFIotaGroups().empty();
    reference(@"settings.iota", _iotaBusy, iotaDownloaded);
    _iotaUpdate.title = T(iotaDownloaded ? @"Update" : @"Download");
}

// ── Sections as panels of their own ──

- (NSView *)takeSection:(NSString *)ident {
    if (!_taken) _taken = [NSMutableDictionary dictionary], _away = [NSMutableDictionary dictionary];
    if (_taken[ident]) return _taken[ident];
    NSStackView *body = _groupBodies[ident];
    if (!body) return nil;
    NSStackView *out = [NSStackView stackViewWithViews:@[]];
    out.orientation = NSUserInterfaceLayoutOrientationVertical;
    out.detachesHiddenViews = YES;
    out.alignment = NSLayoutAttributeLeading;
    out.spacing = body.spacing;
    out.identifier = [ident stringByAppendingString:@".panel"];
    out.translatesAutoresizingMaskIntoConstraints = NO;
    for (NSView *v in [body.arrangedSubviews copy]) {
        [body removeArrangedSubview:v];
        [v removeFromSuperview];
        [out addArrangedSubview:v];
        [v.widthAnchor constraintEqualToAnchor:out.widthAnchor].active = YES;
    }
    NSTextField *where = wrapping(@"Shown in a panel of its own.", NSFont.smallSystemFontSize, theme::faint());
    NSButton *show = [NSButton buttonWithTitle:T(@"Show It") target:nil action:nil];
    show.identifier = [ident stringByAppendingString:@".showPanel"];
    __weak ADIFSettingsPanel *me = self;
    NSString *name = [ident copy];
    ADIFOnAction(show, ^{
        ADIFSettingsPanel *panel = me;
        if (panel.onShowSection) panel.onShowSection(name);
    });
    NSStackView *note = [NSStackView stackViewWithViews:@[ where, show ]];
    note.spacing = kADIFSpacing;
    note.identifier = [ident stringByAppendingString:@".away"];
    [body addArrangedSubview:note];
    [note.widthAnchor constraintEqualToAnchor:body.widthAnchor].active = YES;
    _taken[ident] = out, _away[ident] = note;
    return out;
}

- (void)returnSection:(NSString *)ident {
    NSStackView *out = _taken[ident];
    NSStackView *body = _groupBodies[ident];
    if (!out || !body) return;
    [body removeArrangedSubview:_away[ident]];
    [_away[ident] removeFromSuperview];
    for (NSView *v in [out.arrangedSubviews copy]) {
        [out removeArrangedSubview:v];
        [v removeFromSuperview];
        [body addArrangedSubview:v];
        [v.widthAnchor constraintEqualToAnchor:body.widthAnchor].active = YES;
    }
    [_taken removeObjectForKey:ident];
    [_away removeObjectForKey:ident];
}

- (void)offerPanel:(NSString *)ident tip:(NSString *)tip {
    NSButton *b = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"macwindow.on.rectangle" accessibilityDescription:tip] target:nil action:nil];
    b.bordered = NO;
    b.contentTintColor = theme::faint();
    b.toolTip = tip;
    b.identifier = [ident stringByAppendingString:@".openPanel"];
    __weak ADIFSettingsPanel *me = self;
    NSString *name = [ident copy];
    ADIFOnAction(b, ^{
        ADIFSettingsPanel *panel = me;
        if (panel.onShowSection) panel.onShowSection(name);
    });
    [_groupHeaders[ident] addView:b inGravity:NSStackViewGravityTrailing];
}

- (void)refresh {
    [self fillSpots];
    for (ADIFAccountCard *card in _accountCards.allValues) [card reloadFields];
    [self rebuildAccounts];
    [self rebuildProfiles];
    [self summarize];
}

- (void)showSource:(NSInteger)source {
    [self refresh];
    if (source == -3) {  // country data
        [self openGroup:@"settings.country"];
        [self focusSetting:_countryUpdate];
        return;
    }
    if (source == -4) {  // spots
        [self openGroup:@"settings.spots"];
        [self focusSetting:_spotsView];
        return;
    }
    const Integration *in = source >= 0 ? integrations::forLegacySource((int)source) : nullptr;
    if (in) [self showIntegration:ADIFString(in->id)];
}

- (void)showIntegration:(NSString *)integration {
    [self refresh];
    // The account's card, opened (an integration's first, else its first logbook's); one with no account yet is set up at once.
    const Integration *in = integrations::find(ADIFStd(integration));
    if (!in || in->scope != Scope::Account || !integrations::supported(*in)) return;
    ADIFAccountCard *card = _accountCards[accountKey(in->id, nil)];
    for (const ai::Account &a : accountsOf(*in))
        if (!card) card = _accountCards[accountKey(a.integration, ADIFString(a.label))];
    if (!card) {
        [self beginAddSheetScope:in->scope direct:in];
        return;
    }
    [card setExpanded:YES];
    [self openGroup:@"settings.accounts"];
    [_settingsScroll layoutSubtreeIfNeeded];
    [card scrollRectToVisible:card.bounds];
    [card focusFirstField];
}

- (void)focusSetting:(NSView *)view {
    if (!view) return;
    [_view.window makeFirstResponder:view];
    [_settingsScroll layoutSubtreeIfNeeded];
    [view scrollRectToVisible:view.bounds];
}

@end

// A card's heading. A click on it, away from its switch and buttons, opens or closes the card; pressed and moved, it picks
// the card up (onDragBegin) and moves it (onDragMove) until released (onDragEnd). Control-click: its menu.
@interface ADIFAccountHeader : NSView
@property(nonatomic, copy) void (^onClick)(void);
@property(nonatomic, copy) void (^onDragBegin)(NSPoint windowPoint);
@property(nonatomic, copy) void (^onDragMove)(NSEvent *event);
@property(nonatomic, copy) void (^onDragEnd)(void);
@property(nonatomic, copy) NSMenu * (^menuMaker)(void);
@property(nonatomic, weak) NSView *grip;  // the open hand shows over it
@end
@implementation ADIFAccountHeader {
    NSPoint _down;
    BOOL _dragging;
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

// The handle at a card's leading edge: it shows the card can be dragged (a press on it is the heading's). Its moves are
// the heading's menu's, and VoiceOver's actions.
@interface ADIFAccountGrip : NSImageView
@property(nonatomic, weak) ADIFAccountCard *card;
@end
@implementation ADIFAccountGrip
- (NSView *)hitTest:(NSPoint)point {
    return nil;
}
- (void)moveUp:(id)sender {
    [self.card.owner accountCard:self.card movedBy:-1];
}
- (void)moveDown:(id)sender {
    [self.card.owner accountCard:self.card movedBy:1];
}
- (void)moveToTop:(id)sender {
    [self.card.owner accountCard:self.card movedBy:-1000];
}
- (NSArray<NSAccessibilityCustomAction *> *)accessibilityCustomActions {
    __weak ADIFAccountGrip *grip = self;
    return @[
        [[NSAccessibilityCustomAction alloc] initWithName:T(@"Move Up") handler:^BOOL { [grip moveUp:nil]; return YES; }],
        [[NSAccessibilityCustomAction alloc] initWithName:T(@"Move Down") handler:^BOOL { [grip moveDown:nil]; return YES; }],
        [[NSAccessibilityCustomAction alloc] initWithName:T(@"Move to Top") handler:^BOOL { [grip moveToTop:nil]; return YES; }],
    ];
}
@end

// A section's name inside a card: Station, Station Facts, LoTW Uploads...
static NSTextField *cardHeading(NSString *title) {
    NSTextField *t = [NSTextField labelWithString:T(title)];
    t.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize weight:NSFontWeightSemibold];
    t.textColor = theme::faint();
    t.identifier = [@"profile.heading." stringByAppendingString:title];
    return t;
}

static NSButton *chevronButton(id target, SEL action) {
    NSButton *chevron = [NSButton buttonWithImage:[NSImage new] target:target action:action];
    chevron.bordered = NO;
    chevron.imagePosition = NSImageOnly;
    chevron.contentTintColor = theme::faint();
    return chevron;
}

static void setChevron(NSButton *chevron, BOOL expanded) {
    chevron.image = [NSImage imageWithSystemSymbolName:expanded ? @"chevron.down" : @"chevron.right" accessibilityDescription:nil];
    chevron.accessibilityLabel = expanded ? T(@"Collapse") : T(@"Expand");
}

@implementation ADIFAccountCard {
    const integrations::Integration *_integration;
    ADIFAccountHeader *_header;
    ADIFAccountGrip *_grip;
    NSImageView *_icon;
    NSButton *_chevron;
    NSTextField *_title, *_subtitle, *_failure;
    ADIFStatusPill *_statePill;
    NSMutableArray<ADIFCapabilityPill *> *_capabilities;  // what the service does in ADIF Lint, each with its state
    ADIFWrapRow *_capabilityRow;
    NSSwitch *_toggle;
    NSStackView *_root, *_body;
    NSView *_logRow, *_userRow, *_secretRow;
    NSTextField *_logField, *_userField;
    NSSecureTextField *_secretField;
    NSButton *_save, *_test, *_cancel, *_remove;
    BOOL _expanded;
}

- (instancetype)initWithIntegration:(const integrations::Integration *)integration
                              label:(NSString *)label
                              isNew:(BOOL)isNew
                            inSheet:(BOOL)inSheet
                              owner:(ADIFSettingsPanel *)owner {
    self = [super initWithFrame:NSZeroRect];
    if (!self) return nil;
    _integration = integration;
    _inSheet = inSheet;
    self.label = label ?: @"";
    self.isNew = isNew;
    self.owner = owner;
    self.translatesAutoresizingMaskIntoConstraints = NO;
    [self buildCard];
    [self reloadFields];
    [self setExpanded:isNew];
    return self;
}

- (const integrations::Integration *)integration {
    return _integration;
}

- (std::string)integrationId {
    return _integration->id;
}

- (BOOL)expanded {
    return _expanded;
}

- (void)buildCard {
    const integrations::Integration &in = *_integration;
    _grip = [[ADIFAccountGrip alloc] initWithFrame:NSZeroRect];
    _grip.card = self;
    _grip.image = [NSImage imageWithSystemSymbolName:@"line.3.horizontal" accessibilityDescription:nil] ?: [NSImage new];
    _grip.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:13 weight:NSFontWeightRegular];
    _grip.contentTintColor = theme::faint();
    _grip.toolTip = T(@"Drag to set the order");
    _grip.accessibilityLabel = T(@"Drag to set the order");
    [_grip.widthAnchor constraintEqualToConstant:12].active = YES;

    _icon = [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:ADIFString(in.symbol) accessibilityDescription:nil] ?: [NSImage new]];
    _icon.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:16 weight:NSFontWeightRegular];
    _icon.contentTintColor = theme::faint();
    [_icon.widthAnchor constraintEqualToConstant:22].active = YES;

    _title = [NSTextField labelWithString:@""];
    _title.font = [NSFont systemFontOfSize:NSFont.systemFontSize weight:NSFontWeightSemibold];
    _title.lineBreakMode = NSLineBreakByTruncatingTail;
    _subtitle = [NSTextField labelWithString:@""];
    _subtitle.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
    _subtitle.textColor = theme::faint();
    _subtitle.lineBreakMode = NSLineBreakByTruncatingTail;
    NSStackView *titles = [NSStackView stackViewWithViews:@[ _title, _subtitle ]];
    titles.orientation = NSUserInterfaceLayoutOrientationVertical;
    titles.alignment = NSLayoutAttributeLeading;
    titles.spacing = 1;
    titles.detachesHiddenViews = YES;
    [titles setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];

    _capabilities = [NSMutableArray array];
    uint32_t caps = integrations::capabilities(in);
    for (ai::Capability c : ai::kCapabilities)
        if (caps & c) [_capabilities addObject:capabilityPill(in, c)];
    NSArray<NSView *> *rowViews = _capabilities;
    if (!_capabilities.count) {  // a service whose functions this version doesn't have yet: its sign-in, and that said
        NSTextField *none = [NSTextField labelWithString:T(@"Sign-in only in this version of ADIF Lint")];
        none.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
        none.textColor = theme::faint();
        none.identifier = @"account.capability.none";
        rowViews = @[ none ];
    }
    _capabilityRow = [ADIFWrapRow rowWithViews:rowViews];
    _capabilityRow.spacing = 5;
    _capabilityRow.translatesAutoresizingMaskIntoConstraints = NO;
    _capabilityRow.identifier = @"account.capabilities";
    _statePill = [ADIFStatusPill pill];
    _toggle = [[NSSwitch alloc] initWithFrame:NSZeroRect];
    _toggle.controlSize = NSControlSizeSmall;  // a medium toggle, as the other cards' toggles are
    _toggle.target = self;
    _toggle.action = @selector(toggled:);
    _chevron = chevronButton(self, @selector(toggleExpanded:));
    _title.identifier = @"account.title";
    _statePill.identifier = @"account.pill";
    _toggle.identifier = @"account.switch";
    _chevron.identifier = @"account.chevron";
    _toggle.hidden = _chevron.hidden = self.inSheet;
    _grip.hidden = self.inSheet || in.scope != integrations::Scope::Account;  // only the Accounts list has an order to set

    _header = [[ADIFAccountHeader alloc] initWithFrame:NSZeroRect];
    _header.translatesAutoresizingMaskIntoConstraints = NO;
    _header.identifier = @"account.header";
    _header.grip = _grip;
    __weak ADIFAccountCard *card = self;
    if (!self.inSheet) {
        _header.onClick = ^{ [card toggleExpanded:nil]; };
        _header.menuMaker = ^NSMenu * { return [card moveMenu]; };
    }
    if (!self.inSheet && !self.isNew) {
        _header.onDragBegin = ^(NSPoint windowPoint) {
            ADIFAccountCard *c = card;
            NSStackView *list = [c.owner listForCard:c];
            [c.owner accountCard:c beginDragAt:[list convertPoint:windowPoint fromView:nil]];
        };
        _header.onDragMove = ^(NSEvent *event) {
            ADIFAccountCard *c = card;
            NSStackView *list = [c.owner listForCard:c];
            [c.owner accountCard:c dragTo:[list convertPoint:event.locationInWindow fromView:nil] event:event];
        };
        _header.onDragEnd = ^{ [card.owner accountCardEndDrag:card]; };
    }
    NSStackView *head = [[NSStackView alloc] initWithFrame:NSZeroRect];
    head.translatesAutoresizingMaskIntoConstraints = NO;
    head.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    head.alignment = NSLayoutAttributeCenterY;
    head.spacing = 8;
    head.detachesHiddenViews = YES;
    [head addView:_grip inGravity:NSStackViewGravityLeading];
    [head addView:_icon inGravity:NSStackViewGravityLeading];
    [head addView:titles inGravity:NSStackViewGravityLeading];
    [head addView:_statePill inGravity:NSStackViewGravityTrailing];
    [head addView:_toggle inGravity:NSStackViewGravityTrailing];
    [head addView:_chevron inGravity:NSStackViewGravityTrailing];
    [_header addSubview:head];
    [_header addSubview:_capabilityRow];
    // The functions' pills under the name, from its left edge to the card's right one (they go on to a second line when narrow).
    [NSLayoutConstraint activateConstraints:@[
        [head.topAnchor constraintEqualToAnchor:_header.topAnchor], [head.leadingAnchor constraintEqualToAnchor:_header.leadingAnchor],
        [head.trailingAnchor constraintEqualToAnchor:_header.trailingAnchor],
        [_capabilityRow.topAnchor constraintEqualToAnchor:head.bottomAnchor constant:6],
        [_capabilityRow.leadingAnchor constraintEqualToAnchor:titles.leadingAnchor],
        [_capabilityRow.trailingAnchor constraintEqualToAnchor:_header.trailingAnchor],
        [_capabilityRow.bottomAnchor constraintEqualToAnchor:_header.bottomAnchor],
    ]];

    _logField = [NSTextField textFieldWithString:@""];
    _logField.delegate = self;
    _logField.identifier = @"account.log";
    _logRow = field(colon(T(@"Log callsign")), _logField);
    _logRow.identifier = @"account.logrow";

    NSString *userLabel = in.userLabel.empty() ? T(@"Username") : T(ADIFString(in.userLabel));
    NSString *secretLabel = T(ADIFString(in.secretLabel));
    _userField = [NSTextField textFieldWithString:@""];
    _userField.placeholderString = in.credential == adif::integrations::CredentialKind::Server ? @"http://localhost:3000" : userLabel;
    _userField.delegate = self;
    _userField.identifier = @"account.user";
    _userRow = field(colon(userLabel), _userField);
    _userRow.hidden = in.credential == adif::integrations::CredentialKind::ApiKey;
    _userRow.identifier = @"account.userrow";

    _secretField = [[NSSecureTextField alloc] initWithFrame:NSZeroRect];
    _secretField.placeholderString = secretLabel;
    _secretField.delegate = self;
    _secretField.identifier = @"account.secret";
    _secretRow = field(colon(secretLabel), _secretField);

    _failure = wrapping(@"", NSFont.smallSystemFontSize, theme::error());
    _failure.identifier = @"account.failure";

    _save = [NSButton buttonWithTitle:self.isNew ? T(@"Add Account") : T(@"Save") target:self action:@selector(saveTapped:)];
    if (self.inSheet) _save.keyEquivalent = @"\r";
    _test = [NSButton buttonWithTitle:T(@"Test Sign-In") target:self action:@selector(testTapped:)];
    _cancel = [NSButton buttonWithTitle:T(@"Back") target:self action:@selector(cancelTapped:)];
    _remove = [NSButton buttonWithTitle:T(@"Remove") target:self action:@selector(removeTapped:)];
    // Save and Test Sign-In lead the card's lower edge, Remove is at its lower right; setting one up, Test Sign-In leads and
    // Back and Add Account are at the lower right, as a sheet's buttons are.
    NSStackView *footer = [[NSStackView alloc] initWithFrame:NSZeroRect];
    footer.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    footer.alignment = NSLayoutAttributeCenterY;
    footer.spacing = 8;
    footer.detachesHiddenViews = YES;
    if (self.isNew) {
        [footer addView:_test inGravity:NSStackViewGravityLeading];
        [footer addView:_cancel inGravity:NSStackViewGravityTrailing];
        [footer addView:_save inGravity:NSStackViewGravityTrailing];
    } else {
        [footer addView:_save inGravity:NSStackViewGravityLeading];
        [footer addView:_test inGravity:NSStackViewGravityLeading];
        [footer addView:_remove inGravity:NSStackViewGravityTrailing];
    }

    NSString *purposeText = T(ADIFString(in.purpose));
    if (self.isNew && !canTest(in)) purposeText = [purposeText stringByAppendingFormat:@" %@", T(@"It has no sign-in test: the first time it is used checks the credentials.")];
    NSTextField *purposeLabel = [NSTextField wrappingLabelWithString:purposeText];
    purposeLabel.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
    purposeLabel.textColor = theme::faint();
    [purposeLabel setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSView *purpose = explainedLabel(purposeLabel, T(ADIFString(in.help)));
    _body = [[NSStackView alloc] initWithFrame:NSZeroRect];
    _body.translatesAutoresizingMaskIntoConstraints = NO;
    _body.orientation = NSUserInterfaceLayoutOrientationVertical;
    _body.alignment = NSLayoutAttributeLeading;
    _body.spacing = 10;
    _body.identifier = @"account.body";
    _body.detachesHiddenViews = YES;
    for (NSView *part in @[ purpose, _logRow, _userRow, _secretRow, _failure, footer ]) {
        [_body addArrangedSubview:part];
        [part.widthAnchor constraintEqualToAnchor:_body.widthAnchor].active = YES;
    }

    _root = [[NSStackView alloc] initWithFrame:NSZeroRect];
    _root.translatesAutoresizingMaskIntoConstraints = NO;
    _root.orientation = NSUserInterfaceLayoutOrientationVertical;
    _root.alignment = NSLayoutAttributeLeading;
    _root.spacing = 12;
    _root.detachesHiddenViews = YES;
    [_root addArrangedSubview:_header];
    [_root addArrangedSubview:_body];
    [_header.widthAnchor constraintEqualToAnchor:_root.widthAnchor].active = YES;
    [_body.widthAnchor constraintEqualToAnchor:_root.widthAnchor].active = YES;
    [self addSubview:_root];
    [NSLayoutConstraint activateConstraints:@[
        [_root.topAnchor constraintEqualToAnchor:self.topAnchor constant:12],
        [_root.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-12],
        [_root.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:14],
        [_root.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-14],
    ]];
}

// The heading's menu: the moves, for those who would rather not drag.
- (NSMenu *)moveMenu {
    if (self.isNew || self.inSheet) return nil;
    NSMenu *menu = [[NSMenu alloc] init];
    [[menu addItemWithTitle:T(@"Move Up") action:@selector(moveUp:) keyEquivalent:@""] setTarget:_grip];
    [[menu addItemWithTitle:T(@"Move Down") action:@selector(moveDown:) keyEquivalent:@""] setTarget:_grip];
    [[menu addItemWithTitle:T(@"Move to Top") action:@selector(moveToTop:) keyEquivalent:@""] setTarget:_grip];
    return menu;
}

// While dragged, its place in the list: a gap with a dashed edge, where it will drop. Its contents are made transparent,
// not hidden: the window sends the rest of the drag (the moves, the release) to the view the press was in, its heading,
// and sends nothing to a hidden view.
- (void)setPlaceholder:(BOOL)placeholder {
    _placeholder = placeholder;
    _root.alphaValue = placeholder ? 0 : 1;
    [self setNeedsDisplay:YES];
}

- (void)drawRect:(NSRect)dirtyRect {
    if (!self.placeholder) {
        [super drawRect:dirtyRect];
        return;
    }
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 1, 1) xRadius:10 yRadius:10];
    [[NSColor.controlAccentColor colorWithAlphaComponent:0.08] setFill];
    [path fill];
    CGFloat dash[] = {5, 4};
    [path setLineDash:dash count:2 phase:0];
    path.lineWidth = 1.5;
    [[NSColor.controlAccentColor colorWithAlphaComponent:0.6] setStroke];
    [path stroke];
}

- (NSString *)storeLabel {
    return self.label.length ? self.label : nil;
}

// The pills, the toggle, the buttons and the fields' placeholders, from what is saved and what the last action left.
- (void)refreshFromStore {
    const integrations::Integration &in = *_integration;
    BOOL testable = canTest(in);
    NSString *store = self.storeLabel;
    BOOL saved = !self.isNew && integrations::saved(in, store);
    BOOL on = !self.isNew && integrations::enabled(in.id, store);

    NSString *shown = self.isNew ? self.typedLabel : self.label;
    NSString *name = T(ADIFString(in.name));
    _title.stringValue = shown.length ? [NSString stringWithFormat:@"%@ · %@", name, shown] : name;
    NSString *user = self.isNew ? nil : integrations::savedUser(in, store);
    _subtitle.stringValue = in.credential == adif::integrations::CredentialKind::ApiKey ? (saved ? T(ADIFString(in.secretLabel)) : @"") : user ?: @"";
    _subtitle.hidden = _subtitle.stringValue.length == 0;
    _toggle.state = on ? NSControlStateValueOn : NSControlStateValueOff;
    _toggle.accessibilityLabel = _title.stringValue;

    NSString *text;
    BOOL failed = NO, positive = NO;
    if (!self.isNew && !saved) text = T(@"Not set");
    else if (!self.isNew && !on) text = T(@"Off");
    else if (self.state == ADIFAccountTesting) text = T(@"Signing in...");
    else if (self.state == ADIFAccountSignInFailed) {
        text = T(@"Sign-in failed");
        failed = YES;
    } else if (self.state == ADIFAccountSaveFailed) {
        text = T(@"Not saved");
        failed = YES;
    } else if (self.state == ADIFAccountSignedIn) {
        text = T(@"Signed in");
        positive = YES;
    } else if (self.isNew) text = testable ? T(@"Not signed in") : T(@"Not tested");
    else {
        // Saved. A service with no sign-in test is saved all the same; its tooltip says the first use checks it.
        text = T(@"Saved##summary");
        positive = YES;
    }
    _statePill.stringValue = text;
    _statePill.failed = failed;
    _statePill.positive = positive;
    _statePill.toolTip = self.note.length ? self.note
                         : !self.isNew && saved && !testable
                             ? TF(@"Saved. {name} has no sign-in test: the first time ADIF Lint uses it checks the credentials.", @{@"name" : name})
                             : nil;
    _failure.stringValue = failed ? (self.note ?: @"") : @"";

    _save.enabled = !self.isNew || !testable || self.state == ADIFAccountSignedIn || self.state == ADIFAccountSaveFailed;
    _test.hidden = !testable;
    _test.enabled = self.state != ADIFAccountTesting;
    _cancel.title = self.isNew && [self.owner addSheetIsDirect] ? T(@"Cancel") : T(@"Back");

    // A new account of a service with one for each logbook names its log: needed when the first account (unnamed) exists.
    BOOL firstExists = in.manyAccounts() && integrations::savedSecret(in, nil).length && !integrations::testing(in, nil);
    _logRow.hidden = !(self.isNew && in.manyAccounts());
    _logField.placeholderString = firstExists ? T(@"Callsign") : T(@"Callsign (optional for your first logbook)");
    _secretField.placeholderString = saved && integrations::savedSecret(in, store).length ? T(@"Saved (type to replace)")
                                     : in.credential == adif::integrations::CredentialKind::Server ? T(@"Optional: only if it has one")
                                                                                                   : T(ADIFString(in.secretLabel));
    [self refreshCapabilities:saved on:on];
}

// Each function's pill: ready, in use (Look up's account), needing something (said in its tooltip), or off with the account.
- (void)refreshCapabilities:(BOOL)saved on:(BOOL)on {
    const integrations::Integration &in = *_integration;
    ai::Account account{in.id, ADIFStd(self.label), on == YES};
    const ai::Account *lookup = self.isNew ? nullptr : integrations::lookupAccount();
    const integrations::Integration *lookupIn = lookup ? integrations::find(lookup->integration) : nullptr;
    for (ADIFCapabilityPill *pill in _capabilities) {
        ai::Capability c = (ai::Capability)pill.capability;
        NSString *use = capabilityUse(in, c);
        pill.title = capabilityTitle(c);
        if (self.isNew) {  // being set up: what it will do
            pill.state = ADIFCapabilityReady;
            pill.toolTip = use;
            continue;
        }
        BOOL off = integrations::usesAccount(in, c) && (!saved || !on);
        NSString *why = integrations::unmet(account, c);
        if (c == ai::kCallbookLookup && self.lookup && !off && !why) {
            pill.title = T(@"Used for lookup");
            pill.state = ADIFCapabilityActive;
            pill.toolTip = [use stringByAppendingFormat:@" %@", T(@"Look up uses this account: the first callbook account in the list that is on. Drag another "
                                                                  @"above it to change that.")];
        } else if (off) {
            pill.state = ADIFCapabilityOff;
            pill.toolTip = [why ?: T(@"The account is off: switch it on to use it.") stringByAppendingFormat:@" %@", use];
        } else if (why) {
            pill.state = ADIFCapabilityNeeds;
            pill.toolTip = [why stringByAppendingFormat:@" %@", use];
        } else {
            pill.state = ADIFCapabilityReady;
            pill.toolTip = c == ai::kCallbookLookup && lookupIn
                               ? [use stringByAppendingFormat:@" %@", TF(@"Look up uses {name}, above it in the list: drag this one higher to use it instead.",
                                                                         @{@"name" : T(ADIFString(lookupIn->name))})]
                               : use;
        }
    }
    [_capabilityRow setNeedsLayout:YES];
}

// The saved username; the password box is left blank, as the saved password is never shown.
- (void)reloadFields {
    NSString *user = self.isNew ? nil : integrations::savedUser(*_integration, self.storeLabel);
    _userField.stringValue = user ?: @"";
    _secretField.stringValue = @"";
    [self refreshFromStore];
}

- (void)setExpanded:(BOOL)expanded {
    _expanded = expanded;
    _body.hidden = !expanded;
    setChevron(_chevron, expanded);
}

- (void)focusFirstField {
    NSView *first = !_logRow.hidden ? _logField : !_userRow.hidden ? _userField : _secretField;
    [self.window makeFirstResponder:first];
}

- (NSString *)typedUser {
    return [_userField.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
}

- (NSString *)typedSecret {
    return _secretField.stringValue;
}

- (NSString *)typedLabel {
    if (_logRow.hidden) return @"";
    return [[_logField.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] uppercaseString];
}

- (void)toggleExpanded:(id)sender {
    [self setExpanded:!_expanded];
}

- (void)toggled:(NSSwitch *)sender {
    [self.owner accountCardToggled:self on:sender.state == NSControlStateValueOn];
}

- (void)saveTapped:(id)sender {
    [self.owner accountCardSave:self];
}

- (void)testTapped:(id)sender {
    [self.owner accountCardTest:self];
}

- (void)cancelTapped:(id)sender {
    [self.owner accountCardCancel:self];
}

- (void)removeTapped:(id)sender {
    [self.owner accountCardRemove:self];
}

// A new account's sign-in is for the details it was made with: changing them means signing in again.
- (void)controlTextDidChange:(NSNotification *)notification {
    if (self.isNew) {
        ++self.testGeneration;
        self.state = ADIFAccountNone;
        self.note = @"";
    }
    [self refreshFromStore];
}

@end

// ── A station profile's card ──

// The station fields' names and hints, in adif::kProfileFields' order.
static NSString *const kProfileFieldTitles[] = {N(@"Callsign"), N(@"Operator"), N(@"Grid"),    N(@"State"),
                                                N(@"County"),   N(@"Rig"),      N(@"Antenna"), N(@"Power (W)")};
// Each is written into every QSO New QSO logs with the profile; the field's ADIF name is its tooltip.
static NSString *const kProfileFieldHints[] = {N(@"e.g. KW9D"),  N(@"If someone else operates"), N(@"e.g. EN52wa"), N(@"e.g. IN"),
                                               N(@"e.g. Marion"), N(@"e.g. KX2"), N(@"e.g. End-fed half-wave"), N(@"Watts, e.g. 5")};
// Station Facts: what Operating Aids' scripts say that ADIF has no field for (adif::kStationFacts' order).
static NSString *const kFactTitles[] = {N(@"Name:"), N(@"QTH:"), N(@"Licensed:"), N(@"Age:"), N(@"Weather:"), N(@"Club:"), N(@"About:")};
static NSString *const kFactHints[] = {N(@"As you give it, e.g. Andy"), N(@"e.g. Indianapolis, Indiana"), N(@"The year, e.g. 1998"),
                                       N(@"Only if you like to give it"), N(@"e.g. Sunny, 15 C"),        N(@"e.g. Indianapolis DX Club"),
                                       N(@"A line for the About script")};

static std::string trimmedStd(NSString *s) {
    return ADIFStd([s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"");
}

@implementation ADIFProfileCard {
    adif::StationProfile _saved;
    BOOL _chosen, _expanded;
    ADIFAccountHeader *_header;
    NSButton *_chevron;
    NSTextField *_title, *_subtitle, *_certificateNote, *_status;
    NSPopUpButton *_certificate;                       // TQSL's certificates; the profile's chosen
    NSButton *_passphrase;                             // Enter Passphrase... or Forget Passphrase, for the one chosen
    std::vector<adif::TqslCertificate> _certificates;  // in the popup's order, after The Station Location's own
    ADIFStatusPill *_newQsoPill, *_lotwPill;
    NSStackView *_body;
    NSView *_factsHeading;
    NSTextField *_name;
    NSMutableArray<NSTextField *> *_fieldBoxes, *_factBoxes;
    NSComboBox *_tqslLocation;
    NSMutableArray<NSPopUpButton *> *_linkPopups;
    std::vector<std::string> _linkIntegrations;
    NSButton *_save, *_revert, *_use, *_duplicate, *_remove;
}

- (instancetype)initWithProfile:(const adif::StationProfile &)profile owner:(ADIFSettingsPanel *)owner {
    self = [super initWithFrame:NSZeroRect];
    if (!self) return nil;
    self.owner = owner;
    self.translatesAutoresizingMaskIntoConstraints = NO;
    _fieldBoxes = [NSMutableArray array];
    _factBoxes = [NSMutableArray array];
    _linkPopups = [NSMutableArray array];
    [self buildCard];
    _saved = profile;
    self.profileName = ADIFString(profile.name);
    [self fillFields];
    [self setExpanded:NO];
    return self;
}

- (BOOL)expanded {
    return _expanded;
}

- (NSTextField *)box:(NSString *)hint identifier:(NSString *)ident {
    NSTextField *f = [NSTextField textFieldWithString:@""];
    f.placeholderString = T(hint);
    f.delegate = self;
    f.identifier = ident;
    return f;
}

- (void)buildCard {
    NSImageView *icon = [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:@"person.crop.circle" accessibilityDescription:nil] ?: [NSImage new]];
    icon.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:16 weight:NSFontWeightRegular];
    icon.contentTintColor = theme::faint();
    [icon.widthAnchor constraintEqualToConstant:22].active = YES;
    _title = [NSTextField labelWithString:@""];
    _title.font = [NSFont systemFontOfSize:NSFont.systemFontSize weight:NSFontWeightSemibold];
    _title.lineBreakMode = NSLineBreakByTruncatingTail;
    _title.identifier = @"profile.title";
    _subtitle = [NSTextField labelWithString:@""];
    _subtitle.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
    _subtitle.textColor = theme::faint();
    _subtitle.lineBreakMode = NSLineBreakByTruncatingTail;
    NSStackView *titles = [NSStackView stackViewWithViews:@[ _title, _subtitle ]];
    titles.orientation = NSUserInterfaceLayoutOrientationVertical;
    titles.alignment = NSLayoutAttributeLeading;
    titles.spacing = 1;
    titles.detachesHiddenViews = YES;
    [titles setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    _lotwPill = [ADIFStatusPill pill];
    _lotwPill.stringValue = @"LoTW";
    _lotwPill.identifier = @"profile.lotw";
    _newQsoPill = [ADIFStatusPill pill];
    _newQsoPill.stringValue = T(@"New QSO");
    _newQsoPill.positive = YES;
    _newQsoPill.toolTip = T(@"New QSO writes this profile's fields into each QSO.");
    _newQsoPill.identifier = @"profile.newqso";
    _chevron = chevronButton(self, @selector(toggleExpanded:));
    _chevron.identifier = @"profile.chevron";
    _header = [[ADIFAccountHeader alloc] initWithFrame:NSZeroRect];
    _header.translatesAutoresizingMaskIntoConstraints = NO;
    __weak ADIFProfileCard *card = self;
    _header.onClick = ^{ [card toggleExpanded:nil]; };
    NSStackView *head = [[NSStackView alloc] initWithFrame:NSZeroRect];
    head.translatesAutoresizingMaskIntoConstraints = NO;
    head.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    head.alignment = NSLayoutAttributeCenterY;
    head.spacing = 8;
    head.detachesHiddenViews = YES;
    [head addView:icon inGravity:NSStackViewGravityLeading];
    [head addView:titles inGravity:NSStackViewGravityLeading];
    [head addView:_lotwPill inGravity:NSStackViewGravityTrailing];
    [head addView:_newQsoPill inGravity:NSStackViewGravityTrailing];
    [head addView:_chevron inGravity:NSStackViewGravityTrailing];
    [_header addSubview:head];
    [NSLayoutConstraint activateConstraints:@[
        [head.topAnchor constraintEqualToAnchor:_header.topAnchor], [head.bottomAnchor constraintEqualToAnchor:_header.bottomAnchor],
        [head.leadingAnchor constraintEqualToAnchor:_header.leadingAnchor], [head.trailingAnchor constraintEqualToAnchor:_header.trailingAnchor],
    ]];

    NSMutableArray<NSView *> *parts = [NSMutableArray array];
    // Station: its name and the fields New QSO writes into each QSO.
    [parts addObject:cardHeading(N(@"Station"))];
    _name = [self box:@"Such as Home, Portable or Club" identifier:@"profile.name"];
    [parts addObject:field(colon(T(@"Profile name")), _name)];
    for (size_t i = 0; i < std::size(adif::kProfileFields); ++i) {
        NSTextField *f = [self box:kProfileFieldHints[i] identifier:[@"profile.field." stringByAppendingString:@(adif::kProfileFields[i])]];
        f.toolTip = TF(@"{field}, written with each QSO", @{@"field" : @(adif::kProfileFields[i])});
        [_fieldBoxes addObject:f];
        [parts addObject:field(colon(T(kProfileFieldTitles[i])), f)];
    }
    // Station Facts: what the scripts say, never written into a QSO.
    _factsHeading = cardHeading(N(@"Station Facts"));
    [parts addObject:_factsHeading];
    [parts addObject:wrapping(@"What Operating Aids' scripts say of your station, as {MYNAME}, {MYQTH}, {MYRIG} and the rest. Name, QTH, licensed, "
                              @"age, weather, club and about stay here, never written into a QSO; leave any empty.",
                              NSFont.smallSystemFontSize, theme::faint())];
    for (size_t i = 0; i < std::size(adif::kStationFacts); ++i) {
        NSTextField *f = [self box:kFactHints[i] identifier:[@"profile.fact." stringByAppendingString:@(adif::kStationFacts[i])]];
        [_factBoxes addObject:f];
        [parts addObject:field(T(kFactTitles[i]), f)];
    }
    // LoTW uploads: the TQSL Station Location and certificate they sign with.
    [parts addObject:cardHeading(N(@"LoTW Uploads"))];
    std::vector<std::string> locations = uploads::tqslLocationNames();
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (const std::string &l : locations) [names addObject:ADIFString(l)];
    _tqslLocation = [[NSComboBox alloc] initWithFrame:NSZeroRect];
    [_tqslLocation addItemsWithObjectValues:names];
    _tqslLocation.placeholderString = names.count ? T(@"As named in TQSL") : T(@"TQSL has no Station Locations yet");
    _tqslLocation.delegate = self;
    _tqslLocation.identifier = @"profile.tqslLocation";
    _tqslLocation.target = self;
    _tqslLocation.action = @selector(changed:);
    [parts addObject:field(colon(T(@"TQSL Location")), _tqslLocation)];
    // TQSL's certificates; choosing one whose key has a passphrase asks for it.
    _certificate = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    _certificate.identifier = @"profile.certificate";
    _certificate.target = self;
    _certificate.action = @selector(certificateChosen:);
    [parts addObject:field(colon(T(@"TQSL Certificate")), _certificate)];
    _certificateNote = [NSTextField wrappingLabelWithString:@""];
    _certificateNote.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
    _certificateNote.textColor = theme::faint();
    _certificateNote.identifier = @"profile.certificateNote";
    [_certificateNote setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    _passphrase = [NSButton buttonWithTitle:T(@"Enter Passphrase...") target:self action:@selector(passphraseTapped:)];
    _passphrase.identifier = @"profile.passphrase";
    NSStackView *noteRow = [NSStackView stackViewWithViews:@[ _certificateNote, _passphrase ]];
    noteRow.alignment = NSLayoutAttributeTop;
    noteRow.spacing = 8;
    noteRow.detachesHiddenViews = YES;
    [parts addObject:noteRow];
    // Logbook accounts: which of the per-logbook services' accounts its QSOs use.
    std::vector<const integrations::Integration *> logbooks;
    for (const integrations::Integration *in : integrations::supportedIntegrations(Scope::Account))
        if (in->manyAccounts()) logbooks.push_back(in);
    if (!logbooks.empty()) {
        [parts addObject:cardHeading(N(@"Logbook Accounts"))];
        [parts addObject:wrapping(@"Which account this profile's QSOs use with a service that has one for each logbook. By the log's callsign: "
                                  @"the account named with the log's station callsign, else the first.",
                                  NSFont.smallSystemFontSize, theme::faint())];
        for (const integrations::Integration *in : logbooks) {
            NSPopUpButton *popup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
            popup.target = self;
            popup.action = @selector(changed:);
            popup.identifier = [@"profile.link." stringByAppendingString:ADIFString(in->id)];
            [_linkPopups addObject:popup];
            _linkIntegrations.push_back(in->id);
            [parts addObject:field(colon(T(ADIFString(in->name))), popup)];
        }
    }
    _status = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _status.identifier = @"profile.status";
    [parts addObject:_status];
    _save = [NSButton buttonWithTitle:T(@"Save") target:self action:@selector(saveTapped:)];
    _revert = [NSButton buttonWithTitle:T(@"Revert") target:self action:@selector(revertTapped:)];
    _use = [NSButton buttonWithTitle:T(@"Use for New QSO") target:self action:@selector(useTapped:)];
    _duplicate = [NSButton buttonWithTitle:T(@"Duplicate") target:self action:@selector(duplicateTapped:)];
    _remove = [NSButton buttonWithTitle:T(@"Remove") target:self action:@selector(removeTapped:)];
    NSStackView *footer = [[NSStackView alloc] initWithFrame:NSZeroRect];
    footer.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    footer.alignment = NSLayoutAttributeCenterY;
    footer.spacing = 8;
    footer.detachesHiddenViews = YES;
    for (NSButton *b in @[ _save, _revert, _use, _duplicate ]) [footer addView:b inGravity:NSStackViewGravityLeading];
    [footer addView:_remove inGravity:NSStackViewGravityTrailing];
    [parts addObject:footer];

    _body = [[NSStackView alloc] initWithFrame:NSZeroRect];
    _body.translatesAutoresizingMaskIntoConstraints = NO;
    _body.orientation = NSUserInterfaceLayoutOrientationVertical;
    _body.alignment = NSLayoutAttributeLeading;
    _body.spacing = 8;
    _body.detachesHiddenViews = YES;
    _body.identifier = @"profile.body";
    for (NSView *part in parts) {
        [_body addArrangedSubview:part];
        [part.widthAnchor constraintEqualToAnchor:_body.widthAnchor].active = YES;
        if ([part.identifier hasPrefix:@"profile.heading."]) [_body setCustomSpacing:4 afterView:part];  // a heading sits close to its fields
        NSUInteger at = [parts indexOfObject:part];
        if (at + 1 < parts.count && [parts[at + 1].identifier hasPrefix:@"profile.heading."]) [_body setCustomSpacing:16 afterView:part];
    }
    NSStackView *root = [NSStackView stackViewWithViews:@[ _header, _body ]];
    root.translatesAutoresizingMaskIntoConstraints = NO;
    root.orientation = NSUserInterfaceLayoutOrientationVertical;
    root.alignment = NSLayoutAttributeLeading;
    root.spacing = 12;
    root.detachesHiddenViews = YES;
    [_header.widthAnchor constraintEqualToAnchor:root.widthAnchor].active = YES;
    [_body.widthAnchor constraintEqualToAnchor:root.widthAnchor].active = YES;
    [self addSubview:root];
    [NSLayoutConstraint activateConstraints:@[
        [root.topAnchor constraintEqualToAnchor:self.topAnchor constant:12], [root.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-12],
        [root.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:14],
        [root.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-14],
    ]];
}

// The fields from the saved profile.
- (void)fillFields {
    _name.stringValue = ADIFString(_saved.name);
    for (size_t i = 0; i < _fieldBoxes.count; ++i) _fieldBoxes[i].stringValue = ADIFString(_saved.get(adif::kProfileFields[i]));
    for (size_t i = 0; i < _factBoxes.count; ++i) _factBoxes[i].stringValue = ADIFString(_saved.fact(adif::kStationFacts[i]));
    _tqslLocation.stringValue = ADIFString(_saved.tqslLocation);
    for (NSPopUpButton *popup in _linkPopups) [popup removeAllItems];  // refreshAccounts selects the saved choice
    [self refreshAccounts];
    [self refreshHeading];
}

- (void)loadProfile:(const adif::StationProfile &)profile chosen:(BOOL)chosen {
    _saved = profile;
    BOOL keepEdits = [self edited];  // what is typed differs from what is saved now (not just in case or spaces)
    _chosen = chosen;
    self.profileName = ADIFString(profile.name);
    if (!keepEdits) [self fillFields];
    else [self refreshHeading];
}

// The heading's name and line, its pills, the certificate (chosen in a window of its own, so always as saved) and the buttons.
- (void)refreshHeading {
    _title.stringValue = ADIFString(_saved.name);
    NSMutableArray<NSString *> *line = [NSMutableArray array];
    for (const char *f : {"STATION_CALLSIGN", "MY_GRIDSQUARE", "MY_RIG"})
        if (!_saved.get(f).empty()) [line addObject:ADIFString(_saved.get(f))];
    _subtitle.stringValue = [line componentsJoinedByString:@" · "];
    _subtitle.hidden = line.count == 0;
    _newQsoPill.hidden = !_chosen;
    _lotwPill.hidden = _saved.tqslLocation.empty() && _saved.tqslCall.empty();
    _lotwPill.toolTip = _saved.tqslLocation.empty() ? nil : TF(@"LoTW uploads sign with the TQSL Station Location {name}.", @{@"name" : ADIFString(_saved.tqslLocation)});
    [self refreshCertificates];
    _use.hidden = _chosen;
    [self refreshButtons];
}

- (void)refreshButtons {
    _revert.enabled = [self edited];
}

// The popup: The Station Location's own, TQSL's certificates (the profile's chosen, even when TQSL no longer has it), then
// Refresh List and Open TQSL; under it, what the chosen one's key needs, and the button for its passphrase. The
// certificate is chosen in a window of its own (the passphrase's), so it is kept at once and always shows as saved.
- (void)refreshCertificates {
    _certificates = tqslcert::certificates();
    [_certificate removeAllItems];
    [_certificate addItemWithTitle:T(@"The Station Location's own")];
    _certificate.lastItem.tag = -1;
    NSInteger chosen = 0;
    for (size_t i = 0; i < _certificates.size(); ++i) {
        [_certificate addItemWithTitle:ADIFString(tqslcert::title(_certificates[i]))];
        _certificate.lastItem.tag = (NSInteger)i;
        _certificate.lastItem.toolTip = ADIFString(tqslcert::details(_certificates[i]));
        const adif::TqslCertificate &c = _certificates[i];
        if (c.call == _saved.tqslCall && (chosen == 0 || c.serial == _saved.tqslSerial)) chosen = _certificate.numberOfItems - 1;
    }
    if (!_saved.tqslCall.empty() && chosen == 0) {  // the profile's, not among TQSL's now
        [_certificate addItemWithTitle:TF(@"{call} (not in TQSL on this Mac)", @{@"call" : ADIFString(_saved.tqslCall)})];
        _certificate.lastItem.tag = -2;
        _certificate.lastItem.enabled = NO;
        chosen = _certificate.numberOfItems - 1;
    }
    [_certificate.menu addItem:NSMenuItem.separatorItem];
    [_certificate addItemWithTitle:T(@"Refresh List")];
    _certificate.lastItem.tag = -3;
    if (tqslcert::tqslInstalled()) {
        [_certificate addItemWithTitle:T(@"Open TQSL...")];
        _certificate.lastItem.tag = -4;
    }
    _certificate.autoenablesItems = NO;
    [_certificate selectItemAtIndex:chosen];

    const adif::TqslCertificate *c = [self chosenCertificate];
    NSString *note = nil;
    _passphrase.hidden = YES;
    if (c) {
        tqslcert::State state = tqslcert::state(*c);
        note = ADIFString(tqslcert::details(*c) + ". " + tqslcert::describe(state, *c));
        BOOL saved = ADIFTqslPassphrase(ADIFString(c->call)) != nil;
        _passphrase.hidden = state == tqslcert::State::NoPassphrase || state == tqslcert::State::NoKey;
        _passphrase.title = saved ? T(@"Forget Passphrase") : T(@"Enter Passphrase...");
    } else if (_saved.tqslCall.empty()) {
        note = _certificates.empty() ? T(@"TQSL has no callsign certificates on this Mac: request one in TQSL, or load a certificate file "
                                         @"(.p12 or .tq6) there, then choose Refresh List.")
                                     : T(@"Uploads sign with the certificate of the TQSL Station Location's own callsign.");
    } else {
        note = T(@"TQSL no longer has this certificate on this Mac: choose another, or load it in TQSL and choose Refresh List.");
    }
    _certificateNote.stringValue = note ?: @"";
    _certificateNote.hidden = _certificateNote.stringValue.length == 0;
}

// The certificate the popup shows chosen, or nullptr (the Station Location's own, or one TQSL no longer has).
- (const adif::TqslCertificate *)chosenCertificate {
    NSInteger tag = _certificate.selectedItem.tag;
    return tag >= 0 && (size_t)tag < _certificates.size() ? &_certificates[(size_t)tag] : nullptr;
}

- (void)certificateChosen:(id)sender {
    NSInteger tag = _certificate.selectedItem.tag;
    if (tag == -3) {  // Refresh List
        [self refreshCertificates];
        return;
    }
    if (tag == -4) {  // Open TQSL
        tqslcert::openTqsl();
        [self refreshCertificates];
        [self setStatus:T(@"In TQSL, load a certificate file (.p12 or .tq6) or request a certificate, then choose Refresh List here.") failed:NO];
        return;
    }
    if (tag == -2) return;
    const adif::TqslCertificate *c = [self chosenCertificate];
    if (c ? c->call == _saved.tqslCall && c->serial == _saved.tqslSerial : _saved.tqslCall.empty()) return;  // as it was
    [self.owner profileCard:self choseCertificate:c ask:NO];
}

- (void)passphraseTapped:(id)sender {
    const adif::TqslCertificate *c = [self chosenCertificate];
    if (!c) return;
    if (ADIFTqslPassphrase(ADIFString(c->call))) [self.owner profileCardForgetPassphrase:self call:ADIFString(c->call)];
    else [self.owner profileCard:self choseCertificate:c ask:YES];
}

// Each per-logbook service's popup: by the log's callsign, then its accounts. A choice whose account is gone stays listed,
// so saving doesn't lose it unnoticed.
- (void)refreshAccounts {
    for (size_t i = 0; i < _linkIntegrations.size(); ++i) {
        const integrations::Integration *in = integrations::find(_linkIntegrations[i]);
        NSPopUpButton *popup = _linkPopups[i];
        if (!in) continue;
        NSString *keep = popup.numberOfItems ? (popup.selectedItem.representedObject ?: @"") : ADIFString(_saved.link(in->id));
        [popup removeAllItems];
        [popup addItemWithTitle:T(@"By the log's callsign")];
        popup.lastItem.representedObject = @"";
        BOOL found = keep.length == 0;
        for (const ai::Account &a : accountsOf(*in)) {
            NSString *rep = a.label.empty() ? @"*" : ADIFString(a.label);
            [popup addItemWithTitle:a.label.empty() ? T(@"The first account (no callsign)") : rep];
            popup.lastItem.representedObject = rep;
            found |= [rep isEqualToString:keep];
        }
        if (!found) {
            [popup addItemWithTitle:TF(@"{account} (not set up)", @{@"account" : [keep isEqualToString:@"*"] ? T(@"The first account") : keep})];
            popup.lastItem.representedObject = keep;
        }
        for (NSMenuItem *item in popup.itemArray)
            if ([item.representedObject isEqual:keep]) [popup selectItem:item];
        popup.toolTip = accountsOf(*in).empty() ? TF(@"No {name} account is set up: add one in Accounts.", @{@"name" : T(ADIFString(in->name))}) : nil;
    }
    [self refreshButtons];
}

- (BOOL)apply:(adif::StationProfile *)profile problem:(NSString **)problem field:(NSView **)bad {
    profile->name = trimmedStd(_name.stringValue);
    for (size_t i = 0; i < _fieldBoxes.count; ++i) {
        std::string why;
        std::string v = adif::normalizeProfileField(adif::kProfileFields[i], ADIFStd(_fieldBoxes[i].stringValue), &why);
        if (!why.empty()) {
            if (problem) *problem = ADIFString(why);
            if (bad) *bad = _fieldBoxes[i];
            return NO;
        }
        profile->set(adif::kProfileFields[i], v);
    }
    for (size_t i = 0; i < _factBoxes.count; ++i) profile->setFact(adif::kStationFacts[i], trimmedStd(_factBoxes[i].stringValue));
    profile->tqslLocation = trimmedStd(_tqslLocation.stringValue);
    for (size_t i = 0; i < _linkIntegrations.size(); ++i)
        profile->setLink(_linkIntegrations[i], ADIFStd(_linkPopups[i].selectedItem.representedObject ?: @""));
    return YES;
}

- (BOOL)edited {
    adif::StationProfile now = _saved;
    if (![self apply:&now problem:nil field:nil]) return YES;
    return now.name != _saved.name || now.fields != _saved.fields || now.facts != _saved.facts || now.tqslLocation != _saved.tqslLocation ||
           now.links != _saved.links;
}

- (void)setExpanded:(BOOL)expanded {
    _expanded = expanded;
    _body.hidden = !expanded;
    setChevron(_chevron, expanded);
}

- (void)showFacts {
    [self setExpanded:YES];
    [self.superview layoutSubtreeIfNeeded];
    NSRect facts = [self convertRect:_factsHeading.bounds fromView:_factsHeading];
    facts.size.height += 220;  // the heading and the facts under it
    [self scrollRectToVisible:facts];
    [self.window makeFirstResponder:_factBoxes.firstObject];
}

- (void)focusName {
    [self.window makeFirstResponder:_name];
}

- (void)setStatus:(NSString *)text failed:(BOOL)failed {
    _status.stringValue = text ?: @"";
    _status.textColor = failed ? theme::error() : theme::faint();
    [self refreshButtons];
}

- (void)toggleExpanded:(id)sender {
    [self setExpanded:!_expanded];
}

- (void)changed:(id)sender {
    [self refreshButtons];
}

- (void)controlTextDidChange:(NSNotification *)notification {
    [self refreshButtons];
}

- (void)saveTapped:(id)sender {
    [self.owner profileCardSave:self];
}

- (void)revertTapped:(id)sender {
    [self.owner profileCardRevert:self];
}

- (void)useTapped:(id)sender {
    [self.owner profileCardUse:self];
}

- (void)duplicateTapped:(id)sender {
    [self.owner profileCardDuplicate:self];
}

- (void)removeTapped:(id)sender {
    [self.owner profileCardRemove:self];
}


@end
