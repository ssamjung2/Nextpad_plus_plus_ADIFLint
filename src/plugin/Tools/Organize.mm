// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Sort and Organize: the records sorted by up to three fields, and each record's fields put in any order, in one undo step
// (logtools::cmdOrganize, openOrganize: see LogTools.h). Data is copied byte for byte.
//
// Settings:    organizeSort ("FIELD:a,FIELD:d", the keys in order), organizeFields (a comma list), organizeDo ("sort",
//              "fields", "sortfields" or ""): stored keys and formats, never changed.
// Identifiers: organize.window (its frame is kept under it).
#import "Tools/LogTools.h"
#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "Tools/TaskWindow.h"
#import "UI/Controls.h"
#import "Tools/LogToolsInternal.h"
#import "Foundation/Observe.h"
#include "adif_spec.h"
#include "adif_tools.h"

#include <algorithm>

using namespace adifhost;
using namespace logtools::internal;

namespace logtools::internal {

const size_t kSortKeys = 3;

static struct {
    ADIFTaskWindow *w = nil;
    NSButton *doSort = nil, *doFields = nil, *apply = nil;
    NSComboBox *key[kSortKeys] = {nil, nil, nil};
    NSPopUpButton *dir[kSortKeys] = {nil, nil, nil};
    std::vector<std::string> fields;     // the field order shown
    std::map<std::string, size_t> uses;  // records using each field
} org;

#pragma mark - The choices

// A comma list's items, empty ones left out.
static std::vector<std::string> splitList(const std::string &list) {
    std::vector<std::string> out;
    std::string item;
    for (size_t i = 0; i <= list.size(); ++i) {
        if (i == list.size() || list[i] == ',') {
            if (!item.empty()) out.push_back(item);
            item.clear();
        } else {
            item.push_back(list[i]);
        }
    }
    return out;
}

// `preferred` first (the ones the log uses), then the log's other fields in the Log Table's order.
static std::vector<std::string> orgFieldOrder(const std::vector<std::string> &preferred, const std::vector<std::string> &used) {
    std::vector<std::string> out;
    for (const std::string &f : preferred)
        if (std::find(used.begin(), used.end(), f) != used.end() && std::find(out.begin(), out.end(), f) == out.end())
            out.push_back(f);
    for (const std::string &f : used)
        if (std::find(out.begin(), out.end(), f) == out.end()) out.push_back(f);
    return out;
}

// The sort keys typed, trimmed and upper case, empty ones left out.
static std::vector<adif::SortKey> orgKeys() {
    std::vector<adif::SortKey> keys;
    for (size_t i = 0; i < kSortKeys; ++i) {
        std::string f = ADIFStd(org.key[i].stringValue);
        while (!f.empty() && f.back() == ' ') f.pop_back();
        while (!f.empty() && f.front() == ' ') f.erase(0, 1);
        for (char &c : f) c = (char)std::toupper((unsigned char)c);
        if (!f.empty()) keys.push_back({f, org.dir[i].indexOfSelectedItem == 1});
    }
    return keys;
}

static std::string orgKeysText(const std::vector<adif::SortKey> &keys) {
    std::string s;
    for (size_t i = 0; i < keys.size(); ++i)
        s += (i == 0 ? "" : i + 1 == keys.size() ? " " + tr("and then") + " " : ", " + tr("then") + " ") + keys[i].field +
             (keys[i].descending ? " " + tr("(descending)") : "");
    return s;
}

static void orgStatus() {
    if (!org.w) return;
    bool sort = org.doSort.state == NSControlStateValueOn, fields = org.doFields.state == NSControlStateValueOn;
    std::vector<adif::SortKey> keys = orgKeys();
    std::string st;
    if (sort && !keys.empty()) st += trf("Sorts the records by {keys}.", {{"keys", orgKeysText(keys)}}) + " ";
    if (fields) st += tr("Puts the fields of every record in the order below (select one and move it).") + " ";
    if (st.empty()) st = tr("Tick what to do: sort the records, put their fields in order, or both.") + " ";
    st += tr("Data is copied byte for byte; nothing changes until Apply (one undo step).");
    [org.w.pane setStatus:ADIFString(st) severity:-1];
    org.apply.enabled = (sort && !keys.empty()) || fields;
}

#pragma mark - The table of fields

static void orgShow(const std::vector<std::string> &select) {
    std::vector<std::vector<std::string>> rows;
    for (size_t i = 0; i < org.fields.size(); ++i) {
        const std::string &f = org.fields[i];
        const adif::FieldDef *d = adif::findField(f);
        rows.push_back({std::to_string(i + 1), f, std::to_string(org.uses[f]), d && d->description ? d->description : ""});
    }
    [org.w.pane.table setRows:rows severities:kNoSev keys:org.fields ticks:kNoTicks keepTicks:NO];
    for (const std::string &f : select) {
        auto it = std::find(org.fields.begin(), org.fields.end(), f);
        if (it != org.fields.end()) [org.w.pane.table selectRow:(NSInteger)(it - org.fields.begin())];
    }
}

// Re-read the log's fields, keeping the order shown.
static void orgRefresh() {
    if (!org.w) return;
    try {
        NppHandle h = scintilla();
        const adif::LintResult &r = lint(h);
        std::vector<adif::Record> recs = adif::records(adifhost::text(h), r.model);
        [org.w.pane setTarget:logLine()];
        org.uses.clear();
        for (const adif::Record &rec : recs)
            for (const auto &kv : rec.fields) ++org.uses[kv.first];
        std::vector<std::string> used = adif::tableColumns(recs);
        org.fields = orgFieldOrder(org.fields, used);
        NSMutableArray *names = [NSMutableArray array];
        for (const std::string &f : used) [names addObject:ADIFString(f)];
        for (size_t i = 0; i < kSortKeys; ++i) {
            [org.key[i] removeAllItems];
            [org.key[i] addItemsWithObjectValues:names];
        }
        std::vector<std::string> selected;
        for (NSInteger row : [org.w.pane.table selectedRows])
            if ((size_t)row < org.fields.size()) selected.push_back(org.fields[(size_t)row]);
        orgShow(selected);
    } catch (...) {
    }
    orgStatus();
}

static void orgMove(int step) {
    std::vector<NSInteger> sel = [org.w.pane.table selectedRows];
    if (sel.size() != 1 || (size_t)sel[0] >= org.fields.size()) {
        [org.w.pane setStatus:@"Select one field to move." severity:1];
        return;
    }
    size_t i = (size_t)sel[0];
    size_t to = step < 0 ? (i == 0 ? 0 : i - 1) : std::min(i + 1, org.fields.size() - 1);
    std::string f = org.fields[i];
    org.fields.erase(org.fields.begin() + (std::ptrdiff_t)i);
    org.fields.insert(org.fields.begin() + (std::ptrdiff_t)to, f);
    orgShow({f});
    orgStatus();
}

#pragma mark - Applying

static void orgApply() {
    try {
        NppHandle h = scintilla();
        adif::LintResult r = lint(h);  // a copy: the edit changes the document
        Version v = version(h);
        if (!hasRecords(r)) {
            [org.w.pane setStatus:@"This document has no ADIF records." severity:2];
            return;
        }
        std::string problem = structureProblem(r);
        if (!problem.empty()) {
            [org.w.pane setStatus:ADIFString(problem) severity:2];
            return;
        }
        if (readOnly(h)) {
            [org.w.pane setStatus:@"This document is read-only." severity:2];
            return;
        }
        bool sort = org.doSort.state == NSControlStateValueOn, fields = org.doFields.state == NSControlStateValueOn;
        std::vector<adif::SortKey> keys = orgKeys();
        for (const adif::SortKey &k : keys)
            if (!adif::findField(k.field) && !org.uses.count(k.field)) {
                [org.w.pane setStatus:ADIFString(trf("{field} is not an ADIF field or one this log uses.", {{"field", k.field}})) severity:2];
                return;
            }
        std::string text(adifhost::text(h)), merged = text;
        size_t edited = 0, skipped = 0;
        if (fields) merged = adif::applyTextEdits(text, adif::fieldOrderEdits(text, r.model, org.fields, &edited, &skipped));
        bool moved = false;
        if (sort && !keys.empty()) {
            adif::LintResult mr = lintText(merged);
            merged = adif::sortedBy(merged, mr.model, keys, eol(h), &moved);
        }
        // Remember the choices for next time.
        std::string sortSetting, fieldSetting;
        for (const adif::SortKey &k : keys) sortSetting += (sortSetting.empty() ? "" : ",") + k.field + (k.descending ? ":d" : ":a");
        for (const std::string &f : org.fields) fieldSetting += (fieldSetting.empty() ? "" : ",") + f;
        settings::organizeSort.set(sortSetting);
        if (fields) settings::organizeFields.set(fieldSetting);  // only an order you chose to apply
        settings::organizeDo.set(std::string(sort ? "sort" : "") + (fields ? "fields" : ""));
        if (merged == text) {
            [org.w.pane setStatus:@"Already in this order: nothing changed." severity:-1];
            return;
        }
        // The sort keys and field order are names, not places: worked out from the log as it is, in this turn, never stale.
        if (!adifhost::apply(h, v, {adif::TextEdit{0, text.size(), merged}})) return;
        std::string st;
        if (moved)
            st += trf("Sorted {records} by {keys}.", {{"records", plural(adif::recordCount(r.model), "record")}, {"keys", orgKeysText(keys)}}) + " ";
        if (edited) st += trf("Put the fields of {records} in order.", {{"records", plural(edited, "record")}}) + " ";
        if (skipped)
            st += trf("{records} with a wrong length or text between fields left as they were.", {{"records", plural(skipped, "record")}}) + " ";
        st += tr("One undo step.");
        [org.w.pane setStatus:ADIFString(st) severity:skipped ? 1 : -1];
    } catch (...) {
        [org.w.pane setStatus:@"Something went wrong sorting the log." severity:2];
    }
}

void orgDocumentChanged() {
    if (org.w && org.w.window.visible) orgRefresh();
}

}  // namespace logtools::internal

#pragma mark - The window

namespace logtools {

// Unseeded, the keys, the field order and what to do are those kept when Apply was last pressed (QSO_DATE then TIME_ON,
// sorting only, the first time); seeded, both boxes are ticked, but Sort when no key is given.
void openOrganize(bool seeded, const std::vector<adif::SortKey> &seedKeys, const std::vector<std::string> &seedFields) {
    if (!org.w) {
        ADIFTaskWindow *w = [[ADIFTaskWindow alloc] initWithTitle:@"Sort and Organize" identifier:@"organize.window"
                                                             size:NSMakeSize(760, 600) headline:NO];
        org.w = w;
        org.doSort = ADIFCheckbox(@"Sort the records by:", YES);
        for (size_t i = 0; i < kSortKeys; ++i) {
            org.key[i] = ADIFComboBox(@[], 180);
            org.key[i].placeholderString = i == 0 ? T(@"e.g. BAND") : T(@"(optional)");
            org.dir[i] = ADIFPopup(@[ @"Ascending", @"Descending" ]);
            ADIFOnAction(org.key[i], ^{ orgStatus(); });
            ADIFOnAction(org.dir[i], ^{ orgStatus(); });
            ui::observe(NSControlTextDidChangeNotification, org.key[i], nil, ^(NSNotification *n) { orgStatus(); });
        }
        // The usual order in one click: QSO_DATE, then TIME_ON.
        NSButton *byTime = [NSButton buttonWithTitle:T(@"Date and Time") target:nil action:nil];
        byTime.toolTip = T(@"Sort by QSO_DATE, then TIME_ON");
        ADIFOnAction(byTime, ^{
            org.doSort.state = NSControlStateValueOn;
            const char *preset[] = {"QSO_DATE", "TIME_ON", ""};
            for (size_t i = 0; i < kSortKeys; ++i) {
                org.key[i].stringValue = i < 3 ? @(preset[i]) : @"";
                [org.dir[i] selectItemAtIndex:0];
            }
            orgStatus();
        });
        [w.pane addOptionRow:@[ org.doSort, org.key[0], org.dir[0], byTime ]];
        [w.pane addOptionRow:@[ ADIFLabel(@"then by:"), org.key[1], org.dir[1] ]];
        [w.pane addOptionRow:@[ ADIFLabel(@"then by:"), org.key[2], org.dir[2] ]];
        org.doFields = ADIFCheckbox(@"Put the fields of every record in this order:", NO);
        ADIFOnAction(org.doSort, ^{ orgStatus(); });
        ADIFOnAction(org.doFields, ^{ orgStatus(); });
        [w.pane addOptionRow:@[ org.doFields ]];
        [w.pane.table setColumns:std::vector<ADIFRecordsColumn>{{"pos", "#", 36}, {"field", "Field", 170}, {"records", "Records", 64},
                                                                {"about", "Description", 420}}
            checkboxes:NO
              sortable:NO];
        [w.pane addButton:@"Move Up" trailing:NO action:^{ orgMove(-1); }];
        [w.pane addButton:@"Move Down" trailing:NO action:^{ orgMove(1); }];
        [w.pane addButton:@"Log Table Order" trailing:NO action:^{
            try {
                NppHandle h = scintilla();
                org.fields = adif::tableColumns(adif::records(adifhost::text(h), lint(h).model));
                orgShow({});
                orgStatus();
            } catch (...) {
            }
        }];
        org.apply = [w.pane addButton:@"Apply" trailing:YES action:^{ orgApply(); }];
        [w.pane setDefaultButton:org.apply];
    }
    std::vector<adif::SortKey> keys = seedKeys;
    if (!seeded) {
        keys.clear();
        std::string saved = settings::organizeSort.get();
        for (const std::string &k : splitList(saved.empty() ? "QSO_DATE:a,TIME_ON:a" : saved)) {
            size_t colon = k.find(':');
            keys.push_back({k.substr(0, colon), colon != std::string::npos && k.substr(colon + 1) == "d"});
        }
        std::string what = settings::organizeDo.get();
        org.doSort.state = what.empty() || what.find("sort") != std::string::npos ? NSControlStateValueOn : NSControlStateValueOff;
        org.doFields.state = what.find("fields") != std::string::npos ? NSControlStateValueOn : NSControlStateValueOff;
        org.fields = splitList(settings::organizeFields.get());
    } else {
        org.doSort.state = keys.empty() ? NSControlStateValueOff : NSControlStateValueOn;
        org.doFields.state = NSControlStateValueOn;
        org.fields = seedFields;
    }
    for (size_t i = 0; i < kSortKeys; ++i) {
        org.key[i].stringValue = i < keys.size() ? ADIFString(keys[i].field) : @"";
        [org.dir[i] selectItemAtIndex:i < keys.size() && keys[i].descending ? 1 : 0];
    }
    orgRefresh();
    [org.w show];
}

void cmdOrganize() { openOrganize(false, {}, {}); }

}  // namespace logtools
