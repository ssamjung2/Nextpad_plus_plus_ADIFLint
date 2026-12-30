# Layout Stencils Plan

Status: **third revision** (2026-11-18), with the owner's decisions of that day marked **Decided**.
Nothing here is built and no code was changed. It builds on
[WINDOWING_ARCHITECTURE.md](WINDOWING_ARCHITECTURE.md) (the arrangement, section 3; styles as profiles,
section 5) and waits for [WINDOWING_SPIKE.md](WINDOWING_SPIKE.md), which has paused feature work.

Three documents share this work:

| Document | Holds |
|---|---|
| [BACKLOG.md](../BACKLOG.md) | The list of work. Every item here has an entry there (Operating View Layouts) |
| This document | Where panels sit and how large: the stencils, the layouts, how you choose and change them |
| [PANEL_PRESENTATIONS.md](PANEL_PRESENTATIONS.md) | What each panel shows in its slot |

History: the first proposal (seven stencils sized by percentage shares) was withdrawn after the
owner's review. The second derived three stencils from the panels' contents and the operating styles.
This revision folds in the panel presentations, the decisions, and the parts that were still missing:
choosing and making layouts, snapping, and panels outside the console.

How this was checked: `src/core/adif_layout.{h,cpp}`, `src/plugin/PanelTable.mm`,
`src/plugin/Windowing/Console.mm`, the panels' own files, OPERATING_STYLES_PLAN.md and USER_GUIDE.md
were read on 2026-11-18. Sizes were measured from the screenshots in `docs/images` and from column
widths in the code, not from a running build. The suite was not run. Mockups are on the canvas **ADIF
Lint Layout Stencils** (a private claude.ai artifact).

## Decided (2026-11-18)

| # | Decision |
|---|---|
| 1 | "4 to 8" counts ready-made layouts. There are **eight**, listed below |
| 2 | Free splitting stays behind a **Free Arrangement** switch, off by default |
| 3 | The existing 13 presets are replaced or updated by these layouts |
| 4 | Three stencils: **Two-column** (and flipped), **Three-column** (and on a large display), **Compact** |
| 5 | The console has **its own toolbar**, merged with the title bar: the layout menu, a button for each panel, Flip Sides |
| 6 | The entry rail is **480** points wide and the context rail **380**, to confirm in a running build |
| 7 | What is selected on the Interactive Map populates **QSO Details**; the legend and the Map's other information are overlays |
| 8 | A call typed in the QSO panel shows in QSO Details and is **marked on the Map**, which never zooms to it and, when it is out of view, jumps to it at the same zoom |
| 9 | Kept from the proposals: problems marked in the Log Table; Follow arrivals in Sync Activity; the new clock tiles; DX spots as a source in Activations & Spots |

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
| Sizes | Shares (fractions) per split, saved as you drag; `fitFrames` grows a frame under its panel's least size | A form gets a fraction of the window whether or not its fields fit, and gets wider on a large display, which helps nothing |
| Least sizes | In the panel table: the Map 720 × 460, QSO 420 × 300, Log Table 380 × 240 and so on | They stop a frame collapsing; they are not sizes at which the panel works |
| Adding a panel | `showInConsole` puts it in a new frame at the end of the console's top row | A fifth panel becomes a full-height column that squeezes every other frame |
| Closing | The panel's place is kept by its neighbours (`Arrangement::closed`) | The place drifts once the neighbours move |
| Panel buttons | In the Interactive Map's toolbar | A layout without the Map has none |

## What the panels need

In points. PANEL_PRESENTATIONS.md has each panel in full; these are the sizes the stencils use.

| Panel | Shape | Working room, with its proposed presentation |
|---|---|---|
| QSO | A form. Tall and narrow | 480 wide. About 450 high for everyday logging, 390 for an activation (660 and 690 today) |
| QSO Details | Text | 380 × 280 to 300; least useful form 96 high |
| Static Map | A picture, 4 : 3, with a strip above and under | 380 × 309 |
| Operating Aids | Blocks of text | 380 wide; 120 to 320 high for cues, over 320 for a ragchew |
| Clocks | A row of tiles | 100 to 125 high for one row |
| Log Table | A table | Rows only in a short frame: a 22 heading and 20 a row. 600 wide shows seven columns |
| Activations & Spots | A table, with a band display | Rows only; 48 for the band strip; columns follow the width |
| Sync Activity | State, then a table | About 110 of state, sync and set-up lines, then rows |
| Interactive Map | A map with overlays | One row of bars in a console frame, about 38. About 900 × 600 to work |

Forms and text have a natural size and are sized in points. Maps and tables take what is left.

## How each style is operated

| Style | Where the eyes and hands are | What the console needs |
|---|---|---|
| Contest | On the entry, for hours. N1MM Logger+ calls its Entry window "the nerve center"; its Log window shows your earlier QSOs with a call as you type it | The form, the duplicate cue and the newest rows of the log touching each other. The Map out of the way |
| Chasing | Scanning, then a short burst at the form. DXLab's guide starts with chasing spots of needed stations; GridTracker's roster has a Wanted column | The Map and a ranked list as the main surface. The reason and the bearing between the list and the form |
| Social | On the person, for a long time: who they are, what was said last time, notes as you go | QSO Details and Operating Aids large and beside the form. A map is ambience |
| Portable | On the form and the count, outdoors, often off-grid. POTA requires only the call, date, time, band and mode | Few, large frames. The Static Map, which needs no connection. Spots only when connected |
| Digital modes | On WSJT-X; the QSOs arrive through Sync Activity | No form. Arrivals and the log, in a narrow window |
| Log care | On the table, across many columns | The Log Table as wide and tall as possible, sync status under it |

One QSO, step by step: type the call; glance at the verdict; glance at where to point; fill the
fields; log; see it land; find the next. The first five take ten seconds in a contest or an
activation, so everything they touch is one cluster.

## Rules

1. **Rails are sized by their content, in points.** The entry rail is 480 wide and the context rail
   380, on any display. The flexible area takes the rest.
2. **The form comes first.** The QSO frame is as tall as its fields need. Only what is left in the
   rail goes to a panel under it.
3. **The glance cluster touches the form.**
4. **The Map gets working room or stays a tab.** Under about 900 × 600 a layout shows its table and
   keeps the Map one click behind it.
5. **Tables in short frames show rows only,** in a view chosen for the layout.
6. **Fewer frames on a laptop:** three to five. A large display adds the context rail and the strip.

## The model

| Term | What it is |
|---|---|
| **Stencil** | A shape: named slots and how each is sized. It names no panels. Three are built in |
| **Slot** | One place in a stencil. Holds one panel, or several as tabs |
| **Layout** | A stencil, plus which panels are in which slots, each panel's presentation settings (a table's view, the Map's panes and overlays), any sizes that differ from the stencil's, and any panel it keeps in a window of its own |
| **Arrangement** | What is on screen now (as today). With a stencil in force it is derived: stencil + assignment → split tree |

| Slot | Sized | Job | Panels that suit it |
|---|---|---|---|
| **Flexible** | All the rails and strip leave | What you survey | Interactive Map, Log Table, Activations & Spots |
| **Strip** | The flexible area's width; a height in whole rows (about 240 or 300). Optional | The companion table | Log Table, Activations & Spots, Sync Activity |
| **Entry** | 480 wide; as high as the form | Where you type | QSO |
| **Under the form** | 480 wide; what the rail has left. Optional; two panels can share it | The nearest glance | QSO Details, Static Map, Operating Aids, Clocks, a short Log Table |
| **Context** (up to four, stacked) | 380 wide; each at its panel's natural height, one taking the rest | The glance cluster | QSO Details, Static Map, Operating Aids, Clocks |

## The stencils

### A. Two-column

```text
+------------------------------------+-----------------+
|                                    |      ENTRY      |
|                                    |  (480 x form)   |
|              FLEXIBLE              +-----------------+
|                                    |                 |
+------------------------------------+   UNDER THE     |
|          STRIP (optional)          | FORM (optional) |
+------------------------------------+-----------------+
```

The owner's original example. Flipped, the rail is on the left.

### B. Three-column

```text
+----------------------------+------------+-----------------+
|                            |  CONTEXT   |      ENTRY      |
|                            +------------+  (480 x form)   |
|          FLEXIBLE          |  CONTEXT   +-----------------+
|                            +------------+                 |
+----------------------------+  CONTEXT   |   UNDER THE     |
|      STRIP (optional)      | (380 wide) | FORM (optional) |
+----------------------------+------------+-----------------+
```

The rails take 860 points together. On a laptop the flexible area is about 608 wide: right for
tables, too narrow for the Interactive Map. From about 1,760 wide the Map fits and the strip returns.
The least window is about 1,240 wide: the two rails and 380 for a table.

### C. Compact

```text
+-----------------+
|      ENTRY      |
| (width x form)  |
+-----------------+
|    FLEXIBLE     |
+-----------------+
```

One column for a window that shares the screen. Two frames; everything else is a tab.

## The eight layouts

**Decided 2026-11-18.** "Laptop" is about 1470 × 900; "large" is from about 1,760 wide. Offered now, after the base
views: four layouts named for the panel with the most room, Map Focus, Log Focus, Spots Focus and All-in-One
(`layout::offered()`), each with New QSO alone in the right-hand third; the rows below are the plan they came from.

| Layout | Stencil | Flexible | Strip | Context | Entry; under it |
|---|---|---|---|---|---|
| Everyday logging (`logging`) | A | Interactive Map | Log Table, Logging view | — | QSO; QSO Details |
| DX chasing (`chasing`) | A; B when large | Interactive Map, with its own list until DX spots are a source in Activations & Spots | Activations & Spots with DX spots, once built | When large: QSO Details, Static Map, Operating Aids, Clocks | QSO; QSO Details on a laptop (Static Map a tab beside it), the Log Table's Recent view when large |
| Social (`social`) | B | Log Table on a laptop; the Map when large | — | QSO Details, a tall Operating Aids, Clocks | QSO with a NOTES box; Static Map |
| Contest (`contest`) | A, flipped | Log Table, Contest view; the Map a tab behind it | Activations & Spots with DX spots, once built | — | QSO; Operating Aids |
| Activation, connected (`activation`, `portable`) | B, flipped | Activations & Spots, with its band display | — | QSO Details, Static Map, Operating Aids | QSO; the Log Table's Activation view, Clocks |
| Activation, off-grid | B, flipped | Log Table, Activation view | — | QSO Details, Static Map, Operating Aids | QSO; Clocks |
| Log care | A | Log Table, Check or QSL view, in full | Sync Activity | — | Closed until QSO or QSO Details is opened |
| Compact logging | C | Log Table, Recent view | — | — | QSO |

- DX chasing is the one layout that changes stencil with the window.
- Activation, off-grid offers itself first in Start Activation when Offline Mode is on. It reads that
  setting and never changes it.
- Not among the eight, and easy to make as one of your own: digital modes beside WSJT-X (Compact, with
  Sync Activity over the Log Table and Follow arrivals on).

## Choosing and making layouts

### The layout menu

At the leading edge of the console's toolbar, and as Console Layout Options in the ADIF Lint menu.
Its title is the layout's name beside a picture of its stencil.

| Section | Items |
|---|---|
| Ready-made | The eight, each with its stencil's picture and what it is for. The one in force is ticked; a dot marks one you have changed |
| Yours | Your saved layouts, the same way |
| This layout | Change Stencil ▸ (the three, with pictures; one that does not fit the window is unavailable and says why); Flip Sides; Restore Default Layout; Reset Panel Sizes |
| Make | Save Layout As…; New Layout…; Delete Saved Layout ▸ |
| Options | Show Empty Slots; Free Arrangement |

The stencil pictures are drawn from each stencil's tree, so they cannot drift from the real shapes.
Slots a layout fills are solid; optional ones it leaves empty are outlined.

### Making one of your own

- **Save Layout As…** keeps the console as it is: the stencil, which panels are where, the sizes you
  changed, each table's view, the Map's panes and overlays.
- **New Layout…** asks for a stencil (the three pictures, and Flip). The console changes to it with
  its empty slots showing. Each empty slot offers the panels that suit it, the likeliest first.
  Panels already open keep their kind of slot. A bar across the top says "New layout" with Save… and
  Cancel; Cancel puts the console back as it was.
- **Change Stencil** on a layout in use moves each panel to the slot of the same kind; any left over
  become tabs. Nothing closes.

### Where layouts are chosen for you

| Command | Layout | How you change it |
|---|---|---|
| Start Logging | Everyday logging | The layout menu; your change is remembered |
| Start Activation… | Activation, connected; off-grid when Offline Mode is on | A **Layout** row in its set-up panel, remembered for each program |
| Start Contest | Contest | The layout menu |
| An operating style (until 2026-12-24, when the styles were removed) | None: a style changes only the map | The layout menu |

A layout keeps your changes to it, as now; **Restore Default Layout** forgets them.

## Snapping

### Opening, closing, moving

| You do | What happens |
|---|---|
| Open a panel | It goes to the free slot that suits it and can hold it; with none, it becomes a tab in the slot of its kind. The status bar says where ("Clocks opened under the form") |
| Close a panel | Its slot is remembered by name and its room goes to its neighbours. Opening it again puts it back |
| Drag a frame by its header | Every slot is a target. While you drag, empty slots show as outlines. On a slot's body the two panels swap; on its header the dragged panel becomes a tab; on an empty slot it moves there |
| Drop on a slot too small for it | Refused: a dashed outline and the size the panel needs. Letting go does nothing |
| Drag a frame out of the console | It becomes a window of its own, as now; its slot is kept for when it docks again |
| Undo | The console as it was before the last change (the windowing document's decision 17) |

No drag can split a slot. With **Free Arrangement** on, today's Split Right, Split Down, Move Frame
and edge drops return, and the console leaves its stencil until a layout is chosen again.

Every drag has a command in the frame's ⋯ menu (Move to Slot ▸, Add Tab ▸, Close), for the keyboard
and VoiceOver.

### Sizes

| Divider | Settles on |
|---|---|
| The entry rail's edge | 440, 480, 520, 560 |
| The context rail's edge | 340, 380, 420 |
| The form's lower edge | The height of the form; it follows the form when its fields change |
| A strip's upper edge | Whole rows: 6, 9, 12 |
| Between context panels | Each panel's natural height |

Within 10 points; Option drags freely; a double-click returns to the designed size. No divider goes
past the point where a panel would drop below its least form. When the window is resized the rails
and strips hold their size and the flexible area takes the change. The window does not shrink below
what the layout needs.

## Outside the console

- **A panel in a window of its own** presents itself by its window's size, by the same rules as in a
  frame. Panels with a natural size offer it (the Static Map's Small, Medium, Large).
- **A layout can keep a panel in its own window**, with the window's place: the Interactive Map on a
  second display, with tables in the console's flexible area. The arrangement already has room for
  this (`Arrangement::windows`), unused today (gap G22). *Correction (2026-12-19): G22 is done; a
  layout keeps its panels' windows in `windows` and every panel window's place in `frames`
  (`src/core/adif_layout.h`).*
- **The contact in hand is shared** by every panel, in the console or not.
- **QSO Details closed, and something selected on the Map:** proposed, it opens without taking the
  keyboard, in its slot or as a window beside the Map. To decide.
- Task windows (Check Log, Bulk Edit, the imports and exports) never dock, as now.

## Window, frames and toolbar

| Part | Design |
|---|---|
| Window | One normal window. Frames tile edge to edge: no gutters, margins or rounded corners between them |
| Title and toolbar | **Decided:** one bar of about 38 points in three groups: the layout menu; a button for each panel, lit while it shows; Flip Sides. It needs the windowing document's decision 7 (`NSToolbar`). When the bar is too narrow the panel buttons fold into its overflow menu |
| Frame header | 24 points: the panel's name or its tabs, its state, the actions menu, Close |
| Panel toolbars | Inside their frame; the panel's own. The Map has one row in a console frame |
| Dividers | A 1-point line with a wider area to grab |
| The frame with the keyboard | Its title at full weight and a 2-point line in the style's colour under the header |
| Status bar | 22 points, as now; it also says where an opened panel went |

## What the stencils depend on

All are items in BACKLOG.md.

| Need | Backlog section |
|---|---|
| Tables that show rows only, with views | Log Panel; Spots Panel |
| Each panel's ideal size, and the form's height as its fields change | Across Panels |
| The grouped QSO form | QSO Panel |
| One contact in hand | Across Panels |
| One row of bars on the Map in a console frame; overlays | Interactive Map Panel |
| DX spots as a source | Spots Panel |
| Sync Activity's set-up folded | Sync Activity Panel |

## In the code

### Core (`src/core/adif_layout`)

```text
Slot      id ("flexible", "strip", "entry", "under", "context1"...), kind, optional,
          size: rest | points (480) | rows (9) | content
Stencil   id, name, description, tree: a Node whose stacks hold slot ids
Layout    id, name, description, stencil id, flipped,
          slots: slot id → panel ids (tabs), which is in front, and a fallback panel,
          sizes: only those that differ from the stencil's,
          settings: each panel's (a table's view, the Map's panes and overlays),
          windows: panels kept in windows of their own
```

- `Node::share` stays for free arrangements. A node gains an optional fixed size and a "content"
  mark, both **added to version 1** of the JSON: the reader takes only the keys it knows, so an older
  build reads a newer arrangement as a free one (gap G13, decision 11). A test must show both
  directions.
- `render(layout, sizes)` → `Arrangement`; `place`, `remove`, `swapSlots`, `moveToSlot`, `flip`,
  `restencil`; `fits(panel, room)`; `picture(stencil)` for the menus.
- The 13 presets become layouts, which removes the positional `P(0)` to `P(4)` tables (gap G14).

### Console (`src/plugin/Windowing/Console.mm`)

- Rails and strips hold their size through the split views' holding priorities, as the Map's own
  panes do (`setHoldingPriority:` in `Panels/Map/MapWindow.mm`).
- The QSO panel reports its form's height; the console sizes the entry frame to it.
- Opening a panel calls `place`; closing records the slot; drops target slots.
- `fitFrames` remains as the last guard.

`Console.mm` is being reshaped by the spike's H8, so the console work waits for it. The core work
touches no plugin file.

## Phases

| Phase | Builds | Done when |
|---|---|---|
| **S0. Panels ready** | The presentations the stencils depend on (above) | A harness check puts each table in a 240-high frame and counts at least nine rows; the QSO form shows every field at its reported height |
| **S1. Model** | Stencils, slots, sizes, layouts and their functions in `adif_layout`; the added keys | `testLayouts` covers every stencil and layout; old and new builds read each other's arrangements; nothing on screen changes |
| **S2. Console** | The console driven by a layout; rails that hold; opening, closing and dragging by slot; the toolbar and its layout menu; Change Stencil; Flip Sides; Free Arrangement | After H8. A harness check, for every layout at 1470 × 900 and 1920 × 1027: the form shows every field, no frame is under its panel's working size, the frame count never exceeds the slots |
| **S3. Snap** | Divider stops, the fit check, slot targets, undo | A harness check drags each divider to each stop |
| **S4. Making layouts** | Stencil pictures; New Layout…; the Layout row in Start Activation; Show Empty Slots; panels in their own windows kept by a layout | USER_GUIDE updated; the language tests pass |

## Still to decide

| # | Question | Proposal |
|---|---|---|
| L4 | A full stencil: the next panel a tab, or a larger stencil | A tab |
| L5 | Off-grid chosen by itself when Offline Mode is on at Start Activation | Yes, shown in the set-up panel where it can be changed |
| L8 | Schema: add keys to version 1, or version 2 | Add to version 1, with the two-way test |
| L10 | Keep today's activation shape (the context as a band over full-width tables) as a fourth stencil | No, unless full-width tables matter more than rows |
| L14 | QSO Details opening by itself when something is selected and it is closed | Yes, without taking the keyboard |
| L15 | A key that moves the keyboard to the next frame, in glance order | Yes; the key to choose |

Settled since the second revision: the toolbar (yes), the rail widths (480 and 380), the eight
layouts, and log care's list of problems (marks in the Log Table, so no separate panel).

## Sources

Read 2026-11-18. Quotes were summarised by the fetch tool; spot-check exact wording.

- N1MM Logger+: [Learning Your Way Around](https://n1mmwp.hamdocs.com/getting-started/learning-your-way-around/),
  [The Bandmap Window](https://n1mmwp.hamdocs.com/manual-windows/bandmap-window/).
- WriteLog: [Windows (summary)](https://k9jy.com/initial-setup/window-function). DXLog:
  [Getting started](https://dxlog.net/docs/index.php/Getting_started).
- DXLab: [DXing with DXLab](https://www.dxlabsuite.com/dxlabwiki/DXingWithDXLab).
- GridTracker: [The Call Roster](https://docs.gridtracker.org/latest/Making-GridTracker-Work-For-You/Using-Call-Roster.html).
- MacLoggerDX: [Control window](https://dogparksoftware.com/MacLoggerDX/Manual/Pages/controlwindow.html).
- POTA: [Logging made easy](https://docs.pota.app/docs/activator_reference/logging_made_easy.html).
  [HAMRS](https://hamrs.app/). [Ham2K PoLo, a user's account](https://ww0cj.bearblog.dev/ham2k-my-new-pota-logger/).
  [Field Spotter](https://ianrenton.com/projects/field-spotter/).
- World Radio League community: [a larger notes box during a QSO](https://community.worldradioleague.com/t/bigger-dialogue-box-for-note-taking-while-in-qso-for-easy-reading-in-discussion/30344).
