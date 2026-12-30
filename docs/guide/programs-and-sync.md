# Other programs and Sync

Work FT8 in WSJT-X or a contest in N1MM Logger+, and the contacts appear in your ADIF Lint log as you make them. Sync can
then send them on to your online logbooks.

![Sync Activity: contacts arriving from WSJT-X, JS8Call, N1MM Logger+, GridTracker and MacLoggerDX, each added to the log, and a repeat left out](images/sync-activity.png)

*Each contact, the program it came from, and what became of it. A repeat isn't added again.*

## Connect a program

1. Open **Settings → Applications** and press **Add…**. Choose the program.
2. Its card says what to set in the program itself. Do that; the table below has the usual settings.
3. Choose **Sync Activity...** from the ADIF Lint menu.
4. Beside **Add QSOs to**, press **Use the Open Log**, or **Choose…** another.
5. Press **Start**. Tick **Start when Nextpad++ starts** to listen every time.

Log a contact in the program. It appears in the list, and in your log.

<img src="images/settings-applications.png" width="640" alt="Settings, Applications: WSJT-X's card open, listening on port 2237">

| Program | What to set in it |
|---|---|
| **WSJT-X**, **JTDX** | Settings → Reporting → **UDP Server** `127.0.0.1`, port `2237` |
| **JS8Call** | Settings → Reporting: tick **Enable UDP Server API**, with the same address and port |
| **N1MM Logger+** (Windows) | Config Ports → Broadcast Data: tick **Contacts**, and give this Mac's address with port `12060` |
| **MacLoggerDX** | Preferences → Station: tick **UDP Broadcast** |
| **GridTracker** | Log to DXKeeper at `127.0.0.1`, port `52000` |
| **POTACAT** | Settings → Logging: send to **Ham Radio Deluxe**, which uses port `2333` |
| **Ham Radio Deluxe** (Windows) | QSO Forwarding to this Mac's address, port `2333` |
| **Wavelog** | WaveLogGate's **UDP Emit**, port `2334` |
| Any other that sends ADIF | UDP to `127.0.0.1`, port `2333`, with the **ADIF over UDP** card |
| Any other that writes a log file | Nothing: add **An ADIF file** and choose the file |

Ham Radio Deluxe doesn't publish its message's format, so check that your first contact arrives.

**A program on another computer**, such as N1MM Logger+ on Windows, needs **Accept from other computers**, on the same page. Anyone on your network could then
add contacts to your log, so use it only on a network you trust.

**The port is in use?** Another program, often GridTracker or JTAlert, is already listening. Add **WSJT-X's log file**
instead: it works however many programs are listening.

### If your log isn't open

ADIF Lint keeps the contacts for you. If the log is open in another tab, they wait and go in when you switch to it. If it isn't open at
all, they are written straight to the file. If the log has a wrong field length, they wait until you repair it.

## Follow your radio

The QSO panel can follow your radio's frequency, band and mode. In **Settings → Applications**, add one of these:

- **Hamlib rigctld**, for most radios. Start `rigctld` for your radio, and give its address: `127.0.0.1:4532` unless you
  changed it.
- **N1MM Logger+** or **MacLoggerDX**, with **New QSO follows its radio** ticked in its card. These need Sync Activity
  listening.

A value you type stays until the radio changes again. ADIF Lint only reads the radio; it never sets anything on it.

## Sync

Without Sync, contacts go into your log and stay there. A Sync **pipeline** also sends them on: from your programs, through
a few steps, into your log and up to your online logbooks.

<img src="images/settings-sync.png" width="640" alt="Settings, Sync: a pipeline from WSJT-X that adds station fields and country data, then sends to QRZ.com Logbook and Club Log">

1. Add the online logbooks' accounts in **Settings → Accounts**.
2. In **Settings → Sync**, press **Add…**.
3. **From:** tick the programs, or add a log file to watch.
4. **Then:** keep the steps you want. **Station fields** adds your grid and rig, **Country data** adds the country and
   zones, and **Park data** adds the park of the station you worked.
5. **To:** choose the log, then switch on **QRZ.com Logbook**, **Club Log** or **eQSL**.
6. For each one, choose when: as logged, at the end of a session, every 30 minutes, daily, or only when you ask.

**Wait** *N* **minutes** gives you time to correct a mistake before it is sent.

Nothing goes online until you switch a logbook on, and only new contacts are sent, never the rest of your log. For LoTW, and
for everything already in your log, use [Uploads & Confirmations](online-services.md#upload-contacts).

If you're offline or a service is busy, the contacts wait and are sent later, even after a restart. **Sync Activity** says
how many are waiting, and **Send Now** tries at once.

## Good to know

- **To send older contacts through a pipeline,** choose them in the Logbook, then **Send** in its toolbar.
- **A contact without a call, time, mode or band** is listed as **Not logged**.
- **WSJT-X's decodes** also show on the [World Map](world-map.md), as stations your own radio is hearing.

Every setting is in the [full user guide](../USER_GUIDE.md#sync-activity-qsos-from-wsjt-x-and-other-programs).
