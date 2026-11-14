// Settings' cards and pills, for the files of Settings (Settings/Cards/).
#pragma once

#import <Cocoa/Cocoa.h>

#import "Integrations.h"

#include "adif_profiles.h"

#include <string>

@class ADIFSettingsPanel;

// An account's state as Settings shows it: what the last action on it left.
typedef NS_ENUM(NSInteger, ADIFAccountState) {
    ADIFAccountNone,
    ADIFAccountSaved,
    ADIFAccountSignedIn,
    ADIFAccountSignInFailed,
    ADIFAccountTesting,
    ADIFAccountSaveFailed,
};

// A group of settings: a rounded card with a faint fill and a hairline edge, as System Settings groups its rows.
@interface ADIFSettingsCard : NSView
@end

// A card that can be dragged into place in its list (Accounts', Spot Sources'): drawn as a gap while it is dragged, and
// lifted closed.
@protocol ADIFDraggableCard <NSObject>
@property(nonatomic) BOOL placeholder;
@property(nonatomic, readonly) BOOL expanded;
- (void)setExpanded:(BOOL)expanded;
@end

// A service in Add Account: the whole card is one button (a click, Space or Return, VoiceOver's press).
@interface ADIFChoiceCard : ADIFSettingsCard
@property(nonatomic, copy) void (^onPress)(void);
@property(nonatomic, copy) NSString *searchText;  // what the search field matches: name, line, capabilities
@property(nonatomic, weak) NSView *heading;      // its group's heading, hidden when the search leaves the group empty
- (void)performClick:(id)sender;
@end

// An account card while it is dragged: a picture of it, lifted off the list (a shadow, an accent edge),
// following the pointer. The card itself stays in the list as the gap it will drop into.
@interface ADIFDragGhost : NSView
- (instancetype)initWithFrame:(NSRect)frame image:(NSImage *)image;
@end

// A group's status in its heading: a capsule, green when what it covers is set up or on, faint otherwise.
@interface ADIFStatusPill : NSTextField
@property(nonatomic) BOOL positive;
@property(nonatomic) BOOL failed;  // a problem, in red; takes precedence over positive
+ (instancetype)pill;
@end

// A function an account's service does in ADIF Lint (Upload, Download, Confirmations...), as a pill with its symbol: neutral
// when it is ready, green when it is in use (Look up's account), orange when something it needs is missing, faint when
// the account is off. Its tooltip says where ADIF Lint does it, and what is missing.
typedef NS_ENUM(NSInteger, ADIFCapabilityState) {
    ADIFCapabilityReady,
    ADIFCapabilityActive,
    ADIFCapabilityNeeds,
    ADIFCapabilityOff,
};
@interface ADIFCapabilityPill : NSView
@property(nonatomic, copy) NSString *title, *symbol;
@property(nonatomic) ADIFCapabilityState state;
@property(nonatomic) uint32_t capability;  // adif::integrations::Capability
+ (instancetype)pillWithTitle:(NSString *)title symbol:(NSString *)symbol;
@end

// The i beside a card's explanation: its details (credits, licence, sources, instructions) show when the pointer rests on it,
// and stay open when it is clicked, until clicked again.
@interface ADIFInfoButton : NSButton <NSPopoverDelegate>
@property(nonatomic, copy) NSString *details;
+ (instancetype)infoWithDetails:(NSString *)details;
@end

// A status line: hidden while it has nothing to say, so an empty one leaves no gap in its card.
@interface ADIFStatusLine : NSTextField
@end

// An account's card: a summary (its service, the account's name, its pills and switch) that opens to its credentials and
// actions. Dragging its heading moves it in the list. An account being set up is a card of its own in Add Account, open,
// until it is saved.
@interface ADIFAccountCard : ADIFSettingsCard <NSTextFieldDelegate, ADIFDraggableCard>
@property(nonatomic, readonly) const integrations::Integration *integration;
@property(nonatomic, copy) NSString *label;  // a logbook's callsign for a per-logbook integration; empty for the first account
@property(nonatomic) BOOL isNew;             // an account being set up, not saved yet
@property(nonatomic, readonly) BOOL inSheet; // set up in Add Account: no switch, handle or chevron
@property(nonatomic) BOOL lookup;            // Look up uses it: the first callbook that is on
@property(nonatomic) BOOL placeholder;       // dragged: its place in the list, drawn as a gap
@property(nonatomic, readonly) BOOL expanded;
@property(nonatomic) ADIFAccountState state;
@property(nonatomic) NSUInteger testGeneration;
@property(nonatomic, copy) NSString *note;   // what the last sign-in or save said: the failure line and the pill's tooltip
@property(nonatomic, weak) ADIFSettingsPanel *owner;
- (instancetype)initWithIntegration:(const integrations::Integration *)integration
                              label:(NSString *)label
                              isNew:(BOOL)isNew
                            inSheet:(BOOL)inSheet
                              owner:(ADIFSettingsPanel *)owner;
- (std::string)integrationId;
- (NSString *)storeLabel;   // the label, or nil for the first account
- (void)refreshFromStore;   // the pills, toggle, buttons and placeholders, from what is saved
- (void)reloadFields;       // the saved username, and a blank password: the saved password is never shown
- (void)setExpanded:(BOOL)expanded;
- (void)focusFirstField;
- (NSString *)typedUser;
- (NSString *)typedSecret;
- (NSString *)typedLabel;   // a new account's logbook callsign, uppercased; empty when none is asked for
@end

// A spot source's card on Spot Sources, made as an account's is: a heading (the handle to drag it by, its symbol, name and a
// line about it, its state, its switch and the chevron) with its pills under it, opening to what it does, in plain words,
// and its settings. Dragging the cards sets their order: New QSO posts its spots to the first DX cluster node that takes
// them (Used for spotting), as Look up uses the first callbook account.
@interface ADIFSourceCard : ADIFSettingsCard <ADIFDraggableCard>
@property(nonatomic, readonly) NSString *key;  // spothole, psk, node.<id>, clubsota, hrdlog
@property(nonatomic) BOOL placeholder;
@property(nonatomic, readonly) BOOL expanded;
@property(nonatomic, readonly) NSSwitch *toggle;
@property(nonatomic, readonly) ADIFStatusPill *statePill;
@property(nonatomic, readonly) NSTextField *statusLine;  // what it is doing now (opened)
- (instancetype)initWithKey:(NSString *)key
                      title:(NSString *)title
                   subtitle:(NSString *)subtitle
                     symbol:(NSString *)symbol
                     toggle:(NSSwitch *)toggle
                      pills:(NSArray<ADIFCapabilityPill *> *)pills
                      about:(NSString *)about
                    details:(NSString *)details
                       body:(NSArray<NSView *> *)body
                      owner:(ADIFSettingsPanel *)owner;
- (void)setExpanded:(BOOL)expanded;
@end

// A station profile's card on the Profiles page: its name and callsign, pills for what it is used for, and, opened, its
// station fields, Station Facts, LoTW signing and logbook accounts, kept when Save is pressed.
@interface ADIFProfileCard : ADIFSettingsCard <NSTextFieldDelegate, NSComboBoxDelegate>
@property(nonatomic, copy) NSString *profileName;  // as saved: the profile the card edits
@property(nonatomic, weak) ADIFSettingsPanel *owner;
@property(nonatomic, readonly) BOOL expanded;
- (instancetype)initWithProfile:(const adif::StationProfile &)profile owner:(ADIFSettingsPanel *)owner;
- (void)loadProfile:(const adif::StationProfile &)profile chosen:(BOOL)chosen;  // its fields and pills, as saved
// The profile with the card's fields laid on it; NO, with *problem and the field to fix, when one can't be kept.
- (BOOL)apply:(adif::StationProfile *)profile problem:(NSString **)problem field:(NSView **)field;
- (BOOL)edited;  // a field differs from what is saved
- (void)refreshAccounts;  // the logbook accounts to choose from
- (void)setExpanded:(BOOL)expanded;
- (void)showFacts;        // opened at its Station Facts
- (void)focusName;
- (void)setStatus:(NSString *)text failed:(BOOL)failed;
@end

// A card's heading. A click on it, away from its switch and buttons, opens or closes the card; pressed and moved, it picks
// the card up (onDragBegin) and moves it (onDragMove) until released (onDragEnd). Control-click: its menu.
@interface ADIFAccountHeader : NSView
@property(nonatomic, copy) void (^onClick)(void);
@property(nonatomic, copy) void (^onDragBegin)(NSPoint windowPoint);
@property(nonatomic, copy) void (^onDragMove)(NSEvent *event);
@property(nonatomic, copy) void (^onDragEnd)(void);
@property(nonatomic, copy) NSMenu * (^menuMaker)(void);
@property(nonatomic, weak) NSView *grip;  // the open hand shows over it
@end

// The handle at a card's leading edge: it shows the card can be dragged (a press on it is the heading's). Its moves are
// the heading's menu's, and VoiceOver's actions.
@interface ADIFAccountGrip : NSImageView
@property(nonatomic, weak) ADIFAccountCard *card;
@property(nonatomic, copy) void (^onMove)(NSInteger steps);  // another kind of card's move (a spot source's)
@end
