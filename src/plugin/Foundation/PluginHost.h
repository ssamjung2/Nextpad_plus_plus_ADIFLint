// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// What the plugin's files reach through Foundation: the host, the active document and its version, and ADIFLint.ini read and
// written through the settings registry (PluginHost.mm), and the calls the shell defines (ADIFLint.mm, PanelTable.mm) that reach
// the editor, Settings and the panels: the document's lint result, the one way to write to the log (apply: edits as one undo step,
// refused when the log is not the version they were worked out from), the windows.
//
// Notifications: ADIFDocumentChangedNotification (posted by the editor's lint).
// Threading:     the main thread, all of it: the host's and Scintilla's messages (app, sci) are its AppKit objects', asserted in a
//                build without NDEBUG (Foundation/MainThread.h); so is the settings registry.
// See:           docs/design/WINDOWING_ARCHITECTURE.md, 10.3 "Layers" (how content reaches content) and 10.5 "Write to the log".
#pragma once

#import <Foundation/Foundation.h>

#include "NppPluginInterfaceMac.h"
#include "adif_edit.h"
#include "adif_lint.h"
#include "adif_scripts.h"
#include "adif_settings.h"
#include "adif_tools.h"
#include "adif_tqsl.h"

#include <cstdint>
#include <functional>
#include <string>
#include <string_view>
#include <vector>

@class NSWindow;

/// The settings registry, as the plugin's files name it: settings::stationCall.get().
namespace settings = adif::settings;

/// The host's handles, given to setInfo (the shell keeps them here).
extern NppData nppData;

/// The active document was checked again, or another became active (the editor's lint posts it, on the main thread): the
/// shell tells the modules that follow the active document, in one order.
extern NSString *const ADIFDocumentChangedNotification;
/// ADIFDocumentChangedNotification's userInfo key: @YES when the document is an ADI log, checked as one (not ADX, not another file).
extern NSString *const ADIFDocumentIsAdiKey;

namespace adifhost {

#pragma mark - The host and the active document

/// A message to the host (NPPM_…). Main thread (asserted).
intptr_t app(uint32_t msg, uintptr_t wp = 0, intptr_t lp = 0);
/// The Scintilla view that is active: the main view or the second.
NppHandle scintilla();
/// A message to the Scintilla view `h` (SCI_…). Main thread (asserted).
intptr_t sci(NppHandle h, uint32_t msg, uintptr_t wp = 0, intptr_t lp = 0);
/// The active buffer's id.
intptr_t buffer();
/// The active document's full path ("" when untitled).
std::string path();
/// Whether `path` names an ADI file by its extension: .adi or .adif, in any case (ADIF §IV.A).
bool isAdiPath(const std::string &path);
/// The active document's file name, or "an untitled document" in the language in use.
std::string documentName();
/// The text of the document in `h`, as Scintilla holds it: good until the document changes.
std::string_view text(NppHandle h);
/// Whether the document in `h` is UTF-8 (Scintilla's code page).
bool utf8(NppHandle h);
/// How ADIF lengths are counted: characters or bytes (Settings' countCharacters).
adif::LengthUnit lengthUnit();
/// The line ending the document in `h` uses: CR LF, CR or LF.
std::string eol(NppHandle h);
/// The time now in UTC, in `strftimeFormat` (at most 31 bytes).
std::string utcNow(const char *strftimeFormat);
/// A count with its word, in the language in use: "1 record", "3 records" (the tables' key is "{n} word|{n} words").
std::string plural(size_t n, const char *word);

/// Whether the host has said NPPN_READY (and not yet NPPN_SHUTDOWN): the editor's work waits for it.
bool ready();
/// Sets ready(): the shell's, at NPPN_READY and NPPN_SHUTDOWN.
void setReady(bool on);
/// Inserts and deletes seen in every document (SCN_MODIFIED), counted by the shell: what is worked out from a document stays good
/// while its buffer, this count and its length are the same.
uint64_t editCount();
/// Counts one insert or delete: the shell's, at SCN_MODIFIED.
void countEdit();

/// The active document as edits were worked out from it: the view it was read through, its buffer, the edits counted in every
/// document by then (editCount) and its length, the same key the lint's cache keeps. An edit in another document makes it stale
/// too (the count is every document's), which only refuses a write that would have been right.
struct Version {
    NppHandle view = 0;      ///< the view it was read through; 0: none (never current)
    intptr_t buffer = 0;     ///< the buffer it was read from
    uint64_t edits = ~0ull;  ///< editCount() then
    intptr_t length = -1;    ///< the document's length then
};
/// The active document's version, read through `h`, the view it is in (scintilla()); a view that isn't the active one has none
/// (never current).
Version version(NppHandle h);
/// Whether the active document is still `v`, unchanged, in the same view `h`: what apply checks before it writes. A writer that shows
/// the user a list asks it to say why it won't apply before it makes the list again.
bool current(NppHandle h, const Version &v);

#pragma mark - The lint

/// Lints text that isn't the active document (another log, a download), with its model, as the checks are set.
adif::LintResult lintText(std::string_view text);
/// Why the log's structure rules out an edit that moves or rebuilds records (wrong lengths, broken tags, a record with no <EOR>),
/// in the language in use; "" when nothing does.
std::string structureProblem(const adif::LintResult &r);
/// "Log: US-7929.adi": the active document, as the log tools and panels name it, in the language in use.
NSString *logLine();
/// Whether the log has a QSO record.
bool hasRecords(const adif::LintResult &r);

/// The lint result (with its model) for the active document in `h`: the one kept, unless the document changed since; then linted
/// again. Good until the next lint. The shell defines it (the editor's).
const adif::LintResult &lint(NppHandle h);
/// The active document in `h` linted now, changed or not (New QSO, Enrich Log). Good until the next lint.
const adif::LintResult &lintNow(NppHandle h);
/// The ADIF versions the checks can follow (Settings → Linting, Check Log), each as its kept value and the title shown: "" the newest,
/// "file" the version each log declares, then each version ("3.1.4"), newest first.
std::vector<std::pair<std::string, std::string>> adifVersionChoices();
/// The ADIF version chosen: one of adifVersionChoices()' kept values.
std::string adifVersionChoice();
/// Chooses the ADIF version the checks follow: kept, Settings and Check Log told, and the active log checked again. Nothing happens
/// when it is the one chosen already.
void chooseAdifVersion(const std::string &choice);
/// Treats the active buffer as ADIF (any extension) and checks it again now.
void validate(NppHandle h);
/// Treats the active buffer as ADIF (any extension), without checking it now.
void treatAsAdif();
/// The one way to write to a log: sorted, non-overlapping edits worked out from the active document at version `v`, applied as one
/// undo step, then the buffer treated as ADIF and checked again. Nothing is written, and nullptr returned, when the document in `h`
/// is not `v` (it changed, or another is active); else the check's result. The caller says a refusal ("Not written: …").
[[nodiscard]] const adif::LintResult *apply(NppHandle h, const Version &v, const std::vector<adif::TextEdit> &edits);
/// What a writer that showed a list of changes says, in its status line and to VoiceOver, when apply refused it because the log
/// changed after the list was made (the list then made again): "Not written: …", in the language in use.
std::string notWrittenListChanged();
/// What a writer whose result arrived later (a reply, a background job) says of the records it couldn't find again in the log as it
/// is then (they changed or went, or another log was active), naming each (`names`: "K7AFS 2026-10-06 10:10"; ten at most, then
/// "…"): "Not written: …".
std::string notWrittenNotFound(const std::vector<std::string> &names);
/// Whether the document in `h` is read-only in the editor.
bool readOnly(NppHandle h);

#pragma mark - Commands and windows the shell reaches

/// Fix Field Lengths on the active document, as its menu command does.
void fixLengths();
/// Opens Uploads & Confirmations (the Map's footer reaches it).
void openUploads();
/// Opens the Contest window (New QSO's Contest... button).
void openContest();
/// Opens Edit Scripts (Operating Aids' menu).
void openEditScripts();
/// Opens Bulk Edit, or Time Shift (`shift`), on the records selected in the Log Table (`fromTable`) or on the whole log: a log tool's
/// window opened from a panel.
void openBulkEdit(bool shift, bool fromTable);
/// Opens Sort and Organize, seeded (`seeded`) with a sort and a field order (the Log Table's).
void openOrganize(bool seeded, const std::vector<adif::SortKey> &seedKeys, const std::vector<std::string> &seedFields);
/// Check Log..., Remove Duplicates... and Compare and Merge Logs..., as their menu items open them: the Logbook's Log Tools.
void openCheckLog();
void openRemoveDuplicates();
void openCompareLogs();
/// Compare and Merge Logs with the log at `path` (ADIF, ADX or Cabrillo), what copying it in goes through: the Logbook's Import.
void openCompareLogs(const std::string &path);
/// Log Summary... and Awards..., as their menu items open them: the Log Table's rows' menu, where the Logbook's panels aren't.
void openLogSummary();
void openAwards();
/// Enrich Log for `records` only (the Logbook's chosen QSOs, else those shown) from `source` (an ADIFSource: QRZ.com, HamQTH or
/// Country Data), and Enrich Log for the whole log, as its menu item opens it: the Logbook's Enrich menus.
void openEnrichFor(long source, const std::vector<adif::Record> &records);
void openEnrichLog();
/// Upload to `service` (an adif::UploadService, as int) for `records` only: the Logbook's Upload menus.
void openUploadFor(int service, const std::vector<adif::Record> &records);
/// World Map of These QSOs: the World Map view in History, with only `records` shown (map::showThese).
void showWorldMapOf(const std::vector<adif::Record> &records);
/// The Import (`exports` false) or Export family's windows (Tools/Families.h): their names in its popup's order, English, marked
/// for translation. The Logbook's Import and Export menus list them.
std::vector<NSString *> familyNames(bool exports);
/// Opens a window of the Import or Export family by its place in familyNames(), as the family's popup does.
void openFamily(bool exports, long member);
/// Records saved as a CSV file where the user chooses, the outcome given to `said` for the caller's status line: Export CSV's save
/// (logtools::saveCsv), for the Log Table. The shell defines it.
void saveCsv(const std::vector<adif::Record> &recs, const std::vector<std::string> &columns, NSWindow *window,
             void (^said)(NSString *text, int severity));
/// A call tip at the caret, wrapped (wrap()).
void showTip(NppHandle h, const std::string &text);
/// A call tip at `pos`, as written (not wrapped).
void showTip(NppHandle h, intptr_t pos, const std::string &text);
/// `s` in lines of at most `width` characters at its spaces, each line after the first indented by four (call tips don't wrap).
std::string wrap(const std::string &s, size_t width = 96);
/// The caret moved to `pos` and scrolled into view; with `focus`, Nextpad++'s main window and the editor made key.
void goTo(NppHandle h, size_t pos, bool focus);

#pragma mark - ADIFLint.ini

/// The plugins' config folder (where ADIFLint.ini is); "" when the host has none.
std::string configDir();

/// Whether ADIFLint.ini wasn't there when it was last read (the welcome shows then), until the welcome has shown.
bool firstRun();
/// The welcome has shown: firstRun() is false from now.
void welcomed();
/// Whether each log is checked against the ADIF version it declares (the version chosen is "file").
bool fileVersion();
/// ADIFLint.ini read into the settings registry (adif_settings.h), the registry made to save the file and post its changes: the
/// shell's, at setInfo, and again at NPPN_READY.
void loadSettings();
/// ADIFLint.ini written from the registry. A declaration's set saves the file already, so this only writes it again (the editor's
/// options and QSO Fields' save still call it after their sets). Written as a new file put in the old one's place (through a link,
/// at the file it names), so a failed write leaves the file as it was: the values stay in force, the first failure of a run of them
/// is logged, and the next save writes them all.
void saveSettings();

#pragma mark - Settings

/// The Settings window, at a source's section: an ADIFSource (0 or more), its integration's account card; -3 country data, -4 spots (its panel
/// when Spot Configuration shows as one), -5 applications, -6 Sync, -7 Map Display (the Map's look); any other, as it was left.
void openSettings(long source);
/// The Settings window at Station & Profiles: the profile named opened (none: the list), at its Station Facts (`facts`).
void openProfiles(const std::string &profile, bool facts);
/// Settings → Accounts at an integration's card (the catalog's id), opened; one not set up yet is set up at once.
void openAccount(const std::string &integration);
/// An editor option turned on or off by its index, from Settings' switches: 0 validate while typing, 1 colour, 2 autocomplete,
/// 3 count characters, 4 ADX files, 5 check the log when a file opens, 6 the Record Panel shown.
void setEditorOption(long option, bool on);
/// Whether the Record Panel shows.
bool recordPanelShown();
/// The accounts changed: New QSO's lookup follows (`startWithDefault`: the account Look up uses changed).
void lookupAccountsChanged(bool startWithDefault);
/// A credential saved or removed for a source (an ADIFSource): Enrich Log's account follows.
void enrichAccountChanged(long source);
/// A TQSL certificate chosen for a station profile (Settings → Station & Profiles): its passphrase asked for on a sheet over `parent`
/// when its key needs one, or when `ask` (Tools/TqslPassphrase.h); `done` gets YES when it is ready to sign with, NO when the sheet
/// was cancelled.
void ensureTqslPassphrase(NSWindow *parent, const adif::TqslCertificate &c, bool ask, void (^done)(bool ready));

#pragma mark - Files and panels

/// Opens a file in Nextpad++ (it opens asynchronously); with `newQso`, New QSO opens on it once it is the active document. False
/// when the host refused.
bool openFile(const std::string &path, bool newQso);
/// The paths of the files open in Nextpad++ (untitled tabs aren't listed). `*known` is false when the host doesn't say (an older
/// Nextpad++ answers none, even with a document open): then nothing can be ruled out.
std::vector<std::string> openFiles(bool *known);
/// New QSO on the active document, as New QSO... does.
void openNewQso();
/// Opens QSO Details, worked out for New QSO's contact as it opens (PanelTable.mm defines it).
void openQsoDetails();
/// Whether Operating Aids shows as a panel of its own (its window, or its frame in the one window).
bool aidsPanelShown();
/// Opens Operating Aids as a panel of its own.
void openAidsPanel();
/// Closes Operating Aids' panel.
void closeAidsPanel();
/// The scripts' variables (adif_scripts.h): New QSO's fields, your station's and its profile's Station Facts, the running
/// contest's exchange.
adif::scripts::Values scriptValues();
/// The scripts changed: Operating Aids follow.
void scriptsChanged();
/// Whether Spot Configuration (Settings' Spots section as a panel of its own) shows.
bool spotSourcesShown();
/// Opens Spot Configuration as a panel of its own.
void openSpotSources();
/// Closes Spot Configuration's panel.
void closeSpotSources();
/// Whether Your Station (Settings' section as a panel of its own) shows.
bool stationShown();
/// Opens Your Station as a panel of its own.
void openStation();
/// Closes Your Station's panel.
void closeStation();
/// Whether New QSO is open (its window, or its frame in the one window).
bool newQsoShown();
/// Opens New QSO, or closes it when it shows (the panel table closes it through this).
void toggleNewQso();
/// The station profile or activation changed: New QSO's rows follow.
void stationChanged();
/// A newer ADIF version joined the tables (SpecUpdate.h): the version chosen, Settings' and Check Log's choices and the open log
/// follow.
void specTablesChanged();

}  // namespace adifhost
