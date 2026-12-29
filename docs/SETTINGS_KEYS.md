# Settings keys

Every key ADIF Lint keeps in `ADIFLint.ini`, as the settings registry declares it (`src/core/adif_settings.h`). Stored
keys, and their values' formats, never change: a key no longer used stays declared as moved, dropped or stored.

The table below is printed by the registry and must not be edited by hand. After changing a declaration, print it again
from a build folder and replace everything below the marker line:

    ./adif_tests --settings-table

The columns:

- **Key or family**: the stored key. A family is a set of keys built at run time; `…` marks the part that varies (an
  account, a DX cluster node, a command's identifier).
- **Kind**: *setting*, a choice made once and kept as a default; *view state*, adjusted while working (a pane's size, a
  filter, a sort, the last thing used); *internal*, bookkeeping no one sets (offsets, the last time something ran).
- **Type**: flag, number, decimal, choice, list, JSON, text, or a record (several keys a codec reads and writes together).
- **Default**: what is read when the key is absent. A flag reads one of three ways: off unless "1"; on (when empty or
  "1"); on unless "0".
- **Range or values**: a number's range, a choice's values, a list's separator.
- **Owner**: the part of the plugin that means the key.
- **Settings page** and **Panel or window**: where it is edited, by the page's or the panel's identifier, or the window's
  name.
- **Kept by**: kept separately by each workflow of the Interactive Map, by each of its two set-ups (the World Map view's and
  the Operating view's), or by each Quick View.
- **Reset by**: what puts it back to its default: Map Display's **Reset to Defaults**, the Interactive Map's **Clear**,
  More Filters' **Clear These Filters**, the Map list's **Reset Columns**, or Console Layout Options' **Reset Tool Windows**.
- **State**: blank when live; *moved*, read once to move it elsewhere; *dropped*, removed as the file is read; *stored*,
  written back as it is and read by nothing.

<!-- Printed by adif_tests --settings-table below this line. -->

| Key or family | Kind | Type | Default | Range or values | Owner | Settings page | Panel or window | Kept by | Reset by | State |
|---|---|---|---|---|---|---|---|---|---|---|
| `autoValidate` | setting | flag | on |  | Editor | editor | Menu |  |  |  |
| `colour` | setting | flag | on |  | Editor | editor |  |  |  |  |
| `autocomplete` | setting | flag | on |  | Editor | editor |  |  |  |  |
| `countCharacters` | setting | flag | off |  | Editor | editor |  |  |  |  |
| `checkAdx` | setting | flag | on |  | Editor | linting |  |  |  |  |
| `checkLogOnOpen` | setting | flag | off |  | Editor | linting |  |  |  |  |
| `recordPanel` | setting | flag | off |  | Record Panel | editor | Menu |  |  |  |
| `qsoCarryHidden` | setting | flag | on |  | QSO (New QSO) |  | QSO Fields |  |  |  |
| `qsoFields` | setting | list |  | separator "," | QSO (New QSO) |  | QSO Fields |  |  |  |
| `adifVersion` | setting | choice |  | \|file\|3.1.x | Checks (ADIF version) | linting |  |  |  |  |
| `adifCheckWeekly` | setting | flag | on unless 0 |  | ADIF specification updates | linting |  |  |  |  |
| `adifCheckedAt` | internal | number | 0 |  | ADIF specification updates |  |  |  |  |  |
| `adifUpdateNote` | internal | text |  |  | ADIF specification updates |  |  |  |  |  |
| `satelliteElementsNextAt` | internal | number | 0 |  | Satellites |  |  |  |  |  |
| `satelliteCatalogNextAt` | internal | number | 0 |  | Satellites |  |  |  |  |  |
| `satelliteReportsNextAt` | internal | number | 0 |  | Satellites |  |  |  |  |  |
| `satelliteReportNamesNextAt` | internal | number | 0 |  | Satellites |  |  |  |  |  |
| `satelliteMoreNextAt` | internal | number | 0 |  | Satellites |  |  |  |  |  |
| `satelliteTransmittersNextAt` | internal | number | 0 |  | Satellites |  |  |  |  |  |
| `panelSort` | view state | text |  |  | Record Panel |  | Record Panel |  |  |  |
| `qsoFoldsOpen` | view state | list |  | separator "," | QSO (New QSO) |  | newqso |  |  |  |
| `qsoLookup` | setting | choice |  | off\|country\|qrz\|hamqth | QSO (New QSO) |  | newqso |  |  |  |
| `qsoProfile` | setting | text |  |  | Your Station |  | newqso |  |  |  |
| `spotClusterOnLog` | setting | flag | off |  | Posting spots |  | newqso |  |  |  |
| `spotPotaOnLog` | setting | flag | off |  | Posting spots |  | newqso |  |  |  |
| `spotClubsotaOnLog` | setting | flag | off |  | Posting spots |  | newqso |  |  |  |
| `spotHrdlogOnLog` | setting | flag | off |  | Posting spots |  | newqso |  |  |  |
| `spotOpenHamClockOnLog` | setting | flag | off |  | Posting spots |  | newqso |  |  |  |
| `aidsOpportunities` | setting | flag | on unless 0 |  | Operating Aids |  | aids |  |  |  |
| `aidsScriptsMode` | setting | choice |  | \|phone\|cw\|rtty\|psk\|js8 | Operating Aids |  | aids |  |  |  |
| `aidsDismissed` | view state | list |  | separator "," | Operating Aids |  | aids |  |  |  |
| `aidsTextSize` | setting | choice | small | small\|medium\|large | Operating Aids |  | aids |  |  |  |
| `aidsLayout` | setting | choice | list | list\|cards\|display | Operating Aids |  | aids |  |  |  |
| `aidsFont` | setting | choice | system | system\|rounded\|monospaced\|serif | Operating Aids |  | aids |  |  |  |
| `aidsColour` | setting | choice | plain | plain\|style\|accent\|green\|amber\|blue | Operating Aids |  | aids |  |  |  |
| `aidsLevel…` (an activity (Social, Chasing, Portable or Satellite)) | setting | choice |  | off\|minimal\|standard\|more | Operating Aids |  | aids |  |  |  |
| `aidsTiming…` (an activity (Social, Chasing, Portable or Satellite)) | setting | choice |  | pauses\|after\|manual | Operating Aids |  | aids |  |  |  |
| `aidsTopicsOff…` (an activity (Social, Chasing, Portable or Satellite)) | setting | list |  | separator "," | Operating Aids |  | aids |  |  |  |
| `aidsHistory…` (an activity (Social, Chasing, Portable or Satellite)) | setting | choice |  | 0\|1\|3\|10 | Operating Aids |  | aids |  |  |  |
| `contactMapSpotInfo` | setting | flag | on unless 0 |  | Static Map |  | contactmap |  |  |  |
| `staticMapSize` | view state | choice | fill | fill\|small\|medium\|large | Static Map |  | contactmap |  |  |  |
| `staticMapShow` | view state | list | contact | separator "," | Static Map |  | contactmap |  |  |  |
| `staticMapOverlays` | view state | list |  | separator "," | Static Map |  | contactmap |  |  |  |
| `staticMapRegion` | view state | choice |  | \|world\|na\|sa\|eu\|af\|as\|oc\|mine | Static Map |  | contactmap |  |  |  |
| `staticMapMyRegion` | view state | text |  |  | Static Map |  | contactmap |  |  |  |
| `staticMapSpotsColour` | view state | choice |  | \|red\|orange\|yellow\|green\|mint\|teal\|blue\|purple\|pink\|brown\|gray | Static Map |  | contactmap |  |  |  |
| `staticMapChosenColour` | view state | choice |  | \|red\|orange\|yellow\|green\|mint\|teal\|blue\|purple\|pink\|brown\|gray | Static Map |  | contactmap |  |  |  |
| `staticMapHistoryColour` | view state | choice |  | \|red\|orange\|yellow\|green\|mint\|teal\|blue\|purple\|pink\|brown\|gray | Static Map |  | contactmap |  |  |  |
| `tableHidden` | view state | list |  | separator "," | Log Table |  | logtable |  |  |  |
| `tableLotw` | view state | flag | off |  | Log Table |  | logtable |  |  |  |
| `tableSort` | view state | text |  |  | Log Table |  | logtable |  |  |  |
| `tableButtonsHidden` | view state | flag | off |  | Log Table |  | logtable |  |  |  |
| `tableFiltersHidden` | view state | flag | off |  | Log Table |  | logtable |  |  |  |
| `tablePanels` | view state | list | details,map | separator "," | Log Table |  | logtable |  |  |  |
| `tableSummary` | view state | list | glance,confirmed,overtime,bands,entities | separator "," | Log Table |  | logtable |  |  |  |
| `tableAwards` | view state | list | auto | separator "," | Log Table |  | logtable |  |  |  |
| `tableAwardsShown` | view state | list | dxcc,was,waz,vucc,pota | separator "," | Log Table |  | logtable |  |  |  |
| `tableAwardsBands` | view state | list |  | separator "," | Log Table |  | logtable |  |  |  |
| `tableToolbarAdded` | internal | list |  | separator "," | Log Table |  | logtable |  |  |  |
| `tableSideWidth` | view state | number | 300 | 200...900 | Log Table |  | logtable |  |  |  |
| `tableSidePlace` | view state | choice | above | above\|below | Log Table |  | logtable |  |  |  |
| `tableSideShare` | view state | number | 40 | 15...85 | Log Table |  | logtable |  |  |  |
| `tableRecent` | internal | list |  | separator "\|" | Log Table |  |  |  |  |  |
| `spotsProgram` | internal | text |  | the program the Spots panel listed | Spots |  |  |  |  | stored |
| `spotsSpotholeProgram` | internal | text |  | Spothole's program the Spots panel showed | Spots |  |  |  |  | stored |
| `huntTicks` | setting | list |  | separator "," | Spots |  | spots |  |  |  |
| `huntNeeded` | setting | choice | all | all\|first\|only | Spots |  | spots |  |  |  |
| `spotsFiltersHidden` | view state | flag | off |  | Spots |  | spots |  |  |  |
| `spotsButtonsHidden` | view state | flag | off |  | Spots |  | spots |  |  |  |
| `spotsColumns` | view state | list |  | separator "," | Spots |  | spots |  |  |  |
| `clockZones` | setting | list | UTC,local | separator "," | Clocks |  | clocks |  |  |  |
| `clockLooks` | setting | text |  |  | Clocks |  | clocks |  |  |  |
| `consoleLayout` | view state | JSON |  |  | Operating view |  | Operating view |  |  |  |
| `consoleLayoutPreset` | setting | text |  |  | Operating view |  | Operating view |  |  |  |
| `consoleLayouts` | view state | JSON |  |  | Operating view |  | Operating view |  |  |  |
| `consoleLayoutsAdjusted` | view state | JSON |  |  | Operating view |  | Operating view |  |  |  |
| `consoleStyleLayout…` (a style (Social)) | setting | JSON |  |  | Operating view |  | map |  |  |  |
| `consoleStyleLayoutsMoved` | internal | flag | off |  | Operating view |  |  |  |  |  |
| `stylesArrangePanels` | internal | text |  | whether a style arranged the panels | Operating view |  |  |  |  | stored |
| `layoutPreset` | setting | number | 0 |  | Operating view |  |  |  |  | moved |
| `layoutItemsV3` | internal | list |  | separator "," | Operating view |  |  |  |  | moved |
| `mapSidebar` | view state | flag | off |  | Operating view |  |  |  |  | moved |
| `mapList` | view state | flag | off |  | Operating view |  |  |  |  | moved |
| `mapSelected` | view state | flag | off |  | Operating view |  |  |  |  | moved |
| `mapWorkflow` | view state | number | 0 | 0...1 | Interactive Map |  | map | set-up |  |  |
| `mapQuickView` | view state | number | 0 | -1...99 | Interactive Map |  | map | workflow |  |  |
| `mapUserViews` | view state | JSON |  |  | Interactive Map |  | map |  |  |  |
| `mapWf…` (a workflow's number and a key) | view state | text |  |  | Interactive Map |  | map |  |  |  |
| `mapWf…Saved` (a workflow's number) | internal | flag | off |  | Interactive Map |  | map |  |  |  |
| `mapSetup…` (a set-up and a key, or OperatingWf, a workflow's number and a key) | view state | text |  |  | Interactive Map |  | map |  |  |  |
| `mapSetup…Saved` (a set-up, or OperatingWf and a workflow's number) | internal | flag | off |  | Interactive Map |  | map |  |  |  |
| `mapSetupInForce` | internal | number | 0 | 0...1 | Interactive Map |  | map |  |  |  |
| `mapSetupStyle` | internal | text |  | the operating style the Operating set-up was set up for | Interactive Map |  |  |  |  | stored |
| `mapOperatingStyle` | internal | choice |  | social\|chasing\|contest\|portable | Interactive Map |  |  |  |  | moved |
| `mapStyle…` (a style (Social), then a key, Saved, Mine, or Mine and a key) | setting | record |  |  | Interactive Map |  | map |  |  | stored |
| `mapContacts` | view state | flag | off |  | Interactive Map |  | map | workflow |  |  |
| `mapPaths` | view state | flag | off |  | Interactive Map |  | map | workflow |  |  |
| `mapMine` | view state | flag | on |  | Interactive Map |  | map | workflow |  |  |
| `mapColorBy` | view state | number | 0 | 0...4 | Interactive Map |  | map | workflow |  |  |
| `mapListKind` | view state | number | 0 | 0...7 | Interactive Map |  | map | workflow |  |  |
| `mapListFrom` | view state | number | 0 | 0...2 | Interactive Map |  | map |  |  |  |
| `mapListGrid` | view state | text |  |  | Interactive Map |  | map |  |  |  |
| `mapListUnits` | setting | choice | km | mi\|km | Interactive Map |  | map |  |  |  |
| `mapListPageSize` | view state | number | 0 |  | Interactive Map |  | map |  |  |  |
| `mapListWithin` | view state | number | 0 |  | Interactive Map |  | map |  |  |  |
| `mapListColumns…` (a list kind) | view state | list |  | separator "," | Interactive Map |  | map |  | Reset Columns |  |
| `mapListSort…` (a list kind) | view state | text |  |  | Interactive Map |  | map |  | Reset Columns |  |
| `mapListHeight` | view state | decimal |  | 0...600 | Interactive Map |  | map |  |  |  |
| `mapSidebarWidth` | view state | decimal |  | 0...380 | Interactive Map |  | map |  |  |  |
| `mapSelectedWidth` | view state | decimal |  | 0...480 | Interactive Map |  | map |  |  |  |
| `mapSectionsClosed` | view state | list |  | separator "," | Interactive Map |  | map |  |  |  |
| `mapSectionsOpen` | view state | list |  | separator "," | Interactive Map |  | map |  |  |  |
| `mapSidebarOrder` | view state | list |  | separator "," | Interactive Map |  | map |  |  |  |
| `mapPanelOrder` | view state | list |  | separator "," | Interactive Map |  | map |  |  |  |
| `mapLayerGroupsClosed` | view state | list |  | separator "," | Interactive Map |  | map |  |  |  |
| `mapDetailsOpen` | view state | flag | off |  | Interactive Map |  | map |  |  |  |
| `mapRecentClosed` | view state | flag | off |  | Interactive Map |  | map |  |  |  |
| `mapBandsClosed` | view state | flag | off |  | Interactive Map |  | map |  |  |  |
| `mapAwardsClosed` | view state | flag | off |  | Interactive Map |  | map |  |  |  |
| `mapLegendHidden` | view state | list |  | separator "," | Interactive Map |  | map |  |  |  |
| `mapFilterBar` | view state | flag | on |  | Interactive Map |  | map |  |  |  |
| `mapToolbarAdded` | internal | list |  | separator "," | Interactive Map |  | map |  |  |  |
| `mapHomeView` | setting | list |  | separator "," | Interactive Map |  | map |  |  |  |
| `mapWatch` | setting | text |  |  | Interactive Map |  | map |  |  |  |
| `mapWatchSatellites` | setting | list |  | separator "," | Interactive Map |  | map |  |  |  |
| `mapProjection` | setting | number | 0 | 0...3 | Interactive Map |  | map |  |  |  |
| `mapTerrain` | setting | number | 0 | 0...2 | Interactive Map |  | map |  |  |  |
| `mapTerrainStrength` | setting | number | 0 | 0...1 | Interactive Map |  | map |  |  |  |
| `mapHiddenPrograms` | view state | list |  | separator "," | Interactive Map |  | map |  |  |  |
| `mapHiddenProgramsSet` | internal | text |  |  | Interactive Map |  | map |  |  |  |
| `mapHiddenProgramsBefore` | internal | list |  | separator "," | Interactive Map |  | map |  |  |  |
| `mapSquares` | view state | flag | on |  | Interactive Map |  | map | workflow |  |  |
| `mapGrid` | view state | flag | on |  | Interactive Map |  | map | workflow |  |  |
| `mapLabels` | view state | flag | on |  | Interactive Map |  | map | workflow |  |  |
| `mapDxcc` | view state | flag | on |  | Interactive Map |  | map | workflow |  |  |
| `mapCountries` | view state | flag | off |  | Interactive Map |  | map | workflow |  |  |
| `mapCountryLabels` | view state | flag | on |  | Interactive Map |  | map | workflow |  |  |
| `mapShowStates` | view state | flag | off |  | Interactive Map |  | map | workflow |  |  |
| `mapUsStates` | view state | flag | off |  | Interactive Map |  | map | workflow |  |  |
| `mapStateLabels` | view state | flag | on |  | Interactive Map |  | map | workflow |  |  |
| `mapShowCounties` | view state | flag | off |  | Interactive Map |  | map | workflow |  |  |
| `mapCounties` | view state | flag | off |  | Interactive Map |  | map | workflow |  |  |
| `mapCountyLabels` | view state | flag | on |  | Interactive Map |  | map | workflow |  |  |
| `mapShowCq` | view state | flag | off |  | Interactive Map |  | map | workflow |  |  |
| `mapCqZones` | view state | flag | off |  | Interactive Map |  | map | workflow |  |  |
| `mapCqLabels` | view state | flag | on |  | Interactive Map |  | map | workflow |  |  |
| `mapShowItu` | view state | flag | off |  | Interactive Map |  | map | workflow |  |  |
| `mapItuZones` | view state | flag | off |  | Interactive Map |  | map | workflow |  |  |
| `mapItuLabels` | view state | flag | on |  | Interactive Map |  | map | workflow |  |  |
| `mapShowPota` | view state | flag | on |  | Interactive Map |  | map | workflow |  |  |
| `mapPota` | view state | flag | off |  | Interactive Map |  | map | workflow |  |  |
| `mapPotaLabels` | view state | flag | on |  | Interactive Map |  | map | workflow |  |  |
| `mapParks` | view state | flag | on |  | Interactive Map |  |  |  |  | moved |
| `mapShowIota` | view state | flag | off |  | Interactive Map |  | map | workflow |  |  |
| `mapIota` | view state | flag | off |  | Interactive Map |  | map | workflow |  |  |
| `mapIotaLabels` | view state | flag | on |  | Interactive Map |  | map | workflow |  |  |
| `mapCities` | view state | flag | off |  | Interactive Map |  | map | workflow |  |  |
| `mapCityLabels` | view state | flag | on |  | Interactive Map |  | map | workflow |  |  |
| `mapShowSpots` | view state | flag | off |  | Interactive Map |  | map | workflow |  |  |
| `mapSpotLines` | view state | flag | off |  | Interactive Map |  | map | workflow |  |  |
| `mapSpotLabels` | view state | flag | on |  | Interactive Map |  | map | workflow |  |  |
| `mapShowNewQso` | view state | flag | on |  | Interactive Map |  | map |  |  |  |
| `mapSatellites` | view state | flag | off |  | Interactive Map |  | map |  |  |  |
| `mapSatelliteLabels` | view state | flag | on |  | Interactive Map |  | map |  |  |  |
| `mapSatelliteTracks` | view state | flag | off |  | Interactive Map |  | map |  |  |  |
| `mapSatelliteCoverage` | view state | flag | off |  | Interactive Map |  | map |  |  |  |
| `mapSatelliteFootprint` | internal | text |  | whether the chosen satellite's footprint showed | Interactive Map |  |  |  |  | stored |
| `mapSatelliteTrack` | internal | text |  | whether the chosen satellite's track showed | Interactive Map |  |  |  |  | stored |
| `mapSatellitesInOrbit` | internal | text |  | whether satellites stood at their height | Interactive Map |  |  |  |  | stored |
| `mapGreyLine` | view state | flag | off |  | Map Display | map-display | map | workflow | Map Display |  |
| `mapDayNight` | view state | flag | off |  | Map Display | map-display | map | workflow | Map Display |  |
| `mapSolar` | view state | flag | off |  | Interactive Map |  | map | set-up |  |  |
| `mapAurora` | view state | flag | off |  | Interactive Map |  | map | set-up |  |  |
| `mapBeacons` | view state | flag | off |  | Interactive Map |  | map | set-up |  |  |
| `mapSpotHeat` | view state | flag | off |  | Interactive Map |  | map |  |  |  |
| `mapFilterContinents` | view state | list |  | separator "," | Interactive Map |  | map | Quick View | the Map's Clear, More Filters' Clear |  |
| `mapFilterDxcc` | view state | list |  | separator ";" | Interactive Map |  | map | Quick View | the Map's Clear, More Filters' Clear |  |
| `mapFilterCq` | view state | list |  | separator "," | Interactive Map |  | map | Quick View | the Map's Clear, More Filters' Clear |  |
| `mapFilterItu` | view state | list |  | separator "," | Interactive Map |  | map | Quick View | the Map's Clear, More Filters' Clear |  |
| `mapFilterStates` | view state | list |  | separator "," | Interactive Map |  | map | Quick View | the Map's Clear, More Filters' Clear |  |
| `mapFilterCounties` | view state | list |  | separator ";" | Interactive Map |  | map | Quick View | the Map's Clear, More Filters' Clear |  |
| `mapFilterRegions` | view state | list |  | separator "," | Interactive Map |  | map | Quick View | the Map's Clear, More Filters' Clear |  |
| `mapFilterPota` | view state | list |  | separator "," | Interactive Map |  | map | Quick View | the Map's Clear, More Filters' Clear |  |
| `mapFilterWithinKm` | view state | decimal |  |  | Interactive Map |  | map | Quick View | the Map's Clear, More Filters' Clear |  |
| `mapFilterRecords` | view state | number | 0 | 0...3 | Interactive Map |  | map | Quick View | the Map's Clear, More Filters' Clear |  |
| `mapFilterSatellite` | view state | text |  |  | Interactive Map |  | map | Quick View | the Map's Clear |  |
| `mapFilterSatelliteState` | view state | text |  |  | Interactive Map |  | map | Quick View | the Map's Clear |  |
| `mapFilterParks` | view state | flag | off |  | Interactive Map |  | map | Quick View |  |  |
| `mapDateFrom` | view state | text |  |  | Interactive Map |  | map | Quick View |  |  |
| `mapDateTo` | view state | text |  |  | Interactive Map |  | map | Quick View |  |  |
| `mapSpotsAgeAt` | view state | number | 4 | 0...9 | Interactive Map |  | map |  |  |  |
| `mapSpotsHidden` | view state | list |  | separator "," | Interactive Map |  | map |  |  |  |
| `mapSpotsOnly` | view state | flag | off |  | Interactive Map |  | map |  |  |  |
| `mapSpotsOnlyCall` | view state | text |  |  | Interactive Map |  | map |  |  |  |
| `mapSpotsProgram` | internal | choice |  | \|-\|POTA\|a program | Interactive Map |  |  |  |  | moved |
| `mapSpotsDxOnly` | view state | flag | off |  | Interactive Map |  | map | workflow |  |  |
| `mapSpotsStations` | view state | list |  | separator "," | Interactive Map |  | map |  | More Filters' Clear |  |
| `mapSpotsSpotters` | view state | list |  | separator "," | Interactive Map |  | map |  | More Filters' Clear |  |
| `mapParkPlaces` | view state | list |  | separator "," | Interactive Map |  | map |  |  |  |
| `mapParkCounties` | view state | list |  | separator ";" | Interactive Map |  | map |  |  |  |
| `mapPalette` | setting | number | 0 | 0...4 | Map Display | map-display | map | set-up | Map Display |  |
| `mapMarkerSize` | setting | number | 1 | 0...3 | Map Display | map-display |  |  | Map Display |  |
| `mapMarkerShape` | setting | number | 0 | 0...2 | Map Display | map-display |  |  | Map Display |  |
| `mapContactMarker` | setting | number | 0 | 0...2 | Map Display | map-display |  |  | Map Display |  |
| `mapSquareFill` | setting | number | 0 | 0...2 | Map Display | map-display |  |  | Map Display |  |
| `mapAreaShade` | setting | number | 1 | 0...2 | Map Display | map-display | map |  | Map Display |  |
| `mapHatch` | setting | flag | off |  | Map Display | map-display |  |  | Map Display |  |
| `mapLineStyle` | setting | number | 0 | 0...2 | Map Display | map-display |  |  | Map Display |  |
| `mapLineWidth` | setting | number | 1 | 0...2 | Map Display | map-display |  |  | Map Display |  |
| `mapLineOpacity` | setting | number | 1 | 0...2 | Map Display | map-display |  |  | Map Display |  |
| `mapArcs` | setting | flag | on |  | Map Display | map-display |  |  | Map Display |  |
| `mapSpotterStyle` | setting | number | 2 | 0...3 | Map Display | map-display |  |  | Map Display |  |
| `mapSpotLineStyle` | setting | number | 0 | 0...2 | Map Display | map-display |  |  | Map Display |  |
| `mapSpotLabelMode` | setting | flag | on |  | Map Display | map-display |  |  | Map Display |  |
| `mapSpotLabelFreq` | setting | flag | off |  | Map Display | map-display |  |  | Map Display |  |
| `mapSpotLabelAge` | setting | flag | on |  | Map Display | map-display |  |  | Map Display |  |
| `mapSpotLabelTime` | setting | flag | off |  | Map Display | map-display |  |  | Map Display |  |
| `mapSpotLabelSnr` | setting | flag | on |  | Map Display | map-display |  |  | Map Display |  |
| `mapSpotFade` | setting | flag | on |  | Map Display | map-display |  |  | Map Display |  |
| `mapSpotRate` | setting | flag | off |  | Map Display | map-display |  |  | Map Display |  |
| `mapSpotsKept` | setting | number | 0 | 0...4 | Map Display | map-display |  |  | Map Display |  |
| `mapSpotters` | setting | number | 0 | 0...2 | Map Display |  |  |  | Map Display | moved |
| `mapParkOutlines` | setting | number | 0 | 0...1 | Map Display | map-display |  |  | Map Display |  |
| `mapSunTime` | setting | number | 0 | 0...1 | Map Display | map-display |  |  | Map Display |  |
| `mapSatelliteHeight` | setting | number | 0 | 0...2 | Map Display | map-display |  |  | Map Display |  |
| `mapSatelliteTrackLength` | setting | number | 0 | 0...2 | Map Display | map-display |  |  | Map Display |  |
| `mapSatelliteTrackStyle` | setting | number | 1 | 0...2 | Map Display | map-display |  |  | Map Display |  |
| `mapSatelliteTrackWidth` | setting | number | 1 | 0...2 | Map Display | map-display |  |  | Map Display |  |
| `mapSatelliteTrackColour` | setting | number | 0 | 0...11 | Map Display | map-display |  |  | Map Display |  |
| `mapReference` | setting | number | 1 | 0...2 | Map Display | map-display |  |  | Map Display |  |
| `mapLegend` | setting | number | 1 | 0...4 | Map Display | map-display | map |  | Map Display |  |
| `mapLegendLayout` | setting | number | 0 | 0...1 | Map Display | map-display |  |  | Map Display |  |
| `mapTextSize` | setting | number | 0 | 0...1 | Map Display | map-display |  | set-up | Map Display |  |
| `mapFlags` | setting | flag | on |  | Map Display | map-display |  |  | Map Display |  |
| `mapSpotlight` | setting | flag | off |  | Map Display | map-display |  |  | Map Display |  |
| `mapRings` | setting | flag | off |  | Map Display | map-display |  | set-up | Map Display |  |
| `mapStyleGroupsOpen` | internal | text |  | Map Appearance's cards open | Map Display |  |  |  |  | stored |
| `monitorAutoStart` | setting | flag | off |  | Sync Activity | sync | activity |  |  |  |
| `monitorRemote` | setting | flag | off |  | Sync Activity | applications |  |  |  |  |
| `monitorTarget` | setting | text |  |  | Sync Activity |  | activity |  |  |  |
| `activityButtonsHidden` | view state | flag | off |  | Sync Activity |  | activity |  |  |  |
| `monitorFileOffsets` | internal | list |  | separator "\|" | Sync Activity |  |  |  |  |  |
| `monitorWsjtx` | setting | flag | on |  | Applications |  |  |  |  | moved |
| `monitorWsjtxPort` | setting | number | 0 |  | Applications |  |  |  |  | moved |
| `monitorAdif` | setting | flag | on |  | Applications |  |  |  |  | moved |
| `monitorAdifPort` | setting | number | 0 |  | Applications |  |  |  |  | moved |
| `monitorN1mm` | setting | flag | off |  | Applications |  |  |  |  | moved |
| `monitorN1mmPort` | setting | number | 0 |  | Applications |  |  |  |  | moved |
| `monitorTcp` | setting | flag | off |  | Applications |  |  |  |  | moved |
| `monitorTcpPort` | setting | number | 0 |  | Applications |  |  |  |  | moved |
| `monitorMaclogger` | setting | flag | off |  | Applications |  |  |  |  | moved |
| `monitorMacloggerPort` | setting | number | 0 |  | Applications |  |  |  |  | moved |
| `monitorFiles` | setting | list |  | separator "\|" | Applications |  |  |  |  | moved |
| `monitorMulticast` | setting | text |  |  | Applications |  |  |  |  | moved |
| `applications` | setting | list |  | separator "," | Applications | applications |  |  |  |  |
| `application.…` (an application's id, then .kind, .on, .port, .multicast, .path, .address or .radio) | setting | record |  |  | Applications | applications |  |  |  |  |
| `applicationsMoved` | internal | flag | off |  | Applications |  |  |  |  |  |
| `syncPipelines` | setting | list |  | separator "," | Sync | sync |  |  |  |  |
| `sync.…` (a pipeline's id, then .name, .on, .sources, .sourceCount, .source.N, .steps, .stepCount, .step.N, .to, .to.N.kind ... .hold) | setting | record |  |  | Sync | sync |  |  |  |  |
| `radioSource` | setting | choice |  | \|rigctld\|maclogger\|n1mm | Radio | applications |  |  |  |  |
| `radioRigctld` | setting | text | 127.0.0.1:4532 |  | Radio | applications |  |  |  |  |
| `radioFollow` | setting | flag | on unless 0 |  | Radio | applications |  |  |  |  |
| `radioKind` | internal | text |  | the removed radio connection | Radio |  |  |  |  | dropped |
| `radioHost` | internal | text |  | the removed radio connection | Radio |  |  |  |  | dropped |
| `radioPort` | internal | text |  | the removed radio connection | Radio |  |  |  |  | dropped |
| `stationCall` | setting | text |  |  | Your Station | station | station |  |  |  |
| `stationGrid` | setting | text |  |  | Your Station | station | station |  |  |  |
| `logsFolder` | setting | text |  |  | Your Station | station | Worked Before |  |  |  |
| `profileDefault` | setting | text |  |  | Profiles | station |  |  |  |  |
| `activationActive` | view state | flag | off |  | Activations |  | Start Activation |  |  |  |
| `activationProgram` | setting | text |  |  | Activations |  | Start Activation |  |  |  |
| `activationRefs` | view state | list |  | separator "," | Activations |  | Start Activation |  |  |  |
| `activationLog` | view state | text |  |  | Activations |  | Start Activation |  |  |  |
| `activationFolder` | setting | text |  |  | Activations |  | Start Activation |  |  |  |
| `trackerProgram` | view state | text |  |  | Activations |  | Activation Tracker |  |  |  |
| `potaFolder` | setting | text |  |  | Log tools |  | POTA Export |  |  |  |
| `potaStation` | setting | text |  |  | Log tools |  | POTA Export |  |  |  |
| `contestActive` | view state | flag | off |  | Contest |  | Contest |  |  |  |
| `contestStopped` | view state | flag | off |  | Contest |  | Contest |  |  |  |
| `contestPreset` | setting | choice |  | FD\|WFD\|SERIAL\|DEF | Contest |  | Contest |  |  |  |
| `contestDef` | setting | text |  |  | Contest |  | Contest |  |  |  |
| `contestId` | setting | text |  |  | Contest |  | Contest |  |  |  |
| `contestParty` | setting | text |  |  | Contest |  | Contest |  |  |  |
| `contestSent` | setting | text |  |  | Contest |  | Contest |  |  |  |
| `tqslPath` | setting | text |  |  | Uploads & Confirmations |  | Uploads & Confirmations |  |  |  |
| `eqslNickname` | setting | text |  |  | Uploads & Confirmations |  | Uploads & Confirmations |  |  |  |
| `clublogCall` | setting | text |  |  | Uploads & Confirmations |  | Uploads & Confirmations |  |  |  |
| `wavelogStation` | setting | text |  |  | Uploads & Confirmations |  | Uploads & Confirmations |  |  |  |
| `tqslLocation` | view state | text |  |  | Uploads & Confirmations |  | Uploads & Confirmations |  |  |  |
| `tqslCall` | view state | text |  |  | Uploads & Confirmations |  | Uploads & Confirmations |  |  |  |
| `tqslLocation.…` (a profile's name in hex) | view state | text |  |  | Uploads & Confirmations |  | Uploads & Confirmations |  |  |  |
| `tqslCall.…` (a profile's name in hex) | view state | text |  |  | Uploads & Confirmations |  | Uploads & Confirmations |  |  |  |
| `lastDownloadQRZ` | internal | text |  |  | Uploads & Confirmations |  |  |  |  |  |
| `lastDownloadLoTW` | internal | text |  |  | Uploads & Confirmations |  |  |  |  |  |
| `lastDownloadEQSL` | internal | text |  |  | Uploads & Confirmations |  |  |  |  |  |
| `lastDownloadEqslInfo` | internal | text |  |  | Uploads & Confirmations |  |  |  |  |  |
| `lastDownloadDxqso` | internal | text |  |  | Uploads & Confirmations |  |  |  |  |  |
| `qrzcqLastUpload` | internal | number | 0 |  | Uploads & Confirmations |  |  |  |  |  |
| `qrzRefusedUntil` | internal | number | 0 |  | Lookups |  |  |  |  |  |
| `accounts` | setting | list |  | separator "," | Online Accounts |  |  |  |  | moved |
| `lookupDefault` | setting | text |  |  | Online Accounts |  |  |  |  | moved |
| `accountOn…` (a source's number, and ":" and a label) | setting | flag | on unless 0 |  | Online Accounts |  |  |  |  | moved |
| `spotsSpothole` | setting | flag | on |  | Spot Sources | spot-sources | spotsources |  |  |  |
| `spotsSpotholePrograms` | setting | flag | on |  | Spot Sources | spot-sources | spotsources |  |  |  |
| `spotsSpotholeDx` | setting | flag | on |  | Spot Sources | spot-sources | spotsources |  |  |  |
| `spotsClusterIds` | setting | list |  | separator "," | Spot Sources | spot-sources | spotsources |  |  |  |
| `spotsCluster.….name` (a node's id) | setting | text |  |  | Spot Sources | spot-sources | spotsources |  |  |  |
| `spotsCluster.….host` (a node's id) | setting | text |  |  | Spot Sources | spot-sources | spotsources |  |  |  |
| `spotsCluster.….port` (a node's id) | setting | number | 0 |  | Spot Sources | spot-sources | spotsources |  |  |  |
| `spotsCluster.….login` (a node's id) | setting | text |  |  | Spot Sources | spot-sources | spotsources |  |  |  |
| `spotsCluster.….commands` (a node's id) | setting | text |  |  | Spot Sources | spot-sources | spotsources |  |  |  |
| `spotsCluster.….on` (a node's id) | setting | flag | on |  | Spot Sources | spot-sources | spotsources |  |  |  |
| `spotsCluster.….noSkimmer` (a node's id) | setting | flag | off |  | Spot Sources | spot-sources | spotsources |  |  |  |
| `spotsCluster.….post` (a node's id) | setting | flag | on |  | Spot Sources | spot-sources | spotsources |  |  |  |
| `spotsCluster.…` (a node's id, then .name, .host, .port, .login, .commands, .on, .noSkimmer, .post) | setting | record |  |  | Spot Sources | spot-sources | spotsources |  |  |  |
| `spotsCluster` | setting | flag | off |  | Spot Sources |  |  |  |  | moved |
| `spotsClusterHost` | setting | text |  |  | Spot Sources |  |  |  |  | moved |
| `spotsClusterPort` | setting | text |  |  | Spot Sources |  |  |  |  | moved |
| `spotsClusterLogin` | setting | text |  |  | Spot Sources |  |  |  |  | moved |
| `spotsClusterCommands` | setting | text |  |  | Spot Sources |  |  |  |  | moved |
| `spotsClustersMoved` | internal | flag | off |  | Spot Sources |  |  |  |  |  |
| `spotsPsk` | setting | flag | on |  | Spot Sources | spot-sources | spotsources |  |  |  |
| `spotsPskQuery` | setting | number | 0 | 0...3 | Spot Sources | spot-sources | spotsources |  |  |  |
| `spotsPskCall` | setting | text |  |  | Spot Sources | spot-sources | spotsources |  |  |  |
| `spotsPskArea` | setting | text |  |  | Spot Sources | spot-sources | spotsources |  |  |  |
| `spotsPskEmail` | setting | text |  |  | Spot Sources | spot-sources | spotsources |  |  |  |
| `spotsPskLast` | internal | number | 0 |  | Spot Sources |  |  |  |  |  |
| `spotsClubsotaAdded` | setting | flag | off |  | Spot Sources | spot-sources | spotsources |  |  |  |
| `spotsClubsota` | setting | flag | on |  | Spot Sources | spot-sources | spotsources |  |  |  |
| `spotsClubsotaBoard` | setting | flag | off |  | Spot Sources | spot-sources | spotsources |  |  |  |
| `spotsHrdlog` | setting | flag | on |  | Spot Sources | spot-sources | spotsources |  |  |  |
| `spotsOrder` | view state | list |  | separator "," | Spot Sources | spot-sources | spotsources |  |  |  |
| `dbRecordSpots` | setting | flag | off |  | Database | database |  |  |  |  |
| `dbKeepSpotDays` | setting | number | 30 | 0...2147483647 | Database | database |  |  |  |  |
| `dbAutoBackup` | setting | flag | off |  | Database | database |  |  |  |  |
| `dbLastBackup` | internal | text |  |  | Database |  |  |  |  |  |
| `dbLastBackupEpoch` | internal | number | 0 |  | Database |  |  |  |  |  |
| `dbPath` | setting | text |  |  | Database |  |  |  |  |  |
| `countryRelease` | internal | text |  |  | Country data |  |  |  |  |  |
| `outlinesLocation` | setting | text |  |  | Park outlines | data |  |  |  |  |
| `parkOutlinesOn` | setting | flag | on unless 0 |  | Park outlines | data |  |  |  |  |
| `uiLanguage` | setting | text |  |  | Preferences | general |  |  |  |  |
| `nightMode` | setting | flag | off |  | Preferences | general | Menu, Operating Aids |  |  |  |
| `offline` | setting | flag | off |  | Preferences | general | Menu, Operating Aids |  |  |  |
| `slowNetwork` | setting | flag | off |  | Preferences | general |  |  |  |  |
| `shortcut.…` (a menu command's id) | setting | text |  |  | Keyboard shortcuts | general |  |  |  |  |
| `firstRunDone` | internal | flag | off |  | Preferences |  |  |  |  | stored |
| `windowContainment` | internal | text |  | panels' content in their hosts, now always | Operating view |  |  |  |  | stored |
| `settingsPage` | view state | text | station |  | Settings |  | Settings |  |  |  |
| `windowFrames` | view state | JSON |  |  | Log tools |  |  |  | Reset Tool Windows |  |
| `checkLogGroup` | view state | flag | on unless 0 |  | Check Log |  | Check Log |  |  |  |
| `awardsSite` | view state | text |  |  | Awards |  | Awards |  |  |  |
| `awardsShow` | view state | number | 0 | 0...2 | Awards |  | Awards |  |  |  |
| `labelSheet` | view state | number | 0 |  | QSL Labels |  | QSL Labels |  |  |  |
| `labelClosing` | setting | text |  |  | QSL Labels |  | QSL Labels |  |  |  |
| `organizeDo` | view state | text |  |  | Log tools |  | Sort and Organize |  |  |  |
| `organizeSort` | view state | text |  |  | Log tools |  | Sort and Organize |  |  |  |
| `organizeFields` | view state | list |  | separator "," | Log tools |  | Sort and Organize |  |  |  |
| `summaryView` | view state | choice | text | text\|charts | Log Summary |  | Log Summary |  |  |  |
| `enrichLast` | view state | number | 0 |  | Enrich Log |  | Enrich Log |  |  |  |
| `importLast` | view state | number | 0 |  | Import, Export and Upload |  | Import, Export and Upload |  |  |  |
| `exportLast` | view state | number | 0 |  | Import, Export and Upload |  | Import, Export and Upload |  |  |  |
| `uploadLast` | view state | number | 0 |  | Import, Export and Upload |  | Import, Export and Upload |  |  |  |
| `timeShiftZone` | view state | text |  |  | Log tools |  | Time Shift |  |  |  |
