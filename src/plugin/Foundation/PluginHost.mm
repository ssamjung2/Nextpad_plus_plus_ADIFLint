// The host and Scintilla helpers, ADIFLint.ini, and the rest of what PluginHost.h offers that needs only the host (the
// shell defines the calls that reach the editor, Settings and the panels).
#import "Foundation/PluginHost.h"
#import "Foundation/PluginHostInternal.h"

#import <Cocoa/Cocoa.h>

#import "Foundation/L10n.h"
#import "Foundation/Strings.h"
#include "NppPluginInterfaceMac.h"
#include "Scintilla.h"
#include "adif_edit.h"
#include "adif_lint.h"
#include "adif_spec.h"

#include <algorithm>
#include <cstdint>
#include <cstring>
#include <ctime>
#include <fstream>
#include <functional>
#include <map>
#include <set>
#include <string>
#include <string_view>
#include <vector>

NppData nppData;

NSString *const ADIFDocumentChangedNotification = @"ADIFDocumentChanged";
NSString *const ADIFDocumentIsAdiKey = @"adi";

// ── Host and Scintilla helpers ──────────────────────────────────────────────

namespace adifhost {

static Options gOptions;
static std::map<std::string, std::string> gExtra;  // other key=value settings (setting())
static bool gFileVersion = false;  // check each log against the ADIF version it declares (Settings, Check Log)
static bool gReady = false;
static uint64_t gEditCount = 0;  // SCN_MODIFIED insert/delete seen

intptr_t app(uint32_t msg, uintptr_t wp, intptr_t lp) {
    return nppData._sendMessage(nppData._nppHandle, msg, wp, lp);
}

NppHandle scintilla() {
    int which = -1;
    app(NPPM_GETCURRENTSCINTILLA, 0, (intptr_t)&which);
    return which == 1 ? nppData._scintillaSecondHandle : nppData._scintillaMainHandle;
}

intptr_t sci(NppHandle h, uint32_t msg, uintptr_t wp, intptr_t lp) {
    return nppData._sendMessage(h, msg, wp, lp);
}

intptr_t buffer() { return app(NPPM_GETCURRENTBUFFERID); }

std::string path() {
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

std::string_view text(NppHandle h) {
    intptr_t len = sci(h, SCI_GETLENGTH);
    const char *p = (const char *)sci(h, SCI_GETCHARACTERPOINTER);
    if (!p || len <= 0) return {};
    return std::string_view(p, (size_t)len);
}

bool utf8(NppHandle h) { return sci(h, SCI_GETCODEPAGE) == SC_CP_UTF8; }

adif::LengthUnit lengthUnit() {
    return gOptions.countCharacters ? adif::LengthUnit::Characters : adif::LengthUnit::Bytes;
}

std::string eol(NppHandle h) {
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
void applySpecVersion() {
    auto it = gExtra.find("adifVersion");
    std::string v = it == gExtra.end() ? std::string() : it->second;
    gFileVersion = v == "file";
    adif::useSpecVersion(v.empty() || gFileVersion ? SIZE_MAX : adif::findSpecVersion(v));
}

void loadSettings() {
    std::string path = configPath();
    if (path.empty()) return;
    std::ifstream in(path);
    gOptions.firstRun = !in;  // no settings file yet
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
            if (!kOwn.count(key) && !kGone.count(key)) gExtra[key] = line.substr(eq + 1);
        }
        flag("autoValidate", gOptions.autoValidate);
        flag("colour", gOptions.colour);
        flag("autocomplete", gOptions.autocomplete);
        flag("countCharacters", gOptions.countCharacters);
        flag("checkAdx", gOptions.checkAdx);
        flag("checkLogOnOpen", gOptions.checkLogOnOpen);
        flag("recordPanel", gOptions.panelWanted);
        flag("qsoCarryHidden", gOptions.qsoCarryHidden);
        if (line.rfind("qsoFields=", 0) == 0) {
            gOptions.qsoFieldList.clear();
            std::string list = line.substr(10), item;
            for (size_t i = 0; i <= list.size(); ++i) {
                if (i == list.size() || list[i] == ',') {
                    if (!item.empty()) gOptions.qsoFieldList.push_back(item);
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
    out << "autoValidate=" << gOptions.autoValidate << "\n"
        << "colour=" << gOptions.colour << "\n"
        << "autocomplete=" << gOptions.autocomplete << "\n"
        << "countCharacters=" << gOptions.countCharacters << "\n"
        << "checkAdx=" << gOptions.checkAdx << "\n"
        << "checkLogOnOpen=" << gOptions.checkLogOnOpen << "\n"
        << "recordPanel=" << gOptions.panelWanted << "\n"
        << "qsoCarryHidden=" << gOptions.qsoCarryHidden << "\n"
        << "qsoFields=";
    for (size_t i = 0; i < gOptions.qsoFieldList.size(); ++i) out << (i ? "," : "") << gOptions.qsoFieldList[i];
    out << "\n";
    for (const auto &kv : gExtra)
        if (kv.second.find('\n') == std::string::npos) out << kv.first << "=" << kv.second << "\n";
}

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

}  // namespace adifhost

// ── PluginHost: what the other plugin files use ─────────────────────────────

namespace adifhost {
std::string documentName() {
    std::string path = adifhost::path();
    size_t slash = path.find_last_of('/');
    return path.empty() ? adif::i18n::tr("an untitled document") : path.substr(slash == std::string::npos ? 0 : slash + 1);
}
std::string utcNow(const char *format) {
    std::time_t now = std::time(nullptr);
    std::tm utc{};
    gmtime_r(&now, &utc);
    char buf[32];
    std::strftime(buf, sizeof buf, format, &utc);
    return buf;
}
// "1 record", "3 records", in the language in use: the tables' key is "{n} record|{n} records".
std::string plural(size_t n, const char *word) {
    return adif::i18n::trp(std::string("{n} ") + word, std::string("{n} ") + word + "s", (long long)n);
}
adif::LintResult lintText(std::string_view text) {
    adif::LintOptions opt;
    opt.lengthUnit = lengthUnit();
    opt.buildModel = true;
    opt.fileVersion = gFileVersion;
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
bool readOnly(NppHandle h) { return sci(h, SCI_GETREADONLY) != 0; }
void showTip(NppHandle h, const std::string &text) { showTip(h, sci(h, SCI_GETCURRENTPOS), wrap(text)); }
void goTo(NppHandle h, size_t pos, bool focus) {
    intptr_t line = sci(h, SCI_LINEFROMPOSITION, pos);
    sci(h, SCI_ENSUREVISIBLEENFORCEPOLICY, (uintptr_t)line);
    sci(h, SCI_GOTOPOS, pos);
    sci(h, SCI_SCROLLCARET);
    if (focus) {
        [NSApp.mainWindow makeKeyAndOrderFront:nil];
        sci(h, SCI_GRABFOCUS);
    }
}
std::string configDir() {
    std::string p = configPath();
    return p.empty() ? std::string() : p.substr(0, p.find_last_of('/'));
}
std::string setting(const std::string &key) {
    auto it = gExtra.find(key);
    return it == gExtra.end() ? std::string() : it->second;
}
void setSetting(const std::string &key, const std::string &value) {
    if (setting(key) == value) return;
    gExtra[key] = value;
    saveSettings();
}
void removeSettings(const std::function<bool(std::string_view key)> &matching) {
    size_t before = gExtra.size();
    for (auto it = gExtra.begin(); it != gExtra.end();) it = matching(it->first) ? gExtra.erase(it) : std::next(it);
    if (gExtra.size() != before) saveSettings();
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
    std::string active = path();
    if (known) *known = n > 0 && (active.empty() || std::find(out.begin(), out.end(), active) != out.end());
    return out;
}

bool ready() { return gReady; }
void setReady(bool on) { gReady = on; }
uint64_t editCount() { return gEditCount; }
void countEdit() { ++gEditCount; }
// The count is every document's: SCN_MODIFIED names the view, not the buffer, and the view may show another document by the time
// it is handled, so a count per buffer couldn't be as certain. The length catches a change made without a notice.
Version version(NppHandle h) {
    Version v;
    if (h != scintilla()) return v;
    v.view = h;
    v.buffer = buffer();
    v.edits = gEditCount;
    v.length = sci(h, SCI_GETLENGTH);
    return v;
}
std::string notWrittenListChanged() {
    return tr("Not written: the log changed since the list was made. The list now shows the log as it is: check it, then apply again.");
}
std::string notWrittenNotFound(const std::vector<std::string> &names) {
    const size_t kNamed = 10;  // a status line's worth
    std::string list;
    for (size_t i = 0; i < names.size() && i < kNamed; ++i) list += (i ? ", " : "") + names[i];
    if (names.size() > kNamed) list += ", …";
    return trp("Not written: {n} QSO changed, or wasn't in the active log, when the reply came, so it isn't marked as sent: {list}. "
               "Find it, then mark it by hand or send it again.",
               "Not written: {n} QSOs changed, or weren't in the active log, when the reply came, so they aren't marked as sent: {list}. "
               "Find them, then mark them by hand or send them again.",
               (long long)names.size(), {{"list", list}});
}
bool current(NppHandle h, const Version &v) {
    return v.view && h == v.view && h == scintilla() && buffer() == v.buffer && gEditCount == v.edits && sci(h, SCI_GETLENGTH) == v.length;
}
bool fileVersion() { return gFileVersion; }
Options &options() { return gOptions; }
}  // namespace adifhost
