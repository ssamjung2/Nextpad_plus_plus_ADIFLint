# Panel Presentations: Design

Status: **proposal** (2026-11-18), with the owner's decisions of that day marked **Decided**. Part 1
is the cluster around the form: QSO, QSO Details, Static Map and Operating Aids. Part 2 is the tables
(Log Table, Spots, Sync Activity), Clocks and the Interactive Map. When it was written
nothing here was built. Since then the contact in hand on the Interactive Map and Operating Aids as blocks have been
built (2026-12-15); their sections say what was built otherwise.

## What this document is

Three documents share the work on the operating panels:

| Document | Holds |
|---|---|
| [BACKLOG.md](BACKLOG.md) | **The list of work.** Every enhancement is an item there, in its Today / Build / Decide form. Nothing is tracked anywhere else |
| This document | **The design.** What each panel shows, in what order, what it gives up when its slot is short, and what a click does. Each backlog item for these panels has a **Design** note pointing to its section here |
| [LAYOUT_STENCILS_PLAN.md](LAYOUT_STENCILS_PLAN.md) | **Where panels sit and how large.** The stencils and the layouts built on them |

Each panel's section ends with the backlog items it designs and the answer it proposes to each item's
**Decide**. Where the design goes beyond the backlog, the new items were added to BACKLOG.md on
2026-11-18 and are listed in the same place. A proposed answer is a proposal: the item stays open
until the owner records a decision in the backlog.

Close-ups of the states described here are on the canvas **ADIF Lint Layout Stencils** (a private
claude.ai artifact), under "Panel presentations", parts 1 to 3.

How this was checked: USER_GUIDE.md, BACKLOG.md (as of 2026-11-18) and the screenshots in
`docs/images` were read, with `src/plugin/Panels/Qso/QsoPanel.mm`,
`Panels/QsoDetails/QsoDetailsView.mm`, `Panels/StaticMap/StaticMapView.mm` and
`Panels/Map/SelectedPanel.mm` for the facts under "Today". Sizes are in points, measured from the
screenshots, not from a running build. The suite was not run.

## Aim

The owner's requirement (2026-11-18): each panel as useful as it can be in its slot; the eye's path
through the console optimised; as much operating information on show as possible; and what is shown
intuitive to act on.

## Rules for every panel

1. **One contact in hand.** Every panel in the console shows the same station: the call in the QSO
   panel while there is one; otherwise what was last chosen (a spot, a marker on the map, a row of the
   log). Each frame's header names the source. After Log QSO the panels hold the contact just logged
   until the next call is typed.
   - **Decided 2026-11-18:** a call typed in the QSO panel shows in QSO Details, and takes precedence
     over a selection on the Map.
   - **Decided 2026-11-18:** while a call is typed, the Interactive Map marks the contact where it
     is. The Map does **not** zoom in to the contact: it is shown on the fuller view, 1× to 2.5×.
   - **Decided 2026-11-18:** when the contact is outside the view, the Map jumps to where the
     contact can be seen, at the same zoom. It moves; it never changes the zoom.
   - **Decided 2026-11-18:** the marker goes where the QSO's details put the contact as they are
     filled in: a grid square, a POTA park or another location given is where the marker is shown.
     Proposed order, best first, for the Interactive Map and the Static Map alike: LAT and LON;
     GRIDSQUARE; the park or summit referenced; the lookup's grid; its spot; its country, roughly.
   - In the code: `currentqso` (`src/plugin/Services/CurrentQso.h`) already hands the QSO being
     logged to the Static Map and QSO Details. The Interactive Map does not read it yet, and it
     carries no selection.
2. **A fixed glance path.** Call, verdict, where, the fields you type, Log, it landed. The same thing
   is in the same place in every layout.
3. **The answer before the evidence.** A panel leads with its conclusion in its largest type (a
   verdict, a bearing, a count) and puts the facts behind it underneath.
4. **A presentation for each height.** A panel states the order in which it gives things up as its
   slot gets shorter, and a least form that is still useful. It never just clips.
5. **Spare room carries information.** A panel with more room than it needs shows more, never blank
   space. A panel with no contact in hand shows something useful for the wait.
6. **State in the frame header.** The one fact worth knowing without reading the panel: "8 of 10",
   "the call in QSO", "opportunity 2 of 7".
7. **Rows and marks behave alike everywhere.** One click chooses, and makes it the contact in hand. A
   double-click or Return acts on it (copies it into the form, goes to its record). Nothing takes the
   keyboard from a field being typed in.
8. **Never colour alone.** A verdict is a symbol, a word and a colour. Night Mode and Increase
   Contrast apply as they do now.
9. **Every option has a menu route.** What a control-click offers is also in the frame's ⋯ menu, for
   the keyboard and VoiceOver (WINDOWING_ARCHITECTURE.md, principle 5).

Backlog items these rules design (section "Across Panels", added 2026-11-18): one contact in hand;
state in each frame's header; a panel reports its ideal size and presents itself by the height it has.

## QSO

Slots: the entry rail, 480 wide, as high as the form. Compact, at the window's width. A window of its
own.

### Today

- The fields are one list in the log's own order (`QsoPanel.mm`; USER_GUIDE: "the window keeps the
  log's field order"). In the guide's example of seventeen fields, the two reports sit below two
  station fields that never change and above five the lookup fills.
- The fields scroll. The options and buttons under them (the UTC tick, Look up, Spot when logging,
  five buttons) do not, and take about 190 points.
- Height for no scrolling: about 240 + 30 a field. 690 for an activation's fifteen fields.
- In an activation the top line counts toward it ("US-7929 today: 8 of 10").

### Design

The same record is written, in the log's own field order. Only the display is grouped, by who fills
each field.

| Group | Holds | Shown as |
|---|---|---|
| Station | STATION_CALLSIGN, OPERATOR, OWNER_CALLSIGN, TX_PWR and the MY_ fields | One line ("Portable · KW9D · POTA US-7929 · KS · 5 W"). Opens to rows |
| Call | CALL; under it the verdict in one line | The largest field |
| This contact | Every other field in the list from Fields… or a program preset, in that order. RST_SENT and RST_RCVD share a row; in a contest the exchange's fields join them | Rows |
| Radio | BAND, FREQ, MODE, SUBMODE | One row |
| Time | QSO_DATE, TIME_ON and "now" (the UTC tick) | One row, grey while it is now |
| From the lookup | DXCC, COUNTRY, CQZ, ITUZ, CONT, and what a callbook filled that hasn't been edited | One line. Opens to rows |
| Foot (pinned) | The status line; Log QSO; Clear; the menu | Always in sight |

**Heights.** About 450 for the everyday form (about 660 for the same fields today) and 390 for an
activation (690 today).

**The foot.** One status line and one row of buttons:

- The status line says the one thing that stops Log QSO ("RST_RCVD: 5999 is not a report", "Needs
  MODE"), or "Ready to log". A duplicate is a warning under the call and does not block.
- When Log QSO will also post a spot, the status line says so ("Ready to log · will spot you on
  pota.app"), because a spot sent by mistake cannot be taken back.
- Log QSO (Return), Clear (Escape), and a menu button.

**The menu** (the button, a control-click anywhere on the form, and the frame's ⋯ menu): Fields…;
Fields for ▸ (the program presets); Contest…; Spots…; Look up ▸; Spot when logging ▸; Station ▸
(the profiles).

**Program presets.** A preset sets the This contact group. It changes which fields the form asks for,
nothing in the log.

| Preset | This contact, in order | Also written, not shown |
|---|---|---|
| Everyday | RST_SENT, RST_RCVD, NAME, QTH, GRIDSQUARE, NOTES | — |
| DX | RST_SENT, RST_RCVD, IOTA, QSL_VIA, NOTES | — |
| POTA, hunting | RST_SENT, RST_RCVD, POTA_REF, STATE | SIG `POTA`, SIG_INFO as POTA_REF |
| POTA, activating | RST_SENT, RST_RCVD, STATE, POTA_REF (theirs, for park to park) | Yours, in the Station line: MY_SIG, MY_SIG_INFO, MY_POTA_REF, MY_STATE |
| SOTA | RST_SENT, RST_RCVD, SOTA_REF | To confirm against what the app writes today |
| WWFF | RST_SENT, RST_RCVD, WWFF_REF | To confirm against what the app writes today |
| IOTA | RST_SENT, RST_RCVD, IOTA | — |
| Use the Log's Fields | As now | — |

Start Activation chooses the activating preset for its program. Contest… sets the exchange's fields,
as now.

**Keys.** Tab goes Call, This contact, Radio, Time, skipping the two folded lines unless open. Return
logs from any field and Escape clears, as now.

**Checks.** A field the checker rejects gets a red edge, and its message is the status line.

**When the frame is short** it gives up, in order: the lookup line; the Time row while it is "now";
the group headings. Only This contact scrolls. Never the call or the foot.

**By activity** (the operating styles until 2026-12-24). Everyday: NOTES is a box of several lines that takes the
form's spare height. A contest: the exchange joins the reports' row, in the order it is sent.

### Backlog

| Item (QSO Panel) | Designed as | Proposed answer to its Decide |
|---|---|---|
| Move "Spot when logging" into Profiles, available by right-click | The foot and the menu | The boxes leave the form for the profile and the menu. A profile whose account is missing shows the service greyed, with the reason |
| Move the Look up dropdown and the "also written" note into Profiles | The menu; the Station line | Look up is in the same menu. The Station line replaces the note: it lists the fields the note named |
| A right-click menu with predefined logging fields | Program presets | The lists above; the presets apply to the QSO panel only |
| *New:* Group the form's fields by who fills them | Design, groups | To decide: ADIF names as labels (as now), or plain words with the ADIF name in the tooltip |
| *New:* A status line at the form's foot | The foot | — |
| *New:* The verdict in one line under the call | Call group | To decide: whether it stays while QSO Details is in view |

## QSO Details

Slots: the context rail (380 × about 300); under the form (480 × what is left); a tab in Compact; a
window of its own.

### Today

Four sections in one type size (`QsoDetailsView.mm`): Why this contact, Lookup, This QSO, Your QSOs
with this call. It follows the call in the QSO panel. It has no buttons. "This QSO" repeats the form.

### Design

| # | Line | Gives up |
|---|---|---|
| 1 | Call, name, place | Never |
| 2 | **Verdict**, as a banner: duplicate; new entity, band, mode or park; park to park; on your watch list; or nothing new. After Log QSO: "Logged 21:05, record 257" | Never |
| 3 | Tune, for a spot (frequency, mode, split, age); then Point (bearing, distance, long path) | Last |
| 4 | The entity's bands: confirmed, worked, open; the band in the form marked | Fifth |
| 5 | Your QSOs with the call, newest first, and your last note | Fourth: to one line, then none |
| 6 | Their time; QSL | Third |
| 7 | Zones, grid, DXCC number, the park's name ("the rest") | Second: folds to one line |
| 8 | Actions: Use in QSO, Next Opportunity, Center, Watch, Show in Log Table | First: they stay in the ⋯ menu |

"This QSO" is dropped while the QSO panel is in the console, and kept when QSO Details is a window of
its own.

**Least form** (about 96 high): the call with country, bearing and distance on one line, and the
verdict.

**Source** (decided 2026-11-18): what is selected on the Interactive Map populates QSO Details. This
panel takes over the Map's Selected card, with the Details inside it; the Map keeps no copy. Rule 1
gives the precedence, also decided: the call being typed in the QSO panel while there is one,
otherwise the selection. With a call in the form the actions are Center, Watch and Show in Log Table.
With a spot selected and no call typed, Tune appears and the actions gain Use in QSO and Next
Opportunity.

**Every kind of selection.** The Selected card describes more than stations, so QSO Details must too.
The order of lines is the same; what fills them changes.

| Selected | Line 1 | Verdict | Then |
|---|---|---|---|
| A spot | Call, name, place | New entity, band, mode or park; duplicate; watch list | Tune, Point, the entity's bands, your QSOs with the call, who heard it |
| A QSO | Call, name, place | Confirmed or not | Its date, band, mode and reports, Point, your other QSOs with the call, its record |
| A POTA park | Reference and name | A park you haven't hunted; hunted; activated by you | Point, who is activating it now, your QSOs with it |
| A grid square | The square | Worked, confirmed, or new | Your QSOs in it |
| A DXCC entity | Name and flag | New; worked; confirmed | Its bands, your QSOs with it, Point |
| A state, county or zone | Its name | Worked, confirmed, or new | Your QSOs in it |
| An NCDXF beacon | Call and place | — | When it next sends on each of its five frequencies, Point |

With a selection that is not a station, the Static Map shows the way to it and Operating Aids keep to
the call in the form.

**When QSO Details is closed** and something is selected on the Map, the selection has nowhere to
show. Proposed: QSO Details opens (in its slot in the console, or as a window beside the Map) without
taking the keyboard. To decide.

**Clicks.** A double-click on a history row goes to that record. The actions do what they do in the
Map's Selected card.

**Levels of detail** (control-click, and the ⋯ menu): a tick each for the entity's bands, your QSOs
with the call, their time and QSL, the rest, and the actions.

**In the code already:** the reasons and their symbols, the lookup's rows, and the entity's band
slots (`adif::bandSlots`, used by the Selected card). New: the banner and the order, following a
choice, the actions, the "just logged" state.

### Backlog

| Item (QSO Details Panel) | Designed as | Proposed answer to its Decide |
|---|---|---|
| The same information as the Selected card, with its buttons | The whole section, and Every kind of selection | **Decided 2026-11-18:** the Map's selection populates QSO Details. **Decided 2026-11-18:** a call typed in the QSO panel shows here and takes precedence. Proposed for what remains: Center and Next Opportunity are unavailable while the Map is closed, and their tooltips say so |
| Right-click toggles for levels of detail | Levels of detail | The five groups above |
| *New:* Lead with a verdict banner; a stated order for a short frame | Design, lines 1 to 8 | — |
| *New:* After Log QSO, show the contact just logged | Verdict | — |

**Decided 2026-11-18:** the Selected card's details are populated in QSO Details, not in a map
overlay. The map's other information (the legend, Situation with its Band conditions and Recent spots,
and the rest) becomes overlays on the map, turned on and off and configured as the overlay items in
BACKLOG.md's Interactive Map Panel section say. Part 2 designs those overlays. With both gone from the
Map's right side, the selected pane goes and the map takes its width.

Still to decide: whether QSO Details opens by itself when it is closed; and whether the panel keeps
the name QSO Details now that it also describes parks, squares and entities.

## Static Map

Slots: the context rail (380 × 309); under the form; least 240 × 160 (since bv-17: its Small size, 180 high, fits); a window of
its own.

### Today

Land at 1:110 m with no borders, a plain 6 × 6 grid, both stations, a straight dashed line between
them (`StaticMapView.mm`), the distance and bearing as a caption, and the spot's card laid over the
map. Its only control is Spot Info. With no contact it shows your station alone.

### Design

| # | Part | Gives up |
|---|---|---|
| 1 | A strip above the map: bearing and distance in the panel's largest type, long path after | Never: moves onto a corner of the map when small |
| 2 | The map: both stations, the path as it travels (a great circle), night shaded | Never |
| 3 | The contact's label | Second |
| 4 | A strip under the map for the spot: what to tune, how old, in this log or not | First |

**Nothing in hand.** Today's contacts as dots with distance rings, and a count in the top strip ("8
QSOs · 5 states · farthest 2,410 km"). In an activation this shows where the signal is landing. The
worked layers, when on, show here.

**Built in part** (bv-17, 2026-12-26, as the owner approved for the views' round 2): a right-click and the frame's ⋯
menu have Size (Small, Medium, Large at about 180, 280 and 420 points high, the frame's divider or the window moved to
fit; or Fill the Frame), Show (the contact, the hunt's spots, your log's QSOs), Overlays (grid squares, countries, US
states, CQ and ITU zones, day and night), Region (follow the contact, the world, a continent, a box dragged) and Copy
Map (USER_GUIDE, The Static Map). The strips, the label, the projections and the clicks below are still to come.

**Options** (control-click, and the ⋯ menu), as first designed:

| Option | Choices | At first |
|---|---|---|
| Outlines | Country borders; states | Borders on; states when the contact is in the US |
| Grid | Off, Fields (FN), Squares (FN31) | Fields |
| Label | Country and flag; park; grid. One line: the call, then the country, or the park when the QSO has one; the grid after it when there is room | Country and flag |
| View | Auto (fit both stations); the world; a continent | Auto while a contact shows; the chosen view when none does |
| Projection | Equirectangular, Mercator, Equal Earth; centred on your station | Equirectangular. The automatic fit applies in each |
| Worked | States, DXCC entities, grid squares, as the Map's History layers shade them | Off |
| Night | On, off | On |
| Size (a window of its own) | Small 240 × 200, Medium 380 × 285, Large 520 × 390 | Medium. In the console the slot sets the size, and the menu says so |

**Centred on your station** is an addition to the backlog's flat projections: an azimuthal
equidistant map, where the direction on the map is the direction to turn the antenna.
`adif::Projection` has Equirectangular, Mercator, Equal Earth and Globe, so it is new code.

**Clicks.** The contact's marker brings QSO Details forward. One of today's dots makes that contact
the one in hand. A double-click centres the Interactive Map there when it is open.

**In the code already:** the land, both stations, great-circle distance, the spot's facts; borders
and states as layers the Interactive Map draws; flags (`adif_flags`); the sun's position
(`adif_sun`). New: the curved path, night shading here, the label, today's contacts, the menu, the
station-centred projection.

### Backlog

| Item (Static Map Panel) | Designed as | Proposed answer to its Decide |
|---|---|---|
| Right-click settings: outlines, a predefined size, worked states, entities and squares | Options: Outlines, Size, Worked | The three sizes above, for a window of its own; all three worked layers, off at first |
| Alternate flat projections | Options: Projection | Mercator and Equal Earth beside Equirectangular, which stays the default; the automatic fit applies in each |
| Accurate geographic boundaries | Options: Outlines | Land50 and Borders50 always; States50 when the contact is in the US |
| High-level grid squares for the grid | Options: Grid | Off, Fields and Squares; Fields at first |
| Show the QSO's information on the map | Design, part 3; Options: Label | One choice at a time; country and flag at first |
| A default region, and the global view | Options: View | Every continent, AS, OC and AN among them. The chosen view applies when no contact shows |
| *New:* Bearing and distance in a strip above the map; the spot in a line under it | Design, parts 1 and 4 | — |
| *New:* The path as a great circle, and night shaded | Design, part 2 | — |
| *New:* With no contact in hand, today's contacts with distance rings | Nothing in hand | — |
| *New:* A projection centred on your station | Options: Projection | To decide: whether to build it |

## Operating Aids

The backlog renames this panel Elmer. This document uses the present name until that item is decided.

Slots: under the form (480 × 160 to 320); the context rail (380 × 200 to 560); a window of its own.

### Today

For the contact in the QSO panel: the style's facts, your QSOs before, the scripts for the mode, then
one to three suggestions, as a List, Cards or a Status Display. Scripts come in two phases (before a
contact, during one). In Chasing, Contest and Portable one suggestion fewer shows than the menu's
label says (BACKLOG.md). In a short frame the top of the list is all that shows.

### Design

Five blocks in a fixed order, each sized by the slot's height.

| Block | Under 120 | 120 to 320 | Over 320 |
|---|---|---|---|
| **Now**: the style's facts as a verdict or a count | One line | Banner or count | Banner or count |
| **Send next**: the scripts | The next one, one line | The next, open; one more | Every step of the exchange; the next open |
| **Before**: your QSOs with the call | — | One line | Up to three, with notes |
| **You might**: suggestions | — | — | The number the menu says |
| **Reference**: the band plan for the band in the form; Q-codes | — | With no contact in hand | With no contact in hand, or on request |

For Everyday, Before leads; for Hunting and Activating, Now leads (the styles until 2026-12-24: Social is Everyday,
Chasing Hunting, Portable and Contest Activating).

**Now, by activity.**

- Activating in a contest: duplicate or not under the contest's rule, what is new (a multiplier), and what the
  exchange still needs.
- Activating: the activation's count as a number and a bar; ready to log or what is missing; saved
  locally or not; synced, or how many wait.
- Hunting: where the call stands among the opportunities, and a warning when the form's frequency or
  mode differs from the spot's. **Split and Fox and Hound** guidance belongs here: when the spot's
  comment or mode shows the station is listening elsewhere, the warning says so and what to do. Its
  wording waits for the backlog item's sources.
- Everyday: nothing; Before takes its place.

**Send next.** The exchange as steps. The next step is open and outlined; the others are a line each.
Scripts are boxed, in the typeface they are sent in, with Copy.

**You might.** Suggestions as plain sentences with Note, Skip and Dismiss, so they cannot be mistaken
for scripts. The number shown is the number the menu says: 1, 2 or 3. When the slot is too short for
them the header says how many are waiting.

**Reference.** With no contact in hand the panel is not empty: it shows the band plan for the band in
the form (mode segments and calling frequencies), and a Q-code list on request. Both need the data
tables the backlog items name.

**Clicks.** A click anywhere on a script copies it. A click on a closed step opens it. Nothing
changes while a key is being typed in the form; the panel updates at the pauses it uses now.

**In the code already:** every fact, script and suggestion; the three looks; the two phases. New: the
blocks and their order, sizing by height, steps within a contact, the count as a bar, the Reference
block.

### Backlog

| Item (Operating Aids → Elmer Panel) | Designed as | Proposed answer to its Decide |
|---|---|---|
| Rename the panel to "Elmer" | Not designed here | — |
| Separate scripted from suggested | Send next; You might | Separate blocks: scripts boxed in the sent typeface, suggestions as sentences. It works in all three looks because it is position and shape, not colour. Q-codes go in Reference |
| Suggestions: inconsistent count, vague menu | You might | Make the count match the label; "Suggestions at once: Off, 1, 2, 3" |
| Guidance for split and Fox and Hound | Now, Chasing | A warning in Now when the spot shows it; the topic's text in You might |
| Band plan details | Reference | Shown for the band in the form when no contact is in hand |
| A chat-bot-style virtual Elmer | Not designed here | The tall slot (over 320) is where it would live |
| *New:* The aids as blocks in a fixed order, sized by the panel's height | Design | — |
| *New:* The exchange as steps, the next one open | Send next | To decide: whether copying a script moves to the next step by itself |
| *New:* An activation's progress as a count and a bar | Now, Portable | — |

To decide, beyond the backlog: whether the contest block shows QSOs per band (the Contest window
lists them today).

**Built** (2026-12-15, the windowing spike's Proof, base73; `elmer2-report.md`), with the owner's answers to the
preview's sheet: copying a step opens the next; no QSOs per band in a contest's Now; Dismiss for good; new suggestions
in the list's order; the twenty Q-codes the IARU lists; Portable's scripts in the order they are sent; and a least
height of 90 points. One answer changed what was built: **Off** in Suggestions at once hides only You might and the
header's count, and the other blocks stay. Built otherwise than above:

- Now in a contest says nothing about what is new: the code knows no contest's multipliers. It says what it knows: a
  duplicate or not and under which rule, what is still to copy, and what the lookup filled, so has still to be heard.
- Everyday under 120 points: Before takes Now's place, then the next script.
- Before has no heading of its own; its first line starts with "Before". Headings show over 320 points alone.
- From 120 to 320 points, the facts after the first share two lines at most; their tooltip has each in full.
- No bar before an activation's first QSO.
- Previous QSOs' "The Last Ten" still lists ten in a tall panel: the menu's choice wins over the design's three.
- Portable's scripts changed order (the report first, then park to park and the thanks, then Your station and Your
  weather), which the design didn't ask for.
- The panel opens 360 by 440 points in a window of its own, so that every block shows at first; a size already kept
  is left alone. Its least height is 90 points in a window and in a console frame.
- Where nobody sees the suggestions (a short panel, or a closed one) they are chosen again at every change. Those seen
  go to the back when new ones come, whether the panel shows the new ones or not.
- The panel updates once a call settles: when the lookup answers, or CALL is left.
- In the console the styles' layouts give the panel 20 to 30 percent of the height, so it mostly shows its middle form.

## What part 1 changes in the frames' sizes

| Frame, at 1470 × 900 | Stencil plan | With these presentations |
|---|---|---|
| QSO, everyday | 480 × 510 | 480 × 450 |
| QSO, activation | 480 × 690, nothing under it but Clocks | 480 × 390, with the newest rows of the log and Clocks under it |
| QSO Details in the context rail | 380 × 260 | 380 × 276, every line through QSL |
| Operating Aids, Portable | 380 × 221 | The count, sync state and two scripts |

## Order of work

Each can be built and released by itself; none needs the stencils. All of it waits for the windowing
spike, as the backlog does.

1. QSO Details: the banner, the order, the entity's bands. Small, and most of it exists.
2. QSO: the grouped display, the foot's status line, the program presets. The largest change, and the
   one that frees the most room.
3. Operating Aids: the blocks and sizing by height; then the count fix, Reference.
4. Static Map: the strips, the label and the menu first; the path, night and today's contacts next;
   the station-centred projection last.
5. One contact in hand across panels, which the stencils' glance path depends on.

## Part 2: the tables, Clocks and the Interactive Map

Added 2026-11-18. The same rules apply. Sizes are from the screenshots and from the columns' widths
in the code (`Panels/LogTable/LogTable.mm`, `Panels/Spots/ActivationsSpots.mm`,
`Panels/SyncActivity/SyncActivity.mm`).

Two corrections to earlier boards and to the stencil plan, found while checking these panels:

- **The Spots panel lists activators only** (POTA, WWFF, Spothole's programs, ClubsOTA). DX
  cluster spots are in the Interactive Map's own list. The Chasing and Contest boards drew DX spots
  in this panel, which it cannot show today. A new backlog item proposes adding them. (Since bv-14 the panel is the
  hunt: the DX cluster's spots are listed with the activators.)
- **Sync Activity's ports and watched files moved to Settings → Applications.** It now has five
  option rows, a headline and a status line above its table, about 200 points, and its columns are
  about 830 wide. The earlier figure came from an older screenshot.

## Log Table

Slots: the strip under the flexible area (240 to 300 high); under the form (480 wide); the flexible
area itself; Compact; a window of its own.

### Today

A filter row with a count; a status line that carries four lines of instructions, and also errors
and warnings; the table; six buttons and Close. About 145 points of controls. A right-click on a
heading ticks columns; there are no named views. Selecting a row shows that record in the editor.
Rows always alternate colour.

### Design

Three presentations, chosen by the frame's height and whether it is the layout's main panel.

| Presentation | Where | Shows |
|---|---|---|
| **Rows** | A strip; under the form; any frame under about 320 high | The heading and the rows, newest first. Nothing else. A warning or error takes one line above the heading only while there is one |
| **Rows and filter** | A flexible area shared with another panel | The same, with the filter as a field in the frame's header |
| **Full** | The layout's main panel; a window of its own | Filter row, table, buttons, as now. The instructions move behind a help button; the line stays for errors and warnings |

**Views.** A view is a named set of columns and a sort. A layout names the view its Log Table uses;
a right-click on the headings chooses another.

| View | Columns | For |
|---|---|---|
| Recent | TIME_ON, CALL, BAND, MODE, and one more that follows the layout (COUNTRY, SIG_INFO, or the exchange) | Under the form, 480 wide |
| Logging | #, QSO_DATE, TIME_ON, CALL, BAND, MODE, RST_SENT, RST_RCVD, NAME, GRIDSQUARE | The strip under the Map |
| Activation | TIME_ON, CALL, BAND, MODE, RST_SENT, RST_RCVD, STATE, SIG_INFO | Activations |
| Contest | TIME_ON, CALL, BAND, MODE, and the contest's exchange as sent and received | Contests |
| QSL | QSO_DATE, CALL, BAND, MODE, the upload and confirmation fields the log has, LoTW (last upload) | Log care |
| Check | #, QSO_DATE, TIME_ON, CALL, BAND, MODE, and Problems | Log care |
| The log's fields | As now | Editing everything |

**Marks on rows**, in every presentation:

- **The row just logged** is marked until the next call is typed (step 6 of the glance path).
- **Your earlier QSOs with the call in hand.** As a call is typed, the rows with that call come to
  the top under a line ("With K1ABC: 4"), and the newest rows follow. Contest loggers do this in a
  second pane; here it is the same table.
- **Problems.** A row the checker faults has a mark with the count; pointing at it says what is
  wrong; **Problems only** in the heading's menu keeps those rows. This gives log care its list of
  problems inside the table, beside where they are fixed.

**Clicks and keys.** As now: a click makes a cell active and shows the record in the editor; type or
Return to edit; a double-click on # goes to the record. New: the row chosen becomes the contact in
hand, so QSO Details describes that QSO.

**Gives up, as the frame gets shorter:** the buttons; the instructions; the filter row (to the
header); then columns from the right as it gets narrower. Never the heading or the newest rows.

**Format** (the heading's menu): banding on or off; grid lines; text size small, medium or large.

### Backlog

| Item (Log Panel) | Designed as | Proposed answer to its Decide |
|---|---|---|
| Hide the filter, buttons and instructions | The three presentations | Hide only the instructions; the line stays for errors and warnings. In Rows the frame's close button and Escape close it |
| Predefined views, standalone and within a layout | Views | The seven above; a layout names its view |
| Format options | Format | Banding, grid lines, text size. Editing stays as it is: no single-click editing |
| The Log Table as a full display within Nextpad++ | Not designed here | The Full presentation is what would dock; the sidebar would be the QSO panel |
| *New:* Mark the row just logged, and bring your earlier QSOs with the call in hand to the top | Marks on rows | — |
| *New:* Mark rows with problems, and offer Problems only | Marks on rows | **Decided 2026-11-18:** kept. It takes the place of a separate Problems panel |

## Spots

Slots: the strip (300 high, the flexible area's width); half of a flexible area (about 608 × 395);
the context rail (380 wide, tall); a window of its own.

### Today

An option row (program, activity, filter, band, mode), a status line, a ten-column table about 1,010
wide (UTC, Activator, kHz, Mode, Reference, Name, Area / Program, Worked, LoTW, Comments), and
Refresh, Use in New QSO and Close. It lists activators from POTA, WWFF, Spothole or ClubsOTA. A
double-click or Return fills the QSO panel.

### Design

**Columns by width**, unless you choose a set (this is the backlog's "vertical and horizontal"):

| Width | Columns |
|---|---|
| Under 500 ("vertical") | kHz, Activator, Mode, Age, with Worked as a mark before the call |
| 500 to 800 | UTC, Activator, kHz, Mode, Reference, Worked |
| Over 800 ("horizontal") | All ten |

**Rows only** in a strip or a half: the heading and rows. The filters in force are named in the
frame's header ("POTA · 20m · CW · 3 spots · 1 min ago"), and a click there opens them.

**The band display.** A ruler of one band with the spots as marks on it, the mark's shape and colour
saying what Worked says (new, worked, worked today). Mode segments are shaded faintly when the band
plan's table exists. A line marks the frequency the radio is tuned to, with its readout, when a radio
is connected; a stale reading hides the line.

- In a wide frame it is a strip above the table, about 48 high.
- In a tall narrow frame (the context rail) it is the whole panel, running top to bottom with each
  call beside its mark: the band map of a contest logger.
- It shows the band of the radio, else the band filter's, else the band in the form. **All bands**
  stacks one short ruler for each band that has spots.
- A click on a mark chooses its row, and the reverse.

**Sources.** Today, programs only. Proposed: **DX spots**, the ones the Map's feeds already have,
as another choice in the program menu, ranked as the Map's list ranks them with its "Why it matters"
column. Then the ranked list can sit in a slot of its own with all its columns, and the Map's list
can stay hidden.

**Clicks.** One click chooses the spot: it becomes the contact in hand, so QSO Details shows it and
the Map selects it. A double-click or Return puts it in the QSO panel, as now.

**Gives up:** the buttons; the status line (to the header); the option row (to the header); the band
strip; then columns by width.

### Backlog

| Item (Spots Panel) | Designed as | Proposed answer to its Decide |
|---|---|---|
| Vertical and horizontal orientation | Columns by width | Column sets, chosen by the frame's width unless you choose one; the choice is kept with the layout |
| Hide the filter, dropdowns, heading and buttons | Rows only | "Description heading" taken as the status line. The source stays reachable from the header's summary; Use in New QSO by double-click and Return |
| A frequency and band display with markers | The band display | The band of the radio, else the filter's; the marks by Worked; a click chooses the row |
| A marker for the tuned frequency | The band display | Hidden when no radio is connected or the reading is stale; shown in the band display only |
| *New:* DX spots as a source, ranked as the Map's list | Sources | **Decided 2026-11-18:** kept. A layout with the Map uses the Map's own list until it exists |

## Sync Activity

Slots: the strip (240 to 330 high); the flexible area in Compact; a window of its own.

### Today

Five option rows (Add QSOs to; Listens to; Show; Sync; Start when Nextpad++ starts), a headline, a
status line, an eight-column table about 830 wide, and buttons. About 200 points before the first
row.

### Design

| # | Part | Gives up |
|---|---|---|
| 1 | **The headline**, as a state and a count: "Listening: WSJT-X, N1MM · 3 added today · 8 waiting to sync" | Never; it moves to the frame's header in a short frame |
| 2 | **Sync**, a line for each online logbook: waiting, sent, or stopped and why; Send Now. Also when confirmations were last downloaded, which the Map's header shows today | Third |
| 3 | **The table**, newest first. Result is a mark and a word: Added, Already in the log, Queued, Not logged | Never |
| 4 | **Show**: the applications as chips with their dots and counts | Second |
| 5 | **Set-up**: Add QSOs to, Listens to, Start when Nextpad++ starts, folded to one line ("▸ Adding to station.adi · 3 applications") | First: folded whenever it is listening and nothing needs attention |

**Columns by width:** under 600: Arrived, Call, Band, Mode, Result as its mark. Over 600: all eight.

**Follow arrivals** (a tick in its menu): each QSO that arrives becomes the contact in hand, so QSO
Details, the Static Map and the Interactive Map's marker show the station just worked in WSJT-X.
Without it the context panels have nothing to show in digital modes.

**Clicks.** A row chosen becomes the contact in hand. A double-click goes to its record, as now.

### Backlog

A new section, Sync Activity Panel, was added to BACKLOG.md for these.

| Item | Designed as | Proposed answer to its Decide |
|---|---|---|
| Move the QSL sync status to the Sync panel (Interactive Map Panel) | Part 2 above | The Map's header drops the button; Sync Activity shows it, with the link to Uploads & Confirmations |
| *New:* Fold the set-up rows to one line while listening | Part 5 | — |
| *New:* The result as a mark and a word; fewer columns in a narrow frame | Parts 3, and Columns by width | — |
| *New:* Follow arrivals | Follow arrivals | **Decided 2026-11-18:** kept. To decide: on or off at first |

## Clocks

Slots: under the form (480 × about 100); the foot of the context rail (380 × 100 to 150); a window
of its own.

### Today

A tile for each clock, as many to a row as fit, each with its own style, colour, size and date. In a
frame too short for its rows the lower rows are out of sight.

### Design

**Fit one row.** In a frame with room for one row, the tiles shrink to fit it rather than wrap:

1. The date goes.
2. The label drops to its short form (UTC, CST, TYO).
3. Clocks beyond those that fit go, the last added first. UTC is always first and always stays.
4. Under about 60 high: one line of text, "21:00:36 UTC · 15:00 CST".

Seconds stay as long as there is a tile: digital modes are worked to the second.

**More kinds of tile** (decided 2026-11-18: all three):

- **Their time**: the local time of the contact in hand, named with the call. QSO Details has the
  fact; here it is beside your own clocks.
- **The sun at your station**: rise, set, and when the grey line is over you. The Map's Situation
  card works this out today.
- **QSO timer**: how long the contact has run, and the time to the next identification. Operating
  Aids already reminds you to identify every ten minutes in a long contact.

### Backlog

A new section, Clocks Panel, was added to BACKLOG.md for these.

| Item | Designed as | Proposed answer to its Decide |
|---|---|---|
| *New:* Fit the clocks to one row in a short frame | Fit one row | — |
| *New:* Tiles for the contact's time, the sun at your station, and a QSO timer | More kinds of tile | **Decided 2026-11-18:** all three kept |

## Interactive Map

Slots: the flexible area of stencils A and B, when it has about 900 × 600; a tab behind a table when
it does not; a window of its own.

### Today

A header (the log, space weather, QSL synced, Find, the bell, Map Appearance, export, Settings,
Help); a toolbar that wraps (the sidebar button, the styles, the workflows, seven panel buttons, the
list and selected-panel buttons); the filters with their tags and three more buttons; the sidebar,
in cards; the map, with its zoom bar, legend and scale; the list under it; the selected panel on the
right, in cards (Selected, Situation, Awards); and a status bar. In a console frame 800 wide the
header and toolbars take about 230 points.

### Decided so far

- What is selected populates QSO Details. The Selected card leaves the Map.
- The legend and the Map's other information become overlays.
- The contact in the QSO panel is marked on the map. The map never zooms to it. When the contact is
  outside the view the map jumps to where it can be seen, at the same zoom. The marker goes where
  the QSO's details put the contact as they fill in.

### Design

**The bars, by where the Map is.**

| Where | Bars | Height |
|---|---|---|
| A window of its own, wide | Header, toolbar, filters, as now, in the three groups the windowing document asks for | About 130 |
| A console frame | One row: the styles and workflows; **Filters (3) ▾**, with the tags of those in force; a menu for the rest. The panel buttons are on the console's bar | About 38 |
| Focus Map | None. The search and the overlays stay. A key, the Panels menu and the frame's ⋯ menu bring the bars back | 0 |

In the two-column layout on a laptop this takes the map area from about 446 points high to about
516, and to about 756 with the strip closed.

**Overlays.** Everything laid over the map is an overlay, and they all behave alike.

| Overlay | Shows | At first |
|---|---|---|
| Zoom | +, the zoom, −, Home, Fit Log, World; and 1×, 2.5×, 4× | Top left. Always on |
| Search | Find a call, grid, entity or park (⌘F) | Top centre |
| Legend | In pieces: Spots; Markers; Colour; Sun. A click on an entry hides or shows that kind | Top right, as one stack |
| Wanted now | The spots you most need, best first; a click selects one | Off in a console frame; on in a window |
| Band conditions | A row for each band: stations spotted, heard near you, best report; a click filters to the band | Off |
| Recent spots | The five newest | Off |
| The log at a glance | Squares, entities, states and parks, worked and confirmed; today's QSOs | Off |
| The sun at your station | Height, next rise or set, the grey line | Off |
| Spot rate | Spots a minute and the five-minute average | Off |
| Awards (History) | Each award's count and bar | Off. To decide whether it is one |
| Scale | The distance scale | Bottom left. Always on |

- **On and off:** each is a row in the sidebar's Layers card, in a group "On the map", kept with the
  other layers and with Quick Views.
- **Where:** drag one by its title to any of eight places: the four corners and the middle of each
  edge. Two in one place stack. None may sit over the zoom bar or the search.
- **How much:** each is 240 to 280 wide and can be folded to its title. Together they may cover no
  more than a third of the map; past that the newest folds itself. In a console frame under about
  700 wide they all start folded.
- **Look:** a translucent surface (the windowing document's native adoption: `NSVisualEffectView`,
  and glass on macOS 26), plain when Reduce Transparency is on. Night Mode applies.
- **Reach:** each has a menu command, and VoiceOver reads them as a group after the map.

**The contact in hand, on the map.**

- A marker of its own kind: a ring about the point, the call beside it, and the legend's Markers
  piece names it.
- Placed by the best location known, in this order: LAT and LON; GRIDSQUARE; the park or summit
  referenced; the lookup's grid; its spot; its country, roughly. A place known only by country is
  drawn hollow, with "about" before the call.
- The map never zooms to it. If it is outside the view, the map moves the least that brings it in
  with a margin, at the same zoom, once the place has settled. If it is in view, the map stays
  still.
- After Log QSO it becomes an ordinary contact marker.

**Built** (2026-12-15, the windowing spike's Proof, base73; `mapqso-report.md`), with the owner's four answers as
built: the least move, no line from your station, a park before the callbook, and a row of its own in the Layers
card (**New QSO**, under Places, on at first). Built otherwise than above:

- The marker has a legend section of its own, **New QSO**, shown while the QSO panel is open, not a line in a
  Markers piece.
- The callbook's LAT and LON count before its grid (the same answer, finer). The Static Map uses the same order, so
  its caption shows degrees where it showed the grid.
- After Log QSO the marker goes and the log's own marks show the QSO. Where the Map's filters hide it, nothing
  stands in for it.
- No animation, for anyone. A move missed while the map is being dragged or pressed is dropped, not kept for later.
- The ring is kept clear of the legend, the zoom bar and the other boxes; its call's tag may still lie under the
  legend.

**Selecting.** A click on the map selects, as now. What is selected shows in QSO Details, the list's
Selected tab lists its QSOs, and the status bar describes what is under the pointer.

**The list and the sidebar** stay panes of the Map. A layout records whether each shows. Beside a
table in a strip the list is hidden, as now.

**The header's other items.** QSL synced goes to Sync Activity. Settings leaves the header (the
windowing document's G7). Save View, Copy Map and Focus Map join the top row, in its trailing group
or its menu, and give way in that order as the frame narrows.

### Backlog

| Item (Interactive Map Panel) | Designed as | Proposed answer to its Decide |
|---|---|---|
| The legend configurable, as another layer | Overlays: Legend; On and off | Its settings move from Map Appearance into the layer |
| The cards as map overlays | Overlays | **Decided:** Selected goes to QSO Details. Proposed: Wanted now, Band conditions, Recent spots, The log at a glance and The sun at your station are each an overlay; sizes and places as above |
| Search at the top centre | Overlays: Search | An overlay on the map's top edge, clear of the zoom bar and the legend |
| QSL sync status to the Sync panel | Sync Activity, part 2 | The header drops the button |
| Blend the toolbar's dividers | Not a design matter | Build as written, with a theme token |
| The buttons after the filters up to the top toolbar | The bars | In the top row's trailing group; they give way Copy Map, Save View, Focus Map last |
| The legend in pieces that can be dragged | Overlays: Legend; Where | Four pieces: Spots, Markers, Colour, Sun; the eight places |
| Quick zoom 1×, 2.5×, 4× | Overlays: Zoom | 1× is World; the buttons zoom about the map's centre |
| A star sky | Not designed here | — |
| An overlay for network speed | Overlays: Spot rate | The spot rate as an overlay (the item's option a) |
| An overlay for propagation and band conditions | Overlays: Band conditions | The spots' band conditions now; a drawn status waits for the Band Conditions and Propagation panels |
| Hide the top two toolbars | The bars: Focus Map | A key, the Panels menu and the ⋯ menu bring them back |
| A VOACAP overlay | Not designed here | Waits for the engine |
| Mark the contact in the QSO panel | The contact in hand, on the map | **Decided** as above. Proposed: the least move with a margin; still when in view |
| *New:* One row of bars when the Map is in a console frame | The bars | — |
| *New:* One behaviour for every overlay | Overlays | To decide: whether positions are kept for each workflow or for the Map as a whole |

## New panels

Band Conditions and Propagation are items in BACKLOG.md (New Panels). They are designed here so that
they arrive fitting the slots and the rules; the data and the engine are still theirs to decide.

One of them is observed and one is predicted, and each says which in its header. The Band conditions
overlay on the Map and the Band Conditions panel show the same rows from one source.

### Band Conditions

Slots: the context rail (380 × about 310); a strip (the bands across, about 120 high); an overlay on
the Map.

**Today:** the Map's Band conditions card lists, for each band, stations spotted, those heard within
1,500 km of you, and the best report. It has no status word.

| # | Part | Gives up |
|---|---|---|
| 1 | The best band now, in the largest type: "20m · Good · 7 heard near you, +18 dB" | Never; it is also the frame header's state |
| 2 | A row for each band, 160 m to 10 m (6 m when it has spots): the status as a mark and a word (▲ Good, ● Fair, ▼ Poor, — no reports); heard near you; best report; spotted anywhere. The band in the form is outlined | Columns from the right, then bands with no reports |
| 3 | Space weather: solar flux, K and A, with their age | First |

- **Status** (a proposal for the item's Decide): from stations heard within 1,500 km of you in the
  last 15 minutes. Good: five or more. Fair: one to four. Poor: spotted elsewhere, none heard near
  you. No reports: nothing spotted.
- **Clicks:** a band's row filters the Map and the spots to that band; again for every band. It never
  changes the band in the form.
- **Observed**, and says so: "From spots, last 15 minutes".

### Propagation

Slots: a strip (the flexible area's width × about 240); the flexible area; the context rail, in its
short form.

**Today:** none. It needs a local prediction engine (BACKLOG.md: voacap.com's terms rule out
automated access).

| # | Part | Gives up |
|---|---|---|
| 1 | The path: from your station to the contact in hand, else to a place you choose. "To Germany · 7,086 km · 42°" | Never; it is the header's state |
| 2 | The best bands now, and the next change: "Best now: 17m, 20m · 40m opens about 22:00" | Never |
| 3 | The chart: a row for each band, a column for each UTC hour; each cell's shade and, when there is room, its figure, give the predicted reliability; the present hour is outlined; MUF and LUF are lines across it | To the present hour's column alone, as bars, in the context rail |
| 4 | What it is: "Predicted", the model, the month and the solar figures used | Last |

- **It follows the contact in hand** (rule 1), so typing a call or choosing a spot shows the path to
  that station.
- **Clicks:** an hour shows that hour's figures. Nothing changes the form.
- Without the engine the panel is not offered.

## Empty and failing states

A panel with nothing to show says what it is waiting for and how to give it that, in one line with
one action. A failure names its source and the age of whatever is still shown. Neither uses an alert.

| Panel | Nothing yet | When something fails |
|---|---|---|
| QSO | No log open: "Open a log to start logging", with Open Log…. A log open: the empty form, the keyboard in CALL | The lookup: one line under the call ("QRZ.com is not answering; country data used"). A log that cannot be written: the foot says why and what repairs it, and Log QSO is unavailable |
| QSO Details | "No contact in hand. Type a call, or choose a spot or a row." Under it, the log at a glance: today's QSOs and what was new | A lookup still asking: "asking QRZ.com…" on its line, the rest shown as it arrives. Look up off: the facts it has, marked "from country data" |
| Static Map | Today's contacts with distance rings | No place for your station: "Set Your Station's grid", with the link |
| Operating Aids | Before a contact: the calling scripts and Reference. No QSO panel open: why there are none (built otherwise: the activity follows what you are doing, 2026-12-24) | — |
| Log Table | An empty log: the heading and "No QSOs yet. The first one you log appears here." A filter with no match: "No rows match", with Clear | Not the document in front, read-only, or structurally broken: one line above the heading saying which and what repairs it; the rows still show |
| Spots | "No spots on 20m CW now", with Widen the Filters | Offline Mode: "Offline Mode is on: no spots". A source not answering: the spots it last gave, with their age and the source's name |
| Sync Activity | Not started: the set-up open and Start. Listening, nothing arrived: "Listening. Nothing has arrived yet." | A program needing attention, or a logbook stopped: the state turns to a warning and names it |
| Interactive Map | No spots: the status bar says so, as now | A feed not answering: the status bar's dot and name, as now; overlays that depend on it say "no reports" |
| A slot | Nothing drawn. With Show Empty Slots, or during a drag: an outline, its kind, and Add | — |

## Appearances and languages

Everything above is drawn dark. The design must hold in the others without change of layout.

| Appearance | What changes |
|---|---|
| Light | The same tokens (`theme::fine`, `warning`, `error`, `faint`, `styleAccent`); banners are pale fills with dark text, 4.5 : 1 or better |
| Increase Contrast | Banners and marks gain a solid edge; no meaning rests on a tint |
| Night Mode | Red shades only. A verdict is told by its symbol, its word and its fill (solid, outlined, dashed), never by hue. The entity's bands: confirmed filled, worked outlined, open plain |

This is why rule 8 asks for a symbol and a word on every verdict, and why the marks on rows and on
the band display differ in shape as well as colour.

**Languages** (German, Spanish, French, Japanese, Korean):

- A verdict banner wraps to a second line. It is never cut short.
- A frame header's state is cut in the middle, with the whole of it in the tooltip.
- The form's status line is cut at its end, with the whole of it in the tooltip; Log QSO keeps its
  place at the trailing edge.
- The form's labels are ADIF field names, which are not translated, so the label column is the same
  width in every language. That is one reason to keep them.
- `lang_layout` should run over each presentation, as it does over the windows today.

## Outside the console

A panel in a window of its own presents itself by its window's size, by the same rules as in a frame.
A layout can keep a panel in its own window, with the window's place: the Interactive Map on a second
display, say. The contact in hand is shared by every panel wherever it is.
LAYOUT_STENCILS_PLAN.md (Outside the console) has the rest.

## What this changes in the stencil plan

LAYOUT_STENCILS_PLAN.md's third revision (2026-11-18) carries all of it: the shorter QSO form, one row
of bars on the Map and no selected pane, the Map's own list for DX spots until they are a source in
the Spots panel, problems as marks in the Log Table, and Sync Activity's folded set-up.
