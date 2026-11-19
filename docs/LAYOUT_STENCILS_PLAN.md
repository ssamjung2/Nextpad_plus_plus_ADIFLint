# Layout Stencils Plan

Status: **second proposal** (2026-11-18). Nothing here is built and no code was changed. It builds on
[WINDOWING_ARCHITECTURE.md](WINDOWING_ARCHITECTURE.md) (the arrangement, section 3; styles as profiles,
section 5) and is sequenced around [WINDOWING_SPIKE.md](WINDOWING_SPIKE.md), which has paused feature
work. The decisions at the end are the owner's to confirm.

The first proposal (seven stencils sized by percentage shares: Quad, Rail, Field, Desk, Wide, Duo,
Stack) is withdrawn. The owner's review found most of them impractical for what the panels hold. This
version starts from the panels' contents and from how each operating style is worked, and arrives at
three stencils sized in points.

Owner's answers so far (2026-11-18): "4 to 8" counts ready-made layouts; Free Arrangement behind a
switch, agreed; the existing layouts are replaced or updated once the ready-made layouts are final.

How this was checked: the layout model (`src/core/adif_layout.{h,cpp}`), the panel table
(`src/plugin/PanelTable.mm`), the console (`src/plugin/Windowing/Console.mm`),
OPERATING_STYLES_PLAN.md and USER_GUIDE.md were read on 2026-11-18. Panel sizes were measured from the
user guide's screenshots (`docs/images`), not from a running build. The outside sources are listed at
the end. The suite was not run.

Mockups with each panel's real content at true size are on the canvas **ADIF Lint Layout Stencils** (a
private claude.ai artifact).

What each panel shows in its slot is in [PANEL_PRESENTATIONS.md](PANEL_PRESENTATIONS.md). It changes
some sizes used below: the proposed QSO form is shorter (about 450 points for everyday logging and 390
for an activation, against 510 and 690), and the Interactive Map in a console frame keeps one row of
bars, which gives the map about 70 points more height. Its last section lists every such change.

## Purpose

The Operating Console can hold any panel anywhere, so a console is easy to make and hard to make well.
A **stencil** is a pre-defined shape for the console: named **slots**, each with a job and a rule for
its size. Panels go into slots. Adding, closing or moving a panel never invents a new split. Every
multi-panel view uses one: Start Logging, Start Activation, Start Contest, the operating styles, and
any layout you make yourself.

## Today (verified 2026-11-18)

| Concern | Today | What it costs |
|---|---|---|
| Built-in layouts | 13 presets as whole split trees in `adif_layout.cpp`: nine legacy (panels by position, gap G14) and four for the styles | Each preset is its own tree; two of the nine are identical |
| Sizes | Shares (fractions) per split, saved as you drag; `fitFrames` grows a frame that is under its panel's least size | A form gets a fraction of the window whether or not its fields fit. On a large display it gets wider, which helps nothing |
| Least sizes | In the panel table: the Map 720 × 460, QSO 420 × 300, Log Table 380 × 240 and so on | They are floors that stop a frame collapsing, not sizes at which the panel works (see the next section) |
| Adding a panel | `showInConsole` puts it in a new frame at the end of the console's top row | A fifth panel becomes a full-height column that squeezes every other frame |
| Closing | The panel's place is kept by its neighbours (`Arrangement::closed`) | The place drifts once the neighbours move |

## What each panel holds, and the room it needs

Measured from the screenshots in `docs/images`, in points.

| Panel | Shape | Working room | When squeezed |
|---|---|---|---|
| QSO | A form, one 30-point row per field. Tall and narrow | 440 to 520 wide. High: about 240 + 30 a field: 510 with nine fields, 690 with an activation's fifteen | The lower fields scroll out of sight (the buttons stay in view) |
| QSO Details | A block of text | 340 to 420 wide, about 260 high | Its last section scrolls |
| Static Map | A picture, 4 : 3 | 380 × 285 | Shrinks evenly; fine to 240 × 200 |
| Operating Aids | A list of text with Copy buttons | 360 wide. 100 to 220 high for cues; 400 or more for a ragchew's scripts | One script shows at 160 |
| Clocks | A row of tiles | 100 high for one row of two | Tiles wrap |
| Log Table | A table. Wide | About 145 of filter, instructions and buttons, a 22 heading, 20 a row. 600 wide shows seven columns, 760 the usual nine | A 240-high frame shows three rows |
| Activations & Spots | A table. Wide | About 170 of filters, description and buttons, then 20 a row. Ten columns need about 900; 600 shows six | A 220-high frame shows one or two rows |
| Sync Activity | Option rows, then a table | About 200 of option rows, headline and status before the first row; about 830 wide | The table is off the bottom |
| Interactive Map | A whole application | Header and toolbars 150 to 210 (they wrap below about 1,400 wide), footer 24, a 320 sidebar, its own list and selected panes. About 900 × 600 with the sidebar hidden | At its least size, 720 × 460, about 250 points of map remain |

Three conclusions:

1. **Forms and text have a natural size.** More width does not help them; too little height breaks
   them. They should be sized in points, by their content.
2. **Maps and tables use all the room they get.** They should take what is left.
3. **Tables in small frames need to show rows, not controls.** BACKLOG.md already asks for this (Log
   Panel: hide the filter, buttons and instructions "so the panel can show just a table within a
   frame"; predefined column views "within a predefined layout"). The stencils depend on it.

## How each style is operated

From OPERATING_STYLES_PLAN.md, the user guide's walkthroughs, and how established loggers arrange the
same information.

| Style | Where the eyes and hands are | What the console needs |
|---|---|---|
| Contest | On the entry, for hours. N1MM Logger+ calls its Entry window "the nerve center" and returns focus to it; its Log window shows your earlier QSOs with a call as you type it; Check and the Bandmap sit against them. The styles plan: "stable spatial layout, minimal scanning", "keep the map compact" | The form, the duplicate and multiplier cue, and the newest rows of the log touching each other. Spots within reach. The Map out of the way |
| Chasing | Scanning, then a short burst at the form: needed spots, then where, why and how fresh, tune, log, next. DXLab's DXing guide starts with chasing spots of needed stations and reading propagation; GridTracker's roster has a Wanted column and centres its map on a click. The styles plan: "goal visibility, explainable prioritization" | The Map and a ranked list as the main surface. The form in sight but used for seconds. The reason and the bearing between the two |
| Social | On the person, for a long time: who they are, what was said last time, notes as you go. The styles plan: "recognition, context, warmth", "make notes and operator context prominent". Users of other loggers ask for a larger notes box during long QSOs | QSO Details and Operating Aids large and beside the form. A map is ambience |
| Portable | On the form and the count, outdoors, often off-grid. POTA requires only the call, date, time, band and mode. Field loggers ship park data for offline use and are built for small screens first. The styles plan: "simplicity, reliability, visibility" | Few, large frames. The form at full height. The Static Map, which needs no connection. Spots only when connected |
| Digital modes | On WSJT-X; the QSOs arrive by themselves through Sync Activity | No form. Arrivals and the log, in a narrow window beside WSJT-X |
| Log care | On the table, across many columns | The Log Table as wide and tall as possible, sync status under it |

### One QSO, step by step

1. Type the call: hands and eyes on the form's first field.
2. Glance: who is it, is it a duplicate, why is it worth having (QSO Details).
3. Glance: where to point, how far (the Static Map, or the spot's card).
4. Fill the reports and the exchange, down the form.
5. Log: Return, or the button at the foot of the form.
6. Confirm it landed: the newest row of the log, or the status bar.
7. Find the next one: the spots, the map, or keep calling.

Steps 1 to 5 take ten seconds in a contest or an activation. Everything they touch belongs in one
cluster. Steps 6 and 7 can be farther away.

## The rules that follow

1. **Rails are sized by their content, in points.** The entry rail is 480 wide and the context rail
   380, on any display. The flexible area takes the rest, so a larger screen gives more map or more
   table, never a wider form.
2. **The form comes first.** The QSO frame is as tall as its fields need. Only what is left in the
   rail goes to a panel under it.
3. **The glance cluster touches the form.** QSO Details, the Static Map and Operating Aids sit beside
   the form or directly under it.
4. **The Map gets working room or stays a tab.** Under about 900 × 600 a layout shows its table and
   keeps the Map one click behind it.
5. **Tables in small frames show rows only,** with a set of columns chosen for the layout.
6. **Fewer frames on a laptop:** three to five. A large display adds the context rail and the strip
   under the Map.

## The model

| Term | What it is |
|---|---|
| **Stencil** | A shape: named slots and how each is sized. It names no panels. Three are built in |
| **Slot** | One place in a stencil. Holds one panel, or several as tabs |
| **Layout** | A stencil, plus which panels are in which slots, the Map's panes, each table's column set, and any sizes that differ from the stencil's |
| **Arrangement** | What is on screen now (as today). With a stencil in force it is derived: stencil + assignment → split tree |

### Slots

| Slot | Sized | Job | Panels that suit it |
|---|---|---|---|
| **Flexible** | All the width and height the rails and strip leave | What you survey | Interactive Map, Log Table, Activations & Spots |
| **Strip** | The flexible area's width; a fixed height in rows (about 240 or 300). Optional | The companion table under the flexible area | Log Table, Activations & Spots, Sync Activity |
| **Entry** | 480 wide; as high as the form | Where you type | QSO |
| **Under the form** | 480 wide; what the rail has left. Optional; two panels can share it | The nearest glance | QSO Details, Static Map, Operating Aids, Clocks, a short Log Table |
| **Context** (up to three, stacked) | 380 wide; each at its panel's natural height, the last taking the rest | The glance cluster beside the form | QSO Details, Static Map, Operating Aids, Clocks |

Map Appearance opens as a tab beside the Map, as now. New panels (Band Conditions, Propagation) need
only a preferred slot in the panel table.

### What makes it snap

1. **The shape is fixed.** A drag swaps two slots' panels or makes a tab; it cannot split a slot.
2. **A panel added goes to the best free slot** that suits it and can hold it; with none, it becomes
   a tab in the slot of its kind. It never becomes a new column.
3. **Empty optional slots take no room.** Filling one brings it back at its designed size.
4. **A closed panel keeps its slot,** recorded by name.
5. **Rails and strips hold their size when the window is resized;** the flexible area takes the
   change.
6. **Dividers snap** within 10 points: a rail to 440, 480, 520 or 560 (entry) and 340, 380 or 420
   (context); a strip to whole rows; the form's frame to the height of its fields. Option drags freely;
   a double-click returns to the designed size.
7. **A panel must fit its slot** (rule 4 above for the Map); the drop target says so before you let
   go.
8. **Changing stencil keeps your panels,** each going to the slot of the same kind.
9. **Flip Sides** mirrors the stencil, putting the entry rail on the left.

## The stencils

### A. Two-column

```text
+------------------------------------+-----------------+
|                                    |                 |
|                                    |      ENTRY      |
|              FLEXIBLE              |  (480 x form)   |
|                                    |                 |
|                                    +-----------------+
+------------------------------------+   UNDER THE     |
|          STRIP (optional)          | FORM (optional) |
+------------------------------------+-----------------+
```

The owner's original example is this stencil: the Map largest, the log under it, QSO to the right,
QSO Details at the bottom right. What changed from the first proposal's Quad is the sizing. At
1470 × 900:

| Frame | First proposal | Now |
|---|---|---|
| QSO | 529 × 395, for a form that needs 510 | 480 × 510: every field in sight |
| QSO Details | 529 × 244 | 480 × 281 |
| Interactive Map | 940 × 496 | 989 × 576 (map area about 989 × 446) |
| Log Table | 940 × 295 with its controls: about six rows | 989 × 215, rows only: nine rows |

Flipped, with tables in the flexible area, it is the contest shape: the form and its cue on the left,
the log and the spots on the right.

### B. Three-column

```text
+----------------------------+------------+-----------------+
|                            |  CONTEXT   |                 |
|                            +------------+      ENTRY      |
|          FLEXIBLE          |  CONTEXT   |  (480 x form)   |
|                            +------------+                 |
+----------------------------+  CONTEXT   +-----------------+
|      STRIP (optional)      | (380 wide) |   UNDER (opt.)  |
+----------------------------+------------+-----------------+
```

Stencil A with a context rail between the flexible area and the form. The rails take 860 points
together, so:

- **On a laptop** (1470 wide) the flexible area is 608: right for tables, too narrow for the
  Interactive Map. This is the activation and the ragchew shape.
- **From about 1,760 wide** the Map fits in the flexible area and the strip under it returns. This is
  the full operating position on an external display.

Against today's activation layout at 1470 × 900 (QSO the full height on the left in both):

| Frame | Today | Here |
|---|---|---|
| QSO Details | 581 × 219 | 380 × 260, level with the call field |
| Static Map | 387 × 219 | 380 × 285 |
| Log Table | 970 × 202 | 608 × 395 |
| Activations & Spots | 970 × 345 | 608 × 395 |

The tables trade width for height. If full-width tables matter more, today's shape (the context as a
band across the top of the right side) can stay as a fourth stencil (decision L10).

### C. Compact

```text
+-----------------+
|      ENTRY      |
| (width x form)  |
+-----------------+
|    FLEXIBLE     |
+-----------------+
```

One column for a window that shares the screen: beside Nextpad++, beside WSJT-X, or on a small field
laptop. Two frames; everything else is a tab. It replaces the first proposal's Duo and Stack.

## The layouts built on them

Eight, by need. "Laptop" is about 1470 × 900; "large" is about 1920 × 1027 or more. A layout has one
stencil; where the Map does not fit its slot (rule 4) the slot shows its table with the Map as a tab.

| Need | Stencil | Flexible | Strip | Context | Entry and under it |
|---|---|---|---|---|---|
| Everyday logging (`logging`) | A | Interactive Map | Log Table | — | QSO; QSO Details |
| DX chasing (`chasing`) | A on a laptop; B when large | Interactive Map, with its own ranked list | — (Activations & Spots lists activators, not DX spots) | When large: QSO Details, Static Map, Operating Aids, Clocks | QSO; QSO Details on a laptop, with the Static Map a tab beside it; a short Log Table when large |
| Social (`social`) | B | Log Table on a laptop; the Map when large | — | QSO Details, a tall Operating Aids, Clocks | QSO; Static Map |
| Contest (`contest`) | A, flipped | Log Table, the Map a tab behind it | — until DX spots are a source in Activations & Spots | — | QSO; Operating Aids (the contest cues) |
| Activation, connected (`activation`, `portable`) | B, flipped | Log Table over Spots | — | QSO Details, Static Map, Operating Aids | QSO; Clocks |
| Activation, off-grid | B, flipped | Log Table | — | QSO Details, Static Map, Operating Aids | QSO; Clocks |
| Log care | A | Log Table | Sync Activity | — | Closed until QSO is opened |
| Compact logging | C | Log Table | — | — | QSO |

Notes:

- **DX chasing** changes stencil with the window, which a layout otherwise does not do. The simpler
  alternative is two layouts (decision L11).
- **What is selected on the Map shows in QSO Details** (decided 2026-11-18), so every layout with the
  Interactive Map keeps QSO Details in view, and the Map has no selected pane of its own.
- **Contest:** the styles plan asks for a compact map. The Interactive Map cannot be compact, so it
  is a tab, or a window of its own on a second display.
- **Activation, off-grid** offers itself first in Start Activation when Offline Mode is on. It reads
  that setting and never changes it.
- **Log care:** Check Log is a task window and the Record panel docks in Nextpad++, so neither can sit
  in a slot. PANEL_PRESENTATIONS.md proposes marking the rows with problems in the Log Table itself (its
  Check view), which may answer decision L6.
- **Digital modes beside WSJT-X** would be stencil C with Sync Activity over the Log Table. It waits for
  Sync Activity folding its set-up away, which PANEL_PRESENTATIONS.md now designs.

## What the stencils depend on

| Need | Why | Where it is today |
|---|---|---|
| Tables that show rows only, with a column set per layout | A strip is 240 to 300 high; the Log Table's controls take 145 of it | BACKLOG.md, Log Panel and Activations & Spots Panel items |
| Each panel's ideal size, and the QSO form's height for its current fields | Rules 1 and 2 | `panels::Spec` has `least` only; the architecture's target `PanelSpec` already lists "least and ideal" |
| A working size for the Map, apart from its least size | Rule 4 | `least` 720 × 460, `leastWithList` 720 × 600 |
| Panel buttons on the console's own bar | A layout without the Interactive Map has no panel buttons today, and the Map saves a toolbar row | The Map's toolbar; the windowing document's decision 7 (`NSToolbar`) |
| Sync Activity with its set-up folded away once listening | The digital-modes layout | BACKLOG.md, Sync Activity Panel (added 2026-11-18) |
| The Map's toolbars hidden in Focus Map | More map in a console frame | BACKLOG.md, Interactive Map Panel |

## Window, frames and toolbar

| Part | Proposal |
|---|---|
| Window | One normal window, as now. Frames tile edge to edge: no gutters, margins or rounded corners between them |
| Title and toolbar | One bar of about 38 points in three groups: the layout menu with a picture of the stencil; a button per panel, lit while it shows; Flip Sides. Depends on decision 7. It costs about 10 points of frame height over a plain title bar, which matters for a fifteen-field form on a laptop (decision L12) |
| Frame header | 24 points, as now: the panel's name or its tabs, the actions menu, Close |
| Panel toolbars | Stay inside their frame and belong to the panel |
| Dividers | A 1-point line, as now, with a wider area to grab |
| The frame with the keyboard | Its title at full weight and a 2-point line in the style's colour under the header |
| Drop targets | The whole slot tints and names the result. A slot that can't take the panel shows a dashed outline and the size the panel needs |
| Status bar | 22 points, as now |

## In the code

### Core (`src/core/adif_layout`)

```text
Slot      id ("flexible", "strip", "entry", "under", "context1"...), kind, optional,
          size: rest | points (480) | rows (9) | content
Stencil   id, name, description, tree: a Node whose stacks hold slot ids
Layout    id, name, description, stencil id, flipped,
          slots: slot id → panel ids (tabs), which is in front, and a fallback panel,
          sizes: only those that differ from the stencil's,
          panes and views: the Map's panes, each table's column set
```

- `Node::share` stays for free arrangements. A node gains an optional fixed size (points) and a
  "content" mark, both **added to version 1** of the JSON: the reader takes only the keys it knows,
  so an older build reads a newer arrangement as a free one (gap G13, decision 11). A test must show
  both directions.
- `render(layout, sizes)` → `Arrangement`; `place`, `remove`, `swapSlots`, `moveToSlot`, `flip`,
  `restencil`; `fits(panel, room)` for rule 4. The panel sizes are passed in, since they live in the
  plugin's panel table.
- The 13 presets become layouts, which removes the positional `P(0)` to `P(4)` tables (gap G14).

### Console (`src/plugin/Windowing/Console.mm`)

- Rails and strips hold their size through the split views' holding priorities, as the Map's own
  panes already do (`setHoldingPriority:` in `Panels/Map/MapWindow.mm`).
- The QSO panel reports its form's height when its fields change; the console sizes the entry frame
  to it.
- Opening a panel calls `place`; closing records the slot; drops target slots.
- `fitFrames` remains as the last guard.

`Console.mm` is being reshaped by the spike's H8, so the console work waits for it. The core work
touches no plugin file.

## Phases

| Phase | Builds | Done when |
|---|---|---|
| **S0. Panels ready** | Rows-only tables with column sets; each panel's ideal size; the form's height reported; the Map's working size | A harness check puts each table in a 240-high frame and counts at least nine rows |
| **S1. Model** | Stencils, slots, sizes, layouts and their functions in `adif_layout`; the added keys | `testLayouts` covers every stencil and layout; old and new builds read each other's arrangements; nothing on screen changes |
| **S2. Console** | The console driven by a layout; rails that hold; adding, closing and swapping by slot; Change Stencil; Flip Sides | After H8. A harness check, for every layout at 1470 × 900 and 1920 × 1027: the form shows every field, no frame is under its panel's working size, the frame count never exceeds the slots |
| **S3. Snap** | Divider stops, the fit check, slot drop targets | A harness check drags each divider to each stop |
| **S4. Pickers** | Stencil pictures in the menus; the Layout row in Start Activation; New Layout… | USER_GUIDE updated; the language tests pass |

## Decisions to make

| # | Decision | Proposal |
|---|---|---|
| L1 | How many | **Answered: ready-made layouts.** Three stencils, eight layouts. Which eight is to finalise |
| L2 | Free Arrangement behind a switch, off by default | **Agreed** |
| L3 | Replacing the 13 presets | **Answered: yes, once the ready-made layouts are final** |
| L4 | A full stencil: the next panel a tab, or a larger stencil | A tab |
| L5 | Off-grid by default when Offline Mode is on at Start Activation | Yes, shown in the set-up panel where it can be changed |
| L6 | Check Log's list as an operating panel, for Log care | A new panel later; out of this plan's phases |
| L8 | Schema: add keys to version 1, or version 2 | Add to version 1, with the two-way test |
| L10 | Keep today's activation shape (context as a band over full-width tables) as a fourth stencil | Owner's call: it favours columns over rows |
| L11 | DX chasing: one layout that changes stencil with the window, or two layouts | Two layouts, so a layout always has one stencil |
| L12 | The console's own toolbar | Yes, with the panel buttons; needs decision 7 |
| L13 | The rail widths: 480 and 380 | To confirm against a running build with the owner's fields and text size |

## Sources

Read 2026-11-18. Quotes were summarised by the fetch tool; spot-check exact wording.

- N1MM Logger+: [Learning Your Way Around](https://n1mmwp.hamdocs.com/getting-started/learning-your-way-around/),
  [The Bandmap Window](https://n1mmwp.hamdocs.com/manual-windows/bandmap-window/),
  [Windows](https://n1mmwp.hamdocs.com/n1mm-manual/windows/).
- WriteLog: [Windows (summary)](https://k9jy.com/initial-setup/window-function). DXLog:
  [Getting started](https://dxlog.net/docs/index.php/Getting_started).
- DXLab: [DXing with DXLab](https://www.dxlabsuite.com/dxlabwiki/DXingWithDXLab).
- GridTracker: [The Call Roster](https://docs.gridtracker.org/latest/Making-GridTracker-Work-For-You/Using-Call-Roster.html).
- MacLoggerDX: [Control window](https://dogparksoftware.com/MacLoggerDX/Manual/Pages/controlwindow.html).
- POTA: [Logging made easy](https://docs.pota.app/docs/activator_reference/logging_made_easy.html).
  [HAMRS](https://hamrs.app/). [Ham2K PoLo, a user's account](https://ww0cj.bearblog.dev/ham2k-my-new-pota-logger/).
  [Field Spotter](https://ianrenton.com/projects/field-spotter/).
- World Radio League community: [a larger notes box during a QSO](https://community.worldradioleague.com/t/bigger-dialogue-box-for-note-taking-while-in-qso-for-easy-reading-in-discussion/30344).
