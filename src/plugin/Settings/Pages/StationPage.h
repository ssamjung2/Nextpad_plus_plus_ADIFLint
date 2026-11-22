// Settings' Station page: the first run's welcome, Your Station, and the profile in use.
#pragma once

#import "Settings/SettingsPage.h"

@interface ADIFStationPage : ADIFSettingsPage
@property(nonatomic, readonly) NSTextField *welcome;      // the first run's, above Your Station: Settings' showWelcome shows it
@property(nonatomic, readonly) NSTextField *stationCall;  // Your Station's callsign, where the welcome puts the keyboard
- (void)setStationCall:(NSString *)call grid:(NSString *)grid logsFolder:(NSString *)folder;
- (void)setStationStatus:(NSString *)text ok:(BOOL)ok;
/// What Station's heading and its line in the sidebar say of a callsign and grid: "KW9D · EN52WA", or "not set".
+ (NSString *)summaryOfCall:(NSString *)call grid:(NSString *)grid;
@end
