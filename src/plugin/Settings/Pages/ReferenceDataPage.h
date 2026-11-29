// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' Reference Data page: what ADIF Lint downloads and keeps on this Mac. Country data, LoTW users and IOTA groups (the
// lookups), POTA's parks and their outlines (the parks), and Map Detail's regions.
//
// Hosting:     a page of the Settings window (Settings/PageTable.mm, key data), made the first time it is needed.
// Identifiers: settings.country (.update), settings.lotwusers (.update), settings.iota (.update), settings.pota (.update),
//              settings.outlines (.location, .download, .status, .cards, .card, .remove, .none, .summary, .switch), settings.mapdetail
//              (.region, .level, .check, .download, .stop, .status, .regions, .none, .region.<path>).
// Settings:    outlinesLocation, parkOutlinesOn.
// Network:     each download goes through its service (Services/Country, LotwUsers, IotaGroups, PotaParks, ParkOutlines, MapDetail).
// See:         docs/ADIF-Lint-Settings-Redesign-Plan.md, section 3 and Phase 4.
#pragma once

#import "Settings/SettingsPage.h"

@interface ADIFReferenceDataPage : ADIFSettingsPage
/// Their groups' main buttons, which Settings puts in the headings; Country data's is the one its link focuses.
@property(nonatomic, readonly) NSButton *countryUpdate, *iotaUpdate, *potaUpdate;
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
