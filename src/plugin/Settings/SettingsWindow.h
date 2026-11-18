// The Settings window: its panel and window, made on first use, kept up to date and opened; Spot Configuration and Your Station
// as panels of their own. The shell calls these (content opens Settings through adifhost::openSettings).
#pragma once

#import <Cocoa/Cocoa.h>

@class ADIFSettingsPanel;

namespace settingswindow {

ADIFSettingsPanel *panel();  // nil until Settings is first made
NSWindow *settingsWindow();  // made, with the panel, on first use
void openSettings(NSInteger source);  // at a source's section (-1: top)
void refreshSettingsOptions();  // the editor's switches, as they are now
void refreshMapDetail();  // Settings → Map Detail: the regions to choose from, and the ones downloaded

// Settings/SectionPanels.mm: Spot Configuration (Settings' Spots section) and Your Station as panels of their own.
bool spotSourcesShown();
void openSpotSources();
void closeSpotSources();
bool stationShown();
void openStation();
void closeStation();

}  // namespace settingswindow
