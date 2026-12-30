# Satellites: reference

For the everyday version, see the guide: [World Map](../guide/world-map.md).

Tick **Satellites** in the Layers card to see the amateur satellites where they are
now, moving each second. It is off at first, and nothing is fetched until you tick it. At first those that work show; the
filter bar's status menu has the others.

![The amateur satellites over the globe, one chosen with its track and coverage](../guide/images/map-satellites.png)

- **Click one** to choose it: the selected panel says what it is over, its height, its footprint's radius and, with
  your grid known, how high it is in your sky and in which direction, or that it is below your horizon; and when it was
  **launched**. A satellite released from the ISS says so instead: the catalog has only the station's own launch for it.
- **Its name** is AMSAT's where its status page lists the satellite (AO-91, PO-101), else CelesTrak's, which is always under Details.
- **Its status** comes first in the selected panel and in the legend, and has a column in the list. It goes by what operators
  reported to [AMSAT's status page](https://status.amsat.org) in the last three days, with when it was last heard:
  - **Active**: heard, in every mode reported.
  - **Partly working**: heard in some modes but not in others, or by fewer than didn't hear it.
  - **Telemetry only**: its beacon or telemetry is heard, nothing else.
  - **Not heard lately**: two or more reports, none of hearing it. A repeater may only be switched off for now.
  - **Not active**: SatNOGS DB lists no working transmitter, or CelesTrak lists it as not working or no longer in orbit.
  - **Not known yet**, until the lists have come.

  Most satellites have no reports, and theirs is from the lists of SatNOGS DB and CelesTrak alone, which may call one working long after it
  fell silent. The reason and the reports of each mode are under Details.
- **Its colour is its type**: blue for a linear transponder (SSB, CW), green for FM, purple for digital and APRS, grey for
  one with only a beacon or telemetry; one with several takes the first of these. The chosen one is yellow. The legend
  names them.
- **Coverage areas** shades where on the Earth every satellite shown (those the filter keeps) is above the horizon now, in its
  type's colour: with your station in one, that satellite is up for you. It is **Satellite Coverage** in the map's right-click,
  which turns the satellites on too. While you move the map only the edges show.
- **Tracks** draws where every satellite shown goes next, at any zoom: on the globe at the satellite's height, on the flat maps over
  the ground. Its last ten minutes are fainter and in another line: solid behind a dashed or dotted line, dotted behind a solid one.
  Settings → Map Display → **Satellite tracks** has their length (the next orbit, 3 orbits or 24 hours), line, width and colour scheme.
- **While a satellite is chosen, zooming keeps the globe as it is turned**; otherwise the globe turns toward the pointer.
- **The satellite you choose** shows its own coverage and track with both boxes off. On the globe a light cone joins it to its
  coverage: the higher the satellite, the wider.
- **On the globe the satellites stand above the Earth**, the higher the farther out, with a line down to the place under each.
  **Height over the globe** in Settings → Map Display has **Representative** (at first: every one at three times its height, so
  that they stand clear of the ground and keep their proportions; the ISS, 420 km up, is really only 7% of the Earth's radius
  above the ground, and is drawn at 20%), **True to scale** and **On the ground**. The height in km is in the selected panel.
  Straight over the middle of the globe you look down that line, so turn the globe to see the height. At 0.65× and less those
  behind the globe show too, faint. An arrow at the edge points to one too far out to fit, such as QO-100: zoom out to 0.05× to
  see it (true to scale, 0.14× is enough).
- **Find**, in the toolbar, takes a satellite's name (AO-91, ISS): the map goes to where it is and chooses it, turning the layer
  on, and clearing a filter that hid it. AO91 without the hyphen is a grid square too, so Find asks which.
- **Its passes**: the selected panel has the pass now or next over your grid and the two after it, in UTC, with
  the frequencies to use and how old its orbit is. **Show Its Passes** lists
  the next 24 hours: where it rises and sets, how high it goes and how long it lasts, and the map marks each one's path over the
  ground with the time it rises, until you choose something else.
- **Selected** has its speed too, and how fast it comes closer or moves away. **Details** has every working transmitter with its
  frequencies, mode and tone, what operators reported by mode, and its orbit.
- **Watch** tells you 10 minutes before the satellite passes over your station, for passes that reach 10° or more, with a macOS
  notification (macOS asks you to allow them the first time) even with the Map closed. The notifications go as far ahead as the
  passes were last worked out: 24 hours from when the Satellites layer last showed. The bell lists the passes of the next hour.
- **Situation** lists the next five passes of the satellites shown that reach 10°, while the layer shows.
- **The legend** has a section for the satellite chosen, or named by the filter: its frequencies, with an FM or CW
  downlink as Doppler has it now while it is up (a linear one: how far it has moved), its period, height and
  inclination, and the age of its elements. Click **The six elements** to open or close the Keplerian ones, with their
  epoch and catalog number.
- **New QSO** fills the QSO panel for it, as **Use in New QSO** in [“Elmer” Operating Aids](operating-aids.md#a-satellites-pass) does.
- **Follow** keeps the satellite in the middle as it moves. Moving the map yourself stops it; zooming doesn't.
- **The list's Satellites tab**, there while the layer shows, has each satellite's state now, next pass, highest
  elevation, downlink and mode. A green dot marks those up now. Click a satellite on the map and the list turns to
  this tab, its row chosen.
- **All satellites**, in the filter bar: **On the Air**, keep those above your horizon now, the FM, linear,
  APRS or other digital ones, or one by name; choosing some turns the layer on. In **Log History**, it keeps your QSOs made by
  satellite, or by one satellite, from SAT_NAME (LoTW's ARISS counts as the ISS).
- **Working satellites**, beside it while the layer shows, keeps them by status: at first all but the **Not active**; or
  **Active**, **Partly working**, **Telemetry only**, **Not heard lately**, **Not active** (drawn faint) or **Any status**. It works together with the menu before it: FM satellites that are Active, say.

## Where it comes from

The places are worked out on your Mac from the orbits [CelesTrak](https://celestrak.org) publishes, asked for at
most every 2 hours: its amateur group, and at most once a day the satellites on AMSAT's status page that the group lacks (such as
SO-131; of these only the year of launch is known). The transmitters are from [SatNOGS DB](https://db.satnogs.org) (CC BY-SA 4.0), at most once a
day; the launch dates and part of the status are from CelesTrak's satellite catalog, also at most once a day. What
operators hear is from AMSAT (Satellite status data: AMSAT, https://status.amsat.org, CC BY 4.0), at most once an hour, and is
left out once a day old. All are kept, so the satellites work in Offline Mode too; orbits grow less exact as they age.
