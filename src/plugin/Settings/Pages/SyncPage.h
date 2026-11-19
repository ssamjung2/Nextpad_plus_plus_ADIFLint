// Settings' Sync page: a card for each pipeline, with its sources, steps and destinations.
#pragma once

#import "Settings/SettingsPage.h"

@interface ADIFSyncPage : ADIFSettingsPage
@property(nonatomic, readonly) NSStackView *syncView;  // its group, which showSource: focuses
- (void)rebuildSyncCards;
- (void)fillSyncStatus;
@end
