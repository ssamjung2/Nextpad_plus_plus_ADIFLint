// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Export Activation Logs: a file for each POTA, WWFF or SOTA activation, as each program asks, saved to a folder
// (logtools::cmdExportPota, openActivationExport: see LogTools.h). The files are made by adif::programExport
// (src/core/adif_programs.h).
//
// Settings:    potaFolder (the folder), potaStation (the callsign for records without one): stored keys, never renamed.
// Identifiers: export.activations.window (its frame is kept under it).
#import "Tools/LogTools.h"
#import "Tools/Families.h"
#import "Foundation/L10n.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "Tools/TaskWindow.h"
#import "UI/Controls.h"
#import "Tools/LogToolsInternal.h"
#import "Foundation/Observe.h"
#include "adif_programs.h"
#include "adif_tools.h"

#include <sys/stat.h>

#include <map>

using namespace adifhost;
using namespace logtools::internal;

namespace logtools::internal {

static struct {
    ADIFTaskWindow *w = nil;
    NSPopUpButton *program = nil;
    adif::Program shown = adif::Program::POTA;
    NSTextField *station = nil, *folder = nil;
    NSButton *save = nil;
    std::vector<adif::PotaFile> files;
    std::string confirmReplace;  // the file list a second Save press replaces
    intptr_t buffer = 0;
} pota;

#pragma mark - The files

// The files made again from the log, the program and the callsign: a row each, marked where a file has no station callsign
// (an error) or too few QSOs (a warning).
static void potaPlan() {
    if (!pota.w) return;
    try {
        NppHandle h = scintilla();
        const adif::LintResult &r = lint(h);
        pota.buffer = buffer();
        pota.confirmReplace.clear();
        [pota.w.pane setTarget:logLine()];
        std::string dir = settings::potaFolder.get();
        pota.folder.stringValue = dir.empty() ? T(@"(choose a folder)") : tilde(dir);
        NSInteger pi = pota.program.indexOfSelectedItem;
        adif::Program prog = pi == 1 ? adif::Program::WWFF : pi == 2 ? adif::Program::SOTA : adif::Program::POTA;
        pota.shown = prog;
        pota.files = adif::programExport(prog, adifhost::text(h), r.model, ADIFStd(pota.station.stringValue), ADIFLINT_VERSION,
                                         utcNow("%Y%m%d %H%M%S"), "\n", adif::LengthUnit::Bytes, true, utcNow("%Y%m%d"));
        std::vector<std::vector<std::string>> rows;
        std::vector<int> sev;
        bool noStation = false;
        for (const adif::PotaFile &f : pota.files) {
            std::string notes;
            for (const std::string &n : f.notes) notes += (notes.empty() ? "" : "; ") + n;
            rows.push_back({f.name, f.park, adif::displayDate(f.date), std::to_string(f.records), std::to_string(f.qsos), notes});
            size_t needed = prog == adif::Program::POTA ? 10 : prog == adif::Program::SOTA ? 4 : 0;
            sev.push_back(f.station.empty() ? 2 : f.qsos < needed ? 1 : -1);
            noStation |= f.station.empty();
        }
        [pota.w.pane.table setRows:rows severities:sev];
        pota.save.enabled = !pota.files.empty();
        pota.save.title = TP(T(@"Save {n} File"), T(@"Save {n} Files"), (long long)pota.files.size());
        if (pota.files.empty()) {
            [pota.w.pane
                setStatus:prog == adif::Program::WWFF
                              ? N(@"No WWFF activations in this log: records need MY_WWFF_REF, or MY_SIG WWFF and MY_SIG_INFO.")
                          : prog == adif::Program::SOTA
                              ? N(@"No SOTA activations in this log: records need MY_SOTA_REF, or MY_SIG SOTA and MY_SIG_INFO.")
                              : N(@"No POTA activations in this log: records need MY_SIG POTA and MY_SIG_INFO, or MY_POTA_REF.")
                 severity:2];
        } else if (r.structuralErrors) {
            [pota.w.pane setStatus:@"The log has structural problems, so records may be read wrongly. Run Fix Field Lengths first."
                      severity:2];
        } else {
            std::string what = prog == adif::Program::WWFF
                                   ? tr("One file per reference and activation (consecutive UTC days), named callsign @ reference date as WWFF asks.")
                                   : prog == adif::Program::SOTA ? tr("One file per summit and UTC day.")
                                                                 : tr("One file per park and UTC day, named callsign@park-date as POTA asks.");
            std::string where = prog == adif::Program::WWFF ? tr("Send them to your national WWFF log manager.")
                                : prog == adif::Program::SOTA ? tr("Upload them at sotadata.org.uk.")
                                                              : tr("Upload them at pota.app, My Log Uploads.");
            [pota.w.pane setStatus:ADIFString(what + " " +
                                              (noStation ? tr("Some records have no STATION_CALLSIGN or OPERATOR: enter your callsign above.") + " "
                                                         : "") +
                                              where)
                      severity:noStation ? 1 : -1];
        }
    } catch (...) {
    }
}

#pragma mark - Saving

// The ticked files written to the folder (chosen first when there is none); files already there are replaced only on a
// second press.
static void potaSave() {
    try {
        if (pota.buffer != buffer()) {
            potaPlan();
            [pota.w.pane setStatus:@"The log changed; check the list, then Save again." severity:1];
            return;
        }
        std::string dir = settings::potaFolder.get();
        if (dir.empty()) {  // the folder first, then this again with it
            chooseOpen(pota.w.window, @"Choose the folder for the activation logs", true, nil, ^(const std::string &chosen) {
                if (chosen.empty()) return;
                settings::potaFolder.set(chosen);
                pota.folder.stringValue = tilde(chosen);
                potaSave();
            });
            return;
        }
        std::string station = ADIFStd(pota.station.stringValue);
        settings::potaStation.set(station);
        std::vector<bool> ticked = [pota.w.pane.table ticked];
        std::vector<const adif::PotaFile *> chosen;
        for (size_t i = 0; i < pota.files.size(); ++i)
            if (i < ticked.size() && ticked[i]) chosen.push_back(&pota.files[i]);
        if (chosen.empty()) {
            [pota.w.pane setStatus:@"Nothing is ticked." severity:1];
            return;
        }
        for (const adif::PotaFile *f : chosen)
            if (f->station.empty()) {
                [pota.w.pane setStatus:@"Enter your callsign for the records without STATION_CALLSIGN or OPERATOR." severity:2];
                return;
            }
        std::string existing;
        for (const adif::PotaFile *f : chosen) {
            struct stat st{};
            if (stat((dir + "/" + f->name).c_str(), &st) == 0) existing += (existing.empty() ? "" : ", ") + f->name;
        }
        if (!existing.empty() && existing != pota.confirmReplace) {
            pota.confirmReplace = existing;
            [pota.w.pane setStatus:ADIFString(trf("Already in the folder: {files}. Press Save again to replace them.", {{"files", existing}}))
                      severity:1];
            return;
        }
        size_t saved = 0;
        for (const adif::PotaFile *f : chosen) {
            std::string error;
            if (!writeFile(dir + "/" + f->name, f->text, &error)) {
                [pota.w.pane setStatus:ADIFString(trf("Could not save {file}: {why}", {{"file", f->name}, {"why", error}})) severity:2];
                return;
            }
            ++saved;
        }
        pota.confirmReplace.clear();
        [pota.w.pane setStatus:ADIFString(trf("Saved {files} to {folder}.", {{"files", plural(saved, "file")},
                                                                             {"folder", ADIFStd(tilde(dir))}}) + " " +
                                          (pota.shown == adif::Program::WWFF   ? tr("Send them to your national WWFF log manager.")
                                           : pota.shown == adif::Program::SOTA ? tr("Upload them at sotadata.org.uk.")
                                                                               : tr("Upload them at pota.app, My Log Uploads.")))
                  severity:3];
    } catch (...) {
        [pota.w.pane setStatus:@"Something went wrong saving the files." severity:2];
    }
}

// A tie goes to the callsign first in alphabetical order.
std::string usualStation(std::string_view text, const adif::DocModel &m) {
    std::map<std::string, size_t> n;
    for (const adif::Record &r : adif::records(text, m)) {
        std::string s = adif::stationCall(r);
        if (!s.empty()) ++n[s];
    }
    std::string best;
    size_t most = 0;
    for (const auto &kv : n)
        if (kv.second > most) most = kv.second, best = kv.first;
    return best;
}

void potaDocumentChanged() {
    if (pota.w && pota.w.window.visible) potaPlan();
}

}  // namespace logtools::internal

#pragma mark - The commands and the window

namespace logtools {

void cmdExportPota() { openPotaExport(trackerProgram()); }
void openActivationExport(adif::Program p) { openPotaExport(p); }

}  // namespace logtools

namespace logtools::internal {

void openPotaExport(adif::Program program) {
    try {
        NppHandle h = scintilla();
        const adif::LintResult &r = lint(h);
        if (!pota.w) {
            ADIFTaskWindow *w = [[ADIFTaskWindow alloc] initWithTitle:@"Export Activation Logs" identifier:@"export.activations.window"
                                                                 size:NSMakeSize(900, 500) headline:NO];
            pota.w = w;
            [w.pane addOptionRow:@[ ADIFLabel(@"Export:"), families::popup(families::kExport, families::kExportActivations) ]];
            pota.program = ADIFPopup(@[ @"POTA", @"WWFF", @"SOTA" ]);
            ADIFOnAction(pota.program, ^{ potaPlan(); });
            [w.pane addOptionRow:@[ ADIFLabel(@"Program:"), pota.program ]];
            pota.station = ADIFTextField(@"e.g. K1ABC", 120);
            [w.pane addOptionRow:@[ ADIFLabel(@"Callsign for records without STATION_CALLSIGN or OPERATOR:"), pota.station ]];
            pota.folder = ADIFLabel(@"");
            pota.folder.lineBreakMode = NSLineBreakByTruncatingMiddle;
            [pota.folder.widthAnchor constraintLessThanOrEqualToConstant:460].active = YES;
            NSButton *choose = [NSButton buttonWithTitle:T(@"Choose…") target:nil action:nil];
            ADIFOnAction(choose, ^{
                chooseOpen(pota.w.window, @"Choose the folder for the activation logs", true, nil, ^(const std::string &dir) {
                    if (dir.empty()) return;
                    settings::potaFolder.set(dir);
                    potaPlan();
                });
            });
            [w.pane addOptionRow:@[ ADIFLabel(@"Save to:"), pota.folder, choose ]];
            [w.pane.table setColumns:std::vector<ADIFRecordsColumn>{{"file", "File", 250}, {"park", "Reference", 100}, {"date", "UTC Date", 84},
                                      {"records", "Records", 60}, {"qsos", "QSOs", 48}, {"notes", "Notes", 300}}
                checkboxes:YES
                  sortable:NO];
            pota.save = [w.pane addButton:@"Save Files" trailing:YES action:^{ potaSave(); }];
            [w.pane setDefaultButton:pota.save];
            ui::observe(NSControlTextDidChangeNotification, pota.station, nil, ^(NSNotification *n) { potaPlan(); });
        }
        [pota.program selectItemAtIndex:program == adif::Program::WWFF ? 1 : program == adif::Program::SOTA ? 2 : 0];
        std::string station = settings::potaStation.get();
        if (station.empty()) station = settings::stationCall.get();  // Settings → Station & Profiles, or the Your Station panel
        std::string usual = usualStation(adifhost::text(h), r.model);
        pota.station.stringValue = ADIFString(usual.empty() ? station : usual);
        potaPlan();
        [pota.w show];
    } catch (...) {
    }
}

}  // namespace logtools::internal
