// Settings' Preferences page: language, Offline Mode, a slow connection, Night Mode and Keyboard Shortcuts.
#pragma once

#import "Settings/SettingsPage.h"

@interface ADIFPreferencesPage : ADIFSettingsPage
- (void)setLanguage:(NSString *)code;
- (void)setOffline:(BOOL)on;
@end
