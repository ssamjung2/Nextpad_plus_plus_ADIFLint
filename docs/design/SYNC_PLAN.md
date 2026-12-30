# Applications, Sync and Sync Activity: plan

> **Correction note (2026-12-19).** Phases 1 and 2 are built and phase 3 is in place (see Progress), so
> the Purpose's "today" describes the code before this plan. The Monitor window is now the Sync Activity panel
> (`src/plugin/Panels/SyncActivity/`), its listeners are `src/plugin/Services/Capture.mm`, and the catalog
> of section 2 is compiled C++ (`src/core/adif_applications.h`), not `data/applications/catalog.json`.

## Purpose

ADIF Lint already hears other programs (WSJT-X, JTDX, JS8Call, N1MM Logger+, MacLoggerDX, loggers
over TCP, files they append to, Hamlib's rigctld) and already talks to online services (accounts,
spot sources, uploads). Today the local side lives in one window, **Monitor External
Applications**, which mixes three different things: *what is connected* (ports, files),
*what happens to the data* (which log the QSOs go into), and *what is happening now* (the list of
arrivals, Start and Stop). The online side has no automation at all: every upload is a press of
Upload in Uploads & Confirmations.

This plan separates the three, the way Accounts already separates *who you are on a service*
from *what you do with it*:

| Question | Where | Kind of surface (WINDOWING_ARCHITECTURE.md) |
|---|---|---|
| What programs on this Mac does ADIF Lint talk to? | Settings → **Applications** | Settings |
| What happens to the QSOs, the radio and the spots, and when? | Settings → **Sync** | Settings |
| What is happening right now? | **Sync Activity**, a panel that docks in the Operating Console | Operating panel |

and renames Settings' **Application** page (Offline Mode, Language, Keyboard) to **Preferences**,
so "Application" and "Applications" never sit side by side.

## Principles

These come from the earlier research (docs/design/ADIF-Lint-macOS-application-integrations.md, sections
9 and 6; docs/design/ADIF-Lint-online-services-API-integrations.md, section 11) and from the books noted
under Sources.

1. **Capture is not change.** An application connection only hears. Changing a log, uploading or
   spotting is a Sync step the user added. Read-only stays the default.
2. **The log is the source of truth.** A QSO from an application is written to a log file first;
   every online destination is fed from that log, through the upload-status fields ADIF Lint
   already writes (APP_ADIFLINT_*_UPLOAD_STATUS, QRZLOG_QSO_UPLOAD_STATUS...). This is the outbox
   pattern: the change and the "still to send" mark are committed together, and a relay sends
   later and marks it sent (Learning Domain-Driven Design, 2021, ch. 9, "Outbox"). Nothing is lost
   when a service is down, the Mac sleeps or Nextpad++ quits, and Uploads & Confirmations's counts agree with
   Sync's.
3. **Every send is safe to repeat.** A QSO's identity (CALL, QSO_DATE, TIME_ON, BAND, MODE, and the
   sender's own id when it has one, such as N1MM's GUID) is the idempotency key; a retry after a
   timeout is checked against the log's status field before it is sent again (Foundations of
   Scalable Systems, 2021, ch. 3, "Partial Failures").
4. **One clock per service.** Each destination has a rate limit (a token bucket), its own timing
   (as logged, every N minutes, daily, or only when asked) and retries with exponential backoff
   and jitter (Building Secure and Reliable Systems, 2020, "Client Retry Behavior"). The limits
   are shared: a manual Upload in Uploads & Confirmations and a Sync job draw from the same bucket.
5. **Jobs belong to the plugin, not to a window.** Sync runs while Nextpad++ runs, whether or not
   Settings or Sync Activity is open. The windows only show it and give it commands.
6. **Say it in words.** Every pipeline has a short summary ("QSOs from WSJT-X go into FT8.adi with
   country data. Online: QRZ.com Logbook (each as it's logged), Club Log (at the end of the
   session)."), in the language chosen, every state has a reason, and the flow diagram shows the
   same thing as a picture.
7. **No loops.** A file that is a source can't be a destination; a service a log was imported from
   isn't sent the same QSOs back (sync origins, as section 11.2 of the services note asks).

## 1. Preferences (renamed)

Settings' **Application** page becomes **Preferences**: Offline Mode, Language, Keyboard. Its key
stays `application` inside the settings (searching, `openSettings`), so nothing saved changes; only
the title and its description change.

## 2. Applications

A page like Accounts: **Configured Applications**, with **Add...**, a card per application, dragged
into order, each opened by its chevron.

### The catalog

`data/applications/catalog.json`, compiled in like the integrations catalog, one entry per program
ADIF Lint can hear today (Monitor.mm, Radio.mm, adif_capture.h and adif_apps.h, with their sources):

| Group | Application | Interface | Default | Gives |
|---|---|---|---|---|
| Digital modes | WSJT-X | WSJT-X UDP (NetworkMessage.hpp) | UDP 2237, or a multicast group | QSOs; decodes (spots heard by you) |
| | JTDX | the same protocol | UDP 2237 | QSOs; decodes |
| | JS8Call | the same protocol, or its JSON API (LOG.QSO) | UDP 2237 / 2242 | QSOs |
| Loggers | N1MM Logger+ | External UDP Broadcasts (XML) | UDP 12060 | QSOs (add, replace, delete); the radio |
| | MacLoggerDX | UDP Broadcast reports | UDP 9932 | QSOs; the radio; its spots |
| | Log4OM, fldigi, HRD QSO forwarding | ADIF over UDP | UDP 2333 | QSOs |
| | GridTracker, DXKeeper-form senders | logger commands over TCP | TCP 52001 | QSOs |
| Radio control | Hamlib rigctld | rigctld TCP, get commands only | 127.0.0.1:4532 | the radio |
| Files | WSJT-X's log (wsjtx_log.adi) | file watch | its usual folder | QSOs |
| | Any ADIF file another program appends to | file watch | chosen | QSOs |

An entry says what it gives (QSOs, the radio, decodes, spots) as **capability pills**, the
interface and its default port, and **how to set the program up**, in that program's own words
("WSJT-X: Settings, Reporting, UDP Server 127.0.0.1, port 2237"), with the page it comes from.
OpenHamClock stays an account for now (it has a key); it can move here later as a local display.

### A card

```text
┌────────────────────────────────────────────────────────────────────────┐
│ ⠿  ◉ WSJT-X                         [Hearing] [QSOs] [Decodes]   ◯━ ›  │
│    UDP 127.0.0.1:2237 · last heard 4 s ago (WSJT-X, rig "IC-7300")     │
├────────────────────────────────────────────────────────────────────────┤
│  Port [2237]  Multicast group [        ]  ☐ Accept from other computers │
│  Set up WSJT-X: Settings → Reporting → UDP Server 127.0.0.1, port 2237. │
│  Used by: Logs "FT8 log", Spots.                       [Remove]         │
└────────────────────────────────────────────────────────────────────────┘
```

- **State pill**: Off (switched off) · Not used (no Sync step uses it) · Ready (Sync stopped) ·
  Listening (nothing heard yet) · Hearing (heard in the last minute) · Port in use (another
  program has it: say which, when lsof can tell) · Not answering (rigctld) · No file yet.
- **Switch** (small, as the account cards'): off keeps the settings and closes the connection.
- **Used by**: the Sync pipelines that read it, each a link to its card.
- Two applications on one UDP port (WSJT-X and JTDX on 2237) share one listener; each card counts
  only the messages whose sender Id is its own, and the card says they share it. A port is never
  assumed to name a protocol: a datagram is recognised by its content (section 6 of the
  applications note).
- Listening is on 127.0.0.1 unless **Accept from other computers** is ticked, as now.

The applications are kept in ADIFLint.ini as Spot Sources keeps its nodes (`applications` lists
the instances in order; `application.<id>.kind`, `.on`, `.port`, `.multicast`, `.path`,
`.address`). Monitor's keys (monitorWsjtx, monitorWsjtxPort, monitorMulticast, monitorFiles...)
become instances once, at first start, and stay for a release so going back works. A program can
be added more than once (two WSJT-X instances started with --rig-name on different ports);
instances on the same port and protocol share one listener.

## 3. Sync

### The page

```text
Sync                                                   ● Running · 3 jobs
Sync moves what the applications and services give you to where you want it.
──────────────────────────────────────────────────────────────────────────
[■ Stop Sync]  ☑ Start when Nextpad++ starts      [View Flow…]   [Add…]

┌ ⠿ ◉ Logs: FT8 log           [Running] [3 waiting]               ◯━ › ┐
│   WSJT-X → checks, country data → FT8.adi → QRZ.com (as logged),      │
│   Club Log and LoTW (end of session)                                  │
└──────────────────────────────────────────────────────────────────────┘
┌ ⠿ ◉ Radio                    [Running]                          ◯━ › ┐
│   rigctld → New QSO follows; HRDLog.net On Air (on change, ≤ 5 min)   │
└──────────────────────────────────────────────────────────────────────┘
┌ ⠿ ◉ Spots                    [Running] [212 spots, 61 combined] ◯━ › ┐
│   Spot Sources, WSJT-X decodes → combine duplicates → Map; recorded   │
└──────────────────────────────────────────────────────────────────────┘
```

**Start Sync / Stop Sync** and **Start when Nextpad++ starts** move here from Monitor. A pipeline's
switch takes it out without removing it. **Add...** offers the kinds (Logs, Radio, Spots, later
Confirmations), each from a starting point ("WSJT-X QSOs into a log and up to QRZ.com"), so a new
user starts from something that works and changes it.

### Opening a pipeline: From → Then → To

```text
┌ Logs: FT8 log ─────────────────────────────────────────────────────────┐
│ QSOs from WSJT-X go into FT8.adi with their country data. QRZ.com gets │
│ each one as it's logged; Club Log and LoTW at the end of the session.  │
│                                                                        │
│ FROM                     THEN                       TO                 │
│ ◉ WSJT-X          ✕      1 Skip duplicates     ✕    ◉ FT8.adi (always) │
│ ◉ wsjtx_log.adi   ✕      2 Station fields      ✕    ◉ QRZ.com Logbook  │
│ [+ Source]               3 Country data        ✕       As logged ▾     │
│                          [+ Step]                   ◉ Club Log         │
│                                                        End of session ▾│
│                                                     ◉ LoTW (TQSL)      │
│                                                        End of session ▾│
│                                                     [+ Destination]    │
│ Wait [2] minutes after a QSO is logged before sending it (edits settle) │
└────────────────────────────────────────────────────────────────────────┘
```

**Logs** (QSOs):

- From: any application that gives QSOs (one or more), or a watched file.
- Then, in order: **Skip duplicates** (the log already has the QSO: same call, band and mode
  within N minutes); **Station fields** (the station profile's); **Country data** (DXCC, zones,
  continent); **Callbook** (name, QTH, grid from the first callbook account; rate-limited and
  cached; off at first); **Checks** (ADIF Lint's fixes that never drop data).
- To: the **log file** (required: it is the outbox), then any logbook accounts with their timing:
  *As logged*, *At the end of a session*, *Every N minutes*, *Daily at...*, *Only when I ask* (QSL
  Sync). A service's own limit is shown and enforced (QRZCQ: at most once a minute); see section 6.
- **Hold**: wait N minutes after a QSO before uploading it, so a correction in WSJT-X or an N1MM
  replace or delete lands in the log first. N1MM's replace and delete change the log; a QSO
  already uploaded is marked changed, and Uploads & Confirmations shows it as changed since its upload, as now.
- An option holds uploads while Contest is on, for operators who don't want the network busy
  mid-contest; it is off at first, since live uploads (a DXpedition's, say) are often wanted.

**Radio**:

- From: rigctld, MacLoggerDX or N1MM Logger+ (one at a time, as Radio.mm has it).
- To: **New QSO follows the radio**; **HRDLog.net On Air** (when the frequency or mode changes;
  the same frequency and mode again only after 5 minutes, LogSpot.mm's rule for what it sends
  after a QSO today).

**Spots**:

- From: everything in Settings → Spot Sources (it stays where it is), WSJT-X decodes, MacLoggerDX
  spot reports.
- Then: **Combine duplicates** (one spot per station, band and mode in a window; keeps every
  spotter and source, the strongest report and the newest time); **Keep only** (bands, modes,
  needed entities).
- To: the **Map and Spots & Hunting** (always), **Record spots** (a file per day of what was
  combined, kept N days, for your own analysis).

**Confirmations** (later): download LoTW, QRZ.com and eQSL confirmations into a log on a timer
(every N hours), using the imports ADIF Lint already has.

### The flow

**View Flow...** draws every pipeline as one block diagram: sources on the left, steps in the
middle, destinations on the right, each arrow labelled with its timing, each block coloured by its
state and showing its count. A click on a block opens its card. VoiceOver reads each arrow as a
sentence.

```text
 WSJT-X ──┐                                   ┌──▶ FT8.adi ──┬──▶ QRZ.com      as logged
          ├─▶ duplicates ▶ station ▶ country ─┘              ├──▶ Club Log     end of session
 wsjtx_log.adi                                               └──▶ LoTW (TQSL)  end of session
 rigctld ──────────────────────────────────────▶ New QSO · HRDLog.net On Air  on change
 Clusters, PSKReporter, Spothole, ClubsOTA, WSJT-X decodes ─▶ combine ─▶ Map · spots-2026-11-08.jsonl
```

## 4. Sync Activity (the panel that replaces Monitor)

**Name.** "Monitor" says nothing about what it shows. The panel shows what Sync is doing:
what arrived from each application, what went where, what is waiting and what failed. **Sync
Activity** names that and ties it to Settings → Sync: the menu reads *Show Sync Activity*, its tab
*Activity*. ("Activity Monitor" is macOS's own; "Traffic" means message handling to many hams.)

**A panel like the Log Table**, docking in the Operating Console and in the saved layouts, as a
window of its own otherwise (layout id `activity`, registered in Panels.mm like Clocks):

```text
┌ Activity ────────────────────────────────────────────── ● Running [Stop] ┐
│ SOURCES            │ Arrived  From     Call    Band Mode What happened    │
│ ◉ WSJT-X     4 s   │ 14:02:11 WSJT-X   K1ABC   20m  FT8  FT8.adi #213;    │
│ ◉ rigctld   live   │                                     QRZ.com sent      │
│ ○ N1MM       off   │ 14:01:40 WSJT-X   DL2XY   20m  FT8  FT8.adi #212;    │
│ DESTINATIONS       │                                     Club Log: session │
│ ◉ FT8.adi   213    │ 13:58:02 rigctld  14.074 USB         HRDLog On Air    │
│ ◉ QRZ.com   sent   │ 13:55:19 WSJT-X   K1ABC   20m  FT8  duplicate: kept  │
│ ◐ Club Log  3 wait │                                     #198              │
│ ✕ LoTW   key error │                                                       │
│ [Send Now]         │ [Copy as ADIF] [Go to QSO] [Clear]                    │
└────────────────────────────────────────────────────────────────────────────┘
```

- The sidebar lists the sources and destinations with a state dot and a short count; choosing one
  shows only its rows. **Send Now** sends a destination's waiting QSOs now (within its limit).
- The table is Monitor's, with the destinations' results added; double-click goes to the record.
- **Start / Stop** here and on the Sync page are the same command.
- The Map's live dot and the Operating Console's status bar show Sync's state too.

## 5. The engine

- **Core (C++, no AppKit, unit-tested):** the pipeline model and its file (`ADIFLint-sync.json`);
  the timing policies; the planner (what is due when); the token buckets; backoff with jitter;
  QSO identity and duplicate rules; spot combining; the journal of what is in flight.
- **Plugin (`Sync.mm`):** owns the timers on the main queue and the connections (through
  Applications), runs the steps, calls the existing uploads in Lookup.mm and Uploads.mm, and posts
  `ADIFSyncChangedNotification`. Settings and Sync Activity only observe it.
- **Lifetime:** runs while Nextpad++ runs; at quit, what is waiting stays in the log (its status
  fields) and the journal, and goes at the next start. A separate background agent that runs
  without Nextpad++ (a launchd helper) isn't planned. My reading, not checked against Apple's
  documentation: it would need its own signed helper in an app bundle, and it would have to be
  given the Keychain items Nextpad++ keeps. It can be weighed later.
- **Offline Mode:** everything waits, and each destination says so.
- **Failures:** a retryable one (timeout, 5xx, 429) backs off; one that isn't (a refused key) stops
  that destination until its account is fixed, shown in red with the service's words. QRZ.com's
  `RESULT=AUTH` is such a stop (no privileges: a subscription), and a `FAIL` for one QSO (outside the
  logbook's dates, say) drops that QSO and goes on.
- **No automatic REPLACE.** Sync sends QRZ.com a plain INSERT, and a duplicate counts as sent. It never
  adds `OPTION=REPLACE` itself, because QRZ.com's guide says that overwrites a confirmed QSO with the
  unconfirmed copy until it matches again. Replacing stays a choice the user makes in Uploads &
  Confirmations, for a QSO changed since upload.

## 6. Timing and limits

What the services say (read 2026-11-07; Club Log's own knowledge base read 2026-11-08 at its new address; QRZ.com's
guide read 2026-11-08 from a copy the user saved, since the site refuses programs):

| Service | What it documents | Sync's default | Catch-up (many waiting) |
|---|---|---|---|
| QRZ.com Logbook | *QRZ Logbook API Developer Guide* (updated 2025-03-07): INSERT "inserts one record" and is "subscription required"; `AUTH` when the key's API access "lacked sufficient privileges"; OPTION=REPLACE "WILL overwrite confirmed QSOs with the supplied unconfirmed QSO until the new QSO data is verified as a match"; a QSO outside the logbook's date range "will be rejected"; one logbook per callsign (`/M` and `/P` are other callsigns). An identifiable User-Agent is required, and a generic one "could be subject to rate limiting"; no limit published. The duplicate REASON ("Unable to add QSO to database: duplicate") is from other projects' code, not the guide. | As logged | One at a time, 1 a second |
| Club Log | **REST API** (knowledge base, updated 2026-10-30, read 2026-11-08): a token each user makes (`cl_...`, Bearer); "60 requests in a minute and 1,000 requests in a UTC day, for the account"; `POST /qso` for a contact just made, "not the way to send a backlog"; `/qso/batch` takes 1 to 100 as one request; files: five in any five minutes, a repeat within three days refused (409); 429 with Retry-After; "Do not retry a 401 in a loop"; after a 500, "Do not immediately repeat a write". The legacy realtime.php and putlogs.php "not available for new projects". | As logged | `/qso/batch` |
| LoTW (TQSL) | "Uploading all of a log's QSOs should not be routine"; the program must not resubmit what was sent; TQSL's command line is endorsed, with `-a compliant` and exit codes 0–11 (developer-submit-qsos, cmdline). | At the end of a session | One TQSL run |
| eQSL.cc | ImportADIF (revised 1 March 2026): real-time single QSOs or a file; POST takes several; "Bad record: Duplicate" isn't fatal. No limit published. | As logged | One POST |
| HamQTH | v2: one QSO a request, 409 a duplicate, 503 try later; keep the 60-minute token; not for "batch upload of thousands" (developers.php, 3 October 2026). | As logged | One at a time |
| World Radio League | 60 writes and 120 reads a minute, 5,000 writes a day; one contact a POST; honour Retry-After (openapi.json 1.1.0). | As logged | /v1/imports |
| Wavelog | Several QSOs a request, duplicates checked; limits are the instance owner's (docs.wavelog.org). | As logged | One request |
| QRZCQ Logbook | "no more than 1x per minute" (its page, read before). | Every minute at most | One file |
| eQSL.info | 120 requests a minute per key (read before). | As logged | One import |
| HRDLog.net | No current documentation found; On Air reportedly wanted only with live CAT data. | As logged | One at a time |

So the timing choices are **As logged** (one QSO at a time, through the service's real-time
interface, at its rate), **At the end of a session** (when Sync stops, or no QSO has come for N
minutes: 20 at first), **Every N minutes** (15 at least: what is waiting then goes as one batch
where the service welcomes batches, else one QSO at a time through its real-time interface, as
Club Log asks), **Daily at...** and **Only when I ask**. When many QSOs
wait (after Offline Mode, or a night with Nextpad++ closed), a service with a batch interface gets
them in one batch, never as a burst through the real-time one. An unknown limit is one request a
second. A refused credential stops that service until its account is fixed; 429 and 503 wait for
Retry-After, else back off from 1 minute to 1 hour with jitter.

How other loggers do it (their manuals, read 2026-11-07): MacLoggerDX and Log4OM upload each QSO
as it is logged; DXKeeper offers per-QSO LoTW and Club Log uploads or a queue sent in one batch,
and warns that resubmitting uploaded QSOs can make LoTW reject the batch; N3FJP marks LoTW QSOs
only when LoTW confirms them.

**Fan-out.** Log4OM's page says that when two programs read one UDP port, "only one of them will
receive it"; WSJT-X's guide says multicast "allows several companion applications to receive the
messages" (WSJT-X User Guide 3.2.0-rc1, PDF p.38). The WSJT-X card therefore offers a multicast
group when it sees another listener on 2237 (GridTracker, say), and Hamlib's rigctltcp, which
multicasts the radio's state (Hamlib 4.7.2, rigctltcp(1)), can be an application of its own later.

Not yet researched, for phase 4: how DX cluster software, the RBN and its aggregator, Spothole and
HamAlert decide two spots are one (time window, frequency tolerance). The combining step's
defaults come from those before it is built.

## 6a. The local database

Settings → **Database** (added 2026-11-08, at the user's request): ADIF Lint's own SQLite file, `ADIFLint.sqlite` in
the plugin config folder (adif_db.h, LocalDB.mm), with:

- **Local logbooks**, a card each: Add, rename, export as ADIF, add the open log's QSOs, delete. A QSO is kept once by
  its identity (call, date, minute, band, mode). A local logbook is a Logs pipeline destination like a log file
  (`kind` "logbook").
- **Recorded Spots**: the Map's spot feeds' spots, each once, kept for a time chosen (a day to a year, or for ever).
- **Backup & Restore**: Back Up Now, Restore (the database as it was saved among the backups first), a daily backup
  keeping the newest seven, Check and Compact.

SQLite's C interface as sqlite.org documents it (read 2026-11-08): sqlite3_open_v2, WAL, user_version for the schema,
prepared statements in BEGIN IMMEDIATE transactions, and the online backup API for both backup and restore. Nothing
newer than SQLite 3.32 (macOS 11's) is used. Every use goes through one serial queue.

## 7. Phases

1. **Preferences and Applications.** The rename; the applications catalog, Add sheet and cards
   (state and capability pills, switch, connection, set-up text); Monitor reads the Applications
   settings.
2. **Sync Activity.** The dockable panel replacing the Monitor window; Start and Stop.
3. **Sync: Logs.** The engine core; Logs pipelines with their steps, the log as outbox, timed and
   rate-limited uploads; the Sync page's cards.
4. **Sync: Radio and Spots; the flow.** Radio and Spots pipelines, spot combining and recording;
   View Flow.
5. **Confirmations and the callbook step.**

Each phase ships on its own, with its tests (core, host harness, languages) and its guide section.

## Progress

- **2026-11-08, phase 1 done.** Settings' Application page is now Preferences (its key stays `application`).
  Settings → Applications:
  - **The catalog** is adif_applications.h, in C++ rather than a JSON file, with its tests. It takes each program's
    setup from the user guide's sourced steps. Log4OM and fldigi became one "ADIF over UDP" entry, since no source says
    they send ADIF; POTACAT and WaveLogGate were added from the guide.
  - **Instances** are kept in ADIFLint.ini. Monitor's settings move across once.
  - **Monitor listens per application:** one listener for each protocol and port. Messages are told apart by their
    sender, and an application switched off has its messages dropped.
  - **Cards** have a state pill, what-it-gives pills, a switch, fields, setup text and Add Application.
  - **The radio** New QSO follows is chosen from the cards.
  - **Accept from other computers** sits on the page.

  The Monitor window keeps its log choice, Start and Stop, and the list of arrivals until phase 2.
- **2026-11-08, phase 3 begun.** The engine's core is adif_sync.h, with its tests: timings, each service's limits
  with their sources, the token bucket, backoff with jitter, failures sorted into sent, retry, stop and drop, the
  planner, and the pipelines kept in ADIFLint.ini with a one-line summary. The local database (section 6a) is done.
  Next: Sync.mm running the engine, the Sync page, and the destinations (log file, local logbook, the accounts, Club
  Log moved to its REST API).
- **2026-11-08, the pipeline card in sub-cards** (at the user's request):
  - **Layout:** a pipeline's card holds a sub-card for its sources, one per step, and one per destination. Each change is kept as it is made, so there is no Save.
  - **Steps:** an ordered list, kept one key each (`sync.<id>.step.N`), where a kind may repeat. The kinds are station, country, park, program, `add:NAME=VALUE` (`set:` to replace) and `remove:NAME`.
  - **Park and program data:** both come from the Map's spot feeds: the station's newest spot on the band, from an hour before the QSO. SIG and SIG_INFO are copied into POTA_REF, WWFF_REF, SOTA_REF or IOTA. A POTA park adds its grid and state.
  - **Local log file source** (`file:<path>`): a file's QSOs are noted on the first look and never taken. Later QSOs are taken once each, recorded in the database's `seen` table (schema 3). They go through the steps and on to the pipeline's log (straight to its accounts when that log is the same file).
- **2026-11-08, phase 3 (Logs) in place.** `Sync.mm` runs the engine:
  - **Routing:** a captured QSO goes to every pipeline (switched on) that takes its application. The pipeline's steps run (Station fields, Country data), then the QSO goes into the pipeline's log, through Sync Activity's own writing and queue. Each queued QSO now remembers its log and pipeline.
  - **The outbox:** a QSO that went in goes to the pipeline's local logbook and into the outbox, which is schema 2 of the local database. The outbox holds each QSO once per pipeline, with a state per destination: waiting, sent or dropped, its tries, retry time and the service's last word, and whether its log is marked.
  - **Sending:** a five-second clock runs the planner for each account destination, with one token bucket per service. Uploaders exist for QRZ.com Logbook (a plain INSERT), Club Log (`/qso/batch`) and eQSL.
  - **Failures:** each is classed as sent, retry (backoff with jitter, Retry-After first), stop (the account), or drop (one QSO, with the reason).
  - **The log first:** before sending, the log is read, and a QSO it marks Y or N is not sent. Sent QSOs are marked in the log, at once when the log is the active document or not open, else when its tab is next active.
  - **The Sync page** (between Applications and Data) has a card per pipeline: From, Then and To, each account with its timing, the hold, Save, Send Now and Remove. It also has Start/Stop Sync and Start when Nextpad++ starts. Sync Activity gained a Sync row with Send Now.
  - **Add** makes a working Logs pipeline at once, with no online logbook ticked, rather than offering starting points: Logs is the only kind until phase 4.
  - **Still to do in phase 3:** uploaders for the other accounts (HamQTH, World Radio League, Wavelog, HRDLog.net, eQSL.info, DxQSO, QRZCQ, ClubsOTA, and LoTW through TQSL), and editing the "every N minutes" and "daily at" values (30 and 23:00 for now).
- **2026-11-08, phase 2 done.** The Monitor window is now **Sync Activity** (menu Sync Activity..., layout id
  `activity`). It is an operating panel registered as Clocks is: Panels menu, console frames, Visible Panels and saved
  layouts. **Show** above the list has All and each application that sends QSOs, with a state dot and its rows; choosing
  one filters the list. Each QSO now carries the application it came from (adif::CapturedQso::app). Start and Stop
  stay in the panel; the Sync page (phase 3) gives the same commands.
- **2026-11-13, paused for the windowing spike.** Phase 3's remaining work (the uploaders for the other
  accounts, and editing the timing values) waits while the windowing and UI code is rebuilt
  (docs/design/WINDOWING_SPIKE.md). It resumes when the spike ends.
- **2026-12-26, QSOs already logged sent through a pipeline** (the Logbook's Send, base views bv-19g):
  `syncengine::sendLogged` runs a pipeline's steps on copies of the QSOs chosen, then gives them to Capture for the
  pipeline's log (which leaves out a QSO it has) or, when that log is the one they came from, straight to its logbooks
  and accounts. `sendPlan` words the question asked first. The summary moved from the core (English only) to the
  plugin, in sentences to translate.

## Decisions

- "Application" becomes "Preferences"; the local programs are "Applications"; the automation is
  "Sync"; the panel is "Sync Activity".
- The log file is every Logs pipeline's first destination: no QSO goes to a service without being
  in a log.
- Sync runs in Nextpad++'s process.

Open:

- Decided 2026-11-08: **QSL Sync...** is renamed **Uploads & Confirmations...**, so it isn't read as the new Sync;
  Sync's Logs cards link to it for "Only when I ask".
- German uses *Einstellungen* for both Settings and Preferences; that page needs another word
  there (*Allgemein*, as macOS's General) when it is translated.

## Sources

- docs/design/ADIF-Lint-macOS-application-integrations.md (event model, capture apart from log change,
  read-only, ports and protocol discrimination) and docs/design/ADIF-Lint-online-services-API-integrations.md
  section 11 (write safety, sync loops, rate limits).
- Vlad Khononov, *Learning Domain-Driven Design* (O'Reilly, 2021), ch. 9, "Outbox".
- Ian Gorton, *Foundations of Scalable Systems* (O'Reilly, 2021), ch. 3, "Partial Failures"
  (idempotency keys).
- Heather Adkins et al., *Building Secure and Reliable Systems* (O'Reilly, 2020), "Client Retry
  Behavior" (exponential backoff with jitter).
- James Gough et al., *Mastering API Architecture* (O'Reilly, 2022), PDF p.198 (fixed window,
  sliding window, token bucket, leaky bucket).
- WSJT-X User Guide 3.2.0-rc1, PDF pp.38, 41–42 (multicast for several companion programs); Hamlib
  4.7.2 man pages, rigctltcp(1), 21 June 2026.
- Read 2026-11-07: lotw.arrl.org/lotw-help/developer-submit-qsos/ and /cmdline;
  eqsl.cc/qslcard/ImportADIF.txt (revised 1 March 2026); hamqth.com/developers.php (3 October 2026);
  docs.wavelog.org/developer/api/; api.worldradioleague.com/v1/openapi.json (1.1.0);
  dxlabsuite.com/dxlabwiki (AutomaticLotWUpload, UploadLoTWAddRequested, ClubLogUpload,
  UploadLoTWDuplicates); log4om.com/integrated/; dogparksoftware.com MacLoggerDX FAQ;
  n3fjp.com/lotwhelp.html. Through search summaries only (the pages refused programs): Club Log's
  realtime.php and putlogs.php articles (QRZ.com's guide was read later, below).
- Club Log's knowledge base, read 2026-11-08: clublog.org/support/knowledgebase/rest-api/ (getting started, access
  and limits, API keys, uploads and ADIF, for LLMs; updated 2026-10-30) and /legacy-api/ (updated 2026-11-07). The
  REST API confirms the GitHub lead's limits. Decided 2026-11-08 (the user: ADIF Lint is new, so nothing legacy to
  keep): Club Log uses the REST API only. The legacy key account is gone, Upload to Club Log sends `/qso/batch`, and
  Sync adds `/qso` for each QSO as it's logged.
- QRZ.com's *XML Interface Specification* 1.34 (July 15, 2020), supplied by the user as PDFs of its page (last updated
  2024-04-01) and read 2026-11-08. This is the callbook lookup, not the Logbook upload. Its "Connection refused" rule
  (no sign-in for at least 24 hours) now holds back lookups; see the integration notes, section 6.1.
- QRZ.com's *Logbook API Developer Guide* (qrz.com/docs/logbook/QRZLogbookAPI.html, updated 2025-03-07), read
  2026-11-08 from a copy the user saved; the integration notes, section 2.2, have the details. From it: the account
  check now sends `ADIFLint/<version>` like the uploads (the guide requires an identifiable User-Agent), and an
  `AUTH` reply now says the key lacks privileges (a subscription) rather than that the key is wrong.
