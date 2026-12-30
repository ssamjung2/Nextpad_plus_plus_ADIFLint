# The Interactive Map: reference

For the everyday version, see the guide: [World Map](../guide/world-map.md).

Live spots, the watch list and space weather are in [On the Air](map-on-the-air.md), the satellites in
[Satellites](satellites.md), and downloads in [Offline maps and parks](offline-maps-and-parks.md).

The Interactive Map is called "the Map" here.

**Map & Explorer...** opens the **World Map** view (⌘1), which draws the open log on a world map, offline, over
[Natural Earth](https://www.naturalearthdata.com)'s maps (public domain; 1:110m for the whole
world, 1:50m zoomed in, and 1:10m from 12× down to city level): land, lakes, rivers (the
largest at first, smaller ones as you zoom in), country borders, state and province lines
from 2.5×, and towns' built-up areas at 1:10m. Every choice is remembered.

![The World Map view in Log History: worked countries and contacts, with the sidebar and the selected panel](../guide/images/world-map.png)

The Map has two ways of working, chosen at the left of its toolbar:

- **Log History** reads the log: what you worked on each layer (grid squares, countries, US
  states and counties, zones, POTA parks, IOTA groups), confirmed or not, for looking back
  and planning.
- **On the Air** shows the stations spotted now, and which of them your log needs: a new DXCC,
  a new band or mode for an entity, a new park. The **hunt** chooses which spots show: the same
  ticks and **Needed** as the [Spots](spots.md#the-spots-panel) panel, one hunt everywhere, in the sidebar's **Hunt** card.

Each keeps its own layers, colours, list and Quick View: switch and come back,
and each is as you left it. The first time, On the Air shows the spots and their list, with the
countries and parks you worked shaded and the grey line on.

**Two set-ups.** The Map keeps one set-up in the **World Map** view, for exploring, and another
in the **Operating** view, for operating. Each has its own workflow, Quick
View, layers and colours: changing one leaves the other alone. The Map in its own window (its
frame's **Open in New Window**) keeps the set-up of the view it came from. The Logbook and
Activation views don't hold the Map.

## What is where

The World Map view, from the top (the Map in a window of its own, by **Open in New Window** in its **More** menu, has the same):

- **The toolbar**, in the window's title bar, after the view switcher (in its own window, after the title, **Interactive
  Map**, with the log under it), in the order Apple's guidelines give: at the left the **sidebar** button (beside the sidebar it shows or hides),
  **Log History** or **On the Air**, and **Mode** (below); at the right **Space weather** (see
  [Space weather and propagation](map-on-the-air.md#space-weather-and-propagation)), the **bell** (see
  [The watch list](map-on-the-air.md#the-watch-list)), **Find** (a call, a grid square, a DXCC entity, a POTA park or a satellite: Return
  chooses it on the map, or offers a menu when several match; a call chooses your QSOs with it, and On the Air
  goes to the station's place (from the callbook, else from what is known); **⌥⌘F**, or **⌘F** in the Map; when the field
  is out of sight, it opens in a popover), **Offline** and **Night** (below),
  the **list** and **selected panel** buttons, and **More** (**⋯**): **Save View…** (as under the Quick
  Views), **Copy Map** (the map as Export PNG would save it, on the clipboard, to paste into a message or
  document), **Export PNG…**, **Focus Map** (the map alone: the sidebar, the list and the selected panel hidden;
  again, the ones it hid come back), **Map Display…** (Settings at its Map Display page), **Panels** (**Show** or
  **Hide** each of QSO, Log Table, Spots, Static Map, QSO Details, “Elmer” Operating Aids and
  Clocks; the Operating view's toolbar has their buttons) and **Interactive Map Help** (the user guide, in your
  browser). In a narrow window space weather and the bell go into the toolbar's **»** menu last.
  - **Mode**: **CW**, **Phone** (SSB, FM, AM and digital voice), **Data** (FT8, FT4, RTTY and the other data modes) or
    **All** keeps the QSOs and spots in that group; the filter bar's **Mode** then offers the exact modes in it, to narrow
    further. On the Air it is the hunt's mode: the same switch as the Spots panel's mode and the **Mode** of the Operating
    and Activation views' toolbars, so choosing it in one lights it in the others (and puts that mode in the QSO panel, as
    theirs does). In Log History it is the Map's own, kept apart. **Clear** counts it and sets it back to **All**, and
    **Save View…** keeps it.
  - **Offline** and **Night**: the same switches as Settings → General, the ADIF Lint menu and the other views' toolbars,
    each lit while on. On the Air needs the network, so turning **Offline Mode** on while the Map is On the Air takes it to
    Log History, and the line under the map says “Offline: Log History until you're back on line”; turning it off brings On
    the Air back, unless you chose a workflow yourself meanwhile. The Map in the Operating view does the same.
  - **Arrange it as you like**: right-click (or Control-click) the toolbar and choose **Customize Toolbar…**
    (in the ADIF Lint menu's **Interactive Map** too), then drag items in, out or along, or drag the default set
    back. Besides the default items it offers **Projection**, **Labels**, **Layers** and **Region** (each a menu, as in the map's
    right-click), **Legend** and **Heat Map** (each lit while it shows; a click turns it off or on) and **Filter Bar** (as an
    Operating frame's **Filters**); none of them is there at first. It is kept, one arrangement for the World Map view, the Map's own window and its frame in the Operating view;
    **Reset to Defaults** in Map Display puts it back as it came. Mode, Offline and Night are added once to an arrangement
    you kept before they came; take one out and it stays out. In the Map's own window **Hide Toolbar** (⌥⌘T), in
    the ADIF Lint menu's **Interactive Map**, hides it, and everything it does is still in that menu.
  - **The sidebar, the list and the selected panel** slide as they are hidden and shown (at once when **Reduce
    motion** is on in System Settings, Accessibility), and the map then reaches the window's edges. Drag the line
    between two to size them: the map keeps a least width, and past it the sidebar narrows to make room. The
    window can be made as small as what it shows needs.
  - **In the Operating view**, the Map's frame has one row at its top in place of the toolbar: the same
    controls in the toolbar's order, as you arranged it (but not Mode, Offline and Night: the Operating view's own toolbar
    has them), with **Filters** after **Log History** or **On the Air**, and its own
    **More** (a chevron in a circle, beside the frame's own **⋯**), which also lists what the frame is too narrow to show. The
    filter bar is under the row, as under the World Map view's toolbar. **Filters**, lit while the bar shows, hides or shows it;
    hidden while filters are on, it says how many (**Filters (2)**) and its tooltip which.
- **The map's right-click** (or Control-click) away from a marker: **Map Views** ▸, ready-made sets of layers (**DX**, **POTA**,
  **Satellites**, **Grid Squares**, **CQ Zones**, **IOTA**, **Propagation**, **My Contacts**, then your own Quick Views): choose one and
  the layers change to it, the others off. On the Air, those with spots also set the hunt's ticks, which the Spots panel shares, so
  that DX shows DX spots and POTA shows POTA's. Your filters, cities and projection stay. Then the **layers**, each ticked as the sidebar's **Layers**
  card ticks it (choose one to turn it on or off); **Labels** ▸, the same for their names; **Sun and Propagation** ▸ (Day and
  Night, Grey Line, Aurora, NCDXF Beacons); **Projection** ▸; **Region** ▸ (the whole world or a continent); **Show Filter Bar**
  or **Hide Filter Bar**; and **Map Display…**. The ADIF Lint menu's **Interactive Map** has each of them too.
- **Under the toolbar**, the
  filters (band and mode, which say **Band:** and **Mode:** while they filter; in Log History the
  dates and confirmation; On the Air how new the spots are and from which source, as in
  Sources and Filters; and the continent; the band is the Spots panel's band strip too),
  **More Filters…**, and **Clear**, which says how many filters are on and lists them in its
  tooltip. **Hide Filter Bar** (in the Interactive Map menu, the map's right-click and an Operating frame's ⋯ menu) hides
  it wherever the Map is, and **Show Filter Bar** brings it back; its filters stay as they are. A filter the
  filter bar can't show (a line of More Filters in use, such as its places, the distance or
  the records, but not the continents; On the Air, the dates and confirmation, which spots don't
  follow) is a tag beside it: click the tag to remove that filter. **Clear** leaves the hunt as it is
  ticked. What a spot means (a new DXCC entity, a new band or mode for one, a park you haven't hunted) is always your
  whole log's: the filters choose only what shows, so with 40m alone a spot of an entity you worked on 20m is a new band,
  not a new DXCC entity.
- **The sidebar**, on the left, in cards. Click a card's heading (or press Space on it) to
  close or open it; its chevron points right when it is closed and down when it is open.
  Closing a card or a group hides only its controls: what is ticked or chosen in it stays
  as it is.
  - **Quick Views**: in Log History, the whole log and each layer, with how many you worked
    (the tooltip adds how many are confirmed). Choosing one shows that layer's worked areas
    among all of it; **All QSOs** goes back to squares, countries and parks. **Needs
    confirmation** keeps the QSOs not yet confirmed by card, LoTW or eQSL (it sets the
    toolbar's confirmation menu to **Not confirmed**, and another Quick View sets it back).
    On the Air the card is the **Hunt**: the Spots panel's ticks (**DX**, **POTA**, **WWFF**,
    **Grids**, **Park-to-Park** while your activation runs, **Watch List**) and **All**, **Needed
    first** or **Needed only**, the same everywhere: tick one here and the Spots panel ticks it too.
    Nothing ticked shows every spot. **Save View…** under them keeps the layers, colours and filters
    as they are (and On the Air the hunt) as a Quick View of your own in that workflow, after the
    others; right-click one of yours to remove it.
  - **Spots** (On the Air): **Heat map** (see [Space weather and
    propagation](map-on-the-air.md#space-weather-and-propagation)), **Lines from the spotters** (see
    [Spots on the map](map-on-the-air.md#spots-on-the-map)), **Sources and Filters…**, refresh, and
    **Watch List…** (see
    [The watch list](map-on-the-air.md#the-watch-list)). The layer's own boxes are the **Spots** row of
    **Layers**, as every layer's are.
  - **Layers**: a row for each layer, the **Spots** layer's too (see
    [Layers](#layers-worked-all-and-labels)), then
    **Contacts** (QSO markers, contact paths, your home station), **Sun and propagation**
    (the grey line, day and night, the aurora and the NCDXF beacons) and **Base map**
    (**Terrain**, subtle or strong; see [Map Display and export](#map-display-and-export)).
    Each group (**Worked areas**, **Programs**, **Places**, **Contacts**, **Sun and
    propagation**, **Base map**) is a card of its own inside the card, closing on its own
    with its heading.
  - **Map**: **Map Presets** quickly switches to the world, your Home View, a globe from Home,
    or a continent in Equal Earth. **Region** zooms to a continent without changing the current
    projection. The five larger palette swatches are one-click choices; hover for their
    descriptions. **Colour by** and the projection pop-up also explain their choices on hover.
- **The map**, with the zoom buttons at its top left: **+**, the zoom, **−**, then
  **Home**, **Fit Log** and **World** (see [Moving around](#moving-around)). The legend is
  at its top right (drag it to another corner; Map Display can choose the corner or turn it
  off), a distance scale at its bottom left; a map lower than its room sits at the top.
- **Under the map**, [the list](#the-list-the-qsos-chosen-and-whats-in-view), its tabs
  saying how many each has.
- **On the right**, the selected panel, in cards as the sidebar is: **Selected** and
  **Situation** (see [the selected panel and the situation](#the-selected-panel-and-the-situation)),
  **Awards** (in Log History; see the same section). The Map's display settings are in the Settings
  window, on its Map Display page (see [Map Display and export](#map-display-and-export) and
  [Settings](settings.md)).
- **The status bar**, under the map: what the map shows, then what is under the pointer (or a
  hint for the workflow you're in). In Log History, the QSOs and the dates they span; On the Air, the
  stations spotted and when a feed last brought spots. While the filters keep fewer, it says
  how many of how many, such as "40 of 257 QSOs on the map". On the Air a symbol before it says how
  fresh the spots are: a green tick when the newest is less than 15 minutes old and every source
  you turned on is answering; an orange triangle when the spots are older or a source's last
  request failed (then named, such as "DX cluster not answering", or "Offline Mode: nothing is
  fetched"); a grey minus with spots off.
  Point at it for what each feed did and when; click it for Sources and Filters. The time is
  when a spot source last brought spots. At its right, your callsign, the log and its QSOs, and **QSL synced**:
  when your log's confirmations were last downloaded (the latest of LoTW, QRZ.com and eQSL; a click opens
  Uploads & Confirmations).

Drag the dividers to give the sidebar, the list or the selected panel more room. Every
choice, the cards and groups open or closed and where the dividers were left are remembered.

### Moving the cards

**Moving the cards.** The cards of each column can be put in the order you work in: the Map
card above Layers, Awards above Selected. Drag a card by its heading (a grip appears there
when you point at it; a line shows where the card will land, and the column scrolls when you
hold the card near its top or bottom). Or, without dragging, right-click (or Control-click)
the heading for **Move Up**, **Move Down**, **Move to Top** and **Move to Bottom**, or press
**⌥↑** or **⌥↓** with the heading focused (Tab reaches it with macOS's keyboard navigation
on); VoiceOver offers the same moves as actions on the heading and says the card's new place.
**Reset Card Order**, in the same menu, puts the column back as it was. Each column's order
is remembered. A card that isn't showing (Spots outside On the Air, Awards outside Log History) goes
with the card above it, and is where it was when it shows again.

## Layers: Worked, All and Labels

Each layer in the sidebar's **Layers** card has up to three boxes, in four groups
(**Worked areas**, **Programs**, **Places**, **Satellites**, each a card of its own, closed with its heading);
the Spots layer's boxes are in **Places**, with Cities (see [Spots on the map](map-on-the-air.md#spots-on-the-map)), and so
is **New QSO**, the contact you are logging, with one box, All (see [The contact you are
logging](map-on-the-air.md#the-contact-you-are-logging)). **Satellites** has All and Labels, with Tracks and Coverage areas under them (see
[Satellites](satellites.md)). **Legend**, at the top of the card and in the map's right-click, shows or hides the legend:

- **Worked** marks what you worked on that layer: the worked grid squares, countries, states,
  counties and zones shaded in the map's colours, the POTA parks you worked badged, the IOTA
  groups you worked filled in. Ticking Worked ticks the layer's All and Labels too, so the
  worked areas show among the rest; untick All to see only the worked ones, each with its
  own outline.
- **All** draws the whole layer (its overlay): every square, country, state, county, zone,
  park or group (see [Overlays](#overlays)).
- **Labels** names them: square and zone numbers, country names, state codes, county and
  city names, park references, IOTA references. Labels work while the layer shows: with
  Worked and All both unticked, the Labels box is faded.

**Others**, the last row of Programs (**Other programs**, its tooltip says), has a box of its own for
every other program's references at once (see [Contacts](#contacts)); its name is the menu of which.

Right-click a layer's name for its menu: its boxes, **Only This Layer** (it alone, with its
labels), and **Worked Areas' Shading**, how strongly worked areas are shaded.

Point at a shaded area for its QSOs, and click it to list them. The selected panel says where
each QSO's area came from, for example "WI: 12 QSOs (…); 10 by STATE, 2 by where the QSO
was".

## Worked areas

Where a QSO counts on each layer:

- **Grid squares**, from GRIDSQUARE and VUCC_GRIDS. QSOs without GRIDSQUARE count for
  DXCC but not for squares.
- **Countries (DXCC)**: each entity worked, from the call's prefix in the country data, its
  own land shaded: Alaska and Hawaii apart from the United States, Sardinia apart from
  Italy, the Canaries apart from Spain, England, Scotland, Wales and Northern Ireland each
  their own, and European Russia apart from Asiatic Russia. Which land is whose is worked
  out from the country file's name and place for each entity, over Natural Earth's map
  subunits. An entity with no land at this scale, or too small on screen to see (Jamaica on
  the whole world, the Vatican), is a dot, bigger with more QSOs.
- **US states** (for the United States, Alaska and Hawaii): the QSO's STATE, else where the
  QSO was (its LAT and LON or a 6-character grid inside a state's outline, or a 4-character
  square wholly inside one state).
- **US counties**: the QSO's CNTY ("WI,Dane"; "St." and "Saint", accents, and a trailing
  "County", "Parish", "Borough" or "Census Area" are matched either way), else where the QSO was, within its state.
- **CQ zones** and **ITU zones**: the QSO's CQZ or ITUZ, else where the QSO was, else the
  zone the country data gives its call.

**Map Display → Other areas** sets how strongly they are shaded.

## Contacts

The **Contacts** group, under the layers:

- **QSO markers**: a marker at each contact's own place (see
  [contacts and their places](#contacts-and-their-places)).
- **Contact paths**: a great-circle line from your station to each contact, in the
  colour of the contact's marker (see [Map Display](#map-display-and-export)).
- **Home station**: a star at each MY_GRIDSQUARE.

**Other programs** (**Others**, in the Programs group of the layers): its name is a list with a colour and
a count for each: WWFF parks, SOTA summits, IOTA islands, GMA, WWBOTA bunkers, HEMA, SiOTA
silos, WCA castles, ILLW and ARLHS lighthouses, MOTA mills, ZLOTA, WOTA, and any other SIG
in the log, each a diamond at the QSO's GRIDSQUARE. Tick the ones to show (**Show All**,
**Hide All**). Its box hides them all, and ticked again brings back the ones you had shown.
IOTA starts hidden: a callbook such as QRZ.com fills it in for every island station.

How they are coloured is **Colour by**, in the sidebar's Map card (see [Colours](#colours)).

POTA parks you hunted are triangles at the QSO's GRIDSQUARE while POTA's **Worked** box is ticked;
with POTA's park list downloaded, they get a badge at the parks themselves instead (see
[Overlays](#overlays)).

## Contacts and their places

**Contacts** puts a marker at each contact's own place: its LAT and LON, else a GRIDSQUARE
of 6 or 8 characters. A 4-character square is 100 km or more across, so **Grid squares**
shows those instead. QSOs at the same place share one marker. Point at one for the calls,
where the place came from and how far it is from home, or click it to list its QSOs.
**Map Display** (in Settings) chooses pins, dots or crosshairs.

LAT and LON are left out when:

- they are a placeholder for "unknown": 0°, 0° (as QRZ.com writes it, `S000 00.000` and
  `W000 00.000`), or the centre of grid AA00aa or JJ00aa;
- they are more than half a square outside the QSO's GRIDSQUARE. A callbook fills them in
  from the station's address, which is not where the station was when it worked portable,
  and the two can't tell which is right.

Then a 6 or 8 character grid places the contact, or nothing does; the situation counts
the LAT/LON left out. The grids AA00 and JJ00 are placeholders too, and are drawn nowhere.

## Filters

The toolbar's filters keep only some QSOs: a band, a mode, a time (the last 30 days, the
last 12 months, this year, a year in the log, or **Custom Range…**: from one day to another,
both included, as QSO_DATE has them in UTC; the menu then shows the range), and all,
confirmed or not confirmed QSOs (confirmed: QSL_RCVD, LOTW_QSL_RCVD or EQSL_QSL_RCVD Y or V).
The confirmation menu also has **Confirmed on LoTW**, **Confirmed by eQSL**, **Confirmed by
card** and **Not confirmed on LoTW**, each by its own field.

**More Filters…** keeps the QSOs in some places, near you, and of some kinds, in groups
(**Where**, **How far**, **Programs**, **Spots** (see [Spots on the map](map-on-the-air.md#spots-on-the-map)), **Which records**; band, mode, dates and confirmation
are in the toolbar). Within a line any of its values counts, and every line that has values
must match; **Clear These Filters** clears them all:

- **Continents** (the QSO's CONT, else the country data's).
- **DXCC**: countries by name, completed as you type.
- **CQ zones** and **ITU zones**: numbers, such as `3, 4, 5`.
- **US states** (`WI, IL`) and **US counties** (`WI,Dane; WI,Milwaukee`), by the QSO's
  state and county as [above](#worked-areas).
- **US regions**: the call areas (W1 to W0, KL7, KH6), the Census regions and divisions,
  and the ARRL divisions. California, New York and New Jersey are split between ARRL
  divisions, so for those a QSO counts by its ARRL_SECT.
- **POTA locations** (`US-WI, CA-ON`): the QSO's park's location.
- **Within** so many km (or mi, as the list measures) **of your station**: where the QSO
  was, else its grid square's centre, else its country's (the country data), measured from
  your station's grid (Settings, else the log's most used MY_GRIDSQUARE). The spots follow it
  too, and with the box below the POTA parks you haven't worked.
- **Records**: **Without a grid square** (to look up), **Possible duplicates** (the same
  call, band and mode within two minutes, as [Remove Duplicates](log-tools.md#remove-duplicates) finds them), or
  **With problems (Check Log)** (an error or warning from Check Log).
- **Also limit the POTA parks you haven't worked**: the POTA overlay shows only the parks
  in these places.

The toolbar's **continent** menu chooses one continent (More Filters can choose several).
The button shows how many of its lines are in use ("More Filters (2)…"), and each line in use
(other than the continents) is a tag under the toolbar that removes it when clicked; **Clear**
shows every QSO again.

**POTA parks in**, under Programs in More Filters, is the parks' own filter (see
[POTA parks in](#pota-parks-in-fewer-parks)).

## POTA parks in: fewer parks

POTA has tens of thousands of parks, and a map of several states is crowded with them.
**POTA parks in** (under Programs in **More Filters…**, under the toolbar) chooses where the parks you haven't worked show, on the map
and in the list under it; the parks you worked always show. Its button names the places
chosen ("US-IL…", "US-NJ, 1 county…", "everywhere…"); click it to change them:

- **Locations**: POTA's locations, as it names them: US states (`US-IL`), Canadian provinces
  (`CA-ON`), and the other countries' regions (`VK-NSW`, `DE-BY`, `GB-ENG`…). Type a few
  letters for the choices. With none, the parks show everywhere.
- **US counties** (`IL,Cook; IL,DuPage`): within a US state, only these counties' parks (by
  the county outline the park's place is in). A state with no county chosen keeps all its
  parks. The choices offered are the chosen states' counties (every state's when none is chosen).
- **Your Station's (US-IL)** goes back to the location your station is in (Settings → Your
  Station's grid: its US state, else the location of the nearest park), and follows your
  grid if it changes. **Everywhere** shows every park.

At first it is your station's location, so the map starts with the parks of your own state
or province. The legend says so ("not worked, in US-IL"). There are county outlines for the
US only, so elsewhere a location is the finest choice.

## Overlays

Each layer's **All** box (its overlay), and its **Labels** box its names or numbers (each works while
its layer shows):

- **Grid squares**: the Maidenhead grid's fields (20 × 10 degrees), and its squares (2 × 1)
  when zoomed in; labels `FN`, then `FN31`.
- **CQ zones** (orange) and **ITU zones** (blue), labelled with their numbers (see below).
- **Countries**: every country outlined, coasts and borders (Natural Earth), labelled with
  its name where the name fits inside it on screen. The faint land borders are always drawn.
- **US states**: state lines (Natural Earth), labelled with postal codes where a state is
  big enough on screen. Each state is its land: the Great Lakes are no state's, so Illinois ends
  at Lake Michigan's shore rather than running out to the Michigan line in the water.
- **US counties**: county lines (Natural Earth) from 2.5×, labelled with names where they
  fit; land only, as the states.
- **Cities**: 7,300 cities and towns (Natural Earth), the largest first and more as you zoom
  in, labelled with names where they don't run into each other. With counties labelled too,
  a city's name goes first and a county's name only where it is clear of the cities.
- **POTA**: POTA's parks, at the parks themselves, each a round badge with a tree in it, as
  on POTA's own map. With **Worked**, a badge marks each park you hunted (POTA_REF, or SIG_INFO
  with SIG POTA), filled in the map's colours (**Colour by**: band, mode, confirmation…)
  with a white tree and a white rim, and each park you activated (MY_POTA_REF, or
  MY_SIG_INFO) gets one in your station's colour with a star at its shoulder. The
  **All** puts a pale badge, its tree in the park colour, at each active park you
  haven't worked; a smaller one where more than 250 show, and a small dot where more than
  1,500 would. To see fewer, zoom in, or choose where with **POTA parks in** (below), or
  use **More Filters → Also limit the POTA parks you haven't worked**. Labels put each
  reference in a box under its badge
  (over it or beside it when another label or badge is in the way): the parks you worked
  always, the others once you are zoomed in to 250 or fewer, with their names under the
  references once 60 or fewer show. Point at a park for its name, location, your
  QSOs there and how far it is; click it to list the QSOs. References written before POTA
  renamed its programs in 2024 and kept the numbers (K-, G-, OA-, TG-, T7-, TA-) find the
  park under its new name (US-, GB-, PE-, GT-, SM-, TR-). Programs that were renumbered (the
  US territories, GI, GM and GW) and Canada's old VE- (now Venezuela's) don't, and stay at
  the QSO's grid as triangles. Download the park list first in Settings → Reference Data → POTA parks.

  With **Park outlines** downloaded for a location (Settings → Reference Data → Park outlines,
  under **Manage…**) and **Show park outlines on the Map** switched on there (it is at first), parks there are
  drawn as their outlines once they are a few points across: filled in the badge's colours
  for a park you worked (with Worked), outlined in the park colour for one you haven't (with
  All). Pointing anywhere inside a park finds it, and its description says where the
  outline came from. An outline matched by name (PAD-US's, for US parks) is dashed and says
  which PAD-US unit it is ("Outline: PAD-US, matched by name: Rock Cave State Natural Area"),
  so a doubtful one is easy to spot. The sources are credited at the bottom right of the map.
  To see the outlines without the badges on them, choose **Map Display → POTA parks →
  Parks with an outline: Outline only**: a park whose outline is big enough to see is then
  just its outline and its label; zoomed further out, where the outline would be too small,
  it gets its badge back.
- **IOTA**: IOTA's island groups, each the box of latitude and longitude IOTA gives it. The
  groups in the log's IOTA field are filled in (more strongly when a QSO is confirmed), the
  rest dashed; labels give each group's reference, and its name where the box is wide
  enough. Point at a box for its name and QSOs, click it to list them. The group list isn't
  included with ADIF Lint: download it first in Settings → Reference Data → IOTA groups.

The CQ and ITU zones come from HB9HIL's
[hamradio-zones-geojson](https://github.com/HB9HIL/hamradio-zones-geojson) (MIT; the files
Wavelog uses). Zone lines are approximate, across the sea in particular, and sources
disagree in places; the zone a QSO counts for is the one in its CQZ or ITUZ field.

## Colours

**Colour by**: confirmation (confirmed or only worked), band (the band with the most QSOs
in the square, in [PSKReporter](https://pskreporter.info/pskmap.html)'s colours, so 20m is
the same yellow as on its map), mode (CW, phone or data), QSO count (1, 2-4, 5-9, 10-24,
25 and more) or the year a square was first worked. The **legend** in the corner says what
each colour and marker means. Some of its entries can be clicked off and on again (faded
while off): the spots' kinds (new DXCC, new band or mode, worked, confirmed) or, coloured by
band, their bands; the POTA activators spotted; and the other programs (WWFF, SOTA, IOTA…,
as in **Other programs**). The spots stay hidden while the legend shows their entry.

Spots follow it too:

- **By confirmation**, what the spot means for your log, by the spotted station's DXCC
  entity (from the country data) on the spot's band: a **new DXCC** (an entity not in the
  log), a **new band or mode** for an entity you have worked, its entity **worked** on the
  band, or **confirmed** there. A station the country data can't place is grey. This is the
  one for chasing DX: the spots in the new-DXCC and new-band colours are the ones you need.
  A POTA activator's spot (the park's badge) is coloured by its park instead: **light blue**
  a park you haven't hunted, **green** one you have; what it means for your DXCC is in its
  ring's shape, as for every spot (two rings a new DXCC, a dashed one a new band or mode).
- **By band** and **by mode**, their own band and mode.
- **By QSO count** and **by year**, your QSOs with that call (grey: none).

Under the pointer, a spot's own ring turns, as two long dashes, while
its station shows in the status line (still with Reduce Motion on in the Mac's Accessibility
settings).

The spotters' lines take their spot's colour (Map Display can make them faint or grey),
and the spot's information box says what it means for the log ("For this log: new band for
Sov Mil Order of Malta (40m)"). The box is in the order you work a station: what to tune
(frequency, mode, band), why it is worth having, what to log (its park, reference and name),
how fresh the spot is (when, the spotter's comment, the report), where to point (distance and
bearing), whether it is in this log, then the facts of the place (grid, country, zones,
position), the source, and who heard it.

**Map Display** has five palettes: **Standard**, **Colour-blind safe**, **High contrast**,
**Light** for printing, and **Night (red)**. The sidebar's Map card has them too, a
swatch each (its sea, land, confirmed and worked colours): one click changes the map.

**Night (red)** draws the whole map, legend and labels too, in shades of red on black, as
bright as each part would be: red light keeps your eyes adapted to the dark at a night-time
operating position. The reds are the screen's own, with no green or blue in them. Turn the
screen's brightness down as well; the rest of macOS is outside the plugin's reach.

**Colour-blind safe** keeps markers apart for red-green (protan, deutan) and blue-yellow
(tritan) colour blindness on the dark map. By band it has seven colours of its own, chosen
from Paul Tol's, Okabe and Ito's and Petroff's colour-blind safe sets as the seven that stay
furthest apart, from each other and from the ocean and land, when those kinds of colour
vision are simulated (Machado et al., 2009). The log's seven most used bands get them, in
frequency order, counted over the whole log so the filters don't change them; any other band
is grey, and the legend lists those as "other bands". Confirmed and worked squares are sky
blue and orange (Okabe and Ito), DXCC dots white and vermilion, parks reddish purple, your
station yellow. There is room for about seven colours that everyone can tell apart.

## Projections and the globe

- **Equirectangular**: the grid as rectangles, the usual Maidenhead map.
- **Mercator**: familiar shapes, but the far north and south grow.
- **Equal Earth**: every area at its true size (Šavrič, Patterson and Jenny, 2018).
- **Globe from** your grid ("Globe from EN53"; **Globe** when there is no home): the Earth as
  seen from space (the orthographic projection), the side facing you only. Home is Settings → Your Station's grid, else the grid the log uses
  most in MY_GRIDSQUARE; with neither, the globe faces the middle of the squares worked.

On the globe:

- **Drag** to turn it in any direction: the surface moves with the pointer, and north stays
  up, so it stops with a pole in the middle. A two-finger scroll on a trackpad and the arrow
  keys turn it too (left looks west, up looks north).
- Zoom in for detail; zooming turns toward the pointer. **World** turns it back to home.
- A straight line from the centre is a great circle, so centred on home it gives the beam
  heading. The legend says where it is centred.
- Coasts, borders, the grid, overlays and lines to contacts stop at the horizon.

## Moving around

- **Zoom** with a pinch, the mouse wheel, Option and a two-finger scroll, a double-click,
  or the **+** and **−** buttons (at the map's top left) or keys, up to 1,024×, where a
  kilometre is some 30 points across, and on the globe out to 0.05×, the Earth small in the
  window with even the farthest satellites round it (a Home view set there opens at 1× on a flat map). **Home** (the house) puts your station in the middle
  at the zoom the map has, or goes to the view you set as Home (right-click it: **Set Home
  View to This**, and **Forget Home View (Your Station)** to go back to your station); **Fit Log** (the frame) zooms to the log's QSOs, and On the Air to
  the spots shown; **World** (the globe, or the 0 key) shows the whole world; and
  **Region**, in the sidebar's Map card, zooms to a continent (Africa, Antarctica, Asia,
  Europe, North America, Oceania, South America; the globe turns to face it). Fit Log,
  Region and the zoom buttons work on the part of the map the zoom buttons leave clear.
- The **distance scale** at the bottom left measures across the middle of the map, in
  kilometres or miles as the list's **mi** and **km** say.
- **Move** by dragging, a two-finger scroll on a trackpad, or the arrow keys (on the globe
  these turn it, and the place you grab stays under the pointer).
- While you move or zoom, the map's shading, grey line, aurora, worked areas and borders are
  drawn as you go, sharp. On a flat map the markers and lines move with the map and are drawn
  again when you pause a zoom or let go; while the globe turns they wait until you let go. With
  many layers on, the globe goes on at a lower rate, still sharp, just after you choose it (or
  change its look) and during a long turn, held arrow keys or a large pinch. The list under the
  map fills when you let go. The legend, the distance scale and the information box stay where
  they are.
- **Point** at a square, DXCC entity, contact, park or IOTA group to read what it is, its
  QSOs, and (for a square, contact or POTA park) how far it is from home and at what
  bearing, in the footer. **Click** it to list its QSOs (the list's Selected) and see it in
  the selected panel, and
  double-click one there to go to its record in the log. A click off everything (open sea, a
  square you haven't worked) chooses nothing, and so does **Escape**.

### Keyboard

Everything the Map's toolbar and its keys do is in the ADIF Lint menu too, under **Interactive Map**, with each key
beside its command. The commands act on the Map wherever it is, in its own window or ADIF Lint's window, and are
dimmed while it is closed or has nothing for them to act on.

| Key | What it does |
|---|---|
| **⌥⌘G**, **⌥⇧⌘G** | Next and previous opportunity. |
| **⌥⌘]**, **⌥⌘[** | The list's next and previous row, chosen on the map as a click would. With the map focused (click it), **]** and **[** do the same. |
| **⌥⌘F** | Find on the map (**⌘F** too, in the Map). |
| **⌘L** | Centre the map on what is chosen. |
| **⌘D** | Watch what is chosen, or stop. |
| **⌘↩** | New QSO with the spot chosen. |
| **⌥⌘K** | Focus Map, and back. |
| **⌥⌘T** | Show or hide the toolbar (the Map's own window). |

- With the map focused, **Return** fills the QSO panel from the spot chosen (or goes to the one QSO chosen), and
  **Escape** chooses nothing.
- Nextpad++'s own menus come first when you are in a document: there **⌥⌘G** is its Go to…, **⌘D** its Duplicate
  Line and **⌘F** its Find. In the Map they are the Map's.
- With macOS's keyboard navigation on (System Settings, Keyboard), Tab moves between the
  sidebar's, the list's and the panel's controls.
- **VoiceOver** reads the map as a group: its legend, a section for each layer, with a checkbox for each entry that a
  click turns off or on; the contact you are logging, while its marker is in view; what is selected; and what is under
  the VoiceOver cursor, named by its layer. The rotor has
  **Spots**: each spot in view, the best opportunities first, found by typing its call and chosen with a press.

## The list: the QSOs chosen, and what's in view

The list under the map (its button is at the right of the toolbar) can be made taller or
shorter by dragging the divider above it. Choose what it lists at its top; each tab says
how many it has, as the filters leave them:

- **Selected**: the QSOs of what you clicked on the map: a square, a contact, a DXCC
  entity's dot, a state, county or zone, a park, an IOTA group. **Double-click** a QSO to go
  to it in the log. A click on the map shows this list, unless the list shows that kind of
  thing already (a park clicked while it lists parks just chooses its row); **← Back to**
  beside the tabs goes back to what it listed.
- **Contacts**: the QSOs in view, by their LAT and LON, else their GRIDSQUARE, in the map's
  colours. Choosing one chooses its marker (with Contacts ticked) or its grid square.
- **Parks**: the POTA parks the map marks (with Worked, the parks you worked; with All,
  the others too, as POTA parks in and More Filters let them show), in their colours on the map.
- **Spots** (while the Spots layer shows): the stations spotted in view, in their colours
  (POTA's tree for a POTA activator), the best opportunities first (**Why it matters**, in
  the [opportunities'](map-on-the-air.md#opportunities) order; in POTA, the stations you watch, then the parks you haven't hunted, then the
  other activators). Choosing one chooses the spot, as a click on it does.
- **Recent**: the log's QSOs, as the filters keep them, the newest first. Choosing one finds
  it on the map; double-clicking goes to it in the log.
- **Issues**: Check Log's errors and warnings in the QSOs shown, a row each, with the
  record, call, date, kind, field and problem. Choosing one finds its QSO on the map;
  double-clicking goes to the problem in the log.
- **DXCC**: DXCC Progress, the entities worked, with their QSOs, bands worked and confirmed,
  and a column for each band from 160m to 6m and for CW, phone and data: **●** confirmed,
  **○** worked. Sort by name, most bands, most or fewest confirmed, most QSOs or nearest.
  Choosing one shows the entity on the map.

The lists in view show each row's distance and bearing (degrees from true north, a beam
heading); Contacts and Parks are nearest first at first.

- **Search** (over the table) keeps the rows with what you type in any column shown, or in
  the call, reference, name, park, country or grid: a call, `US-2`, `state park`. Under the
  table, beside where the list measures from and mi or km, **Within** keeps the rows within
  10 to 1,000 km (or miles) of it. In a narrow window the page size, Columns, the words
  "Nearest to:" and Within (when it is off) step aside, and Sort (a column's title sorts too).
  The note under the list says how many of how many are shown.
- **Columns**: right-click a column's title, or use **Columns** under the list, to show or
  hide columns. QSOs can show the record number, call, date, UTC, band, mode, grid,
  confirmation, country, state, county, CQ and ITU zones, park, distance and bearing; parks
  their reference, name, location, how you worked them, where their outline is from, grid,
  distance and bearing; spots their call, frequency, band, mode, **Why it matters** (new DXCC,
  new band, new mode, worked, confirmed, new park), age, time, program, reference, park,
  spotter, source, signal report, grid, country, comment, distance and bearing. Drag a
  title to move its column, its edge to size it. **Reset Columns** goes back to the list's own.
- **Sort**: the **Sort** menu over the table has the orders that matter for the list (for
  spots **Best opportunity** first, then newest, nearest, strongest signal, band, call; for
  QSOs newest, oldest, call, band, nearest, log order; for parks nearest, reference, name; for
  Issues log order, errors first, field, call), or click any column's title (again
  for the other way round). The pager under the table says which rows show ("Showing 1–50
  of 212").
- **Right-click** a row for its own menu: **New QSO** for a spot; **View QSO** for a QSO;
  **Go to Problem** and **View QSO** for a problem; **Center** and **Zoom to It** for a row the
  map can choose: a spot, a park, a DXCC entity, or a QSO in Contacts, Recent or Issues that has
  a place on the map (**Zoom to It** always zooms). A row in Selected is chosen on the map
  already, so it has neither. **Watch** or **Stop Watching**, with the call, park or entity
  ("Watch K1ABC"), is there for a spot, a park, an entity, or a contact made with one call.
- **Pages**: the list shows 25 to 500 rows a page (**50 a page** at first); the arrows go to
  the previous and next pages, and the line between them says which rows these are.
- **Nearest to** chooses where distances are measured from: **Your station** (Settings →
  Your Station's grid, else the log's most used MY_GRIDSQUARE), **Map centre**, or a **Grid
  square** you type (4, 6 or 8 characters). **mi** and **km** choose the units.
- **Click** a row to choose it on the map (as if you clicked it there: it shows in the
  selected panel); clicking something on the map chooses its row. **Double-click** a QSO in
  Selected or Recent to go to its record in the log, or a problem in Issues to go to its place in
  the log; any other row is zoomed right in to: a park's outline, where downloaded, a square,
  or a little round it.

The lists change as you move and zoom the map, and as spots come. Each list's columns, sort
and page size are remembered.

## The selected panel and the situation

The panel on the right shows what you clicked (pointing only describes it, in the footer):

- **Its name and kind**: a call and frequency, a park, a square, a DXCC entity, an area, a
  beacon, with a badge (**Live spot**, **QSO**, **DXCC entity**, **POTA park**, **NCDXF
  beacon**…) and a line under it (its entity, grid and distance, or its DXCC number and QSOs).
  A station's call or an entity's name has its country's flag before it (Map Display →
  Country flags).
- **Its facts**, each with its symbol. For a spot: the frequency in MHz with its band, the
  mode, the operator's **Name**, the signal (in dB, and who measured it: an RBN skimmer or PSKReporter), the spotter
  and how long ago (and how many others heard it), the DXCC entity, the grid, the program's
  reference and park, the source, continent, zones and distance. A fact the spot doesn't
  give says **Unavailable**. For a QSO: the operator's **Name**, its date and time, band,
  mode, grid, entity, whether it is confirmed, and its record (for several QSOs with one
  station at one place, the name only). For a beacon: when it next sends on each of its five
  frequencies.

  The **Name** is the NAME of your latest QSO with the call. A call not in your log is looked
  up in the callbook the QSO panel uses (**Look up**: QRZ.com or HamQTH), as its account that is
  switched on and usable in Settings, once per call while the Map is open: the panel says
  "asking QRZ.com…" and fills in when it answers ("not in your log or QRZ.com" when the callbook
  doesn't have it). With **Look up** off or on country data, with no usable account for the
  callbook, or in Offline Mode, nothing is asked and the Name says "not in your log".
- **Why it's interesting**, for a spot: on your watch list; a new DXCC entity, a band or mode
  new for the entity (or the entity worked, or confirmed, on the band); a park you haven't
  worked; whether the station uses LoTW (with the LoTW users list
  on, in Settings); how many of the stations that heard it are within 1,500 km of you; and
  your QSOs with the call (on which bands, since when, confirmed or not). A reason with an
  arrow shows more: a new DXCC the hunt's Needed only, a new park POTA's with Needed only; a band or mode the entity's
  row in the list's DXCC (the spot stays chosen); the stations near you Band conditions;
  your QSOs with the call the list's Selected; your watch list its editor.
- **Details** (closed at first): who heard the spot (how long ago, how strong, how far from
  you), your QSOs with the call, its references (with the park's name), and its entity
  (DXCC number, continent, zones).
- **New QSO** (for a spot) fills the QSO panel from it: CALL, FREQ, BAND, MODE and the program's
  reference, or GRIDSQUARE when the spot gives one. **Center** puts it in the middle of the
  map at the zoom it has. With one QSO chosen, **View QSO** goes to its record in the log.
  **Watch** puts the station's call (or the park's or IOTA group's reference, or the DXCC
  entity) on [your watch list](map-on-the-air.md#the-watch-list); it says **Watching** while it is on it.
  **Next Opportunity**, while there are opportunities, chooses the next one on the map
  (**⌥⌘G**). The **×** in the Selected card's heading hides the panel (the toolbar's button
  shows it again).
- Its description, and for a station its **DXCC entity in your log**: each band from 160m
  to 6m (and any other you worked it on) green when confirmed, orange when only worked, grey
  when not yet; the same for CW, phone and data; and your QSOs with the call.

The panel is a column of cards: **Selected** (what you clicked), **Situation** and **Awards**.
Each opens and closes from its heading. Drag a card by the grip at the right of its heading
(it shows while the pointer is there) to move it, or right-click the heading: **Move Up**,
**Move Down**, **Move to Top**, **Move to Bottom** and **Reset Card Order**. With the heading
focused, Option-Up Arrow and Option-Down Arrow move it too.

**Situation** keeps watch under it:

- **The log at a glance**: grid squares, DXCC entities, US states and POTA parks, worked and
  confirmed (a click on a name shows that layer in Log History); today's QSOs; the QSOs without
  a grid. The tooltip on Today and No grid has the whole summary.
- **Wanted now**: the best of the [opportunities](map-on-the-air.md#opportunities),
  up to six, as links. Click one to choose that spot on the map (and in the list).
- **On the air** (in Log History, with spots on): the busiest bands, by stations spotted. With
  your grid set, **the sun at your station**: how high it is, when it next rises or sets, and
  when the grey line is over you.

**Awards**, a card of its own under Situation (in Log History, with a log in the Map), shows how far
the log, as the filters keep it, is toward awards whose rules were read from their sponsors on
2026-10-24, each with its count and a bar (point at a row for its rule and source):

- **DXCC**: 100 current entities confirmed by LoTW or a QSL card (eQSL isn't accepted), of
  340 (ARRL).
- **WAS**: all 50 US states, by LoTW or a QSL card (ARRL).
- **WAZ**: all 40 CQ zones confirmed (managed by N4BAA; its rules say which confirmations
  count).
- **VUCC 6m** and **VUCC 2m**, with QSOs on those bands: 100 grid squares, by LoTW or a QSL
  card (ARRL).
- Counts without a goal: **US counties** worked, of 3,077 (MARAC's USA-CA award counts worked
  counties on its honour system); **Continents** with a confirmed QSO, of 6; **IOTA groups**
  confirmed, with IOTA's list downloaded; **POTA parks hunted**.

A name shows its layer in Log History. The sponsors' rules have more (dates, bands, where you
operated from): check them before you apply.

**Band conditions** (On the Air, closed and opened with its chevron) tells how the bands are doing, from
the spots the Spots filters keep. It compares every band, so it ignores the band filter, and
says so while that is on ("Band conditions: every band, 20m in focus"). A line for the band in focus (the band filter's, else the
chosen spot's, else the one most heard near you), such as "20m: 23 stations spotted (EU 12, NA
8); heard near you: 7 stations, by 4 spotters within 1,500 km, best +18 dB; newest 2 min",
and a row for each band with its stations spotted, those heard within 1,500 km of you, and
the best report they gave. Click a band's name to show only that band (the band filter);
again for every band. With space weather on, the line ends with the solar flux and the K and A
indices.

**Recent spots** (On the Air) are the five newest, with their frequency, band, mode and age
(fainter after 15 minutes); click a call to choose its spot. **View all spots →** shows the
list's Spots.

## Map Display and export

**Map Display** is a page of Settings, under **Data & Display**. **Map Display…** in the Map's **More** menu (in its own
window) opens Settings at it; in the Operating view the Map's frame has **⋯ → Interactive Map Settings…**; **Interactive
Map → Map Display…** in the ADIF Lint menu does it wherever the Map is; and **Settings...** → **Map Display** does too. Its settings are in
groups, as on Settings' other pages, each heading saying what is chosen in it (such as "Dashed · Thick · Medium"
for the lines); each choice is a menu at the right of its name, or a switch for what is on or off. A choice that
can't be used now is dimmed, and the line under its name says why: Contact paths or Show Spots off in the Map's
sidebar, no park outlines downloaded, Day and night and Grey line off, no grid yet, or Night Mode on. Each choice applies at once and is kept; **Reset to Defaults**, at the right of the page's foot, puts them all
back, and the Map's toolbar as it came (the layers stay as they are).

- **Colours**: the palettes above. While Night Mode is on it sets the Night (red) palette, and the line under
  **Palette** says so.
- **Markers**: size; shape **By layer** (DXCC entities as dots, POTA parks as triangles, the other programs as
  diamonds, as its tooltip says), **All circles** or **All squares** (contacts shown as dots then square too);
  contacts as pins, dots or crosshairs.
- **Worked areas**: grid squares solid, see-through or as outlines; other areas (countries,
  states, counties, zones) shaded lightly, medium or strongly.
- **Lines to contacts** (tick **Contact paths** under Layers → Contacts first): a great-circle line
  from your station (the QSO's MY_GRIDSQUARE, else home) to each contact (its LAT and LON,
  else its GRIDSQUARE at full precision, else its DXCC entity's centre), each pair once,
  in the colour of the marker at its end (the contact's pin, else its square, else its
  entity's dot). **Line** solid, dashed or dotted; **Width** thin, medium or thick;
  **Strength** faint, medium or solid. **Arch over the globe** (on at first) draws them on
  the globe as arches rising over it, higher the further they go and leaning to one side so
  they read as arches from above your station too, and over the horizon for contacts on the
  far side. They are for looks: the true path, and the beam heading, is the straight line
  you get with it off. The spotters' lines, and the path to the spot chosen, arch the same
  way (with Spots showing, the setting is there without Contact paths).
- **POTA parks**: **Parks with an outline**: **Badge and outline**, or **Outline only** (the
  outline and the park's label once it is big enough to see; zoomed further out, the badge
  again), only with outlines downloaded; see [Overlays](#overlays).
- **Spots** (while the Spots layer shows): **Spotters** hidden, faint grey, as markers, or
  as markers with their calls (which give way to every other label); **Lines** (with **Lines
  from the spotters** ticked in the sidebar's Spots card) in the spot's colour, faint in it, or
  faint grey (the spot under the pointer always shows its lines in its own colour); what the
  spot labels show under each call (**Labels show**): **Mode**, **Frequency**, **Time since
  spotted**, **Last heard** (the time, UTC) and **Signal report**; **Fade older spots** (on at
  first: spots older than 10 minutes fainter, down to half at the Spots filter's age); and
  **Show the spot rate** (the spots a minute, and the last five minutes' average, in the map's
  top right corner); **Spots kept** (no limit at first, or the newest 100,000, 50,000, 20,000 or 5,000: none
  older than 24 hours either way; a number spares memory on a busy day).
- **On the map**: **Reference layers** (strong, subtle or faint: how strongly the grid, the
  overlays' lines and names and the distance rings show, so your QSOs, parks and spots stand
  out from them; subtle at first); **Country flags** (on at first: a flag before each DXCC entity's name and station, see
  below); **Spotlight what's chosen** (while something is clicked,
  the rest of the map dims, the chosen marker, square, area, outline or box left clear; what
  you click gets a ring in your Mac's accent colour either way); the **Legend** (off, top
  right, bottom left, top left or bottom right; drag it to another corner), and its **Legend
  layout** (a column in its corner, or a band across the map's top or bottom edge); **Map text**
  (standard or large: labels, legend, tags and the information box); and **Distance rings from
  my grid**, 2,500 km apart for the whole world, closer as you zoom in, with bearings every 30°
  when the globe is centred on home.
- **Worked areas** also has **Hatch what isn't confirmed** (diagonal lines across the worked
  squares, countries and areas not yet confirmed, so confirmation shows without colour).
- **Sun**: **Day and night**, **Grey line** (the same as the sidebar's boxes), and **Sun at**
  now or at the selected QSO's time.
- **Satellites**: **Height over the globe**, **Representative** (at first: every one at three times its height), **True to scale** or **On the ground**.
- **Satellite tracks**: their **Length**, **Line**, **Width** and **Colour scheme** (by type, the highlight's, one for each satellite,
  or one colour for all).

**Day and night** shades the side of the Earth where the sun is down, deeper as it goes
further down (to astronomical twilight, 18° below the horizon, where it is 65% black), draws the line between day
and night, and marks the sun where it is overhead. **Grey line** tints a band of gold
along that line, strongest on it and fading out where the sun is 4° up or 4° down: a common time for
long-distance openings. Its edges are a convention, not a propagation prediction. **Sun at**
draws them for now, updated each minute, or for the time of the QSO you clicked. The sun's
place comes from NOAA's solar calculator equations (after Meeus), good to about a minute.

**Terrain**, a layer (Layers → Base map: tick it, then choose subtle or strong), shades the land's mountains and valleys from Natural Earth's 1:50m shaded relief
(public domain): slopes facing away from the light darker, those facing it lighter, flat ground left in the palette's colour, in every palette and
projection. It is about 5 km a pixel, so it fades out as you zoom in from 16× and is gone by
48×, where Map Detail and the 1:10m coasts take over.

**Country flags** puts the flag of each DXCC entity before its name in the list's
**Country** and **DXCC entity** columns and in the selected panel's title (for a spot, a
contact or an entity), as your Mac draws them (emoji). An entity has its own flag where ISO
gives it a code (Guam, Åland, the Faroes), else the flag of the country it belongs to
(Alaska, Sardinia, the Azores); England, Scotland and Wales have their own, Northern Ireland
the UK's; the UN and ITU headquarters the UN's; the Antarctic islands Antarctica's. The
Spratly Islands and Scarborough Reef (disputed), the Sovereign Military Order of Malta and
deleted entities have none. The flags are shown only: sorting and the list's search use the
names.

**Export PNG…** (in the Map's **More**, its frame's **⋯** in the Operating view, and **Interactive Map** in the ADIF Lint menu) saves
the map as it is shown, legend included, at twice the screen's size;
the panel slides down from the Map's own window, or ADIF Lint's when the Map is in it.
