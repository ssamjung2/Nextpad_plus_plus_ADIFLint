// What ADIFLint.mm (the editor glue) offers the other plugin files: the active
// document, its lint result, edits as one undo step, and saved settings.
#pragma once

#import <Foundation/Foundation.h>

#include "NppPluginInterfaceMac.h"
#include "adif_edit.h"
#include "adif_lint.h"
#include "adif_scripts.h"
#include "adif_tools.h"

#include <functional>
#include <string>
#include <string_view>
#include <vector>

// The active document was checked again, or another became active (the editor's lint posts it, on the main thread): the
// shell tells the modules that follow the active document, in one order.
extern NSString *const ADIFDocumentChangedNotification;
extern NSString *const ADIFDocumentIsAdiKey;  // userInfo: @YES when it is an ADI log, checked as one (not ADX, not another file)

namespace adifhost {

NppHandle scintilla();  // the active view
intptr_t sci(NppHandle h, uint32_t msg, uintptr_t wp = 0, intptr_t lp = 0);
intptr_t buffer();                // the active buffer id
std::string path();               // the active document's full path ("" when untitled)
std::string documentName();       // its file name, or "an untitled document"
std::string_view text(NppHandle h);
bool utf8(NppHandle h);
adif::LengthUnit lengthUnit();
std::string eol(NppHandle h);
std::string utcNow(const char *strftimeFormat);
std::string plural(size_t n, const char *word);  // "1 record", "3 records"

// Lint text that isn't the active document (another log, a download), with its model.
adif::LintResult lintText(std::string_view text);
// Why the log's structure rules out an edit that moves or rebuilds records, or "".
std::string structureProblem(const adif::LintResult &r);
NSString *logLine();  // "Log: US-7929.adi": the active document, as the log tools and panels name it
bool hasRecords(const adif::LintResult &r);  // the log has a QSO record

// The lint result (with model) for the active document, re-linted if it changed.
const adif::LintResult &lint(NppHandle h);
// The ADIF version the checks follow (Settings, Check Log): "" the newest, "file" the version
// each log declares, or one version ("3.1.4"). The choices are kept value and shown title,
// newest first; choosing one keeps it and checks the active log again.
std::vector<std::pair<std::string, std::string>> adifVersionChoices();
std::string adifVersionChoice();
void chooseAdifVersion(const std::string &choice);
// Treat the active buffer as ADIF (any extension) and re-check it now.
void validate(NppHandle h);
// Apply sorted, non-overlapping edits as one undo step, then re-check.
void apply(NppHandle h, const std::vector<adif::TextEdit> &edits);
bool readOnly(NppHandle h);
void fixLengths();  // Fix Lengths on the active document (the menu command)
void openUploads();  // Uploads & Confirmations (the menu command)
void openContest();  // the Contest window (New QSO's Contest... button)
void openEditScripts();  // Edit Scripts (Operating Aids' menu)
// Bulk Edit, or Time Shift (shift), on the records selected in the Log Table (fromTable); and Sort and Organize, seeded with a
// sort and a field order (the Log Table's): the log tools' windows, opened from a panel.
void openBulkEdit(bool shift, bool fromTable);
void openOrganize(bool seeded, const std::vector<adif::SortKey> &seedKeys, const std::vector<std::string> &seedFields);
void showTip(NppHandle h, const std::string &text);  // a call tip at the caret
void goTo(NppHandle h, size_t pos, bool focus);  // caret to pos, scrolled into view; focus: make the editor key

// The plugin config folder (where ADIFLint.ini is); "" when the host has none.
std::string configDir();

// Settings kept in ADIFLint.ini next to the plugin's own.
std::string setting(const std::string &key);
void setSetting(const std::string &key, const std::string &value);
// Removes the settings whose keys match (moved elsewhere: the accounts, to ADIFLint-integrations.json).
void removeSettings(const std::function<bool(std::string_view key)> &matching);

void openSettings(long source);  // the Settings window, at a source's section (-1: top)
// The Settings window at its Profiles: the profile named opened (none: the list), at its Station Facts.
void openProfiles(const std::string &profile, bool facts);
// Settings → Accounts at an integration's card (the catalog's id), opened; one not set up yet is set up at once.
void openAccount(const std::string &integration);

// Open a file in Nextpad++ (it opens asynchronously); with newQso, New QSO opens on it
// once it is the active document. False when the host refused.
bool openFile(const std::string &path, bool newQso);
// The paths of the files open in Nextpad++ (untitled tabs aren't listed). *known is
// false when the host doesn't say (an older Nextpad++): then nothing can be ruled out.
std::vector<std::string> openFiles(bool *known);
void openNewQso();      // New QSO on the active document
void openQsoDetails();  // QSO Details, worked out for New QSO's contact as it opens
// Operating Aids as a panel of its own (beside the Map, or a tab in the console): while it shows
// the aids are there, not in New QSO's strip.
bool aidsPanelShown();
void openAidsPanel();
void closeAidsPanel();
// The scripts' variables now (adif_scripts.h): New QSO's fields, your station's and its profile's
// Station Facts, the running contest's exchange. Scripts changed: Operating Aids follow.
adif::scripts::Values scriptValues();
void scriptsChanged();
// Settings sections as panels of their own: Spot Sources (its Spots section) and Your Station.
bool spotSourcesShown();
void openSpotSources();
void closeSpotSources();
bool stationShown();
void openStation();
void closeStation();
bool newQsoShown();     // New QSO is open (its window, or its frame in the Operating Console)
void toggleNewQso();    // open it, or close it when it shows (the Map's toolbar button)
void stationChanged();  // the station profile or activation changed: New QSO follows
void specTablesChanged();  // a newer ADIF version joined the tables (SpecUpdate.h): the version chosen, the menus and the open log follow

}  // namespace adifhost
