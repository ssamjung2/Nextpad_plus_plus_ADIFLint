# ADIF Lint: macOS Amateur Radio Application Integrations

**Purpose:** Inventory macOS amateur-radio applications that ADIF Lint could monitor or integrate with through local TCP/UDP sockets, multicast, XML-RPC, CAT/rig-control protocols, scripting, files, or other local interfaces.

**Prepared:** 6 November 2026  
**Project:** [ADIF Lint for Nextpad++](https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint)  
**Discovery directory:** [MacHamRadio](https://machamradio.com/)

> **Status and evidence note:** “Verified” means a public project document, source implementation, or working integration describes the interface. “Candidate” means the application is relevant but the exact interface, message format, or current macOS support still needs testing. Inclusion in MacHamRadio or the Mac App Store is not proof of a live API. Port numbers are defaults where noted; users may change them.

> **Correction note (2026-12-19).** `Monitor.h` and `Monitor.mm` no longer exist. The Monitor window is
> now the Sync Activity panel (`src/plugin/Panels/SyncActivity/`), its listeners are
> `src/plugin/Services/Capture.mm`, and the programs it hears are set in Settings → Applications
> (`src/plugin/Services/Applications.mm`, `src/core/adif_applications.h`). Where this study says Monitor,
> read Sync Activity; its links to Monitor.h and Monitor.mm name files the code no longer has.

## Contents

- [1. Integration goals](#1-integration-goals)
- [Implementation status](#implementation-status)
- [2. Existing ADIF Lint Monitor support](#2-existing-adif-lint-monitor-support)
- [3. Highest-value application targets](#3-highest-value-application-targets)
- [4. Digital-mode applications and companions](#4-digital-mode-applications-and-companions)
- [5. Logging applications](#5-logging-applications)
- [6. Radio, SDR, amplifier, and rotator applications](#6-radio-sdr-amplifier-and-rotator-applications)
- [7. APRS, packet, and digital messaging](#7-aprs-packet-and-digital-messaging)
- [8. Protocol and endpoint matrix](#8-protocol-and-endpoint-matrix)
- [9. Recommended adapter architecture](#9-recommended-adapter-architecture)
- [10. Implementation roadmap](#10-implementation-roadmap)
- [11. Validation and test plan](#11-validation-and-test-plan)
- [12. Reference links](#12-reference-links)

---

## 1. Integration goals

ADIF Lint should treat local applications as sources of **operating events**, not just as logbooks. A useful integration layer can collect four broad types of information:

1. **QSO and logging events:** New, modified, or deleted contacts; callsign; QSO date/time; frequency; band; mode/submode; reports; grids; operator/station callsigns; contest exchanges; POTA/SOTA/WWFF references; QSL state.
2. **Digital-mode events:** Decoded messages, CQ calls, station activity, signal reports, decode timestamps, TX/RX state, selected callsign, and logged-QSO messages.
3. **Station telemetry:** Radio frequency, mode, VFO/slice, split, PTT and TX/RX state; amplifier and meter readings where exposed; rotor azimuth/elevation; satellite uplink/downlink state.
4. **Operating intelligence:** DX cluster spots, RBN spots, activity spots, APRS positions, and local propagation/receiver observations.

Not every application needs a bespoke integration. Prefer a shared protocol adapter when multiple applications emit the same protocol (for example, WSJT-X UDP or N1MM-compatible XML). Reserve application-specific connectors for proprietary interfaces such as MacLoggerDX's own UDP reports or AppleScript dictionary.

### Integration priority definitions

| Priority | Meaning |
|---|---|
| **P1 — Build first** | Publicly documented interface and broad user value; or an interface already supported by ADIF Lint that needs more message coverage. |
| **P2 — Strong target** | Useful interface or significant Mac user base; some implementation or validation work remains. |
| **P3 — Investigate** | Useful application, but public interface, maintenance status, macOS compatibility, or data rights need confirmation. |
| **Watchlist** | Directory/App Store discovery candidate; no confirmed live integration route yet. |

## Implementation status

Updated 7 November 2026. What ADIF Lint does with each application today, and where in the code.

| Application or protocol | Built | How to set it up | Code |
|---|---|---|---|
| WSJT-X, JTDX, JS8Call, MSHV | QSOs (types 5 and 12), decodes on the Map | WSJT-X's UDP Server to 2237, or a multicast group | `adif_capture`, `Monitor.mm` |
| ADIF over UDP, N1MM XML, DXKeeper/HRD over TCP | QSOs, N1MM replace and delete | The Monitor's sources (2333, 12060, 52001) | `adif_capture`, `Monitor.mm` |
| **MacLoggerDX** (new) | Log Report → QSO; Radio Report → the radio New QSO follows | MacLoggerDX: Station preferences → UDP Broadcast (port 9932); Monitor: MacLoggerDX reports | `adif_apps` (`parseMacLoggerDx`, `macLoggerRadio`), `Monitor.mm` |
| **N1MM Logger+ RadioInfo** (new) | The radio New QSO follows | Monitor: the N1MM source on, Radio: N1MM Logger+ | `adif_apps` (`parseN1mmRadioInfo`) |
| **Hamlib rigctld** (new) | The radio New QSO follows: `\get_freq`, `\get_mode`, `\get_ptt` once a second, nothing ever set | Monitor → Radio: Hamlib rigctld, its host:port (127.0.0.1:4532) | `adif_apps` (`rigctldRequest`, `parseRigctldReply`), `Radio.mm` |
| **POTACAT** (new to the list) | Its QSOs, through the Monitor's existing sources | POTACAT: Settings → Logging → Send Data to Logbook → Ham Radio Deluxe (UDP ADIF to 2333) or DXKeeper (TCP 52001) | nothing new: `Monitor.mm` |
| **Wavelog** (new to the list) | Upload (QSL Sync), to a station location chosen from its API | Settings → Accounts → Add → Wavelog: its address and a read-write API key | `adif_services` (`wavelogQsoJson`, `parseWavelogReply`), `Lookup.mm`, `Uploads.mm` |
| **WaveLogGate** (new to the list) | Its "UDP Emit" of QSOs logged in Wavelog, as ADIF over UDP | WaveLogGate's UDP Emit (127.0.0.1:2334); the Monitor's ADIF port set to 2334 | nothing new: `Monitor.mm` |
| fldigi, flrig, MacDoppler, SmartSDR, Gqrx, TCI, KISS | Not yet | | |

Not built yet, and why: flrig's read methods (`rig.get_vfo`, `rig.get_mode`) were seen only in third-party code, not in
flrig's own source; fldigi's `rig.get_frequency` doesn't state its unit; RUMlogNG's formats weren't researched.

### Wavelog

A self-hosted, open-source web logbook (github.com/wavelog/wavelog; 3.2.5 is current). Read 2026-11-07 from
[docs.wavelog.org/developer/api](https://docs.wavelog.org/developer/api) and its source (`application/controllers/Api.php`,
`application/models/Api_model.php`):

- **API v1**: `/index.php/api/<method>`. Keys are made on Wavelog's API page, read-only or read-write.
  - `GET /api/auth/{key}` answers XML `<auth><status>Valid</status><rights>rw</rights></auth>`.
  - `GET /api/station_info/{key}` lists the station locations (`station_id`, `station_profile_name`, `station_callsign`, `station_active`).
  - `POST /api/qso` takes `{"key", "station_profile_id", "type": "adif", "string"}` and skips duplicates (same station, call, band, mode and minute).
  - `POST /api/radio` takes radio status (`radio`, `frequency` in Hz, `mode`, `power`).
  - `POST /api/private_lookup` answers worked-before questions.
- **API v2** (Wavelog 3.1.0+): `/api/v2/...` with Bearer `wl2_` tokens and scopes. ADIF Lint uses v1, which every version has.
- **Wavelog does not listen for UDP itself.** WaveLogGate (github.com/wavelog/WaveLogGate, MIT, macOS builds; v2.2.2) is its
  local bridge. It listens on UDP 2333 for WSJT-X or ADIF, which clashes with the Monitor's ADIF port on the same Mac. It
  sends `radio_status` on a WebSocket at 54322. Its optional "UDP Emit" sends the ADIF of each QSO logged in Wavelog to
  127.0.0.1:2334.
- **Next**: send the radio New QSO follows to Wavelog's `/api/radio`, and check worked-before with `/api/private_lookup`.

### POTACAT

A free POTA, SOTA and DX spotting and rig-control app by Casey K3SBP ([potacat.com](https://potacat.com),
[github.com/Waffleslop/POTACAT](https://github.com/Waffleslop/POTACAT), GPL-3.0, v1.14.0). It runs on Windows, macOS 12+ and
Linux. Read 2026-11-07 from its documentation (docs.potacat.com):

- **It listens** on WSJT-X UDP 2237 (with the port shared), on HTTPS/WebSocket 7300 (ECHOCAT remote operation), and on
  7301 (its launcher).
- **It controls the radio** through its own bundled rigctld on 4532, an existing rigctld, flrig at 127.0.0.1:12345,
  SmartSDR, Icom network, TCI and others.
- **It sends logged QSOs** (Settings → Logging → "Send Data to Logbook", host 127.0.0.1) to:
  - DXKeeper: TCP 52001
  - Ham Radio Deluxe: UDP ADIF 2333
  - HamRS, Logger32 and MacLoggerDX: WSJT-X binary UDP 2237
  - Log4OM: UDP ADIF or WSJT-X
  - N3FJP: TCP 1100
  - World Radio League: N1MM UDP 12060
  - Wavelog: HTTP API
  - an extra WSJT-X UDP port, as an option
- **For ADIF Lint**: the Ham Radio Deluxe target (ADIF to 2333) and the DXKeeper target (TCP 52001) both reach the
  Monitor's existing sources. Avoid 2237: POTACAT itself listens there.
- **Not confirmed**: whether its ADIF over UDP is one record per datagram, and its own "POTACAT API".

## 2. Existing ADIF Lint Monitor support

The inspected ADIF Lint implementation already contains a substantial base for capturing QSOs from other programs.

| Source | Default endpoint | Format | Current position |
|---|---:|---|---|
| WSJT-X / JTDX / JS8Call | UDP `2237` | WSJT-X binary protocol; JS8Call has an additional JSON `LOG.QSO` message | Enabled by default; QSO events parsed |
| Generic ADIF forwarding | UDP `2333` | Plain ADIF record(s), including `<EOR>` | Enabled by default |
| N1MM Logger+ | UDP `12060` | N1MM XML (`contactinfo`, `contactreplace`, `contactdelete`) | Implemented; disabled by default |
| DXKeeper / HRD logger commands | TCP `52001` | GridTracker-style DXKeeper and HRD command formats | Implemented; disabled by default |
| WSJT-X log file | File watch | Appended `wsjtx_log.adi` records | File-watch support present |

The capture parser also understands:

- WSJT-X message type 5 (`QSO Logged`) and type 12 (`Logged ADIF`).
- JS8Call JSON `{"type":"LOG.QSO","value":"<ADIF record>", ...}`.
- ADIF payloads with or without a header, and with an optional `ADD ` prefix.
- N1MM add/replace/delete semantics, retaining the sender's QSO ID to support later changes.
- GridTracker's DXKeeper and HRD logger command formats.

**Source files:**

- [Monitor.h](https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/blob/master/src/plugin/Monitor.h)
- [Monitor.mm](https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/blob/master/src/plugin/Monitor.mm)
- [adif_capture.h](https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/blob/master/src/core/adif_capture.h)
- [ADIF Lint README](https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/blob/master/README.md)

The existing Monitor is a **listener**: it should not take control of the radio or mutate the source application's own log. Preserve that safety boundary as the default.

## 3. Highest-value application targets

| Priority | Application | macOS status | Interface / transport | Useful events | Recommended work |
|---|---|---|---|---|---|
| P1 | **MacLoggerDX** | Native macOS | Proprietary UDP reports (default port `9932`); N1MM-compatible UDP (commonly `12060`); AppleScript | QSO log reports, radio reports, spots, rotor reports, lookup reports, logbook queries | Implement UDP parser; investigate AppleScript for optional historical lookup and metadata |
| P1 | **RUMlogNG** | Native macOS | WSJT-X UDP; Fldigi-compatible and N1MM/TR4W-compatible UDP; CAT/Hamlib-style radio integration | QSO handoff, radio state, DX spots and log changes | Validate both UDP logger formats; check whether existing N1MM parser covers its event family |
| P1 | **Hamlib** (`rigctld`) | Cross-platform; macOS builds | TCP `4532` by default | Frequency, mode, VFO, split and supported rig state | Build reusable read-only rig adapter |
| P1 | **OpsLog** | macOS and other platforms | WSJT-X-compatible UDP, ADIF UDP, N1MM XML, Hamlib/TCI-related radio integration | Receives and emits QSO events; radio info; digital-mode activity | Use as a protocol interoperability and test publisher |
| P1 | **fldigi** | macOS | XML-RPC over HTTP/TCP, default `127.0.0.1:7362` | Modem state, RX/TX text, mode and operating status | Implement read-only XML-RPC adapter; assess ADIF forwarding separately |
| P1 | **flrig** | macOS | XML-RPC over TCP, commonly port `12345` | Radio frequency, mode and supported controls/status | Implement read-only rig adapter |
| P1 | **N1MM-compatible senders** | Various Mac applications | UDP `12060`, XML | Contact add/replace/delete; possibly radio and spot data | Extend current parser beyond contact events |
| P2 | **CQRLOG** | Cross-platform; macOS build identified | N1MM-format UDP log uploader | Logged QSO events | Validate macOS release and emitted XML against parser |
| P2 | **iDigi** | Mac-focused App Store application | Advertises N1MM-compatible integrations; exact message format needs capture | Digital-mode/logging handoff | Test against N1MM parser; do not assume compatibility from marketing language alone |
| P2 | **World Radio League desktop/app ecosystem** | Multi-platform | Cloud API, not a local socket | Contacts and logbook state | Covered in the companion online-services inventory; local app integration only if it exposes an additional local interface |
| P2 | **FlexRadio SmartSDR ecosystem** | Mac clients and networked radio | TCP API `4992`; UDP discovery/status mechanisms | Slice frequency/mode, radio state, panadapter/spot-related state | Build a SmartSDR adapter only if a radio-state panel is in scope |
| P2 | **Gqrx** | macOS | TCP remote-control interface, default `7356` | Frequency, demodulator mode, receiver/DSP state and signal measurements where supported | Implement a compact read-only SDR adapter |
| P2 | **MacDoppler** | Native macOS | UDP broadcasts; port `9932` is documented in the ecosystem | Satellite state, uplink/downlink frequencies/mode, rotor azimuth/elevation | Implement a satellite/rotator message parser; distinguish from MacLoggerDX packets sharing the port |
| P2 | **SDR-Control for Icom** | macOS | Advertises CAT server and UDP external logging; exact packet format/ports require validation | QSO event, radio state, integrated digital-mode activity | Packet-capture and document before implementation |
| P2 | **NF0T-Logger** | macOS build reported | WSJT-X UDP, Hamlib, TCI; local SQLite logbook | Digital activity, rig state and locally stored QSOs | Validate output interface; no generic outgoing QSO feed confirmed |
| P3 | **openRig Console** | Native macOS | ConnectRPC API, mDNS discovery; rigctld client | Logging, spots and radio state | Investigate documented API and authentication |
| P3 | **SDRangel** | Cross-platform | Remote-control API | SDR and signal-analysis state | Review API and licensing; build only for a defined use case |
| P3 | **TCI-compatible applications** | Platform dependent | WebSocket | Radio/slice/audio/spectrum-related state | Implement a generic TCI client if multiple supported applications justify it |

### MacLoggerDX: especially valuable

MacLoggerDX deserves the highest application-specific priority because it exposes several different event types.

- **UDP Log Report:** emitted when a QSO is logged; includes callsign and QSO-related fields such as band/frequency, mode, timestamp and operator information.
- **UDP Radio Report:** radio status and tuning changes.
- **UDP Spot Report:** DX spot information.
- **UDP Rotor Report:** rotor-related information.
- **UDP Lookup Report:** lookup activity/results.
- **N1MM-compatible broadcast:** contact information and, depending on enabled broadcast options, radio and spot information.
- **AppleScript:** supports automation and access to selected application/logbook/radio information.

The Log Report broadcast has been observed on UDP `9932`; MacLoggerDX also has an N1MM-compatible broadcast option. The two interfaces should be treated as different parsers. A GitHub implementation example, PotaSpotHunter, listens on UDP `9932` and documents the text format as `Log Report:Call:CALLSIGN,...`.

References: [MacLoggerDX](https://www.dogparksoftware.com/MacLoggerDX.html), [PotaSpotHunter implementation example](https://github.com/gregorywright/PotaSpotHunter).

### RUMlogNG: support its multiple interoperability modes

RUMlogNG's relevant documented integration routes include WSJT-X-compatible UDP reception and two logger-network formats:

- Fldigi-compatible UDP logging/broadcast format.
- N1MM/TR4W-compatible UDP format, with QSO and radio/spot-related message types.
- Radio control through supported CAT/Hamlib pathways.

Do not assume every RUMlogNG event uses port `9932`; the port and broadcast settings should be user-configurable and verified against the current release. The Fldigi and N1MM formats should be parsed according to payload signature, not only destination port.

Reference: [RUMlogNG](https://www.dl2rum.de/rumsoft/RUMlogNG.html).

### OpsLog: interoperability test source

OpsLog is a particularly useful interoperability target and test publisher. It is a modern cross-platform logger with a native macOS build (Apple Silicon and Intel; macOS 12+ is listed in its platform documentation). Its published integration guide describes:

- Inbound WSJT-X/JTDX/MSHV UDP QSO logging and status, using unicast or multicast.
- Inbound DXHunter remote-call packets.
- Outbound ADIF UDP event for each logged QSO.
- Outbound N1MM `RadioInfo` messages.
- Outbound frequency messages for PstRotator.
- CAT sharing through a Hamlib NET rigctl server or TCI server.
- CAT backends for FlexRadio/SmartSDR, Icom CI-V, Yaesu, Kenwood/Elecraft, Xiegu and TCI.

For ADIF Lint, OpsLog can both act as an incoming digital-mode/QSO source and generate known outbound ADIF/N1MM test traffic. It also provides a useful way to test multicast coexistence. Its macOS packaging and exact event schemas should be tested against the current release.

References: [OpsLog GitHub repository](https://github.com/GregTroar/OpsLog), [OpsLog wiki](https://github-wiki-see.page/m/GregTroar/OpsLog/wiki), [MacHamRadio macOS announcement (21 October 2026)](https://machamradio.com/blog/2026/10/21/opslog-now-available-for-macos/).

## 4. Digital-mode applications and companions

The primary integration principle is to connect to the decoder's event stream rather than create a separate connector for every companion display.

| Application | macOS status | Local interface | Data of interest | ADIF Lint approach |
|---|---|---|---|---|
| **WSJT-X** | Native macOS | UDP `2237`, optional multicast; secondary ADIF UDP/TCP forwarding | Heartbeat, status, decode, QSO logged, logged ADIF, WSPR decode, configuration and TX state | Core adapter; already supported for QSO events and decode feed |
| **WSJT-X Improved** | macOS builds | WSJT-X-compatible UDP | Same general weak-signal event stream | Reuse WSJT-X parser; verify version/schema behavior |
| **JTDX** | macOS builds | WSJT-X-compatible UDP | Decode/status/QSO events | Reuse WSJT-X adapter |
| **MSHV** | macOS port/build | WSJT-X-compatible UDP broadcast | Decode/status/logged contact events | Reuse WSJT-X parser; test its specific message variants |
| **JS8Call** | macOS builds | Modified WSJT-X UDP protocol plus JSON API messages; UDP/TCP options vary by build | Decode, status, messages and `LOG.QSO` ADIF event | Existing parser partly covers `LOG.QSO`; add dedicated listener/configuration if needed |
| **GridTracker / GridTracker2** | macOS | Consumes WSJT-X/JTDX; can forward to loggers using ADIF/N1MM/other formats | Decodes, spots and forwarded QSO events | Test outgoing ADIF/N1MM options; do not parse its UI/database unless needed |
| **JT-Bridge** | Native Mac | WSJT-X activity stream and logger handoff | CQ/callsign/DXCC monitoring and handoff | Usually no separate decoder adapter; ensure WSJT-X feed coexistence |
| **FTAlert** | Mac App Store application | Listens to WSJT-X/MSHV UDP; reads local ADIF history | Decode alerts and worked-before status | No dedicated QSO adapter; support multicast/coexistence |
| **iDigi** | Mac-focused app | Advertises integrations with N1MM-compatible applications; exact packet details require validation | Digital-mode and logging handoff | Packet-capture and validate |
| **fldigi** | Native macOS | XML-RPC TCP/HTTP, default `7362`; possible ADIF forwarding | RTTY/PSK/Olivia/CW and other decoded/transmitted text; modem status | XML-RPC adapter; test ADIF forwarding |
| **CocoaModem** | Native macOS | AppleScript support has existed; logging callback/script mechanisms | RTTY/PSK/MFSK/CW and related digital modes | Investigate AppleScript dictionary and current release |
| **MultiMode** | Native macOS | No current public live QSO socket confirmed | Multiple digital-mode decoders | Watchlist; investigate scripting/export |
| **DigiDecoder** | Mac App Store candidate | Public live API not confirmed | FT8/FT4/JS8/RTTY/SSTV/CW decode activity | Investigate before prioritizing |
| **WSPR Watch** | Mac utility | WSPR/PSK Reporter-related data | Beacon observations and propagation | Prefer direct WSPR.live/PSK Reporter integrations |
| **JT-Mapper** | Utility | No distinct public interface confirmed | Digital-mode station visualization | No dedicated connector unless a feed is documented |

### WSJT-X UDP protocol: central shared adapter

The WSJT-X network protocol is a serialized Qt data stream. Important message types include:

| Type | Name | ADIF Lint use |
|---:|---|---|
| 0 | Heartbeat | Source discovery and liveness |
| 1 | Status | Dial frequency, mode, TX/RX and operating state |
| 2 | Decode | Digital decode/spot feed |
| 3 | Clear | Clear decode display/state |
| 4 | Reply | Reply/selection information, where applicable |
| 5 | QSO Logged | Contact event; can be paired with Logged ADIF |
| 6 | Close | Source shutdown |
| 7 | WSPR Decode | WSPR activity |
| 8 | Logged ADIF | Complete ADIF QSO payload |
| 9+ | Additional/version-dependent messages | Preserve unknown types and track protocol version |

Use the full ADIF payload (message type 12 in modern protocol versions) when available; the compact QSO Logged message is useful for compatibility and field reconstruction. Pairing logic should avoid inserting both messages as duplicate QSOs.

**Multicast matters.** WSJT-X/JTDX/MSHV can be configured to send to a multicast group. Prefer multicast where supported so ADIF Lint does not compete with GridTracker, JTAlert, OpsLog or other listeners for one unicast UDP port. Provide clear setup instructions and a port-conflict diagnostic.

Reference: [WSJT-X source and protocol implementation](https://github.com/WSJTX/wsjtx).

### JS8Call

JS8Call is based on the WSJT-X network protocol but adds its own API messages. Its QSO log event can be represented as JSON with `type: LOG.QSO` and a `value` containing the ADIF record. Treat JS8Call as a related but distinct protocol family: share framing where possible, but retain a dedicated JSON parser and tests.

Reference: [JS8Call](https://github.com/JS8Call/JS8Call).

## 5. Logging applications

| Application | macOS status | Confirmed/likely integration path | Priority and notes |
|---|---|---|---|
| **MacLoggerDX** | Native Mac | UDP Log/Radio/Spot/Rotor/Lookup reports; N1MM-compatible UDP; AppleScript | P1; richest Mac-specific source. **Log and Radio Reports built** |
| **POTACAT** | macOS 12+, Windows, Linux | Sends QSOs as ADIF over UDP (2333), DXKeeper TCP (52001), WSJT-X UDP (2237) or N1MM UDP (12060); rigctld and flrig client | P1; **works with the Monitor's existing sources** |
| **Wavelog** (+ WaveLogGate) | Web app you host; WaveLogGate has macOS builds | HTTP API v1/v2; WaveLogGate: UDP 2333 in, UDP 2334 out ("UDP Emit"), WebSocket 54322 | P1; **upload built**; radio status and worked-before next |
| **RUMlogNG** | Native Mac | WSJT-X UDP; Fldigi-compatible and N1MM/TR4W-compatible UDP; CAT | P1; multiple protocols |
| **OpsLog** | Cross-platform with Mac support reported | WSJT-X-compatible UDP, ADIF UDP, N1MM XML, Hamlib/TCI | P1; test publisher and logger target |
| **CQRLOG** | Cross-platform/macOS build | N1MM-format UDP log forwarding | P2; verify current Mac build and packet payload |
| **iDigi** | Mac-focused | Advertised N1MM-compatible integrations | P2; validate packet-level compatibility |
| **Aether** | Native Mac candidate | Digital-mode and logger handoff; AppleScript/file mechanisms need validation | P3 |
| **HAMRS / HAMRS Pro** | macOS version | Advertises Hamlib, FLRig and WSJT-X integrations; ADIF import/export | P2 for radio/log workflow; no generic outgoing QSO socket confirmed |
| **KLog** | Cross-platform | Hamlib, DX cluster and logbook database/file | P3; investigate live QSO event interface |
| **JLog** | Cross-platform | CAT/DX cluster and logbook facilities | P3; investigate API/file/database access |
| **SkookumLogger** | Native Mac contest logger | Contest logging and radio integrations; no UDP QSO event format confirmed | P3; file/AppleScript investigation |
| **PulseQSO** | macOS/iOS candidate | Cloud sync and log export; no public socket API confirmed | Watchlist |
| **QSOMate** | macOS/iOS candidate | Logging and sync; no public local interface confirmed | Watchlist |
| **YAAM** | Mac ADIF management candidate | ADIF file operations | Watchlist; file workflow may be sufficient |
| **HamLog** | Multi-platform | Logging; portable log and ADIF workflows | Watchlist; verify current developer interface |
| **HamLog FD / FDS** | Multi-platform Field Day tools | Networked/server logging | P3; investigate local server protocol |
| **N3FJP loggers** | Primarily Windows; may be remote/LAN connected | Application Program Interface uses TCP server | Not native Mac target, but relevant if a Mac uses a Windows logger on LAN |
| **Log4OM** | Windows | UDP broadcasts and TCP/XML-RPC-style integrations; can be remote | Not native Mac target; useful interoperability source over LAN |

**Important distinction:** ADIF import/export support is not proof of live event delivery. Keep all entries without a publicly documented local interface in a candidate/watchlist state.

## 6. Radio, SDR, amplifier, and rotator applications

### Shared local radio interfaces

| Interface | Default port / transport | Data that may be available | ADIF Lint use |
|---|---|---|---|
| **Hamlib `rigctld`** | TCP `4532` | Frequency, mode, VFO, split, PTT and supported radio state | Core read-only rig adapter |
| **Hamlib `rotctld`** | TCP `4533` | Azimuth and elevation | Rotor panel and satellite context |
| **Hamlib `ampctld`** | TCP `4531` | Supported amplifier control/status | Optional station telemetry |
| **flrig XML-RPC** | TCP/HTTP, commonly `12345` | Frequency, mode, VFO and radio control/status | Read-only rig adapter |
| **fldigi XML-RPC** | HTTP/TCP, default `127.0.0.1:7362` | Modem state, RX/TX text and selected radio/modem functions | Digital-mode telemetry |
| **Flex SmartSDR API** | TCP `4992` | Radio command/status stream, slices, frequency/mode and discovery | Flex-specific adapter |
| **Gqrx remote control** | TCP `7356` | Frequency, demodulator mode, receiver state, DSP settings | Read-only SDR telemetry |
| **TCI** | WebSocket | Radio/slice/audio/spectrum-related state, depending on implementation | Generic WebSocket adapter |
| **KISS** | TCP or serial | AX.25 frames to/from a TNC | APRS/packet telemetry |
| **AGWPE** | TCP | Packet-radio frames and TNC status | APRS/packet telemetry |

Default ports can be changed. Read-only commands should be used where possible; a connection to a radio-control server is not automatically safe merely because it is local.

### Radio and SDR application inventory

| Application | macOS relevance | Interface / data | Priority |
|---|---|---|---|
| **SDR-Control for Icom** | Native Mac | Advertises CAT server and UDP logging; verify message schema and ports | P2 |
| **MacDoppler** | Native Mac | UDP satellite and rotor-related broadcasts; port `9932` cited in ecosystem documentation | P2 |
| **FlexRadio SmartSDR** | Network radio ecosystem; Mac clients exist | TCP `4992`; radio/slice status | P2 |
| **Gqrx** | Native Mac | TCP `7356` | P2 |
| **flrig** | Native Mac | XML-RPC TCP, commonly `12345` | P1 |
| **fldigi** | Native Mac | XML-RPC TCP/HTTP, `7362` | P1 |
| **Hamlib** | macOS builds | `rigctld`, `rotctld`, `ampctld` TCP servers | P1 |
| **openRig Console** | Native Mac candidate | ConnectRPC API and mDNS discovery; rigctld support | P3 |
| **SDRangel** | Cross-platform | Remote-control API | P3 |
| **dogparkSDR** | Native Mac Flex client | Likely shares FlexRadio ecosystem; verify actual interface exposed to third parties | P3 |
| **wfview** | Cross-platform Mac builds | Icom control; verify any server/API exposure | P3 |
| **FT-Control for Yaesu** | Native Mac candidate | Local radio control; public API not confirmed | Watchlist |
| **K4-Control for Elecraft** | Native Mac candidate | Local radio control; public API not confirmed | Watchlist |
| **FTDX10 Cockpit** | Native Mac candidate | Local radio control; public API not confirmed | Watchlist |
| **rtl_tcp SDR clients/servers** | Mac client/server ecosystem | RTL-TCP IQ stream, not QSO logging | P3/specialized |
| **Cocoa RTL Server** | Mac utility | Network SDR protocol bridging | P3/specialized |
| **Cat-relay** | Utility | Radio/SDR frequency and mode synchronization | Investigate |
| **SPE Expert Controller** | Mac application | Amplifier control via USB, serial or TCP/IP | P3; determine read-only telemetry availability |

### Port collision and protocol discrimination

UDP `9932` is used by more than one application/interface in this ecosystem:

- MacLoggerDX proprietary Log Report broadcast.
- MacDoppler satellite/rotor-related broadcasts.
- Fldigi-compatible logging interfaces used by logger applications, including RUMlogNG configurations.

Therefore:

1. Do not assume a port uniquely identifies a protocol.
2. Inspect the packet signature/content before dispatching to a parser.
3. Permit port overrides and multiple listener profiles where possible.
4. Warn when two local applications compete for the same unicast UDP port.
5. Support multicast or a local UDP fan-out/bridge as appropriate.

## 7. APRS, packet, and digital messaging

| Application / system | Interface | Potential ADIF Lint use | Priority |
|---|---|---|---|
| **QTH.app** | APRS network and radio/TNC data; exact local API needs validation | APRS station/position monitoring | P3 |
| **Xastir** | APRS-IS, KISS and TNC interfaces | Position and packet activity | P3 |
| **YAAC** | APRS-IS, KISS and TNC interfaces | Position and packet activity | P3 |
| **PocketPacket** | APRS over radio/Internet | Position and packet activity | Watchlist |
| **Dire Wolf** | KISS TCP and AGWPE | Local packet-radio frame source | P2 if APRS panel is planned |
| **Mobilinkd TNC** | KISS-oriented interface, depending on model/configuration | TNC/packet activity | P3 |
| **FreeDATA** | REST/network architecture | Digital messaging and connection activity | P3; validate local API and QSO semantics |
| **D-RATS** | D-STAR data/messaging ecosystem | Message/position activity | Watchlist |
| **Pat / Winlink clients** | Winlink workflows and local message files/services | Message and connection history | P3; no generic QSO feed assumed |
| **MacWinlink** | Native Mac-oriented Winlink workflow | Message/connection data | Watchlist pending supported interface |

For these systems, prefer protocol-level support (KISS/AGWPE) over application-specific parsing. Packet messages and APRS positions are not automatically ADIF QSOs; keep them as independent event types.

## 8. Protocol and endpoint matrix

| Protocol / adapter | Default endpoint | Known applications / senders | Status in ADIF Lint |
|---|---|---|---|
| WSJT-X binary UDP | UDP `2237` | WSJT-X, JTDX, MSHV, compatible JS8Call traffic, OpsLog | Existing; expand status/decode coverage and multicast setup |
| JS8Call JSON API | UDP/TCP per configuration/build | JS8Call | Parser partly present; add dedicated listener if needed |
| ADIF datagram | UDP `2333` in ADIF Lint | WSJT-X secondary server, GridTracker logger output, OpsLog and other forwarders | Existing |
| N1MM XML | UDP `12060` | N1MM Logger+, MacLoggerDX, CQRLOG, iDigi/compatible senders | Existing contact parser; extend message types |
| MacLoggerDX proprietary reports | UDP `9932` | MacLoggerDX | Built (Log and Radio Reports) |
| Fldigi-compatible ADIF/logging | Commonly UDP; port configurable and may be `9932` in some logger setups | RUMlogNG and compatible loggers | New parser after packet validation |
| DXKeeper / HRD logger commands | TCP `52001` in ADIF Lint; logger-specific endpoints vary | GridTracker and compatible tools | Existing partial parser |
| Hamlib `rigctld` | TCP `4532` | Hamlib-supported rigs; many loggers and digital-mode apps; POTACAT bundles one | Built (read-only: frequency, mode, PTT) |
| Wavelog API v1 | HTTPS to your server | Wavelog | Built (QSO upload) |
| Hamlib `rotctld` | TCP `4533` | Hamlib-supported rotators | New adapter |
| Hamlib `ampctld` | TCP `4531` | Hamlib-supported amplifiers | New adapter |
| flrig XML-RPC | TCP/HTTP `12345` commonly | flrig | New adapter |
| fldigi XML-RPC | HTTP/TCP `7362` | fldigi | New adapter |
| Flex SmartSDR | TCP `4992` | FlexRadio | New adapter |
| Gqrx remote control | TCP `7356` | Gqrx | New adapter |
| TCI | WebSocket | TCI-compatible radios/SDRs | New adapter |
| KISS | TCP or serial | Dire Wolf and TNCs | Secondary adapter |
| AGWPE | TCP | Dire Wolf and packet clients | Secondary adapter |

## 9. Recommended adapter architecture

### Normalize events, not applications

Use a canonical event model while retaining the original source and payload.

Suggested event types:

- `QsoAdded`
- `QsoReplaced`
- `QsoDeleted`
- `DigitalDecode`
- `DigitalStatus`
- `DigitalHeartbeat`
- `WsprDecode`
- `RigStateChanged`
- `DxSpotReceived`
- `RotorStateChanged`
- `AmplifierStateChanged`
- `AprsPacketReceived`
- `SatelliteStateChanged`

Every event should retain:

- `source_application`
- `protocol`
- `source_address` and source port
- `received_at_utc`
- `source_event_id`, when available
- `raw_payload` or a bounded/diagnostic representation
- parsed fields and parse status

For QSO events, retain the originating QSO ID so replace/delete messages can be applied accurately. Use duplicate suppression for protocols that emit both a compact `QSO Logged` and a full ADIF event for the same contact.

### Separate event capture from log mutation

The Monitor can receive and display events without automatically changing a log. Make delivery into the chosen ADIF file a distinct action/policy with:

- selected destination log;
- duplicate detection;
- field normalization;
- pending queue when the destination is unavailable;
- user-visible parse and delivery result;
- replace/delete handling only when source IDs can safely be mapped;
- audit trail identifying the source application.

### Read-only by default

The first station-telemetry implementation should query and display radio/rotor/amplifier state, not send CAT commands, PTT or TX requests. If control is ever added, it should be a separate feature with explicit per-device permissions and collision protection.

### Network and security behavior

- Bind to `127.0.0.1` by default whenever possible.
- Require explicit user configuration before listening on all interfaces or accepting remote sources.
- Support multicast for WSJT-X-family traffic.
- Make all ports configurable and show conflicts clearly.
- Bound datagram size, TCP clients, idle time and event rates.
- Keep credentials out of debug logs; local applications should not require cloud credentials for local telemetry.
- Distinguish local radio-control endpoints from passive event feeds.

## 10. Implementation roadmap

### Phase 1 — Logging and digital-mode coverage

1. Implement MacLoggerDX UDP `9932` parser: Log, Radio, Spot, Rotor and Lookup report families.
2. Extend N1MM XML parser for `RadioInfo` and spot/report messages, not just QSO add/replace/delete.
3. Implement/validate RUMlogNG Fldigi-compatible and N1MM/TR4W message variants.
4. Validate CQRLOG and iDigi output against the N1MM parser.
5. Use OpsLog as an interoperability test publisher for ADIF, WSJT-X and N1MM formats.
6. Improve WSJT-X multicast configuration and source coexistence diagnostics.

### Phase 2 — Station telemetry

1. Read-only Hamlib `rigctld` client.
2. Hamlib `rotctld` client.
3. fldigi XML-RPC adapter.
4. flrig XML-RPC adapter.
5. Flex SmartSDR status adapter.
6. Gqrx remote-control status adapter.

### Phase 3 — Advanced operating integrations

1. MacDoppler satellite/rotor telemetry.
2. TCI WebSocket.
3. SDR-Control for Icom packet validation and integration.
4. openRig ConnectRPC and SDRangel API evaluation.
5. KISS/AGWPE/APRS packet monitoring.

## 11. Validation and test plan

For each application/protocol, capture or generate representative packets and test:

- Valid, malformed, truncated and version-mismatched messages.
- Multiple instances/senders and source identification.
- Unicode names, comments and ADIF text.
- Time zones, UTC conversion and seconds precision.
- Frequency units (Hz, kHz, MHz and protocol-specific 10-Hz units).
- Mode/submode normalization (for example FT4/FT8 and USB/LSB).
- Missing grid, report, operator callsign or station profile fields.
- Duplicate QSO events and the WSJT-X QSO Logged/Logged ADIF pair.
- QSO replace/delete and stable source ID mapping.
- TCP reconnect, idle timeout and partial-message framing.
- Multicast and port-conflict behavior.
- A sender that emits decodes but never logs a QSO.
- Read-only enforcement for rig, amplifier and rotator connections.

Create a protocol fixture corpus with sanitized packet captures and expected normalized events. Keep an explicit compatibility table by application version, OS version, protocol version and test date.

## 12. Reference links

### Discovery and Mac application catalogs

- [MacHamRadio](https://machamradio.com/) — Mac amateur-radio software and hardware directory.
- [Mac App Store](https://www.apple.com/app-store/) — verify current availability, seller and OS requirements for Mac-only apps.

### Digital modes and logging

- [WSJT-X project](https://wsjt.sourceforge.io/wsjtx.html)
- [WSJT-X GitHub source](https://github.com/WSJTX/wsjtx)
- [MSHV project](https://www.lz2hv.org/)
- [JS8Call project](https://js8call.com/)
- [fldigi project and documentation](https://sourceforge.net/p/fldigi/wiki/)
- [GridTracker](https://gridtracker.org/)
- [MacLoggerDX](https://www.dogparksoftware.com/MacLoggerDX.html)
- [RUMlogNG](https://www.dl2rum.de/rumsoft/RUMlogNG.html)
- [HAMRS](https://hamrs.app/)
- [QLog](https://github.com/foldynl/QLog)

### Radio and network protocols

- [Hamlib](https://hamlib.github.io/)
- [Hamlib documentation](https://hamlib.github.io/manuals/)
- [flrig](https://www.w1hkj.com/flrig-help/)
- [FlexRadio SmartSDR API documentation](https://flexradio.github.io/)
- [Gqrx](https://gqrx.dk/)
- [TCI protocol](https://github.com/ExpertElectronics/TCI)
- [Dire Wolf](https://github.com/wb2osz/direwolf)
- [KISS protocol overview](https://www.ax25.net/kiss.aspx)

### ADIF Lint implementation references

- [ADIF Lint repository](https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint)
- [Monitor listener implementation](https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/blob/master/src/plugin/Monitor.mm)
- [Capture protocol definitions](https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/blob/master/src/core/adif_capture.h)
- [PotaSpotHunter MacLoggerDX UDP example](https://github.com/gregorywright/PotaSpotHunter)
- [Wireshark WSJT-X/MSHV dissector](https://github.com/filipjonckers/wireshark-wsjtx-mshv-2237-dissector)

---

*This is an engineering discovery and prioritization document, not a certification that every listed application is actively maintained or exposes a stable public interface. Before shipping an adapter, verify the current macOS build, developer documentation, protocol version, data-use terms and actual packet/API behavior.*
