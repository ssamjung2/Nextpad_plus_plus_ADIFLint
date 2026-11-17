#import "Services/Station.h"
#import "Foundation/L10n.h"

#import "Tools/CheckLog.h"
#import "Tools/LogTools.h"
#import "Foundation/Network.h"
#import "Foundation/PluginHost.h"
#import "UI/Theme.h"
#import "Foundation/Strings.h"
#import "Tools/TaskWindow.h"
#import "UI/Controls.h"
#import "Services/PotaParks.h"
#import "Services/Lookup.h"
#import "Windowing/Console.h"
#import "Foundation/Observe.h"
#include "adif_lint.h"

NSString *const ADIFStationProfileChangedNotification = @"ADIFStationProfileChanged";
#include "adif_programs.h"

#include <sys/stat.h>

using namespace adifhost;

namespace station {
namespace {

// ── Profiles file ──

std::string profilesPath() {
    std::string dir = configDir();
    return dir.empty() ? std::string() : dir + "/ADIFLint-profiles.adi";
}

struct Cache {
    std::vector<adif::StationProfile> list;
    time_t mtime = -1;
    off_t size = -1;
} cache;

bool save(const std::vector<adif::StationProfile> &list) {
    std::string path = profilesPath();
    if (path.empty()) return false;
    std::string text = adif::profilesText(list, ADIFLINT_VERSION, utcNow("%Y%m%d %H%M%S"));
    NSData *data = [NSData dataWithBytes:text.data() length:text.size()];
    if (![data writeToFile:ADIFString(path) options:NSDataWritingAtomic error:nil]) return false;
    cache.list = list;
    struct stat st{};
    if (stat(path.c_str(), &st) == 0) cache.mtime = st.st_mtime, cache.size = st.st_size;
    return true;
}

// ── Activation (kept in ADIFLint.ini so it survives a restart) ──

struct Activation {
    bool active = false;
    adif::Program program = adif::Program::POTA;
    std::vector<std::string> refs;
};

Activation activation() {
    Activation a;
    a.active = setting("activationActive") == "1";
    std::string p = setting("activationProgram");
    a.program = p == "WWFF" ? adif::Program::WWFF : p == "SOTA" ? adif::Program::SOTA : adif::Program::POTA;
    std::vector<std::string> bad;
    std::string why;
    a.refs = adif::parseReferences(a.program, setting("activationRefs"), &bad, &why);
    if (a.refs.empty()) a.active = false;
    return a;
}

std::string joined(const std::vector<std::string> &v, const char *sep) {
    std::string out;
    for (const std::string &s : v) out += (out.empty() ? "" : sep) + s;
    return out;
}

}  // namespace

std::vector<adif::StationProfile> profiles() {
    std::string path = profilesPath();
    struct stat st{};
    if (path.empty() || stat(path.c_str(), &st) != 0) {
        cache = Cache{};
        return {};
    }
    if (st.st_mtime != cache.mtime || st.st_size != cache.size) {
        NSData *data = [NSData dataWithContentsOfFile:ADIFString(path)];
        std::string text = data ? std::string((const char *)data.bytes, data.length) : std::string();
        cache.list = adif::parseProfiles(text);
        cache.mtime = st.st_mtime;
        cache.size = st.st_size;
    }
    return cache.list;
}

bool saveProfiles(const std::vector<adif::StationProfile> &list) {
    if (!save(list)) return false;
    stationChanged();
    scriptsChanged();
    return true;
}

std::string profilesFile() { return profilesPath(); }

// Station Profiles are a page of Settings: its Profiles.
void cmdStationProfiles() { openProfiles(std::string(), false); }

// Station Facts: New QSO's profile's, else the first's, opened at its facts in Settings.
void cmdStationFacts() {
    std::vector<adif::StationProfile> list = profiles();
    NSInteger chosen = chosenProfile();
    std::string name = chosen > 0 && (size_t)chosen <= list.size() ? list[(size_t)chosen - 1].name : list.empty() ? std::string() : list[0].name;
    openProfiles(name, true);
}

bool profileForCall(const std::string &call, adif::StationProfile *out) {
    std::vector<adif::StationProfile> list = profiles();
    NSInteger chosen = chosenProfile();
    if (chosen > 0 && (size_t)chosen <= list.size()) {
        const adif::StationProfile &p = list[(size_t)chosen - 1];
        if (call.empty() || adif::equalsNoCase(p.get("STATION_CALLSIGN"), call)) return *out = p, true;
    }
    if (call.empty()) return false;
    for (const adif::StationProfile &p : list)
        if (adif::equalsNoCase(p.get("STATION_CALLSIGN"), call)) return *out = p, true;
    return false;
}

// ── New QSO's station ──

NSInteger chosenProfile() {
    std::string name = setting("qsoProfile");
    if (name.empty()) return 0;
    std::vector<adif::StationProfile> list = profiles();
    for (size_t i = 0; i < list.size(); ++i)
        if (list[i].name == name) return (NSInteger)i + 1;
    return 0;
}

void chooseProfile(NSInteger index) {
    std::vector<adif::StationProfile> list = profiles();
    setSetting("qsoProfile", index >= 1 && (size_t)index <= list.size() ? list[(size_t)index - 1].name : std::string());
    stationChanged();
    [NSNotificationCenter.defaultCenter postNotificationName:ADIFStationProfileChangedNotification object:nil];
}

std::string defaultProfile() { return setting("profileDefault"); }

void setDefaultProfile(const std::string &name) {
    setSetting("profileDefault", name);
    [NSNotificationCenter.defaultCenter postNotificationName:ADIFStationProfileChangedNotification object:nil];
}

void applyDefaultProfile() {
    std::string name = defaultProfile();
    if (name.empty()) return;
    std::vector<adif::StationProfile> list = profiles();
    for (size_t i = 0; i < list.size(); ++i)
        if (list[i].name == name) return chooseProfile((NSInteger)i + 1);
}

adif::FieldList stationFields() {
    adif::FieldList out;
    NSInteger i = chosenProfile();
    std::vector<adif::StationProfile> list = profiles();
    if (i >= 1 && (size_t)i <= list.size()) out = list[(size_t)i - 1].fields;
    Activation a = activation();
    if (a.active) out = adif::overlay(out, adif::activationFields(a.program, a.refs));
    return out;
}

std::string stationLabel() {
    std::string out;
    NSInteger i = chosenProfile();
    std::vector<adif::StationProfile> list = profiles();
    if (i >= 1 && (size_t)i <= list.size()) out = trf("profile {name}", {{"name", list[(size_t)i - 1].name}});
    Activation a = activation();
    if (a.active) out += (out.empty() ? "" : ", ") + trf("activating {refs}", {{"refs", joined(a.refs, ", ")}});
    return out;
}

std::string activationProgress(std::string_view text, const adif::DocModel &m) {
    Activation a = activation();
    if (!a.active) return "";
    std::string today = utcNow("%Y%m%d"), out;
    for (const adif::Activation &act : adif::programActivations(text, m, a.program, setting("stationCall"))) {
        if (std::find(a.refs.begin(), a.refs.end(), act.park) == a.refs.end()) continue;
        if (a.program != adif::Program::WWFF && act.date != today) continue;
        bool sota = a.program == adif::Program::SOTA, pota = a.program == adif::Program::POTA;
        adif::i18n::Args args = {{"park", act.park}, {"n", std::to_string(act.qsos)}, {"needed", std::to_string(act.needed)}};
        std::string line = act.activated() ? trf(pota ? "{park} today: {n}, activated" : sota ? "{park}: {n} stations, activated" : "{park}: {n}, activated", args)
                                           : trf(pota ? "{park} today: {n} of {needed}" : sota ? "{park}: {n} of {needed} stations" : "{park}: {n} of {needed}",
                                                 args);
        out += (out.empty() ? "" : "  ·  ") + line;
    }
    if (out.empty()) out = trf("{refs}: no QSOs yet", {{"refs", joined(a.refs, ", ")}});
    return out;
}

// ── Start Activation ──

namespace {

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

std::string activationFolder() {
    std::string f = setting("activationFolder");
    if (f.empty()) f = setting("logsFolder");
    if (f.empty()) f = ADIFStd(NSHomeDirectory()) + "/Documents";
    return f;
}

std::string callFor(NSInteger profileIndex) {
    std::vector<adif::StationProfile> list = profiles();
    if (profileIndex >= 1 && (size_t)profileIndex <= list.size()) {
        std::string c = list[(size_t)profileIndex - 1].get("STATION_CALLSIGN");
        if (!c.empty()) return c;
    }
    return setting("stationCall");
}

// Refresh the window: what was typed, the file it would start, and the references' history.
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
    for (const std::string &r : refs) rows.push_back({r, logtools::referenceLine(r)});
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
                     {{"refs", joined(a.refs, ", ")}, {"program", programName(a.program)}});
    else status = tr("Choose the program and the references, then Start: New QSO opens with your station and the activation's fields filled in.");
    if (call.empty() && newFile && severity < 0)
        status += " " + tr("No callsign yet: add it in Settings (Your Station) or a profile."), severity = 1;
    [st.w.pane setStatus:ADIFString(status) severity:severity];
}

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
    setSetting("activationProgram", adif::programName(p));
    setSetting("activationRefs", joined(refs, ","));
    setSetting("activationActive", "1");
    std::vector<adif::StationProfile> list = profiles();
    setSetting("qsoProfile", profile >= 1 && (size_t)profile <= list.size() ? list[(size_t)profile - 1].name : std::string());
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
        setSetting("activationLog", path);
        if (!openFile(path, true)) {
            [st.w.pane setStatus:@"Nextpad++ did not open the new log. Open it from the folder, then New QSO." severity:2];
            return;
        }
        [st.w.pane setStatus:ADIFString(trf(existed ? "Opened {file}; New QSO opens on it." : "Started {file}; New QSO opens on it.",
                                            {{"file", ADIFStd(ADIFString(path).lastPathComponent)}}))
                severity:3];
    } else {
        setSetting("activationLog", path());
        openNewQso();
    }
    stationChanged();
    starterShow();
    console::openActivation();
}

void finishActivation() {
    Activation a = activation();
    if (!a.active) return;
    std::string log = setting("activationLog");
    if (!log.empty() && log != path()) {
        [st.w.pane setStatus:ADIFString(trf("Switch to the activation's log ({file}) first, then Finish.", {{"file", ADIFStd(ADIFString(log).lastPathComponent)}}))
                severity:2];
        return;
    }
    setSetting("activationActive", "0");
    stationChanged();
    checklog::cmdCheckLog();
    logtools::openActivationExport(a.program);
    std::string next = a.program == adif::Program::POTA ? tr("upload each park's file on pota.app (My Log Uploads)")
                       : a.program == adif::Program::WWFF ? tr("send the file to your national WWFF log manager")
                                                          : tr("upload the file to the SOTA database");
    [st.w.pane setStatus:ADIFString(trf("Finished {refs}. Repair anything Check Log lists, save the files in Export, then {next}. Upload... sends the QSOs "
                                        "to QRZ.com, LoTW, Club Log or eQSL.",
                                        {{"refs", joined(a.refs, ", ")}, {"next", next}}))
            severity:3];
    starterShow();
    st.pota.hidden = a.program != adif::Program::POTA;
}

}  // namespace

void cmdStartActivation() {
    console::openActivation();
    if (!st.w) {
        ADIFTaskWindow *w = [[ADIFTaskWindow alloc] initWithTitle:@"Start Activation" size:NSMakeSize(760, 460) headline:NO];
        st.w = w;
        st.program = ADIFPopup(@[ @"POTA", @"WWFF", @"SOTA" ]);
        std::string last = setting("activationProgram");
        [st.program selectItemAtIndex:last == "WWFF" ? 1 : last == "SOTA" ? 2 : 0];
        NSComboBox *refs = [[NSComboBox alloc] initWithFrame:NSZeroRect];  // POTA: a park found by name as you type
        refs.placeholderString = T(@"e.g. US-7929, US-1234 for a two-fer, or a park's name");
        [refs.widthAnchor constraintEqualToConstant:300].active = YES;
        refs.identifier = @"activation.refs";
        ADIFSuggestAsYouType(refs, ^(NSString *part) { return chosenProgram() == adif::Program::POTA ? ADIFParkSuggestions(part) : @[]; });
        st.refs = refs;
        st.refs.stringValue = ADIFString(joined(activation().refs, ", "));
        [w.pane addOptionRow:@[ ADIFLabel(@"Program:"), st.program, ADIFLabel(@"References:"), st.refs ]];
        st.profile = ADIFPopup(@[ @"Your Station (Settings)" ]);
        NSButton *edit = [NSButton buttonWithTitle:T(@"Profiles...") target:nil action:nil];
        ADIFOnAction(edit, ^{ cmdStationProfiles(); });
        [w.pane addOptionRow:@[ ADIFLabel(@"Station:"), st.profile, edit ]];
        st.target = ADIFPopup(@[ @"A new log file", @"The log that's open" ]);
        st.folder = ADIFLabel(@"");
        st.folder.lineBreakMode = NSLineBreakByTruncatingMiddle;
        [st.folder.widthAnchor constraintLessThanOrEqualToConstant:300].active = YES;
        NSButton *choose = [NSButton buttonWithTitle:T(@"Choose...") target:nil action:nil];
        ADIFOnAction(choose, ^{
            NSOpenPanel *panel = [NSOpenPanel openPanel];
            panel.canChooseDirectories = YES;
            panel.canChooseFiles = NO;
            panel.canCreateDirectories = YES;
            panel.message = T(@"Choose the folder for activation logs");
            std::string dir;
            if (const char *test = getenv("ADIFLINT_TEST_FOLDER")) dir = test;
            else if ([panel runModal] == NSModalResponseOK) dir = ADIFStd(panel.URL.path);
            if (dir.empty()) return;
            setSetting("activationFolder", dir);
            starterShow();
        });
        [w.pane addOptionRow:@[ ADIFLabel(@"Log to:"), st.target, ADIFLabel(@"in"), st.folder, choose ]];
        st.file = ADIFLabel(@"");
        st.file.lineBreakMode = NSLineBreakByTruncatingMiddle;
        [w.pane addOptionRow:@[ ADIFLabel(@"File:"), st.file ]];
        for (NSControl *c in @[ st.program, st.profile, st.target ]) ADIFOnAction(c, ^{ starterShow(); });
        ui::observe(NSControlTextDidChangeNotification, st.refs, nil, ^(NSNotification *n) { starterShow(); });
        [w.pane.table setColumns:std::vector<ADIFToolColumn>{{"ref", "Reference", 110}, {"history", "Your logs", 560}} checkboxes:NO sortable:NO];
        st.finish = [w.pane addButton:@"Finish..." trailing:NO action:^{ finishActivation(); }];
        st.pota = [w.pane addButton:@"Open pota.app Uploads" trailing:NO action:^{
            // docs.pota.app "Submitting logs" (checked 2026-10-09) links this page.
            ADIFOpenURL(@"https://pota.app/#/user/logs");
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

}  // namespace station
