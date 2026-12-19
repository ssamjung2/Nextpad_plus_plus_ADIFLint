// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The logs folder chosen in Worked Before, indexed: see LogsFolder.h. Its parts: the index built on a background queue, and
// what is looked up in it.
#import "Services/LogsFolder.h"
#import "Foundation/Files.h"
#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#include "adif_enrich.h"
#include "adif_programs.h"
#include "adif_tools.h"

#include <sys/stat.h>

#include <map>
#include <memory>

using namespace adifhost;
using namespace files;

namespace logsfolder {

Idx idx;

std::string logsFolder() { return settings::logsFolder.get(); }

const size_t kMaxLogBytes = 64u << 20;
const size_t kMaxLogFiles = 5000;

static void indexFinished(std::string folder, std::vector<std::shared_ptr<const IndexedLog>> logs, size_t skipped, std::string error) {
    idx.building = false;
    if (folder == logsFolder()) {
        idx.folder = folder;
        idx.logs = std::move(logs);
        idx.skipped = skipped;
        idx.error = error;
        idx.byBase.clear();
        idx.qsos = 0;
        for (size_t i = 0; i < idx.logs.size(); ++i)
            for (size_t k = 0; k < idx.logs[i]->contacts.size(); ++k) {
                idx.byBase[idx.logs[i]->contacts[k].baseCall].emplace_back(i, k);
                ++idx.qsos;
            }
        idx.builtAt = [NSDate date].timeIntervalSince1970;
    }
    if (idx.again || folder != logsFolder()) {
        idx.again = false;
        indexRebuild();
        return;
    }
    if (idx.listener) idx.listener();
}

// The .adi and .adif files under the folder (hidden files and packages skipped, kMaxLogFiles at most), each checked to make its
// contacts; a log whose time and size are as indexed is kept as it was.
void indexRebuild() {
    std::string folder = logsFolder();
    if (folder.empty()) return;
    if (idx.building) {
        idx.again |= folder != idx.buildingFolder;
        return;
    }
    idx.building = true;
    idx.buildingFolder = folder;
    std::map<std::string, std::shared_ptr<const IndexedLog>> previous;
    if (idx.folder == folder)
        for (const auto &l : idx.logs) previous[l->path] = l;
    adif::LengthUnit unit = lengthUnit();
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        std::vector<std::shared_ptr<const IndexedLog>> logs;
        size_t skipped = 0;
        std::string error;
        @autoreleasepool {
            NSURL *root = [NSURL fileURLWithPath:ADIFString(folder) isDirectory:YES];
            NSDirectoryEnumerator *en = [NSFileManager.defaultManager
                           enumeratorAtURL:root
                includingPropertiesForKeys:@[ NSURLIsRegularFileKey ]
                                   options:NSDirectoryEnumerationSkipsHiddenFiles | NSDirectoryEnumerationSkipsPackageDescendants
                              errorHandler:nil];
            if (!en) error = tr("cannot read the folder");
            for (NSURL *url in en) {
                NSString *ext = url.pathExtension.lowercaseString;
                if (![ext isEqualToString:@"adi"] && ![ext isEqualToString:@"adif"]) continue;
                if (logs.size() >= kMaxLogFiles) {
                    ++skipped;
                    continue;
                }
                std::string path = ADIFStd(url.path);
                struct stat st{};
                if (stat(path.c_str(), &st) != 0 || !S_ISREG(st.st_mode)) continue;
                long long mtime = (long long)st.st_mtimespec.tv_sec * 1000000000LL + st.st_mtimespec.tv_nsec;
                auto it = previous.find(path);
                if (it != previous.end() && it->second->mtime == mtime && it->second->size == st.st_size) {
                    logs.push_back(it->second);
                    continue;
                }
                std::string data;
                if (!readFile(path, kMaxLogBytes, &data, nullptr)) {
                    ++skipped;
                    continue;
                }
                adif::LintOptions opt;
                opt.lengthUnit = unit;
                opt.buildModel = true;
                opt.maxDiagnostics = 0;
                adif::LintResult r = adif::lint(data, opt);
                auto log = std::make_shared<IndexedLog>();
                log->path = path;
                log->name = fileName(path);
                log->mtime = mtime;
                log->size = st.st_size;
                log->contacts = adif::contacts(data, r.model);
                logs.push_back(log);
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            indexFinished(folder, logs, skipped, error);
        });
    });
}

const std::vector<std::shared_ptr<const IndexedLog>> &indexedLogs() {
    static const std::vector<std::shared_ptr<const IndexedLog>> none;
    return idx.folder == logsFolder() ? idx.logs : none;
}

std::vector<adif::WorkedHit> indexLookup(const std::string &call) {
    std::vector<adif::WorkedHit> hits;
    std::string base = adif::lookupCall(call);
    if (base.empty() || idx.folder != logsFolder()) return hits;
    auto it = idx.byBase.find(base);
    if (it == idx.byBase.end()) return hits;
    std::string active = path();
    for (const auto &p : it->second) {
        const IndexedLog &log = *idx.logs[p.first];
        if (log.path == active) continue;
        hits.push_back({log.name, log.contacts[p.second]});
    }
    return hits;
}

std::string workedBefore(const std::string &call) {
    if (logsFolder().empty()) return "";
    if (idx.folder != logsFolder() || [NSDate date].timeIntervalSince1970 - idx.builtAt > 120) indexRebuild();
    if (idx.folder != logsFolder()) return "";
    std::vector<adif::WorkedHit> hits = indexLookup(call);
    return adif::workedSummary(adif::lookupCall(call), hits);
}

// Contacts naming `ref`: this log (unsaved changes included) and the indexed folder (the active file left out).
static std::vector<adif::WorkedHit> referenceHits(const std::string &ref) {
    std::vector<adif::WorkedHit> hits;
    try {
        NppHandle h = scintilla();
        const adif::LintResult &r = lint(h);
        for (adif::Contact &c : adif::contacts(adifhost::text(h), r.model)) hits.push_back({documentName(), std::move(c)});
    } catch (...) {
    }
    std::string active = path();
    for (const auto &log : indexedLogs())
        if (log->path != active)
            for (const adif::Contact &c : log->contacts)
                if (!c.theirRefs.empty()) hits.push_back({log->name, c});
    return hits;
}

std::string referenceLine(const std::string &ref) {
    if (ref.empty()) return "";
    if (!logsFolder().empty() && idx.folder != logsFolder()) indexRebuild();
    return adif::referenceSummary(ref, adif::referenceHistory(ref, referenceHits(ref)));
}

void setIndexListener(void (^listener)(void)) {
    idx.listener = listener;
}

}  // namespace logsfolder
