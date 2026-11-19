// Settings' Applications page, and Add Application.
#pragma once

#import "Settings/SettingsPage.h"

@class ADIFCardColumn;

@interface ADIFApplicationsPage : ADIFSettingsPage
@property(nonatomic, readonly) NSStackView *appsView;     // its group, which showSource: focuses
@property(nonatomic, readonly) ADIFCardColumn *appsCards;  // its cards
- (void)appCardsReordered;
@end
