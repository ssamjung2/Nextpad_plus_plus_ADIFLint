# ADIF Lint: Online Amateur Radio Websites and API Integrations

**Purpose:** Inventory major online amateur-radio services and machine-readable interfaces that ADIF Lint could use to synchronize logs, retrieve/report spots, collect propagation and solar data, verify QSOs, track award status, resolve callsigns, and support contest/satellite/APRS operating workflows.

**Prepared:** 6 November 2026  
**Project:** [ADIF Lint for Nextpad++](https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint)

> **Status and evidence note:** “Documented API/feed” means the service publishes an API, feed, protocol or developer reference. “Partial/limited” means a useful interface exists but is incomplete, account-restricted, subject to approval, or does not cover all advertised website features. “Investigate” means a website is valuable but no stable, supported third-party API was confirmed. Website functionality should not be mistaken for an API. Verify current terms, limits and endpoint schemas before release; online services change.

## Contents

- [1. Integration goals and provider categories](#1-integration-goals-and-provider-categories)
- [2. Logbook synchronization and QSL services](#2-logbook-synchronization-and-qsl-services)
- [3. Newer cloud logbooks and platforms](#3-newer-cloud-logbooks-and-platforms)
- [4. DX clusters, spot aggregators, and activity networks](#4-dx-clusters-spot-aggregators-and-activity-networks)
- [5. Solar, space-weather, and HF propagation](#5-solar-space-weather-and-hf-propagation)
- [6. Callsign lookup, DXCC, and station information](#6-callsign-lookup-dxcc-and-station-information)
- [7. Award status, QSO matching, and verification](#7-award-status-qso-matching-and-verification)
- [8. Contest, DXpedition, satellite, and APRS data](#8-contest-dxpedition-satellite-and-aprs-data)
- [9. Services to monitor without scraping](#9-services-to-monitor-without-scraping)
- [10. Proposed ADIF Lint provider architecture](#10-proposed-adif-lint-provider-architecture)
- [11. Security, rate limits, licensing, and data provenance](#11-security-rate-limits-licensing-and-data-provenance)
- [12. Recommended implementation roadmap](#12-recommended-implementation-roadmap)
- [13. Reference links](#13-reference-links)

---

## 1. Integration goals and provider categories

ADIF Lint's online-services layer should provide a common integration point for:

1. **Logbook synchronization:** Import/export QSOs, incremental synchronization, updates/deletes, and conflict handling.
2. **QSL synchronization:** Send and receive electronic QSLs, reconcile confirmations and dates, and preserve provider-specific states.
3. **Live operating data:** Retrieve and submit DX, RBN, POTA/SOTA/WWFF and other activity spots.
4. **Propagation intelligence:** Solar flux, sunspot number, Kp/A-index, solar wind, aurora, ionospheric MUF/foF2, measured reception reports, and band predictions.
5. **Callbook and entity enrichment:** Callsign, operator name, QTH, grid, coordinates, DXCC, CQ/ITU zones and QSL details.
6. **Awards and verification:** Official award credit, electronic QSL confirmation, independently matched QSOs, and platform-specific award progress.
7. **Operating reference data:** Contest schedules, DXpeditions, satellite catalogues/transponders/passes and APRS station positions.

### Priority definitions

| Priority | Meaning |
|---|---|
| **P1 — Build first** | Strong utility, documented interface, broad adoption or foundational data value. |
| **P2 — Strong expansion** | Valuable API/platform but narrower use, additional validation, account access or policy work needed. |
| **P3 — Investigate** | Valuable website or emerging API; stability, terms, access or adoption need verification. |
| **Watchlist** | No supported API confirmed; do not scrape or depend on undocumented browser requests. |

## 2. Logbook synchronization and QSL services

### Summary matrix

| Provider | Interface | Data/actions | Authentication / caveat | Priority |
|---|---|---|---|---|
| **ARRL Logbook of The World (LoTW)** | HTTPS report and upload interfaces; ADIF; TQSL-signed upload | Upload logs, retrieve QSO/QSL reports, retrieve DXCC credit records | LoTW credentials for queries; digitally signed TQSL upload | P1 |
| **QRZ Logbook** | HTTPS API; ADIF | Fetch, insert, update, delete, status and incremental log retrieval | Per-logbook API key; access/subscription requirements differ by operation | P1 |
| **QRZ XML Callbook** | XML API | Callsign, operator and station profile lookup | QRZ subscription/API access | P1 |
| **eQSL.cc** | HTTPS logger interfaces; ADIF downloads | Upload QSOs; download InBox/OutBox; validate eQSL; retrieve card images | Account credentials; account/feature restrictions | P1 |
| **Club Log** | HTTPS PHP endpoints; ADIF; JSON for some public data | Batch and real-time uploads, log matching, OQRS matching, Most Wanted list | API key and application password for account features; batch/real-time paths differ | P1 |
| **World Radio League (WRL)** | Versioned REST API; bulk ADIF import | Create/list/get/update/delete contacts; bulk imports | User API key; current public API does not document a general spots/award API | P2 |
| **HamQTH** | REST API v2; JSON/XML | Callbook, DX/RBN spots, QSO verification, log upload/update, rig on-air status, solar indices | Login/token; free developer use with attribution; endpoint-specific polling guidance | P1 |
| **Wavelog** | Versioned REST API v2; JSON/ADIF | QSO list/get/create/update/delete, incremental log sync, station/logbook/statistics/QSL resources | Self-hosted URL and API token; API version differences matter | P1 |
| **Cloudlog** | API/ADIF interfaces related to Wavelog ancestry | Log synchronization and station/logbook data | Verify version and endpoint compatibility independently | P2 |
| **POTACAT** | REST API, ADIF import/export, webhooks | QSO CRUD, bulk import/export, near-real-time change notifications | API key; cloud logger, not POTA award authority | P2 |
| **ClubsOTA** | REST API v1, SSE | Spots, parks, schedules, ADIF upload, personal logs and club-award progress | Public and authenticated routes; separate independent award system | P2 |
| **eQSL.info** | REST API v1, webhooks | QSO CRUD, bulk QSO create, ADIF import/export, matching, awards and certificates | Bearer API key; new/separate service, validate adoption and award semantics | P3 |
| **DxQSO.net** | REST API | QSO upload/download, JSON and ADIF, incremental download | Application/vendor token plus station token; confirm production access | P3 |
| **HRDLOG.net** | Upload/online logbook interfaces | QSO upload and on-air status features | Public general-purpose read/update API not fully verified | P3 |
| **QRZCQ** | Supported XML callbook API; beta/alpha JSON interfaces; log upload | Callbook and some account/log features | XML is the officially supported API; other interfaces are experimental | P3 |
| **HamRadioList.com** | Website features; public developer API not confirmed | Cloud log, QRZ sync, DX cluster, solar/propagation and remote rig features | Request developer access; do not scrape private browser endpoints | P3 |

### 2.1 Logbook of The World (LoTW)

**Role:** Highest-priority source for ARRL electronic QSL status and official LoTW award-credit information.

Common interfaces include:

- QSO/QSL report: `https://lotw.arrl.org/lotwuser/lotwreport.adi`
- QSL card/credit report family: `https://lotw.arrl.org/lotwuser/logbook/qslcards.php` (DXCC credits: `login`, `password`, optional `entity`; ADIF with the DXCC record in the header and one record per credit, `APP_LoTW_CREDIT_GRANTED` and `CREDIT_GRANTED`, ending `APP_LoTW_EOF`; an HTML page when it fails; [developer page](https://lotw.arrl.org/lotw-help/developer-query-dxcc-credits/), read 2026-11-07. ADIF Lint's Awards reads it.)
- Upload: `https://lotw.arrl.org/lotw/upload` (signed upload workflow)

Capabilities:

- Retrieve QSOs accepted by LoTW.
- Retrieve received QSL confirmations.
- Identify QSOs not yet matched/confirmed.
- Retrieve DXCC credit records separately from ordinary QSL matches.
- Submit ADIF through TrustedQSL/TQSL-signed files.

Authentication and operation:

- Queries use the operator's LoTW credentials and report parameters.
- Uploads require a valid digital signature generated with TrustedQSL/TQSL; do not implement a shortcut that bypasses this signing model.
- Use incremental query parameters/timestamps where supported; persist cursors carefully.
- Treat QSL receipt and DXCC award credit as different states. A LoTW QSL does not necessarily mean the operator has applied for or received DXCC credit.

**ADIF Lint opportunity:** Dedicated LoTW provider with separate QSO/QSL and DXCC-credit sync, visible query previews, and explicit TQSL handoff for uploads.

References: [ARRL LoTW](https://lotw.arrl.org/lotwuser/default), [TrustedQSL](https://www.arrl.org/tqsl-download), [ARRL LoTW help](https://www.arrl.org/logbook-of-the-world).

### 2.2 QRZ Logbook API

**Role:** Strong two-way cloud-log integration and a separate QRZ callbook lookup integration.

Logbook API endpoint:

`POST https://logbook.qrz.com/api`

**The guide** (*QRZ Logbook API Developer Guide*, qrz.com/docs/logbook/QRZLogbookAPI.html, "last updated March 7, 2025"; read 8 November 2026 from a copy the user saved, since the site refuses programs):

- **Interface.** Requests are name=value pairs in a URL-encoded HTTP POST, and replies come back the same way. Every request needs `KEY` and `ACTION`. "The server will reject requests containing unrecognized parameters". QSOs go as ADIF in `ADIF=`.
- **Identification.** "All applications accessing the Logbook API *MUST* provide an identifiable user agent header". For distributed applications, the guide suggests the form `ApplicationName/1.20.2112`. Requests without one, or with a generic one such as `python-requests`, "could be subject to rate limiting or other restrictions". It must be 128 characters or less. ADIF Lint sends `ADIFLint/<version>` with every request, account checks included. No rate limit is published.
- **The documented actions are `INSERT`, `DELETE`, `STATUS` and `FETCH`; there is no UPDATE.** All four are marked "subscription required".
  - `INSERT` "inserts one record". `OPTION=REPLACE` overwrites a duplicate, and the reply is `RESULT=REPLACE`. The guide's warning: "This WILL overwrite confirmed QSOs with the supplied unconfirmed QSO until the new QSO data is verified as a match".
  - `DELETE` takes `LOGIDS`, with no undo.
  - `STATUS` reports the book: totals, owner, dates and the like. It returns FAIL "if the Access Key is invalid".
  - `FETCH` takes comma-separated `OPTION`s: `ALL`, `DXCC:`, `BETWEEN:start+end`, `MODSINCE:date`, `AFTERLOGID:` ("greater than or equal"), `BAND:`, `MODE:`, `CALL:`, `LOGIDS:`, `MAX:`, `TYPE:ADIF|LOGIDS` and `STATUS:CONFIRMED|ALL`. The guide recommends paging with `MAX:250,AFTERLOGID:0`, then the highest `APP_QRZLOG_LOGID` + 1, until a short page. With `ALL`, only `TYPE` and `STATUS` may be added.
- **Results.** `RESULT` is `OK`, `FAIL` (with `REASON`), `AUTH` ("API Access lacked sufficient privileges for the operation"), or action-specific: `REPLACE` for INSERT, `PARTIAL` for DELETE. The guide gives no `REASON` wording. ADIF Lint recognises a duplicate by "duplicate" in the reason, as other projects do ("Unable to add QSO to database: duplicate"); that text is not from the guide.
- **Logbooks.** Each logbook has a `bookid` (never sent; the access key stands for it). "A given QRZ logbook serves just one callsign": `XX1XX` and `XX1XX/M` "each require their own logbook". A logbook has a date range, and "QSO reports that are received outside the configured date range will be rejected".

**Authentication:** a per-logbook API access key, shown to the user on the QRZ website. Treat keys as credentials that grant access to the logbook, including DELETE.

Keep QRZ XML Callbook separate from QRZ Logbook in the provider architecture:

- QRZ Logbook: QSO data and QSL status.
- QRZ XML Callbook: callsign/operator lookup.

**ADIF Lint opportunity:** Incremental two-way synchronization, local/remote diff preview, confirmation updates, callsign lookup and duplicate/conflict detection.

References: [QRZ Logbook](https://logbook.qrz.com/), [QRZ XML subscription/API information](https://www.qrz.com/page/xml_data.html).

### 2.3 eQSL.cc

**Role:** Electronic QSL exchange, InBox/OutBox synchronization and confirmation reconciliation.

The eQSL logger interfaces support:

- Uploading QSOs using ADIF-oriented logger interfaces.
- Downloading received eQSLs (InBox) and sent eQSLs (OutBox).
- Retrieving/validating eQSL information.
- Retrieving QSL card images where available.
- Member/AG information useful for callsign lookup enrichment.

**Authentication:** Account credentials and service-specific rules. Verify the current developer/real-time logger instructions before shipping.

**ADIF Lint opportunity:** Separate `EQSL_QSL_SENT`, `EQSL_QSLSDATE`, `EQSL_QSL_RCVD` and `EQSL_QSLRDATE` reconciliation; show card images as supplemental evidence.

Reference: [eQSL.cc](https://www.eqsl.cc/).

### 2.4 Club Log

**Role:** DX-oriented logbook, matching, OQRS and entity-rarity intelligence.

Relevant documented endpoint families include:

- `putlogs.php` — batch ADIF uploads.
- `realtime.php` — individual QSO uploads.
- `getmatches.php` — find new log matches.
- `checklog.php` — check whether a QSO appears in the two submitted logs.
- `getoqrsmatches.php` — OQRS matching.
- `mostwanted.php?api=1` — public JSON DXCC Most Wanted rankings.

**Authentication:** API key/application password for account features; public ranking data may not require a key.

Important implementation notes:

- Batch and real-time uploads are different workflows. Do not repeatedly send tiny files to the batch interface if the real-time endpoint is intended.
- Log matching uses a time tolerance (documented around ±15 minutes in the researched interface); it is an independent log match, not an electronic QSL or official award credit.
- Retain match provenance, match tolerance and provider result.

**ADIF Lint opportunity:** DXCC rarity overlays, OQRS reconciliation, independent matching and account log synchronization.

**The REST API (read 2026-11-08; knowledge base updated 2026-10-30).** Club Log's PHP endpoints are now its "Legacy
API", which "is only used by older integrations, and is not available for new projects"; legacy API keys are no longer
issued ("An API key is not required to use Club Log, and one is not issued on request"). The REST API at
`https://clublog.org/api/v1`:

- **Auth:** a token each user makes under Settings, API (shown once, beginning `cl_`), sent as
  `Authorization: Bearer cl_...`; up to ten per account; a Test mode token validates writes without storing them.
  Requests must carry a User-Agent "which can be uniquely mapped to the owner of the code".
- **Limits:** "60 requests in a minute and 1,000 requests in a UTC day, for the account" (shared by every program the
  user runs); file uploads at most five in any five minutes and ten waiting; 429 with `Retry-After` (about 60 s for the
  minute, until UTC midnight for the day, 300 s for uploads); `X-RateLimit-*` headers cover the minute.
- **QSOs:** `POST /qso` (one, JSON or one ADIF record: 201 `created` with a `qsoid`, 200 `duplicate` or `updated`, 422
  refused) "for a contact just made... not the way to send a backlog"; `POST /qso/batch` (1 to 100, one request, a result
  each); `DELETE /qso/{qsoid}` and `POST /qso/deletions` (up to 100).
- **Files:** `POST /logs/{call}/uploads` (multipart `file`, `.adi`/`.adif`; 202 queued; 409 the same file within three
  days), polled at `GET /logs/{call}/uploads/{id}`.
- **Reading:** `POST /logs/{call}/adif-export` (each record with `APP_CLUBLOG_QSOID`); `GET /logs/{call}/dxcc-matrix`.
- **Errors:** `{"error":{"code","message","details"}}`; "Do not retry a 401 in a loop"; after a 500, "Do not immediately
  repeat a write".

**ADIF Lint uses the REST API only** (since 2026-11-08; the legacy key account was removed, as ADIF Lint is new and
has no users of it to carry over). The Club Log account holds the user's token (Keychain service "ADIF Lint: Club Log
token", apart from the password the old upload kept, so that password is never sent as a token), and Settings tests it
with `GET /me/usage?days=1`, a read. Upload to Club Log sends `POST /qso/batch` with up to 100 `{"call", "adif"}`
objects, a second apart, and marks each QSO from its own result. Two more points come from the pages, read 2026-11-08,
in prose only: a test-mode token answers `created` with `qsoid` null and `test_mode` true, and a batch answers
`results`, one each with `status` and `qsoid`. ADIF Lint marks nothing it can't read as stored. The pages show no JSON
for these replies, and the OpenAPI reference (clublog.org/api/docs) is read while signed in, so these key names are
checked only against the prose. Not used yet: `POST /qso` for single contacts (Sync's as-logged sends), deletes,
the file upload and `adif-export`.

Reference: [Club Log](https://clublog.org/), [REST API knowledge base](https://clublog.org/support/knowledgebase/rest-api/).

### 2.5 World Radio League (WRL)

**Role:** Newer cloud logbook with a published REST API and bulk ADIF import.

API base used in its published documentation:

`https://api.worldradioleague.com/v1`

Documented endpoint families include:

- `POST /v1/contacts` — create contact.
- `GET /v1/contacts` — list/filter contacts.
- `GET /v1/contacts/{id}` — retrieve one contact.
- Contact-specific update/delete operations.
- `POST /v1/imports` — create bulk import; upload file to a presigned destination and poll import status.

The API supports filters including logbook, callsign, band, mode and date. Bulk ADIF import has a documented file limit and uses a `programId`; duplicate behavior is configurable/handled by the import process.

**Authentication:** Account-generated API key, using the documented bearer or `X-API-Key` method.

**Limitations found:** The public API documentation inspected did not establish general-purpose spot retrieval/submission or award-progress endpoints. WRL's user-facing application may have those product features, but do not assume they are available through the public API. Its QRZ sync is a WRL feature and is not a substitute for a separately supported QRZ connector.

**ADIF Lint opportunity:** User-authorized logbook sync with per-logbook selection, import job tracking and source program identity.

Reference: [World Radio League](https://worldradioleague.com/).

### 2.6 HamQTH API v2

**Role:** Particularly high-value all-purpose API: callbook, DX cluster, RBN, QSO verification, log sync, rig/on-air status and solar indices.

The researched v2 API uses routes under:

`https://www.hamqth.com/api/v2/`

Relevant route families include:

| Route | Capability |
|---|---|
| `GET /callbook/{callsign}` | Callsign/operator/DXCC/location lookup |
| `GET /callbook/{callsign}/activity` | Recent activity |
| `GET /dxcc` | DXCC prefix/entity information |
| `GET /spots` | DX cluster spots |
| `GET /rbn` | Reverse Beacon Network spots |
| `GET /verify` | Check whether an operator's uploaded log contains a QSO |
| `POST /log/uploads` | Full ADIF log upload |
| `/log/qso` POST/PUT/DELETE | Individual QSO updates |
| `GET /rig/onair` | Current on-air/rig status |
| `GET /rig/{callsign}` | Station rig status |
| `POST /rig` | Publish rig status |
| `GET /solar` | Solar/geomagnetic indices |

The API returns JSON and XML. Authentication uses a login endpoint to obtain a short-lived bearer token. The researched service states that developer API use is free with attribution.

**Important cautions:**

- The DX spot endpoint should not be polled more often than the provider's documented minimum interval (15 seconds in the researched documentation).
- Full-log upload can replace the remote log; do not use it as an incremental append mechanism without explicit provider behavior/confirmation.
- QSO verification is an independent log match, not a QSL confirmation.
- Rig/on-air status is separate from radio control.

**ADIF Lint opportunity:** One connector can populate the callbook, spot map, RBN/propagation layer, solar panel, QSO-verification indicator and optional cloud-log sync.

Reference: [HamQTH](https://www.hamqth.com/).

### 2.7 Wavelog and Cloudlog

**Role:** Self-hosted logbook synchronization for operators who run their own server.

Wavelog API v2 base path:

`/index.php/api/v2/`

QSO resource operations described in the API include:

- `GET /qso` — retrieve QSOs in JSON or ADIF.
- `GET /qso/{id}` — retrieve one contact.
- `POST /qso` — create a contact.
- `PATCH /qso/{id}` — update fields.
- `DELETE /qso/{id}` — delete a contact.

List filters include callsign, band, mode, station, date and QSL fields. Incremental retrieval can use `since_id` and `lastfetchedid`; pagination is supported. Other resources cover station, radio/logbook statistics, QSL and related functions.

**Authentication:** Self-hosted URL plus API token. Users may have different Wavelog versions, local reverse-proxy rules and API capabilities.

Cloudlog shares heritage but should be treated as a separately versioned target. Do not assume all Cloudlog installations expose the same API paths or schema as current Wavelog.

**ADIF Lint opportunity:** Configurable server URL, token stored in Keychain, per-station log selection, incremental QSO sync and self-hosted deployment support.

References: [Wavelog project](https://github.com/wavelog/Wavelog), [Cloudlog project](https://github.com/magicbug/Cloudlog).

### 2.8 POTACAT

**Role:** Cloud logbook with API and webhooks, especially relevant to POTA operators.

The published developer API documents:

- Upload individual QSOs as JSON or ADIF.
- Import full ADIF logs.
- Retrieve contacts and export ADIF.
- Webhooks for create/update/delete events.
- Test API keys and sandbox-like private log testing.

**Important distinction:** POTACAT is not the Parks on the Air award authority. Its integration documentation directs activators to export the activation ADIF and submit it through the POTA website. Do not label POTACAT synchronization as official POTA award submission.

**ADIF Lint opportunity:** API-backed log sync and webhook updates, with activation-reference preservation (`MY_SIG`, `MY_SIG_INFO`, `SIG`, `SIG_INFO`).

Reference: [POTACAT](https://potacat.com/).

### 2.9 ClubsOTA

**Role:** Activity/club-awards platform with a useful API and SSE streams.

The researched API v1 includes public routes for:

- `/spots`, `/spots/pota`, `/spots/board` — active/merged spot feeds.
- `/spots/stream` — server-sent events.
- `/parks` — park searches and nearby parks.
- `/awards/definitions` — award tiers/definitions.
- `/schedule` — scheduled activations.
- `/entities` — activity entity/overlay data.

Authenticated capabilities include spot reporting, ADIF uploads, uploaded-log retrieval, personal statistics and award progress.

**Important distinction:** ClubsOTA is an independent platform. Its awards are not POTA awards or official ARRL award credits.

**Confirmed 7 November 2026** (docs and live public GETs):

- `GET /api/v1/awards/definitions` (public) answers `{"ok":true,"data":{"definitions":[...]}}`. There are 52 definitions, flat and unsorted. Each has `id, code, name, description, category` (activator, club or hunter), `metric` (locations, unique_parks, qsos...), `threshold`, `tier_rank` and `badge_color` (hex). No definition has an image or icon.
- `GET /me/awards` (scopes `profile:read` and `awards:read`) is documented only as "Earned awards." Its fields, dates and any progress are not documented.
- `GET /spots/board` (public): `data.spots[]` with 28 fields. Each spot has a MHz `frequency` string, zone-less UTC times (`first_spotted_at`, `last_spotted_at`) and `source_label`, and may carry club fields. `/spots` holds native and RBN spots only; `/spots/pota` caches POTA for 60 s.
- No rate limit, ETag or terms are documented.

**Implemented in ADIF Lint:**

- Awards window: the definitions, plus the earned awards with a token. Earned awards are parsed defensively, since their fields are undocumented.
- Spots & Hunting: the board, polled every minute.

Reference: [ClubsOTA](https://clubsota.app/).

### 2.10 eQSL.info (not eQSL.cc)

**Role:** Separate newer platform advertising a broad QSO and awards API.

Researched API base:

`https://www.eqsl.info/api/v1`

Published API claims include:

- QSO create/read/update/delete.
- Bulk QSO creation.
- ADIF import/export.
- QSO matching.
- Award definitions/progress.
- Certificate generation/verification.
- Webhooks such as `qso.confirmed`, `qsl.received` and `award.earned`.

The researched documentation described bearer API keys and a rate limit of 120 requests per minute per key.

**Validation required:** This service is distinct from eQSL.cc. Before integrating, verify operator adoption, ownership/provenance of records, award-rule definitions, certificate meaning, data export/deletion behavior and production uptime. Do not conflate its awards with ARRL, CQ or eQSL.cc status.

**Confirmed 7 November 2026** (fields are listed in prose, with no example responses):

- `GET /awards` (`awards:read`) is "the catalog": "name, category, required count, rules".
- `GET /awards/progress` (`awards:read`) returns `earned`, `in_progress`, and `awards[]` with `progress`, `percent`, `status` and `eligible`. Only the `COMPLETE` status is documented, and no key names the award.
- `GET /certificates` (`certificates:read`) returns `id, serial, verification_code, award_id, award_name, callsign, issued_at, revoked`.
- There are no badge images.
- eQSL.cc documents no interface for eAwards. Its API For Logger Publishers page, `QSLcard/Programming.cfm`, lists none, so eAwards are website-only.

**Implemented in ADIF Lint:** the Awards window, which matches progress to the catalogue by `award_id`, `id`, `code` or name.

Reference: [eQSL.info](https://www.eqsl.info/).

### 2.11 DxQSO.net

**Role:** New cloud logbook/synchronization API.

The researched service uses `https://api.dxqso.net` and documents:

| Endpoint | Purpose |
|---|---|
| `GET /logbook/station/station_info/` | Station information |
| `POST /upload` | Upload QSO data or ADIF file |
| `GET /logbook/download` | Download JSON or ADIF logbook |

It supports incremental download using a modified-since filter and pagination token (`X-Next-Token`). The researched documentation describes ADIF upload up to 2,000 QSOs per file.

**Authentication:** Two tokens per request: an application/vendor token and a station/user token. Vendor access must be issued by the provider.

**Validation required:** Confirm production access, vendor onboarding, data ownership, duplicate handling, deletion semantics, rate limits and API version stability.

**Implemented in ADIF Lint (7 November 2026):**

- Upload: ADIF as `text/plain`, 500 QSOs a request. Each QSO is matched to its `results[]` entry by call, date, minute and band. When no results are returned, a batch is marked only if its counts cover it.
- Download: `format=adif`, every page, following `X-Next-Token`. Later pages' headers are dropped. The QSO dates are filtered locally, because no date-range parameter is documented.
- Still undocumented, since the full reference at dxqso.org/api renders only in a browser:
  - the reply to an ADIF upload
  - the page layout
  - the `qso_since` time zone
  - error bodies and rate limits

Reference: [DxQSO](https://dxqso.net/).

### 2.12 HRDLOG.net, QRZCQ and HamRadioList

**HRDLOG.net:** Online logbook, on-air status and other operating features. Existing logger documentation describes upload-code/user-ID style QSO uploads and optional on-air frequency/mode publishing. A complete public general-purpose API for log retrieval, updates and award synchronization was not established. Treat as upload candidate pending developer documentation. [HRDLOG.net](https://www.hrdlog.net/).

**QRZCQ:** Its official XML callbook API is the reliable integration route. Its own developer information identifies XML as the officially supported API; other JSON/account interfaces have been described as beta/alpha. Use XML lookup for production unless the provider changes the documented status. [QRZCQ](https://www.qrzcq.com/).

**QRZCQ log upload** (developers page, read 7 November 2026). The upload is part of the alpha account API ("PLEASE USE AT YOU OWN RISK"):

- Request: `https://ssl.qrzcq.com/api/logupload` takes a posted JSON object, auth (`call`, `key`) plus data (`adif`).
- Reply: status `OK` with message `DATA_QUEUED`, or status `ERROR` (for example `AUTH_REQUIRED`). Nothing is reported per QSO, and duplicates are not mentioned.
- The page says "You should post no more than 1x per minute."
- Not documented: where an account gets the key.

ADIF Lint implements this as the **QRZCQ Logbook** account's upload: one file, at most once a minute, marking the QSOs sent.

**HamRadioList.com:** The website advertises cloud QSO logging, ADIF import/export, QRZ synchronization, a live DX cluster, solar/propagation data, per-band activity, seven-day propagation forecasts, remote rig control and station broadcasting. A public developer API/OpenAPI reference was not confirmed in the researched material. Do not scrape private browser requests or assume website data is reusable. Request a supported developer API for read-only log retrieval, QSO change notifications, live cluster JSON/SSE, propagation feeds and award progress. [HamRadioList](https://hamradiolist.com/).

## 3. Newer cloud logbooks and platforms

The most important newer candidates, in addition to traditional QSL systems, are:

| Platform | Primary value | Integration conclusion |
|---|---|---|
| World Radio League | Cloud logbook with REST API and bulk ADIF import | Build log connector; spots/award API not established |
| HamQTH v2 | Callbook + spots + RBN + verification + solar + log and rig API | Highest leverage multipurpose connector |
| Wavelog | Self-hosted logbook REST API | Build configurable self-hosted provider |
| POTACAT | API, ADIF and webhooks | Strong cloud log connector; not POTA award authority |
| ClubsOTA | Spots, SSE, parks, ADIF and platform awards | Strong activity/award platform connector |
| eQSL.info | New API with QSO matching and awards | Experimental until adoption/award provenance validated |
| DxQSO.net | Cloud log upload/download and incremental sync | Developer/vendor onboarding required |
| HamRadioList | Combined logbook, cluster and propagation website | Request official API |

## 4. DX clusters, spot aggregators, and activity networks

### Summary matrix

| Provider | Interface | Data | Priority / caveat |
|---|---|---|---|
| **CQDX.io** | REST API v1, JSON, SSE | Aggregated DX/PSK Reporter/RBN spots, spot statistics/history, solar/conditions, ionosonde MUF/propagation grids, entity rarity, user/award features | P1; verify current product/API terms |
| **Spothole** | HTTP JSON API and DXSpider Telnet `spothole.app:7300` | DX and numerous xOTA activity spots | P1; preserve upstream activity source; Telnet is a useful generic cluster interface |
| **HamQTH** | REST API v2 | DX cluster and RBN spots, station/entity enrichment | P1; follow polling interval |
| **Vail ReRBN** | REST API v1 | RBN spots, skimmer, SNR, WPM, callsign and grid information | P2; documented quota |
| **PSK Reporter** | HTTP query API; MQTT feed is a potential live option | Reception reports, paths, band/mode, sender/receiver grids and signal evidence | P1; reception is not QSO/QSL proof |
| **HamAlert** | Telnet and URL GET/POST alert delivery | User-filtered DX/RBN/POTA/SOTA/WWFF/PSK Reporter alerts | P2; alert integration rather than general spot query API |
| **DX Summit** | DX cluster ecosystem; access depends on node/interface | Traditional DX spots | P3; use authorized cluster access |
| **DXWatch** | Website/cluster ecosystem | Spot search and alerts | P3; no general stable API confirmed |
| **DXHeat** | Website/cluster visualization | DX activity and band activity | P3; no general public API confirmed |
| **DXSpider / AR-Cluster nodes** | Telnet/TCP | Live cluster spots and announces | P1 as generic protocol adapter; respect node policy/login |

### 4.1 CQDX.io

**Role:** One of the most promising all-purpose sources for an operating-intelligence map.

The researched product describes a versioned REST API (v1.1.0) with many route groups, including:

- `GET /api/v1/spots` — filterable live/historical spot data.
- `GET /api/v1/stats` — current activity grouped by band/mode.
- `GET /api/v1/stats/history` — historical activity/trends.
- `GET /api/v1/conditions` — solar/geomagnetic conditions and derived band context.
- `GET /api/v1/propagation` — ionosonde MUF observations.
- `/api/v1/propagation/grid/compact` — global propagation grid.
- `/api/v1/propagation/openness` — calculated path openness for selected grids/bands.
- `GET /api/v1/entities` — DXCC/entity data and rarity information.
- Authenticated user log, sync and platform-award routes.
- Server-sent events for live spot updates.

The data combines traditional cluster spots with PSK Reporter and RBN observations, with entity rarity enrichment. Do not assume all features are public or unauthenticated; distinguish the public data API from user-account, log-sync and award operations.

**ADIF Lint opportunity:** One connector can power Live/DX Chase spots, band statistics, propagation overlays, rare-entity context and optional user-specific award information.

**Caution:** CQDX's own awards and award-progress system are not ARRL DXCC credit. Preserve the platform identity and data provenance on every result.

References: [CQDX.io](https://cqdx.io/), [interactive API documentation](https://cqdx.io/api/docs). The published API identifies `https://cqdx.io` as its base URL; use the versioned `/api/v1` paths and observe per-endpoint limits, deprecation headers and API terms.

### 4.2 Spothole

**Role:** Broad spot aggregation, particularly valuable for portable and outdoor activity.

The researched project aggregates traditional DX cluster spots and activity feeds such as POTA, SOTA, WWFF, WWBOTA, GMA, HEMA, ParksNPeaks, ZLOTA, WOTA, LLOTA and other location/activity programs.

Integration routes:

- HTTP JSON API for spot/aggregated data.
- DXSpider Telnet: `spothole.app:7300`, with callsign login and optional xOTA sources enabled through node commands such as `set/xota`.
- Project/provider modules cover spots, alerts, solar, callsign lookup and activity-reference lookup.

The xOTA spot streams are specific to the Spothole node and are not necessarily propagated through the wider DX cluster network.

**ADIF Lint opportunity:** Broad POTA/SOTA/WWFF and niche-activity feed for the Map, Spots panel and activation workflow. Retain `upstream_source`, program, reference and original timestamp.

Reference: [Spothole](https://spothole.app/).

### 4.3 Vail ReRBN

**Role:** Dedicated Reverse Beacon Network data and signal analysis.

Base used in the researched documentation:

`https://vailrerbn.com/api/v1`

The public `GET /spots` route supports filtering by callsign, spotter, mode, band and time window, plus limit/offset and incremental `after_id` queries. Records include callsign, spotter, grid squares, frequency, mode, SNR and CW speed.

The researched API described no authentication and a quota of 100 requests per minute. Implement a conservative cached poller and honor live provider limits.

**ADIF Lint opportunity:** RBN listener count, strongest/median SNR, skimmer geography and CW speed; correlate those observations with band and QSO history.

Reference: [Vail ReRBN](https://vailrerbn.com/).

### 4.4 PSK Reporter

**Role:** Foundational digital reception and propagation evidence source.

HTTP query endpoint:

`https://retrieve.pskreporter.info/query`

Relevant parameters include `senderCallsign`, `receiverCallsign`, `callsign` and `flowStartSeconds`. The service returns recent reception reports (the researched interface described up to 100 reports and a maximum six-hour query window).

Data of interest:

- Receiving and transmitting callsigns.
- Receiver grid locator.
- Frequency and mode.
- Time of reception.
- Signal report and other report metadata where available.
- Direction/path derived from sender and receiver location.

A public MQTT feed is a possible live integration route. A third-party project documented `mqtt.pskreporter.info:1883` and topic namespace `pskr/filter/v2/#`; confirm current availability, subscription policy and service guidance before making it a supported dependency.

**ADIF Lint opportunity:** “Who hears me” and “who does this station hear?” map filters, signal paths, per-band propagation evidence and historical path analysis.

**Critical distinction:** A reception report proves that a receiver decoded/heard a transmission. It does not prove a two-way QSO or QSL confirmation.

Reference: [PSK Reporter](https://pskreporter.info/), [query interface](https://retrieve.pskreporter.info/query).

### 4.5 HamAlert

**Role:** User-filtered alerts rather than a general-purpose searchable spot API.

HamAlert aggregates DX cluster, RBN, SOTAwatch, POTA, WWFF Spotline, PSK Reporter and other alert sources. Users can define triggers by callsign, DXCC, IOTA, SOTA, POTA, WWFF, continent, band, mode, spotter and time.

Delivery options include push notifications, Telnet and URL GET/POST delivery. For ADIF Lint, an incoming alert/webhook or user-configured Telnet stream may be more appropriate than polling the website.

Reference: [HamAlert](https://hamalert.org/).

### 4.6 Activity-specific spot sources

| Service | Program/activity | Integration route and caveat |
|---|---|---|
| **Parks on the Air (POTA)** | Park activations/hunts | Common public resources include activator spots and park data; official API docs and write endpoint are incomplete. Treat upload as website/ADIF workflow unless authorized API is confirmed. |
| **Summits on the Air (SOTA)** | Summit activations | Private API; developer contact/consumer-group approval and terms required. Do not ship an unauthorized connector. |
| **World Wide Flora & Fauna (WWFF) Spotline** | Flora/fauna references | JSON feeds and DX cluster/Telnet; API key/documentation may be available from administrator. |
| **ClubsOTA** | Club activity and awards | REST API v1, SSE, spots, parks and user data |
| **Global Mountain Activity (GMA)** | Mountain activations | Aggregated by Spothole; investigate original provider feed |
| **HEMA** | Hill/mountain activity | Aggregated by Spothole; investigate original provider feed |
| **WWBOTA** | Beaches | Aggregated by Spothole; investigate source terms |
| **LLOTA** | Lighthouses | Aggregated by Spothole; investigate source terms |
| **WOTA** | Worldwide On The Air | Aggregated by Spothole; investigate source terms |
| **ZLOTA** | Zoos and other places | Aggregated by Spothole; investigate source terms |
| **ParksNPeaks** | Parks/peaks and portable activity | Aggregated by Spothole; investigate source terms |
| **Towers / HOTA / other xOTA programs** | Specialized location activations | Aggregator availability varies; source attribution and program-specific references matter |

**POTA:** A commonly used activator spot resource is `https://api.pota.app/spot/activator`; park and related public data resources are also available in the ecosystem. The official API documentation is incomplete. Do not assume there is a supported API for submitting activation logs. POTACAT's own instructions require exporting ADIF and uploading it to the POTA website.

**SOTA:** The API terms identify it as private and require developer approval/consumer-group membership. The terms also place restrictions on commercial use. Obtain approval before implementing direct API access.

**WWFF Spotline:** The researched JSON feeds include:

- `/static/agendas_active.json`
- `/static/agendas.json`
- `/static/spots.json`

The researched guidance recommends polling at intervals no shorter than 30 seconds. Telnet/DX cluster access on port `7300` is also documented. Confirm current canonical host and API-key terms with the provider.

## 5. Solar, space-weather, and HF propagation

### Summary matrix

| Provider | Measurements/data | Interface | Priority / notes |
|---|---|---|---|
| **NOAA SWPC** | F10.7/solar radio flux, sunspots, Kp, A-index, solar wind, alerts, aurora and forecasts | Public JSON | P1; primary source for space-weather observations/products |
| **HamQTH** | Solar flux, sunspots, A/K indices and geomagnetic context | REST API v2 | P1; convenient combined source |
| **CQDX.io** | Conditions, band estimates, ionosonde MUF and global propagation grids | REST API | P1; calculated/aggregated layer, not raw NOAA replacement |
| **Map for HAM** | Solar flux, sunspots, A/K, X-ray flux, solar wind, Bz/Bt and HF band conditions | JSON/XML/RSS | P2; terms restrict use; cache and attribute |
| **HAMQSL / N0NBH** | Solar-terrestrial indices and propagation summaries | XML/RSS | P2; secondary/fallback source |
| **Space Weather Canada** | F10.7 history and current measurements | Text/CSV data | P2 |
| **ESA HAPI / ROSIE datasets** | Space-weather and solar radio-flux observations | HAPI/API | P3; specialized data source |
| **KC2G PropQuest** | Ionosonde-based MUF/foF2 maps and predictions | Website; public API not confirmed | P3; investigate with developer |
| **WSPR.live** | Historical and recent WSPR reception records | HTTP GET/POST; JSON/CSV | P2; measured propagation evidence, not a forecast |
| **PSK Reporter** | Digital reception reports and path observations | HTTP/MQTT possibility | P1; measured propagation evidence |
| **Ham Stats** | Joined WSPR/RBN/PSK Reporter/contest observations and solar history | Website/datasets; general API unconfirmed | P3; data freshness must be checked |

### 5.1 NOAA Space Weather Prediction Center (SWPC)

**Role:** Primary machine-readable space-weather source.

The SWPC service provides public JSON product directories, generally without a conventional API-key registration process.

Useful product families/files include:

- `f107_cm_flux.json` — observed 10.7 cm solar flux.
- `solar-radio-flux.json` — solar radio-flux measurements.
- `planetary_k_index_1m.json` — planetary K-index history.
- `boulder_k_index_1m.json` — Boulder geomagnetic K-index.
- `predicted_f107cm_flux.json` — predicted solar flux.
- `predicted_fredericksburg_a_index.json` — predicted A-index.
- `predicted_monthly_sunspot_number.json` — sunspot-number forecast.
- `45-day-forecast.json` — extended forecast.
- `solar_probabilities.json` — solar activity probabilities.
- `solar_regions.json` and `sunspot_report.json` — solar region/sunspot information.
- `ovation_aurora_latest.json` — auroral oval prediction.

Other products include alerts, NOAA scales, planetary K-index, K-index forecast, 10 cm flux history and geomagnetic indices.

**ADIF Lint opportunity:** Cached time-series data for Band Conditions, map overlays and historical QSO/propagation correlation. Store observation time and product update time separately.

Reference: [SWPC JSON data](https://services.swpc.noaa.gov/json/), [SWPC product directory](https://www.swpc.noaa.gov/products).

### 5.2 Map for HAM

**Role:** Amateur-oriented combined solar and HF propagation feed.

The researched feed family includes:

```text
https://www.mapforham.com/hf-propagation/data/solar.json
https://www.mapforham.com/hf-propagation/data/solar.json?full=1
https://www.mapforham.com/hf-propagation/data/solar.xml
https://www.mapforham.com/hf-propagation/data/solar.rss
```

Fields/features described include solar flux, sunspots, A/K index, X-ray flux, solar wind, Bz/Bt and calculated HF band conditions.

The researched developer instructions request polling no more frequently than once every five minutes. Usage terms described personal, club and non-commercial use with attribution/link-back and no service availability guarantee. Re-check the current terms before including the feed in distributed software, particularly any paid/commercial distribution context.

Reference: [Map for HAM](https://www.mapforham.com/).

### 5.3 HAMQSL / N0NBH

**Role:** Established secondary solar-terrestrial feed source.

N0NBH/HAMQSL provides XML and RSS feeds with solar flux, sunspot and geomagnetic values. The researched feed descriptions indicate hourly refresh for some solar-flux products and approximately three-hour updates for other products. Use as an independent fallback or cross-check, not the only source for real-time measurements.

Reference: [HAMQSL](https://www.hamqsl.com/).

### 5.4 WSPR.live

**Role:** Historical and recent weak-signal propagation evidence.

The researched endpoint is:

`https://wspr.live/wspr_downloader.php`

It accepts GET/POST filters and can return JSON or CSV. The researched API describes a maximum of 100,000 records per request and a five-second cooldown between requests. The project warns that the API may change and real-time records may contain errors.

Potential use:

- Historical band-opening analysis by band, time and grid-square pair.
- Compare actual propagation against solar/geomagnetic indices.
- Estimate seasonal/hourly path availability.
- Correlate WSPR reception with QSO logs and FT8/PSK Reporter evidence.

WSPR reports are beacon reception evidence, not proof a two-way QSO can be completed.

Reference: [WSPR.live](https://wspr.live/).

### 5.5 Ham Stats

**Role:** Emerging propagation-analysis project combining WSPR, RBN, PSK Reporter and contest QSO datasets with solar history.

Its dashboard describes band activity, propagation, solar context, contest propagation, DXpedition activity and an ionospheric prediction model. A documented general-purpose third-party query API was not confirmed, and the researched dataset-status page indicated ingestion delays.

Use as a research/reference target until an authorized, fresh API/feed is published.

Reference: [Ham Stats](https://ham-stats.com/).

### 5.6 KC2G PropQuest

The user's existing interest in the KC2G MUF(3000)/foF2 overlay makes this a valuable specialist source. The public map/product is useful for validating ionosonde conditions, but a supported public API was not confirmed in the researched material. Contact the developer or use a published/authorized data product; do not scrape the map or silently depend on its page internals.

## 6. Callsign lookup, DXCC, and station information

| Provider | Interface | Useful fields | Caveat / priority |
|---|---|---|---|
| **HamQTH** | REST v2 | Name, QTH, DXCC, CQ/ITU zones, grid, coordinates, QSL info and activity | P1; free developer API with attribution per researched docs |
| **QRZ XML Callbook** | XML API | Operator, address/QTH, grid, coordinates, license and biography | P1; subscription/API access |
| **HamDB.org** | HTTP GET; JSON/XML/CSV | Callsign/license/station information for supported countries | P2; country coverage and update cadence vary |
| **QRZCQ** | Official XML API | Callsign/profile lookup | P3; XML is supported interface; other JSON/account routes experimental |
| **Club Log Most Wanted** | Public JSON endpoint | DXCC entity rarity/ranking | P1; useful map overlay |
| **APRS.fi** | HTTP API; JSON/XML | Position, last-heard and APRS station data | P2; API key and use restrictions |
| **Offline DXCC/prefix datasets** | Local data files | Prefix-to-entity mapping and historical entity tables | Foundational; version and effective dates required |
| **Maidenhead grid utilities/data** | Local algorithms/reference data | Grid conversion, centroid and distance/bearing | Foundational; do locally where possible |

### 6.1 QRZ XML Callbook

Keep this separate from the QRZ Logbook API. XML Callbook is an operator/callsign lookup service. It can provide operator name, address/QTH, grid, location, license and biography fields depending on subscription level. Store provider timestamp and lookup source; do not silently overwrite station/location fields the operator has explicitly supplied in ADIF.

**The specification** (*The QRZ XML Interface Specification*, version 1.34, dated July 15, 2020; two copies of the qrz.com page supplied as PDFs and read 8 November 2026, one with the footer "This page was last updated April 1, 2024"):

- **Endpoint and versions.** The service is at `https://xmldata.qrz.com/xml/`, followed by a version identifier: none means the legacy 1.24, `1.xx` means that version, and `current` means the latest. The April 2024 copy marks versions 1.0 to 1.20 **EOL**, and adds: "Versioned end points may also be withdrawn and redirected to another version". ADIF Lint asks for `current`.
- **Sign-in.** `username` and `password` are required. `agent`, "the product name and version of the client program", is "strongly recommended". Without it, the server falls back to the HTTP User-Agent. GET and POST both work. ADIF Lint POSTs, so the password never appears in a URL, and sends `agent=ADIFLint-<version>`, from account checks too.
- **Sessions.** Keys "have no guaranteed lifetime". Clients "should expect to perform only one login operation per session" and should cache the key. "Any response from the server that does not contain the Key element indicates that no valid session exists and that a re-login is required". A key may also be invalidated when the user's IP address changes. ADIF Lint shares one key between concurrent lookups and signs in again once when a reply lacks `Key`.
- **Errors and messages.** "Both Error and Message responses should be presented to the end user". ADIF Lint shows `Message` from sign-in and from every lookup. "Connection refused" is special: "service is refused for the given user ... successful login will not be possible for at least 24 hours". ADIF Lint then stops QRZ.com lookups for 24 hours, keeping the wait across restarts (the `qrzRefusedUntil` setting). Testing the account in Settings is the one way to try sooner, and a sign-in that works ends the wait.
- **Forward compatibility.** QRZ "may add new XML nodes and/or attributes at any time", so clients must ignore unknown ones, without assuming how many nodes come or in what order. ADIF Lint reads the `Callsign` record's children by name.
- **New in 1.34:** `attn` ("Attention address line, this line should be prepended to the address"), `nickname` ("A different or shortened name used on the air") and `name_fmt` (the full name and nickname combined: "This fortmat is subject to change"). ADIF Lint maps none of them. It builds no address, ADIF has no nickname field, and the spec says not to rely on `name_fmt`'s form.
- **Still current, and what it costs** (both pages saved by the user at 17:03 UTC on 8 November 2026). [current_spec.html](https://www.qrz.com/page/current_spec.html) is still version 1.34 of July 15, 2020; unlike the April 2024 copy, it has no EOL column. Any QRZ.com user may sign in, but "an active QRZ Logbook Data subscription is required to access most of its features". Non-subscriber access returns fewer fields "and is primarily intended for testing and troubleshooting purposes only". [xml_data.html](https://www.qrz.com/page/xml_data.html) (last updated July 10, 2026) prices the XML Logbook Data subscription at $35.95 a year, and points subscribers to an XML Account Test Page. Neither page publishes a lookup rate limit. The Session's `Count` ("Number of lookups performed by this user in the current 24 hour period") is the only usage figure the service returns.

Reference: [QRZ XML data/API information](https://www.qrz.com/page/xml_data.html).

### 6.2 HamDB.org

A simple lookup URL pattern documented by the service is:

`http://api.hamdb.org/CALLSIGN/FORMAT/APPNAME`

Formats include JSON, XML and CSV. The researched service describes free use without account/lookup limit, but country coverage is limited and country update schedules vary. Treat it as a useful secondary source, not an authoritative worldwide callbook.

Reference: [HamDB](https://hamdb.org/).

### 6.3 APRS.fi

APRS.fi provides station position and packet data through JSON/XML API requests. It requires an API key and does not provide unrestricted arbitrary wildcard search. Its terms restrict the free API to qualifying free public-facing applications unless a separate agreement applies. Each distributed ADIF Lint installation should use its own key rather than embedding a shared developer key.

Reference: [APRS.fi](https://aprs.fi/).

## 7. Award status, QSO matching, and verification

### Keep four kinds of evidence separate

| Evidence level | Example providers | What it means | Award status? |
|---|---|---|---|
| **1 — Official award credit** | LoTW DXCC credit report | Award authority records credit for the entity/award | Yes, for the specific award authority and award |
| **2 — Electronic QSL confirmation** | LoTW QSL, QRZ Logbook QSL, eQSL.cc | Named electronic QSL service records a confirmation | Confirmation for that service; not automatically another authority's credit |
| **3 — Independent log match** | Club Log, HamQTH verification, CQDX matching | Matching QSO data appears in both operators' uploaded logs | Not necessarily a formally exchanged QSL or official award credit |
| **4 — Reception/activity evidence** | PSK Reporter, RBN, DX cluster, xOTA spots | A station was heard/spotted/active | No QSO or award proof |

### Provider-specific award/verification behavior

- **LoTW:** Separate received QSL information from DXCC credits. This is the authoritative source for LoTW/ARRL DXCC credit records.
- **QRZ Logbook:** QRZ confirmation state is a QRZ logbook result; do not promote it to LoTW award credit.
- **eQSL.cc:** eQSL confirmation and eAwards are separate from LoTW credit.
- **Club Log:** `getmatches.php` can establish an independent match; `getoqrsmatches.php` supports OQRS matching. Neither automatically means ARRL award credit.
- **HamQTH:** `/api/v2/verify` accepts fields such as `mycall`, `hiscall`, `date`, `band`, optional `time` and `mode`. The result distinguishes log presence/match; it is not an electronic QSL.
- **CQDX.io:** Has its own user/award progress and imported confirmation-related data. Its award model is not ARRL DXCC.
- **eQSL.info:** Advertises matching and awards/certificates for its own platform. Verify rules and evidence provenance before displaying as an award authority.
- **ClubsOTA:** Its award progress belongs to ClubsOTA's own independent program.
- **World Radio League:** Its app has activity/award features, but a public award-status API was not confirmed in the API reviewed.

### Suggested internal model

Do not use one boolean `confirmed` field for all services. Track per-provider state such as:

- `provider_id`
- `provider_qso_id`
- `confirmation_type` (`electronic_qsl`, `log_match`, `award_credit`, `reception_evidence`)
- `status`
- `confirmed_at`
- `award_program` and `award_entity` where applicable
- `evidence_source`
- `source_updated_at`
- `last_checked_at`

Keep ADIF-standard QSL fields synchronized where appropriate, but retain richer provider-specific state in app metadata/database fields rather than overloading standard QSL flags.

## 8. Contest, DXpedition, satellite, and APRS data

### 8.1 Contest calendars and results

| Provider | Data | Interface / caveat | Priority |
|---|---|---|---|
| **WA7BNM Contest Calendar** | Upcoming contests, date/time, rules/deadlines, state QSO parties, recurring contests | ICS and RSS; XML/JSON may be available by written agreement; automated scraping prohibited | P2 (permission-aware) |
| **HamRadioList calendar** | Contest events | Website features; public API not confirmed | P3 |
| **NG3K DXpedition Calendar** | Announced/planned DXpeditions, dates, entities and operating notes | Website; no general public API confirmed | P3 |
| **DX-World** | DXpedition announcements/news | Website/news; no general public API confirmed | P3 |
| **DXNews** | DX/contest/expedition news | Website/news; no general public API confirmed | P3 |
| **CQDX.io** | Live spots, rarity and DX activity | REST API | P1 |
| **Ham Stats** | Historical contest propagation and DXpedition analysis | Dashboard/data project; general API not confirmed | P3 |

WA7BNM provides calendar horizons such as 8-day, 5-week, 12-month and perpetual calendars. Its terms allow ICS use for personal calendar subscriptions and limited RSS use with attribution, but prohibit automated scraping. XML/JSON software access requires written permission. Use authorized feed subscriptions/data access rather than scraping contest pages.

Reference: [WA7BNM Contest Calendar](https://www.contestcalendar.com/).

### 8.2 Satellite data and activity

| Service | Interface | Information | ADIF Lint use |
|---|---|---|---|
| **AMSAT Satellite Status** | REST API v1/OpenAPI | Satellite catalog, reports, status summaries and health | Satellite activity pane and user-reported reports |
| **SatNOGS DB** | REST API | Satellite catalog, transmitters, modes, frequencies, TLE and telemetry metadata | Satellite/transponder catalogue |
| **N2YO** | REST API v1 | Satellite position, visible passes and radio-pass prediction | Upcoming satellite passes and pass planning |
| **CelesTrak** | GP/TLE data service | Orbital elements and satellite catalog | Local SGP4 pass calculation |

AMSAT Satellite Status API base used in the researched docs:

`https://status.amsat.org/api/v1/`

Useful routes include:

- `GET /catalog.php`
- `GET /reports.php`
- `POST /reports.php`
- `GET /summary.php`
- `GET /statuses.php`
- `GET /health.php`

N2YO requires an API key and has endpoint-specific transaction quotas. CelesTrak GP/TLE data can be used with a local SGP4 implementation, avoiding unnecessary remote calls for repeated pass calculations.

References: [AMSAT](https://www.amsat.org/), [AMSAT Satellite Status](https://status.amsat.org/), [SatNOGS DB](https://db.satnogs.org/), [N2YO](https://www.n2yo.com/api/), [CelesTrak](https://celestrak.org/).

### 8.3 APRS

APRS.fi is a key online source for current station positions and last-heard packet information. Use it for a separate APRS/station-context panel, not as an authoritative QSO location. Keep the packet timestamp and position source visible; portable/mobile stations may have moved since a contact.

For local packet interfaces, see the companion application integration document's KISS/AGWPE/Dire Wolf section.

## 9. Services to monitor without scraping

These websites are valuable discovery and operating resources but were not confirmed to provide a stable, authorized, general-purpose third-party API in the research reviewed.

| Website | Why it matters | Safe next step |
|---|---|---|
| [HamRadioList](https://hamradiolist.com/) | Cloud logbook, cluster and propagation features | Contact operator for API/docs and data-use terms |
| [DX Summit](https://www.dxsummit.fi/) | Traditional DX spots | Use an authorized cluster feed/node |
| [DXWatch](https://www.dxwatch.com/) | Spot search/filters/alerts | Ask about supported API or connect to permitted cluster source |
| [DXHeat](https://dxheat.com/) | DX spot and band activity | Request feed/API; do not reverse engineer webpage requests |
| [NG3K](https://www.ng3k.com/) | DXpedition calendar/announcements | Request feed or use permitted calendar/news syndication |
| [DX-World](https://dx-world.net/) | DXpedition announcements | Use published feed if authorized; no unsupported scraping |
| [DXNews](https://dxnews.com/) | DXpedition and contest news | Use authorized public feeds only |
| [Ham Stats](https://ham-stats.com/) | Propagation analytics | Request stable data endpoint/export/API and freshness SLA |
| [KC2G PropQuest](https://prop.kc2g.com/) | MUF(3000)/foF2 maps | Ask developer for supported data endpoint and reuse terms |
| [HamRadioList](https://hamradiolist.com/) | Propagation, logbook and rig platform | Request read-only log API, spot JSON/SSE, solar feed and award endpoint |

## 10. Proposed ADIF Lint provider architecture

### 10.1 Capability interfaces

Keep each service implementation behind a common capability interface. One provider may implement several capabilities.

| Interface | Responsibilities | Example providers |
|---|---|---|
| `LogbookProvider` | Retrieve, insert, update, delete, import/export QSOs | LoTW (limited read/upload workflow), QRZ, WRL, Wavelog, POTACAT, DxQSO, HRDLOG (limited) |
| `ConfirmationProvider` | Retrieve QSL status, matches and credit records | LoTW, QRZ, eQSL.cc, Club Log, HamQTH |
| `SpotProvider` | Retrieve and submit DX/activity spots | CQDX, Spothole, HamQTH, ClubsOTA, WWFF, POTA (public feed; writes unverified) |
| `AlertProvider` | Receive user-filtered spot/award alerts | HamAlert, provider webhooks |
| `PropagationProvider` | Solar, geomagnetic, MUF, path openness, receiver evidence | NOAA, HamQTH, CQDX, Map for HAM, N0NBH, PSK Reporter, WSPR.live |
| `CallbookProvider` | Callsign/operator/entity lookup | HamQTH, QRZ XML, HamDB, QRZCQ |
| `AwardProvider` | Definitions, progress and official award credits | LoTW DXCC, ClubsOTA, CQDX, eQSL.info (platform-specific) |
| `ContestProvider` | Contest calendars, schedules, deadlines | WA7BNM authorized feeds, other authorized providers |
| `SatelliteProvider` | Catalogues, transmitters, TLE, passes, reports | AMSAT, SatNOGS, N2YO, CelesTrak |
| `APRSProvider` | Position, packet and station activity | APRS.fi |

### 10.2 Normalize data and preserve provenance

Do not flatten fundamentally different event types into one generic “spot” record.

A normalized DX cluster spot might look like:

```json
{
  "source": "DX cluster",
  "source_type": "operator_spot",
  "timestamp_utc": "2026-11-06T05:20:00Z",
  "spotter_callsign": "K1ABC",
  "dx_callsign": "W1AW",
  "frequency_hz": 14074000,
  "band": "20m",
  "mode": "FT8",
  "comment": "CQ",
  "activity_program": null,
  "activity_reference": null
}
```

A PSK Reporter reception is a different event:

```json
{
  "source": "PSK Reporter",
  "source_type": "reception_report",
  "timestamp_utc": "2026-11-06T05:20:00Z",
  "sender_callsign": "W1AW",
  "receiver_callsign": "KW9D",
  "receiver_grid": "EN50",
  "frequency_hz": 14074000,
  "mode": "FT8",
  "snr_db": null
}
```

A portable-activity spot should retain its program and reference:

```json
{
  "source": "Spothole",
  "source_type": "activity_spot",
  "upstream_source": "POTA",
  "program": "POTA",
  "reference": "US-####",
  "activator_callsign": "W1AW/P",
  "frequency_hz": 14074000,
  "mode": "FT8",
  "timestamp_utc": "2026-11-06T05:20:00Z"
}
```

These are illustrative schemas, not literal payloads from the providers. Preserve original response fields and provider metadata in addition to normalized fields.

### 10.3 Sync state and conflict handling

For every provider, maintain:

- Provider identity and API version.
- Account/profile/logbook identity.
- Remote QSO ID and local stable identity/fingerprint.
- Last successful sync timestamp.
- Provider cursor (`AFTERLOGID`, `since_id`, next page token, modified-since value, etc.).
- Last remote update timestamp.
- Last local update timestamp.
- Pending create/update/delete operation.
- Conflict state and a user-facing comparison.

Never treat a full-log upload as an incremental operation unless the provider explicitly documents append semantics. In particular, HamQTH full-log upload is described as replacing the remote log; QRZ/Wavelog/POTACAT/WRL have different CRUD/import semantics and must be handled individually.

### 10.4 Caching and live delivery

Use the best available delivery model:

| Delivery type | Providers / use |
|---|---|
| Incremental polling | QRZ, Wavelog, WRL, HamQTH log APIs |
| Webhooks | POTACAT, eQSL.info (validate production use) |
| SSE | CQDX, ClubsOTA |
| Telnet live stream | Spothole / approved DXSpider nodes |
| Periodic cached feed | NOAA, Map for HAM, WWFF Spotline, POTA public spots |
| User-triggered sync | LoTW, eQSL.cc, Club Log and providers with costly or credential-sensitive operations |
| Local calculation from cached data | CelesTrak TLE/GP, propagation history, Maidenhead conversion |

Avoid polling public data on every map refresh. Cache by provider, endpoint and query; use ETag/Last-Modified when available; retain data timestamp, fetch timestamp and expiry policy separately.

## 11. Security, rate limits, licensing, and data provenance

### 11.1 Credentials

- Store API keys/passwords in macOS Keychain.
- Do not store account credentials in ADIF files or provider configuration text.
- Do not log authorization headers or full credential-bearing URLs.
- Prefer user-specific API keys over one shared key embedded in the application.
- Explain required provider permissions and subscription level before connection.
- Provide credential revoke/disconnect and account-data deletion instructions.

### 11.2 Write safety

- Default all integrations to read-only until the user enables writes.
- Preview bulk imports, uploads, updates and deletes.
- Identify whether an operation appends, replaces or merges remote data.
- Keep an operation log with provider response IDs and timestamps.
- Do not automatically delete remote QSOs merely because they disappear from a local file.
- Avoid sync loops between QRZ, WRL, Wavelog, Club Log and other linked services by storing source IDs and sync origins.

### 11.3 Rate limits and known guidance

The following are examples from the researched documentation; re-check live terms before implementation:

| Provider | Guidance found | Implementation response |
|---|---|---|
| HamQTH DX spots | Do not poll more frequently than every 15 seconds | Cache spot stream; use live push if later offered |
| WWFF Spotline | Recommended interval no shorter than 30 seconds | Poll at 30 seconds or slower; cache |
| Map for HAM | No more often than every five minutes | Five-minute or slower refresh; review licence |
| PSK Reporter HTTP query | Query window and result cap; avoid aggressive polling | Use bounded time windows, cache, respect service guidance |
| Vail ReRBN | 100 requests/minute in researched docs | Central rate limiter; incremental IDs |
| eQSL.info | 120 requests/minute per API key in researched docs | Rate limiter; confirm current terms |
| WSPR.live | Up to 100,000 results/request; five-second cooldown in researched docs | Chunk requests and persist query cursor |
| N2YO | API key and endpoint-specific hourly quotas | Usage budget and local TLE calculation where appropriate |

### 11.4 Licensing and permission warnings

- **SOTA:** API is described as private; developer approval/consumer-group access is required. Commercial-use restrictions require particular care.
- **WA7BNM:** ICS and RSS feeds have defined allowed uses; automated scraping is prohibited; XML/JSON developer access requires written permission.
- **Map for HAM:** Researched terms describe non-commercial/personal/club use with attribution; verify applicability to ADIF Lint distribution and any paid product context.
- **APRS.fi:** API key required; terms restrict free use to qualifying free public applications, with commercial licensing handled separately.
- **POTA:** Do not infer that a public spot feed implies a supported log-upload API.
- **HamRadioList/DXWatch/DXHeat/DX Summit and news sites:** Do not scrape undocumented browser requests or republish their data without permission.
- **Aggregators:** Retain upstream source attribution and do not imply an aggregator owns an upstream award or activation program.

### 11.5 Provenance and trust model

Maintain separate origin and authority labels:

- **Award authority:** ARRL/LoTW DXCC, etc.
- **Electronic QSL provider:** QRZ, eQSL.cc, LoTW.
- **Independent log matcher:** Club Log, HamQTH verify.
- **Activity/spot aggregator:** Spothole, CQDX, ClubsOTA.
- **Reception evidence:** PSK Reporter, RBN, WSPR.
- **Calculated forecast:** propagation model or band prediction.
- **Raw measurement:** NOAA index, ionosonde observation, receiver report.

Do not convert a reception report, cluster spot, or independent log match into an official QSL/award-credit record.

## 12. Recommended implementation roadmap

### Phase 1 — Core log and QSL services

1. LoTW QSO/QSL report and DXCC credit synchronization; TQSL-assisted signed upload workflow.
2. QRZ Logbook API and separate QRZ XML Callbook provider.
3. eQSL.cc InBox/OutBox synchronization and upload.
4. Club Log matching, OQRS and Most Wanted JSON.
5. HamQTH v2 callbook, verification, spots, RBN and solar endpoints.
6. Wavelog API v2 self-hosted QSO sync.

### Phase 2 — Live operating intelligence

1. CQDX.io spots/statistics/conditions/propagation/SSE.
2. Spothole HTTP/Telnet integration and xOTA aggregation.
3. PSK Reporter “who hears me” and path queries.
4. Vail ReRBN SNR/skimmer layer.
5. WWFF Spotline and POTA public spots/park information.
6. NOAA SWPC normalized solar/geomagnetic provider.

### Phase 3 — New logbooks and activity systems

1. World Radio League REST contacts and bulk ADIF import.
2. POTACAT API and webhooks.
3. ClubsOTA spots, SSE, park and award features.
4. DxQSO.net after vendor API access and data semantics are verified.
5. eQSL.info after adoption/provenance/award validation.
6. HamRadioList developer partnership/API if offered.

### Phase 4 — Specialized operating data

1. Map for HAM and N0NBH secondary solar sources.
2. WSPR.live historical propagation queries.
3. WA7BNM authorized calendar feed.
4. AMSAT Satellite Status, SatNOGS DB, N2YO and CelesTrak.
5. APRS.fi location/last-heard support.
6. Ham Stats and KC2G PropQuest if supported data APIs become available.

## 13. Reference links

### Logbooks and QSL

- [Logbook of The World](https://lotw.arrl.org/lotwuser/default)
- [TrustedQSL](https://www.arrl.org/tqsl-download)
- [QRZ Logbook](https://logbook.qrz.com/)
- [QRZ XML data/API information](https://www.qrz.com/page/xml_data.html)
- [eQSL.cc](https://www.eqsl.cc/)
- [Club Log](https://clublog.org/)
- [World Radio League](https://worldradioleague.com/)
- [HamQTH](https://www.hamqth.com/)
- [Wavelog](https://github.com/wavelog/Wavelog)
- [Cloudlog](https://github.com/magicbug/Cloudlog)
- [POTACAT](https://potacat.com/)
- [ClubsOTA](https://clubsota.app/)
- [eQSL.info](https://www.eqsl.info/)
- [DxQSO](https://dxqso.net/)
- [HRDLOG.net](https://www.hrdlog.net/)
- [QRZCQ](https://www.qrzcq.com/)
- [HamRadioList](https://hamradiolist.com/)

### Spots and activity

- [CQDX.io](https://cqdx.io/) and [API documentation](https://cqdx.io/api/docs).
- [Spothole](https://spothole.app/)
- [HamAlert](https://hamalert.org/)
- [PSK Reporter](https://pskreporter.info/)
- [PSK Reporter query service](https://retrieve.pskreporter.info/query)
- [Vail ReRBN](https://vailrerbn.com/)
- [Parks on the Air](https://pota.app/)
- [Summits on the Air](https://www.sota.org.uk/)
- [World Wide Flora & Fauna](https://wwff.co/)

### Space weather and propagation

- [NOAA SWPC JSON products](https://services.swpc.noaa.gov/json/)
- [NOAA SWPC products](https://www.swpc.noaa.gov/products)
- [Map for HAM](https://www.mapforham.com/)
- [HAMQSL / N0NBH](https://www.hamqsl.com/)
- [WSPR.live](https://wspr.live/)
- [Ham Stats](https://ham-stats.com/)
- [KC2G PropQuest](https://prop.kc2g.com/)

### Callbook, entity, and APRS

- [HamDB](https://hamdb.org/)
- [APRS.fi](https://aprs.fi/)
- [Club Log Most Wanted](https://clublog.org/)

### Contest, satellite and orbital data

- [WA7BNM Contest Calendar](https://www.contestcalendar.com/)
- [NG3K](https://www.ng3k.com/)
- [DX-World](https://dx-world.net/)
- [DXNews](https://dxnews.com/)
- [AMSAT](https://www.amsat.org/)
- [AMSAT Satellite Status](https://status.amsat.org/)
- [SatNOGS DB](https://db.satnogs.org/)
- [N2YO API](https://www.n2yo.com/api/)
- [CelesTrak](https://celestrak.org/)

---

*This is an engineering discovery and prioritization document, not a guarantee that every listed API is public, stable, available in every country, or licensed for every use. Verify current canonical documentation, API versions, authentication, provider permissions, rate limits, data quality, service adoption and terms before shipping an integration. Where no supported API was confirmed, the document explicitly recommends contacting the provider rather than scraping its website.*
