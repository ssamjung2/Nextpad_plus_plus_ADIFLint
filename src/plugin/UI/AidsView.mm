// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Operating Aids' view: see AidsView.h. Its parts: a block's card and an activation's bar, the open step's box, whether anything
// changed, the view and its look, its parts, the lines, and showing them.
#import "UI/AidsView.h"

#import "Foundation/L10n.h"
#import "Foundation/Strings.h"
#import "UI/Controls.h"
#import "UI/Theme.h"

#include <algorithm>
#include <cmath>
#include <tuple>

static const CGFloat kAidCorner = 6;  // a card's corners, the open step's box and the status display's (a clock's, Panels/Clocks)

// A rounded box just inside `bounds`, its line whole within it.
static NSBezierPath *roundedBox(NSRect bounds, CGFloat line) {
    const CGFloat corner = kAidCorner - line / 2;
    NSBezierPath *box = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(bounds, line / 2, line / 2) xRadius:corner yRadius:corner];
    box.lineWidth = line;
    return box;
}

// `content` in `box`, `insets` from its edges.
static void pin(NSView *content, NSView *box, NSEdgeInsets insets) {
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [box addSubview:content];
    [NSLayoutConstraint activateConstraints:@[
        [content.topAnchor constraintEqualToAnchor:box.topAnchor constant:insets.top],
        [content.bottomAnchor constraintEqualToAnchor:box.bottomAnchor constant:-insets.bottom],
        [content.leadingAnchor constraintEqualToAnchor:box.leadingAnchor constant:insets.left],
        [content.trailingAnchor constraintEqualToAnchor:box.trailingAnchor constant:-insets.right],
    ]];
}

#pragma mark - A card, a bar

// A block of Operating Aids as a card (layoutStyle 1): a rounded box round it, its fill and its border faint in the aids' tint.
// Drawn, not a layer's, so a snapshot of the panel has it as the screen does.
@interface ADIFAidCard : NSView
- (instancetype)initWithContent:(NSView *)content colour:(NSColor *)colour compact:(BOOL)compact;
@end

@implementation ADIFAidCard {
    NSColor *_colour;
}
- (instancetype)initWithContent:(NSView *)content colour:(NSColor *)colour compact:(BOOL)compact {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;
    self.translatesAutoresizingMaskIntoConstraints = NO;
    _colour = colour;
    const CGFloat edge = compact ? 2 : 6;
    pin(content, self, NSEdgeInsetsMake(edge, 8, edge, 8));
    return self;
}
- (void)drawRect:(NSRect)dirty {
    NSBezierPath *card = roundedBox(self.bounds, 1);
    [[_colour colorWithAlphaComponent:0.08] setFill];
    [card fill];
    [[_colour colorWithAlphaComponent:0.22] setStroke];
    [card stroke];
}
@end

// An activation's count as a bar: how far its QSOs are towards the number it needs. VoiceOver says the count, "7 of 10".
@interface ADIFAidBar : NSView
@property(nonatomic) double part;  // 0 to 1
@property(nonatomic, strong) NSColor *colour;
@end

@implementation ADIFAidBar
- (NSSize)intrinsicContentSize { return NSMakeSize(NSViewNoIntrinsicMetric, 6); }
- (void)drawRect:(NSRect)dirty {
    const CGFloat round = NSHeight(self.bounds) / 2;
    [[_colour colorWithAlphaComponent:0.25] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:round yRadius:round] fill];
    if (_part <= 0) return;
    NSRect done = self.bounds;
    done.size.width = std::max(NSHeight(done), NSWidth(done) * (CGFloat)_part);
    if (self.userInterfaceLayoutDirection == NSUserInterfaceLayoutDirectionRightToLeft) done.origin.x = NSMaxX(self.bounds) - NSWidth(done);
    [_colour setFill];
    [[NSBezierPath bezierPathWithRoundedRect:done xRadius:round yRadius:round] fill];
}
@end

#pragma mark - The open step

// The open step's script, boxed and outlined: a click anywhere on it (but on its links) copies it.
@interface ADIFAidScriptBox : NSView
- (instancetype)initWithContent:(NSView *)content outline:(NSColor *)outline insets:(NSEdgeInsets)insets;
@property(nonatomic, copy) void (^onCopy)(void);
@property(nonatomic, weak) NSView *aids;  // whose menu a Control-click here opens
@end

@implementation ADIFAidScriptBox {
    NSColor *_outline;
    BOOL _pressed;
}
- (instancetype)initWithContent:(NSView *)content outline:(NSColor *)outline insets:(NSEdgeInsets)insets {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;
    self.translatesAutoresizingMaskIntoConstraints = NO;
    _outline = outline;
    pin(content, self, insets);
    return self;
}
- (void)drawRect:(NSRect)dirty {
    NSBezierPath *box = roundedBox(self.bounds, 1.5);
    [[_outline colorWithAlphaComponent:_pressed ? 0.25 : 0.06] setFill];
    [box fill];
    [_outline setStroke];
    [box stroke];
}
- (NSView *)hitTest:(NSPoint)point {
    NSView *hit = [super hitTest:point];
    return !hit || [hit isKindOfClass:NSButton.class] ? hit : self;
}
- (void)setPressed:(BOOL)pressed {
    if (pressed == _pressed) return;
    _pressed = pressed;
    self.needsDisplay = YES;
}
- (BOOL)holds:(NSEvent *)event { return NSPointInRect([self convertPoint:event.locationInWindow fromView:nil], self.bounds); }
- (void)mouseDown:(NSEvent *)event { self.pressed = YES; }
- (void)mouseDragged:(NSEvent *)event { self.pressed = [self holds:event]; }
- (void)mouseUp:(NSEvent *)event {
    self.pressed = NO;
    if (self.onCopy && [self holds:event]) self.onCopy();
}
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }  // copied from the form or another app's window with one click
- (NSMenu *)menuForEvent:(NSEvent *)event { return _aids.menu; }
- (void)resetCursorRects { [self addCursorRect:self.bounds cursor:NSCursor.pointingHandCursor]; }
@end

#pragma mark - Whether anything changed

static bool same(NSString *a, NSString *b) { return a == b || [a isEqualToString:b]; }
static bool operator==(const ADIFAidRow::Piece &a, const ADIFAidRow::Piece &b) { return a.text == b.text && a.severity == b.severity; }
static bool operator==(const ADIFAidRow &a, const ADIFAidRow &b) {
    auto values = [](const ADIFAidRow &r) {
        return std::tie(r.kind, r.text, r.why, r.title, r.severity, r.most, r.note, r.next, r.use, r.count, r.needed, r.step, r.steps, r.copied, r.typed,
                        r.open);
    };
    return values(a) == values(b) && a.pieces == b.pieces && same(a.symbol, b.symbol);
}
static bool operator==(const ADIFAidBlock &a, const ADIFAidBlock &b) {
    return std::tie(a.id, a.name, a.heading, a.why) == std::tie(b.id, b.name, b.heading, b.why) && a.rows == b.rows;
}
static bool operator==(const ADIFAidsContents &a, const ADIFAidsContents &b) {
    return same(a.title, b.title) && a.hidden == b.hidden && same(a.waiting, b.waiting) && same(a.waitingWhy, b.waitingWhy) &&
           a.compact == b.compact && a.blocks == b.blocks;
}

// How the view looks, worked out from its menu's choices.
struct AidLook {
    NSInteger textSize, layoutStyle, fontFamily;
    NSColor *tint;
    theme::StatusDisplayColours display;
    bool operator==(const AidLook &o) const {
        return std::tie(textSize, layoutStyle, fontFamily, display.lit, display.dim, display.back) ==
                   std::tie(o.textSize, o.layoutStyle, o.fontFamily, o.display.lit, o.display.dim, o.display.back) &&
               (tint == o.tint || [tint isEqual:o.tint]);
    }
};

#pragma mark - The view

@implementation ADIFAidsView {
    NSString *_prefix;  // its controls' names: <prefix>.title, .row.N, .note.N, .skip.N...
    NSTextField *_head;
    BOOL _block;  // the status display's block drawn round the aids
    BOOL _shown;  // _contents and _look are what is drawn
    ADIFAidsContents _contents;
    AidLook _look;
    // The fonts and colours of the look, for the lines (useLook).
    NSFont *_plain, *_caption, *_banner, *_typed, *_figures;
    NSColor *_accent, *_names, *_quiet, *_words;
}

- (instancetype)initWithPrefix:(NSString *)prefix {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;
    _prefix = [prefix copy];
    self.orientation = NSUserInterfaceLayoutOrientationVertical;
    self.alignment = NSLayoutAttributeLeading;
    self.identifier = prefix;
    self.translatesAutoresizingMaskIntoConstraints = NO;
    return self;
}

// The text sizes, each on HIG's text styles for macOS: Small Subheadline (11 points), Medium Body (13), Large Title 2 (17, clearly
// larger, for aids read at a glance while operating). The lines and the title in it; the blocks' headings and the scripts' names in
// the style under it, semibold: Footnote (10), Callout (12), Title 3 (15); what Now leads with in the one over it: Body (13), Title 3
// (15), Title 1 (22).
- (CGFloat)baseSize {
    return (_textSize >= 2 ? theme::title2() : _textSize == 1 ? theme::body() : theme::small()).pointSize;
}
- (CGFloat)captionSize {
    return (_textSize >= 2 ? theme::title3() : _textSize == 1 ? theme::callout() : theme::footnote()).pointSize;
}
- (CGFloat)bannerSize {
    return (_textSize >= 2 ? theme::title1() : _textSize == 1 ? theme::title3() : theme::body()).pointSize;
}

// The font chosen, at a size and weight: the system's, rounded, monospaced or serif.
- (NSFont *)fontOfSize:(CGFloat)size weight:(NSFontWeight)weight {
    NSFont *f = _fontFamily == 2 ? [NSFont monospacedSystemFontOfSize:size weight:weight] : [NSFont systemFontOfSize:size weight:weight];
    NSFontDescriptorSystemDesign design = _fontFamily == 1   ? NSFontDescriptorSystemDesignRounded
                                          : _fontFamily == 3 ? NSFontDescriptorSystemDesignSerif
                                                             : nil;
    if (design)
        if (NSFontDescriptor *d = [f.fontDescriptor fontDescriptorWithDesign:design]) f = [NSFont fontWithDescriptor:d size:size] ?: f;
    return f;
}

// The colours. A list's and the cards': the tint (else grey) for the symbols, headings and scripts' names, the label colour for the
// lines. A status display's: its lit colour for the symbols and the lines, its dim (a little lighter, as a clock's name) for the title,
// headings and scripts' names.
- (void)useLook:(BOOL)display {
    const CGFloat size = self.baseSize;
    _plain = [self fontOfSize:size weight:NSFontWeightRegular];
    _caption = [self fontOfSize:self.captionSize weight:NSFontWeightSemibold];
    _banner = [self fontOfSize:self.bannerSize weight:NSFontWeightSemibold];
    _typed = [NSFont monospacedSystemFontOfSize:size weight:NSFontWeightRegular];
    _figures = _fontFamily == 0 ? theme::digits(size) : _plain;
    NSColor *lit = theme::srgb(_displayColours.lit), *dim = theme::srgb(_displayColours.dim);
    NSColor *dimText = [dim highlightWithLevel:0.25] ?: dim;
    _accent = display ? lit : _tint ?: theme::faint();
    _names = display ? dimText : _accent;
    _quiet = display ? dimText : theme::faint();
    _words = display ? lit : NSColor.labelColor;
}

// The Status Display's block, as a clock's: its dark fill and its dim border, round the whole of the aids.
- (void)drawRect:(NSRect)dirty {
    if (!_block) return;
    NSBezierPath *block = roundedBox(self.bounds, 1);
    [theme::srgb(_displayColours.back) setFill];
    [block fill];
    [theme::srgb(_displayColours.dim) setStroke];
    [block stroke];
}

#pragma mark - Its parts

- (NSString *)named:(NSString *)what line:(NSInteger)line { return [NSString stringWithFormat:@"%@.%@.%ld", _prefix, what, (long)line]; }

// A symbol in a column of one width, so the words beside it start in line.
- (NSImageView *)symbol:(NSString *)name colour:(NSColor *)colour {
    NSImageView *i = [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:name accessibilityDescription:nil] ?: [[NSImage alloc] init]];
    i.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:self.baseSize weight:NSFontWeightRegular];
    i.contentTintColor = colour;
    i.imageScaling = NSImageScaleNone;
    [i.widthAnchor constraintEqualToConstant:self.symbolWidth].active = YES;
    [i setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationVertical];
    return i;
}
- (CGFloat)symbolWidth { return std::ceil(self.baseSize * 1.6); }
- (CGFloat)textColumn { return self.symbolWidth + 6; }  // where the words start
// A view set in to where the words start.
- (NSView *)indented:(NSView *)v {
    NSView *into = [[NSView alloc] initWithFrame:NSZeroRect];
    into.translatesAutoresizingMaskIntoConstraints = NO;
    pin(v, into, NSEdgeInsetsMake(0, self.textColumn, 0, 0));
    return into;
}

// A link; its action is in its identifier.
- (NSButton *)link:(NSString *)name ident:(NSString *)ident tip:(NSString *)tip line:(NSInteger)line {
    NSButton *b = [NSButton buttonWithTitle:name target:self action:@selector(aidPressed:)];
    b.bordered = NO;
    b.font = _plain;
    b.contentTintColor = NSColor.linkColor;
    b.identifier = ident;
    b.toolTip = tip;
    b.tag = line;
    [b setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    [b setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    return b;
}

// A whole line to click (a closed step, a part of Reference): its symbol and its words, as wide as the line.
- (NSButton *)lineButton:(NSString *)words symbol:(NSString *)symbol ident:(NSString *)ident line:(NSInteger)line {
    NSButton *b = [NSButton buttonWithTitle:words target:self action:@selector(aidPressed:)];
    b.bordered = NO;
    b.alignment = NSTextAlignmentNatural;
    NSImage *glyph = [[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil]
        imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:self.baseSize weight:NSFontWeightRegular]];
    const NSSize room = NSMakeSize(self.textColumn - 2, glyph.size.height);  // its words in line with the other lines' (a button leaves 2)
    const CGFloat centre = self.symbolWidth / 2;
    b.image = [NSImage imageWithSize:room flipped:NO drawingHandler:^BOOL(NSRect r) {
        [glyph drawInRect:NSMakeRect(std::round(centre - glyph.size.width / 2), 0, glyph.size.width, glyph.size.height)];
        return YES;
    }];
    [b.image setTemplate:YES];
    b.imagePosition = NSImageLeading;
    b.contentTintColor = _accent;
    b.lineBreakMode = NSLineBreakByTruncatingTail;
    b.attributedTitle = [[NSAttributedString alloc] initWithString:words
                                                        attributes:@{NSFontAttributeName : _plain, NSForegroundColorAttributeName : _words}];
    b.identifier = ident;
    b.tag = line;
    [b setContentCompressionResistancePriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    [b setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    return b;
}

// Words that take the width they are given: on `most` lines (0: as many as they need), the last cut at its end when they need more.
- (NSTextField *)words:(NSAttributedString *)words most:(NSInteger)most {
    NSTextField *t = most == 1 ? [NSTextField labelWithString:@""] : ADIFWrappingLabel();
    if (most == 1) {  // said in the words themselves: an attributed string wraps as its own paragraph style says, not as its field's
        NSMutableParagraphStyle *oneLine = [[NSMutableParagraphStyle alloc] init];
        oneLine.lineBreakMode = NSLineBreakByTruncatingTail;
        NSMutableAttributedString *cut = [words mutableCopy];
        [cut addAttribute:NSParagraphStyleAttributeName value:oneLine range:NSMakeRange(0, cut.length)];
        words = cut;
    } else {
        t.maximumNumberOfLines = most, t.cell.truncatesLastVisibleLine = most > 0;
    }
    t.attributedStringValue = words;
    [t setContentCompressionResistancePriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    [t setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    return t;
}

// A block's heading: on one line, cut at its end when it needs more.
- (NSTextField *)caption:(NSString *)words {
    NSTextField *t = [NSTextField labelWithString:words];
    t.font = _caption;
    t.textColor = _names;
    t.lineBreakMode = NSLineBreakByTruncatingTail;
    [t setContentCompressionResistancePriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    [t setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    return t;
}

static NSStackView *lineOf(NSArray<NSView *> *parts, NSUInteger links) {
    NSStackView *line = [NSStackView stackViewWithViews:parts];
    line.spacing = 6;
    line.alignment = NSLayoutAttributeFirstBaseline;
    for (NSUInteger k = parts.count - links; links && k + 1 < parts.count; ++k)
        [line setCustomSpacing:10 afterView:parts[k]];  // a link's label is wider than it
    return line;
}

// Views one under another, each as wide as the column.
static NSStackView *columnOf(NSArray<NSView *> *views, CGFloat spacing) {
    NSStackView *column = [NSStackView stackViewWithViews:views];
    column.orientation = NSUserInterfaceLayoutOrientationVertical;
    column.alignment = NSLayoutAttributeLeading;
    column.spacing = spacing;
    [column setHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    for (NSView *v in views) [v.widthAnchor constraintEqualToAnchor:column.widthAnchor].active = YES;
    return column;
}

#pragma mark - The lines

// The open step: its name, Copy and Dismiss over its script (on one line in a short panel: the script and Copy).
- (NSView *)openStep:(const ADIFAidRow &)r line:(NSInteger)line {
    const bool oneLine = r.most == 1;
    NSMutableAttributedString *script =
        [[NSMutableAttributedString alloc] initWithString:ADIFString(r.text)
                                               attributes:@{NSFontAttributeName : r.typed ? _typed : _plain,
                                                            NSForegroundColorAttributeName : _words}];
    static NSRegularExpression *const gap = [NSRegularExpression regularExpressionWithPattern:@"\\{[A-Z0-9_]+\\}" options:0 error:nil];
    for (NSTextCheckingResult *m in [gap matchesInString:script.string options:0 range:NSMakeRange(0, script.length)])  // not known yet
        [script addAttribute:NSForegroundColorAttributeName value:theme::warning() range:m.range];
    NSTextField *t = [self words:script most:r.most];
    NSString *name = ADIFString(r.title);
    t.identifier = [self named:@"row" line:line];
    t.accessibilityLabel = [NSString stringWithFormat:@"%@: %@", name, script.string];
    NSString *tip = oneLine ? t.accessibilityLabel : T(@"Click to copy it");
    if (!r.why.empty()) tip = [NSString stringWithFormat:@"%@\n%@", tip, ADIFString(r.why)];
    NSButton *copy = [self link:T(@"Copy")
                          ident:[self named:@"copy" line:line]
                            tip:T(@"Copy the script, as written out, to paste into your keyer or digital-mode program")
                           line:line];
    copy.accessibilityLabel = [NSString stringWithFormat:@"%@: %@", T(@"Copy"), name];  // which one, as its line is said
    NSImageView *number = [self symbol:[self stepSymbol:r] colour:_accent];
    NSView *content;
    if (oneLine) {
        content = lineOf(@[ number, t, copy ], 1);
    } else {
        // On as many lines as it needs beside Copy and Dismiss (a narrow panel, a large text size, a language of longer words).
        NSTextField *title = ADIFWrappingLabel();
        title.stringValue = name;
        title.font = _caption;
        title.textColor = _names;
        title.identifier = [self named:@"name" line:line];
        NSButton *dismiss = [self link:T(@"Dismiss")
                                 ident:[self named:@"dismiss" line:line]
                                   tip:T(@"Don't show this script (the menu's Scripts shows it again)")
                                  line:line];
        content = columnOf(@[ lineOf(@[ number, title, copy, dismiss ], 2), [self indented:t] ], 2);
    }
    const CGFloat edge = oneLine ? 3 : 6;
    ADIFAidScriptBox *box = [[ADIFAidScriptBox alloc] initWithContent:content
                                                              outline:_accent
                                                               insets:NSEdgeInsetsMake(edge, 1, edge, 8)];  // in line with the closed steps
    __weak ADIFAidsView *weak = self;
    box.aids = self;
    box.onCopy = ^{
        ADIFAidsView *me = weak;
        if (me.onAid) me.onAid(@"copy", line);
    };
    box.toolTip = tip;
    t.toolTip = tip;
    box.accessibilityElement = YES;
    box.accessibilityRole = NSAccessibilityGroupRole;
    box.accessibilityLabel = [self said:r open:YES];
    return box;
}
- (NSString *)stepSymbol:(const ADIFAidRow &)r { return r.copied ? @"checkmark.circle.fill" : [NSString stringWithFormat:@"%zu.circle", r.step]; }
// A step as VoiceOver says it: which of how many, open or closed, copied or not, its name.
- (NSString *)said:(const ADIFAidRow &)r open:(BOOL)open {
    NSDictionary *args = @{@"n" : @(r.step), @"count" : @(r.steps), @"name" : ADIFString(r.title)};
    if (open) return r.copied ? TF(@"Step {n} of {count}, open, copied: {name}", args) : TF(@"Step {n} of {count}, open: {name}", args);
    return r.copied ? TF(@"Step {n} of {count}, closed, copied: {name}", args) : TF(@"Step {n} of {count}, closed: {name}", args);
}

- (NSView *)closedLine:(const ADIFAidRow &)r line:(NSInteger)line {
    const bool step = r.kind == ADIFAidRow::Step;
    NSString *symbol = step ? [self stepSymbol:r] : r.open ? @"chevron.down" : @"chevron.right";
    NSButton *b = [self lineButton:ADIFString(step ? r.title : r.text) symbol:symbol ident:[self named:step ? @"step" : @"part" line:line] line:line];
    b.toolTip = ADIFString(r.why);
    if (step) b.accessibilityLabel = [self said:r open:NO];
    else b.accessibilityExpanded = r.open;
    return b;
}

// A line of a table, its first column as wide as the widest in the run of entries it is in.
- (NSView *)entry:(const ADIFAidRow &)r line:(NSInteger)line column:(CGFloat)column {
    NSTextField *first = [NSTextField labelWithString:ADIFString(r.title)];
    first.font = _figures;
    first.textColor = _names;
    first.identifier = [self named:@"entry" line:line];
    first.accessibilityElement = NO;  // said with the words
    [first.widthAnchor constraintEqualToConstant:column].active = YES;
    NSTextField *t = [self words:[[NSAttributedString alloc] initWithString:ADIFString(r.text)
                                                                 attributes:@{NSFontAttributeName : _plain, NSForegroundColorAttributeName : _words}]
                            most:0];
    t.identifier = [self named:@"row" line:line];
    t.accessibilityLabel = [NSString stringWithFormat:@"%@: %@", ADIFString(r.title), ADIFString(r.text)];
    return [self indented:lineOf(@[ first, t ], 0)];
}

// Any other line: its symbol, its words, its links at the trailing end of the first line.
- (NSView *)plainLine:(const ADIFAidRow &)r line:(NSInteger)line display:(BOOL)display {
    NSMutableArray<NSView *> *links = [NSMutableArray array];
    const bool suggestion = r.kind == ADIFAidRow::Suggestion, banner = r.kind == ADIFAidRow::Banner, footnote = r.kind == ADIFAidRow::Footnote;
    if (suggestion) {
        if (r.note)
            [links addObject:[self link:T(@"Note") ident:[self named:@"note" line:line]
                                    tip:T(@"Start a note on this topic in NOTES, for you to finish (nothing is sent anywhere)") line:line]];
        [links addObject:[self link:T(@"Skip") ident:[self named:@"skip" line:line] tip:T(@"Another suggestion in its place") line:line]];
        [links addObject:[self link:T(@"Dismiss") ident:[self named:@"dismiss" line:line]
                                tip:T(@"Don't suggest this again (the menu brings dismissed suggestions back)") line:line]];
    } else if (r.next) {
        [links addObject:[self link:T(@"Next") ident:[self named:@"next" line:line]
                                tip:T(@"Choose it on the map: the next opportunity (⌥⌘G in the Map)") line:line]];
    } else if (r.use) {
        [links addObject:[self link:T(@"Use in New QSO") ident:[self named:@"use" line:line]
                                tip:T(@"Fill these fields in New QSO; they stay from one contact to the next") line:line]];
    } else if (r.kind == ADIFAidRow::Restore) {
        NSButton *back = [self link:T(@"Bring Back") ident:[self named:@"restore" line:line]
                                tip:T(@"Bring back every dismissed suggestion, for every activity") line:line];
        back.accessibilityLabel = T(@"Bring Back Dismissed Suggestions");
        [links addObject:back];
    }
    auto colour = [&](int severity, NSColor *otherwise) { return severity == 1 || severity == 2 ? theme::severity(severity) : otherwise; };
    NSFont *font = banner ? _banner : footnote ? _caption : _plain;
    NSColor *shade = colour(r.pieces.empty() ? r.severity : 0, footnote ? _quiet : _words);
    NSMutableAttributedString *said =
        [[NSMutableAttributedString alloc] initWithString:ADIFString(r.text)
                                               attributes:@{NSFontAttributeName : font, NSForegroundColorAttributeName : shade}];
    NSUInteger from = 0;
    for (const ADIFAidRow::Piece &p : r.pieces) {  // each fact in its own colour
        const NSRange at = [said.string rangeOfString:ADIFString(p.text) options:0 range:NSMakeRange(from, said.length - from)];
        if (at.location == NSNotFound) break;
        [said addAttribute:NSForegroundColorAttributeName value:colour(p.severity, _words) range:at];
        from = NSMaxRange(at);
    }
    NSTextField *t = [self words:said most:r.most];
    if (!r.why.empty()) t.toolTip = ADIFString(r.why);
    t.identifier = [self named:@"row" line:line];
    if (suggestion) t.accessibilityLabel = TF(@"Suggestion: {text}", @{@"text" : t.stringValue});
    NSMutableArray<NSView *> *parts = [NSMutableArray array];
    if (!footnote) {
        NSString *symbol = r.symbol ?: suggestion || r.kind == ADIFAidRow::Restore ? @"bubble.left" : @"circle.fill";
        [parts addObject:[self symbol:r.symbol ?: symbol
                               colour:colour(r.severity, suggestion ? _quiet : display ? _accent : theme::severity(3))]];
    }
    [parts addObject:t];
    [parts addObjectsFromArray:links];
    NSView *words = footnote ? [self indented:t] : lineOf(parts, links.count);
    if (!r.needed) return words;
    ADIFAidBar *bar = [[ADIFAidBar alloc] initWithFrame:NSZeroRect];  // the count under its words, as a bar
    bar.part = std::min(1.0, (double)r.count / (double)r.needed);
    bar.colour = _accent;
    bar.identifier = [self named:@"bar" line:line];
    bar.accessibilityElement = YES;
    bar.accessibilityRole = NSAccessibilityLevelIndicatorRole;
    bar.accessibilityLabel = ADIFString(r.text);
    bar.accessibilityMinValue = @0, bar.accessibilityMaxValue = @(r.needed), bar.accessibilityValue = @(r.count);
    bar.accessibilityValueDescription = TF(@"{n} of {needed}", @{@"n" : @(r.count), @"needed" : @(r.needed)});
    return columnOf(@[ words, [self indented:bar] ], 4);
}

#pragma mark - Showing

- (void)show:(const ADIFAidsContents &)contents menu:(NSMenu *)menu {
    self.menu = menu;  // Control-click anywhere on the aids
    const AidLook look = {_textSize, _layoutStyle, _fontFamily, _tint, _displayColours};
    if (_shown && _contents == contents && _look == look) return;
    _contents = contents, _look = look, _shown = YES;
    NSResponder *first = self.window.firstResponder;
    NSString *had = [first isKindOfClass:NSButton.class] && [(NSView *)first isDescendantOf:self] ? ((NSView *)first).identifier : nil;
    [self fill];
    if (had) [self.window makeFirstResponder:[self controlLike:had in:self]];
}
// The control of that identifier, else the first with its action.
- (NSView *)controlLike:(NSString *)ident in:(NSView *)root {
    NSString *action = [ident substringToIndex:[ident rangeOfString:@"." options:NSBackwardsSearch].location];
    NSView *like = nil;
    NSMutableArray<NSView *> *left = [NSMutableArray arrayWithObject:root];
    while (left.count) {
        NSView *v = left.firstObject;
        [left removeObjectAtIndex:0];
        if ([v.identifier isEqualToString:ident]) return v;
        if (!like && [v isKindOfClass:NSButton.class] && [v.identifier hasPrefix:action]) like = v;
        [left addObjectsFromArray:v.subviews];
    }
    return like;
}

- (void)fill {
    for (NSView *v in [self.arrangedSubviews copy]) [self removeView:v];
    const ADIFAidsContents &c = _contents;
    const BOOL cards = _layoutStyle == 1, display = _layoutStyle == 2 && c.title;
    // A status display: the aids inside its block, lit in its colours, and the same in light and dark (so its links, warnings
    // and {VARIABLE}s take Dark Mode's colours, which read on the block).
    const CGFloat side = display ? 10 : 0, edge = !display ? 0 : c.compact ? 4 : 8;
    _block = display;
    self.edgeInsets = NSEdgeInsetsMake(edge, side, edge, side);
    self.appearance = display ? [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua] : nil;
    self.needsDisplay = YES;
    self.spacing = c.compact ? 5 : cards ? 8 : 12;
    if (!c.title) return;
    [self useLook:display];
    auto fullWidth = [&](NSView *v) {  // as wide as the aids, inside the status display's block
        [self addArrangedSubview:v];
        [v.widthAnchor constraintEqualToAnchor:self.widthAnchor constant:-2 * side].active = YES;
    };
    fullWidth([self titleLine]);
    if (c.hidden) return;
    NSInteger line = 0;
    for (const ADIFAidBlock &b : c.blocks) {
        NSMutableArray<NSView *> *lines = [NSMutableArray array];
        if (!b.heading.empty()) {
            NSTextField *h = [self caption:ADIFString(b.heading)];
            h.identifier = [NSString stringWithFormat:@"%@.heading.%s", _prefix, b.id.c_str()];
            h.toolTip = b.why.empty() ? nil : ADIFString(b.why);
            [lines addObject:h];
        }
        CGFloat column = 0;  // the entries' first column, as wide as its widest
        for (const ADIFAidRow &r : b.rows) {
            if (r.kind != ADIFAidRow::Entry) continue;
            column = std::max(column, std::ceil([ADIFString(r.title) sizeWithAttributes:@{NSFontAttributeName : _figures}].width) + 6);
        }
        for (const ADIFAidRow &r : b.rows) {
            switch (r.kind) {
                case ADIFAidRow::OpenStep: [lines addObject:[self openStep:r line:line]]; break;
                case ADIFAidRow::Step:
                case ADIFAidRow::Part: [lines addObject:[self closedLine:r line:line]]; break;
                case ADIFAidRow::Entry: [lines addObject:[self entry:r line:line column:column]]; break;
                default: [lines addObject:[self plainLine:r line:line display:display]]; break;
            }
            ++line;
        }
        NSStackView *lined = columnOf(lines, c.compact ? 4 : 6);
        const NSUInteger headings = lines.count - b.rows.size();
        for (size_t k = 0; k + 1 < b.rows.size(); ++k)  // a table's lines, closer together
            if (b.rows[k].kind == ADIFAidRow::Entry && b.rows[k + 1].kind == ADIFAidRow::Entry)
                [lined setCustomSpacing:2 afterView:lines[headings + k]];
        NSView *block = lined;
        if (cards) block = [[ADIFAidCard alloc] initWithContent:block colour:_tint ?: NSColor.labelColor compact:c.compact];
        block.identifier = [NSString stringWithFormat:@"%@.block.%s", _prefix, b.id.c_str()];
        block.accessibilityElement = YES;
        block.accessibilityRole = NSAccessibilityGroupRole;
        block.accessibilityLabel = ADIFString(b.name);
        fullWidth(block);
    }
}

// The title (what it is: its panel gives the words), how many suggestions wait, Hide or Show. Its menu is the whole view's.
- (NSView *)titleLine {
    const ADIFAidsContents &c = _contents;
    _head = [NSTextField labelWithString:c.title];
    _head.font = [self fontOfSize:self.baseSize weight:NSFontWeightSemibold];
    _head.textColor = _quiet;
    _head.lineBreakMode = NSLineBreakByTruncatingTail;
    _head.identifier = [_prefix stringByAppendingString:@".title"];
    _head.toolTip = self.menu ? T(@"Control-click for Operating Aids' menu: suggestions, scripts, previous QSOs, text size and style") : nil;
    [_head setContentCompressionResistancePriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    [_head setContentHuggingPriority:2 forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSMutableArray<NSView *> *parts = [NSMutableArray arrayWithObjects:[self symbol:@"text.bubble" colour:_accent], _head, nil];
    if (c.waiting) {
        NSTextField *waiting = [NSTextField labelWithString:c.waiting];
        waiting.font = _plain;
        waiting.textColor = _quiet;
        waiting.lineBreakMode = NSLineBreakByTruncatingTail;
        waiting.identifier = [_prefix stringByAppendingString:@".waiting"];
        waiting.toolTip = c.waitingWhy;
        [waiting setContentCompressionResistancePriority:2 forOrientation:NSLayoutConstraintOrientationHorizontal];
        [parts addObject:waiting];
    }
    [parts addObject:c.hidden ? [self link:T(@"Show") ident:[_prefix stringByAppendingString:@".show"] tip:T(@"Show Operating Aids again") line:-1]
                              : [self link:T(@"Hide") ident:[_prefix stringByAppendingString:@".hide"]
                                       tip:T(@"Hide Operating Aids until ADIF Lint starts again")
                                      line:-1]];
    NSStackView *line = lineOf(parts, 0);
    [line setCustomSpacing:10 afterView:parts[parts.count - 2]];
    return line;
}

- (void)aidPressed:(NSButton *)sender {
    // <prefix>.<action>[.<line>]
    NSString *rest = [sender.identifier substringFromIndex:MIN(_prefix.length + 1, sender.identifier.length)];
    NSString *action = [rest componentsSeparatedByString:@"."].firstObject;
    if (self.onAid && action.length) self.onAid(action, sender.tag);
}

// VoiceOver's Show Menu: the aids' menu, under the title.
- (BOOL)accessibilityPerformShowMenu {
    if (!self.menu || !_head) return NO;
    [self.menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, NSHeight(_head.bounds) + 2) inView:_head];
    return YES;
}

@end
