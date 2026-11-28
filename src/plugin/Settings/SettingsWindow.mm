// SPDX-License-Identifier: GPL-3.0-or-later

// The Settings window: ADIFSettingsWindow (the sidebar, search and its results, the page heading and the page table's pages, each
// made the first time it is needed), the window round it, made and kept up to date, and opening it.
//
// Identifiers: settings.window; settings (the split view); settings.sidebar (the pages' list), settings.nav.<key> (a page's row),
//              settings.group (a heading's row); settings.search, .search.list, .search.results, .search.feedback;
//              settings.heading.tile, settings.heading.title, settings.headingrule; settings.pages, settings.page.<key>.
// Settings:    settingsPage (the page shown last).
// Threading: the main thread. The accounts' and TQSL's statuses come from the status snapshot (StatusSnapshot.h), made off it.
// See:       docs/ADIF-Lint-Settings-Redesign-Plan.md, 4.2 (lazy pages) and 4.5 (deep links).
#import "Settings/SettingsWindowInternal.h"
#import "Settings/SettingsInternal.h"
#import "Settings/SettingsPage.h"
#import "Settings/StatusSnapshot.h"
#import "Settings/Pages/AccountsPage.h"
#import "Settings/Pages/ApplicationsPage.h"
#import "Settings/Pages/EditorPage.h"
#import "Settings/Pages/GeneralPage.h"
#import "Settings/Pages/LintingPage.h"
#import "Settings/Pages/MapDisplayPage.h"
#import "Settings/Pages/MapPage.h"
#import "Settings/Pages/PotaPage.h"
#import "Settings/Pages/QsoDataPage.h"
#import "Settings/Pages/SpotSourcesPage.h"
#import "Settings/Pages/StationPage.h"
#import "Settings/Pages/SyncPage.h"

#import <Cocoa/Cocoa.h>

#import "Services/Country.h"
#import "Services/IotaGroups.h"
#import "Foundation/L10n.h"
#import "Services/LotwUsers.h"
#import "Services/MapDetail.h"
#import "Foundation/Network.h"
#import "Foundation/PluginHost.h"
#import "Services/PotaParks.h"
#import "Services/Integrations.h"
#import "UI/Theme.h"
#import "UI/Cards.h"
#import "UI/Controls.h"
#import "UI/Pills.h"
#import "Foundation/Strings.h"
#import "Foundation/Signposts.h"
#import "Foundation/Observe.h"
#import "Services/Spots.h"
#import "Services/Applications.h"

#include <array>
#include <cmath>
#include <cstdlib>
#include <functional>
#include <string>

using namespace settingsinternal;

namespace {

constexpr CGFloat kWindowWidth = 720;         // the window's one width: it opens at it, can't be narrower, and every page fits it
constexpr CGFloat kSidebarWidth = 210;        // the sidebar's one width: room for the pages' names in every language
constexpr CGFloat kSidebarSymbolSize = 15;    // a page's symbol in its row
constexpr CGFloat kSidebarSymbolColumn = 22;  // the column the symbols are centred in, so that the names start at one x

}  // namespace

// The page heading's tile: the page's symbol in white on a rounded square of the accent colour, which it takes again when the
// appearance or the accent changes.
@interface ADIFSettingsTile : NSView
@property(nonatomic, copy) NSString *symbol;  // the SF Symbol shown
@end
@implementation ADIFSettingsTile {
    NSImageView *_glyph;
}
- (instancetype)init {
    if (!(self = [super initWithFrame:NSMakeRect(0, 0, theme::kHeadingTile, theme::kHeadingTile)])) return nil;
    self.translatesAutoresizingMaskIntoConstraints = NO;
    self.wantsLayer = YES;
    self.layer.cornerRadius = 8;
    _glyph = [[NSImageView alloc] initWithFrame:NSZeroRect];
    _glyph.translatesAutoresizingMaskIntoConstraints = NO;
    _glyph.imageScaling = NSImageScaleNone;
    _glyph.contentTintColor = NSColor.whiteColor;
    [self addSubview:_glyph];
    [NSLayoutConstraint activateConstraints:@[
        [self.widthAnchor constraintEqualToConstant:theme::kHeadingTile],
        [self.heightAnchor constraintEqualToConstant:theme::kHeadingTile],
        [_glyph.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
        [_glyph.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
    ]];
    __weak ADIFSettingsTile *weakSelf = self;
    ui::observe(NSSystemColorsDidChangeNotification, nil, self, ^(NSNotification *) { weakSelf.needsDisplay = YES; });
    return self;
}
- (void)setSymbol:(NSString *)symbol {
    _symbol = [symbol copy];
    NSImage *image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
    _glyph.image = [image imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:20 weight:NSFontWeightMedium]];
}
- (BOOL)wantsUpdateLayer {
    return YES;
}
- (void)updateLayer {
    self.layer.backgroundColor = theme::accent().CGColor;  // resolved in the view's appearance
}
- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    self.needsDisplay = YES;
}
- (BOOL)isAccessibilityElement {
    return NO;  // the page's name, beside it, says what it is
}
@end

// A page's row in the sidebar: its symbol, in a column of one width so that the names line up whatever the symbol's, and its name;
// Station's has its callsign and grid on a second line. The source list draws the selection, the keyboard's focus and the row.
@interface ADIFSettingsSidebarCell : NSTableCellView
@property(nonatomic, strong) NSTextField *subtitleField;  // the second line; hidden when empty
@end
@implementation ADIFSettingsSidebarCell
- (instancetype)initWithKey:(NSString *)key {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;
    self.identifier = [@"settings.nav." stringByAppendingString:key];
    NSImageView *icon = [[NSImageView alloc] initWithFrame:NSZeroRect];
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    icon.imageScaling = NSImageScaleNone;
    NSTextField *name = [NSTextField labelWithString:@""];
    name.lineBreakMode = NSLineBreakByTruncatingTail;
    NSTextField *subtitle = [NSTextField labelWithString:@""];
    subtitle.font = theme::small();
    subtitle.textColor = NSColor.secondaryLabelColor;
    subtitle.lineBreakMode = NSLineBreakByTruncatingTail;
    subtitle.hidden = YES;
    NSStackView *lines = [NSStackView stackViewWithViews:@[ name, subtitle ]];
    lines.orientation = NSUserInterfaceLayoutOrientationVertical;
    lines.alignment = NSLayoutAttributeLeading;
    lines.spacing = 1;
    lines.detachesHiddenViews = YES;
    lines.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:icon];
    [self addSubview:lines];
    [NSLayoutConstraint activateConstraints:@[
        [icon.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:2],
        [icon.widthAnchor constraintEqualToConstant:kSidebarSymbolColumn],
        [icon.centerYAnchor constraintEqualToAnchor:name.centerYAnchor],
        [lines.leadingAnchor constraintEqualToAnchor:icon.trailingAnchor constant:6],
        [lines.trailingAnchor constraintLessThanOrEqualToAnchor:self.trailingAnchor constant:-2],
        [lines.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
    ]];
    self.imageView = icon;
    self.textField = name;
    _subtitleField = subtitle;
    return self;
}
@end

// The search's results, in the sidebar's place while a search is typed: a list, each row a setting's title with its page and group
// under it. Up from its first row, or Escape, goes back to the search field; Return, Space or a click chooses the row.
@interface ADIFSettingsResultsTable : NSTableView
@property(nonatomic, copy) void (^onChoose)(NSInteger row);
@property(nonatomic, copy) void (^onLeave)(void);
@end
@implementation ADIFSettingsResultsTable
- (void)keyDown:(NSEvent *)event {
    unichar key = event.charactersIgnoringModifiers.length ? [event.charactersIgnoringModifiers characterAtIndex:0] : 0;
    if ((key == NSCarriageReturnCharacter || key == NSEnterCharacter || key == ' ') && self.selectedRow >= 0 && self.onChoose)
        return self.onChoose(self.selectedRow);
    if (key == NSUpArrowFunctionKey && self.selectedRow <= 0 && self.onLeave) return self.onLeave();
    [super keyDown:event];
}
- (void)cancelOperation:(id)sender {
    if (self.onLeave) self.onLeave();
}
@end

@implementation ADIFSettingsWindow {
    NSView *_view;  // the view property's: the split view, which the pages use too
    NSMutableDictionary<NSString *, NSStackView *> *_categoryPages;
    NSMutableDictionary<NSString *, NSString *> *_categoryDescriptions;
    NSMutableDictionary<NSString *, NSString *> *_subtitles;  // a second line under a page's name in the sidebar (Station's)
    NSArray<NSString *> *_categoryKeys;  // the sidebar's items for the pages: the page table's keys, these very strings
    NSArray<NSString *> *_groupTitles;   // the sidebar's items for its headings: the page table's groups (English), in order
    NSDictionary<NSString *, NSArray<NSString *> *> *_groupPages;  // each heading's pages, by its title
    NSArray<NSString *> *_categoryTitles;
    NSArray<NSString *> *_categorySymbols;
    NSString *_selectedCategory;
    NSSearchField *_searchField;
    NSTextField *_searchFeedback, *_categoryTitle, *_categoryDescription;
    ADIFSettingsTile *_categoryTile;
    NSScrollView *_settingsScroll;
    NSView *_settingsDocument;
    NSMutableDictionary<NSString *, ADIFSettingsPage *> *_pages;  // the page table's pages made so far, by key
    NSStackView *_pagesStack;                                      // their views, in the sidebar's order, the one chosen shown
    // What was set for a page not made yet (a status, a value, a button for its heading): the latest of each, set when it is made.
    NSMutableDictionary<NSString *, NSMutableArray<NSString *> *> *_pendingOrder;
    NSMutableDictionary<NSString *, NSMutableDictionary<NSString *, void (^)(id)> *> *_pending;
    NSWindow *_window;                                             // the window round it (window), once made
    NSSplitViewController *_split;                                 // the window's content: the sidebar and the page
    NSOutlineView *_sidebar;                                       // the pages, a source list
    NSScrollView *_sidebarScroll;                                  // the sidebar's, hidden while the search's results show
    BOOL _following;                                               // the sidebar's selection being set to follow the page chosen
    NSScrollView *_resultsScroll;                                  // the search's results, in the sidebar's place
    ADIFSettingsResultsTable *_results;
    std::vector<settingssearch::Result> _found;                    // what the list shows
}

- (instancetype)init {
    SIGNPOST_INTERVAL(signposts::settings(), "makeSettings");
    if (!(self = [super init])) return nil;
    _categoryPages = [NSMutableDictionary dictionary];
    _categoryDescriptions = [NSMutableDictionary dictionary];
    _subtitles = [NSMutableDictionary dictionary];
    _pages = [NSMutableDictionary dictionary];
    _pending = [NSMutableDictionary dictionary];
    _pendingOrder = [NSMutableDictionary dictionary];

    NSMutableArray<NSString *> *pageKeys = [NSMutableArray array], *pageTitles = [NSMutableArray array], *descriptions = [NSMutableArray array],
                               *symbols = [NSMutableArray array];
    for (const settingspage::Entry &p : settingspage::all()) {
        [pageKeys addObject:p.key];
        [pageTitles addObject:p.title];
        [descriptions addObject:p.about];
        [symbols addObject:p.symbol];
    }
    _categoryKeys = pageKeys;
    _categoryTitles = pageTitles;
    _categorySymbols = symbols;
    NSMutableArray<NSString *> *groups = [NSMutableArray array];
    NSMutableDictionary<NSString *, NSMutableArray<NSString *> *> *grouped = [NSMutableDictionary dictionary];
    for (const settingspage::Entry &p : settingspage::all()) {
        if (!grouped[p.group]) [groups addObject:p.group], grouped[p.group] = [NSMutableArray array];
        [grouped[p.group] addObject:p.key];
    }
    _groupTitles = groups;
    _groupPages = grouped;

    // The search field, at the top of the sidebar, as HIG has it for a search that finds what the sidebar leads to ("Include search
    // at the top of the sidebar when filtering content or navigation there", Search fields): its results take the sidebar's place.
    _searchField = [[NSSearchField alloc] initWithFrame:NSZeroRect];
    _searchField.translatesAutoresizingMaskIntoConstraints = NO;
    _searchField.placeholderString = T(@"Search");  // as System Settings' sidebar field says it: a longer one is cut short there
    _searchField.identifier = @"settings.search";
    _searchField.delegate = self;
    _searchField.target = self;
    _searchField.action = @selector(searchSettings:);
    _searchField.sendsWholeSearchString = YES;  // typing lists the results; Return (or the search button) takes the first
    _searchFeedback = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _searchFeedback.translatesAutoresizingMaskIntoConstraints = NO;
    _searchFeedback.identifier = @"settings.search.feedback";

    // The sidebar: the pages as a source list, which gives the keyboard (the arrow keys, type-select), VoiceOver's list, the
    // sidebar's look and its selection, as AppKit has them for every sidebar.
    _sidebar = [[NSOutlineView alloc] initWithFrame:NSZeroRect];
    _sidebar.identifier = @"settings.sidebar";
    _sidebar.style = NSTableViewStyleSourceList;
    _sidebar.headerView = nil;
    _sidebar.allowsEmptySelection = NO;
    _sidebar.allowsMultipleSelection = NO;
    _sidebar.floatsGroupRows = NO;
    NSTableColumn *pagesColumn = [[NSTableColumn alloc] initWithIdentifier:@"page"];
    pagesColumn.resizingMask = NSTableColumnAutoresizingMask;
    [_sidebar addTableColumn:pagesColumn];
    _sidebar.outlineTableColumn = pagesColumn;
    _sidebar.columnAutoresizingStyle = NSTableViewUniformColumnAutoresizingStyle;
    _sidebar.dataSource = self;
    _sidebar.delegate = self;
    _sidebarScroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    _sidebarScroll.documentView = _sidebar;
    _sidebarScroll.hasVerticalScroller = YES;
    _sidebarScroll.autohidesScrollers = YES;
    _sidebarScroll.drawsBackground = NO;
    _sidebarScroll.borderType = NSNoBorder;
    _sidebarScroll.translatesAutoresizingMaskIntoConstraints = NO;
    _resultsScroll = [self resultsList];
    NSStackView *sidebarPane = [NSStackView stackViewWithViews:@[ _searchField, _sidebarScroll, _resultsScroll, _searchFeedback ]];
    sidebarPane.orientation = NSUserInterfaceLayoutOrientationVertical;
    sidebarPane.alignment = NSLayoutAttributeCenterX;
    sidebarPane.detachesHiddenViews = YES;
    sidebarPane.spacing = 6;
    sidebarPane.edgeInsets = NSEdgeInsetsMake(10, 0, 12, 0);
    for (NSScrollView *scroll in @[ _sidebarScroll, _resultsScroll ]) {
        [scroll.widthAnchor constraintEqualToAnchor:sidebarPane.widthAnchor].active = YES;
        [scroll setContentHuggingPriority:1 forOrientation:NSLayoutConstraintOrientationVertical];
    }
    [_searchField.widthAnchor constraintEqualToAnchor:sidebarPane.widthAnchor constant:-20].active = YES;
    [_searchFeedback.widthAnchor constraintEqualToAnchor:sidebarPane.widthAnchor constant:-28].active = YES;
    _following = YES;  // the row AppKit selects as the list loads (it keeps one selected) is no page chosen
    [_sidebar reloadData];
    [_sidebar expandItem:nil expandChildren:YES];
    _following = NO;

    NSStackView *main = [NSStackView stackViewWithViews:@[]];
    main.orientation = NSUserInterfaceLayoutOrientationVertical;
    main.detachesHiddenViews = YES;
    main.alignment = NSLayoutAttributeLeading;
    main.spacing = 14;
    main.edgeInsets = NSEdgeInsetsMake(18, 18, 16, 18);
    main.translatesAutoresizingMaskIntoConstraints = NO;
    // The page's heading: its symbol on a tile of the accent colour, then its name, in HIG's Title 1, and a line about it.
    _categoryTile = [[ADIFSettingsTile alloc] init];
    _categoryTile.identifier = @"settings.heading.tile";
    _categoryTitle = [NSTextField labelWithString:@""];
    _categoryTitle.identifier = @"settings.heading.title";
    _categoryTitle.font = theme::title1();
    _categoryDescription = wrapping(@"", NSFont.systemFontSize, theme::faint());
    NSStackView *titles = [NSStackView stackViewWithViews:@[ _categoryTitle, _categoryDescription ]];
    titles.orientation = NSUserInterfaceLayoutOrientationVertical;
    titles.alignment = NSLayoutAttributeLeading;
    titles.spacing = 3;
    titles.detachesHiddenViews = YES;
    NSStackView *heading = [NSStackView stackViewWithViews:@[ _categoryTile, titles ]];
    heading.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    heading.alignment = NSLayoutAttributeTop;
    heading.spacing = 14;
    [main addArrangedSubview:heading];
    _categoryDescription.hidden = NO;
    [_categoryDescription.widthAnchor constraintEqualToAnchor:main.widthAnchor constant:-(36 + theme::kHeadingTile + 26)].active = YES;
    // A quiet line between the page's heading and its settings: the system separator, as between a page's sections, so it
    // bounds the content without drawing the eye (it follows the appearance, Night Mode's too).
    NSBox *headingRule = settingsRule();
    headingRule.identifier = @"settings.headingrule";
    [main addArrangedSubview:headingRule];
    [headingRule.widthAnchor constraintEqualToAnchor:main.widthAnchor constant:-36].active = YES;

    _settingsScroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    _settingsScroll.hasVerticalScroller = YES;
    _settingsScroll.autohidesScrollers = YES;
    _settingsScroll.drawsBackground = NO;
    _settingsScroll.borderType = NSNoBorder;
    _settingsScroll.translatesAutoresizingMaskIntoConstraints = NO;
    ADIFSettingsDocument *document = [[ADIFSettingsDocument alloc] initWithFrame:NSZeroRect];
    document.translatesAutoresizingMaskIntoConstraints = NO;
    _settingsDocument = document;
    NSStackView *pages = [[NSStackView alloc] initWithFrame:NSZeroRect];
    pages.orientation = NSUserInterfaceLayoutOrientationVertical;
    pages.alignment = NSLayoutAttributeLeading;
    pages.spacing = 0;
    pages.detachesHiddenViews = YES;
    pages.identifier = @"settings.pages";
    pages.translatesAutoresizingMaskIntoConstraints = NO;
    [document addSubview:pages];
    _pagesStack = pages;  // each page's view joins it when the page is made
    _settingsScroll.documentView = document;
    NSClipView *clip = _settingsScroll.contentView;
    [NSLayoutConstraint activateConstraints:@[
        [document.leadingAnchor constraintEqualToAnchor:clip.leadingAnchor],
        [document.topAnchor constraintEqualToAnchor:clip.topAnchor],
        [document.widthAnchor constraintEqualToAnchor:clip.widthAnchor],
        [pages.topAnchor constraintEqualToAnchor:document.topAnchor],
        [pages.leadingAnchor constraintEqualToAnchor:document.leadingAnchor],
        [pages.trailingAnchor constraintEqualToAnchor:document.trailingAnchor],
        [document.bottomAnchor constraintEqualToAnchor:pages.bottomAnchor],
    ]];
    [main addArrangedSubview:_settingsScroll];
    [_settingsScroll.widthAnchor constraintEqualToAnchor:main.widthAnchor constant:-36].active = YES;
    [_settingsScroll.heightAnchor constraintGreaterThanOrEqualToConstant:200].active = YES;
    [main.widthAnchor constraintGreaterThanOrEqualToConstant:360].active = YES;
    [main.heightAnchor constraintGreaterThanOrEqualToConstant:420].active = YES;

    // The window's content: a split view, the sidebar and the page. HIG's Settings model is a toolbar of panes; Settings has more
    // pages than a toolbar holds, in five groups, so it uses the sidebar System Settings uses, with its groups' headings (HIG,
    // Sidebars). The sidebar keeps one width and can't be hidden: Settings has no other way to its pages.
    NSViewController *sidebarController = [[NSViewController alloc] init];
    sidebarController.view = sidebarPane;
    NSSplitViewItem *sidebarItem = [NSSplitViewItem sidebarWithViewController:sidebarController];
    sidebarItem.canCollapse = NO;
    sidebarItem.minimumThickness = kSidebarWidth;
    sidebarItem.maximumThickness = kSidebarWidth;
    NSViewController *pageController = [[NSViewController alloc] init];
    pageController.view = main;
    NSSplitViewItem *pageItem = [NSSplitViewItem splitViewItemWithViewController:pageController];
    _split = [[NSSplitViewController alloc] init];
    [_split addSplitViewItem:sidebarItem];
    [_split addSplitViewItem:pageItem];
    _split.splitView.identifier = @"settings";
    _view = _split.view;

    for (NSUInteger i = 0; i < _categoryKeys.count; ++i) _categoryDescriptions[_categoryKeys[i]] = T(descriptions[i]);
    // The main button of each reference-data group sits in its heading, beside the status pill (when its page is made).
    [self forPage:@"data" set:@"countryButton" by:^(ADIFQsoDataPage *p) { [p putInHeader:p.countryUpdate ofGroup:@"settings.country"]; }];
    [self forPage:@"pota" set:@"potaButton" by:^(ADIFPotaPage *p) { [p putInHeader:p.potaUpdate ofGroup:@"settings.pota"]; }];
    [self forPage:@"data" set:@"iotaButton" by:^(ADIFQsoDataPage *p) { [p putInHeader:p.iotaUpdate ofGroup:@"settings.iota"]; }];
    // The page shown last is chosen at first (Station the first time; HIG, Settings: "Restore the most recently viewed pane"), a page's
    // older key as the page it is now, which is kept under its own key once shown; its page is made when the window is about to be
    // shown (showChosenPage), no other.
    [self chooseCategory:settingspage::pageFor(ADIFString(settings::settingsPage.get())) ?: @"station"];
    [self summarize];
    // The statuses: asked for again when the accounts change; when they arrive, the pages made show them.
    __weak ADIFSettingsWindow *weakSelf = self;
    ui::observe(ADIFAccountsChangedNotification, nil, self, ^(NSNotification *) {
        if (weakSelf) settingsstatus::request();
    });
    settingsstatus::setArrived(^{ [weakSelf statusArrived]; });
    return self;
}

// A page of the page table, made the first time it is asked for: its view, with its sections and their groups, put in the pages'
// stack at its place, hidden until chosen; then filled as Settings' refresh would fill it now (R8), and what was set for it before it
// was made set (R7). nil: no such page.
- (ADIFSettingsPage *)page:(NSString *)key {
    if (ADIFSettingsPage *made = _pages[key]) return made;
    NSUInteger index = [_categoryKeys indexOfObject:key];
    if (index == NSNotFound) return nil;
    const settingspage::Entry &e = settingspage::all()[index];
    SIGNPOST_INTERVAL_FOR(signposts::settings(), "makePage", key.UTF8String);
    ADIFSettingsPage *page = [[e.page alloc] initWithSettings:self];
    _pages[key] = page;
    NSStackView *view = (NSStackView *)page.view;  // a page view controller's: its sections, stacked by its loadView
    view.identifier = [@"settings.page." stringByAppendingString:key];
    view.accessibilityLabel = T(_categoryTitles[index]);
    view.hidden = ![key isEqualToString:_selectedCategory];  // the page chosen shows once made, if a section panel made it first
    _categoryPages[key] = view;
    NSUInteger at = 0;  // after the made pages before it in the sidebar's order
    for (NSUInteger i = 0; i < index; ++i) at += _pages[_categoryKeys[i]] != nil;
    [_pagesStack insertArrangedSubview:view atIndex:at];
    [view.widthAnchor constraintEqualToAnchor:_pagesStack.widthAnchor].active = YES;
    // A card dragged in Accounts, Spot Sources or Applications and held past the edge scrolls the pages (from a section panel too).
    if ([key isEqualToString:@"accounts"]) self.accounts.accountList.scrollView = _settingsScroll;
    if ([key isEqualToString:@"spot-sources"]) self.spotSources.spotsCards.scrollView = _settingsScroll;
    if ([key isEqualToString:@"applications"]) self.applications.appsCards.scrollView = _settingsScroll;
    [self.accounts beginPass];
    if (page == self.spotSources) [self.spotSources fillSpots];
    if (page == self.accounts) {
        [self.accounts reloadAccountFields];
        [self.accounts rebuildAccounts];
    }
    if (page == self.station) [self.station rebuildProfiles];
    [page summarizeGroups];
    for (NSString *what in _pendingOrder[key]) _pending[key][what](page);
    [_pending removeObjectForKey:key];
    [_pendingOrder removeObjectForKey:key];
    [self.accounts endPass];
    // Its statuses: the session's last snapshot shown at once, a new one asked for.
    if (page == self.accounts || page == self.station || page == self.spotSources) settingsstatus::request();
    return page;
}

- (void)forPage:(NSString *)key set:(NSString *)what by:(void (^)(id page))apply {
    if (ADIFSettingsPage *made = _pages[key]) return apply(made);
    if (!_pending[key]) _pending[key] = [NSMutableDictionary dictionary], _pendingOrder[key] = [NSMutableArray array];
    [_pendingOrder[key] removeObject:what];  // the latest last
    [_pendingOrder[key] addObject:what];
    _pending[key][what] = apply;
}

// A group by its identifier: the one a page registered, its page made.
- (NSStackView *)groupNamed:(NSString *)ident {
    return [[self pageWithGroup:ident] groupNamed:ident];
}

- (ADIFSettingsPage *)pageWithGroup:(NSString *)ident {
    NSString *key = [self categoryForGroup:ident];
    return key ? [self page:key] : nil;
}

// The page chosen made, before the window is shown. Shown the first time, the keyboard goes to the page's first field: AppKit would
// give it to the window's first key view, the sidebar's list (a list takes the keyboard), which comes before the page. A page with
// no field gives it to the list.
- (void)showChosenPage {
    if (!_pages[_selectedCategory]) [self selectCategory:_selectedCategory];
    if (_window && !_window.visible) _window.initialFirstResponder = [self firstKeyViewIn:_categoryPages[_selectedCategory]] ?: _sidebar;
}

// The view the keyboard reaches first in `page`, in the window's reading order (top to bottom, then leading to trailing); nil: none.
- (NSView *)firstKeyViewIn:(NSView *)page {
    if (!page) return nil;
    [_view layoutSubtreeIfNeeded];
    NSView *first = nil;
    NSRect firstAt = NSZeroRect;
    std::function<void(NSView *)> walk = [&](NSView *v) {
        if (v.hidden) return;
        if (v != page && v.canBecomeKeyView) {
            NSRect at = [v convertRect:v.bounds toView:nil];
            if (!first || NSMaxY(at) > NSMaxY(firstAt) + 0.5 || (std::fabs(NSMaxY(at) - NSMaxY(firstAt)) <= 0.5 && NSMinX(at) < NSMinX(firstAt)))
                first = v, firstAt = at;
            return;
        }
        for (NSView *sub in v.subviews) walk(sub);
    };
    walk(page);
    return first;
}

- (ADIFStationPage *)station {
    return (ADIFStationPage *)_pages[@"station"];
}

- (ADIFEditorPage *)editor {
    return (ADIFEditorPage *)_pages[@"editor"];
}

- (ADIFLintingPage *)linting {
    return (ADIFLintingPage *)_pages[@"linting"];
}

- (ADIFGeneralPage *)general {
    return (ADIFGeneralPage *)_pages[@"general"];
}

- (ADIFQsoDataPage *)qsoData {
    return (ADIFQsoDataPage *)_pages[@"data"];
}

- (ADIFPotaPage *)pota {
    return (ADIFPotaPage *)_pages[@"pota"];
}

- (ADIFMapPage *)map {
    return (ADIFMapPage *)_pages[@"map"];
}

- (ADIFMapDisplayPage *)mapDisplay {
    return (ADIFMapDisplayPage *)_pages[@"map-display"];
}

- (ADIFAccountsPage *)accounts {
    return (ADIFAccountsPage *)_pages[@"accounts"];
}

- (ADIFApplicationsPage *)applications {
    return (ADIFApplicationsPage *)_pages[@"applications"];
}

- (ADIFSyncPage *)sync {
    return (ADIFSyncPage *)_pages[@"sync"];
}

- (ADIFSpotSourcesPage *)spotSources {
    return (ADIFSpotSourcesPage *)_pages[@"spot-sources"];
}

- (NSScrollView *)scroll {
    return _settingsScroll;
}

// A page shown, by its key or an older one (R19: an old key's page, at the group its settings are in now).
- (void)selectCategory:(NSString *)name {
    NSString *key = settingspage::pageFor(name);
    if (!key) return;
    [self page:key];
    // POTA Parks belongs to both Data and POTA: its one card goes to the page shown (Data's last, POTA's first).
    if ([key isEqualToString:@"data"] || [key isEqualToString:@"pota"]) {
        NSView *parks = [self groupNamed:@"settings.pota"];
        NSStackView *page = _categoryPages[key];
        if (parks && page && parks.superview != page) {
            if ([parks.superview isKindOfClass:NSStackView.class]) [(NSStackView *)parks.superview removeArrangedSubview:parks];
            [parks removeFromSuperview];
            if ([key isEqualToString:@"data"]) [page addArrangedSubview:parks];
            else [page insertArrangedSubview:parks atIndex:0];
            [parks.widthAnchor constraintEqualToAnchor:page.widthAnchor].active = YES;
        }
    }
    [self chooseCategory:key];
    settings::settingsPage.set(ADIFStd(key));  // shown again when Settings next opens, after a relaunch too
    [_settingsScroll layoutSubtreeIfNeeded];
    [_settingsScroll.contentView scrollToPoint:NSZeroPoint];
    [_settingsScroll reflectScrolledClipView:_settingsScroll.contentView];
    if (NSString *group = settingspage::groupFor(name)) {  // in view, the keyboard in no field above it
        [self openGroup:group];
        [_view.window makeFirstResponder:nil];
    }
}

// The page chosen: its row selected in the sidebar, its name in the heading, its view the one shown (once made).
- (void)chooseCategory:(NSString *)key {
    NSUInteger index = [_categoryKeys indexOfObject:key];
    _selectedCategory = _categoryKeys[index];
    for (NSString *candidate in _categoryKeys) _categoryPages[candidate].hidden = ![candidate isEqualToString:key];
    NSInteger row = [_sidebar rowForItem:_selectedCategory];
    if (row >= 0 && _sidebar.selectedRow != row) {
        _following = YES;
        [_sidebar selectRowIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)row] byExtendingSelection:NO];
        _following = NO;
    }
    _categoryTitle.stringValue = T(_categoryTitles[index]);
    _categoryTile.symbol = _categorySymbols[index];
    _categoryDescription.stringValue = _categoryDescriptions[key] ?: @"";
    [self titleWindow];
}

// The window titled by the page it shows (HIG, Settings: "Update the window's title to reflect the currently visible pane"), so the
// title bar and Mission Control name the page; the Window menu names the window as ADIF Lint's Settings among Nextpad++'s own.
- (void)titleWindow {
    if (!_window || !_selectedCategory) return;
    _window.title = T(_categoryTitles[[_categoryKeys indexOfObject:_selectedCategory]]);
    if (_window.visible && !_window.excludedFromWindowsMenu) [NSApp changeWindowsItem:_window title:T(@"ADIF Lint Settings") filename:NO];
}

// Zoom is dimmed; a double click on the title bar, which zooms by the system's setting, does nothing either.
- (BOOL)windowShouldZoom:(NSWindow *)window toFrame:(NSRect)newFrame {
    return NO;
}

#pragma mark - The sidebar

// Its items are the page table's groups and keys themselves (the outline view knows an item by the object): a heading for each
// group, its pages under it, always open.
- (BOOL)isGroup:(id)item {
    return [_groupTitles indexOfObjectIdenticalTo:item] != NSNotFound;
}

- (NSInteger)outlineView:(NSOutlineView *)outlineView numberOfChildrenOfItem:(id)item {
    return !item ? (NSInteger)_groupTitles.count : [self isGroup:item] ? (NSInteger)_groupPages[item].count : 0;
}

- (id)outlineView:(NSOutlineView *)outlineView child:(NSInteger)index ofItem:(id)item {
    return item ? _groupPages[item][(NSUInteger)index] : _groupTitles[(NSUInteger)index];
}

- (BOOL)outlineView:(NSOutlineView *)outlineView isItemExpandable:(id)item {
    return [self isGroup:item];
}

- (BOOL)outlineView:(NSOutlineView *)outlineView shouldSelectItem:(id)item {
    return ![self isGroup:item];
}

- (BOOL)outlineView:(NSOutlineView *)outlineView shouldShowOutlineCellForItem:(id)item {
    return NO;
}

- (BOOL)outlineView:(NSOutlineView *)outlineView shouldCollapseItem:(id)item {
    return NO;
}

- (NSView *)outlineView:(NSOutlineView *)outlineView viewForTableColumn:(NSTableColumn *)column item:(id)item {
    if ([self isGroup:item]) {
        NSTableCellView *heading = [outlineView makeViewWithIdentifier:@"settings.group" owner:self];
        if (!heading) {
            heading = [[NSTableCellView alloc] initWithFrame:NSZeroRect];
            heading.identifier = @"settings.group";
            NSTextField *title = [NSTextField labelWithString:@""];
            title.translatesAutoresizingMaskIntoConstraints = NO;
            title.font = theme::small(NSFontWeightBold);
            title.textColor = NSColor.secondaryLabelColor;
            title.lineBreakMode = NSLineBreakByTruncatingTail;
            [title setContentCompressionResistancePriority:200 forOrientation:NSLayoutConstraintOrientationHorizontal];
            [heading addSubview:title];
            [NSLayoutConstraint activateConstraints:@[
                [title.leadingAnchor constraintEqualToAnchor:heading.leadingAnchor constant:2],
                [title.trailingAnchor constraintLessThanOrEqualToAnchor:heading.trailingAnchor constant:-2],
                [title.centerYAnchor constraintEqualToAnchor:heading.centerYAnchor],
            ]];
            heading.textField = title;
        }
        heading.textField.stringValue = T(item);
        return heading;
    }
    NSUInteger index = [_categoryKeys indexOfObject:item];
    if (index == NSNotFound) return nil;
    NSString *key = _categoryKeys[index];
    ADIFSettingsSidebarCell *cell = [outlineView makeViewWithIdentifier:[@"settings.nav." stringByAppendingString:key] owner:self];
    if (!cell) cell = [[ADIFSettingsSidebarCell alloc] initWithKey:key];
    NSImage *symbol = [NSImage imageWithSystemSymbolName:_categorySymbols[index] accessibilityDescription:nil];
    cell.imageView.image = [symbol imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:kSidebarSymbolSize
                                                                                                                weight:NSFontWeightRegular]];
    cell.imageView.contentTintColor = nil;  // the sidebar's own: the accent colour (HIG, Sidebars), white on the selection
    cell.textField.stringValue = T(_categoryTitles[index]);
    cell.subtitleField.stringValue = _subtitles[key] ?: @"";
    cell.subtitleField.hidden = !_subtitles[key].length;
    return cell;
}

// Station's row holds two lines (its callsign and grid under its name).
- (CGFloat)outlineView:(NSOutlineView *)outlineView heightOfRowByItem:(id)item {
    return ![self isGroup:item] && _subtitles[item].length ? outlineView.rowHeight + 14 : outlineView.rowHeight;
}

- (BOOL)outlineView:(NSOutlineView *)outlineView isGroupItem:(id)item {
    return [self isGroup:item];
}

// Type-select finds a page by its name, not its second line.
- (NSString *)outlineView:(NSOutlineView *)outlineView typeSelectStringForTableColumn:(NSTableColumn *)column item:(id)item {
    NSUInteger index = [_categoryKeys indexOfObject:item];
    return index == NSNotFound ? nil : T(_categoryTitles[index]);
}

// A row chosen (a click, the arrow keys, type-select): its page shown.
- (void)outlineViewSelectionDidChange:(NSNotification *)notification {
    if (_following) return;
    id item = [_sidebar itemAtRow:_sidebar.selectedRow];
    if ([_categoryKeys indexOfObjectIdenticalTo:item] != NSNotFound && item != _selectedCategory) [self selectCategory:item];
}

- (void)controlTextDidChange:(NSNotification *)notification {
    if (notification.object == _searchField) [self listResults];
}

#pragma mark - Search

// The search field: Down goes into the results; Return takes the first (its action, searchSettings:).
- (BOOL)control:(NSControl *)control textView:(NSTextView *)textView doCommandBySelector:(SEL)command {
    if (control != _searchField || command != @selector(moveDown:) || _resultsScroll.hidden || !_found.size()) return NO;
    [_results selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
    [_results scrollRowToVisible:0];
    [_view.window makeFirstResponder:_results];
    return YES;
}

// The query's results in the sidebar's place; none, or no query, the sidebar again (with "No matching settings." for none).
- (void)listResults {
    NSString *query = [_searchField.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    _found = settingssearch::find(query);
    [_results reloadData];
    bool listed = query.length && !_found.empty();
    _resultsScroll.hidden = !listed;
    _sidebarScroll.hidden = listed;
    _searchFeedback.stringValue = query.length && _found.empty() ? T(@"No matching settings.") : @"";
    _searchFeedback.hidden = !query.length || !_found.empty();
}

// The list put away, the sidebar back.
- (void)closeResults {
    _resultsScroll.hidden = YES;
    _sidebarScroll.hidden = NO;
}

// A result chosen: its page shown (made if need be), the control in view and the keyboard on it; the sidebar back, the page chosen
// in it.
- (void)chooseResult:(const settingssearch::Result &)r {
    [self closeResults];
    [self selectCategory:r.page];
    ADIFSettingsPage *page = _pages[r.page];
    NSView *control = r.control ? [self viewIdentified:r.control in:page.view] : nil;
    [page revealMatch:control];  // its page shows it (a source's setting opens its card)
    _searchFeedback.stringValue = T(@"Showing matching setting.");
    _searchFeedback.hidden = NO;
    if (!control) return;
    [_settingsScroll layoutSubtreeIfNeeded];
    [control scrollRectToVisible:control.bounds];
    if (control.acceptsFirstResponder && !control.hiddenOrHasHiddenAncestor) [_view.window makeFirstResponder:control];
}

- (NSView *)viewIdentified:(NSString *)ident in:(NSView *)view {
    NSRange slash = [ident rangeOfString:@"/"];  // a card's own control: the card, then the control in it
    if (slash.location != NSNotFound) {
        NSView *card = [self viewIdentified:[ident substringToIndex:slash.location] in:view];
        return card ? [self viewIdentified:[ident substringFromIndex:NSMaxRange(slash)] in:card] : nil;
    }
    if ([view.identifier isEqualToString:ident]) return view;
    for (NSView *sub in view.subviews)
        if (NSView *found = [self viewIdentified:ident in:sub]) return found;
    return nil;
}

// The search field's action (Return, the search button, its clear button): the first result taken; none, "No matching settings.".
- (void)searchSettings:(id)sender {
    NSString *query = [_searchField.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    [self closeResults];
    if (!query.length) {
        _searchFeedback.stringValue = @"";
        _searchFeedback.hidden = YES;
        return;
    }
    _found = settingssearch::find(query);
    if (_found.empty()) {
        _searchFeedback.stringValue = T(@"No matching settings.");
        _searchFeedback.hidden = NO;
        return;
    }
    [self chooseResult:_found.front()];
}

// What search finds for `query`, as the list shows it: each result's page and control (the harness's, for its checks).
- (NSArray<NSArray<NSString *> *> *)settingsResultsFor:(NSString *)query {
    NSMutableArray *out = [NSMutableArray array];
    for (const settingssearch::Result &r : settingssearch::find(query)) [out addObject:@[ r.page, r.control ?: @"", r.title, r.place ]];
    return out;
}

// Each page's search table as search reads it: its page, the control (or group) it reveals, its title, its placeholder and its
// keywords, in the language shown (the harness's, to check each table against its page).
- (NSArray<NSArray<NSString *> *> *)settingsSearchTables {
    NSMutableArray *out = [NSMutableArray array];
    for (const settingspage::Entry &p : settingspage::all()) {
        settingssearch::Entries entries = [p.page searchEntries];
        for (const settingssearch::Entry &e : entries) {
            NSString *title = !e.translated ? e.title : e.colon ? TF(@"{label}:", @{@"label" : T(e.title)}) : T(e.title);
            [out addObject:@[ p.key, e.control ?: e.group ?: @"", title ?: @"", e.hint ? T(e.hint) : @"", e.keywords ? T(e.keywords) : @"" ]];
        }
    }
    return out;
}

#pragma mark - The results list

- (NSScrollView *)resultsList {
    _results = [[ADIFSettingsResultsTable alloc] initWithFrame:NSZeroRect];
    _results.identifier = @"settings.search.results";
    _results.style = NSTableViewStyleSourceList;
    _results.headerView = nil;
    _results.rowHeight = 38;
    _results.intercellSpacing = NSMakeSize(0, 2);
    _results.backgroundColor = NSColor.clearColor;
    _results.accessibilityLabel = T(@"Search results");
    NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:@"result"];
    column.resizingMask = NSTableColumnAutoresizingMask;
    [_results addTableColumn:column];
    _results.columnAutoresizingStyle = NSTableViewUniformColumnAutoresizingStyle;
    _results.dataSource = (id<NSTableViewDataSource>)self;
    _results.delegate = (id<NSTableViewDelegate>)self;
    _results.target = self;
    _results.action = @selector(resultClicked:);
    __weak ADIFSettingsWindow *weakSelf = self;
    _results.onChoose = ^(NSInteger row) {
        ADIFSettingsWindow *me = weakSelf;
        if (me && row >= 0 && (size_t)row < me->_found.size()) [me chooseResult:me->_found[(size_t)row]];
    };
    _results.onLeave = ^{
        ADIFSettingsWindow *me = weakSelf;
        if (!me) return;
        [me->_results deselectAll:nil];
        [me->_view.window makeFirstResponder:me->_searchField];
    };
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    scroll.identifier = @"settings.search.list";
    scroll.documentView = _results;
    scroll.hasVerticalScroller = YES;
    scroll.autohidesScrollers = YES;
    scroll.drawsBackground = NO;
    scroll.borderType = NSNoBorder;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.hidden = YES;
    return scroll;
}

- (void)resultClicked:(id)sender {
    NSInteger row = _results.clickedRow;
    if (row >= 0 && (size_t)row < _found.size()) [self chooseResult:_found[(size_t)row]];
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView {
    return (NSInteger)_found.size();
}

// A row: the setting's title, and its page and group under it in the secondary colour; VoiceOver reads both.
- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    NSTableCellView *cell = [tableView makeViewWithIdentifier:@"settings.search.result" owner:self];
    NSTextField *title, *place;
    if (!cell) {
        cell = [[NSTableCellView alloc] initWithFrame:NSZeroRect];
        cell.identifier = @"settings.search.result";
        title = [NSTextField labelWithString:@""];
        title.font = [NSFont systemFontOfSize:13];
        title.lineBreakMode = NSLineBreakByTruncatingTail;
        title.tag = 1;
        place = [NSTextField labelWithString:@""];
        place.font = [NSFont systemFontOfSize:11];
        place.textColor = NSColor.secondaryLabelColor;
        place.lineBreakMode = NSLineBreakByTruncatingTail;
        place.tag = 2;
        NSStackView *lines = [NSStackView stackViewWithViews:@[ title, place ]];
        lines.orientation = NSUserInterfaceLayoutOrientationVertical;
        lines.alignment = NSLayoutAttributeLeading;
        lines.spacing = 1;
        lines.translatesAutoresizingMaskIntoConstraints = NO;
        for (NSTextField *f in @[ title, place ]) [f setContentCompressionResistancePriority:200 forOrientation:NSLayoutConstraintOrientationHorizontal];
        [cell addSubview:lines];
        [NSLayoutConstraint activateConstraints:@[
            [lines.leadingAnchor constraintEqualToAnchor:cell.leadingAnchor constant:6],
            [lines.trailingAnchor constraintLessThanOrEqualToAnchor:cell.trailingAnchor constant:-6],
            [lines.centerYAnchor constraintEqualToAnchor:cell.centerYAnchor],
        ]];
        cell.textField = title;
    }
    title = (NSTextField *)[cell viewWithTag:1];
    place = (NSTextField *)[cell viewWithTag:2];
    const settingssearch::Result &r = _found[(size_t)row];
    title.stringValue = r.title ?: @"";
    place.stringValue = r.place ?: @"";
    cell.toolTip = r.place;
    cell.accessibilityLabel = TF(@"{setting}, {place}", @{@"setting" : r.title ?: @"", @"place" : r.place ?: @""});
    return cell;
}

// The page a group is on, from the pages' search tables: no page made to find it.
- (NSString *)categoryForGroup:(NSString *)ident {
    return settingssearch::pageOf(ident);
}

- (void)showWelcome {
    NSTextField *welcome = ((ADIFStationPage *)[self page:@"station"]).welcome;
    welcome.hidden = NO;
    [self selectCategory:@"station"];
    [_view.window makeFirstResponder:self.station.stationCall];
    [welcome scrollRectToVisible:welcome.bounds];
}

- (void)openGroup:(NSString *)ident {
    NSString *category = [self categoryForGroup:ident];
    if (category) [self selectCategory:category];
    [_view layoutSubtreeIfNeeded];
    NSView *group = [self groupNamed:ident];
    if (group) {
        [_settingsScroll layoutSubtreeIfNeeded];
        [group scrollRectToVisible:group.bounds];
    }
}

// What each group's heading says is set in it, at a glance: each page made says its own groups', in the sidebar's order; Station's
// line in the sidebar from the settings while its page isn't made.
- (void)summarize {
    SIGNPOST_INTERVAL(signposts::settings(), "summarize");
    if (!_pages) return;
    for (NSString *key in _categoryKeys) [_pages[key] summarizeGroups];
    if (!_pages[@"station"])
        [self setSubtitle:[ADIFStationPage summaryOfCall:ADIFString(settings::stationCall.get()) grid:ADIFString(settings::stationGrid.get())]
                   ofPage:@"station"];
}

// A second line under a page's name in the sidebar: Station's callsign and grid (its summarizeGroups).
- (void)setSubtitle:(NSString *)subtitle ofPage:(NSString *)key {
    NSUInteger index = [_categoryKeys indexOfObject:key];
    if (index == NSNotFound || [_subtitles[key] ?: @"" isEqualToString:subtitle ?: @""]) return;
    _subtitles[key] = subtitle;
    NSInteger row = [_sidebar rowForItem:_categoryKeys[index]];
    if (row < 0) return;
    _following = YES;  // the row made again keeps its selection
    [_sidebar reloadItem:_categoryKeys[index]];
    [_sidebar noteHeightOfRowsWithIndexesChanged:[NSIndexSet indexSetWithIndex:(NSUInteger)row]];
    _following = NO;
}

// What is saved, read again into the pages made (R8; one made later is filled when it is), each account card once; the statuses
// asked for again.
- (void)refresh {
    SIGNPOST_INTERVAL(signposts::settings(), "refresh");
    settingsstatus::request();
    [self.accounts beginPass];
    [self.spotSources fillSpots];
    [self.accounts reloadAccountFields];
    [self.accounts rebuildAccounts];
    if (!self.accounts) spotfeeds::accountsChanged();  // as the Accounts page's rebuild tells the spot feeds, at each open
    [self.station rebuildProfiles];
    [self summarize];
    [self.accounts endPass];
}

// A status snapshot in: the pages made that show it read it again (an account's username only where nothing was typed over it).
- (void)statusArrived {
    SIGNPOST_INTERVAL(signposts::settings(), "statusArrived");
    [self.accounts beginPass];
    [self.accounts statusArrived];
    [self.station statusArrived];
    if (!self.accounts) [self.spotSources accountsChanged];  // the Accounts page's rebuild tells it otherwise
    [self summarize];
    [self.accounts endPass];
}

- (void)showSource:(NSInteger)source {
    if (source == -7) {  // Map Display, from the Map's button: its page alone shown again (refresh rebuilds every account and profile card)
        [self selectCategory:@"map-display"];
        [self.mapDisplay summarizeGroups];
        [self focusSetting:self.mapDisplay.firstControl];
        return;
    }
    [self refresh];
    if (source == -3) {  // country data
        [self openGroup:@"settings.country"];
        [self focusSetting:self.qsoData.countryUpdate];
        return;
    }
    if (source == -4) {  // spots
        [self openGroup:@"settings.spots"];
        [self focusSetting:self.spotSources.spotsView];
        return;
    }
    if (source == -5) {  // applications
        [self openGroup:@"settings.applications"];
        [self focusSetting:self.applications.appsView];
        return;
    }
    if (source == -6) {  // Sync
        [self openGroup:@"settings.sync"];
        [self.sync rebuildSyncCards];
        [self.sync fillSyncStatus];
        [self focusSetting:self.sync.syncView];
        return;
    }
    const Integration *in = source >= 0 ? integrations::forLegacySource((int)source) : nullptr;
    if (in) [(ADIFAccountsPage *)[self page:@"accounts"] showIntegration:ADIFString(in->id)];
}

// A setting by its identifier (a group's, or a control's: R18), shown as a search result is: its page, the control in view with the
// keyboard on it, or the group; or a page by its key, or an older one (R19). NO: no page's table has it, and no page is called so.
- (BOOL)showSetting:(NSString *)ident {
    NSString *key = settingssearch::pageOf(ident);
    if (!key) {
        if (!settingspage::pageFor(ident)) return NO;
        [self selectCategory:ident];
        return YES;
    }
    [self selectCategory:key];
    ADIFSettingsPage *page = _pages[key];
    NSView *control = [self viewIdentified:ident in:page.view];
    if ([page groupNamed:ident] || !control) {
        [self openGroup:ident];
        return YES;
    }
    [page revealMatch:control];
    [_settingsScroll layoutSubtreeIfNeeded];
    [control scrollRectToVisible:control.bounds];
    if (control.acceptsFirstResponder && !control.hiddenOrHasHiddenAncestor) [_view.window makeFirstResponder:control];
    return YES;
}

- (void)focusSetting:(NSView *)view {
    if (!view) return;
    [_view.window makeFirstResponder:view];
    [_settingsScroll layoutSubtreeIfNeeded];
    [view scrollRectToVisible:view.bounds];
}

- (NSWindow *)madeWindow {
    return _window;
}

#pragma mark - The tests' interface

// The harness reaches these through the runtime (as it reaches search: settingsResultsFor:); no header names them.

// Settings as it was before its first open: its window closed and dropped with its pages (a section in a panel of its own is the
// caller's to close first); with `statuses`, the session's status snapshot dropped too.
+ (void)forgetForTests:(BOOL)statuses {
    settingswindow::forget();
    if (statuses) settingsstatus::forget();
}

// A deep link, by name, as its caller makes it: "settings:<source>" (openSettings), "account:<id>", "profiles:<name>",
// "facts:<name>", "welcome" (the first run's: openSettings(-1), then showWelcome), "setting:<ident>" (showSetting), "spotSources",
// "station" (the section panels), "closePanels" (both closed); and "remember:<key>", the page shown last as an older build kept it
// (settingsPage), for a Settings made after.
+ (void)openForTests:(NSString *)link {
    NSRange colon = [link rangeOfString:@":"];
    NSString *kind = colon.location == NSNotFound ? link : [link substringToIndex:colon.location];
    std::string arg = colon.location == NSNotFound ? std::string() : ADIFStd([link substringFromIndex:NSMaxRange(colon)]);
    if ([kind isEqualToString:@"settings"]) settingswindow::openSettings(std::atol(arg.c_str()));
    else if ([kind isEqualToString:@"account"]) settingswindow::openAccount(arg);
    else if ([kind isEqualToString:@"profiles"]) settingswindow::openProfiles(arg, false);
    else if ([kind isEqualToString:@"facts"]) settingswindow::openProfiles(arg, true);
    else if ([kind isEqualToString:@"setting"]) settingswindow::showSetting(arg);
    else if ([kind isEqualToString:@"spotSources"]) settingswindow::openSpotSources();
    else if ([kind isEqualToString:@"station"]) settingswindow::openStation();
    else if ([kind isEqualToString:@"closePanels"]) settingswindow::closeSpotSources(), settingswindow::closeStation();
    else if ([kind isEqualToString:@"remember"]) settings::settingsPage.set(arg);
    else if ([kind isEqualToString:@"welcome"]) {
        settingswindow::openSettings(-1);
        settingswindow::showWelcome();
    }
}

// The pages made, in the sidebar's order (their keys); none before Settings is made.
+ (NSArray<NSString *> *)madePagesForTests {
    ADIFSettingsWindow *made = settingswindow::settings();
    NSMutableArray *keys = [NSMutableArray array];
    for (NSString *key in made ? made->_categoryKeys : @[])
        if (made->_pages[key]) [keys addObject:key];
    return keys;
}

// The window round Settings, made the first time it is asked for (settingswindow::settingsWindow()).
- (NSWindow *)window {
    NSWindow *w = _window;
    if (w) return w;
    SIGNPOST_INTERVAL(signposts::settings(), "makeWindow");
    w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, kWindowWidth, 700)
                                    styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable
                                      backing:NSBackingStoreBuffered
                                        defer:NO];
    _window = w;
    w.identifier = @"settings.window";
    w.releasedWhenClosed = NO;
    w.tabbingMode = NSWindowTabbingModeDisallowed;
    _split.view.frame = NSMakeRect(0, 0, kWindowWidth, 700);
    w.contentViewController = _split;
    // One width: the window opens at it and can't be made narrower, and every page is laid out to fit it, so none widens the window
    // when it is first shown. It stays resizable: a long page (Accounts, Map Display) scrolls, and a taller window shows more of
    // it. No minimise, and zoom dimmed, as HIG has a settings window ("Dim a settings window's minimize and maximize buttons",
    // Settings); zoom is no full screen either.
    w.contentMinSize = NSMakeSize(kWindowWidth, 420);
    [_split.view.widthAnchor constraintGreaterThanOrEqualToConstant:kWindowWidth].active = YES;  // a content view controller's view sizes the window
    [w setContentSize:NSMakeSize(kWindowWidth, 700)];
    w.collectionBehavior = NSWindowCollectionBehaviorFullScreenNone;
    [w standardWindowButton:NSWindowZoomButton].enabled = NO;
    w.delegate = self;  // windowShouldZoom:toFrame:, for a double click on the title bar
    [w center];
    [self titleWindow];
    // Shown (AppKit lists it in the Window menu by its title then), the Window menu's name again.
    __weak ADIFSettingsWindow *weakSelf = self;
    ui::observe(NSWindowDidBecomeKeyNotification, w, self, ^(NSNotification *) { [weakSelf titleWindow]; });
    theme::host(w);
    return w;
}

@end

namespace settingswindow {

static ADIFSettingsWindow *gSettings;  // made once, by ensureSettings

ADIFSettingsWindow *settings() { return gSettings; }

void forget() {
    NSWindow *w = gSettings.madeWindow;
    [w orderOut:nil];
    w.identifier = nil;  // not Settings' any more, while AppKit still lists it
    gSettings = nil;
}

// ADIF Lint Settings: made once (no page yet), with what they say now: set in each page made, kept for each page not made yet.
void ensureSettings() {
    if (!gSettings) {
        gSettings = [[ADIFSettingsWindow alloc] init];
        NSString *spotsTip = T(@"Spot Configuration in a panel of its own, beside the spots or as a tab in the Operating Console");
        [gSettings forPage:@"spot-sources" set:@"offerPanel" by:^(ADIFSpotSourcesPage *p) { [p offerPanel:@"settings.spots" tip:spotsTip]; }];
        NSString *stationTip = T(@"Your Station in a panel of its own, beside New QSO or as a tab in the Operating Console");
        [gSettings forPage:@"station" set:@"offerPanel" by:^(ADIFStationPage *p) { [p offerPanel:@"settings.station" tip:stationTip]; }];
        // The applications' list read at Settings' first open, as when every page was made with the window: its one-time move of
        // Monitor's older settings is kept then (applicationsMoved), whether or not Applications is shown.
        (void)applications::instances();
    }
    NSString *country = ADIFCountryDataStatus(), *lotw = ADIFLotwUsersStatus(), *iota = ADIFIotaGroupsStatus(), *pota = ADIFPotaParksStatus();
    [gSettings forPage:@"data" set:@"country" by:^(ADIFQsoDataPage *p) { [p setCountryStatus:country ok:YES]; }];
    [gSettings forPage:@"data" set:@"lotw" by:^(ADIFQsoDataPage *p) { [p setLotwUsersStatus:lotw ok:YES]; }];
    [gSettings forPage:@"data" set:@"iota" by:^(ADIFQsoDataPage *p) { [p setIotaStatus:iota ok:YES]; }];
    [gSettings forPage:@"pota" set:@"pota" by:^(ADIFPotaPage *p) { [p setPotaStatus:pota ok:YES]; }];
    NSString *call = ADIFString(settings::stationCall.get()), *grid = ADIFString(settings::stationGrid.get()), *folder = ADIFString(settings::logsFolder.get());
    [gSettings forPage:@"station" set:@"station" by:^(ADIFStationPage *p) { [p setStationCall:call grid:grid logsFolder:folder]; }];
    if (!gSettings.station) [gSettings summarize];  // as the station's being set would: Station's line in the sidebar
    refreshSettingsOptions();
    BOOL offline = ADIFOffline();
    [gSettings forPage:@"general" set:@"offline" by:^(ADIFGeneralPage *p) { [p setOffline:offline]; }];
    NSString *language = ADIFString(settings::uiLanguage.get());
    [gSettings forPage:@"general" set:@"language" by:^(ADIFGeneralPage *p) { [p setLanguage:language]; }];
    NSString *version = ADIFString(settings::adifVersion.get());
    [gSettings forPage:@"linting" set:@"version chosen" by:^(ADIFLintingPage *p) { [p setAdifVersion:version]; }];
    refreshMapDetail();
}

NSWindow *settingsWindow() {
    if (gSettings.madeWindow) return gSettings.madeWindow;
    SIGNPOST_INTERVAL(signposts::settings(), "settingsWindow");
    ensureSettings();
    return [gSettings window];
}

// The window, about to be shown: its page chosen made first (Station at first), so that the window shows a page as it comes up and,
// shown the first time, puts the keyboard in that page's first field as AppKit does; a deep link then chooses its own.
static NSWindow *shownWindow() {
    NSWindow *w = settingsWindow();
    [gSettings showChosenPage];
    return w;
}

void openSettings(NSInteger source) {
    const std::string sourceName = std::to_string((long)source);
    SIGNPOST_INTERVAL_FOR(signposts::settings(), "openSettings", sourceName.c_str());
    if (source == -4 && spotSourcesShown()) return openSpotSources();  // the Spots section is in its own panel
    NSWindow *w = shownWindow();
    [w makeKeyAndOrderFront:nil];
    [gSettings showSource:source];
}

bool showSetting(const std::string &ident) {
    SIGNPOST_INTERVAL_FOR(signposts::settings(), "showSetting", ident.c_str());
    NSString *name = ADIFString(ident);
    if (!settingssearch::pageOf(name) && !settingspage::pageFor(name)) return false;
    NSWindow *w = shownWindow();
    [w makeKeyAndOrderFront:nil];
    [gSettings refresh];
    [gSettings showSetting:name];
    return true;
}

void refreshSettingsOptions() {
    if (!gSettings) return;
    BOOL validate = settings::autoValidate.get(), colour = settings::colour.get(), autocomplete = settings::autocomplete.get(),
         characters = settings::countCharacters.get();
    [gSettings forPage:@"editor" set:@"editing" by:^(ADIFEditorPage *p) {
        [p setEditorValidate:validate colour:colour autocomplete:autocomplete characters:characters];
    }];
    BOOL adx = settings::checkAdx.get(), onOpen = settings::checkLogOnOpen.get(), panel = adifhost::recordPanelShown();
    [gSettings forPage:@"linting" set:@"adx" by:^(ADIFLintingPage *p) { [p setAdxCheck:adx]; }];
    [gSettings forPage:@"linting" set:@"check on open" by:^(ADIFLintingPage *p) { [p setCheckLogOnOpen:onOpen]; }];
    [gSettings forPage:@"editor" set:@"record panel" by:^(ADIFEditorPage *p) { [p setRecordPanel:panel]; }];
}

// Settings → Map Detail: the regions to choose from, and the ones downloaded; worked out when its page is made, if it isn't.
void refreshMapDetail() {
    [gSettings forPage:@"map" set:@"mapDetail" by:^(ADIFMapPage *page) {
        std::array<double, 4> box{};
        NSMutableArray *choices = [NSMutableArray array], *levels = [NSMutableArray array], *have = [NSMutableArray array];
        for (const mapdetail::Choice &c : mapdetail::choices(mapdetail::shownArea(&box))) [choices addObject:@[ @(c.id.c_str()), @(c.name.c_str()) ]];
        for (const mapdetail::Level &l : mapdetail::levels())
            [levels addObject:@[ @(l.zoom), @(tr(l.title).c_str()), @(tr(l.word).c_str()), @(tr(l.what).c_str()) ]];
        for (const mapdetail::Region &r : mapdetail::regions()) {
            const mapdetail::Level *level = mapdetail::levelAt(r.maxZoom);
            NSString *summary = level ? TF(@"{level}: {name}", @{@"level" : @(tr(level->word).c_str()), @"name" : @(tr(level->name).c_str())}) : @"";
            NSString *size = [NSByteCountFormatter stringFromByteCount:(long long)r.bytes countStyle:NSByteCountFormatterCountStyleFile];
            NSBezierPath *outline = mapdetail::outlinePath(r);
            [have addObject:@[ @(r.path.c_str()), @(r.name.c_str()), summary, size, outline ?: [NSNull null] ]];
        }
        [page setMapDetailChoices:choices levels:levels installed:have];
    }];
}

void offlineChanged() {
    BOOL offline = ADIFOffline();
    [gSettings forPage:@"general" set:@"offline" by:^(ADIFGeneralPage *p) { [p setOffline:offline]; }];
}

void recordPanelChanged(bool shown) {
    [gSettings forPage:@"editor" set:@"record panel" by:^(ADIFEditorPage *p) { [p setRecordPanel:shown]; }];
}

void adifVersionChosen(const std::string &choice) {
    NSString *version = ADIFString(choice);
    [gSettings forPage:@"linting" set:@"version chosen" by:^(ADIFLintingPage *p) { [p setAdifVersion:version]; }];
}

void adifVersionsChanged() {
    [gSettings forPage:@"linting" set:@"versions known" by:^(ADIFLintingPage *p) { [p refreshAdifVersions]; }];
}

void languageChanged() {
    NSString *language = ADIFString(settings::uiLanguage.get());
    [gSettings forPage:@"general" set:@"language" by:^(ADIFGeneralPage *p) { [p setLanguage:language]; }];
}

void showWelcome() { [gSettings showWelcome]; }

void openAccount(const std::string &integration) {
    SIGNPOST_INTERVAL_FOR(signposts::settings(), "openAccount", integration.c_str());
    [shownWindow() makeKeyAndOrderFront:nil];
    [(ADIFAccountsPage *)[gSettings page:@"accounts"] showIntegration:ADIFString(integration)];
}

void openProfiles(const std::string &profile, bool facts) {
    SIGNPOST_INTERVAL_FOR(signposts::settings(), "openProfiles", profile.c_str());
    [shownWindow() makeKeyAndOrderFront:nil];
    [(ADIFStationPage *)[gSettings page:@"station"] showProfile:ADIFString(profile) facts:facts];
}

}  // namespace settingswindow
