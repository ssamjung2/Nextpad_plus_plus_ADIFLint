// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' Linting page: what ADIF Lint checks logs against (the ADIF version, and newer ones from adif.org.uk), ADX files, Check
// Log when a log opens, and the rules it checks, a link to their list.
//
// Hosting:     a page of the Settings window (Settings/PageTable.mm), made the first time it is needed.
// Identifiers: settings.adifversion (.popup, .weekly, .check, .update), settings.adx (.switch), settings.checklog
//              (settings.checkonopen.switch), settings.rules (.link).
// Settings:    adifVersion, adifCheckWeekly, checkAdx, checkLogOnOpen.
// Network:     the rules' link opens docs/RULES.md on the project's page in the browser (Foundation/Network.h's ADIFOpenURL, which
//              Offline Mode refuses).
// See:         docs/RULES.md; docs/ADIF-Lint-Settings-Redesign-Plan.md, Phase 6.
#pragma once

#import "Settings/SettingsPage.h"

@interface ADIFLintingPage : ADIFSettingsPage
- (void)setAdxCheck:(BOOL)on;
- (void)setCheckLogOnOpen:(BOOL)on;
- (void)setAdifVersion:(NSString *)version;  // its name ("3.0.9"), "file" for each log's own, or "" for the newest
- (void)refreshAdifVersions;  // the versions the tables know now (a newer one read at run time: SpecUpdate.h)
@end
