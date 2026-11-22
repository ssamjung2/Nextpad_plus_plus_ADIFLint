// Settings' Online Accounts page, and Add Account.
#pragma once

#import "Settings/SettingsPage.h"

@class ADIFAccountCard, ADIFCardColumn;

@interface ADIFAccountsPage : ADIFSettingsPage
@property(nonatomic, readonly) ADIFCardColumn *accountList;  // the account cards, in their order
- (void)rebuildAccounts;
- (void)reloadAccountFields;  // each card's saved username, and a blank password
/// A pass of Settings' refresh (or a status snapshot's arrival): each card's pills and fields worked out once, at its end, however
/// many parts of the pass ask. Passes nest.
- (void)beginPass;
- (void)endPass;
/// A card's pills and fields from what is saved: at once, or at the end of the pass under way.
- (void)refreshCard:(ADIFAccountCard *)card;
/// A status snapshot arrived: each card's username where nothing was typed over it, the list and the pills.
- (void)statusArrived;
- (void)showIntegration:(NSString *)integration;  // the account card of a catalog id, as showSource does for a source
// The cards' actions, and the order one is dragged into (the pills that follow it while dragging).
- (void)refreshLookupPills;
- (void)accountCardDropped:(ADIFAccountCard *)card;
- (void)accountCardSave:(ADIFAccountCard *)card;
- (void)accountCardTest:(ADIFAccountCard *)card;
- (void)accountCardRemove:(ADIFAccountCard *)card;
- (void)accountCardCancel:(ADIFAccountCard *)card;
- (void)accountCardToggled:(ADIFAccountCard *)card on:(BOOL)on;
- (BOOL)addSheetIsDirect;
@end
