# Checking and repairing: reference

For the everyday version, see the guide: [Checking and repairing](../guide/checking.md).

ADIF Lint checks `.adi` and `.adif` files as you type, against the
[ADIF 3.1.8 specification](https://www.adif.org/318/ADIF_318.htm) (2026-10-12), or the
version chosen in Settings → Linting (see [ADIF versions](#adif-versions)). It checks ADX files
(`.adx`) too, while Settings → Linting → **Check ADX files** is on (it is by default); see [ADX files](#adx-files).

![Check Log: errors, warnings and notes, each with its line, field and repair, ticked to repair together](../guide/images/check-log.png)

## Finding problems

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
  since their boundaries are unclear until then.

## The repairs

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

## Editing the text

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

## What is checked

Every rule comes from the ADIF specification. Every field, data type, enumeration
value, band edge, import-only flag and deletion date is generated from ADIF's official
JSON export, not typed by hand. ADIF's own test file (6,202 QSOs using every field and
value) lints with no errors or warnings. [The rules](../RULES.md) lists each rule with its
code, its section, the formats it applies to and an example that breaks it;
[ADIF conformance](../ADIF_CONFORMANCE.md) says how they were drawn up and are tested.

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

## ADIF versions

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
from 3.1.5 on; see [`spec/adif-history.md`](../../spec/adif-history.md). Descriptions, notes and
validity dates are 3.1.8's.

## ADX files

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
specification with a warning. [ADIF conformance](../ADIF_CONFORMANCE.md#adx) has the details.

## Bytes or characters?

ADI files are ASCII only (§III.A), where a length counts bytes and characters equally.
Some programs write UTF-8 anyway (`Jürg` is 4 characters but 5 bytes), and they disagree
on which to count. ADIF Lint warns about non-ASCII text, and when a length is wrong it
also says whether the length would be right in the other unit. Turn on **Count lengths in
characters, not bytes (for UTF-8 logs)** (Settings → Editor) for files whose program counted characters; Fix
Field Lengths uses whichever unit is selected.
