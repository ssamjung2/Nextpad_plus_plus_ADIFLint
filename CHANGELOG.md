# Changelog

All notable changes to ADIF Lint are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/spec/v2.0.0.html). While the version is 0.x, a
minor version may change behaviour.

Versions before 0.8.0 were development builds and were not published.

## [Unreleased]

### Added

- **The QSO panel's fields in groups.** What you type for a contact is in the middle, side by side: the reports and the rest of the
  contact, the radio, the time. Your station's fields, what the lookup fills and the upload and QSL status fold to a line each.
  Names are in plain words, with the ADIF name in the tooltip. A line under the call says whether it is a duplicate or what it is
  new for, and a line over **Log QSO** says **Ready to log** (and where it will also spot) or what is still needed. The record
  written is the same, in the log's own field order.

### Changed

- **New documentation.** A page for each job in `docs/guide/`, and every window and option in `docs/reference/`, with new pictures;
  `docs/USER_GUIDE.md` lists the pages. The design plans are in `docs/design/`.

## [2.0.0] - 2026-12-29

### Added

- **The Interactive Map in the menu bar.** The ADIF Lint menu has an **Interactive Map** submenu with everything the Map's toolbar, its More menu and its keys do, each key beside its command: the opportunities, the list's rows, Find on Map, Center on Selection, Add to Watch List, New QSO from Spot, the workflows, Space Weather…, Watch List Alerts, Focus Map, the sidebar, list and selected panel, Save View…, Copy Map, Export PNG…, Map Display…, and Show Toolbar and Customize Toolbar… for the Map's own window. They work wherever the Map is, and are dimmed when they can't be used. The Map's frame in the Operating view has the main ones in its ⋯ menu too.
- **Satellites on the Interactive Map.** Tick **Satellites** in the Layers card to see the amateur satellites with a working transmitter where they are now, moving each second. Choose one for its **status** (Active, Partly working, Telemetry only, Not heard lately or Not active, from what operators reported to AMSAT in the last three days, also a filter in the filter bar), its height, its launch date, its place in your sky, its **footprint** and its **track**; on the globe they stand **above the Earth**, the higher the farther out (each at three times its height, a cone of light down to the chosen one's footprint; Settings, Map Display, **Height over the globe** has **True to scale** and **On the ground**). Each has its type's colour (linear, FM, APRS, digital). In the Layers card's **Satellites** group, **Tracks** draws where every one goes next, on the globe at its height, at any zoom, and **Coverage areas** where every one is above the horizon; Settings, Map Display, **Satellite tracks** has the tracks' length, line, width and colour scheme (by type, one for each satellite, or one colour for all). **Find** takes a satellite's name. Click one and the list turns to its row. The list has a **Satellites** tab with each one's next pass and downlink; **Show Its Passes** lists the next 24 hours over your grid and marks each path on the map, **Watch** has macOS tell you 10 minutes before each, Situation lists the next ones, and **Follow** keeps one in the middle. The filter bar's **All satellites** keeps the FM, linear, APRS or digital ones, those above your horizon, or one; in Log History, your QSOs by satellite. Orbits are from CelesTrak and transmitters from SatNOGS DB (CC BY-SA 4.0), kept on your Mac so that they work in Offline Mode; nothing is fetched until you tick the layer.
- **The chosen satellite in the Map's legend.** Its frequencies (an FM or CW downlink as Doppler has it now, while it is up), its period, height and inclination, and how old its elements are; click **The six elements** for the Keplerian ones. **Legend** is now a box at the top of the Layers card, and in the map's right-click.
- **“Elmer” for a satellite's pass.** Choose a satellite on the Map, or fill SAT_NAME, and Operating Aids turn to it (teal): when it rises or how long it is up, how to work it (FM, or a linear transponder by the higher band), Doppler now, and your QSOs by it. **Use in New QSO** fills PROP_MODE, SAT_NAME, SAT_MODE, both bands and an FM satellite's frequencies; the Map's **New QSO** button does the same for the satellite chosen.
- **VoiceOver reads the Map.** The legend is a group with a section for each layer and a checkbox for each entry a click turns off or on; what is selected, and what is under the VoiceOver cursor, are named by their layer; and the rotor has **Spots**, each spot in view with the best opportunities first, found by its call and chosen with a press.
- **Every window opens where you left it.** The log tools' windows, Settings, Clocks and every panel's own window come back at the place and size you left them, after a restart too, and on a display you have when theirs is gone. A panel's own window is kept with its layout; the others stay put whatever the layout. **Layout Options → Reset Tool Windows** puts the others back in the middle of the screen.
- **The contact you are logging, on the Interactive Map.** While the QSO panel is open, the Map marks its contact with a ring and its call, where its details put it: the same place as the Static Map. A contact known only by its country has a dashed ring and "about" before its call. Once the lookup has answered or you leave a field, a contact out of view is brought just inside the map's edge at the same zoom (the globe turns), never while you are moving the map, and never for a key typed. Point at the marker for how its place is known and its distance and bearing, or click it for the selected panel; VoiceOver reads it too. After Log QSO the marker goes and the QSO shows like any other. **New QSO**, a new row under Places in the Map's Layers card, turns it off.
- **“Elmer” Operating Aids show as much as their height has room for.** The panel is five blocks, always in this order: **Now** (the activity's facts, what matters most first and larger), **Send next** (the scripts), **Before** (your QSOs with the call), **You might** (the suggestions) and **Reference**. Under 120 points it shows a line or two; from 120 to 320 points, the facts, the step to send and a line of Before, with the suggestions counted in its title line; over 320 points, every block under its heading. It can be as low as 90 points, in its own window and in a frame of the Operating view.
- **Operating Aids' scripts are steps.** The next step is open, its script in a box. A click on it copies it and opens the next; another call, activity or mode starts again from the first step. VoiceOver says each step's number, whether it is open and whether it was copied.
- **A band plan and the Q-codes in Operating Aids.** With no call in the QSO panel (or, in a tall panel, with **Show the Reference During a Contact** in the menu), **Reference** shows the IARU's band plan for the band in the QSO panel, in the Region your callsign is in (160 to 10 metres, from each Region's own plan), and the twenty Q-codes the IARU lists for use on the air, with the ITU's meanings. Nothing is fetched.
- In a contest Operating Aids say what the exchange still needs, and what the lookup filled that you still have to hear ("From the lookup, so listen for it: CQZ 5"). While activating, the activation's count has a bar.
- **Sync Activity is translated** into German, Spanish, French, Japanese and Korean (drafted by Claude, like the other texts; corrections are welcome).
- **Hunting, one hunt everywhere.** The **Spots** panel is where you hunt. Tick what you are looking for: **DX** (the DX cluster's spots of stations outside your DXCC entity), **POTA**, **WWFF**, **Grids** (squares you haven't worked), **Park-to-Park** (other parks' activators, while your activation runs) and **Watch List**. Choose **All**, **Needed first** or **Needed only**. One table lists every station on the air that matches: POTA's and WWFF's activators, and the spot sources turned on in Settings → Spot Sources (Spothole, DX cluster nodes, PSKReporter, ClubsOTA, WSJT-X's decodes). Each row has a **Needed** mark (NEW DXCC, NEW park, NEW grid, new band, new mode, today, worked), Distance and Bearing. A **band strip** counts the spots on each band in brackets (“20m (12)”, “All (48)”), and a click on one shows only it, which is the Map's band filter too. The mode follows the Activation view's CW/Phone/Data/All. The Map's **On the Air** shows the same hunt (its sidebar's card is **Hunt**), and choosing a station in the panel chooses it on the Map, and the other way round. “Elmer” Operating Aids are for **Hunting** while the call is one the hunt shows. With Park-to-Park ticked during an activation, the reminder to log both parks comes first. The Activation view's toolbar has a **Park-to-Park** button, lit while it is ticked.
- **The tables keep out of the way.** The Spots panel, the Log Table and Sync Activity no longer have a summary above the table: each one's count or state is a short section of the window's status bar ("Spots: 536 of 1165 · 02:13 UTC", "Log: 1204 QSOs", "Sync: listening to 2 sources · 3 queued"), its whole sentence on hover or a click, and under the table in a panel's own window. The help is behind an **ⓘ** beside the search field. **Hide Buttons** (in the headings' and rows' menus and a frame's ⋯ menu) hides each one's bottom buttons, their commands staying in the rows' menu; it is kept for each panel. The Spots panel's **Filters** button hides the hunt's ticks, the mode and the band strip, the search field staying, and counts those on while they are hidden.
- **The Spots panel's columns, Submode and zones.** Right-click the headings to choose the columns: besides the first ten, **Submode**, **Country**, **Grid**, **CQ Zone**, **ITU Zone** and **Spotter**; **Reset Columns** puts back the first ones, and the order you drag is kept. **Submode** keeps one of the mode group's modes, with how many spots each has. The hunt has **CQ zones** and **ITU zones**: stations in a zone you haven't worked (NEW CQ 5, NEW ITU 8), from the spot's grid, else from its DXCC entity when that has only one zone. The Map's Hunt card has them too.
- **A logged QSO, chosen and edited.** Choosing a row in the Log Table shows its QSO in QSO Details and the Static Map, under a line naming it ("Logged QSO #2: K7BKV, 2026-10-02 15:04") with **Back to New QSO**: where it was, the distance and bearing, how it was confirmed, the comment. Typing in the QSO panel brings back the contact there; several rows chosen show the first, and how many more. Double-clicking a row's **#**, or **Edit in QSO Panel** in the rows' menu, edits the QSO in the QSO panel's rows: **Save Changes** writes the fields changed as one undo step, **Cancel** (Esc) leaves it, and a contact you were typing comes back after either. **Go to Record in the Editor** is in the rows' menu, which the # double-click did before.
- **The Static Map's menu.** Right-click the Static Map (or open its frame's ⋯ menu): **Size** (Small, Medium or Large, about 180, 280 or 420 points high; in a frame its divider moves to fit, in its own window the window does; or Fill the Frame), **Show** (The Contact, the hunt's **Spots** with those you need in green, and **Log History**, your QSOs with the confirmed ones solid; the spot chosen in the Spots panel is a pink dot with its call, and **Spots' Colour**, **Chosen Spot's Colour** and **Log History's Colour** change each one), **Overlays** (grid squares, countries, US states, CQ and ITU zones, day and night), **Region** (Follow the Contact, Whole World, a continent, or **Choose Region…** by dragging a box, kept as My Region) and **Copy Map**. Each choice is kept.
- **The Activation view is the activator's.** Its toolbar has the **mode** (CW, Phone, Data: the QSO panel's mode at a click; Phone puts in SSB or the phone mode you last logged, Data FT8 or the data mode you last logged; the one lit is the QSO panel's; **All** lists every mode in the Spots panel and leaves the QSO panel's mode as it is), **Spot Myself** (during a POTA activation, once the QSO panel has your frequency: pota.app opens to spot you, and ClubsOTA gets your spot when you use it; its tooltip says what it waits for; while a contest runs it asks first: End Contest and Spot, Spot Anyway or Cancel), **Offline** and **Night**, lit while on, and a button for each panel at the far right. Its frames are yours to arrange, as the Operating view's are, and kept as you leave them; **Restore Default Layout** brings back its five.
- **The map's right-click.** Away from a marker, a right-click on the Interactive Map has **Map Views** (DX, POTA, Satellites, Grid Squares, CQ Zones, IOTA, Propagation, My Contacts and your own Quick Views: choosing one sets the layers), the layers, ticked as the sidebar's Layers card ticks them, then **Labels**, **Sun and Propagation** (Day and Night, Grey Line, Aurora, NCDXF Beacons), **Projection** and **Region** menus, **Show Filter Bar** or **Hide Filter Bar**, and **Map Display…**. Each is in the ADIF Lint menu's Interactive Map too. **Customize Toolbar…** offers them as toolbar items as well (Projection, Labels, Layers, Region, Legend, Filter Bar and Heat Map), none there until you add it.
- **Place a panel where you want it.** Drag a panel's button from the Operating or Activation view's toolbar onto a frame: beside it at an edge, in a tab at its header or middle, as a frame's own drag does (Escape cancels). A click still shows or hides the panel. Right-click the button for Show or Hide and **Place ▸** (Left of…, Right of…, Above…, Below…, In a Tab with… each frame); the same **Place ▸** is under **Panels** in the menu bar, for the keyboard and VoiceOver.
- **The Logbook has panels at the table's right**: **Details** (the chosen QSO as QSO Details shows it, then every field to edit, one undo step each, and **Add Field…**), **Map** (the QSOs chosen, else those shown; confirmed solid), **Summary** (counts by band, mode, year, entity and confirmation) and **Awards** (DXCC, WAS, WAZ, VUCC and POTA parks, worked and confirmed, each taking only the confirmations its sponsor accepts). The toolbar's buttons show and hide them; they follow the filters, the filter box and the rows chosen. In the Logbook view and the table's own window. Details keeps its place; the Map, the Summary or the Awards shows above it or under it, one at a time, and each part scrolls on its own.
- **The Logbook's Summary is made of blocks with charts.** At a glance, Confirmed by, QSOs over time, Bands and Entities to start with; right-click to add others (modes, continents, states, zones, grid squares, hours of the day, new ones each year, distance, your activations, contests, satellites, the stations worked most), to show one as bars, numbers or a table, sort, move, remove or copy it. A click on a bar filters the table to it, and again undoes it.
- **The Logbook's Awards shows progress, and more sources.** A bar for each award, confirmed over worked, with what is still missing, each band on its own if you like; a click filters the table to its QSOs. Right-click to add ARRL's DXCC credits from LoTW, Parks on the Air, QRZ.com (estimated), ClubsOTA and eQSL.info, each its own section. A site's last answer is kept for a day.
- **Manage QSOs from the Logbook's rows.** Right-click a row, or the rows chosen: **Edit in QSO Panel**, **Show in Details**, **Show on World Map** (the World Map view with the QSO chosen), **Look Up (QRZ.com)**; **QSL ▸ Sent, Received, Requested** (QSL_SENT or QSL_RCVD, dated today as ADIF has it, one undo step); **Copy as ADIF**, **Copy as CSV**, **Duplicate** (without the upload and QSL statuses) and **Delete…** (asked first); **Log Summary**, **Awards** and **Go to Record in the Editor**. The spreadsheet's commands follow; Command-Delete still deletes at once.
- **Renumber Serials…** in Log Tools: a contest log's serial numbers (STX) counting from 1 in time order, each contest's QSOs apart, for the rows chosen or shown; it asks first, one undo step.
- **Send the Logbook's QSOs through a pipeline.** The toolbar's **Send** and the rows' **Send Through Pipeline ▸** list your pipelines from Settings → Sync: the rows chosen, else the rows shown, go through the pipeline's steps into its log, local logbooks and online logbooks, after a question that says how many go where (nothing is sent until you press Send). **ADIF Lint ▸ Chosen QSOs** has the rows' right-click items in the menu bar, for the rows chosen. The Sync page's summary of each pipeline is now in your language.
- **Enrich, upload and map the Logbook's QSOs.** The toolbar's **Enrich** opens Enrich Log from QRZ.com, HamQTH or the country data for the rows chosen, else the rows shown, its first line saying which ("Enrich 3 chosen rows from"); **Enrich Whole Log…** is for the whole log. The rows' right-click has **Enrich ▸** and **Upload ▸** (LoTW, Club Log, QRZ.com Logbook, eQSL) for the rows chosen, each window listing only those QSOs and changing or sending nothing until you say, and **World Map of These QSOs**: the World Map view with only the rows chosen, else the rows the table shows, under a tag in the Map's filter bar that lets them go.
- **The Logbook imports ADIF, ADX and Cabrillo logs, and exports ADIF, ADX and KML.** Import's **ADIF or ADX File…** and **Cabrillo File…** open Compare and Merge Logs with the file chosen, so what it adds is listed first and nothing is added twice; a Cabrillo log's QSO lines come in with their band or frequency, mode, call, contest and exchanges (CW, PH, FM and RY as CW, SSB, FM and RTTY; a DG line without a MODE pairs with the QSO here like it in every other way; X-QSO lines left out). Export's **QSOs Shown as ADIF…**, **ADX…** and **KML…** save the rows shown: ADIF and ADX with the log's own USERDEF and APP_ fields declared, KML for Google Earth with confirmed QSOs green and the others orange.
- **The Logbook's status line sums up the log**: its QSOs, how many are shown and chosen, then its entities, states, zones, modes and bands, the years it spans and its size.
- **The Logbook has a filter bar**, beside its filter box: Band, Mode, Date, Confirmation, Program, Country, Grid, Zone, Distance, Power and Problems, applied together with the filter box; **Clear** turns them off, and in a narrow window the last ones move into **More Filters…**. **Filters** hides the bar. **Log Tools ▸ Find Incomplete QSOs** shows the QSOs without a name, QTH or grid. With a filter on and no row chosen, Bulk Edit and Shift QSO Times act on the rows shown.
- **The Logbook has a toolbar**, each item named under its symbol. **Log** names the log the table shows; its menu has the logs open in Nextpad++, **Recent Logs**, your **Local Logbooks** (each opened as a read-only copy, "Local: Field Day"), **New Log…** and **Open Log…**. **Import** and **Export** have the imports and exports, and the QSOs shown as CSV; **Log Tools** has Check Log…, Bulk Edit… (for the rows chosen), Shift QSO Times…, Remove Duplicates…, Sort & Organize…, Compare and Merge Logs…, Uploads & Confirmations… and Fix Field Lengths. The buttons under the table move into it, but **Add Row**. In a frame of the Operating or Activation view, the frame's ⋯ menu has the same menus. **Customize Toolbar…** arranges it.
- **The World Map view's toolbar has Mode, Offline and Night.** **Mode** (CW, Phone, Data, All), after Log History and On the Air, keeps the QSOs and spots in that group, the filter bar's Mode then offering the exact modes in it. On the Air it is the hunt's mode, one switch with the Spots panel's and the Operating and Activation views' Mode; in Log History it is the Map's own. **Clear** counts it and sets it back, and Save View… keeps it. **Offline** and **Night**, before the list's and selected panel's buttons, are the same switches as Settings → General and the other views', lit while on. Turning Offline Mode on while the Map is On the Air takes it to Log History, saying so under the map, and turning it off brings On the Air back. A toolbar you arranged before gets the three once; take one out and it stays out. The Map's frame in the Operating view leaves them to that view's toolbar.
- **The Operating view has a toolbar.** At its left, the layout menu: the layout in use, and Layout Options in one click; then the **mode** (CW, Phone, Data, All), the same setting as the Activation view's. At its right, **Offline** and **Night**, then a button for each panel but the Static Map (the Activation view's), lit while the panel shows; a click shows or hides it, as the Panels menu does. When the window is narrow, the buttons move into the toolbar's overflow menu.
- **Four views in one window: World Map, Operating, Logbook and Activation.** A switcher at the left of the window's toolbar goes from one to the other, as ⌘1 to ⌘4 do while the window is in front, and **Views**, first in the ADIF Lint menu. **World Map** is the Interactive Map alone, **Logbook** the Log Table alone, and **Activation** the QSO panel with QSO Details, the Static Map, the log and the spots: World Map and Logbook keep their panels, so nothing in them is closed or moved by a slip. **Operating** and **Activation** hold the panels you operate with, arranged as you like. A half-typed QSO, the Operating view's layout and the Map's place are kept as you go from view to view. **Map & Explorer...** and **On the Air Map...** open the World Map view, **Log Table...** the Logbook view, **Spots & Hunting...** the Operating view in its Spots Focus layout, and **Start Activation...** the Activation view.
- **Open in New Window.** A frame's ⋯ menu in the Operating view, and the Map's More menu, open the panel in a window of its own, for another display or more room. The layout keeps its place: close the window and the panel opens in the Operating view again.
- **A frame's header has a context menu.** Right-click (or Control-click) a frame's header in the Operating view for its actions, the same as its ⋯ menu.
- **QSO Settings…, Interactive Map Settings…, Spots Settings… and Sync Activity Settings…** in a frame's menus open Settings at that panel's page (Station & Profiles, Map Display, Spot Sources and Sync).
- **Sync's pipelines, step by step.** A pipeline's card is made of sub-cards: its sources, each step and each place its QSOs go, each opening to its settings, and every change is kept as it is made.
  - **Then** steps can be added, moved and removed, and a kind may come more than once: **Station fields**, **Country data**, **Park data**, **Program data**, **Add a field** (or replace one) and **Remove a field**.
    - **Park data:** the POTA or WWFF park the other station is activating, from its spot or its SIG fields, and a POTA park's grid and state.
    - **Program data:** the same for SOTA, IOTA and the other programs.
  - **A local log file** can be a source: QSOs added to it later (by the QSO panel, or typed) go through the pipeline, and those already in it don't.
  - **The Log** has a sub-card of its own, its path on a line of its own.
- **Newer ADIF versions, read at run time.** Once a week (on at first; Settings → Linting → ADIF Version, with **Check Now**) ADIF Lint reads adif.org.uk's latest release number. When a newer version is out, its files are downloaded. A Released one has its new fields, enumerations, values and bands added to the checks as the newest version, and is then tried on its own test QSOs. The card says how they did, and what waits for a new ADIF Lint: a new data type, or a field whose type changed. It is kept for later runs. `tools/update_adif_spec.py` brings a new release into the build.
- **Slow Network Connection** (Settings → General): the small requests operating needs go on (lookups, uploads and Sync, the spot list every five minutes), and the heavy ones wait: DX cluster connections, PSKReporter, Map Detail and park outlines, space weather and the LoTW user list's update.
- **Profiles: Activate and Default.** **Activate** makes a profile the one in use now, and **Default** the one in use each time Nextpad++ starts. Your Station's **Profile in use** control picks one, as the Map's workflows are picked.
- **Open Log... and Save Log As...**, with the log formats preselected (ADIF, ADX, Cabrillo, EDI, CSV); a log is saved as `.adi` unless you choose otherwise.
- **Sync** (Settings → Sync): pipelines that take the QSOs your applications log (WSJT-X, N1MM Logger+...) and put them where you want them, as Sync Activity hears them:
  - **Then:** a pipeline's steps fill in station fields from the station profile and country data.
  - **To:** the QSOs go into the pipeline's own log, which keeps the record of what was sent, a local logbook, and **QRZ.com Logbook**, **Club Log** and **eQSL**. Each online logbook has its own timing: as logged, at the end of a session, every 30 minutes, daily, or only when you ask.
  - **Only new QSOs are sent:** only the QSOs a pipeline took in, never a log's older ones. A QSO the log marks Y or N isn't sent, and QRZ.com is never sent a replacement.
  - **Rates and retries:** each service is sent at its own rate. A busy one is retried with backoff, and one that refuses the account stops until it is fixed.
  - **Marked in the log:** sent QSOs are marked in the log as Uploads & Confirmations marks them. Where two records share a sent QSO's key, neither is marked, and the QSO is named in its account's line.
  - **Nothing is lost:** what waits is kept in ADIF Lint's database, through Offline Mode and restarts.
  - **Sync Activity** shows what each online logbook is doing, with **Send Now**.
- **A VFD clock face.** A clock's **Style** menu has a **Digital Face** choice: **LED**, the seven-segment digits it had (the default), or **VFD**. VFD shows the upright 5×7 dot-matrix characters of a vacuum fluorescent display, in the clock's colour. The lit dots glow, a little whiter at their centre, and the unlit dots stay faintly visible. AM and PM sit beside the digits at half size. It is kept as `digital=vfd` in the clock's look.
- **Spot Sources, set up as accounts are**: a card a source that opens (its disclosure triangle) to what it does in plain words, its settings and what it is doing now, and that drags into order (its heading's menu: Move Up, Move Down, Move to Top, Move to Bottom); a state pill (Ready, Connected, Receiving, Not answering, Off) and a switch. The node New QSO posts to is marked **Used for spotting**: the first in the order that takes your spots, as Look up's callbook is marked Used for lookup; a node's **New QSO may post my spots to this node** is off at first for nodes whose pages say posting needs a password or registration, and a post the node doesn't echo is "sent, not confirmed". The page's explanation (its i) says what spots, skimmer (RBN) spots, program spots and reception reports are, and the etiquette of posting, from DXSpider's manual, the RBN, CQ WW's rules and POTA's. **Add…** adds **DX cluster nodes** (as many as you like, each its own connection; a list of known nodes from NG3K's and DXCluster.info's lists, with each one's software and notes; **Insert Command** adds the commands CC Cluster and DXSpider document for choosing spots; **Leave out skimmer spots**) and **ClubsOTA**. Spothole and **PSKReporter, now on at first**, are always there and can only be switched off. Spothole's card chooses its programs' spots, plain DX spots or both. ClubsOTA and **HRDLog.net On Air** show with their accounts: their switches offer their Spot when logging boxes, and ClubsOTA's spots are on the Map (every minute) as well as in Spots & Hunting. The one node of earlier versions becomes the first of the list. A card keeps what you are typing in it while its source's state changes and when the page opens again, and a card dragged into place is saved once, when you let go.
- **Settings pages**: a thin line under each page's heading, between it and the settings; the cards' switches are smaller, in proportion to them.
- **Awards** (QSL & Integrations → Awards...): the award badges ClubsOTA and eQSL.info report, a section a site, each with what it takes and whether you have earned it (when, and its certificate), how far you are, or not yet; filtered by site and by earned. ClubsOTA's award list is public; the ones you earned need a token with `awards:read` and `profile:read`. eQSL.info's catalogue, your progress and your certificates need a key with `awards:read` (and `certificates:read`). No site serves badge images, so each is drawn as an award patch: a shield for a count of places, an arch for an activity, a medal for a tier, its bezel the tier's metal (bronze, silver, gold, platinum, diamond, sapphire), an emblem of what is counted, the award's short name and a ribbon saying what it takes; one not yet earned is muted, with a lock. eQSL.cc's eAwards stay on its website: it documents no way for programs to read them.
- **Settings → Applications**: the programs Sync Activity listens to, a card each, set up as accounts are. **Add…** lists the programs ADIF Lint knows (WSJT-X, JTDX, JS8Call, N1MM Logger+, MacLoggerDX, ADIF over UDP, POTACAT, Wavelog's WaveLogGate, Ham Radio Deluxe, GridTracker, logger commands over TCP, Hamlib rigctld, WSJT-X's log file, any ADIF file), by kind. Each card has a state pill (Off, Ready, Listening, Hearing, Needs attention), pills for what it gives (QSOs, Radio, Decodes, Spots), a small switch, its port, multicast group, address or file, and how to set the program up. Programs on one port share it, each message told apart by its sender; one switched off has its messages dropped. The radio New QSO follows is chosen here too (rigctld's card, or N1MM's or MacLoggerDX's New QSO follows its radio), with Accept from other computers. Sync Activity's own source, port, file and radio rows are gone: it names what it listens to and opens the page. What it was set to listen to becomes cards once.
- **Settings → Database**: ADIF Lint's own SQLite database. **Local logbooks**, a card each (add, rename, add the open log's QSOs, export as ADIF, delete; each QSO kept once; Settings' search finds them before the page has been shown); **Recorded Spots** (the Map's spot feeds' spots, kept a day to a year or for ever; **Clear Recorded Spots** asks first, saying how many); **Backup & Restore** (back up now, restore with the current database saved among the backups first, a daily backup keeping seven, check and compact). When Nextpad++ gives ADIF Lint no plugin config folder there is nowhere to save the database first, so **Restore…** replaces nothing and says why, and there is no daily backup.
- **Uploads & Confirmations...** (was QSL Sync...): the same window, renamed so it isn't confused with Sync.
- **Sync Activity...** (was Monitor External Applications...): an operating panel, in the Operating view and its layouts as the Log Table is, and in the Panels menu. **Show** above the list has each application with a mark for what it is doing and its count of rows; choosing one shows only its QSOs. Each application's and online logbook's state is in Settings' words (Ready, Listening, Hearing, Needs attention), in the language chosen.
- **Settings → General**: **Night Mode**, **Offline Mode** and **Slow Network Connection** (switches), the language, and **Keyboard Shortcuts**, now a table of ADIF Lint's commands with a shortcut: **Add…** gives one to another command from the keys you type, **Change…** and **Remove** act on the one chosen, and a shortcut another menu item uses is refused, naming it. Shortcuts set there are kept in ADIFLint.ini; those from Nextpad++'s Shortcut Mapper show too.
- **The ADIF Lint menu**: the Preferences & Appearance submenu is gone; its Record Panel, Check ADI Files While Typing, Offline Mode and Night Mode are switches in Settings (Editor, General).
- **Awards from LoTW, POTA and QRZ.com**:
  - **LoTW**: ARRL's DXCC awards (Mixed, Phone, CW, Digital, Satellite, each band, 5-Band DXCC and the Challenge), counted from the DXCC credits LoTW's documented query returns for your DXCC record, against what ARRL's DXCC rules ask.
  - **POTA**: the awards on Your Station's public profile, then the next Activator and Hunter tiers. No sign-in; the profile is the one pota.app's own pages read, which POTA doesn't document.
  - **QRZ.com**: its four awards (World Continents, United States, Grid Squared, DX World), estimated from the open log's QSOs that QRZ.com confirmed. QRZ.com has no interface for programs to read awards.
  - LoTW accounts now show the Awards pill.
- **ClubsOTA spots**, a spot source (Settings → Spot Sources) for the Spots panel and the Map: its spot board (ClubsOTA's own spots, with the club, the RBN's and POTA's), every minute while either shows, without a token; QRT spots left out; Use in New QSO fills the park as a POTA spot's.
- **DxQSO uploads and downloads**: Uploads & Confirmations' Upload to DxQSO sends files of up to 500 QSOs, each marked by what DxQSO says of it (added, updated or rejected); Import from DxQSO downloads your DxQSO log, page by page, keeping the log's dates. Both need the station token and DxQSO's vendor token. APP_ADIFLINT_DXQSO_QSO_UPLOAD_STATUS and _DATE mark what was sent.
- **Upload to QRZCQ**, through the log upload QRZCQ's developer page calls alpha ("use at your own risk"): the ticked QSOs as one file, at most once a minute as QRZCQ asks; QRZCQ queues it and doesn't report QSO by QSO, so the QSOs are marked as sent (APP_ADIFLINT_QRZCQ_QSO_UPLOAD_STATUS). It uses a new **QRZCQ Logbook** account: your callsign and the key for QRZCQ's log upload.
- **Profiles in Settings**: station profiles are cards on Settings' **Station & Profiles** page, in place of the Station Profiles table. A profile's card holds its station fields, its Station Facts, its LoTW uploads' TQSL Station Location and certificate, and, new, which QRZ.com Logbook and LoTW account its QSOs use (by default the one named with the log's callsign, as before). **Activate**, **Default**, **Duplicate**, **Revert** and **Remove** on each card, and **Add…** on the page; the QSO panel's **Edit Profiles…** and Operating Aids' **Station Facts…** open it. The single TQSL certificate password in Accounts is gone: each certificate's passphrase is asked for when a profile chooses it, and the old password becomes the passphrase of the certificates it unlocks.
- **Add Account** is a sheet of cards, one for each service that can be set up, grouped (Callsign Lookup, Logbooks, QSL Services) with what each can do and a search field; choosing one opens its credentials. QRZ.com Logbook and LoTW, which take an account for each logbook, can always be added again.
- **Drag an account into place**: a card picked up by its heading lifts off the list and follows the pointer while the others make room, and drops where it is let go. Look up uses the first callbook account that is on, marked **Used for lookup**, in place of Make Default. Control-click a heading for Move Up, Move Down, Move to Top and Move to Bottom. Every lookup, upload and download goes as the account its window names: the first of that service's accounts that is switched on and has its credential, and none when there is none (a callbook signed in before its account was switched off signs in again as the next one).
- **What each account does, as pills** under its name in Settings → Accounts (and on Add Account's cards): Lookup, Upload, Download, Confirmations, and Awards, Spots, Spotting and Signing for integrations that offer them. Each says where ADIF Lint does it, and its colour says whether it is ready, in use (**Used for lookup**, in place of a separate pill), waiting for something (LoTW's Upload without TQSL) or off with the account. QRZ.com Logbook's confirmations (Uploads & Confirmations) and eQSL's Import are now listed for them.
- **Uploads and downloads for the new services**: Uploads & Confirmations uploads to eQSL.info (imports of 100, duplicates skipped), to ClubsOTA (each park you activated as its own log, a two-fer in each; clubsota.app keeps a log changeable for 30 days) and to your Wavelog (one QSO at a time, to the station location you choose from its API). Import... downloads your QSOs from eQSL.info. Each marks what it sent with ADIF Lint's own APP_ADIFLINT_EQSLINFO_, APP_ADIFLINT_CLUBSOTA_ and APP_ADIFLINT_WAVELOG_QSO_UPLOAD_STATUS and _DATE fields. Uploads & Confirmations' Download Confirmations… is now Download….
- **Wavelog account**: your Wavelog's address and a read-write API key; Test Sign-In checks that the key can write.
- **Sync Activity: MacLoggerDX and the radio**: MacLoggerDX's UDP Broadcast reports (port 9932): a Log Report becomes a QSO. The QSO panel's FREQ, BAND, MODE and SUBMODE can follow your radio (**New QSO follows the radio**, Settings → Applications), read from Hamlib's rigctld (asked once a second; nothing is set on the radio), MacLoggerDX's Radio Report or N1MM Logger+'s RadioInfo.
- **Menu**: Settings... is now right above About ADIF Lint...; New QSO... is no longer listed (Start Logging and its toolbar button open it, and a shortcut assigned to it still works).
- **New accounts**: ClubsOTA, eQSL.info (not eQSL.cc), DxQSO (with the vendor token DxQSO issues to programs), QRZCQ and OpenHamClock, each with Test Sign-In against the service's own documented sign-in. The QSO panel's **Spot when logging** gains **Myself, on ClubsOTA** (a self-spot at the park you activate), **My frequency, on HRDLog.net On Air** (HRDLog's documented On Air status) and **The QSO, on OpenHamClock's map** (its QSO layer), each shown while its account is on. The QRZCQ account has Test Sign-In only (lookups don't use it yet); its log upload is the QRZCQ Logbook account's. HRDLog.net's pill now says **Saved** after saving (it has no sign-in test). The Spot Sources page shows what each source does: Spothole's Spots, the DX cluster's Spots and Spotting, PSKReporter's Reports.
- **An integration framework** for the online services: a catalog of them (`data/integrations/catalog.json`, with a JSON Schema) saying what each is, how it signs in, what it can do and which hosts it talks to; providers the plugin registers for them; and the user's accounts, kept in **ADIFLint-integrations.json** (with its own JSON Schema) beside ADIFLint.ini, where they move from the ini by themselves. Credentials stay in the Keychain under the same names. See [INTEGRATIONS.md](docs/INTEGRATIONS.md).
- **TQSL Certificate** in a station profile (Settings → Station & Profiles): choose the profile's certificate from the callsign certificates TQSL holds (with entity, QSO dates, expiry and serial). **Choosing one whose key has a passphrase asks for it**, tests it against the certificate's own key, as TQSL opens it, without starting TQSL, and keeps it in your Keychain; Upload to LoTW passes it to TQSL. Refresh List and Open TQSL… for loading a certificate file there.
- **Clocks you arrange and style**: drag a clock to move it (a line shows where it will go). The panel's own menu (Control-click between the clocks) adds and removes clocks, in place of the Add Clock button. A clock's own menu sets its look: **Digital** or **Analog** with three faces in the panel's LED look (**Studio**, a ring of LEDs filling with the seconds; **Dial**, numbered like a rig's dial; **Minimal**), its colour, size and label size, 12- or 24-hour time, seconds, and the date. Each clock keeps its own.
- **Operating Aids' scripts**: what to say or send at each step of a contact, written out with the QSO panel's fields and your station's ({CALL}, {MYCALL}, {RST_SENT}, {MYRIG}, the contest's {EXCH}...), for the mode (phone, CW, keyboard modes such as RTTY and PSK, WSJT-X's FT8 and FT4) and the activity: a conversation's QRL?, CQ, report, name and QTH, station, weather and close; Hunting's full call once and the report; a contest's exchange and TU; POTA's CQ, report and state, and park to park. Each follows a cited source (the IARU's Ethics and Operating Procedures, fldigi's macros, the WSJT-X User Guide, the DX Code of Conduct, docs.pota.app). **Copy** puts one on the clipboard; **Edit Scripts…** changes, adds, hides and removes them (kept in ADIFLint-scripts.adi).
- **Station Facts** in a station profile (Settings → Station & Profiles): your name and QTH as you give them, licensed, age, weather, club and a line about your station, for the scripts, kept with the profile and never written into a QSO; and its rig, antenna and power.
- **Good practice** in Operating Aids' suggestions, each with its source: listening first and asking if the frequency is in use, identifying, phonetics, the DX Code of Conduct when chasing, contest practice (only the required exchange, logging what you copy, the serial twice on RTTY), and POTA's (spotting yourself, ten contacts, park to park). Operating Aids now come with the Contest style too (the contest, the exchange to copy, the duplicate check), and list your earlier QSOs with the call (with name, QTH and reports) in every style.
- Operating Aids' **look**: text size, and a prompt style (a list, cards, or a status display), font and colour.
- **Check against** in Check Log: the ADIF version the log is checked against, the same choice as Settings → Linting, with a new one, **Each log's ADIF_VER**, which checks every log against its own ADIF_VER (`--adif file` on the command line). Check Log says which version was used and which one the log declares.
- **The rules, documented and tested one by one**: every finding now names its rule by a code (the compiler insists), and [RULES.md](docs/RULES.md) lists the 97 rules with their section of the specification, the formats they apply to, their severity and an example that breaks them, with what the specification says that cannot be checked and why. It is generated from the rule catalogue and the 233 conformance cases, which break and keep every rule as ADI and as ADX, against any ADIF version.
- **ADX files** (`.adx`, ADIF in XML) are checked as you type, in two parts reported apart: against the XML Schemas ADIF publishes for the version checked against (3.0.3 to 3.1.8, all 32 built in), and by ADIF Lint's own rules, the same as for ADI (user fields against their definitions, duplicate fields, SUBMODE and MODE...). The XML must be well formed and UTF-8, without DOCTYPE, other entities than XML's own, or CDATA in a field (§IV.B.1). What only the version's export schema rejects is an import-only warning when ADIF deprecates it, and an error otherwise. The Record Panel counts the two checks apart, and `adiflint` checks ADX files too. ADX files are not changed: the repairing and log tools work on ADI files.

### Changed

- **The Static Map shows where a contact is.** It no longer zooms in on a near contact: at least about 2,400 km across and down stays in view. Its coasts, lakes and international borders are drawn with over ten times as many points as before (Natural Earth 1:50m, 1:10m for a small region), borders are always drawn, state and province lines appear closer in, and Overlays ▸ Countries writes the countries' names. The Logbook's Map has the same world.
- **The Map has two workflows: Log History and On the Air.** **History** is now **Log History**, **Live** is now **On the Air**, and **DX Chase** and **POTA** are On the Air with the hunt they showed (the DX tick, or the POTA tick). A DX Chase or POTA set-up you had becomes a Quick View of your own under On the Air, named “DX Chase” or “POTA”, and if the Map was in one it opens On the Air with that hunt. **Live Map...** is **On the Air Map...**.
- **The Spots panel hunts instead of choosing one program.** The program pop-up is gone: the hunt's ticks choose, and nothing ticked shows every spot. Spothole's other programs and ClubsOTA's board come through Settings → Spot Sources, as the Map's do, the last 30 minutes of them. The LoTW column is gone; Needed, Distance and Bearing are new, a POTA or WWFF station's from where the site says its park is (pota.app's and spots.wwff.co's latitude and longitude), and a POTA park's grid counts for the Grids tick. The Map's On the Air Quick Views (Needed on its band, New DXCC, POTA activators…), its filter bar's **DXCC** and **Spots** menus and Sources and Filters' **Program** pop-up are replaced by the same ticks, and **Start Logging** keeps the hunt as ticked (it showed plain DX only). **Clear** leaves the hunt alone. The Selected panel's arrow for a new DXCC or a new park sets the hunt (Needed only; POTA). The program you had chosen, and the operating style's Chasing, become ticks once (Chasing: DX with Needed first). Your own Quick Views are kept, and saving one keeps the hunt.
- **The operating styles are gone; “Elmer” Operating Aids follow what you are doing.** Social, Chasing, Contest and Portable set up the Map and the aids, and arranged the panels. Now the aids are for **Everyday** (purple), **Hunting** (orange: the call came from a spot you used, or the Map has it spotted) **Activating** (green: an activation or a contest is running) or a **Satellite**'s pass (teal), with nothing to choose; the first line of their menu names it, and each keeps the choices its style had (Social's for Everyday, Chasing's for Hunting, Portable's for Activating). **Edit Scripts…** ticks Everyday, Hunting and Activating; a script of yours for Contest alone is for Activating. The Map keeps one set-up in the World Map view and another in the Operating view, and is as you set it: what a style had set stays. Portable's lighter network is **Offline Mode**, or **Slow Network Connection**. **Start Contest…**, its window, the QSO panel's **Contest…** and Cabrillo stay. A layout you kept with a style's Save is one of your own in Layout Options, named after the style (“Social (yours)”).
- **Four layouts for the Operating view, each named for the panel with the most room.** **Map Focus** (the Map, the QSO panel beside it: Start Logging's), **Log Focus** (the log over QSO Details, the QSO panel beside them: Start Contest's), **Spots Focus** (the Map over the spots and “Elmer” Operating Aids, the QSO panel beside them: Spots & Hunting's) and **All-in-One** (the Map over the log and the spots, the QSO panel beside them) take the place of thirteen that overlapped. In each the QSO panel takes the right-hand third at its full height, so Log QSO is always in sight, and it stays where it is when the layout changes. Left in one of the others, the Operating view opens in the one with the nearest panels, and your changes to those are dropped; layouts you saved yourself are kept, and Start Activation... keeps its own.
- **Clearer names.** The Operating Console is the **Operating** view, beside **World Map**, **Logbook** and **Activation**; **Console Layout Options** is **Layout Options**; and the **Activations & Spots** panel is **Spots**. Your layouts, frame sizes and toolbars are kept.
- **ADIF Lint's window fills the screen each time it opens.** The Operating Console used to open at the size it was last left at, which could fall short of the screen; now it fills the screen it was last on, beside the menu bar and the Dock. You can still make it smaller while it is open, or full screen with its green button.
- **The Static Map places the contact as the Interactive Map does.** The LAT and LON you type count before a grid square, a park you type (with POTA's park list downloaded) before the callbook's address, and the callbook's exact position before its grid square, so the caption may show degrees where it showed the grid. A grid square of two characters is too rough, and is passed over. A field the lookup filled counts as the callbook's until you change it.
- **Operating Aids' Suggestions at once are Off, 1, 2 or 3**, the same for every activity. They were Minimal, Standard and More, and every style but Social showed one fewer than the label said. **Off** stops the suggestions alone, and the rest of the panel stays (it used to empty the panel).
- **Activating's scripts during a contact (Portable's) are in the order they are sent:** the report and state, park to park, thanks and the next, then your station and your weather (Your station came first).
- **Operating Aids' own window opens 360 by 440 points** (it was 360 by 280), so that every block shows at first; a size you have left it at is kept. **Cards** are a card for each block (they were a card for each line).
- **The Map's keys leave Nextpad++'s alone.** **Next Opportunity** is **⌥⌘G** (it was ⌘G) and the one before **⌥⇧⌘G**; the list's next and previous rows are **⌥⌘]** and **⌥⌘[** (they were ⌘] and ⌘[), and plain **]** and **[** still work on the focused map. **⌥⌘F** finds on the map (⌘F still does in the Map), **⌥⌘K** is Focus Map and **⌥⌘T** shows or hides the Map's toolbar. ⌘L, ⌘D and ⌘↩ are as they were. So ⌘G, ⇧⌘G, ⌘[ and ⌘] are Nextpad++'s Find Next, Find Previous and indent everywhere.
- **The Map's sidebar, list and selected panel slide** as they are hidden and shown, and in Focus Map (at once with Reduce motion on), and the map then reaches the window's very edges. Dragging the selected panel wider than the map can give narrows the sidebar to make room. The Map's own window can be made smaller than 1,100 × 700: as small as what it shows needs. In a frame of the Operating view the Map keeps its sidebar and selected panel at the sizes you gave them, the map at its least between them, and the frame scrolls when it is narrower than that (the Map was held at least 1,100 points wide there).
- **The Map's small print is larger, and Night Mode's marks clearer.** Park names, spot details, spotters' and beacons' calls and the scale bar are 10 points (they were 9 or 9.5) at the default text size. Under Night Mode contacts and spots have light edges in place of black ones, worked grid squares, DXCC dots and programs' marks have a light edge too (their fills are as they were), and spotters' and beacons' calls are brighter.
- **The spot feeds' state is a symbol, not a coloured dot,** before On the Air's status line: a tick when up to date, a triangle when late or not answering, a minus when off. VoiceOver says it.
- **A reason that several dimmed rows in Settings share is said once,** under their group (Map Display's lines to contacts said it three times).
- **“…” in ADIF Lint's own windows.** Buttons and menus that ask for more end in the ellipsis character, as on the rest of the Mac. The commands in the Plugins menu keep their three periods, which is what your shortcuts are stored under.
- **Settings asks before a Remove.** Every Remove of something you made (an account, a DX cluster node, ClubsOTA added without its account, an application, a pipeline's log file or step, a station profile) asks first in a sheet, naming it and saying what goes with it; Remove is in red and Escape cancels. In Spot Configuration the question comes on its own window. A station profile's question also says what follows when it is the profile in use or the default.
- **VoiceOver and the Operating view.** VoiceOver is told when its frames change, and each frame is a group named by its panel. A frame header's buttons can be hit anywhere in 20 × 20 points.
- **Menus.** The ADIF Lint menu's and Layout Options' headings are section headings (macOS 14 and later), in title case. An item that can't be used now is dimmed, and its shortcut does nothing until it can.
- **A frame's header follows a change of language at once:** its menu of panels, its tabs and its tooltips.
- **Panels' windows follow a change of language at once.** Each panel's window (QSO, Log Table, Spots, Sync Activity, “Elmer” Operating Aids, Clocks, Spot Configuration, Your Station, as the Static Map, QSO Details and the Interactive Map already did) is titled in the language chosen as soon as it changes, with no restart, and so is its frame's header in ADIF Lint's window.
- **Panels leave the keyboard in the editor.** A click in the Static Map, QSO Details or “Elmer” Operating Aids no longer takes the keyboard from the window you were typing in; clicking its title bar, or a field in it, still does (Apple's guidelines for panels).
- **Task windows are normal windows.** Check Log, Bulk Edit, Sort and Organize, the imports, exports and uploads, Enrich Log, New QSO Fields and the other windows the menu's commands open no longer float above other windows: they go behind Nextpad++'s window when you click there, come in front when you click them, can be minimised, and show in Mission Control and when you cycle windows with ⌘`. With Nextpad++, ADIF Lint's window or the Map's own window full screen, they, Clocks and the panels' own windows open on its space.
- **A task window's options line up:** each option's name right-aligned in one column, level with its control (Enrich Log's **Enrich from** and **Account** too).
- **Choosing a file slides down from its window.** In the task windows, the Log Table (**New File…**, **Open File…**), Sync Activity (**Choose…**) and Settings (a logbook's Export, **Back Up Now…**, **Restore…**, the Logs folder, an application's file, a pipeline's files), the open or save panel is a sheet on the window you asked in, so only that window waits. **Open Log...** and **Save Log As...** keep a window of their own.
- **Offline Mode without an alert where a window can say it:** Start Activation's **Open pota.app Uploads**, Awards' **Open Awards Page** and the other links in a window with a status line say there which page wasn't opened; a link in a window without one (Linting's rules, About's links) says it in a sheet on that window. **Save Log As...** says in the editor's call tip when Nextpad++ didn't save the log there, in place of an alert.
- **Restore Built-in Scripts** asks with **Restore** in red, and Escape cancels in every language.
- **The Interactive Map's toolbar is a Mac toolbar.** It sits in the window's title bar in two groups: the sidebar button and the workflows (Log History, On the Air, by name) at the left; space weather, the watch list's bell, Find, the list's and selected panel's buttons and **More** at the right. More holds Save View…, Copy Map, Export PNG…, Focus Map, Map Display…, the panels and Help. The filters are under it; the log, its QSOs and QSL synced are in the status bar; the window's title is **Interactive Map**, with the log under it. The panels' buttons moved to the Operating view's toolbar, and the Settings button is gone (Settings is in the menu).
- **Arrange the Map's toolbar as you like:** **Customize Toolbar…** in its right-click menu. Your arrangement is kept, one for the World Map view, the Map's own window and its row in the Operating view, and Map Display's **Reset to Defaults** puts it back.
- **The Map in the Operating view has one row** at the top of its frame: the toolbar's controls in its order, the filter bar under it (**Filters** shows or hides it, and counts the filters on while it is hidden), and a **More** of its own (a chevron in a circle, beside the frame's ⋯) that also lists what the frame is too narrow to show. Space weather and the bell are the last to go when the window or frame is narrow.
- **Night Mode reddens title bars and toolbars too**, in every window it tints.
- **The Map's Export PNG… slides down from its window** (or ADIF Lint's), as the other windows' save panels do; its Help and NOAA SWPC links say in its status bar when Offline Mode is on, with no alert.
- **The Map's legend** lists IOTA's section before the spots', and the Spots layer's menu no longer offers Worked Areas' Shading.
- **Clocks is a normal window.** On its own, Clocks no longer floats above other windows: it goes behind Nextpad++'s window when you click there and comes in front when you click it, stays on screen while another application is in front, and can be minimised.
- **The weekly look for a newer ADIF version also happens while Nextpad++ stays open.** It was made only when Nextpad++ started; now it is asked each day, and looks when a week has passed since the last look. macOS times it, and the database's hourly upkeep and daily backup, for energy and heat: each may come up to half an hour (the upkeep) or half a day (the look) either side of its time.
- **One set of text sizes and colours.** Text everywhere but the Map is in macOS's text styles at their sizes: every sheet's title 17 points bold, Settings' group headings and chart titles 15 semibold (they were 14), QSO Details' call 22 bold (20 semibold), a task window's headline 17 bold, Awards' section titles 15 (16). With Increase Contrast on, a card set in a card has a stronger edge.
- **No state by colour alone.** An account's pills and Sync Activity's applications show their state as a mark of its own (a check, a triangle, an empty circle, a circle with a bar) as well as a colour, so it reads under Night Mode too, and VoiceOver says it in the language chosen.
- **“Elmer” Operating Aids' Large text is larger:** 17 points (it was 16), so Small, Medium and Large are macOS's own text sizes (11, 13 and 17 points); their headings and scripts' names stay 10, 12 and 15.
- **Settings opens at once.** Each page is made the first time you show it, and the accounts' and certificates' statuses are read in the background, so the first open takes about a tenth of a second where it took about one and a half. An account's pill and a profile's TQSL certificate say **Checking…** for a moment the first time, then what they said before.
- **Settings follows Apple's design for a settings window.** Its sidebar puts the eleven pages under five headings (You, Logging, Connections, Data & Display, App), moves with the arrow keys and finds a page as you type its name, and has the search field at its top. The title bar names the page shown, and Settings opens again at the page you saw last, after a restart too. The sidebar's icons and the tile behind each page's symbol are in your accent colour, and the page's name is larger. The window has one width, 720 points, that every page fits in every language, so it no longer grows on Spot Sources or Database: the rows of buttons on Profiles and Database wrap, as does a spot source's description. It can still be made wider or taller; it has no minimise button, and zoom is dimmed.
- **Settings' pages are named as on a Mac.** Your station and its profiles are one page, **Station & Profiles**; **Linting** holds what the checks follow (the ADIF version, with the weekly look for new versions a switch; ADX files; checking a log when it opens) and a link to the list of rules ADIF Lint checks; **General** holds Night Mode, Offline Mode, a slow connection, the language and the keyboard shortcuts; **Accounts** holds the online services' accounts. Searching an older name (Profiles, Preferences, Online Accounts, QSO Data, POTA, Map) finds the page that has its settings now. Fixed: opening Your Station as a panel before Settings left Settings on an empty page.
- **Settings' downloads are on one page, Reference Data,** in three groups (Lookups, Parks, Map detail). Every dataset is one row alike: its name, what it is for, a pill (Installed, Not installed, Downloading, or Failed with the reason under the row; how many locations or regions you have) and one button (Download, Update, Stop while map regions download, or Manage… for park outlines and map regions, which shows their parts under the row). **Show park outlines on the Map** is a row of its own. Fixed: a park outlines download refused at once (Offline Mode) now says why, and LoTW users' status no longer stays red after a failed download.
- **Settings' rows are alike on every page.** Each setting is a row: its name (no colon), a line under it where the name isn't enough, and its control at the right, with a hairline between rows. Night Mode, Offline Mode, Slow Network Connection, Recorded Spots and Backup & Restore's switches are rows of their own, not in a card's heading. A row that can't be used now is dimmed and says why (Map Display; Map detail's Region and Detail while a check runs). A group's buttons sit at its right, and Linting's **Check Now** has a row of its own. Database's **Delete…** and **Restore…** ask in a sheet on the Settings window, their button marked as destructive. Your Station keeps the callsign and grid as you type them, with no Save button.
- **Settings' last four pages' rows, and cards moved without a mouse.** Accounts, Spot Sources, Applications and Sync have the same rows as the other pages (names, notes where needed, the control and the buttons at the right). Each card's switch is the first row of its card (its pill says **Off** while it is off), and a card opens by a disclosure triangle at its left. Applications' **Accept from other computers** and **New QSO follows the radio** and Sync's **Start when Nextpad++ starts** are switches. Sync's **Remove Pipeline** asks in a sheet on the Settings window, Remove in red. Cards in Accounts, Spot Sources and Applications move with **Option-Up Arrow** and **Option-Down Arrow**, with their heading's menu (**Move Up**, **Move Down**, **Move to Top**, **Move to Bottom**, greyed at the ends) and with VoiceOver's actions, which say the new place; clocks move with **Option-Left Arrow** and **Option-Right Arrow**. A group dimmed for one reason says it once, and a card of one row no longer repeats its name. The Map's tooltips name Settings' pages as they are now (**Settings, Reference Data, POTA parks**). Fixed: dragging a card in the Spot Configuration panel scrolled Settings' window, not the panel.
- **The Interactive Map draws faster on large logs.** It no longer works out again what hasn't changed (the park labels' places, the lines to contacts, the worked areas and outlines), so hovering, opening it and letting go after a drag or zoom are quicker: on a log of 100,000 QSOs at the whole world, about 1.4 s to 0.17 s. It looks the same.
- **The Interactive Map keeps up with a drag, a pinch or a scroll, and stays sharp.** While you move or zoom it (dragging, a trackpad's pan or pinch, the mouse wheel, a held arrow or zoom key), the map's features (the shading, the grey line, the aurora, the worked areas, the borders) are drawn as you go on every projection, and the markers and lines move with the map, drawn sharp again when you pause a zoom or let go. Each step took up to half a second on a log of 100,000 QSOs; on a flat map it now takes some 13 to 18 ms with the usual layers (about 25 to 40 ms with the terrain and many layers on). Dragging, a two-finger pan or the arrow keys turn the globe, the place you grab staying under the pointer: once the Map has had a moment to prepare, the globe turns on the graphics processor at full speed and sharp, and it prepares the part you are turning towards as you go, so a long turn or held arrow keys keep up, the markers and lines waiting until you let go; with many layers on, a long turn, held arrow keys or a large pinch go on at a lower rate, still sharp. While the globe is shown it keeps these pictures, up to some 400 MB of memory. The globe zooms out to 0.05×, to show the whole Earth and the orbits round it. The list under the map fills once you let go. With the terrain on, a flat map's gestures end faster once zoomed in (from about 3× on a Retina screen): some 180 ms to 20 to 80 on a log of 10,000 QSOs with many layers on. The terrain looks as before at every zoom; it keeps some 64 MB more while it is on, given back when you turn it off.
- **The Interactive Map by Night is drawn on the GPU.** Night recolours the map as the screen shows it, so dragging, zooming, hovering and the keys by Night are as quick as by day (a flat map's steps some 5 to over 100 times quicker, the most with many layers), the globe no longer flashes as it starts and stops turning, and Night takes no more memory than day. Export PNG and Copy Map by Night give the screen's picture. The reds are a level or two brighter in places.
- **The Interactive Map draws only what changed.** Hovering, a click, the spots' minute, the beacons' turn and most settings redraw only the part of the map they change: on a log of 100,000 QSOs hovering takes about 15 ms where it took nearly half a second, and the spots' update about 60 ms. The legend, the scale bar and the information box stay in their corners while you drag or zoom; a drag shows the map already drawn round the view's edges instead of plain sea; with the terrain on, letting go after a pan no longer draws the terrain again. What looks different: a country, area, IOTA group or park outline under the pointer or chosen is picked out by a thicker outline (its fill as it was), the chosen contact's or spot's path is drawn over the markers, and by Night the legend's and the scale bar's edges are recoloured on their own. The Map keeps more in memory for this, the most on a large log; a layer that is hidden keeps none, and closing the Map gives it all back, to be drawn again when it next opens.
- **Settings' search lists what it finds** in the sidebar's place, each setting with its page and group under it (**Map Display › Sun**). Choose one, or press Return for the first, to go to it; Down moves from the search field into the list, and Escape goes back. The first search no longer waits for every page to be built. An account's rows are listed under its card (**Accounts › QRZ.com**), so the same row of two accounts reads apart, and rows a card doesn't show aren't listed.
- **Closing an upload window while it sends lets the upload finish.** It ends as it would and marks what the service took, and the window opened again shows how it ended. **Stop** still stops it. Quitting Nextpad++ ends TQSL and removes the file it was signing. (Closing did something different for each service, and TQSL went on after Nextpad++ quit.)
- **Counts are written as your Mac's region writes them** (3,000, 3.000 or 3 000): the park, IOTA and LoTW lists' statuses on Reference Data, Map detail's tile counts, the awards' progress and the charts' numbers, as the Interactive Map's counts already were.
- **Every request names ADIF Lint the same way** to the server it goes to: `ADIFLint/` with the version, and the project's address. Three spellings were in use, and the callbook lookups (QRZ.com, HamQTH) sent macOS's default.
- **Languages:** much that is new here is still in English in German, Spanish, French, Japanese and Korean until it is translated, mainly Settings' Accounts, Spot Sources, Applications, Sync, Database and General pages, the station profiles' cards, Awards, the uploads to the new services, the callbook lookups' messages and spotting. About four texts in five are translated.
- **Club Log uses its REST API.** Club Log calls its old interface (putlogs.php, with a program API key) the "Legacy API ... not available for new projects", and issues no new keys. The Club Log account now holds a token you make at Club Log (Settings → API), and **Test Sign-In** checks it. The separate **Club Log API key** account is gone. Upload to Club Log sends up to 100 QSOs a request, a second apart, and marks each QSO from Club Log's own answer for it: added, updated or already there counts as sent, and a rejected one shows why. A Test-mode token checks QSOs without storing them, so nothing is marked. When Club Log asks for a short wait (your account may make 60 requests a minute and 1,000 a day across all your programs), the upload waits and goes on; a refused token or callsign stops it. The token is kept under its own Keychain name, "ADIF Lint: Club Log token".
- The accounts' order, switches and the lookup default are no longer kept in ADIFLint.ini (`accounts=`, `accountOn<n>=`, `lookupDefault=`): they are in ADIFLint-integrations.json, and the order decides which callbook Look up uses.
- Panels renamed: **New QSO** is **QSO**, **Map** is **Interactive Map**, **Contact Map** is **Static Map**, and **Spot Sources** (the panel) is **Spot Configuration**. **Map Style** is no longer a panel: its settings are Settings' **Map Display** page, which the Map's **Map Display…** opens. The **New QSO...** menu command keeps its name.
- **The length repair has one name, Fix Field Lengths**, as in the ADIF Lint menu: Check Log's button (it was Fix Lengths) and every message that sends you to it.
- Operating Aids' options are their Control-click menu (VoiceOver: Show Menu), in place of the Options button.
- **Operating Aids is “Elmer” Operating Aids.** The Panels menu (**Show “Elmer” Operating Aids**), the panel's window, the Operating view's frames, toolbar button and Visible Panels, and the layouts' descriptions use the new name in each language („Elmer“-Betriebshilfen, Ayudas de operación «Elmer», Aides au trafic « Elmer », 「Elmer」運用サポート, “Elmer” 운용 도움). Its panel id, menu command and settings are unchanged, so your layouts and keyboard shortcuts carry over. The heading inside the panel now reads **Operating Aids** (or **Operating Aids: hidden**) without the activity's name, and the panel's own window goes no narrower than 300 points, so its title fits in every language.
- The published ADX schemas were compared with ADIF Lint's ADI rules on 9,347 values; every difference has a stated reason ([ADIF conformance](docs/ADIF_CONFORMANCE.md#adx)). Three ADI rules were weaker than the specification and are now as strict as it: a SponsoredAwardList item must be `SPONSOR_PROGRAM_AWARD` (`ARRL_DXCC` passed), a SOTA reference has a two-letter region and a three-digit number (`W2/WE-0003` passed), and VUCC_GRIDS mixing 4- and 6-character locators is a warning.
- **The licence is the GNU GPL v3 or later** (`GPL-3.0-or-later`): version 3 or, at your option, any later version. The README, the About box and CONTRIBUTING said "GPL v3" without saying which; the licence's text is unchanged.

### Fixed

- The Static Map's Spot Info card, and a contact's place from its spot, no longer go when Park-to-Park (or any tick of the hunt, or a filter of the Map) leaves the station out.
- **A local logbook's ADIF has no blank lines between its QSOs.** The Logbook's copy of it and Settings → Database's export wrote two line breaks after each QSO.
- **The Map's grey line lies on the border between day and night**, as wide on either side. It was drawn on the night side.
- **The toolbars are alike in every view.** Offline and Night are in the Logbook's toolbar too, and every view's toolbar names its items under their symbols.
- **A panel's button adds the panel to the view.** In the Operating and Activation views a panel the layout has no place for opened as a window of its own; it now gets a frame. A click whose pointer moves a little is still a click: a drag begins once the pointer leaves the button.
- **Clicking the chosen QSO in the Log Table again chooses none.** A click no longer starts editing a cell: double-click it, press Return, or type.
- **A QSO on HF after one by satellite isn't logged as a satellite QSO.** When the QSO panel doesn't show the satellite's fields, PROP_MODE, SAT_NAME and SAT_MODE were copied unseen from the last record; now only for a QSO on that record's band. A spot used after a satellite QSO clears them too.
- **A spot means what it means for your whole log.** With the Map's filters keeping part of the log (40m alone, a year), a
  spot of an entity you worked outside them showed as a new DXCC entity; what a spot brings (a new entity, band or mode, a
  park you haven't hunted) now comes from the whole log, and the filters choose only what shows. The DXCC list's marks and
  the Situation card still count the QSOs the filters keep.
- **The Map's list keeps the height you gave it.** In a frame of the one window, the list under the map could come back at its
  smallest after the frame was laid out narrow or short for a moment, and stay there with room to spare; the selected panel's
  width likewise. Both return to the size you left them at, as room allows.
- **Data means data.** USB, LSB and the digital voice modes (D-STAR, C4FM and the like) counted as Data in the Activation
  view's mode, the Spots panel and the hunt; a submode now goes with its mode, so they are Phone.
- **The Map's spot filters work together with Who hears.** More Filters' places (a continent, a country, a zone) keep the
  stations that heard the call, where they are, instead of where the call is; Stations spotted, which Who hears replaces,
  is dimmed while it is on. PSKReporter's reports already in stay when Who hears is turned on or off.
- **No spot source ticked means every source**, in Sources and Filters and in More Filters' new **Sources** row, where
  ticking none hid every spot; WSJT-X's decodes are a source of their own there.
- **Long spot ages show every spot.** The spot feeds kept at most 5,000 spots, so 6 or 12 hours of a busy day showed only
  the newest; they keep every spot from the last 24 hours now, up to **Spots kept** (Settings → Map Display; no limit at
  first). PSKReporter's first question about a callsign reaches back as far as Newer than (at least an hour, at most 24).
- **Spot Myself works while a contest runs**: it asks first, in place of being dimmed, and a running contest shows in the
  Operating and Activation views' toolbars, where **End Contest** ends it.
- **New QSO's Spot when logging boxes stay together**, just above the buttons, however tall its frame: its spare height goes to
  the message under the notes, not to a gap between the boxes or above Look up.
- **A narrow toolbar puts the panel buttons in the » menu**, whole, in the Operating and Activation views, in place of a blank
  pop-up; Offline and Night the same.
- Operating Aids: the open step's name was cut short in a narrow panel at the Large text size, in German and Spanish; it now goes on to a second line.
- **Operating Aids' new suggestions are new.** At a pause the same ones could come back. Now those you have seen go to the back, and the others come first. When nothing was left to suggest because you had dismissed the rest, the panel said nothing: it now says so, with **Bring Back**.
- **Operating Aids follow a call once you have finished typing it**, when the lookup answers or you leave CALL (with Look up Off, when you pause typing), not at each key, so the suggestions don't change while you type.
- **Your notes from earlier QSOs**, in Operating Aids, could turn into wrong characters when long and written in accented or Japanese letters: they are now cut between letters.
- **Awards' Open Awards Page ignored Offline Mode** and opened the site; it is now refused as every other page is.
- **The Offline Mode alert** said to turn it off in the ADIF Lint menu, where it no longer is: it now says Settings, General, and its button is in the language chosen.
- **Map Display's Spotters** could show another choice than the one the Map draws (after Reset to Defaults, until the page was made again): it now shows the Map's each time.
- **Sync Activity's Add N Queued QSOs** is wholly in the language chosen (it was "Add" in English with the count translated).
- **Escape cancels Settings' questions in every language.** In German, Spanish, French, Japanese and Korean, Database's Delete and Restore and Sync's Remove Pipeline answered no key at all: Cancel now answers Escape.
- **Start when Nextpad++ starts** in Sync Activity and in Settings → Sync is one setting, and each now shows a change made in the other at once (before, each showed it only when next opened).
- **Night Mode** now reaches every window of the application: Sync Activity, Uploads, Awards and the other task windows, Nextpad++'s editor windows and panels, and any window opened while it is on (each one's own look comes back after). Before, only some of ADIF Lint's windows turned red.
- **Keyboard shortcuts** you change or remove are put back each time Nextpad++ starts, even on a command that has a shortcut of its own (before, a change to such a command was lost), and again when Nextpad++'s language changes.
- **US states and counties on the Map are land only**: Illinois no longer runs out into Lake Michigan, nor Ohio into Lake Erie (Natural Earth's `_lakes` files).
- **QRZ.com lookups after "Connection refused"**: QRZ.com sends this when it refuses service to an account, and its XML specification (1.34) says signing in won't work for at least 24 hours. ADIF Lint used to sign in again on every lookup. It now stops asking QRZ.com for 24 hours, even across restarts, and says until when. Testing the account in Settings, Accounts tries sooner, and a sign-in that works ends the wait. QRZ.com's messages are now shown from lookups as well as from sign-in, and the account test identifies ADIF Lint by name and version, as the lookups already did.
- **QRZ.com Logbook "AUTH" replies** are explained. QRZ.com sends AUTH when a key's API access lacks the privileges, and its guide marks uploads, downloads and status as needing a subscription. ADIF Lint used to report this as "the key was not accepted", or told you to check the key. It now says the key is known but needs a subscription. The account check also identifies ADIF Lint by name and version, as uploads do, since QRZ.com's guide requires it.
- **Awards could crash** while you hovered over a badge: the badge's tooltip text was released before macOS showed it. Charts had the same fault, and it is fixed there too.
- **Who hears**: the Map turned each report around (the stations that heard the chosen one become the markers), but described them as spots made by it: "…FS on 24916.857 kHz FT8, spotted 8 minutes ago by KW9D". They now read "…FS heard KW9D on 24916.857 kHz FT8, 8 minutes ago (PSKReporter)", in the status bar, the hover card (It heard), the details panel, the list's spotter column (heard KW9D), the triangle's description (heard by n stations) and the legend.
- **Live on the globe**: the spotters' lines and the path to the chosen spot arch over the globe, as the contacts' lines do in Log History (**Arch over the globe**, Settings → Map Display), and a spot's label at the horizon floats past the globe's edge instead of being cut off.
- **A spot under the pointer**: its own ring turns, as two long dashes, in place of the two larger rings (still with Reduce Motion).
- **TQSL's exit code 15** was described as a wrong certificate password; TQSL's source says it is a wrong passphrase for a certificate file (.p12) being loaded.
- **Removing the station profile in use** now clears it, so a profile added later with the same name isn't in use until you choose it. The Map's Spots popover and two PSKReporter messages name Settings' **Spot Sources** page (they said “Spots”), About's OK is in your language, and two Korean tooltips name their panels as the panels' titles do.
- **Uploads mark only what the service holds.** A QSO you edit while its upload's reply is on the way is left unmarked and named in the result, so the next upload sends it again (it was marked as sent, though the service kept the values sent). An upload refused because the log changed keeps your ticks (every QSO was ticked again). An upload into a read-only log says so, names the QSOs the service took and says how to mark them. A QSO is marked once, never with its status and date twice over. Refresh is off while an upload runs, and Wavelog sends every QSO to the station location chosen at the start (a Refresh during the run could leave the rest with none). Uploads & Confirmations' Account column is right in every language, and for LoTW. Stop while TQSL is at work says the upload was stopped, that TQSL may have sent some QSOs and that none is marked (it said the passphrase was wrong).
- **Bulk Edit and Compare and Merge Logs write what they showed.** Bulk Edit applies the changes it previewed to the records it previewed (moving the caret between Preview and Apply could change a record you never saw). Compare and Merge Logs adds only the QSOs it listed: when the other log has changed since, Apply lists them again and writes nothing, and your ticks follow their QSOs as records come and go in either log. Bulk Edit's preview and Remove Duplicates' list stay while the log is unchanged (opening Check Log or switching tabs emptied them).
- **The Log Table's row menu acts on what you right-clicked.** Its Remove names the field of the column clicked (**Remove CALL from Every Record**), and Fill Down, Clear Cells and Delete Rows act on the row clicked: a right-click on COMMENT, with a CALL cell clicked before, removed CALL from every record, and Delete Rows deleted rows chosen earlier, perhaps out of sight. Delete with rows chosen and no cell clears nothing, and says “Click a cell to clear (or select rows and click a column).” (it removed their QSO_DATE). When a field arrives or goes, the table keeps the rows chosen, the columns' widths and order, and the scroll. Choosing and filtering rows in a large log is quicker: a filter keystroke with every row chosen, at 50,000 QSOs, from about 158 ms to 6 ms. A CSV that can't be saved says so in the status line.
- **Start Logging keeps what you are doing.** Choosing a layout, or Start Logging, keeps the contact half typed in the QSO panel (it was cleared), and after Start Logging, Start Activation... or Start Contest... the QSO panel's call field has the keyboard (the Map took it). On a document that isn't a log, Start Logging and Start Contest... leave everything as it was (the Map and the Log Table were left hidden with the Map's feeds running, the layout was kept as the one in force, and Start Contest... opened its setup anyway). The QSO panel's own window keeps its width after it has been in ADIF Lint's window.
- **After Log QSO**, a callbook's answer still on its way fills nothing in the next contact (it could fill in the logged station's name, grid square, QTH and zones, and the maps moved there). The Static Map and QSO Details keep the QSO just logged, marked **Logged**, until you type the next call or make another log active; QSO Details then leaves out the reasons to work it, which the log now answers. Beside the Interactive Map, the QSO logged stays chosen there, and the status bar names its own grid square (it named another).
- **The Spots panel's** heading names the log it marks against when another log becomes active. Its worked marks, the QSO panel's Reference line and Worked Before's list use only the logs folder chosen (they could read the index of another).
- **Sync Activity** keeps the QSOs waiting in its queue in memory, and its status line says so and why, when the queue's file can't be written (on a full disk they were lost while their rows said Queued). A QSO queued with no log chosen says where it went once you choose one; a QSO queued for a log stays with that log when you choose another. Switching off one watched file while capture is stopped no longer makes the next one miss the QSOs logged meanwhile. A watched file whose name has accents or other letters outside ASCII is named as it is, to VoiceOver too. Opened from its command, it lights its button in the Operating view's toolbar at once.
- **Saving a password, key or certificate passphrase** replaces the one in your Keychain in one step: a write the Keychain refuses (a locked Keychain whose unlock you cancel, say) leaves the old one in place, with any Always Allow you gave (it was deleted first, leaving none).
- **ADIFLint.ini is written whole and then put in place of the old one**, so a full disk, a crash or a forced quit can't leave it empty or cut short (every setting then went back to its default at the next start). A save that fails leaves the file as it was, and the next one writes every change. A Reset writes it once.
- **VoiceOver says more.** The QSO panel's fields are named by their labels, and Log QSO's result, and each refusal that was only a beep, are spoken. The Log Table says each row action's result and, as Tab or the arrows move, the column and the lead row's value (“CALL, K1ABC”). The Static Map is read as its caption (the contact, where it is, the distance and bearing; “Logged” while it keeps a logged QSO) and its Spot Info card. The Spots panel says when a spot is copied to the QSO panel, and when a fetch fails. A clock moved or restyled keeps VoiceOver's place, and a clock's label has its date when it shows one. The Record Panel's four buttons are named in your language, and it says in its top line why it refused an edit (it only beeped). An upload's or download's end, and an import applied, are spoken. Settings says how many settings match as you type a search (or that none do), an account's state after Test Sign-In or Save, with why it failed, and Map detail's outcome when a check or download ends; each ⓘ is read as “More information about” what it explains, and its details stay open while the pointer is on them.
- **The Interactive Map.** Find on Map (⌥⌘F, or ⌘F in the Map) shows its field in a popover when neither the toolbar nor the frame's row has room for it, or Search was taken out of the toolbar (the key did nothing). Its More menu, in the toolbar and in a frame of the Operating view, is in your language (some of its items stayed in English) and has the same items, ticks and dimming as the Interactive Map submenu. A layout chosen while one of its panes was sliding shut leaves the pane as the layout has it (it stayed hidden, its button off). The list's **Zoom to It** zooms on every row that offers it (on a QSO or a problem it went to the record, as a double-click does). In a narrow selected panel the Situation card shortens its names before its numbers, as the Awards card does. The line for today writes the last QSO's time as 08:54 (it read 08::5). A callbook name that isn't UTF-8 still heads the found card.
- **Windows.** Night Mode tints a window's title bar again when the window enters or leaves full screen (it could come back in the system's colours). When a window fails to enter full screen, its moves are kept again afterwards (none was kept until Nextpad++ restarted). An older setting that names a layout by its number opens the layout that Layout Options ticks (it could open Map + Log while ticking another).
- **Clocks.** The UTC clock in the status bar of ADIF Lint's window ticks with the Clocks panel's, and goes on while a menu is open or a window is being resized. Closed, the clocks stop (they ticked until Nextpad++ quit).
- **The Operating view's frames.** A window made smaller keeps each frame at least the size its panel needs, the room taken from the others (the layout's proportions could leave the QSO panel too narrow, its fields scrolled). Focus Map, or the Map's list shown or hidden, leaves the frames as they are and the keyboard in the Map (the frames were made again).
- **Smaller fixes.** Operating Aids' Hide button's tip says only what it does, hide them until ADIF Lint starts again (it sent you to Suggestions at once, which hides only the suggestions). Enrich Log's status line is in your language. Check Log says why Repair Ticked waits for Fix Field Lengths (the message vanished at once). Choosing another window in the popup at the top of Import, Export, Enrich Log or an upload window closes the one you were in, in every language (in another language, or from an upload window, it stayed open). A service's text cut short (World Radio League's errors, TQSL's report, LoTW's error page, HRDLog.net's problem) is cut between letters, so an accented letter or an emoji at the cut no longer garbles or empties it. New QSO Fields' Type column is in your language. Map detail's Check Size ends within two minutes, saying that Protomaps didn't answer in time, and its Stop ends it.

## [1.10.0] - 2026-11-01

### Added

- **Chasing's ranked opportunities** (operating styles, Stage 4): every spot that brings your log something is weighed by what it brings (a new DXCC entity, the watch list, a new band, an IOTA group, a new mode, a POTA park, an unconfirmed entity whose station uses LoTW), explained in words with how fresh it is, and ranked in a fixed order; duplicates and your own signal never are. The spots list and Situation's Wanted now use the order. **Next Opportunity** (the selected panel, ⌘G, ⇧⌘G back) steps through it on the map, and in the Chasing style logging a spotted station moves on to the next. Chasing has its own Operating Aids: the opportunity of the call in New QSO, a duplicate warning, a frequency and mode check against the spot, and the next one with Next.
- **Settings sections as panels**: **Spot Sources** (Settings' Spots section: the cluster, Spothole, PSKReporter and how they are doing) and **Your Station** can each be a window of their own while you operate, a tab in the Operating Console too, from the button on the section's heading or the Panels menu. Settings says where they are, with Show It; closed, they are back in Settings.
- **Clocks** is a panel of its own (Panels, and a button in the Map's toolbar): UTC and local time at first, and **Add Clock** for any time zone (New York, Chicago, Los Angeles, London, Tokyo... or any by region), each clock's own menu moving or removing it. They were at the top of New QSO.
- More Filters has a **Spots** group: **Stations spotted** (only these stations' spots), **Heard by** (only the spots these spotters, skimmers or receivers made), both together, and **Who hears** (PSKReporter's view: the stations that heard a call, yours when empty). Each shows as a tag while it is on. Who hears was Only spots of, in the sidebar's Spots card.
- The Contact Map's **Spot Info** (the ⓘ button, on at first): a card of the station's spot while it is spotted (what to tune, why, its park, how fresh).
- Operating Console: **regions**. A frame's **⋯** menu has **Split Right** and **Split Down** (the frame's region split in two, with the panel you choose in the new half), **Side by Side** and **One Above the Other** (its split's frames arranged that way), and **Move Frame** (to an edge of the console, the whole height or width). A frame dropped near another frame's edge goes beside it there; its middle still swaps the two, its header still makes a tab.
- Operating Console: **each layout keeps your changes**: the panels added or closed (and where a closed one goes back), tabs, splits and frame sizes, so choosing another layout and coming back finds it as you left it. **Reset Layout** brings it back as it comes. Start Logging, Start Contest and the styles' layouts use your version too.
- **Only DX** (the Map's Sources and Filters): leaves out the spotted stations in your own DXCC entity, the one your grid is in (Your Station; else your callsign's). The box names the country. DX Chase starts with it on, so it shows DX only; an **Only DX** tag under the toolbar says so, and clicking it, or Clear, shows them again.
- **Operating Aids as a panel**: Options → **In Its Own Panel** (or Panels → Show Operating Aids) puts the aids in a panel of their own, beside the Map or as a tab in the Operating Console, with Note, Skip and Dismiss as in New QSO. Closed, they are back in New QSO.

### Changed

- The user guide has a **Step by step** chapter (log a contact, arrange the console, chase DX, hunt and activate parks, see who hears you, keep time in several places, Operating Aids) and an **Operating Console** chapter of its own, with new screenshots of the console, QSO Details, the Contact Map, the Clocks, Operating Aids, More Filters' Spots and the spots on the map.
- The lookup's facts (operator, country and zones, grid, distance and bearing, local time, LoTW, worked before) are in **QSO Details** only; New QSO keeps the lookup's notice and a **Show in QSO Details** link.
- **Operating Aids** are always a panel of their own (In Its Own Panel is gone); the Social, Chasing and Portable layouts have it under New QSO.
- A spot's information is in the order you work a station: frequency, mode and band; why it is worth having; its park; how fresh; distance and bearing; whether it is in the log; then the place's facts, the source and who heard it.
- POTA activators' spots are coloured by their park: light blue a park you haven't hunted, green one you have (they were in the new-DXCC pink when their DXCC wasn't in the log); their DXCC need is in their rings' shape, as other spots'.
- A spot under the pointer: its rings turn, in long dashes, the two opposite ways (still with Reduce Motion).
- Operating Console: choosing the layout already ticked no longer puts it back as it comes (it keeps your changes); **Reset Layout** does that.
- Translations: every text in German, Spanish, French, Japanese and Korean (101 more: the Map's presets, palettes, legend, PSKReporter's live feed and WSJT-X, its search, and everything new here).
- The **Log Table** and **Activations & Spots** are ordinary windows, as New QSO is: you type into them (a cell, a filter), and Apple's guidelines keep typing out of floating panels. They stay in sight when you switch apps and minimize to the Dock. The task windows (Bulk Edit, Sort, the imports and exports) stay panels.
- QSO Details marks each reason in the colour the Map's selected panel uses for it (a new DXCC entity pink, a new band or mode teal; they were orange and blue), from one definition the two share.

### Fixed

- Operating Console: a panel closed there (the Map's toolbar buttons, Panels, its frame's Close) opened again as a window of its own, not in the console; it now goes back to where it was, a tab or a frame with its size.
- The Contact Map placed a contact with no grid in New QSO at its country's centre even when the callbook had its grid or a spot placed it, ignored MY_LAT and MY_LON, knew your station only from MY_GRIDSQUARE or Your Station, and often left your station off the map; it now uses the callbook's grid or the spot's place, your station's exact place or the log's grid, and shows both.
- The Contact Map drew bands of land straight across the map where a country's outline crossed its far edge.
- The Map could be left centred on no place at all (and stop drawing) when Start Logging zoomed it before its frame had any size; it now zooms about your station then.
- Operating Console: a panel put in a frame smaller than it needs (the frame's menu, a swap) was squeezed into it and scrolled; the frames now make room for it.

## [1.9.0] - 2026-11-01

### Added

- Operating Console: an actions menu (**⋯**) in each frame's header: **Add Tab** puts any panel in the frame as a tab (from another frame, or opened into it), **Move to Its Own Frame** gives the tab in front a frame of its own again (a drag couldn't), and **Close** closes it. Everything a drag does can now be done from the keyboard and with VoiceOver.
- Operating styles **arrange the panels** (Arrange Panels in the styles' menu, on at first): choosing a style, or Reset, puts the Operating Console in the style's layout, opening it when it is closed. Social: the Map with New QSO and QSO Details; Chasing: the Map over the spots, New QSO beside; Contest: New QSO over the log, the Map beside; Portable: New QSO, the Map over the log beside it. Save keeps the console's arrangement as the style's own as well (Info's "Its panels" says which), Restore Previous Layout puts the panels back, and Use Recommended Defaults brings back the style's layout. A field you are typing in keeps the keyboard. The four layouts are in Console Layout Options too.
- Operating Console: **your own layouts**. **Save Layout As...** in Console Layout Options keeps the console as it is (its panels, tabs and frame sizes) and the Map's panes under a name; your layouts are listed after the built-in ones, ticked when chosen, and **Delete Layout** removes one. Saving under a name you have used replaces that layout.

### Changed

- **Settings** is a window of its own, **ADIF Lint Settings**, as Apple's guidelines have app-wide settings (it was a card in the Map's selected panel): Settings… in the menu, the Map's gear and every "add one in Settings" open it at the section that needs you, and no longer open the Map.
- **Map Style** (it was Style Options, a card in the Map's selected panel) is a panel of its own: the Map's palette button and **Panels → Show Map Style** open it beside the Map, and in the Operating Console it can be a tab beside the Map. Tooltips that pointed to Style Options name Map Style.
- Operating Console: a frame's menu lists the panels in the Panels menu's order, and the console opens each panel as the Panels menu does.
- Start Contest opens the Operating Console in the Contest layout (New QSO over the log, the Map beside them) instead of the logging one.
- Operating Console: the Map's own list is hidden while the spots' table is beside it too (as with the Log Table); where its list shows, the Map's frame is at least tall enough for it.
- Map: whether its sidebar, list and selected panel show is kept with the console's arrangement (and so with your layouts), no longer as settings of their own; how they were is carried over once.

### Fixed

- Night Mode: a panel in the Operating Console was put through the red filter twice (its own, then the console's), so it was much darker than the same panel in a window of its own. The console now tints its frames once, and a panel that leaves it gets its own tint back.
- Night Mode: the styles' Info popover and the space weather popover stayed in colour; every popover now follows Night Mode.
- QSO Details opened from the Panels menu or the Map's toolbar showed its contact only after the next change in New QSO; it is now worked out as it opens.

## [1.8.0] - 2026-10-31

### Added

- Map search: a grid square typed in the header's find field is zoomed to and outlined; in Live (and DX Chase, POTA) a call typed there is looked up in the callbook chosen in New QSO (QRZ.com or HamQTH; else its spot, your log or its country), zoomed to and marked with a pin and a card (call, name, QTH, country, grid, distance from you). Grids of 4, 6 or 8 characters are outlined at their own size, with a card of their centre and distance. Escape clears the mark.
- The Operating Console (Start Logging; it was the Logging Layout) is one window of docked frames (New QSO, Map, Log Table and the other panels) that minimizes, maximizes and resizes as a window; nine layouts to choose and each frame shown or hidden in Console Layout Options, and a menu on each frame to choose what it shows. Each frame starts sized to what its item needs; the buttons and the option rows (filters, menus, fields) of New QSO and the tool windows wrap onto another line when it is narrow, no frame can be made smaller than its controls need (the window's least size follows), and a status bar at the bottom shows the log, what was last done and the UTC time. Margins and button spacing are the same in every window. With the Map and Log Table together the Map's own list is hidden.
- Map: each mode and each other program (13) has its own colour on every palette; the colour-blind safe palette gained six more, at least 10 apart (CIEDE2000) in normal, protan, deutan and tritan vision. Before, programs reused colours.
- Map: the legend can sit in any corner (drag it, or Style Options, Legend) and run across the map; its padding and spacing are tidied. A Spots layer option shows the spot rate (spots a minute, 5-minute average) in the top right corner.
- Map, Spots: PSKReporter's live MQTT feed (mqtt.pskreporter.info) streams reports as they are made; the 5-minute query only backfills.
- Map, Spots: PSKReporter reports can be kept to your ARRL section's region (its division) or to your state, as well as your callsign or grid square (Settings, Spots, Reports); the live feed is asked for the squares over the area, and reports with a station in it are kept.
- Map, Spots: WSJT-X decodes (Monitor's UDP listener) appear as spots heard by your station, with who they are working.
- Map, Spots: a "Last heard" label option (UTC time).
- Map: **operating styles**. Segments at the left of the toolbar, like the workflows', set the Map up for **Social**, **Chasing**, **Contest** or **Portable** operating (the workflow and Quick View, layers, sun shading, palette, text size, distance rings); the chosen one is in its style's colour (purple, orange, red, green; the workflows stay blue), and clicked again it is no style. Each style keeps your changes to it, after quitting too, and a changed style shows a dot after its name. The menu beside them has **No Style** (the Map left as it is), **Reset** (the style's own settings back), **Save** (the settings now as the style's own defaults, what it starts from and Reset gives back) and **Info** (what the style is for, how the map differs from its defaults and the last change of style, with Restore Previous Layout and, after a Save, Use Recommended Defaults). A style never moves the map or changes the band, mode or what is chosen; Portable starts no feed, and Contest turns the beacons off so nothing on the map moves by itself. Keyboard and VoiceOver: the styles are first in the toolbar's Tab order, and each change of style is announced.
- New QSO: **Operating Aids** in the Social and Portable styles. Social shows your earlier QSOs with the call and what you noted, and suggests familiar topics (name and QTH, report, station, conditions, weather, interests, clubs and nets...) that your notes don't cover yet. Portable shows the activation's progress, ready to log or what is missing, the duplicate check, saved or not, and waiting to sync or synced. Each suggestion has Note (a few words in NOTES to finish), Skip and Dismiss; Options sets how many show, when they change, which topics (age and work off at first), and in Portable Night and Offline Mode. A fixed local library: nothing is fetched or sent.
- Map, Spots: in the Portable style, Spothole every 5 minutes and no DX cluster or PSKReporter live connection, to save power and data.
- Menu: **Panels** in Logging & Operating, with Show or Hide for each panel (New QSO, Log Table, Map, Activations & Spots, Contact Map, QSO Details), its title saying what it will do. It and the Map's panel buttons go through one place (Panels.mm), so they always agree.
- Operating Console: **tabs**. Drag a frame by its header onto another frame's header and its panel becomes a tab there; click a tab to bring its panel to the front (the others stay open behind it). The console's arrangement (which panel is where, its tabs and its frame sizes) is kept as one saved layout; the frame sizes you had before start afresh. Choosing the layout already ticked in Console Layout Options puts its panels back where it has them.
- New QSO is an ordinary window, not a floating panel: it stays in sight when you switch apps and minimizes to the Dock (Apple's guidelines keep typing out of floating panels).
- Map: a group of panel buttons at the right of the toolbar, beside the workflows: New QSO, Log Table, Activations & Spots, Contact Map and QSO Details, each blue while it shows (as a window or a console frame) and opened or closed with a click, then the list and selected panel buttons (moved from the header with Log Table). The sidebar button is at the far left, beside the sidebar, as Apple's guidelines place it.
- Map: what the map shows ("106 of 720 stations on the map · updated 21:33 UTC", with the feeds' dot in Live) is in the status bar under the map, in place of the toolbar and the footer's own Live data line; click it in Live for Sources and Filters.
- Map: the Spots row under Places has All (the spots) and Labels (their calls), and nothing under Worked: spots are never worked. Lines from the spotters is a box in the Spots section.

### Changed

- Menu: Validate & Edit is now Validate & Repair (Check Log, Next and Previous Problem, Fix Field Lengths); Bulk Edit, Shift QSO Times and Reformat Log moved to a new Edit & Transform submenu, so Organize & Manage Logs keeps to sorting, duplicates, merging, import and export. Preferences & Display is now Preferences & Appearance, and Help is Help & About.
- Menu: Logging & Operating lists the ways to log (Start Logging, Start Activation, a new Start Contest… that opens the layout and then the Contest window, and New QSO… back on the menu), then Console Layout Options and Panels. A new Map & Spots section holds Map & Explorer, a new Live Map… (the Map in Live) and Spots & Hunting… (back on the menu).
- The Logging Layout window is now the **Operating Console**, and its menu **Console Layout Options**. Start Logging sets its Map for operating: Live, the last 5 minutes' spots, plain DX only (no POTA), at 2.5×.
- New QSO: UTC and local time clocks at the top, as status displays in LED (seven-segment) digits: UTC green, local amber. New QSO fits the Operating Console's narrowest frame (420 points; it needed 493, so the clocks and the notes ran past the frame's edge): the fields' problem column takes the width that is left instead of 150 points of its own (a long problem is cut short, its tooltip has it all), and the notes under the fields ("Also written, from the profile...") wrap.
- Log Table: **New File…** (a new, empty log where you choose) and **Open File…** buttons.
- Map: no line across the toolbar where it wraps onto a second line.
- Start Activation's layout: New QSO the whole height on the left (Log QSO always in sight, even at the console's least size); on the right QSO Details beside the Contact Map, then the activation's log, then the spots, the full width so their columns fit. Its sizes start afresh.
- QSO Details (was QSO Info & Details) shows who you are working and why the contact is worth having, as the Map's selected panel does for a spot: the call, operator and place; a duplicate today on this band and mode, new for the activation, a new DXCC entity, band or mode, park to park, a park not hunted, your watch list and your QSOs with the call; the lookup's facts; this QSO; your last QSOs with the call. Before, it listed raw fields over each other, their names cut off.
- Contact Map (was Static Map): your station marked, a line to the contact, the distance and bearing; no band drawn across the southern ocean; its caption cut short with "..." in a narrow frame.
- Operating Console: drag a frame by its header onto another to swap them; the header names the frame once (its menu), with what the window adds beside it; a window opened while every frame is in use opens on its own rather than replacing a frame (opening the Map during an activation put New QSO out).
- Map, Only spots of: the stations hearing the chosen station are the spot markers (and the heat map), and the station itself is the triangle.
- Map: the Mode filter starts with the common modes, then adds those in the log and heard.

### Fixed

- Map: POTA showed every spot once Clear, Any program, Plain DX only or the Spots popover's program menu had been used in it, as that choice was kept with POTA's settings. POTA now always shows only POTA's activators.
- Operating Console: each frame's close button is a 16-point target, its circled x drawn at that size. It was 12 points, its image shrunk to fit, and the language layout check counted it as cut off in every language.
- Operating Console: at its least size with the Map in a frame, the Map's zoom buttons (+, −, Home, Fit Log, World) were cut off below its frame; the Map's frame is now at least 720 points wide, where its toolbar fits on one row.
- Map: the Spots list's columns fit the list at the Map's first size (they ran 36 points past it, cutting off Why it matters): Country, Distance and Spotter start narrower. Columns you have resized keep their widths.

## [1.7.0] - 2026-10-26

### Added

- **ADIF 3.1.8** (2026-10-12): submode JTTY, the SKCC contest IDs (SKCC-SKS, SKCC-SKSA,
  SKCC-SKSE, SKCC-WES) and WAE for European Turkey's region. Its official test file
  (6,202 QSOs) lints clean.
- **Check against an older ADIF version** (Settings → Editor → Check against; `--adif` for the
  command-line checker): any version from 3.0.2 to 3.1.8, the newest by default. Fields,
  values and bands that came later are marked with the version that brought them; each
  version's import-only values, field types and band edges apply; autocomplete and the logs
  ADIF Lint writes follow it. What each version holds was read from its specification and the
  reader checked against ADIF's exports (`spec/adif-history.md`).

- **Upload to World Radio League** (Upload…, QSL Sync): the ticked QSOs as one ADIF import
  into your default WRL logbook, by WRL's API (start, send the file, follow it until it's
  done), with an API key in Settings whose Test Sign-In shows your membership, daily import
  allowance and default logbook. ADIF has no WRL fields, so uploaded QSOs get
  APP_ADIFLINT_WRL_QSO_UPLOAD_STATUS Y and its date; they are marked only when WRL has every
  one. API read 2026-10-25.
- **Upload to HRDLog.net and HamQTH** (Upload…, QSL Sync): one QSO per request, with your
  HRDLog callsign and upload code (Settings) or your HamQTH account (HamQTH's API v2).
  Uploaded QSOs get HRDLOG_ and HAMQTH_QSO_UPLOAD_STATUS Y and their dates; an edited one
  becomes M and the next upload updates it there. Read 2026-10-26.
- **Map: move the cards.** Drag a card by its heading to put it elsewhere in its column (the
  Map card above Layers; Awards above Selected), with a line showing where it will land and the
  column scrolling at its edges. Right-click a heading for Move Up, Move Down, Move to Top,
  Move to Bottom and Reset Card Order; ⌥↑ and ⌥↓ move the focused card, and VoiceOver offers the
  moves as actions and says the new place. Each column's order is remembered.

### Changed

- **ADIF Lint menu:** commands now have named sections for operating, validation, log
  management, analysis, integrations, preferences and help. The validation workflow keeps
  Next Problem, Previous Problem, Fix Field Lengths, Bulk Edit and Shift QSO Times together;
  **Reformat Log** groups its two layout commands in a submenu. Longer labels are now task
  focused, including Spots & Hunting, Map & Contact Explorer, QSL Sync and Monitor External
  Applications.
- **Map: Spots is a layer like the others.** Its Show, Spotter lines and Labels boxes are a row
  under Layers → Places, and the spots show only while Show is ticked, whichever Quick View is
  chosen. The Filters card is gone: **POTA parks in** is in More Filters, under Programs.
- **Map is a window of its own**, not a panel: it minimizes to the Dock and goes full screen.
- **Map's cards:** Style Options and Settings are in a darker shade of the grey theme, their
  groups flat and ruled, so Selected and Situation stay the operating context; the Layers'
  groups are outlined sub-cards (the row for other programs is **Others**, its tooltip says
  Other programs); **Awards** is a card of its own; every card has more padding at its sides and
  bottom.
- **Map:** the toolbar's buttons are larger and the same size, and the Space weather popover
  fits its text.

## [1.6.0] - 2026-10-25

### Added

- **Contests by their rules** (New QSO → Contest…): CQ WW (SSB, CW, RTTY), CQ WPX (SSB, CW,
  RTTY), ARRL International DX (CW, SSB), IARU HF, ARRL Sweepstakes (CW, SSB), NAQP (CW, SSB,
  RTTY), NA Sprint (CW, SSB, RTTY), ARRL 10 m and 160 m, and a state QSO party. Your exchange
  and theirs written to their ADIF fields and to STX_STRING/SRX_STRING; serial numbers where a
  contest sends them; duplicates by each contest's rule; warnings for bands and modes it doesn't
  count; Cabrillo lines with the exchange in order. Rules read from the organisers on
  2026-10-25.
- **Log Summary → Charts:** QSOs by band, mode and continent, per day (or week, or 30 days),
  by UTC hour and weekday, and the DXCC entities, US states and grid squares reached over
  time; each mark's number in its tooltip; Copy and Export PNG. One series a chart, in one
  blue checked against the window in light and dark mode.
- **TQSL certificate per station profile:** a **TQSL Certificate** column in Station
  Profiles and a **Certificate** box in Upload to LoTW, offering the callsigns of TQSL's
  certificates. When set, TQSL signs with `-c <call>` (that call's certificate, the Station
  Location's DXCC entity), and the pre-flight checks each QSO's call against it.

### Changed

- **Upload to LoTW:** TQSL's exit codes 12 to 15 are explained (unknown error, busy, already
  uploaded, wrong certificate password), and code 4 says it may mean no valid certificate.
- **New QSO:** the lookup's line becomes the station's facts, a row each: Operator (name and
  QTH), Country (entity, continent, zones, DXCC), Grid, Distance with the short-path and
  long-path bearings (km or miles, as the Map), the station's Local time (the country file's
  standard time for the entity), QSL (LoTW), Worked before (this log and the logs folder,
  no longer in the summary line) and its references.
- **New QSO:** **Station** is the first row, with what the profile writes beside it ("KW9D ·
  EN52wa · 5 W · Elecraft T1").
- **Logging Layout** (ADIF Lint menu): New QSO on the right, the Map over the Log Table on the
  left, kept in front of the log; each QSO logged is chosen on the Map and in the Log Table.
- **Map:** the selected panel follows Apple's guidance as the cards in it do: a spot's reasons
  are set apart by a green tint rather than a border, headings are in sentence style, New QSO
  is a system push button tinted green, and the parts are spaced on a 4-point rhythm.
- **New QSO and Start Activation:** type part of a park's name or reference in POTA_REF,
  MY_POTA_REF or the activation's References, and the list offers the parks it could be,
  nearest your grid first; choosing one puts its reference in (after a comma, the next one).

## [1.5.0] - 2026-10-25

### Changed

- **Settings** live in the Map: a **Settings** card in the selected panel, in place of the
  ADIF Lint Settings window. **Settings…** in the menu, the Map's gear and every "add one in
  Settings" open the Map with it. Each section (Your Station, Editor, Language, Offline Mode,
  the downloads, Spots and each account) is a card of its own, closed until opened, its
  heading saying what is set in it ("KW9D · EN52", "3 of 4 on", **Saved** or **not set**).
- **Style Options** is a card in the selected panel too, in place of its window: its groups
  (Colours, Markers, Worked areas, Lines to contacts, Spots, POTA parks, Sun, On the map) are
  cards in it, closed at first, each heading summing up what is chosen in it.
- **Map:** the sidebar and the selected panel are in cards (Quick Views, Spots, Layers, Map,
  Filters; Selected, Situation, Style Options, Settings), each opening and closing from its
  heading, with groups inside (the layers' Worked areas, Programs, Places, Contacts, Sun and
  propagation; Awards, Band conditions, Recent spots, Details). After Apple's Human Interface
  Guidelines: the chevron at the leading edge, right when closed and down when open; the whole
  heading is the target, Space or the arrow keys from the keyboard, and VoiceOver hears a
  disclosure triangle. Closing one hides only its controls: what is set in it stays.
- **Map:** **Terrain** is a layer (Layers → Base map, subtle or strong), no longer in Style
  Options.
- **Map:** the selected panel gives the operator's **Name** for a spot or a QSO: the NAME of
  your latest QSO with the call, else the callbook New QSO looks calls up in (QRZ.com or
  HamQTH, when chosen there), asked once per call.
- **New QSO:** spotting is two boxes under **Spot when logging**, in place of the Spot This
  QSO panel after each QSO: **The station, on the DX cluster** and **Myself, on pota.app**.
  Each stays as you leave it (off at first), and Log QSO spots what is ticked, with the same
  rules as before; the line under them says what was done. A box is dimmed, its tooltip saying
  why, when it can't spot. Settings → Spots' "offer to spot" box is gone.
- **Map:** the live dot turns orange when any spot source you turned on fails, not only when the
  spots grow old, and the toolbar names it ("DX cluster not answering") or says Offline Mode is
  on.
- **Map:** the toolbar says how many the filters keep ("40 of 257 QSOs on the map", "5 of 18
  stations on the map").
- **Map:** a spot without a grid or an exact place, drawn at its country's centre, says its
  distance is rough (**≈** in the list, "about …" in its description, and its Grid says where
  it is drawn).
- **Map → Band conditions** says it shows every band while the band filter is on.
- **Map:** the layers' Worked, All and Labels headings have tooltips, the toolbar's live time
  explains itself beside QSL synced, and the footer's hint follows the workflow.

## [1.4.1] - 2026-10-24

### Changed

- The user guide, README, CONTRIBUTING and every screenshot are brought up to date with 1.4.0's
  Map (and the README's install section with the plugin store).

### Fixed

- **Map Detail:** for a region larger than a town (a state or a country), the Map drew only
  that region's zoom-10 tiles however far you zoomed in, so streets, their names and
  buildings never showed, only main roads. It now draws the tiles for the view. (Since 1.3.0;
  the box of the view it measured had margins of whole degrees, which at street level took in
  hundreds of tiles.)

## [1.4.0] - 2026-10-24

### Added

- **Map → POTA: park outlines** (Settings → POTA Parks → Park Outlines). For one POTA location
  at a time, downloaded on request and kept in the plugin config folder: OpenStreetMap's
  areas tagged with the park's reference (through Overpass), pota-map.info's for Austria,
  Czechia, Denmark, Germany, Luxembourg and Switzerland, and for US parks USGS's PAD-US 4.1,
  matched by name, by POTA's place for the park and by designation (70% of Illinois's parks
  and 80% of Missouri's in tests). Parks you worked are filled in their badges' colours, the
  others outlined; matched outlines are dashed and name the PAD-US unit; pointing anywhere
  in a park finds it; the sources are credited on the map. **Downloaded** lists each
  location (parks with an outline, its size and date) with **Remove**, a line sums them all
  up, and the location chosen says what you have of it and from which sources.
- **Map → POTA: park badges**, as on POTA's own map: a round badge with a tree at each park
  (for the parks you worked, filled in the map's colours (band, mode, confirmation…) with a
  white tree and rim; a star for those you activated; pale with the tree in the park colour
  for the others, smaller where many show), the reference in a box under it, placed clear
  of other badges and labels. They replace the pins and rings. **Style Options → POTA parks →
  Parks with an outline: Outline only** shows a park whose outline is big enough to see as
  just the outline and its label.
- **Map → POTA parks in**: the parks you haven't worked show only in the POTA locations you
  choose (US states, Canadian provinces, other countries' regions) and, in a US state, the
  counties you choose; at first, your station's location, for a map of your own state
  without the clutter of the rest. **Everywhere** shows them all.
- **Map: History and Live, in a new layout.** Two ways of working, each keeping its own
  layers, colours, list and Quick View: **History** reads the log (what you worked on each
  layer, for looking back and planning), **Live** shows the stations spotted now and which
  your log needs. A header (your call, the log, Style Options, Export, buttons for the
  panes); a toolbar (History or Live, what the map shows — the QSOs and their dates, or the
  stations spotted — the band, mode, date, confirmation and continent filters, More
  Filters, the filters it can't show as tags that remove themselves, and Clear); a sidebar
  in closable sections (**Quick Views** with counts; Live's **Spots**; **Layers** under
  Worked, All and Labels, with **Contacts** and **Sun**; **Map**; **Filters**); the map,
  with its zoom buttons (+, −, Home, Fit Log or, in Live, the spots, World) at its top left
  and a distance scale and the legend at its bottom left; the list under it; the
  **selected panel** on the right; and a footer (how fresh the spots are, as a coloured dot
  that shows each feed's state, and what is under the pointer). The header also has Log
  Table, Settings and Help. Dividers can be dragged, panes hidden, and all is remembered.
- **Map → Quick Views.** History's: the whole log and each layer with how many you worked
  (and confirmed); choosing one shows that layer's worked areas among all of it; **Needs
  confirmation** keeps the QSOs not confirmed by card, LoTW or eQSL. Live's: **All spots**,
  **Needed on its band** (a new DXCC or a new band), **New DXCC**, **New band**, **New
  mode**, **New POTA parks**, **POTA activators**, **My watch list** and **Worked before**,
  each with its count; choosing one shows only those.
- **Map → keyboard and accessibility**: ⌘] and ⌘[ (or ] and [ on the map) step through the
  list's rows, choosing each on the map; ⌘↩ New QSO, ⌘L Center, ⌘D Watch, ⌘F Find; Return on
  the map acts on what is chosen. Style Options' **Map text** makes the map's text larger, and
  **Hatch what isn't confirmed** shows confirmation without colour; spots' rings differ by
  shape too (two for a new DXCC, dashed for a new band or mode). Faint text follows macOS's
  Increase contrast. The legend's clickable entries are VoiceOver actions. A layer's name has
  a right-click menu (its boxes, Only This Layer, the shading).
- **Map → header and toolbar**: the header says **Operating Map** and when confirmations were
  last downloaded (a click opens QSL Sync). Live's toolbar adds a **DXCC** menu (the spots by
  what they mean for your DXCC) and a **Spots** menu (any program, POTA only, new POTA parks,
  plain DX only). **Clear** counts the filters that are on and lists them in its tooltip.
- **Map → toolbar**: in Live, when a feed last brought spots ("updated 14:32 UTC"), and menus
  for how new the spots are and from which source; the band and mode menus say **Band:** and
  **Mode:** while they filter. When a click on the map switches the list to Selected, **← Back
  to** returns to what it listed.
- **Map → your own Quick Views**: **Save View…** keeps the layers, colours and filters (and in
  Live which spots show) as a Quick View in that workflow; right-click one to remove it.
- **Map → selected panel**: a reason that can show more has an arrow (a band or mode: the
  entity in the list's DXCC; a new DXCC or park: its Quick View; heard near you: Band
  conditions; your QSOs: the list). **Details** gives who heard the spot, your QSOs with the
  call, its references and its entity. In POTA, Best opportunity puts new parks first.
- **Map → DX Chase and POTA**, beside History and Live: Live with its own settings for chasing
  what you need (Needed on its band, plain DX spots, the grey line) or for hunting parks (POTA
  activators, every park).
- **Map → Find**, in the header: a call (your QSOs with it, or its spot), a grid square, a DXCC
  entity or a POTA park, chosen on the map; a menu when several match.
- **Map → List: Issues and DXCC.** **Issues** lists Check Log's errors and warnings in the QSOs
  shown (double-click goes to the problem); **DXCC** is DXCC Progress, each entity worked with
  ● confirmed or ○ worked on each band from 160m to 6m and in CW, phone and data.
- **Map → Band conditions** (Live, in the selected panel): from the spots, each band's stations
  spotted, those heard by spotters within 1,500 km of you and the best report they gave, and
  a line for the band in focus; a band's name sets the band filter.
- **Map → the map.** Spot labels are tags beside their markers, edged in each spot's colour;
  the chosen spot's always shows, edged in the accent colour, with a dashed path from your
  station to it and its distance and bearing (a chosen contact too). The legend is at the top
  right (Style Options: off, top right or bottom left), and a click on a spot's kind or band,
  the POTA activators, or another program hides or shows them. **Home**'s right-click menu
  sets the view as your Home view, or forgets it.
- **Map → Awards** (History, in the selected panel): DXCC, WAS, WAZ and VUCC (6m, 2m) toward
  their goals, counting the confirmations each sponsor accepts (rules read 2026-10-24); US
  counties, continents, IOTA groups and POTA parks hunted as counts. Each QSO now says which
  services confirmed it.
- **Map → More Filters** in groups: Where, How far, Programs, Which records.
- **Map → Filters.** The dates menu has **Custom Range…** (from one day to another, the
  range shown in the menu). The confirmation menu adds **Confirmed on LoTW**, **by eQSL**,
  **by card** and **Not confirmed on LoTW**. More Filters adds **Within** so many km or mi of
  your station (QSOs, spots, and the parks you haven't worked when they follow the filters)
  and **Records**: without a grid square, possible duplicates, or with problems Check Log
  finds. Each shows as a tag in the toolbar.
- **Map → Layers.** Each group (Worked areas, Programs, Places, Contacts, Sun and propagation) closes on its
  own with its triangle, remembered. **Other programs** is a row in Programs with a box for
  them all (off hides them, on brings back those you had shown); its name is the menu of
  which. A Labels box that can't work (its layer hidden) is faded, so it doesn't look merely
  unticked. The Map section has the palettes as swatches, one click each.
- **Map → watch list.** Calls, references (POTA parks, IOTA groups, any program's) and DXCC
  entities to watch for: **Watch** in the selected panel or a row's right-click menu, or
  **Watch List…** in Spots. A watched station spotted has a star on the map and in the list
  (a **★** column), comes first under Best opportunity, says **Watched** in Why it matters,
  and is counted by a **bell** in the header; the bell's menu lists them (each chooses its
  spot) and says when the feeds have gone quiet. In the Map only: no notifications.
- **Map → selected panel.** What you clicked, with its kind (**Live spot**, **QSO**, **DXCC
  entity**, **POTA park**…), a line under its name, its facts, and for a spot **Why it's
  interesting** (a new DXCC, band, mode or park, LoTW, how many heard it near you, your QSOs
  with the call), **New QSO** and **Center**; then its entity's bands and modes in your log.
  Under it, **Situation**: the log at a glance (worked and confirmed, a click shows the layer
  in History), today, the QSOs without a grid, the spots you most want now as links, the
  busiest bands and the sun at your station. Its facts have symbols, say **Unavailable** for what a spot
  doesn't give (signal, grid), and give the spotter and how long ago; a QSO chosen gets
  **View QSO**; **×** hides the panel. **Recent spots** lists the five newest, each a link.
- **Map → List: Selected, Contacts, Parks, Spots, Recent.** The QSO table under the map
  became the list's **Selected** (the QSOs of what you click); **Recent** has the log's QSOs,
  the newest first. Each tab says how many it has. Every list has pages (25 to 500 rows a
  page), sorts by any column, and chooses its columns (right-click a title, or Columns):
  country, state, county, zones, park and record for QSOs; location, how worked and outline
  for parks; country, grid, distance, band, spotter, age and **Why it matters** (the most
  wanted first) for spots, and time, program, reference, park, source, signal report and
  comment. A **Sort** menu has the orders that matter for each list; a row's
  right-click menu has New QSO, View QSO, Center and Zoom to It; **Why it matters** joins
  the reasons ("New on 40m + POTA + heard near you").
- **Map → Style Options → Reference layers** (strong, subtle, faint): the grid, the
  overlays' lines and names and the distance rings drawn more lightly, subtle at first, so
  the log's markers stand out. **Spotlight what's chosen** dims the rest of the map round
  what you click. What you click gets a ring in the accent colour. Style Options is now in
  two columns.
- **Map → List: Search and Within**: keep the rows with a call, reference, name... in them,
  and within a distance; the contact panel's subject in bold over its description.
- **Map → Spots: POTA activators** are POTA's badge (the tree in the band's colour, with the
  spot's ring round it) instead of the plain spot marker, on the map, in the legend, and as
  a tree in the list of spots.
- **Map → List**: beside the map (the **List** button shows or hides it), the 50 POTA parks,
  contacts or spots in view nearest your station, the map's centre or a grid square you
  type, with distance (mi or km) and bearing. Click one to choose it on the map,
  double-click to zoom right in to it; something clicked on the map chooses its row.

- **Map → Spots: spotters.** The stations that heard each spot (up to 12: a cluster's
  spotters, RBN skimmers, and you for PSKReporter) are faint triangles. Point at a spot for
  its spotters' lines, or at a spotter for the stations it heard; click one for the list.
  The legend explains both markers.
- **Map → Refresh** (the round arrow beside Spots…): the spot sources asked again now, as
  far as each allows: Spothole once a minute at most, PSKReporter once its 5 minutes have
  passed, a DX cluster waiting to reconnect at once.
- **Map → Style Options → Spots**: spotters hidden, faint grey, as markers, or with their
  calls; the spotters' lines in the band's colour, faint, or faint grey; what each spot's
  label shows under its call (mode, frequency, time since spotted, signal report); and
  fading older spots on or off.
- **Settings → Spots → PSKReporter → Around my grid square**: the last half hour's reports
  with either station in your 4-character square, so there are spots when you are off the
  air.
- **Night Mode** (the ADIF Lint menu): every ADIF Lint window and popover red on black, and
  the Map in its Night (red) palette, to keep night vision. Nextpad++'s own windows and the
  menus can't be reached by a plugin; the user guide shows macOS's Color Tint for the whole
  screen. The new menu item moves Settings… and About… down one place, so a shortcut
  assigned to either in Nextpad++'s Shortcut Mapper needs assigning again.
- **Map → information box**: a click on a spot or a spotter shows everything known about the
  station at the bottom right: frequency, band, mode, when and where from, program and
  reference, report, grid and position, country, continent and zones, distance and
  bearing, whether it's in the log, the comment, and every station that heard it (or, for a
  spotter, every station it heard), with reports and ages.
- **Settings → Spots → PSKReporter → Callsign**: the callsign to ask about (Your Station's
  when empty).
- **Map → Spots → Only spots of**: only one station's spots (yours when the callsign is
  empty), each with every station that heard it, as on PSKReporter's map; PSKReporter is
  asked about that callsign while it is ticked. The Spots section (Live) holds Sources and Filters…
  (formerly Spots…) and the refresh arrow too.
- **Spot This QSO**: after Log QSO in New QSO, an offer to spot the station you worked on
  the DX cluster (a `dx` command, comment editable, the node's answer shown) and, while
  activating for POTA, to open pota.app to spot yourself. Sent only on Send; never your own
  callsign on a cluster; not during a contest, offline, or for a station spotted on that
  band in the last 10 minutes; turned off in the panel or in Settings → Spots.
- A spot's description gives its signal report and how many spotters heard it. Spothole's
  RBN spots get their reports from their comments ("20 dB"), as Spothole has no field for
  them.

- **Map → Style Options → Terrain** (off, subtle or strong): the land's mountains and valleys
  shaded, from Natural Earth's 1:50m shaded relief (public domain, bundled as `relief.jpg`), in
  every palette and projection; it fades out as you zoom in past its detail.
- **Map: country flags** before each DXCC entity's name in the list's Country and DXCC entity
  columns and in the selected panel's title (Style Options → Country flags, on at first). The
  table of 337 entities was checked against k0swe/dxcc-json, Wavelog and QLog and against
  Unicode's flag list.
- **Map's toolbar: Save View…, Copy Map and Focus Map**, three buttons at its end: keep the view
  as a Quick View, copy the map to the clipboard as Export PNG would save it, and show the map
  alone (the sidebar, list and selected panel hidden; again to bring them back).

- **Map: space weather** from NOAA SWPC (public domain), at the right of the header once turned
  on in its popover: the solar flux and the K and A indices (orange or red during geomagnetic
  storms), and in the popover the X-ray flare class, NOAA's R, S and G scales and the last day's
  K. Every 15 minutes while the Map is open; never in Offline mode. Band conditions shows the
  indices too.
- **Map → Sun and propagation → Aurora**: NOAA SWPC's OVATION aurora forecast, shaded from green
  to red.
- **Map → Sun and propagation → NCDXF beacons**: the 18 NCDXF/IARU beacons, the ones sending now
  ringed in their band's colour (the band filter's band, when it is one of theirs); a click tells
  when one sends next on each band.
- **Map → Spots → Heat map**: the spots shown as a heat map.

### Changed

- **Map**: **Spots…** moved from the Filters row to the Spots group.
- **Map → Day and night**: the night side is darker (up to 65% black, from 50%).
- **PSKReporter** (Settings → Spots → Reports) asks for your callsign on either side, so the
  stations your station heard show too when your program uploads what it hears (WSJT-X:
  Enable PSK Reporter Spotting); before, only the stations that heard you. Your own signal
  is now the spot, with the stations that heard it as its spotters (up to 100); before,
  each of them was drawn as a spot with you as its spotter, which looked as if you had
  spotted them. PSKReporter uses Your Station's callsign (or its own setting), never the
  DX cluster's login. When there are none, the status line says where reports come from. Queries
  ask for at most 1,000 reports.
- **Spots**: showing the layer again, or saving Settings → Spots, no longer asks Spothole
  again before its 2 minutes are up; what each source said last stays shown.
- Spot ages, the Spots age filter and fading follow the clock each minute while the Map shows.

### Fixed

- **Map → Colour by** now colours the spots too; they were always in their band's colour.
- **Map:** a smaller window no longer squeezes the sidebar and the selected panel under their
  least widths (the layers' column titles and the Watch button were cut); the map and its list
  take the change, the list's bars give way, and the panel's buttons wrap.
- **Map:** the band filter lists the bands spotted too, not only the log's.
- **Map:** your station's grid, when it comes from the log's MY_GRIDSQUARE, is taken from the
  whole log, not only the QSOs the filters keep (with none kept, the map lost its home).
- **Map:** History's toolbar no longer shows Live's menus (spot age, sources, DXCC, program) when
  the Map first opens, nor Live's the dates and confirmation, until you switched workflows.
- **Map:** a click off everything (open sea, a square you haven't worked) chooses nothing, and so
  does **Escape** on the map; before, it chose the square, and only a click off the Earth cleared
  the selected panel.

## [1.3.0] - 2026-10-19

### Added

- **Map → Spots**: a layer of the stations spotted now, a dot in a ring in each one's band
  colour, fading as the spot ages; **Overlay** draws a line from each spotter, **Labels**
  the calls. **Spots…** in the Filters row chooses how new (10 minutes, 30 minutes or an
  hour), which sources and which program, and says what each source is doing; the Map's
  band, mode and place filters apply too. Click a spot for who spotted it, when, and whether
  it's in the log, and **Use in New QSO** to fill New QSO from it. Nothing is fetched until
  Show is ticked, and only while the Map is open.
- **Settings → Spots**: where the Map's spots come from. **Spothole** (on at first, every 2
  minutes; SOTA left out); **a DX cluster** over telnet, logged in with your callsign, with
  commands to send after logging in (such as `set/skimmer`), reconnecting with growing
  pauses and stopping if the node wants a password or refuses the login; **PSKReporter**,
  the stations that heard your callsign in the last hour, no more than every 5 minutes, with
  an optional contact email for PSKReporter.

- **Map → layers**: a grid of layers (grid squares, countries, US states, US counties, CQ
  zones, ITU zones, POTA, IOTA, cities), each with **Show**, **Overlay** and **Labels**.
  Show marks what you worked on that layer and ticks its Overlay and Labels too.
- **Map → Show** for **US states**, **US counties**, **CQ zones** and **ITU zones** shades the
  areas worked: by the QSO's STATE, CNTY, CQZ or ITUZ, else by where the QSO was (its LAT and
  LON or a 6-character grid inside the area, or for a state a 4-character square wholly
  inside it), else for zones by the country data. Click an area for its QSOs and where each
  one's area came from.
- **Map → Filters → More Filters…**: keep the QSOs in some continents, countries (DXCC), CQ
  and ITU zones, US states and counties, US regions (call areas W1 to W0, KL7 and KH6, Census
  regions and divisions, ARRL divisions, by ARRL_SECT for California, New York and New
  Jersey) or POTA locations; optionally limit the POTA parks you haven't worked to the same
  places.
- **Map → Style Options…**, a panel in place of the Options menu: colours, markers, worked
  areas (with how strongly countries, states, counties and zones are shaded), lines to
  contacts (with their strength), the legend, distance rings, and **Reset to Defaults**.
- **Map → Style Options → Night (red)**: the whole map, legend and labels in the screen's own
  reds on black, to keep night vision; PNG exports too.
- **Map Detail** (Settings): OpenStreetMap's streets with their names, buildings, land use,
  water, rail and place names for a US state, a country or the area shown on the Map, at
  three levels of detail. Check Size says what a region takes; Download cuts it from
  Protomaps' newest planet build by byte ranges (one build throughout) into the plugin's
  `maps` folder, and the Map draws it from there, offline, zooming in to 16,384× where it is,
  credited "© OpenStreetMap contributors".
- **Offline Mode** (the ADIF Lint menu, and Settings): no network requests at all (lookups,
  spots, uploads and TQSL, imports, downloads, web pages) until it is turned off; Monitor
  still listens to the programs on your Mac.
- **Map → Style Options → Day and night** and **Grey line**: the night side shaded, deeper
  to 18° below the horizon, the line between day and night, the sun overhead, and the
  twilight band to 6° down tinted gold; for now (each minute) or the selected QSO's time.
  The sun's place comes from NOAA's solar calculator equations.
- **Languages**: ADIF Lint's menu, windows and messages (the problems in a log too) in
  Korean, French, German, Spanish and Japanese, following the language Nextpad++ shows, or
  the one chosen in **Settings → Language**. The translations were drafted by Claude, an AI,
  and wait for review by native speakers; anything untranslated, and the user guide, stays
  in English. The menu and new messages change at once; windows already shown change when
  Nextpad++ starts again. The tables are `lang/*.json` beside the plugin.

### Changed

- **Map**: the **Only** row is now **Filters**, with **More Filters…** and **Clear**.
- **Map**: lines to contacts take the colour of the marker at their end (the contact's pin,
  else its square, else its entity's dot).
- **Map → POTA**: the parks you haven't worked show as rings, or as small dots where more
  than 1,500 would show, with no more numbered counts. **Show** pins the parks you worked
  (it was **Parks**); WWFF parks are now under **Other programs**.
- **Upload to LoTW (TQSL)** offers the Station Location of New QSO's chosen profile, and
  remembers the last one used for each profile; before, the last location used for any
  profile was offered, so a profile's own location never applied.

### Fixed

- **Log Summary**: a label as long as the column ("Uploaded to Club Log") ran into its
  value; the column now fits the longest label.

### Removed

- **Map → Apple Maps**.

## [1.2.0] - 2026-10-14

### Added

- **Map → Options → Arch over the globe** (on at first): on the globe, lines to contacts
  arch over it, rising with the distance and leaning to one side, and show over the horizon
  for contacts on the far side.
- **Map → DXCC** shades each worked entity's own land, worked out from the country file's
  names and places over Natural Earth's map subunits (Alaska and Hawaii apart from the
  United States, Sardinia apart from Italy, England, Scotland, Wales and Northern Ireland
  each their own); an entity with no land at this scale, or too small on screen, stays a dot.
- **Map, zoomed in**: from 12× the map draws Natural Earth's 1:10m detail (coasts, lakes,
  rivers, borders, state lines and towns' built-up areas, in `map-detail.bin` beside the
  plugin), down to city level at up to 1,024×.
- **Map → Overlays → US counties** (from 2.5×) and **Cities** (7,300 cities and towns, more
  as you zoom in), each with its names in the Labels row.
- **Map → Overlays → IOTA**: IOTA's island groups, the ones in the log filled in, with their
  references (and names where there is room) as labels; point at one for its QSOs. The
  group list is © RSGB and IOTA Ltd and isn't included: **Settings → IOTA Groups →
  Download** fetches it from iota-world.org for your own use.
- **Map → Apple Maps** opens what you clicked, or the middle of the map, in Apple's Maps app
  for streets and satellite views.
- **Map → Overlays → POTA**: POTA's parks at the parks themselves, from POTA's park list
  (**Settings → POTA Parks → Download**, about 9.5 MB from pota.app, on request): a pin for
  each park you hunted, a starred pin for each you activated, and a ring for each active
  park you haven't worked, gathered into counts where there are thousands. Labels give the
  references, and names when zoomed in; point at a park for its QSOs and distance. Old
  references (K-0001) find the renamed park (US-0001) where POTA kept the numbers.

### Changed

- **Map**: the Overlays row lists **Grid squares** (was Maidenhead grid), CQ zones, ITU
  zones, Countries, US states, US counties, Cities, POTA and IOTA, and a **Labels** row
  under it turns each one's names or numbers on and off.
- **Map**: on the colour-blind safe palette, the legend lists the bands without a colour of
  their own in one row ("other bands: 160m, 12m, 6m") instead of a grey swatch each.
- The README and the user guide are revised: highlights and screenshots of the main windows
  and the Map, a quick tour, and the Map in its own section of the guide.
  `tools/docs-screenshots.sh` refreshes the screenshots from the test suite.

## [1.1.0] - 2026-10-11

### Added

- **Map → Globe**: the Earth as seen from space (the orthographic projection, Snyder 1987),
  centred on your grid. Drag, scroll on a trackpad or use the arrow keys to turn it in any
  direction; zoom in for detail; **World** turns it back to home. Coasts, borders, the grid,
  lines to contacts and distance rings stop at the horizon, and bearings from the centre are
  true (beam headings).
- **Map → Contacts**: a pin, dot or crosshair at each contact's own place, from LAT and LON,
  else a 6 or 8 character GRIDSQUARE; point at one for the calls and the distance and
  bearing from home, click it for its QSOs. Placeholder places (LAT/LON 0°, 0° as QRZ.com
  writes them, grids AA00 and JJ00) are drawn nowhere, and LAT/LON more than half a square
  from the QSO's grid is left out.
- **Map projections**: Equirectangular, Mercator, Equal Earth (every area at its true size)
  and the Globe.
- **Map → Colour by** confirmation, band (in PSKReporter's band colours), mode, QSO count or
  year first worked, with a legend (in the PNG too). The **Colour-blind safe** palette has
  its own seven band colours, from Tol's, Okabe and Ito's and Petroff's colour-blind safe
  sets, chosen to stay apart under simulated protan, deutan and tritan vision on the dark map
  (tested: CIEDE2000 14.9 or more between any two; viridis, tried first, fell to 5.3).
- **Map → Options**: palettes (Standard, Colour-blind safe, High contrast, Light for
  printing), marker size and shape, contact markers, worked squares solid, see-through or
  outlined, **Lines to contacts** (great circles from your station to each contact's
  LAT/LON, grid, or DXCC entity) solid, dashed or dotted and thin, medium or thick, the
  legend, and distance rings from your grid.
- **Map → Show**: **Other programs** as a list of common programs with a colour and a count
  each (SOTA, IOTA, GMA, WWBOTA, HEMA, SiOTA, WCA, ILLW, ARLHS, MOTA, ZLOTA, WOTA and any
  other SIG). **Overlays**: the Maidenhead grid and its labels, **Countries** outlined with
  their names and **US states** with their postal codes (Natural Earth), and **CQ zones**
  and **ITU zones** with their numbers (HB9HIL's hamradio-zones-geojson, MIT), each on or
  off.
- **Map → Region** zooms to a continent; the globe turns to face it.
- **Map → Only**: dates (the last 30 days, the last 12 months, this year, a year) and
  confirmed or not confirmed QSOs, beside band and mode.
- The Map's status line gives the distance and bearing from home of the square under the
  pointer. Every Map choice is remembered.

## [1.0.1] - 2026-10-10

### Added

- **Bulk Edit → Change case**: UPPER CASE, lower case or Title Case for names and places
  (`O'Brien-Smith`, `McDonald`, `III` kept; words with digits left alone). **Field** takes
  several fields separated by commas (`NAME, QTH`) for every action but Rename.
- **Bulk Edit → Only where** has more ways to match: starts with, ends with, is one of,
  matches pattern (`*/P`), matches regular expression, is less than, is greater than and is
  between (numbers and dates by value), and a **not** box that turns any of them around.

### Changed

- **Enrich is much faster on large logs**: it looks up only calls with a record that lacks
  one of the chosen fields, four at a time on one QRZ.com or HamQTH session (one at a time
  after an error), and shows the time left.
- **QSL Sync → QRZ.com Logbook** sends three QSOs at a time instead of one after another
  with a pause (the QRZ Logbook API takes one QSO per INSERT and has no batch upload).
- Check Log repairs a field repeated with one copy empty (`<STATE:0>` plus `<STATE:3>NLE`),
  keeping the value once, and a STATE or CNTY that is ADIF's code spelled another way
  (`AK,Matanuska Susitna` becomes `AK,Matanuska-Susitna`) instead of only offering to remove it.
- Retired subdivision codes whose subdivision ADIF lists again under a new code (Mexico's
  `NL` is `NLE`, the Netherlands' `ZL` is `ZE`, 41 in all) get that code as their repair.

### Fixed

- Enrich added a second STATE (or other field) to a record that had the field empty
  (`<STATE:0>`), a duplicate-field error; it now fills the empty one.
- Enrich wrote state codes ADIF retired (QRZ.com's `NL` for Nuevo León) and county names
  in the callbook's spelling (`AK,Matanuska Susitna`), which lint as problems. It now writes
  the current code and ADIF's spelling, and leaves out any value ADIF Lint would report.

## [1.0.0] - 2026-10-10

### Added

- **Monitor (WSJT-X, N1MM, Loggers)…**: QSOs other programs log are added to the log you
  choose as they're logged. It listens for WSJT-X's and JTDX's QSO Logged and Logged ADIF
  messages (2237, with an optional multicast group), JS8Call's `LOG.QSO`, ADIF records over
  UDP (2333), N1MM Logger+'s contact broadcasts with their edits and deletions (12060), and
  GridTracker's DXKeeper and HRD Logbook commands over TCP (52001), and can watch WSJT-X's
  log file or any log a program appends to. QSOs go into the open log (one undo step
  each), into the file when it isn't open, or into a queue while it's open in another tab;
  a QSO the log already has isn't added again. It only listens, on this Mac unless you
  allow other computers.
- **Import… → WSJT-X log file** compares and merges WSJT-X's own log.
- **Compare and Merge Logs…** (replacing Merge Another Log): two logs compared QSO by QSO,
  listing QSOs only one has and the fields the same QSO has differently; add the ticked
  QSOs and copy the fields this log lacks (or replace differing ones), in one undo step.
- **QSL Sync (Upload, Confirmations)…** (replacing Upload…): each service's QSOs to upload,
  changed, uploaded, unsendable and confirmed, the last upload and download, with Upload
  and Download Confirmations.
- **Spots → More programs (Spothole)**: spots from dozens of programs (GMA, WWBOTA, ZLOTA,
  IOTA, HEMA, castles, lighthouses...) through spothole.app, with a program filter, every 2
  minutes as Spothole asks; SOTA is left out. Using a spot fills SIG and SIG_INFO (and IOTA,
  and GRIDSQUARE when known). Any program's references in SIG_INFO, and IOTA, now count as
  worked, and show on the Map under Other programs (Parks keeps to POTA and WWFF). The menu
  item is now Spots (POTA, WWFF, More)….
- **Contest…** in New QSO: ARRL Field Day, Winter Field Day or serial numbers. New QSO asks
  for the other station's exchange (CLASS and ARRL_SECT, or SRX), writes CONTEST_ID, the
  exchanges (STX_STRING, SRX_STRING, MY_ARRL_SECT) or the next STX, and warns of duplicates
  by the Field Day rule (once per band and mode: CW, Phone, Digital) and of a band, mode or
  repeater the rules don't count (ARRL Field Day 2026; Winter Field Day 2027: no 12, 17, 30
  or 60 m, no WSJT modes, direct contacts only). Export Cabrillo writes Field Day lines
  without reports.
- **Map (Grids, DXCC, Parks)…**: the log on a world map, offline (Natural Earth's land,
  lakes, rivers, borders and state lines, public domain): worked and confirmed grid
  squares, DXCC, hunted parks and your grid. Zoom (pinch, wheel, double-click, buttons) and drag around, with
  field and square names as you zoom in; point at anything to read it, click it to list
  its QSOs, double-click one to go to its record. Band and mode filters, PNG export.
- **Export… → QSL labels (PDF)**: a label per station for the cards to send (QSL_SENT R or
  Q), on Avery 5160, 5163 or L7163 sheets, then Mark as Sent (QSL_SENT Y and QSLSDATE).
- **LoTW Users** (Settings, off by default): ARRL's weekly list of LoTW users, shown in New
  QSO's lookup line, a Spots column and an optional Log Table column.
- **LoTW pre-flight**: the upload window checks each QSO's call, DXCC, grid, state, county
  and zones against the TQSL Station Location as TQSL does, and names a location that
  matches the ones it would refuse. Station Locations are read from TQSL's folder
  (`~/.tqsl` or `$TQSLDIR`); a station profile's TQSL location is used when none is chosen.

- **Station profiles**: named sets of your station's fields (callsign, operator, grid,
  state, county, rig, antenna, power, TQSL location), edited in their own window and chosen
  in New QSO's new **Station** popup.
- **Start Activation…**: a POTA (two-fers too), WWFF or SOTA activation in a new log named
  as the program asks, or the open log. New QSO opens on it, writes the activation's fields
  and your profile in every QSO, and shows the progress ("US-7929 today: 8 of 10").
  **Finish** opens Check Log and the export, and for POTA a button opens pota.app's upload
  page.

- **Check Log…**: every problem in one list, with its record, line, field and repair; the
  ticked repairs are applied together as one undo step. Repairs: a MODE that is really a
  submode (`USB`, `FT4`, `JS8`, `PSK31`… become MODE SSB, MFSK or PSK with that SUBMODE),
  a SUBMODE under the wrong MODE or without one, dates and times typed `2026-10-06` and
  `22:30`, FREQ written in kHz or outside BAND, BAND missing, lowercase calls and states,
  SAT_NAME without PROP_MODE SAT, a POTA record without STATION_CALLSIGN, a repeated
  field with the same value, a missing final `<EOR>`, a byte-order mark.
- New checks for what services expect: BAND when only FREQ is given (POTA reads BAND),
  upper-case calls and states, QSO dates in the future (POTA refuses them), PROP_MODE SAT
  with SAT_NAME (LoTW), and STATION_CALLSIGN or OPERATOR in POTA activation records.
- The **Record Panel** offers a problem's repair on a right-click.
- `adiflint --fix-all OUT` applies every repair, and each diagnostic line ends with its
  code (`[mode-is-submode]`).
- **Toolbar buttons** for New QSO, Log Table, Check Log and Spots, with light and dark
  icons.
- The **Record Panel** sums up the whole log under its title: problems, QSOs waiting for each
  upload service the log uses, and today's POTA activation.
- **Settings** gains **Your Station** (callsign and grid for logs that don't name them, used
  by New QSO, distances and the exports, and the logs folder), **Editor** (the options that
  were menu items) and **Keyboard Shortcuts** (where to assign them, with suggestions). The
  first run opens Settings with a welcome.
- **Export… → CSV** shows the log as it will be saved before **Save CSV…**.
- **More of ADIF 3.1.7 checked** (every rule verified against the specification text,
  2026-10-10; see [docs/ADIF_CONFORMANCE.md](docs/ADIF_CONFORMANCE.md)):
  - codes ADIF deleted are valid only for QSOs in their dates (§II.C): ARRL sections (`ON`
    until 2012-09-01, `GTA` and `NT` until 2023, `GH`, `NB`, `NS`, `TER` from 2023), the
    Kosovo region and Russian and Austrian districts; a single named replacement valid on
    the QSO's date is the repair (`GTA` → `GH`). Autocomplete no longer offers them.
  - REGION must belong to the record's DXCC entity (§III.B.21).
  - VUCC_GRIDS and MY_VUCC_GRIDS: two or four adjacent locators of 4 or 6 characters,
    agreeing with GRIDSQUARE (§III.A.1).
  - GRIDSQUARE_EXT after an 8-character GRIDSQUARE; one longer than 4 characters is cut
    to 4, as importers ignore the rest.
  - LAT and MY_LAT start with N or S, LON and MY_LON with E or W.
  - USACA_COUNTIES (two or more `state,county`) and CNTY_ALT (`NZ_Regions:...` items, each
    list name once, codes from ADIF's table).
  - QSL dates need the status that makes them valid (QSLRDATE when QSL_RCVD is Y, I or V;
    QSLSDATE when QSL_SENT is Y, Q or I; LoTW, eQSL and DCL alike; a missing status is N).
  - A note, once per file, when STATE, CNTY, MY_STATE or MY_CNTY lacks its DXCC (§I.E),
    and when a file has a header but no records (§IV.A.2).

### Changed

- **A shorter menu**: 28 commands instead of 39. **Import…**, **Export…** and **Enrich…**
  each open the window used last, with a popup at its top for the others (Import from:
  LoTW, QRZ.com Logbook, eQSL, CSV file, WSJT-X log file); the upload windows open from QSL
  Sync and switch with the same popup. Check Log replaces **Validate Now**; Sort
  and Organize's **Date and Time** button replaces **Sort Records by Date and Time**;
  colouring, autocomplete and counting characters moved to Settings → Editor, and
  "Validate .adi Files While Typing" is now **Check .adi Files While Typing**. Nextpad++
  keeps plugin shortcuts by menu position, so check any you assigned (Edit → Shortcut
  Mapper…).
- Sort and Organize remembers a field order only when you apply one.
- A STATE or CNTY that isn't on its country's ADIF list is a warning, not an error, and says
  which country and lists its codes (Hungary's are counties such as `BP` and `PE`). These
  usually come from callbooks: QRZ.com Logbook copies the other station's profile, such as
  `H` for Hungary. Check Log offers to remove one, unticked.
- Check Log groups a problem repeated in many records into one row (an option, on by
  default), and repairing the row repairs every record. New repairs: a placeholder such as
  IOTA `none` or GRIDSQUARE `-` is removed; a Field Day class in ARRL_SECT (`1D`) moves to
  CLASS; a retired code the specification names a replacement for (STATE `DF` for Mexico
  City) becomes the new one (`CMX`).
- Check Log names the field of every problem and shows a tick box only where there is a
  repair. The Record Panel's "to upload" counts a service only once something was sent to it
  (Y or M), not when a downloaded log merely says N.
- Check Log repairs TX_PWR and RX_PWR written with a unit (`30W` becomes `30`, `1.5kW`
  `1500`), as WSJT-X writes whatever you type in its power box.

### Fixed

- WWFF export files are named as WWFF asks, `KW9D @ KFF-1234 20261006.adi`: spaces around
  the `@`, a `/` in the call written as `-`, and an activation over consecutive UTC days in
  one file named for its first day (it was one file per day, `KW9D@KFF-1234 20261006.adi`).
- The LoTW window looked for TQSL's Station Locations only in
  `~/Library/Application Support/TrustedQSL`; TQSL keeps them in `~/.tqsl` on a Mac.
- Messages cited §II.B for data types, the section number in older ADIF versions; in ADIF
  3.1.7 it is §III.A.
- ANT_AZ and ANT_EL outside 0-360 and -90-90 were errors; the specification calls them
  import-only, to be normalized on export, so they are warnings with the normalized value
  as the repair (370 → 10, 100 → 80).
- `USERDEF01` was flagged for its leading zero; n only has to be a positive integer.
- An APP_ field that first appears without a type (so a MultilineString) and later with
  another type is now reported, as the specification forbids changing it.
- A latitude of 90 degrees with minutes, or a longitude of 180 with minutes, was accepted.

## [0.9.0] - 2026-10-09

### Added

- The **Log Table edits like a spreadsheet**. Click a cell and type, or press Return; Tab,
  Shift-Tab and Return move on, Esc cancels, and Left and Right move the active cell.
  Command-C copies the selected rows as tab-separated text with a heading row of field
  names (for Numbers or Excel); Command-V pastes cells, by field name when the text has
  that heading row, with rows past the end becoming new QSOs. Command-D fills down, Delete
  clears a field, Command-Delete deletes rows, **Add Row** appends a QSO with today's UTC
  date and time and the station's fields, and the heading menu can **Add Field…** as a new
  column or **Remove** a field from every record. A right-click menu on the rows offers
  the same. Each change is one undo step in the `.adi` file.
- **Sort and Organize…**: sort the records by up to three fields (ascending or descending;
  bands by frequency, dates and times in time order, numbers by value), and give every
  record the same field order without changing any data. One undo step; the choices are
  remembered. The Log Table's **Organize Log…** starts from its sort and columns, and the
  table now sorts bands by frequency and empty cells last. `adiflint --sort-by` and
  `--field-order` do the same from the command line.
- **Import from LoTW…, Import from QRZ.com Logbook…, Import from eQSL…**, grouped with
  Import CSV: download your QSOs from the site, add the ones the log lacks, and add the
  confirmation and its details to the ones it has, after a review (one undo step). LoTW
  returns every QSO you uploaded, confirmed or not; QRZ.com Logbook every record; eQSL its
  InBox, whose QSOs the log lacks are offered but not ticked, since they are the other
  station's records.
- [User guide](docs/USER_GUIDE.md), [CONTRIBUTING.md](CONTRIBUTING.md) and
  [SECURITY.md](SECURITY.md); the README is rewritten as an overview, with this changelog
  kept separately.

### Changed

- The **Record Panel** can be sorted: click a heading to order its rows by field name,
  value or problem (errors first), or **#** (a new column, the field's position) for the
  record's own order. Only the view changes, and the choice is remembered.
- The confirmation sources leave Enrich: **Enrich from LoTW Confirmations…**, **QRZ.com
  Logbook Confirmations…** and **eQSL Confirmations…** are replaced by the Import commands.
  Enrich keeps QRZ.com, HamQTH and Country Data.
- A confirmation from eQSL or QRZ.com Logbook upgrades a status that says it hasn't
  happened (EQSL_QSL_RCVD N, R, Q or I becomes Y; APP_QRZLOG_STATUS becomes C), as LoTW's
  already did.
- Using a spot runs New QSO's lookup, so the country and the park's history show at once.
- The About box describes the current features and links to the project page.

### Removed

- The radio connection: **From Radio**, **Follow the radio** and Settings → Radio
  (Hamlib `rigctld` and flrig). The old radio settings are dropped from `ADIFLint.ini`.

## [0.8.0] - 2026-10-08

First public release.

### Added

- **New QSO lookup as you type.** Country data (offline) fills DXCC, COUNTRY, CQZ, ITUZ
  and CONT from the call's prefix; QRZ.com or HamQTH add name, QTH, state and grid from
  your callbook account. A line under it shows distance and bearing from MY_GRIDSQUARE
  and what your logs say about the park, reference or summit.
- **WWFF spots** beside POTA spots, from spots.wwff.co, and a Worked column marking each
  spot NEW, worked or today.
- **WWFF and SOTA** in the Activation Tracker and the export: WWFF counts 44 QSOs per
  reference over all activations; SOTA counts distinct stations per summit and day.
  Files are named as each program asks (`KW9D@KFF-1234 20261006.adi`,
  `KW9D_W7A-AE-001_20261006.adi`).
- **Confirmations from QRZ.com Logbook and eQSL**, as two new Enrich sources.
- **Offline country data** from AD1C's Big CTY file (MIT licence), installed with the
  plugin, with **Update** in Settings to download the newest release.
- **Import CSV**, **Export Cabrillo** (Cabrillo 3.0) and **Fill DISTANCE from grid
  squares** in Bulk Edit.
- **Log Table** editing (double-click a value), column choice (right-click the headings)
  and a remembered sort.
- **Parks worked** (a hunter's tally) in the Log Summary.
- **TQSL certificate password**, kept in the Keychain and passed to TQSL with `-p`.
- **Command-line log tools**: `--sort`, `--dedupe`, `--csv`, `--from-csv`, `--summary`,
  `--cabrillo` and `--export pota|wwff|sota`.
- `tools/make-release.sh`, which builds the release zip and prints the plugin-list entry.

### Changed

- Menu items renamed: **POTA Spots…** is now **Spots (POTA, WWFF)…**, **POTA Activation
  Tracker…** is **Activation Tracker (POTA, WWFF, SOTA)…**, and **Export POTA Logs…** is
  **Export Activation Logs…**.
- **Time Shift** converts between UTC and a named time zone in either direction, using the
  offset in force on each QSO's date; skipped and repeated local times are listed and left
  alone. The fixed-amount shift remains.
- An uploaded QSO that you change becomes M (modified since upload), as ADIF prescribes,
  and is sent again; QRZ.com receives it with OPTION=REPLACE.
- The Log Table shows dates and times as 2026-10-06 and 22:30.

### Fixed

- The Log Table moved the editor's caret to the selected record whenever the log was
  re-checked while you typed.
- Table selections followed the row position instead of the record, so a refreshed spot
  list could fill New QSO with a different activator.
- Records without STATION_CALLSIGN split an activation in two and produced two export
  files with the same name.
- A park listed twice in MY_POTA_REF put the record in the export file twice.
- New QSO warned about a duplicate when working the same activator at another park
  (park-to-park), and treated `N0CX/P` and `N0CX` as different calls.
- Upload windows re-ticked QSOs you had unticked whenever the log changed.
- Table sorting treated `INF`, `NAN` and `0x…` as numbers.
- TQSL could run with no time limit; it is now stopped after 10 minutes.
- A CW spot left an earlier USB SUBMODE from the radio in New QSO.

## [0.7.0] - 2026-10-07

### Added

- **Log tools:** Log Table, Log Summary, POTA Activation Tracker, Export POTA Logs (one
  file per park and UTC day), Worked Before across a folder of logs, Bulk Edit, Time Shift
  by a fixed amount, Sort Records by Date and Time, Remove Duplicates, Merge Another Log
  and Export CSV. Every change is one undo step, and Bulk Edit and Time Shift preview
  every change first.
- **Radio in New QSO:** From Radio and Follow the radio, through Hamlib `rigctld` or flrig,
  read-only.
- **POTA Spots**, filling New QSO from an activator's spot.
- **Worked before** in New QSO, from the logs folder.
- **Uploads** to QRZ.com Logbook, LoTW (through TQSL), Club Log and eQSL. Each lists what
  would be sent and sends nothing until you press Upload; accepted QSOs get the ADIF
  upload-status field and date.
- Settings → Radio, with Test.

## [0.6.0] - 2026-10-07

### Added

- **New QSO Fields…**: choose and order the fields New QSO asks for, with each field's
  type and the description from the ADIF 3.1.7 specification, searchable by name or
  description. Station fields you hide are still copied from the last record unless you
  turn that off.

### Changed

- Field descriptions are generated from the ADIF specification's HTML, not its data
  export, so descriptions and notes no longer run together.

## [0.5.0] - 2026-10-07

### Added

- **Settings…**: one section per service, with Save, Test Sign-In and Remove. Accounts are
  kept only in the macOS Keychain.

### Changed

- Enrich is one menu item per source: Enrich from QRZ.com…, from HamQTH… and from LoTW
  Confirmations….
- The QRZ.com sign-in is sent as a POST, so the password is not in a URL, and messages
  QRZ.com sends back are shown.

### Fixed

- New QSO left a large empty area below its fields.

## [0.4.0] - 2026-10-06

### Added

- **Enrich Log**: add missing NAME, QTH, STATE, CNTY, GRIDSQUARE, DXCC and COUNTRY, zones,
  IOTA and continent from QRZ.com XML, HamQTH or LoTW confirmations, reviewed before
  anything changes. Portable and park-to-park records get only the name from a callbook.

## [0.3.0] - 2026-10-06

### Added

- **New QSO…**: a window for logging contacts one after another. Station fields carry
  over from the last record, date and time are UTC, duplicates are flagged, and each
  record is appended with correct lengths in the log's own layout.

## [0.2.0] - 2026-10-06

### Added

- Syntax colouring, Reformat (one record or one field per line), autocomplete of field
  names and values with automatic lengths, and the docked Record Panel.
- `adiflint --reformat records|fields OUT`.

## [0.1.0] - 2026-10-06

### Added

- Validation of `.adi` files as you type against ADIF 3.1.7, with marks you can hover to
  read, Next Problem and Previous Problem, and Validate Now.
- **Fix Lengths**, as one undo step, and **Count Lengths in Characters**.
- The `adiflint` command-line tool.

[Unreleased]: https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/compare/v2.0.0...HEAD
[2.0.0]: https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/compare/v1.10.0...v2.0.0
[1.10.0]: https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/compare/v1.9.0...v1.10.0
[1.9.0]: https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/compare/v1.8.0...v1.9.0
[1.8.0]: https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/compare/v1.7.0...v1.8.0
[1.7.0]: https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/compare/v1.6.0...v1.7.0
[1.6.0]: https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/compare/v1.5.0...v1.6.0
[1.5.0]: https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/compare/v1.4.1...v1.5.0
[1.4.1]: https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/compare/v1.4.0...v1.4.1
[1.4.0]: https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/compare/v1.3.0...v1.4.0
[1.3.0]: https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/compare/v1.2.0...v1.3.0
[1.2.0]: https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/compare/v1.1.0...v1.2.0
[1.1.0]: https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/compare/v1.0.1...v1.1.0
[1.0.1]: https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/compare/v1.0.0...v1.0.1
[1.0.0]: https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/compare/v0.9.0...v1.0.0
[0.9.0]: https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/compare/v0.8.0...v0.9.0
[0.8.0]: https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint/releases/tag/v0.8.0
