// Settings' cards, for the files of Settings (Settings/Cards/).
#pragma once

#import <Cocoa/Cocoa.h>

#import "UI/Cards.h"
#import "UI/Pills.h"
#import "Services/Integrations.h"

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
@property(nonatomic, copy) void (^onMove)(ADIFCardMove move);  // another kind of card's move (a spot source's)
@end
