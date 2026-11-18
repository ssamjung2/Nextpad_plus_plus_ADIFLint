// The cards (ADIFCard and its kinds) and the column that rearranges them (ADIFCardColumn), for the Map and Settings.
#pragma once

#import <Cocoa/Cocoa.h>

// A card: a header that opens and closes what is under it. Its chevron points right when the card
// is closed and down when it is open; the whole header is the target, Space or Return toggles it
// from the keyboard, and VoiceOver hears a disclosure triangle named for the card. Closing hides
// only the card's body: the controls in it keep their values.
//
// Its kinds. Level 0 is a card (the sections of the Map's sidebar and selected panel): a rounded
// box round the header and the body. It can have a subtle category tint. Level 1 is a group in
// one: a smaller header, with a hairline above it. Level 2 is an inset card: set into the one round
// it, with a heading band and its name and summary. A Settings card is a group of settings, as
// System Settings has them; its kinds (Settings/Cards) lay out their own heading and body. A
// choice card is a Settings card that is one button.
//
// After Apple's Human Interface Guidelines (read 2026-10-24): the disclosure chevron at the leading
// edge, right when closed and down when open (Disclosure controls); titles in sentence style
// (Boxes); fills and hairlines in the system's semantic colours, quaternarySystemFillColor for a
// group's area where macOS has it (14 and later); a corner inside another concentric with it, its
// radius the outer one less the space between (WWDC25 session 356). Two levels at most.
//
// Cards in an ADIFCardColumn can be moved: by dragging the header, or without a pointer, from the
// header's menu or VoiceOver's actions, and in the Map's columns Option-Up and Option-Down (Apple's
// Drag and drop: the same change made another way). A drag looks as its column has it
// (ADIFCardDragLook). AppKit only.

// Where a dragged card (or clock, Clocks.mm) will go: a rounded bar in the accent colour, across
// a column or down a row. Never hit.
@interface ADIFDropLine : NSView
@end

@interface ADIFCardHeader : NSControl
- (instancetype)initWithTitle:(NSString *)title symbol:(NSString *)symbol level:(NSInteger)level;
@property(nonatomic) BOOL open;                       // setting it doesn't call onToggle
@property(nonatomic, copy) NSString *summary;         // after the title, dimmed ("3 on"); nil or "" none
@property(nonatomic, readonly) NSTextField *titleField;
@property(nonatomic) BOOL rule;                       // a hairline above it (level 1: on at first)
@property(nonatomic, copy) void (^onToggle)(BOOL open);  // clicked, or Space or Return
// The header's card can be moved in its column (ADIFCardColumn sets it): a grip shows while the
// pointer is over the header, and the menu, Option-Up and Option-Down and VoiceOver have the moves.
@property(nonatomic) BOOL reorderable;
// A control at the header's trailing end (a button of its own: a click on it doesn't toggle).
- (void)addAccessory:(NSView *)view;
- (void)toggle;
@end

// A card. One made with a header (levels 0 to 2) has the header, its body and the open and closed
// states; a Settings card is made with initWithFrame: and lays out its own.
@interface ADIFCard : NSView
- (instancetype)initWithIdentifier:(NSString *)ident title:(NSString *)title symbol:(NSString *)symbol body:(NSView *)body level:(NSInteger)level;
@property(nonatomic, readonly) ADIFCardHeader *header;
@property(nonatomic, readonly) NSView *body;
@property(nonatomic) BOOL open;  // shows or hides the body; doesn't call onToggle
@property(nonatomic) BOOL rule;  // the header's hairline
@property(nonatomic, strong) NSColor *cardTint;  // nil for the system's fill; else a subtle fill and edge, resolved for the current appearance
// How far the body is in from the card's sides and bottom (a card: 16). A card of cards (Layers)
// sets less: the cards in it have the padding of their own.
@property(nonatomic) CGFloat bodyInset;
@property(nonatomic, copy) void (^onToggle)(BOOL open);
@end

// A group of settings: a rounded card with a faint fill and a hairline edge, as System Settings groups its rows.
@interface ADIFSettingsCard : ADIFCard
@end

// A service in Add Account: the whole card is one button (a click, Space or Return, VoiceOver's press).
@interface ADIFChoiceCard : ADIFSettingsCard
@property(nonatomic, copy) void (^onPress)(void);
@property(nonatomic, copy) NSString *searchText;  // what the search field matches: name, line, capabilities
@property(nonatomic, weak) NSView *heading;      // its group's heading, hidden when the search leaves the group empty
- (void)performClick:(id)sender;
@end

typedef NS_ENUM(NSInteger, ADIFCardMove) {
    ADIFCardMoveUp,        // past the card above it that is showing
    ADIFCardMoveDown,
    ADIFCardMoveToTop,
    ADIFCardMoveToBottom,
};

// How a column shows a card being dragged into place.
typedef NS_ENUM(NSInteger, ADIFCardDragLook) {
    // The Map's: the card stays where it is, dimmed, while its header follows the pointer; a line
    // shows where it will go, and the column scrolls when it is held near an edge. Dropped, it goes there.
    ADIFCardDragLine,
    // Settings' (Accounts, Spot Sources, Applications): the card is lifted, closed, and follows the
    // pointer up and down; its place is a gap, and the other cards make room for it as it moves.
    ADIFCardDragGap,
};

// A card that can be dragged into place in its list with the gap look (Accounts', Spot Sources'): drawn as a gap while it
// is dragged, and lifted closed.
@protocol ADIFDraggableCard <NSObject>
@property(nonatomic) BOOL placeholder;
@property(nonatomic, readonly) BOOL expanded;
- (void)setExpanded:(BOOL)expanded;
@end

// Cards one under another that can be rearranged: the Map's sidebar and selected panel, and
// Settings' Accounts, Spot Sources and Applications. A card moves only within its column. A card
// that is hidden (Spots, with no spots) isn't counted, and goes with the card showing above it; it
// is still there when it shows again.
@interface ADIFCardColumn : NSStackView
// The cards in order, 8 apart say, each made reorderable; the order given is the column's default. The line look.
+ (instancetype)columnWithCards:(NSArray<ADIFCard *> *)cards spacing:(CGFloat)spacing;
// The same in the look given. The gap look's cards are moved by their own headings (below).
+ (instancetype)columnWithCards:(NSArray<ADIFCard *> *)cards spacing:(CGFloat)spacing look:(ADIFCardDragLook)look;
@property(nonatomic, readonly) ADIFCardDragLook look;
@property(nonatomic, readonly) NSArray<NSString *> *order;         // the cards' identifiers, top to bottom
@property(nonatomic, readonly) NSArray<NSString *> *defaultOrder;  // the order they were given in
@property(nonatomic, copy) void (^onReorder)(NSArray<NSString *> *order);  // after a move or a reset, not after arrangeInOrder:
// Those cards named, in the order named, then the rest as they were; names that are none of its are ignored.
- (void)arrangeInOrder:(NSArray<NSString *> *)identifiers;
- (BOOL)canMoveCard:(ADIFCard *)card by:(ADIFCardMove)move;
- (BOOL)moveCard:(ADIFCard *)card by:(ADIFCardMove)move;  // NO when it is there already
- (void)resetOrder;
// The gap look: a card's heading (ADIFCardLiftHeader) lifts it, moves it and drops it, and its menu and handle
// (ADIFCardGrip) move it a step, through the column the card is in (the one it was lifted from, while it is lifted). A
// card in no column (a database's or Sync's, in a plain list) isn't moved. The column's owner keeps the order.
@property(nonatomic, weak) NSScrollView *scrollView;           // held past its edge, a drag scrolls it (Settings': its own)
@property(nonatomic, copy) void (^onOrderChanged)(void);       // while dragging, the cards moved
@property(nonatomic, copy) void (^onDropped)(ADIFCard *card);  // dropped or moved: keep the order
+ (void)beginDragOf:(ADIFCard<ADIFDraggableCard> *)card at:(NSPoint)windowPoint;  // a stale lifted card is dropped first, in its own column
+ (void)dragOf:(ADIFCard<ADIFDraggableCard> *)card event:(NSEvent *)event;
+ (void)endDragOf:(ADIFCard<ADIFDraggableCard> *)card;
+ (void)move:(ADIFCard<ADIFDraggableCard> *)card by:(ADIFCardMove)move;          // not while one is lifted
@property(class, nonatomic, readonly) ADIFCard<ADIFDraggableCard> *liftedCard;
// The pasteboard type of a card being dragged (the line look): its identifier.
+ (NSPasteboardType)pasteboardType;
@end

// A card's heading. A click on it, away from its switch and buttons, opens or closes the card; pressed and moved, it picks
// the card up (onDragBegin) and moves it (onDragMove) until released (onDragEnd). Control-click: its menu.
@interface ADIFCardLiftHeader : NSView
@property(nonatomic, copy) void (^onClick)(void);
@property(nonatomic, copy) void (^onDragBegin)(NSPoint windowPoint);
@property(nonatomic, copy) void (^onDragMove)(NSEvent *event);
@property(nonatomic, copy) void (^onDragEnd)(void);
@property(nonatomic, copy) NSMenu * (^menuMaker)(void);
@property(nonatomic, weak) NSView *grip;  // the open hand shows over it
@end

// The handle at a card's leading edge: it shows the card can be dragged (a press on it is the heading's). Its moves are
// the heading's menu's, and VoiceOver's actions.
@interface ADIFCardGrip : NSImageView
@property(nonatomic, copy) void (^onMove)(ADIFCardMove move);  // its card's to make (ADIFCardColumn's move:by:)
@end

// The scroll view round a card column: a card dropped anywhere in it, even in the empty space
// below the cards, goes to the column.
@interface ADIFCardScrollView : NSScrollView
@property(nonatomic, weak) ADIFCardColumn *column;
@end

// A box inside a card for content set apart (a spot's reasons): a tinted fill with no edge, its
// corners concentric with the card's, as Apple's Boxes guidance prefers to nested borders.
@interface ADIFInsetBox : NSView
- (instancetype)initWithTint:(NSColor *)tint;  // nil: the neutral fill of a card in a card
@end
