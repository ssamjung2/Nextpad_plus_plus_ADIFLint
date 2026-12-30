# Offline maps and parks: reference

For the everyday version, see the guide: [World Map](../guide/world-map.md).

## Map Detail: streets and buildings

![Streets and buildings of a downloaded region, with POTA parks](../guide/images/map-streets.png)

For the places you choose, the Map can show OpenStreetMap's detail when you zoom in:
streets and roads with their names, buildings, parks and other land use, water, rail, and
the names of towns and neighbourhoods. Download a region in **Settings → Reference Data**: press
**Manage…** on **Offline map regions** (under **Map detail**), then:

1. Choose the region: **The area shown on the Map** (open the Map and show it first), a US
   state, or a country.
2. Choose how much detail with the **Detail** control. **Detailed** (zoom 15) is the most: every
   street and road with its name, each building on its own, parks, land use, water and rail, and
   the names of towns and neighbourhoods; the largest download. **Normal** (zoom 13) adds more
   roads and town names, with buildings as merged blocks rather than one by one. **Basic**
   (zoom 11) is the main roads, the names of towns and cities, water and large parks, with
   buildings as merged blocks; the smallest download. The description under the control changes
   with the level chosen.
3. **Check Size** reads the newest build's index for that region (for a city, under a
   megabyte) and says what the download would take: about 12 MB for 25 by 17 km around
   Madison, Wisconsin, with streets and buildings, hundreds of megabytes for a state. A region too large for
   that much detail is refused; choose less detail or a smaller region. If Protomaps hasn't answered
   within two minutes, it stops and says so: try again later.
4. **Download** fetches it. While it checks or downloads, the row's button is **Stop**, which ends it,
   keeping nothing.

The Map draws the detail over its own maps, wherever a downloaded region has it, from about
100× zoom in (in a window of the usual size), and zooms in up to 16,384× there (elsewhere up to 1,024×). It follows the
palette, Night (red) included, and the credit "© OpenStreetMap contributors" shows in the
corner whenever the detail does, in an exported PNG too. Each region you have is a card in
**Settings → Reference Data** (under **Manage…**), marked **Installed**, with its detail level and its size, and **Remove**;
downloading the same region again replaces it.

Where it comes from: the regions are cut from [Protomaps](https://protomaps.com)' daily
build of the whole OpenStreetMap planet (`build.protomaps.com`, about 139 GB), reading only
the parts the region needs, as Protomaps' own `pmtiles extract` does. One download reads one
build throughout; if Protomaps publishes a new build while it runs, it stops and says so.
The files are kept in the plugin config folder's `maps` folder
(`<region> z<zoom> <build date>.pmtiles`), and the Map reads nothing else while drawing:
once downloaded, the detail works offline. The data is © OpenStreetMap contributors under
the [Open Database License](https://www.openstreetmap.org/copyright): keep the files for
your own use; if you pass them on, the licence goes with them.

The row's **i** in Settings gives the credits and licence.

## POTA parks

In **Settings → Reference Data**, **Download** on the **POTA parks** row fetches POTA's list of parks (`pota.app/all_parks_ext.csv`,
about 9.5 MB: every park's reference, name, location and place) for the Map's POTA
overlay; download again for new parks. It is only fetched when you press Download. ADIF
Lint isn't affiliated with Parks on the Air.

## Park outlines

**Park outlines** downloads the parks' boundaries for one POTA location at a time: press
**Manage…** on its row, choose the location (type or
pick it, such as `US-IL`, `DE-HE` or `VK-NSW`; it starts at the location of the park
nearest your grid; the line under the row says how many parks it has and what you have of it)
and press **Download**. They are kept in the plugin config folder's `parks` folder. Each location you have is a card:
**Installed** in its heading, how many of its parks have an
outline ("2 of 3 parks have an outline (OSM 1, PAD-US 1)."), its **i** with the sources, its
size and the day it was downloaded along the bottom in smaller type, and **Remove** at its lower
right. Under them, a line sums them all up
("3 locations, 2.4 MB: 412 of 590 parks have an outline (70%)."). **Show park outlines on the
Map**, the row under it, shows or hides the outlines on the Map; with it off, the cards are greyed out. Download a
location again to update it; its card says **Downloading** while it runs. Three sources, each only when you press Download:
- **OpenStreetMap**: areas tagged with the park's reference
  (`communication:amateur_radio:pota`), through the Overpass API. About 9,700 parks are
  tagged so far (2026-10-20): most of Australia's, about a third of Germany's, few
  elsewhere (about 700 of the US's 13,000). Overpass is a volunteer service that is often
  busy; when it says so, the other sources still come and the status line asks you to try
  again later for OpenStreetMap's.
- **pota-map.info** (DK5UR's compilation of government park data) for Austria, Czechia,
  Denmark, Germany, Luxembourg and Switzerland: the location's own file.
- **PAD-US** (the USGS Protected Areas Database of the United States, 4.1) for US parks.
  PAD-US knows parks by their official names, not POTA references, so a unit counts when
  its name holds the park's (or the park's holds the unit's), it lies within 5 km of POTA's
  place for the park, and, when the name says what it is ("State Park", "National
  Wildlife Refuge"), its designation agrees; land "south of" a park, or a local or private
  unit for a state or national park, doesn't count. In tests on 2026-10-20 this gave
  outlines to 70% of Illinois's parks and 80% of Missouri's; the rest stay badges or dots.

An exact reference wins over a match by name, and OpenStreetMap's over pota-map.info's. A
state takes from a few seconds to a minute or two, and a few hundred KB to a few MB.
