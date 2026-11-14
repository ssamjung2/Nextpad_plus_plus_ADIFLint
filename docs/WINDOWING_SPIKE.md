# Windowing spike

A spike out of the planned iterative development: the windowing and UI code is rebuilt on a base that
matches the interface (docs/WINDOWING_ARCHITECTURE.md, section 10) before more features are built on
it. This page tracks it; the architecture document holds the design, the gaps (G…) and the decisions.

## Why, and what it pauses

- **Why.** The 2026-11-13 review found the code's structure no longer follows the interface: one
  concept under several names, windows made seven ways, two card systems, four files holding 44% of
  the plugin, and dependencies running both ways (G25 to G31), with a confirmed layout bug (G18).
  Features built on that base would deepen it.
- **Paused.** SYNC_PLAN.md phase 3's remaining work (uploaders for the other accounts; editing the
  "every N minutes" and "daily at" values) and BACKLOG.md's open items. They resume when the spike
  ends.
- **Started** 2026-11-13.

## Scope and order

Decided 2026-11-13: **G18**, then **Phase H** (structure), then **Phase J** (HIG conformance) and
**Phase K** (native adoption). **Phase I** (reliability and performance) is revisited once the base is
built.

Decisions taken with it (WINDOWING_ARCHITECTURE.md, Decisions to make): 6, 13, 14, 15 and 16 are the
basis of Phase H as written, chosen 2026-11-13. 7 to 12 are to confirm before J and K; 17 goes with I.

## Ground rules

- Each step builds and passes the suite, with no failures beyond the baseline's (below).
- Phase H changes nothing on screen: code moves, names and types only; `host_harness`, `lang_check` and
  `lang_layout` pass unchanged.
- Stored ids, settings keys and command identifiers never change (section 10.1).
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
| H1 | `Foundation/Strings.h` and `UI/Dockable.h` out of `ToolWindow.h` and `Workspace.h`; services stop importing the tool window | G29 | In progress (wave A, agent A1) | |
| H3 | Content out of the shell and the console: the Settings window, section panels, Operating Aids, New QSO's logic, the editor's lint, the Static Map and QSO Details views | G30 | In progress (wave A, agents A1 and A2) | |
| H5 | The four large files split along their section comments: `ADIFLint.mm` (with H3), `SettingsPanel.mm`, `Map.mm`, `LogTools.mm` | G31 | In progress (wave A, agents A2 to A5) | |
| H2 | One panel table; dock items, maps, least sizes, calls and section panels derived from it | G1 | Planned (wave B) | |
| H4 | The UI kit: one wrapping row, one card family and drag-to-reorder, control factories, `ui::observe`, `ui::every`, `ui::popover`, `ui::sheet` | G27, G28 | Planned (wave B) | |
| H6 | The vocabulary of section 10.1 | G25 | Planned (wave C) | |
| H7 | The folders of section 10.4, imports naming them, the layer check | G29 | Planned (wave C) | |
| H8 | Content as view controllers in one window host and the console frame | G2, G19, G26 | Planned (wave D) | |
| J | HIG conformance | G7 to G12, G24 | After H | |
| K | Native adoption | G9 | After J | |
| I | Reliability and performance | G3 to G6, G13 to G17, G19 to G23 | After the base | |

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

## Exit

The spike ends when Phase H's "done when" holds (WINDOWING_ARCHITECTURE.md, Plan), J's checklist rows
hold or have a recorded reason, and K's adoptions pass on macOS 11 and later. Then Phase I is scheduled
and the paused work resumes.
