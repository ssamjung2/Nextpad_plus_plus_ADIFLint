// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The control factories: see Controls.h. Its parts: the labels, fields and pop-ups; the blocks controls run (a shared target kept
// by the control); suggesting as you type (a combo box's data source); the wrapping checkbox; and ui::'s buttons and headings.
#import "UI/Controls.h"
#import "Foundation/Observe.h"
#import "UI/Theme.h"
#import "Foundation/L10n.h"
#import "UI/Pills.h"

#import <objc/runtime.h>

static char kSuggestKey;  // a combo box's ADIFSuggestSource

#include <cmath>

#pragma mark - Labels, fields and pop-ups

// The helpers below show their text in the user's language (L10n.h); a text the tables don't have (a call, a file name) shows as
// it is.
NSTextField *ADIFLabel(NSString *text) { return [NSTextField labelWithString:T(text)]; }

// ADIFWrappingLabel's: its wrapping width follows its frame's, so it never asks for more than it is given.
@interface ADIFWrapLabel : NSTextField
@end
@implementation ADIFWrapLabel
- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    const CGFloat text = size.width - 4;  // its cell draws the text 2 points in at either side: measured wider, a last word is cut off
    if (text > 0 && std::fabs(self.preferredMaxLayoutWidth - text) >= 0.5) {
        self.preferredMaxLayoutWidth = text;
        [self invalidateIntrinsicContentSize];
    }
}
@end

NSTextField *ADIFWrappingLabel(void) {
    ADIFWrapLabel *f = [ADIFWrapLabel wrappingLabelWithString:@""];
    f.preferredMaxLayoutWidth = 120;  // until it is laid out: never more than a frame's least width
    [f setContentCompressionResistancePriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    [f setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    return f;
}

NSTextField *ADIFTextField(NSString *placeholder, CGFloat width) {
    NSTextField *f = [NSTextField textFieldWithString:@""];
    f.placeholderString = T(placeholder);
    [f.widthAnchor constraintEqualToConstant:width].active = YES;
    return f;
}

NSPopUpButton *ADIFPopup(NSArray<NSString *> *items) {
    NSPopUpButton *p = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    for (NSString *item in items) [p addItemWithTitle:T(item)];
    return p;
}

NSButton *ADIFCheckbox(NSString *title, BOOL on) {
    NSButton *b = [NSButton checkboxWithTitle:T(title) target:nil action:nil];
    b.state = on ? NSControlStateValueOn : NSControlStateValueOff;
    return b;
}

NSComboBox *ADIFComboBox(NSArray<NSString *> *items, CGFloat width) {
    NSComboBox *c = [[NSComboBox alloc] initWithFrame:NSZeroRect];
    [c addItemsWithObjectValues:items];
    c.numberOfVisibleItems = 16;
    c.completes = YES;
    [c.widthAnchor constraintEqualToConstant:width].active = YES;
    return c;
}

#pragma mark - Blocks that controls run

// The target of a control, view or menu item that runs a block, associated with it so it lives as long as it does.
@interface ADIFBlockTarget : NSObject
@property(nonatomic, copy) void (^block)(void);
- (void)fire:(id)sender;
@end

@implementation ADIFBlockTarget
- (void)fire:(id)sender {
    if (self.block) self.block();
}
@end

void ADIFOnAction(NSControl *control, void (^block)(void)) {
    static char kKey;
    ADIFBlockTarget *t = [[ADIFBlockTarget alloc] init];
    t.block = block;
    objc_setAssociatedObject(control, &kKey, t, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    control.target = t;
    control.action = @selector(fire:);
}

void ADIFOnClick(NSView *view, void (^block)(void)) {
    static char kKey;
    ADIFBlockTarget *t = [[ADIFBlockTarget alloc] init];
    t.block = block;
    objc_setAssociatedObject(view, &kKey, t, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [view addGestureRecognizer:[[NSClickGestureRecognizer alloc] initWithTarget:t action:@selector(fire:)]];
}

void ADIFBlockMenuItem(NSMenuItem *item, void (^block)(void)) {
    static char kKey;
    ADIFBlockTarget *t = [[ADIFBlockTarget alloc] init];
    t.block = block;
    objc_setAssociatedObject(item, &kKey, t, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    item.target = t;
    item.action = @selector(fire:);
}

#pragma mark - Suggesting as you type

// ADIFSuggestAsYouType: the list behind a combo box, asked again as the text changes.
@interface ADIFSuggestSource : NSObject <NSComboBoxDataSource>
@property(nonatomic, copy) ADIFSuggestBlock suggest;
@property(nonatomic, weak) NSComboBox *box;
@property(nonatomic, copy) NSArray<NSArray<NSString *> *> *items;
@property(nonatomic, copy) NSString *head;  // what came before the part the items are for
@end

@implementation ADIFSuggestSource

// The text before the part being typed ("US-1234," for "US-1234,yell"), and that part.
- (NSString *)headOf:(NSString *)text {
    NSRange comma = [text rangeOfString:@"," options:NSBackwardsSearch];
    return comma.location == NSNotFound ? @"" : [text substringToIndex:comma.location + 1];
}

- (NSString *)partOf:(NSString *)text {
    return [[text substringFromIndex:[self headOf:text].length] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
}

- (void)refresh {
    self.head = [self headOf:self.box.stringValue];
    self.items = self.suggest ? self.suggest([self partOf:self.box.stringValue]) ?: @[] : @[];
    [self.box reloadData];
}

- (NSInteger)numberOfItemsInComboBox:(NSComboBox *)box {
    return (NSInteger)self.items.count;
}

- (id)comboBox:(NSComboBox *)box objectValueForItemAtIndex:(NSInteger)index {
    return index >= 0 && index < (NSInteger)self.items.count ? self.items[(NSUInteger)index][1] : @"";
}

- (NSUInteger)comboBox:(NSComboBox *)box indexOfItemWithStringValue:(NSString *)string {
    for (NSUInteger i = 0; i < self.items.count; ++i)
        if ([self.items[i][1] isEqualToString:string]) return i;
    return NSNotFound;
}

// Typing the start of a value: the rest of it, selected, as a combo box completes.
- (NSString *)comboBox:(NSComboBox *)box completedString:(NSString *)string {
    NSString *part = [self partOf:string];
    if (part.length < 2) return nil;
    for (NSArray<NSString *> *item in self.items)
        if ([item[0] rangeOfString:part options:NSCaseInsensitiveSearch | NSAnchoredSearch].location == 0)
            return [[self headOf:string] stringByAppendingString:item[0]];
    return nil;
}

// A listed one chosen: its value in place of the part being typed.
- (void)chose {
    NSInteger i = self.box.indexOfSelectedItem;
    if (i < 0 || i >= (NSInteger)self.items.count) return;
    NSString *head = self.head ?: @"";  // the box shows the chosen item's text by now; ADIF lists have no spaces
    NSString *value = self.items[(NSUInteger)i][0];
    dispatch_async(dispatch_get_main_queue(), ^{  // after the combo box puts the shown text in
        NSComboBox *b = self.box;
        b.stringValue = [head stringByAppendingString:value];
        [[NSNotificationCenter defaultCenter] postNotificationName:NSControlTextDidChangeNotification object:b];
        if (b.target && b.action) [b sendAction:b.action to:b.target];
    });
}

@end

void ADIFSuggestAsYouType(NSComboBox *box, ADIFSuggestBlock suggest) {
    ADIFSuggestSource *source = [ADIFSuggestSource new];
    source.suggest = suggest;
    source.box = box;
    source.items = @[];
    box.usesDataSource = YES;
    box.dataSource = source;
    box.completes = YES;
    box.numberOfVisibleItems = 12;
    objc_setAssociatedObject(box, &kSuggestKey, source, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak ADIFSuggestSource *weak = source;
    ui::observe(NSControlTextDidChangeNotification, box, source, ^(NSNotification *) { [weak refresh]; });  // removed with the source
    ui::observe(NSComboBoxWillPopUpNotification, box, source, ^(NSNotification *) { [weak refresh]; });
    ui::observe(NSComboBoxSelectionDidChangeNotification, box, source, ^(NSNotification *) { [weak chose]; });
}

#pragma mark - The wrapping checkbox

@implementation ADIFWrappingCheckbox {
    CGFloat _laidOutWidth;
}

+ (instancetype)boxWithTitle:(NSString *)title target:(id)target action:(SEL)action {
    ADIFWrappingCheckbox *b = [[ADIFWrappingCheckbox alloc] initWithFrame:NSZeroRect];
    [b setButtonType:NSButtonTypeSwitch];
    b.title = T(title);
    b.target = target;
    b.action = action;
    ((NSButtonCell *)b.cell).wraps = YES;
    b.cell.lineBreakMode = NSLineBreakByWordWrapping;
    b.cell.usesSingleLineMode = NO;
    [b setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    return b;
}

- (NSSize)intrinsicContentSize {
    CGFloat w = NSWidth(self.bounds);
    if (w < 40) return [super intrinsicContentSize];  // not laid out yet: one line
    return NSMakeSize(NSViewNoIntrinsicMetric, std::ceil([self.cell cellSizeForBounds:NSMakeRect(0, 0, w, 10000)].height));
}

- (void)layout {
    [super layout];
    if (NSWidth(self.bounds) != _laidOutWidth) {
        _laidOutWidth = NSWidth(self.bounds);
        [self invalidateIntrinsicContentSize];
    }
}

@end

#pragma mark - Buttons and headings

namespace ui {

NSButton *smallButton(NSString *title, NSString *tip, void (^action)(void)) {
    NSButton *b = [NSButton buttonWithTitle:T(title) target:nil action:nil];
    b.toolTip = T(tip);
    ADIFOnAction(b, action);
    return b;
}

NSPopUpButton *pullDown(NSString *title, NSString *tip) {
    NSPopUpButton *p = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES];
    [p addItemWithTitle:T(title)];
    p.toolTip = T(tip);
    return p;
}

NSButton *symbolButton(NSString *symbol, NSString *fallback, NSString *tip, id target, SEL action) {
    NSImage *image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:tip];
    NSButton *b = image ? [NSButton buttonWithImage:image target:target action:action]
                        : [NSButton buttonWithTitle:fallback target:target action:action];
    b.bezelStyle = NSBezelStyleRecessed;
    b.toolTip = tip;
    b.translatesAutoresizingMaskIntoConstraints = NO;
    return b;
}

NSTextField *heading(NSString *text) {
    NSTextField *t = [NSTextField labelWithString:T(text)];
    t.font = theme::headline();
    return t;
}

NSTextField *wrapping(NSString *text, NSFont *font, NSColor *color) {
    NSTextField *t = text.length ? [NSTextField wrappingLabelWithString:T(text)] : [ADIFStatusLine wrappingLabelWithString:@""];
    t.hidden = text.length == 0;
    t.font = font;
    t.textColor = color;
    [t setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    return t;
}

NSTextField *syncHeading(NSString *text) {
    NSTextField *l = [NSTextField labelWithString:T(text).uppercaseString];
    l.font = theme::small(NSFontWeightSemibold);
    l.textColor = theme::faint();
    return l;
}

NSMenuItem *menuHeading(NSString *title) {
    if (@available(macOS 14.0, *)) return [NSMenuItem sectionHeaderWithTitle:title];
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:nil keyEquivalent:@""];
    item.enabled = NO;  // an auto-enabling menu disables an item with no action as well
    return item;
}

}  // namespace ui
