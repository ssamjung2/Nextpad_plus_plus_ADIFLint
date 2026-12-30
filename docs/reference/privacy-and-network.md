# Privacy and network

ADIF Lint goes online only for what you use or turn on (the table says when), and every request
uses HTTPS, except PSKReporter's live feed (MQTT over TLS), a DX cluster's telnet connection and an OpenHamClock or Wavelog you run at an
`http://` address (below).
The radio link to Hamlib's rigctld (its card in Settings → Applications, none at first) asks it only for the frequency, mode
and PTT, at the host and port you give (127.0.0.1:4532), and sets nothing on the radio. **Offline Mode** (Settings → General) stops every request below, TQSL and
links to web pages too, until you turn it off; Sync Activity still listens to the programs on
your Mac, and the radio link to rigctld stays up.

| Service | Address | When | What is sent |
|---|---|---|---|
| QRZ.com XML | `xmldata.qrz.com` | Enrich (QRZ.com); the QSO panel's lookup set to QRZ.com; Test Sign-In | Your username and password (POST), then the calls looked up |
| HamQTH | `www.hamqth.com` | Enrich (HamQTH); the QSO panel's lookup set to HamQTH; Upload (HamQTH); Test Sign-In | Your username and password, then the calls looked up or the QSOs you upload |
| HRDLog.net | `robot.hrdlog.net` | Upload (HRDLog.net); and, only when you log a QSO with the QSO panel's "My frequency, on HRDLog.net On Air" box ticked (off at first), On Air | Your callsign, upload code and the QSOs you upload; for On Air, the QSO's frequency, mode and rig (MY_RIG) |
| QRZCQ | `ssl.qrzcq.com` | Test Sign-In | Your username and password, in the request's address (QRZCQ takes only GET requests) |
| QRZCQ Logbook | `ssl.qrzcq.com` (`/api/logupload`) | Upload to QRZCQ, at most once a minute | Your callsign and logbook key, and the QSOs you tick, in the request's body |
| ClubsOTA | `clubsota.app` | Test Sign-In; Upload to ClubsOTA; Awards; the Spots panel and the Map's Spots layer, with ClubsOTA on in Settings → Spot Sources (every minute while either shows); and, only when you log a QSO during a POTA activation with the QSO panel's "Myself, on ClubsOTA" box ticked (off at first), a spot of yourself | Your API token (not for its spots or its award list, which are public); for an upload, each park's QSOs from the log; for a spot, your callsign, the park, the QSO's frequency and mode |
| eQSL.info (not eQSL.cc) | `www.eqsl.info` | Test Sign-In; Upload to eQSL.info; Import from eQSL.info; Awards | Your API key; for an upload, the QSOs you tick; for an import, the log's date range |
| DxQSO | `api.dxqso.net` | Test Sign-In; Upload to DxQSO; Import from DxQSO | Your station token and the vendor token you add; for an upload, the QSOs you tick (an import asks for your whole log: DxQSO has no date filter documented) |
| OpenHamClock | The address you give in Settings → Accounts (your own copy, such as `http://localhost:3000`) | Test Sign-In; and, only when you log a QSO with the QSO panel's "The QSO, on OpenHamClock's map" box ticked (off at first), that QSO | Your write key, if you gave one; for a QSO, its call, grid, frequency, band, mode, date and time |
| Wavelog | The address you give in Settings → Accounts (your own Wavelog) | Test Sign-In; Upload to Wavelog (its station locations, then the QSOs you tick, one at a time) | Your API key; the QSOs you tick |
| LoTW | `lotw.arrl.org` | Import (LoTW); Test Sign-In; Awards (your DXCC credits) | Your username and password; for an import, the log's date range |
| QRZ.com Logbook | `logbook.qrz.com` | Upload and Import (QRZ.com Logbook); Test Sign-In; a Sync pipeline sending there (Settings → Sync), at the time you chose | Your API key, the log's date range and the QSOs you upload or Sync sends |
| Club Log | `clublog.org` | Upload (Club Log); Test Sign-In; a Sync pipeline sending there, at the time you chose | Your Club Log token and the QSOs you upload or Sync sends |
| ADIF | `adif.org.uk` | Newer ADIF versions (Settings → Linting → ADIF Version, while its weekly look is on): its latest release number once a week, and that release's files when a newer one is out | Nothing but the request |
| eQSL | `www.eqsl.cc` | Upload and Import (eQSL); a Sync pipeline sending there, at the time you chose | Your username and password, the log's date range and the QSOs you upload or Sync sends |
| World Radio League | `api.worldradioleague.com`, then the upload address it gives | Upload (World Radio League); Test Sign-In | Your API key (not to the upload address) and the QSOs you upload |
| POTA | `api.pota.app` | The Spots panel, every minute while it shows; Awards, when it opens or you press Refresh | For spots, nothing but the request; for Awards, Your Station's callsign |
| WWFF | `spots.wwff.co` | The Spots panel, every minute while it shows | Nothing but the request |
| Spothole | `spothole.app` | The Map's Spots layer and the Spots panel, with Spothole on in Settings → Spot Sources (it is at first): every 2 minutes while the Map is open or the panel shows | The programs asked for and the time of the last spot received (never a login) |
| DX cluster nodes | The nodes you add in Settings → Spot Sources (none at first) | The Map's Spots layer and the Spots panel: a telnet connection to each node that is on, while the Map is open or the panel shows | Your callsign as the login, then the commands you set; and, only when you log a QSO with the QSO panel's "The station, on the DX cluster" box ticked (off at first), a spot of the station you worked (unencrypted) |
| PSKReporter | `retrieve.pskreporter.info` | The Map's Spots layer and the Spots panel, with PSKReporter on in Settings → Spot Sources (it is at first): no more than every 5 minutes while the Map is open or the panel shows | Your callsign, or your 4-character grid square (Around my grid square), and your email if you give one |
| PSKReporter's live feed | `mqtt.pskreporter.info` (MQTT over TLS, port 1884) | The same: one connection while the Map's Spots layer or the Spots panel shows, for the reports as they are made | What it subscribes to: your callsign or the call you ask who hears, or a grid square or area |
| Country files | `www.country-files.com` | Settings → Reference Data → Country data → Update | Nothing but the request |
| LoTW user list | `lotw.arrl.org` | Settings → Reference Data → LoTW users → Update, and weekly while it is on | Nothing but the request |
| POTA park list | `pota.app` | Settings → Reference Data → POTA parks → Download | Nothing but the request |
| Park outlines: OpenStreetMap | `overpass-api.de` | Settings → Reference Data → Park outlines → Manage… → Download | A query for the areas tagged with POTA references in the location's box |
| Park outlines: pota-map.info | `pota-map.info` | the same, for Austria, Czechia, Denmark, Germany, Luxembourg and Switzerland | Nothing but the request |
| Park outlines: PAD-US | `edits.nationalmap.gov` (USGS) | the same, for US locations | Queries for the units named like the location's parks |
| IOTA group list | `www.iota-world.org` | Settings → Reference Data → IOTA groups → Download | Nothing but the request |
| Protomaps build list | `build-metadata.protomaps.dev` | Settings → Reference Data → Offline map regions → Manage… → Check Size | Nothing but the request |
| Protomaps build | `build.protomaps.com` | Settings → Reference Data → Offline map regions: Check Size (the region's index), Download (its tiles) | The byte ranges asked for |
| NOAA SWPC space weather | `services.swpc.noaa.gov` | Map → Space weather, once you tick Get space weather from NOAA SWPC, and Map → Aurora: every 15 minutes while the Map is open | Nothing but the request |
| CelesTrak | `celestrak.org` | The Map's Satellites layer, once you tick it, while the Map is open or “Elmer” Operating Aids show a satellite: the orbits every 2 hours at most, the satellite catalog once a day | Nothing but the request (for a satellite outside its amateur group, its catalog number) |
| SatNOGS DB | `db.satnogs.org` | The same: the satellites' transmitters, once a day at most | Nothing but the request |
| AMSAT satellite status | `status.amsat.org` | The same: what operators heard in the last three days, once an hour at most | Nothing but the request |

- **Credentials** are stored only in your macOS Keychain ("ADIF Lint: …" items), never in
  a file, and a saved password is never shown again. HamQTH's sign-in, LoTW's report API
  and eQSL's DownloadInBox take the login in the HTTPS address, as those services document
  it.
- **TQSL** runs on your Mac for LoTW uploads. A certificate passphrase you save is kept in
  your Keychain and passed on TQSL's command line, where other programs on your Mac could see
  it while TQSL runs. To offer your certificates, ADIF Lint reads TQSL's certificate file
  (`certs/user`, public certificates only). It reads a private key only to check a passphrase:
  when a station profile chooses a certificate, when you save the passphrase it asks for, and
  when Settings shows a profile, to say whether the saved passphrase still unlocks its
  certificate. That one certificate's key, from TQSL's `keys/` folder, is decrypted in memory to
  check the passphrase, then erased; it is never stored, copied or sent.
- **A DX cluster** is plain telnet, as DX clusters are: your callsign and everything the
  node sends travel unencrypted. ADIF Lint never logs in to one with a password, and closes
  the connection when the Map is closed or Show is unticked.
- **PSKReporter** asks the programs that query it for a contact email (its `appcontact`);
  ADIF Lint sends one only if you enter it in Settings → Spot Sources.
- **Sync Activity** listens and never sends: on the UDP and TCP ports of the applications you add, on `127.0.0.1`
  only unless you turn on Accept from other computers (Settings → Applications). It writes
  only to the log you chose and to its queue file in the plugin config folder. Sync's
  pipelines send QSOs on only to the local logbooks and online logbooks you switch on in
  Settings → Sync.
- **Each web request names ADIF Lint** to the server as
  `ADIFLint/<version> (+https://github.com/ssamjung2/Nextpad_plus_plus_ADIFLint)`, with no
  account or callsign in it.
- **Station Facts** (your name, QTH, age, weather and the rest, for Operating Aids' scripts)
  stay with the profile in `ADIFLint-profiles.adi`, and the scripts in `ADIFLint-scripts.adi`,
  both in the plugin config folder. Neither is written into a QSO or sent anywhere.
- **Settings** are kept in `ADIFLint.ini` in Nextpad++'s plugin config folder
  (`~/Library/Application Support/Nextpad++/plugins/Config/`), the accounts (not their
  credentials) in `ADIFLint-integrations.json` beside it, and ADIF Lint's database (local
  logbooks, recorded spots) in `ADIFLint.sqlite`, with its daily backups in the `Backups`
  folder beside that.

See [SECURITY.md](../../SECURITY.md) to report a security problem.
