// The host and Scintilla helpers, and what PluginHost.h offers the other plugin files.
#import "Foundation/PluginHost.h"

#import <Cocoa/Cocoa.h>

#import "Foundation/L10n.h"
#import "Panels/Qso/QsoPanel.h"
#import "PluginState.h"
#import "Settings/SettingsPanel.h"
#import "Foundation/Strings.h"
#import "Windowing/Panels.h"
#include "NppPluginInterfaceMac.h"
#include "Scintilla.h"
#include "adif_adx.h"
#include "adif_edit.h"
#include "adif_lint.h"
#include "adif_spec.h"

#include <algorithm>
#include <cctype>
#include <cstring>
#include <fstream>
#include <functional>
#include <set>
#include <string>
#include <string_view>
#include <vector>

using namespace pluginstate;

// ── Host and Scintilla helpers ──────────────────────────────────────────────

namespace pluginstate {

intptr_t app(uint32_t msg, uintptr_t wp, intptr_t lp) {
    return nppData._sendMessage(nppData._nppHandle, msg, wp, lp);
}

NppHandle currentScintilla() {
    int which = -1;
    app(NPPM_GETCURRENTSCINTILLA, 0, (intptr_t)&which);
    return which == 1 ? nppData._scintillaSecondHandle : nppData._scintillaMainHandle;
}

intptr_t sci(NppHandle h, uint32_t msg, uintptr_t wp, intptr_t lp) {
    return nppData._sendMessage(h, msg, wp, lp);
}

intptr_t currentBuffer() { return app(NPPM_GETCURRENTBUFFERID); }

std::string currentPath() {
    char buf[2048] = {0};  // the host writes up to 1024 bytes
    app(NPPM_GETFULLCURRENTPATH, sizeof buf, (intptr_t)buf);
    return buf;
}

// ADIF §IV.A: ADI files use .adi; applications should also accept .adif.
bool isAdiPath(const std::string &path) {
    size_t dot = path.find_last_of('.');
    if (dot == std::string::npos || path.find('/', dot) != std::string::npos) return false;
    std::string ext = path.substr(dot + 1);
    return adif::equalsNoCase(ext, "adi") || adif::equalsNoCase(ext, "adif");
}

std::string_view docText(NppHandle h) {
    intptr_t len = sci(h, SCI_GETLENGTH);
    const char *p = (const char *)sci(h, SCI_GETCHARACTERPOINTER);
    if (!p || len <= 0) return {};
    return std::string_view(p, (size_t)len);
}

// ADIF §IV.B: ADX files use .adx. One checked on request is ADX when it reads as XML.
// ADIF Lint checks ADX files (adif_adx.h); its tools that read and change records
// work on ADI files, so an ADX buffer is never an ADIF buffer to them.
bool isAdxBuffer(intptr_t buffer) {
    std::string path = currentPath();
    size_t dot = path.find_last_of('.');
    if (dot != std::string::npos && path.find('/', dot) == std::string::npos && adif::equalsNoCase(path.substr(dot + 1), "adx")) return true;
    return g.manualBuffers.count(buffer) && adif::isAdx(docText(currentScintilla()));
}

bool isAdifBuffer(intptr_t buffer) { return (g.manualBuffers.count(buffer) || isAdiPath(currentPath())) && !isAdxBuffer(buffer); }

bool docUtf8(NppHandle h) { return sci(h, SCI_GETCODEPAGE) == SC_CP_UTF8; }

adif::LengthUnit lengthUnit() {
    return g.countCharacters ? adif::LengthUnit::Characters : adif::LengthUnit::Bytes;
}

std::string eolString(NppHandle h) {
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

void loadSettings() {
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

void saveSettings() {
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

std::string upperAscii(std::string s) {
    for (char &c : s) c = (char)std::toupper((unsigned char)c);
    return s;
}

std::string trimmed(std::string_view s) {
    size_t b = s.find_first_not_of(" \t\r\n"), e = s.find_last_not_of(" \t\r\n");
    return b == std::string_view::npos ? std::string() : std::string(s.substr(b, e - b + 1));
}

void setCheck(int item, bool on) { app(NPPM_SETMENUITEMCHECK, (uintptr_t)funcItem[item]._cmdID, on); }

// Call tips do not wrap, so wrap long messages for readability.
std::string wrap(const std::string &s, size_t width) {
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

void showTip(NppHandle h, intptr_t pos, const std::string &text) {
    sci(h, SCI_CALLTIPSHOW, (uintptr_t)pos, (intptr_t)text.c_str());
}

std::string severityLabel(adif::Severity s) {
    switch (s) {
        case adif::Severity::Error: return tr("Error: ");
        case adif::Severity::Warning: return tr("Warning: ");
        case adif::Severity::Info: return tr("Note: ");
    }
    return "";
}

// ADX files are checked, not changed: the tools that change a log work on ADI records.
bool refuseAdx(NppHandle h) {
    if (!isAdxBuffer(currentBuffer())) return false;
    showTip(h, sci(h, SCI_GETCURRENTPOS),
            wrap(tr("ADIF Lint: this is an ADX file. ADIF Lint checks it, but the tools that change a log work on ADI (.adi) files.")));
    return true;
}

// Apply edits (sorted by position, non-overlapping) as one undo step.
// `byUser`: an edit you made through the plugin (Record Panel, autocomplete), which
// counts as hand editing for the upload status; other plugin edits mark it themselves.
void applyEdits(NppHandle h, const std::vector<adif::TextEdit> &edits, bool byUser) {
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
void noteEdit(const SCNotification *n) {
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

}  // namespace pluginstate

// ── PluginHost: what the other plugin files use ─────────────────────────────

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
NSString *logLine() { return TF(@"Log: {name}", @{@"name" : ADIFString(documentName())}); }
bool hasRecords(const adif::LintResult &r) { return adif::recordCount(r.model) > 0; }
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
