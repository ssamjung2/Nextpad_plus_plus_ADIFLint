// ADIFLint.mm's state and file-scope helpers, shared with the files split from it (windowing spike, H3 and H5).
// A known, temporary break of the layer rule (WINDOWING_ARCHITECTURE.md, 10.3): content reaches into the shell's
// state here. Each item names the file that defines it and the files that use it; steps H2 and H8 remove them.
#pragma once

#import <Cocoa/Cocoa.h>

#import "Tools/EnrichPanel.h"
#import "Services/Lookup.h"
#import "Panels/Qso/NewQsoPanel.h"
#import "Tools/QsoFieldsPanel.h"
#import "Editor/RecordPanel.h"
#import "Settings/SettingsPanel.h"
#include "NppPluginInterfaceMac.h"
#include "adif_edit.h"
#include "adif_enrich.h"
#include "adif_lint.h"
#include "adif_profiles.h"
#include "adif_styles.h"

#include <cstdint>
#include <map>
#include <optional>
#include <set>
#include <string>
#include <string_view>
#include <vector>

extern NppData nppData;  // ADIFLint.mm; used by Foundation/PluginHost.mm

namespace pluginstate {

// ── ADIFLint.mm (the shell) ──

// The menu's commands by place: kCmdRecordPanel for Editor/RecordPanelGlue.mm, kCmdCount for funcItem.
enum {
    kCmdNewQso,
    kCmdSpots,
    kCmdStartActivation,
    kCmdStartLogging,
    kSepValidate,
    kCmdCheckLog,
    kCmdNextProblem,
    kCmdPreviousProblem,
    kCmdFixLengths,
    kCmdBulkEdit,
    kCmdTimeShift,
    kSepManage,
    kCmdOrganize,
    kCmdDupes,
    kCmdMerge,
    kCmdImport,
    kCmdExport,
    kCmdReformatRecords,
    kCmdReformatFields,
    kSepExplore,
    kCmdLogTable,
    kCmdSummary,
    kCmdWorkedBefore,
    kCmdMap,
    kCmdTracker,
    kSepIntegrations,
    kCmdUpload,
    kCmdEnrich,
    kCmdMonitor,
    kSepPreferences,
    kCmdRecordPanel,
    kCmdAutoValidate,
    kCmdOffline,
    kCmdNight,
    kSepHelp,
    kCmdSettings,
    kCmdAbout,
    kCmdLiveMap,  // added after the others, so the commands before keep their places
    kCmdStartContest,
    kCmdAwards,
    kCmdOpenLog,
    kCmdSaveLogAs,
    kCmdCount
};
extern FuncItem funcItem[kCmdCount];  // Foundation/PluginHost.mm (setCheck)

// Indicators, offset from the allocated base.
enum { kIndError, kIndWarning, kIndNote, kIndName, kIndPunct, kIndMarker, kIndComment, kIndCount };
static const int kFallbackIndicatorBase = 20;  // 20-26: outside the host's allocator range and its own ids

enum class ListKind { None, Names, Values };  // Editor/Autocomplete.mm

// The plugin's state (ADIFLint.mm): used by every file split from it.
struct PluginState {
    bool ready = false;
    // Settings (ADIFLint.ini)
    bool autoValidate = true;
    bool colour = true;
    bool autocomplete = true;
    bool countCharacters = false;
    bool checkAdx = true;  // ADX (XML) files are checked against the ADX schemas (Settings, Editor)
    bool checkLogOnOpen = false;  // an ADI file's Check Log opens when the file does (Settings, Editor)
    std::set<intptr_t> openedBuffers;  // the buffers activated so far: a buffer's first activation is its opening
    bool fileVersion = false;  // check each log against the ADIF version it declares (Settings, Check Log)
    bool panelWanted = false;
    std::string qsoTargetLine;  // what New QSO says it is logging to, for the layout's status bar
    bool firstRun = false;  // no ADIFLint.ini yet: show the welcome
    std::string pendingOpen;  // a file asked to open; New QSO opens on it when it becomes active
    std::vector<std::string> qsoFieldList;  // New QSO fields; empty: the log's own fields
    bool qsoCarryHidden = true;             // copy station fields that are not listed
    adif::FieldList qsoSpotFields;          // New QSO's fields at its last check, for its spot boxes
    std::map<std::string, std::string> extra;  // other key=value settings (PluginHost setting())

    // Places you edited by hand: once the log reads cleanly again, an uploaded
    // record's QRZ.com/Club Log status Y there becomes M (ADIF: modified since upload).
    struct {
        intptr_t buffer = 0;
        std::vector<intptr_t> pos;
    } touched;
    bool ownEdit = false;  // the plugin is changing the document itself

    int indicatorBase = kFallbackIndicatorBase;
    std::set<intptr_t> manualBuffers;  // buffers validated on request (any extension)

    // The last lint of the active buffer, with its model. Offsets are valid while
    // the buffer, edit count and length are unchanged.
    adif::LintResult last;
    intptr_t lastBuffer = 0;
    uint64_t lastEdit = ~0ull;
    intptr_t lastLength = -1;
    uint64_t editCount = 0;  // SCN_MODIFIED insert/delete seen
    // The Record Panel's line about the whole log, for (buffer, edit).
    intptr_t healthBuffer = 0, healthLength = -1;
    uint64_t healthEdit = ~0ull;
    std::string health;
    int healthSeverity = -1;

    bool tipFromDwell = false;
    int64_t scheduleToken = 0, paintToken = 0, panelToken = 0;

    // Autocomplete list session.
    struct {
        ListKind kind = ListKind::None;
        intptr_t start = 0;       // where the typed word starts
        std::string list;         // as passed to SCI_AUTOCSHOW
        char separator = ' ';
        bool cancelPending = false;
    } list;

    // A field inserted from autocomplete: its length is set once the caret leaves its data.
    struct {
        bool active = false;
        intptr_t buffer = 0;
        intptr_t tagB = 0, lenB = 0, lenE = 0, valueB = 0;
    } pending;

    // Record panel
    ADIFRecordPanel *panel = nil;
    uint64_t panelHandle = 0;
    NSPanel *panelWindow = nil;  // fallback when the host cannot dock
    intptr_t panelGroupStart = -1;
    std::vector<std::string> panelNames;  // field names shown, to check edits still match

    // Enrich Log
    struct {
        ADIFEnrichPanel *panel = nil;
        bool running = false, cancelled = false;
        intptr_t buffer = 0;
        ADIFSource source = ADIFSourceQRZ;
        std::vector<std::string> fields;
        bool selectionOnly = false, skipAway = true;
        size_t selB = 0, selE = 0;
        std::vector<std::string> calls;  // unique calls to look up: those with a record that lacks a chosen field
        size_t next = 0, notFound = 0, failed = 0;
        size_t inFlight = 0, done = 0, parallel = 4, recordsComplete = 0;
        double started = 0;  // seconds, for the time left
        unsigned run = 0;    // which Find Data an answer belongs to
        std::string firstError;
        std::map<std::string, adif::FieldMap> found;
        std::vector<adif::EnrichChange> changes;
        ADIFCallbookClient *client = nil;
    } enrich;

    ADIFSettingsPanel *settings = nil;

    // New QSO window
    ADIFNewQsoPanel *qso = nil;
    ADIFQsoFieldsPanel *qsoFieldsPanel = nil;
    std::vector<adif::QsoField> qsoFields;  // the rows, with which ones carry over
    std::string qsoMode;                    // MODE at the last check, to follow mode changes
    int64_t qsoToken = 0;

    // New QSO's call lookup (country data, QRZ.com, HamQTH)
    struct {
        std::string call;                           // the call last looked up
        std::map<std::string, std::string> filled;  // fields the lookup filled, with what it put there
        adif::FieldMap callbook;                    // the callbook's data for `call`
        std::string service;                        // the callbook that answered ("QRZ.com"), "" none
        bool away = false;                          // a portable or park station: the callbook's place is its home
        std::string message;                        // the callbook's notice or error, for under the facts
        std::string worked;                         // your QSOs with the call: this log's and the logs folder's (the check's)
        ADIFCallbookClient *client = nil;
        NSInteger clientSource = -1;
        int64_t token = 0;
    } lookup;
};
extern PluginState g;

// Settings' editor switches: Settings/SettingsWindow.mm (ensureSettings).
void setAutoValidate(bool on);
void setColour(bool on);
void setAutocomplete(bool on);
void setCountCharacters(bool on);
void setCheckAdx(bool on);
void setCheckLogOnOpen(bool on);
void refreshLookupAccounts(bool startWithDefault);  // Panels/Qso/NewQso.mm, Settings/SettingsWindow.mm
void refreshMapDetail();                            // Settings/SettingsWindow.mm

// ── Foundation/PluginHost.mm: the host and Scintilla helpers ──
// Content's use of these is downward (Foundation); they are kept here beside PluginHost.h's own until H8.

intptr_t app(uint32_t msg, uintptr_t wp = 0, intptr_t lp = 0);  // Editor/Lint.mm, Editor/RecordPanelGlue.mm, ADIFLint.mm
// Editor/*, Panels/Qso/*, Panels/Aids/AidsPanel.mm, Tools/EnrichLog.mm, ADIFLint.mm:
NppHandle currentScintilla();
intptr_t sci(NppHandle h, uint32_t msg, uintptr_t wp = 0, intptr_t lp = 0);
intptr_t currentBuffer();  // also Panels/Aids/Aids.mm
std::string currentPath();  // Panels/Qso/NewQso.mm, ADIFLint.mm
bool isAdiPath(const std::string &path);  // ADIFLint.mm
std::string_view docText(NppHandle h);  // Editor/*, Panels/Qso/*, Panels/Aids/*, Tools/EnrichLog.mm
bool isAdxBuffer(intptr_t buffer);   // Editor/Lint.mm, Editor/RecordPanelGlue.mm
bool isAdifBuffer(intptr_t buffer);  // Editor/Lint.mm, Editor/Autocomplete.mm, Editor/RecordPanelGlue.mm, ADIFLint.mm
// Editor/Lint.mm, Editor/Autocomplete.mm, Editor/RecordPanelGlue.mm, Panels/Qso/NewQso.mm, Tools/EnrichLog.mm:
bool docUtf8(NppHandle h);
adif::LengthUnit lengthUnit();
std::string eolString(NppHandle h);  // Editor/LintCommands.mm, Panels/Qso/NewQso.mm
void loadSettings();  // ADIFLint.mm
void saveSettings();  // Editor/RecordPanelGlue.mm, Panels/Qso/NewQso.mm, ADIFLint.mm
std::string upperAscii(std::string s);    // Settings/SettingsWindow.mm
std::string trimmed(std::string_view s);  // Settings/SettingsWindow.mm
void setCheck(int item, bool on);  // Editor/RecordPanelGlue.mm, ADIFLint.mm
// Editor/Lint.mm, Editor/LintCommands.mm, Editor/Autocomplete.mm (showTip also Panels/Qso/NewQso.mm, severityLabel also
// Editor/RecordPanelGlue.mm):
std::string wrap(const std::string &s, size_t width = 96);
void showTip(NppHandle h, intptr_t pos, const std::string &text);
std::string severityLabel(adif::Severity s);
bool refuseAdx(NppHandle h);  // Editor/LintCommands.mm
// Editor/*, Panels/Qso/NewQso.mm, Tools/EnrichLog.mm:
void applyEdits(NppHandle h, const std::vector<adif::TextEdit> &edits, bool byUser = false);
void noteEdit(const SCNotification *n);  // ADIFLint.mm

// ── Editor/Lint.mm ──

const adif::LintResult &lintNow(NppHandle h);  // Editor/*, Panels/Qso/NewQso.mm, Tools/EnrichLog.mm
// Editor/RecordPanelGlue.mm, Foundation/PluginHost.mm, Panels/Qso/*, Panels/Aids/*, ADIFLint.mm:
const adif::LintResult &freshLint(NppHandle h);
// Editor/LintCommands.mm, Editor/RecordPanelGlue.mm, Foundation/PluginHost.mm, Panels/Qso/NewQso.mm, Tools/EnrichLog.mm,
// ADIFLint.mm:
const adif::LintResult &validateNow(NppHandle h, bool showDiagnostics = true);
// ADIFLint.mm:
void styleIndicators(NppHandle h);
void clearColours(NppHandle h);
void paintColours(NppHandle h);
void schedulePaint();
void runScheduled();
void schedule(double seconds);
void onDwellStart(intptr_t pos);
void onDwellEnd();

// ── Editor/LintCommands.mm: the menu's commands (ADIFLint.mm; cmdFixLengths also Foundation/PluginHost.mm) ──

void cmdFixLengths();
void cmdNextProblem();
void cmdPreviousProblem();
void cmdReformatRecords();
void cmdReformatFields();

// ── Editor/Autocomplete.mm: the editor's notifications (ADIFLint.mm) ──

void endList();
void onCharAdded(int ch);
void onListSelection(const char *text, intptr_t position);
void onListCancelled();
void checkPendingLeft();

// ── Editor/RecordPanelGlue.mm ──

bool panelVisible();  // Settings/SettingsWindow.mm
void schedulePanelRefresh();  // ADIFLint.mm
void showPanel(bool show);    // ADIFLint.mm
void cmdRecordPanel();        // Settings/SettingsWindow.mm, ADIFLint.mm

// ── Panels/Qso/NewQso.mm ──

std::string utcNow(const char *format);  // Editor/RecordPanelGlue.mm, Foundation/PluginHost.mm
std::string documentName();  // Foundation/PluginHost.mm, Tools/EnrichLog.mm, ADIFLint.mm
bool qsoVisible();  // Foundation/PluginHost.mm, Panels/Qso/QsoLookup.mm, ADIFLint.mm
// The last check of New QSO's values, for Operating Aids: whether it is a duplicate, what is missing.
// Panels/Aids/AidsPanel.mm.
struct QsoState {
    bool duplicate = false;
    std::vector<std::string> missing;
};
extern QsoState gQsoState;
void scheduleQsoCheck();  // Foundation/PluginHost.mm, Panels/Qso/QsoLookup.mm, ADIFLint.mm
// keepStation false: the station changed, so station fields come from it, not the window.
void loadQsoRows(NppHandle h, const adif::LintResult &r, bool keepValues, bool keepStation = true);  // Foundation/PluginHost.mm
void followRadio();  // ADIFLint.mm
void useSpot(const std::vector<std::pair<std::string, std::string>> &fields);  // ADIFLint.mm
void refreshQsoTarget();  // Foundation/PluginHost.mm, ADIFLint.mm
void cmdNewQso();  // Foundation/PluginHost.mm, ADIFLint.mm

// ── Panels/Qso/QsoLookup.mm ──

std::string qsoValue(const char *name);  // Panels/Aids/*
void updateQsoDetails();  // Foundation/PluginHost.mm, Panels/Qso/NewQso.mm
void runLookup();  // Panels/Qso/NewQso.mm, ADIFLint.mm

// ── Panels/Aids ──

std::optional<adif::styles::OperatingStyle> aidsStyle();  // Aids.mm; Panels/Qso/NewQso.mm, Panels/Aids/AidsPanel.mm
void updateAids(bool pause, bool logged);  // AidsPanel.mm; Panels/Qso/*

// ── Tools/EnrichLog.mm ──

bool enrichVisible();  // ADIFLint.mm
void enrichUpdateAccount();  // Settings/SettingsWindow.mm
void cmdEnrich();  // ADIFLint.mm

// ── Settings/SettingsWindow.mm ──

NSWindow *settingsWindow();  // Foundation/PluginHost.mm
void openSettings(NSInteger source);  // Foundation/PluginHost.mm, Panels/Qso/NewQso.mm, Tools/EnrichLog.mm, ADIFLint.mm
void refreshSettingsOptions();  // ADIFLint.mm

}  // namespace pluginstate
