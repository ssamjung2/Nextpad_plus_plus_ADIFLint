// Settings' Station page: the first run's welcome, Your Station, and the profile in use.
#pragma once

#import "Settings/SettingsPage.h"

@interface ADIFStationPage : ADIFSettingsPage
@property(nonatomic, readonly) NSTextField *welcome;      // the first run's, above Your Station: Settings' showWelcome shows it
@property(nonatomic, readonly) NSTextField *stationCall;  // Your Station's callsign, where the welcome puts the keyboard
- (void)setStationCall:(NSString *)call grid:(NSString *)grid logsFolder:(NSString *)folder;
- (void)setStationStatus:(NSString *)text ok:(BOOL)ok;
@end
