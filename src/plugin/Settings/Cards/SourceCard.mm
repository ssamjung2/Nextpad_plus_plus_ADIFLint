// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// A spot source's card, which applications, Database's logbooks and Sync's pipelines use too: see SettingsCards.h. Its parts: the
// card's heading and body, opening, VoiceOver, and its gap while dragged.
#import "Settings/SettingsInternal.h"

#import "UI/Theme.h"
#import "UI/Cards.h"
#import "UI/Controls.h"
#import "UI/WrapRow.h"
#import "Foundation/L10n.h"

using namespace settingsinternal;

#pragma mark - The card

@implementation ADIFSourceCard {
    ADIFCardLiftHeader *_header;
    ADIFCardGrip *_grip;
    NSTextField *_titleLabel;
    NSButton *_disclosure;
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
                       body:(NSArray<NSView *> *)bodyViews {
    self = [super initWithFrame:NSZeroRect];
    if (!self) return nil;
    _key = [key copy];
    _toggle = toggle;
    self.translatesAutoresizingMaskIntoConstraints = NO;
    // Its views' identifiers, under its page's: an application's (app.) under settings.apps, a logbook's (db.) under settings.db, a
    // Sync card's (sync.) under settings.sync, a spot source's under settings.spots.
    NSString *base = [key hasPrefix:@"app."]    ? @"settings.apps."
                     : [key hasPrefix:@"db."]   ? @"settings.db."
                     : [key hasPrefix:@"sync."] ? @"settings.sync."
                                                : @"settings.spots.";
    self.identifier = [base stringByAppendingFormat:@"card.%@", key];
    __weak ADIFSourceCard *card = self;

    _grip = [[ADIFCardGrip alloc] initWithFrame:NSZeroRect];
    _grip.image = [NSImage imageWithSystemSymbolName:@"line.3.horizontal" accessibilityDescription:nil] ?: [NSImage new];
    _grip.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:13 weight:NSFontWeightRegular];
    _grip.contentTintColor = theme::faint();
    _grip.toolTip = T(@"Drag to set the order");
    [_grip.widthAnchor constraintEqualToConstant:12].active = YES;
    NSImageView *icon = [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil] ?: [NSImage new]];
    icon.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:16 weight:NSFontWeightRegular];
    icon.contentTintColor = theme::faint();
    [icon.widthAnchor constraintEqualToConstant:22].active = YES;
    NSTextField *titleLabel = _titleLabel = [NSTextField labelWithString:title];
    titleLabel.font = [NSFont systemFontOfSize:NSFont.systemFontSize weight:NSFontWeightSemibold];
    titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    titleLabel.identifier = @"source.title";
    // The line under the name wraps rather than widen the card: the page fits Settings' one width.
    NSTextField *subtitleLabel = [NSTextField wrappingLabelWithString:subtitle ?: @""];
    subtitleLabel.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
    subtitleLabel.textColor = theme::faint();
    [subtitleLabel setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    subtitleLabel.hidden = subtitle.length == 0;
    NSStackView *titles = [NSStackView stackViewWithViews:@[ titleLabel, subtitleLabel ]];
    titles.orientation = NSUserInterfaceLayoutOrientationVertical;
    titles.alignment = NSLayoutAttributeLeading;
    titles.spacing = 1;
    titles.detachesHiddenViews = YES;
    [titles setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    _statePill = [ADIFStatusPill pill];
    _statePill.identifier = [base stringByAppendingFormat:@"state.%@", key];
    toggle.controlSize = NSControlSizeMini;  // Settings' switch: the mini size every switch in Settings is
    _disclosure = disclosureButton(self, @selector(toggleExpanded:), title);
    _disclosure.identifier = [base stringByAppendingFormat:@"disclosure.%@", key];

    _header = [[ADIFCardLiftHeader alloc] initWithFrame:NSZeroRect];
    _header.translatesAutoresizingMaskIntoConstraints = NO;
    _header.grip = _grip;
    _header.onClick = ^{ [card toggleExpanded:nil]; };
    _header.menuMaker = ^NSMenu * { return [ADIFCardColumn moveMenuFor:card]; };  // none for a card in a plain list (Database, Sync)
    _header.onDragBegin = ^(NSPoint windowPoint) { [ADIFCardColumn beginDragOf:card at:windowPoint]; };
    _header.onDragMove = ^(NSEvent *event) { [ADIFCardColumn dragOf:card event:event]; };
    _header.onDragEnd = ^{ [ADIFCardColumn endDragOf:card]; };
    NSStackView *head = [[NSStackView alloc] initWithFrame:NSZeroRect];
    head.translatesAutoresizingMaskIntoConstraints = NO;
    head.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    head.alignment = NSLayoutAttributeCenterY;
    head.spacing = 8;
    head.detachesHiddenViews = YES;
    // The disclosure triangle at the leading edge (HIG, Disclosure controls), the handle at the far end, as the Map's cards have it.
    [head addView:_disclosure inGravity:NSStackViewGravityLeading];
    [head addView:icon inGravity:NSStackViewGravityLeading];
    [head addView:titles inGravity:NSStackViewGravityLeading];
    [head addView:_statePill inGravity:NSStackViewGravityTrailing];  // On or Off shows here while the card is closed: its pill
    [head addView:_grip inGravity:NSStackViewGravityTrailing];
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
    // Its switch, when it has one, is its body's first row (one setting a row, the Settings plan's section 5; not in the heading, whose
    // pill says Off while it is off), named as the card, what it is and does under it and the details behind the i; VoiceOver names the
    // switch by the row, the card's title. A card with no switch (a logbook's, a pipeline's part) opens to what it is.
    NSView *aboutView = toggle           ? settingRow(title, about, details, @[ toggle ])
                        : details.length ? explainedLabel(aboutLabel, details, title)
                                         : aboutLabel;
    _statusLine = wrapping(@"", theme::small(), theme::faint());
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
        // A push button keeps its own size, at the trailing edge (Settings' button rows trail); the rest fill the card.
        bool push = [part isKindOfClass:NSButton.class] && ![part isKindOfClass:ADIFWrappingCheckbox.class] &&
                    ![part isKindOfClass:NSPopUpButton.class];
        NSView *v = push ? trailingButtons(@[ part ]) : part;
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
    setDisclosed(_disclosure, expanded);
}

- (void)toggleExpanded:(id)sender {
    [self setExpanded:!_expanded];
}

// For VoiceOver the card is one thing, named by its title, with its moves in the list as its actions (only those it can make now:
// none in a plain list) and the keys that make them as its help; its heading, pills and settings are inside it.
- (BOOL)isAccessibilityElement {
    return YES;
}
- (NSAccessibilityRole)accessibilityRole {
    return NSAccessibilityGroupRole;
}
- (NSString *)accessibilityLabel {
    return _titleLabel.stringValue;
}
- (NSArray<NSAccessibilityCustomAction *> *)accessibilityCustomActions {
    return [ADIFCardColumn moveActionsFor:self];
}
- (NSString *)accessibilityHelp {
    return [ADIFCardColumn moveActionsFor:self].count ? T(@"Option-Up Arrow and Option-Down Arrow move this card") : nil;
}

// While dragged, its place in the list: a gap with a dashed edge, its contents transparent rather than hidden, as an account card's
// (AccountCard.mm says why).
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
