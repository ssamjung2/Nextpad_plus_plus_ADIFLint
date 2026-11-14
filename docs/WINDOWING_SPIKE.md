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

The working tree as of 2026-11-13, before any spike change: (to be filled when the baseline run ends).

## Status

| Step | What | Gaps | Status | Evidence |
|---|---|---|---|---|
| G18 | Docking leaves no constraints on a panel's view | G18 | In progress | |
| Prep | One source per line in CMake; `src/plugin` on the plugin's include path; `lang_check` reads subfolders | — | Done 2026-11-13 | |
| H1 | `Foundation/Strings.h` and `UI/Dockable.h` out of `ToolWindow.h` and `Workspace.h`; services stop importing the tool window | G29 | Planned (wave A) | |
| H3 | Content out of the shell and the console: the Settings window, section panels, Operating Aids, New QSO's logic, the editor's lint, the Static Map and QSO Details views | G30 | Planned (wave A) | |
| H5 | The four large files split along their section comments: `ADIFLint.mm` (with H3), `SettingsPanel.mm`, `Map.mm`, `LogTools.mm` | G31 | Planned (wave A) | |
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

## Exit

The spike ends when Phase H's "done when" holds (WINDOWING_ARCHITECTURE.md, Plan), J's checklist rows
hold or have a recorded reason, and K's adoptions pass on macOS 11 and later. Then Phase I is scheduled
and the paused work resumes.
