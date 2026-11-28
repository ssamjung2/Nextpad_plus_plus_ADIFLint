// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' General page: language, Offline Mode, a slow connection, Night Mode and Keyboard Shortcuts.
//
// Identifiers: settings.night, settings.offline, settings.slownet (each .switch), settings.language (.popup), settings.keyboard (.table,
//              .add, .change, .remove, .status; the shortcut sheet's .sheet, .command, .recorder, .keys, .problem, .cancel, .set).
// Settings:    nightMode, offline, slowNetwork, uiLanguage, shortcut.….
#pragma once

#import "Settings/SettingsPage.h"

@interface ADIFGeneralPage : ADIFSettingsPage
- (void)setLanguage:(NSString *)code;
- (void)setOffline:(BOOL)on;
@end
