// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The surfaces' parts, each a function in its surface's namespace (the namespace is the file's name in lower case; the Interactive
// Map's files share interactivemap), and what a surface lets another use: the state and helpers a part of another surface reads (the
// Map's window and helpers, the Enrich window, New QSO in the console). main.mm lists the parts in each mode's order.
#pragma once

#import "Harness.h"

#pragma mark - Shell

namespace shell {
/// The menu's sections in order, none a command; Reformat Log in Edit & Transform.
void sections();
/// The Logging & Operating and Map & Spots items; Settings above About; Integrations & Sync; the Panels menu, no Map Appearance (an
/// earlier version's panel), and Settings' sections as panels of their own.
void panelsMenu();
/// The submenus' commands and the checkable preference keep their native state.
void nativeState();
/// The four toolbar buttons, each with a light and a dark icon.
void toolbar();
/// messageProc answers.
void exports();
/// ADIFLint.ini saved as a new file in the old one's place: a save that can't be written whole leaves it as it was.
void settingsFile();
}  // namespace shell

#pragma mark - Settings

namespace settings {
/// Settings' search, Map Display's settings found in their groups, the switches, the sidebar's order, Database.
void search();
/// The first run's welcome: Settings at Your Station, a bad grid refused, the station saved.
void welcome();
/// The Accounts list: a card each, their pills and sign-in tests, Add, reordering, Off and On.
void accounts();
/// The country file updated (the fixture's partial table, used from then on), saved beside ADIFLint.ini.
void countryFile();
/// LoTW users downloaded, then in New QSO's lookup line.
void lotwUsers();
/// Reference Data before the run's downloads: its three groups, a row for each dataset, each row alike (name, purpose, pill, action).
void referenceData();
/// Each dataset in each state the fixtures give, by its row's action: busy, present, failed with its reason, the parts' downloads, Stop
/// and Remove; a download under way when the window closes, shown when it opens again.
void downloads();
/// A setting changed: the registry's one notification, once a change and none for a value written as it was; a Reset's, once; a
/// panel and Settings in step.
void changes();
/// The search's results list: typed, chosen by the keyboard, the sidebar back.
void results();
/// What is typed and not saved stays while a page fills again (Spot Sources, Database); a section's panel leaves nothing behind; a drag
/// writes ADIFLint.ini once.
void kept();
/// Settings' pages with its window closed: the changes they observe do nothing until it opens again (measured).
void quiet();
/// Search's rows of the accounts set up: each placed in its card; none for a row the card hides.
void found();
/// What Settings tells VoiceOver (search's count, Test Sign-In's result, Check Size's outcome); each i named by what it explains.
void said();
/// Settings made with no page, each page made when first shown and kept; what is set for a page not made yet set when it is made; search
/// making no page; each deep link as the first thing, landing on its page and control; Spot Configuration and Your Station before
/// Settings.
void lazy();
/// No Keychain query or certificate read on the main thread while Settings opens; Checking... until the status snapshot, then each
/// account's status; the certificates read once an open; a Keychain refusing, TQSL missing, an unreadable accounts file, each settled.
void statuses();
/// Each Remove of something you made asks first, in a sheet on the window its button is in (Settings', Spot Configuration's for the
/// section lent to it; Settings' for a station profile, Your Station's panel open or not): its words; Cancel keeps the thing and
/// ADIFLint.ini; Remove removes exactly it, found again by what it is.
void removes();
}  // namespace settings

#pragma mark - Editor

namespace editor {
/// The dwell time armed on both views.
void dwell();
/// The one error marked, the syntax coloured.
void colouring();
/// The hover tip, Next Problem and Fix Field Lengths.
void hover();
/// Reformat both ways, one undo step each; refused with a wrong length.
void reformat();
/// An ADX file checked against its schemas and the rules, never coloured or changed.
void adx();
/// Autocomplete: names, then values, with the length set; Escape ends it.
void autocomplete();
/// The Record Panel: the record under the caret, field by field.
void recordPanel();
/// Settings' Editor switches, saved; the log checked clean.
void settings();
/// Check Log on an ADI file's first activation, when the switch asks; not again, nor for a text file.
void checkLogOnOpen();
/// The ADIF version the checks follow (Settings' Linting page).
void adifVersion();
}  // namespace editor

#pragma mark - NewQso

namespace newqso {
/// Logging: required fields, the same contact again, a new log with a header.
void logging();
/// Choosing New QSO's fields: automatic, the log's fields; chosen, kept.
void fields();
/// New QSO's lookup as the call is typed: Look up's menu; the call's facts shown in QSO Details, not in New QSO; the empty fields
/// filled from the prefix, and taken back with the call.
void lookups();
/// A callbook's answer that comes after Log QSO: the next contact's fields stay empty; the call typed again is looked up again.
void lateAnswer();
/// New QSO's spot boxes, hidden and shown, through a burst of spot feed changes: measured.
void quietSpots();
}  // namespace newqso

#pragma mark - EnrichLog

namespace enrichlog {
/// Enrich from QRZ.com's window, as qrz() opened it.
extern NSWindow *ew;
/// Its Find Data button.
extern NSButton *findData;
/// Enrich from QRZ.com, HamQTH or Country Data (0, 1, 2), as its menu item chooses it.
void choose(NSInteger i);
/// Enrich from QRZ.com, HamQTH and Country Data; QRZ.com's Connection refused held for 24 hours.
void qrz();
/// With the account back, lookups work again.
void lookupsAgain();
/// Country data proposed and written for the features log.
void countryData();
/// Apply: changes proposed before the log changed go into their own records, found in the log as it is, or stay listed; none into
/// another log.
void stale();
}  // namespace enrichlog

#pragma mark - LogTools

namespace logtools {
/// The log tools, each on its own log.
void tools();
/// Bulk Edit's DISTANCE from both grid squares.
void distance();
/// Sort and Organize by CALL, and from the Log Table its sort.
void sort();
/// Bulk Edit, Remove Duplicates and Compare and Merge: a list made before the log changed writes nothing, and says so.
void stale();
/// Every task window the run opened: a normal window (HIG Windows), minimisable, never a tab, shown with a full-screen window; its
/// labelled option rows in an aligned form.
void windows();
}  // namespace logtools

#pragma mark - ActivationsSpots

namespace activationsspots {
/// POTA, WWFF, Spothole and ClubsOTA spots, worked and new, used in New QSO.
void spots();
}  // namespace activationsspots

#pragma mark - Uploads

namespace uploads {
/// Each service's upload and download, through the stand-ins.
void uploads();
/// The marks for replies that come later: in each record sent, found in the log as it is; none in another log; the rest named.
void marks();
/// The account an upload goes as: the one its window names, never one switched off.
void accountUsed();
}  // namespace uploads

#pragma mark - Imports

namespace imports {
/// The features log's folder for what its tools save (ADIFLINT_TEST_SAVE_DIR and ADIFLINT_TEST_FOLDER), as confirmations() made it.
extern NSString *outDir;
/// The features log; confirmations from five services, imported.
void confirmations();
/// Import CSV: a spreadsheet's names and formats become ADIF.
void csv();
/// Apply: a list made before the log changed, or for another log, writes nothing, and says so.
void stale();
}  // namespace imports

#pragma mark - LogTable

namespace logtable {
/// The Log Table's edit checks: an edit goes into the record edited, or into none, as rows arrive, the log changes and the table is sorted,
/// deleted from or made again; New File... and Open File... as sheets. `where` names the table in the messages; `paneOf` finds its pane;
/// `closeFrame`, in a console frame, closes the frame and shows it again (nullptr in its own window).
void editChecks(const char *where, std::function<NSView *()> paneOf, std::function<void()> closeFrame);
/// The features log in the Log Table: readable dates, an edit written back, a column hidden and shown.
void features();
/// The Log Table as a spreadsheet: copy, paste, fill.
void spreadsheet();
/// The edit checks, the Log Table on its own.
void edits();
/// The filter bar: each filter, together with the others and the search; Clear, Find Incomplete QSOs, the Filters button, More
/// Filters… in a narrow window, Bulk Edit on the rows shown.
void filters();
/// The Logbook's panels in the Log Table's own window: Details following the chosen row, its fields edited and added; the Map,
/// Summary and Awards by their buttons and the Panels menu, counting the QSOs shown or chosen; the column hidden with none on.
void panels();
/// The Logbook's rows' menu in the Log Table's own window: its items in order and enabled for the rows; Look Up, QSL ▸, Copy as ADIF
/// and CSV, Duplicate, Delete… asked; Show in Details, Log Summary and Awards; Log Tools' Renumber Serials…; the status line's numbers.
void managing();
/// The Logbook's files in the Log Table's own window: Export's QSOs Shown as ADIF…, ADX… and KML… saving the rows shown; Import's
/// ADIF or ADX File… and Cabrillo File… opening Compare and Merge Logs with the file chosen, its new QSO added by Apply.
void files();
/// The Logbook's Enrich and Upload on rows in the Log Table's own window: the toolbar's Enrich named for its rows, Enrich Log and
/// Find Data for the chosen rows alone; the rows' Enrich ▸ and Upload ▸, an Upload window listing the row chosen alone.
void actions();
/// The row actions, Bulk Edit Selected... and Remove FIELD from Every Record just after the log changed: into the records chosen, found
/// in the log as it is, or into none and said; the field the headings' menu opened over, by its name.
void rows();
}  // namespace logtable

#pragma mark - Exports

namespace exports {
/// Cabrillo from the features log.
void cabrillo();
/// QSL labels as a PDF.
void labels();
/// Mark as Sent: labels made before the log changed write nothing, and say so.
void stale();
}  // namespace exports

#pragma mark - Activations

namespace activations {
/// WWFF and SOTA: the tracker and the export follow the program.
void programs();
/// Station profiles, Start Activation, its log and layout, the tracker and the export.
void profiles();
}  // namespace activations

#pragma mark - CheckLog

namespace checklog {
/// Every problem, and the known repairs applied together.
void problems();
/// Repair Ticked: a list made before the log changed writes nothing, and says so.
void stale();
}  // namespace checklog

#pragma mark - SyncActivity

namespace syncactivity {
/// QSOs other programs announce, into the chosen log; the Logs pipelines.
void capture();
}  // namespace syncactivity

#pragma mark - Contest

namespace contest {
/// Field Day's exchange, its dupes and bands; serial numbers; no contest fields after Stop; a contest known by its rules (CQ WW SSB).
void fieldDay();
}  // namespace contest

#pragma mark - InteractiveMap

namespace interactivemap {
/// The Map's own window, as opening() found it.
extern NSWindow *mapw;
/// The map itself (an ADIFMapView, inside the split views).
extern NSView *mapView;
/// The list beside the map.
extern NSTableView *qsoList;
/// The Contacts box.
extern NSButton *contactsBox;
/// The projection (proj), Colour by (colour), Other programs (programsMenu) and Region (regionMenu) popups.
extern NSPopUpButton *proj, *colour, *programsMenu, *regionMenu;
/// The log at a glance, as the selected panel's rows have it (map.situation).
NSString *mapSummary();
/// Whether the Map's view with that identifier shows.
bool shown(NSString *ident);
/// Whether a layer of the Map's picture (map.layer.*, or map.canvas, the one view of a plugin built before the picture had layers) is
/// marked and not drawn yet.
bool layersMarked();
/// The map as the window server shows it now: the Map window's own picture (CGWindowListCreateImage, looked up at run time: only
/// this process's window), cut to the map view, its bytes; read until two readings agree (the window server shows a commit a frame
/// or so after it). Empty when there is none.
NSData *mapShown();
/// How many bytes of two such pictures differ (the longer's length when their lengths do).
size_t bytesDiffering(NSData *a, NSData *b);
/// The pixels of a part of the view (points, y up) where two such pictures differ by more than `levels` levels in a sample (two: the window
/// server's own rounding of translucent layers); SIZE_MAX when they can't be compared.
size_t pixelsApart(NSData *a, NSData *b, NSRect part, int levels = 2);
/// The Map's view with that identifier, in window coordinates (NSZeroRect none).
NSRect inWindow(NSString *ident);
/// A layer's box: map.<show|overlay|labels>.<layer>.
NSButton *mapBox(NSString *kind, NSString *layer);
/// A box set on or off, as a click sets it.
void setBox(NSButton *bx, bool on);
/// The zoom the Map shows ("2.2×"), "" none.
std::string zoomShown();
/// Where a place is drawn, in the Map's window.
NSPoint pointFor(double lon, double lat);
/// A mouse event at a point of the Map's window.
NSEvent *mouse(NSEventType type, NSPoint at, NSInteger clicks);
/// A popup's item chosen, as a person chooses it.
void pick(NSPopUpButton *p, NSString *title);
/// A popup menu's item by the start of its title, sent; whether it was.
bool menuAction(NSPopUpButton *p, NSString *prefix);
/// Whether a popup menu's item, by the start of its title, is ticked.
bool menuState(NSPopUpButton *p, NSString *prefix);
/// The Map opened on the map log: its status, Export PNG, the band filter, History at first, its cards moved and put back, zoom, a click, a
/// hover, the list to the record, Contacts' pins.
void opening();
/// The Lines box.
extern NSButton *linesBox;
/// The Overlay boxes of the CQ zones (cqBox), the ITU zones (ituBox) and the US states (statesBox).
extern NSButton *cqBox, *ituBox, *statesBox;
/// The map as drawn now.
NSBitmapImageRep *mapImage();
/// The colour at a window point of the map as mapImage() drew it (sRGB); nil outside it.
NSColor *colourAt(NSBitmapImageRep *rep, NSPoint at);
/// How far apart two colours are: the largest of their components' differences (9 if either is nil).
double colourGap(NSColor *a, NSColor *b);
/// How far a place is drawn from the middle of what the floating controls leave clear.
double regionMiddle(double lon, double lat);
/// Projections, colours, lines, Fit Log, the globe, Region, the zones, the palettes, day and night.
void drawing();
/// Terrain: the Himalaya shaded, the open sea as it was, on every projection; its kept images drawn and let go, the screen's picture
/// the indexed images'.
void terrain();
/// Space weather from NOAA SWPC's fixtures, the aurora, the NCDXF beacons.
void propagation();
/// The amateur satellites (the fixtures' six): fetched, kept, moving, chosen, in orbit round the globe and turned with it, off line.
void satellites();
/// The satellite chosen in the Map's list, whose layer shows; false when it has no row.
bool chooseSatellite(const char *name);
/// Region and overlays, worked states, More Filters' places, counties and cities, IOTA.
void overlays();
/// The map turned and zoomed to show that box (west, south, east, north).
void showBox(double w, double s, double e, double n);
/// The Map's hover line (map.hover).
NSString *hoverText();
/// POTA's parks: downloaded, found, hunted and activated, in your location, listed, outlined, many.
void pota();
/// The other programs' own box; the Layers section's groups close on their own.
void programs();
/// The panes hidden, shown and sized; the Map at its smallest.
void panes();
/// The panes in each layout's console frame that holds the Map and out again: never under their least, their sizes kept.
void panesInFrames();
/// The map zoomed by `factor` about its middle.
void zoomMap(double factor);
/// Map Detail: a region cut out of the build in Settings, drawn by the Map, removed.
void mapDetail();
/// Spothole, PSKReporter and a DX cluster: On the Air's spots, described, listed, used and posted.
void spots();
/// Off and on again within the feeds' limits; On the Air's Quick Views; offline; Only DX.
void spotsAgain();
/// VoiceOver on the map (spots() at 1A0KM's spot): its legend, selection, points and spots' rotor read and pressed; its controls named.
void voiceOver();
/// The workflows (History, On the Air) in the Map's toolbar, as the part that uses it last found it.
extern NSSegmentedControl *wfBar;
/// The Map's kept drawing made stale by each change that should (Panels/Map/MapCaches.h): its picture then the one drawn with
/// nothing kept, byte for byte.
void caches();
/// The Map's gestures (Panels/Map/MapGesture.mm): nothing drawn, hovered or listed during a drag, a pan and its momentum, a pinch, a
/// wheel's turns and a held key; the picture moved where the steps put it; drawn once, sharp, at each way a gesture ends.
void gestures();
/// The Map's picture as layers (Panels/Map/MapPicture.mm): hover draws no map layer; a change draws the layers that show it only;
/// the chrome stays put during a gesture; a pan within the margin uncovers the map drawn; no layer left stale after a change.
void pictureLayers();
/// Offline Mode and Night Mode move no panel or window: the Map in its own window, in the console, and in its own beside it; the
/// console's Log Table button; Spots a normal window.
void togglesLeavePanels();
/// The Map's own window's toolbar: its items in Apple's order, nothing centred; no panel's button (the console's toolbar has them),
/// More's Panels menu instead; arranged by the person.
void toolbarPanels();
/// The documentation's screenshots (ADIFLINT_DOCS only).
void docs();
/// The Map closed after its checks.
void closing();
/// The unopened mode's ini, written before the plugin reads its settings.
void seedIni();
/// What the other panels ask of the Map's spots before it opens, answered as a Map with no spots.
void unopened();
}  // namespace interactivemap

#pragma mark - Docs

namespace docs {
/// The docs mode's ini: the station, and the scene's own settings.
void seedIni();
/// The documentation's picture ADIFLINT_TEST_DOCS names, taken.
void picture();
}  // namespace docs

#pragma mark - MapDisplay

namespace mapdisplay {
/// The Map's More menu: its Map Display... item, titled as the page, and no button for it; Settings shown at Map Display and put
/// back as it was.
void button();
/// The Map follows Map Display live, the page open and never opened again.
void live();
/// Reset to Defaults: the headings follow at once; mapStyleGroupsOpen (where 1.10.0 and earlier kept Map Appearance's open cards)
/// never written.
void defaults();
/// Map Display's groups always open: mapStyleGroupsOpen never written through the run.
void neverWritten();
}  // namespace mapdisplay

#pragma mark - OperatingConsole

namespace operatingconsole {
/// New QSO's window, as Start Logging's layout holds it (startLogging()).
extern NSWindow *qwL;
/// Start Logging's layout: the Map, the Log Table and New QSO; its Map put back for the checks after.
void startLogging();
/// A long note wrapping; the Log Table's New File and Open File; the layouts and the console's toolbar, each layout at the window's least
/// size; frames into tabs, their actions, kept; Night Mode; Save Layout As; no least size left on a panel's own view; Start Contest.
void layouts();
/// The layout versions mode's ini (a newer build's layouts, of another version, beside yours), written before the plugin reads it.
void seedIni();
/// Layouts of another version: nothing of them restored, each kept as it is through a run that saves layouts; yours restored.
void versions();
}  // namespace operatingconsole

#pragma mark - Clocks

namespace clocks {
/// The Clocks panel: its clocks added, removed, looked at, moved.
void panel();
}  // namespace clocks

#pragma mark - OperatingAids

namespace operatingaids {
/// The aids for an activity by its id (everyday, hunting, activating) whatever is going on, or as what is going on chooses (nil);
/// brought up to date for New QSO's contact.
void activity(NSString *ident);
/// Operating Aids in Everyday, Activating and Hunting: before, notes, suggestions, scripts, Copy, Station Facts, options, Prompt
/// Style.
void aids();
}  // namespace operatingaids

#pragma mark - OperatingAidsPanel

namespace operatingaidspanel {
/// Suggestions: as many as the menu says in each activity, new ones for each new call, all dismissed said; nothing changed while typing.
void suggestions();
/// Which blocks show at 100, 200 and 400 points, in each activity, look and text size; the count of suggestions that wait.
void blocks();
/// The scripts as steps: opened, copied and moved on, with the pointer and the keyboard; none for a mode, said.
void steps();
/// A satellite's pass: chosen on the Map or in New QSO, how to work it, its fields filled and let go of by an ordinary QSO.
void satellite();
/// The band plan and the Q-codes, with no contact in hand and when asked for.
void reference();
/// What is going on chooses the activity: Everyday; Hunting for a station spotted or a spot used; Activating in an activation or a
/// contest. The menu's heading and the colour say which.
void activities();
/// Now's count and bar in an activation, its verdict and exchange in a contest.
void activationAndContest();
/// The blocks for the height a console frame gives the panel.
void inConsole();
/// Start Activation for US-1234, into the log open now; its window.
NSWindow *startActivation();
/// The activation finished from its window, and the windows Finish… opens put away.
void finishActivation(NSWindow *task);
}  // namespace operatingaidspanel

#pragma mark - OfflineMode

namespace offlinemode {
/// Every request refused, links not opened; the menu tick and Settings agree.
void offline();
/// Every session's requests say who is asking in one spelling, to an HTTP server of the run's own on this Mac.
void userAgent();
}  // namespace offlinemode

#pragma mark - PanelTable

namespace paneltable {
/// The panel table, the Panels menu and the console's frames agree; each panel shown and hidden.
void panels();
/// Every command that shows, hides, moves or arranges a panel, each followed by one check that every panel says the same in every
/// place that shows it; each panel left as it was found.
void commands();
/// The language report's run: every place that names a panel says the entry's title, as the Panels menu does, in that language.
void titles();
/// The invariant commands() checks after each command, checked now from another part (the containment mode's states): every panel
/// says the same in every place that shows it. `when` names the state in the check's message.
void checkEveryPanel(const std::string &when);
}  // namespace paneltable

#pragma mark - WindowViews

namespace windowviews {
/// The one window's views: what each shows, chosen by the switcher, the keyboard or a layout; what is kept from view to view.
void views();
/// The menu's Views and their keys, and the commands that open a panel in the view that has it.
void commands();
/// The World Map view's toolbar: the Map's controls after the view switcher, in the arrangement its own window's toolbar has.
void mapToolbars();
/// The World Map view's Mode, Offline and Night: placed and named; Log History's Mode its own, On the Air's the hunt's; Offline taking
/// On the Air to Log History and back; their overflow forms; none in a frame's row; the right-click there too.
void mapModes();
/// The Activation view's toolbar, the activator's: its items named, the mode, Spot Myself, Offline and Night following what they
/// change; its frames changed by the panels' buttons, kept, and its five again with Restore Default Layout.
void activation();
/// A logged QSO chosen in the Log Table: shown in QSO Details and the Static Map, edited in the QSO panel (Save Changes, Cancel).
void chosenQso();
/// The Map's filter bar in the Operating view and its Filters button, Show Filter Bar; the map's right-click away from a marker and
/// the Interactive Map menu's display submenus; the toolbar's display items (Customize Toolbar's).
void mapDisplay();
/// Placing a panel: its toolbar button dropped on a frame (beside it, a tab in it, refused onto itself), Place ▸ in the Panels menu
/// and in a button's menu, and a press on a button (a click as before, a drag the panel's).
void placing();
/// The Logbook's toolbar: its labelled items, the Log pop-up (the open logs, Recent Logs, a local logbook opened read-only), Log
/// Tools naming the rows chosen, Import and Export; the table's own window's toolbar.
void logbook();
/// Presses as a mouse makes them: Offline and Night and the panel buttons in every view, a QSO chosen and let go in the Logbook.
void clicks();
}  // namespace windowviews

#pragma mark - PanelHosts

namespace panelhosts {
/// The containment mode's ini, written before the plugin reads its settings.
void seedIni();
/// Every panel in its host, on its own and in the console, moved and closed every way.
void panelHosts();
}  // namespace panelhosts

#pragma mark - ContactOnMap

namespace contactonmap {
/// The mode's ini (your station, New QSO's lookup by QRZ.com) and POTA's test park list, written before the plugin reads them.
void seedIni();
/// The Static Map: the contact in its country, at the callbook's grid, at a park, at a grid or a LAT and LON typed, as each comes in.
void staticMap();
/// The Static Map's menu in its own window: Size (its height), Show, Overlays and Region kept; Choose Region…'s box; Copy Map.
void staticMapMenu();
/// The contact's marker on the Interactive Map: at its place as each detail comes in, its layer alone drawn; the pointer, a click,
/// VoiceOver, the legend, its layer off; a QSO logged, New QSO closed; every palette, Night, the globe.
void marker();
/// The Map moved to the contact when its place has settled out of view: not at a key, once, as little as it must, at its zoom, flat and
/// on the globe; never against the operator's own drag, nor back to a place they moved away from, nor for a style.
void moves();
}  // namespace contactonmap

#pragma mark - MapBenchmark

namespace mapbenchmark {
/// The benchmark mode's ini (its station) and POTA's park list (generated, its real size), written before the plugin reads them.
void seedIni();
/// The Map's frames timed during each gesture on generated logs, a frame and a layer at a time; the results in ADIFLINT_BENCH_OUT.
void benchmark();
}  // namespace mapbenchmark

#pragma mark - Looks

namespace looks {
/// ADIFLINT_SNAPSHOT_DIR only: each panel but the Map, each Settings page, the task windows and sheets pictured in each look.
void matrix();
/// ADIFLINT_SNAPSHOT_DIR only: Operating Aids' view `v` in its window `w`, in each text size and layout, in each look; `choose` picks an
/// item of their menu ("Large", "Cards"). Called from Operating Aids' checks, where the aids have lines to show.
void aids(NSWindow *w, NSView *v, const std::function<void(NSString *)> &choose);
}  // namespace looks

#pragma mark - LanguageReport

namespace languagereport {
/// Every window in the language: what its table didn't change, overlaps, text cut short.
void report();
}  // namespace languagereport

#pragma mark - WindowFrames

namespace windowframes {
/// The window frames mode's ini (the first run done, so no welcome) and a host with no docking manager, before the plugin reads them.
void seedIni();
/// Windows opened for the first time, moved, closed, opened again and left about, in two layouts; then the next run (seedAgain, again).
void left();
/// The next run's ini: the one left() left (ADIFLINT_TEST_WINDOW_FRAMES_AGAIN), and the same host, before the plugin reads them.
void seedAgain();
/// Each window where the run before left it, or fitted to the screens there are.
void again();
/// The task windows' identifiers, which their frames are kept under.
void identifiers();
}  // namespace windowframes

#pragma mark - Chores

namespace chores {
/// Each chore's scheduler as the system was given it, and its block run once as the scheduler runs it: the local database's hourly
/// upkeep (old spots removed, a backup when a day has passed) and the weekly ADIF check (asked each day, a look when a week has
/// passed, against the fixture), each put off when the system asks; the weekly one stopped and scheduled again with its switch.
void chores();
}  // namespace chores

#pragma mark - Appearances

namespace appearances {
/// HIG's text styles at HIG's sizes where the plugin uses them: Settings' page heading (Title 1), a group's heading (Title 3), a row's
/// note (Callout), the Add Application sheet's title and Sync Activity's headline (Title 2), a capability pill's text (Subheadline).
void type();
/// Night Mode over full screen: a window's title bar red again as it goes in and comes out; AppKit's full-screen title bar window left.
void night();
}  // namespace appearances
