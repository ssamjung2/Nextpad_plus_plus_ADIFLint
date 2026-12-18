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
// Cards in an ADIFCardColumn can be moved: by dragging the header, or without a pointer: Option-Up and
// Option-Down with the keyboard on the header, the header's menu (Move Up, Move Down, Move to Top, Move
// to Bottom, each off where the card can't go) and VoiceOver's actions, each move said to VoiceOver as
// the card's new position (Apple's Drag and drop: the same change made another way). A drag looks as its
// column has it (ADIFCardDragLook). AppKit only.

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
// pointer is over the header, and its menu (the column's moves, then Reset Card Order), Option-Up and
// Option-Down and VoiceOver have the moves (ADIFCardColumn's move:by:).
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
// The gap look: a card's heading (ADIFCardLiftHeader) lifts it, moves it and drops it, through the column the card is in (the
// one it was lifted from, while it is lifted). A card in no column (a database's or Sync's, in a plain list) isn't moved and has
// no moves to offer. The column's owner keeps the order (onDropped), the same for a drag and for a move without a pointer.
// Either look: a card is moved without a pointer (the keyboard, its heading's menu, VoiceOver's actions) by the class methods
// below, the Map's header (ADIFCardHeader) and Settings' headings alike.
@property(nonatomic, copy) void (^onOrderChanged)(void);       // while dragging, the cards moved
@property(nonatomic, copy) void (^onDropped)(ADIFCard *card);  // dropped or moved: keep the order
+ (void)beginDragOf:(ADIFCard<ADIFDraggableCard> *)card at:(NSPoint)windowPoint;  // a stale lifted card is dropped first, in its own column
+ (void)dragOf:(ADIFCard<ADIFDraggableCard> *)card event:(NSEvent *)event;
+ (void)endDragOf:(ADIFCard<ADIFDraggableCard> *)card;
/// A move without a pointer: made in the card's column (none while a card is lifted), its order kept by the column's onReorder and
/// onDropped as a drop keeps it, and the card's new place said to VoiceOver (positionOf:). NO when the card can't go that way.
+ (BOOL)move:(ADIFCard *)card by:(ADIFCardMove)move;
/// The card's heading's menu: Move Up, Move Down, Move to Top and Move to Bottom, each off where the card can't go now (at that end,
/// or while a card is lifted). No keys are shown in it, as in every context menu (HIG, Context menus); Option-Up and Option-Down are
/// the heading's. nil for a card in no column.
+ (NSMenu *)moveMenuFor:(ADIFCard *)card;
/// The same moves as VoiceOver's actions, for the card's accessibilityCustomActions: only those it can make now.
+ (NSArray<NSAccessibilityCustomAction *> *)moveActionsFor:(ADIFCard *)card;
/// The card's place as VoiceOver is told it after a move: its name (its header's title, or else its accessibilityLabel) and where it
/// is among the cards showing, "QRZ.com, position 2 of 16".
+ (NSString *)positionOf:(ADIFCard *)card;
/// What the last move without a pointer said to VoiceOver (positionOf: as it was then); nil before one. The tests read it.
@property(class, nonatomic, readonly, copy) NSString *lastMoveSaid;
@property(class, nonatomic, readonly) ADIFCard<ADIFDraggableCard> *liftedCard;
// The pasteboard type of a card being dragged (the line look): its identifier.
+ (NSPasteboardType)pasteboardType;
@end

// A card's heading. A click on it, away from its switch and buttons, opens or closes the card; pressed and moved, it picks
// the card up (onDragBegin) and moves it (onDragMove) until released (onDragEnd). Control-click: its menu. A heading that opens
// its card (onClick) takes the keyboard: a focus ring round it, Tab reaching it with keyboard navigation on, as it reaches every
// control (HIG, Keyboards: Full Keyboard Access; the Map's card headings the same); Space or Return opens or closes the card, Right Arrow opens it and Left Arrow closes it (as a disclosure triangle in a
// list), and Option-Up and Option-Down move it a step in its column (ADIFCardColumn's move:by:).
@interface ADIFCardLiftHeader : NSView
@property(nonatomic, copy) void (^onClick)(void);
@property(nonatomic, copy) void (^onDragBegin)(NSPoint windowPoint);
@property(nonatomic, copy) void (^onDragMove)(NSEvent *event);
@property(nonatomic, copy) void (^onDragEnd)(void);
@property(nonatomic, copy) NSMenu * (^menuMaker)(void);
@property(nonatomic, weak) NSView *grip;  // the open hand shows over it
@end

// The handle in a card's heading: it shows the card can be dragged (a press on it is the heading's). A picture only: the moves
// without a pointer are the heading's keys and menu and the card's VoiceOver actions.
@interface ADIFCardGrip : NSImageView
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
