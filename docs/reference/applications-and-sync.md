# Applications and Sync: reference

For the everyday version, see the guide: [Other programs and Sync](../guide/programs-and-sync.md).

## Sync Activity

**Sync Activity...** adds the QSOs other programs log
to a log you choose, as they log them, and shows what arrived and where it went. It is an
operating panel: a window of its own, or a frame of the Operating view, in its layouts
and its Visible Panels, and in the Panels menu (**Show Sync Activity**). It listens for the message a program sends when you log a contact, or
watches a log file a program adds to. The programs are set up in **Settings → Applications**
(see [Applications](#applications) below); **Listens to** names them and **Applications…**
opens that page. It only listens to the programs and sends them nothing, and it takes messages only from
this Mac unless you switch on **Accept from other computers** there.

![Sync Activity: each QSO that arrived, the program it came from and where it went](../guide/images/sync-activity.png)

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

## Applications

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
- **What it gives**: **QSOs**, **Radio** (**Used for the radio** when the QSO panel follows it),
  **Decodes** (WSJT-X's and JTDX's, as spots your station heard on the Map) or **Spots**.

Opened, a card has its switch first (off keeps its settings), then its **Port** (empty is the program's usual one), the
**Multicast group** (WSJT-X, JTDX, JS8Call), rigctld's **Address**, or the **File** to watch (**Choose…**), N1MM Logger+'s
and MacLoggerDX's **New QSO follows its radio**, and **Save** (not for a watched file) and **Remove** (it asks first: what
the application sends stops coming in, its settings go, and the QSO panel stops following its radio if it did).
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

### Setting up the other programs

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
  **Contacts** (and **Radio**, for the QSO panel to follow its radio) and give this Mac's address and port, such as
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

## The radio

**New QSO follows the radio** (on the Applications page; on at first) has the QSO panel follow your radio: when
the radio's frequency or mode changes, the QSO panel's FREQ, BAND (and FREQ_RX when N1MM Logger+ or MacLoggerDX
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

## Sync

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
