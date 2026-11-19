// Settings' Map page: Map Detail, a card for each region downloaded.
#pragma once

#import "Settings/SettingsPage.h"

@interface ADIFMapPage : ADIFSettingsPage
- (void)setMapDetailChoices:(NSArray<NSArray *> *)choices
                     levels:(NSArray<NSArray *> *)levels
                  installed:(NSArray<NSArray *> *)installed;  // a card for each: [path, name, summary, footnote, outline or NSNull]
// After a check, while downloading, and when done: what to say, and which buttons work.
- (void)setMapDetailState:(NSString *)message ok:(BOOL)ok checked:(BOOL)checked busy:(BOOL)busy;
@end
