// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Import from a site: see Imports.h. Its parts: the account, the download planned against the log, downloading and applying
// the ticked rows, the window, and the commands.
#import "Tools/Imports.h"
#import "Foundation/L10n.h"
#import "Tools/Uploads.h"

#import "Tools/Families.h"
#import "Services/Integrations.h"
#import "Services/Lookup.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "Tools/TaskWindow.h"
#import "UI/Controls.h"
#include "adif_import.h"
#include "adif_tools.h"
#include "adif_upload.h"

#include <set>

using namespace adifhost;

namespace {

#pragma mark - The account

enum { kColAction, kColCall, kColDate, kColTime, kColBand, kColMode, kColConfirmed, kColRecord, kColChanges };

ADIFSource accountSource(adif::ImportSite s) {
    return s == adif::ImportSite::LoTW ? ADIFSourceLoTW : s == adif::ImportSite::QRZLogbook ? ADIFSourceQRZLogbook : ADIFSourceEQSL;
}

// An account to download with: the service's of the same name (Uploads keeps the one test for both).
bool hasAccount(adif::ImportSite s) {
    switch (s) {
        case adif::ImportSite::LoTW: return uploads::hasAccount(adif::UploadService::LoTW);
        case adif::ImportSite::QRZLogbook: return uploads::hasAccount(adif::UploadService::QRZ);
        case adif::ImportSite::EQSL: return uploads::hasAccount(adif::UploadService::EQSL);
        case adif::ImportSite::EqslInfo: return uploads::hasAccount(adif::UploadService::EqslInfo);
        case adif::ImportSite::DxQSO: return uploads::hasAccount(adif::UploadService::DxQSO);
    }
    return false;
}

// The Settings card for the site's account.
void openSiteSettings(adif::ImportSite s) {
    if (s == adif::ImportSite::EqslInfo) openAccount("eqsl-info");
    else if (s == adif::ImportSite::DxQSO) openAccount(integrations::usableUser("dxqso") ? "dxqso-vendor" : "dxqso");
    else openSettings(accountSource(s));
}

// "2026-10-06" from YYYYMMDD.
std::string dashed(const std::string &d) { return d.size() == 8 ? d.substr(0, 4) + "-" + d.substr(4, 2) + "-" + d.substr(6, 2) : d; }

struct Import {
    adif::ImportSite site = adif::ImportSite::LoTW;
    ADIFTaskWindow *w = nil;
    NSTextField *account = nil;
    NSPopUpButton *dates = nil;
    NSButton *includeInLog = nil, *sort = nil, *download = nil, *apply = nil;
    bool running = false;
    bool downloaded = false;
    std::string from, to;                // the date range asked for (YYYYMMDD), empty for all
    std::vector<adif::SiteQso> qsos;     // the download
    std::vector<adif::ImportItem> items; // planned against the log now
    std::vector<size_t> rowItem;         // table row -> index into items
    Version planned;                     // the log they were planned against: Apply writes nothing into another, or into it changed
};
Import imps[adif::kImportSites];

Import &imp(adif::ImportSite s) { return imps[(size_t)s]; }

NSString *accountLine(adif::ImportSite s) {
    if (s == adif::ImportSite::DxQSO) {
        if (!integrations::usableUser("dxqso")) return T(@"No DxQSO station token yet: add it in Settings.");
        if (!integrations::usableUser("dxqso-vendor")) return T(@"No DxQSO vendor token yet: DxQSO needs it with your station token (Settings).");
        return T(@"DxQSO station and vendor tokens saved in your Keychain");
    }
    if (s == adif::ImportSite::EqslInfo)
        return hasAccount(s) ? T(@"eQSL.info API key saved in your Keychain (it is not eQSL.cc)")
                             : T(@"No eQSL.info API key yet: add it in Settings.");
    ADIFSource src = accountSource(s);
    const integrations::Integration *in = integrations::forLegacySource((int)src);
    if (!in || !integrations::usableLabel(in->id))
        return [NSString stringWithFormat:T(@"No %@ account yet: add it in Settings."), ADIFSourceName(src)];
    if (s == adif::ImportSite::QRZLogbook) return T(@"QRZ.com Logbook API key saved in your Keychain");
    // The name of the account the download signs in with (Services/Lookup.mm): LoTW's for Your Station's log, eQSL's first usable one.
    NSString *label = s == adif::ImportSite::LoTW ? integrations::logbookLabel(*in, ADIFString(settings::stationCall.get()))
                                                  : integrations::usableLabel(in->id);
    NSString *user = label ? integrations::savedUser(*in, label) : nil;
    return [NSString stringWithFormat:T(@"%@ (saved in your Keychain)"), user ?: ADIFSourceName(src)];
}

#pragma mark - The plan

// The log's first and last QSO_DATE, or false when it has none.
bool logDates(const adif::LintResult &r, std::string_view text, std::string *lo, std::string *hi) {
    *lo = "99999999";
    *hi = "00000000";
    for (const adif::ModelGroup &g : r.model.groups) {
        if (g.header) continue;
        std::string d(adif::groupValue(text, r.model, g, "QSO_DATE"));
        if (d.size() != 8) continue;
        *lo = std::min(*lo, d);
        *hi = std::max(*hi, d);
    }
    return *lo <= *hi;
}

std::string changeSummary(const adif::ImportItem &i) {
    std::string s;
    for (const adif::EnrichChange &c : i.changes) s += (s.empty() ? "" : ", ") + c.field + "=" + c.value;
    return s;
}

size_t countTicked(Import &u) {
    std::vector<bool> ticks = [u.w.pane.table ticked];
    size_t n = 0;
    for (size_t row = 0; row < ticks.size() && row < u.rowItem.size(); ++row) {
        const adif::ImportItem &i = u.items[u.rowItem[row]];
        if (!ticks[row]) continue;
        if (i.kind == adif::ImportItem::Kind::Add && u.qsos[i.qso].problem.empty()) ++n;
        if (i.kind == adif::ImportItem::Kind::Update) ++n;
    }
    return n;
}

void updateApplyButton(Import &u) {
    size_t n = countTicked(u);
    u.apply.title = n ? TP(@"Apply {n} Change", @"Apply {n} Changes", (long long)n) : T(@"Apply Changes");
    u.apply.enabled = n > 0 && !u.running;
}

std::string itemKey(const adif::SiteQso &q) { return q.call + "|" + q.date + "|" + q.time + "|" + q.band + "|" + q.mode; }

// Match the download against the log as it is now, and fill the table.
// keepTicks: re-planned after an edit, so rows you unticked stay unticked. announce: the download just ended, so VoiceOver hears
// what it brought, the window in front or not.
void plan(Import &u, bool keepTicks, bool announce = false) {
    if (!u.w || u.running) return;
    [u.w.pane setTarget:TF(@"Log: {name}", @{@"name" : ADIFString(documentName())})];
    u.account.stringValue = accountLine(u.site);
    if (!u.downloaded) {
        u.items.clear();
        u.rowItem.clear();
        static const std::vector<std::vector<std::string>> noRows;
        static const std::vector<int> noSeverities;
        [u.w.pane.table setRows:noRows severities:noSeverities];
        updateApplyButton(u);
        return;
    }
    try {
        NppHandle h = scintilla();
        const adif::LintResult &r = lint(h);
        u.planned = version(h);
        std::string_view text = adifhost::text(h);
        u.items = adif::planImport(text, r.model, u.qsos, u.site);
        bool includeInLog = u.includeInLog.state == NSControlStateValueOn;
        std::vector<std::vector<std::string>> rows;
        std::vector<int> sev;
        std::vector<std::string> keys;
        std::vector<bool> ticks;
        u.rowItem.clear();
        size_t add = 0, update = 0, inLog = 0, cannot = 0;
        for (size_t k = 0; k < u.items.size(); ++k) {
            const adif::ImportItem &i = u.items[k];
            const adif::SiteQso &q = u.qsos[i.qso];
            std::string action, changes;
            int severity = -1;
            switch (i.kind) {
                case adif::ImportItem::Kind::Add:
                    if (!q.problem.empty()) {
                        ++cannot;
                        action = tr("can't add");
                        changes = q.problem;
                        severity = 2;
                    } else {
                        ++add;
                        action = tr("add");
                        changes = tr("new record");
                        severity = 3;
                    }
                    break;
                case adif::ImportItem::Kind::Update:
                    ++update;
                    action = tr("update");
                    changes = changeSummary(i);
                    break;
                case adif::ImportItem::Kind::InLog:
                    ++inLog;
                    if (!includeInLog) continue;
                    action = tr("in log");
                    changes = tr("nothing to add");
                    severity = 0;
                    break;
            }
            rows.push_back({action, q.call, adif::displayDate(q.date), adif::displayTime(q.time), q.band, q.mode,
                            q.confirmed ? "Y" : "", i.record ? std::to_string(i.record) : "", changes});
            sev.push_back(severity);
            keys.push_back(itemKey(q));
            ticks.push_back(i.kind == adif::ImportItem::Kind::Update ||
                            (i.kind == adif::ImportItem::Kind::Add && q.problem.empty() && q.addByDefault));
            u.rowItem.push_back(k);
        }
        [u.w.pane.table setRows:rows severities:sev keys:keys ticks:ticks keepTicks:keepTicks];
        std::string from = u.from.empty() ? trf("{qsos} downloaded from {site}",
                                                {{"qsos", plural(u.qsos.size(), "QSO")}, {"site", adif::importSiteName(u.site)}})
                                          : trf("{qsos} downloaded from {site} from {from} to {to}",
                                                {{"qsos", plural(u.qsos.size(), "QSO")}, {"site", adif::importSiteName(u.site)},
                                                 {"from", dashed(u.from)}, {"to", dashed(u.to)}});
        std::string st = from + ": " +
                         trf("{add} to add, {update} to update, {n} already in the log with nothing to add",
                             {{"add", plural(add, "QSO")}, {"update", plural(update, "record")}, {"n", std::to_string(inLog)}}) +
                         (cannot ? ", " + trf("{n} that can't be added", {{"n", std::to_string(cannot)}}) : "") + ". " +
                         tr("Untick any you don't want, then Apply.");
        [u.w.pane setStatus:ADIFString(st) severity:-1];
        if (announce) [u.w.pane announce:ADIFString(st)];
    } catch (...) {
        [u.w.pane setStatus:@"Something went wrong comparing the download with the log." severity:2];
    }
    updateApplyButton(u);
}

#pragma mark - Downloading and applying

void setRunning(Import &u, bool running) {
    u.running = running;
    u.download.enabled = !running;
    u.dates.enabled = !running;
    updateApplyButton(u);
}

void startDownload(Import &u) {
    if (u.running) return;
    if (!hasAccount(u.site)) {
        [u.w.pane setStatus:TF(@"No {site} account yet. Add it in Settings, then press Download.",
                               @{@"site" : ADIFString(adif::importSiteName(u.site))})
                   severity:2];
        return;
    }
    u.from.clear();
    u.to.clear();
    if (u.dates.indexOfSelectedItem == 0) {
        try {
            NppHandle h = scintilla();
            if (!logDates(lint(h), adifhost::text(h), &u.from, &u.to)) {
                u.from.clear();
                u.to.clear();
            }
        } catch (...) {
        }
    }
    setRunning(u, true);
    [u.w.pane setStatus:ADIFString(trf("Downloading your QSOs from {site}…", {{"site", adif::importSiteName(u.site)}})) severity:-1];
    Import *pu = &u;
    ADIFDownloadSiteQsos(u.site, ADIFString(u.from), ADIFString(u.to), ^(NSString *adifText, NSString *error) {
        setRunning(*pu, false);
        if (error) {
            [pu->w.pane setStatus:error severity:2];
            [pu->w.pane announce:T(error)];
            return;
        }
        std::string body = adifText.UTF8String ?: "";
        adif::LintResult dr = lintText(body);
        std::vector<adif::SiteQso> qsos = adif::siteQsos(pu->site, body, dr.model, utcNow("%Y%m%d"));
        // Only the log's dates, when that was asked for (a site may return more).
        if (!pu->from.empty()) {
            std::vector<adif::SiteQso> kept;
            for (adif::SiteQso &q : qsos)
                if (q.date >= pu->from && q.date <= pu->to) kept.push_back(std::move(q));
            qsos = std::move(kept);
        }
        pu->qsos = std::move(qsos);
        pu->downloaded = true;
        uploads::downloaded((int)pu->site);
        plan(*pu, false, true);
    });
}

void applyImport(Import &u) {
    if (u.running || !u.downloaded) return;
    try {
        NppHandle h = scintilla();
        if (readOnly(h)) {
            [u.w.pane setStatus:@"This document is read-only." severity:2];
            return;
        }
        Version planned = u.planned;  // the list Apply was pressed on
        plan(u, true);                // against the log as it is now
        adif::LintResult r = lint(h);  // a copy: the edits below change the document
        std::string_view text = adifhost::text(h);
        bool blank = text.find_first_not_of(" \t\r\n") == std::string_view::npos;
        std::string problem = structureProblem(r);
        if (!blank && !problem.empty()) {
            [u.w.pane setStatus:ADIFString("This log: " + problem) severity:2];
            return;
        }
        std::vector<bool> ticks = [u.w.pane.table ticked];
        std::vector<adif::EnrichChange> changes;
        std::vector<int> changedData;  // records whose QSO data changed: an earlier upload is out of date
        std::vector<size_t> adds;
        std::set<int> updated;
        for (size_t row = 0; row < ticks.size() && row < u.rowItem.size(); ++row) {
            if (!ticks[row]) continue;
            const adif::ImportItem &i = u.items[u.rowItem[row]];
            if (i.kind == adif::ImportItem::Kind::Add && u.qsos[i.qso].problem.empty()) adds.push_back(i.qso);
            if (i.kind != adif::ImportItem::Kind::Update) continue;
            updated.insert(i.group);
            for (const adif::EnrichChange &c : i.changes) {
                changes.push_back(c);
                if (!adif::isTrackingField(c.field)) changedData.push_back(c.group);
            }
        }
        if (adds.empty() && changes.empty()) {
            [u.w.pane setStatus:@"Nothing ticked to apply." severity:1];
            return;
        }
        std::string eolText = eol(h);
        std::string merged(text);
        if (!changes.empty()) {
            std::vector<adif::TextEdit> edits = adif::enrichmentEdits(text, r.model, changes, lengthUnit(), utf8(h));
            edits = adif::mergeEdits(edits, adif::markModified(text, r.model, changedData, lengthUnit(), utf8(h)));
            merged = adif::applyTextEdits(text, edits);
        }
        std::string note;
        if (!adds.empty()) {
            adif::LintResult mr = lintText(merged);
            adif::Layout layout = blank ? adif::Layout::RecordPerLine : adif::recordLayout(merged, mr.model);
            std::string records = adif::importedRecords(u.qsos, adds, layout, eolText, lengthUnit(), utf8(h));
            if (blank) {
                merged = adif::newLogHeader(ADIFLINT_VERSION, utcNow("%Y%m%d %H%M%S"), eolText) + records;
            } else {
                size_t start = 0;
                merged = adif::applyTextEdits(merged, {adif::appendRecord(merged, mr.model, records, eolText, &start)});
            }
            if (u.sort.state == NSControlStateValueOn) {
                adif::LintResult sr = lintText(merged);
                if (structureProblem(sr).empty()) {
                    bool changed = false;
                    merged = adif::sortedByTime(merged, sr.model, eolText, &changed);
                    if (changed) note = "sorted";
                }
            }
        }
        // The ticked rows, planned again against the log as it is: written only if it is still the log the list was planned against
        // (another active log too), the list made again showing it as it is now.
        if (!adifhost::apply(h, planned, {adif::TextEdit{0, text.size(), merged}})) {
            [u.w.pane setNotWritten:ADIFString(notWrittenListChanged())];
            return;
        }
        std::string st = trf(note.empty() ? "Added {qsos} and updated {records} from {site} (one undo step)."
                                          : "Added {qsos} and updated {records} from {site}, sorted by date and time (one undo step).",
                             {{"qsos", plural(adds.size(), "QSO")}, {"records", plural(updated.size(), "record")},
                              {"site", adif::importSiteName(u.site)}});
        u.downloaded = false;  // applied: download again to compare afresh
        u.qsos.clear();
        plan(u, false);
        [u.w.pane setStatus:ADIFString(st) severity:-1];
        [u.w.pane announce:ADIFString(st)];
    } catch (...) {
        [u.w.pane setStatus:@"Something went wrong applying the import." severity:2];
    }
}

#pragma mark - The window

void openImport(adif::ImportSite s) {
    Import &u = imp(s);
    u.site = s;
    if (!u.w) {
        NSString *title = [NSString stringWithFormat:T(@"Import from %s"), adif::importSiteName(s)];
        // Each site's window by an id of its own, which its frame is kept under (TaskWindow.h): in ImportSite's order.
        static const char *const kIds[] = {"lotw", "qrz", "eqsl", "eqslinfo", "dxqso"};
        static_assert(std::size(kIds) == adif::kImportSites);
        ADIFTaskWindow *w = [[ADIFTaskWindow alloc] initWithTitle:title identifier:[NSString stringWithFormat:@"import.%s.window", kIds[(size_t)s]]
                                                             size:NSMakeSize(900, 560) headline:NO];
        u.w = w;
        Import *pu = &u;
        // The popup's first members are the sites, in ImportSite's order.
        [w.pane addOptionRow:@[ ADIFLabel(@"Import from:"), families::popup(families::kImport, (NSInteger)s) ]];
        u.account = ADIFLabel(@"");
        u.account.lineBreakMode = NSLineBreakByTruncatingTail;
        NSButton *settings = [NSButton buttonWithTitle:T(@"Settings…") target:nil action:nil];
        ADIFOnAction(settings, ^{ openSiteSettings(pu->site); });
        [w.pane addOptionRow:@[ ADIFLabel(@"Account:"), u.account, settings ]];
        u.dates = ADIFPopup(@[ @"QSOs on the log's dates", @"All your QSOs" ]);
        u.dates.toolTip = T(@"Which QSOs to download: those on the dates this log covers (all of them for an empty log), or "
                          @"every QSO the site holds for you");
        u.includeInLog = ADIFCheckbox(@"Also list QSOs already in the log", NO);
        u.sort = ADIFCheckbox(@"Sort by date and time afterwards", YES);
        ADIFOnAction(u.includeInLog, ^{ plan(*pu, true); });
        [w.pane addOptionRow:@[ ADIFLabel(@"Download:"), u.dates, u.includeInLog, u.sort ]];
        [w.pane.table setColumns:std::vector<ADIFRecordsColumn>{{"action", "Action", 70}, {"call", "Call", 84}, {"date", "Date", 80},
                                                                {"time", "Time", 56}, {"band", "Band", 50}, {"mode", "Mode", 60},
                                                                {"confirmed", "Confirmed", 70}, {"record", "Record", 56},
                                                                {"changes", "Changes", 300}}
            checkboxes:YES
              sortable:NO];
        u.download = [w.pane addButton:@"Download" trailing:NO action:^{ startDownload(*pu); }];
        [w.pane addButton:@"Tick All" trailing:NO action:^{
            [pu->w.pane.table setAllTicked:YES];
            updateApplyButton(*pu);
        }];
        [w.pane addButton:@"Untick All" trailing:NO action:^{
            [pu->w.pane.table setAllTicked:NO];
            updateApplyButton(*pu);
        }];
        u.apply = [w.pane addButton:@"Apply Changes" trailing:YES action:^{ applyImport(*pu); }];
        [w.pane setDefaultButton:u.download];
        w.pane.table.onTicksChanged = ^{ updateApplyButton(*pu); };
        [w.pane setStatus:ADIFString(
                              s == adif::ImportSite::EqslInfo
                                  ? tr("Download your QSOs from eQSL.info: QSOs this log lacks are added, and the ones it has are marked as on "
                                       "eQSL.info. Nothing changes until you press Apply.")
                              : s == adif::ImportSite::DxQSO
                                  ? tr("Download your QSOs from DxQSO: QSOs this log lacks are added, and the ones it has are marked as in "
                                       "DxQSO. DxQSO sends your whole log; only the dates asked for are kept. Nothing changes until you press Apply.")
                                  : trf("Download your QSOs from {site}: QSOs this log lacks are added, and the ones it has gain the site's "
                                        "confirmation. Nothing changes until you press Apply.",
                                        {{"site", adif::importSiteName(s)}}))
              severity:-1];
        setRunning(u, false);
    }
    plan(u, true);
    [u.w show];
}

}  // namespace

#pragma mark - The commands

namespace imports {

void cmdImportLotw() { openImport(adif::ImportSite::LoTW); }
void cmdImportQrzLogbook() { openImport(adif::ImportSite::QRZLogbook); }
void cmdImportEqsl() { openImport(adif::ImportSite::EQSL); }
void cmdImportEqslInfo() { openImport(adif::ImportSite::EqslInfo); }
void cmdImportDxqso() { openImport(adif::ImportSite::DxQSO); }

void documentChanged() {
    static int64_t token = 0;
    int64_t mine = ++token;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (mine != token) return;
        for (Import &u : imps)
            if (u.w && u.w.window.visible && !u.running && u.downloaded) plan(u, true);
    });
}

}  // namespace imports
