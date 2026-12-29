# ADIF Lint user guide

ADIF Lint checks and repairs amateur-radio logs in ADIF 3.1.8 ADI format in Nextpad++ on
macOS, and adds logging, activations, spots, a map, uploads and confirmations around them. This guide
describes every window and option; the [README](../README.md) covers installing.

Every command is on the **Plugins → ADIF Lint** menu, grouped under **Views** (World Map, Operating, Logbook and
Activation: [the views](#the-views) of ADIF Lint's window), **Logging & Operating**
(Start Logging, Start Activation..., Start Contest..., and the **Layout Options** and **Panels** submenus),
**Map & Spots** (Map & Explorer..., On the Air Map..., Spots & Hunting..., and the **Interactive Map** submenu of the Map's own
commands), **Validate & Repair** (Check Log..., Next Problem, Previous Problem, Fix Field Lengths), the submenus
**Edit & Transform**, **Organize & Manage Logs**, **Explore & Analyze** and **QSL & Integrations**, and **Help & About**
(Settings..., then About ADIF Lint...). Four switches are in Settings, not in the menu: **Check .adi files while typing
(problem marks)** and **Record Panel** under Editor, **Offline Mode** and **Night Mode** under General. Nextpad++'s
Shortcut Mapper can give each of them a key.
**Reformat Log**, under Edit & Transform, opens the two layout commands in a submenu. New QSO, Log
Table, Check Log and Spots also have buttons on Nextpad++'s toolbar; New QSO is not in the menu (Start Logging and
its toolbar button open it). **Import...** and **Export...** open the window you used last, and the pop-up menu at the
top of each switches to the others; **Enrich Log...** opens on the source you used last; **Uploads & Confirmations...**
lists the services and opens each one's upload window. Every change a command
makes to your log is one undo step, and nothing is saved to disk until you save the file.

The windows the commands open (Check Log, Bulk Edit, Import, Export, Enrich Log and the rest) are normal windows: they
go behind Nextpad++'s window when you click there and come in front when you click them, minimise to the Dock, and
show in Mission Control and when you cycle windows with ⌘`. Each opens where you left it, at the size you left it, also
after you start Nextpad++ again (the first time, in the middle of the screen). If its display is gone, it opens on the
one you have. With Nextpad++, ADIF Lint's window or the Map's own window full
screen, these windows, Clocks and the panels' own windows open on its space. A file to open or save is chosen in a
sheet, a panel that slides down from the window you asked in, so only that window waits; **Open Log...** and
**Save Log As...**, which have no window of their own, show theirs on its own.

**Getting started** (ten minutes)

1. Open an `.adi` file in Nextpad++: problems are marked as you type
   ([Checking and repairing a log](#checking-and-repairing-a-log)).
2. **Check Log...** lists every problem with its repair; tick the ones to make and press **Repair
   Ticked**.
   **Fix Field Lengths** corrects the ADIF data lengths in one go.
3. **Settings...** → **Station & Profiles** → **Your Station**: your callsign and grid square. The lookup, the map, the
   distances and Only DX all start from them ([Settings](#settings)).
4. **Start Logging** opens ADIF Lint's window in its **Operating** view; log a contact in the QSO panel and press Return
   ([Log a contact](#log-a-contact)).
5. The **World Map** view (⌘1) shows where you've worked, and in **On the Air** who is on the air now ([Interactive Map](#interactive-map)).
6. **Uploads & Confirmations...** uploads your QSOs and downloads confirmations
   ([Uploading and confirmations](#uploading-and-confirmations)).

The [Step by step](#step-by-step) chapter walks through the common tasks; the chapters after it
describe every window and option.

**Contents**

- [Step by step](#step-by-step): [log a contact](#log-a-contact),
  [arrange the Operating view](#arrange-the-operating-view-your-way), [hunt DX](#hunt-dx),
  [hunt parks](#hunt-parks-pota), [activate a park](#activate-a-park),
  [see who hears you](#see-who-hears-you), [keep time](#keep-time-in-several-places),
  [“Elmer” Operating Aids](#use-elmer-operating-aids-in-a-ragchew)
- [Checking and repairing a log](#checking-and-repairing-a-log):
  [what is checked](#what-is-checked), [bytes or characters?](#bytes-or-characters)
- [Logging with the QSO panel](#logging-with-the-qso-panel): [choosing the fields](#choosing-the-fields),
  [looking up the call](#looking-up-the-call), [contests and Field Day](#contests-and-field-day)
- [The views](#the-views)
- [The Operating view](#the-operating-view): [the panels](#the-panels), [layouts](#layouts),
  [frames, tabs and regions](#frames-tabs-and-regions), [QSO Details](#qso-details),
  [the Static Map](#the-static-map), [Clocks](#clocks)
- [Station profiles and activations](#station-profiles-and-activations)
- [Sync Activity: QSOs from WSJT-X and other programs](#sync-activity-qsos-from-wsjt-x-and-other-programs):
  [setting up the other programs](#setting-up-the-other-programs)
- [Spots](#spots)
- [Log Table, Summary and Worked Before](#log-table-summary-and-worked-before)
- [Interactive Map](#interactive-map): [layers](#layers-worked-all-and-labels), [filters](#filters),
  [spots](#spots-on-the-map), [contacts and their places](#contacts-and-their-places),
  [overlays](#overlays), [colours](#colours), [projections and the globe](#projections-and-the-globe),
  [moving around](#moving-around), [the list](#the-list-the-qsos-chosen-and-whats-in-view),
  [the selected panel](#the-selected-panel-and-the-situation),
  [space weather and propagation](#space-weather-and-propagation), [the watch list](#the-watch-list),
  [Map Detail](#map-detail-streets-and-buildings), [Map Display and export](#map-display-and-export)
- [Activations: POTA, WWFF and SOTA](#activations-pota-wwff-and-sota)
- [Editing the whole log](#editing-the-whole-log): [Sort and Organize](#sort-and-organize)
- [Importing and exporting](#importing-and-exporting)
- [Importing from LoTW, QRZ.com Logbook and eQSL](#importing-from-lotw-qrzcom-logbook-and-eqsl)
- [Uploading and confirmations](#uploading-and-confirmations)
- [Awards](#awards)
- [Enrich](#enrich)
- [Settings](#settings): [offline mode](#offline-mode), [night mode](#night-mode), [language](#language)
- [Command line](#command-line)
- [Limits](#limits)

*The screenshots come from the test suite, with sample data.*

## Step by step

Each walkthrough is a task from start to finish, with links to where its windows are described.

### Log a contact

1. Open your log (or a new, empty `.adi` file) and choose **Start Logging**. The Operating
   view opens in its **Map Focus** layout: the Map, the QSO panel beside it.
2. In the QSO panel, type the call. **Look up** (country data at first, or QRZ.com or HamQTH with an
   account that is switched on in Settings) fills what it can: the country, zones and continent, and from a callbook
   the name, QTH and grid.
3. Check **QSO Details** for who it is and why the contact is worth having: a new DXCC, band or
   mode, a park you haven't hunted, a duplicate. No QSO Details in the view? The QSO panel's **View Contact
   Details** opens it.
4. Fill in the band (or frequency), mode and reports. The date and time are the current UTC
   time when you log, unless you untick **Now** (for a paper log).
5. Press **Log QSO** (Return). The record is added to the log in its own layout, the Map selects it
   (as the Log Table does, wherever it is open), and the QSO panel is ready for the next call. Save the file when you're
   done (⌘S).

See [Logging with the QSO panel](#logging-with-the-qso-panel) and [The Operating view](#the-operating-view).

### Arrange the Operating view your way

1. Choose a starting layout in **Layout Options**: say **All-in-One** (the Map over the log and the spots, the
   QSO panel on the right).
2. Add a panel where you want it: drag its button from the toolbar onto a frame, as you drag a frame
   (below). Or in the QSO panel's frame, **⋯ → Split Down ▸ QSO Details** puts QSO Details under the QSO
   panel, the two sharing its room; **Split Right** puts it beside instead. From the keyboard, **Panels ▸
   Place ▸ QSO Details ▸ Below QSO** does the same.
3. Move frames by dragging their headers: onto another frame's **edge** to go beside it on that
   side, onto its **header** to become a tab there, onto its **middle** to swap. **⋯ → Move
   Frame** puts a frame along an edge of the window, the whole height or width.
4. Turn a pair of frames: **⋯ → Side by Side** or **One Above the Other**.
5. Drag the dividers to size the frames. Close what you don't need: it comes back in the same
   place when you open it again.
6. The layout keeps all of it, and where you put the panels you open in windows of their own. Choose another layout
   and come back: it's as you left it.
   **Restore Default Layout** brings back the original; **Save Layout As…** keeps yours under a name.

See [Frames, tabs and regions](#frames-tabs-and-regions).

### Hunt DX

1. Choose **Spots & Hunting...**: the Operating view's Spots Focus layout, with the **Spots** panel and the Map.
2. In the Spots panel's **Hunt** row, tick **DX** (the DX cluster's spots of stations outside your DXCC entity) and
   choose **Needed first**: the stations that bring your log a new DXCC entity, then a new band, then a new mode, come
   first, marked in the **Needed** column. **Needed only** leaves out the rest.
3. Click a band in the band strip to see only it; the Map's band filter follows, and the Map's **On the Air** shows the
   same hunt, its sidebar's **Hunt** card ticked the same.
4. Choose a station in the table: the Map chooses it too and shows it, with why it's worth working. **⌥⌘G** (**Next
   Opportunity**) on the Map steps through the opportunities, best first.
5. Double-click it, or **Use in New QSO**, to copy it into the QSO panel. The **Static Map** shows the station and
   you. “Elmer” Operating Aids are for **Hunting** while the call is one the hunt shows.

![Spots & Hunting: the Spots panel's Hunt row with All, Needed first and Needed only, its band strip and Needed column, under the Map's On the Air with the same hunt in its Hunt card](images/hunting.png)

See [Spots](#spots), [Opportunities](#opportunities) and [Spots on the map](#spots-on-the-map).

### Hunt parks (POTA)

1. In the Spots panel (or the Map's **Hunt** card, On the Air), tick **POTA**: the POTA activators on the air now,
   from pota.app. **WWFF** adds World Wide Flora & Fauna's, from spots.wwff.co.
2. The **Needed** column says **NEW park** (or **NEW reference** for WWFF) for one you haven't hunted, and **Needed
   first** puts those first; **Needed only** keeps only them.
3. On the Map their badges say what each park is for you: **light blue** a park you haven't hunted, **green** one you
   have. Click one for its park, how fresh the spot is, and the spotter's comment.
4. **Use in New QSO** (or **New QSO** on the Map) copies the activator, frequency, mode and park (POTA_REF, SIG and
   SIG_INFO) into the QSO panel; the lookup says whether the park is new to you.
5. Activating yourself? Tick **Park-to-Park** (or its button in the Activation view's toolbar): other parks'
   activators, the parks you haven't hunted first. It is there only while your activation runs.

See [Spots](#spots) and [Activations: POTA, WWFF and SOTA](#activations-pota-wwff-and-sota).

### Activate a park

1. Choose **Start Activation...**: the **Program** (POTA, WWFF or SOTA) and its **References** (for
   POTA, type part of a park's name and choose it; two parks make a two-fer), the **Station**
   (Your Station or a profile), and where to **Log to** (a new file named as the program asks, or the log that's open).
2. Press **Start**: the activation's log opens with its fields ready (MY_SIG, MY_SIG_INFO and the
   program's reference on every QSO), in the window's **Activation** view, the QSO panel the whole
   height on the left.
3. Log as usual. The QSO panel's top line counts toward the activation ("US-7929 today: 8 of 10").
4. **Finish…** ends it, checks the log and exports it for the program; for POTA, **Open pota.app
   Uploads** opens the page to upload it.

See [Station profiles and activations](#station-profiles-and-activations).

### See who hears you

1. On the Map, in **On the Air**, open **More Filters…** and find the **Spots** group.
2. Tick **Show who hears** (leave the callsign empty for yours). The map turns the spots around:
   every station that heard you, where it is, with a line to you, as on PSKReporter's map. The
   markers are the stations that heard you, and say so: hover over one and the status bar reads
   "W1AW heard KW9D on 14074 kHz FT8…", its details list **It heard**, the list's spotter column
   **heard KW9D**, and the legend's triangle is "the station they heard". Only reports of you
   sending count; what your station heard is left out.
3. To see only what one listener hears, put its call in **Heard by** (a DX cluster spotter, a
   Reverse Beacon skimmer such as W3LPL, a PSKReporter receiver).
4. To follow particular stations, put their calls in **Stations spotted**. With **Heard by** too,
   you see those stations as those listeners heard them.
5. Each filter is a tag under the toolbar while it is on; click the tag, or **Clear**, to remove
   it.

![More Filters' Spots group: Stations spotted DL1ABC, Heard by K1TTT, and Show who hears](images/more-filters-spots.png)

### Keep time in several places

1. Show the **Clocks** panel (**Panels** → **Show Clocks**, its button in the Operating view's toolbar, or **More** →
   **Panels** in the Map's own window): UTC and your local time.
2. Control-click between the clocks: **Add Clock** adds a city's (Chicago, London, Tokyo…) or any
   time zone by region.
3. Drag a clock to where you want it among the others.
4. Control-click a clock to make it **Analog**, change its colour, size or format, or remove it.
5. Put the clocks where you look: in the Operating view, the QSO panel's **⋯ → Split Down ▸ Clocks**.

### Use “Elmer” Operating Aids in a ragchew

1. Show **“Elmer” Operating Aids** (Panels, or its button in the Operating view's toolbar). With nothing else going
   on (no activation, no contest, no spotted station), they are for **Everyday**: a QSO for its own sake.
2. Type the call. Once you have finished typing it, the aids show your QSOs with it before and
   what you noted, then the scripts for the mode as the steps of the exchange (the report, name
   and QTH, your station, the weather, the close), written out with your station's facts. In a
   panel taller than 320 points a couple of suggestions for the conversation follow; in a
   shorter one, the title line says how many wait.
3. Click the open step to copy its script for your keyer or digital-mode program: it gets a
   tick, and the next step opens. Click any step to open it again. A script's **Dismiss** hides
   it until the menu's **Scripts** ticks it again. On a suggestion, **Note** starts a note on
   its topic, **Skip** brings another, and **Dismiss** stops it.
4. Control-click the aids for their menu: which scripts show, **Station Facts…** (your name,
   QTH, weather and the rest), how many suggestions, the text size and the look.

![Operating Aids for Everyday: your earlier QSO with K1ABC and your notes, then the CW scripts as steps, the first open and written out for K1ABC and KW9D, and two suggestions for the conversation](images/operating-aids.png)

See [“Elmer” Operating Aids](#elmer-operating-aids).

## Checking and repairing a log

ADIF Lint checks `.adi` and `.adif` files as you type, against the
[ADIF 3.1.8 specification](https://www.adif.org/318/ADIF_318.htm) (2026-10-12), or the
version chosen in Settings → Linting (see [ADIF versions](#adif-versions)). It checks ADX files
(`.adx`) too, while Settings → Linting → **Check ADX files** is on (it is by default); see [ADX files](#adx-files).

![Check Log: errors, warnings and notes, each with its record, line, field and repair, ticked to repair together](images/check-log.png)

- **Marks:** red squiggles for errors, orange for warnings, blue dots for notes. Rest the
  mouse on a mark to read why. **Next Problem** and **Previous Problem** move between
  marks and show the message.
- **Check Log...** checks the current document whatever its extension, and lists every
  problem in the log, with the record, line, field and, where
  one is known, the repair. Click a row to see it in the editor. The rows with a repair
  start ticked; **Repair N Ticked** applies them all as one undo step, and the list then
  shows what is left (a repair can reveal another). **Show** narrows the list to problems
  with a repair, errors, warnings or notes, and the filter box to words. **Check against**
  chooses the ADIF version the log is checked against, as in Settings (see
  [ADIF versions](#adif-versions)), and says which version that was and which one the log
  declares. Records with a wrong length wait for **Fix Field Lengths** (a button in the window),
  since their boundaries are unclear until then. The repairs:

  | Problem | Repair |
  |---|---|
  | MODE is really a submode (`USB`, `LSB`, `FT4`, `JS8`, `PSK31`…) | MODE its mode, SUBMODE the value (`SSB` + `USB`, `MFSK` + `FT4`) |
  | SUBMODE belongs to another MODE (`FT8` with `FT4`) | MODE set to the submode's mode |
  | SUBMODE without MODE | MODE added |
  | Date typed `2026-10-06` (or with `/` or `.`), time typed `22:30` or `22:30:15` | `20261006`, `2230`, `223015` |
  | FREQ outside BAND | FREQ in MHz when it was written in kHz (`14074` → `14.074`), else BAND from FREQ |
  | No BAND, but FREQ (POTA reads BAND only) | BAND added |
  | Lowercase CALL, STATION_CALLSIGN, OPERATOR, STATE or MY_STATE | Upper case |
  | SAT_NAME without PROP_MODE SAT (LoTW needs both) | PROP_MODE SAT |
  | A POTA record without STATION_CALLSIGN or OPERATOR | The log's usual STATION_CALLSIGN |
  | The same field twice with the same value, or one copy empty | One copy removed, the value kept |
  | The last record has no `<EOR>` | `<EOR>` added |
  | TX_PWR or RX_PWR with a unit (`30W`, `5 w`, `1.5kW`, as WSJT-X writes what you type) | The number of watts (`30`, `5`, `1500`) |
  | A placeholder for "no value" (`none`, `n/a`, `-`, `?`, `unknown`) in a field that isn't free text, such as IOTA `none` | The field removed (it said nothing) |
  | A Field Day class in ARRL_SECT (`1D`, `12F`), when CLASS is empty | Moved to CLASS |
  | A retired code the specification names a replacement for (STATE `DF` for Mexico City) | The new code (`CMX`) |
  | STATE or CNTY spelt another way than ADIF's code (`AK,Matanuska Susitna`) | ADIF's spelling (`AK,Matanuska-Susitna`) |
  | STATE or CNTY not on the country's ADIF list | Removed, only if you tick it: it starts unticked, and `--fix-all` leaves it |
  | A byte-order mark at the start | Removed |

  With **One row for a problem repeated in many records** ticked (the default), the same
  problem in many records is one row ("1407 +338", "(339 records)"), and repairing it
  repairs them all.

  Problems without a repair need your judgement: a QSO date after today (POTA refuses
  future dates), PROP_MODE SAT without SAT_NAME, the same field twice with different
  values, an invalid value with no obvious meaning.
- **Record Panel** right-click: **Repair: …** applies the repair of the problem on that row
  (or **Repair Record: …** for one on the record as a whole).
- **Fix Field Lengths** rewrites every wrong `<FIELD:LENGTH>` to match its data. For example,
  `<CALL:4>W1AW/P` becomes `<CALL:6>W1AW/P`.
- **Reformat Log → Reformat: One Record per Line** or **Reformat: One Field per Line** re-lays the file. Only the
  whitespace between fields changes: every data specifier and comment is copied byte for
  byte, and the header is kept. It refuses while any length is wrong.
- **Colour ADIF syntax** (Settings → Editor, on by default): field names blue; `<`, `:LENGTH` and `>` grey;
  `<EOH>` and `<EOR>` purple; comments (header text, notes between records) green. Data
  keeps the theme's text colour.
- **Autocomplete field names and values, with lengths** (Settings → Editor, on by default):
  - type `<` for a list of field names: QSO fields in records, header fields in the
    header, plus the file's own `USERDEFn` and `APP_` fields;
  - enumerated fields (BAND, MODE, SUBMODE for the record's MODE, STATE for its DXCC, QSL
    statuses, Y/N…) then offer their values, and picking one writes the value and its
    length;
  - for a free-text field, type the data; the length is filled in when you press Enter,
    type the next `<`, or move the caret away.
- **Record Panel** (Settings → Editor, off by default) shows a table of the header or record at the caret beside the
  editor, with each field's position (#) and problem. Edit a value in place (an enumerated field's value is a combo
  box: type it or choose it) and the length is set for you; **+** adds a field, **−** removes one, the up and down
  arrows step between records, and double-clicking a row selects that field's data in the editor. Click a
  heading to sort the rows by field name, value or problem (errors first); click **#** to
  return to the record's own order. Sorting only changes the view, not the record, and the
  choice is remembered.
- **Check .adi files while typing (problem marks)** (Settings → Editor, on by default) turns the
  marks on or off.
- The **Record Panel**'s second line sums up the whole log: its problems, the QSOs waiting
  for each upload service the log has used ("to upload: QRZ 4, LoTW 12"), and today's POTA
  activation ("US-7929 today: 8 of 10").

### What is checked

Every rule comes from the ADIF specification. Every field, data type, enumeration
value, band edge, import-only flag and deletion date is generated from ADIF's official
JSON export, not typed by hand. ADIF's own test file (6,202 QSOs using every field and
value) lints with no errors or warnings. [The rules](RULES.md) lists each rule with its
code, its section, the formats it applies to and an example that breaks it;
[ADIF conformance](ADIF_CONFORMANCE.md) says how they were drawn up and are tested.

### ADIF versions

Settings → Linting → **Check against**, and the same pop-up menu in Check Log, chooses the ADIF
version: **ADIF 3.1.8 (the newest)**, which moves on to newer versions as ADIF Lint learns
them, **Each log's ADIF_VER**, which checks every log against its own ADIF_VER
(the newest when it has none ADIF Lint knows, with a note), or any older one back to 3.0.2
(3.0.0 and 3.0.1 were never published). Choose an older one when your logs must suit a
program that reads that version, or each log's own to see whether it keeps the version it
claims. Then:

- A field, enumeration value (mode, submode, contest ID, subdivision…) or band that came
  later is marked, with the version that brought it: "POTA_REF is not an ADIF 3.1.3 field.
  It was added in ADIF 3.1.4."
- Values that became import-only later are fine (MODE PSK31 is a mode in 3.0.3, import-only
  from 3.0.4 on), and a field's type and the band edges are that version's (CQZ was a Number
  until 3.0.5; 30m was 10.0 to 10.15 MHz until 3.0.4).
- Autocomplete offers that version's fields and values, and the logs ADIF Lint writes (the QSO
  panel's new logs, exports, uploads) declare it as ADIF_VER.

What each version holds was read from its specification, as ADIF publishes table files only
from 3.1.5 on; see [`spec/adif-history.md`](../spec/adif-history.md). Descriptions, notes and
validity dates are 3.1.8's.

- **Structure** (§IV.A): data specifier syntax, data lengths (too short, too long, past
  the end of file, including the line break), leading zeros in lengths (import-only),
  header and `<EOH>` rules, `<EOR>` on every record, a field repeated in one header or
  record, a stray `<`, and a field missing its `<`.
- **Fields:** unknown names, header fields in records and the reverse, import-only fields,
  `_INTL` fields (which ADI cannot carry), and type indicators that don't match the field.
- **Data types** (§III.A): Date, Time, Number (no `+`, no `,`), Integer, PositiveInteger,
  Boolean, String and MultilineString characters (ASCII only, CR LF line breaks),
  GridSquare, GridSquareExt, GridSquareList, Location (LAT and MY_LAT north or south, LON
  and MY_LON east or west), IOTA, POTA, SOTA, WWFF, CreditList, SponsoredAwardList,
  USACA_COUNTIES (two or more `state,county` separated by `:`), CNTY_ALT
  (`NZ_Regions:Hawkes Bay/Wairoa`, each list name once, codes from ADIF's table), and
  minimum and maximum values (CQZ, ITUZ, AGE, K_INDEX…). ANT_AZ and ANT_EL outside their
  ranges are import-only, so a warning offers the normalised value (370 → 10, 100 → 80).
- **Field rules** from their definitions: VUCC_GRIDS and MY_VUCC_GRIDS hold two or four
  adjacent locators of 4 or 6 characters; GRIDSQUARE_EXT is 2 or 4 characters (longer
  ones are cut to 4) after an 8-character GRIDSQUARE.
- **Enumerations:** BAND, MODE, QSL statuses, DXCC, ARRL section, continent, propagation
  mode and the rest, plus deprecated values with the specification's advice (for example
  `MODE C4FM` → `DIGITALVOICE` with `SUBMODE C4FM`). Codes ADIF deleted are valid only for
  QSOs in their dates (§II.C): ARRL sections (`ON` until 2012-09-01, `GH` from
  2023-01-01), the Kosovo region, and Russian and Austrian districts. When the
  specification names one replacement that is valid on the QSO's date (`GTA` → `GH`), that
  is the repair.
- **Between fields:** SUBMODE must belong to MODE; FREQ must lie in BAND, and FREQ_RX in
  BAND_RX (band edges included). STATE and CNTY are checked against the record's own DXCC
  entity, for the 66 entities ADIF lists subdivisions for: Hungary's are counties (`BP`
  Budapest, `PE` Pest…), Italy's provinces, Brazil's states. A value not on that list is a
  warning that names the country and its codes; callbooks often put something else there
  (QRZ.com Logbook copies the other station's profile, such as `H` for Hungary). Other
  entities' values are not checked, nor is STATE without a DXCC: one note per file counts
  the records where STATE, CNTY, MY_STATE or MY_CNTY lacks its DXCC (§I.E).
  REGION must be a region of the record's DXCC entity (`SY` is Sicily, in Italy). VUCC_GRIDS
  should agree with GRIDSQUARE (§III.A.1). A QSL date needs the status that makes it valid:
  QSLRDATE (and LoTW's, eQSL's, DCL's) when the received status is Y, I or V, QSLSDATE when
  the sent status is Y, Q or I; a missing status means N.
- **User fields:** `USERDEFn` definitions in the header, with their enumerations
  `{S,M,L}` or ranges `{5:20}`, and `APP_PROGRAMID_FIELDNAME` fields, whose type the first
  occurrence fixes.
- **Notes:** records lacking ADIF's guideline minimum (QSO_DATE, TIME_ON, CALL, BAND or
  FREQ, MODE), CONTEST_ID and SUBMODE values not in ADIF's lists, and a header with no
  records yet (an ADI file has one or more, §IV.A.2).
- **What services expect** (beyond the specification): BAND present when FREQ is (POTA
  reads only BAND), callsigns and states in upper case, no QSO dates in the future (POTA,
  [ADIF for POTA reference](https://docs.pota.app/docs/activator_reference/ADIF_for_POTA_reference.html),
  modified 2026-07-08), STATION_CALLSIGN or OPERATOR in POTA activation records, and
  PROP_MODE SAT with SAT_NAME for satellite QSOs
  ([LoTW](https://lotw.arrl.org/lotw-help/satellite-qsos/), checked 2026-10-09). These are
  notes, or warnings for a future date and a SAT_NAME without PROP_MODE SAT.

### ADX files

An ADX file (ADIF in XML, §IV.B) is checked twice, and the two are reported apart:

- **Against the schemas** ADIF publishes for the version it is checked against (see
  [ADIF versions](#adif-versions); 3.0.2 published none, so 3.0.3's stand in). The XML must be well formed and UTF-8, with
  no `<!DOCTYPE>`, no entities but `&amp;` and the other four XML defines, and no CDATA in a
  field (§IV.B.1). What the version's generic schema rejects is an error. What only its
  export schema rejects is an error too, unless ADIF makes it import-only (VE_PROV, MODE
  C4FM…), which is a warning: fine to read, not to write. These messages start with
  **Schema:** or **Import only** and name the schema file.
- **By ADIF Lint's own rules**, the same as for ADI: each record is read as ADI would hold it,
  so user fields are checked against their USERDEF, duplicate fields are found, SUBMODE is
  checked against MODE, and so on, none of which the schemas can do.

The Record Panel says how many errors and warnings each check found ("Schemas: 1 error, 0
warnings · ADIF Lint: 2 errors, 0 warnings"), and Check Log and Next Problem list them all.
ADIF Lint does not change ADX files: Fix Field Lengths, Reformat, Check Log's repairs, the QSO panel
and the log tools work on ADI files. Where the schemas and the specification disagree
(a record's USERDEF may carry TYPE and a mixed-case FIELDNAME, §IV.B.3), ADIF Lint follows the
specification with a warning. [ADIF conformance](ADIF_CONFORMANCE.md#adx) has the details.

### Bytes or characters?

ADI files are ASCII only (§III.A), where a length counts bytes and characters equally.
Some programs write UTF-8 anyway (`Jürg` is 4 characters but 5 bytes), and they disagree
on which to count. ADIF Lint warns about non-ASCII text, and when a length is wrong it
also says whether the length would be right in the other unit. Turn on **Count lengths in
characters, not bytes (for UTF-8 logs)** (Settings → Editor) for files whose program counted characters; Fix
Field Lengths uses whichever unit is selected.

## Logging with the QSO panel

The QSO panel is for logging contacts one after another. The **New QSO...** button on Nextpad++'s toolbar opens it
(the command isn't in the menu), as **Start Logging** does. In a window of its own it is an ordinary window: it stays where you left it when you
switch to another app or start Nextpad++ again, and it minimises to the Dock. Its height follows its rows.

![QSO with a call looked up in the country data: DXCC, country, zones and continent filled in, and View Contact Details for the rest of what it found](images/qso-lookup.png)

- **Fields:** the log's own, and CALL, QSO_DATE, TIME_ON, BAND, FREQ, MODE, SUBMODE, RST_SENT and RST_RCVD if the log
  doesn't have them. They show in groups, by who fills them: the call, this contact (the reports first, and a contest's
  exchange after them), the radio, then the time. Their names are in plain words; point at one for its ADIF name. The
  record is written in the log's own field order, whatever the order on screen.
- **Folded lines:** your station's fields (the triangle beside **Station**), **Looked up** (country, zones and continent) and
  **Upload and QSL status** are a line each. Click a triangle to open one; it stays as you leave it, and opens by itself while a
  field in it has a problem.
- **Under the call,** one line says whether the contact is a duplicate, or what it is new for, as QSO Details does.
- **Over Log QSO,** one line says **Ready to log**, or what is still needed. When logging will also send a spot it says where,
  since a spot can't be taken back. A field with a problem has a coloured edge, and its tooltip says why.
- **Carry-over:** your station's fields come from the last record (STATION_CALLSIGN,
  OPERATOR, OWNER_CALLSIGN, TX_PWR, the MY_ fields such as MY_SIG_INFO and MY_STATE, BAND, FREQ, MODE and
  SUBMODE, a satellite's PROP_MODE, SAT_NAME and SAT_MODE, and CONTEST_ID). Per-contact fields start empty each time.
  A satellite's fields that the window doesn't show are carried only to a QSO on the same band.
- **Date and time:** QSO_DATE and TIME_ON are the current UTC time when you log. Untick
  **Now** to type them, for example when entering a paper log.
- **As you type:** BAND follows FREQ, the SUBMODE list follows MODE, reports default to 59
  (phone) or 599 (CW, RTTY), and every field is checked. CALL, QSO_DATE, TIME_ON, MODE, and
  BAND or FREQ are required.
- **Duplicates:** a contact already in the log with the same call, band, mode and UTC day gets a
  warning. Following POTA's rule, the same activator at another park (SIG_INFO, POTA_REF, WWFF_REF or
  SOTA_REF) is a new contact, and so is one from another of your parks or callsigns (the MY_ references,
  STATION_CALLSIGN). The call must match as written: `K1ABC/P` and `K1ABC` are not duplicates of each other,
  though **Worked before** counts them together.
- **Log QSO** (Return) appends the record with correct lengths, in the log's own layout,
  then clears the window for the next contact. In an empty document it starts a new log
  with a header.
- **Worked before:** the lookup's **Worked before** fact says when the call is already in
  this log on other bands, modes or days and, with a logs folder chosen (in Worked Before, or Settings → Station &
  Profiles), in your other logs ("4 QSOs in 2 other logs; last 2026-09-30 14:05 on 20m SSB (2025.adi).").

**Start Logging** opens the QSO panel in the **Operating view**, with the Map beside it; see
[The Operating view](#the-operating-view).

### Editing a logged QSO

Double-click a row's **#** in the Log Table, or right-click the row and choose **Edit in QSO Panel**, to correct a QSO
already logged in the QSO panel's own rows. A line above them names it ("Editing logged QSO #2: K7BKV, 2026-10-02 15:04").

- The rows hold the record's fields as logged; **Now** is off, so its date and
  time stay as they were unless you change them, and the call isn't looked up again.
- **Save Changes** (Return; it stands in for Log QSO) writes the fields you changed into the record as one undo step, and the
  summary names them ("Record 2 saved: BAND changed (one undo step)."). An empty row removes its field. A QSO already
  uploaded whose data changes becomes M, as in the Log Table.
- **Cancel** (Esc) leaves the record as it was.
- A contact you were typing is kept aside, and the panel says so ("K1ABC, half typed, waits"). Save Changes or Cancel
  brings it back, as it was.
- The QSO panel edits the active log. Nothing is written, and the summary says why, when another log has been made active,
  when the log is read-only or has structural errors, or when the record is no longer there. Making another log active ends
  the edit and leaves the record as it was.

### Choosing the fields

**Fields…** opens **New QSO Fields**, which chooses and orders the fields the window asks for. Your fields are on the
left; every field you can add is on the right with its type and the first paragraph of
its description in the ADIF specification (hover a row for the full text).

- Search matches names and descriptions ("park" finds POTA_REF), exact name matches first.
- **Add to New QSO** adds the selected fields (several at once), or double-click one; **Remove** takes fields away,
  and **Move Up** and **Move Down** reorder them.
- CALL, QSO_DATE, TIME_ON and MODE always stay, and so does BAND or FREQ.
- **Use the Log's Fields** returns to the automatic list.
- With "Also copy this station's details…" ticked (the default), station fields you
  don't list are still copied from the last record: STATION_CALLSIGN, OPERATOR,
  OWNER_CALLSIGN, TX_PWR, the MY_ fields, and PROP_MODE, SAT_NAME, SAT_MODE and CONTEST_ID. The window names them, for example "Also
  written, from the last record: MY_SIG_INFO US-7929".

### Looking up the call

**Look up** fills the fields a new call leaves empty, as you type (**Off** turns it off):

- **Country data** (the default, offline): DXCC, COUNTRY, CQZ, ITUZ and CONT from the
  call's prefix.
- **QRZ.com** or **HamQTH**: name, QTH, state, grid and more from your callbook account, the one that is switched on
  and usable in Settings → Accounts. For a portable or park station, the home address is shown but not written.

What it finds about the station is in **QSO Details** (while QSO Details is closed, the QSO panel's **View Contact
Details** opens it), a row each:

- **Operator**: the name, QTH and state (the window's, else the callbook's).
- **Country**: the DXCC entity, continent, CQ and ITU zones and DXCC number.
- **Grid**: the window's GRIDSQUARE, else the callbook's (said so).
- **Distance**: from your grid, with the short-path and long-path bearings ("7086 km at
  42° (long path 222°)"), in km or miles as the Map's list shows them; also written to
  DISTANCE when the window has that field.
- **Local time**: the time where the station is, from the country file's standard time for
  its entity ("15:08 (UTC+1)": no daylight saving time, and a large country spans several
  zones).
- **QSL**: with the LoTW users list downloaded (Settings → Reference Data → **LoTW users**), whether the station uploads to LoTW ("LoTW user
  (last upload 2026-09-30)").
- **Worked before**: the call in this log on other bands, modes or days, and in the logs
  folder Worked Before searches (when, band and mode).
- **Reference**: for a park, reference or summit in SIG_INFO, POTA_REF, WWFF_REF or SOTA_REF,
  what your logs say about it ("US-1234: a new park!", "KFF-5255: worked 2 times before,
  last 2026-10-03 (a.adi)").

A callbook's notice or error ("QRZ.com: K1ABC not found") shows under the QSO panel's **Look up**. Changing the
call takes back what the last lookup filled, unless you edited it.

In **POTA_REF** and **MY_POTA_REF**, type part of a park's name or reference ("yellowstone",
"us-12", "lake park") and the field's list offers the parks it could be, nearest your grid
first and inactive parks last; choosing one puts its reference in. After a comma, the next
park the same way (a two-fer). It needs POTA's park list (Settings → Reference Data → POTA parks).

### “Elmer” Operating Aids

The **“Elmer” Operating Aids** panel (Panels → Show “Elmer” Operating Aids, its button in the Operating view's toolbar,
or Panels in the Map's More menu; the Spots Focus layout has it beside the spots) helps with the contact in the QSO panel,
for what you are doing.

#### What you are doing

The aids follow what is going on; there is nothing to choose:

| Activity | When | Its colour |
|---|---|---|
| **Everyday** | Nothing else is going on: a QSO for its own sake, a ragchew | Purple |
| **Hunting** | The call in the QSO panel came from the hunt: a spot you used (in the Spots panel or on the Map), a station either shows from the hunt, or one the Map has spotted | Orange |
| **Activating** | An activation is running (Start Activation), or a contest (Start Contest…) | Green |

The first line of the aids' menu names the one in force ("For Hunting"). Each keeps its own choices in the menu:
how many suggestions, when new ones come, the topics, how many earlier QSOs.

The panel shows five blocks for the contact, always in this order:

- **Now**: the activity's facts, what matters most first.
- **Send next**: the **scripts** for the mode, as the steps of the exchange.
- **Before**: your QSOs with the call.
- **You might**: one to three **suggestions**.
- **Reference**: the band plan for the band in the QSO panel, and the Q-codes.

In Everyday there is no Now, and Before comes first. Control-click anywhere on the aids for their
menu. Nothing is fetched, sent or keyed: a script is text for you to read, change or copy. While
you type a call the aids stay as they are: they follow it once you have finished, when the lookup
answers or you leave CALL.

How much of each block shows depends on how tall the panel is, the same at every text size:

| Block | Under 120 points | 120 to 320 points | Over 320 points |
|---|---|---|---|
| Now | One line, cut at its end | What matters most, large; the rest on two lines at most | What matters most, large; the rest a line each |
| Send next | The next step, on one line | The next step, open, and the one after it | Every step, the next one open |
| Before | One line, in Everyday only | One line | Its first line, then your newest QSOs and your notes |
| You might | Counted in the title line | Counted in the title line | As many as the menu says |
| Reference | Not shown | With no call in the QSO panel | With no call in the QSO panel, or when you ask for it |

Rest the pointer on a line that is cut short to read it all. Each block has a heading over it when
the panel is taller than 320 points. In a window of its own the panel opens 360 by 440 points, so
that every block shows, and can be as low as 90 points. In the Operating view, the Spots Focus
layout gives it nearly half the window's height, so at full screen every block shows whole. With no
QSO panel open, it says that the aids are for the contact in it.

**Now**, by activity:

- **Hunting**: where the call in the QSO panel stands among the opportunities ("Opportunity 2
  of 7: New DXCC entity (Japan). Spotted 3 min ago."), and the next opportunity with **Next**,
  which chooses it on the map. What to heed comes first, and larger: a duplicate, then a
  reminder when the QSO panel's frequency or mode isn't the spot's. **Show the Opportunities** in the menu
  turns them off and on.
- **Activating**: the station's state: the activation's count, as a number and a bar from its
  first QSO on, **Ready to log** (or what is missing), the duplicate check, **Saved locally** or
  **Not saved yet**, and, for the upload services this log uses, **Synced** or **Waiting to
  sync** (or, offline, how many wait). With Slow Network Connection on, that the spots come every
  5 minutes and the DX cluster and live feeds stay off.
- **Activating in a contest**: whether the call is a duplicate under the contest's own rule; what the
  exchange still needs; what the lookup filled, which you still have to hear ("From the lookup, so listen
  for it: CQZ 5"); and the running contest. Before a call, the exchange to copy. It doesn't say whether a
  station is a new multiplier: ADIF Lint doesn't know a contest's multipliers.
- **Satellite**: see [A satellite's pass](#a-satellites-pass).

**Before** says how many QSOs you have had with the call in this log and when the last was, or
that this is the first. In a panel taller than 320 points the newest of them follow (date, band
and mode, their name and QTH, the reports; the notes in the tooltip), and what you noted then.
**Previous QSOs** in the menu lists none, the last one, the last three or the last ten (three at
first in Everyday and Hunting, one in Activating).

**Reference**, while no call is in the QSO panel (or, in a tall panel, with **Show the Reference
During a Contact** ticked in the menu):

- **Band plan**: the IARU's plan for the band in the QSO panel, in the IARU Region your callsign
  is in: each part of the band with what it is for ("Beacons: don't transmit", "DX first"), and,
  in a tall panel, the centres of activity. The plans are each Region's own (Region 1, October
  2020; Region 2, September 2020; Region 3, November 2024), for 160 to 10 metres. They are
  recommendations and can be wider than your licence, so the panel says under each that your
  licence's limits come first. Point at that line for the plan's source.
- **Q-codes**: the twenty the IARU lists for use on the air, with what each means (the ITU's
  meanings, shortened). With a question mark each asks the same thing.

Click **Band plan** or **Q-codes** to open or close it. Until ADIF Lint starts again, the panel keeps
which are open, and Show the Reference During a Contact.

#### Scripts

A script is what you might say or send at a step of the contact, written out with the QSO panel's
fields and your station's. On CW, for Everyday:

    K1ABC DE KW9D R TNX FER CALL RST 579 579 NAME Andy Andy QTH Indianapolis Indianapolis HW CPY? K1ABC DE KW9D KN

Before a contact (no call in the QSO panel yet) the aids show the scripts for calling: asking whether
the frequency is in use, and CQ. During one, the rest. They follow the mode, the QSO panel's MODE
unless the menu chooses one: **Phone**; **CW**; **RTTY**; **PSK**, for PSK and the other keyboard modes
(Olivia, MFSK, Hellschreiber, MT63, THOR and the like); and **JS8Call**, which has no built-in scripts, only yours.
FT8, FT4 and the other WSJT-X modes have none: their program makes its own messages, and the aids say so. Phone
scripts are in the language ADIF Lint is in; CW and keyboard ones are as they are sent on the air.

| Activity | Built-in scripts |
|---|---|
| Everyday | Is the frequency in use?, Call CQ, Answer a CQ, Report, name and QTH, Your station, Your weather, Over to them (not on phone), Close; When you were licensed, Your age, Your club and About your station, hidden until you tick them |
| Hunting | Call the DX: your full call, once; When they come back to you (the report and thanks) |
| Activating | Is the frequency in use?, Call CQ POTA (with your park); during a contact, in the order they are sent, Report and state, Park to park: your park, Thanks, and the next, then Your station and Your weather |
| Activating in a contest | Is the frequency in use?, Call CQ in the contest, The exchange, Thanks and your call |

They follow conventions their sources set out: the IARU's *Ethics and Operating Procedures
for the Radio Amateur* (4th edition, 2026) for CW and phone (listening, then "QRL? DE" and your
call or "Is this frequency in use?"; CQ; the report, then name, then QTH; K, KN and SK); fldigi's
own default macros for the keyboard modes, and its contest how-to for their exchange (the
report once, the serial number and the rest twice); the DX Code of Conduct for calling DX; and docs.pota.app for POTA, which requires no
exchange (a real report and your state are usual; park to park, your park after the report).

The scripts are the steps of the exchange, in their order. The next step is open: its name, with
**Copy** and **Dismiss** beside it, over its script in an outlined box (monospaced, except on
phone). The other steps are a line each, with their script in the tooltip. Click anywhere on the
open script, or **Copy**, to put it on the clipboard as written out, to paste into a keyer or a
digital-mode program: it gets a tick, and the next step opens. Click any step to open it again, to
send it twice, say. Another call, activity or mode starts again from the first step. VoiceOver says
each step's number, whether it is open and whether it was copied, and after a copy names the next.

A **{VARIABLE}** that has no value yet stays in the text, in orange, and the tooltip names it.

![Operating Aids as cards, in Everyday's purple and a monospaced font: K1ABC's QSO before, then the CW scripts as steps, the first ticked and the next open with Station Facts' name and QTH, Copy and Dismiss](images/operating-aids-scripts.png)

The menu's **Scripts** ticks which show for the activity and mode, chooses
the mode (**From New QSO's Mode** or one of the five), and opens **Edit Scripts…** and
**Station Facts…**.

#### A satellite's pass

The aids are for a satellite when it is the one chosen on the Map, or named by its filter On the Air, and while the
QSO panel's fields say the QSO is by one (PROP_MODE SAT or SAT_NAME). With a call in the QSO panel its SAT_NAME counts;
between contacts, the Map's choice does. A contest, or a call from a spot you used, comes before the Map's choice.

- **Now**: when it rises and where, or how long it is still up and how high; Doppler on its downlink; your
  activation's count; how many QSOs you have by it in this log.
- **Send next**, for an FM satellite: the frequencies and tone, listening first, the steps for Doppler on 435 MHz, and
  keeping it short. For a linear one: the sidebands (LSB up and USB down where it inverts), finding your own signal
  with little power, and tuning only the higher band. The step for now is filled in.
- **Log**: the fields such a QSO needs, with **Use in New QSO** to fill them: PROP_MODE, SAT_NAME (the ISS as ARISS,
  [LoTW's name](https://lotw.arrl.org/lotw-help/satellite-qsos/), checked 2026-12-27), SAT_MODE (such as V/U), BAND and
  BAND_RX, and an FM satellite's FREQ and FREQ_RX. A linear satellite's frequencies are yours to fill, since they are
  where you were in its band. They stay for the next contact; a spot you use clears them. SAT_MODE is left empty for a
  10 m link, which sources give different letters.

The passes need your grid (Settings, Your Station, or your log's MY_GRIDSQUARE). The orbit and frequencies are those the
Map's Satellites layer fetched: tick it once. The aids fetch nothing by themselves.

**Edit Scripts…** lists every script, built in or yours, with its name, what it is for (Everyday, Hunting,
Activating), its modes, when it shows (before a contact or during one) and its text; the tick shows it in “Elmer”
Operating Aids. Choose one to change it: its name, when, what it is for and its modes, and its text (**Insert Variable**
puts a variable at the caret). The status line shows it written out as it would be now, and
what isn't known yet. **New Script** and **Duplicate** make one of your own, **Remove** takes
one away (a built-in one too), and **Restore Built-in Scripts** brings the built-in ones back
as they were (your changes to them are lost; your own scripts stay). Scripts are kept in
`ADIFLint-scripts.adi` in the plugin config folder: only what differs from the built-in ones,
and yours.

| Variable | Its value |
|---|---|
| `{CALL}`, `{CALL_PHONETIC}` | Their callsign, and in the ITU phonetic alphabet (Alfa, Bravo, Charlie...; digits as they are) |
| `{NAME}`, `{QTH}` | Their name and QTH: the QSO panel's, else from your last QSO with them |
| `{RST_SENT}`, `{RST_RCVD}` | The reports, given and received |
| `{BAND}`, `{MODE}`, `{FREQ}` | The QSO panel's band, mode and frequency (MHz) |
| `{MYCALL}`, `{MYCALL_PHONETIC}` | Your callsign (STATION_CALLSIGN, else OPERATOR, else Your Station's), and in phonetics |
| `{MYNAME}`, `{MYQTH}` | Station Facts' name and QTH, else MY_NAME and MY_CITY |
| `{MYGRID}`, `{MYGRID4}`, `{MYSTATE}` | Your grid square, its first four characters, your state or province |
| `{MYRIG}`, `{MYANT}`, `{MYPWR}` | MY_RIG, MY_ANTENNA, TX_PWR (watts) |
| `{MYLICENSED}`, `{MYAGE}`, `{MYWX}`, `{MYCLUB}`, `{MYABOUT}` | Station Facts: the year licensed, age, weather, club, a line about your station |
| `{MYPARK}` | The park or summit you are activating |
| `{EXCH}`, `{EXCH_TWICE}`, `{SERIAL}`, `{CONTEST}` | The running contest's exchange you send (the report when it has one, your serial number, the rest), the same as keyboard contests send it (the serial number and the rest twice), your next serial number, the contest's name |

Your station's values come from the QSO panel's own fields, then the profile and activation the QSO panel
uses, then the log's last record; Station Facts come from that profile (see [Station
profiles](#station-profiles-and-activations)).

#### Suggestions

They are cues, never a requirement, from a small fixed library: the familiar exchange (name and
QTH, the report, station and antenna, conditions, weather, how they got started, interests,
clubs and nets, the area, QSL, a courteous close) and **good practice**, each saying where it
comes from in its tooltip:

- Before a contact: listen first, then ask whether the frequency is in use (IARU *Ethics and
  Operating Procedures* §9.4 and §12.5.2; not on WSJT-X modes).
- Identify at the end of the contact, and every ten minutes in a long one (in the US, 47 CFR
  §97.119(a); elsewhere, as your licence says); on phone, your call in the ITU phonetic
  alphabet; operate slowly and patiently when asked (The Amateur's Code).
- Hunting: the DX Code of Conduct (listen, and be sure of the DX's call; wait for a contact to
  end; your full call, then listen; don't call when the DX asks for another call or area; when
  called, don't repeat your call unless it was copied wrong); never call over a contact.
- Activating in a contest: send only the exchange asked for; running, your call in every contact and a short
  TU; log what you copy and keep every completed contact (one deleted is a not-in-log for the
  other station); on RTTY, the serial number twice (IARU §16.6; ARRL's HF Contesting Guidelines).
- Activating (POTA): spot yourself; ten contacts in a UTC day make an activation; when busy, keep
  exchanges short; park to park, your park after the report and theirs in SIG_INFO
  (docs.pota.app).

For Everyday, suggestions skip anything the notes already cover, this QSO's or earlier ones', and
say so when that is why ("Not in your notes from 2 earlier QSOs with K1ABC").

They show in a panel taller than 320 points. In a shorter one the title line says how many wait
("2 suggestions wait"), and its tooltip lists them. When new suggestions come (the menu's **New
suggestions** says when), the ones you have seen go to the back, so every other suggestion for the
contact comes up before you see one again. Where nobody sees them, in a short panel or a closed
one, they are chosen again at each change, so the ones counted are always the contact's in hand.
Beside each:

- **Note** starts a note on that topic in NOTES (or COMMENT), such as "Station: ", with the
  caret after it for you to finish or delete. That topic isn't suggested again for the call.
- **Skip** puts it at the back and brings another.
- **Dismiss** stops suggesting it, for good; **Bring Back Dismissed Suggestions** in the menu
  undoes that. When nothing is left to suggest because of what you dismissed, the panel says so,
  with **Bring Back** beside it.

#### The menu

**Hide**, in the title line, hides the aids until ADIF Lint starts again, and **Show** brings them
back. Control-click the aids (VoiceOver: Show Menu) for, under the activity's name:

- **Suggestions at once**: Off, 1, 2 or 3, the same for every activity. Off stops the suggestions
  alone: the other blocks stay as they are.
- **New suggestions**: at natural pauses (a new call, a QSO logged), after each QSO, or only
  when you press Skip. A call counts once you have finished typing it, so they never change
  while you type.
- **Topics**: each topic on or off, **Good practice** among them. Work and projects, and stage
  of life, are off until you turn them on, and are worded for when the other operator brings
  them up.
- **Scripts**, **Previous QSOs** and **Show the Reference During a Contact** (in a panel taller
  than 320 points), as above.
- **Text Size**: small, medium or large.
- **Prompt Style**: the **layout** (a **List**, each line with its symbol, the blocks one under
  another; **Cards**, each block on a card of its own, tinted in the colour; or a **Status Display**, a dark block lit in the
  colour, as the Clocks are, the same in light and dark), the **font** (System, Rounded, Monospaced
  or Serif) and the **colour** (Plain; **The Activity's**: Everyday purple, Hunting orange,
  Activating green; the Accent Colour; or the status displays' green, amber or blue). In
  a List or Cards it colours the symbols, headings and scripts' names. In a Status Display it lights
  the lines and symbols, and the title, headings, scripts' names and suggestions take its dimmer
  shade, as a clock's name does; Plain is the clocks' white. Night Mode turns it red, as it does
  the clocks.

The panel can be a window of its own, or a frame or tab in the Operating view; closed and opened
again, the aids are as they were. Your notes appear only on your screen. VoiceOver reads each
block as a group by its name, each suggestion as "Suggestion: …", so it isn't mistaken for a
fact, and the activation's bar as its count, and names the script each **Copy** copies ("Copy:
Answer a CQ").

### Contests and Field Day

**Contest…** in the QSO panel, or **Start Contest...** on the menu (which first opens the Operating
view in its Log Focus layout: the log over QSO Details, the QSO panel beside them), chooses a contest and
starts it:

- **ARRL Field Day:** type your exchange, class and section, such as `1D IL`. The QSO panel then
  asks for the other station's **CLASS** and **ARRL_SECT** and writes, with each QSO,
  CONTEST_ID `ARRL-FIELD-DAY`, your exchange in STX_STRING, your section in MY_ARRL_SECT
  and theirs in SRX_STRING (`3A EMA`). A DX station sends `DX`, which goes into SRX_STRING
  only, since it isn't an ARRL section. A station counts once per band and mode, the modes
  being CW, Phone and Digital ([ARRL Field Day rules](https://www.arrl.org/field-day-rules),
  revised 2026-03-01), and the QSO panel warns of a repeat by that rule. It also warns of a QSO on
  a band Field Day doesn't count (it counts 160, 80, 40, 20, 15 and 10 m and 6 m and up) or
  through a repeater (PROP_MODE `RPT`).
- **Winter Field Day:** the same with your class, category and section (`2O IL`): the number
  of transmitters, then H, I, O or M, and MX or DX stand for Mexico and elsewhere. The QSO panel
  warns of a QSO on 12, 17, 30 or 60 m, in a WSJT mode (FT8, FT4, FST4, Q65, JT65, MSK144 and
  the others the rules list), or through a repeater, satellite or the internet (PROP_MODE
  `RPT`, `SAT`, `ECH`, `INTERNET`, `IRL`)
  ([Winter Field Day 2027 rules](https://winterfieldday.org/sop.php), for January 23–24, 2027).
- **Serial numbers:** an optional CONTEST_ID (such as `CQ-WPX-SSB`); the QSO panel asks for the
  received **SRX** and writes STX, counting up from the log's highest for that contest.

- **A contest by its rules:** CQ World Wide DX (SSB, CW, RTTY), CQ WPX (SSB, CW, RTTY), ARRL
  International DX (CW, SSB), IARU HF World Championship, ARRL November Sweepstakes (CW, SSB),
  North American QSO Party (CW, SSB, RTTY), North American Sprint (CW, SSB, RTTY), the ARRL
  10-Meter and 160-Meter Contests, and a state QSO party. Type your part of the exchange (your
  CQ zone for CQ WW, `A 72 IL` for Sweepstakes, your name and state for NAQP; nothing for
  WPX), and the QSO panel asks for theirs (CQZ, SRX, PRECEDENCE, CHECK, ARRL_SECT, NAME, STATE...)
  and checks it (a CQ zone is 1 to 40, a check two digits). Each QSO gets the contest's
  CONTEST_ID, your fields (MY_CQ_ZONE, MY_ARRL_SECT, MY_NAME...), a serial number counting up
  where the contest sends one, and the exchange's words in STX_STRING and SRX_STRING. The QSO panel
  warns of a duplicate by the contest's own rule (once per band for CQ WW and NAQP, per band and
  mode for IARU, once in the contest for Sweepstakes, per mode for ARRL 10 m) and of a band or
  mode the contest doesn't count. The window shows its bands, what to keep in mind (the
  Sprint's QSY rule, WPX's double points on the low bands...) and where its rules were read.
  - **ARRL DX** asks a W/VE station for the DX station's power and a DX station for the
    state; a power such as `KW` stays in SRX_STRING (RX_PWR is a number).
  - **ARRL 10 m:** DX stations leave their exchange empty and send serial numbers; a DX
    station's serial typed where the state goes is written as SRX.
  - **A state QSO party:** parties differ, so give the party's own CONTEST_ID (such as
    `IL QSO Party` or `CA-QSO-PARTY`) and your county or state as the sponsor lists them; their
    county or state goes into SRX_STRING. A party that sends serial numbers: use **Serial
    numbers**.

The rules were read on 2026-10-25 from the organisers' own pages (cqww.com, cqwpx.com,
contests.arrl.org, ncjweb.com, ssbsprint.com); check the current rules before a contest.

The window lists this log's contest QSOs per band and mode. **Stop** ends it, as **End Contest** does in the
Contest menu of the Operating and Activation views' toolbars, and the QSO panel stops carrying the contest's fields. **Export... → Cabrillo** writes Field Day QSO lines
without reports, class and section as separate words (`W1AW 2A CT K1ABC 3A EMA`), and a known
contest's lines with its exchange's words in order: `KW9D 12 A 72 IL W1AW 34 B 85 EMA` for
Sweepstakes (no reports), `KW9D 59 4 DL1ABC 59 14` for CQ WW.

### Spotting a QSO

**Spot when logging**, above the QSO panel's buttons, has two boxes, and three more while their
accounts are set up, switched on and usable (Settings → Accounts; ClubsOTA's and HRDLog.net's also while that source is
on in Settings → Spot Sources), and each of those three goes as that account. All are off at first, and each stays as you
leave it: while one is ticked, every QSO you log is spotted that way when you press **Log QSO**.
The line under them says what was done, and what each service answered.

- **The station, on the DX cluster**, when ADIF Lint is connected to one (Settings → Spot Sources,
  while the Map shows spots): `dx 14074.0 K1ABC FT8`, with the QSO's program and reference
  and its mode as the comment (such as `POTA US-1234 USB`; at most 30 characters). The line
  then says whether the node took it (it echoes the spot back) or refused it. Many nodes
  only take spots from registered users; G1FEF's node, for one, says so when you log in.
- **Myself, on pota.app**, while activating a park for POTA (Start Activation, or a QSO with
  MY_POTA_REF): Log QSO opens pota.app in your browser, where POTA lets activators spot
  themselves ([POTA activator
  guide](https://docs.pota.app/docs/activator_reference/activator_guide-english.html), read
  2026-10-20), and the line gives your call, park, frequency and mode to enter. POTA
  documents no way for programs to post spots, so the spot is yours to make there.
- **Myself, on ClubsOTA**, while activating a park: a spot of you at the park (the first of a
  two-fer, the others in its comment), with the QSO's frequency and mode, through ClubsOTA's API.
  Its token needs the `spots:write` scope. Not again for the same park, band and mode within 10
  minutes.
- **My frequency, on HRDLog.net On Air**: the QSO's frequency, mode and rig (MY_RIG), which
  HRDLog.net shows as your on-air status. Not again for the same frequency and mode within 5 minutes.
- **The QSO, on OpenHamClock's map**: the QSO's call, grid (GRIDSQUARE), frequency, band, mode,
  date and time, on the "Logged QSOs (API)" layer of the OpenHamClock you run (turn the layer on
  in its Settings → Map Layers). OpenHamClock keeps them for a day; it is a display, not a log. It
  works during a contest too, since it is your own display.

A box is dimmed when it can't spot, and its tooltip says why: no cluster connected, no
activation. It never spots your own callsign on a cluster: DXSpider's user manual asks for
"the station you have worked or heard, (ie not your own callsign!)" ([dxcluster.org user
manual](https://dxcluster.org/usermanual_en-4.html), read 2026-10-20). Nothing is spotted
during a contest (contests limit spotting; OpenHamClock's map, being yours, is the exception) or
in Offline Mode, nor a station you already
spotted on that band in the last 10 minutes. pota.app opens when you start an activation's
QSOs, and again when the band or mode changes or 10 minutes have passed.

PSKReporter: reception reports of the stations you log by hand (your station as the
receiver, marked as taken from your log) would need PSKReporter's author to welcome them,
since its developer page is unclear about them; ADIF Lint doesn't send any.

## The views

ADIF Lint has one window for operating, in one of four views. Choose one at the left of its toolbar, in the ADIF Lint
menu under **Views**, or with **⌘1** to **⌘4** while the window is in front (in the editor those keys are Nextpad++'s):

| View | Key | What it shows |
|---|---|---|
| **World Map** | ⌘1 | The [Interactive Map](#interactive-map) alone, its controls in the toolbar. |
| **Operating** | ⌘2 | [The panels you operate with](#the-operating-view), in the layout you choose. |
| **Logbook** | ⌘3 | The [Log Table](#log-table-summary-and-worked-before) alone. |
| **Activation** | ⌘4 | [The activator's view](#the-activation-view): the QSO panel the whole height on the left; on the right QSO Details beside the Static Map, then the log, then the spots; the mode, Spot Myself, Park-to-Park, Offline and Night in its toolbar. |

World Map and Logbook keep their panels: nothing in them is closed or moved by a slip. The Operating view and Activation
are the ones you arrange. Going from view to view keeps what you were doing: a half-typed QSO, the Operating
view's layout, the Map's place. A panel in a window of its own goes into the view that has it when you choose that view.

The window opens filling the screen, beside the menu bar and the Dock; you can make it smaller while it is open, and as
large as the screen again whichever frames it holds, or full screen with its green button. Closing it closes the panels in it.

To have a panel in a window of its own, on another display say, choose **Open in New Window** in its frame's **⋯** menu,
or in the Map's **More** menu.

### The Activation view

The Activation view is for activating a park or summit: you are the one being called, often on a phone's connection,
sometimes with none. It opens with the QSO panel the whole height on the left, so **Log QSO** is always in sight; on the
right QSO Details beside the Static Map, then the log, then the spots. Its toolbar, after the views:

- **Mode**: **CW**, **Phone**, **Data** and **All**. CW, Phone and Data put that mode in the QSO panel and keep the
  [Spots panel](#spots) to it: Phone puts in SSB, or the phone mode of the last phone QSO in the log; Data puts in FT8, or
  the data mode of the last data QSO. **All** lists every mode in the Spots panel and leaves the QSO panel's mode as it
  is; it is lit at first, while the hunt keeps every mode. Otherwise the one lit is the QSO panel's mode, however it got
  there. A submode counts with its mode: USB and LSB are Phone, as are D-STAR, C4FM and the other digital voice modes;
  FT4, PSK31 and RTTY are Data. While the QSO panel follows a radio that gives the mode, the buttons wait: the radio says.
- **Spot Myself**: spots you at your park on the QSO panel's frequency and mode. pota.app opens in your browser to spot
  you there (POTA lets no program post spots), and ClubsOTA gets your spot when you use it (not again for the same park,
  band and mode within 10 minutes). It works during a POTA activation (Start Activation, or MY_POTA_REF in the QSO
  panel) once the QSO panel has your frequency; until then it is dimmed, and its tooltip says why. While a contest runs
  it asks first, as contests often don't allow spotting yourself: **End Contest and Spot**, **Spot Anyway** or
  **Cancel**. Nothing in Offline Mode.
- **Contest** (a checkered flag), while a contest runs: its name, **End Contest**, and **Contest…** to open its window.
  The Operating view's toolbar has it too.
- **Park-to-Park**: hunts other parks' activators while your activation runs, those at parks you haven't hunted first.
  It is the same switch as the Park-to-Park tick in the [Spots panel](#spots) and on the map; lit while on, dimmed
  when no activation runs.
- **Offline** and **Night**, at the right: [Offline Mode](#offline-mode) (nothing fetched or sent, for when there is no
  signal) and [Night Mode](#night-mode) (red, for your night vision), lit while on. They are the same switches as in
  Settings → General and the ADIF Lint menu.
- **A button for each panel**, at the far right, as in the Operating view: lit while its panel shows; click one to show
  or hide it.

Its frames are yours to arrange, as the Operating view's are: close one, split it, put it in a tab or move it, and drag
the lines between them. The view keeps them as you left them. **Restore Default Layout** in Layout Options brings back
its five panels as they came, and **Reset Panel Sizes** evens out their sizes.

## The Operating view

The **Operating view** of ADIF Lint's window holds the panels you operate with, each in a frame,
so nothing hides behind anything else. You choose which panels it holds and where; ADIF Lint keeps
the arrangement for next time.

Its toolbar has two parts. At the left, after the views, is the **layout menu**, named for the
layout in use (Map Focus, Log Focus, Spots Focus, All-in-One, one of your own…): click it for Layout Options, the same menu
as in the ADIF Lint menu. Beside it is the **mode**, as in the Activation view's toolbar: **CW**, **Phone** or **Data** puts
that mode in the QSO panel (Phone SSB or the phone mode you last logged, Data FT8 or the data mode you last logged) and
lists only its spots; **All** lists every mode's spots and leaves the QSO panel's mode as it is. The two toolbars' mode
buttons are one setting: change it in one view and the other follows.

At the right are **Offline** (nothing fetched or sent, for when there is no signal) and **Night** (the red look that keeps
your night vision; the Mac's own appearance stays as you set it), each lit while it is on, then a **button for each panel**
(QSO, Log Table, Spots, QSO Details, “Elmer” Operating Aids, Clocks), lit while that panel shows, wherever it
shows: click one to show or hide its panel. A panel the layout has no place for gets a frame of its
own: the Log Table and Spots under the largest frame, the others at the right. The Static Map has no button here (it is the
Activation view's; Panels shows it in the Operating view as before). When the window is too narrow for
them, the panel buttons move into the toolbar's overflow menu (») at its right, as Show and Hide items. While a contest
runs, a **Contest** menu (a checkered flag) sits before Offline and Night: the contest's name, **End Contest**, and
**Contest…** to open its window.

![The Operating view on a sample log: the Interactive Map over the Log Table on the left; QSO, QSO Details and the Clocks on the right](images/operating-console.png)

### Opening it

- **Start Logging** opens it for everyday logging (the Map Focus layout): the Map, the QSO panel beside it. The Map is
  set for operating each time: **On the Air**, spots from the **last 5 minutes**, the hunt as you ticked it (see
  [Spots](#spots)), and zoomed to **2.5×** about your Home View, or about where the map was (your station while
  that can't be told yet).
- **Start Activation...** opens the Activation view and then the Start Activation window: the QSO panel the
  whole height on the left, so Log QSO is always in sight; on the right, QSO Details beside the
  Static Map, then the activation's log, then the spots (arrange them as you like: see [The Activation view](#the-activation-view)). Press Start to open the activation log
  with its station profile and fields ready (see
  [Station profiles and activations](#station-profiles-and-activations)).
- **Start Contest...** opens the Log Focus layout: the log over QSO Details, the QSO panel beside them (see
  [Contests and Field Day](#contests-and-field-day)).
- **Spots & Hunting...** opens the Spots Focus layout: the Map over the spots and Operating Aids, the QSO panel beside them.
- **Operating**, under Views in the ADIF Lint menu, opens it as you left it.

Start Logging and Start Contest need an ADIF log open, as the QSO panel does: on anything else they say why and leave
everything as it was. Start Activation can start a new log file instead. Each keeps what you have typed in the QSO
panel, and gives its call field the keyboard. The status bar along the window's bottom shows the log, the last action, a
short summary from each panel that has one (the Spots panel's count, the Log Table's, Sync Activity's state: hover one
for the whole sentence, or click it to keep it open) and the UTC date and time.

### The panels

**Panels** (in the ADIF Lint menu, beside Layout Options) shows or hides each one. Each
item says what it will do (**Show Interactive Map**, **Hide Interactive Map**). The Operating view's toolbar has a button for
the ones you use most, lit while it shows; in its own window, the Map's **More** menu has a **Panels** menu of the same
ones. A panel opens in the view when the view holds it, else in a window of its own (its toolbar button always gives it a frame). **Place ▸**, at the end of
**Panels**, puts a panel beside a frame or in a tab with it, in the Operating and Activation views; so does dragging its button
from the toolbar onto a frame.

A panel's window is titled with its name in the language ADIF Lint shows, and follows a change of language at once,
with no restart, as its frame in ADIF Lint's window does (the Interactive Map's when it next reads the log). The Static Map, QSO Details and “Elmer” Operating Aids are panels
to look at: a click in one leaves the keyboard where it was (in the editor), unless you click its title bar or
something you type in.

| Panel | What it is for |
|---|---|
| **QSO** | Logging a contact ([Logging with the QSO panel](#logging-with-the-qso-panel)). |
| **Log Table** | The log as a sortable, editable table ([Log Table](#log-table-summary-and-worked-before)). |
| **Interactive Map** | Where you've worked, and who is on the air now ([Interactive Map](#interactive-map)). |
| **Spots** | The activators and stations spotted, as a table ([Spots](#spots)). |
| **QSO Details** | Who you are working, why the contact is worth having, what the lookup found. |
| **Static Map** | The contact and your station on a small map, and the spot's card. |
| **“Elmer” Operating Aids** | Facts for what you are doing (Everyday, Hunting, Activating, a satellite's pass), the scripts as steps, your QSOs with the call before, suggestions, and the band plan and Q-codes, as much as its height has room for ([“Elmer” Operating Aids](#elmer-operating-aids)). |
| **Clocks** | UTC, your local time and the time zones you choose. |
| **Spot Configuration**, **Your Station** | Settings' sections, to keep in sight while you operate. |

How the Map looks is set in Settings, on the **Map Display** page (see
[Map Display and export](#map-display-and-export)).

A panel you close in the Operating view (with Panels, a toolbar button or its frame's close button)
opens there again in the same place.

To give a panel more room, or put it on another display, choose **Open in New Window** in its frame's **⋯** menu (the
Interactive Map's **More** menu and its submenu in the menu bar have it too): the panel leaves its frame for a window of its own, and the other
frames take the room. The layout keeps its place: close the window, and the panel opens in the Operating view again; choose a
layout, and the panel goes back at once.

### Layouts

**Layout Options** (in the ADIF Lint menu, and the layout menu at the left of the Operating view's toolbar) has four
standard layouts, each named for the panel with the most room, and your own. Each one's tooltip says what it shows. In
all four the QSO panel takes the right-hand third at its full height, so **Log QSO** is always in sight, and it stays
where it is when you change layouts:

| Layout | Made for | What it shows |
|---|---|---|
| **Map Focus** | Everyday logging (Start Logging) | The Map, the QSO panel beside it |
| **Log Focus** | Contests and Field Day (Start Contest) | The log over QSO Details, the QSO panel beside them |
| **Spots Focus** | Finding and working what is on the air (Spots & Hunting) | The Map over the spots and “Elmer” Operating Aids, the QSO panel beside them |
| **All-in-One** | The Map, the log and the spots together, on a large screen | The Map over the log and the spots, the QSO panel beside them |

**Start Activation...** has a layout of its own, made for a park or summit.

Earlier versions had other layouts. If you left the Operating view in one of them, it opens in the one with the nearest
panels: Spots Focus for Chasing, DX Chasing, Spot Hunting and QSO + Spots; Log Focus for Contest and the QSO-and-log
Logging; All-in-One for the earlier All-in-One, Split Console, Stacked Console and Map Focus; Map Focus for the rest.
Layouts you saved yourself are kept.

**Each layout keeps your changes.** The panels you add or close (and where a closed one goes
back), the tabs, splits and frame sizes, and where the panels' own windows are, are kept for the layout
you changed, so choosing another and coming back finds it as you left it. **Restore Default Layout** (on
while the selected layout has changes) restores its original or saved arrangement and forgets where its
panels' own windows were; **Reset Panel Sizes** keeps its panels and only evens out their sizes.

**The other windows belong to no layout.** Check Log, Bulk Edit, the imports and uploads, Settings and the rest stay
where they are when you choose another layout. **Reset Tool Windows** (on once you have moved one) puts them all back in
the middle of the screen at their first size.

**Save Layout As…** keeps the Operating view as it is now (its panels, tabs and frame sizes, whether the Map's
sidebar, list and selected panel show, and where the panels' own windows are) as a layout of your own, under a name. Choose
**Delete Saved Layout…** to remove a saved layout; it is available when a saved layout is
selected. Saving under a name you have used replaces that layout. **Visible Panels** lists every
panel, checked while it is in the Operating view, to put it in or take it out. An item that can't be used now is dimmed,
and a shortcut you gave it (System Settings → Keyboard → Keyboard Shortcuts → App Shortcuts) does nothing until it
can.

### Frames, tabs and regions

Each frame has a header: its panel's name (a menu to choose what the frame shows: one already in
another frame swaps with it), its tabs when it holds more than one panel, the **⋯** actions menu
and the close button, which closes the panel in front. Right-click (or Control-click) anywhere on the header, its
name and tabs included, for the same menu as **⋯**. An action that doesn't apply to the frame as it is (Side by Side,
One Above the Other and Move Frame with one frame in the view, Move to Its Own Frame with one tab) is dimmed.

Everything a drag does can be done from the **⋯** menu too, from the keyboard and with VoiceOver:

| ⋯ menu | What it does |
|---|---|
| **Add Tab ▸** | A panel as a tab in this frame (from its own frame, or opened into this one). |
| **Split Right ▸**, **Split Down ▸** | This frame's region split in two, the panel you choose in the new half. |
| **Move** *panel* **to Its Own Frame** | The tab in front out into a frame of its own. |
| **Side by Side**, **One Above the Other** | The frames of this split arranged that way (the ticked one is how they are). |
| **Move Frame ▸** | The frame along an edge of the window (left, right, top or bottom), the whole height or width. |
| **Close** *panel* | The panel in front closed; it comes back to this place when you open it again. |
| *Panel* **Settings…** | Settings, at the page for that panel: QSO's is Station & Profiles, the Interactive Map's Map Display, the Spots panel's Spot Sources and Sync Activity's Sync. The other panels have none. |
| **Find on Map**, **Focus Map**, **Save View…**, **Copy Map**, **Export PNG…** | With the Interactive Map in front: the Map's own commands, as in the **Interactive Map** menu (in the ADIF Lint menu). |

With VoiceOver, each frame is a group named by the panel in front: VO-Shift-M on it opens the same
menu, and VoiceOver is told whenever the frames change (a layout chosen, a frame added, moved,
closed, split or made a tab).

Drag a frame by its header onto another frame:

- onto its **header**: it becomes a **tab** there (the header is highlighted);
- near one of its **edges** (the outer quarter): it goes **beside** that frame, on that side, the
  two sharing the frame's room (the half it would take is highlighted);
- onto its **middle**: the two **swap** places (the frame is outlined).

A panel's button in the toolbar drags the same way: drop it on a frame's edge to put the panel beside
that frame, or on its header or middle to put it in a tab there (Escape cancels). A panel already
showing moves there. A click on the button still shows or hides the panel. Right-click a panel's
button for **Show** or **Hide** and **Place ▸**: **Left of…**, **Right of…**, **Above…**, **Below…**
and **In a Tab with…** each frame. The menu bar has the same **Place ▸** under **Panels**, a submenu
for each panel, for the keyboard and VoiceOver. The World Map and Logbook views hold their own panels,
so Place works in the Operating and Activation views.

Click a tab to bring its panel to the front; the panels behind their tabs stay open. Drag a
divider between frames to resize them. A frame is never smaller than its panel needs: a panel put
in a small frame (chosen in its menu, swapped or split in) takes room from the frames beside it,
and the window grows if it has to.

### QSO Details

**QSO Details** shows who you are working as you type the call in the QSO panel, as the Map's selected
panel does for a spot:

- the call, the operator and where they are, from the QSO panel and its lookup;
- **Why this contact**: on your watch list; a duplicate (this call on this band and mode today,
  UTC, which a program counts once); in an activation, new for it; otherwise a new DXCC entity,
  band or mode for this log, or worked or confirmed there already; park to park when they give
  a reference, and a park you haven't hunted; and your QSOs with the call before;
- **Lookup**: what the lookup found (see [Looking up the call](#looking-up-the-call)): country
  and zones, grid, distance and bearing, local time, LoTW, worked before in your other logs, the
  park;
- **This QSO** (band, frequency, mode and reports), and **Your QSOs with this call**, the latest first.

After **Log QSO** it keeps the contact just logged, marked **Logged**, until you type the next call or make another log active.

**A logged QSO:** choose a row in the Log Table and QSO Details shows that QSO instead, under a line naming it ("Logged QSO
#2: K7BKV, 2026-10-02 15:04"). It shows the operator and where they are, and the grid square, distance and bearing from where
you were. It also shows the park, how the QSO was confirmed (LoTW, QSL card, eQSL, or not yet) and the comment. Under those come
the QSO itself and your QSOs with the call. With several rows chosen it shows the first, and says how many more. **Back to New
QSO**, typing in the QSO panel, or making another log active brings back the contact in the QSO panel.

![QSO Details for DL2XYZ: a new mode for Germany on 20m, the lookup's country, grid, distance and local time, and this QSO](images/qso-details.png)

### The Static Map

The **Static Map** shows the contact in the QSO panel and your station on a small map, with the way
between them and the distance and bearing under it. Both are always in view, with their surroundings: however
near the contact is, the map shows about 2,400 km across and down. Coasts, lakes and international borders are
Natural Earth's (1:50 million, and 1:10 million when you choose a small region); closer in, so are the lines of states and provinces.

- **The contact** is where its details put it, the best first: the LAT and LON you typed; a grid
  square you typed (four characters or more); a park you typed, when POTA's park list (Settings →
  Reference Data) has it; the callbook's position, else its grid square; where its spot places it;
  else in its country (roughly). A field the lookup filled counts as the callbook's until you change
  it, so an activator is at the park, not at home. The caption names the place: its grid square or
  park, else its position in degrees; placed by its country, it says **Approximate home location** and the country.
  The Interactive Map marks the contact at the same place (see
  [The contact you are logging](#the-contact-you-are-logging)).
- **Your station** is where MY_LAT and MY_LON put it, else at MY_GRIDSQUARE (a station profile's
  or a park's), else at Your Station's grid in Settings, else at the grid the log uses most (as
  the Map's home).
- **Spot Info** (the ⓘ button, on at first): while the station is spotted, a card of its spot:
  what to tune, why it is worth having, its park, and how fresh the spot is, whatever the hunt's ticks and the Map's filters leave out. The card sits in a
  corner clear of both stations.
- After **Log QSO** it keeps the contact just logged, its caption marked **Logged**, until you type the next call or make another log
  active.
- **A logged QSO** chosen in the Log Table is shown instead, as in QSO Details. The map shows the way from where you were (the
  record's MY_LAT and MY_LON or MY_GRIDSQUARE, else your station), and the caption starts with the line naming the QSO. With
  several rows chosen, the others are small dots and the map fits them all. Typing in the QSO panel brings back its contact.

Right-click the map for its menu; a frame's ⋯ menu has the same items. Each choice is kept:

- **Size**: **Small**, **Medium** or **Large** makes the map about 180, 280 or 420 points high. In the Operating or
  Activation view the frame's divider moves to fit, taking the room from the frames under it first. In its own window, the
  window's height changes. **Fill the Frame** (at first) lets the map fill whatever room it has.
- **Show**: **The Contact** (with your station and the way between, at first), **Spots (the Hunt's)** and **Log History (Your
  QSOs)**, each a tick.
  - Spots are the stations the Spots panel lists (else the Interactive Map's On the Air), as small dots. Those you need are
    green, and the one chosen in the Spots panel is a larger pink dot, rimmed in white, with its call.
  - Log History draws your QSOs, each where its record says (LAT and LON, a grid square), else in its country. Confirmed
    QSOs are solid dots, the others rings.
  - **Spots' Colour**, **Chosen Spot's Colour** and **Log History's Colour** give each a colour of your own (**Standard** puts
    the first one back). With a colour of your own, the spots you need are in it and the others are fainter.
  - With The Contact unticked, the caption names the region and what is shown.
- **Overlays**: **Grid Squares** (fields across much of the world, squares closer in), **Countries** (their names, where there is room; the borders are always drawn), **US States**,
  **CQ Zones**, **ITU Zones** and **Day and Night** (where it is night now, shaded and drawn again each minute).
- **Region**: **Follow the Contact** (at first: the contact and your station in view), **Whole World**, a continent, or
  **Choose Region…**: drag a box on the map (Esc to stop). The box is kept as **My Region**, there to choose again.
- **Copy Map** puts a picture of the map and its caption on the clipboard.

![The Static Map of DL1ABC from its spot: Europe and North America, and the spot's card with its frequency, band, age, comment and distance](images/static-map.png)

### Clocks

The **Clocks** panel shows the time in LED digits, each clock with its date: **UTC** (green, the
time QSOs are logged in) and your **local** time (amber, with your time zone) at first.

- Control-click between the clocks for the panel's menu. **Add Clock** adds another: UTC or local
  time; a city operators often keep (New York, Chicago, Denver, Phoenix, Los Angeles, Anchorage,
  Honolulu, London, Berlin, Tokyo, Sydney); or any time zone under **Other Time Zones**, by region.
  A city's clock is blue and named for its city. **Remove Clock** removes one (the last one stays).
- Drag a clock to move it: a line shows where it will go. **Move Left** and **Move Right** in its
  menu (dimmed at the ends), **Option-Left Arrow** and **Option-Right Arrow** with the keyboard on it
  (Tab reaches a clock with keyboard navigation on), and VoiceOver's actions move it too; VoiceOver
  says its new place.
- Control-click a clock for its own menu, which sets how that clock looks:
  - **Style**: **Digital** or **Analog**. Digital has two faces: **LED**, seven-segment digits
    that lean a little, and **VFD**, the upright dot-matrix characters of a vacuum fluorescent
    display, each glowing, with the unlit dots faintly there. Analog has three faces in the panel's LED look:
    **Studio**, a ring of sixty LEDs that fills with the seconds, as in a broadcast studio;
    **Dial**, a numbered scale like a rig's dial (with 13 to 24 inside when the clock is 24-hour);
    and **Minimal**, bars and a dot that goes round with the seconds.
  - **Colour**: **By Time Zone** (UTC green, local amber, a city's blue), or green, amber, blue,
    red, violet or white.
  - **Size** and **Label Size**: small, medium or large; the label size is the name's
    (LOS ANGELES · PST) and the date's.
  - **Time Format**: **24-Hour** or **12-Hour** (AM and PM lit beside the digits, or on the face),
    and **Show Seconds**.
  - **Show Date**.
  It also has Add Clock and **Remove This Clock**. Each clock keeps its own look.
- The clocks share the panel's width, as many to a row as fit; each row is as tall as its tallest
  clock.
- Out of ADIF Lint's window, the clocks are in a window of their own, a normal window: it stays on screen while you
  work in another application, and goes behind Nextpad++'s window when you click there. Click it to bring it in
  front. It can be minimised, and shows in Mission Control and when you cycle windows with ⌘`. It opens where you
  left it, at the size you left it, also after Nextpad++ starts again (the first time, in the middle of the
  screen); the layout in use keeps its place, as it does for every panel's own window.

![The Clocks panel: UTC, local time in 12-hour time, Chicago, and London, Tokyo and Sydney as analog Studio, Dial and Minimal faces](images/clocks.png)

## Station profiles and activations

**Station profiles** are named sets of your station's own fields: callsign, operator,
grid, state, county, rig, antenna, power; its Station Facts; the TQSL Station Location and
certificate its LoTW uploads use; and the QRZ.com Logbook and LoTW accounts its QSOs use. They
are in Settings, **Station & Profiles**, under **Station Profiles** (below Your Station): open it from the sidebar, the
QSO panel's **Station** pop-up menu (**Edit Profiles…**) or Start Activation's **Profiles…**. Each profile is a card:
click its heading to open it, change its
fields, and press **Save** (**Revert** puts back what is saved). The grid must be a Maidenhead
locator and the power a number of watts; callsigns are upper-cased and the grid written as ADIF
writes it (EN52wa). **Add…** makes a profile from Your Station's callsign and grid,
**Duplicate** copies one, **Activate** makes it the one in use now (the QSO panel and Sync's
Station fields step write its fields), **Default** makes it the one in use each time Nextpad++
starts, and **Remove** deletes it (a profile you later add with the same name isn't in use until you choose it) once you
answer its question: a sheet on Settings' window names the profile and says
what goes with it (its station fields, Station Facts, LoTW upload settings and logbook account choices; QSOs already
logged keep their station fields), and for the profile in use or the default, what follows: New QSO then writes the
log's own station fields, or Nextpad++ then starts with the profile last in use. **Cancel** (or Escape) keeps it.
A card's pills say which is **Active**, which is the **Default**,
and which sign for LoTW. **Your Station**, on the same page, chooses the profile in use too: **Profile in use**
has a segment for the log's own fields (**Log's Own**) and one for each profile (a pop-up menu when there are more than
five profiles). Profiles are kept in `ADIFLint-profiles.adi` in the plugin config folder; the default as
`profileDefault` in ADIFLint.ini.

**LoTW Uploads** in a profile: the **TQSL Location** its uploads sign with (TQSL's Station
Locations are listed, or type one), and its **TQSL Certificate**: the Station Location's own
callsign unless you choose another, when one location serves several calls (a club call, a
special-event call, your old call).

**Logbook Accounts** in a profile: for QRZ.com Logbook and LoTW, which take an account for
each logbook, the account this profile's QSOs use. **By the log's callsign** (the default)
uses the account named with the log's station callsign, else the first. Only an account that is switched on and usable
is used: when the one chosen here isn't, the profile goes by the log's callsign, among the accounts that are.

The **TQSL Certificate** pop-up menu lists the callsign certificates TQSL holds on this Mac, by
callsign and serial (an expired one says so; hover over one for its DXCC entity, QSO dates and
validity). Choosing one keeps it in the profile at once. **If its key has a passphrase, ADIF Lint
asks for it**: it opens the certificate's private key with what you type, as TQSL does, refuses a
passphrase that does not unlock it, and keeps the right one in your Keychain (never in the
profiles file); **Cancel** leaves the profile's certificate as it was. A certificate whose key has
no passphrase, or whose key this Mac doesn't have (TQSL signs only where the certificate was
requested, or after its `.p12` file is loaded in TQSL), is kept without asking. The line under
the pop-up menu says which, and **Forget Passphrase** (or **Enter Passphrase…**) is beside it. Upload
to LoTW passes the passphrase to TQSL with `-p`. **Refresh List** reads TQSL's certificates again;
**Open TQSL…** opens TQSL to request a certificate or load a certificate file. **The Station
Location's own** signs with the location's callsign.

The one TQSL certificate password an earlier version of ADIF Lint saved is used without asking: when a profile chooses a
certificate it unlocks, it becomes that certificate's passphrase, and Upload to LoTW tries it for a certificate that
has no passphrase of its own saved.

**Station Facts**, in each profile's card (**Station Facts…** in Operating Aids' Scripts menu
opens the QSO panel's profile there), are what Operating Aids' scripts say of your station: your
name and QTH as you give them on the air, the year you were licensed, your age, the weather,
your club, and a line about your station, with the profile's rig, antenna and power (MY_RIG,
MY_ANTENNA and TX_PWR, which are written with each QSO). The facts stay with the profile and are
never written into a QSO; leave any of them empty.

The QSO panel's first row, **Station**, chooses what it writes for your station: **From the log**
(the station fields of the log's last record) or a profile, whose fields fill their rows and are written
in every QSO even when not shown. Beside it, what that means: your call, grid, power, rig and
park ("KW9D · EN52wa · 5 W · Elecraft T1").

![Start Activation: POTA with two parks, the Portable profile, and the log file named as POTA asks](images/start-activation.png)

**Start Activation...**:

- **Program** POTA, WWFF or SOTA, and the **References**: one or more parks for POTA (a
  two-fer: `US-7929, US-1234`), one WWFF reference, one summit. For POTA, type part of a
  park's name and choose it from the list, as in the QSO panel. The table shows what your
  logs say about each.
- **Station**: Your Station (Settings) or a profile.
- **Log to** a new log file in the folder you choose, named as the program names logs
  (`KW9D@US-7929+US-1234-20261009.adi`, `KW9D @ KFF-1234 20261009.adi`,
  `KW9D_W7A-AE-001_20261009.adi`), or the log that's open. A file that already exists is
  opened, not replaced.
- **Start** opens the QSO panel on that log. Every QSO gets the activation's fields (POTA:
  MY_SIG POTA, MY_SIG_INFO and MY_POTA_REF with the parks; WWFF: MY_SIG WWFF, MY_SIG_INFO
  and MY_WWFF_REF; SOTA: MY_SOTA_REF) and your station's, and the QSO panel's top line shows the
  progress: "US-7929 today: 8 of 10", "KFF-1234: 30 of 44", "W7A/AE-001: 3 of 4 stations".
- **Finish…** (with the activation's log in front) ends the activation, opens Check Log
  and Export Activation Logs for the program, and says what's next. For POTA, **Open
  pota.app Uploads** opens the page where each park's file is uploaded
  ([POTA: submitting logs](https://docs.pota.app/docs/activator_reference/submitting_logs.html),
  checked 2026-10-09).

## Sync Activity: QSOs from WSJT-X and other programs

**Sync Activity...** adds the QSOs other programs log
to a log you choose, as they log them, and shows what arrived and where it went. It is an
operating panel: a window of its own, or a frame of the Operating view, in its layouts
and its Visible Panels, and in the Panels menu (**Show Sync Activity**). It listens for the message a program sends when you log a contact, or
watches a log file a program adds to. The programs are set up in **Settings → Applications**
(see [Applications](#applications) below); **Listens to** names them and **Applications…**
opens that page. It only listens to the programs and sends them nothing, and it takes messages only from
this Mac unless you switch on **Accept from other computers** there.

![Sync Activity listening for WSJT-X, ADIF over UDP, N1MM and logger commands, with each arrived QSO and where it went](images/sync-activity.png)

**Show** lists the applications above the list: **All**, then each application that logs QSOs, with a mark for what it
is doing (a check in a green circle hearing, an empty blue circle listening, an orange triangle
needing attention, a grey circle with a minus stopped or off; VoiceOver says which, in the words
its card in Settings uses) and how many of the rows are its. Choose one to see only its QSOs; choose it again, or All, to see them
all.

**Add QSOs to**: **Choose…** an `.adi` log, or **Use the Open Log**. Where each QSO goes:

- The log is the document in front: added at its end, one undo step per message, with the
  caret left where it is. If it is read-only, the QSOs wait in the queue.
- The log isn't open in Nextpad++: added to the file.
- The log is open in another tab: kept in a queue (`ADIFLint-queue.adi` in the plugin
  config folder) and added when you switch to it, or with **Add N Queued QSOs**. The queue
  survives quitting Nextpad++. If the queue file can't be written, the QSOs are kept until
  Nextpad++ quits, and the status line says so.
- No log chosen yet: kept in the queue, and added to the first log you choose.

A QSO the log already has (same call, band and mode, starting within 2 minutes) isn't
added again. A log with broken structure (wrong lengths, a record without `<EOR>`) isn't
touched: the QSOs wait in the queue until it's repaired. A message without a call, date,
time, mode, or band or frequency is listed as **Not logged** and left out.

**Start** listens and **Stop** stops; **Start when Nextpad++ starts** (here, or its switch in
Settings → Sync) starts it every time. In a view, the status bar says whether it listens and how many QSOs wait
("Sync: listening to 2 sources · 3 queued"). Right-click the list for the buttons' commands (Add Queued QSOs, Copy as
ADIF, Clear List, Start or Stop) and **Hide Buttons**; the commands stay in that menu while the buttons are hidden.
The headline says what it listens to, and the table lists every QSO that arrived and what
became of it. Double-click one added to the open log to go to its record; **Copy as ADIF**
copies the selected ones, and **Clear List** empties the list.

**Sync** says what each online logbook of your Sync pipelines is doing (QSOs waiting, sent, or
stopped), with **Send Now** and **Sync Settings…**. The log above (**Add QSOs to**) takes the
QSOs no pipeline takes.

### Sync

**Settings → Sync** decides what happens to the QSOs your applications log, and when. Each
**pipeline** is a card: **Add…** makes one (QSOs from every application that logs them, with the
Station fields and Country data steps, into Sync Activity's log), and its switch (the card's first row) turns it off without
removing it; **Remove Pipeline**, a log file's **Remove** and a step's **Remove Step** each ask first, in a sheet. Open
it: under its **Name**, it is made of sub-cards, one for where its QSOs come from, one for each step, and one for each
place they go, each opening to its settings. Every change is kept as you make it.

- **From** (**Sources**): the applications whose QSOs it takes (Settings → Applications; at first,
  every one that logs QSOs), and **local log files**: **Add Log File…** chooses a log on this Mac,
  and each QSO added to it from then on (by the QSO panel, or typed) goes through the pipeline.
  The QSOs it holds when you add it are left as they are.
- **Then**: the steps, run in order on each QSO before it goes into the log. **Add Step** adds one,
  and a kind may come more than once; each step's sub-card has **Move Up**, **Move Down** and
  **Remove Step**.
  - **Station fields**: the fields a QSO doesn't have (MY_GRIDSQUARE, MY_RIG…) from the station
    profile for its STATION_CALLSIGN, else the active profile.
  - **Country data**: DXCC, COUNTRY, CQZ, ITUZ and CONT from the call's prefix, where the QSO has none.
  - **Park data**: the POTA or WWFF park the other station is activating, from its newest spot on
    the band up to an hour before the QSO (POTA_REF or WWFF_REF, SIG and SIG_INFO), or from SIG and
    SIG_INFO; for a POTA park, its grid square and (in the US) state where the QSO has none.
  - **Program data**: the same for SOTA, IOTA, GMA and the other programs Spothole carries
    (SOTA_REF, IOTA, SIG and SIG_INFO). The spots are those the Map's spot feeds have.
  - **Add a field**: a field and value, added where the QSO has none, or set over a value it has
    (**Replace a value the QSO has**).
  - **Remove a field**: a field taken out of each QSO (a program's own APP_ field, say).

  A QSO the log already has (the same call, band and mode within two minutes) is skipped.
- **To**: the **Log** it goes into (required: it keeps the record of what was sent; Sync Activity's
  log at first, or **Choose…**, or **Use the Open Log**; a local log file it takes QSOs from can be
  its log too), a **Local logbook** (Settings → Database), and the online logbooks:
  **QRZ.com Logbook**, **Club Log** and **eQSL** in this version, each a sub-card with its switch,
  its timing (**When**: **As logged**, **At the end of a session**, when you stop Sync or no QSO has come for
  20 minutes, **Every 30 minutes**, **Daily at 23:00** (the Mac's time), or **Only when I ask**: Send Now, or
  Uploads & Confirmations), and **Wait** *N* **minutes after a QSO before sending it**, so that a
  correction you make in the program reaches the log first. None is on until you switch it on:
  nothing is sent without your asking. Each sends as that service's account in Settings → Accounts:
  the first one that is switched on and usable.

**Start Sync** and **Stop Sync** are Sync Activity's Start and Stop. Sync runs while Nextpad++
runs, whether or not Settings or Sync Activity is open. How it sends:

- Only the QSOs a pipeline took in are sent, never the log's older ones. A QSO the log already
  marks as sent to that service (Y) isn't sent again, and one marked not to send (N) isn't sent.
- Each service at the rate it allows: QRZ.com one QSO a request (a plain insert: never a
  replacement, which would undo a confirmation); Club Log up to 100 a request, within the 60 a
  minute and 1,000 a day your Club Log account allows (all your programs together); eQSL one at a
  time. Many QSOs waiting (after Offline Mode, say) go as a batch where the service takes batches.
- A busy service (a timeout, a server error, too many requests) is tried again later: after a
  minute, then longer, up to an hour, or as long as the service asks. One that refuses your
  account (a wrong key, a QRZ.com key without a subscription) stops until you fix the account and
  press **Send Now**. One QSO the service refuses (outside the logbook's dates, say) is left with
  its reason, and the others go on.
- A QSO sent is marked in the log (QRZCOM_, CLUBLOG_ or EQSL_ upload status Y, with the date), as
  Uploads & Confirmations marks it: at once when the log is the open document or not open at all,
  else when you next switch to its tab. A QSO no longer in the log, or there twice, isn't marked,
  and the service's line names it.
- Nothing is sent while Offline Mode is on. What waits is kept in ADIF Lint's database, so it is sent after Offline Mode ends or the next
  time Nextpad++ starts.

Each card's pill says **Running**, **N waiting**, **Ready** (Sync stopped), **No log**, **Needs
attention** or **Off**, and each online logbook its own pill (**Sending**, **N waiting**, **N sent**,
**Ready**, **Needs attention** or **Off**, the words Sync Activity uses) and line. The pipelines are kept in ADIFLint.ini
(`syncPipelines`, `sync.p1.…`).

### Applications

**Settings → Applications** lists the programs ADIF Lint listens to, a card each, as
Accounts lists the online services. **Add…** offers the programs it knows, by kind (digital
modes, loggers, radio control, files); choose one and its card opens, saying how to set the
program up to send here. A card's heading has:

- **A state pill**:
  - **Off**: its switch is off; it keeps its settings.
  - **Ready**: Sync Activity is stopped.
  - **Listening**: nothing heard yet.
  - **Hearing**: a message came in the last minute.
  - **Needs attention**: its port is in use, its multicast group isn't one, or its file
    isn't chosen or isn't there yet. The line in the card says which.

  rigctld's says **Connected**, **Connecting** or **Not answering** while it is asked, and **Ready**
  when another radio is chosen.
- **What it gives**: **QSOs**, **Radio** (**Used for the radio** when New QSO follows it),
  **Decodes** (WSJT-X's and JTDX's, as spots your station heard on the Map) or **Spots**.

Opened, a card has its switch first (off keeps its settings), then its **Port** (empty is the program's usual one), the
**Multicast group** (WSJT-X, JTDX, JS8Call), rigctld's **Address**, or the **File** to watch (**Choose…**), N1MM Logger+'s
and MacLoggerDX's **New QSO follows its radio**, and **Save** (not for a watched file) and **Remove** (it asks first: what
the application sends stops coming in, its settings go, and New QSO stops following its radio if it did).
Drag the cards into any order, or Control-click a heading for **Move Up**, **Move Down**, **Move to Top**, **Move to
Bottom** and **Reset Card Order**; Option-Up Arrow and Option-Down Arrow move a card too.

| Program | Port | What arrives |
|---|---|---|
| WSJT-X, JTDX | UDP 2237 | *QSO Logged* and *Logged ADIF* when you log a QSO (the ADIF one is kept), and the decodes |
| JS8Call | UDP 2237 | Its API's `LOG.QSO` message |
| N1MM Logger+ | UDP 12060 | Its contacts as they're added, and its edits and deletions of them; its RadioInfo |
| MacLoggerDX | UDP 9932 | Its Log Report when you log a QSO, its Radio Report; it shares the port with fldigi or another listener |
| ADIF over UDP, POTACAT, Ham Radio Deluxe | UDP 2333 | An ADIF record per QSO |
| Wavelog (WaveLogGate) | UDP 2334 | The ADIF of each QSO logged in your Wavelog |
| GridTracker, logger commands over TCP | TCP 52001 | What GridTracker sends to DXKeeper or HRD Logbook |
| Hamlib rigctld | TCP 4532 | The radio's frequency, mode and PTT, asked once a second |
| WSJT-X's log file, an ADIF file | file | The QSOs added to the file from now on |

Programs on the same port share it: WSJT-X and JTDX can both send to 2237, each message told
apart by its sender, and each card counts its own. A program switched off has its messages
dropped even when another on its port is on. A watched file catches the QSOs added to it from
now on, not the ones already in it (**Import... → WSJT-X log file** adds those), and works
however many other programs use WSJT-X's messages; the same QSO from WSJT-X's log file and its UDP Server is
added once.

#### Setting up the other programs

- **WSJT-X** and **JTDX**: Settings → Reporting → **UDP Server** `127.0.0.1`, port `2237`
  (WSJT-X User Guide v3.2.0-rc1, section 6.5). If GridTracker or JTAlert already listens on
  that port, the card says the port is in use. Then watch WSJT-X's log file instead, or
  share the messages through a multicast group: type the same group address in WSJT-X's UDP
  Server and the card's **Multicast group** (one from 239.255.0.0 to 239.255.255.255, the
  local range of RFC 2365), and choose the loopback interface among WSJT-X's Outgoing
  interfaces. The other programs must join the group too.
- **JS8Call**: Settings → Reporting: tick **Enable UDP Server API** and set the UDP Server
  to `127.0.0.1` and WSJT-X's port. Or, under N1MM Logger, tick **Enable
  sending logged contacts to N1MM logging software** with port `2333`, and add the ADIF over UDP
  card.
- **N1MM Logger+** runs on Windows: in Config → Config Ports… → Broadcast Data, tick
  **Contacts** (and **Radio**, for New QSO to follow its radio) and give this Mac's address and port, such as
  `192.168.1.20:12060`, then switch on **Accept from other computers** on the Applications page
  ([N1MM: External UDP Broadcasts](https://n1mmwp.hamdocs.com/appendices/external-udp-broadcasts/),
  read 2026-10-10).
- **GridTracker**: log to DXKeeper with address `127.0.0.1` and port `52000` (GridTracker
  sends DXKeeper's log command to that port + 1, 52001), or to HRD Logbook with port
  `52001`, and add the GridTracker card. Logging to N1MM or Log4OM with port `2333` uses the ADIF
  over UDP card instead.
- **Ham Radio Deluxe** runs on Windows. Its Logbook's QSO Forwarding sends each QSO over
  UDP: point it at this Mac's address and port `2333`, add the Ham Radio Deluxe card, and switch on
  **Accept from other computers**. HRD doesn't publish the message's format and ADIF Lint reads ADIF records,
  so check that your first QSO arrives.

- **MacLoggerDX**: Preferences → Station: tick **UDP Broadcast**, and add the MacLoggerDX
  card here. MacLoggerDX sends its reports to your network's broadcast address every 5
  seconds and when you log a QSO
  ([MacLoggerDX Help: Scripting and UDP](https://dogparksoftware.com/MacLoggerDX%20Help/mldxfc_script.html),
  read 2026-11-07). A Log Report becomes a QSO: CALL, FREQ, BAND, MODE (FSK as RTTY, since
  ADIF has no FSK mode), TX_PWR, DXCC, COUNTRY, QTH, STATE, NAME, and the date and time it was
  logged, in UTC. Its own N1MM option (port 12060) works with the N1MM Logger+ card too.
- **POTACAT**: Settings → Logging → **Send Data to Logbook**: choose **Ham Radio Deluxe**
  (ADIF over UDP to 127.0.0.1, port `2333`) and add the POTACAT card, or **DXKeeper** (TCP
  port `52001`) and add the Logger commands over TCP card. Avoid its WSJT-X option on 2237, which POTACAT
  itself listens on ([POTACAT documentation](https://docs.potacat.com), read 2026-11-07).
- **Wavelog** (through WaveLogGate): WaveLogGate's **UDP Emit** sends the ADIF of each QSO
  logged in your Wavelog to 127.0.0.1:2334; add the Wavelog (WaveLogGate) card, which uses port `2334`. WaveLogGate
  itself listens on 2333, so the two can't share that port. To send QSOs the other way, use
  Upload to Wavelog (Uploads & Confirmations).

### The radio

**New QSO follows the radio** (on the Applications page; on at first) has New QSO follow your radio: when
the radio's frequency or mode changes, New QSO's FREQ, BAND (and FREQ_RX when N1MM Logger+ or MacLoggerDX
reports a split), MODE and SUBMODE take the new ones. A value you type stays until the radio changes again. It
reads the radio and never sets anything on it. The radio is the first of these whose card is
on, and its **Radio** pill says **Used for the radio**:

- **Hamlib rigctld**: give its host and port (`127.0.0.1:4532` unless rigctld was started with
  `-t`). ADIF Lint asks it once a second for the frequency, mode and PTT, with rigctld's
  `\get_freq`, `\get_mode` and `\get_ptt` commands (Hamlib 4.7.2 rigctld man page,
  21 June 2026). Many programs run a rigctld you can share; POTACAT runs its own on 4532.
- **N1MM Logger+** or **MacLoggerDX**, with **New QSO follows its radio** ticked in its card:
  N1MM's RadioInfo (its frequency is in 10 Hz units) or MacLoggerDX's Radio Report, heard
  while Sync Activity runs.

A data mode the radio can't name (PKTUSB, DIGU) leaves MODE as it is. rigctld's card shows
the radio now, or why there is nothing. rigctld is asked whether or not Sync Activity is started, and Offline Mode
doesn't stop it, wherever rigctld runs.

**Accept from other computers** (on the Applications page) lets programs on other computers,
or in a Windows virtual machine, reach Sync Activity: it then listens on every network interface. Anyone on your
network could then add QSOs to the chosen log, so use it only on a network you trust.
macOS may ask whether Nextpad++ may accept incoming connections.

## Spots

**Spots & Hunting...** opens the Operating view in its Spots Focus layout, with the **Spots** panel beside the Map
(**Spots…** in the QSO panel opens the panel alone). The panel is where you hunt: every station on the air that your
hunt keeps, in one table. It is an operating panel: a window of its own, or a frame of the Operating view, and in the
Panels menu. Its spots come from:

- **POTA** (`api.pota.app`) and **WWFF** (`spots.wwff.co`), asked as it opens and every minute while it shows;
- the **spot sources** turned on in Settings → Spot Sources (Spothole, DX cluster nodes, PSKReporter, ClubsOTA, and
  what WSJT-X decodes while Sync Activity listens), their spots of the last 30 minutes, while the panel shows. Spothole
  brings GMA, WWBOTA, ZLOTA, IOTA and many more programs; SOTA's terms don't allow software like this to use its
  data without approval, so it is left out.

A station spotted on a band is one row, its newest spot (a program's spot before a plain one); a station is never
listed for your own signal or for what it heard.

**The hunt**, in the row at the top, is what you are looking for. Tick any number; a spot shows if it matches one:

- **DX**: the DX cluster's spots (and the other feeds' plain ones) of stations outside your DXCC entity (Settings →
  Your Station).
- **POTA** and **WWFF**: those programs' activators.
- **Grids**: stations in a grid square you haven't worked, where the spot gives the grid.
- **CQ zones** and **ITU zones**: stations in a zone you haven't worked, from the spot's grid (or the park's place),
  else from its DXCC entity. An entity that spans several zones (the USA, Canada, Russia...) counts only when the spot
  gives a grid.
- **Park-to-Park**: other parks' activators, the parks you haven't hunted first; there only while your activation
  runs (it is the Activation view's **Park-to-Park** button too).
- **Watch List**: the calls, references and DXCC entities on your [watch list](#the-watch-list).

With nothing ticked, every spot shows. Beside it, **All**, **Needed first** or **Needed only**: Needed first puts what
your log needs first (a new DXCC entity, zone, park or grid, then a new band, then a new mode); Needed only keeps only
those.
The hunt is one everywhere: the Map's **On the Air** shows the same spots, its sidebar's **Hunt** card ticked the same,
and it is kept for next time.

**The band strip** under it counts the hunt's spots on each band, in brackets ("20m (12)", "All (48)"): click a band to
show only it, **All** for every band. It is the Map's band filter too. The **mode** pop-up keeps one mode group (CW, Phone
or Data, a submode with its mode: USB is Phone, FT4 Data) or every mode; the Activation view's mode buttons set it as
well. **Submode** then keeps one of the group's modes (SSB, FT8, FT4...), each listed with how many spots it has now; it
is dimmed under All modes. The search field filters by call, park or country. In a panel too narrow
for every band on one line, the strip is a menu of the same bands.

**Filters**, beside the search field, hides the hunt's ticks, the mode and the band strip, and the search field stays;
while they are hidden the button counts those that are on ("Filters (2)"). The **ⓘ** beside it says what the colours
mean: hover over it, or click it to keep it open. How many spots there are, and when they came, is under the table in
the panel's own window, and in the status bar of ADIF Lint's window when the panel is in a view ("Spots: 536 of 1165 ·
02:13 UTC"; hover over it for the whole sentence and the sources).

![The Spots panel: the hunt's ticks, All, Needed first and Needed only, the band strip, and the table with each station's Needed mark](images/spots.png)

The table's columns: **Age** (minutes since the spot, or its UTC time when older than an hour), **Call**, **kHz**,
**Mode**, **What** (the park or reference and its name, else the station's DXCC entity), **Needed**, **Distance** and
**Bearing** from your grid (to the park, where pota.app or spots.wwff.co says where it is; ≈ when only the country is
known), **Source** and **Comments**. Click a heading to sort. Right-click the headings to choose the columns: besides
those, **Submode**, **Country**, **Grid**, **CQ Zone**, **ITU Zone** and **Spotter** (≈ before a zone taken from a
country that spans several). Drag a heading to move its column; **Reset Columns** puts back the first ones. Both the
headings' menu and the rows' menu have **Hide Filters** and **Hide Buttons** (or Show); with the buttons hidden, the
rows' menu still has **Use in New QSO** and **Refresh**.

- **Needed** says what the station brings your log: **NEW DXCC**, **NEW park** (**NEW reference** for WWFF and the other
  programs), **NEW grid**, **NEW CQ 5** and **NEW ITU 8** (while those ticks are on), **new band**, **new mode** (in
  green), **today** (blue: already worked today on that band), **confirmed** or **worked**. It reads the log in front
  (named by "Log:" above the table in the panel's own window) and, for parks and references, your logs folder too. References logged in SIG_INFO for any program, and in IOTA, count as worked.
- **Choose a row**: the Map chooses that station too and shows it (On the Air); choose a station on the Map and the
  panel chooses its row.
- **Double-click** a spot (or select it and press **Use in New QSO**) to fill CALL, FREQ, BAND, MODE and the reference:
  SIG (POTA or WWFF) and SIG_INFO, plus POTA_REF or WWFF_REF. A Spothole spot gives SIG the program (GMA, WWBOTA...)
  and SIG_INFO its references, IOTA for an IOTA spot, and GRIDSQUARE when the QSO panel shows it and Spothole knows
  where the reference is. SSB gets SUBMODE LSB below 10 MHz (except 60 m) and USB above; FT4 becomes MFSK with SUBMODE
  FT4; Spothole's DV becomes DIGITALVOICE, and its PHONE leaves MODE for you to choose. The status line says what was
  copied to New QSO, or which site didn't answer.
- If the QSO panel shows none of SIG_INFO, POTA_REF and WWFF_REF, SIG and SIG_INFO rows are added so the reference is
  logged.
- **Refresh** asks POTA and WWFF again now.

![QSO filled from a POTA spot: the call, frequency, band and mode, and the park in SIG and SIG_INFO](images/qso-from-spot.png)

## Log Table, Summary and Worked Before

**Log Table...** opens the **Logbook** view (⌘3), which shows every record in a table with a filter box, and
edits like a spreadsheet. How many records it shows ("Log: 1204 QSOs", "Log: 12 of 1204 shown" while filtered) is in
the status bar, or under the table in its own window. In the Logbook view and the table's own window it is the whole log at
a glance: "1204 QSOs · 12 shown · 1 chosen · 98 entities · 41 states · 22 zones · 7 modes · 12 bands · 2019–2026 · 640 KB"
(the states and zones worked, the years it spans, the file's size); the **ⓘ** beside the filter box says how to edit. It is an operating panel too: a frame of the Operating view, or a window of its own.
Dates and times read as 2026-10-06 and 22:30. The `.adi` file
stays the document: every change is written into it as one undo step (Command-Z in the
editor), each field with its length, and an uploaded QSO whose data changes becomes M (see
[Uploading and confirmations](#uploading-and-confirmations)).

![Log Table: the filter bar over QSOs with readable dates and times and editable cells, and the chosen QSO's fields in the Details panel beside them](images/log-table.png)

The filter bar, beside the filter box, narrows the rows further. Each filter keeps the QSOs it names, and they apply
together, with the filter box too:

- **Band** (the log's bands) and **Mode** (CW, Phone or Data, or one of the log's modes).
- **Date**: today, the last 7 days, this month, this year, or **Custom Range…** (from one day to another, UTC).
- **Confirmation**: confirmed (by LoTW, eQSL or card), confirmed by one of them, not confirmed, or not uploaded anywhere.
- **Program**: QSOs with a station in POTA, SOTA, WWFF or IOTA. **Country**: one of the log's DXCC entities.
- **Grid**: type a field or a square (EN, EN52). **Zone**: one of the log's CQ or ITU zones.
- **Distance**: under 500 km, 500 to 3,000 km, over 3,000 km (in miles: 300 and 1,900), not known, or **Custom Range…**, in
  km or miles as the Map's list shows them (the DISTANCE field, else from your grid to theirs).
- **Power** (TX_PWR): QRP (5 W or less), 100 W or less, over 100 W, or not recorded.
- **Problems**: the QSOs Check Log finds problems in, or the incomplete ones (no name, QTH or grid): the QSOs worth enriching.
  **Log Tools ▸ Find Incomplete QSOs** chooses the second.

**Clear** turns every filter off (the filter box stays). In a narrow window the filters from Program on move into **More
Filters…**. **Filters** hides the bar, and says how many filters are still on ("Filters (2)"). The filters last until Nextpad++
quits; whether the bar shows is remembered. With a filter on and no row chosen, Bulk Edit and Shift QSO Times act on the rows
shown (**Bulk Edit 12 Rows Shown…**).

At the table's right, in the Logbook view and the Log Table's own window, are the Logbook's panels: **Details**, and one of
**Map**, **Summary** and **Awards** above it (the Map as it comes). Choose which one with the tabs over it, or the toolbar's
buttons, which also hide it, or Details (in the toolbar's **Panels** menu when the window is narrow). The arrows button beside the
tabs puts it under the Details, or above again; drag the line between the two to share the height, and the column's left edge to
make it wider or narrower. Each part scrolls on its own. They follow the rows the filters and the filter box show, and the rows
you choose:

- **Details**: the first row chosen, as QSO Details shows it (who it was, why it was worth having, your QSOs with the call),
  then **All Fields**: every field of the record, each to type in. Return, or leaving the field, writes it, one undo step each;
  emptying a field removes it. **Add Field…** adds one the record hasn't, with its value.
- **Map**: the QSOs chosen, else every QSO shown, where they were: confirmed ones solid, the rest hollow. It fits round them,
  the whole world when they spread wide.
- **Summary**: blocks that count the QSOs shown. It starts with **At a glance** (QSOs, calls, entities and how many are
  confirmed), **Confirmed by** (LoTW, eQSL, card and QRZ.com), **QSOs over time** (click **All Years** for one year, month by
  month), **Bands** and **Entities**. Point at a bar for its numbers; click it to filter the table to it, and again to undo.
  The block you clicked keeps its other bars, so you can go from one band to the next. Right-click a block for its menu:
  - **Add** puts another block under it: Modes, Continents, US States, CQ and ITU Zones, Grid Squares, Years, Hours of the Day
    (UTC, by weekday), New Ones (entities, states and squares first worked each year), Distance, Activations (your parks),
    Contests, Satellites, Stations Worked Most.
  - **Show as** Bars, Numbers or Table, and **Sort** by most first or in order.
  - **Move Up**, **Move Down**, **Remove**, **Copy as Picture**, **Copy as Text**.
  - **Standard Summary** puts back the five it starts with. The arrangement is the same for every log.

  QRZ.com's count is of QSOs its Logbook marks confirmed (in a log imported from it); **confirmed** in At a glance counts LoTW,
  eQSL and cards.
- **Awards**: progress toward awards, a section for each source.
  - **From this log** counts the QSOs shown: DXCC (the first award's 100), WAS (of 50; DC counts for Maryland), WAZ (of 40), VUCC
    by band (50 MHz and up, and satellites; each band what ARRL asks of it) and the POTA parks hunted. A bar's strong part is
    confirmed, its faint part worked. Each counts only the confirmations its sponsor accepts: DXCC, WAS and VUCC take LoTW and QSL
    cards, not eQSL; WAZ also takes eQSL's Authenticity Guaranteed QSLs (EQSL_AG). POTA's hunter credit comes from the activators'
    logs, so the parks have nothing to confirm. Click an award to filter the table to its QSOs, again to undo; click **Missing**
    for the states or zones not worked yet. These are the log's counts, not an award application.
  - The other sources are the sites the [Awards](#awards) window asks: **ARRL (LoTW credits)**, **Parks on the Air**, **QRZ.com
    (estimated)** (from the whole open log), **ClubsOTA** and **eQSL.info**. Those whose account is set up show from the start
    (Parks on the Air once your callsign is set). One sponsor's count is never mixed with another's.
  - A site is asked when Awards shows and its last answer is over a day old, and when you click its **↻**; never in Offline Mode.
    Its last answer is kept on this Mac, with the time it came.
  - Right-click for **Add Source**, **Awards Shown**, **Each Band** (DXCC and WAS by band), **Show What Is Missing**, **Show
    These QSOs**, **Move Up** and **Move Down**, **Remove**, **Refresh**, **Open Awards Page** and **Open Awards Window…**.

In a frame of Operating or Activation the column hides: those views have QSO Details and the Static Map as panels of their own.

- Click a heading to sort; the sort is remembered. Bands sort by frequency (160m before
  20m), dates and times in time order, numbers by value, and empty cells last.
- Choosing a row shows its QSO in QSO Details and the Static Map (see [QSO Details](#qso-details)), and its record in the
  editor. Double-click the **#** to edit the QSO in the QSO panel (see [Editing a logged QSO](#editing-a-logged-qso)).
- Right-click the headings to choose the columns shown; drag a heading to move a column. The headings' and rows'
  menus, and a frame's ⋯ menu, have **Hide Buttons** (or Show), for more rows.
  With the LoTW users list downloaded, **LoTW (last upload)** adds a read-only column with
  the date each station last uploaded to LoTW (empty when not on ARRL's list).

Editing:

- **Click a cell** to make it the active cell (highlighted); Left and Right, Tab and Shift-Tab move it along
  the row. **Type** to replace its value, or press **Return** (or double-click) to edit
  it. While editing, **Tab** and **Shift-Tab** save and move to the next or previous
  cell, **Return** saves and moves down, and **Esc** cancels.
- An empty value removes the field from the record. Dates and times may be typed as shown
  (2026-10-06, 22:30) or as ADIF writes them (20261006, 2230).
- **Delete** removes the active column's field from the selected rows (with no active cell, it
  clears nothing); **Command-Delete** deletes the selected rows at once (one undo step brings them back).
- **Command-D** (Fill Down) copies the first selected row's value in the active column to
  the other selected rows.
- **Command-C** copies the selected rows as tab-separated text, with a heading row of field
  names, ready for Numbers or Excel. **Command-V** pastes: text with a heading row of field
  names puts each column into its field; other text fills cells from the active cell
  rightwards, starting at the first selected row. Rows pasted past the end of the log (or
  with no row selected) become new QSOs.
- **Add Row** appends a QSO with today's UTC date and time and the station fields the QSO panel
  would carry over from the last record, and starts editing its CALL.
- Right-click the headings and choose **Add Field…** to add a column for any ADIF field (type or
  choose it in the **Add field** row, then **Add Column**; one no record has yet starts empty, ready to
  fill in or paste into), or **Remove
  *FIELD* from Every Record** to delete the field under the pointer from the whole log.
- Click a row to choose its QSO, and click it again to choose none. Double-click a cell to edit it (or press Return, or type).
- Right-click a row to manage its QSO, or the QSOs chosen:
  - **Edit in QSO Panel**, **Show on World Map** (the World Map view, the Map showing your log, the QSO chosen on it) and
    **Look Up (QRZ.com)** (the call's page, in your browser), for one row; **Show in Details** turns the Details panel on
    (in a frame of Operating or Activation, it shows QSO Details).
  - **Enrich ▸ QRZ.com…**, **HamQTH…** or **Country Data (offline)…** opens Enrich Log for the rows chosen only ("Log:
    field-day.adi, the 3 QSOs from the Logbook"): **Find Data** looks up only theirs, and nothing is written until you review
    the changes and press Apply (one undo step).
  - **Send Through Pipeline ▸** lists your pipelines from Settings → Sync (one switched off, or without a log, is shown off,
    its tooltip saying why) and **Sync Settings…**. Choose one and a question says how many QSOs go where: the pipeline's
    steps first, then its log, its local logbooks and its online logbooks with their timing. Nothing is sent until you press
    **Send**. The QSOs go into the pipeline's log (one it has already is left out; if it is this log, they stay as they are),
    its logbooks, and each online logbook's queue, sent as its timing says and only if not yet sent there. Pipelines have no
    callbook step, and the park and program steps fill in from spots heard now, so an older QSO usually gets nothing from
    them.
  - **QSL ▸ Sent** sets QSL_SENT to Y and QSLSDATE to today; **Received** sets QSL_RCVD to Y and QSLRDATE to today;
    **Requested** sets QSL_RCVD to R (you asked for their card), with no date, as ADIF has it. QSOs already so are left as
    they are, and the status line says how many. One undo step for them all.
  - **Upload ▸ LoTW…**, **Club Log…**, **QRZ.com Logbook…** or **eQSL…** opens that upload window listing the rows chosen
    only (those already sent with **Also list QSOs already sent**); nothing is sent until you press Upload. Opened from the
    menu bar, the window lists the whole log again.
  - **Copy as ADIF** (the records, ready to paste into a log) and **Copy as CSV** (the columns shown, with a heading row).
  - **Duplicate 1 QSO** adds a copy at the end of the log, without its upload and QSL statuses, and chooses it.
  - **Delete 1 QSO…** asks first (the number follows the rows chosen); one undo step brings them back.
  - **Log Summary** and **Awards** turn their panels on (in a frame of Operating or Activation, they open their windows).
  - **World Map of These QSOs** opens the World Map view with only the rows chosen when you chose several, else only the rows
    the table shows, as its filters leave them. The Map's own filters still apply, and a tag in its filter bar ("These 12 QSOs
    ✕") or **Clear** shows every QSO again.
  - **Go to Record in the Editor**, for one row.
  - Then the spreadsheet's commands: **Copy**, **Paste**, **Fill Down**, **Clear Cells**, **Add Row**, **Add Field…** and
    **Remove *FIELD* from Every Record** (the field of the column under the pointer).

  A right-click on a row outside the selection chooses that row, and the column clicked becomes the active one, so the
  commands act on what you right-clicked. The same items are in the menu bar, under **ADIF Lint ▸ Chosen QSOs**, for the rows
  chosen in the table (each off while the table doesn't show the active log).
- Editing needs the log the table shows to be the active document, writable, and free of
  structural errors (run Fix Field Lengths first if needed); otherwise the table says why and
  changes nothing. If the log changes while you choose rows or type, nothing is written and
  the status line says so ("Not written: …").

The toolbar, in the Logbook view and in the table's own window, names each item under its symbol; right-click it for
**Customize Toolbar…**, to arrange it or show the symbols only. In a frame of the Operating or Activation view, the frame's ⋯
menu has the same menus.

- **Log**, at its left, names the log the table shows. Its menu lists the logs open in Nextpad++ (choose one to bring it to
  the front), **Recent Logs** (those the table showed that aren't open now; **Clear Menu** empties it), and your **Local
  Logbooks** (Settings → Database): choosing one opens a copy of it, read-only, named "Local: Field Day". Its QSOs stay in the
  database; close the copy and choose the logbook again to see what was added since. **New Log…** creates a new, empty log (a
  header only) where you choose (the panel slides down from the window) and opens it; **Open Log…** opens a log you have. The
  table then shows that log.
- **Import** has **ADIF or ADX File…** and **Cabrillo File…**: choose a log, and Compare and Merge Logs opens with it,
  listing its QSOs new to this log (and what the QSOs both have and this log lacks) before Apply adds them, so nothing is added
  twice. A Cabrillo log's QSO lines come in with their band or frequency, mode, your call, the contest and both exchanges; a DG
  line has no MODE, since Cabrillo doesn't say which digital mode, and pairs with the QSO here like it in every other way; X-QSO
  lines are left out, as the log asks. Then the imports: from LoTW, QRZ.com Logbook, eQSL, eQSL.info or DxQSO, a CSV file, or
  WSJT-X's log.
- **Export** saves the rows shown as **QSOs Shown as CSV…** (in the columns shown), **QSOs Shown as ADIF…** or **QSOs Shown
  as ADX…** (every field; the log's own USERDEF and APP_ fields declared, and in ADX any other field left out and named), or
  **QSOs Shown as KML…** for Google Earth (each QSO with a place, at its grid square, park or country; confirmed ones green,
  the others orange, with the date for Google Earth's time slider). Then the exports: activation logs, CSV, Cabrillo or QSL
  labels.
- **Enrich** fills in names, QTHs, grids, zones and the like for the rows chosen, else the rows shown, else the whole log, as
  its first line says ("Enrich 3 chosen rows from"): choose **QRZ.com…**, **HamQTH…** or **Country Data (offline)…** and
  Enrich Log opens for them, with the changes to review before Apply writes them as one undo step. **Enrich Whole Log…** opens
  it for the whole log, as the menu bar's Enrich Log... does.
- **Send** sends the rows chosen, else the rows shown, else the whole log, through one of your pipelines (Settings → Sync), as
  the rows' **Send Through Pipeline ▸** does: asked first, nothing sent until you press Send. **Sync Settings…** opens the
  pipelines.
- **Log Tools** has **Check Log…**, **Find Incomplete QSOs** (the filter bar's Problems), **Renumber Serials…** (for a
  contest log: STX, the serial number sent, counting from 1 in time order, each contest's QSOs apart by CONTEST_ID; on the rows
  chosen, else the rows shown; it asks first, and one undo step brings the old numbers back), **Bulk Edit…** (named for the rows
  chosen: **Bulk Edit 3 Rows…** edits only those; with none chosen, the rows shown), **Shift QSO Times…** (the same rows),
  **Remove Duplicates…**, **Sort & Organize…** (with the table's sort and its
  columns as shown, so the file can take the order you see), **Compare and Merge Logs…**, **Uploads & Confirmations…** and
  **Fix Field Lengths**. The table follows your edits, in the table or in the editor.

**Add Row** stays under the table.

**Log Summary...** reports records, calls, date range, QSOs per band, mode and UTC day,
DXCC entities, states, grids, parks activated and parks worked (a hunter's tally), and how
many QSOs are confirmed and uploaded to each service. **Copy** puts it on the clipboard.

**Charts** (beside **Text**, remembered) draws the log: QSOs by band (low bands first), by
mode (the eight most, then the rest) and by continent; QSOs per day (per week over four
months, per 30 days over three years) with the busiest marked; when you were on the air,
by UTC hour and weekday (darker is more; brighter in dark mode); and the DXCC entities, US
states (STATE, for the US, Alaska and Hawaii) and grid squares you reached, over time, each
on its own scale. Point at a bar, cell or point for its number. **Copy** puts the charts on
the clipboard as a picture, and **Export PNG…** saves them. Each chart is one series in one
blue, with no legend: its title says what it shows, and **Text** has the same numbers.

![Log Summary's charts of a sample log: QSOs by band, mode and continent, per week, by hour and weekday, and DXCC entities, states and grid squares reached](images/summary-charts.png)

**Worked Before...** searches every `.adi` and `.adif` file in a folder you choose (and its
subfolders) for a call, matching portable forms (`VE3/K1ABC/P` finds K1ABC). The folder is
your logs folder, also set in Settings → Station & Profiles: **Choose…** picks another. It
is read in the background; files that changed are read again when you use it after a
couple of minutes, and **Rescan** reads it again now.

## Interactive Map

The Interactive Map is called "the Map" in this guide.

![The Interactive Map as a globe centred on your station: a pin at each contact, with a line to it, coloured by band](images/map-globe.png)

**Map & Explorer...** opens the **World Map** view (⌘1), which draws the open log on a world map, offline, over
[Natural Earth](https://www.naturalearthdata.com)'s maps (public domain; 1:110m for the whole
world, 1:50m zoomed in, and 1:10m from 12× down to city level): land, lakes, rivers (the
largest at first, smaller ones as you zoom in), country borders, state and province lines
from 2.5×, and towns' built-up areas at 1:10m. Every choice is remembered.

![The Interactive Map in Log History: the sidebar with Quick Views and layers on the left, US states worked on the map, the list under it, the selected panel on the right](images/map-history.png)

The Map has two ways of working, chosen at the left of its toolbar:

- **Log History** reads the log: what you worked on each layer (grid squares, countries, US
  states and counties, zones, POTA parks, IOTA groups), confirmed or not, for looking back
  and planning.
- **On the Air** shows the stations spotted now, and which of them your log needs: a new DXCC,
  a new band or mode for an entity, a new park. The **hunt** chooses which spots show: the same
  ticks and **Needed** as the [Spots](#spots) panel, one hunt everywhere, in the sidebar's **Hunt** card.

Each keeps its own layers, colours, list and Quick View: switch and come back,
and each is as you left it. The first time, On the Air shows the spots and their list, with the
countries and parks you worked shaded and the grey line on.

(An earlier version had **DX Chase** and **POTA** workflows too. Each is now On the Air with the
hunt it showed: what you had set up in either is kept as a Quick View of your own, named “DX Chase”
or “POTA”, under On the Air's Hunt card.)

**Two set-ups.** The Map keeps one set-up in the **World Map** view, for exploring, and another
in the **Operating** view, for operating. Each has its own workflow, Quick
View, layers and colours: changing one leaves the other alone. The Map in its own window (its
frame's **Open in New Window**) keeps the set-up of the view it came from. The Logbook and
Activation views don't hold the Map.

### Opportunities

Every spot that brings your log something is an opportunity, weighed by what it brings: a new DXCC entity (100), on
your watch list (60), a new band for the entity (40), an IOTA group you haven't worked (30), a new mode on the band
(25), a POTA park you haven't hunted (20), and an entity worked on the band but not confirmed there when the station
uploads to LoTW (10). A spot's score is the sum; equal scores go to the newest spot. A station you worked today on that
band and mode (a duplicate), and your own signal, are never opportunities. The spots list's **Why it matters** sorts in
this order, and Situation's **Wanted now** lists the best. **Next Opportunity** in the selected panel (**⌥⌘G** in the
Map; **⌥⇧⌘G** the one before) chooses the next one on the map, and logging a spotted station moves on to the next by
itself.

(Earlier versions had four operating styles, Social, Chasing, Contest and Portable, which set the Map up. They are
gone: the Map is as you set it, “Elmer” Operating Aids follow [what you are doing](#what-you-are-doing), and Portable's
lighter network is Offline Mode, or Slow Network Connection in Settings → General. What a style had set stays as it
was (Chasing becomes the [hunt](#spots)'s DX tick with Needed first), and a layout kept with a style's Save is one of
your own layouts, named after it: “Social (yours)”.)

The World Map view, from the top (the Map in a window of its own, by **Open in New Window** in its **More** menu, has the same):

- **The toolbar**, in the window's title bar, after the view switcher (in its own window, after the title, **Interactive
  Map**, with the log under it), in the order Apple's guidelines give: at the left the **sidebar** button (beside the sidebar it shows or hides),
  **Log History** or **On the Air**, and **Mode** (below); at the right **Space weather** (see
  [Space weather and propagation](#space-weather-and-propagation)), the **bell** (see
  [The watch list](#the-watch-list)), **Find** (a call, a grid square, a DXCC entity, a POTA park or a satellite: Return
  chooses it on the map, or offers a menu when several match; a call chooses your QSOs with it, and On the Air
  goes to the station's place (from the callbook, else from what is known); **⌥⌘F**, or **⌘F** in the Map; when the field
  is out of sight, it opens in a popover), **Offline** and **Night** (below),
  the **list** and **selected panel** buttons, and **More** (**⋯**): **Save View…** (as under the Quick
  Views), **Copy Map** (the map as Export PNG would save it, on the clipboard, to paste into a message or
  document), **Export PNG…**, **Focus Map** (the map alone: the sidebar, the list and the selected panel hidden;
  again, the ones it hid come back), **Map Display…** (Settings at its Map Display page), **Panels** (**Show** or
  **Hide** each of QSO, Log Table, Spots, Static Map, QSO Details, “Elmer” Operating Aids and
  Clocks; the Operating view's toolbar has their buttons) and **Interactive Map Help** (this guide, in your
  browser). In a narrow window space weather and the bell go into the toolbar's **»** menu last.
  - **Mode**: **CW**, **Phone** (SSB, FM, AM and digital voice), **Data** (FT8, FT4, RTTY and the other data modes) or
    **All** keeps the QSOs and spots in that group; the filter bar's **Mode** then offers the exact modes in it, to narrow
    further. On the Air it is the hunt's mode: the same switch as the Spots panel's mode and the **Mode** of the Operating
    and Activation views' toolbars, so choosing it in one lights it in the others (and puts that mode in the QSO panel, as
    theirs does). In Log History it is the Map's own, kept apart. **Clear** counts it and sets it back to **All**, and
    **Save View…** keeps it.
  - **Offline** and **Night**: the same switches as Settings → General, the ADIF Lint menu and the other views' toolbars,
    each lit while on. On the Air needs the network, so turning **Offline Mode** on while the Map is On the Air takes it to
    Log History, and the line under the map says “Offline: Log History until you're back on line”; turning it off brings On
    the Air back, unless you chose a workflow yourself meanwhile. The Map in the Operating view does the same.
  - **Arrange it as you like**: right-click (or Control-click) the toolbar and choose **Customize Toolbar…**
    (in the ADIF Lint menu's **Interactive Map** too), then drag items in, out or along, or drag the default set
    back. Besides the default items it offers **Projection**, **Labels**, **Layers** and **Region** (each a menu, as in the map's
    right-click), **Legend** and **Heat Map** (each lit while it shows; a click turns it off or on) and **Filter Bar** (as an
    Operating frame's **Filters**); none of them is there at first. It is kept, one arrangement for the World Map view, the Map's own window and its frame in the Operating view;
    **Reset to Defaults** in Map Display puts it back as it came. Mode, Offline and Night are added once to an arrangement
    you kept before they came; take one out and it stays out. In the Map's own window **Hide Toolbar** (⌥⌘T), in
    the ADIF Lint menu's **Interactive Map**, hides it, and everything it does is still in that menu.
  - **The sidebar, the list and the selected panel** slide as they are hidden and shown (at once when **Reduce
    motion** is on in System Settings, Accessibility), and the map then reaches the window's edges. Drag the line
    between two to size them: the map keeps a least width, and past it the sidebar narrows to make room. The
    window can be made as small as what it shows needs.
  - **In the Operating view**, the Map's frame has one row at its top in place of the toolbar: the same
    controls in the toolbar's order, as you arranged it (but not Mode, Offline and Night: the Operating view's own toolbar
    has them), with **Filters** after **Log History** or **On the Air**, and its own
    **More** (a chevron in a circle, beside the frame's own **⋯**), which also lists what the frame is too narrow to show. The
    filter bar is under the row, as under the World Map view's toolbar. **Filters**, lit while the bar shows, hides or shows it;
    hidden while filters are on, it says how many (**Filters (2)**) and its tooltip which.
- **The map's right-click** (or Control-click) away from a marker: **Map Views** ▸, ready-made sets of layers (**DX**, **POTA**,
  **Satellites**, **Grid Squares**, **CQ Zones**, **IOTA**, **Propagation**, **My Contacts**, then your own Quick Views): choose one and
  the layers change to it, the others off. On the Air, those with spots also set the hunt's ticks, which the Spots panel shares, so
  that DX shows DX spots and POTA shows POTA's. Your filters, cities and projection stay. Then the **layers**, each ticked as the sidebar's **Layers**
  card ticks it (choose one to turn it on or off); **Labels** ▸, the same for their names; **Sun and Propagation** ▸ (Day and
  Night, Grey Line, Aurora, NCDXF Beacons); **Projection** ▸; **Region** ▸ (the whole world or a continent); **Show Filter Bar**
  or **Hide Filter Bar**; and **Map Display…**. The ADIF Lint menu's **Interactive Map** has each of them too.
- **Under the toolbar**, the
  filters (band and mode, which say **Band:** and **Mode:** while they filter; in Log History the
  dates and confirmation; On the Air how new the spots are and from which source, as in
  Sources and Filters; and the continent; the band is the Spots panel's band strip too),
  **More Filters…**, and **Clear**, which says how many filters are on and lists them in its
  tooltip. **Hide Filter Bar** (in the Interactive Map menu, the map's right-click and an Operating frame's ⋯ menu) hides
  it wherever the Map is, and **Show Filter Bar** brings it back; its filters stay as they are. A filter the
  filter bar can't show (a line of More Filters in use, such as its places, the distance or
  the records, but not the continents; On the Air, the dates and confirmation, which spots don't
  follow) is a tag beside it: click the tag to remove that filter. **Clear** leaves the hunt as it is
  ticked. What a spot means (a new DXCC entity, a new band or mode for one, a park you haven't hunted) is always your
  whole log's: the filters choose only what shows, so with 40m alone a spot of an entity you worked on 20m is a new band,
  not a new DXCC entity.
- **The sidebar**, on the left, in cards. Click a card's heading (or press Space on it) to
  close or open it; its chevron points right when it is closed and down when it is open.
  Closing a card or a group hides only its controls: what is ticked or chosen in it stays
  as it is.
  - **Quick Views**: in Log History, the whole log and each layer, with how many you worked
    (the tooltip adds how many are confirmed). Choosing one shows that layer's worked areas
    among all of it; **All QSOs** goes back to squares, countries and parks. **Needs
    confirmation** keeps the QSOs not yet confirmed by card, LoTW or eQSL (it sets the
    toolbar's confirmation menu to **Not confirmed**, and another Quick View sets it back).
    On the Air the card is the **Hunt**: the Spots panel's ticks (**DX**, **POTA**, **WWFF**,
    **Grids**, **Park-to-Park** while your activation runs, **Watch List**) and **All**, **Needed
    first** or **Needed only**, the same everywhere: tick one here and the Spots panel ticks it too.
    Nothing ticked shows every spot. **Save View…** under them keeps the layers, colours and filters
    as they are (and On the Air the hunt) as a Quick View of your own in that workflow, after the
    others; right-click one of yours to remove it.
  - **Spots** (On the Air): **Heat map** (see [Space weather and
    propagation](#space-weather-and-propagation)), **Lines from the spotters** (see
    [Spots on the map](#spots-on-the-map)), **Sources and Filters…**, refresh, and
    **Watch List…** (see
    [The watch list](#the-watch-list)). The layer's own boxes are the **Spots** row of
    **Layers**, as every layer's are.
  - **Layers**: a row for each layer, the **Spots** layer's too (see
    [Layers](#layers-worked-all-and-labels)), then
    **Contacts** (QSO markers, contact paths, your home station), **Sun and propagation**
    (the grey line, day and night, the aurora and the NCDXF beacons) and **Base map**
    (**Terrain**, subtle or strong; see [Map Display and export](#map-display-and-export)).
    Each group (**Worked areas**, **Programs**, **Places**, **Contacts**, **Sun and
    propagation**, **Base map**) is a card of its own inside the card, closing on its own
    with its heading.
  - **Map**: **Map Presets** quickly switches to the world, your Home View, a globe from Home,
    or a continent in Equal Earth. **Region** zooms to a continent without changing the current
    projection. The five larger palette swatches are one-click choices; hover for their
    descriptions. **Colour by** and the projection pop-up also explain their choices on hover.
- **The map**, with the zoom buttons at its top left: **+**, the zoom, **−**, then
  **Home**, **Fit Log** and **World** (see [Moving around](#moving-around)). The legend is
  at its top right (drag it to another corner; Map Display can choose the corner or turn it
  off), a distance scale at its bottom left; a map lower than its room sits at the top.
- **Under the map**, [the list](#the-list-the-qsos-chosen-and-whats-in-view), its tabs
  saying how many each has.
- **On the right**, the selected panel, in cards as the sidebar is: **Selected** and
  **Situation** (see [the selected panel and the situation](#the-selected-panel-and-the-situation)),
  **Awards** (in Log History; see the same section). The Map's display settings are in the Settings
  window, on its Map Display page (see [Map Display and export](#map-display-and-export) and
  [Settings](#settings)).
- **The status bar**, under the map: what the map shows, then what is under the pointer (or a
  hint for the workflow you're in). In Log History, the QSOs and the dates they span; On the Air, the
  stations spotted and when a feed last brought spots. While the filters keep fewer, it says
  how many of how many, such as "40 of 257 QSOs on the map". On the Air a symbol before it says how
  fresh the spots are: a green tick when the newest is less than 15 minutes old and every source
  you turned on is answering; an orange triangle when the spots are older or a source's last
  request failed (then named, such as "DX cluster not answering", or "Offline Mode: nothing is
  fetched"); a grey minus with spots off.
  Point at it for what each feed did and when; click it for Sources and Filters. The time is
  when a spot source last brought spots. At its right, your callsign, the log and its QSOs, and **QSL synced**:
  when your log's confirmations were last downloaded (the latest of LoTW, QRZ.com and eQSL; a click opens
  Uploads & Confirmations).

Drag the dividers to give the sidebar, the list or the selected panel more room. Every
choice, the cards and groups open or closed and where the dividers were left are remembered.

**Moving the cards.** The cards of each column can be put in the order you work in: the Map
card above Layers, Awards above Selected. Drag a card by its heading (a grip appears there
when you point at it; a line shows where the card will land, and the column scrolls when you
hold the card near its top or bottom). Or, without dragging, right-click (or Control-click)
the heading for **Move Up**, **Move Down**, **Move to Top** and **Move to Bottom**, or press
**⌥↑** or **⌥↓** with the heading focused (Tab reaches it with macOS's keyboard navigation
on); VoiceOver offers the same moves as actions on the heading and says the card's new place.
**Reset Card Order**, in the same menu, puts the column back as it was. Each column's order
is remembered. A card that isn't showing (Spots outside On the Air, Awards outside Log History) goes
with the card above it, and is where it was when it shows again.

### Layers: Worked, All and Labels

Each layer in the sidebar's **Layers** card has up to three boxes, in four groups
(**Worked areas**, **Programs**, **Places**, **Satellites**, each a card of its own, closed with its heading);
the Spots layer's boxes are in **Places**, with Cities (see [Spots on the map](#spots-on-the-map)), and so
is **New QSO**, the contact you are logging, with one box, All (see [The contact you are
logging](#the-contact-you-are-logging)). **Satellites** has All and Labels, with Tracks and Coverage areas under them (see
[Satellites](#satellites)). **Legend**, at the top of the card and in the map's right-click, shows or hides the legend:

- **Worked** marks what you worked on that layer: the worked grid squares, countries, states,
  counties and zones shaded in the map's colours, the POTA parks you worked badged, the IOTA
  groups you worked filled in. Ticking Worked ticks the layer's All and Labels too, so the
  worked areas show among the rest; untick All to see only the worked ones, each with its
  own outline.
- **All** draws the whole layer (its overlay): every square, country, state, county, zone,
  park or group (see [Overlays](#overlays)).
- **Labels** names them: square and zone numbers, country names, state codes, county and
  city names, park references, IOTA references. Labels work while the layer shows: with
  Worked and All both unticked, the Labels box is faded.

**Others**, the last row of Programs (**Other programs**, its tooltip says), has a box of its own for
every other program's references at once (see [Contacts](#contacts)); its name is the menu of which.

Right-click a layer's name for its menu: its boxes, **Only This Layer** (it alone, with its
labels), and **Worked Areas' Shading**, how strongly worked areas are shaded.

Point at a shaded area for its QSOs, and click it to list them. The selected panel says where
each QSO's area came from, for example "WI: 12 QSOs (…); 10 by STATE, 2 by where the QSO
was".

### Worked areas

Where a QSO counts on each layer:

- **Grid squares**, from GRIDSQUARE and VUCC_GRIDS. QSOs without GRIDSQUARE count for
  DXCC but not for squares.
- **Countries (DXCC)**: each entity worked, from the call's prefix in the country data, its
  own land shaded: Alaska and Hawaii apart from the United States, Sardinia apart from
  Italy, the Canaries apart from Spain, England, Scotland, Wales and Northern Ireland each
  their own, and European Russia apart from Asiatic Russia. Which land is whose is worked
  out from the country file's name and place for each entity, over Natural Earth's map
  subunits. An entity with no land at this scale, or too small on screen to see (Jamaica on
  the whole world, the Vatican), is a dot, bigger with more QSOs.
- **US states** (for the United States, Alaska and Hawaii): the QSO's STATE, else where the
  QSO was (its LAT and LON or a 6-character grid inside a state's outline, or a 4-character
  square wholly inside one state).
- **US counties**: the QSO's CNTY ("WI,Dane"; "St." and "Saint", accents, and a trailing
  "County", "Parish", "Borough" or "Census Area" are matched either way), else where the QSO was, within its state.
- **CQ zones** and **ITU zones**: the QSO's CQZ or ITUZ, else where the QSO was, else the
  zone the country data gives its call.

**Map Display → Other areas** sets how strongly they are shaded.

### Contacts

The **Contacts** group, under the layers:

- **QSO markers**: a marker at each contact's own place (see
  [contacts and their places](#contacts-and-their-places)).
- **Contact paths**: a great-circle line from your station to each contact, in the
  colour of the contact's marker (see [Map Display](#map-display-and-export)).
- **Home station**: a star at each MY_GRIDSQUARE.

**Other programs** (**Others**, in the Programs group of the layers): its name is a list with a colour and
a count for each: WWFF parks, SOTA summits, IOTA islands, GMA, WWBOTA bunkers, HEMA, SiOTA
silos, WCA castles, ILLW and ARLHS lighthouses, MOTA mills, ZLOTA, WOTA, and any other SIG
in the log, each a diamond at the QSO's GRIDSQUARE. Tick the ones to show (**Show All**,
**Hide All**). Its box hides them all, and ticked again brings back the ones you had shown.
IOTA starts hidden: a callbook such as QRZ.com fills it in for every island station.

How they are coloured is **Colour by**, in the sidebar's Map card (see [Colours](#colours)).

POTA parks you hunted are triangles at the QSO's GRIDSQUARE while POTA's **Worked** box is ticked;
with POTA's park list downloaded, they get a badge at the parks themselves instead (see
[Overlays](#overlays)).

### Filters

The toolbar's filters keep only some QSOs: a band, a mode, a time (the last 30 days, the
last 12 months, this year, a year in the log, or **Custom Range…**: from one day to another,
both included, as QSO_DATE has them in UTC; the menu then shows the range), and all,
confirmed or not confirmed QSOs (confirmed: QSL_RCVD, LOTW_QSL_RCVD or EQSL_QSL_RCVD Y or V).
The confirmation menu also has **Confirmed on LoTW**, **Confirmed by eQSL**, **Confirmed by
card** and **Not confirmed on LoTW**, each by its own field.

**More Filters…** keeps the QSOs in some places, near you, and of some kinds, in groups
(**Where**, **How far**, **Programs**, **Spots** (see [Spots on the map](#spots-on-the-map)), **Which records**; band, mode, dates and confirmation
are in the toolbar). Within a line any of its values counts, and every line that has values
must match; **Clear These Filters** clears them all:

- **Continents** (the QSO's CONT, else the country data's).
- **DXCC**: countries by name, completed as you type.
- **CQ zones** and **ITU zones**: numbers, such as `3, 4, 5`.
- **US states** (`WI, IL`) and **US counties** (`WI,Dane; WI,Milwaukee`), by the QSO's
  state and county as [above](#worked-areas).
- **US regions**: the call areas (W1 to W0, KL7, KH6), the Census regions and divisions,
  and the ARRL divisions. California, New York and New Jersey are split between ARRL
  divisions, so for those a QSO counts by its ARRL_SECT.
- **POTA locations** (`US-WI, CA-ON`): the QSO's park's location.
- **Within** so many km (or mi, as the list measures) **of your station**: where the QSO
  was, else its grid square's centre, else its country's (the country data), measured from
  your station's grid (Settings, else the log's most used MY_GRIDSQUARE). The spots follow it
  too, and with the box below the POTA parks you haven't worked.
- **Records**: **Without a grid square** (to look up), **Possible duplicates** (the same
  call, band and mode within two minutes, as [Remove Duplicates](#editing-the-whole-log) finds them), or
  **With problems (Check Log)** (an error or warning from Check Log).
- **Also limit the POTA parks you haven't worked**: the POTA overlay shows only the parks
  in these places.

The toolbar's **continent** menu chooses one continent (More Filters can choose several).
The button shows how many of its lines are in use ("More Filters (2)…"), and each line in use
(other than the continents) is a tag under the toolbar that removes it when clicked; **Clear**
shows every QSO again.

**POTA parks in**, under Programs in More Filters, is the parks' own filter (see
[POTA parks in](#pota-parks-in-fewer-parks)).

### Spots on the map

The **Spots** layer marks the stations spotted now, live, beside your log:

![On the Air: DL1ABC chosen, its line from your station, K9ABC calling from a POTA park, the legend with each kind of spot, and the selected panel with the spot's facts](images/map-spots.png)

- **All** fetches the spots and marks each station: a dot in a ring in its colour (see
  [Colours](#colours): by confirmation, what the spot means for your log), solid for 10
  minutes and fainter as it ages. The ring's shape says it too, without colour: two rings for
  a new DXCC, a dashed ring for a new band or mode. A POTA activator (a spot of the POTA program) is POTA's
  badge instead, the tree in the spot's colour with the ring round it, so the stations
  calling from a park stand out from the rest. A station spotted on several bands has a
  marker for each band, from its newest spot. The stations that heard it, its spotters (up
  to 12, the newest first), are faint triangles: a cluster's spotters, RBN skimmers and
  PSKReporter's receivers. With PSKReporter, your own signal is a spot at your grid and
  the stations that heard it (up to 100) are its triangles; a triangle at your grid means
  your own station reported hearing someone.
- **Lines from the spotters**, in the sidebar's Spots card, draws a line from each spotter to
  the station it heard, while All is ticked.
  Without it, pointing at a spot (or clicking it) still draws its spotters' lines, and
  pointing at a spotter draws the lines to the stations it heard.
- **Labels** writes each station's call beside it in a tag edged in its colour, where there's
  room, with its mode, how long ago it was spotted and its signal report under it (Map
  Display chooses which, and can add its frequency and the time it was last heard). The spot
  you choose always has its tag, edged in your Mac's accent colour, with or without Labels, and a dashed line from your station to it, with the
  distance and bearing at its middle (a contact chosen gets the line too).

Where the spots come from is set in **Settings → Spot Sources** (see [Settings](#settings)):
Spothole and PSKReporter at first, the DX cluster nodes you add, and ClubsOTA. Nothing is
fetched until you tick the Spots row's **All**, and only while the Map is open: closing the Map,
or unticking All, stops the polling and closes the nodes' connections. Nothing at all is fetched in
[Offline mode](#offline-mode).

A station is placed where the spot says it is: Spothole's place for it, or a grid in the
spot (a cluster node's, or the locator a PSKReporter receiver gives). Otherwise it is at the
country data's place for its call, often the middle of the country. A spotter is placed the
same way. A station without a grid or an exact place (Spothole's place is then its
country's too) has a rough distance: **≈** before it in the list, "about … (to its country's
centre: the spot gives no grid)" in its description, and the selected panel's **Grid** says
it is at its country's centre.

The layer's boxes are the **Spots** row under **Places** in the sidebar's **Layers** card:
**All** shows the stations spotted, **Labels** their calls. Spots are never "worked", so the
row has nothing under Worked. The sidebar's **Spots** card (On the Air) holds **Heat map**,
**Lines from the spotters**, **Sources and Filters…**, the refresh arrow and **Watch List…**.

**Sources and Filters…** chooses which spots show:

- **Newer than:** from 1 minute to 24 hours; 30 minutes at first. Every spot the sources have sent in that time shows,
  up to **Spots kept** (Settings → Map Display; no limit at first). How far back a source reaches is its own: Spothole
  sends the last 24 hours' spots when first asked (up to 1,000); PSKReporter, asked about a callsign (yours, or Who
  hears'), reaches back as far as Newer than when first asked (at least an hour, at most 24), then asks for the newest
  (asked around your grid square, the last half hour's); a DX cluster sends only what comes after it connects.
- **From:** Spothole, DX cluster (every node), PSKReporter, ClubsOTA and WSJT-X's decodes; the ones turned off
  in Settings are greyed out. With none ticked, or all, every source turned on shows.
- Which programs show is the hunt's: its ticks, in the sidebar's **Hunt** card (see [Spots](#spots)).
- **Only DX: not** *your country* leaves out the stations in your own DXCC entity, from their
  callsigns. Yours is the entity whose land holds your grid (Settings → Your Station, else
  the log's most used MY_GRIDSQUARE), else your callsign's; the box names it. Alaska, Hawaii
  and Puerto Rico are DXCC entities of their own, so from the lower 48 they still show. On
  the Air starts with it off, and each set-up keeps its own; while it is on,
  a tag under the toolbar says so (click it to turn it off), and **Clear** turns it off. With
  **Who hears** on, or **Stations spotted** named (More Filters), those stations show whatever
  their country.
- **Settings…** opens Settings at Spot Sources.

Below them, the number of stations on the map and of spots received, and what each source
is doing ("Spothole: 42 new spots at 14:02 UTC (every 2 minutes)", "DX cluster: connected
to dxc.hamserve.uk:7300 as N0CALL."). The Map's band and mode filters and **More Filters**'
places apply to spots too; the dates and confirmation don't.

**More Filters…** has a **Spots** group for which stations' spots show (On the Air), each kept
until you clear it, each a tag under the toolbar while it is on:

- **Stations spotted**: only the spots of these stations, the ones on the air (a portable
  call, K1ABC/P, is the same station). Not with **Who hears**, which names its station: the field is dimmed while
  it is on.
- **Heard by**: only the spots these stations made, that is what they heard: a DX cluster
  spotter, a Reverse Beacon skimmer (W3LPL is W3LPL-#), a PSKReporter receiver. With
  **Stations spotted** too: those stations as these heard them.
- **Who hears** (**Show who hears**, with a callsign; empty means yours, from Your Station)
  turns the spots around: the stations that heard it, each where it is with a line to it (up
  to 100), as on PSKReporter's map: who is hearing you. The other filters apply to those stations: More Filters'
  places (a continent, a country, a zone) keep the ones there, and Newer than, the sources, the band and the mode the
  reports. While it is on, PSKReporter is asked about that callsign (the reports already in stay). Typing a callsign
  turns it on.
- **Sources**: the same boxes as Sources and Filters' **From:**, kept together.

The round arrow beside **Sources and Filters…** refreshes them now, as far as each source allows:
Spothole is asked again unless it was asked less than a minute ago, PSKReporter only once 5
minutes have passed since it was last asked (it asks for no more), and a DX cluster waiting
to reconnect connects at once; a connected cluster sends its spots as they come anyway. The
status bar says what each source did.

Click a spot for what it is, in the selected panel (see [the selected panel](#the-selected-panel-and-the-situation)): "K1ABC on 14074 kHz FT8 at POTA US-1234
(a park's name), spotted 3 minutes ago by W1AW (Spothole); worked on other bands.", with the
spot's signal report and how many spotters heard it, its comment, and the distance and
bearing from your grid (Settings, else the log's most used MY_GRIDSQUARE). **New QSO** in
the selected panel (or **New QSO from Spot**, **⌘↩**) fills the QSO panel from it as Activations &
Spots does: CALL, FREQ,
BAND, MODE and the program's reference, or GRIDSQUARE when a cluster or PSKReporter spot
gives the station's grid. Click a spotter for the stations it heard ("W3LPL-#, a spotter:
heard 3 stations: JA1XYZ 20m, …"). Signal reports come from RBN skimmers and PSKReporter;
Spothole has no field for them, so they are read from its spots' comments ("CW 20 dB 25
WPM").

With the selected panel hidden (the button at the right of the toolbar), a click on a spot or
a spotter opens an information box at the bottom right of the map instead, with everything
known about the station:

- **A spot:** frequency, mode and band; what it means for this log; the program and its
  reference, the reference's name and POTA's location; when it was spotted (UTC, and how long
  ago); the comment; the signal report; the distance and bearing from your grid; whether it is
  in this log; the grid; the country, continent and CQ and ITU zones; the position, and where
  it came from (its grid, the spot, or the country's from the country data); the source (for
  Spothole, where it had it from: a cluster, the RBN, POTA…); and the stations that heard it,
  each with its report and how long ago (15 of them, then how many more).
- **A spotter:** whether it is an RBN skimmer, its grid, position, country, continent, zones
  and distance, and the stations it heard, with band, mode, report and age.

The box follows the spot as new spots come in, and goes when you click anywhere else.
VoiceOver reads it as the map's value.

The Map only reads spots. ADIF Lint sends one only when you ask, through [Spot This
QSO](#spotting-a-qso) after logging: a post on the DX cluster you're connected to, or POTA's
spot page in your browser. It doesn't report to PSKReporter or upload what Sync Activity hears;
PSKReporter's reports of your own station come from the programs you run that upload to it
(WSJT-X and others).

### Contacts and their places

**Contacts** puts a marker at each contact's own place: its LAT and LON, else a GRIDSQUARE
of 6 or 8 characters. A 4-character square is 100 km or more across, so **Grid squares**
shows those instead. QSOs at the same place share one marker. Point at one for the calls,
where the place came from and how far it is from home, or click it to list its QSOs.
**Map Display** (in Settings) chooses pins, dots or crosshairs.

![Europe in the Mercator projection, with country outlines and names and a pin at each contact](images/map-europe.png)

LAT and LON are left out when:

- they are a placeholder for "unknown": 0°, 0° (as QRZ.com writes it, `S000 00.000` and
  `W000 00.000`), or the centre of grid AA00aa or JJ00aa;
- they are more than half a square outside the QSO's GRIDSQUARE. A callbook fills them in
  from the station's address, which is not where the station was when it worked portable,
  and the two can't tell which is right.

Then a 6 or 8 character grid places the contact, or nothing does; the situation counts
the LAT/LON left out. The grids AA00 and JJ00 are placeholders too, and are drawn nowhere.

### The contact you are logging

While the QSO panel is open, the Map marks the contact in it, until you log it: a ring with its call
on a tag beside it, over the other marks. It is drawn in the map's own black and white, so it reads in
every palette; by Night it is red.

- **Where:** the place the Static Map shows (see [The Static Map](#the-static-map)), so the two never
  disagree. The marker moves as the place gets better: from the call's country as you type it, to
  the callbook's place when it answers, to the park when you type it.
- **About:** when only the call's country is known, the ring is dashed and empty, the tag is hollow,
  and it reads "about" before the call. You can tell the two kinds apart without colour.
- **Out of view:** once the contact has settled (the lookup has answered, or you leave a field of the
  QSO panel; with Look up off, when you pause in typing the call), the map moves until the marker is a little
  inside its edge, clear of the legend and the zoom buttons. It moves only as far as it must and keeps
  its zoom; the globe turns the short way round. There is no animation. A contact in view already
  leaves the map still, and no key you type moves it. If you stop part way through a call, that part
  is looked up, as always, and the map may go to its country.
- **The map stays yours:** it never moves while you drag, zoom or press on it, and once you move it
  away it isn't pulled back for the same place. Choosing a workflow or a Quick View moves nothing.
- **Point** at the marker for what it is, how its place is known, and the distance and bearing from
  your station. **Click** it to see it in the selected panel, with its position and DXCC entity.
  VoiceOver reads the same words, and a press chooses it.
- **The legend** explains the marker while the QSO panel is open.
- **After Log QSO** the marker goes, and the QSO is on the map like any other contact. If the Map's
  filters hide that QSO (another band, say), nothing stands in for it.
- **To turn it off,** untick **New QSO** under **Places** in the Layers card. It is on at first, and no
  workflow, Quick View or hunt turns it on or off. While it is off, the map never moves for a contact.

### Overlays

Each layer's **All** box (its overlay), and its **Labels** box its names or numbers (each works while
its layer shows):

- **Grid squares**: the Maidenhead grid's fields (20 × 10 degrees), and its squares (2 × 1)
  when zoomed in; labels `FN`, then `FN31`.
- **CQ zones** (orange) and **ITU zones** (blue), labelled with their numbers (see below).
- **Countries**: every country outlined, coasts and borders (Natural Earth), labelled with
  its name where the name fits inside it on screen. The faint land borders are always drawn.
- **US states**: state lines (Natural Earth), labelled with postal codes where a state is
  big enough on screen. Each state is its land: the Great Lakes are no state's, so Illinois ends
  at Lake Michigan's shore rather than running out to the Michigan line in the water.
- **US counties**: county lines (Natural Earth) from 2.5×, labelled with names where they
  fit; land only, as the states.
- **Cities**: 7,300 cities and towns (Natural Earth), the largest first and more as you zoom
  in, labelled with names where they don't run into each other. With counties labelled too,
  a city's name goes first and a county's name only where it is clear of the cities.
- **POTA**: POTA's parks, at the parks themselves, each a round badge with a tree in it, as
  on POTA's own map. With **Worked**, a badge marks each park you hunted (POTA_REF, or SIG_INFO
  with SIG POTA), filled in the map's colours (**Colour by**: band, mode, confirmation…)
  with a white tree and a white rim, and each park you activated (MY_POTA_REF, or
  MY_SIG_INFO) gets one in your station's colour with a star at its shoulder. The
  **All** puts a pale badge, its tree in the park colour, at each active park you
  haven't worked; a smaller one where more than 250 show, and a small dot where more than
  1,500 would. To see fewer, zoom in, or choose where with **POTA parks in** (below), or
  use **More Filters → Also limit the POTA parks you haven't worked**. Labels put each
  reference in a box under its badge
  (over it or beside it when another label or badge is in the way): the parks you worked
  always, the others once you are zoomed in to 250 or fewer, with their names under the
  references once 60 or fewer show. Point at a park for its name, location, your
  QSOs there and how far it is; click it to list the QSOs. References written before POTA
  renamed its programs in 2024 and kept the numbers (K-, G-, OA-, TG-, T7-, TA-) find the
  park under its new name (US-, GB-, PE-, GT-, SM-, TR-). Programs that were renumbered (the
  US territories, GI, GM and GW) and Canada's old VE- (now Venezuela's) don't, and stay at
  the QSO's grid as triangles. Download the park list first in Settings → Reference Data → POTA parks.

  With **Park outlines** downloaded for a location (Settings → Reference Data → Park outlines,
  under **Manage…**) and **Show park outlines on the Map** switched on there (it is at first), parks there are
  drawn as their outlines once they are a few points across: filled in the badge's colours
  for a park you worked (with Worked), outlined in the park colour for one you haven't (with
  All). Pointing anywhere inside a park finds it, and its description says where the
  outline came from. An outline matched by name (PAD-US's, for US parks) is dashed and says
  which PAD-US unit it is ("Outline: PAD-US, matched by name: Rock Cave State Natural Area"),
  so a doubtful one is easy to spot. The sources are credited at the bottom right of the map.
  To see the outlines without the badges on them, choose **Map Display → POTA parks →
  Parks with an outline: Outline only**: a park whose outline is big enough to see is then
  just its outline and its label; zoomed further out, where the outline would be too small,
  it gets its badge back.
- **IOTA**: IOTA's island groups, each the box of latitude and longitude IOTA gives it. The
  groups in the log's IOTA field are filled in (more strongly when a QSO is confirmed), the
  rest dashed; labels give each group's reference, and its name where the box is wide
  enough. Point at a box for its name and QSOs, click it to list them. The group list isn't
  included with ADIF Lint: download it first in Settings → Reference Data → IOTA groups.

The CQ and ITU zones come from HB9HIL's
[hamradio-zones-geojson](https://github.com/HB9HIL/hamradio-zones-geojson) (MIT; the files
Wavelog uses). Zone lines are approximate, across the sea in particular, and sources
disagree in places; the zone a QSO counts for is the one in its CQZ or ITUZ field.

| Worked squares and CQ zones (Equal Earth) | US states worked (Worked) |
|---|---|
| ![The world in the Equal Earth projection, worked squares coloured by band, and the CQ zones numbered](images/map-zones.png) | ![North America with the US states worked shaded, confirmed or only worked, and every state's line and postal code](images/map-states.png) |

![Zoomed in from Madison to Chicago: county lines and names, cities and towns, and a pin at each contact](images/map-city.png)

### Colours

**Colour by**: confirmation (confirmed or only worked), band (the band with the most QSOs
in the square, in [PSKReporter](https://pskreporter.info/pskmap.html)'s colours, so 20m is
the same yellow as on its map), mode (CW, phone or data), QSO count (1, 2-4, 5-9, 10-24,
25 and more) or the year a square was first worked. The **legend** in the corner says what
each colour and marker means. Some of its entries can be clicked off and on again (faded
while off): the spots' kinds (new DXCC, new band or mode, worked, confirmed) or, coloured by
band, their bands; the POTA activators spotted; and the other programs (WWFF, SOTA, IOTA…,
as in **Other programs**). The spots stay hidden while the legend shows their entry.

Spots follow it too:

- **By confirmation**, what the spot means for your log, by the spotted station's DXCC
  entity (from the country data) on the spot's band: a **new DXCC** (an entity not in the
  log), a **new band or mode** for an entity you have worked, its entity **worked** on the
  band, or **confirmed** there. A station the country data can't place is grey. This is the
  one for chasing DX: the spots in the new-DXCC and new-band colours are the ones you need.
  A POTA activator's spot (the park's badge) is coloured by its park instead: **light blue**
  a park you haven't hunted, **green** one you have; what it means for your DXCC is in its
  ring's shape, as for every spot (two rings a new DXCC, a dashed one a new band or mode).

Under the pointer, a spot's own ring turns, as two long dashes, while
its station shows in the status line (still with Reduce Motion on in the Mac's Accessibility
settings).
- **By band** and **by mode**, their own band and mode.
- **By QSO count** and **by year**, your QSOs with that call (grey: none).

The spotters' lines take their spot's colour (Map Display can make them faint or grey),
and the spot's information box says what it means for the log ("For this log: new band for
Sov Mil Order of Malta (40m)"). The box is in the order you work a station: what to tune
(frequency, mode, band), why it is worth having, what to log (its park, reference and name),
how fresh the spot is (when, the spotter's comment, the report), where to point (distance and
bearing), whether it is in this log, then the facts of the place (grid, country, zones,
position), the source, and who heard it.

**Map Display** has five palettes: **Standard**, **Colour-blind safe**, **High contrast**,
**Light** for printing, and **Night (red)**. The sidebar's Map card has them too, a
swatch each (its sea, land, confirmed and worked colours): one click changes the map.

**Night (red)** draws the whole map, legend and labels too, in shades of red on black, as
bright as each part would be: red light keeps your eyes adapted to the dark at a night-time
operating position. The reds are the screen's own, with no green or blue in them. Turn the
screen's brightness down as well; the rest of macOS is outside the plugin's reach.

**Colour-blind safe** keeps markers apart for red-green (protan, deutan) and blue-yellow
(tritan) colour blindness on the dark map. By band it has seven colours of its own, chosen
from Paul Tol's, Okabe and Ito's and Petroff's colour-blind safe sets as the seven that stay
furthest apart, from each other and from the ocean and land, when those kinds of colour
vision are simulated (Machado et al., 2009). The log's seven most used bands get them, in
frequency order, counted over the whole log so the filters don't change them; any other band
is grey, and the legend lists those as "other bands". Confirmed and worked squares are sky
blue and orange (Okabe and Ito), DXCC dots white and vermilion, parks reddish purple, your
station yellow. There is room for about seven colours that everyone can tell apart.

![The colour-blind safe palette: contacts coloured by band in seven distinct colours, with the other bands grey](images/map-colour-blind.png)

### Projections and the globe

- **Equirectangular**: the grid as rectangles, the usual Maidenhead map.
- **Mercator**: familiar shapes, but the far north and south grow.
- **Equal Earth**: every area at its true size (Šavrič, Patterson and Jenny, 2018).
- **Globe from** your grid ("Globe from EN53"; **Globe** when there is no home): the Earth as
  seen from space (the orthographic projection), the side facing you only. Home is Settings → Your Station's grid, else the grid the log uses
  most in MY_GRIDSQUARE; with neither, the globe faces the middle of the squares worked.

On the globe:

- **Drag** to turn it in any direction: the surface moves with the pointer, and north stays
  up, so it stops with a pole in the middle. A two-finger scroll on a trackpad and the arrow
  keys turn it too (left looks west, up looks north).
- Zoom in for detail; zooming turns toward the pointer. **World** turns it back to home.
- A straight line from the centre is a great circle, so centred on home it gives the beam
  heading. The legend says where it is centred.
- Coasts, borders, the grid, overlays and lines to contacts stop at the horizon.

### Moving around

- **Zoom** with a pinch, the mouse wheel, Option and a two-finger scroll, a double-click,
  or the **+** and **−** buttons (at the map's top left) or keys, up to 1,024×, where a
  kilometre is some 30 points across, and on the globe out to 0.05×, the Earth small in the
  window with even the farthest satellites round it (a Home view set there opens at 1× on a flat map). **Home** (the house) puts your station in the middle
  at the zoom the map has, or goes to the view you set as Home (right-click it: **Set Home
  View to This**, and **Forget Home View (Your Station)** to go back to your station); **Fit Log** (the frame) zooms to the log's QSOs, and On the Air to
  the spots shown; **World** (the globe, or the 0 key) shows the whole world; and
  **Region**, in the sidebar's Map card, zooms to a continent (Africa, Antarctica, Asia,
  Europe, North America, Oceania, South America; the globe turns to face it). Fit Log,
  Region and the zoom buttons work on the part of the map the zoom buttons leave clear.
- The **distance scale** at the bottom left measures across the middle of the map, in
  kilometres or miles as the list's **mi** and **km** say.
- **Move** by dragging, a two-finger scroll on a trackpad, or the arrow keys (on the globe
  these turn it, and the place you grab stays under the pointer).
- While you move or zoom, the map's shading, grey line, aurora, worked areas and borders are
  drawn as you go, sharp. On a flat map the markers and lines move with the map and are drawn
  again when you pause a zoom or let go; while the globe turns they wait until you let go. With
  many layers on, the globe goes on at a lower rate, still sharp, just after you choose it (or
  change its look) and during a long turn, held arrow keys or a large pinch. The list under the
  map fills when you let go. The legend, the distance scale and the information box stay where
  they are.
- **Point** at a square, DXCC entity, contact, park or IOTA group to read what it is, its
  QSOs, and (for a square, contact or POTA park) how far it is from home and at what
  bearing, in the footer. **Click** it to list its QSOs (the list's Selected) and see it in
  the selected panel, and
  double-click one there to go to its record in the log. A click off everything (open sea, a
  square you haven't worked) chooses nothing, and so does **Escape**.

#### Keyboard

Everything the Map's toolbar and its keys do is in the ADIF Lint menu too, under **Interactive Map**, with each key
beside its command. The commands act on the Map wherever it is, in its own window or ADIF Lint's window, and are
dimmed while it is closed or has nothing for them to act on.

| Key | What it does |
|---|---|
| **⌥⌘G**, **⌥⇧⌘G** | Next and previous opportunity. |
| **⌥⌘]**, **⌥⌘[** | The list's next and previous row, chosen on the map as a click would. With the map focused (click it), **]** and **[** do the same. |
| **⌥⌘F** | Find on the map (**⌘F** too, in the Map). |
| **⌘L** | Centre the map on what is chosen. |
| **⌘D** | Watch what is chosen, or stop. |
| **⌘↩** | New QSO with the spot chosen. |
| **⌥⌘K** | Focus Map, and back. |
| **⌥⌘T** | Show or hide the toolbar (the Map's own window). |

- With the map focused, **Return** fills the QSO panel from the spot chosen (or goes to the one QSO chosen), and
  **Escape** chooses nothing.
- Nextpad++'s own menus come first when you are in a document: there **⌥⌘G** is its Go to…, **⌘D** its Duplicate
  Line and **⌘F** its Find. In the Map they are the Map's.
- With macOS's keyboard navigation on (System Settings, Keyboard), Tab moves between the
  sidebar's, the list's and the panel's controls.
- **VoiceOver** reads the map as a group: its legend, a section for each layer, with a checkbox for each entry that a
  click turns off or on; the contact you are logging, while its marker is in view; what is selected; and what is under
  the VoiceOver cursor, named by its layer. The rotor has
  **Spots**: each spot in view, the best opportunities first, found by typing its call and chosen with a press.

### POTA parks in: fewer parks

POTA has tens of thousands of parks, and a map of several states is crowded with them.
**POTA parks in** (under Programs in **More Filters…**, under the toolbar) chooses where the parks you haven't worked show, on the map
and in the list under it; the parks you worked always show. Its button names the places
chosen ("US-IL…", "US-NJ, 1 county…", "everywhere…"); click it to change them:

- **Locations**: POTA's locations, as it names them: US states (`US-IL`), Canadian provinces
  (`CA-ON`), and the other countries' regions (`VK-NSW`, `DE-BY`, `GB-ENG`…). Type a few
  letters for the choices. With none, the parks show everywhere.
- **US counties** (`IL,Cook; IL,DuPage`): within a US state, only these counties' parks (by
  the county outline the park's place is in). A state with no county chosen keeps all its
  parks. The choices offered are the chosen states' counties (every state's when none is chosen).
- **Your Station's (US-IL)** goes back to the location your station is in (Settings → Your
  Station's grid: its US state, else the location of the nearest park), and follows your
  grid if it changes. **Everywhere** shows every park.

At first it is your station's location, so the map starts with the parks of your own state
or province. The legend says so ("not worked, in US-IL"). There are county outlines for the
US only, so elsewhere a location is the finest choice.

### The list: the QSOs chosen, and what's in view

![The list under the map: the parks the map shows around northern New Jersey, nearest first, with distance and bearing](images/map-parks.png)

The list under the map (its button is at the right of the toolbar) can be made taller or
shorter by dragging the divider above it. Choose what it lists at its top; each tab says
how many it has, as the filters leave them:

- **Selected**: the QSOs of what you clicked on the map: a square, a contact, a DXCC
  entity's dot, a state, county or zone, a park, an IOTA group. **Double-click** a QSO to go
  to it in the log. A click on the map shows this list, unless the list shows that kind of
  thing already (a park clicked while it lists parks just chooses its row); **← Back to**
  beside the tabs goes back to what it listed.
- **Contacts**: the QSOs in view, by their LAT and LON, else their GRIDSQUARE, in the map's
  colours. Choosing one chooses its marker (with Contacts ticked) or its grid square.
- **Parks**: the POTA parks the map marks (with Worked, the parks you worked; with All,
  the others too, as POTA parks in and More Filters let them show), in their colours on the map.
- **Spots** (while the Spots layer shows): the stations spotted in view, in their colours
  (POTA's tree for a POTA activator), the best opportunities first (**Why it matters**, in
  the [opportunities'](#opportunities) order; in POTA, the stations you watch, then the parks you haven't hunted, then the
  other activators). Choosing one chooses the spot, as a click on it does.
- **Recent**: the log's QSOs, as the filters keep them, the newest first. Choosing one finds
  it on the map; double-clicking goes to it in the log.
- **Issues**: Check Log's errors and warnings in the QSOs shown, a row each, with the
  record, call, date, kind, field and problem. Choosing one finds its QSO on the map;
  double-clicking goes to the problem in the log.
- **DXCC**: DXCC Progress, the entities worked, with their QSOs, bands worked and confirmed,
  and a column for each band from 160m to 6m and for CW, phone and data: **●** confirmed,
  **○** worked. Sort by name, most bands, most or fewest confirmed, most QSOs or nearest.
  Choosing one shows the entity on the map.

The lists in view show each row's distance and bearing (degrees from true north, a beam
heading); Contacts and Parks are nearest first at first.

- **Search** (over the table) keeps the rows with what you type in any column shown, or in
  the call, reference, name, park, country or grid: a call, `US-2`, `state park`. Under the
  table, beside where the list measures from and mi or km, **Within** keeps the rows within
  10 to 1,000 km (or miles) of it. In a narrow window the page size, Columns, the words
  "Nearest to:" and Within (when it is off) step aside, and Sort (a column's title sorts too).
  The note under the list says how many of how many are shown.
- **Columns**: right-click a column's title, or use **Columns** under the list, to show or
  hide columns. QSOs can show the record number, call, date, UTC, band, mode, grid,
  confirmation, country, state, county, CQ and ITU zones, park, distance and bearing; parks
  their reference, name, location, how you worked them, where their outline is from, grid,
  distance and bearing; spots their call, frequency, band, mode, **Why it matters** (new DXCC,
  new band, new mode, worked, confirmed, new park), age, time, program, reference, park,
  spotter, source, signal report, grid, country, comment, distance and bearing. Drag a
  title to move its column, its edge to size it. **Reset Columns** goes back to the list's own.
- **Sort**: the **Sort** menu over the table has the orders that matter for the list (for
  spots **Best opportunity** first, then newest, nearest, strongest signal, band, call; for
  QSOs newest, oldest, call, band, nearest, log order; for parks nearest, reference, name; for
  Issues log order, errors first, field, call), or click any column's title (again
  for the other way round). The pager under the table says which rows show ("Showing 1–50
  of 212").
- **Right-click** a row for its own menu: **New QSO** for a spot; **View QSO** for a QSO;
  **Go to Problem** and **View QSO** for a problem; **Center** and **Zoom to It** for a row the
  map can choose: a spot, a park, a DXCC entity, or a QSO in Contacts, Recent or Issues that has
  a place on the map (**Zoom to It** always zooms). A row in Selected is chosen on the map
  already, so it has neither. **Watch** or **Stop Watching**, with the call, park or entity
  ("Watch K1ABC"), is there for a spot, a park, an entity, or a contact made with one call.
- **Pages**: the list shows 25 to 500 rows a page (**50 a page** at first); the arrows go to
  the previous and next pages, and the line between them says which rows these are.
- **Nearest to** chooses where distances are measured from: **Your station** (Settings →
  Your Station's grid, else the log's most used MY_GRIDSQUARE), **Map centre**, or a **Grid
  square** you type (4, 6 or 8 characters). **mi** and **km** choose the units.
- **Click** a row to choose it on the map (as if you clicked it there: it shows in the
  selected panel); clicking something on the map chooses its row. **Double-click** a QSO in
  Selected or Recent to go to its record in the log, or a problem in Issues to go to its place in
  the log; any other row is zoomed right in to: a park's outline, where downloaded, a square,
  or a little round it.

The lists change as you move and zoom the map, and as spots come. Each list's columns, sort
and page size are remembered.

### The selected panel and the situation

![A spot chosen On the Air: the selected panel with its facts, why it is worth working and New QSO; the situation under it](images/map-status.png)

The panel on the right shows what you clicked (pointing only describes it, in the footer):

- **Its name and kind**: a call and frequency, a park, a square, a DXCC entity, an area, a
  beacon, with a badge (**Live spot**, **QSO**, **DXCC entity**, **POTA park**, **NCDXF
  beacon**…) and a line under it (its entity, grid and distance, or its DXCC number and QSOs).
  A station's call or an entity's name has its country's flag before it (Map Display →
  Country flags).
- **Its facts**, each with its symbol. For a spot: the frequency in MHz with its band, the
  mode, the operator's **Name**, the signal (in dB, and who measured it: an RBN skimmer or PSKReporter), the spotter
  and how long ago (and how many others heard it), the DXCC entity, the grid, the program's
  reference and park, the source, continent, zones and distance. A fact the spot doesn't
  give says **Unavailable**. For a QSO: the operator's **Name**, its date and time, band,
  mode, grid, entity, whether it is confirmed, and its record (for several QSOs with one
  station at one place, the name only). For a beacon: when it next sends on each of its five
  frequencies.

  The **Name** is the NAME of your latest QSO with the call. A call not in your log is looked
  up in the callbook the QSO panel uses (**Look up**: QRZ.com or HamQTH), as its account that is
  switched on and usable in Settings, once per call while the Map is open: the panel says
  "asking QRZ.com…" and fills in when it answers ("not in your log or QRZ.com" when the callbook
  doesn't have it). With **Look up** off or on country data, with no usable account for the
  callbook, or in Offline Mode, nothing is asked and the Name says "not in your log".
- **Why it's interesting**, for a spot: on your watch list; a new DXCC entity, a band or mode
  new for the entity (or the entity worked, or confirmed, on the band); a park you haven't
  worked; whether the station uses LoTW (with the LoTW users list
  on, in Settings); how many of the stations that heard it are within 1,500 km of you; and
  your QSOs with the call (on which bands, since when, confirmed or not). A reason with an
  arrow shows more: a new DXCC the hunt's Needed only, a new park POTA's with Needed only; a band or mode the entity's
  row in the list's DXCC (the spot stays chosen); the stations near you Band conditions;
  your QSOs with the call the list's Selected; your watch list its editor.
- **Details** (closed at first): who heard the spot (how long ago, how strong, how far from
  you), your QSOs with the call, its references (with the park's name), and its entity
  (DXCC number, continent, zones).
- **New QSO** (for a spot) fills the QSO panel from it: CALL, FREQ, BAND, MODE and the program's
  reference, or GRIDSQUARE when the spot gives one. **Center** puts it in the middle of the
  map at the zoom it has. With one QSO chosen, **View QSO** goes to its record in the log.
  **Watch** puts the station's call (or the park's or IOTA group's reference, or the DXCC
  entity) on [your watch list](#the-watch-list); it says **Watching** while it is on it.
  **Next Opportunity**, while there are opportunities, chooses the next one on the map
  (**⌥⌘G**). The **×** in the Selected card's heading hides the panel (the toolbar's button
  shows it again).
- Its description, and for a station its **DXCC entity in your log**: each band from 160m
  to 6m (and any other you worked it on) green when confirmed, orange when only worked, grey
  when not yet; the same for CW, phone and data; and your QSOs with the call.

The panel is a column of cards: **Selected** (what you clicked), **Situation** and **Awards**.
Each opens and closes from its heading. Drag a card by the grip at the right of its heading
(it shows while the pointer is there) to move it, or right-click the heading: **Move Up**,
**Move Down**, **Move to Top**, **Move to Bottom** and **Reset Card Order**. With the heading
focused, Option-Up Arrow and Option-Down Arrow move it too.

**Situation** keeps watch under it:

- **The log at a glance**: grid squares, DXCC entities, US states and POTA parks, worked and
  confirmed (a click on a name shows that layer in Log History); today's QSOs; the QSOs without
  a grid. The tooltip on Today and No grid has the whole summary.
- **Wanted now**: the best of the [opportunities](#opportunities),
  up to six, as links. Click one to choose that spot on the map (and in the list).
- **On the air** (in Log History, with spots on): the busiest bands, by stations spotted. With
  your grid set, **the sun at your station**: how high it is, when it next rises or sets, and
  when the grey line is over you.

**Awards**, a card of its own under Situation (in Log History, with a log in the Map), shows how far
the log, as the filters keep it, is toward awards whose rules were read from their sponsors on
2026-10-24, each with its count and a bar (point at a row for its rule and source):

- **DXCC**: 100 current entities confirmed by LoTW or a QSL card (eQSL isn't accepted), of
  340 (ARRL).
- **WAS**: all 50 US states, by LoTW or a QSL card (ARRL).
- **WAZ**: all 40 CQ zones confirmed (managed by N4BAA; its rules say which confirmations
  count).
- **VUCC 6m** and **VUCC 2m**, with QSOs on those bands: 100 grid squares, by LoTW or a QSL
  card (ARRL).
- Counts without a goal: **US counties** worked, of 3,077 (MARAC's USA-CA award counts worked
  counties on its honour system); **Continents** with a confirmed QSO, of 6; **IOTA groups**
  confirmed, with IOTA's list downloaded; **POTA parks hunted**.

A name shows its layer in Log History. The sponsors' rules have more (dates, bands, where you
operated from): check them before you apply.

**Band conditions** (On the Air, closed and opened with its chevron) tells how the bands are doing, from
the spots the Spots filters keep. It compares every band, so it ignores the band filter, and
says so while that is on ("Band conditions: every band, 20m in focus"). A line for the band in focus (the band filter's, else the
chosen spot's, else the one most heard near you), such as "20m: 23 stations spotted (EU 12, NA
8); heard near you: 7 stations, by 4 spotters within 1,500 km, best +18 dB; newest 2 min",
and a row for each band with its stations spotted, those heard within 1,500 km of you, and
the best report they gave. Click a band's name to show only that band (the band filter);
again for every band. With space weather on, the line ends with the solar flux and the K and A
indices.

**Recent spots** (On the Air) are the five newest, with their frequency, band, mode and age
(fainter after 15 minutes); click a call to choose its spot. **View all spots →** shows the
list's Spots.

### Space weather and propagation

![The NCDXF beacons on the world map, the ones sending now ringed in their bands' colours (test data)](images/map-propagation.png)

**Space weather**, at the right of the toolbar, shows the solar flux, the planetary K index and
the A index from NOAA's Space Weather Prediction Center (SWPC, public domain), such as "SFI 101
· K 2- · A 11", orange during a minor or moderate geomagnetic storm (G1 or G2) and red from G3.
Nothing is fetched until you click it and tick **Get space weather from NOAA SWPC**; from then
on it asks every 15 minutes while the Map is open, and never in [Offline mode](#offline-mode).
Its popover also has the X-ray flux as a flare class (B3.7), NOAA's scales now (radio
blackouts R, solar radiation storms S, geomagnetic storms G), the K index of the last 24 hours
as bars, when each was measured, **Refresh**, and a link to SWPC. The A index is the last whole
day's (today's is still being counted). Band conditions shows the indices too.

In the sidebar's **Sun and propagation**:

- **Aurora** shades NOAA SWPC's OVATION aurora forecast (30 to 90 minutes ahead): faint green
  where there is a small chance of seeing aurora overhead, through yellow, to red where it is
  likely. SWPC gives no unit for its values; the map reads them as that chance in percent, from
  5%. Ticking it fetches the forecast (about 900 KB) every 15 minutes while it shows.
- **NCDXF beacons** marks the 18 beacons of the NCDXF/IARU International Beacon Project. They
  take turns on 14.100, 18.110, 21.150, 24.930 and 28.200 MHz: each sends 10 seconds on a band
  (its call in CW, then four dashes at 100 W, 10 W, 1 W and 0.1 W) and moves up a band, so each
  band hears all 18 every 3 minutes, 4U1UN first on 14.100 MHz at the top of each 3 minutes. The
  ones sending now are ringed in their band's colour with the frequency (only the band filter's
  band when it is one of the five), and the legend lists them. Click a beacon for when it sends
  next on each band, its place and its distance. The timing is computed, nothing is fetched;
  some beacons can be off the air: see [ncdxf.org/beacon](https://www.ncdxf.org/beacon/) for
  their status.

**Heat map**, in the sidebar's Spots card (On the Air), shows the spots the filters keep as warmth: where many
stations are spotted now, the map is warmer, so a band's openings show at a glance.

### The watch list

Put on it the stations you want to know are on the air: calls, references (a POTA park such
as US-1234, an IOTA group such as EU-005, any program's) and DXCC entities. A call matches
with or without a prefix or suffix (VE3/K1ABC/P is K1ABC). Add one with **Watch** in the
selected panel or **Watch** in a row's right-click menu, or edit the whole list with **Watch
List…** in the sidebar's Spots card (the entities' names are completed as you type). When one is
spotted:

- it shows when the hunt's **Watch List** is ticked, with the others;
- its call has a star on the map, its row a star in the list (the **★** column), and it comes
  first under **Sort: Best opportunity**; **Why it matters** begins with **Watched**, and the
  selected panel says **On your watch list**;
- the **bell** in the toolbar counts it. The bell is orange when one was spotted since you
  last opened it, or when the feeds have sent nothing for 15 minutes; click it for the
  stations (choose one to show its spot, On the Air), the feeds' state when they went quiet, and
  **Edit Watch List…**.

The bell works while the spots are on, and only inside the Map: ADIF Lint sends no
notifications.

### Satellites

Tick **Satellites** in the Layers card to see the amateur satellites where they are
now, moving each second. It is off at first, and nothing is fetched until you tick it. At first those that work show; the
filter bar's status menu has the others.

- **Click one** to choose it: the selected panel says what it is over, its height, its footprint's radius and, with
  your grid known, how high it is in your sky and in which direction, or that it is below your horizon; and when it was
  **launched**. A satellite released from the ISS says so instead: the catalog has only the station's own launch for it.
- **Its name** is AMSAT's where its status page lists the satellite (AO-91, PO-101), else CelesTrak's, which is always under Details.
- **Its status** comes first in the selected panel and in the legend, and has a column in the list. It goes by what operators
  reported to [AMSAT's status page](https://status.amsat.org) in the last three days, with when it was last heard:
  - **Active**: heard, in every mode reported.
  - **Partly working**: heard in some modes but not in others, or by fewer than didn't hear it.
  - **Telemetry only**: its beacon or telemetry is heard, nothing else.
  - **Not heard lately**: two or more reports, none of hearing it. A repeater may only be switched off for now.
  - **Not active**: SatNOGS DB lists no working transmitter, or CelesTrak lists it as not working or no longer in orbit.
  - **Not known yet**, until the lists have come.

  Most satellites have no reports, and theirs is from the lists of SatNOGS DB and CelesTrak alone, which may call one working long after it
  fell silent. The reason and the reports of each mode are under Details.
- **Its colour is its type**: blue for a linear transponder (SSB, CW), green for FM, purple for digital and APRS, grey for
  one with only a beacon or telemetry; one with several takes the first of these. The chosen one is yellow. The legend
  names them.
- **Coverage areas** shades where on the Earth every satellite shown (those the filter keeps) is above the horizon now, in its
  type's colour: with your station in one, that satellite is up for you. It is **Satellite Coverage** in the map's right-click,
  which turns the satellites on too. While you move the map only the edges show.
- **Tracks** draws where every satellite shown goes next, at any zoom: on the globe at the satellite's height, on the flat maps over
  the ground. Its last ten minutes are fainter and in another line: solid behind a dashed or dotted line, dotted behind a solid one.
  Settings → Map Display → **Satellite tracks** has their length (the next orbit, 3 orbits or 24 hours), line, width and colour scheme.
- **While a satellite is chosen, zooming keeps the globe as it is turned**; otherwise the globe turns toward the pointer.
- **The satellite you choose** shows its own coverage and track with both boxes off. On the globe a light cone joins it to its
  coverage: the higher the satellite, the wider.
- **On the globe the satellites stand above the Earth**, the higher the farther out, with a line down to the place under each.
  **Height over the globe** in Settings → Map Display has **Representative** (at first: every one at three times its height, so
  that they stand clear of the ground and keep their proportions; the ISS, 420 km up, is really only 7% of the Earth's radius
  above the ground, and is drawn at 20%), **True to scale** and **On the ground**. The height in km is in the selected panel.
  Straight over the middle of the globe you look down that line, so turn the globe to see the height. At 0.65× and less those
  behind the globe show too, faint. An arrow at the edge points to one too far out to fit, such as QO-100: zoom out to 0.05× to
  see it (true to scale, 0.14× is enough).
- **Find**, in the toolbar, takes a satellite's name (AO-91, ISS): the map goes to where it is and chooses it, turning the layer
  on, and clearing a filter that hid it. AO91 without the hyphen is a grid square too, so Find asks which.

- **Its passes**: the selected panel has the pass now or next over your grid and the two after it, in UTC, with
  the frequencies to use and how old its orbit is. **Show Its Passes** lists
  the next 24 hours: where it rises and sets, how high it goes and how long it lasts, and the map marks each one's path over the
  ground with the time it rises, until you choose something else.
- **Selected** has its speed too, and how fast it comes closer or moves away. **Details** has every working transmitter with its
  frequencies, mode and tone, what operators reported by mode, and its orbit.
- **Watch** tells you 10 minutes before the satellite passes over your station, for passes that reach 10° or more, with a macOS
  notification (macOS asks you to allow them the first time) even with the Map closed. The notifications go as far ahead as the
  passes were last worked out: 24 hours from when the Satellites layer last showed. The bell lists the passes of the next hour.
- **Situation** lists the next five passes of the satellites shown that reach 10°, while the layer shows.
- **The legend** has a section for the satellite chosen, or named by the filter: its frequencies, with an FM or CW
  downlink as Doppler has it now while it is up (a linear one: how far it has moved), its period, height and
  inclination, and the age of its elements. Click **The six elements** to open or close the Keplerian ones, with their
  epoch and catalog number.
- **New QSO** fills the QSO panel for it, as **Use in New QSO** in [“Elmer” Operating Aids](#a-satellites-pass) does.
- **Follow** keeps the satellite in the middle as it moves. Moving the map yourself stops it; zooming doesn't.
- **The list's Satellites tab**, there while the layer shows, has each satellite's state now, next pass, highest
  elevation, downlink and mode. A green dot marks those up now. Click a satellite on the map and the list turns to
  this tab, its row chosen.
- **All satellites**, in the filter bar: **On the Air**, keep those above your horizon now, the FM, linear,
  APRS or other digital ones, or one by name; choosing some turns the layer on. In **Log History**, it keeps your QSOs made by
  satellite, or by one satellite, from SAT_NAME (LoTW's ARISS counts as the ISS).
- **Working satellites**, beside it while the layer shows, keeps them by status: at first all but the **Not active**; or
  **Active**, **Partly working**, **Telemetry only**, **Not heard lately**, **Not active** (drawn faint) or **Any status**. It works together with the menu before it: FM satellites that are Active, say.

The places are worked out on your Mac from the orbits [CelesTrak](https://celestrak.org) publishes, asked for at
most every 2 hours: its amateur group, and at most once a day the satellites on AMSAT's status page that the group lacks (such as
SO-131; of these only the year of launch is known). The transmitters are from [SatNOGS DB](https://db.satnogs.org) (CC BY-SA 4.0), at most once a
day; the launch dates and part of the status are from CelesTrak's satellite catalog, also at most once a day. What
operators hear is from AMSAT (Satellite status data: AMSAT, https://status.amsat.org, CC BY 4.0), at most once an hour, and is
left out once a day old. All are kept, so the satellites work in Offline Mode too; orbits grow less exact as they age.

### Map Detail: streets and buildings

![Downtown Springfield, Illinois, at street level: buildings, streets with their names and the State Capitol](images/map-detail.png)

For the places you choose, the Map can show OpenStreetMap's detail when you zoom in:
streets and roads with their names, buildings, parks and other land use, water, rail, and
the names of towns and neighbourhoods. Download a region in **Settings → Reference Data**: press
**Manage…** on **Offline map regions** (under **Map detail**), then:

1. Choose the region: **The area shown on the Map** (open the Map and show it first), a US
   state, or a country.
2. Choose how much detail with the **Detail** control. **Detailed** (zoom 15) is the most: every
   street and road with its name, each building on its own, parks, land use, water and rail, and
   the names of towns and neighbourhoods; the largest download. **Normal** (zoom 13) adds more
   roads and town names, with buildings as merged blocks rather than one by one. **Basic**
   (zoom 11) is the main roads, the names of towns and cities, water and large parks, with
   buildings as merged blocks; the smallest download. The description under the control changes
   with the level chosen.
3. **Check Size** reads the newest build's index for that region (for a city, under a
   megabyte) and says what the download would take: about 12 MB for 25 by 17 km around
   Madison, Wisconsin, with streets and buildings, hundreds of megabytes for a state. A region too large for
   that much detail is refused; choose less detail or a smaller region. If Protomaps hasn't answered
   within two minutes, it stops and says so: try again later.
4. **Download** fetches it. While it checks or downloads, the row's button is **Stop**, which ends it,
   keeping nothing.

The Map draws the detail over its own maps, wherever a downloaded region has it, from about
100× zoom in (in a window of the usual size), and zooms in up to 16,384× there (elsewhere up to 1,024×). It follows the
palette, Night (red) included, and the credit "© OpenStreetMap contributors" shows in the
corner whenever the detail does, in an exported PNG too. Each region you have is a card in
**Settings → Reference Data** (under **Manage…**), marked **Installed**, with its detail level and its size, and **Remove**;
downloading the same region again replaces it.

Where it comes from: the regions are cut from [Protomaps](https://protomaps.com)' daily
build of the whole OpenStreetMap planet (`build.protomaps.com`, about 139 GB), reading only
the parts the region needs, as Protomaps' own `pmtiles extract` does. One download reads one
build throughout; if Protomaps publishes a new build while it runs, it stops and says so.
The files are kept in the plugin config folder's `maps` folder
(`<region> z<zoom> <build date>.pmtiles`), and the Map reads nothing else while drawing:
once downloaded, the detail works offline. The data is © OpenStreetMap contributors under
the [Open Database License](https://www.openstreetmap.org/copyright): keep the files for
your own use; if you pass them on, the licence goes with them.

### Map Display and export

**Map Display** is a page of Settings, under **Data & Display**. **Map Display…** in the Map's **More** menu (in its own
window) opens Settings at it; in the Operating view the Map's frame has **⋯ → Interactive Map Settings…**; **Interactive
Map → Map Display…** in the ADIF Lint menu does it wherever the Map is; and **Settings...** → **Map Display** does too. Its settings are in
groups, as on Settings' other pages, each heading saying what is chosen in it (such as "Dashed · Thick · Medium"
for the lines); each choice is a menu at the right of its name, or a switch for what is on or off. A choice that
can't be used now is dimmed, and the line under its name says why: Contact paths or Show Spots off in the Map's
sidebar, no park outlines downloaded, Day and night and Grey line off, no grid yet, or Night Mode on. Each choice applies at once and is kept; **Reset to Defaults**, at the right of the page's foot, puts them all
back, and the Map's toolbar as it came (the layers stay as they are).

- **Colours**: the palettes above. While Night Mode is on it sets the Night (red) palette, and the line under
  **Palette** says so.
- **Markers**: size; shape **By layer** (DXCC entities as dots, POTA parks as triangles, the other programs as
  diamonds, as its tooltip says), **All circles** or **All squares** (contacts shown as dots then square too);
  contacts as pins, dots or crosshairs.
- **Worked areas**: grid squares solid, see-through or as outlines; other areas (countries,
  states, counties, zones) shaded lightly, medium or strongly.
- **Lines to contacts** (tick **Contact paths** under Layers → Contacts first): a great-circle line
  from your station (the QSO's MY_GRIDSQUARE, else home) to each contact (its LAT and LON,
  else its GRIDSQUARE at full precision, else its DXCC entity's centre), each pair once,
  in the colour of the marker at its end (the contact's pin, else its square, else its
  entity's dot). **Line** solid, dashed or dotted; **Width** thin, medium or thick;
  **Strength** faint, medium or solid. **Arch over the globe** (on at first) draws them on
  the globe as arches rising over it, higher the further they go and leaning to one side so
  they read as arches from above your station too, and over the horizon for contacts on the
  far side. They are for looks: the true path, and the beam heading, is the straight line
  you get with it off. The spotters' lines, and the path to the spot chosen, arch the same
  way (with Spots showing, the setting is there without Contact paths).
- **POTA parks**: **Parks with an outline**: **Badge and outline**, or **Outline only** (the
  outline and the park's label once it is big enough to see; zoomed further out, the badge
  again), only with outlines downloaded; see [Overlays](#overlays).
- **Spots** (while the Spots layer shows): **Spotters** hidden, faint grey, as markers, or
  as markers with their calls (which give way to every other label); **Lines** (with **Lines
  from the spotters** ticked in the sidebar's Spots card) in the spot's colour, faint in it, or
  faint grey (the spot under the pointer always shows its lines in its own colour); what the
  spot labels show under each call (**Labels show**): **Mode**, **Frequency**, **Time since
  spotted**, **Last heard** (the time, UTC) and **Signal report**; **Fade older spots** (on at
  first: spots older than 10 minutes fainter, down to half at the Spots filter's age); and
  **Show the spot rate** (the spots a minute, and the last five minutes' average, in the map's
  top right corner); **Spots kept** (no limit at first, or the newest 100,000, 50,000, 20,000 or 5,000: none
  older than 24 hours either way; a number spares memory on a busy day).
- **On the map**: **Reference layers** (strong, subtle or faint: how strongly the grid, the
  overlays' lines and names and the distance rings show, so your QSOs, parks and spots stand
  out from them; subtle at first); **Country flags** (on at first: a flag before each DXCC entity's name and station, see
  below); **Spotlight what's chosen** (while something is clicked,
  the rest of the map dims, the chosen marker, square, area, outline or box left clear; what
  you click gets a ring in your Mac's accent colour either way); the **Legend** (off, top
  right, bottom left, top left or bottom right; drag it to another corner), and its **Legend
  layout** (a column in its corner, or a band across the map's top or bottom edge); **Map text**
  (standard or large: labels, legend, tags and the information box); and **Distance rings from
  my grid**, 2,500 km apart for the whole world, closer as you zoom in, with bearings every 30°
  when the globe is centred on home.
- **Worked areas** also has **Hatch what isn't confirmed** (diagonal lines across the worked
  squares, countries and areas not yet confirmed, so confirmation shows without colour).
- **Sun**: **Day and night**, **Grey line** (the same as the sidebar's boxes), and **Sun at**
  now or at the selected QSO's time.
- **Satellites**: **Height over the globe**, **Representative** (at first: every one at three times its height), **True to scale** or **On the ground**.
- **Satellite tracks**: their **Length**, **Line**, **Width** and **Colour scheme** (by type, the highlight's, one for each satellite,
  or one colour for all).

**Day and night** shades the side of the Earth where the sun is down, deeper as it goes
further down (to astronomical twilight, 18° below the horizon, where it is 65% black), draws the line between day
and night, and marks the sun where it is overhead. **Grey line** tints a band of gold
along that line, strongest on it and fading out where the sun is 4° up or 4° down: a common time for
long-distance openings. Its edges are a convention, not a propagation prediction. **Sun at**
draws them for now, updated each minute, or for the time of the QSO you clicked. The sun's
place comes from NOAA's solar calculator equations (after Meeus), good to about a minute.

![Day and night at a QSO's time: the night side shaded, the grey line in gold, and the sun overhead in the Gulf of Guinea](images/map-day-night.png)

**Terrain**, a layer (Layers → Base map: tick it, then choose subtle or strong), shades the land's mountains and valleys from Natural Earth's 1:50m shaded relief
(public domain): slopes facing away from the light darker, those facing it lighter, flat ground left in the palette's colour, in every palette and
projection. It is about 5 km a pixel, so it fades out as you zoom in from 16× and is gone by
48×, where Map Detail and the 1:10m coasts take over.

![Terrain, strong, over the Alps](images/map-terrain.png)

**Country flags** puts the flag of each DXCC entity before its name in the list's
**Country** and **DXCC entity** columns and in the selected panel's title (for a spot, a
contact or an entity), as your Mac draws them (emoji). An entity has its own flag where ISO
gives it a code (Guam, Åland, the Faroes), else the flag of the country it belongs to
(Alaska, Sardinia, the Azores); England, Scotland and Wales have their own, Northern Ireland
the UK's; the UN and ITU headquarters the UN's; the Antarctic islands Antarctica's. The
Spratly Islands and Scarborough Reef (disputed), the Sovereign Military Order of Malta and
deleted entities have none. The flags are shown only: sorting and the list's search use the
names.

**Export PNG…** (in the Map's **More**, its frame's **⋯** in the Operating view, and **Interactive Map** in the ADIF Lint menu) saves
the map as it is shown, legend included, at twice the screen's size;
the panel slides down from the Map's own window, or ADIF Lint's when the Map is in it.

## Activations: POTA, WWFF and SOTA

**Activation Tracker...** counts activations with each program's rule.
Choose the program at the top; it is remembered.

![Activation Tracker: a POTA park-day with 10 QSOs, activated](images/activation-tracker.png)

- **POTA** ([rules](https://docs.pota.app/docs/rules.html), modified 2026-10-04): 10 QSOs
  from one park in one UTC day. A repeat of the same CALL, band, mode and park-to-park
  park doesn't count; records missing CALL, TIME_ON, BAND or MODE, or working your own
  call, are rejected. Parks come from MY_POTA_REF, or MY_SIG=POTA with MY_SIG_INFO.
- **WWFF** (WWFF Global Rules v5.10, 2025-09-03): 44 QSOs per reference, counted over all
  your activations of it; the same call on another band, mode or day counts again.
  References come from MY_WWFF_REF, or MY_SIG=WWFF with MY_SIG_INFO.
- **SOTA:** one QSO activates a summit, and four different stations score its points.
  This rule is taken from SOTA's published guides; check it at sota.org.uk. The QSOs
  column counts stations. Summits come from MY_SOTA_REF, or MY_SIG=SOTA with MY_SIG_INFO.

Records without STATION_CALLSIGN or OPERATOR count for the log's usual station. The
headline shows today's activation ("US-7929 today: 7 QSOs, 3 more to activate") and
updates as you log. **Export Logs…** opens the export for that program.

The **Export Activation Logs** window (**Export... → Activation logs (POTA, WWFF, SOTA)**, or
**Export Logs…** in the tracker) writes one file per park (reference, summit) and UTC day.
Each file is listed with its QSO count and notes (too few QSOs, duplicates the program
will drop) before anything is saved; untick any you don't want. An existing file is replaced
only when you press Save a second time. Records without STATION_CALLSIGN or OPERATOR get the callsign you
enter, and a `/` in a callsign becomes `_` in the file name.

- **POTA**, named as POTA asks for emailed logs
  ([submitting logs](https://docs.pota.app/docs/activator_reference/submitting_logs.html)):
  `KW9D@US-7929-20261006.adi`, with the state added for a park spanning several
  (`W8MSC@US-4239-20181231-US-MI.adi`). A two-fer gives one file per park, each with
  MY_SIG=POTA and that park in MY_SIG_INFO, since POTA wants a separate log per park.
- **WWFF:** `KW9D @ KFF-1234 20261006.adi`, the name WWFF asks for
  ([confirming and sending a log](https://wwff.co/rules-faq/confirming-and-sending-log/),
  checked 2026-10-09): a `/` in the call becomes `-` (`KW9D-P`), and an activation over
  consecutive UTC days is one file named for its first day. MY_WWFF_REF is set. Send them
  to your national WWFF log manager.
- **SOTA:** `KW9D_W7A-AE-001_20261006.adi`, with MY_SOTA_REF set. SOTA has no file-name
  rule; this name is ADIF Lint's own.

## Editing the whole log

Bulk Edit and Time Shift (**Shift QSO Times...**) work on all records, the records in the editor
selection, or the rows selected in the Log Table. **Only where** narrows them by one field: it **is**,
**contains**, **starts with**, **ends with**, **is one of** (`K1AB, W3EF`), **matches
pattern** (the whole value; `*` any run, `?` one character: `*/P`), **matches regular
expression** (found anywhere; anchor with `^` and `$`), **is less than**, **is greater
than**, **is between** (`20261001, 20261031`, both ends included), **is missing** or **is
present**. Text ignores case; less, greater and between compare numbers and dates by value
(an HHMM time as HHMM00). Tick **not** for the records that don't match; a record without
the field never matches a comparison, so **not** includes it. **Preview** lists every change
(untick any) and says whether the log would have more errors afterwards; nothing changes
until **Apply Changes**. If the log changes after the preview, nothing is written from it:
the window asks you to preview again first.

![Bulk Edit setting MY_STATE in every record, with the preview listing each change](images/bulk-edit.png)

- **Bulk Edit...** sets, replaces text in, changes the case of, removes or renames a field.
  **Field** takes several fields separated by commas (`NAME, QTH, MY_CITY`), except for a
  rename. **Change case** writes UPPER CASE, lower case or Title Case; Title Case is for
  names and places (`O'BRIEN-SMITH` → `O'Brien-Smith`, `MCDONALD` → `McDonald`, `III`
  kept) and leaves words with digits (`3RD`, `W1AW`) alone. A rename that would
  duplicate a field in a record skips that record. **Fill DISTANCE from grid squares**
  writes DISTANCE (km, great circle between the centres of MY_GRIDSQUARE and GRIDSQUARE)
  where both grids are known and the record has no DISTANCE.
- **Shift QSO Times...** opens the **Time Shift** window, which moves QSO_DATE and
  TIME_ON (and QSO_DATE_OFF and TIME_OFF):
  - **From local time to UTC**, for a log written in local time (ADIF times are UTC), or
    **From UTC to local time** to undo that. The zone is a name such as America/Chicago
    (your Mac's zone at first, then the last one used), and each QSO gets the offset in
    force on its own date, daylight saving included, from macOS's time zone database. A
    local time the clocks skipped or repeated is listed by record and left alone, since its
    UTC time is unknown or ambiguous.
  - **By a fixed amount** of days, hours and minutes, for a clock that was wrong.
  - Dates follow across midnight, month and year ends, and times keep HHMM or HHMMSS.
- **Sort & Organize...**: see [below](#sort-and-organize). Its **Date and Time** button
  sets the usual order (QSO_DATE, then TIME_ON) in one click.
- **Remove Duplicates...** finds QSOs logged more than once: the same CALL, band and mode
  starting within 2 minutes (adjustable), and no different STATION_CALLSIGN, MY_SIG_INFO,
  SIG_INFO or POTA reference, so park-to-park lines repeated for each park of a two-fer
  stay. It keeps the record with the most fields and can copy fields only the removed one
  had. Untick any set before removing.
- **Compare and Merge Logs...** compares this log with another file QSO by QSO (an ADIF or
  ADX file, or a Cabrillo log): the same call, band and mode starting within 2 minutes, with
  no different station or park, is the same QSO; a QSO of that log without a mode (a
  Cabrillo log's DG line) is the same as one here like it in every other way. **Show** lists the differences (the default), the QSOs only in that log or only
  in this one, those in both that differ, the same ones, or everything. The difference
  column reads `FIELD here | there` (`—` where a record lacks the field); values that differ
  only in case, a time written `1200` or `120000`, or a number's digits (`14.074` and
  `14.074000`) count as the same. Double-click a row to read all its differences and go to
  the record. Ticked QSOs only in that log are added (in this log's layout, with lengths
  counted this log's way); for ticked QSOs in both, the fields this log lacks are copied,
  and with **Also replace values that differ** the ones it has differently too. **Apply**
  does it in one undo step and sorts by date and time if you like; a QSO already uploaded
  to QRZ.com, Club Log, HRDLog.net or HamQTH is marked modified when its data changes. It
  warns about USERDEF fields this log's header lacks. If that log changes on disk after the
  list is made, Apply writes nothing and reads it again.

![Compare and Merge Logs: QSOs only in one log, and a QSO in both whose fields differ](images/compare.png)

### Sort and Organize

**Sort & Organize...** opens the Sort and Organize window. It rewrites the order of the log,
not its data: every data specifier is copied byte for byte. Tick one or both parts, then **Apply** (one undo step). Your
choices are remembered.

- **Sort the records by** up to three fields, each **Ascending** or **Descending**: for
  example BAND, then CALL, then QSO_DATE. Bands sort by frequency (160m before 20m), dates
  and times in time order (HHMM and HHMMSS together), numbers by value, and other text
  with digit runs by value and case ignored (`K2AB` before `K10AB`). A record without a
  value for a field goes after the ones with one, either way; records that tie keep their
  order. A comment between records moves with the record after it.
- **Put the fields of every record in this order**: the list shows the fields the log
  uses and how many records use each. Select one and **Move Up** or **Move Down**; **Log
  Table Order** starts again from the Log Table's column order. Each record gets the
  fields it has in this order, the others after them; the whitespace between fields stays
  where it was, so the layout (one record or one field per line) is kept. The header is
  not changed, and a record with a wrong length, or with text between its fields, is left as
  it is and counted.
- Neither part changes QSO data, so uploaded QSOs don't become M.

## Importing and exporting

**Open Log...** and **Save Log As...** (ADIF Lint menu, Organize & Manage Logs) are for log files:
Open lists the formats loggers use (ADIF `.adi` and `.adif`, ADX, Cabrillo `.cbr` and `.log`, EDI,
CSV) and opens the files you choose in Nextpad++; Save writes the open log as ADIF, `.adi` unless
you choose `.adif` or `.adx`. Nextpad++'s own **File → Open** and **Save As** can't be told about
log files: its plugin interface has no way to set their file types.

**Import...** and **Export...** each open the window you used last, with a pop-up menu at the
top for what to import or export.

- **Import... → CSV file** adds the rows of a CSV file (comma, semicolon or tab separated, the
  first row naming the columns), then sorts by date and time if you like. The window lists
  every row and the column mapping before anything is added.
  - Columns named as ADIF fields are used as they are; common names are mapped too
    (Callsign, Date, UTC, Frequency, "Freq (kHz)", RST Sent, RST Rcvd, Grid, Park, Summit,
    Notes, Power…).
  - Dates must be year first (2026-10-06, 2026/10/06 or 20261006), since 06/10 could be
    either month; times may be 22:30, 2230 or 22:30:15; a frequency in kHz becomes MHz;
    the apostrophe Export CSV puts before a formula is taken off.
- **Import... → WSJT-X log file** opens Compare and Merge Logs on WSJT-X's own log
  (`~/Library/Application Support/WSJT-X/wsjtx_log.adi`), to add the QSOs this log doesn't
  have. Sync Activity adds new ones as you log them.
- **Export... → CSV** shows the log as it will be saved (its first 200 records), then
  **Save CSV…** writes it (RFC 4180, a column per field used). The Log Table's own Export CSV
  saves its rows and columns instead. A value a
  spreadsheet would run as a formula (`=…`, `@…`) gets a leading apostrophe; numbers like
  `-10` are left alone.
- **Export... → Activation logs (POTA, WWFF, SOTA)**: see [Activations](#activations-pota-wwff-and-sota).
- **Export... → QSL labels (PDF)** prints a label for each station whose card is to be sent
  (QSL_SENT R, requested, or Q, queued), or for the records in the editor selection: the
  call (and QSL_VIA), each QSO's date, UTC time, band, mode and report, and a closing such
  as "TNX QSO 73 de KW9D". Choose the sheet (Avery 5160, 5163 or L7163) and, for a sheet
  already started, the first free label. **Save PDF…** saves the labels and opens them in
  Preview: print at 100%, and try a page on plain paper held against a sheet first (the
  5163 and L7163 margins are worked out from the sheet size). **Mark as Sent** then sets
  QSL_SENT Y and today's QSLSDATE (one undo step).
- **Export... → Cabrillo** writes a Cabrillo 3.0 contest log
  ([WWROF specification](https://wwrof.org/cabrillo/)): the header from the contest,
  callsign, category, grid and location you enter, and a QSO line per record with the
  frequency in kHz (or the band for 50 MHz and up), mode CW, PH, FM, RY or DG, date, time,
  and the reports and exchange from STX_STRING or STX and SRX_STRING or SRX. A line missing
  an exchange shows `-`, and the window says how many do. Check the contest's own template
  before submitting.

## Importing from LoTW, QRZ.com Logbook and eQSL

**Import... → LoTW, QRZ.com Logbook, eQSL, eQSL.info or DxQSO** download the QSOs a site holds for you
and compare them with the open log. Choose **QSOs on the log's dates** (all of them for an
empty log) or **All your QSOs**, press **Download**, and review the list. Nothing changes
until **Apply Changes**, which is one undo step.

The **Account** line names the account the download signs in as: the site's account that is
switched on and has its password or key in Settings (for LoTW, the one for Your Station's
callsign). **Settings…** opens it. With none, Download fetches nothing and says to add one.

![Import from QRZ.com Logbook: one QSO to add and one record to update with its confirmation](images/import-qrz.png)

- **add**: a QSO the log doesn't have. It becomes a new record in the log's layout, and the
  log is then sorted by date and time if you like.
- **update**: a QSO the log has. The record gains the site's status and confirmation and
  the details that come with it: only fields it lacks, except that a confirmation upgrades
  a status that says it hasn't happened (LOTW_QSL_RCVD or EQSL_QSL_RCVD N, R, Q or I
  becomes Y; APP_QRZLOG_STATUS becomes C).
- **in log**: nothing to add. These rows are listed when you tick **Also list QSOs already
  in the log**.
- **can't add**: a downloaded QSO with no CALL, no valid date and time, no BAND or FREQ, or no
  MODE. The row says which.
- Downloaded QSOs are matched the way LoTW matches QSLs: the same call and band, start
  times within 30 minutes, and the same mode or mode group (CW, phone, data). Each
  downloaded QSO matches at most one record: the same mode first, then the closest time.
- A record whose QSO data changes (for example, a state that comes with a confirmation)
  and was already uploaded gets QRZ.com, Club Log, HRDLog.net and HamQTH status M, as with
  any edit.

What each site gives:

- **LoTW** (your LoTW website login): every QSO you uploaded, confirmed or not
  ([LoTW query interface](https://lotw.arrl.org/lotw-help/developer-query-qsos-qsls/)). A new
  record gets the call, date, time, band, frequency, mode, propagation mode and satellite,
  STATION_CALLSIGN and your MY_ details as you uploaded them, LOTW_QSL_SENT=Y with the date
  LoTW received the QSO, and, when it is confirmed, LOTW_QSL_RCVD=Y, LOTW_QSLRDATE and the
  other station's DXCC, country, continent, zones, IOTA, grid, state and county. A matched
  record gains the same status, confirmation and details.
- **QRZ.com Logbook** (your logbook API key; QRZ.com requires an XML subscription or higher
  to download): every record in your logbook, or those on the log's dates, 250 at a time
  ([QRZ Logbook API](https://www.qrz.com/docs/logbook/QRZLogbookAPI.html)). A new record is
  the ADIF you uploaded, without QRZ.com's own APP_QRZLOG fields, with
  QRZCOM_QSO_UPLOAD_STATUS=Y. A matched record gains QRZCOM_QSO_UPLOAD_STATUS=Y and, when
  QRZ.com shows it confirmed, APP_QRZLOG_STATUS=C, APP_QRZLOG_QSLDATE,
  QRZCOM_QSO_DOWNLOAD_STATUS=Y and today's date.
- **eQSL** (your eQSL login): eQSL documents only its InBox for programs, the eQSLs other
  stations sent you, written from their side
  ([DownloadInBox](https://www.eqsl.cc/qslcard/DownloadInBox.txt)). A matched record gains
  EQSL_QSL_RCVD=Y, EQSL_QSLRDATE and the grid the other station sent. A QSO your log lacks
  is offered with the call, date, time, band, mode, propagation mode, the report you
  received (their RST_SENT) and the confirmation, but not ticked: eQSL warns that the InBox
  is not your log, so check such a QSO before adding it.
- **eQSL.info** and **DxQSO**: your own log there (see [Uploading and confirmations](#uploading-and-confirmations)).
  A new record is the QSO as the site exports it, without its own APP_ fields; a matched one is
  marked as on the site. Neither documents which confirmations its export carries, so none is read.
  DxQSO documents no QSO-date filter: ADIF Lint downloads your whole DxQSO log, a page at a time,
  and keeps the log's dates when that is what you chose.
- There is no Import from Club Log yet. Club Log's REST API can export a log as ADIF
  (`POST /logs/{call}/adif-export`), but ADIF Lint doesn't use it in this version.

## Uploading and confirmations

**Uploads & Confirmations...** shows each service for the open log: whether it has an
account to use (**saved** when one is switched on in Settings with its key or password), the QSOs to upload (and how many changed since an upload), uploaded, that
can't be sent, and confirmed (LOTW_QSL_RCVD or EQSL_QSL_RCVD Y or V, or QRZ.com Logbook's
confirmed status as Import writes it), the newest upload date in the log, and when you last
downloaded from it. Select a service, then **Upload…** (or double-click it) or
**Download…**, which opens its Import window; **Settings…** opens its account. LoTW, QRZ.com
Logbook and eQSL have confirmations to download; eQSL.info and DxQSO have your QSOs.

![Uploads & Confirmations: QRZ.com Logbook, LoTW, Club Log and eQSL with their accounts, QSOs to upload, uploaded, confirmed and the last upload and download](images/uploads-confirmations.png)

The upload windows (QRZ.com Logbook, LoTW (TQSL), Club Log, eQSL, World Radio League,
HRDLog.net, HamQTH, eQSL.info, ClubsOTA, Wavelog, DxQSO, QRZCQ) list the QSOs not yet sent, by the ADIF status field, with the ones that can't be sent (no MODE…)
in red. **Nothing is sent until you press Upload.** Each QSO's result is shown, and the
accepted ones get the status field Y and today's date: QRZCOM_QSO_UPLOAD_STATUS and _DATE,
LOTW_QSL_SENT and LOTW_QSLSDATE, CLUBLOG_QSO_UPLOAD_STATUS and _DATE, EQSL_QSL_SENT and
EQSL_QSLSDATE, HRDLOG_QSO_UPLOAD_STATUS and _DATE, HAMQTH_QSO_UPLOAD_STATUS and _DATE. ADIF has no fields for World Radio League, so ADIF Lint writes its own:
APP_ADIFLINT_WRL_QSO_UPLOAD_STATUS and APP_ADIFLINT_WRL_QSO_UPLOAD_DATE (N there means "do
not upload", as for the others), and likewise APP_ADIFLINT_EQSLINFO_, APP_ADIFLINT_CLUBSOTA_, APP_ADIFLINT_WAVELOG_,
APP_ADIFLINT_DXQSO_ and APP_ADIFLINT_QRZCQ_QSO_UPLOAD_STATUS and _DATE.

Each window's **Account** line names the account the QSOs go as: the service's account that is
switched on and has its key or password in Settings → Accounts. **Settings…** opens it. With
none, nothing is sent and the window says so. (LoTW goes through TQSL and its Station Location,
below.)

- If the log changed since the list was made, **Upload** sends nothing: the list is made again,
  your ticks kept, for you to check.
- **Refresh** makes the list again; it is off while an upload runs. **Stop** stops a run.
  Closing the window doesn't: the run ends as it would, and the window shows how it ended when
  you open it again.
- A QSO that changed, or wasn't in the active log, when its reply came isn't marked, and the
  result names it. So are the QSOs the service took when the log is read-only. Mark them by
  hand, or send them again: a service answers that it has the QSO, and it is marked then.

- **eQSL.info** (not eQSL.cc) takes the QSOs in imports of 100 and skips the ones it has. It
  counts what it imported, skipped and found invalid without naming them, so the QSOs of an
  import with an invalid one aren't marked. Its key needs `qso:write`. **Import from
  eQSL.info** downloads your QSOs there (`qso:read`): the ones this log lacks are added, the
  others marked as on eQSL.info. It has no confirmations ADIF Lint reads.
- **ClubsOTA** lists only the QSOs from parks you activated (MY_POTA_REF, else MY_SIG_INFO)
  and sends each park's QSOs as that park's log; a two-fer QSO goes in each park's log, as POTA
  asks (ClubsOTA doesn't say how it takes them). clubsota.app lets you withdraw or replace a log
  for 30 days, then locks it: the status line says when. Its token needs `logs:write`.
- **Wavelog** asks your Wavelog for its station locations; choose the one the QSOs go to (the
  one you chose last, else its active one). A run sends to the location chosen when it starts.
  QSOs go one at a time, and one Wavelog already has counts as sent. The
  key must be read-write. Wavelog doesn't then upload them to QRZ.com or look them up itself.
- **DxQSO** takes the QSOs in files of up to 500 (it takes 2,000) and says of each whether it
  added it, updated the copy it had, or rejected it; each is marked by what DxQSO said of it
  ([DxQSO developers](https://dxqso.org/developers), read 2026-11-07). It needs your station
  token and the vendor token DxQSO gives the program (both in Settings → Accounts), and may pass
  the QSOs on to LoTW and QRZ.com Logbook as your DxQSO settings say. **Import from DxQSO**
  downloads your DxQSO log.
- **QRZCQ** takes the ticked QSOs as one file, through an upload its developer page calls
  *alpha*, "use at your own risk" ([QRZCQ developers](https://www.qrzcq.com/page/developers),
  read 2026-11-07): QRZCQ queues the file and doesn't say what it took, QSO by QSO, so the QSOs
  sent are marked as sent; check your QRZCQ logbook. It asks for no more than one upload a
  minute, and the window waits. It needs your callsign and the key QRZCQ gives for its log
  upload (the **QRZCQ Logbook** account; QRZCQ doesn't document where an account finds it). **Copy ADIF** copies exactly what would be sent, and QSOs you untick stay
unticked while you edit the log.

![Upload to QRZ.com Logbook: the QSOs to send, one that can't be sent in red, nothing sent until Upload](images/upload-qrz.png)

- **ADIF statuses:** a QRZ.com, Club Log, HRDLog or HamQTH status of N means "do not upload"
  and is skipped; M (modified since upload) is sent again; a QSL status of I is skipped.
- **Changing an uploaded QSO:** its QRZCOM_, CLUBLOG_, HRDLOG_ and HAMQTH_QSO_UPLOAD_STATUS
  of Y become M, as ADIF prescribes, so the next upload sends the change (to QRZ.com with
  OPTION=REPLACE, to HRDLog as an update, to HamQTH as a replacement; one either doesn't have
  is sent as new). Bulk Edit, Time Shift, Enrich, Import, Remove Duplicates, Compare and Merge
  Logs and the Log Table do this in the same undo step; typing, autocomplete and the Record Panel do it once the log
  reads cleanly again, as its own undo step. Changes to QSL and upload fields themselves
  don't count.
- **QRZ.com Logbook:** one INSERT per QSO with the API key of the account for the QSO's
  station callsign: the one its station profile names, else the one with that **Log
  callsign**, else the first one switched on
  ([QRZ Logbook API](https://www.qrz.com/docs/logbook/QRZLogbookAPI.html); INSERT is a
  single-record operation and the API has no batch upload), three at a time. A QSO the
  logbook already has counts as sent; a key error stops the run.
- **LoTW:** runs TQSL (`/Applications/TrustedQSL/tqsl.app`, or choose it) as
  `tqsl -x -d -u -a compliant -l "<Station Location>" file`, which signs with that Station
  Location's certificate and uploads. With a **Certificate** chosen it adds `-c <call>`, so
  TQSL signs with that callsign's certificate for the location's DXCC entity in place of
  the location's own callsign (TQSL 2.1 and later; TQSL ends with exit code 4 when it has no
  valid certificate for that call and entity). The certificate's passphrase saved with
  the profile's **TQSL Certificate** (Settings → Station & Profiles), else the one TQSL password an earlier version of ADIF Lint saved, is
  passed with `-p`; if it is wrong, TQSL asks for it in a window of its own (TQSL source,
  `apps/tqsl.cpp`, read 2026-11-02), so test it there first. Only exit code 0 marks records: for 8 or 9 TQSL doesn't say which QSOs it
  skipped, so nothing is marked and its report is shown. TQSL is stopped if it hasn't
  finished in 10 minutes. **Stop** stops TQSL; nothing is marked then, as TQSL doesn't say
  which QSOs it sent before it ended.
- **LoTW pre-flight:** the **Station Location** box lists the locations in TQSL's
  `station_data` (in `~/.tqsl`, TQSL's folder on a Mac, or `$TQSLDIR`). The TQSL Location and
  TQSL Certificate of the station profile chosen in the QSO panel are filled in, else the
  ones last used. The **Certificate** box lists
  the callsigns of the certificates in TQSL's `certs/user` file (its certificates only; a
  private key in `keys/` is read only to test a passphrase, above) and those the locations name; a call TQSL holds no
  certificate for is pointed out. Each QSO's station fields are compared with the location
  the way TQSL compares them, and TQSL refuses one that disagrees: the call (STATION_CALLSIGN,
  else OPERATOR, against the certificate's call when one is chosen), MY_DXCC, MY_GRIDSQUARE (a 4-character grid matches a
  longer one that starts with it), MY_STATE and MY_CNTY for the entities TQSL knows them
  for (US, Canada, Russia, China, Australia, Japan, Finland), and the zones. Those QSOs are
  listed as can't send, with the field that disagrees and another location they match, so
  you can upload them with that one. A field the location or the QSO leaves empty never
  counts. (TQSL source, read 2026-10-10; a value written as TQSL's label rather than its
  code, such as a state's full name, is flagged though TQSL would take it.)
- **Club Log:** its REST API ([Club Log knowledge base](https://clublog.org/support/knowledgebase/rest-api/),
  updated 2026-10-30, read 2026-11-08), with your token (Club Log: Settings → API; it starts
  `cl_`). The QSOs go up to 100 at a time (`POST /qso/batch`), a second apart, each under the
  callsign you choose in the window, which must be one on your Club Log account. Each QSO is
  marked from Club Log's own answer for it: added, updated, or one it already had counts as
  sent, and a rejected one shows Club Log's reason. A token made in Club Log's Test mode
  checks the QSOs without storing them, so nothing is marked. Your Club Log account may make
  60 requests a minute and 1,000 a day, shared by all your programs: when Club Log asks for a
  short wait, ADIF Lint waits and goes on, and otherwise it stops and says when to try again.
  A refused token or callsign stops the run, since Club Log bans programs that repeat failed
  requests.
- **World Radio League:** one ADIF import of the ticked QSOs, in WRL's three steps
  ([WRL API](https://worldradioleague.com/developer), 1.1.0, read 2026-10-25): start an import
  with your API key (`POST /v1/imports`, PROGRAMID "ADIF Lint"), send the file to the upload
  address it gives (without the key; up to 10 MB), then ask how it goes every few seconds
  until it's done. The QSOs go to your default WRL logbook; **Test Sign-In** in Settings says
  which, what your membership allows and how many QSOs a day it imports. QSOs WRL already has
  count as uploaded. WRL reports counts, not which QSO failed, so the records are marked only
  when every one is in; otherwise its Activity Log shows the details. One import runs at a time
  per account; **Stop** stops watching, not the import.
- **HRDLog.net:** one QSO per request to `robot.hrdlog.net/NewEntry.aspx` with your callsign
  and the upload code HRDLog emailed you when you registered (not your password), as HRDLog's
  own client library sends it (IW1QLH's HRDLOG-net-library, read 2026-10-26; hrdlog.net
  publishes no other description). A QSO HRDLog already has counts as sent; an unknown
  callsign or code stops the run.
- **HamQTH:** one QSO per request through HamQTH's API v2
  ([HamQTH developers](https://www.hamqth.com/developers.php), read 2026-10-26), signed in
  with the callsign and password of the HamQTH account (the sign-in is kept for its hour).
  HamQTH stores the QSO's main fields: call, date, time, band, frequency, mode, reports, name,
  QTH, grid, zones, DXCC, state, county, IOTA, power and the QSL fields. A QSO whose
  STATION_CALLSIGN isn't your HamQTH callsign goes to that callsign's log, which HamQTH
  accepts only if you manage it. A QSO HamQTH already has counts as sent.
- **eQSL:** one QSO per request to ImportADIF
  ([eQSL interface](https://www.eqsl.cc/qslcard/ImportADIF.txt)), with an optional QTH
  Nickname for users with several accounts. A QSO eQSL already has counts as sent; a
  sign-in error stops the run.

## Awards

**Awards...** (QSL & Integrations) shows the award badges of the services that report them, one
section a site, each badge with what it takes and where you stand: **earned** (and when, with
its certificate when one was issued), how far you are (when the site says), or **not yet**.
The **Site** and **Show** pop-up menus show one site or all of them, and every award, only the
earned ones, or only the ones still to earn. Hover over a badge for its rules. Nothing is fetched
until the window opens (and again when it opens ten minutes later) or you press **Refresh**;
**Settings…** opens the chosen site's account (Your Station for POTA), and **Open Awards Page**
opens the site's own page.

- **ClubsOTA**: its award list is public, so it shows without a token, every badge in the
  colour ClubsOTA gives it. The ones you have earned need a token with the `awards:read` and
  `profile:read` scopes ([ClubsOTA API](https://clubsota.app/api/docs), read 2026-11-07).
  These are ClubsOTA's own awards, an independent club programme, not Parks on the Air's.
  ClubsOTA doesn't document what its list of your awards holds, nor your progress toward the
  others, so a badge is only earned or not yet.
- **eQSL.info** (not eQSL.cc): its award catalogue and your progress need a key with
  `awards:read`; the certificates issued to you need `certificates:read` too ([eQSL.info
  API](https://www.eqsl.info/), read 2026-11-07). An award is earned when eQSL.info says it is
  complete. Its documentation lists the fields without examples, so how a site names an award
  in its progress is matched as best it can be.
- **LoTW**: ARRL's DXCC awards, from the credits ARRL has granted to your DXCC record. It needs
  the LoTW account of Your Station's log, and asks LoTW's DXCC credit query, the one LoTW
  documents for programs ([Querying LoTW for DXCC
  Credits](https://lotw.arrl.org/lotw-help/developer-query-dxcc-credits/), read 2026-11-07).
  Each badge counts the entities credited toward it, against what ARRL's rules ask ([DXCC
  rules](https://www.arrl.org/dxcc-rules), Section I, Rule 1, read 2026-11-07):
  - 100 entities for Mixed, Phone, CW, Digital, Satellite and each band from 160 m to 2 m;
  - for **5-Band DXCC**, 100 current entities on each of 80, 40, 20, 15 and 10 m (the badge
    shows the band with the fewest);
  - for the **Challenge**, 1,000 band-entities from 160 m to 6 m, leaving out 60 m.

  Deleted entities don't count toward 5-Band DXCC or the Challenge. ARRL issues a certificate
  when you apply, so a full badge means you have the credits for it, not that the certificate
  was sent. Honor Roll isn't shown: it means being among the top ten of the current entity
  count, and that number changes.
- **POTA**: the awards Parks on the Air lists on Your Station's public profile, with when each
  was granted and its endorsements. After them come the next Activator and Hunter tiers,
  worked out from the profile's park counts against POTA's tiers: Bronze 10, Silver 20, Gold
  30, Platinum 40, Diamond 50 and Sapphire 75 ([POTA
  achievements](https://docs.pota.app/docs/achievements.html), modified 2026-10-04). No sign-in
  is needed; only your callsign is sent. POTA documents no interface for programs. This is the
  profile pota.app's own pages read (`api.pota.app/profile/<call>`, seen 2026-11-07), so it may
  change without notice.
- **QRZ.com**: QRZ.com's four awards, counted from the open log:
  - World Continents: a QSO with each of six continents;
  - United States: all 50 states, with DC counting as Maryland;
  - Grid Squared: 100 grid squares;
  - DX World: 100 DXCC entities.

  Only QSOs QRZ.com confirmed count, as QRZ.com's rules say. These are the records marked
  APP_QRZLOG_STATUS C, which Import from QRZ.com Logbook writes. Where a QSO has no CONT or
  DXCC, the country data fills it in. QRZ.com has no interface for programs to read your
  awards, so this is an estimate, and the Awards tab of your QRZ.com page (Open Awards Page)
  decides. The count follows the log as you edit it or switch to another.
- **eQSL.cc**'s eAwards are shown only on its website (My Awards): eQSL.cc documents no way for
  programs to read them ([its programming page](https://www.eqsl.cc/QSLcard/Programming.cfm),
  read 2026-11-07). Nor do [HamAward](https://hamaward.cloud/) or
  [HAMLOG](https://hamlog.online/) (their pages, read 2026-11-07): their awards are on their
  websites.

None of these sites serves badge images, so ADIF Lint draws each one, in the manner of an award
patch:

- **The shape says what kind of award it is.** A shield is for a count of places (DXCC, states,
  zones, grids), an arch for an activity programme (parks, summits, islands, clubs), and a round
  medal for a tier.
- **The bezel's metal is the tier:** bronze, silver, gold, platinum, diamond or sapphire when the
  award's name says one, else gold.
- **The emblem shows what is counted:** a globe, a flag, a grid, trees with a mast, a summit, an
  island.
- **The award's short name sits across the top, and a ribbon says what it takes** or what sets it
  apart (100 ENTITIES, 20 M, SILVER).

An award you have is in full colour; one you don't is muted, with a lock. Each site's awards are
its own programme's: ClubsOTA's and eQSL.info's are not ARRL's, CQ's or Parks on the Air's. No
organisation's logo is drawn. The Map's Log History also counts your log toward DXCC, WAS,
WAZ and VUCC (its **Awards** card: see [The selected panel and the situation](#the-selected-panel-and-the-situation)).

## Enrich

**Enrich Log...**, from QRZ.com, HamQTH or Country Data (chosen in **Enrich from**), adds fields a record lacks: NAME, QTH,
STATE, CNTY, GRIDSQUARE, DXCC and COUNTRY, CQZ, ITUZ, IOTA, CONT and, optionally, LAT and
LON. **Find Data** looks the calls up, every proposed change is listed for review, and nothing
changes until you press **Apply Changes**. The **Account** line names the account the lookups
sign in as, the source's account that is switched on in Settings; with none, Find Data says to
add one. Confirmations from LoTW, QRZ.com Logbook and eQSL come in through
[Import](#importing-from-lotw-qrzcom-logbook-and-eqsl).

- **QRZ.com** (XML interface): grid, county and zones need a QRZ XML Logbook Data
  subscription; without one QRZ returns only a few fields, and the window says so.
  Coordinates QRZ only estimated from the entity or state are not used.
- **HamQTH:** a free account; its data is credited in the window.
- **Country Data:** offline, from the call's prefix: DXCC, COUNTRY, CQZ, ITUZ and CONT.
  Portable calls use the prefix part (`VE3/K1ABC` is Canada; `/P`, `/M`, `/QRP` and a
  call-area digit are ignored), and `/MM` and `/AM` get no entity.

Rules for every source:

- Only fields a record lacks are filled; existing values are never replaced. A field that
  is there but empty (`<STATE:0>`) is filled in place, not added a second time.
- Only calls with a record that lacks one of the chosen fields are looked up, so running
  Enrich again on an enriched log takes moments. Lookups run four at a time on one QRZ.com
  or HamQTH session (neither has a batch lookup), with the time left shown; after an error
  they go one at a time. Calls already looked up while Nextpad++ is open are not asked
  again, so after switching documents, Find Data again is quick.
- Values are written as ADIF codes: a state code ADIF retired becomes its replacement
  (QRZ.com still has Mexico's `NL`, now `NLE`), and Alaska's boroughs take ADIF's spelling
  (`AK,Matanuska-Susitna`). A value ADIF Lint would then report, judged with the record's
  other new values, is left out, and the status line says how many and why.
- COUNTRY comes from ADIF's own DXCC entity table ("UNITED STATES OF AMERICA"), so it
  matches LoTW and ADIF.
- Callbooks give a station's home data. For portable calls (`K1ABC/P`, `VE3/K1ABC`) and
  records with SIG_INFO, POTA_REF, SOTA_REF or WWFF_REF, where the station was elsewhere,
  only the name is added (untick the option to change that). Country data comes from the
  call itself, so it is always used.
- Accented names are transliterated to ASCII ("Jürg" → "Jurg"), since ADI is ASCII.
- If you edit a record after Find Data, its changes are skipped rather than applied to the
  wrong place.

## Settings

Settings is a window of its own: **Settings...** in the ADIF Lint menu, the Map's **Map Display…** (at its own
page), and every "add one in Settings" open it, at the section that needs you; otherwise it opens at the page you saw
last, after a restart too. Its title bar names the page shown, and the Window menu lists it as **ADIF Lint Settings**.
A sidebar, as in macOS System Settings, lists eleven pages under five headings, each page with its icon:

- **You:** **Station & Profiles** (with your callsign and grid under it).
- **Logging:** **Editor** and **Linting** (what the checks follow).
- **Connections:** **Accounts**, **Spot Sources**, **Applications** (the programs Sync Activity listens to) and
  **Sync** (where their QSOs go, and when: see [Sync](#sync)).
- **Data & Display:** **Reference Data** (country data, LoTW users, IOTA groups, POTA parks, park
  outlines and the offline map regions), **Database** (local logbooks, recorded spots and backups) and **Map
  Display** (how the Map looks: see [Map Display and export](#map-display-and-export)).
- **App:** **General** (Night Mode, Offline Mode, Slow Network Connection, Language and
  Keyboard Shortcuts).

Click a page, or move through them with the arrow keys or by typing a page's name, to see its
settings alone. The window is 720 points wide: it can be made wider or taller, never narrower, and
it has no minimise button. Each setting is a row: its name, a line under it where the name isn't enough, and its
control at the right. A switch is a row of its own; a card's switch is the first row inside it, named as the card,
and the card's pill says **Off** while it is off. A row that can't be used now is dimmed, and the line under its
name says why; a reason that several rows of a group share is said once, under the group (each row's tooltip says it
too). A card with a single row shows the row alone, without a heading over it (General's
Night Mode, Offline Mode, Slow Network Connection and Language). An **i** beside a name shows more about it when you
point at it, and stays open while the pointer is on what it shows; click it to keep it open. A group's buttons sit at
its right, and a question about something that can't be taken back (Database's **Delete…**, **Clear Recorded Spots**
and **Restore…**, and every **Remove** of something you made: an account, a DX cluster node, ClubsOTA, an
application, a pipeline, its log file or step, a station profile)
comes as a sheet on the window its button is in (Spot Configuration's, for its Removes there), naming what it is
about and what goes with it, its button in red: Return doesn't press it, and Escape cancels, in every language. A card that opens and closes has a disclosure triangle at its left: click it or the card's
heading. In a list you can reorder (Accounts, Spot Sources, Applications), drag a card by its heading; or, with the
keyboard on its heading (Tab reaches it with keyboard navigation on: System Settings › Keyboard), press
**Option-Up Arrow** or **Option-Down Arrow**, and Space, Return or the Right and Left Arrows open and close it;
Control-click the heading for **Move Up**, **Move Down**, **Move to Top** and **Move to Bottom** (greyed where the
card can't go). VoiceOver offers the same moves on the card and says its new place. In Reference Data each dataset is a row: its name, what it is for, a
status pill and one button. The pill says **Installed** for data that is there and ready to use,
**Downloading** only while a download runs, **Not installed** when it is missing and **Failed** when a
download didn't come, with the reason under the row; park outlines and map regions say how many you
have ("2 locations"). The button is **Download** or **Update**, **Stop** while map regions are checked or download, or
**Manage…** for the datasets kept in parts. Elsewhere a card's heading has the pill; for an account, **Saved**,
**Signed in** after a successful Test Sign-In, **Sign-in failed**, **Not saved**, **Not set** when no sign-in is
saved, or **Off** while its switch is off, with the detail on hover (**Checking…** for a moment the first time
Settings opens, while the Keychain is asked in the background). The search field, at the top of the sidebar, lists the
matching settings in the sidebar's place, each with its page and group under it (**Map Display ›
Sun**): choose one, or press Return for the first, to go to it; Down moves from the field into
the list, and Escape goes back. It finds account credentials and provider options too, each in its account's card;
accounts, station profiles, local logbooks, spot sources, applications and pipelines by name; and a page by another
name for it (**Preferences** finds General; **Profiles**, **Online Accounts**, **QSO Data**, **POTA** and **Map**
find the pages that hold them). VoiceOver says how many settings match. Clear the field to bring the sidebar back.
Online-service credentials are in **Accounts**. The first time ADIF Lint runs, it opens with a welcome in **Station &
Profiles**.

Spot Sources' list of sources and **Your Station** can each be a panel of their own while you operate (**Spot
Configuration** and **Your Station**): the button at the right of the section's heading (or **Panels → Show Spot
Configuration**, **Show Your Station**) moves the section into its own window, which can sit as a tab in the
Operating view (beside the spots, say). Settings then says "Shown in a panel of its own.", with **Show It**; close
the panel and the section is back in Settings. Each page's heading is set apart from its settings by a thin line.
**Spot Sources** lists each source as a card, as Accounts does: move it as above, switch it on or off
with its first row, and click its heading or disclosure triangle to open it to what it does, in
plain words, its settings and what it is doing now. In the Spot Configuration panel, dragging a card
past the panel's edge scrolls the panel. **Add…**, at the right of the list's heading in Settings (the panel has
none), adds a DX cluster node or ClubsOTA.

- **Your Station:** your callsign and grid, used where a log doesn't say: the QSO panel fills
  STATION_CALLSIGN and MY_GRIDSQUARE from them in a new log, distances are measured from the
  grid, and the activation and Cabrillo exports offer the callsign. Also the **Logs folder**
  Worked Before searches (**Choose…**), and the **Profile in use**: **Log's Own** (the station fields of the log's
  last QSO) or one of your profiles. The callsign and grid are kept as you leave each field (Return, Tab or a
  click elsewhere), with no Save button; a grid that isn't one is refused in red and left for you to
  correct.
- **Station Profiles** (on the same page, under Your Station): your station profiles, a card each (see
  [Station profiles and activations](#station-profiles-and-activations)), each with its LoTW
  signing (TQSL Station Location and certificate, the certificate's passphrase asked for when it
  has one, and kept in your Keychain) and the logbook accounts its QSOs use. A card's **Remove** asks first.
- **Accounts:** a card for each account you have set up. Its switch, the first row inside the card,
  turns the account on or off:
  off keeps the saved sign-in but stops lookups, imports and uploads with it. Each lookup, import and upload goes as
  the first account of its service that is on and has its sign-in saved (for QRZ.com Logbook and LoTW, the one for
  the log's callsign, or the one its station profile chooses), the account the upload and import windows name. With
  none, it says so and sends nothing. Open a card to
  change its username or password; **Save** keeps the changes and **Test Sign-In** checks them.
  **Add…** opens a sheet with a card for each service you can set up, grouped as Callsign
  Lookup, Logbooks, QSL Services, Activity Programs and Station Displays, each saying what it can do (Lookup, Upload,
  Download, Confirmations and the others below); type in its search field to narrow them. Choose one, enter its
  credentials, and **Add Account** waits for a successful **Test Sign-In** (a service with no sign-in test is
  **Saved**, its tooltip saying the first time ADIF Lint uses it checks the credentials). QRZ.com Logbook and LoTW
  take an account for each logbook, named by its callsign, so they are always offered. A new account goes to the end of
  the list.
  **Drag a card by its heading to set the order**: it lifts off the list and the others make room
  where it will drop (Control-click the heading to move it up, down, to the top or to the bottom instead).
  Look up uses the first callbook account (QRZ.com or HamQTH) that is on and saved, marked **Used for
  lookup**: drag another above it to change that. **Remove** is at the card's lower right. It asks first, naming the
  account: its saved sign-in is deleted from this Mac, and what ADIF Lint does with it (its pills) stops; for Look
  up's account, Look up moves on to the next callbook.
  Under each account's name, a pill for each thing ADIF Lint does with it: **Lookup**, **Upload**,
  **Download**, **Confirmations** (and **Awards**, **Spots**, **Spotting**, **Map** and **Signing** for
  services that offer them). A pill is green when it is in use (**Used for lookup**), orange when
  something it needs is missing (DxQSO needs both its vendor and station tokens; LoTW's Upload
  needs TQSL), and faint when the account is off. The mark after its name says the same without the colour: a
  check in a circle in use, a triangle when something is missing, a circle with a bar off, an empty
  circle ready to use; VoiceOver says it in words. Hover over one to see
  where ADIF Lint does it and what is missing.
- **Editor:** a switch each for checking while typing, syntax colouring, autocomplete and counting
  lengths in characters instead of bytes, and **Record Panel**, the record at the caret as a table
  beside the editor (see [Checking and repairing a log](#checking-and-repairing-a-log)).
- **Linting:** what the checks follow. **ADIF Version** holds **Check against**, the ADIF version
  the checks follow (see [ADIF versions](#adif-versions)), and newer versions (below). **ADX
  Files**, on by default, checks `.adx` (XML) files against the ADX schemas; off, they are left
  unchecked. **Check Log** holds **Check the log when a file opens** (off by default; on, Check Log opens for an
  ADI file the first time the file is opened). **Rules** links to **The rules ADIF Lint
  checks**, the list on the project's page (in your browser; not with Offline Mode on). With
  **Look for new ADIF versions each week (adif.org.uk)** on (it is at first; a switch), ADIF Lint reads adif.org.uk's latest release number once a
  week (and when you press **Check Now**, on its own row under the switch), never offline or on a slow connection. When a newer
  version is out, it downloads that release's files (its JSON export and its test QSOs), and,
  when the release is final ("Released"), adds its new fields, enumerations, values and bands to
  the checks as the newest version, then checks its test QSOs against it and says how they did.
  What a table can't say (a new data type, a field whose type changed) waits for a new ADIF Lint,
  and the line under **Check Now** says which; ADX files keep the newest ADX schemas ADIF Lint has. The release is
  kept in the plugin config folder (`ADIF/NNN/`), so later runs use it without the network.
- **Language:** the language of ADIF Lint's menu, windows and messages (see
  [Language](#language)).
- **Night Mode:** red on black, to keep your night vision (see [Night mode](#night-mode)).
- **Offline Mode:** its switch stops ADIF Lint's network requests (see
  [Offline mode](#offline-mode)).
- **Slow Network Connection:** for a slow or metered link (a phone's hotspot, a satellite link).
  Callbook lookups, uploads and Sync, imports you ask for, and the spot list from Spothole and
  ClubsOTA every five minutes go on; DX cluster connections and PSKReporter's reports, Map Detail
  and park-outline downloads, space weather and the LoTW user list's weekly update wait until you
  turn it off.
- **Keyboard Shortcuts:** a table of ADIF Lint's commands that have a shortcut. **Add…** gives
  one to another command: choose it, type the keys (Command, Control or Option with a key, or a
  function key alone), **Set**. **Change…** (or double-click) and **Remove** act on the one
  chosen. A shortcut another menu item already uses is refused, naming that item. A shortcut set
  in Nextpad++'s Shortcut Mapper (Edit → Shortcut Mapper…, Plugin commands tab) shows here too.
  Each shortcut you add, change or remove here is kept (in `ADIFLint.ini`, as `shortcut.<command>`) and put back on
  commands without one each time Nextpad++ starts.
- **Database:** ADIF Lint's own database on this Mac, one SQLite file (`ADIFLint.sqlite` in the plugin config
  folder):
  - **Local Logbooks**, a card each. **Add…** makes one, its card open to name it. A logbook keeps each QSO once (the
    same call, date, minute, band and mode). **Rename** keeps the name typed in its card; **Add the Open Log's QSOs**
    copies the open log into it; **Export as ADIF…** writes it as an ADIF file; **Delete…** asks first, in a sheet on
    the Settings window. Sync can keep QSOs in a local logbook as it does in a log file.
  - **Spots and Backups**:
    - **Recorded Spots**: its switch records the spots the Map's spot sources bring (each once, at most every 10
      seconds, while the Map shows spots); **Keep them** says for how long (a day to a year, or for ever; 30 days at
      first), and older ones go each hour. **Clear Recorded Spots** empties them: it asks first, saying how many there
      are.
    - **Backup & Restore**: **Back Up Now…** saves a copy of the whole database where you choose; **Restore…** (it asks
      first, in a sheet) puts a backup back, after saving the database as it is among the backups, so a restore can be
      undone; its switch backs up each day, keeping the newest seven in the `Backups` folder beside it; **Show in
      Finder** shows the database's file; **Check and Compact** checks the file and frees unused space. If
      Nextpad++ gives ADIF Lint no plugin config folder, there is no `Backups` folder: Restore then replaces nothing
      and says why, and the daily backup doesn't run.
- **Reference Data:** the downloaded data ADIF Lint checks and draws with, in three groups:
  **Lookups** (country data, LoTW users, IOTA groups), **Parks** (POTA parks, park outlines and
  **Show park outlines on the Map**) and **Map detail** (the offline map regions). An **i** beside each dataset's
  name says what it does and where it comes from. The datasets:
- **Country data:** the AD1C country file in use. **Update** downloads the newest Big CTY
  release from country-files.com into the plugin config folder.
- **LoTW users:** **Download** (then **Update**) fetches ARRL's list of LoTW users and their
  last upload (`lotw.arrl.org`, about 6 MB, updated weekly). The list is in use whenever it is
  downloaded: in the QSO panel's lookup line, the Spots panel's LoTW column and the Log Table's
  optional LoTW column. It is downloaded again when a week old. No terms of use for the list
  were found; it is only fetched when you press Download, or when a downloaded copy is a week old.
- **POTA parks:** **Download** fetches POTA's list of parks (`pota.app/all_parks_ext.csv`,
  about 9.5 MB: every park's reference, name, location and place) for the Map's POTA
  overlay; download again for new parks. It is only fetched when you press Download. ADIF
  Lint isn't affiliated with Parks on the Air.

  **Park outlines** downloads the parks' boundaries for one POTA location at a time: press
  **Manage…** on its row, choose the location (type or
  pick it, such as `US-IL`, `DE-HE` or `VK-NSW`; it starts at the location of the park
  nearest your grid; the line under the row says how many parks it has and what you have of it)
  and press **Download**. They are kept in the plugin config folder's `parks` folder. Each location you have is a card:
  **Installed** in its heading, how many of its parks have an
  outline ("2 of 3 parks have an outline (OSM 1, PAD-US 1)."), its **i** with the sources, its
  size and the day it was downloaded along the bottom in smaller type, and **Remove** at its lower
  right. Under them, a line sums them all up
  ("3 locations, 2.4 MB: 412 of 590 parks have an outline (70%)."). **Show park outlines on the
  Map**, the row under it, shows or hides the outlines on the Map; with it off, the cards are greyed out. Download a
  location again to update it; its card says **Downloading** while it runs. Three sources, each only when you press Download:
  - **OpenStreetMap**: areas tagged with the park's reference
    (`communication:amateur_radio:pota`), through the Overpass API. About 9,700 parks are
    tagged so far (2026-10-20): most of Australia's, about a third of Germany's, few
    elsewhere (about 700 of the US's 13,000). Overpass is a volunteer service that is often
    busy; when it says so, the other sources still come and the status line asks you to try
    again later for OpenStreetMap's.
  - **pota-map.info** (DK5UR's compilation of government park data) for Austria, Czechia,
    Denmark, Germany, Luxembourg and Switzerland: the location's own file.
  - **PAD-US** (the USGS Protected Areas Database of the United States, 4.1) for US parks.
    PAD-US knows parks by their official names, not POTA references, so a unit counts when
    its name holds the park's (or the park's holds the unit's), it lies within 5 km of POTA's
    place for the park, and, when the name says what it is ("State Park", "National
    Wildlife Refuge"), its designation agrees; land "south of" a park, or a local or private
    unit for a state or national park, doesn't count. In tests on 2026-10-20 this gave
    outlines to 70% of Illinois's parks and 80% of Missouri's; the rest stay badges or dots.

  An exact reference wins over a match by name, and OpenStreetMap's over pota-map.info's. A
  state takes from a few seconds to a minute or two, and a few hundred KB to a few MB.
- **Offline map regions** (Map detail): OpenStreetMap streets and buildings for the regions you download (see
  [Map Detail](#map-detail-streets-and-buildings)). **Manage…** shows **Region** and **Detail** (**Basic**,
  **Normal** or **Detailed**, the line above them saying what the level chosen holds); **Check Size** says what the
  download would take (it gives up after two minutes if the server doesn't answer), then **Download** fetches it, and
  **Stop**, on the row, stops either. Each region you have is a card: its outline, its detail, **Installed** in
  its heading, its size along the bottom, and **Remove** at the lower right. The row's **i** gives the credits and
  licence.
- **Spot Sources:** where the Map's Spots layer and the Spots panel get their spots, and where New
  QSO posts yours (see [Spots on the map](#spots-on-the-map) and [Spots](#spots)); nothing is fetched until you tick
  **All** on the Spots row of the Map's Layers card (the Map's Spots layer), or the Spots panel shows. Each card's pill
  says what it is doing: **Ready** (it starts when the Map shows spots or the Spots panel shows), **Connecting** or
  **Asking**, **Connected** or **Receiving**, **Not answering**, or **Off**.

  *How spotting works*, for those new to it. A spot says a station is on the air now: its call
  and frequency, posted by someone who heard it.
  - **DX cluster spots** are posted by operators to a DX cluster node, which passes each one on to
    every node it is linked to: "the spot will be forwarded to all other connected stations"
    ([DXSpider manual](https://www.dxcluster.org/usermanual_en-4.html), v1.51). So posting to one
    node reaches the network, and New QSO posts to one: the node marked **Used for spotting**, the
    first in the list that takes your spots (drag another above it to use that one).
  - **Skimmer spots** come from the [Reverse Beacon Network](https://www.reversebeacon.net/)
    (RBN): receivers that decode CW, RTTY and FT8 and spot every station calling CQ. They are
    decoded by machine (their spotter's call ends in `-#`, so **Leave out skimmer spots** can drop
    them), and there can be tens of thousands an hour ([DXSpider's RBN page](https://wiki.dxcluster.org/wiki/RBN.mojo),
    8 February 2025). The RBN's own servers "have no filtering features" and are meant for clusters
    to connect to, so turn skimmer spots on at a node instead (its `set/skimmer`; **Insert
    Command**). They show who hears your CQ, and where a band is open.
  - **Program spots** are activators at parks, summits and other places (POTA, WWFF, GMA...):
    Spothole and ClubsOTA gather them.
  - **Reception reports** (PSKReporter) are what digital-mode programs such as WSJT-X decoded,
    sent by themselves: who hears whom, not spots.
  - **Posting:** spot other stations, not yourself, on a DX cluster, and check a call before you
    trust a spot. Contests have their own rules: CQ WW's 2026 rules say "Self-spotting or asking to be
    spotted is not permitted", and skimmer spots are for assisted entries; New QSO doesn't spot
    during a contest. POTA asks activators to spot themselves, on its own site
    ([POTA rules](https://docs.pota.app/docs/rules.html)); ClubsOTA does the same for its programme.

  The sources:
  - **Spothole** (on at first; it can be switched off, not removed): spothole.app's spots every
    2 minutes, from POTA, WWFF, GMA and other programs, and the DX clusters it reads; SOTA left out.
    It never sends a login and never posts. Its card chooses what to ask it for: the programs'
    spots, plain DX spots, or both.
  - **DX cluster nodes** (none at first: **Add…** → **DX Cluster Node**, as many as you like,
    each its own connection and card). **Node** is the cluster's `host:port`. The list offers
    nodes from [NG3K's list](https://www.ng3k.com/Misc/cluster.html) (updated 31 July 2026: "a
    representative selection of normally reliable and consistent nodes", all logging in with a
    callsign) and [DXCluster.info's](https://www.dxcluster.info/telnet/index.php) (7 November
    2026), and nodes' own pages: G1FEF's and G6NHU's (UK, with the RBN), Spothole's own node, K1TTT, N2WQ, WB3FFV,
    W3LPL, W4MYA, K4ZR, W9PA, AE5E, NC7J, N6WS, VE4CDX, F5LEN, IZ3MEZ and G5GDX; each one's
    tooltip says its software and what its list says of it. Neither list says whether a node is
    up. **Name** is what the card calls it (the node's call when empty). **Login** is the callsign
    to log in with, your callsign from Your Station when empty. **Then send** takes commands to
    send after logging in, `;` between them; they are the node's own (see its `help`). **Insert
    Command** adds ones the node's software documents for choosing spots: CC Cluster's
    `set/skimmer`, `set/noskimmer`, `set/ft8`, `set/noft8`, `set/ft4` and `set/noft4` (from NG3K's
    list), DXSpider's `set/skimmer`, `unset/skimmer`, `accept/rbn`, `reject/rbn`, `enable/ftx`,
    `disable/ftx` and `set/dxgrid` (its [command reference](https://wiki.dxcluster.org/wiki/DXSpider_User_Command_Reference),
    edited 17 July 2025, and RBN page), and AR-Cluster's `set dx filter not skimmer` (as DXLab's
    wiki gives it). **New QSO may post my spots to this node** is on unless the node's page says
    posting needs a password or a registration (IZ3MEZ, G5GDX's node): ADIF Lint never logs in
    with a password, so such a node is for reading spots. Each node reconnects after 15 seconds,
    then 30, and so on up to 10 minutes, and stops if it asks for a password or refuses the login.
    A spot posted is **spotted** when the node echoes it back, **not spotted** when it refuses it,
    and **sent, not confirmed** when it says nothing within 10 seconds. The connections are plain
    telnet, unencrypted, as DX clusters are. **Save** keeps a card's changes; **Remove** asks
    first, then removes the node: its spots leave the Map, and its login and commands go with it.
  - **PSKReporter** (on at first; it can be switched off, not removed): reception reports of
    digital modes from `retrieve.pskreporter.info`, asked no more than every 5 minutes, as
    PSKReporter asks, and at most 1,000 at a time; then its live feed (`mqtt.pskreporter.info`) brings
    the new ones as they come. **Reports** chooses which:
    - **My callsign** (at first): the last hour's reports with the callsign on either
      side: your signal and the stations that heard it, and the stations your station
      heard, if your program uploads what it hears (in WSJT-X: Settings, Reporting, Enable
      PSK Reporter Spotting; WSJT-X User Guide 3.2.0, section 6.5). There are none unless
      you transmitted or uploaded in that hour; the status line then says so.
    - **Around my grid square**: the last half hour's reports with either station in your
      4-character square (Your Station's grid, else the log's most used MY_GRIDSQUARE): who
      the stations around you heard, and who heard them, so there is something to see when
      you are off the air. A square's half hour can be a thousand reports.
    - **My state** and **My ARRL section's region**: the reports with a station in that state, or in the states of
      the section's ARRL division. PSKReporter can't be asked by state, so ADIF Lint asks for the squares over it and
      keeps the reports inside it. **State or section** names it (`WI`; a section such as `EMA` or `STX`); empty,
      it is where Your Station's grid is.

    **Callsign** is the one to ask about: your own (Your Station) when empty, or another,
    such as a club station's or a portable call. **Your email** is optional: PSKReporter
    asks the programs that query it for a contact address (its `appcontact`), and ADIF Lint
    sends one only if you enter it. **Save** keeps the changes.
  - **ClubsOTA** (with its account, or added with **Add…**): its spots of park activations, every
    minute, without a token; its card chooses its own spots and the RBN's (at first) or its whole
    board, which adds POTA's (Spothole has those too). With its account, its switch also offers
    **Myself, on ClubsOTA** in New QSO's Spot when logging; **Account…** opens the account. Added without its
    account, its card has **Remove** (it asks first).
  - **HRDLog.net On Air** (with its account): not spots, but your frequency, mode and rig shown on
    hrdlog.net; its switch offers **My frequency, on HRDLog.net On Air** in Spot when logging. It
    has nothing to set; **Account…** opens the account.
- **IOTA groups** (in Reference Data): **Download** fetches IOTA's list of island groups (`iota-world.org`,
  about 290 KB) for the Map's IOTA overlay; download again to update it. The list is
  © RSGB and IOTA Ltd, who allow downloading it for personal non-commercial use, so it
  isn't included with ADIF Lint and is only fetched when you press Download.
- **Accounts**, a card for each service you have set up (**Add…** sets up the rest): QRZ.com
  and HamQTH (username and password, for Enrich and the QSO panel's lookup, and HamQTH's also
  for Upload to HamQTH); HRDLog.net (callsign and upload code); LoTW (your LoTW website login,
  for Import and Awards; Upload to LoTW signs with TQSL instead); QRZ.com Logbook (API key, one for each log); Club
  Log (a token: Club Log → Settings → API, shown once, starting `cl_`; one covers every callsign on your account); eQSL
  (username and password); World Radio League (API
  key: Integrations → Developer API → Generate API key); ClubsOTA (an API token, starting `cota_`, with the
  `profile:read`, `spots:write`, `logs:write` and, for Awards, `awards:read` scopes); eQSL.info, a different
  service from eQSL.cc (an API key, starting `eqsl_live_`, with `profile:read`, `qso:write` and `qso:read`, and for
  Awards `awards:read` and `certificates:read`); DxQSO (your
  station token, and a vendor token DxQSO issues to programs: request one from DxQSO support and add it
  as the **DxQSO vendor token** account); QRZCQ (username and password; sign-in only in this version); QRZCQ Logbook
  (your callsign and the key for QRZCQ's log upload, which can't be tested before an upload);
  OpenHamClock (the address of the copy you run, such as `http://localhost:3000`, and its
  write key if it has one); and Wavelog (the address of your Wavelog, without `/index.php`,
  and a read-write API key from its API page). A card that says **Sign-in only in this version of ADIF Lint** (QRZCQ's)
  can be set up and tested, but this version doesn't use it for uploads, downloads or lookups. ClubsOTA's
  site names no operator, and eQSL.info's policies (28 August 2026) say the company behind it is
  not yet established: each card's **i** says so. A TQSL certificate's passphrase is
  asked for when a profile chooses the certificate (**Station & Profiles**). Each card's
  **i** says what its credentials are and where to find them. **Save** stores them,
  **Test Sign-In** tries them where the service allows it (for QRZ.com it also shows the XML
  subscription end date; for World Radio League, your membership, daily import allowance and
  default logbook), and **Remove** deletes them (it asks first).

Where things are kept:

- **Credentials** only in your macOS Keychain, as items named "ADIF Lint: QRZ.com",
  "ADIF Lint: LoTW" and so on; never in a file. A saved password is never shown again.
- **Accounts** (which services are set up, their order and switches, never a credential) in
  `ADIFLint-integrations.json` beside `ADIFLint.ini`, a JSON file with a published schema
  (`data/integrations/accounts.schema.json`). Where an earlier version of ADIF Lint kept them in
  `ADIFLint.ini`, they move to the new file, once, the first time it is needed.
- **Settings** (menu toggles, the QSO panel's fields and lookup, folders, table columns and sort,
  the last time zone and program) in `ADIFLint.ini`, in Nextpad++'s plugin config folder
  (`~/Library/Application Support/Nextpad++/plugins/Config/`). Beside it: station profiles
  (`ADIFLint-profiles.adi`), Sync Activity's queue (`ADIFLint-queue.adi`), a downloaded
  country file (`ADIFLint-cty.csv`), the LoTW user list (`ADIFLint-lotw-users.csv`), POTA's
  park list (`ADIFLint-pota-parks.csv`), IOTA's group list (`ADIFLint-iota-groups.json`), the
  park outlines (`parks/`), the Map Detail regions (`maps/`), Operating Aids' scripts as you
  have changed them (`ADIFLint-scripts.adi`), a newer ADIF version once downloaded (`ADIF/`),
  and the local database (`ADIFLint.sqlite`) with its backups (`Backups/`). They survive
  plugin updates.
- **The installed country file**, the Map's 1:10m detail (`map-detail.bin`) and terrain
  (`relief.jpg`), and the language tables (`lang/`) beside the plugin, in
  `~/Library/Application Support/Nextpad++/plugins/ADIFLint/`.

The online services are reached over HTTPS, and PSKReporter's live feed over TLS. A DX
cluster's connection is plain telnet, as clusters offer it, and so is the link to the radio's
rigctld. OpenHamClock and Wavelog are reached at the address you give, `http://` or
`https://`. The QRZ.com sign-in is sent as a POST, so the password isn't in a URL. HamQTH's
and QRZCQ's sign-ins, LoTW's report API and eQSL's DownloadInBox take the login as
parameters of their HTTPS address, as those services document it.

### Offline mode

**Offline Mode** (**Settings → General → Offline Mode**, its switch; the Activation view's toolbar has it
too, as **Offline**) stops ADIF Lint's requests to online services, for off-grid
operating or to be sure nothing is sent:

- callbook lookups (the QSO panel, the Map, Enrich) and sign-in tests;
- the Spots panel, and the Map's spots (Spothole, the DX cluster and PSKReporter), space
  weather and aurora (NOAA SWPC); the satellites' orbits (CelesTrak), transmitters (SatNOGS DB) and
  reported status (AMSAT);
- the QSO panel's Spot when logging (its boxes are dimmed);
- uploads, TQSL included, and imports from the online services; Sync's uploads wait, and
  the Sync page says how many;
- the downloads in Settings → Reference Data (country data, LoTW users, POTA parks and their
  outlines, IOTA groups, map regions), the weekly LoTW users refresh and the weekly look for a
  newer ADIF version;
- web pages ADIF Lint would open in your browser (About's links, Linting's **The rules ADIF Lint checks**, pota.app's
  uploads and spot pages, an award site's page, the Map's Help and NOAA SWPC links).

Each says that Offline mode is on instead. About's links and the rules link say it in an
alert; Start Activation, Awards, the Map and the QSO panel's Spot say in their status line
what wasn't done or opened. Everything that works on your Mac's own files goes on as usual:
checking and editing logs, the QSO panel, the Map, the exports, and Sync Activity, which only
listens to your logging programs. The radio's connection to rigctld stays up as well, even
when rigctld runs on another computer, so the QSO panel still follows the radio. The setting
is kept until you turn it off.

### Night mode

**Night Mode** (**Settings → General → Night Mode**; the Activation view's toolbar has it too, as **Night**)
keeps your night vision: every window of
the application goes dark and red, ADIF Lint's (the Map, the QSO panel, Settings, the Log Table,
Spots, Sync Activity and the rest) and Nextpad++'s own editor windows and panels, and
any window opened while it is on, title bars and toolbars included; the Map takes its **Night (red)** palette. Map Display's
palette choice, and each Nextpad++ window's own look, come back when you turn it off. The setting
is kept.

Menus and the menu bar are drawn by macOS, outside any app. For the whole
screen, macOS has a red tint: **System Settings → Accessibility → Display → Color filters**,
with **Filter type** set to **Color Tint** and a red tint colour, and **Intensity** to taste.
**Option-Command-F5** (or three quick presses of Touch ID) opens the Accessibility Shortcuts
panel, where Color Filters can be turned on and off; choose what it offers in
**Accessibility → Shortcut**. Apple notes that Night Shift can turn colour filters off, so
leave Night Shift off at night. (Apple's guide:
[Change display colors on Mac](https://support.apple.com/guide/mac-help/change-display-colors-easier-onscreen-mchl11ddd4b3/mac),
read 2026-10-20.)

### Language

ADIF Lint speaks English, Korean (한국어), French (Français), German (Deutsch), Spanish
(Español) and Japanese (日本語): its menu, every window, and the messages, the problems
found in a log among them. **Settings → General → Language** chooses one. The first choice,
**Same as Nextpad++** (with Nextpad++'s language named in brackets), follows the language
Nextpad++ shows (Preferences), or English when it is one ADIF Lint doesn't have.

- These change at once: ADIF Lint's menus (Layout Options and Panels too), the
  toolbars and frame titles of ADIF Lint's window, each panel's window title (the Interactive
  Map's when it next reads the log), the problems marked in the log, and new messages. What is
  inside a window ADIF Lint has already shown (its buttons, labels and lists) keeps its language
  until Nextpad++ starts again.
- The translations were drafted by Claude, an AI, and are waiting for review by native
  speakers. Anything not translated shows in English.
- Some things stay in English in every language: this guide, the ADIF specification's
  field descriptions (shown in the QSO panel's field list and tips), place names on the Map,
  and what goes into files (headers of exported logs, Cabrillo).
- Each language is a file, `lang/<code>.json` beside the plugin (`data/lang/` in the
  source), keyed by the English text. To correct a translation, change its value there;
  [CONTRIBUTING](../CONTRIBUTING.md#translations) explains how to check the result.

## Command line

`adiflint` runs the same checks without the editor:

```bash
build/adiflint examples/try-me.adi
```

Output is `file:line:column: severity: message [code]`. The exit status is 1 when there
are errors, 2 when an option is wrong, a file can't be read or written, or a tool can't run
on the file, and 0 otherwise. The code (`mode-is-submode`, `date-format`, `freq-band`…) names the kind
of problem, for scripts.

An ADX file (`.adx`, or any file that starts as XML) is checked against its version's
schemas and ADIF Lint's rules; the summary counts them apart ("ADIF 3.1.8 schemas: 0
error(s)… ADIF Lint: 2 error(s)…"), and the schema's findings have codes that are `xml` or
start with `adx-` or `schema` (`schema-export`, for one). The options that write a file work on ADI files only.

| Option | Does |
|---|---|
| `--fix OUT` | Write a copy with corrected lengths |
| `--fix-all OUT` | Write a copy with corrected lengths and every known repair (Check Log's); exit 1 if errors are left |
| `--reformat records\|fields OUT` | Write a copy with one record (or field) per line |
| `--adif VERSION` | Check against an older ADIF version (3.0.2 to 3.1.7), and write it as ADIF_VER |
| `--adif file` | Check each file against the version its ADIF_VER declares |
| `--chars` | Count lengths in characters instead of bytes |
| `--quiet` | Show errors only |
| `--sort OUT` | Write a copy sorted by date and time |
| `--sort-by KEYS OUT` | Write a copy sorted by fields, e.g. `BAND,CALL:desc,QSO_DATE` |
| `--field-order FIELDS OUT` | Write a copy with every record's fields in this order, e.g. `CALL,QSO_DATE,TIME_ON` |
| `--dedupe OUT` | Write a copy without repeated QSOs (the same CALL, band and mode within 2 minutes) |
| `--csv OUT` | Write the log as CSV |
| `--from-csv OUT` | The input is a CSV file: write it as an ADIF log |
| `--summary` | Print the Log Summary |
| `--cabrillo OUT --contest ID --call CALL` | Write a Cabrillo 3.0 log |
| `--export pota\|wwff\|sota DIR [--call CALL]` | Write the activation upload files into DIR |

The log tools work on one file and never change it.

## Limits

- Nextpad++ ignores plugin default shortcuts, so ADIF Lint declares none. Set your own in
  Settings → General → Keyboard Shortcuts (kept by command name in `ADIFLint.ini`), or in
  Nextpad++'s Edit → Shortcut Mapper…, which stores them in `shortcuts.xml` under
  `<PluginCommands>`, keyed by `moduleName="ADIF Lint"` and the command's position, so an
  update that changes the menu moves those: check them after updating.
- Plugins can't write to the status bar, so summaries appear in a tip at the caret.
- Plugins can't supply a lexer, so colours are painted for the lines on screen as you
  scroll; while you type, they catch up when you pause.
- With Nextpad++'s own word completion on, its list can flash briefly before ADIF Lint's
  list takes its place. The autocomplete value lists are alphabetical (bands too), because
  Scintilla's list order is a setting the host relies on; the Record Panel's drop-downs
  keep the natural order.
- Only the active document is checked; the host gives plugins no access to other tabs.
- CNTY is checked only for entities whose subdivisions ADIF lists (US counties are not
  listed). DARC_DOK and COUNTRY are not checked against a list, and SOTA references get a
  loose check because the specification's definition is loose.
- Trailing spaces inside data are legal, so a length that includes one is not flagged.
- Enrich, Import, the uploads and spots were tested against saved sample replies and a
  stand-in TQSL, not the live services. The POTA spot format was checked against the live
  feed on 2026-10-07. The DX cluster client was tested against a stand-in node on the Mac,
  with spot lines in the format DXSpider's source writes them (read 2026-10-19), and its
  login and spot reading once against a live DXSpider node, dxc.hamserve.uk (13 of 13 spots
  read, 2026-10-19). PSKReporter's reports were tested against the format its developer page
  documents (read 2026-10-19), and once live around a grid square (FN42, 1,523 reports read,
  2026-10-20).
- Space weather and the aurora were tested against files in the layout NOAA SWPC serves
  (read 2026-10-24), not against the live service. SWPC gives no unit for the aurora
  forecast's values; the Map reads them as a chance in percent.
- The NCDXF beacons' times are computed from NCDXF's schedule. A beacon that is off the air
  still shows: see ncdxf.org for their status.
- Award goals follow the sponsors' rules as read on 2026-10-24; WAZ's accepted
  confirmations weren't confirmed, so its count takes any confirmation.
- A spot that doesn't say where the station is goes at the country data's place for its
  call, so spots from a large country gather at its middle.
- TQSL must have the Station Location set up. A certificate's passphrase saved in Settings
  (Station & Profiles) is passed on TQSL's command line (the only way TQSL takes it in batch mode), where other
  programs on your Mac could see it while TQSL runs.
- No SOTA spots: the SOTA API's terms don't allow software written with AI tools without
  the SOTA team's approval. SOTA tracking and export work offline.
- Imported QSOs are matched like LoTW (same call and band, mode or mode group, within 30
  minutes), so two QSOs with the same station on the same band within half an hour can be
  paired the wrong way round; check the list before Apply. QRZ.com doesn't document how
  FETCH encodes its ADIF or that '_' in a call stands for '/'; both are handled as other
  loggers handle them.
- The country file installed with the plugin is the 2026-09-15 release; press Update in
  Settings for the newest. Prefix rules give the usual entity; special cases are right
  only when the file lists the exact call.
- POTA's file-name rule is the one its documentation gives for emailed logs.
- ADX (XML) files are checked but not changed; the tools that change a log work on ADI files.
