// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' Reference Data page: what ADIF Lint downloads and keeps on this Mac, in three groups: Lookups (country data, LoTW users,
// IOTA groups), Parks (POTA's parks and their outlines) and Map detail (Map Detail's regions). Each dataset is a row alike: its name
// and purpose, a status pill and one action, its status under it; a dataset in parts shows them under its row with Manage….
//
// Hosting:     a page of the Settings window (Settings/PageTable.mm, key data), made the first time it is needed.
// Identifiers: the groups settings.lookups, settings.parks, settings.mapdetail; a row each, settings.country, settings.lotwusers,
//              settings.iota, settings.pota, settings.outlines, settings.mapregions (their controls: ReferenceDataPage.mm).
// Settings:    outlinesLocation, parkOutlinesOn (stored keys: never renamed).
// Network:     each download goes through its service (Services/Country, LotwUsers, IotaGroups, PotaParks, ParkOutlines, MapDetail).
// See:         docs/design/ADIF-Lint-Settings-Redesign-Plan.md, section 3 and Phase 4.
#pragma once

#import "Settings/SettingsPage.h"

/// Settings' Reference Data page (page table key data).
@interface ADIFReferenceDataPage : ADIFSettingsPage
/// Country data's action (Update, or Download), which Settings' link to the country data focuses.
@property(nonatomic, readonly) NSButton *countryUpdate;
/// Country data's status: what a download said, and whether it worked; also the status as it is, each time Settings is refreshed.
- (void)setCountryStatus:(NSString *)text ok:(BOOL)ok;
/// The LoTW users list's status, as setCountryStatus:ok: says country data's.
- (void)setLotwUsersStatus:(NSString *)text ok:(BOOL)ok;
/// The IOTA groups' status, as setCountryStatus:ok: says country data's.
- (void)setIotaStatus:(NSString *)text ok:(BOOL)ok;
/// POTA's park list's status, as setCountryStatus:ok: says country data's; Park outlines' locations follow the list.
- (void)setPotaStatus:(NSString *)text ok:(BOOL)ok;
/// Map Detail: the regions to choose from ([identifier, name]), the levels of detail ([zoom, name, word, what it holds]), and a card
/// for each region downloaded ([path, name, summary, size, outline or NSNull]). The region and level chosen stay where still listed.
- (void)setMapDetailChoices:(NSArray<NSArray *> *)choices levels:(NSArray<NSArray *> *)levels installed:(NSArray<NSArray *> *)installed;
/// Map Detail after a check, while downloading, and when done: what to say, and which buttons work. A check's or a download's end
/// is announced to VoiceOver.
- (void)setMapDetailState:(NSString *)message ok:(BOOL)ok checked:(BOOL)checked busy:(BOOL)busy;
@end
