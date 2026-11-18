// ADIFLint.mm's state and file-scope helpers, shared with the files split from it (windowing spike, H3 and H5).
// A known, temporary break of the layer rule (WINDOWING_ARCHITECTURE.md, 10.3): content reaches into the shell's
// state here. Each item names the file that defines it and the files that use it; steps H2 and H8 remove them.
#pragma once

#import <Cocoa/Cocoa.h>

#import "Tools/EnrichPanel.h"
#import "Services/Lookup.h"
#import "Panels/Qso/QsoPanel.h"
#import "Panels/Qso/QsoFieldsWindow.h"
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
#include <vector>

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
void setCheck(int item, bool on);  // the menu item's tick (Editor/RecordPanelGlue.mm)

// Indicators, offset from the allocated base.
enum { kIndError, kIndWarning, kIndNote, kIndName, kIndPunct, kIndMarker, kIndComment, kIndCount };
static const int kFallbackIndicatorBase = 20;  // 20-26: outside the host's allocator range and its own ids

enum class ListKind { None, Names, Values };  // Editor/Autocomplete.mm

// The plugin's state (ADIFLint.mm): used by every file split from it.
struct PluginState {
    std::set<intptr_t> openedBuffers;  // the buffers activated so far: a buffer's first activation is its opening
    std::string qsoTargetLine;  // what New QSO says it is logging to, for the layout's status bar
    adif::FieldList qsoSpotFields;          // New QSO's fields at its last check, for its spot boxes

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
    ADIFQsoPanel *qso = nil;
    ADIFQsoFieldsWindow *qsoFieldsPanel = nil;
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
void refreshMapDetail();  // Settings/SettingsWindow.mm

// ── Editor/Lint.mm ──

bool isAdxBuffer(intptr_t buffer);   // Editor/RecordPanelGlue.mm, ADIFLint.mm
bool isAdifBuffer(intptr_t buffer);  // Editor/Autocomplete.mm, Editor/RecordPanelGlue.mm, ADIFLint.mm
std::string severityLabel(adif::Severity s);  // Editor/LintCommands.mm, Editor/RecordPanelGlue.mm
bool refuseAdx(NppHandle h);  // Editor/LintCommands.mm
// Editor/*, ADIFLint.mm (adifhost::apply and applyEdits):
void applyEdits(NppHandle h, const std::vector<adif::TextEdit> &edits, bool byUser = false);
void noteEdit(const SCNotification *n);  // ADIFLint.mm
const adif::LintResult &lintNow(NppHandle h);  // Editor/*, ADIFLint.mm (adifhost::lintNow)
const adif::LintResult &freshLint(NppHandle h);  // Editor/RecordPanelGlue.mm, ADIFLint.mm (and adifhost::lint)
// Editor/LintCommands.mm, Editor/RecordPanelGlue.mm, ADIFLint.mm (and adifhost::validate, apply, recheck):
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

// ── Editor/LintCommands.mm: the menu's commands (ADIFLint.mm; cmdFixLengths also adifhost::fixLengths) ──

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

bool qsoVisible();  // Panels/Qso/QsoLookup.mm, ADIFLint.mm (and adifhost::newQsoShown)
// The last check of New QSO's values, for Operating Aids: whether it is a duplicate, what is missing.
// Panels/Aids/AidsPanel.mm.
struct QsoState {
    bool duplicate = false;
    std::vector<std::string> missing;
};
extern QsoState gQsoState;
void scheduleQsoCheck();  // Panels/Qso/QsoLookup.mm, ADIFLint.mm
// keepStation false: the station changed, so station fields come from it, not the window.
void loadQsoRows(NppHandle h, const adif::LintResult &r, bool keepValues, bool keepStation = true);
void followRadio();  // ADIFLint.mm
void useSpot(const std::vector<std::pair<std::string, std::string>> &fields);  // ADIFLint.mm
void refreshQsoTarget();  // ADIFLint.mm
void cmdNewQso();  // ADIFLint.mm (and adifhost::openNewQso)
void toggleNewQso();    // ADIFLint.mm (adifhost::toggleNewQso)
void stationChanged();  // ADIFLint.mm (adifhost::stationChanged)

// ── Panels/Qso/QsoLookup.mm ──

std::string qsoValue(const char *name);  // Panels/Aids/*
void updateQsoDetails();  // PanelTable.mm, Panels/Qso/NewQso.mm
void runLookup();  // Panels/Qso/NewQso.mm
void refreshLookupAccounts(bool startWithDefault);  // Panels/Qso/NewQso.mm, Settings/SettingsWindow.mm

// ── Panels/Aids ──

std::optional<adif::styles::OperatingStyle> aidsStyle();  // Aids.mm; Panels/Qso/NewQso.mm, Panels/Aids/AidsPanel.mm
void updateAids(bool pause, bool logged);  // AidsPanel.mm; Panels/Qso/*

// ── Tools/EnrichLog.mm ──

bool enrichVisible();  // ADIFLint.mm
void enrichUpdateAccount();  // Settings/SettingsWindow.mm
void cmdEnrich();  // ADIFLint.mm

// ── Settings/SettingsWindow.mm ──

NSWindow *settingsWindow();  // ADIFLint.mm (adifhost::openAccount, openProfiles)
void openSettings(NSInteger source);  // ADIFLint.mm (and adifhost::openSettings)
void refreshSettingsOptions();  // ADIFLint.mm

}  // namespace pluginstate
