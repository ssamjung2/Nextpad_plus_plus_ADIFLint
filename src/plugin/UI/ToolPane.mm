// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The tool pane: see ToolPane.h. Its parts: VoiceOver's announcements, the aligned form (an NSGridView), the tool pane's layout
// and its rows, buttons and lines, the text report, a panel's summary, help, filters and buttons, and closing.
#import "UI/ToolPane.h"
#import "UI/Pills.h"
#import "UI/Theme.h"
#import "UI/WrapRow.h"

#include <algorithm>
#include <cmath>

#import "Foundation/L10n.h"

#pragma mark - Announcements for VoiceOver

static NSString *gLastAnnounced;  // for the tests, which can't hear VoiceOver (+[ADIFToolPane lastAnnouncedForTests])

namespace ui {

void announce(NSString *text) {
    if (!text.length) return;
    gLastAnnounced = [text copy];
    // Posted for the application element, as AppKit asks of this notification (NSAccessibilityConstants.h).
    NSAccessibilityPostNotificationWithUserInfo(NSApp, NSAccessibilityAnnouncementRequestedNotification,
                                                @{NSAccessibilityAnnouncementKey : text,
                                                  NSAccessibilityPriorityKey : @(NSAccessibilityPriorityHigh)});
}

}  // namespace ui

// The label column's most: a longer label is a sentence, and goes on with its controls across both columns.
static const CGFloat kFormLabelMost = 220;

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

@implementation ADIFFormView {
    NSMapTable<NSView *, NSGridRow *> *_rows;  // each row's controls (the view addOptionRow returns) and its row of the grid
}

+ (instancetype)form {
    ADIFFormView *form = [self gridViewWithNumberOfColumns:2 rows:0];
    form.identifier = @"options.form";
    form.rowSpacing = 8;
    form.columnSpacing = theme::kSpacing;
    form.translatesAutoresizingMaskIntoConstraints = NO;
    [form columnAtIndex:0].xPlacement = NSGridCellPlacementTrailing;
    [form columnAtIndex:1].xPlacement = NSGridCellPlacementFill;
    [form columnAtIndex:0].width = 0;
    [form columnAtIndex:0].hidden = YES;  // until a row has a label: a form of controls alone starts at the margin
    form.yPlacement = NSGridCellPlacementTop;
    form->_rows = [NSMapTable weakToStrongObjectsMapTable];
    return form;
}

- (NSView *)addOptionRow:(NSArray<NSView *> *)views {
    NSView *label = views.count > 1 && isRowLabel(views.firstObject) ? views.firstObject : nil;
    BOOL sentence = label && label.fittingSize.width > kFormLabelMost;
    ADIFWrapRow *controls = [ADIFWrapRow buttonRow];
    controls.spacing = 6;
    for (NSView *v in views)
        if (v != label || sentence) [controls addLeading:v];
    NSGridRow *row;
    if (label && !sentence) {
        label.translatesAutoresizingMaskIntoConstraints = NO;
        row = [self addRowWithViews:@[ label, controls ]];
        // The label level with its first control, not on the row's top. Centred on a one-line control, as ADIFWrapRow centres the
        // labels within the row (a combo box's first baseline is not its text's: on it, the label would sit 3 points high); on the
        // first baseline of a taller one, so the label stays by its first line.
        NSGridCell *cell = [row cellAtIndex:0];
        cell.yPlacement = NSGridCellPlacementNone;
        NSView *first = views[1];
        CGFloat height = first.intrinsicContentSize.height;
        BOOL oneLine = height > 0 && height <= 2 * label.intrinsicContentSize.height;
        cell.customPlacementConstraints = @[ oneLine ? [label.centerYAnchor constraintEqualToAnchor:first.centerYAnchor]
                                                     : [label.firstBaselineAnchor constraintEqualToAnchor:first.firstBaselineAnchor] ];
        [label setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
        [self columnAtIndex:0].width = std::max([self columnAtIndex:0].width, std::ceil(label.fittingSize.width));
        [self columnAtIndex:0].hidden = NO;
    } else if (sentence) {
        // Merged cells keep only "the top-leading" one's view (NSGridView.h), so the controls go first; filled across both columns,
        // not placed as the label column's cells are.
        row = [self addRowWithViews:@[ controls, NSGridCell.emptyContentView ]];
        [row mergeCellsInRange:NSMakeRange(0, 2)];
        [row cellAtIndex:0].xPlacement = NSGridCellPlacementFill;
    } else {
        row = [self addRowWithViews:@[ NSGridCell.emptyContentView, controls ]];
    }
    [_rows setObject:row forKey:controls];
    [controls addObserver:self forKeyPath:@"hidden" options:0 context:(__bridge void *)_rows];
    return controls;
}

// A row's controls hidden or shown (the view addOptionRow returned): its row of the grid with it, its label too.
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context != (__bridge void *)_rows) return [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
    NSGridRow *row = [_rows objectForKey:object];
    BOOL hidden = ((NSView *)object).hidden;
    if (row && row.hidden != hidden) row.hidden = hidden;
}

- (void)dealloc {
    for (NSView *controls in _rows.keyEnumerator) [controls removeObserver:self forKeyPath:@"hidden" context:(__bridge void *)_rows];
}

@end

#pragma mark - The side column's edge

@interface ADIFToolPane ()
- (void)sideDraggedTo:(CGFloat)width done:(BOOL)done;
@end

// The side column's leading edge: dragged, the column wider or narrower; the pointer a resize arrow over it.
@interface ADIFSideEdge : NSView
@property(nonatomic, weak) ADIFToolPane *pane;
@end

@implementation ADIFSideEdge {
    CGFloat _startX, _startWidth;
}
- (void)resetCursorRects {
    [self addCursorRect:self.bounds cursor:NSCursor.resizeLeftRightCursor];
}
- (void)mouseDown:(NSEvent *)event {
    _startX = NSEvent.mouseLocation.x;
    _startWidth = NSWidth(self.pane.sideView.frame);  // as it is shown (a narrow pane narrows it)
}
- (void)mouseDragged:(NSEvent *)event {
    [self.pane sideDraggedTo:_startWidth + _startX - NSEvent.mouseLocation.x done:NO];
}
- (void)mouseUp:(NSEvent *)event {
    [self.pane sideDraggedTo:_startWidth + _startX - NSEvent.mouseLocation.x done:YES];
}
@end

#pragma mark - The tool pane

@implementation ADIFToolPane {
    NSTextField *_target, *_headline, *_status;
    NSLayoutConstraint *_targetTop, *_targetGap, *_targetHeight;
    NSStackView *_options;
    ADIFFormView *_form;  // the aligned form (alignsOptions), made with its first row
    ADIFWrapRow *_bottom;
    NSScrollView *_scroll;  // the table's, showing the table, the text report or a view of the caller's own
    NSTextView *_textView;
    NSMutableArray *_actions;       // button blocks, by tag
    // The table under the status line, or under what is above it while the line is empty; over the buttons, or the foot while
    // they are hidden. One of each pair active.
    NSLayoutConstraint *_scrollUnderStatus, *_scrollUnderAbove, *_scrollOverButtons, *_scrollOverFoot;
    NSString *_result;  // the status line's result or problem (setStatus:), shown in place of the summary
    int _resultSeverity;
    ADIFInfoButton *_help;
    NSButton *_filters;
    // The side column (sideView): the table's trailing edge at the pane's, or at the column's while it shows; the column's width and
    // the table's least, active while it shows.
    NSLayoutConstraint *_scrollTrailing, *_scrollToSide, *_sideWidthConstraint, *_scrollLeast;
    NSView *_sideEdge;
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

    _help = [ADIFInfoButton infoWithDetails:@""];
    _help.identifier = @"pane.help";
    _help.hidden = YES;
    NSImage *funnel = [NSImage imageWithSystemSymbolName:@"line.3.horizontal.decrease.circle" accessibilityDescription:nil];
    _filters = [NSButton buttonWithTitle:T(@"Filters") image:funnel target:self action:@selector(filtersPressed:)];
    [_filters setButtonType:NSButtonTypePushOnPushOff];
    _filters.imagePosition = NSImageLeading;
    _filters.identifier = @"pane.filters";
    _filters.toolTip = T(@"Show or hide the filters (the search stays); while they are hidden, the number says how many are on");
    _filters.hidden = YES;  // until it has rows to hide
    _filtersShown = _buttonsShown = YES;
    _filters.state = NSControlStateValueOn;
    _result = @"";

    _bottom = [ADIFWrapRow buttonRow];
    _closeButton = [NSButton buttonWithTitle:T(@"Close") target:self action:@selector(closePressed:)];
    _closeButton.keyEquivalent = @"\033";
    [_bottom addTrailing:_closeButton];

    NSMutableArray<NSView *> *views = [NSMutableArray arrayWithObjects:_target, _options, nil];
    if (_headline) [views addObject:_headline];
    [views addObjectsFromArray:@[ _status, _scroll, _bottom ]];
    for (NSView *v in views) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [root addSubview:v];
    }
    const CGFloat m = theme::kMargin;
    NSMutableArray *c = [NSMutableArray array];
    NSView *above = nil, *overStatus = nil;
    for (NSView *v in views) {
        [c addObject:[v.leadingAnchor constraintEqualToAnchor:root.leadingAnchor constant:m]];
        NSLayoutConstraint *trailing = [v.trailingAnchor constraintEqualToAnchor:root.trailingAnchor constant:-m];
        if (v == _scroll) _scrollTrailing = trailing;
        [c addObject:trailing];
        if (v == _target) {
            _targetTop = [v.topAnchor constraintEqualToAnchor:root.topAnchor constant:m];
            [c addObject:_targetTop];
        } else if (above == _target) {
            _targetGap = [v.topAnchor constraintEqualToAnchor:above.bottomAnchor constant:10];
            [c addObject:_targetGap];
        } else {
            NSLayoutConstraint *top = above ? [v.topAnchor constraintEqualToAnchor:above.bottomAnchor constant:v == _scroll ? 6 : 10]
                                            : [v.topAnchor constraintEqualToAnchor:root.topAnchor constant:m];
            if (v == _scroll) _scrollUnderStatus = top;
            else if (v == _bottom) _scrollOverButtons = top;
            else [c addObject:top];
        }
        if (v == _status) overStatus = above;
        above = v;
    }
    _scrollUnderAbove = [_scroll.topAnchor constraintEqualToAnchor:overStatus.bottomAnchor constant:10];
    _scrollOverFoot = [_scroll.bottomAnchor constraintEqualToAnchor:root.bottomAnchor constant:-m];
    [c addObject:_scrollOverButtons];
    _targetHeight = [_target.heightAnchor constraintEqualToConstant:0];
    [c addObject:_targetHeight];
    [c addObject:[_bottom.bottomAnchor constraintEqualToAnchor:root.bottomAnchor constant:-m]];
    [c addObject:[_scroll.heightAnchor constraintGreaterThanOrEqualToConstant:120]];
    [NSLayoutConstraint activateConstraints:c];
    [self showStatusLine];
    return self;
}

#pragma mark - The side column

- (void)dealloc {
    [_sideView removeObserver:self forKeyPath:@"hidden" context:(__bridge void *)_scroll];
}

- (void)setSideView:(NSView *)side {
    if (side == _sideView) return;
    [_sideView removeObserver:self forKeyPath:@"hidden" context:(__bridge void *)_scroll];
    [_sideView removeFromSuperview];
    [_sideEdge removeFromSuperview];
    _scrollToSide.active = NO;
    _scrollTrailing.active = YES;
    _sideView = side;
    if (!side) return;
    if (_sideWidth < 200) _sideWidth = 300;
    NSView *root = self.view;
    ADIFSideEdge *edge = [[ADIFSideEdge alloc] initWithFrame:NSZeroRect];
    edge.pane = self;
    _sideEdge = edge;
    for (NSView *v in @[ side, edge ]) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [root addSubview:v];
    }
    const CGFloat m = theme::kMargin;
    // The width required, as an inspector's: the pane (the window) is at least the table's least and the column wide, and a narrower
    // column (its edge dragged) lets it narrow further. Below required the column kept its least width beside the records table,
    // though no required constraint stood in the way (bv-19c, macOS 27.2; the cause not found).
    _sideWidthConstraint = [side.widthAnchor constraintEqualToConstant:_sideWidth];
    _scrollLeast = [_scroll.widthAnchor constraintGreaterThanOrEqualToConstant:320];
    _scrollToSide = [_scroll.trailingAnchor constraintEqualToAnchor:side.leadingAnchor constant:-10];
    [NSLayoutConstraint activateConstraints:@[
        [side.topAnchor constraintEqualToAnchor:_scroll.topAnchor], [side.bottomAnchor constraintEqualToAnchor:_scroll.bottomAnchor],
        [side.trailingAnchor constraintEqualToAnchor:root.trailingAnchor constant:-m],
        [edge.topAnchor constraintEqualToAnchor:side.topAnchor], [edge.bottomAnchor constraintEqualToAnchor:side.bottomAnchor],
        [edge.trailingAnchor constraintEqualToAnchor:side.leadingAnchor], [edge.widthAnchor constraintEqualToConstant:8],
    ]];
    [side addObserver:self forKeyPath:@"hidden" options:0 context:(__bridge void *)_scroll];
    [self placeSide];
}

- (void)setSideWidth:(CGFloat)width {
    _sideWidth = std::max<CGFloat>(200, width);
    _sideWidthConstraint.constant = _sideWidth;
}

// The table's edge at the column's while it shows, else at the pane's. Hidden, the column asks for no room (a frame narrower than
// it and the table's least holds the table alone).
- (void)placeSide {
    const BOOL shown = _sideView && !_sideView.hidden;
    _sideEdge.hidden = !shown;
    if (shown) {
        _scrollTrailing.active = NO;
        _scrollToSide.active = _sideWidthConstraint.active = _scrollLeast.active = YES;
    } else {
        _scrollToSide.active = _sideWidthConstraint.active = _scrollLeast.active = NO;
        _scrollTrailing.active = YES;
    }
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context != (__bridge void *)_scroll) return [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
    [self placeSide];
}

// The column's edge dragged: no wider than leaves the table its least in the pane as it is (the pane is not widened).
- (void)sideDraggedTo:(CGFloat)width done:(BOOL)done {
    const CGFloat most = NSWidth(self.view.bounds) - 2 * theme::kMargin - 320 - 10;
    self.sideWidth = std::min(width, std::max<CGFloat>(200, most));
    if (done && self.onSideWidth) self.onSideWidth(_sideWidth);
}

- (void)setTarget:(NSString *)text {
    _target.stringValue = text ?: @"";
    BOOL empty = _target.stringValue.length == 0;
    _target.hidden = empty;
    _targetTop.constant = empty ? 0 : theme::kMargin;
    _targetGap.constant = empty ? 0 : 10;
    _targetHeight.active = empty;
}

- (NSView *)addOptionRow:(NSArray<NSView *> *)views {
    if (_alignsOptions) {
        if (!_form) {
            _form = [ADIFFormView form];
            _form.rowSpacing = _options.spacing;
            [_options addArrangedSubview:_form];
            [_form.widthAnchor constraintEqualToAnchor:_options.widthAnchor].active = YES;
        }
        return [_form addOptionRow:views];
    }
    ADIFWrapRow *row = [ADIFWrapRow buttonRow];
    row.spacing = 6;
    for (NSView *v in views) [row addLeading:v];
    [_options addArrangedSubview:row];
    [row.widthAnchor constraintEqualToAnchor:_options.widthAnchor].active = YES;
    return row;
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
    _headline.textColor = theme::severity(severity);
}

- (void)setStatus:(NSString *)text severity:(int)severity {
    _result = text.length ? T(text) : @"";
    _resultSeverity = severity;
    [self showStatusLine];
}

// The status line: the result or problem, else the summary while it isn't shown elsewhere; empty, it takes no room.
- (void)showStatusLine {
    BOOL result = _result.length > 0;
    NSString *text = result ? _result : !_summaryElsewhere && _summaryFull.length ? _summaryFull : @"";
    int severity = result ? _resultSeverity : _summarySeverity;
    _status.stringValue = text;
    _status.textColor = severity < 0 ? theme::faint() : theme::severity(severity);
    BOOL empty = text.length == 0;
    _status.hidden = empty;
    NSLayoutConstraint *off = empty ? _scrollUnderStatus : _scrollUnderAbove, *on = empty ? _scrollUnderAbove : _scrollUnderStatus;
    off.active = NO;  // first: both at once would contradict each other
    on.active = YES;
}

- (void)setNotWritten:(NSString *)text {
    [self setStatus:text severity:2];
    [self announce:text];
}

- (void)announce:(NSString *)text {
    ui::announce(text);
}

// The harness reaches this through the runtime; no header names it.
+ (NSString *)lastAnnouncedForTests {
    return gLastAnnounced;
}

#pragma mark - The text report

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

#pragma mark - A panel's summary, help, filters and buttons

- (void)setSummary:(NSString *)brief full:(NSString *)full severity:(int)severity {
    brief = brief ?: @"", full = full ?: @"";
    BOOL same = [brief isEqualToString:_summaryBrief ?: @""] && [full isEqualToString:_summaryFull ?: @""] && severity == _summarySeverity;
    _summaryBrief = [brief copy], _summaryFull = [full copy], _summarySeverity = severity;
    [self showStatusLine];
    if (!same && self.onSummaryChanged) self.onSummaryChanged();
}

- (void)setSummaryElsewhere:(BOOL)elsewhere {
    _summaryElsewhere = elsewhere;
    [self showStatusLine];
}

- (NSButton *)helpButton {
    return _help;
}

- (void)setHelp:(NSString *)help {
    _help.details = help ?: @"";
    _help.hidden = _help.details.length == 0;
}

- (NSButton *)filtersButton {
    return _filters;
}

- (void)setFilterRows:(NSArray<NSView *> *)rows {
    _filterRows = [rows copy];
    _filters.hidden = _filterRows.count == 0;
    self.filtersShown = _filtersShown;
}

- (void)setFiltersShown:(BOOL)shown {
    _filtersShown = shown;
    for (NSView *row in _filterRows) row.hidden = !shown;
    _filters.state = shown ? NSControlStateValueOn : NSControlStateValueOff;
    [self titleFilters];
}

- (void)setFiltersOn:(NSInteger)on {
    _filtersOn = on;
    [self titleFilters];
}

// "Filters", and while they are hidden with some on, how many: "Filters (2)".
- (void)titleFilters {
    _filters.title = !_filtersShown && _filtersOn > 0 ? TF(@"Filters ({n})", @{@"n" : [NSString stringWithFormat:@"%ld", (long)_filtersOn]})
                                                      : T(@"Filters");
}

- (void)filtersPressed:(id)sender {
    self.filtersShown = !_filtersShown;
    if (self.onFiltersShown) self.onFiltersShown(_filtersShown);
}

- (void)setButtonsShown:(BOOL)shown {
    _buttonsShown = shown;
    _bottom.hidden = !shown;
    NSLayoutConstraint *off = shown ? _scrollOverFoot : _scrollOverButtons, *on = shown ? _scrollOverButtons : _scrollOverFoot;
    off.active = NO;
    on.active = YES;
}

- (void)buttonsChosen:(id)sender {
    self.buttonsShown = !_buttonsShown;
    if (self.onButtonsShown) self.onButtonsShown(_buttonsShown);
}

- (NSMenuItem *)buttonsMenuItem {
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:_buttonsShown ? T(@"Hide Buttons") : T(@"Show Buttons")
                                                  action:@selector(buttonsChosen:)
                                           keyEquivalent:@""];
    item.target = self;
    item.identifier = @"pane.buttons";
    return item;
}

- (NSMenuItem *)filtersMenuItem {
    if (!_filterRows.count) return nil;
    NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:_filtersShown ? T(@"Hide Filters") : T(@"Show Filters")
                                                  action:@selector(filtersPressed:)
                                           keyEquivalent:@""];
    item.target = self;
    item.identifier = @"pane.filters.item";
    return item;
}

#pragma mark - Closing

// Esc with the buttons hidden, Close among them: closes as Close would (its key equivalent goes with it).
- (void)cancelOperation:(id)sender {
    if (!_buttonsShown && !_closeButton.hidden) [self closePressed:sender];
}

- (void)closePressed:(id)sender {
    if (self.onClosePressed) return self.onClosePressed();
    NSWindow *window = self.view.window;
    if (NSWindow *parent = window.sheetParent) [parent endSheet:window];  // shown as a sheet: it ends
    else [window performClose:nil];
}

@end
