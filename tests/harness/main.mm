// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The host harness's runner: it loads ADIFLint.dylib as Nextpad++ does (dlopen and the five C exports) and drives it against a
// simulated host and Scintilla document (Harness.h); a message the host doesn't model fails the run, so a new dependency is noticed.
// Its parts: the modes and their parts; listing them; a part that throws or crashes; and main, which runs a mode's parts in order.
//   host_harness ADIFLint.dylib LOOKUP_FIXTURE_DIR [surface ...]   the mode's parts in order, or only the named surfaces'
//   host_harness --list                                            the surfaces of each mode, with their parts
// A mode is its ini, seeded before the plugin loads, and its parts. Named surfaces (else those in ADIFLINT_TEST_SURFACES) run alone,
// after the earlier parts their `after` names, run quietly: their checks neither counted nor printed.
// See CONTRIBUTING.md, "Test", and ADIFLINT_TEST_VERBOSE in Harness.h.
#import "Harness.h"
#import "Parts.h"

#include <cxxabi.h>
#include <csignal>
#include <sstream>
#include <typeinfo>

namespace {

#pragma mark - The modes and their parts

struct Part {
    const char *surface, *name;
    void (*run)();
    std::vector<std::string> after;  // earlier parts whose state this one needs: "Surface.part", or "Surface" for all of its parts before
};

struct Mode {
    const char *name, *variable;  // the variable that chooses it (none: the full run)
    void (*seedIni)();
    std::vector<Part> parts;
    bool endsAfterParts;  // the language report and the benchmark: the run ends after its parts with REPORT DONE, exit 0, no tear-down
};

// The modes, in the order their variables are looked at: the panels in their hosts; the Map never opened; the language report
// (tools/lang-report.sh); the Map's benchmark (tools/map-benchmark.sh); layouts saved by a newer build; windows where they were left,
// which runs the harness again as the next start; New QSO's contact on the maps; and the full run, which no variable chooses. In the
// full run every part's `after` has run already, so nothing is added.
const std::vector<Mode> &modes() {
    static const std::vector<Mode> all = {
        {"containment", "ADIFLINT_TEST_CONTAINMENT", panelhosts::seedIni, {
        {"PanelHosts", "panelHosts", panelhosts::panelHosts, {}},
        }, false},
        {"docs", "ADIFLINT_TEST_DOCS", interactivemap::docsIni, {
        {"InteractiveMap", "docsWindows", interactivemap::docsWindows, {}},
        }, false},
        {"unopened", "ADIFLINT_TEST_UNOPENED_MAP", interactivemap::seedIni, {
        {"InteractiveMap", "unopened", interactivemap::unopened, {}},
        }, false},
        {"lang", "ADIFLINT_TEST_LANG_REPORT", nullptr, {
        {"Shell", "sections", shell::sections, {}},
        {"LanguageReport", "report", languagereport::report, {}},
        {"PanelTable", "titles", paneltable::titles, {}},
        }, true},
        {"mapbenchmark", "ADIFLINT_TEST_MAP_BENCHMARK", mapbenchmark::seedIni, {
        {"MapBenchmark", "benchmark", mapbenchmark::benchmark, {}},
        }, true},
        {"versions", "ADIFLINT_TEST_LAYOUT_VERSIONS", operatingconsole::seedIni, {
        {"OperatingConsole", "versions", operatingconsole::versions, {}},
        }, false},
        {"frames", "ADIFLINT_TEST_WINDOW_FRAMES", windowframes::seedIni, {
        {"WindowFrames", "left", windowframes::left, {}},
        }, false},
        {"frames again", "ADIFLINT_TEST_WINDOW_FRAMES_AGAIN", windowframes::seedAgain, {
        {"WindowFrames", "again", windowframes::again, {}},
        }, false},
        {"contact", "ADIFLINT_TEST_CONTACT_ON_MAP", contactonmap::seedIni, {
        {"ContactOnMap", "staticMap", contactonmap::staticMap, {}},
        {"ContactOnMap", "staticMapMenu", contactonmap::staticMapMenu, {}},
        {"ContactOnMap", "marker", contactonmap::marker, {}},
        {"ContactOnMap", "moves", contactonmap::moves, {}},
        }, false},
        {"full", nullptr, nullptr, {
        {"Shell", "sections", shell::sections, {}},
        {"Shell", "panelsMenu", shell::panelsMenu, {}},
        {"Settings", "search", settings::search, {}},
        {"Shell", "nativeState", shell::nativeState, {}},
        {"Editor", "dwell", editor::dwell, {}},
        {"Settings", "welcome", settings::welcome, {}},
        {"Shell", "toolbar", shell::toolbar, {}},
        {"Editor", "colouring", editor::colouring, {}},
        {"Editor", "hover", editor::hover, {}},
        {"Editor", "reformat", editor::reformat, {}},
        {"Editor", "adx", editor::adx, {}},
        {"Editor", "autocomplete", editor::autocomplete, {}},
        {"Editor", "recordPanel", editor::recordPanel, {}},
        {"Editor", "settings", editor::settings, {}},
        {"NewQso", "logging", newqso::logging, {"Editor"}},
        {"Editor", "checkLogOnOpen", editor::checkLogOnOpen, {}},
        {"Editor", "adifVersion", editor::adifVersion, {}},
        {"NewQso", "fields", newqso::fields, {}},
        {"EnrichLog", "qrz", enrichlog::qrz, {}},
        {"Settings", "accounts", settings::accounts, {"EnrichLog.qrz"}},
        {"EnrichLog", "lookupsAgain", enrichlog::lookupsAgain, {"Settings.accounts"}},
        {"LogTools", "tools", logtools::tools, {}},
        {"ActivationsSpots", "spots", activationsspots::spots, {}},
        {"Uploads", "uploads", uploads::uploads, {"LogTools.tools", "ActivationsSpots.spots"}},
        {"Imports", "confirmations", imports::confirmations, {}},
        {"LogTable", "features", logtable::features, {"LogTools.tools", "Imports.confirmations"}},
        {"EnrichLog", "countryData", enrichlog::countryData, {"LogTable.features"}},
        {"NewQso", "lookups", newqso::lookups, {"EnrichLog.countryData"}},
        {"LogTools", "distance", logtools::distance, {"NewQso.lookups"}},
        {"Exports", "cabrillo", exports::cabrillo, {"LogTools.distance"}},
        {"Imports", "csv", imports::csv, {"Exports.cabrillo"}},
        {"LogTools", "sort", logtools::sort, {"Imports.csv"}},
        {"Activations", "programs", activations::programs, {"LogTools.tools", "LogTools.sort"}},
        {"Settings", "countryFile", settings::countryFile, {}},
        {"CheckLog", "problems", checklog::problems, {"Editor"}},
        {"LogTable", "spreadsheet", logtable::spreadsheet, {"LogTools.sort"}},
        {"LogTable", "edits", logtable::edits, {}},
        {"Activations", "profiles", activations::profiles, {"Settings.accounts"}},
        {"SyncActivity", "capture", syncactivity::capture, {"NewQso.logging"}},
        {"Contest", "fieldDay", contest::fieldDay, {}},
        {"Exports", "labels", exports::labels, {}},
        {"Settings", "referenceData", settings::referenceData, {}},
        {"Settings", "lotwUsers", settings::lotwUsers, {}},
        {"InteractiveMap", "opening", interactivemap::opening, {"Settings.countryFile"}},
        {"MapDisplay", "button", mapdisplay::button, {"InteractiveMap.opening"}},
        {"InteractiveMap", "drawing", interactivemap::drawing, {"InteractiveMap.opening"}},
        {"MapDisplay", "live", mapdisplay::live, {"InteractiveMap.drawing"}},
        {"InteractiveMap", "terrain", interactivemap::terrain, {}},
        {"InteractiveMap", "propagation", interactivemap::propagation, {}},
        {"Satellites", "layer", interactivemap::satellites, {"InteractiveMap.opening"}},
        {"Satellites", "aids", operatingaidspanel::satellite, {}},
        {"InteractiveMap", "overlays", interactivemap::overlays, {}},
        {"InteractiveMap", "pota", interactivemap::pota, {}},
        {"InteractiveMap", "programs", interactivemap::programs, {}},
        {"InteractiveMap", "panes", interactivemap::panes, {}},
        {"MapDisplay", "defaults", mapdisplay::defaults, {"InteractiveMap.opening"}},
        {"InteractiveMap", "mapDetail", interactivemap::mapDetail, {}},
        {"InteractiveMap", "spots", interactivemap::spots, {"Activations.profiles", "Contest.fieldDay"}},
        {"OperatingConsole", "startLogging", operatingconsole::startLogging, {"InteractiveMap.opening"}},
        {"InteractiveMap", "panesInFrames", interactivemap::panesInFrames, {"OperatingConsole.startLogging"}},
        {"Clocks", "panel", clocks::panel, {"OperatingConsole.startLogging"}},
        {"OperatingConsole", "layouts", operatingconsole::layouts, {}},
        {"InteractiveMap", "spotsAgain", interactivemap::spotsAgain, {}},
        {"InteractiveMap", "caches", interactivemap::caches, {"InteractiveMap.pota"}},
        {"InteractiveMap", "gestures", interactivemap::gestures, {"InteractiveMap.caches"}},
        {"InteractiveMap", "pictureLayers", interactivemap::pictureLayers, {"InteractiveMap.gestures"}},
        {"OperatingAids", "aids", operatingaids::aids, {"InteractiveMap", "MapDisplay", "OperatingConsole", "Clocks"}},
        {"OperatingAidsPanel", "suggestions", operatingaidspanel::suggestions, {"OperatingAids.aids"}},
        {"OperatingAidsPanel", "blocks", operatingaidspanel::blocks, {}},
        {"OperatingAidsPanel", "steps", operatingaidspanel::steps, {}},
        {"OperatingAidsPanel", "reference", operatingaidspanel::reference, {}},
        {"OperatingAidsPanel", "activities", operatingaidspanel::activities, {"InteractiveMap.spots"}},
        {"OperatingAidsPanel", "activationAndContest", operatingaidspanel::activationAndContest, {}},
        {"OperatingAidsPanel", "inConsole", operatingaidspanel::inConsole, {}},
        {"InteractiveMap", "togglesLeavePanels", interactivemap::togglesLeavePanels, {"OperatingAids.aids"}},
        {"InteractiveMap", "toolbarPanels", interactivemap::toolbarPanels, {}},
        {"InteractiveMap", "docs", interactivemap::docs, {}},
        {"InteractiveMap", "closing", interactivemap::closing, {}},
        {"OfflineMode", "offline", offlinemode::offline, {}},
        {"OfflineMode", "userAgent", offlinemode::userAgent, {}},
        {"PanelTable", "panels", paneltable::panels, {}},
        {"PanelTable", "commands", paneltable::commands, {}},
        {"WindowViews", "views", windowviews::views, {}},
        {"WindowViews", "commands", windowviews::commands, {}},
        {"WindowViews", "maptoolbar", windowviews::mapToolbars, {}},
        {"WindowViews", "mapmodes", windowviews::mapModes, {}},
        {"WindowViews", "activation", windowviews::activation, {}},
        {"WindowViews", "chosen", windowviews::chosenQso, {}},
        {"WindowViews", "mapdisplay", windowviews::mapDisplay, {}},
        {"WindowViews", "placing", windowviews::placing, {}},
        {"WindowViews", "logbook", windowviews::logbook, {}},
        {"WindowClicks", "clicks", windowviews::clicks, {}},
        {"MapDisplay", "neverWritten", mapdisplay::neverWritten, {}},
        {"LogTable", "rows", logtable::rows, {}},
        {"LogTable", "filters", logtable::filters, {}},
        {"LogTable", "panels", logtable::panels, {}},
        {"LogTable", "managing", logtable::managing, {}},
        {"LogTable", "files", logtable::files, {}},
        {"LogTable", "actions", logtable::actions, {}},
        {"LogTools", "stale", logtools::stale, {}},
        {"CheckLog", "stale", checklog::stale, {}},
        {"Exports", "stale", exports::stale, {}},
        {"EnrichLog", "stale", enrichlog::stale, {}},
        {"Imports", "stale", imports::stale, {"Settings.accounts"}},
        {"Uploads", "marks", uploads::marks, {"Settings.accounts"}},
        {"Uploads", "accountUsed", uploads::accountUsed, {"Settings.accounts"}},
        {"LogTools", "windows", logtools::windows, {"LogTools.tools", "Uploads.uploads", "Imports.confirmations", "Exports.cabrillo"}},
        {"WindowFrames", "identifiers", windowframes::identifiers,
         {"LogTools.tools", "Uploads.uploads", "Imports.confirmations", "Exports.cabrillo"}},
        {"Shell", "exports", shell::exports, {}},
        {"Shell", "settingsFile", shell::settingsFile, {}},
        {"Settings", "changes", settings::changes, {"SyncActivity.capture", "InteractiveMap.opening"}},
        {"Settings", "results", settings::results, {}},
        {"Settings", "lazy", settings::lazy, {"Activations.profiles"}},
        {"Settings", "statuses", settings::statuses, {"Activations.profiles"}},
        {"Settings", "downloads", settings::downloads, {}},
        {"Settings", "removes", settings::removes, {}},
        {"Settings", "kept", settings::kept, {}},
        {"Settings", "quiet", settings::quiet, {}},
        {"Settings", "found", settings::found, {}},
        {"Settings", "said", settings::said, {}},
        {"Looks", "matrix", looks::matrix, {"Settings.accounts", "SyncActivity.capture", "NewQso.lookups"}},
        {"Chores", "chores", chores::chores, {}},
        {"Appearances", "type", appearances::type, {"SyncActivity.capture"}},
        {"NewQso", "lateAnswer", newqso::lateAnswer, {}},
        {"NewQso", "quietSpots", newqso::quietSpots, {}},
        {"Appearances", "night", appearances::night, {}},
        }, false},
    };
    return all;
}

const Mode &modeNow() {
    for (const Mode &m : modes())
        if (!m.variable || getenv(m.variable)) return m;
    return modes().back();
}

#pragma mark - Listing them

void usage() {
    std::fprintf(stderr, "usage: host_harness ADIFLint.dylib LOOKUP_FIXTURE_DIR [surface ...]\n"
                         "       host_harness --list\n"
                         "No surface named: those in ADIFLINT_TEST_SURFACES (separated by spaces), or else every one.\n");
}

void list() {
    for (auto m = modes().rbegin(); m != modes().rend(); ++m) {
        std::printf("%s%s%s%s:\n", m->name, m->variable ? " (" : "", m->variable ?: "", m->variable ? ")" : "");
        std::vector<std::string> surfaces;
        std::map<std::string, std::string> partsOf;
        for (const Part &p : m->parts) {
            if (!partsOf.count(p.surface)) surfaces.push_back(p.surface);
            partsOf[p.surface] += std::string(partsOf[p.surface].empty() ? "" : ", ") + p.name;
        }
        for (const std::string &s : surfaces) std::printf("  %-18s %s\n", s.c_str(), partsOf[s].c_str());
    }
}

std::string idOf(const Part &p) { return std::string(p.surface) + "." + p.name; }

std::set<std::string> ran;  // the parts run so far, loudly or quietly

#pragma mark - A part that throws or crashes

// What a part threw, "" nothing: an Objective-C exception (a nil in an array literal, a key or selector the plugin doesn't have), a
// C++ one (std::out_of_range), or anything else. The part fails and the run goes on, so the count, the unmodelled messages and the
// general pasteboard are still checked at its end.
std::string thrownBy(const std::function<void()> &run) {
    @try {
        try {
            run();
        } catch (const std::exception &e) {
            int status = 0;
            char *name = abi::__cxa_demangle(typeid(e).name(), nullptr, nullptr, &status);
            std::string said = std::string(name && !status ? name : typeid(e).name()) + ": " + e.what();
            std::free(name);
            return said;
        }
    } @catch (NSException *e) {
        return std::string(e.name.UTF8String ?: "NSException") + ": " + (e.reason.UTF8String ?: "no reason");
    } @catch (...) {
        return "an exception that is neither an NSException nor a std::exception";
    }
    return "";
}

// The part running now ("Editor.settings"; "setUp", "tearDown"), for a crash's last line: a signal handler can only write what is
// already made.
char gPartNow[160] = "setUp";

void sayPartNow(const char *id) { std::snprintf(gPartNow, sizeof gPartNow, "%s", id); }

// A crash in a part (a nil string made into a std::string, an abort) ends the run: the last line names the part, so the reader
// needn't find it. The signal is raised again to end the process as it would have.
void crashed(int signal) {
    char number[3] = {(char)('0' + signal / 10 % 10), (char)('0' + signal % 10), '\0'};  // signals are under 100
    for (const char *piece : {"FAIL ", (const char *)gPartNow, ": crashed with signal ", (const char *)(signal < 10 ? number + 1 : number),
                              "; the run ends here, so its count isn't printed\n"})
        (void)!write(STDOUT_FILENO, piece, std::strlen(piece));
    std::signal(signal, SIG_DFL);
    std::raise(signal);
}

// Whether the Mac's screen is locked now: the session's CGSSessionScreenIsLocked (not in the SDK's headers; absent, not locked). While
// it is, the window server draws nothing new and the open and save panel service doesn't answer, so a check that reads the screen's
// picture, shows a popover or opens a save panel fails or waits: the run says so beside its count, and fails nothing for it.
bool screenLocked() {
    NSDictionary *session = CFBridgingRelease(CGSessionCopyCurrentDictionary());
    return [session[@"CGSSessionScreenIsLocked"] boolValue];
}

// The runner's own checks, in the full run: a part that throws each way is caught and said.
void runnerChecks() {
    std::string cxx = thrownBy([] { (void)std::string("short").substr(9); });
    CHECK(cxx.rfind("std::out_of_range: ", 0) == 0, "the runner: a part's C++ exception caught and said (%s)", cxx.c_str());
    std::string objc = thrownBy([] {
        NSString *none = nil;
        (void)@[ @"a", none ];
    });
    CHECK(objc.rfind("NSInvalidArgumentException: ", 0) == 0, "the runner: a part's nil in an array caught and said (%s)", objc.c_str());
    std::string selector = thrownBy([] { ((void (*)(id, SEL))objc_msgSend)([NSObject new], NSSelectorFromString(@"noSuchSelectorForTheRunner")); });
    CHECK(selector.find("unrecognized selector") != std::string::npos, "the runner: a selector the plugin no longer has caught and said (%s)",
          selector.c_str());
}

}  // namespace

#pragma mark - main

bool partRan(const char *id) { return ran.count(id) != 0; }

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc == 2 && !std::strcmp(argv[1], "--list")) {
            list();
            return 0;
        }
        if (argc < 3) {
            usage();
            return 2;
        }
        const Mode &mode = modeNow();
        // The surfaces named after the fixture folder, or else in ADIFLINT_TEST_SURFACES (separated by spaces), as ctest can pass them.
        std::vector<std::string> asked(argv + 3, argv + argc);
        if (asked.empty() && getenv("ADIFLINT_TEST_SURFACES")) {
            std::istringstream words(getenv("ADIFLINT_TEST_SURFACES"));
            for (std::string w; words >> w;) asked.push_back(w);
        }
        std::set<std::string> named;
        for (const std::string &s : asked) {
            bool known = std::any_of(mode.parts.begin(), mode.parts.end(), [&](const Part &p) { return p.surface == s; });
            if (!known) {
                std::fprintf(stderr, "host_harness: no surface %s in the %s run (host_harness --list lists them)\n", s.c_str(), mode.name);
                usage();
                return 2;
            }
            named.insert(s);
        }
        const char *verbose = getenv("ADIFLINT_TEST_VERBOSE");
        gVerbose = verbose && *verbose && std::strcmp(verbose, "0") != 0;
        ::argv = argv;

        // The parts to run: every part of the mode, or the named surfaces' and the earlier parts they need.
        std::set<std::string> needed;
        std::function<void(const Part &)> need = [&](const Part &p) {
            if (!needed.insert(idOf(p)).second) return;
            for (const std::string &a : p.after) {
                // "Surface.part", or "Surface": each of that surface's parts before this one
                bool found = false;
                for (const Part &q : mode.parts) {
                    if (&q == &p) break;
                    if (idOf(q) == a || q.surface == a) found = true, need(q);
                }
                if (!found) {
                    std::fprintf(stderr, "host_harness: %s needs %s, which the %s run doesn't have before it\n", idOf(p).c_str(), a.c_str(),
                                 mode.name);
                    std::exit(2);
                }
            }
        };
        for (const Part &p : mode.parts)
            if (named.empty() || named.count(p.surface)) need(p);

        for (int s : {SIGSEGV, SIGBUS, SIGILL, SIGFPE, SIGABRT, SIGTRAP}) std::signal(s, crashed);
        if (!setUp(mode.seedIni)) return 1;
        if (!mode.variable) runnerChecks();
        std::vector<std::string> lockedAt;  // the parts that began with the screen locked
        for (const Part &p : mode.parts) {
            if (!needed.count(idOf(p))) continue;
            sayPartNow(idOf(p).c_str());
            if (screenLocked()) lockedAt.push_back(idOf(p));
            bool quiet = gQuiet = !named.empty() && !named.count(p.surface);
            std::string threw = thrownBy(p.run);
            gQuiet = false;
            if (!threw.empty()) {  // counted even in a part run quietly: what the named surfaces needed is missing
                ++gChecks, ++gFailures;
                std::printf("FAIL %s%s: threw %s\n", idOf(p).c_str(), quiet ? " (run first, quietly)" : "", threw.c_str());
            }
            ran.insert(idOf(p));
        }
        sayPartNow("tearDown");
        if (!lockedAt.empty() || screenLocked()) {
            std::string parts;
            for (const std::string &id : lockedAt) parts += (parts.empty() ? "" : ", ") + id;
            std::printf("NOTE the screen was locked during the run (as %zu parts began%s%s): a failure that reads the screen's picture, "
                        "shows a popover or opens a save panel may be the lock's\n",
                        lockedAt.size(), parts.empty() ? "" : ": ", parts.c_str());
        }
        if (mode.endsAfterParts) {  // their scripts read the output: the last line says the run reached its end
            std::printf("REPORT DONE\n");
            return 0;
        }
        return tearDown();
    }
}
