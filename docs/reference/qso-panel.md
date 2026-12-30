# The QSO panel: reference

For the everyday version, see the guide: [Operating and hunting](../guide/operating.md).

The QSO panel is for logging contacts one after another. The **New QSO...** button on Nextpad++'s toolbar opens it
(the command isn't in the menu), as **Start Logging** does. In a window of its own it is an ordinary window: it stays where you left it when you
switch to another app or start Nextpad++ again, and it minimises to the Dock. Its height follows its rows.

![The Operating view: the Map, and the QSO panel with a call looked up, its fields in groups](../guide/images/operating.png)

## Logging a contact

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
[The Operating view](views-and-layouts.md#the-operating-view).

## Editing a logged QSO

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

## Choosing the fields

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

## Looking up the call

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

## Spotting a QSO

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
