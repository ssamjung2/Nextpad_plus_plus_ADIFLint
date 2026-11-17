// Worked Before: the logs-folder index, and a call's QSOs in the other logs (logtools::cmdWorkedBefore).
#import "Tools/LogTools.h"
#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "Tools/TaskWindow.h"
#import "UI/Controls.h"
#import "Tools/LogToolsInternal.h"
#include "adif_enrich.h"
#include "adif_programs.h"
#include "adif_tools.h"

#include <sys/stat.h>

#include <algorithm>
#include <map>
#include <memory>

using namespace adifhost;
using namespace logtools::internal;

namespace logtools::internal {

Idx idx;

static std::string logsFolder() { return setting("logsFolder"); }

const size_t kMaxLogBytes = 64u << 20;
const size_t kMaxLogFiles = 5000;

static void indexRebuild();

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

// Re-read changed .adi/.adif files under the folder on a background queue.
static void indexRebuild() {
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

// Index hits for a call (by base call), outside the active file.
static std::vector<adif::WorkedHit> indexLookup(const std::string &call) {
    std::vector<adif::WorkedHit> hits;
    std::string base = adif::lookupCall(call);
    if (base.empty()) return hits;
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

static std::string indexStatus() {
    std::string folder = logsFolder();
    if (folder.empty()) return tr("Choose the folder that holds your logs. Its .adi and .adif files (and those in its subfolders) are searched.");
    std::string where = ADIFStd(tilde(folder));
    if (idx.building && idx.folder != folder) return trf("Reading the logs in {folder}...", {{"folder", where}});
    if (!idx.error.empty()) return trf("Could not read {folder}: {why}.", {{"folder", where}, {"why", idx.error}});
    std::string s = trf("Searched {qsos} in {logs} under {folder}.",
                        {{"qsos", plural(idx.qsos, "QSO")}, {"logs", plural(idx.logs.size(), "log")}, {"folder", where}});
    if (idx.skipped) s += " " + trf("Skipped {files} (unreadable, over 64 MB, or past 5000 files).", {{"files", plural(idx.skipped, "file")}});
    if (idx.building) s += " " + tr("Updating...");
    return s;
}

static struct {
    ADIFTaskWindow *w = nil;
    NSTextField *folder = nil;
    NSSearchField *call = nil;
    std::vector<adif::WorkedHit> hits;
} worked;

static void workedRefresh() {
    if (!worked.w) return;
    worked.folder.stringValue = logsFolder().empty() ? T(@"(none)") : tilde(logsFolder());
    std::string call = ADIFStd(worked.call.stringValue);
    while (!call.empty() && call.back() == ' ') call.pop_back();
    worked.hits = call.empty() ? std::vector<adif::WorkedHit>() : indexLookup(call);
    std::sort(worked.hits.begin(), worked.hits.end(), [](const adif::WorkedHit &a, const adif::WorkedHit &b) {
        return a.contact.date + a.contact.time > b.contact.date + b.contact.time;
    });
    std::vector<std::vector<std::string>> rows;
    for (const adif::WorkedHit &hit : worked.hits)
        rows.push_back({hit.log, adif::displayDate(hit.contact.date), adif::displayTime(hit.contact.time), hit.contact.call,
                        hit.contact.band, hit.contact.mode, hit.contact.myPark, hit.contact.theirPark});
    [worked.w.pane.table setRows:rows severities:kNoSev];
    std::string status = indexStatus();
    if (!call.empty() && !idx.building)
        status = (worked.hits.empty() ? trf("{call}: not in the other logs.", {{"call", adif::lookupCall(call)}})
                                      : adif::workedSummary(adif::lookupCall(call), worked.hits)) +
                 "\n" + status;
    [worked.w.pane setStatus:ADIFString(status) severity:-1];
}

}  // namespace logtools::internal

namespace logtools {

void cmdWorkedBefore() {
    if (!worked.w) {
        ADIFTaskWindow *w = [[ADIFTaskWindow alloc] initWithTitle:@"Worked Before" size:NSMakeSize(880, 480) headline:NO];
        worked.w = w;
        worked.folder = ADIFLabel(@"");
        worked.folder.lineBreakMode = NSLineBreakByTruncatingMiddle;
        [worked.folder.widthAnchor constraintLessThanOrEqualToConstant:460].active = YES;
        NSButton *choose = [NSButton buttonWithTitle:T(@"Choose...") target:nil action:nil];
        ADIFOnAction(choose, ^{
            std::string dir = chooseOpen(@"Choose the folder that holds your ADIF logs", true);
            if (dir.empty()) return;
            setSetting("logsFolder", dir);
            indexRebuild();
            workedRefresh();
        });
        NSButton *rescan = [NSButton buttonWithTitle:T(@"Rescan") target:nil action:nil];
        ADIFOnAction(rescan, ^{
            indexRebuild();
            workedRefresh();
        });
        [w.pane addOptionRow:@[ ADIFLabel(@"Logs folder:"), worked.folder, choose, rescan ]];
        worked.call = [[NSSearchField alloc] initWithFrame:NSZeroRect];
        worked.call.placeholderString = T(@"Callsign");
        worked.call.sendsSearchStringImmediately = NO;
        [worked.call.widthAnchor constraintEqualToConstant:200].active = YES;
        ADIFOnAction(worked.call, ^{ workedRefresh(); });
        [w.pane addOptionRow:@[ ADIFLabel(@"Call:"), worked.call, ADIFLabel(@"(portable forms match: VE3/K1ABC/P finds K1ABC)") ]];
        [w.pane.table setColumns:std::vector<ADIFToolColumn>{{"log", "Log", 200}, {"date", "Date", 84}, {"time", "Time", 64}, {"call", "Call", 100}, {"band", "Band", 50},
                                  {"mode", "Mode", 60}, {"mypark", "My Park", 90}, {"park", "Their Park", 90}}
            checkboxes:NO
              sortable:YES];
    }
    [worked.w.pane setTarget:logLine()];
    indexRebuild();
    workedRefresh();
    [worked.w show];
    [worked.w.window makeFirstResponder:worked.call];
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
    for (const auto &log : idx.logs)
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

}  // namespace logtools
