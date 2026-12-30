# Getting started

From an empty Mac to a contact in your log. (ADIF Lint's windows call a contact a **QSO**.) If you haven't installed ADIF Lint yet, see
[Install](../../README.md#install).

## 1. Say who you are

The first time Nextpad++ starts with ADIF Lint, Settings opens at **Station & Profiles**. Type your **Callsign** and
**Grid**. That is all ADIF Lint needs: new logs get your call and grid, and distances are measured from your station.

<img src="images/settings-station.png" width="640" alt="Settings, Station and Profiles: callsign KW9D, grid EN52wa, and two station profiles, Home and Portable">

*Profiles are for later: one for each place, rig or callsign you operate with.*

You can come back at any time with **Plugins → ADIF Lint → Settings...**

## 2. Open a log

Your log is an ordinary ADIF file, `.adi`. Open the one you have with **File → Open**, or make a new one: in the
[Logbook](logbook.md), choose **New Log…** from the log's menu at the left of the toolbar.

No log to hand? Try [`examples/try-me.adi`](../../examples/try-me.adi), which has one of each kind of mistake.

Mistakes are marked in the text as you open or type: red for errors, orange for warnings, blue for notes. Rest the
pointer on a mark to read why. [Checking and repairing](checking.md) says how to fix them all at once.

## 3. Find your way round

ADIF Lint has one window with four views. Choose one at the left of the toolbar, or press its key while the window is in
front.

| View | Key | For |
|---|---|---|
| [**World Map**](world-map.md) | **⌘1** | Where you've worked, and who is on the air |
| [**Operating**](operating.md) | **⌘2** | Logging and hunting, with the panels you choose |
| [**Logbook**](logbook.md) | **⌘3** | Your log as a table, with its summary and awards |
| [**Activation**](activations.md) | **⌘4** | Running a POTA, WWFF or SOTA activation |

Going from one view to another never loses what you were typing.

## 4. Log a contact

1. With your log open, choose **Plugins → ADIF Lint → Start Logging**. The Operating view opens, with the QSO panel at
   the right.
2. Type the call. The country, zones and continent fill in by themselves. With a QRZ.com or HamQTH account, so do the
   name, town and grid.
3. Type the frequency or choose the band, then check the mode and reports.
4. Press **Return**, or **Log QSO**. The date and time are the current UTC time.
5. Save the file with **⌘S**.

![The Operating view: the live map and its spots on the left, the QSO panel on the right with the call looked up](images/operating.png)

*The map at the left shows who is on the air. The QSO panel at the right logs them.*

Logged something wrong? **⌘Z** in the document takes back any change ADIF Lint made, one step at a time. Nothing is
saved until you save.

## 5. Add what you want

None of this is needed to log. Add it when you want it:

| To | Do this |
|---|---|
| Fill in names and grids as you type | Add QRZ.com or HamQTH in **Settings → Accounts** ([how](online-services.md#look-up-callsigns)) |
| Upload to LoTW, QRZ.com, Club Log or eQSL | Add the account, then use **Uploads & Confirmations...** ([how](online-services.md#upload-contacts)) |
| Take in contacts from WSJT-X or N1MM Logger+ | Add the program in **Settings → Applications** ([how](programs-and-sync.md)) |
| See every POTA park on the map | Download the park list in **Settings → Reference Data** ([how](world-map.md#offline-maps)) |
| Use a command from the keyboard | Give it a shortcut in **Settings → General** ([how](settings.md#keyboard-shortcuts)) |

## Good to know

- **Your files stay yours.** ADIF Lint adds nothing to your log that other programs can't read.
- **No internet?** Logging, checking, the map and the satellites you've already downloaded all work offline.
- **Something is dimmed.** Rest the pointer on it: the tip says why.
