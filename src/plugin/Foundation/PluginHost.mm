// The host and Scintilla helpers, ADIFLint.ini read and written through the settings registry (adif_settings.h), and the rest of
// what PluginHost.h offers that needs only the host (the shell defines the calls that reach the editor, Settings and the panels).
#import "Foundation/PluginHost.h"
#import "Foundation/Files.h"
#import "Foundation/MainThread.h"
#import "Foundation/PluginHostInternal.h"
#import "Foundation/SettingChanged.h"

#import <Cocoa/Cocoa.h>

#import "Foundation/L10n.h"
#import "Foundation/Strings.h"
#include "NppPluginInterfaceMac.h"
#include "Scintilla.h"
#include "adif_edit.h"
#include "adif_lint.h"
#include "adif_spec.h"

#include <algorithm>
#include <climits>
#include <cstdint>
#include <cstdlib>
#include <ctime>
#include <fstream>
#include <iterator>
#include <string>
#include <string_view>
#include <vector>

NppData nppData;

NSString *const ADIFDocumentChangedNotification = @"ADIFDocumentChanged";
NSString *const ADIFDocumentIsAdiKey = @"adi";

// ── Host and Scintilla helpers ──────────────────────────────────────────────

namespace adifhost {

static bool gFirstRun = false;  // no ADIFLint.ini when it was last read (firstRun())
static bool gFileVersion = false;  // check each log against the ADIF version it declares (Settings, Check Log)
static bool gReady = false;
static uint64_t gEditCount = 0;  // SCN_MODIFIED insert/delete seen

intptr_t app(uint32_t msg, uintptr_t wp, intptr_t lp) {
    ADIF_ASSERT_MAIN("a message to Nextpad++");
    return nppData._sendMessage(nppData._nppHandle, msg, wp, lp);
}

NppHandle scintilla() {
    int which = -1;
    app(NPPM_GETCURRENTSCINTILLA, 0, (intptr_t)&which);
    return which == 1 ? nppData._scintillaSecondHandle : nppData._scintillaMainHandle;
}

intptr_t sci(NppHandle h, uint32_t msg, uintptr_t wp, intptr_t lp) {
    ADIF_ASSERT_MAIN("a message to Scintilla");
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
    return settings::countCharacters.get() ? adif::LengthUnit::Characters : adif::LengthUnit::Bytes;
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
    std::string v = settings::adifVersion.text();
    gFileVersion = v == "file";
    adif::useSpecVersion(v.empty() || gFileVersion ? SIZE_MAX : adif::findSpecVersion(v));
}

void loadSettings() {
    settings::setSaver(saveSettings);  // a declaration's set saves the file
    settings::postChanges();           // and posts ADIFSettingChangedNotification when it changed
#ifndef NDEBUG
    mainthread::watch();  // and, in a build without NDEBUG, asserts that it and every ADIF… post are on the main thread
#endif
    std::string path = configPath();
    if (path.empty()) return;
    std::ifstream in(path);
    gFirstRun = !in;  // no settings file yet
    std::string text((std::istreambuf_iterator<char>(in)), std::istreambuf_iterator<char>());
    settings::read(text);
    applySpecVersion();
}

void saveSettings() {
    std::string path = configPath();
    if (path.empty()) return;
    // A new file put in the old one's place, never the old one rewritten: a full disk, a crash or a forced quit mid-write leaves the
    // file as it was, not cut short (every key missing would read as its default at the next start). A link is followed, so the
    // file it names is replaced, not the link.
    char real[PATH_MAX];
    if (realpath(path.c_str(), real)) path = real;
    static bool failing = false;  // logged once for a run of failed saves
    std::string error;
    if (files::writeFile(path, settings::written(), &error)) {
        failing = false;
        return;
    }
    if (!failing)
        NSLog(@"ADIF Lint: ADIFLint.ini was not saved (%s): %s. The settings stay in force, and the next change saves them all.",
              path.c_str(), error.c_str());
    failing = true;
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
    out.push_back({"file", tr("Each log's ADIF_VER")});  // short, so that every choice shows whole in Settings' 260 points in every language
    for (size_t i = n - 1; i-- > 0;)
        out.push_back({versions[i].name, versions[i].date ? trf("ADIF {version} ({date})", {{"version", versions[i].name}, {"date", versions[i].date}})
                                                         : trf("ADIF {version}", {{"version", versions[i].name}})});
    return out;
}
std::string adifVersionChoice() { return settings::adifVersion.get(); }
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
bool firstRun() { return gFirstRun; }
void welcomed() { gFirstRun = false; }
}  // namespace adifhost
