// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Logbook's files: Import's ADIF or ADX File… and Cabrillo File…, which go through Compare and Merge Logs so that what they
// add is seen first and nothing is added twice, and Export's QSOs Shown as ADIF…, ADX… and KML…, the rows the table shows saved
// where the user chooses. Its parts: importing, and exporting.
//
// Hosting:     tableImportFile and tableExportShown (LogTableInternal.h), from the Logbook's Import and Export menus
//              (LogbookToolbar.mm).
// See:         docs/reference/logbook.md, "Logbook".
#import "Panels/LogTable/LogTableInternal.h"
#import "Foundation/Files.h"
#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "Services/ChosenQso.h"
#import "UI/Presenting.h"
#import "UI/RecordsTable.h"
#include "adif_formats.h"
#include "adif_place.h"
#include "adif_world.h"

#include <string>
#include <vector>

using namespace adifhost;

namespace logtable::internal {

namespace {

// The rows the table shows, in its order.
std::vector<adif::Record> shownRecords() {
    std::vector<adif::Record> shown;
    for (NSInteger row : [table.w.table shownRows])
        if ((size_t)row < table.recs.size()) shown.push_back(table.recs[(size_t)row]);
    return shown;
}

// What an ADIF or ADX file of the rows says of itself: this program, now, and the active log's own fields when it's the log shown.
adif::LogExportOptions exportOptions() {
    adif::LogExportOptions o;
    o.programVersion = ADIFLINT_VERSION;
    o.created = utcNow("%Y%m%d %H%M%S");
    if (table.buffer == buffer()) {
        const adif::DocModel &m = lint(scintilla()).model;
        o.userFields = m.userFields;
        o.appFields = m.appFields;
    }
    return o;
}

// `text` saved where the user chooses, as a file named after the log with `extension`; `saved` says how it went, in the status line.
void save(std::string text, NSString *extension, NSString * (^saved)(const std::string &file)) {
    ADIFToolPane *pane = table.w;
    NSString *name = [ADIFString(files::stem(path().empty() ? std::string("log") : documentName())) stringByAppendingPathExtension:extension];
    ui::chooseSave(pane.view.window, name, @[ extension ], ^(const std::string &dest) {
        if (dest.empty()) return;
        std::string error;
        if (!files::writeFile(dest, text, &error)) return tableSay(TF(@"Could not save: {why}", @{@"why" : ADIFString(error)}), 2);
        tableSay(saved(files::fileName(dest)), -1);
    });
}

NSString *savedQsos(size_t count, const std::string &file) {
    return TF(@"Saved {records} to {file}.", @{@"records" : ADIFString(plural(count, "QSO")), @"file" : ADIFString(file)});
}

void exportAdif(const std::vector<adif::Record> &shown) {
    const size_t count = shown.size();
    save(adif::toAdi(shown, exportOptions(), lengthUnit(), true), @"adi", ^(const std::string &file) { return savedQsos(count, file); });
}

void exportAdx(const std::vector<adif::Record> &shown) {
    adif::AdxLog adx = adif::toAdx(shown, exportOptions());
    const size_t count = adx.records;
    std::string fields;
    for (const std::string &f : adx.leftOut) fields += (fields.empty() ? "" : ", ") + f;
    save(std::move(adx.text), @"adx", ^(const std::string &file) {
        if (fields.empty()) return savedQsos(count, file);
        return [NSString stringWithFormat:@"%@ %@", savedQsos(count, file),
                                          TF(@"Left out {fields}: ADX holds ADIF's fields, APP_ fields and the log's USERDEF fields only.",
                                             @{@"fields" : ADIFString(fields)})];
    });
}

void exportKml(const std::vector<adif::Record> &shown) {
    std::vector<adif::KmlPlacemark> marks;
    size_t unplaced = 0;
    for (const adif::Record &r : shown) {
        const adif::ContactPlace place = chosenqso::placeOf(r);
        if (!place) {
            ++unplaced;
            continue;
        }
        marks.push_back(adif::kmlPlacemark(r, place.lat, place.lon, place.approximate, adif::isConfirmed(r)));
    }
    if (marks.empty()) return tableSay(T(@"None of the QSOs shown has a place: a grid square, a park, or a call whose country is known."), 1);
    const size_t count = marks.size();
    std::string name = path().empty() ? documentName() : files::stem(files::fileName(path()));
    save(adif::toKml(marks, name), @"kml", ^(const std::string &file) {
        if (!unplaced) return savedQsos(count, file);
        return [NSString stringWithFormat:@"%@ %@", savedQsos(count, file),
                                          TP(@"{n} QSO had no place to show and was left out.", @"{n} QSOs had no place to show and were left out.",
                                             (long long)unplaced)];
    });
}

}  // namespace

#pragma mark - Importing

void tableImportFile(bool cabrillo) {
    if (table.buffer != buffer()) return tableSay(T(@"Import adds to the active log: make this log the active one first."), 1);
    void (^compare)(const std::string &) = ^(const std::string &p) {
        if (!p.empty()) openCompareLogs(p);
    };
    NSWindow *window = table.w.view.window;
    if (cabrillo) ui::chooseOpen(window, @"Choose the Cabrillo log to copy QSOs from", false, @[ @"log", @"cbr", @"txt" ], compare);
    else ui::chooseOpen(window, @"Choose the ADIF or ADX log to copy QSOs from", false, @[ @"adi", @"adif", @"adx" ], compare);
}

#pragma mark - Exporting

void tableExportShown(ExportKind kind) {
    std::vector<adif::Record> shown = shownRecords();
    if (shown.empty()) return tableSay(T(@"No QSOs are shown: clear the search or the filters first."), 1);
    switch (kind) {
        case ExportKind::adif: return exportAdif(shown);
        case ExportKind::adx: return exportAdx(shown);
        case ExportKind::kml: return exportKml(shown);
    }
}

}  // namespace logtable::internal
