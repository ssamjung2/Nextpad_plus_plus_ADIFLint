# Plugin Enhancement Backlog

Enhancements requested for the ADIF Lint plugin, captured as they are raised.

Each item is a checkbox entry. Unchecked items are open.

Each item states the behaviour requested in bold, then notes under these labels:

- **Today:** what the code and docs do now. Checked against the source on 2026-11-09.
- **Correction:** where the original wording did not match the code.
- **Constraint:** a rule from the code, the docs or a third party that the change must respect.
- **Build:** where the change goes.
- **Decide:** questions to settle before building. An item without **Decide** can be built as written.
- **Design:** where the item is designed (docs/PANEL_PRESENTATIONS.md) and, in short, what the design proposes for its **Decide**. A proposal is not a decision: the item stays as written until a **Decided** line is added.

Paths are relative to the repository root.

**After the windowing spike:** these items waited for it (docs/WINDOWING_SPIKE.md), from 2026-11-13, while it rebuilt
the windowing and UI code they build on; they now build on its base. **Build** notes written before it may name files it
moved or renamed (docs/WINDOWING_ARCHITECTURE.md, section 10.4); Code health and speed was written against its code.

## Items

### New Panels

- [ ] **Band Conditions panel.** A new operating panel that lists each HF band, 160 m to 10 m, with a status word: Good, Fair or Poor.
  - **Today:** no such panel. The Interactive Map's Band conditions card (`fillBandConditions` in `src/plugin/Map.mm`) lists each band's stations spotted, stations heard within 1,500 km and best report, with no status.
  - **Build:** a registry entry in `panels::all()` (`src/plugin/Panels.mm`) with its own `adif::layout` id, and a view controller.
  - **Decide:** the rule that sets each status (for example, spot counts and reports in a recent window, space weather from `src/plugin/Solar.mm`, or both), and the time window it covers.
  - **Design:** docs/PANEL_PRESENTATIONS.md, New panels, Band Conditions. Proposes the status from stations heard within 1,500 km in the last 15 minutes (Good: five or more; Fair: one to four; Poor: spotted elsewhere, none near you), and the same rows as the Map's Band conditions overlay.
- [ ] **Propagation panel.** A new operating panel that shows predicted LUF, MUF and VOACAP results for each HF band over a day, for a chosen path.
  - **Correction:** LUF and MUF belong to a path and a time, not to a band. The panel needs a path (for example, home to a chosen DXCC entity or grid square) and a UTC hour or a 24-hour view.
  - **Today:** no propagation prediction exists. Space weather (SFI, K, A, X-ray, NOAA scales) and the aurora are in `src/plugin/Solar.mm` and `src/plugin/MapPropagation.mm`. `docs/ADIF-Lint-online-services-API-integrations.md` (section 5) lists candidate sources.
  - **Constraint:** voacap.com's terms prohibit all automated access to its services unless agreed in advance, so VOACAP must run as a local engine. The site describes VOACAP as free software from NTIA/ITS. Check the licence of any engine or port before bundling it.
  - **Decide:** the engine (or an approved data source); the outputs to show (MUF, LUF, and per-band reliability or SNR, to be confirmed against the VOACAP manual); and whether it works in Offline Mode (a local engine would).
  - **Design:** docs/PANEL_PRESENTATIONS.md, New panels, Propagation. Proposes a chart of bands by UTC hour for the path to the contact in hand, with the best bands now and the next change above it; marked as predicted.

### Map Settings

- [x] Move the Map Appearance panel into the Settings window, renamed Map Display or Map Preferences.
  - **Correction:** Map Appearance became a panel by decision. `docs/WINDOWING_ARCHITECTURE.md` (Decision 4 and Phase F) makes it a registry panel (`mapstyle`) that docks beside the Map. Moving it into Settings reverses that decision and removes it from the Panels menu and the Operating Console.
  - **Constraint:** Settings already has a **Map** page (Map Detail, `src/plugin/Settings/Pages/MapPage.mm`), so the new name must not clash with it. A new name needs translations in `data/lang/*.json`.
  - **Decide:** confirm the reversal, and choose the name.
  - **Decided 2026-11-18:** the reversal is confirmed, and the page is named **Map Display**, beside the Map page;
    the Map's Appearance button opens it (`docs/WINDOWING_ARCHITECTURE.md`, decision 8; planned for Phase J).
  - **Done 2026-11-19** (in the windowing spike, ahead of Phase J, before the Map's containment): moved as it was into
    Settings' **Map Display** page; the Map's button, now **Map Display...**, opens Settings at it; it left the Panels
    menu and the Operating Console, its layout id `mapstyle` kept reserved. Settings' own look followed the same day (step 2):
    its settings in Settings' groups, always open, each heading saying what is chosen, with switches for what is on or off.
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
  - **Design:** docs/PANEL_PRESENTATIONS.md, Static Map, Options (Outlines, Size, Worked). Proposes three sizes for a window of its own (Small 240×200, Medium 380×285, Large 520×390; in the console the slot sets the size) and all three worked layers, off at first.
- [ ] Add alternate flat projections of the Earth.
  - **Today:** one fixed projection: equirectangular, with the east-west scale corrected by the cosine of latitude. The Interactive Map offers `adif::Projection` (`src/core/adif_projection.h`): Equirectangular, Mercator, Equal Earth and Globe.
  - **Decide:** which flat projections to offer (Mercator and Equal Earth are the flat choices; Globe is not flat), the default, and whether the automatic fit to the contact and your station still applies in each.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Static Map, Options (Projection). Proposes Mercator and Equal Earth beside Equirectangular, which stays the default, with the automatic fit in each. A projection centred on your station is a separate item below.
- [ ] Use accurate geographic boundaries on the generic map.
  - Assumes "generic map" means the Static Map. If it means another map, change this item.
  - **Today:** the Static Map draws only `adif::MapLayer::Land110`, with no borders. The Interactive Map uses `Land50` when zoomed in, `Borders50` for country borders and `States50` for states (`src/plugin/MapLayers.mm`).
  - **Decide:** which layers the small panel draws at its size (for example, Land50 and Borders50 always, States50 when a US contact is shown).
  - **Design:** docs/PANEL_PRESENTATIONS.md, Static Map, Options (Outlines). Proposes Land50 and Borders50 always, and States50 when the contact is in the US.
- [ ] Update the generic overlay grid to offer high-level grid squares as an option.
  - **Today:** six fixed divisions each way, with no labels and no Maidenhead meaning.
  - **Build:** a choice of Off, Fields (Maidenhead fields, 20° by 10°, labelled such as FN) and Squares (2° by 1°, labelled such as FN31), matching the Interactive Map's grid overlay.
  - **Decide:** whether "high-level" means fields only.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Static Map, Options (Grid). Proposes Off, Fields and Squares, with Fields at first.
- [ ] When a QSO is being logged and appears on the map, show corresponding info based on the display option (e.g., country and flag, grid, park).
  - **Today:** the contact is a marker with no label. Country flags are built by `src/core/adif_flags.h`.
  - **Build:** a label beside the contact marker showing the chosen item: the country with its flag, the grid square used for placement, or the park (SIG_INFO or POTA_REF, with its name when the park list is downloaded).
  - **Decide:** one option at a time or several, and the default (country and flag is suggested).
  - **Design:** docs/PANEL_PRESENTATIONS.md, Static Map, Design part 3 and Options (Label). Proposes one choice at a time, country and flag at first, on one line after the call.
- [ ] Add an option to default to a specific geographic region (e.g., NA, SA, AF, EU) as well as the global view.
  - **Today:** no global or region default. The view always fits the contact and your station. The Interactive Map has seven regions (Africa, Antarctica, Asia, Europe, North America, Oceania, South America), defined in `src/plugin/Map.mm`.
  - **Build:** options Auto (fit the contact, the current behaviour), Whole world, and one per region. NA is North America, SA is South America, AF is Africa and EU is Europe.
  - **Decide:** whether to add AS, OC and AN, and whether the region applies when a contact is shown or only when none is.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Static Map, Options (View). Proposes every continent (AS, OC and AN too), the chosen view applying only when no contact shows.
- [ ] Lead with the bearing and distance in a strip above the map, and show the spot in one line under the map. *(Added 2026-11-18.)*
  - **Today:** the distance and bearing are a caption in small type, and the spot's card is laid over the map (`src/plugin/Panels/StaticMap/StaticMapView.mm`; Spot Info turns the card off and on).
  - **Build:** two strips in the view, above and under the map. In a frame near the least size the strips go and the bearing is drawn in a corner of the map.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Static Map, Design parts 1 and 4.
- [ ] Draw the path as a great circle, and shade night. *(Added 2026-11-18.)*
  - **Today:** the way between the stations is one straight dashed line between their two points on the map (`StaticMapView.mm`). The distance is already a great-circle distance (`adif::greatCircleKm`). The Static Map draws no day and night; the Interactive Map shades the sun's side from `src/core/adif_sun`.
  - **Build:** points along the great circle projected one by one, split where the path leaves an edge of the map; the night side from the sun's position, as the Interactive Map draws it.
  - **Decide:** whether the long path is drawn too (fainter), or only named in the strip.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Static Map, Design part 2.
- [ ] With no contact in hand, show today's contacts with distance rings. *(Added 2026-11-18.)*
  - **Today:** with no contact the map shows your station alone.
  - **Build:** the log's QSOs of the current UTC day as dots, rings at set distances about your station, and a count in the top strip (QSOs, states or entities, the farthest). It needs no connection.
  - **Decide:** "today" as the UTC day or the activation; the rings' distances; whether clicking a dot makes that contact the one in hand.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Static Map, Nothing in hand.
- [ ] Offer a projection centred on your station, where the direction on the map is the direction to turn the antenna. *(Added 2026-11-18.)*
  - **Today:** `adif::Projection` (`src/core/adif_projection.h`) has Equirectangular, Mercator, Equal Earth and Globe. None is centred on a chosen point with true bearings.
  - **Build:** an azimuthal equidistant projection in `adif_projection`, with tests beside the others.
  - **Decide:** whether to build it at all; it is beyond the flat projections asked for above.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Static Map, Options (Projection).

### Log Panel

The Log Table is `cmdLogTable` in `src/plugin/LogTools.mm`.

- [ ] Add right-click settings to hide Filter/Search, buttons, and the top description/instructions, so the panel can show just a table within a frame.
  - **Today:** the window has a filter row ("Filter: call, park, mode...", with a count), a status line above the table that carries the instructions (for example, "Click a cell and type, or press Return, to edit it") and also warnings, six bottom buttons (New File, Open File, Bulk Edit Selected, Organize Log, Add Row and Export CSV), and Close.
  - **Constraint:** the status line also reports errors and warnings, such as structural problems or a read-only log. Those must stay visible when the instructions are hidden.
  - **Decide:** whether to hide only the instructions, or the whole line with warnings shown elsewhere. Keep a way to close the window (Close or Escape).
  - **Design:** docs/PANEL_PRESENTATIONS.md, Log Table, Design (three presentations). Proposes hiding only the instructions (behind a help button), the line staying for errors and warnings; a short frame shows the heading and rows only, and its close button and Escape close it.
- [ ] Make right-clicking column headings show predefined views aligned to usage, both standalone and within a predefined layout.
  - **Today:** a right-click on a heading opens a checklist of columns, plus Add Field and Remove Field (`table.menu` in `src/plugin/LogTools.mm`). Sorting is remembered. There are no named views. Save View and Quick Views belong to the Interactive Map, not the Log Table.
  - **Decide:** the views and their columns (for example Logging, Activation, QSL status and Contest). "Within a predefined layout" means an Operating view layout preset (`src/core/adif_layout.h`) can select a view for the Log Table.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Log Table, Views. Proposes seven: Recent, Logging, Activation, Contest, QSL, Check, and The log's fields; a layout names the view its Log Table uses.
- [ ] Add layout format options, such as banded rows and table styles (e.g., click a field to modify it).
  - **Today:** rows already alternate colour, always (`usesAlternatingRowBackgroundColors` in `src/plugin/ToolWindow.mm`). A click selects a cell; typing or Return starts an edit, and double-click also edits (USER_GUIDE, Editing).
  - **Decide:** the options to offer (for example banding on or off, grid lines, text size). Name the table styles, or drop the phrase. If single-click editing is wanted, decide how it works with selection, Fill Down and paste.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Log Table, Format. Proposes banding on or off, grid lines and text size; editing stays as it is, with no single-click editing.
- [ ] Allow the Log Table to function as a fully featured display within Nextpad++ (with a QSO sidebar) for editing ADIF log files.
  - **Today:** the Log Table is an ADIF Lint window, not part of Nextpad++'s own layout. It edits the open .adi file as the document. The Record panel is docked in Nextpad++ through `NPPM_DMM_REGISTERPANEL` (`src/plugin/ADIFLint.mm`).
  - **Decide:** whether "within Nextpad++" means a docked Nextpad++ panel (using the same API as the Record panel), a tab in the Operating view, or both; and what the QSO sidebar is: the QSO panel or the Record panel.
  - **Design:** not designed in docs/PANEL_PRESENTATIONS.md. Its Full presentation is what would dock; the sidebar would be the QSO panel.
- [ ] Mark the row just logged, and bring your earlier QSOs with the call in hand to the top of the table. *(Added 2026-11-18.)*
  - **Today:** a logged QSO appears in the table (USER_GUIDE, Log a contact). Earlier QSOs with a call are a fact in the lookup (Worked before) and a section of QSO Details; the table does not gather them.
  - **Build:** while a call is typed, the rows with that call first, under a line that counts them, then the newest rows; the row just logged marked until the next call is typed. Display only: the log's order is untouched.
  - **Decide:** whether this applies in every presentation or only in the short ones (a strip, under the form).
  - **Design:** docs/PANEL_PRESENTATIONS.md, Log Table, Marks on rows.
- [ ] Mark rows that have problems, and offer Problems only. *(Added 2026-11-18.)*
  - **Today:** Check Log lists every problem with its record, line, field and repair, in a task window that cannot sit in ADIF Lint's window. The Log Table does not show which rows have problems.
  - **Build:** a mark with the count on each row the checker faults, its text when pointed at, and Problems only in the headings' menu; a Check view that includes the mark's column.
  - **Decide:** whether this takes the place of a separate Problems panel (docs/LAYOUT_STENCILS_PLAN.md, decision L6); whether a click on the mark opens Check Log at that record.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Log Table, Marks on rows.
  - **Decided 2026-11-18:** kept in the design. It takes the place of a separate Problems panel for log care.

### QSO Panel

- [ ] Move the "Spot when logging" options from the bottom of the panel into Profiles in the Settings menu, based on configured online accounts, and make them available via right-click.
  - **Today:** `src/plugin/NewQsoPanel.mm` has five checkboxes: the DX cluster, pota.app, ClubsOTA, HRDLog.net and OpenHamClock. The first two always show. The other three appear only when their account is set up. `StationProfile` (`src/core/adif_profiles.h`) holds fields, facts and account links, but no spot settings.
  - **Build:** a per-profile field saved with the other profile data, and a right-click menu on the QSO panel.
  - **Decide:** whether the checkboxes stay in the panel or move wholly to the right-click menu, and what happens when a profile's account is missing.
  - **Design:** docs/PANEL_PRESENTATIONS.md, QSO, The foot and The menu. Proposes the boxes leave the form for the profile and the form's menu, a service whose account is missing shown greyed with the reason, and one line at the form's foot naming what Log QSO will also spot.
- [ ] Move the Look up dropdown and the note about what else is written into Profiles as well, selectable via right-click.
  - **Today:** the Look up popup (Off, Country data, QRZ.com, HamQTH) is in `src/plugin/NewQsoPanel.mm`. The note "Also written, from the {station}: …" is set in `src/plugin/ADIFLint.mm` and lists station fields that will be written without being shown.
  - **Constraint:** callbook accounts are user-wide (Settings → Online Accounts), so a per-profile Look up needs a new profile field, and it must fall back cleanly when the profile's account is missing.
  - **Decide:** where the right-click menu lives, and whether the note's on or off state is per profile.
  - **Design:** docs/PANEL_PRESENTATIONS.md, QSO, The menu and the Station line. Proposes Look up in the same menu, and the Station line (which lists those fields) in place of the note.
- [ ] Add a right-click menu with predefined logging fields based on operating style: POTA, DX, IOTA, SOTA, and other programs.
  - **Correction:** the Map's operating styles (Social, Chasing, Contest, Portable) were removed 2026-12-24, and Operating Aids follow an activity (Everyday, Hunting, Activating). This item is about programs, so call them program presets to avoid confusion with those.
  - **Today:** no presets. Fields… (`src/plugin/QsoFieldsPanel.mm`) edits the list, and Use the Log's Fields resets it. Activation fields exist for POTA, WWFF and SOTA (`activationFields` in `src/core/adif_profiles.h`). IOTA has no activation program in the code.
  - **Decide:** the field list for each preset (for example SIG, SIG_INFO and POTA_REF for POTA, SOTA_REF for SOTA, and the IOTA field for IOTA), and whether presets apply only to New QSO.
  - **Design:** docs/PANEL_PRESENTATIONS.md, QSO, Program presets. Proposes a field list for each preset (Everyday, DX, POTA hunting, POTA activating, SOTA, WWFF, IOTA), applying to the QSO panel only.
- [x] Group the form's fields by who fills them: your station, the call, this contact, the radio, the time, the lookup. *(Added 2026-11-18.)*
  - **Done 2026-12-28** (bv-39; `adif_qsoform`), as the owner approved the preview.
  - **Today:** one list of rows in the log's own field order (`src/plugin/Panels/Qso/QsoPanel.mm`; USER_GUIDE, Logging with the QSO panel). The fields scroll; the options and buttons under them stay in view and take about 190 points. An activation's fifteen fields need about 690 points to show without scrolling.
  - **Constraint:** the record must still be written in the log's own field order, with every field it writes now. Only the display is grouped.
  - **Build:** the station's fields (STATION_CALLSIGN, OPERATOR, OWNER_CALLSIGN, TX_PWR, the MY_ fields) and the fields the lookup filled each fold to one line that opens to rows; BAND, FREQ, MODE and SUBMODE share a row, as do QSO_DATE and TIME_ON, and RST_SENT and RST_RCVD. Tab skips a folded line.
  - **Decide:** ADIF names as the labels, as now, or plain words with the ADIF name in the tooltip.
  - **Design:** docs/PANEL_PRESENTATIONS.md, QSO, Design. About 450 points for everyday logging and 390 for an activation.
- [x] Keep one status line at the form's foot: what stops Log QSO, or "Ready to log", and what logging will also spot. *(Added 2026-11-18.)*
  - **Done 2026-12-28** (bv-39; `adif_qsoform`), as the owner approved the preview.
  - **Today:** each field is checked as you type and a duplicate gets a warning (USER_GUIDE). While activating, Operating Aids says "Ready to log" or what is missing; the form itself has no one place that does.
  - **Design:** docs/PANEL_PRESENTATIONS.md, QSO, The foot.
- [x] Show the verdict in one line under the call: a duplicate, or what the contact is new for. *(Added 2026-11-18.)*
  - **Done 2026-12-28** (bv-39; `adif_qsoform`), as the owner approved the preview.
  - **Today:** the reasons are in QSO Details (Why this contact), which may be closed or behind a tab.
  - **Decide:** whether the line stays while QSO Details is in view in the console.
  - **Design:** docs/PANEL_PRESENTATIONS.md, QSO, Design (Call).

### Spots Panel

The panel is `src/plugin/Panels/Spots/ActivationsSpots.mm`. Since bv-14 (2026-12-25) it is the hunt: a row of ticks (DX, POTA, WWFF, Grids, Park-to-Park, Watch List) with All, Needed first or Needed only, a band strip, a mode pop-up and a search field, a sortable 10-column table (Age, Call, kHz, Mode, What, Needed, Distance, Bearing, Source, Comments), and the buttons Refresh, Close and Use in New QSO.

- [ ] Add a right-click option to switch between vertical and horizontal orientation.
  - Vertical: frequency, callsign, mode, and spot time.
  - Horizontal: more columns.
  - **Correction:** the window is one table, and the code has no orientation setting. Read as column presets, the vertical set maps to kHz, Activator, Mode and UTC.
  - **Decide:** confirm that the option means column presets, not a rotated or stacked layout, and whether the choice is saved per window.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Spots, Columns by width. Proposes column sets chosen by the frame's width unless you choose one (under 500: kHz, Activator, Mode, Age), the choice kept with the layout.
- [ ] Allow the Filter/Search, other dropdowns, description heading, and bottom buttons to be hidden.
  - **Today:** the window has no headline. A faint line above the option row shows the log's name, and the status line sits below the option row.
  - **Decide:** what "description heading" refers to (the log's name line, or the status line). Whether hiding the program popup also hides the source choice, which Settings → Spot Sources also sets. Keep Use in New QSO reachable when its button is hidden: double-click and Return already work.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Spots, Rows only. Takes "description heading" as the status line. Proposes naming the filters in force in the frame's header, where a click opens them.
- [ ] Add a frequency/band display option with markers showing where spots are located.
  - **Today:** no graphic. Spots are listed by frequency in kHz, and a band strip (bv-14) counts the hunt's spots on each band; a click shows only that band. The Map has a band table and a spot heat map, but this panel has no display within a band.
  - **Decide:** the span (the chosen band, or all HF bands), the marker colours (the Map's "By confirmation" meanings, or mode), and whether clicking a marker selects its row.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Spots, The band display. Proposes one band (the radio's, else the filter's), marks by what Worked says, a click choosing the row; a strip above the table in a wide frame, the whole panel in a tall narrow one.
- [ ] If hamlib or another integration provides frequency, show a current-tuned-frequency marker (can be turned off).
  - **Today:** the radio is read by `src/plugin/Radio.mm` through `radio::state()`. rigctld (Hamlib) is asked once a second, and N1MM Logger+ and MacLoggerDX broadcast their radio data. The app never sends commands to the radio. `adif::RadioState` (`src/core/adif_apps.h`) gives the receive frequency in hertz (`hz`), or zero when unknown.
  - **Decide:** what the marker shows when no radio is connected or the reading is stale (hide it rather than show an old frequency), and where the marker appears (the band display above, the list header, or both).
  - **Design:** docs/PANEL_PRESENTATIONS.md, Spots, The band display. Proposes hiding it when no radio is connected or the reading is stale, and showing it in the band display only.
- [x] Add the DX spots the Map's feeds have as a source, ranked as the Map's list ranks them. *(Added 2026-11-18.)*
  - **Done 2026-12-25** (bv-14, the hunt): the panel lists the feeds' spots (the DX cluster, PSKReporter, Spothole, ClubsOTA,
    WSJT-X) with POTA's and WWFF's activators in one table, with a Needed mark and the needed first (`adif::hunt::order`).
  - **Today:** the program menu has POTA, WWFF, More programs (Spothole) and ClubsOTA (`src/plugin/Panels/Spots/ActivationsSpots.mm`): activators only. DX cluster, RBN and PSKReporter spots show on the Interactive Map and in its own list (the Spots tab, with Why it matters), not here.
  - **Build:** a DX spots choice that reads the spots the Map already holds, with the list's columns (call, country, kHz, band, mode, spotter, age, Why it matters) and its order.
  - **Decide:** whether to build it. Without it, a layout that wants a ranked list of DX spots in a slot of its own (Chasing, Contest) has to use the Map's list.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Spots, Sources.
  - **Decided 2026-11-18:** to be built. Until it is, a layout with the Map uses the Map's own list for DX spots.

### QSO Details Panel

- [ ] Display the same info as the "Selected" card in the Interactive Menu, including the flat buttons: New QSO, Center, Watch, and Next Opportunity.
  - **Correction:** "Interactive Menu" is read as the Interactive Map's right-hand selected panel. Its Selected card shows the chosen spot, QSO or area, with New QSO, Center, Watch and Next Opportunity.
  - **Today:** QSO Details (`ADIFQsoDetailsView` in `src/plugin/Workspace.mm`) shows Why this contact, Lookup, This QSO and Your QSOs with this call, for the call in the QSO panel. It has no buttons.
  - **Decide:** the source. The Selected card follows the map's choice, and QSO Details follows the QSO panel's call. Choose one, or use the map's choice when there is one and the QSO panel's call otherwise. Center and Next Opportunity need the Map, so decide what they do when the Map is closed.
  - **Design:** docs/PANEL_PRESENTATIONS.md, QSO Details. Proposes the source as the QSO panel's call while there is one, otherwise what was last chosen (Rules, 1); Center and Next Opportunity unavailable while the Map is closed, with the reason in their tooltips.
  - **Decided 2026-11-18:** what is selected on the Interactive Map populates QSO Details: this panel takes over the Selected card, with the Details inside it. Still open: whether QSO Details opens by itself when something is selected while it is closed; and Center and Next Opportunity while the Map is closed.
  - **Decided 2026-11-18:** when a call is typed in the QSO panel, QSO Details shows that contact; the call takes precedence over a selection on the Map.
- [ ] Add right-click toggles for levels of detail: the details section (usually below station info) and the command buttons.
  - **Today:** no toggles. The Map's Selected card has a Details section, closed at first and remembered (`mapDetailsOpen`).
  - **Decide:** which sections make up the details section in QSO Details (Lookup, Your QSOs, or both). This depends on the item above, since the buttons must exist first.
  - **Design:** docs/PANEL_PRESENTATIONS.md, QSO Details, Levels of detail. Proposes a tick each for the entity's bands, your QSOs with the call, their time and QSL, the rest of the lookup, and the actions.
- [ ] Lead with a verdict banner, and give the lines a stated order so that a short frame keeps the most important. *(Added 2026-11-18.)*
  - **Today:** four sections in one type size: Why this contact, Lookup, This QSO, Your QSOs with this call (`src/plugin/UI/QsoDetailsView.mm`). A short frame cuts off whatever is at the bottom. This QSO repeats the form.
  - **Build:** the first reason as a banner (a symbol, a word and a colour); then bearing and distance; the entity's bands (`adif::bandSlots`, as the Selected card shows them); your QSOs with the call; their time and QSL; the rest. Lines are given up from the bottom of that order, down to the call and the verdict.
  - **Design:** docs/PANEL_PRESENTATIONS.md, QSO Details, Design.
- [ ] After Log QSO, keep showing the contact just logged, with "Logged" and its record as the verdict, until the next call is typed. *(Added 2026-11-18.)*
  - **Today:** QSO Details follows the call in the QSO panel, and logging clears the form for the next contact.
  - **Design:** docs/PANEL_PRESENTATIONS.md, QSO Details, Design (line 2); Rules, 1.

### Operating Aids → Elmer Panel

The panel is registry id `aids` in `src/plugin/PanelTable.mm`. Its suggestions, topics and which blocks show at a height are in `src/core/adif_aids.cpp`, its scripts and their steps in `src/core/adif_scripts.cpp`, its Q-codes and band plans in `src/core/adif_reference.cpp`, its view controller and menu in `src/plugin/Panels/Qso/AidsPanel.mm`, and what its blocks say in `AidsBlocks.mm` beside it.

- [x] Rename the Operating Aids panel to "Elmer".
  - **Today:** the title is `N(@"Operating Aids")` in `src/plugin/Panels.mm`. The Panels menu, the Map's toolbar button and USER_GUIDE all use it. Translations live in `data/lang/*.json` (de, es, fr, ja, ko).
  - **Decide:** whether "Elmer" is translated in each language or kept as a name, and whether the menu reads "Show Elmer".
  - **Decided 2026-11-19 (the owner):** the panel is named **“Elmer” Operating Aids**; the menu reads Show “Elmer” Operating
    Aids. The lead's reading, to confirm when it is built: “Elmer” stays a name in every language, in each language's own
    quotation marks, and Operating Aids is translated as today; the panel id `aids` and its command identifier
    (`org.nextpad.adiflint.panels.aids`) stay. Built in the windowing spike's last step, the foundation's proof.
  - **Design:** docs/PANEL_PRESENTATIONS.md uses the present name until this is decided.
  - **Done 2026-11-24** (in the windowing spike, the foundation's first check): the panel is **“Elmer” Operating Aids** in the Panels menu, its
    window, the console's frames, Visible Panels, the Map's toolbar button and VoiceOver, the layouts' descriptions and Edit
    Scripts' two texts, in five languages: „Elmer“-Betriebshilfen, Ayudas de operación «Elmer», Aides au trafic « Elmer »,
    「Elmer」運用サポート, “Elmer” 운용 도움 (each language's own quotation marks; Spanish and French put the name after the noun).
    The owner accepted these names "for now" (2026-11-23). The aids' heading inside the panel names no style ("Operating Aids",
    ": off", ": hidden"), at the owner's request. The panel's title is `N(@"“Elmer” Operating Aids")` in `src/plugin/PanelTable.mm`;
    the id `aids` and the command identifier are unchanged. The owner's check by hand is pending. Since 2026-12-15 Off stops only
    the suggestions, so the heading is "Operating Aids" or ": hidden"; ": off" is retired.
- [x] Separate scripted prompt bubbles from suggested prompt bubbles.
  - Scripted: exactly what to say.
  - Suggested: general operating best practices, including Q-codes, etc.
  - **Today:** scripts and suggestions appear in the same panel, and Prompt Style (List, Cards, Minimal) sets the layout. Suggestions are labelled "Suggestion:" for VoiceOver, so they are not mistaken for facts. No Q-code reference exists in the code; `QRL?` appears only inside scripts.
  - **Build:** the Q-codes for Suggested need a data table, since none exists.
  - **Decide:** the visual difference that works in all three layouts (for example separate groups, a colour, or a "Script" label), and which Q-codes to include.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Operating Aids, Send next and You might. Proposes separate blocks, scripts boxed in the typeface they are sent in and suggestions as plain sentences (position and shape, so it works in all three looks), with Q-codes in a Reference block.
  - **Decided 2026-12-15 (the owner, on the elmer2 sheet, question 5 as built):** the Q-codes are the twenty the IARU's
    *Ethics and Operating Procedures for the Radio Amateur* lists for use on the air, with their meanings from Recommendation
    ITU-R M.1172, shortened.
  - **Done 2026-12-15** (in the windowing spike, the Proof; base73): the scripts are **Send next**, the open step's script in
    an outlined box, monospaced except on phone; the suggestions are **You might**, plain sentences in a block of their own;
    the Q-codes are in **Reference** (`src/core/adif_reference.cpp`, each with its source). The blocks keep their place and
    shape in all three looks; Cards give each block a card.
- [x] Improve suggestions: the number of selections displayed is inconsistent and the menu options are vague.
  - **Correction:** the count is inconsistent by design. `shown()` in `src/core/adif_aids.cpp` shows one fewer than the level's label for Chasing, Contest and Portable: Standard (two) shows one, and More (three) shows two. Topics already covered in the notes are also skipped, which reduces the count further.
  - **Build:** either make the displayed count match the label, or relabel the menu. Make each option's wording specific: "Suggestions at once" (Off, 1, 2 or 3), "New suggestions" (when they change), "Topics" and "Prompt Style" (the aids menu in `src/plugin/ADIFLint.mm`).
  - **Decide:** which fix to make, and the new wording for each option.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Operating Aids, You might. Proposes making the count match the label ("Suggestions at once: Off, 1, 2, 3"), and the header saying how many wait when the frame is too short to show them.
  - **Decided 2026-12-15 (the owner, on the elmer2 sheet):** the count matches the label, Off, 1, 2 or 3, the same in every
    style. Question 6 changed what was built: **Off** hides only the suggestions (the You might block and the title line's
    count), and the panel's other blocks stay.
  - **Done 2026-12-15** (in the windowing spike, the Proof; base73): "Suggestions at once" reads Off, 1, 2, 3 and shows that
    many, less any your notes already cover; "New suggestions", "Topics" and "Prompt Style" keep their names. At 320 points or
    less the title line says how many wait, with them in its tooltip.
- [x] Make new suggestions new: a natural pause brings back the same ones, and dismissing them all leaves the panel silently empty.
  - **Found:** by the owner, 2026-11-18, testing Operating Aids with VoiceOver: after dismissing the suggestions shown, typing a new call brought none, and the natural-pause timing seemed to do nothing. Not caused by the windowing spike's containment: the aids are worked out the same whether the panel shows, docked or not.
  - **Today:** `aids::suggest` (`src/core/adif_aids.cpp`) picks from one list in a fixed order (activity, mode, before or during a contact, what the notes cover, minus the dismissed), starting at `skip`, which `updateAids` (`src/plugin/Panels/Qso/AidsPanel.mm`) resets to 0 for each new call. So each natural pause (a new call, the lookup's answer, a QSO logged) chooses afresh but gets the same suggestions; only Skip moves along. Dismiss is for good (the `aidsDismissed` setting): Chasing has seven prompts during a contact, so seven Dismiss presses leave no suggestion for any call until Bring Back Dismissed Suggestions, and the panel doesn't say why it is empty. Each keystroke in CALL counts as a new call, though USER_GUIDE says suggestions "never change while you type" (the same suggestions come back, so it mostly doesn't show). Checked by calling `aids::suggest` directly: Chasing at Standard gives `phonetics` for W1AW, K1JT and N0AX alike (`dx-listen` after one Skip), and nothing after seven dismissals; Social gives `name-qth` and `report` for each call, and nothing after nine.
  - **Build:** a natural pause moves on to the next suggestions (an offset kept across calls, which Skip also advances); when every suggestion for the style is dismissed, a line says so, with Bring Back Dismissed Suggestions; a call counts as new once it settles (the lookup's answer, or leaving the field), not at each keystroke, as USER_GUIDE says. Tests in `tests/adif_tests.cpp` for each.
  - **Decide:** whether a dismissed suggestion stays dismissed for good (today) or only for this call or session; and whether the next suggestions follow the list's order or the QSO's progress.
  - **Design:** goes with "Improve suggestions" above and docs/PANEL_PRESENTATIONS.md (Operating Aids, You might).
  - **Decided 2026-12-15 (the owner, on the elmer2 sheet, questions 3 and 4 as built):** Dismiss lasts for good, as before;
    the next suggestions follow the list's order, moving on at each pause.
  - **Done 2026-12-15** (in the windowing spike, the Proof; base73): `aids::Suggester` (`src/core/adif_aids.cpp`) sends the
    suggestions seen to the back when new ones come, so every other one for the contact comes up first, and Skip puts one at
    the back; unseen ones are chosen afresh. When nothing is left to suggest because of what was dismissed, the panel says
    so, with Bring Back (`aids::allDismissed`). A call counts once it settles (the lookup's answer, or leaving CALL), not
    at each key. Tested in `tests/adif_tests.cpp` (`testSuggesterTurns`) and the harness's OperatingAidsPanel.
- [ ] Add practical guidance for split operation and Fox and Hound, including how to tell when the other station may be doing so.
  - **Today:** no split or Fox and Hound topic. The topics are weather, getting started, interests, clubs, local area, QSL, work, stage of life, closing and good practice (`src/core/adif_aids.cpp`).
  - **Terms, checked 2026-11-09:** split operation means transmitting on one frequency and listening on another, so callers can hear the DX station (OnAllBands, "What is Split Operation in Ham Radio?"). Split also keeps distant stations out of a pile-up's noise (Wikipedia, "DXpedition"). On CW and RTTY, the DX station sends "UP" or "UP 2" after a contact, and the usual shift is 2–5 or 10 kHz; on phone, a DXpedition gives a listening range instead (transmit on 14.195 MHz, listen from 14.200 to 14.210 MHz) (OnAllBands). That is one source. A second OnAllBands article (K8MSH, 12 October 2026) describes a DX station announcing "listening up five" during a pile-up. Both are from one publisher, so confirm the convention against an independent source before writing text. The same article gives a practical cue for the guidance: a station you can hear may not hear you because it is listening on another frequency, or because of antenna or noise differences at its end.
  - **Terms, FT8 Fox and Hound:** in WSJT-X, one DXpedition station (the Fox) sends in the 300–900 Hz audio passband, 60 Hz apart, and answers up to five Hounds in one transmission. Hounds call above 1000 Hz, and Hound mode forces the transmit frequency above 1000 Hz (HamPost, "Fox and Hound Mode: FT8 DXpedition Operating Explained"). So in FT8 the callers' offset is audio, not an "UP n" split.
  - **Decide:** the signs that another station may be using split or Fox and Hound (for example a Fox sending low in the passband and answering several callers at once, or on CW and RTTY a DX station sending "UP" after a contact), matched by keyword in the same way as the existing topics.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Operating Aids, Now (Chasing). Proposes a warning in the Now block when the spot shows it, and the topic's text among the suggestions.
- [x] Add band plan details: frequencies used for different digital modes, DX calling frequencies, etc.
  - **Today:** no band plan data exists in the code. A logging-software manual (N1MM Logger+, `n1mmwp.hamdocs.com/manual-operating/digital-modes/`) lists PSK31 calling frequencies by band, for example 3580 kHz on 80 m, 7035 kHz on 40 m and 14070 kHz on 20 m, and says they start from the IARU band plan. It lists no FT8 frequencies, so treat it as a cross-check, not a source.
  - **Build:** store the table as data in `src/core`, beside the existing reference tables.
  - **Decide:** the source and its date (the IARU and ARRL band plans), and the IARU region. Plans differ between Regions 1, 2 and 3, so the region must come from the station's DXCC entity or from a setting.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Operating Aids, Reference. Proposes showing the plan for the band in the form while no contact is in hand.
  - **Decided 2026-12-15 (the owner, approving the elmer2 sheet as built):** the IARU's own plans, one for each Region
    (Region 1, 16 October 2020; Region 2, September 2020; Region 3, 6 November 2024), 160 to 10 metres; the Region from the
    entity of your callsign. The ARRL's own plan is not included.
  - **Done 2026-12-15** (in the windowing spike, the Proof; base73): Reference shows the plan for the band in the QSO panel
    with no call in hand (or, in a tall panel, with Show the Reference During a Contact): each segment with its use, the
    centres of activity in a tall panel, and a line saying that the licence's limits come first, its tooltip naming the
    source. FT8 and WSPR frequencies show for Region 3 alone, the only plan that prints them. Left out, not filled from
    memory: bands outside 160 to 10 metres, "contest preferred" notes and the other omissions listed in
    `src/core/adif_reference.cpp`. Before anything more specific is said about US limits, check 47 CFR 97.301 and 97.305.
- [ ] Add a chat-bot-style virtual Elmer that can be configured to personal taste (e.g., Q-code reference only, or coached mode).
  - **Today:** no chat, language-model or network code for this exists. The aids are rule-based.
  - **Constraint:** the app sends nothing to third parties without the user's explicit choice. Offline Mode and Slow Network Connection must stop any request, as `src/plugin/Network.mm` does. QSO data is personal (callsigns, names, locations).
  - **Decide:** the first version. Option A is an offline, rule-based guide over the existing topics and a Q-code table, with no network. Option B is a language-model provider, opt-in, with a stated data policy. Option A is the safer start. Define "Q-code reference only" and "coached mode" as concrete behaviours.
  - **Design:** not designed in docs/PANEL_PRESENTATIONS.md; the panel's tall form (over 320 points) is where it would live.
- [x] Arrange the aids as blocks in a fixed order (Now, Send next, Before, You might, Reference), each sized by the panel's height. *(Added 2026-11-18.)*
  - **Today:** one list: the style's facts, your QSOs before, the scripts, then the suggestions, as a List, Cards or a Status Display. A short frame shows the top of the list and cuts off the rest.
  - **Build:** each block states what it shows under 120 points, from 120 to 320, and over 320. An activation's progress is a count and a bar in Now. For Everyday, Before leads.
  - **Decide:** whether the contest's Now block also shows QSOs per band (the Contest window lists them today).
  - **Design:** docs/PANEL_PRESENTATIONS.md, Operating Aids, Design.
  - **Decided 2026-12-15 (the owner, on the elmer2 sheet, questions 2 and 8 as built):** the contest's Now block lists no QSOs
    per band (the Contest window does); the panel may go as low as 90 points (it was 160 in the console and 140 in its own
    window), so the form for under 120 points can be reached.
  - **Done 2026-12-15** (in the windowing spike, the Proof; base73): `aids::plan` (`src/core/adif_aids.cpp`) says which
    blocks show and how much of each, under 120 points, from 120 to 320 and over 320, the same at every text size;
    `ADIFAidsPanel` (`src/plugin/Panels/Qso/AidsPanel.mm`) gives it the panel's visible height. Built otherwise: see
    docs/PANEL_PRESENTATIONS.md, Operating Aids, Built.
- [ ] Show the exchange as steps, the next one open and the others a line each. *(Added 2026-11-18.)*
  - **Today:** scripts come in two phases, before a contact and during one (USER_GUIDE, Scripts). Within a phase every script shows in full.
  - **Decide:** whether copying a script moves to the next step by itself.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Operating Aids, Send next.
  - **Decided 2026-12-15 (the owner, on the elmer2 sheet, questions 1 and 7 as built):** copying moves on to the next step,
    and a click on any step opens it again; Portable's scripts during a contact are in the order they are sent (the report
    and state, park to park, the thanks and the next, then Your station and Your weather).
  - **Done 2026-12-15** (in the windowing spike, the Proof; base73): `scripts::Steps` (`src/core/adif_scripts.cpp`) keeps the
    open step and those copied; another call, style or mode starts again from the first. Tested in `tests/adif_tests.cpp`
    (`testScriptSteps`) and the harness's OperatingAidsPanel.

### Sync Activity Panel

Added 2026-11-18 with docs/PANEL_PRESENTATIONS.md. The panel is `src/plugin/Panels/SyncActivity/SyncActivity.mm`.

- [ ] Fold the set-up rows to one line while it is listening.
  - **Today:** five option rows (Add QSOs to, Listens to, Show, Sync, Start when Nextpad++ starts), a headline and a status line sit above the table: about 200 points before the first row.
  - **Build:** Add QSOs to, Listens to and Start when Nextpad++ starts become one line that opens to rows; folded whenever it is listening and nothing needs attention.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Sync Activity, part 5.
- [ ] Show each QSO's result as a mark and a word, and fewer columns in a narrow frame.
  - **Today:** eight columns about 830 points wide; Result is a sentence ("Added as record 8 (in the file)"), coloured.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Sync Activity, part 3 and Columns by width.
- [ ] Follow arrivals: each QSO that arrives becomes the contact in hand.
  - **Today:** QSO Details, the Static Map and Operating Aids follow the QSO panel, which is not used when another program logs the contact.
  - **Decide:** on or off at first.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Sync Activity, Follow arrivals; Rules, 1.
  - **Decided 2026-11-18:** kept in the design. On or off at first is still to decide.

### Clocks Panel

Added 2026-11-18 with docs/PANEL_PRESENTATIONS.md. The panel is `src/plugin/Panels/Clocks/Clocks.mm`.

- [ ] Fit the clocks to one row in a short frame.
  - **Today:** the clocks share the panel's width, as many to a row as fit, each row as tall as its tallest clock (USER_GUIDE, Clocks). In a frame too short for its rows the lower ones are out of sight.
  - **Build:** in a frame with room for one row: the date goes, then the label shortens, then the clocks that do not fit go, the last added first. UTC stays first. Under about 60 points, one line of text.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Clocks, Fit one row.
- [ ] More kinds of tile: the contact's local time, the sun at your station, a QSO timer.
  - **Today:** a tile is a clock for UTC, local time or a chosen time zone. The contact's local time is a fact in QSO Details; the sun at your station is in the Map's Situation card; Operating Aids reminds you to identify every ten minutes.
  - **Decide:** which of the three to build.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Clocks, More kinds of tile.
  - **Decided 2026-11-18:** all three are kept.

### Operating View Layouts

Added 2026-11-18 with docs/LAYOUT_STENCILS_PLAN.md, which holds the design and the decisions. They wait for the windowing spike's H8.

- [ ] Stencils, slots and layouts in the layout model, and the 13 presets as eight layouts.
  - **Today:** 13 presets as whole split trees, sized by shares (`src/core/adif_layout.cpp`); nine name their panels by position (gap G14).
  - **Decided 2026-11-18:** three stencils (Two-column, Three-column, Compact) and eight ready-made layouts; the existing presets are replaced or updated.
  - **Build:** phase S1 of the plan. Core only; nothing on screen changes.
  - **Design:** docs/LAYOUT_STENCILS_PLAN.md, The model, The stencils, The eight layouts, In the code.
- [ ] The console driven by a layout: rails that hold their width, opening, closing and dragging by slot.
  - **Today:** a new panel goes to the end of the console's top row; a drag can split any frame; sizes are shares.
  - **Decided 2026-11-18:** the entry rail 480 points and the context rail 380; free splitting behind a Free Arrangement switch, off by default.
  - **Build:** phases S2 and S3 of the plan.
  - **Design:** docs/LAYOUT_STENCILS_PLAN.md, Snapping.
- [ ] The console's own toolbar: the layout menu, a button for each panel, Flip Sides.
  - **Today:** the console has a title bar only. The panel buttons are in the Interactive Map's toolbar, so a layout without the Map has none.
  - **Decided 2026-11-18:** yes.
  - **Constraint:** it is the windowing document's decision 7 (`NSToolbar`, three groups) for the console window; build them as one.
  - **Design:** docs/LAYOUT_STENCILS_PLAN.md, Window, frames and toolbar; Choosing and making layouts.
- [ ] Choosing and making layouts: stencil pictures in the menu, Change Stencil, New Layout..., a Layout row in Start Activation.
  - **Today:** Layout Options lists the presets by name; Save Layout As... keeps the console as it is; Start Activation always opens the activation layout.
  - **Build:** phase S4 of the plan.
  - **Decide:** whether the off-grid layout is chosen by itself when Offline Mode is on (the plan proposes yes).
  - **Design:** docs/LAYOUT_STENCILS_PLAN.md, Choosing and making layouts.
- [ ] A layout can keep a panel in a window of its own, with the window's place.
  - **Today:** a panel's own window opens where it was left in the layout in force (since 2026-12-13, in the windowing spike), but a layout doesn't yet open it: `Arrangement::windows`, the panels shown in windows of their own, is modelled and tested but never filled.
  - **Design:** docs/LAYOUT_STENCILS_PLAN.md, Outside the console.

### Across Panels

Added 2026-11-18 with docs/PANEL_PRESENTATIONS.md (Rules for every panel) and docs/LAYOUT_STENCILS_PLAN.md.

- [ ] One contact in hand: every panel in the console shows the same station.
  - **Today:** QSO Details, the Static Map and Operating Aids follow the call in the QSO panel. The Map's selected panel follows what was clicked on the map. Whether choosing a row in the Spots panel or the Log Table changes any other panel is to confirm; Use in New QSO copies a spot into the QSO panel.
  - **Build:** one "contact in hand" that the panels observe: the QSO panel's call while there is one, otherwise the last choice (a spot, a marker, a log row). Each frame's header names the source. `currentqso` (`src/plugin/Services/CurrentQso.h`) already hands the QSO being logged to the Static Map and QSO Details; it carries no selection, and the Interactive Map does not read it.
  - **Decided 2026-11-18:** the call typed in the QSO panel takes precedence over a choice on the Map; QSO Details shows it, and the Interactive Map marks it (see Interactive Map Panel).
  - **Decided 2026-11-18:** the Map's selection populates QSO Details (see QSO Details Panel), which settles how this meets the Interactive Map item on the cards.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Rules, 1.
- [ ] State in each frame's header: the one fact worth knowing without reading the panel.
  - **Today:** a frame's header shows the panel's name and the rest of its window's title, such as the log's name (`showItems:front:title:` in `src/plugin/Windowing/Console.mm`). The activation's count is the QSO panel's own top line.
  - **Build:** each panel gives a short state for its header ("8 of 10", "3 spots, 1 min ago", "the call in QSO").
  - **Design:** docs/PANEL_PRESENTATIONS.md, Rules, 6.
- [ ] Each panel reports its ideal size and presents itself by the height it has.
  - **Today:** `panels::Spec` (`src/plugin/Windowing/Panels.h`) has a least size only, below which a frame is not allowed to go. A panel in a short frame shows the top of its content.
  - **Build:** an ideal size beside the least one (the architecture's target `PanelSpec` lists both), the QSO form's height reported as its fields change, and each panel's own order of what it gives up.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Rules, 4 and 5; docs/LAYOUT_STENCILS_PLAN.md, What the stencils depend on.
- [ ] Every panel has a stated empty state and a stated failing state. *(Added 2026-11-18.)*
  - **Today:** each panel words its own, or shows nothing.
  - **Build:** one line saying what the panel is waiting for, with one action; a failure names its source and the age of what still shows. No alerts.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Empty and failing states.
- [ ] Check every presentation in Light, Night Mode and Increase Contrast, and in the five languages. *(Added 2026-11-18.)*
  - **Today:** `lang_layout` checks the windows for clipped or overlapping text in five languages; appearance snapshots cover the dark appearance (docs/WINDOWING_ARCHITECTURE.md, gap G16).
  - **Constraint:** Night Mode uses red shades only, so no verdict or mark may be told by hue alone.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Appearances and languages.
- [ ] The QSO panel called by its name in every window. *(Added 2026-12-19.)*
  - **Today:** shown to the user today: the panel New QSO became the QSO panel, but about 55 window texts still name it New
    QSO: Settings' Applications ("New QSO follows the radio"), Your Station, Profiles, Spot Sources and Accounts pages, the
    Map's selected panel, the Spots panel ("Use in New QSO"), Operating Aids, QSO Fields ("In the New QSO window", "Add
    to New QSO"), the Static Map, Start Activation, Sync, and the operating layouts' descriptions (`adif_layout.cpp`). The
    command **New QSO...** keeps its title (command titles never change); these texts name the panel. Layout
    Options' **Reset Tool Windows** and its tip use the retired "tool window" (the windows are task windows).
  - **Build:** reword each with its translations, then the guide and the README where they quote them. The full list is in
    the spike's trail (`review/r6-b-report.md`).
- [ ] Texts that say what the code doesn't do. *(Added 2026-12-19, from the guide's check.)*
  - **Today:** shown to the user today: VoiceOver's "Close this frame" (`ConsoleFrame.mm`), where with tabs it closes the
    panel in front; Start Activation's "Upload… sends the QSOs to QRZ.com, LoTW, Club Log or eQSL" (no such command, and
    more services); Sync Activity's "it never sends anything" beside Send Now; Settings' General page saying title bars
    aren't tinted (Night Mode tints them), that Offline Mode refuses everything online (rigctld stays up) and that shown
    windows change language only after a restart (titles and frames change at once); QSO Fields' tip leaving out
    PROP_MODE, SAT_NAME, SAT_MODE and CONTEST_ID; `catalog.json`'s "QSL Sync's Upload to …" (the retired name).
  - **Build:** reword each with its translations. Offline Mode's wording waits for the owner's answer on rigctld.
- [ ] One name for each window and its command. *(Added 2026-12-19, from the guide's check.)*
  - **Today:** the command **Sort & Organize...** and its window Sort and Organize; **Shift QSO Times...** and Time
    Shift; the Map's toolbar item Search and its command Find on Map.
  - **Decide:** which name each takes. Command titles stay as they are, so the windows and items follow them.
- [ ] Every text in the five languages. *(Added 2026-12-19.)*
  - **Today:** each language table has 3,493 of the 4,265 texts in the sources (81%); the other 772 show in English. Most
    are texts added since the tables were drafted in October 2026. All of them were drafted by Claude and wait for a native
    speaker's review.
  - **Build:** `tools/extract_strings.py --missing <language>` lists each table's missing texts as JSON to fill in; then a
    native speaker reads each table.

### Interactive Map Panel

- [ ] Make the legend configurable and treat it as another layer.
  - **Today:** Map Appearance → On the map sets the legend's position (off, or one of four corners) and layout (a column, or across the map). It can be dragged to another corner, and clicking an entry hides or shows that kind of spot or program (`drawLegend` in `src/plugin/MapView.mm`).
  - **Build:** the legend becomes an entry in the Layers card, with its on or off state kept with the other layers and Quick Views.
  - **Decide:** whether the legend's settings move from Map Appearance into the layer.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Interactive Map, Overlays. Proposes that its settings move from Map Appearance into the layer.
- [ ] Move the cards from the right-side expanding window (Selected, Details, Situation, Band Conditions, Recent Spots) into map overlays that can be turned on/off and configured.
  - **Correction:** the right side has three cards: Selected (with Details inside it, closed at first), Situation (with Band conditions and Recent spots inside it, in Live) and Awards (in History). Band conditions and Recent spots are not cards of their own.
  - **Constraint:** the map keeps at least 240 points of height (`src/plugin/Map.mm`, the map view's constraints).
  - **Decide:** whether Awards is included; how overlays are sized and placed; and whether they replace the selected panel or sit beside it. Selected and Situation are the largest parts of the change.
  - **Decided 2026-11-18:** the Selected card, with its Details, does not become an overlay: its details are populated in QSO Details (see QSO Details Panel). The map's other information (Situation with its Band conditions and Recent spots, and the legend) becomes overlays, turned on and off and configured as the overlay items in this section say. With Selected and Situation both gone from the right side, the selected panel goes. Still open: Awards; how overlays are sized and placed.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Interactive Map, Overlays. Proposes an overlay each for Wanted now, Band conditions, Recent spots, The log at a glance and The sun at your station; each 240 to 280 wide, foldable to its title, in one of eight places.
- [ ] Move the search bar to the top center of the map.
  - **Today:** the search field ("Find a call, grid, DXCC entity or park", ⌘F) is in the header on the right, beside the QSL status, the solar tile, the bell, Map Appearance, Save, Settings and Help (`src/plugin/Map.mm`, the header build).
  - **Decide:** whether it becomes an overlay on the map's top edge or a centred item in the header. An overlay must not cover the zoom buttons at the top left or a legend set to the top right.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Interactive Map, Overlays (Search). Proposes an overlay on the map's top edge, clear of the zoom bar and the legend.
- [ ] Move the QSL sync status to the Sync panel.
  - **Today:** the header button "QSL synced {date}" (or "QSL: never synced") opens QSL Sync (`mw.synced` in `src/plugin/Map.mm`). The Sync Activity panel is registered as `kActivity` in `src/plugin/Panels.mm`.
  - **Decide:** whether the header keeps a link to the Sync panel or drops the button.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Sync Activity, part 2. Proposes that the Map's header drops the button.
- [ ] Blend the top toolbar vertical dividers, which are too bright white, with the UI/UX design.
  - **Today:** the dividers between groups in the Map's second toolbar are drawn in `NSColor.separatorColor` at 90% opacity (`ADIFFlowView` in `src/plugin/Map.mm`). `src/plugin/Theme.h` has no separator token.
  - **Build:** use a theme token, so the dividers match the other surfaces in light, dark, Night (red) and Increase Contrast. The architecture doc lists separators under Surfaces.
- [ ] Move the buttons to the right of the filter dropdowns up to the very top toolbar.
  - **Today:** Save View..., Copy Map and Focus Map are the last group of the Map's second toolbar, after the filter dropdowns (`map.toolbar` in `src/plugin/Map.mm`).
  - **Decide:** the header is already crowded. Set the order in which header items give way when the window is narrow.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Interactive Map, The bars. Proposes the top row's trailing group; as the frame narrows they give way in the order Copy Map, Save View, Focus Map.
- [ ] Split the legend into layers that can be dragged and dropped to different locations on the map.
  - **Today:** one legend box that moves as a whole to one of five positions (`_legendFrame` and `_legendDragging` in `src/plugin/MapView.mm`).
  - **Decide:** the pieces (for example spot kinds, bands, modes, programs and markers), where each may be placed, and how positions are saved. Depends on the legend-as-layer item above.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Interactive Map, Overlays (Legend, Where). Proposes four pieces (Spots, Markers, Colour, Sun) and eight places.
- [ ] Add quick zoom buttons for 1x, 2.5x, and 4x to the top-left zoom nav bar.
  - **Today:** the nav bar has zoom in, a zoom readout, zoom out, a rule, then Home, Fit Log and World (`navStack` in `src/plugin/Map.mm`). The zoom is continuous, up to 1,024× (`src/plugin/MapView.h`). Start Logging opens at 2.5× about Home.
  - **Decide:** what 1× means. A comment at `webZoom` in `src/plugin/MapView.mm` says the whole world shows at 1×; confirm that matches World. Decide whether the buttons zoom about the centre or about Home.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Interactive Map, Overlays (Zoom). Proposes 1× as World, zooming about the map's centre.
- [ ] Add a star sky background when the full Earth is in view.
  - **Today:** no star field exists. The background is the palette's sea colour.
  - **Constraint:** Night (red) uses only red shades, with no green or blue (USER_GUIDE, Colours), so any stars there must be red or left off. The Light palette is for printing and should stay plain.
  - **Decide:** when "the full Earth is in view" starts (the globe, or World zoom), the density of stars, and whether Export PNG includes them.
- [ ] Add a map overlay for network connection speed (e.g., spots/min).
  - **Correction:** Show the spot rate already exists (Map Appearance → Spots, `mapSpotRate`). It shows spots per minute and the five-minute average in the top right corner. Connection speed is not measured anywhere. Slow Network Connection is only a user setting (`src/plugin/Network.mm`).
  - **Decide:** either (a) make the spot rate a layer overlay that can be turned on and off, or (b) measure the feeds (for example bytes per second, or the age of the last message per feed). Option (a) is the smaller change; option (b) needs a definition of "speed".
  - **Design:** docs/PANEL_PRESENTATIONS.md, Interactive Map, Overlays (Spot rate). Proposes option (a).
- [ ] Add a map overlay for propagation and band conditions.
  - **Today:** Sun and propagation layers (Aurora, NCDXF beacons, the spot heat map), the space weather tile in the header, and the Band conditions card (from spots, in Live). The map shows no per-band status.
  - **Decide:** after the Band Conditions and Propagation panels define their status and data, which status the map draws (per band, per region, or per path).
  - **Design:** docs/PANEL_PRESENTATIONS.md, Interactive Map, Overlays (Band conditions). Proposes the spots' band conditions as an overlay now; a drawn status waits for the two new panels.
- [ ] Add an overlay option to hide the top two toolbars, leaving only the dropdown filters, to maximize the world map.
  - **Today:** Focus Map hides the sidebar, list and selected panel, but not the toolbars. The filter dropdowns form one group of the second toolbar (band, mode, dates, confirmed, DXCC, POTA, spot age, spot source, continent and More Filters).
  - **Decide:** "top two toolbars" means the header and the second toolbar. Set how the user brings them back: a shortcut and a Panels menu item must remain, since the toolbars hold the controls.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Interactive Map, The bars (Focus Map). Proposes a key, the Panels menu and the frame's ⋯ menu to bring them back.
- [ ] Add a VOACAP overlay offering MUF, LUF, and other info.
  - **Today:** none. The same constraints as the Propagation panel apply: no automated access to voacap.com, so a local engine is needed.
  - **Note:** a VOACAP result depends on the path, the hour and the month. The overlay needs a stated transmit point (home by default), a time (now, or a chosen UTC hour), and a grid resolution. It must not compute every square on every pan.
  - **Decide:** the engine and its licence (shared with the Propagation panel), the grid resolution, and the default (off).
- [x] Mark the contact in the QSO panel on the map, without zooming in to it. *(Added 2026-11-18.)*
  - **Today:** the Interactive Map shows no marker for the call being typed. It does not read `currentqso` (`src/plugin/Services/CurrentQso.h`), which hands that QSO to the Static Map and QSO Details. The Static Map places the contact by the QSO panel's GRIDSQUARE (or LAT and LON), else the lookup's grid, else its spot, else its country, roughly (USER_GUIDE, The Static Map).
  - **Decided 2026-11-18:** when a call is typed in the QSO panel, the map shows a marker for the contact. The map does not zoom in to the contact: it is shown on the fuller view, 1× to 2.5×.
  - **Decided 2026-11-18:** the marker goes where the QSO's details put the contact as they are filled in: when a grid square, a POTA park or another location is given, that is where the marker is shown.
  - **Decided 2026-11-18:** when the contact is outside the view, the map jumps to where the contact can be seen, at the same zoom. It moves; it does not zoom in or out.
  - **Constraint:** choosing a workflow or a Quick View never moves the map or changes its zoom (USER_GUIDE, The contact you are logging), and Start Logging opens the map at 2.5× about Home. Whatever this item does to the view must not be mistaken for one of them doing it.
  - **Build:** the Map observes `ADIFCurrentQsoChangedNotification` and draws one marker of its own kind for the contact in hand, with a legend entry. The marker moves as better places arrive. Proposed order, best first: LAT and LON; GRIDSQUARE; the park or summit in POTA_REF, SIG_INFO, WWFF_REF or SOTA_REF (from the park list); the lookup's grid; its spot; its country, roughly. The Static Map should use the same order, so the two never disagree; today its order has no step for a park typed by hand. The move is a change of the map's centre only; it waits for the place to settle (the lookup's answer, a grid typed in full) so the map does not jump on every keystroke.
  - **Decide:** how far the map moves: the least that brings the contact into view with a margin (proposed), or centred on the contact; and that it stays still when the contact is already in view (proposed). Whether a line from your station is drawn. The order above, where a park outranks a callbook's grid (an activator is at the park, not at home). How a contact placed only by its country is shown as approximate. What happens to the marker after Log QSO.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Interactive Map, The contact in hand, on the map; Rules, 1.
  - **Decided 2026-12-15 (the owner, on the preview's sheet: all four as built):** the map moves the least that brings
    the contact into view, a little inside the edge, not to the middle; no line from your station (the Static Map shows
    the way, and pointing at the marker gives the distance and bearing); a park typed outranks the callbook's address;
    the marker has its own row in the Layers card, **New QSO** under Places, on at first.
  - **Done 2026-12-15** (in the windowing spike, the Proof; base73): the contact in the QSO panel is marked on the
    Interactive Map until it is logged, a ring with its call, dashed and empty with "about" when only its country is
    known; once it settles (its lookup answered, or a field left) the map moves to it at the same zoom when it is out of
    view, the globe by turning, with no animation, and never during a drag or for a key, a style, a workflow or a Quick
    View. The order above is `adif::contactPlace` (`src/core/adif_place.h`), with the callbook's LAT and LON before its
    grid, and the Static Map uses it too. After Log QSO the marker goes and the log's own marks show the QSO (USER_GUIDE,
    The contact you are logging). The owner's check by hand is pending (`mapqso-report.md`, "For the owner to try by
    hand").
- [ ] One row of bars when the Map is in a console frame. *(Added 2026-11-18.)*
  - **Today:** the header, the toolbar and the filters are built for a wide window and wrap in a narrow one: in a console frame 800 points wide they take about 230 points (docs/images/operating-console.png).
  - **Build:** in a frame, one row: the styles and workflows, a Filters button with the tags of those in force, and a menu for the rest. The panel buttons move to the console's own bar (docs/LAYOUT_STENCILS_PLAN.md).
  - **Constraint:** the windowing document's G9 and decision 7 (`NSToolbar`, three groups) cover the same bars; build them together.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Interactive Map, The bars.
- [ ] One behaviour for every overlay on the map. *(Added 2026-11-18.)*
  - **Today:** the zoom bar, the legend, the scale and the spot rate are each drawn and placed in their own way (`src/plugin/Panels/Map/`).
  - **Build:** each overlay is a row under "On the map" in the Layers card; dragged by its title to one of eight places; foldable to its title; together covering no more than a third of the map.
  - **Decide:** whether positions are kept for each workflow or for the Map as a whole.
  - **Design:** docs/PANEL_PRESENTATIONS.md, Interactive Map, Overlays.

### Code health and speed

Found by the windowing spike's code review (December 2026) and left for after it: none changes what the user sees
today unless it says so. The review's full text for each is in the spike's trail, under the ID in brackets. Sizes are
the review's: S (a day or less), M (a few days), L (a week or more).

#### Windowing and controls

- [ ] **One signpost kit.** *(W25, S.)*
  - **Today:** `Foundation/Signposts.h` and the Map's `Panels/Map/MapSignposts.h` each have their own hook type, global
    and test entry point.
  - **Build:** one kit in Foundation; the Map's macros become thin names over it.
- [ ] **One way to place a wrapping row.** *(W26, M.)*
  - **Today:** `UI/WrapRow.mm` keeps three placings (own widths, fitted, pinned), each with its own rounding, so that no
    view moves by a point.
  - **Build:** one rounding and one height rule, with the appearance snapshots taken again.
- [ ] **One set of control makers.** *(W19, M.)*
  - **Today:** `UI/Controls.h` has `ADIFLabel`, `ADIFOnAction`, `ADIFPopup` and the like (about 400 uses) beside the
    `ui::` makers (about 100) that docs/WINDOWING_ARCHITECTURE.md section 10.5 names.
  - **Build:** the `ui::` makers everywhere, by script, and the others retired in `tools/check_layers.py`.
- [ ] **The QSO panel's clock on the shared tick.** *(From W15, S.)*
  - **Today:** the Clocks panel and the console's clock tick together on `ui::onTheSecond`; the QSO panel's timer is its
    own.
  - **Build:** the QSO panel's timer on `ui::onTheSecond`.
- [ ] **The Map in full screen, moved into the console, leaves full screen first.** *(W6, S.)*
  - **Today:** moving the Map's window into the console orders it out while it is in full screen. What AppKit then does
    (an empty space, or the window back in full screen later) needs a trial by hand; the harness cannot enter full screen
    without taking over the screen.
  - **Build:** after the trial, if it shows a fault: leave full screen first, and adopt the window on did-exit.
- [ ] **Covered clocks stop too.** *(From P21, S.)*
  - **Today:** closing Clocks stops its timers. A clock covered by another window still ticks.
  - **Decide:** whether covered clocks should stop (occlusion). If so, the containment checks need another way to see
    the clocks tick, as occlusion depends on the screen.

#### Interactive Map

- [ ] **A layer's boxes said once.** *(M11, M.)*
  - **Today:** `LayerBoxes` in `Panels/Map/MapLayerTable.h` and the entry's setting pointers (null where there is no
    box) say the same thing, and the code relies on them agreeing; the dereferences are guarded.
  - **Build:** the row's boxes taken from which settings are set, plus two flags in the entry (All is Show; kept by no
    view, workflow or style).
- [ ] **A legend row brings the block that draws its picture.** *(M12, M.)*
  - **Today:** each legend picture is a case of `LegendMark`, drawn in one long branch in `Panels/Map/MapView.mm`.
  - **Build:** each legend row carries its own drawing block.
- [ ] **The benchmark reads the layer list rather than copying it.** *(M13, S.)*
  - **Today:** `tests/harness/MapBenchmark.mm` and `tools/map_benchmark_summary.py` copy the layer names. (The copies in
    `InteractiveMap/Layers.mm` and `Picture.mm` pin stored keys and view ids on purpose, and stay.)
  - **Build:** the benchmark reads the `map.layer.*` subviews at run time, and the summary reads the names from the TSV.
- [ ] **Each part of the Map fills its own menus, and fields one file reads move into it.** *(M17, M.)*
  - **Today:** the list's row delegate fills seven other parts' menus, which is why the list must be made first; the
    toolbar and `MapCommands` each fill menus their own way; 68 of the `mw` fields in `MapInternal.h` are read by one file.
  - **Build:** each part sets its own menu's delegate, and the single-file fields move into file-local structs, together.
- [ ] **Measure the layers the benchmark leaves out.** *(M18, S.)*
  - **Today:** day and night, the grey line, the aurora, heat and beacons are not in the benchmark's heavy set. Live
    measures up to 800 city names again at each change, with a clash test against every name placed; Sky is drawn again
    on every spots change even with heat off.
  - **Build:** add these layers to the benchmark. If they show up: keep the measured name sizes, keyed by text scale and
    Map Detail, and let Sky redraw for spots only while heat is on.
- [ ] **The Map's list and selected panel work out only what changed.** *(M19, S.)*
  - **Today:** the tab counts build every row to count them; the list's search refills at once; the Situation part
    walks the whole log at each spots update and each minute.
  - **Build:** count without building the rows, send the search through `queueViewList`, and split the Situation's log
    part from its spots part.
- [ ] **One cache of each country's land.** *(From P22, M.)*
  - **Today:** the Static Map and the Interactive Map each keep their own cache of each country's rings.
  - **Build:** one `entityLand()` in `Services/Country`, used by both.
- [ ] **The Map's toolbar made sooner on first open.** *(From M8, S.)*
  - **Today:** about 150 ms of the Map's first open (144 to 181 ms measured) is AppKit setting the toolbar on a window
    whose content is already filled; making the nine items takes under 10 ms.
  - **Build:** set the toolbar before the content is filled, or after the window shows, whichever measures better.
- [ ] **Retire the closed-sections setting.** *(From M4, S.)*
  - **Today:** `mapSectionsOpen` still names two of the sidebar's old cards, which no longer exist; taking the names
    out leaves the key unread, which `tools/check_layers.py` refuses.
  - **Build:** mark the key retired in `adif_settings.h`, as other retired keys are, and drop the names.
- [ ] **The Map's small faults.** *(R5e, S.)*
  - **Today:** `refresh()` in `Panels/Map/Map.mm` swallows any exception (`catch (...) {}`); `drawBeacons` in
    `Panels/Map/MapPropagation.mm` sizes the sending beacon's call at a fixed `10 * textScale`, not the Footnote size the
    other labels use (shown to the user today); `drawCities` can place 801 names, not 800; `countiesAfterCities` is set
    twice; `styleChangesPopover` is never read.
  - **Build:** catch only what `refresh()` expects, and say it; the beacon's call at the Footnote size; the bound exact;
    the leftovers removed.
- [ ] **The Map's tooltips name the right place.** *(R5e, S.)*
  - **Today:** shown to the user today: "the header's QSL synced" (it is in the status bar); the place filters' "in the
    toolbar" (the filter bar); "in the list beside it" in `Panels/Map/MapHeader.mm` and `ParkFilter.mm` (the list is
    under the map). The selected panel's "Hide
    this panel" isn't checked against the panel. From the guide's check: "the button at the right of the header"
    (`SelectedPanel.mm`; it is in the toolbar); tips and VoiceOver names that speak of Show or Overlay boxes, which are
    Worked, All and Labels (`MapLayerTable.h`, which also leaves out ClubsOTA; `SpotsSection.mm`, `Spots.mm`,
    `MapList.mm`, `SelectedPanel.mm`, `MapDisplayPage.mm`; `MapSidebar.mm` says "Overlay" for All); "Only spots of", no
    longer a control (`SpotsSection.mm`); "Set Home View" for the item Set Home View to This (`MapFloatingControls.mm`);
    "honor" (`SelectedPanel.mm`).
  - **Build:** reword them, with their translations.

#### Settings and services

- [ ] **Back Up and Restore without stopping the main thread.** *(S16, M.)*
  - **Today:** `Services/LocalDB.mm` runs the copy on the database queue while the main thread waits for it (a
    `dispatch_sync`), for Back Up, Restore and the daily backup. With Record spots on and a long keep time the file can
    grow large.
  - **Build:** run them asynchronously on the database queue with a completion on the main queue; the page shows
    "Backing up…".
- [ ] **Each reference-data service tells its own updates.** *(S19, S.)*
  - **Today:** the Reference Data page posts the IOTA and POTA notices itself; the services post nothing; a new country
    file and LoTW users' weekly refresh tell nothing.
  - **Build:** each service posts its own notice when an update succeeds, and the page stops posting.
- [ ] **Queuing a captured QSO without reading the whole log.** *(S20, S.)*
  - **Today:** while the target log is open in another tab, or none is chosen, `enqueue` in `Services/Capture.mm` parses
    the whole log from disk on the main thread for each captured batch, to find duplicates.
  - **Build:** cache the file's QSO keys by its modification time and size.
- [ ] **Say it when Capture cannot keep held QSOs at quit.** *(Found while fixing T6, S.)*
  - **Today:** at quit, `stopAll(true)` saves the waiting QSOs with `saveQueue`; if that write fails they are lost with no
    word. Every other path says so.
  - **Decide:** how to tell the user while Nextpad++ quits (a log line, or a note shown at the next start).
- [ ] **Add in the Spot Configuration panel.** *(S22, S.)*
  - **Today:** with Spot Configuration open as a panel, its cards move into the panel but the heading with Add stays in
    Settings.
  - **Build:** the panel shows the heading's control too, or has its own Add.
- [ ] **Test Sign-In tests only what was typed.** *(S23, S.)*
  - **Today:** while a test runs, the typed, unsaved credential stands in for every use of that account (a New QSO
    lookup, a Sync send).
  - **Build:** pass the typed credential to the provider's test directly, and drop the stand-in.
- [ ] **Test Sign-In's two odd answers.** *(Found while fixing S17, S.)*
  - **Today:** testing a new DxQSO vendor token says "Add the DxQSO vendor token first". Testing a switched-off first
    account passes only if another account of that integration is on; otherwise it says "Nothing saved yet."
  - **Build:** both test the account the card shows.
- [ ] **One way to open an account's card.** *(Found while fixing S17, S.)*
  - **Today:** `openSettings(source)` and `openAccount(id)` both open one.
  - **Build:** one, by catalog id.
- [ ] **Worked Before's index behind an accessor.** *(From S18, S.)*
  - **Today:** `Tools/WorkedBefore.mm` reads the index's status fields directly, so the index cannot be file-private.
  - **Build:** a status accessor, then the index private to its file.
- [ ] **Each service's daily limit.** *(R5a, S.)*
  - **Today:** `src/core/adif_sync.h` holds each service's `perDay` (Club Log 1,000 a day, WRL 5,000), but Sync's bucket
    counts only the shorter limits. Sync's batches make the daily ones hard to reach.
  - **Decide:** whether Sync counts each service's sends per UTC day and holds the rest to the next, said in Sync
    Activity.
- [ ] **POTA's locations filter without POTA's park list.** *(R5a, S.)* Shown to the user today.
  - **Today:** with the filter on, `placeMatches` in `adif_world.cpp` passes a QSO only through POTA's park list. Without
    the list, or for a park missing from it, no QSO passes, even one whose log wrote "US-1234@US-WI".
  - **Build:** read the location the log wrote when the list doesn't know the park.
- [ ] **The local logbook's ADIF version.** *(R5a, S.)*
  - **Today:** `exportAdif` in `adif_db.cpp` writes ADIF_VER 3.1.7 by hand; the core checks ADIF 3.1.8.
  - **Build:** write the version the core checks, from one constant.
- [ ] **Logbook errors with the database closed.** *(R5a, S.)* Shown to the user today.
  - **Today:** `createLogbook` and `renameLogbook` say "a logbook needs a name" when the database is closed.
  - **Build:** say that the database is closed.
- [ ] **Spothole's status names the interval in use.** *(R5c, S.)* Shown to the user today.
  - **Today:** `Services/Spots.mm` says "(every 2 minutes)" also when a slow connection asks every 5.
  - **Build:** the interval in use.
- [ ] **Park outlines' download checks its last step.** *(R5c, S.)* Shown to the user today.
  - **Today:** `finish()` in `Services/ParkOutlines.mm` doesn't check `std::rename`, so a failed rename reports success
    and leaves a `.part` file.
  - **Build:** check it and say the failure.
- [ ] **Messages shown in English in every language.** *(R5a, R5c, S.)* Shown to the user today.
  - **Today:** park outlines' reasons, Uploads' "unexpected reply", Capture's
    "Stopped." and its joined "N QSOs waiting" line, and ClubsOTA's reasons (which `Services/Spots.mm` compares as
    English text) don't pass through the translations. `Tools/Imports.mm` calls `T()` on a string made at run time.
  - **Build:** whole translatable sentences, as for T18; ClubsOTA's reasons as codes, not text.
  - **Done:** the pipelines' summary on the Sync page (2026-12-26, base views bv-19g: `syncengine::summary`, whole sentences).
- [ ] **The active profile's page.** *(R5b, S.)*
  - **Today:** `adif_settings.h` declares `qsoProfile` on no page, though Station & Profiles edits it and Settings'
    search names it.
  - **Decide:** whether it belongs to that page, and so to its Reset.
- [ ] **MacLoggerDX's Spots pill.** *(From the guide's check, S.)* Shown to the user today.
  - **Today:** MacLoggerDX's card in Applications shows a Spots pill (`adif_applications.cpp`), but nothing takes its
    spots.
  - **Decide:** take its spots onto the Map and into the Spots panel, or drop the pill.
- [ ] **Logos on Add Account's services.** *(R5b, S.)*
  - **Today:** each service's card shows a symbol.
  - **Decide:** whether to show each service's logo, where its terms allow.

#### Tools

- [ ] **One ticked-list helper for the task windows.** *(T21, M.)*
  - **Today:** each tool writes its own plan, guards, Apply and refresh; `Tools/EnrichLogWindow.mm` and
    `Panels/Qso/QsoFieldsWindow.mm` copy `ADIFTaskWindow`'s window making; Uploads' end of a run is written five times.
  - **Build:** one helper in `Tools/` (plan with its version, the active-log and read-only guards, Apply with the refusal
    said and the list made again, ticks kept); `ADIFTaskWindow` taking a content view controller; one `runOver()` in
    Uploads.
- [ ] **One table of the upload and import services.** *(T23, M.)*
  - **Today:** about twenty lists in `Tools/Uploads.mm` and its neighbours name the services, kept in step by hand.
  - **Build:** one service table (name, window id, account, Settings card, downloads) that the lists read. Window ids
    and settings keys stay as they are.
- [ ] **Uploads & Confirmations asks the log and the Keychain once per refresh.** *(T26, S.)*
  - **Today:** while it shows, each check of the log works out twelve services' summaries and 15 to 25 Keychain queries
    on the main thread.
  - **Build:** ask once per refresh, and cache the account state until `ADIFAccountsChanged`.
- [ ] **Whole sentences in the tools' status lines.** *(T18, S.)* Shown in English in every language today.
  - **Today:** `Tools/RemoveDuplicates.mm` and `Tools/ExportCabrillo.mm`, among others, build status lines and table
    cells from English pieces.
  - **Build:** whole translatable sentences with `{name}` placeholders, in the five languages. (May be done with the
    spike's last strings work if time allows.)
- [ ] **Sync Activity's announcements.** *(From T19, S.)*
  - **Today:** Sync Activity's changes are shown but not said to VoiceOver.
  - **Build:** announce them as the tool panes do, at a rate that doesn't flood.
- [ ] **Uploads says its errors.** *(R5c, S.)* Shown to the user today.
  - **Today:** `Tools/Uploads.mm` drops errors in empty `catch (...)` blocks in its plan, finish, Copy ADIF and overview
    refresh; `downloaded()` maps sites by number, anything unknown counting as eQSL.
  - **Build:** each error said in the window's status line; sites mapped through the service table (with T23).
- [ ] **Export Cabrillo's preview follows edits.** *(R5c, S.)* Shown to the user today.
  - **Today:** Export Cabrillo has no part in `logtools::documentChanged`, so its preview keeps the log as it was; Export
    CSV's follows.
  - **Build:** join it.
- [ ] **Enrich's source tooltip.** *(R5c, S.)* Shown to the user today.
  - **Today:** a tooltip in `Tools/EnrichLogWindow.mm` names LoTW as a source Enrich reads, which it isn't; the window
    compares the source with 0 and 1, not the `ADIFSource` names.
  - **Build:** the tooltip names the sources Enrich reads; compare by name.
- [ ] **TQSL named by its binary.** *(R5c, S.)*
  - **Today:** a `tqslPath` naming TQSL's binary rather than its app (only a hand-edited ini does) counts as not
    installed.
  - **Build:** accept an executable file too.
- [ ] **The upload windows' sentence counts the ticks the button counts.** *(Seen in the guide's pictures, S.)* Shown to
  the user today.
  - **Today:** "{n} QSOs ticked to send to {service}" in `Tools/Uploads.mm` is written at each refresh; Tick All, Untick
    All and a box clicked change only the button, so the two can disagree (the guide's `upload-qrz.png`: 12 in the
    sentence, Upload 13 QSOs on the button).
  - **Build:** the sentence written with the button, in `updateUploadButton`.
- [ ] **LoTW's row in Uploads & Confirmations without a website login.** *(From the guide's check, S.)* Shown to the
  user today.
  - **Today:** the row says "none" for LoTW when no website login is saved, though uploads go through TQSL and its
    certificate (`Tools/Uploads.mm`).
  - **Build:** the row says what uploads need (TQSL) apart from what downloads need (the login).
- [ ] **TQSL's password fallback.** *(From the guide's check, S.)*
  - **Today:** when no password is saved for the certificate's call, `Tools/Uploads.mm` falls back to a saved TQSL
    password not tied to any certificate (an earlier version's).
  - **Decide:** keep the fallback for upgrading users, or ask once and save it under the certificate.
- [ ] **The upload family's last window.** *(R5c, S.)*
  - **Today:** `Tools/Families.mm` keeps `uploadLast`, but nothing reads it.
  - **Decide:** whether a command opens it, or the value goes.

#### Other panels

- [ ] **The contact in hand as one model.** *(P23, M.)*
  - **Today:** New QSO's globals (`gNewQso`, `gQsoState`, `gDetailsLookup`) are read by Operating Aids and QSO Details
    beside `Services/CurrentQso`.
  - **Build:** `CurrentQso` holds the fields, call, settled, logged and details; the Aids and QSO Details read it.
- [ ] **One per-call index for the Aids and QSO Details.** *(From P19, M.)*
  - **Today:** the Aids' own scans (`sameContactAs`, `timesWorkedAs`) and QSO Details' second index each read the log.
  - **Build:** one per-call index, shared.
- [x] **One Spothole reader.** *(P24, S.)*
  - **Done 2026-12-25** (bv-14): the panel no longer asks Spothole; its spots come from `spotfeeds::`.
  - **Today:** the Spots panel and `Services/Spots.mm` each parse Spothole's spots and ask its programs, and they
    already differ (the time field, `location`, the spotter's case).
  - **Build:** the panel maps `ADIFSpotholeSpot`, and the programs list is asked once in `spotfeeds::`.
- [ ] **The Record panel writes a value when its list closes.** *(P25, S.)*
  - **Today:** moving through a value's list with the arrow keys writes each item passed, each its own undo step.
  - **Build:** commit when the list closes or on Return.
- [ ] **The Record panel's Add Field in a sheet.** *(P26, S.)*
  - **Today:** it asks in an app-modal alert, which Night Mode's hosting doesn't reach.
  - **Build:** a sheet on the panel's window through `ui::sheet`.
- [ ] **How often the Spots panel says a failed fetch.** *(From P15, S.)*
  - **Today:** each failed fetch is said to VoiceOver; while offline that is every two minutes.
  - **Decide:** whether to say only failures after the user's own choice.
- [x] **The Spots panel asks Spothole no sooner than its limit.** *(From the guide's check, S.)*
  - **Done 2026-12-25** (bv-14): the panel reads `spotfeeds::`, which keeps the limit; it asks only pota.app and spots.wwff.co.
  - **Today:** Refresh and the panel's opening ask Spothole at once (`ActivationsSpots.mm`), skipping the two-minute
    check the Map's spots keep.
  - **Build:** both go through the same limit, Refresh saying when the next ask can go.
- [ ] **A JS8Call script in Operating Aids.** *(R5a, S.)*
  - **Today:** `adif_scripts.cpp` has JS8Call's mode group and its name, but no built-in script for it.
  - **Decide:** write one, or leave JS8Call out of the scripts' mode groups.
- [ ] **Why a clock once had no font or colour.** *(R5d, S.)*
  - **Today:** `canDrawText` in `Panels/Clocks/Clocks.mm` guards against a nil font or colour, seen once; the cause
    isn't known.
  - **Build:** find where they're set without a value (a Debug assertion there), then drop the guard.
- [ ] **A field's type in the user's language.** *(R5f, S.)*
  - **Today:** shown to the user today: the fields you can add (`Panels/Qso/QsoFieldsWindow.mm`) show a field's type with
    ", list" added in English.
  - **Build:** a translated "{type}, list" string. (The ADIF type names are the specification's, and stay.)

#### Core

- [ ] **Numbers read and written without the C locale.** *(C14, S.)*
  - **Today:** layouts and kept window frames are written with `"%.10g"`, and the country file's coordinates read with
    `atof`. Nothing in the plugin or Nextpad++ sets a decimal-comma locale, but if another plugin did, layouts would
    be written unreadably and lost at the next save, and coordinates cut to whole degrees.
  - **Build:** read numbers with `adif_json`'s grammar; write them with a formatter that sets the point itself
    (`std::to_chars` for `double` needs macOS 13.3; the target is 11.0); a `de_DE` round trip in `adif_tests`.
- [ ] **One JSON reader and one UTF-8 encoder in the core.** *(C15, S.)*
  - **Today:** Capture's own JSON reader turns a lone surrogate into bytes that aren't UTF-8; `adif_json` writes U+FFFD;
    the translations' reader refuses the table. Five files encode UTF-8.
  - **Build:** Capture reads with `adif::json::parse`, the translations move onto `adif_json`, and the core keeps one
    encoder.
- [ ] **The lint's quoted value keeps a whole last character.** *(C16, S.)*
  - **Today:** `snippet` in `adif_lint.cpp` drops the last character even when it fitted; the menu's name cut differs too.
  - **Build:** both cut as `shortened` in `adif_tools.cpp` does.
- [ ] **One set of small text helpers.** *(C19, M.)*
  - **Today:** 29 core files define their own `upper` and 24 their own `trim`, and they differ; the plugin writes ADIF
    dates for display by hand in places.
  - **Build:** one core header for text, and Foundation's `Strings` for the `NSString` ones.
- [ ] **Every count in the Mac's region's format.** *(From C19 and the guide's check, S.)* Shown to the user today.
  - **Today:** the counts the review moved follow the region, but these still write plain digits: `trp`'s `{n}`
    (`adif_i18n.cpp`), and so the Map's "{shown} of {n} QSOs on the map"; Check Log's counts; Log Summary's text
    (`adif_tools.cpp`); park outlines' sizes; and the information box's distance is always in kilometres
    (`SelectedPanel.mm`), whatever the list's mi and km.
  - **Build:** each through the region's number formatter, the distance in the unit chosen.
- [ ] **The lint's section citations.** *(R5a, S.)*
  - **Today:** lint messages cite "§I.E", but ADIF 3.1.8's appendix headings stop at I.D; `adif_lint.cpp` says its
    references are to ADIF 3.1.7.
  - **Build:** check each citation against 3.1.8 and cite its sections.
- [ ] **ClubsOTA's spot parser as the others.** *(R5a, S.)*
  - **Today:** `parseClubsotaSpots` in `adif_spots.cpp` doesn't check its output pointer, and adds to and sorts the
    list without clearing it first (its callers pass empty lists).
  - **Build:** as every other parser.

#### Tests and checks

- [ ] **Containment's checks as one part per panel.** *(C17, L.)*
  - **Today:** `tests/harness/PanelHosts.mm` is one function of about 1,900 lines over a hand copy of the panel table, so
    one early fault shows as many and a new panel would get no checks.
  - **Build:** the lambdas at file scope over a small state struct; one part per panel after a console part; the list
    read from the Panels menu and the titles from `de.json`.
- [ ] **One copy of each harness helper.** *(C18, S to M.)*
  - **Today:** pressing a button, `lineOf`, `rec` and the language switches are each written in several surfaces.
  - **Build:** into `tests/harness/Fixture/` (Logs, Views, Waits, and a Language file).
- [ ] **The layer check's blind spots.** *(C20, S.)*
  - **Today:** `tools/check_layers.py`'s lexer knows neither raw strings nor digit separators; a `NOTIFICATIONS` entry
    nothing posts doesn't fail; CMake doesn't require Python.
  - **Build:** fail on a stale notification entry, check `src/core`'s includes against a short list, and require Python.
- [ ] **Every surface passes run alone.** *(From C8.)*
  - **Today:** `tools/surfaces-alone.sh` runs each surface alone. OfflineMode alone fails (it finds Settings' switch
    only after another surface has built the General page); `SyncActivity.mm`'s local-file part waits a fixed time for
    Sync's first look; NewQso and Settings each fail one check in some subsets.
  - **Build:** each surface sets up what it needs, and Sync gives the harness a way to see its first look.
- [ ] **Check messages without history.** *(R5a, R5d, R5f, S.)*
  - **Today:** some check messages in `tests/adif_tests.cpp` and the harness name spike steps ("base40", "base42"),
    retired words ("docked", "Monitor", "tool windows"), or the Map's toolbar buttons, which are gone
    (`tests/harness/PanelTable.mm`). In the Map's and New QSO's surfaces: "docked" in 38 of `PanelHosts.mm`'s messages
    (with `editChecks("docked")` and "not docked"), "Style Options" in 10, "the Contact Map" (`NewQso.mm`, and the
    pictures "contact-map" and "contact-map-spot"), "US states's" (`InteractiveMap/Layers.mm`), "as before" and "no
    longer" in several, and three that put `map.scope` in the toolbar (it is in the status bar).
  - **Build:** reword them; the checks stay as they are.
- [ ] **The tools' small faults.** *(R5a, S.)*
  - **Today:** `tools/gen_map_overlays.py` and `tools/gen_world_outline.py` work only from the repository's root (the
    other generators find it); `tools/pmtiles_dev.cpp`'s usage lists two of its four commands.
  - **Build:** both find the root; the usage lists all four.
- [ ] **The Map's surfaces' small faults.** *(R5f, S.)*
  - **Today:** `PanelHosts.mm`'s Map-in-console part prints `redrawn` but never checks it; `InteractiveMap/Spots.mm`
    keeps an unused `accent`; `InteractiveMap/Parks.mm` sets `selectedSegment` twice in a row; `MapBenchmark.mm`, run
    by hand without `ADIFLINT_BENCH_OUT`, deletes its own results.
  - **Build:** check `redrawn` or drop it; remove the leftovers; keep the results where no folder is named.
- [ ] **The guide's pictures as the user sees the windows.** *(Seen making the pictures, M.)*
  - **Today:** `tools/docs-screenshots.sh` draws each panel's view, so a window's toolbar (the Map's, drawn by the
    window's frame) is in none of them; in the dark console picture the Map row's selected mode is an empty pill, though
    the light one shows its name; and the sample log's pictures use the harness's small country file, so Log Summary's
    charts find a continent for 8 of the 257 QSOs and no US states.
  - **Build:** decide between capturing the run's own windows by number (Screen Recording permission) and drawing the
    toolbar's items into the picture; find why the dark segment loses its name (the appearance is set just before the
    drawing); the full country file for the sample log.
- [ ] **Doxygen's pedantic warnings.** *(R5e, S.)*
  - **Today:** `-Wdocumentation-pedantic` finds unknown commands in `src/core/adif_parks.h`, `adif_tools.h` (three),
    `adif_profiles.h` and `Foundation/PluginHost.h`.
  - **Build:** reword them, then decide whether the build turns that warning on as well.

#### Names and leftovers

- [ ] **Names that read badly.** *(R5a to R5d, M.)*
  - **Today:** the comments pass listed names left from retired words, or that say less than they do: `dockItemPanel`
    and `LegacyPreset` in the core, `resetToolWindows` and `ws` in Windowing, a Settings page called a "category",
    `openSettings` and `showSource:` taking negative numbers for pages, one-letter file-wide state (`m`, `s`, `r`), and
    namespaces not named for their files (`syncengine`, `spotfeeds`, `adifupdates`, `tqslcert`, `settingsstatus`).
    The full lists are in the spike's trail.
  - **Build:** rename area by area. Stored keys, ids and command titles never change.
- [ ] **Leftovers.** *(R5a to R5d, S.)*
  - **Today:** functions and values nothing uses (among them `logtable::window()`,
    `-[ADIFSettingsPage putInHeader:ofGroup:]`, `stationProfiles:`, the task pane's sheet branch, Applications' and
    Capture's message counters); a `saveSettings()` straight after a setting's own save (ADIFLint.mm, NewQso.mm); page
    methods in headers that no other file uses.
  - **Build:** remove them, and make the page-only methods private.
