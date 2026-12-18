// Settings' Accounts page: its list (filling it, keeping the order its cards are dragged into, an account card's actions),
// and Add Account. What is saved comes from the status snapshot (StatusSnapshot.h); an action that saves or removes a credential
// tells it at once.
#import "Settings/Pages/AccountsPage.h"
#import "Settings/StatusSnapshot.h"
#import "Settings/Pages/SpotSourcesPage.h"
#import "Settings/SettingsInternal.h"
#import "Settings/SettingsWindowInternal.h"

#import "UI/Theme.h"
#import "UI/Presenting.h"
#import "Foundation/L10n.h"

#import "Services/Spots.h"

#include "Foundation/PluginHost.h"

#import "Foundation/Strings.h"
#import "Foundation/Signposts.h"

using namespace settingsinternal;

namespace {

// What the page shows, in its order: each group's heading, then what is in it (Search.h, searchEntries); the page labels its rows
// from it, so each label is written once.
const settingssearch::Entries &entries() {
    static const settingssearch::Entries table = {
        {@"settings.accounts", nil, N(@"Configured Accounts")},
        {@"settings.accounts", @"settings.accounts.add", N(@"Add…")},
    };
    return table;
}
NSString *label(NSString *group, NSString *control) { return settingssearch::label(entries(), group, control); }
NSString *groupTitle(NSString *group) { return settingssearch::title(entries(), group, nil); }  // English: sectionGroup translates

}  // namespace

@implementation ADIFAccountsPage {
    ADIFCardColumn *_accountList;                                       // the account cards, in their order
    NSTextField *_accountEmpty, *_accountProblem;
    NSButton *_addAccount;
    NSMutableDictionary<NSString *, ADIFAccountCard *> *_accountCards;  // the saved accounts, by integration and label
    ADIFAccountCard *_pendingAccount;                                   // an account being set up in Add Account: not saved yet
    // Add Account: a sheet with the services to choose from, then the chosen one's credentials.
    NSWindow *_addSheet;
    NSView *_addChooser, *_addForm;
    NSStackView *_addChoices, *_addFormStack;
    NSSearchField *_addSearch;
    NSTextField *_addNone;
    NSMutableArray<ADIFChoiceCard *> *_addCards;
    NSMutableArray<NSView *> *_addHeadings;  // a heading per group of services, hidden when the search leaves it empty
    BOOL _addDirect;                         // opened at one service's form (Settings opened for it): Back closes it
    NSInteger _passes;                       // passes under way (beginPass)
    NSMutableArray<ADIFAccountCard *> *_due; // the cards to refresh when the outermost ends
}

- (NSArray<NSView *> *)sections {
    _accountCards = [NSMutableDictionary dictionary];
    NSStackView *accountsGroup = [self accountsSection];
    [self registerGroup:accountsGroup];
    return @[ accountsGroup ];
}

// ── Accounts ──

namespace settingsinternal {
namespace {

// An account's key in the cards' dictionary ("qrz-logbook:W1AW"), and its card's identifier.
NSString *accountKey(const std::string &integration, NSString *label) {
    return label.length ? [NSString stringWithFormat:@"%s:%@", integration.c_str(), label] : ADIFString(integration);
}
NSString *accountIdentifier(const std::string &integration, NSString *label) {
    return label.length ? [NSString stringWithFormat:@"settings.account.%s.%@", integration.c_str(), label]
                        : [NSString stringWithFormat:@"settings.account.%s", integration.c_str()];
}

}  // namespace

// How each function is shown: its pill's name and symbol, and where ADIF Lint does it ({name}: the service's), unless the
// catalog's "uses" says otherwise for a service.
struct CapabilityLook {
    ai::Capability capability;
    NSString *title, *symbol, *use;
};
static const CapabilityLook kCapabilityLooks[] = {
    {ai::kCallbookLookup, N(@"Lookup"), @"magnifyingglass", N(@"Look up in New QSO and Enrich Log find callsigns with it.")},
    {ai::kLogbookUpload, N(@"Upload"), @"arrow.up.circle", N(@"Upload to {name} sends your QSOs to it.")},
    {ai::kLogbookImport, N(@"Download"), @"arrow.down.circle", N(@"Import from {name} downloads your QSOs from it.")},
    {ai::kQslConfirmations, N(@"Confirmations"), @"checkmark.seal", N(@"Uploads & Confirmations' Download… brings its confirmations into your log.")},
    {ai::kAwardsStatus, N(@"Awards"), @"rosette", N(@"Your award progress, from it.")},
    {ai::kSpotsRead, N(@"Spots"), @"dot.radiowaves.left.and.right", N(@"Its spots, on the Map and in Spots.")},
    {ai::kSpotsPost, N(@"Spotting"), @"megaphone", N(@"Your spots, posted to it.")},
    {ai::kMapQsos, N(@"Map"), @"map", N(@"The QSOs you log, shown on its map.")},
    {ai::kQslSigning, N(@"Signing"), @"signature", N(@"Signs your QSOs for LoTW.")},
};

// A function missing from the table above shows its catalog name ("map.qsos"), plainly unfinished rather than mistaken
// for another.
static CapabilityLook capabilityLook(ai::Capability c) {
    for (const CapabilityLook &look : kCapabilityLooks)
        if (look.capability == c) return look;
    NSString *name = @(ai::capabilityName(c));
    return {c, name, @"circle", name};
}

NSString *capabilityTitle(ai::Capability c) { return T(capabilityLook(c).title); }

// Where ADIF Lint does it with this service.
NSString *capabilityUse(const Integration &in, ai::Capability c) {
    std::string note = in.use(c);
    return note.empty() ? TF(capabilityLook(c).use, @{@"name" : T(ADIFString(in.name))}) : T(ADIFString(note));
}

ADIFCapabilityPill *capabilityPill(const Integration &in, ai::Capability c) {
    ADIFCapabilityPill *pill = [ADIFCapabilityPill pillWithTitle:capabilityTitle(c) symbol:capabilityLook(c).symbol];
    pill.capability = c;
    pill.toolTip = capabilityUse(in, c);
    pill.identifier = [@"account.capability." stringByAppendingString:@(ai::capabilityName(c))];
    return pill;
}

// Add Account's groups of services, in their order.
static const char *const kCategoryOrder[] = {"callbook", "logbook", "qsl", "activity", "display", "signing"};
static NSString *categoryTitle(const std::string &category) {
    if (category == "callbook") return T(@"Callsign Lookup");
    if (category == "logbook") return T(@"Logbooks");
    if (category == "qsl") return T(@"QSL Services");
    if (category == "activity") return T(@"Activity Programs");
    if (category == "display") return T(@"Station Displays");
    if (category == "signing") return T(@"Signing");
    return ADIFString(category);
}

// Test Sign-In: the catalog says the service has one, and its provider can run it.
BOOL canTest(const Integration &in) {
    const integrations::Provider *p = integrations::provider(in.provider);
    return in.canTest && p && p->test;
}

// The accounts set up for one integration, in order (as the status snapshot saw them).
std::vector<ai::Account> accountsOf(const Integration &in) {
    std::vector<ai::Account> out;
    for (const ai::Account &a : settingsstatus::listed(in.scope))
        if (a.integration == in.id) out.push_back(a);
    return out;
}

namespace {

// The account Look up uses ("qrz-xml:"), or "": to tell when a change moved it.
std::string lookupKey() {
    const ai::Account *a = settingsstatus::lookupAccount();
    return a ? a->integration + ":" + a->label : std::string();
}

}  // namespace

NSStackView *cardList(NSString *identifier) {
    NSStackView *list = [[NSStackView alloc] initWithFrame:NSZeroRect];
    list.orientation = NSUserInterfaceLayoutOrientationVertical;
    list.alignment = NSLayoutAttributeLeading;
    list.spacing = 10;
    list.detachesHiddenViews = YES;
    list.wantsLayer = YES;  // the cards move aside, animated, while one is dragged
    list.identifier = identifier;
    return list;
}

// A list whose cards are dragged into place (Accounts, Spot Sources, Applications): a card column with the gap look, set
// out as cardList's lists are.
ADIFCardColumn *reorderableList(NSString *identifier) {
    ADIFCardColumn *list = [ADIFCardColumn columnWithCards:@[] spacing:10 look:ADIFCardDragGap];
    list.detachesHiddenViews = YES;
    list.wantsLayer = YES;  // the cards move aside, animated, while one is dragged
    list.identifier = identifier;
    return list;
}

}  // namespace settingsinternal

// The Accounts section: a card for each account set up, in order, and Add beside its heading to set one up.
- (NSStackView *)accountsSection {
    _accountList = reorderableList(@"settings.accounts.list");
    __weak ADIFAccountsPage *panel = self;
    _accountList.onOrderChanged = ^{ [panel refreshLookupPills]; };  // Used for lookup follows a card being dragged
    _accountList.onDropped = ^(ADIFCard *card) { [panel accountCardDropped:(ADIFAccountCard *)card]; };
    _accountEmpty = wrapping(@"", theme::small(), theme::faint());
    _accountEmpty.identifier = @"settings.accounts.none";
    _accountProblem = wrapping(@"", theme::small(), theme::error());
    _accountProblem.identifier = @"settings.accounts.problem";
    _addAccount = [NSButton buttonWithTitle:label(@"settings.accounts", @"settings.accounts.add") target:self action:@selector(showAddAccount:)];
    _addAccount.identifier = @"settings.accounts.add";
    NSView *help = explained(@"Each account signs ADIF Lint in to an online service. Drag the accounts into the order you want: Look up uses the "
                             @"first callbook account that is on.",
                             @"Open an account to change its credentials. Switch an account off to keep its credentials without using it. "
                             @"Drag a card by its heading to move it, or Control-click its heading to move it a step at a time. The list is "
                             @"kept in ADIFLint-integrations.json beside ADIFLint.ini; the credentials are in your Keychain.");
    return sectionGroup(groupTitle(@"settings.accounts"), @"key", @[ help, _accountProblem, _accountEmpty, _accountList ], @"settings.accounts", NO,
                        _addAccount);
}

// ── Add Account: the services that can be set up, as cards; a click opens the chosen one's credentials ──

- (void)showAddAccount:(id)sender {
    [self beginAddSheetScope:Scope::Account direct:nullptr];
}

- (BOOL)addSheetIsDirect {
    return _addDirect;
}

// The sheet, over Settings. `direct`: straight to that service's credentials (Settings opened for a service with no
// account yet), where Back closes it.
- (void)beginAddSheetScope:(Scope)scope direct:(const Integration *)direct {
    if (_addSheet) {
        [_addSheet makeKeyAndOrderFront:nil];
        return;
    }
    [self openGroup:@"settings.accounts"];
    NSWindow *sheet = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 580, 560)
                                                  styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
    sheet.title = T(@"Add Account");
    sheet.identifier = @"settings.accounts.add.window";
    sheet.releasedWhenClosed = NO;
    _addSheet = sheet;
    _addDirect = direct != nullptr;
    _addCards = [NSMutableArray array];
    _addHeadings = [NSMutableArray array];
    NSView *content = sheet.contentView;
    _addChooser = [self addChooserView:scope];
    _addForm = [self addFormView];
    for (NSView *v in @[ _addChooser, _addForm ]) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [content addSubview:v];
        [NSLayoutConstraint activateConstraints:@[
            [v.topAnchor constraintEqualToAnchor:content.topAnchor], [v.bottomAnchor constraintEqualToAnchor:content.bottomAnchor],
            [v.leadingAnchor constraintEqualToAnchor:content.leadingAnchor], [v.trailingAnchor constraintEqualToAnchor:content.trailingAnchor]
        ]];
    }
    _addForm.hidden = YES;
    if (direct) [self showAddForm:direct];
    __weak ADIFAccountsPage *weakSelf = self;
    if (!ui::sheet(sheet, self.settings.view.window, ^(NSModalResponse) { [weakSelf addSheetEnded:sheet]; })) {
        [sheet center];
        [sheet makeKeyAndOrderFront:nil];
    }
    if (!direct) [sheet makeFirstResponder:_addSearch];
}

// The first step: a search field and the services, grouped (Callsign Lookup, Logbooks, QSL Services, Signing).
- (NSView *)addChooserView:(Scope)scope {
    NSView *view = [[NSView alloc] initWithFrame:NSZeroRect];
    NSTextField *title = [NSTextField labelWithString:T(@"Add Account")];
    title.font = theme::title2(NSFontWeightBold);
    NSTextField *intro = wrapping(@"Choose a service to sign ADIF Lint in to. A new account goes to the end of the list: drag it up for Look up to use it first.",
                                  theme::small(), theme::faint());
    _addSearch = [[NSSearchField alloc] initWithFrame:NSZeroRect];
    _addSearch.placeholderString = T(@"Search services");
    _addSearch.identifier = @"settings.accounts.add.search";
    _addSearch.target = self;
    _addSearch.action = @selector(addSearchChanged:);
    _addSearch.sendsSearchStringImmediately = YES;

    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSZeroRect];
    scroll.hasVerticalScroller = YES;
    scroll.autohidesScrollers = YES;
    scroll.drawsBackground = NO;
    scroll.borderType = NSNoBorder;
    ADIFSettingsDocument *document = [[ADIFSettingsDocument alloc] initWithFrame:NSZeroRect];
    document.translatesAutoresizingMaskIntoConstraints = NO;
    _addChoices = [[NSStackView alloc] initWithFrame:NSZeroRect];
    _addChoices.orientation = NSUserInterfaceLayoutOrientationVertical;
    _addChoices.alignment = NSLayoutAttributeLeading;
    _addChoices.spacing = 8;
    _addChoices.detachesHiddenViews = YES;
    _addChoices.translatesAutoresizingMaskIntoConstraints = NO;
    _addChoices.identifier = @"settings.accounts.add.list";
    [document addSubview:_addChoices];
    scroll.documentView = document;  // in the scroll view first: the constraints below join it to the clip view
    NSClipView *clip = scroll.contentView;
    [NSLayoutConstraint activateConstraints:@[
        [document.leadingAnchor constraintEqualToAnchor:clip.leadingAnchor], [document.topAnchor constraintEqualToAnchor:clip.topAnchor],
        [document.widthAnchor constraintEqualToAnchor:clip.widthAnchor],
        [_addChoices.topAnchor constraintEqualToAnchor:document.topAnchor constant:4],
        [_addChoices.leadingAnchor constraintEqualToAnchor:document.leadingAnchor constant:4],
        [_addChoices.trailingAnchor constraintEqualToAnchor:document.trailingAnchor constant:-4],
        [document.bottomAnchor constraintEqualToAnchor:_addChoices.bottomAnchor constant:4],
    ]];
    [self fillAddChoices:scope];

    NSButton *cancel = [NSButton buttonWithTitle:T(@"Cancel") target:self action:@selector(closeAddSheet:)];
    cancel.keyEquivalent = @"\e";
    cancel.identifier = @"settings.accounts.add.cancel";
    for (NSView *v in @[ title, intro, _addSearch, scroll, cancel ]) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [view addSubview:v];
    }
    [NSLayoutConstraint activateConstraints:@[
        [title.topAnchor constraintEqualToAnchor:view.topAnchor constant:20],
        [title.leadingAnchor constraintEqualToAnchor:view.leadingAnchor constant:22],
        [intro.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:4],
        [intro.leadingAnchor constraintEqualToAnchor:title.leadingAnchor],
        [intro.trailingAnchor constraintEqualToAnchor:view.trailingAnchor constant:-22],
        [_addSearch.topAnchor constraintEqualToAnchor:intro.bottomAnchor constant:12],
        [_addSearch.leadingAnchor constraintEqualToAnchor:view.leadingAnchor constant:20],
        [_addSearch.trailingAnchor constraintEqualToAnchor:view.trailingAnchor constant:-20],
        [scroll.topAnchor constraintEqualToAnchor:_addSearch.bottomAnchor constant:10],
        [scroll.leadingAnchor constraintEqualToAnchor:view.leadingAnchor constant:16],
        [scroll.trailingAnchor constraintEqualToAnchor:view.trailingAnchor constant:-16],
        [scroll.bottomAnchor constraintEqualToAnchor:cancel.topAnchor constant:-12],
        [cancel.trailingAnchor constraintEqualToAnchor:view.trailingAnchor constant:-20],
        [cancel.bottomAnchor constraintEqualToAnchor:view.bottomAnchor constant:-16],
    ]];
    return view;
}

// The services that can be set up: those with no account yet, and those with one account for each
// logbook (QRZ.com Logbook, LoTW), which can always have another.
- (void)fillAddChoices:(Scope)scope {
    std::vector<const Integration *> services = integrations::supportedIntegrations(scope);
    NSView *lastInGroup = nil;
    for (const char *category : kCategoryOrder) {
        NSTextField *heading = nil;
        for (const Integration *in : services) {
            if (in->category != category) continue;
            std::vector<ai::Account> have = accountsOf(*in);
            if (!have.empty() && !in->manyAccounts()) continue;
            if (!heading) {
                heading = [NSTextField labelWithString:categoryTitle(category)];
                heading.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize weight:NSFontWeightSemibold];
                heading.textColor = theme::faint();
                heading.identifier = [@"settings.accounts.add.group." stringByAppendingString:@(category)];
                if (lastInGroup) [_addChoices setCustomSpacing:16 afterView:lastInGroup];
                [_addChoices addArrangedSubview:heading];
                [_addHeadings addObject:heading];
            }
            ADIFChoiceCard *card = [self choiceCardFor:*in have:have.size()];
            card.heading = heading;
            [_addChoices addArrangedSubview:card];
            [card.widthAnchor constraintEqualToAnchor:_addChoices.widthAnchor].active = YES;
            [_addCards addObject:card];
            lastInGroup = card;
        }
    }
    _addNone = wrapping(@"", theme::small(), theme::faint());
    _addNone.identifier = @"settings.accounts.add.none";
    [_addChoices addArrangedSubview:_addNone];
    [_addNone.widthAnchor constraintEqualToAnchor:_addChoices.widthAnchor].active = YES;
    _addNone.stringValue = _addCards.count ? @"" : T(@"Every service is set up.");
    _addNone.hidden = _addCards.count > 0;
}

// A service's card: its logo (a symbol for now), name and line, what it can do, and a chevron.
- (ADIFChoiceCard *)choiceCardFor:(const Integration &)in have:(size_t)have {
    ADIFChoiceCard *card = [[ADIFChoiceCard alloc] initWithFrame:NSZeroRect];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.identifier = [@"accounts.add." stringByAppendingString:ADIFString(in.id)];
    NSString *name = T(ADIFString(in.name)), *purpose = T(ADIFString(in.purpose));
    NSImageView *icon = [NSImageView imageViewWithImage:settingsGlyph(ADIFString(in.symbol), NSColor.labelColor, 20)];
    [icon.widthAnchor constraintEqualToConstant:28].active = YES;
    NSTextField *title = [NSTextField labelWithString:name];
    title.font = [NSFont systemFontOfSize:NSFont.systemFontSize weight:NSFontWeightSemibold];
    NSTextField *line = [NSTextField wrappingLabelWithString:purpose];
    line.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
    line.textColor = theme::faint();
    [line setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSStackView *tags = [[NSStackView alloc] initWithFrame:NSZeroRect];
    tags.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    tags.spacing = 5;
    NSMutableArray<NSString *> *tagNames = [NSMutableArray array];
    uint32_t caps = integrations::capabilities(in);
    for (ai::Capability c : ai::kCapabilities) {
        if (!(caps & c)) continue;
        ADIFCapabilityPill *tag = capabilityPill(in, c);
        [tags addArrangedSubview:tag];
        [tagNames addObject:tag.title];
    }
    if (!tags.arrangedSubviews.count) {
        NSTextField *none = [NSTextField labelWithString:T(@"Sign-in only in this version of ADIF Lint")];
        none.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
        none.textColor = theme::faint();
        [tags addArrangedSubview:none];
    }
    NSMutableArray<NSView *> *lines = [NSMutableArray arrayWithObjects:title, line, tags, nil];
    NSMutableArray<NSString *> *notes = [NSMutableArray array];
    if (in.manyAccounts() && have) [notes addObject:TP(@"{n} logbook is set up: this adds another.", @"{n} logbooks are set up: this adds another.", (long long)have)];
    if (const Integration *with = in.companionOf.empty() ? nullptr : integrations::find(in.companionOf))
        [notes addObject:TF(@"Works with your {name} account.", @{@"name" : T(ADIFString(with->name))})];
    if (notes.count) {
        NSTextField *note = [NSTextField wrappingLabelWithString:[notes componentsJoinedByString:@" "]];
        note.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
        note.textColor = theme::faint();
        [note setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
        [lines addObject:note];
    }
    NSStackView *text = [NSStackView stackViewWithViews:lines];
    text.orientation = NSUserInterfaceLayoutOrientationVertical;
    text.alignment = NSLayoutAttributeLeading;
    text.spacing = 3;
    [text setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSImageView *chevron = [NSImageView imageViewWithImage:settingsGlyph(@"chevron.right", theme::faint(), 12)];
    [chevron setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSStackView *row = [NSStackView stackViewWithViews:@[ icon, text, chevron ]];
    row.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    row.alignment = NSLayoutAttributeCenterY;
    row.spacing = 12;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:row];
    [NSLayoutConstraint activateConstraints:@[
        [row.topAnchor constraintEqualToAnchor:card.topAnchor constant:12], [row.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-12],
        [row.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14],
        [row.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14]
    ]];
    card.searchText = [@[ name, purpose, [tagNames componentsJoinedByString:@" "], ADIFString(in.id) ] componentsJoinedByString:@" "];
    card.accessibilityLabel = name;
    card.accessibilityHelp = purpose;
    card.toolTip = T(ADIFString(in.help));
    const Integration *chosen = &in;  // the catalog's entries last as long as the plugin
    __weak ADIFAccountsPage *weakSelf = self;
    card.onPress = ^{ [weakSelf showAddForm:chosen]; };
    return card;
}

- (void)addSearchChanged:(id)sender {
    NSString *query = [_addSearch.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    NSUInteger shown = 0;
    for (ADIFChoiceCard *card in _addCards) {
        BOOL hit = !query.length || [card.searchText rangeOfString:query options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch].location != NSNotFound;
        card.hidden = !hit;
        shown += hit;
    }
    for (NSView *heading in _addHeadings) {
        BOOL any = NO;
        for (ADIFChoiceCard *card in _addCards) any |= card.heading == heading && !card.hidden;
        heading.hidden = !any;
    }
    _addNone.stringValue = shown ? @"" : _addCards.count ? T(@"No service matches.") : T(@"Every service is set up.");
    _addNone.hidden = shown > 0;
}

// The second step: the chosen service's credentials, in the same card an account has in the list.
- (NSView *)addFormView {
    NSView *view = [[NSView alloc] initWithFrame:NSZeroRect];
    NSTextField *title = [NSTextField labelWithString:T(@"Add Account")];
    title.font = theme::title2(NSFontWeightBold);
    _addFormStack = [[NSStackView alloc] initWithFrame:NSZeroRect];
    _addFormStack.orientation = NSUserInterfaceLayoutOrientationVertical;
    _addFormStack.alignment = NSLayoutAttributeLeading;
    _addFormStack.identifier = @"settings.accounts.add.form";
    for (NSView *v in @[ title, _addFormStack ]) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [view addSubview:v];
    }
    [NSLayoutConstraint activateConstraints:@[
        [title.topAnchor constraintEqualToAnchor:view.topAnchor constant:20],
        [title.leadingAnchor constraintEqualToAnchor:view.leadingAnchor constant:22],
        [_addFormStack.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:14],
        [_addFormStack.leadingAnchor constraintEqualToAnchor:view.leadingAnchor constant:20],
        [_addFormStack.trailingAnchor constraintEqualToAnchor:view.trailingAnchor constant:-20],
    ]];
    NSLayoutConstraint *bottom = [_addFormStack.bottomAnchor constraintLessThanOrEqualToAnchor:view.bottomAnchor constant:-16];
    bottom.priority = NSLayoutPriorityDefaultHigh;  // a card grown by a failure line overflows rather than breaks the layout
    bottom.active = YES;
    return view;
}

- (void)showAddForm:(const Integration *)in {
    if (!_addSheet || !in) return;
    for (NSView *v in [_addFormStack.arrangedSubviews copy]) {
        [_addFormStack removeArrangedSubview:v];
        [v removeFromSuperview];
    }
    ADIFAccountCard *card = [[ADIFAccountCard alloc] initWithIntegration:in label:@"" isNew:YES inSheet:YES owner:self];
    card.identifier = [accountIdentifier(in->id, nil) stringByAppendingString:@".new"];
    _pendingAccount = card;
    [_addFormStack addArrangedSubview:card];
    [card.widthAnchor constraintEqualToAnchor:_addFormStack.widthAnchor].active = YES;
    _addChooser.hidden = YES;
    _addForm.hidden = NO;
    [card refreshFromStore];
    [_addForm layoutSubtreeIfNeeded];
    [self fitAddSheet:_addForm.fittingSize.height + 40];  // room for a failure line under the fields
    [card focusFirstField];
}

// The sheet's height (its width stays), keeping its top edge where it is.
- (void)fitAddSheet:(CGFloat)height {
    NSWindow *sheet = _addSheet;
    if (!sheet) return;
    NSRect content = [sheet contentRectForFrameRect:sheet.frame];
    CGFloat want = MAX(260, height);
    if (fabs(NSHeight(content) - want) < 1) return;
    content.origin.y += NSHeight(content) - want;
    content.size.height = want;
    [sheet setFrame:[sheet frameRectForContentRect:content] display:YES animate:sheet.visible];
}

- (void)closeAddSheet:(id)sender {
    NSWindow *sheet = _addSheet;
    if (!sheet) return;
    if (sheet.sheetParent) {
        [sheet.sheetParent endSheet:sheet returnCode:NSModalResponseCancel];
    } else {
        [sheet orderOut:nil];
        [self addSheetEnded:sheet];
    }
}

- (void)addSheetEnded:(NSWindow *)sheet {
    if (_addSheet != sheet) return;
    _addSheet = nil;
    _addChooser = _addForm = nil;
    _addChoices = _addFormStack = nil;
    _addSearch = nil;
    _addNone = nil;
    _addCards = nil;
    _addHeadings = nil;
    _pendingAccount = nil;
    _addDirect = NO;
}

// ── The lists ──

// The accounts' cards, in order; a card is made for an account the first time it is listed.
- (void)rebuildAccounts {
    SIGNPOST_INTERVAL(signposts::settings(), "rebuildAccounts");
    if (!_accountList || ADIFCardColumn.liftedCard) return;
    [self fillList:_accountList scope:Scope::Account];
    BOOL none = _accountList.arrangedSubviews.count == 0;
    _accountEmpty.stringValue = none ? T(@"No accounts are set up. Choose Add to set one up.") : @"";
    _accountEmpty.hidden = !none;
    NSString *problem = integrations::problem();
    _accountProblem.stringValue = problem ? TF(@"ADIFLint-integrations.json could not be read ({why}), so changes here are not kept. Correct or "
                                               @"remove the file, then open Settings again.",
                                               @{@"why" : problem})
                                          : @"";
    _accountProblem.hidden = problem == nil;
    [self refreshLookupPills];
    spotfeeds::accountsChanged();
    [self.settings.spotSources accountsChanged];  // ClubsOTA's and HRDLog.net's spot cards follow their accounts
}

- (void)fillList:(NSStackView *)list scope:(Scope)scope {
    if (!list) return;
    NSMutableArray<ADIFAccountCard *> *wanted = [NSMutableArray array];
    [self beginPass];
    for (const ai::Account &a : settingsstatus::listed(scope)) {
        const Integration *in = integrations::find(a.integration);
        if (!in) continue;
        NSString *label = ADIFString(a.label), *key = accountKey(a.integration, label);
        ADIFAccountCard *card = _accountCards[key];
        if (!card) {
            card = [[ADIFAccountCard alloc] initWithIntegration:in label:label isNew:NO inSheet:NO owner:self];
            card.identifier = accountIdentifier(a.integration, label);
            _accountCards[key] = card;
        }
        [self refreshCard:card];
        [wanted addObject:card];
    }
    for (NSString *key in [_accountCards.allKeys copy]) {
        ADIFAccountCard *card = _accountCards[key];
        if (card.integration->scope != scope || [wanted containsObject:card]) continue;
        [_accountCards removeObjectForKey:key];
        [card removeFromSuperview];
    }
    for (NSView *v in [list.arrangedSubviews copy]) [list removeArrangedSubview:v];
    for (ADIFAccountCard *card in wanted) {
        if (card.superview != list) {
            [list addSubview:card];
            [card.widthAnchor constraintEqualToAnchor:list.widthAnchor].active = YES;
        }
        [list addArrangedSubview:card];
    }
    [self endPass];
}

- (void)beginPass {
    if (_passes++ == 0) _due = [NSMutableArray array];
}

- (void)endPass {
    if (_passes == 0 || --_passes > 0) return;
    NSArray<ADIFAccountCard *> *due = _due;
    _due = nil;
    for (ADIFAccountCard *card in due) [card refreshFromStore];
}

- (void)refreshCard:(ADIFAccountCard *)card {
    if (!card) return;
    if (!_passes) return [card refreshFromStore];
    if (![_due containsObject:card]) [_due addObject:card];
}

- (void)statusArrived {
    [self beginPass];
    for (ADIFAccountCard *card in _accountCards.allValues) [card userArrived];
    [self rebuildAccounts];
    [self endPass];
}

// "Used for lookup" on the first card, in the list's order on screen, of a callbook account that is on: the one Look up
// uses. It follows a card being dragged.
- (void)refreshLookupPills {
    BOOL found = NO;
    for (NSView *v in _accountList.arrangedSubviews) {
        if (![v isKindOfClass:ADIFAccountCard.class]) continue;
        ADIFAccountCard *card = (ADIFAccountCard *)v;
        const Integration &in = *card.integration;
        ai::Account account{in.id, ADIFStd(card.label), integrations::enabled(in.id, card.storeLabel)};
        BOOL uses = !found && (integrations::capabilities(in) & ai::kCallbookLookup) && settingsstatus::usable(account);
        found |= uses;
        if (card.lookup != uses) {
            card.lookup = uses;
            [self refreshCard:card];
        }
    }
}

// ── Dragging a card into place ──

// The order on screen is kept (the accounts not on this page keep theirs, after them).
- (void)accountCardDropped:(ADIFAccountCard *)card {
    std::string before = lookupKey();
    std::vector<std::pair<std::string, std::string>> shown;
    for (NSView *v in _accountList.arrangedSubviews)
        if ([v isKindOfClass:ADIFAccountCard.class]) shown.emplace_back(((ADIFAccountCard *)v).integrationId, ADIFStd(((ADIFAccountCard *)v).label));
    integrations::setOrder(shown);
    [self refreshLookupPills];
    [self summarize];
    adifhost::lookupAccountsChanged(lookupKey() != before);
}

// ── A card's actions ──

// Save: a new account's sign-in must have worked (unless the service has no test); an existing one's fields are kept as
// they are when left blank, the saved password included.
- (void)accountCardSave:(ADIFAccountCard *)card {
    const Integration &in = *card.integration;
    BOOL apiKey = in.credential == ai::CredentialKind::ApiKey, server = in.credential == ai::CredentialKind::Server;
    if (card.isNew && canTest(in) && card.state != ADIFAccountSignedIn && card.state != ADIFAccountSaveFailed) return;  // Save waits for a sign-in
    NSString *label = card.isNew ? card.typedLabel : card.label;
    NSString *storeLabel = label.length ? label : nil;
    NSString *user = card.typedUser, *secret = card.typedSecret;
    NSString *error = nil;
    if (card.isNew && in.manyAccounts() && !label.length && integrations::saved(in, nil) && !integrations::testing(in, nil))
        error = T(@"Enter the callsign of the log this key is for.");
    else if (label.length && !ai::validLabel(ADIFStd(label)))
        error = T(@"A log is named by its callsign, such as KW9D.");
    else if (card.isNew && integrations::saved(in, storeLabel) && !integrations::testing(in, storeLabel))
        error = T(@"That log already has an account.");
    else if (!card.isNew) {
        if (!user.length && !apiKey) user = integrations::savedUser(in, storeLabel) ?: @"";
        if (!secret.length) secret = integrations::savedSecret(in, storeLabel) ?: @"";
    }
    if (server && !error) {
        NSURL *url = [NSURL URLWithString:user];
        if (!user.length || !([url.scheme isEqualToString:@"http"] || [url.scheme isEqualToString:@"https"]) || !url.host.length)
            error = T(@"Enter the server's address, such as http://localhost:3000.");
    }
    if (!error && !secret.length && !server) error = T(@"Enter both fields.");
    if (!error && !apiKey && !user.length) error = T(@"Enter both fields.");
    if (error) {
        card.state = ADIFAccountSaveFailed;
        card.note = error;
        [card refreshFromStore];
        [card announceState];
        return;
    }
    std::string before = lookupKey();
    NSString *saveError = nil;
    if (!integrations::saveCredential(in, user, secret, storeLabel, &saveError)) {
        card.state = ADIFAccountSaveFailed;
        card.note = saveError ?: T(@"Could not save.");
        [card refreshFromStore];
        [card announceState];
        return;
    }
    // What was saved, as the Keychain now has it (saveCredential names an API key's user so).
    NSString *keptUser = apiKey ? @"API key" : user;
    settingsstatus::remember(in, storeLabel, server ? keptUser.length > 0 : YES, keptUser);
    if (card.isNew) {
        integrations::added(in.id, storeLabel);
        [self closeAddSheet:nil];
        [self rebuildAccounts];
        ADIFAccountCard *saved = _accountCards[accountKey(in.id, storeLabel)];
        saved.state = card.state == ADIFAccountSignedIn ? ADIFAccountSignedIn : ADIFAccountSaved;
        saved.note = card.note;
        [saved refreshFromStore];
        [saved announceState];
        [self openGroup:@"settings.accounts"];
        [self.settings.scroll layoutSubtreeIfNeeded];
        [saved scrollRectToVisible:saved.bounds];
    } else {
        card.state = ADIFAccountSaved;
        card.note = @"";
        [card reloadFields];  // the password typed is not kept in the window
        [self rebuildAccounts];
        [_accountCards[accountKey(in.id, storeLabel)] ?: card announceState];
    }
    [self summarize];
    adifhost::enrichAccountChanged(in.legacySource);
    adifhost::lookupAccountsChanged(lookupKey() != before);
}

// Test Sign-In: the typed username and password stand in for the saved ones, which are not changed by a test.
- (void)accountCardTest:(ADIFAccountCard *)card {
    const Integration &in = *card.integration;
    NSString *label = card.isNew ? card.typedLabel : card.label;
    NSString *storeLabel = label.length ? label : nil;
    NSString *user = card.typedUser, *secret = card.typedSecret;
    if (!card.isNew) {
        if (!user.length) user = integrations::savedUser(in, storeLabel) ?: @"";
        if (!secret.length) secret = integrations::savedSecret(in, storeLabel) ?: @"";
    }
    NSString *testedUser = [user copy], *testedSecret = [secret copy], *testedLabel = [label copy] ?: @"";
    NSUInteger generation = ++card.testGeneration;
    card.state = ADIFAccountTesting;
    card.note = @"";
    [card refreshFromStore];
    __weak ADIFAccountCard *weakCard = card;
    __weak ADIFAccountsPage *weakSelf = self;
    integrations::testCredential(in, storeLabel, user, secret, ^(BOOL ok, NSString *message) {
        ADIFAccountCard *c = weakCard;
        ADIFAccountsPage *panel = weakSelf;
        if (!c || !panel || c.testGeneration != generation) return;  // a later test, or the card is gone
        const Integration &i = *c.integration;
        NSString *nowUser = c.typedUser, *nowSecret = c.typedSecret, *nowLabel = c.isNew ? c.typedLabel : c.label;
        if (!c.isNew) {
            NSString *saved = nowLabel.length ? nowLabel : nil;
            if (!nowUser.length) nowUser = integrations::savedUser(i, saved) ?: @"";
            if (!nowSecret.length) nowSecret = integrations::savedSecret(i, saved) ?: @"";
        }
        BOOL unchanged = [nowUser isEqualToString:testedUser] && [nowSecret isEqualToString:testedSecret] && [nowLabel isEqualToString:testedLabel];
        c.state = unchanged ? (ok ? ADIFAccountSignedIn : ADIFAccountSignInFailed) : ADIFAccountNone;
        c.note = unchanged ? (message ?: @"") : T(@"Credentials changed during the test. Test again.");
        [c refreshFromStore];
        [c announceState];
        [panel summarize];
    });
}

// Remove asks first (the base page's ask:): its saved sign-in goes with it, and with it what the account does, each function whose pill
// turns off without it (usesAccount; LoTW's upload, say, needs none: TQSL signs it). Answered Remove: the account's credential is deleted, and it
// leaves the list (and Look up moves on to the next callbook). The account is found again by its service and label when the answer comes,
// so the list made again meanwhile (a status, the accounts file read again) can't take another.
- (void)accountCardRemove:(ADIFAccountCard *)card {
    const Integration &in = *card.integration;
    std::string integration = in.id;
    NSString *label = [card.storeLabel copy], *name = T(ADIFString(in.name));
    if (label.length) name = [NSString stringWithFormat:@"%@ · %@", name, label];  // as its card's title says it
    NSMutableArray<NSString *> *uses = [NSMutableArray array];
    uint32_t caps = integrations::capabilities(in);
    for (ai::Capability c : ai::kCapabilities)
        if ((caps & c) && integrations::usesAccount(in, c)) [uses addObject:capabilityTitle(c)];
    NSString *details = uses.count ? TF(@"Its saved sign-in is deleted from this Mac, and what ADIF Lint does with it stops: {uses}.",
                                        @{@"uses" : [uses componentsJoinedByString:@", "]})
                                   : T(@"Its saved sign-in is deleted from this Mac.");
    if (card.lookup)
        details = [details stringByAppendingFormat:@" %@", T(@"Look up then uses the next callbook account in the list, if there is one.")];
    __weak ADIFAccountsPage *weakSelf = self;
    [self ask:TF(@"Remove the account {name}?", @{@"name" : name})
        details:details
         action:T(@"Remove")
           from:card
           then:^{
               ADIFAccountsPage *me = weakSelf;
               ADIFAccountCard *now = me ? me->_accountCards[accountKey(integration, label)] : nil;
               if (!now || now.isNew) return;  // gone meanwhile
               const Integration &i = *now.integration;
               std::string before = lookupKey();
               integrations::remove(i.id, now.storeLabel);
               settingsstatus::remember(i, now.storeLabel, false, nil);
               [me rebuildAccounts];
               [me summarize];
               adifhost::enrichAccountChanged(i.legacySource);
               adifhost::lookupAccountsChanged(lookupKey() != before);
           }];
}

// Back (or Cancel, when Add Account opened at this service): the account being set up is dropped.
- (void)accountCardCancel:(ADIFAccountCard *)card {
    if (card != _pendingAccount) return;
    if (_addDirect) {
        [self closeAddSheet:nil];
        return;
    }
    [_addFormStack removeArrangedSubview:card];
    [card removeFromSuperview];
    _pendingAccount = nil;
    _addForm.hidden = YES;
    _addChooser.hidden = NO;
    [self fitAddSheet:560];
    [_addSheet makeFirstResponder:_addSearch];
}

- (void)accountCardToggled:(ADIFAccountCard *)card on:(BOOL)on {
    std::string before = lookupKey();
    integrations::setEnabled(card.integrationId, card.storeLabel, on);
    [card refreshFromStore];
    [self refreshLookupPills];
    [self summarize];
    adifhost::enrichAccountChanged(card.integration->legacySource);
    adifhost::lookupAccountsChanged(lookupKey() != before);
}

// Settings at the account's card of a catalog id (Settings' showSource:, the shell, Spot Sources' Account... buttons).
- (void)showIntegration:(NSString *)integration {
    [self.settings refresh];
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
    [self.settings.scroll layoutSubtreeIfNeeded];
    [card scrollRectToVisible:card.bounds];
    [card focusFirstField];
}

// Each card's saved username again, and a blank password (Settings' refresh).
- (void)reloadAccountFields {
    for (ADIFAccountCard *card in _accountCards.allValues) {
        [card reloadUser];
        [self refreshCard:card];
    }
}

// What its group's heading says (Settings' summarize).
- (void)summarizeGroups {
    auto say = ^(NSString *ident, NSString *text) { [self say:text ofGroup:ident]; };
    // The accounts: how many are set up; each card's pills follow its store and the order.
    std::vector<ai::Account> accounts = settingsstatus::listed(Scope::Account);
    BOOL anyOn = NO;
    for (const ai::Account &a : accounts) anyOn |= a.enabled;
    say(@"settings.accounts", accounts.empty() ? T(@"none set up") : TP(@"{n} account", @"{n} accounts", (long long)accounts.size()));
    [self markGroup:@"settings.accounts" positive:anyOn];
    for (ADIFAccountCard *card in _accountCards.allValues) [self refreshCard:card];
    [self refreshCard:_pendingAccount];
}

+ (settingssearch::Entries)searchEntries {
    // The table, then each account set up, in its order, by the name its card shows (the service's, and a log's callsign): the list
    // of accounts as the status snapshot saw them, no Keychain read.
    settingssearch::Entries out = entries();
    for (const ai::Account &a : settingsstatus::listed(Scope::Account)) {
        const Integration *in = integrations::find(a.integration);
        if (!in) continue;
        NSString *label = ADIFString(a.label), *name = T(ADIFString(in->name));
        for (const settingssearch::Entry &e : accountCardEntries(*in, accountIdentifier(a.integration, label),
                                                                 label.length ? [NSString stringWithFormat:@"%@ · %@", name, label] : name))
            out.push_back(e);
    }
    return out;
}

@end
