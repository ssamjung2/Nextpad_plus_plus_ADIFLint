// SPDX-License-Identifier: GPL-3.0-or-later

// The host harness's runner. It loads the built ADIFLint.dylib the way Nextpad++ does (dlopen and the five C exports) and drives it
// against a simulated host and Scintilla document (Harness.h), so the editor glue and every window are tested without the real
// editor; the host answers only the messages the plugin sends, and any other is a failure, so a new dependency on it is noticed.
//
//   host_harness ADIFLint.dylib LOOKUP_FIXTURE_DIR [surface ...]   the mode's parts in order, or only the named surfaces'
//   host_harness --list                                            the surfaces of each mode, with their parts
//
// Modes:    the full run; ADIFLINT_TEST_CONTAINMENT, the panels in their hosts; ADIFLINT_TEST_UNOPENED_MAP, the Map never opened;
//           ADIFLINT_TEST_LANG_REPORT, the language report (tools/lang-report.sh); ADIFLINT_TEST_MAP_BENCHMARK, the Map's benchmark
//           (tools/map-benchmark.sh); ADIFLINT_TEST_LAYOUT_VERSIONS, layouts saved by a newer build; ADIFLINT_TEST_WINDOW_FRAMES, windows
//           where they were left, which runs the harness again as the next start; ADIFLINT_TEST_CONTACT_ON_MAP, New QSO's contact on
//           the maps. A mode is its ini, seeded before the plugin loads, and its parts in order.
// Alone:    named surfaces run their parts in the mode's order. A part that needs what earlier parts of another surface left (its
//           `after`: a part, or all of a surface's parts before it) has them run first, in their places, quietly: their checks
//           neither counted nor printed. In the whole run they have run already, so nothing is added.
// See:      CONTRIBUTING.md, "Test"; ADIFLINT_TEST_VERBOSE in Harness.h.
#import "Harness.h"
#import "Parts.h"

namespace {

struct Part {
    const char *surface, *name;
    void (*run)();
    std::vector<std::string> after;  // earlier parts whose state this one needs: "Surface.part", or "Surface" for all of its parts before
};

struct Mode {
    const char *name, *variable;  // the variable that chooses it (none: the full run)
    void (*seedIni)();
    std::vector<Part> parts;
    bool endsAfterParts;  // the language report and the benchmark: the run ends after its parts, exit 0, with no tear-down
};

// The modes, in the order their variables are looked at.
const std::vector<Mode> &modes() {
    static const std::vector<Mode> all = {
        {"containment", "ADIFLINT_TEST_CONTAINMENT", panelhosts::seedIni, {
        {"PanelHosts", "panelHosts", panelhosts::panelHosts, {}},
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
        {"InteractiveMap", "stylesFirst", interactivemap::stylesFirst, {"InteractiveMap.opening"}},
        {"InteractiveMap", "caches", interactivemap::caches, {"InteractiveMap.pota", "InteractiveMap.stylesFirst"}},
        {"InteractiveMap", "gestures", interactivemap::gestures, {"InteractiveMap.caches"}},
        {"InteractiveMap", "pictureLayers", interactivemap::pictureLayers, {"InteractiveMap.gestures"}},
        {"OperatingAids", "aids", operatingaids::aids, {"InteractiveMap", "MapDisplay", "OperatingConsole", "Clocks"}},
        {"OperatingAidsPanel", "suggestions", operatingaidspanel::suggestions, {"InteractiveMap.stylesFirst"}},
        {"OperatingAidsPanel", "blocks", operatingaidspanel::blocks, {}},
        {"OperatingAidsPanel", "steps", operatingaidspanel::steps, {}},
        {"OperatingAidsPanel", "reference", operatingaidspanel::reference, {}},
        {"OperatingAidsPanel", "activationAndContest", operatingaidspanel::activationAndContest, {}},
        {"OperatingAidsPanel", "inConsole", operatingaidspanel::inConsole, {}},
        {"InteractiveMap", "arrangePanels", interactivemap::arrangePanels, {"OperatingAids.aids"}},
        {"InteractiveMap", "toolbarPanels", interactivemap::toolbarPanels, {}},
        {"InteractiveMap", "docs", interactivemap::docs, {}},
        {"InteractiveMap", "closing", interactivemap::closing, {}},
        {"OfflineMode", "offline", offlinemode::offline, {}},
        {"PanelTable", "panels", paneltable::panels, {}},
        {"PanelTable", "commands", paneltable::commands, {}},
        {"MapDisplay", "neverWritten", mapdisplay::neverWritten, {}},
        {"LogTable", "rows", logtable::rows, {}},
        {"LogTools", "stale", logtools::stale, {}},
        {"CheckLog", "stale", checklog::stale, {}},
        {"Exports", "stale", exports::stale, {}},
        {"EnrichLog", "stale", enrichlog::stale, {}},
        {"Imports", "stale", imports::stale, {"Settings.accounts"}},
        {"Uploads", "marks", uploads::marks, {"Settings.accounts"}},
        {"LogTools", "windows", logtools::windows, {"LogTools.tools", "Uploads.uploads", "Imports.confirmations", "Exports.cabrillo"}},
        {"WindowFrames", "identifiers", windowframes::identifiers, {"LogTools.tools", "Uploads.uploads", "Imports.confirmations", "Exports.cabrillo"}},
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

void usage() {
    std::fprintf(stderr, "usage: host_harness ADIFLint.dylib LOOKUP_FIXTURE_DIR [surface ...]\n"
                         "       host_harness --list\n");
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

}  // namespace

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
        std::set<std::string> named;
        for (int i = 3; i < argc; ++i) {
            bool known = std::any_of(mode.parts.begin(), mode.parts.end(), [&](const Part &p) { return p.surface == std::string(argv[i]); });
            if (!known) {
                std::fprintf(stderr, "host_harness: no surface %s in the %s run (host_harness --list lists them)\n", argv[i], mode.name);
                usage();
                return 2;
            }
            named.insert(argv[i]);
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
                    std::fprintf(stderr, "host_harness: %s needs %s, which the %s run doesn't have before it\n", idOf(p).c_str(), a.c_str(), mode.name);
                    std::exit(2);
                }
            }
        };
        for (const Part &p : mode.parts)
            if (named.empty() || named.count(p.surface)) need(p);

        if (!setUp(mode.seedIni)) return 1;
        for (const Part &p : mode.parts) {
            if (!needed.count(idOf(p))) continue;
            gQuiet = !named.empty() && !named.count(p.surface);
            p.run();
            gQuiet = false;
            ran.insert(idOf(p));
        }
        if (mode.endsAfterParts) return 0;
        return tearDown();
    }
}
