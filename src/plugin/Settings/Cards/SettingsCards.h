// Settings' cards, for the files of Settings (Settings/Cards/).
#pragma once

#import <Cocoa/Cocoa.h>

#import "UI/Cards.h"
#import "UI/Pills.h"
#import "Services/Integrations.h"
#import "Settings/Search.h"

#include "adif_profiles.h"

#include <string>

@class ADIFAccountsPage, ADIFStationPage;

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
namespace settingsinternal {
/// What search finds in an account's card (`card`: its identifier; `title`: its name as it shows it), in its order: its name, then its
/// rows and buttons (Search.h). No Keychain read: a saved username or secret isn't searched.
settingssearch::Entries accountCardEntries(const integrations::Integration &in, NSString *card, NSString *title);
}  // namespace settingsinternal

@interface ADIFAccountCard : ADIFSettingsCard <NSTextFieldDelegate, ADIFDraggableCard>
@property(nonatomic, readonly) const integrations::Integration *integration;
@property(nonatomic, copy) NSString *label;  // a logbook's callsign for a per-logbook integration; empty for the first account
@property(nonatomic) BOOL isNew;             // an account being set up, not saved yet
@property(nonatomic, readonly) BOOL inSheet; // set up in Add Account: no switch, handle or disclosure triangle
@property(nonatomic) BOOL lookup;            // Look up uses it: the first callbook that is on
@property(nonatomic) BOOL placeholder;       // dragged: its place in the list, drawn as a gap
@property(nonatomic, readonly) BOOL expanded;
@property(nonatomic) ADIFAccountState state;
@property(nonatomic) NSUInteger testGeneration;
@property(nonatomic, copy) NSString *note;   // what the last sign-in or save said: the failure line and the pill's tooltip
@property(nonatomic, weak) ADIFAccountsPage *owner;
- (instancetype)initWithIntegration:(const integrations::Integration *)integration
                              label:(NSString *)label
                              isNew:(BOOL)isNew
                            inSheet:(BOOL)inSheet
                              owner:(ADIFAccountsPage *)owner;
- (std::string)integrationId;
- (NSString *)storeLabel;   // the label, or nil for the first account
- (void)refreshFromStore;   // the pills, toggle, buttons and placeholders, from what is saved (the status snapshot: no Keychain)
- (void)announceState;      // its name and state said to VoiceOver (after Test Sign-In or Save: the keyboard is on the button), and why it failed
- (void)reloadFields;       // the saved username, and a blank password: the saved password is never shown
/// The saved username in its field and a blank password, as reloadFields, without the pills (the page refreshes the card).
- (void)reloadUser;
/// The saved username from a status snapshot just in, unless something was typed over the one shown.
- (void)userArrived;
- (void)setExpanded:(BOOL)expanded;
- (void)focusFirstField;
- (NSString *)typedUser;
- (NSString *)typedSecret;
- (NSString *)typedLabel;   // a new account's logbook callsign, uppercased; empty when none is asked for
@end

// A spot source's card on Spot Sources, made as an account's is: a heading (its disclosure triangle, its symbol, name and a
// line about it, its state and the handle to drag it by) with its pills under it, opening to its switch (a row named as the card, what it
// does in plain words under it) and its settings. Dragging the cards sets their order: New QSO posts its spots to the first DX cluster node that takes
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
                       body:(NSArray<NSView *> *)body;
- (void)setExpanded:(BOOL)expanded;
@end

// A station profile's card on the Station & Profiles page: its name and callsign, pills for what it is used for, and, opened, its
// station fields, Station Facts, LoTW signing and logbook accounts, kept when Save is pressed.
@interface ADIFProfileCard : ADIFSettingsCard <NSTextFieldDelegate, NSComboBoxDelegate>
@property(nonatomic, copy) NSString *profileName;  // as saved: the profile the card edits
@property(nonatomic, weak) ADIFStationPage *owner;
@property(nonatomic, readonly) BOOL expanded;
- (instancetype)initWithProfile:(const adif::StationProfile &)profile owner:(ADIFStationPage *)owner;
- (void)loadProfile:(const adif::StationProfile &)profile chosen:(BOOL)chosen;  // its fields and pills, as saved
// The profile with the card's fields laid on it; NO, with *problem and the field to fix, when one can't be kept.
- (BOOL)apply:(adif::StationProfile *)profile problem:(NSString **)problem field:(NSView **)field;
- (BOOL)edited;  // a field differs from what is saved
- (void)refreshAccounts;  // the logbook accounts to choose from
/// TQSL's certificates and Station Locations, as the status snapshot has them ("Checking..." until it does).
- (void)refreshCertificates;
- (void)refreshLocations;
- (void)setExpanded:(BOOL)expanded;
- (void)showFacts;        // opened at its Station Facts
- (void)focusName;
- (void)setStatus:(NSString *)text failed:(BOOL)failed;
@end
