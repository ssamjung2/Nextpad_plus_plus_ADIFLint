#import "Settings/SettingsPanel.h"
#import "Settings/SettingsInternal.h"
#import "Settings/SettingsPage.h"
#import "Settings/Pages/EditorPage.h"
#import "Settings/Pages/PreferencesPage.h"
#import "Settings/Pages/QsoDataPage.h"
#import "Settings/Pages/PotaPage.h"
#import "Settings/Pages/MapPage.h"
#import "Settings/Pages/SyncPage.h"

#import "UI/Theme.h"
#import "UI/Cards.h"
#import "UI/Controls.h"
#import "UI/Pills.h"
#import "Foundation/Observe.h"
#import "Foundation/L10n.h"

#import "Services/Spots.h"
#import "Services/Applications.h"

#include <algorithm>
#import "Foundation/Strings.h"

using namespace settingsinternal;

@implementation ADIFSettingsDocument
- (BOOL)isFlipped {
    return YES;
}
@end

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

@implementation ADIFAreaButton
@end

@implementation ADIFSettingsPanel

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _accountCards = [NSMutableDictionary dictionary];
    _profileCards = [NSMutableArray array];
    _groups = [NSMutableDictionary dictionary];
    _groupBodies = [NSMutableDictionary dictionary];
    _groupHeaders = [NSMutableDictionary dictionary];
    _groupSummaries = [NSMutableDictionary dictionary];
    _categoryPages = [NSMutableDictionary dictionary];
    _categoryButtons = [NSMutableDictionary dictionary];
    _categoryDescriptions = [NSMutableDictionary dictionary];
    _pages = [NSMutableDictionary dictionary];

    _welcome = wrapping(@"Welcome to ADIF Lint. Enter your callsign and grid in Your Station: New QSO and the exports use them for "
                        @"a log that doesn't have them yet. Accounts for QRZ.com, LoTW, eQSL and Club Log are further "
                        @"down, when you want them.",
                        NSFont.systemFontSize, NSColor.labelColor);
    _welcome.hidden = YES;
    _welcome.identifier = @"settings.welcome";

    // The pages are built in the order Settings has always built them, so that their observers register in that order: the page
    // table's view controllers (each made with its view: its sections built, its groups registered), and Settings' own sections.
    NSStackView *stationGroup = [self stationSection];
    for (NSString *key in @[ @"editor", @"application", @"data", @"pota", @"map" ]) [self makePage:key];
    NSStackView *spotsGroup = [self spotsSection];
    NSStackView *applicationsGroup = [self applicationsSection];
    for (NSString *key in @[ @"sync", @"database" ]) [self makePage:key];
    for (NSStackView *group in @[ stationGroup, spotsGroup, applicationsGroup ]) [self registerGroup:group];

    NSStackView *accountsGroup = [self accountsSection];
    [self registerGroup:accountsGroup];
    NSStackView *profilesGroup = [self profilesSection];
    [self registerGroup:profilesGroup];

    // The pages that are still Settings' own sections (no page class in the table yet): their sections, in order.
    NSDictionary<NSString *, NSArray<NSView *> *> *ownSections = @{
        @"station" : @[ _welcome, _groups[@"settings.station"] ],
        @"profiles" : @[ profilesGroup ],
        @"accounts" : @[ accountsGroup ],
        @"applications" : @[ _groups[@"settings.applications"] ],
        @"spot-sources" : @[ _groups[@"settings.spots"] ],
    };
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
        if (!page) {  // Settings' own sections, stacked as a page's loadView stacks its
            page = [[NSStackView alloc] initWithFrame:NSZeroRect];
            page.detachesHiddenViews = YES;
            page.translatesAutoresizingMaskIntoConstraints = NO;
            for (NSView *section in ownSections[key]) {
                if (page.arrangedSubviews.count) [page addArrangedSubview:settingsRule()];
                [page addArrangedSubview:section];
            }
            page.orientation = NSUserInterfaceLayoutOrientationVertical;
            page.alignment = NSLayoutAttributeLeading;
            page.spacing = 18;
            page.identifier = [@"settings.page." stringByAppendingString:key];
            for (NSView *section in page.arrangedSubviews)
                [section.widthAnchor constraintEqualToAnchor:page.widthAnchor].active = YES;
            page.hidden = YES;
        }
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
    _accountList.scrollView = _settingsScroll;
    _spotsCards.scrollView = _settingsScroll;
    _appsCards.scrollView = _settingsScroll;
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
    // The profiles' logbook accounts follow the accounts, wherever they change.
    __weak ADIFSettingsPanel *weakPanel = self;
    _accountsObserver = ui::observe(ADIFAccountsChangedNotification, nil, self, ^(NSNotification *) {
        ADIFSettingsPanel *panel = weakPanel;
        if (!panel) return;
        for (ADIFProfileCard *card in panel->_profileCards) [card refreshAccounts];
    });
    [self refresh];
    // The main button of each reference-data group sits in its heading, beside the status pill.
    [self.qsoData putInHeader:self.qsoData.countryUpdate ofGroup:@"settings.country"];
    [self.pota putInHeader:self.pota.potaUpdate ofGroup:@"settings.pota"];
    [self.qsoData putInHeader:self.qsoData.iotaUpdate ofGroup:@"settings.iota"];
    [self selectCategory:@"station"];
    return self;
}

- (void)registerGroup:(NSStackView *)group {
    NSString *ident = group.identifier;
    _groups[ident] = group;
    _groupHeaders[ident] = group.arrangedSubviews.firstObject;
    NSView *content = group.arrangedSubviews.count > 1 ? group.arrangedSubviews[1] : nil;  // a card's rows are inside it
    _groupBodies[ident] = [content isKindOfClass:ADIFSettingsCard.class] ? (NSStackView *)content.subviews.firstObject : (NSStackView *)content;
    NSStackView *header = _groupHeaders[ident];
    for (NSView *v in header.arrangedSubviews)
        if ([v isKindOfClass:NSTextField.class] && ((NSTextField *)v).stringValue.length == 0) _groupSummaries[ident] = (NSTextField *)v;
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

// A group by its identifier: one of Settings' own sections', else the one a page registered.
- (NSStackView *)groupNamed:(NSString *)ident {
    NSStackView *group = _groups[ident];
    for (NSString *key in _pages)
        if (!group) group = [_pages[key] groupNamed:ident];
    return group;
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

- (ADIFSyncPage *)sync {
    return (ADIFSyncPage *)_pages[@"sync"];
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
        // A setting's name, field, status and heading are on one line; an explanation wraps over several, and is not searched.
        if (field.editable || field.lineBreakMode != NSLineBreakByWordWrapping)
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
    if ([matchedCategory isEqualToString:@"spot-sources"])  // a source's setting opens its card
        for (NSString *key in _spotCards)
            if (match && [match isDescendantOf:_spotCards[key]]) [_spotCards[key] setExpanded:YES];
    _searchFeedback.stringValue = T(@"Showing matching setting.");
    _searchFeedback.hidden = NO;
    if (match) {
        [_settingsScroll layoutSubtreeIfNeeded];
        [match scrollRectToVisible:match.bounds];
    }
}

- (NSString *)categoryForGroup:(NSString *)ident {
    if ([ident hasPrefix:@"settings.station"]) return @"station";
    if ([ident hasPrefix:@"settings.profile"]) return @"profiles";
    if ([ident hasPrefix:@"settings.editor"]) return @"editor";
    if ([ident hasPrefix:@"settings.accounts"] || [ident hasPrefix:@"settings.account."]) return @"accounts";
    if ([ident hasPrefix:@"settings.country"] || [ident hasPrefix:@"settings.lotwusers"] || [ident hasPrefix:@"settings.iota"]) return @"data";
    if ([ident hasPrefix:@"settings.pota"] || [ident hasPrefix:@"settings.outlines"]) return @"pota";
    if ([ident hasPrefix:@"settings.mapdetail"]) return @"map";
    if ([ident hasPrefix:@"settings.spots"]) return @"spot-sources";
    if ([ident hasPrefix:@"settings.applications"] || [ident hasPrefix:@"settings.apps."]) return @"applications";
    if ([ident hasPrefix:@"settings.database"] || [ident hasPrefix:@"settings.db."]) return @"database";
    if ([ident hasPrefix:@"settings.sync"]) return @"sync";
    if ([ident hasPrefix:@"settings.language"] || [ident hasPrefix:@"settings.offline"] || [ident hasPrefix:@"settings.night"] ||
        [ident hasPrefix:@"settings.keyboard"] || [ident hasPrefix:@"settings.slownet"]) return @"application";
    return nil;
}

- (void)showWelcome {
    _welcome.hidden = NO;
    [self selectCategory:@"station"];
    [_view.window makeFirstResponder:_stationCall];
    [_welcome scrollRectToVisible:_welcome.bounds];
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

// Every switch in Settings: the mini size, in proportion to the cards' headings, so that a row's switch (Editor,
// Preferences, Database) and a card's (accounts, applications, spot sources) are the same size. Its action is called
// when it changes.
- (NSSwitch *)toggleWithAction:(SEL)action {
    NSSwitch *toggle = [[NSSwitch alloc] initWithFrame:NSZeroRect];
    toggle.controlSize = NSControlSizeMini;
    toggle.target = self;
    toggle.action = action;
    return toggle;
}

// A group's status pill: green when what it covers is set up or on.
- (void)markGroup:(NSString *)ident positive:(BOOL)positive {
    ADIFStatusPill *pill = (ADIFStatusPill *)self->_groupSummaries[ident];
    if ([pill isKindOfClass:ADIFStatusPill.class]) pill.positive = positive;
}

// What each group's heading says is set in it, at a glance.
- (void)summarize {
    if (!_groups) return;
    auto say = ^(NSString *ident, NSString *text) {
        NSTextField *summary = self->_groupSummaries[ident];
        summary.stringValue = text ?: @"";
        summary.hidden = summary.stringValue.length == 0;
    };
    NSMutableArray *station = [NSMutableArray array];
    for (NSTextField *f in @[ _stationCall, _stationGrid ])
        if (f.stringValue.length) [station addObject:f.stringValue.uppercaseString];
    NSString *stationText = station.count ? [station componentsJoinedByString:@" \u00B7 "] : T(@"not set");
    say(@"settings.station", stationText);
    [self markGroup:@"settings.station" positive:station.count > 0];
    ADIFSettingsNavButton *stationNav = (ADIFSettingsNavButton *)_categoryButtons[@"station"];
    stationNav.subtitle = stationText;
    [stationNav setNeedsDisplay:YES];
    // The pages that are view controllers say their own groups', in the order the pages are built (the ones built so far).
    for (NSString *key in @[ @"editor", @"application", @"data", @"pota", @"map" ]) [_pages[key] summarizeGroups];
    NSMutableArray *sources = [NSMutableArray array];
    {
        spotfeeds::Config sc = spotfeeds::config();
        if (sc.spothole) [sources addObject:@"Spothole"];
        if (sc.psk) [sources addObject:@"PSKReporter"];
        size_t nodes = (size_t)std::count_if(sc.clusters.begin(), sc.clusters.end(), [](const spotfeeds::ClusterNode &n) { return n.on; });
        if (nodes == 1) [sources addObject:T(@"DX cluster")];
        else if (nodes > 1) [sources addObject:TP(@"{n} DX cluster", @"{n} DX clusters", (long long)nodes)];
        if (sc.clubsota) [sources addObject:@"ClubsOTA"];
        if (sc.hrdlog) [sources addObject:@"HRDLog.net"];
    }
    // Two by name; more as a count, so the heading keeps room for its title and Add.
    say(@"settings.spots", !sources.count       ? T(@"none")
                           : sources.count <= 2 ? [sources componentsJoinedByString:@", "]
                                                : TP(@"{n} source on", @"{n} sources on", (long long)sources.count));
    [self markGroup:@"settings.spots" positive:sources.count > 0];
    {
        const std::vector<adif::apps::Instance> &apps = applications::instances();
        size_t appsOn = (size_t)std::count_if(apps.begin(), apps.end(), [](const adif::apps::Instance &i) { return i.on; });
        say(@"settings.applications", apps.empty() ? T(@"none added") : TP(@"{n} application", @"{n} applications", (long long)apps.size()));
        [self markGroup:@"settings.applications" positive:appsOn > 0];
    }
    for (NSString *key in @[ @"sync", @"database" ]) [_pages[key] summarizeGroups];
    // The accounts: how many are set up; each card's pills follow its store and the order.
    std::vector<ai::Account> accounts = integrations::listed(Scope::Account);
    BOOL anyOn = NO;
    for (const ai::Account &a : accounts) anyOn |= a.enabled;
    say(@"settings.accounts", accounts.empty() ? T(@"none set up") : TP(@"{n} account", @"{n} accounts", (long long)accounts.size()));
    [self markGroup:@"settings.accounts" positive:anyOn];
    for (ADIFAccountCard *card in _accountCards.allValues) [card refreshFromStore];
    [_pendingAccount refreshFromStore];
    // The profiles.
    NSUInteger profiles = _profileCards.count;
    say(@"settings.profiles", profiles ? TP(@"{n} profile", @"{n} profiles", (long long)profiles) : T(@"none set up"));
    [self markGroup:@"settings.profiles" positive:profiles > 0];
}

- (void)refresh {
    [self fillSpots];
    for (ADIFAccountCard *card in _accountCards.allValues) [card reloadFields];
    [self rebuildAccounts];
    [self rebuildProfiles];
    [self summarize];
}

- (void)showSource:(NSInteger)source {
    [self refresh];
    if (source == -3) {  // country data
        [self openGroup:@"settings.country"];
        [self focusSetting:self.qsoData.countryUpdate];
        return;
    }
    if (source == -4) {  // spots
        [self openGroup:@"settings.spots"];
        [self focusSetting:_spotsView];
        return;
    }
    if (source == -5) {  // applications
        [self openGroup:@"settings.applications"];
        [self focusSetting:_appsView];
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
    if (in) [self showIntegration:ADIFString(in->id)];
}

- (void)showIntegration:(NSString *)integration {
    [self refresh];
    // The account's card, opened (an integration's first, else its first logbook's); one with no account yet is set up at once.
    const Integration *in = integrations::find(ADIFStd(integration));
    if (!in || in->scope != Scope::Account || !integrations::supported(*in)) return;
    ADIFAccountCard *card = _accountCards[accountKey(in->id, nil)];
    for (const ai::Account &a : accountsOf(*in))
        if (!card) card = _accountCards[accountKey(a.integration, ADIFString(a.label))];
    if (!card) {
        [self beginAddSheetScope:in->scope direct:in];
        return;
    }
    [card setExpanded:YES];
    [self openGroup:@"settings.accounts"];
    [_settingsScroll layoutSubtreeIfNeeded];
    [card scrollRectToVisible:card.bounds];
    [card focusFirstField];
}

- (void)focusSetting:(NSView *)view {
    if (!view) return;
    [_view.window makeFirstResponder:view];
    [_settingsScroll layoutSubtreeIfNeeded];
    [view scrollRectToVisible:view.bounds];
}

- (void)setLanguage:(NSString *)code {
    [self.preferences setLanguage:code];
}

- (void)setOffline:(BOOL)on {
    [self.preferences setOffline:on];
}

- (void)setRecordPanel:(BOOL)on {
    [self.editor setRecordPanel:on];
}

- (void)setAdifVersion:(NSString *)version {
    [self.editor setAdifVersion:version];
}

- (void)refreshAdifVersions {
    [self.editor refreshAdifVersions];
}

@end
