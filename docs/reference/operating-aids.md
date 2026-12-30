# “Elmer” Operating Aids: reference

For the everyday version, see the guide: [Operating and hunting](../guide/operating.md).

The **“Elmer” Operating Aids** panel (Panels → Show “Elmer” Operating Aids, its button in the Operating view's toolbar,
or Panels in the Map's More menu; the Spots Focus layout has it beside the spots) helps with the contact in the QSO panel,
for what you are doing.

## What you are doing

The aids follow what is going on; there is nothing to choose:

| Activity | When | Its colour |
|---|---|---|
| **Everyday** | Nothing else is going on: a QSO for its own sake, a ragchew | Purple |
| **Hunting** | The call in the QSO panel came from the hunt: a spot you used (in the Spots panel or on the Map), a station either shows from the hunt, or one the Map has spotted | Orange |
| **Activating** | An activation is running (Start Activation), or a contest (Start Contest…) | Green |

The first line of the aids' menu names the one in force ("For Hunting"). Each keeps its own choices in the menu:
how many suggestions, when new ones come, the topics, how many earlier QSOs.

## The blocks

The panel shows five blocks for the contact, always in this order:

- **Now**: the activity's facts, what matters most first.
- **Send next**: the **scripts** for the mode, as the steps of the exchange.
- **Before**: your QSOs with the call.
- **You might**: one to three **suggestions**.
- **Reference**: the band plan for the band in the QSO panel, and the Q-codes.

In Everyday there is no Now, and Before comes first. Control-click anywhere on the aids for their
menu. Nothing is fetched, sent or keyed: a script is text for you to read, change or copy. While
you type a call the aids stay as they are: they follow it once you have finished, when the lookup
answers or you leave CALL.

How much of each block shows depends on how tall the panel is, the same at every text size:

| Block | Under 120 points | 120 to 320 points | Over 320 points |
|---|---|---|---|
| Now | One line, cut at its end | What matters most, large; the rest on two lines at most | What matters most, large; the rest a line each |
| Send next | The next step, on one line | The next step, open, and the one after it | Every step, the next one open |
| Before | One line, in Everyday only | One line | Its first line, then your newest QSOs and your notes |
| You might | Counted in the title line | Counted in the title line | As many as the menu says |
| Reference | Not shown | With no call in the QSO panel | With no call in the QSO panel, or when you ask for it |

Rest the pointer on a line that is cut short to read it all. Each block has a heading over it when
the panel is taller than 320 points. In a window of its own the panel opens 360 by 440 points, so
that every block shows, and can be as low as 90 points. In the Operating view, the Spots Focus
layout gives it nearly half the window's height, so at full screen every block shows whole. With no
QSO panel open, it says that the aids are for the contact in it.

**Now**, by activity:

- **Hunting**: where the call in the QSO panel stands among the opportunities ("Opportunity 2
  of 7: New DXCC entity (Japan). Spotted 3 min ago."), and the next opportunity with **Next**,
  which chooses it on the map. What to heed comes first, and larger: a duplicate, then a
  reminder when the QSO panel's frequency or mode isn't the spot's. **Show the Opportunities** in the menu
  turns them off and on.
- **Activating**: the station's state: the activation's count, as a number and a bar from its
  first QSO on, **Ready to log** (or what is missing), the duplicate check, **Saved locally** or
  **Not saved yet**, and, for the upload services this log uses, **Synced** or **Waiting to
  sync** (or, offline, how many wait). With Slow Network Connection on, that the spots come every
  5 minutes and the DX cluster and live feeds stay off.
- **Activating in a contest**: whether the call is a duplicate under the contest's own rule; what the
  exchange still needs; what the lookup filled, which you still have to hear ("From the lookup, so listen
  for it: CQZ 5"); and the running contest. Before a call, the exchange to copy. It doesn't say whether a
  station is a new multiplier: ADIF Lint doesn't know a contest's multipliers.
- **Satellite**: see [A satellite's pass](#a-satellites-pass).

**Before** says how many QSOs you have had with the call in this log and when the last was, or
that this is the first. In a panel taller than 320 points the newest of them follow (date, band
and mode, their name and QTH, the reports; the notes in the tooltip), and what you noted then.
**Previous QSOs** in the menu lists none, the last one, the last three or the last ten (three at
first in Everyday and Hunting, one in Activating).

**Reference**, while no call is in the QSO panel (or, in a tall panel, with **Show the Reference
During a Contact** ticked in the menu):

- **Band plan**: the IARU's plan for the band in the QSO panel, in the IARU Region your callsign
  is in: each part of the band with what it is for ("Beacons: don't transmit", "DX first"), and,
  in a tall panel, the centres of activity. The plans are each Region's own (Region 1, October
  2020; Region 2, September 2020; Region 3, November 2024), for 160 to 10 metres. They are
  recommendations and can be wider than your licence, so the panel says under each that your
  licence's limits come first. Point at that line for the plan's source.
- **Q-codes**: the twenty the IARU lists for use on the air, with what each means (the ITU's
  meanings, shortened). With a question mark each asks the same thing.

Click **Band plan** or **Q-codes** to open or close it. Until ADIF Lint starts again, the panel keeps
which are open, and Show the Reference During a Contact.

## Scripts

A script is what you might say or send at a step of the contact, written out with the QSO panel's
fields and your station's. On CW, for Everyday:

    K1ABC DE KW9D R TNX FER CALL RST 579 579 NAME Andy Andy QTH Indianapolis Indianapolis HW CPY? K1ABC DE KW9D KN

Before a contact (no call in the QSO panel yet) the aids show the scripts for calling: asking whether
the frequency is in use, and CQ. During one, the rest. They follow the mode, the QSO panel's MODE
unless the menu chooses one: **Phone**; **CW**; **RTTY**; **PSK**, for PSK and the other keyboard modes
(Olivia, MFSK, Hellschreiber, MT63, THOR and the like); and **JS8Call**, which has no built-in scripts, only yours.
FT8, FT4 and the other WSJT-X modes have none: their program makes its own messages, and the aids say so. Phone
scripts are in the language ADIF Lint is in; CW and keyboard ones are as they are sent on the air.

| Activity | Built-in scripts |
|---|---|
| Everyday | Is the frequency in use?, Call CQ, Answer a CQ, Report, name and QTH, Your station, Your weather, Over to them (not on phone), Close; When you were licensed, Your age, Your club and About your station, hidden until you tick them |
| Hunting | Call the DX: your full call, once; When they come back to you (the report and thanks) |
| Activating | Is the frequency in use?, Call CQ POTA (with your park); during a contact, in the order they are sent, Report and state, Park to park: your park, Thanks, and the next, then Your station and Your weather |
| Activating in a contest | Is the frequency in use?, Call CQ in the contest, The exchange, Thanks and your call |

They follow conventions their sources set out: the IARU's *Ethics and Operating Procedures
for the Radio Amateur* (4th edition, 2026) for CW and phone (listening, then "QRL? DE" and your
call or "Is this frequency in use?"; CQ; the report, then name, then QTH; K, KN and SK); fldigi's
own default macros for the keyboard modes, and its contest how-to for their exchange (the
report once, the serial number and the rest twice); the DX Code of Conduct for calling DX; and docs.pota.app for POTA, which requires no
exchange (a real report and your state are usual; park to park, your park after the report).

The scripts are the steps of the exchange, in their order. The next step is open: its name, with
**Copy** and **Dismiss** beside it, over its script in an outlined box (monospaced, except on
phone). The other steps are a line each, with their script in the tooltip. Click anywhere on the
open script, or **Copy**, to put it on the clipboard as written out, to paste into a keyer or a
digital-mode program: it gets a tick, and the next step opens. Click any step to open it again, to
send it twice, say. Another call, activity or mode starts again from the first step. VoiceOver says
each step's number, whether it is open and whether it was copied, and after a copy names the next.

A **{VARIABLE}** that has no value yet stays in the text, in orange, and the tooltip names it.

The menu's **Scripts** ticks which show for the activity and mode, chooses
the mode (**From New QSO's Mode** or one of the five), and opens **Edit Scripts…** and
**Station Facts…**.

### Editing the scripts

**Edit Scripts…** lists every script, built in or yours, with its name, what it is for (Everyday, Hunting,
Activating), its modes, when it shows (before a contact or during one) and its text; the tick shows it in “Elmer”
Operating Aids. Choose one to change it: its name, when, what it is for and its modes, and its text (**Insert Variable**
puts a variable at the caret). The status line shows it written out as it would be now, and
what isn't known yet. **New Script** and **Duplicate** make one of your own, **Remove** takes
one away (a built-in one too), and **Restore Built-in Scripts** brings the built-in ones back
as they were (your changes to them are lost; your own scripts stay). Scripts are kept in
`ADIFLint-scripts.adi` in the plugin config folder: only what differs from the built-in ones,
and yours.

| Variable | Its value |
|---|---|
| `{CALL}`, `{CALL_PHONETIC}` | Their callsign, and in the ITU phonetic alphabet (Alfa, Bravo, Charlie...; digits as they are) |
| `{NAME}`, `{QTH}` | Their name and QTH: the QSO panel's, else from your last QSO with them |
| `{RST_SENT}`, `{RST_RCVD}` | The reports, given and received |
| `{BAND}`, `{MODE}`, `{FREQ}` | The QSO panel's band, mode and frequency (MHz) |
| `{MYCALL}`, `{MYCALL_PHONETIC}` | Your callsign (STATION_CALLSIGN, else OPERATOR, else Your Station's), and in phonetics |
| `{MYNAME}`, `{MYQTH}` | Station Facts' name and QTH, else MY_NAME and MY_CITY |
| `{MYGRID}`, `{MYGRID4}`, `{MYSTATE}` | Your grid square, its first four characters, your state or province |
| `{MYRIG}`, `{MYANT}`, `{MYPWR}` | MY_RIG, MY_ANTENNA, TX_PWR (watts) |
| `{MYLICENSED}`, `{MYAGE}`, `{MYWX}`, `{MYCLUB}`, `{MYABOUT}` | Station Facts: the year licensed, age, weather, club, a line about your station |
| `{MYPARK}` | The park or summit you are activating |
| `{EXCH}`, `{EXCH_TWICE}`, `{SERIAL}`, `{CONTEST}` | The running contest's exchange you send (the report when it has one, your serial number, the rest), the same as keyboard contests send it (the serial number and the rest twice), your next serial number, the contest's name |

Your station's values come from the QSO panel's own fields, then the profile and activation the QSO panel
uses, then the log's last record; Station Facts come from that profile (see [Station
profiles](profiles-and-activations.md)).

## A satellite's pass

The aids are for a satellite when it is the one chosen on the Map, or named by its filter On the Air, and while the
QSO panel's fields say the QSO is by one (PROP_MODE SAT or SAT_NAME). With a call in the QSO panel its SAT_NAME counts;
between contacts, the Map's choice does. A contest, or a call from a spot you used, comes before the Map's choice.

- **Now**: when it rises and where, or how long it is still up and how high; Doppler on its downlink; your
  activation's count; how many QSOs you have by it in this log.
- **Send next**, for an FM satellite: the frequencies and tone, listening first, the steps for Doppler on 435 MHz, and
  keeping it short. For a linear one: the sidebands (LSB up and USB down where it inverts), finding your own signal
  with little power, and tuning only the higher band. The step for now is filled in.
- **Log**: the fields such a QSO needs, with **Use in New QSO** to fill them: PROP_MODE, SAT_NAME (the ISS as ARISS,
  [LoTW's name](https://lotw.arrl.org/lotw-help/satellite-qsos/), checked 2026-12-27), SAT_MODE (such as V/U), BAND and
  BAND_RX, and an FM satellite's FREQ and FREQ_RX. A linear satellite's frequencies are yours to fill, since they are
  where you were in its band. They stay for the next contact; a spot you use clears them. SAT_MODE is left empty for a
  10 m link, which sources give different letters.

The passes need your grid (Settings, Your Station, or your log's MY_GRIDSQUARE). The orbit and frequencies are those the
Map's Satellites layer fetched: tick it once. The aids fetch nothing by themselves.

## Suggestions

They are cues, never a requirement, from a small fixed library: the familiar exchange (name and
QTH, the report, station and antenna, conditions, weather, how they got started, interests,
clubs and nets, the area, QSL, a courteous close) and **good practice**, each saying where it
comes from in its tooltip:

- Before a contact: listen first, then ask whether the frequency is in use (IARU *Ethics and
  Operating Procedures* §9.4 and §12.5.2; not on WSJT-X modes).
- Identify at the end of the contact, and every ten minutes in a long one (in the US, 47 CFR
  §97.119(a); elsewhere, as your licence says); on phone, your call in the ITU phonetic
  alphabet; operate slowly and patiently when asked (The Amateur's Code).
- Hunting: the DX Code of Conduct (listen, and be sure of the DX's call; wait for a contact to
  end; your full call, then listen; don't call when the DX asks for another call or area; when
  called, don't repeat your call unless it was copied wrong); never call over a contact.
- Activating in a contest: send only the exchange asked for; running, your call in every contact and a short
  TU; log what you copy and keep every completed contact (one deleted is a not-in-log for the
  other station); on RTTY, the serial number twice (IARU §16.6; ARRL's HF Contesting Guidelines).
- Activating (POTA): spot yourself; ten contacts in a UTC day make an activation; when busy, keep
  exchanges short; park to park, your park after the report and theirs in SIG_INFO
  (docs.pota.app).

For Everyday, suggestions skip anything the notes already cover, this QSO's or earlier ones', and
say so when that is why ("Not in your notes from 2 earlier QSOs with K1ABC").

They show in a panel taller than 320 points. In a shorter one the title line says how many wait
("2 suggestions wait"), and its tooltip lists them. When new suggestions come (the menu's **New
suggestions** says when), the ones you have seen go to the back, so every other suggestion for the
contact comes up before you see one again. Where nobody sees them, in a short panel or a closed
one, they are chosen again at each change, so the ones counted are always the contact's in hand.
Beside each:

- **Note** starts a note on that topic in NOTES (or COMMENT), such as "Station: ", with the
  caret after it for you to finish or delete. That topic isn't suggested again for the call.
- **Skip** puts it at the back and brings another.
- **Dismiss** stops suggesting it, for good; **Bring Back Dismissed Suggestions** in the menu
  undoes that. When nothing is left to suggest because of what you dismissed, the panel says so,
  with **Bring Back** beside it.

## The menu

**Hide**, in the title line, hides the aids until ADIF Lint starts again, and **Show** brings them
back. Control-click the aids (VoiceOver: Show Menu) for, under the activity's name:

- **Suggestions at once**: Off, 1, 2 or 3, the same for every activity. Off stops the suggestions
  alone: the other blocks stay as they are.
- **New suggestions**: at natural pauses (a new call, a QSO logged), after each QSO, or only
  when you press Skip. A call counts once you have finished typing it, so they never change
  while you type.
- **Topics**: each topic on or off, **Good practice** among them. Work and projects, and stage
  of life, are off until you turn them on, and are worded for when the other operator brings
  them up.
- **Scripts**, **Previous QSOs** and **Show the Reference During a Contact** (in a panel taller
  than 320 points), as above.
- **Text Size**: small, medium or large.
- **Prompt Style**: the **layout** (a **List**, each line with its symbol, the blocks one under
  another; **Cards**, each block on a card of its own, tinted in the colour; or a **Status Display**, a dark block lit in the
  colour, as the Clocks are, the same in light and dark), the **font** (System, Rounded, Monospaced
  or Serif) and the **colour** (Plain; **The Activity's**: Everyday purple, Hunting orange,
  Activating green; the Accent Colour; or the status displays' green, amber or blue). In
  a List or Cards it colours the symbols, headings and scripts' names. In a Status Display it lights
  the lines and symbols, and the title, headings, scripts' names and suggestions take its dimmer
  shade, as a clock's name does; Plain is the clocks' white. Night Mode turns it red, as it does
  the clocks.

The panel can be a window of its own, or a frame or tab in the Operating view; closed and opened
again, the aids are as they were. Your notes appear only on your screen. VoiceOver reads each
block as a group by its name, each suggestion as "Suggestion: …", so it isn't mistaken for a
fact, and the activation's bar as its count, and names the script each **Copy** copies ("Copy:
Answer a CQ").
