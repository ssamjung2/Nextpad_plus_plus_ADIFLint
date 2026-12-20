// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' Sync page: a card for each Logs pipeline (Services/Sync.h): the applications and log files its QSOs come from, the steps
// they go through, and where they go (a log, always; a local logbook; the online logbooks, each when chosen).
//
// Hosting:     a page of the Settings window (Settings/PageTable.mm, key sync), made the first time it is needed.
// Identifiers: settings.sync (.help, .add, .startstop, .autostart, .activity, .state, .cards, .none); each pipeline's controls
//              settings.sync.<id>.…, its card's switch settings.sync.<id>.switch.
// Settings:    syncPipelines, through Services/Sync.h; monitorAutoStart, which is also Sync Activity's Start when Nextpad++ starts
//              (stored keys: never renamed).
// Network:     none of its own: Send Now and each online logbook send through Services/Sync.h.
#pragma once

#import "Settings/SettingsPage.h"

/// Settings' Sync page (page table key sync).
@interface ADIFSyncPage : ADIFSettingsPage
/// Its group, settings.sync, which Settings' link to Sync focuses.
@property(nonatomic, readonly) NSStackView *syncView;
/// The pipelines' cards made again, in the pipelines' order; the cards and sub-cards that were open stay open.
- (void)rebuildSyncCards;
/// Start Sync or Stop Sync, and each card's, sub-card's and pill's state from Sync's status.
- (void)fillSyncStatus;
@end
