// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// Start Activation: see StartActivation.h. Its parts: what the window shows, starting an activation (a program's
// references, a profile, a new log or the open one), finishing it (Check Log and the export), and the window.
#import "Tools/StartActivation.h"
#import "Foundation/L10n.h"

#import "Tools/CheckLog.h"
#import "Tools/LogTools.h"
#import "Services/LogsFolder.h"
#import "Foundation/Network.h"
#import "Foundation/PluginHost.h"
#import "Foundation/Strings.h"
#import "Tools/TaskWindow.h"
#import "UI/Controls.h"
#import "UI/Presenting.h"
#import "Services/PotaParks.h"
#import "Services/Station.h"
#import "Windowing/Console.h"
#import "Foundation/Observe.h"
#include "adif_layout.h"
#include "adif_lint.h"
#include "adif_programs.h"

using namespace adifhost;
using namespace station;

namespace startactivation {
namespace {

#pragma mark - What the window shows

struct Starter {
    ADIFTaskWindow *w = nil;
    NSPopUpButton *program = nil, *profile = nil, *target = nil;
    NSTextField *refs = nil, *folder = nil, *file = nil;
    NSButton *start = nil, *finish = nil, *pota = nil;
} st;

adif::Program chosenProgram() {
    NSInteger i = st.program.indexOfSelectedItem;
    return i == 1 ? adif::Program::WWFF : i == 2 ? adif::Program::SOTA : adif::Program::POTA;
}

// The folder new activation logs go in: the one chosen, else the logs folder, else ~/Documents.
std::string activationFolder() {
    std::string f = settings::activationFolder.get();
    if (f.empty()) f = settings::logsFolder.get();
    if (f.empty()) f = ADIFStd(NSHomeDirectory()) + "/Documents";
    return f;
}

// The callsign a new log is named for: the profile's STATION_CALLSIGN (index 0 is Your Station), else the one in Settings.
std::string callFor(NSInteger profileIndex) {
    std::vector<adif::StationProfile> list = profiles();
    if (profileIndex >= 1 && (size_t)profileIndex <= list.size()) {
        std::string c = list[(size_t)profileIndex - 1].get("STATION_CALLSIGN");
        if (!c.empty()) return c;
    }
    return settings::stationCall.get();
}

// The window made again: the profiles, the file it would start, each reference's line from your logs, and the status.
void starterShow() {
    if (!st.w) return;
    [st.w.pane setTarget:TF(@"Open log: {name}", @{@"name" : ADIFString(documentName())})];
    std::vector<adif::StationProfile> list = profiles();
    NSInteger keep = st.profile.indexOfSelectedItem;
    [st.profile removeAllItems];
    [st.profile addItemWithTitle:T(@"Your Station (Settings)")];
    for (const adif::StationProfile &p : list) [st.profile addItemWithTitle:ADIFString(p.name)];
    [st.profile selectItemAtIndex:keep >= 0 && keep < st.profile.numberOfItems ? keep : 0];

    adif::Program p = chosenProgram();
    std::vector<std::string> bad;
    std::string why;
    std::vector<std::string> refs = adif::parseReferences(p, ADIFStd(st.refs.stringValue), &bad, &why);
    bool newFile = st.target.indexOfSelectedItem == 0;
    std::string call = callFor(st.profile.indexOfSelectedItem);
    std::string name = adif::activationFileName(p, call, refs, utcNow("%Y%m%d"));
    st.folder.stringValue = ADIFString(activationFolder()).stringByAbbreviatingWithTildeInPath;
    st.file.stringValue = newFile ? (refs.empty() ? @"" : ADIFString(name)) : ADIFString("into " + documentName());
    std::vector<std::vector<std::string>> rows;
    for (const std::string &r : refs) rows.push_back({r, logsfolder::referenceLine(r)});
    [st.w.pane.table setRows:rows severities:std::vector<int>()];
    st.start.enabled = !refs.empty() && why.empty();
    Activation a = activation();
    st.finish.enabled = a.active;
    st.pota.hidden = !(a.active && a.program == adif::Program::POTA);
    std::string status;
    int severity = -1;
    if (!why.empty() && !ADIFStd(st.refs.stringValue).empty()) status = why, severity = 2;
    else if (a.active)
        status = trf("Activating {refs}. New QSO writes {program} fields in every QSO; Finish checks the log and opens the export.",
                     {{"refs", ADIFJoined(a.refs, ", ")}, {"program", programName(a.program)}});
    else status = tr("Choose the program and the references, then Start: New QSO opens with your station and the activation's fields filled in.");
    if (call.empty() && newFile && severity < 0)
        status += " " + tr("No callsign yet: add it in Settings (Your Station) or a profile."), severity = 1;
    [st.w.pane setStatus:ADIFString(status) severity:severity];
}

#pragma mark - Starting and finishing

void startActivation() {
    adif::Program p = chosenProgram();
    std::vector<std::string> bad;
    std::string why;
    std::vector<std::string> refs = adif::parseReferences(p, ADIFStd(st.refs.stringValue), &bad, &why);
    if (!why.empty() || refs.empty()) {
        [st.w.pane setStatus:ADIFString(why.empty() ? tr("Type a reference.") : why) severity:2];
        return;
    }
    NSInteger profile = st.profile.indexOfSelectedItem;
    settings::activationProgram.set(adif::programName(p));
    settings::activationRefs.set(ADIFJoined(refs, ","));
    settings::activationActive.set(true);
    std::vector<adif::StationProfile> list = profiles();
    settings::qsoProfile.set(profile >= 1 && (size_t)profile <= list.size() ? list[(size_t)profile - 1].name : std::string());
    if (st.target.indexOfSelectedItem == 0) {
        std::string dir = activationFolder();
        std::string path = dir + "/" + adif::activationFileName(p, callFor(profile), refs, utcNow("%Y%m%d"));
        [[NSFileManager defaultManager] createDirectoryAtPath:ADIFString(dir) withIntermediateDirectories:YES attributes:nil error:nil];
        bool existed = [[NSFileManager defaultManager] fileExistsAtPath:ADIFString(path)];
        if (!existed) {
            std::string header = adif::newLogHeader(ADIFLINT_VERSION, utcNow("%Y%m%d %H%M%S"), "\n");
            NSData *data = [NSData dataWithBytes:header.data() length:header.size()];
            NSError *error = nil;
            if (![data writeToFile:ADIFString(path) options:NSDataWritingAtomic error:&error]) {
                [st.w.pane setStatus:TF(@"Could not create the log: {why}", @{@"why" : error.localizedDescription ?: @"?"})
                        severity:2];
                return;
            }
        }
        settings::activationLog.set(path);
        if (!openFile(path, true)) {
            [st.w.pane setStatus:@"Nextpad++ did not open the new log. Open it from the folder, then New QSO." severity:2];
            return;
        }
        [st.w.pane setStatus:ADIFString(trf(existed ? "Opened {file}; New QSO opens on it." : "Started {file}; New QSO opens on it.",
                                            {{"file", ADIFStd(ADIFString(path).lastPathComponent)}}))
                severity:3];
    } else {
        settings::activationLog.set(path());
        openNewQso();
    }
    stationChanged();
    starterShow();
    console::showView(adif::layout::View::Activation);
}

void finishActivation() {
    Activation a = activation();
    if (!a.active) return;
    std::string log = settings::activationLog.get();
    if (!log.empty() && log != path()) {
        [st.w.pane setStatus:ADIFString(trf("Switch to the activation's log ({file}) first, then Finish.",
                                            {{"file", ADIFStd(ADIFString(log).lastPathComponent)}}))
                severity:2];
        return;
    }
    settings::activationActive.set(false);
    stationChanged();
    checklog::cmdCheckLog();
    logtools::openActivationExport(a.program);
    std::string next = a.program == adif::Program::POTA ? tr("upload each park's file on pota.app (My Log Uploads)")
                       : a.program == adif::Program::WWFF ? tr("send the file to your national WWFF log manager")
                                                          : tr("upload the file to the SOTA database");
    [st.w.pane
        setStatus:ADIFString(trf("Finished {refs}. Repair anything Check Log lists, save the files in Export, then {next}. Upload… sends the QSOs "
                                 "to QRZ.com, LoTW, Club Log or eQSL.",
                                 {{"refs", ADIFJoined(a.refs, ", ")}, {"next", next}}))
         severity:3];
    starterShow();
    st.pota.hidden = a.program != adif::Program::POTA;
}

}  // namespace

#pragma mark - The window

void cmdStartActivation() {
    console::showView(adif::layout::View::Activation);
    if (!st.w) {
        ADIFTaskWindow *w = [[ADIFTaskWindow alloc] initWithTitle:@"Start Activation" identifier:@"startactivation.window"
                                                             size:NSMakeSize(760, 460) headline:NO];
        st.w = w;
        st.program = ADIFPopup(@[ @"POTA", @"WWFF", @"SOTA" ]);
        std::string last = settings::activationProgram.get();
        [st.program selectItemAtIndex:last == "WWFF" ? 1 : last == "SOTA" ? 2 : 0];
        NSComboBox *refs = [[NSComboBox alloc] initWithFrame:NSZeroRect];  // POTA: a park found by name as you type
        refs.placeholderString = T(@"e.g. US-7929, US-1234 for a two-fer, or a park's name");
        [refs.widthAnchor constraintEqualToConstant:300].active = YES;
        refs.identifier = @"activation.refs";
        ADIFSuggestAsYouType(refs, ^(NSString *part) { return chosenProgram() == adif::Program::POTA ? ADIFParkSuggestions(part) : @[]; });
        st.refs = refs;
        st.refs.stringValue = ADIFString(ADIFJoined(activation().refs, ", "));
        [w.pane addOptionRow:@[ ADIFLabel(@"Program:"), st.program, ADIFLabel(@"References:"), st.refs ]];
        st.profile = ADIFPopup(@[ @"Your Station (Settings)" ]);
        NSButton *edit = [NSButton buttonWithTitle:T(@"Profiles…") target:nil action:nil];
        ADIFOnAction(edit, ^{ cmdStationProfiles(); });
        [w.pane addOptionRow:@[ ADIFLabel(@"Station:"), st.profile, edit ]];
        st.target = ADIFPopup(@[ @"A new log file", @"The log that's open" ]);
        st.folder = ADIFLabel(@"");
        st.folder.lineBreakMode = NSLineBreakByTruncatingMiddle;
        [st.folder.widthAnchor constraintLessThanOrEqualToConstant:300].active = YES;
        NSButton *choose = [NSButton buttonWithTitle:T(@"Choose…") target:nil action:nil];
        ADIFOnAction(choose, ^{
            NSOpenPanel *panel = [NSOpenPanel openPanel];
            panel.canChooseDirectories = YES;
            panel.canChooseFiles = NO;
            panel.canCreateDirectories = YES;
            panel.message = T(@"Choose the folder for activation logs");
            auto chosen = ^(const std::string &dir) {
                if (dir.empty()) return;
                settings::activationFolder.set(dir);
                starterShow();
            };
            if (const char *test = getenv("ADIFLINT_TEST_FOLDER")) return chosen(test);
            ui::runPanel(panel, st.w.window, ^(NSURL *url) { chosen(url ? ADIFStd(url.path) : std::string()); });
        });
        [w.pane addOptionRow:@[ ADIFLabel(@"Log to:"), st.target, ADIFLabel(@"in"), st.folder, choose ]];
        st.file = ADIFLabel(@"");
        st.file.lineBreakMode = NSLineBreakByTruncatingMiddle;
        [w.pane addOptionRow:@[ ADIFLabel(@"File:"), st.file ]];
        for (NSControl *c in @[ st.program, st.profile, st.target ]) ADIFOnAction(c, ^{ starterShow(); });
        ui::observe(NSControlTextDidChangeNotification, st.refs, nil, ^(NSNotification *n) { starterShow(); });
        [w.pane.table setColumns:std::vector<ADIFRecordsColumn>{{"ref", "Reference", 110}, {"history", "Your logs", 560}} checkboxes:NO sortable:NO];
        st.finish = [w.pane addButton:@"Finish…" trailing:NO action:^{ finishActivation(); }];
        st.pota = [w.pane addButton:@"Open pota.app Uploads" trailing:NO action:^{
            // docs.pota.app "Submitting logs" (checked 2026-10-09) links this page. Refused in Offline Mode, said in the status line.
            ADIFOpenURL(@"https://pota.app/#/user/logs", ^(NSString *why) {
                [st.w.pane setStatus:why severity:1];
                [st.w.pane announce:why];
            });
        }];
        st.start = [w.pane addButton:@"Start" trailing:YES action:^{ startActivation(); }];
        [w.pane setDefaultButton:st.start];
    }
    NSInteger chosen = chosenProfile();
    starterShow();
    [st.profile selectItemAtIndex:chosen < st.profile.numberOfItems ? chosen : 0];
    starterShow();
    [st.w show];
}

}  // namespace startactivation
