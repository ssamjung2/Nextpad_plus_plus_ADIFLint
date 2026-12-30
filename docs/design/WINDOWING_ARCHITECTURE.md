# Windowing and UI Architecture

Status: **accepted direction** (2026-10-31). Phases A to G are built (2026-10-31 to 2026-11-01, see
Progress). Decisions 1 to 5 are made, and 6 to 12 (2026-11-18); 13 to 17 are proposals, 13 to 16 the basis
of Phase H (see Decisions to make). Re-checked on
2026-11-13 against the code, Apple's Human Interface Guidelines and AppKit's documentation: the
principles' statuses, "Where we are", the surfaces' count, the gaps and their line references are as found
that day, with later notes. New in that revision: principles 9 and 10, section 10 (the interface in code), gaps
G18 to G31, and phases H to K, which replace the H to J proposed on 2026-11-09 (see Plan). A spike built G18,
then H, J and K, and two features on the new base (2026-11-13 to 2026-12-15), then reviewed the work (to
2026-12-19); it is tracked in [WINDOWING_SPIKE.md](WINDOWING_SPIKE.md). Section 10 says what the code is at the
end of that review (checked 2026-12-19). Left for after the spike: Phase I, decision 17, J8 and K6
(WINDOWING_SPIKE.md, Status).

## Purpose

ADIF Lint is a set of purpose-built panels (QSO, Log Table, Interactive Map, Spots,
Static Map, QSO Details, “Elmer” Operating Aids, Clocks, Sync Activity and more to come) that people arrange
to suit how they operate. Views and layouts should be nothing more than **which panels
show, where, and how they are set up**.

This document defines one model for that: the kinds of surface, a panel registry, a saved
arrangement, commands whose state every control reads from one place, views and profiles over
arrangements, and theming that every panel gets from its host. It also defines how the model is laid
out in code (section 10), so that someone who knows the interface can find, read and change the code
that makes it: each kind of surface is one type, made one way, kept in one place, under the name the
interface gives it. The consistency comes from types, names, homes and checks, not from commentary. It
ends with a phased plan that keeps the plugin working at each step.

## Principles

Each is drawn from Apple's Human Interface Guidelines (HIG) and AppKit documentation, or from the
multi-panel frameworks that solved the same problem (VS Code, JetBrains IDEs, Qt, Eclipse). Sources
are listed at the end (read 2026-10-31, 2026-11-09 and 2026-11-13). Each principle ends with its
status on 2026-11-13: **holds**, **partly** or **not yet**.

1. **Every panel has a stable id.** VS Code views, Qt dock widgets (`objectName`) and JetBrains tool
   windows are all addressed by id; layouts and commands refer to the id, never to a window object.
   *Partly.* The id is a string in `adif_layout.h`, but the same panel is also an `ADIFDockItem`
   value, a `Spec`, a `callsFor` entry, a least size and, for two panels, a `gSectionPanels` entry:
   seven places (G1). Since H6c (2026-11-23) the `ADIFDockItem` value is gone: one id names the panel in the
   console, the panel table, the window host and the harness. A new panel took six places then, and five since
   2026-12-17, when its Visible Panels group and its window's least size joined its entry (10.6).
2. **The arrangement is data.** Which panels show, where, at what size, is one serializable,
   versioned value (Qt's `saveState(version)`; JetBrains "Save Current Layout as New"; Eclipse
   perspectives). Presets are stored arrangements. *Holds for the console.*
   `adif::layout::Arrangement` is versioned (`kVersion` = 1) and round-trips in `testLayouts`. Its
   `windows` half (panels shown in windows of their own) is modelled and tested but not yet filled by
   the plugin: the stencils' step. Where the panels' own windows were left is in its `frames` (S1, 2026-12-13). Presets are compiled tables with positional references (G13,
   G14).
3. **Showing and hiding are commands.** A command has one implementation; menus, toolbar buttons,
   shortcuts and frame headers all invoke it (VS Code "View: Toggle …"; Qt `toggleViewAction()`).
   *Holds for panels.* `panels::toggle` and `setShown` drive the Panels menu, the console's toolbar (since K1), the Map's More menu (its Panels
   submenu, since K2) and the frame headers. Some modules keep their own show and close calls (G1).
4. **Controls reflect state; they don't hold it.** AppKit validates menu and toolbar items against
   their target (`validateMenuItem:`, `NSUserInterfaceValidations`, `NSToolbarItem validate`); VS Code
   binds UI to context keys. A button never decides what is open. *Partly.* Panel menus set their
   titles in `menuNeedsUpdate:` (seven delegates), and one class implements `validateMenuItem:`
   (G11). Since J4a (2026-12-02) the plugin's own menus are enabled by `validateMenuItem:` on their targets (the
   Panels menu, Layout Options, the frames' menus; the Map's commands since J7).
5. **Every control can be reached from a menu, not only from a toolbar button.** HIG Toolbars: it
   "doesn't make sense to provide a toolbar item for every menu item". The requirement is that
   keyboard and VoiceOver users reach every action: each panel is in the Panels menu, and each frame's
   ⋯ menu holds its actions. Each show/hide title reflects the state (HIG The menu bar: "Ensure that
   each show/hide item title reflects the current state of the corresponding view"): **Show Log
   Table** / **Hide Log Table**. Since J7 (2026-12-13) every toolbar item and More action of the Map's is a command in
   the menu bar too (G24).
6. **Hidden panes are easy to bring back.** "Provide multiple ways to reveal hidden panes" (HIG Split
   views): a toolbar button, the Panels menu and Focus Map. Sidebars: "Avoid hiding the sidebar by
   default to ensure that it remains discoverable" (HIG Sidebars). *Holds.*
7. **Use the right kind of surface.** A panel is for supplementary controls: "Prefer simple
   adjustment controls in a panel", and "Consider using a panel to present inspector functionality"
   (HIG Panels). An auxiliary window "presents a specific task or area in an app" (HIG Windows).
   *Partly.* The typing-heavy panels are normal windows (QSO, Log Table, Spots), but 23
   tool windows are floating panels, most of them tables or forms (G6), and the Record panel, Enrich
   and QSO Fields are floating panels made outside the panel classes (G26). Since J6 (2026-12-09) every task
   window is a normal window from the window host, Enrich and QSO Fields among them; the Record panel, an
   inspector, is still a floating panel, made by the window host since 2026-12-17 (`HostKind::FloatingPanel`; G26).
8. **Theme once, at the host.** Appearance, Night Mode, contrast and the style colours come from
   shared definitions applied by whatever hosts a panel, not by each panel's own code. *Partly.*
   Every ADIF Lint window and popover is hosted: `theme::host` and `theme::hostPopover`
   (`Theme.mm:68-70`) are the only callers of `ADIFNightTrack`, and a dockable window is hosted when
   it shows. Nextpad++'s own windows are tinted by a sweep (section 6). `theme::host` is still called
   directly in six files (11 calls), 24 numeric font sizes (two below Apple's 10-point minimum) and 15
   hard-coded colours bypass the tokens, and the Map's Night palette is a mechanism of its own (G5,
   G8). Since then a window is hosted as its window host shows it (`ADIF_WINDOW_HOST`, which replaced the dock
   macro), the Map's Night is a filter on the GPU (h8m2e, 2026-12-02), and every text size outside the Map is a
   text style's token (J5, 2026-12-05).
9. **The code is shaped like the interface.** Each kind of surface (section 1) is one type in code,
   made one way, in one place, under the name the interface uses; where a stored id differs, one table
   maps it. AppKit draws the same lines: a view controller owns a view and its subviews, and a window
   takes one as its `contentViewController` (macOS 10.10, verified 2026-11-13); VS Code declares each
   view once, by id. *Not yet.* "Panel" names an `NSPanel` subclass, five controller objects, a view
   and a menu delegate; windows are made seven ways; three classes wrap a row of controls; two card
   systems each have their own drag-to-reorder (G25 to G28). Since Phase H each kind of surface is
   made one way (10.2), under the names of 10.1, which `layer_check` keeps (10.7).
10. **Dependencies point one way.** The core knows nothing of AppKit; services know nothing of
    windows; the UI kit knows nothing of panels; hosts know nothing of what they host; panels know
    nothing of each other. Each layer imports only the layers below it (section 10.3). *Partly.* The
    core holds. Nine service modules import the tool window's header for two string converters; the
    console's file holds two panels' views; the Sync Activity file is also the capture engine; the
    plugin's entry file holds the Settings window, two section panels and the Operating Aids page (G29
    to G31). Holds since 2026-11-18: `tools/layer_exceptions.txt` lists no exception (10.3).

## Where we are (verified 2026-11-13)

This is the record of 2026-11-13: its file names and line references are that day's, most since renamed or
retired (section 10 and `tools/check_layers.py`'s retired names say what replaced each). Pieces of this model
existed, but each grew separately:

| Concern | Today | Problem |
|---|---|---|
| Panel identity | 12 operating panels. One panel is named in seven places: its id in `adif_layout.h` and `knownPanels()`; an `ADIFDockItem` value (`Workspace.h:16`) with `panelOf`/`itemOf` (`Workspace.mm:35-57`); a least size (`itemMinimum`, `Workspace.mm:113`); a `Spec` in `panels::all()` and an entry in `callsFor()` (`Panels.mm:39-105`); `gSectionPanels` for Spot Configuration and Your Station (`ADIFLint.mm:3623`); and toolbar identifiers | Seven lists to keep in step; nothing checks that they agree (G1) |
| Hosting | `ADIF_DOCKABLE_WINDOW` (in `ADIFDockPanel`, `ADIFDockWindow`, `ADIFMapWindow`) overrides eleven `NSWindow` methods. Docked, the window's content view moves into a frame and an empty view takes its place (`dock:`, `Workspace.mm:1485`); the console keeps unretained pointers to the windows (`Workspace.mm:1501`) | The window answers AppKit's questions with the console's answers (G2); every dock leaves two size constraints on the content (G18); a window freed while docked would leave a dangling pointer (G19) |
| Layout | 13 presets: nine legacy and four operating-style layouts, as C++ tables (`adif_layout.cpp`); arrangement JSON, version 1; split shares; frames fitted to their least sizes on each rebuild (`fitFrames`), the frame scrolling when the window can't grow | Presets refer to panels by position; an unknown version reads as nothing (G13, G14); no layout change can be undone (G23) |
| Show/hide | Panels menu (`menuNeedsUpdate:`), the Map's panel and pane buttons, the frame's ⋯ menu, header popup and tabs, Focus Map | Several routes; the harness checks only the Panels menu's titles (G16) |
| State sync | 19 `ADIF…Notification` names; `ADIFPanelShownNotification` coalesced onto the main queue (`ToolWindow.mm:106-113`); 64 block observers (ADIFLint.mm 14, SettingsPanel.mm 12, Map.mm 8, LogTools.mm 8, 14 other files 1 to 3 each), 49 of them run on the posting thread (`queue:nil`) and 15 on the main queue; one removal | Safe only while every post is on the main thread, which nothing enforces; observers are added as features arrive (G3, G17) |
| Styles | Map settings (`adif_styles`); Start Logging, Start Activation and Start Contest are profiles (`openProfile`); styles arrange the panels (`styleChosen`, Arrange Panels) | Done (Phase D); the styles removed 2026-12-24 (section 5) |
| Theming | `theme::host` and `hostPopover` for ADIF Lint's windows and popovers; Nextpad++'s windows found by a 1-second sweep and a become-key observer (`Night.mm:69-93`), their own appearance restored after. The tint is a `CIColorMatrix` in each window's `contentFilters`. The Map's own Night palette is a CPU loop over every pixel on each draw (`MapView.mm:1103-1135`). `kADIFMargin` (18 uses) is an alias of `theme::kMargin` (2 uses); `theme::small`, `body` and `digits` are used 100 times | Two Night mechanisms, the Map's the costliest draw in the plugin; some surfaces bypass the tokens (G4, G5, G8) |
| Toolbars | Custom `ADIFFlowView` clusters; no `NSToolbar` (0 uses); the Map's second toolbar builds six clusters; the Settings button sits in the Map's header (`Map.mm:7834`) | HIG: aim for three groups, and no settings buttons in toolbars (G7, G9) |
| Tool windows | 23 `ADIFToolWindow`s (13 in LogTools.mm, each made once and kept). The same class is the Log Table's and Activations & Spots' window and table | A task window and two operating panels share one class (G26); the filter is slow on large logs (G6) |
| Settings | A window made in `ADIFLint.mm` (`settingsWindow()`, line 3553) around `ADIFSettingsPanel`'s view (`SettingsPanel.mm`, 7,299 lines), whose 12 pages are all built at first open and shown one at a time (`selectCategory:`, line 2206) | The window and its content in two files (G30); every page built at once (G20); the page isn't remembered and the title never names it (HIG Settings) |
| Code structure | 55,127 lines in `src/plugin`, one folder of 52 modules. Four files hold 44%: Map.mm 8,828, SettingsPanel.mm 7,299, ADIFLint.mm 4,664, LogTools.mm 3,435 | One concept has several names, types and homes; dependencies run both ways (G25 to G31) |

Surfaces (2026-11-13 count): 12 operating panels, all dockable (`panels::all()`, `ADIFDockItem`),
seven with a Map toolbar button; 23 tool windows; the Interactive Map; Settings (a window with 12
pages); the Record panel, Enrich and QSO Fields (floating panels made directly); the upload, import
and export windows; 9 `NSPopover` allocations (8 in Map.mm), 7 `beginSheet` calls and alerts.

## The model

### 1. Kinds of surface

Every surface is one of these kinds, each with its own rules and its own type in code (section 10.2):

| Kind | What it is | Hosts | Examples |
|---|---|---|---|
| **Operating panel** | Something you keep open while operating | A console frame, or its own window | The 11 in the registry: QSO, Log Table, Interactive Map, Spots, Static Map, QSO Details, “Elmer” Operating Aids, Clocks, Sync Activity, Spot Configuration, Your Station (Map Appearance, the twelfth, is Settings' Map Display page since 2026-11-19: decision 8) |
| **Pane** | A part of one panel that can be hidden | Inside its panel (sidebar, inspector, list) | The Map's sidebar, list and selected panel |
| **Inspector** | Details or settings of the thing in view | A pane of its panel, or an operating panel of its own | The Record panel (the record at the editor's caret), a floating panel today. Map Appearance was an operating panel until 2026-11-19 (Settings' Map Display page now, decision 8); no pane is an inspector yet |
| **Task window** | Does one job, then closes (HIG: an auxiliary window "presents a specific task") | Its own window | Bulk Edit, Sort and Organize, Remove Duplicates, Enrich, imports, exports and uploads |
| **Settings page** | Preferences that persist across the app | The Settings window; two can also be operating panels | The eleven in the page table: Station & Profiles, Editor, Linting, Accounts, Spot Sources, Applications, Sync, Reference Data, Database, Map Display, General (a section of Station & Profiles is also Your Station, and Spot Sources' Spots section Spot Configuration) |
| **Card** | A group of related settings or facts, with a header that discloses it | A page or a panel | Settings' cards; the Map's sidebar and selected-panel sections |
| **Transient** | Quick choices next to a control | Popover or menu | Info, Watch List, Save View |
| **Alert / sheet** | Needs an answer | Modal, attached to its window | About, confirmations, Add Account |

Rules that follow (HIG):

- Typing-heavy panels (QSO, Log Table) are operating panels in a frame or a normal window, not
  floating `NSPanel`s that hide when the app is inactive. **The QSO panel is a normal window**
  (decided 2026-10-31).
- Panels to look at (the Static Map, QSO Details, “Elmer” Operating Aids) are `NSPanel`s that become the key
  window only when needed: a click in one leaves the keyboard where it was (HIG Windows; J4b, 2026-12-02).
  Clocks, wanted in sight while another application is in front, is a normal window (D14, J4b).
- Settings that apply app-wide belong in Settings; settings of what is in view belong in an
  inspector; a quick one-off choice belongs in a popover.
- Task windows are never in the console and never part of a layout.
- Each kind has one type in code, made one way (section 10).

### 2. Panel registry

Today's `Spec` (`Windowing/Panels.h`; the table itself is the shell's, `PanelTable.mm`) holds each panel's `id`,
`title`, `symbol`, `tip`, its `group` in Layout Options' Visible Panels, `toolbar` (a button in the
Operating view's toolbar and an item in the Map's More ▸ Panels), its least sizes in a frame (`least`, and the Map's
`leastWithList`) and in its own window (`windowLeast`), its module's calls (`shown`, `open`, `close`), the
Settings `section` it is (for the two section panels), the page of its `settings`, `ownTitle` and its own
`commands` for the menus. It has no kind or content factory: each module's `open` makes its window
(`windowing::makeHost`, which takes the kind) and hosts its content (`windowing::hostContent`).

The target (Phase H) is one table describing every operating panel and pane:

```text
PanelSpec (target)
  id            "newqso", "logtable", "map", "spots", "contactmap", "qsodetails",
                "aids", "spotsources", "station", "clocks", "activity"; panes "map.sidebar"…
                ("mapstyle", Map Appearance's until decision 8: reserved, never used again)
  kind          operating panel | pane
  title         "QSO"                (translated; menu titles "Show QSO" / "Hide QSO")
  symbol        "square.and.pencil"  (toolbar and menu image)
  tip, toolbar  its toolbar buttons' tooltip and whether the console's toolbar shows it (and the Map's More, its Panels submenu,
                since K2)
  settings      the Settings page for its own settings (a page key), for its frames' "{panel} Settings…" (J4a)
  ownTitle      its module titles its window (the Map's: "Interactive Map", the log its subtitle; in a frame
                "Interactive Map — {log}", since K2); else its panel host
                does, from title, in the language chosen and again on each change (J4b)
  size          least and ideal, for frames and windows
  make          creates its content: an NSViewController, independent of where it is shown (not built:
                each module's open makes its content)
  calls         shown, open and close (its module's)
  shortcut      optional
```

The content is a view controller that never knows its host. A **host** puts it in a window, a console
frame or (for panes) a slot of its panel, and applies the theme. `ADIF_DOCKABLE_WINDOW` (retired) became
the window host and its panel host (`Windowing/WindowHost`, `Windowing/PanelHost`) and the console frame
(`Windowing/ConsoleFrame`); the Map's sidebar, list and selected panel are panes (`Panels/Map/MapPanes.mm`)
with the same commands. Ids are stored in layouts and never renamed; titles and code names
follow the interface (section 10.1).

Adding a panel is not yet one entry: on 2026-11-13 it touched each list in G1; since Phase H it takes five
places, the table entry among them (10.6). Moving content (a card of the Map's into an inspector, say) still
means giving it its own entry and controller; its callers don't change.

### 3. Arrangement

One versioned value describes what shows where:

```text
Arrangement (version 1)
  console     a split tree: rows and columns with shares; each leaf a stack: one or more panel
              ids shown as tabs, and which is in front
  windows     panels shown in their own windows, with their frames (modelled; not yet used)
  frames      where each panel's own window was left, whether it shows there now or not
  panes       each panel's panes shown or hidden (the Map's sidebar, list, selected panel)
  closed      where each panel closed from the console was, to reopen it there
```

- **`frames` beside `windows`** (S1, 2026-12-13): `windows` says a panel *shows* in a window of its own. Earlier builds of
  version 1 read it so: given the frames there, they take the panels out of the console and stop keeping a dragged
  divider. They ignore `frames`, and drop it only when they write a layout themselves.
- **Stacks (tabs)**: a frame can hold several panels as tabs: New QSO with Clocks,
  say. A panel moves between stacks by dragging its tab (or its frame header). A stack of one shows no
  tab bar.
- It lives in the core (`src/core/adif_layout`) as plain data with parse, write, validate and
  migrate, so it is unit-tested without AppKit, like `adif_aids`.
- The plugin restores it itself, from one setting. `NSWindowRestoration` may not suit a plugin the
  host loads after launch, and frame autosaves write into the host's own defaults (the researcher's
  inference, to test in Nextpad++). Only the console's own window has an autosave name, which keeps the screen it was
  on: it fills that screen's visible part each time it opens (`fillScreen`; decided 2026-12-20, after a hand trial
  found it reopening short of the screen). Every other window's frame is in `ADIFLint.ini` (S1). Like Qt's `restoreState`, a version it doesn't know restores
  nothing and the defaults show instead.
- **Presets are named arrangements**: 17 built-in layouts (nine legacy, four once the styles', four offered) are C++
  tables in `adif_layout.cpp`, shaped as data (serializable and tested). Four are offered (`offered()`: Map Focus, Log
  Focus, Spots Focus, All-in-One, each named for the panel with the most room, New QSO alone in the right-hand third at
  its full height in each), and `activation` is the Activation view's; the rest are read, so that a console left in one
  opens in its `successor()`, the offered one with the nearest panels. People can **Save Layout
  As…**, update and delete their own, and **Restore Default Layout** for a built-in one (JetBrains
  Window | Layouts; Eclipse's reset perspective); the current one is ticked. Still open: the legacy
  presets name panels by position (`P(0)`…`P(4)` with an `items` array), so reordering can break one
  silently (G14).
- Because the arrangement is a value, every change to it can be undone by keeping the value before it
  (G23).
- **Views** (2026-12-20, after the hand trials; `layout::View`): the console's window is ADIF Lint's one window, in one of four
  views chosen at the left of its toolbar or with ⌘1 to ⌘4 while it is in front: **World Map** (the Map alone), **Operating**
  (the arrangement above, chosen and changed), **Logbook** (the Log Table alone) and **Activation** (New QSO, QSO Details, the
  Static Map, the log and the spots). In code they are `View::WorldMap`, `View::Operating`, `View::Logbook` and
  `View::Activation`; their ids (`map`, `console`, `log`, `activation`) name their toolbars and kept frames, and never change.
  Only Operating's is an arrangement you change; the others are fixed (`fixedIn()`): no
  frame is closed, moved or tabbed, a view of one panel has no frame header (`fixWithHeader:`), the panels' own Close buttons are
  hidden (`ADIFPanelHost.closable`), and what would change Operating's is dimmed. `ADIFConsole` keeps the Operating view's
  `_layout` whichever view shows, so panes and the panels' own windows' places are one set for all, and Activation's dividers
  are kept with the adjusted layouts, by its id.
  - Going to a view adopts its panels, from windows of their own too, and puts the others away (`arrangeFrom:`). A panel put
    away isn't one you closed (`putAway`): a half-typed QSO is still there on the way back, the keyboard in the same field
    (`keepResponder`, `askAgain`). A panel a fixed view doesn't hold opens in its own window.
  - The window's title names the view and the log ("World Map — field.adi") for the Window menu and VoiceOver; the title bar shows
    the switcher in its place.
- Migration read the earlier settings (`layoutPreset`, the `adif.layout2`/`adif.layout3` split sizes,
  `mapSidebar`/`mapList`/`mapSelected`) into the first arrangement, once.

### 4. Commands and state

A **panel controller** is the one source of truth:

```text
show(id)  hide(id)  toggle(id)  focus(id)
apply(arrangement)  current() → arrangement
saveLayout(name)  layouts()  applyLayout(name)  undo()
→ posts one notification, "arrangement changed", with what changed
```

Every control is bound to it, not to the panels:
- **Menu** (Plugins → ADIF Lint): a **Panels** submenu with **Show/Hide <Panel>** for each, and
  **Layout Options** (`Windowing/Console.mm`): the Standard Layouts (`layout::offered()`: Map Focus, Log Focus,
  Spots Focus and All-in-One; a console left in another built-in one opens in its `layout::successor`) and yours, a
  tick on the current one, Save Layout As…, Delete Saved Layout…, Visible Panels, Restore Default Layout, Reset
  Panel Sizes and Reset Tool Windows. Titles and ticks are set in `menuNeedsUpdate:` when a menu opens; each item
  is enabled by `validateMenuItem:` on its target (J4a; 10.5). Nextpad++ owns the app's View, Window and Edit
  menus; the plugin's menu is where its commands live.
- **Map toolbar** (K2, 2026-12-10, `Panels/Map/MapToolbar.mm`): its panel buttons went to the console's toolbar
  (D7); More's Panels submenu (`panels::menu`) calls `toggle(id)` and is titled Show or Hide from the controller
  as it opens.
- **The same in every view** (owner 2026-12-27): each view's toolbar shows its items' names under their symbols, and has Offline and
  Night (`Windowing/OfflineNight`; the World Map's are the Map's own buttons), put once into a Logbook arrangement kept from before
  (`tableToolbarAdded`). A panel's button gives a panel the view has no place for a frame there (`console::add`), not a window of its
  own; a press is a drag only once the pointer has left the button.
- **The view switcher** (2026-12-20, `Windowing/ViewSwitcher`): first in each view's toolbar, an item of its own in each, every
  one following `ADIFViewChangedNotification`. The same four are commands, first in the plugin's menu (Views;
  `ADIFLint.mm`), which the console ticks and gives ⌘1 to ⌘4 only while its window is in front (`setViewItems`): Nextpad++ has
  those keys for its tabs, and the window takes them itself (`keyEquivalent:`). A command that opened a panel's window opens the
  view that has the panel: Map & Explorer... and On the Air Map... World Map, Log Table... Logbook, Spots & Hunting... Operating in
  Spots Focus.
- **Operating view's toolbar** (K1, 2026-12-01, `Windowing/ConsoleToolbar`; the Operating view's since the views): its layout menu is
  Layout Options' own menu, named for the layout in force; its panel buttons, at its trailing edge since 2026-12-24, call
  `toggle(id)` and are lit from the controller on its notification and as the toolbar validates, keeping no state of their own.
  Placing a panel (bv-18d, 2026-12-26): a press on a panel button (the Operating and Activation views') goes first to
  `ADIFConsoleWindow`'s `sendEvent:`, which tracks it: released on the button, it does the button's click itself
  (`press:`, 2026-12-27: given back to AppKit after its release, a real press was tracked but its action never sent, as the owner's
  log showed; the harness's own events don't fail so); carried off the button, the toolbar's `dragPanel:` starts a drag of `org.nextpad.adiflint.panel` (`ADIFPanelPasteboardType`), which a
  frame takes onto the zones of a frame's own drag (an edge beside it, `onSplitBeside`; the header or middle a tab, `onAddTab`).
  AppKit draws a toolbar item group as a segmented control in the toolbar's own views, so `panelAt:` finds the button by the
  group's segments. Right-click: Show or Hide and Place ▸ (`console::placeMenu`), which the Panels menu also has for each panel;
  outside an arranging view it is one dimmed line. Not while Customize Toolbar runs, nor with Command, Option or Shift held.
- **Activation view's toolbar** (bv-13, 2026-12-24, the same file), the activator's: the mode (`activation.toolbar.mode`,
  CW, Phone, Data, and bv-15's All: the hunt's every mode, `hunt::setModeGroup(-1)`, New QSO's mode left), Spot Myself
  (`activation.toolbar.spotmyself`; while a contest runs New QSO asks on the clicked window, `ui::ask`), Park-to-Park (`activation.toolbar.p2p`, bv-14: the hunt's
  tick, `Services/Hunt`, available while an activation runs), Offline and Night (`activation.toolbar.switches`, the
  settings' own switches) and its own panel buttons (an `NSToolbarItem` belongs to one toolbar: a group for each,
  `_panelButtons` by toolbar). The console names no panel, so the shell gives it New QSO's calls
  (`console::setActivationCalls`: `newqso::setModeGroup`, `canSetMode`, `spotMyself`, `spotMyselfBlocked`). Its frames
  are changed as the Operating view's are and kept by its id in `consoleLayoutsAdjusted` (`layout::asChanged`);
  Restore Default Layout gives its five back (`restoreActivation`). While a contest runs (bv-15) both views' toolbars
  have `console.toolbar.contest`, an `NSMenuToolbarItem` before the flexible space: End Contest (`runningcontest::end`)
  and Contest… (`adifhost::openContest`), put in and taken out as the contest settings change. The Map keeps a
  set-up for the World Map view and one for the Operating view (`Panels/Map/Setups.mm`), following
  `ADIFViewChangedNotification`; in its own window (`console::apart`) it keeps the one in force.
- **The one window**: Layout Options and each frame's ⋯ menu, header popup, tabs and drags call the
  controller.
- **Frames** (J4a, 2026-12-02): a frame is an accessibility group named by its panel in front. Its header's
  actions are one builder's (`ADIFConsoleFrame addActionsTo:`), shown by ⋯ (`frame.actions`, filled as it opens)
  and by the header's context menu (`actionsMenu`, made afresh: the header's `menuForEvent:` and VoiceOver's Show
  Menu on the frame); the console's window brings a right-click or Control-click anywhere on a header there
  (`ADIFConsoleWindow sendEvent:`), as its controls would keep it otherwise. Each header control is hit within
  20 × 20 points (the close button and ⋯ 20-point squares, the menu 20 high), the rule along its foot never hit
  (`ADIFConsoleRule`). After a rebuild that changed what the console shows, `tellLayoutChanged` posts
  `NSAccessibilityLayoutChangedNotification` on the window, once, the frames changed as
  `NSAccessibilityUIElementsKey`. A frame's set-once texts are `retitle`'s (its names, tooltips, tabs), run again
  for every frame on a language change (`retitleMenu`); its title is its window's, which `console::retitle` follows.
- **The status bar's sections** (bv-16, 2026-12-26): a panel built on `ADIFToolPane` gives a summary
  (`setSummary:full:severity:`, a short line and its whole sentence). In its own window the pane's status line shows it
  while nothing else is said (`setStatus:`'s result first); adopted by the console, its panel host sets
  `summaryElsewhere` (`movedToConsole`, `movedToWindow`) and passes each change on (`onSummaryChanged` to
  `console::setSection(panel, brief, full, severity)`). The console shows a section for each frame's panel in front
  that has one (`console.status.<panel>`, between the status text and the clock), its full text as the tooltip and, on
  a click, in a transient popover; the status line collapses while it has nothing to say. The pane's Filters button
  (`pane.filters`), its ⓘ (`pane.help`, `ADIFInfoButton`) and Show or Hide Buttons (`pane.buttons`, the rows' and
  headings' menus and the frame's ⋯ through the panel table's `commands`) are `ADIFToolPane`'s, each panel keeping
  its own choice (`spotsFiltersHidden`, `spotsButtonsHidden`, `tableButtonsHidden`, `activityButtonsHidden`).
- **A panel sized by its content** (bv-17, 2026-12-26): `ADIFPanelHost growContentBy:` makes a panel's content taller
  or shorter wherever it is. In the console it calls `console::growFrame(panel, by)`: the nearest stack of frames
  holding the panel's frame (a side-by-side split is passed through) moves its dividers. Growing takes the room from the
  frames under it, then those above, nearest first, each kept at its least size; shrinking gives it to the one under it.
  The new sizes are kept as the node's shares, as a dragged divider's are (`keepShares:`, which the divider's drag
  calls too). In the panel's own window the window's bottom edge moves, the top kept. The Static Map's Size uses it.
- **Shortcuts**: assigned to the commands in Settings' Keyboard Shortcuts, kept as
  `shortcut.<command>` and applied at every start (`Services/Shortcuts.mm`).

One flow, in one direction: a command changes the controller's state; the controller tells the hosts
and posts its notification; controls redraw from the state. No control reads another control, so none
can go stale.

### 5. What you are doing: the activities

The operating styles (Social, Chasing, Contest, Portable) are gone (bv-13, 2026-12-24, the owner's design
`hunt1/sheet.html`). Nothing is chosen: “Elmer” Operating Aids follow what is going on (`aidspanel::aidsActivity`,
`Panels/Qso/Aids.mm`):

- **Activating** while an activation runs (`station::activation`) or a contest (`runningcontest`); a contest's
  help is Activating's then (`aids::activityBit`: `kContest` in place of `kActivation`).
- **Hunting** while New QSO's call came from the hunt: a spot used (`gNewQso.spotCall`) or a station the Map has
  spotted (`opportunities::spotInfoFor`).
- **Everyday** otherwise.

Each activity keeps the aids' choices under the stored key its style had (`aids::activityKey`: Social, Chasing,
Portable; Contest's go unread), and the scripts' stored ids stay (`social`, `chasing`, `portable`, `contest`), a
user's script for Contest alone reading as Activating. The Map's set-ups (`Panels/Map/Setups.mm`) keep the keys a
workflow or a set-up keeps (`settings::setupKeys`); `mapOperatingStyle` and `mapSetupStyle` are retired, kept in the
file and unread. Portable's lighter network is Slow Network Connection's or Offline Mode's. The Activation view's
toolbar is the activator's (section 4).

- **A change of view or layout never sets up the Map**; the Map's set-up is the view's (decided 2026-12-20,
  after two hand trials, for the styles: they arranged the console's panels from 2026-11-01, with a setting, Arrange
  Panels, to turn it off, and a click on a style could close the Map or change its whole window).
- An arrangement kept with a style's Save became one of your layouts, once: "Social (yours)" (`takeStyleLayouts`,
  `Windowing/Console.mm`; `consoleStyleLayoutsMoved`). `consoleStyleLayout<Style>` and `stylesArrangePanels` stay
  in the settings as they were, and no other code reads them.
- **Start Logging**, **Start Activation** and **Start Contest** are a profile plus their own set-up
  (an activation's references; the contest's exchange), not code paths of their own.

### 6. Theming

A small set of **tokens**, defined once (`src/plugin/UI/Theme.{h,mm}`), used by every panel:

| Token group | Examples |
|---|---|
| Spacing | margin, gutter between groups, between rows; the console's frame padding |
| Type | HIG's text styles at the sizes the system gives (`preferredFontForTextStyle:`, macOS 11): `largeTitle` 26, `title1` 22, `title2` 17, `title3` 15, `headline` 13 bold, `body` 13, `callout` 12, `small` (Subheadline) 11, `footnote` 10, `caption2` 10 medium, each in its style's weight unless the place asks for the emphasized one; `monospaced(style)`; monospaced digits (the clocks, frequencies) |
| Semantic colours | accent (and each activity's, `activityAccent`), status (`fine`, `warning`, `error`; a finding's by `severity`), `faint` and `fainter`; a reason's symbol and colour (`interestSymbol`, `markColour`); the Static Map's land, your station and the contact; the status displays' colours; one hex helper, `srgb` |
| Surfaces | panel, card, frame header; `separator`; an inset card's fill, edge and band (the edge stronger with Increase Contrast); a lifted card's shadow |
| Accessibility | Reduce Motion, Increase Contrast, Reduce Transparency, read in one place (target; today three files read Reduce Motion and two Increase Contrast, each for themselves: `UI/Cards.mm` and four of the Map's); a state shown by colour has its own symbol too (`ui::stateSymbol`) and says itself in words to VoiceOver (J5) |

- The **appearance** (system light or dark, Increase Contrast, Night Mode's red) is applied by the
  hosts. Two paths today:
  - ADIF Lint's windows and popovers are tinted when hosted: `theme::host` for windows and
    `theme::hostPopover` for popovers; the window host tints its window as it shows (`ADIF_WINDOW_HOST`,
    `Windowing/WindowHost.mm`). A panel's content in a console frame is in the console's window and takes its
    look; its own window, given the content back, takes its own again (`theme::retint`).
  - Nextpad++'s own windows, and anything not hosted, are found by a sweep over `NSApp.windows`
    every second while Night Mode is on, and whenever a window becomes key (`UI/Night.mm`). Each
    keeps its own appearance, restored when Night Mode goes off. Window sheets are hosted before they
    are run, so the sweep leaves them alone; an alert run as a sheet (Edit Scripts' confirmation) is found
    this way and treated as Nextpad++'s (corrected 2026-11-15).
- The tint is a `CIColorMatrix` set as each window's `contentFilters`; since K2b (2026-12-10, the owner's Q9) on
  the views beside the content view in the window's frame view too (the title bar's container, which holds the
  toolbar, and the window's background), found through the content view's `superview`, so a title bar and its
  toolbar are red with the rest (macOS 27.2: the container is there before a toolbar is set and keeps its filter
  when one is). Only the menu bar is left to macOS's Color Filters. Apple: setting
  `layerUsesCoreImageFilters` is needed only for filters set "on the layer directly", and it moves
  rendering of the layer tree into the app's process; `UI/Night.mm` sets it anyway (G5).
- The Map's Night is a filter too, on the GPU (h8m2e, 2026-12-02): its layers by Night are drawn as by day and
  recoloured by one Core Image chain, set as `contentFilters` on the picture's frame and on the views above it
  (`nightFilteredViews`, `Panels/Map/MapPicture.mm`). The CPU loop over every pixel that it replaced is gone (G5).
- The Map's palettes stay in the core (`adif_palette`) and draw from the same semantic colours.
- A token change is one edit; a new panel is themed by being hosted.

### 7. Toolbars and menus (HIG)

- The Map's toolbar keeps to **three groups** (HIG Toolbars: "In general, aim for a maximum of three"),
  since K2 (2026-12-10, `Panels/Map/MapToolbar.mm`): an `NSToolbar` unified with the Map's own window's title bar,
  leading the sidebar's button and the workflows (their names alone, Q10), trailing space weather, the watch list's bell, Find (`NSSearchToolbarItem`), the list's and the selected
  panel's buttons and More (Save View, Copy Map, Export PNG, Focus Map, Map Display, a Panels submenu, Help). Space
  weather and the bell are the last to go into the overflow (D11); the filter bar is under the toolbar; the log,
  its QSOs and QSL sync are in the status bar (D11); the window's title is "Interactive Map", the log its
  subtitle. The person arranges it (Customize Toolbar…, in its own menu; HIG: "consider letting people
  customize the toolbar"): AppKit keeps the arrangement in the host's defaults ("NSToolbar Configuration
  map.window.toolbar"), not `ADIFLint.ini`, and Map Display's Reset to Defaults puts it back. One item table and one
  arrangement, shown where the Map is (`placeNow()`): the toolbar made once with the Map's own window stays with it, shown or
  not; in the World Map view (2026-12-20) the one window's toolbar is the Map's second (`map.view.toolbar`, given through its host's
  `viewToolbar`), the view switcher first and immovable, then the same items, either following a change in the other; in a
  console frame (no toolbar there) one row at the top of the Map's content holds the same controls in the toolbar's order, with
  Filters (showing or hiding the filter bar under the row, `mapFilterBar`, bv-18; a count while hidden with filters on) and its
  own More (`chevron.down.circle`, beside the frame's ⋯), letting go what the frame can't show; a toolbar without the controls
  holds likenesses meanwhile (a view has one superview). The map's right-click away from a marker (`menuForEvent:`, bv-18) has the
  layers and display, each also in the Interactive Map menu (HIG Context menus).
- The **Logbook's toolbar** is the Log Table's, as the World Map's is the Map's (bv-19, `LogbookToolbar.mm`): through its host's
  `viewToolbar`, `log.view.toolbar` (the view switcher first and immovable, then the Log pop-up, Import, Export and Log Tools),
  Icon and Text (the owner's choice for the Logbook, whose items are few), customisable and kept by AppKit in the host's
  defaults; its own window has `log.window.toolbar`, the same items without the switcher, as they come. In a console frame the
  same menus are in the frame's ⋯ menu (`addCommands`). Each menu is filled as it opens. A local logbook opens as a read-only copy
  in `<config>/Local Logbooks` (`localdb::writeCopy`), the shell setting it read-only whenever it is the active document.
- The **Logbook's filter bar** (bv-19, `LogFilterBar.mm`) sits in the search's row: its facts per record come from
  `adif::logfilter::facts` (core, over `mapData` and Check Log's problems), and `RecordsTable`'s row mask (`setAllowedRows:`)
  applies them with the text search, set before `setRows:` on a refresh so the table is made once. Its choices last the session
  (`table.filter`); `tableFiltersHidden` keeps whether it shows. A frame-width observer moves the filters from Program on into
  More Filters… when the row can't hold them on one line (as the Map's bar).
- The **Logbook's panels** (bv-19, `LogbookPanels.mm`) are a column in `ADIFToolPane`'s `sideView`, beside the table's scroll
  view under the search's row, with a drag edge whose width `tableSideWidth` keeps; `tablePanels` lists the panels on. Details
  reuses QSO Details' view (`UI/QsoDetailsView.mm`, `chosenOnly`) and adds All Fields, written through `tableEditField`; the
  Map draws the shown or chosen QSOs over Natural Earth's land; the Summary (`LogbookSummary.mm`: its blocks, arranged by
  `tableSummary`) and Awards (`LogbookAwards.mm`, with the sites' answers from `Services/AwardSites.mm`), both `UI/Blocks` pages, are `adif::logcounts` (core) over the filter
  bar's facts and the table's shown rows. They follow once per turn (`panelsFollow`, coalesced) after a refresh, a filter, the
  search or the selection. The column shows only where the window's toolbar is the Logbook's (the Logbook view, the table's own
  window); the panel buttons are a select-any `NSToolbarItemGroup` (`log.toolbar.panels`), as Operating's. The same pass works
  out the status line's numbers for the whole log (`logNumbers`: entities, states, zones, modes, bands, years, size), once per
  refresh and only where the panels belong, so an edit doesn't count the log again on every keystroke elsewhere.
- The **Logbook's rows' menu** (bv-19, `LogbookRows.mm`) holds the items for managing QSOs; `LogTable.mm` adds the spreadsheet's
  after them. Each takes the rows the menu took as it opened (`tableMenuChosen`) and writes through `tableChange` into the
  records `rowsNow` finds in the log as it is now. A question (Delete…, Renumber Serials…) keeps the table's records as they were
  and finds the rows again when it is answered (`adif::recordsFollowed`), since a refresh may come in between. **Show on World
  Map** is handed to the plugin (`chosenqso::showOnMap`, set in `ADIFLint.mm`): a panel can't call another panel's module, so
  the shell opens the World Map view and calls `map::showLogged` (History, the record chosen as `map::showRecord` chooses it).
- The **Logbook's files** (bv-19, `LogbookFiles.mm`): Import's ADIF or ADX File… and Cabrillo File… don't add QSOs themselves.
  They hand the file to Compare and Merge Logs (`adifhost::openCompareLogs(path)`, `logtools::cmdCompareWith`), which reads ADX
  through `adif::adxToAdi` and Cabrillo through `adif::fromCabrillo`, so one list decides what is new and one Apply writes it.
  Export's ADIF, ADX and KML take the rows shown, with the active log's USERDEF and APP_ fields from its model; KML's places are
  `chosenqso::placeOf`'s, the Static Map's.
- The **Logbook's Enrich, Upload and World Map of These QSOs** (bv-19, `LogbookRows.mm`, `LogbookToolbar.mm`) hand the rows'
  records to the tools that do the work (`adifhost::openEnrichFor`, `openUploadFor`, `showWorldMapOf`, set in `ADIFLint.mm`),
  each keeping them as records and finding them again in the log as it is whenever it looks (`adif::recordsFollowed`: Enrich
  Log's Find Data, an Upload window's list, the Map's refresh), so a write in between neither loses nor shifts them. The Map
  keeps them apart from its saved filters (`MapFilter::onlyGroups`, never stored), shown as a tag; each tool lets them go when
  another log becomes active or it is opened for the whole log.
- **Send Through Pipeline** (bv-19, `LogbookRows.mm`) uses the Sync engine directly (a panel may use a service):
  `syncengine::sendPlan` words the question (the pipeline's steps, then its destinations and their timing, or why it can't take
  QSOs), and `syncengine::sendLogged` runs the steps on copies, then hands them to Capture for the pipeline's log (which leaves
  out a QSO it has), or straight to `written` when that log is the one the table shows. The menu bar's **Chosen QSOs**
  (`logtable::chosenQsosMenuItem`, `org.nextpad.adiflint.menu.logbook`) is the rows' menu made again each time it opens, for the
  table's selection: each menu keeps its own items (`RowItems`), so the two never share state.
- HIG puts the **sidebar** toggle at the leading edge and **inspector** buttons at the trailing edge.
  The toolbar keeps that order (decision 5).
- Panel buttons have menu commands (the Panels menu), and each frame's ⋯ menu holds its actions. The Map's toolbar
  items, More's actions and its keys are commands in the menu bar since J7 (2026-12-13; HIG Toolbars: "Because
  people can customize the toolbar or hide it, it can't be the only place that presents a command"): one table,
  `Panels/Map/MapCommands.mm`, fills the plugin menu's Interactive Map submenu and the Map's part of its frame's ⋯
  menu (the panel table's `commands`), and holds the keys. Show/Hide Toolbar and Customize Toolbar… are there rather
  than in View, which is Nextpad++'s and has neither; they are sent to the window the Map is in, not nil-targeted, since
  the key window may be a document's. Hide Toolbar is the Map's own window's alone: the one window's has the view switcher.
- No switches or checkboxes in a toolbar (HIG Toggles: "Use switches, checkboxes, and radio buttons in
  the window body, not the window frame"). Holds: the Map's toolbar has none.
- `toggleInspector:` needs macOS 14, so the plugin's own commands toggle panes on macOS 11 to 13.
  `NSToolbar` is the console's since K1 (2026-12-01), in two groups (D7), after the view switcher (the last to overflow): the layout
  menu (an `NSMenuToolbarItem` holding Layout Options' own menu) and the panel buttons (an
  `NSToolbarItemGroup`, selectAny, at the trailing edge, the first); not customisable, nothing stored. Two AppKit facts
  found there (macOS 27.2): an `NSMenuToolbarItem` makes its menu its menu form's submenu, which a menu already
  in the menu bar can't be (the item gives a form of its own, `ADIFConsoleLayoutItem`); and
  `NSToolbarItemGroup`'s constructor returns the plain class, so its buttons validate through the target's
  `validateToolbarItem:`. `NSToolbarItemGroup` (class 10.5, `selectionMode` 10.15) fits
  independent toggles, `NSTrackingSeparatorToolbarItem` (11.0) places the sidebar and inspector
  splits, and `visibilityPriority` orders what overflows into the More menu (Native framework
  opportunities).

### 8. Moving content

| Content | Before (2026-10-31) | Now (2026-11-13) | Why |
|---|---|---|---|
| Map → Settings card | A card in the Map's selected panel | The Settings window's pages (Map, Spot Sources, POTA) | App-wide preferences |
| Map → Style Options | A card in the selected panel | Settings' **Map Display** page (decision 8, built 2026-11-19); from 2026-11-01 until then **Map Appearance**, an operating panel, stackable with the Map as a tab | Settings of what's in view |
| Spots → Sources and Filters | Popover from the Map's sidebar | Spot Sources in Settings, also an operating panel (Spot Configuration) | App-wide, and wanted beside the map |
| Your Station | Settings section | Also an operating panel (Your Station) | Wanted while operating |
| Operating Aids | A strip in the QSO panel | An operating panel only | Some want it beside the map |
| Clocks | In the QSO panel | An operating panel | The QSO panel keeps to logging |

Each move is a registry entry and a view controller; the controller doesn't change the hosts' code.
Map Appearance became a panel rather than a Settings page by decision 4; decision 8 (2026-11-18) moved it
into Settings as a page of its own, Map Display (built 2026-11-19), which the Map's Map Display… command opens
(in More, in its own window, and in the menu bar's Interactive Map submenu, since K2 and J7).

### 9. Focus and events

- Opening a panel doesn't take focus from a field being typed in; **Show** brings it into view,
  **focus(id)** moves the keyboard there on request (HIG Focus and selection: "Avoid changing focus
  without people's interaction").
- Return and Escape belong to the frame with the focus (the console's key routing, `ADIFConsole`'s
  `keyEquivalent:`, `Windowing/Console.mm`).
- The controller's notification is coalesced: a style applying many changes posts once.
- A drag that changes the arrangement can be undone (HIG Drag and drop: "Prefer letting people undo a
  drag-and-drop operation"; G23).

### 10. The interface in code

Sections 1 to 9 describe how ADIF Lint looks and behaves. This section describes how the code is laid
out to match it, so the interface's own words lead to the code: someone looking at a panel, a page, a
card or a frame can name the type that makes it, the file it lives in and the one way it is made.

#### 10.1 One vocabulary

A concept has the name the interface gives it, in its type, file, namespace and identifiers. Stored
ids (layout ids, settings keys, the command identifiers shortcuts are kept under, the console's frame
autosave name) never change; the panel table maps each id to its name.

| Interface | In code before H6 (2026-11-13) | Under the rule |
|---|---|---|
| ADIF Lint's window, in its views (World Map, Operating, Logbook, Activation) | `Workspace.{h,mm}`, `workspace::`, `ADIFWorkspace`, `ADIFWorkspaceWindow`; identifiers `loggingLayout.*`; "layout" in comments | `Console.{h,mm}`, `console::`, `ADIFConsole` for the window; identifiers `console.*`; the views `layout::View`. The `console…` settings keys, the views' ids and the `ADIFLoggingLayout` frame name stay |
| Panel | dock item (`ADIFDockItem`, `kDock…`), "item", panel id | Panel and its id; `ADIFDockItem` retired (G1), done 2026-11-23 (H6c) |
| Frame | `ADIFDockFrame`, `ADIFDockHeader`, `ADIFDockBody` | `ADIFConsoleFrame` and its parts |
| QSO | `NewQsoPanel.{h,mm}`, `ADIFNewQsoPanel` (an `NSObject`), `kDockNewQso`; its logic in `ADIFLint.mm` | `Panels/Qso/`: the panel's window and view `ADIFQsoPanel` (`QsoPanel`), New QSO's logic `newqso::` (`NewQso`); id `newqso` stays |
| Static Map | `kDockContactMap`, `ADIFContactMapView` (in `Workspace.mm`), `toggleContactMap` | `Panels/StaticMap/`, `staticmap::`, its view `ADIFStaticMapView`; id `contactmap` stays |
| QSO Details | `kDockQsoInfo`, `ADIFQsoDetailsView` (in `Workspace.mm`) | `Panels/QsoDetails/`, `qsodetails::`, its view `ADIFQsoDetailsView` (`UI/QsoDetailsView.h`, shared with the Logbook's Details) |
| Interactive Map | `Map.{h,mm}`, `worldmap::`, `ADIFMapWindow`; `MapView.{h,mm}`, `mapkit::` | `Panels/Map/`, `map::`; `mapview::` (not the name of Apple's framework) |
| Map layer (the sidebar's) | `MapLayerId` with per-layer arrays; a layer named in 8 files (G34) | `MapLayerSpec`, one entry each in `mapLayers()` (`Panels/Map/MapLayerTable.h`): its row and boxes, their settings and tooltips, its legend row, its hit test and its words for VoiceOver; drawn by the picture layers (`PictureLayerSpec`) whose entries name it (h8m3b, 2026-12-07) |
| Sync Activity | `Monitor.{h,mm}`, `monitor::`, which is also the capture engine | `Panels/SyncActivity/` for the panel; `Services/Capture` for the sockets, file watching and queue |
| Settings' pages (J2a, 2026-11-28) | Station and Profiles (`ADIFProfilesPage`, key `profiles`); Preferences (`ADIFPreferencesPage`, key `application`); Online Accounts | Station & Profiles (`ADIFStationPage`, key `station`); Linting, new (`ADIFLintingPage`, key `linting`); General (`ADIFGeneralPage`, key `general`); Accounts. `ADIFProfilesPage` and `ADIFPreferencesPage` retired; the old keys aliases in the page table (`settingspage::aliases`) |
| Settings' pages (J2b, 2026-11-29) | QSO Data (`ADIFQsoDataPage`, key `data`), POTA (`ADIFPotaPage`, key `pota`) and Map (`ADIFMapPage`, key `map`), each dataset a card | Reference Data (`ADIFReferenceDataPage`, key `data`): Lookups, Parks and Map detail, each dataset a row (`downloadRow`). The three classes retired (`tools/check_layers.py`); `pota` and `map` aliases in the page table |
| Settings' rows (J3a, 2026-11-29) | `field` (a label with a colon) and `toggleRow`, and each page's own rows; switches in cards' headings; Map Display's own dimming loop | `settingRow` making an `ADIFSettingRow` on six pages (no colons in Settings); `setAvailable:reason:`, Settings' one dimming rule; the header switches rows; Database's questions as sheets |
| “Elmer” Operating Aids | `ADIFAidsView` (`NewQsoPanel.h`), `ADIFAidsPage` (`ADIFLint.mm`) | In `Panels/Qso/` with New QSO, whose live values it reads (decided 2026-11-17, WINDOWING_SPIKE.md); `ADIFAidsPanel` (`AidsPanel.mm`, done in the Proof, base73), what its blocks say in `AidsBlocks.mm`; its view `UI/AidsView` |
| Settings | `ADIFSettingsPanel` (an `NSObject`, `SettingsPanel.mm`); its window made in `ADIFLint.mm`; `ADIFSettingsPage` (`ADIFLint.mm`) | `Settings/`: `ADIFSettingsWindow` and an `ADIF…Page` per page, each extending `ADIFSettingsPage` (`SettingsPage`), with the page table `settingspage::all()` (`PageTable`), done 2026-11-18 |
| Spot Configuration, Your Station (as panels) | `gSectionPanels` (`ADIFLint.mm`), `takeSection:`/`returnSection:` (`SettingsPanel.mm`) | `Settings/SectionPanels`: each panel's content an `ADIFSectionPanel` view controller (its scroll view and flipped document), done 2026-11-18 |
| Log Table, Spots | `logtools::` in `LogTools.mm` beside 13 task windows; `ADIFToolWindow` | `Panels/LogTable/`, `Panels/Spots/`; the table as `ADIFRecordsTable` |
| Task window | `ADIFToolWindow`; `NSPanel` made directly (Enrich, QSO Fields); `NSWindow` (TQSL) | `ADIFTaskWindow` |
| Card | `ADIFAccordion` (level 0), `ADIFSettingsCard`, `ADIFChoiceCard`, `ADIFAccountCard`, `ADIFSourceCard`, `ADIFProfileCard` | `ADIFCard` and its kinds (G27) |
| Wrapping row | `ADIFButtonRow` (`ToolWindow.h`), `ADIFWrapRow` (`Accordion.h`), `ADIFFlowView` (`Map.mm`) | `ADIFWrapRow` |
| What you are doing (bv-13, 2026-12-24) | the operating styles: `OperatingStyle`, `styleBit`, `aidsStyle`, `styleAccent`; `adif_styles`, `Panels/Map/OperatingStyles.mm` | Elmer's activities: `aids::Activity`, `aids::activityBit`, `aidsActivity`, `theme::activityAccent`; the style names and file retired (`tools/check_layers.py`). The `aids…Social`, `…Chasing` and `…Portable` keys stay |

Type names end in their kind: `…Panel` is an operating panel's content (a view controller); `…Page` a
Settings page; `…Window` a window and what it holds (a task window, Settings); `…Card` a card; `…View`
a custom view; `…Host` what shows content (a window or a console frame). The `…Panel`s that are view
controllers are `ADIFAidsPanel` and `ADIFSectionPanel`; the other panels' content is a view, put in a plain view
controller by `windowing::hostContent`, and `ADIFQsoPanel` and `ADIFRecordPanel` are `NSObject`s that make their
views. `NSPanel` is a detail of a host, never part of a name (the window host's private `ADIFHostPanel` aside).
Namespaces are the file's name in lower case, but for a few named for what they hold (`spotfeeds` in
`Services/Spots`, `syncengine` in `Services/Sync`, `adifupdates` in `Services/SpecUpdate`, `tqslcert` in
`Services/TqslCertificates`, `settingsstatus` and `settingssearch` in `Settings/`, `scriptsui` in `Tools/Scripts`,
`layertable` in `Panels/Map/MapLayerTable.h`, and `map` and `mapview` for the Map's files). Identifiers are
`<surface>.<part>[.<detail>]`, lower case, as most already are (`map.toolbar.saveview`,
`settings.sync.<id>.from`); menu command identifiers keep their reverse-DNS form
(`org.nextpad.adiflint.…`), because shortcuts are stored under them.

Where it stands (2026-11-23): H6 (2026-11-16) and H6b (2026-11-23) renamed the code by script, stored ids unchanged. The
Map's look is `ADIFMapLook` (`applyLook`, `fillLook`, `savedLook`), apart from the operating styles, which kept
"style" until they went (2026-12-24); `kStaticMap` and `kMapAppearance` name the ids `contactmap` and `mapstyle`; Enrich Log's window is
`ADIFEnrichLogWindow` and Operating Aids' document `ADIFAidsDocument`; every view identifier is lower case (none is
stored); H6c (2026-11-23) named every panel by its id (`ADIFDockItem` retired). Operating Aids' view controller is
`ADIFAidsPanel` since the Proof (elmer2, base73, 2026-12-15; it was a plain `NSViewController`). Since h8m3a (2026-12-06) the Map's floating controls' view is
`ADIFFloatingControlsView` (it was `ADIFMapPanel`; that name is left free for the Map's own view controller, so it is
not a retired name), and the parts of the Map's window are named by what they make: `makeHeader`, `makeSidebar`,
`makeList`, `makeSelectedPanel`, `makeFloatingControls`, `makeFooter`, `makePanes` (`MapInternal.h`). The review
(2026-12-17) retired more: `kADIFMargin` and `kADIFSpacing` (now `theme::kMargin` and
`theme::kSpacing`), `ADIFSeverityColor` (`theme::severity`), Monitor's commands (`kCmdSyncActivity`,
`cmdSyncActivity`) and identifiers (`activity.*`), QSL Sync's (`cmdUploadsAndConfirmations`), `ADIFToolColumn`
(`ADIFRecordsColumn`) and `ADIFPanelClosedInConsoleNotification`
(`ADIFPanelClosedNotification`). The vocabulary check (10.7) keeps retired names out.

#### 10.2 One type for each kind of surface

| Kind | One type | Made by | Hosted by | In code on 2026-11-13 |
|---|---|---|---|---|
| Operating panel | Its content as a view controller (an `ADIF…Panel : NSViewController` where it has a class of its own; else its view in a plain one, `windowing::hostContent`), and its panel-table entry | Its module's `open` (its entry's), through `windowing::makeHost` and `windowing::hostContent`; the table has no `make` | `ADIFPanelHost` in its own window (`ADIFWindowHost`) or an `ADIFConsoleFrame` | Each module makes a window (`ADIFDockPanel`, `ADIFDockWindow`, `ADIFMapWindow` or `ADIFToolWindow`) and the console borrows its content view |
| Pane | An `NSSplitViewItem` of its panel's `NSSplitViewController` | Its panel | Its panel | Two `NSSplitViewController`s in `MapPanes.mm` since K3a (2026-12-13; the owner's four choices of 2026-12-10), `ADIFSplitKeeper` gone; a full-height sidebar was previewed and declined (2026-12-13) |
| Inspector | A pane, or a panel of its own | As those | As those | The Record panel: an `NSPanel` made in `ADIFLint.mm`. Since 2026-12-17 a `FloatingPanel` from `makeHost` (`Editor/RecordPanelGlue.mm`), its place kept; still neither a pane nor a panel of the table |
| Task window | `ADIFTaskWindow` (never in the console, never in a layout) | Its menu command | Itself | 23 `ADIFToolWindow`s; `NSPanel`s made directly (Enrich, QSO Fields); an `NSWindow` (TQSL). Since J6 (2026-12-09) all 37 are normal windows from `makeHost` (`HostKind::Window`), Enrich and QSO Fields included; labelled options in one aligned form (`ADIFFormView`) |
| Settings page | `ADIF…Page : NSViewController`, and its page-table entry (key, group, title, about, symbol, page class), done 2026-11-18; the group since 2026-11-28 (J1), the sidebar's heading it sits under; a page renamed or merged since J2a (2026-11-28): its old key an alias in the page table (`settingspage::aliases`), with its old title for search; a row is `settingRow`, a downloaded dataset's `downloadRow` (its pill and action through `showRow`) since J2b (2026-11-29); since J3a (2026-11-29) `settingRow` makes an `ADIFSettingRow` (its name, note and controls), `setAvailable:reason:` dims one that can't be used now and says why, `steady` holds a control's 260 points and `trailingButtons` makes a button row; since J3b (2026-12-01) on every page (`field` gone), `sectionGroup` makes an `ADIFSettingsGroup` that says once why all its rows are dimmed, and a question is the base page's `ask:details:action:from:then:`, a sheet on the asking control's window (J3c, 2026-12-02) | The Settings window, when first shown (each when first needed, since 2026-11-22: h12a, G20) | The Settings window; a section of it lent to a section panel (`ADIFSectionPanel`), the page staying its controls' target | Methods of `ADIFSettingsPanel`; all 12 built at first open |
| Card | `ADIFCard`: header (Settings': a disclosure triangle at the leading edge, since J3b; the Map's: a chevron; title, summary, accessory), body; reorderable in an `ADIFCardColumn`, with its keys, menu and VoiceOver's actions (`+move:by:`, `+moveMenuFor:`, `+moveActionsFor:`, J3b) | Its page or panel | Its page or panel | `ADIFAccordion` and `ADIFSettingsCard`, each with its own drag-to-reorder (G27) |
| Transient | `NSPopover` through `ui::popover` (hosted, transient) | Its control | Itself | 9 allocations, 8 in `Map.mm`, each hosting itself. Since H4c through `ui::popover`, but the Map's toolbar's Filters (n) and Find popovers (`MapToolbar.mm`), made there and hosted with `theme::hostPopover` |
| Sheet, alert | `ui::sheet` (hosted, run on its window); an `NSAlert` run as a sheet on its window (`ui::tellNotOpened`; Settings' `ask:details:action:from:then:`) | Its window | Its window | 7 `beginSheet` calls, each hosting its sheet itself; alerts run as sheets are tinted by the sweep as if Nextpad++'s (corrected 2026-11-15) |

The window host and the console frame take the same view controller, so moving a panel into the console moves a
view controller between two hosts (`addChildViewController:` and `contentViewController`, both macOS
10.10, verified 2026-11-13) rather than a window answering for a frame (decisions 6 and 15).

Windows were made seven ways on 2026-11-13: `ADIFDockPanel` (5 sites), `ADIFDockWindow` (3), `ADIFMapWindow`,
`ADIFWorkspaceWindow`, `ADIFToolWindow` (23), `NSPanel` directly (3: the Record panel, Enrich, QSO
Fields) and `NSWindow` directly (7: the Settings window, TQSL, and sheets) (G26).

Where it stands (2026-11-23, H6c): every operating panel's and task window's window is made by `windowing::makeHost`, by
its kind (`Window`, `Panel` or `FloatingPanel`; the classes are the window host's own), and callers hold the
`NSWindow<ADIFWindowHost>` it returns. A module asks its panel's window of the panel's host (`host.window`)
and tests whether it is made by its host (H6c; the Map since h8m3a, 2026-12-06). The Map's panes are made by
`makePanes()` (`Panels/Map/MapPanes.mm`): two `NSSplitViewController`s (K3a, 2026-12-13), children of the Map's content
controller, so they go with it into a console frame and back; each pane sits in its item's view by its frame
(`ADIFMapPaneHolder`), since a pane whose content is laid out against the item's edges holds the item at the content's
least, and neither a drag nor a resize can narrow it. What is stacked above and below the panes must hug its height more
firmly than they hold theirs, or it grows in place of a pane being widened. A panel's content is hosted by an `ADIFPanelHost`, which has the window and the
panel's id; the console adopts the content as a child view controller. Since J4b (2026-12-02) a panel's window is titled
by its panel host from its entry, in the language chosen and again whenever it changes, the frame following
(`console::retitle`); the Map's by its module (`ownTitle`). An operating panel's `Panel` or `FloatingPanel` becomes key
only when needed (`becomesKeyOnlyIfNeeded`, set by `makeHost`). Task windows are normal windows since J6 (2026-12-09),
so none is a panel. Clocks' window is a `Window` (D14). Every host `makeHost` makes is shown beside a full-screen
window (`FullScreenAuxiliary`, J6); a maker that asks for `FullScreenPrimary` or `FullScreenNone` replaces it, since
the host classes keep one full-screen behaviour (NSWindow.h allows at most one), so the Map's own window goes full
screen itself. The console keeps `FullScreenPrimary` and Settings `FullScreenNone`. Since 2026-12-17 the Record panel's
own window comes from `makeHost` too (`FloatingPanel`); made directly are only the console's window
(`ADIFConsoleWindow`), Settings' window and the sheets.

Where each window is (S1, 2026-12-13): `makeHost` gives each window a keeper (`Windowing/WindowFrames.mm`), so no maker
centres one. As the window opens it is put where it was left, at least its least size and in sight on a screen there is
now (`adif::layout::fitted`), or centred the first time. A frame is kept as a resize ends, half a second after a move
(a move has no end of its own, NSWindow.h), as the window closes and as Nextpad++ quits; in full screen it is the frame
from before. A move AppKit makes because the displays changed isn't kept, so a window returns to its display when that is
back. A panel's own window is kept in the layout in force (`Arrangement::frames`); a task window's and Settings' once for
every layout, by its identifier (`windowFrames`). Restore Default Layout forgets the layout's; Reset Tool Windows the others.

#### 10.3 Layers

```text
  Shell        ADIFLint.mm: the plugin's exports, its menu and commands, how one module reaches
               another; PanelTable.mm: the panel table
  Content      Panels/, Settings/, Tools/, Editor/
  Windowing    the panel table's type and controller, the window host and panel host, the windows'
               frames kept, the one window (the console), its frames, toolbars and view switcher
  UI kit       theme, Night Mode, controls, cards, the wrapping row, the records table and tool
               pane, pills, popover, sheet and file-panel helpers, charts, badge art
  Services     network clients, lookups, spots, sync, capture, the database, the radio,
               station profiles, the spec updater, the models panels share
  Foundation   PluginHost.h, strings, files, the clipboard, L10n, the network layer, observers, timers and
               chores, the main-thread check, signposts, the settings' change notification
  Core         src/core (C++17, no AppKit)
```

Each layer imports only the layers below it. Content modules don't import each other: they reach
another panel through `panels::`, a command, a notification or a model in Services. Hosts never contain
content.

How content reaches content, one way each (settled 2026-11-17): a command or a question through
`adifhost::` (declared in `Foundation/PluginHost.h`; defined in the shell when it reaches content); an
event as a notification, which the shell turns into the calls it means (`routeContentEvents()` in
`ADIFLint.mm`); a model in Services (`CurrentQso`, `RunningContest`, `AidScripts`, `LogsFolder`); and,
only where a lower layer must call up, a handler or a table of calls the shell fills
(`console::setApplyPanesHandler`, `mapdetail::setShownAreaHandler`, `opportunities::setCalls`).

It holds everywhere since 2026-11-18: `tools/layer_exceptions.txt` lists no exception. On 2026-11-13
there were 126 (G29, G30): services importing the tool window's header, the UI kit importing the
console, Monitor both service and panel, the console holding the Static Map's and QSO Details' views,
the shell holding the Settings window, the Operating Aids, New QSO's logic and the editor's lint, and
Settings importing TQSL's certificates from Tools, beside their passphrase sheet. WINDOWING_SPIKE.md
records how each went.

#### 10.4 Folders

One folder per layer, and inside Content one per surface. Imports name the folder (`#import
"UI/Theme.h"`), so a file's first lines show what it depends on and a script can check the rule
(10.7). CMake lists the files by folder.

| Folder | Files (and, for one moved or split in Phase H, the file it came from) |
|---|---|
| `Foundation/` | `PluginHost` (and Nextpad++'s `NppPluginInterfaceMac.h`, which stays in `third_party/nextpad/`), `Strings` (from `ToolWindow.h`), `Files` (from the log tools), `Clipboard`, `L10n`, `Network`, `Observe`, `Timers`, `Chores`, `MainThread`, `Signposts`, `SettingChanged` |
| `Services/` | `Lookup`, `Integrations`, `Country`, `LotwUsers`, `PotaParks`, `IotaGroups`, `ParkOutlines`, `Spots`, `Solar`, `Radio`, `Sync`, `Capture` (from `Monitor`), `LocalDB`, `SpecUpdate`, `Station`, `Applications`, `LogSpot`, `Shortcuts`; `CurrentQso` (the QSO New QSO hands the Interactive Map, the Static Map and QSO Details, with where it is and when it has settled), `ChosenQso` (the logged QSOs chosen in the Log Table, shown by the Static Map and QSO Details in place of New QSO's, and the shell's handler that edits one in New QSO), `Tqsl` (from `Uploads`), `TqslCertificates` (from `Tools/TqslCertificate`), `MapDetail` (the downloads, from `Panels/Map`), `MapDisplay` (what the Map and Settings' Map Display page share: the look's settings helpers and one notification posted both ways), `LogsFolder` (Worked Before's index, from the log tools), `Opportunities` (what other panels ask of the Map's spots), `RunningContest` (from `Contest`), `AidScripts` (the scripts file, from `Scripts`) |
| `UI/` | `Theme`, `Night`, `Controls` (the control factories), `Cards` (from `Accordion` and Settings' cards), `WrapRow`, `RecordsTable` (from `ToolWindow`), `ToolPane`, `AidsView` (from `NewQsoPanel.h`), `Presenting`, `Pills`, `Charts`, `BadgeArt`, `BaseMap` (the world under the small maps, and Natural Earth's 1:10m detail, which the Interactive Map draws too) |
| `Windowing/` | `Panels` (the table's type, the controller, the Panels menu), `WindowHost` (from `ADIF_DOCKABLE_WINDOW`), `PanelHost` (a panel's content in its window or a frame), `WindowFrames` (each window where it was left, S1), `Console` (from `Workspace`), `ConsoleToolbar` (the one window's toolbars, K1), `ConsoleFrame` (from `Console`, 2026-12-17) |
| `Panels/` | `Map/` (`Map` split by part: `MapWindow` and a maker a file, 10.6; `MapView`, `MapLayerTable.h`, `MapPicture`, `MapLayers`, `MapGesture`, `MapTurn`, `MapRelief`, `MapPropagation`, `MapOsm`, `ContactInHand`, `MapCommands`, `MapAccessibility`; Map Detail's downloads went to `Services/MapDetail`, Map Appearance to Settings' `Pages/MapDisplayPage`, decision 8), `Qso/` (`QsoPanel`, from `NewQsoPanel`, and New QSO's logic, `NewQso`, from `ADIFLint.mm`; its field chooser `QsoFieldsWindow`, from `Tools/`), `LogTable/`, `Spots/`, `StaticMap/`, `QsoDetails/`, `Clocks/`, `SyncActivity/`; Operating Aids in `Qso/` (with New QSO: the Aids read its live values, and it drives them) |
| `Settings/` | `SettingsWindow` (from `SettingsPanel` and `ADIFLint.mm`'s `settingsWindow()`), `SettingsPage` and `PageTable` (the base page and the page table), `Pages/` (one file a page, from `SettingsPanel`; `MapDisplayPage` from the Map's Map Appearance, 2026-11-19), `Cards/`, `SectionPanels`, `Search` (each page's `+searchEntries`), `StatusSnapshot` (the Keychain and TQSL, read off the main thread); done 2026-11-18 |
| `Tools/` | `TaskWindow` (from `ToolWindow`), the log tools one file each (from `LogTools.mm`), `Uploads`, `Imports`, `CheckLog`, `Families`, `Contest`, `Labels`, `Awards`, `Scripts`, `StartActivation` (from `Station`), `TqslPassphrase` (the passphrase sheet, from `TqslCertificate`), `EnrichLog` and `EnrichLogWindow` |
| `Editor/` | `Editor.h` (what the shell calls), `Lint` (indicators, colouring, validation and hover, from `ADIFLint.mm`), `LintCommands`, `Autocomplete`, `RecordPanel` and `RecordPanelGlue` |
| (top) | `ADIFLint.mm`: the exports, the menu and the commands, and how one module reaches another; `PanelTable.mm`: the panel table |

The four large files of 2026-11-13 were divided along these lines by section comments (`ADIFLint.mm`
19, `SettingsPanel.mm` 15, `Map.mm` 15, `LogTools.mm` 15), so splitting them was moving text, not
rewriting it (H3 and H5, 2026-11-14).

#### 10.5 One way to do each common thing

| Need | One way | Today |
|---|---|---|
| Show, hide or toggle a panel | `panels::setShown(id, on)`, `toggle(id)` | Holds for the Panels menu, the console's toolbar, the Map's More ▸ Panels, the frames and a panel that opens another; the plugin menu's own commands for a panel (Log Table..., Spots & Hunting..., Sync Activity...) call its module's `open` straight (G1) |
| Theme a window or popover | Be hosted: `ADIFWindowHost`, `ADIFConsoleFrame`, `ui::popover`, `ui::sheet` | Done: `theme::host` is called only by the hosts (the window host, the console, Settings' window, `ui::sheet`) and `theme::hostPopover` by `ui::popover`, and again where a popover's content is new (the Map's Filters (n), Find and space weather) |
| Make a control | `ui::` factories in `UI/Controls` | Done (H4a, 2026-11-14): the shared factories in `UI/Controls` (`smallButton`, `pullDown`, `wrapping`, `menuHeading`, …); Settings' rows from its base page (`settingRow`, `downloadRow`) |
| Group settings or facts | `ADIFCard` | Done (H4b, 2026-11-15): `ADIFCard` and its kinds (`ADIFSettingsCard`, `ADIFChoiceCard`; Settings' account, source and profile cards in `Settings/Cards/`) |
| Reorder cards | One drag-to-reorder, with its menu, Option-Up and Option-Down and VoiceOver's actions (Settings' since J3b, 2026-12-01: one move, `ADIFCardColumn`'s, under two headings, the Map's `ADIFCardHeader` and Settings' `ADIFCardLiftHeader`) | Done (H4b; the moves without a pointer since J3b, the Map's through the same column since 2026-12-17): one engine, `ADIFCardColumn`, with two drag looks (`ADIFCardDragLine`, the Map's; a gap, Settings', whose cards adopt `ADIFDraggableCard`) |
| Wrap a row of controls | `ADIFWrapRow` | Done (H4a, 2026-11-14): `UI/WrapRow` |
| Observe a notification | `ui::observe(name, object, owner, block)`: delivered as now (synchronously), the main thread asserted in debug builds (and, since 2026-11-22, every `ADIF…` post and every observer added: h12b, G17), removed with its owner | Done (H4c, 2026-11-16): through `ui::observe` and `ui::observeOnMain` (`Foundation/Observe.h`), and a setting's through `settings::observe`. Left their own: three observers in the Map's toolbar (`MapToolbar.mm`) and the locale's in `Foundation/Strings.mm`, which may be asked off the main thread |
| Repeat work | `ui::every(seconds, owner, block)` (`Foundation/Timers.h`): a tolerance of at least 10% of the interval, stopped once its owner is gone; its caller pauses it while what it shows isn't seen; one shared tick on the second for every clock (`ui::onTheSecond`) | Done (H4c, 2026-11-16; the shared tick 2026-12-17): every timer is `ui::every` or `ui::after` but five; the clocks, the console's too, are on `ui::onTheSecond`, and Clocks stops its tick while its window isn't on screen (closed, minimised or hidden; still ticking when covered). The five: the Map's two gesture timers (`MapGesture.mm`, single shots whose time moves while a gesture goes on) and three dispatch timers in `Services/Capture` and `Services/Sync`, each with a leeway |
| Enable a menu item of the plugin's own | `validateMenuItem:` on its target (the Panels menu's `ADIFPanelsMenu`, the console for Layout Options, the frame for its menus), the menu auto-enabling; titles and ticks in `menuNeedsUpdate:`, which ends with `[menu update]`. An item holding a submenu that must be disabled has an action of its own (AppKit's `submenuAction:` asks no target). The host's commands (`FuncItem`s) are Nextpad++'s, its `NppPluginManager` their target, never validated by the plugin | Done for the panels', the console's and the frames' menus (J4a, 2026-12-02) and the Map's commands, toolbar and More (`ADIFMapCommands`, J7 and K2). A menu made afresh with each item's state turns `autoenablesItems` off, saying so beside it (the Clocks', the cards', the Map's list and sidebar menus, among others) |
| Head a group of a menu's items | `ui::menuHeading`: a section header (macOS 14 and later), else a disabled item; no action, no command | Done (J4a, 2026-12-02): the ADIF Lint menu and Layout Options |
| Do a chore (hourly, daily, weekly) | `chores::schedule(name, interval, tolerance, work)` (`Foundation/Chores.h`): an `NSBackgroundActivityScheduler` per chore, identifier `org.nextpad.adiflint.chore.<name>` (never renamed), its work handed to the main thread and put off, where it can stop safely, when the system asks; stopped at NPPN_SHUTDOWN. A first run soon after start, where one is needed, is a `ui::after` | Done (K5, 2026-12-02): the local database's upkeep (hourly: old spots removed, the daily backup) and the weekly ADIF check (asked daily, a look when a week has passed). Still their own: Solar's 15-minute fetch (`ui::every`), the LoTW users list's weekly refresh (at a lookup) and Sync's hourly outbox prune (inside its 5-second tick) |
| Read Reduce Motion, Increase Contrast, Reduce Transparency | `theme::` accessors and one observer on `NSWorkspace`'s notification centre | Not yet: read where used, in five files (`UI/Cards.mm`; the Map's `Map.mm`, `MapView.mm`, `MapLayers.mm`, `MapPanes.mm`) |
| Convert strings | `Foundation/Strings.h` | Done (H1, 2026-11-14) |
| Keep UI state | The arrangement (panels, panes, frames, windows); a setting for an option; nothing kept in a view | The windows' frames in the arrangement (`Arrangement::frames`) and the `windowFrames` setting (S1, 2026-12-13); the Map's pane sizes still separate settings (`mapListHeight`, `mapSidebarWidth`, `mapSelectedWidth`) |
| Measure | `os_signpost` intervals, read in Instruments | In part: the Interactive Map's drawing, an interval for each drawing method (`MAP_INTERVAL`, `Panels/Map/MapSignposts.h`; subsystem `org.nextpad.adiflint`, category `map`), timed on generated logs by `tools/map-benchmark.sh`, the caches' misses too (h8mb, h8m1); Settings' window, its pages' filling and its status snapshot (`SIGNPOST_INTERVAL`, `Foundation/Signposts.h`, category `settings`). The console's rebuild and a filter's keystroke have none yet |
| Write to the log | `adifhost::apply` with the version of the log its edits were made against; a stale write refused and said | Done (H10, 2026-11-21): every writer through it, `layer_check` keeping it so (G32) |
| Read or write a setting | Its declaration in the settings registry: type, default, range, owner | Done (h11a, 2026-11-21): every read and write through its declaration in `src/core/adif_settings.h`, `layer_check` keeping it so; one change notification (`ADIFSettingChangedNotification`, `Foundation/SettingChanged.h`), Reset, search and the styles' lists from the declarations: done (h11b, 2026-11-22) |
| Ask a server | `ADIFSession(kind)` (`Foundation/Network.h`): every HTTP request through `Network.mm`'s sessions, which send the one User-Agent (`ADIFUserAgent`); Offline Mode and Slow Network Connection over them; the project's address is `ADIFProjectURL` (`ADIFProjectPage` for a file of it) | Done (2026-12-18): `layer_check` fails on a session or connection made anywhere else in `src/`, and on a User-Agent header or the project's address in a string outside `Network.mm` |
| Add to the Map's drawing | A layer type: its data, its cached drawing, hit testing, legend entry and accessibility | The drawing side done 2026-11-24 (h8m2b): a part of a picture layer is its method in that layer's run of parts, the changes and look fields it shows in the layer's entry (`Panels/Map/MapLayerTable.h`), and a new picture layer is an entry and a view; since h8m2c (2026-11-28) the entry also says how the layer follows a gesture (`Follows`: drawn again at each step, moved by the marks' mover, or neither) and whether the globe's turn draws it (`kTurnedLayers`). Since h8m3b (2026-12-07) the rest follows the layer's entry in the sidebar's table (`mapLayers()`): its row and boxes, legend row, hit test and words for VoiceOver (10.6); J7 (2026-12-13) made them VoiceOver's elements (`MapAccessibility.mm`). Since h8m2e (2026-12-02) a picture layer draws the same by day and by Night, Night being its view's or the frame's filter; a new picture layer above the frame takes the filter too (`nightFilteredViews`) |

#### 10.6 Adding a surface

- **A panel**: an entry in the panel table (its id in `adif_layout.h`, title, symbol, tip, its group in Console Layout
  Options' Visible Panels, toolbar flag, least sizes in a frame and in its own window, its module's `shown`, `open` and
  `close`, and `settings`: its Settings page, if it has settings of its own) and its module in `Panels/<Name>/`, whose
  `open` makes its window (`windowing::makeHost`) and hosts its content (`windowing::hostContent`: a view controller of
  its own, or its view in a plain one). The Panels menu, the console's frame menus, Visible Panels, the layouts, the
  console's toolbar (and the Map's More, its Panels submenu, since K2), its window's least size and title, theming and
  the harness's per-panel checks follow from the entry. Since H6c it took six places (G1), and since 2026-12-17 five: its
  id in `adif_layout.h` and in `knownPanels()` (at the end: the console's order), its table entry (its Visible Panels
  group and window least size among its fields now), its module, and a line in the harness's containment list, which
  could follow from the entry. Its first check, the
  “Elmer” Operating Aids rename (2026-11-24): a panel's new name took its entry (title and tip), the five tables, its window and the
  sentences that name it; every place that shows the name, its window's title included (by its panel host since J4b,
  2026-12-02, following the language), follows from the entry. The Proof's panel (elmer2, base73, 2026-12-15): Operating Aids as
  blocks sized by the panel's height took its entry (one number, its least height, 160 to 90 points), its view controller
  (`ADIFAidsPanel`, which knows its visible height) and its module (`AidsBlocks.mm`); the console, the Panels menu, the frames
  and the layouts followed with nothing else touched. Beyond them, each recorded for the Review with what would have saved it
  (`elmer2-report.md`, "Places touched"): the window's least size set a second time in `makeAidsPanel` (`contentMinSize`;
  the two had differed, 140 and 160) (the host taking it from the entry); three lines in `CMakeLists.txt` (sources found by
  folder, or this section naming the line); `activationCounts` in `Services/Station`, because the activation's progress came
  as one finished sentence and a bar needs its numbers (services handing over values, the panel making the sentence); an
  observer of AppKit's end of editing for the whole plugin, because New QSO tells nobody that a field was left (New QSO's
  model saying once that the contact's call is entered; `Services/CurrentQso`'s `settled()` says it for the Map since the
  same base); a new surface's parts declared, registered and listed in three harness files (a surface registering itself
  from its own file); the view controller's class and least size repeated in `PanelHosts.mm` (read from the panel table);
  and `Unopened.mm`'s wait for a call to count (one shared "type a call and wait until it counts" helper; there are three).
  The first is paid off since 2026-12-17: each panel's own window takes its least size from its entry (`windowLeast`,
  set by `makeHost`). Its view, `UI/AidsView`, is the panel's alone and could move to `Panels/Qso/`.
- **A Settings page**: an entry in the page table and its `…Page` in `Settings/Pages/`; the sidebar,
  search and section panels follow. A page renamed or merged keeps its old key as an alias in the
  page table, with its old title for search (J2a, 2026-11-28); nothing compares page keys by hand.
  A downloaded dataset is a `downloadRow` (its pill and action set through `showRow`); one kept in
  parts shows them under its row with `Manage…` (J2b, 2026-11-29). Every other setting is a
  `settingRow`; a switch is a row, never a heading's control; a row that can't be used now is
  `setAvailable:NO reason:`; a question about something that can't be taken back is an `NSAlert` sheet
  on the Settings window, its button `hasDestructiveAction` (J3a, 2026-11-29), asked through the
  base page's `ask:details:action:from:then:`, on the asking control's window, each Remove of something the user made
  included (J3c, 2026-12-02); a card's switch is its first row (J3b, 2026-12-01).
- **A task window**: an `ADIFTaskWindow` made by its menu command, in `Tools/`.
- **A card**: an `ADIFCard` in its page or panel.
- **A part of the Map's window**: a maker in its own file under `Panels/Map/` (declared in `MapInternal.h`), called by
  `cmdMap()` (`MapWindow.mm`) in its place in the making order: the list first (its menu delegate fills the other parts'
  menus, so a part sets `mw.listRows` as the delegate of a menu it makes), the map view before the header. A pane goes
  through `makePanes()`, a toolbar control through `makeHeader()` and an entry in `MapToolbar.mm`'s item table (its
  menu form, its priority), which its two `NSToolbar`s and a console frame's row all read (since K2); an item that joins
  the default set later is named in `kAddedLater`, put once into an arrangement AppKit kept from before and recorded in
  `mapToolbarAdded` so that one taken out stays out, and an item a view's own toolbar has (Mode, Offline, Night: bv-20,
  2026-12-26) is left out of the frame's row (`fillRow()`). A sidebar
  card goes through `makeSidebar()` and `sectionCard()` (the makers since h8m3a, 2026-12-06). What the Map does from a menu or
  a key is an entry in `MapCommands.mm`'s table, which fills the menu bar's Interactive Map submenu, the frame's ⋯ menu
  and More, and holds the keys (`kKeys`; since J7, More since 2026-12-17). A part's state that
  no other part reads is its file's own (a file-local struct: the park filter's in `ParkFilter.mm`, the watch list's
  editor in `WatchList.mm`), and a helper only its file calls is `static` there, not in `MapInternal.h` (since h8m3b,
  2026-12-07).
- **A map layer**: a layer type and its entry in the Map's layer table (`mapLayers()`, `MapLayerTable.h`). The type is
  its id (`MapLayerId`), its settings (`adif_settings.h`), its drawing (its parts in `MapLayers.mm` and the picture
  layers whose entry names it) and, where it has them, its own legend section and hit test parts (the view's methods).
  The entry says the rest: its sub-card and boxes (`LayerCard`, `LayerBoxes`), its settings, their tooltips, its legend
  row (the colour key its Show is drawn in, `ColourKey`, or its section and the section's place), its hit test (up to
  two parts, each in its place among the view's own, `hitOrder()`), and its words for VoiceOver (`title`, `about`). The
  sidebar, the layer's menu, What Changed, the Quick Views, the workflows, the saved look, the legend and the hit test
  follow the entry (since h8m3b, 2026-12-07). The drawing side since h8m2b (2026-11-24): a sidebar layer is drawn by
  the picture layers whose entry names it (`PictureLayerSpec::draws`), each entry saying what makes it stale. Since
  h8m2c (2026-11-28) the picture layer's entry
  also says how the layer follows a gesture: one that lies on the Earth (shading, outlines) and is cheap enough to draw
  at each step joins the surface (`Follows::Drawn`, and `kTurnedLayers` for the globe's turn); marks join the marks'
  mover (`Follows::Moved`). Since h8m2d (2026-11-30) the turn draws its layers in pieces between the run loop's
  events (`drawTurnPieces`), from shapes thinned to half a texel and cut to each tile (`cutPieces`), and makes its
  region again during a gesture (`keepTurnAhead:`); the ground (`PictureLayer::Ground`) shows only while it is the
  base map (`groundIsWhole`). A path cut to a tile can be empty, and Quartz clips nothing to an empty path: a part
  that clips to one (the terrain to the land, the hatching to its area) returns first (since base56; an all-ocean tile
  had the terrain's white laid over its clear ocean). Since h8m2e (2026-12-02) no layer draws otherwise by Night: the
  screen's drawing is told from one through a parent by `drawLayer:inContext:` (`drawForScreen:`), and a picture
  through a parent by Night, Export PNG and Copy Map are drawn in the screen's groups and recoloured by the same
  filters; Export PNG draws only the layers the view shows. A setter the window calls at every refresh returns when its value is unchanged (the
  filter compared field by field, `filterFields`, with a `static_assert` on the struct's size). Since h8m2f (2026-12-05) the terrain is drawn for the screen from grey
  images kept once (`ReliefKept`) except where Core Animation shrinks it (`drawRelief:`'s rule: the part's device
  pixels, by the context's transform, against the image's pixels); the ground's display is drawn for the screen too.
  Every other drawing (a parent, Export, the turn's tiles) draws the indexed images. An image in a layer's queued
  drawing is rendered by Core Animation, on the GPU if it can upload it as it is (an indexed image it can't): measure
  a new image's look on the screen, not only in a bitmap; and map a large buffer kept for an image if the system is
  to have it back when it goes (malloc keeps a freed 32 MB block for its next one).
  The satellites (`MapSatellites.mm`, bv-21c, 2026-12-27) are the twelfth picture layer, above the frame and the
  globe's turn (`Follows::Stepped`): drawn again each second and at each step of a gesture, alone, since they are few
  and stand at their own heights, which one turned image can't show. The coverage (bv-24, 2026-12-27) is drawn in it too: a
  type's footprints are one path, shaded once; during a gesture only their edges, since a hundred shaded take 40 ms.
  The satellite in hand (bv-22, 2026-12-27) goes from the Map to Operating Aids through `Services/Satellites`
  (`setInHand`, `ADIFSatelliteInHandChangedNotification`), since panels don't import each other. The service has two
  clients: the Map, whose layer may fetch, and the aids, which read what is kept and refresh it only while the Map's
  layer is ticked. What to say and which fields to fill are worked out in the core (`adif_satcoach`), from the time, the
  orbit and the transmitters alone, so adif_tests covers them.
  The Proof's layer (mapqso, base73, 2026-12-15): **New QSO**, the contact in hand (`ContactInHand.mm`), took what this
  says: its id and the view's declarations (`MapView.h`), its entry in `mapLayers()`, a picture layer of its own
  (`inhand`, the eleventh, over the other marks) and what marks it stale, its drawing, legend and hit test parts, and
  its setting's declaration with its place in `all()` (a second line every setting needs). Beyond them, each recorded
  for the Review with what would have saved it (`mapqso-report.md`, "The places touched"): a layer with one box
  (`LayerBoxes::All`), which the sidebar, the saved look, the spots' section, the workflows, the layer's menu, Only
  This Layer and What Changed each had to be taught, as each reads three named box fields or branches on the two
  shapes there were (an entry listing its boxes); what is under the pointer is an enum (`ADIFMapHit::Kind`) that the
  view, the selected panel and VoiceOver each switch on (a layer's hit giving its own place, title, facts and
  description); a legend row's picture is a number drawn in one long branch (a row that brings its drawing); the
  picture's layers listed again beside their table, for which hide, Night's and the count (the table saying when a
  layer has nothing to show); what the marker follows (New QSO, the park list, the look) wired by hand (an entry
  naming the notifications it follows); and four copies of the layers' lists in the tests and the benchmark (the
  tables printed by the test hook). The contact's place, "settled" and "logged" are the feature's own, in
  `Services/CurrentQso` and `adif_place`, for every panel that shows the contact. Paid off since (2026-12-19): the
  picture's layer sets and what marks each stale come from its table (`follows`, `draws`, `reads`); a hit's layer from
  the part that finds its kind (`HitPart::finds`, `mapview::layerOf`); and a legend row's picture is named
  (`LegendMark`), though still drawn in one switch.
- **A setting**: one declaration in the settings registry; its default, Reset, search and the set-ups' key lists follow
  (H11, done 2026-11-22); its change is told by `ADIFSettingChangedNotification`.

#### 10.7 Keeping it so

Checks that fail the suite, so the structure doesn't depend on review:

- **Layers**: `tools/check_layers.py`, run by CTest as `layer_check`, reads every `#import` of a plugin header and fails
  on one that goes up a layer or across content folders, and on an exception still listed in
  `tools/layer_exceptions.txt` (none is).
- **Vocabulary**: the same script fails on a name 10.1 retired, in code (comments and strings aside), as a view
  identifier in a string literal, or as a file, naming what replaced it (H6b), and on any view identifier with a
  capital that isn't data (an ADIF field, a continent code, a profile's or an account's name). Stored data spelt
  like a retired name is listed in it with its reason (`STORED`), and an entry no longer needed fails too.
  Since H6c it also fails on the panel's index (`ADIFDockItem`, `kDock…`, `panelItem`, `itemOf`, `panelOf`,
  `itemName`) and on a name private to one file (`ADIFHostPanel`, `ADIFHostWindow`; `ADIFConsoleLayoutItem` since K1) used outside it.
- **One way to write to the log**: the same script fails on a Scintilla or Nextpad++ message that writes a document's
  text anywhere but `editor::applyEdits` (`Editor/Lint.mm`), which checks the version first (10.5).
- **Settings**: it fails on a stored key's text outside the registry (`src/core/adif_settings.h`), a key declared twice,
  a declaration nothing reads, a hand list of settings, and a notification posted in `src/plugin` that its
  `NOTIFICATIONS` list doesn't name (a setting's change is `ADIFSettingChangedNotification` alone).
- **Asking a server**: it fails on an HTTP session or connection made outside `Foundation/Network.mm`, and on a
  User-Agent header or the project's address in a string elsewhere (10.5).
- **Comments**: `tools/check_comments.py` (`comment_check`) fails on a source file without the copyright and licence
  lines and the block of facts at its top, on a banner of box-drawing rules, and on a comment that names a step of
  the work (CONTRIBUTING.md, "Comments and documentation").
- **The main thread**: not a test but an assertion: in a Debug build `ADIF_ASSERT_MAIN` (`Foundation/MainThread.h`)
  stops the harness where main-thread state is entered from a queue (CONTRIBUTING.md, "Threading").
- **The panel table**: the harness opens, moves into the console and out, and closes every entry by every route that
  shows, hides, moves or arranges a panel, and after each checks that every entry says the same in every
  place: its menu title, its window or frame, its controller and view, the console's toolbar buttons (lit since
  K1), the Map's More ▸ Panels (since K2), the frame's
  header and menus, Layout Options (G16, `tests/harness/PanelTable.mm`). An entry is then all a
  panel needs; a new route goes in that file. Since H6c it also checks that every entry's window host and console
  frame name the entry's id, in place of a compile-time count. Since the “Elmer” rename it also checks that every place
  that names a panel says its entry's title (its window, the frames' menus and tabs, Layout Options, the console's
  toolbar buttons and their tooltips, the Map's More ▸ Panels), after each command in English and once in each table's language through
  `lang_layout` (`noteTitles()`, `titles()`). Since K1 (2026-12-01) the console's toolbar buttons are a route too: each
  panel's, on and off, doing what its Panels menu item does. Since J4b (2026-12-02): after a language change to each of
  the five tables and back, every panel's own window is titled by its entry and each frame's title is what its window
  adds to the name; and each panel's own window is checked by what it takes (a panel key only when needed; the ones
  typed in normal windows).
- **No visual change from a structural step**: `host_harness`, `lang_check` and `lang_layout` pass,
  and snapshots (`ADIFLINT_SNAPSHOT_DIR`) are unchanged.

## macOS notes (deployment target macOS 11.0, `CMAKE_OSX_DEPLOYMENT_TARGET` in `CMakeLists.txt`)

| Need | API | Available |
|---|---|---|
| Sidebar pane with collapse | `NSSplitViewItem sidebarWithViewController:` | 10.11 |
| Inspector pane | `NSSplitViewItem inspectorWithViewController:` | 11.0; from 14.0 collapsible at a fixed 270-point width by default (verified 2026-11-13) |
| `toggleSidebar:` | `NSSplitViewController` | 10.11 |
| `toggleInspector:` | `NSSplitViewController` | **14.0** (verified 2026-11-13): use the plugin's own command |
| View controllers as content | `NSViewController addChildViewController:`, `NSWindow.contentViewController` | 10.10 (verified 2026-11-13) |
| Toolbar | `NSToolbar`, `NSWindow.toolbarStyle` | toolbarStyle 11.0 (verified 2026-11-13) |
| Toolbar items | `NSToolbarItemGroup`, `selectionMode`; `NSTrackingSeparatorToolbarItem`; `NSSearchToolbarItem`; `NSMenuToolbarItem` | 10.5, 10.15; 11.0; 11.0; 10.15 (verified 2026-11-13) |
| Centred toolbar items | `NSToolbar.centeredItemIdentifiers` | **13.0**; the single `centeredItemIdentifier` (10.14) is deprecated in 27.0 (verified 2026-11-13) |
| Menu and toolbar validation | `validateMenuItem:`, `NSUserInterfaceValidations`, `NSToolbarItem validate` | long-standing |
| Occlusion-aware pauses | `NSWindow.occlusionState`, `NSWindowDidChangeOcclusionStateNotification` | 10.9 (verified 2026-11-13) |
| Timer tolerance | `NSTimer.tolerance` | 10.9 (verified 2026-11-13) |
| Deferrable chores | `NSBackgroundActivityScheduler` | 10.10 (verified 2026-11-13); re-read 2026-12-02 (macOS 27.2 SDK): the tolerance's default (half the interval) isn't what the property reads (0 until set); `shouldDefer` raises `NSRangeException` outside a run |
| Display-synchronised animation | `NSView displayLinkWithTarget:selector:` | **14.0** (verified 2026-11-13); before it, `CVDisplayLink` (deprecated in 15.0) or a timer |
| Diffable table data | `NSTableViewDiffableDataSource` (Objective-C) | 11.0 (verified 2026-11-13) |
| Text styles | `NSFont preferredFontForTextStyle:options:` | 11.0 (verified 2026-11-13); "macOS doesn't support Dynamic Type" (HIG Typography) |
| Dynamic colours | `NSColor colorWithName:dynamicProvider:`; `NSAppearance performAsCurrentDrawingAppearance:` | 10.15; 11.0 (verified 2026-11-13) |
| Translucent overlays | `NSVisualEffectView` | 10.10 (verified 2026-11-09) |
| Liquid Glass (macOS 26) | `NSGlassEffectView` | 26.0; `effectIsInteractive` 27.0 (verified 2026-11-09) |
| Reduce Transparency, Motion, Contrast | `NSWorkspace accessibilityDisplayShould…` | 10.10; Reduce Motion 10.12 (verified 2026-11-13) |
| Performance intervals | `os_signpost` (C macros) | 10.14 (verified 2026-11-13); `OSSignposter` is Swift only |
| A panel key only when needed | `NSPanel.becomesKeyOnlyIfNeeded` (default NO), `NSView.needsPanelToBecomeKey` (default NO; a text field's YES) | long-standing (no availability annotation in the macOS 27.2 SDK; read 2026-12-02) |
| A window hidden with the app, and its place in the window cycle | `NSWindow.hidesOnDeactivate` (NO for an `NSWindow`, YES for an `NSPanel` by default); `collectionBehavior` defaults by level (managed and in the cycle at the normal level, transient and out of it above) | long-standing (Apple's documentation and `NSWindow.h`, read 2026-12-02) |

The console keeps its own split tree (it nests rows and columns that `NSSplitViewController` alone
doesn't express); panes inside a panel may use `NSSplitViewItem` where it fits.

## Testing

- **Core** (`adif_layout`): arrangements round-trip; an unknown version restores nothing and is kept as it is; migration
  from the earlier settings; presets valid (every id known, shares sum to 1). `testLayouts`
  (`tests/adif_tests.cpp`) covers the 13 presets, round trips, the version check, tidying, closed
  places, adjusted layouts, `showInWindow`, and the windows' frames (`frames`, `fitted`).
- **Host harness** (`host_harness`, a CTest test): the Panels menu titles, the console's least size,
  the Apple order of the Map toolbar (its controls found wherever they are: the fixture's `mapControl`,
  `moreItem` and `chooseMore`); its arrangement kept and put back by Reset; Night Mode switched on and off, with a
  host window turning red, the Map's title bar and toolbar too,
  and getting its own appearance back, and every Settings switch the mini size
  (`tests/harness/Settings.mm`); no two controls overlapping in any language (`lang_layout`).
- **Every command** (`PanelTable.commands`, since 2026-11-21): after each route that shows, hides,
  moves or arranges a panel (the Panels menu, the close buttons, the menu commands, the Map's pane buttons,
  More's Panels submenu and Focus Map, the frame's ⋯ menu, close button, header menu, tabs and drags, Layout
  Options and saved layouts, Start Logging, Activation and Contest, Offline and Night Mode,
  the console closed), one check that each panel says the same in every place that shows it (G16). A
  disagreement not yet fixed is listed exactly in `kKnown` at the top of the file (none today); the check
  fails when a listed one stops happening. Moving a panel into the console leaves no least sizes on its view (checked in
  the containment mode for each panel, and in `OperatingConsole.mm`, G18); 1, 5 and 20 moves of the
  Clocks, the Map and the Log Table leave every constraint count in both windows the same (measured
  2026-11-21).
- **Theming**: Night Mode is checked by behaviour. The appearance matrix (`tests/harness/Looks.mm`), with
  `ADIFLINT_SNAPSHOT_DIR` set, pictures each panel, task window, Settings page and sheet, and the states of the
  pills and of Sync Activity's sources, in light, dark and Night Mode, and with Increase Contrast when the Mac has
  it on (no program can set it: the accessibility appearances can't be named, `NSAppearance.h`). Every run checks
  the text styles' sizes (`Appearances.type`) and that each state of a pill and of a source has a symbol of its
  own and says itself in words (`Settings.accounts`, `SyncActivity.capture`).
- **Structure**: the layer check and the panel-table loop of section 10.7 (Phase H).
- **Performance**: `os_signpost` intervals around the console's rebuild, the Map's draw, a filter
  keystroke and Settings' first open, measured in Instruments before and after each Phase I change. The Map's
  drawing and Settings' have theirs (10.5, Measure); the console's rebuild and a filter's keystroke not yet.

## Progress

The record of Phases A to G as built, in the code's names of the time: most were renamed or retired in Phase H
(section 10.1; `tools/check_layers.py`'s retired names say what replaced each).

- **Phase A** (2026-10-31): `src/core/adif_layout` with `testLayouts`.
- **Phase B, first part** (2026-10-31): the registry and controller (`src/plugin/Panels`), the Panels
  menu with Show/Hide titles, the Map's panel buttons through it, the QSO panel a normal window.
- **Phase B, second part** (2026-10-31): the Operating Console is built from the arrangement
  (`consoleLayout`, with `consoleLayoutPreset`; the settings before it migrated once): a split view per
  row or column, a frame per stack, tabs in the header when a stack holds more than one panel.
  Dropping a frame on another's header makes it a tab there (`moveToTab`); on its body the two swap.
  Divider drags are saved as shares; the old per-split autosaved sizes are no longer read. The tree is
  rebuilt only when its shape changes. Choosing a layout always applies it, the ticked one too.
- **Phase B, complete** (2026-10-31): each frame's actions menu (Add Tab, Move to Its Own Frame,
  Close), so every drag has a command for the keyboard and VoiceOver; the console's frame menus, panel
  names and openers come from the registry; QSO Details is worked out as it opens however it is
  opened.
- **Phase C** (2026-10-31): your own layouts (`adif::layout::Named`; kept as `consoleLayouts`, read
  entry by entry so one broken entry loses only itself): Save Layout As... (a sheet on the console;
  the frame sizes recorded as shares; a name you have used is replaced) and Delete Layout, in Console
  Layout Options after the built-in layouts. The Map's panes are kept in the arrangement
  (`workspace::paneShown`/`setPane`); `mapSidebar`, `mapList` and `mapSelected` are moved in once and
  cleared. A built-in layout keeps the panes as they are; yours brings its own.
- **Phase D** (2026-11-01; taken out 2026-12-20, section 5): styles arrange the panels. Each style has a built-in layout (presets
  `social`, `chasing`, `contest`, `portable`) and, after Save, its own (`consoleStyleLayout<Style>`).
  Choosing a style or Reset applies it through the console (opening it when closed), unless **Arrange
  Panels** (`stylesArrangePanels`) is off; Restore Previous Layout re-applies the console's
  arrangement from before; Use Recommended Defaults forgets the style's own. The field being typed in
  keeps the keyboard. Start Logging, Start Activation and Start Contest are profiles (`openProfile`).
  The Map's list is hidden beside the spots' table as beside the Log Table, and the Map's least height
  includes its list where it shows.
- **Phase E** (2026-11-01): `src/plugin/Theme.{h,mm}` (now `UI/Theme`): spacing (`kMargin`, `kSpacing`; the
  older aliases `kADIFMargin` and `kADIFSpacing` are retired since 2026-12-17, replaced by `theme::kMargin` and
  `theme::kSpacing`), type (`small`, `body`, `digits`: the 91 hand-set small
  and monospaced-digit fonts moved to them), colours (`styleAccent`, `fine`, `warning`, `error`,
  `faint`) and hosting. A window that docks is hosted when it shows (`orderWindow:relativeTo:` in
  `ADIF_DOCKABLE_WINDOW`), with no call of its own; docked, it takes the console's look
  (`theme::rehost` on dock and undock; `theme::retint` since H6b). That fixed a double Night Mode tint on every docked panel.
  Popovers are hosted through `theme::hostPopover`. The older call sites followed: statuses use
  `fine`, `warning`, `error` and `severity`; secondary text `faint` and `fainter`; a reason's mark and
  colour `interestSymbol` and `markColour`, so the Map and QSO Details agree. Colours that name a kind
  of thing rather than a state (the map's markers, its badges, the Static Map's drawing) keep their
  own.
- **Phase F** (2026-11-01): Settings is a window of its own (`settings.window`, "ADIF Lint
  Settings"), no longer a card in the Map; Settings... no longer opens the Map. **Map Appearance**
  (the Style Options card) is an operating panel: registry id `mapstyle`, dock item `kDockMapStyle`,
  an `ADIFDockPanel` made with the Map, opened by the Map's palette button and the Panels menu,
  dockable as a tab beside the Map (until 2026-11-19: by decision 8 it is Settings' Map Display page, `kDockMapStyle`
  gone, `mapstyle` reserved). Settings' sections and Operating Aids became panels after this
  phase (next three entries).
- **After Phase F** (2026-11-01): **Settings sections as panels**: Spot Configuration
  (`spotsources`) and Your Station (`station`), normal windows that dock. Opened, the section's
  controls move into the panel (`ADIFSettingsPanel takeSection:`), and Settings says where they are;
  closed, `returnSection:` puts them back. Another section is one entry in `gSectionPanels` and the
  registry.
- **After Phase F** (2026-11-01): **Operating Aids** is also a panel (registry id `aids`, dock item
  `kDockAids`): the strip is one view class, `ADIFAidsView`, that the QSO panel and the Operating Aids
  panel both use, and ADIFLint.mm fills whichever shows.
- **After Phase F** (2026-11-01): the Log Table and Activations & Spots are normal windows
  (`ADIFToolWindow initWithTitle:size:headline:normal:`), as section 1's rule for typing-heavy panels
  has it; the task windows stay floating panels (until J6, 2026-12-09: normal windows).
- **Phase G** (2026-11-01): **layouts you adjust, and regions**. A panel closed from the console keeps
  its place in the arrangement (`Arrangement::closed`, a `layout::Place`), and `reopenPanel` puts it
  back there; `dock:` docks a closed panel there rather than leaving it a window. Each layout keeps
  your changes (`consoleLayoutsAdjusted`, by the console's id for it: `map-focus`, `mine:<name>`,
  `style:<style>`), recorded with every save and forgotten when the console is as the layout comes;
  **Restore Default Layout** forgets them. Regions: `splitBeside` (Split Right, Split Down),
  `moveFrame` (beside another frame's edge, or along the console's), `alignSplit` (Side by Side, One
  Above the Other) and `splitOf`; a frame dropped near another's edge goes beside it there. Frames are
  fitted to their panels' least sizes after every rebuild (`fitFrames`), not only when the tree's
  shape changes, and as the window is resized (`windowDidResize:`: the split views share a resize out in
  proportion); the fitted sizes aren't saved as shares. The Map's list shown or hidden changes its frame's
  least size in place (`showPanels:` again), the frames kept.
- **After Phase G** (2026-11-01): the QSO panel keeps to logging. Its clocks are the **Clocks** panel
  (`Clocks.{h,mm}`, registry id `clocks`, dock item `kDockClocks`), Operating Aids are only ever their
  panel, and the lookup's facts are QSO Details'. The Aids and Clocks panels have buttons in the Map's
  toolbar (`mapToolbar` in the registry). **Sync Activity** (`activity`, `kDockActivity`) followed as
  the twelfth panel.
- **After Phase G** (verified 2026-11-13): Night Mode covers Nextpad++'s own windows as well (the sweep
  and become-key observer, each window's own appearance restored); every Settings switch is the mini
  size (HIG Toggles: "Within a grouped form, consider using a mini switch"), checked by the harness;
  Settings has twelve pages, among them Profiles, Applications, Sync (a card per pipeline, a sub-card
  per step) and Database, and the Station page switches the profile in use.

## Plan

Each phase leaves the plugin working and tested. Phases H to K replace the H to J proposed on
2026-11-09: structure comes first, because every later phase touches the same files, and with one type
and one home for each kind of surface each later change is made in one place instead of seven.

| Phase | Builds | Retires | Done when |
|---|---|---|---|
| A. Model | `adif_layout`: panel ids, arrangement, presets as data, parse/write, migration; tests | — | Built 2026-10-31 |
| B. Controller | Registry and controller; hosts over `ADIF_DOCKABLE_WINDOW`; Map toolbar, Console Layout Options, frame headers and a Panels submenu bound to it | `kPanels`, openers, item names, the per-panel notifications | Built 2026-10-31 |
| C. Layouts | Your layouts: Save Layout As…, Delete, Restore Default Layout; the Map's panes in the arrangement | Hard-coded presets; separate pane settings | Built 2026-10-31 |
| D. Profiles | Styles carry an optional layout (with the opt-out); Start Logging / Activation / Contest as profiles | Their own layout code | Built 2026-11-01 |
| E. Theme | Tokens; hosts apply appearance and Night Mode; panels use tokens | Panels' own Night calls (only `theme::host` calls `ADIFNightTrack`); ad hoc fonts and margins | Built 2026-11-01 |
| F. Content | Settings its own window; Style Options as Map Appearance; new panels through the registry | The cards' bespoke hosting | Built 2026-11-01 |
| G. Adjusted layouts and regions | Closed places, each layout's adjustments, Split, Move and Align, `fitFrames` after every rebuild | Fitting only on a shape change | Built 2026-11-01 |
| **H. Structure** (proposed) | In steps that each build and change nothing on screen: **H1** `Foundation/Strings.h` and a `Dockable.h` out of `ToolWindow.h` and `Workspace.h` (G29). **H2** one panel table, from which the dock items, `panelOf`, `itemOf`, `itemMinimum`, `callsFor` and the section panels come (G1). **H3** content out of hosts and the shell: the Static Map, QSO Details, the Aids page, the section panels, the Settings window, New QSO's logic, the editor's lint (G30). **H4** the UI kit: one wrapping row, one card family with one drag-to-reorder, the control factories, `ui::observe`, `ui::every`, `ui::popover`, `ui::sheet` (G27, G28). **H5** the four large files split along their section comments (G31). **H6** the vocabulary of 10.1 (G25). **H7** the folders of 10.4, imports naming them, and the layer check (G29). **H8** content as view controllers in one window host and the console frame (G2, G18, G19; decisions 6 and 15). **H8m** the Map's structure and its layers: `cmdMap()` split into parts new Map features plug into, each with its own file and controller, and the drawing as layers, each one type and one entry (G5, G12, G31, G34). **H9** a green suite split by surface, with the per-command invariant (G16, G35). **H10** one checked way to write to the log (G32). **H11** the settings registry (G33). **H12** the contracts from Phase I: the main-thread rule, the layout schema ready for version 2, Settings' pages built when first shown (G13, G17, G20). H8m to H12 are the owner's, 2026-11-19 (WINDOWING_SPIKE.md, Log) | `ADIFDockItem` and its maps; `ToolWindow.h` as a shared header; content in hosts and the shell; three wrap rows, two card systems, scattered factories; the one-folder layout; `ADIF_DOCKABLE_WINDOW` | Every kind of surface has one type (10.2); the layer check passes; adding a panel is one table entry and one view controller, a map layer one type and one entry, a setting one declaration; every write to the log goes through one checked path; the suite is green and split by surface; the suite and snapshots are unchanged at every step but the owner's exceptions |
| **I. Reliability and performance** (proposed) | Its structural parts moved into H on 2026-11-19 (the owner's): G5's layers (H8m), G16's invariant (H9), G13, G17 and G20 (H12). Measure first (`os_signpost`, Instruments). Then: no constraints left by docking (G18; done 2026-11-14, measured 2026-11-21); weak window references and no posted close notifications (G19); observers and timers through the UI kit, with tolerance and occlusion pauses and one shared clock tick (G3, G4, G28); the Map's base layers cached, hover in its own layer, its Night palette as a content filter (G5); the tool tables' search index, debounce and row updates (G6); Settings pages built when first shown (G20); the rebuild's layout passes measured and cut (G21); panels' window frames in the arrangement (G22); undo for layout changes (G23); layout migration and named presets (G13, G14); the appearance matrix (G16; its invariant done in H9); a written main-thread rule (G17) | The 1-second Night sweep (become-key and window notifications instead, once measured); the CPU Night loop; per-keystroke rebuilds; positional presets | Each item's interval measured before and after and recorded here; no regression in the suite |
| **J. HIG conformance** (proposed) | Settings out of the Map header (G7); the toolbar built once, as `NSToolbar` with three groups and a More menu, together with K (G9; decision 7); the Next Opportunity shortcut (G10); enablement validated per action (G11); map, legend and frame accessibility (G12); tokens for the remaining sizes and colours, none below 10 points (G8); a menu route for every header action (G24); the Settings window per HIG Settings (the page remembered, the title naming it, no minimise); Map Appearance into Settings as the Map Display page (decision 8; done early, in Phase H: moved 2026-11-19, Settings' own look for it next); each panel's and window's presentation realigned with HIG and Settings' design where it presents better (the owner's direction, 2026-11-19: consistency over preservation, WINDOWING_SPIKE.md's Ground rules); no status by colour alone under Night Mode (decision 9); the checklist's open rows | The Map header's Settings button; the shortcut conflict; `menuNeedsUpdate:`-only enablement | Every row of the checklist below holds or has a recorded reason |
| **K. Native adoption** (proposed) | `NSToolbar` for the console and Map windows (built with J's toolbar work, once); `NSSplitViewController` for the Map's panes (or in H8m, decided in its plan); `NSTableViewDiffableDataSource` for the records table; `NSBackgroundActivityScheduler` for chores; `NSVisualEffectView`, and `NSGlassEffectView` on macOS 26 behind an availability check, for floating map controls | `ADIFFlowView` as the window toolbar; `ADIFSplitKeeper` | Each adoption keeps macOS 11 working (availability checks) and passes the suite |

## Decisions

Made 2026-10-31:

1. (Replaced 2026-12-20: a style changes only the map, section 5.) **Styles arrange the panels by default**, with a setting to turn it off and "keep my layout" per
   style.
2. **The QSO panel is a normal window** when it isn't in the console.
3. **Tabs (stacked panels) are in scope now**: a console frame can hold several panels as tabs, first
   for the Map Appearance panel and Settings sections. (Map Appearance left the console with
   decision 8, 2026-11-19.)
4. **A Map Appearance panel** replaces the Style Options card. (Reversed by decision 8, 2026-11-18.)
5. **Toolbar order follows Apple's**: the sidebar button at the far left, the panel buttons at the
   right, the list and selected-panel (inspector) buttons at the far right.

Made 2026-11-18, by the owner after the second containment trial (Clocks with `windowContainment=1`,
VoiceOver checked by hand):

6. **Window host: controller containment** (G2). The other panels move into containment in waves,
   smallest first (WINDOWING_SPIKE.md, follow-ups), each wave adding harness checks for what is not yet
   exercised (window restoration, frame autosave, appear callbacks). Once all have moved, containment
   is the only path: the setting goes, with `ADIF_DOCKABLE_WINDOW`'s eleven overrides and the console's
   borrowing code. All have moved since 2026-11-20 (wave 6, the Interactive Map, the last), and the clean-up the
   same day made containment the only path: the setting is no longer read (a retired key, kept in old ini files),
   and the docking overrides and the console's borrowing code are gone (WINDOWING_SPIKE.md, Log).
7. **Toolbars: `NSToolbar` for the console and Map windows** (G9), three groups and a More menu; frame
   headers stay custom. Phase K builds it (the console's in K1, 2026-12-01, two groups for now (D7); the Map's in
   K2, 2026-12-10, three groups, customisable); the Layout Stencils proposal's console toolbar depends on it.
8. **Map Appearance moves into Settings** as a page of its own, **Map Display**, beside the Map page
   (Map Detail), which the Map's Appearance button opens. It leaves the Panels menu, the console and
   the layouts; its panel id `mapstyle` stays reserved, so a saved layout naming it still reads (10.1).
   This reverses decision 4. The name needs translating into the five languages. Sequenced 2026-11-19: built before the
   Map's containment wave (an exception to Phase H), so Map Appearance never moves into containment. Planned
   2026-11-19 (`MAP_DISPLAY_PLAN.md` in the spike's trail), with the owner's calls: moved as it is first, then given
   Settings' own look (groups, label-and-popup rows, mini switches) as a second step; named Kartenanzeige, Vista del
   mapa, Affichage de la carte, マップ表示 and 지도 표시 (Apple's words for Display, none of them its Appearance
   word); the Panels item's command identifier `org.nextpad.adiflint.panels.mapstyle` retired and reserved (no
   shortcut can stand on it: Keyboard Shortcuts, Nextpad++'s Shortcut Mapper and macOS App Shortcuts bind by name,
   position or title); and a line under the palette saying Night Mode sets it while it is on. Step 1 built
   2026-11-19 (md2): the page (`Settings/Pages/MapDisplayPage`), `Services/MapDisplay` shared by both sides, the
   button "Map Display..." (`openSettings(-7)`); the panel, its dock item and its Panels item gone, `mapstyle` reserved
   in `adif_layout.h`, a saved layout naming it read without it. Step 2 built 2026-11-19 (md3): Settings' own look
   (the eight groups always open, each heading summing up its choices; label-and-popup rows; mini switches), the
   identifiers `settings.mapdisplay.*` and the button's `map.display.open`; `mapStyleGroupsOpen` reserved.
9. **Night Mode stays**, documented as the night-vision exception, with the system appearance as the
   default; under it, no status is shown by colour alone (HIG Toggles: "Avoid relying solely on
   different colors to communicate state"). Phase J checks it. Checked since J5 (2026-12-05): a capability
   pill's four states and a Sync Activity source's each have a symbol of their own and say themselves to
   VoiceOver; the harness compares the symbols' shapes with colour taken out.
10. **Next Opportunity is ⌥⌘G**, and the one before ⇧⌥⌘G (G10), checked for conflicts, with USER_GUIDE
    and the tooltips updated. Phase J. (Built in J7, 2026-12-13: in Nextpad++ 1.1.3 ⌥⌘G is Go to…, so from a document it
    is the host's, and in the Map the Map's; ⇧⌥⌘G is free.)
11. **Layout schema: version 2 comes with the layout stencils** (G13), with a migration from version 1
    written and tested before the bump. A build that doesn't know a version keeps the file as it is, so a
    newer layout survives a run of an older build (settled 2026-11-22, h12b: reading goes by the version,
    `adif::layout::Versions` holds the migrations, and version 1 is still the one written).
12. **Liquid Glass** on macOS 26 and later for the Map's floating controls only, with fallbacks, after
    the toolbar work (Phase K).

## Decisions to make

The decisions above still stand. These are proposals for the owner to confirm: 13 to 16 are the basis
of Phase H, which the owner chose to build on 2026-11-13 (WINDOWING_SPIKE.md), and 17 goes with I.

| # | Decision | Proposal | Gaps |
|---|---|---|---|
| 13 | **Folders and layers** | The folders of 10.4, imports naming the folder, and the layer check in CTest | G29 |
| 14 | **Vocabulary** | The renames of 10.1 (Workspace to Console, Monitor to Sync Activity and Capture, `mapkit` to `mapview`, the `…Panel` controllers by their kind), one step each, with stored ids, settings keys and command identifiers unchanged | G25 |
| 15 | **Content as view controllers** | Every operating panel's content an `NSViewController` that the window host and the console frame both take | G2, G18, G19 |
| 16 | **The records table** | Split `ADIFToolWindow` into `ADIFRecordsTable` (the table, used by the Log Table, Activations & Spots and the task windows) and `ADIFTaskWindow` | G26 |
| 17 | **Undo for layout changes** | The console window's undo manager keeps each arrangement before a change, so Undo after a drag, close, split or layout choice puts it back; to test whether Nextpad++'s Edit menu reaches it when the console is key | G23 |

## Gaps and issues (2026-11-13)

The evidence column's file names and line references are 2026-11-13's, most since renamed or retired (section 10
and `tools/check_layers.py`'s retired names say what replaced each); the last column says what was done since.
How this was checked: the code was read at the lines cited; counts come from `grep` over `src/plugin`
and `src/core`; HIG text and API availability were read from Apple's documentation JSON (Sources). G18
was confirmed by a separate 30-line AppKit program that repeats what `showItems:` does. No plugin code
was changed and the test suite was not run in this pass. The last column names the phase that fixes
each gap.

| ID | Area | Evidence | Risk | Fix (phase) |
|---|---|---|---|---|
| G1 | Panel identity | One panel is named in seven places: `adif_layout.h` and `knownPanels()` (`adif_layout.cpp:280`); `ADIFDockItem` (`Workspace.h:16`); `panelOf`, `itemOf`, `itemName` and `itemMinimum` (`Workspace.mm:35-130`); `panels::all()` (`Panels.mm:80`); `callsFor()` (`Panels.mm:39`); `gSectionPanels` (`ADIFLint.mm:3623`); toolbar identifiers | A missing entry fails on one route only: the panel opens from the menu but not from the console | One table, the rest derived from it, and a harness check over it (H2). Since 2026-11-23 (H6b): the dock words out of the console's code (`docked`, `theme::retint`); the index (`ADIFDockItem`), the panels' `window` fields and the two host classes are H6c's. Done 2026-11-23 (H6c): one id names a panel in the console, the panel table, the window host and the harness (`ADIFDockItem` retired; the panels' `window` fields asked of their host, the Map's with h8m3); a new panel takes six places (10.6). The Map's `window` field asked of its host too: done 2026-12-06 (h8m3a); every panel's window is its host's |
| G2 | Window host | `ADIF_DOCKABLE_WINDOW` overrides eleven `NSWindow` methods (`Workspace.h:99-133`). `dock:` replaces the window's content view with an empty one and keeps the real view (`Workspace.mm:1496-1503`) | AppKit sees a window with an empty content view and a visibility the console decides; key-window, first-responder and VoiceOver paths may diverge | Content as view controllers in one window host and the console frame (H8; decisions 6 and 15). Done 2026-11-20: every panel's content is a view controller in its panel host, and no window answers for a frame (the overrides went in the clean-up) |
| G3 | Observers | 64 block-based `addObserverForName:` and one notification removal (`Workspace.mm:1889`). 49 run on the posting thread (`queue:nil`; ADIFLint.mm 13, LogTools.mm 8, SettingsPanel.mm 7, Map.mm 6, 10 other files), among them `Workspace.mm:662`, which calls `setNeedsDisplay:`, and three per suggesting combo box (`ToolWindow.mm:264-275`); 15 on the main queue. The log tools' windows are made once and kept, so none piles up today | Safe only while every post is on the main thread (G17); a post from a background queue would touch views; a window recreated on each open would register again | `ui::observe`: synchronous delivery as now (moving all 49 to the main queue could change their order), the main thread asserted in debug builds, removed with its owner (H4, I). Since 2026-11-22 a post from a background queue stops a Debug build (h12b, G17) |
| G4 | Timers and energy | 20 `NSTimer`s, none with `tolerance`: among them `Clocks.mm:639` (1 s, while in a window, hidden or not), `Workspace.mm:1416` (1 s status clock), `Night.mm:87` (1 s sweep), `Map.mm:1948` (1 s beacons), `Map.mm:8633` (60 s sun), `NewQsoPanel.mm:953` (1 s), eleven in `Spots.mm`. Four dispatch timers (`Sync.mm:742`, `LocalDB.mm:187`, `Monitor.mm:769`, `:983`) set a leeway | Wakeups while panels are hidden or covered. Apple: "set the tolerance to at least 10 percent of the interval for a repeating timer" (Energy Efficiency Guide) | Tolerance; pauses on occlusion (`occlusionState`, 10.9); one shared second tick (I) |
| G5 | Map redraw and Night | A hover change sets `needsDisplay`, so every layer redraws (`MapView.mm:1726-1732`). With the Night palette, each draw renders the map into a bitmap at the backing scale and recolours every pixel in a CPU loop (`MapView.mm:1103-1135`). `Night.mm:33` sets `layerUsesCoreImageFilters`, which Apple says is needed only for filters set on the layer directly, and which moves rendering into the app's process. Each pan or zoom step (`viewChanged`) redraws every layer too, and the data layers are worked out again each time: `drawLines` (`MapLayers.mm:636`) makes three maps over every QSO and a great-circle path for each, in view or not; the worked areas and squares (`:185`, `:689`) project every outline point before testing the view; `placeParks` (`:1188`) keys on the pan; past 12x the 1:10m detail is projected again (`detailPath`, `MapView.mm:108`); the globe projects the world and samples the relief again at each turn. Only the 1:50m base map is kept a projection (`projectedLayer`, `MapView.mm:127`) | Hover lag on dense maps; the Night path is the costliest draw; dragging and zooming lag on a large log (the owner's, 2026-11-21) | Measure (Instruments, `os_signpost` a layer). Project each data layer once a projection and draw it through the view's transform; skip what is out of view before building it; cache the base layers, draw hover and selection in a layer of their own, move the cached pictures during a drag; apply the Night palette as the view's `contentFilters` (a `CIColorMatrix`, as the window tint does), and drop the flag after measuring (the layers, and pan and zoom's speed, in H8m, 2026-11-19 and 2026-11-21; the rest of the measured tuning in I). Measured 2026-11-22 (h8mb): no scenario within a frame's budget; the causes, ranked: the park labels' placement, label against label (91% of a 100k log's frame at 1x); every layer redrawn and reprojected at each step; the lines to contacts' maps rebuilt each frame; the commit, Core Animation replaying the drawing on the CPU (mostly the terrain, about 160 ms on the flat maps); the Night palette's CPU bitmap (the recolour loop only 7 ms). The settled frame made cheaper 2026-11-22 (h8m1): the park labels' placement and every recomputation a pan or zoom leaves the same kept (`Panels/Map/MapCaches.h`, each cache's staleness written and tested), the same picture; a 100k log's whole world 1,366 to 173 ms. Left: the commit and the terrain, the parks' badges, the lines' strokes, Night, the end's frame (h8m2b's layers). The gestures done 2026-11-23 (h8m2a): during a drag, pan, pinch, wheel or held key the picture already drawn is moved and scaled by a layer transform (the map drawn in a child view, `ADIFMapCanvas`, inside a view that sets its layer's transform in `updateLayer`, inside a frame that clips it), nothing drawn; when the gesture ends it is drawn once, sharp, byte for byte the picture drawn fresh; a step 0.1 to 4 ms where it was 20 to 720 ms. Found: moving or scaling a layer-backed view through a view's frame or bounds makes the commit rasterize it again, and a layer transform doesn't. The picture drawn as layers 2026-11-24 (h8m2b): ten, in `Panels/Map/MapLayerTable.h`'s order, each an AppKit view drawn again only when a change it shows marks it (the moved ones in the mover; hover and the chrome above the frame, so the legend, the scale bar and the information box stay put during a gesture); the ground a `CALayer` of the Map's own, drawn asynchronously over the view and a 256-point margin from a lattice point, so a pan uncovers drawn map, and with the terrain on a flat map the terrain is drawn once a zoom; by Night the moved layers are one bitmap. On a 100k log: hover 446 to 15 ms, the spots' tick 491 to 60, a setting 452 to 91, a pan's end with the terrain 464 to 348; the cost some 470 MB more footprint (the layers' backing stores) and a slower commit at the heaviest ends. Found: AppKit draws only the visible part of a layer-backed view (no margin from AppKit, nor from `preparedContentRect` outside a scroll view); drawing into a CPU bitmap costs ten to twenty times AppKit's way; a `CALayer` drawn asynchronously in its default format is AppKit's picture on screen byte for byte. The gestures since 2026-11-28 (h8m2c, the owner's hybrid of 2026-11-25): a layer's entry says how it follows a gesture (`Follows`). On a flat map the surface (ground, map, sky) is drawn for the view at each step, one drawing a display frame, the terrain from a cut of the relief never magnified past its pixels; the marks (lines, spot lines, markers, live, the selection) are moved by their mover, hidden past twice their scale and drawn at a zoom's pause. The globe is turned on the GPU (`Panels/Map/MapTurn.mm`: the region's picture, the view and a margin at 1.5 times its pixels, and the world's, Equirectangular, for the rim; a fragment shader, the orthographic projection's inverse, Catmull-Rom reads) wherever its pictures cover the view at a texel a device pixel or more (the region's alone within 60 degrees of the disc's middle), and drawn otherwise, the marks hidden; everything is drawn sharp at the end. The pictures are drawn in tiles of 512 texels while the Map is still, never during a gesture. The backdrop and the surface's mover are gone; the globe zooms out to 0.25. Steps of 13 to 18 ms on a flat map with the default layers and 0.4 to 2.9 ms turning the globe (10k to 50k); up to some 400 MB more while the globe shows. Found: the world's picture can't be the globe's own drawing (a border along a parallel drawn as a curve where the globe draws a chord; strokes thinned by the cosine of the latitude), whatever its density or filter; the relief's whole-image draw costs its conversion (180 ms) whatever part of it shows; a `CALayer` outside a window draws on the CPU whatever `drawsAsynchronously` says. Since 2026-11-30 (h8m2d, the owner's "slower and sharper steps" of 2026-11-28): the globe's region is made again during a gesture, where the turn is heading (`keepTurnAhead:`), in pieces between the run loop's events (`drawTurnPieces`: some 4 ms between a gesture's steps, 6 at rest, each piece sized by the last ones' time), from shapes thinned to half a texel and cut to each tile (`cutPieces`), and taken for the turn once it covers the view (`takeTurnAhead`; the rule, `turnCovers`, unchanged); the turn's Metal layer keeps three drawables (two left a step waiting a second for `nextDrawable`). Held arrow keys on the globe with the default layers turn 22 to 28 of 30 repeats at 0.25x to 1x (base52 1 to 15), a half-way-round drag at 1x 118 to 126 of 177 steps (12); no hold of the main thread past 50 ms while the 50k heavy log's pictures are made (base52 up to 1,323 ms); the heavy layers' region still takes 2 to 4 s, so their held keys are mostly drawn, sharp. The ground is hidden and its contents let go whenever it isn't the base map (`groundIsWhole`): the footprint 199 to 475 MB less. Built, measured and not merged, for the owner's eye (h8m2d): the parks' badges as images (the globe's commit slower). Night on the GPU (the owner's B, 2026-11-30), merged as h8m2e (2026-12-02): the layers by Night are the day's, recoloured by one Core Image chain (sRGB's tone curve, the Night matrix, back to linear, the screen's primaries) as `contentFilters` on the picture's frame (the globe's turn's too: its shader no longer recolours, Night applied once), hover's and the chrome's views; Export PNG, Copy Map and pictures through a parent recoloured by the same filters through a `CIContext`; the CPU's per-pixel loop gone; a flat map's steps by Night 81 to 99% faster, the memory by Night as by day. The terrain kept converted (h8m2f, 2026-12-05, the owner's "try the terrain greyscale images" of 2026-12-02): the full relief image's shadows and light are kept as grey images (64 MB, the tables applied once; made the first time the screen draws the terrain, their mapped bytes given back to the system when it is turned off) and drawn for the screen wherever Core Animation enlarges the terrain (a flat map from about 3x in on a Retina screen). Where the screen shrinks it, and wherever CoreGraphics draws it itself (a picture through a parent, Export, the globe's turn's tiles), the indexed images are drawn, as before. Found: Core Animation puts a grey or RGB image on the GPU as it is and has CoreGraphics expand and resample an indexed one on the CPU; enlarged the two give the same pixels, shrunk they differ by up to 33 levels whatever the colour space, so h8m2d's 15 levels were the shrinking, not the colour space; drawn through a parent the kept images were a level or two apart in an edge row (not found). Every picture at rest and every end is base61's, on the screen and through a parent; a heavy flat map's ends at 4x 180 to 210 ms to 20 to 80 (10k), 180 to 225 to 26 to 174 (50k); the drag's longest step 190 to 193 to 31 to 35 (10k). `cmdMap()` in parts and the helpers' linkage done 2026-12-06 (h8m3a). The sidebar's layers a table too, done 2026-12-07 (h8m3b): a new layer is its type and one entry (`mapLayers()`); the panes' `NSSplitViewController` decided against for now (it changes what the user sees: K3, the owner's choice first) |
| G6 | Tool-window filter | `setFilter:` rebuilds on each keystroke (`ToolWindow.mm:684-690`); `rebuildSelecting:` scans every cell (`ToolWindow.mm:697-720`); `containsNoCase` case-folds on every comparison (`ToolWindow.mm:176-185`); `reloadData` on each rebuild | Cost per keystroke grows with rows times columns times text length | A search key per row; a debounced field; row updates (`reloadDataForRowIndexes:columnIndexes:`, 10.6) or a diffable data source (11.0) (I, K) |
| G7 | Settings in the toolbar | A `Settings...` button in the Map header (`Map.mm:7834`); the one in the sidebar's Spots section (`Map.mm:3891`) is in the window body | HIG Settings: "Avoid adding settings buttons to a window's toolbar" | Keep Settings in the menus; remove it from the header (J). Done (K2, 2026-12-10): the Settings button is gone; Map Display... is in the Map's More |
| G8 | Theme drift | 24 numeric font sizes, two of them 9 points (`MapLayers.mm:1443`, `:1782`; HIG Typography gives macOS a 10-point minimum); 15 `colorWith…Red` calls; the `kADIFMargin` alias (`ToolWindow.mm:278`) 18 uses, `theme::kMargin` 2 | Some text and colours miss the tokens and the checks | Tokens for the remaining sizes and colours (I, J). **Done outside the Map (J5, 2026-12-05):** text-style tokens from `preferredFontForTextStyle:`, every literal size outside the Map on one (checked, `Appearances.type`); the separator, the inset card's colours, the lifted card's shadow and the Static Map's as tokens; one hex helper, `theme::srgb`; Operating Aids' text sizes on the text styles (Small 11, Medium 13, Large 17; the owner's answer of 2026-12-05). The Map's sizes and colours are h8m3's and K2's; Clocks' smallest label stays 9 points, below HIG's 10, the owner's choice (2026-12-05) |
| G9 | Toolbars | No `NSToolbar`. `map.toolbar` builds six clusters (`Map.mm`); `ADIFFlowView` wraps instead of overflowing | HIG: "aim for a maximum of three" groups; standard toolbars take the macOS 26 glass, custom ones do not | `NSToolbar`, three groups, overflow by `visibilityPriority` (J, K; decision 7). Done for the console (K1) and the Map (K2, 2026-12-10: three groups, More, customisable, the frame's row following it); the tracking separator draws nothing without full-size content and moves the centred items (K3a's probe, 2026-12-11), so it comes with the full-height sidebar's preview or not at all |
| G10 | Shortcut | ⌘G is Next Opportunity and ⇧⌘G the previous one (`Map.mm:8298`) | HIG Keyboards: Command-G is "Find the next occurrence of the selection" | A non-standard key (J; decision 10). **Done (J7, 2026-12-13):** ⌥⌘G and ⌥⇧⌘G; the list's rows ⌥⌘] and ⌥⌘[ (⌘[ and ⌘] are Nextpad++'s indent); ⌥⌘F, ⌥⌘T and ⌥⌘K added; ⌘L, ⌘D, ⌘↩ kept. The keys are `MapCommands.mm`'s `kKeys`, shown in the menu bar; a key whose command can't run beeps in the Map rather than reaching the document behind |
| G11 | Menu enablement | Titles and enablement set in `menuNeedsUpdate:` (`Panels.mm:66`, `Workspace.mm:434`, `:1755`, `Map.mm:144`, `ToolWindow.mm:1111`, `Clocks.mm:1104`, `RecordPanel.mm:368`). `validateMenuItem:` appears once (`Accordion.mm:299`) | A disabled command can still run from its shortcut until its menu next opens | Validate in the controllers and test key equivalents (J). **Done for the plugin's own menus (J4a, 2026-12-02):** the Panels menu, Console Layout Options and the frames' menus validated, a key equivalent checked to run only while enabled; Nextpad++'s own items for the plugin's commands are its, never sent to the plugin's validation (Nextpad++ 1.1.3) |
| G12 | Accessibility | The map view exposes an `accessibilityValue` and custom actions (`MapView.mm:336`, `:1844`); its markers and legend are not elements. The console posts nothing to VoiceOver when its frames change | VoiceOver users may miss what only the map shows, or a rebuilt console (HIG VoiceOver: "Inform VoiceOver when visible content or layout changes occur") | The legend and selection as `NSAccessibilityElement`s (10.10); a custom rotor (10.13); a layout-changed notification after a rebuild (J). **The console's part done (J4a, 2026-12-02):** the layout-changed notification once a rebuild, frames as groups named by their panels, header controls 20 × 20. **The map's slots since h8m3b (2026-12-07):** each layer's `title` and `about`, each legend row's layer (`ADIFLegendRow::layer`), each hit test part's layer (`hitOrder()`); the elements are J7's: an `NSAccessibilityElement` (10.10) per shown layer's legend section, its rows its children (the switchable ones with the press the custom actions have now), one for the selection, and an `NSAccessibilityCustomRotor` (10.13) over the spots. **Done (J7, 2026-12-13):** `Panels/Map/MapAccessibility.mm`, as the slots planned, with what is under a point named by its layer. The view keeps every element it gives out: `NSAccessibilityElement.h` says the vendor must own them, and a rotor's item result holds its element weakly |
| G13 | Layout schema | `read` rejects any version other than 1 (`adif_layout.cpp:641-642`) | The next version bump drops every saved layout | A v1-to-v2 migration before any bump; unknown versions kept as raw text (H12, 2026-11-19; decision 11). Done 2026-11-22 (h12b): reading goes by the version (`adif::layout::Versions`, the current one and the migrations up to it, tested with a version 2 made only in the tests); a text of another version reads as nothing and is kept as it is by every save of the four layout keys; version 1 still written byte for byte as before |
| G14 | Presets | Legacy presets refer to panels by position, `P(0)` to `P(4)` with an `items` array (`adif_layout.cpp:237`, `legacyPresets`) | Reordering the array moves panels in a preset silently | Name the panels by id (I) |
| G15 | Frame sizing comment | **Resolved.** The frame is a scroll view (`ADIFDockBody` in an `NSScrollView`, `Workspace.mm:305-323`), so the comment that content scrolls rather than hides is true; `rebuild` grows the window first | — | — |
| G16 | Test coverage | No per-command invariant in the harness. Night Mode is checked by behaviour; appearance snapshots need `ADIFLINT_SNAPSHOT_DIR` and cover the dark appearance (`tests/harness/Fixture/Snapshots.mm`) | Controller, frame and menu regressions go uncaught; light and Increase Contrast unchecked | The invariant loop over the panel table (H9, 2026-11-19) and an appearance matrix (I). Done for the invariant 2026-11-21 (`PanelTable.commands`: every route, every panel, every place; no known exception); the appearance matrix done 2026-12-05 (J5, `Looks.matrix`: light, dark and Night Mode, Increase Contrast when it is on) |
| G17 | Threading contract | `ADIFPanelShownChanged` keeps a static flag (`ToolWindow.mm:106-113`). Spot state is confined to the main queue (`Spots.mm:494`, `:771`; `Network.mm:88` `later()`) | Correct today, but the rule isn't written down | "Main thread only" on the notifications and helpers, asserted in debug builds (H12, 2026-11-19). Done 2026-11-22 (h12b): the rule in CONTRIBUTING ("Threading"), a `Threading:` line in each header with work off the main thread, `ADIF_ASSERT_MAIN` (`Foundation/MainThread.h`) at the registry, every `ADIF…` post, the observers, the host's messages, timers, the panel table and the services, compiled out of Release; one bug found and fixed (the local database named its file on its queue) |
| G18 | Docking leaves constraints | `showItems:` activates a minimum width and height on the panel's own view each time it puts it in a frame (`Workspace.mm:410-414`); undocking removes the view but not those two. A program doing the same kept 2, 4 and 6 such constraints after one, two and three docks (2026-11-13) | An undocked window can't shrink below the console's least size for it; when a least size changes (the Map's 600 with its list, 460 without), the old one stays in force | Hold the two constraints in the frame and deactivate them when the content leaves, or set the least size on the frame's body (I; H8 removes the cause). Done 2026-11-14 (the frame holds the two and lets them go as the content leaves; checked in the containment mode and `OperatingConsole.mm`); measured 2026-11-21: 1, 5 and 20 moves of the Clocks, the Map and the Log Table leave every count the same |
| G19 | Window references | The console keeps the docked windows as unretained pointers (`valueWithNonretainedObject:`, `Workspace.mm:1501`) and posts `NSWindowWillCloseNotification` for windows that are not closing (`Workspace.mm:1468`, `:1532`) | A window freed while docked leaves a dangling pointer; observers of the system notification act on a window that stays | Weak references (`NSMapTable` with weak values); a notification of the plugin's own for "left the console" (I). Begun 2026-11-19 (containment wave 4): the console holds contained panels' hosts weakly, and tells one it closed it with `ADIFPanelClosedInConsoleNotification` (`PanelHost.h`) at the four places it posted a docked window's closing; those posts went 2026-11-20 (the clean-up), and the console holds no window |
| G20 | Settings' first open | All 12 pages are built when the window is first made; `selectCategory:` hides all but one (`SettingsPanel.mm:2206`) | A slow first open, growing with each page | Build a page when first shown (H3 with the page table; H12, 2026-11-19). Since 2026-11-18 the page table names each page's class, and the window makes all 12 at first open in the order they were always built (`pagesInBuildOrder()`, `SettingsWindow.mm`), which keeps the observers' order; Phase I makes each at first show and drops that list. Since 2026-11-22 search needs no page built (h11b: each page class's `+searchEntries` table), and each page is made when first needed, none at the open, its statuses read off the main thread (h12a: the first open 1,436 to 128 ms). Since 2026-11-28 (J1, base50) the window's content is an `NSSplitViewController`, its sidebar a source list of the page table's groups and pages, with one width of 720 points that no page widens, and the page shown last (`settingsPage`) the one made at the open. Since J2a (2026-11-28) a page a section panel made first is shown when it is chosen (it had stayed hidden, and Settings opened on an empty page) |
| G21 | Rebuild cost | `rebuild` forces layout up to three times over the console (`layoutSubtreeIfNeeded`, `Workspace.mm:2214`, `:2237`, `:2239`) and once more for each split that `defaultSizes` or `fitFrames` resizes, on each change | Lag on each drag or close with the Map in a frame (to measure) | Measure with `os_signpost`; lay out once (I) |
| G22 | Window frames | **Done (S1, 2026-12-13, base72)**: every window opens where it was left (10.2). Before: `Arrangement::windows` modelled and tested but never filled; only the console kept its frame (`setFrameAutosaveName`, `Workspace.mm:1272`); every other window centred when first made | Panels outside the console reopen centred after each launch (HIG Designing for macOS: "Let people resize, hide, show, and move your windows") | Record each panel window's frame in the arrangement (I). (J4b, 2026-12-02: Clocks, now a normal window, still opens centred after a launch: no autosave was added.) The owner's answer of 2026-12-08 (S1): every window's frame saved with the layouts in `ADIFLint.ini`, Reset, backups and layout switching covering it. What task windows need for it (`j6b-report.md` section 6): a stable id each, a map of their own beside `windows` (whose keys `shown()` reads as panels), restore and record in `makeHost` in place of `center`, and the families' choice |
| G23 | Undo | No layout change can be undone: drags, swaps, closes, splits, card moves (no `NSUndoManager` in `Workspace.mm`, `Map.mm` or `SettingsPanel.mm`) | HIG Drag and drop: "Prefer letting people undo a drag-and-drop operation" | The arrangement before each change kept for Undo (I; decision 17) |
| G24 | Menu routes | Focus Map, Save View and Copy Map are header buttons (`Map.mm:7944-7956`, `:8017`) with no menu item | Keyboard and VoiceOver users have no menu route (principle 5) | Menu items in the plugin's menu and the frame's ⋯ menu (J). Since K2 (2026-12-10) they are in the Map's More; **done (J7, 2026-12-13)** in the menu bar's Interactive Map submenu and the frame's ⋯ menu |
| G25 | Vocabulary | One concept, several names (10.1): the Operating Console is `workspace`, `loggingLayout` and "layout"; Sync Activity is `monitor`; QSO Details is `QsoInfo`; the Static Map is `ContactMap`; `mapkit` is a module of the plugin | A reader can't get from the interface to the code by its name | The renames of 10.1, stored ids unchanged (H6; decision 14). Done 2026-11-16 (H6) and 2026-11-23 (H6b, by a script that can be run again): the Map's look `ADIFMapLook`, `kStaticMap`, `kMapAppearance`, `ADIFEnrichLogWindow`, `ADIFAidsDocument`, "Style Options" and "contact map" out of the comments, 50 view identifiers in lower case (none stored); kept so by `layer_check`'s vocabulary check (10.7) |
| G26 | Surface types | Windows made seven ways (10.2). "Panel" is an `NSPanel` subclass (`ADIFDockPanel`), five `NSObject` controllers (`ADIFSettingsPanel`, `ADIFNewQsoPanel`, `ADIFRecordPanel`, `ADIFEnrichPanel`, `ADIFQsoFieldsPanel`), a view (`ADIFMapPanel`) and a menu delegate (`ADIFPanelsMenu`). `ADIFToolWindow` is both a task window and two operating panels | The same kind of surface behaves differently by how it was made; a new one copies whichever it finds first | One type per kind (H3, H8; decisions 15, 16). Since 2026-11-23 (H6b): `ADIFEnrichPanel` is `ADIFEnrichLogWindow` (a task window) and `ADIFAidsPage` `ADIFAidsDocument`; `ADIFMapPanel` is `ADIFFloatingControlsView` since 2026-12-06 (h8m3a); the host classes private in H6c. 2026-11-23 (H6c): `ADIFHostPanel` and `ADIFHostWindow` private to the window host; `makeHost` makes each kind (`Window`, `Panel`, `FloatingPanel`), callers hold `NSWindow<ADIFWindowHost>`. Since J6 (2026-12-09) every task window, Enrich and QSO Fields included, comes from `makeHost`; the Record panel's `NSPanel` (`RecordPanelGlue.mm`) is the last window made outside it |
| G27 | Shared components | Three wrapping rows (`ADIFButtonRow`, `ADIFWrapRow`, `ADIFFlowView`); two card systems (`ADIFAccordion`, `ADIFSettingsCard`), each with its own drag-to-reorder and chevron (`Accordion.h`; `SettingsPanel.mm:3142`, `:6149`); 22 control factories in six files | A fix or a HIG change made in one copy misses the others | One of each in `UI/` (H4). Done: one wrapping row and the factories (H4a), one card family and reorder engine (H4b), and the gap look's drag source with its drag glue in `UI/Cards` (2026-11-18) |
| G28 | Timer patterns | Timers made four ways: a block with a weak reference, a target that retains its panel (`NewQsoPanel.mm:953`), scheduled in the default mode or added in the common modes. Two 1-second UTC clocks: the console's status bar, not aligned to the second (`Workspace.mm:1416`), and the Clocks panel, aligned (`Clocks.mm:638-641`) | The two clocks can show different seconds; each timer is a wakeup | `ui::every` and one shared tick on the second (H4, I) |
| G29 | Layering | `ToolWindow.h` (37 importers) mixes string conversion, control factories, a wrapping row, the panel-shown notification and the tool window; nine services import it for `ADIFString` and `ADIFStd`. `Night.mm` imports `Workspace.h`. `Monitor.mm` is a service and a panel | A change to a window header rebuilds the network code; a service can't be tested without AppKit's windows | `Strings.h`, `Dockable.h`, `Capture` apart from Sync Activity, and the layer check (H1, H7) |
| G30 | Content in hosts and the shell | `Workspace.mm` holds `ADIFContactMapView` (`:636`) and `ADIFQsoDetailsView` (`:884`). `ADIFLint.mm` holds the Settings window (`:3553`), the section panels (`:3612`), the Operating Aids page (`:2697`), New QSO's logic (`:1708`) and the editor's lint and hover | The host and the shell change with every panel; a panel's code is in three files | Each panel's content in its own folder (H3) |
| G31 | File size | Map.mm 8,828 lines, SettingsPanel.mm 7,299, ADIFLint.mm 4,664, LogTools.mm 3,435: 44% of the plugin in four files, each holding many surfaces | Hard to find, review and change; merge conflicts | Split along their section comments (H5) |
| G32 | Writing to the log | `adifhost::apply` applies byte-position edits and checks the log again (`ADIFLint.mm:618-622`), with no check that the log is still the version the edits were worked out from. ltfix guarded the Log Table's path itself; Remove FIELD from Every Record and Bulk Edit just after a change are the same family (WINDOWING_SPIKE.md, Follow-ups). Found 2026-11-19 | An edit lands in the wrong record or field; every new writer inherits it | `apply` takes the version its edits were made against and refuses a stale write; the two bugs fixed on it (H10). Done 2026-11-21 (h10): `adifhost::Version`; `apply` and `applyEdits` checked and `[[nodiscard]]`; `writeEdits` the only Scintilla write, kept so by `layer_check`; every writer in one of three classes (WINDOWING_SPIKE.md, the Log) |
| G33 | Settings | No declaration of the settings: at least 127 keys read by name where they are used (`setting("…")`), each default written at the read; `mapPaths` and its default in five files (`Map.mm:161`, `MapWindow.mm:215`, `Workflows.mm:99`, `OperatingStyles.mm:232`, `MapDisplayPage.mm:84`); the styles' key lists by hand (`Workflows.mm:28`). Found 2026-11-19 | Defaults drift apart; each feature repeats change notifications, Reset and key lists | A settings registry: each key declared once, read and written through it, one change notification (H11). The registry done 2026-11-21 (h11a): 305 declarations in `src/core/adif_settings.h`, every read and write through them, `layer_check` failing on a key's text anywhere else; the notification, Reset, search and the styles' lists done 2026-11-22 (h11b): one `ADIFSettingChangedNotification` naming the declarations changed (seven per-feature notifications retired), changes made together in a `settings::Batch` told once, each Reset's keys named in their declarations (`Spec::groups`), search from each page class's table (`+searchEntries`) with no page built, `layer_check` failing on a hand list of keys or another settings notification |
| G34 | The Map's drawing | One `drawRect` (`MapView.mm:1103`) draws every layer; any change marks the whole view; the layers are a fixed enum (`MapView.h:52`) with per-layer arrays, and one layer is named in 8 files. Found 2026-11-19 | A new layer touches many files; hover and live spots redraw everything; the layers can't be VoiceOver elements one by one | Each layer a type with its data, cached drawing, hit testing, legend entry and accessibility (H8m; with G5 and G12). Done 2026-12-07 (h8m3b): a layer is its type and one entry (`mapLayers()`), its drawing cached since h8m2b (2026-11-24); its VoiceOver elements are J7's. The Proof's layer (mapqso, base73, 2026-12-15), the contact in New QSO, took its type and entry, and eight findings beyond them, each recorded with what would have saved it (10.6) |
| G35 | The test suite | Never green: two `host_harness` checks always fail (one reads the owner's clipboard), `lang_check` always fails on 39 stale keys, two checks depend on timing. `host_harness.mm` is 13,294 lines, nearly all one `main()` (1,165 checks); each GUI mode runs about 7 minutes. Found 2026-11-19 | A red suite hides real regressions; every feature's tests go into one function | The baseline green; the harness a file per surface over a shared fixture, runnable alone (H9). Done: green from 2026-11-20, split 2026-11-21 (`tests/harness/`, each surface runnable alone) |

Strengths to keep: the arrangement model and its tests (`testLayouts`); HTTP completions hopped to the
main queue in one place (`Network.mm` `later()`); coalesced panel-shown notifications; the
`detachesHiddenViews` setting in place for stacks that hide panes (38 occurrences); a per-panel least
size that the harness checks; a menu route to every frame action; the Clocks panel's timer, aligned to
the second and running in every mode; the dockable windows hosted with no call of their own; the four
large files already divided by section comments.

## Apple guidelines checklist (HIG, read 2026-11-09 and 2026-11-13)

Each row is a guideline from the HIG page named, its status in ADIF Lint, and the action. Quotes were
read from Apple's documentation JSON for each page; those added on 2026-11-13 came through an
extraction step, so spot-check apostrophes and dashes before reusing them.

| Guideline (HIG page) | Status in ADIF Lint | Action |
|---|---|---|
| Use a window for familiar tasks; avoid opening new windows by default (Windows) | Holds for typing-heavy panels; tables and forms are floating tool windows | Keep; record each window's reason (G6). Since J6 (2026-12-09) task windows are normal windows |
| "Make sure custom windows use the system-defined appearances" (Windows) | Holds, Night Mode aside | Decision 9 |
| Panels like Colors or Fonts "become the key window only when people click the window's title bar or a component that requires keyboard input" (Windows) | Done (J4b, 2026-12-02): every operating panel that is an `NSPanel` (Static Map, QSO Details, “Elmer” Operating Aids); Clocks is a normal window (D14) | Task windows are normal windows since J6 (2026-12-09); the Record panel is still a floating panel (G26) |
| Avoid critical actions in a bottom bar (Windows) | The Map's footer and the console's status bar show status only | Holds |
| "Let people resize, hide, show, and move your windows" (Designing for macOS) | Done (S1, 2026-12-13): every window reopens where it was left | G22 |
| "Prefer simple adjustment controls in a panel" (Panels) | Clocks is a normal window since J4b (D14) (Map Appearance fitted, until decision 8 made it a Settings page); 23 tool windows are floating panels | Audit which should be task windows (G26). Done (J6, 2026-12-09): all 37 task windows are normal windows, their options an aligned form |
| Name a panel in menus without the word "panel" (Panels) | "Show Interactive Map" and so on | Holds |
| A HUD must not obscure the content it adjusts (Panels) | The map's zoom bar, legend and cards float over the map | Audit with the legend and card work (decision 12) |
| "Provide multiple ways to reveal hidden panes" (Split views) | Pane buttons, Focus Map and the Panels menu | Holds |
| Keep a divider visible when a pane gets small (Split views) | Least sizes for the map and its list | Holds |
| "Avoid hiding the sidebar by default" (Sidebars) | The Map sidebar shows unless hidden (`paneShown`) | Holds |
| "In general, aim for a maximum of three" toolbar groups (Toolbars) | Six groups; the toolbar wraps | G9 |
| "Avoid adding settings buttons to a window's toolbar" (Settings) | The Map header has one (Settings...); and the Map Display... button (it was Map Appearance...), which opens Settings at Map Display (decision 8) | G7 for Settings... (gone since K2, 2026-12-10; Map Display... is in More); the Appearance button stays by decision 8: it opens the settings of what is in view, from beside it, in place of the panel it opened before, and Settings… → Map Display is its menu route (the lead's note, 2026-11-19) |
| "Use switches, checkboxes, and radio buttons in the window body, not the window frame" (Toggles) | None in a toolbar | Holds |
| "Within a grouped form, consider using a mini switch" (Toggles) | Every Settings switch is mini, checked by the harness | Holds |
| "Use a checkbox instead of a switch if you need to present a hierarchy of settings" (Toggles) | Not checked: cards whose header switch governs the settings under it | Audit the cards |
| Disclosure triangles point inward when hidden and down when shown; "Provide a descriptive label" (Disclosure controls) | `ADIFAccordionHeader` holds (`Accordion.h:1-15`); Settings' cards have a second chevron (`SettingsPanel.mm:6149`) | One card family (G27) |
| "Avoid changing focus without people's interaction" (Focus and selection) | A style keeps the field being typed in | Holds |
| "Offer alternative ways to accomplish drag-and-drop actions" (Drag and drop) | Frame actions menu; cards' menus, Option-Up and Option-Down | Holds |
| "Prefer letting people undo a drag-and-drop operation" (Drag and drop) | Not possible | G23 |
| "Place undo and redo commands in the Edit menu" (Undo and redo) | Nextpad++ owns the Edit menu | Decision 17 |
| macOS default text 13 points, minimum 10 (Typography) | Two 9-point fonts | G8 |
| "Make motion optional" (Motion) | Reduce Motion honoured where read (three files) | One accessor (10.5) |
| "Show people when a command can't be carried out and help them understand why" (Feedback) | Tool windows' status lines; menu items not validated | G11 |
| "Always make context menu items available in the main interface, too"; "Hide unavailable menu items, don't dim them" (Context menus) | Not checked | Audit the Map's and the tables' context menus |
| "Avoid putting all of a view's actions in one pull-down button" (Pull-down buttons) | The frame's ⋯ menu holds every frame action; Close has its own button | Done (J4a, 2026-12-02): the header's context menu is the ⋯ menu, one builder. Also offer the frame's actions on its header's context menu |
| "Make useful label text selectable" (Labels) | Not checked | QSO Details' and the selected panel's calls, grids and references selectable |
| "Ensure that each show/hide item title reflects the current state of the corresponding view" (The menu bar) | Show and Hide titles in the Panels menu | Holds; add validation (G11) |
| "Consider including menu items for showing and hiding panels" (The menu bar, Window menu) | Nextpad++ owns the Window menu; the plugin's Panels submenu is the route | Holds within the plugin's menu |
| Avoid a pop-up button to switch tabs; at most six tabs (Tab views) | The frame header uses a popup for one panel and tabs for several | Audit the header popup |
| "Show one popover at a time" (Popovers); no cascades; save work on automatic close | 8 of 9 popovers are transient | Check the application-defined one |
| Use a panel instead of a sheet when people repeat input (Sheets) | Add Account and Add Application sheets are one-off forms | Holds |
| "Restore the most recently viewed pane" (Settings) | Kept only while the window lives | Done 2026-11-28 (J1): `settingsPage`, read when Settings is made |
| "Update the window's title to reflect the currently visible pane" (Settings) | Always "ADIF Lint Settings" | Done 2026-11-28 (J1): the title names the page; the Window menu keeps "ADIF Lint Settings" |
| "Dim a settings window's minimize and maximize buttons" (Settings) | Minimisable and resizable (`ADIFLint.mm:3557`) | Done 2026-11-28 (J1): no minimise, zoom dimmed, no full screen; resizable for long pages, the reason in a comment |
| Command-Comma opens settings (Settings, Keyboards) | Nextpad++ owns ⌘, | The plugin's Settings stays in its menu |
| "Don't repurpose standard keyboard shortcuts" (Keyboards) | Holds since J7 (2026-12-13): Next Opportunity is ⌥⌘G, the list's rows ⌥⌘] and ⌥⌘[ | G10 (done) |
| No more than two or three controls side by side (Layout) | The Map toolbar has many in a row | With G9. Since K2 (2026-12-10): three groups, the rest in More |
| Alternating row colours and descriptive column headings (Lists and tables) | `usesAlternatingRowBackgroundColors` (`ToolWindow.mm:499`) | Holds |
| Placeholder text; scope menus to filter (Search fields) | Placeholders; a find field in the header | A scope menu on the Log Table filter (G6) |
| Use system colours; test light, dark and Increase Contrast (Color, Dark Mode) | Semantic tokens for most colours; 15 hard-coded | G8, G16 |
| "Avoid offering an app-specific appearance setting" (Dark Mode) | Night Mode is an app setting by design | Decision 9 |
| "Avoid relying solely on different colors to communicate state" (Toggles) | Status marks carry a symbol as well as a colour (`interestSymbol`) | Holds; keep under Night Mode's red |
| Hit regions of at least 44 by 44 points (Buttons) | Small toolbar and frame buttons (16-point frame controls) | Measure and adjust |
| Let people choose full screen (Going full screen) | The console allows it (`FullScreenPrimary`) | Check the Map window. Since J6 (2026-12-09): the console and the Map's own window go full screen themselves; every other window the host makes (task windows, Clocks, the panels' own windows) is shown beside a full-screen window (`FullScreenAuxiliary`); Settings never. By hand still (`j6b-report.md` section 7) |
| Avoid alerts for information or undoable actions (Alerts) | Not checked | Audit the alert calls. J6 (2026-12-09): Save Log As's refusal is a call tip; Offline Mode is said in a task window's status line where it has one |
| Labels for custom elements; "Inform VoiceOver when visible content or layout changes occur" (VoiceOver) | Labels on frame controls; since J4a (2026-12-02) a layout change posted once a rebuild, naming the frames changed; since J7 (2026-12-13) the map's legend, selection, points and spots | G12 (done) |
| "Cluster overlapping points of interest"; contrast between custom controls and the map (Maps) | Not checked here | With decision 12 |
| No Liquid Glass in the content layer (Materials) | Not adopted | K |

## Native framework opportunities

Each row is an API the work could use. "Verified" means the availability was read from Apple's
documentation JSON on the date given; the rest need checking before use.

| Opportunity | Where it helps | API and availability | Gap |
|---|---|---|---|
| `NSViewController` containment and `contentViewController` | One content type for both hosts: docking moves a view controller, not a window's content view | 10.10 (verified 2026-11-13) | G2, G18, G26 |
| `NSToolbar`, `NSToolbarItemGroup`, `NSTrackingSeparatorToolbarItem`, `NSSearchToolbarItem`, `NSMenuToolbarItem`, `visibilityPriority`, `NSWindow.toolbarStyle` | Console and Map windows: groups, overflow to a More menu in a set order, customisation, VoiceOver, the macOS 26 glass. Adopted: the console (K1) and the Map (K2, 2026-12-10; customisable and autosaved, `toolbarImmovableItemIdentifiers:` 13.0 and the `itemIdentifiers` setter 15.0 not used; macOS 27.2 SDK headers, read 2026-12-08) | Group 10.5, `selectionMode` 10.15, separator 11.0, search item 11.0, menu item 10.15, `toolbarStyle` 11.0 (verified 2026-11-13); `centeredItemIdentifiers` 13.0 only | G9 |
| `NSSplitViewController` with sidebar and inspector items | The Map's sidebar, list and selected panel; Settings' sidebar and page (done 2026-11-28, J1); the Map's panes with plain items (done 2026-12-13, K3a) | Controller 10.10; inspector 11.0; `allowsFullHeightLayout` 11.0; `toggleInspector:` 14.0 (verified 2026-11-13) | G9 |
| `NSWindow.occlusionState`, its notification | Pause clocks, beacons, the Night sweep and redraws for hidden or covered panels | 10.9 (verified 2026-11-13) | G4 |
| `NSTimer.tolerance` | Every repeating timer, at least 10% of its interval (Energy Efficiency Guide, archived, updated 2016-09-13) | 10.9 (verified 2026-11-13) | G4, G28 |
| `NSBackgroundActivityScheduler` | LocalDB's hourly backup, the space-weather fetch, the weekly ADIF check, the LoTW users list (the first and third done, K5, 2026-12-02): work of "10 minutes or more" that the system times for energy and heat; it acts for the whole Nextpad++ process | 10.10 (verified 2026-11-13) | G28 |
| A colour matrix as the view's `contentFilters` | The Map's Night palette on the GPU, as the window tint already is | `contentFilters` 10.5 (verified 2026-11-13); `CIColorMatrix` 10.4 (archived reference) | G5 |
| `wantsUpdateLayer`, `layerContentsRedrawPolicy`, layers of their own | The Map's base layers drawn once and cached; hover and selection on a layer above | 10.8, 10.6 (verified 2026-11-13) | G5 |
| `NSCache` | Cached map layer images and the tool tables' search keys, evicted under memory pressure | 10.6 (verified 2026-11-13) | G5, G6 |
| `NSTableViewDiffableDataSource`; `reloadDataForRowIndexes:columnIndexes:` | The records table: update only the rows that changed | 11.0; 10.6 (verified 2026-11-13) | G6 |
| `NSSearchField` `searchMenuTemplate`, `sendsSearchStringImmediately` off with a debounce | The Log Table and Spots filters, with a scope menu | `searchMenuTemplate` 10.10 (verified 2026-11-09) | G6 |
| `NSFont preferredFontForTextStyle:options:` | Type tokens as text styles; macOS has no Dynamic Type, so the gain is the system's sizes, not scaling | 11.0 (verified 2026-11-13) | G8 |
| `NSColor colorWithName:dynamicProvider:`; `performAsCurrentDrawingAppearance:` | Style colours and palettes that follow the appearance, also when taken as a `CGColor` while drawing | 10.15; 11.0 (verified 2026-11-13) | G8 |
| `NSApplication.effectiveAppearance` observed | One observer of the system appearance for the UI kit | 10.14, key-value observable (AppKit release notes for 10.14) | G8 |
| `NSWorkspace` accessibility options and their notification | Reduce Motion, Increase Contrast and Reduce Transparency read once; the notification comes only on `NSWorkspace`'s own notification centre (as `Map.mm:7483` already does) | 10.10; Reduce Motion 10.12 (verified 2026-11-13) | 10.5 |
| `NSAccessibilityElement`, `NSAccessibilityCustomRotor` | The map's legend and selection as elements; a rotor over the spots (done 2026-12-13, J7) | 10.10; 10.13 (verified 2026-11-13, 2026-11-09; the item result's `targetElement` weak, the SDK's header, 2026-12-13) | G12 |
| `NSUndoManager` | Undo for arrangement changes | Long-standing; not re-verified | G23 |
| `os_signpost` | Intervals for the rebuild, the Map's draw, a filter keystroke and Settings' first open, in Instruments' os_signpost instrument | 10.14 (verified 2026-11-13); `OSSignposter` is Swift only | I |
| `NSView displayLinkWithTarget:selector:` | The cards' drag-scroll (a 60 Hz timer, `Accordion.mm:877`) on macOS 14 and later | 14.0 (verified 2026-11-13) | G28 |
| `detachesHiddenViews` on `NSStackView` | Keep it on for every stack that hides panes (38 occurrences) | 10.11 (verified 2026-11-09) | Maintain |
| `NSTitlebarAccessoryViewController` | Settings' search field in the title bar, until J1 (2026-11-28) put it at the sidebar's top; no longer used | 10.10 (verified 2026-11-13) | — |
| `NSTableViewStyleSourceList`; `outlineView:isGroupItem:`, `typeSelectStringForTableColumn:` | Settings' sidebar: a source list of group rows and pages, with the arrow keys and type-select (J1) | 11.0; group rows and type-select 10.5 (verified 2026-11-25) | Done (J1) |
| `NSVisualEffectView`; `NSGlassEffectView` | Translucent overlays before macOS 26; floating map controls on 26, behind `@available(macOS 26.0, *)`, sparingly and not in the content layer | 10.10; 26.0, `effectIsInteractive` 27.0 (verified 2026-11-09) | K |
| `NSWindow.tabbingMode` | Settings disallows window tabs; the console's own tabs stay (frames hold panels, not windows) | 10.12 (verified 2026-11-13) | Maintain |
| Window restoration (`restorable`, `NSWindowRestoration`) | Probably unsuitable for a plugin the host loads late; the arrangement stays in settings | Not re-verified | Keep as is |

## Sources

Read 2026-10-31 (Apple pages from Apple's own documentation; quotes summarized by the research tool,
so spot-check exact wording):

- Apple HIG: [Windows](https://developer.apple.com/design/human-interface-guidelines/windows),
  [Panels](https://developer.apple.com/design/human-interface-guidelines/panels),
  [Split views](https://developer.apple.com/design/human-interface-guidelines/split-views),
  [Sidebars](https://developer.apple.com/design/human-interface-guidelines/sidebars),
  [Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars),
  [The menu bar](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar),
  [Menus](https://developer.apple.com/design/human-interface-guidelines/menus).
- AppKit: [NSSplitViewController](https://developer.apple.com/documentation/appkit/nssplitviewcontroller),
  [NSSplitViewItem](https://developer.apple.com/documentation/appkit/nssplitviewitem),
  [NSTrackingSeparatorToolbarItem](https://developer.apple.com/documentation/appkit/nstrackingseparatortoolbaritem),
  [NSToolbarItem identifiers](https://developer.apple.com/documentation/appkit/nstoolbaritem/identifier),
  [NSToolbarItemGroup selection mode](https://developer.apple.com/documentation/appkit/nstoolbaritemgroup/selectionmode-swift.enum),
  [NSToolbarItem validate](https://developer.apple.com/documentation/appkit/nstoolbaritem/validate()),
  [NSUserInterfaceValidations](https://developer.apple.com/documentation/appkit/nsuserinterfacevalidations),
  [validateMenuItem](https://developer.apple.com/documentation/appkit/nsmenuitemvalidation/validatemenuitem(_:)),
  [NSSplitView autosaveName](https://developer.apple.com/documentation/appkit/nssplitview/autosavename-swift.property),
  [NSWindowRestoration](https://developer.apple.com/documentation/appkit/nswindowrestoration),
  [hidesOnDeactivate](https://developer.apple.com/documentation/appkit/nswindow/hidesondeactivate);
  [UI Validation guide](https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/UIValidation/Articles/ValidatingObjects.html)
  (archived, 2007: concepts only).
- Qt 6: [QMainWindow](https://doc.qt.io/qt-6/qmainwindow.html) (`saveState`, `restoreState`),
  [QDockWidget](https://doc.qt.io/qt-6/qdockwidget.html) (`toggleViewAction`).
- VS Code: [Custom layout](https://code.visualstudio.com/docs/configure/custom-layout),
  [UX guidelines](https://code.visualstudio.com/api/ux-guidelines/overview),
  [When-clause contexts](https://code.visualstudio.com/api/references/when-clause-contexts).
- JetBrains: [Tool windows](https://www.jetbrains.com/help/idea/tool-windows.html),
  [Tool window layouts](https://www.jetbrains.com/help/idea/tool-window-layouts.html).
- Eclipse: [Perspectives](https://help.eclipse.org/latest/topic/org.eclipse.platform.doc.user/concepts/concepts-4.htm).

Re-read 2026-11-09:

- Apple HIG, read as text from Apple's documentation JSON
  (`developer.apple.com/tutorials/data/design/human-interface-guidelines/<page>.json`): Windows,
  Panels, Split views, Sidebars, Toolbars, The menu bar, Menus, Layout, Color, Dark Mode,
  Accessibility, Keyboards, Materials (Liquid Glass), Tab views, Popovers, Sheets, Settings, Lists and
  tables, Search fields, Going full screen, Segmented controls, Buttons, Alerts. The HTML pages are
  scripts and return no text to a plain request, so the JSON is the source.
- Apple API availability, from `developer.apple.com/tutorials/data/documentation/<path>.json`, and
  Context7 (`/websites/developer_apple_appkit`): as marked "verified 2026-11-09" above.

Read 2026-11-13:

- Apple HIG JSON, the same way: Toggles, Disclosure controls, Focus and selection, Drag and drop, Undo
  and redo, Typography (its guidance and platform sections), Motion, Loading, Feedback, Context menus,
  VoiceOver, Pop-up buttons, Pull-down buttons, Outline views, Text fields, Labels, Maps, Designing for
  macOS (change log 2026-10-28), Popovers; Windows, The menu bar and Settings for their macOS sections.
  The quotes used since 2026-10-31 were re-checked: all are current, with two corrections made above.
  The "reflects the current state" wording is now on The menu bar's View menu section, not on Menus,
  which says "Consider using a changeable label that describes an item's current state". The Command-G
  row reads in full "Find the next occurrence of the selection".
- Apple API JSON (`metadata.platforms`): every availability marked "verified 2026-11-13", among them
  `NSView.layerUsesCoreImageFilters` and `contentFilters`, `CALayer.filters`, `NSTimer.tolerance`,
  `NSBackgroundActivityScheduler`, `NSWindow.toolbarStyle`, `NSToolbar.centeredItemIdentifiers`,
  `NSSplitViewItem` and `toggleInspector:`, `NSTitlebarAccessoryViewController`, `NSFont` text
  styles, `NSColor` dynamic colours, `NSView` display links, `NSTableViewDiffableDataSource`,
  `NSWorkspace` accessibility options, `NSAccessibilityElement`, `os_signpost`, `NSViewController
  addChildViewController:`, `NSWindow.contentViewController` and `NSCache`. The AppKit release notes
  for macOS 10.14, for the appearance being key-value observable.
- Apple's archived Energy Efficiency Guide for Mac Apps (updated 2016-09-13): timer tolerance, App
  Nap, work when visible. Concepts and the 10% tolerance figure only.
- The local library (booklib) has no HIG, AppKit, Qt dock widget or IDE layout material (checked
  2026-10-31 and 2026-11-13).
- The code: the counts and line references in "Where we are", section 10 and "Gaps and issues" come
  from a grep and read pass on 2026-11-13 over `src/plugin`, `src/core`, `tests` and
  `CMakeLists.txt`. G18 was confirmed with a standalone AppKit program on macOS (Darwin 27.2) the same
  day.
