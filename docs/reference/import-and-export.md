# Importing and exporting: reference

For the everyday version, see the guide: [Logbook](../guide/logbook.md). For the sites, see [Online services](../guide/online-services.md).

## Files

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
- **Export... → Activation logs (POTA, WWFF, SOTA)**: see [Activations](profiles-and-activations.md#activation-tracker).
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

![Import from LoTW: the records to update with their confirmations, and one QSO to add](../guide/images/import-lotw.png)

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

### What each site gives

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
- **eQSL.info** and **DxQSO**: your own log there (see [Uploading and confirmations](uploads.md)).
  A new record is the QSO as the site exports it, without its own APP_ fields; a matched one is
  marked as on the site. Neither documents which confirmations its export carries, so none is read.
  DxQSO documents no QSO-date filter: ADIF Lint downloads your whole DxQSO log, a page at a time,
  and keeps the log's dates when that is what you chose.
- There is no Import from Club Log yet. Club Log's REST API can export a log as ADIF
  (`POST /logs/{call}/adif-export`), but ADIF Lint doesn't use it in this version.
