// Copyright (C) 2026 Andrew Blessing
// SPDX-License-Identifier: GPL-3.0-or-later

// A station profile's card: see SettingsCards.h. Its parts: the fields' and facts' names; the card, its heading and its body (station
// fields, Station Facts, LoTW signing, logbook accounts); TQSL's certificates; the logbook accounts and the fields laid on a profile;
// opening, and the buttons' actions. TQSL's certificates and Station Locations come from the status snapshot (StatusSnapshot.h), read
// once for every card, never on the main thread.
#import "Settings/SettingsInternal.h"
#import "Settings/StatusSnapshot.h"
#import "Settings/Pages/StationPage.h"

#import "UI/Theme.h"
#import "UI/WrapRow.h"
#import "Foundation/L10n.h"

#import "Services/Lookup.h"
#import "Services/Station.h"
#import "Services/Tqsl.h"
#import "Services/TqslCertificates.h"

#include "adif_profiles.h"

#import "Foundation/Strings.h"
#import "Foundation/Signposts.h"

using namespace settingsinternal;

#pragma mark - The names of the fields

// The station fields' names and hints, in adif::kProfileFields' order.
static NSString *const kProfileFieldTitles[] = {N(@"Callsign"), N(@"Operator"), N(@"Grid"),    N(@"State"),
                                                N(@"County"),   N(@"Rig"),      N(@"Antenna"), N(@"Power (W)")};
// Each is written into every QSO New QSO logs with the profile; the field's ADIF name is its tooltip.
static NSString *const kProfileFieldHints[] = {N(@"e.g. KW9D"),  N(@"If someone else operates"), N(@"e.g. EN52wa"), N(@"e.g. IN"),
                                               N(@"e.g. Marion"), N(@"e.g. KX2"), N(@"e.g. End-fed half-wave"), N(@"Watts, e.g. 5")};
// Station Facts: what Operating Aids' scripts say that ADIF has no field for (adif::kStationFacts' order).
static NSString *const kFactTitles[] = {N(@"Name"), N(@"QTH"), N(@"Licensed"), N(@"Age##person"), N(@"Weather"), N(@"Club"), N(@"About")};
static NSString *const kFactHints[] = {N(@"As you give it, e.g. Andy"), N(@"e.g. Indianapolis, Indiana"), N(@"The year, e.g. 1998"),
                                       N(@"Only if you like to give it"), N(@"e.g. Sunny, 15 C"),        N(@"e.g. Indianapolis DX Club"),
                                       N(@"A line for the About script")};

static std::string trimmedStd(NSString *s) {
    return ADIFStd([s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"");
}

#pragma mark - The card

@implementation ADIFProfileCard {
    adif::StationProfile _saved;
    BOOL _chosen, _expanded;
    ADIFCardLiftHeader *_header;
    NSButton *_disclosure;
    NSTextField *_title, *_subtitle, *_certificateNote, *_status;
    NSPopUpButton *_certificate;                       // TQSL's certificates; the profile's chosen
    NSButton *_passphrase;                             // Enter Passphrase... or Forget Passphrase, for the one chosen
    BOOL _passphraseSaved;                             // one saved for the chosen one's callsign (Forget Passphrase)
    std::vector<adif::TqslCertificate> _certificates;  // in the popup's order, after The Station Location's own
    ADIFStatusPill *_newQsoPill, *_lotwPill, *_defaultPill;
    NSStackView *_body;
    NSView *_factsHeading;
    NSTextField *_name;
    NSMutableArray<NSTextField *> *_fieldBoxes, *_factBoxes;
    NSComboBox *_tqslLocation;
    NSMutableArray<NSPopUpButton *> *_linkPopups;
    std::vector<std::string> _linkIntegrations;
    NSButton *_save, *_revert, *_use, *_makeDefault, *_duplicate, *_remove;
}

- (instancetype)initWithProfile:(const adif::StationProfile &)profile owner:(ADIFStationPage *)owner {
    self = [super initWithFrame:NSZeroRect];
    if (!self) return nil;
    self.owner = owner;
    self.translatesAutoresizingMaskIntoConstraints = NO;
    _fieldBoxes = [NSMutableArray array];
    _factBoxes = [NSMutableArray array];
    _linkPopups = [NSMutableArray array];
    [self buildCard];
    _saved = profile;
    self.profileName = ADIFString(profile.name);
    [self fillFields];
    [self setExpanded:NO];
    return self;
}

- (BOOL)expanded {
    return _expanded;
}

- (NSTextField *)box:(NSString *)hint identifier:(NSString *)ident {
    NSTextField *f = [NSTextField textFieldWithString:@""];
    f.placeholderString = T(hint);
    f.delegate = self;
    f.identifier = ident;
    return f;
}

- (void)buildCard {
    NSImageView *icon =
        [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:@"person.crop.circle" accessibilityDescription:nil] ?: [NSImage new]];
    icon.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:16 weight:NSFontWeightRegular];
    icon.contentTintColor = theme::faint();
    [icon.widthAnchor constraintEqualToConstant:22].active = YES;
    _title = [NSTextField labelWithString:@""];
    _title.font = [NSFont systemFontOfSize:NSFont.systemFontSize weight:NSFontWeightSemibold];
    _title.lineBreakMode = NSLineBreakByTruncatingTail;
    _title.identifier = @"profile.title";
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
    _lotwPill = [ADIFStatusPill pill];
    _lotwPill.stringValue = @"LoTW";
    _lotwPill.identifier = @"profile.lotw";
    _newQsoPill = [ADIFStatusPill pill];
    _newQsoPill.stringValue = T(@"Active");
    _newQsoPill.positive = YES;
    _newQsoPill.toolTip = T(@"In use now: New QSO writes this profile's fields into each QSO, and Sync's Station fields step uses it.");
    _newQsoPill.identifier = @"profile.newqso";
    _defaultPill = [ADIFStatusPill pill];
    _defaultPill.stringValue = T(@"Default");
    _defaultPill.toolTip = T(@"The default profile: the one in use each time Nextpad++ starts.");
    _defaultPill.identifier = @"profile.default";
    _disclosure = disclosureButton(self, @selector(toggleExpanded:), @"");  // named by the profile (refreshHeading)
    _disclosure.identifier = @"profile.disclosure";
    _header = [[ADIFCardLiftHeader alloc] initWithFrame:NSZeroRect];
    _header.translatesAutoresizingMaskIntoConstraints = NO;
    __weak ADIFProfileCard *card = self;
    _header.onClick = ^{ [card toggleExpanded:nil]; };
    NSStackView *head = [[NSStackView alloc] initWithFrame:NSZeroRect];
    head.translatesAutoresizingMaskIntoConstraints = NO;
    head.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    head.alignment = NSLayoutAttributeCenterY;
    head.spacing = 8;
    head.detachesHiddenViews = YES;
    [head addView:_disclosure inGravity:NSStackViewGravityLeading];  // at the leading edge (HIG, Disclosure controls)
    [head addView:icon inGravity:NSStackViewGravityLeading];
    [head addView:titles inGravity:NSStackViewGravityLeading];
    [head addView:_lotwPill inGravity:NSStackViewGravityTrailing];
    [head addView:_defaultPill inGravity:NSStackViewGravityTrailing];
    [head addView:_newQsoPill inGravity:NSStackViewGravityTrailing];
    [_header addSubview:head];
    [NSLayoutConstraint activateConstraints:@[
        [head.topAnchor constraintEqualToAnchor:_header.topAnchor], [head.bottomAnchor constraintEqualToAnchor:_header.bottomAnchor],
        [head.leadingAnchor constraintEqualToAnchor:_header.leadingAnchor], [head.trailingAnchor constraintEqualToAnchor:_header.trailingAnchor],
    ]];

    NSMutableArray<NSView *> *parts = [NSMutableArray array];
    // Station: its name and the fields New QSO writes into each QSO.
    [parts addObject:cardHeading(N(@"Station"))];
    _name = [self box:@"Such as Home, Portable or Club" identifier:@"profile.name"];
    [parts addObject:settingRow(T(@"Profile name"), nil, nil, @[ steady(_name) ])];
    for (size_t i = 0; i < std::size(adif::kProfileFields); ++i) {
        NSTextField *f = [self box:kProfileFieldHints[i] identifier:[@"profile.field." stringByAppendingString:@(adif::kProfileFields[i])]];
        f.toolTip = TF(@"{field}, written with each QSO", @{@"field" : @(adif::kProfileFields[i])});
        [_fieldBoxes addObject:f];
        [parts addObject:settingRow(T(kProfileFieldTitles[i]), nil, nil, @[ steady(f) ])];
    }
    // Station Facts: what the scripts say, never written into a QSO.
    _factsHeading = cardHeading(N(@"Station Facts"));
    [parts addObject:_factsHeading];
    [parts addObject:wrapping(@"What Operating Aids' scripts say of your station, as {MYNAME}, {MYQTH}, {MYRIG} and the rest. Name, QTH, licensed, "
                              @"age, weather, club and about stay here, never written into a QSO; leave any empty.",
                              theme::small(), theme::faint())];
    for (size_t i = 0; i < std::size(adif::kStationFacts); ++i) {
        NSTextField *f = [self box:kFactHints[i] identifier:[@"profile.fact." stringByAppendingString:@(adif::kStationFacts[i])]];
        [_factBoxes addObject:f];
        [parts addObject:settingRow(T(kFactTitles[i]), nil, nil, @[ steady(f) ])];
    }
    // LoTW uploads: the TQSL Station Location and certificate they sign with.
    [parts addObject:cardHeading(N(@"LoTW Uploads"))];
    _tqslLocation = [[NSComboBox alloc] initWithFrame:NSZeroRect];
    [self refreshLocations];
    _tqslLocation.delegate = self;
    _tqslLocation.identifier = @"profile.tqsllocation";
    _tqslLocation.target = self;
    _tqslLocation.action = @selector(changed:);
    [parts addObject:settingRow(T(@"TQSL Location"), nil, nil, @[ steady(_tqslLocation) ])];
    // TQSL's certificates; choosing one whose key has a passphrase asks for it.
    _certificate = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    _certificate.identifier = @"profile.certificate";
    _certificate.target = self;
    _certificate.action = @selector(certificateChosen:);
    [parts addObject:settingRow(T(@"TQSL Certificate"), nil, nil, @[ steady(_certificate) ])];
    _certificateNote = [NSTextField wrappingLabelWithString:@""];
    _certificateNote.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
    _certificateNote.textColor = theme::faint();
    _certificateNote.identifier = @"profile.certificatenote";
    [_certificateNote setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    _passphrase = [NSButton buttonWithTitle:T(@"Enter Passphrase…") target:self action:@selector(passphraseTapped:)];
    _passphrase.identifier = @"profile.passphrase";
    NSStackView *noteRow = [NSStackView stackViewWithViews:@[ _certificateNote, _passphrase ]];
    noteRow.alignment = NSLayoutAttributeTop;
    noteRow.spacing = 8;
    noteRow.detachesHiddenViews = YES;
    [parts addObject:noteRow];
    // Logbook accounts: which of the per-logbook services' accounts its QSOs use.
    std::vector<const integrations::Integration *> logbooks;
    for (const integrations::Integration *in : integrations::supportedIntegrations(Scope::Account))
        if (in->manyAccounts()) logbooks.push_back(in);
    if (!logbooks.empty()) {
        [parts addObject:cardHeading(N(@"Logbook Accounts"))];
        [parts addObject:wrapping(@"Which account this profile's QSOs use with a service that has one for each logbook. By the log's callsign: "
                                  @"the account named with the log's station callsign, else the first.",
                                  theme::small(), theme::faint())];
        for (const integrations::Integration *in : logbooks) {
            NSPopUpButton *popup = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
            popup.target = self;
            popup.action = @selector(changed:);
            popup.identifier = [@"profile.link." stringByAppendingString:ADIFString(in->id)];
            [_linkPopups addObject:popup];
            _linkIntegrations.push_back(in->id);
            [parts addObject:settingRow(T(ADIFString(in->name)), nil, nil, @[ steady(popup) ])];
        }
    }
    _status = wrapping(@"", theme::small(), theme::faint());
    _status.identifier = @"profile.status";
    [parts addObject:_status];
    _save = [NSButton buttonWithTitle:T(@"Save") target:self action:@selector(saveTapped:)];
    _revert = [NSButton buttonWithTitle:T(@"Revert") target:self action:@selector(revertTapped:)];
    _use = [NSButton buttonWithTitle:T(@"Activate") target:self action:@selector(useTapped:)];
    _use.identifier = @"profile.activate";
    _use.toolTip = T(@"Use this profile now: New QSO and Sync write its station fields");
    _makeDefault = [NSButton buttonWithTitle:T(@"Default") target:self action:@selector(defaultTapped:)];
    _makeDefault.identifier = @"profile.makedefault";
    _makeDefault.toolTip = T(@"Make this the default profile: the one in use each time Nextpad++ starts");
    _duplicate = [NSButton buttonWithTitle:T(@"Duplicate") target:self action:@selector(duplicateTapped:)];
    _remove = [NSButton buttonWithTitle:T(@"Remove") target:self action:@selector(removeTapped:)];
    // At the trailing edge (Settings' button rows), on as many lines as the card's width needs: the page fits Settings' one width.
    ADIFWrapRow *footer = trailingButtons(@[ _save, _revert, _use, _makeDefault, _duplicate, _remove ]);
    [parts addObject:footer];

    _body = [[NSStackView alloc] initWithFrame:NSZeroRect];
    _body.translatesAutoresizingMaskIntoConstraints = NO;
    _body.orientation = NSUserInterfaceLayoutOrientationVertical;
    _body.alignment = NSLayoutAttributeLeading;
    _body.spacing = 8;
    _body.detachesHiddenViews = YES;
    _body.identifier = @"profile.body";
    for (NSView *part in parts) {
        [_body addArrangedSubview:part];
        [part.widthAnchor constraintEqualToAnchor:_body.widthAnchor].active = YES;
        if ([part.identifier hasPrefix:@"profile.heading."]) [_body setCustomSpacing:4 afterView:part];  // a heading sits close to its fields
        NSUInteger at = [parts indexOfObject:part];
        if (at + 1 < parts.count && [parts[at + 1].identifier hasPrefix:@"profile.heading."]) [_body setCustomSpacing:16 afterView:part];
    }
    NSStackView *root = [NSStackView stackViewWithViews:@[ _header, _body ]];
    root.translatesAutoresizingMaskIntoConstraints = NO;
    root.orientation = NSUserInterfaceLayoutOrientationVertical;
    root.alignment = NSLayoutAttributeLeading;
    root.spacing = 12;
    root.detachesHiddenViews = YES;
    [_header.widthAnchor constraintEqualToAnchor:root.widthAnchor].active = YES;
    [_body.widthAnchor constraintEqualToAnchor:root.widthAnchor].active = YES;
    [self addSubview:root];
    [NSLayoutConstraint activateConstraints:@[
        [root.topAnchor constraintEqualToAnchor:self.topAnchor constant:12],
        [root.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-12],
        [root.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:14],
        [root.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-14],
    ]];
}

// TQSL's Station Locations, to choose from: the status snapshot's (none while it is checked).
- (void)refreshLocations {
    const settingsstatus::Certificates *tqsl = settingsstatus::certificates();
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    if (tqsl)
        for (const std::string &l : tqsl->locations) [names addObject:ADIFString(l)];
    if (![_tqslLocation.objectValues isEqualToArray:names]) {
        [_tqslLocation removeAllItems];
        [_tqslLocation addItemsWithObjectValues:names];
    }
    _tqslLocation.placeholderString = names.count || !tqsl ? T(@"As named in TQSL") : T(@"TQSL has no Station Locations yet");
}

// The fields from the saved profile.
- (void)fillFields {
    _name.stringValue = ADIFString(_saved.name);
    for (size_t i = 0; i < _fieldBoxes.count; ++i) _fieldBoxes[i].stringValue = ADIFString(_saved.get(adif::kProfileFields[i]));
    for (size_t i = 0; i < _factBoxes.count; ++i) _factBoxes[i].stringValue = ADIFString(_saved.fact(adif::kStationFacts[i]));
    _tqslLocation.stringValue = ADIFString(_saved.tqslLocation);
    for (NSPopUpButton *popup in _linkPopups) [popup removeAllItems];  // refreshAccounts selects the saved choice
    [self refreshAccounts];
    [self refreshHeading];
}

- (void)loadProfile:(const adif::StationProfile &)profile chosen:(BOOL)chosen {
    _saved = profile;
    BOOL keepEdits = [self edited];  // what is typed differs from what is saved now (not just in case or spaces)
    _chosen = chosen;
    self.profileName = ADIFString(profile.name);
    if (!keepEdits) [self fillFields];
    else [self refreshHeading];
}

// The heading's name and line, its pills, the certificate (chosen in a window of its own, so always as saved) and the buttons.
- (void)refreshHeading {
    _title.stringValue = _disclosure.accessibilityLabel = ADIFString(_saved.name);
    NSMutableArray<NSString *> *line = [NSMutableArray array];
    for (const char *f : {"STATION_CALLSIGN", "MY_GRIDSQUARE", "MY_RIG"})
        if (!_saved.get(f).empty()) [line addObject:ADIFString(_saved.get(f))];
    _subtitle.stringValue = [line componentsJoinedByString:@" · "];
    _subtitle.hidden = line.count == 0;
    _newQsoPill.hidden = !_chosen;
    BOOL isDefault = !_saved.name.empty() && station::defaultProfile() == _saved.name;
    _defaultPill.hidden = !isDefault;
    _makeDefault.hidden = isDefault;
    _lotwPill.hidden = _saved.tqslLocation.empty() && _saved.tqslCall.empty();
    _lotwPill.toolTip = _saved.tqslLocation.empty()
                            ? nil
                            : TF(@"LoTW uploads sign with the TQSL Station Location {name}.", @{@"name" : ADIFString(_saved.tqslLocation)});
    [self refreshCertificates];
    _use.hidden = _chosen;
    [self refreshButtons];
}

- (void)refreshButtons {
    _revert.enabled = [self edited];
}

#pragma mark - The TQSL certificates

// The popup: The Station Location's own, TQSL's certificates (the profile's chosen, even when TQSL no longer has it), then
// Refresh List and Open TQSL; under it, what the chosen one's key needs, and the button for its passphrase. The
// certificate is chosen in a window of its own (the passphrase's), so it is kept at once and always shows as saved.
- (void)refreshCertificates {
    SIGNPOST_INTERVAL(signposts::settings(), "refreshCertificates");
    const settingsstatus::Certificates *tqsl = settingsstatus::certificates();
    [_certificate removeAllItems];
    if (!tqsl) {  // not read yet: being checked
        _certificates.clear();
        [_certificate addItemWithTitle:T(@"Checking…")];
        _certificate.lastItem.tag = -5;
        _certificate.lastItem.enabled = NO;
        _certificate.autoenablesItems = NO;
        _passphrase.hidden = YES;
        _certificateNote.stringValue = @"";
        _certificateNote.hidden = YES;
        return;
    }
    _certificates = tqsl->list;
    [_certificate addItemWithTitle:T(@"The Station Location's own")];
    _certificate.lastItem.tag = -1;
    NSInteger chosen = 0;
    for (size_t i = 0; i < _certificates.size(); ++i) {
        [_certificate addItemWithTitle:ADIFString(tqslcert::title(_certificates[i]))];
        _certificate.lastItem.tag = (NSInteger)i;
        _certificate.lastItem.toolTip = ADIFString(tqslcert::details(_certificates[i]));
        const adif::TqslCertificate &c = _certificates[i];
        if (c.call == _saved.tqslCall && (chosen == 0 || c.serial == _saved.tqslSerial)) chosen = _certificate.numberOfItems - 1;
    }
    if (!_saved.tqslCall.empty() && chosen == 0) {  // the profile's, not among TQSL's now
        [_certificate addItemWithTitle:TF(@"{call} (not in TQSL on this Mac)", @{@"call" : ADIFString(_saved.tqslCall)})];
        _certificate.lastItem.tag = -2;
        _certificate.lastItem.enabled = NO;
        chosen = _certificate.numberOfItems - 1;
    }
    [_certificate.menu addItem:NSMenuItem.separatorItem];
    [_certificate addItemWithTitle:T(@"Refresh List")];
    _certificate.lastItem.tag = -3;
    if (tqsl->installed) {
        [_certificate addItemWithTitle:T(@"Open TQSL…")];
        _certificate.lastItem.tag = -4;
    }
    _certificate.autoenablesItems = NO;
    [_certificate selectItemAtIndex:chosen];

    const adif::TqslCertificate *c = [self chosenCertificate];
    NSString *note = nil;
    _passphrase.hidden = YES;
    if (c) {
        size_t at = (size_t)_certificate.selectedItem.tag;
        tqslcert::State state = tqsl->states[at];
        note = ADIFString(tqslcert::details(*c) + ". " + tqslcert::describe(state, *c));
        BOOL saved = _passphraseSaved = tqsl->passphrases[at];
        _passphrase.hidden = state == tqslcert::State::NoPassphrase || state == tqslcert::State::NoKey;
        _passphrase.title = saved ? T(@"Forget Passphrase") : T(@"Enter Passphrase…");
    } else if (_saved.tqslCall.empty()) {
        note = _certificates.empty() ? T(@"TQSL has no callsign certificates on this Mac: request one in TQSL, or load a certificate file "
                                         @"(.p12 or .tq6) there, then choose Refresh List.")
                                     : T(@"Uploads sign with the certificate of the TQSL Station Location's own callsign.");
    } else {
        note = T(@"TQSL no longer has this certificate on this Mac: choose another, or load it in TQSL and choose Refresh List.");
    }
    _certificateNote.stringValue = note ?: @"";
    _certificateNote.hidden = _certificateNote.stringValue.length == 0;
}

// The certificate the popup shows chosen, or nullptr (the Station Location's own, or one TQSL no longer has).
- (const adif::TqslCertificate *)chosenCertificate {
    NSInteger tag = _certificate.selectedItem.tag;
    return tag >= 0 && (size_t)tag < _certificates.size() ? &_certificates[(size_t)tag] : nullptr;
}

- (void)certificateChosen:(id)sender {
    NSInteger tag = _certificate.selectedItem.tag;
    if (tag == -3) {  // Refresh List: TQSL's files read again (the status snapshot), shown when they are
        [self refreshCertificates];
        settingsstatus::request();
        return;
    }
    if (tag == -4) {  // Open TQSL
        tqslcert::openTqsl();
        [self refreshCertificates];
        settingsstatus::request();
        [self setStatus:T(@"In TQSL, load a certificate file (.p12 or .tq6) or request a certificate, then choose Refresh List here.") failed:NO];
        return;
    }
    if (tag == -2 || tag == -5) return;
    const adif::TqslCertificate *c = [self chosenCertificate];
    if (c ? c->call == _saved.tqslCall && c->serial == _saved.tqslSerial : _saved.tqslCall.empty()) return;  // as it was
    [self.owner profileCard:self choseCertificate:c ask:NO];
}

- (void)passphraseTapped:(id)sender {
    const adif::TqslCertificate *c = [self chosenCertificate];
    if (!c) return;
    if (_passphraseSaved) [self.owner profileCardForgetPassphrase:self call:ADIFString(c->call)];
    else [self.owner profileCard:self choseCertificate:c ask:YES];
}

#pragma mark - The logbook accounts, and the fields laid on a profile

// Each per-logbook service's popup: by the log's callsign, then its accounts. A choice whose account is gone stays listed,
// so saving doesn't lose it unnoticed.
- (void)refreshAccounts {
    for (size_t i = 0; i < _linkIntegrations.size(); ++i) {
        const integrations::Integration *in = integrations::find(_linkIntegrations[i]);
        NSPopUpButton *popup = _linkPopups[i];
        if (!in) continue;
        NSString *keep = popup.numberOfItems ? (popup.selectedItem.representedObject ?: @"") : ADIFString(_saved.link(in->id));
        [popup removeAllItems];
        [popup addItemWithTitle:T(@"By the log's callsign")];
        popup.lastItem.representedObject = @"";
        BOOL found = keep.length == 0;
        for (const ai::Account &a : accountsOf(*in)) {
            NSString *rep = a.label.empty() ? @"*" : ADIFString(a.label);
            [popup addItemWithTitle:a.label.empty() ? T(@"The first account (no callsign)") : rep];
            popup.lastItem.representedObject = rep;
            found |= [rep isEqualToString:keep];
        }
        if (!found) {
            [popup addItemWithTitle:TF(@"{account} (not set up)", @{@"account" : [keep isEqualToString:@"*"] ? T(@"The first account") : keep})];
            popup.lastItem.representedObject = keep;
        }
        for (NSMenuItem *item in popup.itemArray)
            if ([item.representedObject isEqual:keep]) [popup selectItem:item];
        popup.toolTip =
            accountsOf(*in).empty() ? TF(@"No {name} account is set up: add one in Accounts.", @{@"name" : T(ADIFString(in->name))}) : nil;
    }
    [self refreshButtons];
}

- (BOOL)apply:(adif::StationProfile *)profile problem:(NSString **)problem field:(NSView **)bad {
    profile->name = trimmedStd(_name.stringValue);
    for (size_t i = 0; i < _fieldBoxes.count; ++i) {
        std::string why;
        std::string v = adif::normalizeProfileField(adif::kProfileFields[i], ADIFStd(_fieldBoxes[i].stringValue), &why);
        if (!why.empty()) {
            if (problem) *problem = ADIFString(why);
            if (bad) *bad = _fieldBoxes[i];
            return NO;
        }
        profile->set(adif::kProfileFields[i], v);
    }
    for (size_t i = 0; i < _factBoxes.count; ++i) profile->setFact(adif::kStationFacts[i], trimmedStd(_factBoxes[i].stringValue));
    profile->tqslLocation = trimmedStd(_tqslLocation.stringValue);
    for (size_t i = 0; i < _linkIntegrations.size(); ++i)
        profile->setLink(_linkIntegrations[i], ADIFStd(_linkPopups[i].selectedItem.representedObject ?: @""));
    return YES;
}

- (BOOL)edited {
    adif::StationProfile now = _saved;
    if (![self apply:&now problem:nil field:nil]) return YES;
    return now.name != _saved.name || now.fields != _saved.fields || now.facts != _saved.facts || now.tqslLocation != _saved.tqslLocation ||
           now.links != _saved.links;
}

#pragma mark - Opening, and the buttons

- (void)setExpanded:(BOOL)expanded {
    _expanded = expanded;
    _body.hidden = !expanded;
    setDisclosed(_disclosure, expanded);
}

- (void)showFacts {
    [self setExpanded:YES];
    [self.superview layoutSubtreeIfNeeded];
    NSRect facts = [self convertRect:_factsHeading.bounds fromView:_factsHeading];
    facts.size.height += 220;  // the heading and the facts under it
    [self scrollRectToVisible:facts];
    [self.window makeFirstResponder:_factBoxes.firstObject];
}

- (void)focusName {
    [self.window makeFirstResponder:_name];
}

- (void)setStatus:(NSString *)text failed:(BOOL)failed {
    _status.stringValue = text ?: @"";
    _status.textColor = failed ? theme::error() : theme::faint();
    [self refreshButtons];
}

- (void)toggleExpanded:(id)sender {
    [self setExpanded:!_expanded];
}

- (void)changed:(id)sender {
    [self refreshButtons];
}

- (void)controlTextDidChange:(NSNotification *)notification {
    [self refreshButtons];
}

- (void)saveTapped:(id)sender {
    [self.owner profileCardSave:self];
}

- (void)revertTapped:(id)sender {
    [self.owner profileCardRevert:self];
}

- (void)useTapped:(id)sender {
    [self.owner profileCardUse:self];
}

- (void)defaultTapped:(id)sender {
    [self.owner profileCardDefault:self];
}

- (void)duplicateTapped:(id)sender {
    [self.owner profileCardDuplicate:self];
}

- (void)removeTapped:(id)sender {
    [self.owner profileCardRemove:self];
}

@end
