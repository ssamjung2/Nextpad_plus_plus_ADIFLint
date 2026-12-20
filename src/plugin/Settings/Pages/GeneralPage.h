// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' General page (key "general"): Night Mode, Offline Mode, a slow connection, the language, and Keyboard Shortcuts (the
// list, and the sheet that adds or changes one).
//
// Identifiers: settings.night, settings.offline, settings.slownet (each .switch), settings.language (.popup), settings.keyboard (.table,
//              .add, .change, .remove, .status; the shortcut sheet's .sheet, .command, .recorder, .keys, .problem, .cancel, .set).
// Settings:    nightMode, offline, slowNetwork, uiLanguage, shortcut.… (stored keys: never renamed).
#pragma once

#import "Settings/SettingsPage.h"

/// Settings' General page.
@interface ADIFGeneralPage : ADIFSettingsPage
/// The language popup shown at `code` ("" or unknown: Same as Nextpad++, its first item, which names Nextpad++'s language).
- (void)setLanguage:(NSString *)code;
/// Offline Mode's switch shown as it is set (Offline Mode can also be changed outside Settings).
- (void)setOffline:(BOOL)on;
@end
