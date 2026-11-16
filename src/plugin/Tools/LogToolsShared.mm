// The log tools' shared helpers: see Tools/LogToolsInternal.h.
#import "Tools/LogToolsInternal.h"
#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include "Scintilla.h"
#include "adif_tools.h"

#include <sys/stat.h>

#include <algorithm>
#include <cstdlib>
#include <fstream>
#include <set>
#include <sstream>

using namespace adifhost;

namespace logtools::internal {

const std::vector<std::vector<std::string>> kNoRows;
const std::vector<int> kNoSev;
const std::vector<bool> kNoTicks;

NSString *logLine() { return TF(@"Log: {name}", @{@"name" : ADIFString(documentName())}); }

bool hasRecords(const adif::LintResult &r) { return adif::recordCount(r.model) > 0; }

std::vector<int> allRecords(const adif::DocModel &m) {
    std::vector<int> out;
    for (size_t i = 0; i < m.groups.size(); ++i)
        if (!m.groups[i].header) out.push_back((int)i);
    return out;
}

// Records touching the editor selection; the record at the caret when nothing is selected.
std::vector<int> selectionRecords(NppHandle h, const adif::DocModel &m) {
    size_t b = (size_t)sci(h, SCI_GETSELECTIONSTART), e = (size_t)sci(h, SCI_GETSELECTIONEND);
    std::vector<int> out;
    for (size_t i = 0; i < m.groups.size(); ++i) {
        const adif::ModelGroup &g = m.groups[i];
        if (g.header) continue;
        size_t gb = adif::groupStart(m, g), ge = adif::groupEnd(m, g);
        bool touch = b == e ? (gb <= b && b <= ge) : (gb < e && ge > b);
        if (touch) out.push_back((int)i);
    }
    return out;
}

std::string fileName(const std::string &path) {
    size_t slash = path.find_last_of('/');
    return slash == std::string::npos ? path : path.substr(slash + 1);
}

std::string stem(const std::string &name) {
    size_t dot = name.find_last_of('.');
    return dot == std::string::npos || dot == 0 ? name : name.substr(0, dot);
}

NSString *tilde(const std::string &path) { return [ADIFString(path) stringByAbbreviatingWithTildeInPath]; }

bool writeFile(const std::string &path, const std::string &data, std::string *error) {
    NSData *d = [NSData dataWithBytes:data.data() length:data.size()];
    NSError *err = nil;
    if ([d writeToFile:ADIFString(path) options:NSDataWritingAtomic error:&err]) return true;
    if (error) *error = ADIFStd(err.localizedDescription ?: T(@"could not write the file"));
    return false;
}

bool readFile(const std::string &path, size_t limit, std::string *out, std::string *error) {
    struct stat st{};
    if (stat(path.c_str(), &st) != 0) {
        if (error) *error = trf("cannot read {file}", {{"file", fileName(path)}});
        return false;
    }
    if ((size_t)st.st_size > limit) {
        if (error) *error = trf("{file} is larger than {size} MB", {{"file", fileName(path)}, {"size", std::to_string(limit >> 20)}});
        return false;
    }
    std::ifstream in(path, std::ios::binary);
    if (!in) {
        if (error) *error = trf("cannot read {file}", {{"file", fileName(path)}});
        return false;
    }
    std::ostringstream ss;
    ss << in.rdbuf();
    *out = ss.str();
    return true;
}

// File dialogs. The test harness sets these variables to skip them.
std::string chooseSave(NSString *suggested, NSArray<NSString *> *extensions) {
    if (const char *dir = getenv("ADIFLINT_TEST_SAVE_DIR")) return std::string(dir) + "/" + ADIFStd(suggested);
    NSSavePanel *p = [NSSavePanel savePanel];
    p.nameFieldStringValue = suggested;
    NSMutableArray<UTType *> *types = [NSMutableArray array];
    for (NSString *ext in extensions)
        if (UTType *t = [UTType typeWithFilenameExtension:ext]) [types addObject:t];
    p.allowedContentTypes = types;
    p.canCreateDirectories = YES;
    if ([p runModal] != NSModalResponseOK || !p.URL) return "";
    return ADIFStd(p.URL.path);
}

std::string chooseOpen(NSString *message, bool folder, NSArray<NSString *> *extensions) {
    if (const char *env = getenv(folder ? "ADIFLINT_TEST_FOLDER" : "ADIFLINT_TEST_OPEN_FILE")) return env;
    NSOpenPanel *p = [NSOpenPanel openPanel];
    p.message = T(message);
    p.canChooseFiles = !folder;
    p.canChooseDirectories = folder;
    p.allowsMultipleSelection = NO;
    p.canCreateDirectories = folder;
    if (!folder) {
        NSMutableArray<UTType *> *types = [NSMutableArray array];
        for (NSString *ext in extensions ?: @[ @"adi", @"adif" ])
            if (UTType *t = [UTType typeWithFilenameExtension:ext]) [types addObject:t];
        p.allowedContentTypes = types;
    }
    if ([p runModal] != NSModalResponseOK || !p.URL) return "";
    return ADIFStd(p.URL.path);
}

NSArray<NSString *> *nsList(const std::vector<std::string> &v) {
    NSMutableArray *a = [NSMutableArray arrayWithCapacity:v.size()];
    for (const std::string &s : v) [a addObject:ADIFString(s)];
    return a;
}

// Field names for a field chooser: the log's own fields first, then every QSO field.
std::vector<std::string> fieldChoices(std::string_view text, const adif::DocModel &m) {
    std::vector<std::string> out;
    std::set<std::string> seen;
    for (const adif::Record &r : adif::records(text, m))
        for (const auto &f : r.fields)
            if (seen.insert(f.first).second) out.push_back(f.first);
    std::sort(out.begin(), out.end());
    for (const std::string &n : adif::fieldNameChoices(m, false))
        if (n != "EOR" && seen.insert(n).second) out.push_back(n);
    return out;
}

long parseLong(NSTextField *f) {
    std::string s = ADIFStd(f.stringValue);
    char *end = nullptr;
    long v = std::strtol(s.c_str(), &end, 10);
    return end && *end == 0 ? v : 0;
}

bool isInteger(NSTextField *f) {
    std::string s = ADIFStd(f.stringValue);
    if (s.empty()) return true;
    char *end = nullptr;
    std::strtol(s.c_str(), &end, 10);
    return end && *end == 0;
}

}  // namespace logtools::internal
