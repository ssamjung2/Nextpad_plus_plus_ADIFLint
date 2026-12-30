# The Map On the Air: reference

For the everyday version, see the guide: [World Map](../guide/world-map.md).

## Opportunities

Every spot that brings your log something is an opportunity, weighed by what it brings: a new DXCC entity (100), on
your watch list (60), a new band for the entity (40), an IOTA group you haven't worked (30), a new mode on the band
(25), a POTA park you haven't hunted (20), and an entity worked on the band but not confirmed there when the station
uploads to LoTW (10). A spot's score is the sum; equal scores go to the newest spot. A station you worked today on that
band and mode (a duplicate), and your own signal, are never opportunities. The spots list's **Why it matters** sorts in
this order, and Situation's **Wanted now** lists the best. **Next Opportunity** in the selected panel (**⌥⌘G** in the
Map; **⌥⇧⌘G** the one before) chooses the next one on the map, and logging a spotted station moves on to the next by
itself.

## Spots on the map

The **Spots** layer marks the stations spotted now, live, beside your log:

![On the Air: stations spotted now, the one chosen with its line from your station, and the selected panel with its facts](../guide/images/map-on-the-air.png)

- **All** fetches the spots and marks each station: a dot in a ring in its colour (see
  [Colours](map.md#colours): by confirmation, what the spot means for your log), solid for 10
  minutes and fainter as it ages. The ring's shape says it too, without colour: two rings for
  a new DXCC, a dashed ring for a new band or mode. A POTA activator (a spot of the POTA program) is POTA's
  badge instead, the tree in the spot's colour with the ring round it, so the stations
  calling from a park stand out from the rest. A station spotted on several bands has a
  marker for each band, from its newest spot. The stations that heard it, its spotters (up
  to 12, the newest first), are faint triangles: a cluster's spotters, RBN skimmers and
  PSKReporter's receivers. With PSKReporter, your own signal is a spot at your grid and
  the stations that heard it (up to 100) are its triangles; a triangle at your grid means
  your own station reported hearing someone.
- **Lines from the spotters**, in the sidebar's Spots card, draws a line from each spotter to
  the station it heard, while All is ticked.
  Without it, pointing at a spot (or clicking it) still draws its spotters' lines, and
  pointing at a spotter draws the lines to the stations it heard.
- **Labels** writes each station's call beside it in a tag edged in its colour, where there's
  room, with its mode, how long ago it was spotted and its signal report under it (Map
  Display chooses which, and can add its frequency and the time it was last heard). The spot
  you choose always has its tag, edged in your Mac's accent colour, with or without Labels, and a dashed line from your station to it, with the
  distance and bearing at its middle (a contact chosen gets the line too).

Where the spots come from is set in **Settings → Spot Sources** (see [Settings](settings.md)):
Spothole and PSKReporter at first, the DX cluster nodes you add, and ClubsOTA. Nothing is
fetched until you tick the Spots row's **All**, and only while the Map is open: closing the Map,
or unticking All, stops the polling and closes the nodes' connections. Nothing at all is fetched in
[Offline mode](settings.md#offline-mode).

A station is placed where the spot says it is: Spothole's place for it, or a grid in the
spot (a cluster node's, or the locator a PSKReporter receiver gives). Otherwise it is at the
country data's place for its call, often the middle of the country. A spotter is placed the
same way. A station without a grid or an exact place (Spothole's place is then its
country's too) has a rough distance: **≈** before it in the list, "about … (to its country's
centre: the spot gives no grid)" in its description, and the selected panel's **Grid** says
it is at its country's centre.

The layer's boxes are the **Spots** row under **Places** in the sidebar's **Layers** card:
**All** shows the stations spotted, **Labels** their calls. Spots are never "worked", so the
row has nothing under Worked. The sidebar's **Spots** card (On the Air) holds **Heat map**,
**Lines from the spotters**, **Sources and Filters…**, the refresh arrow and **Watch List…**.

**Sources and Filters…** chooses which spots show:

- **Newer than:** from 1 minute to 24 hours; 30 minutes at first. Every spot the sources have sent in that time shows,
  up to **Spots kept** (Settings → Map Display; no limit at first). How far back a source reaches is its own: Spothole
  sends the last 24 hours' spots when first asked (up to 1,000); PSKReporter, asked about a callsign (yours, or Who
  hears'), reaches back as far as Newer than when first asked (at least an hour, at most 24), then asks for the newest
  (asked around your grid square, the last half hour's); a DX cluster sends only what comes after it connects.
- **From:** Spothole, DX cluster (every node), PSKReporter, ClubsOTA and WSJT-X's decodes; the ones turned off
  in Settings are greyed out. With none ticked, or all, every source turned on shows.
- Which programs show is the hunt's: its ticks, in the sidebar's **Hunt** card (see [Spots](spots.md#the-spots-panel)).
- **Only DX: not** *your country* leaves out the stations in your own DXCC entity, from their
  callsigns. Yours is the entity whose land holds your grid (Settings → Your Station, else
  the log's most used MY_GRIDSQUARE), else your callsign's; the box names it. Alaska, Hawaii
  and Puerto Rico are DXCC entities of their own, so from the lower 48 they still show. On
  the Air starts with it off, and each set-up keeps its own; while it is on,
  a tag under the toolbar says so (click it to turn it off), and **Clear** turns it off. With
  **Who hears** on, or **Stations spotted** named (More Filters), those stations show whatever
  their country.
- **Settings…** opens Settings at Spot Sources.

Below them, the number of stations on the map and of spots received, and what each source
is doing ("Spothole: 42 new spots at 14:02 UTC (every 2 minutes)", "DX cluster: connected
to dxc.hamserve.uk:7300 as N0CALL."). The Map's band and mode filters and **More Filters**'
places apply to spots too; the dates and confirmation don't.

**More Filters…** has a **Spots** group for which stations' spots show (On the Air), each kept
until you clear it, each a tag under the toolbar while it is on:

- **Stations spotted**: only the spots of these stations, the ones on the air (a portable
  call, K1ABC/P, is the same station). Not with **Who hears**, which names its station: the field is dimmed while
  it is on.
- **Heard by**: only the spots these stations made, that is what they heard: a DX cluster
  spotter, a Reverse Beacon skimmer (W3LPL is W3LPL-#), a PSKReporter receiver. With
  **Stations spotted** too: those stations as these heard them.
- **Who hears** (**Show who hears**, with a callsign; empty means yours, from Your Station)
  turns the spots around: the stations that heard it, each where it is with a line to it (up
  to 100), as on PSKReporter's map: who is hearing you. The other filters apply to those stations: More Filters'
  places (a continent, a country, a zone) keep the ones there, and Newer than, the sources, the band and the mode the
  reports. While it is on, PSKReporter is asked about that callsign (the reports already in stay). Typing a callsign
  turns it on.
- **Sources**: the same boxes as Sources and Filters' **From:**, kept together.

The round arrow beside **Sources and Filters…** refreshes them now, as far as each source allows:
Spothole is asked again unless it was asked less than a minute ago, PSKReporter only once 5
minutes have passed since it was last asked (it asks for no more), and a DX cluster waiting
to reconnect connects at once; a connected cluster sends its spots as they come anyway. The
status bar says what each source did.

Click a spot for what it is, in the selected panel (see [the selected panel](map.md#the-selected-panel-and-the-situation)): "K1ABC on 14074 kHz FT8 at POTA US-1234
(a park's name), spotted 3 minutes ago by W1AW (Spothole); worked on other bands.", with the
spot's signal report and how many spotters heard it, its comment, and the distance and
bearing from your grid (Settings, else the log's most used MY_GRIDSQUARE). **New QSO** in
the selected panel (or **New QSO from Spot**, **⌘↩**) fills the QSO panel from it as the Spots
panel does: CALL, FREQ,
BAND, MODE and the program's reference, or GRIDSQUARE when a cluster or PSKReporter spot
gives the station's grid. Click a spotter for the stations it heard ("W3LPL-#, a spotter:
heard 3 stations: JA1XYZ 20m, …"). Signal reports come from RBN skimmers and PSKReporter;
Spothole has no field for them, so they are read from its spots' comments ("CW 20 dB 25
WPM").

With the selected panel hidden (the button at the right of the toolbar), a click on a spot or
a spotter opens an information box at the bottom right of the map instead, with everything
known about the station:

- **A spot:** frequency, mode and band; what it means for this log; the program and its
  reference, the reference's name and POTA's location; when it was spotted (UTC, and how long
  ago); the comment; the signal report; the distance and bearing from your grid; whether it is
  in this log; the grid; the country, continent and CQ and ITU zones; the position, and where
  it came from (its grid, the spot, or the country's from the country data); the source (for
  Spothole, where it had it from: a cluster, the RBN, POTA…); and the stations that heard it,
  each with its report and how long ago (15 of them, then how many more).
- **A spotter:** whether it is an RBN skimmer, its grid, position, country, continent, zones
  and distance, and the stations it heard, with band, mode, report and age.

The box follows the spot as new spots come in, and goes when you click anywhere else.
VoiceOver reads it as the map's value.

The Map only reads spots. ADIF Lint sends one only when you ask, when you log a QSO ([Spotting a
QSO](qso-panel.md#spotting-a-qso)): a post on the DX cluster you're connected to, or POTA's
spot page in your browser. It doesn't report to PSKReporter or upload what Sync Activity hears;
PSKReporter's reports of your own station come from the programs you run that upload to it
(WSJT-X and others).

## The contact you are logging

While the QSO panel is open, the Map marks the contact in it, until you log it: a ring with its call
on a tag beside it, over the other marks. It is drawn in the map's own black and white, so it reads in
every palette; by Night it is red.

- **Where:** the place the Static Map shows (see [The Static Map](panels.md#the-static-map)), so the two never
  disagree. The marker moves as the place gets better: from the call's country as you type it, to
  the callbook's place when it answers, to the park when you type it.
- **About:** when only the call's country is known, the ring is dashed and empty, the tag is hollow,
  and it reads "about" before the call. You can tell the two kinds apart without colour.
- **Out of view:** once the contact has settled (the lookup has answered, or you leave a field of the
  QSO panel; with Look up off, when you pause in typing the call), the map moves until the marker is a little
  inside its edge, clear of the legend and the zoom buttons. It moves only as far as it must and keeps
  its zoom; the globe turns the short way round. There is no animation. A contact in view already
  leaves the map still, and no key you type moves it. If you stop part way through a call, that part
  is looked up, as always, and the map may go to its country.
- **The map stays yours:** it never moves while you drag, zoom or press on it, and once you move it
  away it isn't pulled back for the same place. Choosing a workflow or a Quick View moves nothing.
- **Point** at the marker for what it is, how its place is known, and the distance and bearing from
  your station. **Click** it to see it in the selected panel, with its position and DXCC entity.
  VoiceOver reads the same words, and a press chooses it.
- **The legend** explains the marker while the QSO panel is open.
- **After Log QSO** the marker goes, and the QSO is on the map like any other contact. If the Map's
  filters hide that QSO (another band, say), nothing stands in for it.
- **To turn it off,** untick **New QSO** under **Places** in the Layers card. It is on at first, and no
  workflow, Quick View or hunt turns it on or off. While it is off, the map never moves for a contact.

## Space weather and propagation

![The Map with space weather, the aurora, the grey line and the NCDXF beacons](../guide/images/map-propagation.png)

**Space weather**, at the right of the toolbar, shows the solar flux, the planetary K index and
the A index from NOAA's Space Weather Prediction Center (SWPC, public domain), such as "SFI 101
· K 2- · A 11", orange during a minor or moderate geomagnetic storm (G1 or G2) and red from G3.
Nothing is fetched until you click it and tick **Get space weather from NOAA SWPC**; from then
on it asks every 15 minutes while the Map is open, and never in [Offline mode](settings.md#offline-mode).
Its popover also has the X-ray flux as a flare class (B3.7), NOAA's scales now (radio
blackouts R, solar radiation storms S, geomagnetic storms G), the K index of the last 24 hours
as bars, when each was measured, **Refresh**, and a link to SWPC. The A index is the last whole
day's (today's is still being counted). Band conditions shows the indices too.

In the sidebar's **Sun and propagation**:

- **Aurora** shades NOAA SWPC's OVATION aurora forecast (30 to 90 minutes ahead): faint green
  where there is a small chance of seeing aurora overhead, through yellow, to red where it is
  likely. SWPC gives no unit for its values; the map reads them as that chance in percent, from
  5%. Ticking it fetches the forecast (about 900 KB) every 15 minutes while it shows.
- **NCDXF beacons** marks the 18 beacons of the NCDXF/IARU International Beacon Project. They
  take turns on 14.100, 18.110, 21.150, 24.930 and 28.200 MHz: each sends 10 seconds on a band
  (its call in CW, then four dashes at 100 W, 10 W, 1 W and 0.1 W) and moves up a band, so each
  band hears all 18 every 3 minutes, 4U1UN first on 14.100 MHz at the top of each 3 minutes. The
  ones sending now are ringed in their band's colour with the frequency (only the band filter's
  band when it is one of the five), and the legend lists them. Click a beacon for when it sends
  next on each band, its place and its distance. The timing is computed, nothing is fetched;
  some beacons can be off the air: see [ncdxf.org/beacon](https://www.ncdxf.org/beacon/) for
  their status.

**Heat map**, in the sidebar's Spots card (On the Air), shows the spots the filters keep as warmth: where many
stations are spotted now, the map is warmer, so a band's openings show at a glance.

## The watch list

Put on it the stations you want to know are on the air: calls, references (a POTA park such
as US-1234, an IOTA group such as EU-005, any program's) and DXCC entities. A call matches
with or without a prefix or suffix (VE3/K1ABC/P is K1ABC). Add one with **Watch** in the
selected panel or **Watch** in a row's right-click menu, or edit the whole list with **Watch
List…** in the sidebar's Spots card (the entities' names are completed as you type). When one is
spotted:

- it shows when the hunt's **Watch List** is ticked, with the others;
- its call has a star on the map, its row a star in the list (the **★** column), and it comes
  first under **Sort: Best opportunity**; **Why it matters** begins with **Watched**, and the
  selected panel says **On your watch list**;
- the **bell** in the toolbar counts it. The bell is orange when one was spotted since you
  last opened it, or when the feeds have sent nothing for 15 minutes; click it for the
  stations (choose one to show its spot, On the Air), the feeds' state when they went quiet, and
  **Edit Watch List…**.

The bell works while the spots are on, and only inside the Map: ADIF Lint sends no
notifications.
