# ADIF destination requirements: what services and loggers actually enforce

Research for ADIFLint rule design (layers 2 and 3). Compiled 2026-11-20.

Purpose: find the minimum-record and combination rules that real importers enforce, so layer 2 (record rules) and layer 3 (completeness profiles) are grounded in observed behavior and not opinion.

## How to read this

Each finding is tagged with its evidence quality:

- **[doc]** official documentation of the service or logger
- **[src]** read directly from the project's source code (default branch, 2026-11-20)
- **[2nd]** secondary source (forum post, third-party vendor note); treat as a lead to verify

Outcome kinds matter as much as the rule. An importer can **reject** a record, **silently drop** it, **silently alter** it, or **warn and keep** it. Silent drops and silent alterations are the cases a linter adds the most value on, because the user gets no feedback from the destination.

## 1. The consensus core

ADIF itself requires no fields; a record need not even be a QSO. The spec's Resources document gives only a guideline for a QSO record: QSO_DATE, TIME_ON, CALL, BAND or FREQ, MODE, and adds that when one field's meaning depends on another (STATE on DXCC), both should be present. [doc]

Every destination examined enforces some form of that same five-item core:

| Destination | CALL | QSO_DATE | TIME_ON | BAND / FREQ | MODE | Evidence |
|---|---|---|---|---|---|---|
| LoTW (TQSL) | required | required | required | BAND or FREQ; band derived from FREQ | required, must map via ADIFMAP | [doc] |
| Club Log | used; skipped if under 3 chars | invalid date is an error | used | unsupported band skipped; unmappable FREQ with no BAND is an error | unknown mode kept as "digital" with warning | [doc] |
| QRZ Logbook API | required | required | required | band required | required | [doc] (tag names not listed) |
| POTA | required | required, future dates rejected | required, HHMM or HHMMSS | BAND required (with units) | MODE or SUBMODE; SUBMODE wins | [doc] |
| Wavelog | rejected if empty or invalid chars | rejected if invalid | **defaults to 00:00:00 if missing** | BAND, or derived from FREQ; rejected if neither or band not configured | **not rejected if missing** | [src] |
| Cloudlog | same lineage as Wavelog; fewer checks | | | BAND or FREQ | | [src] |
| QLog | required | valid start time required | valid start time required | BAND, or derived from FREQ | required | [src] |
| GMA (cqgma.org) | required | required | required | BAND or FREQ | required | [doc] |

Takeaways:

- The five-item core is safe as the default "QSO completeness" rule. Severity should be warning in a no-profile context (the spec requires nothing) and error under any destination profile.
- BAND/FREQ must be modeled as an either-or group, with a consistency check when both are present. POTA is the exception that asks for BAND explicitly.
- MODE handling is the least uniform item: reject (LoTW), relabel (Club Log), accept empty (Wavelog), accept SUBMODE in its place (POTA).

## 2. Own-station identity

This is the largest source of rejections that the spec says nothing about. Importers validate the record against context held outside the file.

| Destination | Rule | Outcome | Evidence |
|---|---|---|---|
| LoTW | STATION_CALLSIGN checked against the signing certificate; OPERATOR is used as the over-the-air call only when STATION_CALLSIGN is absent | consistency failure | [doc] |
| LoTW | MY_DXCC, MY_STATE, MY_CNTY, MY_GRIDSQUARE, MY_VUCC_GRIDS, MY_CQ_ZONE, MY_ITU_ZONE checked against the selected station location; MY_STATE must be the subdivision code, not a name | consistency failure | [doc] |
| LoTW | QSO date/time must fall inside the certificate's date range | reject | [doc] |
| QRZ | one logbook serves one callsign, every character significant (XX1XX vs XX1XX/M); QSO must fall in the logbook's date range | reject | [doc] |
| Wavelog | STATION_CALLSIGN must equal the station location's callsign (filled from the profile when absent) | reject, "critical" | [src] |
| Wavelog | MY_GRIDSQUARE must match the station location's locator when both are set | reject, "critical" | [src] |
| Cloudlog | STATION_CALLSIGN must equal the station profile's callsign | reject | [src] |
| Club Log | CALL equal to the station callsign | silent drop | [doc] |
| POTA | STATION_CALLSIGN or OPERATOR required; club activations need the club call in STATION_CALLSIGN plus OPERATOR | required | [doc] |

Takeaways:

- Either-or group: STATION_CALLSIGN | OPERATOR, with STATION_CALLSIGN preferred.
- The linter needs a **station context** input (callsign, grid, DXCC, subdivision, valid date range) separate from the file. Without it these rules cannot run; with it they catch the most common real-world rejections.
- Log-level rule: STATION_CALLSIGN or MY_GRIDSQUARE changing mid-file is a warning in general and an error under single-station profiles (Wavelog, QRZ, a POTA activation file).

## 3. Satellite and propagation

| Destination | Rule | Evidence |
|---|---|---|
| LoTW | PROP_MODE=SAT requires SAT_NAME; SAT_NAME must be omitted when PROP_MODE is not SAT; SAT_NAME must be a name TQSL knows | [doc], [2nd] for the name list |
| Swisslog | PROP_MODE=SAT and SAT_NAME are the mandatory pair; SAT_MODE is not used | [2nd] forum, developer reply |
| eQSL | uses SAT_MODE; supplying SAT_MODE forces PROP_MODE to SAT; BAND overrides a conflicting SAT_MODE | [2nd] quoted from eQSL's spec page |
| Club Log | satellite, maritime mobile and aeronautical mobile QSOs kept with a warning | [doc] |
| Wavelog, QLog | SAT_NAME is part of the duplicate key | [src] |
| POTA, eQSL | BAND is the transmit (uplink) band for cross-band QSOs | [doc] POTA, [2nd] eQSL |

Layer 2 candidate: `PROP_MODE=SAT <=> SAT_NAME present` as a bidirectional rule. This is the clearest cross-field rule with broad agreement.

## 4. Callsign syntax

| Destination | Rule | Evidence |
|---|---|---|
| LoTW | A-Z, 0-9, "/" only; at least one letter and one digit; 3 to 20 chars; no leading or trailing "/"; no leading 0; leading 1 only as 1A, 1M, 1S | [doc] |
| POTA | A-Z, 0-9, "/" only, for CALL, STATION_CALLSIGN and OPERATOR | [doc] |
| Wavelog | A-Z, 0-9, "/", "-"; 1 to 30 chars | [src] |
| Club Log | under 3 chars, the literal "ERROR", or a leading "!" silently dropped; SWL calls and calls with no DXCC mapping are errors | [doc] |

The strictest common set is LoTW's. Wavelog's allowance of "-" is an outlier.

## 5. Date and time

- Club Log: QSOs before 1945 are errors; QSL dates in the future are warnings. [doc]
- POTA: future QSO_DATE rejected. [doc]
- LoTW, QRZ: date must fall inside an external validity range (certificate, logbook). [doc]
- Wavelog: missing TIME_ON silently becomes 00:00:00; missing TIME_OFF is set equal to TIME_ON; TIME_OFF earlier than TIME_ON with no QSO_DATE_OFF is read as next day. [src]
- LoTW ignores TIME_OFF. [doc]
- zLog exports TIME_ON as HHMM and writes TIME_OFF equal to TIME_ON. [src]

## 6. Duplicate definitions

There is no shared definition, so the duplicate rule must be parameterized per profile.

| Destination | Key | Window | Evidence |
|---|---|---|---|
| Club Log | identical QSO | 30 seconds, silent drop | [doc] |
| QRZ | call, mode, band, date/time | +/- 30 minutes | [doc] |
| Wavelog | call, station callsign, band, mode (+ PROP_MODE and SAT_NAME for satellite) | +/- 15 minutes | [src] |
| Cloudlog | call, station callsign, band, mode | (same lineage) | [src] |
| QLog | call, mode, band, start time, SAT_NAME | exact | [src] |
| LoTW | call, date, time to the second, band, mode: a match updates, a mismatch creates a new QSO | exact | [doc] |
| LoTW QSL matching | both sides' times | +/- 30 minutes | [doc] |

Important false-positive case: Ham2K PoLo deliberately writes one QSO as several ADIF records (park-to-park with multiple parks, county-line operations), each offset by one second and differing only in reference fields. [src] A naive duplicate rule would flag these; Club Log's 30-second rule would silently drop all but one.

## 7. POTA specifics

- MY_SIG=POTA with MY_SIG_INFO (park reference, prefix-hyphen-number); SIG=POTA with SIG_INFO for park-to-park; MY_STATE to locate parks spanning subdivisions. The uploader prompts when these are missing or invalid. [doc]
- The official ADIF reference does not mention MY_POTA_REF or POTA_REF. Several vendors (Ham Radio Deluxe, MacLoggerDX, POTA File Cleaner) state that pota.app does not yet read them and that SIG/SIG_INFO must also be written. [2nd] Unverified against pota.app itself; worth a test upload.
- QLog's POTA export copies MY_POTA_REF/POTA_REF into the SIG fields, expands multi-park values into one record per park, and writes one file per park named station_callsign@park-yyyymmdd. [src]
- Layer 2 candidates: MY_SIG_INFO requires MY_SIG; SIG_INFO requires SIG; MY_POTA_REF and MY_SIG_INFO should agree when both present. Profile rule (POTA): if MY_POTA_REF is present, MY_SIG/MY_SIG_INFO must be too.

## 8. Exporter quirks worth tolerating in "as received" mode

| Source | Behavior | Lint consequence | Evidence |
|---|---|---|---|
| zLog | header is a comment line and `<eoh>` only: no ADIF_VER, no PROGRAMID | version must be inferable or defaulted | [src] |
| zLog | OPERATOR written, STATION_CALLSIGN not; TIME_OFF equals TIME_ON | own-station either-or group; do not flag zero-duration QSOs | [src] |
| PoLo | when frequency is unknown, FREQ is synthesized from the band; when mode is unknown, MODE defaults to SSB | FREQ on a band's nominal value is not evidence of the real frequency; cannot be detected reliably, document only | [src] |
| PoLo | non-ASCII characters escaped to entities, so length counts stay ASCII-safe | entity sequences in ADI string fields are informational, not errors | [src] |
| PoLo | declares ADIF_VER 3.1.5 | version-aware tables | [src] |
| Wavelog | a MODE value that is really a submode (legacy exports) is remapped to its parent mode; MODE longer than 12 chars is silently blanked | "MODE holds a submode value" is a fixable warning | [src] |
| Wavelog docs | length specifier must exactly match content length; every record must end with EOR | layer 0 | [doc] |
| Club Log | records not separated by EOR are silently dropped | layer 0 | [doc] |

## 9. Design implications

1. **Three either-or groups** cover most completeness variation: BAND | FREQ, STATION_CALLSIGN | OPERATOR, MODE | SUBMODE (POTA only). The rule language needs a first-class "at least one of" construct.
2. **Station context is a required input** for profile linting. Model it as an object passed to the engine, with rules declaring that they need it and reporting "not evaluated" when it is absent.
3. **Duplicate detection is a profile parameter** (key fields plus time window), with an exemption when records differ in reference fields.
4. **Each profile rule records its outcome kind** (reject, silent drop, silent alter, warn). Diagnostics should say what the destination will do, for example "Club Log will silently discard this record".
5. **Spec-level layer 2 rules** (apply with no profile) supported by this research:
   - PROP_MODE=SAT if and only if SAT_NAME is present
   - BAND and FREQ agree when both present; same for BAND_RX and FREQ_RX
   - SUBMODE belongs to MODE; MODE does not hold a submode value
   - MY_SIG_INFO requires MY_SIG; SIG_INFO requires SIG
   - STATE requires DXCC; MY_STATE requires MY_DXCC; values are subdivision codes
   - TIME_OFF before TIME_ON requires QSO_DATE_OFF or is read as next day
   - CALL differs from STATION_CALLSIGN
6. **Profile-only rules** (never shown as spec violations): five-item core as error, callsign character sets, date floors and ceilings, station identity matches, MODE mappable to the destination's mode list.

## 10. Gaps and items to verify

- **eQSL**: the official ADIF content specification page could not be retrieved in this session; eQSL findings rest on secondary quotations. Needs a direct read.
- **QRZ**: the API guide names required attributes but not ADIF tags or failure reason codes. Needs empirical testing against the API.
- **Swisslog**: closed source; only help pages and forum replies were available. Its importer relies on a user-editable field assignment table.
- **POTA and MY_POTA_REF/POTA_REF**: current pota.app behavior unconfirmed by an official source.
- **TQSL**: the documented rules should be cross-checked against TQSL's source and its config.xml (mode map, satellite names, band limits).
- **Not yet examined**: Log4OM (forum evidence says it rejects records with no band or frequency), DXKeeper, N1MM, HRD, SOTA database, WWFF.

## Sources

- ADIF 3.1.6 Resources (minimum fields, XSD limitations): https://adif.org/316/ADIF_316_Resources.htm
- LoTW developer information, submitting QSOs: https://lotw.arrl.org/lotw-help/developer-submit-qsos/
- LoTW, submitting QSOs: https://lotw.arrl.org/lotw-help/submitting-qsos/
- Club Log, why some QSOs are skipped: https://clublog.freshdesk.com/support/solutions/articles/53207-why-does-club-log-skip-some-qsos-
- Club Log, which ADIF fields are used: https://clublog.freshdesk.com/support/solutions/articles/53202-which-adif-fields-does-club-log-use-
- QRZ Logbook API developer guide: https://qrz.com/docs/logbook/QRZLogbookAPI.html
- QRZ, importing from an ADIF file: https://www.qrz.com/docs/logbook30/adif-import
- POTA ADIF technical reference: https://docs.pota.app/docs/activator_reference/ADIF_for_POTA_reference.html
- Wavelog ADIF import/export docs: https://docs.wavelog.org/user-guide/logbook/adif-import-export/
- Wavelog import troubleshooting: https://docs.wavelog.org/troubleshooting/adif-cant-import/
- Wavelog source, application/models/Logbook_model.php (import, import_check, is_valid_callsign): https://github.com/wavelog/wavelog
- Cloudlog source, application/models/Logbook_model.php: https://github.com/magicbug/Cloudlog
- QLog source, logformat/LogFormat.cpp and PotaAdiFormat.cpp: https://github.com/foldynl/QLog
- Ham2K PoLo source, src/tools/qsonToADIF.js: https://github.com/ham2k/app-polo
- zLog source, zlog/UzLogQSO.pas: https://github.com/jr8ppg/zLog
- Swisslog forum, satellite import: https://swisslogforwindows.com/forum/printthread.php?tid=1099
- Swisslog forum, eQSL SAT_MODE: https://www.swisslogforwindows.com/forum/showthread.php?tid=734
- Ham Radio Deluxe POTA logging note: https://www.hamradiodeluxe.com/features/logbook/pota-logging/
- GMA ADIF upload help: https://cqgma.org/help/adif.php
