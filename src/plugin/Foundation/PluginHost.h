// What the plugin's files reach through Foundation: the host, the active document and its version, and ADIFLint.ini read and
// written through the settings registry (PluginHost.mm), and the calls the shell defines (ADIFLint.mm) that reach the editor,
// Settings and the panels: the document's lint result, the one way to write to the log (apply: edits as one undo step, refused
// when the log is no longer the version they were worked out from), the windows.
//
// Threading: the main thread, all of it: the host's and Scintilla's messages (app, sci) are its AppKit objects', asserted in a build
//            without NDEBUG (Foundation/MainThread.h); so is the settings registry.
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

extern NppData nppData;  // the host's handles, from setInfo (the shell)

// The active document was checked again, or another became active (the editor's lint posts it, on the main thread): the
// shell tells the modules that follow the active document, in one order.
extern NSString *const ADIFDocumentChangedNotification;
extern NSString *const ADIFDocumentIsAdiKey;  // userInfo: @YES when it is an ADI log, checked as one (not ADX, not another file)

namespace adifhost {

intptr_t app(uint32_t msg, uintptr_t wp = 0, intptr_t lp = 0);  // a message to the host
NppHandle scintilla();  // the active view
intptr_t sci(NppHandle h, uint32_t msg, uintptr_t wp = 0, intptr_t lp = 0);
intptr_t buffer();                // the active buffer id
std::string path();               // the active document's full path ("" when untitled)
bool isAdiPath(const std::string &path);  // an ADI file by its name (.adi, .adif)
std::string documentName();       // its file name, or "an untitled document"
std::string_view text(NppHandle h);
bool utf8(NppHandle h);
adif::LengthUnit lengthUnit();
std::string eol(NppHandle h);
std::string utcNow(const char *strftimeFormat);
std::string plural(size_t n, const char *word);  // "1 record", "3 records"

// The host said NPPN_READY (and not yet NPPN_SHUTDOWN): the editor's work waits for it. The shell sets it.
bool ready();
void setReady(bool on);
// Inserts and deletes seen in the documents (SCN_MODIFIED), counted by the shell: what is worked out from a document stays
// good while its buffer, this count and its length are the same.
uint64_t editCount();
void countEdit();

/// The active document as edits were worked out from it: the view it was read through, its buffer, the edits counted in every
/// document by then (editCount) and its length, the same key the lint's cache keeps. An edit in another document makes it stale
/// too (the count is every document's), which only refuses a write that would have been right.
struct Version {
    NppHandle view = 0;
    intptr_t buffer = 0;
    uint64_t edits = ~0ull;
    intptr_t length = -1;
};
/// The active document's version now, read through `h`, the view it is in (scintilla()); a view that isn't the active one has none
/// (never current).
Version version(NppHandle h);
/// Whether the active document is still `v`, unchanged, in the same view `h`: what apply checks before it writes. A writer that shows
/// the user a list asks it to say why it won't apply before it makes the list again.
bool current(NppHandle h, const Version &v);

// Lint text that isn't the active document (another log, a download), with its model.
adif::LintResult lintText(std::string_view text);
// Why the log's structure rules out an edit that moves or rebuilds records, or "".
std::string structureProblem(const adif::LintResult &r);
NSString *logLine();  // "Log: US-7929.adi": the active document, as the log tools and panels name it
bool hasRecords(const adif::LintResult &r);  // the log has a QSO record

// The lint result (with model) for the active document, re-linted if it changed.
const adif::LintResult &lint(NppHandle h);
// The active document linted now, changed or not (New QSO, Enrich Log).
const adif::LintResult &lintNow(NppHandle h);
// The ADIF version the checks follow (Settings, Check Log): "" the newest, "file" the version
// each log declares, or one version ("3.1.4"). The choices are kept value and shown title,
// newest first; choosing one keeps it and checks the active log again.
std::vector<std::pair<std::string, std::string>> adifVersionChoices();
std::string adifVersionChoice();
void chooseAdifVersion(const std::string &choice);
// Treat the active buffer as ADIF (any extension) and re-check it now.
void validate(NppHandle h);
void treatAsAdif();  // the same, without checking it now
/// The one way to write to a log: sorted, non-overlapping edits worked out from the active document at version `v`, applied as one
/// undo step, then the buffer treated as ADIF and checked again. Nothing is written, and nullptr returned, when the document in `h`
/// is no longer `v` (it changed, or another is active); else the check's result. The caller says a refusal ("Not written: …").
[[nodiscard]] const adif::LintResult *apply(NppHandle h, const Version &v, const std::vector<adif::TextEdit> &edits);
/// What a writer that showed a list of changes says, in its status line and to VoiceOver, when apply refused it because the log
/// changed after the list was made (the list then made again): "Not written: …", in the language in use.
std::string notWrittenListChanged();
/// What a writer whose result arrived later (a reply, a background job) says of the records it couldn't find again in the log as it
/// is then (they changed or went, or another log was active), naming each (`names`: "K7AFS 2026-10-06 10:10"): "Not written: …".
std::string notWrittenNotFound(const std::vector<std::string> &names);
bool readOnly(NppHandle h);
void fixLengths();  // Fix Lengths on the active document (the menu command)
void openUploads();  // Uploads & Confirmations (the menu command)
void openContest();  // the Contest window (New QSO's Contest... button)
void openEditScripts();  // Edit Scripts (Operating Aids' menu)
// Bulk Edit, or Time Shift (shift), on the records selected in the Log Table (fromTable); and Sort and Organize, seeded with a
// sort and a field order (the Log Table's): the log tools' windows, opened from a panel.
void openBulkEdit(bool shift, bool fromTable);
void openOrganize(bool seeded, const std::vector<adif::SortKey> &seedKeys, const std::vector<std::string> &seedFields);
/// Records saved as a CSV file where the user chooses, the outcome given to `said` for the caller's status line: Export CSV's save
/// (logtools::saveCsv), for the Log Table. The shell defines it.
void saveCsv(const std::vector<adif::Record> &recs, const std::vector<std::string> &columns, NSWindow *window,
             void (^said)(NSString *text, int severity));
void showTip(NppHandle h, const std::string &text);  // a call tip at the caret
void showTip(NppHandle h, intptr_t pos, const std::string &text);  // a call tip at pos, as written (not wrapped)
std::string wrap(const std::string &s, size_t width = 96);  // call tips don't wrap: lines of at most width, the rest indented
void goTo(NppHandle h, size_t pos, bool focus);  // caret to pos, scrolled into view; focus: make the editor key

// The plugin config folder (where ADIFLint.ini is); "" when the host has none.
std::string configDir();

/// Whether ADIFLint.ini wasn't there when it was last read (the welcome shows then), until the welcome has shown.
bool firstRun();
void welcomed();
bool fileVersion();  // check each log against the ADIF version it declares (Settings, Check Log)
/// ADIFLint.ini read into the settings registry (adif_settings.h): the shell's, at setInfo, and again at NPPN_READY.
void loadSettings();
/// ADIFLint.ini written from the registry; a declaration's set saves it already, so only a writer that keeps the file as it always
/// did calls it (the editor's options). Written as a new file put in the old one's place (through a link, at the file it names), so
/// a failed write leaves the file as it was: the values stay in force, the first failure of a run of them is logged, and the next
/// save writes them all.
void saveSettings();

void openSettings(long source);  // the Settings window, at a source's section (-1: top; -7: Map Display, the Map's look)
// The Settings window at its Profiles: the profile named opened (none: the list), at its Station Facts.
void openProfiles(const std::string &profile, bool facts);
// Settings → Accounts at an integration's card (the catalog's id), opened; one not set up yet is set up at once.
void openAccount(const std::string &integration);
// What Settings' switches and accounts reach in their owners: an editor option by its index (0 validate while typing, 1 colour,
// 2 autocomplete, 3 count characters, 4 ADX files, 5 check the log when a file opens, 6 the Record Panel shown), turned on or
// off; whether the Record Panel shows; the accounts changed (New QSO's lookup; startWithDefault: the account Look up uses
// moved); a credential saved or removed for a source (an ADIFSource: Enrich Log's account).
void setEditorOption(long option, bool on);
bool recordPanelShown();
void lookupAccountsChanged(bool startWithDefault);
void enrichAccountChanged(long source);
// A TQSL certificate chosen for a station profile (Settings → Station & Profiles): its passphrase asked for on a sheet over parent when its
// key needs one, or when ask (Tools/TqslPassphrase.h); done gets YES when it is ready to sign with, NO when the sheet was cancelled.
void ensureTqslPassphrase(NSWindow *parent, const adif::TqslCertificate &c, bool ask, void (^done)(bool ready));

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
