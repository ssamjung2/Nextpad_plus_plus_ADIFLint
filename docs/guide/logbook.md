# Logbook

The Logbook shows your log as a table you can edit like a spreadsheet, with each contact's details, a summary and your
award progress beside it. Open it with **⌘3**.

![The Logbook: the log as a table, with the chosen contact's place on a map and its details at the right](images/logbook.png)

*Choose a contact to see where it was, and every field of it, at the right.*

| I want to… | Go to |
|---|---|
| Correct a contact | [Edit](#edit) |
| Find some contacts among many | [Filter](#filter) |
| See what I've done, in numbers | [Summary](#summary) |
| Know how close I am to an award | [Awards](#awards) |
| Fill in missing names, grids or states | [Fill in what's missing](#fill-in-whats-missing) |
| Change the whole log at once | [Change many contacts at once](#change-many-contacts-at-once) |
| Bring in or save a file | [Import and export](#import-and-export) |

Every change goes into the log as one undo step, and nothing is saved until you save the file. ADIF Lint keeps the
field lengths right for you.

## Edit

- **Change a value:** double-click the cell, type, and press **Return**. **Tab** goes to the next cell.
- **Edit one contact in full:** double-click its **#**. It opens in the QSO panel.
- **Add a contact:** press **Add Row**.
- **Delete contacts:** choose the rows and press **⌘⌫**. **⌘Z** in the document brings them back.
- **Fill down:** choose several rows, click the cell to copy from, and press **⌘D**.
- **Copy and paste** works with Numbers and Excel, field names included.
- **Choose the columns:** right-click the headings. **Add Field…** adds a column for any ADIF field.

Dates and times can be typed as you see them, 2026-10-06 and 22:30, or as ADIF writes them, 20261006 and 2230.

**Right-click a contact** for everything else: look it up on QRZ.com, show it on the World Map, mark its QSL card sent or
received, upload it, or copy it as ADIF.

## Filter

Type in the box at the top left to find a call, a park or anything else. The menus beside it filter by band, mode, date and
confirmation, and **More Filters…** adds program, country, grid, zone, distance and power.

**The filters steer everything else.** The map, the summary and the awards count only the contacts shown, and Bulk Edit
changes only those. So with **40m** chosen, you see your 40 m awards.

If contacts seem to be missing, press **Clear**.

## Summary

Click **Σ** in the toolbar, or the **Summary** tab.

![The Logbook's Summary: totals, confirmations by service, and contacts over time](images/logbook-summary.png)

Point at a bar for its number, or click it to show only those contacts. Click again to undo.

**Right-click a block** to add another: modes, US states, zones, hours of the day, new countries each year, your parks, the
stations you've worked most, and more. The same menu moves a block, removes it, or copies it as a picture.

## Awards

Click the rosette in the toolbar, or the **Awards** tab.

![The Logbook's Awards: DXCC, WAS and WAZ counted from this log, then the ARRL's own count from LoTW](images/logbook-awards.png)

**From this log** counts your progress toward DXCC, WAS, WAZ, VUCC and POTA's parks. The light part of a bar is confirmed
and the darker part is only worked. Click **Missing** to see the states or zones still to work.

Each award counts only the confirmations its sponsor accepts. DXCC, WAS and VUCC take LoTW and cards, but not eQSL.

Below it are the sponsors' own records, where they offer them:

| Source | Shows | Needs |
|---|---|---|
| **ARRL (LoTW credits)** | The DXCC credits you've been granted | Your LoTW login |
| **Parks on the Air** | Your awards, and the next tiers | Only your callsign |
| **QRZ.com (estimated)** | QRZ.com's four awards, counted from your log | Contacts imported from QRZ.com |
| **ClubsOTA**, **eQSL.info** | Their awards | Their account |

The counts are a guide, not an application: ask the sponsor for the award itself. **Awards...**, in the ADIF Lint menu,
shows every award as a badge.

## Fill in what's missing

**Enrich** in the toolbar looks up the calls and adds what your contacts lack: name, town, state, county, grid, country and
zones. It works on the rows you chose, or on those shown.

- **QRZ.com** and **HamQTH** need [an account](online-services.md#look-up-callsigns). QRZ.com gives grids and counties only
  to its XML subscribers.
- **Country Data (offline)** needs nothing. It fills in the country, zones and continent.

You see every change before you press **Apply Changes**. A value you already have is never replaced. For portable and park
stations only the name is added, because a callbook knows their home, not the park.

**Log Tools → Find Incomplete QSOs** shows the contacts that need it.

## Change many contacts at once

These are in the toolbar's **Log Tools**. Each lists its changes first, and you can untick any.

![Bulk Edit: MY_RIG set to Elecraft K3S in every contact, each change listed before it is made](images/bulk-edit.png)

| Tool | For |
|---|---|
| **Bulk Edit…** | Set, replace, rename or remove a field, or change its case |
| **Shift QSO Times…** | Turn local times into UTC, or correct a clock that was wrong |
| **Remove Duplicates…** | Find contacts logged twice, and keep the fuller one |
| **Compare and Merge Logs…** | See how two logs differ, and take what this one lacks |
| **Sort & Organize…** | Sort the contacts, and put every contact's fields in the same order |
| **Renumber Serials…** | Count a contest's serial numbers again from 1 |

**Only where**, in Bulk Edit and Shift QSO Times, limits the change to some contacts: where STATE is IL, say, or where a
field is missing.

## Import and export

**Import** in the toolbar takes an ADIF, ADX, Cabrillo or CSV file, or WSJT-X's own log. It also
[downloads from LoTW, QRZ.com and others](online-services.md#download-confirmations). It lists what is new first, and never
adds a contact twice.

**Export** saves the contacts shown:

| As | For |
|---|---|
| **ADIF**, **ADX** | Other logging programs |
| **CSV** | Numbers or Excel |
| **KML** | Google Earth |
| **Cabrillo** | Contest entries |
| **Activation logs** | [POTA, WWFF and SOTA](activations.md) |
| **QSL labels** | Printing on Avery 5160, 5163 or L7163 sheets |

## Several logs

The log's name at the left of the toolbar is a menu: the logs open now, recent ones, and **New Log…**.

**Worked Before...**, in the ADIF Lint menu, searches a whole folder of logs for a call. Choose the folder in **Settings →
Station & Profiles**, and the QSO panel then tells you when you've worked a station in any of them.

## Good to know

- **The table says it can't be edited.** The log has a wrong field length somewhere. Choose **Log Tools → Fix Field
  Lengths**.
- **An uploaded contact you change** is marked as modified, so the next upload can send the correction.

The Logbook and Log Summary are in the [reference](../reference/logbook.md) in full, as are the
[tools for the whole log](../reference/log-tools.md), [importing and exporting](../reference/import-and-export.md) and
[awards](../reference/awards.md).
