# Logbook: reference

For the everyday version, see the guide: [Logbook](../guide/logbook.md).

**Log Table...** opens the **Logbook** view (⌘3), which shows every record in a table with a filter box, and
edits like a spreadsheet. How many records it shows ("Log: 1204 QSOs", "Log: 12 of 1204 shown" while filtered) is in
the status bar, or under the table in its own window. In the Logbook view and the table's own window it is the whole log at
a glance: "1204 QSOs · 12 shown · 1 chosen · 98 entities · 41 states · 22 zones · 7 modes · 12 bands · 2019–2026 · 640 KB"
(the states and zones worked, the years it spans, the file's size); the **ⓘ** beside the filter box says how to edit. It is an operating panel too: a frame of the Operating view, or a window of its own.
Dates and times read as 2026-10-06 and 22:30. The `.adi` file
stays the document: every change is written into it as one undo step (Command-Z in the
editor), each field with its length, and an uploaded QSO whose data changes becomes M (see
[Uploading and confirmations](uploads.md)).

![The Logbook: the log as a table, the chosen QSO on a map and its details](../guide/images/logbook.png)

## The filter bar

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

## The panels at its right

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
  - The other sources are the sites the [Awards](awards.md) window asks: **ARRL (LoTW credits)**, **Parks on the Air**, **QRZ.com
    (estimated)** (from the whole open log), **ClubsOTA** and **eQSL.info**. Those whose account is set up show from the start
    (Parks on the Air once your callsign is set). One sponsor's count is never mixed with another's.
  - A site is asked when Awards shows and its last answer is over a day old, and when you click its **↻**; never in Offline Mode.
    Its last answer is kept on this Mac, with the time it came.
  - Right-click for **Add Source**, **Awards Shown**, **Each Band** (DXCC and WAS by band), **Show What Is Missing**, **Show
    These QSOs**, **Move Up** and **Move Down**, **Remove**, **Refresh**, **Open Awards Page** and **Open Awards Window…**.

In a frame of Operating or Activation the column hides: those views have QSO Details and the Static Map as panels of their own.

## The table

- Click a heading to sort; the sort is remembered. Bands sort by frequency (160m before
  20m), dates and times in time order, numbers by value, and empty cells last.
- Choosing a row shows its QSO in QSO Details and the Static Map (see [QSO Details](panels.md#qso-details)), and its record in the
  editor. Double-click the **#** to edit the QSO in the QSO panel (see [Editing a logged QSO](qso-panel.md#editing-a-logged-qso)).
- Right-click the headings to choose the columns shown; drag a heading to move a column. The headings' and rows'
  menus, and a frame's ⋯ menu, have **Hide Buttons** (or Show), for more rows.
  With the LoTW users list downloaded, **LoTW (last upload)** adds a read-only column with
  the date each station last uploaded to LoTW (empty when not on ARRL's list).

## Editing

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

## A row's menu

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

## When it can't be edited

Editing needs the log the table shows to be the active document, writable, and free of
structural errors (run Fix Field Lengths first if needed); otherwise the table says why and
changes nothing. If the log changes while you choose rows or type, nothing is written and
the status line says so ("Not written: …").

## The toolbar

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

## Log Summary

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

## Worked Before

**Worked Before...** searches every `.adi` and `.adif` file in a folder you choose (and its
subfolders) for a call, matching portable forms (`VE3/K1ABC/P` finds K1ABC). The folder is
your logs folder, also set in Settings → Station & Profiles: **Choose…** picks another. It
is read in the background; files that changed are read again when you use it after a
couple of minutes, and **Rescan** reads it again now.
