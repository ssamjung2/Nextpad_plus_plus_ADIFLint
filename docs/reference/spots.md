# Spots: reference

For the everyday version, see the guide: [Operating and hunting](../guide/operating.md).

## The Spots panel

**Spots & Hunting...** opens the Operating view in its Spots Focus layout, with the **Spots** panel beside the Map
(**Spots…** in the QSO panel opens the panel alone). The panel is where you hunt: every station on the air that your
hunt keeps, in one table. It is an operating panel: a window of its own, or a frame of the Operating view, and in the
Panels menu. Its spots come from:

- **POTA** (`api.pota.app`) and **WWFF** (`spots.wwff.co`), asked as it opens and every minute while it shows;
- the **spot sources** turned on in Settings → Spot Sources (Spothole, DX cluster nodes, PSKReporter, ClubsOTA, and
  what WSJT-X decodes while Sync Activity listens), their spots of the last 30 minutes, while the panel shows. Spothole
  brings GMA, WWBOTA, ZLOTA, IOTA and many more programs; SOTA's terms don't allow software like this to use its
  data without approval, so it is left out.

A station spotted on a band is one row, its newest spot (a program's spot before a plain one); a station is never
listed for your own signal or for what it heard.

**The hunt**, in the row at the top, is what you are looking for. Tick any number; a spot shows if it matches one:

- **DX**: the DX cluster's spots (and the other feeds' plain ones) of stations outside your DXCC entity (Settings →
  Your Station).
- **POTA** and **WWFF**: those programs' activators.
- **Grids**: stations in a grid square you haven't worked, where the spot gives the grid.
- **CQ zones** and **ITU zones**: stations in a zone you haven't worked, from the spot's grid (or the park's place),
  else from its DXCC entity. An entity that spans several zones (the USA, Canada, Russia...) counts only when the spot
  gives a grid.
- **Park-to-Park**: other parks' activators, the parks you haven't hunted first; there only while your activation
  runs (it is the Activation view's **Park-to-Park** button too).
- **Watch List**: the calls, references and DXCC entities on your [watch list](map-on-the-air.md#the-watch-list).

With nothing ticked, every spot shows. Beside it, **All**, **Needed first** or **Needed only**: Needed first puts what
your log needs first (a new DXCC entity, zone, park or grid, then a new band, then a new mode); Needed only keeps only
those.
The hunt is one everywhere: the Map's **On the Air** shows the same spots, its sidebar's **Hunt** card ticked the same,
and it is kept for next time.

**The band strip** under it counts the hunt's spots on each band, in brackets ("20m (12)", "All (48)"): click a band to
show only it, **All** for every band. It is the Map's band filter too. The **mode** pop-up keeps one mode group (CW, Phone
or Data, a submode with its mode: USB is Phone, FT4 Data) or every mode; the Activation view's mode buttons set it as
well. **Submode** then keeps one of the group's modes (SSB, FT8, FT4...), each listed with how many spots it has now; it
is dimmed under All modes. The search field filters by call, park or country. In a panel too narrow
for every band on one line, the strip is a menu of the same bands.

**Filters**, beside the search field, hides the hunt's ticks, the mode and the band strip, and the search field stays;
while they are hidden the button counts those that are on ("Filters (2)"). The **ⓘ** beside it says what the colours
mean: hover over it, or click it to keep it open. How many spots there are, and when they came, is under the table in
the panel's own window, and in the status bar of ADIF Lint's window when the panel is in a view ("Spots: 536 of 1165 ·
02:13 UTC"; hover over it for the whole sentence and the sources).

The table's columns: **Age** (minutes since the spot, or its UTC time when older than an hour), **Call**, **kHz**,
**Mode**, **What** (the park or reference and its name, else the station's DXCC entity), **Needed**, **Distance** and
**Bearing** from your grid (to the park, where pota.app or spots.wwff.co says where it is; ≈ when only the country is
known), **Source** and **Comments**. Click a heading to sort. Right-click the headings to choose the columns: besides
those, **Submode**, **Country**, **Grid**, **CQ Zone**, **ITU Zone** and **Spotter** (≈ before a zone taken from a
country that spans several). Drag a heading to move its column; **Reset Columns** puts back the first ones. Both the
headings' menu and the rows' menu have **Hide Filters** and **Hide Buttons** (or Show); with the buttons hidden, the
rows' menu still has **Use in New QSO** and **Refresh**.

- **Needed** says what the station brings your log: **NEW DXCC**, **NEW park** (**NEW reference** for WWFF and the other
  programs), **NEW grid**, **NEW CQ 5** and **NEW ITU 8** (while those ticks are on), **new band**, **new mode** (in
  green), **today** (blue: already worked today on that band), **confirmed** or **worked**. It reads the log in front
  (named by "Log:" above the table in the panel's own window) and, for parks and references, your logs folder too. References logged in SIG_INFO for any program, and in IOTA, count as worked.
- **Choose a row**: the Map chooses that station too and shows it (On the Air); choose a station on the Map and the
  panel chooses its row.
- **Double-click** a spot (or select it and press **Use in New QSO**) to fill CALL, FREQ, BAND, MODE and the reference:
  SIG (POTA or WWFF) and SIG_INFO, plus POTA_REF or WWFF_REF. A Spothole spot gives SIG the program (GMA, WWBOTA...)
  and SIG_INFO its references, IOTA for an IOTA spot, and GRIDSQUARE when the QSO panel shows it and Spothole knows
  where the reference is. SSB gets SUBMODE LSB below 10 MHz (except 60 m) and USB above; FT4 becomes MFSK with SUBMODE
  FT4; Spothole's DV becomes DIGITALVOICE, and its PHONE leaves MODE for you to choose. The status line says what was
  copied to the QSO panel, or which site didn't answer.
- If the QSO panel shows none of SIG_INFO, POTA_REF and WWFF_REF, SIG and SIG_INFO rows are added so the reference is
  logged.
- **Refresh** asks POTA and WWFF again now.

## How spotting works

A spot says a station is on the air now: its call
and frequency, posted by someone who heard it.
- **DX cluster spots** are posted by operators to a DX cluster node, which passes each one on to
  every node it is linked to: "the spot will be forwarded to all other connected stations"
  ([DXSpider manual](https://www.dxcluster.org/usermanual_en-4.html), v1.51). So posting to one
  node reaches the network, and the QSO panel posts to one: the node marked **Used for spotting**, the
  first in the list that takes your spots (drag another above it to use that one).
- **Skimmer spots** come from the [Reverse Beacon Network](https://www.reversebeacon.net/)
  (RBN): receivers that decode CW, RTTY and FT8 and spot every station calling CQ. They are
  decoded by machine (their spotter's call ends in `-#`, so **Leave out skimmer spots** can drop
  them), and there can be tens of thousands an hour ([DXSpider's RBN page](https://wiki.dxcluster.org/wiki/RBN.mojo),
  8 February 2025). The RBN's own servers "have no filtering features" and are meant for clusters
  to connect to, so turn skimmer spots on at a node instead (its `set/skimmer`; **Insert
  Command**). They show who hears your CQ, and where a band is open.
- **Program spots** are activators at parks, summits and other places (POTA, WWFF, GMA...):
  Spothole and ClubsOTA gather them.
- **Reception reports** (PSKReporter) are what digital-mode programs such as WSJT-X decoded,
  sent by themselves: who hears whom, not spots.
- **Posting:** spot other stations, not yourself, on a DX cluster, and check a call before you
  trust a spot. Contests have their own rules: CQ WW's 2026 rules say "Self-spotting or asking to be
  spotted is not permitted", and skimmer spots are for assisted entries; the QSO panel doesn't spot
  during a contest. POTA asks activators to spot themselves, on its own site
  ([POTA rules](https://docs.pota.app/docs/rules.html)); ClubsOTA does the same for its programme.

## The spot sources

**Spot Sources:** where the Map's Spots layer and the Spots panel get their spots, and where the QSO panel posts yours (see [Spots on the map](map-on-the-air.md#spots-on-the-map) and [Spots](#the-spots-panel)); nothing is fetched until you tick
**All** on the Spots row of the Map's Layers card (the Map's Spots layer), or the Spots panel shows. Each card's pill
says what it is doing: **Ready** (it starts when the Map shows spots or the Spots panel shows), **Connecting** or
**Asking**, **Connected** or **Receiving**, **Not answering**, or **Off**.

The sources:
- **Spothole** (on at first; it can be switched off, not removed): spothole.app's spots every
  2 minutes, from POTA, WWFF, GMA and other programs, and the DX clusters it reads; SOTA left out.
  It never sends a login and never posts. Its card chooses what to ask it for: the programs'
  spots, plain DX spots, or both.
- **DX cluster nodes** (none at first: **Add…** → **DX Cluster Node**, as many as you like,
  each its own connection and card). **Node** is the cluster's `host:port`. The list offers
  nodes from [NG3K's list](https://www.ng3k.com/Misc/cluster.html) (updated 31 July 2026: "a
  representative selection of normally reliable and consistent nodes", all logging in with a
  callsign) and [DXCluster.info's](https://www.dxcluster.info/telnet/index.php) (7 November
  2026), and nodes' own pages: G1FEF's and G6NHU's (UK, with the RBN), Spothole's own node, K1TTT, N2WQ, WB3FFV,
  W3LPL, W4MYA, K4ZR, W9PA, AE5E, NC7J, N6WS, VE4CDX, F5LEN, IZ3MEZ and G5GDX; each one's
  tooltip says its software and what its list says of it. Neither list says whether a node is
  up. **Name** is what the card calls it (the node's call when empty). **Login** is the callsign
  to log in with, your callsign from Your Station when empty. **Then send** takes commands to
  send after logging in, `;` between them; they are the node's own (see its `help`). **Insert
  Command** adds ones the node's software documents for choosing spots: CC Cluster's
  `set/skimmer`, `set/noskimmer`, `set/ft8`, `set/noft8`, `set/ft4` and `set/noft4` (from NG3K's
  list), DXSpider's `set/skimmer`, `unset/skimmer`, `accept/rbn`, `reject/rbn`, `enable/ftx`,
  `disable/ftx` and `set/dxgrid` (its [command reference](https://wiki.dxcluster.org/wiki/DXSpider_User_Command_Reference),
  edited 17 July 2025, and RBN page), and AR-Cluster's `set dx filter not skimmer` (as DXLab's
  wiki gives it). **New QSO may post my spots to this node** is on unless the node's page says
  posting needs a password or a registration (IZ3MEZ, G5GDX's node): ADIF Lint never logs in
  with a password, so such a node is for reading spots. Each node reconnects after 15 seconds,
  then 30, and so on up to 10 minutes, and stops if it asks for a password or refuses the login.
  A spot posted is **spotted** when the node echoes it back, **not spotted** when it refuses it,
  and **sent, not confirmed** when it says nothing within 10 seconds. The connections are plain
  telnet, unencrypted, as DX clusters are. **Save** keeps a card's changes; **Remove** asks
  first, then removes the node: its spots leave the Map, and its login and commands go with it.
- **PSKReporter** (on at first; it can be switched off, not removed): reception reports of
  digital modes from `retrieve.pskreporter.info`, asked no more than every 5 minutes, as
  PSKReporter asks, and at most 1,000 at a time; then its live feed (`mqtt.pskreporter.info`) brings
  the new ones as they come. **Reports** chooses which:
  - **My callsign** (at first): the last hour's reports with the callsign on either
    side: your signal and the stations that heard it, and the stations your station
    heard, if your program uploads what it hears (in WSJT-X: Settings, Reporting, Enable
    PSK Reporter Spotting; WSJT-X User Guide 3.2.0, section 6.5). There are none unless
    you transmitted or uploaded in that hour; the status line then says so.
  - **Around my grid square**: the last half hour's reports with either station in your
    4-character square (Your Station's grid, else the log's most used MY_GRIDSQUARE): who
    the stations around you heard, and who heard them, so there is something to see when
    you are off the air. A square's half hour can be a thousand reports.
  - **My state** and **My ARRL section's region**: the reports with a station in that state, or in the states of
    the section's ARRL division. PSKReporter can't be asked by state, so ADIF Lint asks for the squares over it and
    keeps the reports inside it. **State or section** names it (`WI`; a section such as `EMA` or `STX`); empty,
    it is where Your Station's grid is.

  **Callsign** is the one to ask about: your own (Your Station) when empty, or another,
  such as a club station's or a portable call. **Your email** is optional: PSKReporter
  asks the programs that query it for a contact address (its `appcontact`), and ADIF Lint
  sends one only if you enter it. **Save** keeps the changes.
- **ClubsOTA** (with its account, or added with **Add…**): its spots of park activations, every
  minute, without a token; its card chooses its own spots and the RBN's (at first) or its whole
  board, which adds POTA's (Spothole has those too). With its account, its switch also offers
  **Myself, on ClubsOTA** in the QSO panel's Spot when logging; **Account…** opens the account. Added without its
  account, its card has **Remove** (it asks first).
- **HRDLog.net On Air** (with its account): not spots, but your frequency, mode and rig shown on
  hrdlog.net; its switch offers **My frequency, on HRDLog.net On Air** in Spot when logging. It
  has nothing to set; **Account…** opens the account.
