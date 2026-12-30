# Contributing to ADIF Lint

Bug reports, log files that ADIF Lint gets wrong, and pull requests are welcome on
[GitHub](https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/issues). For a validation
problem, attach the smallest `.adi` excerpt that shows it (remove anything private) and
say what you expected, ideally with the section of the
[ADIF 3.1.8 specification](https://adif.org/318/ADIF_318.htm) that says so. For a
security problem, see [SECURITY.md](SECURITY.md) instead.

By contributing, you agree that your contribution is licensed under the
[GNU GPL v3 or later](LICENSE) (`GPL-3.0-or-later`), like the rest of the project.

## Build

Requirements: macOS 11 or later, the Xcode command-line tools, CMake 3.20 or later and
Python 3 (for the checks `lang_check`, `layer_check` and `comment_check`, and to regenerate the
ADIF tables). Nextpad++ 1.1.2 or later to try the plugin.

```bash
cmake -B build -DCMAKE_BUILD_TYPE=Release
```

```bash
cmake --build build -j
```

The build is universal (arm64 and x86_64), as Nextpad++ plugins must be. It produces
`build/ADIFLint.dylib` (the plugin), `build/adiflint` (the command-line checker) and the
test programs.

To try your build in Nextpad++:

```bash
cmake --install build
```

This copies the dylib, signed ad hoc, to `~/Library/Application Support/Nextpad++/plugins/ADIFLint/`
by writing a new file and renaming it over the old one, so it is safe while Nextpad++ is
running, and puts beside it what the plugin reads there: the country file and the data notices,
the Map's detail and terrain, the language tables and the toolbar icons. Nextpad++ loads plugins
only at launch: restart it to load the new build.

## Test

```bash
cd build && ctest --output-on-failure
```

The suite is 19 tests: the first twelve below need no screen; `lang_layout` and the harness's six runs open windows,
so keep the screen unlocked while they run.

| Test | What it checks |
|---|---|
| `adif_tests` | One case per validation rule, with the expected result taken from the specification; the document model, reformatting and edits; the log tools, uploads, imports, grids, country data, WWFF and SOTA, CSV and Cabrillo, spots (DX cluster lines captured from DXSpider's format, PSKReporter's sample reply), the map's worked areas, regions and projections, the Operating view's layouts (each read by its version, a newer build's kept as it is), the sun, NOAA SWPC's space-weather files, the NCDXF beacon schedule and the DXCC flags; the settings registry (each declaration's default and range pinned, and `docs/SETTINGS_KEYS.md` what it prints) and the integration catalog. The official ADIF 3.1.8 test file (6,202 records) must give no errors or warnings, lengths broken at random in it must be repaired to the original bytes, and reformatting it must keep every field byte for byte. |
| `conformance` | Every rule in `src/core/adif_rules.cpp`, broken and kept, as ADI and as ADX, by the cases in `tests/conformance/rules.cases`; every finding has a catalogued code; and `docs/RULES.md` is what the catalogue and the cases make. |
| `tqsl_tests` | TQSL's certificates read from `certs/user` (callsign, DXCC, QSO dates, validity, serial), and passphrases checked against keys in each form tqsllib writes, made in memory by the Security framework: right and wrong passphrases, keys without one, keys from another computer, mutated key files. |
| `adx_tests` | ADX: every built-in schema compiles, the official ADX test file gives no errors or warnings from the schemas or the rules, one case per XML, §IV.B.1, schema and user-field rule, the version chosen for each ADIF_VER, CNTY_ALT's restated pattern against the published one, and over 9,000 values from the spec tables judged by the 3.1.8 schemas and by the ADI rules, which must agree or differ for a reason `docs/ADIF_CONFORMANCE.md` lists. |
| `fuzz_smoke` | Mutated logs, ADX files, network replies, CSV and country files, the datagrams and TCP messages Sync Activity reads, a DX cluster's byte stream, PSKReporter's replies, park outline sources, PMTiles and vector tiles and NOAA SWPC's files, must give in-bounds results and safe edits without crashing; 2 MB hostile inputs must stay fast. |
| `adiflint_official`, `adiflint_official_adx`, `adiflint_tools` | The command-line checker on the official ADI and ADX test files, and the log tools. |
| `lang_check` | Each language table in `data/lang/` parses, has no key the sources no longer have, has the same keys as the others, keeps every placeholder (`{name}` and printf ones, the latter in order unless numbered `%2$@`) and gives each count its plural forms; no source uses a string retired to `data/lang-retired.json`; and every text keeps the ellipsis rule (see "An ellipsis is …" below). |
| `layer_check` | Every plugin file imports only the layers below its own (`tools/check_layers.py`): no import goes up a layer or across content folders, except those listed in `tools/layer_exceptions.txt`, and no listed exception is stale. And a document's text is written only by `editor::applyEdits` (`Editor/Lint.mm`), after its version check: no Scintilla or Nextpad++ message that writes text anywhere else. A writer calls `adifhost::apply` or `applyEdits` with the `adifhost::Version` it worked its edits out from, and says a refusal ("Not written: …"). And every key `ADIFLint.ini` keeps is declared once, in `src/core/adif_settings.h`, and read and written through its declaration: no key's text anywhere else in `src/plugin` or `src/core`, no key declared twice, no declaration nothing reads. And no hand list of settings (a list of declarations outside the registry: a Reset, a set-up or a Quick View that keeps them says so in their declarations), no notification posted in `src/plugin` that `tools/check_layers.py`'s `NOTIFICATIONS` list doesn't name (a setting's change is the registry's `ADIFSettingChangedNotification` alone), and no retired notification's name. And no retired name (docs/design/WINDOWING_ARCHITECTURE.md, 10.1): no retired type, function or file name in code, and no retired view identifier in a string, each failure naming what replaced it; no view identifier with a capital unless the capital is data (an ADIF field, a continent code, a profile's or an account's name); stored data spelt like a retired name is listed in the check with its reason. And no name private to one file used outside it (the window host's classes, `Windowing/WindowHost.mm`). And every HTTP request goes through `Foundation/Network.mm`'s sessions (`ADIFSession`, which send the one User-Agent): no session or connection made anywhere else in `src/`, and no User-Agent header or the project's address in a string outside `Network.mm`. |
| `comment_check` | The comments standard where a tool can see it (`tools/check_comments.py`): every source file in `src/`, `tests/` and `tools/`, and `CMakeLists.txt`, starts with the copyright and SPDX lines, then a block saying what it is (ten lines at most outside `tools/`, whose blocks are also the tools' usage); no section is marked with a banner of box-drawing rules; no comment names a step of the work that built the code (an h-, J- or K-step, a base, the spike or the Review). |
| `lang_scripts` | `lang_layout`'s scripts (`tools/lang-layout-check.sh`, through `tools/lang-report.sh`) against stand-in harnesses: a harness that can't load the plugin, stops part-way or crashes must fail the check, never pass it with nothing reported. |
| `lang_layout` | Every window in every language (its toolbar too, and the Operating view's again at its least size): no text cut short (a window title AppKit shortens in a toolbar's bar is listed as SHORTENED, not a failure: HIG keeps titles under 15 characters), no controls overlapping, and every place that names a panel says its panel table title (label `slow`, about a minute; `ctest -LE slow` skips it). |
| `host_harness` | Loads the built dylib through its plugin exports and drives every window against a simulated Nextpad++ and Scintilla: the menu, validation, colouring, autocomplete, the Record panel, QSO, Enrich, Import, Settings, the log tools, the Interactive Map (its layers, filters, list, selected panel, terrain, flags, space weather from fixtures in NOAA SWPC's layout, beacons; spots with a stand-in DX cluster node on a loopback port), uploads (a stand-in TQSL), Sync Activity (real UDP and TCP messages to loopback ports from `ADIFLINT_TEST_PORTS`, and a watched file), layout (no two controls may overlap) and the panel table (after every command that shows, hides, moves or arranges a panel, every place that shows each panel agrees). Network replies come from `tests/fixtures/lookup`; credentials are kept in memory, never in the Keychain. |
| `host_harness_window_frames` | The same harness run twice, the second as the next start on the first's settings: every window moved, closed and opened again where it was left, a panel's own window by its layout, the Record panel's own window, full screen, a window whose display is gone, the Resets, and each task window's identifier. |
| `host_harness_contact_on_map` | The same harness with a run and an ini of its own: the contact in New QSO on the maps. Where its details place it, step by step, the same on the Static Map and the Interactive Map; the marker drawn alone as a key is typed, in every palette, read by the pointer, a click and VoiceOver, and gone when the QSO is logged; the Map moved to it once it settles out of view, and not during a drag or for a style. It reads the window server's picture, so its `ctest` entry keeps the display awake (`caffeinate -u -d -i`). |
| `host_harness_containment`, `host_harness_unopened_map`, `host_harness_layout_versions` | The same harness in three short modes: the panels in their hosts (every panel on its own and in ADIF Lint's window, moved and closed every way, and the console holding each through its host), with the Interactive Map never opened (what other panels ask of the Map's spots before it exists), and with layouts a newer build saved (nothing of them restored, each kept in the ini as it is through a run that saves layouts every way, yours restored and saved beside them) |

The harness is `tests/harness/`: a file for each surface (`LogTable.mm`, `InteractiveMap/Spots.mm`, …) over a shared
fixture (`Harness.h`, `Fixture/`), run in order by `main.mm`. A failure names its file and line
(`FAIL LogTable.mm:<line>: …`). A new check goes in its surface's file, and a helper two surfaces use goes in the
fixture. The Interactive Map's controls are found with the fixture's `mapControl(id)` wherever they are (its content,
a console frame's row, or its own window's toolbar, in sight or in the overflow); More's items with `moreItem(id)`,
chosen with `chooseMore(id)`. State AppKit keeps (the Map's toolbar arrangement) goes in the harness's own defaults,
removed by the check that made it. While working on one surface, run it alone; the parts of other surfaces it needs run first, unprinted:

```bash
build/host_harness build/ADIFLint.dylib tests/fixtures/lookup LogTable
```

`build/host_harness --list` names each mode's surfaces, and `ADIFLINT_TEST_VERBOSE=1` prints the checks that pass as
well. Where no surface can be named on the command line (`ctest`'s entry, say), `ADIFLINT_TEST_SURFACES="LogTable Uploads"`
names them. Before a release, `tools/surfaces-alone.sh build` runs every surface of the whole run alone, one after another
(see Releasing): a surface that passes only after others depends on what they left, and fails alone.

Every way to show, hide, move or arrange a panel is driven in `PanelTable.mm`'s `commands()`, and after each one
`agreeAfter()` checks that every panel says the same in every place that shows it: its Panels menu item, its window or
console frame, its view controller and view, the console's toolbar buttons, the Interactive Map's buttons, Layout Options, and the frame's
header and menus, and `noteTitles()` that every place that names a panel says its entry's title (in each table's
language too, through `lang_layout`). A new route goes there too. A disagreement that can't be fixed in the same change goes in `kKnown` at
the top of that file, naming the command, the panel and the places exactly; the check fails once it no longer
happens, so the fix removes its line.

A panel's window is titled by its panel host from its entry, and again when the language changes; a module titles its
own window only where its entry says `ownTitle` (the Map's). A panel that takes no typing may be an `NSPanel`
(`HostKind::Panel` or `FloatingPanel`), which the window host makes key only when needed; one people type in is a normal
window (`HostKind::Window`). A task window is a normal window too (`ADIFTaskWindow`), never a tab. Every host is shown beside a
full-screen window (`FullScreenAuxiliary`, from `makeHost`); one that goes full screen itself (the Map's own window) asks for
`FullScreenPrimary`, which takes that one's place.

No maker places its window: `makeHost` gives each one a keeper (`Windowing/WindowFrames.h`) that opens it where it was
left, fitted to the screens there are, or centred the first time. A panel's own window is kept in the layout in force
(`Arrangement::frames`), a task window's and Settings' once for every layout (the `windowFrames` setting).

A panel with settings of its own names their Settings page in its entry's `settings` (a page's key, never a new deep-link
key); its frames then offer "{panel} Settings…". A menu of the plugin's own enables its items by `validateMenuItem:` on
their targets; `autoenablesItems = NO` only for a menu made afresh with each item's state, said so beside it.

Also run, before a pull request that touches the plugin or the core:

- **Intel**, under Rosetta:

  ```bash
  arch -x86_64 build/host_harness build/ADIFLint.dylib tests/fixtures/lookup
  ```

- **AddressSanitizer and UBSan** on the core:

  ```bash
  cmake -B build-asan -DADIF_SANITIZE=ON -DCMAKE_BUILD_TYPE=Debug
  ```

  ```bash
  cmake --build build-asan -j && (cd build-asan && ctest --output-on-failure)
  ```

- **Debug**, with the main-thread checks on (see Threading), for a change that touches a queue, a notification or
  a service:

  ```bash
  cmake -B build-debug -DCMAKE_BUILD_TYPE=Debug
  ```

  ```bash
  cmake --build build-debug -j && (cd build-debug && ctest --output-on-failure)
  ```

  A broken rule stops the harness with `ADIF Lint: <what> off the main thread (on the queue "<label>")` and the
  file and line.

- **Layout**, for a change to a window: run the harness with `ADIFLINT_SNAPSHOT_DIR` set
  to a folder, and look at the PNG it saves of each window, and at `looks/`: each panel, task window,
  Settings page and sheet in light, dark and Night Mode (and with Increase Contrast when it is on), with
  `facts.txt` saying which.
- **The documentation's pictures**: `tools/docs-pictures.sh build docs/guide/images` (after a build) takes them all, or the
  ones you name, in the dark appearance, on made-up data (`tools/docs_sample.py`), never a real log. Each is a scene in
  `tests/harness/Docs.mm`: add one there for a new picture. The street-level scenes need `ADIFLINT_DOCS_DATA`, a folder of
  downloaded maps and parks (the script's header says which).
- **The documentation**: `docs/guide/` has a page for each job, in few words; `docs/reference/` has every option. A change to a
  window changes both. `docs/USER_GUIDE.md` lists the pages; keep its **Interactive Map** heading, which the Map's Help opens.
- **The Interactive Map's speed**, for a change to its drawing: `ADIFLINT_BUILD_DIR=build tools/map-benchmark.sh OUT`
  times its frames (the event, the drawing and the commit, a layer at a time) on generated logs of 10,000, 30,000 and
  100,000 QSOs, and writes `OUT.md` and `OUT.tsv`. It measures and checks nothing, so it isn't a CTest test, and it takes
  15 to 30 minutes a log: `ADIFLINT_BENCH_LOGS`, `ADIFLINT_BENCH_SETS`, `ADIFLINT_BENCH_ONLY` and `ADIFLINT_BENCH_STEPS`
  choose what it runs, `ADIFLINT_BENCH_GAP` times each frame alone, as a settled frame is, and
  `tools/map-benchmark.sh --summary OUT RUN.tsv…` takes several runs' medians. Run it with nothing else busy and the
  display on (the script wakes it, `caffeinate -u`; a sleeping display made frames up to 37 times as long). Its intervals
  are `os_signpost`s (subsystem `org.nextpad.adiflint`, category `map`), which Instruments' os_signpost instrument
  shows; a new drawing method gets one (`MAP_INTERVAL("name")`). What the drawing keeps between frames is in
  `Panels/Map/MapCaches.h`, each cache with its key and what makes it stale; a new cache gets a staleness check in the
  harness's `InteractiveMap.caches` part, and its pictures are compared with base's (`ADIFLINT_BENCH_PICTURES`).
  Its gestures end as a person's do (a drag's mouse-up, a pan's momentum's end, a pinch's phase, the keys' key-up,
  a wheel's quiet time), and the end is timed: its frame, and when the list's refill lands (`end`, `endLatency`,
  `refillAt`, `refillsDuring`). The set `ends` does each gesture on every projection at 1x, 4x and 30x, by day and
  by Night, and with `ADIFLINT_BENCH_PICTURES` keeps each end's picture and says whether it is the one drawn with
  nothing kept. The picture is drawn as layers (`Panels/Map/MapLayerTable.h`, beside the sidebar's layers, `mapLayers()`): a
  picture layer is an entry there
  and an AppKit view drawn by `drawRect:` (the ground alone draws itself), drawn again only when a change it shows
  marks it. Each entry says how the layer follows a gesture (`Follows`). During a gesture (`Panels/Map/MapGesture.mm`)
  a flat map draws the surface's layers (ground, map, sky) for the view at each step (`gestureDraw`); the globe
  shows them turned on the GPU instead (`Panels/Map/MapTurn.mm`, `turnStep`) wherever its pictures cover the view
  at the sharpness kept (`turnCovers`), and draws the step where they don't. The marks (lines, spot lines, markers,
  live, the selection, the contact in New QSO) move only by their mover's transform, never their own frames; they are hidden past twice
  their scale and on the globe, and drawn at a zoom's pause and at the end. Any other change is held to the end.
  The set `frames` times one frame at a time (a key pressed once, the frame a gesture's end draws; hover; the
  spots' tick; a setting); each layer's drawing is an interval `layer.NAME`; each scenario reports the process's
  footprint (`footprintMB`); an end's picture also says whether the screen held every layer whole ("held whole").
  The sets `pinch` and `globe` time large pinches and the globe's gestures, `zooms` a drag and a pinch at each of a
  list of zooms, `sharp` compares the globe's turned frame with its end's sharp one at each zoom, by day and by Night, default and
  heavy layers, writing the shares of pixels past 8, 32 and 64 levels (`apart8pct`, `apart32pct`, `apart64pct`,
  `apartMean`, `lastTurned`) and a map of where for the worst of each (`OUT-sharp-KIND.png`), and
  `texture` times the making of the globe's pictures; a scenario waits for those pictures first. The set `reach`
  counts how far the globe's turn goes before a step is drawn (held arrow keys at the key repeat's interval, or
  `ADIFLINT_BENCH_KEY_GAP` seconds, and a drag half way round), `making` times the globe's pictures made after it
  is chosen and the main thread's longest hold meanwhile (`holdLongest`). The set `night` times a flat map's steps
  by Night, held keys too, and `pinch` the heavy layers by Night on 10k as well. `ADIFLINT_BENCH_FOOTPRINT=1` adds the
  memory by store (the footprint tool's categories and the Map's own stores), `ADIFLINT_BENCH_CONTACT=1` does every
  scenario with New QSO open and a contact in it (marked on the map by a build that marks it), the set `typing` types
  calls into New QSO a key a step with the Map open beside it (what a key costs), and `ADIFLINT_BENCH_SHOWN=1` with
  `ADIFLINT_BENCH_PICTURES` keeps each settled picture as the window server shows it as well. The set `terrain`
  takes the terrain's settled pictures, alone and with the heavy layers, on every projection at 1x and 4x, by day
  and by Night; the memory by store names the terrain's images (`relief.grey`; `relief.kept`, the kept images'
  bytes still mapped). The gestures'
  checks are the harness's `InteractiveMap.gestures`, the layers' `InteractiveMap.pictureLayers` (its "no layer
  left stale" check counts a sample more than 2 levels apart), which reads the window server's picture of the
  Map's window and, like the benchmark, needs the display awake (it keeps it so). The terrain's checks are
  `InteractiveMap.terrain`: on the screen the world (shrunk) drawn from the indexed images and the Himalaya
  (enlarged) from the kept ones, the screen's picture the indexed images', a picture through a parent from the
  indexed images, and the kept images made once and let go when the terrain is turned off.

## Project layout

| Path | Contents |
|---|---|
| `src/core/` | Everything about ADIF, in plain C++17 with no editor or AppKit code: the validator and length fixer (`adif_lint`), document model and edits (`adif_edit`), the settings registry and `ADIFLint.ini`'s format (`adif_settings`), log tools (`adif_tools`), enrichment rules (`adif_enrich`), uploads (`adif_upload`), imports from LoTW, QRZ.com Logbook and eQSL (`adif_import`), WWFF, SOTA and Spothole (`adif_programs`), country data (`adif_country`), grid squares and ADIF Locations (`adif_geo`), where a contact being logged is, the one answer every map of it shows (`adif_place`), the least move of the Map's view that brings a place into it (`adif_viewport`), CSV and Cabrillo (`adif_formats`), station profiles and activations (`adif_profiles`), QSOs captured from other programs and writing them into a log (`adif_capture`), comparing two logs (`adif_compare`), TQSL Station Locations, QSL Sync's summary and LoTW users (`adif_qsl`), contests and Field Day (`adif_contest`), QSL labels (`adif_labels`), the map's data and land outline, DXCC land and IOTA groups (`adif_world`, and `adif_world_data.cpp` generated by `tools/gen_world_outline.py`; the countries, map subunits, US states and counties and CQ and ITU zones in `adif_overlays_data.cpp`, by `tools/gen_map_overlays.py`), the map's 1:10m detail and cities, read from `data/map-detail.bin` (`adif_detail`; the file by `tools/gen_map_detail.py`), POTA's park list (`adif_parks`), a small bounded JSON reader (`adif_json`), POTA park outlines from Overpass, GeoJSON and PAD-US with name-and-place matching and their cache file (`adif_outlines`), spots in one form for the Spots panel and the Map, with the DX cluster's telnet lines and `DX de` spots and PSKReporter's reports (`adif_spots`), the map's colours and their colour-blind check (`adif_palette`), the map's projections, the globe's horizon clipping and great circles (`adif_projection`), where a QSO counts on the area layers (`adif_worked`), US regions for the filters (`adif_regions`), what the log has worked and what a spot means for it, and the watch list (`adif_needs`), the sun's place, day and night and the grey line (`adif_sun`), Map Detail's PMTiles files and vector tiles (`adif_pmtiles`, `adif_mvt`), NOAA SWPC's space-weather files and the aurora grid (`adif_solar`), the NCDXF beacons' schedule (`adif_beacons`), the DXCC entities' flags (`adif_flags`), the views' arrangements and the Operating view's layouts (`adif_layout`), Operating Aids' activities and suggestions (`adif_aids`), the Map's opportunities (`adif_chase`) and the hunt: its ticks, what it keeps, its Needed marks and order (`adif_hunt`), the QSO panel's form as it shows: groups, lines, names and what its lines say (`adif_qsoform`), the facts New QSO's lookup gives (`adif_facts`), Log Summary's numbers (`adif_stats`), Sync's engine (`adif_sync`), the local database (`adif_db`, SQLite), the newer online services' requests and replies (`adif_services`), the programs Settings → Applications hears (`adif_applications`) and what MacLoggerDX, N1MM Logger+ and rigctld say (`adif_apps`), a newer ADIF version read at run time (`adif_spec_update`), and the translator hook (`adif_i18n`) |
| `src/core/adif_rules.h` | The rule catalogue: every diagnostic code with its section, formats, severity and requirement, and what the specification says that is not checked |
| `src/core/adif_aids.h`, `adif_scripts.h` | Operating Aids: the suggestions and good-practice cues, each with its source, which blocks show at a height (`plan`), and which suggestions come next (`Suggester`) (`adif_aids`); the scripts, their variables, the scripts file and the scripts as steps (`Steps`) (`adif_scripts`). The built-in scripts name their sources in `adif_scripts.cpp`. Tested in `adif_tests` (`testScripts`, `testOperatingAids`, `testAidsBlocks`, `testScriptSteps`, `testSuggesterTurns`) |
| `src/core/adif_reference.h` | Operating Aids' Reference: the Q-codes in use on the air and the IARU's band plans, 160 to 10 metres, with a station's ITU Region. Each table names its source, its date and the day it was read; rows come from the source alone. Tested in `adif_tests` (`testReference`) |
| `src/core/adif_tqsl.h` | TQSL's certificates, and whether a passphrase unlocks one's private key (CommonCrypto; a library of its own, `adif_tqsl`) |
| `src/core/adif_adx.h` | ADX: libxml2 and the published schemas, then `lint()` on each record restated as ADI; a library of its own (`adif_adx`), so that `adif_core` needs no platform library. `adif_adx_schemas.cpp` is generated by `tools/gen_adx_schemas.py`, do not edit it by hand |
| `src/core/adif_spec.h`, `adif_spec_tables.cpp` | The ADIF tables and their lookups, for every ADIF 3 version (3.0.2 to 3.1.8); `adif_spec_tables.cpp` is generated by `tools/gen_spec_tables.py` from `spec/adif-3.1.8/` and `spec/adif-history.json`, do not edit it by hand |
| `src/plugin/` | The Nextpad++ plugin, in layers (see [docs/design/WINDOWING_ARCHITECTURE.md](docs/design/WINDOWING_ARCHITECTURE.md), section 10). Each folder imports only its own and the layers above it in this table (`Foundation/`, `Services/`, `UI/`, `Windowing/`); the content folders (`Panels/`, `Settings/`, `Tools/`, `Editor/`) don't import each other. The `layer_check` test enforces it, with no exceptions left in `tools/layer_exceptions.txt`. Imports name the folder: `#import "UI/Theme.h"` |
| `src/plugin/Foundation/` | `PluginHost.h`, what the plugin offers its files (the active document, settings, edits as one undo step, shared helpers); strings; `Files`, reading and writing files whole; `L10n`, the language tables; `Network`: Offline Mode, opening web pages (`ADIFOpenURL`; from a window with a status line, its `refused` block says why there in place of the alert), and the plain downloads (Map Detail, park outlines, space weather), and `ADIFSession`, the sessions every request goes through; `Observe` and `Timers`, the one way to observe a notification and to repeat work; `Chores`, work on a schedule of an hour or more; `SettingChanged`, the settings registry's one notification; `Clipboard`, the one place the clipboard is reached; `Signposts`, Settings' `os_signpost` intervals; `MainThread`, the main-thread rule checked in Debug builds |
| `src/plugin/Services/` | What has no window. `Lookup` and `Country`: network clients (the built-in integrations' providers) and the country file. `Spots`: the spot feeds (Spothole, the DX cluster connection on Network.framework, PSKReporter, ClubsOTA), each started only while the Map's Spots layer or the Spots panel shows, and posting a spot on the cluster. `Hunt`: the one hunt the Spots panel and the Map share (its ticks, Needed, band and mode, the calls each shows), and its notifications. `Solar`: space weather from NOAA SWPC, fetched only while the Map shows it and the user turned it on. `ParkOutlines`: the downloads per POTA location (Overpass, pota-map.info, PAD-US) and the cache the Map reads. `LotwUsers`, `PotaParks`, `IotaGroups`: the LoTW user list, POTA's park list and IOTA's group list (the last two downloaded on request, never shipped). `Station`: station profiles' file and the running activation. `LogSpot`: spot when logging. `Capture`: the sockets, watched files and queue that write other programs' QSOs to the logs. `CurrentQso`: the QSO being logged, as New QSO hands it to the Interactive Map, the Static Map and QSO Details: its fields and what the lookup filled, where it is (`place()`), and when it has settled (`settle()`, its lookup answered or a field left; never at a key). `Tqsl`: TQSL's folder, application and Station Locations. `TqslCertificates`: TQSL's callsign certificates on this Mac, and what each one's key needs. `MapDetail`: Map Detail's regions (checks, downloads, removal). `LogsFolder`: the logs folder chosen in Worked Before, indexed. `Opportunities`: the Map's spots as other panels ask about them. `RunningContest`: the contest running now. `AidScripts`: Operating Aids' scripts file. `MapDisplay`: how the Map looks, shared by the Map and Settings' Map Display page. Also `Radio`, `Sync`, `LocalDB`, `SpecUpdate`, `Applications` and `Shortcuts` |
| `src/plugin/Services/Integrations.mm`, `src/core/adif_integrations.*` | Online-service integrations: the provider registry, the accounts file (`ADIFLint-integrations.json`) and Keychain storage; the catalog's and the accounts file's reading, checking and moving from `ADIFLint.ini`, and which account a lookup or logbook uses (see [docs/INTEGRATIONS.md](docs/INTEGRATIONS.md)) |
| `data/integrations/` | The integration catalog (`catalog.json`, compiled in) and the JSON Schemas of the catalog and the accounts file |
| `src/plugin/UI/` | The UI kit every window is built from: `Theme` (spacing, HIG's text styles, colour tokens and `srgb`, the one hex helper) and `Night` (Night Mode: every window red on black); `Controls`, the control factories; `Cards`, the cards and groups with their reordering; `WrapRow`, a row of controls that wraps; `BaseMap`, the world under the small maps (the Static Map's, the Logbook's); `Pills` (and `stateSymbol`, a state's symbol); `AidsView`, Operating Aids' blocks, steps and rows; `Presenting`, popovers, sheets, the open and save panels and a table's CSV export; `RecordsTable`, the table of records, and `ToolPane`, the standard layout around it; `Charts` and `BadgeArt` |
| `src/plugin/Windowing/` | `Panels`: the operating panels by the panel table (which the shell fills, `PanelTable.mm`), showing and hiding them, and the Panels menu. `WindowHost`: the one way to make a panel's or a task window's window. `WindowFrames`: each window back where it was left. `Console`: ADIF Lint's one window, in its views. `ConsoleFrame`: its frames, with their headers and menus. `ConsoleToolbar`: its toolbars, one for each view (the view switcher; the Operating view's layout menu and panel buttons). `PanelHost`: a panel's content hosted as a view controller, in its own window or a frame of the console, its window titled by its entry in the language chosen |
| `src/plugin/Panels/` | A folder for each operating panel. `Map/`: the Interactive Map's window, made by `cmdMap()` (`MapWindow.mm`) from its parts, a maker each in its own file: the header (`MapHeader`) and the toolbar's item table (`MapToolbar`: the Map's own window's `NSToolbar` and a console frame's row), the sidebar's cards (`MapSidebar`), the list (`MapList`), the selected panel (`SelectedPanel`), the floating controls (`MapFloatingControls`), the footer (`MapFooter`), the panes (`MapPanes`: two `NSSplitViewController`s, each pane kept in a holder by its frame, so that its content can't hold the pane's size); its commands (`MapCommands`: one table for the menu bar's submenu, its frame's ⋯ menu and its keys; a new toolbar item or key gets an entry there); what VoiceOver reads of it (`MapAccessibility`, whose elements the view keeps: a rotor's result holds its own weakly); what the cards and filters show in files of their own (Quick Views, filters, workflows, watch list, search); and its view (`MapView.h` says what the view's files share): the plane, pointer and legend (`MapView`); the picture as layers (`MapPicture`), its gestures (`MapGesture`) and the globe turned on the GPU (`MapTurn`); the layer table (`MapLayerTable.h`: each sidebar layer's entry, with its row, boxes, settings, legend row, hit test and words for VoiceOver, and the picture's layers; a new layer is its type and one entry); the layers, one method each, in drawing order (`MapLayers`); the contact in New QSO, its marker and the move to it (`ContactInHand`); the terrain (`MapRelief`); the aurora, the spots' heat map and the NCDXF beacons (`MapPropagation`); Map Detail's drawing (`MapOsm`; its downloads are `Services/MapDetail`). `Qso/` (New QSO with its field chooser, `QsoFieldsWindow`, and Operating Aids, which read its live values: `AidsPanel` keeps them up to date, `AidsBlocks` says what each block shows; `NewQso.h` and `AidsPanel.h` are what the shell calls), `LogTable/`, `Spots/` (the Spots panel), `StaticMap/`, `QsoDetails/`, `Clocks/`, and `SyncActivity/` |
| `src/plugin/Settings/` | The Settings window (`SettingsWindow.h`: what the shell calls), the page table (`PageTable`), the base page and its rows (`SettingsPage`), `Pages/` (a file for each page), `Cards/` (the account, source and profile cards), search (`Search`, from each page's `+searchEntries`), the Keychain and TQSL read off the main thread (`StatusSnapshot`), and the sections that can be panels (`SectionPanels`) |
| `src/plugin/Tools/` | The task windows. `TaskWindow` is the window the log tools are built from (around `UI/ToolPane`); each log tool has a file (`BulkEdit`, `Organize`, `RemoveDuplicates`, `CompareMerge` and the rest); `Uploads` (with the TQSL runner) and `Imports`; `CheckLog`; `Families`: the Import…, Export… and upload families and the popup that switches between their windows; `Contest` (the Contest window), `Labels` (Print QSL Labels), `Awards`, `Scripts` (Edit Scripts), `StartActivation`, `TqslPassphrase` (asking for a TQSL certificate's passphrase), and Enrich Log (`EnrichLog`, `EnrichLogWindow`) |
| `src/plugin/Editor/` | What works on the editor's text: indicators, colouring, validation and hover (`Lint`), the lint commands, autocomplete, and the Record panel; `Editor.h` is what the shell calls |
| `src/plugin/ADIFLint.mm`, `PanelTable.mm` | The shell: the plugin's exports, its menu and its commands; the `adifhost::` calls that reach content, each forwarding to its owner; and how one module reaches another (`routeContentEvents`: what a module posts, and the handlers a lower layer calls, turned into the calls they mean). `PanelTable.mm` is the panel table. Every other part keeps its own state |
| `src/cli/` | The `adiflint` command-line tool |
| `spec/adif-3.1.8/` | ADIF's JSON export and HTML specification the tables are generated from (see `SOURCE.md`) |
| `spec/adx/` | The ADX XML Schemas published with ADIF 3.0.3 to 3.1.8, unmodified, with their sources and hashes and the one change made when they are built in (`SOURCE.md`) |
| `spec/adif-history.json` | Which ADIF versions (3.0.2 on) have each field, value, data type and band edge, read from their specifications by `tools/adif_history.py` (see `adif-history.md`) |
| `data/` | AD1C's country file and the data notices (`cty-copyright.txt`, `zones-license.txt`; see `SOURCE.md`), the Map's 1:10m detail (`map-detail.bin`) and terrain (`relief.jpg`), `toolbar/`, the toolbar icons, and `lang/`, the language tables, all installed beside the plugin; and `lang-retired.json`, strings no source uses any more, kept with their translations (not installed) |
| `third_party/` | The Nextpad++ plugin header and Scintilla headers, unchanged (see `README.md` there) |
| `tests/` | The tests above, their fixtures and the official ADIF test file; `harness/`, the host harness (a file per surface, the fixture in `Fixture/`) |
| `tools/` | The checks (`check_layers.py`, `check_comments.py`); the ADIF tables' tools (`gen_spec_tables.py`, `gen_adx_schemas.py`, `adif_history.py`, `adif_spec_html.py`, `update_adif_spec.py`); the map data generators (`gen_world_outline.py`, `gen_map_overlays.py`, `gen_map_detail.py`, `gen_relief.py`); `make-release.sh`; `docs-pictures.sh` and `docs_sample.py`, the documentation's pictures; the translation tools (`extract_strings.py`, `merge_translations.py`, `lang-report.sh`, `lang-layout-check.sh`); `pmtiles_dev.cpp`, a developer's tool for PMTiles files; and `make-toolbar-icons.m`, which draws the toolbar icons (run it after changing them); `map-benchmark.sh`, the Interactive Map's frames timed, and `map_benchmark_summary.py`, its runs' medians; `surfaces-alone.sh`, each harness surface run alone (see Releasing) |

## Guidelines for changes

- **A new check is a rule**: give its diagnostic a new code, add the code to
  `src/core/adif_rules.cpp` with its section, and add to `tests/conformance/rules.cases` a case
  that breaks it and one that keeps it, in each format it applies to; then
  `build/conformance_tests tests/conformance/rules.cases --write-doc docs/RULES.md`.
- **ADIF logic goes in `src/core`** with a test in `tests/adif_tests.cpp`; the plugin
  files only connect it to the editor and windows.
- **Cite your sources.** Every validation rule comes from the ADIF specification, and
  every fact about another service (an API, a file-name rule, a program's rules) is
  written in a comment with its source and the date it was checked. Don't write a CAT
  command, endpoint or field from memory.
- **Edits are one undo step** and never touch data the user didn't ask to change.
- **Nothing is sent without the user asking.** Uploads send only after Upload is pressed, or
  through a Sync pipeline the user set up; lookups and downloads run only from an explicit
  command (Enrich, Import, Update, Download), an enabled lookup, an open Spots
  panel, a Map layer or switch the user turned on (spots, space weather, the aurora) while the
  Map is open, or the weekly look for a newer ADIF version (Settings → Linting, on unless
  switched off). Every request goes through `Network.h`'s sessions and so through Offline Mode,
  as the account its window names when it uses one, and every host is listed in the README.
- **Credentials only in the Keychain**, never in `ADIFLint.ini`, `ADIFLint-integrations.json`, logs, test fixtures or
  the repository. Never commit an API key (Club Log deletes keys it finds published).
- **A new online service is an integration**: an entry in `data/integrations/catalog.json` and a
  provider registered for it; Settings offers it from those, and its accounts are kept in
  `ADIFLint-integrations.json`. See [docs/INTEGRATIONS.md](docs/INTEGRATIONS.md).
- **Settings** go in `ADIFLint.ini` in the plugin config folder that Nextpad++ gives
  plugins (`plugins/Config/`), not in the plugin's own folder, which an update replaces.
  A new setting is one declaration in `src/core/adif_settings.h` (its key, type, default, range
  or values, kind, owner, and the Settings page or panel that edits it), read and written
  through it (`settings::name.get()`, `.set(v)`); [docs/SETTINGS_KEYS.md](docs/SETTINGS_KEYS.md)
  lists them all (`adif_tests` fails when it isn't what `adif_tests --settings-table` prints).
  A change is told by `ADIFSettingChangedNotification`: `settings::observe({&settings::name.spec},
  owner, block)` takes only its own; changes made together go in a `settings::Batch`, told once.
  The Resets that put a setting back, and a set-up of the Map's that keeps it, are flags in its
  declaration; Settings' search finds it from its page's `+searchEntries` table, which the page
  builds its labels from. A stored key, and its value's format, never change. A Settings page is
  made when first needed (`-page:`), so code outside it reaches it through the window's deep links
  (`settingswindow::showSetting`, `openAccount`, `openProfiles`), never a page made ahead; a value
  for a page not made yet goes through `forPage:set:by:`. Settings reads the Keychain and TQSL only
  through its status snapshot (`Settings/StatusSnapshot.h`, made off the main thread), and asks
  whether a secret is saved by its attributes, never by reading it. A page sits under the
  sidebar's heading its page-table entry names (`group`, `Settings/PageTable.mm`); a page renamed
  or merged keeps its old key there as an alias (`settingspage::aliases`, with its old title for
  search), and nothing compares page keys by hand. A new row is `settingRow` (its name without a
  colon, a note under it where the name isn't enough, its control trailing: a pop-up or field
  `steady` at 260 points, a switch mini). A switch is a row of its own, never a heading's control. A
  row that can't be used now is `setAvailable:NO reason:`: dimmed whole, its note saying why, in words
  the plugin already has where it can. A group's buttons are `trailingButtons`. No label ends in a
  colon (the harness checks every page). A question in Settings is a sheet on its window, a
  destructive button marked `hasDestructiveAction`, asked through the base page's
  `ask:details:action:from:then:` (its sheet on the window of the control that asks: Settings', or a panel's for a lent
  section; Cancel answers Escape in every language). A Remove of something the user made asks through it, its question
  naming the thing and its details what goes with it, and finds the thing again by identity when the answer comes. A card's switch is its first row, named as the card, never in its
  heading; a card opens by its `disclosureButton` at the heading's leading edge. A reason two or
  more dimmed rows of a group share is said once, under the group (`sectionGroup` does it). A reorderable card's moves (keys,
  menu, VoiceOver) are `ADIFCardColumn`'s, its order kept by `onDropped` whatever moved it. A
  downloaded dataset's row is `downloadRow`,
  its pill and action set through `showRow`, and a dataset in parts shows them under its row with
  Manage…. Settings has one width, 720 points: every page's rows fit it in every language (the harness's "One width"
  check walks every page), a row of buttons wrapping (`ADIFWrapRow`) rather than widening the
  window.
- **The look** comes from `UI/Theme.h`: text in a text style's token (`title1`, `body`, `small`...; a place that
  stands out asks for the style's emphasized weight), never a literal size; a colour by its meaning (`fine`,
  `warning`, `separator`...), a fixed one through `theme::srgb`. A state shown by colour also has its symbol
  (`ui::stateSymbol`, the same for every state that is like it) and says itself in words to VoiceOver, so Night
  Mode and colour blindness lose nothing. The Map's drawing still sets some sizes and colours of its own (its
  labels, badges and markers, scaled by its text size); Clocks' smallest label is 9 points by the owner's choice.
- **Task windows** are `ADIFTaskWindow`s (`Tools/TaskWindow.h`), normal windows from the window host. Each takes an
  identifier of its own (`checklog.window`), which its place is kept under, so it never changes once released. Labelled
  options go in the aligned form (`ADIFFormView`, `UI/ToolPane.h`): a tool pane makes it (`alignsOptions`), and a
  window that lays out its own view puts its labelled rows in one; the harness checks every task window it opens. A
  file to open or save is chosen through `ui::chooseSave`, `ui::chooseOpen` or `ui::runPanel` with the window the
  control is in: a sheet there, app-modal only when no window is showing or another sheet on it waits for the
  answer. Information goes in the window's status line, not an alert (HIG Alerts).
- **An ellipsis is "…"** (U+2026) in a window's text, on a button or menu item that asks for more before it acts (HIG
  Menus, Buttons). The titles of the commands registered with Nextpad++ keep three periods, since a shortcut is stored
  under the title. `lang_check` fails on either in the wrong place, in the sources and in the tables; `ELLIPSIS_KEPT` in
  `tools/extract_strings.py` names the few texts that keep three periods for another reason.
- **Host limits:** Nextpad++ ignores plugin default shortcuts, `NPPM_SETSTATUSBAR` does
  nothing on macOS, plugins can't supply a lexer, and `NPPN_FILEOPENED` never fires. The
  comments at the top of `src/plugin/ADIFLint.mm` list what the plugin relies on.
- **Objective-C++:** don't put braced initialisers (`{...}`) inside an Objective-C message
  send; build a named variable or `std::vector<T>{...}` first.
- Match the surrounding code's style and naming; comment as the section after next says.

## Threading

- **The main thread owns** AppKit (every window, view and control), the messages to Nextpad++ and Scintilla
  (`adifhost::app`, `adifhost::sci`), the settings registry (every read and write, a `settings::Batch`, and the
  `ADIFSettingChangedNotification` it posts), every notification the plugin posts and its observers, the panel table
  and ADIF Lint's window, timers (`ui::every`, `ui::after`) and chores (`chores::schedule`: the scheduler calls its
  block on a queue of the system's, which only hands the work to the main thread), and each service's own state unless
  its header says
  otherwise. `ui::observe` delivers on the posting thread, so a post belongs to the main thread even when some of its
  observers use `ui::observeOnMain`.
- **Work on a queue** runs on a queue its service names: a serial queue of its own (`org.nextpad.adiflint.<what>`,
  as the local database's and Settings' status snapshot's are), or a global queue for one piece of work. What it
  needs from the main thread (a setting, a file's path, anything asked of Nextpad++) is read there first and passed
  in. On the queue it touches only its own data, and its result comes back with
  `dispatch_async(dispatch_get_main_queue(), …)` to be posted, kept or shown. `NSURLSession`'s completion handlers
  run on the session's queue: hand them on as `Foundation/Network.h` and `Services/Lookup.h` do.
- **The header says so:** a file with anything off the main thread has a `Threading:` line in its top block (which
  queue, what runs there, how its result comes back), as `Services/LocalDB.h` and `Settings/StatusSnapshot.h` have,
  and a declaration another thread may call says so in its `///` comment. A file with no such line is the main
  thread's.
- **Debug builds check it:** `ADIF_ASSERT_MAIN("what")` (`Foundation/MainThread.h`) goes where main-thread state
  is entered. A build without `NDEBUG` (CMake's Debug) stops there, naming what was reached and the queue it was on;
  a Release build compiles it to nothing. The registry, every `ADIF…` post, adding an observer and `ui::observe`'s
  delivery, the host's messages, timers, a chore's work (naming the chore), the panel table and the services'
  main-thread entry points have it already. Use it rather than `NSAssert`, which a CMake Release build keeps: only `NS_BLOCK_ASSERTIONS` turns
  `NSAssert` off, and CMake doesn't define it.

## Comments and documentation

Comments are for the next developer who has to understand, fix or change the code. They say what the
code can't quickly say for itself, and they stay short.

**The top of each file** starts with two lines, the copyright, `// Copyright (C) 2026 Andrew Blessing`, then the
licence, `// SPDX-License-Identifier: GPL-3.0-or-later` (the licence by its SPDX identifier, which licence tools
read; `third_party/` files keep their own). Then comes a
block of a few lines (ten at most) with the facts to know before reading on. Its first sentence says what the file is, in the project's vocabulary
([docs/design/WINDOWING_ARCHITECTURE.md](docs/design/WINDOWING_ARCHITECTURE.md), section 10.1). Then, only where they
apply: how it is reached or hosted; the settings keys, identifiers and notifications it owns (stored keys
and command identifiers never change, so a reader should find them here); what it sends over the network;
threading, where anything runs off the main thread; and the document or guide section to read. A `.mm` or
`.cpp` file's block names its parts and points to its header for the interface. History stays out: what
the code used to be, and which change or release made it so, belong to git and the changelog.

```objc
// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Clocks panel: a clock for each time zone the user chooses, each drawn as an operating
// position's status display, in rows as the panel's width allows.
//
// Hosting:   a panel of the console (Windowing/Panels.h).
// Settings:  clockZones, clockLooks (stored keys: never renamed).
// See:       docs/reference/panels.md, "Clocks".
#pragma once
...
namespace clocks {
/// The chosen zones, in order: "UTC", "local", or IANA names such as "America/Chicago".
/// UTC and local time when none are chosen.
std::vector<std::string> zones();
}  // namespace clocks
```

**Headers** document each declaration other files use (class, method, function, property, constant,
notification name) with a `///` comment just above it: what it does, and what a caller must know that the
name and types don't say (main thread only, may return `nil`, posts a notification, units). Use `@param`,
`@return` and `@note` only where they add something. Xcode's Quick Help and Doxygen both read `///`
comments, and Clang's `-Wdocumentation`, which the build turns on, checks them against the declaration. The definitions in `.mm`
and `.cpp` files don't repeat them.

**Sections:** a long file is divided with `#pragma mark - Title` in `src/plugin` (Apple's form for
Objective-C, shown in Xcode's jump bar and minimap) and `// MARK: - Title` in `src/core` and `src/cli`,
which are to build on Linux, where GCC warns about `#pragma mark`.

**Inside the code**, comments say why: a constraint (an AppKit or Nextpad++ behaviour, with the macOS
version where it matters), an invariant, a performance or safety decision, or a workaround and what would
let it go. Facts about other services carry their source and the date checked (above). An unclear name is
renamed rather than explained.

**Comments stay true:** a change that makes one wrong corrects it in the same change. No commented-out
code. Open work goes in [docs/BACKLOG.md](docs/BACKLOG.md), not in TODO or FIXME comments.
The `comment_check` test fails on a file whose top lacks the licence lines or the block, on a banner, and on
a comment that names a step of the work.

## Translations

Text shown to the user is written in English and marked where it is written: `T(@"...")`,
`TF(@"... {name} ...", @{...})` and `TP(one, other, n)` in the plugin, `tr`, `trf` and
`trp` in the core, and `N(...)`/`N_(...)` for a table of texts translated where they are
shown. Messages are whole sentences with `{name}` placeholders, never built by joining
pieces, so a language can reorder them. A word with two meanings gets a context after `##`
(`"Solid##line"`), which is never shown.

- `tools/extract_strings.py` lists every key (`--keys`), what a language lacks
  (`--missing fr`), and checks the tables (`--check`, the `lang_check` test): it fails on a
  key no source has (stale), placeholders or plural forms that differ, a key only some
  tables have, and a source using a retired string again.
- A string no source uses any more is retired, not deleted: after the change that drops it,
  `python3 tools/extract_strings.py --retire` moves each stale key, with its translations and
  its place in each table, to `data/lang-retired.json`. To bring one back, use it in a source
  again; `--check` names it, and `--restore "text"` (the exact English) puts its translations
  back where they were. Use the tool for both, not a hand edit, so the tables keep their
  format and order. The list sits beside `data/lang/`, not in it: everything in `data/lang/`
  ships with the plugin.
- `tools/merge_translations.py KEYS.json BATCH.txt...` merges drafted translations into the
  tables (the format is at the top of the script).
- `tools/lang-report.sh fr` opens every window in French and lists text the table didn't
  change, text cut short, overlaps and any panel named otherwise than its panel table title (`FAIL`); with no language, a pseudo-language that marks every
  translated text and makes it a third longer finds text the tables can't reach.
- Leave English what is data (field names, enumeration codes, place names, the ADIF
  specification's descriptions), what is written into files, and what goes over the network
  (HTTP headers, user agents).

## Updating the ADIF specification

1. Download the new version's resources archive and specification page, and put its
   `all.json` and `ADIF_3XX.htm` in a new `spec/adif-3.x.y/` (with a `SOURCE.md` giving where
   and when, and their SHA-256) in place of the old one; point `SRC` and `SPEC_HTML` in
   `tools/gen_spec_tables.py` at them. `python3 -I tools/update_adif_spec.py` says whether a
   newer release is out, and with `--fetch` downloads it into `spec/` and `tests/fixtures/` and
   lists these steps.
2. Check the reader on it: `python3 -I tools/adif_spec_html.py ADIF_3XX.htm --compare all.json`
   must say `same`.
3. Add the version to `VERSIONS` in `tools/adif_history.py`, put its page beside the older ones
   (listed with their hashes in `spec/adif-history.md`), and run
   `python3 -I tools/adif_history.py PAGES spec/adif-history.json`.
4. Run `cmake --build build --target regen-spec`, rebuild, replace the official test files in
   `tests/fixtures/` (and `OFFICIAL_ADI` and `OFFICIAL_ADX` in `CMakeLists.txt`), and run the tests.
5. Download the version's two ADX schemas (`https://www.adif.org/NNN/adxNNN.xsd` and
   `adxNNNgeneric.xsd`) into `spec/adx/`, add their SHA-256 to `spec/adx/SOURCE.md`, and run
   `cmake --build build --target regen-adx`. The generator stops if the CNTY_ALT pattern it
   restates has changed; then read the new one and update the generator and `SOURCE.md`.

## Updating the country data

Download the newest Big CTY release from
[country-files.com](https://www.country-files.com/category/big-cty/), replace
`data/cty.csv`, and update the release and download date in `data/SOURCE.md`.

## Releasing

1. Set the version in `project(ADIFLint VERSION x.y.z ...)` in `CMakeLists.txt` and in
   `ADIFLINT_VERSION` in `src/plugin/ADIFLint.mm` (the release script checks they match).
2. Move the changes under **Unreleased** in [CHANGELOG.md](CHANGELOG.md) to a new version
   with the date.
3. Run all the tests above.
4. Run each harness surface alone: `tools/surfaces-alone.sh build` (`ADIFLINT_TEST_SURFACES` set to each surface of the
   whole run in turn, with the screen unlocked). It takes longer than the whole `host_harness` run, since each surface
   also runs the parts it needs first; it prints each surface's time and the total. Each must pass: one that fails only
   alone depends on parts of other surfaces; give it the `after` it needs in `tests/harness/main.mm`, or make it set
   up what it uses.
5. Run `tools/make-release.sh`. It builds `dist/ADIFLintvx.y.z.zip` (the `ADIFLint` folder
   only, without macOS metadata), checks both architectures and the version baked into the
   dylib, and prints the zip's and the dylib's SHA-256 with the entry for the Nextpad++
   plugin list.
6. Commit, tag `vx.y.z`, push, and publish a GitHub release for the tag. Since 1.3.0 the
   release has no zip: the plugin list builds, signs and notarizes its own from the reviewed
   commit.
7. Ask for the plugin list to be updated: open an issue in
   [nppPluginList](https://github.com/nextpad-plus-plus/nppPluginList) naming the commit to
   review and what changed (network hosts, files stored, programs run, the build, tests);
   its maintainers review the source and build the entry in `pl.macos-arm64.json`.
