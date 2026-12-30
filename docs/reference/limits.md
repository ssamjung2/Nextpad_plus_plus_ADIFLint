# Limits

## In the editor

- Nextpad++ ignores plugin default shortcuts, so ADIF Lint declares none. Set your own in
  Settings → General → Keyboard Shortcuts (kept by command name in `ADIFLint.ini`), or in
  Nextpad++'s Edit → Shortcut Mapper…, which stores them in `shortcuts.xml` under
  `<PluginCommands>`, keyed by `moduleName="ADIF Lint"` and the command's position, so an
  update that changes the menu moves those: check them after updating.
- Plugins can't write to the status bar, so summaries appear in a tip at the caret.
- Plugins can't supply a lexer, so colours are painted for the lines on screen as you
  scroll; while you type, they catch up when you pause.
- With Nextpad++'s own word completion on, its list can flash briefly before ADIF Lint's
  list takes its place. The autocomplete value lists are alphabetical (bands too), because
  Scintilla's list order is a setting the host relies on; the Record Panel's drop-downs
  keep the natural order.
- Only the active document is checked; the host gives plugins no access to other tabs.
- CNTY is checked only for entities whose subdivisions ADIF lists (US counties are not
  listed). DARC_DOK and COUNTRY are not checked against a list, and SOTA references get a
  loose check because the specification's definition is loose.
- Trailing spaces inside data are legal, so a length that includes one is not flagged.

## Online services

- Enrich, Import, the uploads and spots were tested against saved sample replies and a
  stand-in TQSL, not the live services. The POTA spot format was checked against the live
  feed on 2026-10-07. The DX cluster client was tested against a stand-in node on the Mac,
  with spot lines in the format DXSpider's source writes them (read 2026-10-19), and its
  login and spot reading once against a live DXSpider node, dxc.hamserve.uk (13 of 13 spots
  read, 2026-10-19). PSKReporter's reports were tested against the format its developer page
  documents (read 2026-10-19), and once live around a grid square (FN42, 1,523 reports read,
  2026-10-20).
- Space weather and the aurora were tested against files in the layout NOAA SWPC serves
  (read 2026-10-24), not against the live service. SWPC gives no unit for the aurora
  forecast's values; the Map reads them as a chance in percent.
- Award goals follow the sponsors' rules as read on 2026-10-24; WAZ's accepted
  confirmations weren't confirmed, so its count takes any confirmation.
- A spot that doesn't say where the station is goes at the country data's place for its
  call, so spots from a large country gather at its middle.
- TQSL must have the Station Location set up. A certificate's passphrase saved in Settings
  (Station & Profiles) is passed on TQSL's command line (the only way TQSL takes it in batch mode), where other
  programs on your Mac could see it while TQSL runs.
- No SOTA spots: the SOTA API's terms don't allow software written with AI tools without
  the SOTA team's approval. SOTA tracking and export work offline.
- Imported QSOs are matched like LoTW (same call and band, mode or mode group, within 30
  minutes), so two QSOs with the same station on the same band within half an hour can be
  paired the wrong way round; check the list before Apply. QRZ.com doesn't document how
  FETCH encodes its ADIF or that '_' in a call stands for '/'; both are handled as other
  loggers handle them.
- The country file installed with the plugin is the 2026-09-15 release; press Update in
  Settings for the newest. Prefix rules give the usual entity; special cases are right
  only when the file lists the exact call.
- POTA's file-name rule is the one its documentation gives for emailed logs.
- World Radio League, HRDLog.net and HamQTH offer no documented way to download QSOs or
  confirmations, so there is no Import from them. Club Log's REST API can export a log, but
  ADIF Lint doesn't import from Club Log yet. HAMLOG.online publishes no API for
  other programs, so ADIF Lint doesn't upload to it. eQSL documents only its InBox (the eQSLs others sent you), so Import
  from eQSL offers the QSOs your log lacks without ticking them: they are the other
  station's records.
- The NCDXF beacons' times are computed from NCDXF's schedule. A beacon that is off the air
  still shows: see ncdxf.org for their status.

## Files and languages

- ADX (XML) files are checked but not changed; the tools that change a log work on ADI files.
- The user guide, the ADIF specification's field descriptions and place names are in
  English in every language, and much that is new in this version is still in English until
  it is translated. Windows already shown keep their language until Nextpad++ starts again
  (a panel's title and its frame's header change at once).
