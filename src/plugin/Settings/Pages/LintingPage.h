// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' Linting page: what ADIF Lint checks logs against (the ADIF version, and newer ones from adif.org.uk), ADX files, Check
// Log when a log opens, and the rules it checks, a link to their list.
//
// Hosting:     a page of the Settings window (Settings/PageTable.mm, key linting), made the first time it is needed.
// Identifiers: settings.adifversion (.popup, .weekly, .check, .update), settings.adx (.switch), settings.checklog
//              (settings.checkonopen.switch), settings.rules (.link).
// Settings:    adifVersion, adifCheckWeekly, checkAdx, checkLogOnOpen (stored keys: never renamed).
// Network:     the rules' link opens docs/RULES.md on the project's page in the browser (Foundation/Network.h's ADIFOpenURL, which
//              Offline Mode refuses); Check Now and the weekly look read adif.org.uk (Services/SpecUpdate.h).
// See:         docs/RULES.md; docs/design/ADIF-Lint-Settings-Redesign-Plan.md, Phase 6.
#pragma once

#import "Settings/SettingsPage.h"

/// Settings' Linting page (page table key linting).
@interface ADIFLintingPage : ADIFSettingsPage
/// Shows Check ADX files as set elsewhere (the setting is checkAdx); saves nothing.
- (void)setAdxCheck:(BOOL)on;
/// Shows Check the log when a file opens as set elsewhere (the setting is checkLogOnOpen); saves nothing.
- (void)setCheckLogOnOpen:(BOOL)on;
/// Shows the ADIF version chosen elsewhere: its name ("3.0.9"), "file" for each log's own ADIF_VER, or "" for the newest.
/// A version the popup doesn't list shows as its first item. Saves nothing.
- (void)setAdifVersion:(NSString *)version;
/// The popup's versions made again from those the tables know (a newer one can be read at run time: Services/SpecUpdate.h),
/// the version chosen kept where it is still listed.
- (void)refreshAdifVersions;
@end
