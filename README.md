# ADIF Lint for Nextpad++ (macOS)

[![Latest release](https://img.shields.io/github/v/release/ssamjung2/Nextpad_plus_plus_ADIFLint?label=release)](https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/releases/latest)
[![Licence: GPL v3 or later](https://img.shields.io/badge/licence-GPL%20v3%20or%20later-blue)](LICENSE)
![macOS 11+, Apple silicon and Intel](https://img.shields.io/badge/macOS-11%2B%20%C2%B7%20universal-lightgrey)
![ADIF 3.1.8](https://img.shields.io/badge/ADIF-3.1.8-green)

**ADIF Lint** is an amateur radio logbook inside [Nextpad++](https://nextpad.org), a text editor for the Mac. Log
contacts, hunt DX and parks on a live map, run a POTA activation, and keep your log free of errors. Your log
stays a plain ADIF file that you own.

![Live spots on the globe: stations on the air now, with lines from the stations that hear them and one in Malta chosen](docs/guide/images/map-live-globe.png)

*Live spots on a globe you turn by dragging. Malta would be a new country for this log; the panel says so, and which way
to point.*

## What it does

### Find what you need, and log it

See who is on the air as they are spotted, on a globe or a flat map. Each station is marked by what it would add to your
log: a new country, a new band, a new park.
**Next Opportunity** goes to the best one, and **New QSO** fills in the call, frequency, mode and park. The
**Operating** view puts the map beside the QSO panel, which looks up the call and warns you about duplicates.

![The Operating view: the live map and its spots on the left, the QSO panel on the right with the call looked up](docs/guide/images/operating.png)

### Spots from the sources you choose

Spots of parks come straight from POTA and WWFF. **Spothole** adds the DX clusters and many more outdoor programs, and
**PSKReporter** shows who hears whom on the digital modes. You can also log in to DX cluster nodes of your own, add
ClubsOTA, and see what WSJT-X is decoding at your station. They all meet on one map and in one list.

<img src="docs/guide/images/spot-sources.png" width="640" alt="Settings, Spot Sources: Spothole, PSKReporter, two DX cluster nodes, ClubsOTA and HRDLog.net, each a card with its state">

### Work satellites

See every amateur satellite where it is now, moving round the globe, with its next passes over your station, its
frequencies, and whether operators have heard it lately.

![Dozens of amateur satellites round the globe, one passing over the Midwest with its coverage, track and next passes](docs/guide/images/map-satellites-all.png)

### Activate a park or summit

The **Activation** view has what you need in the field: the QSO panel, who you're working, the log and the spots.
**Start Activation...** names the log and fills in the park for you. ADIF Lint counts toward the goal for POTA, WWFF and
SOTA, then exports the files each program wants. It works with no signal at all.

![The Activation view during a POTA activation: 8 of 10 contacts made, the next station looked up and shown on a small map](docs/guide/images/activation.png)

### Take the map with you

Download a state or a country once, down to its streets and buildings, and the map needs no signal. Add POTA's parks and
their boundaries to see which parks are close by, how far they are, and which you've already hunted.

![A downloaded map around Starved Rock State Park: roads, rivers and towns, with each POTA park's badge, name and boundary](docs/guide/images/map-parks.png)

### Look after your logbook

The **Logbook** edits like a spreadsheet, with each contact's details, a summary, and your progress toward awards beside
it. You can also import, export, compare and merge logs.

![The Logbook: the log as a table, with the chosen contact's place on a map and its details at the right](docs/guide/images/logbook.png)

### Upload to the log sites, and download confirmations

Send contacts to LoTW, QRZ.com, Club Log, eQSL and eight more sites from one window, which shows what is waiting for each.
Download confirmations from LoTW, QRZ.com and eQSL into your log. You see the list first, and nothing is sent or changed
until you say so.

![Uploads & Confirmations: twelve log sites, each with the contacts waiting, uploaded and confirmed, and the last upload and download](docs/guide/images/uploads.png)

### Work with your other programs

Log a contact in WSJT-X, JTDX, JS8Call, N1MM Logger+, MacLoggerDX, GridTracker or another program, and it appears in your
ADIF Lint log, without being added twice. **Sync** can then send it on to QRZ.com, Club Log and eQSL for you, once you turn
that on. The QSO panel can also follow your radio's frequency and mode, through Hamlib, N1MM Logger+ or MacLoggerDX.

![Sync Activity: contacts arriving from WSJT-X, JS8Call, N1MM Logger+, GridTracker and MacLoggerDX, each added to the log, and a repeat left out](docs/guide/images/sync-activity.png)

### Operate in the dark

**Night Mode** turns every window red on black, the map and Nextpad++'s editor included, so your eyes stay adapted to the
dark. It is one button in the toolbar.

![The World Map in Night Mode: the toolbar, map, spots and lists all in shades of red on black](docs/guide/images/map-night.png)

### Catch mistakes before they cost you a contact

In ADIF, changing `W1AW` to `W1AW/P` without also correcting its length cuts the call short, and most programs never tell
you. ADIF Lint checks every rule of ADIF 3.1.8 as you type. **Check Log** lists each problem and repairs what it can.

![Check Log on a file of deliberate mistakes: each problem with its line and field, and a repair where there is one](docs/guide/images/check-log.png)

### And also

- **“Elmer” Operating Aids**: what to say or send next, in phone, CW and digital modes.
- **Contests**: ARRL Field Day, Winter Field Day, serial-number contests and others, with Cabrillo export.
- **Offline Mode**: one switch stops every request, for when there is no signal.
- **English, Korean, French, German, Spanish and Japanese.** The translations are AI drafts that native speakers haven't
  reviewed yet, and the newest text is still in English.

## Install

You need macOS 11 or later, on Apple silicon or Intel, and Nextpad++ for Mac 1.1.2 or later.

**From Nextpad++:** choose **Plugins → Plugins Admin**, find ADIF Lint and install it. The store reviews and builds each
version itself, so a new one arrives there some time after its
[release](https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/releases) here.

**From source:** with the Xcode command-line tools and CMake 3.20 or later, run this in the project's folder, then
restart Nextpad++:

```bash
cmake -B build -DCMAKE_BUILD_TYPE=Release && cmake --build build -j && cmake --install build
```

To uninstall, quit Nextpad++ and delete `~/Library/Application Support/Nextpad++/plugins/ADIFLint`.

## First steps

1. Start Nextpad++. The first time, ADIF Lint asks for your callsign and grid square.
2. Open your log, an `.adi` file. Problems are marked as you type; rest the pointer on a mark to read why.
3. Choose **Plugins → ADIF Lint → World Map** to see where you've worked.
4. Press **⌘2** for the Operating view, and log a contact.

No log to hand? Try [`examples/try-me.adi`](examples/try-me.adi), which has one of each kind of mistake.

Every change ADIF Lint makes to a log is one undo step, and nothing is saved until you save the file.

## Your privacy

Passwords and keys stay in your macOS Keychain. There is no telemetry. ADIF Lint goes online only for what you use or turn
on. [Privacy and network](docs/reference/privacy-and-network.md) lists every service, when it is asked, and what is sent.

## Documentation

| | |
|---|---|
| [Getting started](docs/guide/getting-started.md) | From installing to your first contact |
| [World Map](docs/guide/world-map.md) | Where you've worked, who is on the air, satellites, propagation |
| [Operating and hunting](docs/guide/operating.md) | The QSO panel, spots, Operating Aids, contests, layouts |
| [Logbook](docs/guide/logbook.md) | Editing, filters, summary, awards, import and export |
| [Activations](docs/guide/activations.md) | POTA, WWFF and SOTA, from start to upload |
| [Checking and repairing](docs/guide/checking.md) | Finding and fixing mistakes in a log |
| [Other programs and Sync](docs/guide/programs-and-sync.md) | WSJT-X, N1MM Logger+ and others, your radio, automatic uploads |
| [Online services](docs/guide/online-services.md) | Lookups, uploads and confirmations |
| [Settings](docs/guide/settings.md) | Station profiles, downloads, backups, shortcuts |
| [User guide and reference](docs/USER_GUIDE.md) | All the pages, and every window and option in full detail |
| [The menu](docs/reference/menu.md) | What each command does |
| [Command line](docs/reference/command-line.md) | Check and repair logs from a terminal |
| [ADIF conformance](docs/ADIF_CONFORMANCE.md) | Every rule that is checked |
| [Limits](docs/reference/limits.md) | What it doesn't do, and why |
| [Changelog](CHANGELOG.md) | What changed in each version |
| [Contributing](CONTRIBUTING.md) | Building, testing and the project's layout |
| [Security](SECURITY.md) | How to report a security problem |

The pictures show made-up contacts.

## Licence

ADIF Lint is free software under the [GNU GPL v3 or later](LICENSE), with no warranty. It is an independent project, not
affiliated with Nextpad++, Notepad++ or any service it works with. It is built on data and code from many others, listed in
[Licence and credits](docs/reference/credits.md).
