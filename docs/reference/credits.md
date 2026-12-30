# Licence and credits

ADIF Lint is free software: you can redistribute and change it under the terms of the
[GNU General Public License](../../LICENSE) as published by the Free Software Foundation, version 3 or
(at your option) any later version (SPDX `GPL-3.0-or-later`). It comes with no warranty; the licence
gives the details. Nextpad++, its host, is under the GPL v3 too.

- The validation tables and field descriptions are generated from the
  [ADIF 3.1.8 specification](https://www.adif.org/318/ADIF_318.htm) and its JSON export, and
  what each version from 3.0.2 on holds from those versions' specifications
  ([`spec/adif-history.md`](../../spec/adif-history.md)), published by the ADIF Development Group
  for developers.
- `data/cty.csv` is Jim Reisert AD1C's [Big CTY](https://www.country-files.com/) country
  file, under the MIT licence ([`data/cty-copyright.txt`](../../data/cty-copyright.txt)).
- The Map draws [Natural Earth](https://www.naturalearthdata.com)'s land, lakes, rivers,
  borders, countries, map subunits, US states and counties, urban areas, cities and shaded
  relief (public domain), and CQ and ITU zones from HB9HIL's
  [hamradio-zones-geojson](https://github.com/HB9HIL/hamradio-zones-geojson) under the MIT
  licence ([`data/zones-license.txt`](../../data/zones-license.txt)); see
  [`data/SOURCE.md`](../../data/SOURCE.md). Colour by band uses
  [PSKReporter](https://pskreporter.info)'s band colours.
- Space weather and the aurora forecast come from NOAA's Space Weather Prediction Center
  (public domain), only when you turn them on; the NCDXF beacon schedule is from
  [ncdxf.org](https://www.ncdxf.org/beacon/).
- POTA's park list is not included: Settings downloads it from [pota.app](https://pota.app)
  when you ask. ADIF Lint is not affiliated with Parks on the Air, a registered service mark.
- Park outlines are not included either: Settings downloads them when you ask, from
  OpenStreetMap through Overpass (© OpenStreetMap contributors, ODbL), pota-map.info (DK5UR's
  compilation of government park data) and USGS's PAD-US (public domain); the Map credits
  each. See [`data/SOURCE.md`](../../data/SOURCE.md).
- Map detail is OpenStreetMap data, © OpenStreetMap contributors under the
  [ODbL](https://www.openstreetmap.org/copyright), from [Protomaps](https://protomaps.com)'
  daily builds; it is not included, and Settings downloads the regions you choose.
- IOTA's group list is © RSGB and IOTA Ltd and is not included: Settings downloads it from
  [iota-world.org](https://www.iota-world.org), when you ask, for your own use. IOTA is a
  registered trade mark of the RSGB.
- `third_party/` holds the Nextpad++ plugin header (GPL v3), the Scintilla headers
  (Scintilla licence) and the SGP4 code of Vallado, Crawford, Hujsak and Kelso (AIAA
  2006-6753, released without restriction); see
  [`third_party/README.md`](../../third_party/README.md).
- HamQTH data is credited in the Enrich window, as HamQTH asks.
- The Map's satellites: orbits, launch dates and states from [CelesTrak](https://celestrak.org),
  transmitters from [SatNOGS DB](https://db.satnogs.org) (CC BY-SA 4.0), and satellite status
  data: AMSAT, <https://status.amsat.org> (CC BY 4.0). None is included; the Map fetches them
  once its Satellites layer is ticked.
- Operating Aids' band plans are the IARU Regions' own (Region 1, October 2020; Region 2,
  September 2020; Region 3, November 2024), and its Q-codes those that the IARU's *Ethics and
  Operating Procedures for the Radio Amateur* lists for use on the air, with their meanings
  from Recommendation ITU-R M.1172, in words of our own. Each table names its source
  (`src/core/adif_reference.cpp`).

Nextpad++ and Notepad++ are the names of their respective projects. QRZ.com, LoTW, Club
Log, eQSL, POTA, WWFF and SOTA are the names of their services and programs; ADIF Lint is
not affiliated with any of them.
