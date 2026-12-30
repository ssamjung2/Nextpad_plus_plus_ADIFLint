# Tools for the whole log: reference

For the everyday version, see the guide: [Logbook](../guide/logbook.md).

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

![Bulk Edit with its preview, each change listed](../guide/images/bulk-edit.png)

## Bulk Edit

**Bulk Edit...** sets, replaces text in, changes the case of, removes or renames a field.
**Field** takes several fields separated by commas (`NAME, QTH, MY_CITY`), except for a
rename. **Change case** writes UPPER CASE, lower case or Title Case; Title Case is for
names and places (`O'BRIEN-SMITH` → `O'Brien-Smith`, `MCDONALD` → `McDonald`, `III`
kept) and leaves words with digits (`3RD`, `W1AW`) alone. A rename that would
duplicate a field in a record skips that record. **Fill DISTANCE from grid squares**
writes DISTANCE (km, great circle between the centres of MY_GRIDSQUARE and GRIDSQUARE)
where both grids are known and the record has no DISTANCE.

## Time Shift

**Shift QSO Times...** opens the **Time Shift** window, which moves QSO_DATE and
TIME_ON (and QSO_DATE_OFF and TIME_OFF):
- **From local time to UTC**, for a log written in local time (ADIF times are UTC), or
  **From UTC to local time** to undo that. The zone is a name such as America/Chicago
  (your Mac's zone at first, then the last one used), and each QSO gets the offset in
  force on its own date, daylight saving included, from macOS's time zone database. A
  local time the clocks skipped or repeated is listed by record and left alone, since its
  UTC time is unknown or ambiguous.
- **By a fixed amount** of days, hours and minutes, for a clock that was wrong.
- Dates follow across midnight, month and year ends, and times keep HHMM or HHMMSS.

## Remove Duplicates

**Remove Duplicates...** finds QSOs logged more than once: the same CALL, band and mode
starting within 2 minutes (adjustable), and no different STATION_CALLSIGN, MY_SIG_INFO,
SIG_INFO or POTA reference, so park-to-park lines repeated for each park of a two-fer
stay. It keeps the record with the most fields and can copy fields only the removed one
had. Untick any set before removing.

## Compare and Merge Logs

**Compare and Merge Logs...** compares this log with another file QSO by QSO (an ADIF or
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

## Sort and Organize

**Sort & Organize...** opens the Sort and Organize window. It rewrites the order of the log,
not its data: every data specifier is copied byte for byte. Tick one or both parts, then **Apply** (one undo step). Your
choices are remembered. The **Date and Time** button sets the usual order (QSO_DATE, then TIME_ON) in one click.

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

## Enrich

**Enrich Log...**, from QRZ.com, HamQTH or Country Data (chosen in **Enrich from**), adds fields a record lacks: NAME, QTH,
STATE, CNTY, GRIDSQUARE, DXCC and COUNTRY, CQZ, ITUZ, IOTA, CONT and, optionally, LAT and
LON. **Find Data** looks the calls up, every proposed change is listed for review, and nothing
changes until you press **Apply Changes**. The **Account** line names the account the lookups
sign in as, the source's account that is switched on in Settings; with none, Find Data says to
add one. Confirmations from LoTW, QRZ.com Logbook and eQSL come in through
[Import](import-and-export.md#importing-from-lotw-qrzcom-logbook-and-eqsl).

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
