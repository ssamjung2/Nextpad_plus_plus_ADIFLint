// Settings' QSO Data page: country data, LoTW users and IOTA groups (POTA parks show here too: PotaPage.h).
#pragma once

#import "Settings/SettingsPage.h"

@interface ADIFQsoDataPage : ADIFSettingsPage
@property(nonatomic, readonly) NSButton *countryUpdate, *iotaUpdate;  // their groups' main buttons, which Settings puts in the headings
- (void)setCountryStatus:(NSString *)text ok:(BOOL)ok;
- (void)setLotwUsersStatus:(NSString *)text ok:(BOOL)ok;
- (void)setIotaStatus:(NSString *)text ok:(BOOL)ok;
@end
