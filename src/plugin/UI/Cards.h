// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The cards (ADIFCard and its kinds) and the column that rearranges them (ADIFCardColumn), for the Map's panes and Settings' pages:
// a card is a header that opens and closes what is under it, or a Settings card that lays out its own heading and body.
//
// After Apple's Human Interface Guidelines (read 2026-10-24): the disclosure chevron at the leading edge, right when closed and down
// when open (Disclosure controls); titles in sentence style (Boxes); fills and hairlines in the system's semantic colours,
// quaternarySystemFillColor for a group's area where macOS has it (14 and later); a corner inside another concentric with it, its
// radius the outer one less the space between (WWDC25 session 356). Two levels at most. AppKit only.
// See: docs/design/WINDOWING_ARCHITECTURE.md, 10.2 "Card" and 10.5 "Reorder cards".
#pragma once

#import <Cocoa/Cocoa.h>

/// Where a dragged card (or clock, Panels/Clocks/Clocks.mm) will go: a rounded bar in the accent colour, across a column or down a
/// row. Never hit, and hidden from VoiceOver.
@interface ADIFDropLine : NSView
@end

/// A card's header (a card made with a level): its chevron, a symbol if it has one, its title and summary, opening and closing what
/// is under it. The chevron points right when the card is closed and down when it is open; the whole header is the target; Space or
/// Return toggles it from the keyboard, Right Arrow opens it and Left Arrow closes it, as in a list; VoiceOver hears a disclosure
/// triangle named for the card.
@interface ADIFCardHeader : NSControl
/// An open header at `level` (as ADIFCard's). `title` is English, translated here; `symbol` an SF Symbol's name, nil or "" for none.
- (instancetype)initWithTitle:(NSString *)title symbol:(NSString *)symbol level:(NSInteger)level;
/// Open (the chevron down) or closed; setting it doesn't call onToggle.
@property(nonatomic) BOOL open;
/// After the title, dimmed ("3 on"), and at the trailing end in a card in a card; VoiceOver hears it after the name. nil or "" none.
@property(nonatomic, copy) NSString *summary;
/// The title's label.
@property(nonatomic, readonly) NSTextField *titleField;
/// Names it anew: `title` English, translated here, as the label and what VoiceOver hears.
- (void)rename:(NSString *)title;
/// A hairline above it (level 1: on at first).
@property(nonatomic) BOOL rule;
/// Called with the new state when the header is toggled: a click, Space or Return, an arrow key, VoiceOver's press, or toggle.
@property(nonatomic, copy) void (^onToggle)(BOOL open);
/// The header's card can be moved in its column (ADIFCardColumn sets it): dragging the header moves it (the line look), a grip shows
/// while the pointer is over the header, and its menu (the column's moves, then Reset Card Order), Option-Up and Option-Down and
/// VoiceOver's actions have the moves (ADIFCardColumn's move:by:).
@property(nonatomic) BOOL reorderable;
/// Adds a control at the header's trailing end: a button of its own, so a click on it doesn't toggle.
- (void)addAccessory:(NSView *)view;
/// Opens it when closed, closes it when open, and calls onToggle.
- (void)toggle;
@end

/// A card. One made with a level has a header (ADIFCardHeader), its body and the open and closed states: level 0 a card (the
/// sections of the Map's sidebar and selected panel), a rounded box round the header and the body, which can have a subtle tint;
/// level 1 a group in one (the selected panel's Details, Recent spots and Band conditions), a smaller header with a hairline above
/// it; level 2 an inset card (the sidebar's groups of layers), set into the one round it, with a heading band and its name and
/// summary. Closing hides only the body: the controls in it keep their values. A Settings card is made with initWithFrame: and lays
/// out its own (ADIFSettingsCard).
@interface ADIFCard : NSView
/// An open card with a header at `level` (0 to 2) over `body`; its identifier `ident`, its header's `ident` + ".header". `title` is
/// English (the header translates it); `symbol` an SF Symbol's name, or nil.
- (instancetype)initWithIdentifier:(NSString *)ident title:(NSString *)title symbol:(NSString *)symbol body:(NSView *)body
                             level:(NSInteger)level;
/// Its header; nil for a Settings card.
@property(nonatomic, readonly) ADIFCardHeader *header;
/// What the header opens and closes.
@property(nonatomic, readonly) NSView *body;
/// Shows or hides the body; setting it doesn't call onToggle.
@property(nonatomic) BOOL open;
/// The header's hairline above it.
@property(nonatomic) BOOL rule;
/// A level 0 card's tint: nil for the system's fill; else a subtle fill and edge in it, resolved for the current appearance.
@property(nonatomic, strong) NSColor *cardTint;
/// How far the body is in from the card's sides and bottom: at first 16 for a card, 12 at a card in a card's sides and none at a
/// group's. Setting it sets all three. A card of cards (Layers) sets less: the cards in it have the padding of their own.
@property(nonatomic) CGFloat bodyInset;
/// Called with the new state when its header opens or closes it (not when `open` is set); what opened is then scrolled into sight.
@property(nonatomic, copy) void (^onToggle)(BOOL open);
@end

/// A group of settings: a rounded card with a faint fill and a hairline edge, as System Settings groups its rows. Made with
/// initWithFrame:, with no header, and not flipped: its kinds (Settings/Cards) lay out their own heading and body.
@interface ADIFSettingsCard : ADIFCard
@end

/// A choice in an Add list (Add Account's services, Spot Sources' and Applications' Add): the whole card is one button (a click, Space
/// or Return, VoiceOver's press), its labels and icon part of it.
@interface ADIFChoiceCard : ADIFSettingsCard
/// Called when it is pressed.
@property(nonatomic, copy) void (^onPress)(void);
/// What the search field matches: name, line, capabilities.
@property(nonatomic, copy) NSString *searchText;
/// Its group's heading, hidden when the search leaves the group empty.
@property(nonatomic, weak) NSView *heading;
/// Presses it: calls onPress.
- (void)performClick:(id)sender;
@end

/// A move without a pointer, among the cards showing in a column.
typedef NS_ENUM(NSInteger, ADIFCardMove) {
    ADIFCardMoveUp,        ///< past the card above it that is showing
    ADIFCardMoveDown,      ///< past the card below it that is showing
    ADIFCardMoveToTop,     ///< ahead of the first card showing
    ADIFCardMoveToBottom,  ///< after the last
};

/// How a column shows a card being dragged into place.
typedef NS_ENUM(NSInteger, ADIFCardDragLook) {
    /// The Map's: the card stays where it is, dimmed, while its header follows the pointer; a line
    /// shows where it will go, and the column scrolls when it is held near an edge. Dropped, it goes there.
    ADIFCardDragLine,
    /// Settings' (Accounts, Spot Sources, Applications): the card is lifted, closed, and follows the
    /// pointer up and down; its place is a gap, and the other cards make room for it as it moves.
    ADIFCardDragGap,
};

/// A card that can be dragged into place in its list with the gap look (an account's, a source's): drawn as a gap while it is
/// dragged, and lifted closed.
@protocol ADIFDraggableCard <NSObject>
/// YES while it is lifted: its place in the list drawn as the gap it will drop into.
@property(nonatomic) BOOL placeholder;
/// Whether it is open.
@property(nonatomic, readonly) BOOL expanded;
/// Opens or closes it: closed as it is lifted, opened again as it drops when it was open.
- (void)setExpanded:(BOOL)expanded;
@end

/// Cards one under another that can be rearranged: the Map's sidebar and selected panel (the line look), and Settings' Accounts,
/// Spot Sources and Applications (the gap look). A card moves only within its column. A card that is hidden (Spots, with no spots)
/// isn't counted, and goes with the card showing above it; it is still there when it shows again. A card is moved by dragging (as
/// its column's look has it) or without a pointer: Option-Up and Option-Down with the keyboard on its heading, the heading's menu
/// (Move Up, Move Down, Move to Top, Move to Bottom, each off where the card can't go) and VoiceOver's actions, each move said to
/// VoiceOver as the card's new position (Apple's Drag and drop: the same change made another way).
@interface ADIFCardColumn : NSStackView
/// A column of `cards` in order, `spacing` points apart (8, say), each header made reorderable; the order given is the column's
/// default. The line look.
+ (instancetype)columnWithCards:(NSArray<ADIFCard *> *)cards spacing:(CGFloat)spacing;
/// The same in the look given. The gap look's cards are moved by their own headings (ADIFCardLiftHeader, through beginDragOf:at:,
/// dragOf:event: and endDragOf:).
+ (instancetype)columnWithCards:(NSArray<ADIFCard *> *)cards spacing:(CGFloat)spacing look:(ADIFCardDragLook)look;
/// How a card being dragged shows: the look the column was made with.
@property(nonatomic, readonly) ADIFCardDragLook look;
/// The cards' identifiers, top to bottom, hidden ones included.
@property(nonatomic, readonly) NSArray<NSString *> *order;
/// The order the cards were given in when it was made.
@property(nonatomic, readonly) NSArray<NSString *> *defaultOrder;
/// Called with the new order after a move (a drop in the line look, or a move without a pointer) or a reset; not after a gap-look drag
/// (onDropped) nor arrangeInOrder:.
@property(nonatomic, copy) void (^onReorder)(NSArray<NSString *> *order);
/// Those cards named, in the order named, then the rest as they were; names that are none of its are ignored. At once, and onReorder
/// isn't called: for an order kept from before.
- (void)arrangeInOrder:(NSArray<NSString *> *)identifiers;
/// Whether the move would change the card's place among the cards showing.
- (BOOL)canMoveCard:(ADIFCard *)card by:(ADIFCardMove)move;
/// Makes the move, sliding the cards, and calls onReorder; NO when the card is there already. Said to nobody: move:by: says it.
- (BOOL)moveCard:(ADIFCard *)card by:(ADIFCardMove)move;
/// The cards back in their default order, sliding, and onReorder called; nothing when they are in it already.
- (void)resetOrder;
/// The gap look: called while a card is dragged, each time the other cards move to make room for it.
@property(nonatomic, copy) void (^onOrderChanged)(void);
/// Called when a card is dropped (the gap look) or moved without a pointer (either look): the column's owner keeps the order, the
/// same for a drag and for a move.
@property(nonatomic, copy) void (^onDropped)(ADIFCard *card);
/// The gap look: the card picked up at `windowPoint` (in its window), through the column it is in (a card in no column, a database's
/// or Sync's in a plain list, isn't moved). It is drawn lifted above the list, following the pointer, and its place is a gap. A
/// lifted card whose release never came is dropped first, in its own column.
+ (void)beginDragOf:(ADIFCard<ADIFDraggableCard> *)card at:(NSPoint)windowPoint;
/// The gap look: the pointer moved. The picture follows it up and down, the list scrolls at its edges (the scroll view it is in:
/// Settings', or a section panel's while its section is lent there), and the cards make room where it would drop (onOrderChanged).
+ (void)dragOf:(ADIFCard<ADIFDraggableCard> *)card event:(NSEvent *)event;
/// The gap look: released. The picture settles into the gap, the card shows again (open again if it was), and onDropped is called.
+ (void)endDragOf:(ADIFCard<ADIFDraggableCard> *)card;
/// A move without a pointer, for either look (the Map's header and Settings' headings alike): made in the card's column (none while a
/// card is lifted), its order kept by the column's onReorder and onDropped as a drop keeps it, and the card's new place said to
/// VoiceOver (positionOf:). NO when the card can't go that way.
+ (BOOL)move:(ADIFCard *)card by:(ADIFCardMove)move;
/// The card's heading's menu: Move Up, Move Down, Move to Top and Move to Bottom, each off where the card can't go now (at that end,
/// or while a card is lifted). No keys are shown in it, as in every context menu (HIG, Context menus); Option-Up and Option-Down are
/// the heading's. nil for a card in no column.
+ (NSMenu *)moveMenuFor:(ADIFCard *)card;
/// The same moves as VoiceOver's actions, for the card's accessibilityCustomActions: only those it can make now (none for a card in
/// no column, or while a card is lifted).
+ (NSArray<NSAccessibilityCustomAction *> *)moveActionsFor:(ADIFCard *)card;
/// The card's place as VoiceOver is told it after a move: its name (its header's title, or else its accessibilityLabel) and where it
/// is among the cards showing, "QRZ.com, position 2 of 16".
+ (NSString *)positionOf:(ADIFCard *)card;
/// What the last move without a pointer said to VoiceOver (positionOf: as it was then); nil before one. The tests read it.
@property(class, nonatomic, readonly, copy) NSString *lastMoveSaid;
/// The card lifted with the gap look, in whichever column (one at a time, as there is one pointer); nil when none is.
@property(class, nonatomic, readonly) ADIFCard<ADIFDraggableCard> *liftedCard;
/// The pasteboard type of a card being dragged with the line look: the item's string is the card's identifier.
+ (NSPasteboardType)pasteboardType;
@end

/// A card's heading (Settings' account, source and profile cards). A click on it, away from its switch and buttons, opens or closes the card;
/// pressed and moved, it picks the card up (onDragBegin) and moves it (onDragMove) until released (onDragEnd). Control-click: its
/// menu. A heading that opens its card (onClick) takes the keyboard: a focus ring round it, Tab reaching it with keyboard navigation
/// on, as it reaches every control (HIG, Keyboards: Full Keyboard Access; the Map's card headings the same); Space or Return opens
/// or closes the card, Right Arrow opens it and Left Arrow closes it (as a disclosure triangle in a list), and Option-Up and
/// Option-Down move it a step in its column (ADIFCardColumn's move:by:).
@interface ADIFCardLiftHeader : NSView
/// Opens or closes the card: a click, or the keys above. nil: the heading doesn't take the keyboard (a card being set up, Add
/// Account's).
@property(nonatomic, copy) void (^onClick)(void);
/// Pressed and moved a few points: the card is picked up, given where the press was (in the window). nil: it isn't dragged.
@property(nonatomic, copy) void (^onDragBegin)(NSPoint windowPoint);
/// Each move of the pointer while the card is picked up.
@property(nonatomic, copy) void (^onDragMove)(NSEvent *event);
/// Released while the card is picked up.
@property(nonatomic, copy) void (^onDragEnd)(void);
/// Makes its Control-click menu, each time it is asked for; nil: none.
@property(nonatomic, copy) NSMenu * (^menuMaker)(void);
/// The open hand shows over it, while it shows and the card can be dragged.
@property(nonatomic, weak) NSView *grip;
@end

/// The handle in a card's heading: it shows the card can be dragged (a press on it is the heading's). A picture only: the moves
/// without a pointer are the heading's keys and menu and the card's VoiceOver actions.
@interface ADIFCardGrip : NSImageView
@end

/// The scroll view round a card column (the line look): a card dropped anywhere in it, even in the empty space below the cards, goes
/// to the column.
@interface ADIFCardScrollView : NSScrollView
/// The column its drags go to.
@property(nonatomic, weak) ADIFCardColumn *column;
@end

/// A box inside a card for content set apart (a spot's reasons): a tinted fill with no edge, its
/// corners concentric with the card's, as Apple's Boxes guidance prefers to nested borders.
@interface ADIFInsetBox : NSView
/// A box filled faintly in `tint`; nil: the neutral fill of a card in a card.
- (instancetype)initWithTint:(NSColor *)tint;
@end
