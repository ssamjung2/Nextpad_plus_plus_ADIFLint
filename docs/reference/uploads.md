# Uploads and confirmations: reference

For the everyday version, see the guide: [Online services](../guide/online-services.md).

**Uploads & Confirmations...** shows each service for the open log: whether it has an
account to use (**saved** when one is switched on in Settings with its key or password), the QSOs to upload (and how many changed since an upload), uploaded, that
can't be sent, and confirmed (LOTW_QSL_RCVD or EQSL_QSL_RCVD Y or V, or QRZ.com Logbook's
confirmed status as Import writes it), the newest upload date in the log, and when you last
downloaded from it. Select a service, then **Upload…** (or double-click it) or
**Download…**, which opens its Import window; **Settings…** opens its account. LoTW, QRZ.com
Logbook and eQSL have confirmations to download; eQSL.info and DxQSO have your QSOs.

![Uploads & Confirmations: each service with its QSOs to upload, uploaded and confirmed](../guide/images/uploads.png)

## Uploading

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

**Copy ADIF** copies exactly what would be sent, and QSOs you untick stay
unticked while you edit the log.

## QSOs changed after an upload

- **ADIF statuses:** a QRZ.com, Club Log, HRDLog or HamQTH status of N means "do not upload"
  and is skipped; M (modified since upload) is sent again; a QSL status of I is skipped.
- **Changing an uploaded QSO:** its QRZCOM_, CLUBLOG_, HRDLOG_ and HAMQTH_QSO_UPLOAD_STATUS
  of Y become M, as ADIF prescribes, so the next upload sends the change (to QRZ.com with
  OPTION=REPLACE, to HRDLog as an update, to HamQTH as a replacement; one either doesn't have
  is sent as new). Bulk Edit, Time Shift, Enrich, Import, Remove Duplicates, Compare and Merge
  Logs and the Log Table do this in the same undo step; typing, autocomplete and the Record Panel do it once the log
  reads cleanly again, as its own undo step. Changes to QSL and upload fields themselves
  don't count.

## LoTW

An upload runs TQSL (`/Applications/TrustedQSL/tqsl.app`, or choose it) as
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

**Before it sends,** the QSOs are checked. The **Station Location** box lists the locations in TQSL's
`station_data` (in `~/.tqsl`, TQSL's folder on a Mac, or `$TQSLDIR`). The TQSL Location and
TQSL Certificate of the station profile chosen in the QSO panel are filled in, else the
ones last used. The **Certificate** box lists
the callsigns of the certificates in TQSL's `certs/user` file (its certificates only; a
private key in `keys/` is read only to test a passphrase) and those the locations name; a call TQSL holds no
certificate for is pointed out. Each QSO's station fields are compared with the location
the way TQSL compares them, and TQSL refuses one that disagrees: the call (STATION_CALLSIGN,
else OPERATOR, against the certificate's call when one is chosen), MY_DXCC, MY_GRIDSQUARE (a 4-character grid matches a
longer one that starts with it), MY_STATE and MY_CNTY for the entities TQSL knows them
for (US, Canada, Russia, China, Australia, Japan, Finland), and the zones. Those QSOs are
listed as can't send, with the field that disagrees and another location they match, so
you can upload them with that one. A field the location or the QSO leaves empty never
counts. (TQSL source, read 2026-10-10; a value written as TQSL's label rather than its
code, such as a state's full name, is flagged though TQSL would take it.)

## The other services

- **QRZ.com Logbook:** one INSERT per QSO with the API key of the account for the QSO's
  station callsign: the one its station profile names, else the one with that **Log
  callsign**, else the first one switched on
  ([QRZ Logbook API](https://www.qrz.com/docs/logbook/QRZLogbookAPI.html); INSERT is a
  single-record operation and the API has no batch upload), three at a time. A QSO the
  logbook already has counts as sent; a key error stops the run.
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
  upload (the **QRZCQ Logbook** account; QRZCQ doesn't document where an account finds it).
