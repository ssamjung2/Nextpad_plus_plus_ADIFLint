// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' cards, for the files of Settings: an account's (AccountCard.mm), a spot source's, which applications, logbooks and Sync's
// pipelines use too (SourceCard.mm), and a station profile's (ProfileCard.mm). Each is an ADIFSettingsCard (UI/Cards.h) whose heading
// opens it; what is saved for an account and TQSL's files come from the status snapshot (StatusSnapshot.h), never the Keychain.
//
// Identifiers: account.*, profile.*, source.title, and settings.{spots,apps,db,sync}.<part>.<key> for a spot source's card.
#pragma once

#import <Cocoa/Cocoa.h>

#import "UI/Cards.h"
#import "UI/Pills.h"
#import "Services/Integrations.h"
#import "Settings/Search.h"

#include "adif_profiles.h"

#include <string>

@class ADIFAccountsPage, ADIFStationPage;

/// An account's state as Settings shows it: what the last action on it left.
typedef NS_ENUM(NSInteger, ADIFAccountState) {
    ADIFAccountNone,          ///< nothing tried since it was shown or its details changed
    ADIFAccountSaved,         ///< saved by Save
    ADIFAccountSignedIn,      ///< Test Sign-In succeeded
    ADIFAccountSignInFailed,  ///< Test Sign-In failed (the card's note says why)
    ADIFAccountTesting,       ///< Test Sign-In running
    ADIFAccountSaveFailed,    ///< Save failed (the card's note says why)
};

namespace settingsinternal {
/// What search finds in an account's card (`card`: its identifier; `title`: its name as it shows it), in its order: its name, then its
/// rows and buttons (Search.h). No Keychain read: a saved username or secret isn't searched.
settingssearch::Entries accountCardEntries(const integrations::Integration &in, NSString *card, NSString *title);
}  // namespace settingsinternal

/// An account's card: a summary (its service, the account's name, its pills and switch) that opens to its credentials and
/// actions. Dragging its heading moves it in the list. An account being set up is a card of its own in Add Account, open,
/// until it is saved.
@interface ADIFAccountCard : ADIFSettingsCard <NSTextFieldDelegate, ADIFDraggableCard>
/// The catalog's integration it is an account of.
@property(nonatomic, readonly) const integrations::Integration *integration;
/// A logbook's callsign for a per-logbook integration; empty for the first account.
@property(nonatomic, copy) NSString *label;
/// An account being set up, not saved yet.
@property(nonatomic) BOOL isNew;
/// Set up in Add Account: no switch, handle or disclosure triangle.
@property(nonatomic, readonly) BOOL inSheet;
/// Look up uses it: the first callbook account that is on.
@property(nonatomic) BOOL lookup;
/// Dragged: its place in the list, drawn as a gap.
@property(nonatomic) BOOL placeholder;
/// Open: its body shows.
@property(nonatomic, readonly) BOOL expanded;
/// What the last action on it left (refreshFromStore shows it).
@property(nonatomic) ADIFAccountState state;
/// Counts sign-in tests and changes to a new account's details: a test's result is shown only if nothing came after it.
@property(nonatomic) NSUInteger testGeneration;
/// What the last sign-in or save said: the failure line and the pill's tooltip.
@property(nonatomic, copy) NSString *note;
/// The Accounts page it acts through (its buttons and switch call it).
@property(nonatomic, weak) ADIFAccountsPage *owner;
/// A card for an account of `integration` labelled `label` (nil: the first), new (open, with Add Account) or saved, in Add Account's
/// sheet or in the list.
- (instancetype)initWithIntegration:(const integrations::Integration *)integration
                              label:(NSString *)label
                              isNew:(BOOL)isNew
                            inSheet:(BOOL)inSheet
                              owner:(ADIFAccountsPage *)owner;
/// Its integration's catalog id ("qrz-logbook").
- (std::string)integrationId;
/// The label it is kept under: its label, or nil for the first account.
- (NSString *)storeLabel;
/// The pills, switch, buttons and placeholders, from what is saved (the status snapshot: no Keychain) and what the last action left.
- (void)refreshFromStore;
/// Its name and state said to VoiceOver, and why it failed (after Test Sign-In or Save the keyboard is on the button, away from them).
- (void)announceState;
/// The saved username in its field, a blank password (the saved one is never shown), and the pills.
- (void)reloadFields;
/// The saved username in its field and a blank password, as reloadFields, without the pills (the page refreshes the card).
- (void)reloadUser;
/// The saved username from a status snapshot just in, unless something was typed over the one shown.
- (void)userArrived;
/// Opened or closed: its body shown or hidden, its disclosure triangle pointed to match.
- (void)setExpanded:(BOOL)expanded;
/// The keyboard in its first field shown: the log callsign's, the username's or the secret's.
- (void)focusFirstField;
/// The username typed, trimmed of spaces.
- (NSString *)typedUser;
/// The secret typed, as it is.
- (NSString *)typedSecret;
/// A new account's logbook callsign, trimmed and uppercased; empty when none is asked for.
- (NSString *)typedLabel;
@end

/// A spot source's card on Spot Sources, made as an account's is: a heading (its disclosure triangle, its symbol, name and a
/// line about it, its state and the handle to drag it by) with its pills under it, opening to its switch (a row named as the card,
/// what it does in plain words under it) and its settings. Dragging the cards sets their order: New QSO posts its spots to the first
/// DX cluster node that takes them (Used for spotting), as Look up uses the first callbook account. Applications, Database's logbooks
/// and Sync's pipelines use it too; Database's and Sync's cards keep their own order.
@interface ADIFSourceCard : ADIFSettingsCard <ADIFDraggableCard>
/// Its key: a spot source's (spothole, psk, node.<id>, clubsota, hrdlog), an application's (app.…), a logbook's (db.…) or a Sync
/// card's (sync.…); its views' identifiers follow from it.
@property(nonatomic, readonly) NSString *key;
/// Dragged: its place in the list, drawn as a gap.
@property(nonatomic) BOOL placeholder;
/// Open: its body shows.
@property(nonatomic, readonly) BOOL expanded;
/// Its switch, the body's first row; nil for a card with none.
@property(nonatomic, readonly) NSSwitch *toggle;
/// Its state, at the heading's trailing end: its page fills it.
@property(nonatomic, readonly) ADIFStatusPill *statePill;
/// What it is doing now, at the foot of its body (shown while it is open): its page fills it.
@property(nonatomic, readonly) NSTextField *statusLine;
/// A closed card: `title` and `subtitle` (nil: none) beside `symbol` in its heading, `pills` under them; opened, `toggle` (nil: none)
/// as a row named `title` with `about` under it and `details` behind its i (with no switch, `about` and its i alone), then `body`.
- (instancetype)initWithKey:(NSString *)key
                      title:(NSString *)title
                   subtitle:(NSString *)subtitle
                     symbol:(NSString *)symbol
                     toggle:(NSSwitch *)toggle
                      pills:(NSArray<ADIFCapabilityPill *> *)pills
                      about:(NSString *)about
                    details:(NSString *)details
                       body:(NSArray<NSView *> *)body;
/// Opened or closed: its body shown or hidden, its disclosure triangle pointed to match.
- (void)setExpanded:(BOOL)expanded;
@end

/// A station profile's card on the Station & Profiles page: its name and callsign, pills for what it is used for, and, opened, its
/// station fields, Station Facts, LoTW signing and logbook accounts, kept when Save is pressed.
@interface ADIFProfileCard : ADIFSettingsCard <NSTextFieldDelegate, NSComboBoxDelegate>
/// The profile the card edits, by its name as saved.
@property(nonatomic, copy) NSString *profileName;
/// The Station & Profiles page it acts through (its buttons call it).
@property(nonatomic, weak) ADIFStationPage *owner;
/// Open: its body shows.
@property(nonatomic, readonly) BOOL expanded;
/// A closed card showing `profile` as saved.
- (instancetype)initWithProfile:(const adif::StationProfile &)profile owner:(ADIFStationPage *)owner;
/// The profile as saved, and whether it is the one in use: its fields filled, unless what is typed differs from it (then only its
/// heading follows).
- (void)loadProfile:(const adif::StationProfile &)profile chosen:(BOOL)chosen;
/// The profile with the card's fields laid on it; NO, with *problem and the field to fix, when one can't be kept.
- (BOOL)apply:(adif::StationProfile *)profile problem:(NSString **)problem field:(NSView **)field;
/// Whether a field differs from what is saved (or one can't be kept).
- (BOOL)edited;
/// The logbook accounts to choose from, the choice kept.
- (void)refreshAccounts;
/// TQSL's certificates, as the status snapshot has them ("Checking..." until it does), and what the chosen one needs.
- (void)refreshCertificates;
/// TQSL's Station Locations to choose from, as the status snapshot has them (none until it does).
- (void)refreshLocations;
/// Opened or closed: its body shown or hidden, its disclosure triangle pointed to match.
- (void)setExpanded:(BOOL)expanded;
/// Opened at its Station Facts, the keyboard in the first.
- (void)showFacts;
/// The keyboard in its name's field.
- (void)focusName;
/// The line above its buttons: `text`, in red when `failed`.
- (void)setStatus:(NSString *)text failed:(BOOL)failed;
@end
