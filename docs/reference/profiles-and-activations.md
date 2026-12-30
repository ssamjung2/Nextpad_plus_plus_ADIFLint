# Station profiles and activations: reference

For the everyday version, see the guide: [Activations](../guide/activations.md).

## Station profiles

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
logged keep their station fields), and for the profile in use or the default, what follows: the QSO panel then writes the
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

## Start Activation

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

<img src="../guide/images/start-activation.png" width="720" alt="Start Activation: POTA with two parks, the Portable profile, and the log file named as POTA asks">

## Activation Tracker

**Activation Tracker...** counts activations with each program's rule.
Choose the program at the top; it is remembered.

![Activation Tracker: POTA park-days with their QSOs, activated or how many more they need](../guide/images/activation-tracker.png)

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

## Exporting activation logs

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
