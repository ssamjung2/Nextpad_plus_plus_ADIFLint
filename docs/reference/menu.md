# The menu

All commands are under **Plugins → ADIF Lint**. They have no shortcuts at first (Nextpad++
ignores plugins' own): give them yours in **Settings → General → Keyboard Shortcuts**, or in
Nextpad++'s **Edit → Shortcut Mapper…** (Plugin commands tab). Logging, the Map and checking
stay visible in the menu; editing, log management, analysis and integrations open from
submenus.

| Command | Does |
|---|---|
| **Views** | |
| World Map / Operating / Logbook / Activation | ADIF Lint's window in that view: the Interactive Map; the panels you operate with, in the layout you left them in; the Log Table; or the panels of an activation. While the window is in front, ⌘1 to ⌘4 |
| **Logging & Operating** | |
| Start Logging | Opens the Operating view in the Map Focus layout: the Interactive Map On the Air (last 5 minutes' spots, the hunt as ticked, 2.5×), and QSO on the right |
| Start Activation... | Opens the Activation view, then its setup window for a POTA, WWFF or SOTA activation. Start opens the activation log with its station profile and fields ready; Finish checks and exports |
| Start Contest... | Opens the Operating view in the Log Focus layout, then the Contest window: choose Field Day, serial numbers or a contest by its rules, give your exchange and Start; the QSO panel then asks for the exchange and warns of duplicates |
| Layout Options | Choose the Operating view's layout (Map Focus, Log Focus, Spots Focus, All-in-One and your own), save or delete your own, choose its visible panels, restore a layout's default, reset the panels' sizes, and put the task windows and Settings back in the middle of the screen at their first size |
| Panels | Show or hide each panel |
| **Map & Spots** | |
| Map & Explorer... | The World Map view: the interactive world map, with history, live spots, awards, filters, projections, overlays and export |
| On the Air Map... | The World Map view, showing who is on the air now (On the Air) |
| Spots & Hunting... | The Operating view in the Spots Focus layout: the Spots panel (the hunt: what you tick, from POTA, WWFF and the spot sources, the needed first) beside the Map, in step, to hunt and log |
| Interactive Map *(submenu)* | Everything the Map's toolbar, its More menu and its keys do, each key beside its command, while the Map shows |
| **Validate & Repair** | |
| Check Log... | Every problem in one list, with its repair; repair the ticked ones in one step |
| Next Problem / Previous Problem | Move between marks |
| Fix Field Lengths | Correct every data length |
| **Edit & Transform** *(submenu)* | |
| Bulk Edit... | Set, replace, remove or rename a field, or fill DISTANCE, with a preview |
| Shift QSO Times... | Convert times between UTC and a time zone, or shift by a fixed amount |
| Reformat Log → Reformat: One Record per Line / Reformat: One Field per Line | Re-lay the file without touching data |
| **Organize & Manage Logs** *(submenu)* | |
| Open Log... | Open logs in the formats loggers use: ADIF (.adi, .adif), ADX, Cabrillo (.cbr, .log), EDI or CSV |
| Save Log As... | Save the log as ADIF (.adi unless you choose .adif or .adx) |
| Sort & Organize... | Sort the records (by date and time in one click, or by any fields), and put every record's fields in one order |
| Remove Duplicates... | Find QSOs logged twice and remove them after review |
| Compare and Merge Logs... | Compare with another log: add the QSOs only it has, copy the fields this log lacks |
| Import... | From LoTW, QRZ.com Logbook or eQSL (your QSOs and confirmations), eQSL.info or DxQSO (your QSOs), a CSV file, or WSJT-X's log |
| Export... | Activation logs for POTA, WWFF or SOTA, CSV, a Cabrillo contest log, or QSL labels (PDF) |
| **Explore & Analyze** *(submenu)* | |
| Log Table... | The Logbook view: the log as a spreadsheet: sort, filter, edit, copy and paste, add and delete rows and columns |
| Log Summary... | Counts by band, mode, day, entity and park; confirmations and uploads |
| Worked Before... | Search a folder of logs for a call |
| Activation Tracker... | Activations counted by each program's rule |
| **QSL & Integrations** *(submenu)* | |
| Uploads & Confirmations... | Each service at a glance; upload to QRZ.com Logbook, LoTW (TQSL), Club Log, eQSL, World Radio League, HRDLog.net, HamQTH, eQSL.info, ClubsOTA (activation logs), your Wavelog, DxQSO or QRZCQ (list what would be sent, upload when you say so, mark it uploaded) and download confirmations or your QSOs |
| Awards... | The award badges of ClubsOTA, eQSL.info, LoTW (DXCC), POTA and QRZ.com: each site's awards, the ones you have earned, and how far you are toward the rest |
| Enrich Log... | Fill missing station details from QRZ.com or HamQTH, or DXCC, zones and continent from country data (offline) |
| Sync Activity... | Add the QSOs WSJT-X, JS8Call, N1MM Logger+, MacLoggerDX, POTACAT, GridTracker and other programs log to a log you choose, as they log them, and see what arrived from each and what Sync sent on; the programs, and the radio the QSO panel follows (Hamlib rigctld, MacLoggerDX or N1MM Logger+, read-only), are in Settings → Applications |
| **Help & About** | |
| Settings... | Your station and its profiles, the editor and linting, accounts for the online services, spot sources, applications, Sync's pipelines, reference data (country data, LoTW users, IOTA groups, POTA parks and their outlines, map regions), the database, the Map's display, and General (Night Mode, Offline Mode, language, keyboard shortcuts) |
| About ADIF Lint... | Version, licence and links |

Import..., Export... and Enrich Log... open the window you used last; the popup at its top switches to
the others. Uploads & Confirmations opens each upload window. Nextpad++'s toolbar gets buttons for New QSO,
Log Table, Check Log and Spots. **New QSO...**, which shows the QSO panel with the keyboard in CALL, is
not listed in the menu: Start Logging and its toolbar button open the panel (a shortcut given to it
still works).

Every command that changes the log is one undo step, and nothing is saved until you save
the file.
