// The tool pane: see ToolPane.h.
#import "UI/ToolPane.h"
#import "UI/Theme.h"
#import "UI/WrapRow.h"

#include <algorithm>
#include <cmath>

#import "Foundation/L10n.h"

// The label column's most: a longer label is a sentence, and goes on with its controls across both columns.
static const CGFloat kFormLabelMost = 220;

@implementation ADIFToolPane {
    NSTextField *_target, *_headline, *_status;
    NSLayoutConstraint *_targetTop, *_targetGap, *_targetHeight;
    NSStackView *_options;
    NSGridView *_form;                          // the aligned form's grid (alignsOptions), made with its first row
    NSMapTable<NSView *, NSGridRow *> *_formRows;  // each row's controls (the view addOptionRow returns) and its row of the grid
    ADIFWrapRow *_bottom;
    NSScrollView *_scroll;  // the table's, showing the table, the text report or a view of your own
    NSTextView *_textView;
    NSMutableArray *_actions;       // button blocks, by tag
}

- (instancetype)initWithSize:(NSSize)size headline:(BOOL)headline {
    if (!(self = [super initWithNibName:nil bundle:nil])) return nil;
    _actions = [NSMutableArray array];
    NSView *root = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, size.width, size.height)];  // as a window's own content view
    self.view = root;

    _target = [NSTextField labelWithString:@""];
    _target.textColor = theme::faint();
    _target.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [_target setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                      forOrientation:NSLayoutConstraintOrientationHorizontal];

    _options = [[NSStackView alloc] initWithFrame:NSZeroRect];
    _options.orientation = NSUserInterfaceLayoutOrientationVertical;
    _options.alignment = NSLayoutAttributeLeading;
    _options.spacing = 8;

    if (headline) {
        _headline = [NSTextField wrappingLabelWithString:@""];
        _headline.font = theme::title2(NSFontWeightBold);
        _headline.maximumNumberOfLines = 2;
        [_headline setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                            forOrientation:NSLayoutConstraintOrientationHorizontal];
    }
    _status = [NSTextField wrappingLabelWithString:@""];
    _status.maximumNumberOfLines = 4;
    [_status setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
                                      forOrientation:NSLayoutConstraintOrientationHorizontal];

    _table = [[ADIFRecordsTable alloc] init];
    _scroll = _table.view;

    _bottom = [ADIFWrapRow buttonRow];
    NSButton *close = [NSButton buttonWithTitle:T(@"Close") target:self action:@selector(closePressed:)];
    close.keyEquivalent = @"\033";
    [_bottom addTrailing:close];

    NSMutableArray<NSView *> *views = [NSMutableArray arrayWithObjects:_target, _options, nil];
    if (_headline) [views addObject:_headline];
    [views addObjectsFromArray:@[ _status, _scroll, _bottom ]];
    for (NSView *v in views) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [root addSubview:v];
    }
    const CGFloat m = kADIFMargin;
    NSMutableArray *c = [NSMutableArray array];
    NSView *above = nil;
    for (NSView *v in views) {
        [c addObject:[v.leadingAnchor constraintEqualToAnchor:root.leadingAnchor constant:m]];
        [c addObject:[v.trailingAnchor constraintEqualToAnchor:root.trailingAnchor constant:-m]];
        if (v == _target) {
            _targetTop = [v.topAnchor constraintEqualToAnchor:root.topAnchor constant:m];
            [c addObject:_targetTop];
        } else if (above == _target) {
            _targetGap = [v.topAnchor constraintEqualToAnchor:above.bottomAnchor constant:10];
            [c addObject:_targetGap];
        } else {
            [c addObject:above ? [v.topAnchor constraintEqualToAnchor:above.bottomAnchor constant:v == _scroll ? 6 : 10]
                              : [v.topAnchor constraintEqualToAnchor:root.topAnchor constant:m]];
        }
        above = v;
    }
    _targetHeight = [_target.heightAnchor constraintEqualToConstant:0];
    [c addObject:_targetHeight];
    [c addObject:[_bottom.bottomAnchor constraintEqualToAnchor:root.bottomAnchor constant:-m]];
    [c addObject:[_scroll.heightAnchor constraintGreaterThanOrEqualToConstant:120]];
    [NSLayoutConstraint activateConstraints:c];
    return self;
}

- (void)setTarget:(NSString *)text {
    _target.stringValue = text ?: @"";
    BOOL empty = _target.stringValue.length == 0;
    _target.hidden = empty;
    _targetTop.constant = empty ? 0 : kADIFMargin;
    _targetGap.constant = empty ? 0 : 10;
    _targetHeight.active = empty;
}

- (NSView *)addOptionRow:(NSArray<NSView *> *)views {
    if (_alignsOptions) return [self addFormRow:views];
    ADIFWrapRow *row = [ADIFWrapRow buttonRow];
    row.spacing = 6;
    for (NSView *v in views) [row addLeading:v];
    [_options addArrangedSubview:row];
    [row.widthAnchor constraintEqualToAnchor:_options.widthAnchor].active = YES;
    return row;
}

#pragma mark - The aligned form

// Whether `v`, first in a row with controls after it, is the row's label: a label, or a checkbox titled as one ("Sort the records by:").
static BOOL isRowLabel(NSView *v) {
    if ([v isKindOfClass:NSTextField.class]) {
        NSTextField *f = (NSTextField *)v;
        return !f.editable && !f.bezeled && !f.drawsBackground;
    }
    if ([v isKindOfClass:NSButton.class]) {  // a push button's title never ends in a colon; a checkbox's does when it reads as a label
        NSString *title = [((NSButton *)v).title stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        return [title hasSuffix:@":"] || [title hasSuffix:@"\uFF1A"];  // a full-width colon in Japanese
    }
    return NO;
}

- (NSView *)addFormRow:(NSArray<NSView *> *)views {
    if (!_form) {
        _form = [NSGridView gridViewWithNumberOfColumns:2 rows:0];
        _form.rowSpacing = _options.spacing;
        _form.columnSpacing = theme::kSpacing;
        _form.translatesAutoresizingMaskIntoConstraints = NO;
        [_form columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;
        [_form columnAtIndex:1].xPlacement = NSGridCellPlacementFill;
        [_form columnAtIndex:0].width = 0;
        [_form columnAtIndex:0].hidden = YES;  // until a row has a label: a form of controls alone starts at the margin
        _form.yPlacement = NSGridCellPlacementTop;
        _formRows = [NSMapTable weakToStrongObjectsMapTable];
        [_options addArrangedSubview:_form];
        [_form.widthAnchor constraintEqualToAnchor:_options.widthAnchor].active = YES;
    }
    NSView *label = views.count > 1 && isRowLabel(views.firstObject) ? views.firstObject : nil;
    BOOL sentence = label && label.fittingSize.width > kFormLabelMost;
    ADIFWrapRow *controls = [ADIFWrapRow buttonRow];
    controls.spacing = 6;
    for (NSView *v in views)
        if (v != label || sentence) [controls addLeading:v];
    NSGridRow *row;
    if (label && !sentence) {
        label.translatesAutoresizingMaskIntoConstraints = NO;
        row = [_form addRowWithViews:@[ label, controls ]];
        // The label level with its first control, not on the row's top. Centred on a one-line control, as ADIFWrapRow centres the
        // labels within the row (a combo box's first baseline is not its text's: on it, the label sat 3 points high); on the first
        // baseline of a taller one, so the label stays by its first line.
        NSGridCell *cell = [row cellAtIndex:0];
        cell.yPlacement = NSGridCellPlacementNone;
        NSView *first = views[1];
        CGFloat height = first.intrinsicContentSize.height;
        BOOL oneLine = height > 0 && height <= 2 * label.intrinsicContentSize.height;
        cell.customPlacementConstraints = @[ oneLine ? [label.centerYAnchor constraintEqualToAnchor:first.centerYAnchor]
                                                     : [label.firstBaselineAnchor constraintEqualToAnchor:first.firstBaselineAnchor] ];
        [label setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
        [_form columnAtIndex:0].width = std::max([_form columnAtIndex:0].width, std::ceil(label.fittingSize.width));
        [_form columnAtIndex:0].hidden = NO;
    } else if (sentence) {
        // Merged cells keep only "the top-leading" one's view (NSGridView.h), so the controls go first; filled across both columns,
        // not placed as the label column's cells are.
        row = [_form addRowWithViews:@[ controls, NSGridCell.emptyContentView ]];
        [row mergeCellsInRange:NSMakeRange(0, 2)];
        [row cellAtIndex:0].xPlacement = NSGridCellPlacementFill;
    } else {
        row = [_form addRowWithViews:@[ NSGridCell.emptyContentView, controls ]];
    }
    [_formRows setObject:row forKey:controls];
    [controls addObserver:self forKeyPath:@"hidden" options:0 context:(__bridge void *)_formRows];
    return controls;
}

// A row's controls hidden or shown (the view addOptionRow returned): its row of the grid with it, its label too.
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context != (__bridge void *)_formRows) return [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
    NSGridRow *row = [_formRows objectForKey:object];
    BOOL hidden = ((NSView *)object).hidden;
    if (row && row.hidden != hidden) row.hidden = hidden;
}

- (void)dealloc {
    for (NSView *controls in _formRows.keyEnumerator) [controls removeObserver:self forKeyPath:@"hidden" context:(__bridge void *)_formRows];
}

- (NSButton *)addButton:(NSString *)title trailing:(BOOL)trailing action:(void (^)(void))action {
    NSButton *b = [NSButton buttonWithTitle:T(title) target:self action:@selector(buttonPressed:)];
    b.tag = (NSInteger)_actions.count;
    [_actions addObject:action ? [action copy] : [NSNull null]];
    if (trailing) [_bottom addTrailing:b];  // after Close: rightmost
    else [_bottom addLeading:b];
    return b;
}

- (void)setDefaultButton:(NSButton *)button {
    for (NSView *v in _bottom.items)
        if ([v isKindOfClass:NSButton.class] && [((NSButton *)v).keyEquivalent isEqualToString:@"\r"])
            ((NSButton *)v).keyEquivalent = @"";
    button.keyEquivalent = @"\r";
}

- (void)buttonPressed:(NSButton *)sender {
    if (sender.tag < 0 || sender.tag >= (NSInteger)_actions.count) return;
    id block = _actions[(NSUInteger)sender.tag];
    if (block != [NSNull null]) ((void (^)(void))block)();
}

- (void)setHeadline:(NSString *)text severity:(int)severity {
    _headline.stringValue = T(text);
    _headline.textColor = ADIFSeverityColor(severity);
}

- (void)setStatus:(NSString *)text severity:(int)severity {
    _status.stringValue = T(text);
    _status.textColor = severity < 0 ? theme::faint() : ADIFSeverityColor(severity);
}

- (void)setNotWritten:(NSString *)text {
    [self setStatus:text severity:2];
    [self announce:text];
}

- (void)announce:(NSString *)text {
    if (NSWindow *window = self.view.window)
        NSAccessibilityPostNotificationWithUserInfo(
            window, NSAccessibilityAnnouncementRequestedNotification,
            @{NSAccessibilityAnnouncementKey : text, NSAccessibilityPriorityKey : @(NSAccessibilityPriorityHigh)});
}

// ── Text report ─────────────────────────────────────────────────────────────

- (void)setText:(NSString *)text {
    if (!_textView) {
        _textView = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)];
        _textView.editable = NO;
        _textView.selectable = YES;
        _textView.richText = NO;
        _textView.font = theme::monospaced(theme::callout());
        _textView.textContainerInset = NSMakeSize(6, 6);
        _textView.verticallyResizable = YES;
        _textView.horizontallyResizable = NO;
        _textView.autoresizingMask = NSViewWidthSizable;
        _textView.textContainer.widthTracksTextView = YES;
    }
    _scroll.documentView = _textView;
    _textView.string = text ?: @"";
    _textView.textColor = NSColor.textColor;
}

- (NSString *)text {
    return _textView.string ?: @"";
}

- (void)setDocumentView:(NSView *)view {
    view.frame = NSMakeRect(0, 0, NSWidth(_scroll.contentView.bounds), NSHeight(view.frame));
    view.autoresizingMask = NSViewWidthSizable;
    _scroll.documentView = view;
}

- (void)closePressed:(id)sender {
    if (self.onClosePressed) return self.onClosePressed();
    NSWindow *window = self.view.window;
    if (NSWindow *parent = window.sheetParent) [parent endSheet:window];  // shown on a sheet (TQSL Certificate)
    else [window performClose:nil];
}

@end
