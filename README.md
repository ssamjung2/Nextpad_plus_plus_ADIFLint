# ADIF Lint for Nextpad++ (macOS)

[![Latest release](https://img.shields.io/github/v/release/ssamjung2/Nextpad_plus_plus_ADIFLint?label=release)](https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/releases/latest)
[![Licence: GPL v3 or later](https://img.shields.io/badge/licence-GPL%20v3%20or%20later-blue)](LICENSE)
![macOS 11+, Apple silicon and Intel](https://img.shields.io/badge/macOS-11%2B%20%C2%B7%20universal-lightgrey)
![ADIF 3.1.8](https://img.shields.io/badge/ADIF-3.1.8-green)

**ADIF Lint** is an amateur radio logbook inside [Nextpad++](https://nextpad.org), a text editor for the Mac. Log
contacts, hunt DX and parks on a live map, run a POTA activation, and keep your log free of errors. Your log
stays a plain ADIF file that you own.

![The World Map, On the Air: stations spotted now, coloured by what each would add to the log, with one in Malta chosen](docs/guide/images/map-on-the-air.png)

*Who is on the air now, and why it matters: Malta would be a new country for this log.*

## What it does

### Find what you need, and log it

The **World Map** marks each spotted station by what it would add to your log: a new country, a new band, a new park.
**Next Opportunity** goes to the best one, and **New QSO** fills in the call, frequency, mode and park. The
**Operating** view puts the map beside the QSO panel, which looks up the call and warns you about duplicates.

![The Operating view: the live map and its spots on the left, the QSO panel on the right with the call looked up](docs/guide/images/operating.png)

### Activate a park or summit

The **Activation** view has what you need in the field: the QSO panel, who you're working, the log and the spots.
**Start Activation...** names the log and fills in the park for you. ADIF Lint counts toward the goal for POTA, WWFF and
SOTA, then exports the files each program wants. It works with no signal at all.

![The Activation view during a POTA activation: 8 of 10 contacts made, the next station looked up and shown on a small map](docs/guide/images/activation.png)

### Look after your logbook

The **Logbook** edits like a spreadsheet, with each contact's details, a summary, and your progress toward awards beside
it. Import, export, merge logs, and send contacts to LoTW, QRZ.com, Club Log, eQSL and more.

![The Logbook: the log as a table, with the chosen contact's place on a map and its details at the right](docs/guide/images/logbook.png)

### Work satellites

See every amateur satellite where it is now, with its next passes over your station, its frequencies, and whether
operators have heard it lately.

![The International Space Station chosen on the globe, with its coverage, its track and its next passes](docs/guide/images/map-satellites.png)

### Catch mistakes before they cost you a contact

In ADIF, changing `W1AW` to `W1AW/P` without also correcting its length cuts the call short, and most programs never tell
you. ADIF Lint checks every rule of ADIF 3.1.8 as you type. **Check Log** lists each problem and repairs what it can.

![Check Log on a file of deliberate mistakes: each problem with its line and field, and a repair where there is one](docs/guide/images/check-log.png)

### And also

- **Contacts from your other programs**: WSJT-X, JTDX, JS8Call, N1MM Logger+, MacLoggerDX and others, added as they log them.
- **“Elmer” Operating Aids**: what to say or send next, in phone, CW and digital modes.
- **Contests**: ARRL Field Day, Winter Field Day, serial-number contests and others, with Cabrillo export.
- **Night Mode**, all in red, and **Offline Mode**, which stops every request.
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
| [World Map](docs/guide/world-map.md) | Where you've worked, who is on the air, satellites, propagation |
| [User guide](docs/USER_GUIDE.md) | Every window and option |
| [The menu](docs/reference/menu.md) | What each command does |
| [Command line](docs/USER_GUIDE.md#command-line) | Check and repair logs from a terminal |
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
