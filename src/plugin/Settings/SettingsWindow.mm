// The Settings window: ADIFSettingsWindow (the sidebar, search, the page heading and the page table's pages), the window round it,
// made and kept up to date, and opening it.
#import "Settings/SettingsWindowInternal.h"
#import "Settings/SettingsInternal.h"
#import "Settings/SettingsPage.h"
#import "Settings/Pages/AccountsPage.h"
#import "Settings/Pages/ApplicationsPage.h"
#import "Settings/Pages/EditorPage.h"
#import "Settings/Pages/MapDisplayPage.h"
#import "Settings/Pages/MapPage.h"
#import "Settings/Pages/PotaPage.h"
#import "Settings/Pages/PreferencesPage.h"
#import "Settings/Pages/ProfilesPage.h"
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

#include <array>
#include <string>

using namespace settingsinternal;

// A sidebar category: its symbol, its name (Station adds its callsign and grid under it) and a rounded
// highlight when it is the chosen one. It is still a button, so Tab, Space and VoiceOver work as they do for any button.
@interface ADIFSettingsNavButton : NSButton
@property(nonatomic, strong) NSImage *glyph, *chosenGlyph;  // the symbol in the text colour, and in white on the highlight
@property(nonatomic, copy) NSString *subtitle;              // a second line under the name; empty for none
@end
@implementation ADIFSettingsNavButton
- (void)setState:(NSControlStateValue)state {
    [super setState:state];
    [self setNeedsDisplay:YES];
}
- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    [self setNeedsDisplay:YES];
}
- (void)drawRect:(NSRect)dirtyRect {
    BOOL chosen = self.state == NSControlStateValueOn;
    NSRect pillRect = NSInsetRect(self.bounds, 0, 1);
    NSBezierPath *pill = [NSBezierPath bezierPathWithRoundedRect:pillRect xRadius:8 yRadius:8];
    if (chosen) {
        [NSColor.controlAccentColor setFill];
        [pill fill];
    }
    if (self.window.firstResponder == self) {  // the keyboard's focus ring
        [NSGraphicsContext saveGraphicsState];
        NSSetFocusRingStyle(NSFocusRingOnly);
        [pill fill];
        [NSGraphicsContext restoreGraphicsState];
    }
    NSImage *glyph = chosen ? self.chosenGlyph : self.glyph;
    NSRect glyphRect = NSMakeRect(NSMinX(pillRect) + 12, NSMidY(pillRect) - glyph.size.height / 2, glyph.size.width, glyph.size.height);
    [glyph drawInRect:glyphRect];
    NSDictionary *attributes = @{
        NSFontAttributeName : [NSFont systemFontOfSize:13 weight:NSFontWeightRegular],
        NSForegroundColorAttributeName : chosen ? NSColor.alternateSelectedControlTextColor : NSColor.labelColor
    };
    NSSize size = [self.title sizeWithAttributes:attributes];
    CGFloat x = NSMaxX(glyphRect) + 10;
    if (!self.subtitle.length) {
        [self.title drawAtPoint:NSMakePoint(x, NSMidY(pillRect) - size.height / 2) withAttributes:attributes];
        return;
    }
    NSDictionary *small = @{
        NSFontAttributeName : [NSFont systemFontOfSize:11],
        NSForegroundColorAttributeName : chosen ? [NSColor.alternateSelectedControlTextColor colorWithAlphaComponent:0.8] : NSColor.secondaryLabelColor
    };
    // The name's line is on top, the subtitle under it.
    CGFloat lines = size.height + [self.subtitle sizeWithAttributes:small].height;
    [self.title drawAtPoint:NSMakePoint(x, NSMidY(pillRect) + lines / 2 - size.height) withAttributes:attributes];
    [self.subtitle drawAtPoint:NSMakePoint(x, NSMidY(pillRect) - lines / 2) withAttributes:small];
}

// Drawn in the unflipped coordinates the lines above assume, whatever the view it sits in.
- (BOOL)isFlipped {
    return NO;
}
@end

// The pages, in the order Settings has always built them (summarize asks them in it too), Map Display last, so that the others'
// observers register as they always did. A list of its own until each page is built when it is first shown (G20).
static NSArray<NSString *> *pagesInBuildOrder() {
    return @[ @"station", @"editor", @"application", @"data", @"pota", @"map", @"spot-sources", @"applications", @"sync", @"database", @"accounts",
              @"profiles", @"map-display" ];
}

@implementation ADIFSettingsWindow {
    NSView *_view;  // the view property's: the pages use it too
    NSMutableDictionary<NSString *, NSStackView *> *_categoryPages;
    NSMutableDictionary<NSString *, NSButton *> *_categoryButtons;
    NSMutableDictionary<NSString *, NSString *> *_categoryDescriptions;
    NSArray<NSString *> *_categoryKeys;
    NSArray<NSString *> *_categoryTitles;
    NSString *_selectedCategory;
    NSSearchField *_searchField;
    NSTextField *_searchFeedback, *_categoryTitle, *_categoryDescription;
    NSImageView *_categoryIcon;
    NSArray<NSImage *> *_categoryIcons;
    NSScrollView *_settingsScroll;
    NSView *_settingsDocument;
    NSMutableDictionary<NSString *, ADIFSettingsPage *> *_pages;  // the page table's pages, by key
    NSWindow *_window;                                             // the window round it (window), once made
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _categoryPages = [NSMutableDictionary dictionary];
    _categoryButtons = [NSMutableDictionary dictionary];
    _categoryDescriptions = [NSMutableDictionary dictionary];
    _pages = [NSMutableDictionary dictionary];

    // The pages are built in the order Settings has always built them, so that their observers register in that order: each page
    // table entry's view controller, made with its view (its sections built, its groups registered).
    for (NSString *key in pagesInBuildOrder()) [self makePage:key];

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
    NSMutableArray<NSView *> *pagesInOrder = [NSMutableArray array];

    NSView *root = [[ADIFSettingsDocument alloc] initWithFrame:NSZeroRect];
    root.identifier = @"settings";
    [root.widthAnchor constraintGreaterThanOrEqualToConstant:640].active = YES;
    [root.heightAnchor constraintGreaterThanOrEqualToConstant:420].active = YES;
    NSStackView *sidebar = [NSStackView stackViewWithViews:@[]];
    sidebar.identifier = @"settings.sidebar";
    sidebar.orientation = NSUserInterfaceLayoutOrientationVertical;
    sidebar.detachesHiddenViews = YES;
    sidebar.alignment = NSLayoutAttributeLeading;
    sidebar.spacing = 4;
    sidebar.edgeInsets = NSEdgeInsetsMake(16, 14, 14, 12);
    sidebar.translatesAutoresizingMaskIntoConstraints = NO;
    // The search field is in the window's title bar (ADIFLint.mm), at the top right, as in System Settings.
    _searchField = [[NSSearchField alloc] initWithFrame:NSZeroRect];
    _searchField.translatesAutoresizingMaskIntoConstraints = NO;
    _searchField.placeholderString = T(@"Search Settings");
    _searchField.identifier = @"settings.search";
    _searchField.delegate = self;
    _searchField.target = self;
    _searchField.action = @selector(searchSettings:);
    NSLayoutConstraint *searchWidth = [_searchField.widthAnchor constraintEqualToConstant:220];
    searchWidth.priority = 750;  // the title bar's box gives the field its width; this is its preferred one
    searchWidth.active = YES;
    _searchFeedback = wrapping(@"", NSFont.smallSystemFontSize, theme::faint());
    _searchFeedback.translatesAutoresizingMaskIntoConstraints = NO;
    _searchFeedback.identifier = @"settings.search.feedback";

    // Each category's symbol (the table above), as in System Settings' sidebar; its page heading shows it large in the accent
    // colour.
    NSMutableArray<NSImage *> *icons = [NSMutableArray array];
    for (NSUInteger i = 0; i < symbols.count; ++i) [icons addObject:settingsGlyph(symbols[i], NSColor.controlAccentColor, 30)];
    _categoryIcons = icons;

    for (NSUInteger i = 0; i < _categoryKeys.count; ++i) {
        NSString *key = _categoryKeys[i], *title = _categoryTitles[i];
        ADIFSettingsNavButton *button = [[ADIFSettingsNavButton alloc] initWithFrame:NSZeroRect];
        button.title = T(title);
        button.target = self;
        button.action = @selector(categorySelected:);
        button.buttonType = NSButtonTypeToggle;
        button.bordered = NO;
        button.glyph = settingsGlyph(symbols[i], NSColor.labelColor, 17);
        button.chosenGlyph = settingsGlyph(symbols[i], NSColor.alternateSelectedControlTextColor, 17);
        button.translatesAutoresizingMaskIntoConstraints = NO;
        button.identifier = [@"settings.nav." stringByAppendingString:key];
        button.accessibilityLabel = T(title);
        button.tag = (NSInteger)i;
        [sidebar addArrangedSubview:button];
        [button.widthAnchor constraintEqualToAnchor:sidebar.widthAnchor constant:-26].active = YES;
        [button.heightAnchor constraintEqualToConstant:[key isEqualToString:@"station"] ? 46 : 34].active = YES;
        _categoryButtons[key] = button;

        NSStackView *page = (NSStackView *)_pages[key].view;  // a page view controller's: its sections, stacked by its loadView
        _categoryPages[key] = page;
        [pagesInOrder addObject:page];
    }

    [sidebar addArrangedSubview:_searchFeedback];
    [_searchFeedback.widthAnchor constraintEqualToAnchor:sidebar.widthAnchor constant:-26].active = YES;

    NSStackView *main = [NSStackView stackViewWithViews:@[]];
    main.orientation = NSUserInterfaceLayoutOrientationVertical;
    main.detachesHiddenViews = YES;
    main.alignment = NSLayoutAttributeLeading;
    main.spacing = 14;
    main.edgeInsets = NSEdgeInsetsMake(18, 18, 16, 18);
    main.translatesAutoresizingMaskIntoConstraints = NO;
    // The page's heading: its large icon, then its name and a line about it.
    _categoryIcon = [NSImageView imageViewWithImage:_categoryIcons.firstObject];
    [_categoryIcon.widthAnchor constraintEqualToConstant:32].active = YES;
    [_categoryIcon.heightAnchor constraintEqualToConstant:32].active = YES;
    _categoryTitle = [NSTextField labelWithString:@""];
    _categoryTitle.font = [NSFont systemFontOfSize:24 weight:NSFontWeightBold];
    _categoryDescription = wrapping(@"", NSFont.systemFontSize, theme::faint());
    NSStackView *titles = [NSStackView stackViewWithViews:@[ _categoryTitle, _categoryDescription ]];
    titles.orientation = NSUserInterfaceLayoutOrientationVertical;
    titles.alignment = NSLayoutAttributeLeading;
    titles.spacing = 3;
    titles.detachesHiddenViews = YES;
    NSStackView *heading = [NSStackView stackViewWithViews:@[ _categoryIcon, titles ]];
    heading.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    heading.alignment = NSLayoutAttributeTop;
    heading.spacing = 14;
    [main addArrangedSubview:heading];
    _categoryDescription.hidden = NO;
    [_categoryDescription.widthAnchor constraintEqualToAnchor:main.widthAnchor constant:-(36 + 58)].active = YES;
    // A quiet line between the page's heading and its settings: the system separator, as between a page's sections, so it
    // bounds the content without drawing the eye (it follows the appearance, Night Mode's too).
    NSBox *headingRule = settingsRule();
    headingRule.identifier = @"settings.headingRule";
    [main addArrangedSubview:headingRule];
    [headingRule.widthAnchor constraintEqualToAnchor:main.widthAnchor constant:-36].active = YES;

    _settingsScroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    _settingsScroll.hasVerticalScroller = YES;
    _settingsScroll.autohidesScrollers = YES;
    _settingsScroll.drawsBackground = NO;
    _settingsScroll.borderType = NSNoBorder;
    _settingsScroll.translatesAutoresizingMaskIntoConstraints = NO;
    // A card dragged in Accounts, Spot Sources or Applications and held past the edge scrolls the pages (from a section panel too).
    self.accounts.accountList.scrollView = _settingsScroll;
    self.spotSources.spotsCards.scrollView = _settingsScroll;
    self.applications.appsCards.scrollView = _settingsScroll;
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
    for (NSView *page in pagesInOrder) [pages addArrangedSubview:page];
    [document addSubview:pages];
    for (NSView *page in pages.arrangedSubviews)
        [page.widthAnchor constraintEqualToAnchor:pages.widthAnchor].active = YES;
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

    NSView *divider = [NSView new];
    divider.translatesAutoresizingMaskIntoConstraints = NO;
    divider.wantsLayer = YES;
    divider.layer.backgroundColor = NSColor.separatorColor.CGColor;
    [divider.widthAnchor constraintEqualToConstant:1].active = YES;
    [root addSubview:sidebar];
    [root addSubview:divider];
    [root addSubview:main];
    [NSLayoutConstraint activateConstraints:@[
        [sidebar.leadingAnchor constraintEqualToAnchor:root.leadingAnchor],
        [sidebar.topAnchor constraintEqualToAnchor:root.topAnchor],
        [sidebar.bottomAnchor constraintEqualToAnchor:root.bottomAnchor],
        [sidebar.widthAnchor constraintEqualToConstant:210],
        [divider.leadingAnchor constraintEqualToAnchor:sidebar.trailingAnchor],
        [divider.topAnchor constraintEqualToAnchor:root.topAnchor],
        [divider.bottomAnchor constraintEqualToAnchor:root.bottomAnchor],
        [main.leadingAnchor constraintEqualToAnchor:divider.trailingAnchor],
        [main.trailingAnchor constraintEqualToAnchor:root.trailingAnchor],
        [main.topAnchor constraintEqualToAnchor:root.topAnchor],
        [main.bottomAnchor constraintEqualToAnchor:root.bottomAnchor],
        [main.widthAnchor constraintGreaterThanOrEqualToConstant:360],
    ]];

    _view = root;
    for (NSUInteger i = 0; i < _categoryKeys.count; ++i) {
        NSStackView *page = _categoryPages[_categoryKeys[i]];
        page.identifier = [@"settings.page." stringByAppendingString:_categoryKeys[i]];
        page.accessibilityLabel = T(_categoryTitles[i]);
        _categoryDescriptions[_categoryKeys[i]] = T(descriptions[i]);
    }
    [self refresh];
    // The main button of each reference-data group sits in its heading, beside the status pill.
    [self.qsoData putInHeader:self.qsoData.countryUpdate ofGroup:@"settings.country"];
    [self.pota putInHeader:self.pota.potaUpdate ofGroup:@"settings.pota"];
    [self.qsoData putInHeader:self.qsoData.iotaUpdate ofGroup:@"settings.iota"];
    [self selectCategory:@"station"];
    return self;
}

// A page of the page table made, and its view with it: its sections built, its groups registered.
- (void)makePage:(NSString *)key {
    for (const settingspage::Entry &e : settingspage::all())
        if ([e.key isEqualToString:key] && e.page) {
            ADIFSettingsPage *page = [[e.page alloc] initWithSettings:self];
            _pages[key] = page;
            (void)page.view;
        }
}

// A group by its identifier: the one a page registered.
- (NSStackView *)groupNamed:(NSString *)ident {
    return [[self pageWithGroup:ident] groupNamed:ident];
}

- (ADIFSettingsPage *)pageWithGroup:(NSString *)ident {
    NSString *key = [self categoryForGroup:ident];
    return key ? _pages[key] : nil;
}

- (ADIFStationPage *)station {
    return (ADIFStationPage *)_pages[@"station"];
}

- (ADIFProfilesPage *)profiles {
    return (ADIFProfilesPage *)_pages[@"profiles"];
}

- (ADIFEditorPage *)editor {
    return (ADIFEditorPage *)_pages[@"editor"];
}

- (ADIFPreferencesPage *)preferences {
    return (ADIFPreferencesPage *)_pages[@"application"];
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

- (void)selectCategory:(NSString *)key {
    NSUInteger index = [_categoryKeys indexOfObject:key];
    if (index == NSNotFound) return;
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
    _selectedCategory = key;
    for (NSString *candidate in _categoryKeys) {
        _categoryPages[candidate].hidden = ![candidate isEqualToString:key];
        _categoryButtons[candidate].state = [candidate isEqualToString:key] ? NSControlStateValueOn : NSControlStateValueOff;
    }
    _categoryTitle.stringValue = T(_categoryTitles[index]);
    _categoryIcon.image = _categoryIcons[index];
    _categoryDescription.stringValue = _categoryDescriptions[key] ?: @"";
    [_settingsScroll layoutSubtreeIfNeeded];
    [_settingsScroll.contentView scrollToPoint:NSZeroPoint];
    [_settingsScroll reflectScrolledClipView:_settingsScroll.contentView];
}

- (void)categorySelected:(NSButton *)sender {
    NSString *prefix = @"settings.nav.";
    if ([sender.identifier hasPrefix:prefix]) [self selectCategory:[sender.identifier substringFromIndex:prefix.length]];
}

- (void)controlTextDidChange:(NSNotification *)notification {
    if (notification.object == _searchField) [self searchSettings:_searchField];
}

- (NSView *)matchingSettingInView:(NSView *)view query:(NSString *)query {
    if (!view) return nil;
    NSMutableString *text = [NSMutableString string];
    if ([view isKindOfClass:NSTextField.class]) {
        NSTextField *field = (NSTextField *)view;
        // A setting's name, field, status and heading are on one line, and a toggle row's name however it wraps; an explanation wraps
        // over several, and is not searched.
        if (field.editable || field.lineBreakMode != NSLineBreakByWordWrapping || isToggleName(field))
            [text appendFormat:@"%@ %@", field.stringValue ?: @"", field.placeholderString ?: @""];
    } else if ([view isKindOfClass:NSButton.class]) {
        [text appendString:((NSButton *)view).title ?: @""];
    } else if ([view isKindOfClass:NSPopUpButton.class]) {
        for (NSMenuItem *item in ((NSPopUpButton *)view).itemArray) [text appendFormat:@" %@", item.title];
    } else if ([view isKindOfClass:NSComboBox.class]) {
        NSComboBox *combo = (NSComboBox *)view;
        [text appendFormat:@"%@ %@", combo.stringValue ?: @"", combo.placeholderString ?: @""];
        for (id item in combo.objectValues) [text appendFormat:@" %@", item];
    }
    if ([text rangeOfString:query options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch].location != NSNotFound)
        return view;
    for (NSView *child in view.subviews)
        if (NSView *match = [self matchingSettingInView:child query:query]) return match;
    return nil;
}

- (void)searchSettings:(id)sender {
    NSString *query = [_searchField.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!query.length) {
        _searchFeedback.stringValue = @"";
        _searchFeedback.hidden = YES;
        return;
    }
    // A setting first (its heading, field, button or switch, in any category), then a category's name.
    NSString *matchedCategory = nil;
    NSView *match = nil;
    for (NSString *key in _categoryKeys) {
        match = [self matchingSettingInView:_categoryPages[key] query:query];
        if (match) {
            matchedCategory = key;
            break;
        }
    }
    for (NSUInteger i = 0; !matchedCategory && i < _categoryKeys.count; ++i) {
        NSString *key = _categoryKeys[i];
        NSString *categoryText = [NSString stringWithFormat:@"%@ %@", T(_categoryTitles[i]), _categoryDescriptions[key]];
        if ([categoryText rangeOfString:query options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch].location != NSNotFound)
            matchedCategory = key;
    }
    if (!matchedCategory) {
        _searchFeedback.stringValue = T(@"No matching settings.");
        _searchFeedback.hidden = NO;
        return;
    }
    [self selectCategory:matchedCategory];
    [_pages[matchedCategory] revealMatch:match];  // its page shows it (a source's setting opens its card)
    _searchFeedback.stringValue = T(@"Showing matching setting.");
    _searchFeedback.hidden = NO;
    if (match) {
        [_settingsScroll layoutSubtreeIfNeeded];
        [match scrollRectToVisible:match.bounds];
    }
}

// The page a group is on: the one that registered it.
- (NSString *)categoryForGroup:(NSString *)ident {
    for (NSString *key in _pages)
        if ([_pages[key] groupNamed:ident]) return key;
    return nil;
}

- (void)showWelcome {
    NSTextField *welcome = self.station.welcome;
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

// What each group's heading says is set in it, at a glance: each page says its own groups', in the order the pages are built (the
// ones built so far).
- (void)summarize {
    if (!_pages) return;
    for (NSString *key in pagesInBuildOrder()) [_pages[key] summarizeGroups];
}

// A second line under a page's name in the sidebar: Station's callsign and grid (its summarizeGroups).
- (void)setSubtitle:(NSString *)subtitle ofPage:(NSString *)key {
    ADIFSettingsNavButton *nav = (ADIFSettingsNavButton *)_categoryButtons[key];
    nav.subtitle = subtitle;
    [nav setNeedsDisplay:YES];
}

- (void)refresh {
    [self.spotSources fillSpots];
    [self.accounts reloadAccountFields];
    [self.accounts rebuildAccounts];
    [self.profiles rebuildProfiles];
    [self summarize];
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
    if (in) [self.accounts showIntegration:ADIFString(in->id)];
}

- (void)focusSetting:(NSView *)view {
    if (!view) return;
    [_view.window makeFirstResponder:view];
    [_settingsScroll layoutSubtreeIfNeeded];
    [view scrollRectToVisible:view.bounds];
}

// The window round Settings, made the first time it is asked for (settingswindow::settingsWindow()).
- (NSWindow *)window {
    NSWindow *w = _window;
    if (w) return w;
    w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 720, 700)
                                    styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
                                      backing:NSBackingStoreBuffered
                                        defer:NO];
    _window = w;
    w.title = T(@"ADIF Lint Settings");
    w.identifier = @"settings.window";
    w.releasedWhenClosed = NO;
    w.contentMinSize = NSMakeSize(640, 420);
    w.tabbingMode = NSWindowTabbingModeDisallowed;
    NSScrollView *host = [[NSScrollView alloc] initWithFrame:w.contentView.bounds];
    host.hasVerticalScroller = NO;
    host.hasHorizontalScroller = NO;
    host.drawsBackground = NO;
    host.borderType = NSNoBorder;
    host.frame = NSMakeRect(0, 0, 720, 700);
    host.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    ADIFSettingsDocument *page = [[ADIFSettingsDocument alloc] initWithFrame:NSZeroRect];
    page.translatesAutoresizingMaskIntoConstraints = NO;
    NSView *settings = _view;
    settings.translatesAutoresizingMaskIntoConstraints = NO;
    [page addSubview:settings];
    host.documentView = page;
    NSClipView *clip = host.contentView;
    [NSLayoutConstraint activateConstraints:@[
        [page.leadingAnchor constraintEqualToAnchor:clip.leadingAnchor],
        [page.topAnchor constraintEqualToAnchor:clip.topAnchor],
        [page.widthAnchor constraintEqualToAnchor:clip.widthAnchor],
        [page.heightAnchor constraintEqualToAnchor:clip.heightAnchor],
        [settings.leadingAnchor constraintEqualToAnchor:page.leadingAnchor],
        [settings.trailingAnchor constraintEqualToAnchor:page.trailingAnchor],
        [settings.topAnchor constraintEqualToAnchor:page.topAnchor],
        [settings.bottomAnchor constraintEqualToAnchor:page.bottomAnchor],
    ]];
    w.contentView = host;
    [w setContentSize:NSMakeSize(720, 700)];
    [w center];
    // The search field sits in the title bar, at the top right, as in System Settings. An accessory's view needs a frame
    // of its own, or it is never shown: the field goes in a box that has one.
    NSView *searchBox = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 240, 30)];
    NSSearchField *searchField = _searchField;
    searchField.translatesAutoresizingMaskIntoConstraints = NO;
    [searchBox addSubview:searchField];
    [NSLayoutConstraint activateConstraints:@[
        [searchField.leadingAnchor constraintEqualToAnchor:searchBox.leadingAnchor constant:8],
        [searchField.trailingAnchor constraintEqualToAnchor:searchBox.trailingAnchor constant:-12],
        [searchField.centerYAnchor constraintEqualToAnchor:searchBox.centerYAnchor],
    ]];
    NSTitlebarAccessoryViewController *search = [[NSTitlebarAccessoryViewController alloc] init];
    search.view = searchBox;
    search.layoutAttribute = NSLayoutAttributeTrailing;
    [w addTitlebarAccessoryViewController:search];
    theme::host(w);
    return w;
}

@end

namespace settingswindow {

static ADIFSettingsWindow *gSettings;  // made once, by ensureSettings

ADIFSettingsWindow *settings() { return gSettings; }

// ADIF Lint Settings: made once, for the Map's Settings card, with what they say now.
void ensureSettings() {
    if (!gSettings) {
        gSettings = [[ADIFSettingsWindow alloc] init];
        [gSettings.spotSources offerPanel:@"settings.spots"
                                      tip:T(@"Spot Configuration in a panel of its own, beside the spots or as a tab in the Operating Console")];
        [gSettings.station offerPanel:@"settings.station"
                                  tip:T(@"Your Station in a panel of its own, beside New QSO or as a tab in the Operating Console")];
    }
    [gSettings.qsoData setCountryStatus:ADIFCountryDataStatus() ok:YES];
    [gSettings.qsoData setLotwUsersStatus:ADIFLotwUsersStatus() ok:YES];
    [gSettings.qsoData setIotaStatus:ADIFIotaGroupsStatus() ok:YES];
    [gSettings.pota setPotaStatus:ADIFPotaParksStatus() ok:YES];
    [gSettings.station setStationCall:ADIFString(adifhost::setting("stationCall")) grid:ADIFString(adifhost::setting("stationGrid"))
                           logsFolder:ADIFString(adifhost::setting("logsFolder"))];
    refreshSettingsOptions();
    [gSettings.preferences setOffline:ADIFOffline()];
    [gSettings.preferences setLanguage:ADIFString(adifhost::setting("uiLanguage"))];
    [gSettings.editor setAdifVersion:ADIFString(adifhost::setting("adifVersion"))];
    refreshMapDetail();
}

NSWindow *settingsWindow() {
    static NSWindow *w;
    if (w) return w;
    ensureSettings();
    w = [gSettings window];
    return w;
}

void openSettings(NSInteger source) {
    if (source == -4 && spotSourcesShown()) return openSpotSources();  // the Spots section is in its own panel
    NSWindow *w = settingsWindow();
    [w makeKeyAndOrderFront:nil];
    [gSettings showSource:source];
}

void refreshSettingsOptions() {
    [gSettings.editor setEditorValidate:adifhost::options().autoValidate
                                 colour:adifhost::options().colour
                           autocomplete:adifhost::options().autocomplete
                             characters:adifhost::options().countCharacters];
    [gSettings.editor setAdxCheck:adifhost::options().checkAdx];
    [gSettings.editor setCheckLogOnOpen:adifhost::options().checkLogOnOpen];
    [gSettings.editor setRecordPanel:adifhost::recordPanelShown()];
}

// Settings → Map Detail: the regions to choose from, and the ones downloaded.
void refreshMapDetail() {
    if (!gSettings) return;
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
    [gSettings.map setMapDetailChoices:choices levels:levels installed:have];
}

void offlineChanged() { [gSettings.preferences setOffline:ADIFOffline()]; }

void recordPanelChanged(bool shown) { [gSettings.editor setRecordPanel:shown]; }

void adifVersionChosen(const std::string &choice) { [gSettings.editor setAdifVersion:ADIFString(choice)]; }

void adifVersionsChanged() { [gSettings.editor refreshAdifVersions]; }

void languageChanged() { [gSettings.preferences setLanguage:ADIFString(adifhost::setting("uiLanguage"))]; }

void showWelcome() { [gSettings showWelcome]; }

void openAccount(const std::string &integration) {
    [settingsWindow() makeKeyAndOrderFront:nil];
    [gSettings.accounts showIntegration:ADIFString(integration)];
}

void openProfiles(const std::string &profile, bool facts) {
    [settingsWindow() makeKeyAndOrderFront:nil];
    [gSettings.profiles showProfile:ADIFString(profile) facts:facts];
}

}  // namespace settingswindow
