// What the Settings window's file shares with the section panels', from ADIFLint.mm's file scope (see PluginState.h).
#pragma once

#import <Cocoa/Cocoa.h>

// The document of Settings' window and of its sections as panels (SettingsWindow.mm).
@interface ADIFSettingsPage : NSView
@end

namespace pluginstate {

void ensureSettings();  // ADIF Lint Settings: made once, with what they say now

}  // namespace pluginstate
