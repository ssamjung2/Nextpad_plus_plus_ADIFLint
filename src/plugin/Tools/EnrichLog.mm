// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Enrich Log: see EnrichLog.h. Its parts: the state of a run, the source and the records in scope, proposing the changes,
// looking the calls up, applying the changes, and opening the window (Tools/EnrichLogWindow.h).
#import "Tools/EnrichLog.h"

#import <Cocoa/Cocoa.h>

#import "Services/Country.h"
#import "Tools/EnrichLogWindow.h"
#import "Foundation/L10n.h"
#import "Services/Integrations.h"
#import "Services/Lookup.h"
#import "Foundation/PluginHost.h"
#include "Scintilla.h"
#include "adif_country.h"
#include "adif_edit.h"
#include "adif_enrich.h"
#include "adif_lint.h"
#include "adif_spec.h"
#include "adif_upload.h"

#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <map>
#include <set>
#include <string>
#include <string_view>
#include <vector>

namespace enrichlog {

#pragma mark - The state of a run

// One run at a time: the calls to look up, the answers, and the changes they propose.
static struct {
    ADIFEnrichLogWindow *panel = nil;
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
    std::vector<adif::Record> proposedFrom;  // the log's records the changes were proposed against: Apply follows them from there
    std::vector<adif::Record> only;          // the QSOs the Logbook chose (openEnrichFor), found in the log each time; none: all
    intptr_t onlyBuffer = 0;                 // the log they are in
    ADIFCallbookClient *client = nil;
} gEnrich;

#pragma mark - The source and the records in scope

static bool enrichVisible() { return gEnrich.panel && gEnrich.panel.window.visible; }

// Any source but a callbook describes each QSO (the country data, from its call's prefix); a callbook gives a station's home.
static bool perQsoSource(ADIFSource s) { return s != ADIFSourceQRZ && s != ADIFSourceHamQTH; }

// The source's account as Enrich names it: the username of the account its lookups sign in with (integrations::usableUser, as the
// callbook client's sign-in), or nil when none can be used.
static NSString *enrichAccount(ADIFSource src) {
    const integrations::Integration *in = integrations::forLegacySource((int)src);
    return in ? integrations::usableUser(in->id) : nil;
}

static void enrichUpdateAccount() {
    ADIFSource src = (ADIFSource)gEnrich.panel.source;
    if (src == ADIFSourceCountryData) {
        [gEnrich.panel setAccount:ADIFCountryDataStatus()];
        [gEnrich.panel setCredit:T(@"Country data by Jim Reisert AD1C (country-files.com)")];
        return;
    }
    NSString *account = enrichAccount(src);
    NSString *text = ADIFLookupFakeMode() ? T(@"Test data (no network)")
                     : account ? [NSString stringWithFormat:T(@"%@ (saved in your Keychain)"), account]
                               : T(@"None yet. Add one in Settings.");
    [gEnrich.panel setAccount:text];
    // HamQTH asks that its data be credited where users see it.
    [gEnrich.panel setCredit:src == ADIFSourceHamQTH ? T(@"Callbook data from HamQTH.com") : @""];
}

// Non-header records with fields: the Logbook's QSOs where it chose some, found in the log as it is now; else, optionally, only
// those touching [selB, selE).
static std::vector<int> enrichScope(std::string_view text, const adif::DocModel &m) {
    std::vector<int> out;
    if (!gEnrich.only.empty()) {
        std::vector<adif::Record> now = adif::records(text, m);
        std::vector<long> rows(gEnrich.only.size());
        for (size_t i = 0; i < rows.size(); ++i) rows[i] = (long)i;
        for (long at : adif::recordsFollowed(gEnrich.only, rows, now))
            if (at >= 0) out.push_back(now[(size_t)at].group);
        std::sort(out.begin(), out.end());
        return out;
    }
    for (size_t i = 0; i < m.groups.size(); ++i) {
        const adif::ModelGroup &grp = m.groups[i];
        if (grp.header || !grp.fieldCount) continue;
        if (gEnrich.selectionOnly &&
            !(adif::groupStart(m, grp) < gEnrich.selE && adif::groupEnd(m, grp) > gEnrich.selB))
            continue;
        out.push_back((int)i);
    }
    return out;
}

static void enrichFail(NSString *message) {
    gEnrich.running = false;
    [gEnrich.panel setBusy:NO];
    [gEnrich.panel setStatus:message severity:2];
}

#pragma mark - Proposing the changes

// Lookups are done: propose changes against the log as it is now.
static void enrichFinish() {
    gEnrich.running = false;
    [gEnrich.panel setBusy:NO];
    try {
        if (gEnrich.buffer != adifhost::buffer()) {
            [gEnrich.panel setStatus:@"The log is no longer the active document. Switch back to it and press Find Data again: "
                                      @"the calls looked up are kept, so it takes moments."
                            severity:2];
            return;
        }
        NppHandle h = adifhost::scintilla();
        const adif::LintResult &r = adifhost::lintNow(h);
        std::string_view text = adifhost::text(h);
        adif::EnrichOptions opt;
        opt.fields = gEnrich.fields;
        opt.perQsoData = perQsoSource(gEnrich.source);
        opt.skipLocationAwayFromHome = gEnrich.skipAway;
        std::vector<adif::EnrichChange> changes, rejected;
        std::vector<int> scope = enrichScope(text, r.model);
        std::string note = ADIFSourceName(gEnrich.source).UTF8String;
        size_t matched = 0;
        if (gEnrich.source == ADIFSourceCountryData) {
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
                auto it = gEnrich.found.find(call);
                if (it != gEnrich.found.end()) adif::proposeChanges(text, r.model, gi, it->second, opt, note, changes, &rejected);
            }
        }
        gEnrich.changes = changes;
        gEnrich.proposedFrom = adif::records(text, r.model);
        std::vector<ADIFEnrichRow> rows;
        std::set<int> records;
        for (const adif::EnrichChange &c : changes) {
            rows.push_back({c.accepted, c.record, c.call, c.field, c.current, c.value, c.replace, c.note});
            records.insert(c.group);
        }
        [gEnrich.panel setRows:rows];

        std::string status = gEnrich.cancelled ? tr("Stopped.") + " " : "";
        if (gEnrich.source == ADIFSourceCountryData) {
            status += trf("{n} of {count} calls have a known prefix.",
                          {{"n", std::to_string(matched)}, {"count", std::to_string(scope.size())}}) + " ";
        } else {
            status += trf("Found {n} of {count} calls",
                          {{"n", std::to_string(gEnrich.found.size())}, {"count", std::to_string(gEnrich.calls.size())}});
            if (gEnrich.notFound) status += " " + trf("({n} not found)", {{"n", std::to_string(gEnrich.notFound)}});
            if (gEnrich.failed)
                status += "; " + trf("{n} lookups failed: {why}", {{"n", std::to_string(gEnrich.failed)}, {"why", gEnrich.firstError}});
            status += ". ";
            if (size_t n = gEnrich.recordsComplete)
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
        if (gEnrich.client.notice) status += std::string(" ") + gEnrich.client.notice.UTF8String;
        [gEnrich.panel setStatus:@(status.c_str()) severity:gEnrich.failed ? 1 : -1];
    } catch (...) {
        enrichFail(T(@"Something went wrong while comparing the data with the log."));
    }
}

#pragma mark - Looking the calls up

// Lookups run a few at a time (each callbook request is one call; neither service has a batch lookup). After an error they
// go one at a time, with a pause.
static void enrichNextLookup() {
    auto &e = gEnrich;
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
                  auto &x = gEnrich;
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
                  [x.panel setStatus:@((st + "…").c_str()) severity:-1];
                  if (x.parallel == 1)
                      dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(),
                                     ^{ enrichNextLookup(); });
                  else
                      enrichNextLookup();
              }];
    }
}

static void enrichFind() {
    if (gEnrich.running) return;
    try {
        NppHandle h = adifhost::scintilla();
        const adif::LintResult &r = adifhost::lintNow(h);
        std::string_view text = adifhost::text(h);
        if (r.model.groups.empty()) {
            [gEnrich.panel setStatus:@"This document has no ADIF records." severity:2];
            return;
        }
        auto &e = gEnrich;
        e.source = (ADIFSource)e.panel.source;
        e.fields = [e.panel selectedFields];
        e.selectionOnly = e.only.empty() && e.panel.selectionOnly;
        e.skipAway = e.panel.skipAwayFromHome;
        e.selB = (size_t)adifhost::sci(h, SCI_GETSELECTIONSTART);
        e.selE = (size_t)adifhost::sci(h, SCI_GETSELECTIONEND);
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
        if (e.source != ADIFSourceCountryData && !enrichAccount(e.source)) {
            [e.panel setStatus:[NSString stringWithFormat:T(@"No %@ account yet. Add one in Settings, then press Find Data."),
                                                          ADIFSourceName(e.source)]
                      severity:2];
            return;
        }
        std::vector<int> scope = enrichScope(text, r.model);
        if (scope.empty()) {
            [e.panel setStatus:e.only.empty() ? N(@"No records to enrich.")
                                              : N(@"The QSOs chosen in the Logbook aren't in the log as it is now: choose them again.")
                      severity:2];
            return;
        }
        e.buffer = adifhost::buffer();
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
        // Only calls with a record that lacks one of the chosen fields (Enrich fills missing fields): a log already enriched
        // needs few or no lookups.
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
        [e.panel setStatus:[NSString stringWithFormat:T(@"Looking up %zu calls, %zu at a time…"), e.calls.size(), e.parallel] severity:-1];
        enrichNextLookup();
    } catch (...) {
        enrichFail(T(@"Something went wrong starting the lookups."));
    }
}

#pragma mark - Applying the changes

static void enrichApply() {
    auto &e = gEnrich;
    if (e.running) return;
    try {
        if (e.buffer != adifhost::buffer()) {
            [e.panel setStatus:@"Switch back to the log these changes are for, then Apply." severity:2];
            return;
        }
        NppHandle h = adifhost::scintilla();
        if (adifhost::sci(h, SCI_GETREADONLY)) {
            [e.panel setStatus:@"This document is read-only." severity:2];
            return;
        }
        std::vector<bool> accepted = [e.panel accepted];
        adif::LintResult r = adifhost::lintNow(h);  // a copy: the edits below change the document
        adifhost::Version v = adifhost::version(h);
        std::string_view text = adifhost::text(h);
        // The lookups came before the log may have been edited: each change's record is found again in the log as it is (by place
        // while nothing that names a record changed, else by its key), and written only where it still matches; one that can't be
        // is written nowhere, and stays listed.
        std::vector<adif::Record> now = adif::records(text, r.model);
        std::map<int, long> proposedAt;  // a group as proposed -> its record's index in proposedFrom
        for (size_t k = 0; k < e.proposedFrom.size(); ++k) proposedAt[e.proposedFrom[k].group] = (long)k;
        std::vector<size_t> taken;
        std::vector<long> rows;
        for (size_t i = 0; i < e.changes.size() && i < accepted.size(); ++i)
            if (accepted[i]) {
                taken.push_back(i);
                auto it = proposedAt.find(e.changes[i].group);
                rows.push_back(it == proposedAt.end() ? -1 : it->second);
            }
        std::vector<long> at = adif::recordsFollowed(e.proposedFrom, rows, now);
        std::vector<adif::EnrichChange> verified, unwritten;
        size_t skipped = 0;
        for (size_t k = 0; k < taken.size(); ++k) {
            adif::EnrichChange c = e.changes[taken[k]];
            c.group = at[k] >= 0 ? now[(size_t)at[k]].group : -1;
            bool ok = c.group >= 0 && (size_t)c.group < r.model.groups.size() && !r.model.groups[(size_t)c.group].header &&
                      adif::equalsNoCase(adif::groupValue(text, r.model, r.model.groups[(size_t)c.group], "CALL"), c.call) &&
                      adif::groupValue(text, r.model, r.model.groups[(size_t)c.group], c.field) == c.current;
            if (ok) {
                verified.push_back(c);
            } else {
                ++skipped;
                unwritten.push_back(e.changes[taken[k]]);
            }
        }
        std::set<int> records;
        for (const adif::EnrichChange &c : verified) records.insert(c.group);
        std::vector<adif::TextEdit> edits = adif::enrichmentEdits(text, r.model, verified, adifhost::lengthUnit(), adifhost::utf8(h));
        std::vector<int> changedData;  // records whose QSO data changed: an earlier upload is out of date
        for (const adif::EnrichChange &c : verified)
            if (!adif::isTrackingField(c.field)) changedData.push_back(c.group);
        edits = adif::mergeEdits(edits, adif::markModified(text, r.model, changedData, adifhost::lengthUnit(), adifhost::utf8(h)));
        // Written as every writer writes (then checked again, the log treated as ADIF): worked out in this turn, so never stale.
        if (!edits.empty() && !adifhost::apply(h, v, edits)) {
            [e.panel setStatus:@"Something went wrong applying the changes." severity:2];
            return;
        }
        std::string status = trf("Applied {changes} changes to {records} records (one undo step).",
                                 {{"changes", std::to_string(verified.size())}, {"records", std::to_string(records.size())}});
        if (skipped) status += " " + trf("Skipped {n} whose record changed since Find Data.", {{"n", std::to_string(skipped)}});
        e.changes = unwritten;  // the ones skipped stay listed: their records, named
        std::vector<ADIFEnrichRow> left;
        for (const adif::EnrichChange &c : unwritten)
            left.push_back({c.accepted, c.record, c.call, c.field, c.current, c.value, c.replace, c.note});
        [e.panel setRows:left];
        [e.panel setStatus:@(status.c_str()) severity:skipped ? 1 : -1];
    } catch (...) {
        [e.panel setStatus:@"Something went wrong applying the changes." severity:2];
    }
}

#pragma mark - The window and the commands

static void openEnrich(ADIFSource source) {
    try {
        if (!gEnrich.panel) {
            gEnrich.panel = [[ADIFEnrichLogWindow alloc] init];
            gEnrich.panel.onOpenSettings = ^{
                adifhost::openSettings(gEnrich.panel.source == ADIFSourceCountryData ? -3 : gEnrich.panel.source);
            };
            gEnrich.panel.onFind = ^{ enrichFind(); };
            gEnrich.panel.onCancel = ^{
                if (gEnrich.running) gEnrich.cancelled = true;
            };
            gEnrich.panel.onApply = ^{ enrichApply(); };
            gEnrich.panel.onChooseSource = ^(NSInteger chosen) { openEnrich((ADIFSource)chosen); };
        }
        if (gEnrich.running) {  // one run of lookups at a time
            [gEnrich.panel show];
            if (gEnrich.panel.source != source)
                [gEnrich.panel setStatus:@"Stop or finish the current lookup before switching source." severity:1];
            return;
        }
        settings::enrichLast.set((long)source);
        if (gEnrich.panel.source != source || !gEnrich.panel.window.visible) {
            NSString *title = source == ADIFSourceQRZ          ? T(@"Enrich from QRZ.com")
                              : source == ADIFSourceHamQTH     ? T(@"Enrich from HamQTH")
                                                               : T(@"Enrich from Country Data");
            [gEnrich.panel setSource:source title:title];
            gEnrich.client = nil;
            gEnrich.changes.clear();
        }
        adifhost::treatAsAdif();
        [gEnrich.panel setRecordsFromLogbook:gEnrich.only.size()];
        [gEnrich.panel setTarget:adifhost::documentName()];
        enrichUpdateAccount();
        [gEnrich.panel show];
    } catch (...) {
    }
}

// The Logbook's QSOs let go: the whole log again (or the editor's selection), unless lookups are running for them.
static void enrichWholeLog() {
    if (gEnrich.running) return;
    gEnrich.only.clear();
    if (gEnrich.panel) [gEnrich.panel setRecordsFromLogbook:0];
}

void openEnrichFor(long source, const std::vector<adif::Record> &records) {
    if (!gEnrich.running) {
        gEnrich.only = records;
        gEnrich.onlyBuffer = adifhost::buffer();
        gEnrich.changes.clear();
        if (gEnrich.panel) [gEnrich.panel setRows:std::vector<ADIFEnrichRow>()];
    }
    if (source != ADIFSourceQRZ && source != ADIFSourceHamQTH && source != ADIFSourceCountryData) source = ADIFSourceQRZ;
    openEnrich((ADIFSource)source);
}

void cmdEnrich() {
    enrichWholeLog();
    static_assert(ADIFSourceQRZ == 0, "enrichLast's default (adif_settings.h)");
    long source = settings::enrichLast.get64();
    if (source == 8 || source == 9) source = ADIFSourceCountryData;  // Country Data's numbers before 1.7, when the upload accounts took them
    if (source != ADIFSourceQRZ && source != ADIFSourceHamQTH && source != ADIFSourceCountryData) source = ADIFSourceQRZ;
    openEnrich((ADIFSource)source);
}

void documentActivated() {
    if (!gEnrich.only.empty() && gEnrich.onlyBuffer != adifhost::buffer()) enrichWholeLog();  // they belong to the other log
    if (enrichVisible() && !gEnrich.running) [gEnrich.panel setTarget:adifhost::documentName()];
}

void accountChanged(long changed) {
    // New credentials: sign in again on the next lookup.
    if (gEnrich.panel && gEnrich.panel.source == changed && !gEnrich.running) gEnrich.client = nil;
    if (gEnrich.panel) enrichUpdateAccount();
}

}  // namespace enrichlog
