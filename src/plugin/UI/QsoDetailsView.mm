// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// QSO Details' content: see QsoDetailsView.h. Its parts: the column, its headings and marked lines, and show: filling it (with the
// line naming a chosen QSO first).
#import "UI/QsoDetailsView.h"

#import "Services/ChosenQso.h"

#import "Foundation/L10n.h"
#import "Foundation/Observe.h"
#import "UI/Theme.h"
#import "Foundation/Strings.h"
#import "UI/Controls.h"

#include <string>

@implementation ADIFQsoDetailsView {
    NSStackView *_stack;
}

- (BOOL)isFlipped { return YES; }

- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _stack = [[NSStackView alloc] initWithFrame:NSZeroRect];
    _stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    _stack.alignment = NSLayoutAttributeLeading;
    _stack.spacing = 6;
    _stack.edgeInsets = NSEdgeInsetsMake(10, theme::kMargin, 12, theme::kMargin);
    _stack.translatesAutoresizingMaskIntoConstraints = NO;
    _stack.identifier = @"qsodetails.stack";
    [self addSubview:_stack];
    [NSLayoutConstraint activateConstraints:@[
        [_stack.topAnchor constraintEqualToAnchor:self.topAnchor], [_stack.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [_stack.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [_stack.bottomAnchor constraintLessThanOrEqualToAnchor:self.bottomAnchor],
    ]];
    [self refresh];
    __weak ADIFQsoDetailsView *me = self;  // worked out again (New QSO, its lookup): shown
    ui::observe(ADIFCurrentQsoChangedNotification, nil, self, ^(NSNotification *note) {
        if (currentqso::partOf(note) == currentqso::Part::Details) [me refresh];
    });
    ui::observe(ADIFChosenQsoChangedNotification, nil, self, ^(NSNotification *) { [me refresh]; });
    return self;
}

- (void)setChosenOnly:(BOOL)chosenOnly {
    _chosenOnly = chosenOnly;
    [self refresh];
}

// A QSO chosen in the Log Table, else New QSO's contact (the Logbook's: a hint).
- (void)refresh {
    if (chosenqso::chosen().empty() && _chosenOnly) {
        for (NSView *v in [_stack.arrangedSubviews copy]) [v removeFromSuperview];
        NSTextField *hint = [self text:tr("Choose a row: its QSO shows here in full, who it was and why it was worth having, with "
                                          "every field to edit.")
                                  font:theme::small()
                                colour:theme::faint()];
        hint.identifier = @"qsodetails.hint";
        return [self addFull:hint];
    }
    if (chosenqso::chosen().empty()) return [self show:currentqso::details()];
    [self show:chosenqso::details()];
    NSTextField *heading = [self text:chosenqso::heading() font:theme::small(NSFontWeightSemibold) colour:NSColor.labelColor];
    heading.identifier = @"qsodetails.chosen";
    NSButton *back = [NSButton buttonWithTitle:T(@"Back to New QSO") target:self action:@selector(backPressed:)];
    back.controlSize = NSControlSizeSmall;
    back.font = theme::small();
    back.identifier = @"qsodetails.back";
    back.toolTip = T(@"Show the contact in New QSO again (typing a new one does too)");
    [back setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    [back setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSStackView *line = [NSStackView stackViewWithViews:_chosenOnly ? @[ heading ] : @[ heading, back ]];
    line.alignment = NSLayoutAttributeFirstBaseline;
    line.spacing = 8;
    [_stack insertArrangedSubview:line atIndex:0];
    [line.widthAnchor constraintEqualToAnchor:_stack.widthAnchor constant:-2 * theme::kMargin].active = YES;
    [_stack setCustomSpacing:10 afterView:line];
}

- (void)backPressed:(id)sender {
    chosenqso::clear();
}

// A view the column's width (less its margins), so text in it wraps there.
- (void)addFull:(NSView *)v {
    [_stack addArrangedSubview:v];
    [v.widthAnchor constraintEqualToAnchor:_stack.widthAnchor constant:-2 * theme::kMargin].active = YES;
}

- (NSTextField *)text:(const std::string &)text font:(NSFont *)font colour:(NSColor *)colour {
    NSTextField *t = ADIFWrappingLabel();
    t.stringValue = ADIFString(text);
    t.font = font;
    t.textColor = colour;
    t.selectable = YES;
    return t;
}

- (void)heading:(NSString *)title {
    NSTextField *h = [NSTextField labelWithString:[T(title) uppercaseString]];
    h.font = theme::footnote(NSFontWeightSemibold);
    h.textColor = theme::faint();
    [_stack addArrangedSubview:h];
    [_stack setCustomSpacing:3 afterView:h];
    if (_stack.arrangedSubviews.count > 1) [_stack setCustomSpacing:12 afterView:_stack.arrangedSubviews[_stack.arrangedSubviews.count - 2]];
}

// Each reason's mark and colour: Theme.h's, as the Map's selected panel uses for the same reason.
static NSString *reasonSymbol(int kind, NSColor **colour) {
    NSString *symbol = theme::interestSymbol(kind);
    *colour = theme::markColour(symbol);
    return symbol;
}

// A line with its mark before it.
- (void)mark:(NSString *)symbol colour:(NSColor *)colour text:(const std::string &)text identifier:(NSString *)identifier {
    NSImageView *mark = [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil] ?: [NSImage new]];
    mark.contentTintColor = colour;
    mark.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:12 weight:NSFontWeightSemibold];
    [mark setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    [mark.widthAnchor constraintEqualToConstant:16].active = YES;
    NSTextField *line = [self text:text font:theme::small() colour:NSColor.labelColor];
    NSStackView *row = [NSStackView stackViewWithViews:@[ mark, line ]];
    row.alignment = NSLayoutAttributeFirstBaseline;
    row.spacing = 6;
    row.identifier = identifier;
    [self addFull:row];
}

- (void)show:(const currentqso::Details &)d {
    for (NSView *v in [_stack.arrangedSubviews copy]) [v removeFromSuperview];
    NSFont *small = theme::small();
    if (d.call.empty()) {
        NSTextField *hint = [self text:tr("Type a call in New QSO: who it is, where, and why the contact is worth having show here, "
                                          "with your QSOs with it.")
                                  font:small
                                colour:theme::faint()];
        hint.identifier = @"qsodetails.hint";
        [self addFull:hint];
        return;
    }
    // Who: the call large, the operator beside it; where under them.
    NSTextField *call = [NSTextField labelWithString:ADIFString(d.call)];
    call.font = theme::monospaced(theme::title1(NSFontWeightBold));
    call.identifier = @"qsodetails.call";
    [call setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSTextField *who = [self text:d.who font:[NSFont systemFontOfSize:NSFont.systemFontSize weight:NSFontWeightMedium] colour:NSColor.labelColor];
    NSStackView *top = [NSStackView stackViewWithViews:@[ call, who ]];
    top.alignment = NSLayoutAttributeFirstBaseline;
    top.spacing = 10;
    [self addFull:top];
    if (!d.where.empty()) [self addFull:[self text:d.where font:small colour:theme::faint()]];
    if (d.logged) {  // the QSO just logged, held until the next call
        NSString *symbol = @"checkmark.circle.fill";
        [self mark:symbol colour:theme::markColour(symbol) text:tr("Logged") identifier:@"qsodetails.logged"];
    }

    if (!d.why.empty()) {
        [self heading:N(@"Why this contact")];
        for (const auto &[kind, text] : d.why) {
            NSColor *colour = nil;
            NSString *symbol = reasonSymbol(kind, &colour);
            [self mark:symbol colour:colour text:text identifier:[NSString stringWithFormat:@"qsodetails.why.%d", kind]];
        }
    }
    if (!d.facts.empty()) {
        [self heading:N(@"Lookup")];
        NSGridView *grid = [NSGridView gridViewWithNumberOfColumns:2 rows:0];
        grid.rowSpacing = 3;
        grid.columnSpacing = 8;
        grid.rowAlignment = NSGridRowAlignmentFirstBaseline;
        for (const auto &[label, value] : d.facts) {
            NSTextField *l = [NSTextField labelWithString:ADIFString(label)];
            l.font = small;
            l.textColor = theme::faint();
            [grid addRowWithViews:@[ l, [self text:value font:small colour:NSColor.labelColor] ]];
        }
        [grid columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;
        grid.identifier = @"qsodetails.facts";
        [self addFull:grid];
    }
    if (!d.qso.empty()) {
        [self heading:N(@"This QSO")];
        [self addFull:[self text:d.qso font:small colour:NSColor.labelColor]];
    }
    if (!d.history.empty()) {
        [self heading:N(@"Your QSOs with this call")];
        std::string lines;
        for (const std::string &h : d.history) lines += (lines.empty() ? "" : "\n") + h;
        NSTextField *list = [self text:lines font:theme::digits(NSFont.smallSystemFontSize, NSFontWeightRegular)
                                colour:NSColor.labelColor];
        list.identifier = @"qsodetails.history";
        [self addFull:list];
    }
}
@end
