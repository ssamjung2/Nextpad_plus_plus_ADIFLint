# QSO Details, Static Map and Clocks: reference

For the everyday version, see the guide: [Operating and hunting](../guide/operating.md).

## QSO Details

**QSO Details** shows who you are working as you type the call in the QSO panel, as the Map's selected
panel does for a spot:

- the call, the operator and where they are, from the QSO panel and its lookup;
- **Why this contact**: on your watch list; a duplicate (this call on this band and mode today,
  UTC, which a program counts once); in an activation, new for it; otherwise a new DXCC entity,
  band or mode for this log, or worked or confirmed there already; park to park when they give
  a reference, and a park you haven't hunted; and your QSOs with the call before;
- **Lookup**: what the lookup found (see [Looking up the call](qso-panel.md#looking-up-the-call)): country
  and zones, grid, distance and bearing, local time, LoTW, worked before in your other logs, the
  park;
- **This QSO** (band, frequency, mode and reports), and **Your QSOs with this call**, the latest first.

After **Log QSO** it keeps the contact just logged, marked **Logged**, until you type the next call or make another log active.

**A logged QSO:** choose a row in the Log Table and QSO Details shows that QSO instead, under a line naming it ("Logged QSO
#2: K7BKV, 2026-10-02 15:04"). It shows the operator and where they are, and the grid square, distance and bearing from where
you were. It also shows the park, how the QSO was confirmed (LoTW, QSL card, eQSL, or not yet) and the comment. Under those come
the QSO itself and your QSOs with the call. With several rows chosen it shows the first, and says how many more. **Back to New
QSO**, typing in the QSO panel, or making another log active brings back the contact in the QSO panel.

## The Static Map

The **Static Map** shows the contact in the QSO panel and your station on a small map, with the way
between them and the distance and bearing under it. Both are always in view, with their surroundings: however
near the contact is, the map shows about 2,400 km across and down. Coasts, lakes and international borders are
Natural Earth's (1:50 million, and 1:10 million when you choose a small region); closer in, so are the lines of states and provinces.

- **The contact** is where its details put it, the best first: the LAT and LON you typed; a grid
  square you typed (four characters or more); a park you typed, when POTA's park list (Settings →
  Reference Data) has it; the callbook's position, else its grid square; where its spot places it;
  else in its country (roughly). A field the lookup filled counts as the callbook's until you change
  it, so an activator is at the park, not at home. The caption names the place: its grid square or
  park, else its position in degrees; placed by its country, it says **Approximate home location** and the country.
  The Interactive Map marks the contact at the same place (see
  [The contact you are logging](map-on-the-air.md#the-contact-you-are-logging)).
- **Your station** is where MY_LAT and MY_LON put it, else at MY_GRIDSQUARE (a station profile's
  or a park's), else at Your Station's grid in Settings, else at the grid the log uses most (as
  the Map's home).
- **Spot Info** (the ⓘ button, on at first): while the station is spotted, a card of its spot:
  what to tune, why it is worth having, its park, and how fresh the spot is, whatever the hunt's ticks and the Map's filters leave out. The card sits in a
  corner clear of both stations.
- After **Log QSO** it keeps the contact just logged, its caption marked **Logged**, until you type the next call or make another log
  active.
- **A logged QSO** chosen in the Log Table is shown instead, as in QSO Details. The map shows the way from where you were (the
  record's MY_LAT and MY_LON or MY_GRIDSQUARE, else your station), and the caption starts with the line naming the QSO. With
  several rows chosen, the others are small dots and the map fits them all. Typing in the QSO panel brings back its contact.

Right-click the map for its menu; a frame's ⋯ menu has the same items. Each choice is kept:

- **Size**: **Small**, **Medium** or **Large** makes the map about 180, 280 or 420 points high. In the Operating or
  Activation view the frame's divider moves to fit, taking the room from the frames under it first. In its own window, the
  window's height changes. **Fill the Frame** (at first) lets the map fill whatever room it has.
- **Show**: **The Contact** (with your station and the way between, at first), **Spots (the Hunt's)** and **Log History (Your
  QSOs)**, each a tick.
  - Spots are the stations the Spots panel lists (else the Interactive Map's On the Air), as small dots. Those you need are
    green, and the one chosen in the Spots panel is a larger pink dot, rimmed in white, with its call.
  - Log History draws your QSOs, each where its record says (LAT and LON, a grid square), else in its country. Confirmed
    QSOs are solid dots, the others rings.
  - **Spots' Colour**, **Chosen Spot's Colour** and **Log History's Colour** give each a colour of your own (**Standard** puts
    the first one back). With a colour of your own, the spots you need are in it and the others are fainter.
  - With The Contact unticked, the caption names the region and what is shown.
- **Overlays**: **Grid Squares** (fields across much of the world, squares closer in), **Countries** (their names, where there is room; the borders are always drawn), **US States**,
  **CQ Zones**, **ITU Zones** and **Day and Night** (where it is night now, shaded and drawn again each minute).
- **Region**: **Follow the Contact** (at first: the contact and your station in view), **Whole World**, a continent, or
  **Choose Region…**: drag a box on the map (Esc to stop). The box is kept as **My Region**, there to choose again.
- **Copy Map** puts a picture of the map and its caption on the clipboard.

## Clocks

The **Clocks** panel shows the time in LED digits, each clock with its date: **UTC** (green, the
time QSOs are logged in) and your **local** time (amber, with your time zone) at first.

- Control-click between the clocks for the panel's menu. **Add Clock** adds another: UTC or local
  time; a city operators often keep (New York, Chicago, Denver, Phoenix, Los Angeles, Anchorage,
  Honolulu, London, Berlin, Tokyo, Sydney); or any time zone under **Other Time Zones**, by region.
  A city's clock is blue and named for its city. **Remove Clock** removes one (the last one stays).
- Drag a clock to move it: a line shows where it will go. **Move Left** and **Move Right** in its
  menu (dimmed at the ends), **Option-Left Arrow** and **Option-Right Arrow** with the keyboard on it
  (Tab reaches a clock with keyboard navigation on), and VoiceOver's actions move it too; VoiceOver
  says its new place.
- Control-click a clock for its own menu, which sets how that clock looks:
  - **Style**: **Digital** or **Analog**. Digital has two faces: **LED**, seven-segment digits
    that lean a little, and **VFD**, the upright dot-matrix characters of a vacuum fluorescent
    display, each glowing, with the unlit dots faintly there. Analog has three faces in the panel's LED look:
    **Studio**, a ring of sixty LEDs that fills with the seconds, as in a broadcast studio;
    **Dial**, a numbered scale like a rig's dial (with 13 to 24 inside when the clock is 24-hour);
    and **Minimal**, bars and a dot that goes round with the seconds.
  - **Colour**: **By Time Zone** (UTC green, local amber, a city's blue), or green, amber, blue,
    red, violet or white.
  - **Size** and **Label Size**: small, medium or large; the label size is the name's
    (LOS ANGELES · PST) and the date's.
  - **Time Format**: **24-Hour** or **12-Hour** (AM and PM lit beside the digits, or on the face),
    and **Show Seconds**.
  - **Show Date**.
  It also has Add Clock and **Remove This Clock**. Each clock keeps its own look.
- The clocks share the panel's width, as many to a row as fit; each row is as tall as its tallest
  clock.
- Out of ADIF Lint's window, the clocks are in a window of their own, a normal window: it stays on screen while you
  work in another application, and goes behind Nextpad++'s window when you click there. Click it to bring it in
  front. It can be minimised, and shows in Mission Control and when you cycle windows with ⌘`. It opens where you
  left it, at the size you left it, also after Nextpad++ starts again (the first time, in the middle of the
  screen); the layout in use keeps its place, as it does for every panel's own window.
