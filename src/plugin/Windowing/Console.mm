// The Operating Console: see Console.h.
#import "Windowing/Console.h"

#import "Foundation/L10n.h"
#import "UI/Night.h"
#import "Windowing/ConsoleToolbar.h"
#import "Windowing/PanelHost.h"
#import "Windowing/Panels.h"
#import "Windowing/WindowFrames.h"
#import "Foundation/Strings.h"
#import "UI/Controls.h"
#import "UI/Theme.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Observe.h"
#import "Foundation/Timers.h"
#import "UI/Presenting.h"
#include "adif_layout.h"
#include "adif_needs.h"

#include <algorithm>
#include <cctype>
#include <cmath>
#include <map>
#include <set>
#include <tuple>
#include <vector>

namespace {

const CGFloat kStatusHeight = 22;
const CGFloat kHeaderHeight = 24;
std::string gStatus;

namespace layout = adif::layout;

// ── The panels: by the ids the console's layouts use (adif_layout.h), from the panel table (Panels.h) ──

// A panel's entry in the panel table, by its id; nullptr for none (nil) or an id the table lacks.
const panels::Spec *specOf(NSString *panel) {
    return panel ? panels::find(panel.UTF8String) : nullptr;
}

// The order the console arranges and gives back its panels in: the layouts' (adif::layout::knownPanels()). It opens them in it too,
// but New QSO first (openPreset:).
const std::vector<std::string> &inOrder() { return layout::knownPanels(); }

// Each stack of a tree, in order (left to right, top to bottom).
void stacksOf(const layout::Node &n, std::vector<const layout::Node *> &out) {
    if (n.kind == layout::Node::Kind::Stack) {
        if (!n.panels.empty()) out.push_back(&n);
        return;
    }
    for (const layout::Node &c : n.children) stacksOf(c, out);
}

// A tree's shape: its splits and stacks, without shares or which tab is in front (rebuilt only when it changes).
std::string shapeOf(const layout::Node &n) {
    if (n.kind == layout::Node::Kind::Stack) {
        std::string out = "[";
        for (const std::string &p : n.panels) out += p + ",";
        return out + "]";
    }
    std::string out = n.kind == layout::Node::Kind::Row ? "R(" : "C(";
    for (const layout::Node &c : n.children) out += shapeOf(c);
    return out + ")";
}

// The node at a path of child indexes ("0.2.1"), or nullptr.
layout::Node *nodeAt(layout::Node &root, NSString *path) {
    layout::Node *n = &root;
    for (NSString *part in [path componentsSeparatedByString:@"."]) {
        if (!part.length) continue;
        NSInteger i = part.integerValue;
        if (n->kind == layout::Node::Kind::Stack || i < 0 || (size_t)i >= n->children.size()) return nullptr;
        n = &n->children[(size_t)i];
    }
    return n;
}

// Where a style's own layout is kept (its Save): consoleStyleLayout and the style's id capitalised ("consoleStyleLayoutSocial").
std::string styleLayoutOf(const std::string &style) {
    std::string id = style;
    if (!id.empty()) id[0] = (char)std::toupper((unsigned char)id[0]);
    return id;
}

// Keeps `text`, what this build writes, under a layout's key (or a style's own layout's entry), unless the key keeps a layout of
// another version, a newer build's: that stays as it is (adif_layout.h, keep), so it survives a run of this build.
void keepLayoutText(const settings::Text &key, const std::string &text) { key.set(layout::keep(key.get(), text)); }
void keepStyleLayoutText(const std::string &style, const std::string &text) {
    std::string id = styleLayoutOf(style);
    settings::consoleStyleLayout.setText(id, layout::keep(settings::consoleStyleLayout.text(id), text));
}

// A panel's name, as the Panels menu has it (Panels.mm); Empty for none.
NSString *nameOf(NSString *panel) {
    const panels::Spec *s = specOf(panel);
    return s ? T(s->title) : T(@"Empty");
}

// Shown, as the Panels menu shows it: opened (it docks itself when the console holds it), or brought forward.
void openPanel(NSString *panel) {
    if (panel) panels::setShown(panel.UTF8String, true);
}

// What each of Console Layout Options' Resets puts back, said as its item's tooltip.
NSString *layoutResetTip() {
    return T(@"The layout chosen as it comes: your changes to it (its panels, tabs, splits, frame sizes and its panels' own windows) forgotten");
}
NSString *toolsResetTip() {
    return T(@"Every tool window and Settings centered at its first size: where you left them forgotten. They belong to no layout.");
}

bool gMapListShows = false;  // the Map in the console shows its own list (no table of the same records beside it)

// The Map's calls (setApplyPanesHandler, setListSuppressedHandler): the shell's, which may name the Map.
void (^gApplyPanes)(void);
void (^gSetListSuppressed)(bool on);

// Keep each frame large enough to use (the panel table's least sizes); longer content scrolls inside its frame.
NSSize leastOf(NSString *panel) {
    const panels::Spec *s = specOf(panel);
    if (!s) return NSMakeSize(420, 300);  // an empty frame
    return gMapListShows && s->leastWithList.height > 0 ? s->leastWithList : s->least;
}

}  // namespace

// ── A frame: its header (title, what it shows, close) over its panel's content ──

@interface ADIFConsoleFrame : NSView <NSMenuDelegate, NSMenuItemValidation>
@property(nonatomic) int index;                              // its stack's place among the console's (left to right, top to bottom)
@property(nonatomic, readonly) NSString *front;              // the panel in front, by its id (nil: none)
@property(nonatomic, readonly) NSArray<NSString *> *panels;  // its panels' ids, as tabs
@property(nonatomic, copy) void (^onChoose)(int index, NSString *panel);  // the header's menu: what it shows (nil: Empty)
@property(nonatomic, copy) void (^onSwap)(int from, int to);       // a frame dropped on this one's body: the two swap
@property(nonatomic, copy) void (^onStack)(int from, int to);      // a frame dropped on this one's header: a tab here
@property(nonatomic, copy) void (^onTab)(int index, NSString *panel);     // a tab chosen
@property(nonatomic, copy) void (^onAddTab)(int index, NSString *panel);  // its actions menu: a panel as a tab here
@property(nonatomic, copy) void (^onSplit)(int index);             // its actions menu: the tab in front to a frame of its own
@property(nonatomic, copy) void (^onSplitBeside)(int index, NSString *panel, int side);  // Split Right or Split Down: a panel beside it, the region in two
@property(nonatomic, copy) void (^onAlign)(int index, int kind);                   // Side by Side (1) or One Above the Other (2)
@property(nonatomic, copy) void (^onMoveFrame)(int index, int side);               // Move Frame: to an edge of the console
@property(nonatomic, copy) void (^onMoveBeside)(int from, int to, int side);       // a frame dropped near this one's edge: beside it there
@property(nonatomic) int split;  // the split it is in: 0 none (the whole console), 1 side by side, 2 one above the other
@property(nonatomic, copy) void (^onClose)(int index);             // its front panel closed
- (void)showPanels:(NSArray<NSString *> *)panels front:(NSString *)front title:(NSString *)title content:(NSView *)content;
- (NSSize)leastSize;  // its panels' largest least size, with its header
- (NSMenu *)actionsMenu;  // its header's context menu: the frame's actions, made now by the ⋯ menu's own builder
- (void)retitle;          // its header's texts in the language now chosen (its tooltips, VoiceOver's names, its menu's panels)
@end

// A frame's header: its menu (or its tabs), title and close button, and a handle to drag the frame
// by: onto the middle of another frame the two swap; onto its header the frame becomes a tab
// there; near one of its edges it goes beside it there, that region split in two (the frame's
// menus do each from the keyboard and VoiceOver). Sides as layout::Side: 0 left, 1 right, 2 top,
// 3 bottom.
static NSPasteboardType const kFramePasteboardType = @"org.nextpad.adiflint.frame";

@interface ADIFConsoleHeader : NSView <NSDraggingSource>
@property(nonatomic) int index;
@end

@implementation ADIFConsoleHeader {
    NSPoint _down;
}
- (void)mouseDown:(NSEvent *)event {
    _down = [self convertPoint:event.locationInWindow fromView:nil];
}
- (void)mouseDragged:(NSEvent *)event {
    NSPoint at = [self convertPoint:event.locationInWindow fromView:nil];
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
    [self addCursorRect:self.bounds cursor:NSCursor.openHandCursor];
}
// Its context menu is its frame's actions, the ⋯ menu's items (HIG, Pull-down buttons: not every action in the pull-down alone). The
// console's window brings a right-click or Control-click anywhere on the header here (ADIFConsoleWindow's sendEvent:).
- (NSMenu *)menuForEvent:(NSEvent *)event {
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

@implementation ADIFConsoleFrame {
    NSTextField *_title;
    NSPopUpButton *_choice;
    NSSegmentedControl *_tabs;
    NSButton *_close;
    NSPopUpButton *_more;  // the frame's actions: Add Tab, Move to Its Own Frame, Close
    NSScrollView *_scroll;
    ADIFConsoleHeader *_header;
    NSView *_body;  // the scroll view's document: as big as the frame, or the content's least size when that is more
    NSView *_content;
    NSArray<NSLayoutConstraint *> *_least;  // the content's least width and height while it is here (on the content view itself)
    NSLayoutConstraint *_titleAfterChoice, *_titleAfterTabs;
    NSView *_dropMark;  // over the header while a frame dropped there would become a tab
    NSView *_edgeMark;  // over the half of the body a frame dropped near that edge would take
}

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
    [self registerForDraggedTypes:@[ kFramePasteboardType ]];
    _title = [NSTextField labelWithString:@""];
    _title.font = theme::small(NSFontWeightSemibold);
    _title.textColor = theme::faint();
    _title.lineBreakMode = NSLineBreakByTruncatingTail;
    _title.translatesAutoresizingMaskIntoConstraints = NO;
    [_title setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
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
    _tabs = [NSSegmentedControl segmentedControlWithLabels:@[] trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(tabChosen:)];
    _tabs.controlSize = NSControlSizeSmall;
    _tabs.font = theme::small();
    _tabs.segmentStyle = NSSegmentStyleSeparated;
    _tabs.identifier = @"frame.tabs";
    _tabs.translatesAutoresizingMaskIntoConstraints = NO;
    _tabs.hidden = YES;
    // A circled x drawn at the size it shows. Each of the header's controls is hit within 20 points square at least (HIG,
    // Accessibility: 20 × 20 on macOS), its drawing as it was: the close button and ⋯ are 20-point squares round where they were 16
    // points high (an image-only button draws its image at its own size, centred), the menu of what it shows and the tabs 20 high.
    NSImage *x = [[NSImage imageWithSystemSymbolName:@"xmark.circle.fill" accessibilityDescription:nil]
        imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:12 weight:NSFontWeightRegular]];
    _close = [NSButton buttonWithImage:x ?: [NSImage imageNamed:NSImageNameStopProgressFreestandingTemplate] target:self action:@selector(closePressed:)];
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
    for (NSView *v in @[ _dropMark, _title, _choice, _tabs, _more, _close, rule ]) [header addSubview:v];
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
    [NSLayoutConstraint activateConstraints:@[
        [header.topAnchor constraintEqualToAnchor:self.topAnchor],
        [header.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [header.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [header.heightAnchor constraintEqualToConstant:kHeaderHeight],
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
                      @"of the console, close");
    _more.accessibilityLabel = T(@"Frame actions");
    self.accessibilityLabel = nameOf(_front);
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
    return NSMakeSize(m.width, m.height + kHeaderHeight);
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
    if ([extra hasPrefix:name]) extra = [[extra substringFromIndex:name.length] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    _title.stringValue = extra;
    self.accessibilityLabel = name;
    [_choice selectItemAtIndex:[self choiceOf:front]];
    // One panel: its menu; more: a tab each.
    BOOL tabbed = _panels.count > 1;
    _choice.hidden = tabbed;
    _tabs.hidden = !tabbed;
    _titleAfterChoice.active = !tabbed;
    _titleAfterTabs.active = tabbed;
    if (tabbed) {  // each tab its panel's, in order (tabChosen: reads it by its place)
        _tabs.segmentCount = (NSInteger)_panels.count;
        for (NSUInteger i = 0; i < _panels.count; ++i) {
            [_tabs setLabel:nameOf(_panels[i]) forSegment:(NSInteger)i];
            if ([_panels[i] isEqual:front]) _tabs.selectedSegment = (NSInteger)i;
        }
    }
    _close.toolTip = [self closeTip];
    if (content && content == _content && content.superview == _body) return;
    if (_content.superview == _body) [_content removeFromSuperview];  // not when another frame has taken it
    // Its least size leaves with it, here or under another frame: the two constraints are on the content view itself, so
    // removing the view from the frame keeps them, and an undocked window would keep the console's least size.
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

// The actions menu, as the frame is now: each panel not here to add as a tab; the tab in front
// to a frame of its own (with more than one); close the one in front.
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
    for (auto [title, ident, side] : {std::tuple{N(@"Split Right"), @"frame.actions.splitright", 1}, std::tuple{N(@"Split Down"), @"frame.actions.splitdown", 3}}) {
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
    NSMenuItem *split = [menu addItemWithTitle:TF(@"Move {panel} to Its Own Frame", @{@"panel" : front}) action:@selector(splitChosen:) keyEquivalent:@""];
    split.target = self;
    split.identifier = @"frame.actions.split";
    // The frames of its split side by side or one above the other; the frame to an edge of the console.
    [menu addItem:NSMenuItem.separatorItem];
    for (auto [title, ident, kind] : {std::tuple{N(@"Side by Side"), @"frame.actions.sidebyside", 1}, std::tuple{N(@"One Above the Other"), @"frame.actions.oneabove", 2}}) {
        NSMenuItem *mi = [menu addItemWithTitle:T(title) action:@selector(alignChosen:) keyEquivalent:@""];
        mi.target = self;
        mi.tag = kind;
        mi.identifier = ident;
        mi.state = self.split == kind ? NSControlStateValueOn : NSControlStateValueOff;
    }
    NSMenu *edges = [[NSMenu alloc] initWithTitle:T(@"Move Frame")];
    for (auto [title, side] : {std::pair{N(@"To the Left Edge"), 0}, std::pair{N(@"To the Right Edge"), 1}, std::pair{N(@"To the Top Edge"), 2}, std::pair{N(@"To the Bottom Edge"), 3}}) {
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
    // Its panel's own settings, where the panel table names a Settings page for them: "{Panel} Settings..." (no gear in the header:
    // HIG, Settings, keeps settings buttons out of toolbars).
    if (const panels::Spec *s = specOf(_front); s && s->settings) {
        [menu addItem:NSMenuItem.separatorItem];
        NSMenuItem *settings = [menu addItemWithTitle:TF(@"{panel} Settings…", @{@"panel" : front}) action:@selector(settingsChosen:)
                                        keyEquivalent:@""];
        settings.target = self;
        settings.identifier = @"frame.actions.settings";
    }
    [menu addItem:NSMenuItem.separatorItem];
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

- (void)settingsChosen:(id)sender {
    if (const panels::Spec *s = specOf(_front)) panels::showSettings(*s);
}

// Another frame dragged here by its header: over this one's header it would become a tab here;
// near an edge of its body (its outer quarter) it would go beside it there; over the middle the
// two would swap. Marked while it is over, then done on the drop.
- (int)draggedFrom:(id<NSDraggingInfo>)info {
    NSString *v = [info.draggingPasteboard stringForType:kFramePasteboardType];
    return v ? v.intValue : -1;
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
    int from = [self draggedFrom:info];
    BOOL ok = from >= 0 && from != self.index;
    [self markDrop:ok ? [self dropKind:info] : 0];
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
    int from = [self draggedFrom:info];
    if (from < 0 || from == self.index) return NO;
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

// ── The layout's window ──

@interface ADIFConsoleWindow : NSWindow
@property(nonatomic, copy) BOOL (^keyEquivalent)(NSEvent *event);
@end

@implementation ADIFConsoleWindow
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    if (self.keyEquivalent && self.keyEquivalent(event)) return YES;
    return [super performKeyEquivalent:event];
}
// A right-click or Control-click anywhere on a frame's header shows the header's menu (its menuForEvent:), over its controls too:
// left to them, a pop-up opens its own menu on a Control-click and a label or the tabs keep a right-click from the header.
- (void)sendEvent:(NSEvent *)event {
    BOOL menuClick = event.type == NSEventTypeRightMouseDown ||
                     (event.type == NSEventTypeLeftMouseDown && (event.modifierFlags & NSEventModifierFlagControl));
    NSView *content = self.contentView;
    if (menuClick && content.superview) {
        NSView *header = [content hitTest:[content.superview convertPoint:event.locationInWindow fromView:nil]];
        while (header && ![header isKindOfClass:ADIFConsoleHeader.class]) header = header.superview;
        if (NSMenu *menu = [header menuForEvent:event]) {
            [NSMenu popUpContextMenu:menu withEvent:event forView:header];
            return;
        }
    }
    [super sendEvent:event];
}
@end

@interface ADIFConsole : NSObject <NSWindowDelegate, NSSplitViewDelegate, NSMenuDelegate, NSMenuItemValidation>
@property(nonatomic, readonly) BOOL active;
@property(nonatomic, readonly) NSWindow *host;
@property(nonatomic, copy) void (^onChange)(BOOL active);
+ (instancetype)shared;
- (BOOL)open;
- (BOOL)openActivation;
- (BOOL)openLogging;
- (NSMenuItem *)optionsMenuItem;
- (void)retitleMenu;
- (void)abandon;
- (void)closeLayout;
- (void)presetChosen:(NSMenuItem *)sender;
- (BOOL)shows:(NSString *)panel;
- (void)setStatus:(NSString *)text;
@end

// The console: its arrangement (adif::layout; saved as `consoleLayout`, and the preset it came from
// as `consoleLayoutPreset`; a saved layout of another version, a newer build's, is read as nothing
// and kept as it is), shown as a tree of split views whose leaves are frames, one per stack
// of panels. Each panel's content is a view controller in its panel host (PanelHost.h): adopted, it is
// a child of the console window's and its view sits in its frame (the front one of a stack shows; the
// others wait behind their tabs), and the panel shows, hides and is asked through its host. Only what
// has been adopted is shown; a panel in the arrangement that hasn't opened yet (New QSO before an
// activation's log exists) takes its place when it opens. A panel not in the arrangement opens as a
// window of its own, unless it was closed from the console: then it goes back to its place there
// (kept in the arrangement). Each layout keeps your changes to it (Restore Default Layout forgets
// them), and the frames are kept at least as big as their panels need.
@implementation ADIFConsole {
    ADIFConsoleWindow *_host;
    NSView *_treeHolder;
    NSTextField *_statusText, *_statusClock;
    NSTimer *_clock;
    layout::Arrangement _layout;
    std::map<std::string, layout::Arrangement> _adjusted;  // each layout as you changed it, by its id (`consoleLayoutsAdjusted`)
    std::string _presetId;  // the layout it started from, built in or yours ("mine:" and its name); Console Layout Options ticks it
    std::vector<layout::Named> _mine;  // your own layouts (Save Layout As...), kept as `consoleLayouts`
    std::map<std::string, layout::Arrangement> _styleLayouts;  // a style's own (its Save), by the style's id
    layout::Arrangement _beforeStyle;  // the console before a style last arranged it (Restore Previous Layout)
    std::string _beforeStyleId;
    BOOL _beforeStyleActive, _hasBeforeStyle;
    BOOL _builtListShows;  // the frames were sized with the Map's list showing
    BOOL _rebuilding;
    BOOL _loaded;
    BOOL _active, _batching, _closing, _sizing, _saveQueued;
    std::string _builtShape;  // the tree the frames were built for
    NSView *_root;            // the frames' tree
    NSMutableArray<ADIFConsoleFrame *> *_frames;               // one per stack shown, in order
    NSMutableDictionary<NSString *, NSView *> *_content;   // the adopted panels' views, by id, while in the console
    NSMapTable<NSString *, ADIFPanelHost *> *_hosts;       // the adopted panels' hosts, by id, while in the console (PanelHost.h)
    NSMapTable<NSView *, NSNumber *> *_shares;             // each frame's or split's share of its split
    NSMenu *_optionsMenu;
    NSMenuItem *_optionsMenuItem;
    ADIFConsoleToolbar *_toolbar;  // its window's (ConsoleToolbar.h)
    NSMapTable<ADIFConsoleFrame *, NSString *> *_told;  // what VoiceOver was last told each frame holds, and where (tellLayoutChanged)
    NSInteger _rebuilds, _layoutPosts;                   // for the tests: rebuilds run, and layout changes told
    NSArray<ADIFConsoleFrame *> *_layoutElements;        // the frames the last layout change named
}

+ (instancetype)shared {
    static ADIFConsole *ws;
    if (!ws) ws = [[ADIFConsole alloc] init];
    return ws;
}

- (BOOL)active { return _active; }
- (NSWindow *)host { return _host; }

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _content = [NSMutableDictionary dictionary];
    _hosts = [NSMapTable strongToWeakObjectsMapTable];
    _shares = [NSMapTable weakToStrongObjectsMapTable];
    _told = [NSMapTable weakToStrongObjectsMapTable];
    _frames = [NSMutableArray array];
    return self;
}

// In the arrangement, and adopted: showing (in front, or behind a tab).
- (BOOL)shows:(NSString *)panel {
    return panel && _content[panel] && layout::inConsole(_layout, panel.UTF8String);
}

// What has docked, of what the arrangement holds: the tree shown.
- (layout::Arrangement)shownLayout {
    std::vector<std::string> adopted;
    for (NSString *panel in _content) adopted.push_back(panel.UTF8String);
    return layout::tidy(_layout, adopted);
}

- (const layout::Preset *)presetOf:(NSInteger)index {
    return index >= 0 && (size_t)index < layout::presets().size() ? &layout::presets()[(size_t)index] : nullptr;
}

// ── Settings ──

// Once: the saved arrangement, else the one the console's settings before it describe.
- (void)loadSettings {
    if (_loaded) return;
    _loaded = YES;
    std::string saved = settings::consoleLayout.get();
    std::optional<layout::Arrangement> a = saved.empty() ? std::nullopt : layout::read(saved);
    _layout = a ? *a : layout::migrate(settings::readerOf({&settings::layoutPreset.spec, &settings::layoutItemsV3.spec, &settings::mapSidebar.spec,
                                                           &settings::mapList.spec, &settings::mapSelected.spec}));
    _mine = layout::readNamed(settings::consoleLayouts.get());
    _adjusted = layout::readAdjusted(settings::consoleLayoutsAdjusted.get());
    _presetId = settings::consoleLayoutPreset.get();
    if (!saved.empty() && ![self arrangementFor:_presetId]) _presetId.clear();  // yours, since deleted: none ticked
    if (saved.empty() && !layout::preset(_presetId)) _presetId = layout::standardPreset(settings::layoutPreset.get()).id;  // migrate's
    // The Map's panes, kept on their own before they were part of the arrangement: moved in, once.
    static const std::pair<const settings::Flag *, const char *> kOldPanes[] = {
        {&settings::mapSidebar, "sidebar"}, {&settings::mapList, "list"}, {&settings::mapSelected, "selected"}};
    bool moved = false;
    for (const auto &[kept, pane] : kOldPanes) {
        std::string v = kept->text();
        if (v != "0" && v != "1") continue;
        _layout = layout::setPane(_layout, layout::kMap, pane, v == "1");
        kept->clear();
        moved = true;
    }
    if (moved) [self saveSettings];
}

// A layout by its id: built in, yours ("mine:" and its name), or a style's own ("style:" and its id).
- (const layout::Arrangement *)arrangementFor:(const std::string &)id {
    if (const layout::Preset *p = layout::preset(id)) return &p->arrangement;
    if (id.rfind("style:", 0) == 0) {
        std::string style = id.substr(6);
        if (!_styleLayouts.count(style))
            if (std::optional<layout::Arrangement> a = layout::read(settings::consoleStyleLayout.text(styleLayoutOf(style))))
                _styleLayouts[style] = *a;
        auto it = _styleLayouts.find(style);
        return it == _styleLayouts.end() ? nullptr : &it->second;
    }
    if (id.rfind("mine:", 0) != 0) return nullptr;
    const layout::Named *n = layout::findNamed(_mine, id.substr(5));
    return n ? &n->arrangement : nullptr;
}

- (void)saveSettings {
    // An arrangement saved by a newer build (another version) stays as it is, and the layout it came from with it.
    if (layout::savedAs(settings::consoleLayout.get()) != layout::Saved::anotherVersion) {
        settings::consoleLayout.set(layout::write(_layout));
        settings::consoleLayoutPreset.set(_presetId);
    }
    [self noteAdjusted];
    [self showLayoutInForce];  // every change of the layout in force is saved here
}

// The toolbar's layout menu names the layout in force: a built-in one by its name (a style's own, kept by its Save, by its style's
// layout's), yours by your name for it, none (yours deleted while in force) as Console Layout Options; its tooltip says what it is for.
- (void)showLayoutInForce {
    if (!_toolbar) return;
    NSString *name = T(@"Console Layout Options"), *tip = name;
    bool own = _presetId.rfind("style:", 0) == 0;
    if (const layout::Preset *p = layout::preset(own ? _presetId.substr(6) : _presetId)) {
        name = T(@(p->name));
        tip = own ? T(@"Yours, kept with Save") : T(@(p->description));
    } else if (_presetId.rfind("mine:", 0) == 0) {
        name = ADIFString(_presetId.substr(5));
    }
    [_toolbar showLayout:name tip:tip];
}

// A layout as you changed it, else as it comes (built in, or yours as saved).
- (const layout::Arrangement *)adjustedFor:(const std::string &)id {
    auto it = _adjusted.find(id);
    return it != _adjusted.end() ? &it->second : [self arrangementFor:id];
}

// The console as the layout it came from has it now: kept for that layout, or forgotten when it
// is as the layout comes (a built-in layout's panes aside: they stay as they are). An empty
// console (its last frame closed) changes nothing but where the panels' own windows were left.
- (void)noteAdjusted {
    if (_presetId.empty() || !_loaded) return;
    const layout::Arrangement *base = [self arrangementFor:_presetId];
    if (!base) return;
    layout::Arrangement now = _layout, plain = *base;
    if (layout::shown(_layout).empty()) {
        now = *[self adjustedFor:_presetId];
        now.frames = _layout.frames;
    }
    if (layout::preset(_presetId)) plain.panes = now.panes;
    auto it = _adjusted.find(_presetId);
    bool changed = now == plain ? it != _adjusted.end() : it == _adjusted.end() || it->second != now;
    if (!changed) return;
    if (now == plain) _adjusted.erase(it);
    else _adjusted[_presetId] = now;
    keepLayoutText(settings::consoleLayoutsAdjusted, layout::writeAdjusted(_adjusted));
}

// Restore Default Layout: the chosen layout's original or saved arrangement, with changes forgotten, its panels' own windows' places
// among them. The tool windows belong to no layout: Reset Tool Windows is theirs.
- (void)resetLayout:(id)sender {
    [self loadSettings];
    windowing::settleFrames();  // a window just moved is in what is forgotten
    if (!_adjusted.erase(_presetId)) return;
    keepLayoutText(settings::consoleLayoutsAdjusted, layout::writeAdjusted(_adjusted));
    if (_active) {
        [self applyPreset:_presetId];
    } else {
        [self takePreset:_presetId];
        [self saveSettings];
        windowing::placePanelWindows();
    }
    windowing::resetPanelWindows();
}

// Reset Tool Windows: each tool's window and Settings' centred at its first size, whatever the layout.
- (void)resetToolWindows:(id)sender {
    windowing::resetToolWindows();
}

- (void)forgetAdjusted:(const std::string &)id {
    if (_adjusted.erase(id)) keepLayoutText(settings::consoleLayoutsAdjusted, layout::writeAdjusted(_adjusted));
}

// While a divider is dragged: saved once it rests.
- (void)queueSave {
    if (_saveQueued) return;
    _saveQueued = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        self->_saveQueued = NO;
        [self saveSettings];
    });
}

// ── The window ──

- (void)makeHost {
    if (_host) return;
    _host = [[ADIFConsoleWindow alloc] initWithContentRect:NSMakeRect(0, 0, 1280, 800)
                                                   styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    _host.title = T(@"Operating Console");
    _host.identifier = @"console.window";
    // Its toolbar, before its frame is set: a window takes a toolbar by growing round its content, and the frame kept is the whole
    // window's. Unified with the title bar (11.0).
    [self optionsMenuItem];
    _toolbar = [[ADIFConsoleToolbar alloc] initWithLayouts:_optionsMenu];
    _host.toolbarStyle = NSWindowToolbarStyleUnified;
    _host.toolbar = _toolbar.toolbar;
    [self showLayoutInForce];
    _host.releasedWhenClosed = NO;
    _host.collectionBehavior |= NSWindowCollectionBehaviorFullScreenPrimary;
    _host.autorecalculatesKeyViewLoop = YES;
    _host.delegate = self;
    theme::host(_host);  // the console themes its frames, once
    __weak ADIFConsole *me = self;
    _host.keyEquivalent = ^BOOL(NSEvent *e) { return [me keyEquivalent:e]; };
    if (![_host setFrameUsingName:@"ADIFLoggingLayout"]) [_host setFrame:(_host.screen ?: NSScreen.mainScreen).visibleFrame display:NO];
    [_host setFrameAutosaveName:@"ADIFLoggingLayout"];

    NSView *root = _host.contentView;
    _treeHolder = [[NSView alloc] initWithFrame:NSZeroRect];
    _treeHolder.translatesAutoresizingMaskIntoConstraints = NO;
    // The status bar: the log and what was last done on the left, the UTC time on the right.
    NSView *status = [[NSView alloc] initWithFrame:NSZeroRect];
    status.translatesAutoresizingMaskIntoConstraints = NO;
    NSBox *statusRule = [[NSBox alloc] initWithFrame:NSZeroRect];
    statusRule.boxType = NSBoxSeparator;
    statusRule.translatesAutoresizingMaskIntoConstraints = NO;
    _statusText = [NSTextField labelWithString:gStatus.empty() ? @"" : ADIFString(gStatus)];
    _statusText.font = theme::small();
    _statusText.textColor = theme::faint();
    _statusText.lineBreakMode = NSLineBreakByTruncatingTail;
    _statusText.identifier = @"console.status";
    _statusText.translatesAutoresizingMaskIntoConstraints = NO;
    [_statusText setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    _statusClock = [NSTextField labelWithString:@""];
    _statusClock.font = theme::digits(NSFont.smallSystemFontSize, NSFontWeightRegular);
    _statusClock.textColor = theme::faint();
    _statusClock.identifier = @"console.clock";
    _statusClock.translatesAutoresizingMaskIntoConstraints = NO;
    [_statusClock setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    [_statusClock setContentCompressionResistancePriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    for (NSView *v in @[ statusRule, _statusText, _statusClock ]) [status addSubview:v];
    [root addSubview:_treeHolder];
    [root addSubview:status];
    [NSLayoutConstraint activateConstraints:@[
        [_treeHolder.topAnchor constraintEqualToAnchor:root.topAnchor],
        [_treeHolder.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [_treeHolder.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        [_treeHolder.bottomAnchor constraintEqualToAnchor:status.topAnchor constant:-kADIFMargin],
        [status.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [status.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        [status.bottomAnchor constraintEqualToAnchor:root.bottomAnchor],
        [status.heightAnchor constraintEqualToConstant:kStatusHeight],
        [statusRule.topAnchor constraintEqualToAnchor:status.topAnchor],
        [statusRule.leadingAnchor constraintEqualToAnchor:status.leadingAnchor],
        [statusRule.trailingAnchor constraintEqualToAnchor:status.trailingAnchor],
        [_statusText.leadingAnchor constraintEqualToAnchor:status.leadingAnchor constant:kADIFMargin],
        [_statusText.centerYAnchor constraintEqualToAnchor:status.centerYAnchor],
        [_statusClock.leadingAnchor constraintEqualToAnchor:_statusText.trailingAnchor constant:kADIFSpacing],
        [_statusClock.trailingAnchor constraintEqualToAnchor:status.trailingAnchor constant:-kADIFMargin],
        [_statusClock.centerYAnchor constraintEqualToAnchor:status.centerYAnchor],
    ]];
}

- (BOOL)keyEquivalent:(NSEvent *)event {
    NSView *responder = [_host.firstResponder isKindOfClass:NSView.class] ? (NSView *)_host.firstResponder : nil;
    for (NSString *key in _content) {
        if (!responder || ![responder isDescendantOf:_content[key]]) continue;
        if ([[_hosts objectForKey:key] keyEquivalent:event]) return YES;  // its panel's (the Map's shortcuts), through its host
        if ([_content[key] performKeyEquivalent:event]) return YES;
        // Return and Escape belong to the frame with the focus, not to another frame's buttons.
        NSString *k = event.charactersIgnoringModifiers;
        return k.length == 1 && ([k characterAtIndex:0] == '\r' || [k characterAtIndex:0] == 27);
    }
    return NO;
}

// ── Opening and closing ──

- (BOOL)open {
    return [self openPreset:"" allowEmptyQso:NO];
}

// Start Logging, Start Activation and Start Contest: each its layout and its own set-up (the
// architecture's profiles; ADIFLint.mm and Contest.mm do the set-up). The console opened in the
// layout, or put in it when it is open. An activation's log may be made after it opens.
- (BOOL)openProfile:(const std::string &)layoutId allowEmptyQso:(BOOL)allowEmptyQso {
    if (_active) return [self applyPreset:layoutId], YES;
    return [self openPreset:layoutId allowEmptyQso:allowEmptyQso];
}

- (BOOL)openActivation {
    return [self openProfile:"activation" allowEmptyQso:YES];
}

- (BOOL)openLogging {
    return [self openProfile:"logging" allowEmptyQso:NO];
}

// A layout's arrangement: a built-in one keeps the panes as they are; yours brings its own.
- (void)takePreset:(const std::string &)id {
    windowing::settleFrames();  // a panel's window just moved was left there in the layout before
    const layout::Arrangement *a = [self adjustedFor:id];
    if (!a) return;
    bool mine = !layout::preset(id);
    auto panes = _layout.panes;
    _layout = *a;
    if (!mine) _layout.panes = panes;
    _presetId = id;
    if (mine && gApplyPanes) gApplyPanes();
}

- (BOOL)openPreset:(const std::string &)presetId allowEmptyQso:(BOOL)allowEmptyQso {
    _closing = NO;
    [self loadSettings];
    const layout::Arrangement was = _layout;  // put back if New QSO won't open
    const std::string wasId = _presetId;
    if (!presetId.empty()) [self takePreset:presetId];
    if (!layout::inConsole(_layout, layout::kNewQso) && layout::shown(_layout).empty())  // nothing left: its layout again
        [self takePreset:[self arrangementFor:_presetId] ? _presetId : layout::presets()[0].id];
    [self makeHost];
    _active = YES;
    _batching = YES;
    _builtShape.clear();
    // New QSO first, before the console shows: it must open, unless an activation's log is still to be made (it takes its place when
    // it opens). When it won't (a document that isn't a log; it says why), nothing has been taken in, moved, shown or saved.
    NSString *qso = ADIFString(layout::kNewQso);
    if (layout::inConsole(_layout, layout::kNewQso)) {
        openPanel(qso);
        if (![_hosts objectForKey:qso] && !allowEmptyQso) {
            _batching = NO;
            _active = NO;
            bool panes = _layout.panes != was.panes;
            _layout = was;
            _presetId = wasId;
            if (panes && gApplyPanes) gApplyPanes();  // a layout of yours brings its panes: the Map's as they were
            [self showLayoutInForce];
            return NO;
        }
    }
    [self saveSettings];
    [self startClock];
    [_host makeKeyAndOrderFront:nil];
    for (const std::string &id : inOrder())
        if (id != layout::kNewQso && layout::inConsole(_layout, id)) openPanel(ADIFString(id));
    _batching = NO;
    windowing::placePanelWindows();  // once what the console holds has left its own window: the rest, where the layout has them
    [self rebuild];
    if (self.onChange) self.onChange(YES);
    return YES;
}

- (void)tickClock {
    static NSDateFormatter *f;
    if (!f) {
        f = [[NSDateFormatter alloc] init];
        f.dateFormat = @"yyyy-MM-dd HH:mm:ss 'UTC'";
        f.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
        f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    }
    _statusClock.stringValue = [f stringFromDate:NSDate.date];
}

- (void)startClock {
    [self tickClock];
    if (_clock) return;
    __weak ADIFConsole *me = self;
    _clock = ui::every(1, self, ^(NSTimer *) { [me tickClock]; });
}

- (void)stopClock {
    [_clock invalidate];
    _clock = nil;
}

- (void)setStatus:(NSString *)text {
    _statusText.stringValue = text ?: @"";
}

- (void)abandon {
    [self disownAll:NO];
    [self stopClock];
    _active = NO;
    [_host orderOut:nil];
}

- (void)closeLayout {
    if (!_active) return;
    [self disownAll:YES];
    [self stopClock];
    _active = NO;
    [_host orderOut:nil];
    if (self.onChange) self.onChange(NO);
}

// Each panel's content back in its own window, not shown; those that were showing are told they closed.
- (void)disownAll:(BOOL)closed {
    _closing = YES;
    for (const std::string &id : inOrder()) {
        NSString *panel = ADIFString(id);
        ADIFPanelHost *h = [_hosts objectForKey:panel];
        if (!h) continue;
        BOOL shown = [self shows:panel];
        [self disown:panel];
        if (shown && closed) [self closedHost:h];
    }
    for (ADIFConsoleFrame *f in _frames) [f showPanels:@[] front:nil title:@"" content:nil];
    [_frames removeAllObjects];
    [_root removeFromSuperview];
    _root = nil;
    _builtShape.clear();
    if (gSetListSuppressed) gSetListSuppressed(false);
    _closing = NO;
}

- (void)windowWillClose:(NSNotification *)notification {
    if (notification.object == _host && _active && !_closing) [self closeLayout];
}

// ── The panels' hosts (PanelHost.h): a panel's view controller a child of the console's, its view in its frame ──

// A panel out of the console: told it closed, its content back in its window. Where it was is
// kept, for opening it there again.
- (void)closePanel:(NSString *)panel {
    if (!panel || !layout::inConsole(_layout, panel.UTF8String)) return;
    _layout = layout::closePanel(_layout, panel.UTF8String);
    [self saveSettings];
    [self closedHost:[_hosts objectForKey:panel]];
    [self disown:panel];
    ADIFPanelShownChanged();
    if (layout::shown([self shownLayout]).empty()) {
        [self closeLayout];
        return;
    }
    [self rebuild];
}

// The console window's view controller, the parent of the contained panels': given one over the content view it has, which stays.
- (NSViewController *)controller {
    if (!_host.contentViewController) {
        NSViewController *root = [[NSViewController alloc] initWithNibName:nil bundle:nil];
        NSRect was = _host.frame;
        root.view = _host.contentView;
        _host.contentViewController = root;
        [_host setFrame:was display:NO];
    }
    return _host.contentViewController;
}

// Its place in the arrangement, or the one it was closed from (back there); with neither it stays in its own window, rather than
// put out what is in a frame (New QSO, in the middle of an activation).
- (BOOL)adopt:(ADIFPanelHost *)h {
    NSString *panel = h.panelId;
    if (!_active || _closing || !panel) return NO;
    if (!layout::inConsole(_layout, panel.UTF8String)) {
        if (!_layout.closed.count(panel.UTF8String)) return NO;
        _layout = layout::reopenPanel(_layout, panel.UTF8String);
        [self saveSettings];
    }
    if (!_content[panel]) {
        [h movedToConsole];
        [[self controller] addChildViewController:h.content];
        _content[panel] = h.content.view;
        [_hosts setObject:h forKey:panel];
    }
    if (!_batching) {  // shown: its tab to the front
        _layout = layout::bringToFront(_layout, panel.UTF8String);
        [self saveSettings];
    }
    [self rebuild];
    if (!_batching) [_host makeKeyAndOrderFront:nil];
    ADIFPanelShownChanged();
    return YES;
}

// Out of its frame and no longer the console's child: its own window's content again, not shown.
- (void)disown:(NSString *)panel {
    if (!panel) return;
    ADIFPanelHost *h = [_hosts objectForKey:panel];
    if (!h) return (void)[_content removeObjectForKey:panel];  // none adopted
    [_content[panel] removeFromSuperview];
    [h.content removeFromParentViewController];
    [h movedToWindow];
    [_content removeObjectForKey:panel];
    [_hosts removeObjectForKey:panel];
    ADIFPanelShownChanged();  // the Map's buttons and the Panels menu follow
}

// A panel the console closes is told so (ADIFPanelClosedInConsoleNotification, PanelHost.h): its frame closed (closePanel:), the
// console closed while it showed (disownAll:), and out of a layout (applyArrangement:) or of its frame's menu (assign:to:).
- (void)closedHost:(ADIFPanelHost *)h {
    if (h) [NSNotificationCenter.defaultCenter postNotificationName:ADIFPanelClosedInConsoleNotification object:h];
}

// Its frame closed, its place kept.
- (BOOL)hideHost:(ADIFPanelHost *)h {
    if ([_hosts objectForKey:h.panelId] != h || _closing) return [_hosts objectForKey:h.panelId] == h;
    [self closePanel:h.panelId];
    return YES;
}

- (BOOL)hostShows:(ADIFPanelHost *)h {
    return _active && _host.isVisible && [_hosts objectForKey:h.panelId] == h && [self shows:h.panelId];
}

// Its frame's title, as its host's.
- (void)retitleHost:(ADIFPanelHost *)h {
    for (ADIFConsoleFrame *f in _frames)
        if ([f.front isEqual:h.panelId] && [_hosts objectForKey:h.panelId] == h) [f showPanels:f.panels front:f.front title:h.title content:_content[h.panelId]];
}

// A frame's title: its panel's host's.
- (NSString *)titleOf:(NSString *)panel {
    ADIFPanelHost *h = [_hosts objectForKey:panel];
    return h ? h.title : @"";
}

- (NSString *)frontOf:(int)index {
    return index >= 0 && (NSUInteger)index < _frames.count ? _frames[(NSUInteger)index].front : nil;
}

// A frame dragged onto another's body: the two swap what they show.
- (void)swap:(int)from with:(int)to {
    NSString *a = [self frontOf:from], *b = [self frontOf:to];
    if (!a || !b || [a isEqual:b]) return;
    _layout = layout::swap(_layout, a.UTF8String, b.UTF8String);
    [self saveSettings];
    [self rebuild];
}

// A frame dragged onto another's header: its front panel a tab there.
- (void)stack:(int)from onto:(int)to {
    NSString *a = [self frontOf:from], *b = [self frontOf:to];
    if (!a || !b || [a isEqual:b]) return;
    _layout = layout::moveToTab(_layout, a.UTF8String, b.UTF8String);
    [self saveSettings];
    [self rebuild];
}

// A frame's Split Right or Split Down: `panel` in a frame of its own beside it, the region in two
// (from another frame or tab, or opened into it).
- (void)split:(int)index with:(NSString *)panel side:(int)side {
    NSString *here = [self frontOf:index];
    if (!panel || !here || [panel isEqual:here]) return;
    BOOL inConsole = layout::inConsole(_layout, panel.UTF8String);
    _layout = layout::splitBeside(_layout, panel.UTF8String, here.UTF8String, (layout::Side)side);
    [self saveSettings];
    if (!inConsole) openPanel(panel);  // it docks into its place
    [self rebuild];
    ADIFPanelShownChanged();
}

// A frame's Side by Side or One Above the Other: the frames of its split so.
- (void)align:(int)index kind:(int)kind {
    NSString *here = [self frontOf:index];
    if (!here) return;
    _layout = layout::alignSplit(_layout, here.UTF8String, kind == 2 ? layout::Node::Kind::Column : layout::Node::Kind::Row);
    [self saveSettings];
    [self rebuild];
}

// A frame's Move Frame: to an edge of the console, the whole height or width, as wide (or tall) as
// it needs, between a fifth and a half of the console.
- (void)moveFrame:(int)index toEdge:(int)side {
    NSString *here = [self frontOf:index];
    if (!here) return;
    bool across = side == 0 || side == 1;
    NSSize least = _frames[(NSUInteger)index].leastSize, room = _treeHolder.bounds.size;
    double part = std::clamp(across ? least.width / std::max<CGFloat>(room.width, 1) : least.height / std::max<CGFloat>(room.height, 1), 0.2, 0.5);
    _layout = layout::moveFrame(_layout, here.UTF8String, "", (layout::Side)side, part);
    [self saveSettings];
    [self rebuild];
}

// A frame dropped near another's edge: beside it there, that region in two.
- (void)moveFrame:(int)from beside:(int)to side:(int)side {
    NSString *a = [self frontOf:from], *b = [self frontOf:to];
    if (!a || !b || [a isEqual:b]) return;
    _layout = layout::moveFrame(_layout, a.UTF8String, b.UTF8String, (layout::Side)side);
    [self saveSettings];
    [self rebuild];
}

// A frame's Add Tab: the panel a tab there, from another frame, or opened into it.
- (void)addTab:(NSString *)panel to:(int)index {
    NSString *here = [self frontOf:index];
    if (!panel || !here || [panel isEqual:here]) return;
    BOOL inConsole = layout::inConsole(_layout, panel.UTF8String);
    _layout = inConsole ? layout::moveToTab(_layout, panel.UTF8String, here.UTF8String)
                        : layout::showInConsole(_layout, panel.UTF8String, here.UTF8String);
    [self saveSettings];
    if (!inConsole) openPanel(panel);  // it docks into its place
    [self rebuild];
    ADIFPanelShownChanged();
}

// A frame's Move to Its Own Frame: its tab in front at the end of the console's top row.
- (void)splitOut:(int)index {
    NSString *panel = [self frontOf:index];
    if (!panel || _frames[(NSUInteger)index].panels.count < 2) return;
    _layout = layout::showInConsole(layout::hide(_layout, panel.UTF8String), panel.UTF8String);
    [self saveSettings];
    [self rebuild];
}

- (void)tab:(int)index panel:(NSString *)panel {
    if (!panel) return;
    _layout = layout::bringToFront(_layout, panel.UTF8String);
    [self saveSettings];
    [self rebuild];
}

// A frame's menu: that panel here (nil: Empty). One already in the console swaps places with this frame's.
- (void)assign:(NSString *)panel to:(int)index {
    NSString *old = [self frontOf:index];
    if ([panel isEqual:old] || !old) return;
    if (!panel) return [self closePanel:old];
    if (layout::inConsole(_layout, panel.UTF8String)) {
        _layout = layout::swap(_layout, old.UTF8String, panel.UTF8String);
        [self saveSettings];
        [self rebuild];
        return;
    }
    _layout = layout::hide(layout::showInConsole(_layout, panel.UTF8String, old.UTF8String), old.UTF8String);  // in its place
    [self saveSettings];
    [self closedHost:[_hosts objectForKey:old]];
    [self disown:old];
    openPanel(panel);
    [self rebuild];
    ADIFPanelShownChanged();
}

// A built-in layout: the panels it doesn't hold closed, those it does opened into their places.
- (void)applyPreset:(const std::string &)id {
    [self loadSettings];
    windowing::settleFrames();  // before the layout is read: it may be the one in force, chosen again
    const layout::Arrangement *a = [self adjustedFor:id];
    if (!a) return;
    layout::Arrangement next = *a;
    if (layout::preset(id)) next.panes = _layout.panes;  // a built-in layout keeps the panes as they are; yours brings its own
    [self applyArrangement:next id:id];
}

// An arrangement, as the console's now: what it no longer holds closed, what it holds opened into its place.
- (void)applyArrangement:(const layout::Arrangement &)next id:(const std::string &)id {
    [self loadSettings];
    windowing::settleFrames();  // a panel's window just moved was left there in the layout before
    std::set<std::string> was;  // the panels the console showed
    for (const std::string &id : inOrder())
        if ([self shows:ADIFString(id)]) was.insert(id);
    bool panes = next.panes != _layout.panes;
    _layout = next;
    _presetId = id;
    [self saveSettings];
    if (panes && gApplyPanes) gApplyPanes();
    if (!_active) return windowing::placePanelWindows();
    _batching = YES;
    for (const std::string &id : inOrder()) {
        NSString *panel = ADIFString(id);
        bool in = layout::inConsole(_layout, id);
        if (was.count(id) && !in) {
            [self closedHost:[_hosts objectForKey:panel]];
            [self disown:panel];
        } else if (!was.count(id) && in) {
            openPanel(panel);
        }
    }
    _batching = NO;
    windowing::placePanelWindows();  // the panels in windows of their own, where this layout has them; the tools' stay
    _builtShape.clear();
    [self rebuild];
    ADIFPanelShownChanged();
}

// A layout chosen, the one ticked too: its panels back where it puts them (after tabs, swaps or closes).
- (void)presetChosen:(NSMenuItem *)sender {
    if (const layout::Preset *p = [self presetOf:sender.tag]) [self applyPreset:p->id];
}

// Console Layout Options' frames: in the console (at the end of its top row), or out of it.
- (void)frameToggled:(NSMenuItem *)sender {
    NSString *panel = sender.representedObject;
    if (!panel) return;
    [self loadSettings];
    if (layout::inConsole(_layout, panel.UTF8String)) {
        if (_active) return [self closePanel:panel];
        _layout = layout::closePanel(_layout, panel.UTF8String);
        [self saveSettings];
        return;
    }
    _layout = layout::reopenPanel(_layout, panel.UTF8String);
    [self saveSettings];
    if (!_active) return;
    if (_content[panel]) {  // already adopted (behind nothing: it was out of the arrangement)
        [self rebuild];
        return;
    }
    openPanel(panel);
}

// The frames back to their first sizes: the built-in layout's shares when the console is still its
// shape, else by what each needs.
- (void)resetSizes:(id)sender {
    [self loadSettings];
    const layout::Arrangement *p = [self arrangementFor:_presetId];
    if (p && shapeOf(p->console) == shapeOf(_layout.console)) {
        auto panes = _layout.panes;
        auto fronts = _layout;
        _layout = *p;
        _layout.panes = panes;
        _layout.frames = fronts.frames;  // sizes of the console's frames: the panels' own windows stay where they are
        for (const std::string &id : layout::shown(fronts))  // which tab is in front, as it was
            if (layout::inConsole(fronts, id)) {
                std::vector<const layout::Node *> stacks;
                stacksOf(fronts.console, stacks);
                for (const layout::Node *st : stacks)
                    if (st->front < st->panels.size() && st->panels[st->front] == id) _layout = layout::bringToFront(_layout, id);
            }
    } else {
        std::function<void(layout::Node &)> clear = [&](layout::Node &n) {
            n.share = 0;
            for (layout::Node &c : n.children) clear(c);
        };
        clear(_layout.console);
    }
    [self saveSettings];
    _builtShape.clear();
    [self rebuild];
}

// Console Layout Options as it opens: your layouts listed, the layout in force and the panels in the console ticked; then validated
// (validateMenuItem:), so its items say at once what they will when it shows.
- (void)menuNeedsUpdate:(NSMenu *)menu {
    [self loadSettings];
    if (menu == _optionsMenu) [self fillMine];
    for (NSMenuItem *mi in menu.itemArray) {
        if (mi.action == @selector(presetChosen:)) {
            const layout::Preset *p = [self presetOf:mi.tag];
            mi.state = p && p->id == _presetId ? NSControlStateValueOn : NSControlStateValueOff;
        } else if (mi.action == @selector(frameToggled:)) {
            NSString *panel = mi.representedObject;
            mi.state = panel && layout::inConsole(_layout, panel.UTF8String) ? NSControlStateValueOn : NSControlStateValueOff;
        } else if (mi.action == @selector(mineChosen:)) {
            mi.state = _presetId == "mine:" + std::string([mi.representedObject UTF8String]) ? NSControlStateValueOn : NSControlStateValueOff;
        }
    }
    [menu update];
}

// Console Layout Options' items enabled as the console is now (HIG, Menus: "Show people when a menu item is unavailable"), by AppKit's
// validation of each item's target, as the menu shows and before a key equivalent (one set in App Shortcuts) runs an item: Save Layout
// As... while the console is open, Delete Saved Layout... while a layout of yours is in force, Restore Default Layout once the layout in
// force was changed, Reset Tool Windows once one was left somewhere.
- (BOOL)validateMenuItem:(NSMenuItem *)item {
    [self loadSettings];
    SEL action = item.action;
    if (action == @selector(saveLayoutAs:)) return _active;  // the console as it is
    if (action == @selector(deleteLayoutShown:)) return _presetId.rfind("mine:", 0) == 0 && layout::findNamed(_mine, _presetId.substr(5));
    if (action == @selector(resetLayout:)) return _adjusted.count(_presetId) > 0;  // the layout chosen, changed since
    if (action == @selector(resetToolWindows:)) return windowing::toolWindowsKept();  // one was left somewhere
    return YES;
}

// Delete Saved Layout...'s own action, so validation decides whether it is available (an item holding a submenu has AppKit's
// submenuAction:, which asks no target): choosing it opens its submenu of your layouts, and sends nothing.
- (void)deleteLayoutShown:(id)sender {
}

// Your layouts in the menu: after the save/delete commands.
- (void)fillMine {
    for (NSMenuItem *mi in [_optionsMenu.itemArray copy])
        if ([mi.identifier hasPrefix:@"org.nextpad.adiflint.layouts.mine"]) [_optionsMenu removeItem:mi];
    NSInteger at = 0;
    for (NSUInteger i = 0; i < _optionsMenu.itemArray.count; ++i)
        if ([_optionsMenu.itemArray[i].identifier isEqualToString:@"org.nextpad.adiflint.layouts.delete"]) {
            at = (NSInteger)i + 1;
            break;
        }
    if (!_mine.empty()) {
        NSMenuItem *rule = NSMenuItem.separatorItem;
        rule.identifier = @"org.nextpad.adiflint.layouts.mine.rule";
        [_optionsMenu insertItem:rule atIndex:at++];
    }
    NSMenu *remove = [[NSMenu alloc] initWithTitle:T(@"Delete Saved Layout…")];
    for (const layout::Named &n : _mine) {
        NSMenuItem *mi = [[NSMenuItem alloc] initWithTitle:ADIFString(n.name) action:@selector(mineChosen:) keyEquivalent:@""];
        mi.target = self;
        mi.representedObject = ADIFString(n.name);
        mi.identifier = [@"org.nextpad.adiflint.layouts.mine." stringByAppendingString:ADIFString(n.name)];
        [_optionsMenu insertItem:mi atIndex:at++];
        NSMenuItem *gone = [remove addItemWithTitle:ADIFString(n.name) action:@selector(deleteChosen:) keyEquivalent:@""];
        gone.target = self;
        gone.representedObject = ADIFString(n.name);
    }
    for (NSMenuItem *mi in _optionsMenu.itemArray)
        if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.layouts.delete"]) mi.submenu = remove;
}

- (void)mineChosen:(NSMenuItem *)sender {
    if (sender.representedObject) [self applyPreset:"mine:" + std::string([sender.representedObject UTF8String])];
}

- (void)deleteChosen:(NSMenuItem *)sender {
    std::string name = [sender.representedObject UTF8String] ?: "";
    if (const layout::Named *n = layout::findNamed(_mine, name)) [self forgetAdjusted:"mine:" + n->name];
    _mine = layout::removeNamed(_mine, name);
    keepLayoutText(settings::consoleLayouts, layout::writeNamed(_mine));
    if (layout::sameName(_presetId, "mine:" + name)) _presetId.clear();  // none ticked: the console stays as it is
    [self saveSettings];
}

// The frames' sizes now, as shares of their splits (saved with a layout; a divider dragged records its own).
- (void)recordShares:(NSView *)v {
    if (![v isKindOfClass:NSSplitView.class]) return;
    NSSplitView *s = (NSSplitView *)v;
    layout::Node *n = nodeAt(_layout.console, s.identifier ?: @"");
    double total = 0;
    for (NSView *k in s.subviews) total += s.isVertical ? NSWidth(k.frame) : NSHeight(k.frame);
    if (n && n->children.size() == s.subviews.count && total > 0)
        for (NSUInteger i = 0; i < s.subviews.count; ++i)
            n->children[i].share = (s.isVertical ? NSWidth(s.subviews[i].frame) : NSHeight(s.subviews[i].frame)) / total;
    for (NSView *k in s.subviews) [self recordShares:k];
}

// Save Layout As...: a name for the console as it is, on a sheet; a name you have used replaces that layout.
- (void)saveLayoutAs:(id)sender {
    if (!_active || _host.attachedSheet) return;
    NSWindow *sheet = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 420, 160) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    NSTextField *title = [NSTextField labelWithString:T(@"Save Layout As")];
    title.font = [NSFont boldSystemFontOfSize:NSFont.systemFontSize];
    NSTextField *help = [NSTextField wrappingLabelWithString:T(@"A layout of your own: the console's panels, tabs and frame sizes as they are "
                                                               @"now, and the Map's panes. Console Layout Options lists it with the others.")];
    help.font = theme::small();
    help.textColor = theme::faint();
    NSTextField *name = ADIFTextField(@"Name, e.g. Evening on 40m", 300);
    name.identifier = @"layouts.name";
    if (_presetId.rfind("mine:", 0) == 0) name.stringValue = ADIFString(_presetId.substr(5));  // yours, to save again
    NSButton *cancel = [NSButton buttonWithTitle:T(@"Cancel") target:nil action:nil];
    cancel.keyEquivalent = @"\033";
    cancel.identifier = @"layouts.cancel";
    NSButton *save = [NSButton buttonWithTitle:T(@"Save") target:nil action:nil];
    save.keyEquivalent = @"\r";
    save.identifier = @"layouts.save";
    __weak ADIFConsole *me = self;
    __weak NSWindow *weakSheet = sheet;
    auto retitle = [=] {  // Replace when the name is one of yours
        ADIFConsole *ws = me;
        save.title = ws && layout::findNamed(ws->_mine, layout::cleanName(name.stringValue.UTF8String ?: "")) ? T(@"Replace") : T(@"Save");
    };
    retitle();
    id observer = ui::observe(NSControlTextDidChangeNotification, name, nil, ^(NSNotification *) { retitle(); });
    ADIFOnAction(cancel, ^{ [weakSheet.sheetParent endSheet:weakSheet returnCode:NSModalResponseCancel]; });
    ADIFOnAction(save, ^{
        ADIFConsole *ws = me;
        std::string clean = layout::cleanName(name.stringValue.UTF8String ?: "");
        if (!ws || clean.empty()) return NSBeep();
        [ws keepLayoutAs:clean];
        [weakSheet.sheetParent endSheet:weakSheet returnCode:NSModalResponseOK];
    });
    NSStackView *buttons = [NSStackView stackViewWithViews:@[ cancel, save ]];
    buttons.spacing = kADIFSpacing;
    NSStackView *stack = [NSStackView stackViewWithViews:@[ title, help, name, buttons ]];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.spacing = 10;
    stack.edgeInsets = NSEdgeInsetsMake(16, 18, 16, 18);
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [sheet.contentView addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:sheet.contentView.topAnchor], [stack.leadingAnchor constraintEqualToAnchor:sheet.contentView.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:sheet.contentView.trailingAnchor], [stack.bottomAnchor constraintEqualToAnchor:sheet.contentView.bottomAnchor],
        [help.widthAnchor constraintEqualToConstant:384], [name.widthAnchor constraintEqualToAnchor:help.widthAnchor],
    ]];
    [stack setCustomSpacing:14 afterView:name];
    [buttons.trailingAnchor constraintEqualToAnchor:help.trailingAnchor].active = YES;
    sheet.initialFirstResponder = name;
    ui::sheet(sheet, _host, ^(NSModalResponse) { [NSNotificationCenter.defaultCenter removeObserver:observer]; });
}

// The console as it is, sizes included, kept as your layout of that name (and ticked).
- (void)keepLayoutAs:(const std::string &)name {
    windowing::settleFrames();
    if (_root && layout::shown([self shownLayout]) == layout::shown(_layout)) [self recordShares:_root];
    _mine = layout::saveNamed(_mine, name, _layout);
    keepLayoutText(settings::consoleLayouts, layout::writeNamed(_mine));
    _presetId = "mine:" + layout::findNamed(_mine, name)->name;
    [self saveSettings];
}

// ── Operating styles arrange the panels (the Map's style menu) ──

- (std::string)styleLayoutId:(const std::string &)style {
    std::string own = "style:" + style;
    return [self arrangementFor:own] ? own : style;  // its own (Save), else its built-in layout
}

// The text field being typed in, if any: it keeps the keyboard when a style moves the panels.
- (NSView *)typingField {
    NSResponder *r = NSApp.keyWindow.firstResponder;
    if (![r isKindOfClass:NSTextView.class] || !((NSTextView *)r).isFieldEditor) return nil;
    id field = ((NSTextView *)r).delegate;
    return [field isKindOfClass:NSView.class] ? field : nil;
}

- (void)arrangeForStyle:(const std::string &)style {
    [self loadSettings];
    std::string id = [self styleLayoutId:style];
    if (![self arrangementFor:id]) return;
    windowing::settleFrames();
    _beforeStyle = _layout, _beforeStyleId = _presetId, _beforeStyleActive = _active, _hasBeforeStyle = YES;
    NSView *typing = [self typingField];
    if (_active) [self applyPreset:id];
    else [self openPreset:id allowEmptyQso:YES];  // no log yet: New QSO's place waits for one
    if (typing.window) [typing.window makeFirstResponder:typing];
}

- (void)keepStyleLayout:(const std::string &)style {
    [self loadSettings];
    if (!_active) return;
    windowing::settleFrames();
    if (_root && layout::shown([self shownLayout]) == layout::shown(_layout)) [self recordShares:_root];
    keepStyleLayoutText(style, layout::write(_layout));
    _styleLayouts[style] = _layout;
    _presetId = "style:" + style;
    [self saveSettings];
}

- (void)forgetStyleLayout:(const std::string &)style {
    windowing::settleFrames();  // before, so that nothing kept later brings it back
    keepStyleLayoutText(style, std::string());  // cleared, unless a newer build's
    _styleLayouts.erase(style);
    [self loadSettings];
    [self forgetAdjusted:style];  // its built-in layout as it comes, too
    [self forgetAdjusted:"style:" + style];
}

- (BOOL)styleLayoutDiffers:(const std::string &)style {
    [self loadSettings];
    const layout::Arrangement *a = [self arrangementFor:[self styleLayoutId:style]];
    return _active && a && shapeOf(a->console) != shapeOf(_layout.console);
}

- (BOOL)styleLayoutIsOwn:(const std::string &)style {
    [self loadSettings];
    return [self arrangementFor:"style:" + style] != nullptr;
}

// Restore Previous Layout: the console as it was before the style arranged it (when it was open;
// opened by the style, it stays open: closing it puts each panel back in its window).
- (void)restoreBeforeStyle {
    if (!_hasBeforeStyle) return;
    _hasBeforeStyle = NO;
    if (_beforeStyleActive && _active) [self applyArrangement:_beforeStyle id:_beforeStyleId];
}

// Where a panel's own window was left while the layout in force was: kept with it, as its panes are.
- (NSRect)frameOfPanel:(const char *)panel {
    [self loadSettings];
    std::optional<layout::Frame> f = layout::frameOf(_layout, panel);
    return f ? NSMakeRect(f->x, f->y, f->w, f->h) : NSZeroRect;
}

- (void)keepFrame:(NSRect)frame ofPanel:(const char *)panel {
    [self loadSettings];
    _layout = layout::keepFrame(_layout, panel, {NSMinX(frame), NSMinY(frame), NSWidth(frame), NSHeight(frame)});
    [self saveSettings];
}

// The panes of a panel (the Map's sidebar, list and selected panel), as the arrangement has them.
- (BOOL)paneShown:(const char *)panel pane:(const char *)pane {
    [self loadSettings];
    return layout::paneShown(_layout, panel, pane);
}

- (void)setPane:(const char *)panel pane:(const char *)pane shown:(BOOL)on {
    [self loadSettings];
    if (layout::paneShown(_layout, panel, pane) == (bool)on && _layout.panes.count(panel) && _layout.panes[panel].count(pane)) return;
    _layout = layout::setPane(_layout, panel, pane, on);
    [self saveSettings];
    if (!strcmp(panel, layout::kMap) && !strcmp(pane, "list")) [self rebuild];  // the Map's least size follows its list
}

- (NSMenuItem *)optionsMenuItem {
    if (_optionsMenuItem) return _optionsMenuItem;
    [self loadSettings];
    _optionsMenu = [[NSMenu alloc] initWithTitle:T(@"Console Layout Options")];
    _optionsMenu.delegate = self;
    // Its groups' headings (ui::menuHeading: section headers, in title case), each by its identifier.
    auto heading = [&](NSString *title, NSString *identifier) {
        NSMenuItem *item = ui::menuHeading(T(title));
        item.identifier = identifier;
        [_optionsMenu addItem:item];
    };
    heading(N(@"Standard Layouts"), @"org.nextpad.adiflint.layouts.standard");
    for (size_t i = 0; i < layout::presets().size(); ++i) {
        if (i == layout::standardCount()) {
            [_optionsMenu addItem:NSMenuItem.separatorItem];
            heading(N(@"Operating Layouts"), @"org.nextpad.adiflint.layouts.operating");
        }
        NSMenuItem *mi = [_optionsMenu addItemWithTitle:T(@(layout::presets()[i].name)) action:@selector(presetChosen:) keyEquivalent:@""];
        mi.target = self;
        mi.tag = (NSInteger)i;
        mi.toolTip = T(@(layout::presets()[i].description));
    }
    [_optionsMenu addItem:NSMenuItem.separatorItem];
    NSMenuItem *saveAs = [_optionsMenu addItemWithTitle:T(@"Save Layout As…") action:@selector(saveLayoutAs:) keyEquivalent:@""];
    saveAs.target = self;
    saveAs.identifier = @"org.nextpad.adiflint.layouts.save";
    NSMenuItem *remove = [_optionsMenu addItemWithTitle:T(@"Delete Saved Layout…") action:nil keyEquivalent:@""];
    remove.identifier = @"org.nextpad.adiflint.layouts.delete";
    remove.submenu = [[NSMenu alloc] initWithTitle:T(@"Delete Saved Layout…")];
    remove.target = self;
    remove.action = @selector(deleteLayoutShown:);  // after its submenu, which sets AppKit's own
    [_optionsMenu addItem:NSMenuItem.separatorItem];
    heading(N(@"Visible Panels"), @"org.nextpad.adiflint.layouts.visible");
    // Each panel by its id, in groups of its own order (not the Panels menu's), a separator between them.
    const std::vector<std::vector<const char *>> groups = {
        {layout::kNewQso}, {layout::kLogTable}, {layout::kSpots, layout::kActivity}, {layout::kStaticMap, layout::kQsoDetails},
        {layout::kMap}, {layout::kAids}, {layout::kClocks, layout::kSpotSources, layout::kStation}};
    for (const std::vector<const char *> &group : groups) {
        if (&group != &groups.front()) [_optionsMenu addItem:NSMenuItem.separatorItem];
        for (const char *panel : group) {
            NSMenuItem *mi = [_optionsMenu addItemWithTitle:nameOf(@(panel)) action:@selector(frameToggled:) keyEquivalent:@""];
            mi.target = self;
            mi.representedObject = @(panel);
        }
    }
    [_optionsMenu addItem:NSMenuItem.separatorItem];
    NSMenuItem *resetLayout = [_optionsMenu addItemWithTitle:T(@"Restore Default Layout") action:@selector(resetLayout:) keyEquivalent:@""];
    resetLayout.target = self;
    resetLayout.identifier = @"org.nextpad.adiflint.layouts.reset";
    resetLayout.toolTip = layoutResetTip();
    NSMenuItem *reset = [_optionsMenu addItemWithTitle:T(@"Reset Panel Sizes") action:@selector(resetSizes:) keyEquivalent:@""];
    reset.target = self;
    NSMenuItem *resetTools = [_optionsMenu addItemWithTitle:T(@"Reset Tool Windows") action:@selector(resetToolWindows:) keyEquivalent:@""];
    resetTools.target = self;
    resetTools.identifier = @"org.nextpad.adiflint.layouts.resettools";
    resetTools.toolTip = toolsResetTip();
    _optionsMenuItem = [[NSMenuItem alloc] initWithTitle:T(@"Console Layout Options") action:nil keyEquivalent:@""];
    _optionsMenuItem.submenu = _optionsMenu;
    return _optionsMenuItem;
}

- (void)retitleMenu {
    if (_host) _host.title = T(@"Operating Console");
    [_toolbar retitle];
    [self showLayoutInForce];
    // Each frame's header in the language now chosen; its ⋯ and context menus are made in the language as they open.
    for (ADIFConsoleFrame *f in _frames) [f retitle];
    if (!_optionsMenuItem) return;
    _optionsMenuItem.title = T(@"Console Layout Options");
    _optionsMenu.title = _optionsMenuItem.title;
    for (NSMenuItem *mi in _optionsMenu.itemArray) {
        if (mi.action == @selector(presetChosen:) && [self presetOf:mi.tag]) {
            mi.title = T(@([self presetOf:mi.tag]->name));
            mi.toolTip = T(@([self presetOf:mi.tag]->description));
        } else if (mi.action == @selector(frameToggled:))
            mi.title = nameOf(mi.representedObject);
        else if (mi.action == @selector(resetSizes:))
            mi.title = T(@"Reset Panel Sizes");
        else if (mi.action == @selector(resetLayout:))
            mi.title = T(@"Restore Default Layout"), mi.toolTip = layoutResetTip();
        else if (mi.action == @selector(resetToolWindows:))
            mi.title = T(@"Reset Tool Windows"), mi.toolTip = toolsResetTip();
        else if (mi.action == @selector(saveLayoutAs:))
            mi.title = T(@"Save Layout As…");
        else if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.layouts.delete"])
            mi.title = T(@"Delete Saved Layout…");
        else if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.layouts.standard"])
            mi.title = T(@"Standard Layouts");
        else if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.layouts.operating"])
            mi.title = T(@"Operating Layouts");
        else if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.layouts.visible"])
            mi.title = T(@"Visible Panels");
    }
    for (NSMenuItem *mi in _optionsMenu.itemArray)
        if ([mi.identifier isEqualToString:@"org.nextpad.adiflint.layouts.delete"] && mi.submenu)
            mi.submenu.title = T(@"Delete Saved Layout…");
}

// ── The frames' tree ──

static NSSize minimumOf(NSView *v) {
    if ([v isKindOfClass:ADIFConsoleFrame.class]) return [(ADIFConsoleFrame *)v leastSize];
    if (![v isKindOfClass:NSSplitView.class]) return NSZeroSize;
    NSSplitView *s = (NSSplitView *)v;
    NSSize m = NSZeroSize;
    for (NSView *k in s.subviews) {
        NSSize c = minimumOf(k);
        if (s.isVertical) m.width += c.width + s.dividerThickness, m.height = std::max(m.height, c.height);
        else m.height += c.height + s.dividerThickness, m.width = std::max(m.width, c.width);
    }
    if (s.isVertical) m.width -= s.dividerThickness;
    else m.height -= s.dividerThickness;
    return m;
}

// What a frame or split needs, as its share of the room: at the window's least size each gets its least.
static double weightOf(NSView *v, bool width) {
    NSSize m = minimumOf(v);
    return std::max<CGFloat>(width ? m.width : m.height, 1);
}

- (ADIFConsoleFrame *)newFrame:(int)index {
    __weak ADIFConsole *me = self;
    ADIFConsoleFrame *f = [[ADIFConsoleFrame alloc] initWithFrame:NSMakeRect(0, 0, 300, 300)];
    f.index = index;
    f.onChoose = ^(int at, NSString *panel) { [me assign:panel to:at]; };
    f.onClose = ^(int at) {
        ADIFConsole *ws = me;
        [ws closePanel:[ws frontOf:at]];
    };
    f.onSwap = ^(int from, int to) { [me swap:from with:to]; };
    f.onStack = ^(int from, int to) { [me stack:from onto:to]; };
    f.onTab = ^(int at, NSString *panel) { [me tab:at panel:panel]; };
    f.onAddTab = ^(int at, NSString *panel) { [me addTab:panel to:at]; };
    f.onSplit = ^(int at) { [me splitOut:at]; };
    f.onSplitBeside = ^(int at, NSString *panel, int side) { [me split:at with:panel side:side]; };
    f.onAlign = ^(int at, int kind) { [me align:at kind:kind]; };
    f.onMoveFrame = ^(int at, int side) { [me moveFrame:at toEdge:side]; };
    f.onMoveBeside = ^(int from, int to, int side) { [me moveFrame:from beside:to side:side]; };
    return f;
}

// A node as views: a stack its frame; a row or column a split view (named by its path, for its shares).
- (NSView *)buildNode:(const layout::Node &)n path:(NSString *)path {
    if (n.kind == layout::Node::Kind::Stack) {
        ADIFConsoleFrame *f = [self newFrame:(int)_frames.count];
        [_frames addObject:f];
        if (n.share > 0) [_shares setObject:@(n.share) forKey:f];
        return f;
    }
    NSSplitView *s = [[NSSplitView alloc] initWithFrame:NSMakeRect(0, 0, 400, 400)];
    s.vertical = n.kind == layout::Node::Kind::Row;
    s.dividerStyle = NSSplitViewDividerStyleThin;
    s.delegate = self;
    s.arrangesAllSubviews = YES;
    s.identifier = path;
    for (size_t i = 0; i < n.children.size(); ++i)
        [s addSubview:[self buildNode:n.children[i] path:[NSString stringWithFormat:@"%@%@%zu", path, path.length ? @"." : @"", i]]];
    if (n.share > 0) [_shares setObject:@(n.share) forKey:s];
    return s;
}

// Each split's first sizes: its children's shares when each has one, else what each needs.
- (void)defaultSizes:(NSView *)v {
    if (![v isKindOfClass:NSSplitView.class]) return;
    NSSplitView *s = (NSSplitView *)v;
    bool width = s.isVertical;
    bool shared = true;
    for (NSView *k in s.subviews) shared &= [_shares objectForKey:k] != nil;
    auto weight = [&](NSView *k) { return shared ? [_shares objectForKey:k].doubleValue : weightOf(k, width); };
    double total = 0;
    for (NSView *k in s.subviews) total += weight(k);
    CGFloat room = (width ? NSWidth(s.bounds) : NSHeight(s.bounds)) - s.dividerThickness * (s.subviews.count - 1);
    double sofar = 0;
    for (NSUInteger i = 0; i + 1 < s.subviews.count && total > 0; ++i) {
        sofar += weight(s.subviews[i]);
        [s setPosition:std::round(room * sofar / total) + s.dividerThickness * i ofDividerAtIndex:(NSInteger)i];
    }
    [s layoutSubtreeIfNeeded];
    for (NSView *k in s.subviews) [self defaultSizes:k];
}

// Each split's frames at least their least sizes: those short of it grown, the room taken from the
// others in proportion to what they have above theirs. Not saved as shares: the layout keeps its own.
- (void)fitFrames:(NSView *)v {
    if (![v isKindOfClass:NSSplitView.class]) return;
    NSSplitView *s = (NSSplitView *)v;
    bool width = s.isVertical;
    NSUInteger n = s.subviews.count;
    std::vector<CGFloat> size(n), least(n);
    CGFloat lacking = 0, spare = 0;
    for (NSUInteger i = 0; i < n; ++i) {
        NSSize m = minimumOf(s.subviews[i]);
        size[i] = width ? NSWidth(s.subviews[i].frame) : NSHeight(s.subviews[i].frame);
        least[i] = width ? m.width : m.height;
        if (size[i] < least[i]) lacking += least[i] - size[i];
        else spare += size[i] - least[i];
    }
    if (lacking > 0.5 && spare > 0) {
        CGFloat take = std::min(lacking, spare), at = 0;
        for (NSUInteger i = 0; i < n; ++i) size[i] = size[i] < least[i] ? least[i] : size[i] - (size[i] - least[i]) / spare * take;
        BOOL was = _sizing;
        _sizing = YES;
        for (NSUInteger i = 0; i + 1 < n; ++i) {
            at += size[i];
            [s setPosition:std::round(at) ofDividerAtIndex:(NSInteger)i];
            at += s.dividerThickness;
        }
        [s layoutSubtreeIfNeeded];
        _sizing = was;
    }
    for (NSView *k in s.subviews) [self fitFrames:k];
}

- (void)rebuild {
    if (!_active || _batching || _closing || _rebuilding) return;
    _rebuilding = YES;
    ++_rebuilds;
    layout::Arrangement shown = [self shownLayout];
    // The Map's own list hidden while a table of the same records (the Log Table, or the spots) is beside it.
    bool listBeside = layout::inConsole(shown, layout::kMap) && (layout::inConsole(shown, layout::kLogTable) || layout::inConsole(shown, layout::kSpots));
    gMapListShows = layout::inConsole(shown, layout::kMap) && !listBeside && layout::paneShown(_layout, layout::kMap, "list");
    if (gMapListShows != _builtListShows) _builtShape.clear();  // the Map's least size changed: sized afresh
    _builtListShows = gMapListShows;
    std::vector<const layout::Node *> stacks;
    stacksOf(shown.console, stacks);
    std::string shape = shapeOf(shown.console);
    if (shape != _builtShape) {
        _builtShape = shape;
        for (ADIFConsoleFrame *f in _frames) [f showPanels:@[] front:nil title:@"" content:nil];
        [_frames removeAllObjects];
        [_root removeFromSuperview];
        _root = nil;
        if (!stacks.empty()) {
            _sizing = YES;
            _root = [self buildNode:shown.console path:@""];
            _root.translatesAutoresizingMaskIntoConstraints = NO;
            [_treeHolder addSubview:_root];
            [NSLayoutConstraint activateConstraints:@[
                [_root.topAnchor constraintEqualToAnchor:_treeHolder.topAnchor],
                [_root.leadingAnchor constraintEqualToAnchor:_treeHolder.leadingAnchor],
                [_root.trailingAnchor constraintEqualToAnchor:_treeHolder.trailingAnchor],
                [_root.bottomAnchor constraintEqualToAnchor:_treeHolder.bottomAnchor],
            ]];
            // The window at least as big as the new tree needs before its frames are sized, so none starts below its least.
            NSSize least = minimumOf(_root);
            _host.contentMinSize = NSMakeSize(std::max<CGFloat>(least.width, 480), least.height + kStatusHeight + kADIFMargin);
            NSSize now = _host.contentView.frame.size;
            if (now.width < _host.contentMinSize.width || now.height < _host.contentMinSize.height)
                [_host setContentSize:NSMakeSize(std::max(now.width, _host.contentMinSize.width), std::max(now.height, _host.contentMinSize.height))];
            [_host.contentView layoutSubtreeIfNeeded];
            [self defaultSizes:_root];
            _sizing = NO;
        }
    }
    // Each stack's panels in its frame, the front one's content showing.
    for (size_t i = 0; i < stacks.size() && i < _frames.count; ++i) {
        NSMutableArray<NSString *> *ids = [NSMutableArray array];
        for (const std::string &id : stacks[i]->panels) [ids addObject:ADIFString(id)];
        NSString *front = ADIFString(stacks[i]->panels[std::min(stacks[i]->front, stacks[i]->panels.size() - 1)]);
        [_frames[i] showPanels:ids front:front title:[self titleOf:front] content:_content[front]];
        layout::Node::Kind in = layout::splitOf(shown, stacks[i]->panels.front());
        _frames[i].split = in == layout::Node::Kind::Row ? 1 : in == layout::Node::Kind::Column ? 2 : 0;
    }
    NSSize m = _root ? minimumOf(_root) : NSZeroSize;
    _host.contentMinSize = NSMakeSize(std::max<CGFloat>(m.width, 480), m.height + kStatusHeight + kADIFMargin);
    // A panel in a frame smaller than it needs (chosen there, swapped or split in): the window at
    // least the frames' least size, then each frame at least its own, the room taken from the others.
    if (_root) {
        NSSize now = _host.contentView.frame.size;
        if (now.width < _host.contentMinSize.width || now.height < _host.contentMinSize.height)
            [_host setContentSize:NSMakeSize(std::max(now.width, _host.contentMinSize.width), std::max(now.height, _host.contentMinSize.height))];
        [_host.contentView layoutSubtreeIfNeeded];
        [self fitFrames:_root];
        [_host.contentView layoutSubtreeIfNeeded];  // the panels in the frames moved, laid out too
    }
    // Keep the standalone Map's list in its normal state; the Static Map has no log list.
    if (gSetListSuppressed) gSetListSuppressed(listBeside);
    [self tellLayoutChanged];
    _rebuilding = NO;
    [ADIFPanelHost contentsPlaced:_hosts.objectEnumerator.allObjects];  // the keyboard one asked for while it had no window
}

// VoiceOver told when the rebuild changed what the console shows (HIG, VoiceOver: "Inform VoiceOver when visible content or layout
// changes occur"): once for the rebuild, not for each frame, on the console's window, naming the frames added or changed (a frame made
// anew, or holding other panels, another in front, or moved or resized), as NSAccessibilityLayoutChangedNotification's user info
// asks (NSAccessibilityUIElementsKey). Nothing changed, nothing told. No words of its own: VoiceOver reads the frames it is given.
- (void)tellLayoutChanged {
    NSMutableArray<ADIFConsoleFrame *> *changed = [NSMutableArray array];
    for (ADIFConsoleFrame *f in _frames) {
        NSString *now = [NSString stringWithFormat:@"%@ %@ %@", [f.panels componentsJoinedByString:@","], f.front ?: @"", NSStringFromRect(f.frame)];
        if (![[_told objectForKey:f] isEqualToString:now]) [changed addObject:f];
        [_told setObject:now forKey:f];
    }
    if (!changed.count) return;
    ++_layoutPosts;
    _layoutElements = [changed copy];
    NSAccessibilityPostNotificationWithUserInfo(_host, NSAccessibilityLayoutChangedNotification, @{NSAccessibilityUIElementsKey : changed});
}

// ── Split delegate: no frame below its least size; a divider dragged keeps its shares ──

- (CGFloat)splitView:(NSSplitView *)s constrainMinCoordinate:(CGFloat)proposed ofSubviewAt:(NSInteger)i {
    NSView *v = s.subviews[(NSUInteger)i];
    NSSize m = minimumOf(v);
    return (s.isVertical ? NSMinX(v.frame) + m.width : NSMinY(v.frame) + m.height);
}

- (CGFloat)splitView:(NSSplitView *)s constrainMaxCoordinate:(CGFloat)proposed ofSubviewAt:(NSInteger)i {
    NSView *next = s.subviews[(NSUInteger)i + 1];
    NSSize m = minimumOf(next);
    return (s.isVertical ? NSMaxX(next.frame) - m.width : NSMaxY(next.frame) - m.height) - s.dividerThickness;
}

- (void)splitViewDidResizeSubviews:(NSNotification *)notification {
    NSSplitView *s = notification.object;
    // Only a divider dragged (not the window resized, nor the frames' first sizes), and only while
    // the tree shown is the whole arrangement (its paths then name the same nodes).
    if (_sizing || _batching || !_active || _host.inLiveResize || NSApp.currentEvent.type != NSEventTypeLeftMouseDragged) return;
    if (layout::shown([self shownLayout]) != layout::shown(_layout)) return;
    layout::Node *n = nodeAt(_layout.console, s.identifier ?: @"");
    if (!n || n->children.size() != s.subviews.count) return;
    double total = 0;
    for (NSView *k in s.subviews) total += s.isVertical ? NSWidth(k.frame) : NSHeight(k.frame);
    if (total <= 0) return;
    for (NSUInteger i = 0; i < s.subviews.count; ++i)
        n->children[i].share = (s.isVertical ? NSWidth(s.subviews[i].frame) : NSHeight(s.subviews[i].frame)) / total;
    [self queueSave];
}

#pragma mark - The tests' interface

// The harness reaches this through the runtime; no header names it. How many rebuilds have run, how many told VoiceOver of a layout
// change (tellLayoutChanged), the frames the last one named and the window it was told on.
+ (NSDictionary *)layoutChangesForTests {
    ADIFConsole *c = self.shared;
    return @{@"rebuilds" : @(c->_rebuilds), @"posts" : @(c->_layoutPosts), @"elements" : c->_layoutElements ?: @[],
             @"window" : c->_host ?: NSNull.null};
}

@end

// ── What the panels' hosts and the menu call ──

namespace console {

static std::function<void(bool)> gOnChange;

bool active() { return ADIFConsole.shared.active; }

bool open() {
    if (ADIFConsole.shared.active) return true;
    ADIFConsole *ws = ADIFConsole.shared;
    ws.onChange = ^(BOOL on) {
        if (gOnChange) gOnChange(on);
    };
    return [ws open];
}

bool openActivation() {
    ADIFConsole *ws = ADIFConsole.shared;
    ws.onChange = ^(BOOL on) {
        if (gOnChange) gOnChange(on);
    };
    return [ws openActivation];
}

bool openContest() {
    ADIFConsole *ws = ADIFConsole.shared;
    ws.onChange = ^(BOOL on) {
        if (gOnChange) gOnChange(on);
    };
    return [ws openProfile:"contest" allowEmptyQso:NO];
}

bool openLogging() {
    ADIFConsole *ws = ADIFConsole.shared;
    ws.onChange = ^(BOOL on) {
        if (gOnChange) gOnChange(on);
    };
    return [ws openLogging];
}

void abandon() { [ADIFConsole.shared abandon]; }

void close() { [ADIFConsole.shared closeLayout]; }

NSMenuItem *optionsMenuItem() { return [ADIFConsole.shared optionsMenuItem]; }

void retitleMenu() { [ADIFConsole.shared retitleMenu]; }

void setStatus(const std::string &text) {
    gStatus = text;
    [ADIFConsole.shared setStatus:ADIFString(text)];
}

void setApplyPanesHandler(void (^handler)(void)) { gApplyPanes = handler; }

void setListSuppressedHandler(void (^handler)(bool on)) { gSetListSuppressed = handler; }

void setOnChange(std::function<void(bool)> onChange) { gOnChange = std::move(onChange); }

bool paneShown(const char *panel, const char *pane) { return [ADIFConsole.shared paneShown:panel pane:pane]; }

NSRect panelFrame(const char *panel) { return [ADIFConsole.shared frameOfPanel:panel]; }

void keepPanelFrame(const char *panel, NSRect frame) { [ADIFConsole.shared keepFrame:frame ofPanel:panel]; }

bool stylesArrange() { return settings::stylesArrangePanels.get(); }

void setStylesArrange(bool on) { settings::stylesArrangePanels.set(on); }

void styleChosen(const std::string &style) {
    if (!style.empty() && stylesArrange()) [ADIFConsole.shared arrangeForStyle:style];
}

void keepStyleLayout(const std::string &style) {
    if (stylesArrange()) [ADIFConsole.shared keepStyleLayout:style];
}

void forgetStyleLayout(const std::string &style) { [ADIFConsole.shared forgetStyleLayout:style]; }

bool styleLayoutDiffers(const std::string &style) { return stylesArrange() && [ADIFConsole.shared styleLayoutDiffers:style]; }

void restoreBeforeStyle() { [ADIFConsole.shared restoreBeforeStyle]; }

std::string styleLayoutName(const std::string &style) {
    if (!stylesArrange()) return tr("Not arranged: Arrange Panels is off");
    if ([ADIFConsole.shared styleLayoutIsOwn:style]) return tr("Yours, kept with Save");
    const adif::layout::Preset *p = adif::layout::preset(style);
    return p ? tr(p->description) : std::string();
}

void setPane(const char *panel, const char *pane, bool shown) { [ADIFConsole.shared setPane:panel pane:pane shown:shown]; }

bool adopt(ADIFPanelHost *host) { return [ADIFConsole.shared adopt:host]; }

bool hide(ADIFPanelHost *host) { return [ADIFConsole.shared hideHost:host]; }

bool visible(ADIFPanelHost *host) { return [ADIFConsole.shared hostShows:host]; }

void retitle(ADIFPanelHost *host) { [ADIFConsole.shared retitleHost:host]; }

}  // namespace console
