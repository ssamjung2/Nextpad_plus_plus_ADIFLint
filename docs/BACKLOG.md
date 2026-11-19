# Plugin Enhancement Backlog

Enhancements requested for the ADIF Lint plugin, captured as they are raised.

Each item is a checkbox entry. Unchecked items are open.

Each item states the behaviour requested in bold, then notes under these labels:

- **Today:** what the code and docs do now. Checked against the source on 2026-11-09.
- **Correction:** where the original wording did not match the code.
- **Constraint:** a rule from the code, the docs or a third party that the change must respect.
- **Build:** where the change goes.
- **Decide:** questions to settle before building. An item without **Decide** can be built as written.

Paths are relative to the repository root.

**Paused (2026-11-13):** these items wait for the windowing spike (docs/WINDOWING_SPIKE.md), which rebuilds the
windowing and UI code they build on. Their **Build** notes name today's files; the spike moves some of them
(docs/WINDOWING_ARCHITECTURE.md, section 10.4).

## Items

### New Panels

- [ ] **Band Conditions panel.** A new operating panel that lists each HF band, 160 m to 10 m, with a status word: Good, Fair or Poor.
  - **Today:** no such panel. The Interactive Map's Band conditions card (`fillBandConditions` in `src/plugin/Map.mm`) lists each band's stations spotted, stations heard within 1,500 km and best report, with no status.
  - **Build:** a registry entry in `panels::all()` (`src/plugin/Panels.mm`) with its own `adif::layout` id, and a view controller.
  - **Decide:** the rule that sets each status (for example, spot counts and reports in a recent window, space weather from `src/plugin/Solar.mm`, or both), and the time window it covers.
- [ ] **Propagation panel.** A new operating panel that shows predicted LUF, MUF and VOACAP results for each HF band over a day, for a chosen path.
  - **Correction:** LUF and MUF belong to a path and a time, not to a band. The panel needs a path (for example, home to a chosen DXCC entity or grid square) and a UTC hour or a 24-hour view.
  - **Today:** no propagation prediction exists. Space weather (SFI, K, A, X-ray, NOAA scales) and the aurora are in `src/plugin/Solar.mm` and `src/plugin/MapPropagation.mm`. `docs/ADIF-Lint-online-services-API-integrations.md` (section 5) lists candidate sources.
  - **Constraint:** voacap.com's terms prohibit all automated access to its services unless agreed in advance, so VOACAP must run as a local engine. The site describes VOACAP as free software from NTIA/ITS. Check the licence of any engine or port before bundling it.
  - **Decide:** the engine (or an approved data source); the outputs to show (MUF, LUF, and per-band reliability or SNR, to be confirmed against the VOACAP manual); and whether it works in Offline Mode (a local engine would).

### Map Settings

- [ ] Move the Map Appearance panel into the Settings window, renamed Map Display or Map Preferences.
  - **Correction:** Map Appearance became a panel by decision. `docs/WINDOWING_ARCHITECTURE.md` (Decision 4 and Phase F) makes it a registry panel (`mapstyle`) that docks beside the Map. Moving it into Settings reverses that decision and removes it from the Panels menu and the Operating Console.
  - **Constraint:** Settings already has a **Map** page (Map Detail, `src/plugin/Settings/Pages/MapPage.mm`), so the new name must not clash with it. A new name needs translations in `data/lang/*.json`.
  - **Decide:** confirm the reversal, and choose the name.
  - **Decided 2026-11-18:** the reversal is confirmed, and the page is named **Map Display**, beside the Map page;
    the Map's Appearance button opens it (`docs/WINDOWING_ARCHITECTURE.md`, decision 8; built in Phase J).
- [ ] Move the spot settings from Map Appearance into a Spots Preferences page, as a new layer setting.
  - **Today:** the Spots group in Map Appearance (`src/plugin/Map.mm`, its `spots` section) holds Spotters, Lines, the label contents (Mode, Frequency, Time since spotted, Last heard, Signal report), Fade older spots and Show the spot rate. Settings has no Spots Preferences page. Its closest page is **Spot Sources** (`settings.spots`), which covers where spots come from and where yours are posted.
  - **Decide:** whether Spots Preferences is a new page or a rename of Spot Sources; and what "as a new layer setting" means: a default the Spots layer uses, or a setting edited from the Layers card. Today the values are style keys such as `mapSpotters` and `mapSpotLabelMode`.
- [ ] Move the POTA park settings into POTA Preferences, as a new layer setting.
  - **Today:** Settings has a **POTA** page (`settings.pota`: the park list and Park Outlines downloads). Map Appearance's POTA group has one setting, Parks with an outline (`mapParkOutlines`).
  - **Decide:** whether POTA Preferences renames the existing POTA page, and whether Parks with an outline becomes a Settings default that the layer can override.

### Static Map Panel

The Static Map is `ADIFContactMapView` in `src/plugin/Workspace.mm`.

- [ ] Add right-click settings to: toggle country outlines; choose a predefined panel size; set display options for worked states, worked DXCC entities and worked grid squares.
  - **Correction:** the Static Map has no menu. Its only control is the Spot Info button.
  - **Today:** it draws Natural Earth land (1:110 m), a fixed 6×6 line grid, your station, the contact and a line between them. Its least size is 240×200 points and it opens at 360×250 (`itemMinimum` and the window setup in `src/plugin/Workspace.mm`).
  - **Build:** country outlines are the Interactive Map's country overlay (`adif::Overlay::Countries`, `src/plugin/MapLayers.mm`). It can use the same worked data as the Map's History layers.
  - **Decide:** the size presets (for example Small, Medium and Large, with exact sizes), and which worked layers the Static Map shows (states, DXCC entities, grid squares).
- [ ] Add alternate flat projections of the Earth.
  - **Today:** one fixed projection: equirectangular, with the east-west scale corrected by the cosine of latitude. The Interactive Map offers `adif::Projection` (`src/core/adif_projection.h`): Equirectangular, Mercator, Equal Earth and Globe.
  - **Decide:** which flat projections to offer (Mercator and Equal Earth are the flat choices; Globe is not flat), the default, and whether the automatic fit to the contact and your station still applies in each.
- [ ] Use accurate geographic boundaries on the generic map.
  - Assumes "generic map" means the Static Map. If it means another map, change this item.
  - **Today:** the Static Map draws only `adif::MapLayer::Land110`, with no borders. The Interactive Map uses `Land50` when zoomed in, `Borders50` for country borders and `States50` for states (`src/plugin/MapLayers.mm`).
  - **Decide:** which layers the small panel draws at its size (for example, Land50 and Borders50 always, States50 when a US contact is shown).
- [ ] Update the generic overlay grid to offer high-level grid squares as an option.
  - **Today:** six fixed divisions each way, with no labels and no Maidenhead meaning.
  - **Build:** a choice of Off, Fields (Maidenhead fields, 20° by 10°, labelled such as FN) and Squares (2° by 1°, labelled such as FN31), matching the Interactive Map's grid overlay.
  - **Decide:** whether "high-level" means fields only.
- [ ] When a QSO is being logged and appears on the map, show corresponding info based on the display option (e.g., country and flag, grid, park).
  - **Today:** the contact is a marker with no label. Country flags are built by `src/core/adif_flags.h`.
  - **Build:** a label beside the contact marker showing the chosen item: the country with its flag, the grid square used for placement, or the park (SIG_INFO or POTA_REF, with its name when the park list is downloaded).
  - **Decide:** one option at a time or several, and the default (country and flag is suggested).
- [ ] Add an option to default to a specific geographic region (e.g., NA, SA, AF, EU) as well as the global view.
  - **Today:** no global or region default. The view always fits the contact and your station. The Interactive Map has seven regions (Africa, Antarctica, Asia, Europe, North America, Oceania, South America), defined in `src/plugin/Map.mm`.
  - **Build:** options Auto (fit the contact, the current behaviour), Whole world, and one per region. NA is North America, SA is South America, AF is Africa and EU is Europe.
  - **Decide:** whether to add AS, OC and AN, and whether the region applies when a contact is shown or only when none is.

### Log Panel

The Log Table is `cmdLogTable` in `src/plugin/LogTools.mm`.

- [ ] Add right-click settings to hide Filter/Search, buttons, and the top description/instructions, so the panel can show just a table within a frame.
  - **Today:** the window has a filter row ("Filter: call, park, mode...", with a count), a status line above the table that carries the instructions (for example, "Click a cell and type, or press Return, to edit it") and also warnings, six bottom buttons (New File, Open File, Bulk Edit Selected, Organize Log, Add Row and Export CSV), and Close.
  - **Constraint:** the status line also reports errors and warnings, such as structural problems or a read-only log. Those must stay visible when the instructions are hidden.
  - **Decide:** whether to hide only the instructions, or the whole line with warnings shown elsewhere. Keep a way to close the window (Close or Escape).
- [ ] Make right-clicking column headings show predefined views aligned to usage, both standalone and within a predefined layout.
  - **Today:** a right-click on a heading opens a checklist of columns, plus Add Field and Remove Field (`table.menu` in `src/plugin/LogTools.mm`). Sorting is remembered. There are no named views. Save View and Quick Views belong to the Interactive Map, not the Log Table.
  - **Decide:** the views and their columns (for example Logging, Activation, QSL status and Contest). "Within a predefined layout" means an Operating Console layout preset (`src/core/adif_layout.h`) can select a view for the Log Table.
- [ ] Add layout format options, such as banded rows and table styles (e.g., click a field to modify it).
  - **Today:** rows already alternate colour, always (`usesAlternatingRowBackgroundColors` in `src/plugin/ToolWindow.mm`). A click selects a cell; typing or Return starts an edit, and double-click also edits (USER_GUIDE, Editing).
  - **Decide:** the options to offer (for example banding on or off, grid lines, text size). Name the table styles, or drop the phrase. If single-click editing is wanted, decide how it works with selection, Fill Down and paste.
- [ ] Allow the Log Table to function as a fully featured display within Nextpad++ (with a QSO sidebar) for editing ADIF log files.
  - **Today:** the Log Table is an ADIF Lint window, not part of Nextpad++'s own layout. It edits the open .adi file as the document. The Record panel is docked in Nextpad++ through `NPPM_DMM_REGISTERPANEL` (`src/plugin/ADIFLint.mm`).
  - **Decide:** whether "within Nextpad++" means a docked Nextpad++ panel (using the same API as the Record panel), a tab in the Operating Console, or both; and what the QSO sidebar is: the QSO panel or the Record panel.

### QSO Panel

- [ ] Move the "Spot when logging" options from the bottom of the panel into Profiles in the Settings menu, based on configured online accounts, and make them available via right-click.
  - **Today:** `src/plugin/NewQsoPanel.mm` has five checkboxes: the DX cluster, pota.app, ClubsOTA, HRDLog.net and OpenHamClock. The first two always show. The other three appear only when their account is set up. `StationProfile` (`src/core/adif_profiles.h`) holds fields, facts and account links, but no spot settings.
  - **Build:** a per-profile field saved with the other profile data, and a right-click menu on the QSO panel.
  - **Decide:** whether the checkboxes stay in the panel or move wholly to the right-click menu, and what happens when a profile's account is missing.
- [ ] Move the Look up dropdown and the note about what else is written into Profiles as well, selectable via right-click.
  - **Today:** the Look up popup (Off, Country data, QRZ.com, HamQTH) is in `src/plugin/NewQsoPanel.mm`. The note "Also written, from the {station}: …" is set in `src/plugin/ADIFLint.mm` and lists station fields that will be written without being shown.
  - **Constraint:** callbook accounts are user-wide (Settings → Online Accounts), so a per-profile Look up needs a new profile field, and it must fall back cleanly when the profile's account is missing.
  - **Decide:** where the right-click menu lives, and whether the note's on or off state is per profile.
- [ ] Add a right-click menu with predefined logging fields based on operating style: POTA, DX, IOTA, SOTA, and other programs.
  - **Correction:** the Map's operating styles are Social, Chasing, Contest and Portable (`mapOperatingStyle`). This item is about programs and activities, so call them program presets to avoid confusion with those styles.
  - **Today:** no presets. Fields… (`src/plugin/QsoFieldsPanel.mm`) edits the list, and Use the Log's Fields resets it. Activation fields exist for POTA, WWFF and SOTA (`activationFields` in `src/core/adif_profiles.h`). IOTA has no activation program in the code.
  - **Decide:** the field list for each preset (for example SIG, SIG_INFO and POTA_REF for POTA, SOTA_REF for SOTA, and the IOTA field for IOTA), and whether presets apply only to New QSO.

### Activations & Spots Panel

The window is `cmdPotaSpots` in `src/plugin/LogTools.mm`. It has an option row (program, activity, filter, band and mode), a sortable 10-column table (UTC, Activator, kHz, Mode, Reference, Name, Area / Program, Worked, LoTW, Comments), and the buttons Refresh, Use in New QSO and Close.

- [ ] Add a right-click option to switch between vertical and horizontal orientation.
  - Vertical: frequency, callsign, mode, and spot time.
  - Horizontal: more columns.
  - **Correction:** the window is one table, and the code has no orientation setting. Read as column presets, the vertical set maps to kHz, Activator, Mode and UTC.
  - **Decide:** confirm that the option means column presets, not a rotated or stacked layout, and whether the choice is saved per window.
- [ ] Allow the Filter/Search, other dropdowns, description heading, and bottom buttons to be hidden.
  - **Today:** the window has no headline. A faint line above the option row shows the log's name, and the status line sits below the option row.
  - **Decide:** what "description heading" refers to (the log's name line, or the status line). Whether hiding the program popup also hides the source choice, which Settings → Spot Sources also sets. Keep Use in New QSO reachable when its button is hidden: double-click and Return already work.
- [ ] Add a frequency/band display option with markers showing where spots are located.
  - **Today:** no graphic. Spots are listed by frequency in kHz. The Map has a band table and a spot heat map, but this window does not.
  - **Decide:** the span (the chosen band, or all HF bands), the marker colours (the Map's "By confirmation" meanings, or mode), and whether clicking a marker selects its row.
- [ ] If hamlib or another integration provides frequency, show a current-tuned-frequency marker (can be turned off).
  - **Today:** the radio is read by `src/plugin/Radio.mm` through `radio::state()`. rigctld (Hamlib) is asked once a second, and N1MM Logger+ and MacLoggerDX broadcast their radio data. The app never sends commands to the radio. `adif::RadioState` (`src/core/adif_apps.h`) gives the receive frequency in hertz (`hz`), or zero when unknown.
  - **Decide:** what the marker shows when no radio is connected or the reading is stale (hide it rather than show an old frequency), and where the marker appears (the band display above, the list header, or both).

### QSO Details Panel

- [ ] Display the same info as the "Selected" card in the Interactive Menu, including the flat buttons: New QSO, Center, Watch, and Next Opportunity.
  - **Correction:** "Interactive Menu" is read as the Interactive Map's right-hand selected panel. Its Selected card shows the chosen spot, QSO or area, with New QSO, Center, Watch and Next Opportunity.
  - **Today:** QSO Details (`ADIFQsoDetailsView` in `src/plugin/Workspace.mm`) shows Why this contact, Lookup, This QSO and Your QSOs with this call, for the call in the QSO panel. It has no buttons.
  - **Decide:** the source. The Selected card follows the map's choice, and QSO Details follows the QSO panel's call. Choose one, or use the map's choice when there is one and the QSO panel's call otherwise. Center and Next Opportunity need the Map, so decide what they do when the Map is closed.
- [ ] Add right-click toggles for levels of detail: the details section (usually below station info) and the command buttons.
  - **Today:** no toggles. The Map's Selected card has a Details section, closed at first and remembered (`mapDetailsOpen`).
  - **Decide:** which sections make up the details section in QSO Details (Lookup, Your QSOs, or both). This depends on the item above, since the buttons must exist first.

### Operating Aids → Elmer Panel

The panel is registry id `aids` in `src/plugin/Panels.mm`. Its suggestions and topics are in `src/core/adif_aids.cpp`, its scripts in `src/core/adif_scripts.cpp`, and its menu in `src/plugin/ADIFLint.mm`.

- [ ] Rename the Operating Aids panel to "Elmer".
  - **Today:** the title is `N(@"Operating Aids")` in `src/plugin/Panels.mm`. The Panels menu, the Map's toolbar button and USER_GUIDE all use it. Translations live in `data/lang/*.json` (de, es, fr, ja, ko).
  - **Decide:** whether "Elmer" is translated in each language or kept as a name, and whether the menu reads "Show Elmer".
- [ ] Separate scripted prompt bubbles from suggested prompt bubbles.
  - Scripted: exactly what to say.
  - Suggested: general operating best practices, including Q-codes, etc.
  - **Today:** scripts and suggestions appear in the same panel, and Prompt Style (List, Cards, Minimal) sets the layout. Suggestions are labelled "Suggestion:" for VoiceOver, so they are not mistaken for facts. No Q-code reference exists in the code; `QRL?` appears only inside scripts.
  - **Build:** the Q-codes for Suggested need a data table, since none exists.
  - **Decide:** the visual difference that works in all three layouts (for example separate groups, a colour, or a "Script" label), and which Q-codes to include.
- [ ] Improve suggestions: the number of selections displayed is inconsistent and the menu options are vague.
  - **Correction:** the count is inconsistent by design. `shown()` in `src/core/adif_aids.cpp` shows one fewer than the level's label for Chasing, Contest and Portable: Standard (two) shows one, and More (three) shows two. Topics already covered in the notes are also skipped, which reduces the count further.
  - **Build:** either make the displayed count match the label, or relabel the menu. Make each option's wording specific: "Suggestions at once" (Off, 1, 2 or 3), "New suggestions" (when they change), "Topics" and "Prompt Style" (the aids menu in `src/plugin/ADIFLint.mm`).
  - **Decide:** which fix to make, and the new wording for each option.
- [ ] Add practical guidance for split operation and Fox and Hound, including how to tell when the other station may be doing so.
  - **Today:** no split or Fox and Hound topic. The topics are weather, getting started, interests, clubs, local area, QSL, work, stage of life, closing and good practice (`src/core/adif_aids.cpp`).
  - **Terms, checked 2026-11-09:** split operation means transmitting on one frequency and listening on another, so callers can hear the DX station (OnAllBands, "What is Split Operation in Ham Radio?"). Split also keeps distant stations out of a pile-up's noise (Wikipedia, "DXpedition"). On CW and RTTY, the DX station sends "UP" or "UP 2" after a contact, and the usual shift is 2–5 or 10 kHz; on phone, a DXpedition gives a listening range instead (transmit on 14.195 MHz, listen from 14.200 to 14.210 MHz) (OnAllBands). That is one source. A second OnAllBands article (K8MSH, 12 October 2026) describes a DX station announcing "listening up five" during a pile-up. Both are from one publisher, so confirm the convention against an independent source before writing text. The same article gives a practical cue for the guidance: a station you can hear may not hear you because it is listening on another frequency, or because of antenna or noise differences at its end.
  - **Terms, FT8 Fox and Hound:** in WSJT-X, one DXpedition station (the Fox) sends in the 300–900 Hz audio passband, 60 Hz apart, and answers up to five Hounds in one transmission. Hounds call above 1000 Hz, and Hound mode forces the transmit frequency above 1000 Hz (HamPost, "Fox and Hound Mode: FT8 DXpedition Operating Explained"). So in FT8 the callers' offset is audio, not an "UP n" split.
  - **Decide:** the signs that another station may be using split or Fox and Hound (for example a Fox sending low in the passband and answering several callers at once, or on CW and RTTY a DX station sending "UP" after a contact), matched by keyword in the same way as the existing topics.
- [ ] Add band plan details: frequencies used for different digital modes, DX calling frequencies, etc.
  - **Today:** no band plan data exists in the code. A logging-software manual (N1MM Logger+, `n1mmwp.hamdocs.com/manual-operating/digital-modes/`) lists PSK31 calling frequencies by band, for example 3580 kHz on 80 m, 7035 kHz on 40 m and 14070 kHz on 20 m, and says they start from the IARU band plan. It lists no FT8 frequencies, so treat it as a cross-check, not a source.
  - **Build:** store the table as data in `src/core`, beside the existing reference tables.
  - **Decide:** the source and its date (the IARU and ARRL band plans), and the IARU region. Plans differ between Regions 1, 2 and 3, so the region must come from the station's DXCC entity or from a setting.
- [ ] Add a chat-bot-style virtual Elmer that can be configured to personal taste (e.g., Q-code reference only, or coached mode).
  - **Today:** no chat, language-model or network code for this exists. The aids are rule-based.
  - **Constraint:** the app sends nothing to third parties without the user's explicit choice. Offline Mode and Slow Network Connection must stop any request, as `src/plugin/Network.mm` does. QSO data is personal (callsigns, names, locations).
  - **Decide:** the first version. Option A is an offline, rule-based guide over the existing topics and a Q-code table, with no network. Option B is a language-model provider, opt-in, with a stated data policy. Option A is the safer start. Define "Q-code reference only" and "coached mode" as concrete behaviours.

### Interactive Map Panel

- [ ] Make the legend configurable and treat it as another layer.
  - **Today:** Map Appearance → On the map sets the legend's position (off, or one of four corners) and layout (a column, or across the map). It can be dragged to another corner, and clicking an entry hides or shows that kind of spot or program (`drawLegend` in `src/plugin/MapView.mm`).
  - **Build:** the legend becomes an entry in the Layers card, with its on or off state kept with the other layers and Quick Views.
  - **Decide:** whether the legend's settings move from Map Appearance into the layer.
- [ ] Move the cards from the right-side expanding window (Selected, Details, Situation, Band Conditions, Recent Spots) into map overlays that can be turned on/off and configured.
  - **Correction:** the right side has three cards: Selected (with Details inside it, closed at first), Situation (with Band conditions and Recent spots inside it, in Live) and Awards (in History). Band conditions and Recent spots are not cards of their own.
  - **Constraint:** the map keeps at least 240 points of height (`src/plugin/Map.mm`, the map view's constraints).
  - **Decide:** whether Awards is included; how overlays are sized and placed; and whether they replace the selected panel or sit beside it. Selected and Situation are the largest parts of the change.
- [ ] Move the search bar to the top center of the map.
  - **Today:** the search field ("Find a call, grid, DXCC entity or park", ⌘F) is in the header on the right, beside the QSL status, the solar tile, the bell, Map Appearance, Save, Settings and Help (`src/plugin/Map.mm`, the header build).
  - **Decide:** whether it becomes an overlay on the map's top edge or a centred item in the header. An overlay must not cover the zoom buttons at the top left or a legend set to the top right.
- [ ] Move the QSL sync status to the Sync panel.
  - **Today:** the header button "QSL synced {date}" (or "QSL: never synced") opens QSL Sync (`mw.synced` in `src/plugin/Map.mm`). The Sync Activity panel is registered as `kActivity` in `src/plugin/Panels.mm`.
  - **Decide:** whether the header keeps a link to the Sync panel or drops the button.
- [ ] Blend the top toolbar vertical dividers, which are too bright white, with the UI/UX design.
  - **Today:** the dividers between groups in the Map's second toolbar are drawn in `NSColor.separatorColor` at 90% opacity (`ADIFFlowView` in `src/plugin/Map.mm`). `src/plugin/Theme.h` has no separator token.
  - **Build:** use a theme token, so the dividers match the other surfaces in light, dark, Night (red) and Increase Contrast. The architecture doc lists separators under Surfaces.
- [ ] Move the buttons to the right of the filter dropdowns up to the very top toolbar.
  - **Today:** Save View..., Copy Map and Focus Map are the last group of the Map's second toolbar, after the filter dropdowns (`map.toolbar` in `src/plugin/Map.mm`).
  - **Decide:** the header is already crowded. Set the order in which header items give way when the window is narrow.
- [ ] Split the legend into layers that can be dragged and dropped to different locations on the map.
  - **Today:** one legend box that moves as a whole to one of five positions (`_legendFrame` and `_legendDragging` in `src/plugin/MapView.mm`).
  - **Decide:** the pieces (for example spot kinds, bands, modes, programs and markers), where each may be placed, and how positions are saved. Depends on the legend-as-layer item above.
- [ ] Add quick zoom buttons for 1x, 2.5x, and 4x to the top-left zoom nav bar.
  - **Today:** the nav bar has zoom in, a zoom readout, zoom out, a rule, then Home, Fit Log and World (`navStack` in `src/plugin/Map.mm`). The zoom is continuous, up to 1,024× (`src/plugin/MapView.h`). Start Logging opens at 2.5× about Home.
  - **Decide:** what 1× means. A comment at `webZoom` in `src/plugin/MapView.mm` says the whole world shows at 1×; confirm that matches World. Decide whether the buttons zoom about the centre or about Home.
- [ ] Add a star sky background when the full Earth is in view.
  - **Today:** no star field exists. The background is the palette's sea colour.
  - **Constraint:** Night (red) uses only red shades, with no green or blue (USER_GUIDE, Colours), so any stars there must be red or left off. The Light palette is for printing and should stay plain.
  - **Decide:** when "the full Earth is in view" starts (the globe, or World zoom), the density of stars, and whether Export PNG includes them.
- [ ] Add a map overlay for network connection speed (e.g., spots/min).
  - **Correction:** Show the spot rate already exists (Map Appearance → Spots, `mapSpotRate`). It shows spots per minute and the five-minute average in the top right corner. Connection speed is not measured anywhere. Slow Network Connection is only a user setting (`src/plugin/Network.mm`).
  - **Decide:** either (a) make the spot rate a layer overlay that can be turned on and off, or (b) measure the feeds (for example bytes per second, or the age of the last message per feed). Option (a) is the smaller change; option (b) needs a definition of "speed".
- [ ] Add a map overlay for propagation and band conditions.
  - **Today:** Sun and propagation layers (Aurora, NCDXF beacons, the spot heat map), the space weather tile in the header, and the Band conditions card (from spots, in Live). The map shows no per-band status.
  - **Decide:** after the Band Conditions and Propagation panels define their status and data, which status the map draws (per band, per region, or per path).
- [ ] Add an overlay option to hide the top two toolbars, leaving only the dropdown filters, to maximize the world map.
  - **Today:** Focus Map hides the sidebar, list and selected panel, but not the toolbars. The filter dropdowns form one group of the second toolbar (band, mode, dates, confirmed, DXCC, POTA, spot age, spot source, continent and More Filters).
  - **Decide:** "top two toolbars" means the header and the second toolbar. Set how the user brings them back: a shortcut and a Panels menu item must remain, since the toolbars hold the controls.
- [ ] Add a VOACAP overlay offering MUF, LUF, and other info.
  - **Today:** none. The same constraints as the Propagation panel apply: no automated access to voacap.com, so a local engine is needed.
  - **Note:** a VOACAP result depends on the path, the hour and the month. The overlay needs a stated transmit point (home by default), a time (now, or a chosen UTC hour), and a grid resolution. It must not compute every square on every pan.
  - **Decide:** the engine and its licence (shared with the Propagation panel), the grid resolution, and the default (off).

