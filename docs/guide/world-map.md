# World Map

The World Map shows two things: where your log has reached, and who is on the air now that you still need.
Open it with **⌘1** in ADIF Lint's window, or from **Plugins → ADIF Lint → World Map**.

![The World Map in Log History: worked countries and grid squares shaded, the newest contacts listed below, award progress on the right](images/world-map.png)

*Your log on the map: quick views and layers on the left, contacts below, what you chose and your award progress on the right.*

| I want to… | Go to |
|---|---|
| See the states, countries or squares I've worked | [Where you've worked](#where-youve-worked) |
| Find a station I need and log it | [Who is on the air](#who-is-on-the-air) |
| Know when a rare station appears | [The watch list](#the-watch-list) |
| Get a beam heading | [The globe](#the-globe) |
| Work a satellite | [Satellites](#satellites) |
| See the grey line, the beacons or the aurora | [Propagation](#propagation) |
| Take a map and its POTA parks into the field | [Offline maps](#offline-maps) |
| Operate in the dark | [Night Mode](#night-mode) |
| Change the colours, or save a picture | [Make it yours](#make-it-yours) |

## Two ways to use it

Choose at the left of the toolbar:

- **Log History** looks back: what you worked, and whether it is confirmed.
- **On the Air** looks at now: the stations being spotted, and what each would add to your log.

Each remembers its own layers, colours and list, so you can switch back and forth. The Map in the
[Operating view](operating.md) keeps a separate set-up again.

## Where you've worked

In **Log History**, click a **Quick View** in the sidebar: grid squares, DXCC entities, US states, US counties, CQ or
ITU zones, POTA parks, IOTA groups or contacts. The number beside each is how many you've worked.
**Needs confirmation** keeps only the contacts nobody has confirmed yet.

![US states in Log History: confirmed states green, worked but unconfirmed ones orange, the rest still to work](images/map-states.png)

*Green is confirmed, orange is worked but not confirmed, and grey is still to work.*

**Click** a state, square or country to list its contacts below. **Double-click** a contact there to go to it in the log.

### Layers

To show several things at once, use the **Layers** card. Each layer has up to three boxes:

| Box | What it draws |
|---|---|
| **Worked** | Only what you've worked, in the map's colours |
| **All** | The whole layer: every state, zone, park or city |
| **Labels** | Names and numbers |

Right-click a layer's name and choose **Only This Layer** to see it alone.

POTA's parks and IOTA's groups come from lists you download once, in **Settings → Reference Data**. With them, the map
marks parks at their real places. Without them, a park you hunted is a triangle at the contact's grid square.

### Awards

The **Awards** card counts your progress toward DXCC, WAS, WAZ and, with 6 m or 2 m contacts, VUCC. It also counts US
counties, continents and parks. Click a name to see it on the map. The counts follow the filters, so choosing 40m shows
your progress on 40 m. Sponsors have more rules than a count can show, so check theirs before you apply.

## Who is on the air

Choose **On the Air**. The first time, the map starts fetching spots; they come from Spothole and PSKReporter unless you
change that in **Settings → Spot Sources**, where you can also add a DX cluster.

![On the Air: a station in Malta chosen, the line to it with distance and bearing, and why it matters on the right](images/map-on-the-air.png)

*Malta would be a new country for this log. The panel says why, how far and which way to point, and New QSO logs it.*

### Find one and log it

1. In the **Hunt** card, tick what you're after: **DX**, **POTA**, **WWFF**, **Grids** and more. With nothing ticked,
   every spot shows. The Spots panel shares these ticks.
2. Choose **Needed first**, or **Needed only** to hide what you already have.
3. Press **⌥⌘G**, **Next Opportunity**. The map chooses the best spot; press again for the next.
4. Read **Why it's interesting** in the panel on the right.
5. Press **⌘↩**, **New QSO**. The QSO panel opens with the call, frequency, mode and park filled in.

### On the globe

The spots work the same on [the globe](#the-globe). Tick **Lines from the spotters** in the **Spots** card to see who is
hearing whom.

![Live spots on the globe, with a line from each spotter to the station it heard](images/map-live-globe.png)

*Each thin line runs from a spotter to the station it heard. The dashed line is your path to the station you chose.*

### What the markers mean

| Marker | The station |
|---|---|
| Two red rings | is in a country you've never worked |
| Dashed blue ring | would be a new band or mode for its country |
| Orange ring | is in a country you've worked on this band, not confirmed |
| Green ring | is in a country confirmed on this band |
| Light blue tree | is at a POTA park you haven't hunted |
| Green tree | is at a POTA park you have hunted |

These are the colours when **Colour by** is set to confirmation. Markers fade as spots get older. Filters change only
which spots show, never what they mean: that always comes from your whole log.

### Which comes first

An opportunity's rank is the sum of what it brings:

| It brings | Points |
|---|---|
| A new DXCC entity | 100 |
| Something on your watch list | 60 |
| A new band for the entity | 40 |
| A new IOTA group | 30 |
| A new mode on the band | 25 |
| A new POTA park | 20 |
| An entity worked but unconfirmed on the band, from a station that uses LoTW | 10 |

While **POTA** or **Park-to-Park** is ticked, parks lead instead: stations you watch, then parks you haven't hunted, then
the other activators, then everything else. For DX in the order above, untick both.

### Who hears me?

Open **More Filters…** and tick **Show who hears**. Leave the callsign empty for your own. The map then shows the stations
that heard you, each with a line to it, from PSKReporter's reports.

### Where the spots come from

**Sources and Filters…** in the sidebar shows what each source is doing, and lets you choose which to show and how old a
spot may be. The Map only reads spots; it never sends one. A station that gave no location is drawn in the middle
of its country, with **≈** before its distance.

## The watch list

Put a call, a park, an island group or a country on the watch list, and its spots come first. Choose something on the map
and press **⌘D**, or edit the list with **Watch List…** in the sidebar.

A watched station has a star, and the **bell** in the toolbar turns orange when one is spotted. For stations, the bell
works only while the Map is open and spots are on. For [satellites](#satellites) you also get a macOS notification.

## The globe

In the sidebar's **Map** card, choose **Globe** as the projection and drag to turn it.

![The globe centred on the station, with a line to each contact, coloured by band](images/map-globe.png)

*Contacts coloured by band, with contact paths on.*

Centred on your station, a straight line outward is the shortest path, so it gives you the beam heading. The arched lines
in the picture are only for looks: turn off **Arch over the globe** in Map Display for the true straight ones.

The other projections are **Equirectangular** (grid squares as rectangles), **Mercator** and **Equal Earth** (true sizes).

### Moving around

| To | Do this |
|---|---|
| Move, or turn the globe | Drag, scroll with two fingers, or use the arrow keys |
| Zoom | Pinch, turn the mouse wheel, double-click, or press **+** and **−** |
| Go to your station | Click the house. Right-click it to make this view your Home |
| Fit your contacts, or the spots shown | Click the frame |
| See the whole world | Click the globe button, or press **0** |
| Go to a continent | Choose it under **Region** in the sidebar |
| Find a call, grid, country, park or satellite | Press **⌘F** |

## Satellites

Tick **Satellites** in the Layers card. Every amateur satellite appears where it is now and moves as you watch.

![Dozens of amateur satellites round the globe, each with a line down to the place under it](images/map-satellites-all.png)

*Each satellite stands above the place it is over. The green dots in the list are the ones above your horizon now.*

### One satellite

![The International Space Station chosen on the globe, with the circle it can be heard in, its track, and its next passes on the right](images/map-satellites.png)

*The ISS: the circle is where it can be heard now, and the dashed line is where it goes next.*

**Click a satellite** for its next passes over your grid, its frequencies, and whether operators have heard it lately. Then:

- **Show Its Passes** lists the next 24 hours: when it rises and sets, and how high it goes.
- **Watch** sends a macOS notification 10 minutes before a pass that reaches 10° or more, even with the Map closed.
- **Follow** keeps it in the middle as it moves.
- **New QSO** fills the QSO panel with its name and bands, and an FM satellite's frequencies. For a linear one, type
  the frequencies you used.

**The colour is the type**: blue is linear (SSB and CW), green is FM, orange is APRS, purple is other digital modes, and
grey sends only a beacon or telemetry. The chosen satellite is yellow.

**Its status** comes from operators' reports to [AMSAT](https://status.amsat.org) over the last three days, or from
satellite lists when nobody has reported. **Not heard lately** may only mean a repeater is switched off for now.

The map draws satellites three times higher than they are, so that low ones stand clear of the ground. For the real
height, choose **Settings → Map Display → Height over the globe → True to scale**.

Orbits are worked out on your Mac from downloaded data, so satellites work offline too, growing less exact as the
data ages.

## Propagation

![Night across the Americas, Europe and Africa, the grey line in gold, and the beacons sending now ringed](images/map-propagation.png)

*The night side, the grey line, and the NCDXF beacons sending at this moment.*

| Turn on | Where | What you see |
|---|---|---|
| **Day and night**, **Grey line** | Layers → Sun and propagation | The dark side of the Earth, and the band of dawn and dusk where long paths often open |
| **NCDXF beacons** | Layers → Sun and propagation | 18 beacons around the world, the ones sending now ringed with their frequency. Hear one, and the path is open |
| **Aurora** | Layers → Sun and propagation | NOAA's forecast for the next 30 to 90 minutes |
| **Space weather** | The toolbar | Solar flux, K and A from NOAA: orange in a minor or moderate storm, red in a strong one |
| **Heat map** | The Spots card, On the Air | Warmer where more stations are being spotted |
| **Band conditions** | The right-hand panel, On the Air | Each band's activity, and what is heard within 1,500 km of you |

Space weather fetches nothing until you click it and tick **Get space weather from NOAA SWPC**. The beacons follow a fixed
schedule that ADIF Lint works out itself, so one that is off the air still shows as sending.

## Offline maps

The world map is built in and always works offline. For a trip, add three downloads from **Settings → Reference Data**:

| Download | What it adds |
|---|---|
| **Offline map regions** | Streets, buildings, rivers and place names, from OpenStreetMap |
| **POTA parks** | Every park, with its name, at its real place |
| **Park outlines** | The parks' boundaries, one state or region at a time |

Once downloaded, all three work with no connection.

### Parks in the field

![Parks around Starved Rock, Illinois: hunted ones in the map's colours, the others purple, with their boundaries](images/map-parks.png)

*A park you've hunted takes the map's colours; the others are purple. The list has the distance and bearing to each.*

1. In the **Layers** card, tick **All** for **POTA**.
2. Zoom in. Names appear once 60 or fewer parks show, and boundaries as soon as they are big enough to see.
3. Click a park for its name, your contacts there, and how far it is.

At first, the parks you haven't worked show only for your own state or region. To choose others, open **More Filters…** and
click the button beside **POTA parks in**. Boundaries come from public land records, and some are matched by name: those are
dashed, and worth checking before you rely on them.

### Down to the buildings

![Downtown Springfield, Illinois, from a downloaded region: every building, with street names](images/map-streets.png)

*A region in full detail.*

### Download a region

![The Reference Data page of Settings: the region and detail to download, and Illinois installed](images/settings-regions.png)

1. In **Settings → Reference Data**, press **Manage…** beside **Offline map regions**.
2. Choose a US state, a country, or **The area shown on the Map**.
3. Choose the detail. **Detailed** has every street and building, **Normal** has more roads and towns, and **Basic** has
   main roads and towns.
4. Press **Check Size**, then **Download**. All of Illinois in full detail is 469 MB.

The detail appears as you zoom in past about 100×.

## Night Mode

Click **Night** in the toolbar. Every window turns red on black, the map and Nextpad++'s editor included, and stays so
until you click it again. Red light spares your night vision; turn down the screen's brightness too. The menu bar and your
other apps keep their own colours.

![The World Map in Night Mode](images/map-night.png)

*The same spots as above, at night.*

## Filters

The row under the toolbar filters by band, mode, date, confirmation, continent and satellite. **More Filters…** adds
countries, zones, states, counties, distance from you, and which stations' spots to show. Each filter it adds shows as a
tag; click the tag to remove it. **Clear** removes them all, and says how many are on.

If something you expect is missing, look at **Clear** first.

## The list

The tabs under the map list what you chose, the contacts, parks or spots in view, your newest contacts, Check Log's
problems, and your DXCC progress by band. Click a row to find it on the map. Click a column's title to sort, or right-click
it to choose the columns.

## Make it yours

- **Colours.** **Colour by**, in the sidebar's Map card, uses confirmation, band, mode, number of contacts, or year. The
  swatches under it change the palette, including one tested for colour blindness, a light one for printing and a red one
  that [Night Mode](#night-mode) uses.
- **Everything else** about the look is in **Settings → Map Display**: markers, lines, labels, legend, distance rings and
  satellite tracks. **Reset to Defaults** puts it back.
- **Save View…**, in the sidebar, keeps the layers, colours and filters as a Quick View of your own.
- **More room.** Hide the sidebar, the list or the right-hand panel with their toolbar buttons. **⌥⌘K**, **Focus Map**, hides
  all three, and brings them back.
- **The toolbar.** Right-click it and choose **Customize Toolbar…**
- **Pictures.** **Copy Map** and **Export PNG…**, in the toolbar's **More** menu (**⋯**), save the map as you see it.

## Keyboard

| Key | What it does |
|---|---|
| **⌥⌘G**, **⌥⇧⌘G** | Next and previous opportunity |
| **⌘↩** | New QSO with the chosen spot |
| **⌘D** | Watch what is chosen, or stop |
| **⌘F** | Find |
| **⌘L** | Centre on what is chosen |
| **]**, **[** | Next and previous row of the list |
| **⌥⌘K** | Focus Map, and back |
| **Escape** | Choose nothing |

Use these with the Map in front. In a document, Nextpad++ has its own commands on some of these keys. VoiceOver reads the
map, its legend and each spot, and its rotor has a **Spots** list.

## Good to know

- **A contact is missing from the map.** It needs a grid square or a latitude and longitude. A contact without either
  still counts for its country.
- **A pin isn't where the station was.** Callbooks often give a home address. ADIF Lint ignores a location that is far
  outside the contact's own grid square, and uses the grid instead.
- **Turning on Offline Mode** takes the Map from On the Air to Log History, and back when you turn it off.
- **What goes over the network**, and when, is in [Privacy and network](../reference/privacy-and-network.md).

Every option is in the reference: [the Map](../reference/map.md), [On the Air](../reference/map-on-the-air.md),
[satellites](../reference/satellites.md), and [offline maps and parks](../reference/offline-maps-and-parks.md).
