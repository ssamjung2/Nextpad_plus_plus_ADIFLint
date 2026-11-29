// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' Reference Data page: what ADIF Lint downloads and keeps on this Mac, in the Settings plan's three groups: Lookups (country
// data, LoTW users, IOTA groups), Parks (POTA's parks and their outlines) and Map detail (Map Detail's regions). Each dataset is a
// row alike (the plan's section 5): its name and purpose, a status pill and one action, its status under it; a dataset in parts
// shows them under its row with Manage....
//
// Hosting:     a page of the Settings window (Settings/PageTable.mm, key data), made the first time it is needed.
// Identifiers: the groups settings.lookups, settings.parks, settings.mapdetail; the rows settings.country (.update), settings.lotwusers
//              (.update), settings.iota (.update), settings.pota (.update), settings.outlines (.manage, .status; its parts .parts:
//              .location, .download, .cards, .card, .remove, .none, .summary) and .switch's row, settings.mapregions (.manage, and
//              settings.mapdetail.stop while busy; its status settings.mapdetail.status; its parts settings.mapdetail.parts: .region,
//              .level, .check, .download, .regions, .none, .region.<path>).
// Settings:    outlinesLocation, parkOutlinesOn.
// Network:     each download goes through its service (Services/Country, LotwUsers, IotaGroups, PotaParks, ParkOutlines, MapDetail).
// See:         docs/ADIF-Lint-Settings-Redesign-Plan.md, section 3 and Phase 4.
#pragma once

#import "Settings/SettingsPage.h"

@interface ADIFReferenceDataPage : ADIFSettingsPage
/// Country data's action (Update, or Download), which Settings' link to the country data focuses.
@property(nonatomic, readonly) NSButton *countryUpdate;
/// What a download said (the status it shows), and whether it worked; also the status as it is now, when Settings is made.
- (void)setCountryStatus:(NSString *)text ok:(BOOL)ok;
- (void)setLotwUsersStatus:(NSString *)text ok:(BOOL)ok;
- (void)setIotaStatus:(NSString *)text ok:(BOOL)ok;
- (void)setPotaStatus:(NSString *)text ok:(BOOL)ok;
/// Map Detail: the regions to choose from, the levels of detail, and a card for each region downloaded: [path, name, summary,
/// footnote, outline or NSNull].
- (void)setMapDetailChoices:(NSArray<NSArray *> *)choices levels:(NSArray<NSArray *> *)levels installed:(NSArray<NSArray *> *)installed;
/// Map Detail after a check, while downloading, and when done: what to say, and which buttons work.
- (void)setMapDetailState:(NSString *)message ok:(BOOL)ok checked:(BOOL)checked busy:(BOOL)busy;
@end
