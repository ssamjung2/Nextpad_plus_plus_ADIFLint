// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Settings window: its window made on first use and each page the first time it is needed, kept up to date and opened; Spot
// Configuration and Your Station as panels of their own. The shell calls these (content opens Settings through
// adifhost::openSettings).
//
// Settings: settingsPage (the page shown last, shown again when Settings opens).
#pragma once

#import <Cocoa/Cocoa.h>

#include <string>

namespace settingswindow {

/// Settings' window, made on first use with no page made yet (Settings itself made first, if it isn't).
NSWindow *settingsWindow();
/// Settings brought forward at a source's section (-1: the page shown last; -4: spots, in Spot Configuration's panel when that shows;
/// -7: Map Display, the Map's look); what is saved read again into its pages, but for -7.
void openSettings(NSInteger source);
/// Settings opened at a setting, by its identifier: a group's ("settings.mapdetail") or a control's ("settings.station.call"), shown as
/// a search result is (its page made, the control in view with the keyboard on it); or at a page, by its key ("general") or an older
/// one ("profiles": the profiles, on Station & Profiles). false: no page has it (nothing opened).
bool showSetting(const std::string &ident);
/// The editor's and the lint's switches (Editor, Linting) and the Record Panel's, as the settings and the host have them.
void refreshSettingsOptions();
/// Settings → Reference Data, Map Detail: the regions to choose from, and the ones downloaded.
void refreshMapDetail();

/// Offline Mode switched on or off (Foundation/Network.h). Like each of the calls the shell tells Settings with, it does nothing while
/// Settings isn't made (openAccount and openProfiles make it); told a page not made yet, Settings keeps the latest and sets it when the
/// page is made.
void offlineChanged();
/// The Record Panel shown or not (it can also be closed from its own close button).
void recordPanelChanged(bool shown);
/// The ADIF version chosen: its name ("3.0.9"), or "" for the newest.
void adifVersionChosen(const std::string &choice);
/// The versions the spec tables know changed (a newer one read at run time: Services/SpecUpdate.h).
void adifVersionsChanged();
/// The language setting (uiLanguage) or Nextpad++'s language changed.
void languageChanged();
/// First run: Station & Profiles shown with its welcome, the keyboard in its callsign field. Nothing before Settings is made.
void showWelcome();
/// Settings brought forward at the account card of a catalog id (Accounts), made if it isn't.
void openAccount(const std::string &integration);
/// Settings brought forward at its station profiles: the profile named opened (or the list), at its Station Facts when `facts`.
void openProfiles(const std::string &profile, bool facts);

/// Whether Spot Configuration (Settings' Spots section as a panel of its own, SectionPanels.mm) shows: its window, or its frame in the
/// console.
bool spotSourcesShown();
/// Spot Configuration opened (made the first time), the section's controls in it, or brought forward.
void openSpotSources();
/// Spot Configuration closed, its controls back in Settings.
void closeSpotSources();
/// Whether Your Station (Station & Profiles' section as a panel of its own) shows: its window, or its frame in the console.
bool stationShown();
/// Your Station opened (made the first time), the section's controls in it, or brought forward.
void openStation();
/// Your Station closed, its controls back in Settings.
void closeStation();

}  // namespace settingswindow
