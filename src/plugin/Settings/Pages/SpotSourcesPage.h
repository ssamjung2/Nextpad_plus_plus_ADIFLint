// Settings' Spot Sources page: a card for each source, and Add Spot Source with a DX cluster node's form.
#pragma once

#import "Settings/SettingsPage.h"

@class ADIFCardColumn;

@interface ADIFSpotSourcesPage : ADIFSettingsPage
@property(nonatomic, readonly) NSStackView *spotsView;      // its group, which showSource: focuses
@property(nonatomic, readonly) ADIFCardColumn *spotsCards;  // a card a source
- (void)fillSpots;
- (void)fillSpotsPills;
- (void)accountsChanged;  // ClubsOTA's and HRDLog.net's spot cards follow their accounts
- (void)refreshSpotPostingPills;
- (void)spotCardsReordered;
@end
