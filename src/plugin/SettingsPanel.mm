#import "SettingsPanel.h"
#import "Theme.h"
#import "Accordion.h"
#import "Night.h"
#import "L10n.h"

#import "Integrations.h"
#import "Lookup.h"
#import "Spots.h"
#import "Night.h"
#import "Shortcuts.h"
#import "LocalDB.h"
#import "Applications.h"
#import "Monitor.h"
#import "Sync.h"
#import "Network.h"
#import "SpecUpdate.h"
#import "Radio.h"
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
#include <map>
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

// A card that can be dragged into place in its list (Accounts', Spot Sources'): drawn as a gap while it is dragged, and
// lifted closed.
@protocol ADIFDraggableCard <NSObject>
@property(nonatomic) BOOL placeholder;
@property(nonatomic, readonly) BOOL expanded;
- (void)setExpanded:(BOOL)expanded;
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
@interface ADIFNodeForm : NSObject <NSComboBoxDelegate>
- (instancetype)initWithPrefix:(NSString *)prefix;
@property(nonatomic, readonly) NSView *view;
@property(nonatomic, readonly) NSComboBox *nodeBox;
// A node chosen from the list: whether its list says a callsign login may post spots (false: a password, registration,
// or a skimmer feed).
@property(nonatomic, copy) void (^onNodeChosen)(bool takesSpots);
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
    _nodeBox.delegate = self;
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

- (void)comboBoxSelectionDidChange:(NSNotification *)note {
    NSInteger i = _nodeBox.indexOfSelectedItem;
    if (i >= 0 && (size_t)i < spotfeeds::kNodeCount && self.onNodeChosen) self.onNodeChosen(spotfeeds::kNodes[i].takesSpots);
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

// ── Keyboard Shortcuts: the table's rows, and the field that takes the keys pressed ──

// The commands with a shortcut, in the menu's order.
@interface ADIFShortcutRows : NSObject <NSTableViewDataSource, NSTableViewDelegate> {
@public
    std::vector<std::string> ids;
}
- (void)reload;
@end

@implementation ADIFShortcutRows
- (void)reload {
    ids.clear();
    for (const shortcuts::Command &c : shortcuts::commands())
        if (!shortcuts::shortcutOf(c).empty()) ids.push_back(c.id);
}
- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView {
    return (NSInteger)ids.size();
}
- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    NSTextField *f = [tableView makeViewWithIdentifier:column.identifier owner:self];
    if (!f) {
        f = [NSTextField labelWithString:@""];
        f.identifier = column.identifier;
        f.lineBreakMode = NSLineBreakByTruncatingTail;
    }
    const shortcuts::Command *c = row >= 0 && (size_t)row < ids.size() ? shortcuts::find(ids[(size_t)row]) : nullptr;
    BOOL keys = [column.identifier isEqualToString:@"shortcut"];
    f.stringValue = !c ? @"" : keys ? ADIFString(shortcuts::shortcutOf(*c)) : c->item.title;
    f.font = keys ? [NSFont monospacedSystemFontOfSize:NSFont.systemFontSize weight:NSFontWeightRegular] : [NSFont systemFontOfSize:NSFont.systemFontSize];
    return f;
}
@end

// Takes the next keys pressed (Escape cancels), whatever they are: the menus don't see them while it is focused.
@interface ADIFKeyRecorder : NSView
@property(nonatomic, copy) void (^onKeys)(NSString *key, NSEventModifierFlags modifiers);
@property(nonatomic, copy) void (^onCancel)(void);
@property(nonatomic, copy) void (^onRefused)(void);
@end

@implementation ADIFKeyRecorder
- (BOOL)acceptsFirstResponder {
    return YES;
}
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    if (self.window.firstResponder != self) return NO;
    [self take:event];
    return YES;
}
- (void)keyDown:(NSEvent *)event {
    [self take:event];
}
- (void)take:(NSEvent *)event {
    if ([event.charactersIgnoringModifiers isEqualToString:@"\x1b"]) {
        if (self.onCancel) self.onCancel();
        return;
    }
    NSString *key = nil;
    NSEventModifierFlags modifiers = 0;
    if (shortcuts::fromEvent(event, &key, &modifiers)) {
        if (self.onKeys) self.onKeys(key, modifiers);
    } else if (self.onRefused) {
        self.onRefused();
    }
}
- (BOOL)becomeFirstResponder {
    self.needsDisplay = YES;
    return YES;
}
- (void)drawRect:(NSRect)dirty {
    NSBezierPath *box = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 1, 1) xRadius:6 yRadius:6];
    [NSColor.textBackgroundColor setFill];
    [box fill];
    [(self.window.firstResponder == self ? NSColor.keyboardFocusIndicatorColor : NSColor.separatorColor) setStroke];
    box.lineWidth = self.window.firstResponder == self ? 2 : 1;
    [box stroke];
}
@end

@interface ADIFSettingsPanel () <NSTextFieldDelegate, NSSearchFieldDelegate>
// Accounts: the cards' actions, and dragging one into place (points in the list's coordinates).
- (NSStackView *)listForCard:(NSView *)card;
- (void)beginDragOf:(NSView<ADIFDraggableCard> *)card at:(NSPoint)point;
- (void)dragOf:(NSView<ADIFDraggableCard> *)card to:(NSPoint)point event:(NSEvent *)event;
- (void)endDragOf:(NSView<ADIFDraggableCard> *)card;
- (void)moveCard:(NSView<ADIFDraggableCard> *)card by:(NSInteger)steps;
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
- (void)profileCardDefault:(ADIFProfileCard *)card;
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
@interface ADIFAccountCard : ADIFSettingsCard <NSTextFieldDelegate, ADIFDraggableCard>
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

// A spot source's card on Spot Sources, made as an account's is: a heading (the handle to drag it by, its symbol, name and a
// line about it, its state, its switch and the chevron) with its pills under it, opening to what it does, in plain words,
// and its settings. Dragging the cards sets their order: New QSO posts its spots to the first DX cluster node that takes
// them (Used for spotting), as Look up uses the first callbook account.
@interface ADIFSourceCard : ADIFSettingsCard <ADIFDraggableCard>
@property(nonatomic, readonly) NSString *key;  // spothole, psk, node.<id>, clubsota, hrdlog
@property(nonatomic) BOOL placeholder;
@property(nonatomic, readonly) BOOL expanded;
@property(nonatomic, readonly) NSSwitch *toggle;
@property(nonatomic, readonly) ADIFStatusPill *statePill;
@property(nonatomic, readonly) NSTextField *statusLine;  // what it is doing now (opened)
- (instancetype)initWithKey:(NSString *)key
                      title:(NSString *)title
                   subtitle:(NSString *)subtitle
                     symbol:(NSString *)symbol
                     toggle:(NSSwitch *)toggle
                      pills:(NSArray<ADIFCapabilityPill *> *)pills
                      about:(NSString *)about
                    details:(NSString *)details
                       body:(NSArray<NSView *> *)body
                      owner:(ADIFSettingsPanel *)owner;
- (void)setExpanded:(BOOL)expanded;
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
    NSView<ADIFDraggableCard> *_dragCard;  // the card being dragged: an account's or a spot source's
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
    NSStackView *_spotsCards;                                       // a card a source, rebuilt by rebuildSpotCards
    NSMutableDictionary<NSString *, ADIFSourceCard *> *_spotCards;   // the cards, by key
    NSButton *_spotsAdd;                                            // Add... in the heading
    NSMutableDictionary<NSString *, NSArray<ADIFCapabilityPill *> *> *_spotsPills;  // what each source does, and whether it can now
    NSButton *_spotsSpotholePrograms, *_spotsSpotholeDx, *_spotsPskSave;
    NSMutableDictionary<NSString *, ADIFNodeForm *> *_spotsNodeForms;  // each node card's form, by node id
    NSMutableDictionary<NSString *, NSButton *> *_spotsNodePost;       // each node card's "may post" box
    NSPopUpButton *_spotsClubsotaWhich;
    NSWindow *_spotsAddSheet;                                       // Add Spot Source
    ADIFNodeForm *_spotsAddForm;
    NSButton *_spotsAddPost;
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
    NSStackView *_appsView, *_appsCards;                                      // Applications: its group, its cards
    NSMutableDictionary<NSString *, ADIFSourceCard *> *_appCards;              // by key, "app.<id>"
    NSMutableDictionary<NSString *, NSArray<ADIFCapabilityPill *> *> *_appPills;
    NSMutableDictionary<NSString *, NSDictionary<NSString *, NSControl *> *> *_appFields;  // each card's fields, by instance id
    NSButton *_appsAdd, *_appsRemote, *_appsFollow;
    NSWindow *_appsAddSheet;                                                  // Add Application
    id _appsObserver, _appsRadioObserver;
    NSSwitch *_night, *_recordPanel;                // Preferences' Night Mode; Editor's Record Panel
    id _nightObserver, _shortcutsObserver;
    NSTableView *_shortcutsTable;                    // Preferences → Keyboard Shortcuts
    id _shortcutRows;                                // its rows (ADIFShortcutRows)
    NSTextField *_shortcutsStatus;
    NSWindow *_shortcutSheet;                        // Add or Change a shortcut
    NSPopUpButton *_shortcutCommand;                 // Add: the command
    NSTextField *_shortcutKeys, *_shortcutProblem;
    NSButton *_shortcutSet;
    NSString *_shortcutEditing;                      // Change: the command's id
    NSString *_shortcutPendingKey;
    NSEventModifierFlags _shortcutPendingModifiers;
    NSStackView *_dbBooks, *_dbCards;                          // Database: the logbooks' cards; Recorded Spots and Backup & Restore
    NSMutableDictionary<NSString *, ADIFSourceCard *> *_dbBookCards;
    NSMutableDictionary<NSString *, NSTextField *> *_dbBookNames;
    NSButton *_dbAdd;
    NSStackView *_dbDataGroup;
    NSSwitch *_dbSpotsSwitch, *_dbAutoBackup;
    NSPopUpButton *_dbKeep;
    NSTextField *_dbProblem, *_dbFile;
    ADIFSourceCard *_dbSpotsCard, *_dbBackupCard;
    id _dbObserver;
    NSStackView *_syncView, *_syncCards;                       // Sync: the pipelines' cards
    NSMutableDictionary<NSString *, ADIFSourceCard *> *_syncCardsByKey;  // "sync.<id>"
    NSMutableDictionary<NSString *, NSString *> *_syncLogs;    // each pipeline's log as chosen, until Save
    NSButton *_syncStart, *_syncAuto, *_syncAdd;
    NSTextField *_syncState;
    NSArray *_syncObserver;
    NSStackView *_stationProfileRow;  // Your Station: the profile in use
    NSSwitch *_slowNetwork;
    NSTextField *_adifUpdate;  // ADIF Version: what is known of newer versions
    NSButton *_adifWeekly, *_adifCheck;
    id _adifUpdateObserver;
    id _stationProfileObserver;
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

    NSArray<NSStackView *> *primaryGroups = @[ [self stationSection], [self editorSection], [self languageSection], [self offlineSection], [self slowNetworkSection], [self nightSection],
                                                [self keyboardSection], [self countrySection], [self lotwSection], [self potaSection],
                                                [self iotaSection], [self mapDetailSection], [self spotsSection], [self applicationsSection],
                                                [self syncSection], [self databaseSection], _dbDataGroup ];
    for (NSStackView *group in primaryGroups) [self registerGroup:group];
    [self registerGroup:_outlinesGroup];
    [self registerGroup:_adifVersionGroup];
    [self registerGroup:_adxGroup];

    NSStackView *accountsGroup = [self accountsSection];
    [self registerGroup:accountsGroup];
    NSStackView *profilesGroup = [self profilesSection];
    [self registerGroup:profilesGroup];

    // The pages, in the sidebar's order: each one's key, title, description, symbol and content, together so they stay in
    // step. POTA Parks shows on Data too: its card moves to whichever of the two is open (selectCategory).
    struct Page {
        NSString *key, *title, *description, *symbol;
        NSArray<NSView *> *content;
    };
    const Page pageTable[] = {
        {@"station", N(@"Station"), N(@"Station identity, callsign, grid square and logs folder."), @"antenna.radiowaves.left.and.right",
         @[ _welcome, _groups[@"settings.station"] ]},
        {@"profiles", N(@"Profiles"),
         N(@"Station profiles for the places, rigs and callsigns you operate from, with each one's LoTW signing and logbook accounts."),
         @"rectangle.stack.person.crop", @[ profilesGroup ]},
        {@"editor", N(@"Editor"), N(@"Validation, syntax highlighting, autocomplete, the Record Panel and ADIF compatibility."), @"square.and.pencil",
         @[ _groups[@"settings.editor"], _adxGroup, _adifVersionGroup ]},
        {@"application", N(@"Preferences"), N(@"Night Mode, Offline Mode, a slow connection, language and keyboard shortcuts."), @"slider.horizontal.3",
         @[ _groups[@"settings.night"], _groups[@"settings.offline"], _groups[@"settings.slownet"], _groups[@"settings.language"], _groups[@"settings.keyboard"] ]},
        {@"accounts", N(@"Online Accounts"), N(@"Accounts for the online services ADIF Lint looks up and uploads to."), @"key", @[ accountsGroup ]},
        {@"applications", N(@"Applications"),
         N(@"Programs on this Mac that ADIF Lint listens to: WSJT-X, N1MM Logger+, MacLoggerDX, rigctld and others, and the log files they write."),
         @"macwindow.on.rectangle", @[ _groups[@"settings.applications"] ]},
        {@"sync", N(@"Sync"),
         N(@"What happens to the QSOs your applications log: the log they go into, a local logbook, and the online logbooks that get "
           @"them, each when you choose."),
         @"arrow.triangle.2.circlepath", @[ _groups[@"settings.sync"] ]},
        {@"database", N(@"Database"), N(@"ADIF Lint's own database on this Mac: local logbooks, the spots it records, and backups of them."),
         @"externaldrive", @[ _groups[@"settings.database"], _groups[@"settings.database.data"] ]},
        {@"map", N(@"Map"),
         N(@"Map detail puts streets, buildings and place names on the Map when you zoom in. Download the regions you log from or "
           @"activate: each is kept on this Mac, so the Map draws it fast and without a network connection. Choose a level of detail; "
           @"more detail means a bigger download."),
         @"map", @[ _groups[@"settings.mapdetail"], _detailRegionCards ]},
        {@"data", N(@"QSO Data"), N(@"What QSOs are checked and filled in from: country data, LoTW users, IOTA groups and POTA parks."), @"cylinder.split.1x2",
         @[ _groups[@"settings.country"], _groups[@"settings.lotwusers"], _groups[@"settings.iota"] ]},
        {@"pota", N(@"POTA"), N(@"POTA parks and their outlines for the Map."), @"leaf", @[ _groups[@"settings.pota"], _outlinesGroup ]},
        {@"spot-sources", N(@"Spot Sources"), N(@"Where spots come from: SpotHole, PSKReporter, DX cluster nodes and ClubsOTA; and where yours are posted."),
         @"dot.radiowaves.left.and.right", @[ _groups[@"settings.spots"] ]},
    };
    NSMutableArray<NSString *> *pageKeys = [NSMutableArray array], *pageTitles = [NSMutableArray array], *descriptions = [NSMutableArray array],
                               *symbols = [NSMutableArray array];
    NSMutableArray<NSArray<NSView *> *> *content = [NSMutableArray array];
    for (const Page &p : pageTable) {
        [pageKeys addObject:p.key];
        [pageTitles addObject:p.title];
        [descriptions addObject:p.description];
        [symbols addObject:p.symbol];
        [content addObject:p.content];
    }
    _categoryKeys = pageKeys;
    _categoryTitles = pageTitles;
    NSMutableArray<NSView *> *pagesInOrder = [NSMutableArray array];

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

    // Each category's symbol (the table above), as in System Settings' sidebar; its page heading shows it large in the accent
    // colour.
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
    // A quiet line between the page's heading and its settings: the system separator, as between a page's sections, so it
    // bounds the content without drawing the eye (it follows the appearance, Night Mode's too).
    NSBox *headingRule = settingsRule();
    headingRule.identifier = @"settings.headingRule";
    [main addArrangedSubview:headingRule];
    [headingRule.widthAnchor constraintEqualToAnchor:main.widthAnchor constant:-36].active = YES;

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
    ADIFWrapRow *buttons = [ADIFWrapRow rowWithViews:@[ save ]];
    // The profile in use, as the Map's workflows are chosen: a segment each (a popup when there are many).
    _stationProfileRow = [NSStackView stackViewWithViews:@[]];
    _stationProfileRow.identifier = @"settings.station.profilerow";
    if (!_stationProfileObserver) {
        __weak ADIFSettingsPanel *weakSelf = self;
        _stationProfileObserver = [NSNotificationCenter.defaultCenter addObserverForName:ADIFStationProfileChangedNotification object:nil
                                                                                   queue:NSOperationQueue.mainQueue
                                                                              usingBlock:^(NSNotification *) {
                                                                                  [weakSelf fillStationProfiles];
                                                                                  [weakSelf rebuildProfiles];
                                                                              }];
    }
    [self fillStationProfiles];
    _stationStatus = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _stationStatus.identifier = @"settings.station.status";
    NSTextField *help = wrapping(@"Used when a log doesn't say: New QSO fills STATION_CALLSIGN and MY_GRIDSQUARE from them "
                                 @"in a new log, and the exports use the callsign. Worked Before searches the logs folder.",
                                 NSFont.smallSystemFontSize, theme::faint());
    return sectionStack(N(@"Your Station"), @"person.crop.circle", @[ help, field(T(@"Callsign:"), _stationCall), field(T(@"Grid:"), _stationGrid), field(T(@"Logs folder:"), folder),
                                               field(T(@"Profile in use:"), _stationProfileRow), buttons, _stationStatus ],
                        @"settings.station");
}

// The profile in use: "Log's Own" (the log's own station fields), then each profile; a segment each, as the Map's
// workflows, or a popup when there are more than five. Choosing one makes it active (station::chooseProfile).
- (void)fillStationProfiles {
    if (!_stationProfileRow) return;
    for (NSView *v in [_stationProfileRow.arrangedSubviews copy]) [v removeFromSuperview];
    std::vector<adif::StationProfile> list = station::profiles();
    NSMutableArray<NSString *> *names = [NSMutableArray arrayWithObject:T(@"Log's Own")];
    for (const adif::StationProfile &p : list) [names addObject:ADIFString(p.name)];
    NSInteger chosen = station::chosenProfile();
    std::string fallback = station::defaultProfile();
    NSString *tip = T(@"The station fields New QSO writes: the log's own (its last QSO's), or a profile's. The default profile (Profiles) is the "
                      @"one in use when Nextpad++ starts.");
    if (list.size() <= 5) {
        NSSegmentedControl *seg = [NSSegmentedControl segmentedControlWithLabels:names trackingMode:NSSegmentSwitchTrackingSelectOne target:self
                                                                          action:@selector(stationProfileChosen:)];
        seg.selectedSegment = chosen;
        seg.identifier = @"settings.station.profile";
        seg.toolTip = tip;
        for (NSInteger i = 1; i < seg.segmentCount; ++i)
            if (ADIFStd(names[(NSUInteger)i]) == fallback) [seg setToolTip:T(@"The default profile") forSegment:i];
        [_stationProfileRow addArrangedSubview:seg];
    } else {
        NSPopUpButton *popup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
        [popup addItemsWithTitles:names];
        [popup selectItemAtIndex:chosen];
        popup.target = self;
        popup.action = @selector(stationProfileChosen:);
        popup.identifier = @"settings.station.profile";
        popup.toolTip = tip;
        [_stationProfileRow addArrangedSubview:popup];
    }
}

- (void)stationProfileChosen:(NSControl *)sender {
    NSInteger index = [sender isKindOfClass:NSSegmentedControl.class] ? ((NSSegmentedControl *)sender).selectedSegment
                                                                       : ((NSPopUpButton *)sender).indexOfSelectedItem;
    station::chooseProfile(index);
    std::vector<adif::StationProfile> list = station::profiles();
    _stationStatus.stringValue = index >= 1 && (size_t)index <= list.size()
                                     ? TF(@"{name} is active: New QSO writes its station fields.", @{@"name" : ADIFString(list[(size_t)index - 1].name)})
                                     : T(@"New QSO writes the log's own station fields.");
}

// Station Profiles (Your Station can be a panel of its own): the host shows Settings at its Profiles.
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
    // Newer versions: adif.org.uk looked at each week (or now); one published is read into the checks (SpecUpdate.h).
    _adifUpdate = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _adifUpdate.identifier = @"settings.adifversion.update";
    _adifWeekly = [NSButton checkboxWithTitle:T(@"Look for new ADIF versions each week (adif.org.uk)") target:self action:@selector(adifWeeklyChanged:)];
    _adifWeekly.identifier = @"settings.adifversion.weekly";
    _adifWeekly.toolTip = T(@"Reads adif.org.uk's latest release number once a week; a new version's files are downloaded, read into the checks "
                            @"and tried on its own test QSOs. Not offline or on a slow connection.");
    _adifCheck = [NSButton buttonWithTitle:T(@"Check Now") target:self action:@selector(adifCheckNow:)];
    _adifCheck.identifier = @"settings.adifversion.check";
    NSStackView *updateRow = [NSStackView stackViewWithViews:@[ _adifWeekly, _adifCheck ]];
    updateRow.spacing = 12;
    if (!_adifUpdateObserver) {
        __weak ADIFSettingsPanel *weakSelf = self;
        _adifUpdateObserver = [NSNotificationCenter.defaultCenter addObserverForName:ADIFSpecUpdateChangedNotification object:nil queue:NSOperationQueue.mainQueue
                                                                           usingBlock:^(NSNotification *) { [weakSelf fillAdifUpdate]; }];
    }
    _adifVersionGroup = sectionGroup(N(@"ADIF Version"), @"doc.text", @[ field(T(@"Check against:"), _adifVersion), help, updateRow, _adifUpdate ],
                                     @"settings.adifversion", YES, nil);
    [self fillAdifUpdate];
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
    _recordPanel = [self toggleWithAction:@selector(editorOption:)];
    _recordPanel.tag = 6;
    _recordPanel.identifier = @"settings.recordpanel.switch";
    [rows addObject:toggleRow(T(@"Record Panel: the record at the caret as a table beside the editor"), _recordPanel)];
    return sectionGroup(N(@"Editing"), @"pencil", rows, @"settings.editor", YES, nil);
}

- (void)adifVersionChosen:(id)sender {
    if (self.onAdifVersion) self.onAdifVersion(_adifVersion.selectedItem.representedObject ?: @"");
    [self summarize];
}

- (void)refreshAdifVersions {
    NSString *chosen = _adifVersion.selectedItem.representedObject ?: @"";
    [_adifVersion removeAllItems];
    for (const auto &[value, title] : adifhost::adifVersionChoices()) {
        [_adifVersion addItemWithTitle:ADIFString(title)];
        _adifVersion.lastItem.representedObject = ADIFString(value);
    }
    NSInteger at = [_adifVersion indexOfItemWithRepresentedObject:chosen];
    [_adifVersion selectItemAtIndex:at < 0 ? 0 : at];
    [self fillAdifUpdate];
    [self summarize];
}

- (void)fillAdifUpdate {
    if (!_adifUpdate) return;
    _adifUpdate.stringValue = adifupdates::checking() ? T(@"Looking at adif.org.uk...") : ADIFString(adifupdates::status());
    _adifWeekly.state = adifupdates::weekly() ? NSControlStateValueOn : NSControlStateValueOff;
    _adifCheck.enabled = !adifupdates::checking();
}

- (void)adifWeeklyChanged:(NSButton *)sender {
    adifupdates::setWeekly(sender.state == NSControlStateValueOn);
}

- (void)adifCheckNow:(id)sender {
    __weak ADIFSettingsPanel *weakSelf = self;
    adifupdates::checkNow(^(BOOL, NSString *message) {
        ADIFSettingsPanel *me = weakSelf;
        if (!me) return;
        [me fillAdifUpdate];
        if (message.length && !adifupdates::checking()) me->_adifUpdate.stringValue = message;
    });
    [self fillAdifUpdate];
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

- (void)setRecordPanel:(BOOL)on {
    _recordPanel.state = on ? NSControlStateValueOn : NSControlStateValueOff;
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
                                 @"everything that works on this Mac's files goes on, and Sync Activity still hears the programs on "
                                 @"this Mac.",
                                 NSFont.smallSystemFontSize, theme::faint());
    return sectionGroup(N(@"Offline Mode"), @"wifi.slash", @[ help ], @"settings.offline", YES, _offline);
}

// Slow Network Connection: the small requests operating needs, none of the heavy ones (Network.h).
- (NSStackView *)slowNetworkSection {
    _slowNetwork = [self toggleWithAction:@selector(slowNetworkToggled:)];
    _slowNetwork.identifier = @"settings.slownet.switch";
    _slowNetwork.accessibilityLabel = T(@"Slow network connection: only the requests operating needs");
    _slowNetwork.state = ADIFSlowNetwork() ? NSControlStateValueOn : NSControlStateValueOff;
    NSView *help = explained(@"For a slow or metered link (a phone's hotspot, a satellite link): callbook lookups, uploads and Sync, imports you "
                             @"ask for, and the spot list from Spothole and ClubsOTA every five minutes go on; the heavy downloads wait.",
                             @"Left out while it is on: DX cluster connections and PSKReporter's reports, Map Detail and park-outline "
                             @"downloads, space weather, and the LoTW user list's weekly update. Turn it off when you're on a faster "
                             @"connection, and they pick up where they left off.");
    return sectionGroup(N(@"Slow Network Connection"), @"tortoise", @[ help ], @"settings.slownet", YES, _slowNetwork);
}

- (void)slowNetworkToggled:(NSSwitch *)sender {
    ADIFSetSlowNetwork(sender.state == NSControlStateValueOn);
    [self summarize];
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

- (NSStackView *)nightSection {
    _night = [self toggleWithAction:@selector(nightToggled:)];
    _night.identifier = @"settings.night.switch";
    _night.state = ADIFNightMode() ? NSControlStateValueOn : NSControlStateValueOff;
    if (!_nightObserver) {
        __weak ADIFSettingsPanel *weakSelf = self;
        _nightObserver = [[NSNotificationCenter defaultCenter] addObserverForName:ADIFNightModeChangedNotification object:nil queue:nil
                                                                       usingBlock:^(NSNotification *) {
                                                                           ADIFSettingsPanel *me = weakSelf;
                                                                           if (me) me->_night.state = ADIFNightMode() ? NSControlStateValueOn : NSControlStateValueOff;
                                                                       }];
    }
    NSView *help = explained(@"Red on black, to keep your night vision: the Map in its Night palette, and every window drawn red: ADIF Lint's, "
                             @"Nextpad++'s editor and its other windows, and each one opened while it is on.",
                             @"Title bars and the menu bar are drawn by macOS, outside any app: for the whole screen, add macOS's Color Filters "
                             @"(System Settings, Accessibility, Display, Color Filters: Color Tint, red).");
    return sectionGroup(N(@"Night Mode"), @"moon.stars", @[ help ], @"settings.night", YES, _night);
}

- (void)nightToggled:(NSSwitch *)sender {
    ADIFSetNightMode(sender.state == NSControlStateValueOn);
}

- (NSStackView *)keyboardSection {
    NSView *help = explained(@"ADIF Lint's commands that have a shortcut. Add gives one to another command; Change and Remove act on the "
                             @"one chosen.",
                             @"A shortcut is its menu item's: one set in Nextpad++'s Shortcut Mapper (Edit, Shortcut Mapper, the Plugin "
                             @"commands tab) shows here too, and Nextpad++ puts its own back when it starts. The ones set here are kept in "
                             @"ADIFLint.ini and put back on commands that have none. A shortcut needs Command, Control or Option (a function "
                             @"key will do alone); one another menu item already uses is refused, naming it.");
    ADIFShortcutRows *rows = [[ADIFShortcutRows alloc] init];
    [rows reload];
    _shortcutRows = rows;
    _shortcutsTable = [[NSTableView alloc] initWithFrame:NSZeroRect];
    _shortcutsTable.identifier = @"settings.keyboard.table";
    _shortcutsTable.usesAlternatingRowBackgroundColors = YES;
    _shortcutsTable.allowsMultipleSelection = NO;
    _shortcutsTable.target = self;
    _shortcutsTable.doubleAction = @selector(shortcutChange:);
    NSTableColumn *command = [[NSTableColumn alloc] initWithIdentifier:@"command"];
    command.title = T(@"Command");
    command.resizingMask = NSTableColumnAutoresizingMask;
    command.width = 280;
    NSTableColumn *keys = [[NSTableColumn alloc] initWithIdentifier:@"shortcut"];
    keys.title = T(@"Shortcut");
    keys.width = 110;
    [_shortcutsTable addTableColumn:command];
    [_shortcutsTable addTableColumn:keys];
    _shortcutsTable.columnAutoresizingStyle = NSTableViewFirstColumnOnlyAutoresizingStyle;
    _shortcutsTable.dataSource = rows;
    _shortcutsTable.delegate = rows;
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    scroll.documentView = _shortcutsTable;
    scroll.hasVerticalScroller = YES;
    scroll.autohidesScrollers = YES;
    scroll.borderType = NSBezelBorder;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll.heightAnchor constraintEqualToConstant:170].active = YES;
    NSButton *add = [NSButton buttonWithTitle:T(@"Add...") target:self action:@selector(shortcutAdd:)];
    add.identifier = @"settings.keyboard.add";
    NSButton *change = [NSButton buttonWithTitle:T(@"Change...") target:self action:@selector(shortcutChange:)];
    change.identifier = @"settings.keyboard.change";
    NSButton *remove = [NSButton buttonWithTitle:T(@"Remove") target:self action:@selector(shortcutRemove:)];
    remove.identifier = @"settings.keyboard.remove";
    NSStackView *buttons = [NSStackView stackViewWithViews:@[ add, change, remove ]];
    buttons.spacing = 8;
    _shortcutsStatus = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _shortcutsStatus.identifier = @"settings.keyboard.status";
    if (!_shortcutsObserver) {
        __weak ADIFSettingsPanel *weakSelf = self;
        _shortcutsObserver = [[NSNotificationCenter defaultCenter] addObserverForName:ADIFShortcutsChangedNotification object:nil queue:nil
                                                                           usingBlock:^(NSNotification *) { [weakSelf reloadShortcuts]; }];
    }
    NSStackView *group = sectionGroup(N(@"Keyboard Shortcuts"), @"keyboard", @[ help, scroll, buttons, _shortcutsStatus ], @"settings.keyboard", YES, nil);
    [scroll.widthAnchor constraintEqualToAnchor:help.widthAnchor].active = YES;
    return group;
}

- (void)reloadShortcuts {
    [(ADIFShortcutRows *)_shortcutRows reload];
    [_shortcutsTable reloadData];
}

// The chosen row's command, "" none.
- (std::string)chosenShortcut {
    ADIFShortcutRows *rows = (ADIFShortcutRows *)_shortcutRows;
    NSInteger r = _shortcutsTable.selectedRow;
    return r >= 0 && (size_t)r < rows->ids.size() ? rows->ids[(size_t)r] : std::string();
}

- (void)shortcutRemove:(id)sender {
    std::string id = [self chosenShortcut];
    if (id.empty()) {
        _shortcutsStatus.stringValue = T(@"Choose the shortcut to remove.");
        return;
    }
    shortcuts::remove(id);
    _shortcutsStatus.stringValue = @"";
}

- (void)shortcutAdd:(id)sender {
    [self showShortcutSheet:nil];
}

- (void)shortcutChange:(id)sender {
    std::string id = [self chosenShortcut];
    if (id.empty()) {
        _shortcutsStatus.stringValue = T(@"Choose the shortcut to change.");
        return;
    }
    [self showShortcutSheet:ADIFString(id)];
}

// Add or Change: the command (Add: chosen from those with no shortcut), the keys pressed, Set.
- (void)showShortcutSheet:(NSString *)commandId {
    if (_shortcutSheet) return;
    _shortcutEditing = commandId;
    _shortcutPendingKey = nil;
    _shortcutPendingModifiers = 0;
    NSWindow *sheet = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 440, 230) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    sheet.identifier = @"settings.keyboard.sheet";
    sheet.releasedWhenClosed = NO;
    _shortcutSheet = sheet;
    NSTextField *title = [NSTextField labelWithString:commandId ? T(@"Change Shortcut") : T(@"Add Shortcut")];
    title.font = [NSFont systemFontOfSize:15 weight:NSFontWeightSemibold];
    NSView *which = nil;
    if (commandId) {
        const shortcuts::Command *c = shortcuts::find(ADIFStd(commandId));
        which = [NSTextField labelWithString:c ? c->item.title : commandId];
    } else {
        _shortcutCommand = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
        _shortcutCommand.identifier = @"settings.keyboard.command";
        for (const shortcuts::Command &c : shortcuts::commands())
            if (shortcuts::shortcutOf(c).empty()) {
                [_shortcutCommand addItemWithTitle:c.item.title];
                _shortcutCommand.lastItem.representedObject = ADIFString(c.id);
            }
        which = _shortcutCommand;
    }
    ADIFKeyRecorder *recorder = [[ADIFKeyRecorder alloc] initWithFrame:NSZeroRect];
    recorder.identifier = @"settings.keyboard.recorder";
    recorder.translatesAutoresizingMaskIntoConstraints = NO;
    [recorder.heightAnchor constraintEqualToConstant:34].active = YES;
    _shortcutKeys = [NSTextField labelWithString:T(@"Type the shortcut")];
    _shortcutKeys.identifier = @"settings.keyboard.keys";
    _shortcutKeys.font = [NSFont monospacedSystemFontOfSize:NSFont.systemFontSize + 1 weight:NSFontWeightMedium];
    _shortcutKeys.translatesAutoresizingMaskIntoConstraints = NO;
    [recorder addSubview:_shortcutKeys];
    [NSLayoutConstraint activateConstraints:@[
        [_shortcutKeys.centerYAnchor constraintEqualToAnchor:recorder.centerYAnchor],
        [_shortcutKeys.leadingAnchor constraintEqualToAnchor:recorder.leadingAnchor constant:10]
    ]];
    _shortcutProblem = wrapping(@"", NSFont.smallSystemFontSize, theme::error());
    _shortcutProblem.identifier = @"settings.keyboard.problem";
    __weak ADIFSettingsPanel *weakSelf = self;
    recorder.onKeys = ^(NSString *key, NSEventModifierFlags modifiers) {
        ADIFSettingsPanel *me = weakSelf;
        if (!me) return;
        me->_shortcutPendingKey = key;
        me->_shortcutPendingModifiers = modifiers;
        me->_shortcutKeys.stringValue = ADIFString(shortcuts::describe(key, modifiers));
        me->_shortcutProblem.stringValue = @"";
        me->_shortcutSet.enabled = YES;
    };
    recorder.onRefused = ^{
        ADIFSettingsPanel *me = weakSelf;
        if (me) me->_shortcutProblem.stringValue = T(@"A shortcut needs Command, Control or Option (a function key will do alone).");
    };
    recorder.onCancel = ^{ [weakSelf closeShortcutSheet:nil]; };
    NSButton *cancel = [NSButton buttonWithTitle:T(@"Cancel") target:self action:@selector(closeShortcutSheet:)];
    cancel.identifier = @"settings.keyboard.cancel";
    _shortcutSet = [NSButton buttonWithTitle:T(@"Set") target:self action:@selector(shortcutSetPressed:)];
    _shortcutSet.identifier = @"settings.keyboard.set";
    _shortcutSet.enabled = NO;
    NSView *gap = [NSView new];
    [gap setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSStackView *buttons = [NSStackView stackViewWithViews:@[ gap, cancel, _shortcutSet ]];
    NSStackView *stack = [NSStackView stackViewWithViews:@[ title, which, recorder, _shortcutProblem, buttons ]];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.spacing = 10;
    stack.edgeInsets = NSEdgeInsetsMake(18, 20, 16, 20);
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [sheet.contentView addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:sheet.contentView.topAnchor], [stack.leadingAnchor constraintEqualToAnchor:sheet.contentView.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:sheet.contentView.trailingAnchor],
        [stack.bottomAnchor constraintLessThanOrEqualToAnchor:sheet.contentView.bottomAnchor],
        [recorder.widthAnchor constraintEqualToAnchor:stack.widthAnchor constant:-40], [buttons.widthAnchor constraintEqualToAnchor:stack.widthAnchor constant:-40],
        [_shortcutProblem.widthAnchor constraintEqualToAnchor:stack.widthAnchor constant:-40]
    ]];
    theme::host(sheet);
    NSWindow *parent = self.view.window;
    if (parent) [parent beginSheet:sheet completionHandler:nil];
    else [sheet makeKeyAndOrderFront:nil];
    [sheet makeFirstResponder:recorder];
}

- (void)closeShortcutSheet:(id)sender {
    NSWindow *sheet = _shortcutSheet;
    _shortcutSheet = nil;
    if (!sheet) return;
    if (sheet.sheetParent) [sheet.sheetParent endSheet:sheet];
    [sheet orderOut:nil];
}

- (void)shortcutSetPressed:(id)sender {
    std::string id = _shortcutEditing ? ADIFStd(_shortcutEditing) : ADIFStd(_shortcutCommand.selectedItem.representedObject);
    if (id.empty() || !_shortcutPendingKey) return;
    std::string conflict;
    if (!shortcuts::assign(id, _shortcutPendingKey, _shortcutPendingModifiers, &conflict)) {
        _shortcutProblem.stringValue = conflict.empty() ? T(@"That shortcut can't be used.")
                                                        : TF(@"{item} uses it already: choose another, or remove it there first.",
                                                             @{@"item" : ADIFString(conflict)});
        return;
    }
    [self closeShortcutSheet:nil];
    _shortcutsStatus.stringValue = @"";
}

- (void)selectCategory:(NSString *)key {
    NSUInteger index = [_categoryKeys indexOfObject:key];
    if (index == NSNotFound) return;
    // POTA Parks belongs to both Data and POTA: its one card goes to the page shown (Data's last, POTA's first).
    if ([key isEqualToString:@"data"] || [key isEqualToString:@"pota"]) {
        NSView *parks = _groups[@"settings.pota"];
        NSStackView *page = _categoryPages[key];
        if (parks && page && parks.superview != page) {
            if ([parks.superview isKindOfClass:NSStackView.class]) [(NSStackView *)parks.superview removeArrangedSubview:parks];
            [parks removeFromSuperview];
            if ([key isEqualToString:@"data"]) [page addArrangedSubview:parks];
            else [page insertArrangedSubview:parks atIndex:0];
            [parks.widthAnchor constraintEqualToAnchor:page.widthAnchor].active = YES;
        }
    }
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
    if ([matchedCategory isEqualToString:@"spot-sources"])  // a source's setting opens its card
        for (NSString *key in _spotCards)
            if (match && [match isDescendantOf:_spotCards[key]]) [_spotCards[key] setExpanded:YES];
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
    if ([ident hasPrefix:@"settings.applications"] || [ident hasPrefix:@"settings.apps."]) return @"applications";
    if ([ident hasPrefix:@"settings.database"] || [ident hasPrefix:@"settings.db."]) return @"database";
    if ([ident hasPrefix:@"settings.sync"]) return @"sync";
    if ([ident hasPrefix:@"settings.language"] || [ident hasPrefix:@"settings.offline"] || [ident hasPrefix:@"settings.night"] ||
        [ident hasPrefix:@"settings.keyboard"] || [ident hasPrefix:@"settings.slownet"]) return @"application";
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
    {ai::kQslConfirmations, N(@"Confirmations"), @"checkmark.seal", N(@"Uploads & Confirmations' Download... brings its confirmations into your log.")},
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

- (NSStackView *)listForCard:(NSView *)card {
    if ([card.identifier hasPrefix:@"settings.db."] || [card.identifier hasPrefix:@"settings.sync."]) return nil;  // not dragged
    if (card.superview == _appsCards) return _appsCards;
    return [card isKindOfClass:ADIFAccountCard.class] ? _accountList : _spotsCards;
}

// ── Dragging a card into place (Accounts and Spot Sources) ──

- (void)accountCard:(ADIFAccountCard *)card beginDragAt:(NSPoint)point {
    if (!card.isNew) [self beginDragOf:card at:point];
}
- (void)accountCard:(ADIFAccountCard *)card dragTo:(NSPoint)point event:(NSEvent *)event {
    [self dragOf:card to:point event:event];
}
- (void)accountCardEndDrag:(ADIFAccountCard *)card {
    [self endDragOf:card];
}
- (void)accountCard:(ADIFAccountCard *)card movedBy:(NSInteger)steps {
    if (!card.isNew) [self moveCard:card by:steps];
}

// The order changed while dragging: the pills that follow the order (Used for lookup, Used for spotting) follow it.
- (void)orderChangedIn:(NSStackView *)list {
    if (list == _accountList) [self refreshLookupPills];
    else if (list == _appsCards) return;  // kept when dropped
    else [self refreshSpotPostingPills];
}

// A card was dropped or moved: its list's order is kept.
- (void)cardDropped:(NSView *)card {
    if ([card isKindOfClass:ADIFAccountCard.class]) [self accountCardDropped:(ADIFAccountCard *)card];
    else if (card.superview == _appsCards) [self appCardsReordered];
    else [self spotCardsReordered];
}

// Picked up: the card is drawn lifted above the list, following the pointer, and its place in the list is a gap.
- (void)beginDragOf:(NSView<ADIFDraggableCard> *)card at:(NSPoint)point {
    if (_dragCard) [self endDragOf:_dragCard];  // one left unfinished (its release never came): dropped where it is
    NSStackView *list = [self listForCard:card];
    if (!list || list.arrangedSubviews.count < 2 || [list.arrangedSubviews indexOfObject:card] == NSNotFound) return;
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
- (void)dragOf:(NSView<ADIFDraggableCard> *)card to:(NSPoint)point event:(NSEvent *)event {
    if (card != _dragCard) return;
    NSStackView *list = [self listForCard:card];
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
    [self orderChangedIn:list];
}

// Dropped: the picture settles into the gap, the card shows again, and the order is kept.
- (void)endDragOf:(NSView<ADIFDraggableCard> *)card {
    if (card != _dragCard) return;
    [NSCursor pop];
    ADIFDragGhost *ghost = _dragGhost;
    BOOL reopen = _dragWasExpanded;
    _dragCard = nil;
    _dragGhost = nil;
    NSStackView *list = [self listForCard:card];
    [list layoutSubtreeIfNeeded];
    NSRect target = card.frame;
    animate(list, 0.15, ^{ ghost.frame = target; },
            ^{
                [ghost removeFromSuperview];
                card.placeholder = NO;
                if (reopen) [card setExpanded:YES];
            });
    [self cardDropped:card];
}

// The heading's menu (and VoiceOver's actions): a step up or down, or to the top.
- (void)moveCard:(NSView<ADIFDraggableCard> *)card by:(NSInteger)steps {
    NSStackView *list = [self listForCard:card];
    NSInteger from = (NSInteger)[list.arrangedSubviews indexOfObject:card];
    if (from == NSNotFound || _dragCard) return;
    NSInteger to = MAX(0, MIN((NSInteger)list.arrangedSubviews.count - 1, from + steps));
    if (to == from) return;
    animate(list, 0.18,
            ^{
                [list removeArrangedSubview:card];
                [list insertArrangedSubview:card atIndex:to];
                [list layoutSubtreeIfNeeded];
            },
            nil);
    [self cardDropped:card];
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
    std::string old = list[index].name;
    list[index] = p;
    if (!station::saveProfiles(list)) {
        [card setStatus:T(@"The profiles file could not be written.") failed:YES];
        return;
    }
    if (chosen && renamed) station::chooseProfile((NSInteger)index + 1);  // New QSO keeps it under its new name
    if (renamed && station::defaultProfile() == old) station::setDefaultProfile(p.name);  // and the default, too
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

// Activate: the profile in use now (New QSO's Station popup chooses it; Operating Aids' scripts and Sync follow).
- (void)profileCardUse:(ADIFProfileCard *)card {
    std::vector<adif::StationProfile> list = station::profiles();
    NSUInteger index = [self profileIndex:card in:list];
    if (index == NSNotFound) return;
    station::chooseProfile((NSInteger)index + 1);
    [self rebuildProfiles];
    [card setStatus:TF(@"{name} is active: New QSO now writes its fields.", @{@"name" : card.profileName}) failed:NO];
}

// Default: the profile made active each time the plugin starts.
- (void)profileCardDefault:(ADIFProfileCard *)card {
    station::setDefaultProfile(ADIFStd(card.profileName));
    [self rebuildProfiles];
    [card setStatus:TF(@"{name} is the default: it is the one in use each time Nextpad++ starts.", @{@"name" : card.profileName}) failed:NO];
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
    if (station::defaultProfile() == ADIFStd(name)) station::setDefaultProfile("");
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
    // What spotting is, for someone new to it; the i says more. From DXSpider's user manual (v1.51) and its RBN page
    // (2025-02-08), the RBN's Telnet servers page, WSJT-X's user guide, CQ WW's 2026 rules and POTA's rules (2026-10-04).
    NSView *help = explained(
        @"A spot says a station is on the air now: its call and frequency, posted by someone who heard it. Spot sources bring "
        @"spots to the Map and to Spots & Hunting; some also take the spots you post. Drag the cards into the order you want: "
        @"New QSO posts your spots to the first DX cluster node that takes them (Used for spotting).",
        @"DX cluster spots are posted by operators to a DX cluster node; each node passes them on to the nodes it is linked to, so "
        @"a spot posted to one reaches the network. Skimmer spots come from the Reverse Beacon Network (RBN): receivers that decode "
        @"CW, RTTY and FT8 and spot every station calling CQ. They are decoded by machine (their spotter's call ends in -#), and "
        @"there are tens of thousands an hour, so turn them on at a node (its set/skimmer command) rather than from the RBN itself, "
        @"whose servers are meant for clusters. Program spots are activators at parks, summits and other places (POTA, WWFF, "
        @"SOTA...), which Spothole and ClubsOTA gather. Reception reports (PSKReporter) are what digital-mode programs decoded, "
        @"sent by themselves: who hears whom, not spots.\n\nPosting: spot other stations, not yourself, on a DX cluster; contests "
        @"have their own rules (CQ WW's forbid self-spotting, and skimmer spots are for assisted entries). POTA asks activators "
        @"to spot themselves on its own site, which ClubsOTA does for its programme.");
    help.identifier = @"settings.spots.help";
    _spotsSpothole = [self cardToggle];
    _spotsSpothole.identifier = @"settings.spots.spothole";
    _spotsPsk = [self cardToggle];
    _spotsPsk.identifier = @"settings.spots.psk";
    _spotsClubsota = [self cardToggle];
    _spotsClubsota.identifier = @"settings.spots.clubsota";
    _spotsHrdlog = [self cardToggle];
    _spotsHrdlog.identifier = @"settings.spots.hrdlog";
    _spotsNodeSwitches = [NSMutableDictionary dictionary];
    _spotsNodeForms = [NSMutableDictionary dictionary];
    _spotsNodePost = [NSMutableDictionary dictionary];
    _spotCards = [NSMutableDictionary dictionary];
    _spotsCards = cardList(@"settings.spots.cards");
    _spotsAdd = [NSButton buttonWithTitle:T(@"Add...") target:self action:@selector(showAddSpotSource:)];
    _spotsAdd.identifier = @"settings.spots.add";
    if (!_spotsObserver)
        _spotsObserver = [[NSNotificationCenter defaultCenter] addObserverForName:ADIFSpotsChangedNotification
                                                                           object:nil
                                                                            queue:nil
                                                                       usingBlock:^(NSNotification *) { [self fillSpotsStatus]; }];
    // Spothole's settings: which of its spots to ask for.
    _spotsSpotholePrograms = [ADIFWrappingCheckbox boxWithTitle:@"Programs' spots: POTA, WWFF, GMA, WWBOTA, IOTA and the others it gathers (never SOTA)"
                                                         target:self
                                                         action:@selector(spotsChanged:)];
    _spotsSpotholePrograms.identifier = @"settings.spots.spotholePrograms";
    _spotsSpotholeDx = [ADIFWrappingCheckbox boxWithTitle:@"Plain DX spots: the DX clusters it reads" target:self action:@selector(spotsChanged:)];
    _spotsSpotholeDx.identifier = @"settings.spots.spotholeDx";
    // PSKReporter's: whose reports.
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
    _spotsPskSave = [NSButton buttonWithTitle:T(@"Save") target:self action:@selector(spotsChanged:)];
    _spotsPskSave.identifier = @"settings.spots.save";
    // ClubsOTA's: which of its spots.
    _spotsClubsotaWhich = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    [_spotsClubsotaWhich addItemsWithTitles:@[ T(@"Its own spots and the RBN's"), T(@"Its whole board, with POTA's") ]];
    _spotsClubsotaWhich.target = self, _spotsClubsotaWhich.action = @selector(spotsChanged:);
    _spotsClubsotaWhich.identifier = @"settings.spots.clubsotaWhich";
    _spotsClubsotaWhich.toolTip = T(@"ClubsOTA's own spots (with their clubs) and the RBN's, or its whole board, which adds POTA's spots: Spothole "
                                    @"brings those too, so the Map would have them twice");
    _spotsView = sectionGroup(N(@"Configured Sources"), @"antenna.radiowaves.left.and.right", @[ help, _spotsCards ], @"settings.spots", NO, _spotsAdd);
    [self fillSpots];
    return _spotsView;
}

// Every switch in Settings: the mini size, in proportion to the cards' headings, so that a row's switch (Editor,
// Preferences, Database) and a card's (accounts, applications, spot sources) are the same size. Its action is called
// when it changes.
- (NSSwitch *)toggleWithAction:(SEL)action {
    NSSwitch *toggle = [[NSSwitch alloc] initWithFrame:NSZeroRect];
    toggle.controlSize = NSControlSizeMini;
    toggle.target = self;
    toggle.action = action;
    return toggle;
}

// A spot source card's switch (the size every switch here is).
- (NSSwitch *)cardToggle {
    return [self toggleWithAction:@selector(spotsChanged:)];
}

// A pill of what a source does; its state and tooltip are fillSpotsPills'.
static ADIFCapabilityPill *sourcePill(NSString *title, NSString *symbol, NSString *ident) {
    ADIFCapabilityPill *p = [ADIFCapabilityPill pillWithTitle:T(title) symbol:symbol];
    p.identifier = ident;
    return p;
}

// The cards' order, as dragged ("spothole,psk,node.c1,..."): the keys in that order, and any not in it (a new node, an
// account set up) after them, in their own order.
- (NSArray<NSString *> *)spotOrder:(NSArray<NSString *> *)keys {
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (NSString *k in [ADIFString(adifhost::setting("spotsOrder")) componentsSeparatedByString:@","])
        if ([keys containsObject:k] && ![out containsObject:k]) [out addObject:k];
    for (NSString *k in keys)
        if (![out containsObject:k]) [out addObject:k];
    return out;
}

// The cards, afresh, in their order; a card that was open stays open.
- (void)rebuildSpotCards {
    spotfeeds::Config c = spotfeeds::config();
    NSMutableSet<NSString *> *open = [NSMutableSet set];
    for (NSString *k in _spotCards)
        if (_spotCards[k].expanded) [open addObject:k];
    for (NSView *v in [_spotsCards.arrangedSubviews copy]) [v removeFromSuperview];
    [_spotCards removeAllObjects];
    _spotsPills = [NSMutableDictionary dictionary];
    [_spotsNodeSwitches removeAllObjects];
    [_spotsNodeForms removeAllObjects];
    [_spotsNodePost removeAllObjects];
    NSString *spots = N(@"Spots"), *spotting = N(@"Spotting"), *spotsSymbol = @"dot.radiowaves.left.and.right";
    NSMutableDictionary<NSString *, ADIFSourceCard *> *made = [NSMutableDictionary dictionary];

    _spotsPills[@"spothole"] = @[ sourcePill(spots, spotsSymbol, @"settings.spots.capability.spothole.spots") ];
    made[@"spothole"] = [[ADIFSourceCard alloc] initWithKey:@"spothole" title:@"SpotHole"
        subtitle:T(@"POTA, WWFF, GMA and other programs, and DX clusters")
        symbol:@"antenna.radiowaves.left.and.right" toggle:_spotsSpothole pills:_spotsPills[@"spothole"]
        about:T(@"Spothole gathers spots from the DX clusters and from outdoor programs (POTA, WWFF, GMA, WWBOTA, IOTA and many more) in one "
                @"place. ADIF Lint reads them every 2 minutes, as Spothole asks of programs, and never posts to it.")
        details:T(@"spothole.app, by M0TRT and contributors. SOTA's spots are left out: SOTA's terms don't allow software like this to use "
                  @"them without approval.")
        body:@[ _spotsSpotholePrograms, _spotsSpotholeDx ] owner:self];

    _spotsPills[@"psk"] = @[ sourcePill(N(@"Reports"), @"waveform.path.ecg", @"settings.spots.capability.psk.reports") ];
    made[@"psk"] = [[ADIFSourceCard alloc] initWithKey:@"psk" title:@"PSKReporter" subtitle:T(@"Who hears whom, on the digital modes")
        symbol:@"waveform.path.ecg" toggle:_spotsPsk pills:_spotsPills[@"psk"]
        about:T(@"Reception reports, not spots: programs such as WSJT-X send what they decode, by themselves (in WSJT-X, Settings, Reporting, "
                @"Enable PSK Reporter Spotting). They show who hears whom, your own signal included, and how well. ADIF Lint asks at most "
                @"every 5 minutes, as PSKReporter asks, and follows its live feed.")
        details:nil
        body:@[ field(colon(T(@"Reports")), _spotsPskQuery), field(T(@"Callsign:"), _spotsPskCall), field(colon(T(@"State or section")), _spotsPskArea),
                field(colon(T(@"Your email")), _spotsEmail), _spotsPskSave ]
        owner:self];

    for (const spotfeeds::ClusterNode &n : c.clusters) {
        NSString *idStr = ADIFString(n.id), *key = [@"node." stringByAppendingString:idStr];
        bool first = &n == &c.clusters.front();  // the first node keeps the old identifiers of the one node there was
        _spotsPills[key] = @[ sourcePill(spots, spotsSymbol, first ? @"settings.spots.capability.cluster.spots" : [key stringByAppendingString:@".spots"]),
                              sourcePill(spotting, @"megaphone",
                                         first ? @"settings.spots.capability.cluster.spotting" : [key stringByAppendingString:@".spotting"]) ];
        NSSwitch *toggle = [self cardToggle];
        toggle.identifier = [@"settings.spots.switch." stringByAppendingString:idStr];
        toggle.state = n.on ? NSControlStateValueOn : NSControlStateValueOff;
        _spotsNodeSwitches[idStr] = toggle;
        ADIFNodeForm *form = [[ADIFNodeForm alloc] initWithPrefix:[@"settings.spots." stringByAppendingString:idStr]];
        [form load:n];
        _spotsNodeForms[idStr] = form;
        NSButton *post = [ADIFWrappingCheckbox boxWithTitle:@"New QSO may post my spots to this node" target:nil action:nil];
        post.identifier = [NSString stringWithFormat:@"settings.spots.%@.post", idStr];
        post.state = n.post ? NSControlStateValueOn : NSControlStateValueOff;
        post.toolTip = T(@"Some nodes take spots only from users with a password or a registration on their site: leave this off for them. "
                         @"Spots go to the first node in the list that has it on.");
        _spotsNodePost[idStr] = post;
        NSButton *save = [NSButton buttonWithTitle:T(@"Save") target:self action:@selector(spotsNodeSave:)];
        save.identifier = [NSString stringWithFormat:@"settings.spots.%@.save", idStr];
        NSButton *remove = [NSButton buttonWithTitle:T(@"Remove") target:self action:@selector(spotsNodeRemove:)];
        remove.identifier = [NSString stringWithFormat:@"settings.spots.%@.remove", idStr];
        NSStackView *buttons = [NSStackView stackViewWithViews:@[]];
        [buttons addView:save inGravity:NSStackViewGravityLeading];
        [buttons addView:remove inGravity:NSStackViewGravityTrailing];
        std::string where = n.host + ":" + std::to_string(n.port);
        std::string software;
        for (size_t i = 0; i < spotfeeds::kNodeCount; ++i)
            if (adif::equalsNoCase(n.host, spotfeeds::kNodes[i].host) && n.port == spotfeeds::kNodes[i].port) software = spotfeeds::kNodes[i].software;
        NSString *subtitle = software.empty() ? TF(@"DX cluster node, {node}", @{@"node" : ADIFString(where)})
                                              : TF(@"DX cluster node, {node} ({software})", @{@"node" : ADIFString(where), @"software" : ADIFString(software)});
        made[key] = [[ADIFSourceCard alloc] initWithKey:key title:ADIFString(n.label()) subtitle:subtitle symbol:@"network" toggle:toggle
            pills:_spotsPills[key]
            about:T(@"A DX cluster node: you log in with your callsign, and it sends you the spots its users post and those of the nodes it is "
                    @"linked to. A spot you post goes to every linked node. Its software's commands choose what it sends you, such as skimmer "
                    @"(RBN) spots: Insert Command has them.")
            details:T(@"ADIF Lint never logs in with a password: a node that asks for one is stopped. Spots arrive as the node sends them, "
                      @"while the Map shows spots. The connection is plain telnet, as DX clusters are.")
            body:@[ form.view, post, buttons ] owner:self];
        form.onNodeChosen = ^(bool takesSpots) { post.state = takesSpots ? NSControlStateValueOn : NSControlStateValueOff; };
    }

    if (c.clubsotaShown) {
        bool account = ADIFIntegrationAccount("clubsota") != nil;
        NSMutableArray *pills = [NSMutableArray arrayWithObject:sourcePill(spots, spotsSymbol, @"settings.spots.capability.clubsota.spots")];
        if (account) [pills addObject:sourcePill(spotting, @"megaphone", @"settings.spots.capability.clubsota.spotting")];
        _spotsPills[@"clubsota"] = pills;
        NSMutableArray<NSView *> *body = [NSMutableArray arrayWithObject:field(colon(T(@"Spots")), _spotsClubsotaWhich)];
        NSStackView *buttons = [NSStackView stackViewWithViews:@[]];
        if (account) {
            NSButton *b = [NSButton buttonWithTitle:T(@"Account...") target:self action:@selector(spotsAccount:)];
            b.identifier = @"settings.spots.account.clubsota";
            [buttons addView:b inGravity:NSStackViewGravityLeading];
        }
        if (c.clubsotaAdded && !account) {
            NSButton *b = [NSButton buttonWithTitle:T(@"Remove") target:self action:@selector(spotsClubsotaRemove:)];
            b.identifier = @"settings.spots.clubsota.remove";
            [buttons addView:b inGravity:NSStackViewGravityTrailing];
        }
        if (buttons.views.count) [body addObject:buttons];
        made[@"clubsota"] = [[ADIFSourceCard alloc] initWithKey:@"clubsota" title:@"ClubsOTA" subtitle:T(@"Park activations, from an independent club programme")
            symbol:@"leaf" toggle:_spotsClubsota pills:pills
            about:account ? T(@"Spots of park activations from ClubsOTA, an independent club awards programme, every minute. With its account, "
                              @"New QSO can spot you on it while you activate a park (Myself, on ClubsOTA).")
                          : T(@"Spots of park activations from ClubsOTA, an independent club awards programme, every minute; no token needed. "
                              @"Its account (Accounts) adds spotting yourself while you activate.")
            details:T(@"clubsota.app; park data is provided by Parks on the Air®, and ClubsOTA is not affiliated with it.")
            body:body owner:self];
    }

    if (c.hrdlogShown) {
        _spotsPills[@"hrdlog"] = @[ sourcePill(N(@"On Air"), @"megaphone", @"settings.spots.capability.hrdlog.spotting") ];
        NSButton *b = [NSButton buttonWithTitle:T(@"Account...") target:self action:@selector(spotsAccount:)];
        b.identifier = @"settings.spots.account.hrdlog";
        made[@"hrdlog"] = [[ADIFSourceCard alloc] initWithKey:@"hrdlog" title:@"HRDLog.net On Air" subtitle:T(@"Your frequency, mode and rig, as you log")
            symbol:@"dot.radiowaves.up.forward" toggle:_spotsHrdlog pills:_spotsPills[@"hrdlog"]
            about:T(@"Not spots: HRDLog.net On Air shows your frequency, mode and rig on hrdlog.net while you operate. New QSO offers it in Spot "
                    @"when logging (My frequency, on HRDLog.net On Air). It has nothing to set here; its callsign and upload code are its account's.")
            details:nil body:@[ b ] owner:self];
    }

    for (NSString *key in [self spotOrder:made.allKeys.count ? [self naturalSpotKeys:c] : @[]]) {
        ADIFSourceCard *card = made[key];
        if (!card) continue;
        _spotCards[key] = card;
        [_spotsCards addArrangedSubview:card];
        [card.widthAnchor constraintEqualToAnchor:_spotsCards.widthAnchor].active = YES;
        if ([open containsObject:key]) [card setExpanded:YES];
    }
}

// The cards' keys in their natural order: the two always there, the nodes, then ClubsOTA and HRDLog.net.
- (NSArray<NSString *> *)naturalSpotKeys:(const spotfeeds::Config &)c {
    NSMutableArray<NSString *> *keys = [NSMutableArray arrayWithObjects:@"spothole", @"psk", nil];
    for (const spotfeeds::ClusterNode &n : c.clusters) [keys addObject:[@"node." stringByAppendingString:ADIFString(n.id)]];
    if (c.clubsotaShown) [keys addObject:@"clubsota"];
    if (c.hrdlogShown) [keys addObject:@"hrdlog"];
    return keys;
}

// The cards were dragged or moved: their order is kept, and the nodes take it (the first that takes spots is Used for
// spotting).
- (void)spotCardsReordered {
    NSMutableArray<NSString *> *keys = [NSMutableArray array];
    for (NSView *v in _spotsCards.arrangedSubviews)
        if ([v isKindOfClass:ADIFSourceCard.class]) [keys addObject:((ADIFSourceCard *)v).key];
    adifhost::setSetting("spotsOrder", ADIFStd([keys componentsJoinedByString:@","]));
    spotfeeds::Config c = spotfeeds::config();
    std::vector<spotfeeds::ClusterNode> ordered;
    for (NSString *k in keys)
        if ([k hasPrefix:@"node."])
            for (const spotfeeds::ClusterNode &n : c.clusters)
                if (n.id == ADIFStd([k substringFromIndex:5])) ordered.push_back(n);
    if (ordered.size() == c.clusters.size()) {
        c.clusters = ordered;
        spotfeeds::setConfig(c);
    }
    [self fillSpotsPills];
}

- (void)refreshSpotPostingPills {
    [self spotCardsReordered];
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

// Each card's state pill (Ready, Connected, Receiving, Not answering, Off) and its status line.
- (void)fillSpotsStatus {
    spotfeeds::Config c = spotfeeds::config();
    for (NSString *key in _spotCards) {
        ADIFSourceCard *card = _spotCards[key];
        BOOL on = card.toggle.state == NSControlStateValueOn;
        std::string k = ADIFStd(key);
        int state = on ? spotfeeds::sourceState(k) : 0;
        bool node = [key hasPrefix:@"node."];
        NSString *text = !on ? T(@"Off")
                         : state == 1 ? (node ? T(@"Connecting") : T(@"Asking"))
                         : state == 2 ? (node ? T(@"Connected") : T(@"Receiving"))
                         : state == 3 ? (node ? T(@"Not answering") : T(@"Not answering"))
                                      : T(@"Ready");
        card.statePill.stringValue = text;
        card.statePill.positive = state == 2;
        card.statePill.failed = state == 3;
        card.statePill.toolTip = !on ? T(@"Switched off: switch it on to use it.")
                                 : state == 0 && ![key isEqualToString:@"hrdlog"] ? T(@"It starts when the Map shows spots (Map, Spots, Show).")
                                                                                 : nil;
        std::string st = spotfeeds::sourceStatus(k);
        card.statusLine.stringValue = ADIFString(st);
    }
    _spotsStatus = _spotCards[@"psk"].statusLine;
    [self fillSpotsPills];
}

// Each source's pills: off with its switch; waiting for what it needs; else ready. The node New QSO posts to says Used
// for spotting, as Look up's callbook says Used for lookup.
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
    NSString *spotholeNeeds = !c.spotholePrograms && !c.spotholeDx ? T(@"It needs its programs' spots or plain DX spots chosen (open its card).") : nil;
    set(@"spothole", 0, c.spothole, spotholeNeeds, T(@"Its spots on the Map's Spots layer, while it shows them."));
    int posting = c.postingNode();
    std::string postingName = posting >= 0 ? c.clusters[(size_t)posting].label() : "";
    for (size_t k = 0; k < c.clusters.size(); ++k) {
        const spotfeeds::ClusterNode &n = c.clusters[k];
        NSString *key = [@"node." stringByAppendingString:ADIFString(n.id)];
        NSString *needs = n.host.empty() ? T(@"It needs a node: open its card.")
                          : !n.login.empty() || call.length ? nil
                                                            : T(@"It logs in with your callsign: add it in Your Station, or a login in its card.");
        set(key, 0, n.on, needs, T(@"The node's spots on the Map's Spots layer, while it shows them."));
        NSArray<ADIFCapabilityPill *> *pills = _spotsPills[key];
        if (pills.count < 2) continue;
        ADIFCapabilityPill *p = pills[1];
        if ((int)k == posting && !needs) {  // the one New QSO posts to
            p.title = T(@"Used for spotting");
            p.state = ADIFCapabilityActive;
            p.toolTip = T(@"New QSO's Spot when logging posts the station you worked to this node, while it is connected: the first node "
                          @"in the list that takes your spots. A spot posted to one node reaches the nodes it is linked to.");
        } else {
            p.title = T(@"Spotting");
            if (!n.post) {
                p.state = ADIFCapabilityOff;
                p.toolTip = T(@"This node doesn't get your spots: New QSO may post to it is off in its card (some nodes take spots only "
                              @"with a password or a registration).");
            } else {
                set(key, 1, n.on, needs,
                    posting >= 0 ? TF(@"Your spots go to {node}, the first node in the list that takes them: drag this one above it to use it.",
                                      @{@"node" : ADIFString(postingName)})
                                 : T(@"New QSO's Spot when logging posts to the first node in the list that takes your spots."));
            }
        }
    }
    NSString *pskNeeds = c.pskQuery == 0 ? (c.pskCall.empty() && !call.length ? T(@"It needs a callsign: add it in Your Station, or in its card.") : nil)
                         : c.pskQuery == 1 ? (!grid.length ? T(@"It needs your grid square: add it in Your Station.") : nil)
                         : c.pskArea.empty() && !grid.length ? T(@"It needs a state or section (in its card), or your grid square in Your Station.")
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
    [self fillSpotsStatus];
    [self summarize];
}

// The node's id from a button of its card ("settings.spots.c1.save").
static std::string nodeIdOf(NSButton *b) {
    NSArray<NSString *> *parts = [b.identifier componentsSeparatedByString:@"."];
    return parts.count >= 4 ? ADIFStd(parts[2]) : std::string();
}

// Save in a node's card: the node as its form says.
- (void)spotsNodeSave:(NSButton *)sender {
    std::string id = nodeIdOf(sender);
    ADIFNodeForm *form = _spotsNodeForms[ADIFString(id)];
    ADIFSourceCard *card = _spotCards[[@"node." stringByAppendingString:ADIFString(id)]];
    if (!form) return;
    spotfeeds::ClusterNode n = [form node];
    if (n.host.empty() || n.port <= 0) {
        card.statusLine.stringValue = T(@"Choose a node from the list, or type its host and port (host:port).");
        return;
    }
    spotfeeds::Config c = spotfeeds::config();
    for (spotfeeds::ClusterNode &m : c.clusters)
        if (m.id == id) {
            n.id = id;
            n.on = m.on;
            n.post = _spotsNodePost[ADIFString(id)].state == NSControlStateValueOn;
            m = n;
        }
    spotfeeds::setConfig(c);
    [self fillSpots];
}

- (void)spotsNodeRemove:(NSButton *)sender {
    std::string id = nodeIdOf(sender);
    spotfeeds::Config c = spotfeeds::config();
    c.clusters.erase(std::remove_if(c.clusters.begin(), c.clusters.end(), [&](const spotfeeds::ClusterNode &n) { return n.id == id; }),
                     c.clusters.end());
    spotfeeds::setConfig(c);
    [self fillSpots];
}

- (void)spotsClubsotaRemove:(id)sender {
    spotfeeds::Config c = spotfeeds::config();
    c.clubsotaAdded = false;
    spotfeeds::setConfig(c);
    [self fillSpots];
}

// ── Database: local logbooks (a card each), recorded spots and backups ──

- (NSStackView *)databaseSection {
    NSView *help = explained(@"ADIF Lint's own database, on this Mac: local logbooks, the spots it records, and backups of them. A local "
                             @"logbook keeps each QSO once, and Sync can send QSOs to it as it does to a log file.",
                             @"One SQLite file, ADIFLint.sqlite in the plugin's settings folder. A QSO is the same one when its call, date, "
                             @"minute, band and mode are: added again, it is left as it was. A logbook can be exported as an ADIF file at "
                             @"any time. A backup is a copy of the whole file; Restore puts one back, saving the database as it was first.");
    help.identifier = @"settings.database.help";
    _dbBookCards = [NSMutableDictionary dictionary];
    _dbBookNames = [NSMutableDictionary dictionary];
    _dbBooks = cardList(@"settings.db.books");
    _dbAdd = [NSButton buttonWithTitle:T(@"Add...") target:self action:@selector(dbAddLogbook:)];
    _dbAdd.identifier = @"settings.database.add";
    _dbProblem = wrapping(@"", NSFont.smallSystemFontSize, theme::error());
    _dbProblem.identifier = @"settings.database.problem";
    NSStackView *books = sectionGroup(N(@"Local Logbooks"), @"books.vertical", @[ help, _dbProblem, _dbBooks ], @"settings.database", NO, _dbAdd);

    // Recorded Spots: on or off, how long they are kept, how many there are.
    _dbSpotsSwitch = [self toggleWithAction:@selector(dbSpotsToggled:)];
    _dbSpotsSwitch.identifier = @"settings.db.spots.switch";
    _dbKeep = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    _dbKeep.identifier = @"settings.db.spots.keep";
    for (NSNumber *days in @[ @1, @7, @30, @90, @365, @0 ]) {
        int d = days.intValue;
        [_dbKeep addItemWithTitle:d == 0 ? T(@"For ever") : d == 1 ? T(@"1 day") : d == 365 ? T(@"1 year") : TF(@"{n} days", @{@"n" : days})];
        _dbKeep.lastItem.representedObject = days;
    }
    _dbKeep.target = self;
    _dbKeep.action = @selector(dbKeepChosen:);
    NSButton *clear = [NSButton buttonWithTitle:T(@"Clear Recorded Spots") target:self action:@selector(dbClearSpots:)];
    clear.identifier = @"settings.db.spots.clear";
    _dbSpotsCard = [[ADIFSourceCard alloc] initWithKey:@"db.spots" title:T(@"Recorded Spots") subtitle:@"" symbol:@"dot.radiowaves.left.and.right"
        toggle:_dbSpotsSwitch pills:@[]
        about:T(@"The spots the Map's spot sources bring (DX cluster nodes, PSKReporter, Spothole, ClubsOTA, WSJT-X's decodes), kept for your "
                @"own analysis while this is on.")
        details:T(@"Recorded while the Map shows spots, at most every 10 seconds, each spot once; the ones older than the time chosen go each hour.")
        body:@[ field(colon(T(@"Keep them")), _dbKeep), clear ] owner:self];

    // Backup & Restore.
    _dbAutoBackup = [self toggleWithAction:@selector(dbAutoBackupToggled:)];
    _dbAutoBackup.identifier = @"settings.db.backup.switch";
    NSButton *backup = [NSButton buttonWithTitle:T(@"Back Up Now...") target:self action:@selector(dbBackUp:)];
    backup.identifier = @"settings.db.backup.now";
    NSButton *restore = [NSButton buttonWithTitle:T(@"Restore...") target:self action:@selector(dbRestore:)];
    restore.identifier = @"settings.db.backup.restore";
    NSButton *show = [NSButton buttonWithTitle:T(@"Show in Finder") target:self action:@selector(dbShowInFinder:)];
    show.identifier = @"settings.db.backup.show";
    NSButton *check = [NSButton buttonWithTitle:T(@"Check and Compact") target:self action:@selector(dbCheck:)];
    check.identifier = @"settings.db.backup.check";
    NSStackView *buttons = [NSStackView stackViewWithViews:@[ backup, restore, show, check ]];
    buttons.spacing = 8;
    _dbBackupCard = [[ADIFSourceCard alloc] initWithKey:@"db.backup" title:T(@"Backup & Restore") subtitle:@"" symbol:@"externaldrive"
        toggle:_dbAutoBackup pills:@[]
        about:T(@"A backup is a copy of the whole database. Its switch backs it up each day by itself, keeping the newest seven in the Backups "
                @"folder beside it.")
        details:T(@"Back Up Now saves a copy where you choose. Restore puts a backup back, after saving the database as it is now among the "
                  @"backups, so a restore can itself be undone. Check and Compact checks the file's integrity and frees unused space.")
        body:@[ buttons ] owner:self];
    _dbFile = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _dbFile.identifier = @"settings.database.file";
    _dbCards = cardList(@"settings.db.cards");
    for (ADIFSourceCard *c in @[ _dbSpotsCard, _dbBackupCard ]) {
        [_dbCards addArrangedSubview:c];
        [c.widthAnchor constraintEqualToAnchor:_dbCards.widthAnchor].active = YES;
    }
    _dbDataGroup = sectionGroup(N(@"Spots and Backups"), @"externaldrive", @[ _dbFile, _dbCards ], @"settings.database.data", NO, nil);
    if (!_dbObserver) {
        __weak ADIFSettingsPanel *weakSelf = self;
        _dbObserver = [[NSNotificationCenter defaultCenter] addObserverForName:ADIFDatabaseChangedNotification object:nil queue:nil
                                                                    usingBlock:^(NSNotification *) { [weakSelf fillDatabase]; }];
    }
    [self fillDatabase];
    return books;
}

static NSString *byteText(long long bytes) {
    return [NSByteCountFormatter stringFromByteCount:bytes countStyle:NSByteCountFormatterCountStyleFile];
}

// The logbooks' cards afresh (an open one stays open), the spots' and backups' lines.
- (void)fillDatabase {
    std::vector<adif::db::Logbook> books;
    long long spots = 0, oldest = 0, bytes = 0;
    bool open = false;
    localdb::with([&](adif::db::Database &d) {
        open = d.isOpen();
        if (!open) return;
        books = d.logbooks();
        spots = d.spotCount();
        oldest = d.oldestSpot();
        bytes = d.fileBytes();
    });
    std::string problem = open ? std::string() : localdb::problem();
    _dbProblem.stringValue = problem.empty() ? @"" : TF(@"The database couldn't be opened: {why}", @{@"why" : ADIFString(problem)});
    _dbProblem.hidden = problem.empty();
    _dbAdd.enabled = open;
    NSMutableSet<NSString *> *wasOpen = [NSMutableSet set];
    for (NSString *k in _dbBookCards)
        if (_dbBookCards[k].expanded) [wasOpen addObject:k];
    for (NSView *v in [_dbBooks.arrangedSubviews copy]) [v removeFromSuperview];
    [_dbBookCards removeAllObjects];
    [_dbBookNames removeAllObjects];
    if (books.empty()) {
        NSTextField *none = wrapping(@"No logbooks yet: Add... makes one.", NSFont.smallSystemFontSize, theme::faint());
        none.identifier = @"settings.database.none";
        [_dbBooks addArrangedSubview:none];
        [none.widthAnchor constraintEqualToAnchor:_dbBooks.widthAnchor].active = YES;
    }
    for (const adif::db::Logbook &b : books) {
        NSString *idStr = [NSString stringWithFormat:@"%lld", b.id], *key = [@"db.book." stringByAppendingString:idStr];
        NSString *prefix = [@"settings.db.book." stringByAppendingString:idStr];
        NSTextField *name = [NSTextField textFieldWithString:ADIFString(b.name)];
        name.identifier = [prefix stringByAppendingString:@".name"];
        _dbBookNames[idStr] = name;
        auto button = ^(NSString *title, SEL action, NSString *suffix) {
            NSButton *btn = [NSButton buttonWithTitle:T(title) target:self action:action];
            btn.identifier = [prefix stringByAppendingString:suffix];
            return btn;
        };
        NSStackView *row = [NSStackView stackViewWithViews:@[ button(@"Rename", @selector(dbRename:), @".rename"),
                                                              button(@"Export as ADIF...", @selector(dbExport:), @".export"),
                                                              button(@"Add the Open Log's QSOs", @selector(dbAddOpenLog:), @".addlog") ]];
        row.spacing = 8;
        NSStackView *danger = [NSStackView stackViewWithViews:@[]];
        [danger addView:button(@"Delete...", @selector(dbDelete:), @".delete") inGravity:NSStackViewGravityTrailing];
        std::string when = b.lastQso.size() == 8 ? b.lastQso.substr(0, 4) + "-" + b.lastQso.substr(4, 2) + "-" + b.lastQso.substr(6, 2) : "";
        // Its count is in its pill; the line under its name says when it was last added to, and whose it is.
        NSString *subtitle = [(when.empty() ? T(@"No QSOs yet") : TF(@"Last QSO {date}", @{@"date" : ADIFString(when)}))
            stringByAppendingString:b.callsign.empty() ? @"" : ADIFString(" · " + b.callsign)];
        ADIFSourceCard *card = [[ADIFSourceCard alloc] initWithKey:key title:ADIFString(b.name) subtitle:subtitle symbol:@"book.closed" toggle:nil
            pills:@[] about:TF(@"Made {date}. Sync can keep QSOs here as it does in a log file.", @{@"date" : ADIFString(b.created.substr(0, 10))})
            details:nil body:@[ field(colon(T(@"Name")), name), row, danger ] owner:self];
        card.statePill.stringValue = ADIFString(adifhost::plural((size_t)b.qsos, "QSO"));
        _dbBookCards[key] = card;
        [_dbBooks addArrangedSubview:card];
        [card.widthAnchor constraintEqualToAnchor:_dbBooks.widthAnchor].active = YES;
        if ([wasOpen containsObject:key]) [card setExpanded:YES];
    }
    // Recorded Spots.
    BOOL record = localdb::recordSpots();
    _dbSpotsSwitch.state = record ? NSControlStateValueOn : NSControlStateValueOff;
    NSInteger keepAt = [_dbKeep indexOfItemWithRepresentedObject:@(localdb::keepDays())];
    [_dbKeep selectItemAtIndex:keepAt < 0 ? 2 : keepAt];
    NSString *spotsLine = !spots ? T(@"None recorded yet.")
                                 : TF(@"{n} since {date}", @{@"n" : ADIFString(adifhost::plural((size_t)spots, "spot")),
                                                            @"date" : [NSDateFormatter localizedStringFromDate:[NSDate dateWithTimeIntervalSince1970:(double)oldest]
                                                                                                     dateStyle:NSDateFormatterMediumStyle
                                                                                                     timeStyle:NSDateFormatterNoStyle]});
    _dbSpotsCard.statePill.stringValue = record ? T(@"Recording") : T(@"Off");
    _dbSpotsCard.statePill.positive = record;
    _dbSpotsCard.statusLine.stringValue = spotsLine;
    // Backup & Restore.
    BOOL autoOn = localdb::autoBackup();
    _dbAutoBackup.state = autoOn ? NSControlStateValueOn : NSControlStateValueOff;
    std::string last = localdb::lastBackup();
    _dbBackupCard.statePill.stringValue = autoOn ? T(@"Daily") : T(@"Off");
    _dbBackupCard.statePill.positive = autoOn;
    _dbBackupCard.statusLine.stringValue = last.empty() ? T(@"Not backed up yet.") : TF(@"Last backed up {when}.", @{@"when" : ADIFString(last)});
    _dbFile.stringValue = open ? TF(@"{file}, {size}", @{@"file" : ADIFString(localdb::path()).stringByAbbreviatingWithTildeInPath, @"size" : byteText(bytes)})
                               : @"";
    [self summarize];
}

// The logbook a card's control belongs to ("settings.db.book.3.export" -> 3).
static long long dbBookOf(NSView *v) {
    NSArray<NSString *> *parts = [v.identifier componentsSeparatedByString:@"."];
    return parts.count >= 5 ? parts[3].longLongValue : 0;
}

- (void)dbAddLogbook:(id)sender {
    // A new logbook, named so it is unique; its card opens with its name to change.
    long long id_ = -1;
    std::string error;
    std::string call = adifhost::setting("stationCall"), now = adifhost::utcNow("%Y-%m-%dT%H:%M:%SZ");
    localdb::with([&](adif::db::Database &d) {
        for (int n = 1; n < 100 && id_ < 0; ++n)
            id_ = d.createLogbook(n == 1 ? tr("New Logbook") : trf("New Logbook {n}", {{"n", std::to_string(n)}}), call, now, &error);
    });
    [self fillDatabase];
    ADIFSourceCard *card = _dbBookCards[[NSString stringWithFormat:@"db.book.%lld", id_]];
    [card setExpanded:YES];
    [card scrollRectToVisible:card.bounds];
    NSTextField *name = _dbBookNames[[NSString stringWithFormat:@"%lld", id_]];
    if (name) [self.view.window makeFirstResponder:name];
}

- (void)dbRename:(NSButton *)sender {
    long long id_ = dbBookOf(sender);
    NSTextField *name = _dbBookNames[[NSString stringWithFormat:@"%lld", id_]];
    std::string error;
    bool ok = false;
    std::string newName = ADIFStd(name.stringValue);
    localdb::with([&](adif::db::Database &d) { ok = d.renameLogbook(id_, newName, &error); });
    if (!ok) _dbBookCards[[NSString stringWithFormat:@"db.book.%lld", id_]].statusLine.stringValue = ADIFString(error);
    else [self fillDatabase];
}

- (void)dbExport:(NSButton *)sender {
    long long id_ = dbBookOf(sender);
    NSString *name = _dbBookNames[[NSString stringWithFormat:@"%lld", id_]].stringValue ?: @"Logbook";
    NSString *suggested = [name stringByAppendingPathExtension:@"adi"];
    std::string path;
    if (const char *dir = getenv("ADIFLINT_TEST_SAVE_DIR")) path = std::string(dir) + "/" + ADIFStd(suggested);
    else {
        NSSavePanel *panel = [NSSavePanel savePanel];
        panel.nameFieldStringValue = suggested;
        if ([panel runModal] != NSModalResponseOK || !panel.URL) return;
        path = ADIFStd(panel.URL.path);
    }
    std::string text;
    std::string now = adifhost::utcNow("%Y%m%d %H%M%S");
    localdb::with([&](adif::db::Database &d) { text = d.exportAdif(id_, ADIFLINT_VERSION, now); });
    NSError *error = nil;
    BOOL ok = [[NSData dataWithBytes:text.data() length:text.size()] writeToFile:ADIFString(path) options:NSDataWritingAtomic error:&error];
    _dbBookCards[[NSString stringWithFormat:@"db.book.%lld", id_]].statusLine.stringValue =
        ok ? TF(@"Exported to {file}.", @{@"file" : ADIFString(path).lastPathComponent}) : (error.localizedDescription ?: T(@"Not exported."));
}

- (void)dbAddOpenLog:(NSButton *)sender {
    long long id_ = dbBookOf(sender);
    std::vector<adif::FieldList> records;
    try {
        NppHandle h = adifhost::scintilla();
        const adif::LintResult &r = adifhost::lint(h);
        for (const adif::Record &rec : adif::records(adifhost::text(h), r.model)) records.push_back(rec.fields);
    } catch (...) {
    }
    adif::db::AddResult added;
    std::string error;
    std::string source = adifhost::documentName(), now = adifhost::utcNow("%Y-%m-%dT%H:%M:%SZ");
    localdb::with([&](adif::db::Database &d) { added = d.addQsos(id_, records, source, now, &error); });
    [self fillDatabase];
    _dbBookCards[[NSString stringWithFormat:@"db.book.%lld", id_]].statusLine.stringValue =
        !error.empty() ? ADIFString(error)
                       : TF(@"{added} from {log}; {again} it had already.", @{@"added" : ADIFString(adifhost::plural(added.added, "QSO")),
                                                                              @"log" : ADIFString(source), @"again" : @(added.duplicates)});
}

- (void)dbDelete:(NSButton *)sender {
    long long id_ = dbBookOf(sender);
    NSString *name = _dbBookNames[[NSString stringWithFormat:@"%lld", id_]].stringValue ?: @"";
    if (!getenv("ADIFLINT_TEST_CONFIRM")) {
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = TF(@"Delete the logbook {name}?", @{@"name" : name});
        alert.informativeText = T(@"Its QSOs go with it. Export it as ADIF first if you want to keep them; a backup also has it.");
        [alert addButtonWithTitle:T(@"Delete")];
        [alert addButtonWithTitle:T(@"Cancel")];
        alert.buttons[0].hasDestructiveAction = YES;
        if ([alert runModal] != NSAlertFirstButtonReturn) return;
    }
    std::string error;
    localdb::with([&](adif::db::Database &d) { d.deleteLogbook(id_, &error); });
    [self fillDatabase];
}

- (void)dbSpotsToggled:(NSSwitch *)sender {
    localdb::setRecordSpots(sender.state == NSControlStateValueOn);
}

- (void)dbKeepChosen:(NSPopUpButton *)sender {
    localdb::setKeepDays(((NSNumber *)sender.selectedItem.representedObject).intValue);
    [self fillDatabase];
}

- (void)dbClearSpots:(id)sender {
    localdb::with([](adif::db::Database &d) { d.clearSpots(); });
    [self fillDatabase];
}

- (void)dbAutoBackupToggled:(NSSwitch *)sender {
    localdb::setAutoBackup(sender.state == NSControlStateValueOn);
}

- (void)dbBackUp:(id)sender {
    NSString *suggested = ADIFString("ADIF Lint " + adifhost::utcNow("%Y-%m-%d %H%M") + ".sqlite");
    std::string path;
    if (const char *dir = getenv("ADIFLINT_TEST_SAVE_DIR")) path = std::string(dir) + "/" + ADIFStd(suggested);
    else {
        NSSavePanel *panel = [NSSavePanel savePanel];
        panel.nameFieldStringValue = suggested;
        if ([panel runModal] != NSModalResponseOK || !panel.URL) return;
        path = ADIFStd(panel.URL.path);
    }
    std::string error;
    bool ok = localdb::backupTo(path, &error);
    [self fillDatabase];
    _dbBackupCard.statusLine.stringValue = ok ? TF(@"Backed up to {file}.", @{@"file" : ADIFString(path).lastPathComponent})
                                              : TF(@"Not backed up: {why}", @{@"why" : ADIFString(error)});
}

- (void)dbRestore:(id)sender {
    std::string path;
    if (const char *file = getenv("ADIFLINT_TEST_OPEN_FILE")) path = file;
    else {
        NSOpenPanel *panel = [NSOpenPanel openPanel];
        panel.canChooseDirectories = NO;
        panel.directoryURL = [NSURL fileURLWithPath:ADIFString(localdb::backupFolder())];
        if ([panel runModal] != NSModalResponseOK || !panel.URL) return;
        path = ADIFStd(panel.URL.path);
    }
    adif::db::BackupInfo info;
    std::string error;
    if (!adif::db::Database::readBackup(path, &info, &error)) {
        _dbBackupCard.statusLine.stringValue = TF(@"Not restored: {why}", @{@"why" : ADIFString(error)});
        return;
    }
    if (!getenv("ADIFLINT_TEST_CONFIRM")) {
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = T(@"Restore this backup?");
        alert.informativeText = TF(@"It has {books}, {qsos} and {spots}{when}. Everything in the database now is replaced; it is saved among the "
                                   @"backups first.",
                                   @{@"books" : ADIFString(adifhost::plural((size_t)info.logbooks, "logbook")),
                                     @"qsos" : ADIFString(adifhost::plural((size_t)info.qsos, "QSO")),
                                     @"spots" : ADIFString(adifhost::plural((size_t)info.spots, "spot")),
                                     @"when" : info.created.empty() ? @"" : TF(@", from {when}", @{@"when" : ADIFString(info.created)})});
        [alert addButtonWithTitle:T(@"Restore")];
        [alert addButtonWithTitle:T(@"Cancel")];
        if ([alert runModal] != NSAlertFirstButtonReturn) return;
    }
    bool ok = localdb::restoreFrom(path, &error);
    [self fillDatabase];
    _dbBackupCard.statusLine.stringValue = ok ? TF(@"Restored from {file}.", @{@"file" : ADIFString(path).lastPathComponent})
                                              : TF(@"Not restored: {why}", @{@"why" : ADIFString(error)});
}

- (void)dbShowInFinder:(id)sender {
    [[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:@[ [NSURL fileURLWithPath:ADIFString(localdb::path())] ]];
}

- (void)dbCheck:(id)sender {
    std::string problem, error;
    bool ok = false;
    localdb::with([&](adif::db::Database &d) { ok = d.isOpen() && d.integrityOk(&problem) && d.compact(&error); });
    [self fillDatabase];
    _dbBackupCard.statusLine.stringValue = ok ? T(@"The database is sound, and compacted.")
                                              : TF(@"A problem: {why}", @{@"why" : ADIFString(problem.empty() ? error : problem)});
}

// ── Sync: the Logs pipelines (Sync.h): from the applications, through the steps, into a log, a local logbook and online
// logbooks, each when chosen ──

- (NSStackView *)syncSection {
    NSView *help = explained(
        @"Sync takes the QSOs your applications log and puts them where you want them: into a log (always: it keeps the record "
        @"of what was sent), a local logbook, and your online logbooks, each when you choose. It runs while Nextpad++ runs, "
        @"whether or not this window is open; Sync Activity shows what it is doing.",
        @"An online logbook is sent only the QSOs Sync itself put into the log, never the log's older ones, at the rate its "
        @"service allows; a QSO the log says was sent (Y) or must not be (N) isn't sent. A busy service is tried again later, and "
        @"one that refuses your account stops until you fix it. QSOs that went up are marked in the log, as Uploads & "
        @"Confirmations marks them (when the log is open in another tab, when you next switch to it). QRZ.com is only ever sent "
        @"a new QSO, never a replacement. QSOs no pipeline takes go into Sync Activity's own log.");
    help.identifier = @"settings.sync.help";
    _syncStart = [NSButton buttonWithTitle:T(@"Start Sync") target:self action:@selector(syncStartStop:)];
    _syncStart.identifier = @"settings.sync.startstop";
    _syncAuto = [NSButton checkboxWithTitle:T(@"Start when Nextpad++ starts") target:self action:@selector(syncAutoChanged:)];
    _syncAuto.identifier = @"settings.sync.autostart";
    NSButton *activity = [NSButton buttonWithTitle:T(@"Sync Activity...") target:self action:@selector(syncShowActivity:)];
    activity.identifier = @"settings.sync.activity";
    NSStackView *controls = [NSStackView stackViewWithViews:@[ _syncStart, _syncAuto, activity ]];
    controls.spacing = 14;
    _syncState = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _syncState.identifier = @"settings.sync.state";
    _syncCards = cardList(@"settings.sync.cards");
    _syncCardsByKey = [NSMutableDictionary dictionary];
    _syncLogs = [NSMutableDictionary dictionary];
    _syncAdd = [NSButton buttonWithTitle:T(@"Add...") target:self action:@selector(syncAdd:)];
    _syncAdd.identifier = @"settings.sync.add";
    _syncAdd.toolTip = T(@"A new Logs pipeline: QSOs from your applications into a log, with their station fields and country data");
    if (!_syncObserver) {
        __weak ADIFSettingsPanel *weakSelf = self;
        void (^update)(NSNotification *) = ^(NSNotification *) { [weakSelf fillSyncStatus]; };
        _syncObserver = @[
            [NSNotificationCenter.defaultCenter addObserverForName:ADIFSyncChangedNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:update],
            [NSNotificationCenter.defaultCenter addObserverForName:ADIFApplicationsChangedNotification object:nil queue:NSOperationQueue.mainQueue
                                                        usingBlock:update],
            [NSNotificationCenter.defaultCenter addObserverForName:ADIFAccountsChangedNotification object:nil queue:NSOperationQueue.mainQueue
                                                        usingBlock:update],
        ];
    }
    _syncView = sectionGroup(N(@"Pipelines"), @"arrow.triangle.2.circlepath", @[ help, controls, _syncState, _syncCards ], @"settings.sync", NO, _syncAdd);
    [self rebuildSyncCards];
    [self fillSyncStatus];
    return _syncView;
}

// The view under `root` (or root itself) with this identifier, or nil.
static NSView *viewWithIdentifier(NSView *root, NSString *identifier) {
    if (!root) return nil;
    if ([root.identifier isEqualToString:identifier]) return root;
    for (NSView *v in root.subviews)
        if (NSView *found = viewWithIdentifier(v, identifier)) return found;
    return nil;
}

// A pipeline's control's id ("settings.sync.p1.save" -> "p1").
static std::string syncIdOf(NSView *v) {
    NSArray<NSString *> *parts = [v.identifier componentsSeparatedByString:@"."];
    return parts.count >= 4 ? ADIFStd(parts[2]) : std::string();
}

static NSString *syncTimingTitle(adif::sync::Timing t) {
    switch (t) {
        case adif::sync::Timing::AsLogged: return T(@"As logged");
        case adif::sync::Timing::EndOfSession: return T(@"At the end of a session");
        case adif::sync::Timing::EveryMinutes: return T(@"Every 30 minutes");
        case adif::sync::Timing::Daily: return T(@"Daily at 23:00");
        case adif::sync::Timing::OnRequest: return T(@"Only when I ask");
    }
    return @"";
}

static NSTextField *syncHeading(NSString *text) {
    NSTextField *l = [NSTextField labelWithString:T(text).uppercaseString];
    l.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize weight:NSFontWeightSemibold];
    l.textColor = theme::faint();
    return l;
}

// ── A pipeline's card: sub-cards for where its QSOs come from, each step, and each place they go ──

namespace {
const char *const kStepKinds[] = {"station", "country", "park", "program", "add", "remove"};
NSString *stepKindTitle(const std::string &kind) {
    return kind == "station" ? T(@"Station fields") : kind == "country" ? T(@"Country data") : kind == "park" ? T(@"Park data")
           : kind == "program" ? T(@"Program data") : kind == "add" ? T(@"Add a field") : kind == "remove" ? T(@"Remove a field") : @"";
}
NSString *stepTitle(const adif::sync::Step &st) {
    if (st.kind == "add") return st.field.empty() ? T(@"Add a field") : TF(st.replace ? @"Set {field}" : @"Add {field}", @{@"field" : ADIFString(st.field)});
    if (st.kind == "remove") return st.field.empty() ? T(@"Remove a field") : TF(@"Remove {field}", @{@"field" : ADIFString(st.field)});
    return stepKindTitle(st.kind);
}
NSString *stepAbout(const adif::sync::Step &st) {
    if (st.kind == "station") return T(@"The fields a QSO doesn't have (MY_GRIDSQUARE, MY_RIG...) from the station profile for its STATION_CALLSIGN, else the active profile.");
    if (st.kind == "country") return T(@"DXCC, COUNTRY, CQZ, ITUZ and CONT from the call's prefix (Country Data), where the QSO has none.");
    if (st.kind == "park")
        return T(@"The POTA or WWFF park the other station is activating: from its newest spot on the band, up to an hour before the QSO "
                 @"(POTA_REF or WWFF_REF, SIG and SIG_INFO), or from SIG and SIG_INFO. A POTA park's grid square and state are added "
                 @"where the QSO has none (POTA Parks, in QSO Data).");
    if (st.kind == "program")
        return T(@"SOTA, IOTA, GMA and the other programs: the summit, island or reference the other station is activating, from its "
                 @"newest spot on the band (SOTA_REF, IOTA, SIG and SIG_INFO), or from SIG and SIG_INFO.");
    if (st.kind == "add") return st.replace ? T(@"Sets the field to this value, replacing one the QSO has.") : T(@"Adds the field with this value when the QSO has none.");
    if (st.kind == "remove") return T(@"Takes the field out of each QSO (a program's own APP_ field, say).");
    return @"";
}
NSString *stepSymbol(const std::string &kind) {
    return kind == "station" ? @"person.crop.circle" : kind == "country" ? @"globe" : kind == "park" ? @"leaf" : kind == "program" ? @"mountain.2"
           : kind == "add" ? @"plus.rectangle" : @"minus.rectangle";
}
// The n-th part of a control's identifier ("settings.sync.p1.step.3.up": 4 is "3").
std::string idPart(NSView *v, NSUInteger n) {
    NSArray<NSString *> *parts = [v.identifier componentsSeparatedByString:@"."];
    return parts.count > n ? ADIFStd(parts[n]) : std::string();
}
}  // namespace

// Change a pipeline and keep it: Sync follows at once, and the cards are made again (those open stay open).
- (void)syncChange:(const std::string &)pid with:(void (^)(adif::sync::Pipeline &p))change {
    std::vector<adif::sync::Pipeline> list = syncengine::pipelines();
    for (adif::sync::Pipeline &p : list)
        if (p.id == pid) change(p);
    syncengine::setPipelines(list);
    [self rebuildSyncCards];
    [self fillSyncStatus];
}

- (ADIFSourceCard *)syncSubCard:(NSString *)key title:(NSString *)title subtitle:(NSString *)subtitle symbol:(NSString *)symbol toggle:(NSSwitch *)toggle
                          about:(NSString *)about body:(NSArray<NSView *> *)body {
    ADIFSourceCard *card = [[ADIFSourceCard alloc] initWithKey:key title:title subtitle:subtitle symbol:symbol toggle:toggle pills:@[] about:about
                                                       details:nil body:body owner:self];
    card.statePill.hidden = YES;  // only the log's and the online logbooks' say something (fillSyncStatus)
    _syncCardsByKey[key] = card;
    return card;
}

// The cards afresh, in the pipelines' order; the cards (and sub-cards) that were open stay open.
- (void)rebuildSyncCards {
    using adif::sync::Timing;
    NSMutableSet<NSString *> *open = [NSMutableSet set];
    for (NSString *k in _syncCardsByKey)
        if (_syncCardsByKey[k].expanded) [open addObject:k];
    for (NSView *v in [_syncCards.arrangedSubviews copy]) [v removeFromSuperview];
    [_syncCardsByKey removeAllObjects];
    std::vector<adif::sync::Pipeline> list = syncengine::pipelines();
    if (list.empty()) {
        NSTextField *none = wrapping(@"No pipelines yet: Add... makes one that takes your applications' QSOs into a log.", NSFont.smallSystemFontSize,
                                     theme::faint());
        none.identifier = @"settings.sync.none";
        [_syncCards addArrangedSubview:none];
        [none.widthAnchor constraintEqualToAnchor:_syncCards.widthAnchor].active = YES;
        return;
    }
    std::vector<std::string> accounts = syncengine::accountsSupported();
    for (const adif::sync::Pipeline &p : list) {
        NSString *pid = ADIFString(p.id), *key = [@"sync." stringByAppendingString:pid], *prefix = [@"settings.sync." stringByAppendingString:pid];
        auto ident = ^(NSString *rest) { return [NSString stringWithFormat:@"%@.%@", prefix, rest]; };
        const adif::sync::Destination *log = nullptr, *book = nullptr;
        for (const adif::sync::Destination &d : p.destinations) {
            if (d.kind == "log" && !log) log = &d;
            if (d.kind == "logbook" && !book) book = &d;
        }
        NSMutableArray<NSView *> *body = [NSMutableArray array];
        NSMutableArray<ADIFSourceCard *> *subs = [NSMutableArray array];
        auto add = ^(NSView *v) {
            [body addObject:v];
            if ([v isKindOfClass:ADIFSourceCard.class]) [subs addObject:(ADIFSourceCard *)v];
        };

        NSTextField *name = [NSTextField textFieldWithString:ADIFString(p.name)];
        name.placeholderString = T(@"Logs");
        name.identifier = ident(@"name");
        name.target = self, name.action = @selector(syncRenamed:);
        ((NSTextFieldCell *)name.cell).sendsActionOnEndEditing = YES;
        [name.widthAnchor constraintEqualToConstant:240].active = YES;
        add(field(colon(T(@"Name")), name));

        // ── From ──
        add(syncHeading(@"From"));
        NSMutableArray<NSView *> *fromBody = [NSMutableArray array];
        NSMutableArray<NSString *> *fromNames = [NSMutableArray array];
        std::map<std::string, int> seen;
        for (const adif::apps::Instance &i : applications::instances()) {
            const adif::apps::App *a = adif::apps::find(i.app);
            if (!a || !(a->gives & adif::apps::kQsos)) continue;
            int nth = ++seen[i.app];
            NSString *title = a->protocol == adif::apps::Protocol::FileWatch && !i.path.empty() ? ADIFString(i.path).lastPathComponent
                              : nth > 1 ? [NSString stringWithFormat:@"%s (%d)", a->name, nth] : @(a->name);
            NSButton *box = [NSButton checkboxWithTitle:title target:self action:@selector(syncSourceToggled:)];
            box.identifier = ident([@"from." stringByAppendingString:ADIFString(i.id)]);
            bool on = std::find(p.sources.begin(), p.sources.end(), i.id) != p.sources.end();
            box.state = on ? NSControlStateValueOn : NSControlStateValueOff;
            if (on) [fromNames addObject:title];
            [fromBody addObject:box];
        }
        if (!fromBody.count)
            [fromBody addObject:wrapping(@"No application that logs QSOs yet: add one under Applications.", NSFont.smallSystemFontSize, theme::faint())];
        size_t fileIndex = 0;
        for (const std::string &src : p.sources) {
            if (!adif::sync::isFileSource(src)) continue;
            NSString *path = ADIFString(adif::sync::fileOf(src));
            NSTextField *where = wrapping(path.stringByAbbreviatingWithTildeInPath, NSFont.smallSystemFontSize, NSColor.labelColor);
            NSButton *remove = [NSButton buttonWithTitle:T(@"Remove") target:self action:@selector(syncRemoveFile:)];
            remove.identifier = ident([NSString stringWithFormat:@"file.%zu.remove", fileIndex++]);
            NSStackView *row = [NSStackView stackViewWithViews:@[ [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:@"doc.text" accessibilityDescription:nil]],
                                                                  where, remove ]];
            row.spacing = 8;
            [fromBody addObject:row];
            [fromNames addObject:path.lastPathComponent];
        }
        NSButton *addFile = [NSButton buttonWithTitle:T(@"Add Log File...") target:self action:@selector(syncAddFile:)];
        addFile.identifier = ident(@"files.add");
        addFile.toolTip = T(@"A log on this Mac: each QSO added to it from now on (by New QSO, or typed) goes through this pipeline. Those in it "
                            @"already are left as they are.");
        [fromBody addObject:addFile];
        add([self syncSubCard:[key stringByAppendingString:@".from"] title:T(@"Sources")
                     subtitle:fromNames.count ? [fromNames componentsJoinedByString:@", "] : T(@"None yet")
                       symbol:@"tray.and.arrow.down" toggle:nil
                        about:T(@"The applications whose QSOs it takes as they log them, and local log files whose new QSOs it takes.")
                         body:fromBody]);

        // ── Then: each step, in order ──
        add(syncHeading(@"Then"));
        for (size_t i = 0; i < p.steps.size(); ++i) {
            adif::sync::Step st = adif::sync::parseStep(p.steps[i]);
            NSString *stepPrefix = [NSString stringWithFormat:@"step.%zu", i];
            NSMutableArray<NSView *> *stepBody = [NSMutableArray array];
            if (st.kind == "add" || st.kind == "remove") {
                NSTextField *fieldName = [NSTextField textFieldWithString:ADIFString(st.field)];
                fieldName.placeholderString = T(@"e.g. MY_RIG");
                fieldName.identifier = ident([stepPrefix stringByAppendingString:@".name"]);
                fieldName.target = self, fieldName.action = @selector(syncStepEdited:);
                ((NSTextFieldCell *)fieldName.cell).sendsActionOnEndEditing = YES;
                [fieldName.widthAnchor constraintEqualToConstant:200].active = YES;
                [stepBody addObject:field(colon(T(@"Field")), fieldName)];
                if (st.kind == "add") {
                    NSTextField *value = [NSTextField textFieldWithString:ADIFString(st.value)];
                    value.identifier = ident([stepPrefix stringByAppendingString:@".value"]);
                    value.target = self, value.action = @selector(syncStepEdited:);
                    ((NSTextFieldCell *)value.cell).sendsActionOnEndEditing = YES;
                    [value.widthAnchor constraintEqualToConstant:200].active = YES;
                    [stepBody addObject:field(colon(T(@"Value")), value)];
                    NSButton *replace = [NSButton checkboxWithTitle:T(@"Replace a value the QSO has") target:self action:@selector(syncStepEdited:)];
                    replace.identifier = ident([stepPrefix stringByAppendingString:@".replace"]);
                    replace.state = st.replace ? NSControlStateValueOn : NSControlStateValueOff;
                    [stepBody addObject:replace];
                }
            }
            NSStackView *moves = [NSStackView stackViewWithViews:@[]];
            NSButton *up = [NSButton buttonWithTitle:T(@"Move Up") target:self action:@selector(syncMoveStep:)];
            up.identifier = ident([stepPrefix stringByAppendingString:@".up"]);
            up.enabled = i > 0;
            NSButton *down = [NSButton buttonWithTitle:T(@"Move Down") target:self action:@selector(syncMoveStep:)];
            down.identifier = ident([stepPrefix stringByAppendingString:@".down"]);
            down.enabled = i + 1 < p.steps.size();
            NSButton *remove = [NSButton buttonWithTitle:T(@"Remove Step") target:self action:@selector(syncRemoveStep:)];
            remove.identifier = ident([stepPrefix stringByAppendingString:@".remove"]);
            [moves addView:up inGravity:NSStackViewGravityLeading];
            [moves addView:down inGravity:NSStackViewGravityLeading];
            [moves addView:remove inGravity:NSStackViewGravityTrailing];
            [stepBody addObject:moves];
            add([self syncSubCard:[NSString stringWithFormat:@"%@.step.%zu", key, i]
                            title:[NSString stringWithFormat:@"%zu. %@", i + 1, stepTitle(st)]
                         subtitle:st.kind == "add" && !st.value.empty() ? [@"= " stringByAppendingString:ADIFString(st.value)] : nil
                           symbol:stepSymbol(st.kind) toggle:nil about:stepAbout(st) body:stepBody]);
        }
        if (p.steps.empty())
            add(wrapping(@"No steps: the QSOs go in as they came (one the log has already is still skipped).", NSFont.smallSystemFontSize, theme::faint()));
        NSPopUpButton *addStep = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES];
        addStep.identifier = ident(@"steps.add");
        [addStep addItemWithTitle:T(@"Add Step")];
        for (const char *kind : kStepKinds) {
            [addStep addItemWithTitle:stepKindTitle(kind)];
            addStep.lastItem.representedObject = @(kind);
        }
        addStep.target = self, addStep.action = @selector(syncAddStep:);
        addStep.toolTip = T(@"Steps run in order on each QSO before it goes into the log. A kind may come more than once (several fields added, say).");
        add(addStep);

        // ── To: the log, a local logbook, the online logbooks ──
        add(syncHeading(@"To"));
        NSString *logPath = log ? ADIFString(log->target) : @"";
        NSTextField *pathLabel = wrapping(logPath.length ? logPath.stringByAbbreviatingWithTildeInPath : T(@"No log chosen yet"), NSFont.smallSystemFontSize,
                                          NSColor.labelColor);
        pathLabel.identifier = ident(@"log.path");
        NSButton *choose = [NSButton buttonWithTitle:T(@"Choose...") target:self action:@selector(syncChooseLog:)];
        choose.identifier = ident(@"log.choose");
        NSButton *useOpen = [NSButton buttonWithTitle:T(@"Use the Open Log") target:self action:@selector(syncUseOpenLog:)];
        useOpen.identifier = ident(@"log.useopen");
        NSStackView *logButtons = [NSStackView stackViewWithViews:@[ choose, useOpen ]];
        logButtons.spacing = 8;
        add([self syncSubCard:[key stringByAppendingString:@".to.log"] title:T(@"Log") subtitle:logPath.length ? logPath.lastPathComponent : T(@"No log chosen yet")
                       symbol:@"doc.text" toggle:nil
                        about:T(@"The log its QSOs go into, always: it keeps the record of what was sent. A local log file it takes QSOs from can be its "
                                @"log too; they are in it already.")
                         body:@[ pathLabel, logButtons ]]);
        NSPopUpButton *books = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
        books.identifier = ident(@"logbook");
        [books addItemWithTitle:T(@"None")];
        books.lastItem.tag = 0;
        NSString *bookName = T(@"None");
        localdb::with([&](adif::db::Database &d) {
            for (const adif::db::Logbook &l : d.logbooks()) {
                [books addItemWithTitle:ADIFString(l.name)];
                books.lastItem.tag = (NSInteger)l.id;
            }
        });
        [books selectItemWithTag:book ? (NSInteger)std::atoll(book->target.c_str()) : 0];
        if (book) bookName = books.titleOfSelectedItem ?: bookName;
        books.target = self, books.action = @selector(syncLogbookChosen:);
        add([self syncSubCard:[key stringByAppendingString:@".to.logbook"] title:T(@"Local logbook") subtitle:bookName symbol:@"books.vertical" toggle:nil
                        about:T(@"A logbook in ADIF Lint's own database (Settings, Database) that gets each QSO too.")
                         body:@[ field(colon(T(@"Logbook")), books) ]]);
        for (const std::string &acct : accounts) {
            const adif::sync::Destination *dest = nullptr;
            for (const adif::sync::Destination &d : p.destinations)
                if (d.kind == "account" && d.target == acct) dest = &d;
            const integrations::Integration *in = integrations::find(acct);
            NSString *a = ADIFString(acct);
            NSSwitch *toggle = [self toggleWithAction:@selector(syncAccountToggled:)];
            toggle.identifier = ident([@"to." stringByAppendingString:a]);
            toggle.state = dest && dest->on ? NSControlStateValueOn : NSControlStateValueOff;
            NSPopUpButton *timing = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
            timing.identifier = ident([@"timing." stringByAppendingString:a]);
            for (Timing t : {Timing::AsLogged, Timing::EndOfSession, Timing::EveryMinutes, Timing::Daily, Timing::OnRequest}) {
                [timing addItemWithTitle:syncTimingTitle(t)];
                timing.lastItem.tag = (NSInteger)t;
            }
            Timing chosen = dest ? dest->schedule.timing : adif::sync::limitsFor(acct).defaultTiming;
            [timing selectItemWithTag:(NSInteger)chosen];
            timing.target = self, timing.action = @selector(syncTimingChosen:);
            timing.toolTip = T(@"When it is sent the QSOs waiting: as each is logged, when Sync stops or after a quiet spell, every 30 minutes, "
                               @"once a day, or only when you press Send Now (or upload in Uploads & Confirmations)");
            NSTextField *hold = [NSTextField textFieldWithString:[NSString stringWithFormat:@"%d", dest ? dest->schedule.holdMinutes : 0]];
            hold.identifier = ident([@"hold." stringByAppendingString:a]);
            hold.target = self, hold.action = @selector(syncHoldChanged:);
            ((NSTextFieldCell *)hold.cell).sendsActionOnEndEditing = YES;
            hold.toolTip = T(@"Minutes to wait after a QSO before sending it, so that a correction made in the program reaches the log first");
            [hold.widthAnchor constraintEqualToConstant:48].active = YES;
            NSStackView *holdRow = [NSStackView stackViewWithViews:@[ ADIFLabel(@"Wait"), hold, ADIFLabel(@"minutes after a QSO before sending it") ]];
            holdRow.spacing = 6;
            NSTextField *line = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
            line.identifier = ident([@"status." stringByAppendingString:a]);
            add([self syncSubCard:[NSString stringWithFormat:@"%@.to.%@", key, a] title:ADIFString(in ? in->name : acct)
                         subtitle:dest && dest->on ? syncTimingTitle(chosen) : T(@"Off") symbol:@"icloud.and.arrow.up" toggle:toggle
                            about:ADIFString(adif::sync::limitsFor(acct).source)
                             body:@[ field(colon(T(@"When")), timing), holdRow, line ]]);
        }

        NSStackView *buttons = [NSStackView stackViewWithViews:@[]];
        NSButton *now = [NSButton buttonWithTitle:T(@"Send Now") target:self action:@selector(syncSendNow:)];
        now.identifier = ident(@"sendnow");
        now.toolTip = T(@"Send every online logbook its waiting QSOs now, whatever their timing, within each service's limits");
        NSButton *remove = [NSButton buttonWithTitle:T(@"Remove Pipeline") target:self action:@selector(syncRemove:)];
        remove.identifier = ident(@"remove");
        [buttons addView:now inGravity:NSStackViewGravityLeading];
        [buttons addView:remove inGravity:NSStackViewGravityTrailing];
        add(buttons);

        NSSwitch *toggle = [self toggleWithAction:@selector(syncToggled:)];
        toggle.identifier = ident(@"switch");
        toggle.state = p.on ? NSControlStateValueOn : NSControlStateValueOff;
        NSMutableArray<ADIFCapabilityPill *> *pills = [NSMutableArray array];
        for (const adif::sync::Destination &d : p.destinations) {
            if (d.kind != "account" || !d.on) continue;
            const integrations::Integration *in = integrations::find(d.target);
            [pills addObject:sourcePill(ADIFString(in ? in->name : d.target), @"icloud.and.arrow.up", ident([@"pill." stringByAppendingString:ADIFString(d.target)]))];
        }
        ADIFSourceCard *card = [[ADIFSourceCard alloc] initWithKey:key title:ADIFString(syncengine::pipelineName(p))
                                                          subtitle:logPath.length ? logPath.lastPathComponent : T(@"No log chosen yet")
                                                            symbol:@"arrow.triangle.2.circlepath" toggle:toggle pills:pills
                                                             about:ADIFString(syncengine::summary(p)) details:nil body:body owner:self];
        _syncCardsByKey[key] = card;
        [_syncCards addArrangedSubview:card];
        [card.widthAnchor constraintEqualToAnchor:_syncCards.widthAnchor].active = YES;
        for (ADIFSourceCard *sub in subs)
            if ([open containsObject:sub.key]) [sub setExpanded:YES];
        if ([open containsObject:key]) [card setExpanded:YES];
    }
}

// Start/Stop, each card's state, and each online logbook's sub-card and line.
- (void)fillSyncStatus {
    if (!_syncView) return;
    bool running = monitor::running();
    _syncStart.title = running ? T(@"Stop Sync") : T(@"Start Sync");
    _syncAuto.state = adifhost::setting("monitorAutoStart") == "1" ? NSControlStateValueOn : NSControlStateValueOff;
    _syncState.stringValue = running ? T(@"Running: listening to your applications. Stop ends the session: what waits for \"At the end of a session\" is sent.")
                                     : T(@"Stopped: not listening. QSOs already taken in are still sent as their timing says.");
    std::vector<syncengine::Status> status = syncengine::status();
    for (const adif::sync::Pipeline &p : syncengine::pipelines()) {
        NSString *key = [@"sync." stringByAppendingString:ADIFString(p.id)];
        ADIFSourceCard *card = _syncCardsByKey[key];
        if (!card) continue;
        bool hasLog = std::any_of(p.destinations.begin(), p.destinations.end(), [](const adif::sync::Destination &d) { return d.kind == "log" && !d.target.empty(); });
        long long waiting = 0;
        bool stopped = false;
        std::string firstStop;
        NSString *prefix = [@"settings.sync." stringByAppendingString:ADIFString(p.id)];
        for (const syncengine::Status &st : status) {
            if (st.pipeline != p.id) continue;
            waiting += st.state == syncengine::State::Off ? 0 : st.waiting;
            if (st.state == syncengine::State::Stopped && !stopped) stopped = true, firstStop = st.line;
            if (NSTextField *line = (NSTextField *)viewWithIdentifier(card, [prefix stringByAppendingFormat:@".status.%s", st.account.c_str()])) {
                line.stringValue = ADIFString(st.line);
                line.textColor = st.state == syncengine::State::Stopped ? NSColor.systemOrangeColor : theme::faint();
            }
            if (ADIFCapabilityPill *pill = (ADIFCapabilityPill *)viewWithIdentifier(card, [prefix stringByAppendingFormat:@".pill.%s", st.account.c_str()])) {
                pill.state = st.state == syncengine::State::Off ? ADIFCapabilityOff : st.state == syncengine::State::Stopped ? ADIFCapabilityNeeds
                             : st.sent > 0 ? ADIFCapabilityActive : ADIFCapabilityReady;
                pill.toolTip = ADIFString(st.line);
            }
            if (ADIFSourceCard *sub = _syncCardsByKey[[key stringByAppendingFormat:@".to.%s", st.account.c_str()]]) {
                sub.statePill.hidden = NO;
                sub.statePill.stringValue = st.state == syncengine::State::Off ? T(@"Off") : st.state == syncengine::State::Stopped ? T(@"Needs attention")
                                            : st.state == syncengine::State::Sending ? T(@"Sending") : st.waiting ? TP(@"{n} waiting", @"{n} waiting", st.waiting)
                                            : st.sent ? TP(@"{n} sent", @"{n} sent", st.sent) : T(@"Ready");
                sub.statePill.positive = st.state != syncengine::State::Off && st.state != syncengine::State::Stopped && st.sent > 0;
                sub.statePill.failed = st.state == syncengine::State::Stopped;
                sub.statePill.toolTip = ADIFString(st.line);
            }
        }
        NSString *pill = !p.on ? T(@"Off") : !hasLog ? T(@"No log") : stopped ? T(@"Needs attention") : !running ? T(@"Ready")
                         : waiting ? TP(@"{n} waiting", @"{n} waiting", waiting) : T(@"Running");
        card.statePill.stringValue = pill;
        card.statePill.positive = p.on && hasLog && !stopped && running;
        card.statePill.failed = p.on && (!hasLog || stopped);
        card.statePill.toolTip = !hasLog ? T(@"Choose the log its QSOs go into: it keeps the record of what was sent.")
                                 : stopped ? ADIFString(firstStop) : !running ? T(@"Sync is stopped: Start Sync to take QSOs.") : nil;
        if (ADIFSourceCard *logCard = _syncCardsByKey[[key stringByAppendingString:@".to.log"]]) {
            logCard.statePill.hidden = NO;
            logCard.statePill.stringValue = hasLog ? T(@"Always") : T(@"Choose");
            logCard.statePill.failed = !hasLog;
            logCard.statePill.positive = NO;
        }
    }
    [self summarize];
}

- (void)syncStartStop:(id)sender {
    if (monitor::running()) monitor::stop();
    else monitor::start();
    [self fillSyncStatus];
}

- (void)syncAutoChanged:(NSButton *)sender {
    adifhost::setSetting("monitorAutoStart", sender.state == NSControlStateValueOn ? "1" : "0");
}

- (void)syncShowActivity:(id)sender {
    monitor::cmdMonitor();
}

// Add: a Logs pipeline from every application that logs QSOs, with station fields and country data, into Sync Activity's
// log when it has one. No online logbook is on: nothing is sent until you choose one.
- (void)syncAdd:(id)sender {
    std::vector<adif::sync::Pipeline> list = syncengine::pipelines();
    adif::sync::Pipeline p;
    p.id = adif::sync::newId(list);
    p.name = list.empty() ? tr("Logs") : trf("Logs {n}", {{"n", std::to_string(list.size() + 1)}});
    for (const adif::apps::Instance &i : applications::instances())
        if (const adif::apps::App *a = adif::apps::find(i.app); a && (a->gives & adif::apps::kQsos)) p.sources.push_back(i.id);
    p.steps = {"station", "country"};
    std::string log = adifhost::setting("monitorTarget");
    if (!log.empty()) {
        adif::sync::Destination d;
        d.kind = "log", d.target = log;
        p.destinations.push_back(d);
    }
    list.push_back(p);
    syncengine::setPipelines(list);
    [self rebuildSyncCards];
    [_syncCardsByKey[[@"sync." stringByAppendingString:ADIFString(p.id)]] setExpanded:YES];
    [self fillSyncStatus];
}

- (void)syncToggled:(NSSwitch *)sender {
    BOOL on = sender.state == NSControlStateValueOn;
    [self syncChange:syncIdOf(sender) with:^(adif::sync::Pipeline &p) { p.on = on; }];
}

- (void)syncRenamed:(NSTextField *)sender {
    std::string name = ADIFStd([sender.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]);
    std::string pid = syncIdOf(sender);
    for (const adif::sync::Pipeline &p : syncengine::pipelines())
        if (p.id == pid && p.name == name) return;
    [self syncChange:pid with:^(adif::sync::Pipeline &p) { p.name = name; }];
}

- (void)syncSourceToggled:(NSButton *)sender {
    std::string instance = idPart(sender, 4);
    BOOL on = sender.state == NSControlStateValueOn;
    [self syncChange:syncIdOf(sender) with:^(adif::sync::Pipeline &p) {
        auto it = std::find(p.sources.begin(), p.sources.end(), instance);
        if (on && it == p.sources.end()) p.sources.push_back(instance);
        if (!on && it != p.sources.end()) p.sources.erase(it);
    }];
}

// A local log file it takes QSOs from: not one an application writes (its QSOs come through the application already).
- (void)syncAddFile:(NSButton *)sender {
    NSString *chosen = nil;
    if (const char *test = getenv("ADIFLINT_TEST_SYNC_SOURCE")) chosen = @(test);
    else {
        NSOpenPanel *panel = [NSOpenPanel openPanel];
        panel.message = T(@"Choose a log: each QSO added to it from now on goes through this pipeline");
        panel.canChooseFiles = YES;
        panel.canChooseDirectories = NO;
        if ([panel runModal] != NSModalResponseOK || !panel.URL) return;
        chosen = panel.URL.path;
    }
    std::string file = ADIFStd(chosen), src = "file:" + file;
    for (const adif::apps::Instance &i : applications::instances())
        if (i.path == file) {
            _syncState.stringValue = TF(@"{file} is a file Sync Activity watches already (Applications): its QSOs come through that application.",
                                        @{@"file" : chosen.lastPathComponent});
            return;
        }
    [self syncChange:syncIdOf(sender) with:^(adif::sync::Pipeline &p) {
        if (std::find(p.sources.begin(), p.sources.end(), src) == p.sources.end()) p.sources.push_back(src);
    }];
}

- (void)syncRemoveFile:(NSButton *)sender {
    size_t n = (size_t)std::atoll(idPart(sender, 4).c_str());
    [self syncChange:syncIdOf(sender) with:^(adif::sync::Pipeline &p) {
        size_t k = 0;
        for (auto it = p.sources.begin(); it != p.sources.end(); ++it)
            if (adif::sync::isFileSource(*it) && k++ == n) {
                p.sources.erase(it);
                break;
            }
    }];
}

- (void)syncAddStep:(NSPopUpButton *)sender {
    NSString *kind = sender.selectedItem.representedObject;
    if (!kind) return;
    std::string k = ADIFStd(kind);
    std::string pid = syncIdOf(sender);
    size_t index = 0;
    [self syncChange:pid with:^(adif::sync::Pipeline &p) {
        p.steps.push_back(k == "add" ? "add:=" : k == "remove" ? "remove:" : k);
    }];
    for (const adif::sync::Pipeline &p : syncengine::pipelines())
        if (p.id == pid) index = p.steps.empty() ? 0 : p.steps.size() - 1;
    [_syncCardsByKey[[NSString stringWithFormat:@"sync.%s.step.%zu", pid.c_str(), index]] setExpanded:YES];
}

- (void)syncMoveStep:(NSButton *)sender {
    size_t i = (size_t)std::atoll(idPart(sender, 4).c_str());
    bool up = [sender.identifier hasSuffix:@".up"];
    [self syncChange:syncIdOf(sender) with:^(adif::sync::Pipeline &p) {
        if (up && i > 0 && i < p.steps.size()) std::swap(p.steps[i], p.steps[i - 1]);
        if (!up && i + 1 < p.steps.size()) std::swap(p.steps[i], p.steps[i + 1]);
    }];
}

- (void)syncRemoveStep:(NSButton *)sender {
    size_t i = (size_t)std::atoll(idPart(sender, 4).c_str());
    [self syncChange:syncIdOf(sender) with:^(adif::sync::Pipeline &p) {
        if (i < p.steps.size()) p.steps.erase(p.steps.begin() + (long)i);
    }];
}

// An Add or Remove step's field, value or Replace: kept once it reads as a field name ("" until then: still to type).
- (void)syncStepEdited:(NSControl *)sender {
    std::string pid = syncIdOf(sender);
    size_t i = (size_t)std::atoll(idPart(sender, 4).c_str());
    ADIFSourceCard *card = _syncCardsByKey[[NSString stringWithFormat:@"sync.%s.step.%zu", pid.c_str(), i]];
    NSString *prefix = [NSString stringWithFormat:@"settings.sync.%s.step.%zu", pid.c_str(), i];
    NSString *name = ((NSTextField *)viewWithIdentifier(card, [prefix stringByAppendingString:@".name"])).stringValue ?: @"";
    NSString *value = ((NSTextField *)viewWithIdentifier(card, [prefix stringByAppendingString:@".value"])).stringValue ?: @"";
    NSButton *replace = (NSButton *)viewWithIdentifier(card, [prefix stringByAppendingString:@".replace"]);
    std::string field = ADIFStd([name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet].uppercaseString), v = ADIFStd(value);
    bool set = replace.state == NSControlStateValueOn;
    std::string current;
    for (const adif::sync::Pipeline &p : syncengine::pipelines())
        if (p.id == pid && i < p.steps.size()) current = p.steps[i];
    adif::sync::Step st = adif::sync::parseStep(current);
    std::string text = st.kind == "remove" || current.rfind("remove:", 0) == 0 ? "remove:" + field : (set ? "set:" : "add:") + field + "=" + v;
    if (text == current) return;
    if (!field.empty() && adif::sync::parseStep(text).kind.empty()) {
        card.statusLine.stringValue = T(@"A field's name is letters, digits and underscores (MY_RIG, APP_N1MM_ID).");
        return;
    }
    [self syncChange:pid with:^(adif::sync::Pipeline &p) {
        if (i < p.steps.size()) p.steps[i] = text;
    }];
}

- (void)syncSetLog:(NSString *)path for:(NSView *)sender {
    std::string pid = syncIdOf(sender), file = ADIFStd(path);
    // A file an application writes to can't also be where its QSOs go: they would come straight back.
    for (const adif::apps::Instance &i : applications::instances())
        if (i.path == file) {
            _syncState.stringValue = TF(@"{file} is a file Sync Activity watches: QSOs added to it would come straight back. Choose another log.",
                                        @{@"file" : path.lastPathComponent});
            return;
        }
    [self syncChange:pid with:^(adif::sync::Pipeline &p) {
        auto log = std::find_if(p.destinations.begin(), p.destinations.end(), [](const adif::sync::Destination &d) { return d.kind == "log"; });
        if (log != p.destinations.end()) log->target = file;
        else {
            adif::sync::Destination d;
            d.kind = "log", d.target = file;
            p.destinations.insert(p.destinations.begin(), d);
        }
    }];
}

- (void)syncChooseLog:(NSButton *)sender {
    NSString *chosen = nil;
    if (const char *test = getenv("ADIFLINT_TEST_SYNC_LOG")) chosen = @(test);
    else {
        NSOpenPanel *panel = [NSOpenPanel openPanel];
        panel.message = T(@"Choose the log this pipeline's QSOs go into");
        panel.canChooseFiles = YES;
        panel.canChooseDirectories = NO;
        if ([panel runModal] != NSModalResponseOK || !panel.URL) return;
        chosen = panel.URL.path;
    }
    [self syncSetLog:chosen for:sender];
}

- (void)syncUseOpenLog:(NSButton *)sender {
    std::string open = adifhost::path();
    if (open.empty()) {
        _syncState.stringValue = T(@"Save this document as an .adi file first.");
        return;
    }
    [self syncSetLog:ADIFString(open) for:sender];
}

- (void)syncLogbookChosen:(NSPopUpButton *)sender {
    NSInteger book = sender.selectedTag;
    [self syncChange:syncIdOf(sender) with:^(adif::sync::Pipeline &p) {
        p.destinations.erase(std::remove_if(p.destinations.begin(), p.destinations.end(), [](const adif::sync::Destination &d) { return d.kind == "logbook"; }),
                             p.destinations.end());
        if (book > 0) {
            adif::sync::Destination d;
            d.kind = "logbook", d.target = std::to_string((long long)book);
            p.destinations.push_back(d);
        }
    }];
}

// An online logbook's destination, made when first needed (off, at its service's own timing), then changed.
- (void)syncAccount:(NSControl *)sender change:(void (^)(adif::sync::Destination &d))change {
    std::string acct = idPart(sender, 4);
    [self syncChange:syncIdOf(sender) with:^(adif::sync::Pipeline &p) {
        auto it = std::find_if(p.destinations.begin(), p.destinations.end(), [&](const adif::sync::Destination &d) { return d.kind == "account" && d.target == acct; });
        if (it == p.destinations.end()) {
            adif::sync::Destination d;
            d.kind = "account", d.target = acct, d.on = false;
            d.schedule.timing = adif::sync::limitsFor(acct).defaultTiming;
            p.destinations.push_back(d);
            it = p.destinations.end() - 1;
        }
        change(*it);
    }];
}

- (void)syncAccountToggled:(NSSwitch *)sender {
    BOOL on = sender.state == NSControlStateValueOn;
    [self syncAccount:sender change:^(adif::sync::Destination &d) { d.on = on; }];
}

- (void)syncTimingChosen:(NSPopUpButton *)sender {
    adif::sync::Timing t = (adif::sync::Timing)sender.selectedTag;
    [self syncAccount:sender change:^(adif::sync::Destination &d) { d.schedule.timing = t; }];
}

- (void)syncHoldChanged:(NSTextField *)sender {
    int minutes = std::max(0, sender.intValue);
    [self syncAccount:sender change:^(adif::sync::Destination &d) { d.schedule.holdMinutes = minutes; }];
}

- (void)syncSendNow:(NSButton *)sender {
    std::string pid = syncIdOf(sender);
    for (const syncengine::Status &st : syncengine::status())
        if (st.pipeline == pid && st.state == syncengine::State::Stopped) syncengine::retry(pid, st.account);
    syncengine::sendNow(pid, "");
    [self fillSyncStatus];
}

- (void)syncRemove:(NSButton *)sender {
    std::string pid = syncIdOf(sender);
    std::vector<adif::sync::Pipeline> list = syncengine::pipelines();
    auto it = std::find_if(list.begin(), list.end(), [&](const adif::sync::Pipeline &p) { return p.id == pid; });
    if (it == list.end()) return;
    long long waiting = 0;
    for (const syncengine::Status &st : syncengine::status())
        if (st.pipeline == pid) waiting += st.waiting;
    if (!getenv("ADIFLINT_TEST_CONFIRM")) {
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = TF(@"Remove the pipeline {name}?", @{@"name" : ADIFString(syncengine::pipelineName(*it))});
        alert.informativeText = waiting ? TP(@"{n} QSO waits to be sent: it won't be. The QSOs stay in the log.",
                                             @"{n} QSOs wait to be sent: they won't be. The QSOs stay in the log.", waiting)
                                        : T(@"The QSOs it took in stay in the log.");
        [alert addButtonWithTitle:T(@"Remove")];
        [alert addButtonWithTitle:T(@"Cancel")];
        alert.buttons[0].hasDestructiveAction = YES;
        if ([alert runModal] != NSAlertFirstButtonReturn) return;
    }
    list.erase(it);
    syncengine::setPipelines(list);
    [self rebuildSyncCards];
    [self fillSyncStatus];
}

// ── Applications: the programs ADIF Lint hears, a card each, added from the ones it knows ──

- (NSStackView *)applicationsSection {
    NSView *help = explained(
        @"Programs on this Mac that ADIF Lint listens to while Sync Activity runs: the QSOs they log go into the log it writes to, their "
        @"radio can be the one New QSO follows, and WSJT-X's decodes show on the Map. Add each program, then set it up as its card says.",
        @"Programs on the same port share it: WSJT-X and JTDX can both send to 2237, each message told apart by its sender. To let another "
        @"program (GridTracker, JTAlert) hear WSJT-X too, give WSJT-X a multicast group and the same group here. ADIF Lint listens only on "
        @"this Mac unless Accept from other computers is ticked, and it never sends anything to these programs; rigctld is only asked for "
        @"the radio's frequency, mode and PTT. A program switched off keeps its settings.");
    help.identifier = @"settings.applications.help";
    _appCards = [NSMutableDictionary dictionary];
    _appPills = [NSMutableDictionary dictionary];
    _appFields = [NSMutableDictionary dictionary];
    _appsCards = cardList(@"settings.applications.cards");
    _appsAdd = [NSButton buttonWithTitle:T(@"Add...") target:self action:@selector(showAddApplication:)];
    _appsAdd.identifier = @"settings.applications.add";
    // Plain checkboxes, side by side: a wrapping one needs a width a row doesn't give it (its height follows its width).
    _appsRemote = [NSButton checkboxWithTitle:T(@"Accept from other computers") target:self action:@selector(appsOptionChanged:)];
    _appsRemote.identifier = @"settings.applications.remote";
    _appsRemote.toolTip = T(@"Listen on every network address, not only this Mac's: for a program on another computer. Anyone on the network "
                            @"could then send QSOs to the log.");
    _appsFollow = [NSButton checkboxWithTitle:T(@"New QSO follows the radio") target:self action:@selector(appsOptionChanged:)];
    _appsFollow.identifier = @"settings.applications.follow";
    _appsFollow.toolTip = T(@"When the radio's frequency or mode changes, New QSO's FREQ, BAND, MODE and SUBMODE take the new ones. The radio is "
                            @"rigctld's when it is on, else N1MM Logger+'s or MacLoggerDX's with New QSO follows its radio ticked.");
    NSStackView *options = [NSStackView stackViewWithViews:@[ _appsRemote, _appsFollow ]];
    options.spacing = 18;
    if (!_appsObserver) {
        __weak ADIFSettingsPanel *weakSelf = self;
        _appsObserver = [[NSNotificationCenter defaultCenter] addObserverForName:ADIFApplicationsChangedNotification object:nil queue:nil
                                                                      usingBlock:^(NSNotification *) { [weakSelf fillAppsStatus]; }];
        _appsRadioObserver = [[NSNotificationCenter defaultCenter] addObserverForName:ADIFRadioChangedNotification object:nil queue:nil
                                                                           usingBlock:^(NSNotification *) { [weakSelf fillAppsStatus]; }];
    }
    _appsView = sectionGroup(N(@"Configured Applications"), @"macwindow.on.rectangle", @[ help, options, _appsCards ], @"settings.applications", NO,
                             _appsAdd);
    [self fillApps];
    return _appsView;
}

// The card's key for an instance, and back.
static NSString *appKey(const std::string &id) { return [@"app." stringByAppendingString:ADIFString(id)]; }

// Where an instance listens or what it reads, for its card's subtitle.
static NSString *appWhere(const adif::apps::Instance &i, const adif::apps::App &a) {
    using adif::apps::Protocol;
    if (a.protocol == Protocol::FileWatch)
        return i.path.empty() ? T(@"No file chosen") : ADIFString(i.path).lastPathComponent;
    if (a.protocol == Protocol::Rigctld) return TF(@"rigctld at {address}", @{@"address" : ADIFString(i.address.empty() ? "127.0.0.1:4532" : i.address)});
    int port = adif::apps::portOf(i, applications::testBase());
    NSString *where = i.multicast.empty() ? [NSString stringWithFormat:@"%d", port] : [NSString stringWithFormat:@"%s:%d", i.multicast.c_str(), port];
    return [NSString stringWithFormat:@"%s %@", adif::apps::protocolName(a.protocol), where];
}

- (void)fillApps {
    _appsRemote.state = adifhost::setting("monitorRemote") == "1" ? NSControlStateValueOn : NSControlStateValueOff;
    _appsFollow.state = radio::follow() ? NSControlStateValueOn : NSControlStateValueOff;
    [self rebuildAppCards];
    [self fillAppsStatus];
    [self summarize];
}

// The cards afresh, in the instances' order; a card that was open stays open.
- (void)rebuildAppCards {
    using adif::apps::Protocol;
    NSMutableSet<NSString *> *open = [NSMutableSet set];
    for (NSString *k in _appCards)
        if (_appCards[k].expanded) [open addObject:k];
    for (NSView *v in [_appsCards.arrangedSubviews copy]) [v removeFromSuperview];
    [_appCards removeAllObjects];
    [_appPills removeAllObjects];
    [_appFields removeAllObjects];
    const std::vector<adif::apps::Instance> &list = applications::instances();
    if (list.empty()) {
        NSTextField *none = wrapping(@"No applications yet: Add... lists the programs ADIF Lint can hear.", NSFont.smallSystemFontSize, theme::faint());
        none.identifier = @"settings.applications.none";
        [_appsCards addArrangedSubview:none];
        [none.widthAnchor constraintEqualToAnchor:_appsCards.widthAnchor].active = YES;
        return;
    }
    std::map<std::string, int> seen;
    for (const adif::apps::Instance &i : list) {
        const adif::apps::App *a = adif::apps::find(i.app);
        if (!a) continue;
        NSString *idStr = ADIFString(i.id), *key = appKey(i.id), *prefix = [@"settings.apps." stringByAppendingString:idStr];
        int nth = ++seen[i.app];
        NSString *title = nth > 1 ? [NSString stringWithFormat:@"%s (%d)", a->name, nth] : @(a->name);
        // Its pills: what it gives.
        NSMutableArray<ADIFCapabilityPill *> *pills = [NSMutableArray array];
        if (a->gives & adif::apps::kQsos) [pills addObject:sourcePill(N(@"QSOs"), @"tray.and.arrow.down", [prefix stringByAppendingString:@".qsos"])];
        if (a->gives & adif::apps::kRadio) [pills addObject:sourcePill(N(@"Radio"), @"slider.horizontal.3", [prefix stringByAppendingString:@".radio"])];
        if (a->gives & adif::apps::kDecodes) [pills addObject:sourcePill(N(@"Decodes"), @"waveform", [prefix stringByAppendingString:@".decodes"])];
        if (a->gives & adif::apps::kSpots) [pills addObject:sourcePill(N(@"Spots"), @"dot.radiowaves.left.and.right", [prefix stringByAppendingString:@".spots"])];
        _appPills[key] = pills;
        NSSwitch *toggle = [self toggleWithAction:@selector(appToggled:)];
        toggle.identifier = [prefix stringByAppendingString:@".switch"];
        toggle.state = i.on ? NSControlStateValueOn : NSControlStateValueOff;
        // Its fields.
        NSMutableArray<NSView *> *body = [NSMutableArray array];
        NSMutableDictionary<NSString *, NSControl *> *fields = [NSMutableDictionary dictionary];
        auto text = ^(NSString *name, NSString *value, NSString *placeholder, NSString *tip) {
            NSTextField *f = [NSTextField textFieldWithString:value];
            f.placeholderString = placeholder;
            f.toolTip = tip;
            f.identifier = [NSString stringWithFormat:@"%@.%@", prefix, name];
            fields[name] = f;
            return f;
        };
        if (a->protocol != Protocol::FileWatch && a->protocol != Protocol::Rigctld) {
            NSTextField *port = text(@"port", i.port > 0 ? [NSString stringWithFormat:@"%d", i.port] : @"", [NSString stringWithFormat:@"%d", a->port],
                                     T(@"The port it sends to; empty is its usual one"));
            [port.widthAnchor constraintEqualToConstant:80].active = YES;
            [body addObject:field(colon(T(@"Port")), port)];
        }
        if (a->protocol == Protocol::WsjtxUdp)
            [body addObject:field(colon(T(@"Multicast group")),
                                  text(@"multicast", ADIFString(i.multicast), T(@"none: this Mac only"),
                                       T(@"A multicast group (224.0.0.0 to 239.255.255.255) the program sends to, so that other programs hear it too; "
                                         @"the same group as in its UDP Server setting")))];
        if (a->protocol == Protocol::Rigctld)
            [body addObject:field(colon(T(@"Address")), text(@"address", ADIFString(i.address), @"127.0.0.1:4532",
                                                            T(@"rigctld's host and port (4532 unless started with -t)")))];
        if (a->protocol == Protocol::FileWatch) {
            NSTextField *path = wrapping(i.path.empty() ? @"" : ADIFString(i.path).stringByAbbreviatingWithTildeInPath, NSFont.smallSystemFontSize,
                                         NSColor.labelColor);
            path.identifier = [prefix stringByAppendingString:@".path"];
            NSButton *choose = [NSButton buttonWithTitle:T(@"Choose...") target:self action:@selector(appChooseFile:)];
            choose.identifier = [prefix stringByAppendingString:@".choose"];
            NSStackView *row = [NSStackView stackViewWithViews:@[ path, choose ]];
            row.spacing = 8;
            [body addObject:field(colon(T(@"File")), row)];
        }
        if (a->protocol == Protocol::N1mmUdp || a->protocol == Protocol::MacLoggerUdp) {
            NSButton *radio = [ADIFWrappingCheckbox boxWithTitle:@"New QSO follows its radio" target:nil action:nil];
            radio.identifier = [prefix stringByAppendingString:@".followRadio"];
            radio.state = i.radio ? NSControlStateValueOn : NSControlStateValueOff;
            radio.toolTip = T(@"Its radio reports set New QSO's frequency and mode (Hamlib rigctld comes first when it is on)");
            fields[@"radio"] = radio;
            [body addObject:radio];
        }
        NSStackView *buttons = [NSStackView stackViewWithViews:@[]];
        if (a->protocol != Protocol::FileWatch) {
            NSButton *save = [NSButton buttonWithTitle:T(@"Save") target:self action:@selector(appSave:)];
            save.identifier = [prefix stringByAppendingString:@".save"];
            [buttons addView:save inGravity:NSStackViewGravityLeading];
        }
        NSButton *remove = [NSButton buttonWithTitle:T(@"Remove") target:self action:@selector(appRemove:)];
        remove.identifier = [prefix stringByAppendingString:@".remove"];
        [buttons addView:remove inGravity:NSStackViewGravityTrailing];
        [body addObject:buttons];
        _appFields[idStr] = fields;
        ADIFSourceCard *card = [[ADIFSourceCard alloc] initWithKey:key title:title subtitle:appWhere(i, *a) symbol:@(a->symbol) toggle:toggle
                                                             pills:pills about:T(@(a->summary)) details:T(@(a->setup)) body:body owner:self];
        _appCards[key] = card;
        [_appsCards addArrangedSubview:card];
        [card.widthAnchor constraintEqualToAnchor:_appsCards.widthAnchor].active = YES;
        if ([open containsObject:key]) [card setExpanded:YES];
    }
}

// Each card's state pill and status line, and its pills: Hearing when a message came in the last minute; rigctld as
// the radio says.
- (void)fillAppsStatus {
    using adif::apps::Protocol;
    radio::Source radioFrom = radio::source();
    for (const adif::apps::Instance &i : applications::instances()) {
        ADIFSourceCard *card = _appCards[appKey(i.id)];
        const adif::apps::App *a = adif::apps::find(i.app);
        if (!card || !a) continue;
        NSString *pill = nil, *tip = nil;
        BOOL positive = NO, failed = NO;
        std::string line;
        if (a->protocol == Protocol::Rigctld) {
            int sev = radio::statusSeverity();
            bool asked = i.on && radioFrom == radio::kRigctld;
            pill = !i.on ? T(@"Off") : !asked ? T(@"Ready") : sev == 2 ? T(@"Not answering") : sev == 1 ? T(@"Connecting") : T(@"Connected");
            positive = asked && sev < 1, failed = asked && sev == 2;
            line = asked ? radio::status() : i.on ? tr("Not asked: another radio is chosen.") : tr("Switched off.");
        } else {
            applications::Status st = applications::status(i.id);
            switch (st.state) {
                case applications::kOff: pill = T(@"Off"); break;
                case applications::kStopped: pill = T(@"Ready"), tip = T(@"Sync Activity is stopped: press Start there to listen."); break;
                case applications::kListening: pill = T(@"Listening"); break;
                case applications::kHearing: pill = T(@"Hearing"), positive = YES; break;
                case applications::kProblem: pill = T(@"Needs attention"), failed = YES; break;
            }
            if (!i.on) pill = T(@"Off"), positive = failed = NO;
            line = st.line;
            if (st.lastHeard > 0) {
                long ago = (long)(CFAbsoluteTimeGetCurrent() - st.lastHeard);
                line += (line.empty() ? "" : " ") + (ago < 60 ? trf("Last heard {n} s ago.", {{"n", std::to_string(std::max(0L, ago))}})
                                                              : trf("Last heard {n} min ago.", {{"n", std::to_string(ago / 60)}}));
            }
        }
        card.statePill.stringValue = pill;
        card.statePill.positive = positive;
        card.statePill.failed = failed;
        card.statePill.toolTip = !i.on ? T(@"Switched off: switch it on to use it.") : tip;
        card.statusLine.stringValue = ADIFString(line);
        // Its pills: off with it; the radio's says Used for the radio when it is New QSO's.
        bool isRadio = i.on && ((a->protocol == Protocol::Rigctld && radioFrom == radio::kRigctld) ||
                                (i.app == "n1mm" && i.radio && radioFrom == radio::kN1mm) || (i.app == "maclogger" && i.radio && radioFrom == radio::kMacLogger));
        for (ADIFCapabilityPill *p in _appPills[appKey(i.id)]) {
            BOOL radioPill = [p.identifier hasSuffix:@".radio"];
            p.title = radioPill && isRadio ? T(@"Used for the radio") : radioPill ? T(@"Radio") : p.title;
            // A radio not chosen is simply not in use (grey), not something missing: following a program's radio is optional.
            p.state = !i.on ? ADIFCapabilityOff : radioPill && isRadio ? ADIFCapabilityActive : radioPill && !i.radio && a->protocol != Protocol::Rigctld
                                                                                                 ? ADIFCapabilityOff
                                                                                                 : ADIFCapabilityReady;
            p.toolTip = !i.on ? T(@"Off: switch it on to use it.")
                        : radioPill && isRadio ? T(@"New QSO follows this radio (when New QSO follows the radio is ticked above).")
                        : radioPill && a->protocol != Protocol::Rigctld && !i.radio ? T(@"Tick New QSO follows its radio in its card to use it.")
                                                                                   : nil;
        }
    }
}

// The instance a card's control belongs to ("settings.apps.a1.save" -> "a1").
static std::string appIdOf(NSView *v) {
    NSArray<NSString *> *parts = [v.identifier componentsSeparatedByString:@"."];
    return parts.count >= 4 ? ADIFStd(parts[2]) : std::string();
}

- (void)appToggled:(NSSwitch *)sender {
    std::vector<adif::apps::Instance> list = applications::instances();
    for (adif::apps::Instance &i : list)
        if (i.id == appIdOf(sender)) i.on = sender.state == NSControlStateValueOn;
    applications::setInstances(list);
    [self fillAppsStatus];
    [self summarize];
}

// Save in a card: its port, multicast group, address and radio choice, checked first.
- (void)appSave:(NSButton *)sender {
    std::string id = appIdOf(sender);
    NSDictionary<NSString *, NSControl *> *f = _appFields[ADIFString(id)];
    ADIFSourceCard *card = _appCards[appKey(id)];
    std::vector<adif::apps::Instance> list = applications::instances();
    for (adif::apps::Instance &i : list) {
        if (i.id != id) continue;
        adif::apps::Instance next = i;
        auto value = ^(NSString *name) {
            return ADIFStd([f[name].stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] ?: @"");
        };
        if (f[@"port"]) {
            std::string p = value(@"port");
            int n = p.empty() ? 0 : std::atoi(p.c_str());
            if (!p.empty() && (n <= 0 || n > 65535 || p.find_first_not_of("0123456789") != std::string::npos)) {
                card.statusLine.stringValue = T(@"A port is a number from 1 to 65535; empty is the program's usual one.");
                return;
            }
            next.port = n;
        }
        if (f[@"multicast"]) next.multicast = value(@"multicast");
        if (f[@"address"]) next.address = value(@"address");
        if (f[@"radio"]) next.radio = ((NSButton *)f[@"radio"]).state == NSControlStateValueOn;
        std::string problem = adif::apps::problem(next);
        if (!problem.empty()) {
            card.statusLine.stringValue = ADIFString(problem);
            return;
        }
        if (next.radio)  // one program's radio at a time
            for (adif::apps::Instance &o : list)
                if (o.id != id) o.radio = false;
        i = next;
    }
    applications::setInstances(list);
    [self fillApps];
}

- (void)appRemove:(NSButton *)sender {
    std::string id = appIdOf(sender);
    std::vector<adif::apps::Instance> list = applications::instances();
    list.erase(std::remove_if(list.begin(), list.end(), [&](const adif::apps::Instance &i) { return i.id == id; }), list.end());
    applications::setInstances(list);
    [self fillApps];
}

// A file to watch, chosen (the tests name it in ADIFLINT_TEST_WATCH).
static std::string chooseWatchedFile() {
    if (const char *test = getenv("ADIFLINT_TEST_WATCH")) return test;
    NSOpenPanel *p = [NSOpenPanel openPanel];
    p.message = T(@"Choose a log file another program adds QSOs to");
    p.canChooseFiles = YES;
    p.canChooseDirectories = NO;
    p.allowsMultipleSelection = NO;
    if ([p runModal] != NSModalResponseOK || !p.URL) return "";
    return ADIFStd(p.URL.path);
}

- (void)appChooseFile:(NSButton *)sender {
    std::string id = appIdOf(sender), path = chooseWatchedFile();
    if (path.empty()) return;
    if (path == adifhost::setting("monitorTarget")) {
        _appCards[appKey(id)].statusLine.stringValue = T(@"That is the log Sync Activity writes QSOs into; it can't also be watched. Choose another file.");
        return;
    }
    std::vector<adif::apps::Instance> list = applications::instances();
    for (adif::apps::Instance &i : list)
        if (i.id == id) i.path = path;
    applications::setInstances(list);
    [self fillApps];
}

- (void)appsOptionChanged:(id)sender {
    if (sender == _appsRemote) {
        adifhost::setSetting("monitorRemote", _appsRemote.state == NSControlStateValueOn ? "1" : "0");
        monitor::applicationsChanged();
    }
    if (sender == _appsFollow) radio::setFollow(_appsFollow.state == NSControlStateValueOn);
}

// Dragged into a new order: the applications take it.
- (void)appCardsReordered {
    std::vector<adif::apps::Instance> list = applications::instances(), ordered;
    for (NSView *v in _appsCards.arrangedSubviews) {
        if (![v isKindOfClass:ADIFSourceCard.class]) continue;
        std::string id = ADIFStd([((ADIFSourceCard *)v).key substringFromIndex:4]);
        for (const adif::apps::Instance &i : list)
            if (i.id == id) ordered.push_back(i);
    }
    if (ordered.size() == list.size()) applications::setInstances(ordered);
}

// ── Add Application: the programs ADIF Lint can hear, by kind ──

- (void)showAddApplication:(id)sender {
    if (_appsAddSheet) {
        [_appsAddSheet makeKeyAndOrderFront:nil];
        return;
    }
    NSWindow *sheet = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 580, 600)
                                                  styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
    sheet.title = T(@"Add Application");
    sheet.identifier = @"settings.applications.add.window";
    sheet.releasedWhenClosed = NO;
    _appsAddSheet = sheet;
    NSTextField *title = [NSTextField labelWithString:T(@"Add Application")];
    title.font = [NSFont systemFontOfSize:17 weight:NSFontWeightSemibold];
    NSTextField *intro = wrapping(@"Choose a program ADIF Lint should listen to. Its card then says how to set the program up to send here.",
                                  NSFont.smallSystemFontSize, theme::faint());
    NSStackView *choices = [[NSStackView alloc] initWithFrame:NSZeroRect];
    choices.orientation = NSUserInterfaceLayoutOrientationVertical;
    choices.alignment = NSLayoutAttributeLeading;
    choices.spacing = 8;
    choices.identifier = @"settings.applications.add.list";
    __weak ADIFSettingsPanel *weakSelf = self;
    std::string group;
    for (const adif::apps::App &a : adif::apps::catalog()) {
        if (group != a.group) {
            group = a.group;
            NSTextField *heading = [NSTextField labelWithString:T(@(adif::apps::groupTitle(group)))];
            heading.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize weight:NSFontWeightSemibold];
            heading.textColor = theme::faint();
            [choices addArrangedSubview:heading];
        }
        ADIFChoiceCard *card = [[ADIFChoiceCard alloc] initWithFrame:NSZeroRect];
        card.translatesAutoresizingMaskIntoConstraints = NO;
        card.identifier = [@"apps.add." stringByAppendingString:@(a.id)];
        card.accessibilityLabel = @(a.name);
        std::string appId = a.id;
        card.onPress = ^{ [weakSelf addApplication:appId]; };
        NSImageView *icon = [NSImageView imageViewWithImage:settingsGlyph(@(a.symbol), NSColor.labelColor, 20)];
        [icon.widthAnchor constraintEqualToConstant:28].active = YES;
        NSTextField *t = [NSTextField labelWithString:@(a.name)];
        t.font = [NSFont systemFontOfSize:NSFont.systemFontSize weight:NSFontWeightSemibold];
        NSString *how = a.port > 0 ? [NSString stringWithFormat:@"%@ (%s %d)", T(@(a.summary)), adif::apps::protocolName(a.protocol), a.port] : T(@(a.summary));
        NSTextField *l = wrapping(how, NSFont.smallSystemFontSize, theme::faint());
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
            [row.topAnchor constraintEqualToAnchor:card.topAnchor constant:10], [row.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-10],
            [row.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
            [row.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14]
        ]];
        [choices addArrangedSubview:card];
        [card.widthAnchor constraintEqualToAnchor:choices.widthAnchor].active = YES;
    }
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    scroll.hasVerticalScroller = YES;
    scroll.autohidesScrollers = YES;
    scroll.drawsBackground = NO;
    ADIFSettingsDocument *document = [[ADIFSettingsDocument alloc] initWithFrame:NSZeroRect];
    document.translatesAutoresizingMaskIntoConstraints = NO;
    choices.translatesAutoresizingMaskIntoConstraints = NO;
    [document addSubview:choices];
    scroll.documentView = document;
    NSClipView *clip = scroll.contentView;
    [NSLayoutConstraint activateConstraints:@[
        [document.leadingAnchor constraintEqualToAnchor:clip.leadingAnchor], [document.topAnchor constraintEqualToAnchor:clip.topAnchor],
        [document.widthAnchor constraintEqualToAnchor:clip.widthAnchor],
        [choices.topAnchor constraintEqualToAnchor:document.topAnchor constant:4],
        [choices.leadingAnchor constraintEqualToAnchor:document.leadingAnchor constant:4],
        [choices.trailingAnchor constraintEqualToAnchor:document.trailingAnchor constant:-4],
        [document.bottomAnchor constraintEqualToAnchor:choices.bottomAnchor constant:4],
    ]];
    NSButton *cancel = [NSButton buttonWithTitle:T(@"Cancel") target:self action:@selector(closeAddApplication:)];
    cancel.keyEquivalent = @"\e";
    cancel.identifier = @"settings.applications.add.cancel";
    NSView *content = sheet.contentView;
    for (NSView *v in @[ title, intro, scroll, cancel ]) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [content addSubview:v];
    }
    [NSLayoutConstraint activateConstraints:@[
        [title.topAnchor constraintEqualToAnchor:content.topAnchor constant:20], [title.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:22],
        [intro.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:4], [intro.leadingAnchor constraintEqualToAnchor:title.leadingAnchor],
        [intro.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-22],
        [scroll.topAnchor constraintEqualToAnchor:intro.bottomAnchor constant:12], [scroll.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:16],
        [scroll.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-16],
        [cancel.topAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:12], [cancel.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-20],
        [cancel.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-16],
    ]];
    theme::host(sheet);
    NSWindow *parent = self.view.window;
    if (parent) [parent beginSheet:sheet completionHandler:nil];
    else {
        [sheet center];
        [sheet makeKeyAndOrderFront:nil];
    }
}

- (void)closeAddApplication:(id)sender {
    NSWindow *sheet = _appsAddSheet;
    _appsAddSheet = nil;
    if (!sheet) return;
    if (sheet.sheetParent) [sheet.sheetParent endSheet:sheet];
    [sheet orderOut:nil];
}

// A program chosen in the sheet: added at the end with its defaults (a file chosen first), its card opened.
- (void)addApplication:(const std::string &)appId {
    const adif::apps::App *a = adif::apps::find(appId);
    if (!a) return;
    std::vector<adif::apps::Instance> list = applications::instances();
    adif::apps::Instance i = adif::apps::make(*a, list);
    if (appId == "wsjtx-log") i.path = applications::wsjtxLogPath();
    if (appId == "adif-file") {
        i.path = chooseWatchedFile();
        if (i.path.empty()) return;
    }
    // A second rigctld or radio-giving program doesn't take the radio from the first.
    list.push_back(i);
    applications::setInstances(list);
    [self closeAddApplication:nil];
    [self fillApps];
    ADIFSourceCard *card = _appCards[appKey(i.id)];
    [card setExpanded:YES];
    [card scrollRectToVisible:card.bounds];
}

// ── Add a spot source: a sheet of the sources that can be added; a node's form in it ──

- (void)showAddSpotSource:(id)sender {
    if (_spotsAddSheet) {
        [_spotsAddSheet makeKeyAndOrderFront:nil];
        return;
    }
    NSWindow *sheet = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 560, 520)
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
           T(@"A DX cluster node by telnet, logged in with your callsign: the spots its users and the linked nodes post, skimmer (RBN) spots "
             @"if you turn them on there, and the spots you post. Add as many as you like."),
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
                                      @"It logs in with your callsign; a node that asks for a password isn't used. For skimmer (RBN) spots, "
                                      @"choose a node that relays them and turn them on with its command (Insert Command).",
                                      NSFont.smallSystemFontSize, theme::faint());
    _spotsAddPost = [ADIFWrappingCheckbox boxWithTitle:@"New QSO may post my spots to this node" target:nil action:nil];
    _spotsAddPost.identifier = @"settings.spots.add.post";
    _spotsAddPost.state = NSControlStateValueOn;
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
    NSStackView *form = [NSStackView stackViewWithViews:@[ formTitle, formIntro, _spotsAddForm.view, _spotsAddPost, _spotsAddProblem, formButtons ]];
    form.orientation = NSUserInterfaceLayoutOrientationVertical;
    form.alignment = NSLayoutAttributeLeading;
    form.spacing = 10;
    form.detachesHiddenViews = YES;
    form.identifier = @"settings.spots.add.form";
    for (NSView *v in @[ formIntro, _spotsAddForm.view, _spotsAddPost, _spotsAddProblem, formButtons ])
        [v.widthAnchor constraintEqualToAnchor:form.widthAnchor].active = YES;
    form.hidden = YES;
    _spotsAddChooser = chooser;
    _spotsAddFormView = form;
    // A node from the list that takes spots only with a password or a registration: its box goes off.
    _spotsAddForm.onNodeChosen = ^(bool takesSpots) { [weakSelf addPostBox].state = takesSpots ? NSControlStateValueOn : NSControlStateValueOff; };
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

- (NSButton *)addPostBox {
    return _spotsAddPost;
}

- (void)showAddNodeForm {
    spotfeeds::ClusterNode blank;
    [_spotsAddForm load:blank];
    _spotsAddPost.state = NSControlStateValueOn;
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
    n.post = _spotsAddPost.state == NSControlStateValueOn;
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
    {
        const std::vector<adif::apps::Instance> &apps = applications::instances();
        size_t appsOn = (size_t)std::count_if(apps.begin(), apps.end(), [](const adif::apps::Instance &i) { return i.on; });
        say(@"settings.applications", apps.empty() ? T(@"none added") : TP(@"{n} application", @"{n} applications", (long long)apps.size()));
        NSUInteger books = _dbBookCards.count;
        say(@"settings.database", books ? TP(@"{n} logbook", @"{n} logbooks", (long long)books) : T(@"none yet"));
        std::vector<adif::sync::Pipeline> pipes = syncengine::pipelines();
        size_t pipesOn = (size_t)std::count_if(pipes.begin(), pipes.end(), [](const adif::sync::Pipeline &p) { return p.on; });
        say(@"settings.sync", pipes.empty() ? T(@"none yet") : TP(@"{n} pipeline", @"{n} pipelines", (long long)pipes.size()));
        [self markGroup:@"settings.sync" positive:pipesOn > 0 && monitor::running()];
        [self markGroup:@"settings.applications" positive:appsOn > 0];
    }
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
    if (source == -5) {  // applications
        [self openGroup:@"settings.applications"];
        [self focusSetting:_appsView];
        return;
    }
    if (source == -6) {  // Sync
        [self openGroup:@"settings.sync"];
        [self rebuildSyncCards];
        [self fillSyncStatus];
        [self focusSetting:_syncView];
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
@property(nonatomic, copy) void (^onMove)(NSInteger steps);  // another kind of card's move (a spot source's)
@end
@implementation ADIFAccountGrip
- (NSView *)hitTest:(NSPoint)point {
    return nil;
}
- (void)moveBy:(NSInteger)steps {
    if (self.onMove) self.onMove(steps);
    else [self.card.owner accountCard:self.card movedBy:steps];
}
- (void)moveUp:(id)sender {
    [self moveBy:-1];
}
- (void)moveDown:(id)sender {
    [self moveBy:1];
}
- (void)moveToTop:(id)sender {
    [self moveBy:-1000];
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
    _toggle.controlSize = NSControlSizeMini;  // a card's switch: small, in proportion to its heading, as every card's is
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

// ── A spot source's card ──

@implementation ADIFSourceCard {
    ADIFAccountHeader *_header;
    ADIFAccountGrip *_grip;
    NSButton *_chevron;
    NSStackView *_root, *_body;
    BOOL _expanded;
}

- (instancetype)initWithKey:(NSString *)key
                      title:(NSString *)title
                   subtitle:(NSString *)subtitle
                     symbol:(NSString *)symbol
                     toggle:(NSSwitch *)toggle
                      pills:(NSArray<ADIFCapabilityPill *> *)pills
                      about:(NSString *)about
                    details:(NSString *)details
                       body:(NSArray<NSView *> *)bodyViews
                      owner:(ADIFSettingsPanel *)owner {
    self = [super initWithFrame:NSZeroRect];
    if (!self) return nil;
    _key = [key copy];
    _toggle = toggle;
    self.translatesAutoresizingMaskIntoConstraints = NO;
    // Its views' identifiers: an application's under settings.apps (its page), a spot source's under settings.spots.
    NSString *base = [key hasPrefix:@"app."] ? @"settings.apps." : [key hasPrefix:@"db."] ? @"settings.db." : [key hasPrefix:@"sync."] ? @"settings.sync."
                                                                                                                                  : @"settings.spots.";
    self.identifier = [base stringByAppendingFormat:@"card.%@", key];
    __weak ADIFSourceCard *card = self;
    __weak ADIFSettingsPanel *panel = owner;

    _grip = [[ADIFAccountGrip alloc] initWithFrame:NSZeroRect];
    _grip.onMove = ^(NSInteger steps) { [panel moveCard:card by:steps]; };
    _grip.image = [NSImage imageWithSystemSymbolName:@"line.3.horizontal" accessibilityDescription:nil] ?: [NSImage new];
    _grip.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:13 weight:NSFontWeightRegular];
    _grip.contentTintColor = theme::faint();
    _grip.toolTip = T(@"Drag to set the order");
    _grip.accessibilityLabel = T(@"Drag to set the order");
    [_grip.widthAnchor constraintEqualToConstant:12].active = YES;
    NSImageView *icon = [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil] ?: [NSImage new]];
    icon.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:16 weight:NSFontWeightRegular];
    icon.contentTintColor = theme::faint();
    [icon.widthAnchor constraintEqualToConstant:22].active = YES;
    NSTextField *titleLabel = [NSTextField labelWithString:title];
    titleLabel.font = [NSFont systemFontOfSize:NSFont.systemFontSize weight:NSFontWeightSemibold];
    titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    titleLabel.identifier = @"source.title";
    NSTextField *subtitleLabel = [NSTextField labelWithString:subtitle ?: @""];
    subtitleLabel.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
    subtitleLabel.textColor = theme::faint();
    subtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    subtitleLabel.hidden = subtitle.length == 0;
    NSStackView *titles = [NSStackView stackViewWithViews:@[ titleLabel, subtitleLabel ]];
    titles.orientation = NSUserInterfaceLayoutOrientationVertical;
    titles.alignment = NSLayoutAttributeLeading;
    titles.spacing = 1;
    titles.detachesHiddenViews = YES;
    [titles setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    _statePill = [ADIFStatusPill pill];
    _statePill.identifier = [base stringByAppendingFormat:@"state.%@", key];
    toggle.controlSize = NSControlSizeMini;  // in proportion to the heading, as an account card's switch is
    toggle.accessibilityLabel = title;
    _chevron = chevronButton(self, @selector(toggleExpanded:));
    _chevron.identifier = [base stringByAppendingFormat:@"chevron.%@", key];

    _header = [[ADIFAccountHeader alloc] initWithFrame:NSZeroRect];
    _header.translatesAutoresizingMaskIntoConstraints = NO;
    _header.grip = _grip;
    _header.onClick = ^{ [card toggleExpanded:nil]; };
    _header.menuMaker = ^NSMenu * { return [card moveMenu]; };
    _header.onDragBegin = ^(NSPoint windowPoint) {
        ADIFSourceCard *c = card;
        NSStackView *list = [panel listForCard:c];
        [panel beginDragOf:c at:[list convertPoint:windowPoint fromView:nil]];
    };
    _header.onDragMove = ^(NSEvent *event) {
        ADIFSourceCard *c = card;
        NSStackView *list = [panel listForCard:c];
        [panel dragOf:c to:[list convertPoint:event.locationInWindow fromView:nil] event:event];
    };
    _header.onDragEnd = ^{ [panel endDragOf:card]; };
    NSStackView *head = [[NSStackView alloc] initWithFrame:NSZeroRect];
    head.translatesAutoresizingMaskIntoConstraints = NO;
    head.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    head.alignment = NSLayoutAttributeCenterY;
    head.spacing = 8;
    head.detachesHiddenViews = YES;
    [head addView:_grip inGravity:NSStackViewGravityLeading];
    [head addView:icon inGravity:NSStackViewGravityLeading];
    [head addView:titles inGravity:NSStackViewGravityLeading];
    [head addView:_statePill inGravity:NSStackViewGravityTrailing];
    if (toggle) [head addView:toggle inGravity:NSStackViewGravityTrailing];
    [head addView:_chevron inGravity:NSStackViewGravityTrailing];
    _grip.hidden = [key hasPrefix:@"db."] || [key hasPrefix:@"sync."];  // the database's and Sync's cards keep their own order
    ADIFWrapRow *pillRow = [ADIFWrapRow rowWithViews:pills ?: @[]];
    pillRow.spacing = 5;
    pillRow.translatesAutoresizingMaskIntoConstraints = NO;
    pillRow.identifier = [base stringByAppendingFormat:@"capabilities.%@", key];
    [_header addSubview:head];
    [_header addSubview:pillRow];
    [NSLayoutConstraint activateConstraints:@[
        [head.topAnchor constraintEqualToAnchor:_header.topAnchor], [head.leadingAnchor constraintEqualToAnchor:_header.leadingAnchor],
        [head.trailingAnchor constraintEqualToAnchor:_header.trailingAnchor],
        [pillRow.topAnchor constraintEqualToAnchor:head.bottomAnchor constant:6],
        [pillRow.leadingAnchor constraintEqualToAnchor:titles.leadingAnchor],
        [pillRow.trailingAnchor constraintEqualToAnchor:_header.trailingAnchor],
        [pillRow.bottomAnchor constraintEqualToAnchor:_header.bottomAnchor],
    ]];

    // Opened: what it is and what it does, in plain words (the i for more), its settings, and what it is doing now.
    NSTextField *aboutLabel = [NSTextField wrappingLabelWithString:about ?: @""];
    aboutLabel.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
    aboutLabel.textColor = theme::faint();
    [aboutLabel setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSView *aboutView = details.length ? explainedLabel(aboutLabel, details) : aboutLabel;
    _statusLine = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _statusLine.identifier = [base stringByAppendingFormat:@"status.%@", key];
    _body = [[NSStackView alloc] initWithFrame:NSZeroRect];
    _body.translatesAutoresizingMaskIntoConstraints = NO;
    _body.orientation = NSUserInterfaceLayoutOrientationVertical;
    _body.alignment = NSLayoutAttributeLeading;
    _body.spacing = 10;
    _body.detachesHiddenViews = YES;
    _body.identifier = [base stringByAppendingFormat:@"body.%@", key];
    NSMutableArray<NSView *> *parts = [NSMutableArray arrayWithObject:aboutView];
    [parts addObjectsFromArray:bodyViews ?: @[]];
    [parts addObject:_statusLine];
    for (NSView *part in parts) {
        // A push button keeps its own size; the rest fill the card.
        bool push = [part isKindOfClass:NSButton.class] && ![part isKindOfClass:ADIFWrappingCheckbox.class] && ![part isKindOfClass:NSPopUpButton.class];
        NSView *v = push ? [ADIFWrapRow rowWithViews:@[ part ]] : part;
        [_body addArrangedSubview:v];
        [v.widthAnchor constraintEqualToAnchor:_body.widthAnchor].active = YES;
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
    [self setExpanded:NO];
    return self;
}

- (BOOL)expanded {
    return _expanded;
}

- (void)setExpanded:(BOOL)expanded {
    _expanded = expanded;
    _body.hidden = !expanded;
    setChevron(_chevron, expanded);
}

- (void)toggleExpanded:(id)sender {
    [self setExpanded:!_expanded];
}

- (NSMenu *)moveMenu {
    NSMenu *menu = [[NSMenu alloc] init];
    [[menu addItemWithTitle:T(@"Move Up") action:@selector(moveUp:) keyEquivalent:@""] setTarget:_grip];
    [[menu addItemWithTitle:T(@"Move Down") action:@selector(moveDown:) keyEquivalent:@""] setTarget:_grip];
    [[menu addItemWithTitle:T(@"Move to Top") action:@selector(moveToTop:) keyEquivalent:@""] setTarget:_grip];
    return menu;
}

// While dragged, its place in the list: a gap with a dashed edge, as an account card's (see there).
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
    ADIFStatusPill *_newQsoPill, *_lotwPill, *_defaultPill;
    NSStackView *_body;
    NSView *_factsHeading;
    NSTextField *_name;
    NSMutableArray<NSTextField *> *_fieldBoxes, *_factBoxes;
    NSComboBox *_tqslLocation;
    NSMutableArray<NSPopUpButton *> *_linkPopups;
    std::vector<std::string> _linkIntegrations;
    NSButton *_save, *_revert, *_use, *_makeDefault, *_duplicate, *_remove;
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
    _newQsoPill.stringValue = T(@"Active");
    _newQsoPill.positive = YES;
    _newQsoPill.toolTip = T(@"In use now: New QSO writes this profile's fields into each QSO, and Sync's Station fields step uses it.");
    _newQsoPill.identifier = @"profile.newqso";
    _defaultPill = [ADIFStatusPill pill];
    _defaultPill.stringValue = T(@"Default");
    _defaultPill.toolTip = T(@"The default profile: the one in use each time Nextpad++ starts.");
    _defaultPill.identifier = @"profile.default";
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
    [head addView:_defaultPill inGravity:NSStackViewGravityTrailing];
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
    _use = [NSButton buttonWithTitle:T(@"Activate") target:self action:@selector(useTapped:)];
    _use.identifier = @"profile.activate";
    _use.toolTip = T(@"Use this profile now: New QSO and Sync write its station fields");
    _makeDefault = [NSButton buttonWithTitle:T(@"Default") target:self action:@selector(defaultTapped:)];
    _makeDefault.identifier = @"profile.makedefault";
    _makeDefault.toolTip = T(@"Make this the default profile: the one in use each time Nextpad++ starts");
    _duplicate = [NSButton buttonWithTitle:T(@"Duplicate") target:self action:@selector(duplicateTapped:)];
    _remove = [NSButton buttonWithTitle:T(@"Remove") target:self action:@selector(removeTapped:)];
    NSStackView *footer = [[NSStackView alloc] initWithFrame:NSZeroRect];
    footer.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    footer.alignment = NSLayoutAttributeCenterY;
    footer.spacing = 8;
    footer.detachesHiddenViews = YES;
    for (NSButton *b in @[ _save, _revert, _use, _makeDefault, _duplicate ]) [footer addView:b inGravity:NSStackViewGravityLeading];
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
    BOOL isDefault = !_saved.name.empty() && station::defaultProfile() == _saved.name;
    _defaultPill.hidden = !isDefault;
    _makeDefault.hidden = isDefault;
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

- (void)defaultTapped:(id)sender {
    [self.owner profileCardDefault:self];
}

- (void)duplicateTapped:(id)sender {
    [self.owner profileCardDuplicate:self];
}

- (void)removeTapped:(id)sender {
    [self.owner profileCardRemove:self];
}


@end
