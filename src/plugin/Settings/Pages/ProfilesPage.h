// Settings' Profiles page: a card for each station profile.
#pragma once

#import "Settings/SettingsPage.h"

@class ADIFProfileCard;
namespace adif {
struct TqslCertificate;
}

@interface ADIFProfilesPage : ADIFSettingsPage
- (void)rebuildProfiles;
/// A status snapshot arrived: each card's certificates, Station Locations and logbook accounts from it.
- (void)statusArrived;
// The Profiles page, the profile named opened (nil: the list), at its Station Facts.
- (void)showProfile:(NSString *)name facts:(BOOL)facts;
// A card's actions.
- (void)profileCardSave:(ADIFProfileCard *)card;
- (void)profileCardRevert:(ADIFProfileCard *)card;
- (void)profileCardUse:(ADIFProfileCard *)card;
- (void)profileCardDefault:(ADIFProfileCard *)card;
- (void)profileCardDuplicate:(ADIFProfileCard *)card;
- (void)profileCardRemove:(ADIFProfileCard *)card;
- (void)profileCard:(ADIFProfileCard *)card choseCertificate:(const adif::TqslCertificate *)chosen ask:(BOOL)ask;
- (void)profileCardForgetPassphrase:(ADIFProfileCard *)card call:(NSString *)call;
@end
