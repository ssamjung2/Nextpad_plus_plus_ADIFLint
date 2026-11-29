// SPDX-License-Identifier: GPL-3.0-or-later

// The Settings window: its window made on first use and each page the first time it is needed, kept up to date and opened; Spot
// Configuration and Your Station as panels of their own. The shell calls these (content opens Settings through
// adifhost::openSettings).
//
// Settings:  settingsPage (the page shown last, shown again when Settings opens).
#pragma once

#import <Cocoa/Cocoa.h>

#include <string>

namespace settingswindow {

NSWindow *settingsWindow();  // made on first use, with no page made yet
void openSettings(NSInteger source);  // at a source's section (-1: the page shown last; -7: Map Display, the Map's look)
/// Settings opened at a setting, by its identifier: a group's ("settings.mapdetail") or a control's ("settings.station.call"), shown as
/// a search result is (its page made, the control in view with the keyboard on it); or at a page, by its key ("general") or an older
/// one ("profiles": the profiles, on Station & Profiles). false: no page has it (nothing opened).
bool showSetting(const std::string &ident);
void refreshSettingsOptions();  // the editor's switches, as they are now
void refreshMapDetail();  // Settings → Reference Data, Map Detail: the regions to choose from, and the ones downloaded

// What the shell tells Settings. Each does nothing while Settings hasn't been made, but openAccount and openProfiles, which make
// it; told a page not made yet, Settings keeps the latest and sets it when the page is made.
void offlineChanged();  // Offline Mode switched on or off (Network.h)
void recordPanelChanged(bool shown);  // the Record Panel shows (it can also be closed from its own close button)
void adifVersionChosen(const std::string &choice);  // its name ("3.0.9"), or "" for the newest
void adifVersionsChanged();  // the versions the tables know now (a newer one read at run time: SpecUpdate.h)
void languageChanged();  // the language setting (uiLanguage) or Nextpad++'s changed
void showWelcome();  // first run: a welcome, and Your Station open
void openAccount(const std::string &integration);  // at the account card of a catalog id
void openProfiles(const std::string &profile, bool facts);  // at its profiles: the profile named opened (or the list), at its Station Facts

// Settings/SectionPanels.mm: Spot Configuration (Settings' Spots section) and Your Station as panels of their own.
bool spotSourcesShown();
void openSpotSources();
void closeSpotSources();
bool stationShown();
void openStation();
void closeStation();

}  // namespace settingswindow
