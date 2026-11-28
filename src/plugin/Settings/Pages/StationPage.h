// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' Station & Profiles page: the first run's welcome, Your Station (the default station: its callsign, grid, logs folder and
// the profile in use) and the station profiles, a card each.
//
// Hosting:     a page of the Settings window; Your Station can be a panel of its own (Settings/SectionPanels.mm).
// Identifiers: settings.welcome; settings.station (Your Station) and its rows, settings.station.…; settings.profiles (Station
//              Profiles), settings.profiles.add, .list, .status, .none, and each card, settings.profile.<name>.
// Settings:    stationCall, stationGrid, logsFolder; profileDefault (through the cards).
#pragma once

#import "Settings/SettingsPage.h"

@class ADIFProfileCard;
namespace adif {
struct TqslCertificate;
}

@interface ADIFStationPage : ADIFSettingsPage
@property(nonatomic, readonly) NSTextField *welcome;      // the first run's, above Your Station: Settings' showWelcome shows it
@property(nonatomic, readonly) NSTextField *stationCall;  // Your Station's callsign, where the welcome puts the keyboard
- (void)setStationCall:(NSString *)call grid:(NSString *)grid logsFolder:(NSString *)folder;
- (void)setStationStatus:(NSString *)text ok:(BOOL)ok;
/// What Station's heading and its line in the sidebar say of a callsign and grid: "KW9D · EN52WA", or "not set".
+ (NSString *)summaryOfCall:(NSString *)call grid:(NSString *)grid;
/// A card for each station profile, in the profiles file's order; a card with unsaved changes keeps them.
- (void)rebuildProfiles;
/// A status snapshot arrived: each card's certificates, Station Locations and logbook accounts from it.
- (void)statusArrived;
/// The page at its profiles: the profile named opened (nil: the list, its group scrolled into view), at its Station Facts.
- (void)showProfile:(NSString *)name facts:(BOOL)facts;
// A card's actions.
- (void)profileCardSave:(ADIFProfileCard *)card;
- (void)profileCardRevert:(ADIFProfileCard *)card;
- (void)profileCardUse:(ADIFProfileCard *)card;
- (void)profileCardDefault:(ADIFProfileCard *)card;
- (void)profileCardDuplicate:(ADIFProfileCard *)card;
- (void)profileCardRemove:(ADIFProfileCard *)card;
- (void)profileCard:(ADIFProfileCard *)card choseCertificate:(const adif::TqslCertificate *)chosen ask:(BOOL)ask;
- (void)profileCardForgetPassphrase:(ADIFProfileCard *)card call:(NSString *)call;
@end
