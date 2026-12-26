// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// A frame of the one window: see ConsoleFrame.h. Its parts: the header (and its drag), the rule under it, the body that holds
// its panel's content, and the frame (its menus, its actions, and a frame dropped on it).
#import "Windowing/ConsoleFrame.h"

#import "Foundation/L10n.h"
#import "UI/Theme.h"
#import "Windowing/Panels.h"

#include <algorithm>
#include <cmath>
#include <tuple>
#include <utility>

namespace {

const CGFloat kHeaderHeight = 24;

bool gMapListShows = false;  // the Map in the console shows its own list (no table of the same records beside it)

// A panel's entry in the panel table, by its id; nullptr for none (nil) or an id the table lacks.
const panels::Spec *specOf(NSString *panel) {
    return panel ? panels::find(panel.UTF8String) : nullptr;
}

// A panel's name, as the Panels menu has it (Panels.mm); Empty for none.
NSString *nameOf(NSString *panel) {
    const panels::Spec *s = specOf(panel);
    return s ? T(s->title) : T(@"Empty");
}

// Keep each frame large enough to use (the panel table's least sizes); longer content scrolls inside its frame.
NSSize leastOf(NSString *panel) {
    const panels::Spec *s = specOf(panel);
    if (!s) return NSMakeSize(420, 300);  // an empty frame
    return gMapListShows && s->leastWithList.height > 0 ? s->leastWithList : s->least;
}

}  // namespace

#pragma mark - The header

// A frame's header: its menu (or its tabs), title and close button, and a handle to drag the frame
// by: onto the middle of another frame the two swap; onto its header the frame becomes a tab
// there; near one of its edges it goes beside it there, that region split in two (the frame's
// menus do each from the keyboard and VoiceOver). Sides as layout::Side: 0 left, 1 right, 2 top,
// 3 bottom.
static NSPasteboardType const kFramePasteboardType = @"org.nextpad.adiflint.frame";
NSPasteboardType const ADIFPanelPasteboardType = @"org.nextpad.adiflint.panel";

@interface ADIFConsoleHeader () <NSDraggingSource>
@property(nonatomic) int index;
@property(nonatomic) BOOL fixed;  // no handle, and no menu
@end

@implementation ADIFConsoleHeader {
    NSPoint _down;
}
- (void)mouseDown:(NSEvent *)event {
    _down = [self convertPoint:event.locationInWindow fromView:nil];
}
- (void)mouseDragged:(NSEvent *)event {
    NSPoint at = [self convertPoint:event.locationInWindow fromView:nil];
    if (self.fixed) return;
    if (std::hypot(at.x - _down.x, at.y - _down.y) < 4) return;
    NSPasteboardItem *item = [[NSPasteboardItem alloc] init];
    [item setString:[NSString stringWithFormat:@"%d", self.index] forType:kFramePasteboardType];
    NSDraggingItem *drag = [[NSDraggingItem alloc] initWithPasteboardWriter:item];
    NSBitmapImageRep *rep = [self bitmapImageRepForCachingDisplayInRect:self.bounds];
    [self cacheDisplayInRect:self.bounds toBitmapImageRep:rep];
    NSImage *image = [[NSImage alloc] initWithSize:self.bounds.size];
    [image addRepresentation:rep];
    [drag setDraggingFrame:self.bounds contents:image];
    [self beginDraggingSessionWithItems:@[ drag ] event:event source:self];
}
- (NSDragOperation)draggingSession:(NSDraggingSession *)session sourceOperationMaskForDraggingContext:(NSDraggingContext)context {
    return context == NSDraggingContextWithinApplication ? NSDragOperationMove : NSDragOperationNone;
}
- (void)resetCursorRects {
    if (!self.fixed) [self addCursorRect:self.bounds cursor:NSCursor.openHandCursor];
}
// Its context menu is its frame's actions, the ⋯ menu's items (HIG, Pull-down buttons: not every action in the pull-down alone). The
// console's window brings a right-click or Control-click anywhere on the header here (ADIFConsoleWindow's sendEvent:).
- (NSMenu *)menuForEvent:(NSEvent *)event {
    if (self.fixed) return nil;
    return [self.superview respondsToSelector:@selector(actionsMenu)] ? [(ADIFConsoleFrame *)self.superview actionsMenu] : nil;
}
@end

// The rule along a header's foot: drawn, never hit. A separator box is taller than the line it draws, and lies over the foot of the
// header's controls: a click there is theirs (or the header's, to drag the frame by).
@interface ADIFConsoleRule : NSBox
@end
@implementation ADIFConsoleRule
- (NSView *)hitTest:(NSPoint)point {
    return nil;
}
@end

@interface ADIFConsoleBody : NSView
@end
@implementation ADIFConsoleBody
- (BOOL)isFlipped { return YES; }
@end
@interface ADIFConsoleClip : NSClipView
@end
@implementation ADIFConsoleClip
- (BOOL)isFlipped { return YES; }
@end

#pragma mark - The frame

@implementation ADIFConsoleFrame {
    BOOL _fixed;         // in a view that keeps its panels (fixWithHeader:)
    NSTextField *_name;  // its panel's name, in place of the menu, in a fixed frame
    NSLayoutConstraint *_headerHeight;
    NSTextField *_title;
    NSPopUpButton *_choice;
    NSSegmentedControl *_tabs;
    NSButton *_close;
    NSPopUpButton *_more;  // the ⋯ menu: the frame's actions (addActionsTo:)
    NSScrollView *_scroll;
    ADIFConsoleHeader *_header;
    NSView *_body;  // the scroll view's document: as big as the frame, or the content's least size when that is more
    NSView *_content;
    NSArray<NSLayoutConstraint *> *_least;  // the content's least width and height while it is here (on the content view itself)
    NSLayoutConstraint *_titleAfterChoice, *_titleAfterTabs, *_titleAfterName;  // one at a time
    NSView *_dropMark;  // over the header while a frame dropped there would become a tab
    NSView *_edgeMark;  // over the half of the body a frame dropped near that edge would take
}

+ (BOOL)mapListShows { return gMapListShows; }

+ (void)setMapListShows:(BOOL)shows { gMapListShows = shows; }

- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _panels = @[];
    // A group VoiceOver names by its panel (showPanels:), so a layout change can name the frames it changed (the console's
    // NSAccessibilityLayoutChangedNotification, whose elements must be ones VoiceOver knows).
    self.accessibilityElement = YES;
    self.accessibilityRole = NSAccessibilityGroupRole;
    ADIFConsoleHeader *header = [[ADIFConsoleHeader alloc] initWithFrame:NSZeroRect];
    header.translatesAutoresizingMaskIntoConstraints = NO;
    _header = header;
    [self registerForDraggedTypes:@[ kFramePasteboardType, ADIFPanelPasteboardType ]];
    _title = [NSTextField labelWithString:@""];
    _title.font = theme::small(NSFontWeightSemibold);
    _title.textColor = theme::faint();
    _title.lineBreakMode = NSLineBreakByTruncatingTail;
    _title.translatesAutoresizingMaskIntoConstraints = NO;
    [_title setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    _name = [NSTextField labelWithString:@""];
    _name.font = theme::small();
    _name.identifier = @"frame.name";
    _name.translatesAutoresizingMaskIntoConstraints = NO;
    _name.hidden = YES;
    _choice = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    _choice.controlSize = NSControlSizeSmall;
    _choice.font = theme::small();
    _choice.bordered = NO;
    _choice.translatesAutoresizingMaskIntoConstraints = NO;
    for (const panels::Spec &s : panels::all()) {  // the Panels menu's order, then none
        [_choice addItemWithTitle:@(s.id)];  // titled by retitle
        _choice.lastItem.representedObject = @(s.id);  // each by its panel's id; Empty by none
    }
    [_choice addItemWithTitle:@""];
    _choice.target = self;
    _choice.action = @selector(chosen:);
    // Tabs, when the frame holds more than one panel: a click brings that one to the front.
    _tabs = [NSSegmentedControl segmentedControlWithLabels:@[] trackingMode:NSSegmentSwitchTrackingSelectOne
                                                    target:self action:@selector(tabChosen:)];
    _tabs.controlSize = NSControlSizeSmall;
    _tabs.font = theme::small();
    _tabs.segmentStyle = NSSegmentStyleSeparated;
    _tabs.identifier = @"frame.tabs";
    _tabs.translatesAutoresizingMaskIntoConstraints = NO;
    _tabs.hidden = YES;
    // A circled x drawn at the size it shows. Each of the header's controls is hit within 20 points square at least (HIG,
    // Accessibility: 20 × 20 on macOS) and drawn at its own size: the close button and ⋯ are 20-point squares whose 12-point symbols
    // are drawn centred (an image-only button draws its image at its own size), the menu of what it shows and the tabs 20 high.
    NSImage *x = [[NSImage imageWithSystemSymbolName:@"xmark.circle.fill" accessibilityDescription:nil]
        imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:12 weight:NSFontWeightRegular]];
    _close = [NSButton buttonWithImage:x ?: [NSImage imageNamed:NSImageNameStopProgressFreestandingTemplate]
                                target:self action:@selector(closePressed:)];
    _close.bordered = NO;
    _close.imagePosition = NSImageOnly;
    _close.imageScaling = NSImageScaleProportionallyDown;
    _close.contentTintColor = theme::faint();
    _close.translatesAutoresizingMaskIntoConstraints = NO;
    // What a drag does, from the keyboard and VoiceOver as well (HIG: a menu command for each drag).
    _more = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:YES];
    _more.bordered = NO;
    _more.imagePosition = NSImageOnly;
    ((NSPopUpButtonCell *)_more.cell).arrowPosition = NSPopUpNoArrow;
    NSMenuItem *face = [[NSMenuItem alloc] initWithTitle:@"" action:nil keyEquivalent:@""];
    face.image = [[NSImage imageWithSystemSymbolName:@"ellipsis.circle" accessibilityDescription:nil]
        imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:12 weight:NSFontWeightRegular]];
    [_more.menu addItem:face];
    _more.menu.delegate = self;
    _more.contentTintColor = theme::faint();
    _more.identifier = @"frame.actions";
    _more.translatesAutoresizingMaskIntoConstraints = NO;
    NSBox *rule = [[ADIFConsoleRule alloc] initWithFrame:NSZeroRect];
    rule.boxType = NSBoxSeparator;
    rule.translatesAutoresizingMaskIntoConstraints = NO;
    _dropMark = [[NSView alloc] initWithFrame:NSZeroRect];
    _dropMark.wantsLayer = YES;
    _dropMark.layer.backgroundColor = [NSColor.controlAccentColor colorWithAlphaComponent:0.25].CGColor;
    _dropMark.translatesAutoresizingMaskIntoConstraints = NO;
    _dropMark.hidden = YES;
    _edgeMark = [[NSView alloc] initWithFrame:NSZeroRect];
    _edgeMark.wantsLayer = YES;
    _edgeMark.layer.backgroundColor = [NSColor.controlAccentColor colorWithAlphaComponent:0.2].CGColor;
    _edgeMark.layer.borderColor = NSColor.controlAccentColor.CGColor;
    _edgeMark.layer.borderWidth = 2;
    _edgeMark.hidden = YES;
    for (NSView *v in @[ _dropMark, _title, _name, _choice, _tabs, _more, _close, rule ]) [header addSubview:v];
    _scroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    _scroll.translatesAutoresizingMaskIntoConstraints = NO;
    _scroll.hasVerticalScroller = _scroll.hasHorizontalScroller = YES;
    _scroll.autohidesScrollers = YES;
    _scroll.borderType = NSNoBorder;
    _scroll.drawsBackground = NO;
    _scroll.contentView = [[ADIFConsoleClip alloc] initWithFrame:NSZeroRect];
    _body = [[ADIFConsoleBody alloc] initWithFrame:NSZeroRect];
    _body.translatesAutoresizingMaskIntoConstraints = NO;
    _scroll.documentView = _body;
    NSClipView *clip = _scroll.contentView;
    NSLayoutConstraint *fitW = [_body.widthAnchor constraintEqualToAnchor:clip.widthAnchor];
    NSLayoutConstraint *fitH = [_body.heightAnchor constraintEqualToAnchor:clip.heightAnchor];
    fitW.priority = fitH.priority = NSLayoutPriorityDefaultLow;
    [NSLayoutConstraint activateConstraints:@[
        [_body.leadingAnchor constraintEqualToAnchor:clip.leadingAnchor], [_body.topAnchor constraintEqualToAnchor:clip.topAnchor],
        [_body.widthAnchor constraintGreaterThanOrEqualToAnchor:clip.widthAnchor],
        [_body.heightAnchor constraintGreaterThanOrEqualToAnchor:clip.heightAnchor], fitW, fitH
    ]];
    [self addSubview:header];
    [self addSubview:_scroll];
    _titleAfterChoice = [_title.leadingAnchor constraintEqualToAnchor:_choice.trailingAnchor constant:4];
    _titleAfterTabs = [_title.leadingAnchor constraintEqualToAnchor:_tabs.trailingAnchor constant:6];
    _titleAfterName = [_title.leadingAnchor constraintEqualToAnchor:_name.trailingAnchor constant:6];
    _headerHeight = [header.heightAnchor constraintEqualToConstant:kHeaderHeight];
    [NSLayoutConstraint activateConstraints:@[
        [header.topAnchor constraintEqualToAnchor:self.topAnchor],
        [header.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [header.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        _headerHeight,
        [_name.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:theme::kSpacing],
        [_name.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],
        // The menu names the frame (what it shows); the title beside it, only what the window adds ("test.adi").
        [_choice.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:4],
        [_choice.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],
        [_choice.heightAnchor constraintEqualToConstant:20],
        [_tabs.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:4],
        [_tabs.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],
        [_tabs.heightAnchor constraintGreaterThanOrEqualToConstant:20],
        _titleAfterChoice,
        [_title.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],
        [_more.leadingAnchor constraintGreaterThanOrEqualToAnchor:_title.trailingAnchor constant:6],
        [_more.trailingAnchor constraintEqualToAnchor:_close.leadingAnchor constant:-2],
        [_more.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],
        [_more.widthAnchor constraintEqualToConstant:20],
        [_more.heightAnchor constraintEqualToConstant:20],
        [_close.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-2],
        [_close.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],
        [_close.widthAnchor constraintEqualToConstant:20],
        [_close.heightAnchor constraintEqualToConstant:20],
        [rule.leadingAnchor constraintEqualToAnchor:header.leadingAnchor],
        [rule.trailingAnchor constraintEqualToAnchor:header.trailingAnchor],
        [rule.bottomAnchor constraintEqualToAnchor:header.bottomAnchor],
        [_dropMark.leadingAnchor constraintEqualToAnchor:header.leadingAnchor],
        [_dropMark.trailingAnchor constraintEqualToAnchor:header.trailingAnchor],
        [_dropMark.topAnchor constraintEqualToAnchor:header.topAnchor],
        [_dropMark.bottomAnchor constraintEqualToAnchor:header.bottomAnchor],
        [_scroll.topAnchor constraintEqualToAnchor:header.bottomAnchor],
        [_scroll.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [_scroll.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [_scroll.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
    ]];
    [self retitle];
    return self;
}

// The header's texts in the language: set as it is made, and again in the language now chosen when the language changes (the console's
// retitleMenu), with no restart. Its title beside them is its window's (showPanels:), retitled by its window (console::retitle).
- (void)retitle {
    _name.stringValue = nameOf(_front);
    self.accessibilityLabel = nameOf(_front);
    if (_fixed) return;  // the rest is of what it hasn't
    _header.toolTip = T(@"Drag a frame by its header onto another frame to swap them, onto its header to make it a tab there, or near one of its "
                        @"edges to put it beside that frame there");
    _choice.toolTip = T(@"What this frame shows: choosing one that is in another frame swaps them");
    _choice.accessibilityLabel = T(@"Frame contents");
    for (NSMenuItem *mi in _choice.itemArray) mi.title = nameOf(mi.representedObject);
    [_choice selectItemAtIndex:[self choiceOf:_front]];  // its title follows its item's
    _tabs.accessibilityLabel = T(@"Tabs");
    for (NSUInteger i = 0; i < _panels.count && (NSInteger)i < _tabs.segmentCount; ++i) [_tabs setLabel:nameOf(_panels[i]) forSegment:(NSInteger)i];
    _close.toolTip = [self closeTip];
    _close.accessibilityLabel = T(@"Close this frame");
    _more.toolTip = T(@"Frame actions: a panel as a tab here or beside it, the frames side by side or one above the other, the frame to an edge "
                      @"of the window, close");
    _more.accessibilityLabel = T(@"Frame actions");
}

- (void)fixWithHeader:(BOOL)header {
    _fixed = _header.fixed = YES;
    _header.hidden = !header;
    _header.toolTip = nil;
    _headerHeight.constant = header ? kHeaderHeight : 0;
    _choice.hidden = _tabs.hidden = _more.hidden = _close.hidden = YES;
    _name.hidden = NO;
    _titleAfterChoice.active = _titleAfterTabs.active = NO;
    _titleAfterName.active = YES;
    [self unregisterDraggedTypes];
}

// The close button's tooltip: the tab in front's close when it has tabs, else the frame's.
- (NSString *)closeTip {
    return _panels.count > 1 ? TF(@"Close {panel}", @{@"panel" : nameOf(_front)}) : T(@"Close this frame");
}

- (void)setIndex:(int)index {
    _index = index;
    _header.index = index;
}

- (NSSize)leastSize {
    NSSize m = NSZeroSize;
    for (NSString *panel in _panels) {
        NSSize c = leastOf(panel);
        m.width = std::max(m.width, c.width), m.height = std::max(m.height, c.height);
    }
    if (!_panels.count) m = leastOf(_front);
    return NSMakeSize(m.width, m.height + _headerHeight.constant);
}

// The header menu's item for a panel's id (Empty for nil); -1 for none.
- (NSInteger)choiceOf:(NSString *)panel {
    NSArray<NSMenuItem *> *items = _choice.itemArray;
    for (NSUInteger i = 0; i < items.count; ++i)
        if (panel ? [items[i].representedObject isEqual:panel] : !items[i].representedObject) return (NSInteger)i;
    return -1;
}

- (void)showPanels:(NSArray<NSString *> *)panels front:(NSString *)front title:(NSString *)title content:(NSView *)content {
    _panels = [panels copy] ?: @[];
    _front = [front copy];
    // The window's title less the frame's name: "Interactive Map — test.adi" shows "— test.adi" beside the menu.
    NSString *name = nameOf(front), *extra = title ?: @"";
    if ([extra hasPrefix:name])
        extra = [[extra substringFromIndex:name.length] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    _title.stringValue = extra;
    _name.stringValue = name;
    self.accessibilityLabel = name;
    [_choice selectItemAtIndex:[self choiceOf:front]];
    // One panel: its menu; more: a tab each.
    BOOL tabbed = _panels.count > 1 && !_fixed;
    if (!_fixed) {
        _choice.hidden = tabbed;
        _tabs.hidden = !tabbed;
        _titleAfterChoice.active = !tabbed;
        _titleAfterTabs.active = tabbed;
    }
    if (tabbed) {  // each tab its panel's, in order (tabChosen: reads it by its place)
        _tabs.segmentCount = (NSInteger)_panels.count;
        for (NSUInteger i = 0; i < _panels.count; ++i) {
            [_tabs setLabel:nameOf(_panels[i]) forSegment:(NSInteger)i];
            if ([_panels[i] isEqual:front]) _tabs.selectedSegment = (NSInteger)i;
        }
    }
    _close.toolTip = [self closeTip];
    if (content && content == _content && content.superview == _body) {  // here already: its least size as it is now (the Map's list)
        NSSize least = leastOf(_front);
        if (_least.count == 2) _least[0].constant = least.width, _least[1].constant = least.height;
        return;
    }
    if (_content.superview == _body) [_content removeFromSuperview];  // not when another frame has taken it
    // Its least size leaves with it, here or under another frame: the two constraints are on the content view itself, so removing
    // the view from the frame keeps them, and the panel's own window, given the content back, would keep the console's least size.
    [NSLayoutConstraint deactivateConstraints:_least ?: @[]];
    _least = nil;
    _content = content;
    if (!content) return;
    // Filling the frame, but never smaller than what the content needs: the frame scrolls instead of hiding it.
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [_body addSubview:content];
    NSSize least = leastOf(_front);
    _least = @[ [content.widthAnchor constraintGreaterThanOrEqualToConstant:least.width],
                [content.heightAnchor constraintGreaterThanOrEqualToConstant:least.height] ];
    [NSLayoutConstraint activateConstraints:[@[
        [content.leadingAnchor constraintEqualToAnchor:_body.leadingAnchor], [content.topAnchor constraintEqualToAnchor:_body.topAnchor],
        [content.trailingAnchor constraintEqualToAnchor:_body.trailingAnchor], [content.bottomAnchor constraintEqualToAnchor:_body.bottomAnchor]
    ] arrayByAddingObjectsFromArray:_least]];
}

- (void)chosen:(NSPopUpButton *)sender {
    NSString *panel = sender.selectedItem.representedObject;  // nil: Empty
    [_choice selectItemAtIndex:[self choiceOf:_front]];  // the layout puts it right
    if (self.onChoose) self.onChoose(self.index, panel);
}

- (void)tabChosen:(NSSegmentedControl *)sender {
    NSInteger at = sender.selectedSegment;
    NSString *panel = at >= 0 && (NSUInteger)at < _panels.count ? _panels[(NSUInteger)at] : nil;
    if (panel && ![panel isEqual:_front] && self.onTab) self.onTab(self.index, panel);
}

- (void)closePressed:(id)sender {
    if (self.onClose) self.onClose(self.index);
}

// VoiceOver's Show Menu on the frame (a group named by its panel): its header's menu, under the header.
- (BOOL)accessibilityPerformShowMenu {
    if (_fixed) return NO;
    [[self actionsMenu] popUpMenuPositioningItem:nil atLocation:NSZeroPoint inView:_header];
    return YES;
}

// The ⋯ menu as it opens: its face (the pull-down's first item) and the frame's actions after it, validated now (validateMenuItem:),
// so its items say at once what they will when it shows.
- (void)menuNeedsUpdate:(NSMenu *)menu {
    if (menu != _more.menu) return;
    while (menu.numberOfItems > 1) [menu removeItemAtIndex:1];
    [self addActionsTo:menu];
    [menu update];
}

// The header's context menu: the same actions, made by the same builder, so the two can't differ.
- (NSMenu *)actionsMenu {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:T(@"Frame actions")];
    [self addActionsTo:menu];
    [menu update];
    return menu;
}

// The frame's actions enabled as the frame is now (HIG, Menus: "Show people when a menu item is unavailable"), by AppKit's validation
// of each item's target, as the menu shows: Move to Its Own Frame with tabs, the split's alignments and Move Frame in a split, its
// panel's settings where it has a page.
- (BOOL)validateMenuItem:(NSMenuItem *)item {
    SEL action = item.action;
    if (action == @selector(splitChosen:)) return _panels.count > 1;
    if (action == @selector(alignChosen:) || action == @selector(moveFrameShown:)) return self.split != 0;
    if (action == @selector(settingsChosen:)) {
        const panels::Spec *s = specOf(_front);
        return s && s->settings;
    }
    return YES;
}

// Move Frame's own action, so validation decides whether it is available (an item holding a submenu has AppKit's submenuAction:, which
// asks no target): choosing it opens its submenu, and sends nothing.
- (void)moveFrameShown:(id)sender {
}

// The actions menu, as the frame is now: Add Tab (each panel not here), Split Right and Split Down (any other panel), Move to Its
// Own Frame (the tab in front), Side by Side and One Above the Other, Move Frame, the front panel's own commands and its settings
// where the panel table has them, and Open in New Window and Close for the one in front.
- (void)addActionsTo:(NSMenu *)menu {
    NSString *front = nameOf(_front);
    NSMenu *add = [[NSMenu alloc] initWithTitle:T(@"Add Tab")];
    for (const panels::Spec &s : panels::all()) {
        NSString *panel = @(s.id);
        if ([_panels containsObject:panel] || [panel isEqual:_front]) continue;
        NSMenuItem *mi = [add addItemWithTitle:nameOf(panel) action:@selector(addTabChosen:) keyEquivalent:@""];
        mi.target = self;
        mi.representedObject = panel;
        mi.image = [NSImage imageWithSystemSymbolName:s.symbol accessibilityDescription:nil];
    }
    NSMenuItem *addItem = [menu addItemWithTitle:T(@"Add Tab") action:nil keyEquivalent:@""];
    addItem.submenu = add;
    addItem.identifier = @"frame.actions.addtab";
    // Split Right and Split Down: a panel (another of its tabs, from another frame, or not shown) beside it.
    for (auto [title, ident, side] : {std::tuple{N(@"Split Right"), @"frame.actions.splitright", 1},
                                      std::tuple{N(@"Split Down"), @"frame.actions.splitdown", 3}}) {
        NSMenu *beside = [[NSMenu alloc] initWithTitle:T(title)];
        for (const panels::Spec &s : panels::all()) {
            NSString *panel = @(s.id);
            if ([panel isEqual:_front]) continue;
            NSMenuItem *mi = [beside addItemWithTitle:nameOf(panel) action:@selector(splitBesideChosen:) keyEquivalent:@""];
            mi.target = self;
            mi.tag = side;
            mi.representedObject = panel;
            mi.image = [NSImage imageWithSystemSymbolName:s.symbol accessibilityDescription:nil];
        }
        NSMenuItem *mi = [menu addItemWithTitle:T(title) action:nil keyEquivalent:@""];
        mi.submenu = beside;
        mi.identifier = ident;
    }
    NSMenuItem *split = [menu addItemWithTitle:TF(@"Move {panel} to Its Own Frame", @{@"panel" : front}) action:@selector(splitChosen:)
                                 keyEquivalent:@""];
    split.target = self;
    split.identifier = @"frame.actions.split";
    // The frames of its split side by side or one above the other; the frame to an edge of the console.
    [menu addItem:NSMenuItem.separatorItem];
    for (auto [title, ident, kind] : {std::tuple{N(@"Side by Side"), @"frame.actions.sidebyside", 1},
                                      std::tuple{N(@"One Above the Other"), @"frame.actions.oneabove", 2}}) {
        NSMenuItem *mi = [menu addItemWithTitle:T(title) action:@selector(alignChosen:) keyEquivalent:@""];
        mi.target = self;
        mi.tag = kind;
        mi.identifier = ident;
        mi.state = self.split == kind ? NSControlStateValueOn : NSControlStateValueOff;
    }
    NSMenu *edges = [[NSMenu alloc] initWithTitle:T(@"Move Frame")];
    for (auto [title, side] : {std::pair{N(@"To the Left Edge"), 0}, std::pair{N(@"To the Right Edge"), 1},
                               std::pair{N(@"To the Top Edge"), 2}, std::pair{N(@"To the Bottom Edge"), 3}}) {
        NSMenuItem *mi = [edges addItemWithTitle:T(title) action:@selector(moveFrameChosen:) keyEquivalent:@""];
        mi.target = self;
        mi.tag = side;
    }
    NSMenuItem *move = [menu addItemWithTitle:T(@"Move Frame") action:nil keyEquivalent:@""];
    move.submenu = edges;
    move.identifier = @"frame.actions.move";
    move.target = self;
    move.action = @selector(moveFrameShown:);  // after its submenu, which sets AppKit's own
    // Its panel's own commands, where the panel table has them (the Map's: More's actions), validated by their own target.
    if (const panels::Spec *s = specOf(_front); s && s->commands) {
        [menu addItem:NSMenuItem.separatorItem];
        s->commands(menu, true);
    }
    // Its panel's own settings, where the panel table names a Settings page for them: "{panel} Settings…" (no gear in the header:
    // HIG, Settings, keeps settings buttons out of toolbars).
    if (const panels::Spec *s = specOf(_front); s && s->settings) {
        [menu addItem:NSMenuItem.separatorItem];
        NSMenuItem *settings = [menu addItemWithTitle:TF(@"{panel} Settings…", @{@"panel" : front}) action:@selector(settingsChosen:)
                                        keyEquivalent:@""];
        settings.target = self;
        settings.identifier = @"frame.actions.settings";
    }
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *window = [menu addItemWithTitle:T(@"Open in New Window") action:@selector(openWindowChosen:) keyEquivalent:@""];
    window.target = self;
    window.identifier = @"frame.actions.newwindow";
    NSMenuItem *close = [menu addItemWithTitle:TF(@"Close {panel}", @{@"panel" : front}) action:@selector(closePressed:) keyEquivalent:@""];
    close.target = self;
    close.identifier = @"frame.actions.close";
}

- (void)addTabChosen:(NSMenuItem *)sender {
    if (self.onAddTab) self.onAddTab(self.index, sender.representedObject);
}

- (void)splitChosen:(id)sender {
    if (self.onSplit) self.onSplit(self.index);
}

- (void)splitBesideChosen:(NSMenuItem *)sender {
    if (self.onSplitBeside) self.onSplitBeside(self.index, sender.representedObject, (int)sender.tag);
}

- (void)alignChosen:(NSMenuItem *)sender {
    if (self.onAlign && self.split != sender.tag) self.onAlign(self.index, (int)sender.tag);
}

- (void)moveFrameChosen:(NSMenuItem *)sender {
    if (self.onMoveFrame) self.onMoveFrame(self.index, (int)sender.tag);
}

- (void)openWindowChosen:(id)sender {
    if (self.onOpenWindow) self.onOpenWindow(self.index);
}

- (void)settingsChosen:(id)sender {
    if (const panels::Spec *s = specOf(_front)) panels::showSettings(*s);
}

// Another frame dragged here by its header: over this one's header it would become a tab here;
// near an edge of its body (its outer quarter) it would go beside it there; over the middle the
// two would swap. A panel's button dragged from the toolbar: beside it near an edge, else a tab
// here (onSplitBeside, onAddTab, as the actions menu's). Marked while it is over, then done on the drop.
- (int)draggedFrom:(id<NSDraggingInfo>)info {
    NSString *v = [info.draggingPasteboard stringForType:kFramePasteboardType];
    return v ? v.intValue : -1;
}
- (NSString *)draggedPanel:(id<NSDraggingInfo>)info {
    return [info.draggingPasteboard stringForType:ADIFPanelPasteboardType];
}
// Whether what is dragged can drop here: not in a fixed frame; a frame other than this one; a panel not in front here.
- (BOOL)takes:(id<NSDraggingInfo>)info {
    if (_fixed) return NO;
    if (NSString *panel = [self draggedPanel:info]) return ![panel isEqual:_front];
    const int from = [self draggedFrom:info];
    return from >= 0 && from != self.index;
}
// The drop's kind (dropKind:), a panel's middle a tab.
- (int)kindFor:(id<NSDraggingInfo>)info {
    const int kind = [self dropKind:info];
    return [self draggedPanel:info] && kind == 1 ? 2 : kind;
}
- (BOOL)overHeader:(id<NSDraggingInfo>)info {
    return NSPointInRect([_header convertPoint:info.draggingLocation fromView:nil], _header.bounds);
}
// 0 none, 1 swap (the middle), 2 a tab (the header), 3 to 6 beside it (left, right, top, bottom).
- (int)dropKind:(id<NSDraggingInfo>)info {
    if ([self overHeader:info]) return 2;
    NSPoint p = [self convertPoint:info.draggingLocation fromView:nil];
    NSRect body = NSMakeRect(0, 0, NSWidth(self.bounds), std::max<CGFloat>(NSHeight(self.bounds) - kHeaderHeight, 1));
    CGFloat x = (p.x - NSMinX(body)) / std::max<CGFloat>(NSWidth(body), 1), y = (p.y - NSMinY(body)) / NSHeight(body);
    CGFloat near[] = {x, 1 - x, 1 - y, y};  // left, right, top, bottom (not flipped: y up)
    int side = (int)(std::min_element(near, near + 4) - near);
    return near[side] < 0.25 ? 3 + side : 1;
}
- (void)markDrop:(int)kind {
    self.wantsLayer = YES;
    self.layer.borderWidth = kind == 1 ? 2 : 0;
    self.layer.borderColor = NSColor.controlAccentColor.CGColor;
    _dropMark.hidden = kind != 2;
    _edgeMark.hidden = kind < 3;
    if (kind < 3) return;
    CGFloat w = NSWidth(self.bounds), h = NSHeight(self.bounds) - kHeaderHeight;
    NSRect halves[] = {NSMakeRect(0, 0, w / 2, h), NSMakeRect(w / 2, 0, w / 2, h), NSMakeRect(0, h / 2, w, h / 2), NSMakeRect(0, 0, w, h / 2)};
    _edgeMark.frame = halves[kind - 3];
    if (_edgeMark.superview != self) [self addSubview:_edgeMark];
    else [self addSubview:_edgeMark positioned:NSWindowAbove relativeTo:nil];
}
- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)info {
    const BOOL ok = [self takes:info];
    [self markDrop:ok ? [self kindFor:info] : 0];
    return ok ? NSDragOperationMove : NSDragOperationNone;
}
- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)info {
    return [self draggingUpdated:info];
}
- (void)draggingExited:(id<NSDraggingInfo>)info {
    [self markDrop:0];
}
- (BOOL)performDragOperation:(id<NSDraggingInfo>)info {
    [self markDrop:0];
    if (![self takes:info]) return NO;
    if (NSString *panel = [self draggedPanel:info]) {
        const int kind = [self kindFor:info];
        if (kind >= 3 && self.onSplitBeside) return self.onSplitBeside(self.index, panel, kind - 3), YES;
        if (kind == 2 && self.onAddTab) return self.onAddTab(self.index, panel), YES;
        return NO;
    }
    int from = [self draggedFrom:info];
    int kind = [self dropKind:info];
    if (kind >= 3) {
        if (!self.onMoveBeside) return NO;
        self.onMoveBeside(from, self.index, kind - 3);
    } else if (kind == 2) {
        if (!self.onStack) return NO;
        self.onStack(from, self.index);
    } else {
        if (!self.onSwap) return NO;
        self.onSwap(from, self.index);
    }
    return YES;
}
@end
