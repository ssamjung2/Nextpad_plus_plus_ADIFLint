// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// New QSO editing a logged QSO: see NewQso.h (editLogged) and QsoInternal.h (saveEdit, endEdit). Its parts: the edit started, what
// was typed kept aside; the fields changed written into the record; the edit ended, what was typed back.
#import "Panels/Qso/QsoInternal.h"

#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#include "adif_tools.h"
#include "adif_upload.h"

#include <algorithm>
#include <cctype>

namespace newqso {

namespace {

// The edit in progress: the record as the Log Table showed it, the log it is in, and what the rows held before.
struct Editing {
    bool on = false;
    adif::Record record;
    intptr_t buffer = 0;
    std::vector<std::pair<std::string, std::string>> aside;
    std::map<std::string, std::string> asideFilled;  // of them, what the lookup had filled
} gEditing;

std::string trimmed(std::string v) {
    v.erase(0, v.find_first_not_of(" \t"));
    v.erase(v.find_last_not_of(" \t") + 1);
    return v;
}

std::string upper(std::string s) {
    for (char &c : s) c = (char)std::toupper((unsigned char)c);
    return s;
}

// "K7BKV, 2025-06-16 15:04": the record as it is named in the panel's line and its messages.
std::string nameOf(const adif::Record &r) {
    std::string when = adif::displayDate(r.get("QSO_DATE")), time = adif::displayTime(r.get("TIME_ON"));
    if (!time.empty()) when += (when.empty() ? "" : " ") + time;
    return upper(r.get("CALL")) + (when.empty() ? "" : ", " + when);
}

void say(const std::string &text, int severity) {
    [gNewQso.qso setSummary:text severity:severity];
    [gNewQso.qso announceSummary];
}

}  // namespace

bool editingLogged() { return gEditing.on; }

void editLogged(const adif::Record &record) {
    if (!qsoVisible()) openPanel();  // on text that isn't a log it says why and stays closed
    if (!gNewQso.qso || !qsoVisible()) return;
    if (!gEditing.on) {
        gEditing.aside = [gNewQso.qso values];
        gEditing.asideFilled = gNewQso.lookup.filled;
    }
    gEditing.on = true;
    gEditing.record = record;
    gEditing.buffer = adifhost::buffer();
    ++gNewQso.lookup.token;  // a lookup still due for what was typed doesn't fill the record's rows
    [gNewQso.qso setEditing:ADIFString(trf("Editing logged QSO #{n}: {name}", {{"n", std::to_string(record.number)}, {"name", nameOf(record)}}))];
    for (const auto &field : [gNewQso.qso values]) [gNewQso.qso setValue:record.get(field.first) forField:field.first];
    std::string typed;
    for (const auto &[name, value] : gEditing.aside)
        if (name == "CALL") typed = trimmed(value);
    [gNewQso.qso setNote:typed.empty() ? nil : TF(@"{call}, half typed, waits: Save Changes or Cancel brings it back.", @{@"call" : ADIFString(typed)})];
    [gNewQso.qso setSummary:tr("Change the fields, then Save Changes (one undo step), or Cancel.") severity:-1];
    handOnFields();
    updateQsoDetails();
    [gNewQso.qso focusField:"CALL"];
}

bool saveEdit() {
    try {
        NppHandle h = adifhost::scintilla();
        if (adifhost::readOnly(h)) {
            say(tr("This document is read-only."), 2);
            return false;
        }
        if (adifhost::buffer() != gEditing.buffer) {
            say(tr("Not written: another log is active. Switch back to the log the QSO is in, or Cancel."), 2);
            return false;
        }
        adif::LintResult r = adifhost::lint(h);  // a copy: the edit changes the document
        if (r.structuralErrors) {
            say(tr("Not written: the log has structural errors. Fix them first (Check Log)."), 2);
            return false;
        }
        adifhost::Version v = adifhost::version(h);
        std::string text(adifhost::text(h));
        std::vector<adif::Record> now = adif::records(text, r.model);
        long at = adif::recordsFollowed({gEditing.record}, {0}, now)[0];
        if (at < 0) {
            say(adifhost::notWrittenNotFound({nameOf(gEditing.record)}), 2);
            return false;
        }
        const adif::Record &was = now[(size_t)at];
        std::vector<adif::CellChange> changes;
        std::string names;
        bool data = false;
        for (const auto &[name, value] : [gNewQso.qso values]) {
            std::string typed = trimmed(value);
            if (typed == was.get(name) && (typed.empty() || was.has(name))) continue;
            if (typed.empty() && !was.has(name)) continue;
            changes.push_back({was.group, name, typed});
            names += (names.empty() ? "" : ", ") + name;
            data = data || !adif::isTrackingField(name);
        }
        if (changes.empty()) {
            endEdit();
            say(tr("No changes: the logged QSO stays as it was."), -1);
            return true;
        }
        std::vector<adif::TextEdit> edits = adif::cellEdits(text, r.model, changes, adifhost::lengthUnit(), adifhost::utf8(h));
        if (data) edits = adif::mergeEdits(edits, adif::markModified(text, r.model, {was.group}, adifhost::lengthUnit(), adifhost::utf8(h)));
        std::sort(edits.begin(), edits.end(), [](const adif::TextEdit &x, const adif::TextEdit &y) { return x.start < y.start; });
        if (!adifhost::apply(h, v, edits)) {  // read in this turn: never stale
            say(adifhost::notWrittenNotFound({nameOf(gEditing.record)}), 2);
            return false;
        }
        const int number = was.number;
        endEdit();
        say(trf("Record {n} saved: {fields} changed (one undo step).", {{"n", std::to_string(number)}, {"fields", names}}), -1);
        return true;
    } catch (...) {
        return false;
    }
}

void endEdit() {
    if (!gEditing.on || !gNewQso.qso) return;
    gEditing.on = false;
    for (const auto &[name, value] : gEditing.aside) [gNewQso.qso setValue:value forField:name];
    gNewQso.lookup.filled = gEditing.asideFilled;
    gEditing.aside.clear();
    [gNewQso.qso setEditing:nil];  // the clock as it was, after the values: it puts in the time now
    [gNewQso.qso setNote:nil];
    checkQsoNow();  // hands the fields on first; what the caller says next stays
}

void cancelEdit() {
    if (!gEditing.on) return;
    endEdit();
    say(tr("Not changed: the logged QSO stays as it was."), -1);
}

void endEditOnAnotherLog() {
    if (!gEditing.on || adifhost::buffer() == gEditing.buffer) return;
    endEdit();
    say(tr("Not changed: the logged QSO's log is no longer the active one."), -1);
}

}  // namespace newqso
