// The Interactive Map's parts (Panels/Map): the window's state and what the parts share. Not for outside the Map.
#pragma once

#import "Panels/Map/Map.h"
#import "Foundation/PluginHost.h"
#import "Services/MapDisplay.h"
#import "Services/Lookup.h"
#import "Panels/Map/MapView.h"
#import "Panels/Map/MapLayerTable.h"
#import "Windowing/Panels.h"
#import "Windowing/Console.h"
#import "Windowing/PanelHost.h"
#import "UI/Cards.h"
#import "UI/Controls.h"
#include "adif_styles.h"

#include <map>
#include <optional>
#include <set>
#include <string>
#include <vector>

// The list beside the map (the QSOs chosen; the contacts, parks or spots in view): a row each,
// what it is on the map, where, its colour; its texts come from `text`, by column. A click
// chooses it on the map, a double-click opens it (zooms to it, or goes to the QSO).
struct ADIFViewRow {
    ADIFMapHit hit;                 // what choosing it chooses on the map (None: nothing)
    size_t item = 0;                // into the list's data: a QSO, a park, a spot
    double lat = 0, lon = 0;        // where it is
    double km = -1, bearing = 0;    // from where the list measures; km < 0: not placed
    double span = 0.03;             // how far round it a double-click shows (degrees)
    NSColor *color = nil;
    bool tree = false;              // its mark POTA's tree (a POTA activator's spot), else a dot
    bool rough = false;             // placed at its country's centre: its distance only roughly
};

@interface ADIFViewList : NSObject <NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate>
@property(nonatomic) std::vector<ADIFViewRow> rows;  // the page shown
@property(nonatomic) std::map<std::string, int> styles;  // a column's: 0 text, 1 digits, 2 digits on the right
@property(nonatomic) BOOL quiet;     // the map chose the row: don't tell it back
@property(nonatomic) BOOL building;  // the columns are being set: their moves and sizes aren't the user's
@property(nonatomic, copy) NSString * (^text)(const ADIFViewRow &row, const std::string &column);
@property(nonatomic, copy) void (^onChoose)(const ADIFViewRow &row);
@property(nonatomic, copy) void (^onOpen)(const ADIFViewRow &row);
@property(nonatomic, copy) void (^onSort)(void);
@property(nonatomic, copy) void (^onColumnsChanged)(void);
@property(nonatomic, copy) void (^fillMenu)(NSMenu *menu);  // the header's menu: which columns show
@end

/// The floating controls' view on the map (`map.nav`: the zoom buttons, Home, Fit Log, World): translucent and rounded, with a
/// hairline edge, light or dark as the map is so that its controls read against it. Clicks, scrolls and pinches on it stay on
/// it, off the map.
@interface ADIFFloatingControlsView : NSView
@end

// The Quick Views at the top of the Map's sidebar: a row each (a symbol, its name, how many of
// it there are), one chosen at a time.
struct ADIFQuickRow {
    std::string title, count, tip;
    NSString *symbol = nil;
    unsigned colour = 0;  // 0: the secondary label colour
};

@interface ADIFQuickViews : NSObject <NSTableViewDataSource, NSTableViewDelegate>
@property(nonatomic) std::vector<ADIFQuickRow> rows;
@property(nonatomic, copy) void (^onChoose)(NSInteger row);
@property(nonatomic) BOOL filling;  // the rows are being set: a selection then is not a choice
@end

// Completions for a token field: the candidates that start with what was typed, then those that
// contain it.
@interface ADIFTokenCompleter : NSObject <NSTokenFieldDelegate>
@property(nonatomic, copy) NSArray<NSString *> *candidates;
@end

namespace map {

// The Map's least width: its own window's content (MapWindow.mm), and in a console frame its root view's, the frame scrolling
// rather than squeezing the panes (the sidebar and the selected panel at their widths, the map between them 420 at least).
constexpr CGFloat kLeastWidth = 1100;

// What the list under the map lists.
enum ListKind { kListSelected, kListContacts, kListParks, kListSpots, kListRecent, kListIssues, kListDxcc };
const int kListKinds = 7;
static_assert(kListKinds - 1 == settings::mapListKind.spec.high, "mapListKind's range (adif_settings.h)");

// A problem Check Log finds in one of the QSOs the map shows (the list's Issues).
struct ADIFIssue {
    size_t qso = 0;     // into MapData::qsos
    bool error = true;  // else a warning
    std::string field, message;
    size_t start = 0;   // where it is in the log (bytes)
};

// A station on your watch list, spotted (the bell lists them).
struct ADIFWatchedSpot {
    std::string call, band, khz, mode, what;  // what: on the list for (adif::watchedFor)
    long long epoch = 0;
};

struct MapWindowState {
    // Its content's host, which shows, hides and asks; set as the window is made, so none until the Map is made. Its window (the
    // host's, windowing::makeHost's) shows only while the console doesn't hold its content.
    ADIFPanelHost *host = nil;
    ADIFMapView *view = nil;
    NSButton *show[kLayerCount] = {}, *overlay[kLayerCount] = {}, *labels[kLayerCount] = {};  // the layers' boxes (no Show for cities)
    NSButton *contacts = nil, *lines = nil, *mine = nil;
    NSPopUpButton *programs = nil, *projection = nil, *colorBy = nil;
    NSPopUpButton *band = nil, *mode = nil, *dates = nil, *confirmed = nil;
    NSTextField *status = nil, *zoomLabel = nil;
    NSTextField *situation = nil;  // the status bar's right side: the log and the spots, for the operator
    NSTextField *slots = nil;      // the contact's DXCC entity's band slots, under its description
    NSTextField *contactTitle = nil;  // what the contact panel is about, in bold, over its description
    NSTextField *today = nil, *air = nil, *wantedLabel = nil;
    NSStackView *wanted = nil;     // the spots most wanted, as links
    NSView *statHost = nil;        // the log at a glance (a table made afresh each time): a row a layer, worked and confirmed
    ADIFMapHit chosenHit;          // what was clicked last (the contact panel shows it when the pointer is on nothing)
    NSSplitView *bodySplit = nil, *middleSplit = nil;  // sidebar | map and list | selected; the map over the list (their controllers')
    bool splitsRestored = false;
    // The workflows (History: the log; Live: the spots), the sidebar with its Quick Views and
    // sections, the selected panel, the zoom buttons on the map, and the footer.
    NSSegmentedControl *workflow = nil;
    NSSegmentedControl *operatingStyleBar = nil;  // the toolbar's styles: Social, Chasing, Contest, Portable (operatingStyle)
    NSPopUpButton *operatingStyleMenu = nil;      // beside them: No Style, Reset, Restore Previous Layout, What Changed
    NSView *sidebar = nil, *selectedPanel = nil, *nav = nil, *spotsSection = nil;
    NSButton *paneToggle[3] = {};  // the sidebar, the list, the selected panel
    bool focusRestore[3] = {};      // the panes Focus Map hid, to show again
    NSMutableDictionary<NSString *, ADIFCard *> *sectionCards = nil;
    // The Layers section's groups (areas, programs, places, contacts, sun), each closed on its
    // own: its grid rows or views, and its triangle.
    NSMutableDictionary<NSString *, ADIFCard *> *layerGroupCards = nil;  // the Layers sub-cards
    NSButton *otherBox = nil;              // Other programs' row: any of them shown
    NSSegmentedControl *paletteBar = nil;  // the Map section's palettes, one click each
    NSTableView *quickTable = nil;
    ADIFQuickViews *quickRows = nil;
    NSLayoutConstraint *quickHeight = nil;
    NSMenu *viewsMenu = nil;          // a Quick View's own (right-click): remove one of yours
    NSPopover *saveViewPopover = nil;  // Save View...: its name
    NSTextField *saveViewName = nil;
    NSTextField *hover = nil, *summaryLabel = nil;
    NSTextField *scopeLabel = nil;  // the status bar's: what the map shows; in Live a dot of the feeds' health, clicked their state
    NSPopUpButton *continentPopup = nil;  // the toolbar's continent (one of More Filters' continents)
    NSPopUpButton *spotAgeBar = nil, *spotSourceBar = nil;  // Live's: how new the spots, from which source (as Sources and Filters)
    NSPopUpButton *dxccBar = nil, *potaBar = nil;          // Live's: which DXCC needs (the Quick View), which program
    NSButton *synced = nil;                                 // the header's last confirmations download, a click opens Uploads & Confirmations
    NSStackView *chips = nil;             // the filters on that the toolbar doesn't show, each a tag that removes it
    NSButton *centerButton = nil;
    NSButton *greyLineBox = nil, *dayNightBox = nil;  // the sidebar's Sun boxes (Map Display has them too)
    NSButton *auroraBox = nil, *beaconsBox = nil, *heatBox = nil;  // the sidebar's propagation layers
    NSButton *terrainBox = nil;                                     // Base map: terrain, and how strong
    NSPopUpButton *terrainStrength = nil;
    NSButton *solarTile = nil;     // the header's space weather (NOAA SWPC)
    NSPopover *solarPopover = nil;
    NSTimer *beaconTimer = nil;    // redraws as the beacons take turns
    // The selected panel's parts: what kind of thing it is, a line under its name, its facts, and
    // for a spot why it's worth working.
    NSTextField *chosenBadge = nil, *chosenSubtitle = nil;
    NSGridView *chosenFacts = nil;
    NSButton *viewQso = nil;         // the one QSO chosen, in the log
    NSView *actions = nil;           // Center, View QSO, Watch: laid out again as they show and hide
    NSView *recentHost = nil;        // Live's newest spots, a row each (made afresh)
    NSView *recentSection = nil;     // their caption and View all spots
    NSView *bandHost = nil, *bandSection = nil;  // Band conditions (Live): a table a band (made afresh), its line, its caption
    NSTextField *bandCaption = nil;               // its heading, which says it shows every band while the band filter is on
    NSView *awardsHost = nil, *awardsSection = nil;  // Awards (History): a row an award, made afresh
    NSTextField *bandLine = nil;
    NSView *whyBox = nil;
    NSStackView *whyList = nil;
    NSView *detailsSection = nil;  // a spot's Details: who heard it, your QSOs with it, its references, its entity
    NSTextField *detailsText = nil;
    NSView *bandBody = nil;  // Band conditions' body, opened by a reason's arrow
    int markedDxcc = 0;      // the entity a reason's arrow marked in the list's DXCC (what is chosen on the map stays)
    ADIFMapHit markedFor;    // while this stays chosen
    int spotLens = 0;          // Live's Quick View: which of the spots show
    size_t lensCounts[9] = {};  // how many stations each of Live's views has (kLiveViews)
    bool applyingView = false;  // a Quick View is setting the layers: not a change of the user's own
    bool viewSetConfirmed = false;  // History's Needs confirmation set the Confirmed menu (and puts it back)
    // The watch list: the selected panel's Watch, its editor (the Spots section), and the header's
    // bell, with the watched stations spotted (those not seen since it was last opened tint it).
    NSButton *watchButton = nil, *watchEdit = nil, *bell = nil;
    NSButton *nextButton = nil;  // the selected panel's Next Opportunity
    size_t opportunities = 0;    // the spots ranked as opportunities (Chasing)
    NSMenu *bellMenu = nil;
    NSMenu *homeMenu = nil;  // the Home button's own: set or forget the Home view
    NSSearchField *findField = nil;  // the header's search: a call, grid square, DXCC entity or park, found on the map
    NSMenu *findMenu = nil;          // what it found, when more than one
    std::vector<ADIFWatchedSpot> watchedSpots;  // newest first, whichever Quick View is chosen
    std::set<std::string> bellSeen;             // "call|band" of those listed when the bell was last opened
    long long newestSpot = 0;                   // the newest spot of all, for whether the feeds went quiet
    // More Filters: places.
    NSButton *moreFilters = nil, *clearFilters = nil;
    NSPopover *filterPopover = nil;
    NSButton *continent[7] = {}, *parksToo = nil;
    NSTokenField *dxccTokens = nil, *stateTokens = nil, *countyTokens = nil, *potaTokens = nil;
    NSTokenField *spottedTokens = nil, *heardByTokens = nil;  // More Filters' Spots: the stations spotted, who heard them
    NSTextField *cqField = nil, *ituField = nil;
    NSTextField *withinField = nil, *withinUnits = nil;  // within so far of your station
    NSPopUpButton *recordsPopup = nil;                   // which records: all, without a square, duplicates, with problems
    NSPopover *datesPopover = nil;                       // the dates menu's Custom Range
    NSDatePicker *dateFrom = nil, *dateTo = nil;
    NSPopUpButton *regions = nil;
    NSMutableArray *completers = nil;
    // Spots: the popover of their own filters, Refresh, Use in New QSO, and what tells the Map of new ones.
    NSButton *spotsButton = nil, *refreshSpotsButton = nil, *useSpot = nil, *spotsOnly = nil;
    NSTextField *spotsOnlyCall = nil;
    NSPopover *spotsPopover = nil;
    NSPopUpButton *spotAge = nil, *spotProgram = nil;
    NSButton *spotSource[4] = {};  // as kSpotSources
    NSButton *spotDxOnly = nil;  // Only DX: your own country's stations left out
    NSTextField *spotStatus = nil;
    // The list beside the map: what it lists (the QSOs chosen; the contacts, parks or spots in
    // view), from where, sorted how, which page, and what places it.
    NSView *listPanel = nil;
    NSSegmentedControl *listKind = nil, *listUnits = nil;
    NSTextField *listTitle = nil, *listHint = nil, *listGrid = nil, *listPageLabel = nil;
    NSPopUpButton *listFrom = nil, *listPageSize = nil, *listColumnsMenu = nil, *listWithin = nil, *listSortMenu = nil;
    NSMenu *listRowMenu = nil;  // a row's own: New QSO, View QSO, Center, Zoom to It
    NSStackView *listTop = nil, *listFooter = nil;  // the list's bars: what gives way when narrow (fitListBars)
    NSButton *listBack = nil;  // after a click on the map switched the list to Selected: back to what it listed
    int listBackKind = -1;
    NSView *nearestTo = nil;
    NSSearchField *listSearch = nil;
    NSButton *listPrev = nil, *listNext = nil;
    NSTableView *listTable = nil;
    ADIFViewList *listRows = nil;
    bool listQueued = false;
    bool listAfterGesture = false;  // asked for while a gesture was under way: filled once it ends (onViewSettled)
    int listColumnsFor = -1;          // the kind the table's columns are for
    size_t listPage[kListKinds] = {};  // each kind's page
    std::vector<ADIFIssue> issues;     // Check Log's errors and warnings in the QSOs shown
    bool choosingFromList = false;    // a row chose it: the list stays as it is
    // POTA parks in: the park filter's button (its popover ParkFilter.mm's).
    NSButton *parkPlacesButton = nil;
    void (^spotHandler)(const std::vector<std::pair<std::string, std::string>> &) = nil;
    adif::MapData data;
    std::vector<ADIFMapEntity> dxcc;
    std::vector<size_t> listed;   // the QSOs chosen (the list's Selected): indexes into data.qsos
    std::string summary, chosen;  // what the status line says when nothing is under the pointer
    std::string home;             // the grid the globe, rings and paths start from
    intptr_t buffer = 0;
    // Operators' names from the callbook New QSO looks calls up in (QRZ.com or HamQTH), by call,
    // each asked once: "" while asking or when it had none.
    std::map<std::string, std::string> callbookNames;
    std::set<std::string> callbookAsking;
    ADIFCallbookClient *callbook = nil;
    NSInteger callbookSource = -1;
};
extern MapWindowState mw;

// Its window or its frame, through its host (Map.mm).
bool makeFirstResponder(NSResponder *responder);  // the keyboard to a view of its content, in the window its content is in
void announce(NSString *said);               // said by VoiceOver, from the window its content is in

// Saved choices, in ADIFLint.ini.
void revealSection(NSString *name);  // a sidebar card's
void fillOperatingStyleBar();
void fillBandConditions();
void switchWorkflow(int to);
std::string grouped(size_t n);
int workflow();
bool live();
int quickView();
void fillQuickViews();
void showHover(const std::string &text);
/// The footer (`map.footer`), made once with the window: what the map shows (`mw.scopeLabel`; in Live the feeds' health, a click
/// for Sources and Filters) and what is under the pointer (`mw.hover`, how to use the map at first).
NSView *makeFooter();
bool inLens(int lens, const adif::Spot &sp, const adif::SpotStatus &st, bool watched);
void applyViewFilters();
int historyViewOf(int layer);
std::vector<std::string> watchList();
std::string watchTokenFor(const ADIFMapHit &h);
bool onWatchList(const std::string &token);
void toggleWatch(const std::string &token);
void showWatchButton(const ADIFMapHit &h);
void showWatchList(NSView *anchor);
void fillBell();
void fillBellMenu(NSMenu *menu);
void fillHomeMenu(NSMenu *menu);
void fillViewsMenu(NSMenu *menu);
void fillSynced();
void fillDxccPotaBars();
void fillLayerMenu(NSMenu *menu);
bool mapShortcut(NSEvent *e);
// The Map's commands (MapCommands.mm) where another menu offers them: the toolbar's More and its items' menu forms.
/// An item that runs the command `command` (map.command.<name>), titled, ticked and enabled as the menu bar's is when its menu opens
/// (and as `refreshCommandItems` says), with its own identifier `ident`.
NSMenuItem *commandItem(NSString *command, NSString *ident);
/// The command items of `menu` titled in the language chosen and ticked as the Map is now, as when the menu opens (for a harness
/// that opens no menu, and for a menu filled before it opens).
void refreshCommandItems(NSMenu *menu);
/// The workflows, the one in force ticked when its menu opens; the operating styles, then No style, likewise.
void fillWorkflows(NSMenu *menu);
void fillStyles(NSMenu *menu);
bool stepList(int by);
void useSelectedSpot();
void rankOpportunities(std::vector<ADIFMapSpot> &marks, long long now);
void centerChosen();
std::optional<adif::styles::OperatingStyle> operatingStyle();
void layerChanged(MapLayerId id, int which);
int lensOfView(int view);
void showList(const std::vector<size_t> &qsos, ADIFMapHit::Kind kind = ADIFMapHit::None);
void showListKind(int kind);
void chooseQuickView(NSInteger row);
void showDxccRow(int dxcc);
void revealBands();
void showPane(int pane, bool on);
void fillFindMenu(NSMenu *menu);
void goHomeView();

// Map.mm
bool moreContrast();
NSColor *faintInk();
std::set<std::string> hiddenPrograms();
void saveHidden(const std::set<std::string> &hidden);
using mapview::MapLayerSpec;  // the sidebar's layers (MapLayerTable.h)
using mapview::mapLayers;
using mapview::mapLayer;
using mapview::LayerBoxes;
using mapview::LayerCard;
using mapdisplay::spottersFallback;
using mapdisplay::kPaletteTitles;
ADIFMapLook savedLook();
void setStatus(const std::string &text);
/// The spot feeds' state, as the status line shows it before its text: none (History), up to date, late or not answering, off.
enum class FeedState { None, Fine, Late, Off };
/// A status line with the feeds' state before it, a symbol for each in its colour; the text alone with none.
NSAttributedString *withFeedState(const std::string &text, FeedState state, NSFont *font);
/// The feeds' state in words, as VoiceOver says it before the line (nil none, or off: the line says so).
NSString *feedStateSaid(FeedState state);
std::string utcAt(long long epoch, const char *format);
std::string idleStatus();
int entityOf(int dxcc, const std::string &call);
std::string flagged(int dxcc, const std::string &text);
void updateZoomLabel();
void applyProjection();
void applyLook();
void fillLook();
void fillPrograms();
void otherProgramsChanged();
int homeEntity();
bool dxOnly();
int dxOnlyEntity();
void fillModeChoices();
void refresh();
void goToQso(size_t qi);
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
std::string homeDistance(double lat, double lon);
void showChosenFacts(const ADIFMapHit &h);
void showContact(const ADIFMapHit &h, const std::string &text);
std::string describe(const ADIFMapHit &h);
std::vector<ADIFInfoRow> spotInfo(const ADIFMapHit &h);
void selected(const ADIFMapHit &h);
void showSituation();
/// The selected panel (`map.selected`), made once with the window: its cards (Selected, Situation, Awards) and their parts, in a
/// column the user can rearrange, scrolling. Returns `mw.selectedPanel`.
NSView *makeSelectedPanel();

// Propagation.mm
std::string solarSummary();
void fillSolarTile();
void showSolarPopover();
void updatePropagation();

// MapControls.mm
NSImage *swatch(NSColor *color, bool diamond);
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
    NSView *bar = nil, *toolbar = nil;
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
/// The filter bar's place under the toolbar (placeHeader's), which it leaves for a popover from the frame's row (Filters (n), D10).
NSView *filterSlot(NSView *filters);
/// The frame row's Filters button says how many filters are on (`on`), and which (`which`, Clear's tooltip).
void showFilterCount(size_t on, NSString *which);
/// The frame's row (`map.frame.bar`), empty until the Map is in a frame, made once after the header's controls; and the corner of
/// `root` where a popover shows whose control is out of sight.
NSView *makeFrameBar(NSView *root);
/// The toolbar's controls where the Map is now: its own window's NSToolbar, or the frame's row. On each move, and once made.
void placeToolbar();
/// The Map's title (Map.mm): "Interactive Map" with the log as its own window's subtitle; in a console frame, "Interactive Map —
/// {log}". On each refresh and each move.
void showTitle();
/// Find (Command-F): the toolbar's search field, opened if it was a button.
void beginFind();
/// Where a popover for `control` shows: the control, while it is in sight; else, in a frame, the row's More (its control let go
/// there); else the top trailing corner of the Map's content (its control in the toolbar's overflow menu or More).
NSView *anchorFor(NSView *control);
/// One of the controls that choose which QSOs show changed: the toolbar's band, mode, dates or confirmation, or the sidebar's
/// QSO markers (`c`); saves the markers' box, opens Custom Range for its item, and draws the map again.
void qsoFilterChanged(NSControl *c);

// MapExport.mm
void exportPng();
void copyMap();

// MapPanes.mm
void focusMap();
extern const char *const kPaneNames[3];
bool paneWanted(int pane);
/// Whether a pane is shown or sliding open (not hidden, nor sliding shut): what a layout's panes are compared with.
bool paneShowing(int pane);
extern bool gListSuppressed;
void restorePane(int pane);
void setLayerGroupOpen(NSString *name, bool open);
/// The panes, made once with the window from its parts: the sidebar, the map's area over the list, the selected panel, as the
/// items of two split view controllers (their split views `map.body.split`, `map.middle.split`), the body's a child of the Map's
/// content view controller; `leastSidebar` the sidebar's least width. Each divider's move is kept once they are restored. Returns
/// the body's view, not yet in the window.
NSView *makePanes(NSView *sidebar, NSView *mapArea, NSView *list, NSView *selected, CGFloat leastSidebar);
/// The least size the panes need with every pane shown: the sidebar's least, the map's 420 and the selected panel's 240 wide, with
/// the dividers; the map's 240 and the list's 110 high.
NSSize panesLeastSize();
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
adif::MapFilter savedPlaceFilter();
void updateFilterButton();
std::vector<std::string> tokens(NSTokenField *t);
void fillPlaceControls();
void showMoreFilters();
void showDateRange();

// SpotsSection.mm
extern const char *const kSpotAgeBarTitles[10];
extern const adif::SpotSource kSpotSources[4];
extern const size_t kSpotSourceCount;
void fillSpotsPopover();
void refreshSpots();
void showSpotsPopover();
void labelsFollow();

// ParkFilter.mm
adif::ParkPlaces parkPlaces();
std::string parkPlacesName(const adif::ParkPlaces &places);
void applyParkPlaces();
void showParkPlaces();

// Opportunities.mm
int opportunity(const ADIFMapSpot &ms);
bool stepOpportunity(int step);
void advanceAfterLog(const std::string &call);
std::vector<opportunities::ChaseLine> chaseLinesFor(const std::string &call, const std::string &freqMHz, const std::string &mode);

// MapList.mm
struct SortChoice {
    const char *title, *id;
    bool ascending;
};
std::string entityName(int dxcc, const std::string &call);
void fitListBars();
void fillViewList();
void queueViewList();
void showListRow(const ADIFMapHit &h);
/// The list under the map (`map.list`), made once with the window: what it lists, its title, search and sort across its top;
/// the table; under it the pages, where it measures from, the units, the distance, the hint, how many a page and the columns.
/// Returns `mw.listPanel`. Its rows' delegate (`mw.listRows`) fills every menu of the window as it opens: a part that makes a
/// menu sets it as the menu's delegate, so the list is made first.
NSView *makeList();

// Workflows.mm
std::vector<std::string> workflowKeys();
void workflowBars(int wf);
void syncControls();

// QuickViews.mm
struct HistoryView {
    const char *title;
    NSString *symbol;
    int layer;  // -1 the whole log, -2 the contacts at their places, -3 the QSOs not confirmed
    const char *tip;
};
extern const HistoryView kHistoryViews[11];
struct LiveView {
    const char *title;
    NSString *symbol;
    const char *tip;
};
extern const LiveView kLiveViews[9];
extern const size_t kLiveViewCount;
extern const int kWatchView;
void showSaveView(NSView *anchor);

// OperatingStyles.mm
namespace styles = adif::styles;
void chooseOperatingStyle(std::optional<adif::styles::OperatingStyle> to);

// WatchList.mm
void chooseSpot(const std::string &call, const std::string &band);

// Search.mm
void findTyped();

}  // namespace map
