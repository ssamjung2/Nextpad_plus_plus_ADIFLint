# Operating and hunting

The Operating view puts what you need in one window: the map, the spots, your log, and the QSO panel that logs the
contact. Open it with **⌘2**.

![The Operating view in Spots Focus: the live map over the Spots panel and Operating Aids, and the QSO panel filled in for a station in Mauritius](images/spots-focus.png)

*Spots Focus: the map and spots in step, “Elmer” Operating Aids with what to send next, and the QSO panel ready to log.*

| I want to… | Go to |
|---|---|
| Log contacts quickly | [The QSO panel](#the-qso-panel) |
| Find a station I need | [Hunting](#hunting) |
| Choose where the spots come from | [Where spots come from](#where-spots-come-from) |
| Know what to say or send next | [“Elmer” Operating Aids](#elmer-operating-aids) |
| Work a contest | [Contests](#contests) |
| Arrange the window my way | [Layouts and panels](#layouts-and-panels) |

## The QSO panel

**Start Logging**, in the ADIF Lint menu, opens it. Type the call, check the rest, and press **Return**.

- **The lookup** fills the fields you left empty. **Country data** works offline. **QRZ.com** and **HamQTH** need
  [an account](online-services.md#look-up-callsigns). Choose one beside **Look up**.
- **The band follows the frequency**, and the reports default to 59 or 599.
- **Your station's fields** (call, grid, power, rig) carry over from the last contact, or come from the profile you choose
  beside **Station**.
- **A duplicate** gets a warning: the same call, band and mode on the same UTC day. The same activator at another park is
  not a duplicate.
- **Parks** can be typed by name: type "yellowstone" in **Their park** and choose it from the list. This needs
  [POTA's park list](world-map.md#offline-maps).

Under the call, one line says whether the contact is a duplicate, or what it is new for. The line above **Log QSO** says
**Ready to log**, or what is still missing.

Your station's fields, what the lookup found, and the upload and QSL status are folded to a line each. Click a triangle to open
one. **Fields…** chooses which fields the panel shows. To type in a paper log, untick **Now** beside the time.

**To correct a logged contact**, double-click its **#** in the Log Table. It opens in the QSO panel; press **Save
Changes** when it's right. A contact you were half way through typing is kept, and comes back.

### Who am I working?

**QSO Details** shows who has answered, and why the contact is worth having: a new country, a new band, a new park, or one
you have worked before. It also gives the distance and bearing, and the time where they are. Click its button at the right
of the toolbar to show it.

## Hunting

Choose **Spots & Hunting...** from the ADIF Lint menu. The Spots panel and the map show the same stations: choose one in
either and the other follows.

1. Tick what you're after in the **Hunt** row. With nothing ticked, every spot shows.

   | Tick | Shows |
   |---|---|
   | **DX** | Stations outside your country |
   | **POTA**, **WWFF** | Activators at parks and nature reserves |
   | **Grids**, **CQ zones**, **ITU zones** | Stations in a square or zone you haven't worked |
   | **Park-to-Park** | Other activators, while your own activation runs |
   | **Watch List** | The calls, parks and countries on [your watch list](world-map.md#the-watch-list) |

2. Choose **Needed first**, or **Needed only** to hide what you already have. The **Needed** column says what each station
   brings: **NEW DXCC**, **NEW park**, **new band**, **new mode**.
3. Click a band to see only that band. The number in brackets is how many stations are on it.
4. **Double-click a station** to put it in the QSO panel: its call, frequency, mode and park.
5. Work it, and press **Return**.

On the map, **⌥⌘G** goes to the best station you need, and again to the next.
[World Map](world-map.md#who-is-on-the-air) says what the markers mean and how stations are ranked.

### Where spots come from

POTA's and WWFF's spots come straight from those programs. Everything else is in **Settings → Spot Sources**.

<img src="images/spot-sources.png" width="640" alt="Settings, Spot Sources: Spothole, PSKReporter, two DX cluster nodes, ClubsOTA and HRDLog.net">

| Source | What it brings | To begin |
|---|---|---|
| **Spothole** | The DX clusters, and POTA, WWFF, GMA, WWBOTA, IOTA and other programs | On already |
| **PSKReporter** | Who hears whom on the digital modes, your own signal included | On already |
| **DX cluster nodes** | Spots as the node sends them, and a place to post yours | **Add…**, then choose a node |
| **ClubsOTA** | Park activations, from an independent club programme | **Add…** |
| **WSJT-X, JTDX** | What your own station is decoding | Add the program in [Applications](programs-and-sync.md) |

Nothing is fetched until the map shows spots or the Spots panel is open. SOTA's spots are left out, because SOTA's terms
don't allow software like this to use them without approval.

### Spot others, or yourself

**Spot when logging**, at the foot of the QSO panel, posts a spot each time you press **Log QSO**. Every box is off until
you tick it.

- **The station, on the DX cluster** spots the station you worked. It needs a cluster node, connected.
- **Myself, on pota.app** opens POTA's page for you to spot yourself. POTA gives programs no way to do it for you.
- **Myself, on ClubsOTA**, **My frequency, on HRDLog.net On Air** and **The QSO, on OpenHamClock's map** show once you
  have added those accounts.

Nothing is spotted while a contest runs, except to your own OpenHamClock.

## “Elmer” Operating Aids

An Elmer is the experienced ham who helps a new one. This panel does a little of that: it follows the contact in the QSO
panel and shows what is useful now.

- **Now** says what matters: which opportunity this is, a duplicate, or how your activation stands.
- **Send next** has the words for each step of the contact, with the calls, reports and names filled in. Click a step to
  copy it into your keyer or digital-mode program. It gets a tick, and the next step opens.
- **Before** lists your earlier contacts with the station, and your notes from them.
- **You might** suggests something to talk about, or good practice to follow. **Skip** brings another.
- **Reference** has the IARU band plan for the band you're on, and the Q-codes. It shows while no call is typed.

It knows whether you are hunting, activating, in a contest, working a satellite, or simply having a chat.

**Control-click the panel** for its menu: which scripts to show, **Edit Scripts…** to write your own, **Station Facts…**
for your name and town, the text size and the look. Nothing is ever sent for you.

There are scripts for phone, CW, RTTY and keyboard modes such as PSK31. FT8 and FT4 have none, because their program
writes its own messages.

## Contests

Choose **Start Contest...**, pick the contest, type your exchange and press **Start**. The QSO panel then asks for the
other station's exchange, counts your serial number, and warns of a duplicate by that contest's own rule.

| Kind | Which |
|---|---|
| Field days | ARRL Field Day, Winter Field Day |
| DX contests | CQ WW, CQ WPX, ARRL International DX, IARU HF |
| North American | November Sweepstakes, NAQP, North American Sprint, ARRL 10 and 160 Meter |
| State QSO parties | Any, with the party's contest name and your county or state |
| Everything else | **Serial numbers**, with any contest's name |

When it's over, choose **End Contest** from the toolbar's **Contest** menu, then **Export... → Cabrillo** for the file to
send in. The rules were read in October 2026, so check the current ones before a contest.

## Layouts and panels

The menu beside the views, named for the layout in use, has four to start from. The QSO panel stays at the right in all of
them.

| Layout | Shows | Opens with |
|---|---|---|
| **Map Focus** | The map | **Start Logging** |
| **Log Focus** | The log over QSO Details | **Start Contest...** |
| **Spots Focus** | The map over the spots and Operating Aids | **Spots & Hunting...** |
| **All-in-One** | The map over the log and the spots | |

**To change a layout:**

- **Show or hide a panel** with its button at the right of the toolbar.
- **Move a panel** by dragging its header: to another panel's edge to sit beside it, to its header to become a tab, or to
  its middle to swap.
- **Resize** by dragging the line between two panels.
- **Give a panel a window of its own**, for a second display, with **Open in New Window** in its **⋯** menu.

Each layout keeps your changes. **Restore Default Layout** undoes them, and **Save Layout As…** keeps yours under a name.

**Clocks** shows UTC, your local time and any other places you add. Control-click it to add a clock, or to change a
clock's look.

## Follow your radio

The QSO panel can take its frequency, band and mode from your radio, through Hamlib's `rigctld`, N1MM Logger+ or
MacLoggerDX. [Other programs and Sync](programs-and-sync.md#follow-your-radio) says how. ADIF Lint only reads the radio; it
never changes anything on it.

## Good to know

- **No frequency from a spot?** Reports of who hears whom aren't invitations to call. Look for one with a spotter's
  comment.
- **Using a phone's hotspot?** Turn on **Slow Network Connection** in **Settings → General**. Spots then come every five
  minutes, and the heavy downloads wait.

In full detail: [the QSO panel](../reference/qso-panel.md), [Spots](../reference/spots.md),
[Operating Aids](../reference/operating-aids.md), [contests](../reference/contests.md),
[views and layouts](../reference/views-and-layouts.md), and [QSO Details, Static Map and Clocks](../reference/panels.md).
