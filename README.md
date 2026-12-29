# ADIF Lint for Nextpad++ (macOS)

[![Latest release](https://img.shields.io/github/v/release/ssamjung2/Nextpad_plus_plus_ADIFLint?label=release)](https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/releases/latest)
[![Licence: GPL v3 or later](https://img.shields.io/badge/licence-GPL%20v3%20or%20later-blue)](LICENSE)
![macOS 11+, Apple silicon and Intel](https://img.shields.io/badge/macOS-11%2B%20%C2%B7%20universal-lightgrey)
![ADIF 3.1.8](https://img.shields.io/badge/ADIF-3.1.8-green)

**ADIF Lint** turns [Nextpad++](https://nextpad.org) into a logbook workbench for amateur
radio. It checks [ADIF 3.1.8](https://www.adif.org/318/ADIF_318.htm) logs (`.adi`,
`.adif`) as you type and repairs them, checks ADX files (`.adx`) against the XML Schemas ADIF
publishes for each version, and it adds what you need around a log: logging
contacts, POTA, WWFF and SOTA activations, spots, QSOs captured from WSJT-X, N1MM Logger+ and
other programs, an operating map of your log and of who's on the air now, and uploads and
confirmations with LoTW, QRZ.com, Club Log, eQSL and more.

![The Interactive Map: a globe centred on your station, each contact at its own place with a line to it, coloured by band in PSKReporter's colours](docs/images/map-globe.png)

*The Interactive Map: a globe you turn by dragging, each contact at its own place, coloured by band.*

## Highlights

- **Catches what breaks a log, and fixes it.** Every field is written `<NAME:LENGTH>data`,
  so changing `W1AW` to `W1AW/P` without changing `4` to `6` silently truncates the call,
  and most programs never say. ADIF Lint marks that, and every other ADIF 3.1.8 rule, as you
  type, or those of any ADIF version back to 3.0.2 when your logs must suit an older program.
  **Check Log** repairs what it can in one undo step. ADIF's own 6,202-QSO test file lints
  clean.
- **Logs contacts fast.** The **QSO** panel carries your station's fields over, looks the call up
  (offline country data, QRZ.com or HamQTH), warns of duplicates by POTA's park-to-park
  rule, and handles contests and Field Day. **QSO Details** says who you are working and why
  the contact is worth having.
- **One window, four views.** **World Map**, **Operating**, **Logbook** and **Activation**, chosen at the left of its toolbar or with
  ⌘1 to ⌘4: the Map, the panels you operate with, the Log Table, and an activation's.
- **An Operating view you arrange.** QSO, the Interactive Map, the Log Table, Spots,
  QSO Details, the Static Map, “Elmer” Operating Aids, Sync Activity, Clocks and the rest in one
  window: split any frame in two, put panels side by side or one above the other, tab them, or
  drag them beside each other, with a button for each panel in its toolbar. Four
  layouts to start from (Map Focus, Log Focus, Spots Focus, All-in-One), each keeping your changes until you restore it, and your own saved
  under a name.
- **Makes activations easy.** **Start Activation...** for POTA, WWFF or SOTA names the log the
  way the program asks, writes the activation's fields into every QSO, counts toward the
  goal ("US-7929 today: 8 of 10"), and exports the files each program wants.
- **Hunting, one hunt everywhere.** Tick what you are looking for (DX, POTA, WWFF, grids, other parks while you
  activate, your watch list) and the Spots panel lists every station on the air that matches, from POTA, WWFF,
  Spothole's dozens of programs, a DX cluster you log in to and PSKReporter, what each brings your log marked
  (NEW DXCC, NEW park, new band…) and the needed first; the Map shows the same, in step. Double-click one to log it.
- **Captures QSOs from your other programs.** What WSJT-X, JTDX, JS8Call, N1MM Logger+,
  MacLoggerDX, GridTracker and other loggers log arrives as they log it, from the programs set
  up in Settings → Applications. **Sync** (Settings → Sync) adds what the QSOs lack and puts
  them into your log, a local logbook and your online logbooks, and **Sync Activity** shows
  what arrived and where it went.
- **An operating map.** **Log History** maps what your log reached: the squares, countries, US
  states and counties, CQ and ITU zones, POTA parks and IOTA groups you worked, with your
  progress toward DXCC, WAS, WAZ and VUCC. **On the Air** shows the
  stations spotted now that your hunt keeps and which your log needs (the needed first, POTA parks light blue until
  you've hunted them), each spot in the order you work it, with
  Next Opportunity (⌥⌘G), a watch list, filters for the stations spotted and who heard them
  (PSKReporter's "who hears me" too), Band conditions, space
  weather from NOAA, the aurora and the NCDXF beacons. A globe or a flat map, offline, with
  terrain, country flags and OpenStreetMap streets for the regions you download; filter by
  band, mode, date, confirmation and place; colour by band in PSKReporter's colours, mode,
  confirmation, count or year, with a palette tested for colour blindness and a red one for
  night use.
- **Uploads and confirmations.** Import your QSOs and confirmations from LoTW, QRZ.com
  Logbook and eQSL, and your QSOs from eQSL.info and DxQSO; upload to QRZ.com Logbook, LoTW
  (TQSL), Club Log, eQSL, World Radio League, HRDLog.net, HamQTH, eQSL.info, ClubsOTA, Wavelog,
  DxQSO and QRZCQ. Every window lists exactly what would be sent or changed, and nothing
  happens until you say so.
- **Edits the whole log safely.** A **Log Table** that edits like a spreadsheet, **Bulk
  Edit**, **Time Shift**, **Remove Duplicates** and **Compare and Merge Logs**, each
  previewed, each one undo step.
- **Private.** Accounts live in your macOS Keychain, ADIF Lint goes online only for what you
  use or turn on, **Offline Mode** stops every request, and there is no telemetry.

![The Operating view on a sample log: the Interactive Map over the Log Table, QSO, QSO Details and the Clocks beside them](docs/images/operating-console.png)

*The Operating view: the Interactive Map over the Log Table, QSO with QSO Details and the Clocks split in under it.*

ADIF Lint is free software under the [GNU GPL v3 or later](LICENSE). It is an independent project,
not affiliated with or endorsed by the Nextpad++ or Notepad++ projects.

## Screenshots

| Check Log: every problem with its repair | Log Table: a spreadsheet over the log |
|---|---|
| ![Check Log listing errors, warnings and notes, each with a repair, ticked to repair together](docs/images/check-log.png) | ![Log Table with 257 sample QSOs, sortable, editable and filtered, the chosen QSO in Details](docs/images/log-table.png) |
| **Spots: the hunt, the needed in green** | **Sync Activity: QSOs from WSJT-X, N1MM and loggers** |
| ![The Spots panel: the hunt's ticks, the band strip, and each station marked by what it brings the log](docs/images/spots.png) | ![Sync Activity listening on its ports, listing the QSOs that arrived and where each went](docs/images/sync-activity.png) |
| **QSO: the lookup fills the fields** | **Uploads & Confirmations, and the Activation Tracker** |
| ![QSO with the call looked up in the country data: DXCC, country, zones and continent filled in](docs/images/qso-lookup.png) | ![Uploads & Confirmations listing QRZ.com Logbook, LoTW, Club Log and eQSL with QSOs to upload, uploaded and confirmed](docs/images/uploads-confirmations.png)<br><br>![Activation Tracker: a POTA park-day with 10 QSOs, activated](docs/images/activation-tracker.png) |
| **Interactive Map: worked squares and CQ zones** | **Interactive Map: countries and contacts** |
| ![Equal Earth world map with worked squares coloured by band and CQ zones numbered](docs/images/map-zones.png) | ![Europe with country outlines and names, and a pin at each contact](docs/images/map-europe.png) |
| **QSO Details: who, and why it's worth it** | **Clocks: UTC, local time and the cities you choose** |
| ![QSO Details for DL2XYZ: a new mode for Germany on 20m, the lookup's country, grid, distance and local time](docs/images/qso-details.png) | ![The Clocks panel: UTC, local time in 12-hour time, Chicago, and London, Tokyo and Sydney as analog Studio, Dial and Minimal faces](docs/images/clocks.png) |

*Screenshots from the test suite, with sample data.*

## Features

**Checking and repairing**
- Problems marked as you type against the ADIF 3.1.8 specification, or an older one chosen in
  Settings → Linting (3.0.2 to 3.1.7; fields and values that came later are marked with the version
  that brought them): data lengths,
  structure, field names, data types, enumerations (BAND, MODE and SUBMODE, QSL statuses,
  STATE for the DXCC entity…), FREQ against BAND, user-defined and `APP_` fields. Hover a
  mark to read why. Every rule is listed in [ADIF conformance](docs/ADIF_CONFORMANCE.md).
- **Check Log** lists every problem with its repair, and repairs the ones you tick in one
  undo step: MODE `USB` or `FT4` (becomes MODE SSB, SUBMODE USB), dates and times typed as
  `2026-10-06` and `22:30`, FREQ in kHz, BAND missing or not matching FREQ, TX_PWR written
  `30W`, lowercase calls and states, a satellite QSO without `PROP_MODE SAT`, a POTA record
  without STATION_CALLSIGN, a repeated field, a missing final `<EOR>`, retired codes.
- **Fix Field Lengths** corrects every wrong `<FIELD:LENGTH>` in one undo step.
- Syntax colouring, **Reformat** (one record or one field per line, data untouched),
  autocomplete of field names and values with automatic lengths, and the **Record Panel**
  (Settings → Editor) beside the editor for the record at the caret, whose top line sums up
  the log (problems, QSOs waiting to upload, today's activation).

**Logging and activations**
- **QSO**: your station's fields carried over (or a **station profile**), UTC date and
  time, live checks, duplicate warnings, and a callsign lookup whose facts (distance and
  bearing, local time, what your logs say about the park, LoTW users) show in **QSO Details**,
  with why the contact is worth having.
- **The Operating view**: the panels you operate with in one window: QSO, the Interactive Map, the
  Log Table, **Spots**, QSO Details, the **Static Map** (both stations, and the spot's
  card), **“Elmer” Operating Aids**, **Sync Activity**, **Clocks** (UTC, local time and any city's),
  **Spot Configuration** and **Your Station**. Split a frame's region in two, arrange frames side by
  side or one above the other, move one to an edge, tab panels, or drag a frame beside another.
  Its toolbar has the layout menu and a button for each panel. Its four layouts (Map Focus, Log Focus, Spots Focus, All-in-One) keep
  your changes until **Restore Default Layout**, and **Save Layout As…** keeps your own
  (Layout Options).
- **“Elmer” Operating Aids**, for the contact in the QSO panel and what you are doing
  (Everyday, Hunting, Activating or a satellite's pass), as much as the panel's height has room for: the
  activity's facts, what matters most first; **scripts** for the mode (phone, CW, RTTY and
  PSK, FT8 and FT4) as the steps of the exchange, written out with your station's facts, a click copying one and opening the next, and yours to edit; your
  QSOs with the call before; suggestions, from the familiar exchange to good operating practice
  (listening first, the DX Code of Conduct, contest and POTA practice), each saying where it
  comes from; and the IARU band plan for your Region, with the Q-codes in use on the air.
- **Contests and Field Day**: ARRL Field Day, Winter Field Day or serial numbers, with the
  exchange asked for, duplicates warned by the contest's rule, and Cabrillo.
- **Start Activation...** and the **Activation Tracker** for POTA, WWFF and SOTA, each with
  its own rule, and **Export Activation Logs** with each program's file names.
- **Spots**: the hunt: spots from POTA, WWFF and the spot sources turned on (DX cluster nodes, PSKReporter, ClubsOTA's
  board and, through [Spothole](https://spothole.app), GMA, WWBOTA, IOTA, castles, lighthouses and dozens more), in one
  table with a band strip, each marked by what it brings your log.
- **Sync Activity**: QSOs from WSJT-X, JTDX, JS8Call, N1MM Logger+, MacLoggerDX, POTACAT,
  WaveLogGate, Ham Radio Deluxe, GridTracker (to DXKeeper, HRD, N1MM or Log4OM) or any program
  that sends ADIF over UDP go to the log you choose: into the open log, into the file when
  it's closed, or queued while it's in another tab. It can also watch WSJT-X's log file or
  any ADIF file. Each program is a card in Settings → Applications.
- **Your radio**: the QSO panel's FREQ, BAND, MODE and SUBMODE can follow it (**New QSO
  follows the radio**, Settings → Applications), read from Hamlib's rigctld, MacLoggerDX or
  N1MM Logger+. Nothing is set on the radio.

**Log tools**
- **Log Table**: sort, filter, type into cells, copy and paste with Numbers or Excel, fill
  down, add and delete rows, add or remove a field as a column.
- **Bulk Edit** (set, replace, change case, remove, rename; filter by 12 kinds of match),
  **Time Shift** (local time to UTC, daylight saving included), **Sort and Organize**,
  **Remove Duplicates** and **Compare and Merge Logs**, each previewed before it changes
  anything.
- **Log Summary**, **Worked Before** across a folder of logs, **Import CSV**, **Export
  CSV**, **Export Cabrillo**, and **QSL labels** on Avery sheets.

**The Interactive Map** (called "the Map" in this README)
- Two ways of working, each keeping its own layers, colours, list and Quick View:
  **Log History** (the log) and **On the Air** (the stations spotted now and which your log needs).
  The World Map view and the Operating view keep a set-up each.
  Log History's **Quick Views** show one layer at a time; On the Air shows the **hunt**, the Spots panel's ticks; **Save
  View** keeps your own.
- A **globe** you turn by dragging, or Equirectangular, Mercator or Equal Earth; zoom in
  for detail, or jump to a continent with **Region**; **Find** a call, grid, DXCC entity or
  park.
- Layers, each with **Worked** (what you worked), **All** (the whole layer) and **Labels**:
  **grid squares**, **countries** (DXCC), **US states**, **US counties**, **CQ zones**,
  **ITU zones**, **POTA** parks (a badge with a tree at each, as on POTA's map, or their
  outlines where you download them: OpenStreetMap, pota-map.info, and USGS's PAD-US for US
  parks; only your own state's or the places you choose, if you like) and **IOTA** groups,
  and **cities**. A state, county or zone counts by the QSO's own field, else by where the
  QSO was.
- **Contacts** at their exact place (LAT/LON or a 6-character grid, ignoring QRZ.com's
  placeholders), other programs' references, **lines to contacts** in their contacts'
  colours, and **distance rings**.
- **Filters** by band, mode, date, confirmation (by any service or one), DXCC need, spot age,
  source and program, **Only DX** (not your own country's stations), and **More
  Filters** by place, distance, kind of record, the **stations spotted** and **who heard
  them**, or **who hears** a call (yours: PSKReporter's view); each a tag while it is on, and
  **Clear** says how many are on.
- A **list under the map** of the QSOs you click, the contacts, POTA parks or spots in view,
  the newest QSOs, Check Log's problems, or your DXCC progress by band and mode, with
  distance and bearing, search, pages, sorting and the columns you choose.
- A **selected panel** with what you clicked (its facts, why a spot matters, New QSO,
  Watch), and under it the situation (the log at a glance, the spots you need now, the sun
  at your station), **Awards** (DXCC, WAS, WAZ, VUCC, counts of counties, continents, IOTA
  groups and parks) and **Band conditions** (each band's spots near you).
- **Spots coloured by what they mean for your log**: a new DXCC, a new band or mode,
  worked or confirmed, with ring shapes that say it without colour; POTA activators by their
  park (light blue until you've hunted it, then green); the rings of the spot under the
  pointer turning. Each spot's information in the order you work it (what to tune, why, its
  park, how fresh, where to point), **Next Opportunity** (⌥⌘G) through Hunting's ranked
  opportunities, and a **watch list** of calls, references and entities that puts them first
  and counts them under a bell.
- **Spots**: the stations spotted now, from Spothole, DX cluster nodes (telnet, logged in with
  your callsign; as many as you add), ClubsOTA and PSKReporter (who heard you and what you heard, or what's heard around
  your grid square), in their band's colours and
  fading with age, with the stations that heard them and lines from them; labels with the
  mode, age and signal report; filtered by age, source and program as well as the Map's
  band, mode and places, and refreshed on request within each source's limits. Click one
  for who spotted it and whether it's in your log, then **New QSO**.
- **Propagation**: **space weather** from NOAA SWPC (solar flux, K and A, X-rays and the
  NOAA scales, once you turn it on), the **aurora** forecast, the **NCDXF beacons** with the
  ones sending now picked out, a **heat map** of the spots, **day and night** and the
  **grey line**.
- **Map detail**: OpenStreetMap's streets, buildings and place names for a state, a country
  or the area in view, downloaded once from Protomaps' build and drawn offline.
- **How the map looks** (Settings → Map Display, and the Map's sidebar): **Colour by** confirmation, band (PSKReporter's colours), mode, QSO
  count or year, with a legend; palettes include **Colour-blind safe** (tested under
  simulated colour blindness), **Light** for printing and **Night (red)**; **terrain**,
  **country flags**, large map text and hatching for what isn't confirmed. **Export PNG**
  saves what you see, **Copy Map** puts it on the clipboard, and **Focus Map** shows the map
  alone.

**Online services**
- **Import** your QSOs and confirmations from LoTW, QRZ.com Logbook or eQSL, and your QSOs
  from eQSL.info or DxQSO, after you review every change.
- **Enrich** missing fields from QRZ.com, HamQTH or offline country data.
- **Uploads & Confirmations** and **Upload** to QRZ.com Logbook, LoTW (through TQSL, with a pre-flight
  check against your Station Location, and the certificate each station profile signs
  with), Club Log, eQSL, World Radio League, HRDLog.net, HamQTH, eQSL.info, ClubsOTA, Wavelog,
  DxQSO and QRZCQ, keeping the upload-status fields up to date.
- **Sync** (Settings → Sync): pipelines that take the QSOs your applications log (or that are
  added to a log file), add station fields and country, park and program data, and put them
  into a log, a local logbook, QRZ.com Logbook, Club Log or eQSL, each as logged, at the end
  of a session, every 30 minutes, daily at 23:00 or only when you ask.
- **Awards**: the award badges ClubsOTA and eQSL.info report for you, ARRL's DXCC awards from
  your LoTW credits, your POTA awards and next tiers, and QRZ.com's awards estimated from the
  QSOs QRZ.com confirmed: earned or not yet, each with what it takes and how far you are.

**Settings and your data**
- **Settings**: eleven pages under five headings, and a search that lists each setting it
  finds. **Night Mode** draws every window red on black, to keep your night vision, and
  **Offline Mode** stops every request until you turn it off (Settings → General).
- **Database** (Settings → Database): local logbooks that keep each QSO once and export as
  ADIF, the spots the Map's sources bring, kept for your own analysis while **Recorded Spots**
  is on, and a backup each day, keeping the newest seven.

**Languages**
- Menus, windows and messages in English, Korean, French, German, Spanish and Japanese,
  following Nextpad++'s language or the one chosen in Settings → General. The translations are
  drafts by Claude, an AI, waiting for review by native speakers; corrections are welcome (each
  is a line in `data/lang/<code>.json`, keyed by the English). Much that is new in this
  version is still in English until it is translated.

**Command line**
- `adiflint` runs the same checks and log tools in a terminal.

Every window and option is described in the [user guide](docs/USER_GUIDE.md).

## Requirements

- macOS 11 or later, on Apple silicon or Intel (the plugin is universal).
- Nextpad++ for Mac 1.1.2 or later.
- Optional: TQSL for LoTW uploads, and accounts with the online services you use.

## Install

**From Plugins Admin.** ADIF Lint is in the Nextpad++ plugin store: **Plugins → Plugins
Admin**. The store builds, signs and notarizes each version from this repository's source
after its review, so a new version reaches it some time after its
[release](https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/releases) here.

**From a release zip.** Releases up to 1.2.0 have an `ADIFLintvX.Y.Z.zip`: unzip it, move
the `ADIFLint` folder into `~/Library/Application Support/Nextpad++/plugins/`, and restart
Nextpad++. Those zips are ad-hoc signed, not notarized; if Nextpad++ won't load one after a
browser download, clear the download's quarantine flag:

```bash
xattr -dr com.apple.quarantine ~/Library/Application\ Support/Nextpad++/plugins/ADIFLint
```

Newer releases have no zip: install them from Plugins Admin, or build them from their tag.

**From source.** With the Xcode command-line tools and CMake 3.20 or later:

```bash
cmake -B build -DCMAKE_BUILD_TYPE=Release
```

```bash
cmake --build build -j
```

```bash
cmake --install build
```

The install step copies the plugin into the folder above. It writes a new file and renames
it into place, so it is safe while Nextpad++ is running; restart Nextpad++ to load it.

To uninstall, quit Nextpad++ and delete the `ADIFLint` folder.

## Getting started

1. Open an `.adi` file. Problems are marked within half a second; rest the mouse on a mark
   to read it.
2. **Plugins → ADIF Lint → Check Log...** lists every problem and repairs what it can;
   **Fix Field Lengths** repairs the data lengths.
3. **Start Logging** opens ADIF Lint's window in the **Operating** view, with the QSO panel. (The first time Nextpad++
   starts with ADIF Lint, Settings opens and asks for your callsign and grid.)
4. The **World Map** view (⌘1) shows the log on a world map; choose **Globe** in the projection
   pop-up in its sidebar and drag to turn it.
5. To use an online service, add your account in **Settings...** → Accounts first.

The source repository has [`examples/try-me.adi`](examples/try-me.adi), with one of each
kind of mistake. The [user guide's Step by step](docs/USER_GUIDE.md#step-by-step) walks through
logging, arranging the Operating view, hunting DX and parks, activating parks, and seeing who hears
you.

## Menu

All commands are under **Plugins → ADIF Lint**. They have no shortcuts at first (Nextpad++
ignores plugins' own): give them yours in **Settings → General → Keyboard Shortcuts**, or in
Nextpad++'s **Edit → Shortcut Mapper…** (Plugin commands tab). Logging, the Map and checking
stay visible in the menu; editing, log management, analysis and integrations open from
submenus.

| Command | Does |
|---|---|
| **Views** | |
| World Map / Operating / Logbook / Activation | ADIF Lint's window in that view: the Interactive Map; the panels you operate with, in the layout you left them in; the Log Table; or the panels of an activation. While the window is in front, ⌘1 to ⌘4 |
| **Logging & Operating** | |
| Start Logging | Opens the Operating view in the Map Focus layout: the Interactive Map On the Air (last 5 minutes' spots, the hunt as ticked, 2.5×), and QSO on the right |
| Start Activation... | Opens the Activation view, then its setup window for a POTA, WWFF or SOTA activation. Start opens the activation log with its station profile and fields ready; Finish checks and exports |
| Start Contest... | Opens the Operating view in the Log Focus layout, then the Contest window: choose Field Day, serial numbers or a contest by its rules, give your exchange and Start; the QSO panel then asks for the exchange and warns of duplicates |
| Layout Options | Choose the Operating view's layout (Map Focus, Log Focus, Spots Focus, All-in-One and your own), save or delete your own, choose its visible panels, restore a layout's default, reset the panels' sizes, and put the task windows and Settings back in the middle of the screen at their first size |
| Panels | Show or hide each panel |
| **Map & Spots** | |
| Map & Explorer... | The World Map view: the interactive world map, with history, live spots, awards, filters, projections, overlays and export |
| On the Air Map... | The World Map view, showing who is on the air now (On the Air) |
| Spots & Hunting... | The Operating view in the Spots Focus layout: the Spots panel (the hunt: what you tick, from POTA, WWFF and the spot sources, the needed first) beside the Map, in step, to hunt and log |
| Interactive Map *(submenu)* | Everything the Map's toolbar, its More menu and its keys do, each key beside its command, while the Map shows |
| **Validate & Repair** | |
| Check Log... | Every problem in one list, with its repair; repair the ticked ones in one step |
| Next Problem / Previous Problem | Move between marks |
| Fix Field Lengths | Correct every data length |
| **Edit & Transform** *(submenu)* | |
| Bulk Edit... | Set, replace, remove or rename a field, or fill DISTANCE, with a preview |
| Shift QSO Times... | Convert times between UTC and a time zone, or shift by a fixed amount |
| Reformat Log → Reformat: One Record per Line / Reformat: One Field per Line | Re-lay the file without touching data |
| **Organize & Manage Logs** *(submenu)* | |
| Open Log... | Open logs in the formats loggers use: ADIF (.adi, .adif), ADX, Cabrillo (.cbr, .log), EDI or CSV |
| Save Log As... | Save the log as ADIF (.adi unless you choose .adif or .adx) |
| Sort & Organize... | Sort the records (by date and time in one click, or by any fields), and put every record's fields in one order |
| Remove Duplicates... | Find QSOs logged twice and remove them after review |
| Compare and Merge Logs... | Compare with another log: add the QSOs only it has, copy the fields this log lacks |
| Import... | From LoTW, QRZ.com Logbook or eQSL (your QSOs and confirmations), eQSL.info or DxQSO (your QSOs), a CSV file, or WSJT-X's log |
| Export... | Activation logs for POTA, WWFF or SOTA, CSV, a Cabrillo contest log, or QSL labels (PDF) |
| **Explore & Analyze** *(submenu)* | |
| Log Table... | The Logbook view: the log as a spreadsheet: sort, filter, edit, copy and paste, add and delete rows and columns |
| Log Summary... | Counts by band, mode, day, entity and park; confirmations and uploads |
| Worked Before... | Search a folder of logs for a call |
| Activation Tracker... | Activations counted by each program's rule |
| **QSL & Integrations** *(submenu)* | |
| Uploads & Confirmations... | Each service at a glance; upload to QRZ.com Logbook, LoTW (TQSL), Club Log, eQSL, World Radio League, HRDLog.net, HamQTH, eQSL.info, ClubsOTA (activation logs), your Wavelog, DxQSO or QRZCQ (list what would be sent, upload when you say so, mark it uploaded) and download confirmations or your QSOs |
| Awards... | The award badges of ClubsOTA, eQSL.info, LoTW (DXCC), POTA and QRZ.com: each site's awards, the ones you have earned, and how far you are toward the rest |
| Enrich Log... | Fill missing station details from QRZ.com or HamQTH, or DXCC, zones and continent from country data (offline) |
| Sync Activity... | Add the QSOs WSJT-X, JS8Call, N1MM Logger+, MacLoggerDX, POTACAT, GridTracker and other programs log to a log you choose, as they log them, and see what arrived from each and what Sync sent on; the programs, and the radio the QSO panel follows (Hamlib rigctld, MacLoggerDX or N1MM Logger+, read-only), are in Settings → Applications |
| **Help & About** | |
| Settings... | Your station and its profiles, the editor and linting, accounts for the online services, spot sources, applications, Sync's pipelines, reference data (country data, LoTW users, IOTA groups, POTA parks and their outlines, map regions), the database, the Map's display, and General (Night Mode, Offline Mode, language, keyboard shortcuts) |
| About ADIF Lint... | Version, licence and links |

Import..., Export... and Enrich Log... open the window you used last; the popup at its top switches to
the others. Uploads & Confirmations opens each upload window. Nextpad++'s toolbar gets buttons for New QSO,
Log Table, Check Log and Spots. **New QSO...**, which shows the QSO panel with the keyboard in CALL, is
not listed in the menu: Start Logging and its toolbar button open the panel (a shortcut given to it
still works).

Every command that changes the log is one undo step, and nothing is saved until you save
the file.

## Privacy and network

ADIF Lint goes online only for what you use or turn on (the table says when), and every request
uses HTTPS, except PSKReporter's live feed (MQTT over TLS), a DX cluster's telnet connection and an OpenHamClock or Wavelog you run at an
`http://` address (below).
The radio link to Hamlib's rigctld (its card in Settings → Applications, none at first) asks it only for the frequency, mode
and PTT, at the host and port you give (127.0.0.1:4532), and sets nothing on the radio. **Offline Mode** (Settings → General) stops every request below, TQSL and
links to web pages too, until you turn it off; Sync Activity still listens to the programs on
your Mac, and the radio link to rigctld stays up.

| Service | Address | When | What is sent |
|---|---|---|---|
| QRZ.com XML | `xmldata.qrz.com` | Enrich (QRZ.com); the QSO panel's lookup set to QRZ.com; Test Sign-In | Your username and password (POST), then the calls looked up |
| HamQTH | `www.hamqth.com` | Enrich (HamQTH); the QSO panel's lookup set to HamQTH; Upload (HamQTH); Test Sign-In | Your username and password, then the calls looked up or the QSOs you upload |
| HRDLog.net | `robot.hrdlog.net` | Upload (HRDLog.net); and, only when you log a QSO with the QSO panel's "My frequency, on HRDLog.net On Air" box ticked (off at first), On Air | Your callsign, upload code and the QSOs you upload; for On Air, the QSO's frequency, mode and rig (MY_RIG) |
| QRZCQ | `ssl.qrzcq.com` | Test Sign-In | Your username and password, in the request's address (QRZCQ takes only GET requests) |
| QRZCQ Logbook | `ssl.qrzcq.com` (`/api/logupload`) | Upload to QRZCQ, at most once a minute | Your callsign and logbook key, and the QSOs you tick, in the request's body |
| ClubsOTA | `clubsota.app` | Test Sign-In; Upload to ClubsOTA; Awards; the Spots panel and the Map's Spots layer, with ClubsOTA on in Settings → Spot Sources (every minute while either shows); and, only when you log a QSO during a POTA activation with the QSO panel's "Myself, on ClubsOTA" box ticked (off at first), a spot of yourself | Your API token (not for its spots or its award list, which are public); for an upload, each park's QSOs from the log; for a spot, your callsign, the park, the QSO's frequency and mode |
| eQSL.info (not eQSL.cc) | `www.eqsl.info` | Test Sign-In; Upload to eQSL.info; Import from eQSL.info; Awards | Your API key; for an upload, the QSOs you tick; for an import, the log's date range |
| DxQSO | `api.dxqso.net` | Test Sign-In; Upload to DxQSO; Import from DxQSO | Your station token and the vendor token you add; for an upload, the QSOs you tick (an import asks for your whole log: DxQSO has no date filter documented) |
| OpenHamClock | The address you give in Settings → Accounts (your own copy, such as `http://localhost:3000`) | Test Sign-In; and, only when you log a QSO with the QSO panel's "The QSO, on OpenHamClock's map" box ticked (off at first), that QSO | Your write key, if you gave one; for a QSO, its call, grid, frequency, band, mode, date and time |
| Wavelog | The address you give in Settings → Accounts (your own Wavelog) | Test Sign-In; Upload to Wavelog (its station locations, then the QSOs you tick, one at a time) | Your API key; the QSOs you tick |
| LoTW | `lotw.arrl.org` | Import (LoTW); Test Sign-In; Awards (your DXCC credits) | Your username and password; for an import, the log's date range |
| QRZ.com Logbook | `logbook.qrz.com` | Upload and Import (QRZ.com Logbook); Test Sign-In; a Sync pipeline sending there (Settings → Sync), at the time you chose | Your API key, the log's date range and the QSOs you upload or Sync sends |
| Club Log | `clublog.org` | Upload (Club Log); Test Sign-In; a Sync pipeline sending there, at the time you chose | Your Club Log token and the QSOs you upload or Sync sends |
| ADIF | `adif.org.uk` | Newer ADIF versions (Settings → Linting → ADIF Version, while its weekly look is on): its latest release number once a week, and that release's files when a newer one is out | Nothing but the request |
| eQSL | `www.eqsl.cc` | Upload and Import (eQSL); a Sync pipeline sending there, at the time you chose | Your username and password, the log's date range and the QSOs you upload or Sync sends |
| World Radio League | `api.worldradioleague.com`, then the upload address it gives | Upload (World Radio League); Test Sign-In | Your API key (not to the upload address) and the QSOs you upload |
| POTA | `api.pota.app` | The Spots panel, every minute while it shows; Awards, when it opens or you press Refresh | For spots, nothing but the request; for Awards, Your Station's callsign |
| WWFF | `spots.wwff.co` | The Spots panel, every minute while it shows | Nothing but the request |
| Spothole | `spothole.app` | The Map's Spots layer and the Spots panel, with Spothole on in Settings → Spot Sources (it is at first): every 2 minutes while the Map is open or the panel shows | The programs asked for and the time of the last spot received (never a login) |
| DX cluster nodes | The nodes you add in Settings → Spot Sources (none at first) | The Map's Spots layer and the Spots panel: a telnet connection to each node that is on, while the Map is open or the panel shows | Your callsign as the login, then the commands you set; and, only when you log a QSO with the QSO panel's "The station, on the DX cluster" box ticked (off at first), a spot of the station you worked (unencrypted) |
| PSKReporter | `retrieve.pskreporter.info` | The Map's Spots layer and the Spots panel, with PSKReporter on in Settings → Spot Sources (it is at first): no more than every 5 minutes while the Map is open or the panel shows | Your callsign, or your 4-character grid square (Around my grid square), and your email if you give one |
| PSKReporter's live feed | `mqtt.pskreporter.info` (MQTT over TLS, port 1884) | The same: one connection while the Map's Spots layer or the Spots panel shows, for the reports as they are made | What it subscribes to: your callsign or the call you ask who hears, or a grid square or area |
| Country files | `www.country-files.com` | Settings → Reference Data → Country data → Update | Nothing but the request |
| LoTW user list | `lotw.arrl.org` | Settings → Reference Data → LoTW users → Update, and weekly while it is on | Nothing but the request |
| POTA park list | `pota.app` | Settings → Reference Data → POTA parks → Download | Nothing but the request |
| Park outlines: OpenStreetMap | `overpass-api.de` | Settings → Reference Data → Park outlines → Manage… → Download | A query for the areas tagged with POTA references in the location's box |
| Park outlines: pota-map.info | `pota-map.info` | the same, for Austria, Czechia, Denmark, Germany, Luxembourg and Switzerland | Nothing but the request |
| Park outlines: PAD-US | `edits.nationalmap.gov` (USGS) | the same, for US locations | Queries for the units named like the location's parks |
| IOTA group list | `www.iota-world.org` | Settings → Reference Data → IOTA groups → Download | Nothing but the request |
| Protomaps build list | `build-metadata.protomaps.dev` | Settings → Reference Data → Offline map regions → Manage… → Check Size | Nothing but the request |
| Protomaps build | `build.protomaps.com` | Settings → Reference Data → Offline map regions: Check Size (the region's index), Download (its tiles) | The byte ranges asked for |
| NOAA SWPC space weather | `services.swpc.noaa.gov` | Map → Space weather, once you tick Get space weather from NOAA SWPC, and Map → Aurora: every 15 minutes while the Map is open | Nothing but the request |
| CelesTrak | `celestrak.org` | The Map's Satellites layer, once you tick it, while the Map is open or “Elmer” Operating Aids show a satellite: the orbits every 2 hours at most, the satellite catalog once a day | Nothing but the request (for a satellite outside its amateur group, its catalog number) |
| SatNOGS DB | `db.satnogs.org` | The same: the satellites' transmitters, once a day at most | Nothing but the request |
| AMSAT satellite status | `status.amsat.org` | The same: what operators heard in the last three days, once an hour at most | Nothing but the request |

- **Credentials** are stored only in your macOS Keychain ("ADIF Lint: …" items), never in
  a file, and a saved password is never shown again. HamQTH's sign-in, LoTW's report API
  and eQSL's DownloadInBox take the login in the HTTPS address, as those services document
  it.
- **TQSL** runs on your Mac for LoTW uploads. A certificate passphrase you save is kept in
  your Keychain and passed on TQSL's command line, where other programs on your Mac could see
  it while TQSL runs. To offer your certificates, ADIF Lint reads TQSL's certificate file
  (`certs/user`, public certificates only). It reads a private key only to check a passphrase:
  when a station profile chooses a certificate, when you save the passphrase it asks for, and
  when Settings shows a profile, to say whether the saved passphrase still unlocks its
  certificate. That one certificate's key, from TQSL's `keys/` folder, is decrypted in memory to
  check the passphrase, then erased; it is never stored, copied or sent.
- **A DX cluster** is plain telnet, as DX clusters are: your callsign and everything the
  node sends travel unencrypted. ADIF Lint never logs in to one with a password, and closes
  the connection when the Map is closed or Show is unticked.
- **PSKReporter** asks the programs that query it for a contact email (its `appcontact`);
  ADIF Lint sends one only if you enter it in Settings → Spot Sources.
- **Sync Activity** listens and never sends: on the UDP and TCP ports of the applications you add, on `127.0.0.1`
  only unless you turn on Accept from other computers (Settings → Applications). It writes
  only to the log you chose and to its queue file in the plugin config folder. Sync's
  pipelines send QSOs on only to the local logbooks and online logbooks you switch on in
  Settings → Sync.
- **Each web request names ADIF Lint** to the server as
  `ADIFLint/<version> (+https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint)`, with no
  account or callsign in it.
- **Station Facts** (your name, QTH, age, weather and the rest, for Operating Aids' scripts)
  stay with the profile in `ADIFLint-profiles.adi`, and the scripts in `ADIFLint-scripts.adi`,
  both in the plugin config folder. Neither is written into a QSO or sent anywhere.
- **Settings** are kept in `ADIFLint.ini` in Nextpad++'s plugin config folder
  (`~/Library/Application Support/Nextpad++/plugins/Config/`), the accounts (not their
  credentials) in `ADIFLint-integrations.json` beside it, and ADIF Lint's database (local
  logbooks, recorded spots) in `ADIFLint.sqlite`, with its daily backups in the `Backups`
  folder beside that.

See [SECURITY.md](SECURITY.md) to report a security problem.

## Command line

`build/adiflint` checks files from a terminal and prints `file:line:column: severity:
message`; the exit status is 1 when there are errors. An ADX file is checked against its
version's schemas and ADIF Lint's rules, and the two are counted apart.

```bash
build/adiflint examples/try-me.adi
```

It can also fix lengths, repair every problem with a known repair (`--fix-all`), reformat, sort (by date and time or by any fields), put fields in
order, remove duplicates, convert to and from CSV, print the summary, and write Cabrillo or
activation files. `build/adiflint --help` lists the
options, and the [user guide](docs/USER_GUIDE.md#command-line) describes them.

## Building and testing

```bash
cd build && ctest --output-on-failure
```

The tests check every validation rule against the ADIF specification and the official
ADIF test files (each rule, broken and kept, as ADI and as ADX: [the rules](docs/RULES.md)), fuzz the parsers, and drive the built plugin through every window against
a simulated Nextpad++, with saved sample replies in place of the online services.
[CONTRIBUTING.md](CONTRIBUTING.md) covers the build, the tests, the project layout
and the release steps.

## Limits

- Nextpad++ doesn't let plugins supply a lexer or write to the status bar, so colours are
  painted for the lines on screen, and summaries appear in a tip at the caret.
- Only the active document is checked.
- The online services were tested against saved sample replies, not the live services;
  the DX cluster against a stand-in node on the Mac, with spot lines in the format of
  DXSpider's source code, and once against a live DXSpider node (13 of 13 spots read,
  2026-10-19).
- A spot that doesn't say where the station is (Spothole's place, or a grid) is drawn at
  the country data's place for its call, often the middle of the country.
- No SOTA spots: the SOTA API's terms don't allow software written with AI tools without
  the SOTA team's approval. SOTA tracking and export work offline.
- World Radio League, HRDLog.net and HamQTH offer no documented way to download QSOs or
  confirmations, so there is no Import from them. Club Log's REST API can export a log, but
  ADIF Lint doesn't import from Club Log yet. HAMLOG.online publishes no API for
  other programs, so ADIF Lint doesn't upload to it. eQSL documents only its InBox (the eQSLs others sent you), so Import
  from eQSL offers the QSOs your log lacks without ticking them: they are the other
  station's records.
- ADX (XML) files are checked but not changed: Fix Field Lengths, Reformat, Check Log's
  repairs, the QSO panel and the log tools work on ADI files.
- The user guide, the ADIF specification's field descriptions and place names are in
  English in every language, and much that is new in this version is still in English until
  it is translated. Windows already shown keep their language until Nextpad++ starts again
  (a panel's title and its frame's header change at once).

The [user guide](docs/USER_GUIDE.md#limits) lists the rest.

## Documentation

- [User guide](docs/USER_GUIDE.md): every window, option and rule.
- [Changelog](CHANGELOG.md): what changed in each version.
- [Contributing](CONTRIBUTING.md): building, testing and releasing.
- [Security](SECURITY.md): reporting a problem, and how your data is handled.

## Licence and credits

ADIF Lint is free software: you can redistribute and change it under the terms of the
[GNU General Public License](LICENSE) as published by the Free Software Foundation, version 3 or
(at your option) any later version (SPDX `GPL-3.0-or-later`). It comes with no warranty; the licence
gives the details. Nextpad++, its host, is under the GPL v3 too.

- The validation tables and field descriptions are generated from the
  [ADIF 3.1.8 specification](https://www.adif.org/318/ADIF_318.htm) and its JSON export, and
  what each version from 3.0.2 on holds from those versions' specifications
  ([`spec/adif-history.md`](spec/adif-history.md)), published by the ADIF Development Group
  for developers.
- `data/cty.csv` is Jim Reisert AD1C's [Big CTY](https://www.country-files.com/) country
  file, under the MIT licence ([`data/cty-copyright.txt`](data/cty-copyright.txt)).
- The Map draws [Natural Earth](https://www.naturalearthdata.com)'s land, lakes, rivers,
  borders, countries, map subunits, US states and counties, urban areas, cities and shaded
  relief (public domain), and CQ and ITU zones from HB9HIL's
  [hamradio-zones-geojson](https://github.com/HB9HIL/hamradio-zones-geojson) under the MIT
  licence ([`data/zones-license.txt`](data/zones-license.txt)); see
  [`data/SOURCE.md`](data/SOURCE.md). Colour by band uses
  [PSKReporter](https://pskreporter.info)'s band colours.
- Space weather and the aurora forecast come from NOAA's Space Weather Prediction Center
  (public domain), only when you turn them on; the NCDXF beacon schedule is from
  [ncdxf.org](https://www.ncdxf.org/beacon/).
- POTA's park list is not included: Settings downloads it from [pota.app](https://pota.app)
  when you ask. ADIF Lint is not affiliated with Parks on the Air, a registered service mark.
- Park outlines are not included either: Settings downloads them when you ask, from
  OpenStreetMap through Overpass (© OpenStreetMap contributors, ODbL), pota-map.info (DK5UR's
  compilation of government park data) and USGS's PAD-US (public domain); the Map credits
  each. See [`data/SOURCE.md`](data/SOURCE.md).
- Map detail is OpenStreetMap data, © OpenStreetMap contributors under the
  [ODbL](https://www.openstreetmap.org/copyright), from [Protomaps](https://protomaps.com)'
  daily builds; it is not included, and Settings downloads the regions you choose.
- IOTA's group list is © RSGB and IOTA Ltd and is not included: Settings downloads it from
  [iota-world.org](https://www.iota-world.org), when you ask, for your own use. IOTA is a
  registered trade mark of the RSGB.
- `third_party/` holds the Nextpad++ plugin header (GPL v3), the Scintilla headers
  (Scintilla licence) and the SGP4 code of Vallado, Crawford, Hujsak and Kelso (AIAA
  2006-6753, released without restriction); see
  [`third_party/README.md`](third_party/README.md).
- HamQTH data is credited in the Enrich window, as HamQTH asks.
- The Map's satellites: orbits, launch dates and states from [CelesTrak](https://celestrak.org),
  transmitters from [SatNOGS DB](https://db.satnogs.org) (CC BY-SA 4.0), and satellite status
  data: AMSAT, <https://status.amsat.org> (CC BY 4.0). None is included; the Map fetches them
  once its Satellites layer is ticked.
- Operating Aids' band plans are the IARU Regions' own (Region 1, October 2020; Region 2,
  September 2020; Region 3, November 2024), and its Q-codes those that the IARU's *Ethics and
  Operating Procedures for the Radio Amateur* lists for use on the air, with their meanings
  from Recommendation ITU-R M.1172, in words of our own. Each table names its source
  (`src/core/adif_reference.cpp`).

Nextpad++ and Notepad++ are the names of their respective projects. QRZ.com, LoTW, Club
Log, eQSL, POTA, WWFF and SOTA are the names of their services and programs; ADIF Lint is
not affiliated with any of them.
