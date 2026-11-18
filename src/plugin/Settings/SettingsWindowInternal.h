// What the Settings window's file shares with the section panels', from ADIFLint.mm's file scope.
#pragma once

#import <Cocoa/Cocoa.h>

#import "Settings/SettingsWindow.h"

namespace settingswindow {

void ensureSettings();  // ADIF Lint Settings: made once, with what they say now

}  // namespace settingswindow
