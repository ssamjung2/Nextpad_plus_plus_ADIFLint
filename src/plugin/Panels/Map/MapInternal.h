// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// The Interactive Map's internal header: the window's state (`mw`) and what the Map's parts share, each part's calls under the file
// that defines them. Not for outside Panels/Map: the rest of the plugin uses Map.h.
//
// Threading:  the main thread, as AppKit and the window's state are.
#pragma once

#import "Panels/Map/Map.h"
#import "Foundation/PluginHost.h"
#import "Services/Hunt.h"
#import "Services/MapDisplay.h"
#import "Services/Lookup.h"
#import "Services/PassAlerts.h"
#import "Services/Satellites.h"
#import "Panels/Map/MapView.h"
#import "Panels/Map/MapLayerTable.h"
#import "Windowing/Panels.h"
#import "Windowing/Console.h"
#import "Windowing/PanelHost.h"
#import "UI/Cards.h"
#import "UI/Controls.h"

#include <array>
#include <map>
#include <optional>
#include <set>
#include <string>
#include <vector>

/// A row of the list under the map (the QSOs chosen; the contacts, parks or spots in view): what it is on the map, where, its
/// colour; its texts come from the list's `text`, by column. A click chooses it on the map, a double-click opens it (zooms to it,
/// or goes to the QSO).
struct ADIFViewRow {
    ADIFMapHit hit;                 ///< what choosing it chooses on the map (None: nothing)
    size_t item = 0;                ///< into the list's data: a QSO, a park, a spot
    double lat = 0, lon = 0;        ///< where it is
    double km = -1, bearing = 0;    ///< from where the list measures; km < 0: not placed
    double span = 0.03;             ///< how far round it a double-click shows (degrees)
    NSColor *color = nil;           ///< its mark's colour (a dot, or POTA's tree); nil: no dot
    bool tree = false;              ///< its mark POTA's tree (a POTA activator's spot), else a dot
    bool rough = false;             ///< placed at its country's centre: its distance only roughly
};

/// The list's table source and delegate (`mw.listRows`): the rows of the page shown, their cells, and what a row chosen or opened,
/// a sort or a column moved does; also the delegate of the window's menus that fill as they open (`fillMenu`).
@interface ADIFViewList : NSObject <NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate>
@property(nonatomic) std::vector<ADIFViewRow> rows;  ///< the page shown
@property(nonatomic) std::map<std::string, int> styles;  ///< a column's: 0 text, 1 digits, 2 digits on the right
@property(nonatomic) BOOL quiet;     ///< the map chose the row: don't tell it back
@property(nonatomic) BOOL building;  ///< the columns are being set: their moves and sizes aren't the user's
/// A row's text in a column, by the column's identifier (the "mark" column is the row's dot or tree, drawn by the list).
@property(nonatomic, copy) NSString * (^text)(const ADIFViewRow &row, const std::string &column);
/// A row selected by the person (not while `quiet`): it is chosen on the map.
@property(nonatomic, copy) void (^onChoose)(const ADIFViewRow &row);
/// A row double-clicked (else the one selected): it is opened.
@property(nonatomic, copy) void (^onOpen)(const ADIFViewRow &row);
/// A column's title clicked to sort (not while `building`).
@property(nonatomic, copy) void (^onSort)(void);
/// A column moved or resized by the person (not while `building`).
@property(nonatomic, copy) void (^onColumnsChanged)(void);
/// Fills a menu the list is the delegate of, as it opens: a row's, the bell's, Home's, Find's results, a Quick View's, the operating
/// styles' menu, a layer's, else the columns' (the table header's and the Columns button's).
@property(nonatomic, copy) void (^fillMenu)(NSMenu *menu);
@end

/// The floating controls' view on the map (`map.nav`: the zoom buttons, Home, Fit Log, World): translucent and rounded, with a
/// hairline edge, light or dark as the map is so that its controls read against it. Clicks, scrolls and pinches on it stay on
/// it, off the map.
@interface ADIFFloatingControlsView : NSView
@end

/// A row of the Quick Views at the top of the Map's sidebar (a symbol, its name, how many of it there are); one is chosen at a time.
struct ADIFQuickRow {
    std::string title, count, tip;  ///< its name, how many there are (as text) and its tooltip
    NSString *symbol = nil;         ///< its SF Symbol
    unsigned colour = 0;  ///< the symbol's tint as 0xRRGGBB; 0: the secondary label colour
};

/// The Quick Views' table source and delegate (`mw.quickRows`).
@interface ADIFQuickViews : NSObject <NSTableViewDataSource, NSTableViewDelegate>
@property(nonatomic) std::vector<ADIFQuickRow> rows;  ///< the workflow's Quick Views, then the person's own
@property(nonatomic, copy) void (^onChoose)(NSInteger row);  ///< a row chosen (not while `filling`)
@property(nonatomic) BOOL filling;  ///< the rows are being set: a selection then is not a choice
@end

/// Completions for a token field: the candidates that start with what was typed, then those that contain it (case and diacritics
/// ignored), 40 at most.
@interface ADIFTokenCompleter : NSObject <NSTokenFieldDelegate>
@property(nonatomic, copy) NSArray<NSString *> *candidates;  ///< what it completes from
@end

namespace map {

/// What the list under the map lists (`mapListKind`): the QSOs chosen, the contacts, parks or spots in view, every QSO shown
/// newest first, Check Log's issues, the DXCC entities, the satellites (while their layer shows).
enum ListKind { kListSelected, kListContacts, kListParks, kListSpots, kListRecent, kListIssues, kListDxcc, kListSatellites };
/// How many kinds the list has.
const int kListKinds = 8;
static_assert(kListKinds - 1 == settings::mapListKind.spec.high, "mapListKind's range (adif_settings.h)");

/// A problem Check Log finds in one of the QSOs the map shows (the list's Issues).
struct ADIFIssue {
    size_t qso = 0;     ///< into MapData::qsos
    bool error = true;  ///< else a warning
    std::string field, message;  ///< the field it is in, and what Check Log says
    size_t start = 0;   ///< where it is in the log (bytes)
};

/// A station on your watch list, spotted (the bell lists them).
struct ADIFWatchedSpot {
    std::string call, band, khz, mode, what;  ///< what: on the list for (adif::watchedFor)
    long long epoch = 0;                      ///< when it was spotted (Unix seconds)
};

/// The Map's window and its parts: the controls each part makes and the others reach, and what the window keeps while the plugin
/// runs. One, `mw`, made empty; its parts are set as the window is made (cmdMap), so each is nil until the Map is first opened.
struct MapWindowState {
    /// Its content's host, which shows, hides and asks; set as the window is made, so none until the Map is made. Its window (the
    /// host's, windowing::makeHost's) shows only while the console doesn't hold its content.
    ADIFPanelHost *host = nil;
    ADIFMapView *view = nil;    ///< the map view (MapView.h)
    NSButton *show[kLayerCount] = {}, *overlay[kLayerCount] = {}, *labels[kLayerCount] = {};  ///< the layers' boxes (no Show for cities)
    NSButton *contacts = nil, *lines = nil, *mine = nil;  ///< the sidebar's Contacts: the QSO markers, the lines to them, home station
    NSPopUpButton *programs = nil, *projection = nil, *colorBy = nil;  ///< Other programs' pull-down; the projection; Colour by
    NSPopUpButton *band = nil, *mode = nil, *dates = nil, *confirmed = nil;  ///< the filter bar's QSO filters
    NSTextField *status = nil, *zoomLabel = nil;  ///< the selected panel's description; the zoom between the floating controls' buttons
    NSTextField *situation = nil;  ///< the status bar's right side: the log and the spots, for the operator
    NSTextField *slots = nil;      ///< the contact's DXCC entity's band slots, under its description
    NSTextField *contactTitle = nil;  ///< what the Selected card is about, in bold, over its description
    NSTextField *today = nil, *air = nil, *wantedLabel = nil;  ///< Situation's: today's QSOs; the busiest bands and the sun; wanted now
    NSStackView *wanted = nil;     ///< the spots most wanted, as links
    NSView *statHost = nil;        ///< the log at a glance (a table made afresh each time): a row a layer, worked and confirmed
    ADIFMapHit chosenHit;          ///< what was clicked last (the Selected card shows it when the pointer is on nothing)
    NSSplitView *bodySplit = nil, *middleSplit = nil;  ///< sidebar | map and list | selected; the map over the list (their controllers')
    bool splitsRestored = false;  ///< the dividers put where they were left (once, at the first show): their moves are kept from then on
    // The workflows (History: the log; On the Air: the spots), the sidebar with its Quick Views and
    // sections, the selected panel, the zoom buttons on the map, and the footer.
    NSSegmentedControl *workflow = nil;  ///< the toolbar's workflows: History, On the Air
    NSSegmentedControl *modeToggle = nil;  ///< the toolbar's Mode: CW, Phone, Data, All (map.mode)
    NSButton *offlineButton = nil, *nightButton = nil;  ///< the toolbar's Offline and Night (map.offline, map.night)
    int historyModeGroup = -1;  ///< Log History's Mode (-1 All, else adif::modeGroup's); On the Air's is the hunt's
    int modeGroupUsed = -1;     ///< the Mode the QSOs shown were kept by (refresh): the hunt's changing it asks for them again
    bool backOnAir = false;     ///< Offline Mode took the Map from On the Air to Log History: turned off, it goes back
    NSView *sidebar = nil, *selectedPanel = nil, *nav = nil, *spotsSection = nil;  ///< the panes; the floating controls; Spots' card
    NSButton *paneToggle[3] = {};  ///< the sidebar, the list, the selected panel
    bool focusRestore[3] = {};      ///< the panes Focus Map hid, to show again
    NSMutableDictionary<NSString *, ADIFCard *> *sectionCards = nil;  ///< the cards of the sidebar and the selected panel, by name
    // The Layers section's groups (areas, programs, places, contacts, sun), each closed on its
    // own: its grid rows or views, and its triangle.
    NSMutableDictionary<NSString *, ADIFCard *> *layerGroupCards = nil;  ///< the Layers sub-cards
    NSButton *otherBox = nil;              ///< Other programs' row: any of them shown
    NSSegmentedControl *paletteBar = nil;  ///< the Map section's palettes, one click each
    NSTableView *quickTable = nil;         ///< the Quick Views' table
    ADIFQuickViews *quickRows = nil;       ///< its source and delegate
    NSLayoutConstraint *quickHeight = nil;  ///< its height, as its rows need
    NSMenu *viewsMenu = nil;          ///< a Quick View's own (right-click): remove one of yours
    NSPopover *saveViewPopover = nil;  ///< Save View...: its name
    NSTextField *saveViewName = nil;   ///< the name typed there
    NSTextField *hover = nil, *summaryLabel = nil;  ///< the status bar's: what is under the pointer; the log and its QSOs
    NSTextField *scopeLabel = nil;  ///< the status bar's: what the map shows; On the Air a dot of the feeds' health, clicked their state
    NSPopUpButton *continentPopup = nil;  ///< the toolbar's continent (one of More Filters' continents)
    NSPopUpButton *satellitePopup = nil;       ///< the filter bar's satellite
    NSPopUpButton *satelliteStatePopup = nil;  ///< and whether it works, there while the Satellites layer shows
    NSPopUpButton *spotAgeBar = nil, *spotSourceBar = nil;  ///< On the Air's: how new the spots, from which source (as Sources and Filters)
    NSStackView *huntBox = nil;                          ///< On the Air's hunt, atop the Quick Views card: its ticks and Needed
    std::vector<std::pair<unsigned, NSButton *>> huntTicks;  ///< its tick boxes, a hunt tick each (adif_hunt.h)
    NSSegmentedControl *huntNeeded = nil;                ///< its Needed
    bool choosingStation = false;  ///< a station chosen for the Spots panel (chooseStation): not told back to it
    NSButton *synced = nil;  ///< the status bar's last confirmations download; a click opens Uploads & Confirmations
    NSStackView *chips = nil;             ///< the filters on that the toolbar doesn't show, each a tag that removes it
    NSButton *centerButton = nil;         ///< the selected panel's Center
    NSTextField *passesLine = nil;  ///< Situation's next passes
    NSButton *passesButton = nil, *followButton = nil;  ///< its Show Its Passes and Follow, for a satellite
    NSPopover *passesPopover = nil;                     ///< Show Its Passes
    NSButton *greyLineBox = nil, *dayNightBox = nil;  ///< the sidebar's Sun boxes (Map Display has them too)
    NSButton *auroraBox = nil, *beaconsBox = nil, *heatBox = nil;  ///< the sidebar's propagation layers
    NSButton *terrainBox = nil;                                     ///< Base map: terrain, and how strong
    NSPopUpButton *terrainStrength = nil;                           ///< how strong: subtle or strong
    NSButton *solarTile = nil;     ///< the header's space weather (NOAA SWPC)
    NSPopover *solarPopover = nil;  ///< its popover
    NSTimer *beaconTimer = nil;    ///< redraws as the beacons take turns
    NSTimer *satelliteTimer = nil;  ///< places the satellites each second while they show
    NSButton *legendBox = nil;     ///< the Layers card's Legend
    NSView *satelliteBoxes = nil;   ///< the boxes under Satellites in the Layers card, there while it is ticked
    NSButton *satelliteTrackBox = nil, *satelliteCoverageBox = nil;  ///< those boxes
    // The selected panel's parts: what kind of thing it is, a line under its name, its facts, and
    // for a spot why it's worth working.
    NSTextField *chosenBadge = nil, *chosenSubtitle = nil;  ///< what kind of thing is chosen; the line under its name
    NSGridView *chosenFacts = nil;   ///< its facts, a label and a value a row
    NSButton *viewQso = nil;         ///< the one QSO chosen, in the log
    NSView *actions = nil;           ///< Center, View QSO, Watch: laid out again as they show and hide
    NSView *recentHost = nil;        ///< On the Air's newest spots, a row each (made afresh)
    NSView *recentSection = nil;     ///< their caption and View all spots
    NSView *bandHost = nil, *bandSection = nil;  ///< Band conditions (On the Air): a table a band (made afresh), its line, its caption
    NSTextField *bandCaption = nil;               ///< its heading, which says it shows every band while the band filter is on
    NSView *awardsHost = nil, *awardsSection = nil;  ///< Awards (History): a row an award, made afresh
    NSTextField *bandLine = nil;    ///< Band conditions' line for the band in focus
    NSView *whyBox = nil;           ///< a spot's reasons to work it, in a tinted box
    NSStackView *whyList = nil;     ///< the reasons, a row each
    NSView *detailsSection = nil;  ///< a spot's Details: who heard it, your QSOs with it, its references, its entity
    NSTextField *detailsText = nil;  ///< their text
    NSView *bandBody = nil;  ///< Band conditions' body, opened by a reason's arrow
    int markedDxcc = 0;      ///< the entity a reason's arrow marked in the list's DXCC (what is chosen on the map stays)
    ADIFMapHit markedFor;    ///< while this stays chosen
    bool applyingView = false;  ///< a Quick View is setting the layers: not a change of the user's own
    bool viewSetConfirmed = false;  ///< Needs confirmation set the Confirmed menu to Not confirmed (undone to All QSOs)
    std::vector<adif::Record> only;  ///< The Logbook's QSOs, alone in History (showThese), found in the log at each refresh; a tag
    intptr_t onlyBuffer = 0;         ///< the log they are in: another log lets them go
    // The watch list: the selected panel's Watch, its editor (the Spots section), and the header's
    // bell, with the watched stations spotted (those not seen since it was last opened tint it).
    NSButton *watchButton = nil, *watchEdit = nil, *bell = nil;  ///< the selected panel's Watch; Spots' Watch List...; the bell
    NSButton *nextButton = nil;  ///< the selected panel's Next Opportunity
    size_t opportunities = 0;    ///< the spots ranked as opportunities (Hunting)
    NSMenu *bellMenu = nil;      ///< the bell's menu (fillBellMenu)
    NSMenu *homeMenu = nil;  ///< the Home button's own: set or forget the Home view
    NSSearchField *findField = nil;  ///< the header's search: a call, grid square, DXCC entity or park, found on the map
    NSMenu *findMenu = nil;          ///< what it found, when more than one
    std::vector<ADIFWatchedSpot> watchedSpots;  ///< newest first, whichever Quick View is chosen
    std::set<std::string> bellSeen;             ///< "call|band" of those listed when the bell was last opened
    long long newestSpot = 0;                   ///< the newest spot of all, for whether the feeds went quiet
    // More Filters: places.
    NSButton *moreFilters = nil, *clearFilters = nil;  ///< the filter bar's More Filters... and Clear
    NSPopover *filterPopover = nil;  ///< More Filters' popover, made when first shown
    NSButton *continent[7] = {}, *parksToo = nil;  ///< its continents; the POTA parks you haven't worked limited too
    NSTokenField *dxccTokens = nil, *stateTokens = nil, *countyTokens = nil, *potaTokens = nil;  ///< its places, as tokens
    NSTokenField *spottedTokens = nil, *heardByTokens = nil;  ///< More Filters' Spots: the stations spotted, who heard them
    NSTextField *cqField = nil, *ituField = nil;  ///< its zones
    NSTextField *withinField = nil, *withinUnits = nil;  ///< within so far of your station
    NSPopUpButton *recordsPopup = nil;                   ///< which records: all, without a square, duplicates, with problems
    NSPopover *datesPopover = nil;                       ///< the dates menu's Custom Range
    NSDatePicker *dateFrom = nil, *dateTo = nil;         ///< its two days
    NSPopUpButton *regions = nil;                        ///< its regions' pull-down
    NSMutableArray *completers = nil;  ///< the token fields' completers (ADIFTokenCompleter), kept here: a field holds its delegate weakly
    // Spots: the popover of their own filters, Refresh, Use in New QSO, and what tells the Map of new ones.
    /// Spots' Sources and Filters... and Refresh Spots; the selected panel's New QSO; More Filters' Show who hears.
    NSButton *spotsButton = nil, *refreshSpotsButton = nil, *useSpot = nil, *spotsOnly = nil;
    NSTextField *spotsOnlyCall = nil;  ///< the station whose listeners Show who hears shows
    NSPopover *spotsPopover = nil;     ///< Sources and Filters' popover
    NSPopUpButton *spotAge = nil;  ///< its age
    NSButton *spotSource[5] = {};  ///< as kSpotSources
    NSButton *moreSource[5] = {};  ///< More Filters' Sources, as kSpotSources
    NSButton *spotDxOnly = nil;  ///< Only DX: your own country's stations left out
    NSTextField *spotStatus = nil;  ///< Sources and Filters' status: the stations on the map, then the feeds' state
    // The list under the map: what it lists (the QSOs chosen; the contacts, parks or spots in
    // view), from where, sorted how, which page, and what places it.
    NSView *listPanel = nil;  ///< the list's pane (makeList)
    NSSegmentedControl *listKind = nil, *listUnits = nil;  ///< what it lists (ListKind); miles or kilometres
    NSTextField *listTitle = nil, *listHint = nil, *listGrid = nil, *listPageLabel = nil;  ///< its title, hint, grid square, page
    /// Where it measures from, how many a page, which columns, within how far, and the sort.
    NSPopUpButton *listFrom = nil, *listPageSize = nil, *listColumnsMenu = nil, *listWithin = nil, *listSortMenu = nil;
    NSMenu *listRowMenu = nil;  ///< a row's own: New QSO, View QSO, Center, Zoom to It
    NSStackView *listTop = nil, *listFooter = nil;  ///< the list's bars: what gives way when narrow (fitListBars)
    NSButton *listBack = nil;  ///< after a click on the map switched the list to Selected: back to what it listed
    int listBackKind = -1;     ///< what it listed then (ListKind); -1 none
    NSView *nearestTo = nil;   ///< "Nearest to:" and where it measures from
    NSSearchField *listSearch = nil;  ///< the list's search: the rows with this in a column
    NSButton *listPrev = nil, *listNext = nil;  ///< the pages
    NSTableView *listTable = nil;  ///< the list's table
    ADIFViewList *listRows = nil;  ///< its source and delegate, and the window's menus' delegate
    bool listQueued = false;  ///< filled again shortly (queueViewList)
    bool listAfterGesture = false;  ///< asked for while a gesture was under way: filled once it ends (onViewSettled)
    int listColumnsFor = -1;          ///< the kind the table's columns are for
    size_t listPage[kListKinds] = {};  ///< each kind's page
    std::vector<ADIFIssue> issues;     ///< Check Log's errors and warnings in the QSOs shown
    bool choosingFromList = false;    ///< a row chose it, or it is chosen again: the list stays as it is
    bool pageToChosen = false;        ///< the list as next filled turns to the page of what is chosen on the map
    // POTA parks in: the park filter's button (its popover ParkFilter.mm's).
    NSButton *parkPlacesButton = nil;  ///< the park filter's button (POTA parks in)
    /// Where a spot's New QSO sends its fields (New QSO's handler, map::setSpotHandler).
    void (^spotHandler)(const std::vector<std::pair<std::string, std::string>> &) = nil;
    adif::MapData data;               ///< the log as the filters keep it, for the map (refresh)
    std::vector<ADIFMapEntity> dxcc;  ///< the DXCC entities of its QSOs, from the country data
    adif::WorkedIndex shownWorked;    ///< what those QSOs worked, for the DXCC list's marks (the spots' is the whole log's: MapView)
    std::vector<size_t> listed;   ///< the QSOs chosen (the list's Selected): indexes into data.qsos
    std::string summary, chosen;  ///< the status line when nothing is under the pointer (the log's counts); what was clicked last, described
    std::string home;             ///< the grid the globe, rings and paths start from
    intptr_t buffer = 0;          ///< the Nextpad++ buffer whose log the map shows
    // Operators' names from the callbook New QSO looks calls up in (QRZ.com or HamQTH), by call,
    // each asked once: "" while asking or when it had none.
    std::map<std::string, std::string> callbookNames;  ///< by call: the name, "" while asking or none
    std::set<std::string> callbookAsking;              ///< the calls asked and not answered yet
    ADIFCallbookClient *callbook = nil;                ///< the callbook asked, made when first needed
    NSInteger callbookSource = -1;                     ///< the ADIFSource it asks; -1 none
};
/// The Map's window and its parts (Map.mm): one for the plugin's life.
extern MapWindowState mw;

// Its window or its frame, through its host (Map.mm).
/// The keyboard to a view of its content, in the window its content is in (its own, or the console's); false when refused.
bool makeFirstResponder(NSResponder *responder);
/// Said by VoiceOver at high priority, posted with the window its content is in (its own window, or the console's).
void announce(NSString *said);

/// A sidebar card's control asked for (its popover): the sidebar shown and the card open; Spots' card is On the Air's.
void revealSection(NSString *name);
/// On the Air's Band conditions, from the spots on every band (as the Spots filters keep them): a row a band, and a line for the band in
/// focus (the band filter's, else the chosen spot's, else the one most heard near you).
void fillBandConditions();
/// To the other workflow (0 History, 1 On the Air): this one's settings kept for the set-up in force, the other's back.
void switchWorkflow(int to);
/// The workflow in force: 0 History, 1 On the Air (`mapWorkflow`).
int workflow();
/// Whether the Map shows the spots: On the Air.
bool onAir();
/// The Quick View chosen; -1 when the layers were changed since (History).
int quickView();
/// The workflow's Quick Views, with their counts, the chosen one selected.
void fillQuickViews();
/// `text` in the status bar's middle: what is under the pointer (it is its tooltip too).
void showHover(const std::string &text);
/// The footer (`map.footer`), made once with the window: what the map shows (`mw.scopeLabel`; On the Air the feeds' health, a click
/// for Sources and Filters) and what is under the pointer (`mw.hover`, how to use the map at first).
NSView *makeFooter();
/// History's Needs confirmation sets the Confirmed menu to Not confirmed; another view, or On the Air, sets it to All QSOs, but only
/// where Needs confirmation set it (`viewSetConfirmed`).
void applyViewFilters();
/// History's Quick View for a layer (its row), -1 when none.
int historyViewOf(int layer);
/// The watch list (`mapWatch`): calls, references and DXCC entities, as tokens.
std::vector<std::string> watchList();
/// What Watch watches for what is chosen: a spotted station's or a contact's call, a park's or an IOTA group's reference, a DXCC
/// entity; "" for anything else (a place with several stations).
std::string watchTokenFor(const ADIFMapHit &h);
/// Whether `token` is on the watch list ("" never is).
bool onWatchList(const std::string &token);
/// `token` put on the watch list, or taken off it; saved ("" does nothing).
void toggleWatch(const std::string &token);
/// Watches a satellite for its passes (passalerts), or stops.
void toggleSatelliteWatch(long long catalog);
/// The selected panel's Watch, as whether what is chosen is on the list.
void showWatchButton(const ADIFMapHit &h);
/// The watch list's editor, beside `anchor` (Watch List... in Spots, or the bell).
void showWatchList(NSView *anchor);
/// The header's bell: how many stations on your watch list are spotted; orange when one came since it was last opened, or when
/// the feeds have sent nothing for 15 minutes.
void fillBell();
/// The bell's menu: the watched stations spotted (each chooses its spot, On the Air), whether the feeds have gone quiet, and the watch
/// list's editor.
void fillBellMenu(NSMenu *menu);
/// Home's menu: Set Home View to This (`mapHomeView`), and Forget Home View.
void fillHomeMenu(NSMenu *menu);
/// A Quick View's own menu (right-click): one of yours can be removed.
void fillViewsMenu(NSMenu *menu);
/// The status bar's last download: when confirmations were last downloaded (the latest of the services).
void fillSynced();
/// A layer's own menu (right-click its name; the menu titled "layer:<ident>"): its boxes; Only This Layer; how strongly worked areas
/// are shaded.
void fillLayerMenu(NSMenu *menu);
/// A key while the Map has the keyboard (its window's, or the console's routing): its command from the Map's table run, or ⌘F as
/// Find on Map. True when the key is one of the Map's, even if its command can't run now (it beeps).
bool mapShortcut(NSEvent *e);
// The Map's commands (MapCommands.mm) where another menu offers them: the toolbar's More and its items' menu forms.
/// An item that runs the command `command` (map.command.<name>), titled, ticked and enabled as the menu bar's is when its menu opens
/// (and as `refreshCommandItems` says), with its own identifier `ident`.
NSMenuItem *commandItem(NSString *command, NSString *ident);
/// The command items of `menu` titled in the language chosen and ticked as the Map is now, as when the menu opens (for a harness
/// that opens no menu, and for a menu filled before it opens).
void refreshCommandItems(NSMenu *menu);
/// The workflows, as the toolbar's control names them; the one in force is ticked when the menu opens.
void fillWorkflows(NSMenu *menu);
/// The list's next (`by` 1) or previous (-1) row, the first when none is, chosen on the map as a click on it would; false when the
/// list is hidden or empty.
bool stepList(int by);
/// The spot chosen on the map sent to New QSO (its call, frequency, band, mode and reference), said in the status line.
void useSelectedSpot();
/// The opportunities among the spots (Hunting's): each one's score, reasons and place in the order.
void rankOpportunities(std::vector<ADIFMapSpot> &marks, long long now);
/// The map centred on what was chosen, at the zoom it has.
void centerChosen();
/// What is chosen on the map, kept across a change that makes its data afresh (a set-up): the thing itself, found again.
struct ChosenThing {
    ADIFMapHit hit;
    std::string key;
    double lat = 0, lon = 0;
};
/// What is chosen on the map now.
ChosenThing chosenThing();
/// The same thing chosen again, when the new data still has it.
void chooseAgain(const ChosenThing &c);
/// The controls, the look and the menus as the settings say, after a set-up set them; nothing before the Map is made.
void controlsFollow();
/// A layer's box changed (`which`: 0 Show, 1 Overlay, 2 Labels). Ticking Show turns that layer's Labels on too, and its Overlay where
/// Show is Worked.
void layerChanged(MapLayerId id, int which);
/// The QSOs of what was chosen, for the list's Selected; shown there when a click on the map chose them (`kind`), unless the list
/// shows that kind of thing already.
void showList(const std::vector<size_t> &qsos, ADIFMapHit::Kind kind = ADIFMapHit::None);
/// The list's tabs (Satellites only while its layer shows), `kind` chosen.
void listTabsFollow(int kind);
/// The Satellites list's cells in sight again, in place.
void refreshSatelliteCells();
/// Situation's line of passes, again.
void showPassesLine();
/// The list switched to `kind` (ListKind), kept (`mapListKind`) and filled.
void showListKind(int kind);
/// A Quick View chosen. On the Air: only those spots. History: the layer's worked areas among all of it, named, the other layers' worked
/// shading off; All QSOs: squares, countries and parks as at first.
void chooseQuickView(NSInteger row);
/// The list's DXCC with an entity's row in sight and marked (what is chosen on the map stays); the list shown if hidden.
void showDxccRow(int dxcc);
/// Band conditions open and in sight, while On the Air shows them.
void revealBands();
/// A pane (0 the sidebar, 1 the list, 2 the selected panel) shown or hidden by the person or by what the Map follows; it slides
/// while the Map is on screen and Reduce Motion is off.
void showPane(int pane, bool on);
/// Find's results, as a menu: each chooses its thing on the map.
void fillFindMenu(NSMenu *menu);
/// The Home view: the one you set (`mapHomeView`: lon, lat, zoom), else your station in the middle at the zoom the map has.
void goHomeView();

// Map.mm
/// Whether the system's Increase contrast (Accessibility) is on.
bool moreContrast();
/// Faint text, as faint as Increase contrast allows: the theme's fainter, else faint.
NSColor *faintInk();
/// The programs (IOTA, SOTA...) hidden on the map (`mapHiddenPrograms`); IOTA alone until you choose (callbooks fill IOTA in for
/// every island station).
std::set<std::string> hiddenPrograms();
/// The programs hidden, kept (and that you chose, `mapHiddenProgramsSet`).
void saveHidden(const std::set<std::string> &hidden);
using mapview::MapLayerSpec;  // the sidebar's layers (MapLayerTable.h)
using mapview::mapLayers;
using mapview::mapLayer;
using mapview::LayerBoxes;
using mapview::LayerCard;
using mapdisplay::spottersFallback;
using mapdisplay::kPaletteTitles;
/// The look as the settings keep it (the Night palette while Night Mode is on), for the map view.
ADIFMapLook savedLook();
/// `text` in the status bar's middle, translated where it is a fixed text (tr).
void setStatus(const std::string &text);
/// The spot feeds' state, as the status line shows it before its text: none (History), up to date, late or not answering, off.
enum class FeedState { None, Fine, Late, Off };
/// A status line with the feeds' state before it, a symbol for each in its colour; the text alone with none.
NSAttributedString *withFeedState(const std::string &text, FeedState state, NSFont *font);
/// The feeds' state in words, as VoiceOver says it before the line (nil none, or off: the line says so).
NSString *feedStateSaid(FeedState state);
/// A moment (Unix seconds) in UTC, as strftime writes it with `format`.
std::string utcAt(long long epoch, const char *format);
/// How to use the map, for the workflow in force: the Selected card and the status bar with nothing under the pointer or chosen.
std::string idleStatus();
/// The DXCC entity of a call: `dxcc` when it is known (above 0), else the country file's; 0 when unknown.
int entityOf(int dxcc, const std::string &call);
/// A flag and a space before a DXCC entity's name or a call, when Map Display shows flags.
std::string flagged(int dxcc, const std::string &text);
/// The zoom between the floating controls' buttons, as the map has it.
void updateZoomLabel();
/// The map's projection (`mapProjection`); the globe centred on home, else on the log's squares.
void applyProjection();
/// The look as saved given to the map view, and what follows it: the floating controls' light or dark, the hidden programs, the list,
/// propagation, the contact in hand and the styles' bar.
void applyLook();
/// The look's settings shown again in the Map's sidebar; Settings' Map Display page follows (ADIFMapLookShownNotification).
void fillLook();
/// The Other programs list: the common programs, then any other SIG in the log, each with its count.
void fillPrograms();
/// Other programs' box: off hides them all; on brings back those shown before.
void otherProgramsChanged();
/// Your DXCC entity, whose stations Only DX leaves out: the one whose land holds home, else your callsign's; 0 when neither says.
int homeEntity();
/// Only DX: your own country's stations left out of the spots (`mapSpotsDxOnly`; on at first in Chasing).
bool dxOnly();
/// The entity Only DX leaves out: yours, while it is on and you haven't named the stations (Show who hears, or Stations spotted:
/// those show whatever their country); 0 none.
int dxOnlyEntity();
/// The Mode filter's choices: the common modes, then the log's and the spots', each once whatever its case; the one chosen kept.
void fillModeChoices();
/// The log read again into the map: the filters' choices, the data (`mw.data`, `mw.dxcc`, `mw.issues`), home, the look, the title,
/// the status bar, the list, Situation, the Quick Views and the spots. Nothing while the Map isn't made.
void refresh();
/// The caret on a QSO's record in the log (`qi` an index into `mw.data.qsos`); while another log is active, the status line says so.
void goToQso(size_t qi);
/// The caret on a problem in the list's Issues, in the log; while another log is active, the status line says so.
void goToIssue(size_t i);

// ContactInHand.mm
/// The contact in New QSO marked on the map where it is by what is known now, or not (logged, none, New QSO closed, the layer off).
/// Nothing while the Map is closed. On opening the Map, and when what says where it is, or the layer, changed.
void showInHand();
/// The map moved, at its zoom, so that the contact in hand shows, once it has settled and its marker is out of view; each place once, so
/// that a map the operator moved away isn't pulled back. On opening the Map, and as the contact settles (currentqso::settle).
void bringInHandIn();
/// What the marker follows, observed for the plugin's life: once, with the window.
void observeInHand();

// SelectedPanel.mm
/// "1,234 km" (or miles, as the list measures) from your station to a place; "" without a home.
std::string homeDistance(double lat, double lon);
/// The selected panel's badge, the line under the name, the facts, and for a spot the reasons to work it.
void showChosenFacts(const ADIFMapHit &h);
/// The Selected card for what is under the pointer, or chosen, or nothing: its description (`text`), and for a station its entity's
/// band slots.
void showContact(const ADIFMapHit &h, const std::string &text);
/// What a hit is, in a line for the status bar: its name, its QSOs and whether confirmed, how far from home; "" for nothing.
std::string describe(const ADIFMapHit &h);
/// The information box for a spot or spotter: everything known about the station, as rows.
std::vector<ADIFInfoRow> spotInfo(const ADIFMapHit &h);
/// A spot's, on the map or not.
std::vector<ADIFInfoRow> spotInfo(const ADIFMapSpot &spot);
/// The newest spot of a station the feeds have, whatever the hunt and the Map's filters leave out (only its age counts), placed and read
/// against the log; `closely`: one that says where the station is, not its country's place. Its spotters aren't filled in.
std::optional<ADIFMapSpot> newestSpotOf(const std::string &call, bool closely);
/// Something chosen on the map (`h`; None when nothing is): its QSOs to the list, the selected panel's facts, description and
/// actions, and Band conditions.
void selected(const ADIFMapHit &h);
/// Situation: the log as the map shows it; today's QSOs; the spots you most want now (a link each); the busiest bands; the sun at
/// your station.
void showSituation();
/// The selected panel (`map.selected`), made once with the window: its cards (Selected, Situation, Awards) and their parts, in a
/// column the user can rearrange, scrolling. Returns `mw.selectedPanel`.
NSView *makeSelectedPanel();

// Propagation.mm
/// "SFI 101 · K 2- · A 11", or "" before any.
std::string solarSummary();
/// The header's space weather: the indices, coloured by the NOAA geomagnetic storm scale; or the offer to turn it on.
void fillSolarTile();
/// Space weather's popover, beside its tile (or where anchorFor says), made again with what is known now.
void showSolarPopover();
/// What propagation wants while the Map is open: space weather (the tile's switch, the Aurora layer) and the beacons' timer.
void updatePropagation();

// MapSatellites.mm
/// The satellites placed each second while the Map is open and their layer is on; else stopped.
void updateSatellites();
/// No satellites on the map, and their data no longer asked for.
void stopSatellites();
/// What the satellites follow besides the look: their data arriving.
void observeSatellites();
/// The boxes under Satellites in the Layers card (Tracks, Coverage areas), made once.
NSView *satelliteBoxes();
/// Those boxes as the settings have them, there while the layer is on.
void satelliteBoxesFollow();
/// The chosen satellite's facts again, when one is chosen.
void satelliteFactsChanged();
/// The satellite chosen on the map, by its catalog number (-1: none), and one chosen again after the log was read again.
long long chosenSatellite();
void chooseSatellite(long long catalog);
/// A satellite found by name: its layer on, a filter that leaves it out cleared, chosen, the map moved to where it is.
void showSatellite(long long catalog);

// SatellitePasses.mm
/// The filter bar's satellite as this workflow uses it ("" all; mapFilterSatellite), and as it reads.
std::string satelliteFilter();
std::string satelliteFilterName();
/// Whether the filter keeps a satellite, `elevation` degrees up now from your station (`home`: there is one).
bool satellitePasses(const satellites::Satellite &s, double elevation, bool home);
/// The filter bar's satellite menus made afresh; a choice made in one.
void fillSatellitePopup();
void satelliteFilterChosen();
void satelliteStateChosen();
/// Whether the filter bar's state keeps a satellite (mapFilterSatelliteState); how that filter reads, "" at first.
bool satelliteStatePasses(const satellites::Satellite &s);
std::string satelliteStateFilterName();
/// The passes not known yet, or ended, worked out in the background; the list and the facts follow.
void workOutPasses();
/// A satellite's passes over your station in the next 24 hours; null while they are not known.
const std::vector<adif::sat::Pass> *passesOf(long long catalog);
/// A satellite's data by its catalog number, or null.
const satellites::Satellite *satelliteOf(long long catalog);
/// The list's cells: "up, sets 14:41", "down"; a pass's rise ("now" once up).
std::string satelliteNow(long long catalog);
std::string passClock(const adif::sat::Pass &pass);
/// The selected panel's facts for a satellite (symbol, label, value): its passes, frequencies, its elements' age; its transmitters below.
void satelliteFacts(long long catalog, std::vector<std::array<std::string, 3>> &facts, std::string &details);
/// The satellite in hand (the one chosen, else the one the filter names On the Air) followed: the legend's section for it, and the
/// name Operating Aids go by (satellites::inHand).
void satelliteInHand();
/// The legend's six elements shown or hidden.
void toggleSatelliteElements();
/// Use in New QSO for the satellite chosen: New QSO's satellite fields filled.
void useSelectedSatellite();
/// Show Its Passes and Follow, there for a satellite; another thing chosen ends Follow.
void showSatelliteButtons(const ADIFMapHit &h);
/// Whether Show Its Passes marks the passes of a satellite on the map: until another thing is chosen.
bool passesMarked(long long catalog);
/// Situation's line of the next passes of the satellites shown; "" with the layer off or no grid.
std::string nextPassesLine();
/// The watched satellites' passes: their notifications made afresh; those rising within the hour or up now, for the bell.
void schedulePassAlerts();
std::vector<passalerts::Pass> passesSoon();
/// Show Its Passes: the chosen satellite's passes, beside the button.
void showPassesPopover();
/// Follow the chosen satellite, or stop; and each second, the map moved after it.
void followChosen(bool on);
void followStep();

// MapControls.mm
/// A 12-point swatch of `color` for a menu item: a square, or a diamond (a program's).
NSImage *swatch(NSColor *color, bool diamond);
/// An item added to `menu`, titled `title` translated, ticked when `on`, running `action` (dimmed with none).
NSMenuItem *menuItem(NSMenu *menu, NSString *title, bool on, void (^action)(void));
/// A line of views, 8 points apart, for a part to place.
NSStackView *controlLine(NSArray<NSView *> *views);
/// Views one under another, each at its own width, `spacing` apart.
NSStackView *controlRows(NSArray<NSView *> *views, CGFloat spacing);
/// The button's symbol instead of its title, which stays for VoiceOver (and the tests); its title shows if the symbol is missing.
void iconOnly(NSButton *b, NSString *symbol);
// UI/Controls.h's buttons and pull-downs, by the names the Map's parts call them
using ui::smallButton;
using ui::pullDown;

// MapFloatingControls.mm
/// The map's area (`map.host`): the map view, made before it, with the floating controls on it (`map.nav`: zoom in, the zoom,
/// zoom out, Home and its menu, Fit Log, World), made once with the window after the list (whose rows' delegate fills Home's
/// menu). Sets the view's clear insets, the room the controls take.
NSView *makeFloatingControls();

// MapHeader.mm
/// The header's two rows, as its parts make them: the frame's row (`map.frame.bar`, MapToolbar.mm's: the toolbar's controls while
/// the Map is in a console frame; empty in its own window) and the filter bar under it (`map.toolbar`).
struct MapHeader {
    NSView *bar = nil, *toolbar = nil;  ///< the frame's row; the filter bar
};
/// The toolbar's controls (the workflows, the styles and their menu, the panes' buttons, space weather, the bell, Find) and the
/// filter bar, made once with the window, after the list (whose rows' delegate fills their menus) and the map view (the bell reads
/// its look); the filter bar not yet in the window: placeHeader puts it there, under the frame's row.
MapHeader makeHeader();
/// The frame's row and the filter bar at the top of the window's root view, a rule under; returns the anchor the panes hang from.
NSLayoutYAxisAnchor *placeHeader(NSView *root, const MapHeader &header);

// MapToolbar.mm
/// The Map's root view, which tells the toolbar when it moves (into its own window, or a console frame).
NSView *makeRootView(NSRect frame);
/// The filter bar's place under the toolbar, or under the frame's row (placeHeader's): shown while mapFilterBar is on.
NSView *filterSlot(NSView *filters);
/// The frame row's Filters button says how many filters are on (`on`), and which (`which`, Clear's tooltip), while the bar is hidden.
void showFilterCount(size_t on, NSString *which);
/// Whether the filter bar shows (mapFilterBar); and shown or hidden, wherever the Map is (Show Filter Bar, the row's Filters).
bool filterBarShown();
void showFilterBar(bool on);
/// The frame's row (`map.frame.bar`), empty until the Map is in a frame, made once after the header's controls; and the corner of
/// `root` where a popover shows whose control is out of sight.
NSView *makeFrameBar(NSView *root);
/// The toolbar's controls where the Map is now: its own window's NSToolbar, the one window's in the World Map view, or the frame's row. On
/// each move, and once made.
void placeToolbar();
/// The NSToolbar the controls are in: its own window's, or the one window's in the World Map view; nil in a frame, whose row has them.
NSToolbar *toolbarNow();
/// The Map's title (Map.mm): "Interactive Map" with the log as its own window's subtitle; in a console frame, "Interactive Map —
/// {log}". On each refresh and each move.
void showTitle();
/// Find (Command-F): the search item of the toolbar the controls are in (it may show as a button); else the search field where it
/// is in sight (the frame's row); else the field in a popover.
void beginFind();
/// Where a popover for `control` shows: the control, while it is in sight; else, in a frame, the row's More (its control let go
/// there); else the top trailing corner of the Map's content (its control in the toolbar's overflow menu or More).
NSView *anchorFor(NSView *control);
/// One of the controls that choose which QSOs show changed: the toolbar's band, mode, dates or confirmation, or the sidebar's
/// QSO markers (`c`); saves the markers' box, opens Custom Range for its item, ends Needs confirmation's hold on the Confirmed menu
/// when the person changes it, and draws the map again.
void qsoFilterChanged(NSControl *c);
/// The Mode in force: On the Air's the hunt's (one switch with the Spots panel's and the Operating and Activation views' Mode);
/// Log History's its own. -1 every mode, else adif::modeGroup's (0 CW, 1 phone, 2 data).
int modeGroupNow();
/// The toolbar's Mode, Offline and Night as they are now (the workflow's Mode, the settings' switches).
void followModeAndSwitches();
/// Offline Mode turned on or off: the toolbar's Offline follows; on while On the Air, the Map goes to Log History and says so; off,
/// back to On the Air if Offline took it from there (a workflow chosen meanwhile stays).
void offlineChanged();

// MapViews.mm
/// The Map Views menu: the ready-made views (DX, POTA, Satellites…), the one the map shows ticked, then your own Quick Views of the
/// workflow. Choosing one sets the layers, the sun's shading and, On the Air, the hunt's ticks.
void fillMapViewsMenu(NSMenu *menu);

// MapDisplayMenu.mm
/// The display's submenus, each filled as it opens (the Interactive Map menu's) or once (the map's right-click): the layers ticked as
/// the sidebar's boxes are, their labels, the sun and propagation, the projection. Choosing one acts as its box or pop-up does.
void fillLayersMenu(NSMenu *menu);
void fillLabelsMenu(NSMenu *menu);
void fillSunMenu(NSMenu *menu);
void fillProjectionMenu(NSMenu *menu);
/// The toolbar's display items, offered in Customize Toolbar and in no toolbar at first: the control of `ident` (map.display.*:
/// Projection, Labels, Layers and Region pull-downs; Legend and Heat Map toggles), made once; nil for another identifier.
NSView *displayControl(NSString *ident);
/// A display item's form in the toolbar's overflow menu and the frame row's More: its submenu, or its toggle ticked while on.
NSMenuItem *displayForm(NSString *ident);
/// The Legend and Heat Map toggles lit as the map is (fillLook's).
void followDisplayItems();
/// The legend hidden, or back where it was before (mapLegend): the toolbar's Legend, the Layers card's and the right-click's.
void toggleLegend();
/// The map's right-click at `hit`: on a marker none; elsewhere the layers, Labels, Sun and Propagation, Projection and Region, Show or
/// Hide Filter Bar, and Map Display….
NSMenu *displayMenu(const ADIFMapHit &hit);

// MapSidebar.mm (its region table)
/// Region: the whole world, then each continent, as the sidebar's Region pull-down zooms to them.
void fillRegionMenu(NSMenu *menu);

// MapExport.mm
/// Export PNG: the map as it is when chosen (legend included, at twice the screen's size), saved where the save panel says; the
/// outcome in the status line.
void exportPng();
/// Copy Map: the picture Export PNG saves, on the clipboard as PNG and TIFF; the outcome in the status line.
void copyMap();

// MapPanes.mm
/// Focus Map: the map alone (the sidebar, the list and the selected panel hidden); again, the panes it hid come back.
void focusMap();
/// The panes' names in the console's arrangement: "sidebar", "list", "selected" (stored with a layout: never renamed).
extern const char *const kPaneNames[3];
/// Whether the console's arrangement wants a pane shown (one of your layouts, console::paneShown).
bool paneWanted(int pane);
/// Whether a pane is shown or sliding open (not hidden, nor sliding shut): what a layout's panes are compared with.
bool paneShowing(int pane);
/// The list hidden while the Log Table shows the same records beside the Map (map::setListSuppressed).
extern bool gListSuppressed;
/// A pane at the size it was left, else its first size; the sidebar's and the selected panel's together, so that neither squeezes
/// the other; a hidden one as it is.
void restorePane(int pane);
/// A sub-card of the Layers card open or closed (its header's chevron); remembered (`mapLayerGroupsClosed`).
void setLayerGroupOpen(NSString *name, bool open);
/// The panes, made once with the window from its parts: the sidebar, the map's area over the list, the selected panel, as the
/// items of two split view controllers (their split views `map.body.split`, `map.middle.split`), the body's a child of the Map's
/// content view controller; `leastSidebar` the sidebar's least width. Each divider's move is kept once they are restored. Returns
/// the body's view, not yet in the window.
NSView *makePanes(NSView *sidebar, NSView *mapArea, NSView *list, NSView *selected, CGFloat leastSidebar);
/// The least size the panes need with every pane shown: the sidebar's least, the map's 420 and the selected panel's 240 wide, with
/// the dividers; the map's 240 and the list's 110 high.
NSSize panesLeastSize();
/// The panes' width at the sizes they are kept at, every pane shown, the map at its least: the Map's least width in a console frame.
CGFloat panesKeptWidth();
/// In a console frame, the Map's root held as wide as panesKeptWidth (MapToolbar.mm); none in its own window.
void fitFrameLeast();
/// A card of the sidebar or the selected panel (`map.group.<name>`, its header `map.section.<name>`), open or closed as the
/// user left it (setSectionOpen keeps it), and in `mw.sectionCards` by its name.
ADIFCard *sectionCard(NSString *name, NSString *title, NSString *symbol, NSView *body);
/// A column of cards the user can rearrange, in the order kept under `kept` (the cards' names, comma-separated; nothing while it
/// is the order they came in); the cards keep the column's width less its margins.
ADIFCardColumn *cardColumn(NSArray<NSView *> *cards, const settings::Text *kept);
/// `content` in a pane that scrolls, from its top, in the sidebar's material (`sidebar`) or the content's; identified `ident`.
NSView *scrollingPane(NSView *content, NSString *ident, BOOL sidebar);

// MapSidebar.mm
/// The sidebar (`map.sidebar`), made once with the window after the list (whose rows' delegate fills the layers' and the Quick
/// Views' menus): its cards (Quick Views, Spots, Layers, Map) in a column the user can rearrange, scrolling. Returns
/// `mw.sidebar`; `leastWidth` is as wide as its layers' cards and menus need, in the language shown.
NSView *makeSidebar(CGFloat *leastWidth);

// PlaceFilters.mm
/// The places the Filters keep, as saved: continents, DXCC (names or numbers), zones, states, counties, regions and POTA locations,
/// the distance from your station, and which records.
adif::MapFilter savedPlaceFilter();
/// The filters' counts where they show: More Filters (n), Clear (n) and its tooltip, the frame row's Filters (n), the continent popup
/// and the filters' tags.
void updateFilterButton();
/// A token field's tokens, as text (empty ones left out).
std::vector<std::string> tokens(NSTokenField *t);
/// More Filters' controls as the places are saved.
void fillPlaceControls();
/// More Filters: a popover of places to keep. Changes apply as they're made.
void showMoreFilters();
/// The dates menu's Custom Range: a popover of two days.
void showDateRange();

// SpotsSection.mm
/// The filter bar's spot ages: "Last 1 minute" to "Last 24 hours", as the spots' age choices (`mapSpotsAgeAt`).
extern const char *const kSpotAgeBarTitles[10];
/// The spot sources, in the order of their boxes and the filter bar's source menu: Spothole, the DX cluster, PSKReporter, ClubsOTA,
/// WSJT-X.
extern const adif::SpotSource kSpotSources[5];
/// How many there are.
extern const size_t kSpotSourceCount;
/// Sources and Filters' popover's controls as the feeds and the filters are (nothing until it is made).
void fillSpotsPopover();
/// The sources whose spots show: those turned on in Settings and ticked (mapSpotsHidden); none ticked, or every one, means all
/// (an empty set). WSJT-X counts as turned on: its decodes are there only while Sync Activity listens.
std::set<adif::SpotSource> shownSources();
/// Shows or hides one source's spots (kSpotSources[i]); every control naming the sources follows, and the spots refresh.
void setSourceShown(size_t i, bool shown);
/// A row of boxes, one per source (kSpotSources), made into `checks` and identified `prefix.N`: each calls setSourceShown.
NSStackView *sourceBoxes(NSButton *__strong *checks, NSString *prefix);
/// Those boxes as the sources are: each enabled while turned on, ticked while it shows.
void fillSourceBoxes(NSButton *__strong *checks);
/// The spots to mark: the feeds' list through the filters, one per station and band, where each is.
void refreshSpots();
/// Sources and Filters: the spots' own filters, in a popover (made when first shown).
void showSpotsPopover();
/// A Labels box works while its layer shows (outlined, or its worked areas); off, it is faded, so that it doesn't look like a box
/// merely unticked.
void labelsFollow();

// ParkFilter.mm
/// The places chosen for the park filter (`mapParkPlaces`: unset, your station's location; "*" everywhere; else the locations) and
/// their US counties (`mapParkCounties`).
adif::ParkPlaces parkPlaces();
/// The places in short: "US-IL", "US-IL, US-WI", "4 locations", with "2 counties"; "everywhere".
std::string parkPlacesName(const adif::ParkPlaces &places);
/// The park filter applied: the map, its button, the list.
void applyParkPlaces();
/// The park filter's popover (POTA parks in), beside its button.
void showParkPlaces();

// Opportunities.mm
/// How good a chance a spot is, by the workflow's goal (the lower the better): Chasing's order (adif_chase.h); in POTA your watch
/// list, the parks you haven't hunted, then the other activators, then the rest. Your own signal last.
int opportunity(const ADIFMapSpot &ms);
/// Next Opportunity (`step` 1) or the one before (-1), from the spot chosen: chosen and centred on the map, said by VoiceOver;
/// false, with a beep, when there is none. Posts ADIFOpportunitiesChangedNotification.
bool stepOpportunity(int step);
/// A QSO logged with a station spotted, in the Chasing style: the next opportunity chosen, half a second later, once the log has it.
void advanceAfterLog(const std::string &call);
/// What Operating Aids say in the Chasing style for New QSO's call: its opportunity, a frequency or mode the spot disagrees with,
/// and what Next would choose.
std::vector<opportunities::ChaseLine> chaseLinesFor(const std::string &call, const std::string &freqMHz, const std::string &mode);

// MapList.mm
/// A sort the list offers for a kind: its title (English, for tr), the column it sorts by, and whether ascending.
struct SortChoice {
    const char *title, *id;  ///< its title; the column's identifier
    bool ascending;          ///< the sort's direction
};
/// A DXCC entity's name, from the country data.
std::string entityName(int dxcc, const std::string &call);
/// The list's bars in the room the list has: narrow, the page size goes first, then Columns, "Nearest to:", the distance; above,
/// Sort.
void fitListBars();
/// The list again, for the kind chosen: its rows, sorted, the page shown, the title, the pager.
void fillViewList();
/// The list filled again a sixth of a second after the view changed; while a gesture is under way, once it ends.
void queueViewList();
/// What was chosen on the map, chosen in the list too (its first row on the page; none else).
void showListRow(const ADIFMapHit &h);
/// The list under the map (`map.list`), made once with the window: what it lists, its title, search and sort across its top;
/// the table; under it the pages, where it measures from, the units, the distance, the hint, how many a page and the columns.
/// Returns `mw.listPanel`. Its rows' delegate (`mw.listRows`) fills every menu of the window as it opens: a part that makes a
/// menu sets it as the menu's delegate, so the list is made first.
NSView *makeList();

// Workflows.mm
/// What each workflow keeps for itself, the keys in the order declared (adif_settings.h, kKeptByWorkflow): a saved view writes its
/// values in this order.
std::vector<std::string> workflowKeys();
/// The filter bar's menus for a workflow (`wf`): History's dates and confirmation, On the Air's spot age, sources, DXCC and program.
void workflowBars(int wf);
/// The controls as the settings say (after a workflow or a Quick View set them), then the map and the spots again. Nothing before
/// the Map is made.
void syncControls();
/// An earlier version's DX Chase and POTA read into On the Air: the one in force On the Air on its Quick View, and the values of each
/// a Quick View of yours named for it; your Quick Views saved in them, and a style's values that chose them, On the Air's. Safe at
/// each start: it leaves nothing to do again.
void mergeOldWorkflows();

// Setups.mm
/// The Map's set-ups: the World Map view's, and the Operating view's (the styles').
enum class Setup { WorldMap, Operating };
/// The set-up the Map's keys hold now (`mapSetupInForce`).
Setup setupInForce();
/// The Operating set-up's value of a key a workflow or a style keeps, in force or kept apart.
std::string operatingValue(const std::string &key);
/// A workflow's own value of a key, as the set-up in force keeps it ("" none).
std::string keptForWorkflow(int wf, const std::string &key);
/// A workflow's own value of a key kept for the set-up in force.
void keepForWorkflow(int wf, const std::string &key, const std::string &value);
/// Whether the set-up in force has kept a workflow's own values.
bool workflowKept(int wf);
/// The set-up in force has kept a workflow's own values.
void markWorkflowKept(int wf);
/// The Map in a set-up: the one in force kept apart, the other's values back, the controls and the map following.
void useSetup(Setup to);
/// The set-up for where the Map is: the World Map view's there, the Operating view's there; in a window of its own, the one in force
/// (the view's it left).
void followView();

// QuickViews.mm
/// One of History's Quick Views: the whole log, or one layer (what you worked on it, among all of it).
struct HistoryView {
    const char *title;  ///< its name (English, for tr)
    NSString *symbol;   ///< its SF Symbol
    int layer;  ///< -1 the whole log, -2 the contacts at their places, -3 the QSOs not confirmed
    const char *tip;    ///< its tooltip (English, for tr)
};
/// History's Quick Views, in their order.
extern const HistoryView kHistoryViews[11];
/// The row mapQuickView gives On the Air's first view of your own. Its nine Quick Views went with the hunt (bv-14), and the rows kept
/// still count them, so a kept row keeps its meaning; a row before this one is none of yours: the hunt alone.
extern const int kOnAirFirstOwn;
/// What a view saved before the hunt asks of it: its lens, one of On the Air's nine Quick Views (All spots, Needed on its band, New
/// DXCC, New band, New mode, New POTA parks, POTA activators, My watch list, Worked before), as ticks and Needed.
adif::hunt::Hunt huntOfLens(int lens);
/// On the Air's hunt (the Quick Views card's ticks and Needed) as the hunt is, the card named for it; History's card named Quick Views.
void fillHunt();
/// The hunt changed (ADIFHuntChangedNotification): the ticks shown, the band chosen, a view of yours let go of, the spots again.
void huntChanged();
/// Your own Quick Views of this workflow, an item each (map.menu.view.own), into `menu` after a separator; nothing when there are none.
void addOwnViews(NSMenu *menu);
/// Save View...: a popover for a name for the view as it is, beside `anchor`.
void showSaveView(NSView *anchor);
/// Your Quick Views as kept (`mapUserViews`): each its name, workflow (wf), lens, values and the filter bar's choices.
NSArray<NSDictionary *> *userViews();
/// Your Quick Views kept.
void saveUserViews(NSArray *views);

// WatchList.mm
/// A spotted station chosen on the map, On the Air (My watch list, when the Quick View hides it).
void chooseSpot(const std::string &call, const std::string &band);

// Search.mm
/// Return in Find: one thing found, it is chosen; more, a menu of them.
void findTyped();

}  // namespace map
