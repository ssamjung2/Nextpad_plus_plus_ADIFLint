// An account's card: see SettingsCards.h. What is saved for it comes from the status snapshot (StatusSnapshot.h), never the
// Keychain: until the snapshot knows the account, its pill says it is being checked.
#import "Settings/SettingsInternal.h"
#import "Settings/StatusSnapshot.h"
#import "Settings/Pages/AccountsPage.h"

#import "UI/ToolPane.h"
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
        {@"account", @"account.log", N(@"Log callsign"), nil, nullptr, true},
        {@"account", @"account.user", N(@"Username"), nil, nullptr, true},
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
    // Its name is its switch's (a row named as the card): search finds the switch by it, and shows it with the card opened. Each row
    // is placed in the card by its name (QRZ.com · K1ABC), so the same row of two accounts reads apart; a row the card hides is left
    // out: Log callsign (a new card's only: these are saved accounts'), and the user row of a service signed in with a key alone.
    settingssearch::Entries out = {{@"settings.accounts", at(@"account.switch"), title, nil, nullptr, false}};
    if (!integrations::capabilities(in)) out.push_back({@"settings.accounts", at(@"account.capability.none"), table[0].title});
    NSString *user = in.userLabel.empty() ? table[2].title : ADIFString(in.userLabel), *secret = ADIFString(in.secretLabel);
    if (in.credential != adif::integrations::CredentialKind::ApiKey)
        out.push_back({@"settings.accounts", at(@"account.user"), user, nil, nullptr, true,
                       in.credential == adif::integrations::CredentialKind::Server ? @"http://localhost:3000" : user});
    out.push_back({@"settings.accounts", at(@"account.secret"), secret, nil, nullptr, true});
    for (size_t i = 3; i < table.size(); ++i) out.push_back({@"settings.accounts", at(table[i].control), table[i].title});
    for (settingssearch::Entry &e : out) e.within = title;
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

NSButton *disclosureButton(id target, SEL action, NSString *name) {
    NSButton *disclosure = [[NSButton alloc] initWithFrame:NSZeroRect];
    disclosure.bezelStyle = NSBezelStyleDisclosure;
    [disclosure setButtonType:NSButtonTypePushOnPushOff];  // off: closed, pointing inward; on: open, pointing down (AppKit's own)
    disclosure.title = @"";
    disclosure.target = target;
    disclosure.action = action;
    disclosure.refusesFirstResponder = YES;
    disclosure.accessibilityLabel = name;
    disclosure.accessibilityRole = NSAccessibilityDisclosureTriangleRole;  // said as AppKit's own, whatever the button's cell reports
    [disclosure setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    return disclosure;
}

void setDisclosed(NSButton *disclosure, BOOL open) {
    disclosure.state = open ? NSControlStateValueOn : NSControlStateValueOff;
}

}  // namespace settingsinternal

@implementation ADIFAccountCard {
    const integrations::Integration *_integration;
    ADIFCardLiftHeader *_header;
    ADIFCardGrip *_grip;
    NSImageView *_icon;
    NSButton *_disclosure;
    NSTextField *_title, *_subtitle, *_failure;
    ADIFStatusPill *_statePill;
    NSMutableArray<ADIFCapabilityPill *> *_capabilities;  // what the service does in ADIF Lint, each with its state
    ADIFWrapRow *_capabilityRow;
    NSSwitch *_toggle;
    ADIFSettingRow *_switchRow;  // its switch, the first row of its body, named as the card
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
    _toggle.controlSize = NSControlSizeMini;  // Settings' switch: the mini size every switch in Settings is
    _toggle.target = self;
    _toggle.action = @selector(toggled:);
    _disclosure = disclosureButton(self, @selector(toggleExpanded:), @"");
    _title.identifier = @"account.title";
    _statePill.identifier = @"account.pill";
    _toggle.identifier = @"account.switch";
    _disclosure.identifier = @"account.disclosure";
    _toggle.hidden = _disclosure.hidden = self.inSheet;
    _grip.hidden = self.inSheet || in.scope != integrations::Scope::Account;  // only the Accounts list has an order to set

    _header = [[ADIFCardLiftHeader alloc] initWithFrame:NSZeroRect];
    _header.translatesAutoresizingMaskIntoConstraints = NO;
    _header.identifier = @"account.header";
    _header.grip = _grip;
    __weak ADIFAccountCard *card = self;
    if (!self.inSheet) {
        _header.onClick = ^{ [card toggleExpanded:nil]; };
        _header.menuMaker = ^NSMenu * { return [ADIFCardColumn moveMenuFor:card]; };  // none for one being set up: it is in no list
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
    // The disclosure triangle at the leading edge (HIG, Disclosure controls), the handle at the far end, as the Map's cards have it.
    [head addView:_disclosure inGravity:NSStackViewGravityLeading];
    [head addView:_icon inGravity:NSStackViewGravityLeading];
    [head addView:titles inGravity:NSStackViewGravityLeading];
    [head addView:_statePill inGravity:NSStackViewGravityTrailing];  // On or Off shows here while the card is closed: its pill
    [head addView:_grip inGravity:NSStackViewGravityTrailing];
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
    _logRow = settingRow(cardLabel(@"account.log"), nil, nil, @[ steady(_logField) ]);
    _logRow.identifier = @"account.logrow";

    NSString *userLabel = in.userLabel.empty() ? T(settingssearch::title(cardTable(), @"account", @"account.user")) : T(ADIFString(in.userLabel));
    NSString *secretLabel = T(ADIFString(in.secretLabel));
    _userField = [NSTextField textFieldWithString:@""];
    _userField.placeholderString = in.credential == adif::integrations::CredentialKind::Server ? @"http://localhost:3000" : userLabel;
    _userField.delegate = self;
    _userField.identifier = @"account.user";
    _userRow = settingRow(userLabel, nil, nil, @[ steady(_userField) ]);
    _userRow.hidden = in.credential == adif::integrations::CredentialKind::ApiKey;
    _userRow.identifier = @"account.userrow";

    _secretField = [[NSSecureTextField alloc] initWithFrame:NSZeroRect];
    _secretField.placeholderString = secretLabel;
    _secretField.delegate = self;
    _secretField.identifier = @"account.secret";
    _secretRow = settingRow(secretLabel, nil, nil, @[ steady(_secretField) ]);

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
    // In the list, Save, Test Sign-In and Remove at the card's trailing edge, as Settings' button rows are; setting one up in Add
    // Account, Test Sign-In leads and Back and Add Account are at the lower right, as a sheet's buttons are.
    NSView *footer;
    if (self.isNew) {
        NSStackView *sheetButtons = [[NSStackView alloc] initWithFrame:NSZeroRect];
        sheetButtons.orientation = NSUserInterfaceLayoutOrientationHorizontal;
        sheetButtons.alignment = NSLayoutAttributeCenterY;
        sheetButtons.spacing = 8;
        sheetButtons.detachesHiddenViews = YES;
        [sheetButtons addView:_test inGravity:NSStackViewGravityLeading];
        [sheetButtons addView:_cancel inGravity:NSStackViewGravityTrailing];
        [sheetButtons addView:_save inGravity:NSStackViewGravityTrailing];
        footer = sheetButtons;
    } else {
        footer = trailingButtons(@[ _save, _test, _remove ]);
    }

    NSString *purposeText = T(ADIFString(in.purpose));
    if (self.isNew && !canTest(in)) purposeText = [purposeText stringByAppendingFormat:@" %@", T(@"It has no sign-in test: the first time it is used checks the credentials.")];
    NSTextField *purposeLabel = [NSTextField wrappingLabelWithString:purposeText];
    purposeLabel.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
    purposeLabel.textColor = theme::faint();
    [purposeLabel setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    // In the list, the account's switch is the body's first row (one setting a row, the Settings plan's section 5; not in the heading:
    // the pill there says Off while it is off), named as the card, the service's purpose under it and its help behind the i. Setting one
    // up, the purpose alone (it has no switch until it is saved).
    NSView *purpose = self.inSheet ? explainedLabel(purposeLabel, T(ADIFString(in.help)), T(ADIFString(in.name)))
                                   : (_switchRow = settingRow(@"", purposeText, T(ADIFString(in.help)), @[ _toggle ]));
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

// For VoiceOver the card is one thing, named as its heading names it, with its moves in the list as its actions (only those it can
// make now) and the keys that make them as its help; its heading, pills and fields are inside it.
- (BOOL)isAccessibilityElement {
    return YES;
}
- (NSAccessibilityRole)accessibilityRole {
    return NSAccessibilityGroupRole;
}
- (NSString *)accessibilityLabel {
    return _title.stringValue;
}
- (NSArray<NSAccessibilityCustomAction *> *)accessibilityCustomActions {
    return [ADIFCardColumn moveActionsFor:self];
}
- (NSString *)accessibilityHelp {
    return [ADIFCardColumn moveActionsFor:self].count ? T(@"Option-Up Arrow and Option-Down Arrow move this card") : nil;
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

// Its name and state said, and why it failed: after Test Sign-In or Save the keyboard is on the button, away from the pill and the note.
- (void)announceState {
    NSString *said = TF(@"{account}: {result}", @{@"account" : _title.stringValue ?: @"", @"result" : _statePill.stringValue ?: @""});
    if (_statePill.failed && self.note.length) said = [said stringByAppendingFormat:@" %@", self.note];
    ui::announce(said);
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
    _switchRow.name.stringValue = _toggle.accessibilityLabel = _disclosure.accessibilityLabel = _title.stringValue;

    NSString *text;
    BOOL failed = NO, positive = NO;
    if (checking) text = T(@"Checking…");
    else if (!self.isNew && !saved) text = T(@"Not set");
    else if (!self.isNew && !on) text = T(@"Off");
    else if (self.state == ADIFAccountTesting) text = T(@"Signing in…");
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
    setDisclosed(_disclosure, expanded);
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
