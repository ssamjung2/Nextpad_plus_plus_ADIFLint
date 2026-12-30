# Settings: reference

For the everyday version, see the guide: [Settings](../guide/settings.md).

Settings is a window of its own: **Settings...** in the ADIF Lint menu, the Map's **Map Display…** (at its own
page), and every "add one in Settings" open it, at the section that needs you; otherwise it opens at the page you saw
last, after a restart too. Its title bar names the page shown, and the Window menu lists it as **ADIF Lint Settings**.
A sidebar, as in macOS System Settings, lists eleven pages under five headings, each page with its icon:

- **You:** **Station & Profiles** (with your callsign and grid under it).
- **Logging:** **Editor** and **Linting** (what the checks follow).
- **Connections:** **Accounts**, **Spot Sources**, **Applications** (the programs Sync Activity listens to) and
  **Sync** (where their QSOs go, and when: see [Sync](applications-and-sync.md#sync)).
- **Data & Display:** **Reference Data** (country data, LoTW users, IOTA groups, POTA parks, park
  outlines and the offline map regions), **Database** (local logbooks, recorded spots and backups) and **Map
  Display** (how the Map looks: see [Map Display and export](map.md#map-display-and-export)).
- **App:** **General** (Night Mode, Offline Mode, Slow Network Connection, Language and
  Keyboard Shortcuts).

## The window

Click a page, or move through them with the arrow keys or by typing a page's name. The window is 720 points wide: it can be
made wider or taller, never narrower, and it has no minimise button.

**Rows and cards**

- Each setting is a row: its name, a line under it where the name isn't enough, and its control at the right. An **i** beside
  a name shows more when you point at it; click it to keep it open.
- A row that can't be used now is dimmed, and the line under its name, or under its group, says why.
- A card opens and closes with its triangle or its heading. Its switch is the first row inside, and its pill says **Off** while
  it is off.
- **Something that can't be taken back asks first**, in a sheet that names what goes with it: Database's **Delete…**,
  **Clear Recorded Spots** and **Restore…**, and every **Remove** of something you made. Its button is red, Return doesn't
  press it, and Escape cancels.

**Moving cards** (Accounts, Spot Sources, Applications): drag a card by its heading, or Control-click the heading for **Move
Up**, **Move Down**, **Move to Top** and **Move to Bottom**. From the keyboard, Tab to the heading (with keyboard navigation on:
System Settings › Keyboard), then **Option-Up Arrow** or **Option-Down Arrow**; Space, Return or the Right and Left Arrows open
and close it. VoiceOver offers the same moves and says the card's new place.

**What the pills say**

| Where | Pill | Means |
|---|---|---|
| Accounts | **Saved** | The sign-in is stored; not tested yet |
| | **Signed in** | Test Sign-In succeeded |
| | **Sign-in failed**, **Not saved** | The detail is in the tooltip |
| | **Not set** | No sign-in is stored |
| | **Off** | Its switch is off |
| | **Checking…** | The Keychain is being asked, for a moment when Settings first opens |
| Reference Data | **Installed** | There, and in use |
| | **Downloading** | A download is running |
| | **Not installed** | Not downloaded yet |
| | **Failed** | The download didn't come; the reason is under the row |

Park outlines and map regions say how many you have ("2 locations"). A dataset's button is **Download** or **Update**, **Stop**
while map regions are checked or download, or **Manage…** for the datasets kept in parts.

**Search**, at the top of the sidebar, lists the matching settings, each with its page and group (**Map Display › Sun**).
Return goes to the first; Down moves into the list, and Escape goes back. It finds account credentials and provider options;
accounts, profiles, local logbooks, spot sources, applications and pipelines by name; and a page by another name for it
(**Preferences** finds General; **Profiles**, **Online Accounts**, **QSO Data**, **POTA** and **Map** find theirs). VoiceOver
says how many match. Clear the field to bring the sidebar back.

The first time ADIF Lint runs, Settings opens with a welcome in **Station & Profiles**.

## Station & Profiles

- **Your Station:** your callsign and grid, used where a log doesn't say: the QSO panel fills
  STATION_CALLSIGN and MY_GRIDSQUARE from them in a new log, distances are measured from the
  grid, and the activation and Cabrillo exports offer the callsign. Also the **Logs folder**
  Worked Before searches (**Choose…**), and the **Profile in use**: **Log's Own** (the station fields of the log's
  last QSO) or one of your profiles. The callsign and grid are kept as you leave each field (Return, Tab or a
  click elsewhere), with no Save button; a grid that isn't one is refused in red and left for you to
  correct.
- **Station Profiles** (on the same page, under Your Station): your station profiles, a card each (see
  [Station profiles and activations](profiles-and-activations.md)), each with its LoTW
  signing (TQSL Station Location and certificate, the certificate's passphrase asked for when it
  has one, and kept in your Keychain) and the logbook accounts its QSOs use. A card's **Remove** asks first.

## Editor

A switch each for checking while typing, syntax colouring, autocomplete and counting
lengths in characters instead of bytes, and **Record Panel**, the record at the caret as a table
beside the editor (see [Checking and repairing a log](checking.md)).

## Linting

What the checks follow. **ADIF Version** holds **Check against**, the ADIF version
the checks follow (see [ADIF versions](checking.md#adif-versions)), and newer versions. **ADX
Files**, on by default, checks `.adx` (XML) files against the ADX schemas; off, they are left
unchecked. **Check Log** holds **Check the log when a file opens** (off by default; on, Check Log opens for an
ADI file the first time the file is opened). **Rules** links to **The rules ADIF Lint
checks**, the list on the project's page (in your browser; not with Offline Mode on). With
**Look for new ADIF versions each week (adif.org.uk)** on (it is at first; a switch), ADIF Lint reads adif.org.uk's latest release number once a
week (and when you press **Check Now**, on its own row under the switch), never offline or on a slow connection. When a newer
version is out, it downloads that release's files (its JSON export and its test QSOs), and,
when the release is final ("Released"), adds its new fields, enumerations, values and bands to
the checks as the newest version, then checks its test QSOs against it and says how they did.
What a table can't say (a new data type, a field whose type changed) waits for a new ADIF Lint,
and the line under **Check Now** says which; ADX files keep the newest ADX schemas ADIF Lint has. The release is
kept in the plugin config folder (`ADIF/NNN/`), so later runs use it without the network.

## Accounts

A card for each account you have set up. Its switch, the first row inside the card,
turns the account on or off:
off keeps the saved sign-in but stops lookups, imports and uploads with it. Each lookup, import and upload goes as
the first account of its service that is on and has its sign-in saved (for QRZ.com Logbook and LoTW, the one for
the log's callsign, or the one its station profile chooses), the account the upload and import windows name. With
none, it says so and sends nothing. Open a card to
change its username or password; **Save** keeps the changes and **Test Sign-In** checks them.
**Add…** opens a sheet with a card for each service you can set up, grouped as Callsign
Lookup, Logbooks, QSL Services, Activity Programs and Station Displays, each saying what it can do (Lookup, Upload,
Download, Confirmations and the others below); type in its search field to narrow them. Choose one, enter its
credentials, and **Add Account** waits for a successful **Test Sign-In** (a service with no sign-in test is
**Saved**, its tooltip saying the first time ADIF Lint uses it checks the credentials). QRZ.com Logbook and LoTW
take an account for each logbook, named by its callsign, so they are always offered. A new account goes to the end of
the list.
**Drag a card by its heading to set the order**: it lifts off the list and the others make room
where it will drop (Control-click the heading to move it up, down, to the top or to the bottom instead).
Look up uses the first callbook account (QRZ.com or HamQTH) that is on and saved, marked **Used for
lookup**: drag another above it to change that. **Remove** is at the card's lower right. It asks first, naming the
account: its saved sign-in is deleted from this Mac, and what ADIF Lint does with it (its pills) stops; for Look
up's account, Look up moves on to the next callbook.
Under each account's name, a pill for each thing ADIF Lint does with it: **Lookup**, **Upload**,
**Download**, **Confirmations** (and **Awards**, **Spots**, **Spotting**, **Map** and **Signing** for
services that offer them). A pill is green when it is in use (**Used for lookup**), orange when
something it needs is missing (DxQSO needs both its vendor and station tokens; LoTW's Upload
needs TQSL), and faint when the account is off. The mark after its name says the same without the colour: a
check in a circle in use, a triangle when something is missing, a circle with a bar off, an empty
circle ready to use; VoiceOver says it in words. Hover over one to see
where ADIF Lint does it and what is missing.

### What each service needs

| Account | What it needs | Used for |
|---|---|---|
| **QRZ.com** | Username and password | The QSO panel's lookup, Enrich. Test Sign-In shows when the XML subscription ends |
| **HamQTH** | Username and password | Lookup, Enrich, uploads |
| **LoTW** | Your LoTW website login | Import and Awards; uploads sign with TQSL instead |
| **QRZ.com Logbook** | An API key, one for each logbook | Uploads and imports |
| **Club Log** | A token, starting `cl_`: Club Log → Settings → API, shown once | Uploads; one covers every callsign on your account |
| **eQSL** | Username and password | Uploads and imports |
| **World Radio League** | An API key: Integrations → Developer API → Generate API key | Uploads. Test Sign-In shows your membership, daily import allowance and default logbook |
| **HRDLog.net** | Callsign and upload code | Uploads, On Air |
| **ClubsOTA** | An API token, starting `cota_`, with the `profile:read`, `spots:write`, `logs:write` and, for Awards, `awards:read` scopes | Uploads, spots, awards |
| **eQSL.info** (not eQSL.cc) | An API key, starting `eqsl_live_`, with `profile:read`, `qso:write` and `qso:read`, and for Awards `awards:read` and `certificates:read` | Uploads, imports, awards |
| **DxQSO** | Your station token, and a vendor token: ask DxQSO support for one, and add it as the **DxQSO vendor token** account | Uploads and imports |
| **QRZCQ** | Username and password | Sign-in only in this version of ADIF Lint: its card can be set up and tested, and is used for nothing else |
| **QRZCQ Logbook** | Your callsign and the key for QRZCQ's log upload | Uploads; the key can't be tested before one |
| **OpenHamClock** | The address of the copy you run, such as `http://localhost:3000`, and its write key if it has one | Showing your QSOs on its map |
| **Wavelog** | The address of your Wavelog, without `/index.php`, and a read-write API key from its API page | Uploads |

Each card's **i** says what its credentials are and where to find them. **Save** stores them, **Test Sign-In** tries them
where the service allows it, and **Remove** deletes them (it asks first). ClubsOTA's site names no operator, and eQSL.info's
policies (28 August 2026) say the company behind it is not yet established: each card's **i** says so. A TQSL certificate's
passphrase is asked for when a [station profile](profiles-and-activations.md#station-profiles) chooses the certificate.

## Spot Sources

Spot Sources' list of sources and **Your Station** can each be a panel of their own while you operate (**Spot
Configuration** and **Your Station**): the button at the right of the section's heading (or **Panels → Show Spot
Configuration**, **Show Your Station**) moves the section into its own window, which can sit as a tab in the
Operating view (beside the spots, say). Settings then says "Shown in a panel of its own.", with **Show It**; close
the panel and the section is back in Settings. Each page's heading is set apart from its settings by a thin line.
**Spot Sources** lists each source as a card, as Accounts does: move it as above, switch it on or off
with its first row, and click its heading or disclosure triangle to open it to what it does, in
plain words, its settings and what it is doing now. In the Spot Configuration panel, dragging a card
past the panel's edge scrolls the panel. **Add…**, at the right of the list's heading in Settings (the panel has
none), adds a DX cluster node or ClubsOTA.

What each source does is in [The spot sources](spots.md#the-spot-sources).

## Applications and Sync

See [Applications](applications-and-sync.md#applications), [Sync](applications-and-sync.md#sync) and [The radio](applications-and-sync.md#the-radio).

## Reference Data

The downloaded data ADIF Lint checks and draws with, in three groups:
**Lookups** (country data, LoTW users, IOTA groups), **Parks** (POTA parks, park outlines and
**Show park outlines on the Map**) and **Map detail** (the offline map regions). An **i** beside each dataset's
name says what it does and where it comes from. The datasets:

- **Country data:** the AD1C country file in use. **Update** downloads the newest Big CTY
  release from country-files.com into the plugin config folder.
- **LoTW users:** **Download** (then **Update**) fetches ARRL's list of LoTW users and their
  last upload (`lotw.arrl.org`, about 6 MB, updated weekly). The list is in use whenever it is
  downloaded: in the QSO panel's lookup line, the Spots panel's LoTW column and the Log Table's
  optional LoTW column. It is downloaded again when a week old. No terms of use for the list
  were found; it is only fetched when you press Download, or when a downloaded copy is a week old.
- **IOTA groups:** **Download** fetches IOTA's list of island groups (`iota-world.org`,
  about 290 KB) for the Map's IOTA overlay; download again to update it. The list is
  © RSGB and IOTA Ltd, who allow downloading it for personal non-commercial use, so it
  isn't included with ADIF Lint and is only fetched when you press Download.
- **POTA parks**, **Park outlines** and **Offline map regions**: see [Offline maps and parks](offline-maps-and-parks.md).

## Database

ADIF Lint's own database on this Mac, one SQLite file (`ADIFLint.sqlite` in the plugin config
folder):
- **Local Logbooks**, a card each. **Add…** makes one, its card open to name it. A logbook keeps each QSO once (the
  same call, date, minute, band and mode). **Rename** keeps the name typed in its card; **Add the Open Log's QSOs**
  copies the open log into it; **Export as ADIF…** writes it as an ADIF file; **Delete…** asks first, in a sheet on
  the Settings window. Sync can keep QSOs in a local logbook as it does in a log file.
- **Spots and Backups**:
  - **Recorded Spots**: its switch records the spots the Map's spot sources bring (each once, at most every 10
    seconds, while the Map shows spots); **Keep them** says for how long (a day to a year, or for ever; 30 days at
    first), and older ones go each hour. **Clear Recorded Spots** empties them: it asks first, saying how many there
    are.
  - **Backup & Restore**: **Back Up Now…** saves a copy of the whole database where you choose; **Restore…** (it asks
    first, in a sheet) puts a backup back, after saving the database as it is among the backups, so a restore can be
    undone; its switch backs up each day, keeping the newest seven in the `Backups` folder beside it; **Show in
    Finder** shows the database's file; **Check and Compact** checks the file and frees unused space. If
    Nextpad++ gives ADIF Lint no plugin config folder, there is no `Backups` folder: Restore then replaces nothing
    and says why, and the daily backup doesn't run.

## Map Display

See [Map Display and export](map.md#map-display-and-export).

## General

- **Language:** the language of ADIF Lint's menu, windows and messages (see
  [Language](#language)).
- **Night Mode:** red on black, to keep your night vision (see [Night mode](#night-mode)).
- **Offline Mode:** its switch stops ADIF Lint's network requests (see
  [Offline mode](#offline-mode)).
- **Slow Network Connection:** for a slow or metered link (a phone's hotspot, a satellite link).
  Callbook lookups, uploads and Sync, imports you ask for, and the spot list from Spothole and
  ClubsOTA every five minutes go on; DX cluster connections and PSKReporter's reports, Map Detail
  and park-outline downloads, space weather and the LoTW user list's weekly update wait until you
  turn it off.
- **Keyboard Shortcuts:** a table of ADIF Lint's commands that have a shortcut. **Add…** gives
  one to another command: choose it, type the keys (Command, Control or Option with a key, or a
  function key alone), **Set**. **Change…** (or double-click) and **Remove** act on the one
  chosen. A shortcut another menu item already uses is refused, naming that item. A shortcut set
  in Nextpad++'s Shortcut Mapper (Edit → Shortcut Mapper…, Plugin commands tab) shows here too.
  Each shortcut you add, change or remove here is kept (in `ADIFLint.ini`, as `shortcut.<command>`) and put back on
  commands without one each time Nextpad++ starts.

### Offline mode

**Offline Mode** (**Settings → General → Offline Mode**, its switch; the Activation view's toolbar has it
too, as **Offline**) stops ADIF Lint's requests to online services, for off-grid
operating or to be sure nothing is sent:

- callbook lookups (the QSO panel, the Map, Enrich) and sign-in tests;
- the Spots panel, and the Map's spots (Spothole, the DX cluster and PSKReporter), space
  weather and aurora (NOAA SWPC); the satellites' orbits (CelesTrak), transmitters (SatNOGS DB) and
  reported status (AMSAT);
- the QSO panel's Spot when logging (its boxes are dimmed);
- uploads, TQSL included, and imports from the online services; Sync's uploads wait, and
  the Sync page says how many;
- the downloads in Settings → Reference Data (country data, LoTW users, POTA parks and their
  outlines, IOTA groups, map regions), the weekly LoTW users refresh and the weekly look for a
  newer ADIF version;
- web pages ADIF Lint would open in your browser (About's links, Linting's **The rules ADIF Lint checks**, pota.app's
  uploads and spot pages, an award site's page, the Map's Help and NOAA SWPC links).

Each says that Offline mode is on instead. About's links and the rules link say it in an
alert; Start Activation, Awards, the Map and the QSO panel's Spot say in their status line
what wasn't done or opened. Everything that works on your Mac's own files goes on as usual:
checking and editing logs, the QSO panel, the Map, the exports, and Sync Activity, which only
listens to your logging programs. The radio's connection to rigctld stays up as well, even
when rigctld runs on another computer, so the QSO panel still follows the radio. The setting
is kept until you turn it off.

### Night mode

**Night Mode** (**Settings → General → Night Mode**; the Activation view's toolbar has it too, as **Night**)
keeps your night vision: every window of
the application goes dark and red, ADIF Lint's (the Map, the QSO panel, Settings, the Log Table,
Spots, Sync Activity and the rest) and Nextpad++'s own editor windows and panels, and
any window opened while it is on, title bars and toolbars included; the Map takes its **Night (red)** palette. Map Display's
palette choice, and each Nextpad++ window's own look, come back when you turn it off. The setting
is kept.

Menus and the menu bar are drawn by macOS, outside any app. For the whole
screen, macOS has a red tint: **System Settings → Accessibility → Display → Color filters**,
with **Filter type** set to **Color Tint** and a red tint colour, and **Intensity** to taste.
**Option-Command-F5** (or three quick presses of Touch ID) opens the Accessibility Shortcuts
panel, where Color Filters can be turned on and off; choose what it offers in
**Accessibility → Shortcut**. Apple notes that Night Shift can turn colour filters off, so
leave Night Shift off at night. (Apple's guide:
[Change display colors on Mac](https://support.apple.com/guide/mac-help/change-display-colors-easier-onscreen-mchl11ddd4b3/mac),
read 2026-10-20.)

### Language

ADIF Lint speaks English, Korean (한국어), French (Français), German (Deutsch), Spanish
(Español) and Japanese (日本語): its menu, every window, and the messages, the problems
found in a log among them. **Settings → General → Language** chooses one. The first choice,
**Same as Nextpad++** (with Nextpad++'s language named in brackets), follows the language
Nextpad++ shows (Preferences), or English when it is one ADIF Lint doesn't have.

- These change at once: ADIF Lint's menus (Layout Options and Panels too), the
  toolbars and frame titles of ADIF Lint's window, each panel's window title (the Interactive
  Map's when it next reads the log), the problems marked in the log, and new messages. What is
  inside a window ADIF Lint has already shown (its buttons, labels and lists) keeps its language
  until Nextpad++ starts again.
- The translations were drafted by Claude, an AI, and are waiting for review by native
  speakers. Anything not translated shows in English.
- Some things stay in English in every language: this documentation, the ADIF specification's
  field descriptions (shown in the QSO panel's field list and tips), place names on the Map,
  and what goes into files (headers of exported logs, Cabrillo).
- Each language is a file, `lang/<code>.json` beside the plugin (`data/lang/` in the
  source), keyed by the English text. To correct a translation, change its value there;
  [CONTRIBUTING](../../CONTRIBUTING.md#translations) explains how to check the result.

## Where things are kept

- **Credentials** only in your macOS Keychain, as items named "ADIF Lint: QRZ.com",
  "ADIF Lint: LoTW" and so on; never in a file. A saved password is never shown again.
- **Accounts** (which services are set up, their order and switches, never a credential) in
  `ADIFLint-integrations.json` beside `ADIFLint.ini`, a JSON file with a published schema
  (`data/integrations/accounts.schema.json`). Where an earlier version of ADIF Lint kept them in
  `ADIFLint.ini`, they move to the new file, once, the first time it is needed.
- **Settings** (menu toggles, the QSO panel's fields and lookup, folders, table columns and sort,
  the last time zone and program) in `ADIFLint.ini`, in Nextpad++'s plugin config folder
  (`~/Library/Application Support/Nextpad++/plugins/Config/`). Beside it: station profiles
  (`ADIFLint-profiles.adi`), Sync Activity's queue (`ADIFLint-queue.adi`), a downloaded
  country file (`ADIFLint-cty.csv`), the LoTW user list (`ADIFLint-lotw-users.csv`), POTA's
  park list (`ADIFLint-pota-parks.csv`), IOTA's group list (`ADIFLint-iota-groups.json`), the
  park outlines (`parks/`), the Map Detail regions (`maps/`), Operating Aids' scripts as you
  have changed them (`ADIFLint-scripts.adi`), a newer ADIF version once downloaded (`ADIF/`),
  and the local database (`ADIFLint.sqlite`) with its backups (`Backups/`). They survive
  plugin updates.
- **The installed country file**, the Map's 1:10m detail (`map-detail.bin`) and terrain
  (`relief.jpg`), and the language tables (`lang/`) beside the plugin, in
  `~/Library/Application Support/Nextpad++/plugins/ADIFLint/`.

The online services are reached over HTTPS, and PSKReporter's live feed over TLS. A DX
cluster's connection is plain telnet, as clusters offer it, and so is the link to the radio's
rigctld. OpenHamClock and Wavelog are reached at the address you give, `http://` or
`https://`. The QRZ.com sign-in is sent as a POST, so the password isn't in a URL. HamQTH's
and QRZCQ's sign-ins, LoTW's report API and eQSL's DownloadInBox take the login as
parameters of their HTTPS address, as those services document it.
