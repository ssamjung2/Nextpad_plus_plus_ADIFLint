# Limits

- Nextpad++ doesn't let plugins supply a lexer or write to the status bar, so colours are
  painted for the lines on screen, and summaries appear in a tip at the caret.
- Only the active document is checked.
- The online services were tested against saved sample replies, not the live services;
  the DX cluster against a stand-in node on the Mac, with spot lines in the format of
  DXSpider's source code, and once against a live DXSpider node (13 of 13 spots read,
  2026-10-19).
- A spot that doesn't say where the station is (Spothole's place, or a grid) is drawn at
  the country data's place for its call, often the middle of the country.
- No SOTA spots: the SOTA API's terms don't allow software written with AI tools without
  the SOTA team's approval. SOTA tracking and export work offline.
- World Radio League, HRDLog.net and HamQTH offer no documented way to download QSOs or
  confirmations, so there is no Import from them. Club Log's REST API can export a log, but
  ADIF Lint doesn't import from Club Log yet. HAMLOG.online publishes no API for
  other programs, so ADIF Lint doesn't upload to it. eQSL documents only its InBox (the eQSLs others sent you), so Import
  from eQSL offers the QSOs your log lacks without ticking them: they are the other
  station's records.
- ADX (XML) files are checked but not changed: Fix Field Lengths, Reformat, Check Log's
  repairs, the QSO panel and the log tools work on ADI files.
- The user guide, the ADIF specification's field descriptions and place names are in
  English in every language, and much that is new in this version is still in English until
  it is translated. Windows already shown keep their language until Nextpad++ starts again
  (a panel's title and its frame's header change at once).

The [user guide](../USER_GUIDE.md#limits) lists the rest.
