// An account's card: see SettingsCards.h. What is saved for it comes from the status snapshot (StatusSnapshot.h), never the
// Keychain: until the snapshot knows the account, its pill says it is being checked.
#import "Settings/SettingsInternal.h"
#import "Settings/StatusSnapshot.h"
#import "Settings/Pages/AccountsPage.h"

#import "UI/Theme.h"
#import "UI/WrapRow.h"
#import "Foundation/L10n.h"

#import "Foundation/Strings.h"
#import "Foundation/Signposts.h"

using namespace settingsinternal;

namespace {

// What an account's card shows in its body, in its order, beyond the service's own labels (its catalog's): search finds them, and
// the card labels its rows and buttons from here.
const settingssearch::Entries &cardTable() {
    static const settingssearch::Entries table = {
        {@"account", @"account.capability.none", N(@"Sign-in only in this version of ADIF Lint")},
        {@"account", @"account.log", N(@"Log callsign"), nil, nullptr, true, nil, nil, true},
        {@"account", @"account.user", N(@"Username"), nil, nullptr, true, nil, nil, true},
        {@"account", @"account.save", N(@"Save")},
        {@"account", @"account.test", N(@"Test Sign-In")},
        {@"account", @"account.remove", N(@"Remove")},
    };
    return table;
}
NSString *cardLabel(NSString *control) { return settingssearch::label(cardTable(), @"account", control); }

}  // namespace

namespace settingsinternal {

settingssearch::Entries accountCardEntries(const Integration &in, NSString *card, NSString *title) {
    auto at = [&](NSString *control) { return [NSString stringWithFormat:@"%@/%@", card, control]; };
    const settingssearch::Entries &table = cardTable();
    settingssearch::Entries out = {{@"settings.accounts", card, title, nil, nullptr, false}};
    if (!integrations::capabilities(in)) out.push_back({@"settings.accounts", at(@"account.capability.none"), table[0].title});
    out.push_back({@"settings.accounts", at(@"account.log"), table[1].title, nil, nullptr, true, nil, nil, true});
    NSString *user = in.userLabel.empty() ? table[2].title : ADIFString(in.userLabel), *secret = ADIFString(in.secretLabel);
    out.push_back({@"settings.accounts", at(@"account.user"), user, nil, nullptr, true,
                   in.credential == adif::integrations::CredentialKind::Server ? @"http://localhost:3000" : user, nil, true});
    out.push_back({@"settings.accounts", at(@"account.secret"), secret, nil, nullptr, true, nil, nil, true});
    for (size_t i = 3; i < table.size(); ++i) out.push_back({@"settings.accounts", at(table[i].control), table[i].title});
    return out;
}

}  // namespace settingsinternal

namespace settingsinternal {

// A section's name inside a card: Station, Station Facts, LoTW Uploads...
NSTextField *cardHeading(NSString *title) {
    NSTextField *t = [NSTextField labelWithString:T(title)];
    t.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize weight:NSFontWeightSemibold];
    t.textColor = theme::faint();
    t.identifier = [@"profile.heading." stringByAppendingString:title];
    return t;
}

NSButton *chevronButton(id target, SEL action) {
    NSButton *chevron = [NSButton buttonWithImage:[NSImage new] target:target action:action];
    chevron.bordered = NO;
    chevron.imagePosition = NSImageOnly;
    chevron.contentTintColor = theme::faint();
    return chevron;
}

void setChevron(NSButton *chevron, BOOL expanded) {
    chevron.image = [NSImage imageWithSystemSymbolName:expanded ? @"chevron.down" : @"chevron.right" accessibilityDescription:nil];
    chevron.accessibilityLabel = expanded ? T(@"Collapse") : T(@"Expand");
}

}  // namespace settingsinternal

@implementation ADIFAccountCard {
    const integrations::Integration *_integration;
    ADIFCardLiftHeader *_header;
    ADIFCardGrip *_grip;
    NSImageView *_icon;
    NSButton *_chevron;
    NSTextField *_title, *_subtitle, *_failure;
    ADIFStatusPill *_statePill;
    NSMutableArray<ADIFCapabilityPill *> *_capabilities;  // what the service does in ADIF Lint, each with its state
    ADIFWrapRow *_capabilityRow;
    NSSwitch *_toggle;
    NSStackView *_root, *_body;
    NSView *_logRow, *_userRow, *_secretRow;
    NSTextField *_logField, *_userField;
    NSSecureTextField *_secretField;
    NSButton *_save, *_test, *_cancel, *_remove;
    BOOL _expanded;
    NSString *_filledUser;  // the username last put in its field: one typed over it is left when a snapshot arrives
}

- (instancetype)initWithIntegration:(const integrations::Integration *)integration
                              label:(NSString *)label
                              isNew:(BOOL)isNew
                            inSheet:(BOOL)inSheet
                              owner:(ADIFAccountsPage *)owner {
    self = [super initWithFrame:NSZeroRect];
    if (!self) return nil;
    _integration = integration;
    _inSheet = inSheet;
    self.label = label ?: @"";
    self.isNew = isNew;
    self.owner = owner;
    self.translatesAutoresizingMaskIntoConstraints = NO;
    [self buildCard];
    [self reloadUser];  // its pills: as its page refreshes it
    [self setExpanded:isNew];
    return self;
}

- (const integrations::Integration *)integration {
    return _integration;
}

- (std::string)integrationId {
    return _integration->id;
}

- (BOOL)expanded {
    return _expanded;
}

- (void)buildCard {
    const integrations::Integration &in = *_integration;
    _grip = [[ADIFCardGrip alloc] initWithFrame:NSZeroRect];
    _grip.image = [NSImage imageWithSystemSymbolName:@"line.3.horizontal" accessibilityDescription:nil] ?: [NSImage new];
    _grip.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:13 weight:NSFontWeightRegular];
    _grip.contentTintColor = theme::faint();
    _grip.toolTip = T(@"Drag to set the order");
    _grip.accessibilityLabel = T(@"Drag to set the order");
    [_grip.widthAnchor constraintEqualToConstant:12].active = YES;

    _icon = [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:ADIFString(in.symbol) accessibilityDescription:nil] ?: [NSImage new]];
    _icon.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:16 weight:NSFontWeightRegular];
    _icon.contentTintColor = theme::faint();
    [_icon.widthAnchor constraintEqualToConstant:22].active = YES;

    _title = [NSTextField labelWithString:@""];
    _title.font = [NSFont systemFontOfSize:NSFont.systemFontSize weight:NSFontWeightSemibold];
    _title.lineBreakMode = NSLineBreakByTruncatingTail;
    _subtitle = [NSTextField labelWithString:@""];
    _subtitle.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
    _subtitle.textColor = theme::faint();
    _subtitle.lineBreakMode = NSLineBreakByTruncatingTail;
    NSStackView *titles = [NSStackView stackViewWithViews:@[ _title, _subtitle ]];
    titles.orientation = NSUserInterfaceLayoutOrientationVertical;
    titles.alignment = NSLayoutAttributeLeading;
    titles.spacing = 1;
    titles.detachesHiddenViews = YES;
    [titles setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];

    _capabilities = [NSMutableArray array];
    uint32_t caps = integrations::capabilities(in);
    for (ai::Capability c : ai::kCapabilities)
        if (caps & c) [_capabilities addObject:capabilityPill(in, c)];
    NSArray<NSView *> *rowViews = _capabilities;
    if (!_capabilities.count) {  // a service whose functions this version doesn't have yet: its sign-in, and that said
        NSTextField *none = [NSTextField labelWithString:cardLabel(@"account.capability.none")];
        none.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
        none.textColor = theme::faint();
        none.identifier = @"account.capability.none";
        rowViews = @[ none ];
    }
    _capabilityRow = [ADIFWrapRow rowWithViews:rowViews];
    _capabilityRow.spacing = 5;
    _capabilityRow.translatesAutoresizingMaskIntoConstraints = NO;
    _capabilityRow.identifier = @"account.capabilities";
    _statePill = [ADIFStatusPill pill];
    _toggle = [[NSSwitch alloc] initWithFrame:NSZeroRect];
    _toggle.controlSize = NSControlSizeMini;  // a card's switch: small, in proportion to its heading, as every card's is
    _toggle.target = self;
    _toggle.action = @selector(toggled:);
    _chevron = chevronButton(self, @selector(toggleExpanded:));
    _title.identifier = @"account.title";
    _statePill.identifier = @"account.pill";
    _toggle.identifier = @"account.switch";
    _chevron.identifier = @"account.chevron";
    _toggle.hidden = _chevron.hidden = self.inSheet;
    _grip.hidden = self.inSheet || in.scope != integrations::Scope::Account;  // only the Accounts list has an order to set

    _header = [[ADIFCardLiftHeader alloc] initWithFrame:NSZeroRect];
    _header.translatesAutoresizingMaskIntoConstraints = NO;
    _header.identifier = @"account.header";
    _header.grip = _grip;
    __weak ADIFAccountCard *card = self;
    _grip.onMove = ^(ADIFCardMove move) {
        ADIFAccountCard *c = card;
        if (!c.isNew) [ADIFCardColumn move:c by:move];
    };
    if (!self.inSheet) {
        _header.onClick = ^{ [card toggleExpanded:nil]; };
        _header.menuMaker = ^NSMenu * { return [card moveMenu]; };
    }
    if (!self.inSheet && !self.isNew) {
        _header.onDragBegin = ^(NSPoint windowPoint) {
            ADIFAccountCard *c = card;
            if (!c.isNew) [ADIFCardColumn beginDragOf:c at:windowPoint];
        };
        _header.onDragMove = ^(NSEvent *event) { [ADIFCardColumn dragOf:card event:event]; };
        _header.onDragEnd = ^{ [ADIFCardColumn endDragOf:card]; };
    }
    NSStackView *head = [[NSStackView alloc] initWithFrame:NSZeroRect];
    head.translatesAutoresizingMaskIntoConstraints = NO;
    head.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    head.alignment = NSLayoutAttributeCenterY;
    head.spacing = 8;
    head.detachesHiddenViews = YES;
    [head addView:_grip inGravity:NSStackViewGravityLeading];
    [head addView:_icon inGravity:NSStackViewGravityLeading];
    [head addView:titles inGravity:NSStackViewGravityLeading];
    [head addView:_statePill inGravity:NSStackViewGravityTrailing];
    [head addView:_toggle inGravity:NSStackViewGravityTrailing];
    [head addView:_chevron inGravity:NSStackViewGravityTrailing];
    [_header addSubview:head];
    [_header addSubview:_capabilityRow];
    // The functions' pills under the name, from its left edge to the card's right one (they go on to a second line when narrow).
    [NSLayoutConstraint activateConstraints:@[
        [head.topAnchor constraintEqualToAnchor:_header.topAnchor], [head.leadingAnchor constraintEqualToAnchor:_header.leadingAnchor],
        [head.trailingAnchor constraintEqualToAnchor:_header.trailingAnchor],
        [_capabilityRow.topAnchor constraintEqualToAnchor:head.bottomAnchor constant:6],
        [_capabilityRow.leadingAnchor constraintEqualToAnchor:titles.leadingAnchor],
        [_capabilityRow.trailingAnchor constraintEqualToAnchor:_header.trailingAnchor],
        [_capabilityRow.bottomAnchor constraintEqualToAnchor:_header.bottomAnchor],
    ]];

    _logField = [NSTextField textFieldWithString:@""];
    _logField.delegate = self;
    _logField.identifier = @"account.log";
    _logRow = field(cardLabel(@"account.log"), _logField);
    _logRow.identifier = @"account.logrow";

    NSString *userLabel = in.userLabel.empty() ? T(settingssearch::title(cardTable(), @"account", @"account.user")) : T(ADIFString(in.userLabel));
    NSString *secretLabel = T(ADIFString(in.secretLabel));
    _userField = [NSTextField textFieldWithString:@""];
    _userField.placeholderString = in.credential == adif::integrations::CredentialKind::Server ? @"http://localhost:3000" : userLabel;
    _userField.delegate = self;
    _userField.identifier = @"account.user";
    _userRow = field(colon(userLabel), _userField);
    _userRow.hidden = in.credential == adif::integrations::CredentialKind::ApiKey;
    _userRow.identifier = @"account.userrow";

    _secretField = [[NSSecureTextField alloc] initWithFrame:NSZeroRect];
    _secretField.placeholderString = secretLabel;
    _secretField.delegate = self;
    _secretField.identifier = @"account.secret";
    _secretRow = field(colon(secretLabel), _secretField);

    _failure = wrapping(@"", NSFont.smallSystemFontSize, theme::error());
    _failure.identifier = @"account.failure";

    _save = [NSButton buttonWithTitle:self.isNew ? T(@"Add Account") : cardLabel(@"account.save") target:self action:@selector(saveTapped:)];
    _save.identifier = @"account.save";
    if (self.inSheet) _save.keyEquivalent = @"\r";
    _test = [NSButton buttonWithTitle:cardLabel(@"account.test") target:self action:@selector(testTapped:)];
    _test.identifier = @"account.test";
    _cancel = [NSButton buttonWithTitle:T(@"Back") target:self action:@selector(cancelTapped:)];
    _remove = [NSButton buttonWithTitle:cardLabel(@"account.remove") target:self action:@selector(removeTapped:)];
    _remove.identifier = @"account.remove";
    // Save and Test Sign-In lead the card's lower edge, Remove is at its lower right; setting one up, Test Sign-In leads and
    // Back and Add Account are at the lower right, as a sheet's buttons are.
    NSStackView *footer = [[NSStackView alloc] initWithFrame:NSZeroRect];
    footer.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    footer.alignment = NSLayoutAttributeCenterY;
    footer.spacing = 8;
    footer.detachesHiddenViews = YES;
    if (self.isNew) {
        [footer addView:_test inGravity:NSStackViewGravityLeading];
        [footer addView:_cancel inGravity:NSStackViewGravityTrailing];
        [footer addView:_save inGravity:NSStackViewGravityTrailing];
    } else {
        [footer addView:_save inGravity:NSStackViewGravityLeading];
        [footer addView:_test inGravity:NSStackViewGravityLeading];
        [footer addView:_remove inGravity:NSStackViewGravityTrailing];
    }

    NSString *purposeText = T(ADIFString(in.purpose));
    if (self.isNew && !canTest(in)) purposeText = [purposeText stringByAppendingFormat:@" %@", T(@"It has no sign-in test: the first time it is used checks the credentials.")];
    NSTextField *purposeLabel = [NSTextField wrappingLabelWithString:purposeText];
    purposeLabel.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
    purposeLabel.textColor = theme::faint();
    [purposeLabel setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSView *purpose = explainedLabel(purposeLabel, T(ADIFString(in.help)));
    _body = [[NSStackView alloc] initWithFrame:NSZeroRect];
    _body.translatesAutoresizingMaskIntoConstraints = NO;
    _body.orientation = NSUserInterfaceLayoutOrientationVertical;
    _body.alignment = NSLayoutAttributeLeading;
    _body.spacing = 10;
    _body.identifier = @"account.body";
    _body.detachesHiddenViews = YES;
    for (NSView *part in @[ purpose, _logRow, _userRow, _secretRow, _failure, footer ]) {
        [_body addArrangedSubview:part];
        [part.widthAnchor constraintEqualToAnchor:_body.widthAnchor].active = YES;
    }

    _root = [[NSStackView alloc] initWithFrame:NSZeroRect];
    _root.translatesAutoresizingMaskIntoConstraints = NO;
    _root.orientation = NSUserInterfaceLayoutOrientationVertical;
    _root.alignment = NSLayoutAttributeLeading;
    _root.spacing = 12;
    _root.detachesHiddenViews = YES;
    [_root addArrangedSubview:_header];
    [_root addArrangedSubview:_body];
    [_header.widthAnchor constraintEqualToAnchor:_root.widthAnchor].active = YES;
    [_body.widthAnchor constraintEqualToAnchor:_root.widthAnchor].active = YES;
    [self addSubview:_root];
    [NSLayoutConstraint activateConstraints:@[
        [_root.topAnchor constraintEqualToAnchor:self.topAnchor constant:12],
        [_root.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-12],
        [_root.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:14],
        [_root.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-14],
    ]];
}

// The heading's menu: the moves, for those who would rather not drag.
- (NSMenu *)moveMenu {
    if (self.isNew || self.inSheet) return nil;
    NSMenu *menu = [[NSMenu alloc] init];
    [[menu addItemWithTitle:T(@"Move Up") action:@selector(moveUp:) keyEquivalent:@""] setTarget:_grip];
    [[menu addItemWithTitle:T(@"Move Down") action:@selector(moveDown:) keyEquivalent:@""] setTarget:_grip];
    [[menu addItemWithTitle:T(@"Move to Top") action:@selector(moveToTop:) keyEquivalent:@""] setTarget:_grip];
    return menu;
}

// While dragged, its place in the list: a gap with a dashed edge, where it will drop. Its contents are made transparent,
// not hidden: the window sends the rest of the drag (the moves, the release) to the view the press was in, its heading,
// and sends nothing to a hidden view.
- (void)setPlaceholder:(BOOL)placeholder {
    _placeholder = placeholder;
    _root.alphaValue = placeholder ? 0 : 1;
    [self setNeedsDisplay:YES];
}

- (void)drawRect:(NSRect)dirtyRect {
    if (!self.placeholder) {
        [super drawRect:dirtyRect];
        return;
    }
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 1, 1) xRadius:10 yRadius:10];
    [[NSColor.controlAccentColor colorWithAlphaComponent:0.08] setFill];
    [path fill];
    CGFloat dash[] = {5, 4};
    [path setLineDash:dash count:2 phase:0];
    path.lineWidth = 1.5;
    [[NSColor.controlAccentColor colorWithAlphaComponent:0.6] setStroke];
    [path stroke];
}

- (NSString *)storeLabel {
    return self.label.length ? self.label : nil;
}

// The pills, the toggle, the buttons and the fields' placeholders, from what is saved (the status snapshot) and what the last action
// left.
- (void)refreshFromStore {
    const integrations::Integration &in = *_integration;
    SIGNPOST_INTERVAL_FOR(signposts::settings(), "refreshFromStore", in.id.c_str());
    BOOL testable = canTest(in);
    NSString *store = self.storeLabel;
    const integrations::Saved *known = self.isNew ? nullptr : settingsstatus::credential(in, store);
    BOOL checking = !self.isNew && !known;  // not in a snapshot yet: counted as saved until it is
    BOOL saved = !self.isNew && (known ? known->saved : YES);
    BOOL on = !self.isNew && integrations::enabled(in.id, store);

    NSString *shown = self.isNew ? self.typedLabel : self.label;
    NSString *name = T(ADIFString(in.name));
    _title.stringValue = shown.length ? [NSString stringWithFormat:@"%@ · %@", name, shown] : name;
    NSString *user = known ? known->user : nil;
    _subtitle.stringValue = checking ? @""
                            : in.credential == adif::integrations::CredentialKind::ApiKey ? (saved ? T(ADIFString(in.secretLabel)) : @"")
                                                                                          : user ?: @"";
    _subtitle.hidden = _subtitle.stringValue.length == 0;
    _toggle.state = on ? NSControlStateValueOn : NSControlStateValueOff;
    _toggle.accessibilityLabel = _title.stringValue;

    NSString *text;
    BOOL failed = NO, positive = NO;
    if (checking) text = T(@"Checking...");
    else if (!self.isNew && !saved) text = T(@"Not set");
    else if (!self.isNew && !on) text = T(@"Off");
    else if (self.state == ADIFAccountTesting) text = T(@"Signing in...");
    else if (self.state == ADIFAccountSignInFailed) {
        text = T(@"Sign-in failed");
        failed = YES;
    } else if (self.state == ADIFAccountSaveFailed) {
        text = T(@"Not saved");
        failed = YES;
    } else if (self.state == ADIFAccountSignedIn) {
        text = T(@"Signed in");
        positive = YES;
    } else if (self.isNew) text = testable ? T(@"Not signed in") : T(@"Not tested");
    else {
        // Saved. A service with no sign-in test is saved all the same; its tooltip says the first use checks it.
        text = T(@"Saved##summary");
        positive = YES;
    }
    _statePill.stringValue = text;
    _statePill.failed = failed;
    _statePill.positive = positive;
    _statePill.toolTip = self.note.length ? self.note
                         : !self.isNew && saved && !testable
                             ? TF(@"Saved. {name} has no sign-in test: the first time ADIF Lint uses it checks the credentials.", @{@"name" : name})
                             : nil;
    _failure.stringValue = failed ? (self.note ?: @"") : @"";

    _save.enabled = !self.isNew || !testable || self.state == ADIFAccountSignedIn || self.state == ADIFAccountSaveFailed;
    _test.hidden = !testable;
    _test.enabled = self.state != ADIFAccountTesting;
    _cancel.title = self.isNew && [self.owner addSheetIsDirect] ? T(@"Cancel") : T(@"Back");

    // A new account of a service with one for each logbook names its log: needed when the first account (unnamed) exists (whether
    // one is saved, never its secret).
    const integrations::Saved *first = in.manyAccounts() ? settingsstatus::credential(in, nil) : nullptr;
    BOOL firstExists = first && first->saved && !integrations::testing(in, nil);
    _logRow.hidden = !(self.isNew && in.manyAccounts());
    _logField.placeholderString = firstExists ? T(@"Callsign") : T(@"Callsign (optional for your first logbook)");
    _secretField.placeholderString = saved ? T(@"Saved (type to replace)")
                                     : in.credential == adif::integrations::CredentialKind::Server ? T(@"Optional: only if it has one")
                                                                                                   : T(ADIFString(in.secretLabel));
    [self refreshCapabilities:saved on:on];
}

// Each function's pill: ready, in use (Look up's account), needing something (said in its tooltip), or off with the account.
- (void)refreshCapabilities:(BOOL)saved on:(BOOL)on {
    const integrations::Integration &in = *_integration;
    ai::Account account{in.id, ADIFStd(self.label), on == YES};
    const ai::Account *lookup = self.isNew ? nullptr : settingsstatus::lookupAccount();
    const integrations::Integration *lookupIn = lookup ? integrations::find(lookup->integration) : nullptr;
    for (ADIFCapabilityPill *pill in _capabilities) {
        ai::Capability c = (ai::Capability)pill.capability;
        NSString *use = capabilityUse(in, c);
        pill.title = capabilityTitle(c);
        if (self.isNew) {  // being set up: what it will do
            pill.state = ADIFCapabilityReady;
            pill.toolTip = use;
            continue;
        }
        BOOL off = integrations::usesAccount(in, c) && (!saved || !on);
        NSString *why = settingsstatus::unmet(account, c);
        if (c == ai::kCallbookLookup && self.lookup && !off && !why) {
            pill.title = T(@"Used for lookup");
            pill.state = ADIFCapabilityActive;
            pill.toolTip = [use stringByAppendingFormat:@" %@", T(@"Look up uses this account: the first callbook account in the list that is on. Drag another "
                                                                  @"above it to change that.")];
        } else if (off) {
            pill.state = ADIFCapabilityOff;
            pill.toolTip = [why ?: T(@"The account is off: switch it on to use it.") stringByAppendingFormat:@" %@", use];
        } else if (why) {
            pill.state = ADIFCapabilityNeeds;
            pill.toolTip = [why stringByAppendingFormat:@" %@", use];
        } else {
            pill.state = ADIFCapabilityReady;
            pill.toolTip = c == ai::kCallbookLookup && lookupIn
                               ? [use stringByAppendingFormat:@" %@", TF(@"Look up uses {name}, above it in the list: drag this one higher to use it instead.",
                                                                         @{@"name" : T(ADIFString(lookupIn->name))})]
                               : use;
        }
    }
    [_capabilityRow setNeedsLayout:YES];
}

// The saved username; the password box is left blank, as the saved password is never shown.
- (void)reloadFields {
    [self reloadUser];
    [self refreshFromStore];
}

- (void)reloadUser {
    const integrations::Saved *known = self.isNew ? nullptr : settingsstatus::credential(*_integration, self.storeLabel);
    _filledUser = (known ? known->user : nil) ?: @"";
    _userField.stringValue = _filledUser;
    _secretField.stringValue = @"";
}

- (void)userArrived {
    if (self.isNew || ![_userField.stringValue isEqualToString:_filledUser ?: @""]) return;
    const integrations::Saved *known = settingsstatus::credential(*_integration, self.storeLabel);
    _filledUser = known ? known->user ?: @"" : @"";
    _userField.stringValue = _filledUser;
}

- (void)setExpanded:(BOOL)expanded {
    _expanded = expanded;
    _body.hidden = !expanded;
    setChevron(_chevron, expanded);
}

- (void)focusFirstField {
    NSView *first = !_logRow.hidden ? _logField : !_userRow.hidden ? _userField : _secretField;
    [self.window makeFirstResponder:first];
}

- (NSString *)typedUser {
    return [_userField.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
}

- (NSString *)typedSecret {
    return _secretField.stringValue;
}

- (NSString *)typedLabel {
    if (_logRow.hidden) return @"";
    return [[_logField.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] uppercaseString];
}

- (void)toggleExpanded:(id)sender {
    [self setExpanded:!_expanded];
}

- (void)toggled:(NSSwitch *)sender {
    [self.owner accountCardToggled:self on:sender.state == NSControlStateValueOn];
}

- (void)saveTapped:(id)sender {
    [self.owner accountCardSave:self];
}

- (void)testTapped:(id)sender {
    [self.owner accountCardTest:self];
}

- (void)cancelTapped:(id)sender {
    [self.owner accountCardCancel:self];
}

- (void)removeTapped:(id)sender {
    [self.owner accountCardRemove:self];
}

// A new account's sign-in is for the details it was made with: changing them means signing in again.
- (void)controlTextDidChange:(NSNotification *)notification {
    if (self.isNew) {
        ++self.testGeneration;
        self.state = ADIFAccountNone;
        self.note = @"";
    }
    [self refreshFromStore];
}

@end
