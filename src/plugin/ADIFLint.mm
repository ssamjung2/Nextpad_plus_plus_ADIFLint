// ADIF Lint — a Nextpad++ (macOS) plugin for ADIF 3.1.7 .adi log files:
// validation as you type, length repair, syntax colouring, reformatting,
// autocomplete, a record panel, a New QSO window (lookup, spots),
// Enrich (callbooks, country data), Import (LoTW, QRZ.com Logbook, eQSL), log tools (table, summary,
// POTA/WWFF/SOTA tracker and export, worked before, bulk edit, time shift,
// sort, duplicates, merge, CSV, Cabrillo) and uploads.
//
// All ADIF logic lives in src/core (pure C++, tested on its own). This file is
// the editor glue; RecordPanel.mm, NewQsoPanel.mm, EnrichPanel.mm and
// SettingsPanel.mm are the AppKit views, Lookup.mm does the network and
// Keychain work, and LogTools.mm runs the log tools through PluginHost.h.
//
// Host facts this relies on (Nextpad++ 1.1.2, NppPluginInterfaceMac.h, the
// plugin porting playbook in nextpad-plus-plus/nppPluginList, and host source):
//   - Plugins cannot supply a lexer, so colours are INDIC_TEXTFORE indicators,
//     painted for the visible lines only.
//   - NPPM_SETSTATUSBAR is a no-op on macOS, so summaries go in a call tip.
//   - Plugin default shortcuts are ignored, so none are declared.
//   - NPPN_FILEOPENED never fires; NPPN_BUFFERACTIVATED covers newly opened files.
//   - SCN_DWELLSTART/END are forwarded only once a plugin sets SCI_SETMOUSEDWELLTIME.
//   - NPPM_ALLOCATEINDICATOR hands out ids from 9; the host itself uses 8, 17-19, 28 and 31.
//   - Plugins see SCN_CHARADDED before the host, and the host's word completion
//     then cancels any list on a non-word character and may replace it on a
//     word character, so this plugin opens and re-opens its lists from
//     dispatch_async, after the host has handled the keystroke.
//   - In SCN_AUTOCSELECTION, SCI_AUTOCCANCEL stops Scintilla inserting the
//     choice (Scintilla 5.6 ScintillaBase::AutoCompleteCompleted); a new list or
//     edit must wait until the handler returns.
//   - NPPM_DMM_REGISTERPANEL docks an NSView (host 1.0.3 and later).
#include "NppPluginInterfaceMac.h"
#include "Scintilla.h"

#import <Cocoa/Cocoa.h>

#import "CheckLog.h"
#import "Night.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "LogSpot.h"
#import "Spots.h"
#import "L10n.h"
#import "Families.h"
#import "MapDetail.h"
#import "Network.h"
#import "Country.h"
#import "EnrichPanel.h"
#import "Integrations.h"
#import "LogTools.h"
#import "Monitor.h"
#import "Shortcuts.h"
#import "LocalDB.h"
#import "Sync.h"
#import "SpecUpdate.h"
#import "Radio.h"
#import "Awards.h"
#import "Contest.h"
#import "Labels.h"
#import "LotwUsers.h"
#import "IotaGroups.h"
#import "PotaParks.h"
#import "Map.h"
#import "Panels.h"
#import "Lookup.h"
#import "NewQsoPanel.h"
#import "PluginHost.h"
#import "QsoFieldsPanel.h"
#import "RecordPanel.h"
#import "SettingsPanel.h"
#import "Station.h"
#import "Scripts.h"
#import "ToolWindow.h"
#import "Imports.h"
#import "Uploads.h"
#import "Workspace.h"
#include "adif_adx.h"
#include "adif_facts.h"
#include "adif_needs.h"
#include "adif_aids.h"
#include "adif_scripts.h"
#include "adif_world.h"
#include "adif_edit.h"
#include "adif_enrich.h"
#include "adif_lint.h"
#include "adif_spec.h"
#include "adif_tools.h"
#include "adif_upload.h"
#include "adif_geo.h"
#include "adif_programs.h"
#include "adif_layout.h"

#include <algorithm>
#include <tuple>
#include <cctype>
#include <cstring>
#include <ctime>
#include <fstream>
#include <functional>
#include <initializer_list>
#include <map>
#include <optional>
#include <set>
#include <sstream>
#include <string>
#include <vector>


#ifndef ADIFLINT_VERSION
#define ADIFLINT_VERSION "1.10.0"
#endif

static const char kPluginName[] = "ADIF Lint";
static const char kProjectUrl[] = "https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint";

NppData nppData;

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
static FuncItem funcItem[kCmdCount];
static std::string gMenuNames[kCmdCount];    // as the host shows them
static const char *gMenuEnglish[kCmdCount];  // the same in English, the tables' keys

// A menu name in the language in use, cut on a character boundary to fit the host's buffer.
// AppKit shows a no-break space (U+00A0, before French colons) in a menu title as a plain
// space, so the name is kept the same way: our items are found in the menu by their names.
static std::string menuNameText(std::string name) {
    for (size_t at; (at = name.find("\xC2\xA0")) != std::string::npos;) name.replace(at, 2, " ");
    if (name.size() > NPP_MENU_ITEM_SIZE - 1) {
        size_t n = NPP_MENU_ITEM_SIZE - 1;
        while (n > 0 && ((unsigned char)name[n] & 0xC0) == 0x80) --n;  // not inside a UTF-8 character
        name.resize(n);
    }
    return name;
}
static std::string menuName(const char *english) { return menuNameText(adif::i18n::tr(english)); }


// Indicators, offset from the allocated base.
enum { kIndError, kIndWarning, kIndNote, kIndName, kIndPunct, kIndMarker, kIndComment, kIndCount };
static const int kFallbackIndicatorBase = 20;  // 20-26: outside the host's allocator range and its own ids
static const int kDwellMs = 500;
static const intptr_t kAutoValidateMaxBytes = 64 << 20;  // larger files: Validate Now only

enum class ListKind { None, Names, Values };

static struct {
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
} g;

// ── Host and Scintilla helpers ──────────────────────────────────────────────

static intptr_t app(uint32_t msg, uintptr_t wp = 0, intptr_t lp = 0) {
    return nppData._sendMessage(nppData._nppHandle, msg, wp, lp);
}

static NppHandle currentScintilla() {
    int which = -1;
    app(NPPM_GETCURRENTSCINTILLA, 0, (intptr_t)&which);
    return which == 1 ? nppData._scintillaSecondHandle : nppData._scintillaMainHandle;
}

static intptr_t sci(NppHandle h, uint32_t msg, uintptr_t wp = 0, intptr_t lp = 0) {
    return nppData._sendMessage(h, msg, wp, lp);
}

static intptr_t currentBuffer() { return app(NPPM_GETCURRENTBUFFERID); }

static std::string currentPath() {
    char buf[2048] = {0};  // the host writes up to 1024 bytes
    app(NPPM_GETFULLCURRENTPATH, sizeof buf, (intptr_t)buf);
    return buf;
}

// ADIF §IV.A: ADI files use .adi; applications should also accept .adif.
static bool isAdiPath(const std::string &path) {
    size_t dot = path.find_last_of('.');
    if (dot == std::string::npos || path.find('/', dot) != std::string::npos) return false;
    std::string ext = path.substr(dot + 1);
    return adif::equalsNoCase(ext, "adi") || adif::equalsNoCase(ext, "adif");
}

static std::string_view docText(NppHandle h) {
    intptr_t len = sci(h, SCI_GETLENGTH);
    const char *p = (const char *)sci(h, SCI_GETCHARACTERPOINTER);
    if (!p || len <= 0) return {};
    return std::string_view(p, (size_t)len);
}

// ADIF §IV.B: ADX files use .adx. One checked on request is ADX when it reads as XML.
// ADIF Lint checks ADX files (adif_adx.h); its tools that read and change records
// work on ADI files, so an ADX buffer is never an ADIF buffer to them.
static bool isAdxBuffer(intptr_t buffer) {
    std::string path = currentPath();
    size_t dot = path.find_last_of('.');
    if (dot != std::string::npos && path.find('/', dot) == std::string::npos && adif::equalsNoCase(path.substr(dot + 1), "adx")) return true;
    return g.manualBuffers.count(buffer) && adif::isAdx(docText(currentScintilla()));
}

static bool isAdifBuffer(intptr_t buffer) { return (g.manualBuffers.count(buffer) || isAdiPath(currentPath())) && !isAdxBuffer(buffer); }

static bool docUtf8(NppHandle h) { return sci(h, SCI_GETCODEPAGE) == SC_CP_UTF8; }

static adif::LengthUnit lengthUnit() {
    return g.countCharacters ? adif::LengthUnit::Characters : adif::LengthUnit::Bytes;
}

static std::string eolString(NppHandle h) {
    switch (sci(h, SCI_GETEOLMODE)) {
        case SC_EOL_CRLF: return "\r\n";
        case SC_EOL_CR: return "\r";
        default: return "\n";
    }
}

static std::string configPath() {
    char buf[2048] = {0};
    app(NPPM_GETPLUGINSCONFIGDIR, sizeof buf, (intptr_t)buf);
    if (!buf[0]) return {};
    return std::string(buf) + "/ADIFLint.ini";
}

// The ADIF version the checks follow and new logs declare (Settings, Check Log): the newest,
// unless one is chosen; "file", each log's own ADIF_VER (new logs then declare the newest).
static void applySpecVersion() {
    auto it = g.extra.find("adifVersion");
    std::string v = it == g.extra.end() ? std::string() : it->second;
    g.fileVersion = v == "file";
    adif::useSpecVersion(v.empty() || g.fileVersion ? SIZE_MAX : adif::findSpecVersion(v));
}

static void loadSettings() {
    std::string path = configPath();
    if (path.empty()) return;
    std::ifstream in(path);
    g.firstRun = !in;  // no settings file yet
    std::string line;
    auto flag = [&](const char *key, bool &v) {
        size_t n = std::strlen(key);
        if (line.compare(0, n, key) == 0 && line.size() > n && line[n] == '=') v = line.substr(n + 1) == "1";
    };
    while (std::getline(in, line)) {
        if (!line.empty() && line.back() == '\r') line.pop_back();
        size_t eq = line.find('=');
        if (eq != std::string::npos && eq > 0) {
            std::string key = line.substr(0, eq);
            static const std::set<std::string> kOwn = {"autoValidate", "colour", "autocomplete", "countCharacters",
                                                       "recordPanel", "qsoCarryHidden", "qsoFields", "checkAdx", "checkLogOnOpen"};
            // Radio settings from earlier versions (the radio connection was removed): dropped on the next save.
            static const std::set<std::string> kGone = {"radioKind", "radioHost", "radioPort", "radioFollow"};
            if (!kOwn.count(key) && !kGone.count(key)) g.extra[key] = line.substr(eq + 1);
        }
        flag("autoValidate", g.autoValidate);
        flag("colour", g.colour);
        flag("autocomplete", g.autocomplete);
        flag("countCharacters", g.countCharacters);
        flag("checkAdx", g.checkAdx);
        flag("checkLogOnOpen", g.checkLogOnOpen);
        flag("recordPanel", g.panelWanted);
        flag("qsoCarryHidden", g.qsoCarryHidden);
        if (line.rfind("qsoFields=", 0) == 0) {
            g.qsoFieldList.clear();
            std::string list = line.substr(10), item;
            for (size_t i = 0; i <= list.size(); ++i) {
                if (i == list.size() || list[i] == ',') {
                    if (!item.empty()) g.qsoFieldList.push_back(item);
                    item.clear();
                } else if (list[i] != ' ' && list[i] != '\r') {
                    item.push_back(list[i]);
                }
            }
        }
    }
    applySpecVersion();
}

static void saveSettings() {
    std::string path = configPath();
    if (path.empty()) return;
    std::ofstream out(path, std::ios::trunc);
    out << "autoValidate=" << g.autoValidate << "\n"
        << "colour=" << g.colour << "\n"
        << "autocomplete=" << g.autocomplete << "\n"
        << "countCharacters=" << g.countCharacters << "\n"
        << "checkAdx=" << g.checkAdx << "\n"
        << "checkLogOnOpen=" << g.checkLogOnOpen << "\n"
        << "recordPanel=" << g.panelWanted << "\n"
        << "qsoCarryHidden=" << g.qsoCarryHidden << "\n"
        << "qsoFields=";
    for (size_t i = 0; i < g.qsoFieldList.size(); ++i) out << (i ? "," : "") << g.qsoFieldList[i];
    out << "\n";
    for (const auto &kv : g.extra)
        if (kv.second.find('\n') == std::string::npos) out << kv.first << "=" << kv.second << "\n";
}

static std::string upperAscii(std::string s) {
    for (char &c : s) c = (char)std::toupper((unsigned char)c);
    return s;
}

static std::string trimmed(std::string_view s) {
    size_t b = s.find_first_not_of(" \t\r\n"), e = s.find_last_not_of(" \t\r\n");
    return b == std::string_view::npos ? std::string() : std::string(s.substr(b, e - b + 1));
}

static void setCheck(int item, bool on) { app(NPPM_SETMENUITEMCHECK, (uintptr_t)funcItem[item]._cmdID, on); }

// Call tips do not wrap, so wrap long messages for readability.
static std::string wrap(const std::string &s, size_t width = 96) {
    std::string out;
    size_t col = 0, i = 0;
    while (i < s.size()) {
        size_t sp = s.find(' ', i);
        std::string word = s.substr(i, sp == std::string::npos ? std::string::npos : sp - i);
        if (col && col + 1 + word.size() > width) {
            out += "\n    ";
            col = 4;
        } else if (col) {
            out += ' ';
            ++col;
        }
        out += word;
        col += word.size();
        if (sp == std::string::npos) break;
        i = sp + 1;
    }
    return out;
}

static void showTip(NppHandle h, intptr_t pos, const std::string &text) {
    sci(h, SCI_CALLTIPSHOW, (uintptr_t)pos, (intptr_t)text.c_str());
}

static std::string severityLabel(adif::Severity s) {
    switch (s) {
        case adif::Severity::Error: return tr("Error: ");
        case adif::Severity::Warning: return tr("Warning: ");
        case adif::Severity::Info: return tr("Note: ");
    }
    return "";
}

// ADX files are checked, not changed: the tools that change a log work on ADI records.
static bool refuseAdx(NppHandle h) {
    if (!isAdxBuffer(currentBuffer())) return false;
    showTip(h, sci(h, SCI_GETCURRENTPOS),
            wrap(tr("ADIF Lint: this is an ADX file. ADIF Lint checks it, but the tools that change a log work on ADI (.adi) files.")));
    return true;
}

// Apply edits (sorted by position, non-overlapping) as one undo step.
// `byUser`: an edit you made through the plugin (Record Panel, autocomplete), which
// counts as hand editing for the upload status; other plugin edits mark it themselves.
static void applyEdits(NppHandle h, const std::vector<adif::TextEdit> &edits, bool byUser = false) {
    if (refuseAdx(h)) return;  // the edits come from ADI records
    g.ownEdit = !byUser;
    sci(h, SCI_BEGINUNDOACTION);
    for (auto it = edits.rbegin(); it != edits.rend(); ++it) {  // from the end: earlier offsets stay valid
        sci(h, SCI_SETTARGETRANGE, (uintptr_t)it->start, (intptr_t)it->end);
        sci(h, SCI_REPLACETARGET, (uintptr_t)it->text.size(), (intptr_t)it->text.data());
    }
    sci(h, SCI_ENDUNDOACTION);
    g.ownEdit = false;
}

// Keep the hand-edit places in step with every change; note the ones you made.
static void noteEdit(const SCNotification *n) {
    intptr_t p = n->position, len = n->length;
    bool insert = (n->modificationType & SC_MOD_INSERTTEXT) != 0;
    for (intptr_t &q : g.touched.pos) {
        if (insert) {
            if (q >= p) q += len;
        } else if (q >= p + len) {
            q -= len;
        } else if (q > p) {
            q = p;
        }
    }
    int mod = n->modificationType;
    if (g.ownEdit || !(mod & SC_PERFORMED_USER) || (mod & (SC_PERFORMED_UNDO | SC_PERFORMED_REDO))) return;
    intptr_t b = currentBuffer();
    if (g.touched.buffer != b) {
        g.touched.pos.clear();
        g.touched.buffer = b;
    }
    if (g.touched.pos.size() < 256) g.touched.pos.push_back(p);
}

static const adif::LintResult &freshLint(NppHandle h);
static const adif::LintResult &validateNow(NppHandle h, bool showDiagnostics);
static std::string utcNow(const char *format);
static std::string documentName();
static void openSettings(NSInteger source);
static NSWindow *settingsWindow();
static void cmdStartLogging();

// ── PluginHost: what the other plugin files use ─────────────────────────────

static void cmdFixLengths();
static void cmdNewQso();
static bool qsoVisible();
// keepStation false: the station changed, so station fields come from it, not the window.
static void loadQsoRows(NppHandle h, const adif::LintResult &r, bool keepValues, bool keepStation = true);
static void refreshQsoTarget();
static void scheduleQsoCheck();
static void updateQsoDetails();

namespace adifhost {
NppHandle scintilla() { return currentScintilla(); }
intptr_t sci(NppHandle h, uint32_t msg, uintptr_t wp, intptr_t lp) { return ::sci(h, msg, wp, lp); }
intptr_t buffer() { return currentBuffer(); }
std::string path() { return currentPath(); }
std::string documentName() { return ::documentName(); }
std::string_view text(NppHandle h) { return docText(h); }
bool utf8(NppHandle h) { return docUtf8(h); }
adif::LengthUnit lengthUnit() { return ::lengthUnit(); }
std::string eol(NppHandle h) { return eolString(h); }
std::string utcNow(const char *format) { return ::utcNow(format); }
// "1 record", "3 records", in the language in use: the tables' key is "{n} record|{n} records".
std::string plural(size_t n, const char *word) {
    return adif::i18n::trp(std::string("{n} ") + word, std::string("{n} ") + word + "s", (long long)n);
}
adif::LintResult lintText(std::string_view text) {
    adif::LintOptions opt;
    opt.lengthUnit = ::lengthUnit();
    opt.buildModel = true;
    opt.fileVersion = g.fileVersion;
    return adif::lint(text, opt);
}
std::string structureProblem(const adif::LintResult &r) {
    if (!adif::canReformat(r))
        return tr("The log has structural problems (wrong lengths or broken tags). Run Fix Lengths, then fix the errors marked in red.");
    for (const adif::ModelGroup &g : r.model.groups)
        if (!g.header && g.markerB == adif::kNoPos) return tr("A record has no <EOR>. Add it, then try again.");
    return "";
}
const adif::LintResult &lint(NppHandle h) { return freshLint(h); }
std::vector<std::pair<std::string, std::string>> adifVersionChoices() {
    size_t n = 0;
    const adif::SpecVersion *versions = adif::specVersions(&n);
    std::vector<std::pair<std::string, std::string>> out;
    out.push_back({"", trf("ADIF {version} (the newest)", {{"version", versions[n - 1].name}})});
    out.push_back({"file", tr("The version each log declares (ADIF_VER)")});
    for (size_t i = n - 1; i-- > 0;)
        out.push_back({versions[i].name, versions[i].date ? trf("ADIF {version} ({date})", {{"version", versions[i].name}, {"date", versions[i].date}})
                                                         : trf("ADIF {version}", {{"version", versions[i].name}})});
    return out;
}
std::string adifVersionChoice() { return setting("adifVersion"); }
void chooseAdifVersion(const std::string &choice) {
    if (choice == setting("adifVersion")) return;
    setSetting("adifVersion", choice);
    applySpecVersion();
    g.lastLength = -1;  // checked against another version: check again
    [g.settings setAdifVersion:ADIFString(choice)];
    if (isAdifBuffer(currentBuffer()) || isAdxBuffer(currentBuffer())) {
        try {
            validateNow(currentScintilla(), true);
        } catch (...) {
        }
    }
}
void specTablesChanged() {
    applySpecVersion();
    g.lastLength = -1;  // checked against the tables as they are now
    [g.settings refreshAdifVersions];
    if (isAdifBuffer(currentBuffer()) || isAdxBuffer(currentBuffer())) {
        try {
            validateNow(currentScintilla(), true);
        } catch (...) {
        }
    }
}
void validate(NppHandle h) {
    g.manualBuffers.insert(currentBuffer());
    validateNow(h, g.autoValidate);
}
void apply(NppHandle h, const std::vector<adif::TextEdit> &edits) {
    applyEdits(h, edits);
    g.manualBuffers.insert(currentBuffer());
    validateNow(h, g.autoValidate);
}
bool readOnly(NppHandle h) { return ::sci(h, SCI_GETREADONLY) != 0; }
void fixLengths() { cmdFixLengths(); }
void showTip(NppHandle h, const std::string &text) { ::showTip(h, ::sci(h, SCI_GETCURRENTPOS), wrap(text)); }
void goTo(NppHandle h, size_t pos, bool focus) {
    intptr_t line = ::sci(h, SCI_LINEFROMPOSITION, pos);
    ::sci(h, SCI_ENSUREVISIBLEENFORCEPOLICY, (uintptr_t)line);
    ::sci(h, SCI_GOTOPOS, pos);
    ::sci(h, SCI_SCROLLCARET);
    if (focus) {
        [NSApp.mainWindow makeKeyAndOrderFront:nil];
        ::sci(h, SCI_GRABFOCUS);
    }
}
std::string configDir() {
    std::string p = configPath();
    return p.empty() ? std::string() : p.substr(0, p.find_last_of('/'));
}
std::string setting(const std::string &key) {
    auto it = g.extra.find(key);
    return it == g.extra.end() ? std::string() : it->second;
}
void setSetting(const std::string &key, const std::string &value) {
    if (setting(key) == value) return;
    g.extra[key] = value;
    saveSettings();
}
void removeSettings(const std::function<bool(std::string_view key)> &matching) {
    size_t before = g.extra.size();
    for (auto it = g.extra.begin(); it != g.extra.end();) it = matching(it->first) ? g.extra.erase(it) : std::next(it);
    if (g.extra.size() != before) saveSettings();
}
void openSettings(long source) { ::openSettings((NSInteger)source); }
void openAccount(const std::string &integration) {
    [settingsWindow() makeKeyAndOrderFront:nil];
    [g.settings showIntegration:ADIFString(integration)];
}
void openProfiles(const std::string &profile, bool facts) {
    [settingsWindow() makeKeyAndOrderFront:nil];
    [g.settings showProfile:ADIFString(profile) facts:facts];
}

bool openFile(const std::string &file, bool newQso) {
    if (newQso) g.pendingOpen = file;
    if (app(NPPM_DOOPEN, 0, (intptr_t)file.c_str())) return true;
    g.pendingOpen.clear();
    return false;
}

std::vector<std::string> openFiles(bool *known) {
    std::vector<std::string> out;
    intptr_t n = app(NPPM_GETNBOPENFILES, 0, 0);
    if (n > 0 && n < 4096) {
        std::vector<std::vector<char>> slots((size_t)n, std::vector<char>(1024, 0));
        std::vector<char *> ptrs;
        for (auto &slot : slots) ptrs.push_back(slot.data());
        intptr_t got = app(NPPM_GETOPENFILENAMES, (uintptr_t)ptrs.data(), n);
        for (intptr_t i = 0; i < got && i < n; ++i) out.emplace_back(ptrs[(size_t)i]);
    }
    // An older Nextpad++ answers 0 even with this document open: then it can't say.
    std::string active = currentPath();
    if (known) *known = n > 0 && (active.empty() || std::find(out.begin(), out.end(), active) != out.end());
    return out;
}

void openNewQso() { cmdNewQso(); }
void openQsoDetails() {
    workspace::openQsoInfo();
    updateQsoDetails();  // worked out only while it is open
}
bool newQsoShown() { return qsoVisible(); }
void toggleNewQso() {
    if (!qsoVisible()) return cmdNewQso();
    [g.qso.window performClose:nil];  // docked: its frame closes
    ADIFPanelShownChanged();
}

void stationChanged() {
    if (!qsoVisible()) return;
    try {
        NppHandle h = currentScintilla();
        loadQsoRows(h, freshLint(h), true, false);
        refreshQsoTarget();
        scheduleQsoCheck();
    } catch (...) {
    }
}
}  // namespace adifhost

// ── Indicators ──────────────────────────────────────────────────────────────

static int ind(int which) { return g.indicatorBase + which; }

static void styleIndicators(NppHandle h) {
    bool dark = app(NPPM_ISDARKMODEENABLED) != 0;
    // Scintilla colours are 0xBBGGRR.
    struct { int style; int light; int dark; } spec[kIndCount] = {
        {INDIC_SQUIGGLEPIXMAP, 0x241BE0, 0x6B6BFF},  // error: red
        {INDIC_SQUIGGLEPIXMAP, 0x008CF0, 0x40B0FF},  // warning: orange
        {INDIC_DOTS, 0xD8711C, 0xFFB46C},            // note: blue
        {INDIC_TEXTFORE, 0xB45F1A, 0xEDAE78},        // field name: blue
        {INDIC_TEXTFORE, 0x8A8A8A, 0x909090},        // < : length : type >: grey
        {INDIC_TEXTFORE, 0xAC4191, 0xF09BDC},        // <EOH> <EOR>: purple
        {INDIC_TEXTFORE, 0x4E8A26, 0x8FD49A},        // text outside fields: green
    };
    for (int i = 0; i < kIndCount; ++i) {
        sci(h, SCI_INDICSETSTYLE, (uintptr_t)ind(i), spec[i].style);
        sci(h, SCI_INDICSETFORE, (uintptr_t)ind(i), dark ? spec[i].dark : spec[i].light);
        sci(h, SCI_INDICSETUNDER, (uintptr_t)ind(i), 0);
    }
}

static void clearIndicatorRange(NppHandle h, int first, int last, intptr_t from, intptr_t to) {
    if (to <= from) return;
    intptr_t old = sci(h, SCI_GETINDICATORCURRENT);
    for (int i = first; i <= last; ++i) {
        sci(h, SCI_SETINDICATORCURRENT, (uintptr_t)ind(i));
        sci(h, SCI_INDICATORCLEARRANGE, (uintptr_t)from, to - from);
    }
    sci(h, SCI_SETINDICATORCURRENT, (uintptr_t)old);
}

static void clearDiagnosticMarks(NppHandle h) { clearIndicatorRange(h, kIndError, kIndNote, 0, sci(h, SCI_GETLENGTH)); }
static void clearColours(NppHandle h) { clearIndicatorRange(h, kIndName, kIndComment, 0, sci(h, SCI_GETLENGTH)); }

static void paintDiagnostics(NppHandle h, const adif::LintResult &r) {
    clearDiagnosticMarks(h);
    intptr_t old = sci(h, SCI_GETINDICATORCURRENT);
    int current = -1;
    for (const adif::Diagnostic &d : r.diagnostics) {
        int i = ind(d.severity == adif::Severity::Error ? kIndError : d.severity == adif::Severity::Warning ? kIndWarning : kIndNote);
        if (i != current) {
            sci(h, SCI_SETINDICATORCURRENT, (uintptr_t)i);
            current = i;
        }
        sci(h, SCI_INDICATORFILLRANGE, (uintptr_t)d.start, (intptr_t)(d.end - d.start));
    }
    sci(h, SCI_SETINDICATORCURRENT, (uintptr_t)old);
}

// ── Lint cache ──────────────────────────────────────────────────────────────

static bool lastIsFresh(NppHandle h) {
    return g.lastBuffer == currentBuffer() && g.lastEdit == g.editCount && g.lastLength == sci(h, SCI_GETLENGTH);
}

static const adif::LintResult &lintNow(NppHandle h) {
    adif::LintOptions opt;
    opt.lengthUnit = lengthUnit();
    opt.utf8 = docUtf8(h);
    opt.buildModel = true;
    opt.today = adifhost::utcNow("%Y%m%d");
    opt.fileVersion = g.fileVersion;
    if (!isAdxBuffer(currentBuffer())) g.last = adif::lint(docText(h), opt);
    else if (g.checkAdx) g.last = adif::lintAdx(docText(h), opt);
    else g.last = adif::LintResult();
    g.lastBuffer = currentBuffer();
    g.lastEdit = g.editCount;
    g.lastLength = sci(h, SCI_GETLENGTH);
    return g.last;
}

static const adif::LintResult &freshLint(NppHandle h) { return lastIsFresh(h) ? g.last : lintNow(h); }

// ── Colouring (visible lines only) ──────────────────────────────────────────

static void paintColours(NppHandle h) {
    if (!g.colour || !lastIsFresh(h)) return;
    const adif::DocModel &m = g.last.model;
    intptr_t len = sci(h, SCI_GETLENGTH);
    intptr_t firstVisible = sci(h, SCI_GETFIRSTVISIBLELINE);
    intptr_t onScreen = sci(h, SCI_LINESONSCREEN);
    intptr_t firstDoc = sci(h, SCI_DOCLINEFROMVISIBLE, (uintptr_t)std::max<intptr_t>(0, firstVisible - onScreen));
    intptr_t lastDoc = sci(h, SCI_DOCLINEFROMVISIBLE, (uintptr_t)(firstVisible + 2 * onScreen + 1));
    intptr_t from = sci(h, SCI_POSITIONFROMLINE, (uintptr_t)firstDoc);
    intptr_t to = sci(h, SCI_GETLINEENDPOSITION, (uintptr_t)lastDoc);
    if (from < 0) from = 0;
    if (to > len || to < from) to = len;

    clearIndicatorRange(h, kIndName, kIndComment, from, to);
    intptr_t old = sci(h, SCI_GETINDICATORCURRENT);
    auto fill = [&](int which, size_t b, size_t e) {
        size_t lo = std::max<size_t>(b, (size_t)from), hi = std::min<size_t>(e, (size_t)to);
        if (hi <= lo) return;
        sci(h, SCI_SETINDICATORCURRENT, (uintptr_t)ind(which));
        sci(h, SCI_INDICATORFILLRANGE, (uintptr_t)lo, (intptr_t)(hi - lo));
    };
    // Fields are in document order; start just before the visible range.
    auto it = std::lower_bound(m.fields.begin(), m.fields.end(), (size_t)from,
                               [](const adif::ModelField &f, size_t pos) { return f.valueE < pos; });
    for (; it != m.fields.end() && (intptr_t)it->tagB < to; ++it) {
        fill(kIndPunct, it->tagB, it->tagB + 1);
        fill(kIndName, it->tagB + 1, it->nameE);
        fill(kIndPunct, it->nameE, it->gt + 1);
    }
    int gi = std::max(0, adif::groupAt(m, (size_t)from));
    for (size_t i = (size_t)gi; i < m.groups.size(); ++i) {
        const adif::ModelGroup &grp = m.groups[i];
        if (grp.markerB == adif::kNoPos) continue;
        if ((intptr_t)grp.markerB >= to) break;
        fill(kIndMarker, grp.markerB, grp.markerE);
    }
    if (m.headerTextE > m.headerTextB) fill(kIndComment, m.headerTextB, m.headerTextE);
    for (const auto &t : m.otherText) {
        if ((intptr_t)t.first >= to) break;
        fill(kIndComment, t.first, t.second);
    }
    sci(h, SCI_SETINDICATORCURRENT, (uintptr_t)old);
}

static void schedulePaint() {
    int64_t mine = ++g.paintToken;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (mine != g.paintToken || !g.ready) return;
        try {
            NppHandle h = currentScintilla();
            if (isAdifBuffer(currentBuffer())) paintColours(h);
        } catch (...) {
        }
    });
}

// ── Validation ──────────────────────────────────────────────────────────────

static void refreshPanel();

// An ADX buffer: its problems marked and the panel and Check Log told; none of the
// ADI tools (colours, log tools, uploads, maps) look at it.
static const adif::LintResult &validateAdx(NppHandle h, bool showDiagnostics) {
    const adif::LintResult &r = lintNow(h);
    styleIndicators(h);
    if (showDiagnostics) paintDiagnostics(h, r);
    else clearDiagnosticMarks(h);
    clearColours(h);
    refreshPanel();
    logtools::documentChanged();
    uploads::documentChanged();
    imports::documentChanged();
    checklog::documentChanged();
    awards::documentChanged();
    return r;
}

// Lint the active buffer, mark its problems and colour it.
static const adif::LintResult &validateNow(NppHandle h, bool showDiagnostics = true) {
    if (isAdxBuffer(currentBuffer())) return validateAdx(h, showDiagnostics);
    const adif::LintResult &r = lintNow(h);
    styleIndicators(h);
    if (showDiagnostics) paintDiagnostics(h, r);
    else clearDiagnosticMarks(h);
    paintColours(h);
    refreshPanel();
    logtools::documentChanged();
    uploads::documentChanged();
    imports::documentChanged();
    checklog::documentChanged();
    awards::documentChanged();
    contest::documentChanged();
    labels::documentChanged();
    worldmap::documentChanged();
    return r;
}

static std::string summary(const adif::LintResult &r) {
    using adifhost::plural;
    std::string s = trf("ADIF {version}: {records}, {errors}, {warnings}, {notes}.",
                        {{"version", adif::specVersion()}, {"records", plural(r.records, "record")}, {"errors", plural(r.errors, "error")},
                         {"warnings", plural(r.warnings, "warning")}, {"notes", plural(r.infos, "note")}});
    if (!r.fixes.empty()) s += "\n" + trf("Fix Lengths can correct {lengths}.", {{"lengths", plural(r.fixes.size(), "data length")}});
    if (r.truncated) s += "\n" + trf("Only the first {n} problems are marked.", {{"n", std::to_string(r.diagnostics.size())}});
    if (r.errors || r.warnings || r.infos) s += "\n" + tr("Hover a squiggle for details, or use Next Problem.");
    return s;
}

// An uploaded record you edited by hand: its QRZ.com/Club Log status Y becomes M,
// once the log reads cleanly (no wrong lengths), as its own undo step.
static void markHandEdits(NppHandle h) {
    if (g.touched.pos.empty()) return;
    if (g.touched.buffer != currentBuffer()) {
        g.touched.pos.clear();
        return;
    }
    const adif::LintResult &r = g.last;
    if (!lastIsFresh(h) || r.structuralErrors || !r.fixes.empty() || g.pending.active) return;  // wait for a clean read
    std::string_view text = docText(h);
    std::vector<int> groups;
    for (intptr_t p : g.touched.pos) {
        int gi = adif::groupAt(r.model, (size_t)p);
        if (gi < 0) continue;
        const adif::ModelGroup &grp = r.model.groups[(size_t)gi];
        if (grp.header || (size_t)p >= adif::groupEnd(r.model, grp)) continue;
        int fi = adif::fieldAt(r.model, (size_t)p);
        if (fi >= 0 && adif::isTrackingField(adif::fieldName(text, r.model.fields[(size_t)fi]))) continue;
        groups.push_back(gi);
    }
    g.touched.pos.clear();
    std::vector<adif::TextEdit> edits = adif::markModified(text, r.model, groups, lengthUnit(), docUtf8(h));
    if (edits.empty() || sci(h, SCI_GETREADONLY)) return;
    applyEdits(h, edits);
    validateNow(h, g.autoValidate);
}

static void runScheduled() {
    if (!g.ready) return;
    try {
        NppHandle h = currentScintilla();
        if (isAdxBuffer(currentBuffer())) {
            if (sci(h, SCI_GETLENGTH) <= kAutoValidateMaxBytes || g.manualBuffers.count(currentBuffer())) validateAdx(h, g.autoValidate);
            return;
        }
        if (!isAdifBuffer(currentBuffer())) {
            refreshPanel();
            logtools::documentChanged();
            uploads::documentChanged();
            imports::documentChanged();
            checklog::documentChanged();
            awards::documentChanged();
            return;
        }
        if (sci(h, SCI_GETLENGTH) > kAutoValidateMaxBytes && !g.manualBuffers.count(currentBuffer())) return;
        validateNow(h, g.autoValidate);
        markHandEdits(h);
    } catch (...) {
        // Never let a C++ exception unwind into the host.
    }
}

// Debounce: re-check once typing pauses.
static void schedule(double seconds) {
    int64_t mine = ++g.scheduleToken;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (mine == g.scheduleToken) runScheduled();
    });
}

// ── Commands: validation and lengths ────────────────────────────────────────

static void cmdFixLengths() {
    try {
        NppHandle h = currentScintilla();
        if (sci(h, SCI_GETREADONLY)) {
            showTip(h, sci(h, SCI_GETCURRENTPOS), tr("ADIF Lint: this document is read-only."));
            return;
        }
        g.manualBuffers.insert(currentBuffer());
        if (refuseAdx(h)) return;
        g.pending.active = false;
        adif::LintResult r = lintNow(h);  // a copy: the edits below change the document
        if (r.fixes.empty()) {
            validateNow(h);
            showTip(h, sci(h, SCI_GETCURRENTPOS), tr("ADIF Lint: no data lengths need fixing."));
            return;
        }
        size_t count = r.fixes.size();
        if (count > 2000) {
            // One replacement is much faster than thousands of small ones.
            std::string fixedText = adif::applyFixes(docText(h), r.fixes);
            intptr_t caret = sci(h, SCI_GETCURRENTPOS), firstLine = sci(h, SCI_GETFIRSTVISIBLELINE);
            g.ownEdit = true;
            sci(h, SCI_BEGINUNDOACTION);
            sci(h, SCI_TARGETWHOLEDOCUMENT);
            sci(h, SCI_REPLACETARGET, (uintptr_t)fixedText.size(), (intptr_t)fixedText.data());
            sci(h, SCI_ENDUNDOACTION);
            g.ownEdit = false;
            sci(h, SCI_GOTOPOS, (uintptr_t)std::min<intptr_t>(caret, (intptr_t)fixedText.size()));
            sci(h, SCI_SETFIRSTVISIBLELINE, (uintptr_t)firstLine);
        } else {
            std::vector<adif::TextEdit> edits;
            for (const adif::LengthFix &f : r.fixes) edits.push_back({f.start, f.end, f.digits});
            applyEdits(h, edits);
        }
        const adif::LintResult &after = validateNow(h);
        showTip(h, sci(h, SCI_GETCURRENTPOS),
                trf("Fixed {lengths} (one undo step).", {{"lengths", adifhost::plural(count, "data length")}}) + "\n" + summary(after));
    } catch (...) {
    }
}

static void gotoProblem(bool forward) {
    try {
        NppHandle h = currentScintilla();
        g.manualBuffers.insert(currentBuffer());
        const adif::LintResult &r = validateNow(h);  // fresh positions
        intptr_t caret = sci(h, SCI_GETCURRENTPOS);
        if (r.diagnostics.empty()) {
            showTip(h, caret, tr("ADIF Lint: no problems found."));
            return;
        }
        const adif::Diagnostic *target = nullptr;
        if (forward) {
            for (const adif::Diagnostic &d : r.diagnostics)
                if ((intptr_t)d.start > caret) {
                    target = &d;
                    break;
                }
            if (!target) target = &r.diagnostics.front();  // wrap around
        } else {
            for (auto it = r.diagnostics.rbegin(); it != r.diagnostics.rend(); ++it)
                if ((intptr_t)it->start < caret) {
                    target = &*it;
                    break;
                }
            if (!target) target = &r.diagnostics.back();
        }
        intptr_t pos = (intptr_t)target->start;
        std::string text = wrap(severityLabel(target->severity) + target->message);
        sci(h, SCI_GOTOPOS, (uintptr_t)pos);
        sci(h, SCI_SCROLLCARET);
        showTip(h, pos, text);
    } catch (...) {
    }
}

static void cmdNextProblem() { gotoProblem(true); }
static void cmdPreviousProblem() { gotoProblem(false); }

// ── Commands: reformat ──────────────────────────────────────────────────────

static void reformatAs(adif::Layout layout) {
    try {
        NppHandle h = currentScintilla();
        if (sci(h, SCI_GETREADONLY)) {
            showTip(h, sci(h, SCI_GETCURRENTPOS), tr("ADIF Lint: this document is read-only."));
            return;
        }
        g.manualBuffers.insert(currentBuffer());
        if (refuseAdx(h)) return;
        g.pending.active = false;
        adif::LintResult r = lintNow(h);
        if (!adif::canReformat(r)) {
            validateNow(h);
            std::string why = tr("ADIF Lint: reformatting needs every data length right and every tag well formed, so that no data is moved by "
                                 "mistake.");
            if (!r.fixes.empty()) why += " " + tr("Run Fix Lengths first.");
            if (r.structuralErrors) why += " " + tr("Then fix the remaining errors in red.");
            showTip(h, sci(h, SCI_GETCURRENTPOS), wrap(why));
            return;
        }
        std::string_view text = docText(h);
        std::string out = adif::reformat(text, r.model, layout, eolString(h));
        if (out == text) {
            showTip(h, sci(h, SCI_GETCURRENTPOS), tr("ADIF Lint: already in that layout."));
            return;
        }
        // Keep the caret on the same field.
        intptr_t caret = sci(h, SCI_GETCURRENTPOS);
        int field = adif::fieldAt(r.model, (size_t)caret);
        intptr_t offset = field >= 0 ? caret - (intptr_t)r.model.fields[(size_t)field].tagB : 0;
        sci(h, SCI_BEGINUNDOACTION);
        sci(h, SCI_TARGETWHOLEDOCUMENT);
        g.ownEdit = true;
        sci(h, SCI_REPLACETARGET, (uintptr_t)out.size(), (intptr_t)out.data());
        g.ownEdit = false;
        sci(h, SCI_ENDUNDOACTION);
        const adif::LintResult &after = validateNow(h);
        if (field >= 0 && (size_t)field < after.model.fields.size()) {
            sci(h, SCI_GOTOPOS, (uintptr_t)(after.model.fields[(size_t)field].tagB + offset));
            sci(h, SCI_SCROLLCARET);
        }
        showTip(h, sci(h, SCI_GETCURRENTPOS),
                layout == adif::Layout::RecordPerLine ? tr("Reformatted: one record per line (one undo step).")
                                                      : tr("Reformatted: one field per line (one undo step)."));
    } catch (...) {
    }
}

static void cmdReformatRecords() { reformatAs(adif::Layout::RecordPerLine); }
static void cmdReformatFields() { reformatAs(adif::Layout::FieldPerLine); }

// ── Autocomplete ────────────────────────────────────────────────────────────

static bool isNameChar(int c) { return (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_'; }

static void endList() {
    g.list.kind = ListKind::None;
    g.list.cancelPending = false;
}

static void showList(NppHandle h, ListKind kind, intptr_t start, const std::vector<std::string> &items, char sep) {
    if (items.empty()) return;
    std::string list;
    for (const std::string &s : items) {
        if (!list.empty()) list.push_back(sep);
        list += s;
    }
    g.list.kind = kind;
    g.list.start = start;
    g.list.list = std::move(list);
    g.list.separator = sep;
    g.list.cancelPending = false;
    intptr_t caret = sci(h, SCI_GETCURRENTPOS);
    sci(h, SCI_AUTOCSETSEPARATOR, (uintptr_t)sep);  // the host sets its own before each of its lists
    sci(h, SCI_AUTOCSETIGNORECASE, 1);              // the host's default too
    sci(h, SCI_AUTOCSHOW, (uintptr_t)std::max<intptr_t>(0, caret - start), (intptr_t)g.list.list.c_str());
}

// Re-show the current list after the host has handled a keystroke (its word
// completion may have replaced or cancelled ours).
static void reshowList() {
    if (g.list.kind == ListKind::None) return;
    NppHandle h = currentScintilla();
    intptr_t caret = sci(h, SCI_GETCURRENTPOS);
    if (caret < g.list.start) {
        endList();
        return;
    }
    sci(h, SCI_AUTOCSETSEPARATOR, (uintptr_t)g.list.separator);
    sci(h, SCI_AUTOCSETIGNORECASE, 1);
    sci(h, SCI_AUTOCSHOW, (uintptr_t)(caret - g.list.start), (intptr_t)g.list.list.c_str());
    g.list.cancelPending = false;
}

// Set the pending field's length from its data, now that the caret has left it.
// `dataEnd` is where the data stops (a typed '<' or line break), or -1 to use
// the validator's own fix for that field.
static void finishPendingField(intptr_t dataEnd) {
    if (!g.pending.active) return;
    g.pending.active = false;
    NppHandle h = currentScintilla();
    if (g.pending.buffer != currentBuffer()) return;
    const adif::LintResult &r = lintNow(h);
    for (const adif::ModelField &f : r.model.fields) {
        if ((intptr_t)f.tagB != g.pending.tagB) continue;
        std::string_view text = docText(h);
        if (dataEnd >= 0) {
            size_t e = std::min<size_t>((size_t)dataEnd, text.size());
            size_t b = f.gt + 1;
            if (e < b) return;
            while (e > b && (text[e - 1] == ' ' || text[e - 1] == '\t' || text[e - 1] == '\r' || text[e - 1] == '\n')) --e;
            std::string digits = std::to_string(adif::measureLength(text.substr(b, e - b), lengthUnit(), docUtf8(h)));
            if (text.substr(f.lenB, f.lenE - f.lenB) != digits) applyEdits(h, {{f.lenB, f.lenE, digits}});
        } else {
            for (const adif::LengthFix &fix : r.fixes)
                if (fix.start == f.lenB) applyEdits(h, {{fix.start, fix.end, fix.digits}});
        }
        return;
    }
}

static void startPendingField(intptr_t tagB, intptr_t lenB, intptr_t lenE) {
    g.pending = {true, currentBuffer(), tagB, lenB, lenE, lenE + 1};
}

// Values for the field whose tag ends just before `valueB`, if it has a list.
static std::vector<std::string> valuesAt(NppHandle h, intptr_t tagB, std::string *nameOut) {
    const adif::LintResult &r = lintNow(h);
    std::string_view text = docText(h);
    for (const adif::ModelField &f : r.model.fields) {
        if ((intptr_t)f.tagB != tagB) continue;
        int gi = adif::groupAt(r.model, f.tagB);
        const adif::ModelGroup *grp = gi >= 0 ? &r.model.groups[(size_t)gi] : nullptr;
        std::string name(adif::fieldName(text, f));
        if (nameOut) *nameOut = name;
        std::vector<std::string> v = adif::valueChoices(text, r.model, grp, name);
        // Scintilla's default order expects a sorted list (the host relies on that order setting).
        std::sort(v.begin(), v.end(), [](const std::string &a, const std::string &b) { return adif::compareNoCase(a, b) < 0; });
        return v;
    }
    return {};
}

// After '<': offer field names, unless the '<' was typed inside a field's data.
static void openNameList(intptr_t lt) {
    NppHandle h = currentScintilla();
    intptr_t caret = sci(h, SCI_GETCURRENTPOS);
    std::string_view text = docText(h);
    if (lt < 0 || (size_t)lt >= text.size() || text[(size_t)lt] != '<' || caret <= lt) return;
    for (intptr_t i = lt + 1; i < caret; ++i)
        if (!isNameChar((unsigned char)text[(size_t)i])) return;
    const adif::LintResult &r = lintNow(h);
    int fi = adif::fieldAt(r.model, (size_t)lt);
    if (fi >= 0) {
        const adif::ModelField &f = r.model.fields[(size_t)fi];
        if ((intptr_t)f.gt < lt && lt < (intptr_t)f.valueE) return;  // inside data
    }
    bool header = false;
    if (!r.model.groups.empty() && r.model.groups.front().header) {
        const adif::ModelGroup &hg = r.model.groups.front();
        header = hg.markerB == adif::kNoPos || lt <= (intptr_t)hg.markerB;
    } else if (r.model.groups.empty() || (r.model.firstTag != adif::kNoPos && lt <= (intptr_t)r.model.firstTag)) {
        header = !text.empty() && text[0] != '<' && text.find("<EOR>") == std::string_view::npos &&
                 text.find("<eor>") == std::string_view::npos;
    }
    showList(h, ListKind::Names, lt + 1, adif::fieldNameChoices(r.model, header), ' ');
}

// A field name was chosen: write "NAME:0>" (or "EOR>"), then offer values or a hint.
static void insertChosenName(intptr_t start, std::string name) {
    NppHandle h = currentScintilla();
    intptr_t caret = sci(h, SCI_GETCURRENTPOS);
    std::string_view text = docText(h);
    if (start <= 0 || caret < start || text[(size_t)start - 1] != '<') return;
    bool marker = name == "EOR" || name == "EOH";
    bool closed = (size_t)caret < text.size() && text[(size_t)caret] == '>';
    std::string insert = marker ? name + (closed ? "" : ">") : name + ":0>";
    applyEdits(h, {{(size_t)start, (size_t)caret, insert}}, true);
    intptr_t after = start + (intptr_t)insert.size() + (marker && closed ? 1 : 0);
    sci(h, SCI_GOTOPOS, (uintptr_t)after);
    if (marker) return;
    intptr_t lenB = start + (intptr_t)name.size() + 1;
    startPendingField(start - 1, lenB, lenB + 1);
    std::vector<std::string> values = valuesAt(h, start - 1, nullptr);
    if (!values.empty()) {
        showList(h, ListKind::Values, after, values, '\n');
    } else {
        showTip(h, after, wrap(adif::describeField(g.last.model, name) + ". " + tr("Type the data; its length is filled in when you move on.")));
    }
}

// A value was chosen: write it and set the field's length to match.
static void insertChosenValue(intptr_t start, std::string value) {
    NppHandle h = currentScintilla();
    intptr_t caret = sci(h, SCI_GETCURRENTPOS);
    const adif::LintResult &r = lintNow(h);
    for (const adif::ModelField &f : r.model.fields) {
        if ((intptr_t)f.gt + 1 != start) continue;
        std::string digits = std::to_string(adif::measureLength(value, lengthUnit(), docUtf8(h)));
        applyEdits(h, {{f.lenB, f.lenE, digits}, {(size_t)start, (size_t)std::max(caret, start), value}}, true);
        intptr_t shift = (intptr_t)digits.size() - (intptr_t)(f.lenE - f.lenB);
        sci(h, SCI_GOTOPOS, (uintptr_t)(start + shift + (intptr_t)value.size()));
        g.pending.active = false;
        return;
    }
}

// After a typed '>': if it closed <NAME:N> of a field with a list, offer values.
static void maybeOpenValueList(intptr_t gtPos) {
    NppHandle h = currentScintilla();
    std::string_view text = docText(h);
    if (gtPos < 0 || (size_t)gtPos >= text.size() || text[(size_t)gtPos] != '>') return;
    size_t after = (size_t)gtPos + 1;
    if (after < text.size() && !(text[after] == ' ' || text[after] == '\t' || text[after] == '\r' || text[after] == '\n' ||
                                 text[after] == '<'))
        return;  // data already follows
    intptr_t lt = gtPos;
    while (lt > 0 && gtPos - lt < 128 && text[(size_t)lt] != '<' && text[(size_t)lt] != '\n') --lt;
    if (text[(size_t)lt] != '<') return;
    size_t colon = text.find(':', (size_t)lt);
    if (colon == std::string_view::npos || colon > (size_t)gtPos) return;
    size_t lenE = colon + 1;
    while (lenE < (size_t)gtPos && text[lenE] >= '0' && text[lenE] <= '9') ++lenE;
    if (lenE == colon + 1) return;
    std::vector<std::string> values = valuesAt(h, lt, nullptr);
    if (values.empty()) return;
    startPendingField(lt, (intptr_t)colon + 1, (intptr_t)lenE);
    showList(h, ListKind::Values, gtPos + 1, values, '\n');
}

static void onCharAdded(int ch) {
    if (!g.autocomplete || !isAdifBuffer(currentBuffer())) return;
    NppHandle h = currentScintilla();
    intptr_t caret = sci(h, SCI_GETCURRENTPOS);
    if (ch == '<') {
        endList();
        intptr_t lt = caret - 1;
        dispatch_async(dispatch_get_main_queue(), ^{
            try {
                bool hadPending = g.pending.active;
                intptr_t before = sci(currentScintilla(), SCI_GETCURRENTPOS);
                finishPendingField(lt);
                // Fixing the length may have shifted the '<'.
                intptr_t shift = sci(currentScintilla(), SCI_GETCURRENTPOS) - before;
                openNameList(lt + (hadPending ? shift : 0));
            } catch (...) {
            }
        });
        return;
    }
    if (ch == '\r' || ch == '\n') {
        endList();
        intptr_t lineBreak = caret - 1;
        if (ch == '\n' && lineBreak > 0) {
            std::string_view text = docText(h);
            if ((size_t)lineBreak - 1 < text.size() && text[(size_t)lineBreak - 1] == '\r') --lineBreak;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            try {
                finishPendingField(lineBreak);
            } catch (...) {
            }
        });
        return;
    }
    if (ch == '>' && g.list.kind == ListKind::None) {
        intptr_t gtPos = caret - 1;
        dispatch_async(dispatch_get_main_queue(), ^{
            try {
                maybeOpenValueList(gtPos);
            } catch (...) {
            }
        });
        return;
    }
    if (g.list.kind == ListKind::Names && isNameChar(ch)) {
        dispatch_async(dispatch_get_main_queue(), ^{ reshowList(); });
    } else if (g.list.kind == ListKind::Values && ch >= 32 && ch != '<' && ch != '>') {
        dispatch_async(dispatch_get_main_queue(), ^{ reshowList(); });
    } else if (g.list.kind != ListKind::None) {
        endList();
    }
}

static void onListSelection(const char *text, intptr_t position) {
    if (g.list.kind == ListKind::None || position != g.list.start || !text) return;  // not our list
    ListKind kind = g.list.kind;
    std::string chosen = text;
    NppHandle h = currentScintilla();
    sci(h, SCI_AUTOCCANCEL);  // stops Scintilla inserting the choice itself
    endList();
    dispatch_async(dispatch_get_main_queue(), ^{
        try {
            if (kind == ListKind::Names) insertChosenName(position, chosen);
            else insertChosenValue(position, chosen);
        } catch (...) {
        }
    });
}

// A cancel can come from the user (Escape, caret moved) or from the host's
// word completion reacting to a keystroke; in the second case reshowList()
// runs first and clears cancelPending.
static void onListCancelled() {
    if (g.list.kind == ListKind::None) return;
    g.list.cancelPending = true;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (g.list.cancelPending) endList();
    });
}

// The caret moved: a pending field is finished once the caret leaves its data.
static void checkPendingLeft() {
    if (!g.pending.active) return;
    NppHandle h = currentScintilla();
    intptr_t caret = sci(h, SCI_GETCURRENTPOS);
    if (g.pending.buffer != currentBuffer()) {
        g.pending.active = false;
        return;
    }
    std::string_view text = docText(h);
    size_t end = (size_t)g.pending.valueB;
    while (end < text.size() && text[end] != '<' && text[end] != '\r' && text[end] != '\n') ++end;
    if (caret < g.pending.valueB || caret > (intptr_t)end) {
        dispatch_async(dispatch_get_main_queue(), ^{
            try {
                finishPendingField(-1);
            } catch (...) {
            }
        });
    }
}

// ── Record panel ────────────────────────────────────────────────────────────

static bool panelVisible() {
    if (!g.panel) return false;
    if (g.panelWindow) return g.panelWindow.visible;
    return g.panel.view.window != nil;
}

// The whole log in a line: its problems, the QSOs waiting for each upload service it
// uses, and today's POTA activation. Rebuilt only when the document changes.
static void logHealth(NppHandle h, const adif::LintResult &r, std::string *line, int *severity) {
    intptr_t length = sci(h, SCI_GETLENGTH);
    if (g.healthBuffer == currentBuffer() && g.healthEdit == g.editCount && g.healthLength == length) {
        *line = g.health;
        *severity = g.healthSeverity;
        return;
    }
    using adifhost::plural;
    std::string out;
    if (r.errors || r.warnings) out = plural(r.errors, "error") + ", " + plural(r.warnings, "warning");
    else out = r.infos ? plural(r.infos, "note") : std::string("No problems");
    int sev = r.errors ? 2 : r.warnings ? 1 : -1;
    std::string_view text = docText(h);
    if (r.structuralErrors == 0 && r.records) {
        // Uploads: only the services this log has been sent to.
        std::string waiting;
        for (size_t k = 0; k < adif::kUploadServices; ++k) {
            adif::UploadService s = (adif::UploadService)k;
            std::vector<adif::UploadItem> items = adif::uploadItems(text, r.model, s);
            // Used: something was sent (Y, or M after an edit). A downloaded log often says N
            // for services you never use (QRZ.com writes EQSL_QSL_SENT N).
            bool used = std::any_of(items.begin(), items.end(), [](const adif::UploadItem &i) {
                return adif::equalsNoCase(i.status, "Y") || adif::equalsNoCase(i.status, "M");
            });
            size_t n = (size_t)std::count_if(items.begin(), items.end(), [](const adif::UploadItem &i) { return adif::uploadWanted(i); });
            if (used && n) waiting += (waiting.empty() ? "" : ", ") + std::string(s == adif::UploadService::QRZ ? "QRZ" : adif::uploadServiceName(s)) + " " + std::to_string(n);
        }
        if (!waiting.empty()) out += "  ·  " + trf("to upload: {services}", {{"services", waiting}});
        // Today's activation.
        std::string today = utcNow("%Y%m%d");
        for (const adif::Activation &a : adif::activations(text, r.model, adifhost::setting("stationCall"))) {
            if (a.date != today) continue;
            out += "  ·  " + (a.activated() ? trf("{park} today: {n} QSOs, activated", {{"park", a.park}, {"n", std::to_string(a.qsos)}})
                                            : trf("{park} today: {n} of {needed}", {{"park", a.park}, {"n", std::to_string(a.qsos)}, {"needed", std::to_string(a.needed)}}));
            break;
        }
    }
    g.healthBuffer = currentBuffer();
    g.healthEdit = g.editCount;
    g.healthLength = length;
    g.health = out;
    g.healthSeverity = sev;
    *line = out;
    *severity = sev;
}

static ADIFPanelSnapshot buildSnapshot(NppHandle h) {
    ADIFPanelSnapshot s;
    g.panelGroupStart = -1;
    g.panelNames.clear();
    if (isAdxBuffer(currentBuffer())) {
        // No fields to list: the panel's record tools are ADI's. The two checks, apart.
        const adif::LintResult &r = freshLint(h);
        using adifhost::plural;
        s.title = r.schemaVersion.empty()
                      ? tr("ADX file: not well-formed XML, so nothing else is checked yet.")
                      : trf("ADX file, {records}: checked against the ADIF {version} schemas and ADIF Lint's rules. Hover a squiggle for details.",
                            {{"records", plural(r.records, "record")}, {"version", r.schemaVersion}});
        s.health = trf("Schemas: {errors}, {warnings}  ·  ADIF Lint: {lintErrors}, {lintWarnings}",
                       {{"errors", plural(r.schemaErrors, "error")}, {"warnings", plural(r.schemaWarnings, "warning")},
                        {"lintErrors", plural(r.errors - r.schemaErrors, "error")}, {"lintWarnings", plural(r.warnings - r.schemaWarnings, "warning")}});
        s.healthSeverity = r.errors ? 2 : r.warnings ? 1 : r.infos ? 0 : -1;
        return s;
    }
    if (!isAdifBuffer(currentBuffer())) {
        s.title = tr("Not an ADIF document (.adi or .adx). Use Check Log to treat it as one.");
        return s;
    }
    const adif::LintResult &r = freshLint(h);
    const adif::DocModel &m = r.model;
    std::string_view text = docText(h);
    logHealth(h, r, &s.health, &s.healthSeverity);
    intptr_t caret = sci(h, SCI_GETCURRENTPOS);
    int gi = adif::groupAt(m, (size_t)caret);
    if (gi < 0 && !m.groups.empty()) gi = 0;
    if (gi < 0) {
        s.title = tr("No fields yet. Type '<' to add one.");
        return s;
    }
    const adif::ModelGroup &grp = m.groups[(size_t)gi];
    size_t start = adif::groupStart(m, grp);
    intptr_t line = sci(h, SCI_LINEFROMPOSITION, start) + 1;
    s.hasGroup = true;
    s.title = grp.header ? tr("Header")
                         : trf("Record {n} of {count}", {{"n", std::to_string(adif::recordNumber(m, gi))}, {"count", std::to_string(adif::recordCount(m))}});
    s.title += "  ·  " + trf("line {n}", {{"n", std::to_string(line)}});
    s.canPrevious = gi > 0;
    s.canNext = (size_t)gi + 1 < m.groups.size();
    g.panelGroupStart = (intptr_t)start;

    auto worst = [](int a, adif::Severity s) { return std::max(a, (int)s); };
    for (size_t i = 0; i < grp.fieldCount; ++i) {
        const adif::ModelField &f = m.fields[grp.firstField + i];
        ADIFPanelRow row;
        row.name = std::string(adif::fieldName(text, f));
        row.value = std::string(adif::fieldValue(text, f));
        row.choices = adif::valueChoices(text, m, &grp, row.name);
        if (!row.choices.empty() && std::find(row.choices.begin(), row.choices.end(), row.value) == row.choices.end() &&
            !row.value.empty())
            row.choices.insert(row.choices.begin(), row.value);
        std::string problems;
        for (const adif::Diagnostic &d : r.diagnostics) {
            if (d.start >= f.valueE || d.end <= f.tagB) continue;
            if (row.severity < (int)d.severity) {
                row.severity = worst(row.severity, d.severity);
                row.note = d.message;
            }
            problems += severityLabel(d.severity) + d.message + "\n";
            if (!d.fixes.empty()) row.repair += (row.repair.empty() ? "" : "; ") + d.fixLabel;
        }
        row.tooltip = problems + adif::describeField(m, row.name);
        if ((intptr_t)f.tagB <= caret && caret <= (intptr_t)f.valueE) s.selectedRow = (int)i;
        g.panelNames.push_back(row.name);
        s.rows.push_back(std::move(row));
    }
    // Problems on the record as a whole sit on its <EOR>/<EOH>.
    if (grp.markerB != adif::kNoPos) {
        for (const adif::Diagnostic &d : r.diagnostics) {
            if (d.start >= grp.markerE || d.end <= grp.markerB) continue;
            if (!s.footer.empty()) s.footer += "\n";
            s.footer += d.message;
            s.footerSeverity = std::max(s.footerSeverity, (int)d.severity);
            if (!d.fixes.empty()) s.footerRepair += (s.footerRepair.empty() ? "" : "; ") + d.fixLabel;
        }
    }
    for (const std::string &n : adif::fieldNameChoices(m, grp.header))
        if (n != "EOR" && n != "EOH") s.addableNames.push_back(n);
    return s;
}

static void refreshPanel() {
    if (!g.ready || !panelVisible()) return;
    try {
        [g.panel update:buildSnapshot(currentScintilla())];
    } catch (...) {
    }
}

static void schedulePanelRefresh() {
    if (!panelVisible()) return;
    int64_t mine = ++g.panelToken;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.12 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (mine == g.panelToken) refreshPanel();
    });
}

// The group the panel shows, re-found in a fresh lint; nullptr if the document
// changed so that the panel's rows no longer match.
static const adif::ModelGroup *panelGroup(NppHandle h, const adif::LintResult &r) {
    if (g.panelGroupStart < 0) return nullptr;
    int gi = adif::groupAt(r.model, (size_t)g.panelGroupStart);
    if (gi < 0) return nullptr;
    const adif::ModelGroup &grp = r.model.groups[(size_t)gi];
    if ((intptr_t)adif::groupStart(r.model, grp) != g.panelGroupStart || grp.fieldCount != g.panelNames.size()) return nullptr;
    std::string_view text = docText(h);
    for (size_t i = 0; i < grp.fieldCount; ++i)
        if (adif::fieldName(text, r.model.fields[grp.firstField + i]) != g.panelNames[i]) return nullptr;
    return &grp;
}

static void panelEdit(void (^make)(NppHandle h, const adif::LintResult &r, const adif::ModelGroup &grp,
                                   std::vector<adif::TextEdit> &edits)) {
    // Deferred: never change the table from inside its own delegate callback.
    dispatch_async(dispatch_get_main_queue(), ^{
        try {
            NppHandle h = currentScintilla();
            if (sci(h, SCI_GETREADONLY)) {
                NSBeep();
                return;
            }
            const adif::LintResult &r = lintNow(h);
            const adif::ModelGroup *grp = panelGroup(h, r);
            if (!grp) {
                NSBeep();
                refreshPanel();
                return;
            }
            std::vector<adif::TextEdit> edits;
            make(h, r, *grp, edits);
            std::string_view text = docText(h);
            edits.erase(std::remove_if(edits.begin(), edits.end(),
                                       [&](const adif::TextEdit &e) { return text.substr(e.start, e.end - e.start) == e.text; }),
                        edits.end());
            if (!edits.empty()) applyEdits(h, edits, true);
            validateNow(h, g.autoValidate);
        } catch (...) {
        }
    });
}

static void createPanel() {
    if (g.panel) return;
    g.panel = [[ADIFRecordPanel alloc] init];
    g.panel.onEditValue = ^(NSInteger row, NSString *value) {
        std::string v = [ADIFRecordPanel valueFromDisplay:value];
        panelEdit(^(NppHandle h, const adif::LintResult &r, const adif::ModelGroup &grp, std::vector<adif::TextEdit> &edits) {
            if (row < 0 || (size_t)row >= grp.fieldCount) return;
            edits.push_back(adif::setFieldValue(docText(h), r.model.fields[grp.firstField + (size_t)row], v, lengthUnit(),
                                                docUtf8(h)));
        });
    };
    g.panel.onAddField = ^(NSString *name, NSString *value) {
        std::string n = name.UTF8String ?: "", v = [ADIFRecordPanel valueFromDisplay:value];
        panelEdit(^(NppHandle h, const adif::LintResult &r, const adif::ModelGroup &grp, std::vector<adif::TextEdit> &edits) {
            edits.push_back(adif::insertField(docText(h), r.model, grp, n, v, lengthUnit(), docUtf8(h)));
        });
    };
    g.panel.onRemoveField = ^(NSInteger row) {
        panelEdit(^(NppHandle h, const adif::LintResult &r, const adif::ModelGroup &grp, std::vector<adif::TextEdit> &edits) {
            if (row < 0 || (size_t)row >= grp.fieldCount) return;
            edits.push_back(adif::removeField(docText(h), r.model, grp, (size_t)row));
        });
    };
    g.panel.onRepairRow = ^(NSInteger row) {
        panelEdit(^(NppHandle h, const adif::LintResult &r, const adif::ModelGroup &grp, std::vector<adif::TextEdit> &edits) {
            // The repairs of the problems on that field (row -1: on the record's <EOR>).
            size_t b, e;
            if (row >= 0 && (size_t)row < grp.fieldCount) {
                const adif::ModelField &f = r.model.fields[grp.firstField + (size_t)row];
                b = f.tagB, e = f.valueE;
            } else if (row < 0 && grp.markerB != adif::kNoPos) {
                b = grp.markerB, e = grp.markerE;
            } else {
                return;
            }
            std::vector<adif::Diagnostic> mine;
            for (const adif::Diagnostic &d : r.diagnostics)
                if (!d.fixes.empty() && d.start < e && d.end > b) mine.push_back(d);
            edits = adif::quickFixEdits(docText(h), r.model, mine, lengthUnit(), docUtf8(h));
        });
    };
    g.panel.onGoToRecord = ^(NSInteger delta) {
        try {
            NppHandle h = currentScintilla();
            const adif::LintResult &r = freshLint(h);
            int gi = adif::groupAt(r.model, (size_t)std::max<intptr_t>(0, g.panelGroupStart));
            int target = gi + (int)delta;
            if (target < 0 || (size_t)target >= r.model.groups.size()) return;
            sci(h, SCI_GOTOPOS, adif::groupStart(r.model, r.model.groups[(size_t)target]));
            sci(h, SCI_SCROLLCARET);
            refreshPanel();
        } catch (...) {
        }
    };
    g.panel.onRevealRow = ^(NSInteger row) {
        try {
            NppHandle h = currentScintilla();
            const adif::LintResult &r = freshLint(h);
            const adif::ModelGroup *grp = panelGroup(h, r);
            if (!grp || row < 0 || (size_t)row >= grp->fieldCount) return;
            const adif::ModelField &f = r.model.fields[grp->firstField + (size_t)row];
            sci(h, SCI_SETSEL, f.gt + 1, (intptr_t)f.valueE);
            sci(h, SCI_SCROLLCARET);
        } catch (...) {
        }
    };
    g.panel.valuesForField = ^NSArray<NSString *> *(NSString *name) {
        NSMutableArray *out = [NSMutableArray array];
        try {
            NppHandle h = currentScintilla();
            const adif::LintResult &r = freshLint(h);
            const adif::ModelGroup *grp = panelGroup(h, r);
            for (const std::string &v : adif::valueChoices(docText(h), r.model, grp, name.UTF8String ?: ""))
                [out addObject:@(v.c_str())];
        } catch (...) {
        }
        return out;
    };
    g.panel.onSortChanged = ^(NSString *column, BOOL ascending) {
        adifhost::setSetting("panelSort", std::string(column.UTF8String ?: "pos") + (ascending ? ":a" : ":d"));
    };
    {
        std::string sort = adifhost::setting("panelSort");  // "field:a"; empty: the record's own order
        size_t colon = sort.find(':');
        if (colon != std::string::npos)
            [g.panel setSortColumn:@(sort.substr(0, colon).c_str()) ascending:sort.substr(colon + 1) != "d"];
    }
    g.panelHandle = (uint64_t)app(NPPM_DMM_REGISTERPANEL, (uintptr_t)(__bridge void *)g.panel.view, (intptr_t)"ADIF Record");
    if (!g.panelHandle) {
        // Older host: a floating utility window instead of a docked panel.
        g.panelWindow = [[NSPanel alloc] initWithContentRect:NSMakeRect(200, 200, 360, 440)
                                                   styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                             NSWindowStyleMaskResizable | NSWindowStyleMaskUtilityWindow
                                                     backing:NSBackingStoreBuffered
                                                       defer:YES];
        g.panelWindow.title = T(@"ADIF Record");
        g.panelWindow.floatingPanel = YES;
        g.panelWindow.hidesOnDeactivate = YES;
        g.panelWindow.releasedWhenClosed = NO;
        g.panelWindow.contentView = g.panel.view;
        theme::host(g.panelWindow);
    }
}

static void showPanel(bool show) {
    if (show) {
        createPanel();
        if (g.panelHandle) app(NPPM_DMM_SHOWPANEL, (uintptr_t)g.panelHandle);
        else [g.panelWindow orderFront:nil];
        refreshPanel();
    } else if (g.panel) {
        if (g.panelHandle) app(NPPM_DMM_HIDEPANEL, (uintptr_t)g.panelHandle);
        else [g.panelWindow orderOut:nil];
    }
}

static void cmdRecordPanel() {
    bool show = !panelVisible();  // the panel may have been closed from its own close button
    g.panelWanted = show;
    showPanel(show);
    setCheck(kCmdRecordPanel, show);
    if (g.settings) [g.settings setRecordPanel:show];
    saveSettings();
}

// ── New QSO ─────────────────────────────────────────────────────────────────

static std::string utcNow(const char *format) {
    std::time_t now = std::time(nullptr);
    std::tm utc{};
    gmtime_r(&now, &utc);
    char buf[32];
    std::strftime(buf, sizeof buf, format, &utc);
    return buf;
}

static std::string documentName() {
    std::string path = currentPath();
    size_t slash = path.find_last_of('/');
    return path.empty() ? adif::i18n::tr("an untitled document") : path.substr(slash == std::string::npos ? 0 : slash + 1);
}

static bool isBlank(std::string_view text) {
    for (char c : text)
        if (c != ' ' && c != '\t' && c != '\r' && c != '\n') return false;
    return true;
}

static bool qsoVisible() { return g.qso && g.qso.window.visible; }


struct QsoCheck {
    bool ok = true;
    std::vector<std::pair<int, std::string>> rows;  // per row: severity, message
    std::string summary;
    int severity = -1;
    std::string worked;  // the call in this log on other bands, modes or days, and in the logs folder (the lookup's facts)
    bool duplicate = false;            // the same contact already in the log (or the contest)
    std::vector<std::string> missing;  // the required fields still empty
    std::vector<std::pair<std::string, std::string>> fields;  // the values to log
};

// Check the window's values the way the validator would see them in this log,
// and look for the same contact already logged.
static QsoCheck checkQso(NppHandle h) {
    QsoCheck c;
    // Follow FREQ with BAND, and MODE with SUBMODE choices and default reports.
    std::string freq = [g.qso valueForField:"FREQ"], band = [g.qso valueForField:"BAND"];
    std::string fromFreq = adif::bandForFrequency(freq);
    if (!fromFreq.empty() && !adif::equalsNoCase(band, fromFreq)) [g.qso setValue:fromFreq forField:"BAND"];
    std::string mode = [g.qso valueForField:"MODE"];
    const adif::LintResult &doc = freshLint(h);
    if (!adif::equalsNoCase(mode, g.qsoMode)) {
        auto lookup = [&](std::string_view k) { return k == "MODE" ? mode : std::string(); };
        [g.qso setChoices:adif::valueChoicesWith(doc.model, "SUBMODE", lookup) forField:"SUBMODE"];
        for (const char *rst : {"RST_SENT", "RST_RCVD"})
            if ([g.qso valueForField:rst] == adif::defaultReport(g.qsoMode))
                [g.qso setValue:adif::defaultReport(mode) forField:rst];
        g.qsoMode = mode;
    }

    c.fields = [g.qso values];
    for (auto &f : c.fields) {
        if (f.first == "CALL" || f.first == "CLASS" || f.first == "ARRL_SECT")
            for (char &ch : f.second) ch = (char)std::toupper((unsigned char)ch);
        while (!f.second.empty() && (f.second.back() == ' ' || f.second.back() == '\t')) f.second.pop_back();
        while (!f.second.empty() && (f.second.front() == ' ' || f.second.front() == '\t')) f.second.erase(0, 1);
    }
    c.rows.assign(c.fields.size(), {-1, std::string()});
    auto get = [&](const char *name) {
        for (const auto &f : c.fields)
            if (f.first == name) return f.second;
        return std::string();
    };
    auto mark = [&](const char *name, int severity, const std::string &message) {
        for (size_t i = 0; i < c.fields.size(); ++i)
            if (c.fields[i].first == name && c.rows[i].first < severity) c.rows[i] = {severity, message};
    };
    for (const char *req : {"CALL", "QSO_DATE", "TIME_ON", "MODE"})
        if (get(req).empty()) mark(req, 2, tr("Required")), c.missing.push_back(req);
    if (get("BAND").empty() && get("FREQ").empty()) {
        c.missing.push_back(tr("BAND or FREQ"));
        mark("BAND", 2, tr("BAND or FREQ is required"));
        mark("FREQ", 2, tr("BAND or FREQ is required"));
    }

    // Lint the record after this log's header, so USERDEF fields are known.
    std::string_view text = docText(h);
    std::string header;
    if (!doc.model.groups.empty() && doc.model.groups.front().header && doc.model.groups.front().markerE != adif::kNoPos)
        header = std::string(text.substr(0, doc.model.groups.front().markerE)) + "\n";
    adif::ContestSetup contestNow = contest::setup();
    bool fieldDay = contestNow.preset == adif::ContestPreset::FieldDay || contestNow.preset == adif::ContestPreset::WinterFieldDay;
    adif::FieldList lintFields = c.fields;
    // A word of the exchange that isn't one ADIF's field takes (DX for a section or state, KW for a
    // power): it goes into SRX_STRING only.
    std::vector<std::string> drops = adif::contestDrops(contestNow, c.fields);
    for (auto &f : lintFields)
        if (std::find(drops.begin(), drops.end(), f.first) != drops.end()) f.second.clear();
    adif::BuiltRecord br = adif::buildRecord(lintFields, adif::Layout::RecordPerLine, "\n", lengthUnit(), docUtf8(h));
    adif::LintOptions opt;
    opt.lengthUnit = lengthUnit();
    opt.utf8 = docUtf8(h);
    opt.today = adifhost::utcNow("%Y%m%d");
    opt.fileVersion = g.fileVersion;
    adif::LintResult r = adif::lint(header + br.text, opt);
    std::vector<std::string> recordProblems;
    for (const adif::Diagnostic &d : r.diagnostics) {
        if (d.start < header.size()) continue;
        size_t at = d.start - header.size();
        bool placed = false;
        for (size_t i = 0; i < br.ranges.size(); ++i) {
            if (br.ranges[i].first == adif::kNoPos || at < br.ranges[i].first || at >= br.ranges[i].second) continue;
            if (c.rows[i].first < (int)d.severity) c.rows[i] = {(int)d.severity, d.message};
            placed = true;
            break;
        }
        if (!placed && d.code != "minimum-fields") recordProblems.push_back(d.message);
    }

    std::string call = get("CALL");
    if (fieldDay) {
        std::string pc = adif::classProblem(contestNow.preset, get("CLASS")), ps = adif::sectionProblem(contestNow.preset, get("ARRL_SECT"));
        if (!pc.empty()) mark("CLASS", 1, pc);
        if (!ps.empty()) mark("ARRL_SECT", 1, ps);
    } else if (contestNow.preset == adif::ContestPreset::Defined) {  // the contest's exchange, row by row
        for (const std::string &row : adif::contestRows(contestNow))
            if (std::string p = adif::contestRowProblem(contestNow, row, get(row.c_str())); !p.empty()) mark(row.c_str(), 1, p);
    }
    if (contestNow.preset != adif::ContestPreset::None && !call.empty()) {
        adif::Record qso;
        qso.fields = c.fields;
        std::vector<int> dup = adif::contestDupes(text, doc.model, contestNow, qso);
        std::string cat = adif::modeCategory(get("MODE"));
        if (!dup.empty()) {
            c.duplicate = true;
            c.summary = trf("{call} is already in the contest on {band} {mode} (record {n}): {rule}.",
                            {{"call", call}, {"band", adif::effectiveBand(qso)}, {"mode", cat == "CW" ? "CW" : cat == "PH" ? tr("Phone") : tr("Digital")},
                             {"n", std::to_string(dup.back())}, {"rule", adif::dupeRuleText(contestNow)}});
            c.severity = 1;
        }
        std::string rule = adif::contestRuleProblem(contestNow, qso);
        if (!rule.empty()) {
            c.summary += (c.summary.empty() ? "" : "\n") + rule;
            c.severity = std::max(c.severity, 1);
        }
    } else if (!call.empty()) {
        adif::Record qso;
        qso.fields = c.fields;
        std::vector<int> same = adif::sameContactAs(text, doc.model, qso);
        if (!same.empty()) {
            c.duplicate = true;
            c.summary = trf("{call} is already in this log on {band} {mode} this UTC day (record {n}).",
                            {{"call", call}, {"band", get("BAND")}, {"mode", get("MODE")}, {"n", std::to_string(same.back())}});
            c.severity = 1;
        } else if (size_t n = adif::timesWorkedAs(text, doc.model, call)) {
            c.worked = trp("{n} time in this log on other bands, modes or days", "{n} times in this log on other bands, modes or days", (long long)n);
        }
    }
    if (!call.empty()) {
        std::string before = logtools::workedBefore(call);  // "K1ABC: 4 QSOs in 2 other logs; last ..."
        if (size_t colon = before.find(": "); colon != std::string::npos && colon < 20) before = before.substr(colon + 2);
        if (!before.empty()) c.worked += (c.worked.empty() ? "" : "; ") + before;
    }
    for (const std::string &p : recordProblems) {
        c.summary += (c.summary.empty() ? "" : "\n") + p;
        c.severity = std::max(c.severity, 1);
    }
    for (const auto &row : c.rows)
        if (row.first == 2) c.ok = false;
    return c;
}

// New QSO's spot boxes: what each can do for the QSO being entered (its fields, then the station's
// and those carried from the last record), or why it can't.
static void refreshSpotBoxes(const adif::FieldList &shown) {
    if (!g.qso) return;
    g.qsoSpotFields = shown;
    adif::FieldList fields = shown;
    for (const auto &f : station::stationFields()) fields.push_back(f);
    try {
        NppHandle h = currentScintilla();
        std::vector<std::string> names;
        for (const auto &f : shown) names.push_back(f.first);
        if (g.qsoCarryHidden)
            for (auto &f : adif::hiddenStationFields(docText(h), freshLint(h).model, names)) fields.push_back(std::move(f));
    } catch (...) {
    }
    logspot::Ready r = logspot::ready(fields, contest::setup().preset != adif::ContestPreset::None);
    [g.qso setSpotReady:r.cluster clusterTip:ADIFString(r.clusterTip) pota:r.pota potaTip:ADIFString(r.potaTip)];
    [g.qso setSpotClubsotaShown:r.clubsotaShown ready:r.clubsota tip:ADIFString(r.clubsotaTip)];
    [g.qso setSpotHrdlogShown:r.hrdlogShown ready:r.hrdlog tip:ADIFString(r.hrdlogTip)];
    [g.qso setSpotOpenHamClockShown:r.openhamclockShown ready:r.openhamclock tip:ADIFString(r.openhamclockTip)];
}

static void showLookupInfo();
static void updateQsoDetails();
static void updateAids(bool pause, bool logged);
static void aidPressed(NSString *action, NSInteger row);
static std::optional<adif::styles::OperatingStyle> aidsStyle();
// The last check of New QSO's values, for Operating Aids: whether it is a duplicate, what is missing.
static struct {
    bool duplicate = false;
    std::vector<std::string> missing;
} gQsoState;
// The lookup's last facts, for QSO Details.
static struct {
    std::string call, name, qth, state, country;
    std::vector<adif::LookupFact> facts;
} gDetailsLookup;

static void showQsoCheck(const QsoCheck &c) {
    [g.qso setRowStatus:c.rows];
    [g.qso setSummary:c.summary severity:c.severity];
    refreshSpotBoxes(c.fields);
    gQsoState = {c.duplicate, c.missing};
    if (c.worked != g.lookup.worked) {
        g.lookup.worked = c.worked;
        showLookupInfo();
    }
    updateAids(false, false);
}

static void scheduleQsoCheck() {
    if (g.qso) workspace::setQsoFields([g.qso values]);
    updateQsoDetails();
    int64_t mine = ++g.qsoToken;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (mine != g.qsoToken || !qsoVisible()) return;
        try {
            showQsoCheck(checkQso(currentScintilla()));
        } catch (...) {
        }
    });
}

static void logQso() {
    ++g.qsoToken;  // a check scheduled before the click must not overwrite this result
    try {
        NppHandle h = currentScintilla();
        if (sci(h, SCI_GETREADONLY)) {
            [g.qso setSummary:"This document is read-only." severity:2];
            NSBeep();
            return;
        }
        QsoCheck c = checkQso(h);
        showQsoCheck(c);
        if (!c.ok) {
            [g.qso setSummary:"Fix the fields marked in red, then log." severity:2];
            NSBeep();
            return;
        }
        std::string_view text = docText(h);
        bool blank = isBlank(text);
        adif::LintResult r = lintNow(h);  // a copy: the edit below changes the document
        if (!blank && r.model.fields.empty() && r.model.groups.empty()) {
            [g.qso setSummary:"This document is not an ADIF log. Open an .adi file, or start a new empty document." severity:2];
            NSBeep();
            return;
        }
        if (!r.model.groups.empty() && !r.model.groups.back().header && r.model.groups.back().markerB == adif::kNoPos) {
            [g.qso setSummary:"The log's last record has no <EOR>, so a new record would run into it. Add <EOR> first."
                     severity:2];
            NSBeep();
            return;
        }
        // Station details the window does not show, copied from the log's last record.
        std::vector<std::string> shown;
        for (const auto &f : c.fields) shown.push_back(f.first);
        adif::FieldList hidden;
        if (g.qsoCarryHidden) hidden = adif::hiddenStationFields(text, r.model, shown);
        // The station profile and activation win over the last record, for the fields not shown.
        for (const auto &f : station::stationFields())
            if (std::find(shown.begin(), shown.end(), f.first) == shown.end()) hidden = adif::overlay(hidden, {f});
        for (auto &f : hidden) c.fields.push_back(std::move(f));
        // A running contest's fields: CONTEST_ID, the exchanges, the serial number (for the fields not shown).
        adif::ContestSetup contestNow = contest::setup();
        if (contestNow.preset != adif::ContestPreset::None) {
            int serial = adif::contestSerial(contestNow) ? adif::nextSerial(text, r.model, adif::contestIdFor(contestNow)) : 0;
            adif::FieldList extra = adif::contestFields(contestNow, [g.qso values], serial);
            std::vector<std::string> drops = adif::contestDrops(contestNow, [g.qso values]);  // kept in SRX_STRING only
            c.fields.erase(std::remove_if(c.fields.begin(), c.fields.end(),
                                          [&](const auto &f) { return std::find(drops.begin(), drops.end(), f.first) != drops.end(); }),
                           c.fields.end());
            c.fields = adif::overlay(c.fields, extra);  // the contest's own values win over carried ones
        }
        std::string eol = eolString(h);
        adif::BuiltRecord br = adif::buildRecord(c.fields, adif::recordLayout(text, r.model), eol, lengthUnit(), docUtf8(h));
        adif::TextEdit edit;
        size_t start = 0;
        if (blank) {
            std::string headerText = adif::newLogHeader(ADIFLINT_VERSION, utcNow("%Y%m%d %H%M%S"), eol);
            edit = {0, text.size(), headerText + br.text};
            start = headerText.size();
        } else {
            edit = adif::appendRecord(text, r.model, br.text, eol, &start);
        }
        applyEdits(h, {edit});
        g.manualBuffers.insert(currentBuffer());
        const adif::LintResult &after = validateNow(h, g.autoValidate);
        sci(h, SCI_GOTOPOS, start);
        sci(h, SCI_SCROLLCARET);

        std::string call, mode;
        for (const auto &f : c.fields) {
            if (f.first == "CALL") call = f.second;
            if (f.first == "MODE") mode = f.second;
        }
        std::string done = trf("Logged {call} as record {n}.", {{"call", call}, {"n", std::to_string(adif::recordCount(after.model))}});
        if (c.severity == 1) done += " " + c.summary;
        // Ready for the next contact: carried fields keep their values.
        for (const adif::QsoField &q : g.qsoFields) {
            if (q.carry || q.name == "QSO_DATE" || q.name == "TIME_ON") continue;
            [g.qso setValue:(q.name == "RST_SENT" || q.name == "RST_RCVD") ? adif::defaultReport(mode) : std::string()
                   forField:q.name];
        }
        if (g.qso.useCurrentTime) [g.qso refreshTime];
        [g.qso setRowStatus:std::vector<std::pair<int, std::string>>(g.qsoFields.size(), {-1, std::string()})];
        [g.qso setSummary:done severity:c.severity == 1 ? 1 : -1];
        refreshQsoTarget();
        workspace::setStatus(done + "  ·  " + g.qsoTargetLine);
        [g.qso focusField:"CALL"];
        updateAids(true, true);
        for (const auto &f : c.fields)  // Chasing: on to the next opportunity
            if (f.first == "CALL") worldmap::qsoLogged(f.second);
        if (workspace::active()) {  // the new QSO chosen on the Map and in the Log Table
            worldmap::showRecord((int)adif::recordCount(after.model));
            logtools::showRecordInTable(start);
        }
        // Spot it, as its boxes say: the station worked on the DX cluster, yourself on pota.app when activating.
        [g.qso setSpotStatus:@""];
        logspot::Wanted wanted;
        wanted.cluster = g.qso.spotCluster && g.qso.spotClusterReady;
        wanted.pota = g.qso.spotPota && g.qso.spotPotaReady;
        wanted.clubsota = g.qso.spotClubsota && g.qso.spotClubsotaReady;
        wanted.hrdlog = g.qso.spotHrdlog && g.qso.spotHrdlogReady;
        wanted.openhamclock = g.qso.spotOpenHamClock && g.qso.spotOpenHamClockReady;
        logspot::afterLog(c.fields, contestNow.preset != adif::ContestPreset::None, wanted,
                          ^(const std::string &said) { [g.qso setSpotStatus:ADIFString(said)]; });
    } catch (...) {
    }
}

static void openQsoFields();
static void showQsoRows(NppHandle h, const adif::LintResult &r);
static void runLookup();
static void scheduleLookup();
static void refreshLookupAccounts(bool startWithDefault);

// (Re)build the New QSO rows from the field list (or the log's own fields).
// With keepValues, what the user has typed into fields that remain is kept.
static void loadQsoRows(NppHandle h, const adif::LintResult &r, bool keepValues, bool keepStation) {
    std::string_view text = docText(h);
    std::map<std::string, std::string> typed;
    if (keepValues && g.qso)
        for (const auto &v : [g.qso values])
            if (!v.second.empty() && (keepStation || !adif::isStationField(v.first))) typed[v.first] = v.second;
    g.qsoFields = g.qsoFieldList.empty()
                      ? adif::newQsoTemplate(text, r.model, utcNow("%Y%m%d"), utcNow("%H%M%S"))
                      : adif::newQsoTemplateFor(text, r.model, utcNow("%Y%m%d"), utcNow("%H%M%S"), g.qsoFieldList);
    for (adif::QsoField &q : g.qsoFields) {
        auto it = typed.find(q.name);
        if (it != typed.end() && q.name != "QSO_DATE" && q.name != "TIME_ON") q.value = it->second;
    }
    // A log that doesn't name your station yet: the callsign and grid from Settings (Your Station).
    std::vector<std::pair<std::string, std::string>> carried = adif::hiddenStationFields(text, r.model, {});
    for (const auto &mine : {std::pair<std::string, std::string>{"STATION_CALLSIGN", adifhost::setting("stationCall")},
                             std::pair<std::string, std::string>{"MY_GRIDSQUARE", adifhost::setting("stationGrid")}}) {
        const std::string &name = mine.first, &value = mine.second;
        if (value.empty() || std::any_of(carried.begin(), carried.end(), [&](const auto &c) { return c.first == name; })) continue;
        auto row = std::find_if(g.qsoFields.begin(), g.qsoFields.end(), [&](const adif::QsoField &q) { return q.name == name; });
        if (row != g.qsoFields.end()) {
            if (row->value.empty()) row->value = value;
        } else if (g.qsoFieldList.empty()) {
            g.qsoFields.push_back(adif::QsoField{name, value, true});
        }
    }
    // The chosen station profile and the running activation fill their rows (the others are
    // written at logging, see logQso).
    for (const auto &f : station::stationFields())
        for (adif::QsoField &q : g.qsoFields)
            if (q.name == f.first) q.value = f.second;
    // A running contest fills its rows; a contest just stopped leaves them empty, not carried.
    adif::ContestSetup cs = contest::setup();
    adif::FieldList contestValues = adif::contestFields(cs, {}, 0);
    bool stopped = adifhost::setting("contestStopped") == "1";
    if (stopped) adifhost::setSetting("contestStopped", "");
    for (adif::QsoField &q : g.qsoFields) {
        for (const auto &f : contestValues)
            if (q.name == f.first) q.value = f.second;
        if (stopped && (q.name == "CONTEST_ID" || q.name == "STX_STRING" || q.name == "SRX_STRING" || q.name == "STX" || q.name == "SRX" ||
                        q.name == "CLASS" || q.name == "ARRL_SECT"))
            q.value.clear();
    }
    // A running contest asks for the other station's exchange.
    for (const std::string &name : adif::contestRows(cs))
        if (std::none_of(g.qsoFields.begin(), g.qsoFields.end(), [&](const adif::QsoField &q) { return q.name == name; })) {
            auto it = typed.find(name);
            g.qsoFields.push_back(adif::QsoField{name, keepValues && it != typed.end() ? it->second : std::string(), false});
        }
    showQsoRows(h, r);
}

// Give the New QSO window one row per g.qsoFields entry.
static void showQsoRows(NppHandle h, const adif::LintResult &r) {
    std::string_view text = docText(h);
    std::string mode;
    for (const adif::QsoField &q : g.qsoFields)
        if (q.name == "MODE") mode = q.value;
    auto lookup = [&](std::string_view k) { return k == "MODE" ? mode : std::string(); };
    int timeDigits = 6;
    std::vector<ADIFQsoRow> rows;
    std::vector<std::string> shown;
    for (const adif::QsoField &q : g.qsoFields) {
        ADIFQsoRow row;
        row.name = q.name;
        row.value = q.value;
        row.description = adif::describeField(r.model, q.name);
        row.choices = adif::valueChoicesWith(r.model, q.name, lookup);
        if (q.name == "POTA_REF" || q.name == "MY_POTA_REF") row.suggest = ^(NSString *part) { return ADIFParkSuggestions(part); };  // a park by name
        row.required = adif::isRequiredQsoField(q.name);
        if (q.name == "TIME_ON") timeDigits = q.value.size() == 4 ? 4 : 6;
        shown.push_back(q.name);
        rows.push_back(std::move(row));
    }
    if (!g.qso) {
        g.qso = [[ADIFNewQsoPanel alloc] init];
        g.qso.onChange = ^{
            workspace::setQsoFields([g.qso values]);
            scheduleQsoCheck();
            scheduleLookup();
        };
        g.qso.onLookupChanged = ^(NSInteger source) {
            static const char *const kNames[] = {"off", "country", "qrz", "hamqth"};
            adifhost::setSetting("qsoLookup", kNames[std::clamp<NSInteger>(source, 0, 3)]);
            g.lookup.call.clear();  // look the current call up again
            runLookup();
        };
        g.qso.onEditLookupSettings = ^(NSInteger source) {
            openSettings(source == 2 ? ADIFSourceQRZ : source == 3 ? ADIFSourceHamQTH : source == 1 ? -3 : -1);
        };
        {
            std::string s = adifhost::setting("qsoLookup");
            g.qso.lookupSource = s == "off" ? 0 : s == "qrz" ? 2 : s == "hamqth" ? 3 : 1;  // country data by default
            refreshLookupAccounts(true);
        }
        g.qso.onLog = ^{ logQso(); };
        [[NSNotificationCenter defaultCenter] addObserverForName:NSWindowWillCloseNotification  // closed (or its frame): the Map's button follows
                                                          object:g.qso.window
                                                           queue:nil
                                                      usingBlock:^(NSNotification *) { ADIFPanelShownChanged(); }];
        [[NSNotificationCenter defaultCenter] addObserverForName:ADIFOperatingStyleChangedNotification
                                                          object:nil
                                                           queue:nil
                                                      usingBlock:^(NSNotification *) { updateAids(true, false); }];
        [[NSNotificationCenter defaultCenter] addObserverForName:ADIFOpportunitiesChangedNotification  // Chasing's aids follow the spots
                                                          object:nil
                                                           queue:nil
                                                      usingBlock:^(NSNotification *) {
                                                          if (aidsStyle() == adif::styles::OperatingStyle::Chasing) updateAids(false, false);
                                                      }];
        [[NSNotificationCenter defaultCenter] addObserverForName:ADIFOfflineChangedNotification  // Portable says so
                                                          object:nil
                                                           queue:nil
                                                      usingBlock:^(NSNotification *) { updateAids(false, false); }];
        g.qso.onStationChosen = ^(NSInteger index) {
            if (index >= 0) {
                station::chooseProfile(index);
                return;
            }
            station::cmdStationProfiles();  // "Edit Profiles...": the popup goes back to the profile in use
            NSMutableArray *names = [NSMutableArray array];
            for (const adif::StationProfile &p : station::profiles()) [names addObject:@(p.name.c_str())];
            [g.qso setStations:names selected:station::chosenProfile()];
        };
        g.qso.onCustomize = ^{ openQsoFields(); };
        g.qso.onSpots = ^{ logtools::cmdPotaSpots(); };
        g.qso.onContest = ^{ contest::cmdContest(); };
        logspot::Wanted spotWanted = logspot::wanted();
        g.qso.spotCluster = spotWanted.cluster;
        g.qso.spotPota = spotWanted.pota;
        g.qso.spotClubsota = spotWanted.clubsota;
        g.qso.spotHrdlog = spotWanted.hrdlog;
        g.qso.spotOpenHamClock = spotWanted.openhamclock;
        g.qso.onSpotChanged = ^{
            logspot::Wanted w;
            w.cluster = g.qso.spotCluster, w.pota = g.qso.spotPota, w.clubsota = g.qso.spotClubsota;
            w.hrdlog = g.qso.spotHrdlog, w.openhamclock = g.qso.spotOpenHamClock;
            logspot::setWanted(w);
        };
        // The cluster connecting or dropping changes what its box can do.
        [[NSNotificationCenter defaultCenter] addObserverForName:ADIFSpotsChangedNotification
                                                          object:nil
                                                           queue:nil
                                                      usingBlock:^(NSNotification *) { refreshSpotBoxes(g.qsoSpotFields); }];
        // An account set up, removed or switched shows or hides its box (ClubsOTA, HRDLog.net, OpenHamClock).
        [[NSNotificationCenter defaultCenter] addObserverForName:ADIFAccountsChangedNotification
                                                          object:nil
                                                           queue:nil
                                                      usingBlock:^(NSNotification *) { refreshSpotBoxes(g.qsoSpotFields); }];
    }
    g.qso.timeDigits = timeDigits;
    g.qsoMode = mode;
    [g.qso setRows:rows];
    // Say which station details will be written without being shown.
    std::string note, fromStation;
    adif::FieldList mine = station::stationFields();
    for (const auto &f : mine)
        if (std::find(shown.begin(), shown.end(), f.first) == shown.end())
            fromStation += (fromStation.empty() ? "" : ", ") + f.first + " " + f.second;
    if (g.qsoCarryHidden)
        for (const auto &f : adif::hiddenStationFields(text, r.model, shown))
            if (std::none_of(mine.begin(), mine.end(), [&](const auto &m) { return m.first == f.first; }))
                note += (note.empty() ? "" : ", ") + f.first + " " + f.second;
    if (!note.empty()) note = trf("Also written, from the last record: {fields}", {{"fields", note}});
    if (!fromStation.empty())
        note = trf("Also written, from the {station}: {fields}", {{"station", station::stationLabel()}, {"fields", fromStation}}) +
               (note.empty() ? "" : ". " + note);
    [g.qso setNote:@(note.c_str())];
    // The station's key fields beside its popup: the window's, else the profile's or activation's,
    // else the last record's.
    {
        adif::FieldList carried = adif::hiddenStationFields(text, r.model, {});
        auto effective = [&](const char *name) -> std::string {
            for (const adif::QsoField &q : g.qsoFields)
                if (q.name == name && !q.value.empty()) return q.value;
            for (const auto &f : mine)
                if (f.first == name && !f.second.empty()) return f.second;
            if (g.qsoCarryHidden)
                for (const auto &f : carried)
                    if (f.first == name && !f.second.empty()) return f.second;
            return "";
        };
        std::vector<std::string> parts;
        for (const char *f : {"STATION_CALLSIGN", "MY_GRIDSQUARE"})
            if (std::string v = effective(f); !v.empty()) parts.push_back(v);
        if (std::string w = effective("TX_PWR"); !w.empty()) parts.push_back(w + " W");
        if (std::string rig = effective("MY_RIG"); !rig.empty()) parts.push_back(rig);
        std::string park = effective("MY_POTA_REF");
        std::string sig = effective("MY_SIG");
        for (char &c : sig) c = (char)std::toupper((unsigned char)c);
        if (park.empty() && sig == "POTA") park = effective("MY_SIG_INFO");
        if (!park.empty()) parts.push_back(park);
        std::string line;
        for (const std::string &p : parts) line += (line.empty() ? "" : " \u00B7 ") + p;
        [g.qso setStationSummary:ADIFString(line.empty() ? tr("nothing set yet: Settings, Your Station, or a profile") : line)];
    }
    std::vector<adif::StationProfile> profiles = station::profiles();
    NSMutableArray *names = [NSMutableArray array];
    for (const adif::StationProfile &p : profiles) [names addObject:@(p.name.c_str())];
    [g.qso setStations:names selected:station::chosenProfile()];
}

static void openQsoFields() {
    try {
        NppHandle h = currentScintilla();
        const adif::LintResult &r = freshLint(h);
        if (!g.qsoFieldsPanel) {
            g.qsoFieldsPanel = [[ADIFQsoFieldsPanel alloc] init];
            g.qsoFieldsPanel.onSave = ^(const std::vector<std::string> &fields, BOOL automatic, BOOL carryHidden) {
                g.qsoFieldList = automatic ? std::vector<std::string>() : fields;
                g.qsoCarryHidden = carryHidden;
                saveSettings();
                try {
                    NppHandle hh = currentScintilla();
                    loadQsoRows(hh, freshLint(hh), true);
                    scheduleQsoCheck();
                } catch (...) {
                }
            };
        }
        std::vector<std::string> current;
        for (const adif::QsoField &q : g.qsoFields) current.push_back(q.name);
        std::vector<ADIFFieldChoice> choices;
        std::set<std::string> listed;
        auto addChoice = [&](const std::string &n) {
            if (n == "EOR" || !listed.insert(n).second) return;
            adif::FieldInfo fi = adif::fieldInfo(r.model, n);
            choices.push_back({fi.name, fi.type, fi.brief, fi.details, fi.hasValues});
        };
        for (const std::string &n : adif::fieldNameChoices(r.model, false)) addChoice(n);
        for (const std::string &n : current) addChoice(n);  // e.g. a field already in the list
        [g.qsoFieldsPanel showFields:current carryHidden:g.qsoCarryHidden choices:choices];
    } catch (...) {
    }
}

static bool qsoHasField(const char *name) {
    for (const adif::QsoField &q : g.qsoFields)
        if (q.name == name) return true;
    return false;
}

// ── New QSO: call lookup, distance, hunting history ─────────────────────────

static std::string qsoValue(const char *name) {
    std::string v = [g.qso valueForField:name];
    while (!v.empty() && (v.back() == ' ' || v.back() == '\t')) v.pop_back();
    while (!v.empty() && (v.front() == ' ' || v.front() == '\t')) v.erase(0, 1);
    return v;
}

// Fill a shown, still empty field, remembering it so a new call can take it back.
static void lookupFill(const std::string &name, const std::string &value) {
    if (value.empty() || ![g.qso hasField:name] || !qsoValue(name.c_str()).empty()) return;
    [g.qso setValue:value forField:name];
    g.lookup.filled[name] = value;
}

static std::string myGrid() {
    std::string grid = qsoValue("MY_GRIDSQUARE");
    if (!grid.empty()) return grid;
    try {
        NppHandle h = currentScintilla();
        for (const auto &f : adif::hiddenStationFields(docText(h), freshLint(h).model, {}))
            if (f.first == "MY_GRIDSQUARE") return f.second;
    } catch (...) {
    }
    return adifhost::setting("stationGrid");  // Settings: Your Station
}

// The line under Look up: what was found, the distance, and what the logs say about the park.
// New QSO's facts about the station: what the lookup and the window say (its operator, country,
// grid, distance and bearings, local time), then LoTW, your QSOs with it, and its parks.
static void showLookupInfo() {
    if (!g.qso) return;
    std::string call = qsoValue("CALL");
    bool lookingUp = g.qso.lookupSource > 0;
    auto known = [](const char *f) {  // the window's, else the callbook's
        std::string v = qsoValue(f);
        return !v.empty() ? v : g.lookup.callbook.count(f) ? g.lookup.callbook[f] : std::string();
    };
    adif::LookupSubject s;
    s.call = call;
    s.name = known("NAME"), s.qth = known("QTH"), s.state = known("STATE");
    s.grid = qsoValue("GRIDSQUARE");
    if (s.grid.empty() && g.lookup.callbook.count("GRIDSQUARE")) s.grid = g.lookup.callbook["GRIDSQUARE"], s.gridFromCallbook = true;
    s.away = g.lookup.away;
    adif::CountryInfo entity;
    if (lookingUp && !call.empty() && !ADIFCountries().empty() && ADIFCountries().lookup(call, &entity)) s.entity = &entity;
    if (s.entity) s.country = adif::countryFields(ADIFCountries(), call)["COUNTRY"];  // ADIF's name for it
    s.myGrid = myGrid();
    s.miles = adifhost::setting("mapListUnits") == "mi";
    s.now = (long long)time(nullptr);
    std::vector<adif::LookupFact> facts = adif::lookupFacts(s);
    if (std::string lotw = ADIFLotwNote(call); !lotw.empty()) facts.push_back({tr("QSL"), lotw, ""});  // "LoTW user (last upload ...)"
    if (!g.lookup.worked.empty()) facts.push_back({tr("Worked before"), g.lookup.worked, ""});
    for (const char *f : {"SIG_INFO", "POTA_REF", "WWFF_REF", "SOTA_REF"}) {
        std::string refs = qsoValue(f);
        size_t start = 0;
        while (start < refs.size()) {
            size_t comma = refs.find(',', start);
            std::string ref = refs.substr(start, comma == std::string::npos ? std::string::npos : comma - start);
            start = comma == std::string::npos ? refs.size() : comma + 1;
            if (adif::isPotaRef(ref) || adif::isAdifWwffRef(ref) || adif::isAdifSotaRef(ref)) {
                std::string line = logtools::referenceLine(ref);
                if (std::none_of(facts.begin(), facts.end(), [&](const adif::LookupFact &x) { return x.value == line; }))
                    facts.push_back({tr("Reference"), line, ""});
            }
        }
    }
    // DISTANCE, when the window asks for it and you haven't typed one.
    std::string km = adif::gridDistanceKm(s.myGrid, s.grid);
    if (!km.empty() && [g.qso hasField:"DISTANCE"] && (qsoValue("DISTANCE").empty() || g.lookup.filled.count("DISTANCE"))) {
        [g.qso setValue:km forField:"DISTANCE"];
        g.lookup.filled["DISTANCE"] = km;
    }
    NSMutableArray *rows = [NSMutableArray array];
    for (const adif::LookupFact &f : facts) [rows addObject:@[ ADIFString(f.label), ADIFString(f.value), ADIFString(f.tip) ]];
    [g.qso setLookupFacts:rows message:ADIFString(g.lookup.message) severity:-1];
    gDetailsLookup = {call, s.name, s.qth, s.state, s.country.empty() && s.entity ? s.entity->name : s.country, facts};
    workspace::setLookupGrid(call, s.gridFromCallbook ? s.grid : "");
    updateQsoDetails();
    updateAids(true, false);  // the lookup filled what it could: a natural pause
}

// QSO Details (the Operating Console): who New QSO's call is and where, why the contact is worth
// having (adif::contactInterest, against this log, as the Map's selected panel says it for a spot),
// the lookup's facts, this QSO, and your QSOs with the call. Worked out only while it is open.
static void updateQsoDetails() {
    if (!g.qso || !workspace::qsoDetailsShown()) return;
    workspace::QsoDetails d;
    std::string call = qsoValue("CALL");
    for (char &c : call) c = (char)std::toupper((unsigned char)c);
    if (call.empty()) return workspace::setQsoDetails(d);
    d.call = call;
    bool looked = gDetailsLookup.call == call;  // the lookup's facts are for this call
    std::string name = qsoValue("NAME"), qth = qsoValue("QTH"), state = qsoValue("STATE");
    if (looked) {
        if (name.empty()) name = gDetailsLookup.name;
        if (qth.empty()) qth = gDetailsLookup.qth;
        if (state.empty()) state = gDetailsLookup.state;
    }
    d.who = name;
    for (const std::string &part : {qth, state, looked ? gDetailsLookup.country : std::string()})
        if (!part.empty()) d.where += (d.where.empty() ? "" : " \u00B7 ") + part;
    if (looked)
        for (const adif::LookupFact &f : gDetailsLookup.facts)
            if (f.label != tr("Operator")) d.facts.push_back({f.label, f.value});  // the operator is the heading

    // The log: its QSOs, and what has been worked (kept until the log changes).
    static struct {
        intptr_t buffer = 0;
        uint64_t edit = UINT64_MAX;
        std::vector<adif::MapQso> qsos;
        adif::WorkedIndex worked;
    } log;
    try {
        NppHandle h = currentScintilla();
        if (log.buffer != currentBuffer() || log.edit != g.editCount) {
            const adif::LintResult &r = freshLint(h);
            adif::MapContext context;
            context.countries = &ADIFCountries();
            context.parks = &ADIFPotaParks();
            log.qsos = adif::mapData(docText(h), r.model, adif::MapFilter(), context).qsos;
            log.worked = adif::workedIndex(log.qsos, &ADIFCountries());
            log.buffer = currentBuffer(), log.edit = g.editCount;
        }
    } catch (...) {
    }
    adif::ContactSubject c;
    c.call = call, c.band = qsoValue("BAND"), c.mode = qsoValue("MODE");
    c.date8 = qsoValue("QSO_DATE");
    if (c.date8.empty() || g.qso.useCurrentTime) c.date8 = adifhost::utcNow("%Y%m%d");
    std::string refs = qsoValue("POTA_REF"), sig = qsoValue("SIG");
    c.program = !refs.empty() ? "POTA" : sig;
    if (refs.empty()) refs = qsoValue("SIG_INFO");
    for (size_t start = 0; start < refs.size();) {
        size_t comma = refs.find(',', start);
        std::string ref = refs.substr(start, comma == std::string::npos ? std::string::npos : comma - start);
        ref.erase(0, ref.find_first_not_of(' '));
        if (!ref.empty()) c.refs.push_back(ref);
        start = comma == std::string::npos ? refs.size() : comma + 1;
    }
    if (c.program.empty() && !c.refs.empty() && adif::isPotaRef(c.refs[0])) c.program = "POTA";
    c.activating = adifhost::setting("activationActive") == "1";
    for (const adif::Interest &i : adif::contactInterest(log.worked, log.qsos, c, &ADIFCountries(), adif::watchList(adifhost::setting("mapWatch"))))
        d.why.push_back({(int)i.kind, i.text});

    // This QSO, as it will be logged.
    std::string freq = qsoValue("FREQ"), rstS = qsoValue("RST_SENT"), rstR = qsoValue("RST_RCVD");
    for (const std::string &part : {c.band, freq.empty() ? std::string() : freq + " MHz", c.mode})
        if (!part.empty()) d.qso += (d.qso.empty() ? "" : " \u00B7 ") + part;
    if (!rstS.empty() || !rstR.empty())
        d.qso += (d.qso.empty() ? "" : " \u00B7 ") + trf("{sent} sent, {rcvd} received", {{"sent", rstS.empty() ? "-" : rstS}, {"rcvd", rstR.empty() ? "-" : rstR}});

    // Your QSOs with the call, newest first.
    std::string key = adif::lookupCall(call);
    std::vector<const adif::MapQso *> mine;
    for (const adif::MapQso &q : log.qsos)
        if (adif::lookupCall(q.call) == key) mine.push_back(&q);
    std::stable_sort(mine.begin(), mine.end(), [](const adif::MapQso *a, const adif::MapQso *b) { return a->date8 + a->time > b->date8 + b->time; });
    for (size_t i = 0; i < mine.size() && i < 6; ++i)
        d.history.push_back(mine[i]->date + "  " + mine[i]->time + "  " + mine[i]->band + "  " + mine[i]->mode + (mine[i]->confirmed ? "  \u2713" : ""));
    if (mine.size() > 6) d.history.push_back(trf("and {n} more", {{"n", std::to_string(mine.size() - 6)}}));
    workspace::setQsoDetails(d);
}

static void runLookup() {
    if (!qsoVisible()) return;
    std::string call = qsoValue("CALL");
    for (char &c : call) c = (char)std::toupper((unsigned char)c);
    if (call == g.lookup.call) {
        showLookupInfo();
        return;
    }
    // A new call: take back what the last lookup filled, if you haven't changed it.
    for (const auto &f : g.lookup.filled)
        if (qsoValue(f.first.c_str()) == f.second) [g.qso setValue:"" forField:f.first];
    g.lookup.filled.clear();
    g.lookup.callbook.clear();
    g.lookup.service.clear();
    g.lookup.message.clear();
    g.lookup.away = false;
    g.lookup.call = call;
    NSInteger source = g.qso.lookupSource;
    if (call.empty() || source == 0) {
        showLookupInfo();
        return;
    }
    adif::FieldMap country = adif::countryFields(ADIFCountries(), call);
    for (const char *f : {"DXCC", "COUNTRY", "CQZ", "ITUZ", "CONT"})
        if (country.count(f)) lookupFill(f, country[f]);
    showLookupInfo();
    scheduleQsoCheck();
    if (source < 2) return;
    ADIFSource src = source == 2 ? ADIFSourceQRZ : ADIFSourceHamQTH;
    if (!ADIFSavedAccount(src) || !ADIFHasSecret(src)) {
        g.lookup.message = trf("No {service} account: add one in Settings", {{"service", ADIFSourceName(src).UTF8String}});
        showLookupInfo();
        return;
    }
    if (!g.lookup.client || g.lookup.clientSource != source) {
        g.lookup.client = [[ADIFCallbookClient alloc] initWithSource:src agent:@"ADIFLint-" ADIFLINT_VERSION];
        g.lookup.clientSource = source;
    }
    std::string base = adif::lookupCall(call);
    [g.lookup.client lookup:@(base.c_str())
                 completion:^(BOOL found, const std::map<std::string, std::string> &raw, NSString *error, BOOL fatal) {
                     if (!qsoVisible() || g.lookup.call != call) return;
                     std::string name = ADIFSourceName(src).UTF8String;
                     if (!found) {
                         g.lookup.message = name + ": " + (error ? std::string(error.UTF8String) : trf("{call} not found", {{"call", base}}));
                         if (fatal) g.lookup.client = nil;  // sign in again next time
                         showLookupInfo();
                         return;
                     }
                     adif::FieldMap f = src == ADIFSourceQRZ ? adif::mapQrz(raw) : adif::mapHamQth(raw);
                     // A callbook gives the station's home: not where a portable or park station is.
                     bool away = adif::isPortableCall(call);
                     for (const char *ref : {"SIG_INFO", "POTA_REF", "SOTA_REF", "WWFF_REF"}) away |= !qsoValue(ref).empty();
                     for (const char *k : {"NAME", "QTH", "STATE", "CNTY", "GRIDSQUARE", "COUNTRY", "DXCC", "CQZ", "ITUZ", "CONT",
                                           "IOTA", "LAT", "LON"})
                         if (f.count(k) && !(away && adif::isLocationField(k))) lookupFill(k, f[k]);
                     if (away)
                         for (const char *k : {"GRIDSQUARE", "STATE", "CNTY", "QTH", "LAT", "LON"}) f.erase(k);
                     g.lookup.callbook = f;
                     g.lookup.service = name;
                     g.lookup.away = away;
                     showLookupInfo();
                     scheduleQsoCheck();
                 }];
}

// ── Operating Aids (adif_aids.h, adif_scripts.h): each operating style's facts, your QSOs with the
// call before, the scripts for the mode, and suggestions ──

namespace aids = adif::aids;
namespace sc = adif::scripts;

// An earlier QSO with the call, as Before lists it.
struct AidsEarlierQso {
    std::string when, band, mode, name, qth, sent, rcvd, notes;
};

static struct {
    bool hidden = false;  // Hide: until ADIF Lint starts again
    size_t skip = 0;      // Skip pressed since the suggestions were chosen afresh
    std::string call;     // the call they are for
    bool chosen = false;  // chosen at least once
    std::vector<aids::Suggestion> shown;
    size_t facts = 0;                      // the rows before the suggestions
    std::vector<std::string> scriptIds;    // by row: a script's id ("" for the other rows), for its Dismiss
    // The earlier QSOs with the call in this log: how many, the last, their notes, the newest few.
    std::string earlierFor;
    uint64_t earlierEdit = 0;
    intptr_t earlierBuffer = 0;
    size_t earlier = 0;
    std::string earlierNotes, lastQso;
    std::vector<AidsEarlierQso> history;  // newest first
    // The log's uploads: the services it uses, and the QSOs not yet uploaded to them.
    uint64_t syncEdit = 0;
    intptr_t syncBuffer = 0;
    std::vector<std::string> services;
    size_t waiting = 0;
} gAids;

// A setting's comma-separated words.
static std::vector<std::string> aidsList(const std::string &v) {
    std::vector<std::string> out;
    std::stringstream in(v);
    for (std::string t; std::getline(in, t, ',');)
        if (!t.empty()) out.push_back(t);
    return out;
}

static std::optional<adif::styles::OperatingStyle> aidsStyle() {
    return adif::styles::parse(adifhost::setting("mapOperatingStyle"));  // every style has its aids
}
// Each style's own choices: "aidsLevelSocial", "aidsTimingPortable", "aidsTopicsOffSocial", "aidsHistoryContest".
static std::string aidsKey(const char *what, adif::styles::OperatingStyle s) {
    std::string id(adif::styles::id(s));
    id[0] = (char)std::toupper((unsigned char)id[0]);
    return std::string("aids") + what + id;
}
static std::set<std::string> aidsTopicsOff(adif::styles::OperatingStyle s) {
    std::set<std::string> off;
    std::string v = adifhost::setting(aidsKey("TopicsOff", s));
    if (v.empty()) {  // as at first: age and career off
        for (int i = 0; i < aids::kCategoryCount; ++i)
            if (!aids::onAtFirst((aids::Category)i)) off.insert(std::string(aids::categoryId((aids::Category)i)));
    } else if (v != "-") {
        for (const std::string &t : aidsList(v)) off.insert(t);
    }
    return off;
}
static void saveTopicsOff(adif::styles::OperatingStyle s, const std::set<std::string> &off) {
    std::string v;
    for (const std::string &t : off) v += (v.empty() ? "" : ",") + t;
    adifhost::setSetting(aidsKey("TopicsOff", s), v.empty() ? "-" : v);
}
static std::set<std::string> aidsDismissed() {
    std::set<std::string> out;
    for (const std::string &t : aidsList(adifhost::setting("aidsDismissed"))) out.insert(t);
    return out;
}

// A choice kept as one of its ids: its index, or `otherwise` when unset or not one.
static int aidsChoice(const std::string &key, const std::vector<const char *> &ids, int otherwise) {
    std::string v = adifhost::setting(key);
    for (size_t i = 0; i < ids.size(); ++i)
        if (v == ids[i]) return (int)i;
    return otherwise;
}
static const std::vector<const char *> kAidsSizes = {"small", "medium", "large"}, kAidsLayouts = {"list", "cards", "minimal"},
                                       kAidsFonts = {"system", "rounded", "monospaced", "serif"},
                                       kAidsColours = {"plain", "style", "accent", "green", "amber", "blue"};
// How many earlier QSOs Before lists: none, the last, three, ten. At first three for Social and
// Chasing, the last one for Portable and Contest (brief).
static const std::vector<const char *> kAidsHistory = {"0", "1", "3", "10"};
static size_t aidsHistoryCount(adif::styles::OperatingStyle s) {
    int otherwise = s == adif::styles::OperatingStyle::Social || s == adif::styles::OperatingStyle::Chasing ? 2 : 1;
    return (size_t)std::atoi(kAidsHistory[(size_t)aidsChoice(aidsKey("History", s), kAidsHistory, otherwise)]);
}

static NSColor *aidsRgb(int hex) {
    return [NSColor colorWithSRGBRed:((hex >> 16) & 255) / 255.0 green:((hex >> 8) & 255) / 255.0 blue:(hex & 255) / 255.0 alpha:1];
}
// The aids' tint: none (plain grey), the style's own colour, the system accent, or the Clocks' green, amber or blue.
static NSColor *aidsTint(adif::styles::OperatingStyle s) {
    switch (aidsChoice("aidsColour", kAidsColours, 0)) {
        case 1: return theme::styleAccent((int)s);
        case 2: return NSColor.controlAccentColor;
        case 3: return aidsRgb(0x4BE07A);
        case 4: return aidsRgb(0xFFB938);
        case 5: return aidsRgb(0x5CC8F5);
    }
    return nil;
}

// The earlier QSOs with the call in this log (worked out again when the log changes).
static void aidsEarlier(NppHandle h, const std::string &call) {
    if (call == gAids.earlierFor && g.editCount == gAids.earlierEdit && currentBuffer() == gAids.earlierBuffer) return;
    gAids.earlierFor = call, gAids.earlierEdit = g.editCount, gAids.earlierBuffer = currentBuffer();
    gAids.earlier = 0, gAids.earlierNotes.clear(), gAids.lastQso.clear(), gAids.history.clear();
    if (call.empty()) return;
    std::string me = adif::lookupCall(call), lastWhen;
    for (const adif::Record &rec : adif::records(docText(h), freshLint(h).model)) {
        if (adif::lookupCall(rec.get("CALL")) != me) continue;
        ++gAids.earlier;
        AidsEarlierQso q;
        for (const char *f : {"NOTES", "COMMENT"})
            if (std::string n = rec.get(f); !n.empty()) {
                gAids.earlierNotes += (gAids.earlierNotes.empty() ? "" : "  ·  ") + n;
                q.notes += (q.notes.empty() ? "" : "  ·  ") + n;
            }
        std::string d = rec.get("QSO_DATE");
        if (d.size() == 8) d = d.substr(0, 4) + "-" + d.substr(4, 2) + "-" + d.substr(6, 2);
        q.when = d, q.band = rec.get("BAND"), q.mode = rec.get("MODE"), q.name = rec.get("NAME"), q.qth = rec.get("QTH");
        q.sent = rec.get("RST_SENT"), q.rcvd = rec.get("RST_RCVD");
        std::string when = rec.get("QSO_DATE") + rec.get("TIME_ON");
        if (when >= lastWhen) {
            lastWhen = when;
            gAids.lastQso = trf("{date} on {band} {mode}", {{"date", d}, {"band", q.band}, {"mode", q.mode}});
        }
        q.when = when.size() >= 8 ? d + (rec.get("TIME_ON").size() >= 4 ? " " + rec.get("TIME_ON").substr(0, 2) + ":" + rec.get("TIME_ON").substr(2, 2) : "") : d;
        gAids.history.push_back(std::move(q));
    }
    std::stable_sort(gAids.history.begin(), gAids.history.end(), [](const AidsEarlierQso &a, const AidsEarlierQso &b) { return a.when > b.when; });
}

// The upload services this log uses (any QSO uploaded to it), and the QSOs not yet uploaded to them.
static void aidsSync(NppHandle h) {
    if (g.editCount == gAids.syncEdit && currentBuffer() == gAids.syncBuffer && gAids.syncBuffer) return;
    gAids.syncEdit = g.editCount, gAids.syncBuffer = currentBuffer();
    gAids.services.clear(), gAids.waiting = 0;
    std::string_view text = docText(h);
    const adif::DocModel &m = freshLint(h).model;
    std::set<int> waiting;
    for (size_t k = 0; k < adif::kUploadServices; ++k) {
        adif::UploadService s = (adif::UploadService)k;
        std::vector<adif::UploadItem> items = adif::uploadItems(text, m, s);
        if (std::none_of(items.begin(), items.end(), [](const adif::UploadItem &i) { return i.done; })) continue;
        gAids.services.push_back(adif::uploadServiceName(s));
        for (const adif::UploadItem &i : items)
            if (adif::uploadWanted(i)) waiting.insert(i.group);
    }
    gAids.waiting = waiting.size();
}

// The field Note writes in: NOTES, else COMMENT; "" when New QSO asks for neither.
static std::string aidsNoteField() { return [g.qso hasField:"NOTES"] ? "NOTES" : [g.qso hasField:"COMMENT"] ? "COMMENT" : ""; }

// The mode group the scripts are for: the menu's choice, else New QSO's MODE and SUBMODE.
static std::optional<sc::ModeGroup> aidsModeGroup() {
    std::string chosen = adifhost::setting("aidsScriptsMode");
    if (std::optional<sc::ModeGroup> g0 = sc::parseModeGroup(chosen)) return g0;
    return g.qso ? sc::modeGroupOf(qsoValue("MODE"), qsoValue("SUBMODE")) : std::nullopt;
}

static NSMenu *aidsMenu(adif::styles::OperatingStyle style);

// ── Operating Aids as a panel of its own ──

@interface ADIFAidsPage : NSView  // the panel's page: the aids from the top
@end
@implementation ADIFAidsPage
- (BOOL)isFlipped { return YES; }
@end

static struct {
    ADIFDockPanel *window;
    ADIFAidsView *view;
    ADIFAidsPage *page;
    NSTextField *empty;  // why there are none: no style chosen, or New QSO not open
} gAidsPanel;

static void makeAidsPanel() {
    if (gAidsPanel.window) return;
    ADIFDockPanel *w = [[ADIFDockPanel alloc] initWithContentRect:NSMakeRect(0, 0, 360, 280)
                                                        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable
                                                          backing:NSBackingStoreBuffered
                                                            defer:YES];
    w.dockItem = kDockAids;
    w.title = T(@"Operating Aids");
    w.identifier = @"aids.window";
    w.releasedWhenClosed = NO;
    w.floatingPanel = YES;  // links to press, nothing to type: a panel (HIG)
    w.hidesOnDeactivate = YES;
    w.contentMinSize = NSMakeSize(280, 140);
    gAidsPanel.view = [[ADIFAidsView alloc] initWithPrefix:@"aids"];
    gAidsPanel.view.onAid = ^(NSString *action, NSInteger row) { aidPressed(action, row); };
    gAidsPanel.empty = [NSTextField wrappingLabelWithString:T(@"Operating Aids come with an operating style (Social, Chasing, Contest or Portable, in the "
                                                              @"Map's toolbar), for the contact in New QSO.")];
    gAidsPanel.empty.font = theme::small();
    gAidsPanel.empty.textColor = theme::faint();
    gAidsPanel.empty.identifier = @"aids.empty";
    NSStackView *page = [NSStackView stackViewWithViews:@[ gAidsPanel.empty, gAidsPanel.view ]];
    page.orientation = NSUserInterfaceLayoutOrientationVertical;
    page.alignment = NSLayoutAttributeLeading;
    page.spacing = 6;
    page.edgeInsets = NSEdgeInsetsMake(kADIFMargin, kADIFMargin, kADIFMargin, kADIFMargin);
    page.translatesAutoresizingMaskIntoConstraints = NO;
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    scroll.hasVerticalScroller = YES;
    scroll.autohidesScrollers = YES;
    scroll.drawsBackground = NO;
    ADIFAidsPage *doc = gAidsPanel.page = [[ADIFAidsPage alloc] initWithFrame:NSZeroRect];
    doc.translatesAutoresizingMaskIntoConstraints = NO;
    [doc addSubview:page];
    scroll.documentView = doc;
    NSClipView *clip = scroll.contentView;
    [NSLayoutConstraint activateConstraints:@[
        [doc.leadingAnchor constraintEqualToAnchor:clip.leadingAnchor], [doc.topAnchor constraintEqualToAnchor:clip.topAnchor],
        [doc.widthAnchor constraintEqualToAnchor:clip.widthAnchor],
        [page.topAnchor constraintEqualToAnchor:doc.topAnchor], [page.leadingAnchor constraintEqualToAnchor:doc.leadingAnchor],
        [page.trailingAnchor constraintEqualToAnchor:doc.trailingAnchor], [page.bottomAnchor constraintEqualToAnchor:doc.bottomAnchor],
        [gAidsPanel.view.widthAnchor constraintEqualToAnchor:page.widthAnchor constant:-2 * kADIFMargin],
        [gAidsPanel.empty.widthAnchor constraintEqualToAnchor:gAidsPanel.view.widthAnchor],
    ]];
    w.contentView = scroll;
    [w center];
    [[NSNotificationCenter defaultCenter] addObserverForName:NSWindowWillCloseNotification  // closed (or its frame): the Map's button follows
                                                      object:w
                                                       queue:nil
                                                  usingBlock:^(NSNotification *) { ADIFPanelShownChanged(); }];
    gAidsPanel.window = w;
}

// The aids in their panel (made when it first opens; kept up to date while it is closed), in the
// look the menu chose.
static void showAids(NSString *title, const std::vector<ADIFAidRow> &rows, NSMenu *menu, BOOL hidden,
                     std::optional<adif::styles::OperatingStyle> style = std::nullopt) {
    if (!gAidsPanel.view) return;
    ADIFAidsView *v = gAidsPanel.view;
    v.textSize = aidsChoice("aidsTextSize", kAidsSizes, 0);
    v.layoutStyle = aidsChoice("aidsLayout", kAidsLayouts, 0);
    v.fontFamily = aidsChoice("aidsFont", kAidsFonts, 0);
    v.tint = style ? aidsTint(*style) : nil;
    [v setTitle:title rows:rows menu:menu hidden:hidden];
    gAidsPanel.page.menu = menu;  // the page round the aids, and the panel below them (a click there reaches the scroll view)
    gAidsPanel.page.enclosingScrollView.menu = menu;
    gAidsPanel.empty.hidden = title != nil;
}

namespace adifhost {
bool aidsPanelShown() { return gAidsPanel.window && gAidsPanel.window.visible; }
void openAidsPanel() {
    makeAidsPanel();
    [gAidsPanel.window makeKeyAndOrderFront:nil];
    if (g.qso) updateAids(false, false);
    else showAids(nil, {}, nil, NO);  // no New QSO yet: why there are none
}
void closeAidsPanel() {
    if (aidsPanelShown()) [gAidsPanel.window performClose:nil];  // docked: its frame closes
}

// The scripts' variables now: New QSO's fields (the call's name and QTH from your last QSO with them
// when New QSO has none), your station's (New QSO's own, then the profile's and the activation's,
// then the log's last record's), the profile's Station Facts, and the running contest's exchange.
sc::Values scriptValues() {
    sc::Values v;
    auto upper = [](std::string s) {
        for (char &c : s) c = (char)std::toupper((unsigned char)c);
        return s;
    };
    adif::FieldList mine = station::stationFields(), carried;
    std::string_view text;
    try {
        if (g.qso) {
            NppHandle h = currentScintilla();
            text = docText(h);
            if (g.qsoCarryHidden) carried = adif::hiddenStationFields(text, freshLint(h).model, {});
        }
    } catch (...) {
    }
    auto station = [&](const char *name) -> std::string {
        if (g.qso)
            for (const adif::QsoField &q : g.qsoFields)
                if (q.name == name && !qsoValue(name).empty()) return qsoValue(name);
        for (const auto &f : mine)
            if (f.first == name && !f.second.empty()) return f.second;
        for (const auto &f : carried)
            if (f.first == name && !f.second.empty()) return f.second;
        return "";
    };
    if (g.qso) {
        v["CALL"] = upper(qsoValue("CALL"));
        for (const char *f : {"NAME", "QTH", "RST_SENT", "RST_RCVD", "BAND", "MODE", "FREQ"}) v[f] = qsoValue(f);
        if (v["CALL"] == gAids.earlierFor && !gAids.history.empty())
            for (const AidsEarlierQso &q : gAids.history) {  // the newest that has them
                if (v["NAME"].empty() && !q.name.empty()) v["NAME"] = q.name;
                if (v["QTH"].empty() && !q.qth.empty()) v["QTH"] = q.qth;
            }
    }
    std::string me = station("STATION_CALLSIGN");
    if (me.empty()) me = station("OPERATOR");
    if (me.empty()) me = adifhost::setting("stationCall");
    v["MYCALL"] = upper(me);
    std::string grid = station("MY_GRIDSQUARE");
    if (grid.empty()) grid = adifhost::setting("stationGrid");
    v["MYGRID"] = grid, v["MYGRID4"] = grid.substr(0, std::min<size_t>(4, grid.size()));
    v["MYSTATE"] = station("MY_STATE"), v["MYRIG"] = station("MY_RIG"), v["MYANT"] = station("MY_ANTENNA"), v["MYPWR"] = station("TX_PWR");
    std::string park = station("MY_POTA_REF");
    if (park.empty() && !station("MY_SIG").empty()) park = station("MY_SIG_INFO");
    if (park.empty()) park = station("MY_WWFF_REF");
    if (park.empty()) park = station("MY_SOTA_REF");
    v["MYPARK"] = park;
    // The chosen profile's Station Facts.
    adif::StationProfile profile;
    std::vector<adif::StationProfile> profiles = station::profiles();
    NSInteger chosen = station::chosenProfile();
    if (chosen > 0 && (size_t)chosen <= profiles.size()) profile = profiles[(size_t)chosen - 1];
    v["MYNAME"] = !profile.fact("NAME").empty() ? profile.fact("NAME") : station("MY_NAME");
    v["MYQTH"] = !profile.fact("QTH").empty() ? profile.fact("QTH") : station("MY_CITY");
    v["MYLICENSED"] = profile.fact("LICENSED"), v["MYAGE"] = profile.fact("AGE"), v["MYWX"] = profile.fact("WEATHER");
    v["MYCLUB"] = profile.fact("CLUB"), v["MYABOUT"] = profile.fact("ABOUT");
    if (!v["CALL"].empty()) v["CALL_PHONETIC"] = sc::phonetic(v["CALL"]);
    if (!v["MYCALL"].empty()) v["MYCALL_PHONETIC"] = sc::phonetic(v["MYCALL"]);
    // The running contest: the report when its exchange has one, the next serial, the rest (twice, for keyboard contests).
    adif::ContestSetup cs = contest::setup();
    if (cs.preset != adif::ContestPreset::None && g.qso) {
        v["CONTEST"] = adif::contestName(cs);
        int serial = 0;
        try {
            NppHandle h = currentScintilla();
            if (adif::contestSerial(cs)) serial = adif::nextSerial(docText(h), freshLint(h).model, adif::contestIdFor(cs));
        } catch (...) {
        }
        std::string rest;
        for (const auto &f : adif::contestFields(cs, [g.qso values], serial))
            if (f.first == "STX_STRING") rest = f.second;
        const adif::ContestDef *def = cs.preset == adif::ContestPreset::Defined ? adif::findContestDef(cs.contestId) : nullptr;
        bool report = cs.preset == adif::ContestPreset::Serial || (def && def->rst);
        std::string rst = report ? v["RST_SENT"] : "", number = serial > 0 ? std::to_string(serial) : "";
        auto join = [](std::initializer_list<std::string> parts) {
            std::string out;
            for (const std::string &p : parts)
                if (!p.empty()) out += (out.empty() ? "" : " ") + p;
            return out;
        };
        if (serial > 0) v["SERIAL"] = number;
        v["EXCH"] = join({rst, number, rest});
        v["EXCH_TWICE"] = join({rst, number, number, rest, rest});
    }
    return v;
}

void scriptsChanged() {
    if (g.qso) updateAids(false, false);
}
}  // namespace adifhost

// The aids as things are: the style's facts (Chasing's opportunities, Portable's state, the contest),
// your QSOs with the call before, the scripts for the mode, and the suggestions (afresh at a natural
// pause: a new call or the lookup's answer, a QSO logged; or only after each QSO; or only on Skip,
// as its timing says). `pause`: a natural pause now; `logged`: a QSO was just logged.
static void updateAids(bool pause, bool logged) {
    if (!g.qso) return;
    std::optional<adif::styles::OperatingStyle> style = aidsStyle();
    if (!style) return showAids(nil, {}, nil, NO);
    NSString *styleName = T(ADIFString(adif::styles::title(*style)));
    if (gAids.hidden) return showAids(TF(@"Operating Aids ({style}): hidden", @{@"style" : styleName}), {}, aidsMenu(*style), YES, style);
    aids::Level level = aids::parseLevel(adifhost::setting(aidsKey("Level", *style)));
    aids::Timing timing = aids::parseTiming(adifhost::setting(aidsKey("Timing", *style)));
    std::vector<ADIFAidRow> rows;
    std::vector<std::string> scriptIds;
    try {
        NppHandle h = currentScintilla();
        std::string call = qsoValue("CALL");
        for (char &c : call) c = (char)std::toupper((unsigned char)c);
        aidsEarlier(h, call);
        if (level != aids::Level::Off) {
            if (*style == adif::styles::OperatingStyle::Chasing) {  // the opportunities (adif_chase.h, ranked on the Map)
                if (adifhost::setting("aidsOpportunities") != "0")
                    for (const worldmap::ChaseLine &l : worldmap::chaseLines(call, qsoValue("FREQ"), qsoValue("MODE"))) {
                        ADIFAidRow r;
                        r.text = l.text, r.severity = l.severity, r.symbol = ADIFString(l.symbol), r.next = l.next;
                        rows.push_back(r);
                    }
                if (gQsoState.duplicate && !call.empty()) {
                    ADIFAidRow d;
                    d.text = trf("A duplicate: {call} is in the log today on this band and mode", {{"call", call}});
                    d.severity = 2, d.symbol = @"exclamationmark.triangle";
                    rows.insert(rows.begin(), d);
                }
            } else if (*style == adif::styles::OperatingStyle::Portable) {
                aidsSync(h);
                aids::PortableState ps;
                ps.activation = station::activationProgress(docText(h), freshLint(h).model);
                ps.callEntered = !call.empty();
                ps.duplicate = gQsoState.duplicate;
                ps.missing = gQsoState.missing;
                ps.saved = !sci(h, SCI_GETMODIFY);
                ps.offline = ADIFOffline();
                ps.services = gAids.services;
                ps.waiting = gAids.waiting;
                ps.spots = spotfeeds::wanted();
                static NSString *const kSymbols[] = {@"flag.checkered", @"checkmark.circle", @"doc.on.doc", @"internaldrive",
                                                     @"arrow.triangle.2.circlepath", @"wifi.slash", @"antenna.radiowaves.left.and.right"};
                for (const aids::Cue &c : aids::portableCues(ps)) {
                    ADIFAidRow r;
                    r.text = c.text, r.severity = c.severity, r.symbol = kSymbols[c.kind];
                    rows.push_back(r);
                }
            } else if (*style == adif::styles::OperatingStyle::Contest) {  // the contest, its exchange, a duplicate
                adif::ContestSetup cs = contest::setup();
                ADIFAidRow r;
                r.symbol = @"flag.checkered";
                if (cs.preset == adif::ContestPreset::None) {
                    r.text = tr("No contest is running: Contest... in New QSO chooses one, and its exchange");
                    r.severity = 1;
                    rows.push_back(r);
                } else {
                    r.text = contest::label();
                    rows.push_back(r);
                    std::string theirs;
                    for (const std::string &f : adif::contestRows(cs)) theirs += (theirs.empty() ? "" : ", ") + f;
                    if (!theirs.empty()) {
                        ADIFAidRow t;
                        t.symbol = @"arrow.down.circle";
                        t.text = trf("Copy their exchange: {fields}", {{"fields", theirs}});
                        rows.push_back(t);
                    }
                    if (!call.empty()) {
                        ADIFAidRow d;
                        d.symbol = gQsoState.duplicate ? @"exclamationmark.triangle" : @"checkmark.circle";
                        d.text = gQsoState.duplicate ? trf("A duplicate: {call} is in the log ({rule})", {{"call", call}, {"rule", adif::dupeRuleText(cs)}})
                                                     : trf("Not a duplicate ({rule})", {{"rule", adif::dupeRuleText(cs)}});
                        d.severity = gQsoState.duplicate ? 2 : 0;
                        rows.push_back(d);
                    }
                }
            }
            // Before: your QSOs with them in this log, the newest few, and what you noted.
            size_t history = aidsHistoryCount(*style);
            if (!call.empty() && history > 0) {
                ADIFAidRow r;
                r.symbol = gAids.earlier ? @"clock.arrow.circlepath" : @"sparkles";
                r.text = gAids.earlier ? trp("Before: {n} QSO with {call}, the last {last}", "Before: {n} QSOs with {call}, the last {last}",
                                             (long long)gAids.earlier, {{"call", call}, {"last", gAids.lastQso}})
                                       : trf("First QSO with {call} in this log", {{"call", call}});
                rows.push_back(r);
                for (size_t k = 0; k < gAids.history.size() && k < history; ++k) {
                    const AidsEarlierQso &q = gAids.history[k];
                    std::string line = q.when;
                    auto part = [&](const std::string &p) {
                        if (!p.empty()) line += "  ·  " + p;
                    };
                    part(q.band + (q.band.empty() || q.mode.empty() ? "" : " ") + q.mode);
                    part(q.name + (q.name.empty() || q.qth.empty() ? "" : ", ") + q.qth);
                    part(q.sent.empty() && q.rcvd.empty() ? "" : q.sent + "/" + q.rcvd);
                    ADIFAidRow e;
                    e.symbol = @"clock";
                    e.text = line;
                    e.why = q.notes;
                    rows.push_back(e);
                }
                if (!gAids.earlierNotes.empty()) {
                    ADIFAidRow n;
                    n.symbol = @"note.text";
                    std::string notes = gAids.earlierNotes.size() > 160 ? gAids.earlierNotes.substr(0, 157) + "..." : gAids.earlierNotes;
                    n.text = trf("Your notes then: {notes}", {{"notes", notes}});
                    n.why = gAids.earlierNotes;
                    rows.push_back(n);
                }
            }
            // The scripts for the style and mode, before a contact or during one, written out.
            std::optional<sc::ModeGroup> group = aidsModeGroup();
            if (!group) {
                ADIFAidRow r;
                r.symbol = @"text.quote";
                std::string mode = qsoValue("MODE");
                r.text = mode.empty() ? tr("Scripts follow New QSO's MODE, and none is set yet (the menu's Scripts can choose the mode)")
                                      : trf("No scripts for {mode}: its program makes its own messages (the menu's Scripts can choose a mode)",
                                            {{"mode", mode}});
                rows.push_back(r);
            } else {
                std::vector<sc::Script> all = scriptsui::all();
                std::vector<const sc::Script *> list = sc::applicable(all, aids::styleBit(*style), *group, call.empty());
                if (!list.empty()) {
                    ADIFAidRow head;
                    head.heading = true;
                    head.symbol = @"text.quote";
                    head.text = trf(call.empty() ? "Scripts, before a contact · {mode}" : "Scripts · {mode}", {{"mode", tr(sc::modeGroupTitle(*group))}});
                    head.why = tr("Written out with New QSO's fields and your station's: a {VARIABLE} still showing has no value yet. "
                                  "Control-click for which scripts show, or Edit Scripts.");
                    rows.push_back(head);
                    sc::Values values = adifhost::scriptValues();
                    for (const sc::Script *s : list) {
                        std::vector<std::string> missing;
                        ADIFAidRow r;
                        r.title = scriptsui::titleOf(*s);
                        r.text = sc::fill(scriptsui::textOf(*s), values, &missing);
                        if (!missing.empty()) {
                            std::string names;
                            for (const std::string &m : missing) names += (names.empty() ? "{" : ", {") + m + "}";
                            r.why = trf("Not known yet: {variables} (New QSO, or the profile's Station Facts)", {{"variables", names}});
                        }
                        scriptIds.resize(rows.size() + 1);
                        scriptIds[rows.size()] = s->id;
                        rows.push_back(r);
                    }
                }
            }
        }
        // The suggestions: afresh at the moments the timing allows, else as they were.
        bool callChanged = call != gAids.call;
        if (callChanged) gAids.call = call, gAids.skip = 0;
        bool afresh = !gAids.chosen || (timing == aids::Timing::Pauses && (callChanged || pause)) || (timing != aids::Timing::Manual && logged);
        if (afresh) {
            aids::Context c;
            c.style = *style;
            c.call = call;
            c.name = !qsoValue("NAME").empty();
            c.qth = !qsoValue("QTH").empty();
            c.report = !qsoValue("RST_SENT").empty() && !qsoValue("RST_RCVD").empty();
            c.notes = qsoValue("NOTES") + " " + qsoValue("COMMENT");
            c.earlierNotes = gAids.earlierNotes;
            c.earlier = gAids.earlier;
            c.dismissed = aidsDismissed();
            c.off = aidsTopicsOff(*style);
            for (const aids::Prompt &p : aids::library()) c.noteWords.push_back(*p.note ? tr(p.note) : std::string());
            c.skip = gAids.skip;
            c.level = level;
            std::optional<sc::ModeGroup> group = aidsModeGroup();
            c.modes = group ? sc::modeBit(*group) : 0;
            gAids.shown = aids::suggest(c);
            gAids.chosen = true;
        }
        std::string noteField = aidsNoteField();
        gAids.facts = rows.size();
        for (const aids::Suggestion &x : gAids.shown) {
            if (level == aids::Level::Off) break;
            ADIFAidRow r;
            r.text = tr(x.prompt->text), r.why = x.why, r.suggestion = true;
            if (x.prompt->category == aids::Category::Practice) r.symbol = @"checkmark.seal";
            r.note = *x.prompt->note && !noteField.empty();
            rows.push_back(r);
        }
    } catch (...) {
    }
    scriptIds.resize(rows.size());
    gAids.scriptIds = scriptIds;
    NSString *title = level == aids::Level::Off ? TF(@"Operating Aids ({style}): off", @{@"style" : styleName})
                                                : TF(@"Operating Aids ({style})", @{@"style" : styleName});
    showAids(title, rows, aidsMenu(*style), NO, style);
}

// Choose the suggestions again now (Skip, Dismiss, Note, an option changed).
static void aidsAfresh() {
    gAids.chosen = false;
    updateAids(false, false);
}

static void aidPressed(NSString *action, NSInteger row) {
    std::optional<adif::styles::OperatingStyle> style = aidsStyle();
    if ([action isEqualToString:@"hide"] || [action isEqualToString:@"show"]) {
        gAids.hidden = [action isEqualToString:@"hide"];
        return aidsAfresh();
    }
    if ([action isEqualToString:@"next"]) {  // Chasing: the next opportunity, chosen on the map
        worldmap::nextOpportunity(1);
        return updateAids(false, false);
    }
    if ([action isEqualToString:@"dismiss"] && row >= 0 && (size_t)row < gAids.scriptIds.size() && !gAids.scriptIds[(size_t)row].empty())
        return scriptsui::setShown(gAids.scriptIds[(size_t)row], false);  // a script: not shown (the menu's Scripts ticks it again)
    if (!style || row < (NSInteger)gAids.facts || (size_t)row - gAids.facts >= gAids.shown.size()) return;
    const aids::Prompt &p = *gAids.shown[(size_t)row - gAids.facts].prompt;
    if ([action isEqualToString:@"skip"]) {
        ++gAids.skip;
    } else if ([action isEqualToString:@"dismiss"]) {
        std::set<std::string> d = aidsDismissed();
        d.insert(p.id);
        std::string v;
        for (const std::string &t : d) v += (v.empty() ? "" : ",") + t;
        adifhost::setSetting("aidsDismissed", v);
    } else if ([action isEqualToString:@"note"]) {
        // A few words in NOTES (or COMMENT), the caret after them: yours to finish, or to delete.
        std::string field = aidsNoteField();
        if (field.empty() || !*p.note) return;
        [g.qso appendText:tr(p.note) toField:field];
    }
    aidsAfresh();
}

// Operating Aids' menu (Control-click the aids): how many suggestions, when they change, which
// topics; Chasing's opportunities; the scripts and their mode; your QSOs with the call before; the
// text size and the aids' look; the field's own switches in Portable; the dismissed suggestions.
static NSMenu *aidsMenu(adif::styles::OperatingStyle style) {
    NSMenu *menu = [[NSMenu alloc] init];
    menu.autoenablesItems = NO;
    auto submenu = [](NSMenu *in, NSString *title) {
        NSMenu *sub = [[NSMenu alloc] initWithTitle:title];
        sub.autoenablesItems = NO;
        [in addItemWithTitle:title action:nil keyEquivalent:@""].submenu = sub;
        return sub;
    };
    auto heading = [](NSMenu *in, NSString *title) {
        if (@available(macOS 14.0, *)) [in addItem:[NSMenuItem sectionHeaderWithTitle:title]];
        else [in addItemWithTitle:title action:nil keyEquivalent:@""].enabled = NO;
    };
    auto choice = [](NSMenu *in, NSString *title, bool on, void (^choose)(void)) {
        NSMenuItem *i = [in addItemWithTitle:title action:nil keyEquivalent:@""];
        i.state = on ? NSControlStateValueOn : NSControlStateValueOff;
        ADIFBlockMenuItem(i, choose);
        return i;
    };
    auto setting = [](std::string key, std::string value) {  // by value: the block keeps its own copies
        return ^{
            adifhost::setSetting(key, value);
            aidsAfresh();
        };
    };
    aids::Level level = aids::parseLevel(adifhost::setting(aidsKey("Level", style)));
    NSMenu *at = submenu(menu, T(@"Suggestions at once"));
    static NSString *const kLevels[] = {N(@"Off##aids"), N(@"Minimal (one)"), N(@"Standard (two)"), N(@"More (three)")};
    for (int i = 0; i < 4; ++i) choice(at, T(kLevels[i]), level == (aids::Level)i, setting(aidsKey("Level", style), std::string(aids::levelId((aids::Level)i))));
    aids::Timing timing = aids::parseTiming(adifhost::setting(aidsKey("Timing", style)));
    NSMenu *when = submenu(menu, T(@"New suggestions"));
    static NSString *const kTimings[] = {N(@"At natural pauses (a new call, a QSO logged)"), N(@"After each QSO"), N(@"Only when I press Skip")};
    for (int i = 0; i < 3; ++i)
        choice(when, T(kTimings[i]), timing == (aids::Timing)i, setting(aidsKey("Timing", style), std::string(aids::timingId((aids::Timing)i))));
    NSMenu *topics = submenu(menu, T(@"Topics"));
    std::set<std::string> off = aidsTopicsOff(style);
    for (int i = 0; i < aids::kCategoryCount; ++i) {
        aids::Category c = (aids::Category)i;
        bool any = false;  // a topic this style has prompts for
        for (const aids::Prompt &p : aids::library()) any |= p.category == c && (p.styles & aids::styleBit(style));
        if (!any) continue;
        std::string id(aids::categoryId(c));
        NSMenuItem *t = choice(topics, T(ADIFString(aids::categoryTitle(c))), !off.count(id), ^{
            std::set<std::string> now = aidsTopicsOff(style);
            if (now.count(id)) now.erase(id);
            else now.insert(id);
            saveTopicsOff(style, now);
            aidsAfresh();
        });
        if (!aids::onAtFirst(c)) t.toolTip = T(@"Off at first: a personal topic, for when the other operator brings it up");
        if (c == aids::Category::Practice)
            t.toolTip = T(@"Listening first, identifying, the DX Code of Conduct, contest and POTA practice: each says where it comes from");
    }
    if (style == adif::styles::OperatingStyle::Chasing) {
        bool shown = adifhost::setting("aidsOpportunities") != "0";
        choice(menu, T(@"Show the Opportunities"), shown, setting("aidsOpportunities", shown ? "0" : "1"));
    }
    [menu addItem:NSMenuItem.separatorItem];

    // Scripts: the ones for this style and mode, ticked when shown; the mode; Edit Scripts.
    NSMenu *scripts = submenu(menu, T(@"Scripts"));
    std::optional<sc::ModeGroup> group = aidsModeGroup();
    std::string chosenMode = adifhost::setting("aidsScriptsMode");
    if (group) {
        heading(scripts, TF(@"For {style}, {mode}", @{@"style" : T(ADIFString(adif::styles::title(style))), @"mode" : T(ADIFString(sc::modeGroupTitle(*group)))}));
        std::vector<sc::Script> all = scriptsui::all();
        size_t listed = 0;
        for (const sc::Script &s : all) {
            if (!(s.styles & aids::styleBit(style)) || !(s.modes & sc::modeBit(*group))) continue;
            std::string id = s.id;
            bool shown = s.shown;
            NSMenuItem *mi = choice(scripts, ADIFString(scriptsui::titleOf(s)), shown, ^{ scriptsui::setShown(id, !shown); });
            mi.toolTip = ADIFString(scriptsui::textOf(s));
            mi.indentationLevel = 1;
            ++listed;
        }
        if (!listed) [scripts addItemWithTitle:T(@"None for this style and mode") action:nil keyEquivalent:@""].enabled = NO;
        [scripts addItem:NSMenuItem.separatorItem];
    }
    NSMenu *mode = submenu(scripts, T(@"Mode"));
    std::optional<sc::ModeGroup> fromQso = sc::modeGroupOf(qsoValue("MODE"), qsoValue("SUBMODE"));
    choice(mode, fromQso ? TF(@"From New QSO's Mode ({mode})", @{@"mode" : T(ADIFString(sc::modeGroupTitle(*fromQso)))}) : T(@"From New QSO's Mode"),
           !sc::parseModeGroup(chosenMode), setting("aidsScriptsMode", ""));
    [mode addItem:NSMenuItem.separatorItem];
    for (int i = 0; i < sc::kModeGroupCount; ++i) {
        sc::ModeGroup m = (sc::ModeGroup)i;
        choice(mode, T(ADIFString(sc::modeGroupTitle(m))), chosenMode == sc::modeGroupId(m), setting("aidsScriptsMode", std::string(sc::modeGroupId(m))));
    }
    NSMenuItem *edit = [scripts addItemWithTitle:T(@"Edit Scripts...") action:nil keyEquivalent:@""];
    ADIFBlockMenuItem(edit, ^{ scriptsui::cmdEditScripts(); });
    NSMenuItem *facts = [scripts addItemWithTitle:T(@"Station Facts...") action:nil keyEquivalent:@""];
    facts.toolTip = T(@"Your name, QTH, rig, antenna, weather and more, as the scripts say them: in the station profile New QSO uses");
    ADIFBlockMenuItem(facts, ^{ station::cmdStationFacts(); });

    // Before: how many of your QSOs with the call are listed.
    NSMenu *before = submenu(menu, T(@"Previous QSOs"));
    static NSString *const kHistory[] = {N(@"None##history"), N(@"The Last One"), N(@"The Last Three"), N(@"The Last Ten")};
    size_t history = aidsHistoryCount(style);
    for (size_t i = 0; i < kAidsHistory.size(); ++i)
        choice(before, T(kHistory[i]), history == (size_t)std::atoi(kAidsHistory[i]), setting(aidsKey("History", style), kAidsHistory[i]));
    [menu addItem:NSMenuItem.separatorItem];

    // How the aids look.
    NSMenu *size = submenu(menu, T(@"Text Size"));
    static NSString *const kSizes[] = {N(@"Small"), N(@"Medium##size"), N(@"Large")};
    int sizeNow = aidsChoice("aidsTextSize", kAidsSizes, 0);
    for (int i = 0; i < 3; ++i) choice(size, T(kSizes[i]), sizeNow == i, setting("aidsTextSize", kAidsSizes[(size_t)i]));
    NSMenu *look = submenu(menu, T(@"Prompt Style"));
    heading(look, T(@"Layout"));
    static NSString *const kLayouts[] = {N(@"List"), N(@"Cards"), N(@"Minimal")};
    int layoutNow = aidsChoice("aidsLayout", kAidsLayouts, 0);
    static NSString *const kLayoutTips[] = {N(@"Each line with its symbol, the groups under their headings"),
                                            N(@"Message bubbles: what the aids tell you on the left, your scripts on the right"),
                                            N(@"Only the prompts: the scripts' words, the suggestions and warnings, without headings, symbols or facts")};
    for (int i = 0; i < 3; ++i) {
        NSMenuItem *l = choice(look, T(kLayouts[i]), layoutNow == i, setting("aidsLayout", kAidsLayouts[(size_t)i]));
        l.indentationLevel = 1;
        l.toolTip = T(kLayoutTips[i]);
    }
    heading(look, T(@"Font"));
    static NSString *const kFonts[] = {N(@"System"), N(@"Rounded"), N(@"Monospaced"), N(@"Serif")};
    int fontNow = aidsChoice("aidsFont", kAidsFonts, 0);
    for (int i = 0; i < 4; ++i) choice(look, T(kFonts[i]), fontNow == i, setting("aidsFont", kAidsFonts[(size_t)i])).indentationLevel = 1;
    heading(look, T(@"Colour"));
    static NSString *const kColours[] = {N(@"Plain"), N(@"The Operating Style's"), N(@"Accent Colour"), N(@"Green"), N(@"Amber"), N(@"Blue")};
    int colourNow = aidsChoice("aidsColour", kAidsColours, 0);
    for (int i = 0; i < 6; ++i) {
        NSMenuItem *c = choice(look, T(kColours[i]), colourNow == i, setting("aidsColour", kAidsColours[(size_t)i]));
        c.indentationLevel = 1;
        if (i == 1) c.toolTip = T(@"Social purple, Chasing orange, Contest red, Portable green, as in the Map's toolbar");
    }

    if (style == adif::styles::OperatingStyle::Portable) {  // the field's own switches, said here too
        [menu addItem:NSMenuItem.separatorItem];
        choice(menu, T(@"Night Mode (red, for your night vision)"), ADIFNightMode(), ^{
            ADIFSetNightMode(!ADIFNightMode());
            aidsAfresh();
        });
        choice(menu, T(@"Offline Mode (nothing fetched or sent)"), ADIFOffline(), ^{
            ADIFSetOffline(!ADIFOffline());
            aidsAfresh();
        });
    }
    [menu addItem:NSMenuItem.separatorItem];
    size_t dismissed = aidsDismissed().size();
    NSMenuItem *back = [menu addItemWithTitle:dismissed ? TF(@"Bring Back Dismissed Suggestions ({n})", @{@"n" : @(dismissed)})
                                                        : T(@"Bring Back Dismissed Suggestions")
                                       action:nil
                                keyEquivalent:@""];
    back.enabled = dismissed > 0;
    ADIFBlockMenuItem(back, ^{
        adifhost::setSetting("aidsDismissed", "");
        aidsAfresh();
    });
    return menu;
}

static void scheduleLookup() {
    int64_t mine = ++g.lookup.token;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (mine == g.lookup.token) runLookup();
    });
}

static void cmdNewQso();

// New QSO follows the radio (Radio.h): a new frequency gives FREQ and BAND (and FREQ_RX when split), a new mode MODE
// and SUBMODE, in the rows it shows. A value typed since stays until the radio changes again.
static void followRadio() {
    static long long lastHz = 0;
    static std::string lastMode, lastSubmode;
    const adif::RadioState &s = radio::state();
    if (!g.qso || !radio::follow() || !s.any()) {
        if (!s.any()) lastHz = 0, lastMode.clear(), lastSubmode.clear();
        return;
    }
    bool changed = false;
    long long hz = s.txHz ? s.txHz : s.hz;  // FREQ is where you transmit
    if (hz != lastHz) {
        lastHz = hz;
        std::string mhz = adif::mhzText(hz), band = adif::bandForFrequency(mhz);
        if ([g.qso hasField:"FREQ"]) [g.qso setValue:mhz forField:"FREQ"], changed = true;
        if (!band.empty() && [g.qso hasField:"BAND"]) [g.qso setValue:band forField:"BAND"], changed = true;
        if ([g.qso hasField:"FREQ_RX"]) [g.qso setValue:s.txHz && s.hz != s.txHz ? adif::mhzText(s.hz) : "" forField:"FREQ_RX"];
    }
    if (!s.mode.empty() && (s.mode != lastMode || s.submode != lastSubmode)) {
        lastMode = s.mode;
        lastSubmode = s.submode;
        if ([g.qso hasField:"MODE"]) {
            [g.qso setValue:s.mode forField:"MODE"];
            if ([g.qso hasField:"SUBMODE"]) [g.qso setValue:s.submode forField:"SUBMODE"];
            changed = true;
        }
    }
    if (changed) scheduleQsoCheck();
}

// A spot picked in POTA Spots: fill New QSO, adding SIG and SIG_INFO rows when
// the window shows neither SIG_INFO nor POTA_REF, so the park is logged.
static void useSpot(const std::vector<std::pair<std::string, std::string>> &fields) {
    try {
        if (!qsoVisible()) cmdNewQso();
        if (!qsoVisible()) return;
        NppHandle h = currentScintilla();
        bool program = std::any_of(fields.begin(), fields.end(), [](const auto &f) { return f.first == "SIG"; });  // not a plain DX spot
        if (program && !qsoHasField("SIG_INFO") && !qsoHasField("POTA_REF") && !qsoHasField("WWFF_REF")) {
            std::map<std::string, std::string> typed;
            for (const auto &v : [g.qso values]) typed[v.first] = v.second;
            for (const char *name : {"SIG", "SIG_INFO"})
                if (!qsoHasField(name)) g.qsoFields.push_back({name, "", false});
            for (adif::QsoField &q : g.qsoFields)
                if (typed.count(q.name)) q.value = typed[q.name];
            showQsoRows(h, freshLint(h));
        }
        bool mode = false, submode = false;
        for (const auto &f : fields) {
            [g.qso setValue:f.second forField:f.first];
            mode |= f.first == "MODE";
            submode |= f.first == "SUBMODE";
        }
        if (mode && !submode) [g.qso setValue:"" forField:"SUBMODE"];  // a CW spot must not keep an earlier USB
        scheduleQsoCheck();
        scheduleLookup();  // the spot's call and park: country, distance and the park's history
        [g.qso show];
        [g.qso focusField:"RST_RCVD"];
    } catch (...) {
    }
}

// "Logging to: log.adi  ·  US-7929 today: 8 of 10".
static void refreshQsoTarget() {
    if (!g.qso) return;
    std::string line = documentName();
    try {
        NppHandle h = currentScintilla();
        std::string progress = station::activationProgress(docText(h), freshLint(h).model);
        if (!progress.empty()) line += "  ·  " + progress;
        adif::ContestSetup cs = contest::setup();
        if (adif::contestSerial(cs))
            line += "  ·  " + contest::label() + ": STX " + std::to_string(adif::nextSerial(docText(h), freshLint(h).model, adif::contestIdFor(cs))) + " next";
        else if (cs.preset != adif::ContestPreset::None)
            line += "  ·  " + contest::label();
    } catch (...) {
    }
    [g.qso setTarget:line];
    g.qsoTargetLine = line;
    workspace::setStatus(line);
}

static void cmdNewQso() {
    try {
        NppHandle h = currentScintilla();
        std::string_view text = docText(h);
        const adif::LintResult &r = lintNow(h);
        if (!isBlank(text) && r.model.fields.empty() && r.model.groups.empty()) {
            showTip(h, sci(h, SCI_GETCURRENTPOS),
                    tr("ADIF Lint: New QSO adds records to an ADIF log. Open an .adi file, or start a new empty document."));
            return;
        }
        g.manualBuffers.insert(currentBuffer());
        loadQsoRows(h, r, false);
        workspace::setQsoFields([g.qso values]);
        refreshQsoTarget();
        [g.qso setSummary:"" severity:-1];
        [g.qso show];
        [g.qso focusField:"CALL"];
        scheduleQsoCheck();
        ADIFPanelShownChanged();
    } catch (...) {
    }
}

// ── Enrich Log ──────────────────────────────────────────────────────────────

static bool enrichVisible() { return g.enrich.panel && g.enrich.panel.window.visible; }

// Confirmation downloads and the country file describe each QSO; callbooks give a station's home.
static bool perQsoSource(ADIFSource s) { return s != ADIFSourceQRZ && s != ADIFSourceHamQTH; }

static void enrichUpdateAccount() {
    ADIFSource src = (ADIFSource)g.enrich.panel.source;
    if (src == ADIFSourceCountryData) {
        [g.enrich.panel setAccount:ADIFCountryDataStatus()];
        [g.enrich.panel setCredit:T(@"Country data by Jim Reisert AD1C (country-files.com)")];
        return;
    }
    NSString *account = ADIFSavedAccount(src);
    NSString *text = ADIFLookupFakeMode() ? T(@"Test data (no network)")
                     : account && ADIFHasSecret(src) ? [NSString stringWithFormat:T(@"%@ (saved in your Keychain)"), account]
                                                     : T(@"None yet. Add one in Settings.");
    [g.enrich.panel setAccount:text];
    // HamQTH asks that its data be credited where users see it.
    [g.enrich.panel setCredit:src == ADIFSourceHamQTH ? T(@"Callbook data from HamQTH.com") : @""];
}

static void setAutoValidate(bool on);
static void setColour(bool on);
static void setAutocomplete(bool on);
static void setCountCharacters(bool on);
static void setCheckAdx(bool on);
static void setCheckLogOnOpen(bool on);
static void refreshSettingsOptions();
static void refreshMapDetail();

// ADIF Lint Settings: made once, for the Map's Settings card, with what they say now.
static void ensureSettings() {
    if (!g.settings) {
        g.settings = [[ADIFSettingsPanel alloc] init];
        g.settings.onLotwUsersUpdate = ^{
            ADIFUpdateLotwUsers(^(BOOL ok, NSString *message) { [g.settings setLotwUsersStatus:message ok:ok]; });
        };
        g.settings.onPotaUpdate = ^{
            ADIFUpdatePotaParks(^(BOOL ok, NSString *message) {
                [g.settings setPotaStatus:message ok:ok];
                if (ok) worldmap::parkListChanged();
            });
        };
        g.settings.onIotaUpdate = ^{
            ADIFUpdateIotaGroups(^(BOOL ok, NSString *message) {
                [g.settings setIotaStatus:message ok:ok];
                if (ok) worldmap::iotaGroupsChanged();
            });
        };
        g.settings.onCountryUpdate = ^{
            ADIFUpdateCountryData(^(BOOL ok, NSString *message) { [g.settings setCountryStatus:message ok:ok]; });
        };
        g.settings.onChanged = ^(NSInteger changed) {
            // New credentials: sign in again on the next lookup.
            if (g.enrich.panel && g.enrich.panel.source == changed && !g.enrich.running) g.enrich.client = nil;
            if (g.enrich.panel) enrichUpdateAccount();
        };
        g.settings.onStationSave = ^(NSString *callText, NSString *gridText) {
            std::string call = upperAscii(trimmed(callText.UTF8String ?: "")), grid = trimmed(gridText.UTF8String ?: "");
            if (!grid.empty() && !adif::isAdifGridSquare(grid)) {
                [g.settings setStationStatus:@"The grid is a 4, 6 or 8 character Maidenhead locator, such as EN52 or EN52wa."
                                          ok:NO];
                return;
            }
            if (grid.size() >= 2) grid = upperAscii(grid.substr(0, 4)) + grid.substr(4);
            adifhost::setSetting("stationCall", call);
            adifhost::setSetting("stationGrid", grid);
            [g.settings setStationCall:ADIFString(call) grid:ADIFString(grid) logsFolder:ADIFString(adifhost::setting("logsFolder"))];
            [g.settings setStationStatus:@"Saved." ok:YES];
        };
        g.settings.onChooseLogsFolder = ^{
            NSOpenPanel *panel = [NSOpenPanel openPanel];
            panel.canChooseDirectories = YES;
            panel.canChooseFiles = NO;
            panel.message = T(@"Choose the folder of logs that Worked Before searches");
            std::string dir;
            if (const char *test = getenv("ADIFLINT_TEST_FOLDER")) dir = test;
            else if ([panel runModal] == NSModalResponseOK) dir = panel.URL.path.UTF8String ?: "";
            if (dir.empty()) return;
            adifhost::setSetting("logsFolder", dir);
            [g.settings setStationCall:ADIFString(adifhost::setting("stationCall")) grid:ADIFString(adifhost::setting("stationGrid"))
                            logsFolder:ADIFString(dir)];
        };
        g.settings.onStationProfiles = ^{ station::cmdStationProfiles(); };
        // Spot Sources and Your Station as panels of their own (through the Panels menu's calls).
        g.settings.onShowSection = ^(NSString *ident) {
            if ([ident isEqualToString:@"settings.spots"]) panels::setShown(adif::layout::kSpotSources, true);
            else if ([ident isEqualToString:@"settings.station"]) panels::setShown(adif::layout::kStation, true);
        };
        [g.settings offerPanel:@"settings.spots" tip:T(@"Spot Configuration in a panel of its own, beside the spots or as a tab in the Operating Console")];
        [g.settings offerPanel:@"settings.station" tip:T(@"Your Station in a panel of its own, beside New QSO or as a tab in the Operating Console")];
        g.settings.onOfflineToggled = ^(BOOL on) { ADIFSetOffline(on); };
        g.settings.onLanguageChosen = ^(NSString *code) {
            adifhost::setSetting("uiLanguage", ADIFStd(code));
            ADIFLoadLanguage();
        };
        g.settings.onAdifVersion = ^(NSString *version) { adifhost::chooseAdifVersion(ADIFStd(version)); };
        g.settings.onMapDetailCheck = ^(NSString *choice, NSInteger zoom) {
            [g.settings setMapDetailState:@"Checking..." ok:YES checked:NO busy:YES];
            mapdetail::check(choice.UTF8String ?: "", (int)zoom, ^(BOOL ok, NSString *message) {
                [g.settings setMapDetailState:message ok:ok checked:ok busy:NO];
            });
        };
        g.settings.onMapDetailDownload = ^{
            mapdetail::download(^(NSString *message) { [g.settings setMapDetailState:message ok:YES checked:NO busy:YES]; },
                                ^(BOOL ok, NSString *message) {
                                    [g.settings setMapDetailState:message ok:ok checked:NO busy:NO];
                                    refreshMapDetail();
                                });
        };
        g.settings.onMapDetailStop = ^{
            mapdetail::stop();
            [g.settings setMapDetailState:@"Stopped. Nothing was kept." ok:YES checked:NO busy:NO];
        };
        g.settings.onMapDetailRemove = ^(NSString *path) {
            std::string why;
            bool ok = mapdetail::remove(path.UTF8String ?: "", &why);
            [g.settings setMapDetailState:ok ? @"Removed." : @(why.c_str()) ok:ok checked:NO busy:mapdetail::busy()];
            refreshMapDetail();
        };
        g.settings.onAccountsChanged = ^(BOOL lookupDefaultChanged) { refreshLookupAccounts(lookupDefaultChanged); };
        g.settings.onEditorOption = ^(NSInteger option, BOOL on) {
            switch (option) {
                case 0: setAutoValidate(on); break;
                case 1: setColour(on); break;
                case 2: setAutocomplete(on); break;
                case 3: setCountCharacters(on); break;
                case 4: setCheckAdx(on); break;
                case 5: setCheckLogOnOpen(on); break;
                case 6:  // the Record Panel: shown or hidden, as its command does
                    if (on != panelVisible()) cmdRecordPanel();
                    break;
                default: break;
            }
        };
    }
    [g.settings setCountryStatus:ADIFCountryDataStatus() ok:YES];
    [g.settings setLotwUsersStatus:ADIFLotwUsersStatus() ok:YES];
    [g.settings setIotaStatus:ADIFIotaGroupsStatus() ok:YES];
    [g.settings setPotaStatus:ADIFPotaParksStatus() ok:YES];
    [g.settings setStationCall:ADIFString(adifhost::setting("stationCall")) grid:ADIFString(adifhost::setting("stationGrid"))
                    logsFolder:ADIFString(adifhost::setting("logsFolder"))];
    refreshSettingsOptions();
    [g.settings setOffline:ADIFOffline()];
    [g.settings setLanguage:ADIFString(adifhost::setting("uiLanguage"))];
    [g.settings setAdifVersion:ADIFString(adifhost::setting("adifVersion"))];
    refreshMapDetail();
}

// Settings: the Map's Settings card, with that source's group open (-1 none in particular).
// Settings' window host and dockable sections use simple top-aligned documents.
@interface ADIFSettingsPage : NSView
@end
@implementation ADIFSettingsPage
- (BOOL)isFlipped { return YES; }
@end

static NSWindow *settingsWindow() {
    static NSWindow *w;
    if (w) return w;
    ensureSettings();
    w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 720, 700)
                                    styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
                                      backing:NSBackingStoreBuffered
                                        defer:NO];
    w.title = T(@"ADIF Lint Settings");
    w.identifier = @"settings.window";
    w.releasedWhenClosed = NO;
    w.contentMinSize = NSMakeSize(640, 420);
    w.tabbingMode = NSWindowTabbingModeDisallowed;
    NSScrollView *host = [[NSScrollView alloc] initWithFrame:w.contentView.bounds];
    host.hasVerticalScroller = NO;
    host.hasHorizontalScroller = NO;
    host.drawsBackground = NO;
    host.borderType = NSNoBorder;
    host.frame = NSMakeRect(0, 0, 720, 700);
    host.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    ADIFSettingsPage *page = [[ADIFSettingsPage alloc] initWithFrame:NSZeroRect];
    page.translatesAutoresizingMaskIntoConstraints = NO;
    NSView *settings = g.settings.view;
    settings.translatesAutoresizingMaskIntoConstraints = NO;
    [page addSubview:settings];
    host.documentView = page;
    NSClipView *clip = host.contentView;
    [NSLayoutConstraint activateConstraints:@[
        [page.leadingAnchor constraintEqualToAnchor:clip.leadingAnchor],
        [page.topAnchor constraintEqualToAnchor:clip.topAnchor],
        [page.widthAnchor constraintEqualToAnchor:clip.widthAnchor],
        [page.heightAnchor constraintEqualToAnchor:clip.heightAnchor],
        [settings.leadingAnchor constraintEqualToAnchor:page.leadingAnchor],
        [settings.trailingAnchor constraintEqualToAnchor:page.trailingAnchor],
        [settings.topAnchor constraintEqualToAnchor:page.topAnchor],
        [settings.bottomAnchor constraintEqualToAnchor:page.bottomAnchor],
    ]];
    w.contentView = host;
    [w setContentSize:NSMakeSize(720, 700)];
    [w center];
    // The search field sits in the title bar, at the top right, as in System Settings. An accessory's view needs a frame
    // of its own, or it is never shown: the field goes in a box that has one.
    NSView *searchBox = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 240, 30)];
    NSSearchField *searchField = g.settings.searchField;
    searchField.translatesAutoresizingMaskIntoConstraints = NO;
    [searchBox addSubview:searchField];
    [NSLayoutConstraint activateConstraints:@[
        [searchField.leadingAnchor constraintEqualToAnchor:searchBox.leadingAnchor constant:8],
        [searchField.trailingAnchor constraintEqualToAnchor:searchBox.trailingAnchor constant:-12],
        [searchField.centerYAnchor constraintEqualToAnchor:searchBox.centerYAnchor],
    ]];
    NSTitlebarAccessoryViewController *search = [[NSTitlebarAccessoryViewController alloc] init];
    search.view = searchBox;
    search.layoutAttribute = NSLayoutAttributeTrailing;
    [w addTitlebarAccessoryViewController:search];
    theme::host(w);
    return w;
}

// ── Settings sections as panels of their own ──

// Spot Sources (Settings' Spots section) and Your Station: normal windows (they have fields to
// type in) that dock, so they can be tabs in the Operating Console. Opened, the section's
// controls move into the panel; closed, they go back to Settings.
struct SectionPanel {
    NSString *section, *name;  // Settings' group; its panel's in the registry
    int item;
    NSString *title;  // English, for T()
    ADIFDockWindow *window;
};
static SectionPanel gSectionPanels[] = {
    {@"settings.spots", @"spotsources", kDockSpotSources, N(@"Spot Configuration"), nil},
    {@"settings.station", @"station", kDockStation, N(@"Your Station"), nil},
};

static void openSectionPanel(SectionPanel &p) {
    ensureSettings();
    if (!p.window) {
        ADIFDockWindow *w = [[ADIFDockWindow alloc] initWithContentRect:NSMakeRect(0, 0, 400, 460)
                                                              styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                                        NSWindowStyleMaskResizable | NSWindowStyleMaskMiniaturizable
                                                                backing:NSBackingStoreBuffered
                                                                  defer:YES];
        w.dockItem = p.item;
        w.title = T(p.title);
        w.identifier = [@"settings.panel." stringByAppendingString:p.name];
        w.releasedWhenClosed = NO;
        w.tabbingMode = NSWindowTabbingModeDisallowed;
        w.contentMinSize = NSMakeSize(320, 200);
        NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
        scroll.hasVerticalScroller = YES;
        scroll.autohidesScrollers = YES;
        scroll.drawsBackground = NO;
        scroll.documentView = [[ADIFSettingsPage alloc] initWithFrame:NSZeroRect];
        scroll.documentView.translatesAutoresizingMaskIntoConstraints = NO;
        NSClipView *clip = scroll.contentView;
        [NSLayoutConstraint activateConstraints:@[
            [scroll.documentView.leadingAnchor constraintEqualToAnchor:clip.leadingAnchor],
            [scroll.documentView.topAnchor constraintEqualToAnchor:clip.topAnchor],
            [scroll.documentView.widthAnchor constraintEqualToAnchor:clip.widthAnchor],
        ]];
        w.contentView = scroll;
        [w center];
        NSString *section = p.section;
        [[NSNotificationCenter defaultCenter] addObserverForName:NSWindowWillCloseNotification  // closed (or its frame): the controls back in Settings
                                                          object:w
                                                           queue:nil
                                                      usingBlock:^(NSNotification *) {
                                                          [g.settings returnSection:section];
                                                          ADIFPanelShownChanged();
                                                      }];
        p.window = w;
    }
    NSView *page = ((NSScrollView *)p.window.contentView).documentView;  // docked too: the window answers with its frame's content
    if (NSView *controls = [g.settings takeSection:p.section]; controls && controls.superview != page) {
        controls.translatesAutoresizingMaskIntoConstraints = NO;
        [page addSubview:controls];
        [NSLayoutConstraint activateConstraints:@[
            [controls.topAnchor constraintEqualToAnchor:page.topAnchor constant:kADIFMargin],
            [controls.leadingAnchor constraintEqualToAnchor:page.leadingAnchor constant:kADIFMargin],
            [controls.trailingAnchor constraintEqualToAnchor:page.trailingAnchor constant:-kADIFMargin],
            [page.bottomAnchor constraintEqualToAnchor:controls.bottomAnchor constant:kADIFMargin],
        ]];
    }
    [g.settings showSource:-1];  // its values as they are now
    [p.window makeKeyAndOrderFront:nil];
}

namespace adifhost {
bool spotSourcesShown() { return gSectionPanels[0].window && gSectionPanels[0].window.visible; }
void openSpotSources() { openSectionPanel(gSectionPanels[0]); }
void closeSpotSources() {
    if (spotSourcesShown()) [gSectionPanels[0].window performClose:nil];
}
bool stationShown() { return gSectionPanels[1].window && gSectionPanels[1].window.visible; }
void openStation() { openSectionPanel(gSectionPanels[1]); }
void closeStation() {
    if (stationShown()) [gSectionPanels[1].window performClose:nil];
}
}  // namespace adifhost

static void openSettings(NSInteger source) {
    if (source == -4 && adifhost::spotSourcesShown()) return adifhost::openSpotSources();  // the Spots section is in its own panel
    NSWindow *w = settingsWindow();
    [w makeKeyAndOrderFront:nil];
    [g.settings showSource:source];
}

static void refreshSettingsOptions() {
    [g.settings setEditorValidate:g.autoValidate colour:g.colour autocomplete:g.autocomplete characters:g.countCharacters];
    [g.settings setAdxCheck:g.checkAdx];
    [g.settings setCheckLogOnOpen:g.checkLogOnOpen];
    [g.settings setRecordPanel:panelVisible()];
}

static void cmdSettings() { openSettings(-1); }

// Non-header records with fields, optionally only those touching [selB, selE).
static std::vector<int> enrichScope(const adif::DocModel &m) {
    std::vector<int> out;
    for (size_t i = 0; i < m.groups.size(); ++i) {
        const adif::ModelGroup &grp = m.groups[i];
        if (grp.header || !grp.fieldCount) continue;
        if (g.enrich.selectionOnly &&
            !(adif::groupStart(m, grp) < g.enrich.selE && adif::groupEnd(m, grp) > g.enrich.selB))
            continue;
        out.push_back((int)i);
    }
    return out;
}

static void enrichFail(NSString *message) {
    g.enrich.running = false;
    [g.enrich.panel setBusy:NO];
    [g.enrich.panel setStatus:message severity:2];
}

// Lookups are done: propose changes against the log as it is now.
static void enrichFinish() {
    g.enrich.running = false;
    [g.enrich.panel setBusy:NO];
    try {
        if (g.enrich.buffer != currentBuffer()) {
            [g.enrich.panel setStatus:@"The log is no longer the active document. Switch back to it and press Find Data again: "
                                       @"the calls looked up are kept, so it takes moments."
                             severity:2];
            return;
        }
        NppHandle h = currentScintilla();
        const adif::LintResult &r = lintNow(h);
        std::string_view text = docText(h);
        adif::EnrichOptions opt;
        opt.fields = g.enrich.fields;
        opt.perQsoData = perQsoSource(g.enrich.source);
        opt.skipLocationAwayFromHome = g.enrich.skipAway;
        std::vector<adif::EnrichChange> changes, rejected;
        std::vector<int> scope = enrichScope(r.model);
        std::string note = ADIFSourceName(g.enrich.source).UTF8String;
        size_t matched = 0;
        if (g.enrich.source == ADIFSourceCountryData) {
            const adif::CountryTable &countries = ADIFCountries();
            for (int gi : scope) {
                adif::FieldMap f = adif::countryFields(countries, adif::groupValue(text, r.model, r.model.groups[(size_t)gi], "CALL"));
                if (f.empty()) continue;
                ++matched;
                adif::proposeChanges(text, r.model, gi, f, opt, tr("From the call's prefix (AD1C country file)"), changes, &rejected);
            }
        } else {
            for (int gi : scope) {
                std::string call = adif::lookupCall(adif::groupValue(text, r.model, r.model.groups[(size_t)gi], "CALL"));
                auto it = g.enrich.found.find(call);
                if (it != g.enrich.found.end()) adif::proposeChanges(text, r.model, gi, it->second, opt, note, changes, &rejected);
            }
        }
        g.enrich.changes = changes;
        std::vector<ADIFEnrichRow> rows;
        std::set<int> records;
        for (const adif::EnrichChange &c : changes) {
            rows.push_back({c.accepted, c.record, c.call, c.field, c.current, c.value, c.replace, c.note});
            records.insert(c.group);
        }
        [g.enrich.panel setRows:rows];

        std::string status = g.enrich.cancelled ? tr("Stopped.") + " " : "";
        if (g.enrich.source == ADIFSourceCountryData) {
            status += trf("{n} of {count} calls have a known prefix.", {{"n", std::to_string(matched)}, {"count", std::to_string(scope.size())}}) + " ";
        } else {
            status += trf("Found {n} of {count} calls", {{"n", std::to_string(g.enrich.found.size())}, {"count", std::to_string(g.enrich.calls.size())}});
            if (g.enrich.notFound) status += " " + trf("({n} not found)", {{"n", std::to_string(g.enrich.notFound)}});
            if (g.enrich.failed)
                status += "; " + trf("{n} lookups failed: {why}", {{"n", std::to_string(g.enrich.failed)}, {"why", g.enrich.firstError}});
            status += ". ";
            if (size_t n = g.enrich.recordsComplete)
                status += trp("{n} record already had these fields, so its call was not looked up.",
                              "{n} records already had these fields, so their calls were not looked up.", (long long)n) +
                          " ";
        }
        status += changes.empty() ? tr("Nothing to add: those records already have these fields.")
                                  : trf("{changes} changes for {records} records. Untick any you don't want, then Apply.",
                                        {{"changes", std::to_string(changes.size())}, {"records", std::to_string(records.size())}});
        if (!rejected.empty()) {
            const adif::EnrichChange &x = rejected.front();
            status += " " + trp("Left out {n} value that ADIF Lint would report, such as {example}",
                                "Left out {n} values that ADIF Lint would report, such as {example}", (long long)rejected.size(),
                                {{"example", x.call + " " + x.field + " " + x.value + ": " + x.note}});
        }
        if (g.enrich.client.notice) status += std::string(" ") + g.enrich.client.notice.UTF8String;
        [g.enrich.panel setStatus:@(status.c_str()) severity:g.enrich.failed ? 1 : -1];
    } catch (...) {
        enrichFail(T(@"Something went wrong while comparing the data with the log."));
    }
}

// Lookups run a few at a time (each callbook request is one call; neither service
// has a batch lookup). After an error they go one at a time, with a pause.
static void enrichNextLookup() {
    auto &e = g.enrich;
    if (!e.running) return;
    if (e.cancelled || e.next >= e.calls.size()) {
        if (!e.inFlight) enrichFinish();
        return;
    }
    while (e.inFlight < e.parallel && e.next < e.calls.size() && !e.cancelled) {
        NSString *call = @(e.calls[e.next++].c_str());
        ++e.inFlight;
        ADIFSource src = e.source;
        unsigned run = e.run;  // answers from an earlier Find Data are ignored
        [e.client lookup:call
              completion:^(BOOL found, const std::map<std::string, std::string> &raw, NSString *error, BOOL fatal) {
                  auto &x = g.enrich;
                  if (!x.running || x.run != run) return;
                  --x.inFlight;
                  ++x.done;
                  if (fatal) {
                      enrichFail(error ?: T(@"The lookup failed."));
                      return;
                  }
                  if (found) x.found[call.UTF8String] = src == ADIFSourceQRZ ? adif::mapQrz(raw) : adif::mapHamQth(raw);
                  else if (error) {
                      if (!x.failed++) x.firstError = error.UTF8String;
                      x.parallel = 1;  // the service is struggling or refusing: slow down
                  } else ++x.notFound;
                  double total = (double)x.calls.size(), elapsed = CFAbsoluteTimeGetCurrent() - x.started;
                  [x.panel setProgress:(double)x.done / total];
                  std::string st = trf("Looked up {n} of {count} calls", {{"n", std::to_string(x.done)}, {"count", std::to_string(x.calls.size())}});
                  if (x.done >= 8 && x.done < x.calls.size()) {
                      long left = std::lround(elapsed / (double)x.done * (total - (double)x.done));
                      st += ", " + (left < 90 ? trf("about {n} seconds left", {{"n", std::to_string(std::max(1L, left))}})
                                              : trf("about {n} minutes left", {{"n", std::to_string((left + 30) / 60)}}));
                  }
                  if (x.parallel == 1 && x.failed) st += " " + tr("(one at a time after an error)");
                  [x.panel setStatus:@((st + "...").c_str()) severity:-1];
                  if (x.parallel == 1)
                      dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(),
                                     ^{ enrichNextLookup(); });
                  else
                      enrichNextLookup();
              }];
    }
}

static void enrichFind() {
    if (g.enrich.running) return;
    try {
        NppHandle h = currentScintilla();
        const adif::LintResult &r = lintNow(h);
        std::string_view text = docText(h);
        if (r.model.groups.empty()) {
            [g.enrich.panel setStatus:@"This document has no ADIF records." severity:2];
            return;
        }
        auto &e = g.enrich;
        e.source = (ADIFSource)e.panel.source;
        e.fields = [e.panel selectedFields];
        e.selectionOnly = e.panel.selectionOnly;
        e.skipAway = e.panel.skipAwayFromHome;
        e.selB = (size_t)sci(h, SCI_GETSELECTIONSTART);
        e.selE = (size_t)sci(h, SCI_GETSELECTIONEND);
        if (e.fields.empty()) {
            [e.panel setStatus:@"Tick at least one field to add." severity:2];
            return;
        }
        if (e.selectionOnly && e.selB == e.selE) {
            [e.panel setStatus:@"Select the records first, or untick \"Only the records in the selection\"." severity:2];
            return;
        }
        if (e.source == ADIFSourceCountryData && ADIFCountries().empty()) {
            [e.panel setStatus:@"No country data yet: open Settings and press Update under Country Data." severity:2];
            return;
        }
        if (e.source != ADIFSourceCountryData && (!ADIFSavedAccount(e.source) || !ADIFHasSecret(e.source))) {
            [e.panel setStatus:[NSString stringWithFormat:T(@"No %@ account yet. Add one in Settings, then press Find Data."),
                                                          ADIFSourceName(e.source)]
                      severity:2];
            return;
        }
        std::vector<int> scope = enrichScope(r.model);
        if (scope.empty()) {
            [e.panel setStatus:@"No records to enrich." severity:2];
            return;
        }
        e.buffer = currentBuffer();
        e.running = true;
        e.cancelled = false;
        e.next = e.notFound = e.failed = e.inFlight = e.done = e.recordsComplete = 0;
        e.parallel = 4;
        e.started = CFAbsoluteTimeGetCurrent();
        ++e.run;
        e.firstError.clear();
        e.found.clear();
        e.changes.clear();
        e.calls.clear();
        [e.panel setRows:std::vector<ADIFEnrichRow>()];
        [e.panel setBusy:YES];
        if (e.source == ADIFSourceCountryData) {  // offline: nothing to wait for
            enrichFinish();
            return;
        }
        // Only calls with a record that lacks one of the chosen fields (Enrich fills missing
        // fields): a log already enriched needs few or no lookups.
        std::set<std::string> unique;
        for (int gi : scope) {
            const adif::ModelGroup &grp = r.model.groups[(size_t)gi];
            bool away = e.skipAway && adif::awayFromHome(text, r.model, grp);
            bool needs = false;
            for (const std::string &f : e.fields)
                if (adif::groupValue(text, r.model, grp, f).empty() && !(away && adif::isLocationField(f))) needs = true;
            if (!needs) {
                ++e.recordsComplete;
                continue;
            }
            std::string call = adif::lookupCall(adif::groupValue(text, r.model, grp, "CALL"));
            if (!call.empty() && unique.insert(call).second) e.calls.push_back(call);
        }
        if (e.calls.empty()) {
            enrichFinish();
            return;
        }
        if (!e.client) e.client = [[ADIFCallbookClient alloc] initWithSource:e.source agent:@"ADIFLint-" ADIFLINT_VERSION];
        [e.panel setStatus:[NSString stringWithFormat:T(@"Looking up %zu calls, %zu at a time..."), e.calls.size(), e.parallel] severity:-1];
        enrichNextLookup();
    } catch (...) {
        enrichFail(T(@"Something went wrong starting the lookups."));
    }
}

static void enrichApply() {
    auto &e = g.enrich;
    if (e.running) return;
    try {
        if (e.buffer != currentBuffer()) {
            [e.panel setStatus:@"Switch back to the log these changes are for, then Apply." severity:2];
            return;
        }
        NppHandle h = currentScintilla();
        if (sci(h, SCI_GETREADONLY)) {
            [e.panel setStatus:@"This document is read-only." severity:2];
            return;
        }
        std::vector<bool> accepted = [e.panel accepted];
        adif::LintResult r = lintNow(h);  // a copy: the edits below change the document
        std::string_view text = docText(h);
        std::vector<adif::EnrichChange> verified;
        size_t skipped = 0;
        for (size_t i = 0; i < e.changes.size() && i < accepted.size(); ++i) {
            if (!accepted[i]) continue;
            adif::EnrichChange c = e.changes[i];
            // The log may have been edited since Find Data: apply only where the record still matches.
            bool ok = c.group >= 0 && (size_t)c.group < r.model.groups.size() && !r.model.groups[(size_t)c.group].header &&
                      adif::equalsNoCase(adif::groupValue(text, r.model, r.model.groups[(size_t)c.group], "CALL"), c.call) &&
                      adif::groupValue(text, r.model, r.model.groups[(size_t)c.group], c.field) == c.current;
            if (ok) verified.push_back(c);
            else ++skipped;
        }
        std::set<int> records;
        for (const adif::EnrichChange &c : verified) records.insert(c.group);
        std::vector<adif::TextEdit> edits = adif::enrichmentEdits(text, r.model, verified, lengthUnit(), docUtf8(h));
        std::vector<int> changedData;  // records whose QSO data changed: an earlier upload is out of date
        for (const adif::EnrichChange &c : verified)
            if (!adif::isTrackingField(c.field)) changedData.push_back(c.group);
        edits = adif::mergeEdits(edits, adif::markModified(text, r.model, changedData, lengthUnit(), docUtf8(h)));
        if (!edits.empty()) applyEdits(h, edits);
        validateNow(h, g.autoValidate);
        std::string status = trf("Applied {changes} changes to {records} records (one undo step).",
                                 {{"changes", std::to_string(verified.size())}, {"records", std::to_string(records.size())}});
        if (skipped) status += " " + trf("Skipped {n} whose record changed since Find Data.", {{"n", std::to_string(skipped)}});
        e.changes.clear();
        [e.panel setRows:std::vector<ADIFEnrichRow>()];
        [e.panel setStatus:@(status.c_str()) severity:skipped ? 1 : -1];
    } catch (...) {
        [e.panel setStatus:@"Something went wrong applying the changes." severity:2];
    }
}

static void openEnrich(ADIFSource source) {
    try {
        if (!g.enrich.panel) {
            g.enrich.panel = [[ADIFEnrichPanel alloc] init];
            g.enrich.panel.onOpenSettings = ^{
                openSettings(g.enrich.panel.source == ADIFSourceCountryData ? -3 : g.enrich.panel.source);
            };
            g.enrich.panel.onFind = ^{ enrichFind(); };
            g.enrich.panel.onCancel = ^{
                if (g.enrich.running) g.enrich.cancelled = true;
            };
            g.enrich.panel.onApply = ^{ enrichApply(); };
            g.enrich.panel.onChooseSource = ^(NSInteger chosen) { openEnrich((ADIFSource)chosen); };
        }
        if (g.enrich.running) {  // one lookup at a time
            [g.enrich.panel show];
            if (g.enrich.panel.source != source)
                [g.enrich.panel setStatus:@"Stop or finish the current lookup before switching source." severity:1];
            return;
        }
        adifhost::setSetting("enrichLast", std::to_string((long)source));
        if (g.enrich.panel.source != source || !g.enrich.panel.window.visible) {
            NSString *title = source == ADIFSourceQRZ          ? T(@"Enrich from QRZ.com")
                              : source == ADIFSourceHamQTH     ? T(@"Enrich from HamQTH")
                                                               : T(@"Enrich from Country Data");
            [g.enrich.panel setSource:source title:title];
            g.enrich.client = nil;
            g.enrich.changes.clear();
        }
        g.manualBuffers.insert(currentBuffer());
        [g.enrich.panel setTarget:documentName()];
        enrichUpdateAccount();
        [g.enrich.panel show];
    } catch (...) {
    }
}

// Enrich Log...: the source used last (QRZ.com at first); the window's popup switches.
static void cmdEnrich() {
    std::string last = adifhost::setting("enrichLast");
    long source = last.empty() ? ADIFSourceQRZ : std::atol(last.c_str());
    if (source == 8 || source == 9) source = ADIFSourceCountryData;  // its numbers before the upload accounts took them (1.7)
    if (source != ADIFSourceQRZ && source != ADIFSourceHamQTH && source != ADIFSourceCountryData) source = ADIFSourceQRZ;
    openEnrich((ADIFSource)source);
}

// ── Commands: settings and about ────────────────────────────────────────────

static void setCheckAdx(bool on) {
    g.checkAdx = on;
    saveSettings();
    schedule(0.05);
    refreshSettingsOptions();
}

static void setCheckLogOnOpen(bool on) {
    g.checkLogOnOpen = on;
    saveSettings();
    refreshSettingsOptions();
}

static void setAutoValidate(bool on) {
    g.autoValidate = on;
    setCheck(kCmdAutoValidate, on);
    saveSettings();
    schedule(0.05);
    refreshSettingsOptions();
}

static void cmdToggleAutoValidate() { setAutoValidate(!g.autoValidate); }

static std::string menuSectionName(NSString *identifier) {
    if ([identifier isEqualToString:@"org.nextpad.adiflint.section.operating"]) return menuNameText(tr("Logging & Operating"));
    if ([identifier isEqualToString:@"org.nextpad.adiflint.section.map"]) return menuNameText(tr("Map & Spots"));
    if ([identifier isEqualToString:@"org.nextpad.adiflint.section.validate"]) return menuNameText(tr("Validate & Repair"));
    if ([identifier isEqualToString:@"org.nextpad.adiflint.section.edit"]) return menuNameText(tr("Edit & Transform"));
    if ([identifier isEqualToString:@"org.nextpad.adiflint.section.organize"]) return menuNameText(tr("Organize & Manage Logs"));
    if ([identifier isEqualToString:@"org.nextpad.adiflint.section.explore"]) return menuNameText(tr("Explore & Analyze"));
    if ([identifier isEqualToString:@"org.nextpad.adiflint.section.integrations"]) return menuNameText(tr("QSL & Integrations"));
    if ([identifier isEqualToString:@"org.nextpad.adiflint.section.preferences"]) return menuNameText(tr("Preferences & Appearance"));
    if ([identifier isEqualToString:@"org.nextpad.adiflint.section.help"]) return menuNameText(tr("Help & About"));
    return {};
}

// The language changed: our items in the Plugins menu take their new names. The host builds
// the menu from the names it was given at start and has no message to rename one, so they are
// found in the app's menus: in the ADIF Lint menu and its submenus, by the names they have now.
static void retitleMenus() {
    workspace::retitleMenu();
    std::function<void(NSMenu *, bool)> walk = [&](NSMenu *menu, bool ours) {
        for (NSMenuItem *item in menu.itemArray) {
            if (ours)
                for (int i = 0; i < kCmdCount; ++i)
                    if (gMenuEnglish[i] && *gMenuEnglish[i] && [item.title isEqualToString:@(gMenuNames[i].c_str())]) {
                        gMenuNames[i] = menuName(gMenuEnglish[i]);
                        item.title = @(gMenuNames[i].c_str());
                        break;
                    }
            if (ours && item.identifier) {
                std::string title = menuSectionName(item.identifier);
                if (!title.empty()) {
                    item.title = @(title.c_str());
                    if (item.submenu) item.submenu.title = item.title;
                }
                if ([item.identifier isEqualToString:@"org.nextpad.adiflint.menu.reformat"]) {
                    item.title = @(menuNameText(tr("Reformat Log")).c_str());
                    item.submenu.title = item.title;
                }
            }
            if (item.submenu) walk(item.submenu, ours || [item.title isEqualToString:@(kPluginName)]);
        }
    };
    if (NSApp.mainMenu) walk(NSApp.mainMenu, false);
}

static NSMenu *findPluginMenu(NSMenu *root) {
    for (NSMenuItem *item in root.itemArray) {
        if ([item.title isEqualToString:@(kPluginName)] && item.submenu) return item.submenu;
        if (item.submenu)
            if (NSMenu *found = findPluginMenu(item.submenu)) return found;
    }
    return nil;
}

static void installPluginMenuStructure() {
    NSMenu *pluginMenu = NSApp.mainMenu ? findPluginMenu(NSApp.mainMenu) : nil;
    if (!pluginMenu) {
        NSLog(@"ADIF Lint could not find its host menu to install the menu sections.");
        return;
    }

    std::array<NSMenuItem *, kCmdCount> commands{};
    NSMutableArray<NSMenuItem *> *otherItems = [NSMutableArray array];
    std::function<void(NSMenu *)> collect = [&](NSMenu *menu) {
        for (NSMenuItem *item in menu.itemArray) {
            bool found = false;
            for (int i = 0; i < kCmdCount; ++i) {
                if (gMenuEnglish[i] && *gMenuEnglish[i] && [item.title isEqualToString:@(gMenuNames[i].c_str())]) {
                    commands[i] = item;
                    found = true;
                    break;
                }
            }
            if (!found && item.submenu)
                collect(item.submenu);
            else if (!found && !item.isSeparatorItem && item.title.length && !item.identifier)
                [otherItems addObject:item];
        }
    };
    collect(pluginMenu);
    for (int i = 0; i < kCmdCount; ++i) {
        if (gMenuEnglish[i] && *gMenuEnglish[i] && !commands[i]) {
            NSLog(@"ADIF Lint could not find menu command %@.", @(gMenuNames[i].c_str()));
            return;
        }
    }

    [pluginMenu removeAllItems];
    auto addSection = [&](NSString *identifier, bool first = false) {
        if (!first) [pluginMenu addItem:NSMenuItem.separatorItem];
        NSMenuItem *heading = [[NSMenuItem alloc] initWithTitle:@(menuSectionName(identifier).c_str()) action:nil keyEquivalent:@""];
        heading.identifier = identifier;
        heading.enabled = NO;
        [pluginMenu addItem:heading];
    };
    auto add = [&](int command) { [pluginMenu addItem:commands[command]]; };
    auto addSubmenuSection = [&](NSString *identifier, std::initializer_list<int> items) {
        NSMenuItem *section = [[NSMenuItem alloc] initWithTitle:@(menuSectionName(identifier).c_str()) action:nil keyEquivalent:@""];
        section.identifier = identifier;
        section.submenu = [[NSMenu alloc] initWithTitle:section.title];
        for (int command : items) [section.submenu addItem:commands[command]];
        [pluginMenu addItem:section];
        return section;
    };

    // Operating: a way of logging (the layout, an activation, a contest), and the layout's options.
    addSection(@"org.nextpad.adiflint.section.operating", true);
    add(kCmdStartLogging);
    add(kCmdStartActivation);
    add(kCmdStartContest);
    // New QSO opens with Start Logging and from its toolbar button, so the menu doesn't list it. It stays in the menu,
    // hidden, so the toolbar button and any shortcut set for it in Nextpad++ keep reaching it.
    commands[kCmdNewQso].hidden = YES;
    if (@available(macOS 13.0, *)) commands[kCmdNewQso].allowsKeyEquivalentWhenHidden = YES;
    add(kCmdNewQso);
    [pluginMenu addItem:workspace::optionsMenuItem()];
    [pluginMenu addItem:panels::menuItem()];  // Show or Hide each panel

    // Seeing what is out there: the log on the Map, who is on the air now, and the spots to hunt.
    addSection(@"org.nextpad.adiflint.section.map");
    add(kCmdMap);
    add(kCmdLiveMap);
    add(kCmdSpots);

    addSection(@"org.nextpad.adiflint.section.validate");
    add(kCmdCheckLog);
    add(kCmdNextProblem);
    add(kCmdPreviousProblem);
    add(kCmdFixLengths);

    // Changes to the log's data or layout, apart from checking and repairing it.
    [pluginMenu addItem:NSMenuItem.separatorItem];
    NSMenuItem *edit = addSubmenuSection(@"org.nextpad.adiflint.section.edit", {kCmdBulkEdit, kCmdTimeShift});
    [edit.submenu addItem:NSMenuItem.separatorItem];
    NSMenuItem *reformat = [[NSMenuItem alloc] initWithTitle:@(menuNameText(tr("Reformat Log")).c_str()) action:nil keyEquivalent:@""];
    reformat.identifier = @"org.nextpad.adiflint.menu.reformat";
    reformat.submenu = [[NSMenu alloc] initWithTitle:reformat.title];
    [reformat.submenu addItem:commands[kCmdReformatRecords]];
    [reformat.submenu addItem:commands[kCmdReformatFields]];
    [edit.submenu addItem:reformat];

    addSubmenuSection(@"org.nextpad.adiflint.section.organize", {kCmdOpenLog, kCmdSaveLogAs, kCmdOrganize, kCmdDupes, kCmdMerge, kCmdImport, kCmdExport});

    addSubmenuSection(@"org.nextpad.adiflint.section.explore",
                      {kCmdLogTable, kCmdSummary, kCmdWorkedBefore, kCmdTracker});

    addSubmenuSection(@"org.nextpad.adiflint.section.integrations", {kCmdUpload, kCmdAwards, kCmdEnrich, kCmdMonitor});

    // Record Panel, Check ADI Files While Typing, Offline Mode and Night Mode are switches in Settings (Editor, Preferences):
    // their commands stay (Nextpad++'s Shortcut Mapper can bind them) but have no place in the menu.

    addSection(@"org.nextpad.adiflint.section.help");
    add(kCmdSettings);  // above About, as in a Mac app's own menu
    add(kCmdAbout);
    for (NSMenuItem *item in otherItems) [pluginMenu addItem:item];

    // The commands in the menu, in its order, for Keyboard Shortcuts: the ones kept there go on those without one.
    std::vector<shortcuts::Command> placed;
    std::function<void(NSMenu *)> walk = [&](NSMenu *menu) {
        for (NSMenuItem *item in menu.itemArray) {
            if (item.submenu) walk(item.submenu);
            for (int i = 0; i < kCmdCount; ++i)
                if (commands[i] == item && gMenuEnglish[i] && *gMenuEnglish[i]) placed.push_back({gMenuEnglish[i], item});
        }
    };
    walk(pluginMenu);
    shortcuts::setCommands(std::move(placed));
}

// Open Log... and Save Log As...: Nextpad++'s own Open and Save dialogs can't be told about log files (its plugin interface,
// NppPluginInterfaceMac.h, has no message for their file types or default extension), so ADIF Lint has its own. Open
// lists the formats hams' loggers use (ADIF .adi and .adif, ADX, Cabrillo .cbr and .log, EDI, CSV); Save writes ADIF,
// .adi unless another of ADIF's is chosen. The files open, and save, in Nextpad++ as any other (NPPM_DOOPEN,
// NPPM_SAVECURRENTFILEAS).
static NSArray<UTType *> *logTypes(NSArray<NSString *> *extensions) {
    NSMutableArray<UTType *> *types = [NSMutableArray array];
    for (NSString *ext in extensions)
        if (UTType *t = [UTType typeWithFilenameExtension:ext]) [types addObject:t];
    return types;
}

static void cmdOpenLog() {
    std::vector<std::string> files;
    if (const char *test = getenv("ADIFLINT_TEST_OPEN_LOG")) files.push_back(test);
    else {
        NSOpenPanel *p = [NSOpenPanel openPanel];
        p.message = T(@"Open a log: ADIF (.adi, .adif), ADX, Cabrillo (.cbr, .log), EDI or CSV");
        p.allowedContentTypes = logTypes(@[ @"adi", @"adif", @"adx", @"cbr", @"log", @"edi", @"csv" ]);
        p.allowsMultipleSelection = YES;
        p.canChooseDirectories = NO;
        if ([p runModal] != NSModalResponseOK) return;
        for (NSURL *u in p.URLs) files.push_back(ADIFStd(u.path));
    }
    for (const std::string &f : files) adifhost::openFile(f, false);
}

static void cmdSaveLogAs() {
    std::string file;
    std::string now = currentPath();
    if (const char *test = getenv("ADIFLINT_TEST_SAVE_LOG")) file = test;
    else {
        NSSavePanel *p = [NSSavePanel savePanel];
        p.message = T(@"Save the log as ADIF");
        p.allowedContentTypes = logTypes(@[ @"adi", @"adif", @"adx" ]);  // the first is the one a new name takes
        NSString *name = now.empty() ? T(@"Log") : ADIFString(now).lastPathComponent.stringByDeletingPathExtension;
        p.nameFieldStringValue = [name stringByAppendingPathExtension:@"adi"];
        if (!now.empty()) p.directoryURL = [NSURL fileURLWithPath:ADIFString(now).stringByDeletingLastPathComponent];
        if ([p runModal] != NSModalResponseOK || !p.URL) return;
        file = ADIFStd(p.URL.path);
    }
    if (!file.empty() && !app(NPPM_SAVECURRENTFILEAS, 0, (intptr_t)file.c_str()) && !getenv("ADIFLINT_TEST_SAVE_LOG")) {
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = T(@"Nextpad++ didn't save the log there.");
        alert.informativeText = T(@"Use File, Save As in Nextpad++ instead.");
        [alert runModal];
    }
}

// Offline Mode (the menu item and Settings): the tick and the Settings box follow the setting.
static void cmdToggleOffline() { ADIFSetOffline(!ADIFOffline()); }

// Settings → Map Detail: the regions to choose from, and the ones downloaded.
// Look up's callbooks in the order of Accounts, with the default marked: the first callbook account that is on, which
// Look up starts with (dragging another above it in Settings changes it).
static void refreshLookupAccounts(bool startWithDefault) {
    if (!g.qso) return;
    NSMutableArray<NSNumber *> *order = [NSMutableArray array];
    for (const ADIFAccountRef &a : ADIFAccounts())
        if (a.label.empty() && (a.source == ADIFSourceQRZ || a.source == ADIFSourceHamQTH))
            [order addObject:@(a.source == ADIFSourceQRZ ? 2 : 3)];
    for (NSNumber *tag in @[ @2, @3 ])
        if (![order containsObject:tag]) [order addObject:tag];
    int source = ADIFLookupDefault();
    NSInteger tag = source == ADIFSourceQRZ ? 2 : source == ADIFSourceHamQTH ? 3 : -1;
    [g.qso setLookupOrder:order default:tag];
    if (startWithDefault && tag > 0 && g.qso.lookupSource != tag) {
        g.qso.lookupSource = tag;
        adifhost::setSetting("qsoLookup", tag == 2 ? "qrz" : "hamqth");
        g.lookup.call.clear();
        runLookup();
    }
}

static void refreshMapDetail() {
    if (!g.settings) return;
    std::array<double, 4> box{};
    NSMutableArray *choices = [NSMutableArray array], *levels = [NSMutableArray array], *have = [NSMutableArray array];
    for (const mapdetail::Choice &c : mapdetail::choices(worldmap::shownArea(&box))) [choices addObject:@[ @(c.id.c_str()), @(c.name.c_str()) ]];
    for (const mapdetail::Level &l : mapdetail::levels())
        [levels addObject:@[ @(l.zoom), @(tr(l.title).c_str()), @(tr(l.word).c_str()), @(tr(l.what).c_str()) ]];
    for (const mapdetail::Region &r : mapdetail::regions()) {
        const mapdetail::Level *level = mapdetail::levelAt(r.maxZoom);
        NSString *summary = level ? TF(@"{level}: {name}", @{@"level" : @(tr(level->word).c_str()), @"name" : @(tr(level->name).c_str())}) : @"";
        NSString *size = [NSByteCountFormatter stringFromByteCount:(long long)r.bytes countStyle:NSByteCountFormatterCountStyleFile];
        NSBezierPath *outline = mapdetail::outlinePath(r);
        [have addObject:@[ @(r.path.c_str()), @(r.name.c_str()), summary, size, outline ?: [NSNull null] ]];
    }
    [g.settings setMapDetailChoices:choices levels:levels installed:have];
}
static void cmdStartLogging() {
    if (workspace::openLogging()) worldmap::showForLogging();
}

// Start Contest...: as Start Activation, the logging layout first, then the contest's setup.
static void cmdStartContest() {
    workspace::openContest();
    contest::cmdContest();
}

static void cmdToggleNight() { ADIFSetNightMode(!ADIFNightMode()); }

static void offlineChanged() {
    setCheck(kCmdOffline, ADIFOffline());
    [g.settings setOffline:ADIFOffline()];
}

static void setColour(bool on) {
    g.colour = on;
    saveSettings();
    try {
        NppHandle h = currentScintilla();
        if (!g.colour) clearColours(h);
        else if (isAdifBuffer(currentBuffer())) {
            freshLint(h);
            styleIndicators(h);
            paintColours(h);
        }
    } catch (...) {
    }
}

static void setAutocomplete(bool on) {
    g.autocomplete = on;
    saveSettings();
    endList();
    g.pending.active = false;
}

static void setCountCharacters(bool on) {
    g.countCharacters = on;
    saveSettings();
    if (isAdifBuffer(currentBuffer())) {
        try {
            validateNow(currentScintilla(), true);
        } catch (...) {
        }
    }
}

static void cmdAbout() {
    if (getenv("ADIFLINT_TEST_LANG_REPORT")) return;  // the language report opens every command; About is a modal alert nothing would close
    NSAlert *alert = [[NSAlert alloc] init];
    alert.messageText = [NSString stringWithFormat:T(@"ADIF Lint %s"), ADIFLINT_VERSION];
    alert.informativeText = [NSString
        stringWithFormat:
            T(@"Checks and edits ADIF %s (%s) .adi amateur-radio logs: problems marked as you type (red error, "
            @"orange warning, blue note; hover to read), Check Log with repairs, Fix Lengths, syntax colouring, Reformat, "
            @"autocomplete and "
            @"the Record Panel.\n\n"
            @"Logging and log tools: New QSO with callsign lookup and POTA/WWFF spots; a Log Table that edits like "
            @"a spreadsheet; Summary, Activation Tracker and export for POTA, WWFF and SOTA; Worked Before; Bulk Edit "
            @"and Time Shift; sorting, duplicates, merge, CSV and Cabrillo. Every change is one undo step.\n\n"
            @"Online services: import your QSOs and confirmations from LoTW, QRZ.com Logbook and eQSL; enrich from "
            @"QRZ.com, HamQTH or offline country data; upload to QRZ.com Logbook, LoTW (TQSL), Club Log and eQSL, sent "
            @"only when you press Upload. Accounts stay in your macOS Keychain.\n\n"
            @"Free software under the GNU GPL v3. Country data by Jim Reisert AD1C (MIT licence)."),
            adif::specVersion(), adif::specDate()];
    [alert addButtonWithTitle:@"OK"];
    [alert addButtonWithTitle:T(@"Project Page")];
    [alert addButtonWithTitle:T(@"ADIF Specification")];
    NSModalResponse r = [alert runModal];
    NSString *url = r == NSAlertSecondButtonReturn  ? @(kProjectUrl)
                    : r == NSAlertThirdButtonReturn ? @"https://www.adif.org/317/ADIF_317.htm"
                                                    : nil;
    if (url) ADIFOpenURL(url);
}

// ── Hover ───────────────────────────────────────────────────────────────────

static void onDwellStart(intptr_t pos) {
    if (pos < 0 || g.lastBuffer != currentBuffer() || g.last.diagnostics.empty()) return;
    NppHandle h = currentScintilla();
    if (!lastIsFresh(h) || sci(h, SCI_AUTOCACTIVE)) return;
    std::string text;
    int shown = 0;
    for (const adif::Diagnostic &d : g.last.diagnostics) {
        if ((intptr_t)d.start > pos) break;  // sorted by start
        if (pos >= (intptr_t)d.end) continue;
        if (shown == 3) {
            text += "\n" + tr("(more problems here)");
            break;
        }
        text += (text.empty() ? "" : "\n") + wrap(severityLabel(d.severity) + d.message);
        ++shown;
    }
    if (text.empty()) return;
    showTip(h, pos, text);
    g.tipFromDwell = true;
}

static void onDwellEnd() {
    if (!g.tipFromDwell) return;
    g.tipFromDwell = false;
    sci(currentScintilla(), SCI_CALLTIPCANCEL);
}

// ── Plugin exports ──────────────────────────────────────────────────────────

static void setItem(int i, const char *name, PFUNCPLUGINCMD fn, bool checked = false) {
    gMenuEnglish[i] = name;
    gMenuNames[i] = *name ? menuName(name) : "";
    std::strncpy(funcItem[i]._itemName, gMenuNames[i].c_str(), NPP_MENU_ITEM_SIZE - 1);
    funcItem[i]._pFunc = fn;
    funcItem[i]._init2Check = checked;
    funcItem[i]._pShKey = nullptr;  // the host ignores plugin default shortcuts
}

extern "C" NPP_EXPORT void setInfo(NppData data) {
    nppData = data;
    std::memset(funcItem, 0, sizeof funcItem);
    loadSettings();
    ADIFLoadLanguage();
    setItem(kCmdNewQso, "New QSO...", cmdNewQso);
    setItem(kCmdSpots, "Spots & Hunting...", logtools::cmdPotaSpots);
    setItem(kCmdStartActivation, "Start Activation...", station::cmdStartActivation);
    setItem(kCmdStartLogging, "Start Logging", cmdStartLogging, false);
    setItem(kSepValidate, "", nullptr);
    setItem(kCmdCheckLog, "Check Log...", checklog::cmdCheckLog);
    setItem(kCmdNextProblem, "Next Problem", cmdNextProblem);
    setItem(kCmdPreviousProblem, "Previous Problem", cmdPreviousProblem);
    setItem(kCmdFixLengths, "Fix Field Lengths", cmdFixLengths);
    setItem(kCmdBulkEdit, "Bulk Edit...", logtools::cmdBulkEdit);
    setItem(kCmdTimeShift, "Shift QSO Times...", logtools::cmdTimeShift);
    setItem(kSepManage, "", nullptr);
    setItem(kCmdOrganize, "Sort & Organize...", logtools::cmdOrganize);
    setItem(kCmdDupes, "Remove Duplicates...", logtools::cmdRemoveDuplicates);
    setItem(kCmdMerge, "Compare and Merge Logs...", logtools::cmdCompareLogs);
    setItem(kCmdImport, "Import...", families::cmdImport);
    setItem(kCmdExport, "Export...", families::cmdExport);
    setItem(kCmdReformatRecords, "Reformat: One Record per Line", cmdReformatRecords);
    setItem(kCmdReformatFields, "Reformat: One Field per Line", cmdReformatFields);
    setItem(kSepExplore, "", nullptr);
    setItem(kCmdLogTable, "Log Table...", logtools::cmdLogTable);
    setItem(kCmdSummary, "Log Summary...", logtools::cmdSummary);
    setItem(kCmdWorkedBefore, "Worked Before...", logtools::cmdWorkedBefore);
    setItem(kCmdMap, "Map & Explorer...", worldmap::cmdMap);
    setItem(kCmdTracker, "Activation Tracker...", logtools::cmdActivationTracker);
    setItem(kSepIntegrations, "", nullptr);
    setItem(kCmdUpload, "Uploads & Confirmations...", uploads::cmdQslSync);
    setItem(kCmdEnrich, "Enrich Log...", cmdEnrich);
    setItem(kCmdMonitor, "Sync Activity...", monitor::cmdMonitor);
    setItem(kSepPreferences, "", nullptr);
    setItem(kCmdSettings, "Settings...", cmdSettings);
    setItem(kCmdRecordPanel, "Record Panel", cmdRecordPanel, g.panelWanted);
    setItem(kCmdAutoValidate, "Check ADI Files While Typing", cmdToggleAutoValidate, g.autoValidate);
    setItem(kCmdOffline, "Offline Mode", cmdToggleOffline, ADIFOffline());
    setItem(kCmdNight, "Night Mode", cmdToggleNight, ADIFNightMode());
    setItem(kSepHelp, "", nullptr);
    setItem(kCmdAbout, "About ADIF Lint...", cmdAbout);
    setItem(kCmdLiveMap, "Live Map...", worldmap::cmdLiveMap);
    setItem(kCmdStartContest, "Start Contest...", cmdStartContest);
    setItem(kCmdAwards, "Awards...", awards::cmdAwards);
    setItem(kCmdOpenLog, "Open Log...", cmdOpenLog);
    setItem(kCmdSaveLogAs, "Save Log As...", cmdSaveLogAs);
}

extern "C" NPP_EXPORT const char *getName() { return kPluginName; }

extern "C" NPP_EXPORT FuncItem *getFuncsArray(int *nbF) {
    *nbF = kCmdCount;
    return funcItem;
}

extern "C" NPP_EXPORT void beNotified(SCNotification *n) {
    if (!n) return;
    try {
        switch (n->nmhdr.code) {
            case NPPN_READY: {
                int start = 0;
                if (app(NPPM_ALLOCATEINDICATOR, kIndCount, (intptr_t)&start)) g.indicatorBase = start;
                loadSettings();  // in case the config dir was not ready during setInfo
                setCheck(kCmdAutoValidate, g.autoValidate);
                setCheck(kCmdRecordPanel, g.panelWanted);
                setCheck(kCmdOffline, ADIFOffline());
                setCheck(kCmdNight, ADIFNightMode());
                installPluginMenuStructure();
                static id languageObservers[2];
                if (!languageObservers[0]) {
                    // Nextpad++ posts this when its language changes (Settings → Preferences).
                    languageObservers[0] = [[NSNotificationCenter defaultCenter] addObserverForName:@"NPPLocalizationChanged"
                                                                                             object:nil
                                                                                              queue:nil
                                                                                         usingBlock:^(NSNotification *) {
                                                                                             ADIFLoadLanguage();
                                                                                             [g.settings setLanguage:ADIFString(adifhost::setting("uiLanguage"))];
                                                                                             shortcuts::restore();  // the menus may be new
                                                                                         }];
                    languageObservers[1] = [[NSNotificationCenter defaultCenter] addObserverForName:ADIFLanguageChangedNotification
                                                                                             object:nil
                                                                                              queue:nil
                                                                                         usingBlock:^(NSNotification *) {
                                                                                             retitleMenus();
                                                                                             // The problems are worded in the language
                                                                                             // they were found in: find them again.
                                                                                             g.lastLength = -1;
                                                                                             runScheduled();
                                                                                         }];
                }
                static id detailObserver;
                if (!detailObserver)
                    detailObserver = [[NSNotificationCenter defaultCenter] addObserverForName:ADIFMapDetailChangedNotification
                                                                                       object:nil
                                                                                        queue:nil
                                                                                   usingBlock:^(NSNotification *) {
                                                                                       worldmap::detailChanged();
                                                                                       refreshMapDetail();
                                                                                   }];
                static id offlineObserver;
                if (!offlineObserver)
                    offlineObserver = [[NSNotificationCenter defaultCenter] addObserverForName:ADIFOfflineChangedNotification
                                                                                        object:nil
                                                                                         queue:nil
                                                                                    usingBlock:^(NSNotification *) { offlineChanged(); }];
                static id nightObserver;
                if (!nightObserver)
                    nightObserver = [[NSNotificationCenter defaultCenter] addObserverForName:ADIFNightModeChangedNotification
                                                                                      object:nil
                                                                                       queue:nil
                                                                                  usingBlock:^(NSNotification *) { setCheck(kCmdNight, ADIFNightMode()); }];
                for (NppHandle h : {nppData._scintillaMainHandle, nppData._scintillaSecondHandle}) {
                    sci(h, SCI_SETMOUSEDWELLTIME, kDwellMs);
                    styleIndicators(h);
                }
                g.ready = true;
                logtools::setIndexListener(^{
                    if (qsoVisible()) scheduleQsoCheck();
                });
                logtools::setSpotHandler(^(const std::vector<std::pair<std::string, std::string>> &fields) { useSpot(fields); });
                worldmap::setSpotHandler(^(const std::vector<std::pair<std::string, std::string>> &fields) { useSpot(fields); });
                if (g.panelWanted) showPanel(true);
                schedule(0.1);
                dispatch_async(dispatch_get_main_queue(), ^{ monitor::startIfWanted(); });
                [NSNotificationCenter.defaultCenter addObserverForName:ADIFRadioChangedNotification object:nil queue:NSOperationQueue.mainQueue
                                                            usingBlock:^(NSNotification *) { followRadio(); }];
                dispatch_async(dispatch_get_main_queue(), ^{ radio::startIfWanted(); });
                dispatch_async(dispatch_get_main_queue(), ^{ localdb::startIfWanted(); });
                dispatch_async(dispatch_get_main_queue(), ^{ syncengine::startIfWanted(); });  // after the database
                dispatch_async(dispatch_get_main_queue(), ^{ adifupdates::startIfWanted(); });  // a newer ADIF version, kept or looked for
                station::applyDefaultProfile();  // the default profile is the one in use at first
                ADIFNightStart();
                // First run: a welcome in Settings, asking for the station (never during the tests'
                // offline runs unless they ask for it).
                if (g.firstRun && (!ADIFLookupFakeMode() || getenv("ADIFLINT_TEST_WELCOME"))) {
                    g.firstRun = false;
                    adifhost::setSetting("firstRunDone", "1");
                    dispatch_async(dispatch_get_main_queue(), ^{
                        openSettings(-1);
                        [g.settings showWelcome];
                    });
                }
                break;
            }
            case NPPN_TBMODIFICATION:
                // Toolbar buttons: <hint>.png and <hint>_dark.png in the plugin folder.
                app(NPPM_ADDTOOLBARICON_FORDARKMODE, (uintptr_t)funcItem[kCmdNewQso]._cmdID, (intptr_t) "toolbar-newqso.png");
                app(NPPM_ADDTOOLBARICON_FORDARKMODE, (uintptr_t)funcItem[kCmdLogTable]._cmdID, (intptr_t) "toolbar-table.png");
                app(NPPM_ADDTOOLBARICON_FORDARKMODE, (uintptr_t)funcItem[kCmdCheckLog]._cmdID, (intptr_t) "toolbar-check.png");
                app(NPPM_ADDTOOLBARICON_FORDARKMODE, (uintptr_t)funcItem[kCmdSpots]._cmdID, (intptr_t) "toolbar-spots.png");
                break;
            case NPPN_SHUTDOWN:
                g.ready = false;
                monitor::shutdown();
                syncengine::shutdown();
                radio::shutdown();
                localdb::shutdown();
                if (g.panelHandle) app(NPPM_DMM_UNREGISTERPANEL, (uintptr_t)g.panelHandle);
                g.panelHandle = 0;
                break;
            case NPPN_BUFFERACTIVATED:
            case NPPN_FILESAVED:  // a document saved as .adi starts being checked
                endList();
                g.pending.active = false;
                schedule(0.05);
                if (qsoVisible()) {
                    refreshQsoTarget();
                    scheduleQsoCheck();
                }
                // A file opened for an activation: New QSO opens on it.
                if (!g.pendingOpen.empty() && currentPath() == g.pendingOpen) {
                    g.pendingOpen.clear();
                    cmdNewQso();
                }
                if (enrichVisible() && !g.enrich.running) [g.enrich.panel setTarget:documentName()];
                logtools::bufferActivated();
                uploads::documentChanged();
                imports::documentChanged();
                checklog::documentChanged();
                awards::documentChanged();
                monitor::documentActivated();
                // A file's first activation is its opening: Check Log opens for an ADI file, when Settings asks for it.
                if (n->nmhdr.code == NPPN_BUFFERACTIVATED && g.openedBuffers.insert(currentBuffer()).second && g.ready && g.checkLogOnOpen &&
                    isAdiPath(currentPath()))
                    checklog::cmdCheckLog();
                break;
            case NPPN_FILECLOSED:  // the buffer's id may be reused by a later file, which must count as opened again
                g.openedBuffers.erase((intptr_t)n->nmhdr.idFrom);
                break;
            case NPPN_DARKMODECHANGED:
                for (NppHandle h : {nppData._scintillaMainHandle, nppData._scintillaSecondHandle}) styleIndicators(h);
                break;
            case SCN_MODIFIED:
                if (g.ready && (n->modificationType & (SC_MOD_INSERTTEXT | SC_MOD_DELETETEXT))) {
                    ++g.editCount;
                    noteEdit(n);
                    schedule(0.4);
                }
                break;
            case SCN_UPDATEUI:
                if (!g.ready) break;
                if (n->updated & SC_UPDATE_V_SCROLL) schedulePaint();
                if (n->updated & SC_UPDATE_SELECTION) {
                    schedulePanelRefresh();
                    checkPendingLeft();
                }
                break;
            case SCN_CHARADDED:
                if (g.ready) onCharAdded(n->ch);
                break;
            case SCN_AUTOCSELECTION:
                onListSelection(n->text, n->position);
                break;
            case SCN_AUTOCCANCELLED:
                onListCancelled();
                break;
            case SCN_DWELLSTART:
                onDwellStart(n->position);
                break;
            case SCN_DWELLEND:
                onDwellEnd();
                break;
            default:
                break;
        }
    } catch (...) {
    }
}

extern "C" NPP_EXPORT intptr_t messageProc(uint32_t, uintptr_t, intptr_t) { return TRUE; }
