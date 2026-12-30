# Windowing spike

A spike out of the planned iterative development: the windowing and UI code is rebuilt on a base that
matches the interface (docs/design/WINDOWING_ARCHITECTURE.md, section 10) before more features are built on
it. This page tracks it; the architecture document holds the design, the gaps (G…) and the decisions.

## Why, and what it pauses

- **Why.** The 2026-11-13 review found the code's structure no longer follows the interface: one
  concept under several names, windows made seven ways, two card systems, four files holding 44% of
  the plugin, and dependencies running both ways (G25 to G31), with a confirmed layout bug (G18).
  Features built on that base would deepen it.
- **Paused.** SYNC_PLAN.md phase 3's remaining work (uploaders for the other accounts; editing the
  "every N minutes" and "daily at" values) and BACKLOG.md's open items. They resume when the spike
  ends.
- **Started** 2026-11-13. **Ended** 2026-12-20: merged into `main` by a merge commit and pushed, before the owner's
  by-hand trials (Log, 2026-12-20).

## Scope and order

Decided 2026-11-13: **G18**, then **Phase H** (structure), then **Phase J** (HIG conformance) and
**Phase K** (native adoption). **Phase I** (reliability and performance) is revisited once the base is
built.

Decisions taken with it (WINDOWING_ARCHITECTURE.md, Decisions to make): 6, 13, 14, 15 and 16 are the
basis of Phase H as written, chosen 2026-11-13. 6 to 12 were decided on 2026-11-18 (WINDOWING_ARCHITECTURE.md,
Decisions; see Log); 17 goes with I.

The order from 2026-11-19 (the owner's; see Log): Map Display step 2 (md3, done 2026-11-19); wave 6, the Map's containment (cw6, done 2026-11-20); the
clean-up (the containment setting, the window overrides, the console's lines; cu1, done 2026-11-20); **H9**, a green suite split by surface;
**H10**, one checked way to write to the log; **H11**, the settings registry; **H8m**, the Map's structure and its
layers; **H12**, the contracts brought in from Phase I; **H6b**, the second vocabulary pass; the **“Elmer” Operating
Aids** rename, the foundation's first check; Phases J and K, the toolbar built once; then **the foundation's proof**,
two features built on the new base (see Exit); last, **the review** (the owner's, 2026-11-17), ending with its comments and
documentation pass (the owner's, 2026-11-20).

## Ground rules

- Each step builds and passes the suite, with no failures beyond the baseline's (below).
- Phase H changes nothing on screen: code moves, names and types only; `host_harness`, `lang_check` and
  `lang_layout` pass unchanged.
- Stored ids, settings keys and command identifiers never change (section 10.1).
- **The owner's direction (2026-11-19): consistency over preservation.** The spike pays off technical debt and brings
  the plugin to Apple's UI and HIG in full. Internals that don't fit one vocabulary (section 10.1) and good practice
  are renamed and realigned, not kept for provability. Reworking how something presents is welcome where it presents
  better to the user. Such reworks are built in steps judged on screen (Phase J, or an owner's exception such as Map
  Display), so that Phase H's structural steps stay provable by "nothing changes". The rule above for stored ids,
  settings keys and command identifiers stands: they hold the owner's data and shortcuts.
- Nothing is committed unless the owner asks.

## How the work runs

Steps that touch different files run at once, each in its own git worktree, by separate agents:

1. The working tree is captured as a snapshot commit on no branch (a temporary index, `git
   commit-tree`), so the owner's branch, index and history are untouched.
2. Each agent gets a detached worktree from that snapshot, owns a set of files, and builds and tests in
   its own build folder. The GUI tests (`host_harness`, `lang_layout`) run one worktree at a time.
3. Each agent's diff against the snapshot is applied to the working tree. The full suite runs on the
   result before the next wave starts.

## Baseline

The working tree as of 2026-11-13, before any spike change (arm64 Release; build about 1 minute, suite
about 6):

- 9 of 11 tests pass.
- `lang_check` fails on 39 distinct stale keys in `data/lang/*.json`.
- `host_harness` passes 1,348 of 1,350 checks; the two failures are known: "Copy: the script as written
  out" reads the clipboard, and "Prompt Style".
- `lang_layout` passed, but without checking anything: `tools/lang-report.sh` ran `build/host_harness`
  whatever build was under test, and swallowed the error when it wasn't there. Fixed (see Log). Run for
  real on the baseline: no clipped or overlapping text in 5 languages.

## Status

| Step | What | Gaps | Status | Evidence |
|---|---|---|---|---|
| G18 | Docking leaves no constraints on a panel's view | G18 | Done 2026-11-14 | The new harness check fails on the old code (the Map's view held 31 leftover least sizes and the Log Table's 61) and passes with the fix; the rest of the suite as the baseline |
| Prep | One source per line in CMake; `src/plugin` on the plugin's include path; `lang_check` reads subfolders | — | Done 2026-11-13 | |
| Test fix | `lang_layout` checks the build under test | — | Done 2026-11-13 | |
| H1 | `Foundation/Strings.h` and `UI/Dockable.h` out of `ToolWindow.h` and `Workspace.h`; services stop importing the tool window | G29 | Done 2026-11-14 (wave A) | 15 files import `Foundation/Strings.h` in place of `ToolWindow.h` |
| H3 | Content out of the shell and the console: the Settings window, section panels, Operating Aids, New QSO's logic, the editor's lint, the Static Map and QSO Details views | G30 | Done 2026-11-14 (wave A) | `ADIFLint.mm` 4,664 → 720 lines; `Workspace.mm` 2,413 → 1,999 |
| H5 | The four large files split along their section comments: `ADIFLint.mm` (with H3), `SettingsPanel.mm`, `Map.mm`, `LogTools.mm` | G31 | Done 2026-11-14 (wave A) | `SettingsPanel.mm` 7,299 → 935, `Map.mm` 8,828 → 892, `LogTools.mm` 3,435 → 30; 69 new files; integrated suite as the baseline |
| H2 | One panel table; dock items, maps, least sizes, calls and section panels derived from it | G1 | Done 2026-11-14 (wave B) | `panels::all()` holds each panel's dock item, least sizes, calls and Settings section; `callsFor()` and the console's switches are gone; a compile-time check ties `kDockCount` to the table (since H6c, a harness check that every entry's window host and console frame name its id); a harness check that the table, the layout ids, the Panels menu and the frame popup agree, and shows and hides every panel; the console's dump (37,057 lines) unchanged |
| Night fix | Settings' info popovers follow Night Mode | — | Done 2026-11-15 | `ADIFInfoButton` hosts its popover each time it shows; the new harness check fails without the fix and passes with it |
| H4a | One wrapping row; the control factories in `UI/Controls` | G27 | Done 2026-11-14 (wave B) | `UI/WrapRow` replaces `ADIFButtonRow`, Settings' `ADIFWrapRow` and the Map's `ADIFFlowView`; the generic factories are in `UI/Controls` (the moved file-local ones in `namespace ui`); a layout dump of 209 button rows, 492 Settings rows and 112 Map rows shows no change |
| H4b | One card family and one drag-to-reorder | G27 | Done 2026-11-15 (wave C) | `UI/Cards` holds `ADIFCard` (the Accordion's and Settings' cards are its subclasses) and one reorder engine with two drag looks (a drop line for the Map, a gap and ghost for Settings); the pills, info button and status line are in `UI/Pills`; `Accordion.*` and `Settings/Cards/SettingsCard.mm` are gone. A dump of 166,527 view lines: no card, header, pill or drop line differs from two runs of the unchanged tree. Clocks' shelf stays on its own reordering (a wrapping row, not a column). The gap look's drag source (heading, handle and drag glue) joined the column in `UI/Cards` on 2026-11-18 (sp1) |
| H4c | `ui::observe`, `ui::every`, `ui::popover`, `ui::sheet`, and their call sites | G3, G28 | Done 2026-11-16 (waves C and D) | `Foundation/Observe` and `Foundation/Timers`, `UI/Presenting`; 64 observers, 19 timers, 8 popovers and 6 sheets converted, each as it behaved (a trace of every registration, timer, popover and sheet matched before and after). Left on purpose: Settings' info popover (made once and re-hosted on each show, which `ui::popover` doesn't fit), the Scripts alert, and four dispatch-source timers |
| H6 | The vocabulary of section 10.1 | G25 | Done 2026-11-16 | By script: `workspace` → `console` (`Windowing/Console.*`, `ADIFConsole`, `ADIFConsoleFrame`, identifiers `console.*`), `worldmap` → `map`, `mapkit` → `mapview`, Contact Map → Static Map, QsoInfo → QsoDetails, `ADIFAccordion` → `ADIFCard`, `ADIFNewQsoPanel` → `ADIFQsoPanel`. Never inside string literals, so settings keys, layout ids and command identifiers are as they were. Monitor is split (wave E): `Services/Capture` (namespace `capture`: the sockets, the watched files, the queue, writing to the logs) names no window, and `Panels/SyncActivity/SyncActivity` reads its rows and state and gives it one block to call after each change. The classes H8 replaces keep their names until then |
| H7 | The folders of section 10.4, imports naming them, the layer check | G29 | Done 2026-11-16 | 97 files moved into `Foundation/`, `Services/`, `UI/`, `Windowing/`, `Panels/`, `Settings/`, `Tools/` and `Editor/`; every import names its folder; `ToolWindow.h` holds only the tool window (80 importers now import what they use); `tools/check_layers.py` runs as the `layer_check` test, with 72 exceptions listed in `tools/layer_exceptions.txt` under the step that removes each |
| H8 | Content as view controllers in one window host and the console frame | G2, G19, G26 | Done 2026-11-20 | **One window host, done 2026-11-16 (wave E):** `Windowing/WindowHost` has `ADIFHostWindow`, `ADIFHostPanel` and `windowing::makeHost`, the one way to make a panel's or a task window's window; the three earlier classes and the public macro are gone; a dump of every such window's properties at each point the harness opens one is unchanged. **The tool window split, done 2026-11-17 (decision 16):** `UI/RecordsTable` (the table), `UI/ToolPane` (the standard layout, a view controller that knows no window) and `Tools/TaskWindow`; the Log Table, Activations & Spots and Sync Activity show a tool pane in their own panel window and import nothing from `Tools/`; a dump of all 37 such windows, docked and not, is unchanged but for the window delegate. **Containment behind a flag, done 2026-11-17 (decision 6):** `Windowing/PanelHost` (`ADIFPanelHost`, `windowing::containment()`, setting `windowContainment`, off by default) with Clocks as the pilot: its content a view controller the console adopts as a child, its own window ordered out and honest while docked (G2), the console holding hosts weakly (G19). `host_harness_containment` runs 106 checks with the flag on, with the owner's six 12-hour clocks; with it off, five of them fail, exactly on G2. The owner's first trial crashed in the clocks' AM/PM drawing, fixed 2026-11-18 (see Log); the other panels move over once a second trial passes (decision 6). **The layer exceptions, 2026-11-17 to 18:** 62 → 0, by everything that doesn't depend on decision 6 (see Log): windowing holds no content, services no windows, each panel and the editor, Settings and Enrich own their state, `PluginState.h` gone, TQSL's certificates a service. **Settings pages as view controllers, done 2026-11-18:** the gap look's drag source in `UI/Cards` (step 1), the section panels' content an `ADIFSectionPanel` (2), and (3a, 3b) all 12 pages `ADIF…Page : ADIFSettingsPage` view controllers named by a page table, `settingspage::all()`, in an `ADIFSettingsWindow` the shell reaches only through `settingswindow::` functions; `ADIFSettingsPanel` and its categories are gone, and a method declared and never implemented fails the build. **Containment adopted 2026-11-18** (decision 6, after the owner's second trial). **Wave 1, done 2026-11-18:** Sync Activity and Operating Aids contained like Clocks (`windowing::hostContent`), and `host_harness_contained` runs the whole harness with containment on. **Wave 2, done 2026-11-19:** the Static Map and QSO Details. **Wave 3, done 2026-11-19:** Activations & Spots and the Log Table. **Wave 4, done 2026-11-19:** Spot Configuration and Your Station, with the console's first change: it tells a contained panel it closed it (`ADIFPanelClosedInConsoleNotification`, G19). **Wave 5, done 2026-11-19:** New QSO, with the console's second change: Start Logging's check that New QSO opened takes a contained host too. **Map Appearance out of the waves, 2026-11-19:** it is Settings' Map Display page (decision 8, step 1), so wave 6 is the Map alone. **Wave 6, done 2026-11-20:** the Interactive Map, the last panel: every panel has a host under containment, and through the containment mode the console's `windowOf:` never answers with a window (counted). **The clean-up, done 2026-11-20 (cu1):** containment the only path: the setting `windowContainment` no longer read (a retired key, kept as it is in old ini files); `ADIF_DOCKABLE_WINDOW`'s docking overrides and `UI/Dockable.h` gone (the macro is `ADIF_WINDOW_HOST`, keeping the theming and the Map's shortcuts; the panel's item is `ADIFWindowHost`'s `panelItem`); the console's borrowing code, `windowOf:` and its four posts of a window's closing gone (`closedHost:` kept, G19); `host_harness_contained` gone with them (`host_harness` is that run). With it, Settings' switch rows named for VoiceOver and found by search. |
| Log Table fix | An edit in the Log Table goes into the record edited, or into none (the owner's exception to Phase H) | — | Done 2026-11-19 | Rows held back while a cell is edited are followed by their keys, the edit by the log as it is now; 15 new harness checks, 14 docked in the containment mode, and a core check that the batch following answers as the one-row one; four mutants, the old lookup by index among them, each fails its checks |
| Map Display, step 1 | Map Appearance moved, as it is, into Settings as the Map Display page (decision 8; the owner's exception to Phase H) | — | Done 2026-11-19 | `Settings/Pages/MapDisplayPage` and `Services/MapDisplay`; the Map's button opens Settings at the page; the panel, its dock item and its Panels item gone, `mapstyle` reserved; proof P1 to P5 against two runs of base26 shows only what the plan allowed; five mutants, each failing its checks. Step 2, Settings' own look, next |
| Map Display, step 2 | Settings' own look for the page (groups, label-and-popup rows, mini switches); its identifiers `settings.mapdisplay.*` and its internals named for Map Display and Settings (the owner's direction); the Map's button `map.display.open` | — | Done 2026-11-19 | Eight Settings groups, always open, each heading summing up its popups' choices; 17 popups in Settings' field rows at 260 points and 14 mini switches (they were checkboxes) in its toggle rows, each switch named for VoiceOver; a row's name dimmed with its control; the Night line under the palette; Reset to Defaults at the page's foot. `map.style.*` and `map.stylegroup.*` are `settings.mapdisplay.*`, the button `map.display.open`, and the page's and `Services/MapDisplay`'s internals named for Map Display (every use searched: none read by prefix or stored); `mapStyleGroupsOpen` reserved, never read or written; no settings key changed, no word key added, three drafts shortened to fit. Proof against two runs of base27: the ini, each action's Map calls in order, the other 12 pages, visits, observers and layouts identical; six mutants, each failing its checks |
| H9 | A green suite, split by surface: the baseline green (`lang_check`'s 39 stale keys pruned; the clipboard check made independent of the owner's clipboard; Prompt Style fixed or its reason recorded; the timing-dependent checks, HRDLog On Air and the window order, made deterministic); `host_harness.mm` (13,294 lines, nearly all one `main()` with 1,165 checks) split into a file per surface over a shared fixture, with a way to run one surface's checks alone; the per-command invariant over the panel table (G16) | G16, G35 | Done 2026-11-21 | After the clean-up (the owner's, 2026-11-19): h9a done 2026-11-20 (base31: 13 of 14, `host_harness` failing only the two Operating Aids checks, now for their real reason, the owner's call); md4 done 2026-11-20 (base32: the Shape popup's "By layer" and Reset to Defaults trailing, the owner's exceptions; 13 of 14, `host_harness` 1,390 of 1,392, the same two failures); "All squares" translated as a shape, the owner's, 2026-11-20 (tr1, base33); the licence made GPL v3 or later, the owner's, 2026-11-20 (lic1, base34); aids1 done 2026-11-20 (base35: Operating Aids as the guide describes them, a Copy link on each script and the layouts List, Cards and Status Display, the owner's exception; 14 of 14, `host_harness` 1,399 of 1,399, no failure); keys1 done 2026-11-20 (base36: the tables' retired strings and the same keys in every table, the strings tool only; 14 of 14); h9b done 2026-11-21 (base37: `tests/host_harness.mm` split into `tests/harness/`, a file per surface over a shared fixture, each surface runnable alone; the same checks, messages and order in every mode; 14 of 14); h9c done 2026-11-21 (base38: G16's invariant, `PanelTable.commands`, 256 commands each followed by one check that every panel says the same in every place that shows it; no known exception; G18 measured, nothing left; 14 of 14, `host_harness` 1,671 of 1,671) |
| H10 | One checked way to write to the log: `adifhost::apply` takes the version of the log its edits were made against and refuses a stale write, saying so as the Log Table's "Not written" does; every writer goes through it; on it, the two data-at-risk bugs fixed (Remove FIELD from Every Record across a column rebuild; Bulk Edit and the row actions just after a change). A refusal is the one thing on screen it may add (the owner's exception, as ltfix) | G32 | Done 2026-11-21 | h10 (base39): `adifhost::Version` (the view, the buffer, the edit count, the length: the lint cache's key and the view); `apply` and `applyEdits` take it and return a refusal the caller can't ignore (`[[nodiscard]]`); every writer through `editor::applyEdits`, whose `writeEdits` is the only code that sends a Scintilla write, kept so by `layer_check`'s write check; each writer in one of three classes (the Log); the two bugs fixed, each with checks that failed on base38; 25 new harness checks (23 fail on base38), `host_harness` 1,710 of 1,710; three strings, in the five tables |
| H11 | The settings registry: each key declared once (type, default, range, owner), read and written through its declaration; one "setting changed" notification; Reset, search and the operating styles' key lists from the declarations (today at least 127 keys are read by name where they are used, `mapPaths` and its default in five files). Nothing changes on screen: the ini, key for key, the same through the harness | G33 | h11a done 2026-11-21 (base40): the registry, `src/core/adif_settings.h`, 305 declarations, every read and write through them, the ini byte for byte the same but for `radioFollow`, now kept (the lead's fix). h11b done 2026-11-22 (base42): one "setting changed" notification for every setting (seven per-feature ones retired), Reset, search and the operating styles' lists from the declarations, search needing no page built, and its results list (the owner's exception). In two halves (the lead, 2026-11-21): h11a, the registry and every read and write through it (`Options` folded in, the ini byte for byte the same, a check keeping it so, the harness's one ini reader); h11b, what follows from the declarations (one "setting changed" notification, Reset, search, the styles' key lists) | |
| H8m | The Map's structure and its layers: `cmdMap()`, one function of about 1,640 lines making the Map's window, header, sidebar and panes, split into parts that new Map features plug into, each with its own file and controller (the header, the sidebar's cards, the panes, the list); the drawing as layers, each with its data, its drawing into a cached layer of its own, its hit testing, its legend entry and its accessibility elements, so a new layer is one type and one entry (today one `drawRect`, every change redrawing everything, and a layer named in 8 files; G5's structure, G12's map elements); the 86 Map helpers no header names given internal linkage (Follow-ups, Linkage); `NSSplitViewController` for the panes adopted here or left to K, decided in its plan; the new parts named in section 10.1's vocabulary from the start. **Its main measured goal (the owner's, 2026-11-21): dragging and zooming the Map smooth on a large log.** First a benchmark, before any change: a large log with paths, worked areas (counties among them), squares and parks shown, timed a frame and a layer at a time (`os_signpost`) panning at three zooms, pinching, turning the globe and on the Night palette, against a frame's budget (16.7 ms at 60 Hz, 8.3 ms at 120 Hz). Then, in two halves: (a) nothing recomputed that a pan or zoom leaves the same: each data layer projected once a projection on the plane (as the base map's `projectedLayer` already is) and drawn through the view's transform, items outside the view skipped before they are built, the per-frame indexes (`drawLines`' three maps) made when the data changes, the 1:10m detail cached by area; (b) the layers' cached pictures, with a margin round the view, moved by Core Animation during a drag and redrawn where new map shows, drawn off the main thread where measuring shows it pays (`CATiledLayer`, `drawsAsynchronously`: Apple, "measure the actual performance benefits"); the Night palette as a filter on the GPU (G5) taken in. During a pinch or a drag the Map may show its cached picture scaled or moved, soft where it has to be, and draws it sharp once the user lets go (the owner's exception, 2026-11-21). Nothing else changes on screen but speed: the Map's pictures, settled, the same | G5, G12, G31, G34 | After H11 (the owner's, 2026-11-19; the order left to the lead, the owner's, 2026-11-21, provided the Map gets faster). Its benchmark first, measuring only: done 2026-11-22 (h8mb, base41: no scenario within a frame's budget; the causes ranked; three probes measured, each with the same settled picture). Then in steps (the lead, 2026-11-22): **h8m1**, the settled frame made cheaper with the same picture: done 2026-11-22 (base43: the park labels' index and every recomputation a pan or zoom leaves the same kept, each cache's staleness written and tested; 149 of 149 pictures the same; a 100k log's whole world 1,366 to 173 ms); **h8m2** in two halves (the lead, 2026-11-22): **h8m2a**, the picture moved during a gesture (the owner's exception) and drawn sharp when it ends, the list refilled then, from base43: done 2026-11-23 (base46: a step 0.1 to 4 ms where it was 20 to 720 ms; the end's picture byte for byte the one drawn fresh); **h8m2b**, the drawing as layers, each cached, hover, selection and the chrome on their own, a margin, the terrain once a zoom: done 2026-11-24 (base49: hover 446 to 15 ms and the spots' tick 491 to 60 on a 100k log; every picture at rest by day the same but two pixels by a level; some 470 MB more footprint); **h8m2c**, the owner's findings on the gestures (2026-11-23: the globe turned during a drag, a large pinch good both ways, the globe out to 0.25): done 2026-11-28 (base51: the owner's hybrid of 2026-11-25, a flat map's features drawn at each step, 13 to 18 ms with the default layers, the globe turned on the GPU at 0.4 to 2.9 ms a step and above a sharpness threshold at every zoom from 0.25x to 64x on 10k to 50k; every picture at rest base49's but the ends the owner's two changes move; up to some 400 MB more while the globe shows); **h8m2d**, the layers' memory, Night on the GPU, the badges as images and the stores' formats, after h8m2c: done 2026-11-30 (base55: the globe's region made again during a gesture, in pieces, so held arrow keys turn 22 to 28 of 30 repeats where base52 turned 1 to 15 and no hold of the main thread passes 50 ms; the ground hidden where it isn't the base map, the footprint 199 to 475 MB less; Night on the GPU, the terrain's grey images and the badges as images built, measured and not merged, their look not base's, for the owner's eye; a fix 2026-11-30, base56: the terrain kept off the turn's tiles with no land, the grey blocks the owner saw over the ocean while the globe turned); **h8m2e**, Night on the GPU (the owner's B, 2026-11-30): done 2026-12-02 (base61: the layers by Night are the day's, recoloured by one Core Image filter on the picture's frame, hover's and the chrome's views, the turn's shader no longer recolouring; a flat map's steps by Night 81 to 99% faster, Night's memory as day's; Export PNG and Copy Map by Night the screen's picture, and their translucent fills no longer drawn three times); **h8m2f**, the terrain's grey images (C; the owner's "try the terrain greyscale images" of 2026-12-02): done 2026-12-05 (base65: kept as grey images and drawn for the screen where Core Animation enlarges the terrain, the indexed ones where it shrinks it and wherever CoreGraphics draws; every picture at rest and every end base61's; a heavy flat map's ends at 4x 180 to 210 ms to 20 to 80 on 10k; 64 MB while the terrain is on, given back when it is off); **h8m3** in two halves (the lead, 2026-12-05): **h8m3a**, `cmdMap()` in parts, the Map's window asked of its host, the floating controls' name and the helpers' linkage: done 2026-12-06 (base67: `cmdMap()` 40 lines, the window made from eight parts, a maker each in its own file, the header one K2 swaps whole; `mw.window` gone, the window its host's; `ADIFMapPanel` is `ADIFFloatingControlsView`; the 82 Map helpers no header names file-private, the symbol table showing exactly those gone; every picture, message and ini base66's; the first open timed; a check that the window has its parts and its host); **h8m3b**, the panes' `NSSplitViewController` decided and the layer table's other half (the sidebar's boxes and settings, the legend's rows, the hit test, VoiceOver): done 2026-12-07 (base68: the sidebar's boxes and settings, the legend's rows and the hit test from each layer's entry (`mapLayers()`), so a new layer is its type and one entry; VoiceOver's slots in the table, the elements J7's; the panes' `NSSplitViewController` decided against here, its visible changes listed for K3; the `mw` fields one file owns in that file, the 13 header items file-private (`findView` gone, it had no caller), the symbol table showing exactly those; h8m3a's 0.8 ms hold noise; every picture, message and ini base67's; a check that the table proves itself, its three mutations caught) | |
| H12 | The contracts brought in from Phase I: the main-thread rule written and asserted in debug builds (G17); the layout schema ready for version 2, a migration path and an unknown version kept as it is (G13, decision 11), before the stencils need it; Settings' pages each built when first shown (G20: 1,103 ms cold with 13 pages, measured by md2); with the owner's Settings plan (2026-11-21, its 4.2 and 4.3): a section built on demand for a deep link, a section panel or a status set before its page shows (R6, R7), and no Keychain or TQSL certificate read on the main thread while Settings opens (R9 to R13: today each account card reads the Keychain, `AccountCard.mm:320` and `:326`, and each profile card parses the certificates, `ProfileCard.mm:311`), timed with signposts before and after (its Phase 0) | G13, G17, G20 | Done 2026-11-22, in two halves (the lead, 2026-11-22): **h12a**, Settings (G20, the plan's Phase 0 timings, R1's deep links, R4 to R13): done 2026-11-22 (base44: no page made at the open, each when first needed; no Keychain query or TQSL read by Settings on the main thread while it opens; the first open 1,436 to 128 ms); **h12b**, the main-thread rule (G17) and the layout schema ready for version 2 (G13): done 2026-11-22 (base45: the rule in CONTRIBUTING, checked in Debug builds and absent from Release; a layout saved by a newer build kept as it is; version 1 written as before) | base45: 15 of 15; `adif_tests` 2,393; the whole harness in Debug with the checks on, 1,772, 567, 95 and 90, none fired; the Release dylib byte for byte base44's but for the database fix |
| H6b | One vocabulary, second pass: the old names section 10.1 and decision 8 leave (the Map's look as "style", against operating styles; Map Appearance and Style Options in names and comments; the dock vocabulary G1 retires), by script, once wave 6 and the clean-up have removed what they remove | G1, G25 | Done 2026-11-23 (base47; by script, run again by the lead on the tree h8m2a left; what was more than a rename went to H6c) | base47: 15 of 15 but one timing failure in a new gesture check (1,800 of 1,801), which passed in two reruns of the harness, 1,801 of 1,801 each (h8m2b's to make firm); the script's second run changes nothing; every check's message and the ini as base45's in every mode; `layer_check` fails on a retired name put back (five mutations) |
| H6c | The panel by its id (G1's rest): the console, the panel table, the window host and the harness name a panel by its id, never a number (`ADIFDockItem` retired); the panels' `window` fields asked of their host (the Map's with h8m3); `ADIFHostPanel` and `ADIFHostWindow` private to the window host | G1, G26 | Done 2026-11-23 (base47; made from base45 with H6b's change, its two Map lines by its script on the merged tree) | base47: 15 of 15 but one timing failure in a new gesture check (1,800 of 1,801), which passed in two reruns of the harness, 1,801 of 1,801 each (h8m2b's to make firm); the ids' check added; every check's message and the ini as before in every mode, one message reworded ("each by its own panel id"); every panel window's properties, the plugin's menus and the console frames' menus dumped, identical; the Debug harness with no main-thread check fired |
| “Elmer” Operating Aids | The foundation's first check: Operating Aids renamed “Elmer” Operating Aids (the owner's name), the smallest real change through the panel table, counting the places it touched against WINDOWING_ARCHITECTURE.md 10.6 (the owner's exception: a visible rename) | — | Done 2026-11-24 (base48) | base48: 15 of 15, 1,802 of 1,802 (the titles' check added); the entry (title and tip), the five tables, one place beyond (the window's title, now from the entry), five sentences and four harness lines; the owner's two decisions (the aids' heading without the style, the window's least width 300); the titles' check added, in every language; every check's message and the ini as before but those that name the panel; two mutations caught |
| J | HIG conformance, and (the owner's direction, 2026-11-19) each panel's and window's presentation realigned with HIG and Settings' design where it presents better; the owner's Settings plan's page layout (its section 3, reconciled first with today's 13 pages: Sync, Applications, Database and Map Display came after it was written, and some of its keys are gone), its rows and download cards (section 5) and the panels' gear buttons (R20); the toolbar built once, as `NSToolbar` with three groups and a More menu, together with K (G9, decision 7) | G7 to G12, G24 | After H. **j0**, the census and plan: done 2026-11-25 (`j0-report.md`: the HIG census, the Settings plan reconciled with today's 13 pages, the toolbar with K, the steps, and 20 decisions; the owner's answers of 2026-11-25, `j-decisions.md`: 19 as recommended, D11 changed, D8 and D13 provisional until a rendered preview is approved). Then in steps: **J1**, Settings per HIG (D1, D2's headings and order, D3, D4, D18, S1, S2): done 2026-11-28 (base50: a split view whose source-list sidebar holds the 13 pages under five headings, search at its top, one width of 720 points that every page fits, the title naming the page, the page shown last remembered); **J2a**, Settings' pages merged and renamed (D2 but Reference Data, D6): done 2026-11-28 (base52: Station & Profiles one page, Linting from the Editor's checks with the rules' link, General and Accounts, the old page keys aliases in the page table, the old names found by search; 13 pages until J2b gives D2's eleven, where D2's and j0's "10" counted one short); **J2b**, Reference Data (D2's last merge, the plan's Phase 4): done 2026-11-29 (base53: QSO Data, POTA and Map one page in three groups, the six datasets one row alike, `Manage…` showing a dataset's parts in place, `pota` and `map` aliases; the owner's eleven pages); **J3a**, Settings' rows (D5, the plan's section 5): done 2026-11-29 (base54: six pages' rows alike, no colons in Settings, the dimming rule, the header switches rows, button rows trailing, Database's questions as sheets, the ADIF version's choices whole, Your Station kept as typed); **J3b**, Settings' last four pages and reordering without a pointer: done 2026-12-01 (base57: Accounts', Spot Sources', Applications' and Sync's rows, `field` gone, cards' switches as rows, a disclosure triangle at a card's leading edge, Sync's Remove as a sheet, cards and clocks moved by keys, menu and VoiceOver, the drag's autoscroll in a panel fixed, a group's reason once, a one-row card's name once, the Map's texts naming Reference Data); **K1** (done 2026-12-01, base58: the K row); **J4a**, the console's frames and the plugin's own menus: done 2026-12-02 (base59: VoiceOver told of the console's layout changes, frames as groups; a frame header's context menu its ⋯ menu; 20 × 20 hit regions; "{Panel} Settings..." from the panel table (D15); section headers in title case; the plugin's own menus enabled by validation (j0 1.7's constraint verified in Nextpad++ 1.1.3's binary); the frames' texts follow a language change); **J3c**, Remove asks first in Settings (the owner's answer of 2026-12-01): done 2026-12-02 (base60: an account's, a cluster node's, ClubsOTA's, an application's, a pipeline's log file's and step's Remove each ask in a sheet on the window the button is in; Cancel answers Escape in every language); **J3d**, a station profile's Remove asks first (the owner's answer of 2026-12-02): done 2026-12-03 (base63: a sheet on Settings' window naming the profile and what goes with it, the profile found again by its name; General's shortcut Remove kept as it is); **J4b**, the panels' windows: done 2026-12-02 (base62: every panel's window titled by its entry and following the language, the Map's by its module; the Static Map, QSO Details and Elmer key only when needed; Clocks a normal window, D14); **J5**, type and colour tokens and no status by colour alone (G8 outside the Map, decision 9): done 2026-12-05 (base66: HIG's text styles from `preferredFontForTextStyle:` with every literal size outside the Map on one, Operating Aids' Large 17 by the owner's answer, Clocks' 9 points kept by it; the separator, inset card and Static Map colours as tokens and one hex helper; a symbol and words for each state of the pills and of Sync Activity's sources in the five languages; Add N Queued QSOs one whole string; the appearance matrix: each panel, page and sheet in light, dark and Night Mode); **J6**, task windows as normal windows (D13; j6a's preview of 2026-12-06, the owner's answers of 2026-12-08 all as recommended): done 2026-12-09 (base69: all 37 normal windows from the window host, Enrich and QSO Fields included; their labelled options one aligned form; every host beside a full-screen window, the console and the Map's own window going full screen themselves; open and save panels as sheets on their window in the task windows, the Log Table, Sync Activity and Settings; Offline Mode in a task window's status line, Awards' page through it; Save Log As's refusal a call tip; the Offline Mode alert pointing to Settings, General); **J7**, the Map's HIG items (G10, G12, G24, the Map's part of G8 and decision 9): done 2026-12-13 (base71: the Map's commands in the menu bar and its frame's ⋯ menu, its keys off Nextpad++'s, Show/Hide and Customize Toolbar…, VoiceOver on the map, the feeds' state as a symbol, no text under 10 points, Night's marks); the **strings** step (S3, S5, S6, S7, S10, S11, About's OK): done 2026-12-13 (base71). J8 after the spike; J9 folded into the Review (the owner's trimmed plan, 2026-12-11) | 15 of 15 at the first run, 1,890 of 1,890 (containment 567, unopened 95, layout versions 90), `adif_tests` 2,394, the build with no warnings |
| K | Native adoption (the toolbar with J's, once) | G9 | With and after J. **K1**, the Operating Console's toolbar (D7 (a)): done 2026-12-01 (base58: an `NSToolbar` on the console, two groups, the layout menu Console Layout Options' own menu named for the layout in force, a button per panel lit while it shows, the buttons into the overflow menu when the window is narrow; nothing stored; the panel table's flag `toolbar`). **K5**, the plugin's chores through `NSBackgroundActivityScheduler`: done 2026-12-02 (base64: `Foundation/Chores.h`, the local database's hourly upkeep and the weekly ADIF check, the latter asked daily so a Nextpad++ left open looks each week; their schedulers checked in the harness's `Chores` surface, each run once by a test hook). **K2**, the Map's toolbar (D8 to D11; k2a's preview of 2026-12-08, the owner's answers of the same day, Q11 the owner's own): done 2026-12-10 (base70: an `NSToolbar` in the Map's own window in three groups, More with Save View, Copy Map, Export PNG, Focus Map, Map Display, Panels and Help; the person's to arrange, kept by AppKit, put back by Map Display's Reset; a console frame's one row following it, with Filters (n) and its own More; the log and QSL sync in the status bar, the log the window's subtitle; the panel buttons and Settings out; Night over title bars and toolbars; Export PNG a sheet). **K3a**, the Map's panes as `NSSplitViewController`s (the owner's four choices of 2026-12-10): done 2026-12-13 (base71: the map to the window's edges, the sidebar giving way on a drag, a stored width clamped, the panes sliding unless Reduce Motion, the window's least size from its panes); K3's second half, a full-height sidebar, was previewed and declined (the owner, 2026-12-13: today's sidebar stays). K6 after the spike (the owner's trimmed plan, 2026-12-11) | 15 of 15 at the first run, 1,912 of 1,912 (containment 567, unopened 95, layout versions 90), `adif_tests` 2,394, the build with no warnings |
| Proof | The foundation's proof: two features built on the new base, **“Elmer” Operating Aids**' blocks layout (BACKLOG.md's Elmer items; the rename comes earlier, after H6b) and an **Interactive Map** feature chosen with the owner when the step starts; each counts the places it touched against WINDOWING_ARCHITECTURE.md 10.6 (a panel: its table entry and its view controller; a layer: its type and entry; a setting: its declaration), and anything beyond that is recorded and paid off. The Map's feature (the owner, 2026-12-13): the QSO panel's contact marked on the map | — | Done 2026-12-15 (base73; both previews approved by the owner that day, elmer2's question 6 changed) | base73: mapqso's four commits and elmer2's seven replayed onto base72, then elmer2's Off (42d01eb); at 408eb5c 17 of 17 (`host_harness` 2,135 of 2,135, the contact on the map 121 of 121, new); OperatingAidsPanel and OperatingAids 163 of 163 on 42d01eb; mapqso's layer took its type and entry and eight findings beyond them, elmer2's panel its entry (one number) and view controller and seven beyond them, each in WINDOWING_ARCHITECTURE.md 10.6 with what would have saved it |
| Review | The end-of-spike review (the owner's, 2026-11-17): what each step built, checked for improvement and integration (much of it built by agents). Its last part (the owner's, 2026-11-20) is **comments and documentation**, to CONTRIBUTING.md's "Comments and documentation": the screen files first (`Panels/`, `Settings/`, `Tools/`, and the `UI/` and `Windowing/` they are built from), then the rest of `src/` and the tests. Each file gets its licence line (`SPDX-License-Identifier: GPL-3.0-or-later`, the owner's, 2026-11-20) and a short block of key facts at its top, a `///` comment on each declaration in its header, and sections marked for Xcode's jump bar (`#pragma mark` in the plugin, `// MARK:` in the portable core). Comments say why and carry no history. Only comments change: each file's tokens are the same before and after (comments aside), and the suite is as before. Clang's `-Wdocumentation` is turned on and clean, and a `comment_check` test keeps the standard: the licence line and a block on every file, none of the old `// ──` banners, no spike history in comments | — | Done 2026-12-19 (base77): reviewed (R1 to R3), fixed (R4), commented (R5) and documented (R6) | 19 of 19, `host_harness` 2,328 of 2,328, `adif_tests` 2,590 |
| I | Reliability and performance: measured tuning (its structural parts moved into H on 2026-11-19: G5's layers to H8m, and on 2026-11-21 the Map's pan and zoom speed and the Night palette's filter, G16 to H9, G13, G17 and G20 to H12) | G3 to G6 (G5's tuning), G14, G19, G21 to G23 | After the base | |

## Who built each step

For the owner's review once the spike is nearly done (requested 2026-11-17): which model wrote each
step, from the session's transcripts (agents' and the lead's messages by model, times UTC). Every step
was integrated only with the suite at the baseline; the review looks for better structure and
integration, not only for faults.

| Step | Agents | Lead (scripts, integration, docs) |
|---|---|---|
| Research, G18, Prep, Test fix, H1, H3, H5 (wave A), H2, H4a (wave B) | Opus 5.5 | Opus 5.5 |
| H4b, H4c (wave C) | Opus 5.5, finished on Fable 5.2 (about a tenth of the turns) | Fable 5.2 integrated it |
| H4c's remaining call sites (wave D) | Fable 5.2 | Fable 5.2 |
| H6 (the renames, by the lead's script `h6_rename.py`), H7 (the moves, `ToolWindow.h` unmixed, `tools/check_layers.py`, `tools/layer_exceptions.txt`) | — | Fable 5.2 |
| Night fix (Settings' info popovers) | — | Fable 5.2 |
| Monitor's split into Capture and Sync Activity (E1), one window host (E2) (wave E) | Fable 5.2; both stopped by the usage limit after their tests and before reporting, so they never resumed | Fable 5.2 reviewed both worktrees and merged them |
| The tool window split (F1), containment behind a flag (F3) | Begun on Fable 5.2, stopped (its credits ran out; those two agents never resumed) and done again by new Opus 5.5 agents in the same worktrees | Opus 5.5 |
| h8a to h8d, the `PluginState.h` design | Opus 5.5 | Opus 5.5 |
| h8e (three steps), mapnil, maplink, h8f, the Settings pages design, clockfix | Opus 5.5 | Opus 5.5 (clockfix's guard widened to the clocks' other text, with the log line, at review) |
| Containment waves 1 to 6 (cw1 to cw6) | Opus 5.5 | Opus 5.5 |
| The clean-up after containment (cu1) | Opus 5.5 | Opus 5.5 |
| The suite green, H9's first half (h9a) | Opus 5.5 | Opus 5.5 |
| The Log Table fix (ltfix) | Opus 5.5 | Opus 5.5 (at review, following rows found O(n²) and sent back: made O(n log n)) |
| The Map Display plan (md1), steps 1 and 2 (md2, md3), the owner's choices (md4) | Opus 5.5 | Opus 5.5 |
| "All squares" translated as a shape (tr1, the lead's own, data only) | Opus 5.5 | Opus 5.5 |
| The licence made GPL v3 or later (lic1, the lead's own: the About box's sentence and the docs) | Opus 5.5 | Opus 5.5 |
| Operating Aids as the guide describes them (aids1) | Opus 5.5 | Opus 5.5 |
| The tables' retired strings and the same keys (keys1) | Opus 5.5 | Opus 5.5 |
| The harness split by surface (h9b) | Opus 5.5 | Opus 5.5 |
| The per-command invariant over the panel table (h9c) | Opus 5.5 | Opus 5.5 |
| One checked way to write to the log (h10) | Opus 5.5 | Opus 5.5 |
| The settings registry (h11a) | Opus 5.5 | Opus 5.5 |
| The Interactive Map's speed, measured (h8mb) | Opus 5.5 | Opus 5.5 |
| The settings from their declarations (h11b) | Opus 5.5 | Opus 5.5 |
| The Interactive Map's settled frame, cheaper (h8m1) | Opus 5.5 | Opus 5.5 |
| Settings opened at once (h12a) | Opus 5.5 | Opus 5.5 |
| The main-thread rule and layout versions (h12b) | Opus 5.5 | Opus 5.5 |
| Settings pages steps 1, 2, 3a and 3b (sp1, sp2, sp3a, sp3b) | Opus 5.5 (sp3a cut off by the session's end during its last suite run) | Opus 5.5 (sp3a's suite run again in a new session; at sp3b's merge, three comments naming `SettingsPanel.mm` corrected) |
| The Interactive Map's gestures, the picture moved (h8m2a) | Opus 5.5 | Opus 5.5 |
| The second vocabulary pass (H6b) | Opus 5.5 | Opus 5.5 |
| The panel by its id (H6c) | Opus 5.5 | Opus 5.5 |
| “Elmer” Operating Aids (elmer) | Opus 5.5 | Opus 5.5 |
| The Interactive Map drawn as cached layers (h8m2b) | Opus 5.5 | Opus 5.5 |
| Phase J's census and plan (j0) | Opus 5.5 | Opus 5.5 (the decisions page for the owner) |
| Settings per Apple's guidelines (j1) | Opus 5.5 (cut off by the weekly usage limit 2026-11-25 to 11-27, then resumed) | Opus 5.5 |
| The globe turned and the map's features drawn during a gesture (h8m2c) | Opus 5.5 (cut off by the weekly usage limit 2026-11-25 to 11-27, then resumed) | Opus 5.5 |
| Settings' pages merged and renamed (j2a) | Opus 5.5 | Opus 5.5 |
| Reference Data (j2b) | Opus 5.5 | Opus 5.5 |
| Settings' rows (j3a) | Opus 5.5 | Opus 5.5 |
| The globe's pictures made during a gesture, the ground's memory (h8m2d) | Opus 5.5 | Opus 5.5 |
| The terrain kept off the globe's turned tiles with no land (h8m2d's fix) | — | Opus 5.5 |
| Settings' last four pages, reordering without a pointer (j3b) | Opus 5.5 | Opus 5.5 |
| The Operating Console's toolbar (k1) | Opus 5.5 | Opus 5.5 |
| The console's frames and the plugin's own menus (j4a) | Opus 5.5 | Opus 5.5 |
| Remove asks first in Settings (j3c) | Opus 5.5 | Opus 5.5 |
| The Map's Night on the GPU (h8m2e) | Opus 5.5 | Opus 5.5 |
| The panels' windows (j4b) | Opus 5.5 | Opus 5.5 |
| A station profile's Remove asks (j3d) | Opus 5.5 | Opus 5.5 |
| The plugin's chores on a scheduler (k5) | Opus 5.5 | Opus 5.5 |
| The terrain kept as grey images (h8m2f) | Opus 5.5 | Opus 5.5 |
| Type and colour tokens, no status by colour alone (j5) | Opus 5.5 | Opus 5.5 |
| `cmdMap()` in parts, the Map's window asked of its host (h8m3a) | Opus 5.5 | Opus 5.5 |
| The layer table's other half, the panes' split view decided (h8m3b) | Opus 5.5 | Opus 5.5 |
| Task windows as normal windows: the preview and the build (j6a, j6b) | Opus 5.5 | Opus 5.5 |
| The Map's toolbar: the preview and the build (k2a, k2b) | Opus 5.5 | Opus 5.5 |
| The Map's HIG items, its panes as split views, the full-height sidebar's preview, the strings step (j7, k3a, k3b's preview, strings) | Opus 5.5 (one look at Apple's documentation by a Haiku 5.5 page reader) | Opus 5.5 |
| Windows' places kept by layout (s1) | Opus 5.5 | Opus 5.5 |
| The Proof: the contact on the map and Operating Aids as blocks (mapqso, elmer2) | Opus 5.5 | Opus 5.5 (the replay onto base72, the docs) |
| The Review: the ledger and the three reviews (R0 to R3), the fixes in waves (R4), the comments (R5), the docs (R6) | Opus 5.5 (one look at Apple's Metal tables by a Haiku 5.5 page reader) | Opus 5.5 (the triage, every merge and replay, the strings wave, `tools/check_comments.py`, the pictures) |

## Log

- **2026-11-13.** Spike opened. Baseline snapshot taken and its full suite started. G18 fixed in
  `ADIFDockFrame showItems:` (`src/plugin/Workspace.mm`): the frame keeps the content's two least-size
  constraints and deactivates them whenever its content changes or leaves, also when another frame has
  taken the view; a harness check after the console's docking tests asserts that the Map and the Log
  Table keep none once undocked. Preparation for the moves: the plugin's sources one per line in
  `CMakeLists.txt`, `src/plugin` on its include path, and `tools/extract_strings.py` reading
  `src/plugin` recursively (it read only the top folder, so code moved into subfolders would have
  dropped out of `lang_check`).
- **2026-11-13.** `lang_layout` checks the build under test: CTest passes its build folder to
  `tools/lang-layout-check.sh`, which hands it to `tools/lang-report.sh` and fails when that folder has no
  harness. Before, any build folder but `build/` passed unchecked.
- **2026-11-13.** Wave A started: five agents in five worktrees from the snapshot with G18 and the
  preparation. A1: H1 and the console's panel views (Static Map, QSO Details). A2: `ADIFLint.mm` split
  into the plugin host, the editor's lint, New QSO, Operating Aids, Enrich Log, the Settings window and
  the section panels. A3: `SettingsPanel.mm` split into pages and cards. A4: `Map.mm` split by part. A5:
  `LogTools.mm` split into the Log Table, Activations & Spots and one file per tool. Existing files stay
  where they are until H7; new files go in their target folders.
- **2026-11-14.** G18 verified. With the harness check added to the old code, it failed: after the
  console's docking tests the Map's view carried 31 leftover least-size constraints and the Log Table's
  61. With the fix it passes; the suite is otherwise as the baseline. Wave A's agents stopped at the
  usage limit overnight and were resumed with their work intact.
- **2026-11-14.** Two agents' test runs hung for over four hours in `lang_layout`. The language report
  (`ADIFLINT_TEST_LANG_REPORT` in `tests/host_harness.mm`) runs every menu command, and Open Log...
  put up the system's open panel (`cmdOpenLog`, `NSOpenPanel runModal`), which waits for a click: the
  checks after give that command and Save Log As... a file through `ADIFLINT_TEST_OPEN_LOG` and
  `ADIFLINT_TEST_SAVE_LOG`, and the report didn't. The report now sets both. It had never shown,
  because `lang_layout` checked nothing outside `build/` until the fix above. The spike's test script
  also took its lock by a relative path when started that way, so two GUI runs overlapped; the lock path
  is absolute now.

- **2026-11-14.** Wave A integrated. Each agent's run in its own worktree showed only the baseline's
  failures, with the G18 check passing; the five changes were applied together to the working tree (not
  its index; a restore point of the tree before them is kept as a snapshot commit on no branch), and the
  suite on the result: build clean, `lang_check` the baseline's 39 stale keys, `host_harness` 1,349 of
  1,351 (the two baseline failures), `lang_layout` clean in 5 languages. Waves re-planned for overlap:
  B is H2 and H4a; C is H4b and H4c; D is H6 and H7; E is H8.
- **2026-11-14.** Wave B started from a snapshot of the integrated tree: B1 builds the panel table (H2),
  with a harness check that the table, the layout ids, the dock items and the Panels menu agree; B2 makes
  one wrapping row and moves the generic control factories into `UI/Controls` (H4a). Replacing a class,
  unlike moving one, needs more than the suite as proof: each agent dumps the affected windows' view
  frames before and after its change and diffs them.
- **2026-11-14.** Wave B integrated (B1 and B2 touched no file in common; one CMake line, the harness
  linking `adif_core` for the layout ids, merged by hand). The suite on the result: build clean,
  `lang_check` the baseline's 39 stale keys, `host_harness` only the two baseline failures (its new
  panel-table checks pass), `lang_layout` clean. Wave C next: C1 makes one card family with one
  drag-to-reorder engine, each list keeping its drag's look (H4b); C2 makes `ui::observe`, `ui::every`,
  `ui::popover` and `ui::sheet`, behaving exactly as the calls they replace (timers keep no tolerance:
  that is Phase I), and moves the call sites outside C1's files to them (H4c). The call sites in C1's
  files follow in wave D.

- **2026-11-15.** Wave C integrated (one file in common, `UI/Controls.mm`, merged by hand). Then the
  Night Mode gap found on the way: Settings' info popovers were never hosted, and the sweep skips
  popovers' windows, so they kept the normal look with Night Mode on. `ADIFInfoButton` now hosts its
  popover each time it shows (`UI/Pills.mm`); the harness check added with it fails without the fix
  ("its tint") and passes with it. The suite on the result: build clean, `lang_check` the baseline's 39
  stale keys, `host_harness` 1,354 of 1,356 (the two baseline failures), `lang_layout` clean. C2 also
  showed that window sheets were already hosted before they run; WINDOWING_ARCHITECTURE.md's sections 6
  and 10.2 are corrected. Next: a small wave D for the call sites left in the cards step's files, then
  H7 (folders, by script, since it moves every file), H6 and H8.

- **2026-11-16.** Wave D integrated: the call sites left in the cards step's files converted, the observer
  and timer helpers moved to `Foundation/` (services use them), `ADIFWrappingCheckbox` to `UI/Controls`,
  and the Settings window reading the section panels from the panel table. Then H7, by script (it moves
  every file, so it ran alone): the folders, the imports, `ToolWindow.h` unmixed, and the layer check.
  The check found 126 imports going up a layer or across content; unmixing the tool window's header
  removed 47 and moving the helpers 7, and the 72 that remain are listed as exceptions, each under the
  step that removes it. The suite on the result: build clean, `layer_check` passing, `lang_check` the
  baseline's 39 stale keys, `host_harness` the two baseline failures, `lang_layout` clean. CONTRIBUTING's
  project layout describes the folders.
- **2026-11-16.** H6's renames, by script, on a restore point. The moves are plain moves on disk (the
  index is the owner's), so `git status` shows moved and renamed files as deleted and untracked until
  they are staged. The suite on the result: build clean, `layer_check` passing, `lang_check` the
  baseline's 39 stale keys, `host_harness` the two baseline failures, `lang_layout` clean.
- **2026-11-16.** How H8 is staged. First what changes no contract: one window host and one way to make
  a panel's window, in place of three window classes and a macro (wave E, agent E2), then the tool
  window split into the records table and the task window (decision 16). Containment itself (panels as
  view controllers that the console adopts, so no window answers for a frame: G2, decisions 6 and 15)
  changes what AppKit, VoiceOver and the harness see of a docked panel, and decision 6 says to prototype
  it behind a flag and decide on the VoiceOver, key-window and restoration results; it is built that way,
  for the owner to try. Wave E also splits Monitor into `Services/Capture` and the Sync Activity panel
  (agent E1), the last of H6.

- **2026-11-16.** Wave E integrated (no file in common but CMake). Both agents were stopped by the usage
  limit after testing and before reporting; their work was reviewed and merged by the lead rather than
  resumed. Layer exceptions 72 → 66: the services no longer import a panel. The suite on the result:
  build clean, `layer_check` passing, `lang_check` the baseline's 39 stale keys, `host_harness` the two
  baseline failures, `lang_layout` clean. Wave F: F1 splits the tool window (decision 16) into the
  records table and a tool pane in the UI kit and the task window in Tools, so the Log Table,
  Activations & Spots and Sync Activity stop importing Tools; F3 builds containment behind a flag
  (decision 6), with Clocks as the pilot and a harness mode of its own.

- **2026-11-17.** Wave F runs one agent at a time. With two agents and the lead, the usage allowance ran
  out within about an hour of each reset, and each resume re-reads all of an agent's context, which
  spends it again. F1 (the tool window split) first; F3 (containment behind a flag, Clocks the pilot)
  when F1 is in.

- **2026-11-17.** F1 integrated: the tool window is three classes (H8, decision 16). Two things it
  changed on purpose. The tool pane's Close and Esc ask the pane's owner (`onClosePressed`), so in a
  docked panel they close that panel's frame, as today, not the console. And the records table asks the
  window its view is in, not a window of its own: so a docked Log Table now sees the cell being edited
  (rows arriving mid-edit are held back, and the first character typed to start an edit is no longer
  dropped) and works out the heading menu's column in the console's window. The old behaviour there was
  found by reading the code, not by a test: a behaviour change limited to the docked spreadsheet, and a
  fix. Layer exceptions 66 → 62 (`Services/Station.mm` now names `Tools/TaskWindow.h`: Start Activation is
  a task window).
  The suite on the result: build clean, `layer_check` passing, `lang_check` the baseline's 39 stale
  keys, `host_harness` the two baseline failures, `lang_layout` clean.

- **2026-11-17.** F3 integrated: containment behind a flag, Clocks the pilot. With the flag off the old
  path runs (touched in four dispatch points), and the suite is at the baseline; with it on, the normal
  harness gives the same 1,354 of 1,356 and the containment checks pass 101 of 101. What the pilot
  shows: docked, Clocks' view is in the console's window and its controller is a child of the console's,
  in the responder chain; the console stays key; Clocks' own window is ordered out, says it isn't
  visible, has no content view, and nothing answers for the console. Two contracts change for a panel
  that moves: its window's `makeFirstResponder:` and `contentView` no longer reach it while docked, so
  callers ask the host. Two AppKit behaviours were seen in a local experiment, not in Apple's
  documentation: setting `contentViewController` resizes the window to the view (the host restores the
  frame), and clearing it on a window that has shown leaves an empty view (the host clears `contentView`
  too). The rest of H8 waits for the owner's trial (decision 6).
  The suite on the result: build clean, `layer_check` passing (62 exceptions), `lang_check` the
  baseline's 39 stale keys, `host_harness` the two baseline failures, `host_harness_containment` and
  `lang_layout` passing. The spike now waits on the owner: the containment trial (decision 6), and
  decisions 7 to 12 for J and K.

- **2026-11-17.** While the owner's trial is pending, the rest of H8 that doesn't depend on it goes on:
  the layer exceptions, which are what's left of content in the wrong layer. Two agents from the latest
  snapshot (`e3eef42`). **h8a**, windowing holds no content: the shell builds the panel table
  (`PanelTable.mm`); the Static Map and QSO Details own their windows (`Panels/StaticMap/StaticMap`,
  `Panels/QsoDetails/QsoDetails`); what New QSO hands them becomes a model (`Services/CurrentQso`); the
  console's calls into the Map become handlers the shell sets. **h8b**, document events and services
  without windows: the editor posts one document notification that the shell fans out; Start Activation
  moves to `Tools/`; TQSL and Map Detail's downloads move to `Services/`; the Map's Uploads &
  Confirmations button goes through `adifhost::`; Settings' downloads post notifications. Together they
  remove 28 of the 62 exceptions. Next: `PluginState.h` split by owner, and the log tools' panels out of
  `Tools/`.

- **2026-11-17.** h8a and h8b integrated. Both proved the change against the unchanged code with traces
  (h8a: the two panels' windows and views dumped at every check, docked and not, and each redraw by its
  caller; h8b: every call of the eight document functions, the Map's park, IOTA and area calls, and the
  Start Activation window), and two runs of the unchanged code to tell timing noise (the debounced
  re-check, lookups, spot feeds) from change. h8b's one exception left: TQSL's certificates read like a
  service, but their passphrase sheet uses the UI kit, so `Tools/TqslCertificate` stays for now. At the
  merge: the shell's wiring is one function, `routeContentEvents()` in `ADIFLint.mm`, run first in
  `setInfo`, holding both agents' handlers and observers; Station's and Start Activation's copies of a
  join helper are one, `ADIFJoined` (`Foundation/Strings`); `Foundation/PluginHost.mm` lost an import it
  no longer used; the moved comments say Static Map, not Contact Map; CONTRIBUTING's layout table and
  section 10.4 name the new files (and the table no longer names `Workspace`, `ToolWindow` or `Monitor`).
  Layer exceptions 62 → 34. The suite on the result: build clean, `layer_check` passing (34),
  `lang_check` the baseline's 39 stale keys, `host_harness` the two baseline failures,
  `host_harness_containment` 101 of 101, `lang_layout` passing.

- **2026-11-17.** Two agents from snapshot `4c4ddc0`. **h8c**, the Log Table and Activations & Spots out
  of `Tools/`: each panel's own calls in its own header (`logtable::`, `activationsspots::`), its state in
  its own folder, the helpers both use moved down to the UI kit, the tools and the panels reaching each
  other through the shell, and Worked Before's index a service (`Services/LogsFolder`). **h8d**, the
  Map's spots and the links between Operating Aids, New QSO, the Map, Contest and Scripts: the Aids view
  in the UI kit; what other panels ask of the Map's spots a table of calls the shell fills
  (`Services/Opportunities`); a QSO logged one notification; the running contest and the scripts file
  models in Services, their windows opened through `adifhost::`; New QSO's field chooser in
  `Panels/Qso`. Together 16 of the 34 exceptions; left after them, `PluginState.h` and what it carries.

- **2026-11-17.** `PluginState.h`'s split designed (a read-only planning pass): an owner for each of its
  items, the routes for the uses that would cross units, which helpers stay as the one way and where two
  that look alike are not equivalent (`lintNow` and `adifhost::lint`; `adifhost::apply` marks the buffer
  as validated on request, Enrich's Apply doesn't), and three steps one after another, ending with one
  exception (TQSL's). The lead's decisions on it: (1) one pattern for content reaching content: a command
  or a question through `adifhost::`, defined in the shell when it reaches content; handlers or tables the
  shell fills only where a lower layer calls up; notifications for events. So Settings reaches the editor's
  switches, New QSO's lookup accounts and Enrich through `adifhost::`, and the `adifhost::` calls that
  content defines today become shell forwarders. (2) **Operating Aids join New QSO's unit**
  (`Panels/Aids` into `Panels/Qso`): the Aids read New QSO's live values seven ways and New QSO drives
  them; `Services/CurrentQso` is not current at four of the moments the Aids read (after the mode sets
  BAND and the reports, after the lookup fills NAME and QTH, after Log QSO clears the fields, and on three
  notifications), and publishing more often would change when the Static Map redraws. In one unit the
  coupling is direct and visible rather than routed through three tables. The Aids stay their own panel.
  (3) The settings file stays in Foundation byte for byte, its typed keys one `adifhost::Options` struct;
  distinct state names (`gEditor`, `gNewQso`, `gEnrich`).

- **2026-11-17.** h8c and h8d integrated (h8d's patch applied, h8c's merged file by file with
  `git merge-file` where both had changed `ADIFLint.mm`, `PluginHost.h`, `NewQso.mm` and the exceptions
  list; the owner's index untouched). What they built: `logtable::` and `activationsspots::` (each panel's
  calls in its own header, its state in its own folder); `Services/LogsFolder` (Worked Before's index);
  `Foundation/Files` (reading and writing files whole, which the service and the UI kit need);
  `ui::chooseOpen`, `chooseSave` and `exportCsv` (`UI/Presenting`), `ui::kNoSev` and `kNoTicks`
  (`UI/RecordsTable`), `adifhost::logLine` and `hasRecords`; Bulk Edit and Sort and Organize opened from
  the Log Table through `adifhost::`, Bulk Edit's read of the table's selection a handler the shell sets
  (a block handed over at opening wouldn't be equivalent: Bulk Edit opened from the menu reads the table
  too); the tools' quarter-second refresh pass moved verbatim to the shell (`followDocumentSoon()`), with
  the Log Table first and Activations & Spots between the tools' two halves, as they always ran.
  `UI/AidsView`; `Services/Opportunities` (a table of the Map's calls the shell fills);
  `ADIFQsoLoggedNotification` (`Services/CurrentQso.h`); `Services/RunningContest`;
  `Services/AidScripts`; `Panels/Qso/QsoFieldsWindow` (`ADIFQsoFieldsWindow`); `adifhost::openContest`
  and `openEditScripts`. Both proved it with traced runs against the unchanged code run two to four times
  (h8c added two temporary harness steps for the routes the harness never took: New QSO's Spots button
  and the table's selection in Bulk Edit). At the merge: the shell's QSO-logged observer calls
  `logtable::showRecord`; New QSO no longer imports the Log Table; the Map's two notification names are
  defined beside their declaration (`Services/Opportunities.mm`), as every other new one is.
  Layer exceptions 34 → 18. The suite on the result: build clean, `layer_check` passing (18),
  `lang_check` the baseline's 39 stale keys, `host_harness` the two baseline failures,
  `host_harness_containment` and `lang_layout` passing.

- **2026-11-17.** Two agents from snapshot `8e14c83`. **h8e1**, step 1 of `PluginState.h`'s split:
  `Foundation/PluginHost.mm` keeps only what needs the host (and the settings file, byte for byte); what
  reaches content or the shell's state moves to the shell; content's duplicates of `adifhost::` calls go.
  **mapnil**, a bug fix the owner asked for during the spike (an exception to the ground rules, for this
  bug only): the Map's spot queries guard the view that exists only once the Map has opened. Found by
  h8d; it is worse than first recorded: with Chasing the saved operating style, any Operating Aids update
  before the Map opens would crash (opening New QSO from its toolbar button is enough), since the
  opportunities are asked even for an empty call. The fix answers as a Map with no spots does; a new
  short harness mode (`host_harness_unopened_map`) seeds the Chasing style and never opens the Map.

- **2026-11-17.** h8e1 integrated (step 1 of `PluginState.h`'s split). `Foundation/PluginHost.mm` now holds
  only what needs the host and Foundation's own state: the host and Scintilla calls, the settings file
  (byte for byte: every one of 2,282 saved texts identical across runs, and a seeded ini with CRLF,
  junk and retired keys read and written the same), `nppData`, `adifhost::Options` (the nine typed
  settings), `ready`, `editCount`, `fileVersion`, and the document notification's names (that follow-up
  closed). The `adifhost::` calls that reach content are defined in the shell (`lint`, `validate`,
  `apply`, `chooseAdifVersion`, `openSettings`, `openFile`, `openNewQso` and the rest); the editor took
  its helpers (`applyEdits`, `noteEdit`, `isAdifBuffer`…); content calls `adifhost::` where
  `pluginstate::` duplicated it (by script where exactly equivalent; by hand where not: Log QSO's
  `apply` now returns its result, `lintNow`, `treatAsAdif`, Enrich's `applyEdits` then `recheck`, and a
  tip that doesn't wrap). Proved by traces of the ini, every lint, validate and apply call with its
  caller, every call tip and every spec-version change. Layer exceptions 18 → 14. The suite on the
  result: build clean, `layer_check` passing (14), `lang_check` the baseline's 39 stale keys,
  `host_harness` the two baseline failures, `host_harness_containment` and `lang_layout` passing.
  Next, from snapshot `3006e97`: **h8e2**, step 2 (the editor, Settings and Enrich Log own their state;
  the editor's calls in `Editor/Editor.h`, namespace `editor`; Settings reaching the editor, New QSO and
  Enrich through `adifhost::`; the Record panel's menu command in the shell).

- **2026-11-18.** mapnil integrated: the crash is fixed. With Chasing saved and the Map never opened, the
  new `host_harness_unopened_map` crashed (a null reference, in `rankedSpots` from `chaseLinesFor` from
  Operating Aids' update, right after New QSO opened from its toolbar button); then, as each guard went
  in, in `spotPlaceFor` and in `spotInfoFor` (both from the Static Map's drawing); with all four it
  passes 90 of 90. `rankedSpots`, `chaseLinesFor`, `spotPlaceFor` and `spotInfoFor` now answer as a Map
  with no spots does when it has no view (the Aids' "No opportunities" line, Next beeping, the Static Map
  placing the contact by its country), and only then; every other call into the Map was read and found
  guarded. The one change to behaviour in Phase H, asked for by the owner. The suite on the result:
  build clean, `layer_check` passing (14), `lang_check` the baseline's 39 stale keys, `host_harness` the
  two baseline failures, `host_harness_containment`, `host_harness_unopened_map` and `lang_layout`
  passing.

- **2026-11-18.** h8e2 integrated (step 2 of `PluginState.h`'s split): the editor, Settings and Enrich Log own
  their state. The editor's in `EditorState gEditor` (`Editor/EditorInternal.h`), its calls for the shell in
  `Editor/Editor.h` (namespace `editor`, with `setIndicatorBase`, `invalidate`, `treatAsAdif`,
  `endCompletion` and `unregisterPanel` holding lines the shell had); Settings' window object behind
  `settingswindow::panel()` (`Settings/SettingsWindow.h`), and `refreshMapDetail` with it; Enrich's state
  file-static, its calls in `Tools/EnrichLog.h` (`enrichlog::`). Settings reaches the editor's switches,
  the Record panel, New QSO's lookup accounts and Enrich through `adifhost::` calls defined in the shell
  (`setEditorOption`, `recordPanelShown`, `lookupAccountsChanged`, `enrichAccountChanged`), and the
  shell forwards the section panels' six `adifhost::` calls to Settings' own; the Record panel's menu
  command lives in the shell with the menu. Proved by traces of the Record panel's every host message,
  tick and save (2,345 lines), Settings' calls and what each set off, Enrich's targets, the indicators'
  allocation and release, and a temporary mode that switched all seven editor options through Settings
  (the harness reaches four): identical in order across runs. `PluginState.h` 285 → 90 lines. Layer
  exceptions 14 → 5. The suite on the result (with the crash fix): build clean, `layer_check` passing
  (5), `lang_check` the baseline's 39 stale keys, `host_harness` the two baseline failures, the
  containment and unopened-Map modes and `lang_layout` passing. Next, from snapshot `985b77c`: **h8e3**,
  step 3 (Operating Aids into `Panels/Qso`, New QSO's and the Aids' state their own, `PluginState.h`
  deleted).

- **2026-11-18.** h8e3 integrated (step 3): **`PluginState.h` is gone.** Operating Aids moved into
  `Panels/Qso/` (their files' names kept); New QSO's state is `NewQsoState gNewQso` (`QsoInternal.h`); what
  the shell calls is in `Panels/Qso/NewQso.h` (`newqso::`) and `Panels/Qso/AidsPanel.h` (`aidspanel::`); the
  Aids' five `adifhost::` definitions became shell forwarders; the shell's last state is file-local. Inside
  the unit New QSO calls the Aids by name (`aidspanel::updateAids`) and the Aids read New QSO through three
  using-declarations, so neither side's code changed. Proved by traces of every Aids update (its
  arguments, the values it read, the rows after), every `ADIFCurrentQsoChangedNotification` with its part,
  `scriptValues`, and New QSO's, the Aids' and QSO Fields' windows dumped after every check, docked and
  not (77 docked New QSO dumps a run), over two runs of each tree, and the unopened-Map mode three times
  (identical); every difference was a timed event (the logs folder's index, the spot feeds, the fake
  cluster) landing at another check. At the merge: the shell's namespace, which still said
  `pluginstate`, is `adiflint` (10.1: a file's own name); four comments that said `ADIFLint.mm` fills
  New QSO's or the Aids' rows name their owners; section 10.1's Operating Aids row, 10.3 (with the one
  way content reaches content, written down) and 10.4, and CONTRIBUTING's layout table, describe the
  result. **Layer exceptions 5 → 1** (from 126 on 2026-11-13): TQSL's passphrase sheet. The suite on
  the result: build clean, `layer_check` passing (1), `lang_check` the baseline's 39 stale keys,
  `host_harness` the two baseline failures, the containment and unopened-Map modes and `lang_layout`
  passing.

- **2026-11-18.** The rest of H8 that doesn't wait on decision 6, from snapshot `a0e99d2`: **h8f**, TQSL's
  certificates into Services and only their passphrase sheet left in Tools (the last exception);
  **maplink**, the "Linkage" follow-up for the Interactive Map's files (helpers one file uses go back to
  file-private); and a read-only design pass for **Settings pages as view controllers** with a page
  table (10.2, 10.6), which ends the follow-ups on Settings' category declarations and the gap look's
  drag source.

- **2026-11-18. The owner's containment trial (decision 6): Clocks crashed.** With `windowContainment=1`
  and VoiceOver on, in the owner's Nextpad++ 1.1.3, opening the Clocks panel by itself crashed each time.
  The crash reports show an Objective-C exception thrown from a view's `-drawRect:` during a Core
  Animation commit, caught and turned into a crash by AppKit; they give no reason. The owner's clocks are
  six analog Dial faces, which the harness's containment mode, with its default clocks, never draws, so
  its 101 checks passed. Agent **clockfix** reproduces it with the owner's two clock settings, catches the
  exception, fixes the cause and adds the case to the containment mode. Decision 6 waits for the fix and a
  second trial.

- **2026-11-18.** Settings pages as view controllers designed (a read-only planning pass). Each of the 12
  pages becomes an `ADIF…Page : NSViewController` (a base `ADIFSettingsPage`) with an entry in a page
  table (`Settings/PageTable.mm`, as `PanelTable.mm` is the panels'); `ADIFSettingsPanel` and its
  categories go (the follow-up on unchecked category methods closes, and the compiler is made to fail on
  an unimplemented method); the Settings window keeps the sidebar, search, heading, welcome and the window
  itself; the shell reaches Settings through `settingswindow::` functions. A finding that changes 10.2:
  a section panel can't host the whole page without a visible change (Settings keeps the page's heading
  and Add… while the panel shows only the section), so the panel's content is an `ADIFSectionPanel` view
  controller to which the page lends its section, as today. The gap look's drag source (renamed
  `ADIFCardLiftHeader` and `ADIFCardGrip`) and its drag glue move to the card column in `UI/Cards`. Pages
  are still all built at first open, in today's order (building each at first show is G20, Phase I). The
  lead took all eleven recommendations. Three steps: the drag source into the UI kit and the section
  panels' view controller (at the same time), then the pages. The Settings decisions (numbered on their
  own; "Settings decision N" below): 1, a section panel is lent the section (`ADIFSectionPanel`); 2,
  pages built in today's order; 3, the `onX` blocks inlined into their pages; 4, the drag source renamed
  `ADIFCardLiftHeader` and `ADIFCardGrip`; 5, the drag glue on the gap look's column; 6, the shell
  through `settingswindow::` functions; 7, `openGroup:` selects the page that registered the group; 8,
  `-Werror=incomplete-implementation -Werror=protocol`; 9, Keyboard Shortcuts merged into Preferences;
  10, the welcome's view the Station page's, `showWelcome` the window's; 11, the four bugs found kept
  as they are and logged as follow-ups.

- **2026-11-18.** maplink integrated: the Map's header items that one file uses are file-private again
  (build with no new warning, the hidden-symbol table 7,485 → 7,476, exactly the nine). At the merge, two
  comments in `MapList.mm` that the split had displaced went back above their functions, with a
  redundant declaration removed.

- **2026-11-18. The Clocks crash fixed (clockfix, and the lead at review).** Both crash reports keep the
  thrown exception: `NSInvalidArgumentException`, a nil inserted into a dictionary, from
  `-[ADIFSegmentDisplay drawRect:]` (a build with the same UUID puts the offset on the AM/PM text's
  attributes, a font and a colour). The entry above was wrong about the clocks: `face=dial` without
  `style=analog` only remembers the analog face, so the owner's six are LED clocks, 12-hour, each drawing
  AM over PM. Containment is not the cause: a display with no colour crashes the same way with the flag
  off, and the first crash had no VoiceOver. Why the font or colour was nil is not known (see
  Follow-ups); the harness never reached it the owner's way, across faces, both flags, VoiceOver-like
  clients, NSZombie and the Main Thread Checker. The fix: text in a clock (the LED display's AM/PM and
  its width, and the analog face's numbers) draws nothing without a font or colour, as a segment does,
  and the first time is logged. The containment mode now runs with the owner's six clocks and adds four
  checks (on its own, docked, undocked, and a display with its colour removed, which crashed with the
  owner's stack before the fix): 106 of 106. The suite at the baseline: build clean, `lang_check` the
  same 39 stale keys, `host_harness` 1,354 of 1,356, the unopened-Map mode 90 of 90, `lang_layout`
  passing. The owner's second trial is next (decision 6).

- **2026-11-18. h8f integrated: no layer exception left (126 on 2026-11-13).** TQSL's certificates are a
  service, `Services/TqslCertificates` (which there are, their details, and what each one's key needs,
  with `tqslInstalled` and `openTqsl`); only the passphrase sheet stays in Tools, renamed for it
  (`Tools/TqslPassphrase`), and Settings reaches it through the shell, `adifhost::ensureTqslPassphrase`.
  The passphrase test both halves use is declared in `Services/TqslCertificatesInternal.h`. The moved code
  is byte for byte as it was. Proof: every call into the certificates and the sheet traced, with
  arguments, results and callers, and every profile card's TQSL rows and the sheet dumped as the harness
  goes (596 calls, 49 dumps, the sheet refusing a wrong passphrase and keeping the right one): the
  unchanged code twice and the change once, byte-identical. The suite on maplink, clockfix and h8f
  together: build clean, `layer_check` passing with none listed, `lang_check` the baseline's 39 stale
  keys, `host_harness` 1,354 of 1,356 (the two baseline failures), containment 106 of 106, the
  unopened-Map mode 90 of 90, `lang_layout` passing. Snapshot `1bc3d3b` (base16); Settings pages steps 1
  and 2 start from it.

- **2026-11-18. Settings pages step 2 integrated (sp2): the section panels' content is a view
  controller.** `ADIFSectionPanel : NSViewController` (file-private in `Settings/SectionPanels.mm`) makes
  the scroll view and its document, moved verbatim, and answers `document`, which replaces the cast
  through the window's content view. Settings' window and the section panels share one flipped document
  class, `ADIFSettingsDocument`; `ADIFSettingsPage` is gone, which frees the name for step 3's page view
  controllers. The one difference anywhere: the controller now sits in the panels' responder chain (it
  answers no action the plugin or the tests send). Proof: the section panels dumped through open, close,
  Night Mode, docked, Show It while docked, hidden and shown, and the console closed (the harness alone
  never docks one), and the Settings window at all 1,388 checks, the unchanged code twice and the change
  once: equal but for what also differs between the two unchanged runs; 15 of 21 images byte-identical,
  the other 6 differing only in PSKReporter's timed status. At the merge, a comment orphaned since an
  earlier move ("Settings: the Map's Settings card, …") went: the function it described is gone. The
  suite runs on steps 1 and 2 together.

- **2026-11-18. Settings pages step 1 integrated (sp1): the gap look complete in the UI kit.** The card
  heading and handle moved verbatim from Settings to `UI/Cards`, renamed `ADIFCardLiftHeader` and
  `ADIFCardGrip` (Settings decision 4; the harness's two class names with them), and the drag glue that
  `CardLists.mm` routed by `listForCard:` is now the card column's: class methods `beginDragOf:at:`,
  `dragOf:event:`, `endDragOf:` and `move:by:`, a weak `scrollView`, and `onOrderChanged` and `onDropped`
  blocks that Accounts, Spot Sources and Applications set. A card's column is its superview, or, while it
  is lifted, the column it was lifted from (`gLiftedFrom`, the one addition beyond a move: Spot Sources
  and Applications refill their lists without checking for a lifted card, and the router's lists still
  dropped it). Settings still passes its own scroll to all three columns, so a drag in the Spot
  Configuration panel still scrolls Settings (a bug kept, Settings decision 11). Proof: every lift, drag, drop and
  move with its column, card, point and scroll view, and every order callback with the order after it
  (extra drags in all three lists, a stale lift across columns, a Database card, and a drag in the panel),
  and every card's heading, grip, menu and VoiceOver actions at each check, across unchanged, changed,
  unchanged: the calls identical, the dumps and 145 snapshots differing only where the two unchanged runs
  do. At the merge the column's class method `moveCard:by:` became `move:by:`, since an instance method
  of the same selector returns `BOOL`. The suite on steps 1 and 2 together: build clean, `layer_check`
  passing with none listed, `lang_check` the baseline's 39 stale keys, `host_harness` 1,354 of 1,356 (the
  two baseline failures), containment 106 of 106, the unopened-Map mode 90 of 90, `lang_layout` passing.
  Snapshot `9beaf82` (base17); step 3a starts from it.

- **2026-11-18. Settings pages step 3a integrated (sp3a): the base page, the page table and the seven leaf pages.**
  `ADIFSettingsPage : NSViewController` (`Settings/SettingsPage.{h,mm}`): made with `initWithSettings:` and a weak
  `settings`, its `loadView` stacks its `-sections` as Settings did, and it keeps its own groups, summaries and pills, with
  small forwarders to Settings so the moved code reads as it did. The page table, `settingspage::all()`
  (`Settings/PageTable.mm`, as `PanelTable.mm` is the panels'), gives the sidebar, the heading, the pages' identifiers and
  labels and search's order. QSO Data, POTA, Map, Editor, Preferences (Keyboard Shortcuts merged into it, Settings decision 9:
  `ShortcutsPage.mm` is gone), Database and Sync are `ADIF…Page` classes owning their 85 ivars, with their public methods in
  headers the compiler checks. The five linked pages are still Settings' own sections (their `page` is `Nil` in the table)
  until 3b, and Settings keeps, for 3b, their group registry, the section-panel methods, search's page walk and five
  forwarders for the shell, so `ADIFLint.mm` is untouched. Not a pure move: a leaf control's target is its page, the page
  sits after its stack in the responder chain, IOTA's section is built before POTA's (neither registers anything), a leaf
  page's pills are set as it is built as well as by init's `refresh`, and `ADIFSourceCard` lost its unused `owner:`. Proof,
  the unchanged code twice and the change once: the 85 observer registrations in order, 18 sheets with their parents, 133
  `makeFirstResponder:` calls, 84 responder chains (equal but for the page), a static check that no page class answers a
  standard action, the key-view loops, search for 936 words, `openGroup:` for every group, Night Mode, and the view trees at
  1,388 points: equal but for the controls' target, the timed spot-source and port values that also differ between the
  unchanged runs, and AppKit's scroll-pocket views in the Shortcuts table read mid-animation by the probe (read in-process
  without it, both trees give the same values, and the image is byte-identical); 145 snapshots differing only where the
  unchanged runs do. The agent was cut off by the session's end during its last suite run; the lead ran it again in its
  worktree: build clean, `layer_check` passing with none listed, `lang_check` the baseline's 39 stale keys, `host_harness`
  1,354 of 1,356 (the two baseline failures), containment 106 of 106, the unopened-Map mode 90 of 90, `lang_layout`
  passing. After the merge the working tree is that worktree's tree, file for file, but for this page. Snapshot `da169de`
  (base18); step 3b starts from it.

- **2026-11-18. Settings pages step 3b integrated (sp3b): Settings pages as view controllers done.** Station (with the
  welcome as its first section, Settings decision 10), Profiles, Online Accounts (with `CardLists.mm`'s account parts), Applications
  and Spot Sources are `ADIF…Page` view controllers owning their ivars (67, the core's `_accountCards`, `_profileCards` and
  accounts observer among them), so every page-table entry names its class. `ADIFSettingsPanel` became
  `ADIFSettingsWindow : NSObject <NSSearchFieldDelegate>` (`SettingsWindowInternal.h`, `SettingsWindow.mm`): the sidebar,
  search, the heading, the scroll of pages and the window (`settingsWindow()`'s body, now `-window`), with the pages made in
  the order they were always built (`pagesInBuildOrder()`, until G20) and `summarize` asking each in that order. The base
  page took the section-panel methods (`takeSection:`, `returnSection:`, `offerPanel:tip:`, from `SettingsSections.mm`) and
  `showSectionPanel:`; search reveals a match through its page's `revealMatch:` (Spot Sources opens the card); `openGroup:`
  selects the page that registered the group (Settings decision 7). The shell imports only `SettingsWindow.h`: eight
  `settingswindow::` functions (`offlineChanged`, `recordPanelChanged`, `adifVersionChosen`, `adifVersionsChanged`,
  `languageChanged`, `showWelcome`, `openAccount`, `openProfiles`) replace `panel()`, each a message to the window object, so
  nothing happens before Settings is made, as before. The 18 `onX` blocks are inlined into the pages that call them, bodies
  verbatim (Settings decision 3). `ADIFSettingsPage`'s `initWithSettings:` is its designated initializer, and the plugin builds with
  `-Werror=incomplete-implementation -Werror=protocol` (Settings decision 8; a deliberately unimplemented method failed the build).
  `SettingsPanel.{h,mm}`, `SettingsSections.mm` and `CardLists.mm` are gone. Not kept exactly: the dead `stationProfiles:`
  fallback went with its block (the method is now `station::cmdStationProfiles()` alone, and nothing sends it); `openGroup:`
  for `settings.adx` and `settings.adifversion`, which no caller passes, now selects Editor; the linked pages' controls
  target their page, which sits after its stack in the responder chain; the inlined completion blocks hold their page,
  which lives as long as the plugin. The harness gains a permanent check that Your Station's panel takes the Station
  section and gives it back (it fails when the section isn't lent): 1,357 checks. Proof, unchanged, changed, unchanged:
  the 85 observer registrations in order (both pairs too), 21 sheets with their parents, 189 `makeFirstResponder:` calls
  and the first responders after the welcome, `showSource`, `showIntegration:` for 17 ids, Add Profile and a refused
  save, the summary pills and the Station subtitle at every point, 84 responder chains (equal but for the page), the static
  selector check of the window and every page class, the key-view loops of every page and both section panels, search for
  936 words, `openGroup:` for 22 groups, the drags' 97 order callbacks, both section panels docked and undocked through
  open, close, reopen and Night Mode, and the view trees at 1,443 points: equal but for what also differs between the two
  unchanged runs; the pixels differ in exactly the 92 files the unchanged runs do. The suite: build clean with no
  warnings, `layer_check` passing with none listed, `lang_check` the baseline's 39 stale keys, `host_harness` 1,355 of
  1,357 (the two baseline failures), containment 106 of 106, the unopened-Map mode 90 of 90, `lang_layout` passing. After
  the merge the working tree is that worktree's tree, file for file, but for the docs; the lead then corrected three
  comments that named `SettingsPanel.mm` (`ADIFLint.mm`, `Services/Applications.h`, `Services/LocalDB.h`) and updated
  WINDOWING_ARCHITECTURE.md (10.1, 10.2, 10.4, G20, G27); the build after them clean. Snapshot `ae5dfab` (base19). H8's
  containment move waits on the owner's second trial (decision 6).

- **2026-11-18. The owner's second containment trial held, and decisions 6 to 12 were taken.** With
  `windowContainment=1`, in the build of the working tree after sp3b (installed 20:59), the owner checked
  VoiceOver by hand (light testing otherwise): it held. No crash report since the first trial's, and no
  "ADIF Lint: a clock" line from Nextpad++ (the three in the log that day are the harness's own check). The
  owner then decided 6 to 12 (WINDOWING_ARCHITECTURE.md, Decisions): 6, containment for every panel, in
  waves, then the setting and the overrides go; 7, `NSToolbar` for the console and Map windows (K); 8, Map
  Appearance into Settings as a page of its own, Map Display (J; it reverses decision 4); 9, Night Mode
  kept as the night-vision exception (J); 10, ⌥⌘G and ⇧⌥⌘G for Next Opportunity (J); 11, version 2 of the
  layout schema with the layout stencils, after a tested migration; 12, Liquid Glass for the Map's floating
  controls only (K). Not yet tried by hand: window restoration after a restart, `` ⌘` `` and Mission Control,
  Clocks after the console closes, and Night Mode under containment; each wave's harness checks take
  them up.

- **2026-11-18. Containment wave 1 integrated (cw1): Sync Activity and Operating Aids.** Before it, the lead ran the
  whole harness with `ADIFLINT_CONTAINMENT=1` at base19: 1,355 of 1,357, the two baseline failures only, so with Clocks
  contained every check already held. With containment on, each panel's content is now a view controller in an
  `ADIFPanelHost`, shown, hidden and asked through it; off, the code is today's. The three panels share
  `windowing::hostContent(window, content)` (`Windowing/PanelHost`): off, it sets the window's content view, the line each
  had, and returns nil; on, it returns the host, taking Sync Activity's `ADIFToolPane` as it is and giving a view (Clocks,
  Operating Aids) a plain view controller. `Console.mm`, `ADIFPanelHost` and the window host needed no change. Call sites:
  `shown()`, open and close of both through the host; Sync Activity's Close button (`onClosePressed`, which Escape presses)
  hides through the host, where the window's `performClose:` would leave the frame open; and its two refresh observers ask
  `shown()`, not `m.window.visible`, which is false while it is docked under containment, so its rows would have stopped
  refreshing while docked. The windows' close observers stay (the console posts `ADIFPanelShownChanged()` as it gives a
  contained panel back); the two walks of `NSApp.windows` already skip a window with no content view. A new CTest test,
  `host_harness_contained`, runs the whole harness with containment on; no check needed changing for either mode. The
  containment mode runs one function for the three panels (178 checks, from 106), new for each: Night Mode on its own,
  docked, and turned on before docking; its own window's frame after its frame closes and after the console closes; and
  Sync Activity's rows refreshing while docked and not while its frame is closed. With containment off the mode gives 163
  of 178: exactly G2's five per panel. Two temporary mutations confirmed the new checks bite (the old visibility guard
  fails the docked refresh; the host without its filter clearing fails Night Mode for all three, tinted twice). Proof
  (temporary probe): both panels dumped at every open, dock, undock, hide and close, in the full harness (twice a mode),
  the containment mode and the unopened-Map mode, compared by state: no noise within a mode, and between off and on only
  G2's differences (the own window holds the view controller; docked, it is hidden with no content; Operating Aids' view
  controller in the responder chain, where Sync Activity's pane already was), plus AppKit laying out a moved view at once
  rather than at the next pass, in hidden windows or zero-size views only. The full harness never docks Sync Activity; the
  containment mode does. The suite: build clean, `layer_check` with none listed, `lang_check` the baseline's 39 stale keys,
  `host_harness` and `host_harness_contained` 1,355 of 1,357 each (the two baseline failures), containment 178 of 178, the
  unopened-Map mode 90 of 90, `lang_layout` passing. After the merge the code is that worktree's, file for file (three docs
  others edited meanwhile aside).

- **2026-11-18. The owner tried wave 1 by hand,** with VoiceOver, in the build of the working tree after the merge
  (installed 23:30, `windowContainment=1`): Sync Activity and Operating Aids, docked. No crash report and nothing from the
  plugin in the system log. One finding, not containment's: after dismissing the suggestions shown, a new call brought
  none, and the natural-pause timing seemed to do nothing. Traced to how Operating Aids chooses suggestions (each natural
  pause chooses the same ones again, and Dismiss is for good, so they run out with no word why), the same with
  containment off; confirmed by calling `aids::suggest` directly, and logged in BACKLOG.md ("Make new suggestions new") for
  after the spike.

- **2026-11-19. Containment wave 2 integrated (cw2): the Static Map and QSO Details.** As wave 1's, through
  `windowing::hostContent`, with no change to the console, the host or CMake. Each module now keeps its view (both reached
  it as `window.contentView`, which a docked panel's window doesn't have under containment) and uses it in both modes: with
  containment off it is the same object `window.contentView` returned, docked or not. Each retitles through its host when it
  has one: on a language change `window.title` no longer reaches a docked frame (a hosted window's `setTitle:` skips the
  console), and the host's `title` does. QSO Details' `shown()` asks the host, so New QSO goes on working it out while it is
  docked. `host_harness_contained` first gave 1,343 of 1,357: eleven checks reached QSO Details through its window while it
  was docked (and one failed after them). Three harness helpers (`containedController`, `panelView`, `panelShown`) ask
  the panel and give exactly the window's answer when it isn't contained, and eight spots use them; none weakened. The
  containment mode runs its shared checks for the five panels (244, from 178; with containment off 219, exactly G2's five
  a panel), new for all five: retitled while docked, to German and back (the Panels menu, the window, the frame's title and
  its close tooltip); and the Static Map redrawn, and QSO Details worked out, while docked (and QSO Details not while its
  frame is closed). Three temporary mutations confirmed the checks bite. Proof (temporary probe, off against on, the full
  harness twice a mode): G2's differences only, the Static Map view's autoresizing mask (set by the host as the view goes
  into its window, with no visible effect), and AppKit laying a moved view out at once, in hidden windows only. Found, the
  same with containment off and on, and not fixed (see Follow-ups): wave 1's panels don't retitle on a language change;
  a frame's menu keeps the language it was made in; a tab behind keeps its old label. And one difference between the
  modes: Clocks, with the owner's six clocks, first opens 460 by 572 with containment off and 460 by 311 with it on, where
  the clocks fit; off, 261 points are empty below them, because `fitHeight()` measures the shelf before it has been laid
  out (on, the host lays it out as it goes into the window). For the owner to decide. macOS's clean-up of `/tmp` removed
  scratch files not opened for three days overnight, among them `spike-test.sh` (rewritten word for word by the agent),
  `integrate.py` (restored word for word by the lead) and the first patches (waves A and B). The suite: build clean,
  `layer_check` with none listed, `lang_check` the baseline's 39 stale keys, `host_harness` and `host_harness_contained`
  1,355 of 1,357 each (the two baseline failures), containment 244 of 244, the unopened-Map mode 90 of 90, `lang_layout`
  passing. After the merge the code is that worktree's, file for file.

- **2026-11-19. The owner's calls after wave 2, and the trail kept.** Clocks' fitted first height under containment is
  accepted as an intended difference (the off path's extra space is a known bug that goes with the setting). The spike's
  working files (the brief, plans, tasks, reports, patches, snapshot ids and scripts) are copied out of `/tmp` to
  `~/Desktop/WIP/ADIFLint-spike-trail/` (beside the repository, never committed; it has a README), and the agents work
  from it; worktrees and dumps stay in `/tmp`. Every snapshot, back to the 2026-11-13 baseline, is pinned in the
  repository as `refs/spike/...` (30 refs, local only: `git for-each-ref refs/spike`), recovered from the unreachable
  commits where the id files were gone, so waves A and B's lost patches can be regenerated (`git diff
  refs/spike/before-wave-a refs/spike/wave-a`).

- **2026-11-19. Containment wave 3 integrated (cw3): Activations & Spots and the Log Table.** Both give `hostContent`
  their `ADIFToolPane`; no change to the console, the host or CMake. Under containment these go through the host:
  `shown()`, open and close; the Close button (which Escape presses); Activations & Spots' 60-second refresh and
  `documentChanged()`; the Log Table's `tableVisible()` (which its `documentChanged()`, `showRecord()` and Bulk Edit's
  selection ask) and its column rebuild, which, asking the window, would have rebuilt the columns on every refresh while
  docked (the selection and sort lost, an edit ended); and Add Field's and Add Column's first-responder calls
  (`LogTableEditing.mm`), which went to the hidden window. Activations & Spots' final title goes through its host, so its
  view controller isn't left titled "Spots". `host_harness_contained` first gave 1,347 of 1,357 (eight checks reached
  the docked Log Table through its window); twelve harness spots now ask through the panel (five of them had passed only
  by skipping the docked Log Table), none weakened, and `dockedIn` is a file-scope helper. The containment mode runs for
  seven panels (313 checks, from 244; with containment off 278, exactly G2's five a panel), new: Activations & Spots
  refreshing while docked (its timer, fired through a harness-only capture of `NSTimer` while the panel opens, and a QSO
  logged) and not while its frame is closed; the Log Table's columns following the document while docked; its table
  taking the keyboard in the console's window and keeping the selection as a record arrives; the docked spreadsheet (a
  cell edited by typing, a record arriving mid-edit kept waiting, the edit written on Return); Add Field's box taking
  the keyboard and giving it back; Escape closing each docked pane's frame. Seven temporary mutations confirmed the
  checks bite. Proof (temporary probe, off against on, the full harness twice a mode, the tables' rows, columns,
  selection and sort dumped too): with each view laid out before it is dumped, no difference at all, in the containment
  mode or the full harness; the tool panes were already in their views' responder chains, so G2 changes nothing there.
  Found, the same with containment off and on, and not fixed: **an edit committed after a record arrives above it in the
  Log Table goes into the wrong record** (see Follow-ups); `logtable::window()` has no caller. The suite: build clean,
  `layer_check` with none listed, `lang_check` the baseline's 39 stale keys, `host_harness` and `host_harness_contained`
  1,355 of 1,357 each (the two baseline failures), and the containment mode, the unopened-Map mode and `lang_layout`
  passing (313 of 313 and 90 of 90 in the agent's runs). After the merge the tree is that worktree's, file for file.

- **2026-11-19. Containment wave 4 integrated (cw4): Spot Configuration and Your Station.** Their `ADIFSectionPanel`
  goes to `hostContent`; under containment `spotSourcesShown()`, `stationShown()`, open and both closes go through the
  host. The first change to the console: without containment a section panel gives Settings its controls back on its
  window's `NSWindowWillCloseNotification`, which the console posts for a docked frame; for a contained panel it
  posted none, so closing the frame or the console would have left Settings' Spots or Station section empty. Traced
  first, the console tells a docked window it closed in four places: `closeItem:` (the frame's close and Close, the
  frame menu's Empty, Hide in the Panels menu, Console Layout Options), `undockAll:YES` when it showed (the console
  closed, the panel in front or behind a tab), `assign:to:` (another panel chosen in the frame's menu) and
  `applyArrangement:` (a layout without it); moves that aren't closes (into the console, between frames, behind a tab,
  to a frame of its own) and `abandon` tell it nothing. The console now posts `ADIFPanelClosedInConsoleNotification`
  (`PanelHost.h`), the host its object, at exactly those four places and in the same order, through a three-line
  `closedHost:`; each section panel observes it on its host with the same block as its window's. It is G19's
  notification for leaving the console, named for closing because `abandon` tells neither. With containment off the
  console has no hosts and the new lines do nothing. `host_harness_contained` passed with no harness change (the full
  harness never docks these two). The containment mode runs for nine panels (416 checks, from 313; with containment
  off 371, exactly G2's five a panel), new: docked, the section's controls in the frame with Settings' "away" note, a
  field taking the console's keyboard and typing, Your Station's Save saving; the frame closed, the controls back in
  Settings and the note gone; and 16 checks a panel through every move and close (into the console, a tab, behind a
  tab with Show It, the console closed with it behind a tab, Start Logging, a frame of its own, another layout, Hide
  while docked, Open Panel, the frame's close, the frame's menu both ways, the console closed with both in frames).
  Five temporary mutations (each of the console's calls left out; shown, or opened, through the window) confirmed the
  checks bite. Proof (temporary probe, off against on, Settings' two sections dumped too): with each view and Settings
  laid out before it is dumped, no difference in the containment mode, and the same 22 states in the full harness; the
  responder chain is the same in both modes. Found, the same with containment off and on, and not fixed: each reopen
  of a section panel leaves another empty controls stack in its document (see Follow-ups). The suite: build clean, no
  warnings; `layer_check` with none listed, `lang_check` the baseline's 39 stale keys, `host_harness` and
  `host_harness_contained` 1,355 of 1,357 each, the containment mode 416 of 416, the unopened-Map mode 90 of 90 and
  `lang_layout` passing. After the merge the tree is that worktree's, file for file.

- **2026-11-19. Containment wave 5 integrated (cw5): New QSO.** Its content, built straight into its window's content
  view until now, is under containment a view of its own given to `hostContent`'s `NSView` overload; with containment
  off it is the window's content view as before, and `hostContent` isn't called. Under containment these go through
  the host: `show`, a new `hide` and `shown`, the Close button, `qsoVisible()` and `toggleNewQso()`; the clock's tick
  asks `shown`; the three first-responder calls (`focusField:`, `appendText:toField:` with its caret, and
  `logPressed:`'s commit of the field being edited) go to the window the content is in, the console's while docked;
  and the clock's timer stops on `ADIFPanelClosedInConsoleNotification` as on its window's closing. `setRows:` reaches
  the content through a kept `_root`: with containment off that is what `_window.contentView` answers (the window
  overrides answer with the docked content), so the off path is unchanged. The console's change, one line: Start
  Logging's check that New QSO opened (`openPreset:allowEmptyQso:`) asked only `[self windowOf:item].dockHost`, which
  a contained panel never has, so under containment every Start Logging gave the console up; it now takes a host the
  console has adopted too (`_hosts` holds only adopted hosts, so off it answers as before). `typingField`,
  `arrangeForStyle:` and `keyEquivalent:` needed no change. `host_harness_contained`: 33 lines in eight blocks and
  three helpers now ask New QSO through the panel, none weakened (four had passed under containment only by finding
  nothing in the docked New QSO); five clean-ups that ordered a docked New QSO out, which does nothing under
  containment, press its Close instead, and one more found by the dumps (the activation's window closed by title). The
  containment mode runs for ten panels (480 checks, from 416; with containment off 429: G2's five a panel and the
  caret below), new: logging docked with the button and with Return, the last field uncommitted; a note appended with
  the caret after it; Tab order; the clock through every move and close (wave 4's model); Start Logging, and the path
  that gives the console up on a document that isn't ADIF; Fields... while docked; a style rearranging the panels
  while a field is typed in. Ten temporary mutations in six builds, the three the task named among them, each failed
  its checks. Proof (temporary probe, off against on): beyond G2's, only the caret, AppKit laying out the hidden
  window at another moment, three spot boxes' frames in hidden grid rows, and noise also seen between two runs of one
  mode. **One difference a user will see, the setting's improvement (G2):** without containment, Operating Aids' Note
  into a docked New QSO leaves the whole field selected (its caret set in the hidden window's field editor), so the
  next key replaces the note; with containment the caret is after the note, as on its own. Found, the same in both
  modes, and not fixed: New QSO's own window takes its frame's width; the call field hasn't the keyboard after Start
  Logging; Start Logging given up hides the Map and Log Table that were on their own (see Follow-ups). Also found: the
  commit before logging isn't what keeps the typed value (`stringValue` reads the field editor while a field is
  edited); it ends the edit before the fields are cleared, which the new check watches. The suite: build clean, no
  warnings; `layer_check` with none listed, `lang_check` the baseline's 39 stale keys, `host_harness` and
  `host_harness_contained` 1,355 of 1,357 each, the containment mode 480 of 480, the unopened-Map mode 90 of 90 and
  `lang_layout` passing. After the merge the tree is that worktree's, file for file.

- **2026-11-19. The owner's calls before the last wave.** Map Appearance moves into Settings as the Map Display page
  (decision 8) before the Map's containment wave, an exception to Phase H's "nothing changes on screen", so that Map
  Appearance never needs containment: an agent (md1) writes the plan first (`MAP_DISPLAY_PLAN.md` in the trail), for
  the lead and the owner, and it is built after. The Log Table's wrong-record bug is fixed in the spike (ltfix), an
  exception to Phase H for the owner's data, with checks in both modes. Both start from base25 (9ded768), the plan
  alongside the fix.

- **2026-11-19. The Log Table fix integrated (ltfix): an edit goes into the record edited, or into none.** The trace:
  every edit reaches `tableEdit()` through the field editor's commands (Return, Enter, Tab, Shift-Tab) or the cell's
  action when editing ends (a click elsewhere, the keyboard going elsewhere, a selection made in code, the frame or
  the console closing, a layout or split moving the panel, a column removed under the edit). Both passed the row's
  index among the rows shown, read in `table.recs`, the rows given last; only the rows' keys survive a refresh. Before
  the fix the edit went into the record above (Return, Tab, a click, the search field, a selection in code, its frame
  closing), Sort put it into another, a deletion into the next, a twin into a third; Tab then went on editing in the
  wrong record. Also found and fixed, the same family: the log's fields changing under an edit (or the Log Table shown
  again after its window closed mid-edit) rebuilt the columns, AppKit ended the edit as its column went, an index out of
  range threw inside it, and the Log Table was left with only its # column. The fix (`UI/RecordsTable`,
  `Panels/LogTable/LogTableEditing.mm`, `adif::rowFollowed` and `adif::rowsFollowed` in `adif_tools`): a record is
  chosen by its place only when nothing changed (no rows waited, the log field for field as the table shows it), else by
  a key that names exactly one record before and after, refusing any key another begins or extends (so repeats, `K…`
  and `K…#2`, are never followed); anything else writes nothing, and the status line and VoiceOver say "Not written:
  the table changed while you typed “{value}”. Find its record and type it again." (one new key, translated in the
  five). Twins: written only if nothing changed while typed. Return and Tab go on from where the record is. A column
  rebuild first abandons the edit and reports it unwritten. Rows arriving mid-edit still wait. The same following
  corrects Bulk Edit Selected... and the row menu's actions while rows wait (same mechanism). At review the lead found
  following every shown row (the count, on every refresh while rows wait) O(n²): 0.7 s a refresh at 10,000 records,
  6.6 s at 30,000; sent back, it is now one sorted pass, 15 ms at 30,000 and 62 ms at 100,000, with `adif_tests`
  comparing it with the one-row function on 50,438 generated rows (none differ). Mutants: the old lookup by index (8
  checks fail), twins and navigation and selection not followed (4, and the core check), no check against the log as it
  is now (1), no abandoning on a column rebuild (4, the table broken), the batch's prefix refusal dropped (the core
  check). Not fixed, found (see Follow-ups): Remove FIELD from Every Record across a column rebuild; Bulk Edit and the
  row actions just after a change; two selection slips while rows wait. The suite: build clean, no warnings;
  `layer_check` with none listed, `lang_check` the baseline's 39 stale keys, `host_harness` and `host_harness_contained`
  1,370 of 1,372 each, the containment mode 494 of 494 (443 with containment off: the 51 known), the unopened-Map mode
  90 of 90, `lang_layout` passing, `adif_tests` and `fuzz_smoke` passing. After the merge the tree is that worktree's,
  file for file.

- **2026-11-19. The Map Display plan (md1), and the owner's answers.** `MAP_DISPLAY_PLAN.md` in the trail: an inventory
  of Map Appearance (8 cards, 32 controls, the keys each writes, every way it opens), the page, the button, layouts,
  identifiers, words, the harness check by check, what it leaves for wave 6, and the steps. Nothing changed; it ran the
  harness once with snapshots, read Apple's own translations on this Mac and measured the sidebar's titles. The move is
  one agent's one change (the panel table, `knownPanels()`, `kDockMapStyle` and the harness's panel loop must change
  together): a page `ADIFMapDisplayPage` after Map, built last; a small `Services/MapDisplay` both sides share (they may
  not import each other), with one notification posted both ways; the button keeps `map.style.open` and opens Settings
  at the page; `kDockMapStyle` and the panel entry go, `mapstyle` stays reserved and a saved layout naming it reads
  without it, at version 1 (none of the 13 built-in layouts, and none of the owner's saved ones, holds it). It found the
  harness's helper reopens Map Appearance before each check, which would hide a broken live update from the Map back
  to it: a new check holds the page open. The owner's answers: moved as it is, then Settings' own look as step 2; the
  five names proposed (Kartenanzeige, Vista del mapa, Affichage de la carte, マップ表示, 지도 표시; Spanish
  "Visualización del mapa" left out, a point short of the sidebar's edge); the Panels item's command identifier retired
  and reserved; a Night Mode line under the palette. The lead's calls: the Appearance button stays as decision 8 says
  (the HIG row notes why); Settings opens where it was, not beside the Map; the page remembered and the window titled by
  it stay with Phase J; distance rings keep their exact rule (unavailable until the Map has a home). Step 1 (md2)
  starts from base26.

- **2026-11-19. Map Display, step 1, integrated (md2): Map Appearance is Settings' Map Display page.** Built as
  `MAP_DISPLAY_PLAN.md` section 10, step 1, with the owner's answers. `Settings/Pages/MapDisplayPage` holds Map
  Appearance's 8 cards, Reset and the open groups' memory (`mapStyleGroupsOpen`), moved as they were (Settings' own look
  is step 2): the 13th page, after Map, built last so the other pages' observers register as before. `Services/MapDisplay`
  holds what both sides need (the palette titles; `flag`, `number`, `saveFlag`, `splitSetting`, `spotterStyleFallback`)
  and `ADIFMapDisplayChangedNotification`: a page control writes its key and posts the kind of change (a box, a popup or
  Reset, since a popup and Reset run the Map's calls in different orders); the Map runs exactly today's calls, and
  `fillStyle()` posts back with no change, so the page shows itself again once; neither side writes on a post. The
  Map's button is "Map Display..." with a new tooltip, `map.style.open` and `paintpalette` as they were, and calls
  `openSettings(-7)`: Settings made if need be, where it was, at the page, the keyboard on its first control, without
  `refresh`'s rebuilding of the account and profile cards (from the click to the page drawn: 1,103 ms cold, with the 13
  pages made; 15 ms median warm). Gone: `MapAppearance.mm`, the panel table's entry, `kDockMapStyle` (dock items 8 to 12
  are 7 to 11 now: searched, never stored, put in an identifier, compared with a literal or used to index a stored list;
  `layoutItemsV3` and the nine legacy presets have the core's own numbers, pinned by a new core check), the Panels item
  (its identifier `org.nextpad.adiflint.panels.mapstyle` reserved, with a comment in `Windowing/Panels.mm`) and the
  VISIBLE PANELS item. `mapstyle` is out of `knownPanels()` and reserved in `adif_layout.h`: a saved layout naming it
  reads without it, at version 1. The Night Mode line shows under the palette only while Night Mode is on, live. Words:
  the 8 old keys renamed in place, 10 new ones drafted in the five tables with the owner's names. Where the plan was
  wrong, the code was followed (`md2-report.md`, section 12): the availability rules read the four keys `savedStyle()`
  reads, since Settings can't import the Map; `splitSetting` and `findView` (a 6-line copy) had to come too; another
  panel's closed place can still name `mapstyle` as its neighbour (`adif_layout.cpp:556-557`), harmless, that panel
  reopening at the end of the top row; VoiceOver reads the button as AppKit's "Paint palette" (as it did before); and
  no window is ever key in the harness, nor is the window server's order steady (N2 and N4 failed once on it while the
  Mac was in use), so they check that the click asks for Settings in front as the key window (a pass-through swizzle)
  and print the order. Proof against two runs of base26: the look's 32 keys identical at every point; the Map's 60
  pictures equal but for the sun drawn at the run's own time, once settled (unsettled, three caught the list's count
  refreshed 1/6 s later); 43 of 43 page controls make the same calls in the same order, then one page refresh; Settings'
  12 old pages identical but for the sidebar's new row (QSO Data, POTA and Spot Sources 38 points lower) and one label
  wrapping on the run's random temporary folder name; the console's 13 layouts' frames identical, their menus differing
  only as planned; the observers in today's order, the page's three last; all 25 "Settings..." visits land where they
  did. Mutants: the Map not observing (8 checks fail), `fillStyle()` not posting (N7), `-7` not selecting the page (30,
  and the containment mode's N2), `knownPanels()` keeping `mapstyle` (7 core checks), the Night line never shown (N7
  and the Night Mode check). The suite: build clean, no warnings; `layer_check` with none listed; `lang_check` the
  baseline's 39 stale keys (the lead compared them again); `host_harness` and `host_harness_contained` 1,379 of 1,381
  each (the two known); the containment mode 498 of 498; the unopened-Map mode 92 of 92; `lang_layout` passing in five
  languages, with a new check that each sidebar title fits (N11), which passed on the unchanged tree first; `adif_tests`
  2,031 of 2,031. After the merge the tree is that worktree's, file for file. The owner's by-hand list: `md2-report.md`,
  section 16 (VoiceOver on the button and the Night line, full screen, the docked Map's button, the first open's speed,
  the five translations; German "Einstellungen" names both Settings and Preferences, so the Night line's
  "(Einstellungen)" may want "Voreinstellungen").

- **2026-11-19. The owner's direction: consistency over preservation (see Ground rules).** Asked about step 2's
  rename of the page's identifiers to `settings.mapdisplay.*`, the owner wants it, and more generally: rename, update
  and realign the old panels' and windows' internals to coding best practice and design principles, rework included,
  where it presents better to the user. md3 (Map Display, step 2: Settings' own look) started from base27 with the
  rename; its scope was widened while it was early to the page's and `Services/MapDisplay`'s internal names (no "Style
  Options", "Map Appearance" or look-as-"style" left there) and the Map's button identifier (`map.style.open` →
  `map.display.open`). The Map's own look vocabulary (`applyStyle`, `fillStyle`, `savedStyle`, `ADIFMapStyle`) and the
  rest of section 10.1's leftovers wait for H6b, a second vocabulary pass by script after wave 6 and the clean-up, so
  that nothing about to be deleted is renamed first; md3 lists what it meets as H6b's input. Phase J's scope widens to
  realign each panel's and window's presentation with HIG and Settings' design. Order now: md3, wave 6 (the Map's
  containment), the clean-up (the setting, the window overrides, the console's lines), H6b, then J.

- **2026-11-19. The owner's goal, and two steps added.** The goal: a world-class, cutting-edge ADIF plugin for
  logging and operating, with features rich enough to push what a logging application can do. Creativity is core to its
  design: the Interactive Map is the best example of what it can hold, Elmer (Operating Aids, the operating coach)
  another. The spike is the firm foundation that makes delivering such features easier, and the owner will keep
  pushing the limits. Two steps follow, both the owner's. **H8m, the Map's structure:** `cmdMap()` (about 1,640 lines)
  split into parts new Map features plug into, with the Map's 86 unnamed helpers made file-private, after wave 6 and
  the clean-up so that it splits one hosting path, and before H6b, naming its new parts in the vocabulary from the
  start. **The foundation's proof,** last before Exit: Elmer and an Interactive Map feature built on the new base, each
  counting the places it touched against WINDOWING_ARCHITECTURE.md 10.6; anything beyond a table entry and a view
  controller is recorded and paid off. Order now: md3, wave 6, the clean-up, H8m, H6b, J, K, the proof.

- **2026-11-19. The rest of the spike reviewed against the owner's goal; all of it adopted.** The windowing work is sound
  and nearly done, but the foundation ambitious features stand on needs more than windowing. Found (WINDOWING_ARCHITECTURE.md,
  G32 to G35): every write to the log is applied by position with no check that the log is still the version it was
  worked out from (`ADIFLint.mm:618-622`), so the two data-at-risk bugs left after ltfix are one family with any future
  writer; settings are declared nowhere, at least 127 keys read by name where used and `mapPaths`' default written in five
  files (md2 had to copy defaults); the Map draws everything in one `drawRect` on any change, a layer named in 8 files;
  the suite has never been green (two harness checks always fail, one reading the owner's clipboard; `lang_check` always
  fails on 39 stale keys), and `host_harness.mm` is 13,294 lines, nearly all one `main()`. Some of Phase I is foundation,
  not tuning (G13, G16, G17, G20); J's toolbar and K's `NSToolbar` would build the toolbar twice. The owner adopted every
  recommendation: **H9** a green suite split by surface (moved first by the lead, so every later step is checked green
  and writes its tests in the split harness; not before wave 6 and the clean-up, which rewrite much of the harness);
  **H10** one checked way to write to the log, with the two bugs fixed on it; **H11** the settings registry; **H8m**
  widened to the Map's layers; **H12** the contracts from I; the **“Elmer” Operating Aids** rename (the owner's name,
  2026-11-19) after H6b as the foundation's first check; J and K's toolbar built once. Order now: md3, wave 6, the
  clean-up, H9, H10, H11, H8m, H12, H6b, the “Elmer” rename, J and K, the proof.

- **2026-11-19. Map Display, step 2, integrated (md3): the page in Settings' own look.** Built as `MAP_DISPLAY_PLAN.md`
  section 10, step 2, with md2's notes and the renaming the owner's direction widened. The page is eight Settings groups
  (`sectionGroup`, each registered), always open, each heading's pill its popups' choices joined by " · "; the 17 popups
  in `field()` rows at Settings' 260 points; the 14 checkboxes mini switches in `toggleRow()`s, each named for VoiceOver;
  a row's name dimmed with its control; the Night line under the palette while Night Mode is on; Reset to Defaults at the
  page's foot, after a rule (no page had a page-wide action to follow). Each control writes its key and posts its kind of
  change as in step 1, and the Map runs the same calls. `mapStyleGroupsOpen` is reserved: never read or written, an ini
  that has it keeps it. Renamed, each use searched in base27 (nothing reads them by prefix, nothing stores them, Settings'
  search matches text): `map.style.<name>` and `map.stylegroup.<g>` → `settings.mapdisplay.<name>` and `.<g>`, the
  Map's button `map.style.open` → `map.display.open`; in the code `StyleChoice` → `DisplayChoice`, `showStyle` →
  `fillDisplay`, `syncStyleControls` → `fillChoices`, `changed:` → `choiceChanged:`, `kBox` → `kSwitch`,
  `spotterStyleFallback` → `spottersFallback` and others (`md3-report.md`, section 3); the Map's own names wait for H6b,
  which takes md3's list of the old vocabulary (`md3/old-vocabulary.txt` in the trail). No settings key changed and no
  word key added; the Shape popup's first item didn't fit 260 points in German, Spanish and French (`lang_layout` failed
  on exactly those three), so those drafts are shorter. Proof against two runs of base27: the ini's look keys at each
  step, each of the 43 actions' Map calls in order with one page refresh, the sidebar and the other 12 pages, the visits,
  observers and console layouts identical; of the Map's 60 settled pictures, every difference is something drawn at the
  run's own time. Six mutants (a switch that doesn't post, one that writes the inverse, summaries one change behind,
  `mapStyleGroupsOpen` written at a visit or at a search, the Night line never shown) each fail their checks. Found:
  Settings' search skips a toggle row's name, which wraps, so Editor's switch rows can't be found by name, and
  `toggleRow()` gives its switch no VoiceOver name (Follow-ups). In the harness, recalculating a window's key-view loop
  changes what it does when shown again (its first field goes into editing); N5 puts the links back. Suite: `host_harness`
  and `host_harness_contained` 1,384 of 1,386 (the two baseline failures), containment 499 of 499, unopened Map 93 of 93,
  `adif_tests` 2,031, `lang_check` the same 39 stale keys, `lang_layout` clean. The owner's by-hand list (VoiceOver, Tab
  order with Keyboard navigation on, a narrow window, the shortened drafts): `md3-report.md`, section 13. Snapshot
  base28. Wave 6, the Map's containment, next.

- **2026-11-20. Containment wave 6 integrated (cw6): the Interactive Map, the last panel.** Its content, built straight
  into its window's content view until now, is under containment a view of its own given to `hostContent`'s `NSView`
  overload before anything is built into it (as New QSO's); with containment off `hostContent` isn't called and every
  line runs as before, in the same order. `mapShown()` asks the host, and so does every "is it shown" guard (the sun's
  minute, the spot feeds' gate, space weather and beacons, `showRecord`, `shownArea`, `documentChanged`); `closeMap()`
  hides and `cmdMap()` shows through it; four helpers in `Map.mm`, each the host's way or else today's line:
  `setMapTitle` (the title follows the document and the language, so a docked Map's frame says "— the log"),
  `makeFirstResponder` (⌘F's Find field, the list's grid field, the map as it opens: in the window the content is in),
  `contentWindow`, and `announce` (VoiceOver's announcements, Next Opportunity and a style chosen or saved, posted on
  the window the content is in, the console's while docked; by hand, Follow-ups). The close observer (the spot feeds,
  space weather and the beacons' timer stopped) also observes `ADIFPanelClosedInConsoleNotification`. `mapWindow()` had
  no caller: removed. Each of the 36 `mw.window` lines at base28 is accounted for (`cw6-report.md`, section 3): the
  seven "made yet" tests, the window's making, its centring and its shortcut block stay; so do the two `layoutIfNeeded`
  lines, measured to lay out none of the docked Map in either mode (the console does), so that moving them would have
  changed both modes (H8m, Follow-ups). The console needed no change. The task was wrong in five places, each followed
  as the code is: those layout lines; `windowOf:` has nine callers, not seven, `frameToggled:`'s dead in both modes; the
  harness's `captureTimers` never saw `scheduledTimer…`'s timers (the Map's, the feeds', NOAA SWPC's), now kept in a
  second list; the Map's title follows the language too (the shared retitle check takes the rest of a title as its
  frame's); the containment mode has no map spots, so ⌘G and ⌘↩ are by hand. `host_harness_contained` gave 1,360
  before the harness changes (ten checks reached the docked Map through its window, fourteen failed by knock-on);
  fourteen places now ask through the panel, three checks that could pass by finding nothing have a positive half,
  none weakened, and `showPanel` asks the panel (the dumps found the Static Map's spot picture skipped, and the Static
  Map left docked, under containment). The containment mode, 566 checks (from 499): the Map's first open docked by
  Start Logging (its dividers restored; its list at its height again when the Log Table's frame closes), the shared
  panel checks, its feeds, space weather and beacons through every move and close (14 checks), the keyboard and its
  shortcuts docked, New QSO's QSO chosen on the docked Map, Map Detail's area, and all 11 panels in the console with
  no window docked (`windowOf:` asked 1,092 times, a window never; without containment 3,041 of 3,179). Six mutant
  builds, nine mutations (the feeds' gate, the close observer, the title, the keyboard, `mapShown()`, the close), each
  failed its checks. Proof (temporary probe, off against on: 124 and 73 labelled dumps, settled pictures): beyond G2's,
  one difference a user will see, **the setting's improvement (G2), accepted by the lead as wave 5's caret was:**
  without containment the console closing gives the Map back with its list at no height and then at the default 230,
  losing the height you left (from the code, its saved `mapListHeight` too); with containment it keeps it. Everything
  else the same: the view tree and values, the first responder and key view loop docked, its own window's frame,
  least size and full screen. Found, the same in both modes, and not fixed: Start Logging's Map ends at 28.15 W, not
  the Home View's longitude; Settings → Map Detail's "The area shown on the Map" goes stale; after Start Logging is
  given up the hidden Map's feeds keep running (Follow-ups). Suite: build clean, no warnings; `layer_check` with none
  listed; `lang_check` the same 39 stale keys; `host_harness` 1,381 of 1,384 in the suite run, the two baseline
  failures and one timing failure, "WWFF spots: 3 rows" (Activations & Spots' fixture not in its table within 2 s;
  base28's code, containment off), not repeated when the agent ran it again alone (1,384 of 1,386) nor in the lead's
  own run (1,384 of 1,386); `host_harness_contained` 1,384 of 1,386; containment 566 of 566 (507 with
  `ADIFLINT_CONTAINMENT=0`, every failure G2's); unopened Map 93 of 93; `adif_tests` and the rest passing;
  `lang_layout` clean. After the merge the tree is that worktree's, file for file. The owner's by-hand list:
  `cw6-report.md`, section 7. Snapshot base29. Every panel has a host: the clean-up next.

- **2026-11-20. The clean-up after containment integrated (cu1): containment the only path, and Settings' switch rows.**
  Decision 6's last step. `windowing::containment()`, its read of `windowContainment` and `ADIFLINT_CONTAINMENT` are
  gone; `hostContent` always gives a host, and every panel shows, hides, asks and retitles through it, its "made and
  shown" tests asking the host alone (none before the panel is first made). `windowContainment` is never read or
  written: an ini that has it keeps the line as it was (a new check, seeded with `windowContainment=0`).
  `ADIF_DOCKABLE_WINDOW` is `ADIF_WINDOW_HOST`: 10 of its 12 methods, `dockHost` and `hosted` gone; its theming as it
  shows and the Map's shortcuts (`performKeyEquivalent:`) kept. `dockItem` is still needed (the panel host finds its
  panel by it, and the harness its windows): it is `ADIFWindowHost`'s `panelItem`, and `UI/Dockable.h` is gone. The
  console's borrowing code went (`console::show`, `hide`, `visible`, `content` and `retitle` for a window; `dock:`,
  `contentOf:`, `hide:closing:`, `retitle:`; `windowOf:`, its window table and its nine callers' window branches,
  `frameToggled:`'s dead one included); `undock:` is folded into `disown:`, and `undockAll:` is `disownAll:`; its four
  posts of `NSWindowWillCloseNotification` went, each `closedHost:` beside them kept (G19). Night Mode's `docked()` and
  Clocks' `dockHost` test went: under containment both always answered no, so Night Mode still tints each panel once
  (the shared checks, and a mutant). Each removal is base29's "on" branch, in the same order. In `src`, 497 lines
  removed and 232 added (the clean-up alone net −272); 22 files smaller, 6 the same size (comments). Wave 6's list was
  wrong or short in eight places (`cu1-report.md`, section 2): the macro had 12 methods, not eleven; only New QSO and
  the Map had an `if (containment())` block; `MapWindow.mm:1698` and `NewQso.mm:58` weren't listed; `dockItem` is
  still needed, with the harness's two uses of it; `SyncActivity.mm:245` isn't the off path; and the abandon check's
  count of window closings is kept, against the list, since it still catches a panel's own window really closing.
  The names the step left are listed for H6b (Follow-ups). **Settings' switch rows:** `toggleRow()` names its switch
  for VoiceOver with the row's name, and search reads a toggle row's name however it wraps (it knows the names
  `toggleRow()` made) and still skips explanations; Map Display dropped its own labels and one-line names, kept for
  search only (md3), and its names keep their tooltips, the old checkboxes' explanations. The search dump of every
  setting's text on every page, base29 against the change: only Editor's seven rows differ, now found. Map Display's
  and Editor's pages are pixel for pixel the same in English; `lang_layout` covers the five languages. Tests:
  `host_harness_contained` is gone; the harness lost `countWindowOf` and every `dockHost` test; G2's checks stay as
  plain checks; none weakened (each change with its reason, `cu1-report.md`, section 4). Six mutations in three
  builds (the old key honoured; the key dropped from the ini; `toggleRow()` unlabelled; search skipping a wrapping
  name; Night Mode tinting a docked panel twice; a frame's menu without `closedHost:`) each failed their checks.
  Proof (temporary probe, all 11 panels and the console): against base29 with containment on, the dumps, the check
  messages and the settled pictures the same but for what the run's own time draws and the noise between two runs of
  the change (the same 89 full-harness pictures differ in both comparisons; the lead looked at two of those left after
  masking: a time stamp, and the sun's angle and a time). Against base29 off: G2, Clocks' first height, New QSO's
  caret, the Map's list height, and one more of the same kind, **accepted by the lead as the Map's list height was:**
  with containment off, New QSO's hidden own window came back 30 points taller after the console closed with the Map
  in its frame (Follow-ups). Found, the same in both trees, not fixed: the Map's "Today" line says "the last at 08::5"
  for 08:55 (Follow-ups). Suite: build clean, no warnings; 14 tests; `host_harness` 1,387 of 1,389 (three new
  switch-row checks; the two baseline failures only); containment 566 of 566 (`windowOf:`'s count out, the old ini's
  check in); unopened Map 93 of 93; `adif_tests` 2,031; `lang_check` the same 39 stale keys; `lang_layout` clean;
  `layer_check` with none listed. After the merge the tree is that worktree's, file for file. The owner's by-hand
  list: `cu1-report.md`, section 9. Snapshot base30. H8 is done; H9 next.
- **2026-11-20. The owner's call on Map Display's Shape popup.** Its first item becomes "By layer", the shapes in the
  popup's tooltip (Follow-ups, Map Display's open choices): as built, English had 4 points to spare of the popup's 260
  and French 2, and the shortened translations read less naturally. md4 makes it, after h9a: an exception to Phase H for
  the owner. Then Reset to Defaults moves to the foot's trailing edge, in md4 too, and the dimmed names stay as built.
- **2026-11-20. The suite green, H9's first half, integrated (h9a): the clipboard in one place, the waits on their
  conditions, `lang_check` clean.** `Foundation/Clipboard.{h,mm}`'s `clipboard::pasteboard()` is the one place the
  plugin reaches the clipboard: the general pasteboard, or the one `ADIFLINT_TEST_PASTEBOARD` names (Copy Map's seam
  folded in). Its 14 calls in 8 files go through it (the Log Table's copy and paste, the records table's Paste and ⌘V,
  Summary, Uploads' Copy ADIF, Sync Activity's Copy as ADIF, Copy Map): outside the tests the same calls on the same
  pasteboard. The harness makes its own pasteboard before the plugin loads and reads and seeds only that one; a new
  check in each mode asks that the general pasteboard's change count be the same at the end as at the start (a copy
  made in another app during a run fails it). Timing: one `waitUntil(condition, 15 s)`, with `queuedAfter` and
  `documentFollowed` on it, replaces 38 polling loops and follows 27 fixed waits, each fixed wait kept so a run at
  normal speed does what it did; found by reading and by runs about 3× slower; one missing wait added (Bulk Edit after
  Apply). WWFF's failure had a second cause: the step before it waited for rows already there, so the switch met a
  fetch in flight (a product race, Follow-ups). HRDLog On Air needs no seam: the harness posts it once, so the line
  always shows at the least-size checks, and nothing is cut off in the 13 layouts. The window-order checks assert what
  the plugin asked for, not what the window server shows: unchanged. `lang_layout`'s one clipping (2026-11-07) didn't
  come back. `lang_check`: the 39 stale keys pruned (195 lines, deletions only, each saved first in
  `h9a/pruned-keys.json`). The two baseline failures don't depend on the Mac: both check a design the code never had
  (Follow-ups, the owner's call). Operating Aids' scripts have Dismiss and no Copy, and Prompt Style has List, Cards
  (message bubbles) and Minimal, no Status Display, where the guide, the changelog, the guide's picture and the checks
  have Copy and a Status Display; the last commit before the spike (b37101c) is the same. The Copy check now also asks
  for the link, and on the run's empty pasteboard it can't print the owner's clipboard. Checks changed, none asking
  less: the Copy check, the Log Table's copy and two pastes, Copy Map (each on the run's pasteboard). Before, base30:
  `host_harness` three times 1,387 of 1,389, only the two. Mutations: the general pasteboard in the tests, the script
  without its last line, WWFF's rows never arriving (the check fails at the limit and the run goes on), the least size
  40 points smaller: each failed. A pruned key used again is not caught (`lang_check` counts it untranslated:
  Follow-ups). The messages against base30 in each mode: the same but for the new check and four texts the clock or
  the timing writes. Suite, three runs: 13 of 14 each; `host_harness` 1,388 of 1,390 (Copy and Prompt Style only),
  containment 567 of 567, unopened Map 94 of 94, `adif_tests` 2,031, `lang_check` and `lang_layout` clean,
  `layer_check` with none listed; build clean, no warnings. After the merge the tree is the worktree's, file for file.
  The owner's by-hand list: `h9a-report.md`, section 12. Snapshot base31. Next md4, then h9b.
- **2026-11-20. The owner's call on Operating Aids: the guide is right, not the code.** h9a found that the two checks
  failing since 2026-11-06 describe what the guide does (a Copy link on each script; Prompt Style's Cards a card a line
  and a Status Display), which the code never had. aids1 builds the guide's design after md4, before h9b, so H9b's
  split starts from a suite of 14 of 14 (Follow-ups).
- **2026-11-20. Map Display's Shape popup and Reset to Defaults, integrated (md4).** The owner's two exceptions to
  Phase H, from Map Display's open choices. The Shape popup's first item is "By layer" (de "Nach Ebene", es "Por
  capa", fr "Par couche", ja "レイヤー別", ko "레이어별"), and the popup has a tooltip in five languages that names each
  layer's shape as the Map draws it: "By layer: DXCC entities as dots, POTA parks (at the QSO's grid) as triangles, the
  other programs (WWFF, SOTA, IOTA and the rest) as diamonds. With All squares, contacts shown as dots are squares too".
  The parenthesis is the legend's own words: a park the POTA parks layer places itself is a badge, not a triangle. The
  second sentence is md4's finding that `marker:at:size:` overrides marker kinds 0 to 2, contacts' dots among them.
  The widest item now needs 177.5 points (Spanish) of the popup's 260, where md3's shortened item needed up to 258.
  The Markers heading reads "Medium · By layer · Pins". Reset to Defaults sits at the foot's trailing edge,
  `pinnedRight` on its row, flush with the groups' cards (740 at Settings' least width, 758). It is aligned with the
  cards rather than the controls' column 14 points in: its leading place was flush with the cards' left border, and
  the headings' summaries end at the same edge. The row's height, gap and narrowest-width behaviour are unchanged.
  The old key was pruned in five languages, saved first (`md4/pruned-keys.json`). Two checks were added: the Shape
  popup's items, tooltip, heading and its writes of 1, 2 and 0 to `mapMarkerShape`; and Reset's place at both
  widths. `host_harness` is 1,390 of 1,392, failing only Copy and Prompt Style. The pictures were compared in six
  languages at three widths, 54 per tree: every differing pixel is inside Reset's row, the Shape popup or the Markers
  heading. The messages differ only by the new checks, the three that quote the Markers summary, and h9a's three
  timing messages. Mutants: the old title, a nil tooltip and Reset at the leading edge each fail. A German
  "By layer" removed fails nothing; that is a follow-up for H9b (below). After the merge the tree is the worktree's,
  file for file. The owner's by-hand list: `md4-report.md`, section 13. Snapshot base32. Next aids1.
- **2026-11-20. "All squares" translated as a shape (tr1, the owner's, the lead's own).** The owner asked for md4's
  finding to be fixed now. Map Display's Shape choice "All squares" (the markers' shape) used each table's word for
  Maidenhead squares ("Grid squares:" is "Locator-Felder:", "Cuadrículas:", "グリッドスクエア:", "그리드 스퀘어:").
  It now follows each table's own "All circles": de "Alle Kreise" → "Alle Quadrate", es "Todos los círculos" →
  "Todos los cuadrados", ja "すべての円" → "すべての四角形", ko "모든 원" → "모든 사각형". French "Tous les carrés" was
  right. The Shape popup's tooltip quotes the item, so its quote changes with it in the four tables. That is eight lines,
  each table's other entries byte for byte the same; the old values are saved in `tr1/old-values.json`. The widths
  were measured with md3's `measure.m`, which reproduces md4's figures for the old items, against the popup's 260
  points: de 112.0 → 130.0, es 177.5 → 173.0, ja 137.5 → 126.5, ko 107.5 → 107.5. `lang_check`: 3,280 of 4,102 in
  each table, 0 problems. No source line or check changed (the Shape check reads English only). `lang_layout`, which
  needs the GUI, runs at aids1's merge, as aids1 holds the GUI until then. Made in the main tree while aids1 ran from
  base32; `integrate.py`'s dry run checks its patch against these lines. Snapshot base33.
- **2026-11-20. The owner's direction: comments and documentation, the review's last part.** Every screen
  file, and then the rest, documented so that a developer understands the code quickly and can find issues: a
  top-of-file block of key facts, not an essay; comments that say what the logic does and, where it isn't plain,
  why; general open-source practice and Apple's tooling, with Linux ahead for the core. Counted at base33:
  - Of `Panels/`' 57 files, 5 open with no comment and 7 with a block of three lines or more.
  - None of `Settings/`' 38 files has a block of three lines.
  - Sections are marked by 253 `// ── Title ──` banners, which no tool reads, and 8 `#pragma mark` lines.

  The standard is CONTRIBUTING.md's "Comments and documentation" (2026-11-20), from these sources:
  - Apple, "Editing source files in Xcode" (2026): `#pragma mark` is Objective-C's form.
  - The GCC 15.2 manual, Darwin Pragmas and `-Wunknown-pragmas`: GCC accepts `#pragma mark` only on Darwin, so
    the core uses `// MARK:`.
  - Doxygen's manual (current): `///` and `/** */` blocks in C, C++ and Objective-C.
  - Apple, "New Features in Xcode 5" (2013, archived 2017), and WWDC22 session 110368: Quick Help shows
    documentation comments in Objective-C and C.
  - The Clang Users Manual: Doxygen comments are attached to declarations; `-Wdocumentation` is off by default.
  - "Software Architecture with C++" (2025): interface documentation in headers, none in the implementation.
  - "Clean Code Cookbook" (2023), 8.2: keep comments for design decisions.

  DocC is not used: Build Documentation needs an Xcode target, and an Apple engineer said in 2022 that
  Objective-C++ is unsupported. Two points are unverified and get a by-hand check when the pass starts: whether
  Xcode's jump bar shows `// MARK:` in a `.cpp`, and whether Quick Help shows C++ declarations. The owner chose
  the licence line the same day, `SPDX-License-Identifier: GPL-3.0-or-later` (lic1, below). Open for the owner:
  whether files carry a copyright line. From now
  on each step's new code follows the standard (SPIKE_BRIEF.md, rules 3 and 8); moved code keeps its comments
  for the pass.
- **2026-11-20. The licence: GPL v3 or later (lic1, the owner's, the lead's own).** The owner chose
  `GPL-3.0-or-later`, "GNU General Public License v3.0 or later" in the SPDX License List (3.29.0, 2026-09-16, read
  2026-11-20). LICENSE is unchanged: the GPL's text is the same either way and may not be altered; "or later" is said
  in the notices, in the words of its "How to Apply These Terms" (LICENSE :623). Changed:
  - The About box's sentence, "Free software under the GNU GPL v3 or later." (`ADIFLint.mm`, one source line, and
    one entry in each of the five tables: de "v3 oder später", es "v3 o posterior", fr "v3 ou ultérieure", ja
    "v3 以降", ko "v3 이상"; the old entries saved in `lic1/old-values.json`). The owner's exception to Phase H.
  - README: the badge, the introduction and "Licence and credits", which now gives the notice's words.
  - CONTRIBUTING: contributions are under the same licence, and each file's top starts with the SPDX line.
  - The changelog's Unreleased, Changed.

  The SPDX lines go into the files with the documentation pass, not now: a line at the top of every file would
  touch every file the steps still to come change. New files carry it from now (SPIKE_BRIEF.md, rule 3).
  `third_party/` keeps its own (the Nextpad++ header is GPL-3.0). Git shows one author. Snapshot base34.
- **2026-11-20. Operating Aids as the guide describes them (aids1, the owner's).** The owner's exception to Phase H:
  what the guide, the changelog, the guide's picture and two checks describe, and the code never had. Built (report
  `aids1-report.md`; pictures in `aids1/pictures/`):
  - **Copy** on each script, before its Dismiss (`aids.copy.N`): the script as the row shows it, a {VARIABLE} with no
    value as it stands, as plain text on `clipboard::pasteboard()`. VoiceOver: "Copy: Answer a CQ". The aids have no
    status line, so the clipboard is all that changes.
  - **Prompt Style's layouts** List, Cards and Status Display. Cards: a card a line (`ADIFAidCard`, the colour at 8%,
    its border at 22%), the groups' headings between them; the message bubbles (`ADIFAidBubble`) and Minimal are gone.
    Status Display: the clocks' dark block round the aids, drawn in `ADIFAidsView`'s `drawRect:` so snapshots have it,
    Dark Aqua inside so it is the same in light and dark; Night Mode's red filter tints it as the clocks.
  - **The status display's palette in one place**, `UI/Theme` (`theme::kStatusDisplayColours`, `statusDisplayColours`,
    `statusDisplayLitIn`), the Clocks' values moved there unchanged; the Clocks and the aids both use it, and the aids'
    own copies of the clocks' colours are gone. `layer_check` with no listed exception.
  - `aidsLayout` (key unchanged) holds "list", "cards" or "display"; a saved "minimal" reads as List and the ini keeps
    its line until the owner chooses again.
  - Translations: "Status Display" and Copy's tooltip back from `h9a/pruned-keys.json`; the three layouts' tooltips new
    in five languages; nothing pruned (the bubbles' and Minimal's tooltips were in no table; "Minimal" is still the
    Clocks' analog face). `lang_check` 3,285 of 4,104 translated in each table, 0 problems.

  The two specification checks pass as written. Five checks added in the full mode and one in the unopened mode (Copy's
  VoiceOver name; a card a line and no bubble; every script's Copy and Dismiss inside its row, at its trailing end, on its
  name's line, with nothing overlapping, in three layouts at three sizes; the green block a green clock's, light and
  dark; Night Mode's filter the clocks'; a saved "minimal" opens as List). Five mutants each failed as meant. Messages
  compared with base32 in each mode: the only differences are the new checks and the two now passing, and four that
  differ between base32's own two runs (the clock's). Pictures: List unchanged apart from Copy (pixel-identical with
  the links hidden); every other snapshot the same, or differing only where two base runs differ. Its suite: 14 of 14,
  three times. **Merged** onto base34: `integrate.py`'s dry run clean; every source file equal to the worktree's, the
  tables differing only by tr1's and lic1's lines. The integrated tree's suite: 14 of 14, `host_harness` 1,399 of 1,399,
  containment 567, unopened Map 95, `lang_layout` clean (owed since tr1). The lead: the guide (:196-197
  a script's Dismiss; :545 the picture replaced by the harness's `aids-scripts` snapshot, its alt text naming Copy and
  Dismiss; :622-628 Cards' and the Status Display's colours; VoiceOver's "Copy: …"); the changelog already matched.
  Found, not aids1's: below (New QSO's grid; a fixed wait; the colours a harness check reads). Snapshot base35.
- **2026-11-20. The tables' retired strings and the same keys (keys1, beside h9b).** The follow-up "A pruned key coming
  back", both halves, in the strings tool only (report `keys1-report.md`). `tools/extract_strings.py --check` now fails
  on a source using a retired string again (naming the place, with the `--restore` command to paste) and on a key only
  some tables have (naming each table and key); `--retire` moves the stale keys, with their translations and the key each
  followed in each table, into the list, and `--restore "text"` puts one back where it was; both refuse unless every
  file is written as the tools write the tables, so a move reformats nothing. A key's place is now given as file and line
  (`--keys`, `--missing` and `--pseudo` unchanged). The list is `data/lang-retired.json`, beside `data/lang/`, not in it:
  the build, install and `make-release.sh` copy that folder whole and `lang_layout` runs each file there as a language.
  It holds 39: h9a's 39 less the two aids1 brought back, md4's "By layer: …" and lic1's old About sentence, each checked
  against the tables before its step. The tables byte-for-byte base35's. Mutants: an h9a string and lic1's sentence
  used again, a key gone from `de.json`, a key only in `fr.json`, the list put in `data/lang/`: each fails. `--retire`
  then `--restore` of one string, and of three: the tables and the list byte-identical to before. Its suite: 14 of 14.
  **Merged** onto base35: `integrate.py` clean, the tree equal to the worktree's; `lang_check` and `layer_check` on it
  pass (no compiled file changed, so not the GUI tests: h9b held their lock). The lead: CONTRIBUTING's "Translations"
  (the check's rules; retiring and restoring), the comment over `lang_check` in CMake. Snapshot base36.
- **2026-11-21. The harness split by surface (h9b, H9's second half).** `tests/host_harness.mm` (14,400 lines, nearly all
  one `main()`) is `tests/harness/` (report `h9b-report.md`; the cut's scripts in `h9b/tools/`): the fixture (`Harness.h`,
  `///` on each declaration; `Fixture/`, a file per concern: Checks, Host, Plugin, Waits, Clipboard, Views, Windows,
  Settings, Snapshots, Logs, Network), the runner (`main.mm`, `Parts.h`), and a file per surface in 10.1's names (21, and
  `InteractiveMap/`, a file per feature, 10). The language report and the containment mode keep a file each
  (`LanguageReport.mm`, one sweep; `PanelHosts.mm`, one interleaved run, 1,971 lines). The cut is a script that places
  each of base35's lines once; the same 1,211 `CHECK` sites.
  - **The runner.** A mode is its ini and its parts in order, chosen by the same variables. `host_harness LIB FIXTURES
    [surface …]` runs only those surfaces' parts; a part's `after` (27 of them) runs the earlier parts it needs first,
    quietly. `--list` names each mode's surfaces; an unknown name exits 2. A failure prints `FAIL <file>:<line>:` under
    `tests/harness/`; `ADIFLINT_TEST_VERBOSE=1` prints the passes too.
  - **Fixes.** The fixed waits before the Record Panel's log line (three) and the Editor's first check after READY are
    followed by `waitUntil`. The spot feeds' intervals keep to a clock the harness sets (`ADIFLINT_TEST_SPOTS_CLOCK`, read
    only when set, in `Services/Spots.mm`, the one change in `src`), so the two feed checks no longer need a quick run:
    with the seam off and the run slowed about 3×, exactly those two fail. Drawn colours are read one way (`drawnImage`,
    `drawnColour`, `drawnPixel`: sRGB bytes); about ten checks print other values, all passing.
  - **Renames.** The Map Display helpers, `panelController`, `consoleOf`, `HostedPanel`; no message, stored key or
    variable changed.
  - **Proof.** The cut alone against base35 run twice, message by message: full 1,399 (three messages differ, as between
    base35's own runs), containment 567 and unopened 95 identical, the language report identical but the clock. Each
    surface alone green in every mode; the full mode's 22 together run the full run's 1,315 non-fixture checks (907 s,
    against about 415 s). Snapshots: 145 each, 56 the same, 89 differing only where base35's two runs differ. Mutants: a
    failure's file and line, an `after` left out, the seam off, an unknown name, each as meant. Its suite: 14 of 14, three
    times.

  **Merged** onto base36: `integrate.py` clean (49 files), CMake's harness list by hand; the tree equal to the worktree's
  but keys1's files and the lead's docs. The integrated tree's suite: 14 of 14 (`host_harness` 1,399 of 1,399, containment 567, unopened Map 95, `lang_layout` clean). The lead: CONTRIBUTING's "Test" (the
  harness's layout, a surface alone, `--list`, verbose) and its layout table; WINDOWING_ARCHITECTURE's references to the
  old file, and G35. Found: below (a frame back 24 points short; the containment file; a part on another log ending the
  run). Snapshot base37.
- **2026-11-21. The per-command invariant over the panel table (h9c, H9's last part; G16).** Tests only, in
  `tests/harness/PanelTable.mm` (report `h9c-report.md`; scripts, probes and logs in `h9c/`); nothing in `src` changed.
  `panelStates()` reads, for each of the 11 panels, every place that says whether and where it shows: its Panels menu
  item as the menu opens, its own window, the console's frames holding it (in front or behind a tab), its controller
  and view, the Map's toolbar button, Console Layout Options' tick, New QSO's View Contact Details (QSO Details), the
  Settings section's controls and note (Spot Configuration, Your Station), each frame's header, ⋯ menu and close
  button, and the Map's pane buttons and Focus Map. `disagreements()` compares them; `agreeAfter(command)` is the one
  check after each command, naming the command and, on a failure, each panel, the places and what each said (pictures
  under `ADIFLINT_SNAPSHOT_DIR`). `panels()`'s helpers are at file scope; its checks and messages are unchanged.
  - **The new part** `PanelTable.commands`, right after `panels` in the full run, needs no earlier part (`PanelTable`
    runs alone): 256 commands, 163 different. The Panels menu; each window's close button and each panel's own Close
    (and Escape in a frame); the menu commands that open panels; the Map's 7 panel buttons, pane buttons, the selected
    panel's Hide and Focus Map; New QSO's Spots... and View Contact Details; Settings' "show as a panel" and Show It;
    every item of the frame's ⋯ menu, its close button, header menu (another panel, a swap, Empty), tabs and three
    drags; Console Layout Options (all 13 layouts, a saved layout saved, chosen and deleted, every VISIBLE PANELS tick,
    Restore Default Layout, Reset Panel Sizes); Start Logging, Activation and Contest, the console open and closed, and
    Start Logging refused; the console closed both ways; the four styles with Arrange Panels, Reset, Restore Previous
    Layout and No Style. Each panel, pane, style and Arrange Panels left as found. Ten routes excused, each with its
    reason (report, section 3). 272 checks more in the full run (1,399 to 1,671) and about 65 s (`PanelTable` alone
    11 s to about a minute; the checks themselves about 10 s, the rest the plugin's own work).
  - **No known exception**: every command leaves every panel the same in every place. The list (`kKnown`: command,
    panel, places, why) is at the top of the file, empty; a listed exception that stops happening fails, and so does
    one whose command never runs. Mutants: the ⋯ menu's Close leaving the Panels menu at Hide, a Map button not turned
    off after a Panels menu Hide, a header menu choice leaving the old view in the frame, a stale listed exception:
    each fails at that command, panel and place.
  - **G18 measured** (a probe, not kept): 1, 5 and 20 moves of the Clocks, the Map and the Log Table between the
    console and their own windows leave the same constraint counts in both windows and on the view. The containment
    mode: h9c's answer is the check alone at three points there (all eleven in the console, the old layout chosen, the
    end; its probe passed, 570 of 570), not the commands; left for that file's split (below).
  - **Proof.** Every existing check's message, verbose, against base37 run twice: the full run's 1,399 differ only in
    the three messages base37's own runs differ in; `PanelTable` alone, 88 identical; containment 567 and unopened 95.
    Its suite: 14 of 14, three times (`host_harness` 1,671 of 1,671).

  **Merged** onto base37: `integrate.py` clean (3 files), the tree equal to the worktree's. The integrated tree's suite:
  14 of 14 (`host_harness` 1,671 of 1,671, containment 567, unopened Map 95, `lang_layout` clean). The lead:
  CONTRIBUTING's Test (the `host_harness` row; where a new route goes, and `kKnown`); WINDOWING_ARCHITECTURE's 10.7,
  its testing section, G16, G18 and phase I (G18's row and its "Not yet" were stale: its checks date from
  2026-11-14). Found: below (a refused Start Logging closes the Map's and the Log Table's windows; a section panel's
  page grows with each open). **H9 done.** Snapshot base38.
- **2026-11-21. The Map's pan and zoom made H8m's main goal (the owner's).** The owner: dragging and zooming the Map
  over a lot of data can feel laggy; most of the time usable, but they want a real improvement; the order of the steps
  doesn't matter to them provided it comes. Read in the code (not yet measured): each pan or zoom step
  (`viewChanged`) redraws every layer on the main thread, and several work again what the step left the same:
  `drawLines` makes three maps over every QSO and a great-circle path for each, in view or not; the worked areas
  and squares project every outline point and test the view after; `placeParks`' key holds the pan, so the parks are
  placed again at each step; past 12x the 1:10m detail is projected again (`detailPath`, no cache); the relief is
  drawn again at high quality; the Night palette recolours every pixel on the CPU; the globe, its projection
  changed by each turn, projects the world again and samples the relief again (up to 600,000 points). Only the
  1:50m base map is kept a projection (`projectedLayer`). H8m's row now holds the benchmark and the two halves; G5's
  row the causes. Asked of the owner the same day, and answered: the Map may be soft during a pinch or a drag,
  drawn sharp once the user lets go (the owner's exception on screen, in H8m's row).
- **2026-11-21. One checked way to write to the log (h10, H10; G32).** `adifhost::Version` is the active document as
  edits were worked out from it: the view, the buffer, the edit count (one count for every document: `SCN_MODIFIED` names
  the view, not the buffer, so a count a buffer would be less certain; an edit elsewhere only refuses a write that would
  have been right) and the length. `adifhost::apply(h, v, edits)` returns the check's result or nullptr, and
  `applyEdits(h, v, edits)` true or false, both `[[nodiscard]]`; both go through `editor::applyEdits` (`Editor/Lint.mm`),
  which checks `current()` and then calls `writeEdits`, now the only code that sends a Scintilla write (Fix Lengths and
  Reformat sent `SCI_REPLACETARGET` themselves). `layer_check` fails, naming the file and line, on any of 45 Scintilla
  and 7 Nextpad++ text-writing messages outside it, a call of `writeEdits` elsewhere, or a raw `SendMessage`.
  - **The census:** 23 writers of an open log and 2 of a log's file. Beyond the two known bugs, data was at risk on
    base38 in Import's Apply (no buffer check: it wrote into whichever log was active), QSL labels' Mark as Sent (by
    position after the log changed), Bulk Edit, Remove Duplicates and Compare and Merge (a plan made again and applied
    unseen), and the Record Panel (a value into another log of the same layout; from the code).
  - **Class 1, worked out and written in one turn:** the Log Table's cell edit and row actions (rows followed into the
    log as it is), Add Row, New QSO, Organize and Import CSV (moved here from class 2: their lists are field names and
    CSV rows, not places in the log), autocomplete, the hand-edit mark, Fix Lengths, Reformat, the Record Panel (its
    record tied to its document). **Class 2, a list the user confirmed:** Bulk Edit, Remove Duplicates, Compare and
    Merge, Check Log, Import, the labels: the list keeps its version; if the log changed, nothing is written, the list
    is made again, and the refusal is said. **Class 3, a result that arrives later:** Uploads' marks follow each QSO by
    identity (`adif::recordsFollowed`: by place while the log is unchanged, else by key), name those they can't follow
    and never write into another log; Sync already waited for a log's tab, and now names the QSOs it used to drop
    silently; Capture unchanged; Enrich is class 3, each change followed by identity (an existing check wants what still
    matches applied), the skipped still listed and counted. Enrich keeps its difference (not marked validated).
  - **Said:** `ADIFToolPane` gained `setNotWritten:` and `announce:` (the status line and VoiceOver, as the Log Table's
    "Not written" was; the Log Table's own now uses it). Three strings, in the five tables, one retired: "Not written:
    the log changed since the list was made. The list now shows the log as it is: check it, then apply again."; "Not
    written: the table changed as you chose these rows. Find their records and choose them again."; and a plural one
    naming the QSOs a reply couldn't mark.
  - **The two bugs:** the headings menu keeps the field's name (`table.menuField`), and each row of the row actions and
    Bulk Edit Selected is followed into the log as it is. All 8 of their checks failed on base38 (NAME removed for
    COMMENT, data into the record above).
  - **Proof.** 25 new checks in 7 parts (and 14 the fixture's helpers make), 23 failing on base38; `adif_tests` 2,032;
    every existing check's message, verbose, identical to base38's second run in the full mode (the first differs in
    the PSKReporter line, as base38's two runs do), containment and unopened identical. Mutations: the version check
    removed (the 10 class 2 refusals fail), a writer around the one way (`layer_check` names `Tools/Organize.mm:184`),
    the headings by index (both Remove FIELD checks fail), the row groups and the selection unchecked (5 and 1 fail).
    Speed: the check 0.007 to 0.011 µs a call; following on 30,000 records 8 to 9 ms unchanged, 50 ms by key, against
    the 79 ms re-check `apply` already makes. Its suite: 14 of 14, three times (`host_harness` 1,710 of 1,710).

  **Merged** onto base38: `integrate.py` clean (49 files), the tree equal to the worktree's but for the lead's docs. The
  integrated tree's suite: 14 of 14 (`host_harness` 1,710 of 1,710, containment 567, unopened Map 95, `lang_layout`
  clean). The lead: CONTRIBUTING's `layer_check` row; WINDOWING_ARCHITECTURE's G32 and 10.5's "Write to the log";
  the two bugs' follow-ups closed, Enrich's kept, h10's findings below. The owner's by-hand list, a step at a time for
  each class: `h10-report.md`, section 10. **H10 done.** Snapshot base39.
- **2026-11-21. The owner's Settings plan placed in the spike.** `docs/design/ADIF-Lint-Settings-Redesign-Plan.md` (the owner's,
  "approved direction"), written against the code before the spike (2026-11-07): its `SettingsPanel.mm` is now
  `Settings/SettingsWindow.mm`, 13 page view controllers and the page table (sp1 to sp3b, 2026-11-18), which already give
  the sidebar, the headings and search's order from one table (part of its R1 and its Phase 2's split). Its findings that
  still hold were checked in the code: every page built at open, search walking the built views, a Keychain read per
  account card and a certificate parse per profile card. Placed: **H11** takes its key inventory (each key's kind:
  setting, view state or internal, from its 3.1; where it is edited today; its section 3 keys confirmed: h11a, sent to the
  agent running; `docs/SETTINGS_KEYS.md` made from the registry, kept equal by a check: h11b), search from the
  declarations with keywords and the dynamic names (R14, R16), a setting edited in a panel and in Settings kept in step
  (3.1), and each setting's page declared so the per-page Reset and Export and Import need no list (R21, R22; their
  buttons later); **H12** its lazy sections and no blocking reads while Settings opens (4.2, 4.3); **J** its page layout,
  rows, download cards and the gear buttons. Its Linting page waits for the layer 2 engine; surfacing the panels'
  settings (its Phase 5) is after the spike unless the owner moves it. The owner, the same day: the search's results list
  (R15) in h11b, their exception on screen; the plan updated to the code as it is now (the lead). Found while checking it:
  `radioFollow` is among the keys `loadSettings` drops (`kGone`) yet live (`Radio.mm:219`, Settings → Applications' Follow
  switch), so Follow turned off comes back on at each launch; h11a fixes it (the lead's call).
- **2026-11-21. The settings registry (h11a, H11's first half; G33).** Every key `ADIFLint.ini` keeps is declared
  once in `src/core/adif_settings.h` (namespace `adif::settings`, `settings::` in the plugin through one alias in
  `Foundation/PluginHost.h`): 305 declarations, 280 keys, 21 families of keys built at run time and 4 records the
  core's codecs build. Each says its key, type, default, range or values, kind (setting, view state or internal: the
  Settings plan's 3.1), owner, Settings page, panel or window, whether a workflow or an operating style keeps it, and
  its state (live; moved, read once to move it; dropped as the file is read; stored, kept as it is and read by
  nothing). Every read and write goes through a declaration (`settings::mapPaths.get()`, `.set(v)`; a family's by
  what varies, `settings::clusterHost.get(id)`). `adifhost::setting`, `setSetting`, `removeSettings`, `Options` and
  the Map's own wrappers (`flag`, `number`, `saveFlag`, `splitSetting`) are gone; the store (one map for the file, each
  declaration caching where its text is) and the file's format moved into the core with the registry. The census at
  base39: 403 call lines named a literal key (158 keys), about 100 more keys went through the Map's wrappers and key
  tables, about 30 were read only by the core's codecs. Kept as each reader has it, for the owner: `mapSpotterStyle`'s
  default is worked out two ways (by the Map at each draw, by Map Display's page when it is made: after Reset they
  disagree), and `layoutPreset` is clamped to two ranges. Fixed (the lead's call): `radioFollow` is no longer dropped
  as the file is read; the other dropped and removed keys were checked, each read before it goes. `layer_check` now
  fails on a key's text in `src/plugin` or `src/core` outside the registry, a key declared twice, a declaration
  nothing reads, and an unknown page or panel; the harness has one ini reader (`ini()`, `iniValue()`); `adif_tests
  --settings-table` prints the registry, from which `docs/SETTINGS_KEYS.md` is made.
  - **Proof.** The ini byte for byte, base39 run twice against the final build, a dump after each part and at
    shutdown: full 79 of 79, containment 3 of 3, unopened 3 of 3; three seeded files (no file; every key at a value not
    its default; unknown, dropped, out-of-range and wrong-type values) identical but for `radioFollow=0`, now kept.
    Every check's message, verbose: none differs where base39's two runs agree, in all three modes. 328 new checks in
    `adif_tests` (2,360), every declaration's default and range pinned. Mutations: a key's text back at `Map.mm:161`
    (`layer_check` names the line), a key declared twice, a default changed (named), the file's order changed
    (`adif_tests` and the seeded proof). Speed: the hot reads faster (the Map's look, 47 reads, 2.39 µs to 0.37 µs; a
    text setting 18.5 ns to 1.5 ns), `lengthUnit` 1 ns slower and a family's entry about 3 ns. Its suite: 14 of 14,
    three times.

  **Merged** onto base39: `integrate.py` clean (111 files; the core library's CMake line by hand), the tree equal to
  the worktree's but for the lead's docs; every key literal base39 reads or writes found declared (the lead's own scan).
  The integrated tree's suite: 14 of 14 (`host_harness` 1,710 of 1,710, containment 567, unopened Map 95, `lang_layout` clean, `adif_tests` 2,360). The lead: `docs/SETTINGS_KEYS.md` printed from the registry;
  CONTRIBUTING's `layer_check` row, its core row and its Settings guideline; WINDOWING_ARCHITECTURE's G33 and 10.5's
  "Read or write a setting"; the plan's section 12; the harness's ini readers' follow-up closed, h11a's below. The
  owner's by-hand check: turn Follow off in Settings → Applications, quit and start again: it stays off. Snapshot
  base40.
- **2026-11-22. The Interactive Map's speed, measured (h8mb, H8m's benchmark; G5).** Measuring only: nothing drawn
  differently. The Map's drawing has 48 `os_signpost` intervals (`MAP_INTERVAL("name")`, `Panels/Map/MapSignposts.h`;
  subsystem `org.nextpad.adiflint`, category `map`), about 27 µs a frame when nothing records. A harness mode of its own
  (`ADIFLINT_TEST_MAP_BENCHMARK`, `tests/harness/MapBenchmark.mm`), run by `tools/map-benchmark.sh`, times the frames
  (the event handled, `drawRect` and the commit) on generated logs of 10,000, 30,000 and 100,000 QSOs (a fixed seed: the
  same bytes every run), with 80,000 parks and 300 spots, in a 1440 × 900 point Map: every projection at 1x, 4x, 12x and
  30x, the default layers and many, each heavy layer alone, the Night palette, and drag, pan, pinch, wheel and hover.
  Three full runs (218 scenarios each) agree within 1.7% at the median scenario. M2 Max, macOS 27.2.1, the built-in XDR
  screen.
  - **No scenario is within a frame's budget** (16.7 ms at 60 Hz). The cheapest frame is 21.6 ms (10k, default, 30x);
    the whole world, default layers: 63 / 198 / 1,357 ms on the three logs; many layers at 4x: 338 / 467 / 1,012 ms;
    the worst, 100k with many layers by Night at 4x, 9.6 s. Every gesture step draws a whole frame.
  - **The causes, ranked by the numbers** (G5's reading was made from the code): the park labels' placement, tested
    label against label (17 / 122 / 1,174 ms at 1x: 91% of the 100k frame); every layer redrawn and reprojected at
    each step (confirmed: a hover step on many layers 337 / 482 / 1,011 ms, `hitAt` itself under 0.05); the lines to
    contacts, their three maps over every QSO rebuilt each frame (41 / 110 / 330 ms); the commit, where Core Animation
    replays `drawRect`'s drawing on the CPU into a 16-bit backing store, mostly the terrain (about 160 ms a frame on the
    flat maps); the Night palette, 1.3 to 9.5 times the day's frame, because the map is drawn into a CPU bitmap (the
    recolour loop itself 7 ms: G5 corrected on why); then the parks' badges, the worked land, the counties, the globe's
    base map reprojected at every turn, and the list's refill a sixth of a second into a gesture (5 / 14 / 45 ms).
  - **Probes** (temporary, each picture compared byte for byte): the park labels with a grid index, 100k at 1x 1,371 to
    332 ms, the same picture (12 of 12); the picture moved during a gesture (the owner's exception), a step 36 ms to
    1.8 s before, 0.03 ms (drag, pan) or 0.4 ms (pinch, wheel) after, on every log (corrected by h8m2a: the probe's
    layer shared the view's own contents, which a layer of its own doesn't show on this macOS, so the picture stayed
    where the gesture began until it rested; its step times stand); shapes kept projected once a
    projection, `drawLines` 41 to 24 ms and 328 to 186 ms, a heavy frame 9 to 18% shorter, the same picture (28 of 28).
  - **Proof.** Every check's message the same as base38's, verbose (full, containment, unopened); its suite 14 of 14,
    three times. Measuring took 3 full runs of 13 to 29 minutes a log, under the GUI lock.

  **Merged** onto base40 (from base38: the patch applied clean, the harness's CMake line by hand; its product files'
  changes checked to be the intervals and the hook only). The benchmark run short on the merged tree (the 10k log's
  gestures). The integrated tree's suite: 14 of 14 (`host_harness` 1,710 of 1,710, containment 567, unopened Map 95, `lang_layout` clean); the short run matched h8mb's numbers (10k default at 4x, a drag step 35.9 ms against 36.5). The lead: H8m in three steps (its row); CONTRIBUTING's Test and
  tools; WINDOWING_ARCHITECTURE's G5 and 10.5's "Measure". Nothing for the owner to check by hand. Snapshot base41.
- **2026-11-22. The settings from their declarations (h11b, H11's second half; G33).** What the registry's declarations
  make possible, no longer done by hand in each feature. Nothing changes on screen but search's results list (the
  owner's exception), and the ini is byte for byte the same.
  - **One notification.** `ADIFSettingChangedNotification` (`Foundation/SettingChanged.h`), posted by the registry when
    a declared value changes (never for a value written as it was), naming the declarations changed, their keys and, for
    a Reset's or a style's changes, which made them; observed with `settings::observe({&settings::name.spec}, owner,
    block)`, which passes on only those declarations' changes. Seven per-feature notifications retired (Offline, Slow
    Network, Night Mode, Operating Style, Station Profile, Map Display, Shortcuts); two that announce state, not a
    setting, renamed (`ADIFMapLookShownNotification`, `ADIFShortcutsRestoredNotification`). Changes made together (a
    Reset, a style chosen, a profile chosen) go in a `settings::Batch`, told once when the outermost ends, in the order
    first made: a batch rather than coalescing within the turn, so each change is still told on the thread and in the
    turn it was made, as before. A post costs 11 µs at the median; the busiest writer (the console's layout, 604 posts
    in a full run) 8.4 ms in all.
  - **Reset by declaration.** Each declaration names the Resets that put it back (`Spec::groups`): Map Display's Reset
    to Defaults (the same 32 keys as its typed list, which `adif_tests` pins), the Map's Clear, More Filters' Clear
    These Filters and the list's Reset Columns; `settings::reset` replaces the typed lists. The operating styles' keys,
    a Quick View's kept values and Monitor's set-up keys come from the declarations too: the same keys, in the same
    order. h11a's two drifts (`mapSpotterStyle`, `layoutPreset`) kept as each shows today, after a Reset too: still the
    owner's.
  - **Search with no page built.** Each Settings page class has a table of what it shows (`+searchEntries`,
    `Settings/Search.h`) and builds its labels from it, so each label's text is written once; search reads the tables,
    and the accounts', profiles', applications', pipelines', logbooks' and spot sources' names (no Keychain read). The
    first search 1.2 to 1.4 s (base built every page first) to 12.8 ms, then 0.4 to 0.6 ms a query. Of 1,172 queries in
    six languages, 1,118 have base's first result; the 54 others were text base found in built views that is a state,
    not a label (account subtitles and placeholders from the Keychain, two status pills, a popup's current choice).
  - **The results list** (the owner's exception, 2026-11-21): the matches take the sidebar's place, each the setting's
    title with "Page › Group" under it; Down from the field into the list, Escape back, Return or Space opens the
    setting with the keyboard on it; VoiceOver reads each row as its title and place. Grounded in Apple's Human
    Interface Guidelines (Search fields, Lists and tables, Focus and selection) and AppKit's `sendsWholeSearchString`,
    read 2026-11-22. Three new strings, translated in the five tables.
  - **Found and fixed:** Sync Activity's "Start when Nextpad++ starts" and Settings → Sync's switch, the same setting,
    weren't in step (each was set only when made); each now follows the notification. Found and left: the editor's
    options keep the menu in step through direct calls (follow-ups).
  - **Keeping it so.** `layer_check` fails on a hand list of settings, on a notification posted in `src/plugin` that its
    list doesn't name, and on a retired notification's name; `adif_tests` fails when `docs/SETTINGS_KEYS.md` below its
    marker isn't what the registry prints (a new column, "Reset by"; "Kept by" also names Quick View).
  - **Proof.** The ini byte for byte the same as base40's after each harness part (full 78 of 78, containment, unopened,
    and h11a's three seeded files), but for the new checks' own writes; every check's message the same as base's (in the
    full run two differ by the sun, the run reaching the Map at the fixture station's sunrise; run side by side, the
    same). Mutations: a key taken out of Map Display's Reset, an observer left on a retired notification, a hand list
    added, placeholders not searched: each fails, naming it. `adif_tests` 2,360 to 2,376, `host_harness` 1,710 to 1,723.
    Its suite 14 of 14, three times.

  **Merged** onto base41 (from base40: the patch applied clean beside h8mb's changes to `MapList.mm` and the harness;
  the tree checked to be base41 with h11b's files, the four files both changed as `git merge-file` merges them; the two
  CMake lines by the script). The integrated tree's suite: 14 of 14 (`host_harness` 1,723 of 1,723, containment 567,
  unopened Map 95, `lang_layout` clean, `adif_tests` 2,376). The lead: `docs/SETTINGS_KEYS.md`'s header (the new
  column); CONTRIBUTING's `layer_check` and Settings; WINDOWING_ARCHITECTURE's G20, G33, 10.5 and 10.6; the Settings
  plan's section 12; the user guide's Settings search; the changelog. The owner's by-hand checks (the results list): in
  Settings, type "grey": the list shows "Grey line" with "Map Display › Sun" under it, readable in light, dark and Night
  Mode; Down, Up, Escape, Return and Space; an empty field brings the sidebar back, "zzqq" shows "No matching
  settings."; VoiceOver reads each row as "Grey line, Map Display › Sun"; in Deutsch "Sonne" finds it, and in French
  accents don't matter; an account, a profile and a spot source each found by name. Snapshot base42.
- **2026-11-22. The Interactive Map's settled frame, cheaper (h8m1, H8m's first speed step; G5).** The frame the Map draws
  when it settles (a gesture let go, a hover, data or a setting changed, the Map opened) works out again only what changed.
  Nothing on screen changes but speed.
  - **What the drawing keeps** (`Panels/Map/MapCaches.h`, one set a Map view; each cache's key and what makes it stale
    written beside it): the park labels placed with a grid index, each label's text measured once and the places kept
    while the view stays; the lines to contacts' ends and colours (the three maps over every QSO made once a log, filter,
    workflow and style) and their great circles on the plane; the worked land, the worked areas, the overlays' outlines
    and the squares on the plane once a projection; Map Detail's paths by the shapes in view (an LRU of 12);
    `planeToView`'s numbers once a frame; and what is out of view not made. On the globe a turn changes the projection,
    so the plane caches are made again at each turn and the log's are kept. Each cache's miss is a signpost.
  - **The same picture:** 149 of 149 settled pictures identical to base41's, byte for byte (10k and 100k logs: every
    projection at 1x, 4x, 12x and 30x, the default layers and the heavy set, each heavy layer alone, Night, hover on a
    contact, a county and a park; the 30k at 1x); before that, 7,478,664 kept paths compared point for point with the
    old way's in 586 frames, none different.
  - **Speed** (frame medians, base41 against h8m1, at least two runs each, interleaved): a new user's map at the whole
    world 60 to 36 ms (10k), 208 to 68 (30k), 1,366 to 173 (100k); at 4x 36 to 21, 71 to 34, 337 to 83; the heavy set
    at 4x 335 to 250, 470 to 314, 1,056 to 458; the globe, heavy, at 1x on the 100k log 2,071 to 705. Within 16.7 ms:
    7 of 156 scenarios, none before. The park labels 1,172 to 1.6 ms (100k, 1x), the lines 345 to 104 (100k heavy,
    4x), the land 13 to 2.4, the overlays 35 to 5. In a few heavy views the back-to-back benchmark shows no gain: drawRect
    is down by a third to three quarters but the commit waits for the frame before (Time Profiler: its own work is
    less); drawn alone, as a settled frame is, each of them is faster (100k heavy Equal Earth 4x 1,545 to 859 ms).
  - **Not taken:** the kept paths drawn through the view's transform (one `CGPath` a layer, the pan and zoom its CTM).
    Its pictures differ (24 of 64, up to 2,950 pixels, by up to 71 of 255), from `NSBezierPath` against CoreGraphics,
    not from the transform; the lines would cost 30 to 40% less, the outlines 20 to 50 times more.
  - **Memory:** about 39 MB on the 100k log (the lines 25 MB), 14 MB on the 10k; nothing grows without a bound.
  - **Kept so:** 28 harness checks (the part `InteractiveMap.caches`): after each change that should make a cache
    stale (the workflow, a QSO added, a grid edited, a filter, Colour by, the palettes and Night, the text size, an
    operating style, a pan, a resize, the backing scale, each projection and a turn, the language, Map Detail there and
    gone) the picture shows it and equals one drawn with nothing kept. Mutations (a cache not told of a log change, the
    label index skipping a cell) fail as they should.
  - **Found:** with the display asleep `caffeinate -d` doesn't wake it, and frames were 10 times as long:
    `tools/map-benchmark.sh` now runs `caffeinate -u -d -i`. The benchmark has `ADIFLINT_BENCH_NO_SPOTS`,
    `ADIFLINT_BENCH_CACHES`, `ADIFLINT_BENCH_GAP` (a settled frame timed alone) and the set `hover`.

  **Merged** onto base42 (from base41: the patch applied clean but for the harness's lists, by hand). The integrated
  tree's suite: 14 of 14 (`host_harness` 1,751 of 1,751, containment 567, unopened Map 95, `lang_layout` clean, `adif_tests` 2,376). The lead: H8m's row (h8m2 in two halves); G5 and 10.5's "Measure"; CONTRIBUTING's Test;
  the CHANGELOG. Nothing for the owner to check by hand (the same picture); to feel it, hover parks and areas on a large
  POTA log at the whole world. Snapshot base43.
- **2026-11-22. Settings opened at once (h12a, H12's first half; G20, the Settings plan's Phase 0, Phase 1 and lazy
  pages).** The same Settings, open at once: the census of every way into a page (15 deep links, the observers, the
  Keychain and TQSL reads) and the plan's Phase 0 timings first, then the change.
  - **Pages made when first needed** (R4 to R8): the window is made with no page; `-page:` makes one the first time
    anything needs it (shown, a deep link, a section panel, a search result chosen) and keeps it. `pagesInBuildOrder()`
    is gone: each observer fills only its own page from what is current, so the order doesn't matter. A value told to a
    page not made yet (a status, Offline Mode) is kept and given when it is made (`forPage:set:by:`); `-refresh` reaches
    only the pages made. `categoryForGroup:` is a lookup in the pages' `+searchEntries` tables (`settingssearch::pageOf`),
    and `settingswindow::showSetting(ident)` opens any setting (R18). Database's search names the logbooks the page last
    read, so a search never opens the database.
  - **No Keychain or TQSL on the main thread while Settings opens** (R9 to R13): a status snapshot
    (`Settings/StatusSnapshot.{h,mm}`) made on a serial queue of its own: one attributes-only query an account
    (`kSecReturnAttributes`, never the secret: R13), TQSL's certificates read once however many profiles (R12), their
    passphrases and Station Locations. Account pills and each profile's certificate popup say **"Checking..."** until it
    arrives (R10; the string already in the five tables, fitting in six languages), then what they said before; a later
    open shows the last snapshot at once. The cards and pages read it, and `refreshFromStore` runs once a pass (R11):
    about 15 times an open before, now 2 and 1 when the statuses come. Threading from Apple's `SecItemCopyMatching`
    ("Performance considerations", "Working with concurrency"; read 2026-11-22).
  - **Speed** (the harness, 22 accounts, 3 profiles, 3 TQSL certificates; five cold opens each in a fresh process,
    medians): from the Settings command 1,436 to 128 ms; the Map's Map Display button 1,367 to 206; an account's deep link
    1,440 to 355; the Map Detail group 1,363 to 130. Warm: 107 to 1.5 ms. Keychain queries on the main thread at an open:
    2,955 to none from Settings' own code (a query for an item not there costs 0.10 ms on a real Keychain, so at least
    0.3 s). The snapshot: 2 to 5 ms on its queue. The plan's section 9 has the table.
  - **The same pages:** 41 of 52 pictures byte for byte base42's; Database's four differ only by the run's temporary
    folder; seven by the window's least width (below). Every check's message the same in containment and the unopened
    Map, and in the full run but for two, from that width. The ini byte for byte in every mode (a late
    `applicationsMoved=1` found and fixed on the way). Search's 442 texts and 1,291 first results the same in six
    languages. The 15 deep links land where base42 put them, the keyboard too.
  - **One difference besides "Checking...":** the window's least width. In base42 it was the widest page's (758 points
    in English, Database's), every page made at the open; now it is the declared 640 until a wider page is made, then it
    widens to fit (Profiles 728, Spot Sources 744, Database 758). For the owner, at J: give the window its least width,
    or accept it.
  - **Kept so:** 21 harness checks more (1,723 to 1,744 on base42), most in two new parts of
    `tests/harness/Settings.mm`, `lazy` and `statuses`: no page at the open,
    each made when first shown and kept, R7's values given late, a search making no page, each deep link as the first
    thing, the section panels before Settings, "Checking..." then the status, no Keychain or certificate read on the
    main thread (counted by thread from the signposts), the errors (a Keychain refusing, TQSL missing, an unreadable
    accounts file) never left checking. Four mutations fail as they should. Settings' intervals: `SIGNPOST_INTERVAL`
    (`Foundation/Signposts.h`, category `settings`).

  **Merged** onto base43 (from base42: applied clean but for the harness's lists; nothing shared with h8m1's files).
  The integrated tree's suite: 14 of 14 (`host_harness` 1,772 of 1,772 on its second run: the first failed only the general pasteboard's change count, something on the Mac copying meanwhile; containment 567, unopened Map 95, `lang_layout` clean, `adif_tests` 2,376). The lead: H12's row; G20; the plan's sections 9 and 12; CONTRIBUTING's Settings
  guideline; the CHANGELOG and the guide's pills. The owner's by-hand checks: the first open after starting Nextpad++
  ("Checking..." for a moment on Online Accounts and Profiles' certificate popup, then the same pills; at once the
  second time); each deep link from a panel as the first thing after starting; Spot Configuration and Your Station
  opened as panels before Settings; in Deutsch, "Wird geprüft..." fitting its pill; no Keychain prompt at the open, and
  Test Sign-In and Save as before; the window's least width (decide). Snapshot base44.
- **2026-11-22. The main-thread rule, and layouts ready for version 2 (h12b, H12's second half; G17, G13, decision
  11).** Two contracts brought in before the features that need them; nothing on screen changes.
  - **The census first** (`h12b-report.md`, section 1): the 26 post sites of the `ADIF…` notifications, all on the
    main thread, and their 85 observers; the settings registry, the panel table and the console; every hop between a
    queue and the main thread (the plugin's 3 serial queues, 5 uses of a global queue, `NSURLSession`'s handlers;
    Spots and Capture wholly on the main queue). One place reached main-thread state off it, **fixed**: the local
    database named its file on its own queue (`LocalDB.mm` `opened()`), reading `settings::dbPath` and asking
    Nextpad++ for `NPPM_GETPLUGINSCONFIGDIR` there, which a session started in Offline Mode reached at its first
    hourly prune. The file is now named once on the main thread and passed to the queue.
  - **The rule** in CONTRIBUTING ("Threading"): what the main thread owns, how work on a queue reaches it, and a
    `Threading:` line in a header's top block where anything runs off it (14 headers given one).
  - **Checked in Debug builds:** `ADIF_ASSERT_MAIN("what")` (`Foundation/MainThread.{h,mm}`), compiled only
    without `NDEBUG`, tests `pthread_main_np()` and stops the process, naming what was reached and the queue it was
    on. It sits at the registry (every get, set, remove, Batch and file read, through a function pointer the plugin
    sets, `adif::settings::setThreadCheck`, so the core makes no Apple call), every `ADIF…` post (one observer of
    every name, told on the posting thread), adding an observer and `ui::observe`'s delivery, the messages to
    Nextpad++ and Scintilla, timers, the panel table and the services' main-thread entry points. Not `NSAssert`:
    CMake's Release defines `NDEBUG` but not `NS_BLOCK_ASSERTIONS`, so it would ship (Apple's `NSAssert` and
    `dispatch/queue.h`, *Modern CMake for C++*, 2025; read 2026-11-22). Release unchanged: with only the database
    fix set aside, its dylib is byte for byte base44's. In Debug the whole harness passes with the checks on (1,772,
    567, 95 and 90) and none fires; a post from a background queue and a setting read off the main thread each stop
    the run, naming them.
  - **Layouts read by their version** (G13; decision 11's open question settled: kept): reading looks at "v"
    first, and `adif::layout::Versions` (the current version and the migrations up to it) gives a v1-to-v2
    migration its place, tested with a version 2 made only in the tests. A text of another version, a newer
    build's, reads as nothing and is kept as it is by every save of the four layout keys (`consoleLayout` with its
    preset, `consoleLayoutsAdjusted`, `consoleLayouts`, a style's own), where base44 wrote over each. No bump:
    version 1 is written byte for byte as before, so either answer to the stencils' L8 is safe.
  - **Tests:** `adif_tests` 2,376 to 2,393; a harness mode of its own, `host_harness_layout_versions` (90 checks:
    layouts of version 99 seeded in the ini survive a run that saves layouts every way, and yours are restored and
    saved beside them), so the suite is 15 tests. Every existing check's message and the ini are as base44's in
    every mode, but for two clock texts. The suite three times by the agent, 15 of 15 each; on the merged tree,
    15 of 15. The owner by hand: nothing. Snapshot base45.
- **2026-11-23. The Interactive Map follows a gesture (h8m2a, H8m's second speed step; G5).** During a drag, a
  trackpad's pan and its momentum, a pinch, a wheel's turns (with Option too) and a held key, the map isn't drawn:
  the picture already drawn is moved and scaled; when the gesture ends it is drawn once, sharp, at the view the
  gesture left (the owner's exception: soft during, sharp on release).
  - **How:** the map is drawn in a child view, `ADIFMapCanvas`, inside `ADIFMapPictureMove`, a view that draws
    nothing and sets its layer's `affineTransform` in `updateLayer` (where Apple allows a layer-backed view's layer
    to be changed), inside `ADIFMapPictureFrame`, which clips it (`Panels/Map/MapGesture.mm`). A first form moved
    the picture through its frame's bounds; the commit then rasterized it again at every zoom step (100k heavy
    pinch 507 ms a step, base 460): a measured probe put a scaled step at 33.8 ms that way and 0.54 ms through the
    layer's transform. Where the moved picture doesn't reach, the map's own ocean and background show; the globe
    keeps its disc.
  - **Ends:** each gesture's own (mouse-up, a phase ended or cancelled, momentum ended, key-up) or a quiet time
    (0.15 s for a wheel), counted from when the run loop is next idle (a heavy zoom's commit can outlast it); and
    at once for what can't wait (a command, the projection, a resize, the backing scale, the Map hidden or
    closed). The moved picture goes in the commit that shows the sharp frame; hover is worked out again and the
    list refilled once, after the end (it refilled 9 to 59 times during a gesture before).
  - **Speed** (base43 runs 1 to 3, the change's 2 to 6, under the GUI lock): a step 0.1 to 0.6 ms for a drag, pan
    or held key and 1 to 4 ms for a pinch or wheel, where it was 20 to 720 ms (100k default: drag 79 to 0.45 ms,
    pinch 79 to 3.2 ms; 100k heavy: drag 470 to 0.09 ms, pinch 463 to 2.6 ms; the globe's heavy drag 708 to
    0.13 ms). The sharp frame at the end costs one of base's frames (461 ms for the 100k heavy drag): h8m2b's
    layers next. The window server's render time a frame, worst, 9.92 to 4.22 ms.
  - **The same pictures:** every end's picture byte for byte the one drawn with nothing kept, on every projection
    and the globe, 1x, 4x and 30x, day and Night, default and heavy layers (10k: 240 of 240 each side; 100k: 180
    of 180, the heavy set by Night left out at seconds a frame), and base's against the change's identical (480
    and 360 pictures).
  - **Tests:** the harness's `InteractiveMap.gestures` (26 checks; the picture's place read through Core
    Animation's own mapping); the benchmark's gestures end as a person's do and the end is timed (the set
    `ends`); four mutations failed as they should (the pan's sign, the end not drawn, the list refilled during,
    the old quiet time). Every existing check's message as base43's. The agent's suite three times, 14 of 14 on
    base43; on the merged tree, 15 of 15. The owner by hand: the gestures on a large log (`h8m2a-report.md`, "The
    owner's by-hand list"); the legend, the scale and the info box move with the picture until the end, which
    h8m2b's layers fix. Snapshot base46.
- **2026-11-23. The second vocabulary pass (H6b; G25, G1's names, decision 8).** The names section 10.1 retires left the
  code, by a script the lead ran again on the tree h8m2a left (`h6b_rename.py`: 69 files, 597 names and two files
  moved at base45; a second run changes nothing). Nothing on screen or stored changes.
  - **The Map's look** is `ADIFMapLook` (`applyLook`, `fillLook`, `savedLook`, `_look`, `mw.view.look`; the Map
    Display button `displayButton`), apart from the operating styles, which keep "style", and a line's style.
    `kStaticMap` and `kMapAppearance` name the ids `contactmap` and `mapstyle`, which stay.
  - **The dock words** left the console's code (`docked` as a local; `theme::rehost` is `theme::retint`). Enrich
    Log's window is `ADIFEnrichLogWindow` (`Tools/EnrichLogWindow`), Operating Aids' document `ADIFAidsDocument`.
    "Style Options", "contact map" and "docked" in comments changed where a phrase reads one to one; the rest
    is the Review's (a follow-up).
  - **View identifiers in lower case:** 50 (`settings.mapdisplay.daynight`, `map.filter.dxccneed`,
    `frame.actions.addtab`…) with the harness and the deep links; none stored (no key, layout or ini line holds
    one, every ini dump searched). On the merged tree the script also lowered h8m2a's four new ones
    (`map.pictureframe`, `map.picturemove`, `map.gestureunder`, `map.gestureover`), by a rule the lead added.
  - **Kept so:** `layer_check`'s vocabulary check fails, naming the file, the line and the replacement, on 50
    retired names, 64 identifiers and 9 files; five stored spellings are listed with their reasons. Each of five
    mutations (a retired name back in a plugin file, in a Map file, an identifier, a harness name, a file) failed it.
    The lead added one rule from the script's watch: any view identifier with a capital that isn't data (an ADIF
    field, a continent code, a profile's or an account's name) fails it too, so a new one is lower case from the
    start.
  - **More than a rename** went to H6c: the panel by its id in place of `ADIFDockItem`, the panels' `window`
    fields asked of their host, the two host classes private (2026-11-22, from base45 with this change).
  - **Tests:** a token proof (every changed token one of the script's renames); every check's message and the ini
    as base45's in every mode; the agent's suite three times, 15 of 15 each; on the merged tree, 15 of 15 but one timing failure in a new gesture check (1,800 of 1,801), which passed in two reruns of the harness, 1,801 of 1,801 each (h8m2b's to make firm). The owner
    by hand: nothing. With H6c (next), snapshot base47.
- **2026-11-23. The panel by its id (H6c; G1's rest, G26).** Made beside the Map's steps, from base45 with H6b's change
  (`refs/spike/base45-h6b`); merged after both, its two lines in the Map's files by its script. Nothing on screen or
  stored changes.
  - **The index went.** The console keeps its content, hosts and frames by the panel's id (`NSString *`, as
    collection keys, menu items' represented objects and the harness's keys need); `Spec::item`, `ADIFDockItem`
    and the compile-time count are gone; `ADIFWindowHost.panelId` and `ADIFPanelHost.panelId` replace the item;
    the frames' `item`, `items` and `showItems:` are `front`, `panels` and `showPanels:`. The console opens,
    arranges and gives back its panels in `adif::layout::knownPanels()`'s order, the old items' entry for entry
    (it decides what a refused Start Logging leaves). No panel number was ever stored but old settings' (read by
    `dockItemPanel`, kept).
  - **A panel's window is its host's.** Nine fields beside `host` went (two were written and never read); each
    module's "made yet?" test asks its host. The Map's (`mw.window`, about 20 uses) wait for h8m3.
  - **The host classes are the window host's own.** `ADIFHostPanel` and `ADIFHostWindow` are private to
    `WindowHost.mm`; `makeHost` makes a kind (`Window`, `Panel`, `FloatingPanel`), and only floating moved into
    it. `hideHost:`, `hostShows:` and `retitleHost:` stay.
  - **Places:** a new panel takes six (10.6), not seven: its id, `knownPanels()`, its table entry, its group in
    Console Layout Options' Visible Panels, its module, a line in the harness's containment list. The last two
    could follow from the entry (a follow-up).
  - **Tests:** the ids' check (every entry's window host and console frame name its id, by every route the panel
    table's checks drive); four mutations failed as they should (two ids swapped, a frame's id mistyped, the
    index and a host class put back); every check's message and the ini as before in every mode; a dump of every
    panel window's properties and the menus identical; the Debug harness with no main-thread check fired. The
    agent's suite: 15 of 15 three times (a fourth run met the pasteboard flake). On the merged tree, 15 of 15 but one timing failure in a new gesture check (1,800 of 1,801), which passed in two reruns of the harness, 1,801 of 1,801 each (h8m2b's to make firm). The
    owner by hand: nothing. Snapshot base47.
- **2026-11-24. “Elmer” Operating Aids (elmer; the foundation's first check, 10.6).** The owner's name for the panel, through the panel
  table. Its id `aids`, its command and its settings are unchanged.
  - **The count.** The entry (its title and its tip, which repeats the title), the five tables (the old keys retired),
    and **one place beyond**: the panel's window, titled by hand in its module, now titled from its entry. Five
    sentences name the panel (three layouts' descriptions in the core, two of Edit Scripts') and four harness lines.
    Everything that shows the name as a label (the Panels menu, the console's frames, tabs and menus, Visible Panels,
    the Map's button, its tooltip and VoiceOver) followed from the entry alone.
  - **The names.** „Elmer“-Betriebshilfen, Ayudas de operación «Elmer», Aides au trafic « Elmer », 「Elmer」運用サポート,
    “Elmer” 운용 도움: “Elmer” a name in each language's own quotation marks, as each table already quotes; the owner
    accepted them "for now". At the owner's request, the aids' heading inside the panel names no style ("Operating
    Aids", ": off", ": hidden"), and the panel's window is at least 300 points wide (Spanish's title was cut at 280).
  - **The check.** `noteTitles()`: after each of the panel table's commands, every place that names a panel says its
    entry's title (its window, the frames' menus and tabs, Console Layout Options, the Map's buttons and tooltips);
    `titles()` runs it in each table's language through `lang_layout`. It found French no-break spaces shown as plain
    spaces in menus (treated as equal), Log Table's tip not starting with its name, and two Korean tips that name
    their panels otherwise (listed as known, for the owner).
  - **Tests:** two mutations failed the check, naming the place; every check's message and the ini as before in every
    mode but those that name the panel (each listed in `elmer-report.md`); `lang_check`, `lang_layout`, `layer_check`
    clean; the script for the Map's files run twice, the second changing nothing. The agent's suite: 15 of 15 once, two
    runs each on a known flake (the gesture count, the pasteboard). On the merged tree: 15 of 15, 1,802 of 1,802 (the titles' check added). The owner by hand: the
    name in each language and each place, VoiceOver on the Map's button, the heading, the window's least width. Snapshot
    base48.
- **2026-11-24. The Interactive Map drawn as cached layers (h8m2b, H8m's third speed step; G5).** Made from base47 beside
  the “Elmer” rename, merged after it.
  - **Ten layers** (`Panels/Map/MapLayerTable.h`, `MapPicture.mm`; `ADIFMapCanvas` gone), bottom first: ground, map,
    sky, lines, spot lines, markers, live and selection, moved together by the mover during a gesture; hover and the
    chrome (the legend, the scale bar, the information box, the spot rate, the credit line) above the frame, so they
    stay put (h8m2a's by-hand item 11). Each is a run of the drawing's parts in their order, so the layers drawn in
    order give the one drawing's bytes; each says which changes it shows (`PictureChange`), and a change marks only
    those (`markChanges:`); `setLook:` marks the layers whose look fields changed. Hover and the selection are drawn
    lit-only in layers of their own.
  - **The ground,** a `CALayer` of the Map's own drawn asynchronously over the view and a 256-point margin from a
    lattice point: a pan uncovers drawn map; a pan within its cell moves it by whole pixels and draws nothing; with the
    terrain on a flat map it holds the base map, so the terrain is drawn once a zoom (a trackpad's fractional pan can
    leave it half a pixel off). By Night the moved layers are one bitmap, as before.
  - **Speed** (100k heavy, three rounds each side): hover 446 to 15 ms (globe 585 to 22), the spots' tick 491 to 60,
    a setting 452 to 91, a pan's end with the terrain 464 to 348 (10k: 273 to 107). Costs: a pan's end with the default
    layers up to 15% dearer, Night up to 11%, the globe's ends 4 to 9%; the heaviest ends' commit slower (Mercator 30x
    drag 727 to about 1,000 ms, Equal Earth 4x pinch 1,922 to 2,164; cause not found); **some 470 MB more footprint**
    at the median (100k heavy 1,782 to 2,644 MB): the layers' backing stores, Core Animation's second stores and the
    recorded drawings (h8m2d).
  - **Pictures:** by day every settled and end picture base47's byte for byte, but two 10k ends by one level at one
    pixel; by Night the legend's and the scale bar's corners differ (recoloured on their own; Night on the GPU makes
    them the same again); hover differs by design (an area by a thicker outline, a lit marker drawn again on top).
  - **h8m2a's loose ends:** the double draw was the previous check's document put back (the editor's reload landing
    in the next check), and the flaky "drawn once at the end" check now counts the end's frame before the run loop
    turns: both fixed in the harness.
  - **Tests:** `InteractiveMap.pictureLayers` (7 checks: the layers' order and hosting, hover drawing no map layer, a
    change drawing only its layers, Map Detail redrawing all, the chrome put during a gesture, the margin, no layer
    stale on the screen); three mutations caught; every check's message as before but Night's bright-point count
    (15,687 against 15,696, the chrome); the Debug harness with no main-thread check fired. The agent's suite: 15 of 15
    three times. On the merged tree: 15 of 15 but one failure of a new check, `InteractiveMap.pictureLayers`' "no layer left stale" (the chrome 2 to 6 bytes; 1,809 of 1,810), which passed in two reruns of the harness, 1,810 of 1,810 each (h8m2c's to make firm). The owner by hand: 11 items (`h8m2b-report.md`), among them hover's
    outline, the chrome staying put, the edges, the terrain, Night's fringes and memory. Snapshot base49.
- **2026-11-25. Phase J's census and plan (j0; `j0-report.md`).** No code. The HIG and AppKit rules J follows, each cited
  with its date (S1 to S6 for Settings, SB1 to SB3 for sidebars, SF1 for search, L1, TY1 and the toolbar's); every window's,
  panel's and toolbar's state against them; the owner's Settings plan reconciled with today's 13 pages (its section 3's
  eleven under five headings, Sync, Applications, Database and Map Display placed); the toolbar's work with K; the steps (J1,
  J2a, J2b, J3a, J3b, K1, J4, J5, J6 and K5 beside the Map's steps; K2, J7, K3 and K6 after h8m3; J8, J9); and 20 decisions.
  Two bugs found on the way (Follow-ups). The owner answered on a page of their own the same day (`j-decisions.md`): 19 as
  recommended; D11 changed (the QSL-synced status and the log's name and count to the Map's status bar, space weather and
  the watch-list bell kept in the toolbar); D8 (the Map's toolbar in three groups) and D13 (task windows as normal windows)
  provisional, each built only after a rendered preview is approved, no toolbar section dropped and no way of placing a task
  window lost without the owner's say.
- **2026-11-28. Settings per Apple's guidelines (j1; `j1-report.md`).** From base49, eight commits on `spike/windowing`
  (one per change, the owner's rule of 2026-11-25), the agent cut off by the weekly usage limit from 2026-11-25 to 11-27.
  - **The split view (D1):** the window's content an `NSSplitViewController`; the sidebar (210 points, not collapsible) a
    source-list `NSOutlineView`, which gives the arrow keys, type-select, VoiceOver's outline and the sidebar's selection;
    the pages' names in one column (L1). HIG's model for Settings, a toolbar of panes (S5), doesn't hold 13 pages: the
    reason is written where the split view is made. The keyboard still lands on the page's first field at the open.
  - **The headings (D2's order only):** You (Station, Profiles), Logging (Editor), Connections (Online Accounts, Spot
    Sources, Applications, Sync), Data & Display (QSO Data, POTA, Map, Database, Map Display), App (Preferences), from the
    page table's new `group`; no page merged, split or renamed (J2a, J2b). Four strings new in the five tables.
  - **One width (D3, S3):** 720 points, the window's opening and least width; Profiles' six buttons, Database's backup and
    logbook buttons wrap (`ADIFWrapRow`) and a spot source's subtitle wraps, so none widens it (base grew it to 744 and
    758); Spot Configuration's own window keeps its 400 points (base grew it to 525). Resizable (long pages scroll); no
    minimise, zoom dimmed, no full screen.
  - **Search at the sidebar's top (D4, SF1),** its results in the list's place as h11b made them; its placeholder "Search"
    ("Search Settings" was cut short in French; retired).
  - **The title names the page (S1);** the Window menu keeps "ADIF Lint Settings". **The page shown last (S2):** a new
    view-state key, `settingsPage` (default `station`), read when Settings is made and written as a page is shown; only that
    page is made at the open. Every deep link lands where it did.
  - **The heading (D18, TY1, SB2):** a 36-point tile of the accent colour behind the page's symbol, the title in Title 1
    (22 points), the sidebar's symbols in the accent colour; tokens `theme::kHeadingTile`, `title1()`, `accent()`.
  - **A harness fix:** "Refresh List: TQSL's certificates listed" waited a fixed 0.1 s and failed (with the 7 checks after
    it) in 4 of 6 whole runs, never alone: the certificates came 0.17 s after Refresh List. It now waits for them, its
    message the same. Base passed it with the same wait; why J1's runs left less margin isn't known (h8m2c ran beside).
  - **Tests:** 7 checks added and 2 fixture lines (1,810 to 1,819), `adif_tests` 2,394 (the key's pin); three messages
    changed with their checks (the sidebar's label widths, its order, the search field's place) and five that quote the
    window's title or a width; every other message as base's in every mode; the ini as base's but `settingsPage`; four
    mutations caught (the title not following the page, the page not remembered, a page wider than 720, a group out of
    order); Release clean at every commit, the Debug harness with no main-thread check fired. The owner's preview:
    `j1/sheet.html`, every page before and after (the harness's window is never active, so the accent shows grey there).
    The agent's suite: 15 of 15 three times on the last commit. On the merged tree: 15 of 15 at the first run, 1,819 of 1,819 (containment 567, unopened 95, layout versions 90), `adif_tests` 2,394, the build with no warnings. The owner by hand: 10
    items (`j1-report.md`, section 6). Snapshot base50.
- **2026-11-28. The globe turned and the map's features drawn during a gesture (h8m2c; `h8m2c-report.md`; G5).** From
  base49 beside j1, merged after it; four commits on `spike/windowing`; the agent cut off by the weekly usage limit from
  2026-11-25 to 11-27.
  - **The owner's findings and decision:** the globe slid instead of turning (2026-11-23); every feature but the marks
    drawn during a gesture (2026-11-24); "Hybrid, but with restricting how soft the picture is ... a minimum threshold
    for sharpness" (2026-11-25).
  - **Flat maps:** the surface's layers (ground, map, sky) drawn for the view at each step, one drawing a display
    frame, the terrain from a cut of the relief never magnified past its pixels; the marks moved and scaled by their
    mover, hidden past twice their scale, drawn at a zoom's pause. The backdrop, the surface's mover and the layers
    round the moved picture are gone.
  - **The globe:** turned on the GPU (`Panels/Map/MapTurn.mm`, Metal). Two pictures of the map and sky layers, the
    region's (the view and a 256-point margin at 1.5 times its pixels) and, while the rim shows, the world's
    (Equirectangular, 2,048 to 10,240 wide), are wrapped onto the disc by a fragment shader (the orthographic
    projection's inverse, Catmull-Rom). A rule checked at each step (`turnCovers`): the disc's middle from the region's
    picture at a texel a device pixel or more, the rim at 0.9; a step it doesn't hold is drawn, sharp. The pictures are
    drawn in tiles while the Map is still, never during a gesture; the place under the pointer stays under it; the
    marks wait for the end. The globe zooms out to 0.25 (flat maps 1); a Home view below 1 opens at 1 on a flat map.
  - **Sharpness** (Tenengrad against the sharp frame blurred by half a pixel): every turned frame on 10k, 30k and 50k
    at nine zooms from 0.25x to 64x, default and heavy layers, above the threshold, none drawn; the thinnest margins
    heavy at 0.25x (0.781 against 0.773) and 16x on 50k (0.737 against 0.715).
  - **Speed** (ms a step, 10k to 50k, three rounds; base49 moved a picture, 0.1 to 3): flat maps 13 to 18 with the
    default layers, 26 to 41 at 4x with the heavy ones, a zoom step at 1x heavy about 100, one step in most heavy
    gestures 140 to 315 (most likely the relief's conversion), by Night 52 to 113; the globe turned 0.4 to 2.9; the
    globe where it is drawn instead 10 to 21 (default), 85 to 121 (heavy), 117 to 293 (default by Night). 100k, a
    stress line, the same shapes.
  - **Memory:** the globe's pictures at most some 400 MB while it shows (the region's 132 MB, the world's 280), none
    on a flat map; Metal's 16,384 limit never reached.
  - **Pictures at rest:** 664 of 696 base49's byte for byte; the 32 others end at another view by the owner's two
    changes (the place kept under the pointer; the floor keeping a pinch's 0.99988x).
  - **Tests:** 5 checks added and 23 changed to what is now true; "no layer left stale" counts a sample more than 2
    levels apart (the flake of base49 and base50); every other message as base49's in every mode; the ini as base49's;
    six mutations caught; each commit built clean and reverts alone; the Debug harness with no main-thread check
    fired. The agent's suite: 15 of 15 three times. On the merged tree: 15 of 15 at the first run, 1,824 of 1,824 (containment 567, unopened 95, layout versions 90), `adif_tests` 2,394, the build with no warnings. The owner by hand: 9 items
    (`h8m2c-report.md`), among them the globe's lower rate with many layers on, the first globe's pause, Night and
    memory. Snapshot base51.
- **2026-11-28. Settings' pages merged and renamed (j2a; `j2a-report.md`).** From base50 beside h8m2c, merged after it;
  seven commits on `spike/windowing`, one per change.
  - **Station & Profiles** (`station`): Profiles merged into `StationPage.mm` (it owns the key, the welcome and Your
    Station's section panel); `ProfilesPage` gone. Station Profiles' deep link lands on its group, in view;
    `showWelcome` focuses the callsign.
  - **Linting** (`linting`, D6; Settings plan Phase 6 step 1): `LintingPage.mm`, made when first shown, with the ADIF
    Version and ADX cards, Check Log (check on open) and Rules, whose link opens `docs/RULES.md` on the project's page
    through `ADIFOpenURL` (not installed with the plugin; Offline Mode refuses it, saying why). `adifCheckWeekly` a switch
    (TG1), its value's format unchanged.
  - **General** (`general`): `PreferencesPage` renamed `GeneralPage`. **Accounts**: Online Accounts' title.
  - **R19's aliases** in the page table (`settingspage::aliases`, `pageFor`, `groupFor`), read by `selectCategory:`,
    `showSetting` (which also takes a page key now) and the remembered `settingsPage` (written back under the new key
    when its page is shown); search finds a page by the title it had ("Profiles", "Preferences", "Online Accounts",
    which had no translations, so they are searched in English).
  - **A fix (base50 too):** opening Your Station's panel before Settings left Station's page hidden, so Settings opened on
    an empty page; `-page:` now shows the page it makes when that page is the chosen one.
  - **The count:** 13 pages after J2a (Profiles merged, Linting added); J2b's Reference Data gives 11, D2's own list.
    D2's and j0's "10" was a miscount.
  - **Tests:** 5 checks added and 2 fixture lines (1,819 to 1,826 alone); 13 messages changed with their checks, 4
    count-only; the ini as base's but `settingsPage`; four mutations caught (an alias removed, a remembered old key not
    mapped, a Linting control left on Editor, a search keyword dropped) and the fix's check fails without it; search's
    answers compared with base's in six languages; every commit built clean in order; the Debug harness with no
    main-thread check fired. The owner's preview: `j2a/sheet.html`. The agent's suite: 15 of 15 three times. On the
    merged tree: 15 of 15 at the first run, 1,831 of 1,831 (containment 567, unopened 95, layout versions 90), `adif_tests` 2,394, the build with no warnings. The owner by hand: 9 items (`j2a-report.md`, section 10). Snapshot base52.
- **2026-11-29. Reference Data (j2b; `j2b-report.md`).** From base52 beside h8m2d; seven commits on `spike/windowing`,
  one per change.
  - **The page** (`data`): QSO Data, POTA and Map merged into `Settings/Pages/ReferenceDataPage.mm` (the three files
    gone, their classes retired in `tools/check_layers.py`), in the plan's three groups: Lookups, Parks (with the outlines'
    switch as a row) and Map detail. POTA Parks' move between two pages is gone; the registry's `page::pota` and
    `page::map` too (`outlinesLocation` and `parkOutlinesOn` now on `data`; their keys unchanged).
  - **The rows** (Phase 4): `settingRow` (section 5's row, for J3a to share) and `downloadRow`: name, purpose, a pill
    with a new busy state (`UI/Pills`), one action; the reason in a status line under the row. `Manage…` shows park
    outlines' and map regions' parts under their rows, in place (HIG, Sheets). `Stop` only for map regions: the five other
    downloads keep nothing to cancel. Two fixes on the way: a park outlines download refused at once lost its reason;
    LoTW users' status stayed red after a failure. The pill's frame is now its layout box (pills elsewhere 2 points in).
  - **R19:** `pota` → `data` at Parks and `map` → `data` at Map detail, from a deep link, `selectCategory:` and a
    remembered `settingsPage`; search finds "QSO Data", "POTA" and "Map" (each language's own).
  - **Tests:** 13 checks and 19 fixture lines (1,831 to 1,863); 5 messages changed with their checks, 3 by counts or
    wording only; the ini as base's but `settingsPage`; seven mutations caught; search's first answers compared with base's
    in six languages; every commit built clean in order; the Debug harness twice with no main-thread check fired. The
    harness run with the display asleep is napped by macOS (App Nap): Map Detail's "Checking..." held late in a run is
    that, so `Settings.downloads` holds an activity while it runs. The owner's preview: `j2b/sheet.html`. The agent's suite:
    15 of 15 three times. On the merged tree: 15 of 15 at the first run, 1,863 of 1,863 (containment 567, unopened 95, layout versions 90), `adif_tests` 2,394, the build with no warnings. The owner by hand: 9 items (`j2b-report.md`, section 10).
    Snapshot base53.
- **2026-11-29. Settings' rows (j3a; `j3a-report.md`).** From base53 beside h8m2d; fifteen commits on `spike/windowing`,
  one per change.
  - **The row:** `settingRow` makes an `ADIFSettingRow` (a 13-pt medium name, a 12-pt secondary note where D5 says, the
    control trailing at 260 or a mini switch, a hairline between rows) on Station & Profiles, Editor, Linting, General, Map
    Display and Database, and Reference Data's Region and Detail. `toggleRow` is gone; `field` is left for J3b's pages. A
    note beside a 260-point control runs under the whole row (a long one had squeezed into the name's column).
  - **No colons:** none in Settings, J3b's pages included (`{label}:` retired; a check walks all eleven pages).
  - **The dimming rule:** a row that can't be used dims its name and note and says why (`setAvailable:reason:`), in place
    of Map Display's own loop; "Labels show" dims with its switches.
  - **Header switches as rows:** General's Night Mode, Offline Mode and Slow Network Connection, Database's Recorded Spots
    and Backup & Restore; their keys and identifiers unchanged, VoiceOver naming each by its row.
  - **Buttons and questions:** button rows trailing (Check Now on its own row); Database's Delete and Restore as sheets on
    the Settings window, marked destructive, Cancel not the default (AL1).
  - **The rest:** the ADIF version's "Each log's ADIF_VER" (every choice whole in six languages); Station & Profiles' second
    hairline gone; Your Station keeps its callsign and grid as typed, its Save gone (the agent's recommendation, its own
    commit to revert alone: the owner's call); search finds the outlines' switch and every switch by its row's name.
  - **Tests:** 10 checks added (1,863 to 1,873); 2 messages changed, both counts; the ini as base's byte for byte; nine
    mutations caught; search's answers compared with base's in six languages ("On the map" now finds the outlines' switch
    first, "Map" still Map detail); every commit built and passed its surfaces; the Debug harness with no main-thread check
    fired. `j3a_rename.py` makes its two edits in `InteractiveMap/` (h8m2d's files). The owner's preview: `j3a/sheet.html`,
    English and German pairs. The agent's suite: 15 of 15 three times. On the merged tree:
    15 of 15 at the first run, 1,873 of 1,873 (containment 567, unopened 95, layout versions 90), `adif_tests` 2,394, the build with no warnings. The owner by hand: 9 items (`j3a-report.md`, section 10). Snapshot base54.
- **2026-11-30. The globe's pictures made during a gesture, the ground's memory (h8m2d; `h8m2d-report.md`; G5).** From
  base52 beside j2b and j3a, merged after them (its files apart from theirs); four commits on `spike/windowing`, the
  benchmark's first, then a part each.
  - **The owner's answer (2026-11-28):** "slower and sharper steps is the ask for map": `turnCovers` kept as it is,
    the world's picture not let nearer the middle; a step the pictures don't cover is drawn, sharp.
  - **A, merged:** the region made again during a gesture where the turn is heading, in pieces between the run loop's
    events (4 ms between steps, 6 at rest, each piece sized by the last ones), from shapes thinned to half a texel and
    cut to each tile, and taken for the turn once it covers the view (the one it replaces kept, for a gesture that
    turns back); the turn's Metal layer keeps three drawables. Held arrow keys (default layers, 30 repeats): 27 turned
    at 0.25x, 22 to 28 at 0.5x, 25 to 27 at 1x (base52 15, 4 and 1); a half-way-round drag at 1x 118 to 126 of 177
    (12); the 50k heavy log's pictures made with no hold over 50 ms (33.4 at 0.25x, 32.7 at 1x; base52 1,323 and 90).
    The heavy layers' region takes 2 to 4 s to make, so their held keys stay mostly drawn; their 1x pictures take 3
    to 4 s to make (base52 3.1, holding the main thread up to 1.3 s at a time). Turned frames from a region made ahead
    pass the sharpness threshold (Tenengrad 0.833 and 0.945 against 0.783).
  - **D, merged:** the ground hidden, its contents let go, whenever it isn't the base map: IOSurface 105 to 376 MB
    less, the footprint 199 to 475 MB less (10k to 50k); on the screen a level apart under the translucent marks in
    places (4 pixels past 2 levels), drawn through a parent the same bytes; its commit reverts alone.
  - **F, merged:** the band counts, the parks' filter and the park places mark nothing when set unchanged.
  - **Built, measured and not merged** (their code kept in the trail): **B**, Night as a Core Image chain on the GPU (a
    flat map's Night step 52 to 115 ms to under 10; the translucent fills 4 to 40 levels apart); **C**, the terrain's
    levels as grey images (a heavy flat end 177 to 227 ms to 25 to 64; on the screen up to 15 levels apart); **E**, the
    parks' badges as images (some 3,000 pixels a picture past 2 levels off edges; the globe's commit 60 to 197 ms).
  - **Pictures at rest:** drawn through a parent, 92 of 92 and 88 of 88 settled pictures base52's byte for byte; the
    ends that differ end at another view (a step count; the globe's pan, whose distance depends on the scenarios run
    before it, base52's own too).
  - **Tests:** 3 checks added (the held keys, the world's slices, the setters) and 2 changed to what is now true (the
    drag's margin, Map Detail's regions); every other message base52's but a clock's, a port's or the sun's; the ini
    as base52's (86 of 86 dumps); three mutations caught; each commit built clean; the Debug harness with no
    main-thread check fired. The agent's suite: 15 of 15 three times (1,834 of 1,834 on base52). On the merged
    tree: 15 of 15 at the first run, 1,876 of 1,876 (containment 567, unopened 95, layout versions 90), `adif_tests` 2,394, the build with no warnings. The owner by hand: 5 items (`h8m2d-report.md`, section 6; the pictures on `h8m2d/sheet.html`),
    B and C each a yes or no. Snapshot base55.
- **2026-11-30. h8m2d's fix: the terrain over the globe's turned tiles with no land (the lead; G5).** The owner's report,
  by hand on base55: dragging the globe (High contrast, Day and Night, the terrain on, 2x) showed grey blocks over the
  ocean, stepped along tile edges, where the sharp frame has none.
  - **Cause:** h8m2d cuts each tile's shapes to the tile (`turnBasePath`), so a tile with no land has an empty land
    path; `drawRelief` clipped the terrain to it, and Quartz clips nothing to an empty path (checked alone, 2026-11-30).
    The terrain's shadow image, drawn in Multiply over the tile's clear ocean (left for the shader), painted its white
    (the flat sea's 128) there: some 65% white over the ocean, the screenshot's colours to a level or two.
  - **Fix:** `drawRelief` returns for an empty land path; `hatch:within:` for an empty area (the same kind: a worked
    area whose box reaches a tile and whose outline doesn't). One commit on `spike/windowing`.
  - **Shown:** the benchmark's set "sharp" at 2x on the heavy layers (10k), the turned frame against the sharp one: base55
    40.3% of the pixels more than 32 levels apart, the fix 2.2% (the strokes' resampling, the rim's world picture, and
    the shader's lit ocean 4 to 9 levels from Core Graphics' gradient, as since h8m2c); the pictures in the trail's
    `turnfix/before-after.png`.
  - **Tests:** 1 check added (`Gestures.mm`: the turn's pictures over the open North Pacific, the ocean's texel the same
    with the terrain off and on, Hawaii's land opaque; by a hook, `turnTexelsForTests:lat:`); with the terrain's guard
    taken out it fails. h8m2d had compared turned and sharp frames on the default layers only (the terrain off), so
    neither its checks nor the lead's review saw it. On the merged tree: 15 of 15 at the first run, on the fix's worktree, whose tree is the merged tree's (d73594e); 1,877 of 1,877 (containment 567, unopened 95, layout versions 90), `adif_tests` 2,394, the build with no warnings. Snapshot base56.
- **2026-12-01. Settings' last four pages, reordering without a pointer (j3b; `j3b-report.md`).** From base55 (c04f4dc),
  merged onto base56 (its one shared file, `MapLayers.mm`, a comment apart from the fix); eighteen commits on
  `spike/windowing`, one per change.
  - **Rows:** Accounts, Spot Sources (and its node sheet), Applications and Sync are `settingRow`s; `field`'s 18 calls
    gone with it. Each card's switch is its first row, named as the card (the pill says Off while off); Applications'
    two options and Sync's autostart are switches; buttons trail. Sync's Remove Pipeline is an `NSAlert` sheet,
    `hasDestructiveAction`, Cancel not the default; `ADIFLINT_TEST_CONFIRM` is gone.
  - **Reordering without a pointer:** Option-Up and Option-Down, Space and the Right and Left Arrows on a heading; the
    heading's menu with Move to Top and Move to Bottom, off at the ends; VoiceOver's actions on the card saying "QRZ.com,
    position 2 of 17"; each move writes what a drag writes. A disclosure triangle (AppKit's) at the leading edge.
    Clocks the same with Option-Left and Option-Right. Headings and clocks are Tab stops only with keyboard navigation
    on (as the Map's are; always on broke h12a's first-key-view check): the owner's call.
  - **Fixed:** a card dragged in Spot Configuration (a panel) scrolled Settings' window. The owner's two cleanups: a
    group dimmed for one reason says it once (Map Display's Spots: 9 lines to 1); a one-row card says its name once
    (General). The Map's texts name Reference Data (by `j3b_rename.py`).
  - **Cost:** Settings' signposts, base against the tip: Accounts' rebuild +5.5% (29.3 to 30.9 ms), a status's arrival
    +10%, Settings' opening +11%, an account's card opened +13%, `showSetting` +21% (the rows and the groups' reasons).
  - **Tests:** 13 checks added and 5 messages changed as intended (1,876 to 1,889 on base55); every other message base's;
    the ini 88 of 88 as base's; 13 mutations caught; each commit built clean and its surfaces run; Debug 1,889 of 1,889
    with no main-thread assert; search in six languages changed only where a card's entry now names its switch; every
    page 474 wide at 720 points in six languages. Base's TQSL checks waited a fixed 0.1 s and failed twice under load:
    commit 18 waits for their state, as J1's 3ef6459 did. The agent's suite at its tip: 15 of 15 three times. On the
    merged tree: 15 of 15 at the first run, 1,890 of 1,890 (containment 567, unopened 95, layout versions 90), `adif_tests` 2,394, the build with no warnings. The owner by hand: 11 items (`j3b-report.md`, section 10; the pictures on
    `j3b/sheet.html`). Snapshot base57.
- **2026-12-01. The Operating Console's toolbar (k1; `k1-report.md`; D7 (a), G9).** From base57 (001543c), beside
  h8m2e; five commits on `spike/windowing`, one per change.
  - **The toolbar:** `console.toolbar`, unified with the title bar, icons only, not customisable, nothing autosaved
    (`Windowing/ConsoleToolbar.{h,mm}`). Given to the window before its saved frame (`ADIFLoggingLayout`) is
    restored, so that frame keeps its meaning; the content is the toolbar's 20 points shorter (macOS 27.2). The
    window's least content is unchanged, every frame at least its panels' least size in each of the 13 layouts.
  - **Leading, the layout menu** (`console.toolbar.layout`): Console Layout Options' own `NSMenu`, not a copy, named
    for the layout in force (from `saveSettings` and a language change). AppKit makes an `NSMenuToolbarItem`'s menu
    its menu form's submenu, and raises for a menu already in the menu bar: the item gives a form of its own, which
    pops up the same menu (`ADIFConsoleLayoutItem`, private to its file).
  - **Centre, the panel buttons** (`console.toolbar.panels`, each `console.toolbar.<panel id>`): an
    `NSToolbarItemGroup`, selectAny, one per panel with the table's flag (`mapToolbar` renamed `toolbar`; the seven
    the Map shows), lit from `panels::shown` on `ADIFPanelShownNotification` and at each validation; a click is
    `panels::toggle`. The first into the overflow menu, as "Panels" with the Panels menu's Show and Hide items
    (`panels::menu`, the Panels menu's builder). The Map keeps its own buttons until K2.
  - **Centred, and the title:** without centring, AppKit gives the title every point and both groups sit at the
    trailing edge; centred, it shortens a long title where the room is short (Spanish's "Consola de operación" at
    the least width). Kept centred; `lang_layout` lists a shortened window title as SHORTENED, not a failure (HIG:
    titles under 15 characters; J4 retitles). The other way's pictures: the trail's `k1/alternative-trailing/`.
  - **Tests:** 22 checks added (7 in `OperatingConsole.mm`; 15 in `PanelTable.mm`: the buttons as a route, and
    `agreeAfter`'s new place after all 270 commands); 6 messages changed as intended (four frame heights 20 points
    lower, the panel table's two command counts); every other message base's; the ini 88 of 88 as base's, and the
    defaults hold no toolbar key; 4 mutations caught; each commit built clean; Debug 1,912 of 1,912 with no
    main-thread assert; `lang_layout` reaches every window's toolbar. The agent's suite: 15 of 15 three times. On
    the merged tree: 15 of 15 at the first run, 1,912 of 1,912 (containment 567, unopened 95, layout versions 90), `adif_tests` 2,394, the build with no warnings. The owner by hand: 7 items (`k1-report.md`, section 10; the preview in
    `k1/preview/`, the pictures on `k1/sheet.html`). The guide's picture of the console waits for the docs pass.
  - **Found, not changed:** frames go under their panels' least sizes when a window with a layout is made smaller
    (base's too: the console fits frames only as it builds them); which panels get a console button (the Map and
    Sync Activity have none) is the owner's once K2 takes the Map's away; only macOS 27.2 was seen. Snapshot base58.
- **2026-12-02. The console's frames and the plugin's own menus (j4a; `j4a-report.md`; J4's first half: V1, PD1, A1,
  D15, M2, G11).** From base58 (513f6be), beside h8m2e and j3c; seven commits on `spike/windowing`, one per change.
  - **VoiceOver:** each frame an accessibility group named by its panel; after a rebuild that changed what the
    console shows, one `NSAccessibilityLayoutChangedNotification` naming the frames changed.
  - **The header's context menu is its ⋯ menu,** one builder; a right-click or Control-click anywhere on a header
    (its label, tabs and controls too) brought there by the console's window; VoiceOver's Show Menu the same.
  - **20 × 20:** the close button and ⋯ 20-point squares round their old centres, the menu 20 high; the header's
    rule, which lay over the controls' feet and took their clicks, never hit. The headers' pixels unchanged.
  - **"{Panel} Settings..."** (D15): the panel table's `settings`, a page key (QSO Station & Profiles, the Map Map
    Display, Activations & Spots Spot Sources, Sync Activity Sync); `panels::showSettings`, the shell's.
  - **Headings** (M2): `ui::menuHeading`, section headers on macOS 14, in title case (Standard Layouts, Operating
    Layouts, Visible Panels); the ADIF Lint menu's keep their titles; the command titles unchanged (D17).
  - **Validation** (G11): the Panels menu, Console Layout Options and the frames' menus by `validateMenuItem:`,
    their `autoenablesItems = NO` gone; a key equivalent runs only while its item is enabled. j0 1.7's constraint
    verified in Nextpad++ 1.1.3's binary: its plugin menu's items target `NppPluginManager`, which validates
    nothing, so the plugin's validation sees only its own items.
  - **Language:** a frame's tooltips, VoiceOver names, menu of panels and tabs follow a language change
    (`retitle`); the first version rebuilt the frames instead, and PanelHosts' containment check caught English
    window titles beside German names.
  - **Tests:** 21 checks added; 2 messages changed in the full run (the panel table's command counts, 270 to
    284) and 11 in containment (PanelHosts' language checks, now German, as intended); the ini 88 of 88 as base's;
    6 mutations caught; each commit built clean; Debug 1,933 of 1,933 with no main-thread assert. The agent's
    suite: 15 of 15 three times. On the merged tree: 15 of 15 at the first run, 1,933 of 1,933 (containment 567, unopened 95, layout versions 90), the build with no warnings. The owner by hand: `j4a-report.md` section 8, the
    pictures on `j4a/sheet.html`.
  - **For the owner:** HIG would hide a context menu's unavailable items; they are dimmed, as the ⋯ menu's. K2:
    the Map's frame item is "Interactive Map Settings..." (Map Display); K2 may put "Map Display..." in the Map's
    own More menu. Snapshot base59.
- **2026-12-02. Remove asks first in Settings (j3c; `j3c-report.md`; the owner's answers of 2026-12-01 to J3b's open
  calls, `j-decisions.md`).** The owner: "Yes, ask before remove" (taken as every Remove of something you made, said so
  to the owner); J3b's Tab stops on card headings and clocks kept (only with keyboard navigation on); the console's
  title kept, "Operating Console". From base58 (513f6be), beside h8m2e and j4a; five commits on `spike/windowing`.
  - **One question:** the base page's `ask:details:action:from:then:`, its sheet on the window of the control that
    asks (Settings', Spot Configuration's for its lent section, the console's when docked); Database's and Remove
    Pipeline's pass their button.
  - **Each Remove asks,** naming the thing and saying what goes with it (checked against the code): an account (its
    saved sign-in, the functions whose pills need it; Look up's next callbook), a cluster node (its spots, login and
    commands; New QSO's next node), ClubsOTA added without its account (it leaves the list only: its spots aren't
    cleared, so the words don't claim it), an application (what it sends, its settings, New QSO's radio), a
    pipeline's log file and a step. Answered Remove, each removes exactly what it removed before, the thing found
    again by identity (service and label, id, file, a step's text nearest its place).
  - **Escape in every language:** NSAlert gives Escape only to a button titled "Cancel" in English (measured on
    macOS 27.2: "Abbrechen" got no key), and Remove takes no Return: every Settings question answered no key in the
    five other languages. `ask:` now gives Cancel Escape itself.
  - **Tests:** 14 checks added (a part of its own, `Settings.removes`, last in the full run); no message of base's
    changed in any mode; the ini as base's but the last dump, after the new part; 3 mutants (5 changes) caught;
    each commit built alone; Debug 1,926 of 1,926 with no main-thread assert. One Map harness line pressed a
    node's Remove: `SCRATCH/j3c_edit.py` answers its sheet. The language tables merged with j4a's three ways. The
    agent's suite: 15 of 15 three times. On the merged tree: 15 of 15 at the first run, 1,947 of 1,947 (containment 567, unopened 95, layout versions 90), the build with no warnings. The owner by hand: `j3c-report.md` section
    10, the pictures on `j3c/sheet.html` (the window-with-sheet pictures composed: macOS 27.2 gives no picture of a
    sheet's own window).
  - **Found, not changed:** ClubsOTA's Remove doesn't stop its feed until the feeds restart; application ids are
    reused while a removed one stays in pipelines' sources; `spotsOrder` keeps a removed node's key; Remove
    Pipeline leaves its keys in the ini; Station & Profiles' profile Remove and General's shortcut Remove don't ask
    (put to the owner); Japanese "Lookup" reads 検索結果. Snapshot base60.
- **2026-12-02. The Map's Night on the GPU (h8m2e; `h8m2e-report.md`; G5; the owner's B of 2026-11-30).** From base57
  (001543c), beside k1, j4a and j3c; merged onto base60 (none of its nine files changed since base57); four commits on
  `spike/windowing`, the benchmark's first.
  - **Night on the GPU:** h8m2d's "native" chain (sRGB's tone curve, the Night matrix, back to linear, the screen's
    primaries) as `contentFilters` on three views: the picture's frame (the turn's too), hover's and the chrome's. The
    layers by Night are the day's: the moved layers layers again, the ground with its margin, the Night bitmaps and
    `nightPixel` gone; the turn's shader no longer recolours, so Night is applied once (no flash, no double red).
  - **Through a parent:** `isDrawingToScreen` can't tell the screen from a drawing through a parent, and
    `contentFilters` don't reach one (both measured); the screen's drawing is told by `drawLayer:inContext:`
    (`drawForScreen:`). Export PNG, Copy Map and pictures through a parent by Night follow the screen: the same
    groups, recoloured by the same filters through a `CIContext`.
  - **A bug of base57's fixed** (since h8m2b): Export PNG and Copy Map drew hover's and the selection's parts with
    nothing lit, so the translucent fills were drawn three times; an export by day is lighter for it, as the screen.
  - **Measured** (three rounds against base57, 100k once): by Night a flat map's steps 81 to 99% faster (a heavy drag
    1,410.6 to 30.3 ms on 10k, 4,823.6 to 39.3 on 50k); the ends by Night 76 to 117 ms to 8 to 18 (default layers),
    1,586 to 106 (heavy); by day nothing slower than the spread; the memory by Night as by day (54 to 330 MB above
    base57's Night, whose moved layers kept no store). The look by Night within h8m2d's envelope; every picture at
    rest by day base57's byte for byte. The set "sharp": by day each share base57's, by Night 0.24 to 14.8% past
    32 levels (base57 1.4 to 45%).
  - **Tests:** 6 checks added (signposts, draw counts, state, one texel compare against day; base57 fails all six);
    every other message base's; the ini 88 of 88; 4 mutations caught; each commit built clean; Debug 1,896 of 1,896
    with no main-thread assert. The agent's suite: 15 of 15 three times. On the merged tree: 15 of 15 at the first run, 1,953 of 1,953 (containment 567, unopened 95, layout versions 90), the build with no warnings. The owner
    by hand: 7 items (`h8m2e-report.md` section 6), the pictures on `h8m2e/sheet.html`.
  - **Found, not changed:** the zones' borders drawn as chords on the globe; the turn's edge shadow over the fills
    (up to 1.9% past 32 levels by Night); the benchmark's byte-exact "held" test calls the lines layer stale by
    Night (the window server re-filters it by at most 5 levels); a by-day end's commit after Night 1 to 2 ms slower,
    not reproduced alone; the code relies on AppKit calling `drawLayer:inContext:` (the checks would catch it).
    Night Mode's `layerUsesCoreImageFilters` (`UI/Night.mm`) is the window tint's, untouched. C (the terrain's grey
    images) stays with the owner. Snapshot base61.
- **2026-12-02. The panels' windows (J4b; `j4b-report.md`; j0's J4, its J4b part; D14 (a)).** From base61 (990c718),
  beside k5, j3d and h8m2f; three commits on `spike/windowing`, one per change. The weekly usage limit stopped the
  agent on 2026-12-03 after its three suites; the lead integrated it on 2026-12-04.
  - **Titles:** every panel's window is titled by its panel host from its entry, in the language chosen and again on
    each change (`ADIFLanguageChangedNotification`), its content and frame following (`console::retitle`); eight
    windows (QSO, Log Table, Activations & Spots, Elmer, Sync Activity, Clocks, Spot Configuration, Your Station)
    kept the language they were made in before. The Map's module titles its own (`Spec::ownTitle`, K2's to retire).
    PanelHosts' containment language check (G2) turned round: every window retitled, no "set once" branch.
  - **The keyboard:** `makeHost` sets `becomesKeyOnlyIfNeeded` on an operating panel's `Panel` or `FloatingPanel`
    (the Static Map, QSO Details, Elmer); the panels people type in were normal windows already.
  - **Clocks** a normal window (`HostKind::Window`, level 0, minimise on, tabbing off; D14 (a)): it goes behind
    Nextpad++'s window and is in the window cycle. It has no frame autosave name, before or after (only the
    console has one): it keeps its place within a run and opens centred after a launch (G22, put to the owner).
  - **Tests:** 3 checks added in full (the five languages and back; each panel's window by what it takes; Clocks'
    window), 2 in containment (Clocks' place kept; a menu line), 9 containment messages changed ("set once" to
    "retitled"); every other message base's; the ini 89 of 89; 4 mutations caught (Clocks' place lost in place of an
    autosave name it never had); each commit built clean and reverts alone. The agent's suite: 15 of 15 three times.
    On the merged tree: 15 of 15 at the second run (the first 14 of 15: the known clipboard flake, the Mac's pasteboard count 1,425 to 1,426), 1,956 of 1,956 (containment 569, unopened 95, layout versions 90), the build with no warnings. The owner by hand: 6 items (`j4b-report.md` section 8), the pictures on
    `j4b/sheet.html`.
  - **For the owner:** Clocks' place after a restart (G22: an autosave name, or the arrangement's `windows`, the
    report's recommendation); Clocks' minimise button. **Found:** Sync Activity has no translation in any table;
    task windows' panels (Bulk Edit, Enrich, QSO Fields, the Record panel) are J6's. Snapshot base62.
- **2026-12-03. A station profile's Remove asks first (J3d; `j3d-report.md`; the owner's answer of 2026-12-02: "yes,
  before a profile is removed, it should ask"; General's shortcut Remove stays).** From base61 (990c718), beside j4b, k5
  and h8m2f; one commit on `spike/windowing`, merged onto base62 (none of its files changed there).
  - **The question:** the base page's `ask:details:action:from:then:`, a sheet on Settings' window (Your Station's panel
    never holds the profiles), naming the profile and saying what goes with it (station fields, Station Facts, LoTW
    upload settings, logbook account choices; QSOs logged keep theirs) and, for the profile in use or the default, what
    follows. Answered Remove, it removes what it removed before, the profile found again by its name; Cancel keeps
    everything. Five strings in the five tables.
  - **Tests:** 5 checks added at the end of `Settings.removes` (Cancel keeps the profiles file and the ini byte for
    byte; from Your Station's panel; the words by in use and default; the list rebuilt while it asks; the profile in
    use removed); no message of base's changed in any mode; the ini as base's but `settingsPage` after the part; 3
    mutations caught; Debug 1,958 of 1,958 with no main-thread assert; the page's pixels base61's. The agent's suite:
    15 of 15 twice (the usage limit stopped its third). On the merged tree: 15 of 15 at the first run, 1,961 of 1,961 (containment 569, unopened 95, layout versions 90), the build with no warnings. The owner by hand:
    5 items (`j3d-report.md` section 10), the pictures on `j3d/sheet.html`.
  - **Found, not changed:** Your Station's Profile in use isn't refilled after a Remove, Add, Duplicate or rename that
    changes neither the one in use nor the default (a stale segment then chooses another profile); `qsoProfile` keeps a
    removed profile's name, so one added later with it is in use unasked (the owner's call); Japanese and Korean
    details joined by a space, as J3c's. Snapshot base63.
- **2026-12-02. The plugin's chores through `NSBackgroundActivityScheduler` (K5; `k5-report.md`; j0's K5).** From
  base61 (990c718), beside j4b, j3d and h8m2f; two commits on `spike/windowing`, one per chore, merged onto base63 (none
  of its files changed there). The usage limit stopped the agent before its suites; the lead's merged suite stands for
  them.
  - **One helper**, `Foundation/Chores.{h,mm}`: a scheduler per chore (`org.nextpad.adiflint.chore.<name>`), its
    block handed from the system's queue to the main thread, a run on its way when stopped doing nothing, `shouldDefer`
    asked only while the run lasts, the completion called once; test entries by the runtime.
  - **The database's chore** (`database`, hourly, half an hour either side) in place of `gTimer`: the same work (old
    spots removed, a backup when a day has passed), the backup left due when the system asks to defer; the first run
    still a minute after start (a `ui::after`: the scheduler's first is 30 to 90 minutes away).
  - **The weekly ADIF check's chore** (`adifcheck`, asked daily, half a day either side; the lead's call on the agent's
    reason: a weekly one the system may run early would skip a week): looks when a week has passed, as the start
    does; off and on with `adifCheckWeekly` without a restart; stopped at NPPN_SHUTDOWN. The harness's look reads
    the fixtures (`ADIFLINT_FAKE_LOOKUP_DIR`), never the network; its database and backups are the run's own folder.
  - **Tests:** 10 checks (the surface `Chores`); every other message base's; the ini as base's but `adifCheckWeekly`
    and `dbAutoBackup` written at their defaults by the part's switches; 3 mutations caught (one by the Debug assert);
    Debug 1,963 of 1,963 with no main-thread assert. On the merged tree: 15 of 15 at the first run, 1,971 of 1,971 (containment 569, unopened 95, layout versions 90), the build with no warnings.
  - **Found, not changed:** Solar's 15-minute fetch stays a `ui::every`; the LoTW users list's weekly refresh and
    Sync's hourly outbox prune could be chores; the backup holds the main thread while SQLite copies (as before);
    switching the weekly look on doesn't look at once when a week has passed (a line, if the owner wants it).
    Snapshot base64.
- **2026-12-05. The terrain kept as grey images (h8m2f; `h8m2f-report.md`; G5; C, the owner's "try the terrain
  greyscale images" of 2026-12-02).** From base61 (990c718), beside j4b, j3d and k5; four commits on
  `spike/windowing`, merged onto base64 (`Parts.h` merged three ways; its other nine files unchanged there). The usage
  limit stopped it on 2026-12-03; it went on from 2026-12-04.
  - **Found:** every kept form (grey of any curve, RGB) is base's bytes drawn by CoreGraphics, but on the screen Core
    Animation shrinks a grey or RGB image with the GPU's filter and has CoreGraphics expand and shrink an indexed one
    on the CPU: enlarged, the same pixels; shrunk (a flat map from 1x to about 3x), up to 33 levels apart whatever the
    colour space (h8m2d's 15 levels were the shrinking).
  - **Built, the hybrid:** the full image's shadows and light kept as grey images (`ReliefKept`, 64 MB, made the
    first time the screen draws the terrain) and drawn for the screen where Core Animation enlarges the terrain; the
    indexed images where it shrinks it and wherever CoreGraphics draws (through a parent, Export, the turn's tiles:
    drawn there from the kept ones, an edge row was a level or two off, not found); the kept bytes mapped and given
    back when the terrain is turned off (malloc had kept the freed 64 MB).
  - **Measured** (three rounds against base61): every picture at rest and every end base61's, on the screen and
    through a parent (the 50k terrain and matrix sets 32 of 32 each); a heavy flat map's ends at 4x 180 to 210 ms to
    20 to 80 on 10k (drag 22, pinch 80, wheel 54, held keys 20), 180 to 225 to 26 to 174 on 50k; a heavy 4x
    gesture's longest step 190 to 193 ms to 31 to 35; nothing slower than the spread; 64 MB more while the terrain
    is on, none after.
  - **Tests:** 5 checks added (`InteractiveMap.terrain`); every other message base's; the ini 89 of 89; 6
    mutations caught; Debug 1,958 of 1,958 with no main-thread assert; 0 warnings. The agent's suite: 15 of 15 in
    three runs of four (the third failed Sync Activity's "New QSO follows the radio", before the Map opens: a
    flake). On the merged tree: 15 of 15 at the second run (the first failed only the clipboard check: something on the Mac copied), 1,976 of 1,976 (containment 569, unopened 95, layout versions 90), the build with no warnings. The owner by hand: 5 items (`h8m2f-report.md` section 16),
    the pictures on `h8m2f/sheet.html`.
  - **Found, not changed:** where the screen shrinks the terrain base's time stays (no kept form looks as base's
    there); the edge row through a parent, to find before Export or the turn's tiles use the kept images; the rule
    measured on the Retina screen only (on a scale-1 screen the speed-up starts about 6x); the cost of making the
    kept images at the first drawing not measured apart; a mapped block stays mapped if `CGDataProviderCreateWithData`
    ever fails (the lead's reading; Apple's page doesn't say). Snapshot base65.
- **2026-12-05. Type and colour tokens, and no status by colour alone, outside the Map (J5; `j5-report.md`; G8,
  decision 9; j0's J5).** From base64 (8945182), beside h8m2f; six commits on `spike/windowing`, one per change, merged
  onto base65 (`Parts.h` merged three ways, `CMakeLists.txt` by hand: two harness files and Core Image for the harness;
  its other files unchanged there). Commit 6 uses commit 1's tokens: reverting commit 1 takes commit 6 with it.
  - **Type:** tokens from `preferredFontForTextStyle:` (macOS 11; macOS has no Dynamic Type, so fixed sizes),
    `largeTitle` 26 to `caption2` 10 and `monospaced(style)`; every literal size outside the Map on one. Seen: each
    sheet's title 17 bold, group and chart headings 15 semibold (14), Awards' section titles 15 (16), QSO Details'
    call 22 bold (20 semibold), a capability pill's text 11 regular (11 medium).
  - **Colour:** `separator`, an inset card's fill, edge and band, a lifted card's shadow and the Static Map's three
    as tokens; one hex helper, `theme::srgb` (Charts', Awards' and BadgeArt's gone). No colour changes in light or
    dark; with Increase Contrast an inset card's edge 1.38:1 to 3.29:1 against its fill (light), 1.13:1 to 4.41:1
    (dark).
  - **States:** `ui::stateSymbol`: ready an empty circle, in use a check in a circle, needs attention a triangle,
    off a circle with a bar (SF Symbols of macOS 10.15); a capability pill 14 points wider for it; Sync Activity's
    dots the symbols; VoiceOver says each state, translated (it was English in every language).
  - **Add N Queued QSOs** one whole string per plural form, the old pieces retired.
  - **The owner's answers of 2026-12-05:** Clocks' smallest label stays 9 points (below HIG's 10); Operating Aids'
    sizes on the text styles: Small 11 and Medium 13 as they were, Large 16 to 17 (Title 2; the lead's mapping), the
    headings 10, 12 and 15 as they were; 17 fits in the five languages.
  - **Tests:** 11 checks added (the text styles' sizes, QSO Details' call, 31 pills and 4 source states, the aids'
    sizes, the appearance matrix); every other message base's but four sizes J5 changes (Settings' document, Log
    Summary's charts and their Export PNG, the Awards window); the ini base's in every mode; 4 mutations caught (a
    pill tinted only, a source with no words, a token's size, Large at 16); Debug 1,982 of 1,982 with no main-thread
    assert; 125 pictures in light, dark and Night, each difference J5's or a clock's; `lang_check` 3,339 of 4,155
    translated in each table. The agent's suite: 15 of 15 three times. On the merged tree: 15 of 15 at the first run, 1,987 of 1,987 (containment 569, unopened 95, layout versions 90), the build with no warnings. The
    owner by hand: 6 items (`j5-report.md` section 10, Increase Contrast among them: no program can set it), the
    pictures on `j5/sheet.html`.
  - **Found, not changed:** run alone, `Editor.settings` throws when Settings opens on another page (base64's too);
    90 plain `systemFontSize` and `smallSystemFontSize` uses in 26 files could move onto the tokens; direct system
    colours remain in files outside the step; a check failing a new literal size or colour outside the theme. The
    Map's sizes and colours are listed for h8m3 and K2. Snapshot base66.
- **2026-12-06. `cmdMap()` in parts, the Map's window asked of its host (h8m3a; `h8m3a-report.md`; G1, G5's structure,
  G26; the Linkage follow-up).** From base66 (42992b6), beside j6a; fifteen commits on `spike/windowing`, one per
  change, merged onto base66 as they were (`CMakeLists.txt`: three Map files added).
  - **The parts:** `cmdMap()` (`MapWindow.mm`) is 40 lines making the window from eight parts, each a maker in its own
    file: `makeList` (`MapList`), `makeHeader` and `placeHeader` (`MapHeader`, the pair K2 swaps whole for the
    `NSToolbar`), `makeSidebar` (`MapSidebar`), `makeSelectedPanel` (`SelectedPanel`), `makeFloatingControls`
    (`MapFloatingControls`), `makeFooter` (`MapFooter`), `makePanes` (`MapPanes`), and the window and the map view
    (`MapWindow`, file-private). Makers, not controllers: about 188 of `mw`'s fields are still read across the Map's
    files (the report's section 3 names each field's part).
  - **The host:** `mw.window` gone; the Map's window is asked of its host and every "made yet?" test asks `mw.host`,
    as H6c did for the other panels. `ADIFMapPanel` is `ADIFFloatingControlsView`.
  - **Linkage:** 82 Map helpers no header names and no other file uses given internal linkage (maplink's 86 less
    four removed since). The symbol table: exactly those 82 stop being external, each still defined in the same
    object; base66 to the final build adds only the new parts' 18 and the rename's 2; the plugin's exports the same.
  - **Nothing visible changed:** every message base66's in the four modes but one clock line; the ini's 101 dumps byte
    for byte but the clock keys base66's own runs differ in; the Map's window as first opened 784 views alike; the
    benchmark's settled pictures and ends on 10k identical; of the harness's 271 pictures, each difference one
    base66's own two runs show too, but one: in Portable style the Awards card, narrower than its rows, cut its counts
    where base66 cut its names (an equal compression resistance AppKit settled by the constraints' order, which the
    parts changed). Commit 15 gives the counts one step more, so the names give way first, as base66 drew it.
  - **Speed:** six rounds on 10k and 50k: frame, commit and draw medians within 2% of base66's over 436 measures;
    the Map's first open 801.5 ms on base66, 793.8 on h8m3a. One measure past both spreads twice: the longest hold
    of the main thread after a press on the 10k globe, some 0.8 ms (5%) longer, the sides' values overlapping, base
    measured first in every round (a follow-up).
  - **Tests:** 2 checks added (the window's parts, its host); 3 mutations each failing a check that names it (the
    third failed 113 checks naming no host before the new check); commits 1 to 11 each run in full; Debug with no
    main-thread assert; 0 warnings and `layer_check` clean at every commit. The agent's suite: 15 of 15 three times.
    On the merged tree: 15 of 15 at the first run, 1,989 of 1,989 (containment 569, unopened 95, layout versions 90), the build with no warnings. The owner by hand: the Map as before (`h8m3a-report.md` section 12).
  - **Found, not changed:** the Spots card's help names the old page, "Settings (Spots)" (`SpotsSection.mm`), as
    two more strings outside the Map do; the Awards card's narrow look is the owner's to choose. Snapshot base67.
- **2026-12-07. The layer table's other half, the panes' split view decided (h8m3b; `h8m3b-report.md`; G5, G12,
  G34; the Linkage follow-up).** From base67 (4347b07); five commits on `spike/windowing`, one per change, merged
  onto base67 as they were.
  - **h8m3a's 0.8 ms:** noise, no fix. Four rounds, the sides' order alternated; the longest hold after a press,
    medians base66 against base67: 17.95 and 18.30 ms on the 10k globe by day, 18.75 and 19.30 by Night, 35.65 and
    36.65 on 50k by day, 36.95 and 36.90 by Night. The list's refill varies 1 to 3 ms from round to round on one
    side alone, and none of h8m3a's parts is in the hold.
  - **The layer table:** `mapLayers()` (`MapLayerTable.h`), ten `MapLayerSpec` entries, replaces `kLayerUi`. Each
    says its row and sub-card, its boxes, their settings and tooltips, its menu's Shading item, its legend row (a
    colour key, or a section of its own in its place), its hit test (up to two parts, each in its place in
    `hitOrder()`) and its words for VoiceOver (`title`, `about`). The sidebar, the layer's menu, What Changed, the
    Quick Views, the workflows, the saved look, the legend and the hit test follow the entry; the parts' bodies
    moved unchanged into the view's methods. A new layer is its type and one entry: 4 files, where base67 took 6 to
    11. VoiceOver: the slots only; the elements are J7's.
  - **The split view: not adopted.** A probe took base67's panes and an `NSSplitViewController` with the keeper's
    limits through the same 16 steps. The controller changes what the user sees: the map reaches the window's edges
    when a pane hides or in Focus Map (base67 leaves a 1-point strip); a drag of the selected panel's divider
    squeezes the sidebar first; a stored width past the most is clamped to 380 (base67 refuses it); VoiceOver reads
    other values for the splitters; and the sidebar may animate. Listed for K3, the owner's choice first; the
    console frame's parent view controller was not probed.
  - **State and linkage:** the `mw` fields one file owns are that file's own (ParkFilter's, WatchList's,
    OperatingStyles'); the 13 header items one file uses are file-private (`findView` deleted: it had no caller).
    The symbol table: exactly those 13 gone, none added, none moved.
  - **Nothing visible changed:** every message base67's in the four modes but a clock line; the ini byte for byte;
    the view dump the same but the date and the sun; the benchmark's terrain and matrix pictures, settled, ends and
    shown, identical; of the harness's 271 pictures, the 121 that differ each differ where base67's own runs do
    (clocks, the sun, ages, dates).
  - **Speed:** four alternated rounds on 10k and 50k, 0 of 435 measures slower; the Map's first open 764.5 ms on
    base67, 773.1 on h8m3b, within the noise.
  - **Tests:** 8 checks added (the table proving itself: the sidebar's order, 56 box ticks, the legend alone and
    together, a click on each layer); 3 mutations (no legend row, a Show box tied to another layer's setting, a
    layer missing from the hit test) each failing checks that name the layer; Debug with no main-thread assert; 0
    warnings and `layer_check` clean at every commit. The agent's suite: 15 of 15 three times. On the merged tree:
    15 of 15 at the first run, 1,997 of 1,997 (containment 569, unopened 95, layout versions 90), the build with no warnings. The owner by hand: the Map as before (`h8m3b-report.md` section 11).
  - **For the owner:** the K3 list above; the legend puts IOTA after Spots, and Spots' menu offers Worked Areas'
    Shading, both as base67 had them (changing either is visible). Snapshot base68.
- **2026-12-08. The owner's answers to every open decision (`owner-answers-2026-12-08.md`).** Asked one at a time,
  with the j6a and k2a sheets. **J6** (j6a's Q1 to Q8), all as recommended: task windows normal windows; no "keep in
  front" choice now; the aligned form in every task window; their places after a restart as now, until S1; Offline
  Mode in the caller's status line where it has one, the alert elsewhere; Open Log... and Save Log As... app-modal as
  now; Clocks and the panels' own windows beside a full-screen window; the Log Table's New File... and Open File... as
  sheets. **K2** (k2a's Q1 to Q12) as recommended but Q11: the three groups, More's contents and its Panels submenu as
  built; the Settings button out; the least size 1,100 × 700 until K3 lowers it; Night tints the title bar; the
  workflows' control text only; another symbol for the row's More; and Q11, the owner's own: the Map's toolbar
  customisable, the console frame's row following it. Unprompted, the owner liked the own window's pictures at each
  width. **S1 to S13**, as recommended: every window's frame saved with the layouts in `ADIFLint.ini` (G22); Clocks
  keeps its minimise button; a removed profile's name cleared where it was in use; the Awards card as now; "Spot
  Sources" for "Settings (Spots)"; Sync Activity translated; one reason line under a card, a one-row card's name
  once; one spotter-style default read by both; a copyright line in the owner's name above the SPDX line; the Korean
  tooltips by the panels' titles; "…" in the plugin's own windows (command titles keep "..."); IOTA before Spots in
  the legend; Shading out of Spots' menu. S6 and S11 are strings, so a small step takes them rather than J9 (j0's
  documentation step). The j4b, j3d, h8m2f (as built) and j5 sheets approved. Still open: D20 (by hand), K3's split
  view, the Proof's Map feature, the J3c wording (the owner's own) and the spike's end.
- **2026-12-09. Task windows as normal windows (J6: j6a's preview and j6b; `j6a-report.md`, `j6b-report.md`; D13,
  G26, G22's needs; the owner's answers of 2026-12-08).** j6a (2026-12-06, from base66, pinned `refs/spike/j6a`)
  built option (a) as a preview beside the other options' costs; its nine commits went onto base68 unchanged and
  j6b's five followed: fourteen commits on `spike/windowing`, one per change.
  - **Normal windows:** all 37 task windows (35 from 20 `ADIFTaskWindow` sites, Enrich Log and New QSO Fields) are
    normal windows from the window host (`HostKind::Window`): minimisable, in Mission Control and the window cycle,
    never a tab. Enrich and New QSO Fields were `NSPanel`s made by hand.
  - **The aligned form:** a task window's labelled options are one form, `ADIFFormView` (`UI/ToolPane.h`), each label
    right-aligned and level with its first control; Enrich Log's two rows in it too. A check: every labelled row in
    every task window the harness opens sits in its window's form (on j6a's tree it names Enrich's two).
  - **Full screen:** `makeHost` gives every host `FullScreenAuxiliary` (task windows, Clocks, the panels' own
    windows). The host classes keep one full-screen behaviour (NSWindow.h: "at most one"; AppKit keeps both if
    asked, macOS 27.2), so the Map's own window, asking for `FullScreenPrimary`, still goes full screen itself; the
    console keeps Primary and Settings None.
  - **Sheets:** every open or save panel in the task windows, the Log Table (New File..., Open File...), Sync
    Activity and Settings (Export, Back Up Now, Restore, the Logs folder, an application's file, a pipeline's two) is
    a sheet on the window asked in; `ui::runPanel` orders the panel out before its block runs, so Restore's question
    follows it as a sheet. The app-modal path-returning `chooseSave` and `chooseOpen` are gone. App-modal still: Open
    Log... and Save Log As... (Q6), Add Application's ADIF file (a sheet would wait behind the Add sheet), and the
    Map's Export PNG... until K2b.
  - **Alerts:** Offline Mode is said in Start Activation's and Awards' status lines (`ADIFOpenURL(url, refused)`);
    the alert elsewhere points to Settings, General, its OK translated. Awards' Open Awards Page ignored Offline
    Mode: fixed. Save Log As's refusal is a call tip in the editor; Restore Built-in Scripts' Restore is in the
    destructive style.
  - **Nothing stored:** no settings key, value, autosave name, layout or panel id changed; task windows still open
    centred after a launch, for S1.
  - **Tests:** 7 checks added (j6a's one, task windows as normal windows; j6b's six: the form, Offline Mode in two
    windows, the panels' own windows in full screen, the Log Table's sheets on its own and docked), and containment
    one more (the docked Log Table's sheets). Each commit built with no warnings, `lang_check` and `layer_check`
    clean, its surfaces run. The agent's suite on its last commit: 15 of 15. On the merged tree: 15 of 15 at the first run, 2,004 of 2,004 (containment 570, unopened 95, layout versions 90), `adif_tests` 2,394, the build with no warnings. The
    owner by hand: 11 items (`j6b-report.md` section 7), the pictures on `j6b/sheet.html`. Snapshot base69.
- **2026-12-10. The Map's toolbar (K2: k2a's preview and k2b; `k2a-report.md`, `k2b-report.md`; D7 to D11, G7, G9,
  G24; the owner's answers of 2026-12-08).** k2a (2026-12-08, from base68, pinned `refs/spike/k2a`) built the
  proposal for the owner's eye; k2b built every answer on it. k2a's six commits and k2b's thirteen went onto base69
  (the language tables merged key by key with J6's), and the lead's two followed: 21 commits on `spike/windowing`.
  - **The toolbar:** an `NSToolbar` unified with the Map's own window's title bar, in three groups (leading the
    sidebar's button and the workflows, by name only; centred the styles; trailing space weather, the bell, Find,
    the list, the selected panel, More). More holds Save View, Copy Map, Export PNG, Focus Map, Map Display, a
    Panels submenu and Help. Space weather and the bell go last into the overflow, in both forms (D11). The
    filters a bar under it; the log, its QSOs and QSL sync in the status bar; "Interactive Map", the log its
    subtitle. The seven panel buttons went to the console's toolbar (D7), the Settings button out (G7).
  - **Customisable (Q11):** `allowsUserCustomization` and `autosavesConfiguration` set before the window has the
    toolbar (else the kept arrangement isn't loaded, a probe on macOS 27.2); AppKit keeps it as "NSToolbar
    Configuration map.window.toolbar" in the host's defaults, not `ADIFLint.ini`; Map Display's Reset puts the
    default items back and AppKit drops the key. The palette shows likenesses (no live control in it).
  - **The frame's row:** one toolbar, made once, stays with the Map's own window; in a console frame its items hold
    likenesses and a row at the top of the Map's content holds the controls in the toolbar's order (read again on
    each change), with Filters (n) and its own More (`chevron.down.circle`, Q12), fitted to the part of the frame
    in sight. The Map keeps its least width (1,100) in a frame, which scrolls as before.
  - **Night (Q9):** Night's filter on the frame view's other subviews too, so title bars and toolbars are red in
    every window it tints; a pixel check on the Map's.
  - **S8, S12, S13:** Map Display's Spotters asks the Map's rule each time it shows; the legend IOTA before Spots;
    Spots' menu without Worked Areas' Shading.
  - **The lead's two:** Export PNG through `ui::chooseSave(window, ...)`, a sheet on the window the Map is in (k2b's
    own sheet did the same); the Map's NOAA SWPC and Help links through `ADIFOpenURL(url, refused)`, Offline Mode
    said in its status bar.
  - **Nothing stored of the plugin's:** no settings key, value, autosave name, layout or panel id changed; no
    `map.*` id renamed (new: `map.window.toolbar`, `map.more`, `map.more.panels(.<id>)`, `map.toolbar.export`,
    `map.frame.bar`, `map.frame.filters`, `<id>.form`). The one new stored thing is AppKit's toolbar key.
  - **Speed (k2b's benchmark, 10k, 30k, 50k against base68):** nothing slower beyond the sessions' noise; the
    settled pictures and the gestures' ends identical with the Spots layer off. Two small costs: the Map's first
    open about 45 ms longer (782 to 826 ms, medians; k2a's toolbar made with the window), and by Night the minute's
    tick 0.3 to 1 ms more (the toolbar under the filter).
  - **Tests:** the checks that assumed the old header rewritten through the fixture (`mapControl`, `moreItem`,
    `chooseMore`), the stand-in gone; `lang_layout` fails on a toolbar item in the overflow or cut short at the
    default size; Start Logging's map check allows for the pole in a low frame (the product unchanged). Each
    commit built with no warnings, `lang_check` and `layer_check` clean. The agent's suite on its last commit: 15
    of 15. On the merged tree: 15 of 15 at the first run, 2,009 of 2,009 (containment 570, unopened 96, layout versions 90), `adif_tests` 2,394, the build with no warnings. The pictures on `k2b/sheet.html`. Snapshot base70.
- **2026-12-13. The Map's HIG items (J7), its panes as split view controllers (K3a) and the owner's small text choices
  (strings), merged together (`j7-report.md`, `k3a-report.md`, `strings-report.md`; G8, G10, G12, G24, D12, decisions 9
  and 10; the owner's answers of 2026-12-08, 2026-12-10 and 2026-12-11).** Three agents built them side by side from
  base70 (b62c1de) on 2026-12-11 and were cut off before their last checks; the lead finished them. 18 commits: J7's
  seven, K3a's four, strings' seven, the language tables merged by key (`lead/jsonmerge3.py`).
  - **J7, the commands:** `Panels/Map/MapCommands.mm`, one table of 22 commands (`map.command.*`) for the plugin menu's
    Interactive Map submenu and the Map's part of its frame's ⋯ menu, through a new field of the panel table
    (`commands`), and the keys: ⌥⌘G, ⌥⇧⌘G, ⌥⌘], ⌥⌘[, ⌥⌘F, ⌥⌘T and ⌥⌘K new, ⌘L, ⌘D and ⌘↩ kept.
  - **J7, VoiceOver:** `MapAccessibility.mm`: the legend, the selection, what is at a point, a rotor over the spots. **The
    agent's rotor never left the first spot:** a rotor's item result holds its element weakly and nothing else held it,
    so it was gone before VoiceOver could use it (the suite's one failure; the agent had blamed the element's index).
    The lead's fix: the view keeps every element it gives out, a spot's known by its station and band, and a press acts
    on what the element names now, not on an index from before a refresh. The check walks each spot once and asks that
    its element outlive the search.
  - **J7, the rest:** the feeds' state a symbol; the Map's 9-point texts at Footnote's 10; Night's edges and calls.
  - **K3a:** two `NSSplitViewController`s; `ADIFSplitKeeper` gone. Each pane sits in its item by its frame
    (`ADIFMapPaneHolder`), since a pane's content otherwise holds its item at the content's least and no drag can
    narrow it; a size is kept only when the person moves a divider; `NSSplitViewItemCollapseBehaviorUseConstraints`,
    since with the default a hide turned back at once grew the window by some 260 points (a probe, macOS 27.2.1). The
    widths' keys and formats are unchanged.
    **The merged suite found a fault in a console frame:** the Map's list came back at its least (110) rather than the 150
    it was left at, since the frame's own row, a stack view hugging at DefaultLow, grew in its place; the row now keeps
    its height, as the footer does, and the frame check reads the list's height.
  - **strings:** S5, S10, About's OK, S3, S7, S6 (Sync Activity's 34 texts in five languages), S11 ("…" in 181 literals,
    94 keys; a check of it in `lang_check`).
  - **Nothing stored changed:** no settings key or format, layout or panel id, autosave name, `map.*` id or command title.
    New ids: `map.command.*`, `org.nextpad.adiflint.menu.map`.
  - **Tests:** `host_harness` 2,095 of 2,095, containment 570 of 570, the Map never opened 96 of 96, the layouts' versions 90 of 90, `lang_layout` and the ten tests outside the GUI pass. Snapshot base71.
- **2026-12-13. Every window comes back where it was left (S1; `s1-report.md`; G22; the owner's answers of 2026-12-08 and
  2026-12-11).** Four commits on b30cdca, merged as they are: the core, the keeper and every centring line, the Resets, and
  windows AppKit moves as the displays change.
  - **One place:** `Windowing/WindowFrames.mm`, a keeper for each window `makeHost` makes (and Settings'). Ten makers lost
    their centring line. The Static Map and QSO Details had none and opened at the screen's bottom left: now centred too.
  - **Panels' own windows, by layout, in a new member `Arrangement::frames`, not in `windows` as planned:** given the frames
    in `windows`, b37101c (released) and base70 stop keeping a dragged divider, lose a closed panel's place in the console
    and keep two frames of three (each build's own core compiled and tried). They ignore `frames`, but drop it when they
    write a layout themselves. The schema stays version 1.
  - **Tool windows and Settings, once for every layout:** a new key, `windowFrames`, by identifier; the 20 task windows, the
    uploads and imports each, have one now. A family's window opened from another takes its place only when never left
    anywhere.
  - **The Resets:** Restore Default Layout forgets its layout's frames; a new item, Reset Tool Windows
    (`org.nextpad.adiflint.layouts.resettools`), the others.
  - **The owner's other answers of 2026-12-13:** the Map keeps today's sidebar (the full-height preview is not merged); the
    Map's keys are right; the Proof's Map feature is the QSO panel's contact on the map.
  - **Nothing stored changed** but the new key and member: no id, autosave name or command title.
  - **Tests:** `host_harness` 2,097 of 2,097, containment 570 of 570, the Map never opened 96 of 96, the layouts' versions 90 of 90, the windows' frames 113 and 116 (a first start and the next), `lang_layout` and the ten tests outside the GUI pass. Snapshot base72.
- **2026-12-15. The Proof: the contact in the QSO panel on the maps (mapqso) and “Elmer” Operating Aids as blocks (elmer2)
  (`mapqso-report.md`, `elmer2-report.md`; BACKLOG.md's "Mark the contact in the QSO panel on the map" and its Elmer items;
  the owner's answers of 2026-12-13 and 2026-12-15).** Two agents built them side by side from base71 as previews, each with
  a sheet (`mapqso/sheet.html`, `elmer2/sheet.html`). The lead replayed them onto base72: mapqso's four commits (d88d4ba,
  cf3a4ff, ae6fc2e, ad1a9c8), then elmer2's seven (3d3870d to 408eb5c), then elmer2's change for question 6 (42d01eb).
  - **mapqso, where a contact is:** one answer, `adif::contactPlace` (`src/core/adif_place`), for the Static Map and the
    Interactive Map alike: LAT and LON typed; a grid typed; a park typed and found in POTA's list; the lookup's LAT and LON,
    then its grid; the spot; the country, approximate. A field the lookup filled counts as the lookup's while unchanged
    (New QSO hands on which it filled). `currentqso::place()` gathers it, and `settled()` says when the contact has
    settled: the lookup answered, or a field was left.
  - **mapqso, the marker and the move:** the layer **New QSO** (`Panels/Map/ContactInHand.mm`; under Places, one box, All;
    its setting `mapShowNewQso`, kept by no workflow, Quick View or style; the picture layer `inhand`, the eleventh): a ring
    and the call, dashed with "about" when only the country is known; the legend's New QSO section while the QSO panel is
    open; the selected panel and VoiceOver. Once the contact settles out of view, the map moves the least that brings it 48
    points inside, clear of the legend and the boxes (`src/core/adif_viewport`; on the globe a turn along the great circle):
    once a place, at the same zoom, no animation, never during a gesture or a press. After Log QSO the log's own marks show
    it. The benchmark: `ADIFLINT_BENCH_CONTACT=1` and the set `typing`; a key typed costs 0.4 to 1.1 ms more with the Map
    open, and no gesture is slower.
  - **elmer2, the blocks:** Now, Send next, Before, You might and Reference, in that order (Social without Now). `aids::plan`
    (`src/core/adif_aids`) says what shows under 120 points, from 120 to 320 and over 320; `AidsBlocks.mm` fills the blocks;
    `ADIFAidsPanel`, the panel's view controller at last, gives the plan its visible height. The least height is 90 points
    (the panel table's one number); its own window opens 360 by 440. The scripts are steps (`scripts::Steps`: a copy opens the
    next). Reference: the IARU's three band plans, 160 to 10 metres, the Region from your callsign's entity, and the twenty
    Q-codes the IARU lists, with the ITU's meanings, each table naming its source (`src/core/adif_reference`). Contest's Now
    says what the lookup filled and is still to be heard; Portable's count has a bar (`activationCounts`).
  - **elmer2, the fixes that stand alone:** as many suggestions as the menu says, Off, 1, 2 or 3 in every style; new
    suggestions new (`aids::Suggester`: those seen go to the back), and all dismissed said, with Bring Back; a call counting
    once it settles, not at each key; earlier notes cut between letters, not bytes (`adif::shortened`). Portable's scripts in
    the order they are sent. 77 new strings in five languages; 7 retired, and "Operating Aids: off" with 42d01eb.
  - **The owner's answers:** 2026-12-13, the Proof's Map feature is the QSO panel's contact on the map. 2026-12-15: mapqso as
    built (the least move, no line from your station, a park before the callbook, a row of its own in Layers); elmer2's
    questions 1 to 5, 7 and 8 as built, and question 6 changed: Off hides only the suggestions. 42d01eb does it:
    `aidsContents()` no longer returns early at Off, the title is always "Operating Aids", and only the You might block and
    the header's count go.
  - **The replay's three conflicts:** `CMakeLists.txt` and `tests/harness/main.mm` kept both sides (S1's windows' frames test
    and mapqso's contact test); elmer2's `AidsPanel.mm` lost its `[w center]`, since S1 opens every window where it was left.
  - **Places touched (10.6):** mapqso's layer took its type and entry, and eight findings beyond them; elmer2's panel took its
    entry and its view controller, and seven beyond them. Each is in WINDOWING_ARCHITECTURE.md 10.6 with what would have saved
    it, for the Review.
  - **Nothing stored changed** but the new setting `mapShowNewQso`: no id, autosave name, layout or command title.
  - **Tests:** each of the eleven replayed commits builds alone with no warnings and passes the ten tests outside the GUI. At
    408eb5c, 17 of 17: `host_harness` 2,135 of 2,135, containment 570 of 570, the Map never opened 96 of 96, the layouts'
    versions 90 of 90, the windows' frames 116 of 116 and 113 of 113, the contact on the map 121 of 121 (a new mode, under
    `caffeinate`), `lang_layout` and the ten. On 42d01eb, OperatingAidsPanel and OperatingAids together 163 of 163, its two
    new checks failing on 408eb5c; the ten tests outside the GUI pass, `adif_tests` 2,561. The suites at 42d01eb, all 17 passing: `host_harness`
    2,137 of 2,137, containment 570, unopened 96, layout versions 90, window frames 116 and 113, contact on map 121,
    `lang_layout` and the ten. Snapshot base73.
- **2026-12-19, the Review: its fixes and most of its comments (base74).** The Review read each area of what the
  spike built (R1 to R3: windowing, the Map, Settings and services, Tools, the core and its tests, the other panels; the
  trail's `review/`), and the owner accepted its 22 recommendations on 2026-12-15. Since base73, 164 commits:
  - **Fixes (R4), test first, in waves by folder:** the findings of R1 and R2 for windowing (W), Settings and services
    (S), the Map's first wave (M1 to M8, M14, M16, F54.5, F57.8), Tools (T), the core and its tests (C) and the other
    panels (P), each with a check that failed before it where a check could show it; W6 is a trial by hand. What the
    triage left for after the spike is in BACKLOG.md's "Code health and speed".
  - **Comments (R5)** for every folder but the Map's, the Static Map's, Qso's and the harness files beside them: the
    licence and copyright lines, a block of key facts at each file's top, `///` on each declaration in a header,
    sections marked, history taken out. Only comments changed: each commit's files compared with the comments stripped
    (the trail's `same-code.py`), and the string keys the same.
  - **Found while merging:** the universal build failed for Intel since J7 (the Map's toolbar lambdas returned `BOOL`);
    the string extractor read an apostrophe in a section's title as a character literal; Sync Activity's command didn't
    say the panel shows. Each fixed, the last two with a check failing before.
  - **For the Map's second wave:** containment's check that the Map keeps the contact it chose after Log QSO's own write
    (a fault the old harness hid), and two hidden layers that still keep their picture (the check counts them apart).
  - **Nothing stored changed:** no settings key or value format, layout or panel id, autosave name, command identifier
    or title, `map.*` view id or toolbar item identifier.
  - **Tests:** at 047c7b9, 16 of 17 pass: `host_harness` 2,288 of 2,288, the Map never opened 97, layout versions 90,
    window frames 119 and 119, the contact on the map 129, `lang_layout` and the eleven outside the GUI; containment 577
    of 578, the check above. `adif_tests` 2,590 under CTest, which passes ADIF's official test file (2,486 run without it). Snapshot base74.
- **2026-12-19, the Review: the Map's second wave and the accounts (base75).** Since base74, 14 commits:
  - **The Map's second wave (R4):** a hidden picture layer keeps no store (M7: it draws nothing, so Core Animation keeps
    no picture for it, and the check no longer counts two layers apart); one least width for the Map, in its window and
    in a frame, where it holds its panes at their sizes and scrolls rather than squeezing them (M15); counts follow the
    Mac's region through one helper (C19); the layer sets, look changes and hits come from the layers' table (M9, M10);
    a missing overlay or labels setting checked (M11); the legend's pictures named (M12); the Static Map's least size
    from the panel table. Containment's check passes: the Map chooses New QSO's contact again after Log QSO's write.
  - **Accounts:** every upload, lookup and sign-in goes as the account its window names, the one its gate checks, never
    one switched off; Restore replaces nothing when there is no backups folder, and says why. Each with a check that
    failed before. Callbook sessions sign in again when that account changes, and the daily backup skips without a
    config folder: no check can show these (test mode answers lookups from files), so they are trials by hand.
  - **Strings:** one new, in five languages, for a native speaker's review with the others.
  - **Nothing stored changed:** no settings key or value format, layout or panel id, autosave name, command identifier
    or title, `map.*` view id, toolbar item identifier or Keychain item name.
  - **Tests:** at 0c443f8, all 17 pass: `host_harness` 2,326 of 2,326, containment 578 of 578, the Map never opened 97,
    layout versions 90, window frames 119 and 119, the contact on the map 129, `lang_layout` and the eleven outside the
    GUI. `adif_tests` 2,590 under CTest. Snapshot base75.
- **2026-12-19, the Review: its comments complete, its docs begun (base76).** Since base75, 25 commits:
  - **Comments (R5)** for the Map's, the Static Map's and Qso's files and the harness files beside them, and the harness's
    runner: every file of the tree now has its licence and copyright lines and a block of key facts, its header's
    declarations a `///` each, its sections marked, no history. A test keeps it so: `comment_check`
    (`tools/check_comments.py`) fails on a file without the licence lines or the block, on a banner, and on a comment that
    names a step of the work.
  - **Fixes the comments pass found:** the Map list's Zoom to It zooms on every row that offers it (on a Recent QSO or a
    problem it went to the record or the log, as a double-click does), with a check that failed before it; the fields you
    can add show their Type column in the user's language; Restore's refusals are translated; a check's message prints its
    values under their own labels; the globe's texture limit cites Apple's Metal feature set tables.
  - **Docs (R6), first part:** the README and the changelog true to the code, the Review's fixes in the changelog.
  - **Nothing stored changed:** no settings key or value format, layout or panel id, autosave name, command identifier
    or title, `map.*` view id, toolbar item identifier or Keychain item name.
  - **Tests:** at f718223b, all 19 pass: `host_harness` 2,327 of 2,327, containment 578 of 578, the Map never opened 97,
    layout versions 90, window frames 119 and 119, the contact on the map 129, `lang_layout` and the twelve outside the
    GUI (`comment_check` new). `adif_tests` 2,590 under CTest. Snapshot base76.
- **2026-12-19, the Review: its docs complete (base77).** Since base76, 25 commits:
  - **Docs (R6):** the user guide checked against the code, chapter by chapter, in nine commits: the menu's titles with the
    code's three periods, the commands and windows by their names, the Map list's row menu, the usable account wherever
    one is used, Restore without a backups folder, Offline Mode and rigctld as they are, no history. Also
    WINDOWING_ARCHITECTURE.md's section 10 and the model as built, INTEGRATIONS.md, CONTRIBUTING.md, data/SOURCE.md and
    four plans. The strings wave: the length repair is Fix Field Lengths everywhere, Spothole is spelt as the service, and
    three tips are in British spelling.
  - **The guide's pictures made again** from the harness at this tree; the five named for retired words take their
    windows' names. Map detail's waits for a downloaded region.
  - **A fix the pictures found:** the Log Table's #, stretched over the table while alone on an empty log, kept that width
    when the log's fields came back, so they sat off to the right; with a check that failed before the fix. Clang's
    `-Wdocumentation` is on in every build, and clean.
  - **The backlog** takes what the guide's check found the code doing or saying wrongly, for after the spike. The table of
    who built each step is complete.
  - **Nothing stored changed:** no settings key or value format, layout or panel id, autosave name, command identifier
    or title, `map.*` view id, toolbar item identifier or Keychain item name.
  - **Tests:** at 196ee5ae, all 19 pass: `host_harness` 2,328 of 2,328, containment 578 of 578, the Map never opened 97,
    layout versions 90, window frames 119 and 119, the contact on the map 129, `lang_layout` and the twelve outside the
    GUI. `adif_tests` 2,590 under CTest. Snapshot base77.
- **2026-12-19, the exit: the owner's answers and the exit's checks (base78).** Since base77, 1 commit:
  - **The owner's answers** to the Review's six questions: the Map's card menus follow Apple's guidance (no keys shown),
    Offline Mode keeps the link to rigctld (the guide said so already), the Map's least size stays 720 × 460 with scrolls,
    the weekly look for a newer ADIF version stays on by default, and the duplicate check stays exact (K1ABC/P is not
    K1ABC). One changes the code: **switching logs ends the hold** of the QSO just logged. New QSO notes the document each
    QSO goes into; when another log (ADI or ADX) becomes active, QSO Details and the Static Map let it go, whether or not
    New QSO shows. A text file made active keeps it; the log made active again brings nothing back. Four checks in
    ContactOnMap; the guide and the changelog say so.
  - **The exit's checks:** the universal build (x86_64 and arm64) builds, its twelve tests outside the GUI pass and
    `adif_tests` passes on Intel. The Debug build (the main-thread asserts on) builds with no warning; its twelve outside
    the GUI pass and no assert fires in the GUI tests, but `host_harness` fails two Map checks Release passes:
    Drawing.mm:441 (one terrain pixel more than 2 levels off, once; not in a second run) and Gestures.mm:851 (the Map
    closed and opened again: the globe's turn's pictures not made again within 60 s; in both runs). Each surface run
    alone, timed: 27 surfaces in 36 minutes (Interactive Map 7.8, Operating Aids 7.3, Settings 3.3); 24 pass alone, and
    the Interactive Map (41 checks, mostly the spot sources' setup), Map Display (1) and Offline Mode (3) still need
    surfaces before them (the tests' reorganisation, Follow-ups). Sync Activity now passes alone.
  - **Nothing stored changed:** no settings key or value format, layout or panel id, autosave name, command identifier
    or title, `map.*` view id, toolbar item identifier or Keychain item name.
  - **Tests:** at ed70c52d, all 19 pass: `host_harness` 2,328 of 2,328, containment 578 of 578, the Map never opened 97,
    layout versions 90, window frames 119 and 119, the contact on the map 133, `lang_layout` and the twelve outside the
    GUI. `adif_tests` 2,590 under CTest. Snapshot base78.
- **2026-12-20, the end: the Debug run settled and the spike merged.** Since base78, this commit (the tracker only):
  - **The Debug run's two exceptions** need no change. Gestures.mm:851, traced in Debug and in Release: when the Map
    opens again, the region's turn picture (terrain on) is begun at once; Release makes it in 43 slices and 0.39 s,
    while Debug (unoptimised) was still on it after 6,660 slices at 60 s. Nothing is stuck: each drag step is drawn
    meanwhile (Gestures.mm:650 passes in Debug). Drawing.mm:441 did not come back in three more runs. Expect both in a
    Debug run; Release passes them.
  - **The owner's decisions:** the spike goes into `main` now, before the by-hand trials (the trail's
    `review/by-hand-trials.md`), by a merge commit, with no pull request; the other sessions' documents in it
    (LAYOUT_STENCILS_PLAN.md, PANEL_PRESENTATIONS.md, SYNC_PLAN.md) stay.
  - **Before the push:** gitleaks over the 506 commits since b37101c, no finding; the largest file 3.1 MB; the
    commits' email the one `main` already carries. No release: the version unchanged, the changelog under Unreleased,
    no tag. Tests as base78 (the code unchanged since ed70c52d).
  - **Next:** the owner's by-hand trials, then Phase I is scheduled and the paused work resumes, with the tests
    reorganised by surface and file (Follow-ups).

## Follow-ups found on the way

Things the steps found that later steps (or work after the spike) take up. None was changed when found,
under the ground rules.

- **Interim internal headers (H2, H8): done 2026-11-18.** `PluginState.h` (the shell's state, `g` and
  about 140 functions, shared with the content moved out of `ADIFLint.mm`) is gone: every part owns its
  state. The Log Table's and Activations & Spots' state left `Tools/LogToolsInternal.h` (2026-11-17), and
  the console's hold on the Static Map's and QSO Details' state went the same day. Operating Aids and New
  QSO still reach into each other, now inside one unit (`Panels/Qso`), on purpose.
- **`cmdMap` (H8, J).** The Map window and its toolbar are built by one function of 1,639 lines
  (`Panels/Map/MapWindow.mm`, by brace count, 2026-11-19; Map Appearance's window left it with Map Display); splitting it is a rewrite, scheduled as
  H8m (see Status: after wave 6 and the clean-up); the toolbar's own redesign stays with J (G9).
- **Linkage (H7; the Map's header items done 2026-11-18).** Helpers used by one file only lost their
  internal linkage in the Map and Settings splits. For the Map, the 11 items in `MapInternal.h` and
  `MapView.h` that one file uses (and defines) are file-private again (maplink; the symbol table shows
  exactly those 9 symbols gone, the other 2 were constants). **The Map's helpers no header
  names: done 2026-12-06** (h8m3a: 82, maplink's 86 less four removed since; the symbol table shows exactly those gone).
  **The 13 header items one file uses: done 2026-12-07** (h8m3b: file-private, `findView` deleted as it had no
  caller; the symbol table shows exactly those 13 gone). Left: 49
  header items one file uses but another defines (moving the definition is more than a linkage
  change), and the Settings files, which the pages step reshapes.
- **Carbon's `tilde` (H6, H7).** Carbon's `Script.h` declares a global `tilde`, which makes the tools'
  `tilde()` ambiguous from an anonymous namespace or `namespace logtools`; the tools use
  `logtools::internal` for that reason.
- **Settings' category declarations.** Methods declared in `ADIFSettingsPanel (SettingsInternal)` are not
  checked for an implementation by the compiler; H8's page view controllers end that. **Done 2026-11-18:** the category is
  gone, every method is in a page's or the window's own interface, and `-Werror=incomplete-implementation` makes a missing
  one a build failure (Settings decision 8).
- **Containment (decision 6, adopted 2026-11-18 after the owner's second trial; the order below is the
  plan for the waves).** Try `windowContainment=1` in ADIFLint.ini with VoiceOver,
  and compare with it off: the Window Chooser (VO-F2 twice) lists no separate Clocks window while it is
  docked; VoiceOver's navigation into the Clocks frame and the clocks' Move Left and Move Right; where
  focus lands after closing the frame and reopening it from the Panels menu; no stray Clocks window in
  `` ⌘` `` or Mission Control while docked; Clocks on its own after the console closes; Night Mode
  (the host clears the view's filter itself, untested). If it holds, the rest moves over in this order,
  by size: Sync Activity and Operating Aids (small, like Clocks); the Static Map and QSO Details (small:
  keep their views rather than reach them through the window); Activations & Spots and the Log Table
  (small to medium: their tables' first responder); Spot Configuration and Your Station (medium, best
  after their Settings pages are view controllers, which they are since 2026-11-18); New QSO (medium to large: it is its window's
  delegate, and many harness checks reach it through its window); the Map and Map Appearance (large: the
  Map's shortcut block, Map Appearance anchored at its `dockHost`, the Map's panes). Then about 150 lines
  of the console and the eleven window overrides go. Risks noted: the flag is read once (a restart to
  change it); code that walks `NSApp.windows` must take a window with no content view; a panel behind a
  tab has no window; appear callbacks, window restoration and frame autosave aren't exercised yet.
  **Progress:** wave 1 (Sync Activity, Operating Aids) done 2026-11-18. The two walks of `NSApp.windows` (Night Mode's
  sweep, Families) skip a window with no content view; no panel uses frame autosave, window restoration or appear
  callbacks (only the console's own frame autosaves). **Found by wave 1 in the larger panels, to route through the host
  in their waves:** guards on the window's visibility that would stop work while docked, as Sync Activity's did
  (Activations & Spots' 60-second timer and `documentChanged()`, `ActivationsSpots.mm:453` and `:480`; New QSO's clock
  tick, `QsoPanel.mm:643`; the Log Table's column rebuild, `LogTable.mm:87`; the Map's, `Map.mm:803`, `:834`, `:847`,
  `MapWindow.mm:1712-1716`, `SpotsSection.mm:178`; `Propagation.mm:157`); Close buttons that close the window, not the
  frame (`LogTable.mm:211`, `ActivationsSpots.mm:393`); content reached through the window (`MapWindow.mm:90`, Map
  Appearance anchored at `dockHost ?: window`, `Map.mm:720-721`, and `shown()` through the window in `NewQso.mm:58`,
  `LogTable.mm:59`, `ActivationsSpots.mm:471`, `Map.mm:713`, `SectionPanels.mm:99` and `:104`). The Log Table and
  Activations & Spots are tool panes, already view controllers. The full harness reaches New QSO, the Map and the Log
  Table through their windows while docked, so expect `host_harness_contained` to need those checks asked through the
  panel (inferred from the code, not run). A contained view is laid out as it moves into its own window, the off path at
  the next layout pass: a check reading frames in a hidden window right after a move should lay out first. Wave 1's
  by-hand VoiceOver list for the owner: `cw1-report.md`, section 7 (in the trail, `~/Desktop/WIP/ADIFLint-spike-trail/`). Wave 2 (the Static
  Map, QSO Details) done 2026-11-19; its list is `cw2-report.md`, section 7; wave 3's (Activations & Spots, the Log Table, with VoiceOver editing in the table) `cw3-report.md`, section 7; wave 4's (Spot Configuration, Your Station, with Settings' sections emptied and refilled through each way a frame closes) `cw4-report.md`, section 7. Wave 4 (Spot Configuration, Your Station) done 2026-11-19. Wave 5 (New QSO) done 2026-11-19; its list (typing and logging a contact docked, Return and the button, Tab, the Window Chooser, focus after reopening, the clock) `cw5-report.md`, section 7. **Map Display, step 1 (md2, 2026-11-19), for wave 6:** Map Appearance is no longer a panel, so the last wave is the Map alone, and what the waves below found of Map Appearance (`styleW` and its `dockHost`, its anchoring at `dockHost ?: window`, the dead loops by identifier, Map Appearance as a tab) went with it; what stays in the Map (the button, through `adifhost::`; the observer in `cmdMap()`'s one-time block; `fillStyle()`'s post) holds no window. Keep N4 (the docked Map's button) and N7 (the page live both ways) passing contained. The Map's list counts refresh 1/6 s after a change (`queueViewList`, `MapList.mm:858`) and the harness snapshots without running the run loop, so a wave that changes how long the steps take changes which count a picture catches: compare settled pictures (md2's `MD2_SETTLE` probe, `md2/probe-after.py` in the trail) or pump before the Map's snapshots. **Found by wave 5, for the last wave (the Map, Map Appearance):** the full harness reaches the Map through its window while docked (`mapw.contentView`, `mapw0.contentView`, `[mapw valueForKey:@"dockHost"]` at Start Contest, Map Appearance's `[styleW valueForKey:@"dockHost"]`): ask through the panel, and look for checks that pass under containment only by finding nothing (`overlaps`, "none in", "no button cut off" over a `contentView`); clean-ups that order a docked window out do nothing under containment, including loops that do it by title, and only the dumps show it: close the panel or its frame instead; the lang report mode's `closeAll` (`host_harness.mm:2968`) orders out every visible window (not run with containment today); the Map's shortcuts come through the console's `keyEquivalent:` (its host's under containment), and its find field and view take the keyboard through its window (`MapShortcuts.mm:54`, `MapWindow.mm:518`, `:1726`): the host's `makeFirstResponder:`; its timers can be reached as New QSO's was (KVC and `captureTimers`), and its `closeObserver` needs `ADIFPanelClosedInConsoleNotification`; in the crowded containment mode a frame's menu swaps two panels already in the console rather than closing one, so choose one not in it. **Found by wave 4, for the next waves:** New QSO and the Map act on their windows' closing, as the section panels did, so each observes `ADIFPanelClosedInConsoleNotification` on its host with the same block: New QSO is its window's delegate, and its `windowWillClose:` (`QsoPanel.mm:684-687`) stops its clock's timer, which would otherwise run on with New QSO out of the console; the Map's `closeObserver` (`MapWindow.mm:1696-1701`) stops the spot feeds, the solar data and the beacon timer, which would otherwise run on after its frame or the console closed. Test each as wave 4 did: the frame closed, the console closed, another layout, the frame's menu, Hide, and moves that must not act. New QSO's Close button (`QsoPanel.mm:680-682`) closes the window, not the frame. The harness's `works()` types into a field of a docked panel. Once every panel is contained, the console's four `NSWindowWillCloseNotification` posts go and `closedHost:` stays (G19). **Found by wave 3, for the next waves:** Spot Configuration and Your Station give Settings its controls back on their windows' `NSWindowWillCloseNotification` (`SectionPanels.mm:77-80`), which the console posts for a docked frame without containment but not for a contained one, so under containment closing their frame or the console would leave Settings' sections empty: they need the hand-back on the host's way out (G19's own notification for leaving the console), and a check that Settings has its controls again; their content is already a view controller (`ADIFSectionPanel`), and `spotSourcesShown()` and `stationShown()` still ask the window. First-responder calls through a panel's own window go to the hidden window under containment: New QSO (`QsoPanel.mm:587`, `:667`, `:676`, the last committing the field being edited before logging) and the Map (`MapShortcuts.mm:54`, `MapWindow.mm:518`, `:1726`). New QSO's clock tick (`QsoPanel.mm:643`) can be fired through the harness's `captureTimers`. The harness still reaches New QSO and the Map through their windows (`qwL`, `mapw0`, `mapw`, and `dockHost` at Start Contest and Map Appearance). **Found by wave 2, for the next waves:** set a
  panel's final title before `hostContent` or later through the host (Activations & Spots sets "Spots", then its content,
  then "Activations & Spots", `ActivationsSpots.mm:388-396`, which would leave its view controller titled "Spots"; the
  Map's title follows the document, `Map.mm:495`); the harness still reaches panels through their windows in about 85
  places (`tw.contentView`, `spw.contentView`, `logW.contentView`, `[tw valueForKey:@"dockHost"]`, Map Appearance's
  `styleW`), and its `containedController` finds a contained panel by its title; a content view made with
  `initWithFrame:` has autoresizing mask 0 off and 18 on (the host sets it), which dumps should mask.
  **Wave 6 (the Interactive Map) done 2026-11-20: every panel has a host.** Its by-hand list (the docked Map with
  VoiceOver, Find, the list's shortcuts, Next Opportunity's announcement, its frame closed and opened with spots on, its
  title, Full Screen on its own, Night Mode, its list's height) is `cw6-report.md`, section 7; what only the off path
  uses, for the clean-up, its section 9. **The clean-up done 2026-11-20 (cu1): containment is the only path** (Log);
  its by-hand list (an old ini with `windowContainment=0`, Night Mode docked and on its own, VoiceOver in New QSO, the
  Map and the Log Table both ways, the Window Chooser, Settings' switches by VoiceOver and by search) is
  `cu1-report.md`, section 9.
- **Titles after a language change (after the spike, or J).** Found by wave 2, the same with containment off and on.
  Clocks, Sync Activity and Operating Aids set their titles once (`Clocks.mm:1248`, `SyncActivity.mm:282`,
  `AidsPanel.mm:66`) and don't follow a language change: once the frame is next built, `showItems:`
  (`Console.mm:368-370`) shows the old title beside the new name (Clocks' frame reads "Uhren" and "Clocks" in German;
  Sync Activity has no translation yet, so nothing shows wrong). A frame's ⋯ menu (`_choice`) is filled once, when the
  frame is made (`Console.mm:230-236`), so it keeps its language. Only a frame whose front panel is retitled is
  retitled: a tab behind keeps its old label until the next rebuild.
- **The Log Table writes an edit into the wrong record (a bug; data at risk; fixed 2026-11-19, ltfix: see Log).** Found by wave 3, the
  same with containment off and on. `ADIFRecordsTable` holds back rows that arrive while a cell is edited (`_pending`), but
  `tableRefresh()` has already replaced `table.recs`, and `tableEdit()` (`LogTableEditing.mm:98-105`) looks the edited
  row's old index up in the new records. With a record arriving above the edited one (the log changed elsewhere: Sort and
  Organize, a paste or an undo in the editor, a QSO inserted in time order), Return writes the edit into the record above:
  an edit of K7AFS went into K7TDX in the experiment. A record arriving at the end is fine (the containment checks test
  that). To fix: keep the pending rows and `table.recs` in step, or send the edit by record key.
- **Remove FIELD from Every Record can remove another field (a bug; data at risk; fixed in H10, 2026-11-21).** Found by ltfix.
  The Log Table's headings menu keeps the column's index when it opens (`table.menuColumn`); if a refresh rebuilds the
  columns while the menu is open (the log's fields changed), the index can name another field than the one in the
  item's title, which is then removed from every record. To fix: keep the field's name when the menu opens. Done (h10):
  the menu keeps `table.menuField`; with that field gone from the log, nothing is written ("No record has FIELD.").
- **Bulk Edit and the row actions just after a change (a bug; data at risk, a narrow window; fixed in H10, 2026-11-21).** Found
  by ltfix. They take groups from `table.recs` and write them into the log as it is now (`tableChange()`,
  `bulkPlan()`); `table.recs` follows the log a moment late (the lint's debounce, then a quarter of a second), so in
  that moment a group can name another record. Bulk Edit's Apply refuses a changed count, which catches some of it;
  the cell edit now checks (`recordNow`). To fix: the same check for each group in `tableChange()` and
  `logtable::selection()`. Done (h10): each row is followed into the log as it is (`adif::recordsFollowed`); one that
  can't be followed means nothing is written, said ("Not written: the table changed as you chose these rows…").
- **The stencils plan and the presentations doc predate decisions 8 and 11 (for the session that edits them).** Found
  by md1. `LAYOUT_STENCILS_PLAN.md`: a layout carrying the Map's overlays (:111, :210-211, :313) would give the legend's
  place and layout and the spot rate, Map Display settings, a second home; its keys "added to version 1" (:317-320,
  :352) against decision 11's version 2 with a tested migration. `PANEL_PRESENTATIONS.md`: the legend's settings moving
  into the Layers card (:709) takes them back out of Settings; the legend in pieces placed per workflow (:662, :674,
  :715, :724) against Map Display's one app-wide corner; a Spot rate overlay (:668, :718) beside Map Display's Show the
  spot rate; "Map Appearance" in the header (:628) becomes Map Display. Not resolved here.
- **The Map Display button's VoiceOver label (J, G12).** Found by md2. An image-only button's label is AppKit's, from
  its symbol: VoiceOver says "Paint palette", not "Map Display..." (it said the same for "Map Appearance..."). Set a
  label in J's accessibility work, and look at the header's other image-only buttons then.
- **Settings' switch rows: no VoiceOver name, and not found by search (done 2026-11-20, the clean-up).** Found by md3. `toggleRow()`
  (`SettingsPage.mm:117`) sets no accessibility label on its switch, so Editor's seven switches probably reach VoiceOver
  unnamed (read from the code, not heard); and its name wraps, while Settings' search skips wrapping labels as
  explanations (`SettingsWindow.mm:432-434`), so searching "Colour ADIF syntax" finds nothing. Map Display's page works
  around both on its own (its labels, its names on one line). The lead's call: fix it once in Settings, `toggleRow()`
  naming its switch and search reading a toggle row's name however it wraps, then drop the page's workaround; in the
  clean-up, with a check for Editor's rows. H11's declarations later give search the names directly. **Done
  2026-11-20 (cu1):** `toggleRow()` names its switch; search reads a toggle row's name from a table `toggleRow()` keeps
  (`isToggleName`); Map Display's workaround is gone, its names keeping their tooltips; checked for Editor's 7 and Map
  Display's 14, and an explanation still not found.
- **Map Display's open choices (the owner's, asked 2026-11-19; all three decided 2026-11-20).** From md3: (1) the Shape
  popup's first item, "By layer: dots, triangles, diamonds": three drafts shortened as built (de "Je Ebene: Punkt,
  Dreieck, Raute", es "Por capa: punto, triángulo, rombo", fr "Point, triangle, losange par couche"), or the item "By
  layer" with the shapes in the popup's tooltip (a new key in five languages). **Decided 2026-11-20: "By layer", the
  shapes in the tooltip** (as built, English had 4 points to spare of the popup's 260 and French 2; the translations
  back to their natural words; md4, after h9a, an exception to Phase H for the owner). (2) Reset to Defaults at the
  foot's leading edge as built, or trailing, where System Settings puts a form's own button. **Decided 2026-11-20:
  trailing** (md4 with the Shape popup). The evidence: the current HIG has no rule for it (only a settings pane's Help
  button, lower left or lower right, Buttons, Dec 2025); the left came from the 2008 HIG for dialogs whose right holds
  the dismissal buttons (still so in Keyboard Shortcuts' sheet, Restore Defaults beside Done); this page has no
  dismissal button, and System Settings' panes put their foot buttons trailing (Displays' "Night Shift…", from
  third-party descriptions, not Apple's words). Settings' other button rows (Station's Save, Map Detail's Check,
  Download and Stop, POTA's outlines row) are leading: J decides whether they follow. (3) A row's name dimmed with its
  control, the popups' names too, as built and as System Settings dims a row, or only the switches' names, as Map
  Appearance's checkbox titles were. **Decided 2026-11-20: as built**, the whole row. For J: "Labels show:" stays bright
  over its seven dimmed switches when the spots are off; a dimmed row doesn't say why, except the palette under Night
  Mode (the Map's spots hidden, its lines off, no home grid, no outlines downloaded), so a short note or tooltip as the
  Night line's; and Map Display is the only Settings page that dims names (its own loop, `fillDisplay`), so J makes it
  Settings' rule, in its shared rows, for every page. **(1) and (2) built 2026-11-20 by md4 (base32)**: the item "By
  layer" with a tooltip naming each layer's shape (and, with All squares, the contacts' dots); Reset pinned to the
  foot's trailing edge, flush with the groups' cards, not the controls' column 14 points in (the lead's call, as its
  leading place was flush with the cards' left border).
- **"All squares" translated as grid squares: fixed 2026-11-20 (tr1, the owner's).** Found by md4. Map Display's
  Shape choice "All squares" (the marker's shape) reads as Maidenhead squares in four tables: de "Alle Felder", es
  "Todas las cuadrículas", ja "すべてのスクエア", ko "모든 스퀘어" (fr "Tous les carrés" is right). md4's suggestion:
  de "Alle Quadrate", es "Todos los cuadrados", ja "すべて四角形", ko "모든 사각형". The Shape popup's tooltip quotes
  each table's item, so it changes with it. A change on screen, so not in Phase H unless the owner makes it an
  exception.
- **Identifiers in lower case (H6b).** md3 kept the names after `settings.mapdisplay.` as they were (`dayNight`,
  `greyLine`, `nightNote`, `spotLines`, `parkOutlines`, `sunTime`, `legendLayout`, `textSize`…), against section 10.1's
  lower case. They aren't stored, so H6b lowers them, with md3's list of the Map's old vocabulary
  (`md3/old-vocabulary.txt`: `applyStyle`, `fillStyle`, `savedStyle`, `ADIFMapStyle`, `_style` in 189 lines,
  `styleButton`, "Style Options" in 36 lines, "Map Appearance" in 20).
  **Done** (H6b, 2026-11-23): 50 identifiers lowered, none stored; the look is `ADIFMapLook`. "Map Appearance" stays
  in the 21 comments that name the retired panel, its reserved id or its reserved key.
- **Operating Aids' Copy and Prompt Style's Status Display (decided 2026-11-20: the guide is right).** Found by h9a
  (`h9a-report.md`, section 3; pictures in `h9a/pictures/`). The guide (USER_GUIDE.md:196, :542-543, :622-626), the
  changelog (:63, :66), the guide's picture `docs/images/operating-aids-scripts.png` and two harness checks describe a
  **Copy** link on each script and a **Status Display** prompt style (with Cards a card a line). The code has never had
  either: each script has Dismiss only (`UI/AidsView.mm`), and Prompt Style's layouts are List, Cards (message bubbles,
  `ADIFAidBubble`) and Minimal; the same at b37101c and since Operating Aids arrived (05d1a26, 2026-11-03). Which is
  right, the code or the guide? Copy: about 12 lines (tried in a copy: the check passes), its tooltip's translations
  in `h9a/pruned-keys.json`. Prompt Style: if the code is right, the check and the guide change; if the guide is, the
  Status Display comes back as a feature. Seen, not checked: at Large text in Cards, the scripts' Dismiss sits at the
  panel's left edge, under the right-hand bubbles. **The owner's call (2026-11-20): Operating Aids follow the guide,
  not the code.** aids1 (after md4, an exception to Phase H) builds what the guide says: a Copy link on each script;
  the layouts List, Cards (a card a line, as the guide's picture) and Status Display (a dark block lit in the colour,
  as the Clocks are); the two checks, unchanged, are its specification. **Built 2026-11-20 (aids1, base35).** The guide names three layouts, so the code's
  Minimal and its message bubbles go (Operating Aids are unreleased, under the changelog's Unreleased, so no released
  setting holds them; a saved `aidsLayout=minimal` reads as List). The scripts' Dismiss, which the guide doesn't
  mention, stays beside Copy.
- **The harness after h9a (H9b).** A surface run alone calls `ownClipboard()` before the plugin loads and
  `clipboardUntouched()` at its end; anything a fixture, timer or the window server answers is waited for with
  `waitUntil`, never a fixed wait. The lambdas inside `main()` to lift, the fixture's parts and the order a surface
  alone would meet are in `h9a-report.md`, section 11. **The lead's calls:** H9b keeps a verbose switch
  (`ADIFLINT_TEST_VERBOSE`, passing checks printed) for its before-and-after proof; it adds a test seam for the spot
  feeds' intervals, so "shown again: … nor Spothole within two" and "offline: no feed runs" no longer need the run to
  reach them within Spothole's 115 s (today 81 to 82 s, so a run 1.4× slower fails them); and `kOnAirAgain`'s seam if
  the split posts On Air more than once. A clipboard manager, Universal Clipboard or a copy by hand during a run fails
  the untouched check: its message says so. Each surface's new file opens with the block CONTRIBUTING.md's "Comments
  and documentation" describes. Two more from aids1 (report, section 9): the fixed `pump(0.5)` before "the log line: No
  problems · to upload: QRZ 1" (base32 `host_harness.mm:7275`) failed once under load and becomes a `waitUntil`; and a
  check of drawn colours draws with `displayRectIgnoringOpacity:inContext:` into an sRGB bitmap and reads its bytes, as
  aids1's palette checks do (`bitmapImageRepForCachingDisplayInRect` gives the screen's profile, so 0C1D12 reads as
  132618, and `colorAtX:y:` converts again; `aids1/tools/px.mm`). **Done 2026-11-21 (h9b, base37)**, as its report's
  sections 3 and 5 say; `kOnAirAgain` needed no seam (any run posts On Air once).
- **New QSO's "Spot when logging" grid: spare height with no owner.** Found by aids1 (report, section 9). The
  `NSGridView` (base32 `Panels/Qso/QsoPanel.mm:191-200`) gives its spare height to one of its rows, and which one varies
  between runs of the same tree: in snapshot `new-qso-spotted` the ClubsOTA box sits above the gap in one run and below
  it in the next. Not from aids1: the snapshot is taken before any Operating Aids or Clocks code runs. To fix: give the
  spare height an owner (a row, or the space under the grid). Until then the snapshot differs between runs.
- **A pruned key coming back (H9b).** `lang_check` counts a source string no table has as untranslated (822 are), so a
  pruned key used again isn't caught (h9a's mutant). The lead's call: a list of retired keys beside the tables that
  `extract_strings.py --check` fails on, seeded from `h9a/pruned-keys.json` (and md4's). And, from md4's mutant (a
  German key removed failed neither `lang_check` nor `lang_layout`, the item falling back to English): a rule that
  every table has the same keys (the five share 3,280 today), so a key lost from one table fails the check.
  **Done 2026-11-20 (keys1, base36):** `data/lang-retired.json`, `--retire` and `--restore`, and the same-keys rule.
- **Activations & Spots shows the old program's spots after a quick switch (a bug, after the spike).** Found by h9a.
  `spotsFetch()` returns at once while a fetch is loading (`ActivationsSpots.mm:281-283`); the program popup clears the
  list and calls it (`:418-424`); the fetch in flight answers with its own program (`:288`, `:351`), so the table shows
  POTA's spots under WWFF until the next minute's refresh. Met by choosing another program just after opening the
  panel, Refresh, or the minute's refresh. Smallest fix: drop an answer for a program no longer chosen and fetch again.
- **The harness's Map Display helpers (H9).** `styleOpen`, `styleWindow()`, `stylePanel()`, `closeStyle()`, `style()`,
  `stylePick()`, `styleSet()` (110 lines) still name the look "style"; H9's split renames them with Map Display's
  surface. For the split: a check that calls `recalculateKeyViewLoop` on a window changes what that window does when
  shown again in the harness (md3's N5 puts the links and the first responder back). **Renamed 2026-11-21 (h9b):**
  `mapDisplayButton`, `mapDisplayWindow()`, `mapDisplayPage()`, `closeMapDisplay()`, `mapDisplayControl()`,
  `mapDisplayPick()`, `mapDisplaySet()`, `mapDisplayGroupsOpen()`.
- **The Log Table's frame back 24 points short (to confirm by hand).** Found by h9b (report, section 11). With the Map's
  checks run without Operating Aids' before Arrange Panels, the Map's Log Table button closed the Log Table's frame and
  opened it again at `{864, 438}`, was `{864, 462}` (`h9b/logs/alone-a2-InteractiveMap.log`). In the whole run, and with
  the aids' checks first, it comes back the same. Which state of the console makes the difference wasn't found; no
  picture. On the owner's by-hand list.
- **The containment mode's file (the review, or after).** `tests/harness/PanelHosts.mm` (1,971 lines) is one interleaved
  run over about 40 shared lambdas; a folder with a file per panel once they are functions (h9b, report section 1).
  With it, h9c's three invariant checks there: all eleven panels in the console, the old layout chosen, and the end
  (`agreeAfter` declared in `Parts.h`, say as `paneltable::checkEveryPanel`; its probe, `h9c/probes/containment-probe.diff`
  in the trail, passed 570 of 570). They compare the places the mode's own checks don't ask, in two states the full run
  never reaches.
- **A harness part on a log it wasn't written for (the review).** Uploads' own code (`H.doc.replace(st + 12, …)` with no
  record found) throws `std::out_of_range` and ends the run (exit 250) instead of failing a check; its `after` prevents
  it. A guard in such checks makes it a failure. And for the documentation pass: one moved banner (`// ── Sync: … ──`,
  `tests/harness/SyncActivity.mm:274`, inside a part) becomes a plain comment.
- **Each surface alone, regularly (the owner's call).** h9b's recommendation: no CTest per surface (907 s together
  against the full run's ~415 s), but a loop of each surface alone before a release: about 15 minutes of the GUI lock,
  and 6 for the containment mode.
- **The harness's ini readers (H11).** `iniSetting`, `iniValue`, `ini()` and local copies read the ini five ways; the
  settings registry can give the harness one. **Done** (h11a, 2026-11-21): one reader, `ini()` and `iniValue()` in
  `tests/harness/Fixture/Settings.mm`, the latter through the core's `parse`.
- **The selected panel's dead "style" card (H8m).** `MapPanes.mm:138` (closed until opened) and `:175` still name the
  Style Options card, gone since Map Appearance. "style" may be stored in `mapSectionsOpen` by owners who opened it, so
  removing it treats that as stored data.
- **A closed place naming `mapstyle` as its neighbour (after the spike, if wanted).** Found by md2. `tidy` keeps a
  closed place by its own panel (`adif_layout.cpp:556-557`), so another panel's place beside Map Appearance or next to
  it keeps naming `mapstyle` and is written back so. Harmless: that panel reopens at the end of the top row (a core
  check pins it). Dropping such neighbours would be a core change.
- **Settings' first open (H12, G20).** Measured by md2: the Map's button making Settings with its 13 pages takes 1,103 ms
  in the harness (15 ms median once made). Building each page when it is first shown (G20) is what would shorten it.
- **Two Log Table selection slips while rows wait (UI only, after the spike).** Found by ltfix. `selectRow:` while
  rows wait (New QSO logging into the console as a cell is edited) selects by the new index among the rows shown, so a
  neighbouring row may be chosen; a click that ends an edit while rows wait doesn't leave the clicked row selected.
  Neither writes anything.
- **A section panel leaves an empty controls stack at each reopen (a bug, after the spike).** Found by wave 4, the
  same with containment off and on. `returnSection:` (`SettingsPage.mm:383-397`) moves the controls out of the stack
  `takeSection:` made, but leaves the stack in the panel's document with the four constraints `openSectionPanel` gave
  it; the next open adds another, pinned to the same edges (21 in Spot Configuration by the end of the containment
  mode). Nothing shows, but views and constraints grow with every open, for the plugin's life. To fix: remove the
  stack in `returnSection:`, or keep one per section.
- **New QSO's own window takes its frame's width (a bug, after the spike).** Found by wave 5, the same with
  containment off and on. `setRows:` keeps "any width the user gave it", but docked it reads the width of the content
  in the frame and gives it to the hidden own window, so after Fields..., a station change, a program spot or New
  QSO... while docked, New QSO next shown on its own is as wide as its frame was (863 in the harness, from 560). To
  fix: fit the own window only while it shows the content, or keep its own width.
- **The call field hasn't the keyboard after Start Logging (a bug, after the spike).** Found by wave 5, the same with
  containment off and on. `cmdNewQso` focuses CALL right after `show`, but during Start Logging the console is
  batching: the view isn't in its frame until the rebuild after the loop, and the rebuild leaves the console window
  its own first responder. New QSO... while docked focuses it as expected.
- **Start Logging given up hides the Map and the Log Table (a bug, after the spike).** Found by wave 5, the same with
  containment off and on. With a document that isn't ADIF in front, Start Logging shows its tip and no console;
  `abandon` (`disownAll:NO`; `undockAll:` before the clean-up) has given the Map and the Log Table their content back but doesn't show their windows
  again, so if they were on screen on their own they are gone (shown again from their menus). New QSO on its own is
  untouched. Wave 6 found that the hidden Map's spot feeds, space weather and beacons keep running after it (it isn't
  told it closed), in both modes; the containment mode's abandon check pins that, so the fix changes that check too.
- **Clocks' first height (decided 2026-11-19: containment's height accepted).** With the owner's six clocks, Clocks first opens 460 by 572 with
  containment off and 460 by 311 with it on: `fitHeight()` (`Clocks.mm:1219`) uses the shelf's intrinsic height, which
  depends on its width; off, the shelf hasn't been laid out when it is measured, so 261 points are left empty below the
  clocks; on, the host lays it out as it goes into the window, and the clocks fit. The containment height is the right
  one, and it is what remains once containment is the only path.
- **The Map's list height after the console closes (decided 2026-11-20: containment's kept).** Found by wave 6's
  proof. Without containment, each time the console gives the Map back to its own window (the console closed),
  `setContentView:` puts its view back unlaid, the split keeper sees the list at no height and takes it as yours, and
  `restorePane` falls back to the default 230 (it does below 110): the height you left is lost, and from the code its
  saved `mapListHeight` with it. With containment the host lays the view out as it goes in, and the list keeps its
  height. The lead's call, as for wave 5's caret: the setting's improvement (G2), and what remains after the clean-up.
- **New QSO's own window after the console closes (decided 2026-11-20: containment's kept).** Found by the
  clean-up's proof (cu1). With containment off, once the console closed with the Map in its frame, New QSO's own
  window, hidden, came back 30 points taller (560 by 768, against 738) and stayed so until the next Start Logging;
  shown on its own in that stretch it would have opened taller (inferred, not seen). The same kind as the Map's list
  height (the off path's swap of a window's content laying the view out late). The lead's call, as for the list:
  containment's frame, the only path now.
- **The clean-up, from wave 6 (done 2026-11-20, cu1).** `cw6-report.md`, section 9, lists every line only the off path uses: the
  window overrides and their callers (`ADIF_DOCKABLE_WINDOW`, `hosted`, `dockHost`, `console::show`, `hide`,
  `visible`, `content`, `retitle`, the console's `dock:`, `contentOf:`, `hide:closing:`, `retitle:`, and
  `dockHost`'s users in `Night.mm` and `Clocks.mm`); `windowOf:` and its nine callers, `frameToggled:`'s dead in both
  modes; the four `NSWindowWillCloseNotification` posts (`Console.mm:1005, 1069, 1274, 1308`; each `closedHost:` beside
  them stays, G19); the setting `windowContainment` and `ADIFLINT_CONTAINMENT`, `hostContent`'s off branches and every
  panel's else-branch; `CMakeLists.txt:386-391` (`host_harness_contained` becomes `host_harness`; its comment still
  says "the panels moved so far"); and in the harness `dockedIn`'s `dockHost` branch, `countWindowOf`, the G2-only
  checks, which then always hold, and every "With ADIFLINT_CONTAINMENT=0" comment and run. The windows' own
  `NSWindowWillCloseNotification` observers stay: a panel on its own still closes its window. With it, Settings'
  switch rows (below). Done as listed, but for eight places where the list was wrong or short (`cu1-report.md`,
  section 2; Log), among them the abandon check's count of window closings, kept.
- **VoiceOver's announcements from the docked Map (by hand).** Next Opportunity's "Opportunity
  n of N" and a style chosen or saved were posted on the Map's own window, hidden while it is docked; with
  containment they are posted on the window its content is in, the console's while docked (behind a tab, still its
  own, hidden). Apple's example posts an announcement on the main window (AppKit's `announcementRequested`, read
  through Context7 by wave 6, 2026-11-19). Hear both modes (`cw6-report.md`, section 7, item 5): if VoiceOver says
  nothing from the hidden window, containment fixes that too; behind a tab a later step could post on the console's.
  Since the clean-up (2026-11-20) the console's window is the only way; to hear the old one, build base29
  (`refs/spike/base29`) with the setting off.
- **Start Logging's Map not centred on the Home View (a bug, after the spike).** Found by wave 6, the same with
  containment off and on. `showForLogging` centres the Map on the Home View once the console lays out, but its frame is
  laid out again after, and the map keeps its west edge: a Home View at 43.07 N, 89.4 W ends at 43.07 N, 28.15 W (the
  zoom and the latitude right). Laid out before the centring, as wave 6's probe did, it stays on the Home View. Fix:
  centre once the frame's size is final (after the console's rebuild), or keep the centre as the frame resizes. The
  containment check takes both answers until then.
- **Settings → Map Detail's "The area shown on the Map" goes stale (a bug, after the spike).** Found by wave 6, the
  same in both modes. Its choices are worked out when Settings is first made and again only after a region is
  downloaded or removed (`refreshMapDetail`, `SettingsWindow.mm:665`): Settings first opened with the Map closed
  doesn't offer the area until then, and still offers it after the Map has closed. Work them out as the page shows.
- **The Map after wave 6 (H8m).** The four helpers (`setMapTitle`, `makeFirstResponder`, `contentWindow`, `announce`)
  are what the Map's view controller will own; the seven "made yet" tests (`!mw.window`) become "made"; the shortcut
  block on the window becomes the controller's key handling; the close observer on the window, beside the console's
  notification, one "closed" from the host. The two `layoutIfNeeded` lines (`MapWindow.mm:1719`, `MapPanes.mm:178`)
  lay out nothing of the docked Map in either mode, so `revealSection`'s scroll to a card in the docked Map may use
  frames not yet laid out (inferred, not seen): drop or move them with the structure. `Map.h` imports Cocoa only for
  what `mapWindow()` needed. After the clean-up (cu1), `mw.window` is left for its made-yet tests, its making and
  centring, `announce`'s fallback behind a tab, the two `layoutIfNeeded` lines and the close observer beside the
  console's notification; `keyEquivalent` is a window-host property only the Map uses, reached through its host.
- **The harness after wave 6 (H9).** The shared retitle check now takes the rest of a window's title after the panel's
  name as its frame's title (the Map's "— sample.adi") for every panel, a little looser for the Static Map and QSO
  Details, whose rest should be empty: give each panel the rest it expects. The full harness's Map section (`mapw`,
  about 440 uses) reaches the Map through its window, right only while it is on its own (wave 6's where-diagnostic);
  after the clean-up `panelView(mapw)` is right everywhere. `captureTimers` keeps two lists (`gTimersMade`,
  `gScheduledMade`); `containedController` finds a panel by its title, which works for the Map only because the host
  titles its view controller with the window. One timing failure seen once, "WWFF spots: 3 rows" (Activations &
  Spots' fixture not in its table within its 2 s), in wave 6's suite run with base28's code, not repeated since: if it
  comes back, wait for the rows, not a fixed time. After the clean-up (cu1) the containment mode is the
  panels-in-their-hosts mode, keeping the old vocabulary for H9 to name (`dockedIn`, `containedController`,
  `Contained`, `containedChecks`, `ADIFLINT_TEST_CONTAINMENT`, the test's name and its "Containment:" messages);
  `panelView` keeps a fallback to a window's content view for windows that are no panel's; Arrange Panels and
  `windowShows` find windows by `panelItem`; the full harness's `mapw` is right everywhere. A probe that
  recalculates the console's key view loop at every check breaks New QSO's Tab check.
- **The names the clean-up left (H6b).** cu1 renamed only what it rewrote or emptied (`ADIFDockable` folded into
  `ADIFWindowHost`, `dockItem` to `panelItem`, `ADIF_DOCKABLE_WINDOW` to `ADIF_WINDOW_HOST`, `undockAll:` to
  `disownAll:`). Left, no longer describing anything or the console's dock vocabulary (`cu1-report.md`, section 3):
  `ADIFDockItem` and `kDockNone` to `kDockCount` (`Console.h`, `PanelTable.mm`, `Console.mm`, `Panels.h`), G1's panel
  id in their place; the console's `hideHost:`, `hostShows:` and `retitleHost:`, named apart from window versions now
  gone; `docked` as a local, and "docked" in comments for "in the console" (the console, the Map, New QSO, QSO Details,
  the Static Map, Sync Activity, the section panels, `UI/Controls.h`, and `Tools/TaskWindow.h`'s "never docks");
  `theme::rehost` and `ADIFNightRetint`; the panels' `window` fields beside `host`, whose made-yet tests could ask the
  host; `ADIFHostPanel` and `ADIFHostWindow` against 10.2's `ADIFWindowHost`, now the protocol's name.
  `adif_layout.cpp`'s `dockItemPanel` reads old settings: stored data, its meaning kept.
  **Done for the names** (H6b, 2026-11-23): `docked` out of the console's code, `theme::retint`. `ADIFNightRetint`
  stays (it says what it does), and so do `hideHost:`, `hostShows:` and `retitleHost:` (`hide:` is
  `NSApplication`'s action and the console is its window's delegate; `shows:` is taken). The index, the panels'
  `window` fields and the two host classes are H6c's: **done** 2026-11-23 (the index gone; the fields gone, the Map's
  with h8m3a, 2026-12-06; the host classes private to the window host). `ADIFMapPanel`, a view in a Map
  file, is `ADIFFloatingControlsView` since h8m3a (the lead's choice, after the code's own "floating
  controls").
- **Two more places a panel could lose (H6c's proposals).** Console Layout Options' Visible Panels from a group
  number in the panel table's entry (sorting the entries by group, stably, gives today's menu exactly), and the
  harness's containment list read from the Panels menu, as `PanelTable.mm` already reads it: a panel would then be
  its id, its entry and its module. Also `logtable::window()`, which nothing calls.
- **The tests by surface and file (the owner's, 2026-11-28; after the spike).** Reorganise the tests into suites that line
  up with the panels, Settings' pages and other sections, their UI files and their logic, so a change runs only its suites
  (overlap is fine; fewer checks a run is the point). Today a change pays for the whole suite (about 25 minutes). The
  main thing to fix is order: a surface run alone fails checks that need earlier surfaces (the `InteractiveMap` surface
  40). Likely parts: each surface sets itself up; a map from source files to suites, checked so a new file must be mapped;
  a runner choosing suites from `git diff`; `adif_tests` split by core module; the whole suite kept for merges and
  releases. Planned at Exit, after the Review.
- **From Settings' last four pages (j3b; `j3b-report.md`, section 9).** Done from j3a's list: the four pages' rows and
  switches, `field` gone, Sync's sheet, the two cleanups; from j2b's: the Map's page names. Open: the Accounts
  explanation could name Option-Up and Option-Down; Tab stops on headings and clocks only with keyboard navigation on
  (the owner's call); Accounts', nodes', applications' and steps' Remove act at once, with no question (AL1: a sheet,
  J3b's `ask:details:action:then:`, where it can't be taken back, an account's credential first); "Applications" and
  "Sync" in the sidebar and Applications' card texts have no translation (base's); a sweep of the harness's other
  fixed `pump()` waits before a read; `setAvailable:reason:` asks `sayReasons` even when nothing changed; Spot Sources
  rebuilds its cards on every status arrival (reusing them may take back J3b's cost); the other search checks may have
  the loophole J3b closed; lines over 150 columns (the Review).
- **From Settings' rows (j3a; `j3a-report.md`, section 9).** For J3b: Accounts', Spot Sources' and Applications' header
  switches; their rows from `field` (18 calls; then `field` goes); Sync's Remove a sheet as Database's are (the last
  `ADIFLINT_TEST_CONFIRM`); the row checks' page lists extended to its four pages. For the owner to weigh: a group whose
  rows are all dimmed for one reason says it under each (Map Display's Spots, nine times), where one line under the card
  would be quieter; a card holding one row named as the card (General's Night Mode, Offline Mode, Slow Network
  Connection and Language) says its name twice. Check Now dims as a button, its reason the status line under it. Local
  Logbooks' Add... is disabled with no note of its own when the database can't open. Distance rings stay dimmed until the
  Map has a home, even with Your Station's grid set ("your grid first" is then not so). The profile cards' Save and
  Revert stay (a profile is several fields saved together).
- **From Reference Data (j2b; `j2b-report.md`, section 9).** `Stop` for country data, LoTW users, IOTA groups, POTA parks
  and park outlines needs each download to keep something to cancel (`parkoutlines::download` drops the tasks it
  starts). A section panel opened mid-download resets those rows' busy flag (`SectionPanels.mm`'s `ensureSettings`,
  base52 too). LoTW users' weekly refresh tells Settings nothing, and its status says "press Update" beside a Download
  button (`Services/LotwUsers.mm`). For h8m2d's files: `Map.mm`'s "(Settings, POTA Parks)" and three Map comments
  name the old pages (done, J3b and h8m3a; left, a visible change: the Spots card's help, "Settings (Spots)", for Spot Sources). For J3a: the outlines' switch row has no search entry; the regions' "Region:" and "Detail:"
  keep their colons. For the harness: hold an `NSProcessInfo` activity for the whole run (App Nap with the display
  asleep); the `InteractiveMap` surface run alone fails 40 checks it needs other surfaces for (base52 too).
- **From Settings' pages merged (j2a; `j2a-report.md`, section 9).** For J2b: `pota` and `map` as aliases of `data` (each
  with its old title), the POTA Parks card's move between pages gone, the page lists in `tests/harness/Settings.mm`. For
  J3a: the ADIF Version pop-up's widest choice (300 to 349 points in four languages against 260), now on Linting; two
  hairlines at the top of Station & Profiles (base's Station page too); Check Now on its own row. The project's URL is
  written in four places (`ADIFLint.mm`'s `kProjectUrl`, `MapWindow.mm`'s Help, `Services/Spots.mm`'s user agent,
  `LintingPage.mm`): one constant in Foundation. The registry's owner names "Preferences" and "Online Accounts" name
  parts by old page titles (left: an owner is a part, not a page). `-[ADIFStationPage stationProfiles:]` is dead (base's).
  The old titles' translations could be added as search terms.
- **From the contact on the map (mapqso; `mapqso-report.md`, its by-hand list, "Not built, or built otherwise",
  "Findings that aren't this step's" and "Speed").** The owner by hand: the marker on a real display while logging, the
  move at the usual zoom and at 1×; a drag, a pinch and held arrow keys while the callbook is asked; a field left by a
  click on the map with the Map and New QSO in one console frame; Night Mode in a dark room, Increase Contrast and
  VoiceOver; a real callbook's answers and a real park list. For a native speaker: the ten new strings in each language
  (`mapqso/scripts/add_strings.py` lists them), "about" before a call most of all. Found, not this step's: a QSO logged
  before its callbook answers lets the late answer fill the next contact's empty fields (older than this work);
  `spike-test.sh` doesn't keep the display awake, and checks that read the window server's picture fail while it sleeps.
  For the Review: on the 30k log's gestures malloc kept more freed memory in four of this work's five runs (`bench/memory/`,
  cause not known); the marker in Export PNG and Copy Map (read, not tried); and "a call settles" is said twice, Elmer's
  own (`gAids.entered` and its own end-of-editing observer) beside `currentqso::settled()`, the two differing with Look
  up off (Elmer at 0.6 s after the last key, the Map when a field is left): one, in `currentqso`.
- **From Operating Aids as blocks (elmer2; `elmer2-report.md`, "By hand, for the owner", "Not built, or built otherwise"
  and "What went wrong").** The owner by hand: VoiceOver block by block in a tall window, and a copy's "Copied: … Next: …"
  said once; a call typed slowly with the real lookup, the panel still until it answers or CALL is left; a copy while the
  keyboard is in New QSO, pasted into a keyer; the window and a console divider dragged past both heights; Night Mode and
  Status Display at Large from the operating distance; the Region shown for your own callsign, and the band plan against
  your licence. For a native speaker: the 77 new strings (`elmer2/strings.tsv`, each beside its five translations), the
  twenty Q-code meanings, the band plan's uses, "Send next", "You might" and "From the lookup, so listen for it" most of all.
  For the Review: the same cut by bytes is left in `Services/Lookup.mm` (a service's message, 300 bytes), `Tools/Uploads.mm`
  (a program's output, 600) and `adif_services.cpp` (`pageWords`, 240), read, not tried; `updateAids` runs at each change in
  the form while the panel was never opened, and builds its menu again each time; Portable's 14 ms is the activation counted
  over the whole log at each change (kept until the log changes, in `Services/Station`); the ARRL's plan was not fetched, so
  check 47 CFR 97.301 and 97.305 before saying more about US limits; the Hide link's tooltip still says that Suggestions at
  Once turns the aids off for good (`UI/AidsView.mm`), untrue since 42d01eb.
- **From the windows' frames (S1; `s1-report.md`).** The owner by hand: two displays, one unplugged and plugged in again with
  windows open and at a start; the Map closed, and Nextpad++ quit, in full screen; the green button's tiling. For the
  Review: should macOS fail to put a window into full screen, its keeper waits for an exit that never comes and stops
  keeping that window's frame until it is made again (only the window's delegate is told, `windowDidFailToEnterFullScreen:`;
  found by reading, not seen). The Map's first open is some 40 ms slower since base71 (1,195 to 1,237 ms at the median, five
  pairs; `j7-report.md`, the lead's measurements): not looked into.
- **From task windows (J6; `j6a-report.md` sections 7 to 9, `j6b-report.md` sections 6, 7, 10 and 11).** For S1 (done,
  2026-12-13; G22, every window's frame with the layouts): task windows need a stable id each (none today; their titles are
  translated and change), a map of their own beside `Arrangement::windows`, version 1 still, restore and record in
  `makeHost` in place of `center` (fitted to a screen and the least size), the families' choice (one frame each or one
  per family, the owner's), and Reset, backups and layout switching. For K2b's merge: the Map's Export PNG... as a
  sheet through `ui::chooseSave(window, ...)` (the app-modal form is gone); the Map's NOAA SWPC and Help links through
  `ADIFOpenURL(url, refused)`, said in its status bar. For G26: the Record panel's `NSPanel` (`RecordPanelGlue.mm`)
  is the last window made outside the window host. For the strings step: About's first button is an untranslated
  "OK". The owner by hand: full screen, Spaces, ⌘` and the Window menu, Nextpad++'s ⌘S and ⌘F with a task window in
  front, every new sheet, Offline Mode's status line, Enrich Log in each language.
- **From the Map's HIG items, the panes and the strings (J7, K3a, strings; `j7-report.md`, `k3a-report.md` and
  `strings-report.md`, their last sections).** The owner by hand: VoiceOver by ear on the map (the legend, the rotor, a
  press); ⌥⌘[ and ⌥⌘] on a keyboard that needs Option for [ and ]; ⌘↩ and ⌘L acting on the Map from another window while
  it shows; the panes' slide and Reduce Motion; VoiceOver on the dividers. Answered by the owner (2026-12-13): today's
  sidebar stays (the preview is `refs/spike/k3a-preview`, not merged), and the Map's keys are right. For a native speaker: every new translation (`strings/strings-changed.txt`). Left
  untranslated: the Applications, Sync and General pages' own texts, Sync.mm's other 36 messages, and Capture.mm's
  "waiting" line, joined from pieces. Night: many marks' fills alone stay under 3:1, each now set apart by its light edge.
- **From the Map's toolbar (K2; `k2a-report.md` section 8, `k2b-report.md` sections 2.1, 7 and 9).** For J7 (done, 2026-12-13): the
  menu bar's route for every toolbar and More action (Focus Map, Save View, Copy Map, Export PNG, Map Display, Find
  on Map), and View's Customize Toolbar... and Show/Hide Toolbar (`runToolbarCustomizationPalette:`,
  `toggleToolbarShown:`, nil-targeted); ⌘F's route when the Map's own window isn't key. For K3: the tracking
  separators once the panes are a split view; `toolbarImmovableItemIdentifiers:` (13.0) if the owner wants the
  leading edge fixed (HIG); the Map's least size in a frame (Start Logging's map is 508 × 385, too low to centre
  43 N at 2.5×). For K6: glass and Reduce Transparency, the bell's badge, Night over a glass toolbar. Night's
  filter on the title bar would need `ADIFNightRetint` if AppKit made the container again (full screen, a style
  change). For the owner: whether Reset should also restore the Map window's frame and panes (k2b recommends not);
  the 45 ms of the first open, if wanted back. For the comments pass: `Windowing/Panels.h`'s `toolbar` field still
  says "and in the Map's". Future benchmarks against base68 should expect the mid-gesture pictures to differ.
- **From the layer table (h8m3b; `h8m3b-report.md`, section 9).** For K3: the panes as `NSSplitViewController`
  change what the user sees (section 3: the map to the window's edges when a pane hides, which pane gives way on a
  drag, a stored width's clamp, the splitters' values for VoiceOver, an animated sidebar), the owner's choice first;
  the parent view controller in a console frame not probed. For J7: VoiceOver's elements on the map, from the
  table's slots (`title`, `about`, each legend row's and hit part's layer). For the owner: Spots' menu offers Worked
  Areas' Shading though Spots has no worked areas, and the legend puts IOTA's section after Spots' (both base67's;
  changing either is visible). For a tidy: `SortChoice` is still in `MapInternal.h` though only `MapList.mm` uses
  it; a failing box check reads "US states's show box" (`Layers.mm`, shown only on failure).
- **From `cmdMap()` in parts (h8m3a; `h8m3a-report.md`, section 10).** For h8m3b (done 2026-12-07, but the split view, left to K3): `NSSplitViewController` goes into
  `makePanes()` and `paneLeastSizes()` (`MapPanes.mm`: the split keeper, `showPane`, `restorePane`, Focus Map), each
  pane's maker becoming its item's `loadView`; the layer table's other half starts at `MapSidebar.mm`'s `layerBox()`
  and `layerGroupCards()`. Settle the press's longest hold on the 10k globe (0.8 ms, 5%) first: the rounds' order
  alternated and the hold's parts timed (the list's refill, the layout pass, the made-ahead slices). `mw`'s fields one
  file owns (ParkFilter's five, WatchList's two, `styleChangesPopover`) into those files; the 13 header items one file
  uses file-private. For K2: the header's 28 fields are read by 13 files. For the owner: the Awards card in a narrow
  panel keeps its counts and cuts its names ("DXCC…" against "1 / 1…"), as base66 did; the Situation card's rows
  cut their names too. For the strings: "Settings (Spots)" in the Spots card's help and two PSKReporter messages
  name Spot Sources' old name (a visible change in five tables). For the harness: views side by side that resist
  compression alike could hide another such tie (`hasAmbiguousLayout` in the narrow states, untried).
- **From the type and colour tokens (J5; `j5-report.md`, sections 1.3 and 8).** Run alone (`ADIFLINT_TEST_SURFACES`),
  `Editor.settings` looks for Editor's switches in whatever page Settings opens on and throws on nil
  (`tests/harness/Editor.mm:289`, base64's too): show the Editor page first and loop only over switches found. The
  90 plain `NSFont.systemFontSize` and `smallSystemFontSize` uses in 26 files onto `body()` and `small()` (no visible
  change). Direct system colours in AccountCard, SourceCard, ReferenceDataPage, GeneralPage, Console and Tools/Aids
  onto the tokens. The Map's list (its sizes, five below 10 points; its colours; its own hex helpers; the feed dot's
  symbol to match the sources') for h8m3 and K2. A token check beside `check_layers.py`, after the plain sizes move.
- **From the terrain kept as grey images (h8m2f; `h8m2f-report.md`, section 15).** Where the screen shrinks the
  terrain (a flat map from 1x to about 3x) base's time stays: Core Animation shrinks an image it can upload with the
  GPU's filter and an indexed one with CoreGraphics', and a copy resampled first matches only the most shrunk views.
  Drawn by CoreGraphics in the Map's context, the kept images were a level or two off in 55 pixels of a picture's
  bottom row at some transforms, not reproduced alone: to find before Export or the turn's tiles use them (they would
  be faster). The rule's crossover measured on the Retina screen only (about 6x on a scale-1 screen): worth a look on
  an external screen. The first drawing's making of the kept images not timed apart. Sync Activity's "New QSO
  follows the radio" waits a fixed 0.3 s for MacLoggerDX's listener after Save: a `waitUntil` on the listener
  instead.
- **From the globe's pictures made during a gesture (h8m2d; `h8m2d-report.md`, section 6).** Taken up from h8m2c's and
  h8m2b's: the region made again during a gesture and the world's first tile in slices (A), `setQsosPerBand:`,
  `setParkFilter:` and `setParkPlaces:` (F), the ground's memory (D); the heaviest ends' commit explained (Core
  Animation expanding the terrain's indexed images, 152 ms; C would remove it). Still open, for h8m3 and after: a tile
  of 128 texels meeting the US's worked counties costs 30 to 45 ms (each county a path of its own; one path a colour
  for the turn's pictures would cut it), and the heavy layers' region takes longer to make than a held key's run; C in
  a form Core Animation renders as base's (taken up by h8m2f, 2026-12-05: no kept form is base's where the screen
  shrinks the terrain; merged where it enlarges it); E as a bitmap of the markers layer's own; B for the owner's eye; "held otherwise" (the
  lines layer not byte-stable on the screen, base52 too) and the globe's pan's distance in the benchmark's ends set.
  With h8m2d merged, J2b's renames in the Map's files (`Map.mm`'s "(Settings, POTA Parks)", three Map comments) are
  free to make. From its fix (base56): the turned frame against the sharp one on every layer set, not the default
  alone (the benchmark's set "sharp" keeps both pictures; a count of pixels past 32 levels, the trail's
  `turnfix/diff.swift`, would have caught the grey blocks), for the Map step after.
- **From the globe's turn and the gestures' drawing (h8m2c; `h8m2c-report.md`, "Found and not fixed").** For the
  owner to weigh (by-hand item 1): where the globe's pictures don't hold the view (held arrow keys, a turn past some 10
  degrees at 1x and below, a pinch past 1.5 times, a gesture just after the globe is chosen) its steps are drawn, at 8
  to 12 frames a second with the heavy layers and 3 to 9 by Night; the ways on, not built: the region made again while a
  gesture pauses, a denser region (2 times: 1.8 times the memory), the world's picture allowed nearer the middle for a
  step or two (softer). The world picture's first tile after the globe is chosen holds the main thread 1.1 to 1.3 s with
  the heavy layers (80 to 240 ms default): the projection made in slices or off the main thread. For h8m2d: the
  pictures' memory (the region's density and the world's headroom are `MapTurn.mm`'s knobs); the relief's levels kept
  converted (a flat map's end 176 to 221 ms with the terrain, and one step in most gestures); Night on the GPU at rest
  and in a flat map's steps (by Night a step draws the marks too). Also: the labels turn with the surface on the globe
  and are laid upright at the end; the marks could turn with the globe from a texture of their own; the making's
  slices on the heavy layers last a tile (15 to 90 ms); `setQsosPerBand:` marks the log on every refresh.
- **From the Map's cached layers (h8m2b; `h8m2b-report.md`, "Found and not fixed").** For h8m2d: the memory (some 470 MB
  more; the agent's estimate: the chrome's, hover's and the selection's stores sized to what they draw and a hidden
  layer's contents let go, 100 to 120 MB; the ground kept only where it is seen, 40 to 120 MB; live, the spot lines
  and the sky in one store, 41 to 80 MB); the heaviest ends' commit; the lines and chrome layers not byte-stable on
  the screen after a projection change. For h8m2c: `projectedLayer` reprojecting the base map for each globe centre
  (paid at every sharp frame during a turn). `setParkFilter:` and `setParkPlaces:` mark the markers on every refresh
  (no `==` on the filters). For the Review: `lookChanges` in `MapLayerTable.h` lists each layer's look fields by hand,
  and nothing makes it grow with `ADIFMapLook` (a field added and not listed leaves a layer stale until another mark).
  For h8m3: the layer table's other half (the sidebar's boxes and settings, the legend's rows, the hit test, VoiceOver).
- **A panel's window titled from its entry (the “Elmer” rename's proposals; `elmer-report.md`, section 3).** Every
  panel's module titles its window by hand (`QsoPanel.mm`, `Clocks.mm`, `LogTable.mm`, `StaticMap.mm`, `QsoDetails.mm`,
  `SyncActivity.mm`, `ActivationsSpots.mm`, `MapWindow.mm`); only the Aids' (since the rename) and Settings' section
  panels read their entry. `windowing::makeHost` could title a panel's window from its entry, and each panel retitle it
  when the language changes. Also: the entry's tip repeats its title ("{panel}: …" composed by the Map's toolbar would
  say it once; it changes six tips' keys); the harness's containment list and its German names read from the Panels
  menu and `de.json` rather than written out. For the owner: two Korean tips that name their panels otherwise than their
  titles (`PanelTable.mm`'s known list). For the docs: `docs/images/operating-aids.png` and `operating-aids-scripts.png`
  show the old heading ("Operating Aids (Social)"), to be made again with `tools/docs-screenshots.sh`; the other
  session's `PANEL_PRESENTATIONS.md` (its line on the rename) and `LAYOUT_STENCILS_PLAN.md` name the panel by its old
  name.
- **From Phase J's census (j0; `j0-report.md`, section 3).** Two bugs, after the spike or in their J step: the Offline
  Mode alert (`Foundation/Network.mm:39-45`); "Add N Queued QSOs" (`SyncActivity.mm:239`).
- **From Settings per HIG (j1; `j1-report.md`, sections 2.3 and 5).** For J3a: Editor's ADIF version pop-up cuts its
  longest choice short in German, Spanish, French and Japanese (as on base, whatever the window's width). For J2a: a
  remembered page J2 retires (`profiles`, `pota`, `map`, `application`) opens at Station; map each to its merged page, with
  the alias table `selectCategory:` will use. For the Review: the guide's pictures of Settings, made again with
  `tools/docs-screenshots.sh`; the TQSL check's lost margin (above), cause not found.
- **The comments the panel-by-id step left (the Review).** `h6c-report.md`, section 10: "docks itself", "docks
  into its place", "What has docked" and "an undocked window" in `Console.h` and `Console.mm`, "while docked" in
  `SectionPanels.mm`; `Console.mm`'s `// ──` banners (CONTRIBUTING asks for `#pragma mark -`); and the two class
  comments moved into `WindowHost.mm` ("The panel the tool windows are", "A normal window: New QSO"), each now
  more panels'.
- **The comments and messages the second vocabulary pass left (the Review).** `h6b-report.md`, section 6: about
  20 comments that need rewording rather than a word for a word (the look's: `MapView.h:59`, `MapPanes.mm:137`,
  `MapWindow.mm:298`, `:1503-1504`; the console's "docks itself" and its kind; "Monitor" where Capture or Sync
  Activity is meant), history in comments ("it was Map Appearance", `ADIFFlowView`, `ADIFButtonRow`), the
  harness's own dock words (`docked` in `PanelHosts.mm` and 12 more files) and its check messages naming old words
  ("Style Options" in ten, "the Contact Map", "Monitor"): a message changed changes the suite's log, so the
  Review decides them.
- **The Map's "Today" line reads "the last at 08::5" (a bug, after the spike).** Found by the clean-up's proof, the
  same in both trees. For a QSO at 08:55, `SelectedPanel.mm:1095` puts a colon into a time that `displayTime`
  (`adif_world.cpp:191`) has already formatted ("08:55" becomes "08" + ":" + ":5"). Fix: show the formatted time as
  it is, and check the line in the harness.
- **`windowContainment`, a retired key (H11).** Since the clean-up it is never read or written, and an ini that has it
  keeps the line (checked, seeded with `=0`), as with `mapStyleGroupsOpen`: the registry lists it as retired. **Done** (h11a): both declared with the state
  "stored" (written back as they are, read by nothing).
  Settings' search knows toggle rows' names from a table `toggleRow()` keeps (`isToggleName`); the declarations can
  give search the names directly, and that table go.
- **A test for the docked spreadsheet (I or J).** The Log Table's editing is checked undocked; a harness
  check that types into a cell of the docked Log Table, and receives rows mid-edit, would pin down the
  fix F1 brought.
- **Reordering without a pointer (J): done 2026-12-01 (J3b, base57).**
- **A possible bug (after the spike): fixed 2026-12-01 (J3b, base57)** (a dragged card scrolls the view its list is in).
- **The gap look's drag source (H8): done 2026-11-18.** The heading and the handle are in `UI/Cards`
  (`ADIFCardLiftHeader`, `ADIFCardGrip`), and the drag glue is the card column's (sp1, see Log).
- **A possible retain cycle (after the spike).** Spot Sources' spots observer block holds the panel
  strongly while the panel keeps the token (`Settings/Pages/SpotSourcesPage.mm`).
- **Debug builds (I).** `ui::observe` asserts the main thread; it is new for five notifications
  (`ADIFParkOutlinesChanged` among them, whose posters were not all traced). Only Release builds run in
  the suite: a debug run of the harness belongs with G17.
- **The Record panel's tooltips (after the spike).** `symbolButton`'s tips there ("Previous record",
  "Next record", "Add a field to this record", "Remove the selected field") are never translated and are
  not in the strings list: a bug, left alone under the ground rules.
- **Strings built from English pieces (after the spike).** Some log tools' status lines may not be
  translatable: Remove Duplicates' "Removed …", Cabrillo's "Could not save: …" and "Saved … to …", the
  headings menu's "Remove FIELD from Every Record", and "This document has no ADIF records." set without
  `tr()` in Bulk Edit and Remove Duplicates. To check whether `setStatus:` translates.
- **A crash before the Interactive Map first opens (fixed 2026-11-18, see Log).** The
  Map's view is made only by `cmdMap()`, and `map::chaseLines`, `nextOpportunity`, `spotPlaceFor` and
  `spotInfoFor` read `mw.view.spots` without checking for it: a message to nil returning a C++ reference
  gives a null reference (h8d built a toy of the same shape, which segfaults). So the Static Map showing
  a contact with no grid, or Operating Aids in the Chasing style (a saved setting), before the Map has
  been opened would likely crash. Not reproduced in the plugin, because the harness opens the Map first;
  it predates the spike's changes (they call the same functions at the same moments).
- **Why a clock's font or colour was nil (open; the crash itself fixed 2026-11-18).** Each LED display's
  colour is set once from a fixed table and never cleared, and its AM/PM font is made at each draw, yet
  one of them was nil while the display drew in the owner's Nextpad++. `canDrawText` in
  `Panels/Clocks/Clocks.mm` logs the first time ("ADIF Lint: a clock's text had no …", with which, the
  thread and whether the view is in a window); the owner's next trial reads it with
  `log show --last 1h --predicate 'eventMessage CONTAINS "ADIF Lint: a clock"'`. The log line goes once the
  cause is known. The second trial (2026-11-18) logged none from Nextpad++: still not seen again.
- **The Static Map after Log QSO (a possible bug, after the spike).** New QSO doesn't publish its cleared
  fields after logging (`Panels/Qso/NewQso.mm`, the logging block), so the Static Map and QSO Details keep
  showing the logged contact until the next edit; inferred from the code by the planning pass, not seen.
- **Enrich's Apply (after the spike).** Enrich applies its edits without marking the buffer as validated on
  request, unlike every other tool's `adifhost::apply`; kept exact in H8 (`adifhost::` edit and recheck
  calls), to decide whether it should match the others. Since H10 (2026-11-21) its writes go through the checked call
  (`applyEdits` with the version) and each change is followed by record identity; only this difference remains.
- **The tools' refresh in two halves (after the spike).** The shell's refresh pass calls
  `logtools::documentChanged()` and `documentChangedLast()` with Activations & Spots between them, only to
  keep the order they always ran in (Summary to Export Activation Logs, then Spots, then Organize and
  Export CSV). If none reads what another writes (h8c found none), they can be one call with Spots
  after them.
- **Settings, kept exact in H8 (after the spike).** Found by the Settings design pass: the Add Spot Source
  sheet attaches to the Settings window (or floats) when opened from the Spot Configuration panel; the
  Station page's `stationProfiles:` is dead code (no control sends it; its dead fallback went when its block was inlined,
  3b). (The Spot Sources autoscroll and its observer's
  strong hold are listed above.)
- **Two join helpers (after the spike).** `Services/SpecUpdate.mm` keeps its own `joined`, which puts a
  separator before an empty item where `ADIFJoined` doesn't; one could replace the other once the
  difference is checked.
- **TQSL's two halves (after the spike).** h8f kept one namespace, `tqslcert`, across
  `Services/TqslCertificates` and the passphrase sheet in `Tools/TqslPassphrase`, so the moved code is
  unchanged; every other unit has a namespace of its own. And the harness never reaches four of the
  sheet's paths: Enter Passphrase… with none saved (`ask` true), a second sheet while one is open,
  `openTqsl` (no TQSL in the tests), and Save's no-passphrase, unreadable-key and Keychain-failure
  branches. Read and built, not run.
- **A refused Start Logging closes windows (a bug, after the spike).** With the document not a log, Start Logging opens
  the console, adopts the panels before New QSO in its order (the Map, the Log Table), finds New QSO won't open, and
  abandons (`Windowing/Console.mm`, `openPreset:` and `abandon`): the Map's and the Log Table's own windows, open
  before, are gone and nothing shows. Every place agrees, so the invariant passes ("Start Logging refused, the document
  no log"). Smallest fix: ask whether New QSO can open before adopting anything, or have `abandon` show again, in its
  own window, each panel it took from one. Found by h9c; on the owner's by-hand list.
- **A section panel's page grows with each open (Phase I, with G18).** Opening Spot Configuration or Your Station as a
  panel moves the Settings section's controls into a new stack on the panel's page (`Settings/SettingsPage.mm`
  `takeSection:`, from `Settings/SectionPanels.mm` `openSectionPanel`); closing moves them back (`returnSection:`) but
  leaves the empty stack and its constraints: one stack and about 18 constraints more per open, for as long as
  Nextpad++ runs. Nothing shows wrong. Smallest fix: `[out removeFromSuperview]` at the end of `returnSection:`, or
  one stack reused. Found by h9c (measured: 1,217, 1,289 and 1,559 constraints after the 1st, 5th and 20th open).
- **From H8m's benchmark (h8mb; `h8mb-report.md`, "Found and not fixed").** For the owner: `xcrun xctrace` (Instruments
  from the command line) needs the Xcode licence accepted on this Mac (`sudo xcodebuild -license`); the tool called by its
  path works meanwhile. For h8m2: the backing store is 16-bit floating point on this XDR screen, so whether the Map's layers
  can draw in 8 bits (`CALayer.contentsFormat`) is worth researching, then probing. For measuring: with the screen asleep the
  commit takes up to 37 times as long (the script keeps it awake, `caffeinate -d -i`); Spots' pictures follow the clock, so a
  picture comparison leaves them out; the harness can't make magnify events (the pinch is an object answering
  `magnification` and `locationInWindow`).
- **From H8m's gesture step (h8m2a; `h8m2a-report.md`, "Found and not fixed").** For h8m2b: the legend, the
  scale bar, the info box, the spot rate and the credit line are drawn in the picture, so they move with it during
  a gesture (a layer of their own above the frame); and in one case (a gesture's end, then a click and a step in
  the same turn of the run loop) the settle drew twice where once was expected. For h8m3: in some runs the sharp
  frame took up to 1.7 times as long, all its parts alike (the CPU's clock after near-idle steps, it seems); and
  adding a QSO with no home grid can reset the view (the projection's centre is the log's squares' middle, so a
  new square moves it and `setProjector:` shows the world: `Map.mm:255-271`; existing behaviour). For any later
  check of what the screen shows: `renderInContext:` draws a layer-backed view again rather than reading its
  picture, so it needs the window server's.
- **From H8m's first speed step (h8m1; `h8m1-report.md`, "Found and not fixed").** For h8m2b: a combined path's
  subpaths out of view still count in CoreGraphics' stroke (a pixel or two), so skipping what is out of view in a layer
  drawn as one path needs its pictures checked; `projectedLayer`'s cache is shared by every Map view and keyed by the
  globe's centre, so each turn reprojects the base map. Keys to make firmer: the park list's identity is its data
  pointer and size (`ADIFPotaParksChangedNotification`'s count would be firmer); the overlays' outlines are keyed by an
  area's address, right while the overlays are never freed (written beside it); `bandColor:` compares the band counts
  with a static copy at each call. Map Detail's Check Size stayed at "Checking..." for 80 seconds late in a whole
  harness run (alone it passes): the harness's Settings and network stand-in, for h12a (taken there).
- **From H12's second half (h12b; `h12b-report.md`, section 8).** The Keychain is still asked on two threads at once
  (Settings' status snapshot on its queue; Save, Test Sign-In, Remove, passphrases, lookups and uploads on the main
  thread), where Apple says to serialize: one lock round the eight `SecItem…` calls (`Integrations.mm`, `Lookup.mm`),
  or the main thread's sent to the snapshot's queue, with the owner's Keychain on the by-hand list. A post off the
  main thread is named by its notification, its poster only in the backtrace: a `ui::post` helper asserting at the
  call would name it, with `check_layers.py` taught the helper (the Review). `localdb::with`'s blocks rely on running
  on the caller's thread (`dispatch_sync` runs them there "whenever possible"): Sync's logbook popup and Database's
  list are filled inside one (`SyncPage.mm:362`, `DatabasePage.mm:164`); a block that only reads the database, its
  result used after (the Review). For h8m2b: the Map's own entry points asserted (`Opportunities.mm`,
  `MapCaches.mm`) and the coalescing flags of `MapList.mm` and `Opportunities.mm`. A list of layouts still leaves out
  an entry it can't read, one of another version included; keep its raw text if the stencils ever write one inside a
  version 1 list. A Debug run of the whole suite beside the Release one, for the Proof (a `debug` mode of
  `spike-test.sh`, proposed by h12b).
- **From H12's first half (h12a; `h12a-report.md`, sections 7 and 8).** Keychain on the main thread outside Settings'
  open: the accounts file's first read in a session adopts saved credentials with 17 to 19 attribute queries
  (`Integrations.mm` `load()`: adopt on a queue, or read it at the plugin's start); the spot feeds ask of ClubsOTA's and
  HRDLog.net's accounts at most every 2 s (`Services/Spots.mm` `spotfeeds::config()`: a snapshot of their own); the
  actions (Save, Test Sign-In, Remove, a certificate chosen) as before, and two of them, with the snapshot's queue, can
  ask at once, where Apple's "Working with concurrency" says to serialize (one queue for all, with G17 at h12b). Secrets
  read only to learn they are saved: the TQSL passphrases (the snapshot, and Profiles after a certificate is chosen): an
  attributes-only passphrase query would do (R13's rule). Behaviour at the edges: a server account saved with no key
  shows "Saved (type to replace)" (attributes can't tell an empty secret); an account the file lists whose credential
  was deleted elsewhere opens its card, which leaves when the statuses come (base opened Add Account); search names
  the local logbooks once Database has been shown in the session. Main-thread file reads remain when a page is first
  made (LoTW users, IOTA, POTA parks, profiles, the local database). The window's least width (for J, the owner's). The
  tests' interface in the product (`forgetForTests:`, `openForTests:`, `madePagesForTests`,
  `ADIFLINT_TEST_KEYCHAIN_REFUSES`), as h11b's search methods: the Review. Map Detail's Check Size held 150 s once in
  four whole runs (its first job never finished, the button left disabled; the tile covering is quick, so somewhere in
  the fetch): not Settings', cause not found; the probe now samples the process when it holds.
- **From H11's second half (h11b; `h11b-report.md`, section 7).** The editor's options (`autoValidate`, `checkAdx`,
  `checkLogOnOpen`, `recordPanel`, `adifVersion`) keep the menu and Settings → Editor in step through direct calls
  (`refreshSettingsOptions`, `recordPanelChanged`, `adifVersionChosen`), not the notification: move them onto it, each
  call's order with it. Search leaves out text that is a state rather than a label (a heading's summary pill but Map
  Display's, a field's typed value, a status line, an account's saved username). The search's sameness in six
  languages is a proof, not a suite check (the suite checks English: every entry found by its title, placeholder and
  keywords). The harness reaches search through two runtime methods on the Settings window, a test interface in the
  product, as before. For H12: Database's search table opens the local database to list its logbooks; with lazy pages
  it should name them only when the database is open.
- **From H11's census (h11a; `h11a-report.md`, sections 1.3 and 11).** For the owner: `mapSpotterStyle`'s default
  is worked out by the Map at each draw and by Map Display's page once, when it is made, so after Reset the two
  disagree; `layoutPreset` (read until the console's arrangement is first kept, written by nothing) is clamped to two
  ranges by its two readers. `dbPath` is read but nothing in Settings sets it (only an ini edited by hand chooses the
  database's file). `firstRunDone` is written and never read. For h11b: `workflowKeys()` and the Reset and Clear
  lists, from the declarations' flags (done, h11b). For the documentation pass: 163 declarations share their group's `///`
  comment, which Quick Help shows on the group's first row only.
- **From H10's census (after the spike; `h10-report.md`, section 9).** The row menu's actions take `activeColumn`, an
  index a column rebuild keeps (the active cell is drawn, so it isn't hidden; keep it by field). Uploads marks Y on a
  record found by key whose other fields changed while it was sent (M would be truer: compare with `sentFrom`). Sync
  marks the first of two records with the same `qsoKey`. Sync's "not found" line isn't announced to VoiceOver (the
  engine has no window). The Record Panel's refusal is a beep (it has no status line). Bulk Edit's and Remove
  Duplicates' previews are cleared by the shell's follow pass 0.65 s after any check, a preview made again by a refusal
  too. Opening a file while a class 2 list shows refuses its Apply (the conservative count). The harness's Scintilla
  sends no `SCN_MODIFIED` for the plugin's own writes, and its fixture has one document (two logs in two views not
  modelled).
- **From the exit (the trail's `review/exit-checks.txt`).** The globe's turn pictures size their pieces to the
  machine's speed, so a slow one makes them in many more slices (Debug: 6,660 and more where Release takes 43): time
  them on an Intel Mac. Run alone, the Interactive Map (41 checks, mostly the spot sources' setup), Map Display (1)
  and Offline Mode (3) still need surfaces before them: for the tests' reorganisation.

## Exit

The spike ends when Phase H's "done when" holds (WINDOWING_ARCHITECTURE.md, Plan), J's checklist rows
hold or have a recorded reason, and K's adoptions pass on macOS 11 and later, and the foundation's proof is built:
“Elmer” Operating Aids and an Interactive Map feature, the first features on the new base (the owner's exceptions to the backlog's
pause), each made through the panel or page table and its own view controller, with the places each touched counted
against WINDOWING_ARCHITECTURE.md 10.6 and anything beyond them recorded and paid off; and the review is done, its
comments and documentation pass included (Status, Review). Then Phase I is scheduled
and the paused work resumes, with the tests reorganised by surface and file (the owner's, 2026-11-28; Follow-ups). The spike's work is then committed and pushed to GitHub (the owner's, 2026-11-20), with no release: that waits for
the owner's hands-on testing and the work before it.
