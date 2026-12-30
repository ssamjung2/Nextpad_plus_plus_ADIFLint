# Online-service integrations

How ADIF Lint describes, implements and stores the online services it signs in to (QRZ.com,
LoTW, Club Log...), and how to add or remove one. The services that are candidates for new
integrations are surveyed in
[ADIF-Lint-online-services-API-integrations.md](design/ADIF-Lint-online-services-API-integrations.md).

## Three layers

| Layer | What it holds | Where |
|---|---|---|
| **Catalog** | What each service is: its name, how it signs in, what it can do, the hosts it talks to, its Keychain name | `data/integrations/catalog.json`, compiled into the plugin; rules in `catalog.schema.json` |
| **Providers** | The code that talks to the service: a sign-in test, and the lookups, uploads and imports it implements | registered by the plugin: `integrations::registerProvider` (`src/plugin/Services/Integrations.h`); every one in `Services/Lookup.mm` |
| **Accounts** | The user's: which services are set up, in what order, on or off | `ADIFLint-integrations.json` in Nextpad++'s plugin config folder, beside `ADIFLint.ini`; rules in `accounts.schema.json` |

Credentials are in none of them. Each account's username and secret are a generic password
item in the login Keychain, named by the catalog's `keychainService` (an account for one
logbook adds a space and the logbook's callsign: `ADIF Lint: QRZ.com Logbook W1AW`).

Settings offers a catalog entry only when its provider is registered, and shows only the
capabilities both the catalog and the provider name (`integrations::capabilities`). So the
catalog says what a service *is*, the code says what this build *can do* with it, and the
accounts file says what the user *set up*; none of the three has to change for the others.

`src/core/adif_integrations.{h,cpp}` reads and checks the catalog and the accounts file,
writes the latter, moves the old settings and chooses accounts, in plain C++17 with tests in
`adif_tests` (`testIntegrations`). `src/plugin/Services/Integrations.{h,mm}` keeps the file, the
Keychain and the provider registry.

## The catalog

One entry per service. Every member is required except `uses`, `companionOf` and `legacySource`;
`adif_integrations.cpp` enforces `catalog.schema.json`'s rules when it reads the catalog, and
an entry that breaks one is left out (`adif_tests` fails if the shipped catalog loses one).

| Member | Meaning |
|---|---|
| `id` | Lower-case words joined by hyphens (`qrz-logbook`). Never changed once released: the accounts file and station profiles refer to it. |
| `provider` | The implementation the plugin registers for it. Several entries may share one. |
| `name`, `purpose`, `help` | As Settings shows them (translated: `tools/extract_strings.py` reads them). `help` is behind the **i**: what to enter and where to find it. |
| `category` | `callbook`, `logbook`, `qsl`, `activity` (an awards programme such as ClubsOTA), `display` (a station display such as OpenHamClock) or `signing`: Add Account's groups. |
| `scope` | `account` (Settings → Accounts) or `internal`: never offered in Settings, a credential the plugin still reads (TQSL's one password from before each certificate had its own passphrase, tried when a profile chooses a certificate). |
| `capabilities` | What ADIF Lint does with it (not everything the service offers): `callbook.lookup`, `logbook.upload`, `logbook.import`, `qsl.confirmations`, `qsl.signing`, `awards.status`, `spots.read`, `spots.post`, `map.qsos` (the QSOs you log, shown on its map). Each is a pill on the account's card (see [Function pills](#function-pills)). |
| `uses` | Where ADIF Lint does a capability with this service, when the plugin's own wording ("Upload to {name} sends your QSOs to it.") doesn't fit: the pill's tooltip. Keys are its capabilities. |
| `companionOf` | Another integration this one's credential works with (DxQSO's vendor token): what both list needs both accounts, and the pills say so when one is missing or off. |
| `accounts` | `single`, or `perLogbook`: one account for each logbook, labelled by its callsign, which a station profile can choose. |
| `credential` | `kind` `password` (a `user` field and a `secret`), `apiKey` (a `secret` alone) or `server` (an address the user runs, in the `user` field, and an optional key in `secret`: OpenHamClock, Wavelog), and the fields' names. A server's account counts as saved once its address is. |
| `test` | The provider can test a credential before it is saved (**Test Sign-In**). Without one, the card's pill says **Saved** once it is saved. |
| `protocol` | `https-xml`, `https-form`, `https-adif`, `https-rest-json` or `tqsl-cli`: informational. |
| `hosts` | Every host the provider sends requests to. Each must also be listed in the README. |
| `website`, `checked` | Where the service documents it, and when the facts here were last checked against that. |
| `keychainService` | The Keychain item's name. Never changed once released, or saved credentials are lost. |
| `legacySource` | Its number in `ADIFLint.ini` before the accounts file (and `ADIFSource` in `Lookup.h`). New entries leave it out. |
| `symbol` | An SF Symbol standing in for the service's logo. |

The catalog is compiled in, not read at run time: it decides which hosts receive credentials,
so a file beside the plugin must not be able to change that. Edit `catalog.json` and build;
CMake reconfigures when it changes.

## The accounts file

```json
{
  "$schema": "https://raw.githubusercontent.com/ssamjung2/Nextpad_plus_plus_ADIFLint/main/data/integrations/accounts.schema.json",
  "schemaVersion": 1,
  "accounts": [
    { "integration": "qrz-xml", "enabled": true },
    { "integration": "lotw", "enabled": true },
    { "integration": "qrz-logbook", "enabled": true },
    { "integration": "qrz-logbook", "label": "W1AW", "enabled": false }
  ]
}
```

- **Order** is the list's order in Settings, set by dragging the cards. **Look up** uses the
  first account that is on, has a saved credential and whose integration has
  `callbook.lookup` (`adif::integrations::lookupAccount`). There is no separate default.
- **Every request goes as one account**: the one its window or setting names, and only while
  that account is usable: switched on, its credential saved and its integration supported
  (`integrations::usable`). A logbook's QSOs go as its account (below, `logbookLabel`); any other
  request goes as the integration's first usable account (`integrations::usableLabel`,
  `usableUser`, `usableSecret`), the one the window offering it names. With none usable nothing
  is sent, and the window says so. Test Sign-In tests the account under test, with what is typed
  in Settings.
- **A logbook's account** (QRZ.com Logbook, LoTW): the station profile's choice for that
  callsign (`APP_ADIFLINT_LINK_<ID>` in `ADIFLint-profiles.adi`; `*` names the unlabelled
  first account), else the account labelled with the log's callsign, else the first, else any
  other, each only if it is usable (`adif::integrations::logbookAccount`; the plugin's
  `integrations::logbookLabel`).
- **An id this version doesn't know** is kept in the file and not shown, so a newer
  version's accounts survive an older one.
- **A file this version can't read** (broken JSON, or a newer `schemaVersion`) is never
  written over: Settings lists the accounts whose credentials it finds and says why changes
  are not kept until the file is corrected or removed.
- **From ADIFLint.ini**: the first time the file is needed and missing, the ini's
  `accounts=`, `accountOn<n>[:LABEL]=` and `lookupDefault=` are read (`migrate`), the file is
  written, and those keys are removed from the ini. The old lookup default moves ahead of the
  other callbooks, so Look up keeps using it.

## Providers

```objc
integrations::Provider p;
p.id = "my-service";                                    // the catalog's "provider"
p.implements = adif::integrations::kLogbookUpload;      // what this build can do with it
p.test = ^(const integrations::Integration &in, NSString *label, void (^done)(BOOL, NSString *)) {
    // Sign in with integrations::savedUser(in, label) and savedSecret(in, label): during a
    // test they return the credential typed in Settings, not the saved one.
};
p.withoutAccount = 0;   // capabilities that don't use the account (LoTW's upload is TQSL's)
p.unmet = ^NSString *(const integrations::Integration &in, integrations::Capability c) {
    return nil;          // or why `c` can't be done now, beyond the account itself ("TQSL is not installed")
};
integrations::registerProvider(p);
```

`registerBuiltinProviders()` in `Services/Lookup.mm` registers every provider: the services
ADIF Lint has always had, each also known by its `ADIFSource` (`legacySource`), and the others
(`registerServiceProviders`). Their requests ask `Services/Integrations.h` for the account they
use, by catalog id (`usableLabel`, `usableUser`, `usableSecret`, `logbookLabel`).

Settings itself works only from the catalog and the registry: the Add Account cards, the
credential fields and their names, Test Sign-In, the function pills, which accounts are offered
and whether one can have an account per logbook.

## Function pills

Each account's card (and each Add Account card) has a pill for every capability it has in this
build, in the order of `adif::integrations::kCapabilities`: **Lookup**, **Upload**, **Download**,
**Confirmations**, **Awards**, **Spots**, **Spotting**, **Map**, **Signing**. A pill's tooltip says where
ADIF Lint does it (the catalog's `uses`, or the plugin's wording). Its state comes from
`integrations::unmet(account, capability)`, and each state has a symbol of its own after the title and
says itself to VoiceOver, so none is told by colour alone:

| State | When |
|---|---|
| Ready (neutral) | Nothing stands in its way. |
| In use (green) | Lookup on the account Look up uses: the pill reads **Used for lookup**. |
| Needs (orange) | A companion account (`companionOf`, both ways) is missing or off for a capability both list, or the provider's `unmet` says why (TQSL not installed, for LoTW's upload). The tooltip says what is missing. |
| Off (faint) | The account is off or its credential isn't saved, for a capability that uses the account. |

A card whose integration has no capability in this build (the catalog lists some, the provider
implements none yet) says **Sign-in only in this version of ADIF Lint** instead of pills. The
Spot Sources page uses the same pills for its sources (Spothole's **Spots**, the DX cluster's
**Spots** and **Spotting**, PSKReporter's **Reports**).

## Status of each integration

What the catalog lists and what this build implements (`integrations::capabilities`). The
catalog lists only what ADIF Lint means to do with a service; the rest of each row is the next
work, in the order the services were added.

| Integration | Sign-in test | Implemented | Listed, not implemented yet |
|---|---|---|---|
| QRZ.com XML | yes | Lookup | |
| HamQTH | yes | Lookup, Upload | |
| LoTW | yes | Upload (TQSL), Download, Confirmations, Awards (DXCC credits, `/lotwuser/logbook/qslcards.php`) | |
| QRZ.com Logbook | yes | Upload, Download, Confirmations | |
| Club Log (REST token) | yes | Upload | |
| eQSL (eQSL.cc) | no | Upload, Download, Confirmations | |
| World Radio League | yes | Upload | |
| HRDLog.net | no (none documented) | Upload, Spotting (On Air) | |
| QRZCQ | yes (`/xml` sign-in) | | Lookup |
| QRZCQ Logbook | no (none documented) | Upload (`/api/logupload`, alpha: the file queued, no per-QSO result; once a minute) | |
| ClubsOTA | yes (`GET /me`) | Spotting (self-spot), Upload (one activation log per park), Spots (`/spots/board`, a spot source: the Spots panel and the Map), Awards (`/awards/definitions`, `/me/awards`) | |
| eQSL.info | yes (`GET /me`) | Upload (`/adif/import`), Download (`/adif/export`), Awards (`/awards`, `/awards/progress`, `/certificates`) | Confirmations |
| DxQSO (+ vendor token) | yes (station info, needs both tokens) | Upload (`/upload`, ADIF, a result per QSO), Download (`/logbook/download`, every page) | |
| OpenHamClock | yes (`GET /api/version`) | Map (QSO layer) | |
| Wavelog | yes (`/api/auth/{key}`: valid and read-write) | Upload (`/api/qso`, one QSO each, to a station location from `/api/station_info`) | |

The requests, replies and their sources are in `src/core/adif_services.h` (ClubsOTA, eQSL.info,
DxQSO, QRZCQ's log upload, Wavelog, OpenHamClock, and the awards ClubsOTA and eQSL.info report) and `src/core/adif_upload.h` (HRDLog.net On Air), each with the page it
comes from and the date it was read.

## Adding an integration

1. Read the service's own documentation for its interface, terms and rate limits; record
   what you rely on, with the date, as the rest of the code does (see CONTRIBUTING).
2. Add its entry to `data/integrations/catalog.json` (no `legacySource`), with every host in
   `hosts` and in the README's list.
3. Implement what it does (an upload window, an import, a lookup) and register its provider
   with the capabilities it implements. Requests go through `Foundation/Network.h`'s sessions
   (`ADIFSession`, with the one User-Agent) and so through Offline Mode; each goes as the usable
   account (above); and nothing is sent until the user asks (CONTRIBUTING, "Nothing is sent
   without the user asking").
4. Add its fixtures to `tests/fixtures/lookup` and its cases to the harness's surfaces
   (`tests/harness/Settings.mm`, `Uploads.mm`, …); the harness's test mode answers from the
   fixtures and keeps credentials in memory.
5. Build. Add Account offers it as soon as the provider is registered.

To **remove** one, unregister its provider (Settings stops offering it; existing accounts
are hidden but kept in the file and the Keychain) and, once no release needs it, delete its
entry. Never reuse an `id` or `keychainService`.

## Tests

- `adif_tests`, `testIntegrations`: the shipped catalog loads with no entry left out; every
  old Keychain name is kept; each schema rule rejects a broken entry; the accounts file round
  trip, its bad entries, newer versions and broken files; the move from `ADIFLint.ini`
  (order, switches, the lookup default); Look up's account; a logbook's account.
- `adif_tests`, `testServices`: each new service's request bodies and reply parsing, from
  the examples in its documentation (ClubsOTA, eQSL.info, DxQSO, HRDLog.net On Air,
  OpenHamClock).
- `host_harness`: the file written and the ini cleaned; Add Account's sheet and its search;
  setting up an account; dragging a card to the top with the mouse (the card lifted, its
  place a gap, the lookup pill following); a second logbook's account; a profile's logbook
  choice saved; each account's pills; Test Sign-In for each new service (DxQSO without its
  vendor token); spotting on ClubsOTA and HRDLog.net On Air when a QSO is logged; and the
  account each upload goes as, with a first account switched off and a second on or not
  (`Uploads.accountUsed`).
