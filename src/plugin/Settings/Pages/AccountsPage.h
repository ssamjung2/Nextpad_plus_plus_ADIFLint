// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' Accounts page (key "accounts"): a card for each online account set up, in an order of your own (Look up uses the first
// callbook account that is on), and Add Account, the sheet that sets one up. settingswindow::openAccount opens it at a service's card.
//
// Stored:      the accounts, in order, in ADIFLint-integrations.json beside ADIFLint.ini; their credentials in the Keychain.
// Identifiers: settings.accounts (.list, .none, .problem, .add); a card settings.account.<integration>[.<label>] (.new in the sheet),
//              its pills account.capability.<function>; Add Account settings.accounts.add.window (.search, .list, .group.<category>,
//              .none, .cancel, .form), a service's card accounts.add.<integration>.
// Network:     Test Sign-In signs in to the service with what is typed (integrations::testCredential).
// Threading:   what is saved is read from the status snapshot (Settings/StatusSnapshot.h); Save and Remove tell it at once.
#pragma once

#import "Settings/SettingsPage.h"

@class ADIFAccountCard, ADIFCardColumn;

/// Settings' Accounts page. Its cards are ADIFAccountCards (Settings/Cards/SettingsCards.h), whose actions call it back.
@interface ADIFAccountsPage : ADIFSettingsPage
/// The account cards, in their order on screen, which is the accounts' order.
@property(nonatomic, readonly) ADIFCardColumn *accountList;
/// The cards made again from the accounts the status snapshot lists: a card for each, in order, the empty and problem lines, the
/// "Used for lookup" pill; the spot feeds and Spot Sources told. Does nothing while a card is lifted to be dragged.
- (void)rebuildAccounts;
/// Each card's saved username again, and a blank password (Settings' refresh).
- (void)reloadAccountFields;
/// Starts a pass of Settings' refresh (or of a status snapshot's arrival): the cards refreshed during it are worked out once, at the
/// end of the outermost pass, however many parts of it ask. Passes nest; each begin needs its endPass.
- (void)beginPass;
/// Ends a pass begun by beginPass; the outermost refreshes the cards asked for during it.
- (void)endPass;
/// A card's pills and fields from what is saved: at once, or at the end of the pass under way.
- (void)refreshCard:(ADIFAccountCard *)card;
/// A status snapshot arrived: each card's username where nothing was typed over it, the list and the pills.
- (void)statusArrived;
/// Settings at the account card of a catalog id (an integration's first account, else its first logbook's), opened and in view,
/// as showSource: does for a source; a service with no account yet opens Add Account at its form.
- (void)showIntegration:(NSString *)integration;
/// "Used for lookup" on the first card, in the order on screen, of a callbook account that is on; it follows a card being dragged.
- (void)refreshLookupPills;
/// A card dropped in a new place: the order on screen kept, Look up told when its account changed.
- (void)accountCardDropped:(ADIFAccountCard *)card;
/// The card's Save: what is typed checked (a new account's sign-in must have worked, where the service has a test), then saved to
/// the Keychain and, for a new account, the accounts file; a saved account's field left blank keeps what is saved.
- (void)accountCardSave:(ADIFAccountCard *)card;
/// The card's Test Sign-In, with what is typed (a saved account's blank fields: what is saved); nothing is saved. The answer comes
/// later: dropped once the card is tested again, and only "test again" if the card's fields changed meanwhile.
- (void)accountCardTest:(ADIFAccountCard *)card;
/// The card's Remove: asks first, in a sheet on the card's window, then deletes the account and its credential.
- (void)accountCardRemove:(ADIFAccountCard *)card;
/// The card's Back (Cancel when Add Account opened at its service): the account being set up is dropped.
- (void)accountCardCancel:(ADIFAccountCard *)card;
/// The card's switch: the account on or off, its credentials kept.
- (void)accountCardToggled:(ADIFAccountCard *)card on:(BOOL)on;
/// YES while Add Account was opened at one service's form (Settings opened for it), where Back closes the sheet.
- (BOOL)addSheetIsDirect;
@end
