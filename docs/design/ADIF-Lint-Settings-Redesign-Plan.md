# ADIF Lint Settings Redesign: Implementation Plan

| | |
|---|---|
| Status | Approved direction (the owner's, 2026-11-21); updated the same day to the code as it is in the windowing spike, and each phase placed in the spike's steps (section 12) |
| Date | 2026-11-21 |
| Code baseline | The windowing spike's working tree at snapshot base39 (2026-11-21, uncommitted; pinned as `refs/spike/base39`). The plan was first written against the 2026-11-07 commit "Improvement to settings management, better account support and spotting support", before the spike split Settings into pages. **Line numbers below refer to base39; re-locate by symbol name before editing.** |
| Design reference | Canvas "ADIF Lint Settings: proposed layout": https://claude.ai/artifact/EXAbAWQgsh3ZgNaU18p7Mg (artboards: Linting, Reference Data) |
| Related | `docs/design/ADIF-Lint-Layer-2.md` (drives the Linting page); `docs/design/WINDOWING_SPIKE.md` (the steps that carry this plan); `docs/design/WINDOWING_ARCHITECTURE.md` (G20, Settings' first open; G33, the settings registry); `docs/SETTINGS_KEYS.md` (the key inventory, generated from the registry once H11 is done) |

## 1. Goals

1. **Fast open.** The Settings window appears with its first page without waiting on Keychain, file parsing, or pages the user has not visited.
2. **Coherent, memorable navigation.** Eleven pages under five sidebar groups, ordered the way an operator thinks: who I am, how I log, what I connect to, what I see, the app.
3. **One place for durable configuration.** Functionality that today is configured only inside individual windows, or only by an `.ini` key, gets a settings page.
4. **Cheap to extend.** Adding a setting for a future panel enhancement means adding a registry entry and a builder, not editing navigation, search and deep-link code.

Non-goals: changing `ADIFLint.ini` key names or the integrations JSON format; redesigning the panels themselves; changing how credentials are stored.

## 2. Current state (verified by reading the code at base39)

The spike's Settings steps (sp1 to sp3b, 2026-11-18) replaced the 4,900-line `SettingsPanel.mm`: each page is now a view controller, and one page table lists them.

| Fact | Where |
|---|---|
| The window: sidebar, search, page heading, the scroll of pages, the welcome. `ADIFSettingsWindow` (734 lines) | `src/plugin/Settings/SettingsWindow.mm`, `SettingsWindowInternal.h` |
| Thirteen pages, each an `ADIF…Page : ADIFSettingsPage` view controller: Station, Profiles, Editor, Preferences (key `application`), Online Accounts, Applications, Sync, Database, Map (map detail downloads), Map Display, QSO Data (key `data`), POTA, Spot Sources | `src/plugin/Settings/Pages/`; base page `Settings/SettingsPage.{h,mm}` |
| **The page table** `settingspage::all()`: each page's key, title, description, symbol and class, in the sidebar's order. It already drives the sidebar, the headings and search's page order (part of R1 below) | `src/plugin/Settings/PageTable.mm` |
| **All thirteen pages are made when the window is first made**, in `pagesInBuildOrder()`, then all but one hidden; the window is made on first use by `settingsWindow()` | `SettingsWindow.mm:101`, `:133` |
| Opening Settings at a source runs `-refresh`: `fillSpots`, `reloadAccountFields`, `rebuildAccounts`, `rebuildProfiles`, `summarize` (Map Display's button skips it) | `SettingsWindow.mm:530`, `showSource:` `:538` |
| Each account card's `refreshFromStore` calls `integrations::saved` and `integrations::savedUser`; each is a synchronous `SecItemCopyMatching`. The Accounts page calls them again while it rebuilds and saves | `Settings/Cards/AccountCard.mm:316-326`; `Settings/Pages/AccountsPage.mm:598-672`; `Services/Integrations.mm:209`, `:219` |
| Each profile card's `refreshHeading` calls `refreshCertificates`, which calls `tqslcert::certificates()`: TQSL's `certs/user` read and parsed once per card | `Settings/Cards/ProfileCard.mm:285-311` |
| Search walks the built view tree of every page for label text and jumps to the first match | `searchSettings:` and `matchingSettingInView:query:` in `SettingsWindow.mm` (about `:440-490`) |
| Two sections can be shown in a panel of their own: Spot Sources and Your Station (Station). The base page lends its section (`takeSection:`, `returnSection:`, `offerPanel:tip:`) | `Settings/SectionPanels.mm`; `SettingsPage.mm`; `settingswindow::openSpotSources()`, `openStation()` |
| Deep links into Settings: `settingswindow::openSettings(source)`, `openAccount(id)`, `openProfiles(name, facts)`, `showWelcome()`, and the group-level `openGroup:`; 18 calls from 11 files (the shell, Awards, Uploads, Imports, Enrich Log, New QSO, the Map, Sync Activity, Station) | `src/plugin/Settings/SettingsWindow.h` |
| View identifiers (`settings.nav.<key>`, `settings.page.<key>`, `settings.search`, the groups' `settings.<group>`) are used by the harness: 162 distinct `settings.*` identifiers | `tests/harness/` (`Settings.mm` and the surfaces that open Settings) |
| Group identifiers this plan names still exist and are kept: `settings.station`, `settings.profiles`, `settings.editor`, `settings.accounts`, `settings.spots`, `settings.country`, `settings.lotwusers`, `settings.iota`, `settings.pota`, `settings.mapdetail`, `settings.language`, `settings.offline`, `settings.keyboard` | the pages' files |
| Settings are read and written by name where they are used: `setting("…")` 230 times and `setSetting("…")` 194 times over 158 distinct literal keys, about 83 calls building their keys at run time (counted at base38); nine more keys parsed apart in `Options` | `src/plugin/Foundation/PluginHost.{h,mm}`; the spike's H11 replaces this with the settings registry (section 4.1) |
| First open measured: 1,103 ms cold from the Map's Map Display button to the page drawn, with the 13 pages made; 15 ms median warm (md2, in the harness, 2026-11-19) | `docs/design/WINDOWING_SPIKE.md`, Follow-ups "Settings' first open" |

## 3. Target information architecture

Sidebar: five group headings (not selectable), eleven pages. Search field at the top of the sidebar (since J1, 2026-11-28: HIG's "Include search at the top of the sidebar when filtering content or navigation there"; it was in the title bar).

| Group | Page key | Title | Sections | Source of content |
|---|---|---|---|---|
| You | `station` | Station & Profiles | Default station (callsign, grid, logs folder); Profiles list with LoTW signing and logbook accounts | Today's Station and Profiles pages (`settings.station`, `settings.profiles`) |
| Logging | `editor` | Editor | Check while typing, colour syntax, autocomplete, count characters | Today's Editor page minus ADIF version and ADX |
| Logging | `linting` | Linting | Check against (ADIF version, ADX, check on open); Destination (profile, direction, station context); Rules (customize, reset) | Today's Editor page: `_adifVersionGroup`, `_adxGroup`, the check-on-open switch (`EditorPage.mm`); new controls per the layer 2 requirements |
| Logging | `logging` | Logging & Activations | New QSO (lookup on entry); Post a spot when logging (per network); Activations (folder, default program); Contest defaults | Keys: `qsoLookup` (New QSO and the Map), `spotPotaOnLog`, `spotClusterOnLog`, `spotClubsotaOnLog`, `spotHrdlogOnLog`, `spotOpenHamClockOnLog` (`Services/LogSpot`), `activationFolder`, `activationProgram` (Start Activation), `potaFolder`, `potaStation` (POTA export), `contestPreset` (Contest) |
| Connections | `accounts` | Accounts | Configured accounts; Upload options | Today's Online Accounts page; keys `tqslPath`, `eqslNickname`, `clublogCall`, `wavelogStation` (all edited in Uploads today) |
| Connections | `spot-sources` | Spot Sources | As today | Today's Spot Sources page (`settings.spots`) |
| Connections | `radio` | Radio & Monitoring | Radio (source, rigctld address, follow radio); Monitoring (auto-start, remote, target log) | Keys `radioSource`, `radioRigctld` (`Services/Radio`, set from Settings → Applications' list), `radioFollow` (Settings → Applications' Follow switch), `monitorAutoStart` (Settings → Sync and the Sync Activity window), `monitorRemote` (Settings → Applications), `monitorTarget` (Settings → Sync and Sync Activity). `monitorFiles` and `monitorMulticast` don't exist in the code: the watched files are the Applications page's list |
| Data & Display | `data` | Reference Data | Lookups (country data, LoTW users, IOTA groups); Parks (POTA parks, park outlines); Map detail (offline regions) | Today's QSO Data page (`settings.country`, `settings.lotwusers`, `settings.iota`), POTA page (`settings.pota`, park outlines) and Map page (`settings.mapdetail`, the regions' cards). Built 2026-11-29 (J2b): `Settings/Pages/ReferenceDataPage.mm`; Parks holds the outlines' switch as a row until the `map` page is made; `pota` and `map` are aliases of `data` at their groups |
| Data & Display | `map` | Map | Defaults: projection, palette, distance units, terrain and strength, home view, operating style | Keys `mapProjection`, `mapListUnits`, `mapTerrain`, `mapTerrainStrength`, `mapHomeView` (the Map's window), `mapPalette` (already on Settings → Map Display), `mapOperatingStyle` (the Map's operating styles) |
| Data & Display | `appearance` | Appearance & Layout | Night mode; Operating Aids (font, text size, colour, layout, scripts mode); Default layout | Keys `nightMode` (`UI/Night`), `aidsFont`, `aidsTextSize`, `aidsColour`, `aidsLayout`, `aidsScriptsMode`, `aidsOpportunities` (the Operating Aids panel), `layoutPreset`, `consoleLayoutPreset`, `stylesArrangePanels` (the Operating Console) |
| App | `general` | General | Language; Offline Mode; Keyboard shortcuts; Export, import and reset settings | Today's Preferences page (`settings.language`, `settings.offline`, `settings.keyboard`); new export/reset |

**Pages added since this layout was drawn, still to place** (when the layout is built, Phase 3): **Applications** (the programs ADIF Lint listens to and the files they write; it holds the radio's source and Follow and `monitorRemote` today), **Sync** (where captured QSOs go; it holds `monitorAutoStart` and `monitorTarget`), **Database** (local logbooks, recorded spots, backups) and **Map Display** (the Map's look: colours, markers, areas, lines, spots, parks, the sun, the legend). Radio & Monitoring overlaps Applications and Sync, and Map overlaps Map Display: decide whether they merge or stay.

**Found while checking the keys:** `radioFollow` is among the keys the settings file's loader drops as removed (`PluginHost.mm:128`, `kGone`), yet it is live, so Follow turned off comes back on at each launch. Fixed in the spike's H11 (h11a, 2026-11-21: Follow turned off stays off).

### 3.1 What belongs in Settings

**Rule:** Settings holds what the user configures once and expects to persist as a default. Panels hold what the user adjusts while working.

View state stays in its panel and is **not** surfaced: `mapFilter*`, `mapList*` (except units), `mapSidebarWidth`, `mapSelectedWidth`, `mapSections*`, `mapLayerGroupsClosed`, `mapLegend*`, `mapSpots*`, `mapDate*`, `mapQuickView`, `mapUserViews`, `tableHidden`, `tableSort`, `tableLotw`, `summaryView`, `panelSort`, `checkLogGroup`, `enrichLast`, `monitorFileOffsets`, `spotsPskLast`, `qrzcqLastUpload`, `organize*`, `consoleLayouts`, `aidsDismissed`, `firstRunDone`, `contestActive`, `contestStopped`, `activationActive`, `activationLog`, `activationRefs`.

**Every key in section 3 marked as a source for a new page must be confirmed** (what it stores, its type, its default, and where it is edited today). The spike's settings registry does this for every key: each declaration records its kind (setting, view state or internal, starting from the list above) and where it is edited, and `docs/SETTINGS_KEYS.md` is printed from it. Keys that turn out to be session state move to the list above.

A setting may be editable in both its panel and Settings. Both must read and write the same key through the same declaration, and each must refresh when the other changes (the registry's one change notification).

## 4. Architecture

### 4.1 Settings registry

Two tables, each in its layer, together doing what this plan's single registry described:

1. **The key declarations** (the spike's H11, h11a): every key, or family of keys built at run time, declared once with its type, default, range or allowed values, owner, kind (section 3.1), the Settings page that shows it, and whether an operating style keeps it. Every read and write goes through its declaration; no key string exists outside it (a test fails otherwise). It lives where every layer that reads settings can reach it (`src/plugin/Foundation/`, by the layer rules in `tools/check_layers.py`).
2. **The Settings page table** (`settingspage::all()`, `Settings/PageTable.mm`, built 2026-11-18): each page's key, title, description, symbol and view controller. H11 (h11b) adds what search needs: each group's identifier and title, and each entry's control identifier, title, extra keywords, and **the declaration it edits** (not a key string).

The shape this plan first sketched, kept for its fields (sections are a page view controller's groups; a section's `build` is its page's `loadView` or, with lazy sections, an on-demand builder):

```
struct SettingsPage    { NSString *key; NSString *group; NSString *title; NSString *symbol; NSString *summary; };
struct SettingsSection { NSString *ident;   // e.g. "settings.country"; stable, used by deep links and tests
                         NSString *page;    // page key
                         NSString *title; NSString *symbol;
                         NSView *(^build)(ADIFSettingsPage *);   // constructs the section's views on demand
                         void (^refresh)(ADIFSettingsPage *);    // loads saved state into built views; may be nil
                         BOOL detachable; };                     // can live in a panel of its own
struct SettingsEntry   { NSString *ident;   // e.g. "settings.editor.autocomplete"
                         NSString *section;
                         NSString *title;   // N(...) key, translated at use
                         NSArray<NSString *> *keywords;  // N(...) keys; extra search terms
                         const settings::Declaration *setting; };  // the declaration it edits; nil when not a single key
```

Requirements:

- **R1** The sidebar, page headings, search and deep links are all generated from the registry. No other code holds a list of pages or sections. (The sidebar, headings and search's page order already come from the page table; search's entries come with H11, deep links with H12.)
- **R2** Section and entry identifiers are stable strings. Existing identifiers (`settings.station`, `settings.accounts`, `settings.spots`, and so on) are kept unchanged.
- **R3** All titles and keywords go through `N(...)` / `T(...)` so `tools/extract_strings.py` finds them.

### 4.2 Lazy page construction

- **R4** `ADIFSettingsWindow` builds only the window, the sidebar, the page heading, the scroll view and the search field when first made. It builds no page's sections (today it makes all thirteen pages, `pagesInBuildOrder()`).
- **R5** A page's sections are built the first time the page is selected (`selectCategory:`), then kept.
- **R6** `ensureSection:(NSString *)ident` builds one section on demand. `takeSection:`, `offerPanel:tip:`, `settingswindow::openSettings`, `openAccount`, `openProfiles`, `openGroup:` and every `set…Status:` method call it first, so they work whether or not the page has been visited.
- **R7** Status setters called before a section exists (for example the country data's status from a background download) store the latest value and apply it when the section is built. No status is lost.
- **R8** `-refresh` refreshes only built sections.

### 4.3 No blocking I/O on the main thread during open

- **R9** Add a per-open **status snapshot**: account saved/username/enabled state for every listed account, and the parsed TQSL certificate list. It is loaded once on a background queue when the window opens and again on `ADIFAccountsChangedNotification` or after a save/remove.
- **R10** Account and profile cards render immediately from the registry and `integrations::listed` (no Keychain), with their status pill in a neutral "Checking…" state, and fill in from the snapshot on the main queue when it arrives.
- **R11** `refreshFromStore` (`AccountCard.mm`) and `refreshCertificates` (`ProfileCard.mm`), and the Accounts page's own reads (`AccountsPage.mm:598-672`), read from the snapshot. They never call `SecItemCopyMatching` or read `certs/user` directly.
- **R12** `tqslcert::certificates()` is called at most once per snapshot, not once per profile card.
- **R13** Saved passwords are still never read for display; only presence and username are.

### 4.4 Search

- **R14** Search matches the query against registry titles, keywords, section titles and page titles, in the current language, case- and diacritic-insensitively. It does not walk the view tree.
- **R15** Results appear as a list under the search field or in the sidebar area: entry title with "Page › Section" beneath. Choosing a result selects the page, builds it if needed, scrolls to the control and focuses it (reuse `focusSetting:`). (The owner, 2026-11-21: built with the registry search in H11.)
- **R16** Dynamic items are searchable: account names (from `integrations::listed`), profile names, spot source names.
- **R17** Empty query restores the normal sidebar. No match shows the existing feedback text ("No matching settings.").

### 4.5 Deep links and compatibility

- **R18** The public interface in `Settings/SettingsWindow.h` (`settingswindow::`) is unchanged for existing callers. New: `settingswindow::showSetting(ident)`; since J2a (2026-11-28) it also takes a page's key, or an old one.
- **R19** `categoryForGroup:` is replaced by a registry lookup. When pages are renamed (Phase 3), the old page keys `profiles`, `pota` and `application` remain accepted by `selectCategory:` as aliases of `station`, `data` and `general`. Today's `map` key is the map detail page, and the new layout gives `map` to the display defaults, so whatever opens map detail goes by its group (`settings.mapdetail`), not by the page key. Built 2026-11-28 (J2a): the aliases are the page table's (`settingspage::aliases`, each with its old title, which search finds); `selectCategory:`, `showSetting` and the remembered page (`settingsPage`, written back under the new key when its page is shown) read them, and nothing else compares page keys. `profiles` and `application` (J2a); `pota` and `map` (J2b, 2026-11-29), `map` at the Map detail group until the display defaults' `map` page takes the key back.
- **R20** Each panel that has settings gets a small gear button that calls `settingswindow::openSettings` for its page (Map, Spots, Radio, Sync Activity, Operating Aids, New QSO, Check Log).

### 4.6 Reset, export, import

- **R21** Each page has "Reset <Page>…" at the bottom, with a confirmation naming what is reset. It resets only keys the registry assigns to that page. It never removes accounts, credentials, profiles or downloaded data. (Today only Map Display has a Reset to Defaults, with its keys typed out; from H11 its keys come from the declarations.)
- **R22** General offers Export Settings… and Import Settings…: a file of the registry-known keys of kind "setting" only. Credentials are never exported (they stay in the Keychain).

## 5. UI conventions

- **Page anatomy:** icon tile, title, one-line summary; then sections as cards with a heading above each card.
- **Row anatomy:** label (13 pt, medium), one line saying what the setting changes (12 pt, secondary colour), control right-aligned. One setting per row.
- **Control choice:** on/off is an `NSSwitch`; one of 2 or 3 is a segmented control; one of many is a pop-up; a path is a path control plus Choose….
- **Download card (Reference Data):** every dataset uses the same row: name, one-line purpose, status pill, one primary action. Pills: `Installed` (positive), `Not installed` (neutral), `Downloading` (busy), `Failed` (error, with the reason beneath). Action: `Download` when absent, `Update` when present, `Stop` while busy, `Manage…` when the dataset has parts (park outlines by location, map regions). Built 2026-11-29 (J2b): `downloadRow` and `showRow` (`Settings/SettingsPage.mm`), on section 5's row (`settingRow`, no colon); the reason in a status line under the row; a dataset's parts shown under its row by `Manage…`, in place rather than in a sheet (HIG, Sheets: a panel, not a sheet, where people repeatedly give input and watch the results; a region can take minutes, and a sheet would hold the whole window); `Stop` only for map regions, the other downloads keeping nothing that can be cancelled.
- **Wording:** sentence case, no trailing colons on row labels, the same verb for the same action everywhere. Done 2026-11-29 (J3a): no label in Settings ends in a colon (the `{label}:` string retired; the harness checks all eleven pages).
- **A row that can't be used now:** dimmed whole, its name and note, and its note says why, in words the plugin already has where it can (J3a; `setAvailable:reason:`). A switch is a row of its own, never a card heading's control. A group's buttons sit at its trailing edge. A question about something that can't be taken back is a sheet on the Settings window, its button marked destructive and Cancel not the default.
- **Reuse:** `ADIFSettingsCard` (`UI/Cards.h`, the `ADIFCard` family), `ADIFStatusPill` and `ADIFInfoButton` (`UI/Pills.h`), `sectionGroup`, `explained` (`Settings/SettingsInternal.h`). Built 2026-11-29 (J3a): `settingRow` makes the row, an `ADIFSettingRow` (its name, note and controls); `steady` holds a pop-up's or field's 260 points; `trailingButtons` makes a button row; `toggleRow` is gone. J3b (2026-12-01) took the last four pages (Accounts, Spot Sources, Applications, Sync): every page's rows are `settingRow`, and `field` is gone.
- **Cards:** a card opens by a disclosure triangle at its heading's leading edge (AppKit's); its switch is its first row, named as the card, its state in the heading's pill. A reorderable list moves without a pointer: Option-Up and Option-Down on the heading, its menu's Move Up, Move Down, Move to Top and Move to Bottom (off at the ends), VoiceOver's actions on the card saying the new place; each writes what a drag writes. A group whose rows are all dimmed for one reason says it once, under the group; a card of one row named as the card shows no heading (J3b).
- **Appearance:** light and dark, via `Theme.h` colours only. Accessibility labels on every control; group headings in the sidebar are not focusable.

## 6. Phases

Each phase leaves the plugin shippable. Do not start a phase until the previous one's acceptance criteria pass. While the windowing spike runs, each phase is done in the spike step named under it (section 12), not as a pull request of its own; after the spike, one pull request per phase.

### Phase 0: Baseline and inventory (no behaviour change)

Tasks:

1. Add `os_signpost` intervals around: `settingsWindow()` and the window's making, each page's `loadView`, `-refresh`, `rebuildAccounts`, `rebuildProfiles`, `summarize`, `integrations::saved`, `integrations::savedUser`, `tqslcert::certificates`.
2. Record timings for first open on a configuration with at least 5 accounts and 3 profiles, cold and warm. Write the numbers into this document under section 9.
3. Produce `docs/SETTINGS_KEYS.md`: every persisted key with file, type, default, where it is edited today, and classification (`setting` / `view state` / `internal`). Correct section 3 of this plan from it.
4. List every `settings.*` identifier used in `tests/harness/`.

Acceptance: timings recorded; key inventory complete; no functional diff.

*In the spike:* the inventory (task 3) is H11's census and registry (h11a), the doc printed from the registry (h11b); the timings (tasks 1 and 2) are H12's, before its changes; md2's 1,103 ms is an early figure (section 9).

### Phase 1: Remove blocking work (no visible change)

Tasks: implement R9 to R13. Coalesce the repeated `refreshFromStore` calls in the window's making and `-refresh` into one pass.

Acceptance:

- With signposts on, opening Settings performs zero `SecItemCopyMatching` calls and zero reads of `certs/user` on the main thread.
- `tqslcert::certificates()` runs once per open regardless of profile count.
- Pills reach the same final state as before for saved, not set, off, and failed accounts.
- `ctest --output-on-failure` passes, including `host_harness` and `tqsl_tests`.

*In the spike:* H12.

### Phase 2: Registry, lazy pages, registry search (same pages)

Tasks: implement section 4.1, 4.2 and 4.4 with the existing pages. (Splitting `SettingsPanel.mm` by page is done: sp1 to sp3b, 2026-11-18.)

Acceptance:

- After the window is made, no section view exists; each page's sections exist after its first selection.
- `openSpotSources()` and `openStation()` work before the Settings window has ever been opened.
- A background download finishing before its page is visited shows the right status when the page is first opened (R7).
- Every existing deep link lands on the same control as before.
- Search finds every label the old search found (for every label, heading and button text, in every language) and returns results without building unvisited pages.
- First-open time improves against the Phase 0 baseline; record the new numbers.

*In the spike:* the registry and search, with its results list (R14 to R17), are H11 (h11a, h11b); lazy pages (R4 to R8) are H12.

### Phase 3: New information architecture

Tasks: introduce sidebar group headings; reorganise to the eleven pages in section 3 using only existing sections (Station & Profiles merge; Editor split into Editor and Linting; QSO Data + POTA + Map downloads merge into Reference Data; Preferences renamed General), and place the pages section 3 leaves (Applications, Sync, Database, Map Display). New pages with no existing content (`logging`, `radio`, `appearance`, and `map` once its downloads move out) are not shown yet.

Acceptance:

- Old page keys still resolve (R19).
- `showWelcome` opens Station & Profiles with the default station focused.
- `tests/harness/` updated for renamed pages; `lang_layout` passes in every language.
- `docs/USER_GUIDE.md` references to "Settings → …" updated.

*In the spike:* J (presentation realigned with HIG and Settings' design).

### Phase 4: Uniform Reference Data cards

Tasks: rebuild the six dataset rows with the download card from section 5. Keep the existing callbacks and status setters (the QSO Data, POTA and Map pages' country data, LoTW users, IOTA, POTA parks, park outlines and map detail ones). Park outlines and map regions open their existing detail UI from `Manage…`.

Acceptance: all six datasets show status and one action in the same layout; download, update, stop, failure and removal all still work; statuses survive closing and reopening the window mid-download.

*In the spike:* J. Done 2026-11-29 (J2b, base53): the six rows alike; download, update, failure and removal as before; `Stop` for map regions only (the five others need a way to cancel first: the spike's follow-ups); a status set while the window is closed, or mid-download, shown when it opens again.

### Phase 5: Surface existing functionality

One sub-PR per page: `radio`, `logging`, `map`, `appearance`, then Accounts › Upload options.

For each key: read and write it through its registry declaration, from Settings and from its panel alike; never the ini directly. The registry's change notification updates an open panel.

Acceptance per page: changing a setting in Settings is reflected in the open panel without reopening it, and the reverse; values persist across restart; every new string is translated or listed by `extract_strings.py --missing`.

*In the spike:* after it, unless the owner moves it in.

### Phase 6: Linting page

Depends on the layer 2 engine. Ship in two steps:

1. Now: Check against (ADIF version, ADX, check on open) plus a read-only link to `docs/RULES.md`. Done 2026-11-28 (J2a): the Linting page's ADIF Version, ADX Files and Check Log groups, and a Rules group whose link opens `docs/RULES.md` on the project's page (the file isn't installed with the plugin; Offline Mode refuses the link, saying why).
2. With the engine: Destination profile, Direction (received / exporting), Station context (read from the active profile, with a link to Station & Profiles), Customize rules (a sheet listing rules by ID with provenance, default severity and an override).

Acceptance: per `docs/design/ADIF-Lint-Layer-2.md` L2-FR-41, L2-FR-42 and L2-FR-21; an override is visible in the diagnostic; Reset Linting restores defaults.

*In the spike:* step 1 can come with Phase 3 (J); step 2 after the spike, with the engine.

### Phase 7: Finish

Tasks: R20 gear links; R21 reset per page; R22 export and import; regenerate screenshots with `tools/docs-screenshots.sh`; update `README.md`, `docs/USER_GUIDE.md`, `CHANGELOG.md`.

*In the spike:* the gear links with J; per-page Reset and Export and Import after the spike (the registry declares each setting's page, so neither needs a list of its own); export and import are not yet confirmed as wanted (section 11, decision 5).

## 7. Constraints for implementing agents

- **Read `CONTRIBUTING.md` first.** Build with `cmake -B build -DCMAKE_BUILD_TYPE=Release && cmake --build build -j`; test with `cd build && ctest --output-on-failure`. The build is universal (arm64 and x86_64). Within the windowing spike, agents build and test with the spike's own script and rules (`SPIKE_BRIEF.md` in the spike's trail).
- **AppKit and Foundation only** in the settings code, as the header states.
- **Credentials only in the Keychain.** Never write a secret to `ADIFLint.ini`, `ADIFLint-integrations.json`, logs, fixtures or an export file.
- **Do not rename or repurpose existing ini keys.** New keys use the existing camelCase style with a page prefix (`lintProfile`, `lintDirection`), and each is a registry declaration.
- **Settings through the registry** (from the spike's H11): no key string outside its declaration; a test fails otherwise.
- **Keep identifiers stable.** Changing a `settings.*` identifier requires updating `tests/harness/` in the same change.
- **Every user-visible string** goes through `T` / `N` / `TF` / `TP`; run `tools/extract_strings.py --check`.
- **No behaviour change outside the phase's scope.** Phases 0 to 2 must not change what the user sees apart from speed and the search results list.
- **Main thread:** no Keychain, file or network I/O in view construction or refresh paths. UI updates from background work hop to the main queue.
- **Do not guess at a key's meaning.** If `docs/SETTINGS_KEYS.md` does not settle what a key stores, read its owning file; if still unclear, leave it out and list it under Open items.
- Verify line numbers by symbol; this plan cites the spike's base39.

## 8. Test plan

| Area | Check |
|---|---|
| Performance | Signpost assertions from Phase 1 and 2 acceptance, run in `host_harness` where possible |
| Lazy build | Open each deep link as the first action after launch; show Spot Sources and Your Station in their panels before opening Settings |
| Async status | Open Settings with 0, 1 and many accounts; with the Keychain locked; with TQSL not installed; with an unreadable `ADIFLint-integrations.json` |
| Search | Every label in every language against the old search; a query matching an account name; a query in a non-English language |
| Layout | `lang_layout` across all languages at the window's one width, 720 points (its least size 720 × 420 since J1, 2026-11-28; it was 640 × 420), and at 720 × 700 |
| Two-way sync | For every key edited in a panel and in Settings: change in panel, observe in Settings; change in Settings, observe in panel |
| Regression | Welcome flow on first run; account add, test, reorder by drag and by keyboard (built and checked, J3b), remove; profile add, duplicate, use, remove; map region download and removal |
| Accessibility | VoiceOver reads group headings, page titles, each row's label and note, each search result; full keyboard navigation of sidebar and results list |

## 9. Measurements

Filled in by h12a (2026-11-22, base42 against its change, in the harness: 22 accounts, 3 profiles, 3 TQSL certificates; five cold opens each in a fresh process and five warm, medians). The first number is the Settings command's; in brackets, the Map's Map Display button, an account's deep link (`openAccount`) and the Map Detail group. "After Phase 1" is a variant measured for this only: the change with every page made with the window. (md2's earlier 1,103 ms, 2026-11-19, was the Map Display button with fewer accounts.)

| Scenario | Baseline | After Phase 1 | After Phase 2 |
|---|---|---|---|
| First open, cold | 1,436 ms (1,367; 1,440; 1,363) | 1,311 ms (1,279; 1,327; 1,265) | **128 ms** (206; 355; 130) |
| First open, warm | 107 ms (10.6; 92; 10.1) | 103 ms (12.4; 90; 3.1) | **1.5 ms** (5.7; 18; 4.8) |
| Main-thread Keychain calls during open | 2,955 (the command; 2,175 Map Display's) | 0 from Settings' code | 0 from Settings' code (outside it: the accounts file's first read in a session, the spot feeds' account check) |
| `certs/user` reads during open | 9, on the main thread (6 Map Display's) | 1 (background) | 1 (background) |

## 10. Risks

| Risk | Mitigation |
|---|---|
| A caller reaches a section before it is built | R6: every public entry point calls `ensureSection:`; harness test opens each deep link cold |
| Status pills flicker from "Checking…" to final state | Keep the last snapshot in memory for the session and render from it immediately on later opens |
| Renamed pages break muscle memory | Old keys aliased (R19); search finds old names via keywords ("Preferences", "POTA", "QSO Data", "Profiles") |
| A key surfaced in Settings is really session state | The registry's kinds (Phase 0) gate Phase 5 |
| Translation gaps on new pages | `extract_strings.py --missing <lang>` in each Phase 5 change; `lang_layout` in CI |
| Two plans changing Settings at once | While the spike runs, this plan is carried by its steps (section 12), one at a time |

## 11. Decisions assumed (change here if not wanted)

1. Station and Profiles are merged into one page, with the default station shown above the profile list.
2. Linting is its own page from Phase 3.
3. POTA has no page of its own: park data lives in Reference Data, activation defaults in Logging & Activations. "POTA" remains a search keyword for both.
4. Map detail downloads live in Reference Data; the Map page holds display defaults only.
5. "Update reference data automatically" and settings export/import are new features, proposed in the mockups and not yet confirmed as wanted.
6. The search's results list is built with the registry search (H11), not later (the owner, 2026-11-21).
7. Where Applications, Sync, Database and Map Display go in the new layout is decided when Phase 3 is planned (J).

## 12. Placement in the windowing spike

| This plan | Spike step | State (2026-11-28) |
|---|---|---|
| Phase 2's split of `SettingsPanel.mm` by page; the page table (part of R1) | Settings pages steps sp1 to sp3b | Done 2026-11-18 |
| Phase 0's key inventory (section 3.1's kinds, where each key is edited, section 3's keys confirmed); the registry (4.1); `docs/SETTINGS_KEYS.md` | H11, first half (h11a) | Done 2026-11-21 (base40): 305 declarations in `src/core/adif_settings.h`; `docs/SETTINGS_KEYS.md` |
| Search from the declarations, its results list, dynamic names (R14 to R17); a panel and Settings in step (3.1); each setting's page declared for R21 and R22; `SETTINGS_KEYS.md` kept equal to the code | H11, second half (h11b) | Done 2026-11-22 (base42): search from each page class's table with no page built, its results list in the sidebar's place; one `ADIFSettingChangedNotification`; each setting's page and Resets in its declaration; `SETTINGS_KEYS.md` checked by `adif_tests` |
| Phase 0's timings; Phase 1 (R9 to R13); lazy pages (R4 to R8); deep links from the registry (R1, R18, R19's lookup) | H12's first half (h12a, with G20) | Done 2026-11-22 (base44): pages made when first needed, none at the open; a status snapshot on its own queue, attributes only; "Checking..." until it arrives; `showSetting(ident)`; section 9 filled in; the window's least width left for J |
| Phase 3 (the layout), Phase 4 (download cards), section 5's conventions, R20's gear buttons, Phase 6 step 1 | J, in steps from the owner's decisions of 2026-11-25 (J1; J2a, J2b; J3a, J3b) | J1 done 2026-11-28 (base50): the window per HIG, a split view whose source-list sidebar holds today's 13 pages under section 3's five headings, search at its top, one width of 720 points that every page fits in five languages, the title naming the page, the page shown last remembered (`settingsPage`). J2a done 2026-11-28 (base52): Station & Profiles one page, Linting (Phase 6 step 1), Preferences titled General and Online Accounts Accounts, R19's aliases in the page table, the old names found by search. J2b done 2026-11-29 (base53): Reference Data (Phase 4's six rows alike, `Manage…` in place, `pota` and `map` aliases), giving the owner's eleven pages (D2: section 3's pages less `logging`, `radio`, `map` and `appearance`, not shown yet, plus Applications, Sync, Database and Map Display). J3a done 2026-11-29 (base54): section 5's rows on Station & Profiles, Editor, Linting, General, Map Display and Database, no colons anywhere, the dimming rule, the header switches as rows, Database's questions as sheets. J3b done 2026-12-01 (base57): the rows on Accounts, Spot Sources, Applications and Sync (`field` gone), cards' switches as their first rows, a disclosure triangle at a card's leading edge, Sync's Remove as a sheet, cards and clocks moved by keys, menu and VoiceOver, a group's reason said once. J3c done 2026-12-02 (base60, the owner's answer to J3b's open call): every Remove of something you made asks first in a sheet; Cancel answers Escape in every language. J4a done 2026-12-02 (base59): a panel's frame menus open its Settings page ("{Panel} Settings...", D15). J3d done 2026-12-03 (base63, the owner's answer of 2026-12-02): a station profile's Remove asks first. J5 done 2026-12-05 (base66): every text outside the Map in HIG's text styles, the account pills' states by a symbol as well as colour. Next: J6, its preview first (D13) |
| Phase 5, R21's buttons, R22, Phase 6 step 2 | After the spike | — |
