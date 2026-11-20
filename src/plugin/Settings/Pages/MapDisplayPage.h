// Settings' Map Display page: how the Map looks, in eight groups, and Reset to Defaults (it was the Map's Map Appearance panel).
#pragma once

#import "Settings/SettingsPage.h"

@interface ADIFMapDisplayPage : ADIFSettingsPage
- (NSView *)firstControl;  // the palette, or its group's heading while the group is closed: where the Map's button puts the keyboard
@end
