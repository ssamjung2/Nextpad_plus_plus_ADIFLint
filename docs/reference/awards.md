# Awards: reference

For the everyday version, see the guide: [Logbook](../guide/logbook.md). The Logbook has [an Awards panel](logbook.md#the-panels-at-its-right) too.

## The Awards window

**Awards...** (QSL & Integrations) shows the award badges of the services that report them, one
section a site, each badge with what it takes and where you stand: **earned** (and when, with
its certificate when one was issued), how far you are (when the site says), or **not yet**.
The **Site** and **Show** pop-up menus show one site or all of them, and every award, only the
earned ones, or only the ones still to earn. Hover over a badge for its rules. Nothing is fetched
until the window opens (and again when it opens ten minutes later) or you press **Refresh**;
**Settings…** opens the chosen site's account (Your Station for POTA), and **Open Awards Page**
opens the site's own page.

## The sites

- **ClubsOTA**: its award list is public, so it shows without a token, every badge in the
  colour ClubsOTA gives it. The ones you have earned need a token with the `awards:read` and
  `profile:read` scopes ([ClubsOTA API](https://clubsota.app/api/docs), read 2026-11-07).
  These are ClubsOTA's own awards, an independent club programme, not Parks on the Air's.
  ClubsOTA doesn't document what its list of your awards holds, nor your progress toward the
  others, so a badge is only earned or not yet.
- **eQSL.info** (not eQSL.cc): its award catalogue and your progress need a key with
  `awards:read`; the certificates issued to you need `certificates:read` too ([eQSL.info
  API](https://www.eqsl.info/), read 2026-11-07). An award is earned when eQSL.info says it is
  complete. Its documentation lists the fields without examples, so how a site names an award
  in its progress is matched as best it can be.
- **LoTW**: ARRL's DXCC awards, from the credits ARRL has granted to your DXCC record. It needs
  the LoTW account of Your Station's log, and asks LoTW's DXCC credit query, the one LoTW
  documents for programs ([Querying LoTW for DXCC
  Credits](https://lotw.arrl.org/lotw-help/developer-query-dxcc-credits/), read 2026-11-07).
  Each badge counts the entities credited toward it, against what ARRL's rules ask ([DXCC
  rules](https://www.arrl.org/dxcc-rules), Section I, Rule 1, read 2026-11-07):
  - 100 entities for Mixed, Phone, CW, Digital, Satellite and each band from 160 m to 2 m;
  - for **5-Band DXCC**, 100 current entities on each of 80, 40, 20, 15 and 10 m (the badge
    shows the band with the fewest);
  - for the **Challenge**, 1,000 band-entities from 160 m to 6 m, leaving out 60 m.

  Deleted entities don't count toward 5-Band DXCC or the Challenge. ARRL issues a certificate
  when you apply, so a full badge means you have the credits for it, not that the certificate
  was sent. Honor Roll isn't shown: it means being among the top ten of the current entity
  count, and that number changes.
- **POTA**: the awards Parks on the Air lists on Your Station's public profile, with when each
  was granted and its endorsements. After them come the next Activator and Hunter tiers,
  worked out from the profile's park counts against POTA's tiers: Bronze 10, Silver 20, Gold
  30, Platinum 40, Diamond 50 and Sapphire 75 ([POTA
  achievements](https://docs.pota.app/docs/achievements.html), modified 2026-10-04). No sign-in
  is needed; only your callsign is sent. POTA documents no interface for programs. This is the
  profile pota.app's own pages read (`api.pota.app/profile/<call>`, seen 2026-11-07), so it may
  change without notice.
- **QRZ.com**: QRZ.com's four awards, counted from the open log:
  - World Continents: a QSO with each of six continents;
  - United States: all 50 states, with DC counting as Maryland;
  - Grid Squared: 100 grid squares;
  - DX World: 100 DXCC entities.

  Only QSOs QRZ.com confirmed count, as QRZ.com's rules say. These are the records marked
  APP_QRZLOG_STATUS C, which Import from QRZ.com Logbook writes. Where a QSO has no CONT or
  DXCC, the country data fills it in. QRZ.com has no interface for programs to read your
  awards, so this is an estimate, and the Awards tab of your QRZ.com page (Open Awards Page)
  decides. The count follows the log as you edit it or switch to another.
- **eQSL.cc**'s eAwards are shown only on its website (My Awards): eQSL.cc documents no way for
  programs to read them ([its programming page](https://www.eqsl.cc/QSLcard/Programming.cfm),
  read 2026-11-07). Nor do [HamAward](https://hamaward.cloud/) or
  [HAMLOG](https://hamlog.online/) (their pages, read 2026-11-07): their awards are on their
  websites.

## The badges

None of these sites serves badge images, so ADIF Lint draws each one, in the manner of an award
patch:

- **The shape says what kind of award it is.** A shield is for a count of places (DXCC, states,
  zones, grids), an arch for an activity programme (parks, summits, islands, clubs), and a round
  medal for a tier.
- **The bezel's metal is the tier:** bronze, silver, gold, platinum, diamond or sapphire when the
  award's name says one, else gold.
- **The emblem shows what is counted:** a globe, a flag, a grid, trees with a mast, a summit, an
  island.
- **The award's short name sits across the top, and a ribbon says what it takes** or what sets it
  apart (100 ENTITIES, 20 M, SILVER).

An award you have is in full colour; one you don't is muted, with a lock. Each site's awards are
its own programme's: ClubsOTA's and eQSL.info's are not ARRL's, CQ's or Parks on the Air's. No
organisation's logo is drawn. The Map's Log History also counts your log toward DXCC, WAS,
WAZ and VUCC (its **Awards** card: see [The selected panel and the situation](map.md#the-selected-panel-and-the-situation)).
