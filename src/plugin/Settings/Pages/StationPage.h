// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Settings' Station & Profiles page: the first run's welcome, Your Station (the default station: its callsign, grid, logs folder and
// the profile in use) and the station profiles, a card each (Settings/Cards/ProfileCard.mm).
//
// Hosting:     a page of the Settings window (Settings/PageTable.mm, key station), made the first time it is needed; Your Station
//              can be lent to a panel of its own (Settings/SectionPanels.mm).
// Identifiers: settings.welcome; settings.station (Your Station) and its rows, settings.station.…; settings.profiles (Station
//              Profiles), settings.profiles.add, .list, .status, .none, and each card, settings.profile.<name>.
// Settings:    stationCall, stationGrid, logsFolder; qsoProfile and profileDefault through Services/Station.h (stored keys: never
//              renamed); the profiles themselves in the profiles file (station::profilesFile).
#pragma once

#import "Settings/SettingsPage.h"

@class ADIFProfileCard;
namespace adif {
struct TqslCertificate;
}

/// Settings' Station & Profiles page (page table key station).
@interface ADIFStationPage : ADIFSettingsPage
/// The first run's welcome, above Your Station: hidden until Settings' showWelcome shows it.
@property(nonatomic, readonly) NSTextField *welcome;
/// Your Station's callsign, where the welcome puts the keyboard.
@property(nonatomic, readonly) NSTextField *stationCall;
/// Shows Your Station's callsign, grid and logs folder as saved (nil: empty; no folder: "(none)"); saves nothing.
- (void)setStationCall:(NSString *)call grid:(NSString *)grid logsFolder:(NSString *)folder;
/// Your Station's status line: `text` (an English key, translated here), in red when not `ok`.
- (void)setStationStatus:(NSString *)text ok:(BOOL)ok;
/// What Station's heading and its line in the sidebar say of a callsign and grid: "KW9D · EN52WA", or "not set".
+ (NSString *)summaryOfCall:(NSString *)call grid:(NSString *)grid;
/// A card for each station profile, in the profiles file's order; a card with unsaved changes keeps them.
- (void)rebuildProfiles;
/// A status snapshot arrived: each card's certificates, Station Locations and logbook accounts from it.
- (void)statusArrived;
/// The page at its profiles: the profile named opened (nil: the list, its group scrolled into view), at its Station Facts.
- (void)showProfile:(NSString *)name facts:(BOOL)facts;
/// A card's Save: its fields checked and written to the profiles file; a rename follows into the profile in use and the default.
- (void)profileCardSave:(ADIFProfileCard *)card;
/// A card's Revert: its fields as saved.
- (void)profileCardRevert:(ADIFProfileCard *)card;
/// A card's Activate: its profile the one in use, which New QSO writes.
- (void)profileCardUse:(ADIFProfileCard *)card;
/// A card's Default: its profile the one in use each time Nextpad++ starts.
- (void)profileCardDefault:(ADIFProfileCard *)card;
/// A card's Duplicate: a copy of its profile after it, opened with its name to be typed over.
- (void)profileCardDuplicate:(ADIFProfileCard *)card;
/// A card's Remove: asks first, in a sheet; the default and the profile in use are cleared with it.
- (void)profileCardRemove:(ADIFProfileCard *)card;
/// A card's certificate chosen (nil: the Station Location's own), saved at once; one whose passphrase isn't saved asks for it
/// first, and `ask` asks for another (Enter Passphrase…).
- (void)profileCard:(ADIFProfileCard *)card choseCertificate:(const adif::TqslCertificate *)chosen ask:(BOOL)ask;
/// A card's Forget Passphrase: the certificate's passphrase for `call` removed from the Keychain.
- (void)profileCardForgetPassphrase:(ADIFProfileCard *)card call:(NSString *)call;
@end
