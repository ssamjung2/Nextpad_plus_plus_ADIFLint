# Views, layouts and panels: reference

For the everyday version, see the guide: [Operating and hunting](../guide/operating.md).

## The views

ADIF Lint has one window for operating, in one of four views. Choose one at the left of its toolbar, in the ADIF Lint
menu under **Views**, or with **⌘1** to **⌘4** while the window is in front (in the editor those keys are Nextpad++'s):

| View | Key | What it shows |
|---|---|---|
| **World Map** | ⌘1 | The [Interactive Map](map.md) alone, its controls in the toolbar. |
| **Operating** | ⌘2 | [The panels you operate with](#the-operating-view), in the layout you choose. |
| **Logbook** | ⌘3 | The [Log Table](logbook.md) alone. |
| **Activation** | ⌘4 | [The activator's view](#the-activation-view): the QSO panel the whole height on the left; on the right QSO Details beside the Static Map, then the log, then the spots; the mode, Spot Myself, Park-to-Park, Offline and Night in its toolbar. |

World Map and Logbook keep their panels: nothing in them is closed or moved by a slip. The Operating view and Activation
are the ones you arrange. Going from view to view keeps what you were doing: a half-typed QSO, the Operating
view's layout, the Map's place. A panel in a window of its own goes into the view that has it when you choose that view.

The window opens filling the screen, beside the menu bar and the Dock; you can make it smaller while it is open, and as
large as the screen again whichever frames it holds, or full screen with its green button. Closing it closes the panels in it.

To have a panel in a window of its own, on another display say, choose **Open in New Window** in its frame's **⋯** menu,
or in the Map's **More** menu.

## The Activation view

The Activation view is for activating a park or summit: you are the one being called, often on a phone's connection,
sometimes with none. It opens with the QSO panel the whole height on the left, so **Log QSO** is always in sight; on the
right QSO Details beside the Static Map, then the log, then the spots. Its toolbar, after the views:

- **Mode**: **CW**, **Phone**, **Data** and **All**. CW, Phone and Data put that mode in the QSO panel and keep the
  [Spots panel](spots.md#the-spots-panel) to it: Phone puts in SSB, or the phone mode of the last phone QSO in the log; Data puts in FT8, or
  the data mode of the last data QSO. **All** lists every mode in the Spots panel and leaves the QSO panel's mode as it
  is; it is lit at first, while the hunt keeps every mode. Otherwise the one lit is the QSO panel's mode, however it got
  there. A submode counts with its mode: USB and LSB are Phone, as are D-STAR, C4FM and the other digital voice modes;
  FT4, PSK31 and RTTY are Data. While the QSO panel follows a radio that gives the mode, the buttons wait: the radio says.
- **Spot Myself**: spots you at your park on the QSO panel's frequency and mode. pota.app opens in your browser to spot
  you there (POTA lets no program post spots), and ClubsOTA gets your spot when you use it (not again for the same park,
  band and mode within 10 minutes). It works during a POTA activation (Start Activation, or MY_POTA_REF in the QSO
  panel) once the QSO panel has your frequency; until then it is dimmed, and its tooltip says why. While a contest runs
  it asks first, as contests often don't allow spotting yourself: **End Contest and Spot**, **Spot Anyway** or
  **Cancel**. Nothing in Offline Mode.
- **Contest** (a checkered flag), while a contest runs: its name, **End Contest**, and **Contest…** to open its window.
  The Operating view's toolbar has it too.
- **Park-to-Park**: hunts other parks' activators while your activation runs, those at parks you haven't hunted first.
  It is the same switch as the Park-to-Park tick in the [Spots panel](spots.md#the-spots-panel) and on the map; lit while on, dimmed
  when no activation runs.
- **Offline** and **Night**, at the right: [Offline Mode](settings.md#offline-mode) (nothing fetched or sent, for when there is no
  signal) and [Night Mode](settings.md#night-mode) (red, for your night vision), lit while on. They are the same switches as in
  Settings → General and the ADIF Lint menu.
- **A button for each panel**, at the far right, as in the Operating view: lit while its panel shows; click one to show
  or hide it.

Its frames are yours to arrange, as the Operating view's are: close one, split it, put it in a tab or move it, and drag
the lines between them. The view keeps them as you left them. **Restore Default Layout** in Layout Options brings back
its five panels as they came, and **Reset Panel Sizes** evens out their sizes.

## The Operating view

The **Operating view** of ADIF Lint's window holds the panels you operate with, each in a frame,
so nothing hides behind anything else. You choose which panels it holds and where; ADIF Lint keeps
the arrangement for next time.

Its toolbar has two parts. At the left, after the views, is the **layout menu**, named for the
layout in use (Map Focus, Log Focus, Spots Focus, All-in-One, one of your own…): click it for Layout Options, the same menu
as in the ADIF Lint menu. Beside it is the **mode**, as in the Activation view's toolbar: **CW**, **Phone** or **Data** puts
that mode in the QSO panel (Phone SSB or the phone mode you last logged, Data FT8 or the data mode you last logged) and
lists only its spots; **All** lists every mode's spots and leaves the QSO panel's mode as it is. The two toolbars' mode
buttons are one setting: change it in one view and the other follows.

At the right are **Offline** (nothing fetched or sent, for when there is no signal) and **Night** (the red look that keeps
your night vision; the Mac's own appearance stays as you set it), each lit while it is on, then a **button for each panel**
(QSO, Log Table, Spots, QSO Details, “Elmer” Operating Aids, Clocks), lit while that panel shows, wherever it
shows: click one to show or hide its panel. A panel the layout has no place for gets a frame of its
own: the Log Table and Spots under the largest frame, the others at the right. The Static Map has no button here (it is the
Activation view's; Panels shows it in the Operating view as before). When the window is too narrow for
them, the panel buttons move into the toolbar's overflow menu (») at its right, as Show and Hide items. While a contest
runs, a **Contest** menu (a checkered flag) sits before Offline and Night: the contest's name, **End Contest**, and
**Contest…** to open its window.

### Opening it

- **Start Logging** opens it for everyday logging (the Map Focus layout): the Map, the QSO panel beside it. The Map is
  set for operating each time: **On the Air**, spots from the **last 5 minutes**, the hunt as you ticked it (see
  [Spots](spots.md#the-spots-panel)), and zoomed to **2.5×** about your Home View, or about where the map was (your station while
  that can't be told yet).
- **Start Activation...** opens the Activation view and then the Start Activation window: the QSO panel the
  whole height on the left, so Log QSO is always in sight; on the right, QSO Details beside the
  Static Map, then the activation's log, then the spots (arrange them as you like: see [The Activation view](#the-activation-view)). Press Start to open the activation log
  with its station profile and fields ready (see
  [Station profiles and activations](profiles-and-activations.md)).
- **Start Contest...** opens the Log Focus layout: the log over QSO Details, the QSO panel beside them (see
  [Contests and Field Day](contests.md)).
- **Spots & Hunting...** opens the Spots Focus layout: the Map over the spots and Operating Aids, the QSO panel beside them.
- **Operating**, under Views in the ADIF Lint menu, opens it as you left it.

Start Logging and Start Contest need an ADIF log open, as the QSO panel does: on anything else they say why and leave
everything as it was. Start Activation can start a new log file instead. Each keeps what you have typed in the QSO
panel, and gives its call field the keyboard. The status bar along the window's bottom shows the log, the last action, a
short summary from each panel that has one (the Spots panel's count, the Log Table's, Sync Activity's state: hover one
for the whole sentence, or click it to keep it open) and the UTC date and time.

### The panels

**Panels** (in the ADIF Lint menu, beside Layout Options) shows or hides each one. Each
item says what it will do (**Show Interactive Map**, **Hide Interactive Map**). The Operating view's toolbar has a button for
the ones you use most, lit while it shows; in its own window, the Map's **More** menu has a **Panels** menu of the same
ones. A panel opens in the view when the view holds it, else in a window of its own (its toolbar button always gives it a frame). **Place ▸**, at the end of
**Panels**, puts a panel beside a frame or in a tab with it, in the Operating and Activation views; so does dragging its button
from the toolbar onto a frame.

A panel's window is titled with its name in the language ADIF Lint shows, and follows a change of language at once,
with no restart, as its frame in ADIF Lint's window does (the Interactive Map's when it next reads the log). The Static Map, QSO Details and “Elmer” Operating Aids are panels
to look at: a click in one leaves the keyboard where it was (in the editor), unless you click its title bar or
something you type in.

| Panel | What it is for |
|---|---|
| **QSO** | Logging a contact ([Logging with the QSO panel](qso-panel.md)). |
| **Log Table** | The log as a sortable, editable table ([Log Table](logbook.md)). |
| **Interactive Map** | Where you've worked, and who is on the air now ([Interactive Map](map.md)). |
| **Spots** | The activators and stations spotted, as a table ([Spots](spots.md#the-spots-panel)). |
| **QSO Details** | Who you are working, why the contact is worth having, what the lookup found. |
| **Static Map** | The contact and your station on a small map, and the spot's card. |
| **“Elmer” Operating Aids** | Facts for what you are doing (Everyday, Hunting, Activating, a satellite's pass), the scripts as steps, your QSOs with the call before, suggestions, and the band plan and Q-codes, as much as its height has room for ([“Elmer” Operating Aids](operating-aids.md)). |
| **Clocks** | UTC, your local time and the time zones you choose. |
| **Spot Configuration**, **Your Station** | Settings' sections, to keep in sight while you operate. |

How the Map looks is set in Settings, on the **Map Display** page (see
[Map Display and export](map.md#map-display-and-export)).

A panel you close in the Operating view (with Panels, a toolbar button or its frame's close button)
opens there again in the same place.

To give a panel more room, or put it on another display, choose **Open in New Window** in its frame's **⋯** menu (the
Interactive Map's **More** menu and its submenu in the menu bar have it too): the panel leaves its frame for a window of its own, and the other
frames take the room. The layout keeps its place: close the window, and the panel opens in the Operating view again; choose a
layout, and the panel goes back at once.

### Layouts

**Layout Options** (in the ADIF Lint menu, and the layout menu at the left of the Operating view's toolbar) has four
standard layouts, each named for the panel with the most room, and your own. Each one's tooltip says what it shows. In
all four the QSO panel takes the right-hand third at its full height, so **Log QSO** is always in sight, and it stays
where it is when you change layouts:

| Layout | Made for | What it shows |
|---|---|---|
| **Map Focus** | Everyday logging (Start Logging) | The Map, the QSO panel beside it |
| **Log Focus** | Contests and Field Day (Start Contest) | The log over QSO Details, the QSO panel beside them |
| **Spots Focus** | Finding and working what is on the air (Spots & Hunting) | The Map over the spots and “Elmer” Operating Aids, the QSO panel beside them |
| **All-in-One** | The Map, the log and the spots together, on a large screen | The Map over the log and the spots, the QSO panel beside them |

**Start Activation...** has a layout of its own, made for a park or summit.

**Each layout keeps your changes.** The panels you add or close (and where a closed one goes
back), the tabs, splits and frame sizes, and where the panels' own windows are, are kept for the layout
you changed, so choosing another and coming back finds it as you left it. **Restore Default Layout** (on
while the selected layout has changes) restores its original or saved arrangement and forgets where its
panels' own windows were; **Reset Panel Sizes** keeps its panels and only evens out their sizes.

**The other windows belong to no layout.** Check Log, Bulk Edit, the imports and uploads, Settings and the rest stay
where they are when you choose another layout. **Reset Tool Windows** (on once you have moved one) puts them all back in
the middle of the screen at their first size.

**Save Layout As…** keeps the Operating view as it is now (its panels, tabs and frame sizes, whether the Map's
sidebar, list and selected panel show, and where the panels' own windows are) as a layout of your own, under a name. Choose
**Delete Saved Layout…** to remove a saved layout; it is available when a saved layout is
selected. Saving under a name you have used replaces that layout. **Visible Panels** lists every
panel, checked while it is in the Operating view, to put it in or take it out. An item that can't be used now is dimmed,
and a shortcut you gave it (System Settings → Keyboard → Keyboard Shortcuts → App Shortcuts) does nothing until it
can.

### Frames, tabs and regions

Each frame has a header: its panel's name (a menu to choose what the frame shows: one already in
another frame swaps with it), its tabs when it holds more than one panel, the **⋯** actions menu
and the close button, which closes the panel in front. Right-click (or Control-click) anywhere on the header, its
name and tabs included, for the same menu as **⋯**. An action that doesn't apply to the frame as it is (Side by Side,
One Above the Other and Move Frame with one frame in the view, Move to Its Own Frame with one tab) is dimmed.

Everything a drag does can be done from the **⋯** menu too, from the keyboard and with VoiceOver:

| ⋯ menu | What it does |
|---|---|
| **Add Tab ▸** | A panel as a tab in this frame (from its own frame, or opened into this one). |
| **Split Right ▸**, **Split Down ▸** | This frame's region split in two, the panel you choose in the new half. |
| **Move** *panel* **to Its Own Frame** | The tab in front out into a frame of its own. |
| **Side by Side**, **One Above the Other** | The frames of this split arranged that way (the ticked one is how they are). |
| **Move Frame ▸** | The frame along an edge of the window (left, right, top or bottom), the whole height or width. |
| **Close** *panel* | The panel in front closed; it comes back to this place when you open it again. |
| *Panel* **Settings…** | Settings, at the page for that panel: QSO's is Station & Profiles, the Interactive Map's Map Display, the Spots panel's Spot Sources and Sync Activity's Sync. The other panels have none. |
| **Find on Map**, **Focus Map**, **Save View…**, **Copy Map**, **Export PNG…** | With the Interactive Map in front: the Map's own commands, as in the **Interactive Map** menu (in the ADIF Lint menu). |

With VoiceOver, each frame is a group named by the panel in front: VO-Shift-M on it opens the same
menu, and VoiceOver is told whenever the frames change (a layout chosen, a frame added, moved,
closed, split or made a tab).

Drag a frame by its header onto another frame:

- onto its **header**: it becomes a **tab** there (the header is highlighted);
- near one of its **edges** (the outer quarter): it goes **beside** that frame, on that side, the
  two sharing the frame's room (the half it would take is highlighted);
- onto its **middle**: the two **swap** places (the frame is outlined).

A panel's button in the toolbar drags the same way: drop it on a frame's edge to put the panel beside
that frame, or on its header or middle to put it in a tab there (Escape cancels). A panel already
showing moves there. A click on the button still shows or hides the panel. Right-click a panel's
button for **Show** or **Hide** and **Place ▸**: **Left of…**, **Right of…**, **Above…**, **Below…**
and **In a Tab with…** each frame. The menu bar has the same **Place ▸** under **Panels**, a submenu
for each panel, for the keyboard and VoiceOver. The World Map and Logbook views hold their own panels,
so Place works in the Operating and Activation views.

Click a tab to bring its panel to the front; the panels behind their tabs stay open. Drag a
divider between frames to resize them. A frame is never smaller than its panel needs: a panel put
in a small frame (chosen in its menu, swapped or split in) takes room from the frames beside it,
and the window grows if it has to.

## The other windows

The windows the commands open (Check Log, Bulk Edit, Import, Export, Enrich Log and the rest) are normal windows: they
go behind Nextpad++'s window when you click there and come in front when you click them, minimise to the Dock, and
show in Mission Control and when you cycle windows with ⌘`. Each opens where you left it, at the size you left it, also
after you start Nextpad++ again (the first time, in the middle of the screen). If its display is gone, it opens on the
one you have. With Nextpad++, ADIF Lint's window or the Map's own window full
screen, these windows, Clocks and the panels' own windows open on its space. A file to open or save is chosen in a
sheet, a panel that slides down from the window you asked in, so only that window waits; **Open Log...** and
**Save Log As...**, which have no window of their own, show theirs on its own.
