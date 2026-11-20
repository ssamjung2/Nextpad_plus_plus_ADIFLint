// The Settings window: its pages and window, made on first use, kept up to date and opened; Spot Configuration and Your Station
// as panels of their own. The shell calls these (content opens Settings through adifhost::openSettings).
#pragma once

#import <Cocoa/Cocoa.h>

#include <string>

namespace settingswindow {

NSWindow *settingsWindow();  // made, with its pages, on first use
void openSettings(NSInteger source);  // at a source's section (-1: top; -7: Map Display, the Map's look)
void refreshSettingsOptions();  // the editor's switches, as they are now
void refreshMapDetail();  // Settings → Map Detail: the regions to choose from, and the ones downloaded

// What the shell tells Settings. Each does nothing while Settings hasn't been made, but openAccount and openProfiles, which make
// it.
void offlineChanged();  // Offline Mode switched on or off (Network.h)
void recordPanelChanged(bool shown);  // the Record Panel shows (it can also be closed from its own close button)
void adifVersionChosen(const std::string &choice);  // its name ("3.0.9"), or "" for the newest
void adifVersionsChanged();  // the versions the tables know now (a newer one read at run time: SpecUpdate.h)
void languageChanged();  // the language setting (uiLanguage) or Nextpad++'s changed
void showWelcome();  // first run: a welcome, and Your Station open
void openAccount(const std::string &integration);  // at the account card of a catalog id
void openProfiles(const std::string &profile, bool facts);  // at its Profiles: the profile named opened (or the list), at its Station Facts

// Settings/SectionPanels.mm: Spot Configuration (Settings' Spots section) and Your Station as panels of their own.
bool spotSourcesShown();
void openSpotSources();
void closeSpotSources();
bool stationShown();
void openStation();
void closeStation();

}  // namespace settingswindow
