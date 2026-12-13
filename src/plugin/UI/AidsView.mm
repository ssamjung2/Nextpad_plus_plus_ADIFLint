// Operating Aids' strip: see AidsView.h.
#import "UI/AidsView.h"

#import "Foundation/L10n.h"
#import "Foundation/Strings.h"
#import "UI/Controls.h"
#import "UI/Theme.h"

// ── The Operating Aids strip (New QSO's, and the Operating Aids panel's) ──

// A line of Operating Aids as a card (the Cards layout): a rounded box of its own round the line, its fill and its border faint in
// the aids' colour. Drawn, not a layer's, so a snapshot of the panel has it as the screen does.
@interface ADIFAidCard : NSView
- (instancetype)initWithContent:(NSView *)content colour:(NSColor *)colour;
@end

static const CGFloat kAidCorner = 6;  // a card's corners, and the status display's (a clock's, Panels/Clocks)

@implementation ADIFAidCard {
    NSColor *_colour;
}
- (instancetype)initWithContent:(NSView *)content colour:(NSColor *)colour {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;
    self.translatesAutoresizingMaskIntoConstraints = NO;
    _colour = colour;
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:content];
    [NSLayoutConstraint activateConstraints:@[
        [content.topAnchor constraintEqualToAnchor:self.topAnchor constant:6],
        [content.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-6],
        [content.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:8],
        [content.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-8],
    ]];
    return self;
}
- (void)drawRect:(NSRect)dirty {
    NSBezierPath *card = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0.5, 0.5) xRadius:kAidCorner - 0.5 yRadius:kAidCorner - 0.5];
    [[_colour colorWithAlphaComponent:0.08] setFill];
    [card fill];
    [[_colour colorWithAlphaComponent:0.22] setStroke];
    [card stroke];
}
@end

@implementation ADIFAidsView {
    NSString *_prefix;  // its controls' names: <prefix>.title, .row.N, .note.N, .skip.N...
    NSTextField *_head;
    BOOL _block;  // the status display's block drawn round the aids
}

- (instancetype)initWithPrefix:(NSString *)prefix {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;
    _prefix = [prefix copy];
    self.orientation = NSUserInterfaceLayoutOrientationVertical;
    self.alignment = NSLayoutAttributeLeading;
    self.spacing = 8;
    self.identifier = prefix;
    self.translatesAutoresizingMaskIntoConstraints = NO;
    return self;
}

// The text sizes, each on HIG's text styles for macOS: Small Subheadline (11 points), Medium Body (13), Large Title 2 (17, clearly
// larger, for aids read at a glance while operating). The lines and the title in it; the groups' headings and the scripts' names in
// the style under it, semibold: Footnote (10), Callout (12), Title 3 (15).
- (CGFloat)baseSize {
    return (_textSize >= 2 ? theme::title2() : _textSize == 1 ? theme::body() : theme::small()).pointSize;
}
- (CGFloat)captionSize {
    return (_textSize >= 2 ? theme::title3() : _textSize == 1 ? theme::callout() : theme::footnote()).pointSize;
}

// The font chosen, at a size and weight: the system's, rounded, monospaced or serif.
- (NSFont *)fontOfSize:(CGFloat)size weight:(NSFontWeight)weight {
    NSFont *f = _fontFamily == 2 ? [NSFont monospacedSystemFontOfSize:size weight:weight] : [NSFont systemFontOfSize:size weight:weight];
    NSFontDescriptorSystemDesign design = _fontFamily == 1 ? NSFontDescriptorSystemDesignRounded : _fontFamily == 3 ? NSFontDescriptorSystemDesignSerif : nil;
    if (design)
        if (NSFontDescriptor *d = [f.fontDescriptor fontDescriptorWithDesign:design]) f = [NSFont fontWithDescriptor:d size:size] ?: f;
    return f;
}

// The Status Display's block, as a clock's: its dark fill and its dim border, round the whole of the aids.
- (void)drawRect:(NSRect)dirty {
    if (!_block) return;
    NSBezierPath *block = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0.5, 0.5) xRadius:kAidCorner - 0.5 yRadius:kAidCorner - 0.5];
    [theme::srgb(_displayColours.back) setFill];
    [block fill];
    [theme::srgb(_displayColours.dim) setStroke];
    [block stroke];
}

- (void)setTitle:(NSString *)title rows:(const std::vector<ADIFAidRow> &)rows menu:(NSMenu *)menu hidden:(BOOL)hidden {
    for (NSView *v in [self.arrangedSubviews copy]) [self removeView:v];
    self.menu = menu;  // Control-click anywhere on the aids
    const BOOL cards = _layoutStyle == 1, display = _layoutStyle == 2 && title;
    // A status display: the aids inside its block, lit in its colours, and the same in light and dark (so its links, warnings
    // and {VARIABLE}s take Dark Mode's colours, which read on the block).
    const CGFloat side = display ? 10 : 0;
    _block = display;
    self.edgeInsets = display ? NSEdgeInsetsMake(8, side, 8, side) : NSEdgeInsetsMake(0, 0, 0, 0);
    self.appearance = display ? [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua] : nil;
    self.needsDisplay = YES;
    self.spacing = cards ? 6 : 8;
    if (!title) return;
    const CGFloat size = self.baseSize;
    NSFont *plain = [self fontOfSize:size weight:NSFontWeightRegular], *italic = [[NSFontManager sharedFontManager] convertFont:plain toHaveTrait:NSItalicFontMask];
    NSFont *caption = [self fontOfSize:self.captionSize weight:NSFontWeightSemibold];
    // The colours. A list's and the cards': the tint (else grey) for the symbols, headings and scripts' names, the label colour for
    // the lines. A status display's: its lit colour for the symbols and the lines, its dim (a little lighter, as a clock's name)
    // for the title, headings, scripts' names and the suggestions.
    NSColor *lit = theme::srgb(_displayColours.lit), *dim = theme::srgb(_displayColours.dim);
    NSColor *dimText = [dim highlightWithLevel:0.25] ?: dim;
    NSColor *accent = display ? lit : _tint ?: theme::faint();  // symbols
    NSColor *names = display ? dimText : accent;                // headings, scripts' names
    NSColor *quiet = display ? dimText : theme::faint();        // the title, the suggestions
    NSColor *words = display ? lit : NSColor.labelColor;         // the lines
    auto symbolView = [&](NSString *name, NSColor *tint) {
        NSImageView *i = [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:name accessibilityDescription:nil] ?: [[NSImage alloc] init]];
        i.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:size weight:NSFontWeightRegular];
        i.contentTintColor = tint;
        [i setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
        [i setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
        return i;
    };
    auto link = [&](NSString *name, NSString *ident, NSString *tip, NSInteger row, NSFont *font) {  // its action is in its identifier
        NSButton *b = [NSButton buttonWithTitle:name target:self action:@selector(aidPressed:)];
        b.bordered = NO;
        b.font = font;
        b.contentTintColor = NSColor.linkColor;
        b.identifier = ident;
        b.toolTip = tip;
        b.tag = row;
        [b setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
        [b setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
        return b;
    };
    auto fullWidth = [&](NSView *v) {  // as wide as the aids, inside the status display's block
        [self addArrangedSubview:v];
        [v.widthAnchor constraintEqualToAnchor:self.widthAnchor constant:-2 * side].active = YES;
    };
    // The title (what it is: its panel gives the words), Hide or Show. Its menu is the whole view's.
    _head = [NSTextField labelWithString:title];
    _head.font = [self fontOfSize:size weight:NSFontWeightSemibold];
    _head.textColor = quiet;
    _head.lineBreakMode = NSLineBreakByTruncatingTail;
    _head.identifier = [_prefix stringByAppendingString:@".title"];
    _head.toolTip = menu ? T(@"Control-click for Operating Aids' menu: suggestions, scripts, previous QSOs, text size and style") : nil;
    [_head setContentCompressionResistancePriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSMutableArray<NSView *> *top = [NSMutableArray arrayWithObjects:symbolView(@"text.bubble", accent), _head, nil];
    [top addObject:hidden ? link(T(@"Show"), [_prefix stringByAppendingString:@".show"], T(@"Show Operating Aids again"), -1, plain)
                          : link(T(@"Hide"), [_prefix stringByAppendingString:@".hide"],
                                 T(@"Hide Operating Aids until ADIF Lint starts again (Suggestions at Once, in their menu, turns them off for good)"), -1, plain)];
    NSStackView *topRow = [NSStackView stackViewWithViews:top];
    topRow.spacing = 6;
    topRow.alignment = NSLayoutAttributeCenterY;
    fullWidth(topRow);
    if (hidden) return;
    NSRegularExpression *gap = [NSRegularExpression regularExpressionWithPattern:@"\\{[A-Z0-9_]+\\}" options:0 error:nil];
    NSInteger i = 0;
    for (const ADIFAidRow &r : rows) {
        const NSInteger row = i++;
        auto named = [&](NSString *what) { return [NSString stringWithFormat:@"%@.%@.%ld", _prefix, what, (long)row]; };
        const bool script = !r.title.empty();
        if (r.heading) {  // a group's heading: a line of its own (between the cards, in Cards)
            NSTextField *h = [NSTextField labelWithString:ADIFString(r.text)];
            h.font = caption;
            h.textColor = names;
            h.identifier = named(@"row");
            h.toolTip = r.why.empty() ? nil : ADIFString(r.why);
            NSView *before = self.arrangedSubviews.lastObject;
            NSStackView *line = [NSStackView stackViewWithViews:@[ symbolView(r.symbol ?: @"list.bullet", names), h ]];
            line.spacing = 6;
            line.alignment = NSLayoutAttributeCenterY;
            [self addArrangedSubview:line];
            [self setCustomSpacing:4 afterView:line];
            if (before) [self setCustomSpacing:14 afterView:before];  // room above each group
            continue;
        }
        // The links, at the trailing end of the line's first line: a suggestion's Note, Skip and Dismiss; a script's Copy and
        // Dismiss; Chasing's Next.
        NSMutableArray<NSView *> *links = [NSMutableArray array];
        if (r.suggestion) {
            if (r.note)
                [links addObject:link(T(@"Note"), named(@"note"), T(@"Start a note on this topic in NOTES, for you to finish (nothing is sent anywhere)"), row, plain)];
            [links addObject:link(T(@"Skip"), named(@"skip"), T(@"Another suggestion in its place"), row, plain)];
            [links addObject:link(T(@"Dismiss"), named(@"dismiss"), T(@"Don't suggest this again (the menu brings dismissed suggestions back)"), row, plain)];
        } else if (r.next) {
            [links addObject:link(T(@"Next"), named(@"next"), T(@"Choose it on the map: the next opportunity (⌥⌘G in the Map)"), row, plain)];
        } else if (r.restore) {
            NSButton *back = link(T(@"Bring Back"), named(@"restore"), T(@"Bring back every dismissed suggestion, in every operating style"), row, plain);
            back.accessibilityLabel = T(@"Bring Back Dismissed Suggestions");
            [links addObject:back];
        } else if (script) {
            NSButton *copy = link(T(@"Copy"), named(@"copy"), T(@"Copy the script, as written out, to paste into your keyer or digital-mode program"), row, plain);
            copy.accessibilityLabel = [NSString stringWithFormat:@"%@: %@", T(@"Copy"), ADIFString(r.title)];  // which one, as its row is said
            [links addObject:copy];
            [links addObject:link(T(@"Dismiss"), named(@"dismiss"), T(@"Don't show this script (the menu's Scripts shows it again)"), row, plain)];
        }
        // The words: a script's written out, a {VARIABLE} still in it marked as not known yet.
        NSColor *textColour = r.suggestion ? quiet : r.severity == 1 || r.severity == 2 ? theme::severity(r.severity) : words;
        NSTextField *t = ADIFWrappingLabel();
        NSFont *font = r.suggestion ? italic : plain;
        NSMutableAttributedString *s = [[NSMutableAttributedString alloc] initWithString:ADIFString(r.text)
                                                                              attributes:@{NSFontAttributeName : font, NSForegroundColorAttributeName : textColour}];
        if (script)
            for (NSTextCheckingResult *m in [gap matchesInString:s.string options:0 range:NSMakeRange(0, s.length)])
                [s addAttribute:NSForegroundColorAttributeName value:theme::warning() range:m.range];
        t.attributedStringValue = s;
        t.maximumNumberOfLines = script ? 0 : 3;
        t.toolTip = r.why.empty() ? nil : ADIFString(r.why);
        t.identifier = named(@"row");
        t.accessibilityLabel = r.suggestion ? TF(@"Suggestion: {text}", @{@"text" : t.stringValue}) : script ? [NSString stringWithFormat:@"%@: %@", ADIFString(r.title), t.stringValue] : nil;
        NSView *lines = t;
        if (script) {  // its name over it
            NSTextField *name = [NSTextField labelWithString:ADIFString(r.title)];
            name.font = caption;
            name.textColor = names;
            name.identifier = named(@"name");
            name.lineBreakMode = NSLineBreakByTruncatingTail;
            [name setContentCompressionResistancePriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
            NSView *top = name;
            if (_layoutStyle != 0) {  // cards and the status display: its links on its name's line, its words under both, the line's width
                NSStackView *nameLine = [NSStackView stackViewWithViews:[@[ name ] arrayByAddingObjectsFromArray:links]];
                nameLine.spacing = 6;
                nameLine.alignment = NSLayoutAttributeFirstBaseline;
                for (NSUInteger k = 0; k + 1 < links.count; ++k) [nameLine setCustomSpacing:10 afterView:links[k]];
                [name setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];  // the room is the name's, the links at the end
                [links removeAllObjects];
                top = nameLine;
            }
            NSStackView *both = [NSStackView stackViewWithViews:@[ top, t ]];
            both.orientation = NSUserInterfaceLayoutOrientationVertical;
            both.alignment = NSLayoutAttributeLeading;
            both.spacing = 2;
            // as wide as the line lets it: the text wraps there
            [both setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
            [both setHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
            [both setContentCompressionResistancePriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
            [t.widthAnchor constraintEqualToAnchor:both.widthAnchor].active = YES;
            if (top != name) [top.widthAnchor constraintEqualToAnchor:both.widthAnchor].active = YES;
            lines = both;
        }
        NSString *symbol = r.symbol ?: (r.suggestion ? @"bubble.left" : script ? @"text.quote" : @"circle.fill");
        NSColor *symbolTint = r.suggestion ? quiet
                              : script     ? accent
                              : r.severity == 1 || r.severity == 2 ? theme::severity(r.severity)
                              : display    ? lit
                                           : theme::severity(3);
        [t setContentCompressionResistancePriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
        [t setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
        NSMutableArray<NSView *> *parts = [NSMutableArray arrayWithObjects:symbolView(symbol, symbolTint), lines, nil];
        [parts addObjectsFromArray:links];
        NSStackView *line = [NSStackView stackViewWithViews:parts];
        line.spacing = 6;
        line.alignment = NSLayoutAttributeFirstBaseline;
        for (NSUInteger k = 0; k + 1 < links.count; ++k) [line setCustomSpacing:10 afterView:links[k]];  // each link's own label is wider than it
        if (cards) fullWidth([[ADIFAidCard alloc] initWithContent:line colour:_tint ?: NSColor.labelColor]);  // a card of its own
        else fullWidth(line);
    }
}

- (void)aidPressed:(NSButton *)sender {
    // <prefix>.<action>[.<row>]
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
