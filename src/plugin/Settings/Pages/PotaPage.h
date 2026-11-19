// Settings' POTA page: POTA parks and their outlines.
#pragma once

#import "Settings/SettingsPage.h"

@interface ADIFPotaPage : ADIFSettingsPage
@property(nonatomic, readonly) NSButton *potaUpdate;  // POTA Parks' main button, which Settings puts in its heading
- (void)setPotaStatus:(NSString *)text ok:(BOOL)ok;
@end
