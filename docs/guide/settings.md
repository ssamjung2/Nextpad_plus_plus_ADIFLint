# Settings

Choose **Settings...** at the foot of the ADIF Lint menu. The search box at the top finds any setting by name.

<img src="images/settings-general.png" width="640" alt="Settings, General: Night Mode, Offline Mode, Slow Network Connection and Language">

| Page | What is there |
|---|---|
| **Station & Profiles** | Your callsign, grid and logs folder, and [station profiles](#station-profiles) |
| **Editor** | [Marks, colours and autocomplete](checking.md#as-you-type) in the log's text, and the Record Panel |
| **Linting** | Which ADIF version to check against, and whether to check each log as it opens |
| **Accounts** | [Sign-ins for the online services](online-services.md#add-an-account) |
| **Spot Sources** | [Where spots come from](operating.md#where-spots-come-from), and where yours go |
| **Applications** | [Programs ADIF Lint listens to](programs-and-sync.md#connect-a-program), and your radio |
| **Sync** | [Where those programs' contacts go](programs-and-sync.md#sync), and when |
| **Reference Data** | [Downloads](#downloads): maps, parks, country data |
| **Database** | [Local logbooks, recorded spots and backups](#the-database) |
| **Map Display** | [How the map looks](world-map.md#make-it-yours) |
| **General** | Night Mode, Offline Mode, a slow connection, language and keyboard shortcuts |

Changes are kept as you make them, except in cards with a **Save** button.

## Station profiles

A profile holds your station's details for one way of operating: home, portable, or a club call. It has the callsign, grid,
state, rig, antenna and power, and each contact you log gets them.

1. In **Station & Profiles**, press **Add…**
2. Give it a name, fill in what applies, and press **Save**.
3. Choose it beside **Profile in use**, or beside **Station** in the QSO panel or Start Activation.

**Default** makes a profile the one in use each time Nextpad++ starts. With **Log's Own**, contacts copy the station fields
of the last one in the log.

A profile can also hold:

- **LoTW Uploads:** the TQSL Station Location and certificate to sign with.
- **Logbook Accounts:** which QRZ.com Logbook or LoTW account its contacts use.
- **Station Facts:** your name, town and club, for [Operating Aids](operating.md#elmer-operating-aids). They are never
  written into a contact.

## Downloads

**Reference Data** has everything ADIF Lint can download to use offline. Nothing here is needed to log.

| Data | For |
|---|---|
| **Country data** | Countries, zones and continents. One is built in; **Update** gets the newest |
| **LoTW users** | Shows which stations upload to LoTW, so you can expect a confirmation |
| **IOTA groups** | The island groups on the map |
| **POTA parks** | The parks on the map, and finding a park by name |
| **Park outlines** | The parks' boundaries |
| **Offline map regions** | Streets and buildings ([how to download one](world-map.md#download-a-region)) |

## The database

ADIF Lint can keep logbooks in a database of its own, beside your log files.

- **Local Logbooks:** press **Add…** to make one, and **Add the Open Log's QSOs** to copy a log into it. **Export as ADIF…**
  writes it out again. Sync can add to it too.
- **Recorded Spots** keeps the spots you've seen, for as long as you choose.
- **Backup & Restore** copies the database. Its switch makes a copy every day and keeps the last seven.

This backs up the database, not your `.adi` files. Back those up as you do your other documents.

## Night Mode, Offline Mode and slow connections

- **Night Mode** turns every window red on black, Nextpad++'s editor included.
- **Offline Mode** stops every request.
- **Slow Network Connection** keeps lookups, uploads and spots, but slows the spots to every five minutes and makes the heavy
  downloads wait.

The first two are also buttons in the toolbar.

## Language

ADIF Lint speaks English, Korean, French, German, Spanish and Japanese. It follows Nextpad++ unless you choose one. The
translations are AI drafts that native speakers haven't reviewed yet, and anything not translated shows in English. Open
windows change fully when Nextpad++ next starts.

## Keyboard shortcuts

The menu's commands have no shortcuts at first. To give one, press **Add…** under **Keyboard Shortcuts** on the General page,
choose the command, type the keys, and press **Set**. A shortcut that is already taken is refused, and ADIF Lint says by what.

The keys that always work, with ADIF Lint's window in front:

| Key | Does |
|---|---|
| **⌘1** to **⌘4** | The four views |
| **Return** | Log the contact in the QSO panel |

[The World Map](world-map.md#keyboard) has keys of its own.

## Where everything is kept

Your settings are in `~/Library/Application Support/Nextpad++/plugins/Config/`, and survive an update. Passwords are only in
your macOS Keychain, under names that begin "ADIF Lint".

Every setting is described in the [full user guide](../USER_GUIDE.md#settings).
