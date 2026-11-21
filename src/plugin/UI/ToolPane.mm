// The tool pane: see ToolPane.h.
#import "UI/ToolPane.h"
#import "UI/Theme.h"
#import "UI/WrapRow.h"

#import "Foundation/L10n.h"

@implementation ADIFToolPane {
    NSTextField *_target, *_headline, *_status;
    NSLayoutConstraint *_targetTop, *_targetGap, *_targetHeight;
    NSStackView *_options;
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
        _headline.font = [NSFont systemFontOfSize:NSFont.systemFontSize + 4 weight:NSFontWeightSemibold];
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
        _textView.font = [NSFont monospacedSystemFontOfSize:NSFont.systemFontSize - 1 weight:NSFontWeightRegular];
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
